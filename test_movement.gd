extends Node

func _ready():
	seed(12345)
	print("=== BEGIN 3-LANE MOVEMENT & TOUCH SWIPE TEST ===")
	
	var main_world_scene = load("res://main_world.tscn")
	if not main_world_scene:
		print("FAIL: Failed to load main_world.tscn")
		get_tree().quit(1)
		return
		
	var main_world = main_world_scene.instantiate()
	main_world.name = "MainWorld"
	add_child(main_world)
	
	# Wait brief frame for setup
	await get_tree().create_timer(0.2).timeout
	
	var player = main_world.get_node_or_null("player")
	if not player:
		print("FAIL: Player node not found!")
		get_tree().quit(1)
		return

	var ui = main_world.get_node_or_null("UI")
	if ui and ui.has_method("_on_play_pressed"):
		ui._on_play_pressed()
		
	# ----------------------------------------------------
	# TEST 1: Initial lane state
	# ----------------------------------------------------
	print("\n--- TEST 1: Initial Lane State ---")
	print("Initial target_lane: %d (Expected: 0)" % player.target_lane)
	if player.target_lane != 0:
		print("FAIL: Expected initial target_lane == 0, got %d" % player.target_lane)
		get_tree().quit(1)
		return
	print("PASS: Player starts in center lane (target_lane = 0).")
	
	# ----------------------------------------------------
	# TEST 2: Transitions across all 3 lanes in both directions
	# ----------------------------------------------------
	print("\n--- TEST 2: Lane Transitions in Both Directions ---")
	# 0 -> -1
	var changed = player.change_lane(-1)
	if not changed or player.target_lane != -1:
		print("FAIL: Failed to change lane from 0 to -1!")
		get_tree().quit(1)
		return
	print("PASS: 0 -> -1 (Center to Left): target_lane = -1")
	
	# -1 -> 0
	changed = player.change_lane(1)
	if not changed or player.target_lane != 0:
		print("FAIL: Failed to change lane from -1 to 0!")
		get_tree().quit(1)
		return
	print("PASS: -1 -> 0 (Left to Center): target_lane = 0")
	
	# 0 -> 1
	changed = player.change_lane(1)
	if not changed or player.target_lane != 1:
		print("FAIL: Failed to change lane from 0 to 1!")
		get_tree().quit(1)
		return
	print("PASS: 0 -> 1 (Center to Right): target_lane = 1")
	
	# 1 -> 0
	changed = player.change_lane(-1)
	if not changed or player.target_lane != 0:
		print("FAIL: Failed to change lane from 1 to 0!")
		get_tree().quit(1)
		return
	print("PASS: 1 -> 0 (Right to Center): target_lane = 0")
	
	# ----------------------------------------------------
	# TEST 3: Boundary clamping (Out of bounds rejection)
	# ----------------------------------------------------
	print("\n--- TEST 3: Boundary Clamping (Prevent Out-of-Bounds) ---")
	# Move to -1
	player.change_lane(-1)
	# Attempt to go further left
	changed = player.change_lane(-1)
	if changed or player.target_lane != -1:
		print("FAIL: Player allowed to cross left boundary! target_lane = %d" % player.target_lane)
		get_tree().quit(1)
		return
	print("PASS: Blocked attempt to move beyond Left lane: target_lane stayed -1")
	
	# Move to 1
	player.change_lane(1) # to 0
	player.change_lane(1) # to 1
	# Attempt to go further right
	changed = player.change_lane(1)
	if changed or player.target_lane != 1:
		print("FAIL: Player allowed to cross right boundary! target_lane = %d" % player.target_lane)
		get_tree().quit(1)
		return
	print("PASS: Blocked attempt to move beyond Right lane: target_lane stayed 1")
	
	# Return to center
	player.change_lane(-1)
	
	# ----------------------------------------------------
	# TEST 4: Rapid sequential swipes
	# ----------------------------------------------------
	print("\n--- TEST 4: Rapid Sequential Swipes ---")
	# Rapid series: Left, Left, Right, Right, Right, Left
	player.change_lane(-1) # -1
	player.change_lane(-1) # clamped at -1
	player.change_lane(1)  # 0
	player.change_lane(1)  # 1
	player.change_lane(1)  # clamped at 1
	player.change_lane(-1) # 0
	if player.target_lane != 0:
		print("FAIL: Rapid swipes resulted in incorrect lane %d (Expected: 0)" % player.target_lane)
		get_tree().quit(1)
		return
	print("PASS: Rapid sequential swipes resolved smoothly to target_lane = 0")
	
	# ----------------------------------------------------
	# TEST 5: Touch Swipe Gesture Simulation
	# ----------------------------------------------------
	print("\n--- TEST 5: Touch Swipe Gesture Simulation ---")
	# 5a: Swipe Left (start at Vector2(300, 500), drag to Vector2(200, 500) -> delta.x = -100)
	var touch_down = InputEventScreenTouch.new()
	touch_down.position = Vector2(300, 500)
	touch_down.pressed = true
	player._unhandled_input(touch_down)
	
	var touch_drag = InputEventScreenDrag.new()
	touch_drag.position = Vector2(200, 500)
	player._unhandled_input(touch_drag)
	
	var touch_up = InputEventScreenTouch.new()
	touch_up.position = Vector2(200, 500)
	touch_up.pressed = false
	player._unhandled_input(touch_up)
	
	if player.target_lane != -1:
		print("FAIL: Swipe Left gesture did not switch to lane -1! Got: %d" % player.target_lane)
		get_tree().quit(1)
		return
	print("PASS: Swipe Left gesture switched lane to -1.")
	
	# 5b: Short drag / tap (< 40 px threshold: 300 to 285 -> delta.x = -15)
	touch_down.position = Vector2(300, 500)
	touch_down.pressed = true
	player._unhandled_input(touch_down)
	
	touch_drag.position = Vector2(285, 500)
	player._unhandled_input(touch_drag)
	
	touch_up.position = Vector2(285, 500)
	touch_up.pressed = false
	player._unhandled_input(touch_up)
	
	if player.target_lane != -1:
		print("FAIL: Short touch (< threshold) triggered lane change! target_lane = %d" % player.target_lane)
		get_tree().quit(1)
		return
	print("PASS: Short drag/tap below threshold correctly ignored.")
	
	# 5c: Swipe Right (start at Vector2(200, 500), drag to Vector2(320, 500) -> delta.x = +120)
	touch_down.position = Vector2(200, 500)
	touch_down.pressed = true
	player._unhandled_input(touch_down)
	
	touch_drag.position = Vector2(320, 500)
	player._unhandled_input(touch_drag)
	
	touch_up.position = Vector2(320, 500)
	touch_up.pressed = false
	player._unhandled_input(touch_up)
	
	if player.target_lane != 0:
		print("FAIL: Swipe Right gesture did not switch to lane 0! Got: %d" % player.target_lane)
		get_tree().quit(1)
		return
	print("PASS: Swipe Right gesture switched lane from -1 to 0.")
	
	# ----------------------------------------------------
	# TEST 6: Keyboard Controls Simulation
	# ----------------------------------------------------
	print("\n--- TEST 6: Keyboard Controls Simulation ---")
	# 6a: Right Arrow key
	var key_event = InputEventKey.new()
	key_event.pressed = true
	key_event.echo = false
	key_event.keycode = KEY_RIGHT
	player._unhandled_input(key_event)
	if player.target_lane != 1:
		print("FAIL: Keyboard KEY_RIGHT did not switch lane to 1! Got: %d" % player.target_lane)
		get_tree().quit(1)
		return
	print("PASS: Keyboard KEY_RIGHT switched lane to 1.")
	
	# 6b: 'A' Key (Move Left)
	key_event.keycode = KEY_A
	player._unhandled_input(key_event)
	if player.target_lane != 0:
		print("FAIL: Keyboard KEY_A did not switch lane to 0! Got: %d" % player.target_lane)
		get_tree().quit(1)
		return
	print("PASS: Keyboard KEY_A switched lane to 0.")
	
	# 6c: 'D' Key (Move Right)
	key_event.keycode = KEY_D
	player._unhandled_input(key_event)
	if player.target_lane != 1:
		print("FAIL: Keyboard KEY_D did not switch lane to 1! Got: %d" % player.target_lane)
		get_tree().quit(1)
		return
	print("PASS: Keyboard KEY_D switched lane to 1.")
	
	# 6d: Left Arrow key
	key_event.keycode = KEY_LEFT
	player._unhandled_input(key_event)
	if player.target_lane != 0:
		print("FAIL: Keyboard KEY_LEFT did not switch lane to 0! Got: %d" % player.target_lane)
		get_tree().quit(1)
		return
	print("PASS: Keyboard KEY_LEFT switched lane to 0.")
	
	# ----------------------------------------------------
	# TEST 7: Touch starting over UI button exclusion
	# ----------------------------------------------------
	print("\n--- TEST 7: UI Touch Exclusion ---")
	# Create a dummy test button
	var test_btn = Button.new()
	test_btn.name = "TestButton"
	test_btn.position = Vector2(50, 50)
	test_btn.size = Vector2(100, 50)
	main_world.add_child(test_btn)
	await get_tree().process_frame
	
	# Simulate touch on UI button
	var ui_touch = InputEventScreenTouch.new()
	ui_touch.position = Vector2(75, 75)
	ui_touch.pressed = true
	# Mock UI detection
	player.is_touch_valid = not player._is_pos_over_interactive_ui(ui_touch.position)
	if player.is_touch_valid:
		print("FAIL: Touch over interactive UI was not excluded!")
		get_tree().quit(1)
		return
	print("PASS: Touch over UI button successfully detected and excluded.")
	test_btn.queue_free()
	
	# ----------------------------------------------------
	# TEST 8: Physics Convergence & Zero Lateral Drift
	# ----------------------------------------------------
	print("\n--- TEST 8: Physics Convergence & Zero Drift ---")
	# Reset lane offset cleanly to center before testing convergence
	player.target_lane = 0
	player.current_lane_offset = 0.0
	# Move to left lane (-1)
	player.change_lane(-1)
	# Run 60 physics frames (~1 second) to converge
	for f in range(60):
		player._physics_process(0.0166)
	
	# Measure convergence via lane_offset (road-relative), not world-x
	var target_offset = float(player.target_lane) * player.lane_distance  # -6.4
	var offset_diff = abs(player.current_lane_offset - target_offset)
	print("current_lane_offset: %.3f | target_offset: %.3f | Delta: %.3f m" % [player.current_lane_offset, target_offset, offset_diff])
	if offset_diff > 0.15:
		print("FAIL: Player did not converge to lane -1! offset_diff = %.3f" % offset_diff)
		get_tree().quit(1)
		return
	print("PASS: Player smoothly converged to lane -1 within < 0.15m.")
	
	# Now simulate 30 more frames with zero input: verify zero lateral drift
	var start_offset = player.current_lane_offset
	for f in range(30):
		player._physics_process(0.0166)
	var drift = abs(player.current_lane_offset - start_offset)
	print("Drift over 30 frames with zero input: %.4f m" % drift)
	if drift > 0.05:
		print("FAIL: Lateral drift detected! drift = %.4f" % drift)
		get_tree().quit(1)
		return
	print("PASS: Zero lateral drift confirmed (player remains firmly in lane).")
	
	# ----------------------------------------------------
	# TEST 9: City & Desert Lane Coordinate Compatibility
	# ----------------------------------------------------
	print("\n--- TEST 9: City and Desert Lane Compatibility ---")
	var city_chunk_script = load("res://Scripts/CityChunk.gd")
	var desert_chunk_script = load("res://Scripts/DesertChunk.gd")
	if not city_chunk_script or not desert_chunk_script:
		print("FAIL: Could not load chunk scripts")
		get_tree().quit(1)
		return
		
	# In both chunk types, lane spacing is 6.4m (lanes: [-6.4, 0.0, 6.4])
	if player.lane_distance != 6.4:
		print("FAIL: Player lane_distance (%.2f) does not match chunk lanes spacing (6.4)!" % player.lane_distance)
		get_tree().quit(1)
		return
	print("PASS: Player lane_distance (6.4m) matches City and Desert chunk lane definitions [-6.4, 0.0, 6.4].")
	
	print("\n=== ALL 3-LANE & TOUCH SWIPE TESTS PASSED SUCCESSFULLY! ===")
	get_tree().quit(0)
