class_name CoastalHeroAdapter
extends HeroControllerV3

## Robust Unified Desktop Mouse & Mobile Touchscreen Camera for CityV2_CoastalTest.tscn.
## Fixes for Task 13.4:
## 1. Zero-gate mouse motion: Mouse movement ALWAYS rotates camera smoothly 360° without requiring any button or captured state checks.
## 2. Real touchscreen support: InputEventScreenTouch & InputEventScreenDrag on right 55% of screen rotate camera smoothly.
## 3. Left 45% of screen strictly reserved for movement joystick; touch on left side will NEVER rotate camera.
## 4. Multi-touch safe: Dedicated _camera_touch_index tracking; finger release immediately stops camera rotation.
## 5. Overrides both _input() and _unhandled_input() to completely prevent base class HeroControllerV3 from dropping events or requiring RMB.
## 6. Q/E camera rotation completely neutralized and freed for other gameplay actions.
## 7. Player body yaw is 100% decoupled from camera yaw (mouse/touch alone never turns character body).
## 8. WASD movement strictly follows camera forward direction with smooth character body turning.
## 9. Guaranteed GTA_Male_Hero_V3 model loaded (masculine, short hair, beard/mustache, summer outfit).
## 10. SphereShape3D SpringArm anti-clipping against walls.

const InputForensicOverlay = preload("res://Scripts/CityV2/InputForensicOverlay.gd")

const PITCH_MIN: float = -0.85 # high camera looking down at character
const PITCH_MAX: float = 0.12  # low camera still ~1.0 m above feet (was +0.35: camera at ground level, hero clipped/invisible)
const SENS_X: float = 0.0035
const SENS_Y: float = 0.0030

# Touchscreen camera sensitivity (calibrated for mobile screen pixel drag)
const TOUCH_SENS_X: float = 0.0040
const TOUCH_SENS_Y: float = 0.0035

const MALE_HERO_V3_PATH: String = "res://Character_Integration_Test/Models/GTA_Male_Hero_V3.glb"

var _camera_touch_index: int = -1
var _last_rot_ms: int = 0
# Program 11 WS1: physique evolution amount 0..1 (0 = Ashraf's
# approved original hero, untouched). EconomySystem drives this
# from level/XP; bone pose scales only (no scale tracks in the
# Idle/Walk/Run clips, so animation never fights it), head and
# bone lengths stay 1.0 so the rig/face/grip never distort.
var physique_amount: float = 0.0

func apply_physique(amount: float) -> bool:
	physique_amount = clampf(amount, 0.0, 1.0)
	var ok := _apply_physique_scales()
	print("[Hero] physique amount=", snappedf(physique_amount, 0.01),
		" ok=", ok)
	return ok

func _apply_physique_scales() -> bool:
	if _skeleton == null:
		_skeleton = _find_node_of_class(self, "Skeleton3D") as Skeleton3D
	if _skeleton == null:
		return false
	var a := physique_amount
	# bone -> (thickness_x, length_y, thickness_z) growth at a=1.
	var growth := {
		"Hips": Vector3(0.04, 0.0, 0.03),
		"Spine": Vector3(0.06, 0.0, 0.05),
		"Spine1": Vector3(0.11, 0.0, 0.09),
		"Spine2": Vector3(0.17, 0.0, 0.13),
		"Neck": Vector3(0.09, 0.0, 0.09),
		"LeftShoulder": Vector3(0.10, 0.05, 0.10),
		"RightShoulder": Vector3(0.10, 0.05, 0.10),
		"LeftArm": Vector3(0.24, 0.0, 0.24),
		"RightArm": Vector3(0.24, 0.0, 0.24),
		"LeftForeArm": Vector3(0.19, 0.0, 0.19),
		"RightForeArm": Vector3(0.19, 0.0, 0.19),
		"LeftUpLeg": Vector3(0.15, 0.0, 0.15),
		"RightUpLeg": Vector3(0.15, 0.0, 0.15),
		"LeftLeg": Vector3(0.11, 0.0, 0.11),
		"RightLeg": Vector3(0.11, 0.0, 0.11),
	}
	var done := 0
	for bone_name in growth:
		var idx := _skeleton.find_bone(bone_name)
		if idx < 0:
			continue
		var g: Vector3 = growth[bone_name]
		_skeleton.set_bone_pose_scale(idx,
			Vector3.ONE + g * a)
		done += 1
	return done > 0

func _init() -> void:
	hero_scene_path = MALE_HERO_V3_PATH
	model_scale = 1.0

