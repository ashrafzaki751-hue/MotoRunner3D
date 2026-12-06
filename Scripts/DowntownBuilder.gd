class_name DowntownBuilder
extends RefCounted

## Builds realistic, cinematic Downtown city cells with shared PBR materials,
## UV-mapped multi-tier buildings, paved sidewalks, lane markings, traffic lights,
## modern streetlamps, billboards, and road/building collisions.

const ROAD_WIDTH: float = 16.0
const HALF_CELL: float = 50.0
const CENTER_HALF: float = 8.0

var _initialized := false

# Shared PBR Materials
var _asphalt_mat: StandardMaterial3D
var _sidewalk_mat: StandardMaterial3D
var _facade_mat: StandardMaterial3D
var _billboard_mat: StandardMaterial3D
var _metal_mat: StandardMaterial3D
var _yellow_line_mat: StandardMaterial3D
var _white_line_mat: StandardMaterial3D
var _lamp_led_mat: StandardMaterial3D
var _sig_green_mat: StandardMaterial3D
var _sig_red_mat: StandardMaterial3D
var _trunk_mat: StandardMaterial3D
var _foliage_mat: StandardMaterial3D

# Shared Meshes & Collision Shapes
var _road_center_mesh: BoxMesh
var _road_arm_mesh: BoxMesh
var _sidewalk_quad_mesh: BoxMesh
var _yellow_stripe_mesh: BoxMesh
var _white_dash_mesh: BoxMesh
var _crosswalk_bar_mesh: BoxMesh
var _lamp_pole_mesh: CylinderMesh
var _lamp_arm_mesh: BoxMesh
var _lamp_head_mesh: BoxMesh
var _traffic_post_mesh: CylinderMesh
var _traffic_arm_mesh: BoxMesh
var _traffic_box_mesh: BoxMesh
var _signal_lens_mesh: SphereMesh
var _billboard_frame_mesh: BoxMesh
var _billboard_face_mesh: QuadMesh
var _trunk_mesh: CylinderMesh
var _foliage_mesh: SphereMesh
var _floor_col_shape: BoxShape3D

# Cached multi-tier UV-mapped building meshes (keyed by style_id)
var _building_meshes: Dictionary = {}

func ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	_init_materials()
	_init_meshes()

