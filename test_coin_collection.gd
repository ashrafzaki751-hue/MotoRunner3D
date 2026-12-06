extends Node

func _ready():
	print("=== BEGIN COIN COLLECTION AND COLLECTOR INTEGRITY TEST ===")
	
	var main_world_scene = load("res://main_world.tscn")
	if not main_world_scene:
		print("ERROR: Failed to load main_world.tscn")
		get_tree().quit(1)
		return
		
	var main_world = main_world_scene.instantiate()
	main_world.name = "MainWorld"
	add_child(main_world)
	
	await get_tree().create_timer(0.3).timeout
	
	var player = main_world.get_node_or_null("player")
	var ui = main_world.get_node_or_null("UI")
	if not player:
		print("ERROR: Player node not found!")
		get_tree().quit(1)
		return
		
	var get_collector_count = func() -> int:
		var count = 0
		for child in player.get_children():
			if child is Area3D and child.name.begins_with("Collector"):
				count += 1
		return count
		
	# STEP 1: Verify initial collector count
	var initial_collectors = get_collector_count.call()
	print("TEST 1: Initial collector count on player: %d" % initial_collectors)
	if initial_collectors != 1:
		print("FAIL: Expected 1 collector, found %d" % initial_collectors)
		get_tree().quit(1)
		return
	print("PASS: Exactly 1 collector exists initially.")
	
	# STEP 2: Call load_selected_hero() 5 times consecutively
	print("TEST 2: Calling load_selected_hero() 5 times...")
	for k in range(5):
		player.load_selected_hero()
	var collectors_after_reloads = get_collector_count.call()
	print("Collector count after 5 reloads: %d" % collectors_after_reloads)
	if collectors_after_reloads != 1:
		print("FAIL: Multiple collectors spawned! Count = %d" % collectors_after_reloads)
		get_tree().quit(1)
		return
	print("PASS: Exactly 1 collector remains after multiple load_selected_hero() calls.")
	
	# STEP 3: Simulate pressing PLAY multiple times via UI
	print("TEST 3: Simulating pressing PLAY 5 times in UI...")
	if ui and ui.has_method("_on_play_pressed"):
		for k in range(5):
			ui._on_play_pressed()
	var collectors_after_play = get_collector_count.call()
	print("Collector count after pressing PLAY 5 times: %d" % collectors_after_play)
	if collectors_after_play != 1:
		print("FAIL: Collectors multiplied on PLAY! Count = %d" % collectors_after_play)
		get_tree().quit(1)
		return
	print("PASS: Exactly 1 collector remains after pressing PLAY repeatedly.")

	# STEP 4: Test single coin collection
	print("TEST 4: Creating a test coin...")
	var coin_script = load("res://Scripts/Collectible.gd")
	var test_coin = Area3D.new()
	test_coin.name = "TestCoin1"
	test_coin.set_script(coin_script)
	test_coin.add_to_group("coins")
	var col_shape = CollisionShape3D.new()
	var sphere = SphereShape3D.new()
	sphere.radius = 0.5
	col_shape.shape = sphere
	test_coin.add_child(col_shape)
	main_world.add_child(test_coin)
	
	var initial_coins = player.coins
	print("Coins before collection: %d" % initial_coins)
	
	# Trigger collection via collector
	player._on_collector_area_entered(test_coin)
	print("Coins after first collection event: %d" % player.coins)
	if player.coins != initial_coins + 1:
		print("FAIL: Expected coins to increase by 1, but got %d" % (player.coins - initial_coins))
		get_tree().quit(1)
		return
	if not test_coin.is_collected:
		print("FAIL: test_coin.is_collected is FALSE after collection!")
		get_tree().quit(1)
		return
	print("PASS: Coin collected successfully and marked is_collected = true.")

	# STEP 5: Test duplicate collision protection in the same frame
	print("TEST 5: Attempting duplicate collection events on the same coin...")
	for duplicate_call in range(5):
		player._on_collector_area_entered(test_coin)
	print("Coins after 5 duplicate collection attempts: %d" % player.coins)
	if player.coins != initial_coins + 1:
		print("FAIL: Duplicate collection allowed! Coins increased to %d" % player.coins)
		get_tree().quit(1)
		return
	print("PASS: Duplicate collection blocked completely! Coin count remained unchanged.")

	# STEP 6: Test recycling / resetting collectible
	print("TEST 6: Testing reset_collectible() on the coin...")
	test_coin.reset_collectible()
	if test_coin.is_collected:
		print("FAIL: reset_collectible() did not clear is_collected flag!")
		get_tree().quit(1)
		return
	if not test_coin.visible:
		print("FAIL: reset_collectible() did not make the coin visible!")
		get_tree().quit(1)
		return
	player._on_collector_area_entered(test_coin)
	print("Coins after collecting recycled coin: %d" % player.coins)
	if player.coins != initial_coins + 2:
		print("FAIL: Recycled coin could not be collected! Coins = %d" % player.coins)
		get_tree().quit(1)
		return
	print("PASS: Recycled coin collected properly exactly once.")

	# Cleanup test coin
	test_coin.queue_free()

	print("=== ALL COIN COLLECTION TESTS PASSED SUCCESSFULLY! ===")
	get_tree().quit(0)