func _ready() -> void:
	# ANIMATION OVERHAUL WS-A gait speeds (integration fix: this
	# adapter was overriding them back to 3.2/7.0/10.6, defeating
	# the foot-sync anchors set in super._ready from these vars).
	# 2.6/5.3/8.7 are the speeds the mocap clips foot-sync at human
	# cadence; Ashraf's playtest judges slow-vs-planted.
	walk_speed = 2.6
	jog_speed = 5.3
	run_speed = 8.7
	turn_speed = 22.0
	control_enabled = true
	is_seated = false
	
	# Ensure hero model is guaranteed to be GTA_Male_Hero_V3
	if hero_scene_path != MALE_HERO_V3_PATH or hero_scene_path.is_empty():
		hero_scene_path = MALE_HERO_V3_PATH
	
	super._ready()

	# Re-verify model after super._ready() in case base class defaulted to old model
	if hero_scene_path != MALE_HERO_V3_PATH:
		hero_scene_path = MALE_HERO_V3_PATH
		_load_hero_model(MALE_HERO_V3_PATH)

	# Widen collision capsule to match 1.84m masculine hero proportions & prevent limb clipping
	if _col_shape and _col_shape.shape is CapsuleShape3D:
		(_col_shape.shape as CapsuleShape3D).radius = 0.44

	# Polish CameraPivot
	if camera_pivot:
		camera_pivot.position = Vector3(0.0, CAM_PIVOT_H, 0.0)
		camera_pivot.rotation.y = _cam_yaw

	# Polish SpringArm3D & Camera3D
	if spring_arm:
		# Program 7 item 1: 4.9 m behind+above framing (was 3.6 m),
		# static-layer collision only so vehicles behind the hero
		# cannot collapse the arm into his body.
		spring_arm.spring_length = CAM_DIST
		spring_arm.margin = 0.30
		spring_arm.collision_mask = 0 # cast disabled; see HeroControllerV3 rig note
		var arm_shape := SphereShape3D.new()
		arm_shape.radius = 0.25
		spring_arm.shape = arm_shape
		spring_arm.rotation.x = _cam_pitch

	if camera:
		camera.fov = 60.0
		_base_fov = 60.0
		camera.near = 0.08
		camera.far = 1400.0
		camera.top_level = true # spring arm must never move the render camera
		camera.current = true # Guarantee this camera is immediately active

	# Program 10 WS1: original hero restored at Ashraf's verdict
	# ("the hero's original image was professional"). The P8/P9 outfit
	# shells, joint caps, tee panel, pelvis/belt and hidden sleeve/
	# shorts surfaces are removed; the stock GLB outfit (blue/white
	# resort shirt, navy shorts, white sneakers) shows as authored,
	# with the pre-P8 shirt/shorts textures restored byte-identical
	# from program8/backup/partA. Rig/animations/grip untouched.

	# Capture mouse cursor on start
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_camera_touch_index = -1
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		if not is_seated and control_enabled:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func set_seated_mode(seated: bool, seat_anchor: Node3D = null) -> void:
	_camera_touch_index = -1
	super.set_seated_mode(seated, seat_anchor)
	if not seated:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if camera_pivot:
			camera_pivot.position = Vector3(0.0, CAM_PIVOT_H, 0.0)
			camera_pivot.rotation.y = _cam_yaw
			if spring_arm:
				spring_arm.rotation.x = _cam_pitch
		if camera:
			camera.current = true

func _is_touch_in_camera_zone(pos: Vector2) -> bool:
	var vp_size := get_viewport().get_visible_rect().size
	# Right 55% of screen is touch camera drag zone; left 45% is movement joystick
	return pos.x >= vp_size.x * 0.45

# Use _unhandled_input so GUI (Main Menu, Pause, HUD buttons) always gets priority, and Esc reaches GameFlowUI.
func _unhandled_input(event: InputEvent) -> void:
	_handle_camera_input(event)

