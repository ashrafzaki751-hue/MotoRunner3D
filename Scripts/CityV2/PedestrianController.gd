class_name PedestrianController
extends Node3D

## Lightweight pooled pedestrian agent for CityGen v2.
## Moves along sidewalks, pauses briefly at corners/spots, avoids vehicles/bike without heavy Physics.

enum State {
	IDLE,
	WALK,
	WAIT_CROSSING,
	AVOID_VEHICLE,
	TALK_SOCIAL,
	RUN
}

var ped_id: int = 0
var is_active: bool = false
var state: int = State.IDLE
var walk_speed: float = 1.45
var target_pos: Vector3 = Vector3.ZERO
var move_dir: Vector3 = Vector3.FORWARD
var _state_timer: float = 0.0
var _walk_phase: float = 0.0
var _is_crossing: bool = false

# Visual limbs for subtle procedural walk cycle
var _visual_root: Node3D
var _torso_mesh: MeshInstance3D
var _head_mesh: MeshInstance3D
var _hair_mesh: MeshInstance3D
var _leg_l: MeshInstance3D
var _leg_r: MeshInstance3D
var _arm_l: MeshInstance3D
var _arm_r: MeshInstance3D
var style_hash: int = 0
var talk_events: int = 0

# Telemetry for automated verification
var distance_walked: float = 0.0
var intersection_turns: int = 0
var vehicle_avoids: int = 0
var wait_events: int = 0

func setup_visuals(
	torso_mesh: Mesh,
	head_mesh: Mesh,
	leg_mesh: Mesh,
	arm_mesh: Mesh,
	hair_mesh: Mesh,
	skin_mat: Material,
	pants_mat: Material,
	hair_mat: Material
) -> void:
	if _visual_root != null:
		return
	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)

	_leg_l = MeshInstance3D.new()
	_leg_l.mesh = leg_mesh
	_leg_l.material_override = pants_mat
	_leg_l.position = Vector3(-0.11, 0.42, 0.0)
	_leg_l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_leg_l.visibility_range_end = 95.0
	_visual_root.add_child(_leg_l)

	_leg_r = MeshInstance3D.new()
	_leg_r.mesh = leg_mesh
	_leg_r.material_override = pants_mat
	_leg_r.position = Vector3(0.11, 0.42, 0.0)
	_leg_r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_leg_r.visibility_range_end = 95.0
	_visual_root.add_child(_leg_r)

	_arm_l = MeshInstance3D.new()
	_arm_l.mesh = arm_mesh
	_arm_l.material_override = skin_mat
	_arm_l.position = Vector3(-0.30, 1.12, 0.0)
	_arm_l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arm_l.visibility_range_end = 85.0
	_visual_root.add_child(_arm_l)

	_arm_r = MeshInstance3D.new()
	_arm_r.mesh = arm_mesh
	_arm_r.material_override = skin_mat
	_arm_r.position = Vector3(0.30, 1.12, 0.0)
	_arm_r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arm_r.visibility_range_end = 85.0
	_visual_root.add_child(_arm_r)

	_torso_mesh = MeshInstance3D.new()
	_torso_mesh.mesh = torso_mesh
	_torso_mesh.position = Vector3(0.0, 1.12, 0.0)
	_torso_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_torso_mesh.visibility_range_end = 95.0
	_visual_root.add_child(_torso_mesh)

	_head_mesh = MeshInstance3D.new()
	_head_mesh.mesh = head_mesh
	_head_mesh.material_override = skin_mat
	_head_mesh.position = Vector3(0.0, 1.58, 0.0)
	_head_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_head_mesh.visibility_range_end = 95.0
	_visual_root.add_child(_head_mesh)

	_hair_mesh = MeshInstance3D.new()
	_hair_mesh.mesh = hair_mesh
	_hair_mesh.material_override = hair_mat
	_hair_mesh.position = Vector3(0.0, 1.67, 0.01)
	_hair_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hair_mesh.visibility_range_end = 75.0
	_visual_root.add_child(_hair_mesh)

