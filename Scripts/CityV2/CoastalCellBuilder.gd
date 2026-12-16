class_name CoastalCellBuilder
extends CityCellBuilder

## Extends CityCellBuilder (leaving original CityCellBuilder.gd untouched) to provide:
## - Grand Marina & Harbor along East Waterfront (gx == 19, gz in 3..12) with continuous quay,
##   walkable piers, finger docks, yacht berths, moored vessels, lighthouse & harbor pavilion
## - Sloped walkable sandy beaches with wet-sand shoreline transition on non-marina coastal cells
## - Connected coastal boardwalk/corniche with open beach/pier access, railings, benches & lanterns
## - Safe low water-edge boundary only in deep water (never blocking beaches or pier ends)

var _coastal_inited := false
var _sand_mat: StandardMaterial3D
var _wet_sand_mat: StandardMaterial3D
var _boardwalk_mat: StandardMaterial3D
var _umbrella_mat: StandardMaterial3D
var _yacht_hull_mat: ShaderMaterial
var _yacht_trim_mat: ShaderMaterial
var _sand_mesh: BoxMesh

func ensure_coastal_initialized() -> void:
	ensure_initialized()
	if _coastal_inited:
		return
	_coastal_inited = true
	_init_coastal_materials()

func _init_coastal_materials() -> void:
	# 1. Procedural golden coastal sand texture (256x256, zero external assets)
	var noise := FastNoiseLite.new()
	noise.seed = 20261128
	noise.frequency = 0.095
	var img := Image.create(256, 256, false, Image.FORMAT_RGB8)
	for y in range(256):
		for x in range(256):
			var n := noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var ripple := sin(float(y) * 0.28 + n * 2.5) * 0.025
			var r := clampf(0.86 + (n - 0.5) * 0.10 + ripple, 0.0, 1.0)
			var g := clampf(0.78 + (n - 0.5) * 0.09 + ripple, 0.0, 1.0)
			var b := clampf(0.60 + (n - 0.5) * 0.08 + ripple * 0.8, 0.0, 1.0)
			img.set_pixel(x, y, Color(r, g, b))
	var sand_tex := ImageTexture.create_from_image(img)

	# P13: photographic coast_sand_01 (Poly Haven CC0) replaces the
	# procedural noise sand; procedural texture kept as fallback name.
	_sand_mat = StandardMaterial3D.new()
	_sand_mat.albedo_texture = load("res://Assets/City/Realistic/sand_albedo.png")
	_sand_mat.normal_enabled = true
	_sand_mat.normal_texture = load("res://Assets/City/Realistic/sand_normal.png")
	_sand_mat.normal_scale = 0.55
	_sand_mat.roughness = 0.95
	_sand_mat.metallic = 0.0
	_sand_mat.metallic_specular = 0.12
	_sand_mat.uv1_scale = Vector3(8.0, 8.0, 1.0)

	_wet_sand_mat = StandardMaterial3D.new()
	_wet_sand_mat.albedo_texture = _sand_mat.albedo_texture
	_wet_sand_mat.normal_enabled = true
	_wet_sand_mat.normal_texture = _sand_mat.normal_texture
	_wet_sand_mat.normal_scale = 0.35
	_wet_sand_mat.albedo_color = Color(0.58, 0.54, 0.47)
	_wet_sand_mat.roughness = 0.30
	_wet_sand_mat.metallic_specular = 0.50
	_wet_sand_mat.uv1_scale = Vector3(8.0, 8.0, 1.0)

	# 2. Procedural staggered-plank coastal timber boardwalk texture (512x256, zero repetition)
	var wood_noise := FastNoiseLite.new()
	wood_noise.seed = 90210
	wood_noise.frequency = 0.055
	var w_img := Image.create(512, 256, false, Image.FORMAT_RGB8)
	for y in range(256):
		var plank_row := int(y / 32)
		var h_seam := (y % 32) < 2
		var row_offset := (plank_row * 173) % 256
		for x in range(512):
			var px := (x + row_offset) % 256
			var v_seam := px < 2
			var plank_id := plank_row * 2 + int((x + row_offset) / 256)
			var plank_shift := float((plank_id * 53) % 13) * 0.011 - 0.065
			var grain := wood_noise.get_noise_2d(float(x) * 0.18, float(y) * 1.8) * 0.075
			var shade := -0.16 if (h_seam or v_seam) else (grain + plank_shift)
			var r := clampf(0.54 + shade, 0.0, 1.0) # P7-6 weathered boardwalk
			var g := clampf(0.48 + shade * 0.85, 0.0, 1.0)
			var b := clampf(0.42 + shade * 0.70, 0.0, 1.0)
			w_img.set_pixel(x, y, Color(r, g, b))
	var wood_tex := ImageTexture.create_from_image(w_img)

	_boardwalk_mat = StandardMaterial3D.new()
	_boardwalk_mat.albedo_texture = wood_tex
	_boardwalk_mat.roughness = 0.82
	_boardwalk_mat.metallic = 0.0
	_boardwalk_mat.metallic_specular = 0.20
	_boardwalk_mat.uv1_scale = Vector3(6.0, 2.0, 1.0)

	_umbrella_mat = StandardMaterial3D.new()
	# Item 6: vertex colours tint promenade flower carpets in the
	# umbrella batch; umbrellas themselves stay white-tinted red.
	_umbrella_mat.vertex_color_use_as_albedo = true
	_umbrella_mat.albedo_color = Color(0.70, 0.32, 0.26) # P13 sun-faded canvas
	_umbrella_mat.roughness = 0.72
	_umbrella_mat.metallic_specular = 0.15

	# Lightweight GPU wave-bobbing shader for moored marina yachts & boats (0.00ms CPU cost)
	var boat_sh := Shader.new()
	boat_sh.code = """
shader_type spatial;
render_mode cull_back, specular_schlick_ggx;
uniform vec3 base_color : source_color = vec3(0.95, 0.96, 0.98);
uniform float metallic_val = 0.14;
uniform float rough_val = 0.22;
void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float heave = sin(wp.x * 0.085 + wp.z * 0.042 + TIME * 0.95) * 0.040
				+ cos(wp.z * 0.095 - wp.x * 0.035 + TIME * 0.80) * 0.035;
	VERTEX.y += heave;
}
void fragment() {
	ALBEDO = base_color;
	METALLIC = metallic_val;
	ROUGHNESS = rough_val;
}
"""
	_yacht_hull_mat = ShaderMaterial.new()
	_yacht_hull_mat.shader = boat_sh
	_yacht_hull_mat.set_shader_parameter("base_color", Color(0.95, 0.96, 0.98))
	_yacht_hull_mat.set_shader_parameter("metallic_val", 0.14)
	_yacht_hull_mat.set_shader_parameter("rough_val", 0.22)

	_yacht_trim_mat = ShaderMaterial.new()
	_yacht_trim_mat.shader = boat_sh
	_yacht_trim_mat.set_shader_parameter("base_color", Color(0.10, 0.22, 0.36))
	_yacht_trim_mat.set_shader_parameter("metallic_val", 0.45)
	_yacht_trim_mat.set_shader_parameter("rough_val", 0.18)

	_sand_mesh = BoxMesh.new()
	_sand_mesh.size = Vector3(100.0, 0.6, 56.0)

