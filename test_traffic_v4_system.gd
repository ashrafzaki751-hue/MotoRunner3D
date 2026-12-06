extends SceneTree

## Comprehensive verification & 5-minute soak test for Advanced Traffic V4.
## Default runs 32s functional check; pass "--soak-5min" for full 300s soak.

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	DirAccess.make_dir_recursive_absolute("D:/سباق دراجات/moto-runner-3d-mobile-test/TestResults")
	DirAccess.make_dir_recursive_absolute("D:/سباق دراجات/moto-runner-3d-mobile-test/TestScreenshots")

	var soak_mode := false
	var custom_duration := -1.0
	for a in OS.get_cmdline_user_args():
		if a == "--soak-5min":
			soak_mode = true
		elif a.begins_with("--duration="):
			custom_duration = float(a.substr(11))

	var duration_sec := custom_duration if custom_duration > 0.0 else (300.0 if soak_mode else 32.0)
	var packed: PackedScene = load("res://CityV4_TrafficTest.tscn")
	if packed == null:
		printerr("FAIL: Could not load CityV4_TrafficTest.tscn")
		quit(1)
		return

	var scene := packed.instantiate()
	root.add_child(scene)

	for _i in range(6):
		await process_frame

	var bike: Node3D = scene.get_node("BikeV2")
	var traffic = scene.get_node("TrafficManagerV4")
	var streamer = scene.get_node("CityStreamerV2")
	var sig = traffic.get_signal_controller()
	var sig_vis = traffic._signal_visuals

	# Verify wheel rotation in Forward, Stopped, and Reverse modes on car 0
	var test_car = traffic._pool[0]
	var w_nodes_count: int = test_car._wheel_nodes.size()
	var w_fwd_before: float = test_car.wheel_spin_accum
	for _i in range(15):
		await process_frame
	var w_fwd_delta: float = test_car.wheel_spin_accum - w_fwd_before

	# Stopped check
	test_car.set_physics_process(false)
	var w_stop_before: float = test_car.wheel_spin_accum
	test_car.current_speed = 0.0
	test_car._spin_wheels(0.016)
	var w_stop_delta: float = absf(test_car.wheel_spin_accum - w_stop_before)

	# Reverse check
	var w_rev_before: float = test_car.wheel_spin_accum
	test_car.current_speed = -6.0
	test_car._spin_wheels(0.05)
	var w_rev_delta: float = test_car.wheel_spin_accum - w_rev_before
	test_car.current_speed = 0.0
	test_car.set_physics_process(true)

	# Capture 3D intersection traffic light screenshot at crossroad (-350, -250)
	bike.global_position = Vector3(-350.0, 0.5, -268.0)
	for _i in range(12):
		await process_frame
	await _save_shot("D:/سباق دراجات/moto-runner-3d-mobile-test/TestScreenshots/traffic_v4_signal_3d.png")

	var start_time := Time.get_ticks_msec() / 1000.0
	var fps_sum := 0.0
	var fps_count := 0
	var min_fps := 9999.0
	var duplicate_cells_detected := false
	var t := 0.0
	var move_dir := 1.0
	var shot_overview := false

	while true:
		await process_frame
		t = (Time.get_ticks_msec() / 1000.0) - start_time
		if t >= duration_sec:
			break

		# Patrol between roundabout (6,6) at (-350,-350) and urban intersections (-350, +150)
		if t > 8.0:
			var dt := get_root().get_process_delta_time()
			bike.global_position.z += 12.0 * dt * move_dir
			if bike.global_position.z > 150.0:
				move_dir = -1.0
			elif bike.global_position.z < -350.0:
				move_dir = 1.0

		if not shot_overview and t > 14.0:
			shot_overview = true
			await _save_shot("D:/سباق دراجات/moto-runner-3d-mobile-test/TestScreenshots/traffic_v4_overview.png")

		if t > 2.0:
			var fps := Engine.get_frames_per_second()
			if fps > 0.0:
				fps_sum += fps
				fps_count += 1
				min_fps = minf(min_fps, fps)

		if not streamer.verify_no_duplicates():
			duplicate_cells_detected = true

	var avg_fps := fps_sum / float(maxi(fps_count, 1))
	var ram_mb := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
	var vram_mb := float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / (1024.0 * 1024.0)

	var red_stops := 0
	var green_gos := 0
	var ped_yields := 0
	var car_cols := 0
	var ped_cols := 0
	var rb_entries := 0
	var rb_exits := 0
	var unique_cars := {}

	var rb_stuck_at_end := 0
	var per_car_lines: Array[String] = []
	for v in traffic._pool:
		unique_cars[v.get_instance_id()] = true
		red_stops += v.red_stop_count
		green_gos += v.green_go_count
		ped_yields += v.pedestrian_yield_count
		car_cols += v.car_collision_count
		ped_cols += v.ped_collision_count
		rb_entries += v.roundabout_entries
		rb_exits += v.roundabout_exits
		if v._was_in_roundabout and v.current_speed < 0.15:
			rb_stuck_at_end += 1
		per_car_lines.append("CAR_%d entries=%d exits=%d max_stop=%.1fs in_rb=%s spd=%.1f" % [
			v.vehicle_id, v.roundabout_entries, v.roundabout_exits, v.max_zero_speed_streak, str(v._was_in_roundabout), v.current_speed
		])
		for log_line in v.ped_collision_logs:
			print("PED_COL_LOG: " + log_line)

	var lines := PackedStringArray([
		"=== TRAFFIC V4 TEST REPORT (DURATION=%.1fs) ===" % t,
		"POOL_CAPACITY=%d ACTIVE_END=%d UNIQUE_CARS=%d DENSITY_SCALES=%d" % [
			traffic.get_pool_size(), traffic.get_active_count(), unique_cars.size(), traffic.density_scale_events
		],
		"RECYCLES=%d ROUTE_ADVANCES=%d" % [traffic.recycle_count, traffic.route_advances],
		"SIGNAL_TRANSITIONS=%d SIGNAL_CONFLICTS=%d RED_STOPS=%d GREEN_GOS=%d" % [
			sig.transition_count, sig.conflict_violations, red_stops, green_gos
		],
		"SIGNAL_3D_UPDATES=%d LAMPS_R=%d LAMPS_Y=%d LAMPS_G=%d" % [
			sig_vis.visual_sync_updates, sig_vis.active_red_lamps, sig_vis.active_yellow_lamps, sig_vis.active_green_lamps
		],
		"WHEEL_NODES=%d WHEEL_FWD_DELTA=%.3f WHEEL_STOP_DELTA=%.5f WHEEL_REV_DELTA=%.3f" % [
			w_nodes_count, w_fwd_delta, w_stop_delta, w_rev_delta
		],
		"YELLOW_STOPS=%d YELLOW_CLEARS=%d" % [sig.yellow_stop_count, sig.yellow_clear_count],
		"CAR_COLLISIONS=%d PED_COLLISIONS=%d PED_YIELDS=%d" % [car_cols, ped_cols, ped_yields],
		"ROUNDABOUT_ENTRIES=%d ROUNDABOUT_EXITS=%d RB_STUCK_AT_END=%d DUPLICATE_CELLS=%s" % [
			rb_entries, rb_exits, rb_stuck_at_end, str(duplicate_cells_detected)
		],
		"AVG_FPS=%.1f MIN_FPS=%.1f RAM_MB=%.2f VRAM_MB=%.2f" % [
			avg_fps, min_fps, ram_mb, vram_mb
		]
	])
	for pc in per_car_lines:
		lines.append(pc)

	var ok := true
	if traffic.get_pool_size() != 10 or unique_cars.size() != 10:
		printerr("FAIL: Pool size or unique car count mismatch")
		ok = false
	if sig.transition_count < 2 or sig.conflict_violations > 0:
		printerr("FAIL: Signal transitions or conflict check failed")
		ok = false
	if car_cols > 0 or ped_cols > 0:
		printerr("FAIL: Collision detected (cars=%d, peds=%d)" % [car_cols, ped_cols])
		ok = false
	if duplicate_cells_detected:
		printerr("FAIL: Duplicate city cells detected")
		ok = false
	if traffic.route_advances < 2:
		printerr("FAIL: Vehicles did not advance routes")
		ok = false

	lines.append("RESULT=%s" % ("PASS" if ok else "FAIL"))
	var report_text := "\n".join(lines)
	print(report_text)

	var f := FileAccess.open("D:/سباق دراجات/moto-runner-3d-mobile-test/TestResults/traffic_v4_report.txt", FileAccess.WRITE)
	if f:
		f.store_string(report_text + "\n")
		f.close()

	quit(0 if ok else 1)

func _save_shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if img:
		img.save_png(path)
