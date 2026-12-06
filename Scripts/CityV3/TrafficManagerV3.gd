class_name TrafficManagerV3
extends Node3D

## Advanced Traffic System V3:
## - Object-pooled vehicles (gradual expansion, default 8 active)
## - TrafficLightController (Red/Yellow/Green + non-conflicting axes + stop lines)
## - Diverse civilian & service vehicles (with emergency paths ready for later phases)
## - Pedestrian-aware crosswalk yielding & time-sliced AI

const LANE_OFFSET: float = 4.0
const RECYCLE_RADIUS: float = 210.0
const SPAWN_MIN_DIST: float = 55.0
const SPAWN_MAX_DIST: float = 170.0
const AI_SLICE_GROUPS: int = 2

@export var max_cars: int = 8
@export var streamer_path: NodePath = NodePath("../CityStreamerV2")
@export var bike_path: NodePath = NodePath("../BikeV2")
@export var pedestrian_manager_path: NodePath = NodePath("../PedestrianManager")

@export var civilian_glb_paths: Array[String] = [
	"res://Assets/Cars/sedan.glb",
	"res://Assets/Cars/sedan-sports.glb",
	"res://Assets/Cars/hatchback-sports.glb",
	"res://Assets/Cars/suv.glb",
	"res://Assets/Cars/taxi.glb",
	"res://Assets/Cars/van.glb"
]

@export var service_glb_paths: Array[String] = [
	"res://Assets/Cars/delivery.glb",
	"res://Assets/Cars/truck.glb",
	"res://Assets/Cars/garbage-truck.glb"
]

# Kept ready for future Police / Emergency phases
@export var emergency_glb_paths: Array[String] = [
	"res://Assets/Cars/police.glb",
	"res://Assets/Cars/ambulance.glb",
	"res://Assets/Cars/firetruck.glb"
]

const VehicleV3Script := preload("res://Scripts/CityV3/TrafficVehicleV3.gd")
const TrafficLightScript := preload("res://Scripts/CityV3/TrafficLightController.gd")

var _streamer = null
var _bike: Node3D = null
var _ped_manager = null
var _grid: CityGridData = null
var _pool: Array = []
var _rng := RandomNumberGenerator.new()
var _signals: TrafficLightController = TrafficLightScript.new(8.0, 2.0, 1.0)
var _slice_index: int = 0

var recycle_count: int = 0
var route_advances: int = 0

func _ready() -> void:
	_rng.seed = 202611273
	_streamer = get_node_or_null(streamer_path)
	_bike = get_node_or_null(bike_path)
	_ped_manager = get_node_or_null(pedestrian_manager_path)

	if _streamer and _streamer.grid_data:
		_grid = _streamer.grid_data
	else:
		_grid = CityGridData.new()

	_init_pool()
	_spawn_initial_cars()

func _init_pool() -> void:
	var civ_scenes: Array[PackedScene] = []
	for p in civilian_glb_paths:
		var sc: PackedScene = load(p)
		if sc:
			civ_scenes.append(sc)

	var srv_scenes: Array[PackedScene] = []
	for p in service_glb_paths:
		var sc: PackedScene = load(p)
		if sc:
			srv_scenes.append(sc)

	for i in range(max_cars):
		var v: TrafficVehicleV3 = VehicleV3Script.new()
		v.name = "TrafficV3_%d" % i
		v.vehicle_id = i
		v._manager = self
		v._ai_slice_group = i % AI_SLICE_GROUPS

		# Mix 75% civilian, 25% service vehicles
		var is_service := (i % 4 == 3) and not srv_scenes.is_empty()
		if is_service:
			v.role = TrafficVehicleV3.VehicleRole.SERVICE
			v.cruise_speed = 11.2 + float(i % 3) * 0.6
		else:
			v.role = TrafficVehicleV3.VehicleRole.CIVILIAN
			v.cruise_speed = 12.8 + float(i % 4) * 0.8

		add_child(v)
		if is_service:
			v.set_visual_scene(srv_scenes[i % srv_scenes.size()], 1.0, 180.0)
		elif not civ_scenes.is_empty():
			v.set_visual_scene(civ_scenes[i % civ_scenes.size()], 1.0, 180.0)
		_pool.append(v)

func _spawn_initial_cars() -> void:
	var ref_pos := _bike.global_position if is_instance_valid(_bike) else Vector3(-150.0, 0.0, -150.0)
	for v in _pool:
		_place_vehicle_near(v, ref_pos)