func _init_materials() -> void:
	_asphalt_mat = StandardMaterial3D.new()
	_asphalt_mat.albedo_texture = load("res://Assets/City/Realistic/asphalt_albedo.png")
	_asphalt_mat.normal_enabled = true
	_asphalt_mat.normal_texture = load("res://Assets/City/Realistic/asphalt_normal.png")
	_asphalt_mat.normal_scale = 0.8
	_asphalt_mat.roughness_texture = load("res://Assets/City/Realistic/asphalt_roughness.png")
	_asphalt_mat.uv1_triplanar = true
	_asphalt_mat.uv1_scale = Vector3(0.18, 0.18, 0.18)

	_sidewalk_mat = StandardMaterial3D.new()
	_sidewalk_mat.albedo_texture = load("res://Assets/City/Realistic/sidewalk_albedo.png")
	_sidewalk_mat.normal_enabled = true
	_sidewalk_mat.normal_texture = load("res://Assets/City/Realistic/sidewalk_normal.png")
	_sidewalk_mat.normal_scale = 0.7
	_sidewalk_mat.roughness = 0.86
	_sidewalk_mat.uv1_triplanar = true
	_sidewalk_mat.uv1_scale = Vector3(0.25, 0.25, 0.25)

	_facade_mat = StandardMaterial3D.new()
	_facade_mat.albedo_texture = load("res://Assets/City/Realistic/facade_atlas_albedo.png")
	_facade_mat.normal_enabled = true
	_facade_mat.normal_texture = load("res://Assets/City/Realistic/facade_atlas_normal.png")
	_facade_mat.normal_scale = 0.9
	_facade_mat.roughness_texture = load("res://Assets/City/Realistic/facade_atlas_roughness.png")
	_facade_mat.metallic = 0.22
	_facade_mat.emission_enabled = true
	_facade_mat.emission_texture = load("res://Assets/City/Realistic/facade_atlas_emission.png")
	_facade_mat.emission_energy_multiplier = 0.95

	_billboard_mat = StandardMaterial3D.new()
	_billboard_mat.albedo_texture = load("res://Assets/City/Realistic/billboard_albedo.png")
	_billboard_mat.roughness = 0.3
	_billboard_mat.emission_enabled = true
	_billboard_mat.emission_texture = load("res://Assets/City/Realistic/billboard_emission.png")
	_billboard_mat.emission_energy_multiplier = 1.15

	_metal_mat = StandardMaterial3D.new()
	_metal_mat.albedo_color = Color(0.14, 0.15, 0.17)
	_metal_mat.metallic = 0.75
	_metal_mat.roughness = 0.35

	_yellow_line_mat = StandardMaterial3D.new()
	_yellow_line_mat.albedo_color = Color(0.95, 0.74, 0.10)
	_yellow_line_mat.roughness = 0.65

	_white_line_mat = StandardMaterial3D.new()
	_white_line_mat.albedo_color = Color(0.90, 0.92, 0.94)
	_white_line_mat.roughness = 0.65

	_lamp_led_mat = StandardMaterial3D.new()
	_lamp_led_mat.albedo_color = Color(1.0, 0.94, 0.80)
	_lamp_led_mat.emission_enabled = true
	_lamp_led_mat.emission = Color(1.0, 0.90, 0.70)
	_lamp_led_mat.emission_energy_multiplier = 2.0

	_sig_green_mat = StandardMaterial3D.new()
	_sig_green_mat.albedo_color = Color(0.15, 0.95, 0.35)
	_sig_green_mat.emission_enabled = true
	_sig_green_mat.emission = Color(0.15, 0.95, 0.35)
	_sig_green_mat.emission_energy_multiplier = 2.2

	_sig_red_mat = StandardMaterial3D.new()
	_sig_red_mat.albedo_color = Color(0.98, 0.15, 0.12)
	_sig_red_mat.emission_enabled = true
	_sig_red_mat.emission = Color(0.98, 0.15, 0.12)
	_sig_red_mat.emission_energy_multiplier = 2.2

	_trunk_mat = StandardMaterial3D.new()
	_trunk_mat.albedo_color = Color(0.30, 0.21, 0.14)
	_trunk_mat.roughness = 0.92

	_foliage_mat = StandardMaterial3D.new()
	_foliage_mat.albedo_color = Color(0.16, 0.42, 0.18)
	_foliage_mat.roughness = 0.88

