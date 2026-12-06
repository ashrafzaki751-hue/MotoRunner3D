extends SceneTree

## Verification & 5-minute performance soak test for CityV2_CoastalTest.tscn (Task 08 Phase A).
## Default runs functional tests + saves 3 previews to D:\سباق دراجات\CityV2_Review\;
## pass "--soak-5min" for 300s performance soak (no PNGs saved during measurement).

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var soak_mode := false
	for a in OS.get_cmdline_user_args():
		if a == "--soak-5min":
			soak_mode = true

	var packed: PackedScene = load("res://CityV2_CoastalTest.tscn")
	var scene := packed.instantiate()
	root.add_child(scene)

	for _i in range(45):
		await process_frame

	var hero: Node3D = scene.get_node("HeroV3")
	var bike: Node3D = scene.get_node("BikeV2")
	var state_ctrl = scene.get_node("HeroStateController")
	var streamer = scene.get_node("CityStreamerV2")
	var ocean = scene.get_node("OceanHorizonV2")

	if soak_mode:
		# Mount bike and drive back and forth along North & East coastal promenade for 300s (no PNGs!)
		hero.global_position = bike.global_position + Vector3(-1.5, 0.1, 0.0)
		await process_frame
		state_ctrl.try_mount()
		await process_frame

		var t0 := Time.get_ticks_msec() / 1000.0
		var fps_sum := 0.0
		var fps_cnt := 0
		var min_fps := 9999.0
		var max_ms := 0.0
		var dc_sum := 0.0
		var dup_cells := false
		var dir_x := 1.0

		while true:
			await process_frame
			var t := (Time.get_ticks_msec() / 1000.0) - t0
			if t >= 300.0:
				break
			var dt := get_root().get_process_delta_time()
			max_ms = maxf(max_ms, dt * 1000.0)
			if t > 3.0:
				bike.global_position.x += 18.0 * dt * dir_x
				if bike.global_position.x > 650.0: dir_x = -1.0
				elif bike.global_position.x < -750.0: dir_x = 1.0
				var f := Engine.get_frames_per_second()
				if f > 0.0:
					fps_sum += f; fps_cnt += 1; min_fps = minf(min_fps, f)
				dc_sum += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
			if not streamer.verify_no_duplicates():
				dup_cells = true

		var ram_mb := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
		var vram_mb := float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / (1024.0 * 1024.0)
		print("=== COASTAL PHASE A 5-MIN SOAK REPORT ===")
		print("AVG_FPS=%.1f MIN_FPS=%.1f MAX_FRAME_MS=%.1f AVG_DC=%.0f RAM=%.2fMB VRAM=%.2fMB DUP_CELLS=%s" % [
			fps_sum / float(maxi(fps_cnt, 1)), min_fps, max_ms, dc_sum / float(maxi(fps_cnt, 1)), ram_mb, vram_mb, str(dup_cells)
		])
		quit(0 if not dup_cells else 1)
		return

	# Functional Verification
	var ocean_ok: bool = ocean.get_child_count() == 2

	# 1. Walk along North promenade (z = -965, x = -452 -> -430)
	hero.use_auto_input = true
	hero.auto_move_input = Vector2(1.0, 0.0) # East along promenade
	for _i in range(45):
		await process_frame
	var promenade_ok: bool = hero.is_on_floor() and hero.walk_distance > 2.0
	await _save_shot("D:/سباق دراجات/CityV2_Review/coastal_01_promenade_horizon.png")

	# 2. Walk North onto sandy beach (z = -965 -> -996) & verify beach floor & water-edge stop
	hero.auto_move_input = Vector2(0.0, -1.0)
	hero.auto_sprint = true
	var reached_beach := false
	var stopped_at_water := false
	for f in range(320):
		await process_frame
		if hero.global_position.z < -975.0 and hero.is_on_floor():
			reached_beach = true
		if f == 55:
			await _save_shot("D:/سباق دراجات/CityV2_Review/coastal_02_beach_walk.png")
		if hero.is_on_wall() and hero.global_position.z < -985.0:
			stopped_at_water = true
			break
	hero.use_auto_input = false
	var min_z_reached: float = hero.global_position.z
	var not_underwater: bool = hero.global_position.y > -0.8

	# 3. Test Bike access on connected coastal road (-450, -950 -> +150, -950 -> East cell (19,0) beach!)
	hero.global_position = bike.global_position + Vector3(-1.5, 0.2, 0.0)
	await process_frame
	var mounted: bool = state_ctrl.try_mount()
	bike.use_auto_input = true
	bike.auto_throttle = 1.0
	for _i in range(90):
		await process_frame
	var bike_dist: float = absf(bike.global_position.x - (-450.0))
	bike.auto_throttle = 0.0
	bike.use_auto_input = false

	# 4. Teleport near East coastal beach cell (19, 5) to verify East beach + ocean streaming
	bike.global_position = Vector3(925.0, 0.5, -450.0)
	streamer.update_streaming(bike.global_position, 9)
	for _i in range(15):
		await process_frame
	await _save_shot("D:/سباق دراجات/CityV2_Review/coastal_03_east_coast.png")

	var dup_cells: bool = not streamer.verify_no_duplicates()
	print("=== COASTAL PHASE A FUNCTIONAL REPORT ===")
	print("OCEAN_OK=%s PROMENADE_OK=%s REACHED_BEACH=%s STOPPED_AT_WATER=%s MIN_Z=%.1f NOT_UNDERWATER=%s" % [
		str(ocean_ok), str(promenade_ok), str(reached_beach), str(stopped_at_water), min_z_reached, str(not_underwater)
	])
	print("BIKE_MOUNTED=%s BIKE_COAST_DIST=%.1fm DUP_CELLS=%s" % [
		str(mounted), bike_dist, str(dup_cells)
	])
	var ok: bool = ocean_ok and promenade_ok and reached_beach and stopped_at_water and not_underwater and mounted and bike_dist > 20.0 and not dup_cells
	print("RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _save_shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if img:
		img.save_png(path)
