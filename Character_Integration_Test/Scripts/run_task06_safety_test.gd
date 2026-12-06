extends SceneTree

## Task06 Safety & Performance Test for RealisticPedestrianController + TrafficManagerV4.
## Default runs 20s sanity check; pass "--soak-5min" for full 300s soak (no PNGs saved).

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var soak_mode := false
	for a in OS.get_cmdline_user_args():
		if a == "--soak-5min":
			soak_mode = true

	var duration_sec := 300.0 if soak_mode else 20.0
	var packed: PackedScene = load("res://Character_Integration_Test/Test_Pedestrian_TrafficV4_V6.tscn")
	var scene := packed.instantiate()
	root.add_child(scene)

	# Warmup 60 frames (excluded from steady-state FPS)
	for _i in range(60):
		await process_frame

	var bike: Node3D = scene.get_node("BikeV2")
	var ped_mgr = scene.get_node("PedestrianManager")
	var traffic = scene.get_node("TrafficManagerV4")

	var t0 := Time.get_ticks_msec() / 1000.0
	var move_dir := 1.0
	var fps_sum := 0.0
	var fps_cnt := 0
	var min_fps := 9999.0
	var max_ms := 0.0
	var dc_sum := 0.0

	while true:
		await process_frame
		var t := (Time.get_ticks_msec() / 1000.0) - t0
		if t >= duration_sec:
			break
		var dt := get_root().get_process_delta_time()
		max_ms = maxf(max_ms, dt * 1000.0)
		if t > 3.0:
			bike.global_position.z += 12.0 * dt * move_dir
			if bike.global_position.z > 150.0: move_dir = -1.0
			elif bike.global_position.z < -350.0: move_dir = 1.0
		if t > 2.0:
			var f := Engine.get_frames_per_second()
			if f > 0.0:
				fps_sum += f; fps_cnt += 1; min_fps = minf(min_fps, f)
			dc_sum += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)

	var car_cols := 0
	var ped_cols := 0
	var ped_yields := 0
	for v in traffic._pool:
		car_cols += v.car_collision_count
		ped_cols += v.ped_collision_count
		ped_yields += v.pedestrian_yield_count

	var avoid_events := 0
	var wait_cross_events := 0
	var total_walked := 0.0
	for p in ped_mgr._pool.get_all():
		avoid_events += p.vehicle_avoids
		wait_cross_events += p.wait_crossing_events
		total_walked += p.distance_walked

	var ram_mb := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
	var vram_mb := float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / (1024.0 * 1024.0)

	print("=== TASK06 REALISTIC PEDESTRIAN SAFETY REPORT (DURATION=%.1fs) ===" % duration_sec)
	print("PED_COLLISIONS=%d CAR_COLLISIONS=%d PED_YIELDS=%d" % [ped_cols, car_cols, ped_yields])
	print("AVOID_VEHICLE=%d WAIT_CROSSING=%d TOTAL_WALKED=%.1fm RECYCLES=%d" % [
		avoid_events, wait_cross_events, total_walked, ped_mgr.total_recycles
	])
	print("AVG_FPS=%.1f MIN_FPS=%.1f MAX_FRAME_MS=%.1f AVG_DC=%.0f RAM=%.2fMB VRAM=%.2fMB" % [
		fps_sum / float(maxi(fps_cnt, 1)), min_fps, max_ms, dc_sum / float(maxi(fps_cnt, 1)), ram_mb, vram_mb
	])
	var ok := (car_cols == 0 and ped_cols == 0)
	print("RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