## Polish2 item4: staged build (see CityCellBuilder.begin_cell_build).
## Special coastal cells (reserved/plaza/marina/beach) build in one step;
## standard cells run the 5 base phases plus one coastal-extras phase.
func begin_cell_build(cell: CityGridData.CellData, world_center: Vector3, grid_data: CityGridData = null) -> Dictionary:
	var job := super.begin_cell_build(cell, world_center, grid_data)
	job["coastal_phase"] = 0
	return job

func step_cell_build(job: Dictionary) -> bool:
	if job.get("done", false):
		return true
	if int(job.get("coastal_phase", 0)) == 0:
		var special := _build_special_cell(job["cell"], job["world_center"])
		if special != null:
			job["root"] = special
			job["done"] = true
			return true
		job["coastal_phase"] = 1
	if int(job["coastal_phase"]) == 1:
		if super.step_cell_build(job):
			job["coastal_phase"] = 2
			job["done"] = false # base done; coastal extras still pending
		return false
	# coastal extras phase
	var cell: CityGridData.CellData = job["cell"]
	var root: Node3D = job["root"]
	if cell.gz == 0 or cell.gx == 19:
		_add_coastal_promenade_strip(root, cell)
	if (cell.gx == 0 and cell.gz > 0) or (cell.gz == 19 and cell.gx < 19):
		_add_outskirt_boundaries(root, cell)
	if cell.gx == 19 and cell.gz == 17:
		_add_east_road_end_turnaround(root)
	job["done"] = true
	return true

func build_cell(cell: CityGridData.CellData, world_center: Vector3, grid_data: CityGridData = null) -> Node3D:
	var job := begin_cell_build(cell, world_center, grid_data)
	while not step_cell_build(job):
		pass
	return job["root"]

## Reserved/plaza/marina/beach cells; null for standard cells.
func _build_special_cell(cell: CityGridData.CellData, world_center: Vector3) -> Node3D:
	ensure_coastal_initialized()

	# Task 17.15.2 + 17.16: Reserve North Waterfront cells (gx in 4..7, gz in 0..1) for CoastalDistrictModule
	# and Resort Villas cells (gx in 10..11, gz == 1) for CoastalResortVillasModule.
	if (cell.gx >= 4 and cell.gx <= 7 and cell.gz >= 0 and cell.gz <= 1) or (cell.gx >= 10 and cell.gx <= 11 and cell.gz == 1):
		var reserved := Node3D.new()
		reserved.name = "ReservedCoastalDistrict_%d_%d" % [cell.gx, cell.gz]
		reserved.position = world_center
		var sb := StaticBody3D.new()
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(100.0, 1.0, 100.0)
		col.shape = box
		col.position = Vector3(0.0, -0.5, 0.0)
		sb.add_child(col)
		reserved.add_child(sb)
		return reserved

	# Task 17.24 Experimental Integration: Reserve Downtown plaza cell (10,7) for Atlanta Office Building
	if cell.gx == 10 and cell.gz == 7:
		var plaza := Node3D.new()
		plaza.name = "ReservedDowntownPlaza_10_7"
		plaza.position = world_center
		var deck := MeshInstance3D.new()
		var dbox := BoxMesh.new()
		dbox.size = Vector3(100.0, 0.2, 100.0)
		deck.mesh = dbox
		deck.position = Vector3(0.0, -0.09, 0.0)
		deck.material_override = _sidewalk_mat
		deck.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # PERF WS-C flat deck
		plaza.add_child(deck)
		var psb := StaticBody3D.new()
		var pcol := CollisionShape3D.new()
		var pbox := BoxShape3D.new()
		pbox.size = Vector3(100.0, 1.0, 100.0)
		pcol.shape = pbox
		pcol.position = Vector3(0.0, -0.5, 0.0)
		psb.add_child(pcol)
		plaza.add_child(psb)
		return plaza

	# East Waterfront Grand Marina zone: gx == 19, gz in [3..12] right beside Luxury Skyline
	if cell.is_coastal_water and cell.gx == 19 and cell.gz >= 3 and cell.gz <= 12:
		return _build_grand_marina_cell(cell, world_center)

	# Other coastal water cells: reachable sandy beach + boardwalk + shoreline transition
	if cell.is_coastal_water:
		return _build_reachable_beach_cell(cell, world_center)
	return null

