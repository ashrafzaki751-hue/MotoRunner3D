class_name HeroControllerV3
extends CharacterBody3D

## Independent Third-Person Human Hero Controller (CharacterBody3D).
## Features natural velocity/gravity jump arc (anticipation -> airborne -> landing recovery),
## SpringArm3D camera anti-clipping, and real-bone seated motorcycle pose.

enum JumpPhase {
	NONE,
	ANTICIPATION,
	AIRBORNE,
	LANDING
}

@export var hero_scene_path: String = "res://Assets/Heroes/GTA_Male_Hero.glb"
@export var model_scale: float = 0.90 # Scales ~2.04m GLB to ~1.84m realistic human height
@export var walk_speed: float = 3.2
@export var run_speed: float = 6.8
@export var jump_velocity: float = 6.8
@export var gravity: float = 20.0
@export var turn_speed: float = 10.0

# Locomotion sync (Phase 6): measured native ground speeds of the in-place
# Mixamo clips (hero_audit.md §2.3 — Walk ≈1.70 m/s, Run ≈2.27 m/s).
# Playback scale = actual horizontal speed / native clip speed, so the
# feet track the ground instead of skating. Gameplay speeds are unchanged.
const WALK_CLIP_NATIVE_SPEED := 1.70
const RUN_CLIP_NATIVE_SPEED := 2.27
const WALK_SCALE_MIN := 0.60
const WALK_SCALE_MAX := 2.05 # full sync at the 3.4 m/s walk speed (2.00)
const RUN_SCALE_MIN := 0.60
const RUN_SCALE_MAX := 2.60 # capped: full sync at 7.4 m/s would need 3.26x
							# (~8.9 steps/s on this clip — mechanically absurd);
							# residual slide at top speed ≈20% (was ≈68%)

var model_root: Node3D
var camera_pivot: Node3D
var spring_arm: SpringArm3D
var camera: Camera3D
var _col_shape: CollisionShape3D
var _anim_player: AnimationPlayer
var _skeleton: Skeleton3D
var _current_anim: String = ""

var control_enabled: bool = true
var is_seated: bool = false
var jump_phase: int = JumpPhase.NONE
var _jump_timer: float = 0.0
var _was_in_air: bool = false
var _cam_yaw: float = 0.0
var _cam_pitch: float = -0.22

# Optional scripted/touch/combat inputs
var use_auto_input: bool = false
var auto_move_input: Vector2 = Vector2.ZERO
var auto_sprint: bool = false
var auto_jump: bool = false
var touch_move_input: Vector2 = Vector2.ZERO
var touch_sprint: bool = false
var touch_jump: bool = false
var camera_sensitivity: float = 1.0
var action_pose: String = ""
var action_pose_timer: float = 0.0

# Telemetry
var walk_distance: float = 0.0
var jump_count: int = 0
var landing_count: int = 0
var anims_played: Dictionary = {}

func _ready() -> void:
	collision_layer = 4
	collision_mask = 1 | 2
	floor_max_angle = deg_to_rad(45.0)
	floor_snap_length = 0.32
	floor_constant_speed = true

	_col_shape = CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.34
	cap.height = 1.78
	_col_shape.shape = cap
	_col_shape.position = Vector3(0.0, 0.89, 0.0)
	add_child(_col_shape)

	model_root = Node3D.new()
	model_root.name = "ModelRoot"
	add_child(model_root)
	_load_hero_model(hero_scene_path)

	camera_pivot = Node3D.new()
	camera_pivot.name = "HeroCameraPivot"
	camera_pivot.position = Vector3(0.0, 1.56, 0.0)
	add_child(camera_pivot)

	spring_arm = SpringArm3D.new()
	spring_arm.name = "HeroSpringArm"
	spring_arm.position = Vector3(0.32, 0.0, 0.0) # Subtle GTA over-the-shoulder offset
	spring_arm.spring_length = 4.0
	spring_arm.margin = 0.28
	spring_arm.collision_mask = 1 | 2 # Collides with buildings/ground (1) AND vehicles (2)
	spring_arm.add_excluded_object(get_rid())
	spring_arm.rotation.x = _cam_pitch
	camera_pivot.add_child(spring_arm)

	camera = Camera3D.new()
	camera.name = "HeroCamera"
	camera.fov = 62.0
	camera.far = 900.0
	spring_arm.add_child(camera)

