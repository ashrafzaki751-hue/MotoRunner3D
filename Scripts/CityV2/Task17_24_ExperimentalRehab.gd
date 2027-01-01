class_name Task17_24_ExperimentalRehab
extends Node3D

## Modular, reversible Task 17.24 + 17.24.1 Optimized Experimental Integration:
## 1. Atlanta Office Building in Downtown plaza (50, 0, -250) with LOD0/LOD1, alpha-overdraw fix & VRAM reduction
## 2. Coconut Palm MultiMeshInstance3D split into Coastal & Resort zone batches with proper visibility_range_end
## 3. Tesla Cybertruck separate parked/collidable test vehicle (-442, 0.02, -948) with fixed PBR reflections
## 4. Frickie's Yacht in GrandMarina deep water (1035, -0.42, -220) with distance LOD culling

const ATLANTA_PATH := "res://Assets/CityV2_Rehab/Optimized/atlanta_office_building_opt.scn"
const PALM_PATH := "res://Assets/CityV2_Rehab/Optimized/coconut_palm_opt.scn"
const CYBERTRUCK_PATH := "res://Assets/CityV2_Rehab/Experimental/tesla_cybertruck_opt.scn"
const YACHT_PATH := "res://Assets/CityV2_Rehab/Experimental/frickies_yacht_opt.scn"
const STREET_LIGHT_PATH := "res://Assets/CityV2_Rehab/Optimized/street_light_opt.scn"

const DOWNTOWN_PLAZA_POS := Vector3(50.0, 0.0, -250.0)   # Cell (10,7) road_mask == 0
const CYBERTRUCK_POS := Vector3(-442.0, 0.02, -948.0)    # Open CoastalUrban asphalt plaza near BikeV2 spawn
const YACHT_POS := Vector3(1035.0, -0.42, -220.0)        # GrandMarina open water East of piers

var _atlanta_node: Node3D = null
var _plaza_node: Node3D = null
var _lights_root: Node3D = null
var _palm_mm_root: Node3D = null
var _cybertruck_node: Node3D = null
var _yacht_node: Node3D = null
var _yacht_base_y: float = -0.42

# Polish item 1 (slow start): every piece here is distance-built instead
# of built inside _ready. Measured: this module cost ~360 ms of startup
# while NONE of it is visible from the Financial spawn (Atlanta is
# culled beyond 460 m and sits 516 m away; palms/cybertruck/yacht are
# 830-1250 m away). Each group now threaded-preloads on approach and
# builds well before its visibility/collider range, then stays built
# exactly as before. Gates are driven by update_distance_culling(),
# which CoastalTestRoot already calls every frame.
var _built: Dictionary = {}
var _preloaded: Dictionary = {}
var _gate_timer: float = 0.0

func _ready() -> void:
	pass # builds are distance-gated; see _update_build_gates

func _gate(focus: Vector2, centre: Vector2, preload_dist: float, build_dist: float, key: String, path: String) -> bool:
	var d := focus.distance_to(centre)
	if d <= preload_dist and path != "" and not _preloaded.has(key):
		_preloaded[key] = true
		ResourceLoader.load_threaded_request(path)
	return d <= build_dist and not _built.has(key)

