class_name CoastalDistrictModule
extends Node3D

const FleetRegistry := preload("res://Scripts/CityV2/VehicleFleetRegistry.gd")
var static_replaced_count: int = 0
var static_added_bikes_count: int = 0

## Modular Task 17.15.2 Coastal District integrated additively into CityV2_CoastalTest.tscn.
## Contains Marina + 3x Building 12 + Road.003 + Building Base + Street Props + Seamless Road Bridge.
## Shares CityV2_CoastalTest's WorldEnvironment, DirectionalLight3D, OceanHorizonV2, and Player Cameras.

const MARINA_PATH := "res://Assets/CoastalDistrict/marina_optimized.tscn"
const ROAD_PATH := "res://Assets/CoastalDistrict/road_base_optimized.scn"
const B12_PATH := "res://Assets/CoastalDistrict/building_12_optimized.scn"
const PROPS_PATH := "res://Assets/CoastalDistrict/street_props_optimized.scn"

const DISTRICT_WORLD_POS := Vector3(-350.0, 0.0, -885.0)
const STREAM_VISIBILITY_DIST := 520.0

func _ready() -> void:
	position = DISTRICT_WORLD_POS
	_build_module()

func update_distance_culling(focus_pos: Vector3) -> void:
	var dist := Vector2(focus_pos.x - DISTRICT_WORLD_POS.x, focus_pos.z - DISTRICT_WORLD_POS.z).length()
	visible = dist <= STREAM_VISIBILITY_DIST