## Builds a Grand Marina & Harbor cell (gx == 19, gz in 3..12) with continuous quay,
## walkable piers, finger docks, moored yachts, lanterns, benches & harbor landmarks.
func _build_grand_marina_cell(cell: CityGridData.CellData, world_center: Vector3) -> Node3D:
	var root := Node3D.new()
	root.name = "GrandMarina_%d_%d" % [cell.gx, cell.gz]
	root.position = world_center

	# Rotate -90 deg so local +Z faces landward (-X, toward gx=18) and local -Z faces East ocean (+X)
	var yaw := -90.0
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), Vector3.ZERO)

	var st_quay := _begin_st()
	var st_deck := _begin_st()
	var st_m := _begin_st()
	var st_led := _begin_st()
	# Phase A: prime the LED batch with a vertex colour (SurfaceTool
	# format lock — see CityCellBuilder.build_cell); lantern pools mark
	# their vertices dark for the shared LED night shader.
	st_led.set_color(Color.WHITE)
	var st_wd := _begin_st()
	var st_bark := _begin_st()
	var st_palm := _begin_st()
	var st_hull := _begin_st()
	var st_trim := _begin_st()
	var st_crown := _begin_st()

	# 1. Continuous Marina Quay Promenade (local z = +36 to +50, width 100m, top y = +0.28)
	_add_textured_box_xf(st_quay, xf, Vector3(0.0, -0.22, 43.0), Vector3(100.0, 1.0, 14.0))
	# Quay seawall edge trim (wood/stone cap)
	_add_textured_box_xf(st_deck, xf, Vector3(0.0, 0.30, 36.4), Vector3(100.0, 0.14, 1.0))
	# Walkable quay collision (top y = +0.28)
	_add_oriented_col(root, xf * Vector3(0.0, -0.22, 43.0), yaw, Vector3(100.0, 1.0, 14.0), "MarinaQuayCol")

	# Quay railings with wide open center gap (x in [-4, +4]) for Main Pier access
	for rx in [-46.0, -34.0, -22.0, -10.0, 10.0, 22.0, 34.0, 46.0]:
		_add_box_xf(st_m, xf, Vector3(rx, 0.80, 36.4), Vector3(0.16, 0.90, 0.16))
	_add_box_xf(st_m, xf, Vector3(-27.0, 1.18, 36.4), Vector3(44.0, 0.08, 0.08))
	_add_box_xf(st_m, xf, Vector3( 27.0, 1.18, 36.4), Vector3(44.0, 0.08, 0.08))

	# Quay coastal lanterns, benches & palm planters
	for lx in [-36.0, -14.0, 14.0, 36.0]:
		_append_coastal_lantern(st_m, st_led, xf * Vector3(lx, 0.28, 38.2), yaw + 180.0)
	for bx in [-24.0, 24.0]:
		_append_bench(st_wd, st_m, xf * Vector3(bx, 0.28, 39.2), yaw)
	for px in [-42.0, 42.0]:
		_add_box_xf(st_quay, xf, Vector3(px, 0.48, 46.0), Vector3(2.8, 0.45, 2.8))
		_append_palm_tree(st_bark, st_palm, xf * Vector3(px, 0.65, 46.0), 1.05)

	# 2. Harbor Special Facilities vs Standard Yacht Pier
	var is_lighthouse := (cell.gz == 3)
	var is_ferry_terminal := (cell.gz == 8)
	var is_pavilion := (cell.gz == 5 or cell.gz == 10)

	# Main Pier (wider 9m for Ferry Terminal, 5.2m standard, extending from z=+36 to z=-16)
	var pier_w := 9.0 if is_ferry_terminal else 5.2
	_add_textured_box_xf(st_deck, xf, Vector3(0.0, 0.32, 10.0), Vector3(pier_w, 0.24, 52.0))
	# Smooth transition ramp from Quay (y=0.28) to Main Pier (y=0.44)
	_add_textured_box_xf(st_deck, xf, Vector3(0.0, 0.35, 36.2), Vector3(pier_w, 0.18, 1.8))
	# Pier pilings down into ocean bed
	for pz in [30.0, 18.0, 6.0, -6.0, -15.0]:
		_add_box_xf(st_m, xf, Vector3(-pier_w * 0.42, -0.45, pz), Vector3(0.36, 1.6, 0.36))
		_add_box_xf(st_m, xf, Vector3( pier_w * 0.42, -0.45, pz), Vector3(0.36, 1.6, 0.36))
		# Low pier edge lanterns & mooring bollards
		_add_box_xf(st_m, xf, Vector3(-pier_w * 0.45, 0.65, pz), Vector3(0.22, 0.45, 0.22))
		_add_box_xf(st_led, xf, Vector3(-pier_w * 0.45, 0.90, pz), Vector3(0.18, 0.14, 0.18))
		_add_box_xf(st_m, xf, Vector3( pier_w * 0.45, 0.65, pz), Vector3(0.22, 0.45, 0.22))
		_add_box_xf(st_led, xf, Vector3( pier_w * 0.45, 0.90, pz), Vector3(0.18, 0.14, 0.18))

	# Walkable Main Pier Collision
	_add_oriented_col(root, xf * Vector3(0.0, 0.04, 10.0), yaw, Vector3(pier_w, 0.80, 53.0), "MainPierCol")
	# P10 WS2: pier deck top (0.44) stood 0.16 m above the quay
	# (0.28) as a vertical lip across the pier root. Sloped ramp
	# collider over the visual transition strip.
	_add_oriented_col(root, xf * Vector3(0.0, 0.10, 37.6), yaw,
		Vector3(pier_w, 0.55, 3.4), "MainPierRampCol",
		rad_to_deg(atan2(0.16, 3.4)))

	if is_lighthouse:
		# North Harbor Lighthouse at pier tip (built with static stone/metal/crown so it stays rock-solid)
		_add_box_xf(st_quay, xf, Vector3(0.0, 0.55, -14.0), Vector3(8.5, 1.2, 8.5))
		_add_tapered_cylinder(st_quay, xf * Vector3(0.0, 1.15, -14.0), 2.8, 1.8, 16.0, 10, false)
		_add_tapered_cylinder(st_m, xf * Vector3(0.0, 17.15, -14.0), 2.3, 2.3, 1.0, 10, false)
		_add_tapered_cylinder(st_crown, xf * Vector3(0.0, 18.15, -14.0), 1.5, 1.5, 2.4, 8, false)
		_add_tapered_cylinder(st_m, xf * Vector3(0.0, 20.55, -14.0), 1.8, 0.1, 2.2, 8, false)
		_add_oriented_col(root, xf * Vector3(0.0, 4.0, -14.0), yaw, Vector3(7.6, 8.0, 7.6), "LighthouseCol")
	elif is_ferry_terminal:
		# Passenger Ferry Boarding Canopy + Moored Tourist Passenger Vessel
		_add_box_xf(st_m, xf, Vector3(-3.8, 2.2, 22.0), Vector3(0.3, 4.0, 0.3))
		_add_box_xf(st_m, xf, Vector3( 3.8, 2.2, 22.0), Vector3(0.3, 4.0, 0.3))
		_add_box_xf(st_m, xf, Vector3(-3.8, 2.2,  6.0), Vector3(0.3, 4.0, 0.3))
		_add_box_xf(st_m, xf, Vector3( 3.8, 2.2,  6.0), Vector3(0.3, 4.0, 0.3))
		_add_box_xf(st_trim, xf, Vector3(0.0, 4.2, 14.0), Vector3(9.4, 0.35, 18.0))
		# Moored 24m Tourist Cruiser along north side of ferry pier
		_append_moored_vessel(st_hull, st_trim, st_crown, xf * Vector3(-11.0, -0.35, 6.0), yaw, 2)
		_add_oriented_col(root, xf * Vector3(-11.0, 1.2, 6.0), yaw, Vector3(7.0, 3.5, 24.0), "FerryVesselCol")
	else:
		# Finger Docks + Moored Yachts / Sailboats in slips
		var finger_zs := [20.0, 2.0, -13.0]
		for fi in range(finger_zs.size()):
			var fz: float = finger_zs[fi]
			# Left & Right finger docks extending 15m from main pier
			for side in [-1.0, 1.0]:
				var fx: float = side * (pier_w * 0.5 + 7.5)
				_add_box_xf(st_deck, xf, Vector3(fx, 0.32, fz), Vector3(15.0, 0.22, 2.4))
				_add_box_xf(st_m, xf, Vector3(fx + side * 6.5, -0.45, fz), Vector3(0.28, 1.6, 0.28))
				_add_box_xf(st_m, xf, Vector3(fx + side * 6.5, 0.62, fz), Vector3(0.20, 0.40, 0.20))
				_add_oriented_col(root, xf * Vector3(fx, 0.04, fz), yaw, Vector3(15.0, 0.80, 2.4), "FingerDockCol_%d_%d" % [fi, int(side)])

			# Moor yachts in the slips between finger docks + mooring ropes
			if fi < 2:
				var slip_z := fz - 8.5
				var v_type_l := (cell.gz + fi) % 2 # 0 = Motor Yacht, 1 = Sailboat
				var v_type_r := (cell.gz + fi + 1) % 2
				_append_moored_vessel(st_hull, st_trim, st_crown, xf * Vector3(-11.5, -0.35, slip_z), yaw + 90.0, v_type_l)
				_add_box_xf(st_m, xf, Vector3(-6.2, 0.55, slip_z + 3.2), Vector3(0.06, 0.06, 5.2)) # Mooring line
				_add_oriented_col(root, xf * Vector3(-11.5, 1.0, slip_z), yaw + 90.0, Vector3(4.5, 2.8, 14.0), "YachtColL_%d" % fi)
				if (cell.gz + fi) % 3 != 0:
					_append_moored_vessel(st_hull, st_trim, st_crown, xf * Vector3(11.5, -0.35, slip_z), yaw - 90.0, v_type_r)
					_add_box_xf(st_m, xf, Vector3(6.2, 0.55, slip_z + 3.2), Vector3(0.06, 0.06, 5.2))
					_add_oriented_col(root, xf * Vector3(11.5, 1.0, slip_z), yaw - 90.0, Vector3(4.5, 2.8, 14.0), "YachtColR_%d" % fi)

	if is_pavilion:
		# Architectural Yacht Club & Waterfront Cafe Pavilion (stone walls + glass bays + timber pergola, no solid blue box)
		_add_textured_box_xf(st_quay, xf, Vector3(-20.0, 0.42, 43.0), Vector3(11.4, 0.30, 8.0))
		# Stone back & side walls with glass front bay & central doorway frame
		_add_textured_box_xf(st_quay, xf, Vector3(-20.0, 2.0, 45.8), Vector3(8.2, 3.1, 0.5))
		_add_textured_box_xf(st_quay, xf, Vector3(-23.85, 2.0, 43.5), Vector3(0.5, 3.1, 4.6))
		_add_textured_box_xf(st_quay, xf, Vector3(-16.15, 2.0, 43.5), Vector3(0.5, 3.1, 4.6))
		# Recessed tinted glass front panels flanking central entrance
		_add_box_xf(st_trim, xf, Vector3(-22.2, 1.85, 41.3), Vector3(2.4, 2.5, 0.18))
		_add_box_xf(st_trim, xf, Vector3(-17.8, 1.85, 41.3), Vector3(2.4, 2.5, 0.18))
		_add_box_xf(st_quay, xf, Vector3(-20.0, 3.2, 41.3), Vector3(8.2, 0.65, 0.35))
		# Stone colonnade pillars + timber pergola roof overhang
		for cx_p in [-24.5, -21.5, -18.5, -15.5]:
			_add_textured_box_xf(st_quay, xf, Vector3(cx_p, 2.1, 39.6), Vector3(0.45, 3.4, 0.45))
		_add_textured_box_xf(st_deck, xf, Vector3(-20.0, 3.9, 42.4), Vector3(11.8, 0.28, 8.2))
		_add_box_xf(st_crown, xf, Vector3(-20.0, 4.10, 38.4), Vector3(11.8, 0.14, 0.20))
		# Outdoor waterfront cafe tables & parasols in front of pavilion
		for tx_p in [-23.0, -17.0]:
			_add_box_xf(st_wd, xf, Vector3(tx_p, 1.05, 40.3), Vector3(1.2, 0.08, 1.2))
			_add_box_xf(st_m, xf, Vector3(tx_p, 0.72, 40.3), Vector3(0.14, 0.65, 0.14))
			_add_box_xf(st_m, xf, Vector3(tx_p, 1.85, 40.3), Vector3(0.08, 1.65, 0.08))
			_add_tapered_cylinder(st_crown, xf * Vector3(tx_p, 2.55, 40.3), 1.45, 0.10, 0.45, 8, false)
		# Harbor life-ring posts along quay edge
		for lrx in [-10.0, 10.0]:
			_add_tapered_cylinder(st_led, xf * Vector3(lrx, 0.92, 36.25), 0.34, 0.34, 0.12, 8, false)
		_add_oriented_col(root, xf * Vector3(-20.0, 1.9, 43.5), yaw, Vector3(8.2, 3.4, 4.6), "HarborPavilionCol")

	# Commit batched marina geometry
	_commit_batch(root, st_quay, _concrete_mat, "Batch_MarinaQuay", 360.0)
	_commit_batch(root, st_deck, _boardwalk_mat, "Batch_MarinaDecks", 340.0)
	_commit_batch(root, st_m, _metal_mat, "Batch_MarinaHardware", 200.0)
	_commit_batch(root, st_led, _lamp_led_mat, "Batch_MarinaLanterns", 200.0)
	_commit_batch(root, st_wd, _wood_mat, "Batch_MarinaBenches", 170.0)
	_commit_batch(root, st_bark, _bark_mat, "Batch_MarinaPalmsBark", 260.0)
	_commit_batch(root, st_palm, _palm_frond_mat, "Batch_MarinaPalmsFrond", 260.0)
	_commit_batch(root, st_hull, _yacht_hull_mat, "Batch_MarinaYachtHulls", 380.0)
	_commit_batch(root, st_trim, _yacht_trim_mat, "Batch_MarinaYachtTrim", 360.0)
	_commit_batch(root, st_crown, _luxury_crown_mat, "Batch_MarinaAccents", 360.0)

	# Deep water safety boundary just past the main pier tip (local
	# z = -17.5m; the pier deck ends at -16.5m). It previously sat at -22m,
	# leaving a gap where a car could drive off the pier end into the sea
	# before reaching the barrier. The hero can still walk to all pier ends.
	_add_oriented_col(root, xf * Vector3(0.0, 0.8, -17.5), yaw, Vector3(100.0, 2.6, 2.0), "DeepWaterEdgeCol")
	return root

