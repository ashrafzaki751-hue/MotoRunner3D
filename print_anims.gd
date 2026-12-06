extends SceneTree

func _init():
	var paths = [
		"res://Assets/Heroes/Peasant Man.fbx",
		"res://Assets/Heroes/Ch06_nonPBR.fbx",
		"res://Assets/Heroes/kaya.fbx",
		"res://Assets/Heroes/Aj.fbx",
		"res://Assets/Heroes/Ch14_nonPBR.fbx"
	]
	for p in paths:
		var scene = load(p)
		if scene:
			var inst = scene.instantiate()
			var ap = inst.find_child("AnimationPlayer", true, false)
			if ap:
				print(p, " -> ", ap.get_animation_list())
			else:
				print(p, " -> NO ANIMATION PLAYER")
	quit()