func _update_build_gates(focus_pos: Vector3) -> void:
	# Phase 1 WS-A: retrieve-and-drop finished threaded preloads so
	# the loader cache does not pin them for the whole session.
	for p in [ATLANTA_PATH, PALM_PATH, CYBERTRUCK_PATH, YACHT_PATH, STREET_LIGHT_PATH]:
		if ResourceLoader.load_threaded_get_status(p) == ResourceLoader.THREAD_LOAD_LOADED:
			ResourceLoader.load_threaded_get(p)
	var f := Vector2(focus_pos.x, focus_pos.z)
	# Downtown Atlanta + plaza: visible <= 460 m, build at 500 m.
	if _gate(f, Vector2(DOWNTOWN_PLAZA_POS.x, DOWNTOWN_PLAZA_POS.z), 800.0, 500.0, "downtown", ATLANTA_PATH):
		_built["downtown"] = true
		_build_downtown_atlanta()
		_build_downtown_plaza_overhaul()
	# Palms: MultiMesh visibility_range 220 m, colliders at the trunks.
	var palm_d := minf(f.distance_to(Vector2(-350.0, -988.0)), f.distance_to(Vector2(100.0, -875.0)))
	if palm_d <= 800.0 and not _preloaded.has("palms"):
		_preloaded["palms"] = true
		ResourceLoader.load_threaded_request(PALM_PATH)
	if palm_d <= 560.0 and not _built.has("palms"):
		_built["palms"] = true
		_build_coastal_palms_multimesh()
	# Street lights: visibility_range 260 m in three zones.
	var light_d := minf(f.distance_to(Vector2(50.0, -250.0)),
		minf(f.distance_to(Vector2(-150.0, -878.0)), f.distance_to(Vector2(918.0, -380.0))))
	if light_d <= 800.0 and not _preloaded.has("lights"):
		_preloaded["lights"] = true
		ResourceLoader.load_threaded_request(STREET_LIGHT_PATH)
	if light_d <= 500.0 and not _built.has("lights"):
		_built["lights"] = true
		_build_arterial_street_lights_multimesh()
	# Cybertruck patrol: visible <= 280 m.
	if _gate(f, Vector2(CYBERTRUCK_POS.x, CYBERTRUCK_POS.z), 700.0, 420.0, "cybertruck", CYBERTRUCK_PATH):
		_built["cybertruck"] = true
		_build_cybertruck_test()
	# Marina yacht: visible <= 440 m.
	if _gate(f, Vector2(YACHT_POS.x, YACHT_POS.z), 900.0, 600.0, "yacht", YACHT_PATH):
		_built["yacht"] = true
		_build_marina_yacht_lod()
	# PROF14 WS-B: pieces used to stay resident for the whole session
	# once built (Atlanta alone ~45 MB of textures riding along to
	# the coast/villas/avenue-return). Free each piece well beyond
	# its visibility range; the gates above rebuild it on approach,
	# before it can be seen again. Hysteresis vs build radius:
	# downtown build 500/free 540, palms 560/800, lights 500/800,
	# cybertruck 420/500, yacht 600/700.
	if _built.has("downtown") and f.distance_to(Vector2(DOWNTOWN_PLAZA_POS.x, DOWNTOWN_PLAZA_POS.z)) > 520.0: # Phase 4: culled >460, build 500
		_built.erase("downtown")
		if _atlanta_node:
			_atlanta_node.queue_free()
			_atlanta_node = null
		if _plaza_node:
			_plaza_node.queue_free()
			_plaza_node = null
	if _built.has("palms") and palm_d > 620.0: # Phase 4: vis 220, build 560
		_built.erase("palms")
		if _palm_mm_root:
			_palm_mm_root.queue_free()
			_palm_mm_root = null
	if _built.has("lights") and light_d > 580.0: # Phase 4: vis 260, build 500
		_built.erase("lights")
		if _lights_root:
			_lights_root.queue_free()
			_lights_root = null
	if _built.has("cybertruck") and f.distance_to(Vector2(CYBERTRUCK_POS.x, CYBERTRUCK_POS.z)) > 460.0: # Phase 4: vis 280, build 420
		_built.erase("cybertruck")
		if _cybertruck_node:
			_cybertruck_node.queue_free()
			_cybertruck_node = null
	if _built.has("yacht") and f.distance_to(Vector2(YACHT_POS.x, YACHT_POS.z)) > 640.0: # Phase 4: vis 440, build 600
		_built.erase("yacht")
		if _yacht_node:
			_yacht_node.queue_free()
			_yacht_node = null

## Synchronous completion (auto-test harnesses): the old _ready world.
func build_all_now() -> void:
	if not _built.has("downtown"):
		_built["downtown"] = true
		_build_downtown_atlanta()
		_build_downtown_plaza_overhaul()
	if not _built.has("palms"):
		_built["palms"] = true
		_build_coastal_palms_multimesh()
	if not _built.has("lights"):
		_built["lights"] = true
		_build_arterial_street_lights_multimesh()
	if not _built.has("cybertruck"):
		_built["cybertruck"] = true
		_build_cybertruck_test()
	if not _built.has("yacht"):
		_built["yacht"] = true
		_build_marina_yacht_lod()

