extends SceneTree

func _init() -> void:
	call_deferred("_inspect")

func _inspect() -> void:
	var sc: PackedScene = load("res://Assets/Heroes/GTA_Male_Hero.glb")
	if sc == null:
		printerr("FAIL: Could not load res://Assets/Heroes/GTA_Male_Hero.glb")
		quit(1)
		return

	var inst := sc.instantiate()
	root.add_child(inst)

	var skel: Skeleton3D = _find_type(inst, "Skeleton3D")
	var anim: AnimationPlayer = _find_type(inst, "AnimationPlayer")
	var meshes: Array = []
	_collect_meshes(inst, meshes)

	print("=== HERO V1 GODOT INSPECTION ===")
	print("BONES=%d" % (skel.get_bone_count() if skel else -1))
	if anim:
		var list := anim.get_animation_list()
		print("ANIMS=%s" % str(list))
		for a_name in list:
			var a := anim.get_animation(a_name)
			print("ANIM_%s_LEN=%.2f_LOOP=%d" % [a_name, a.length, a.loop_mode])
	else:
		print("ANIMS=NONE")

	var mat_count := 0
	var total_aabb := AABB()
	var first := true
	for m in meshes:
		var mi: MeshInstance3D = m
		if mi.mesh:
			mat_count += mi.mesh.get_surface_count()
			var aabb := mi.mesh.get_aabb()
			if first:
				total_aabb = aabb
				first = false
			else:
				total_aabb = total_aabb.merge(aabb)
	print("MESH_NODES=%d SURFACES=%d AABB_SIZE=%s AABB_POS=%s" % [
		meshes.size(), mat_count, str(total_aabb.size), str(total_aabb.position)
	])
	quit(0)

func _find_type(node: Node, type_name: String):
	if node.get_class() == type_name:
		return node
	for ch in node.get_children():
		var r = _find_type(ch, type_name)
		if r != null:
			return r
	return null

func _collect_meshes(node: Node, out: Array) -> void:
	if node is MeshInstance3D:
		out.append(node)
	for ch in node.get_children():
		_collect_meshes(ch, out)
