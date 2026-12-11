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
# Polish items 3+4 (measured, test_polish34_measure.gd): the old default
# gait was a 3.4 m/s "walk" on the Walk clip at 2.00x playback — legs
# churning, ground crawling (treadmill feel in a huge-scale city), and
# sprint hid behind Shift. Now: true walk 2.5 (partial analog/touch
# tilt), default full-input JOG 4.3 on the Run clip (GTA-style), sprint
# 7.0. Jump was apex 1.21 m (superhuman); now ~0.57 m, ~0.65 s airtime.
@export var walk_speed: float = 2.5
@export var jog_speed: float = 4.3
@export var run_speed: float = 7.0
@export var jump_velocity: float = 3.16
@export var gravity: float = 9.6 # rise gravity; fall is multiplied below
@export var fall_gravity_mult: float = 1.35
@export var turn_speed: float = 18.0

# Locomotion sync (Phase 6): measured native ground speeds of the in-place
# Mixamo clips (hero_audit.md §2.3 — Walk ≈1.70 m/s, Run ≈2.27 m/s).
# Playback scale = actual horizontal speed / native clip speed, so the
# feet track the ground instead of skating. Gameplay speeds are unchanged.
const WALK_CLIP_NATIVE_SPEED := 1.70
const RUN_CLIP_NATIVE_SPEED := 2.27
const WALK_SCALE_MIN := 0.60
const WALK_SCALE_MAX := 1.75 # full sync through the whole walk range
							# (2.5 m/s walk = 1.47x; clip hands over to Run ~3.0)
const RUN_SCALE_MIN := 0.60
const RUN_SCALE_MAX := 2.85 # jog 4.3 syncs exactly (1.89x, 0% slide);
							# sprint 7.0 would need 3.08x (~8.4 steps/s —
							# cartoonish), cap leaves ≈7.6% slide (was 20.2%)