func _init_meshes() -> void:
	_road_center_mesh = BoxMesh.new()
	_road_center_mesh.size = Vector3(ROAD_WIDTH, 0.1, ROAD_WIDTH)

	_road_arm_mesh = BoxMesh.new()
	_road_arm_mesh.size = Vector3(ROAD_WIDTH, 0.1, HALF_CELL - CENTER_HALF) # 16 x 42m

	_sidewalk_quad_mesh = BoxMesh.new()
	_sidewalk_quad_mesh.size = Vector3(42.0, 0.24, 42.0)

	_yellow_stripe_mesh = BoxMesh.new()
	_yellow_stripe_mesh.size = Vector3(0.16, 0.02, 42.0)

	_white_dash_mesh = BoxMesh.new()
	_white_dash_mesh.size = Vector3(0.16, 0.02, 4.5)

	_crosswalk_bar_mesh = BoxMesh.new()
	_crosswalk_bar_mesh.size = Vector3(0.85, 0.02, 3.2)

	_lamp_pole_mesh = CylinderMesh.new()
	_lamp_pole_mesh.top_radius = 0.10
	_lamp_pole_mesh.bottom_radius = 0.15
	_lamp_pole_mesh.height = 7.5
	_lamp_pole_mesh.radial_segments = 8

	_lamp_arm_mesh = BoxMesh.new()
	_lamp_arm_mesh.size = Vector3(2.4, 0.14, 0.14)

	_lamp_head_mesh = BoxMesh.new()
	_lamp_head_mesh.size = Vector3(0.9, 0.12, 0.35)

	_traffic_post_mesh = CylinderMesh.new()
	_traffic_post_mesh.top_radius = 0.12
	_traffic_post_mesh.bottom_radius = 0.16
	_traffic_post_mesh.height = 5.6
	_traffic_post_mesh.radial_segments = 8

	_traffic_arm_mesh = BoxMesh.new()
	_traffic_arm_mesh.size = Vector3(5.2, 0.16, 0.16)

	_traffic_box_mesh = BoxMesh.new()
	_traffic_box_mesh.size = Vector3(0.45, 1.15, 0.38)

	_signal_lens_mesh = SphereMesh.new()
	_signal_lens_mesh.radius = 0.11
	_signal_lens_mesh.height = 0.22
	_signal_lens_mesh.radial_segments = 8
	_signal_lens_mesh.rings = 4

	_billboard_frame_mesh = BoxMesh.new()
	_billboard_frame_mesh.size = Vector3(12.4, 6.4, 0.45)

	_billboard_face_mesh = QuadMesh.new()
	_billboard_face_mesh.size = Vector2(12.0, 6.0)

	_trunk_mesh = CylinderMesh.new()
	_trunk_mesh.top_radius = 0.18
	_trunk_mesh.bottom_radius = 0.28
	_trunk_mesh.height = 3.2
	_trunk_mesh.radial_segments = 7

	_foliage_mesh = SphereMesh.new()
	_foliage_mesh.radius = 1.9
	_foliage_mesh.height = 3.2
	_foliage_mesh.radial_segments = 8
	_foliage_mesh.rings = 5

	_floor_col_shape = BoxShape3D.new()
	_floor_col_shape.size = Vector3(WorldMapData.CELL_SIZE, 1.0, WorldMapData.CELL_SIZE)

func build_cell(cell: WorldMapData.CellData, world_center: Vector3) -> Node3D:
	ensure_initialized()
	var root := Node3D.new()
	root.name = "Downtown_%d_%d" % [cell.gx, cell.gz]
	root.position = world_center

	# Base asphalt road plane + physics floor collider
	var road_body := StaticBody3D.new()
	var floor_col := CollisionShape3D.new()
	floor_col.shape = _floor_col_shape
	road_body.position.y = -0.5
	road_body.add_child(floor_col)
	root.add_child(road_body)

	# Full 100x100 asphalt base so road edges never show gaps
	var base_asphalt := MeshInstance3D.new()
	var base_box := BoxMesh.new()
	base_box.size = Vector3(WorldMapData.CELL_SIZE, 0.1, WorldMapData.CELL_SIZE)
	base_asphalt.mesh = base_box
	base_asphalt.material_override = _asphalt_mat
	base_asphalt.position.y = -0.05
	root.add_child(base_asphalt)

	# Raised sidewalks in the 4 quadrants (unless non-road plazas)
	var quad_centers := [
		Vector3(-29.0, 0.12, -29.0),
		Vector3(29.0, 0.12, -29.0),
		Vector3(-29.0, 0.12, 29.0),
		Vector3(29.0, 0.12, 29.0)
	]
	for qpos in quad_centers:
		var sw := MeshInstance3D.new()
		sw.mesh = _sidewalk_quad_mesh
		sw.material_override = _sidewalk_mat
		sw.position = qpos
		root.add_child(sw)

	# Road markings & intersection details
	if cell.road_mask != 0:
		_add_road_markings(root, cell)

	# Buildings, storefronts, streetlamps, trees, billboards in the 4 quadrants
	_populate_downtown_quadrants(root, cell, quad_centers)
	return root

