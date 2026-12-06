extends SceneTree

func _init():
	var scene = load("res://Assets/Heroes/Peasant Man.fbx")
	var inst = scene.instantiate()
	var ap = inst.find_child("AnimationPlayer", true, false)
	if ap:
		print("Peasant Man animations: ", ap.get_animation_list())
	
	var scene2 = load("res://Assets/Heroes/kaya.fbx")
	var inst2 = scene2.instantiate()
	var ap2 = inst2.find_child("AnimationPlayer", true, false)
	if ap2:
		print("Kaya animations: ", ap2.get_animation_list())
	
	quit()
