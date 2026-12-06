extends SceneTree

## Automated end-to-end verification for CityV3_HeroTest.tscn:
## Tests dimensions, repeated jumps (anticipation -> airborne -> landing), Walk/Run,
## Mount, Riding pose, High-speed dismount block, Safe dismount, Camera/SpringArm, FPS/RAM/VRAM,
## and captures local screenshots for visual inspection.

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	DirAccess.make_dir_recursive_absolute("D:/سباق دراجات/moto-runner-3d-mobile-test/TestScreenshots")

	var packed: PackedScene = load("res://CityV3_HeroTest.tscn")
	if packed == null:
		printerr("FAIL: Could not load CityV3_HeroTest.tscn")
		quit(1)
		return

	var scene := packed.instantiate()
	root.add_child(scene)

	for _i in range(12):
		await process_frame

	var hero: Node3D = scene.get_node("HeroV3")
	var bike: Node3D = scene.get_node("BikeV2")
	var bike_glb: Node3D = bike.get_node("BikePivot/bike")
	var state_ctrl = scene.get_node("HeroStateController")

	var fps_samples: Array[float] = []
	var min_fps := 9999.0

	var hero_aabb := _get_world_aabb(hero.model_root)
	var bike_aabb := _get_world_aabb(bike_glb)

	# Screenshot 1: Hero standing next to full-scale motorcycle
	await _save_shot("D:/سباق دراجات/moto-runner-3d-mobile-test/TestScreenshots/hero_standing_next_to_bike.png")

	var bones: int = hero.get_bone_count()
	var idle_ok: bool = (hero.get_current_anim() == "Idle") and hero.camera.current and not bike.chase_cam.current
	var spring_ok: bool = hero.spring_arm != null and hero.spring_arm.spring_length >= 3.0

	# 1. Walk forward
	hero.use_auto_input = true
	hero.auto_move_input = Vector2(0.0, -1.0)
	hero.auto_sprint = false
	for _i in range(35):
		await process_frame
		_sample_fps(fps_samples)
	var walk_ok: bool = hero.anims_played.has("Walk") and hero.walk_distance > 1.0

	# 2. Run + 3 Repeated Jumps
	hero.auto_sprint = true
	var max_y: float = hero.global_position.y
	var shot_jump := false
	for j in range(3):
		hero.auto_jump = true
		for f in range(55):
			await process_frame
			max_y = maxf(max_y, hero.global_position.y)
			_sample_fps(fps_samples)
			if j == 0 and f == 12 and not shot_jump:
				shot_jump = true
				await _save_shot("D:/سباق دراجات/moto-runner-3d-mobile-test/TestScreenshots/hero_jumping_airborne.png")
		# Wait briefly on floor between jumps
		for _w in range(12):
			await process_frame
			_sample_fps(fps_samples)

	var run_ok: bool = hero.anims_played.has("Run")
	var jump_ok: bool = hero.jump_count == 3 and hero.landing_count >= 3 and max_y > 0.60 and hero.is_on_floor()

	# 3. Move next to BikeV2 and Mount
	hero.auto_move_input = Vector2.ZERO
	hero.auto_sprint = false
	hero.global_position = bike.global_position + Vector3(-1.55, 0.2, 0.0)
	for _i in range(10):
		await process_frame
	var mounted: bool = state_ctrl.try_mount()
	await process_frame
	await process_frame
	var mount_cam_ok: bool = (state_ctrl.get_state_name() == "ON_BIKE") and bike.chase_cam.current and not hero.camera.current

	# Screenshot 3: Hero riding motorcycle
	await _save_shot("D:/سباق دراجات/moto-runner-3d-mobile-test/TestScreenshots/hero_riding_bike.png")

	# 4. Drive BikeV2 at high speed & verify high-speed dismount is blocked
	bike.use_auto_input = true
	bike.auto_throttle = 1.0
	for _i in range(60):
		await process_frame
		_sample_fps(fps_samples)
	var peak_bike_kmh: float = bike.get_speed_kmh()
	var dismount_blocked_at_speed: bool = not state_ctrl.try_dismount() and state_ctrl.high_speed_blocked_count >= 1

	# 5. Brake to stop and perform safe dismount
	bike.auto_throttle = 0.0
	bike.auto_brake = true
	for _i in range(90):
		await process_frame
		_sample_fps(fps_samples)
		if bike.get_speed_kmh() < 2.0:
			break
	bike.auto_brake = false
	bike.use_auto_input = false
	var dismounted: bool = state_ctrl.try_dismount()
	await process_frame
	var dismount_cam_ok: bool = (state_ctrl.get_state_name() == "ON_FOOT") and hero.camera.current and not bike.chase_cam.current
	var safe_side_dist: float = hero.global_position.distance_to(bike.global_position)

	# 6. Walk after dismount
	hero.auto_move_input = Vector2(0.0, -1.0)
	for _i in range(30):
		await process_frame
		_sample_fps(fps_samples)
	hero.use_auto_input = false

	var avg_fps := 0.0
	if not fps_samples.is_empty():
		var s := 0.0
		for v in fps_samples:
			s += v
			min_fps = minf(min_fps, v)
		avg_fps = s / float(fps_samples.size())

	var ram_mb := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
	var vram_mb := float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / (1024.0 * 1024.0)

	print("=== HERO V3 IMPROVED TEST REPORT ===")
	print("HERO_AABB=%s BIKE_AABB=%s" % [str(hero_aabb.size), str(bike_aabb.size)])
	print("BONES=%d SPRING_ARM=%s IDLE_OK=%s WALK_OK=%s RUN_OK=%s" % [
		bones, str(spring_ok), str(idle_ok), str(walk_ok), str(run_ok)
	])
	print("JUMPS=%d LANDINGS=%d JUMP_OK=%s MAX_Y=%.2f" % [
		hero.jump_count, hero.landing_count, str(jump_ok), max_y
	])
	print("MOUNTED=%s MOUNT_CAM_OK=%s PEAK_BIKE_KMH=%.1f DISMOUNT_BLOCKED_FAST=%s" % [
		str(mounted), str(mount_cam_ok), peak_bike_kmh, str(dismount_blocked_at_speed)
	])
	print("DISMOUNTED=%s DISMOUNT_CAM_OK=%s SAFE_SIDE_DIST=%.2fm WALK_DIST=%.2fm" % [
		str(dismounted), str(dismount_cam_ok), safe_side_dist, hero.walk_distance
	])
	print("AVG_FPS=%.1f MIN_FPS=%.1f RAM_MB=%.2f VRAM_MB=%.2f" % [
		avg_fps, min_fps, ram_mb, vram_mb
	])

	var ok := bones == 69 and spring_ok and idle_ok and walk_ok and run_ok and jump_ok and mounted and mount_cam_ok and dismount_blocked_at_speed and dismounted and dismount_cam_ok
	print("RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _save_shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if img:
		img.save_png(path)

func _sample_fps(samples: Array[float]) -> void:
	var fps := Engine.get_frames_per_second()
	if fps > 0.0:
		samples.append(fps)

func _get_world_aabb(node: Node3D) -> AABB:
	var out := AABB()
	var first := true
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and n.mesh:
			var a: AABB = n.global_transform * n.mesh.get_aabb()
			if first:
				out = a
				first = false
			else:
				out = out.merge(a)
		for ch in n.get_children():
			stack.append(ch)
	return out
