extends SceneTree

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var packed: PackedScene = load("res://Character_Integration_Test/Test_Hero_V3.tscn")
	var scene := packed.instantiate()
	root.add_child(scene)

	# Warmup 45 frames (excluded from steady-state FPS)
	for _i in range(45):
		await process_frame

	var hero: Node3D = scene.get_node("HeroV3")
	var bike: Node3D = scene.get_node("BikeV2")
	var bike_glb: Node3D = bike.get_node("BikePivot/bike")
	var state_ctrl = scene.get_node("HeroStateController")

	var hero_aabb := _get_world_aabb(hero.model_root)
	var bike_aabb := _get_world_aabb(bike_glb)

	# Save standing next to bike preview
	await _save_shot("res://Character_Integration_Test/Previews/hero_v3_standing_bike.png")

	var fps_samples: Array[float] = []
	var dc_samples: Array[float] = []
	var min_fps := 9999.0

	# Walk + Run + Jump
	hero.use_auto_input = true
	hero.auto_move_input = Vector2(0.0, -1.0)
	hero.auto_sprint = false
	for _i in range(35):
		await process_frame
		_sample(fps_samples, dc_samples)

	hero.auto_sprint = true
	hero.auto_jump = true
	for _i in range(50):
		await process_frame
		_sample(fps_samples, dc_samples)

	# Mount & Ride BikeV2
	hero.auto_move_input = Vector2.ZERO
	hero.auto_sprint = false
	hero.global_position = bike.global_position + Vector3(-1.55, 0.2, 0.0)
	for _i in range(6):
		await process_frame
	var mounted: bool = state_ctrl.try_mount()
	await process_frame
	await process_frame
	await _save_shot("res://Character_Integration_Test/Previews/hero_v3_riding_bike.png")

	bike.use_auto_input = true
	bike.auto_throttle = 1.0
	for _i in range(45):
		await process_frame
		_sample(fps_samples, dc_samples)
	var peak_kmh: float = bike.get_speed_kmh()
	bike.auto_throttle = 0.0
	bike.auto_brake = true
	for _i in range(80):
		await process_frame
		_sample(fps_samples, dc_samples)
		if bike.get_speed_kmh() < 2.0:
			break
	bike.auto_brake = false
	bike.use_auto_input = false
	var dismounted: bool = state_ctrl.try_dismount()
	await process_frame

	var avg_fps := 0.0
	for v in fps_samples:
		avg_fps += v
		min_fps = minf(min_fps, v)
	avg_fps /= float(maxi(fps_samples.size(), 1))
	var avg_dc := 0.0
	for d in dc_samples:
		avg_dc += d
	avg_dc /= float(maxi(dc_samples.size(), 1))

	var ram_mb := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
	var vram_mb := float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / (1024.0 * 1024.0)

	print("=== HERO V3 INTEGRATION TEST ===")
	print("BONES=%d ANIMS=%s" % [hero.get_bone_count(), str(hero.anims_played.keys())])
	print("HERO_HEIGHT=%.2fm BIKE_HEIGHT=%.2fm BIKE_LEN=%.2fm" % [hero_aabb.size.y, bike_aabb.size.y, bike_aabb.size.z])
	print("WALK_DIST=%.2fm JUMPS=%d MOUNTED=%s PEAK_KMH=%.1f DISMOUNTED=%s" % [
		hero.walk_distance, hero.jump_count, str(mounted), peak_kmh, str(dismounted)
	])
	print("STEADY_AVG_FPS=%.1f MIN_FPS=%.1f AVG_DRAW_CALLS=%.0f RAM_MB=%.2f VRAM_MB=%.2f" % [
		avg_fps, min_fps, avg_dc, ram_mb, vram_mb
	])
	quit(0)

func _sample(fps_arr: Array[float], dc_arr: Array[float]) -> void:
	var f := Engine.get_frames_per_second()
	if f > 0.0:
		fps_arr.append(f)
	dc_arr.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))

func _save_shot(res_path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if img:
		img.save_png(ProjectSettings.globalize_path(res_path))

func _get_world_aabb(node: Node3D) -> AABB:
	var out := AABB()
	var first := true
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and n.mesh:
			var a: AABB = n.global_transform * n.mesh.get_aabb()
			if first:
				out = a; first = false
			else:
				out = out.merge(a)
		for ch in n.get_children():
			stack.append(ch)
	return out
