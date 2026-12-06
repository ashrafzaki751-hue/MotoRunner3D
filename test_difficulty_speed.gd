extends Node

func _ready():
	seed(12345)
	print("=== BEGIN DIFFICULTY & SPEED PROGRESSION TEST ===")

	var main_world_scene = load("res://main_world.tscn")
	if not main_world_scene:
		print("FAIL: Could not load main_world.tscn")
		get_tree().quit(1)
		return

	var main_world = main_world_scene.instantiate()
	main_world.name = "MainWorld"
	add_child(main_world)

	await get_tree().process_frame
	await get_tree().physics_frame

	var player = main_world.get_node_or_null("player")
	var ui = main_world.get_node_or_null("UI")
	if not player or not ui:
		print("FAIL: Player or UI not found!")
		get_tree().quit(1)
		return

	ui._on_play_pressed()
	await get_tree().physics_frame

	# ----------------------------------------------------
	# TEST 1: Starting Speed & Beginner Tier
	# ----------------------------------------------------
	print("\n--- TEST 1: Starting Speed & Beginner Tier ---")
	if abs(player.forward_speed - 12.5) > 0.1:
		print("FAIL: Starting speed expected 12.5, got %.2f" % player.forward_speed)
		get_tree().quit(1)
		return
	if player.get_difficulty_tier(0.0) != "Beginner":
		print("FAIL: Expected Beginner at 0m, got %s" % player.get_difficulty_tier(0.0))
		get_tree().quit(1)
		return
	print("PASS: Starting speed = %.2f m/s | Tier = %s" % [player.forward_speed, player.get_difficulty_tier(0.0)])

	# ----------------------------------------------------
	# TEST 2: Physical Lane-Change Time Measurement (global_position.x via move_and_slide)
	# ----------------------------------------------------
	print("\n--- TEST 2: Physical Lane-Change Time Measurement ---")
	var dt = 1.0 / 60.0
	# Use straight road tangent (yaw=0) so global_position.x measures pure lateral physics
	player.update_road_data(0.0, 0.0, 0.0, player.global_position.y)
	player.target_lane = 0
	player.current_lane_offset = 0.0
	player.global_position.x = 0.0
	player.velocity = Vector3.ZERO
	player.change_lane(-1)
	var frames_1_lane = 0
	while abs(player.global_position.x - (player.current_road_center_x - 6.4)) > 0.15 and frames_1_lane < 120:
		player.update_road_data(0.0, 0.0, 0.0, player.global_position.y)
		player._physics_process(dt)
		frames_1_lane += 1
	var actual_1_lane_time = frames_1_lane * dt
	print("1-lane physical change (6.4m) global_position.x settle time (<0.15m): %.3f s (%d frames) | Theoretical linear (6.4/18): 0.356 s" % [actual_1_lane_time, frames_1_lane])
	if actual_1_lane_time > 0.65:
		print("FAIL: 1-lane physical change too slow (>0.65s)!")
		get_tree().quit(1)
		return

	# Reset cleanly to left lane (-1) and measure 2-lane physical change (-1 -> +1 = 12.8m)
	player.update_road_data(0.0, 0.0, 0.0, player.global_position.y)
	player.target_lane = -1
	player.current_lane_offset = -6.4
	player.global_position.x = -6.4
	player.velocity = Vector3.ZERO
	player.change_lane(1)
	player.change_lane(1) # -1 -> +1 (12.8m)
	var frames_2_lane = 0
	while abs(player.global_position.x - (player.current_road_center_x + 6.4)) > 0.15 and frames_2_lane < 120:
		player.update_road_data(0.0, 0.0, 0.0, player.global_position.y)
		player._physics_process(dt)
		frames_2_lane += 1
	var actual_2_lane_time = frames_2_lane * dt
	print("2-lane physical change (12.8m) global_position.x settle time (<0.15m): %.3f s (%d frames) | Min physical @32m/s: 0.400 s" % [actual_2_lane_time, frames_2_lane])
	if actual_2_lane_time < 0.35 or actual_2_lane_time > 1.15:
		print("FAIL: 2-lane physical change outside expected physical bounds (%.3f s)!" % actual_2_lane_time)
		get_tree().quit(1)
		return
	print("PASS: Physical lane-change times measured from global_position.x and verified.")

	# ----------------------------------------------------
	# TEST 3: Smooth Speed Progression Across All 5 Tiers & Max Cap (25.0 m/s)
	# ----------------------------------------------------
	print("\n--- TEST 3: Smooth Progression & 25.0 m/s Cap ---")
	var expected_tiers = {
		0.0: "Beginner",
		249.0: "Beginner",
		250.0: "Easy",
		699.0: "Easy",
		700.0: "Medium",
		1499.0: "Medium",
		1500.0: "Hard",
		2799.0: "Hard",
		2800.0: "Expert",
		5000.0: "Expert"
	}
	for d in expected_tiers.keys():
		var t = player.get_difficulty_tier(d)
		if t != expected_tiers[d]:
			print("FAIL: At %.0fm expected %s, got %s" % [d, expected_tiers[d], t])
			get_tree().quit(1)
			return

	var prev_spd = player.get_target_base_speed(0.0)
	var max_jump_delta = 0.0
	for dist_i in range(10, 5001, 10):
		var spd = player.get_target_base_speed(float(dist_i))
		var delta_spd = spd - prev_spd
		if delta_spd < -0.0001:
			print("FAIL: Speed decreased at %dm! prev=%.3f, cur=%.3f" % [dist_i, prev_spd, spd])
			get_tree().quit(1)
			return
		if delta_spd > max_jump_delta:
			max_jump_delta = delta_spd
		if spd > 25.001:
			print("FAIL: Base speed exceeded proposed Expert cap 25.0 m/s at %dm: %.3f" % [dist_i, spd])
			get_tree().quit(1)
			return
		prev_spd = spd
	print("Max 10m speed step: %.4f m/s | 5000m speed: %.2f m/s" % [max_jump_delta, prev_spd])
	if max_jump_delta > 0.25:
		print("FAIL: Sudden speed jump detected (%.4f m/s per 10m)!" % max_jump_delta)
		get_tree().quit(1)
		return
	print("PASS: All 5 tiers verified, zero sudden speed jumps, Expert cap = %.2f m/s." % prev_spd)

	# ----------------------------------------------------
	# TEST 4: Jump, Slide & Lane Change Compatibility at Max Speed (25.0 m/s) & Speed Boost (30.0 m/s)
	# ----------------------------------------------------
	print("\n--- TEST 4: Controls Compatibility at 25.0 m/s & 30.0 m/s Speed Boost ---")
	player.position.z = -4600.0
	player.total_distance = 4600.0
	player.forward_speed = 25.0
	player.target_lane = 0
	player.current_lane_offset = 0.0
	player.velocity = Vector3.ZERO
	main_world._process(dt)
	var nearest_4600 = main_world.get_nearest_chunk_to(player.position.z)
	if nearest_4600:
		player.position.x = nearest_4600.position.x
		player.position.y = nearest_4600.position.y + 0.05

	# Settle deterministically on road floor before jumping
	for _i in range(30):
		main_world._process(dt)
		player._physics_process(dt)
		if (player.is_on_floor() or player.was_on_floor) and not player.is_jumping:
			break

	# Jump at 25 m/s
	if not player.jump():
		print("FAIL: Jump failed at 25.0 m/s!")
		get_tree().quit(1)
		return
	for _i in range(65):
		main_world._process(dt)
		player._physics_process(dt)
	if player.is_jumping:
		print("FAIL: Player failed to land cleanly from jump at 25.0 m/s!")
		get_tree().quit(1)
		return

	# Slide at 25 m/s
	if not player.slide():
		print("FAIL: Slide failed at 25.0 m/s!")
		get_tree().quit(1)
		return
	for _i in range(50):
		main_world._process(dt)
		player._physics_process(dt)
	if player.is_sliding:
		print("FAIL: Slide did not end after duration at 25.0 m/s!")
		get_tree().quit(1)
		return

	# Speed Boost (30.0 m/s) check
	player.speed_boost_time_left = 3.0
	for _i in range(40):
		main_world._process(dt)
		player._physics_process(dt)
	if player.forward_speed < 27.0:
		print("FAIL: Speed boost did not accelerate toward 30 m/s! speed = %.2f" % player.forward_speed)
		get_tree().quit(1)
		return
	if not player.change_lane(-1):
		print("FAIL: Lane change failed during Speed Boost!")
		get_tree().quit(1)
		return
	print("PASS: Jump, Slide & Lane Change verified at 25.0 m/s and during 30.0 m/s Speed Boost.")

	# ----------------------------------------------------
	# TEST 5: PLAY AGAIN Resets Speed, Distance & Difficulty
	# ----------------------------------------------------
	print("\n--- TEST 5: PLAY AGAIN Reset ---")
	player.die()
	ui.restart_game()
	if abs(player.forward_speed - 12.5) > 0.05 or player.total_distance > 0.1:
		print("FAIL: Reset failed! speed=%.2f, dist=%.2f" % [player.forward_speed, player.total_distance])
		get_tree().quit(1)
		return
	if player.get_difficulty_tier() != "Beginner" or abs(main_world.next_pattern_distance - 95.0) > 0.1:
		print("FAIL: Difficulty director did not reset! tier=%s, next_pat=%.1f" % [player.get_difficulty_tier(), main_world.next_pattern_distance])
		get_tree().quit(1)
		return
	print("PASS: PLAY AGAIN cleanly reset speed (12.5), distance (0.0), tier (Beginner), and director state.")

	print("\n=== ALL DIFFICULTY & SPEED PROGRESSION TESTS PASSED! ===")
	get_tree().quit(0)
