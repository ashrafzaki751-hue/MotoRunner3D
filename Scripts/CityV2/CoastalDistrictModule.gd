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
	var deck := MeshInstance3D.new()
	deck.name = "DistrictAsphaltDeck"
	var d_box := BoxMesh.new()
	d_box.size = Vector3(400.0, 0.5, 200.0)
	deck.mesh = d_box
	deck.position = Vector3(0.0, -0.24, -15.0)
	deck.material_override = asphalt
	add_child(deck)

	# Waterfront promenade along North edge connecting to Marina seawall
	var prom := MeshInstance3D.new()
	prom.name = "DistrictPromenade"
	var p_box := BoxMesh.new()
	p_box.size = Vector3(400.0, 0.6, 14.0)
	prom.mesh = p_box
	prom.position = Vector3(0.0, -0.20, -108.0)
	prom.material_override = stone
	add_child(prom)

	# Solid drivable StaticBody3D collider flush at Y = 0.01 (layer 1 for HeroV3, BikeV2, TrafficV4)
	var sb := StaticBody3D.new()
	sb.name = "DistrictGroundCollider"
	var col := CollisionShape3D.new()
	var cs := BoxShape3D.new()
	cs.size = Vector3(400.0, 1.0, 220.0)
	col.shape = cs
	col.position = Vector3(0.0, -0.49, -15.0)
	sb.add_child(col)
	add_child(sb)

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