func _load_hero_model(path: String) -> void:
	for ch in model_root.get_children():
		ch.queue_free()
	var sc: PackedScene = load(path)
	if sc == null:
		printerr("HeroControllerV3: Failed to load hero model at ", path)
		return
	var inst := sc.instantiate()
	inst.scale = Vector3(model_scale, model_scale, model_scale)
	inst.rotation_degrees.y = 180.0 # GLB faces +Z; Godot forward is -Z
	model_root.add_child(inst)

	_skeleton = _find_node_of_class(inst, "Skeleton3D")
	_anim_player = _find_node_of_class(inst, "AnimationPlayer")
	if _anim_player:
		for a_name in ["Idle", "Walk", "Run"]:
			if _anim_player.has_animation(a_name):
				var anim := _anim_player.get_animation(a_name)
				anim.loop_mode = Animation.LOOP_LINEAR
		_play_anim("Idle")

var _hero_cam_touch_idx: int = -1

func _unhandled_input(event: InputEvent) -> void:
	if not control_enabled or is_seated:
		_hero_cam_touch_idx = -1
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			var vp_w := get_viewport().get_visible_rect().size.x
			if _hero_cam_touch_idx == -1 and event.position.x >= vp_w * 0.45:
				_hero_cam_touch_idx = event.index
		elif event.index == _hero_cam_touch_idx:
			_hero_cam_touch_idx = -1
	elif event is InputEventScreenDrag and event.index == _hero_cam_touch_idx:
		_cam_yaw -= event.relative.x * 0.005 * camera_sensitivity
		_cam_pitch = clampf(_cam_pitch - event.relative.y * 0.004 * camera_sensitivity, -0.78, 0.28)
		_sync_camera_angles()
	elif event is InputEventMouseMotion and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)):
		_cam_yaw -= event.relative.x * 0.004 * camera_sensitivity
		_cam_pitch = clampf(_cam_pitch - event.relative.y * 0.0035 * camera_sensitivity, -0.78, 0.28)
		_sync_camera_angles()

func _sync_camera_angles() -> void:
	if camera_pivot:
		camera_pivot.rotation.y = _cam_yaw
	if spring_arm:
		spring_arm.rotation.x = _cam_pitch