func _physics_process(delta: float) -> void:
	if _streamer and _streamer.grid_data and _grid != _streamer.grid_data:
		_grid = _streamer.grid_data

	_signals.update(delta)

	var bpos := _bike.global_position if is_instance_valid(_bike) else Vector3(-150.0, 0.0, -150.0)
	var peds := _get_active_peds()

	# Time-sliced AI evaluation
	_slice_index = (_slice_index + 1) % AI_SLICE_GROUPS
	for v in _pool:
		var d := Vector2(v.global_position.x - bpos.x, v.global_position.z - bpos.z).length()
		if d > RECYCLE_RADIUS:
			_place_vehicle_near(v, bpos)
			recycle_count += 1
			continue
		if v._ai_slice_group == _slice_index:
			v.evaluate_ai_slice(_grid, _signals, peds, _pool, bpos)

func advance_vehicle_route(v: CharacterBody3D) -> void:
	route_advances += 1
	var nxt_cell := _step_cell(v.current_cell, v.travel_dir)
	var c := _grid.get_cell(nxt_cell.x, nxt_cell.y)
	if c == null or c.road_mask == 0:
		_recycle_vehicle(v)
		return

	if is_instance_valid(_bike):
		var d := Vector2(v.global_position.x - _bike.global_position.x, v.global_position.z - _bike.global_position.z).length()
		if d > RECYCLE_RADIUS:
			_recycle_vehicle(v)
			return

	var entry_dir := _opposite_dir(v.travel_dir)
	var exit_dir := _choose_exit_dir(c, entry_dir)
	if exit_dir == 0:
		_recycle_vehicle(v)
		return

	var wps := _build_cell_waypoints(c, entry_dir, exit_dir)
	v.assign_route(nxt_cell, entry_dir, exit_dir, wps)

func _recycle_vehicle(v: CharacterBody3D) -> void:
	var ref_pos := _bike.global_position if is_instance_valid(_bike) else Vector3(-150.0, 0.0, -150.0)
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
		return

	for _attempt in range(10):
		var chosen: CityGridData.CellData = candidates[_rng.randi() % candidates.size()]
		var dirs := _mask_to_dirs(chosen.road_mask)
		var exit_dir: int = dirs[_rng.randi() % dirs.size()]
		var entry_dir := _opposite_dir(exit_dir)
		if (chosen.road_mask & entry_dir) == 0:
			entry_dir = dirs[0]
			if dirs.size() > 1 and entry_dir == exit_dir:
				entry_dir = dirs[1]

		var wps := _build_cell_waypoints(chosen, entry_dir, exit_dir)
		if wps.is_empty():
			continue
		if _is_spawn_occupied(wps[0], v):
			continue
		v.assign_route(Vector2i(chosen.gx, chosen.gz), entry_dir, exit_dir, wps)
		return

func _is_spawn_occupied(pos: Vector3, self_v) -> bool:
	for other in _pool:
		if other != self_v and is_instance_valid(other):
			if other.global_position.distance_squared_to(pos) < 100.0: # 10m min spawn gap
				return true
	return false

func _build_cell_waypoints(cell: CityGridData.CellData, entry_dir: int, exit_dir: int) -> Array[Vector3]:
	var center := _grid.cell_to_world_center(cell.gx, cell.gz)
	var elev := _cell_base_elevation(cell)
	var in_vec := _dir_vec(_opposite_dir(entry_dir))
	var out_vec := _dir_vec(exit_dir)
	var in_right := Vector3(-in_vec.z, 0.0, in_vec.x)
	var out_right := Vector3(-out_vec.z, 0.0, out_vec.x)

	var start_y := _edge_elevation(cell, entry_dir, elev)
	var end_y := _edge_elevation(cell, exit_dir, elev)
	var mid_y := (start_y + end_y) * 0.5

	var p_start := center + _dir_vec(entry_dir) * 48.0 + in_right * LANE_OFFSET
	p_start.y = start_y
	var p_end := center + _dir_vec(exit_dir) * 48.0 + out_right * LANE_OFFSET
	p_end.y = end_y

	var wps: Array[Vector3] = [p_start]

	# Add stop-line waypoint before signalized intersections
	if cell.feature == CityGridData.RoadFeature.CROSSROAD or cell.feature == CityGridData.RoadFeature.T_JUNCTION:
		var stop_pt := TrafficLightController.get_stop_line_world(center, _opposite_dir(entry_dir), LANE_OFFSET)
		stop_pt.y = lerpf(start_y, mid_y, 0.75)
		wps.append(stop_pt)

	if cell.feature == CityGridData.RoadFeature.ROUNDABOUT:
		# Counter-clockwise circulation around central island (radius 14.5m, well outside 6.2m island)
		var enter_ang := atan2(p_start.z - center.z, p_start.x - center.x)
		var exit_ang := atan2(p_end.z - center.z, p_end.x - center.x)
		# Step counter-clockwise (decreasing angle in XZ where +X=0, +Z=+PI/2)
		var ccw_delta := fposmod(enter_ang - exit_ang, TAU)
		if ccw_delta < 0.35:
			ccw_delta += TAU
		var steps := maxi(2, int(ceil(ccw_delta / (PI * 0.4))))
		for s in range(1, steps):
			var ang := enter_ang - ccw_delta * (float(s) / float(steps))
			var arc_pt := center + Vector3(cos(ang) * 14.5, mid_y, sin(ang) * 14.5)
			wps.append(arc_pt)
	elif entry_dir != _opposite_dir(exit_dir):
		var corner_pt := center + in_right * LANE_OFFSET + out_right * LANE_OFFSET
		corner_pt.y = mid_y
		wps.append(corner_pt)
	else:
		var mid_pt := center + in_right * LANE_OFFSET
		mid_pt.y = mid_y
		wps.append(mid_pt)

	wps.append(p_end)
	return wps

