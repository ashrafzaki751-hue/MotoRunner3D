extends SceneTree

## Task 17.2 — Grand Marina & Harbor Verification, Integration, Soak Test & Benchmark

const METRICS_PATH := "D:/سباق دراجات/CityV2_Review/task17_2_metrics.txt"
const LOG_PATH := "D:/سباق دراجات/CityV2_Review/task17_2_test.log"
const SHOT_DIR := "D:/سباق دراجات/CityV2_Review/"

var _log_file: FileAccess = null

func _log(msg: String) -> void:
	print(msg)
	if _log_file:
		_log_file.store_line(msg)
		_log_file.flush()

func _save_screenshot(path: String) -> void:
	for i in range(14):
		await process_frame
	await RenderingServer.frame_post_draw
	var tex := root.get_texture()
	if tex:
		var img := tex.get_image()
		if img and not img.is_empty():
			img.save_png(path)
			_log("Screenshot: " + path)
		else:
			_log("WARNING: Empty image for " + path)
	for i in range(6):
		await process_frame

func _init() -> void:
	_log_file = FileAccess.open(LOG_PATH, FileAccess.WRITE)
	_log("==================================================")
	_log("   TASK 17.2 GRAND MARINA & HARBOR VERIFICATION   ")
	_log("==================================================")
	_log("Timestamp: " + Time.get_datetime_string_from_system())

	var packed: PackedScene = load("res://CityV2_CoastalTest.tscn")
	if not packed:
		_log("ERROR: Failed to load CityV2_CoastalTest.tscn")
		quit(1)
		return

	var scene := packed.instantiate()
	root.add_child(scene)
	for i in range(20):
		await process_frame

	var streamer: CityStreamerV2 = scene.get_node_or_null("CityStreamerV2")
	var hero = scene.get_node_or_null("HeroV3")
	var ocean = scene.get_node_or_null("OceanHorizonV2")
	var state_ctrl = scene.get_node_or_null("HeroStateController")
	var traffic = scene.get_node_or_null("TrafficManagerV4")
	var peds = scene.get_node_or_null("PedestrianManager")

	if not streamer or not hero or not ocean:
		_log("ERROR: Missing core nodes (streamer/hero/ocean)")
		quit(1)
		return

	# 1. Position Hero on Grand Marina Quay at (907, 0.5, -350) -> gx=19, gz=6
	hero.global_position = Vector3(907.0, 0.5, -350.0)
	hero.velocity = Vector3.ZERO
	streamer.update_streaming(hero.global_position, 25)
	for i in range(30):
		await process_frame

	# Verify runtime marina nodes & offshore vessels
	var marina_cells := 0
	var quay_batches := 0
	var deck_batches := 0
	var yacht_batches := 0
	var pier_cols := 0
	for cell_key in streamer.active_cells.keys():
		var cnode: Node3D = streamer.active_cells[cell_key]
		if cnode.name.begins_with("GrandMarina_"):
			marina_cells += 1
		if cnode.get_node_or_null("Batch_MarinaQuay"):
			quay_batches += 1
		if cnode.get_node_or_null("Batch_MarinaDecks"):
			deck_batches += 1
		if cnode.get_node_or_null("Batch_MarinaYachtHulls"):
			yacht_batches += 1
		if cnode.get_node_or_null("MainPierCol"):
			pier_cols += 1

	var vessel0: Node3D = ocean.get_node_or_null("OffshoreVessel_0")
	var v0_pos_start := vessel0.position if vessel0 else Vector3.ZERO

	_log("Active Cells: %d" % streamer.active_cells.size())
	_log("GrandMarina cells loaded: %d" % marina_cells)
	_log("Batch_MarinaQuay: %d | Batch_MarinaDecks: %d | Batch_MarinaYachtHulls: %d" % [quay_batches, deck_batches, yacht_batches])
	_log("MainPierCol count: %d" % pier_cols)
	_log("TrafficManagerV4 present: %s | PedestrianManager present: %s" % [str(traffic != null), str(peds != null)])
	_log("Streamer no duplicates: %s" % str(streamer.verify_no_duplicates()))

	# --- 2. CLEAN WATERFRONT PERFORMANCE BENCHMARK (300 frames at Grand Marina) ---
	_log("\n--- WATERFRONT PERFORMANCE BENCHMARK (300 frames) ---")
	var fps_sum := 0.0
	var fps_count := 0
	var min_fps := 9999.0
	var max_fps := 0.0
	var dc_sum := 0.0
	var prim_sum := 0.0
	var ram_sum := 0.0
	var vram_sum := 0.0
	var obj_sum := 0.0

	for i in range(300):
		await process_frame
		if hero.camera_pivot:
			hero._cam_yaw += 0.010
			hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 1.6, 0.0)

		var fps := Engine.get_frames_per_second()
		if fps > 0.0:
			fps_sum += fps
			fps_count += 1
			min_fps = minf(min_fps, fps)
			max_fps = maxf(max_fps, fps)

		dc_sum += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		prim_sum += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		obj_sum += Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
		ram_sum += float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
		vram_sum += float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / (1024.0 * 1024.0)

	var n := float(maxi(fps_count, 1))
	var avg_fps := fps_sum / n
	var avg_frame_ms := 1000.0 / maxf(avg_fps, 0.1)
	var avg_dc := dc_sum / n
	var avg_prim := prim_sum / n
	var avg_obj := obj_sum / n
	var avg_ram := ram_sum / n
	var avg_vram := vram_sum / n

	var v0_pos_end := vessel0.position if vessel0 else Vector3.ZERO
	_log("OffshoreVessel_0 moved: %s -> %s (delta=%.2fm)" % [str(v0_pos_start), str(v0_pos_end), v0_pos_start.distance_to(v0_pos_end)])

	_log("\n==================================================")
	_log("     TASK 17.2 GRAND MARINA PERFORMANCE           ")
	_log("==================================================")
	_log("Avg FPS:             %.1f (Frame Time: %.2f ms)" % [avg_fps, avg_frame_ms])
	_log("Min FPS:             %.1f" % min_fps)
	_log("Max FPS:             %.1f" % max_fps)
	_log("Avg Draw Calls:      %.0f" % avg_dc)
	_log("Avg Primitives:      %.0f" % avg_prim)
	_log("Avg Visible Objects: %.0f" % avg_obj)
	_log("Avg RAM:             %.2f MB" % avg_ram)
	_log("Avg VRAM:            %.2f MB" % avg_vram)
	_log("Active Cells:        %d" % streamer.active_cells.size())

	var metrics_file := FileAccess.open(METRICS_PATH, FileAccess.WRITE)
	if metrics_file:
		metrics_file.store_line("avg_fps=%.1f" % avg_fps)
		metrics_file.store_line("avg_frame_ms=%.2f" % avg_frame_ms)
		metrics_file.store_line("min_fps=%.1f" % min_fps)
		metrics_file.store_line("max_fps=%.1f" % max_fps)
		metrics_file.store_line("avg_draw_calls=%.0f" % avg_dc)
		metrics_file.store_line("avg_primitives=%.0f" % avg_prim)
		metrics_file.store_line("avg_visible_objects=%.0f" % avg_obj)
		metrics_file.store_line("avg_ram_mb=%.1f" % avg_ram)
		metrics_file.store_line("avg_vram_mb=%.1f" % avg_vram)
		metrics_file.store_line("active_cells=%d" % streamer.active_cells.size())
		metrics_file.close()

	# --- 3. HERO PIER WALK & BIKE MOUNT/DISMOUNT INTEGRATION CHECKS ---
	# Place Hero onto Main Pier at (945, 0.7, -350) and let physics settle
	hero.global_position = Vector3(945.0, 0.8, -350.0)
	hero.velocity = Vector3.ZERO
	for i in range(25):
		await process_frame
	_log("Hero on Main Pier: pos=%s, on_floor=%s" % [str(hero.global_position), str(hero.is_on_floor())])

	# Screenshot 5: Hero-level view on the pier next to moored yachts
	if hero.camera_pivot:
		hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 1.6, 0.0)
		hero._cam_yaw = deg_to_rad(-110.0)
		hero._cam_pitch = deg_to_rad(-6.0)
	await _save_screenshot(SHOT_DIR + "task17_2_05_hero_on_pier.png")

	# Test Bike Mount / Dismount on Marina Quay (bring BikeV2 next to Hero)
	hero.global_position = Vector3(907.0, 0.5, -350.0)
	var bike := scene.get_node_or_null("BikeV2")
	if bike:
		bike.global_position = Vector3(907.0, 0.5, -347.5)
	for i in range(10):
		await process_frame
	if state_ctrl and state_ctrl.has_method("try_mount"):
		var mounted: bool = state_ctrl.try_mount()
		for i in range(10):
			await process_frame
		var dismounted: bool = state_ctrl.try_dismount()
		for i in range(10):
			await process_frame
		_log("Bike Mount/Dismount test: mount=%s, dismount=%s" % [str(mounted), str(dismounted)])

	# --- 4. CAPTURE REMAINING 4 SCREENSHOTS ---
	# Screenshot 2: Marina Promenade
	hero.global_position = Vector3(907.0, 0.5, -350.0)
	if hero.camera_pivot:
		hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 2.0, 0.0)
		hero._cam_yaw = deg_to_rad(10.0)
		hero._cam_pitch = deg_to_rad(-6.0)
	await _save_screenshot(SHOT_DIR + "task17_2_02_marina_promenade.png")

	# Screenshot 3: Docks, Yachts & Ferry Terminal at gz=8 (z=-150)
	hero.global_position = Vector3(907.0, 12.0, -150.0)
	streamer.update_streaming(hero.global_position, 25)
	for i in range(25):
		await process_frame
	if hero.camera_pivot:
		hero.camera_pivot.global_position = hero.global_position
		hero._cam_yaw = deg_to_rad(-75.0)
		hero._cam_pitch = deg_to_rad(-18.0)
	await _save_screenshot(SHOT_DIR + "task17_2_03_marina_docks_yachts.png")

	# Screenshot 1: Full Marina Overview (elevated from gz=6 looking along coast + skyline)
	hero.global_position = Vector3(990.0, 55.0, -450.0)
	streamer.update_streaming(Vector3(920.0, 0.5, -350.0), 25)
	for i in range(25):
		await process_frame
	if hero.camera_pivot:
		hero.camera_pivot.global_position = hero.global_position
		hero._cam_yaw = deg_to_rad(135.0)
		hero._cam_pitch = deg_to_rad(-22.0)
	await _save_screenshot(SHOT_DIR + "task17_2_01_marina_overview.png")

	# Screenshot 4: Beach & Shoreline Transition at North Beach (1, 0 -> x=-850, z=-912)
	hero.global_position = Vector3(-850.0, 1.0, -912.0)
	streamer.update_streaming(hero.global_position, 25)
	for i in range(30):
		await process_frame
	if hero.camera_pivot:
		hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 2.2, 0.0)
		hero._cam_yaw = deg_to_rad(-15.0)
		hero._cam_pitch = deg_to_rad(-12.0)
	await _save_screenshot(SHOT_DIR + "task17_2_04_beach_shoreline.png")

	# --- 5. SHORT SOAK TEST (180 frames streaming along the marina) ---
	_log("\n--- SHORT SOAK TEST (180 frames along Marina Quay) ---")
	for i in range(180):
		var z_pos := -600.0 + float(i) * 4.5
		hero.global_position = Vector3(907.0, 0.5, z_pos)
		streamer.update_streaming(hero.global_position)
		await process_frame

	_log("Soak Test Complete: no_duplicates=%s, active_cells=%d, total_loaded=%d, total_unloaded=%d" % [
		str(streamer.verify_no_duplicates()),
		streamer.active_cells.size(),
		streamer.total_loaded_events,
		streamer.total_unloaded_events
	])

	_log("\nTASK 17.2 VERIFICATION COMPLETE.")
	quit(0)