func _process(_delta: float) -> void:
	var t := Time.get_ticks_msec() * 0.001
	if _yacht_node and _yacht_node.visible:
		_yacht_node.position.y = _yacht_base_y + sin(t * 1.1) * 0.08
	if _cybertruck_node:
		# Safe waterfront plaza patrol between x=-445 and x=-365 at z=-948 (well clear of player spawn at z=-856)
		var phase := fmod(t * 0.065, 2.0)
		var forward := phase < 1.0
		var u := phase if forward else (2.0 - phase)
		var cx := lerpf(-445.0, -365.0, u)
		_cybertruck_node.position.x = cx
		_cybertruck_node.position.z = CYBERTRUCK_POS.z
		_cybertruck_node.rotation_degrees.y = -90.0 if forward else 90.0

func update_distance_culling(focus_pos: Vector3) -> void:
	_gate_timer -= 0.016
	if _gate_timer <= 0.0:
		_gate_timer = 0.25
		_update_build_gates(focus_pos)
	if _atlanta_node:
		_atlanta_node.visible = Vector2(focus_pos.x - DOWNTOWN_PLAZA_POS.x, focus_pos.z - DOWNTOWN_PLAZA_POS.z).length() <= 460.0
	if _cybertruck_node:
		_cybertruck_node.visible = Vector2(focus_pos.x - CYBERTRUCK_POS.x, focus_pos.z - CYBERTRUCK_POS.z).length() <= 280.0
	if _yacht_node:
		_yacht_node.visible = Vector2(focus_pos.x - YACHT_POS.x, focus_pos.z - YACHT_POS.z).length() <= 440.0

func _build_downtown_atlanta() -> void:
	var ps: PackedScene = load(ATLANTA_PATH)
	if ps == null:
		return
	var inst := ps.instantiate() as Node3D
	inst.name = "AtlantaOfficeBuilding"
	_normalize_height_and_ground(inst, 72.0, DOWNTOWN_PLAZA_POS)
	add_child(inst)
	_atlanta_node = inst

	# Task 17.24.1: Optimize Atlanta 12 materials & LODs for Intel HD 620 Forward Mobile
	var meshes: Array[MeshInstance3D] = []
	_gather_meshes(inst, meshes)
	var tex_cache := {}
	for mi in meshes:
		var mi_ab := mi.get_aabb()
		if mi_ab.position.y > 12.0 and Vector2(mi_ab.get_center().x, mi_ab.get_center().z).length() > 18.0:
			mi.visible = false
			continue
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.get_active_material(s)
			if mat is StandardMaterial3D:
				var sm := mat as StandardMaterial3D
				var mname := sm.resource_name
				# PROF14 WS-B: albedo cap stays 1024 — these material
				# resources are shared with the Financial cell's
				# signature Atlanta, so a 512 cap here would blur the
				# avenue landmark too. Secondary maps cap at 512.
				_optimize_mat_textures(sm, 1024, 512, tex_cache)
				# Eliminate costly alpha-blended overdraw on huge tower faces
				if mname == "Glass" or mname == "Windows" or mname == "Glass_Lobby":
					sm.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
					sm.roughness = 0.14
					sm.metallic = 0.35
				elif mname == "Blinds" or mname == "Bulb":
					sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
					sm.alpha_scissor_threshold = 0.45

				# LOD0 vs LOD1: Interior & fine details cull at 110m, main tower shell visible to 420m
				if mname == "Billboard":
					mi.visible = false
				elif mname in ["Bulb", "Blinds", "Lobby_Interior_Trimsheet", "Lobby_Interior_Baked", "Parralax_Mapping", "Glass_Lobby"]:
					mi.visibility_range_end = 110.0
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				else:
					mi.visibility_range_end = 420.0

	var ab := _true_world_aabb(inst)
	var sb := StaticBody3D.new()
	sb.name = "AtlantaTowerCollider"
	var col := CollisionShape3D.new()
	var cs := BoxShape3D.new()
	cs.size = Vector3(maxf(ab.size.x * 0.92, 16.0), maxf(ab.size.y, 40.0), maxf(ab.size.z * 0.92, 16.0))
	col.shape = cs
	sb.add_child(col)
	inst.add_child(sb)
	sb.global_position = ab.get_center()

