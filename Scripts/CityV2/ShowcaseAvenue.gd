extends Node3D
## FIX WS-F — AAA visual prototype showcase (ONE street, ONE vehicle,
## hero material fidelity). Additive only: no existing system edited
## except the 5-line hook in CoastalTestRoot. Spawn Financial avenue
## (x 505..620, road z=-176) dressed to the target standard Ashraf
## judges before any citywide rollout (approval gate).
##
## Honest scope: hero + sedan are the existing real models (MakeHuman
## hero GLB, Vinish luxury sedan GLB) — NO new photoreal model is
## claimed. What is new: photographic CC0 PBR sets (Poly Haven, see
## CREDITS.md WS-F), real added geometry (pilasters, storefront glass
## + mullions, awnings, planters, benches, lamps, cafe set, bus
## shelter, panel gaps, chrome, leather interior), and material
## fidelity (anisotropy, clearcoat paint, skin/hair/eye response).
## Permanent daytime preserved; no night code touched.

const TEX := "res://Assets/Showcase/show_%s_%s.jpg"
const SEDAN := "res://Assets/Vehicles/Cars/vinish_luxury_sedan.glb"
const VPOS := Vector3(572.0, 0.05, -180.5)
var _hero: Node3D
var _mats: Dictionary = {}
var _built := false
var stats := {}

func setup(hero: Node3D, _hs: Node = null, _g: Node = null, _hud: Node = null) -> void:
	_hero = hero
	call_deferred("_build")

func _tex(name: String, kind: String) -> Texture2D:
	var p := TEX % [name, kind]
	return load(p) if ResourceLoader.exists(p) else null

func _pbr(name: String, uv: float, rough_mul: float = 1.0, tint := Color.WHITE) -> StandardMaterial3D:
	var key := "%s|%s|%s" % [name, uv, tint]
	if _mats.has(key): return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = _tex(name, "albedo")
	m.albedo_color = tint
	m.normal_enabled = true
	m.normal_texture = _tex(name, "normal")
	m.normal_scale = 0.85
	m.roughness_texture = _tex(name, "roughness")
	m.roughness = rough_mul
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.uv1_scale = Vector3(uv, uv, uv)
	_mats[key] = m
	return m

func _flat(key: String, c: Color, rough: float, metal: float = 0.0, emis := Color.BLACK, e_mul: float = 0.0) -> StandardMaterial3D:
	if _mats.has(key): return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if e_mul > 0.0:
		m.emission_enabled = true
		m.emission = emis
		m.emission_energy_multiplier = e_mul
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mats[key] = m
	return m

func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO, shadow := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new(); bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 220.0
	parent.add_child(mi)
	return mi

func _cyl(parent: Node3D, r0: float, r1: float, h: float, pos: Vector3, mat: Material, rot := Vector3.ZERO, seg := 14) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r0; cm.bottom_radius = r1; cm.height = h; cm.radial_segments = seg
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 220.0
	parent.add_child(mi)
	return mi

## MultiMesh batch: one draw call for N copies of a unit box/cylinder/sphere.
func _batch(parent: Node3D, kind: String, mat: Material, xforms: Array, shadow := false) -> void:
	if xforms.is_empty(): return
	var mesh: PrimitiveMesh
	match kind:
		"box": mesh = BoxMesh.new(); (mesh as BoxMesh).size = Vector3.ONE
		"cyl": mesh = CylinderMesh.new(); (mesh as CylinderMesh).top_radius = 0.5; (mesh as CylinderMesh).bottom_radius = 0.5; (mesh as CylinderMesh).height = 1.0; (mesh as CylinderMesh).radial_segments = 12
		"sph": mesh = SphereMesh.new(); (mesh as SphereMesh).radius = 0.5; (mesh as SphereMesh).height = 1.0; (mesh as SphereMesh).radial_segments = 14; (mesh as SphereMesh).rings = 10
	mesh.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 220.0
	parent.add_child(mmi)
	stats["batches"] = int(stats.get("batches", 0)) + 1
	stats["instances"] = int(stats.get("instances", 0)) + xforms.size()

