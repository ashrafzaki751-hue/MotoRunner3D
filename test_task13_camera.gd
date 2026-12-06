extends SceneTree

func _send_key(keycode: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = pressed
	Input.parse_input_event(ev)

func _send_mouse_button(btn: MouseButton, pressed: bool, pos: Vector2 = Vector2(500, 350)) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = btn
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	Input.parse_input_event(ev)

func _send_mouse_motion(rel: Vector2, mask: int = 0) -> void:
	var ev := InputEventMouseMotion.new()
	ev.relative = rel
	ev.button_mask = mask
	ev.position = Vector2(500, 350)
	ev.global_position = Vector2(500, 350)
	Input.parse_input_event(ev)

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var is_soak := args.has("--soak-5min")

	var packed: PackedScene = load("res://CityV2_CoastalTest.tscn")
	var scene := packed.instantiate()
	root.add_child(scene)
	for _i in range(15):
		await process_frame

	var streamer: Node = scene.get_node("CityStreamerV2")
	var hero: Node = scene.get_node("HeroV3")
	var bike: Node = scene.get_node("BikeV2")
	var state_ctrl: Node = scene.get_node("HeroStateController")

	if is_soak:
		# 5-Minute soak test (300 seconds) of continuous movement, turning, and camera orbit
		hero.free_look_locked = true
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

		var t0 := Time.get_ticks_msec()
		var fps_sum := 0.0
		var fps_cnt := 0
		var min_fps := 9999.0
		var max_ms := 0.0
		var dc_sum := 0.0
		var dup_cells := false
		var frame_prev := t0

		# Waypoints to walk / run between
		var waypoints := [
			Vector3(-452.0, 0.5, -962.0),
			Vector3(-420.0, 0.5, -962.0),
			Vector3(-50.0, 0.5, -50.0),
			Vector3(-35.0, 0.5, -60.0),
			Vector3(-550.0, 0.5, 550.0)
		]
		var wp_idx := 0
		var last_wp_t := t0

		while Time.get_ticks_msec() - t0 < 300000:
			await process_frame
			var now := Time.get_ticks_msec()
			var dt_ms := float(now - frame_prev)
			frame_prev = now

			# Simulate camera orbit & locomotion
			_send_mouse_motion(Vector2(2.5, sin(float(now) * 0.002) * 1.5))
			_send_key(KEY_W, true)
			if int(now / 4000) % 2 == 0:
				_send_key(KEY_SHIFT, true)
			else:
				_send_key(KEY_SHIFT, false)

			if now - t0 > 5000:
				max_ms = maxf(max_ms, dt_ms)
				var f := Engine.get_frames_per_second()
				if f > 0.0:
					fps_sum += f; fps_cnt += 1; min_fps = minf(min_fps, f)
				dc_sum += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)

			if now - last_wp_t > 30000:
				last_wp_t = now
				wp_idx = (wp_idx + 1) % waypoints.size()
				hero.global_position = waypoints[wp_idx]
				if hero.camera_pivot:
					hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 1.58, 0.0)
				streamer.update_streaming(hero.global_position, 25)
				await process_frame

			if not streamer.verify_no_duplicates():
				dup_cells = true

		_send_key(KEY_W, false)
		_send_key(KEY_SHIFT, false)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

		var ram_mb := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
		var vram_mb := float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / (1024.0 * 1024.0)
		print("=== TASK13 5-MIN CAMERA SOAK REPORT ===")
		print("AVG_FPS=%.1f MIN_FPS=%.1f MAX_FRAME_MS=%.1f AVG_DC=%.0f RAM=%.2fMB VRAM=%.2fMB DUP_CELLS=%s" % [
			fps_sum / float(maxi(fps_cnt, 1)), min_fps, max_ms, dc_sum / float(maxi(fps_cnt, 1)), ram_mb, vram_mb, str(dup_cells)
		])
		quit(0 if not dup_cells else 1)
		return

	# 1. Framing & Distance verification
	var spring_arm: SpringArm3D = hero.spring_arm
	var cam: Camera3D = hero.camera
	var pivot: Node3D = hero.camera_pivot
	var has_sphere_shape: bool = spring_arm != null and spring_arm.shape is SphereShape3D
	var framing_ok: bool = (
		spring_arm != null
		and is_equal_approx(spring_arm.spring_length, 3.8)
		and is_equal_approx(cam.fov, 64.0)
		and cam.near >= 0.10
		and has_sphere_shape
	)
	await _save_shot("D:/سباق دراجات/CityV2_Review/task13_01_hero_framing_promenade.png")

	# 2. Mouse Capture & Release via Tab, Escape, and Left Click
	_send_key(KEY_TAB, true)
	await process_frame
	_send_key(KEY_TAB, false)
	await process_frame
	var tab_captured: bool = (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and hero.free_look_locked)

	_send_key(KEY_ESCAPE, true)
	await process_frame
	_send_key(KEY_ESCAPE, false)
	await process_frame
	var esc_released: bool = (Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and not hero.free_look_locked)

	_send_mouse_button(MOUSE_BUTTON_LEFT, true)
	await process_frame
	_send_mouse_button(MOUSE_BUTTON_LEFT, false)
	await process_frame
	var click_captured: bool = (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and hero.free_look_locked)

	# 3. 360-Degree Horizontal Mouse Rotation + Vertical Pitch Clamping
	var yaw_start: float = hero._cam_yaw
	var ev_rot := InputEventMouseMotion.new()
	ev_rot.relative = Vector2(TAU / hero.SENS_X, 0.0) # exact 2*PI radians in pixels
	hero._unhandled_input(ev_rot)
	await process_frame
	var yaw_end: float = hero._cam_yaw
	var full_rotation_ok: bool = is_equal_approx(absf(yaw_start - yaw_end), TAU)

	# Test vertical pitch clamping [-0.72, 0.35]
	var ev_pitch_up := InputEventMouseMotion.new()
	ev_pitch_up.relative = Vector2(0.0, -2000.0)
	hero._unhandled_input(ev_pitch_up)
	await process_frame
	var pitch_top: float = hero._cam_pitch

	var ev_pitch_down := InputEventMouseMotion.new()
	ev_pitch_down.relative = Vector2(0.0, 4000.0)
	hero._unhandled_input(ev_pitch_down)
	await process_frame
	var pitch_bottom: float = hero._cam_pitch
	var pitch_clamp_ok: bool = is_equal_approx(pitch_top, 0.35) and is_equal_approx(pitch_bottom, -0.72)

	# Rotate to side profile for screenshot 2
	var ev_side := InputEventMouseMotion.new()
	ev_side.relative = Vector2(393.0, -800.0)
	hero._unhandled_input(ev_side)
	await process_frame
	await _save_shot("D:/سباق دراجات/CityV2_Review/task13_02_camera_orbit_360.png")

	# Reset camera to back
	hero._cam_yaw = 0.0
	hero._cam_pitch = -0.22
	pivot.rotation.y = 0.0
	spring_arm.rotation.x = -0.22

	# 4. Smooth Follow & Locomotion Alignment
	var p0: Vector3 = hero.global_position
	var piv0: Vector3 = pivot.global_position
	_send_key(KEY_W, true)
	var max_walk_spd := 0.0
	for _i in range(25):
		await process_frame
		max_walk_spd = maxf(max_walk_spd, Vector2(hero.velocity.x, hero.velocity.z).length())
	_send_key(KEY_SHIFT, true)
	var max_run_spd := 0.0
	for _i in range(25):
		await process_frame
		max_run_spd = maxf(max_run_spd, Vector2(hero.velocity.x, hero.velocity.z).length())
	_send_key(KEY_W, false)
	_send_key(KEY_SHIFT, false)
	for _i in range(10):
		await process_frame

	var piv1: Vector3 = pivot.global_position
	var smooth_follow_ok: bool = piv0.distance_to(piv1) > 2.0 and absf(piv1.y - (hero.global_position.y + 1.58)) < 0.20
	var speed_ok: bool = max_walk_spd > 3.0 and max_run_spd > 6.8

	# 5. Anti-Wall Penetration Test (Building wall at (-421, 6.22, -921))
	hero.global_position = Vector3(-421.0, 0.5, -908.0)
	hero._cam_yaw = PI
	for _i in range(10):
		await process_frame
	var arm_hit_len: float = spring_arm.get_hit_length()
	var wall_anti_clip_ok: bool = arm_hit_len < (spring_arm.spring_length - 0.5) and arm_hit_len >= 0.20
	await _save_shot("D:/سباق دراجات/CityV2_Review/task13_03_wall_anti_clip.png")

	# 6. Bike Camera Orbit & Driving System Integrity
	hero.global_position = bike.global_position + Vector3(-1.4, 0.1, 0.0)
	pivot.global_position = hero.global_position + Vector3(0.0, 1.58, 0.0)
	await process_frame
	_send_key(KEY_F, true)
	await process_frame
	_send_key(KEY_F, false)
	await process_frame
	var mounted: bool = (state_ctrl.state == 1)

	var bcam_basis0: Basis = bike.chase_cam.global_transform.basis
	_send_mouse_button(MOUSE_BUTTON_RIGHT, true)
	await process_frame
	_send_mouse_motion(Vector2(200.0, -40.0), MOUSE_BUTTON_MASK_RIGHT)
	await process_frame
	_send_mouse_button(MOUSE_BUTTON_RIGHT, false)
	await process_frame
	var bcam_basis1: Basis = bike.chase_cam.global_transform.basis
	var bike_cam_ok: bool = mounted and not bcam_basis0.is_equal_approx(bcam_basis1)
	await _save_shot("D:/سباق دراجات/CityV2_Review/task13_04_bike_camera_intact.png")

	_send_key(KEY_F, true)
	await process_frame
	_send_key(KEY_F, false)
	await process_frame
	var dismounted: bool = (state_ctrl.state == 0)

	var all_ok: bool = (
		framing_ok
		and tab_captured and esc_released and click_captured
		and full_rotation_ok and pitch_clamp_ok
		and smooth_follow_ok and speed_ok
		and wall_anti_clip_ok
		and bike_cam_ok and dismounted
	)

	print("=== TASK13 CAMERA FUNCTIONAL REPORT ===")
	print("FRAMING_OK=%s (len=%.1f fov=%.1f sphere=%s top_level=%s)" % [
		str(framing_ok), spring_arm.spring_length, cam.fov, str(has_sphere_shape), str(pivot.top_level)
	])
	print("CAPTURE_RELEASE_OK=%s (tab=%s esc=%s click=%s)" % [
		str(tab_captured and esc_released and click_captured), str(tab_captured), str(esc_released), str(click_captured)
	])
	print("ROT_360_OK=%s (delta=%.3f) PITCH_CLAMP_OK=%s ([%.2f, %.2f])" % [
		str(full_rotation_ok), yaw_start - yaw_end, str(pitch_clamp_ok), pitch_bottom, pitch_top
	])
	print("SMOOTH_FOLLOW_OK=%s SPEEDS_OK=%s (walk=%.2f run=%.2f)" % [
		str(smooth_follow_ok), str(speed_ok), max_walk_spd, max_run_spd
	])
	print("WALL_ANTI_CLIP_OK=%s (hit_len=%.2fm / %.2fm)" % [
		str(wall_anti_clip_ok), arm_hit_len, spring_arm.spring_length
	])
	print("BIKE_CAM_OK=%s DISMOUNT=%s" % [str(bike_cam_ok), str(dismounted)])
	print("RESULT=%s" % ("PASS" if all_ok else "FAIL"))
	quit(0 if all_ok else 1)

func _save_shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if img:
		img.save_png(path)
