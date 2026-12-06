extends SceneTree

## Automated verification & 5-minute soak test for Advanced Traffic System V3.
## Default runs 25s functional check; pass "--soak-5min" via user args for full 300s soak.

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var soak_mode := false
	for a in OS.get_cmdline_user_args():
		if a == "--soak-5min":
			soak_mode = true

	var duration_sec := 300.0 if soak_mode else 24.0
	var packed: PackedScene = load("res://CityV3_TrafficTest.tscn")
	if packed == null:
		printerr("FAIL: Could not load CityV3_TrafficTest.tscn")
		quit(1)
		return

	var scene := packed.instantiate()
	root.add_child(scene)

	for _i in range(5):
		await process_frame

	var bike: Node3D = scene.get_node("BikeV2")
	var traffic = scene.get_node("TrafficManagerV3")
	var streamer = scene.get_node("CityStreamerV2")
	var sig = traffic.get_signal_controller()

	var start_time := Time.get_ticks_msec() / 1000.0
	var fps_sum := 0.0
	var fps_count := 0
	var min_fps := 9999.0
	var duplicate_cells_detected := false
	var t := 0.0
	var move_dir := 1.0

	while true:
		await process_frame
		t = (Time.get_ticks_msec() / 1000.0) - start_time
		if t >= duration_sec:
			break

		# Patrol BikeV2 gently back and forth along the road so streaming, recycling, and roundabouts are exercised
		if t > 3.0:
			var dt := get_root().get_process_delta_time()
			bike.global_position.z += 14.0 * dt * move_dir
			if bike.global_position.z > 250.0:
				move_dir = -1.0
			elif bike.global_position.z < -350.0:
				move_dir = 1.0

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

	for v in traffic._pool:
		unique_cars[v.get_instance_id()] = true
		red_stops += v.red_stop_count
		green_gos += v.green_go_count
		ped_yields += v.pedestrian_yield_count
		car_cols += v.car_collision_count
		ped_cols += v.ped_collision_count
		rb_entries += v.roundabout_entries
		rb_exits += v.roundabout_exits

	print("=== TRAFFIC V3 TEST REPORT (DURATION=%.1fs) ===" % t)
	print("POOL_SIZE=%d UNIQUE_CARS=%d RECYCLES=%d ROUTE_ADVANCES=%d" % [
		traffic.get_pool_size(), unique_cars.size(), traffic.recycle_count, traffic.route_advances
	])
	print("SIGNAL_TRANSITIONS=%d SIGNAL_CONFLICTS=%d RED_STOPS=%d GREEN_GOS=%d" % [
		sig.transition_count, sig.conflict_violations, red_stops, green_gos
	])
	print("CAR_COLLISIONS=%d PED_COLLISIONS=%d PED_YIELDS=%d" % [
		car_cols, ped_cols, ped_yields
	])
	print("ROUNDABOUT_ENTRIES=%d ROUNDABOUT_EXITS=%d DUPLICATE_CELLS=%s" % [
		rb_entries, rb_exits, str(duplicate_cells_detected)
	])
	print("AVG_FPS=%.1f MIN_FPS=%.1f RAM_MB=%.2f VRAM_MB=%.2f" % [
		avg_fps, min_fps, ram_mb, vram_mb
	])

	var ok := true
	if traffic.get_pool_size() != 8 or unique_cars.size() != 8:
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

	print("RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