func _physics_process(delta: float) -> void:
	if is_seated:
		return

	var on_floor := is_on_floor()
	if not on_floor:
		velocity.y -= gravity * delta
		_was_in_air = true
		if jump_phase != JumpPhase.AIRBORNE:
			jump_phase = JumpPhase.AIRBORNE
	elif _was_in_air:
		_was_in_air = false
		jump_phase = JumpPhase.LANDING
		_jump_timer = 0.14
		landing_count += 1

	var input_vec := Vector2.ZERO
	var sprinting := false
	var want_jump := false

	if control_enabled:
		if use_auto_input:
			input_vec = auto_move_input
			sprinting = auto_sprint
			want_jump = auto_jump
			auto_jump = false
		else:
			if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
				input_vec.y -= 1.0
			if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
				input_vec.y += 1.0
			if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
				input_vec.x -= 1.0
			if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
				input_vec.x += 1.0
			sprinting = Input.is_key_pressed(KEY_SHIFT) or touch_sprint
			want_jump = Input.is_key_pressed(KEY_SPACE) or touch_jump
			touch_jump = false
			if input_vec.length_squared() < 0.01 and touch_move_input.length_squared() > 0.01:
				input_vec = touch_move_input
			# Gamepad / Controller support
			var joy_x := Input.get_joy_axis(0, JOY_AXIS_LEFT_X)
			var joy_y := Input.get_joy_axis(0, JOY_AXIS_LEFT_Y)
			if absf(joy_x) > 0.18 or absf(joy_y) > 0.18:
				input_vec = Vector2(joy_x, joy_y)
			var rjoy_x := Input.get_joy_axis(0, JOY_AXIS_RIGHT_X)
			if absf(rjoy_x) > 0.18:
				_cam_yaw -= rjoy_x * 2.2 * camera_sensitivity * delta
			if Input.is_joy_button_pressed(0, JOY_BUTTON_A):
				want_jump = true

	if camera_pivot:
		camera_pivot.rotation.y = _cam_yaw

	# Jump initiation: brief anticipation -> velocity impulse
	if want_jump and on_floor and (jump_phase == JumpPhase.NONE or jump_phase == JumpPhase.LANDING):
		jump_phase = JumpPhase.ANTICIPATION
		_jump_timer = 0.07

	if jump_phase == JumpPhase.ANTICIPATION:
		_jump_timer -= delta
		if _jump_timer <= 0.0:
			velocity.y = jump_velocity
			jump_phase = JumpPhase.AIRBORNE
			jump_count += 1
			_was_in_air = true
	elif jump_phase == JumpPhase.LANDING:
		_jump_timer -= delta
		if _jump_timer <= 0.0:
			jump_phase = JumpPhase.NONE

	var move_dir := Vector3.ZERO
	if input_vec.length_squared() > 0.01:
		input_vec = input_vec.normalized()
		var cam_basis := Basis(Vector3.UP, _cam_yaw)
		move_dir = (cam_basis * Vector3(input_vec.x, 0.0, input_vec.y)).normalized()

	var target_spd := (run_speed if sprinting else walk_speed) if move_dir.length_squared() > 0.01 else 0.0
	var accel := 12.0 if not on_floor else 28.0
	velocity.x = move_toward(velocity.x, move_dir.x * target_spd, accel * delta)
	velocity.z = move_toward(velocity.z, move_dir.z * target_spd, accel * delta)

	var prev_pos := global_position
	move_and_slide()
	var moved := Vector2(global_position.x - prev_pos.x, global_position.z - prev_pos.z).length()
	walk_distance += moved

	if move_dir.length_squared() > 0.01 and model_root:
		var target_yaw := atan2(-move_dir.x, -move_dir.z)
		model_root.rotation.y = lerp_angle(model_root.rotation.y, target_yaw, clampf(turn_speed * delta, 0.0, 1.0))

	_update_locomotion_and_jump_pose(delta)
	if action_pose_timer > 0.0:
		action_pose_timer -= delta
		_apply_action_pose_overlay()
		if action_pose_timer <= 0.0:
			action_pose = ""
			if _skeleton:
				_skeleton.reset_bone_poses()

