extends SceneTree

## Verification & multi-angle screenshot test for Rider Pose Polish (Task 1).

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	DirAccess.make_dir_recursive_absolute("D:/سباق دراجات/moto-runner-3d-mobile-test/TestScreenshots")

	var packed: PackedScene = load("res://CityV3_HeroTest.tscn")
	var scene := packed.instantiate()
	root.add_child(scene)
	for _i in range(10):
		await process_frame

	var hero: Node3D = scene.get_node("HeroV3")
	var bike: Node3D = scene.get_node("BikeV2")
	var bike_pivot: Node3D = bike.get_node("BikePivot")
	var state_ctrl = scene.get_node("HeroStateController")
	var fps_samples: Array[float] = []

	# 1. Mount -> Dismount -> Re-Mount cycle
	hero.global_position = bike.global_position + Vector3(-1.55, 0.2, 0.0)
	await process_frame
	var m1: bool = state_ctrl.try_mount()
	await process_frame
	var d1: bool = state_ctrl.try_dismount()
	await process_frame
	var m2: bool = state_ctrl.try_mount()
	for _i in range(4):
		await process_frame

	# Check bone positions relative to BikeV2 while mounted
	var skel: Skeleton3D = hero._skeleton
	var bike_inv: Transform3D = bike.global_transform.affine_inverse()
	var hips_local: Vector3 = bike_inv * (skel.global_transform * skel.get_bone_global_pose(skel.find_bone("Hips")).origin)
	var lhand_local: Vector3 = bike_inv * (skel.global_transform * skel.get_bone_global_pose(skel.find_bone("LeftHand")).origin)
	var rhand_local: Vector3 = bike_inv * (skel.global_transform * skel.get_bone_global_pose(skel.find_bone("RightHand")).origin)
	var lfoot_local: Vector3 = bike_inv * (skel.global_transform * skel.get_bone_global_pose(skel.find_bone("LeftFoot")).origin)
	var rfoot_local: Vector3 = bike_inv * (skel.global_transform * skel.get_bone_global_pose(skel.find_bone("RightFoot")).origin)

	# 2. Capture Rear, Side, and Front screenshots while mounted
	await _save_shot("D:/سباق دراجات/moto-runner-3d-mobile-test/TestScreenshots/rider_rear.png")

	var cam_inspect := Camera3D.new()
	cam_inspect.fov = 55.0
	bike.add_child(cam_inspect)
	cam_inspect.current = true

	cam_inspect.position = Vector3(2.3, 1.05, 0.0)
	cam_inspect.look_at(bike.global_position + Vector3(0.0, 0.85, 0.0), Vector3.UP)
	await _save_shot("D:/سباق دراجات/moto-runner-3d-mobile-test/TestScreenshots/rider_side.png")

	cam_inspect.position = Vector3(0.0, 1.15, -2.5)
	cam_inspect.look_at(bike.global_position + Vector3(0.0, 0.85, 0.0), Vector3.UP)
	await _save_shot("D:/سباق دراجات/moto-runner-3d-mobile-test/TestScreenshots/rider_front.png")

	cam_inspect.current = false
	cam_inspect.queue_free()
	bike.chase_cam.current = true

	# 3. Drive forward & turn to test lean following + capture driving screenshot
	bike.use_auto_input = true
	bike.auto_throttle = 1.0
	bike.auto_steer = 1.0
	var max_lean := 0.0
	var hero_lean_synced := true
	for f in range(50):
		await process_frame
		_sample_fps(fps_samples)
		max_lean = maxf(max_lean, absf(bike_pivot.rotation_degrees.z))
		var up_dot := hero.global_transform.basis.y.dot(bike_pivot.global_transform.basis.y)
		if up_dot < 0.995:
			hero_lean_synced = false
		if f == 38:
			await _save_shot("D:/سباق دراجات/moto-runner-3d-mobile-test/TestScreenshots/rider_turning_driving.png")

	# 4. Brake to stop, Dismount, then Jump & Walk on foot
	bike.auto_throttle = 0.0
	bike.auto_steer = 0.0
	bike.auto_brake = true
	for _i in range(80):
		await process_frame
		_sample_fps(fps_samples)
		if bike.get_speed_kmh() < 2.0:
			break
	bike.auto_brake = false
	bike.use_auto_input = false

	var d2: bool = state_ctrl.try_dismount()
	for _i in range(12):
		await process_frame
		if hero.is_on_floor():
			break

	hero.use_auto_input = true
	hero.auto_move_input = Vector2(0.0, -1.0)
	hero.auto_jump = true
	for _i in range(75):
		await process_frame
		_sample_fps(fps_samples)
	hero.use_auto_input = false

	var jump_after_dismount_ok: bool = hero.jump_count >= 1 and hero.landing_count >= 1 and hero.is_on_floor()
	print("JUMP_DEBUG: jumps=%d landings=%d on_floor=%s pos=%s" % [hero.jump_count, hero.landing_count, str(hero.is_on_floor()), str(hero.global_position)])

	var avg_fps := 0.0
	var min_fps := 9999.0
	for v in fps_samples:
		avg_fps += v
		min_fps = minf(min_fps, v)
	avg_fps /= float(maxi(fps_samples.size(), 1))

	print("=== RIDER POSE POLISH REPORT ===")
	print("MOUNT_CYCLES=m1:%s,d1:%s,m2:%s,d2:%s" % [str(m1), str(d1), str(m2), str(d2)])
	print("HIPS=%s LHAND=%s RHAND=%s" % [str(hips_local), str(lhand_local), str(rhand_local)])
	print("LFOOT=%s RFOOT=%s" % [str(lfoot_local), str(rfoot_local)])
	print("MAX_LEAN_DEG=%.2f HERO_LEAN_SYNCED=%s JUMP_AFTER_DISMOUNT=%s" % [
		max_lean, str(hero_lean_synced), str(jump_after_dismount_ok)
	])
	print("AVG_FPS=%.1f MIN_FPS=%.1f" % [avg_fps, min_fps])

	var ok := m1 and d1 and m2 and d2 and max_lean > 5.0 and hero_lean_synced and jump_after_dismount_ok and lhand_local.z < -0.15 and absf(lfoot_local.x) > 0.15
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