func _build_module() -> void:
	var marina_ps: PackedScene = load(MARINA_PATH)
	var road_ps: PackedScene = load(ROAD_PATH)
	var b12_ps: PackedScene = load(B12_PATH)
	var props_ps: PackedScene = load(PROPS_PATH)

	if marina_ps == null or road_ps == null or b12_ps == null or props_ps == null:
		push_error("CoastalDistrictModule: Failed to load one or more staged assets.")
		return

	# 1. Marina placed on North Waterfront side (-Z facing OceanHorizonV2)
	var marina: Node3D = marina_ps.instantiate()
	marina.name = "MarinaDistrict"
	marina.position = Vector3(0.0, 0.0, -75.0)
	add_child(marina)
	_hide_marina_water(marina)
	_sanitize_marina_colliders(marina)
	_replace_marina_lowpoly_cars(marina)

	var marina_b := _compute_local_aabb(marina)
	var marina_occ := OccluderInstance3D.new()
	marina_occ.name = "MarinaTowerOccluder"
	var m_box := BoxOccluder3D.new()
	m_box.size = Vector3(36.0, 82.0, 36.0)
	marina_occ.occluder = m_box
	marina_occ.position = Vector3(marina_b.get_center().x, 41.0, marina_b.get_center().z + 8.0)
	marina.add_child(marina_occ)

	# 2. Urban Road.003 + Building Base + Street Props aligned South of Marina (+Z inland)
	var road_base: Node3D = road_ps.instantiate()
	road_base.name = "UrbanRoadAndBase"
	var road_b := _compute_local_aabb(road_base)
	var city_off := Vector3(
		-road_b.get_center().x,
		-road_b.position.y,
		75.0
	)
	road_base.position = city_off
	add_child(road_base)

	var props: Node3D = props_ps.instantiate()
	props.name = "UrbanStreetProps"
	props.position = city_off
	add_child(props)

	# 3. 3 Instanced Building 12 blocks (balanced for HD 620 alongside TrafficV4 + Pedestrians)
	var b12_placements := [
		{"pos": Vector3(-42.0, 0.0, -32.0), "rot_y": 0.0, "scale": Vector3(1.0, 1.0, 1.0)},
		{"pos": Vector3(38.0, 0.0, -34.0), "rot_y": 90.0, "scale": Vector3(1.04, 1.10, 1.04)},
		{"pos": Vector3(0.0, 0.0, 32.0), "rot_y": 180.0, "scale": Vector3(0.96, 0.94, 0.96)}
	]
	var bldg_grp := Node3D.new()
	bldg_grp.name = "UrbanBuildings"
	bldg_grp.position = city_off
	add_child(bldg_grp)

	for i in range(b12_placements.size()):
		var cfg: Dictionary = b12_placements[i]
		var b_inst: Node3D = b12_ps.instantiate()
		b_inst.name = "Building12_Block_%02d" % i
		b_inst.position = cfg["pos"]
		b_inst.rotation_degrees.y = cfg["rot_y"]
		b_inst.scale = cfg["scale"]
		for ch in b_inst.get_children():
			if ch is MeshInstance3D and ch.mesh != null:
				var ab := (ch as MeshInstance3D).mesh.get_aabb()
				if ab.size.length() < 24.0:
					(ch as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					(ch as MeshInstance3D).visibility_range_end = 85.0
		bldg_grp.add_child(b_inst)

	# 4. Seamless Drivable Ground, Road Bridge & Waterfront Promenade (flush Y = 0.0)
	_build_drivable_ground_and_promenade(road_b, city_off)

func _sanitize_marina_colliders(marina: Node3D) -> void:
	# Remove broad AABB box colliders in Marina that sit at or below street level (y <= 1.5),
	# so HeroV3 and BikeV2 drive cleanly on our flush DistrictGroundCollider without clipping.
	var sb := marina.get_node_or_null("StaticColliders")
	if sb != null:
		for c in sb.get_children():
			if c is CollisionShape3D and c.shape is BoxShape3D:
				var bs: BoxShape3D = c.shape
				if bs.size.x > 40.0 or bs.size.z > 40.0 or c.position.y < 2.0:
					c.disabled = true

func _hide_marina_water(marina: Node3D) -> void:
	for c in marina.get_children():
		if c is MeshInstance3D and c.mesh != null:
			var mi: MeshInstance3D = c
			var aabb := mi.mesh.get_aabb()
			var mat := mi.get_active_material(0)
			if mat is StandardMaterial3D:
				var sm: StandardMaterial3D = mat
				var rname := sm.resource_name.to_lower()
				if ("water" in rname or "sea" in rname or "ocean" in rname) or (aabb.size.y < 0.6 and aabb.size.x > 80.0 and sm.albedo_color.b > sm.albedo_color.r + 0.08):
					mi.visible = false

func _build_drivable_ground_and_promenade(road_b: AABB, city_off: Vector3) -> void:
	var asphalt := StandardMaterial3D.new()
	asphalt.albedo_color = Color(0.18, 0.19, 0.21)
	asphalt.roughness = 0.88

	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.79, 0.74, 0.70)
	stone.roughness = 0.80

	# Continuous drivable asphalt slab spanning all reserved cells (gx=4..7, gz=0..1)
	# Round-10 Fix 1: centred at local x = -50 so the slab spans world
	# x[-600,-200] EXACTLY like the reserved cells. It previously sat 50 m
	# too far east, leaving a 50 m strip at the district's west edge where
	# cars floated on an invisible collider over the open sea plane.
	var deck := MeshInstance3D.new()
	deck.name = "DistrictAsphaltDeck"
	var d_box := BoxMesh.new()
	d_box.size = Vector3(400.0, 0.5, 200.0)
	deck.mesh = d_box
	deck.position = Vector3(-50.0, -0.24, -15.0)
	deck.material_override = asphalt
	add_child(deck)

	# Waterfront promenade along North edge connecting to Marina seawall
	var prom := MeshInstance3D.new()
	prom.name = "DistrictPromenade"
	var p_box := BoxMesh.new()
	p_box.size = Vector3(400.0, 0.6, 14.0)
	prom.mesh = p_box
	prom.position = Vector3(-50.0, -0.20, -108.0)
	prom.material_override = stone
	add_child(prom)

	# Solid drivable StaticBody3D collider flush at Y = 0.01 (layer 1 for HeroV3, BikeV2, TrafficV4)
	# Round-10 Fix 1: depth trimmed 220 -> 200 so the collider ends flush
	# with the deck/promenade north edge (world z = -1000). It previously
	# reached 10 m past the edge over open water, letting cars drive out
	# onto the sea on an invisible floor.
	var sb := StaticBody3D.new()
	sb.name = "DistrictGroundCollider"
	var col := CollisionShape3D.new()
	var cs := BoxShape3D.new()
	cs.size = Vector3(400.0, 1.0, 200.0)
	col.shape = cs
	col.position = Vector3(-50.0, -0.49, -15.0)
	sb.add_child(col)
	add_child(sb)

	# Round-10 Fix 1: sea wall along the promenade's north edge (world
	# z = -1000.6), so vehicles stop at the waterfront with a normal wall
	# response instead of driving onto the water. Collision layers offer no
	# vehicle-only split here (the hero's mask covers the vehicle mask), so
	# the wall is on layer 1 like every other DeepWaterEdge barrier in the
	# project and also stops the hero on foot at the waterline.
	var wall := StaticBody3D.new()
	wall.name = "DistrictSeaWall"
	var wcol := CollisionShape3D.new()
	var wcs := BoxShape3D.new()
	wcs.size = Vector3(400.0, 1.2, 1.2)
	wcol.shape = wcs
	wcol.position = Vector3(-50.0, 0.6, -115.6)
	wall.add_child(wcol)
	add_child(wall)
	# Visible stone curb so the stop reads as a sea wall, not a phantom wall.
	var curb := MeshInstance3D.new()
	curb.name = "DistrictSeaWallCurb"
	var c_box := BoxMesh.new()
	c_box.size = Vector3(400.0, 0.55, 0.7)
	curb.mesh = c_box
	curb.position = Vector3(-50.0, 0.28, -115.4)
	curb.material_override = stone
	add_child(curb)

	_dress_promenade_and_forecourt()

