class_name TrafficVehicleV2
extends CharacterBody3D

## Pooled autonomous traffic vehicle for CityGen v2.
## Follows right-hand lane waypoints (±4.0m) extracted from CityGridData,
## stops behind other vehicles/bike via RayCast3D, and handles ramps/bridges.

@export var cruise_speed: float = 13.5 # ~48 km/h urban traffic speed
@export var accel_rate: float = 10.0
@export var brake_rate: float = 22.0

var vehicle_id: int = 0
var current_cell: Vector2i = Vector2i(-1, -1)
var entry_dir: int = 0
var travel_dir: int = 0

var waypoints: Array[Vector3] = []
var wp_index: int = 0
var current_speed: float = 0.0
var is_stopped_for_obstacle: bool = false
var stop_count: int = 0
var bike_collision_count: int = 0

var model_root: Node3D
var front_ray: RayCast3D
var floor_ray: RayCast3D
var _was_stopped: bool = false
var _was_colliding_bike: bool = false
var _manager = null

func _ready() -> void:
	collision_layer = 2
	collision_mask = 1 | 2

	var col := CollisionShape3D.new()
	var shp := BoxShape3D.new()
	shp.size = Vector3(2.1, 1.7, 4.4)
	col.shape = shp
	col.position = Vector3(0.0, 0.9, 0.0)
	add_child(col)

	model_root = Node3D.new()
	model_root.name = "ModelRoot"
	add_child(model_root)

	# Forward obstacle detector (11.5m ahead along -Z)
	front_ray = RayCast3D.new()
	front_ray.position = Vector3(0.0, 0.85, -2.3)
	front_ray.target_position = Vector3(0.0, 0.0, -11.5)
	front_ray.collide_with_bodies = true
	front_ray.collision_mask = 1 | 2
	front_ray.add_exception(self)
	add_child(front_ray)

	# Short ground/bridge/ramp detector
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

func _physics_process(delta: float) -> void:
	if waypoints.is_empty():
		return

	# Check obstacle ahead
	var blocked := false
	if front_ray and front_ray.is_colliding():
		var collider := front_ray.get_collider()
		if collider is CharacterBody3D:
			blocked = true

	is_stopped_for_obstacle = blocked
	if blocked:
		if not _was_stopped:
			stop_count += 1
		_was_stopped = true
		current_speed = move_toward(current_speed, 0.0, brake_rate * delta)
	else:
		_was_stopped = false
		current_speed = move_toward(current_speed, cruise_speed, accel_rate * delta)

	# Steer toward current waypoint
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
		var cur_fwd := -global_transform.basis.z
		cur_fwd.y = 0.0
		if cur_fwd.length_squared() > 0.001:
			cur_fwd = cur_fwd.normalized()
		var target_yaw := atan2(-desired_dir.x, -desired_dir.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, clampf(7.5 * delta, 0.0, 1.0))

	# Horizontal velocity
	var fwd := -global_transform.basis.z
	velocity.x = fwd.x * current_speed
	velocity.z = fwd.z * current_speed

	# Follow waypoint / ground elevation smoothly (ramps & bridges)
	var target_y := tgt.y
	if floor_ray and floor_ray.is_colliding():
		var hit_y := floor_ray.get_collision_point().y
		if absf(hit_y - tgt.y) < 3.5:
			target_y = hit_y
	velocity.y = (target_y - global_position.y) * 10.0

	move_and_slide()

	# Detect collision with bike
	var hit_bike := false
	for i in range(get_slide_collision_count()):
		var col := get_slide_collision(i)
		if col and col.get_collider() != null and col.get_collider().name == "BikeV2":
			hit_bike = true
			break
	if hit_bike:
		if not _was_colliding_bike:
			bike_collision_count += 1
		_was_colliding_bike = true
	else:
		_was_colliding_bike = false