func _update_locomotion_and_jump_pose(delta: float) -> void:
	if jump_phase != JumpPhase.NONE:
		if _anim_player and _anim_player.is_playing():
			_anim_player.pause()
		if _skeleton:
			_skeleton.reset_bone_poses()
		if jump_phase == JumpPhase.ANTICIPATION:
			_apply_crouch_pose(0.50)
		elif jump_phase == JumpPhase.AIRBORNE:
			if velocity.y > 0.5:
				_apply_airborne_pose(true)
			else:
				_apply_airborne_pose(false)
		elif jump_phase == JumpPhase.LANDING:
			_apply_crouch_pose(0.55)
		if model_root:
			model_root.position.y = 0.0 # Prevent feet from ever sinking below collision plane
		return

	if model_root:
		model_root.position.y = 0.0
	if _skeleton:
		_skeleton.reset_bone_poses()

	var horiz_spd := Vector2(velocity.x, velocity.z).length()
	var target_anim := "Idle"
	if horiz_spd > walk_speed + 1.1:
		target_anim = "Run"
		if _anim_player:
			_anim_player.speed_scale = clampf(horiz_spd / RUN_CLIP_NATIVE_SPEED, RUN_SCALE_MIN, RUN_SCALE_MAX)
		if model_root:
			model_root.rotation.z = lerpf(model_root.rotation.z, 0.0, clampf(8.0 * delta, 0.0, 1.0))
	elif horiz_spd > 0.35:
		target_anim = "Walk"
		if _anim_player:
			_anim_player.speed_scale = clampf(horiz_spd / WALK_CLIP_NATIVE_SPEED, WALK_SCALE_MIN, WALK_SCALE_MAX)
		if model_root:
			model_root.rotation.z = lerpf(model_root.rotation.z, 0.0, clampf(8.0 * delta, 0.0, 1.0))
	else:
		target_anim = "Idle"
		if _anim_player:
			_anim_player.speed_scale = 1.0
		# Organic procedural breathing, natural weight shifting & subtle look-around during Idle
		if _skeleton and is_on_floor():
			var t := float(Time.get_ticks_msec()) * 0.001
			var weight_shift := sin(t * 0.65)
			_rotate_bone_local("Hips", Vector3(0.0, weight_shift * 0.025, weight_shift * 0.018))
			_rotate_bone_local("Spine", Vector3(sin(t * 2.1) * 0.024, 0.0, -weight_shift * 0.014))
			_rotate_bone_local("Spine1", Vector3(sin(t * 2.1) * 0.016, 0.0, 0.0))
			_rotate_bone_local("LeftShoulder", Vector3(0.0, 0.0, sin(t * 2.1) * 0.014))
			_rotate_bone_local("RightShoulder", Vector3(0.0, 0.0, -sin(t * 2.1) * 0.014))
			_rotate_bone_local("Head", Vector3(cos(t * 0.9) * 0.016, sin(t * 0.55) * 0.042, 0.0))

	_play_anim(target_anim, true)

func reset_on_foot_after_exit(facing_yaw: float) -> void:
	rotation = Vector3.ZERO
	velocity = Vector3.ZERO
	touch_move_input = Vector2.ZERO
	touch_sprint = false
	touch_jump = false
	auto_move_input = Vector2.ZERO
	auto_sprint = false
	auto_jump = false
	jump_phase = JumpPhase.NONE
	_was_in_air = false
	_jump_timer = 0.0
	action_pose = ""
	action_pose_timer = 0.0
	_cam_yaw = facing_yaw
	_sync_camera_angles()
	if model_root:
		model_root.rotation = Vector3(0.0, facing_yaw, 0.0)
	if _skeleton:
		_skeleton.reset_bone_poses()
	_play_anim("Idle")

func set_seated_mode(seated: bool, seat_anchor: Node3D = null) -> void:
	is_seated = seated
	jump_phase = JumpPhase.NONE
	_was_in_air = false
	if _col_shape:
		_col_shape.disabled = seated
	if seated and seat_anchor != null:
		velocity = Vector3.ZERO
		global_transform = seat_anchor.global_transform
		if model_root:
			model_root.position = Vector3.ZERO
			model_root.rotation = Vector3.ZERO
		if _anim_player and _anim_player.is_playing():
			_anim_player.pause()
		_apply_seated_pose(true)
	else:
		_apply_seated_pose(false)
		if model_root:
			model_root.position = Vector3.ZERO
			model_root.rotation = Vector3.ZERO
		_play_anim("Idle", true)

func _apply_crouch_pose(amount: float) -> void:
	if _skeleton == null:
		return
	_rotate_bone_local("Spine", Vector3(0.18 * amount, 0.0, 0.0))
	_rotate_bone_local("LeftUpLeg", Vector3(-0.55 * amount, 0.0, 0.0))
	_rotate_bone_local("RightUpLeg", Vector3(-0.55 * amount, 0.0, 0.0))
	_rotate_bone_local("LeftLeg", Vector3(0.95 * amount, 0.0, 0.0))
	_rotate_bone_local("RightLeg", Vector3(0.95 * amount, 0.0, 0.0))

