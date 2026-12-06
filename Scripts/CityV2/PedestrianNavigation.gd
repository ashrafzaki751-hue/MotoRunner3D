class_name PedestrianNavigation
extends RefCounted

## Sidewalk & crosswalk navigation helper for CityGen v2 (100x100m cells).
## Road occupies [-8.0, +8.0]; buildings occupy quadrant interiors [±15.0, ±43.0].
## Safe sidewalk ring sits at ±11.5m from cell center (top surface y = 0.24).

const SIDEWALK_OFFSET: float = 11.5
const SIDEWALK_Y: float = 0.24
const HALF_CELL: float = 50.0
const ROAD_HALF: float = 8.0
const BUILDING_MIN: float = 15.0
const BUILDING_MAX: float = 43.0

## Returns true if the cell supports pedestrians (urban/suburban cells with roads, not water/highway/tunnel/bridge).
static func is_walkable_cell(cell: CityGridData.CellData) -> bool:
	if cell == null:
		return false
	if cell.is_coastal_water:
		return false
	if cell.district == CityGridData.District.HIGHWAY:
		return false
	if cell.feature == CityGridData.RoadFeature.BRIDGE or cell.feature == CityGridData.RoadFeature.TUNNEL or cell.feature == CityGridData.RoadFeature.RAMP_ENTRY:
		return false
	return cell.road_mask != 0

## Returns a valid sidewalk spawn point and initial target waypoint inside the given cell.
static func pick_spawn_segment(cell: CityGridData.CellData, grid: CityGridData, rng: RandomNumberGenerator) -> Dictionary:
	if not is_walkable_cell(cell):
		return {}

	var center := grid.cell_to_world_center(cell.gx, cell.gz)
	var segments: Array[Dictionary] = _get_cell_sidewalk_segments(cell, center)
	if segments.is_empty():
		return {}

	var seg: Dictionary = segments[rng.randi() % segments.size()]
	var t := rng.randf_range(0.15, 0.85)
	var start_pos: Vector3 = seg["a"].lerp(seg["b"], t)
	var reverse := rng.randf() > 0.5
	var target_pos: Vector3 = seg["a"] if reverse else seg["b"]
	return {
		"spawn": start_pos,
		"target": target_pos,
		"cell": Vector2i(cell.gx, cell.gz)
	}

## Picks the next sidewalk waypoint when a pedestrian reaches an intersection or cell boundary.
static func pick_next_waypoint(current_pos: Vector3, prev_dir: Vector3, grid: CityGridData, rng: RandomNumberGenerator, vehicles: Array, bike_pos: Vector3) -> Dictionary:
	var cell_coords := grid.world_to_cell(current_pos)
	var cell := grid.get_cell(cell_coords.x, cell_coords.y)
	if not is_walkable_cell(cell):
		return {}

	var center := grid.cell_to_world_center(cell.gx, cell.gz)
	var local := current_pos - center
	var candidates: Array[Dictionary] = []

	# Snap current local position to nearest quadrant corner (±11.5, ±11.5) or edge (±50, ±11.5) / (±11.5, ±50)
	var sx := 1.0 if local.x >= 0.0 else -1.0
	var sz := 1.0 if local.z >= 0.0 else -1.0

	# 1. Continue along sidewalk into adjacent cell if road continues or sidewalk wraps
	var dir_options: Array[Vector3] = [
		Vector3(1, 0, 0), Vector3(-1, 0, 0),
		Vector3(0, 0, 1), Vector3(0, 0, -1)
	]

	for d in dir_options:
		# Avoid immediate 180-degree U-turn unless no other option
		var is_uturn := prev_dir.length_squared() > 0.1 and d.dot(prev_dir.normalized()) < -0.7
		var step_dist := 38.5 # From ±11.5 to ±50.0
		var next_pos := current_pos + d * step_dist
		next_pos.y = SIDEWALK_Y

		# Check if next_pos stays on a valid sidewalk (not on road interior, not in building)
		if is_safe_sidewalk_point(next_pos, grid):
			candidates.append({"pos": next_pos, "is_crossing": false, "uturn": is_uturn})
			continue

		# Check if it's a 23m crosswalk across the 16m road (±11.5 -> ∓11.5) at an intersection
		var cross_pos := current_pos + d * (SIDEWALK_OFFSET * 2.0)
		cross_pos.y = SIDEWALK_Y
		if is_safe_sidewalk_point(cross_pos, grid) and _is_crosswalk_clear(current_pos, cross_pos, vehicles, bike_pos):
			candidates.append({"pos": cross_pos, "is_crossing": true, "uturn": is_uturn})

	if candidates.is_empty():
		# Fallback: stay in current quadrant corner loop
		var corner := center + Vector3(sx * SIDEWALK_OFFSET, SIDEWALK_Y, sz * SIDEWALK_OFFSET)
		return {"pos": corner, "is_crossing": false}

	# Prefer non-U-turn candidates
	var preferred: Array[Dictionary] = []
	for c in candidates:
		if not c["uturn"]:
			preferred.append(c)
	var pool := preferred if not preferred.is_empty() else candidates
	var chosen: Dictionary = pool[rng.randi() % pool.size()]
	return {"pos": chosen["pos"], "is_crossing": chosen["is_crossing"]}

