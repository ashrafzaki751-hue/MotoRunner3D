extends SceneTree

func _init():
    var f = FileAccess.open("res://hero_sizes.txt", FileAccess.WRITE)
    var dir = DirAccess.open("res://Assets/Heroes")
    var files = dir.get_files()
    var paths = ["res://Running2.fbx"]
    for file in files:
        if file.ends_with(".fbx"):
            paths.append("res://Assets/Heroes/" + file)
            
    for p in paths:
        var scene = load(p)
        if scene:
            var inst = scene.instantiate()
            var head_y = 0.0
            var skels = inst.find_children("*", "Skeleton3D", true)
            if skels.size() > 0:
                var skel = skels[0]
                for b in range(skel.get_bone_count()):
                    var bname = skel.get_bone_name(b).to_lower()
                    if "head" in bname or "neck" in bname:
                        head_y = skel.get_bone_rest(b).origin.y
                        # walk up parents to get total Y
                        var p_idx = skel.get_bone_parent(b)
                        var total_y = head_y
                        while p_idx != -1:
                            total_y += skel.get_bone_rest(p_idx).origin.y
                            p_idx = skel.get_bone_parent(p_idx)
                        head_y = total_y
                        break
            
            f.store_line(p.get_file() + "=" + str(head_y))
    f.close()
    quit()