const GROUND_ACCEL := 34.0 # full jog in ~0.12 s, crisp stops/reversals
const AIR_ACCEL := 10.0 # steerable in air, momentum mostly preserved
const TERMINAL_FALL_SPEED := 24.0
const COYOTE_TIME := 0.09
const JUMP_BUFFER_TIME := 0.12
const JUMP_ANTICIPATION_TIME := 0.045
const LANDING_TIME := 0.11 # crouch pose only; movement never blocked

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
var _coyote_timer: float = 0.0
var _jump_buffer_timer: float = 0.0
var _jump_held_prev: bool = false
var _base_fov: float = 62.0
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
	_base_fov = camera.fov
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
		# Snappier fall than rise: no float at apex, believable arc.
		var g := gravity * (fall_gravity_mult if velocity.y < 0.0 else 1.0)
		velocity.y = maxf(velocity.y - g * delta, -TERMINAL_FALL_SPEED)
		_was_in_air = true
		_coyote_timer = maxf(_coyote_timer - delta, 0.0)
		if jump_phase != JumpPhase.AIRBORNE:
			jump_phase = JumpPhase.AIRBORNE
	else:
		_coyote_timer = COYOTE_TIME
		# Grounded stick velocity. Previously the landing fall speed was
		# retained while grounded, so walking off a ledge could start
		# with a huge downward velocity (sudden illogical drop).
		if jump_phase != JumpPhase.ANTICIPATION and velocity.y < -2.0:
			velocity.y = -2.0
		if _was_in_air:
			_was_in_air = false
			jump_phase = JumpPhase.LANDING
			_jump_timer = LANDING_TIME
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

	# Jump: edge-triggered (holding Space no longer bunny-hops), with a
	# short input buffer + coyote time so presses near landing/ledge
	# edges still register. Brief anticipation crouch -> impulse.
	if want_jump and not _jump_held_prev:
		_jump_buffer_timer = JUMP_BUFFER_TIME
	_jump_held_prev = want_jump
	_jump_buffer_timer = maxf(_jump_buffer_timer - delta, 0.0)
	if _jump_buffer_timer > 0.0 and (on_floor or _coyote_timer > 0.0) \
			and (jump_phase == JumpPhase.NONE or jump_phase == JumpPhase.LANDING):
		_jump_buffer_timer = 0.0
		_coyote_timer = 0.0
		jump_phase = JumpPhase.ANTICIPATION
		_jump_timer = JUMP_ANTICIPATION_TIME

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
	var input_mag := clampf(input_vec.length(), 0.0, 1.0)
	if input_vec.length_squared() > 0.01:
		var cam_basis := Basis(Vector3.UP, _cam_yaw)
		move_dir = (cam_basis * Vector3(input_vec.x, 0.0, input_vec.y)).normalized()

	# Analog magnitude now matters (it was normalized away): partial
	# stick/joystick tilt walks (2.5), full input jogs (4.3), Shift
	# sprints (7.0). Keyboard W is full magnitude, so the default gait
	# Ashraf actually uses got faster, not slower.
	var gait_spd := run_speed if sprinting else lerpf(walk_speed, jog_speed, smoothstep(0.45, 0.95, input_mag))
	var target_spd := gait_spd if move_dir.length_squared() > 0.01 else 0.0
	var accel := AIR_ACCEL if not on_floor else GROUND_ACCEL
	velocity.x = move_toward(velocity.x, move_dir.x * target_spd, accel * delta)
	velocity.z = move_toward(velocity.z, move_dir.z * target_spd, accel * delta)

	var prev_pos := global_position
	move_and_slide()
	var moved := Vector2(global_position.x - prev_pos.x, global_position.z - prev_pos.z).length()
	walk_distance += moved

	# Subtle FOV widening with speed: in this huge-scale city a fixed
	# FOV made even 3.4 m/s read as slow. +~1 deg at jog, +4 at sprint.
	if camera:
		var hspd := Vector2(velocity.x, velocity.z).length()
		var target_fov := _base_fov + 4.0 * smoothstep(3.0, run_speed, hspd)
		camera.fov = lerpf(camera.fov, target_fov, clampf(5.0 * delta, 0.0, 1.0))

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
	# Run clip from jog speed up; hysteresis so accel/decel through the
	# boundary does not flap between clips.
	var run_threshold := 2.6 if _current_anim == "Run" else 3.0
	if horiz_spd > run_threshold:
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
	elif seated:
		# Polish item 2: seated without an anchor used to fall into the
		# on-foot branch (Idle clip, standing pose) — the scooter rider
		# stood upright on the seat. Seat him properly instead.
		velocity = Vector3.ZERO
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