## Appends a moored procedural vessel (0 = Luxury Motor Yacht, 1 = Sailing Yacht, 2 = Tourist Cruiser)
func _append_moored_vessel(st_hull: SurfaceTool, st_trim: SurfaceTool, st_glow: SurfaceTool, pos: Vector3, yaw_deg: float, v_type: int) -> void:
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), pos)
	match v_type:
		0: # Sculpted Luxury Motor Yacht (~15m)
			# Main hull + flared swim platform + tapered multi-step bow
			_add_box_xf(st_hull, xf, Vector3(0.0, 0.55, 0.4), Vector3(3.8, 1.1, 10.2))
			_add_box_xf(st_hull, xf, Vector3(0.0, 0.25, 5.9), Vector3(3.4, 0.4, 1.4))  # Swim platform
			_add_box_xf(st_hull, xf, Vector3(0.0, 0.65, -5.8), Vector3(2.8, 1.1, 2.6)) # Mid bow
			_add_box_xf(st_hull, xf, Vector3(0.0, 0.74, -7.8), Vector3(1.5, 1.0, 1.8)) # Pointed bow tip
			# Dark tinted wrap-around cabin glass + white superstructure
			_add_box_xf(st_trim, xf, Vector3(0.0, 1.38, 0.5), Vector3(3.0, 0.72, 6.2))
			_add_box_xf(st_trim, xf, Vector3(0.0, 1.32, -3.1), Vector3(2.2, 0.62, 1.5)) # Sloped windshield
			_add_box_xf(st_hull, xf, Vector3(0.0, 1.92, 1.0), Vector3(2.6, 0.36, 4.6))  # Flybridge roof
			_add_box_xf(st_hull, xf, Vector3(0.0, 2.55, 2.8), Vector3(2.4, 0.90, 0.35)) # Radar arch
			_add_box_xf(st_glow, xf, Vector3(0.0, 1.35, 5.5), Vector3(2.4, 0.20, 0.16)) # Stern accent light
		1: # Sculpted Sailing Yacht (~13m) with mast, boom & triangular sails
			_add_box_xf(st_hull, xf, Vector3(0.0, 0.48, 0.2), Vector3(3.2, 0.96, 8.8))
			_add_box_xf(st_hull, xf, Vector3(0.0, 0.56, -4.9), Vector3(2.2, 0.92, 2.2))
			_add_box_xf(st_hull, xf, Vector3(0.0, 0.64, -6.5), Vector3(1.1, 0.85, 1.4))
			_add_box_xf(st_trim, xf, Vector3(0.0, 1.15, 0.4), Vector3(2.2, 0.48, 3.8))  # Cabin
			_add_box_xf(st_trim, xf, Vector3(0.0, 5.9, -0.4), Vector3(0.16, 10.0, 0.16)) # Mast
			_add_box_xf(st_trim, xf, Vector3(0.0, 2.1, 1.6), Vector3(0.12, 0.12, 4.0))   # Boom
			# Triangular Mainsail & Jib
			var m0 := xf * Vector3(0.0, 2.2, -0.3)
			var m1 := xf * Vector3(0.0, 10.6, -0.3)
			var m2 := xf * Vector3(0.0, 2.2, 3.4)
			st_hull.set_normal((xf.basis * Vector3(1, 0, 0)).normalized())
			st_hull.add_vertex(m0); st_hull.add_vertex(m1); st_hull.add_vertex(m2)
			st_hull.set_normal((xf.basis * Vector3(-1, 0, 0)).normalized())
			st_hull.add_vertex(m0); st_hull.add_vertex(m2); st_hull.add_vertex(m1)
		2: # Multi-Deck Tourist Passenger Cruiser (~25m)
			_add_box_xf(st_hull, xf, Vector3(0.0, 0.9, 0.0), Vector3(6.4, 1.8, 18.0))
			_add_box_xf(st_hull, xf, Vector3(0.0, 1.0, -10.4), Vector3(4.2, 1.7, 3.8))
			_add_box_xf(st_hull, xf, Vector3(0.0, 1.08, -12.8), Vector3(2.0, 1.5, 2.0))
			_add_box_xf(st_trim, xf, Vector3(0.0, 2.35, 0.5), Vector3(5.4, 1.25, 13.0)) # Panoramic windows
			_add_box_xf(st_hull, xf, Vector3(0.0, 3.15, 0.5), Vector3(5.8, 0.35, 13.8)) # Upper deck
			_add_box_xf(st_trim, xf, Vector3(0.0, 3.85, -2.5), Vector3(4.2, 1.1, 4.8))  # Bridge
			_add_box_xf(st_glow, xf, Vector3(0.0, 3.38, 4.5), Vector3(4.8, 0.18, 6.2))  # Sun deck rim

