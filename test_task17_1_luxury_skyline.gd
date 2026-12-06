extends SceneTree

## Task 17.1 — Luxury Skyline Verification, Screenshots & Performance Benchmark

const METRICS_PATH := "D:/سباق دراجات/CityV2_Review/task17_1_metrics.txt"
const LOG_PATH := "D:/سباق دراجات/CityV2_Review/task17_1_test.log"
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
	_log("   TASK 17.1 LUXURY SKYLINE VERIFICATION          ")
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
	if not streamer or not hero:
		_log("ERROR: Missing streamer or hero")
		quit(1)
		return

	# Move hero to Financial / Luxury Skyline center (gx=14..15, gz=5..6 -> world X~450, Z~-450)
	var skyline_pos := Vector3(450.0, 0.5, -450.0)
	hero.global_position = skyline_pos
	streamer.update_streaming(hero.global_position, 25)
	for i in range(30):
		await process_frame

	# Verify Luxury Skyline runtime nodes in active cells
	var fin_cells := 0
	var crown_batches := 0
	var total_meshes := 0

	for cell_key in streamer.active_cells.keys():
		var cell_node: Node3D = streamer.active_cells[cell_key]
		if cell_node.name.begins_with("CityV2_1_"):
			fin_cells += 1
		if cell_node.get_node_or_null("Batch_LuxuryCrown"):
			crown_batches += 1
		for ch in cell_node.get_children():
			if ch is MeshInstance3D:
				total_meshes += 1

	_log("Active Cells: %d" % streamer.active_cells.size())
	_log("Financial Cells Loaded: %d" % fin_cells)
	_log("Batch_LuxuryCrown count: %d" % crown_batches)
	_log("Total MeshInstance3D in active cells: %d" % total_meshes)

	if fin_cells == 0 or crown_batches == 0:
		_log("ERROR: Luxury Skyline batches not found in Financial cells!")

	# --- PERFORMANCE BENCHMARK FIRST (clean active cell count ~25-27 in Luxury Skyline) ---
	_log("\n--- PERFORMANCE BENCHMARK (300 frames in Luxury Skyline) ---")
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
			hero._cam_yaw += 0.012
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
	var avg_dc := dc_sum / n
	var avg_prim := prim_sum / n
	var avg_obj := obj_sum / n
	var avg_ram := ram_sum / n
	var avg_vram := vram_sum / n

	_log("\n==================================================")
	_log("     TASK 17.1 LUXURY SKYLINE PERFORMANCE         ")
	_log("==================================================")
	_log("Avg FPS:             %.1f" % avg_fps)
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
		metrics_file.store_line("min_fps=%.1f" % min_fps)
		metrics_file.store_line("max_fps=%.1f" % max_fps)
		metrics_file.store_line("avg_draw_calls=%.0f" % avg_dc)
		metrics_file.store_line("avg_primitives=%.0f" % avg_prim)
		metrics_file.store_line("avg_visible_objects=%.0f" % avg_obj)
		metrics_file.store_line("avg_ram_mb=%.1f" % avg_ram)
		metrics_file.store_line("avg_vram_mb=%.1f" % avg_vram)
		metrics_file.store_line("active_cells=%d" % streamer.active_cells.size())
		metrics_file.close()

	# Screenshot 1: Street-level view looking up at luxury towers
	if hero.camera_pivot:
		hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 1.8, 0.0)
		hero._cam_yaw = deg_to_rad(-35.0)
		hero._cam_pitch = deg_to_rad(18.0)
	await _save_screenshot(SHOT_DIR + "task17_1_01_skyline_street.png")

	# Screenshot 2: Avenue view at (550, 0.5, -250)
	hero.global_position = Vector3(550.0, 0.5, -250.0)
	streamer.update_streaming(hero.global_position, 25)
	for i in range(30):
		await process_frame
	if hero.camera_pivot:
		hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 2.0, 0.0)
		hero._cam_yaw = deg_to_rad(40.0)
		hero._cam_pitch = deg_to_rad(15.0)
	await _save_screenshot(SHOT_DIR + "task17_1_02_skyline_avenue.png")

	# Screenshot 3: Elevated overview of Luxury Skyline silhouettes
	hero.global_position = Vector3(350.0, 45.0, -350.0)
	streamer.update_streaming(Vector3(450.0, 0.5, -350.0), 25)
	for i in range(25):
		await process_frame
	if hero.camera_pivot:
		hero.camera_pivot.global_position = Vector3(350.0, 45.0, -350.0)
		hero._cam_yaw = deg_to_rad(-50.0)
		hero._cam_pitch = deg_to_rad(-4.0)
	await _save_screenshot(SHOT_DIR + "task17_1_03_skyline_overview.png")

	_log("\nTASK 17.1 VERIFICATION COMPLETE.")
	quit(0)