## Round-10 Fix 4: modest dressing for the coastal district's open ground,
## built ONLY from the world's existing Phase 4/5 batched-geometry patterns
## (streetlights, palms, benches, stone bands — same helper shapes and
## palette as CityCellBuilder) so the reserved-cell outskirts stop reading
## as blank planes. Everything is committed as a handful of batched meshes
## (one draw call each) to stay inside the draw-call budget.
func _dress_promenade_and_forecourt() -> void:
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.79, 0.74, 0.70)
	stone.roughness = 0.80
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.16, 0.17, 0.19)
	metal.roughness = 0.55
	metal.metallic = 0.60
	var led := StandardMaterial3D.new()
	led.albedo_color = Color(1.0, 0.95, 0.80)
	led.emission_enabled = true
	led.emission = Color(1.0, 0.93, 0.75)
	led.emission_energy_multiplier = 1.2
	var bark := StandardMaterial3D.new()
	bark.albedo_color = Color(0.32, 0.24, 0.17)
	bark.roughness = 0.90
	var frond := StandardMaterial3D.new()
	frond.albedo_texture = load("res://Assets/CityV2/Textures/city_palm_frond_albedo.png")
	frond.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	frond.alpha_scissor_threshold = 0.45
	frond.roughness = 0.85
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.42, 0.30, 0.18)
	wood.roughness = 0.80

	var st_m := _dst_begin()
	var st_led := _dst_begin()
	var st_bark := _dst_begin()
	var st_palm := _dst_begin()
	var st_wd := _dst_begin()
	var st_band := _dst_begin()

	# Promenade streetlights (landward edge) + palms (seaward edge) +
	# benches facing the sea, along the full district frontage.
	var lx := -225.0
	while lx <= 125.1:
		_dst_streetlight(st_m, st_led, Vector3(lx, 0.10, -104.0), 90.0, 6.4)
		lx += 35.0
	var px := -235.0
	while px <= 135.1:
		_dst_palm(st_bark, st_palm, Vector3(px, 0.10, -110.5), 1.05)
		px += 46.0
	for bx in [-200.0, -80.0, 40.0]:
		_dst_bench(st_wd, st_m, Vector3(bx, 0.10, -106.0), 90.0)
	# Forecourt palms west of the hotel row + palms along the south road.
	var fx := -230.0
	while fx <= -99.9:
		_dst_palm(st_bark, st_palm, Vector3(fx, 0.02, 6.0), 0.95)
		fx += 32.0
	var sx := -225.0
	while sx <= 125.1:
		_dst_palm(st_bark, st_palm, Vector3(sx, 0.02, 60.0), 1.0)
		sx += 50.0
	# Stone ground bands: building forecourt + south-road sidewalk edge, so
	# the big deck planes gain the same ground treatment as the core's
	# sidewalks instead of reading as one blank slab.
	_dst_box(st_band, Transform3D.IDENTITY, Vector3(-165.0, 0.03, 13.0), Vector3(140.0, 0.06, 10.0))
	_dst_box(st_band, Transform3D.IDENTITY, Vector3(-50.0, 0.03, 60.0), Vector3(380.0, 0.06, 5.0))

	_dst_commit(st_m, metal, "Dressing_LampPosts", 320.0)
	_dst_commit(st_led, led, "Dressing_LampHeads", 320.0)
	_dst_commit(st_bark, bark, "Dressing_PalmBark", 300.0)
	_dst_commit(st_palm, frond, "Dressing_PalmFronds", 300.0)
	_dst_commit(st_wd, wood, "Dressing_Benches", 260.0)
	_dst_commit(st_band, stone, "Dressing_StoneBands", 380.0)

