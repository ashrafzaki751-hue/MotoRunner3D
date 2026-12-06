extends Node

func _ready():
	seed(12345)
	print("=== BEGIN GAME LOOP, GAME OVER & REPLAY INTEGRATION TEST ===")
	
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
	var ui = main_world.get_node_or_null("UI")
	if not player or not ui:
		print("FAIL: Player or UI node not found!")
		get_tree().quit(1)
		return

	# Helper to step both world and player in lockstep
	var step = func(frames: int):
		for f in range(frames):
			main_world._process(0.0166)
			player._physics_process(0.0166)

	var global = get_node_or_null("/root/Global")
	if not global:
		print("FAIL: Global node not found!")
		get_tree().quit(1)
		return

	# ----------------------------------------------------
	# TEST 1: Clean Game Start
	# ----------------------------------------------------
	print("\n--- TEST 1: Clean Game Start ---")
	ui._on_play_pressed()
	await get_tree().physics_frame
	step.call(20)
	
	if ui.current_state != ui.GameState.PLAYING:
		print("FAIL: UI current_state is not PLAYING!")
		get_tree().quit(1)
		return
	if get_tree().paused:
		print("FAIL: Game is paused after play pressed!")
		get_tree().quit(1)
		return
	if player.forward_speed < 12.0 or player.forward_speed > 13.0:
		print("FAIL: Initial player speed is not ~12.5! speed = %.2f" % player.forward_speed)
		get_tree().quit(1)
		return
	print("PASS: Game started cleanly: state = PLAYING, paused = false, speed = %.2f" % player.forward_speed)

	# ----------------------------------------------------
	# TEST 2: Player Death, Single Game Over & Movement Stop
	# ----------------------------------------------------
	print("\n--- TEST 2: Player Death, Single Game Over & Movement Stop ---")
	# Advance player to accrue score and distance
	step.call(30)
	var pre_death_dist = player.total_distance
	var pre_death_score = player.score
	print("Accrued pre-death: distance = %.2f, score = %d" % [pre_death_dist, pre_death_score])
	if pre_death_dist <= 0.0 or pre_death_score <= 0:
		print("FAIL: Player did not accrue distance or score during run!")
		get_tree().quit(1)
		return
		
	# Trigger death
	player.die()
	
	if not player.is_dead:
		print("FAIL: player.is_dead is not true after die()!")
		get_tree().quit(1)
		return
	if player.forward_speed != 0.0 or player.velocity != Vector3.ZERO:
		print("FAIL: Player motion did not stop on death! speed = %.2f, vel = %s" % [player.forward_speed, str(player.velocity)])
		get_tree().quit(1)
		return
	if ui.current_state != ui.GameState.GAME_OVER:
		print("FAIL: UI state is not GAME_OVER after death!")
		get_tree().quit(1)
		return
	if not ui.game_over_screen.visible:
		print("FAIL: game_over_screen is not visible!")
		get_tree().quit(1)
		return
	if not ui.final_score_label or not ui.final_score_label.text.contains(str(pre_death_score)):
		print("FAIL: final_score_label does not show correct score! label = %s, expected = %d" % [str(ui.final_score_label.text if ui.final_score_label else "null"), pre_death_score])
		get_tree().quit(1)
		return
		
	# Attempt duplicate die() and trigger_game_over() calls
	player.die()
	ui.trigger_game_over(pre_death_score)
	if ui.current_state != ui.GameState.GAME_OVER:
		print("FAIL: State corrupted by duplicate die calls!")
		get_tree().quit(1)
		return
		
	# Advance 5 frames while dead and ensure player position does not change
	var pos_before = player.position
	step.call(5)
	if player.position != pos_before:
		print("FAIL: Dead player moved during physics process!")
		get_tree().quit(1)
		return
	print("PASS: Death handled cleanly: is_dead = true, motion stopped, Game Over screen shown once with score = %d." % pre_death_score)

	# ----------------------------------------------------
	# TEST 3: PLAY AGAIN - Full Reset of Round, Distance, Speed, Coins & Systems
	# ----------------------------------------------------
	print("\n--- TEST 3: PLAY AGAIN Full Reset ---")
	global.total_coins = 150
	player.coins = 7 # Session coins
	player.change_lane(1) # Player in right lane
	player.jump() # Jumping state
	player.speed_boost_time_left = 5.0
	player.magnet_time_left = 4.0
	
	# Trigger PLAY AGAIN
	ui.restart_game()
	
	if ui.current_state != ui.GameState.PLAYING:
		print("FAIL: UI state is not PLAYING after restart_game()!")
		get_tree().quit(1)
		return
	if ui.game_over_screen.visible:
		print("FAIL: game_over_screen remains visible after restart!")
		get_tree().quit(1)
		return
	if player.is_dead:
		print("FAIL: player.is_dead remained true after restart!")
		get_tree().quit(1)
		return
	if player.total_distance != 0.0 or player.score != 0:
		print("FAIL: total_distance (%.2f) or score (%d) not reset to 0!" % [player.total_distance, player.score])
		get_tree().quit(1)
		return
	if player.coins != 0:
		print("FAIL: Session coins (%d) not reset to 0!" % player.coins)
		get_tree().quit(1)
		return
	if global.total_coins != 150:
		print("FAIL: Lifetime Global.total_coins (%d) was corrupted (expected 150)!" % global.total_coins)
		get_tree().quit(1)
		return
	if player.forward_speed != 12.5:
		print("FAIL: Base speed was not reset to 12.5! speed = %.2f" % player.forward_speed)
		get_tree().quit(1)
		return
	if player.target_lane != 0 or player.current_lane_offset != 0.0:
		print("FAIL: Lane not reset to 0! target_lane = %d, offset = %.2f" % [player.target_lane, player.current_lane_offset])
		get_tree().quit(1)
		return
	if player.is_jumping or player.is_sliding:
		print("FAIL: Jump or slide states not reset! jump = %s, slide = %s" % [str(player.is_jumping), str(player.is_sliding)])
		get_tree().quit(1)
		return
	if player.speed_boost_time_left != 0.0 or player.magnet_time_left != 0.0:
		print("FAIL: Timers from previous round were not cleared!")
		get_tree().quit(1)
		return
	var col = player.get_node("CollisionShape3D")
	if not is_equal_approx(col.shape.height, 1.8) or not is_equal_approx(col.position.y, 0.9):
		print("FAIL: Collision shape not restored to standing height (1.8m at 0.9m)!")
		get_tree().quit(1)
		return
	print("PASS: PLAY AGAIN fully reset round: distance=0, score=0, coins=0, speed=12.5, lane=0, lifetime coins preserved (150).")

	# ----------------------------------------------------
	# TEST 4: 10 Consecutive PLAY AGAIN Cycles (Zero Node Leaks / Accumulation)
	# ----------------------------------------------------
	print("\n--- TEST 4: 10 Consecutive PLAY AGAIN Cycles (Zero Leaks) ---")
	var initial_child_count = main_world.get_child_count()
	var initial_chunks_count = main_world.active_chunks.size()
	print("Initial MainWorld children: %d | Active chunks: %d" % [initial_child_count, initial_chunks_count])
	
	for cycle in range(10):
		step.call(15)
		player.die()
		ui.restart_game()
		
	var final_child_count = main_world.get_child_count()
	var final_chunks_count = main_world.active_chunks.size()
	print("Post 10-cycles MainWorld children: %d | Active chunks: %d" % [final_child_count, final_chunks_count])
	
	if final_child_count != initial_child_count:
		print("FAIL: Node accumulation detected! Child count grew from %d to %d" % [initial_child_count, final_child_count])
		get_tree().quit(1)
		return
	if final_chunks_count != initial_chunks_count:
		print("FAIL: Chunks pool leaked! Count changed from %d to %d" % [initial_chunks_count, final_chunks_count])
		get_tree().quit(1)
		return
	if player.is_dead or player.score != 0 or player.coins != 0:
		print("FAIL: Player state inconsistent after 10 cycles!")
		get_tree().quit(1)
		return
	print("PASS: 10 consecutive PLAY AGAIN executions completed with ZERO node accumulation or memory leaks.")

	# ----------------------------------------------------
	# TEST 5: Return to MAIN MENU & Launch Game
	# ----------------------------------------------------
	print("\n--- TEST 5: Return to MAIN MENU & Launch Game ---")
	ui.return_to_main_menu()
	
	if ui.current_state != ui.GameState.START:
		print("FAIL: UI state is not START after return_to_main_menu()!")
		get_tree().quit(1)
		return
	if not ui.start_screen.visible:
		print("FAIL: start_screen is not visible!")
		get_tree().quit(1)
		return
	if not get_tree().paused:
		print("FAIL: Game is not paused on Main Menu!")
		get_tree().quit(1)
		return
		
	# Launch game from Main Menu
	ui._on_play_pressed()
	if ui.current_state != ui.GameState.PLAYING:
		print("FAIL: UI state did not transition to PLAYING from Main Menu!")
		get_tree().quit(1)
		return
	if ui.start_screen.visible:
		print("FAIL: start_screen remained visible after pressing PLAY!")
		get_tree().quit(1)
		return
	if get_tree().paused:
		print("FAIL: Game is paused after pressing PLAY from Main Menu!")
		get_tree().quit(1)
		return
	print("PASS: Main Menu navigation and game launch verified.")

	# ----------------------------------------------------
	# TEST 6: Store Navigation & Coins Persistence
	# ----------------------------------------------------
	print("\n--- TEST 6: Store Navigation & Coins Persistence ---")
	global.total_coins = 500
	ui._open_store()
	
	if not ui.store_screen.visible:
		print("FAIL: store_screen not visible after _open_store()!")
		get_tree().quit(1)
		return
	if not ui.store_total_coins_lbl.text.contains("500"):
		print("FAIL: Store coin label does not reflect lifetime coins (500)! label = %s" % ui.store_total_coins_lbl.text)
		get_tree().quit(1)
		return
	ui._close_store()
	if ui.store_screen.visible:
		print("FAIL: store_screen remained visible after _close_store()!")
		get_tree().quit(1)
		return
	print("PASS: Store correctly reflects lifetime coins (500) and closes cleanly.")

	print("\n=== ALL GAME LOOP, GAME OVER & REPLAY TESTS PASSED SUCCESSFULLY! ===")
	get_tree().quit(0)
