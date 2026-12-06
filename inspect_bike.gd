extends SceneTree
func _init():
    var scene = load("res://Assets/Bike/bike.glb")
    if scene:
        var node = scene.instantiate()
        print("Bike loaded.")
        for child in node.get_children():
            print("Child: ", child.name, " Type: ", child.get_class())
            if child is MeshInstance3D:
                print(" - Mesh: ", child.mesh)
            for subchild in child.get_children():
                print("  Subchild: ", subchild.name, " Type: ", subchild.get_class())
                if subchild is MeshInstance3D:
                    print("   - Mesh: ", subchild.mesh)
                    var m = subchild.mesh
                    for i in range(m.get_surface_count()):
                        print("     - Surface ", i, " Material: ", m.surface_get_material(i))
    else:
        print("Failed to load bike.glb")
    quit()