func apply_appearance(shirt_mat: Material, skin_mat: Material, pants_mat: Material, hair_mat: Material, p_hash: int) -> void:
	style_hash = p_hash
	if _torso_mesh: _torso_mesh.material_override = shirt_mat
	if _head_mesh: _head_mesh.material_override = skin_mat
	if _leg_l: _leg_l.material_override = pants_mat
	if _leg_r: _leg_r.material_override = pants_mat
	if _arm_l: _arm_l.material_override = shirt_mat
	if _arm_r: _arm_r.material_override = shirt_mat
	if _hair_mesh: _hair_mesh.material_override = hair_mat

func apply_shirt_material(shirt_mat: Material) -> void:
	if _torso_mesh:
		_torso_mesh.material_override = shirt_mat
	if _arm_l:
		_arm_l.material_override = shirt_mat
	if _arm_r:
		_arm_r.material_override = shirt_mat

func activate(spawn_pos: Vector3, p_target: Vector3, p_speed: float) -> void:
	is_active = true
	visible = true
	global_position = spawn_pos
	target_pos = p_target
	walk_speed = p_speed
	_is_crossing = false
	state = State.WALK
	_state_timer = 0.0
	var diff := target_pos - global_position
	diff.y = 0.0
	if diff.length_squared() > 0.001:
		move_dir = diff.normalized()
		look_at(global_position + move_dir, Vector3.UP)

func deactivate() -> void:
	is_active = false
	visible = false
	state = State.IDLE
	position = Vector3(0.0, -50.0, 0.0)

## Called every frame for smooth movement, while AI decisions run in time-sliced ticks.
func step_movement(delta: float) -> void:
	if not is_active:
		return

	if state == State.IDLE or state == State.WAIT_CROSSING:
		_reset_limbs(delta)
		return
	if state == State.TALK_SOCIAL:
		_walk_phase += delta * 4.2
		if _leg_l: _leg_l.rotation.x = lerpf(_leg_l.rotation.x, 0.0, minf(delta * 10.0, 1.0))
		if _leg_r: _leg_r.rotation.x = lerpf(_leg_r.rotation.x, 0.0, minf(delta * 10.0, 1.0))
		if _arm_l: _arm_l.rotation.x = sin(_walk_phase) * 0.18 - 0.15
		if _arm_r: _arm_r.rotation.x = cos(_walk_phase * 0.8) * 0.22 - 0.2
		if _head_mesh: _head_mesh.rotation.x = sin(_walk_phase * 0.6) * 0.08
		return

	var step_spd := walk_speed * (1.85 if state == State.AVOID_VEHICLE else (1.55 if state == State.RUN else 1.0))
	var to_target := target_pos - global_position
	to_target.y = 0.0
	var dist := to_target.length()

	if dist > 0.05:
		move_dir = to_target / dist
		var move_vec := move_dir * minf(step_spd * delta, dist)
		global_position += move_vec
		global_position.y = PedestrianNavigation.SIDEWALK_Y
		distance_walked += move_vec.length()

		var look_tgt := global_position + move_dir
		if global_position.distance_squared_to(look_tgt) > 0.001:
			look_at(look_tgt, Vector3.UP)

		_animate_walk(delta, step_spd)
	else:
		_reset_limbs(delta)

