extends Node

func _ready():
	print("=== BEGIN SHOP NAVIGATION TEST ===")
	var main_world_scene = load("res://main_world.tscn")
	if not main_world_scene:
		print("ERROR: Failed to load main_world.tscn")
		get_tree().quit(1)
		return
		
	var main_world = main_world_scene.instantiate()
	main_world.name = "MainWorld"
	add_child(main_world)
	
	await get_tree().create_timer(0.5).timeout
	
	var ui = main_world.get_node_or_null("UI")
	if not ui:
		print("ERROR: UI not found in MainWorld")
		get_tree().quit(1)
		return
		
	print("Found UI. Opening heroes store...")
	ui._on_heroes_pressed()
	await get_tree().create_timer(0.3).timeout
	
	if not ui.store_screen.visible:
		print("ERROR: store_screen is not visible")
		get_tree().quit(1)
		return
		
	print("store_screen is visible. Testing all 18 characters...")
	var total_chars = ui.hero_paths.size()
	print("Total characters in store: ", total_chars)
	
	var passed = 0
	for i in range(total_chars):
		var hero_path = ui.hero_paths[i]
		var hero_name = hero_path.get_file().get_basename().to_upper()
		ui._select_hero_card(i)
		await get_tree().create_timer(0.15).timeout
		
		var card = ui.card_nodes[i]
		var has_svc = (ui.store_svc.get_parent() == card)
		var hero_child_count = ui.store_hero_anchor.get_child_count()
		var char_rotating = (ui.store_character == ui.store_hero_anchor)
		var is_selected_idx = (ui.current_hero_idx == i)
		var global = get_node_or_null("/root/Global")
		var global_path_ok = (global != null and global.selected_hero_path == hero_path)
		
		if has_svc and hero_child_count == 1 and char_rotating and is_selected_idx and global_path_ok:
			passed += 1
			var mem_mb = OS.get_static_memory_usage() / (1024.0 * 1024.0)
			print("PASS [%02d/%02d]: %s | Model loaded: OK | Reusable Viewport attached: OK | Memory: %.2f MB" % [i + 1, total_chars, hero_name, mem_mb])
		else:
			print("FAIL [%02d/%02d]: %s | svc_parent=%s, children=%d, rotating=%s, idx=%s, path=%s" % [i + 1, total_chars, hero_name, has_svc, hero_child_count, char_rotating, is_selected_idx, global_path_ok])
			
	print("=== TEST RESULTS: %d/%d PASSED ===" % [passed, total_chars])
	if passed == total_chars:
		print("ALL 18 CHARACTERS SUCCESSFULLY VERIFIED ON DEMAND!")
		get_tree().quit(0)
	else:
		print("TEST FAILED")
		get_tree().quit(1)
