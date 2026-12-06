extends SceneTree

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var packed: PackedScene = load("res://CityV3_HeroTest.tscn")
	var scene := packed.instantiate()
	root.add_child(scene)
	for _i in range(4):
		await process_frame

	var hero = scene.get_node("HeroV3")
	var bike = scene.get_node("BikeV2")
	var state_ctrl = scene.get_node("HeroStateController")
	hero.global_position = bike.global_position + Vector3(-1.5, 0.2, 0.0)
	await process_frame
	state_ctrl.try_mount()
	await process_frame

	var skel: Skeleton3D = hero._skeleton
	var key_bones := [
		"Hips", "Spine", "Spine1", "Spine2", "Head",
		"LeftShoulder", "LeftArm", "LeftForeArm", "LeftHand",
		"RightShoulder", "RightArm", "RightForeArm", "RightHand",
		"LeftUpLeg", "LeftLeg", "LeftFoot",
		"RightUpLeg", "RightLeg", "RightFoot"
	]
	print("=== RIDER BONES RELATIVE TO BIKEV2 ORIGIN ===")
	var bike_inv: Transform3D = bike.global_transform.affine_inverse()
	for bname in key_bones:
		var idx := skel.find_bone(bname)
		if idx >= 0:
			var wpos: Vector3 = skel.global_transform * skel.get_bone_global_pose(idx).origin
			var local_bike: Vector3 = bike_inv * wpos
			print("BONE_%s = %s" % [bname, str(local_bike)])
		else:
			print("BONE_%s = MISSING" % bname)
	quit(0)