func _build_downtown_plaza_overhaul() -> void:
	var plaza := Node3D.new()
	plaza.name = "DowntownPlazaOverhaul"
	plaza.position = DOWNTOWN_PLAZA_POS
	add_child(plaza)
	_plaza_node = plaza

	var stone_mat := StandardMaterial3D.new()
	stone_mat.albedo_texture = load("res://Assets/CityV2/Textures/city_sidewalk_albedo.png")
	stone_mat.albedo_color = Color(0.82, 0.79, 0.74)
	stone_mat.normal_enabled = true
	stone_mat.normal_texture = load("res://Assets/CityV2/Textures/city_sidewalk_normal.png")
	stone_mat.roughness = 0.80
	stone_mat.uv1_scale = Vector3(8.0, 8.0, 1.0)

	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = Color(0.46, 0.28, 0.16)
	wood_mat.roughness = 0.78

	var metal_mat := StandardMaterial3D.new()
	metal_mat.albedo_color = Color(0.22, 0.24, 0.28)
	metal_mat.metallic = 0.65
	metal_mat.roughness = 0.38

	var canopy_mat := StandardMaterial3D.new()
	canopy_mat.albedo_color = Color(0.78, 0.24, 0.18)
	canopy_mat.roughness = 0.72

	var shrub_mat := StandardMaterial3D.new()
	shrub_mat.albedo_color = Color(0.18, 0.45, 0.20)
	shrub_mat.roughness = 0.85

	var flower_mats: Array[StandardMaterial3D] = []
	for fc in [Color(0.92, 0.22, 0.26), Color(0.96, 0.78, 0.18), Color(0.75, 0.32, 0.85)]:
		var fm := StandardMaterial3D.new()
		fm.albedo_color = fc
		fm.roughness = 0.65
		flower_mats.append(fm)

	# Raised travertine plaza deck
	var deck := MeshInstance3D.new()
	var dm := BoxMesh.new(); dm.size = Vector3(46.0, 0.16, 46.0)
	deck.mesh = dm; deck.material_override = stone_mat
	deck.position = Vector3(0.0, 0.08, 0.0)
	deck.visibility_range_end = 260.0
	plaza.add_child(deck)

	# 4 Corner planter beds with flowering shrubs + benches
	for cx in [-18.0, 18.0]:
		for cz in [-18.0, 18.0]:
			var bed := MeshInstance3D.new()
			var bm := BoxMesh.new(); bm.size = Vector3(4.6, 0.42, 4.6)
			bed.mesh = bm; bed.material_override = stone_mat
			bed.position = Vector3(cx, 0.30, cz)
			bed.visibility_range_end = 220.0
			plaza.add_child(bed)

			for bi in range(4):
				var ox := -1.1 + float(bi % 2) * 2.2
				var oz := -1.1 + float(bi / 2) * 2.2
				var bush := MeshInstance3D.new()
				var sm := SphereMesh.new(); sm.radius = 0.65; sm.height = 0.95; sm.radial_segments = 8; sm.rings = 4
				bush.mesh = sm; bush.material_override = shrub_mat
				bush.position = Vector3(cx + ox, 0.72, cz + oz)
				bush.visibility_range_end = 180.0
				plaza.add_child(bush)

				var fl := MeshInstance3D.new()
				var fm := SphereMesh.new(); fm.radius = 0.16; fm.height = 0.24; fm.radial_segments = 6; fm.rings = 3
				fl.mesh = fm; fl.material_override = flower_mats[bi % flower_mats.size()]
				fl.position = Vector3(cx + ox * 0.85, 1.12, cz + oz * 0.85)
				fl.visibility_range_end = 150.0
				plaza.add_child(fl)

	# Outdoor Downtown Cafe Terrace on West Plaza edge (x = -26, z = 4)
	var cafe := Node3D.new()
	cafe.name = "DowntownPlazaCafe"
	cafe.position = Vector3(-26.0, 0.16, 4.0)
	plaza.add_child(cafe)

	for px in [-4.5, 4.5]:
		for pz in [-4.5, 4.5]:
			var post := MeshInstance3D.new()
			var pm := BoxMesh.new(); pm.size = Vector3(0.24, 3.4, 0.24)
			post.mesh = pm; post.material_override = metal_mat
			post.position = Vector3(px, 1.7, pz)
			post.visibility_range_end = 200.0
			cafe.add_child(post)

	var perg := MeshInstance3D.new()
	var pgm := BoxMesh.new(); pgm.size = Vector3(10.2, 0.18, 10.2)
	perg.mesh = pgm; perg.material_override = wood_mat
	perg.position = Vector3(0.0, 3.45, 0.0)
	perg.visibility_range_end = 220.0
	cafe.add_child(perg)

	for tx in [-2.2, 2.2]:
		for tz in [-2.0, 2.0]:
			var tbl := MeshInstance3D.new()
			var tm := CylinderMesh.new(); tm.top_radius = 0.75; tm.bottom_radius = 0.75; tm.height = 0.08; tm.radial_segments = 10
			tbl.mesh = tm; tbl.material_override = wood_mat
			tbl.position = Vector3(tx, 0.78, tz)
			tbl.visibility_range_end = 160.0
			cafe.add_child(tbl)

			var leg := MeshInstance3D.new()
			var lm := CylinderMesh.new(); lm.top_radius = 0.08; lm.bottom_radius = 0.28; lm.height = 0.76; lm.radial_segments = 8
			leg.mesh = lm; leg.material_override = metal_mat
			leg.position = Vector3(tx, 0.38, tz)
			leg.visibility_range_end = 160.0
			cafe.add_child(leg)

			var para := MeshInstance3D.new()
			var um := CylinderMesh.new(); um.top_radius = 0.05; um.bottom_radius = 1.45; um.height = 0.45; um.radial_segments = 10
			para.mesh = um; para.material_override = canopy_mat
			para.position = Vector3(tx, 2.35, tz)
			para.visibility_range_end = 180.0
			cafe.add_child(para)

	var cafe_light := OmniLight3D.new()
	cafe_light.position = Vector3(0.0, 3.1, 0.0)
	cafe_light.light_color = Color(1.0, 0.84, 0.60)
	cafe_light.light_energy = 1.5
	cafe_light.omni_range = 16.0
	cafe_light.shadow_enabled = false
	cafe.add_child(cafe_light)

