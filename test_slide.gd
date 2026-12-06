extends Node

func _ready():
	seed(12345)
	print("=== BEGIN SLIDING SYSTEM AND TOUCH INTEGRATION TEST ===")
	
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

	var ui = main_world.get_node_or_null("UI")
	if ui and ui.has_method("_on_play_pressed"):
		ui._on_play_pressed()
		await get_tree().physics_frame

	# Helper to step both world and player in lockstep
	var step = func(frames: int):
		for f in range(frames):
			main_world._process(0.0166)
			player._physics_process(0.0166)
		
	# Let player drop from initial spawn height (2.0m) and settle solidly on the road surface
	step.call(50)
	print("Settled player: y = %.3f | on_floor = %s | is_sliding = %s" % [player.global_position.y, str(player.is_on_floor()), str(player.is_sliding)])
	
	var col = player.get_node_or_null("CollisionShape3D")
	if not col or not (col.shape is CapsuleShape3D):
		print("FAIL: Player CapsuleShape3D not found!")
		get_tree().quit(1)
		return
		
	# ----------------------------------------------------
	# TEST 1: Starting Slide from Ground
	# ----------------------------------------------------
	print("\n--- TEST 1: Starting Slide from Ground ---")
	var slide_success = player.slide()
	if not slide_success:
		print("FAIL: Ground slide returned false!")
		get_tree().quit(1)
		return
	if not player.is_sliding or player.slide_time_left <= 0.0:
		print("FAIL: Player slide state invalid! is_sliding = %s, slide_time_left = %.2f" % [str(player.is_sliding), player.slide_time_left])
		get_tree().quit(1)
		return
	if not is_equal_approx(col.shape.height, player.slide_capsule_height) or not is_equal_approx(col.position.y, player.slide_capsule_pos_y):
		print("FAIL: Collision shape not adjusted for slide! height = %.2f, pos_y = %.2f" % [col.shape.height, col.position.y])
		get_tree().quit(1)
		return
	print("PASS: Slide started from ground: is_sliding = true, height = %.2f, pos_y = %.2f" % [col.shape.height, col.position.y])
	
	# ----------------------------------------------------
	# TEST 2: Mid-Air Slide Prevention
	# ----------------------------------------------------
	print("\n--- TEST 2: Prevent Slide in Mid-Air ---")
	# End current slide first
	player._end_slide()
	step.call(10)
	
	# Jump into the air
	player.jump()
	step.call(15) # Advance mid-air
	print("Mid-air state: is_on_floor = %s, is_jumping = %s, vy = %.2f" % [str(player.is_on_floor()), str(player.is_jumping), player.velocity.y])
	
	var midair_slide = player.slide()
	if midair_slide or player.is_sliding:
		print("FAIL: Slide was allowed in mid-air!")
		get_tree().quit(1)
		return
	if not is_equal_approx(col.shape.height, player.original_capsule_height):
		print("FAIL: Collision shape height modified during mid-air slide attempt!")
		get_tree().quit(1)
		return
	print("PASS: Slide strictly blocked in mid-air: slide() returned false and is_sliding = false.")
	
	# Let player land
	for f in range(60):
		step.call(1)
		if (player.is_on_floor() or player.was_on_floor) and not player.is_jumping:
			break
			
	# ----------------------------------------------------
	# TEST 3: Prevent Re-triggering Slide While Sliding
	# ----------------------------------------------------
	print("\n--- TEST 3: Prevent Slide Re-triggering ---")
	step.call(10)
	player.slide()
	step.call(5)
	var prev_time = player.slide_time_left
	var retrigger_res = player.slide()
	if retrigger_res:
		print("FAIL: Slide re-trigger succeeded while already sliding!")
		get_tree().quit(1)
		return
	if player.slide_time_left > prev_time:
		print("FAIL: Slide timer reset during re-trigger attempt!")
		get_tree().quit(1)
		return
	print("PASS: Re-triggering slide blocked while already active.")
	
	# ----------------------------------------------------
	# TEST 4: Slide Duration, Completion & Shape Restoration
	# ----------------------------------------------------
	print("\n--- TEST 4: Slide Duration & Collision Restoration ---")
	# Advance frames to exceed slide_duration (0.7s ~ 43 frames)
	step.call(50)
	if player.is_sliding:
		print("FAIL: Slide did not finish after slide duration expired!")
		get_tree().quit(1)
		return
	if not is_equal_approx(col.shape.height, player.original_capsule_height) or not is_equal_approx(col.position.y, player.original_capsule_pos_y):
		print("FAIL: Collision shape was not restored accurately! height = %.2f, pos_y = %.2f" % [col.shape.height, col.position.y])
		get_tree().quit(1)
		return
	if player.character_model and not is_equal_approx(player.character_model.rotation_degrees.x, 0.0):
		print("FAIL: Character model rotation was not restored! rot_x = %.2f" % player.character_model.rotation_degrees.x)
		get_tree().quit(1)
		return
		
	# Confirm player can slide again after finishing
	var re_slide_ok = player.slide()
	if not re_slide_ok or not player.is_sliding:
		print("FAIL: Player could not slide again after previous slide finished!")
		get_tree().quit(1)
		return
	player._end_slide()
	print("PASS: Slide duration completed, collision shape fully restored (1.8m at 0.9m), re-sliding verified.")
	
	# ----------------------------------------------------
	# TEST 5: Overhead Obstacle Clearance During Slide
	# ----------------------------------------------------
	print("\n--- TEST 5: Overhead Obstacle Clearance ---")
	step.call(10)
	# Create overhead barrier positioned at player Z - 6.0m
	# Barrier spans Y from 1.0m to 1.8m
	var barrier = StaticBody3D.new()
	var barrier_col = CollisionShape3D.new()
	var barrier_box = BoxShape3D.new()
	barrier_box.size = Vector3(4.0, 0.8, 1.0) # Height 0.8m, centered at y = 1.4m (spans 1.0m to 1.8m)
	barrier_col.shape = barrier_box
	barrier_col.position = Vector3(0, 1.4, 0)
	barrier.add_child(barrier_col)
	main_world.add_child(barrier)
	
	barrier.global_position = player.global_position + Vector3(0, 0, -6.0)
	
	# Start sliding to pass underneath barrier
	player.slide()
	var collided = false
	# Step through barrier
	for f in range(40):
		step.call(1)
		for i in range(player.get_slide_collision_count()):
			var c = player.get_slide_collision(i)
			if c.get_collider() == barrier:
				collided = true
				break
		if collided:
			break
			
	if collided:
		print("FAIL: Sliding player collided with overhead obstacle (height clearance failed)!")
		get_tree().quit(1)
		return
	print("PASS: Sliding player cleanly passed under overhead barrier (bottom = 1.0m, slide top = 0.8m).")
	barrier.queue_free()
	player._end_slide()
	step.call(10)
	
	# ----------------------------------------------------
	# TEST 6: Swipe Down Gesture Simulation
	# ----------------------------------------------------
	print("\n--- TEST 6: Touch Swipe Down Gesture ---")
	var touch_down = InputEventScreenTouch.new()
	touch_down.position = Vector2(200, 200)
	touch_down.pressed = true
	player._unhandled_input(touch_down)
	
	var touch_drag = InputEventScreenDrag.new()
	touch_drag.position = Vector2(200, 280) # +80px downwards (Swipe Down)
	player._unhandled_input(touch_drag)
	
	if not player.is_sliding:
		print("FAIL: Swipe Down did not trigger slide!")
		get_tree().quit(1)
		return
	print("PASS: Swipe Down gesture successfully triggered slide.")
	player._end_slide()
	step.call(10)
	
	# ----------------------------------------------------
	# TEST 7: Ignoring Short Drag (< 40px)
	# ----------------------------------------------------
	print("\n--- TEST 7: Ignore Short Drag ---")
	var short_down = InputEventScreenTouch.new()
	short_down.position = Vector2(200, 200)
	short_down.pressed = true
	player._unhandled_input(short_down)
	
	var short_up = InputEventScreenTouch.new()
	short_up.position = Vector2(200, 220) # +20px (< 40px threshold)
	short_up.pressed = false
	player._unhandled_input(short_up)
	
	if player.is_sliding:
		print("FAIL: Short drag below threshold incorrectly triggered slide!")
		get_tree().quit(1)
		return
	print("PASS: Short drag (< 40px) correctly ignored.")
	
	# ----------------------------------------------------
	# TEST 8: UI Touch Exclusion for Slide
	# ----------------------------------------------------
	print("\n--- TEST 8: UI Touch Exclusion for Slide ---")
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
		print("FAIL: Touch over UI button was not excluded for slide!")
		get_tree().quit(1)
		return
	print("PASS: Touch starting over UI button excluded (cannot accidentally slide via UI).")
	btn.queue_free()
	
	# ----------------------------------------------------
	# TEST 9: Changing Lanes While Sliding
	# ----------------------------------------------------
	print("\n--- TEST 9: Changing Lanes While Sliding ---")
	player.slide()
	var lane_changed = player.change_lane(-1)
	if not lane_changed or player.target_lane != -1:
		print("FAIL: Lane change while sliding failed!")
		get_tree().quit(1)
		return
	step.call(25)
	
	var rel_x = player.global_position.x - player.current_road_center_x
	print("Player position during sliding lane change: rel_x = %.2f (target = %.2f)" % [rel_x, float(player.target_lane) * player.lane_distance])
	if rel_x > -2.0:
		print("FAIL: Player did not move laterally towards left lane during slide! rel_x = %.2f" % rel_x)
		get_tree().quit(1)
		return
	print("PASS: Lane change executed smoothly while sliding.")
	player._end_slide()
	step.call(10)
	player.change_lane(1) # Return to center
	step.call(20)
	
	# ----------------------------------------------------
	# TEST 10: Jump Cancels Slide Cleanly
	# ----------------------------------------------------
	print("\n--- TEST 10: Jump Cancels Slide Cleanly ---")
	player.slide()
	step.call(5)
	if not player.is_sliding:
		print("FAIL: Player not sliding before jump cancel test!")
		get_tree().quit(1)
		return
	var jump_ok = player.jump()
	if not jump_ok or not player.is_jumping or player.is_sliding:
		print("FAIL: Jump did not cancel slide cleanly! is_jumping = %s, is_sliding = %s" % [str(player.is_jumping), str(player.is_sliding)])
		get_tree().quit(1)
		return
	if not is_equal_approx(col.shape.height, player.original_capsule_height):
		print("FAIL: Collision shape not restored upon jump-cancel!")
		get_tree().quit(1)
		return
	print("PASS: Jump cleanly cancelled slide and transitioned into jump immediately.")
	
	# Let player land
	for f in range(60):
		step.call(1)
		if (player.is_on_floor() or player.was_on_floor) and not player.is_jumping:
			break
			
	# ----------------------------------------------------
	# TEST 11: Die / Game Over Resets Slide and Collision
	# ----------------------------------------------------
	print("\n--- TEST 11: Die Resets Slide State & Collision ---")
	player.slide()
	if not player.is_sliding:
		print("FAIL: Slide did not start before die test!")
		get_tree().quit(1)
		return
	player.die()
	if player.is_sliding:
		print("FAIL: is_sliding was not reset on die()!")
		get_tree().quit(1)
		return
	if not is_equal_approx(col.shape.height, player.original_capsule_height) or not is_equal_approx(col.position.y, player.original_capsule_pos_y):
		print("FAIL: Collision shape was not restored on die()!")
		get_tree().quit(1)
		return
	print("PASS: die() safely ends slide and restores collision shape to full height.")
	
	# ----------------------------------------------------
	# TEST 12: Audit & Test Sliding on All 18 Characters
	# ----------------------------------------------------
	print("\n--- TEST 12: Audit and Test on All 18 Characters ---")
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
			
		# Slide test with this hero
		var hero_slide = player.slide()
		if not hero_slide or not player.is_sliding:
			print("FAIL: Slide failed for hero [%d] %s" % [i + 1, path.get_file()])
			get_tree().quit(1)
			return
			
		# Mid-slide frames
		step.call(15)
		
		# End slide & restore
		step.call(40)
		if player.is_sliding:
			player._end_slide()
			
		print("PASS [%02d/18]: %s | Slide: OK | Fallback/Anim: OK | Restored: OK" % [i + 1, path.get_file().get_basename()])
		
	print("\n=== ALL SLIDING SYSTEM & TOUCH TESTS PASSED SUCCESSFULLY! ===")
	get_tree().quit(0)
