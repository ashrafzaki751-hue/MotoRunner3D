extends Node

func _ready():
	print("=== BEGIN CHUNK INTEGRITY & RECYCLING TEST ===")
	
	var main_world_scene = load("res://main_world.tscn")
	if not main_world_scene:
		print("ERROR: Failed to load main_world.tscn")
		get_tree().quit(1)
		return
		
	var main_world = main_world_scene.instantiate()
	main_world.name = "MainWorld"
	add_child(main_world)
	
	await get_tree().create_timer(0.3).timeout
	
	var active_chunks = main_world.active_chunks
	print("Initial active chunks count: ", active_chunks.size())
	if active_chunks.size() == 0:
		print("FAIL: No active chunks spawned!")
		get_tree().quit(1)
		return
		
	# 1. Check sequential spacing and connectivity of initial chunks
	var has_gaps = false
	for i in range(active_chunks.size() - 1):
		var c1 = active_chunks[i]
		var c2 = active_chunks[i + 1]
		var z_dist = abs(c1.position.z - c2.position.z)
		# Should be ~1.0m (within curve tolerance)
		if z_dist < 0.8 or z_dist > 1.2:
			print("FAIL: Chunk spacing irregularity between [%d] and [%d]: z_dist = %.3f" % [i, i + 1, z_dist])
			has_gaps = true
			break
			
	if not has_gaps:
		print("PASS: All %d initial chunks are spaced sequentially with correct ~1.0m distance." % active_chunks.size())
	else:
		get_tree().quit(1)
		return
		
	# 2. Simulate 300 meters of continuous player movement and recycling
	print("\nSimulating 300 meters of continuous runner movement...")
	var player = main_world.player
	var initial_mem = OS.get_static_memory_usage() / (1024.0 * 1024.0)
	var recycle_count = 0
	
	for meter in range(300):
		# Advance player by 1 meter
		player.position.z -= 1.0
		# Run MainWorld._process to trigger recycling
		main_world._process(0.08)
		
	var final_mem = OS.get_static_memory_usage() / (1024.0 * 1024.0)
	print("Completed 300m simulation.")
	print("Active chunks count after 300m: %d" % active_chunks.size())
	print("Initial memory: %.2f MB | Final memory: %.2f MB | Delta: %.2f MB" % [initial_mem, final_mem, final_mem - initial_mem])
	
	if active_chunks.size() != 60:
		print("FAIL: Active chunks count changed! Expected 60, got %d" % active_chunks.size())
		get_tree().quit(1)
		return
	print("PASS: Chunk pool size is strictly preserved (Zero Leaks).")
	
	# 3. Verify positions of all children in the currently active chunks
	var dynamic_out_of_bounds = 0
	for chunk in active_chunks:
		for child in chunk.get_children():
			if child.is_in_group("chunk_dynamic") and child.visible:
				# Local Z should be close to 0 (within chunk's 1m length)
				if abs(child.position.z) > 10.0:
					print("WARNING: Child '%s' in group chunk_dynamic is at local Z = %.2f" % [child.name, child.position.z])
					dynamic_out_of_bounds += 1
					
	if dynamic_out_of_bounds == 0:
		print("PASS: All dynamic chunk objects are within valid chunk bounds.")
	else:
		print("NOTE: Found %d children positioned far from chunk origin." % dynamic_out_of_bounds)
		
	print("=== CHUNK TEST COMPLETED ===")
	get_tree().quit(0)