func _build_coastal_palms_multimesh() -> void:
	var ps: PackedScene = load(PALM_PATH)
	if ps == null:
		return
	var proto := ps.instantiate() as Node3D
	var raw_ab := _true_world_aabb(proto)
	var base_scale := 7.8 / maxf(raw_ab.size.y, 0.01)
	var proto_center := raw_ab.get_center()
	var proto_min_y := raw_ab.position.y

	var mesh_entries: Array[Dictionary] = []
	_gather_meshes_with_xf(proto, Transform3D.IDENTITY, mesh_entries)
	if mesh_entries.is_empty():
		proto.queue_free()
		return

	# Downscale palm normal/roughness maps to 256px for VRAM efficiency
	var tex_cache := {}
	for entry in mesh_entries:
		var mi: MeshInstance3D = entry["mi"]
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.get_active_material(s)
			if mat is StandardMaterial3D:
				_optimize_mat_textures(mat as StandardMaterial3D, 512, 256, tex_cache)

	var coastal_spots := [
		{"pos": Vector3(-470.0, 0.0, -988.0), "rot": 0.2, "s": 1.00},
		{"pos": Vector3(-430.0, 0.0, -988.0), "rot": 1.4, "s": 1.08},
		{"pos": Vector3(-390.0, 0.0, -988.0), "rot": 2.7, "s": 0.95},
		{"pos": Vector3(-310.0, 0.0, -988.0), "rot": 0.9, "s": 1.04},
		{"pos": Vector3(-270.0, 0.0, -988.0), "rot": 3.8, "s": 0.98},
		{"pos": Vector3(-230.0, 0.0, -988.0), "rot": 5.1, "s": 1.06}
	]
	var resort_spots := [
		{"pos": Vector3(28.0, 0.0, -885.0), "rot": 0.6, "s": 1.02},
		{"pos": Vector3(100.0, 0.0, -885.0), "rot": 2.1, "s": 1.10},
		{"pos": Vector3(172.0, 0.0, -885.0), "rot": 4.2, "s": 0.96},
		{"pos": Vector3(28.0, 0.0, -815.0), "rot": 1.7, "s": 1.00},
		{"pos": Vector3(172.0, 0.0, -815.0), "rot": 3.1, "s": 1.05},
		{"pos": Vector3(72.0, 0.0, -925.0), "rot": 0.4, "s": 0.94},
		{"pos": Vector3(128.0, 0.0, -925.0), "rot": 2.8, "s": 1.03}
	]

	_palm_mm_root = Node3D.new()
	_palm_mm_root.name = "CoconutPalmsMultiMesh"
	add_child(_palm_mm_root)

	_spawn_palm_zone_batch("CoastalPalms", Vector3(-350.0, 0.0, -988.0), coastal_spots, mesh_entries, proto_center, proto_min_y, base_scale)
	_spawn_palm_zone_batch("ResortPalms", Vector3(100.0, 0.0, -875.0), resort_spots, mesh_entries, proto_center, proto_min_y, base_scale)

	var trunk_sb := StaticBody3D.new()
	trunk_sb.name = "PalmTrunkColliders"
	var cyl_shape := CylinderShape3D.new()
	cyl_shape.radius = 0.35
	cyl_shape.height = 4.0
	for sp in coastal_spots + resort_spots:
		var col := CollisionShape3D.new()
		col.shape = cyl_shape
		col.position = sp["pos"] + Vector3(0.0, 2.0, 0.0)
		trunk_sb.add_child(col)
	_palm_mm_root.add_child(trunk_sb)
	proto.queue_free()