func _dst_begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st

func _dst_commit(st: SurfaceTool, mat: Material, node_name: String, vis_end: float) -> void:
	var mesh := st.commit()
	if mesh != null and mesh.get_surface_count() > 0:
		var mi := MeshInstance3D.new()
		mi.name = node_name
		mi.mesh = mesh
		mi.material_override = mat
		mi.visibility_range_end = vis_end
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)

# Same box/cylinder/quad appends CityCellBuilder uses for its Phase 4/5
# batches (kept local so the module stays self-contained).
func _dst_box(st: SurfaceTool, xf: Transform3D, local_center: Vector3, size: Vector3) -> void:
	var hx := size.x * 0.5; var hy := size.y * 0.5; var hz := size.z * 0.5
	var faces := [
		[Vector3(0,0,1),  Vector3(-hx,-hy, hz), Vector3( hx,-hy, hz), Vector3( hx, hy, hz), Vector3(-hx, hy, hz)],
		[Vector3(0,0,-1), Vector3( hx,-hy,-hz), Vector3(-hx,-hy,-hz), Vector3(-hx, hy,-hz), Vector3( hx, hy,-hz)],
		[Vector3(1,0,0),  Vector3( hx,-hy, hz), Vector3( hx,-hy,-hz), Vector3( hx, hy,-hz), Vector3( hx, hy, hz)],
		[Vector3(-1,0,0), Vector3(-hx,-hy,-hz), Vector3(-hx,-hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, hy,-hz)],
		[Vector3(0,1,0),  Vector3(-hx, hy, hz), Vector3( hx, hy, hz), Vector3( hx, hy,-hz), Vector3(-hx, hy,-hz)],
		[Vector3(0,-1,0), Vector3(-hx,-hy,-hz), Vector3( hx,-hy,-hz), Vector3( hx,-hy, hz), Vector3(-hx,-hy, hz)],
	]
	for f in faces:
		st.set_normal((xf.basis * f[0]).normalized())
		var p0: Vector3 = xf * (local_center + f[1])
		var p1: Vector3 = xf * (local_center + f[2])
		var p2: Vector3 = xf * (local_center + f[3])
		var p3: Vector3 = xf * (local_center + f[4])
		st.set_uv(Vector2.ZERO); st.add_vertex(p0)
		st.set_uv(Vector2.ZERO); st.add_vertex(p2)
		st.set_uv(Vector2.ZERO); st.add_vertex(p1)
		st.set_uv(Vector2.ZERO); st.add_vertex(p0)
		st.set_uv(Vector2.ZERO); st.add_vertex(p3)
		st.set_uv(Vector2.ZERO); st.add_vertex(p2)

func _dst_cylinder(st: SurfaceTool, base_pos: Vector3, r_bot: float, r_top: float, height: float, sides: int) -> void:
	for i in range(sides):
		var a0 := float(i) * TAU / float(sides)
		var a1 := float(i + 1) * TAU / float(sides)
		var b0 := base_pos + Vector3(cos(a0) * r_bot, 0.0, sin(a0) * r_bot)
		var b1 := base_pos + Vector3(cos(a1) * r_bot, 0.0, sin(a1) * r_bot)
		var t0 := base_pos + Vector3(cos(a0) * r_top, height, sin(a0) * r_top)
		var t1 := base_pos + Vector3(cos(a1) * r_top, height, sin(a1) * r_top)
		var nrm := Vector3(cos((a0 + a1) * 0.5), 0.1, sin((a0 + a1) * 0.5)).normalized()
		st.set_normal(nrm)
		st.set_uv(Vector2.ZERO); st.add_vertex(b0)
		st.set_uv(Vector2.ZERO); st.add_vertex(t1)
		st.set_uv(Vector2.ZERO); st.add_vertex(b1)
		st.set_uv(Vector2.ZERO); st.add_vertex(b0)
		st.set_uv(Vector2.ZERO); st.add_vertex(t0)
		st.set_uv(Vector2.ZERO); st.add_vertex(t1)

