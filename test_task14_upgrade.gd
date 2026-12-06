extends SceneTree

const METRICS_PATH := "D:/سباق دراجات/CityV2_Review/task14_upgrade_metrics.txt"
const LOG_PATH := "D:/سباق دراجات/CityV2_Review/task14_test.log"
const SHOT1_PATH := "D:/سباق دراجات/CityV2_Review/task14_coastal_streets_curbs.png"
const SHOT2_PATH := "D:/سباق دراجات/CityV2_Review/task14_intersections_signs.png"
const SHOT3_PATH := "D:/سباق دراجات/CityV2_Review/task14_promenade_lighting.png"

var _log_file: FileAccess = null

func _log(msg: String) -> void:
	print(msg)
	if _log_file:
		_log_file.store_line(msg)
		_log_file.flush()

func _save_screenshot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if img:
		img.save_png(path)
		_log("Saved screenshot: " + path)

func _init() -> void:
	_log_file = FileAccess.open(LOG_PATH, FileAccess.WRITE)
	_log("=== STARTING TASK 14 UPGRADE VERIFICATION ===")
	_log("Time: " + Time.get_datetime_string_from_system())

	var packed: PackedScene = load("res://CityV2_CoastalTest.tscn")
	if not packed:
		_log("ERROR: Failed to load CityV2_CoastalTest.tscn")
		quit(1)
		return

	var scene := packed.instantiate()
	root.add_child(scene)

	# Hide diagnostic overlay for clean game screenshots
	var overlay = scene.get_node_or_null("HUD/InputForensicOverlay")
	if overlay:
		overlay.visible = false

	var streamer: CityStreamerV2 = scene.get_node_or_null("CityStreamerV2")
	var hero = scene.get_node_or_null("HeroV3")

	if not streamer or not hero:
		_log("ERROR: Missing streamer or hero node!")
		quit(1)
		return

	# Warm up initial world cells
	_log("Streaming initial cells around hero...")
	streamer.update_streaming(hero.global_position, 25)
	for i in range(40):
		await process_frame

	# VIEW 1: Coastal Streets, Asphalt, Markings & Curbs
	_log("\n--- Capturing View 1: Coastal Streets & Curbs ---")
	hero.global_position = Vector3(-58.0, 0.5, -948.0)
	streamer.update_streaming(hero.global_position, 25)
	if hero.camera_pivot:
		hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 1.58, 0.0)
		hero._cam_yaw = deg_to_rad(205.0)
		hero._cam_pitch = deg_to_rad(-18.0)
	for i in range(25):
		await process_frame
	await _save_screenshot(SHOT1_PATH)

	# VIEW 2: Intersections, Signs & Crosswalks
	_log("\n--- Capturing View 2: Intersections & Signs ---")
	hero.global_position = Vector3(-46.0, 0.5, -938.0)
	streamer.update_streaming(hero.global_position, 25)
	if hero.camera_pivot:
		hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 1.58, 0.0)
		hero._cam_yaw = deg_to_rad(335.0)
		hero._cam_pitch = deg_to_rad(-14.0)
	for i in range(25):
		await process_frame
	await _save_screenshot(SHOT2_PATH)

	# VIEW 3: Coastal Promenade, Lanterns & Boardwalk
	_log("\n--- Capturing View 3: Coastal Promenade & Lighting ---")
	hero.global_position = Vector3(-465.0, 0.5, -964.0)
	streamer.update_streaming(hero.global_position, 25)
	if hero.camera_pivot:
		hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 1.58, 0.0)
		hero._cam_yaw = deg_to_rad(95.0)
		hero._cam_pitch = deg_to_rad(-10.0)
	for i in range(25):
		await process_frame
	await _save_screenshot(SHOT3_PATH)

	# PERFORMANCE BENCHMARK (150 active gameplay frames)
	_log("\n--- Running Performance Benchmark (150 frames) ---")
	# Warm up 20 frames so streaming overhead settles
	for i in range(20):
		await process_frame

	var fps_sum := 0.0
	var fps_count := 0
	var min_fps := 9999.0
	var dc_sum := 0.0
	var prim_sum := 0.0
	var ram_sum := 0.0
	var vram_sum := 0.0

	for i in range(150):
		await process_frame
		# Small camera pan to simulate active gameplay
		if hero.camera_pivot:
			hero._cam_yaw += 0.01

		var fps := Engine.get_frames_per_second()
		if fps > 0.0:
			fps_sum += fps
			fps_count += 1
			min_fps = minf(min_fps, fps)

		var dc := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		var prim := Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		var ram := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
		var vram := float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / (1024.0 * 1024.0)

		dc_sum += dc
		prim_sum += prim
		ram_sum += ram
		vram_sum += vram

	var n := float(maxi(fps_count, 1))
	var avg_fps := fps_sum / n
	var avg_dc := dc_sum / n
	var avg_prim := prim_sum / n
	var avg_ram := ram_sum / n
	var avg_vram := vram_sum / n

	_log("\n==================================================")
	_log("           TASK 14 BENCHMARK RESULTS              ")
	_log("==================================================")
	_log("Avg FPS:        %.1f" % avg_fps)
	_log("Min FPS:        %.1f" % min_fps)
	_log("Avg Draw Calls: %.0f" % avg_dc)
	_log("Avg Primitives: %.0f" % avg_prim)
	_log("Avg RAM:        %.2f MB" % avg_ram)
	_log("Avg VRAM:       %.2f MB" % avg_vram)

	var metrics_file := FileAccess.open(METRICS_PATH, FileAccess.WRITE)
	if metrics_file:
		metrics_file.store_line("avg_fps=%.1f" % avg_fps)
		metrics_file.store_line("min_fps=%.1f" % min_fps)
		metrics_file.store_line("avg_draw_calls=%.0f" % avg_dc)
		metrics_file.store_line("avg_polygons=%.0f" % avg_prim)
		metrics_file.store_line("avg_ram_mb=%.1f" % avg_ram)
		metrics_file.store_line("avg_vram_mb=%.1f" % avg_vram)
		metrics_file.close()
		_log("Metrics written to: " + METRICS_PATH)

	_log("\nTASK 14 UPGRADE VERIFICATION FINISHED SUCCESSFULLY.")
	quit(0)
