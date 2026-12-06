class_name TrafficVehicleV3
extends CharacterBody3D

## Pooled autonomous vehicle for Advanced Traffic System V3.
## Supports traffic lights, stop lines, approach slowdown, safe car spacing,
## pedestrian crosswalk yielding, and smooth roundabout entry/exit.

enum VehicleRole {
	CIVILIAN,
	SERVICE,
	EMERGENCY
}

@export var cruise_speed: float = 13.0
@export var accel_rate: float = 9.5
@export var brake_rate: float = 24.0

var vehicle_id: int = 0
var role: int = VehicleRole.CIVILIAN
var current_cell: Vector2i = Vector2i(-1, -1)
var entry_dir: int = 0
var travel_dir: int = 0
var next_travel_dir: int = 0

var waypoints: Array[Vector3] = []
var wp_index: int = 0
var current_speed: float = 0.0

var model_root: Node3D
var front_ray: RayCast3D
var floor_ray: RayCast3D

var _manager = null
var _ai_slice_group: int = 0
var _cached_must_yield: bool = false
var _was_stopped_red: bool = false
var _was_in_roundabout: bool = false
var _was_colliding_car: bool = false
var _was_colliding_ped: bool = false

# Telemetry counters
var red_stop_count: int = 0
var green_go_count: int = 0
var pedestrian_yield_count: int = 0
var car_collision_count: int = 0
var ped_collision_count: int = 0
var roundabout_entries: int = 0
var roundabout_exits: int = 0

func _ready() -> void:
	collision_layer = 2
	collision_mask = 1 | 2

	var col := CollisionShape3D.new()
	var shp := BoxShape3D.new()
	shp.size = Vector3(2.0, 1.6, 4.2)
	col.shape = shp
	col.position = Vector3(0.0, 0.85, 0.0)
	add_child(col)

	model_root = Node3D.new()
	model_root.name = "ModelRoot"
	add_child(model_root)

	front_ray = RayCast3D.new()
	front_ray.position = Vector3(0.0, 0.85, -2.2)
	front_ray.target_position = Vector3(0.0, 0.0, -13.0)
	front_ray.collide_with_bodies = true
	front_ray.collision_mask = 1 | 2
	front_ray.add_exception(self)
	add_child(front_ray)

	floor_ray = RayCast3D.new()
	floor_ray.position = Vector3(0.0, 2.5, 0.0)
	floor_ray.target_position = Vector3(0.0, -5.0, 0.0)
	floor_ray.collide_with_bodies = true
	floor_ray.collision_mask = 1
	floor_ray.add_exception(self)
	add_child(floor_ray)

func set_visual_scene(packed: PackedScene, model_scale: float = 1.0, yaw_offset_deg: float = 180.0) -> void:
	for ch in model_root.get_children():
		ch.queue_free()
	if packed:
		var inst := packed.instantiate()
		inst.scale = Vector3(model_scale, model_scale, model_scale)
		inst.rotation_degrees.y = yaw_offset_deg
		model_root.add_child(inst)

func assign_route(p_cell: Vector2i, p_entry_dir: int, p_travel_dir: int, p_waypoints: Array[Vector3]) -> void:
	current_cell = p_cell
	entry_dir = p_entry_dir
	travel_dir = p_travel_dir
	waypoints = p_waypoints
	wp_index = 0
	if waypoints.size() > 1:
		global_position = waypoints[0]
		var look_tgt := waypoints[1]
		if global_position.distance_squared_to(look_tgt) > 0.01:
			look_at(Vector3(look_tgt.x, global_position.y, look_tgt.z), Vector3.UP)
		wp_index = 1

