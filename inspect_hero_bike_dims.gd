extends SceneTree

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var packed: PackedScene = load("res://CityV3_HeroTest.tscn")
	var scene := packed.instantiate()
	root.add_child(scene)
	for _i in range(3):
		await process_frame

	var hero = scene.get_node("HeroV3")
	var bike = scene.get_node("BikeV2")
	var bike_glb: Node3D = bike.get_node("BikePivot/bike")

	var hero_aabb := _get_world_aabb(hero.model_root)
	var bike_raw_aabb := _get_local_mesh_aabb(bike_glb)
	var bike_world_aabb := _get_world_aabb(bike_glb)

	print("=== DIMENSIONS INSPECTION ===")
	print("HERO_MODEL_PATH=%s SCALE=%.3f" % [hero.hero_scene_path, hero.model_scale])
	print("HERO_WORLD_AABB_SIZE=%s POS=%s" % [str(hero_aabb.size), str(hero_aabb.position)])
	print("BIKE_RAW_LOCAL_AABB_SIZE=%s POS=%s" % [str(bike_raw_aabb.size), str(bike_raw_aabb.position)])
	print("BIKE_CUR_SCALE=%s WORLD_AABB_SIZE=%s POS=%s" % [str(bike_glb.scale), str(bike_world_aabb.size), str(bike_world_aabb.position)])

	var skel: Skeleton3D = hero._skeleton
	if skel:
		var bnames: Array[String] = []
		for i in range(skel.get_bone_count()):
			bnames.append(skel.get_bone_name(i))
		print("HERO_BONES_COUNT=%d" % bnames.size())
		print("HERO_BONE_SAMPLE=%s" % str(bnames.slice(0, 28)))
	quit(0)

func _get_local_mesh_aabb(node: Node) -> AABB:
	var out := AABB()
	var first := true
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and n.mesh:
			var a: AABB = n.mesh.get_aabb()
			if first:
				out = a
				first = false
			else:
				out = out.merge(a)
		for ch in n.get_children():
			stack.append(ch)
	return out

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