func _dst_quad(st: SurfaceTool, xf: Transform3D, w: float, h: float) -> void:
	var hw := w * 0.5; var hh := h * 0.5
	var p0: Vector3 = xf * Vector3(-hw, -hh, 0.0)
	var p1: Vector3 = xf * Vector3(hw, -hh, 0.0)
	var p2: Vector3 = xf * Vector3(hw, hh, 0.0)
	var p3: Vector3 = xf * Vector3(-hw, hh, 0.0)
	st.set_normal((xf.basis * Vector3(0, 0, 1)).normalized())
	st.set_uv(Vector2(0, 1)); st.add_vertex(p0)
	st.set_uv(Vector2(1, 0)); st.add_vertex(p2)
	st.set_uv(Vector2(1, 1)); st.add_vertex(p1)
	st.set_uv(Vector2(0, 1)); st.add_vertex(p0)
	st.set_uv(Vector2(0, 0)); st.add_vertex(p3)
	st.set_uv(Vector2(1, 0)); st.add_vertex(p2)

func _dst_palm(st_bark: SurfaceTool, st_palm: SurfaceTool, pos: Vector3, sc: float) -> void:
	var seed_hash := fmod(absf(pos.x * 0.37 + pos.z * 0.53), 1.0)
	var varied_sc := sc * (0.85 + seed_hash * 0.35)
	var lean_ang := seed_hash * TAU
	var lean_dir := Vector3(cos(lean_ang), 0.0, sin(lean_ang))
	var seg_h := 2.4 * varied_sc
	var p0 := pos
	var p1 := pos + Vector3(0.0, seg_h, 0.0) + lean_dir * (0.28 * varied_sc)
	var p2 := pos + Vector3(0.0, seg_h * 2.0, 0.0) + lean_dir * (0.72 * varied_sc)
	_dst_cylinder(st_bark, p0, 0.24 * varied_sc, 0.19 * varied_sc, seg_h, 6)
	_dst_cylinder(st_bark, p1, 0.19 * varied_sc, 0.15 * varied_sc, seg_h, 6)
	_dst_cylinder(st_bark, p2, 0.15 * varied_sc, 0.11 * varied_sc, seg_h * 0.8, 6)
	var crown := p2 + Vector3(0.0, seg_h * 0.8, 0.0)
	for k in range(7):
		var yaw := float(k) * (360.0 / 7.0)
		var b := Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(56.0))
		var frond_xf := Transform3D(b, crown + b * Vector3(0.0, 1.35 * sc, 0.0))
		_dst_quad(st_palm, frond_xf, 1.65 * sc, 3.1 * sc)

func _dst_streetlight(st_m: SurfaceTool, st_led: SurfaceTool, pos: Vector3, rot_y: float, height: float) -> void:
	var lxf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), pos)
	_dst_box(st_m, lxf, Vector3(0.0, 0.25, 0.0), Vector3(0.42, 0.50, 0.42))
	_dst_cylinder(st_m, pos + Vector3(0.0, 0.50, 0.0), 0.16, 0.10, height - 0.50, 6)
	_dst_box(st_m, lxf, Vector3(1.15, height - 0.12, 0.0), Vector3(2.3, 0.12, 0.12))
	_dst_box(st_m, lxf, Vector3(0.70, height - 0.35, 0.0), Vector3(1.1, 0.08, 0.08))
	_dst_box(st_m, lxf, Vector3(2.15, height - 0.10, 0.0), Vector3(0.95, 0.12, 0.38))
	_dst_box(st_led, lxf, Vector3(2.15, height - 0.17, 0.0), Vector3(0.85, 0.04, 0.30))
	_dst_box(st_m, lxf, Vector3(-0.55, height * 0.52, 0.0), Vector3(0.95, 0.08, 0.08))
	_dst_box(st_led, lxf, Vector3(-0.95, height * 0.52 - 0.06, 0.0), Vector3(0.35, 0.04, 0.22))