## Time-sliced AI evaluation (signals, crosswalk pedestrians, roundabout yield).
func evaluate_ai_slice(grid: CityGridData, signals: TrafficLightController, peds: Array, all_vehicles: Array, bike_pos: Vector3) -> void:
	if waypoints.is_empty() or grid == null:
		_cached_must_yield = false
		return

	# Distant vehicles (> 160m from player) skip expensive cross-checks
	if global_position.distance_squared_to(bike_pos) > 25600.0:
		_cached_must_yield = false
		return

	var must_stop := false
	var cell := grid.get_cell(current_cell.x, current_cell.y)
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() > 0.001:
		fwd = fwd.normalized()

	# 1. Traffic signal & stop-line check before entering intersection
	if cell != null and (cell.feature == CityGridData.RoadFeature.CROSSROAD or cell.feature == CityGridData.RoadFeature.T_JUNCTION):
		var center := grid.cell_to_world_center(cell.gx, cell.gz)
		var flat_from_center := Vector2(global_position.x - center.x, global_position.z - center.z)
		var dist_center := flat_from_center.length()
		var sig := signals.get_signal_for_cell(cell, entry_dir_to_inward_dir(entry_dir))

		# Only stop if approaching stop line (between 10.5m and 22.0m from center, moving toward center)
		var to_center := Vector3(center.x - global_position.x, 0.0, center.z - global_position.z)
		if dist_center > TrafficLightController.INTERSECTION_HALF and dist_center < 23.0 and to_center.dot(fwd) > 0.0:
			if sig != TrafficLightController.SignalState.GREEN:
				must_stop = true
				if not _was_stopped_red:
					red_stop_count += 1
				_was_stopped_red = true
			elif _was_stopped_red:
				_was_stopped_red = false
				green_go_count += 1
		elif _was_stopped_red and sig == TrafficLightController.SignalState.GREEN:
			_was_stopped_red = false
			green_go_count += 1

	# 2. Roundabout entry/exit tracking & yield check (yield only when approaching, never when exiting)
	if cell != null and cell.feature == CityGridData.RoadFeature.ROUNDABOUT:
		var center := grid.cell_to_world_center(cell.gx, cell.gz)
		var d_center := Vector2(global_position.x - center.x, global_position.z - center.z).length()
		var to_center := Vector3(center.x - global_position.x, 0.0, center.z - global_position.z)
		var approaching := to_center.dot(fwd) > 0.0
		if d_center < 19.0:
			if not _was_in_roundabout:
				roundabout_entries += 1
				_was_in_roundabout = true
		elif _was_in_roundabout and d_center > 22.0:
			_was_in_roundabout = false
			roundabout_exits += 1
		elif not _was_in_roundabout and approaching and d_center < 28.0:
			# Approaching roundabout: yield if another car is already inside the ring nearby
			for other in all_vehicles:
				if other == self or not is_instance_valid(other):
					continue
				if other.global_position.distance_squared_to(center) < 361.0 and other.global_position.distance_squared_to(global_position) < 169.0:
					must_stop = true
					break
	elif _was_in_roundabout:
		_was_in_roundabout = false
		roundabout_exits += 1

	# 3. Pedestrian crosswalk yield & safety corridor (never hit pedestrians)
	for ped in peds:
		if not is_instance_valid(ped) or not ped.is_active:
			continue
		var to_ped: Vector3 = ped.global_position - global_position
		to_ped.y = 0.0
		var d_sq := to_ped.length_squared()
		if d_sq < 196.0: # within 14m
			var d := sqrt(d_sq)
			var forward_dot := fwd.dot(to_ped / maxf(d, 0.001))
			# Yield if pedestrian is ahead in our lane/crosswalk corridor
			if forward_dot > 0.65 and d < 12.0:
				var lateral := absf(fwd.cross(to_ped).y)
				if lateral < 3.2 or ped._is_crossing:
					must_stop = true
					pedestrian_yield_count += 1
					break
		if d_sq < 3.24: # < 1.8m collision check
			if not _was_colliding_ped:
				ped_collision_count += 1
			_was_colliding_ped = true
		else:
			_was_colliding_ped = false

	# 4. Cross-traffic / side-approach spacing check (prevent intersection collisions)
	var in_rb := (cell != null and cell.feature == CityGridData.RoadFeature.ROUNDABOUT)
	var spacing_sq := 42.25 if in_rb else 81.0 # 6.5m inside roundabout, 9.0m at intersections
	if not must_stop:
		for other in all_vehicles:
			if other == self or not is_instance_valid(other):
				continue
			var to_other: Vector3 = other.global_position - global_position
			to_other.y = 0.0
			var d_sq := to_other.length_squared()
			if d_sq < spacing_sq:
				var d := sqrt(d_sq)
				if fwd.dot(to_other / maxf(d, 0.001)) > 0.55:
					must_stop = true
					break
				if d < 3.2:
					if not _was_colliding_car:
						car_collision_count += 1
					_was_colliding_car = true
			else:
				_was_colliding_car = false

	_cached_must_yield = must_stop