func _spawn_palm_zone_batch(zone_name: String, zone_origin: Vector3, spots: Array, mesh_entries: Array[Dictionary], proto_center: Vector3, proto_min_y: float, base_scale: float) -> void:
	var zone_node := Node3D.new()
	zone_node.name = zone_name
	zone_node.position = zone_origin
	_palm_mm_root.add_child(zone_node)

	for entry in mesh_entries:
		var mi: MeshInstance3D = entry["mi"]
		var mi_xf: Transform3D = entry["xf"]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mi.mesh
		mm.instance_count = spots.size()
		var mi_centered_xf := Transform3D(Basis.IDENTITY, Vector3(-proto_center.x, -proto_min_y, -proto_center.z)) * mi_xf
		for i in range(spots.size()):
			var sp: Dictionary = spots[i]
			var s_val: float = base_scale * sp["s"]
			var local_pos: Vector3 = sp["pos"] - zone_origin
			var root_xf := Transform3D(Basis(Vector3.UP, sp["rot"]).scaled(Vector3.ONE * s_val), local_pos)
			mm.set_instance_transform(i, root_xf * mi_centered_xf)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "MM_" + mi.name
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 220.0
		zone_node.add_child(mmi)

func _build_arterial_street_lights_multimesh() -> void:
	var ps: PackedScene = load(STREET_LIGHT_PATH)
	if ps == null:
		return
	var proto := ps.instantiate() as Node3D
	var mesh_entries: Array[Dictionary] = []
	_gather_meshes_with_xf(proto, Transform3D.IDENTITY, mesh_entries)
	if mesh_entries.is_empty():
		proto.queue_free()
		return
	var ab := _true_world_aabb(proto)
	var base_scale := 6.5 / maxf(ab.size.y, 0.1)
	var proto_center := ab.get_center()
	var proto_min_y := ab.position.y

	var sl_root := Node3D.new()
	sl_root.name = "ArterialStreetLights_MM"
	add_child(sl_root)
	_lights_root = sl_root

	var zones := [
		{"name": "DowntownPlazaLights", "origin": Vector3(50.0, 0.0, -250.0), "spots": []},
		{"name": "CoastalPromenadeLights", "origin": Vector3(-150.0, 0.0, -878.0), "spots": []},
		{"name": "GrandMarinaLights", "origin": Vector3(918.0, 0.0, -380.0), "spots": []},
	]
	for x in range(-120, 121, 30):
		(zones[0]["spots"] as Array).append({"pos": Vector3(float(x), 0.12, -238.0), "rot": 0.0})
		(zones[0]["spots"] as Array).append({"pos": Vector3(float(x), 0.12, -262.0), "rot": PI})
	for x in range(-450, 151, 35):
		(zones[1]["spots"] as Array).append({"pos": Vector3(float(x), 0.15, -878.0), "rot": 0.0})
	for z in range(-620, -139, 40):
		(zones[2]["spots"] as Array).append({"pos": Vector3(918.0, 0.15, float(z)), "rot": -PI * 0.5})

	for zdef in zones:
		var znode := Node3D.new()
		znode.name = zdef["name"]
		znode.position = zdef["origin"]
		sl_root.add_child(znode)
		var spots: Array = zdef["spots"]
		for entry in mesh_entries:
			var mi: MeshInstance3D = entry["mi"]
			var mi_xf: Transform3D = entry["xf"]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mi.mesh
			mm.instance_count = spots.size()
			var mi_centered_xf := Transform3D(Basis.IDENTITY, Vector3(-proto_center.x, -proto_min_y, -proto_center.z)) * mi_xf
			for i in range(spots.size()):
				var sp: Dictionary = spots[i]
				var local_pos: Vector3 = sp["pos"] - (zdef["origin"] as Vector3)
				var root_xf := Transform3D(Basis(Vector3.UP, sp["rot"]).scaled(Vector3.ONE * base_scale), local_pos)
				mm.set_instance_transform(i, root_xf * mi_centered_xf)
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "MM_SL_" + mi.name
			mmi.multimesh = mm
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.visibility_range_end = 260.0
			znode.add_child(mmi)

	proto.queue_free()

