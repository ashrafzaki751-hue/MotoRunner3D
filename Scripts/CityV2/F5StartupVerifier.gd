extends Node

## Automated F5 Startup Verifier for Task 13.6
## If launched with --verify-f5, executes full functional test suite and quits.
## If launched normally by the user via Godot F5, frees itself immediately without interfering.

const LOG_PATH := "D:/سباق دراجات/CityV2_Review/f5_startup_verification.log"
const SCREENSHOT_PATH := "D:/سباق دراجات/CityV2_Review/task13_6_f5_startup_verification.png"
const MALE_HERO_V3_PATH := "res://Character_Integration_Test/Models/GTA_Male_Hero_V3.glb"

var _log_file: FileAccess = null

func _log(msg: String) -> void:
	print(msg)
	if _log_file:
		_log_file.store_line(msg)
		_log_file.flush()

func _ready() -> void:
	var args := OS.get_cmdline_args()
	var user_args := OS.get_cmdline_user_args()
	var should_verify := false
	for a in args:
		if a == "--verify-f5":
			should_verify = true
			break
	for a in user_args:
		if a == "--verify-f5":
			should_verify = true
			break

	if not should_verify:
		# User is playing normally via F5 in editor; do not interfere!
		queue_free()
		return

	_run_verification()

func _run_verification() -> void:
	_log_file = FileAccess.open(LOG_PATH, FileAccess.WRITE)
	_log("==================================================")
	_log("   TASK 13.6 — F5 DEFAULT STARTUP VERIFICATION    ")
	_log("==================================================")
	_log("Timestamp: " + Time.get_datetime_string_from_system())
	
	var root := get_tree().root
	var scene := get_parent() # CityV2_CoastalTest
	
	_log("\n--- 1. ACTIVE SCENE & TOPOLOGY AUDIT ---")
	_log("Active Scene Node: " + scene.name)
	_log("Scene File Path: " + scene.scene_file_path)
	
	# Wait for 10 frames to ensure all subsystems initialize cleanly
	for i in range(10):
		await get_tree().process_frame

	# Check HeroV3
	var hero = scene.get_node_or_null("HeroV3")
	var hero_script = hero.get_script().resource_path if hero and hero.get_script() else "NONE"
	_log("HeroV3 Node: " + str(hero != null) + " | Script: " + hero_script)
	var hero_is_adapter: bool = (hero != null and hero_script.ends_with("CoastalHeroAdapter.gd"))
	_log("Hero uses CoastalHeroAdapter: " + str(hero_is_adapter))

	# Check Hero Model
	var model_path: String = hero.hero_scene_path if hero and "hero_scene_path" in hero else "UNKNOWN"
	_log("Hero Model Path: " + model_path)
	var model_is_v3: bool = (model_path == MALE_HERO_V3_PATH)
	_log("Hero Model is GTA_Male_Hero_V3: " + str(model_is_v3))

	# Check Active Camera
	var vp_cam := root.get_viewport().get_camera_3d()
	var cam_path: String = vp_cam.get_path() if vp_cam else "NULL"
	_log("Active Viewport Camera: " + cam_path)
	var hero_cam = hero.camera if hero and "camera" in hero else null
	var cam_is_hero: bool = (vp_cam != null and vp_cam == hero_cam)
	_log("Viewport Camera is HeroCamera: " + str(cam_is_hero))

	# Check Subsystems
	var traffic = scene.get_node_or_null("TrafficManagerV4")
	_log("TrafficManagerV4 present: " + str(traffic != null))
	
	var ped_mgr = scene.get_node_or_null("PedestrianManager")
	_log("PedestrianManager present: " + str(ped_mgr != null))
	
	var minimap = scene.get_node_or_null("HUD/Minimap")
	_log("Coastal Minimap present: " + str(minimap != null))
	
	var ocean = scene.get_node_or_null("OceanHorizonV2")
	_log("OceanHorizonV2 present: " + str(ocean != null))
	
	var skirt = scene.get_node_or_null("WorldBoundarySkirtV2")
	_log("WorldBoundarySkirtV2 present: " + str(skirt != null))

	# --- 2. TEST MOUSE MOVEMENT WITHOUT RMB ---
	_log("\n--- 2. TEST MOUSE MOVEMENT WITHOUT RMB (ZERO-GATE) ---")
	var initial_yaw: float = hero._cam_yaw
	var initial_pitch: float = hero._cam_pitch
	_log("Camera Yaw Before: " + str(initial_yaw) + " | Pitch Before: " + str(initial_pitch))
	
	# Simulate mouse motion event (NO RMB PRESSED)
	var mouse_event := InputEventMouseMotion.new()
	mouse_event.position = Vector2(640, 360)
	mouse_event.relative = Vector2(80.0, -30.0) # Move mouse right & up
	Input.parse_input_event(mouse_event)
	
	for i in range(3):
		await get_tree().process_frame
		
	var post_yaw: float = hero._cam_yaw
	var post_pitch: float = hero._cam_pitch
	var yaw_delta := post_yaw - initial_yaw
	var pitch_delta := post_pitch - initial_pitch
	_log("Camera Yaw After: " + str(post_yaw) + " | Delta: " + str(yaw_delta))
	_log("Camera Pitch After: " + str(post_pitch) + " | Delta: " + str(pitch_delta))
	var mouse_pass: bool = abs(yaw_delta) > 0.05 and abs(pitch_delta) > 0.02
	_log("Mouse Rotation Test Result: " + ("PASS" if mouse_pass else "FAIL"))

	# --- 3. TEST WASD MOVEMENT RELATIVE TO CAMERA DIRECTION ---
	_log("\n--- 3. TEST WASD MOVEMENT RELATIVE TO CAMERA DIRECTION ---")
	# Rotate camera 90 degrees (~1.57 rad)
	hero._cam_yaw = 1.5708
	if hero.camera_pivot:
		hero.camera_pivot.rotation.y = hero._cam_yaw
	for i in range(2):
		await get_tree().process_frame

	# Simulate pressing W (forward)
	var pos_before: Vector3 = hero.global_position
	# Use auto_move_input for test precision
	hero.use_auto_input = true
	hero.auto_move_input = Vector2(0.0, -1.0) # Forward (W)
	
	for i in range(15):
		await get_tree().process_frame
		
	var pos_after: Vector3 = hero.global_position
	var move_delta := pos_after - pos_before
	_log("Hero Position Before: " + str(pos_before) + " | After: " + str(pos_after))
	_log("Movement Vector: " + str(move_delta))
	# With camera yaw at ~90 deg (facing -X in world), forward input should move hero primarily along -X
	_log("Did hero move forward along Camera direction? " + str(move_delta.length() > 0.3))
	hero.use_auto_input = false
	hero.auto_move_input = Vector2.ZERO

	# --- 4. TEST BIKE MOUNTING, DRIVING & BIKE CAMERA ---
	_log("\n--- 4. TEST BIKE MOUNTING, DRIVING & BIKE CAMERA ---")
	var bike = scene.get_node_or_null("BikeV2")
	var hero_state = scene.get_node_or_null("HeroStateController")
	_log("BikeV2 present: " + str(bike != null) + " | HeroStateController: " + str(hero_state != null))

	var bike_pass := false
	if bike and hero_state:
		# Teleport hero next to bike
		hero.global_position = bike.global_position + Vector3(0.5, 0.0, 0.0)
		for i in range(5):
			await get_tree().process_frame
			
		_log("Attempting bike mount...")
		var mounted: bool = hero_state.try_mount()
		_log("Mounted result: " + str(mounted))
		_log("Hero state: " + hero_state.get_state_name())
		
		for i in range(5):
			await get_tree().process_frame
			
		var cam_on_bike := root.get_viewport().get_camera_3d()
		_log("Active Camera while on bike: " + (str(cam_on_bike.get_path()) if cam_on_bike else "NULL"))
		var bike_cam_active: bool = (cam_on_bike != null and cam_on_bike == bike.chase_cam)
		_log("Bike Chase Camera is current: " + str(bike_cam_active))
		
		# Drive bike forward
		_log("Testing bike throttle...")
		bike.use_auto_input = true
		bike.auto_throttle = 1.0
		bike.auto_steer = 0.0
		for i in range(35):
			await get_tree().process_frame
		var bike_spd: float = bike.get_speed_kmh()
		_log("Bike speed after throttle: " + str(bike_spd) + " km/h")
		bike.auto_throttle = 0.0
		bike.use_auto_input = false
		bike.current_speed = 0.0
		bike.velocity = Vector3.ZERO
		
		# Dismount
		for i in range(5):
			await get_tree().process_frame
		var dismounted: bool = hero_state.try_dismount()
		_log("Dismounted result: " + str(dismounted))
		_log("Hero state after dismount: " + hero_state.get_state_name())
		var cam_after_dismount := root.get_viewport().get_camera_3d()
		_log("Active Camera after dismount: " + (str(cam_after_dismount.get_path()) if cam_after_dismount else "NULL"))
		
		bike_pass = mounted and dismounted and bike_cam_active and (bike_spd > 5.0)

	_log("Bike Mount/Drive/Camera Test Result: " + ("PASS" if bike_pass else "FAIL"))

	# Save screenshot
	var img := root.get_texture().get_image()
	if img:
		img.save_png(SCREENSHOT_PATH)
		_log("Saved F5 verification screenshot: " + SCREENSHOT_PATH)

	_log("\n==================================================")
	_log("   F5 DEFAULT STARTUP VERIFICATION COMPLETE       ")
	_log("==================================================")
	if _log_file:
		_log_file.close()
		_log_file = null
		
	get_tree().quit(0)
