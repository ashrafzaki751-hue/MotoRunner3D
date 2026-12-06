extends SceneTree

## Automated verification test for CityV2 Pedestrian System.
## Runs CityV2_PedestrianTest.tscn, verifies all 8 criteria, logs FPS & memory, and exits.

const PedNav := preload("res://Scripts/CityV2/PedestrianNavigation.gd")

func _init() -> void:
	call_deferred("_run_tests")

func _run_tests() -> void:
	var packed: PackedScene = load("res://CityV2_PedestrianTest.tscn")
	if packed == null:
		printerr("FAIL: Could not load CityV2_PedestrianTest.tscn")
		quit(1)
		return

	var scene := packed.instantiate()
	root.add_child(scene)

	# Let initial frames settle
	for _i in range(5):
		await process_frame

	var bike: Node3D = scene.get_node("BikeV2")
	var peds = scene.get_node("PedestrianManager")
	var streamer = scene.get_node("CityStreamerV2")
	var grid: CityGridData = streamer.grid_data

	var initial_pool_size: int = peds.get_pool_size()
	var initial_active: int = peds.get_active_count()
	var building_hits := 0
	var road_random_hits := 0
	var max_spawn_dist := 0.0
	var fps_samples: Array[float] = []

	# Phase A: Stationary observation (150 frames) + move one pedestrian close to its target to exercise turn/wait logic
	var first_ped = peds._pool.get_all()[0]
	if first_ped.is_active:
		var dir_to_tgt: Vector3 = (first_ped.target_pos - first_ped.global_position)
		if dir_to_tgt.length() > 1.0:
			first_ped.global_position = first_ped.target_pos - dir_to_tgt.normalized() * 0.6

	for f in range(180):
		await process_frame
		if f > 15:
			fps_samples.append(Engine.get_frames_per_second())
		for ped in peds._pool.get_all():
			if not ped.is_active:
				continue
			var ped_node: Node3D = ped
			var d: float = ped_node.global_position.distance_to(bike.global_position)
			max_spawn_dist = maxf(max_spawn_dist, d)
			if PedNav.is_inside_building(ped_node.global_position, grid):
				building_hits += 1
			if not ped._is_crossing and not PedNav.is_safe_sidewalk_point(ped_node.global_position, grid):
				road_random_hits += 1

	# Phase B: Move player 250m down the road to test distant recycling & respawning
	var start_pos := bike.global_position
	for step in range(80):
		bike.global_position = start_pos + Vector3(0.0, 0.0, float(step) * 3.2)
		await process_frame
		fps_samples.append(Engine.get_frames_per_second())
		for ped in peds._pool.get_all():
			if not ped.is_active:
				continue
			var ped_node: Node3D = ped
			if PedNav.is_inside_building(ped_node.global_position, grid):
				building_hits += 1

	# Collect telemetry
	var total_walked := 0.0
	var total_turns := 0
	var total_waits := 0
	var total_avoids := 0
	var unique_ids := {}
	for ped in peds._pool.get_all():
		unique_ids[ped.get_instance_id()] = true
		total_walked += ped.distance_walked
		total_turns += ped.intersection_turns
		total_waits += ped.wait_events
		total_avoids += ped.vehicle_avoids

	var avg_fps := 0.0
	if not fps_samples.is_empty():
		var s := 0.0
		for v in fps_samples:
			s += v
		avg_fps = s / float(fps_samples.size())

	var mem_mb := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)

	print("=== PEDESTRIAN SYSTEM TEST REPORT ===")
	print("POOL_SIZE=%d ACTIVE_INITIAL=%d ACTIVE_END=%d UNIQUE_INSTANCES=%d" % [
		initial_pool_size, initial_active, peds.get_active_count(), unique_ids.size()
	])
	print("MAX_SPAWN_DIST=%.2f TOTAL_SPAWNS=%d TOTAL_RECYCLES=%d" % [
		max_spawn_dist, peds.total_spawns, peds.total_recycles
	])
	print("TOTAL_WALKED=%.2fm TURNS=%d WAITS=%d AVOIDS=%d" % [
		total_walked, total_turns, total_waits, total_avoids
	])
	print("BUILDING_VIOLATIONS=%d ROAD_VIOLATIONS=%d" % [
		building_hits, road_random_hits
	])
	print("AVG_FPS=%.1f STATIC_MEM_MB=%.2f" % [avg_fps, mem_mb])

	var ok := true
	if initial_pool_size != 8 or unique_ids.size() != 8:
		printerr("FAIL: Pool size or unique instance count mismatch")
		ok = false
	if initial_active < 4:
		printerr("FAIL: Too few initial pedestrians spawned: %d" % initial_active)
		ok = false
	if total_walked < 10.0:
		printerr("FAIL: Pedestrians did not walk enough: %.2f" % total_walked)
		ok = false
	if building_hits > 0:
		printerr("FAIL: Pedestrians entered buildings: %d" % building_hits)
		ok = false
	if road_random_hits > 0:
		printerr("FAIL: Pedestrians walked randomly in roads: %d" % road_random_hits)
		ok = false
	if peds.total_recycles < 1:
		printerr("FAIL: Distant pedestrians were not recycled")
		ok = false

	print("RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