func _xf(pos: Vector3, scale: Vector3, yaw_deg: float = 0.0, pitch_deg: float = 0.0) -> Transform3D:
	var b := Basis.from_euler(Vector3(deg_to_rad(pitch_deg), deg_to_rad(yaw_deg), 0.0)).scaled(scale)
	return Transform3D(b, pos)

func _build() -> void:
	if _built: return
	_built = true
	_upgrade_hero()
	_build_sedan()
	_build_street()
	print("[WSF] showcase built ", stats)

# ---------------------------------------------------------------- hero
## Material fidelity only — Ashraf locked the hero's original look
## (blue/white resort shirt, navy shorts, white sneakers). Every
## surface: anisotropic filtering (kills grazing-angle smear that
## reads "cartoon"), skin gets warm subsurface-style response via
## backlight + lower roughness variance, hair alpha-scissor + sheen
## roughness, eyes glossy, outfit fabric normal scale up.
func _upgrade_hero() -> void:
	if _hero == null: return
	var n := 0
	for mi in _hero.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null: continue
		for s in m.mesh.get_surface_count():
			var mat := m.get_surface_override_material(s)
			if mat == null: mat = m.mesh.surface_get_material(s)
			if not (mat is StandardMaterial3D): continue
			var sm := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
			sm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			var path := sm.albedo_texture.resource_path.to_lower() if sm.albedo_texture else ""
			var nm := (m.name + " " + sm.resource_name).to_lower()
			if "skin" in path or "skin" in nm:
				sm.roughness = clampf(sm.roughness, 0.50, 0.62)
				sm.metallic = 0.0
				sm.metallic_specular = 0.35
				if sm.normal_texture: sm.normal_scale = 1.15
				# warm wrap-light feel (daytime sun through skin edges)
				sm.backlight_enabled = true
				sm.backlight = Color(0.16, 0.05, 0.025)
			elif "hair" in path or "hair" in nm or "eyebrow" in path or "eyelash" in path:
				sm.roughness = 0.38
				sm.metallic_specular = 0.6
				if sm.albedo_texture and sm.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
					sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
					sm.alpha_scissor_threshold = 0.35
			elif "eye" in path or "teeth" in path or "tongue" in path:
				sm.roughness = 0.12
				sm.metallic_specular = 0.9
			else:
				# outfit / shoes: fabric response, stronger weave normal
				sm.roughness = clampf(sm.roughness, 0.62, 0.85)
				if sm.normal_texture: sm.normal_scale = 1.25
			m.set_surface_override_material(s, sm)
			n += 1
	stats["hero_surfaces"] = n

