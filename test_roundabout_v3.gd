extends SceneTree

## Dedicated Roundabout verification test for Advanced Traffic System V3.
## Spawns BikeV2 near real District Hub Roundabout cell (6, 6), routes TrafficManagerV3 vehicles
## through the roundabout, and verifies entries, exits, island clearance, and zero collisions.

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var packed: PackedScene = load("res://CityV3_TrafficTest.tscn")
	if packed == null:
		printerr("FAIL: Could not load CityV3_TrafficTest.tscn")
		quit(1)
		return

	var scene := packed.instantiate()
	root.add_child(scene)

	for _i in range(4):
		await process_frame

	var bike: Node3D = scene.get_node("BikeV2")
	var traffic = scene.get_node("TrafficManagerV3")
	var streamer = scene.get_node("CityStreamerV2")
	var grid: CityGridData = streamer.grid_data

	var rb_cell := Vector2i(6, 6)
	var cell_obj := grid.get_cell(rb_cell.x, rb_cell.y)
	var rb_center := grid.cell_to_world_center(rb_cell.x, rb_cell.y)

	print("ROUNDABOUT_CELL=(%d,%d) FEATURE=%d ROAD_MASK=%d WORLD_CENTER=%s" % [
		rb_cell.x, rb_cell.y, cell_obj.feature, cell_obj.road_mask, str(rb_center)
	])

	# Position BikeV2 on the sidewalk/corner near the roundabout so 3x3 cells stream around (6,6)
	bike.global_position = rb_center + Vector3(24.0, 0.5, 24.0)
	streamer.update_streaming(bike.global_position, 9)

	# Route all 8 pooled vehicles into the roundabout from all 4 cardinal arms (N, S, E, W)
	var arms: Array[int] = [CityGridData.DIR_N, CityGridData.DIR_E, CityGridData.DIR_S, CityGridData.DIR_W]
	for i in range(traffic._pool.size()):
		var v = traffic._pool[i]
		var entry_dir: int = arms[i % arms.size()]
		var exit_dir: int = arms[(i + 1 + (i / 4)) % arms.size()]
		if exit_dir == entry_dir:
			exit_dir = traffic._opposite_dir(entry_dir)
		var wps: Array[Vector3] = traffic._build_cell_waypoints(cell_obj, entry_dir, exit_dir)
		# Stagger vehicles slightly along entry arm so they don't overlap at t=0
		if wps.size() > 1:
			var stagger := float(i / 4) * 14.0
			var dir_vec: Vector3 = (wps[1] - wps[0]).normalized()
			wps[0] = wps[0] - dir_vec * stagger
		v.assign_route(rb_cell, entry_dir, exit_dir, wps)

	var start_time := Time.get_ticks_msec() / 1000.0
	var fps_sum := 0.0
	var fps_count := 0
	var min_fps := 9999.0
	var island_collisions := 0
	var min_island_dist := 999.0
	var duration_sec := 30.0

	while true:
		await process_frame
		var t := (Time.get_ticks_msec() / 1000.0) - start_time
		if t >= duration_sec:
			break

		if t > 1.5:
			var fps := Engine.get_frames_per_second()
			if fps > 0.0:
				fps_sum += fps
				fps_count += 1
				min_fps = minf(min_fps, fps)

		for v in traffic._pool:
			var flat_d := Vector2(v.global_position.x - rb_center.x, v.global_position.z - rb_center.z).length()
			if v.current_cell == rb_cell:
				min_island_dist = minf(min_island_dist, flat_d)
				if flat_d < 6.4: # CylinderShape3D radius is 6.2m
					island_collisions += 1
			for s_i in range(v.get_slide_collision_count()):
				var col = v.get_slide_collision(s_i)
				if col and col.get_collider() and col.get_collider().name == "RoundaboutIslandCol":
					island_collisions += 1

	var rb_entries := 0
	var rb_exits := 0
	var car_cols := 0
	var ped_cols := 0
	for v in traffic._pool:
		rb_entries += v.roundabout_entries
		rb_exits += v.roundabout_exits
		car_cols += v.car_collision_count
		ped_cols += v.ped_collision_count

	var avg_fps := fps_sum / float(maxi(fps_count, 1))
	var ram_mb := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
	var vram_mb := float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / (1024.0 * 1024.0)

	print("=== ROUNDABOUT V3 TEST REPORT ===")
	print("ROUNDABOUT_ENTRIES=%d ROUNDABOUT_EXITS=%d" % [rb_entries, rb_exits])
	print("ISLAND_COLLISIONS=%d MIN_ISLAND_DIST=%.2fm" % [island_collisions, min_island_dist])
	print("CAR_COLLISIONS=%d PED_COLLISIONS=%d" % [car_cols, ped_cols])
	print("AVG_FPS=%.1f MIN_FPS=%.1f RAM_MB=%.2f VRAM_MB=%.2f" % [avg_fps, min_fps, ram_mb, vram_mb])

	var ok := true
	if rb_entries < 4 or rb_exits < 4:
		printerr("FAIL: Insufficient roundabout entries/exits (%d / %d)" % [rb_entries, rb_exits])
		ok = false
	if island_collisions > 0:
		printerr("FAIL: Vehicles hit roundabout island: %d" % island_collisions)
		ok = false
	if car_cols > 0 or ped_cols > 0:
		printerr("FAIL: Collisions detected (cars=%d, peds=%d)" % [car_cols, ped_cols])
		ok = false

	print("RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