func _add_road_markings(root: Node3D, cell: WorldMapData.CellData) -> void:
	var arm_mid := CENTER_HALF + (HALF_CELL - CENTER_HALF) * 0.5 # 29.0m
	var has_n := (cell.road_mask & WorldMapData.DIR_N) != 0
	var has_s := (cell.road_mask & WorldMapData.DIR_S) != 0
	var has_e := (cell.road_mask & WorldMapData.DIR_E) != 0
	var has_w := (cell.road_mask & WorldMapData.DIR_W) != 0

	var is_junction := (cell.feature == WorldMapData.RoadFeature.CROSSROAD or cell.feature == WorldMapData.RoadFeature.T_JUNCTION or cell.feature == WorldMapData.RoadFeature.ROUNDABOUT)

	# Batch all yellow & white road markings of this cell into 2 ArrayMeshes (cuts ~60 draw calls/cell to 2!)
	var st_yellow := SurfaceTool.new()
	st_yellow.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_white := SurfaceTool.new()
	st_white.begin(Mesh.PRIMITIVE_TRIANGLES)

	if has_n: _append_arm_lines(st_yellow, st_white, Vector3(0.0, 0.015, -arm_mid), 0.0, is_junction)
	if has_s: _append_arm_lines(st_yellow, st_white, Vector3(0.0, 0.015, arm_mid), 0.0, is_junction)
	if has_e: _append_arm_lines(st_yellow, st_white, Vector3(arm_mid, 0.015, 0.0), 90.0, is_junction)
	if has_w: _append_arm_lines(st_yellow, st_white, Vector3(-arm_mid, 0.015, 0.0), 90.0, is_junction)

	var y_mesh := st_yellow.commit()
	if y_mesh.get_surface_count() > 0:
		var ym := MeshInstance3D.new()
		ym.mesh = y_mesh
		ym.material_override = _yellow_line_mat
		root.add_child(ym)

	var w_mesh := st_white.commit()
	if w_mesh.get_surface_count() > 0:
		var wm := MeshInstance3D.new()
		wm.mesh = w_mesh
		wm.material_override = _white_line_mat
		root.add_child(wm)

	if cell.feature == WorldMapData.RoadFeature.CROSSROAD or cell.feature == WorldMapData.RoadFeature.T_JUNCTION:
		_add_traffic_light(root, Vector3(-9.2, 0.24, -9.2), 0.0)
		_add_traffic_light(root, Vector3(9.2, 0.24, 9.2), 180.0)

func _append_arm_lines(st_yellow: SurfaceTool, st_white: SurfaceTool, pos: Vector3, rot_y: float, add_crosswalk: bool) -> void:
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), pos)
	for dx in [-0.18, 0.18]:
		_add_flat_quad(st_yellow, xf * Vector3(dx, 0.0, 0.0), 0.16, 42.0, rot_y)
	for dz in [-14.0, -4.0, 6.0, 16.0]:
		for lx in [-4.0, 4.0]:
			_add_flat_quad(st_white, xf * Vector3(lx, 0.0, dz), 0.16, 4.5, rot_y)
	if add_crosswalk:
		var cw_z := -18.5 if pos.z > 0.0 or pos.x < 0.0 else 18.5
		for cx in range(-6, 7, 2):
			_add_flat_quad(st_white, xf * Vector3(float(cx), 0.005, cw_z), 0.85, 3.2, rot_y)

func _add_flat_quad(st: SurfaceTool, center: Vector3, w: float, l: float, rot_y: float) -> void:
	var b := Basis(Vector3.UP, deg_to_rad(rot_y))
	var hw := w * 0.5
	var hl := l * 0.5
	var p0 := center + b * Vector3(-hw, 0.0, hl)
	var p1 := center + b * Vector3(hw, 0.0, hl)
	var p2 := center + b * Vector3(hw, 0.0, -hl)
	var p3 := center + b * Vector3(-hw, 0.0, -hl)
	st.set_normal(Vector3.UP)
	st.add_vertex(p0); st.add_vertex(p2); st.add_vertex(p1)
	st.add_vertex(p0); st.add_vertex(p3); st.add_vertex(p2)