## Builds clean sidewalk line segments along the perimeter of roads inside a cell.
static func _get_cell_sidewalk_segments(cell: CityGridData.CellData, center: Vector3) -> Array[Dictionary]:
	var segs: Array[Dictionary] = []
	var y := SIDEWALK_Y
	# Along N/S road (x = ±11.5, z from ±11.5 to ±48.0)
	if (cell.road_mask & (CityGridData.DIR_N | CityGridData.DIR_S)) != 0:
		for sx in [-1.0, 1.0]:
			if (cell.road_mask & CityGridData.DIR_N) != 0:
				segs.append({
					"a": center + Vector3(sx * SIDEWALK_OFFSET, y, -SIDEWALK_OFFSET),
					"b": center + Vector3(sx * SIDEWALK_OFFSET, y, -HALF_CELL + 2.0)
				})
			if (cell.road_mask & CityGridData.DIR_S) != 0:
				segs.append({
					"a": center + Vector3(sx * SIDEWALK_OFFSET, y, SIDEWALK_OFFSET),
					"b": center + Vector3(sx * SIDEWALK_OFFSET, y, HALF_CELL - 2.0)
				})
	# Along E/W road (z = ±11.5, x from ±11.5 to ±48.0)
	if (cell.road_mask & (CityGridData.DIR_E | CityGridData.DIR_W)) != 0:
		for sz in [-1.0, 1.0]:
			if (cell.road_mask & CityGridData.DIR_W) != 0:
				segs.append({
					"a": center + Vector3(-SIDEWALK_OFFSET, y, sz * SIDEWALK_OFFSET),
					"b": center + Vector3(-HALF_CELL + 2.0, y, sz * SIDEWALK_OFFSET)
				})
			if (cell.road_mask & CityGridData.DIR_E) != 0:
				segs.append({
					"a": center + Vector3(SIDEWALK_OFFSET, y, sz * SIDEWALK_OFFSET),
					"b": center + Vector3(HALF_CELL - 2.0, y, sz * SIDEWALK_OFFSET)
				})
	return segs

## Returns true if world_pos is safely on a sidewalk (not inside a road lane or building footprint).
static func is_safe_sidewalk_point(world_pos: Vector3, grid: CityGridData) -> bool:
	var coords := grid.world_to_cell(world_pos)
	var cell := grid.get_cell(coords.x, coords.y)
	if not is_walkable_cell(cell):
		return false
	var center := grid.cell_to_world_center(cell.gx, cell.gz)
	var lx := absf(world_pos.x - center.x)
	var lz := absf(world_pos.z - center.z)

	# Reject building interiors [15.0, 43.0] x [15.0, 43.0]
	if lx > BUILDING_MIN - 0.8 and lx < BUILDING_MAX + 0.8 and lz > BUILDING_MIN - 0.8 and lz < BUILDING_MAX + 0.8:
		return false

	# Reject road interiors
	if (cell.road_mask & CityGridData.DIR_N) != 0 and world_pos.z < center.z and lx < ROAD_HALF + 0.5:
		return false
	if (cell.road_mask & CityGridData.DIR_S) != 0 and world_pos.z > center.z and lx < ROAD_HALF + 0.5:
		return false
	if (cell.road_mask & CityGridData.DIR_W) != 0 and world_pos.x < center.x and lz < ROAD_HALF + 0.5:
		return false
	if (cell.road_mask & CityGridData.DIR_E) != 0 and world_pos.x > center.x and lz < ROAD_HALF + 0.5:
		return false
	if lx < ROAD_HALF + 0.5 and lz < ROAD_HALF + 0.5:
		return false

	return true

## Returns true if a world point is inside a building footprint (used for verification).
static func is_inside_building(world_pos: Vector3, grid: CityGridData) -> bool:
	var coords := grid.world_to_cell(world_pos)
	var cell := grid.get_cell(coords.x, coords.y)
	if cell == null or cell.is_coastal_water:
		return false
	var center := grid.cell_to_world_center(cell.gx, cell.gz)
	var lx := absf(world_pos.x - center.x)
	var lz := absf(world_pos.z - center.z)
	return lx > BUILDING_MIN and lx < BUILDING_MAX and lz > BUILDING_MIN and lz < BUILDING_MAX

## Checks if any vehicle or the player bike is near the crosswalk corridor.
static func _is_crosswalk_clear(from_pos: Vector3, to_pos: Vector3, vehicles: Array, bike_pos: Vector3) -> bool:
	var mid := (from_pos + to_pos) * 0.5
	if bike_pos.distance_squared_to(mid) < 196.0: # 14m clearance
		return false
	for v in vehicles:
		if is_instance_valid(v) and v.global_position.distance_squared_to(mid) < 225.0: # 15m clearance
			return false
	return true
