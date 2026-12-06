extends SceneTree
func _init():
    var f = FileAccess.open("res://debug_out.txt", FileAccess.WRITE)
    f.store_line("--- ANIMATION DEBUGGER ---")
    var scn1 = load("res://Running2.fbx").instantiate()
    f.store_line("Running2.fbx Skeleton: " + _find_skel(scn1))
    var ap1 = _find_ap(scn1)
    if ap1:
        var anims = ap1.get_animation_list()
        f.store_line("Running2 Anims: " + str(anims))
        if anims.size() > 0:
            var target = ""
            for an in anims:
                if "run" in an.to_lower() or "mixamo" in an.to_lower(): target = an
            if target == "": target = anims[anims.size()-1]
            var a = ap1.get_animation(target)
            if a.get_track_count() > 0:
                f.store_line("Running2 Track 0: " + str(a.track_get_path(0)))
    
    var scn2 = load("res://Assets/Heroes/Aj.fbx").instantiate()
    f.store_line("Aj.fbx Skeleton: " + _find_skel(scn2))
    f.close()
    quit()

func _find_skel(node: Node) -> String:
    if node is Skeleton3D: return node.name
    for c in node.get_children():
        var res = _find_skel(c)
        if res != "": return res
    return ""

func _find_ap(node: Node) -> AnimationPlayer:
    if node is AnimationPlayer: return node
    for c in node.get_children():
        var res = _find_ap(c)
        if res: return res
    return null