func _build_cybertruck_test() -> void:
	var ps: PackedScene = load(CYBERTRUCK_PATH)
	if ps == null:
		return
	var inst := ps.instantiate() as Node3D
	inst.name = "TeslaCybertruck_SeparateTest"
	_normalize_height_and_ground(inst, 1.78, CYBERTRUCK_POS)
	inst.rotation_degrees.y = -35.0
	add_child(inst)
	_cybertruck_node = inst

	# Task 17.24.1: Fix abnormal sparkling metallic/normal reflections on Cybertruck in Forward Mobile
	var meshes: Array[MeshInstance3D] = []
	_gather_meshes(inst, meshes)
	var tex_cache := {}
	for mi in meshes:
		mi.visibility_range_end = 220.0
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.get_active_material(s)
			if mat is StandardMaterial3D:
				var sm := mat as StandardMaterial3D
				var mname := sm.resource_name
				_optimize_mat_textures(sm, 512, 256, tex_cache)
				if mname == "car_paint_mat" or mname == "body_mat" or mname == "trunk_mat":
					sm.metallic = 0.68
					sm.roughness = 0.36
					sm.metallic_specular = 0.45
					sm.normal_enabled = false
					sm.roughness_texture = null
					sm.metallic_texture = null
				elif mname == "glass_windows_mat":
					sm.metallic = 0.15
					sm.roughness = 0.08
					sm.albedo_color = Color(0.08, 0.11, 0.14, 0.78)
					sm.normal_enabled = false
				elif mname == "wheel_mat":
					sm.metallic = 0.12
					sm.roughness = 0.78

	var ab := _true_world_aabb(inst)
	var sb := StaticBody3D.new()
	sb.name = "CybertruckCollider"
	var col := CollisionShape3D.new()
	var cs := BoxShape3D.new()
	cs.size = Vector3(2.1, 1.78, 5.6)
	col.shape = cs
	sb.add_child(col)
	inst.add_child(sb)
	sb.global_position = Vector3(ab.get_center().x, 0.90, ab.get_center().z)
	sb.rotation_degrees.y = -35.0

func _build_marina_yacht_lod() -> void:
	var ps: PackedScene = load(YACHT_PATH)
	if ps == null:
		return
	var inst := ps.instantiate() as Node3D
	inst.name = "FrickiesYacht_GrandMarina"
	_normalize_height_and_ground(inst, 11.5, YACHT_POS)
	inst.position.y -= 1.35
	_yacht_base_y = inst.position.y
	add_child(inst)
	_yacht_node = inst

	var meshes: Array[MeshInstance3D] = []
	_gather_meshes(inst, meshes)
	var tex_cache := {}
	for mi in meshes:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 400.0
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.get_active_material(s)
			if mat is StandardMaterial3D:
				_optimize_mat_textures(mat as StandardMaterial3D, 512, 256, tex_cache)

func _optimize_mat_textures(sm: StandardMaterial3D, max_albedo: int, max_secondary: int, cache: Dictionary) -> void:
	_replace_tex_slot(sm, "albedo_texture", max_albedo, cache, false)
	_replace_tex_slot(sm, "normal_texture", max_secondary, cache, true)
	_replace_tex_slot(sm, "roughness_texture", max_secondary, cache, false)
	_replace_tex_slot(sm, "metallic_texture", max_secondary, cache, false)
	_replace_tex_slot(sm, "emission_texture", max_secondary, cache, false)