func _dst_bench(st_wd: SurfaceTool, st_m: SurfaceTool, pos: Vector3, rot_y: float) -> void:
	var b_xf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), pos)
	for s in range(4):
		_dst_box(st_wd, b_xf, Vector3(-0.24 + float(s) * 0.16, 0.46, 0.0), Vector3(0.12, 0.04, 2.3))
	for b in range(3):
		_dst_box(st_wd, b_xf, Vector3(-0.36, 0.62 + float(b) * 0.15, 0.0), Vector3(0.04, 0.11, 2.3))
	for end_z in [-0.95, 0.95]:
		_dst_box(st_m, b_xf, Vector3(0.0, 0.23, end_z), Vector3(0.65, 0.46, 0.08))
		_dst_box(st_m, b_xf, Vector3(-0.36, 0.55, end_z), Vector3(0.08, 0.55, 0.08))
		_dst_box(st_m, b_xf, Vector3(-0.05, 0.62, end_z), Vector3(0.55, 0.06, 0.08))

func _compute_local_aabb(root: Node3D) -> AABB:
	var box := AABB()
	var first := true
	var stack: Array[Node] = [root]
	while stack.size() > 0:
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D and n.mesh != null:
			var mi: MeshInstance3D = n
			var ab := mi.transform * mi.mesh.get_aabb()
			if first:
				box = ab; first = false
			else:
				box = box.merge(ab)
	return box