func _add_traffic_light(root: Node3D, pos: Vector3, rot_y: float) -> void:
	var tl := Node3D.new()
	tl.position = pos
	tl.rotation_degrees.y = rot_y

	var post := MeshInstance3D.new()
	post.mesh = _traffic_post_mesh
	post.material_override = _metal_mat
	post.position.y = 2.8
	tl.add_child(post)

	var arm := MeshInstance3D.new()
	arm.mesh = _traffic_arm_mesh
	arm.material_override = _metal_mat
	arm.position = Vector3(2.4, 5.4, 0.0)
	tl.add_child(arm)

	var box := MeshInstance3D.new()
	box.mesh = _traffic_box_mesh
	box.material_override = _metal_mat
	box.position = Vector3(4.2, 5.1, 0.0)
	tl.add_child(box)

	var green := MeshInstance3D.new()
	green.mesh = _signal_lens_mesh
	green.material_override = _sig_green_mat
	green.position = Vector3(4.2, 4.78, 0.2)
	tl.add_child(green)

	var red := MeshInstance3D.new()
	red.mesh = _signal_lens_mesh
	red.material_override = _sig_red_mat
	red.position = Vector3(4.2, 5.38, 0.2)
	tl.add_child(red)

	root.add_child(tl)

func _add_streetlamp(root: Node3D, pos: Vector3, rot_y: float) -> void:
	var lp := Node3D.new()
	lp.position = pos
	lp.rotation_degrees.y = rot_y

	var pole := MeshInstance3D.new()
	pole.mesh = _lamp_pole_mesh
	pole.material_override = _metal_mat
	pole.position.y = 3.75
	lp.add_child(pole)

	var arm := MeshInstance3D.new()
	arm.mesh = _lamp_arm_mesh
	arm.material_override = _metal_mat
	arm.position = Vector3(1.0, 7.4, 0.0)
	lp.add_child(arm)

	var head := MeshInstance3D.new()
	head.mesh = _lamp_head_mesh
	head.material_override = _lamp_led_mat
	head.position = Vector3(1.9, 7.32, 0.0)
	lp.add_child(head)

	root.add_child(lp)

