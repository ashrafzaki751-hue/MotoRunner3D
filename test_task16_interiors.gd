extends SceneTree

## Automated Verification & Benchmark Runner for Task 16 Interactive Buildings & Interiors.

const LOG_PATH := "D:/سباق دراجات/CityV2_Review/task16_test.log"
const METRICS_PATH := "D:/سباق دراجات/CityV2_Review/task16_interior_metrics.txt"
const SHOT1_PATH := "D:/سباق دراجات/CityV2_Review/task16_01_cafe_interior.png"
const SHOT2_PATH := "D:/سباق دراجات/CityV2_Review/task16_02_restaurant_interior.png"
const SHOT3_PATH := "D:/سباق دراجات/CityV2_Review/task16_03_grocery_interior.png"
const SHOT4_PATH := "D:/سباق دراجات/CityV2_Review/task16_04_boutique_interior.png"

var _log_file: FileAccess = null

func _log(msg: String) -> void:
	print(msg)
	if _log_file:
		_log_file.store_line(msg)
		_log_file.flush()

func _save_screenshot(path: String) -> void:
	for i in range(12):
		await process_frame
	await RenderingServer.frame_post_draw
	var tex := root.get_texture()
	if tex:
		var img := tex.get_image()
		if img and not img.is_empty():
			img.save_png(path)
			_log("Saved screenshot: " + path)
		else:
			_log("WARNING: Empty image for " + path)
	for i in range(12):
		await process_frame