func _apply_airborne_pose(rising: bool) -> void:
	if _skeleton == null:
		return
	if rising:
		_rotate_bone_local("LeftUpLeg", Vector3(-0.55, 0.0, 0.05))
		_rotate_bone_local("LeftLeg", Vector3(0.85, 0.0, 0.0))
		_rotate_bone_local("RightUpLeg", Vector3(-0.20, 0.0, -0.05))
		_rotate_bone_local("RightLeg", Vector3(0.35, 0.0, 0.0))
		_rotate_bone_local("LeftArm", Vector3(-0.45, 0.0, 0.35))
		_rotate_bone_local("RightArm", Vector3(-0.45, 0.0, -0.35))
	else:
		_rotate_bone_local("LeftUpLeg", Vector3(-0.28, 0.0, 0.05))
		_rotate_bone_local("LeftLeg", Vector3(0.45, 0.0, 0.0))
		_rotate_bone_local("RightUpLeg", Vector3(-0.35, 0.0, -0.05))
		_rotate_bone_local("RightLeg", Vector3(0.50, 0.0, 0.0))
		_rotate_bone_local("LeftArm", Vector3(-0.25, 0.0, 0.25))
		_rotate_bone_local("RightArm", Vector3(-0.25, 0.0, -0.25))

func _apply_seated_pose(seated: bool) -> void:
	if _skeleton == null:
		return
	_skeleton.reset_bone_poses()
	if not seated:
		return
	# Sport-motorcycle riding pose (in GLB space: +Z is bike forward -Z, -Z is bike backward +Z)
	_rotate_bone_local("Hips", Vector3(0.15, 0.0, 0.0))
	_rotate_bone_local("Spine", Vector3(0.28, 0.0, 0.0))
	_rotate_bone_local("Spine1", Vector3(0.20, 0.0, 0.0))
	_rotate_bone_local("Head", Vector3(-0.35, 0.0, 0.0))
	# Thighs forward & outward to straddle tank, knees bent down to footrests
	_rotate_bone_local("LeftUpLeg", Vector3(1.12, 0.0, 0.28))
	_rotate_bone_local("RightUpLeg", Vector3(1.12, 0.0, -0.28))
	_rotate_bone_local("LeftLeg", Vector3(-1.38, 0.0, 0.0))
	_rotate_bone_local("RightLeg", Vector3(-1.38, 0.0, 0.0))
	_rotate_bone_local("LeftFoot", Vector3(0.25, 0.0, 0.0))
	_rotate_bone_local("RightFoot", Vector3(0.25, 0.0, 0.0))
	# Arms forward & slightly inward to grip handlebars
	_rotate_bone_local("LeftArm", Vector3(0.55, 0.72, 0.68))
	_rotate_bone_local("RightArm", Vector3(0.55, -0.72, -0.68))
	_rotate_bone_local("LeftForeArm", Vector3(0.38, 0.0, 0.0))
	_rotate_bone_local("RightForeArm", Vector3(0.38, 0.0, 0.0))

## Round 6: car-driver seated pose. The generic seated pose above is
## a sport-bike crouch (knees splayed to straddle a tank) — wrong
## inside a car. This variant: thighs forward together, shins down
## toward the pedals, modest torso lean, hands forward to the steering
## wheel. Applied once on car entry (after set_seated_mode(true,
## anchor) pauses the AnimationPlayer); the bone poses persist for
## the whole drive because hero physics is gated off while seated.
## Torso lean is kept close to the bike pose so the head stays at
## ~1.69 m above the hero origin — with the seat glue offset in
## TrafficVehicleV4.get_driver_pose_world_pos() the driver's head
## clears even the lowest roof (sports, 1.205 m) with margin.
func apply_car_seated_pose() -> void:
	if _skeleton == null:
		return
	_skeleton.reset_bone_poses()
	_rotate_bone_local("Hips", Vector3(0.10, 0.0, 0.0))
	_rotate_bone_local("Spine", Vector3(0.26, 0.0, 0.0))
	_rotate_bone_local("Spine1", Vector3(0.18, 0.0, 0.0))
	_rotate_bone_local("Head", Vector3(-0.30, 0.0, 0.0))
	# Thighs forward together (no straddle), shins down to the pedals
	_rotate_bone_local("LeftUpLeg", Vector3(1.02, 0.0, 0.06))
	_rotate_bone_local("RightUpLeg", Vector3(1.02, 0.0, -0.06))
	_rotate_bone_local("LeftLeg", Vector3(-1.12, 0.0, 0.0))
	_rotate_bone_local("RightLeg", Vector3(-1.12, 0.0, 0.0))
	_rotate_bone_local("LeftFoot", Vector3(0.20, 0.0, 0.0))
	_rotate_bone_local("RightFoot", Vector3(0.20, 0.0, 0.0))
	# Arms forward and slightly down to the steering wheel
	_rotate_bone_local("LeftArm", Vector3(0.55, 0.30, 0.30))
	_rotate_bone_local("RightArm", Vector3(0.55, -0.30, -0.30))
	_rotate_bone_local("LeftForeArm", Vector3(0.38, 0.0, 0.0))
	_rotate_bone_local("RightForeArm", Vector3(0.38, 0.0, 0.0))