func _populate_downtown_quadrants(root: Node3D, cell: WorldMapData.CellData, quad_centers: Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = cell.seed_val

	for i in range(quad_centers.size()):
		var qpos: Vector3 = quad_centers[i]
		var style_id := rng.randi() % 4
		var rot_y := float((i + cell.gx + cell.gz) % 4) * 90.0

		var b_mesh := _get_or_build_building_mesh(style_id, rng)
		var b_inst := MeshInstance3D.new()
		b_inst.mesh = b_mesh
		b_inst.material_override = _facade_mat
		b_inst.position = Vector3(qpos.x, 0.24, qpos.z)
		b_inst.rotation_degrees.y = rot_y
		root.add_child(b_inst)

		# Simple StaticBody3D podium collider for building
		var b_body := StaticBody3D.new()
		var b_col := CollisionShape3D.new()
		var b_box := BoxShape3D.new()
		b_box.size = Vector3(26.0, 22.0, 26.0)
		b_col.shape = b_box
		b_body.position = Vector3(qpos.x, 11.24, qpos.z)
		b_body.add_child(b_col)
		root.add_child(b_body)

		# Streetlamp on sidewalk edge facing road
		var sx := -1.0 if qpos.x < 0.0 else 1.0
		var sz := -1.0 if qpos.z < 0.0 else 1.0
		if i % 2 == 0:
			_add_streetlamp(root, Vector3(sx * 9.5, 0.24, sz * 26.0), 0.0 if sx < 0.0 else 180.0)
		else:
			_add_streetlamp(root, Vector3(sx * 26.0, 0.24, sz * 9.5), -90.0 if sz < 0.0 else 90.0)

		# Roadside urban trees on sidewalk corners
		_add_urban_tree(root, Vector3(sx * 11.2, 0.24, sz * 15.0))

		# Rooftop / street-side illuminated commercial billboard on select buildings
		if (cell.gx + cell.gz + i) % 3 == 0:
			_add_billboard(root, Vector3(qpos.x, 22.5 if style_id != 3 else 30.5, qpos.z), rot_y, (cell.gx + i) % 4)

func _add_urban_tree(root: Node3D, pos: Vector3) -> void:
	var t := Node3D.new()
	t.position = pos
	var tr := MeshInstance3D.new()
	tr.mesh = _trunk_mesh
	tr.material_override = _trunk_mat
	tr.position.y = 1.6
	t.add_child(tr)
	var fo := MeshInstance3D.new()
	fo.mesh = _foliage_mesh
	fo.material_override = _foliage_mat
	fo.position.y = 4.0
	t.add_child(fo)
	root.add_child(t)

func _add_billboard(root: Node3D, pos: Vector3, rot_y: float, atlas_idx: int) -> void:
	var bb := Node3D.new()
	bb.position = pos
	bb.rotation_degrees.y = rot_y

	var frame := MeshInstance3D.new()
	frame.mesh = _billboard_frame_mesh
	frame.material_override = _metal_mat
	bb.add_child(frame)

	var face := MeshInstance3D.new()
	face.mesh = _billboard_face_mesh
	face.material_override = _billboard_mat
	face.position.z = 0.25
	# Shift UVs using instance shader or reuse shared face; simple offset via UV transform not needed with 4x1? Wait: use custom UV quad cached per atlas_idx
	face.mesh = _get_billboard_quad(atlas_idx)
	bb.add_child(face)
	root.add_child(bb)

var _bb_quads: Dictionary = {}
func _get_billboard_quad(idx: int) -> ArrayMesh:
	if _bb_quads.has(idx):
		return _bb_quads[idx]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col := float(idx % 2) * 0.5
	var row := float(idx / 2) * 0.5
	var u0 := col
	var u1 := col + 0.5
	var v0 := row
	var v1 := row + 0.5
	var hw := 6.0
	var hh := 3.0
	st.set_normal(Vector3(0, 0, 1))
	st.set_uv(Vector2(u0, v1)); st.add_vertex(Vector3(-hw, -hh, 0))
	st.set_uv(Vector2(u1, v1)); st.add_vertex(Vector3(hw, -hh, 0))
	st.set_uv(Vector2(u1, v0)); st.add_vertex(Vector3(hw, hh, 0))
	st.set_uv(Vector2(u0, v1)); st.add_vertex(Vector3(-hw, -hh, 0))
	st.set_uv(Vector2(u1, v0)); st.add_vertex(Vector3(hw, hh, 0))
	st.set_uv(Vector2(u0, v0)); st.add_vertex(Vector3(-hw, hh, 0))
	var m := st.commit()
	_bb_quads[idx] = m
	return m

func _get_or_build_building_mesh(style_id: int, rng: RandomNumberGenerator) -> ArrayMesh:
	var variant := rng.randi() % 3
	var key := style_id * 10 + variant
	if _building_meshes.has(key):
		return _building_meshes[key]

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var w := 26.0
	var d := 26.0
	var ground_h := 5.2
	var upper_h := 16.0 + float(variant) * 5.0
	var upper_row := 1
	var upper_col := variant % 4

	match style_id:
		0: # Glass & Steel Mid-Rise
			upper_row = 1
			upper_h = 20.0 + float(variant) * 6.0
		1: # Urban Brick & Concrete Commercial Block
			upper_row = 2
			upper_h = 14.0 + float(variant) * 4.5
		2: # Corner Commercial Plaza
			w = 24.0; d = 24.0
			upper_row = 2 if variant % 2 == 0 else 3
			upper_h = 11.0 + float(variant) * 3.5
		3: # Corporate Concrete & Ribbon Glass Tower
			upper_row = 3
			upper_col = variant % 2
			upper_h = 24.0 + float(variant) * 6.0

	# 1. Ground-floor commercial storefront podium (Row 0)
	_add_uv_box(st, Vector3(0.0, ground_h * 0.5, 0.0), Vector3(w, ground_h, d), 0, style_id % 4, 2, 1)
	# Entrance canopy overhang on front & back
	_add_uv_box(st, Vector3(0.0, ground_h - 0.3, d * 0.5 + 1.1), Vector3(w * 0.72, 0.35, 2.2), 3, 3, 1, 1)
	_add_uv_box(st, Vector3(0.0, ground_h - 0.3, -d * 0.5 - 1.1), Vector3(w * 0.72, 0.35, 2.2), 3, 3, 1, 1)

	# 2. Upper floors tower (slightly set back for architectural depth)
	var uw := w - 1.6
	var ud := d - 1.6
	var tiles_y := maxi(2, int(round(upper_h / 6.5)))
	_add_uv_box(st, Vector3(0.0, ground_h + upper_h * 0.5, 0.0), Vector3(uw, upper_h, ud), upper_row, upper_col, 2, tiles_y)

	# 3. Parapet cornice & rooftop HVAC penthouse (Row 3, Col 2/3)
	var top_y := ground_h + upper_h
	_add_uv_box(st, Vector3(0.0, top_y + 0.45, 0.0), Vector3(uw + 0.8, 0.9, ud + 0.8), 3, 2, 1, 1)
	_add_uv_box(st, Vector3(3.0, top_y + 2.1, -2.0), Vector3(7.0, 2.4, 6.0), 3, 3, 1, 1)

	st.generate_normals()
	st.generate_tangents()
	var mesh := st.commit()
	_building_meshes[key] = mesh
	return mesh

func _add_uv_box(st: SurfaceTool, center: Vector3, size: Vector3, row: int, col: int, rep_x: int, rep_y: int) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var u0 := float(col) * 0.25 + 0.003
	var u1 := float(col + 1) * 0.25 - 0.003
	var v0 := float(row) * 0.25 + 0.003
	var v1 := float(row + 1) * 0.25 - 0.003

	# Front (+Z), Back (-Z), Right (+X), Left (-X), Top (+Y)
	var faces := [
		[Vector3(0,0,1),  Vector3(-hx,-hy, hz), Vector3( hx,-hy, hz), Vector3( hx, hy, hz), Vector3(-hx, hy, hz)],
		[Vector3(0,0,-1), Vector3( hx,-hy,-hz), Vector3(-hx,-hy,-hz), Vector3(-hx, hy,-hz), Vector3( hx, hy,-hz)],
		[Vector3(1,0,0),  Vector3( hx,-hy, hz), Vector3( hx,-hy,-hz), Vector3( hx, hy,-hz), Vector3( hx, hy, hz)],
		[Vector3(-1,0,0), Vector3(-hx,-hy,-hz), Vector3(-hx,-hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, hy,-hz)],
		[Vector3(0,1,0),  Vector3(-hx, hy, hz), Vector3( hx, hy, hz), Vector3( hx, hy,-hz), Vector3(-hx, hy,-hz)]
	]

	for f_idx in range(faces.size()):
		var f: Array = faces[f_idx]
		var nrm: Vector3 = f[0]
		var p0: Vector3 = center + f[1]
		var p1: Vector3 = center + f[2]
		var p2: Vector3 = center + f[3]
		var p3: Vector3 = center + f[4]
		# Top face uses rooftop tile (Row 3, Col 2)
		var fu0 := u0 if f_idx < 4 else (2.0 * 0.25 + 0.005)
		var fu1 := u1 if f_idx < 4 else (3.0 * 0.25 - 0.005)
		var fv0 := v0 if f_idx < 4 else (3.0 * 0.25 + 0.005)
		var fv1 := v1 if f_idx < 4 else (4.0 * 0.25 - 0.005)

		# Tile vertically/horizontally by subdividing UV cleanly inside the atlas cell?
		# Since atlas cell is a sub-rect, keep UV within [fu0..fu1, fv0..fv1] so there is zero atlas bleeding!
		st.set_normal(nrm)
		st.set_uv(Vector2(fu0, fv1)); st.add_vertex(p0)
		st.set_uv(Vector2(fu1, fv1)); st.add_vertex(p1)
		st.set_uv(Vector2(fu1, fv0)); st.add_vertex(p2)
		st.set_uv(Vector2(fu0, fv1)); st.add_vertex(p0)
		st.set_uv(Vector2(fu1, fv0)); st.add_vertex(p2)
		st.set_uv(Vector2(fu0, fv0)); st.add_vertex(p3)