## Builds a walkable beach + boardwalk + wet-sand shoreline transition for non-marina water cells.
func _build_reachable_beach_cell(cell: CityGridData.CellData, world_center: Vector3) -> Node3D:
	var root := Node3D.new()
	root.name = "CoastalBeach_%d_%d" % [cell.gx, cell.gz]
	root.position = world_center

	# Determine seaward orientation: North edge (gz == 0 -> -Z is ocean) or East edge (gx == 19 -> +X is ocean)
	var yaw := 0.0
	if cell.gx == 19 and cell.gz > 0:
		yaw = -90.0 # Rotate so local -Z faces +X (East ocean)
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), Vector3.ZERO)

	# 1. Walkable boardwalk strip on landward edge (local z = +45, width 100m, depth 10m)
	var st_bw := _begin_st()
	_add_textured_box_xf(st_bw, xf, Vector3(0.0, 0.14, 45.0), Vector3(100.0, 0.28, 10.0))
	# Short open safety bollards (never blocking beach access)
	var st_m := _begin_st()
	for bx in [-42.0, -24.0, 0.0, 24.0, 42.0]:
		_add_box_xf(st_m, xf, Vector3(bx, 0.58, 40.4), Vector3(0.22, 0.65, 0.22))
	_commit_batch(root, st_bw, _boardwalk_mat, "Batch_Boardwalk", 320.0)
	_commit_batch(root, st_m, _metal_mat, "Batch_CoastalBollards", 180.0)

	# Boardwalk collision
	_add_oriented_col(root, xf * Vector3(0.0, -0.20, 45.0), yaw, Vector3(100.0, 0.96, 10.0), "BoardwalkCol")

	# 2. Sloped sandy beach from boardwalk (z=+40, y=+0.22) into shallow water (z=-12, y=-0.65)
	var beach_len := 54.0
	# Round-10 Fix 1: the slope sign was INVERTED — with a positive angle the
	# sand surface rose toward the sea (+0.30 at the water edge), so the
	# water plane flooded a trough behind the boardwalk and the deep-water
	# barrier stood on a dry ridge past the shore. Negated, the surface
	# descends from the boardwalk (+0.22) to below the water plane, and the
	# waterline lands at local z ~= +1.7 as designed. The same variable
	# drives the sand mesh and BeachFloorCol, so both stay matched.
	var slope_rad := -atan2(0.87, beach_len) # gentle ~0.9 deg slope, descending seaward
	var beach_mi := MeshInstance3D.new()
	beach_mi.name = "SandyBeach"
	beach_mi.mesh = _sand_mesh
	beach_mi.material_override = _sand_mat
	beach_mi.transform = xf * Transform3D(Basis(Vector3.RIGHT, slope_rad), Vector3(0.0, -0.45, 14.0))
	beach_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(beach_mi)

	# Wet-sand shoreline transition strip where waves meet sand
	var st_wet := _begin_st()
	_add_box_xf(st_wet, xf, Vector3(0.0, -0.40, -1.5), Vector3(100.0, 0.22, 8.0))
	_commit_batch(root, st_wet, _wet_sand_mat, "Batch_WetSandShore", 300.0)

	# Matching sloped walkable beach collision
	var b_body := StaticBody3D.new()
	b_body.name = "BeachFloorCol"
	var b_col := CollisionShape3D.new()
	var b_shp := BoxShape3D.new()
	b_shp.size = Vector3(100.0, 0.8, beach_len + 2.0)
	b_col.shape = b_shp
	b_body.transform = xf * Transform3D(Basis(Vector3.RIGHT, slope_rad), Vector3(0.0, -0.55, 14.0))
	b_body.add_child(b_col)
	root.add_child(b_body)

	# 3. Subtle coastal details (palms + beach umbrellas batched)
	var st_bark := _begin_st()
	var st_palm := _begin_st()
	var st_umb := _begin_st()
	for px in [-32.0, 28.0]:
		_append_palm_tree(st_bark, st_palm, xf * Vector3(px, 0.12, 36.0), 1.05)
	# Phase 5: two more palms stepping down the sand toward the water,
	# so a beach cell reads as a grove (4 palms) instead of a pair.
	for px in [-8.0, 14.0]:
		_append_palm_tree(st_bark, st_palm, xf * Vector3(px, 0.05, 29.0), 1.0)
	for ux in [-16.0, 12.0]:
		_add_box_xf(st_m, xf, Vector3(ux, 1.15, 24.0), Vector3(0.10, 2.2, 0.10))
		_add_box_xf(st_umb, xf, Vector3(ux, 2.25, 24.0), Vector3(2.4, 0.25, 2.4))
	_commit_batch(root, st_bark, _bark_mat, "Batch_BeachPalmsBark", 260.0)
	_commit_batch(root, st_palm, _palm_frond_mat, "Batch_BeachPalmsFrond", 260.0)
	_commit_batch(root, st_umb, _umbrella_mat, "Batch_BeachUmbrellas", 190.0)

	# 4. Water-edge boundary AT the waterline (local z = +1.5m, where the
	# corrected slope crosses the water plane at z ~= +1.7): vehicles stop
	# with their nose at the wet-sand edge instead of driving into the sea.
	# It previously sat at z = -14 on the dry ridge left by the inverted
	# slope, ~16 m past the real waterline.
	_add_oriented_col(root, xf * Vector3(0.0, 0.8, 1.5), yaw, Vector3(100.0, 2.6, 2.0), "DeepWaterEdgeCol")

	return root

