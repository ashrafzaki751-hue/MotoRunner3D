class_name TrafficManagerV2
extends Node3D

## Object-pooled traffic manager for CityGen v2 (Phase 1: 4 cars from Assets/Cars/).
## Extracts right-hand lanes (±4.0m) from CityGridData and handles intersections, roundabouts, bridges, ramps, and tunnels.

const LANE_OFFSET: float = 4.0
const MAX_CARS: int = 4
const RECYCLE_RADIUS: float = 220.0
const SPAWN_MIN_DIST: float = 65.0
const SPAWN_MAX_DIST: float = 175.0

@export var streamer_path: NodePath = NodePath("../CityStreamerV2")
@export var bike_path: NodePath = NodePath("../BikeV2")
@export var vehicle_glb_paths: Array[String] = [
	"res://Assets/Cars/taxi.glb",
	"res://Assets/Cars/truck.glb",
	"res://Assets/Cars/truck-flat.glb",
	"res://Assets/Cars/firetruck.glb"
]

const VehicleScript := preload("res://Scripts/CityV2/TrafficVehicleV2.gd")

var _streamer = null
var _bike: Node3D = null
var _grid: CityGridData = null
var _pool: Array = []
var _rng := RandomNumberGenerator.new()

# Telemetry counters for verification
var recycle_count: int = 0
var intersection_turns: int = 0
var roundabout_passes: int = 0
var route_advances: int = 0

func _ready() -> void:
	_rng.seed = 20261126
	_streamer = get_node_or_null(streamer_path)
	_bike = get_node_or_null(bike_path)
	if _streamer and _streamer.grid_data:
		_grid = _streamer.grid_data
	else:
		_grid = CityGridData.new()

	_init_pool()
	_spawn_initial_cars()

func _init_pool() -> void:
	var loaded_scenes: Array[PackedScene] = []
	for p in vehicle_glb_paths:
		var sc: PackedScene = load(p)
		if sc:
			loaded_scenes.append(sc)

	for i in range(MAX_CARS):
		var v: CharacterBody3D = VehicleScript.new()
		v.name = "TrafficCar_%d" % i
		v.vehicle_id = i
		v._manager = self
		v.cruise_speed = 11.5 + float(i) * 1.2
		add_child(v)
		if not loaded_scenes.is_empty():
			v.set_visual_scene(loaded_scenes[i % loaded_scenes.size()], 1.0, 180.0)
		_pool.append(v)

func _spawn_initial_cars() -> void:
	var ref_pos := _bike.global_position if _bike else Vector3(-150.0, 0.0, -150.0)
	for v in _pool:
		_place_vehicle_near(v, ref_pos)

func _physics_process(_delta: float) -> void:
	if _bike == null:
		return
	var bpos := _bike.global_position
	for v in _pool:
		var d := Vector2(v.global_position.x - bpos.x, v.global_position.z - bpos.z).length()
		if d > RECYCLE_RADIUS:
			_place_vehicle_near(v, bpos)
			recycle_count += 1

func advance_vehicle_route(v: CharacterBody3D) -> void:
	route_advances += 1
	var nxt_cell := _step_cell(v.current_cell, v.travel_dir)
	var c := _grid.get_cell(nxt_cell.x, nxt_cell.y)
	if c == null or c.road_mask == 0:
		_recycle_vehicle(v)
		return

	# Check if cell is outside active streaming window or too far from bike
	if _bike:
		var d := Vector2(v.global_position.x - _bike.global_position.x, v.global_position.z - _bike.global_position.z).length()
		if d > RECYCLE_RADIUS:
			_recycle_vehicle(v)
			return

	var entry_dir := _opposite_dir(v.travel_dir)
	var exit_dir := _choose_exit_dir(c, entry_dir)
	if exit_dir == 0:
		_recycle_vehicle(v)
		return

	if exit_dir != v.travel_dir:
		intersection_turns += 1
	if c.feature == CityGridData.RoadFeature.ROUNDABOUT:
		roundabout_passes += 1

	var wps := _build_cell_waypoints(c, entry_dir, exit_dir)
	v.assign_route(nxt_cell, entry_dir, exit_dir, wps)

func _recycle_vehicle(v: CharacterBody3D) -> void:
	var ref_pos := _bike.global_position if _bike else Vector3(-150.0, 0.0, -150.0)
	_place_vehicle_near(v, ref_pos)
	recycle_count += 1

func _place_vehicle_near(v: CharacterBody3D, ref_pos: Vector3) -> void:
	var candidates: Array[CityGridData.CellData] = []
	var center_cell := _grid.world_to_cell(ref_pos)
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			var c := _grid.get_cell(center_cell.x + dx, center_cell.y + dz)
			if c == null or c.road_mask == 0:
				continue
			var wc := _grid.cell_to_world_center(c.gx, c.gz)
			var d := Vector2(wc.x - ref_pos.x, wc.z - ref_pos.z).length()
			if d >= SPAWN_MIN_DIST and d <= SPAWN_MAX_DIST:
				candidates.append(c)

	if candidates.is_empty():
		for dx in range(-2, 3):
			for dz in range(-2, 3):
				var c := _grid.get_cell(center_cell.x + dx, center_cell.y + dz)
				if c and c.road_mask != 0:
					candidates.append(c)

	if candidates.is_empty():
		return

	var chosen: CityGridData.CellData = candidates[_rng.randi() % candidates.size()]
	var dirs := _mask_to_dirs(chosen.road_mask)
	var exit_dir: int = dirs[_rng.randi() % dirs.size()]
	var entry_dir := _opposite_dir(exit_dir)
	if (chosen.road_mask & entry_dir) == 0:
		entry_dir = dirs[0]
		if dirs.size() > 1 and entry_dir == exit_dir:
			entry_dir = dirs[1]

	var wps := _build_cell_waypoints(chosen, entry_dir, exit_dir)
	v.assign_route(Vector2i(chosen.gx, chosen.gz), entry_dir, exit_dir, wps)

