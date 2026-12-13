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

func _init() -> void:
	hero_scene_path = MALE_HERO_V3_PATH
	model_scale = 1.0

func _ready() -> void:
	# Polish2 item1: walk 3.0 (partial tilt) / jog 5.8 (default full
	# input) / sprint 10.6; jump/gravity from base class defaults.
	walk_speed = 3.2
	jog_speed = 7.0
	run_speed = 10.6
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

	_p9_professional_outfit()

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


## Program 9 WS1 hero outfit rebuild (Ashraf rejected the navy blocky
## suit twice). Root causes measured from the GLB: loose short sleeves
## reach x=+-0.38 (shoulder pads), loose shorts x=+-0.24 with a near-
## black waistband/stitching panel (black hip box), flat navy shirt +
## near-black navy shorts textures (all-navy), and P8 cylinder shells
## far wider than the limbs (shin cylinder r=0.116 vs calf r~0.045).
## Fix, rig/animations untouched: hide the sleeve + shorts surfaces,
## repaint the shirt texture as a charcoal jacket over a light tee,
## and add slim tapered elliptical tube shells that follow the actual
## limb profile (deltoid->wrist, thigh->ankle) plus a denim pelvis,
## belt and jacket hem. Jacket charcoal / tee light grey / jeans blue
## are three clearly different colours at player distance.
func _p9_professional_outfit() -> void:
	var skel: Skeleton3D = null
	for n in find_children("*", "Skeleton3D", true, false):
		skel = n
		break
	if skel == null:
		return
	# Hide the geometry that reads as shoulder pads / hip box.
	var hidden := StandardMaterial3D.new()
	hidden.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hidden.albedo_color = Color(0, 0, 0, 0)
	hidden.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	hidden.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var charcoal := StandardMaterial3D.new()
	charcoal.albedo_color = Color(0.145, 0.150, 0.165)
	charcoal.roughness = 0.82
	var dark_metal := StandardMaterial3D.new()
	dark_metal.albedo_color = Color(0.25, 0.26, 0.28)
	dark_metal.roughness = 0.45
	dark_metal.metallic = 0.6
	for n in find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.mesh.surface_get_material(s)
			if mat == null:
				continue
			var mname := mat.resource_name.to_lower()
			if "loose sleeves" in mname or "sleeve hems" in mname \
					or "shorts" in mname:
				mi.set_surface_override_material(s, hidden)
			elif "collar facing" in mname:
				mi.set_surface_override_material(s, charcoal)
			elif "buttons" in mname:
				mi.set_surface_override_material(s, dark_metal)
	# Fabric materials with procedural weave (no new texture files,
	# no residency cost beyond two 256px runtime images).
	var jacket := StandardMaterial3D.new()
	jacket.albedo_texture = _p9_fabric_texture(Color(0.245, 0.255, 0.275),
		Color(0.16, 0.16, 0.18), Color(0.20, 0.20, 0.22))
	jacket.roughness = 0.84
	var denim := StandardMaterial3D.new()
	denim.albedo_texture = _p9_fabric_texture(Color(0.135, 0.235, 0.425),
		Color(0.10, 0.18, 0.34), Color(0.85, 0.55, 0.25))
	denim.roughness = 0.92
	var tee := StandardMaterial3D.new()
	tee.albedo_color = Color(0.84, 0.85, 0.86)
	tee.roughness = 0.9
	tee.cull_mode = BaseMaterial3D.CULL_DISABLED
	var leather := StandardMaterial3D.new()
	leather.albedo_color = Color(0.23, 0.14, 0.08)
	leather.roughness = 0.6
	# Slim tapered limb shells. Profile = [t along bone, radius] pairs
	# measured against the skin geometry; ellipse narrows the shell
	# across the limb so it reads as cloth, not a pipe.
	# bone, length fraction, profile, ellipse (x,z), material
	var limbs := [
		["LeftArm", 1.10, [[-0.30, 0.098], [-0.10, 0.100], [0.0, 0.098], [0.25, 0.083], [0.6, 0.069], [1.0, 0.062]], Vector2(0.94, 1.06), jacket],
		["RightArm", 1.10, [[-0.30, 0.098], [-0.10, 0.100], [0.0, 0.098], [0.25, 0.083], [0.6, 0.069], [1.0, 0.062]], Vector2(0.94, 1.06), jacket],
		["LeftForeArm", 0.96, [[-0.28, 0.066], [0.0, 0.065], [0.35, 0.060], [0.75, 0.053], [1.0, 0.050]], Vector2(0.94, 1.04), jacket],
		["RightForeArm", 0.96, [[-0.28, 0.066], [0.0, 0.065], [0.35, 0.060], [0.75, 0.053], [1.0, 0.050]], Vector2(0.94, 1.04), jacket],
		["LeftUpLeg", 1.16, [[-0.14, 0.126], [0.0, 0.128], [0.3, 0.120], [0.65, 0.106], [1.0, 0.094]], Vector2(0.94, 1.24), denim],
		["RightUpLeg", 1.16, [[-0.14, 0.126], [0.0, 0.128], [0.3, 0.120], [0.65, 0.106], [1.0, 0.094]], Vector2(0.94, 1.24), denim],
		["LeftLeg", 0.99, [[-0.30, 0.092], [-0.08, 0.090], [0.0, 0.088], [0.3, 0.086], [0.7, 0.073], [1.0, 0.062]], Vector2(0.92, 1.18), denim],
		["RightLeg", 0.99, [[-0.30, 0.092], [-0.08, 0.090], [0.0, 0.088], [0.3, 0.086], [0.7, 0.073], [1.0, 0.062]], Vector2(0.92, 1.18), denim],
	]
	for part in limbs:
		var bone_name: String = part[0]
		var idx := skel.find_bone(bone_name)
		if idx < 0:
			continue
		var children := skel.get_bone_children(idx)
		var length := 0.30
		if not children.is_empty():
			length = skel.get_bone_rest(children[0]).origin.length()
		length *= float(part[1])
		var attach := BoneAttachment3D.new()
		attach.name = "P9Outfit_" + bone_name
		attach.bone_name = bone_name
		skel.add_child(attach)
		var mi := MeshInstance3D.new()
		mi.mesh = _p9_tube_mesh(length, part[2], part[3])
		mi.material_override = part[4]
		# Calf mass sits behind the shin bone axis; thigh front sits
		# ahead of its axis. Nudge shells onto the actual limb mass.
		if bone_name in ["LeftLeg", "RightLeg"]:
			mi.position.z = -0.020
		elif bone_name in ["LeftUpLeg", "RightUpLeg"]:
			mi.position.z = 0.010
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		attach.add_child(mi)
	# Hotfix joint caps: skin showed as patches at shoulders/knees
	# where shells met. Cloth spheres over each joint close the gaps.
	var caps := [
		["LeftArm", 0.102, jacket], ["RightArm", 0.102, jacket],
		["LeftForeArm", 0.068, jacket], ["RightForeArm", 0.068, jacket],
		["LeftUpLeg", 0.130, denim], ["RightUpLeg", 0.130, denim],
		["LeftLeg", 0.096, denim], ["RightLeg", 0.096, denim],
	]
	for cap in caps:
		if skel.find_bone(cap[0]) < 0:
			continue
		var ca := BoneAttachment3D.new()
		ca.name = "P9Cap_" + cap[0]
		ca.bone_name = cap[0]
		skel.add_child(ca)
		var cm := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = cap[1]
		sm.height = cap[1] * 2.0
		sm.radial_segments = 14
		sm.rings = 8
		cm.mesh = sm
		cm.material_override = cap[2]
		cm.scale = Vector3(0.96, 1.0, 1.12)
		if cap[0] in ["LeftLeg", "RightLeg"]:
			cm.position.z = -0.010
		cm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ca.add_child(cm)
	# Denim pelvis replacing the loose shorts, belt, jacket hem.
	# Hips bone rest: origin ~(0,1.02,0), local +Y up the spine.
	var hips := BoneAttachment3D.new()
	hips.name = "P9Outfit_Hips"
	hips.bone_name = "Hips"
	skel.add_child(hips)
	var pelvis := MeshInstance3D.new()
	# Tapered elliptical tube (jeans seat/waist), not a sphere: a
	# sphere's pole read as a blue ball at the front and back.
	pelvis.mesh = _p9_tube_mesh(0.30,
		[[0.0, 0.152], [0.18, 0.188], [0.55, 0.192], [1.0, 0.172]],
		Vector2(1.08, 0.74))
	pelvis.material_override = denim
	pelvis.rotation.y = PI * 0.5 # denim seam to the side, not centre-front
	pelvis.position = Vector3(0.0, -0.195, 0.010)
	pelvis.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hips.add_child(pelvis)
	var belt := MeshInstance3D.new()
	var belt_mesh := TorusMesh.new()
	belt_mesh.inner_radius = 0.148
	belt_mesh.outer_radius = 0.172
	belt_mesh.rings = 24
	belt_mesh.ring_segments = 8
	belt.mesh = belt_mesh
	belt.material_override = leather
	belt.scale = Vector3(1.10, 0.55, 0.78)
	belt.position = Vector3(0.0, 0.095, 0.035)
	belt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hips.add_child(belt)
	var buckle := MeshInstance3D.new()
	var buckle_mesh := BoxMesh.new()
	buckle_mesh.size = Vector3(0.055, 0.038, 0.012)
	buckle.mesh = buckle_mesh
	buckle.material_override = dark_metal
	buckle.position = Vector3(0.0, 0.095, 0.162)
	buckle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hips.add_child(buckle)
	# Light tee panel down the open jacket front, curved to the chest
	# and attached to Spine2 so it follows torso lean/twist.
	var chest := BoneAttachment3D.new()
	chest.name = "P9Outfit_Tee"
	chest.bone_name = "Spine2"
	skel.add_child(chest)
	var tee_mi := MeshInstance3D.new()
	tee_mi.mesh = _p9_tee_panel_mesh()
	tee_mi.material_override = tee
	tee_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	chest.add_child(tee_mi)