func _replace_marina_lowpoly_cars(marina: Node3D) -> void:
	var batch: MeshInstance3D = marina.get_node_or_null("MergedBatch_08")
	if batch == null or batch.mesh == null or batch.mesh.get_surface_count() == 0:
		return

	var arr: Array = batch.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idxs: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr.size() > Mesh.ARRAY_INDEX and arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if verts.is_empty():
		return
	var tri_count: int = int(idxs.size() / 3) if not idxs.is_empty() else int(verts.size() / 3)

	var vmap: Dictionary = {}
	var parent := PackedInt32Array()
	parent.resize(verts.size())
	for i in range(verts.size()):
		var v := verts[i]
		var key := "%d_%d_%d" % [int(round(v.x * 20.0)), int(round(v.y * 20.0)), int(round(v.z * 20.0))]
		if vmap.has(key):
			parent[i] = vmap[key]
		else:
			vmap[key] = i
			parent[i] = i

	for t in range(tri_count):
		var i0 := idxs[t * 3] if not idxs.is_empty() else t * 3
		var i1 := idxs[t * 3 + 1] if not idxs.is_empty() else t * 3 + 1
		var i2 := idxs[t * 3 + 2] if not idxs.is_empty() else t * 3 + 2
		_uf_union(parent, i0, i1)
		_uf_union(parent, i0, i2)

	var boxes: Dictionary = {}
	for t in range(tri_count):
		var i0 := idxs[t * 3] if not idxs.is_empty() else t * 3
		var i1 := idxs[t * 3 + 1] if not idxs.is_empty() else t * 3 + 1
		var i2 := idxs[t * 3 + 2] if not idxs.is_empty() else t * 3 + 2
		var r := _uf_find(parent, i0)
		if not boxes.has(r):
			boxes[r] = AABB(verts[i0], Vector3.ZERO)
		var ab: AABB = boxes[r]
		boxes[r] = ab.expand(verts[i0]).expand(verts[i1]).expand(verts[i2])

	var car_roots: Dictionary = {}
	var spots: Array[Dictionary] = []
	for r in boxes.keys():
		var ab: AABB = boxes[r]
		var sz := ab.size
		var max_h := maxf(sz.x, sz.z)
		var min_h := minf(sz.x, sz.z)
		if max_h >= 2.8 and max_h <= 7.2 and min_h >= 1.2 and min_h <= 4.3 and sz.y >= 0.9 and sz.y <= 3.0:
			car_roots[r] = true
			var c := ab.get_center()
			var yaw := 90.0 if sz.x > sz.z else 0.0
			spots.append({"pos": Vector3(c.x, 0.0, c.z), "yaw": yaw})

	if car_roots.is_empty():
		return

	# Also remove detached wheel/mirror/plate islands belonging to those cars
	for r in boxes.keys():
		if car_roots.has(r):
			continue
		var ab: AABB = boxes[r]
		var c := ab.get_center()
		for sp in spots:
			var p: Vector3 = sp["pos"]
			if Vector2(c.x - p.x, c.z - p.z).length() <= 3.5:
				car_roots[r] = true
				break

	# Rebuild MergedBatch_08 without the 12 low-poly car islands (keeps curbs & planters intact)
	var old_mat: Material = batch.get_active_material(0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr.size() > Mesh.ARRAY_NORMAL and arr[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr.size() > Mesh.ARRAY_TEX_UV and arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	for t in range(tri_count):
		var i0 := idxs[t * 3] if not idxs.is_empty() else t * 3
		if car_roots.has(_uf_find(parent, i0)):
			continue
		for k in range(3):
			var vi := idxs[t * 3 + k] if not idxs.is_empty() else t * 3 + k
			if vi < normals.size(): st.set_normal(normals[vi])
			if vi < uvs.size(): st.set_uv(uvs[vi])
			st.add_vertex(verts[vi])
	var new_mesh := st.commit()
	if new_mesh.get_surface_count() > 0:
		if old_mat:
			new_mesh.surface_set_material(0, old_mat)
		batch.mesh = new_mesh
	else:
		batch.mesh = null
		batch.visible = false

	# Spawn realistic Coastal/Marina static decorative vehicles at those exact parking spots
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261203
	var coastal_pool := ["luxury", "sports", "supercar", "suv", "sedan", "economy", "taxi", "pickup", "delivery", "suv", "luxury", "sports"]
	var parked_root := Node3D.new()
	parked_root.name = "CoastalParkedFleet"
	marina.add_child(parked_root)

	for idx in range(spots.size()):
		var sp := spots[idx]
		var cat: String = coastal_pool[idx % coastal_pool.size()]
		var vis := FleetRegistry.build_normalized_vehicle(cat, false, rng, true)
		var holder := StaticBody3D.new()
		holder.name = "StaticCoastalCar_%02d_%s" % [idx, cat]
		holder.position = sp["pos"]
		holder.rotation_degrees.y = sp["yaw"]
		holder.add_to_group("enterable_static_cars")
		holder.set_meta("car_cat", cat)
		holder.set_meta("car_name", str(FleetRegistry.get_car_spec(cat)["name"]))
		var col := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = FleetRegistry.get_car_spec(cat)["col"]
		col.shape = bs
		col.position = Vector3(0.0, bs.size.y * 0.5, 0.0)
		holder.add_child(col)
		holder.add_child(vis)
		parked_root.add_child(holder)
		static_replaced_count += 1

	# Add 5 realistic static parked motorcycles along Marina plaza edge (clear of sidewalks & lanes)
	var bike_spots := [
		{"cat": "sport", "pos": Vector3(-36.2, 0.0, 42.6), "yaw": 0.0},
		{"cat": "street", "pos": Vector3(-25.2, 0.0, 42.6), "yaw": 0.0},
		{"cat": "cruiser", "pos": Vector3(-23.5, 0.0, 42.6), "yaw": 0.0},
		{"cat": "scooter", "pos": Vector3(-42.5, 0.0, 108.0), "yaw": 90.0},
		{"cat": "police_bike", "pos": Vector3(-62.5, 0.0, 56.8), "yaw": 0.0}
	]
	for b_idx in range(bike_spots.size()):
		var bsp: Dictionary = bike_spots[b_idx]
		var bvis := FleetRegistry.build_normalized_vehicle(str(bsp["cat"]), true, rng, false)
		var bholder := StaticBody3D.new()
		bholder.name = "StaticCoastalBike_%02d_%s" % [b_idx, bsp["cat"]]
		bholder.position = bsp["pos"]
		bholder.rotation_degrees.y = float(bsp["yaw"])
		var bcol := CollisionShape3D.new()
		var bbs := BoxShape3D.new()
		bbs.size = Vector3(0.85, 1.15, 2.2)
		bcol.shape = bbs
		bcol.position = Vector3(0.0, 0.58, 0.0)
		bholder.add_child(bcol)
		bholder.add_child(bvis)
		parked_root.add_child(bholder)
		static_added_bikes_count += 1

func _uf_find(p: PackedInt32Array, x: int) -> int:
	while p[x] != x:
		p[x] = p[p[x]]
		x = p[x]
	return x

func _uf_union(p: PackedInt32Array, a: int, b: int) -> void:
	var ra := _uf_find(p, a)
	var rb := _uf_find(p, b)
	if ra != rb:
		p[rb] = ra