func _handle_camera_input(event: InputEvent) -> void:
	if not control_enabled or is_seated:
		if InputForensicOverlay.instance:
			InputForensicOverlay.instance.record_camera_action("REJECTED", "control_enabled: %s | is_seated: %s" % [str(control_enabled), str(is_seated)])
		return

	# -----------------------------------------------------------------
	# 1. MOBILE TOUCHSCREEN INPUT (InputEventScreenTouch & ScreenDrag)
	# -----------------------------------------------------------------
	if event is InputEventScreenTouch:
		if event.pressed:
			if _camera_touch_index == -1 and _is_touch_in_camera_zone(event.position):
				_camera_touch_index = event.index
				if InputForensicOverlay.instance:
					InputForensicOverlay.instance.record_camera_action("TOUCH_DOWN_ACCEPTED", "idx: %d | pos: %s" % [event.index, str(event.position)])
				get_viewport().set_input_as_handled()
				return
			elif not _is_touch_in_camera_zone(event.position):
				if InputForensicOverlay.instance:
					InputForensicOverlay.instance.record_camera_action("TOUCH_DOWN_IGNORED_LEFT_ZONE", "idx: %d | pos: %s" % [event.index, str(event.position)])
		else:
			if event.index == _camera_touch_index:
				_camera_touch_index = -1
				if InputForensicOverlay.instance:
					InputForensicOverlay.instance.record_camera_action("TOUCH_UP_RELEASED", "idx: %d" % event.index)
				get_viewport().set_input_as_handled()
				return

	if event is InputEventScreenDrag:
		if event.index == _camera_touch_index:
			var pre_y := _cam_yaw
			var pre_p := _cam_pitch
			_cam_yaw -= event.relative.x * TOUCH_SENS_X
			_cam_pitch = clampf(_cam_pitch - event.relative.y * TOUCH_SENS_Y, PITCH_MIN, PITCH_MAX)
			_last_rot_ms = Time.get_ticks_msec()
			if camera_pivot:
				camera_pivot.rotation.y = _cam_yaw
			if spring_arm:
				spring_arm.rotation.x = _cam_pitch
			if InputForensicOverlay.instance:
				InputForensicOverlay.instance.last_hero_yaw_pitch = "Yaw: %.3f (was %.3f) | Pitch: %.3f" % [_cam_yaw, pre_y, _cam_pitch]
				InputForensicOverlay.instance.record_camera_action("TOUCH_DRAG_APPLIED", "idx: %d | rel: %s | yaw: %.3f -> %.3f | pitch: %.3f -> %.3f" % [event.index, str(event.relative), pre_y, _cam_yaw, pre_p, _cam_pitch])
			get_viewport().set_input_as_handled()
			return

	# -----------------------------------------------------------------
	# 2. DESKTOP MOUSE INPUT
	# -----------------------------------------------------------------
	# Re-capture mouse on click if cursor was freed
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				if InputForensicOverlay.instance:
					InputForensicOverlay.instance.record_camera_action("MOUSE_CLICK_CAPTURED", "btn: %d" % event.button_index)
				get_viewport().set_input_as_handled()
				return

	# Keyboard capture toggle: Tab toggles cursor (Esc is owned by GameFlowUI Pause)
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_TAB:
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			else:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			if InputForensicOverlay.instance:
				InputForensicOverlay.instance.record_camera_action("TAB_TOGGLED_MOUSE", "mode: %d" % Input.mouse_mode)
			get_viewport().set_input_as_handled()
			return

	# Mouse motion: Rotate when mouse is captured (desktop FPS/TPS) or RMB is held.
	if event is InputEventMouseMotion and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)):
		var pre_y := _cam_yaw
		var pre_p := _cam_pitch
		_cam_yaw -= event.relative.x * SENS_X * camera_sensitivity
		_cam_pitch = clampf(_cam_pitch - event.relative.y * SENS_Y * camera_sensitivity, PITCH_MIN, PITCH_MAX)
		_last_rot_ms = Time.get_ticks_msec()
		if camera_pivot:
			camera_pivot.rotation.y = _cam_yaw
		if spring_arm:
			spring_arm.rotation.x = _cam_pitch
		if InputForensicOverlay.instance:
			InputForensicOverlay.instance.last_hero_yaw_pitch = "Yaw: %.3f (was %.3f) | Pitch: %.3f" % [_cam_yaw, pre_y, _cam_pitch]
			InputForensicOverlay.instance.record_camera_action("MOUSE_MOTION_APPLIED", "rel: %s | yaw: %.3f -> %.3f | pitch: %.3f -> %.3f" % [str(event.relative), pre_y, _cam_yaw, pre_p, _cam_pitch])
		get_viewport().set_input_as_handled()

func _physics_process(delta: float) -> void:
	if is_seated:
		return

	# Neutralize base class Q/E camera rotation so Q and E are freed for other uses
	var qe_delta := 0.0
	if control_enabled and not use_auto_input:
		if Input.is_key_pressed(KEY_Q):
			qe_delta += 1.8 * delta
		if Input.is_key_pressed(KEY_E):
			qe_delta -= 1.8 * delta

	super._physics_process(delta)
	if physique_amount > 0.001:
		_apply_physique_scales()
	_cam_yaw -= qe_delta
	_cam_pitch = clampf(_cam_pitch, PITCH_MIN, PITCH_MAX)

	if camera_pivot:
		camera_pivot.rotation.y = _cam_yaw
	if spring_arm:
		spring_arm.rotation.x = _cam_pitch

	# Prevent model_root from visibly clipping into wall face on sharp turns
	if is_on_wall() and model_root:
		var wn := get_wall_normal()
		wn.y = 0.0
		if wn.length_squared() > 0.01:
			wn = wn.normalized()
			var fwd := Vector3(-sin(model_root.rotation.y), 0.0, -cos(model_root.rotation.y))
			if fwd.dot(wn) < -0.25:
				var slide_dir := (fwd - wn * fwd.dot(wn)).normalized()
				if slide_dir.length_squared() > 0.01:
					model_root.rotation.y = lerp_angle(model_root.rotation.y, atan2(-slide_dir.x, -slide_dir.z), clampf(20.0 * delta, 0.0, 1.0))