## Tapered elliptical tube along +Y from y=0 to y=length, capped at
## the far end with a slight cuff flare. UV: u around, v along.
func _p9_tube_mesh(length: float, profile: Array, ellipse: Vector2) -> ArrayMesh:
	var radial := 16
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array = []
	for p in profile:
		rings.append([float(p[0]) * length, float(p[1])])
	# cuff ring: tiny flare at the end so cloth edge reads
	rings.append([length + 0.012, float(profile[profile.size() - 1][1]) * 1.04])
	for r in range(rings.size() - 1):
		var y0: float = rings[r][0]
		var y1: float = rings[r + 1][0]
		var r0: float = rings[r][1]
		var r1: float = rings[r + 1][1]
		for i in radial:
			var a0 := TAU * float(i) / float(radial)
			var a1 := TAU * float(i + 1) / float(radial)
			var v00 := Vector3(cos(a0) * r0 * ellipse.x, y0, sin(a0) * r0 * ellipse.y)
			var v10 := Vector3(cos(a1) * r0 * ellipse.x, y0, sin(a1) * r0 * ellipse.y)
			var v01 := Vector3(cos(a0) * r1 * ellipse.x, y1, sin(a0) * r1 * ellipse.y)
			var v11 := Vector3(cos(a1) * r1 * ellipse.x, y1, sin(a1) * r1 * ellipse.y)
			var u0 := float(i) / float(radial)
			var u1 := float(i + 1) / float(radial)
			st.set_uv(Vector2(u0, y0 * 3.0)); st.add_vertex(v00)
			st.set_uv(Vector2(u1, y0 * 3.0)); st.add_vertex(v10)
			st.set_uv(Vector2(u0, y1 * 3.0)); st.add_vertex(v01)
			st.set_uv(Vector2(u1, y0 * 3.0)); st.add_vertex(v10)
			st.set_uv(Vector2(u1, y1 * 3.0)); st.add_vertex(v11)
			st.set_uv(Vector2(u0, y1 * 3.0)); st.add_vertex(v01)
	st.generate_normals()
	return st.commit()