## Time-sliced AI tick (called every N frames by PedestrianManager).
func step_ai(slice_dt: float, grid: CityGridData, rng: RandomNumberGenerator, vehicles: Array, bike_pos: Vector3) -> void:
	if not is_active:
		return

	# 1. Vehicle / Bike avoidance check (within 4.8m)
	var danger_pos := _find_nearest_vehicle(vehicles, bike_pos, 4.8)
	if danger_pos != Vector3.INF:
		if state != State.AVOID_VEHICLE:
			vehicle_avoids += 1
			state = State.AVOID_VEHICLE
			_state_timer = 1.1
			var away := global_position - danger_pos
			away.y = 0.0
			if away.length_squared() < 0.01:
				away = -move_dir
			away = away.normalized()
			var evade_pt := global_position + away * 2.4
			evade_pt.y = PedestrianNavigation.SIDEWALK_Y
			if PedestrianNavigation.is_safe_sidewalk_point(evade_pt, grid):
				target_pos = evade_pt
			else:
				state = State.WAIT_CROSSING
				_state_timer = 0.9
		return

	# 2. Handle timers for IDLE / WAIT_CROSSING / AVOID_VEHICLE / TALK_SOCIAL
	if state == State.IDLE or state == State.WAIT_CROSSING or state == State.AVOID_VEHICLE or state == State.TALK_SOCIAL:
		_state_timer -= slice_dt
		if _state_timer <= 0.0:
			state = State.RUN if (_is_crossing or rng.randf() < 0.12) else State.WALK
			_advance_waypoint(grid, rng, vehicles, bike_pos)
		return

	# 3. Check if reached current waypoint
	var flat_dist_sq := Vector2(target_pos.x - global_position.x, target_pos.z - global_position.z).length_squared()
	if flat_dist_sq <= 0.35:
		# Occasional short pause or social idle at intersections/sidewalk points (30% chance)
		if not _is_crossing and rng.randf() < 0.30:
			if rng.randf() < 0.45:
				state = State.TALK_SOCIAL
				_state_timer = rng.randf_range(2.2, 4.5)
				talk_events += 1
			else:
				state = State.IDLE
				_state_timer = rng.randf_range(1.2, 2.8)
				wait_events += 1
			return
		_advance_waypoint(grid, rng, vehicles, bike_pos)

func _advance_waypoint(grid: CityGridData, rng: RandomNumberGenerator, vehicles: Array, bike_pos: Vector3) -> void:
	var nxt := PedestrianNavigation.pick_next_waypoint(global_position, move_dir, grid, rng, vehicles, bike_pos)
	if nxt.is_empty():
		state = State.IDLE
		_state_timer = 1.0
		return
	target_pos = nxt["pos"]
	_is_crossing = nxt["is_crossing"]
	intersection_turns += 1

func _find_nearest_vehicle(vehicles: Array, bike_pos: Vector3, radius: float) -> Vector3:
	var r_sq := radius * radius
	var best := Vector3.INF
	var best_sq := r_sq

	var b_sq := global_position.distance_squared_to(bike_pos)
	if b_sq < best_sq:
		best_sq = b_sq
		best = bike_pos

	for v in vehicles:
		if is_instance_valid(v):
			var d_sq := global_position.distance_squared_to(v.global_position)
			if d_sq < best_sq:
				best_sq = d_sq
				best = v.global_position
	return best

func _animate_walk(delta: float, spd: float) -> void:
	_walk_phase += delta * spd * 5.5
	var swing := sin(_walk_phase) * 0.45
	if _leg_l:
		_leg_l.rotation.x = swing
	if _leg_r:
		_leg_r.rotation.x = -swing
	if _arm_l:
		_arm_l.rotation.x = -swing * 0.85
	if _arm_r:
		_arm_r.rotation.x = swing * 0.85
	if _head_mesh:
		_head_mesh.rotation.x = lerpf(_head_mesh.rotation.x, 0.0, minf(delta * 8.0, 1.0))

func _reset_limbs(delta: float) -> void:
	var t := minf(delta * 10.0, 1.0)
	if _leg_l: _leg_l.rotation.x = lerpf(_leg_l.rotation.x, 0.0, t)
	if _leg_r: _leg_r.rotation.x = lerpf(_leg_r.rotation.x, 0.0, t)
	if _arm_l: _arm_l.rotation.x = lerpf(_arm_l.rotation.x, 0.0, t)
	if _arm_r: _arm_r.rotation.x = lerpf(_arm_r.rotation.x, 0.0, t)
	if _head_mesh: _head_mesh.rotation.x = lerpf(_head_mesh.rotation.x, 0.0, t)
