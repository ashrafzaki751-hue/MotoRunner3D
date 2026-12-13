class_name KitInstancer
extends RefCounted

## P8-B3 helper for the Kenney CC0 kits (Watercraft / Graveyard):
## single-mesh GLBs become one MultiMesh draw call for scatter
## (buoys, gravestones, dead pines, fences), whole GLBs instantiate
## normally for hero props (boat, ghost ship, containers).

static func _first_mesh(root: Node) -> MeshInstance3D:
	if root is MeshInstance3D:
		return root
	for ch in root.get_children():
		var found := _first_mesh(ch)
		if found != null:
			return found
	return null

## One draw call for many copies of a single-mesh GLB.
static func multimesh(path: String, transforms: Array,
		vis_range: float = 320.0) -> MultiMeshInstance3D:
	if transforms.is_empty() or not ResourceLoader.exists(path):
		return null
	var ps: PackedScene = load(path)
	if ps == null:
		return null
	var probe := ps.instantiate()
	var mi := _first_mesh(probe)
	if mi == null or mi.mesh == null:
		probe.free()
		return null
	var mesh := mi.mesh
	var local_xf := mi.transform
	probe.free()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i] * local_xf)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = vis_range
	mmi.visibility_range_end_margin = 30.0
	return mmi

## Whole-GLB instance with uniform scale + yaw.
static func instance(path: String, pos: Vector3, yaw_deg: float,
		scale_f: float, vis_range: float = 420.0) -> Node3D:
	if not ResourceLoader.exists(path):
		return null
	var ps: PackedScene = load(path)
	if ps == null:
		return null
	var node := ps.instantiate() as Node3D
	node.position = pos
	node.rotation_degrees.y = yaw_deg
	node.scale = Vector3.ONE * scale_f
	for n in node.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = vis_range
		mi.visibility_range_end_margin = 30.0
	return node

static func xf(pos: Vector3, yaw_deg: float, scale_f: float,
		tilt_deg: float = 0.0) -> Transform3D:
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg)) \
		* Basis(Vector3.RIGHT, deg_to_rad(tilt_deg))
	return Transform3D(basis.scaled(Vector3.ONE * scale_f), pos)
