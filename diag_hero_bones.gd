extends SceneTree

func _init() -> void:
	var sc: PackedScene = load("res://Character_Integration_Test/Models/GTA_Male_Hero_V3.glb")
	if not sc:
		print("ERROR: loading model")
		quit(1)
		return
	var inst: Node = sc.instantiate()
	var skel: Skeleton3D = null
	var meshes: Array[MeshInstance3D] = []
	var anim_player: AnimationPlayer = null
	var stack: Array = [inst]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is Skeleton3D:
			skel = cur
		if cur is MeshInstance3D:
			meshes.append(cur)
		if cur is AnimationPlayer:
			anim_player = cur
		for ch in cur.get_children():
			stack.append(ch)

	print("=== HERO MODEL AUDIT ===")
	if anim_player:
		print("AnimationPlayer libraries: ", anim_player.get_animation_library_list())
		for lib_name in anim_player.get_animation_library_list():
			var lib = anim_player.get_animation_library(lib_name)
			print("Library: '", lib_name, "' animations: ", lib.get_animation_list())

	if skel:
		print("Skeleton bone count: ", skel.get_bone_count())
		for i in range(skel.get_bone_count()):
			var bname := skel.get_bone_name(i)
			if "foot" in bname.to_lower() or "toe" in bname.to_lower() or "root" in bname.to_lower():
				var rest := skel.get_bone_rest(i)
				var global_rest := skel.get_bone_global_rest(i)
				print("Bone [", i, "] ", bname, " -> rest origin: ", rest.origin, " | global_rest: ", global_rest.origin)

	for m in meshes:
		var aabb := m.get_aabb()
		print("Mesh '", m.name, "' AABB pos: ", aabb.position, " size: ", aabb.size, " -> Min Y: ", aabb.position.y)

	quit(0)