# ---------------------------------------------------------------- sedan
func _build_sedan() -> void:
	if get_node_or_null("ShowcaseSedan") != null: return
	var glb = load(SEDAN)
	if glb == null: return
	var car: Node3D = glb.instantiate()
	car.name = "ShowcaseSedan"
	add_child(car)
	car.global_position = VPOS
	car.rotation.y = deg_to_rad(-90.0) # nose east, parked north lane
	# Clearcoat paint + glass + chrome response on existing surfaces.
	var paint := 0
	for mi in car.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null: continue
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		for s in m.mesh.get_surface_count():
			var mat := m.get_surface_override_material(s)
			if mat == null: mat = m.mesh.surface_get_material(s)
			if not (mat is StandardMaterial3D): continue
			var sm := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
			sm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			var c := sm.albedo_color
			var lum := (c.r + c.g + c.b) / 3.0
			if sm.albedo_texture == null and lum > 0.08 and lum < 0.75 and sm.metallic > 0.2:
				# body paint: deep metallic + clearcoat (real car paint stack)
				sm.metallic = 0.85
				sm.roughness = 0.22
				sm.clearcoat_enabled = true
				sm.clearcoat = 1.0
				sm.clearcoat_roughness = 0.08
				paint += 1
			elif sm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or (lum < 0.2 and sm.metallic > 0.5):
				sm.metallic = 0.9
				sm.roughness = 0.06 # glass mirror response
			m.set_surface_override_material(s, sm)
	stats["sedan_paint_surfaces"] = paint
	# Detail kit in car-local space (GLB forward -Z assumed; verified
	# against before-shot orientation). Dimensions from fleet spec.
	var d := Node3D.new(); d.name = "ShowcaseDetail"; car.add_child(d)
	d.rotation.y = PI # GLB nose is +Z; kit authored forward -Z
	var chrome := _flat("chrome", Color(0.78, 0.81, 0.85), 0.14, 1.0)
	var black := _flat("trim", Color(0.04, 0.04, 0.05), 0.5, 0.25)
	var gap := _flat("gap", Color(0.015, 0.015, 0.02), 0.7, 0.0)
	var leather := _pbr("leather", 2.0, 0.85, Color(0.55, 0.42, 0.34))
	var wood := _pbr("wood", 1.0, 0.45)
	# panel gaps: door shut lines, hood, trunk (thin dark insets)
	for side in [-1.0, 1.0]:
		var x: float = side * 1.09
		for z in [-0.55, 0.45, 1.35]:
			_box(d, Vector3(0.012, 0.62, 0.018), Vector3(x, 0.62, z), gap)
		_box(d, Vector3(0.012, 0.018, 3.2), Vector3(x, 0.34, 0.35), gap) # sill line
		_box(d, Vector3(0.03, 0.05, 2.9), Vector3(side * 1.04, 0.16, 0.3), black) # side skirt
		_box(d, Vector3(0.025, 0.035, 2.6), Vector3(x, 1.06, 0.35), chrome) # window chrome
		for z in [-0.05, 0.95]:
			_box(d, Vector3(0.03, 0.035, 0.17), Vector3(x, 0.88, z), chrome) # handles
	_box(d, Vector3(1.5, 0.018, 0.02), Vector3(0, 0.86, -1.55), gap) # hood shut
	_box(d, Vector3(1.45, 0.018, 0.02), Vector3(0, 0.92, 1.95), gap) # trunk shut
	_box(d, Vector3(1.9, 0.09, 0.28), Vector3(0, 0.13, -2.58), black) # front splitter
	_box(d, Vector3(1.65, 0.12, 0.16), Vector3(0, 0.20, 2.40), black) # rear diffuser
	for i in 5:
		_box(d, Vector3(0.03, 0.13, 0.14), Vector3(-0.6 + i * 0.3, 0.18, 2.43), black)
	for side in [-1.0, 1.0]: # exhaust tips
		_cyl(d, 0.045, 0.045, 0.16, Vector3(side * 0.68, 0.24, 2.50), chrome, Vector3(90, 0, 0), 16)
		_cyl(d, 0.032, 0.032, 0.02, Vector3(side * 0.68, 0.24, 2.58), gap, Vector3(90, 0, 0), 16)
	# interior: leather seats, dash, wood trim, screen, wheel, carpet
	_box(d, Vector3(1.8, 0.04, 2.6), Vector3(0, 0.42, 0.35), _flat("carpet", Color(0.07, 0.07, 0.09), 0.95))
	for side in [-0.48, 0.48]:
		_box(d, Vector3(0.56, 0.14, 0.58), Vector3(side, 0.50, 0.05), leather)
		_box(d, Vector3(0.56, 0.55, 0.14), Vector3(side, 0.80, 0.38), leather, Vector3(-12, 0, 0))
		_box(d, Vector3(0.30, 0.18, 0.10), Vector3(side, 1.16, 0.46), leather, Vector3(-12, 0, 0))
	_box(d, Vector3(1.7, 0.14, 0.55), Vector3(0, 0.52, 1.15), leather) # rear bench
	_box(d, Vector3(1.7, 0.50, 0.14), Vector3(0, 0.82, 1.45), leather, Vector3(-14, 0, 0))
	_box(d, Vector3(1.85, 0.22, 0.42), Vector3(0, 0.98, -0.78), _flat("dash", Color(0.09, 0.09, 0.11), 0.6, 0.1))
	_box(d, Vector3(1.85, 0.05, 0.03), Vector3(0, 0.92, -0.56), wood)
	_box(d, Vector3(0.34, 0.22, 0.03), Vector3(0, 1.08, -0.60), _flat("screen", Color(0.05, 0.12, 0.18), 0.15, 0.4, Color(0.15, 0.45, 0.75), 1.2), Vector3(-10, 0, 0))
	_box(d, Vector3(0.30, 0.10, 0.85), Vector3(0, 0.62, -0.05), leather) # console
	var wheel := MeshInstance3D.new()
	var tor := TorusMesh.new(); tor.inner_radius = 0.16; tor.outer_radius = 0.19; tor.rings = 20; tor.ring_segments = 10
	wheel.mesh = tor; wheel.material_override = leather
	wheel.position = Vector3(-0.48, 0.98, -0.48); wheel.rotation_degrees = Vector3(72, 0, 0)
	d.add_child(wheel)
	_cyl(d, 0.035, 0.035, 0.30, Vector3(-0.48, 0.94, -0.62), black, Vector3(72, 0, 0), 10)