## PROF14 WS-B root fix for the downtown resize/mipmaps ERRORs
## (18+18 in the prof13 wsG tour): the old code called
## Image.resize()/generate_mipmaps() directly on whatever
## get_image() returned and set_image()d it back in place. When the
## shared Atlanta textures had already been S3TC-compressed by
## CityCellBuilder's residency pass, resize/mipmaps on a compressed
## format errored and the downscale silently never happened; the
## in-place set_image also freed/recreated the texture RID under
## live materials (the item0 Vulkan error pattern). Now: work on a
## duplicate, decompress first, cap, mipmap, S3TC-compress, and
## assign a FRESH ImageTexture to the material slot. The source
## texture is never mutated, so other users of it are unaffected.
func _replace_tex_slot(sm: StandardMaterial3D, prop: String, max_dim: int, cache: Dictionary, is_normal: bool) -> void:
	var tex: Texture2D = sm.get(prop)
	if tex == null or not (tex is ImageTexture):
		return
	var key := "%d:%d:%s" % [tex.get_instance_id(), max_dim, str(is_normal)]
	if not cache.has(key):
		cache[key] = _downscaled_texture(tex as ImageTexture, max_dim, is_normal)
	var fresh: Texture2D = cache[key]
	if fresh != null and fresh != tex:
		sm.set(prop, fresh)

func _downscaled_texture(tex: ImageTexture, max_dim: int, is_normal: bool) -> Texture2D:
	var img := tex.get_image()
	if img == null:
		return null
	if img.is_compressed() and maxi(img.get_width(), img.get_height()) <= max_dim:
		return null # already VRAM-small
	var work := img.duplicate() as Image
	if work.is_compressed() and work.decompress() != OK:
		return null
	if work.get_format() != Image.FORMAT_RGB8 and work.get_format() != Image.FORMAT_RGBA8:
		work.convert(Image.FORMAT_RGBA8)
	var scale := minf(1.0, float(max_dim) / float(maxi(work.get_width(), work.get_height())))
	var nw := maxi(16, int(float(work.get_width()) * scale) / 4 * 4)
	var nh := maxi(16, int(float(work.get_height()) * scale) / 4 * 4)
	if nw != work.get_width() or nh != work.get_height():
		work.resize(nw, nh, Image.INTERPOLATE_BILINEAR)
	work.generate_mipmaps()
	var src := Image.COMPRESS_SOURCE_NORMAL if is_normal else Image.COMPRESS_SOURCE_GENERIC
	if work.compress(Image.COMPRESS_S3TC, src) != OK:
		# Still return the downscaled image: smaller than the source
		# and, unlike the old path, error-free.
		return ImageTexture.create_from_image(work)
	return ImageTexture.create_from_image(work)

func _normalize_height_and_ground(inst: Node3D, target_h: float, world_pos: Vector3) -> void:
	var ab := _true_world_aabb(inst)
	if ab.size.y > 0.001:
		inst.scale = Vector3.ONE * (target_h / ab.size.y)
	ab = _true_world_aabb(inst)
	var c := ab.get_center()
	inst.position = world_pos - Vector3(c.x, ab.position.y, c.z)

func _gather_meshes(n: Node, out: Array[MeshInstance3D]) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		out.append(n as MeshInstance3D)
	for c in n.get_children():
		_gather_meshes(c, out)

func _gather_meshes_with_xf(n: Node, cur_xf: Transform3D, out: Array[Dictionary]) -> void:
	var xf := cur_xf * (n as Node3D).transform if n is Node3D else cur_xf
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		out.append({"mi": n as MeshInstance3D, "xf": xf})
	for c in n.get_children():
		_gather_meshes_with_xf(c, xf, out)

func _true_world_aabb(root: Node3D) -> AABB:
	var box := AABB()
	var first := true
	var stack: Array[Dictionary] = [{"node": root, "xf": root.transform}]
	while not stack.is_empty():
		var item: Dictionary = stack.pop_back()
		var n: Node = item["node"]
		var xf: Transform3D = item["xf"]
		for c in n.get_children():
			var cxf := xf * (c as Node3D).transform if c is Node3D else xf
			stack.append({"node": c, "xf": cxf})
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mi := n as MeshInstance3D
			for s in range(mi.mesh.get_surface_count()):
				var arr := mi.mesh.surface_get_arrays(s)
				var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				for v in verts:
					var wv := xf * v
					if first:
						box = AABB(wv, Vector3.ZERO); first = false
					else:
						box = box.expand(wv)
	return box
