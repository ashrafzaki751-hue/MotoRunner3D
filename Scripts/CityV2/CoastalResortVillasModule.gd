class_name CoastalResortVillasModule
extends Node3D

## Task 17.16 Coastal Resort & Luxury Villas Zone (gx in 10..11, gz == 1)
## Positioned right behind the North Sandy Beach & Boardwalk (gz == 0) with distance streaming.

const VILLA_PATH := "res://Assets/CoastalDistrict/villa_optimized_17_24_2.scn"
const ZONE_WORLD_POS := Vector3(100.0, 0.0, -850.0)
const STREAM_DIST := 400.0

func _ready() -> void:
	position = ZONE_WORLD_POS
	if get_viewport():
		get_viewport().use_occlusion_culling = true
	_build_resort_villas()
	# VRAM round 3: S3TC-convert the villa's embedded textures in place.
	CoastalDistrictModule.compress_embedded_textures(self)

func update_distance_culling(focus_pos: Vector3) -> void:
	var dist := Vector2(focus_pos.x - ZONE_WORLD_POS.x, focus_pos.z - ZONE_WORLD_POS.z).length()
	visible = dist <= STREAM_DIST

func _build_resort_villas() -> void:
	var villa_ps: PackedScene = load(VILLA_PATH)
	if villa_ps == null:
		push_error("CoastalResortVillasModule: Failed to load villa_clean.scn")
		return

	# Resort stone terrace deck flush with Y = 0.01
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.84, 0.80, 0.72)
	stone.roughness = 0.82

	var deck := MeshInstance3D.new()
	deck.name = "ResortTerraceDeck"
	var d_box := BoxMesh.new()
	d_box.size = Vector3(196.0, 0.5, 96.0)
	deck.mesh = d_box
	deck.position = Vector3(0.0, -0.24, 0.0)
	deck.material_override = stone
	add_child(deck)

	var sb := StaticBody3D.new()
	sb.name = "ResortGroundCollider"
	var col := CollisionShape3D.new()
	var cs := BoxShape3D.new()
	cs.size = Vector3(200.0, 1.0, 100.0)
	col.shape = cs
	col.position = Vector3(0.0, -0.49, 0.0)
	sb.add_child(col)
	add_child(sb)

	# Place 2 Luxury Coastal Villas facing the North Beach (-Z)
	var placements := [
		{"pos": Vector3(-48.0, 0.0, 0.0), "rot_y": 180.0, "scale": Vector3(0.32, 0.32, 0.32)},
		{"pos": Vector3(48.0, 0.0, 0.0), "rot_y": 180.0, "scale": Vector3(0.32, 0.32, 0.32)}
	]
	for i in range(placements.size()):
		var cfg: Dictionary = placements[i]
		var v: Node3D = villa_ps.instantiate()
		v.name = "CoastalResortVilla_%02d" % i
		v.position = cfg["pos"]
		v.rotation_degrees.y = cfg["rot_y"]
		v.scale = cfg["scale"]
		# Sanitize broad ground colliders inside villa so player drives/walks on ResortGroundCollider
		var v_sb := v.get_node_or_null("StaticColliders")
		if v_sb != null:
			for c in v_sb.get_children():
				if c is CollisionShape3D and c.position.y < 1.5:
					c.disabled = true
		for ch in v.get_children():
			if ch is MeshInstance3D and ch.mesh != null:
				var ab := (ch as MeshInstance3D).mesh.get_aabb()
				if ab.size.length() < 12.0:
					(ch as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				if ab.size.length() < 18.0:
					(ch as MeshInstance3D).visibility_range_end = 110.0
		add_child(v)