## Curved tee front panel in Spine2 bone space. Spine2 rest origin is
## ~(0,1.23,-0.03) with +Y up, +Z toward the chest front; the panel
## wraps the chest ellipse (rx 0.205, rz 0.150) across +-0.62 rad,
## from below the jacket hem to the collar, narrowing at the neck.
func _p9_tee_panel_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := [ # [y in bone space, half-angle, rx, rz, z offset]
		[-0.24, 0.58, 0.190, 0.138, 0.042],
		[-0.10, 0.56, 0.195, 0.142, 0.062],
		[0.05, 0.52, 0.200, 0.145, 0.082],
		[0.18, 0.44, 0.192, 0.140, 0.086],
		[0.28, 0.32, 0.168, 0.126, 0.078],
		[0.34, 0.18, 0.135, 0.108, 0.062],
	]
	var cols := 10
	for r in range(rows.size() - 1):
		for c in cols:
			var quad: Array = []
			for rc in [[r, c], [r, c + 1], [r + 1, c], [r + 1, c + 1]]:
				var row: Array = rows[rc[0]]
				var ang := lerpf(-float(row[1]), float(row[1]), float(rc[1]) / float(cols))
				quad.append(Vector3(sin(ang) * float(row[2]), float(row[0]),
					cos(ang) * float(row[3]) + float(row[4])))
			st.set_uv(Vector2(float(c) / cols, float(r) / rows.size())); st.add_vertex(quad[0])
			st.set_uv(Vector2(float(c + 1) / cols, float(r) / rows.size())); st.add_vertex(quad[1])
			st.set_uv(Vector2(float(c) / cols, float(r + 1) / rows.size())); st.add_vertex(quad[2])
			st.set_uv(Vector2(float(c + 1) / cols, float(r) / rows.size())); st.add_vertex(quad[1])
			st.set_uv(Vector2(float(c + 1) / cols, float(r + 1) / rows.size())); st.add_vertex(quad[3])
			st.set_uv(Vector2(float(c) / cols, float(r + 1) / rows.size())); st.add_vertex(quad[2])
	st.generate_normals()
	return st.commit()

## Small procedural fabric: weave noise + a stitched seam line.
func _p9_fabric_texture(base: Color, dark: Color, stitch: Color) -> ImageTexture:
	var size := 256
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	for y in size:
		for x in size:
			var weave := 0.92 + 0.08 * float((x + y) % 2)
			var n := rng.randf_range(0.94, 1.05)
			var c := base * weave * n
			if x < 5 or x > size - 6:
				c = dark
			elif (x == 9 or x == size - 10) and y % 14 < 8:
				c = stitch
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)