func _build_cell_waypoints(cell: CityGridData.CellData, entry_dir: int, exit_dir: int) -> Array[Vector3]:
	var center := _grid.cell_to_world_center(cell.gx, cell.gz)
	var elev := _cell_base_elevation(cell)
	var in_vec := _dir_vec(_opposite_dir(entry_dir)) # travel direction entering cell
	var out_vec := _dir_vec(exit_dir)                # travel direction leaving cell
	var in_right := Vector3(-in_vec.z, 0.0, in_vec.x)
	var out_right := Vector3(-out_vec.z, 0.0, out_vec.x)

	var start_y := _edge_elevation(cell, entry_dir, elev)
	var end_y := _edge_elevation(cell, exit_dir, elev)

	var p_start := center + _dir_vec(entry_dir) * 50.0 + in_right * LANE_OFFSET + Vector3(0.0, start_y, 0.0)
	var p_end := center + out_vec * 50.0 + out_right * LANE_OFFSET + Vector3(0.0, end_y, 0.0)

	var pts: Array[Vector3] = []
	if cell.feature == CityGridData.RoadFeature.ROUNDABOUT:
		# Counter-clockwise arc around roundabout island (radius 10.5m)
		var a0 := atan2(p_start.z - center.z, p_start.x - center.x)
		var a1 := atan2(p_end.z - center.z, p_end.x - center.x)
		while a1 >= a0:
			a1 -= TAU
		pts.append(p_start)
		for step in range(1, 5):
			var t := float(step) / 5.0
			var ang := lerpf(a0, a1, t)
			pts.append(center + Vector3(cos(ang) * 10.5, elev, sin(ang) * 10.5))
		pts.append(p_end)
	elif entry_dir == _opposite_dir(exit_dir):
		# Straight road
		pts.append(p_start)
		pts.append(center + in_right * LANE_OFFSET + Vector3(0.0, elev, 0.0))
		pts.append(p_end)
	else:
		# Smooth corner/intersection turn (quadratic Bezier)
		var ctrl := center + (in_right + out_right) * (LANE_OFFSET * 0.5) + Vector3(0.0, elev, 0.0)
		for s in range(5):
			var t := float(s) / 4.0
			var omt := 1.0 - t
			var p := omt * omt * p_start + 2.0 * omt * t * ctrl + t * t * p_end
			pts.append(p)
	return pts

func _cell_base_elevation(cell: CityGridData.CellData) -> float:
	if cell.feature == CityGridData.RoadFeature.BRIDGE:
		return cell.elevation if cell.elevation > 0.1 else 5.5
	if cell.feature == CityGridData.RoadFeature.RAMP_ENTRY:
		return 2.75
	return 0.0

func _edge_elevation(cell: CityGridData.CellData, edge_dir: int, fallback: float) -> float:
	if cell.feature == CityGridData.RoadFeature.BRIDGE:
		return cell.elevation if cell.elevation > 0.1 else 5.5
	if cell.feature == CityGridData.RoadFeature.RAMP_ENTRY:
		var nb_pos := _step_cell(Vector2i(cell.gx, cell.gz), edge_dir)
		var nb := _grid.get_cell(nb_pos.x, nb_pos.y)
		if nb and nb.feature == CityGridData.RoadFeature.BRIDGE:
			return nb.elevation if nb.elevation > 0.1 else 5.5
		return 0.0
	return fallback

func _choose_exit_dir(cell: CityGridData.CellData, entry_dir: int) -> int:
	var dirs := _mask_to_dirs(cell.road_mask)
	if dirs.is_empty():
		return 0
	var choices: Array[int] = []
	for d in dirs:
		if d != entry_dir:
			choices.append(d)
	if choices.is_empty():
		return entry_dir
	return choices[_rng.randi() % choices.size()]

func _mask_to_dirs(mask: int) -> Array[int]:
	var out: Array[int] = []
	for d in [CityGridData.DIR_N, CityGridData.DIR_E, CityGridData.DIR_S, CityGridData.DIR_W]:
		if (mask & d) != 0:
			out.append(d)
	return out

func _opposite_dir(d: int) -> int:
	match d:
		CityGridData.DIR_N: return CityGridData.DIR_S
		CityGridData.DIR_S: return CityGridData.DIR_N
		CityGridData.DIR_E: return CityGridData.DIR_W
		CityGridData.DIR_W: return CityGridData.DIR_E
	return 0

func _dir_vec(d: int) -> Vector3:
	match d:
		CityGridData.DIR_N: return Vector3(0, 0, -1)
		CityGridData.DIR_S: return Vector3(0, 0, 1)
		CityGridData.DIR_E: return Vector3(1, 0, 0)
		CityGridData.DIR_W: return Vector3(-1, 0, 0)
	return Vector3.ZERO

func _step_cell(c: Vector2i, d: int) -> Vector2i:
	match d:
		CityGridData.DIR_N: return Vector2i(c.x, c.y - 1)
		CityGridData.DIR_S: return Vector2i(c.x, c.y + 1)
		CityGridData.DIR_E: return Vector2i(c.x + 1, c.y)
		CityGridData.DIR_W: return Vector2i(c.x - 1, c.y)
	return c

func get_active_vehicle_count() -> int:
	return _pool.size()

func verify_no_duplicate_vehicles() -> bool:
	var seen := {}
	for v in _pool:
		if seen.has(v.vehicle_id):
			return false
		seen[v.vehicle_id] = true
	return seen.size() == MAX_CARS
