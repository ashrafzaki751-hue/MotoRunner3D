extends SceneTree

func _send_key(keycode: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = pressed
	Input.parse_input_event(ev)

func _send_mouse_button(btn: MouseButton, pressed: bool, pos: Vector2 = Vector2(50, 30)) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = btn
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	Input.parse_input_event(ev)

func _send_mouse_motion(rel: Vector2, mask: int = MOUSE_BUTTON_MASK_RIGHT, pos: Vector2 = Vector2(50, 30)) -> void:
	var ev := InputEventMouseMotion.new()
	ev.relative = rel
	ev.button_mask = mask
	ev.position = pos
	ev.global_position = pos
	Input.parse_input_event(ev)

func _init() -> void:
	var packed: PackedScene = load("res://CityV2_CoastalTest.tscn")
	var scene := packed.instantiate()
	root.add_child(scene)
	for _i in range(8):
		await process_frame

	var hero: Node = scene.get_node("HeroV3")
	var bike: Node = scene.get_node("BikeV2")
	var state_ctrl: Node = scene.get_node("HeroStateController")
	var hud_panel: Control = scene.get_node("HUD/Panel")

	# 1. WASD walking
	var p0: Vector3 = hero.global_position
	_send_key(KEY_W, true)
	for _i in range(25):
		await process_frame
	_send_key(KEY_W, false)
	var walk_dist_w: float = p0.distance_to(hero.global_position)
	var walk_anim_ok: bool = hero.anims_played.has("Walk")

	var p_a0: Vector3 = hero.global_position
	_send_key(KEY_A, true)
	for _i in range(15):
		await process_frame
	_send_key(KEY_A, false)
	var walk_a_ok: bool = p_a0.distance_to(hero.global_position) > 0.2

	var p_d0: Vector3 = hero.global_position
	_send_key(KEY_D, true)
	for _i in range(15):
		await process_frame
	_send_key(KEY_D, false)
	var walk_d_ok: bool = p_d0.distance_to(hero.global_position) > 0.2

	var p_s0: Vector3 = hero.global_position
	_send_key(KEY_S, true)
	for _i in range(15):
		await process_frame
	_send_key(KEY_S, false)
	var walk_s_ok: bool = p_s0.distance_to(hero.global_position) > 0.2

	# 2. Shift + W running
	_send_key(KEY_SHIFT, true)
	_send_key(KEY_W, true)
	var max_run_spd := 0.0
	for _i in range(30):
		await process_frame
		max_run_spd = maxf(max_run_spd, Vector2(hero.velocity.x, hero.velocity.z).length())
	_send_key(KEY_W, false)
	_send_key(KEY_SHIFT, false)
	var run_ok: bool = max_run_spd > 5.0 and hero.anims_played.has("Run")

	# 3. Space jumping
	var jc0: int = hero.jump_count
	var lc0: int = hero.landing_count
	_send_key(KEY_SPACE, true)
	var max_y: float = hero.global_position.y
	for i in range(55):
		await process_frame
		max_y = maxf(max_y, hero.global_position.y)
		if i == 8:
			_send_key(KEY_SPACE, false)
	var jump_ok: bool = hero.jump_count > jc0 and hero.landing_count > lc0 and max_y > 0.4

	# 4. Right-click mouse camera rotation (ON_FOOT), capture/release, & pitch clamp
	var yaw0: float = hero.camera_pivot.rotation.y
	var pitch0: float = hero.spring_arm.rotation.x
	_send_mouse_button(MOUSE_BUTTON_RIGHT, true, Vector2(50, 30)) # over HUD area
	await process_frame
	var captured_on_press: bool = (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED)
	_send_mouse_motion(Vector2(314.0, -50.0)) # ~-1.57 rad yaw (~90 deg)
	await process_frame
	var yaw1: float = hero.camera_pivot.rotation.y
	var pitch1: float = hero.spring_arm.rotation.x
	# Test vertical pitch clamp (upper & lower)
	_send_mouse_motion(Vector2(0.0, -1000.0))
	await process_frame
	var pitch_max: float = hero.spring_arm.rotation.x
	_send_mouse_motion(Vector2(0.0, 2000.0))
	await process_frame
	var pitch_min: float = hero.spring_arm.rotation.x
	_send_mouse_button(MOUSE_BUTTON_RIGHT, false)
	await process_frame
	var released_on_up: bool = (Input.mouse_mode == Input.MOUSE_MODE_VISIBLE)
	var foot_cam_rot_ok: bool = absf(yaw1 - yaw0) > 1.0 and absf(pitch1 - pitch0) > 0.05
	var foot_pitch_clamp_ok: bool = is_equal_approx(pitch_max, 0.20) and is_equal_approx(pitch_min, -0.65)

	# 4b. Camera-relative W movement after ~90 deg yaw rotation
	var p_rel0: Vector3 = hero.global_position
	_send_key(KEY_W, true)
	for _i in range(20):
		await process_frame
	_send_key(KEY_W, false)
	var rel_delta: Vector3 = hero.global_position - p_rel0
	var cam_relative_ok: bool = absf(rel_delta.x) > absf(rel_delta.z)

	# 5. F mounting/dismounting + ON_BIKE camera rotation + pitch clamp
	hero.global_position = bike.global_position + Vector3(-1.4, 0.1, 0.0)
	await process_frame
	_send_key(KEY_F, true)
	await process_frame
	_send_key(KEY_F, false)
	await process_frame
	var mounted_via_f: bool = (state_ctrl.state == 1)

	var bike_cam_xf0: Transform3D = bike.chase_cam.global_transform
	_send_mouse_button(MOUSE_BUTTON_RIGHT, true)
	await process_frame
	var bike_captured: bool = (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED)
	_send_mouse_motion(Vector2(200.0, -60.0))
	await process_frame
	var bike_cam_xf1: Transform3D = bike.chase_cam.global_transform
	_send_mouse_motion(Vector2(0.0, -1000.0))
	await process_frame
	var bike_pitch_max: float = scene._bike_cam_pitch
	_send_mouse_motion(Vector2(0.0, 2000.0))
	await process_frame
	var bike_pitch_min: float = scene._bike_cam_pitch
	_send_mouse_button(MOUSE_BUTTON_RIGHT, false)
	await process_frame
	var bike_released: bool = (Input.mouse_mode == Input.MOUSE_MODE_VISIBLE)
	var bike_cam_rot_ok: bool = not bike_cam_xf0.basis.is_equal_approx(bike_cam_xf1.basis)
	var bike_pitch_clamp_ok: bool = is_equal_approx(bike_pitch_max, 0.35) and is_equal_approx(bike_pitch_min, -0.75)

	_send_key(KEY_F, true)
	await process_frame
	_send_key(KEY_F, false)
	await process_frame
	var dismounted_via_f: bool = (state_ctrl.state == 0)

	var all_ok: bool = (
		hud_panel.mouse_filter == Control.MOUSE_FILTER_IGNORE
		and walk_dist_w > 0.5 and walk_anim_ok and walk_a_ok and walk_s_ok and walk_d_ok
		and run_ok and jump_ok and mounted_via_f and dismounted_via_f
		and captured_on_press and released_on_up and foot_cam_rot_ok and foot_pitch_clamp_ok and cam_relative_ok
		and bike_captured and bike_released and bike_cam_rot_ok and bike_pitch_clamp_ok
	)

	print("=== CONTROLS & CAMERA VERIFICATION ===")
	print("HUD_MOUSE_FILTER=%d" % hud_panel.mouse_filter)
	print("WASD_W=%.2fm ANIM_WALK=%s A=%s S=%s D=%s" % [walk_dist_w, str(walk_anim_ok), str(walk_a_ok), str(walk_s_ok), str(walk_d_ok)])
	print("SHIFT_W_RUN=%s MAX_SPD=%.2f" % [str(run_ok), max_run_spd])
	print("SPACE_JUMP=%s MAX_Y=%.2f" % [str(jump_ok), max_y])
	print("F_MOUNT=%s F_DISMOUNT=%s" % [str(mounted_via_f), str(dismounted_via_f)])
	print("FOOT_CAM_ROT=%s (dyaw=%.3f dpitch=%.3f) PITCH_CLAMP=%s ([%.2f,%.2f]) CAM_REL=%s" % [
		str(foot_cam_rot_ok), yaw1 - yaw0, pitch1 - pitch0, str(foot_pitch_clamp_ok), pitch_min, pitch_max, str(cam_relative_ok)
	])
	print("FOOT_CAPTURED=%s FOOT_RELEASED=%s" % [str(captured_on_press), str(released_on_up)])
	print("BIKE_CAM_ROT=%s PITCH_CLAMP=%s ([%.2f,%.2f]) BIKE_CAPTURED=%s BIKE_RELEASED=%s" % [
		str(bike_cam_rot_ok), str(bike_pitch_clamp_ok), bike_pitch_min, bike_pitch_max, str(bike_captured), str(bike_released)
	])
	print("RESULT=%s" % ("PASS" if all_ok else "FAIL"))
	quit(0 if all_ok else 1)
