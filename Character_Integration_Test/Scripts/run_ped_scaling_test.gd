extends SceneTree

## Benchmarks 1, 2, 4, and 8 active realistic pedestrians (CHR-M02 & CHR-C04) + TrafficManagerV4.
## Pass "--optimized" to test Phase 5 texture/LOD optimization; pass "--soak-5min" for 300s soak (no PNGs).

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var opt_mode := false
	var soak_mode := false
	for a in OS.get_cmdline_user_args():
		if a == "--optimized":
			opt_mode = true
		elif a == "--soak-5min":
			soak_mode = true

	var packed: PackedScene = load("res://Character_Integration_Test/Test_Pedestrian_TrafficV4.tscn")
	var scene := packed.instantiate()
	var ped_mgr = scene.get_node("PedestrianManager")
	ped_mgr.optimize_textures = opt_mode
	ped_mgr.active_ped_target = 8 if soak_mode else 1
	root.add_child(scene)

	# Warmup 60 frames (excluded from steady-state FPS)
	for _i in range(60):
		await process_frame

	var bike: Node3D = scene.get_node("BikeV2")
	var traffic = scene.get_node("TrafficManagerV4")

	if soak_mode:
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
			if t >= 300.0:
				break
			var dt := get_root().get_process_delta_time()
			max_ms = maxf(max_ms, dt * 1000.0)
			if t > 5.0:
				bike.global_position.z += 12.0 * dt * move_dir
				if bike.global_position.z > 150.0: move_dir = -1.0
				elif bike.global_position.z < -350.0: move_dir = 1.0
			if t > 3.0:
				var f := Engine.get_frames_per_second()
				if f > 0.0:
					fps_sum += f; fps_cnt += 1; min_fps = minf(min_fps, f)
				dc_sum += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)

		var car_cols := 0
		var ped_cols := 0
		for v in traffic._pool:
			car_cols += v.car_collision_count
			ped_cols += v.ped_collision_count
		var ram_mb := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
		var vram_mb := float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / (1024.0 * 1024.0)
		print("=== 5-MIN SOAK (8 REALISTIC PEDS, OPT=%s) ===" % str(opt_mode))
		print("AVG_FPS=%.1f MIN_FPS=%.1f MAX_FRAME_MS=%.1f AVG_DC=%.0f RAM=%.2fMB VRAM=%.2fMB CAR_COLS=%d PED_COLS=%d" % [
			fps_sum / float(maxi(fps_cnt, 1)), min_fps, max_ms, dc_sum / float(maxi(fps_cnt, 1)), ram_mb, vram_mb, car_cols, ped_cols
		])
		quit(0)
		return

	# Scaling test: 1, 2, 4, 8 pedestrians
	print("=== SCALING BENCHMARK (OPT=%s) ===" % str(opt_mode))
	for n in [1, 2, 4, 8]:
		ped_mgr.set_active_target(n)
		# Settle 2.5s
		var sw := Time.get_ticks_msec() / 1000.0
		while (Time.get_ticks_msec() / 1000.0) - sw < 2.5:
			await process_frame

		var fps_sum := 0.0
		var fps_cnt := 0
		var min_fps := 9999.0
		var max_ms := 0.0
		var dc_sum := 0.0
		var sm := Time.get_ticks_msec() / 1000.0
		while (Time.get_ticks_msec() / 1000.0) - sm < 10.0:
			await process_frame
			var dt := get_root().get_process_delta_time()
			max_ms = maxf(max_ms, dt * 1000.0)
			var f := Engine.get_frames_per_second()
			if f > 0.0:
				fps_sum += f; fps_cnt += 1; min_fps = minf(min_fps, f)
			dc_sum += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)

		var ram_mb := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
		var vram_mb := float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / (1024.0 * 1024.0)
		print("PEDS=%d | AVG_FPS=%.1f | MIN_FPS=%.1f | MAX_MS=%.1f | DC=%.0f | RAM=%.2fMB | VRAM=%.2fMB" % [
			n, fps_sum / float(maxi(fps_cnt, 1)), min_fps, max_ms, dc_sum / float(maxi(fps_cnt, 1)), ram_mb, vram_mb
		])
	quit(0)