## Polish items 2+6: seated poses as blendable bone targets.
## Measured with test_polish26_pose.gd (bone positions rel. hero origin,
## forward = -Z): positive arm/leg X rotation swings the limb FORWARD.
## The old bike pose left hands 0.51 m ahead of the origin at grip
## height but 0.25 m short of the bars once anchored, and feet dangling
## at y 0.25; the values below put hands on the grips and feet up/back
## on the pegs. Blending captures the live standing/walking pose first,
## so mount/entry transitions ease instead of snapping from a frozen
## pose (the instant teleport-flip Ashraf read as "mounting backwards").
const POSE_BIKE := {
	"Hips": Vector3(0.15, 0.0, 0.0), "Spine": Vector3(0.30, 0.0, 0.0),
	"Spine1": Vector3(0.20, 0.0, 0.0), "Head": Vector3(-0.38, 0.0, 0.0),
	"LeftUpLeg": Vector3(1.25, 0.0, 0.28), "RightUpLeg": Vector3(1.25, 0.0, -0.28),
	"LeftLeg": Vector3(-1.55, 0.0, 0.0), "RightLeg": Vector3(-1.55, 0.0, 0.0),
	"LeftFoot": Vector3(0.25, 0.0, 0.0), "RightFoot": Vector3(0.25, 0.0, 0.0),
	"LeftArm": Vector3(0.95, 0.72, 0.68), "RightArm": Vector3(0.95, -0.72, -0.68),
	"LeftForeArm": Vector3(0.10, 0.0, 0.0), "RightForeArm": Vector3(0.10, 0.0, 0.0),
}
const POSE_SCOOTER := {
	"Hips": Vector3(0.06, 0.0, 0.0), "Spine": Vector3(0.14, 0.0, 0.0),
	"Spine1": Vector3(0.08, 0.0, 0.0), "Head": Vector3(-0.14, 0.0, 0.0),
	"LeftUpLeg": Vector3(1.05, 0.0, 0.10), "RightUpLeg": Vector3(1.05, 0.0, -0.10),
	"LeftLeg": Vector3(-1.05, 0.0, 0.0), "RightLeg": Vector3(-1.05, 0.0, 0.0),
	"LeftFoot": Vector3(0.10, 0.0, 0.0), "RightFoot": Vector3(0.10, 0.0, 0.0),
	"LeftArm": Vector3(1.00, 0.50, 0.50), "RightArm": Vector3(1.00, -0.50, -0.50),
	"LeftForeArm": Vector3(0.08, 0.0, 0.0), "RightForeArm": Vector3(0.08, 0.0, 0.0),
}
const POSE_CAR := {
	"Hips": Vector3(0.10, 0.0, 0.0), "Spine": Vector3(0.26, 0.0, 0.0),
	"Spine1": Vector3(0.18, 0.0, 0.0), "Head": Vector3(-0.30, 0.0, 0.0),
	# Knees up / shins folded so feet rest at pedal height instead of
	# poking below the sill (old pose: feet 0.15 m under the floor).
	"LeftUpLeg": Vector3(1.28, 0.0, 0.06), "RightUpLeg": Vector3(1.28, 0.0, -0.06),
	"LeftLeg": Vector3(-1.50, 0.0, 0.0), "RightLeg": Vector3(-1.50, 0.0, 0.0),
	"LeftFoot": Vector3(0.20, 0.0, 0.0), "RightFoot": Vector3(0.20, 0.0, 0.0),
	"LeftArm": Vector3(0.85, 0.35, 0.35), "RightArm": Vector3(0.85, -0.35, -0.35),
	"LeftForeArm": Vector3(0.15, 0.0, 0.0), "RightForeArm": Vector3(0.15, 0.0, 0.0),
}
## Standing pose target for dismount/exit blends (legs straight, arms down).
const POSE_STAND := {
	"Hips": Vector3.ZERO, "Spine": Vector3(0.04, 0.0, 0.0),
	"Spine1": Vector3(0.02, 0.0, 0.0), "Head": Vector3.ZERO,
	"LeftUpLeg": Vector3(0.03, 0.0, 0.03), "RightUpLeg": Vector3(0.03, 0.0, -0.03),
	"LeftLeg": Vector3(-0.05, 0.0, 0.0), "RightLeg": Vector3(-0.05, 0.0, 0.0),
	"LeftFoot": Vector3.ZERO, "RightFoot": Vector3.ZERO,
	"LeftArm": Vector3(0.12, 0.20, 0.52), "RightArm": Vector3(0.12, -0.20, -0.52),
	"LeftForeArm": Vector3(0.08, 0.0, 0.0), "RightForeArm": Vector3(0.08, 0.0, 0.0),
}
## Standing door-reach (partial pose: unlisted bones keep captured pose).
const POSE_DOOR_REACH := {
	"Spine": Vector3(0.10, 0.0, 0.0), "Head": Vector3(-0.06, 0.0, 0.0),
	"RightArm": Vector3(0.95, 0.0, -0.25), "RightForeArm": Vector3(0.10, 0.0, 0.0),
	"LeftArm": Vector3(0.25, 0.0, 0.15),
}

var _pose_blend_from: Dictionary = {}

func capture_pose_blend_start() -> void:
	_pose_blend_from.clear()
	if _skeleton == null:
		return
	for bone_name in POSE_BIKE.keys():
		var idx := _skeleton.find_bone(bone_name)
		if idx >= 0:
			_pose_blend_from[bone_name] = _skeleton.get_bone_pose_rotation(idx)