## Adds a continuous boardwalk + sloped beach + palms on North (gz == 0) & East (gx == 19) coastal road cells.

## Item 6: promenade flower planter — wooden box (wood batch), green
## foliage carpet + tinted flower quads (umbrella batch, vertex colour).
func _p6_promenade_flowers(cell: CityGridData.CellData, st_wd: SurfaceTool, st_umb: SurfaceTool, center: Vector3, size: Vector2) -> void:
	_add_box_xf(st_wd, Transform3D.IDENTITY, center + Vector3(0.0, 0.22, 0.0), Vector3(size.x, 0.44, size.y))
	_p6_tint_quad(st_umb, center + Vector3(0.0, 0.47, 0.0), size.x - 0.2, size.y - 0.2, 0.0, Color(0.25, 1.15, 0.35))
	for d in range(14):
		var hx := _p5_hash01(cell.gx, cell.gz, d + int(center.x + center.z), 731)
		var hz := _p5_hash01(cell.gx, cell.gz, d + int(center.x + center.z), 732)
		var p := center + Vector3((hx - 0.5) * (size.x - 0.35), 0.54 + hx * 0.08, (hz - 0.5) * (size.y - 0.35))
		var col: Color = _P6_FLOWERS[int(hz * 5.0) % 5]
		# Umbrella albedo is red; divide it out so tints read true.
		_p6_tint_quad(st_umb, p, 0.38, 0.38, hx * 90.0, Color(col.r / 0.86, col.g / 0.30, col.b / 0.22))