# ---------------------------------------------------------------- street
func _build_street() -> void:
	var root := Node3D.new(); root.name = "ShowcaseStreet"; add_child(root)
	var stone := _pbr("stone", 3.0, 0.9)
	var marble := _pbr("marble", 2.0, 0.55, Color(0.72, 0.72, 0.74))
	var pave := _pbr("pavement", 14.0, 0.95, Color(0.60, 0.60, 0.62))
	var fabric := _pbr("fabric", 2.0, 0.9)
	var wood := _pbr("wood", 1.5, 0.7)
	var glass := _flat("shopglass", Color(0.20, 0.30, 0.40), 0.12, 0.65)
	var chrome := _flat("chrome", Color(0.78, 0.81, 0.85), 0.14, 1.0)
	var iron := _flat("iron", Color(0.10, 0.11, 0.13), 0.45, 0.7)
	var leaf := _flat("leaf", Color(0.62, 0.95, 0.60), 0.9)
	if ResourceLoader.exists("res://Assets/CityV2/Textures/city_leaf_cutout_albedo.png"):
		leaf.albedo_texture = load("res://Assets/CityV2/Textures/city_leaf_cutout_albedo.png")
		leaf.uv1_scale = Vector3(3, 3, 3)
	var names_n := ["FRESH MARKET", "BOUTIQUE", "CITY BANK", "COASTAL CAFE", "PHARMACY", "BOOKS & CO", "HOTEL AZURE", "GYM"]
	var names_s := ["BAKERY", "JEWELLERY", "TRAVEL", "BARBER", "FLORIST", "ELECTRONICS", "RESTAURANT", "OPTICS"]
	var pil: Array = []; var mul: Array = []; var shrubs: Array = []
	var boll: Array = []; var bands: Array = []; var poles: Array = []
	var arms: Array = []; var heads: Array = []; var slats: Array = []
	var legs: Array = []; var planters: Array = []; var trunks: Array = []
	var canopies: Array = []; var awn: Array = []; var banners: Array = []
	for side_i in 2:
		var north := side_i == 0
		var zf := -189.0 if north else -163.0 # facade line
		var dir := 1.0 if north else -1.0 # toward road
		var zc := zf + dir * 2.6 # sidewalk centre
		# photographic pavement slab + marble plinth + stone cornice
		_box(root, Vector3(118, 0.06, 5.6), Vector3(562, 0.10, zc), pave)
		_box(root, Vector3(118, 0.55, 0.35), Vector3(562, 0.30, zf + dir * 0.18), marble)
		_box(root, Vector3(118, 0.32, 0.55), Vector3(562, 4.35, zf + dir * 0.28), stone)
		_box(root, Vector3(118, 0.14, 0.30), Vector3(562, 4.02, zf + dir * 0.20), marble)
		var names := names_n if north else names_s
		for i in 16:
			var x := 508.0 + i * 7.2
			pil.append(_xf(Vector3(x, 2.25, zf + dir * 0.30), Vector3(0.55, 4.5, 0.55)))
			# storefront glass bay between pilasters + mullions
			_box(root, Vector3(6.4, 3.3, 0.10), Vector3(x + 3.6, 2.05, zf + dir * 0.16), glass)
			for k in 4:
				mul.append(_xf(Vector3(x + 1.2 + k * 1.6, 2.05, zf + dir * 0.24), Vector3(0.07, 3.3, 0.07)))
			mul.append(_xf(Vector3(x + 3.6, 3.45, zf + dir * 0.24), Vector3(6.4, 0.09, 0.07)))
			# fabric awning, angled, alternating tint via two batches below
			awn.append(_xf(Vector3(x + 3.6, 3.62, zf + dir * 1.05), Vector3(6.2, 0.07, 1.9), 0.0, dir * 24.0))
			if i % 2 == 0 and i / 2 < names.size():
				_sign(root, names[i / 2], Vector3(x + 3.6, 4.62, zf + dir * 0.55), north)
		for i in 12:
			var x := 512.0 + i * 9.5
			planters.append(_xf(Vector3(x, 0.38, zf + dir * 4.35), Vector3(2.6, 0.62, 1.0)))
			shrubs.append(_xf(Vector3(x - 0.7, 0.92, zf + dir * 4.35), Vector3(1.15, 0.75, 0.85)))
			shrubs.append(_xf(Vector3(x + 0.65, 0.98, zf + dir * 4.35), Vector3(1.3, 0.85, 0.9)))
			if i % 3 == 1: # street tree in planter
				trunks.append(_xf(Vector3(x, 1.9, zf + dir * 4.35), Vector3(0.34, 3.2, 0.34)))
				canopies.append(_xf(Vector3(x, 4.6, zf + dir * 4.35), Vector3(3.4, 2.9, 3.4)))
				canopies.append(_xf(Vector3(x + 0.9, 3.9, zf + dir * 4.1), Vector3(2.3, 2.0, 2.3)))
			if i % 2 == 0: # bench: wood slats + iron legs
				var bz := zf + dir * 3.4
				for s in 4:
					slats.append(_xf(Vector3(x + 4.4, 0.52, bz - 0.24 + s * 0.16), Vector3(2.2, 0.05, 0.13)))
				for s in 3:
					slats.append(_xf(Vector3(x + 4.4, 0.78 + s * 0.17, bz - dir * 0.30), Vector3(2.2, 0.13, 0.05), 0.0, dir * 12.0))
				for lx in [-0.95, 0.95]:
					legs.append(_xf(Vector3(x + 4.4 + lx, 0.26, bz), Vector3(0.08, 0.52, 0.55)))
		for i in 10: # lamps + banners
			var x := 514.0 + i * 11.5
			var lz := zf + dir * 5.15
			poles.append(_xf(Vector3(x, 2.9, lz), Vector3(0.17, 5.8, 0.17)))
			arms.append(_xf(Vector3(x, 5.78, lz - dir * 0.75), Vector3(0.10, 0.10, 1.7)))
			heads.append(_xf(Vector3(x, 5.72, lz - dir * 1.55), Vector3(0.34, 0.14, 0.85)))
			banners.append(_xf(Vector3(x + 0.42, 4.35, lz), Vector3(0.72, 1.9, 0.04)))
		for i in 24: # chrome bollards with reflective band
			var x := 507.0 + i * 4.9
			var bz2 := zf + dir * 5.55
			boll.append(_xf(Vector3(x, 0.45, bz2), Vector3(0.20, 0.9, 0.20)))
			bands.append(_xf(Vector3(x, 0.74, bz2), Vector3(0.215, 0.10, 0.215)))
	_batch(root, "box", stone, pil, true)
	_batch(root, "box", iron, mul)
	_batch(root, "box", fabric, awn)
	_batch(root, "box", marble, planters, true)
	_batch(root, "sph", leaf, shrubs, true)
	_batch(root, "cyl", _pbr("wood", 2.0, 0.95, Color(0.55, 0.42, 0.32)), trunks, true)
	_batch(root, "sph", leaf, canopies, true)
	_batch(root, "box", wood, slats)
	_batch(root, "box", iron, legs)
	_batch(root, "cyl", iron, poles)
	_batch(root, "box", iron, arms)
	_batch(root, "box", _flat("lamphead", Color(0.9, 0.93, 0.97), 0.3, 0.4, Color(1, 0.97, 0.9), 0.35), heads)
	_batch(root, "cyl", chrome, boll)
	_batch(root, "cyl", _flat("refl", Color(0.95, 0.85, 0.25), 0.35, 0.2, Color(0.9, 0.75, 0.2), 0.5), bands)
	_batch(root, "box", _pbr("fabric", 1.0, 0.9, Color(0.25, 0.45, 0.85)), banners)
	# cafe set on north sidewalk + bus shelter south
	for i in 3:
		var cx := 548.0 + i * 5.0
		_cyl(root, 0.55, 0.55, 0.05, Vector3(cx, 0.86, -184.6), marble, Vector3.ZERO, 20)
		_cyl(root, 0.05, 0.05, 0.8, Vector3(cx, 0.45, -184.6), iron)
		_cyl(root, 0.04, 0.04, 2.5, Vector3(cx, 1.55, -184.6), wood)
		_cyl(root, 0.06, 1.65, 0.55, Vector3(cx, 2.75, -184.6), _pbr("fabric", 2.0, 0.9, Color(0.92, 0.88, 0.80)), Vector3.ZERO, 18)
		for a in [0.0, 120.0, 240.0]:
			var off := Vector3(cos(deg_to_rad(a)), 0, sin(deg_to_rad(a))) * 0.95
			_box(root, Vector3(0.45, 0.05, 0.45), Vector3(cx, 0.52, -184.6) + off, wood, Vector3(0, -a, 0))
			_box(root, Vector3(0.45, 0.55, 0.05), Vector3(cx, 0.85, -184.6) + off * 1.25, wood, Vector3(0, -a + 90, 0))
	_box(root, Vector3(4.6, 0.08, 1.5), Vector3(592, 2.62, -165.6), glass) # shelter roof
	_box(root, Vector3(4.6, 2.3, 0.06), Vector3(592, 1.35, -164.95), glass)
	for sx in [-2.2, 2.2]:
		_cyl(root, 0.06, 0.06, 2.6, Vector3(592 + sx, 1.3, -166.2), chrome)
	_box(root, Vector3(4.2, 0.07, 0.45), Vector3(592, 0.62, -165.4), wood)
	_sign(root, "BUS STOP", Vector3(592, 3.05, -166.0), false)
	# road furniture: manholes, drains, fresh paint, asphalt patches
	var holes: Array = []; var drains: Array = []; var paint_w: Array = []
	for i in 8:
		holes.append(_xf(Vector3(515 + i * 14.0, 0.035, -176 + (3.5 if i % 2 else -3.5)), Vector3(0.85, 0.03, 0.85)))
		drains.append(_xf(Vector3(512 + i * 14.0, 0.035, -182.6), Vector3(1.1, 0.03, 0.4)))
		drains.append(_xf(Vector3(512 + i * 14.0, 0.035, -169.4), Vector3(1.1, 0.03, 0.4)))
	for i in 20:
		paint_w.append(_xf(Vector3(508 + i * 5.8, 0.04, -176.0), Vector3(3.0, 0.02, 0.16)))
	_batch(root, "cyl", iron, holes)
	_batch(root, "box", iron, drains)
	_batch(root, "box", _flat("roadpaint", Color(0.94, 0.95, 0.96), 0.55), paint_w)
	_box(root, Vector3(7, 0.025, 3.2), Vector3(545, 0.03, -179), _flat("patch", Color(0.09, 0.09, 0.10), 0.92))
	_box(root, Vector3(5, 0.025, 2.6), Vector3(596, 0.03, -173), _flat("patch", Color(0.09, 0.09, 0.10), 0.92))

func _sign(parent: Node3D, text: String, pos: Vector3, north: bool) -> void:
	_box(parent, Vector3(5.6, 0.85, 0.14), pos + Vector3(0, 0, -0.10 if north else 0.10),
		_flat("signbg", Color(0.06, 0.09, 0.14), 0.35, 0.5))
	var l := Label3D.new()
	l.text = text
	l.font_size = 128
	l.pixel_size = 0.0042
	l.modulate = Color(0.98, 0.92, 0.78)
	l.outline_size = 10
	l.outline_modulate = Color(0.05, 0.05, 0.08)
	l.position = pos + Vector3(0, 0, 0.02 if north else -0.02)
	if not north: l.rotation.y = PI
	l.visibility_range_end = 180.0
	parent.add_child(l)
	stats["signs"] = int(stats.get("signs", 0)) + 1
