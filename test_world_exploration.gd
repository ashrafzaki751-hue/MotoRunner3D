extends SceneTree

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var is_soak := args.has("--soak-5min")

	var packed: PackedScene = load("res://CityV2_CoastalTest.tscn")
	var scene := packed.instantiate()
	root.add_child(scene)
	for _i in range(12):
		await process_frame

	var streamer: Node = scene.get_node("CityStreamerV2")
	var hero: Node = scene.get_node("HeroV3")
	var bike: Node = scene.get_node("BikeV2")
	var state_ctrl: Node = scene.get_node("HeroStateController")
	var ocean: Node = scene.get_node("OceanHorizonV2")
	var skirt: Node = scene.get_node("WorldBoundarySkirtV2")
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
		var frame_prev := t0
		# Cruise a multi-district loop across North Coastal -> Highway -> Downtown -> Industrial -> Financial
		var waypoints := [
			Vector3(-450.0, 0.5, -950.0),
			Vector3(-450.0, 0.5, -750.0),
			Vector3(0.0, 0.5, -50.0),
			Vector3(550.0, 0.5, -350.0),
			Vector3(-550.0, 0.5, 550.0),
			Vector3(925.0, 0.5, 450.0)
		]
		var wp_idx := 0
		var last_wp_t := t0

		while Time.get_ticks_msec() - t0 < 300000:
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
			if now - last_wp_t > 25000:
				last_wp_t = now
				wp_idx = (wp_idx + 1) % waypoints.size()
				bike.global_position = waypoints[wp_idx]
				streamer.update_streaming(bike.global_position, 25)
				await process_frame
			if not streamer.verify_no_duplicates():
				dup_cells = true

		var ram_mb := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
		var vram_mb := float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / (1024.0 * 1024.0)
		print("=== TASK10 5-MIN SOAK REPORT ===")
		print("AVG_FPS=%.1f MIN_FPS=%.1f MAX_FRAME_MS=%.1f AVG_DC=%.0f RAM=%.2fMB VRAM=%.2fMB DUP_CELLS=%s" % [
			fps_sum / float(maxi(fps_cnt, 1)), min_fps, max_ms, dc_sum / float(maxi(fps_cnt, 1)), ram_mb, vram_mb, str(dup_cells)
		])
		quit(0 if not dup_cells else 1)
		return

	# 1. Horizon & Streaming Checks
	var horizon_ok: bool = ocean.get_child_count() == 2 and skirt.get_child_count() == 2
	var load_r_ok: bool = streamer.load_radius == 2 and streamer.active_cells.size() >= 12

	await _save_shot("D:/سباق دراجات/CityV2_Review/task10_01_north_coastal_minimap.png")

	# 2. Test all 4 outer edges prevent falling outside playable world
	var edge_ok := true
	# North water edge (z=-990 -> -1000)
	hero.use_auto_input = true
	hero.auto_move_input = Vector2(0.0, -1.0)
	hero.auto_sprint = true
	hero.global_position = Vector3(-450.0, 0.3, -985.0)
	for _i in range(90):
		await process_frame
	if hero.global_position.y < -0.8 or hero.global_position.z < -1001.0:
		edge_ok = false

	# West boundary (x=-988 -> -1000)
	hero.global_position = Vector3(-985.0, 0.3, 50.0)
	streamer.update_streaming(hero.global_position, 25)
	for _i in range(10):
		await process_frame
	hero.auto_move_input = Vector2(-1.0, 0.0)
	for _i in range(90):
		await process_frame
	var west_stopped: bool = hero.global_position.x > -1000.0 and hero.global_position.y > -0.8
	await _save_shot("D:/سباق دراجات/CityV2_Review/task10_02_west_outskirts_boundary.png")
	if not west_stopped:
		edge_ok = false

	# South boundary (z=+985 -> +1000)
	hero.global_position = Vector3(50.0, 0.3, 985.0)
	streamer.update_streaming(hero.global_position, 25)
	for _i in range(10):
		await process_frame
	hero.auto_move_input = Vector2(0.0, 1.0)
	for _i in range(90):
		await process_frame
	var south_stopped: bool = hero.global_position.z < 1000.0 and hero.global_position.y > -0.8
	if not south_stopped:
		edge_ok = false

	# East water edge (x=+950 -> +964 DeepWaterEdgeCol)
	hero.global_position = Vector3(950.0, 0.3, -450.0)
	streamer.update_streaming(hero.global_position, 25)
	for _i in range(10):
		await process_frame
	hero.auto_move_input = Vector2(1.0, 0.0)
	for _i in range(90):
		await process_frame
	var east_stopped: bool = hero.global_position.x < 1000.0 and hero.global_position.y > -0.8
	if not east_stopped:
		edge_ok = false
	hero.use_auto_input = false

	# 3. Test 5-district exploration + minimap tracking on BikeV2
	var bfs: Dictionary = streamer.grid_data.verify_road_connectivity()
	var bfs_ok: bool = bfs.get("connected", false) and bfs.get("total_road_cells", 0) == 199

	hero.global_position = bike.global_position + Vector3(-1.4, 0.1, 0.0)
	await process_frame
	var mounted: bool = state_ctrl.try_mount()

	var districts_seen: Dictionary = {}
	var probe_points := [
		Vector3(-450.0, 0.5, -950.0), # Coastal
		Vector3(-50.0, 0.5, -750.0),  # Highway
		Vector3(-50.0, 0.5, -50.0),   # Downtown
		Vector3(550.0, 0.5, -350.0),  # Financial
		Vector3(-550.0, 0.5, 550.0)   # Industrial
	]
	for pt in probe_points:
		bike.global_position = pt
		streamer.update_streaming(pt, 25)
		for _i in range(6):
			await process_frame
		districts_seen[minimap._district_name] = true

	# Ride in Downtown & verify minimap UV + yaw update
	bike.global_position = Vector3(-50.0, 0.5, -50.0)
	streamer.update_streaming(bike.global_position, 25)
	for _i in range(8):
		await process_frame
	var uv0: Vector2 = minimap.get_player_uv()
	var yaw0: float = minimap._player_yaw
	bike.use_auto_input = true
	bike.auto_throttle = 1.0
	bike.auto_steer = 0.6
	for _i in range(50):
		await process_frame
	var uv1: Vector2 = minimap.get_player_uv()
	var yaw1: float = minimap._player_yaw
	bike.auto_throttle = 0.0
	bike.auto_steer = 0.0
	bike.use_auto_input = false
	await _save_shot("D:/سباق دراجات/CityV2_Review/task10_03_downtown_riding_minimap.png")

	var minimap_ok: bool = minimap._map_tex != null and uv0.distance_to(uv1) > 0.005 and absf(yaw1 - yaw0) > 0.1
	var all_districts_ok: bool = districts_seen.size() == 5
	var dup_cells: bool = not streamer.verify_no_duplicates()

	print("=== TASK10 WORLD BOUNDARIES, EXPLORATION & MINIMAP REPORT ===")
	print("HORIZON_OK=%s LOAD_R_OK=%s ACTIVE_CELLS=%d" % [str(horizon_ok), str(load_r_ok), streamer.active_cells.size()])
	print("EDGE_SAFE=%s (west=%s south=%s east=%s)" % [str(edge_ok), str(west_stopped), str(south_stopped), str(east_stopped)])
	print("BFS_OK=%s MOUNTED=%s DISTRICTS_SEEN=%d (%s)" % [str(bfs_ok), str(mounted), districts_seen.size(), str(districts_seen.keys())])
	print("MINIMAP_OK=%s UV_DELTA=%.4f YAW_DELTA=%.3f DUP_CELLS=%s" % [str(minimap_ok), uv0.distance_to(uv1), absf(yaw1 - yaw0), str(dup_cells)])
	var ok: bool = horizon_ok and load_r_ok and edge_ok and bfs_ok and mounted and all_districts_ok and minimap_ok and not dup_cells
	print("RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _save_shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if img:
		img.save_png(path)