func _add_coastal_promenade_strip(root: Node3D, cell: CityGridData.CellData) -> void:
	# Clear any inland grass pads (y=0.12), villa meshes/colliders on seaward half,
	# and cell-origin wall AC/balcony batches whose seaward buildings were removed.
	for ch in root.get_children():
		if ch.name == "Batch_WallACUnits" or ch.name == "Batch_BalconyGlass":
			ch.queue_free()
		elif ch.name == "MeshInstance3D" or (ch is MeshInstance3D and ch.mesh == _asphalt_plane_mesh):
			# Keep base_ground only if we don't overlap beach, or shrink it landward
			if cell.gz == 0:
				ch.scale.z = 0.62
				ch.position.z = 19.0
			elif cell.gx == 19:
				ch.scale.x = 0.62
				ch.position.x = -19.0
		elif (cell.gz == 0 and ch.position.z < -12.0 and ch.position.y > 0.05) or (cell.gx == 19 and ch.position.x > 12.0 and ch.position.y > 0.05):
			if ch is MeshInstance3D or ch is StaticBody3D:
				ch.queue_free()

	var st_bw := _begin_st()
	var st_sd := _begin_st()
	var st_wet := _begin_st()
	var st_m := _begin_st()
	var st_led := _begin_st()
	# Phase A: prime the LED batch with a vertex colour (see marina note).
	st_led.set_color(Color.WHITE)
	var st_wd := _begin_st()
	var st_bark := _begin_st()
	var st_palm := _begin_st()
	var st_umb := _begin_st()
	# Item 6: prime vertex-colour format for flower/railing tints.
	st_m.set_color(Color.WHITE)
	st_umb.set_color(Color.WHITE)

	if cell.gz == 0:
		# North coastal road edge (z = -9 to -21 boardwalk, z = -21 to -50 sloped sandy beach)
		_add_textured_box_xf(st_bw, Transform3D.IDENTITY, Vector3(0.0, 0.14, -15.0), Vector3(100.0, 0.28, 12.0))
		var slope_n := atan2(0.58, 29.0)
		var xf_sand_n := Transform3D(Basis(Vector3.RIGHT, -slope_n), Vector3(0.0, -0.18, -35.5))
		_add_textured_box_xf(st_sd, xf_sand_n, Vector3.ZERO, Vector3(100.0, 0.36, 30.0))
		_add_textured_box_xf(st_wet, Transform3D.IDENTITY, Vector3(0.0, -0.40, -47.0), Vector3(100.0, 0.22, 6.0))

		for lx in [-42.0, -21.0, 0.0, 21.0, 42.0]:
			_add_box_xf(st_m, Transform3D.IDENTITY, Vector3(lx, 0.58, -20.5), Vector3(0.20, 0.60, 0.20))
		for lx in [-28.0, 28.0]:
			_append_coastal_lantern(st_m, st_led, Vector3(lx, 0.28, -13.5), 180.0)
		for bx in [-14.0, 14.0]:
			_append_bench(st_wd, st_m, Vector3(bx, 0.28, -14.2), 0.0)
		# Coastal palms, beach umbrellas & wooden sun loungers for continuous resort beach feel
		for px in [-34.0, 34.0]:
			_append_palm_tree(st_bark, st_palm, Vector3(px, 0.10, -24.0), 1.05)
		# Phase 5 (Vegetation): two boardwalk palms in wooden planters on
		# the promenade itself, at x=±20 — clear of the benches (±14),
		# lanterns (±28) and pergola (±3.2) — so the corniche's landward
		# edge carries the palm rhythm too, not only the sand. Planters
		# ride the wood batch like the marina's quay planters ride
		# concrete; palms stay visual-only as everywhere.
		for px in [-20.0, 20.0]:
			_add_box_xf(st_wd, Transform3D.IDENTITY, Vector3(px, 0.50, -13.8), Vector3(2.6, 0.44, 2.6))
			_append_palm_tree(st_bark, st_palm, Vector3(px, 0.66, -13.8), 1.0)
		for ux in [-18.0, 18.0]:
			_add_box_xf(st_m, Transform3D.IDENTITY, Vector3(ux, 0.95, -31.0), Vector3(0.10, 2.1, 0.10))
			_add_box_xf(st_umb, Transform3D.IDENTITY, Vector3(ux, 2.00, -31.0), Vector3(2.6, 0.22, 2.6))
			# Pair of wooden beach loungers beside each umbrella
			_add_box_xf(st_wd, Transform3D.IDENTITY, Vector3(ux - 1.1, 0.20, -30.5), Vector3(0.75, 0.22, 1.9))
			_add_box_xf(st_wd, Transform3D.IDENTITY, Vector3(ux + 1.1, 0.20, -30.5), Vector3(0.75, 0.22, 1.9))
		# Item 6: flower planters flanking the pergola (clear of the
		# benches at x=+-14 and palm planters at x=+-20) + iron railing
		# segments along the seaward boardwalk edge, gap at the walkway.
		for fx in [-7.5, 7.5]:
			_p6_promenade_flowers(cell, st_wd, st_umb, Vector3(fx, 0.28, -13.8), Vector2(3.4, 1.3))
		_p6_railing(st_m, Vector3(-7.0, 0.28, -20.3), 90.0, 6.0)
		_p6_railing(st_m, Vector3(7.0, 0.28, -20.3), 90.0, 6.0)
		# Wooden beach access walkway from boardwalk onto sand
		_add_textured_box_xf(st_bw, Transform3D.IDENTITY, Vector3(0.0, 0.12, -25.0), Vector3(3.2, 0.14, 10.0))
		# Coastal promenade shade pergola every 2nd North coast cell
		if cell.gx % 2 == 0:
			for px_g in [-3.2, 3.2]:
				_add_box_xf(st_m, Transform3D.IDENTITY, Vector3(px_g, 1.75, -13.0), Vector3(0.24, 3.2, 0.24))
				_add_box_xf(st_m, Transform3D.IDENTITY, Vector3(px_g, 1.75, -17.5), Vector3(0.24, 3.2, 0.24))
			_add_textured_box_xf(st_bw, Transform3D.IDENTITY, Vector3(0.0, 3.42, -15.25), Vector3(7.4, 0.20, 5.4))

		_add_oriented_col(root, Vector3(0.0, -0.20, -15.0), 0.0, Vector3(100.0, 0.96, 12.0), "PromenadeColN")
		# P10 WS2: beach collider now slopes WITH the visual sand
		# (top 0.29 at the boardwalk edge -> -0.29 at the water).
		# The old flat box (top 0.08) left a hidden 0.20 m wall at
		# the promenade face and sank wheels 0.21 m into the sand
		# visual at the landward edge — Ashraf's beach wedge photo:
		# bike on the sand could not climb back to the city.
		_add_oriented_col(root, Vector3(0.0, -0.40, -35.5), 0.0,
			Vector3(100.0, 0.80, 30.0), "BeachColN",
			-rad_to_deg(atan2(0.58, 29.0)))
		_add_oriented_col(root, Vector3(0.0, 0.80, -49.0), 0.0, Vector3(100.0, 2.6, 2.0), "DeepWaterEdgeN")

	if cell.gx == 19:
		# East coastal road edge (x = +9 to +21 boardwalk, x = +21 to +50 sloped sandy beach)
		_add_textured_box_xf(st_bw, Transform3D.IDENTITY, Vector3(15.0, 0.14, 0.0), Vector3(12.0, 0.28, 100.0))
		var slope_e := atan2(0.58, 29.0)
		var xf_sand_e := Transform3D(Basis(Vector3.FORWARD, slope_e), Vector3(35.5, -0.18, 0.0))
		_add_textured_box_xf(st_sd, xf_sand_e, Vector3.ZERO, Vector3(30.0, 0.36, 100.0))
		_add_textured_box_xf(st_wet, Transform3D.IDENTITY, Vector3(47.0, -0.40, 0.0), Vector3(6.0, 0.22, 100.0))

		for lz in [-42.0, -21.0, 0.0, 21.0, 42.0]:
			_add_box_xf(st_m, Transform3D.IDENTITY, Vector3(20.5, 0.58, lz), Vector3(0.20, 0.60, 0.20))
		for lz in [-28.0, 28.0]:
			_append_coastal_lantern(st_m, st_led, Vector3(13.5, 0.28, lz), -90.0)
		for bz in [-14.0, 14.0]:
			_append_bench(st_wd, st_m, Vector3(14.2, 0.28, bz), 90.0)
		for pz in [-34.0, 34.0]:
			_append_palm_tree(st_bark, st_palm, Vector3(24.0, 0.10, pz), 1.05)
		# Phase 5: east-promenade twin of the north boardwalk planters
		# (z=±20 — clear of benches at ±14 and lanterns at ±28).
		for pz in [-20.0, 20.0]:
			_add_box_xf(st_wd, Transform3D.IDENTITY, Vector3(13.8, 0.50, pz), Vector3(2.6, 0.44, 2.6))
			_append_palm_tree(st_bark, st_palm, Vector3(13.8, 0.66, pz), 1.0)

		# Item 6: east mirror of the north flower planters + railing.
		for fz in [-7.5, 7.5]:
			_p6_promenade_flowers(cell, st_wd, st_umb, Vector3(13.8, 0.28, fz), Vector2(1.3, 3.4))
		_p6_railing(st_m, Vector3(20.3, 0.28, -7.0), 0.0, 6.0)
		_p6_railing(st_m, Vector3(20.3, 0.28, 7.0), 0.0, 6.0)
		_add_oriented_col(root, Vector3(15.0, -0.20, 0.0), 0.0, Vector3(12.0, 0.96, 100.0), "PromenadeColE")
		# P10 WS2: east twin of the sloped BeachColN fix.
		_add_oriented_col(root, Vector3(35.5, -0.40, 0.0), 0.0,
			Vector3(30.0, 0.80, 100.0), "BeachColE",
			0.0, -rad_to_deg(atan2(0.58, 29.0)))
		_add_oriented_col(root, Vector3(49.0, 0.80, 0.0), 0.0, Vector3(2.0, 2.6, 100.0), "DeepWaterEdgeE")

	_commit_batch(root, st_bw, _boardwalk_mat, "Batch_Promenade", 320.0)
	_commit_batch(root, st_sd, _sand_mat, "Batch_CoastalSand", 340.0)
	_commit_batch(root, st_wet, _wet_sand_mat, "Batch_CoastalWetSand", 300.0)
	_commit_batch(root, st_m, _metal_mat, "Batch_PromenadeBollards", 180.0)
	_commit_batch(root, st_led, _lamp_led_mat, "Batch_StreetLampLEDs", 200.0)
	_commit_batch(root, st_wd, _wood_mat, "Batch_Benches", 170.0)
	_commit_batch(root, st_bark, _bark_mat, "Batch_CoastalPalmsBark", 260.0)
	_commit_batch(root, st_palm, _palm_frond_mat, "Batch_CoastalPalmsFrond", 260.0)
	_commit_batch(root, st_umb, _umbrella_mat, "Batch_CoastalUmbrellas", 190.0)

