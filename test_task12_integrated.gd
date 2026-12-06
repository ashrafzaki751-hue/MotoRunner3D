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

func _count_car_ped_collisions(traffic_mgr: Node, ped_mgr: Node) -> int:
	var hits := 0
	if traffic_mgr == null or ped_mgr == null or not ("_pool" in traffic_mgr):
		return 0
	var peds: Array = ped_mgr._pool.get_all() if ("_pool" in ped_mgr) else []
	for car in traffic_mgr._pool:
		if not is_instance_valid(car) or not car.visible:
			continue
		for ped in peds:
			if not is_instance_valid(ped) or not ped.is_active:
				continue
			var d: float = Vector2(car.global_position.x - ped.global_position.x, car.global_position.z - ped.global_position.z).length()
			if d < 1.35:
				hits += 1
	return hits

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var is_soak := args.has("--soak-10min")

	var packed: PackedScene = load("res://CityV2_CoastalTest.tscn")
	var scene := packed.instantiate()
	root.add_child(scene)
	for _i in range(15):
		await process_frame

	var streamer: Node = scene.get_node("CityStreamerV2")
	var hero: Node = scene.get_node("HeroV3")
	var bike: Node = scene.get_node("BikeV2")
	var state_ctrl: Node = scene.get_node("HeroStateController")
	var traffic_mgr: Node = scene.get_node("TrafficManagerV4")
	var ped_mgr: Node = scene.get_node("PedestrianManager")
	var minimap: Control = scene.get_node("HUD/Minimap")

	if is_soak:
		hero.global_position = bike.global_position + Vector3(-1.4, 0.1, 0.0)
		await process_frame
		state_ctrl.try_mount()
		bike.use_auto_input = true
		bike.auto_throttle = 1.0

		var t0 := Time.get_ticks_msec()
		var fps_sum := 0.0
		var fps_cnt := 0
		var min_fps := 9999.0
		var max_ms := 0.0
		var dc_sum := 0.0
		var dup_cells := false
		var car_ped_collisions := 0
		var frame_prev := t0
		var waypoints := [
			Vector3(-450.0, 0.5, -950.0),
			Vector3(-50.0, 0.5, -50.0),
			Vector3(550.0, 0.5, -350.0),
			Vector3(-550.0, 0.5, 550.0),
			Vector3(-50.0, 0.5, -750.0)
		]
		var wp_idx := 0
		var last_wp_t := t0

		while Time.get_ticks_msec() - t0 < 600000:
			await process_frame
			var now := Time.get_ticks_msec()
			var dt_ms := float(now - frame_prev)
			frame_prev = now
			if now - t0 > 5000:
				max_ms = maxf(max_ms, dt_ms)
				var f := Engine.get_frames_per_second()
				if f > 0.0:
					fps_sum += f; fps_cnt += 1; min_fps = minf(min_fps, f)
				dc_sum += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
				car_ped_collisions += _count_car_ped_collisions(traffic_mgr, ped_mgr)
			if now - last_wp_t > 45000:
				last_wp_t = now
				wp_idx = (wp_idx + 1) % waypoints.size()
				bike.global_position = waypoints[wp_idx]
				streamer.update_streaming(bike.global_position, 25)
				await process_frame
			if not streamer.verify_no_duplicates():
				dup_cells = true

		var ram_mb := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
		var vram_mb := float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / (1024.0 * 1024.0)
		var active_cars := 0
		for c in traffic_mgr._pool:
			if is_instance_valid(c) and c.visible:
				active_cars += 1
		var active_peds: int = ped_mgr.get_active_count()
		print("=== TASK12 10-MIN INTEGRATED SOAK REPORT ===")
		print("AVG_FPS=%.1f MIN_FPS=%.1f MAX_FRAME_MS=%.1f AVG_DC=%.0f RAM=%.2fMB VRAM=%.2fMB ACTIVE_CARS=%d ACTIVE_PEDS=%d CAR_PED_COLLISIONS=%d DUP_CELLS=%s" % [
			fps_sum / float(maxi(fps_cnt, 1)), min_fps, max_ms, dc_sum / float(maxi(fps_cnt, 1)),
			ram_mb, vram_mb, active_cars, active_peds, car_ped_collisions, str(dup_cells)
		])
		quit(0 if not dup_cells else 1)
		return

	# 1. Hero V3 check
	var hero_ok: bool = (
		hero.hero_scene_path == "res://Character_Integration_Test/Models/GTA_Male_Hero_V3.glb"
		and is_equal_approx(hero.model_scale, 1.0)
		and hero.get_bone_count() == 69
		and hero.is_on_floor()
		and absf(hero.global_position.y) < 0.5
	)

	# 2. Free Mouse-Look (Left-click capture, free motion without holding RMB, Escape release)
	var yaw0: float = hero.camera_pivot.rotation.y
	_send_mouse_button(MOUSE_BUTTON_LEFT, true)
	await process_frame
	_send_mouse_button(MOUSE_BUTTON_LEFT, false)
	var captured_free: bool = (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED)
	_send_mouse_motion(Vector2(200.0, -40.0), 0)
	await process_frame
	var yaw1: float = hero.camera_pivot.rotation.y
	_send_key(KEY_ESCAPE, true)
	await process_frame
	_send_key(KEY_ESCAPE, false)
	var released_esc: bool = (Input.mouse_mode == Input.MOUSE_MODE_VISIBLE)
	var foot_cam_ok: bool = captured_free and released_esc and absf(yaw1 - yaw0) > 0.5

	# 3. Walk vs Shift+W Run speed + Jump
	_send_key(KEY_W, true)
	var walk_spd := 0.0
	for _i in range(30):
		await process_frame
		walk_spd = maxf(walk_spd, Vector2(hero.velocity.x, hero.velocity.z).length())
	_send_key(KEY_W, false)
	for _i in range(10):
		await process_frame

	_send_key(KEY_SHIFT, true)
	_send_key(KEY_W, true)
	var run_spd := 0.0
	for _i in range(30):
		await process_frame
		run_spd = maxf(run_spd, Vector2(hero.velocity.x, hero.velocity.z).length())
	_send_key(KEY_W, false)
	_send_key(KEY_SHIFT, false)

	var jc0: int = hero.jump_count
	_send_key(KEY_SPACE, true)
	for i in range(45):
		await process_frame
		if i == 8:
			_send_key(KEY_SPACE, false)
	var jump_ok: bool = hero.jump_count > jc0
	var anims_ok: bool = hero.anims_played.has("Walk") and hero.anims_played.has("Run")
	await _save_shot("D:/سباق دراجات/CityV2_Review/task12_01_coastal_populated.png")

	# 4. Downtown wall collision + Traffic V4 + Realistic Pedestrians in the same scene
	hero._cam_yaw = 0.0
	hero.camera_pivot.rotation.y = 0.0
	hero.global_position = Vector3(-33.0, 0.3, -65.0)
	streamer.update_streaming(hero.global_position, 25)
	for _i in range(15):
		await process_frame
	_send_key(KEY_W, true)
	var wall_hits := 0
	for _i in range(70):
		await process_frame
		if hero.is_on_wall():
			wall_hits += 1
	_send_key(KEY_W, false)

	# Move to Downtown intersection (-50, -50) to observe Traffic V4 + Realistic Peds
	hero.global_position = Vector3(-40.0, 0.3, -40.0)
	bike.global_position = Vector3(-42.0, 0.5, -42.0)
	streamer.update_streaming(hero.global_position, 25)
	for _i in range(90):
		await process_frame
	var active_cars := 0
	for c in traffic_mgr._pool:
		if is_instance_valid(c) and c.visible:
			active_cars += 1
	var active_peds: int = ped_mgr.get_active_count()
	var ped_collisions := _count_car_ped_collisions(traffic_mgr, ped_mgr)
	await _save_shot("D:/سباق دراجات/CityV2_Review/task12_02_downtown_traffic_peds.png")

	# 5. Mount BikeV2 (F) + Bike Camera Orbit + Minimap update
	hero.global_position = bike.global_position + Vector3(-1.4, 0.1, 0.0)
	await process_frame
	_send_key(KEY_F, true)
	await process_frame
	_send_key(KEY_F, false)
	await process_frame
	var mounted: bool = (state_ctrl.state == 1)

	var bcam0: Transform3D = bike.chase_cam.global_transform
	_send_mouse_button(MOUSE_BUTTON_RIGHT, true)
	await process_frame
	_send_mouse_motion(Vector2(180.0, -40.0), MOUSE_BUTTON_MASK_RIGHT)
	await process_frame
	_send_mouse_button(MOUSE_BUTTON_RIGHT, false)
	await process_frame
	var bike_cam_ok: bool = not bcam0.basis.is_equal_approx(bike.chase_cam.global_transform.basis)

	var uv0: Vector2 = minimap.get_player_uv()
	bike.use_auto_input = true
	bike.auto_throttle = 1.0
	for _i in range(45):
		await process_frame
	bike.auto_throttle = 0.0
	bike.use_auto_input = false
	var uv1: Vector2 = minimap.get_player_uv()
	await _save_shot("D:/سباق دراجات/CityV2_Review/task12_03_bike_orbit_populated.png")

	var dup_cells: bool = not streamer.verify_no_duplicates()
	var ok: bool = (
		hero_ok and foot_cam_ok and walk_spd > 3.0 and run_spd > 6.8
		and jump_ok and anims_ok and wall_hits > 0
		and active_cars >= 6 and active_peds >= 6 and ped_collisions == 0
		and mounted and bike_cam_ok and uv0.distance_to(uv1) > 0.005 and not dup_cells
	)

	print("=== TASK12 INTEGRATED GAMEPLAY REPORT ===")
	print("HERO_V3_OK=%s WALK_SPD=%.2f RUN_SPD=%.2f JUMP=%s ANIMS=%s WALL_HITS=%d" % [
		str(hero_ok), walk_spd, run_spd, str(jump_ok), str(anims_ok), wall_hits
	])
	print("FOOT_CAM_OK=%s BIKE_MOUNT=%s BIKE_CAM_OK=%s MINIMAP_DELTA=%.4f" % [
		str(foot_cam_ok), str(mounted), str(bike_cam_ok), uv0.distance_to(uv1)
	])
	print("ACTIVE_CARS=%d ACTIVE_PEDS=%d CAR_PED_COLLISIONS=%d DUP_CELLS=%s" % [
		active_cars, active_peds, ped_collisions, str(dup_cells)
	])
	print("RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _save_shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if img:
		img.save_png(path)
