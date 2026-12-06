extends SceneTree

## Task 17.0 — Comprehensive Performance Audit & Diagnostic Screenshots.
## READ-ONLY: does not modify any project files.

const METRICS_PATH := "D:/سباق دراجات/CityV2_Review/task17_0_baseline_metrics.txt"
const LOG_PATH := "D:/سباق دراجات/CityV2_Review/task17_0_audit.log"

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
	for i in range(8):
		await process_frame

func _init() -> void:
	_log_file = FileAccess.open(LOG_PATH, FileAccess.WRITE)
	_log("==================================================")
	_log("   TASK 17.0 CITY TRANSFORMATION AUDIT             ")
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

	# --- SYSTEM INVENTORY ---
	_log("\n--- SCENE HIERARCHY ROOT NODES ---")
	for ch in scene.get_children():
		_log("  " + ch.name + " (" + ch.get_class() + ")")

	_log("\n--- GRID DATA ---")
	var grid: CityGridData = streamer.grid_data
	if grid:
		var integrity := grid.validate_cell_integrity()
		_log("Grid Size: %dx%d = %d cells" % [CityGridData.GRID_SIZE, CityGridData.GRID_SIZE, CityGridData.GRID_SIZE * CityGridData.GRID_SIZE])
		_log("Cell Size: %.0fm" % CityGridData.CELL_SIZE)
		_log("World Extent: %.0fm (%.0fm to %.0fm)" % [CityGridData.WORLD_EXTENT, -CityGridData.WORLD_EXTENT / 2.0, CityGridData.WORLD_EXTENT / 2.0])
		_log("Districts: %s" % str(integrity.get("districts", {})))
		_log("Features: %s" % str(integrity.get("features", {})))
		var conn := grid.verify_road_connectivity()
		_log("Road Connectivity: %s (total: %d, reachable: %d)" % [str(conn.get("connected", false)), conn.get("total_road_cells", 0), conn.get("reachable", 0)])

		# Count coastal water cells
		var water_cells: Array[Vector2i] = []
		for gx in range(CityGridData.GRID_SIZE):
			for gz in range(CityGridData.GRID_SIZE):
				var c := grid.get_cell(gx, gz)
				if c and c.is_coastal_water:
					water_cells.append(Vector2i(gx, gz))
		_log("Coastal Water Cells (%d): %s" % [water_cells.size(), str(water_cells)])

		# District map
		_log("\n--- DISTRICT GRID MAP ---")
		var d_names := {0: "DT", 1: "FI", 2: "IN", 3: "HW", 4: "SC"}
		var header := "    "
		for gx in range(CityGridData.GRID_SIZE):
			header += "%3d" % gx
		_log(header)
		for gz in range(CityGridData.GRID_SIZE):
			var row := "%3d " % gz
			for gx in range(CityGridData.GRID_SIZE):
				var c := grid.get_cell(gx, gz)
				if c:
					if c.is_coastal_water:
						row += " ~~"
					elif c.road_mask != 0:
						row += " " + d_names.get(c.district, "??") if c.feature != CityGridData.RoadFeature.ROUNDABOUT else " RB"
					else:
						row += " " + d_names.get(c.district, "??")
				else:
					row += " .."
			_log(row)

	# --- STREAMER STATE ---
	_log("\n--- STREAMER CONFIG ---")
	_log("Load radius: %d" % streamer.load_radius)
	_log("Unload radius: %d" % streamer.unload_radius)
	_log("Max builds/frame: %d" % streamer.max_builds_per_frame)

	# --- SCREENSHOTS FROM 6 VIEWPOINTS ---
	_log("\n--- CAPTURING DIAGNOSTIC SCREENSHOTS ---")

	# 1. Downtown district overview
	hero.global_position = Vector3(-350.0, 0.5, -350.0)
	streamer.update_streaming(hero.global_position, 25)
	for i in range(30):
		await process_frame
	if hero.camera_pivot:
		hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 1.6, 0.0)
		hero._cam_yaw = deg_to_rad(45.0)
		hero._cam_pitch = deg_to_rad(-5.0)
	await _save_screenshot(SHOT_DIR + "task17_0_01_downtown_overview.png")

	# 2. Financial district towers
	hero.global_position = Vector3(350.0, 0.5, -150.0)
	streamer.update_streaming(hero.global_position, 25)
	for i in range(30):
		await process_frame
	if hero.camera_pivot:
		hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 1.6, 0.0)
		hero._cam_yaw = deg_to_rad(-30.0)
		hero._cam_pitch = deg_to_rad(10.0)
	await _save_screenshot(SHOT_DIR + "task17_0_02_financial_towers.png")

	# 3. North coastline and ocean
	hero.global_position = Vector3(-400.0, 0.5, -920.0)
	streamer.update_streaming(hero.global_position, 25)
	for i in range(30):
		await process_frame
	if hero.camera_pivot:
		hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 1.6, 0.0)
		hero._cam_yaw = deg_to_rad(0.0)
		hero._cam_pitch = deg_to_rad(-3.0)
	await _save_screenshot(SHOT_DIR + "task17_0_03_north_coastline.png")

	# 4. Industrial zone
	hero.global_position = Vector3(-550.0, 0.5, 350.0)
	streamer.update_streaming(hero.global_position, 25)
	for i in range(30):
		await process_frame
	if hero.camera_pivot:
		hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 1.6, 0.0)
		hero._cam_yaw = deg_to_rad(90.0)
		hero._cam_pitch = deg_to_rad(-5.0)
	await _save_screenshot(SHOT_DIR + "task17_0_04_industrial_zone.png")

	# 5. Highway ring road
	hero.global_position = Vector3(-752.0, 0.5, -752.0)
	streamer.update_streaming(hero.global_position, 25)
	for i in range(30):
		await process_frame
	if hero.camera_pivot:
		hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 1.6, 0.0)
		hero._cam_yaw = deg_to_rad(90.0)
		hero._cam_pitch = deg_to_rad(0.0)
	await _save_screenshot(SHOT_DIR + "task17_0_05_highway_ring.png")

	# 6. East coastline beach
	hero.global_position = Vector3(910.0, 0.5, -400.0)
	streamer.update_streaming(hero.global_position, 25)
	for i in range(30):
		await process_frame
	if hero.camera_pivot:
		hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 1.6, 0.0)
		hero._cam_yaw = deg_to_rad(-90.0)
		hero._cam_pitch = deg_to_rad(-5.0)
	await _save_screenshot(SHOT_DIR + "task17_0_06_east_coastline.png")

	# --- PERFORMANCE BENCHMARK ---
	_log("\n--- PERFORMANCE BENCHMARK (300 frames from downtown) ---")
	hero.global_position = Vector3(-350.0, 0.5, -350.0)
	streamer.update_streaming(hero.global_position, 25)
	for i in range(25):
		await process_frame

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
	_log("     TASK 17.0 BASELINE PERFORMANCE RESULTS       ")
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

	_log("\nTASK 17.0 AUDIT COMPLETE.")
	quit(0)