func _rotate_bone_local(bone_name: String, euler_rad: Vector3) -> void:
	var idx := _skeleton.find_bone(bone_name)
	if idx < 0:
		return
	var rest := _skeleton.get_bone_rest(idx)
	var rot_q := Quaternion.from_euler(euler_rad)
	_skeleton.set_bone_pose_rotation(idx, rest.basis.get_rotation_quaternion() * rot_q)

func set_action_pose(pose_name: String, duration: float = 0.35) -> void:
	action_pose = pose_name
	action_pose_timer = duration

func _apply_action_pose_overlay() -> void:
	if _skeleton == null or action_pose == "":
		return
	match action_pose:
		"door_reach":
			_rotate_bone_local("RightArm", Vector3(-0.95, 0.0, -0.25))
			_rotate_bone_local("RightForeArm", Vector3(-0.45, 0.0, 0.0))
		"pull_out":
			_rotate_bone_local("LeftArm", Vector3(-0.85, 0.35, 0.25))
			_rotate_bone_local("RightArm", Vector3(-0.85, -0.35, -0.25))
		"driving":
			_rotate_bone_local("LeftArm", Vector3(-0.95, 0.25, 0.15))
			_rotate_bone_local("RightArm", Vector3(-0.95, -0.25, -0.15))
			_rotate_bone_local("LeftForeArm", Vector3(-0.45, 0.0, 0.0))
			_rotate_bone_local("RightForeArm", Vector3(-0.45, 0.0, 0.0))
		"punch":
			_rotate_bone_local("RightArm", Vector3(-1.35, 0.0, -0.15))
			_rotate_bone_local("RightForeArm", Vector3(-0.20, 0.0, 0.0))
		"aim":
			_rotate_bone_local("RightArm", Vector3(-1.30, 0.0, -0.10))
			_rotate_bone_local("LeftArm", Vector3(-1.10, 0.45, 0.15))
		"block":
			_rotate_bone_local("LeftArm", Vector3(-1.05, 0.55, 0.35))
			_rotate_bone_local("RightArm", Vector3(-1.05, -0.55, -0.35))

func _play_anim(anim_name: String, force_resume: bool = false) -> void:
	if _anim_player == null:
		return
	if _current_anim == anim_name and not (force_resume and not _anim_player.is_playing()):
		return
	if _anim_player.has_animation(anim_name):
		var blend_time := 0.25 if (_current_anim == "Idle" or anim_name == "Idle") else 0.20
		_anim_player.play(anim_name, blend_time)
		_current_anim = anim_name
		anims_played[anim_name] = anims_played.get(anim_name, 0) + 1

func get_current_anim() -> String:
	return _current_anim

func get_bone_count() -> int:
	return _skeleton.get_bone_count() if _skeleton else 0

func _find_node_of_class(node: Node, cls_name: String):
	if node.get_class() == cls_name:
		return node
	for ch in node.get_children():
		var res = _find_node_of_class(ch, cls_name)
		if res != null:
			return res
	return null