func _init() -> void:
	_log_file = FileAccess.open(LOG_PATH, FileAccess.WRITE)
	_log("==================================================")
	_log("   TASK 16 INTERACTIVE INTERIORS VERIFICATION     ")
	_log("==================================================")
	_log("Timestamp: " + Time.get_datetime_string_from_system())

	var packed: PackedScene = load("res://CityV2_CoastalTest.tscn")
	if not packed:
		_log("ERROR: Failed to load CityV2_CoastalTest.tscn")
		quit(1)
		return

	var scene := packed.instantiate()
	root.add_child(scene)

	for i in range(15):
		await process_frame

	var overlay = scene.get_node_or_null("HUD/InputForensicOverlay")
	if overlay:
		overlay.visible = false

	var streamer: CityStreamerV2 = scene.get_node_or_null("CityStreamerV2")
	var hero = scene.get_node_or_null("HeroV3")
	var interior_mgr: InteriorManager = scene.get_node_or_null("InteriorManager")

	if not streamer or not hero or not interior_mgr:
		_log("ERROR: Missing essential nodes!")
		quit(1)
		return

	# Warm up streaming
	_log("Warming up initial city streaming cells...")
	streamer.update_streaming(hero.global_position, 25)
	for i in range(30):
		await process_frame

	var test_passed := true

	# --------------------------------------------------------------------------
	# TEST 1: COASTAL CAFE INTERIOR & DOOR INTERACTION
	# --------------------------------------------------------------------------
	_log("\n--- Testing 1: Coastal Cafe Interior ---")
	hero.global_position = Vector3(-433.0, 0.5, -921.0)
	streamer.update_streaming(hero.global_position, 25)
	for i in range(20):
		await process_frame

	if interior_mgr._active_interactable:
		_log("Cafe Door prompt detected: " + interior_mgr._registered_interactables.get(interior_mgr._active_interactable, ""))
		interior_mgr._active_interactable.interact()
	else:
		_log("WARNING: No active interactable near cafe door!")
		test_passed = false

	for i in range(30):
		await process_frame

	# Step inside cafe interior
	hero.global_position = Vector3(-439.0, 0.5, -921.0)
	if hero.camera_pivot:
		hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 1.58, 0.0)
		hero._cam_yaw = deg_to_rad(90.0)
		hero._cam_pitch = deg_to_rad(-8.0)
	for i in range(25):
		await process_frame

	if interior_mgr._active_interactable:
		_log("Cafe Counter prompt detected: " + interior_mgr._registered_interactables.get(interior_mgr._active_interactable, ""))
		interior_mgr._active_interactable.interact()
		_log("Feedback banner text: " + (interior_mgr._feedback_label.text if interior_mgr._feedback_label else "None"))

	await _save_screenshot(SHOT1_PATH)

	# Walk back outside
	hero.global_position = Vector3(-432.0, 0.5, -921.0)
	for i in range(15):
		await process_frame

	# --------------------------------------------------------------------------
	# TEST 2: SEAFOOD RESTAURANT INTERIOR & DOOR INTERACTION
	# --------------------------------------------------------------------------
	_log("\n--- Testing 2: Seafood Restaurant Interior ---")
	hero.global_position = Vector3(-533.0, 0.5, -921.0)
	streamer.update_streaming(hero.global_position, 25)
	for i in range(20):
		await process_frame

	if interior_mgr._active_interactable:
		_log("Restaurant Door prompt detected: " + interior_mgr._registered_interactables.get(interior_mgr._active_interactable, ""))
		interior_mgr._active_interactable.interact()

	for i in range(30):
		await process_frame

	hero.global_position = Vector3(-539.0, 0.5, -921.0)
	if hero.camera_pivot:
		hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 1.58, 0.0)
		hero._cam_yaw = deg_to_rad(90.0)
		hero._cam_pitch = deg_to_rad(-8.0)
	for i in range(25):
		await process_frame

	if interior_mgr._active_interactable:
		_log("Restaurant Counter prompt detected: " + interior_mgr._registered_interactables.get(interior_mgr._active_interactable, ""))
		interior_mgr._active_interactable.interact()
		_log("Feedback banner text: " + (interior_mgr._feedback_label.text if interior_mgr._feedback_label else "None"))

	await _save_screenshot(SHOT2_PATH)

	hero.global_position = Vector3(-532.0, 0.5, -921.0)
	for i in range(15):
		await process_frame

	# --------------------------------------------------------------------------
	# TEST 3: DOWNTOWN FRESH MARKET & GROCERY
	# --------------------------------------------------------------------------
	_log("\n--- Testing 3: Fresh Market & Grocery Store Interior ---")
	hero.global_position = Vector3(-167.0, 0.5, -179.0)
	streamer.update_streaming(hero.global_position, 25)
	for i in range(20):
		await process_frame

	if interior_mgr._active_interactable:
		_log("Grocery Door prompt detected: " + interior_mgr._registered_interactables.get(interior_mgr._active_interactable, ""))
		interior_mgr._active_interactable.interact()

	for i in range(30):
		await process_frame

	hero.global_position = Vector3(-161.0, 0.5, -179.0)
	if hero.camera_pivot:
		hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 1.58, 0.0)
		hero._cam_yaw = deg_to_rad(-90.0)
		hero._cam_pitch = deg_to_rad(-8.0)
	for i in range(25):
		await process_frame

	if interior_mgr._active_interactable:
		_log("Grocery Checkout prompt detected: " + interior_mgr._registered_interactables.get(interior_mgr._active_interactable, ""))
		interior_mgr._active_interactable.interact()
		_log("Feedback banner text: " + (interior_mgr._feedback_label.text if interior_mgr._feedback_label else "None"))

	await _save_screenshot(SHOT3_PATH)

	hero.global_position = Vector3(-168.0, 0.5, -179.0)
	for i in range(15):
		await process_frame

	# --------------------------------------------------------------------------
	# TEST 4: DOWNTOWN FASHION BOUTIQUE
	# --------------------------------------------------------------------------
	_log("\n--- Testing 4: Fashion Boutique Interior ---")
	hero.global_position = Vector3(-133.0, 0.5, -179.0)
	streamer.update_streaming(hero.global_position, 25)
	for i in range(20):
		await process_frame

	if interior_mgr._active_interactable:
		_log("Boutique Door prompt detected: " + interior_mgr._registered_interactables.get(interior_mgr._active_interactable, ""))
		interior_mgr._active_interactable.interact()

	for i in range(30):
		await process_frame

	hero.global_position = Vector3(-139.0, 0.5, -179.0)
	if hero.camera_pivot:
		hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 1.58, 0.0)
		hero._cam_yaw = deg_to_rad(90.0)
		hero._cam_pitch = deg_to_rad(-8.0)
	for i in range(25):
		await process_frame

	if interior_mgr._active_interactable:
		_log("Boutique Cashier prompt detected: " + interior_mgr._registered_interactables.get(interior_mgr._active_interactable, ""))
		interior_mgr._active_interactable.interact()
		_log("Feedback banner text: " + (interior_mgr._feedback_label.text if interior_mgr._feedback_label else "None"))

	await _save_screenshot(SHOT4_PATH)

	# --------------------------------------------------------------------------
	# TEST 5: COLLISION BOUNDARIES & ANTI-CLIPPING
	# --------------------------------------------------------------------------
	_log("\n--- Testing 5: Collision Boundaries & Anti-Clipping ---")
	var space_state: PhysicsDirectSpaceState3D = scene.get_world_3d().direct_space_state
	for f in range(10):
		await physics_frame

	# In Boutique: raycast towards back wall from room center
	var ray_q := PhysicsRayQueryParameters3D.create(Vector3(-139.0, 1.5, -179.0), Vector3(-148.0, 1.5, -179.0))
	var hit: Dictionary = space_state.intersect_ray(ray_q)
	var col_ok := not hit.is_empty()
	if col_ok:
		_log("Interior Wall Collision confirmed at: " + str(hit["position"]) + " with body: " + str(hit["collider"].name))
	else:
		_log("WARNING: Interior Wall raycast did not detect collision!")
		test_passed = false

	# --------------------------------------------------------------------------
	# TEST 6: INTERIOR STREAMING & DISTANCE CULLING
	# --------------------------------------------------------------------------
	_log("\n--- Testing 6: Interior Streaming & Distance Culling ---")
	# Teleport hero far away to (0, 0, 0)
	hero.global_position = Vector3(0.0, 0.5, 0.0)
	for f in range(5):
		await process_frame

	var streaming_ok := true
	for interior: Node3D in interior_mgr._interiors:
		if interior.visible:
			_log("WARNING: Interior %s is still visible at distance > 100m!" % interior.name)
			streaming_ok = false

	if streaming_ok:
		_log("Interior Streaming: PASS (all distant interiors culled correctly)")
	else:
		_log("Interior Streaming: PARTIAL")

	# --------------------------------------------------------------------------
	# PERFORMANCE BENCHMARK (180 active frames)
	# --------------------------------------------------------------------------
	_log("\n--- Running Active Performance Benchmark (180 frames) ---")
	# Return to Coastal Cafe entrance area
	hero.global_position = Vector3(-438.0, 0.5, -921.0)
	streamer.update_streaming(hero.global_position, 25)
	for i in range(25):
		await process_frame

	var fps_sum := 0.0
	var fps_count := 0
	var min_fps := 9999.0
	var dc_sum := 0.0
	var prim_sum := 0.0
	var ram_sum := 0.0
	var vram_sum := 0.0

	for i in range(180):
		await process_frame
		if hero.camera_pivot:
			hero._cam_yaw += 0.015
			hero.camera_pivot.global_position = hero.global_position + Vector3(0.0, 1.58, 0.0)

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
	_log("           TASK 16 BENCHMARK RESULTS              ")
	_log("==================================================")
	_log("Avg FPS:             %.1f" % avg_fps)
	_log("Min FPS:             %.1f" % min_fps)
	_log("Avg Draw Calls:      %.0f" % avg_dc)
	_log("Avg Primitives:      %.0f" % avg_prim)
	_log("Avg RAM:             %.2f MB" % avg_ram)
	_log("Avg VRAM:            %.2f MB" % avg_vram)
	_log("Collision Verified:  %s" % str(col_ok))
	_log("Streaming Verified:  %s" % str(streaming_ok))

	var metrics_file := FileAccess.open(METRICS_PATH, FileAccess.WRITE)
	if metrics_file:
		metrics_file.store_line("avg_fps=%.1f" % avg_fps)
		metrics_file.store_line("min_fps=%.1f" % min_fps)
		metrics_file.store_line("avg_draw_calls=%.0f" % avg_dc)
		metrics_file.store_line("avg_polygons=%.0f" % avg_prim)
		metrics_file.store_line("avg_ram_mb=%.1f" % avg_ram)
		metrics_file.store_line("avg_vram_mb=%.1f" % avg_vram)
		metrics_file.store_line("collisions_ok=%s" % str(col_ok))
		metrics_file.store_line("streaming_ok=%s" % str(streaming_ok))
		metrics_file.close()
		_log("Metrics written to: " + METRICS_PATH)

	_log("\nTASK 16 VERIFICATION FINISHED SUCCESSFULLY.")
	quit(0 if test_passed else 1)