func _physics_process(delta: float) -> void:
	if waypoints.is_empty():
		return

	var blocked := _cached_must_yield
	if not blocked and front_ray and front_ray.is_colliding():
		var col := front_ray.get_collider()
		if col is CharacterBody3D:
			blocked = true

	# Determine target speed (slow down when approaching intersection/roundabout)
	var target_speed := 0.0 if blocked else cruise_speed
	if not blocked and _manager and "_grid" in _manager and _manager._grid != null:
		var c: CityGridData.CellData = _manager._grid.get_cell(current_cell.x, current_cell.y)
		if c != null and (c.feature == CityGridData.RoadFeature.CROSSROAD or c.feature == CityGridData.RoadFeature.T_JUNCTION or c.feature == CityGridData.RoadFeature.ROUNDABOUT):
			target_speed = cruise_speed * 0.68

	if blocked:
		current_speed = move_toward(current_speed, 0.0, brake_rate * delta)
	else:
		current_speed = move_toward(current_speed, target_speed, accel_rate * delta)

	if wp_index < 0 or wp_index >= waypoints.size():
		if is_instance_valid(_manager) and _manager.has_method("advance_vehicle_route"):
			_manager.advance_vehicle_route(self)
		if wp_index < 0 or wp_index >= waypoints.size():
			waypoints.clear()
			wp_index = 0
			current_speed = 0.0
			velocity = Vector3.ZERO
		return

	var tgt := waypoints[wp_index]
	var to_tgt := Vector3(tgt.x - global_position.x, 0.0, tgt.z - global_position.z)
	var dist := to_tgt.length()

	if dist < 2.2:
		wp_index += 1
		if wp_index >= waypoints.size():
			if _manager and _manager.has_method("advance_vehicle_route"):
				_manager.advance_vehicle_route(self)
			return
		tgt = waypoints[wp_index]
		to_tgt = Vector3(tgt.x - global_position.x, 0.0, tgt.z - global_position.z)
		dist = to_tgt.length()

	if dist > 0.05 and current_speed > 0.05:
		var desired_dir := to_tgt / dist
		var target_yaw := atan2(-desired_dir.x, -desired_dir.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, clampf(8.0 * delta, 0.0, 1.0))

	var fwd := -global_transform.basis.z
	velocity.x = fwd.x * current_speed
	velocity.z = fwd.z * current_speed

	var target_y := tgt.y
	if floor_ray and floor_ray.is_colliding():
		var hit_y := floor_ray.get_collision_point().y
		if absf(hit_y - tgt.y) < 3.5:
			target_y = hit_y
	velocity.y = (target_y - global_position.y) * 10.0

	move_and_slide()

## Helper: converts entry edge (N/S/E/W) to travel direction entering that edge.
static func entry_dir_to_inward_dir(p_entry_dir: int) -> int:
	match p_entry_dir:
		CityGridData.DIR_N: return CityGridData.DIR_S
		CityGridData.DIR_S: return CityGridData.DIR_N
		CityGridData.DIR_E: return CityGridData.DIR_W
		CityGridData.DIR_W: return CityGridData.DIR_E
	return p_entry_dir