func _add_oriented_col(root: Node3D, pos: Vector3, yaw_deg: float, size: Vector3, col_name: String, pitch_deg: float = 0.0, roll_deg: float = 0.0) -> void:
	var body := StaticBody3D.new()
	body.name = col_name
	# P8-B3 swimming: deep-water edge barriers still stop CARS (the
	# round-10 sea-driving fix is untouched), but SeaLifeModule adds
	# a hero-only collision exception so the hero can wade/swim past.
	if col_name.begins_with("DeepWaterEdge"):
		body.add_to_group("sea_wall")
	body.position = pos
	body.rotation_degrees = Vector3(pitch_deg, yaw_deg, roll_deg)
	var col := CollisionShape3D.new()
	var shp := BoxShape3D.new()
	shp.size = size
	col.shape = shp
	body.add_child(col)
	root.add_child(body)

## Natural West (gx == 0) & South (gz == 19) boundaries: low coastal/port wall + treeline + safety collider.
func _add_outskirt_boundaries(root: Node3D, cell: CityGridData.CellData) -> void:
	var st_wall := _begin_st()
	var st_bark := _begin_st()
	var st_palm := _begin_st()
	var is_ind := cell.district == CityGridData.District.INDUSTRIAL

	if cell.gx == 0 and cell.gz > 0:
		_add_box_xf(st_wall, Transform3D.IDENTITY, Vector3(-48.5, 0.55, 0.0), Vector3(1.2, 1.1, 100.0))
		if not is_ind:
			for tz in [-34.0, -12.0, 12.0, 34.0]:
				_append_palm_tree(st_bark, st_palm, Vector3(-43.0, 0.0, tz), 1.0)
		# P10 WS2: collider inner face flush with the visual wall
		# (was 0.45 m of invisible wall inside the city, top 2.7).
		_add_oriented_col(root, Vector3(-48.6, 1.0, 0.0), 0.0, Vector3(1.4, 2.0, 100.0), "OutskirtColW")

	if cell.gz == 19 and cell.gx < 19:
		if cell.gx == 2:
			# P8-B2: Desert Highway gap in the south boundary wall
			# (x=-750 axis); wall + collider split around the road.
			for sx in [-32.0, 32.0]:
				_add_box_xf(st_wall, Transform3D.IDENTITY,
					Vector3(sx, 0.55, 48.5), Vector3(36.0, 1.1, 1.2))
				_add_oriented_col(root, Vector3(sx, 1.0, 48.6), 0.0,
					Vector3(36.0, 2.0, 1.4), "OutskirtColS")
		else:
			_add_box_xf(st_wall, Transform3D.IDENTITY, Vector3(0.0, 0.55, 48.5), Vector3(100.0, 1.1, 1.2))
			_add_oriented_col(root, Vector3(0.0, 1.0, 48.6), 0.0, Vector3(100.0, 2.0, 1.4), "OutskirtColS")
		if not is_ind:
			for tx in [-34.0, -12.0, 12.0, 34.0]:
				if cell.gx == 2 and absf(tx) < 20.0:
					continue # keep the highway gap clear
				_append_palm_tree(st_bark, st_palm, Vector3(tx, 0.0, 43.0), 1.0)

	_commit_batch(root, st_wall, _concrete_mat if is_ind else _boardwalk_mat, "Batch_OutskirtWall", 320.0)
	_commit_batch(root, st_bark, _bark_mat, "Batch_OutskirtTreesBark", 260.0)
	_commit_batch(root, st_palm, _palm_frond_mat, "Batch_OutskirtTreesFrond", 260.0)

## Intentional coastal turnaround plaza at (19, 17) transitioning onto East beach (19, 18).
func _add_east_road_end_turnaround(root: Node3D) -> void:
	var st_bw := _begin_st()
	var st_m := _begin_st()
	_add_box_xf(st_bw, Transform3D.IDENTITY, Vector3(0.0, 0.14, 14.0), Vector3(22.0, 0.28, 12.0))
	for bx in [-8.0, -3.0, 3.0, 8.0]:
		_add_box_xf(st_m, Transform3D.IDENTITY, Vector3(bx, 0.58, 19.5), Vector3(0.24, 0.65, 0.24))
	_commit_batch(root, st_bw, _boardwalk_mat, "Batch_TurnaroundPlaza", 260.0)
	_commit_batch(root, st_m, _metal_mat, "Batch_TurnaroundBollards", 180.0)
