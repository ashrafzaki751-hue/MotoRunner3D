extends Node

func _ready():
	seed(12345)
	print("=== BEGIN PATTERN SURVIVABILITY & SAFETY GAP TEST ===")

	var main_world_scene = load("res://main_world.tscn")
	if not main_world_scene:
		print("FAIL: Could not load main_world.tscn")
		get_tree().quit(1)
		return

	var main_world = main_world_scene.instantiate()
	main_world.name = "MainWorld"
	add_child(main_world)

	await get_tree().create_timer(0.2).timeout

	var player = main_world.get_node_or_null("player")
	var ui = main_world.get_node_or_null("UI")
	if not player or not ui:
		print("FAIL: Player or UI not found!")
		get_tree().quit(1)
		return

	ui._on_play_pressed()
	await get_tree().create_timer(0.1).timeout

	# ----------------------------------------------------
	# TEST 1: Survivability & Variety Across All 5 Tiers (500 patterns)
	# ----------------------------------------------------
	print("\n--- TEST 1: Survivability & Variety Across All 5 Tiers ---")
	var test_distances = [120.0, 400.0, 1000.0, 2000.0, 3500.0]
	var total_patterns_checked = 0
	var consecutive_repeats = 0
	var prev_id = ""
	var seen_overhead = false
	var seen_low = false
	var seen_car = false
	var seen_linked_coins = 0

	for base_d in test_distances:
		var d = base_d
		main_world.next_pattern_distance = d
		main_world.last_pattern_id = ""
		prev_id = ""
		var tier_spd = player.get_target_base_speed(d)
		for _k in range(100):
			d = main_world.next_pattern_distance
			var pat = main_world.generate_pattern_for_distance(d, tier_spd)
			total_patterns_checked += 1
			var lanes: Array = pat["lanes"]

			if not main_world.is_pattern_survivable(lanes):
				print("FAIL: Unsurvivable pattern generated at %.1fm: %s" % [d, str(lanes)])
				get_tree().quit(1)
				return

			# Verify coin is never placed inside a car (impossible) or mismatched
			var c_lane: int = pat["coin_lane"]
			if c_lane >= -1 and c_lane <= 1:
				var lane_obj = lanes[c_lane + 1]
				if lane_obj == "car":
					print("FAIL: Coin placed inside a car lane at %.1fm!" % d)
					get_tree().quit(1)
					return
				if pat["coin_type"] != "":
					seen_linked_coins += 1

			for item in lanes:
				if item == "high": seen_overhead = true
				elif item == "low": seen_low = true
				elif item == "car": seen_car = true

			if pat["id"] == prev_id and pat["id"] != "SAFE":
				consecutive_repeats += 1
			prev_id = pat["id"]

	print("Checked %d patterns | Low=%s, Overhead=%s, Car=%s | Linked coins=%d | Consecutive repeats=%d" % [total_patterns_checked, str(seen_low), str(seen_overhead), str(seen_car), seen_linked_coins, consecutive_repeats])
	if not seen_overhead or not seen_low or not seen_car:
		print("FAIL: Missing obstacle variety!")
		get_tree().quit(1)
		return
	if consecutive_repeats > 0:
		print("FAIL: Consecutive identical pattern IDs detected (%d)!" % consecutive_repeats)
		get_tree().quit(1)
		return
	print("PASS: All 500 patterns across 5 tiers are 100%% survivable with variety and zero consecutive repeats.")

	# ----------------------------------------------------
	# TEST 2: Safety Gap Scaling During Normal Speed & Speed Boost (30.0 m/s)
	# ----------------------------------------------------
	print("\n--- TEST 2: Safety Gap Scaling (Normal vs Speed Boost) ---")
	var gap_beginner = main_world.compute_min_safe_gap(12.5, 0.0)
	var gap_expert = main_world.compute_min_safe_gap(25.0, 1.0)
	var gap_boost_start = main_world.compute_min_safe_gap(30.0, 0.0)
	var gap_boost_expert = main_world.compute_min_safe_gap(30.0, 1.0)
	print("Min gaps: Beginner(12.5)=%.2fm | Expert(25.0)=%.2fm | Boost@Beginner(30.0)=%.2fm | Boost@Expert(30.0)=%.2fm" % [gap_beginner, gap_expert, gap_boost_start, gap_boost_expert])

	if gap_boost_expert <= gap_expert or gap_boost_start <= gap_beginner:
		print("FAIL: Safety gap did not expand for Speed Boost!")
		get_tree().quit(1)
		return

	# Check effective safety speed during boost transition
	player.total_distance = 100.0
	player.forward_speed = 13.0
	player.speed_boost_time_left = 5.0
	var eff_spd_entering = player.get_effective_safety_speed()
	if eff_spd_entering < 30.0:
		print("FAIL: Effective safety speed did not anticipate Speed Boost target (got %.2f)!" % eff_spd_entering)
		get_tree().quit(1)
		return

	# Check effective safety speed when boost just ended (forward_speed still ~28 m/s)
	player.speed_boost_time_left = 0.0
	player.forward_speed = 28.0
	var eff_spd_exiting = player.get_effective_safety_speed()
	if eff_spd_exiting < 28.0:
		print("FAIL: Effective safety speed dropped too early during boost deceleration (got %.2f)!" % eff_spd_exiting)
		get_tree().quit(1)
		return
	print("PASS: Safety gap accurately expands for Speed Boost entry, active boost, and deceleration.")

	# ----------------------------------------------------
	# TEST 3: Overhead Barrier Slide Clearance Verification
	# ----------------------------------------------------
	print("\n--- TEST 3: Overhead Barrier Slide Clearance ---")
	var test_chunk = main_world.active_chunks[30]
	test_chunk.apply_pattern({"id": "TEST_OH", "lanes": ["empty", "high", "empty"], "coin_lane": 0, "coin_y": 0.4, "coin_type": "coin"})
	var oh_node = test_chunk.overhead_obstacles[0]
	var oh_col: CollisionShape3D = null
	for c in oh_node.get_children():
		if c is CollisionShape3D:
			oh_col = c
			break
	if not oh_col or not (oh_col.shape is BoxShape3D):
		print("FAIL: Overhead barrier collision shape missing!")
		get_tree().quit(1)
		return
	var oh_bottom_y = oh_col.position.y - (oh_col.shape.size.y * 0.5)
	var standing_top_y = player.original_capsule_height
	var sliding_top_y = player.slide_capsule_height
	var clearance = oh_bottom_y - sliding_top_y
	print("Overhead bottom: %.2fm | Standing top: %.2fm | Sliding top: %.2fm | Slide clearance: %.2fm" % [oh_bottom_y, standing_top_y, sliding_top_y, clearance])
	if oh_bottom_y >= standing_top_y:
		print("FAIL: Overhead barrier is too high to hit standing player!")
		get_tree().quit(1)
		return
	if clearance < 0.20:
		print("FAIL: Insufficient slide clearance under overhead barrier (%.2fm < 0.20m)!" % clearance)
		get_tree().quit(1)
		return
	print("PASS: Overhead barrier blocks standing player and gives %.2fm safe clearance when sliding." % clearance)

	# ----------------------------------------------------
	# TEST 4: Long Run Simulation (5000m) Zero-Allocation Pooling
	# ----------------------------------------------------
	print("\n--- TEST 4: Long Run Simulation (5000m) Zero Leaks ---")
	var initial_chunks = main_world.active_chunks.size()
	var initial_children = main_world.get_child_count()
	for m in range(0, 5000, 1):
		player.position.z = -float(m)
		player.total_distance = float(m)
		main_world._process(0.05)
	if main_world.active_chunks.size() != initial_chunks or main_world.get_child_count() != initial_children:
		print("FAIL: Node/chunk leak over 5000m! chunks=%d (was %d), children=%d (was %d)" % [main_world.active_chunks.size(), initial_chunks, main_world.get_child_count(), initial_children])
		get_tree().quit(1)
		return
	print("PASS: 5000m long run completed with ZERO node allocation/leaks (chunks=%d, children=%d)." % [main_world.active_chunks.size(), main_world.get_child_count()])

	# ----------------------------------------------------
	# TEST 5: Sequential Multi-Action Survivability & Live Physics Traversal
	# ----------------------------------------------------
	print("\n--- TEST 5: Sequential Multi-Action Survivability & Live Physics ---")
	# Verify is_pattern_survivable rejects impossible transitions and 3-car blocks
	if main_world.is_pattern_survivable(["car", "car", "car"], 0, 30.0, 20.0):
		print("FAIL: is_pattern_survivable accepted 3-car blockade!")
		get_tree().quit(1)
		return
	if main_world.is_pattern_survivable(["car", "car", "empty"], -1, 10.0, 25.0):
		print("FAIL: is_pattern_survivable accepted impossible 2-lane dash in 0.40s!")
		get_tree().quit(1)
		return

	# Live sequential physics traversal: reset cleanly, then traverse lane change + jump + slide
	ui.restart_game()
	await get_tree().process_frame
	var dt = 1.0 / 60.0
	for _i in range(15):
		main_world._process(dt)
		player._physics_process(dt)

	# Place two sequential patterns on flat-checked chunks ahead of player
	var p_z = player.position.z
	var c1 = main_world.get_nearest_chunk_to(p_z - 12.0)
	var c2 = main_world.get_nearest_chunk_to(p_z - 36.0)
	if c1 and c2:
		c1.apply_pattern({"id": "SEQ1", "lanes": ["car", "low", "high"], "coin_lane": 0, "coin_y": 2.0, "coin_type": "coin"})
		c2.apply_pattern({"id": "SEQ2", "lanes": ["high", "car", "empty"], "coin_lane": -1, "coin_y": 0.4, "coin_type": "coin"})

	# Step forward: jump over c1 low obstacle in lane 0, then steer left to -1 and slide under c2 high obstacle
	var jumped_c1 = false
	var steered_c2 = false
	var slid_c2 = false
	for _f in range(180):
		main_world._process(dt)
		player._physics_process(dt)
		var d_to_c1 = player.position.z - c1.position.z
		var d_to_c2 = player.position.z - c2.position.z
		if not jumped_c1 and d_to_c1 <= 5.0 and d_to_c1 > 0.0:
			jumped_c1 = player.jump()
		if not steered_c2 and player.position.z < c1.position.z - 2.0 and not player.is_jumping:
			steered_c2 = player.change_lane(-1)
		if not slid_c2 and d_to_c2 <= 5.0 and d_to_c2 > 0.0 and not player.is_jumping:
			slid_c2 = player.slide()
		if player.is_dead:
			print("FAIL: Player died during survivable sequential multi-action traversal!")
			get_tree().quit(1)
			return
	if not jumped_c1 or not steered_c2 or not slid_c2:
		print("FAIL: Multi-action sequence incomplete (jump=%s, steer=%s, slide=%s)" % [str(jumped_c1), str(steered_c2), str(slid_c2)])
		get_tree().quit(1)
		return
	print("PASS: Live sequential multi-action traversal (Jump -> Lane Change -> Slide) completed alive.")

	# ----------------------------------------------------
	# TEST 6: Speed Boost Pre-generated Far-Chunk Re-evaluation & Magnet Resource
	# ----------------------------------------------------
	print("\n--- TEST 6: Speed Boost Far-Chunk Re-evaluation & Magnet Export Check ---")
	ui.restart_game()
	await get_tree().process_frame
	var pz = player.position.z
	var near_chunk = main_world.get_nearest_chunk_to(pz - 15.0)
	var far_chunk = main_world.get_nearest_chunk_to(pz - 42.0)
	if near_chunk and far_chunk:
		near_chunk.apply_pattern({"id": "NEAR", "lanes": ["low", "empty", "empty"], "coin_lane": -99, "coin_y": 0.5, "coin_type": ""})
		far_chunk.apply_pattern({"id": "FAR", "lanes": ["empty", "low", "empty"], "coin_lane": -99, "coin_y": 0.5, "coin_type": ""})
		# Activate Speed Boost and step 1 frame
		player.speed_boost_time_left = 8.0
		main_world._process(dt)
		if not near_chunk.has_active_obstacles():
			print("FAIL: Near chunk obstacle (<40m) was hidden/modified during Speed Boost!")
			get_tree().quit(1)
			return
		if far_chunk.has_active_obstacles():
			print("FAIL: Far chunk obstacle (>=40m) with unsafe 27m gap was not cleared for 30m/s Speed Boost!")
			get_tree().quit(1)
			return
	var city_chunk_script = load("res://Scripts/CityChunk.gd")
	if not ResourceLoader.exists("res://Assets/UI/magnet.png") or city_chunk_script.shared_magnet_tex == null:
		print("FAIL: magnet.png resource or preloaded shared_magnet_tex missing!")
		get_tree().quit(1)
		return
	print("PASS: Near obstacles preserved (<40m), unsafe far obstacles (>=40m) re-evaluated, and magnet.png preloaded cleanly.")

	print("\n=== ALL PATTERN SURVIVABILITY & SAFETY GAP TESTS PASSED! ===")
	get_tree().quit(0)