## Ease listed bones from the captured pose to `targets` (t 0..1).
## Caller pauses the AnimationPlayer first so it cannot overwrite bones.
func apply_pose_blend(targets: Dictionary, t: float) -> void:
	if _skeleton == null:
		return
	var k := clampf(t, 0.0, 1.0)
	for bone_name in targets:
		var idx := _skeleton.find_bone(bone_name)
		if idx < 0:
			continue
		var rest_q := _skeleton.get_bone_rest(idx).basis.get_rotation_quaternion()
		var target_q := rest_q * Quaternion.from_euler(targets[bone_name])
		var from_q: Quaternion = _pose_blend_from.get(bone_name, rest_q)
		_skeleton.set_bone_pose_rotation(idx, from_q.slerp(target_q, k))

func _apply_pose_full(targets: Dictionary) -> void:
	if _skeleton == null:
		return
	_skeleton.reset_bone_poses()
	for bone_name in targets:
		_rotate_bone_local(bone_name, targets[bone_name])

func apply_bike_seated_pose_blend(t: float) -> void:
	apply_pose_blend(POSE_BIKE, t)

func apply_scooter_seated_pose_blend(t: float) -> void:
	apply_pose_blend(POSE_SCOOTER, t)

func apply_car_seated_pose_blend(t: float) -> void:
	apply_pose_blend(POSE_CAR, t)

func apply_door_reach_pose_blend(t: float) -> void:
	apply_pose_blend(POSE_DOOR_REACH, t)

func apply_stand_pose_blend(t: float) -> void:
	apply_pose_blend(POSE_STAND, t)

## Scripted mount/entry presentation: gate locomotion physics (the
## state controller drives transform + pose), drop capsule collision so
## the hero no longer fights the car body and pops into the seat, and
## keep the walk/idle clip available for the approach leg.
func begin_scripted_presentation() -> void:
	is_seated = true
	velocity = Vector3.ZERO
	action_pose = ""
	action_pose_timer = 0.0
	if _col_shape:
		_col_shape.disabled = true
	if _anim_player and not _anim_player.is_playing():
		_anim_player.play(_current_anim if _current_anim != "" else "Idle")

func set_presentation_walk(speed_mps: float, model_yaw: float) -> void:
	if model_root:
		model_root.rotation.y = model_yaw
	if _anim_player == null:
		return
	if speed_mps > 3.6:
		_anim_player.speed_scale = clampf(speed_mps / RUN_CLIP_NATIVE_SPEED, 0.60, 2.60)
		_play_anim("Run", true)
	elif speed_mps > 0.4:
		_anim_player.speed_scale = clampf(speed_mps / WALK_CLIP_NATIVE_SPEED, 0.60, 1.90)
		_play_anim("Walk", true)
	else:
		_anim_player.speed_scale = 1.0
		_play_anim("Idle", true)

func set_presentation_model_yaw(model_yaw: float) -> void:
	if model_root:
		model_root.rotation.y = model_yaw

func pause_presentation_anim() -> void:
	if _anim_player and _anim_player.is_playing():
		_anim_player.pause()

func _apply_seated_pose(seated: bool) -> void:
	if _skeleton == null:
		return
	if not seated:
		_skeleton.reset_bone_poses()
		return
	_apply_pose_full(POSE_BIKE)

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
	_apply_pose_full(POSE_CAR)

func apply_scooter_seated_pose() -> void:
	_apply_pose_full(POSE_SCOOTER)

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
		# Polish item 6: arm X sign was backwards (positive swings the
		# arm forward, measured) — reach/pull/driving pointed behind him.
		"door_reach":
			_rotate_bone_local("RightArm", Vector3(0.95, 0.0, -0.25))
			_rotate_bone_local("RightForeArm", Vector3(0.10, 0.0, 0.0))
		"pull_out":
			_rotate_bone_local("LeftArm", Vector3(0.85, 0.35, 0.25))
			_rotate_bone_local("RightArm", Vector3(0.85, -0.35, -0.25))
		"driving":
			_rotate_bone_local("LeftArm", Vector3(0.85, 0.35, 0.35))
			_rotate_bone_local("RightArm", Vector3(0.85, -0.35, -0.35))
			_rotate_bone_local("LeftForeArm", Vector3(0.15, 0.0, 0.0))
			_rotate_bone_local("RightForeArm", Vector3(0.15, 0.0, 0.0))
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