func _get_active_peds() -> Array:
	if is_instance_valid(_ped_manager) and "_pool" in _ped_manager:
		return _ped_manager._pool.get_all()
	return []

func _cell_base_elevation(cell: CityGridData.CellData) -> float:
	if cell.feature == CityGridData.RoadFeature.BRIDGE:
		return 6.0
	if cell.feature == CityGridData.RoadFeature.TUNNEL:
		return -4.5
	return 0.0

func _edge_elevation(cell: CityGridData.CellData, dir: int, base_elev: float) -> float:
	if cell.feature != CityGridData.RoadFeature.RAMP_ENTRY:
		return base_elev
	var nb_pos := _step_cell(Vector2i(cell.gx, cell.gz), dir)
	var nb := _grid.get_cell(nb_pos.x, nb_pos.y)
	if nb:
		if nb.feature == CityGridData.RoadFeature.BRIDGE:
			return 6.0
		if nb.feature == CityGridData.RoadFeature.TUNNEL:
			return -4.5
	return 0.0

func _choose_exit_dir(cell: CityGridData.CellData, entry_dir: int) -> int:
	var dirs := _mask_to_dirs(cell.road_mask)
	if dirs.is_empty():
		return 0
	var non_uturn: Array[int] = []
	for d in dirs:
		if d != entry_dir:
			non_uturn.append(d)
	if non_uturn.is_empty():
		return dirs[0]
	var straight := _opposite_dir(entry_dir)
	if non_uturn.has(straight) and _rng.randf() < 0.60:
		return straight
	return non_uturn[_rng.randi() % non_uturn.size()]

func _mask_to_dirs(mask: int) -> Array[int]:
	var out: Array[int] = []
	if (mask & CityGridData.DIR_N) != 0: out.append(CityGridData.DIR_N)
	if (mask & CityGridData.DIR_E) != 0: out.append(CityGridData.DIR_E)
	if (mask & CityGridData.DIR_S) != 0: out.append(CityGridData.DIR_S)
	if (mask & CityGridData.DIR_W) != 0: out.append(CityGridData.DIR_W)
	return out

func _step_cell(c: Vector2i, dir: int) -> Vector2i:
	match dir:
		CityGridData.DIR_N: return Vector2i(c.x, c.y - 1)
		CityGridData.DIR_E: return Vector2i(c.x + 1, c.y)
		CityGridData.DIR_S: return Vector2i(c.x, c.y + 1)
		CityGridData.DIR_W: return Vector2i(c.x - 1, c.y)
	return c

func _opposite_dir(dir: int) -> int:
	match dir:
		CityGridData.DIR_N: return CityGridData.DIR_S
		CityGridData.DIR_S: return CityGridData.DIR_N
		CityGridData.DIR_E: return CityGridData.DIR_W
		CityGridData.DIR_W: return CityGridData.DIR_E
	return 0

func _dir_vec(dir: int) -> Vector3:
	match dir:
		CityGridData.DIR_N: return Vector3(0, 0, -1)
		CityGridData.DIR_S: return Vector3(0, 0, 1)
		CityGridData.DIR_E: return Vector3(1, 0, 0)
		CityGridData.DIR_W: return Vector3(-1, 0, 0)
	return Vector3.ZERO

func get_pool_size() -> int:
	return _pool.size()

func get_signal_controller() -> TrafficLightController:
	return _signals
