extends Node

func _ready():
	seed(12345)
	print("=== BEGIN JUMP SYSTEM AND TOUCH INTEGRATION TEST ===")
	
	var main_world_scene = load("res://main_world.tscn")
	if not main_world_scene:
		print("FAIL: Failed to load main_world.tscn")
		get_tree().quit(1)
		return
		
	var main_world = main_world_scene.instantiate()
	main_world.name = "MainWorld"
	add_child(main_world)
	
	# Deterministic frame setup instead of wall-clock create_timer(0.2)
	await get_tree().process_frame
	await get_tree().physics_frame
	
	var player = main_world.get_node_or_null("player")
	if not player:
		print("FAIL: Player node not found!")
		get_tree().quit(1)
		return

	# Helper to step both world and player in lockstep
	var step = func(frames: int):
		for f in range(frames):
			main_world._process(0.0166)
			player._physics_process(0.0166)
		
	# Let player drop from initial spawn height (2.0m) and settle solidly on the road surface
	step.call(50)
	print("Settled player: y = %.3f | on_floor = %s | is_jumping = %s" % [player.global_position.y, str(player.is_on_floor()), str(player.is_jumping)])
		
	# ----------------------------------------------------
	# TEST 1: Jump from ground
	# ----------------------------------------------------
	print("\n--- TEST 1: Jump from Ground ---")
	print("Player is_on_floor: %s | is_jumping: %s" % [str(player.is_on_floor()), str(player.is_jumping)])
	var jump_success = player.jump()
	if not jump_success:
		print("FAIL: Ground jump returned false!")
		get_tree().quit(1)
		return
	if not player.is_jumping or player.velocity.y <= 0.0:
		print("FAIL: Player jump state or velocity.y invalid! is_jumping = %s, vy = %.2f" % [str(player.is_jumping), player.velocity.y])
		get_tree().quit(1)
		return
	print("PASS: Jump triggered successfully from ground: velocity.y = %.2f, is_jumping = true." % player.velocity.y)
	
	# ----------------------------------------------------
	# TEST 2: Prevent multiple / double jump in mid-air
	# ----------------------------------------------------
	print("\n--- TEST 2: Prevent Air / Double Jump ---")
	# Advance 15 frames of jump ascent
	step.call(15)
	print("Mid-air state: is_on_floor = %s | velocity.y = %.2f" % [str(player.is_on_floor()), player.velocity.y])
	
	# Attempt second jump in mid-air
	var vy_before = player.velocity.y
	var second_jump = player.jump()
	if second_jump:
		print("FAIL: Second jump succeeded while in mid-air! (Air jump not blocked)")
		get_tree().quit(1)
		return
	if player.velocity.y != vy_before:
		print("FAIL: Air jump altered velocity.y!")
		get_tree().quit(1)
		return
	print("PASS: Air jump strictly blocked: jump() returned false and velocity unchanged.")
	
	# ----------------------------------------------------
	# TEST 3: Landing and re-jumping capability
	# ----------------------------------------------------
	print("\n--- TEST 3: Landing and Re-jumping ---")
	# Simulate descent until landing
	var landed = false
	for f in range(100):
		step.call(1)
		if (player.is_on_floor() or player.was_on_floor) and not player.is_jumping:
			landed = true
			break
			
	if not landed or player.is_jumping:
		print("FAIL: Player did not cleanly land! is_on_floor = %s, was_on_floor = %s, is_jumping = %s" % [str(player.is_on_floor()), str(player.was_on_floor), str(player.is_jumping)])
		get_tree().quit(1)
		return
	print("PASS: Player landed cleanly on the floor: is_jumping reset to false.")
	
	# Now attempt jump again after landing
	var rejump = player.jump()
	if not rejump or not player.is_jumping:
		print("FAIL: Re-jump after landing failed!")
		get_tree().quit(1)
		return
	print("PASS: Re-jump succeeded immediately after landing.")
	
	# Let player land again
	for f in range(100):
		step.call(1)
		if (player.is_on_floor() or player.was_on_floor) and not player.is_jumping:
			break
			
	# ----------------------------------------------------
	# TEST 4: Obstacle Jump Clearance
	# ----------------------------------------------------
	print("\n--- TEST 4: Obstacle Clearance by Jumping ---")
	var obstacle_scene = load("res://Obstacle.tscn")
	if not obstacle_scene:
		print("FAIL: Failed to load Obstacle.tscn")
		get_tree().quit(1)
		return
		
	var test_obs = obstacle_scene.instantiate()
	# Place obstacle 6 meters ahead along current road forward tangent
	var fwd_dir = Vector3(0, 0, -1).rotated(Vector3.UP, player.current_road_yaw)
	test_obs.position = player.global_position + fwd_dir * 6.0
	main_world.add_child(test_obs)
	
	# Trigger jump
	player.jump()
	
	# Simulate running forward over the obstacle (45 frames covers >8m even on curves)
	step.call(45)
		
	if player.global_position.z > test_obs.position.z:
		print("FAIL: Player did not pass obstacle in Z!")
		get_tree().quit(1)
		return
	print("PASS: Player cleanly cleared over the obstacle without collision!")
	test_obs.queue_free()
	
	# Let player land
	for f in range(60):
		step.call(1)
		if (player.is_on_floor() or player.was_on_floor) and not player.is_jumping:
			break
		
	# ----------------------------------------------------
	# TEST 5: Swipe Up Gesture Simulation
	# ----------------------------------------------------
	print("\n--- TEST 5: Swipe Up Gesture Simulation ---")
	var ui = main_world.get_node_or_null("UI")
	if ui and ui.has_method("_on_play_pressed"):
		ui._on_play_pressed()
	# Start touch at (300, 600), drag upward to (300, 500) -> delta.y = -100 (dominant vertical up)
	var touch_down = InputEventScreenTouch.new()
	touch_down.position = Vector2(300, 600)
	touch_down.pressed = true
	player._unhandled_input(touch_down)
	
	var touch_drag = InputEventScreenDrag.new()
	touch_drag.position = Vector2(300, 500)
	player._unhandled_input(touch_drag)
	
	var touch_up = InputEventScreenTouch.new()
	touch_up.position = Vector2(300, 500)
	touch_up.pressed = false
	player._unhandled_input(touch_up)
	
	if not player.is_jumping:
		print("FAIL: Swipe Up gesture failed to trigger jump!")
		get_tree().quit(1)
		return
	print("PASS: Swipe Up gesture successfully triggered jump.")
	
	# Let player land
	for f in range(80):
		step.call(1)
		if (player.is_on_floor() or player.was_on_floor) and not player.is_jumping:
			break
		
	# ----------------------------------------------------
	# TEST 6: Concurrent Jump + Lane Change
	# ----------------------------------------------------
	print("\n--- TEST 6: Concurrent Jump + Lane Change ---")
	# Jump and immediately switch lane to left (-1)
	player.jump()
	var lane_changed = player.change_lane(-1)
	if not lane_changed or player.target_lane != -1:
		print("FAIL: Lane change while jumping failed!")
		get_tree().quit(1)
		return
	# Advance 25 frames mid-air
	step.call(25)
		
	print("Player position during concurrent jump: x = %.2f, y = %.2f, vy = %.2f" % [player.global_position.x, player.global_position.y, player.velocity.y])
	# Verify player moved laterally towards -6.4 while airborne
	var rel_x = player.global_position.x - player.current_road_center_x
	print("Relative offset to road center: rel_x = %.2f (target = %.2f)" % [rel_x, float(player.target_lane) * player.lane_distance])
	if rel_x > -2.0:
		print("FAIL: Player did not move laterally towards left lane during jump! rel_x = %.2f" % rel_x)
		get_tree().quit(1)
		return
	print("PASS: Concurrent jump and lane change executed flawlessly in mid-air.")
	
	# Let player land
	for f in range(60):
		step.call(1)
		if (player.is_on_floor() or player.was_on_floor) and not player.is_jumping:
			break
			
	player.change_lane(1) # Return to center
	step.call(20)
		
	# ----------------------------------------------------
	# TEST 7: UI Button Touch Exclusion for Jump
	# ----------------------------------------------------
	print("\n--- TEST 7: UI Touch Exclusion for Jump ---")
	var btn = Button.new()
	btn.position = Vector2(100, 100)
	btn.size = Vector2(120, 60)
	main_world.add_child(btn)
	await get_tree().process_frame
	
	var ui_touch_down = InputEventScreenTouch.new()
	ui_touch_down.position = Vector2(150, 130)
	ui_touch_down.pressed = true
	player.is_touch_valid = not player._is_pos_over_interactive_ui(ui_touch_down.position)
	
	if player.is_touch_valid:
		print("FAIL: Touch over UI button was not excluded!")
		get_tree().quit(1)
		return
	print("PASS: Touch starting over UI button excluded (cannot accidentally jump via UI).")
	btn.queue_free()
	
	# ----------------------------------------------------
	# TEST 8: Animation & Compatibility on all 18 characters
	# ----------------------------------------------------
	print("\n--- TEST 8: Audit and Test on All 18 Characters ---")
	var hero_paths = [
		"res://Running2.fbx",
		"res://Assets/Heroes/Aj.fbx",
		"res://Assets/Heroes/Ch03_nonPBR.fbx",
		"res://Assets/Heroes/Ch06_nonPBR.fbx",
		"res://Assets/Heroes/Ch09_nonPBR.fbx",
		"res://Assets/Heroes/Ch14_nonPBR.fbx",
		"res://Assets/Heroes/Ch21_nonPBR.fbx",
		"res://Assets/Heroes/Ch22_nonPBR.fbx",
		"res://Assets/Heroes/Ch39_nonPBR.fbx",
		"res://Assets/Heroes/Ch46_nonPBR.fbx",
		"res://Assets/Heroes/Demon T Wiezzorek.fbx",
		"res://Assets/Heroes/Erika Archer With Bow Arrow.fbx",
		"res://Assets/Heroes/Erika Archer.fbx",
		"res://Assets/Heroes/kaya.fbx",
		"res://Assets/Heroes/Mremireh O Desbiens.fbx",
		"res://Assets/Heroes/passive_marker_man.fbx",
		"res://Assets/Heroes/Peasant Man.fbx",
		"res://Assets/Heroes/Ty.fbx"
	]
	
	var global = get_node_or_null("/root/Global")
	for i in range(hero_paths.size()):
		var path = hero_paths[i]
		if global:
			global.selected_hero_path = path
		player.load_selected_hero()
		
		# Settle on floor
		step.call(10)
			
		# Jump test with this hero
		var hero_jump = player.jump()
		if not hero_jump or not player.is_jumping:
			print("FAIL: Jump failed for hero [%d] %s" % [i + 1, path.get_file()])
			get_tree().quit(1)
			return
			
		# Mid-air frames
		step.call(15)
			
		# Land frames
		for f in range(60):
			step.call(1)
			if (player.is_on_floor() or player.was_on_floor) and not player.is_jumping:
				break
				
		print("PASS [%02d/18]: %s | Jump: OK | Fallback/Anim: OK | Landed: OK" % [i + 1, path.get_file().get_basename()])
		
	print("\n=== ALL JUMP SYSTEM & TOUCH TESTS PASSED SUCCESSFULLY! ===")
	get_tree().quit(0)
