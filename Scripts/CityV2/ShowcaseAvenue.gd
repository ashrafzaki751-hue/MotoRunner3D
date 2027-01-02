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
var _sign_boxes: Array = [] # PROF11: sign backing boxes, one batch
var _sign_cols: Array = [] # PROF15 wsC per-sign backing colour
var _car_detail: Dictionary = {} # PROF11: parked-car detail, world-space buckets
var _car_detail_col: Dictionary = {} # PROF12 instance colours (wheel well+hub one batch)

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
func _batch(parent: Node3D, kind: String, mat: Material, xforms: Array, shadow := false, vis := 220.0, colors: Array = []) -> void:
	if xforms.is_empty(): return
	var mesh: PrimitiveMesh
	match kind:
		"box": mesh = BoxMesh.new(); (mesh as BoxMesh).size = Vector3.ONE
		"cyl": mesh = CylinderMesh.new(); (mesh as CylinderMesh).top_radius = 0.5; (mesh as CylinderMesh).bottom_radius = 0.5; (mesh as CylinderMesh).height = 1.0; (mesh as CylinderMesh).radial_segments = 12
		"sph": mesh = SphereMesh.new(); (mesh as SphereMesh).radius = 0.5; (mesh as SphereMesh).height = 1.0; (mesh as SphereMesh).radial_segments = 14; (mesh as SphereMesh).rings = 10
		"cone": mesh = CylinderMesh.new(); (mesh as CylinderMesh).top_radius = 0.10; (mesh as CylinderMesh).bottom_radius = 0.5; (mesh as CylinderMesh).height = 1.0; (mesh as CylinderMesh).radial_segments = 14
		"quad": mesh = QuadMesh.new(); (mesh as QuadMesh).size = Vector2.ONE
	mesh.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	# PROF13 root fix: use_colors MUST be toggled while instance_count
	# is still 0, else engine ERROR x6 and colours never apply.
	if colors.size() == xforms.size():
		mm.use_colors = true
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		if mm.use_colors:
			mm.set_instance_color(i, colors[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = vis
	parent.add_child(mmi)
	stats["batches"] = int(stats.get("batches", 0)) + 1
	stats["instances"] = int(stats.get("instances", 0)) + xforms.size()

func _xf(pos: Vector3, scale: Vector3, yaw_deg: float = 0.0, pitch_deg: float = 0.0) -> Transform3D:
	var b := Basis.from_euler(Vector3(deg_to_rad(pitch_deg), deg_to_rad(yaw_deg), 0.0)).scaled_local(scale) # PROF13: scaled() scaled in parent space -> wheel discs became horizontal white plates
	return Transform3D(b, pos)

func _build() -> void:
	if _built: return
	_built = true
	_upgrade_hero()
	_build_sedan()
	_build_road15()
	_build_street()
	if not OS.get_cmdline_user_args().has("--wse9-off"):
		_build_prof9()
	if not OS.get_cmdline_user_args().has("--wse10-off"):
		_build_prof10()
	if not OS.get_cmdline_user_args().has("--p4-off"):
		_build_phase4()
		_build_district() # SLICE D
		_build_phase3_districts() # PHASE3 U23
	_build_phase9_nature() # PHASE9 nature
	_build_phase12_density() # PHASE12 density/coherence
	_build_phase13() # PHASE13 buildings/fleet
	_build_phase14() # PHASE14 districts/interiors/shops
	_build_phase15() # PHASE15 hero/people2 + Port/Harbor ground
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
				sm.metallic = 0.15 # PROF19 wsC was 0.35: metallic sky tint saturated the paint
				sm.roughness = 0.38
				sm.metallic_specular = 0.38
				if c.b > c.r * 1.15: # PROF20 wsC blue paint -> warm slate (0.55 desat still navy)
					var g19 := (c.r + c.g + c.b) / 3.0
					sm.albedo_color = Color(lerpf(c.r, g19, 0.85) * 1.18, lerpf(c.g, g19, 0.85) * 1.10, lerpf(c.b, g19, 0.85) * 0.94, c.a)
				sm.clearcoat_enabled = true
				sm.clearcoat = 0.25 # PROF20 wsC was 0.40
				sm.clearcoat_roughness = 0.32
				paint += 1
			elif sm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or (lum < 0.2 and sm.metallic > 0.5):
				sm.metallic = 0.12 # PROF20 wsC calmer glass (was 0.25)
				sm.roughness = 0.26 # PROF20 wsC less sky mirror
				sm.metallic_specular = 0.35
			m.set_surface_override_material(s, sm)
	stats["sedan_paint_surfaces"] = paint
	# Detail kit in car-local space (GLB forward -Z assumed; verified
	# against before-shot orientation). Dimensions from fleet spec.
	var d := Node3D.new(); d.name = "ShowcaseDetail"; car.add_child(d)
	d.rotation.y = PI # GLB nose is +Z; kit authored forward -Z
	var chrome := _flat("chrome", Color(0.83, 0.82, 0.80), 0.14, 1.0)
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
	# PROF14 WS-C: the showcase sedan is static display (not enterable
	# no WheelRig), so merge its GLB + detail-kit surfaces by material
	# with the same guarded merge as the parked cars.
	if not OS.get_cmdline_user_args().has("--wsc14-nomerge"):
		_merge_parked_visual(car)

# ---------------------------------------------------------------- road15
## PROF15 wsC defect 7: resurface both showcase roads with downloaded
## Poly Haven clean_asphalt (CC0 1.0, polyhaven.com/a/clean_asphalt,
## 1k diff/nor_gl/rough -> show_15_asphalt_*). The resident road
## texture is asphalt_02: its crack + high-contrast speckle repeats
## every tile (noisy/repetitive). clean_asphalt has no crack and calm
## grain; large 10 m world-triplanar tile + lane-polish strips break
## repetition. Visual only (no collision), top at y=0.018 under the
## existing paint/manholes (y>=0.028). 2 slabs + 1 strip batch.
func _build_road15() -> void:
	if not ResourceLoader.exists("res://Assets/Showcase/show_15_asphalt_albedo.jpg"):
		return
	var root := Node3D.new(); root.name = "Prof15Road"; add_child(root)
	var m := StandardMaterial3D.new()
	m.albedo_texture = load("res://Assets/Showcase/show_15_asphalt_albedo.jpg")
	m.albedo_color = Color(0.92, 0.91, 0.89) # neutral warm grey
	m.normal_enabled = true
	m.normal_texture = load("res://Assets/Showcase/show_15_asphalt_normal.jpg")
	m.normal_scale = 0.45 # calm: no speckle sparkle at grazing angle
	m.roughness_texture = load("res://Assets/Showcase/show_15_asphalt_roughness.jpg")
	m.roughness = 0.97
	m.metallic = 0.0
	m.metallic_specular = 0.12
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(0.10, 0.10, 0.10) # 10 m tile
	var slabs: Array = [
		_xf(Vector3(550, 0.0, -100), Vector3(16.6, 0.036, 188.0)), # N-S clip avenue
		_xf(Vector3(562, -0.004, -176), Vector3(118.0, 0.036, 15.4))] # E-W showcase street
	_batch(root, "box", m, slabs, false, 300.0)
	# lane polish: darker worn wheel tracks, translucent, breaks tiling
	var polish := _flat("roadpolish15", Color(0.05, 0.05, 0.055, 0.20), 0.55)
	polish.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var strips: Array = []
	for lx in [-4.4, -1.6, 1.6, 4.4]:
		strips.append(_xf(Vector3(550 + lx, 0.021, -100), Vector3(1.15, 0.006, 186.0)))
	for lz in [-4.2, -1.5, 1.5, 4.2]:
		strips.append(_xf(Vector3(562, 0.017, -176 + lz), Vector3(116.0, 0.006, 1.15)))
	_batch(root, "box", polish, strips, false, 220.0)
	stats["prof15_road_slabs"] = slabs.size()

# ---------------------------------------------------------------- street
func _build_street() -> void:
	var root := Node3D.new(); root.name = "ShowcaseStreet"; add_child(root)
	var stone := _pbr("stone", 3.0, 0.9, Color(1.24, 1.05, 0.80)) # PROF16 wsC warm stone (pilasters read green-grey)
	var marble := _pbr("marble", 2.0, 0.55, Color(0.72, 0.72, 0.74))
	var pave := _pbr("pavement", 14.0, 0.95, Color(0.60, 0.60, 0.62))
	var fabric := _pbr("16_fabric", 2.0, 0.9) # PROF16 wsC warm cotton_jersey CC0 (old show_fabric albedo was blue 78,113,142: root of teal awnings/umbrellas)
	var wood := _pbr("wood", 1.5, 0.7)
	var glass := _flat("shopglass18", Color(0.84, 0.82, 0.78, 0.09), 0.06, 0.0) # PROF18 wsC slight reflection layer separates glass from interior depth
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	glass.metallic_specular = 0.45 # PROF18 wsC warm glass sheen (shared both streets)
	var intback := _flat("intback20", Color(1.0, 1.0, 1.0), 0.85, 0.0, Color(0.52, 0.40, 0.26), 0.30) # PHASE8 calmer interior wash
	intback.albedo_texture = _tex("16_intwall", "albedo")
	intback.emission_texture = intback.albedo_texture
	intback.uv1_scale = Vector3(2.0, 1.2, 1.0) # PROF15 wsC: per-shop instance tint (vertex colour)
	intback.vertex_color_use_as_albedo = true
	var intlight := _flat("intlight19", Color(1.0, 0.95, 0.85), 0.4, 0.0, Color(1.0, 0.90, 0.72), 1.35) # PHASE8 wsC no white strip blowout
	var chrome := _flat("chrome", Color(0.83, 0.82, 0.80), 0.14, 1.0)
	var iron := _flat("iron", Color(0.10, 0.11, 0.13), 0.45, 0.7)
	var leaf := _flat("leaf19", Color(0.98, 1.00, 0.90), 0.9) # PROF24 wsC no >1 vivid multiply (R23 still saturated blob)
	if ResourceLoader.exists("res://Assets/CityV2/Textures/city_leaf_cutout_albedo.png"):
		leaf.albedo_texture = load("res://Assets/CityV2/Textures/city_leaf_cutout_albedo.png")
		leaf.uv1_scale = Vector3(3, 3, 3)
	var names_n := ["FRESH MARKET", "BOUTIQUE", "CITY BANK", "COASTAL CAFE", "PHARMACY", "BOOKS & CO", "HOTEL AZURE", "GYM"]
	var names_s := ["BAKERY", "JEWELLERY", "TRAVEL", "BARBER", "FLORIST", "ELECTRONICS", "RESTAURANT", "OPTICS"]
	var pil: Array = []; var mul: Array = []; var shrubs: Array = []
	var intbacks: Array = []; var intback_col: Array = []; var intlights: Array = []; var counters: Array = [] # PROF15 wsC intback colours
	var boll: Array = []; var bands: Array = []; var poles: Array = []
	var arms: Array = []; var heads: Array = []; var slats: Array = []
	var legs: Array = []; var planters: Array = []; var trunks: Array = []
	var canopies: Array = []; var can_col: Array = []; var awn: Array = []; var awn_col: Array = []; var banners: Array = [] # PROF20 wsC canopy instance colours
	var glass_xf: Array = []; var pave_xf: Array = [] # PROF11 merged
	var goods_xf: Array = []; var goods_col: Array = [] # PROF12 E-W shop goods, 1 batch
	var bottle_xf: Array = []; var bottle_col: Array = [] # PROF13 bottles/jars, 1 batch
	for side_i in 2:
		var north := side_i == 0
		var zf := -189.0 if north else -163.0 # facade line
		var dir := 1.0 if north else -1.0 # toward road
		var zc := zf + dir * 2.6 # sidewalk centre
		# photographic pavement slab + marble plinth + stone cornice
		pave_xf.append(_xf(Vector3(562, 0.10, zc), Vector3(118, 0.06, 5.6)))
		planters.append(_xf(Vector3(562, 0.30, zf + dir * 0.18), Vector3(118, 0.55, 0.35)))
		pil.append(_xf(Vector3(562, 4.35, zf + dir * 0.28), Vector3(118, 0.32, 0.55)))
		planters.append(_xf(Vector3(562, 4.02, zf + dir * 0.20), Vector3(118, 0.14, 0.30)))
		var names := names_n if north else names_s
		for i in 16:
			var x := 508.0 + i * 7.2
			pil.append(_xf(Vector3(x, 2.25, zf + dir * 0.30), Vector3(0.55, 4.5, 0.55)))
			# storefront: lit interior + transparent glass between pilasters
			var arch17 := _shop_arch16(names[(i / 2) % names.size()]) # PROF17 wsC
			intbacks.append(_xf(Vector3(x + 3.6, 2.05, zf + dir * 0.05), Vector3(6.4, 3.3, 0.10)))
			intback_col.append(_int17_color(arch17, i + side_i * 3)) # PROF17 wsC tint by trade
			intlights.append(_xf(Vector3(x + 3.6, 3.55, zf + dir * 0.42), Vector3(5.8, 0.07, 0.5)))
			counters.append(_xf(Vector3(x + 3.0, 0.95, zf + dir * 0.42), Vector3(4.2, 0.9, 0.55)))
			# PROF13: readable products on real shelves - varied boxes
			# stacks and bottle rows at product scale, muted palette.
			var arch16 := _shop_arch16(names[(i / 2) % names.size()]) # PROF16 wsC
			var palette13: Array = _shop_palette16(arch16)
			for row in 3:
				var shelf_y := 1.42 + row * 0.72
				counters.append(_xf(Vector3(x + 3.6, shelf_y, zf + dir * 0.34), Vector3(5.6, 0.05, 0.42)))
				var gx := x + 1.05
				var gd := 0
				while gx < x + 6.0:
					var gh := absi(i * 17 + row * 31 + gd * 7 + side_i * 13)
					var kind13 := gh % 4
					if kind13 == 0: # bottle row
						for bt in 3:
							var bh := 0.34 + float((gh + bt) % 3) * 0.05
							bottle_xf.append(_xf(Vector3(gx + bt * 0.17, shelf_y + 0.03 + bh * 0.5, zf + dir * 0.34), Vector3(0.13, bh, 0.13)))
							bottle_col.append(palette13[(gh + bt) % palette13.size()])
							goods_xf.append(_xf(Vector3(gx + bt * 0.17, shelf_y + 0.06 + bh, zf + dir * 0.34), Vector3(0.07, 0.06, 0.07)))
							goods_col.append(Color(0.85, 0.80, 0.68)) # PROF21 cap (box, prims)
						gx += 0.62
					elif kind13 == 1: # stacked boxes / folded goods
						for st in 3:
							goods_xf.append(_xf(Vector3(gx + 0.24, shelf_y + 0.09 + st * 0.13, zf + dir * 0.34), Vector3(0.48 - st * 0.05, 0.12, 0.34)))
							goods_col.append(palette13[(gh + st * 3) % palette13.size()])
						gx += 0.66
					elif kind13 == 2: # tall cartons
						for ct in 2:
							var ch := 0.46 + float((gh + ct) % 2) * 0.10
							goods_xf.append(_xf(Vector3(gx + 0.13 + ct * 0.27, shelf_y + 0.03 + ch * 0.5, zf + dir * 0.34), Vector3(0.23, ch, 0.30)))
							goods_col.append(palette13[(gh + ct * 5) % palette13.size()])
							goods_xf.append(_xf(Vector3(gx + 0.13 + ct * 0.27, shelf_y + 0.03 + ch * 0.55, zf + dir * 0.50), Vector3(0.16, 0.15, 0.02)))
							goods_col.append(Color(0.92, 0.88, 0.78)) # PROF21 carton label (PROF22 wsC duplicate xf without colour removed)
						gx += 0.68
					else: # jars / tins
						for jr in 2:
							bottle_xf.append(_xf(Vector3(gx + 0.12 + jr * 0.25, shelf_y + 0.16, zf + dir * 0.34), Vector3(0.20, 0.26, 0.20)))
							bottle_col.append(palette13[(gh + jr * 2) % palette13.size()])
						gx += 0.62
					gd += 1
			for pd in 3: # pendant lamps read at chase distance
				intlights.append(_xf(Vector3(x + 1.8 + pd * 1.8, 3.05, zf + dir * 0.45), Vector3(0.30, 0.24, 0.30)))
			for sl20 in 3: # PROF20 wsC lit shelf strips (existing batch, 0 draws)
				intlights.append(_xf(Vector3(x + 3.6, 2.02 + sl20 * 0.72, zf + dir * 0.50), Vector3(5.4, 0.05, 0.08)))
			# PROF16 wsC interior depth (existing batches, 0 new draws):
			# back-wall panel strips, side jambs, ceiling soffit, front
			# display plinth with larger goods nearer the glass.
			for bs in 4: # PROF21 wsC segmented panels, not giant slabs
				for seg21 in 3:
					goods_xf.append(_xf(Vector3(x + 1.15 + bs * 1.65, 0.95 + seg21 * 1.10, zf + dir * 0.16), Vector3(0.48, 0.96, 0.06)))
					goods_col.append(palette13[(bs + i + seg21) % palette13.size()].lightened(0.10)) # PROF25 wsC back panels deeper still
			for jb in [0.55, 6.65]:
				counters.append(_xf(Vector3(x + jb, 2.05, zf + dir * 0.44), Vector3(0.22, 3.3, 0.80)))
			counters.append(_xf(Vector3(x + 3.6, 3.74, zf + dir * 0.44), Vector3(6.4, 0.10, 0.80))) # soffit
			counters.append(_xf(Vector3(x + 2.6, 0.62, zf + dir * 0.62), Vector3(3.4, 0.85, 0.30))) # display plinth
			for fg in 5:
				var fh := 0.34 + float((i + fg) % 3) * 0.12
				goods_xf.append(_xf(Vector3(x + 1.25 + fg * 0.68, 1.05 + fh * 0.5, zf + dir * (0.56 + float(fg % 2) * 0.12)), Vector3(0.40, fh, 0.24))) # PROF25 wsC staggered depth
				goods_col.append(palette13[(i * 3 + fg * 2) % palette13.size()])
				goods_xf.append(_xf(Vector3(x + 1.25 + fg * 0.68, 1.05 + fh * 0.55, zf + dir * (0.69 + float(fg % 2) * 0.12)), Vector3(0.24, 0.11, 0.02))) # PROF25 wsC smaller label
				goods_col.append(Color(0.92, 0.88, 0.78)) # PROF21 label band
				goods_xf.append(_xf(Vector3(x + 1.25 + fg * 0.68, 1.13 + fh, zf + dir * 0.62), Vector3(0.24, 0.13, 0.16))) # PROF23 wsC small item on carton
				goods_col.append(palette13[(i * 3 + fg * 3 + 1) % palette13.size()])
			if arch16 == 1: # cafe tables in front layer
				for tb in 2:
					bottle_xf.append(_xf(Vector3(x + 5.3, 1.02, zf + dir * (0.38 + tb * 0.001)), Vector3(0.85, 0.06, 0.85)))
					bottle_col.append(Color(0.88, 0.84, 0.76))
					bottle_xf.append(_xf(Vector3(x + 5.3, 0.55, zf + dir * 0.38), Vector3(0.10, 0.95, 0.10)))
					bottle_col.append(Color(0.25, 0.23, 0.21))
					break
			elif arch16 == 2: # clothing rail + hanging garments
				mul.append(_xf(Vector3(x + 5.45, 2.55, zf + dir * 0.52), Vector3(1.9, 0.05, 0.05)))
				for hg in 5:
					goods_xf.append(_xf(Vector3(x + 4.75 + hg * 0.36, 1.95, zf + dir * 0.52), Vector3(0.30, 1.15, 0.10)))
					goods_col.append(palette13[(i + hg * 3) % palette13.size()])
			elif arch16 == 3: # PROF17 wsC lobby armchairs (E-W parity)
				for ac17 in 2:
					goods_xf.append(_xf(Vector3(x + 4.9 + ac17 * 1.1, 0.78, zf + dir * 0.50), Vector3(0.95, 0.42, 0.62)))
					goods_col.append(palette13[1])
					goods_xf.append(_xf(Vector3(x + 4.9 + ac17 * 1.1, 1.22, zf + dir * 0.30), Vector3(0.95, 0.95, 0.18)))
					goods_col.append(palette13[1])
			elif arch16 == 0: # PROF17 wsC market crate stack (E-W parity)
				for cr17 in 3:
					goods_xf.append(_xf(Vector3(x + 5.6, 0.72 + cr17 * 0.42, zf + dir * 0.58), Vector3(0.78, 0.40, 0.44)))
					goods_col.append(palette13[(i + cr17 * 3) % palette13.size()])
			# PROF17 wsC hanging disc sign near glass: big readable
			# silhouette at street distance, existing bottle batch.
			bottle_xf.append(_xf(Vector3(x + 5.95, 3.02, zf + dir * 0.66), Vector3(0.88, 0.06, 0.88), 0.0, 90.0)) # PROF18 wsC bigger hanging disc
			bottle_col.append(palette13[5].lightened(0.15))
			glass_xf.append(_xf(Vector3(x + 3.6, 2.05, zf + dir * 0.78), Vector3(6.4, 3.3, 0.05)))
			for k in 4:
				mul.append(_xf(Vector3(x + 1.2 + k * 1.6, 2.05, zf + dir * 0.84), Vector3(0.07, 3.3, 0.07)))
			mul.append(_xf(Vector3(x + 3.6, 3.45, zf + dir * 0.84), Vector3(6.4, 0.09, 0.07)))
			# fabric awning: PROF17 wsC colour by shop name (8 warm
			# tones) + cream stripes on every 3rd shop, same batch.
			var shop17: String = names[(i / 2) % names.size()]
			var awn_ang := dir * (19.0 + float((i + side_i) % 3) * 5.0)
			awn.append(_xf(Vector3(x + 3.6, 3.48, zf + dir * 1.05), Vector3(6.2, 0.07, 1.9), 0.0, awn_ang)) # PROF21 wsC lowered
			awn_col.append(_awn17_color(shop17, side_i))
			if _awn17_striped(shop17, side_i):
				var nrm17 := Vector3(0.0, cos(deg_to_rad(awn_ang)), sin(deg_to_rad(awn_ang)))
				for sx17 in [-2.0, 0.0, 2.0]:
					awn.append(_xf(Vector3(x + 3.6 + sx17, 3.48, zf + dir * 1.05) + nrm17 * 0.055, Vector3(0.62, 0.02, 1.86), 0.0, awn_ang))
					awn_col.append(Color(0.92, 0.86, 0.74))
			if i % 2 == 0 and i / 2 < names.size():
				_sign(root, names[i / 2], Vector3(x + 3.6, 6.18, zf + dir * 1.55), north) # PHASE12 above canopy bottom # PHASE12 proud of awning/canopy line, above hedge/tree sightline
		for i in 12:
			var x := 512.0 + i * 9.5
			planters.append(_xf(Vector3(x, 0.32, zf + dir * 4.35), Vector3(2.6, 0.50, 1.0))) # PHASE12 lower hedge box
			shrubs.append(_xf(Vector3(x, 0.66, zf + dir * 4.35), Vector3(2.05, 0.28, 0.68))) # PHASE14 hedge core under ready shrub clumps
			if i % 3 == 1: # street tree in planter
				var tx := x - 2.7 # PHASE12 tree in sign gap (sign centres 511.6+k*14.4), not over lettering
				trunks.append(_xf(Vector3(tx, 2.70, zf + dir * 4.35), Vector3(0.32, 4.8, 0.32))) # PHASE12 trunk to raised canopy
				for cd in 4: # PROF20 wsC per-card tint: sunlit/shaded/warm-cool layers
					canopies.append(_xf(Vector3(tx, 7.35, zf + dir * 4.35), Vector3(3.2, 2.3, 1.0), float(cd) * 45.0 + float(i) * 17.0)) # PROF23 wsC canopy bottom above sign band
					can_col.append([Color(1.06, 1.02, 0.86), Color(0.96, 1.02, 0.90), Color(0.94, 0.94, 0.80), Color(0.88, 0.98, 0.84)][(cd + i) % 4]) # PROF23 wsC desat layers
				canopies.append(_xf(Vector3(tx + 0.9, 6.95, zf + dir * 4.35 + 0.5), Vector3(2.8, 2.0, 1.0), 68.0 + float(i) * 17.0)) # PROF23 wsC
				can_col.append(Color(1.14, 1.08, 0.88)) # PROF23 wsC sunlit crown, less lime
				canopies.append(_xf(Vector3(tx - 0.85, 6.75, zf + dir * 4.35 - 0.6), Vector3(2.4, 1.7, 1.0), 112.0 + float(i) * 17.0)) # PROF23 wsC
				can_col.append(Color(0.90, 0.97, 0.86)) # PROF25 wsC shade underside lift
				canopies.append(_xf(Vector3(tx + 1.45, 6.90, zf + dir * 4.35 - 0.9), Vector3(2.1, 1.6, 1.0), 24.0 + float(i) * 17.0)) # PROF23 wsC
				can_col.append(Color(0.88, 0.90, 0.76)) # PROF23 wsC offset sub-card
				canopies.append(_xf(Vector3(tx - 1.5, 6.72, zf + dir * 4.35 + 0.8), Vector3(1.9, 1.5, 1.0), 140.0 + float(i) * 17.0)) # PROF23 wsC
				can_col.append(Color(0.89, 0.94, 0.83)) # PROF25 wsC underside lift
			if i % 2 == 0: # bench: wood slats + iron legs
				var bz := zf + dir * 3.4
				for s in 4:
					slats.append(_xf(Vector3(x + 4.4, 0.52, bz - 0.24 + s * 0.16), Vector3(2.2, 0.05, 0.13)))
				for s in 3:
					slats.append(_xf(Vector3(x + 4.4, 0.78 + s * 0.17, bz - dir * 0.30), Vector3(2.2, 0.13, 0.05), 0.0, dir * 12.0))
				for lx in [-0.95, 0.95]:
					legs.append(_xf(Vector3(x + 4.4 + lx, 0.26, bz), Vector3(0.08, 0.52, 0.55)))
		for i in 10: # lamps + banners
			var x := 518.2 + i * 11.5 # PHASE12 pole/banner in sign gaps (was 514: poles split COASTAL/SPORTS lettering)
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
	_batch(root, "box", pave, pave_xf)
	_batch(root, "box", glass, glass_xf, false, 140.0) # PHASE12 LOD fund
	_batch(root, "box", intback, intbacks, false, 150.0, intback_col) # PHASE12 LOD fund
	_batch(root, "box", intlight, intlights)
	_batch(root, "box", wood, counters)
	var goods_m := _flat("goods20", Color.WHITE, 0.75, 0.0, Color(0.50, 0.40, 0.26), 0.05) # PROF25 wsC goods emission down (carton wash)
	goods_m.vertex_color_use_as_albedo = true
	_batch(root, "box", goods_m, goods_xf, false, 150.0, goods_col) # PHASE12 LOD fund
	var bottle_m := _flat("bottle20", Color.WHITE, 0.45, 0.05, Color(0.48, 0.38, 0.24), 0.06) # PHASE8 # PROF20 wsC lit bottles/jars
	bottle_m.vertex_color_use_as_albedo = true
	_batch(root, "cyl", bottle_m, bottle_xf, false, 150.0, bottle_col) # PHASE12 LOD fund
	_batch(root, "box", stone, pil, true)
	_batch(root, "box", iron, mul)
	var fabric15 := _pbr("16_fabric", 2.0, 0.9, Color.WHITE) # PROF15 wsC instance-coloured awnings
	fabric15.vertex_color_use_as_albedo = true
	_batch(root, "box", fabric15, awn, false, 220.0, awn_col)
	_batch(root, "box", marble, planters, true)
	_batch(root, "box", _pbr10("leaves", 2.5, 1.2, Color(0.62, 0.72, 0.58)), shrubs, true) # PROF24 wsC hedge desat
	_batch(root, "cyl", _pbr10("bark", 2.0, 3.0, Color(0.66, 0.58, 0.50)), trunks, true)
	_batch(root, "quad", _canopy_mat("canopy21", Color(0.99, 1.03, 0.95)), canopies, true, 170.0, can_col) # PHASE12 LOD fund # PROF24 wsC calmer canopy (was 1.28 vivid)
	_batch(root, "box", wood, slats)
	_batch(root, "box", iron, legs)
	_batch(root, "cyl", iron, poles)
	_batch(root, "box", iron, arms)
	_batch(root, "box", _flat("lamphead", Color(0.9, 0.93, 0.97), 0.3, 0.4, Color(1, 0.97, 0.9), 0.35), heads)
	_batch(root, "cyl", chrome, boll)
	_batch(root, "cyl", _flat("refl18", Color(0.82, 0.72, 0.38), 0.45, 0.1, Color(0.8, 0.68, 0.3), 0.22), bands) # PROF18 wsC
	_batch(root, "box", _pbr("16_fabric", 1.0, 0.9, Color(0.48, 0.30, 0.24)), banners) # PROF15 wsC muted clay, was saturated blue
	# cafe set on north sidewalk + bus shelter south
	var cafe_marble: Array = []; var cafe_iron: Array = []; var cafe_wood_c: Array = []; var cafe_wood_b: Array = []; var cafe_umb: Array = []; var cafe_umb_col: Array = [] # PROF17 wsC
	for i in 3:
		var cx := 548.0 + i * 5.0
		cafe_marble.append(_xf(Vector3(cx, 0.86, -184.6), Vector3(1.1, 0.05, 1.1)))
		cafe_iron.append(_xf(Vector3(cx, 0.45, -184.6), Vector3(0.10, 0.8, 0.10)))
		cafe_wood_c.append(_xf(Vector3(cx, 1.55, -184.6), Vector3(0.08, 2.5, 0.08)))
		cafe_umb.append(_xf(Vector3(cx, 2.75, -184.6), Vector3(3.3, 0.55, 3.3)))
		cafe_umb_col.append([Color(0.62, 0.20, 0.12), Color(0.34, 0.40, 0.22), Color(0.85, 0.72, 0.52)][i % 3]) # PROF17 wsC
		for a in [0.0, 120.0, 240.0]:
			var off := Vector3(cos(deg_to_rad(a)), 0, sin(deg_to_rad(a))) * 0.95
			cafe_wood_b.append(_xf(Vector3(cx, 0.52, -184.6) + off, Vector3(0.45, 0.05, 0.45), -a))
			cafe_wood_b.append(_xf(Vector3(cx, 0.85, -184.6) + off * 1.25, Vector3(0.45, 0.55, 0.05), -a + 90.0))
	_batch(root, "cyl", marble, cafe_marble)
	_batch(root, "cyl", iron, cafe_iron)
	_batch(root, "cyl", wood, cafe_wood_c)
	_batch(root, "box", wood, cafe_wood_b)
	var umb17 := _pbr("16_fabric", 2.0, 0.9, Color.WHITE) # PROF17 wsC
	umb17.vertex_color_use_as_albedo = true
	_batch(root, "cone", umb17, cafe_umb, false, 220.0, cafe_umb_col)
	_box(root, Vector3(4.6, 0.08, 1.5), Vector3(592, 2.62, -165.6), glass) # shelter roof
	_box(root, Vector3(4.6, 2.3, 0.06), Vector3(592, 1.35, -164.95), glass)
	for sx in [-2.2, 2.2]:
		_cyl(root, 0.06, 0.06, 2.6, Vector3(592 + sx, 1.3, -166.2), chrome)
	_box(root, Vector3(4.2, 0.07, 0.45), Vector3(592, 0.62, -165.4), wood)
	_sign(root, "BUS STOP", Vector3(592, 3.05, -166.0), false)
	# road furniture: manholes, drains, fresh paint, asphalt patches
	var holes: Array = []; var drains: Array = []; var paint_w: Array = []
	for i in 8:
		holes.append(_xf(Vector3(515 + i * 14.0, 0.024, -176 + (3.5 if i % 2 else -3.5)), Vector3(0.38, 0.012, 0.38))) # PROF24 wsC smaller still
		drains.append(_xf(Vector3(512 + i * 14.0, 0.035, -182.6), Vector3(1.1, 0.03, 0.4)))
		drains.append(_xf(Vector3(512 + i * 14.0, 0.035, -169.4), Vector3(1.1, 0.03, 0.4)))
	for i in 20:
		paint_w.append(_xf(Vector3(508 + i * 5.8, 0.04, -176.0), Vector3(3.0, 0.02, 0.16)))
	var mh21 := _flat("manhole21", Color(0.258, 0.268, 0.282), 0.98, 0.0) # PROF24 wsC darker cast iron (R23 pale oval vs asphalt)
	mh21.metallic_specular = 0.05 # PROF21 no sky sheen oval
	_batch(root, "cyl", mh21, holes)
	_batch(root, "box", mh21, drains)
	_batch(root, "box", _flat("roadpaint", Color(0.94, 0.95, 0.96), 0.55), paint_w)
	# PROF10: flush tar seams instead of dark patch slabs.
	var tar := _flat("tar10", Color(0.07, 0.07, 0.08), 0.85)
	_batch(root, "box", tar, [_xf(Vector3(545, 0.032, -179), Vector3(6.5, 0.012, 0.09)),
		_xf(Vector3(547, 0.032, -178), Vector3(0.09, 0.012, 3.0)),
		_xf(Vector3(596, 0.032, -173), Vector3(4.5, 0.012, 0.09))])
	var signbg15 := _flat("signbg15", Color.WHITE, 0.42, 0.35) # PROF15 wsC
	signbg15.vertex_color_use_as_albedo = true
	_batch(root, "box", signbg15, _sign_boxes, false, 160.0, _sign_cols)
	_sign_boxes.clear()
	_sign_cols.clear()

func _sign(parent: Node3D, text: String, pos: Vector3, north: bool) -> void:
	# PROF11: backing box into shared batch (was 1 draw per sign)
	_sign_boxes.append(_xf(pos + Vector3(0, 0, -0.10 if north else 0.10), Vector3(6.1, 0.98, 0.14))) # PHASE12 bigger backing
	_sign_cols.append([Color(0.48, 0.16, 0.16), Color(0.14, 0.38, 0.36), Color(0.16, 0.28, 0.48), Color(0.62, 0.40, 0.16), Color(0.36, 0.22, 0.42)][_sign_boxes.size() % 5]) # PHASE8 muted sign palette # PROF16 wsC
	var l := Label3D.new()
	l.text = text
	l.font_size = 128
	l.pixel_size = 0.0042
	l.modulate = Color(0.98, 0.92, 0.78)
	l.outline_size = 12
	l.no_depth_test = false # PHASE14 oblique split fix: letters occlude with backing
	l.render_priority = 0
	l.outline_modulate = Color(0.05, 0.05, 0.08)
	l.position = pos + Vector3(0, 0, 0.02 if north else -0.02)
	if not north: l.rotation.y = PI
	l.visibility_range_end = 170.0 # SLICE D letters readable as far as their bands
	parent.add_child(l)
	stats["signs"] = int(stats.get("signs", 0)) + 1

# ---------------------------------------------------------------- prof9
## PROF9 WS-E: clip avenue (N-S road x=550, hero framing z=-145 looking
## south) street wall + density. Additive podium facades in front of the
## flat cartoon tower bases (Atlanta at cell 16,8 SW quad x~625 untouched),
## licensed Poly Haven CC0 PBR (show_9_*, CREDITS), batched MultiMesh,
## parked fleet cars (resident-set bound in VehicleFleetRegistry).
## --wse9-off disables for before/after capture.
func _pbr9(name: String, u: float, v: float, tint := Color.WHITE) -> StandardMaterial3D:
	var key := "9|%s|%s|%s|%s" % [name, u, v, tint]
	if _mats.has(key): return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = _tex("9_" + name, "albedo")
	m.albedo_color = tint
	m.normal_enabled = true
	m.normal_texture = _tex("9_" + name, "normal")
	m.normal_scale = 0.9
	m.roughness_texture = _tex("9_" + name, "roughness")
	m.roughness = 1.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.uv1_scale = Vector3(u, v, 1.0)
	_mats[key] = m
	return m

func _xfz(pos: Vector3, scale: Vector3, roll_deg: float) -> Transform3D:
	var b := Basis.from_euler(Vector3(0.0, 0.0, deg_to_rad(roll_deg))).scaled_local(scale)
	return Transform3D(b, pos)

func _xfe(pos: Vector3, scale: Vector3, euler_deg: Vector3) -> Transform3D:
	var b := Basis.from_euler(Vector3(deg_to_rad(euler_deg.x), deg_to_rad(euler_deg.y), deg_to_rad(euler_deg.z))).scaled_local(scale)
	return Transform3D(b, pos)

## PROF10 downloaded-texture PBR (show_10_*, CC0, CREDITS.md).
func _pbr10(name: String, u: float, v: float, tint := Color.WHITE, rough_mul := 1.0, metal := 0.0) -> StandardMaterial3D:
	var key := "10|%s|%s|%s|%s|%s|%s" % [name, u, v, tint, rough_mul, metal]
	if _mats.has(key): return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = _tex("10_" + name, "albedo")
	m.albedo_color = tint
	m.normal_enabled = true
	m.normal_texture = _tex("10_" + name, "normal")
	m.normal_scale = 0.9
	m.roughness_texture = _tex("10_" + name, "roughness")
	m.roughness = rough_mul
	m.metallic = metal
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.uv1_scale = Vector3(u, v, 1.0)
	_mats[key] = m
	return m

func _canopy_mat(key: String, tint: Color) -> StandardMaterial3D:
	if _mats.has(key): return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	if ResourceLoader.exists("res://Assets/CityV2/Textures/city_leaf_cutout_albedo.png"):
		m.albedo_texture = load("res://Assets/CityV2/Textures/city_leaf_cutout_albedo.png")
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.42 # PROF23 wsC lacier silhouette vs solid blob (was 0.36)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.92
	m.backlight_enabled = true
	m.backlight = Color(0.17, 0.23, 0.12) # PROF25 wsC underside lift (R24 dark blob)
	m.metallic_specular = 0.08 # PROF20 wsC
	m.vertex_color_use_as_albedo = true # PROF20 wsC per-card instance tint variety (flat-blob fix, same batch)
	m.uv1_scale = Vector3(1.0, 0.76, 1.0) # crop texture trunk spikes
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mats[key] = m
	return m

func _label9(parent: Node3D, text: String, pos: Vector3, rot_y_deg: float, px: float, col := Color(0.98, 0.93, 0.80)) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 128
	l.pixel_size = px * (0.82 if text.length() >= 12 else 1.0) # PHASE8 long names fit band
	l.modulate = col
	l.outline_size = 12 # PHASE8 readable at distance
	l.no_depth_test = false # PHASE14 oblique split fix
	l.render_priority = 0
	l.outline_modulate = Color(0.04, 0.04, 0.06)
	l.position = pos
	l.rotation_degrees.y = rot_y_deg
	l.visibility_range_end = 170.0 # SLICE D letters readable as far as their bands
	parent.add_child(l)
	stats["prof9_signs"] = int(stats.get("prof9_signs", 0)) + 1

## PROF16 wsC shop interior archetypes by trade name: 0 shelves/market,
## 1 food/cafe, 2 fashion/beauty, 3 hotel/bank lobby. Drives goods
## palette + front-layer props so interiors differ by shop type.
func _shop_arch16(n: String) -> int:
	for w in ["CAFE", "COFFEE", "PIZZA", "RESTAURANT", "GRILL", "STEAK", "SUSHI", "ICE CREAM", "DELI", "BAKERY", "SEAFOOD"]:
		if w in n: return 1
	for w in ["FASHION", "BOUTIQUE", "JEWELLERY", "FLORIST", "BARBER", "HAIR"]:
		if w in n: return 2
	for w in ["HOTEL", "BANK"]:
		if w in n: return 3
	return 0

func _shop_palette16(arch: int) -> Array:
	match arch:
		1: return [Color(0.72, 0.50, 0.26), Color(0.86, 0.70, 0.44), Color(0.58, 0.30, 0.16), Color(0.40, 0.48, 0.24), Color(0.92, 0.84, 0.68), Color(0.48, 0.20, 0.16), Color(0.68, 0.44, 0.20), Color(0.34, 0.26, 0.19)] # PROF20 wsC brighter warm goods
		2: return [Color(0.78, 0.69, 0.57), Color(0.52, 0.24, 0.28), Color(0.30, 0.30, 0.34), Color(0.72, 0.54, 0.36), Color(0.90, 0.85, 0.77), Color(0.42, 0.34, 0.28), Color(0.62, 0.44, 0.30), Color(0.28, 0.24, 0.26)] # PROF20 wsC
		3: return [Color(0.66, 0.54, 0.38), Color(0.36, 0.32, 0.28), Color(0.86, 0.80, 0.68), Color(0.48, 0.36, 0.24), Color(0.74, 0.63, 0.47), Color(0.34, 0.36, 0.32), Color(0.60, 0.47, 0.32), Color(0.90, 0.85, 0.73)] # PROF20 wsC
		_: return [Color(0.62, 0.24, 0.17), Color(0.36, 0.40, 0.44), Color(0.76, 0.56, 0.22), Color(0.30, 0.52, 0.30), Color(0.84, 0.76, 0.60), Color(0.44, 0.42, 0.44), Color(0.66, 0.40, 0.24), Color(0.46, 0.56, 0.34)] # PROF21 wsC product accents
	return []

## PROF17 wsC awning colour by shop name: 8 warm natural fabric tones
## (terracotta/wine/mustard/clay/espresso/olive/sand/charcoal-brown),
## deep enough to survive the warm fabric texture multiply + linear
## brightening that washed R16 awnings to uniform beige. No teal/blue.
func _awn17_color(shop: String, seed_v: int) -> Color:
	var h := seed_v * 3
	for ch in shop.to_utf8_buffer():
		h += int(ch)
	return [Color(0.62, 0.20, 0.12), Color(0.40, 0.10, 0.14),
		Color(0.78, 0.48, 0.14), Color(0.66, 0.34, 0.28),
		Color(0.30, 0.20, 0.14), Color(0.34, 0.40, 0.22),
		Color(0.85, 0.72, 0.52), Color(0.22, 0.20, 0.18)][absi(h) % 8]

func _awn17_striped(shop: String, seed_v: int) -> bool:
	var h := seed_v * 5
	for ch in shop.to_utf8_buffer():
		h += int(ch)
	return absi(h) % 3 == 0

## PROF17 wsC interior back-wall tint by archetype: deeper, distinct
## per trade (R16 pale cream + strong emission blew out to white).
func _int17_color(arch: int, seed_v: int) -> Color:
	var sets := [[Color(0.62, 0.60, 0.44), Color(0.55, 0.58, 0.42), Color(0.68, 0.62, 0.46)],
		[Color(0.66, 0.48, 0.30), Color(0.60, 0.42, 0.28), Color(0.72, 0.54, 0.34)],
		[Color(0.64, 0.58, 0.52), Color(0.58, 0.50, 0.46), Color(0.70, 0.62, 0.54)],
		[Color(0.52, 0.44, 0.34), Color(0.46, 0.40, 0.32), Color(0.58, 0.48, 0.36)]]
	return sets[clampi(arch, 0, 3)][absi(seed_v) % 3]

func _parked9(parent: Node3D, cat: String, pos: Vector3, yaw_deg: float, seed_v: int) -> void:
	var fleet = load("res://Scripts/CityV2/VehicleFleetRegistry.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var vis: Node3D = fleet.build_normalized_vehicle(cat, false, rng, true)
	if vis == null: return
	var body := StaticBody3D.new()
	body.name = "Prof9Parked_" + cat
	body.position = pos
	body.rotation_degrees.y = yaw_deg
	body.add_to_group("enterable_static_cars")
	body.set_meta("car_cat", cat)
	body.set_meta("car_name", str(fleet.get_car_spec(cat)["name"]))
	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = fleet.get_car_spec(cat)["col"]
	col.shape = bs
	col.position = Vector3(0.0, bs.size.y * 0.5, 0.0)
	body.add_child(col)
	body.add_child(vis)
	parent.add_child(body)
	_upgrade_parked(body, vis, fleet.get_car_spec(cat)["col"], pos, yaw_deg)
	# PROF14 WS-C: merge re-enabled with the strip-expansion root fix
	# + AABB guard in _merge_parked_visual (PROF13 merge dropped
	# TRIANGLE_STRIP bodies). Verified visually before/after.
	# --wsc14-nomerge = measurement gate (same style as --wse9-off).
	if not OS.get_cmdline_user_args().has("--wsc14-nomerge"):
		_merge_parked_visual(vis)
	stats["prof9_parked"] = int(stats.get("prof9_parked", 0)) + 1

## PROF10 parked-car realism: clearcoat paint stack, mirror glass,
## tyre/chrome/light response, anisotropy, mirrors/handles/plates/
## chrome beltline, contact shadow. Existing fleet models, no download.
func _upgrade_parked(body: Node3D, vis: Node3D, col: Vector3, wpos := Vector3.ZERO, wyaw := 0.0) -> void:
	var n := 0
	# PROF13 WS-G: cache the upgraded duplicate per original material
	# (+ mesh-name keyword flags, the only node-dependent branch input).
	# Was: one duplicate per surface (economy 136 surfaces / 23 original
	# materials), which also blocked merging surfaces by material.
	var upgraded_cache := {}
	for mi in vis.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null: continue
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		for s in m.mesh.get_surface_count():
			var mat := m.get_surface_override_material(s)
			if mat == null: mat = m.mesh.surface_get_material(s)
			if not (mat is StandardMaterial3D): continue
			var mlow := m.name.to_lower()
			var cache_key := "%d|%d%d%d%d" % [mat.get_instance_id(),
				1 if ("tyre" in mlow or "tire" in mlow or "wheel" in mlow) else 0,
				1 if ("glass" in mlow or "window" in mlow or "windshield" in mlow) else 0,
				1 if ("chrome" in mlow or "metal" in mlow) else 0,
				1 if ("light" in mlow or "lamp" in mlow or "headlight" in mlow) else 0]
			if upgraded_cache.has(cache_key):
				m.set_surface_override_material(s, upgraded_cache[cache_key])
				continue
			var sm := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
			sm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			var nm := (m.name + " " + sm.resource_name).to_lower()
			var c := sm.albedo_color
			var lum := (c.r + c.g + c.b) / 3.0
			var sat := maxf(c.r, maxf(c.g, c.b)) - minf(c.r, minf(c.g, c.b))
			if "tyre" in nm or "tire" in nm or "wheel" in nm or (sm.albedo_texture == null and lum < 0.06):
				sm.roughness = 0.92; sm.metallic = 0.0
				if sm.albedo_texture == null: sm.albedo_color = Color(0.035, 0.035, 0.04)
			elif "glass" in nm or "window" in nm or "windshield" in nm or sm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				sm.metallic = 0.10; sm.roughness = 0.30; sm.metallic_specular = 0.30 # PROF20 wsC less sky-blue mirror on parked glass (was 0.18/0.22/0.45)
				if sm.albedo_texture == null: sm.albedo_color = Color(0.30, 0.30, 0.295) # PROF20 wsC iter3 warm grey glass (0.17 read navy-black)
			elif "chrome" in nm or "metal" in nm:
				sm.metallic = 1.0; sm.roughness = 0.16
			elif "light" in nm or "lamp" in nm or "headlight" in nm:
				sm.roughness = 0.18; sm.metallic = 0.3
				sm.emission_enabled = true
				sm.emission = Color(0.9, 0.88, 0.75) if lum > 0.4 else Color(0.55, 0.08, 0.06)
				sm.emission_energy_multiplier = 0.35
			elif sm.albedo_texture != null or sat > 0.08 or (lum > 0.12 and lum < 0.85):
				# body paint / livery: clearcoat over colour
				if sm.albedo_texture == null and sat > 0.25: # PROF12: tame toy saturation
					var g := (c.r + c.g + c.b) / 3.0
					sm.albedo_color = Color(lerpf(c.r, g, 0.58), lerpf(c.g, g, 0.58), lerpf(c.b, g, 0.58)) * 0.96 # PROF19 wsC stronger calm (was 0.40/0.92)
				elif sm.albedo_texture != null and sat > 0.015: # PROF20 wsC: blue-dominant -> warm slate 0.85 lerp + warm lift (0.62 still navy in integration shade)
					var g17 := (c.r + c.g + c.b) / 3.0
					if c.b > c.r * 1.15:
						sm.albedo_color = Color(lerpf(c.r, g17, 0.85) * 1.22, lerpf(c.g, g17, 0.85) * 1.14, lerpf(c.b, g17, 0.85) * 0.96, c.a)
					else:
						sm.albedo_color = Color(lerpf(c.r, g17, 0.50), lerpf(c.g, g17, 0.50), lerpf(c.b, g17, 0.50), c.a) * 1.04
				# PROF20 wsC iter2 dark-paint floor: near-black albedo x dark
				# atlas crushes to navy-black in shade; lift toward warm grey.
				var lum20 := (sm.albedo_color.r + sm.albedo_color.g + sm.albedo_color.b) / 3.0
				if lum20 < 0.44: # PROF21 wsC slate still too dark in R20 integration
					sm.albedo_color = sm.albedo_color.lerp(Color(0.58, 0.56, 0.52, sm.albedo_color.a), clampf((0.44 - lum20) * 1.9, 0.0, 0.80))
				sm.clearcoat_enabled = true
				sm.clearcoat = 0.22 # PROF20 wsC: was 0.35, sky rim still blued shade side
				sm.clearcoat_roughness = 0.34 # PROF20 wsC was 0.26
				sm.roughness = clampf(sm.roughness, 0.44, 0.56) # PROF20 wsC was 0.38-0.50
				sm.metallic = clampf(sm.metallic, 0.0, 0.06) # PROF20 wsC was 0.10
				sm.metallic_specular = 0.25 # PROF20 wsC cut sky specular
				n += 1
			upgraded_cache[cache_key] = sm
			m.set_surface_override_material(s, sm)
	stats["prof10_car_paint"] = int(stats.get("prof10_car_paint", 0)) + n
	# PROF11: detail accumulated in world-space buckets, flushed once
	# for all parked cars (was 4 batches/car = 28 draws; now ~7 total).
	# Stronger contact shadow + bumpers/lights/pillars (skirt/arch
	# panels removed: protruded as black slabs on narrower fleet bodies).
	var hw := col.x * 0.5
	var body_xf := Transform3D(Basis(Vector3.UP, deg_to_rad(wyaw)), wpos)
	var put_c := func(k: String, local: Transform3D, colr := Color.WHITE) -> void:
		if not _car_detail.has(k): _car_detail[k] = []; _car_detail_col[k] = []
		_car_detail[k].append(body_xf * local)
		_car_detail_col[k].append(colr)
	# PROF12: elliptical (cylinder) contact shadow, darker + tighter core
	put_c.call("carshadow", _xf(Vector3(0, 0.016, 0), Vector3(col.x + 0.55, 0.012, col.z + 0.55)))
	put_c.call("carshadow", _xf(Vector3(0, 0.020, 0), Vector3(col.x + 0.05, 0.012, col.z - 0.05)))
	put_c.call("carshadow", _xf(Vector3(0, 0.024, 0), Vector3(col.x - 0.45, 0.012, col.z - 0.75)))
	for side in [-1.0, 1.0]:
		put_c.call("trim", _xf(Vector3(side * (hw + 0.07), col.y * 0.72, -col.z * 0.16), Vector3(0.16, 0.11, 0.24))) # mirror
		for hz in [-0.06, 0.20]:
			put_c.call("trim", _xf(Vector3(side * (hw - 0.01), col.y * 0.58, col.z * hz), Vector3(0.03, 0.03, 0.15))) # handle, dark+inset
		# PROF13: chrome beltline REMOVED - read as floating white stripe
		# across narrower/curved fleet bodies (SUV in prof12 clip).
		for pz in [-0.14, 0.10]: # window pillars
			put_c.call("trim", _xf(Vector3(side * (hw - 0.10), col.y * 0.78, col.z * pz), Vector3(0.05, col.y * 0.34, 0.07)))
	for side in [-1.0, 1.0]: # PROF13 wells/hubs/spokes (discs now vertical)
		for wz in [-0.32, 0.32]:
			put_c.call("wheel", _xfe(Vector3(side * (hw - 0.06), 0.43, col.z * wz), Vector3(0.82, 0.07, 0.82), Vector3(0, 0, 90)), Color(0.03, 0.03, 0.035))
			put_c.call("wheel", _xfe(Vector3(side * (hw + 0.01), 0.43, col.z * wz), Vector3(0.36, 0.05, 0.36), Vector3(0, 0, 90)), Color(0.58, 0.57, 0.54))
			put_c.call("wheel", _xfe(Vector3(side * (hw + 0.045), 0.43, col.z * wz), Vector3(0.13, 0.04, 0.13), Vector3(0, 0, 90)), Color(0.10, 0.10, 0.11))
			for sp in [0.0, 60.0, 120.0]: # alloy spokes over dark well
				put_c.call("chrome", _xfe(Vector3(side * (hw + 0.035), 0.43, col.z * wz), Vector3(0.025, 0.34, 0.055), Vector3(sp, 0, 0)))
		for dz in [-0.17, 0.15]: # door shut lines
			put_c.call("trim", _xf(Vector3(side * (hw + 0.006), col.y * 0.50, col.z * dz), Vector3(0.015, col.y * 0.52, 0.02)))
		if col.y > 1.75: # tall SUV/van roof rails only (side step read as slab)
			put_c.call("trim", _xf(Vector3(side * (hw - 0.34), col.y + 0.02, 0), Vector3(0.05, 0.05, col.z * 0.48))) # dark roof rail
	put_c.call("trim", _xf(Vector3(0, col.y * 0.44, -(col.z * 0.5 + 0.01)), Vector3(col.x * 0.56, 0.30, 0.04))) # grille
	for ez in [-1.0, 1.0]:
		put_c.call("trim", _xf(Vector3(0, 0.26, ez * (col.z * 0.5 - 0.06)), Vector3(col.x * 0.88, 0.22, 0.08))) # valance
		put_c.call("plate", _xf(Vector3(0, 0.48, ez * (col.z * 0.5 + 0.01)), Vector3(0.44, 0.12, 0.03)))
		# PROF13: chrome bumper strip REMOVED (floating white bar).
		for side in [-1.0, 1.0]:
			put_c.call("headlight" if ez < 0.0 else "taillight",
				_xf(Vector3(side * hw * 0.62, col.y * 0.52, ez * (col.z * 0.5 + 0.005)), Vector3(0.42, 0.13, 0.04)))

## PROF13 WS-G: merge a parked car's static surfaces by material into
## one MeshInstance3D per material (Prof9 was 469 surfaces, 403 of them
## parked fleet cars: economy 136, offroad 129, sedan 34x2, suv 26x2,
## taxi 18). Wheel components stay separate nodes (named Wheel_*/Spare
## or geometric thin-X/square-YZ/on-ground) so WheelRig can still find
## and spin them when the player takes the car; steering likewise.
## Merged meshes get a 260 m visibility range (street batches: 220 m).
## PROF13 WS-G: material identity by properties, not instance. Fleet
## GLBs carry one material resource per surface (economy: 124 unique
## resources, ~23 distinct looks); equal-property materials merge into
## one surface with no visual change.
func _mat_key(mat: Material) -> String:
	if not (mat is StandardMaterial3D):
		return "id:%d" % mat.get_instance_id()
	var sm := mat as StandardMaterial3D
	var tex_id := func(t: Texture2D) -> int:
		return t.get_instance_id() if t != null else 0
	return "|".join([
		sm.resource_name, str(sm.albedo_color), str(tex_id.call(sm.albedo_texture)),
		str(sm.roughness), str(tex_id.call(sm.roughness_texture)),
		str(sm.metallic), str(tex_id.call(sm.metallic_texture)), str(sm.metallic_specular),
		str(sm.normal_enabled), str(tex_id.call(sm.normal_texture)), str(sm.normal_scale),
		str(sm.emission_enabled), str(sm.emission), str(sm.emission_energy_multiplier),
		str(tex_id.call(sm.emission_texture)),
		str(sm.transparency), str(sm.alpha_scissor_threshold), str(sm.cull_mode),
		str(sm.shading_mode), str(sm.vertex_color_use_as_albedo),
		str(sm.uv1_scale), str(sm.uv1_offset), str(sm.texture_filter),
		str(sm.clearcoat_enabled), str(sm.clearcoat), str(sm.clearcoat_roughness),
		str(sm.backlight_enabled), str(sm.backlight), str(sm.refraction_enabled)])

func _merge_parked_visual(vis: Node3D) -> void:
	# Manual array append (not SurfaceTool.append_from: that queries the
	# source surface material and engine-ERRORs on null-material
	# surfaces, and ignores surface-override materials).
	# PROF14 WS-C root fix: fleet GLBs are NOT all PRIMITIVE_TRIANGLES.
	# The parked SUV model (both avenue SUVs, seed 9102/9109) carries
	# PRIMITIVE_TRIANGLE_STRIP (4) on every GLB surface; the PROF13,
	# merge skipped non-triangle surfaces but still freed their nodes
	# so the bodies vanished (only named rim wheels + BoxMesh detail
	# remained) and draws fell by the missing geometry. In the full
	# game generic categories can also wear resident strip models, so
	# every parked body could disappear. Fix: expand strips/fans to
	# triangles with alternating winding, and NEVER remove a node
	# unless every one of its surfaces was bucketed. An AABB-union
	# guard aborts the whole merge (originals kept) if the merged
	# bounds do not match the source bounds.
	var buckets := {}
	var remove_nodes: Array = []
	var kept_list: Array = [] # wheel/steering/unsupported: never freed
	var vis_inv := vis.global_transform.affine_inverse()
	var src_surfaces := 0
	var src_verts := 0
	var kept_nodes := 0
	var src_aabb := AABB()
	var have_src_aabb := false
	for mi in vis.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or m.skin != null:
			kept_list.append(m)
			continue
		var lname := m.name.to_lower()
		var rel := vis_inv * m.global_transform
		var ab := rel * m.mesh.get_aabb()
		var is_wheel := "wheel" in lname or "spare" in lname or "steering" in lname \
			or "rim" in lname or "tyre" in lname or "tire" in lname \
			or (ab.size.x < 0.45 and ab.size.y > 0.4 and ab.size.y < 1.0 \
				and absf(ab.size.y - ab.size.z) < 0.2 and ab.position.y < 0.12)
		if is_wheel:
			kept_list.append(m)
			m.visibility_range_end = 260.0
			m.visibility_range_end_margin = 20.0
			continue
		# Pre-scan: unsupported primitive anywhere -> keep node intact.
		var prim_types: Array = []
		var supported := true
		for si in range(m.mesh.get_surface_count()):
			var prim := Mesh.PRIMITIVE_TRIANGLES
			if m.mesh is ArrayMesh:
				prim = (m.mesh as ArrayMesh).surface_get_primitive_type(si)
			prim_types.append(prim)
			if prim != Mesh.PRIMITIVE_TRIANGLES \
					and prim != Mesh.PRIMITIVE_TRIANGLE_STRIP:
				supported = false
		if not supported:
			kept_list.append(m)
			kept_nodes += 1
			m.visibility_range_end = 260.0
			m.visibility_range_end_margin = 20.0
			continue
		for si in range(m.mesh.get_surface_count()):
			# PROF14: material_override wins over surface materials in
			# the renderer (CarDetailKit + showcase detail use it);
			# ignoring it merged detail boxes as plain grey.
			var mat: Material = m.material_override
			if mat == null:
				mat = m.get_surface_override_material(si)
			if mat == null:
				mat = m.mesh.surface_get_material(si)
			if mat == null:
				mat = _flat("merged_default", Color(0.5, 0.5, 0.5), 0.8)
			var key := _mat_key(mat)
			if not buckets.has(key):
				buckets[key] = {"mat": mat, "verts": [], "normals": [], "uvs": [],
					"colors": [], "tangents": [], "indices": [],
					"has_color": false, "has_tangent": true}
			var b: Dictionary = buckets[key]
			var arr := m.mesh.surface_get_arrays(si)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
			var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
			var colors: PackedColorArray = arr[Mesh.ARRAY_COLOR] if arr[Mesh.ARRAY_COLOR] != null else PackedColorArray()
			var tangents: PackedFloat32Array = arr[Mesh.ARRAY_TANGENT] if arr[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			var base: int = (b["verts"] as Array).size()
			var nb := rel.basis.inverse().transposed()
			for v in verts:
				(b["verts"] as Array).append(rel * v)
			if normals.size() == verts.size():
				for nrm in normals:
					(b["normals"] as Array).append((nb * nrm).normalized())
			else:
				for i in verts.size():
					(b["normals"] as Array).append(Vector3.UP)
			# PROF14: UV array always emitted (zeros where a surface has
			# none) so a textured bucket never loses its UV channel.
			if uvs.size() == verts.size():
				(b["uvs"] as Array).append_array(uvs)
			else:
				for i in verts.size():
					(b["uvs"] as Array).append(Vector2.ZERO)
			if colors.size() == verts.size():
				if not b["has_color"]:
					# backfill white for earlier colour-less surfaces
					for i in base:
						(b["colors"] as Array).append(Color.WHITE)
					b["has_color"] = true
				(b["colors"] as Array).append_array(colors)
			elif b["has_color"]:
				for i in verts.size():
					# PROF14: plain Array append (a PackedColorArray cast
					# appends to a converted copy and is lost).
					(b["colors"] as Array).append(Color.WHITE)
			if tangents.size() == verts.size() * 4:
				for i in verts.size():
					var t := (rel.basis * Vector3(tangents[i * 4], tangents[i * 4 + 1], tangents[i * 4 + 2])).normalized()
					(b["tangents"] as Array).append_array([t.x, t.y, t.z, tangents[i * 4 + 3]])
			else:
				b["has_tangent"] = false
				for i in verts.size():
					(b["tangents"] as Array).append_array([1.0, 0.0, 0.0, 1.0])
			# Vertex sequence in primitive order, expanded to triangles.
			var seq: Array = []
			if idx.is_empty():
				seq.resize(verts.size())
				for i in verts.size():
					seq[i] = i
			else:
				seq.append_array(idx)
			var flip := rel.basis.determinant() < 0.0
			var tris: Array = []
			match prim_types[si]:
				Mesh.PRIMITIVE_TRIANGLE_STRIP:
					for k in range(0, seq.size() - 2):
						if k % 2 == 0:
							tris.append_array([seq[k], seq[k + 1], seq[k + 2]])
						else:
							tris.append_array([seq[k + 1], seq[k], seq[k + 2]])
				_:
					tris = seq
			for i in range(0, tris.size() - 2, 3):
				if flip:
					(b["indices"] as Array).append_array([base + tris[i], base + tris[i + 2], base + tris[i + 1]])
				else:
					(b["indices"] as Array).append_array([base + tris[i], base + tris[i + 1], base + tris[i + 2]])
			src_surfaces += 1
			src_verts += verts.size()
		remove_nodes.append(m)
		if have_src_aabb:
			src_aabb = src_aabb.merge(ab)
		else:
			src_aabb = ab
			have_src_aabb = true
	if buckets.is_empty() or remove_nodes.is_empty():
		return
	# Build merged meshes first; swap only after the AABB guard passes.
	var merged_nodes: Array = []
	var merged_verts := 0
	var merged_aabb := AABB()
	var have_merged_aabb := false
	for key in buckets:
		var b: Dictionary = buckets[key]
		if (b["verts"] as Array).is_empty():
			continue
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(b["verts"])
		arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(b["normals"])
		arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array(b["uvs"])
		if b["has_color"]:
			arrays[Mesh.ARRAY_COLOR] = PackedColorArray(b["colors"])
		if b["has_tangent"]:
			arrays[Mesh.ARRAY_TANGENT] = PackedFloat32Array(b["tangents"])
		arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(b["indices"])
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, b["mat"])
		var mi2 := MeshInstance3D.new()
		mi2.name = "MergedParked"
		mi2.mesh = mesh
		mi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mi2.visibility_range_end = 260.0
		mi2.visibility_range_end_margin = 20.0
		merged_nodes.append(mi2)
		merged_verts += (b["verts"] as Array).size()
		if have_merged_aabb:
			merged_aabb = merged_aabb.merge(mesh.get_aabb())
		else:
			merged_aabb = mesh.get_aabb()
			have_merged_aabb = true
	var center_d := merged_aabb.get_center().distance_to(src_aabb.get_center())
	var size_ok := true
	for axis in 3:
		if absf(merged_aabb.size[axis] - src_aabb.size[axis]) > 0.25 + 0.15 * src_aabb.size[axis]:
			size_ok = false
	if merged_verts != src_verts or not size_ok \
			or center_d > maxf(0.5, 0.1 * src_aabb.size.length()):
		# Guard tripped: keep every original node, drop merged meshes.
		stats["prof14_merge_aborted"] = int(stats.get("prof14_merge_aborted", 0)) + 1
		push_warning("[WS-C14] merge aborted vis=%s verts %d/%d center_d=%.3f src_aabb=%s merged_aabb=%s" % [
			vis.name, merged_verts, src_verts, center_d, src_aabb, merged_aabb])
		return
	# PROF14: kept nodes may be CHILDREN of a merged node (vinish
	# offroad wheels/spare hang under Body) — freeing the parent,
	# would take the wheels with it. Reparent them to vis first
	# preserving global transform and names (WheelRig lookup).
	for k in kept_list:
		if not is_instance_valid(k):
			continue
		var anc: Node = k.get_parent()
		while anc != null and anc != vis:
			if anc in remove_nodes:
				k.reparent(vis, true)
				break
			anc = anc.get_parent()
	for m in remove_nodes:
		if is_instance_valid(m):
			m.visible = false
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			# Deferred free: immediate free() of these nodes ERRORs in
			# GLES3 (null mesh-surface materials on detail-kit nodes).
			m.queue_free()
	for mi2 in merged_nodes:
		vis.add_child(mi2)
	stats["prof9_merged_src"] = int(stats.get("prof9_merged_src", 0)) + src_surfaces
	stats["prof9_merged_meshes"] = int(stats.get("prof9_merged_meshes", 0)) + merged_nodes.size()
	stats["prof14_merge_kept_nodes"] = int(stats.get("prof14_merge_kept_nodes", 0)) + kept_nodes
func _flush_car_detail(parent: Node3D) -> void:
	if _car_detail.is_empty(): return
	var shadow_m := _flat("carshadow11", Color(0.02, 0.02, 0.03, 0.52), 1.0)
	shadow_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var mats := {"carshadow": shadow_m,
		"trim": _flat("trim", Color(0.04, 0.04, 0.05), 0.5, 0.25),
		"chrome": _flat("chrome", Color(0.83, 0.82, 0.80), 0.14, 1.0),
		"plate": _flat("plate10", Color(0.92, 0.93, 0.95), 0.4, 0.1),
		"headlight": _flat("head11", Color(0.92, 0.94, 0.88), 0.15, 0.3, Color(0.9, 0.88, 0.72), 0.5),
		"taillight": _flat("tail11", Color(0.55, 0.07, 0.06), 0.2, 0.3, Color(0.7, 0.08, 0.06), 0.6),
		"wheel": _flat("wheel13", Color.WHITE, 0.42, 0.15)} # PROF13 low metal: hubs no longer sky-blue
	mats["wheel"].vertex_color_use_as_albedo = true
	for k in _car_detail.keys():
		_batch(parent, "cyl" if k in ["carshadow", "wheel"] else "box", mats[k], _car_detail[k], false, 170.0, _car_detail_col.get(k, []) if k == "wheel" else [])
		stats["prof11_car_detail"] = int(stats.get("prof11_car_detail", 0)) + _car_detail[k].size()
	_car_detail.clear()
	_car_detail_col.clear()

func _build_prof9() -> void:
	var root := Node3D.new(); root.name = "Prof9ClipStreet"; add_child(root)
	var stone := _pbr("stone", 3.0, 0.9, Color(1.24, 1.05, 0.80)) # PROF16 wsC warm stone (pilasters read green-grey)
	var marble := _pbr("marble", 2.0, 0.55, Color(0.72, 0.72, 0.74))
	var wood := _pbr("wood", 1.5, 0.7)
	var iron := _flat("iron", Color(0.10, 0.11, 0.13), 0.45, 0.7)
	var chrome := _flat("chrome", Color(0.83, 0.82, 0.80), 0.14, 1.0)
	var ac_mat := _flat("ac9", Color(0.62, 0.64, 0.66), 0.6, 0.35)
	var dark := _flat("dark9", Color(0.07, 0.08, 0.10), 0.7, 0.2)
	var signbg := _flat("signbg15", Color.WHITE, 0.42, 0.35) # PROF15 wsC per-shop instance colour
	signbg.vertex_color_use_as_albedo = true
	var leaf := _flat("leaf19b", Color(0.90, 0.94, 0.84), 0.9) # PROF24 wsC desat lift
	if ResourceLoader.exists("res://Assets/CityV2/Textures/city_leaf_cutout_albedo.png"):
		leaf.albedo_texture = load("res://Assets/CityV2/Textures/city_leaf_cutout_albedo.png")
		leaf.uv1_scale = Vector3(3, 3, 3)
	# PROF18 wsC: 4 facade textures instance-tinted (was 8 tinted
	# materials = 8 batches); per-segment + per-half tints below give
	# MORE variety at -4 draws. Warm tints only, no blue-grey.
	var facades: Array = [
		_pbr9("cladding", 9.0, 5.0), _pbr9("tiles", 9.0, 5.0),
		_pbr9("beige", 6.0, 3.5), _pbr9("darkbrick", 11.0, 6.0)]
	for fm18 in facades:
		(fm18 as StandardMaterial3D).vertex_color_use_as_albedo = true
		(fm18 as StandardMaterial3D).metallic_specular = 0.18
	var glass_tints: Array = [
		_flat("g15a", Color(0.15, 0.16, 0.17), 0.18, 0.35),
		_flat("g15b", Color(0.33, 0.34, 0.33), 0.18, 0.30), # PROF15 wsC neutral charcoal glass
		_flat("g9c", Color(0.40, 0.34, 0.26), 0.30, 0.10, Color(0.30, 0.20, 0.10), 0.22),
		_flat("g9d", Color(0.55, 0.54, 0.50), 0.60, 0.05)]
	# PROF10: real transparent shop glass + lit interior behind it
	# (was opaque dark slab). Interior sits in the 0.7m vitrine depth
	# between podium face and glass plane.
	var shop_glass := _flat("shopglass18", Color(0.84, 0.82, 0.78, 0.09), 0.06, 0.0) # PROF18 wsC shared with E-W street
	shop_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shop_glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	var shop_warm := shop_glass
	# PROF17 wsC: awnings are ONE instance-coloured batch (awn17,
	# colour by shop name) instead of 4 material batches: -3 draws.
	var poster_mats: Array = [
		_flat("post9a", Color(0.45, 0.24, 0.20), 0.65), _flat("post9b", Color(0.40, 0.30, 0.22), 0.65),
		_flat("post9c", Color(0.52, 0.44, 0.28), 0.65), _flat("post9d", Color(0.34, 0.28, 0.20), 0.65)]
	var names_w := ["COASTAL CAFE", "FRESH MARKET", "CITY BANK", "BOOKS & CO", "PHARMACY", "BAKERY", "HOTEL AZURE", "BARBER", "FLORIST", "GYM CLUB", "OPTICS", "TRAVEL CO", "BOUTIQUE", "DELI HOUSE", "JEWELLERY", "NEWS STAND"]
	var names_e := ["SEAFOOD GRILL", "ELECTRONICS", "RESTAURANT", "COFFEE BAR", "SPORTS SHOP", "PIZZA HOUSE", "HAIR STUDIO", "MOBILE STORE", "STEAK HOUSE", "ICE CREAM", "FASHION CO", "PET SHOP", "SUSHI BAR", "HARDWARE", "GIFT SHOP", "LAUNDRY"]
	var blade := ["CAFE", "MARKET", "BANK", "BOOKS", "GRILL", "SHOP", "PIZZA", "GYM"]
	# batch buckets
	var B := {}
	var BC := {} # PROF13 instance colours: goods/post/glass/bottle merged
	var put := func(k: String, xf: Transform3D) -> void:
		if not B.has(k): B[k] = []
		B[k].append(xf)
	var putc := func(k: String, xf: Transform3D, colr: Color) -> void:
		if not B.has(k): B[k] = []; BC[k] = []
		B[k].append(xf); BC[k].append(colr)
	var seg_z := [-192.0, -134.0, -92.0, -34.0]
	var fac_buckets := {} # PROF11: podium facade boxes merged per material
	var fac_tints := {} # PROF18 wsC per-instance facade tints
	for side_i in 2:
		var sgn := -1.0 if side_i == 0 else 1.0 # west, east
		var dir := -sgn # toward road centre x=550
		var fx := 550.0 + sgn * 15.0
		var front := fx + dir * 0.20
		var names := names_w if side_i == 0 else names_e
		for seg_i in seg_z.size():
			var z0: float = seg_z[seg_i]
			var zc := z0 + 13.0
			var fi := (seg_i * 2 + side_i) % facades.size()
			if not fac_buckets.has(fi): fac_buckets[fi] = []; fac_tints[fi] = []
			# PROF18 wsC split slab into two 13m halves, alternate half
			# recessed 0.22m + own tint: breaks flat repeated facade
			# read with real depth/shadow, same batch.
			var ft18: Color = [Color(1.0, 0.97, 0.92), Color(0.88, 0.84, 0.80), Color(0.94, 0.90, 0.84), Color(1.06, 0.97, 0.89), Color(0.84, 0.80, 0.76), Color(0.92, 0.88, 0.82), Color(0.87, 0.84, 0.80), Color(1.02, 0.94, 0.87)][(seg_i * 2 + side_i) % 8]
			for half18 in 2:
				var rec18 := 0.22 if (half18 + seg_i + side_i) % 2 == 0 else 0.0
				fac_buckets[fi].append(_xf(Vector3(fx + sgn * rec18, 7.3, z0 + 6.5 + half18 * 13.0), Vector3(0.4, 14.6, 13.0)))
				fac_tints[fi].append(ft18 * (1.0 if half18 == 0 else 0.93))
			put.call("dark", _xf(Vector3(fx + sgn * 1.8, 14.7, zc), Vector3(3.6, 0.3, 26.0)))
			for ez in [z0 + 0.2, z0 + 25.8]: # return walls: no thin-slab read at gaps
				fac_buckets[fi].append(_xf(Vector3(fx + sgn * 1.8, 7.3, ez), Vector3(3.6, 14.6, 0.4)))
				fac_tints[fi].append(ft18 * 0.90) # PROF18 wsC
			put.call("stone", _xf(Vector3(front + dir * 0.10, 14.85, zc), Vector3(0.75, 0.5, 26.4)))
			put.call("marble", _xf(Vector3(front + dir * 0.08, 0.35, zc), Vector3(0.55, 0.7, 26.2)))
			for by in [4.95, 8.15, 11.35]:
				put.call("marble", _xf(Vector3(front + dir * 0.08, by, zc), Vector3(0.55, 0.28, 26.2)))
			for i in 5: # pilasters + roof plant
				put.call("stone", _xf(Vector3(front + dir * 0.12, 7.3, z0 + i * 6.5), Vector3(0.38, 14.6, 0.6)))
			for i in 3:
				put.call("ac", _xf(Vector3(fx + sgn * (1.2 + i * 0.9), 15.35, z0 + 5.0 + i * 8.0), Vector3(1.4, 1.0, 2.2)))
			# upper windows: 3 floors x 8 cols, recessed frame/glass/sill/AC/balcony
			for fl in 3:
				var wy := 6.55 + fl * 3.2
				for c in 8:
					var wz := z0 + 1.7 + c * 3.25
					var h := absi(int(z0) * 7 + c * 13 + fl * 29 + side_i * 41)
					put.call("iron", _xf(Vector3(front + dir * 0.06, wy, wz), Vector3(0.20, 2.35, 1.75)))
					putc.call("glass", _xf(Vector3(front + dir * 0.17, wy, wz), Vector3(0.10, 2.10, 1.50)), [Color(0.13, 0.12, 0.11), Color(0.30, 0.28, 0.24), Color(0.40, 0.34, 0.27), Color(0.48, 0.44, 0.38)][h % 4]) # PROF17 wsC warm glass (blue-grey bands removed)
					if h % 3 == 1: # PROF15 wsC half-blind: lived-in window variety
						putc.call("post", _xf(Vector3(front + dir * 0.24, wy + 0.52, wz), Vector3(0.04, 1.0, 1.42)), Color(0.82, 0.79, 0.72))
					put.call("iron", _xf(Vector3(front + dir * 0.23, wy, wz), Vector3(0.06, 2.10, 0.08)))
					put.call("iron", _xf(Vector3(front + dir * 0.23, wy + 0.35, wz), Vector3(0.06, 0.08, 1.50)))
					put.call("marble", _xf(Vector3(front + dir * 0.18, wy - 1.24, wz), Vector3(0.42, 0.13, 1.95)))
					if h % 3 == 0 and fl > 0:
						put.call("ac", _xf(Vector3(front + dir * 0.42, wy - 1.72, wz + 0.35), Vector3(0.55, 0.55, 0.95)))
						put.call("dark", _xf(Vector3(front + dir * 0.72, wy - 1.72, wz + 0.35), Vector3(0.06, 0.42, 0.70)))
					if fl == 1 and c % 2 == 0: # balcony
						put.call("stone", _xf(Vector3(front + dir * 0.70, wy - 1.28, wz), Vector3(1.25, 0.15, 2.3)))
						put.call("balc", _xf(Vector3(front + dir * 1.28, wy - 0.72, wz), Vector3(0.06, 0.95, 2.3)))
						put.call("iron", _xf(Vector3(front + dir * 1.28, wy - 0.22, wz), Vector3(0.08, 0.08, 2.3)))
						put.call("hedge", _xf(Vector3(front + dir * 1.05, wy - 1.05, wz - 0.7), Vector3(0.45, 0.4, 0.6)))
			# ground storefront bays: lit interior + transparent glass
			for i in 4:
				var bz := z0 + 3.25 + i * 6.5
				var h2 := absi(int(z0) + i * 17 + side_i * 7)
				if side_i == 0 and seg_i == 1 and i == 2:
					# SLICE D: HOTEL AZURE bay is the enterable hotel
					# door (InteriorManager "azure"); its shell owns
					# the frontage, so no vitrine glass/awning across
					# the doorway. Saturated sign band + letters stay.
					putc.call("signbg", _xf(Vector3(front + dir * 0.96, 5.44, bz), Vector3(0.28, 0.72, 6.3)), Color(0.05, 0.30, 0.55))
					putc.call("post", _xf(Vector3(front + dir * 0.98, 5.02, bz), Vector3(0.30, 0.09, 6.3)), Color(0.95, 0.78, 0.35))
					_label9(root, "HOTEL AZURE", Vector3(front + dir * 1.14, 5.44, bz), 90.0, 0.0041)
					continue
				# PROF15 wsC per-shop identity: sign band, interior tint
				# door and accent colours vary bay to bay (instance colour,
				# same batches/draws). No Arabic text, names unchanged.
				var sign_c: Color = [Color(0.48, 0.16, 0.16), Color(0.14, 0.38, 0.36), Color(0.16, 0.28, 0.48), Color(0.62, 0.40, 0.16), Color(0.36, 0.22, 0.42), Color(0.20, 0.40, 0.24)][h2 % 6] # PHASE8 muted # SLICE D saturated sign bands (was charcoal = blank black sign from down the avenue)
				var int_c: Color = _int17_color(_shop_arch16(names[(seg_i * 4 + i) % names.size()]), h2 / 3) # PROF17 wsC tint by trade
				putc.call("intback", _xf(Vector3(front + dir * 0.10, 2.15, bz), Vector3(0.10, 3.3, 5.5)), int_c)
				putc.call("post", _xf(Vector3(front + dir * 0.17, 2.15, bz + 2.05), Vector3(0.05, 3.3, 1.15)), sign_c.lightened(0.05)) # PROF23 wsC feature panel darker (was blank grey slab)
				put.call("intfloor", _xf(Vector3(front + dir * 0.42, 0.55, bz), Vector3(0.75, 0.10, 5.5)))
				put.call("intlight", _xf(Vector3(front + dir * 0.42, 3.62, bz), Vector3(0.55, 0.07, 5.2)))
				# PROF13 readable products: bottles/jars/stacks/cartons at
				# product scale on shelved bays with uprights + shelf edge.
				var arch16 := _shop_arch16(names[(seg_i * 4 + i) % names.size()]) # PROF16 wsC
				var pal9: Array = _shop_palette16(arch16)
				for sh in 3:
					var sy := 1.08 + sh * 0.84
					put.call("intshelf", _xf(Vector3(front + dir * 0.34, sy, bz - 0.55), Vector3(0.42, 0.07, 3.9)))
					putc.call("post", _xf(Vector3(front + dir * 0.57, sy + 0.02, bz - 0.55), Vector3(0.03, 0.09, 3.9)), Color(0.78, 0.74, 0.66)) # shelf edge strip
					if sh == 0:
						for up in 4:
							put.call("intshelf", _xf(Vector3(front + dir * 0.34, 1.95, bz - 2.45 + up * 1.28), Vector3(0.40, 2.55, 0.06))) # uprights
					var gz := bz - 2.38
					var gd := 0
					while gz < bz + 1.15:
						var gh := absi(h2 + sh * 31 + gd * 7)
						match gh % 4:
							0: # bottle row
								for bt in 3:
									var bh := 0.34 + float((gh + bt) % 3) * 0.05
									putc.call("bottle", _xf(Vector3(front + dir * 0.34, sy + 0.04 + bh * 0.5, gz + 0.10 + bt * 0.17), Vector3(0.13, bh, 0.13)), pal9[(gh + bt) % 8])
									putc.call("goods", _xf(Vector3(front + dir * 0.34, sy + 0.07 + bh, gz + 0.10 + bt * 0.17), Vector3(0.07, 0.06, 0.07)), Color(0.85, 0.80, 0.68)) # PROF21 cap
									putc.call("goods", _xf(Vector3(front + dir * 0.42, sy + 0.04 + bh * 0.45, gz + 0.10 + bt * 0.17), Vector3(0.02, 0.13, 0.10)), Color(0.92, 0.88, 0.78)) # PROF21 bottle label
								gz += 0.62
							1: # stacked boxes / folded goods
								for st in 3:
									putc.call("goods", _xf(Vector3(front + dir * 0.34, sy + 0.10 + st * 0.13, gz + 0.24), Vector3(0.34, 0.12, 0.48 - st * 0.05)), pal9[(gh + st * 3) % 8])
								gz += 0.66
							2: # tall cartons
								for ct in 2:
									var ch := 0.46 + float((gh + ct) % 2) * 0.10
									putc.call("goods", _xf(Vector3(front + dir * 0.34, sy + 0.04 + ch * 0.5, gz + 0.13 + ct * 0.27), Vector3(0.30, ch, 0.23)), pal9[(gh + ct * 5) % 8])
									putc.call("post", _xf(Vector3(front + dir * 0.50, sy + 0.04 + ch * 0.55, gz + 0.13 + ct * 0.27), Vector3(0.02, 0.15, 0.16)), Color(0.92, 0.88, 0.78)) # PROF21 carton label
								gz += 0.68
							_: # jars / tins
								for jr in 2:
									putc.call("bottle", _xf(Vector3(front + dir * 0.34, sy + 0.17, gz + 0.12 + jr * 0.25), Vector3(0.20, 0.26, 0.20)), pal9[(gh + jr * 2) % 8])
									putc.call("goods", _xf(Vector3(front + dir * 0.34, sy + 0.32, gz + 0.12 + jr * 0.25), Vector3(0.21, 0.04, 0.21)), Color(0.72, 0.66, 0.54)) # PROF21 jar lid
								gz += 0.62
						gd += 1
				for pd in 3: # pendant lamps
					put.call("intlight", _xf(Vector3(front + dir * 0.46, 3.18, bz - 1.7 + pd * 1.7), Vector3(0.32, 0.26, 0.32)))
					put.call("iron", _xf(Vector3(front + dir * 0.46, 3.48, bz - 1.7 + pd * 1.7), Vector3(0.04, 0.34, 0.04)))
				for sl20 in 3: # PROF20 wsC lit shelf strips (existing batch, 0 draws)
					put.call("intlight", _xf(Vector3(front + dir * 0.52, 1.80 + sl20 * 0.84, bz - 0.55), Vector3(0.06, 0.05, 3.8)))
				put.call("intshelf", _xf(Vector3(front + dir * 0.48, 0.95, bz + 1.55), Vector3(0.55, 0.85, 1.5))) # counter
				# PROF16 wsC interior depth + trade props (existing
				# batches only, 0 new draws): back panel strips, jambs,
				# soffit, front display plinth with larger goods, then
				# cafe tables / clothing rail / lobby chairs / crates.
				for bs in 3: # PROF21 wsC segmented wall panels (full-height slabs read as giant boxes)
					for seg21 in 3:
						putc.call("post", _xf(Vector3(front + dir * 0.17, 1.02 + seg21 * 1.10, bz - 1.85 + bs * 1.85), Vector3(0.05, 0.96, 0.78)), pal9[(bs + h2 + seg21) % pal9.size()].lightened(0.10)) # PROF25 wsC back panels deeper still
				for jb in [-2.68, 2.68]:
					putc.call("post", _xf(Vector3(front + dir * 0.42, 2.15, bz + jb), Vector3(0.72, 3.3, 0.14)), sign_c.darkened(0.10))
				putc.call("post", _xf(Vector3(front + dir * 0.42, 3.78, bz), Vector3(0.72, 0.10, 5.5)), Color(0.86, 0.80, 0.70)) # soffit
				put.call("intshelf", _xf(Vector3(front + dir * 0.60, 0.62, bz - 0.85), Vector3(0.34, 0.85, 3.1))) # display plinth
				for fg in 4:
					var fh2 := 0.48 + float((h2 + fg) % 3) * 0.16 # PROF21 wsC product scale, varied
					putc.call("goods", _xf(Vector3(front + dir * (0.54 + float(fg % 2) * 0.12), 1.05 + fh2 * 0.5, bz - 2.05 + fg * 0.80), Vector3(0.34, fh2, 0.50)), pal9[(h2 + fg * 2) % pal9.size()]) # PROF25 wsC staggered depth
					putc.call("post", _xf(Vector3(front + dir * (0.72 + float(fg % 2) * 0.12), 1.05 + fh2 * 0.55, bz - 2.05 + fg * 0.80), Vector3(0.02, 0.13, 0.30)), Color(0.88, 0.84, 0.74)) # PROF25 wsC smaller calmer label
					putc.call("post", _xf(Vector3(front + dir * 0.78, 1.05 + fh2 * 0.82, bz - 2.05 + fg * 0.80), Vector3(0.02, 0.07, 0.30)), pal9[(h2 + fg * 2 + 3) % pal9.size()].lightened(0.25)) # PROF21 brand stripe
					putc.call("post", _xf(Vector3(front + dir * 0.60, 1.07 + fh2, bz - 2.05 + fg * 0.80), Vector3(0.36, 0.03, 0.54)), pal9[(h2 + fg * 2) % pal9.size()].lightened(0.35)) # PROF22 wsC carton top flap (existing batch)
					putc.call("goods", _xf(Vector3(front + dir * 0.60, 1.16 + fh2, bz - 2.05 + fg * 0.80), Vector3(0.20, 0.15, 0.30)), pal9[(h2 + fg * 3 + 1) % pal9.size()]) # PROF23 wsC small item on carton (boxy-goods fix)
					putc.call("post", _xf(Vector3(front + dir * 0.79, 0.98, bz - 2.05 + fg * 0.80), Vector3(0.02, 0.10, 0.22)), Color(0.94, 0.90, 0.80)) # PROF23 wsC price tag on plinth edge
				putc.call("post", _xf(Vector3(front + dir * 0.30, 0.92, bz), Vector3(0.06, 0.55, 5.3)), sign_c.darkened(0.35)) # PROF19 wsC dark counter silhouette band, existing batch
				match arch16:
					1: # cafe: round tables + chairs + menu board with lit lines
						for tb in 2:
							var tz2 := bz + 0.55 + tb * 1.55
							putc.call("bottle", _xf(Vector3(front + dir * 0.52, 1.04, tz2), Vector3(0.88, 0.06, 0.88)), Color(0.88, 0.84, 0.76))
							putc.call("bottle", _xf(Vector3(front + dir * 0.52, 0.55, tz2), Vector3(0.10, 0.95, 0.10)), Color(0.25, 0.23, 0.21))
							putc.call("goods", _xf(Vector3(front + dir * 0.52, 0.72, tz2 - 0.62), Vector3(0.42, 0.06, 0.42)), pal9[5])
							putc.call("goods", _xf(Vector3(front + dir * 0.52, 1.05, tz2 - 0.82), Vector3(0.42, 0.62, 0.07)), pal9[5])
						putc.call("post", _xf(Vector3(front + dir * 0.18, 2.85, bz + 1.55), Vector3(0.05, 1.05, 1.70)), Color(0.16, 0.15, 0.14))
						for ml in 3:
							put.call("intlight", _xf(Vector3(front + dir * 0.22, 3.12 - ml * 0.28, bz + 1.55), Vector3(0.03, 0.07, 1.35)))
					2: # fashion: rail of garments + mannequin stand
						put.call("chrome", _xf(Vector3(front + dir * 0.56, 2.62, bz + 1.35), Vector3(0.05, 0.05, 2.1)))
						for hg in 6:
							putc.call("goods", _xf(Vector3(front + dir * 0.56, 1.98, bz + 0.48 + hg * 0.35), Vector3(0.10, 1.22, 0.30)), pal9[(h2 + hg * 3) % pal9.size()])
						putc.call("bottle", _xf(Vector3(front + dir * 0.56, 0.85, bz - 2.25), Vector3(0.09, 1.15, 0.09)), Color(0.30, 0.28, 0.26))
						putc.call("goods", _xf(Vector3(front + dir * 0.56, 1.78, bz - 2.25), Vector3(0.34, 0.78, 0.46)), pal9[(h2 + 1) % pal9.size()])
					3: # lobby: armchairs + plant + wall panel
						for ac2 in 2:
							var az := bz + 0.75 + ac2 * 1.35
							putc.call("goods", _xf(Vector3(front + dir * 0.50, 0.78, az), Vector3(0.62, 0.42, 0.95)), pal9[1])
							putc.call("goods", _xf(Vector3(front + dir * 0.30, 1.22, az), Vector3(0.18, 0.95, 0.95)), pal9[1])
						put.call("hedge", _xf(Vector3(front + dir * 0.50, 1.15, bz - 2.30), Vector3(0.55, 1.15, 0.55)))
						putc.call("post", _xf(Vector3(front + dir * 0.17, 2.45, bz + 1.55), Vector3(0.05, 1.55, 2.30)), pal9[6].lightened(0.15))
					_: # market/shelves: crate stack in front layer
						for cr in 3:
							putc.call("goods", _xf(Vector3(front + dir * 0.58, 0.72 + cr * 0.42, bz + 1.95), Vector3(0.44, 0.40, 0.78)), pal9[(h2 + cr * 3) % pal9.size()])
						putc.call("bottle", _xf(Vector3(front + dir * 0.58, 1.42, bz + 1.95), Vector3(0.62, 0.34, 0.62)), pal9[(h2 + 4) % pal9.size()])
				put.call("shop", _xf(Vector3(front + dir * 0.74, 2.15, bz), Vector3(0.05, 3.3, 5.5)))
				var mull_n: int = [2, 3, 4, 3][h2 % 4] # PROF15 wsC pane rhythm varies
				for k in mull_n:
					put.call("iron", _xf(Vector3(front + dir * 0.80, 2.15, bz - 2.2 + k * (4.4 / maxf(1.0, float(mull_n - 1)))), Vector3(0.08, 3.3, 0.09)))
				put.call("iron", _xf(Vector3(front + dir * 0.80, 3.55, bz), Vector3(0.08, 0.10, 5.5)))
				if h2 % 2 == 0: # transom bar on half the shops
					put.call("iron", _xf(Vector3(front + dir * 0.80, 2.95, bz), Vector3(0.08, 0.08, 5.5)))
				putc.call("post", _xf(Vector3(front + dir * 0.80, 0.62, bz), Vector3(0.08, 0.24, 5.5)), sign_c) # kick plate in shop colour
				putc.call("post", _xf(Vector3(front + dir * 0.72, 1.55, bz + 2.25), Vector3(0.12, 2.7, 1.05)), sign_c.darkened(0.15)) # door in shop colour
				put.call("chrome", _xf(Vector3(front + dir * 0.84, 1.45, bz + 1.85), Vector3(0.06, 0.5, 0.06)))
				for k in 2: # window posters inside glass
					putc.call("post", _xf(Vector3(front + dir * 0.68, 2.35 + k * 0.55, bz - 2.35 + k * 0.75), Vector3(0.04, 0.90, 0.64)), [Color(0.45, 0.24, 0.20), Color(0.52, 0.40, 0.26), Color(0.52, 0.44, 0.28), Color(0.38, 0.30, 0.22)][(h2 + k) % 4]) # PROF16 wsC warm posters
					putc.call("post", _xf(Vector3(front + dir * 0.71, 2.62 + k * 0.55, bz - 2.35 + k * 0.75), Vector3(0.02, 0.16, 0.50)), Color(0.92, 0.88, 0.78)) # PROF23 wsC poster headline strip
				# awning + valance: PROF17 wsC colour by shop name,
				# cream stripes/valance on striped shops, same batch;
				# every 5th shop gets a flat canopy slab instead.
				var shop17n: String = names[(seg_i * 4 + i) % names.size()]
				var awn_c17 := _awn17_color(shop17n, seg_i + side_i)
				var striped17 := _awn17_striped(shop17n, seg_i + side_i)
				var val_c17 := Color(0.92, 0.86, 0.74) if striped17 else awn_c17.darkened(0.18)
				if h2 % 5 == 4:
					putc.call("awn17", _xf(Vector3(front + dir * 0.85, 3.90, bz), Vector3(1.7, 0.10, 5.9)), awn_c17) # PROF21 wsC below sign
					putc.call("awn17", _xf(Vector3(front + dir * 1.68, 3.78, bz), Vector3(0.06, 0.30, 5.9)), val_c17)
				else:
					var awn_d := 1.65 + float(h2 % 3) * 0.30
					var roll17 := -dir * (17.0 + float(h2 % 3) * 5.0)
					var slope_c := Vector3(front + dir * (awn_d * 0.52), 3.86, bz) # PROF21 wsC
					putc.call("awn17", _xfz(slope_c, Vector3(awn_d, 0.08, 5.9), roll17), awn_c17)
					if striped17:
						var nrm17n := Vector3(-sin(deg_to_rad(roll17)), cos(deg_to_rad(roll17)), 0.0)
						for sz17 in [-1.9, 0.0, 1.9]:
							putc.call("awn17", _xfz(slope_c + nrm17n * 0.06 + Vector3(0, 0, sz17), Vector3(awn_d * 0.98, 0.02, 0.60), roll17), Color(0.92, 0.86, 0.74))
					putc.call("awn17", _xf(Vector3(front + dir * (awn_d * 0.97), 3.48 - float(h2 % 3) * 0.10, bz), Vector3(0.06, 0.38, 5.9)), val_c17)
				# PROF17 wsC hanging disc sign near glass (bottle batch)
				putc.call("bottle", _xfz(Vector3(front + dir * 0.66, 3.02, bz + 2.35), Vector3(0.88, 0.06, 0.88), 90.0), sign_c.lightened(0.25)) # PROF18 wsC bigger hanging disc
				# sign band + lettering (per-shop colour)
				putc.call("signbg", _xf(Vector3(front + dir * 0.96, 5.44, bz), Vector3(0.28, 0.72, 6.3)), sign_c) # PROF25 wsC higher+prouder vs canopy sightline
				putc.call("post", _xf(Vector3(front + dir * 0.98, 5.02, bz), Vector3(0.30, 0.09, 6.3)), sign_c.lightened(0.45)) # PROF25 wsC fascia trim follows sign
				_label9(root, names[(seg_i * 4 + i) % names.size()], Vector3(front + dir * 1.14, 5.44, bz), 90.0 if side_i == 0 else -90.0, 0.0041) # PROF25 wsC letters proud of canopy
				if i % 2 == 0: # perpendicular blade sign
					var blz := bz - 3.25
					put.call("iron", _xf(Vector3(front + dir * 0.55, 4.32, blz), Vector3(1.1, 0.07, 0.07)))
					putc.call("signbg", _xf(Vector3(front + dir * 0.95, 3.62, blz), Vector3(1.15, 1.15, 0.12)), sign_c)
					_label9(root, blade[(seg_i * 2 + i / 2 + side_i * 3) % blade.size()], Vector3(front + dir * 0.95, 3.62, blz + 0.09), 0.0, 0.0032, Color(0.96, 0.90, 0.76)) # PROF15 wsC warm cream, was cyan
					_label9(root, blade[(seg_i * 2 + i / 2 + side_i * 3) % blade.size()], Vector3(front + dir * 0.95, 3.62, blz - 0.09), 180.0, 0.0032, Color(0.96, 0.90, 0.76)) # PROF15 wsC warm cream, was cyan
				# crates / barrels by the shopfront
				if h2 % 3 == 0:
					put.call("wood", _xf(Vector3(front + dir * 0.85, 0.55, bz - 2.6), Vector3(0.65, 0.65, 0.65), float(h2 % 30)))
					put.call("wood", _xf(Vector3(front + dir * 0.85, 1.18, bz - 2.55), Vector3(0.55, 0.55, 0.55), float(h2 % 20)))
				if h2 % 4 == 1:
					put.call("barrel", _xf(Vector3(front + dir * 0.75, 0.62, bz + 2.8), Vector3(0.62, 0.95, 0.62)))
		# sidewalk density: planters/trees/benches/bins/bollards/lamps
		var zi := 0
		var z := -190.0
		while z < -12.0:
			if not (z > -162.0 and z < -140.0) and not (z > -62.0 and z < -40.0): # cross streets
				var px := 550.0 + sgn * 9.7 # PROF22 wsC trees toward road: canopy off the sign sightline (f186 clip)
				put.call("marble", _xf(Vector3(px, 0.42, z), Vector3(1.05, 0.62, 2.7)))
				put.call("hedge", _xf(Vector3(px, 0.86, z), Vector3(0.78, 0.32, 2.20))) # PHASE14 hedge core under ready shrub clumps
				put.call("flower", _xf(Vector3(px, 1.28, z), Vector3(0.30, 0.11, 0.72))) # PHASE8 smaller mound
				put.call("flower", _xf(Vector3(px, 1.27, z + 0.85), Vector3(0.24, 0.09, 0.5)))
				if zi % 2 == 0: # street tree: bark trunk+branches, leaf-card canopy
					var tz := z + 6.5 # PROF23 wsC tree on shop boundary (tz=-121 PIZZA/HAIR), was z+4.6 on PIZZA centre
					var th := absi(int(z) + side_i * 13)
					put.call("trunk", _xf(Vector3(px, 2.30, tz), Vector3(0.34, 4.6, 0.34))) # PROF25 wsC trunk follows raised canopy
					for br in 4:
						var ba := float(br) * 90.0 + float(th % 40)
						put.call("trunk", _xfe(Vector3(px + cos(deg_to_rad(ba)) * 0.42, 4.50, tz + sin(deg_to_rad(ba)) * 0.42), Vector3(0.17, 1.45, 0.17), Vector3(sin(deg_to_rad(ba)) * 38.0, 0.0, -cos(deg_to_rad(ba)) * 38.0))) # PROF23 wsC branches follow raised canopy
					var cw := 4.35 + float(th % 5) * 0.28 # PROF23 wsC narrower + varied width (clone-blob fix)
					for cd in 4: # PROF20 wsC per-card instance tints (same batches)
						putc.call("canopy" if cd % 2 == 0 else "canopy2", _xf(Vector3(px, 6.58, tz), Vector3(cw * 0.94, cw * 0.60, 1.0), float(cd) * 45.0 + float(th % 25)), [Color(0.98, 0.96, 0.86), Color(0.90, 0.96, 0.88), Color(0.88, 0.88, 0.80), Color(0.84, 0.92, 0.84)][(cd + th) % 4]) # PROF24 wsC instance desat + raised
					putc.call("canopy2", _xf(Vector3(px, 6.28, tz), Vector3(cw * 0.54, cw * 0.36, 1.0), 30.0 + float(th % 25)), Color(0.89, 0.95, 0.86)) # PROF25 wsC underside higher off sign + lifted
					# PROF11: offset sub-canopies break the single dark blob / card edge
					putc.call("canopy", _xf(Vector3(px + 0.85, 6.72, tz + 0.6), Vector3(cw * 0.52, cw * 0.42, 1.0), 68.0 + float(th % 25)), Color(1.02, 1.00, 0.88)) # PROF24 wsC sunlit crown desat
					putc.call("canopy2", _xf(Vector3(px - 0.8, 6.32, tz - 0.7), Vector3(cw * 0.46, cw * 0.35, 1.0), 112.0 + float(th % 25)), Color(0.90, 0.95, 0.86)) # PROF25 wsC
					putc.call("canopy", _xf(Vector3(px + 1.15, 6.50, tz - 1.25), Vector3(cw * 0.40, cw * 0.32, 1.0), 24.0 + float(th % 25)), Color(0.88, 0.90, 0.80)) # PROF24 wsC
					putc.call("canopy2", _xf(Vector3(px - 1.2, 6.40, tz + 1.15), Vector3(cw * 0.36, cw * 0.30, 1.0), 140.0 + float(th % 25)), Color(0.90, 0.90, 0.82)) # PROF24 wsC
				else: # bench + bin
					var bx := 550.0 + sgn * 11.6
					for s in 4:
						put.call("wood", _xf(Vector3(bx - 0.27 + s * 0.18, 0.55, z + 4.6), Vector3(0.14, 0.06, 2.2)))
					for s in 3:
						put.call("wood", _xfz(Vector3(bx + sgn * 0.34, 0.82 + s * 0.18, z + 4.6), Vector3(0.06, 0.14, 2.2), sgn * 12.0))
					for lz in [-0.95, 0.95]:
						put.call("iron", _xf(Vector3(bx, 0.27, z + 4.6 + lz), Vector3(0.6, 0.54, 0.09)))
					put.call("bin", _xf(Vector3(550.0 + sgn * 9.3, 0.48, z + 2.2), Vector3(0.55, 0.85, 0.55)))
				if zi % 2 == 1: # lamp + banner
					var lx := 550.0 + sgn * 9.0
					put.call("iron", _xf(Vector3(lx, 3.1, z - 0.5), Vector3(0.17, 6.2, 0.17))) # PROF23 wsC pole on shop boundary (was z-3.0 = HAIR centre)
					put.call("iron", _xf(Vector3(lx + dir * 0.85, 6.15, z - 0.5), Vector3(1.8, 0.10, 0.10))) # PROF23 wsC
					put.call("lamphead", _xf(Vector3(lx + dir * 1.7, 6.08, z - 0.5), Vector3(0.9, 0.15, 0.36))) # PROF23 wsC
					put.call("banner", _xf(Vector3(lx, 4.55, z - 0.05), Vector3(0.05, 2.0, 0.78))) # PROF23 wsC banner follows pole
					put.call("banner2", _xf(Vector3(lx, 5.35, z - 0.05), Vector3(0.06, 0.4, 0.78))) # PROF23 wsC
			zi += 1
			z += 12.5
		for i in 30: # bollards along kerb
			var bz2 := -188.0 + i * 6.0
			if bz2 > -160.0 and bz2 < -142.0: continue
			put.call("chrome", _xf(Vector3(550.0 + sgn * 8.55, 0.48, bz2), Vector3(0.21, 0.92, 0.21)))
			put.call("refl", _xf(Vector3(550.0 + sgn * 8.55, 0.78, bz2), Vector3(0.225, 0.11, 0.225)))
	for fi in fac_buckets.keys():
		_batch(root, "box", facades[fi], fac_buckets[fi], true, 280.0, fac_tints[fi]) # PROF18 wsC instance tints
	# cafe set west, bus shelter east, hydrant, bike rack, cones
	var cafe9_m: Array = []; var cafe9_i: Array = []; var cafe9_w: Array = []
	for i in 3:
		var cz: float = [-129.0, -125.5, -110.8][i] # SLICE D clear of Hotel Azure door
		cafe9_m.append(_xf(Vector3(539.2, 0.88, cz), Vector3(1.1, 0.05, 1.1)))
		cafe9_i.append(_xf(Vector3(539.2, 0.45, cz), Vector3(0.10, 0.85, 0.10)))
		cafe9_w.append(_xf(Vector3(539.2, 1.6, cz), Vector3(0.08, 2.5, 0.08)))
		_cyl(root, 0.06, 1.65, 0.55, Vector3(539.2, 2.85, cz), _pbr("16_fabric", 2.0, 0.9, [Color(0.40, 0.10, 0.14), Color(0.78, 0.48, 0.14), Color(0.34, 0.40, 0.22)][i % 3]), Vector3.ZERO, 18) # PROF17 wsC varied umbrellas
		for a in [30.0, 150.0, 270.0]:
			var off := Vector3(cos(deg_to_rad(a)), 0, sin(deg_to_rad(a))) * 0.95
			put.call("wood", _xf(Vector3(539.2, 0.52, cz) + off, Vector3(0.45, 0.06, 0.45), -a))
			put.call("wood", _xf(Vector3(539.2, 0.85, cz) + off * 1.28, Vector3(0.45, 0.55, 0.06), -a + 90.0))
	_batch(root, "cyl", marble, cafe9_m)
	_batch(root, "cyl", iron, cafe9_i)
	_batch(root, "cyl", wood, cafe9_w)
	_box(root, Vector3(1.5, 0.08, 4.6), Vector3(560.6, 2.65, -98.0), shop_glass)
	_box(root, Vector3(0.06, 2.3, 4.6), Vector3(561.3, 1.38, -98.0), shop_glass)
	for sz in [-2.2, 2.2]:
		_cyl(root, 0.06, 0.06, 2.6, Vector3(560.0, 1.3, -98.0 + sz), chrome)
	put.call("wood", _xf(Vector3(560.9, 0.65, -98.0), Vector3(0.45, 0.07, 4.2)))
	putc.call("post", _xf(Vector3(561.22, 1.45, -99.6), Vector3(0.05, 1.5, 1.1)), Color(0.42, 0.34, 0.26)) # shelter ad panel
	_label9(root, "BUS STOP", Vector3(560.6, 3.1, -98.0), -90.0, 0.0035)
	put.call("hydrant", _xf(Vector3(541.3, 0.42, -136.0), Vector3(0.34, 0.72, 0.34)))
	put.call("hydrant", _xf(Vector3(541.3, 0.85, -136.0), Vector3(0.22, 0.22, 0.22)))
	for i in 4: # bike rack hoops east
		var rz := -116.0 + i * 1.1
		put.call("chrome", _xf(Vector3(559.6, 0.45, rz), Vector3(0.07, 0.9, 0.07)))
		put.call("chrome", _xf(Vector3(560.4, 0.45, rz), Vector3(0.07, 0.9, 0.07)))
		put.call("chrome", _xf(Vector3(560.0, 0.9, rz), Vector3(0.85, 0.07, 0.07)))
	for i in 3: # traffic cones by a parked car
		put.call("cone", _xf(Vector3(554.6, 0.32, -112.0 + i * 2.4), Vector3(0.55, 0.65, 0.55)))
		put.call("coneband", _xf(Vector3(554.6, 0.40, -112.0 + i * 2.4), Vector3(0.46, 0.18, 0.46)))
	# road detail: parking bays, patches, manholes, drains
	for sgn in [-1.0, 1.0]:
		for i in 16:
			var pz := -182.0 + i * 11.0
			if pz > -160.0 and pz < -142.0: continue
			put.call("paint", _xf(Vector3(550.0 + sgn * 5.5, 0.035, pz), Vector3(0.15, 0.02, 6.2)))
			put.call("paint", _xf(Vector3(550.0 + sgn * 6.7, 0.035, pz + 3.1), Vector3(2.5, 0.02, 0.15)))
	for i in 9:
		# PROF11: round flush manhole (was 0.9m square iron box = the
		# dark blue-grey "slab" centre-road in prof10 integration f1-37)
		var mh := Vector3(550.0 + (3.2 if i % 2 else -3.2), 0.022, -178.0 + i * 18.0)
		put.call("patch", _xf(mh + Vector3(0, -0.004, 0), Vector3(0.47, 0.010, 0.47))) # PROF23 wsC rim shadow ring reads as cover, not oval blob
		put.call("manhole", _xf(mh, Vector3(0.38, 0.012, 0.38))) # PROF24 wsC smaller/flusher
		# PROF10: no centre-road patch slab (read as floating panel);
		# flush tar seams + translucent oil stain only.
		var pz2 := -168.0 + i * 17.0
		put.call("tar", _xf(Vector3(550.0 + (1.8 if i % 2 else -2.4), 0.032, pz2), Vector3(0.09, 0.012, 3.4), float(i % 3) * 4.0))
		put.call("tar", _xf(Vector3(550.0 + (0.6 if i % 2 else -1.2), 0.032, pz2 + 1.2), Vector3(2.2, 0.012, 0.09)))
		put.call("oil", _xf(Vector3(550.0 + (2.6 if i % 2 else -3.0), 0.030, pz2 - 2.6), Vector3(1.35, 0.010, 0.85), float(i * 23 % 50))) # PROF19 wsC smaller
	# parked cars both kerbs (fleet resident-set bound; enterable)
	_parked9(root, "sedan", Vector3(556.85, 0.0, -160.0), 0.0, 9101)
	_parked9(root, "suv", Vector3(556.85, 0.0, -136.0), 0.0, 9102)
	_parked9(root, "taxi", Vector3(556.85, 0.0, -114.0), 0.0, 9103)
	_parked9(root, "economy", Vector3(556.85, 0.0, -88.0), 0.0, 9104)
	_parked9(root, "offroad", Vector3(543.15, 0.0, -126.0), 180.0, 9107)
	_parked9(root, "sedan", Vector3(543.15, 0.0, -102.0), 180.0, 9108)
	_parked9(root, "suv", Vector3(543.15, 0.0, -78.0), 180.0, 9109)
	_flush_car_detail(root)
	# flush batches
	var mats := {"stone": stone, "marble": marble, "iron": iron, "chrome": chrome, "ac": ac_mat,
		"dark": dark, "signbg": signbg, "wood": wood, "shop": shop_glass, "shopw": shop_warm,
		"balc": _flat("balc18", Color(0.28, 0.26, 0.23), 0.44, 0.06), # PROF18 wsC warm smoked balcony glass, "leaf": leaf
		"flower": _flat("flower9", Color(0.42, 0.40, 0.30), 0.95), # PHASE8 no pink blob: sage-rose, rough
		"trunk": _pbr("wood", 2.0, 0.95, Color(0.55, 0.42, 0.32)),
		"bin": _flat("bin9", Color(0.16, 0.30, 0.22), 0.5, 0.5),
		"barrel": _flat("barrel15", Color(0.42, 0.44, 0.45), 0.50, 0.55), # PROF15 wsC galvanised, was blue
		"hydrant": _flat("hyd18b", Color(0.30, 0.11, 0.09), 0.6, 0.1), # PROF18 wsC weathered red, darker under ACES+sun
		"cone": _flat("cone18b", Color(0.45, 0.23, 0.11), 0.75), # PROF18 wsC faded cone orange
		"refl": _flat("refl18", Color(0.82, 0.72, 0.38), 0.45, 0.1, Color(0.8, 0.68, 0.3), 0.22), # PROF18 wsC calmer bollard band
		"paint": _flat("roadpaint", Color(0.94, 0.95, 0.96), 0.55),
		"lamphead": _flat("lamphead", Color(0.9, 0.93, 0.97), 0.3, 0.4, Color(1, 0.97, 0.9), 0.35),
		"banner": _pbr("16_fabric", 1.0, 0.9, Color(0.44, 0.28, 0.24)), # PROF15 wsC muted clay banner
		"banner2": _pbr("16_fabric", 1.0, 0.9, Color(0.92, 0.90, 0.86)),
		"canopy": _canopy_mat("canopy21", Color(0.99, 1.03, 0.95)), # PROF24 wsC calmer canopy
		"canopy2": _canopy_mat("canopy21b", Color(0.97, 1.00, 0.92)), # PROF24 wsC shaded-side canopy desat
		"hedge": _pbr10("leaves", 2.5, 1.2, Color(0.62, 0.72, 0.58)), # PROF24 wsC hedge desat
		"intback": _flat("intback20b", Color.WHITE, 0.85, 0.0, Color(0.52, 0.40, 0.26), 0.30), # PHASE8 calmer
		"intfloor": _pbr("wood", 2.0, 0.6, Color(0.75, 0.62, 0.48)),
		"intshelf": _pbr("wood", 1.5, 0.7, Color(0.42, 0.31, 0.22)),
		"intlight": _flat("intlight19", Color(1.0, 0.95, 0.85), 0.4, 0.0, Color(1.0, 0.90, 0.72), 1.35), # PHASE8 wsC
		"manhole": _flat("manhole21", Color(0.258, 0.268, 0.282), 0.98, 0.0), # PROF24 wsC darker cast iron (shared cached mat)
		"tar": _flat("tar10", Color(0.07, 0.07, 0.08), 0.85),
		"oil": _flat("oil19", Color(0.09, 0.085, 0.08, 0.15), 0.9), # PROF19 wsC fainter stain (was black oval in foreground)
		"patch": _flat("patch9", Color(0.16, 0.16, 0.17), 0.95)}
	mats["oil"].transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mats["intback"].vertex_color_use_as_albedo = true # PROF15 wsC
	mats["intback"].albedo_texture = _tex("16_intwall", "albedo") # PROF16 wsC CC0 painted plaster
	mats["intback"].emission_texture = mats["intback"].albedo_texture
	mats["intback"].uv1_scale = Vector3(2.0, 1.2, 1.0)
	mats["trunk"] = _pbr10("bark", 2.0, 3.0, Color(0.66, 0.58, 0.50))
	mats["coneband"] = mats["refl"]
	# PROF13: goods/glass/posters merged to ONE instance-coloured batch
	# each (was 4+4+4) + 1 bottle batch = net -8 draws in this street.
	mats["goods"] = _flat("goods20b", Color.WHITE, 0.88, 0.0, Color(0.50, 0.40, 0.26), 0.04) # PHASE8 matte goods, no toy glow # PROF20 wsC
	mats["goods"].vertex_color_use_as_albedo = true
	mats["bottle"] = _flat("bottle20b", Color.WHITE, 0.45, 0.05, Color(0.48, 0.38, 0.24), 0.06) # PHASE8 # PROF20 wsC
	mats["bottle"].vertex_color_use_as_albedo = true
	mats["glass"] = _flat("glass18", Color.WHITE, 0.34, 0.05) # PROF18 wsC matte warm glass, no blue sky mirror
	mats["glass"].metallic_specular = 0.12
	mats["glass"].vertex_color_use_as_albedo = true
	mats["post"] = _flat("post13", Color.WHITE, 0.65)
	mats["post"].vertex_color_use_as_albedo = true
	mats["awn17"] = _pbr("16_fabric", 2.0, 0.9, Color.WHITE) # PROF17 wsC
	mats["awn17"].vertex_color_use_as_albedo = true
	var kinds := {"leaf": "sph", "flower": "sph", "trunk": "cyl", "bin": "cyl", "barrel": "cyl", "manhole": "cyl", "bottle": "cyl", # PROF18 wsC manhole2 gone
		"hydrant": "cyl", "cone": "cone", "coneband": "cone", "chrome": "box", "canopy": "quad", "canopy2": "quad", "oil": "cyl"}
	for k in B.keys():
		var vis9 := 150.0 if k in ["tar", "oil", "paint", "cone", "coneband", "hydrant", "bin", "barrel", "flower", "refl"] else 220.0
		_batch(root, kinds.get(k, "box"), mats[k], B[k], k in ["stone", "marble", "leaf", "trunk", "canopy", "canopy2", "hedge"], vis9, BC.get(k, []))
		stats["prof9_instances"] = int(stats.get("prof9_instances", 0)) + B[k].size()
	print("[WSE9] prof9 built ", stats)

# ---------------------------------------------------------------- prof10
## PROF10 WS-E towers: realistic setback tower skins above the 14.6m
## podium, occluding the flat blue-glass cartoon GLB fronts on the clip
## avenue (probe 2026-12-24: west fronts x<=533.1, east fronts x>=565.9;
## Atlanta x610.7..631.3 z-137..-105 untouched, nothing built x>577.5).
## Downloaded ambientCG CC0 facade PBR (show_10_facade*, CREDITS.md),
## triplanar world-scale UV, aluminium fin strips + floor ledges +
## setback crown + roof plant for real depth/shadow lines.
## --wse10-off disables.
func _facade10(name: String, tint: Color, metal: float, rough_mul: float, uv := Vector3(0.085, 0.085, 0.085)) -> StandardMaterial3D:
	var key := "fac10|%s|%s|%s" % [name, tint, uv]
	if _mats.has(key): return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = _tex("10_" + name, "albedo")
	m.albedo_color = tint
	m.normal_enabled = true
	m.normal_texture = _tex("10_" + name, "normal")
	m.normal_scale = 0.7
	m.roughness_texture = _tex("10_" + name, "roughness")
	m.roughness = rough_mul
	m.metallic = metal
	m.metallic_specular = 0.06 # PROF18 wsC: near-matte, no blue-sky sheen on tower window bands
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.uv1_triplanar = true
	m.vertex_color_use_as_albedo = true # PROF12 per-tower instance tint
	m.uv1_scale = uv # PROF12 anisotropic: taller window rows, less tiny-grid
	m.uv1_world_triplanar = true
	_mats[key] = m
	return m

func _build_prof10() -> void:
	var root := Node3D.new(); root.name = "Prof10Towers"; add_child(root)
	# PROF12: facade albedos are intrinsically dark (mean 53-99/255), so
	# HDR warm tints >1 lift them out of blue-black; stone-pier facade021
	# leads, glass variants warmed. Same textures: zero tex memory.
	# PROF13: stone-pier facades lead 6 of 8 towers (warm + pale-cool
	# variants, different window rhythm); the two glass towers are
	# bronze-warmed hard (r>>b) so blue-glass no longer dominates.
	# PROF14 wsD: blue curtain-wall still dominated the right avenue
	# (prof13 f80 right-tower crop 74% blue-dominant pixels). Root,
	# causes in material values: pale-cool stone variant (b>r)
	# metallic 0.12-0.32 + specular 0.65 reflecting blue sky, blue
	# per-tower tints, glass tower in the right foreground run.
	# Now: warm stone + warm-grey concrete variants of facade021
	# (metal 0, rough ~0.95, wider piers), the two glass facades,
	# dark neutral bronze-charcoal (metal <=0.08, rough >=0.85)
	# glass pushed to mid/far segments only. Same textures: zero
	# new tex memory.
	var facades: Array = [
		_facade10("facade021", Color(1.58, 1.34, 1.02), 0.0, 0.95, Vector3(0.050, 0.042, 0.050)),
		_facade10("facade021", Color(1.42, 1.30, 1.10), 0.0, 0.92, Vector3(0.042, 0.034, 0.042)),
		_facade10("facade001", Color(1.90, 1.52, 0.98), 0.0, 0.96, Vector3(0.078, 0.046, 0.078)), # PROF18 wsC warmer, blue-grey bands calmed
		_facade10("facade023", Color(2.02, 1.64, 1.00), 0.0, 0.96, Vector3(0.072, 0.044, 0.072))] # PROF18 wsC bronze-charcoal, warmer
	var alu := _flat("fin12", Color(0.34, 0.31, 0.28), 0.50, 0.60) # dark bronze, was bright alu strips
	var stone := _pbr("stone", 3.0, 0.9, Color(1.24, 1.05, 0.80)) # PROF16 wsC warm stone (pilasters read green-grey)
	var dark := _flat("dark9", Color(0.07, 0.08, 0.10), 0.7, 0.2)
	var ac_mat := _flat("ac9", Color(0.62, 0.64, 0.66), 0.6, 0.35)
	var beacon := _flat("beacon18", Color(0.55, 0.14, 0.11), 0.4, 0.0, Color(0.9, 0.16, 0.10), 1.0) # PROF18 wsC calmer aviation beacon
	var B := {}
	var put := func(k: String, xf: Transform3D) -> void:
		if not B.has(k): B[k] = []
		B[k].append(xf)
	# segment z0 -> skin height (matched to probed GLB heights behind)
	var seg_z := [-192.0, -134.0, -92.0, -34.0]
	var heights := [[78.0, 46.0, 44.0, 86.0], [86.0, 52.0, 40.0, 72.0]] # west, east
	var towers := 0
	var tower_buckets := {} # PROF11: tower skins merged per facade material
	var tower_tints := {} # PROF12: per-instance tint variation, same draws
	for side_i in 2:
		var sgn := -1.0 if side_i == 0 else 1.0
		var dir := -sgn
		var front_x := 534.0 if side_i == 0 else 565.6
		var cx := front_x + sgn * 5.5 # 11m deep skin
		for seg_i in seg_z.size():
			var z0: float = seg_z[seg_i]
			var zc := z0 + 13.0
			var h: float = heights[side_i][seg_i]
			var fi2: int = [[0, 1, 2, 0], [1, 0, 1, 3]][side_i][seg_i] # PROF14 wsD stone/concrete foreground both sides, glass mid/far only
			if not tower_buckets.has(fi2): tower_buckets[fi2] = []; tower_tints[fi2] = []
			var tw := 23.4 + float((seg_i + side_i) % 3) * 0.9 # varied width
			var tint12: Color = [Color(1.14, 1.05, 0.92), Color(1.02, 0.98, 0.90), Color(1.08, 0.99, 0.86), Color(0.98, 0.96, 0.90), Color(1.10, 1.02, 0.94), Color(0.96, 0.94, 0.90), Color(1.06, 0.98, 0.88), Color(1.00, 0.98, 0.94)][seg_i + side_i * 4] # PROF14 wsD warm/neutral per-tower tints only (no blue)
			# PROF12 mid-height setback: lower shaft + recessed upper shaft
			var split_y := h * 0.62
			tower_buckets[fi2].append(_xf(Vector3(cx, split_y * 0.5, zc), Vector3(11.0, split_y, tw)))
			tower_tints[fi2].append(tint12)
			tower_buckets[fi2].append(_xf(Vector3(cx + sgn * 0.55, (split_y + h) * 0.5, zc), Vector3(9.9, h - split_y, tw - 1.8)))
			tower_tints[fi2].append(tint12 * 1.04)
			put.call("stone", _xf(Vector3(front_x + dir * 0.12, split_y, zc), Vector3(0.65, 0.45, tw + 0.3))) # setback band
			# setback crown (top 7m, narrower) + parapet + roof plant
			tower_buckets[fi2].append(_xf(Vector3(cx + sgn * 0.8, h + 3.5, zc), Vector3(8.5, 7.0, 19.0)))
			tower_tints[fi2].append(tint12)
			put.call("stone", _xf(Vector3(front_x + dir * 0.15, h + 0.25, zc), Vector3(0.6, 0.5, 24.9)))
			# PROF13 stepped crown tier 2 + cornice, podium-top base band
			tower_buckets[fi2].append(_xf(Vector3(cx + sgn * 1.4, h + 8.75, zc), Vector3(6.6, 3.5, 14.5)))
			tower_tints[fi2].append(tint12 * 0.97)
			put.call("stone", _xf(Vector3(front_x + dir * 0.05, h + 7.05, zc), Vector3(0.55, 0.4, 19.6)))
			put.call("stone", _xf(Vector3(front_x + dir * 0.22, 14.85, zc), Vector3(0.8, 0.55, tw + 0.6)))
			put.call("dark", _xf(Vector3(front_x + dir * 0.10, 14.45, zc), Vector3(0.5, 0.28, tw + 0.4)))
			# PROF13 vertical recess slot breaks the flat curtain wall
			put.call("dark", _xf(Vector3(front_x + dir * 0.04, (14.6 + split_y) * 0.5, zc), Vector3(0.16, split_y - 14.6, 1.35)))
			put.call("alu", _xf(Vector3(front_x + dir * 0.10, (14.6 + split_y) * 0.5, zc - 0.78), Vector3(0.14, split_y - 14.6, 0.16)))
			put.call("alu", _xf(Vector3(front_x + dir * 0.10, (14.6 + split_y) * 0.5, zc + 0.78), Vector3(0.14, split_y - 14.6, 0.16)))
			put.call("dark", _xf(Vector3(cx, h + 7.15, zc), Vector3(8.9, 0.3, 19.4)))
			for i in 3:
				put.call("ac", _xf(Vector3(cx + sgn * (i - 1) * 2.2, h + 7.8, zc - 5.0 + i * 5.0), Vector3(1.8, 1.0, 2.6)))
			if h > 70.0: # antenna + beacon on tall towers
				put.call("alu", _xf(Vector3(cx, h + 11.5, zc), Vector3(0.14, 8.0, 0.14)))
				put.call("beacon", _xf(Vector3(cx, h + 15.6, zc), Vector3(0.42, 0.42, 0.42)))
			# PROF12: slim dark fins (11, shallow) + ledge every 2 floors
			# with dark spandrel shadow line; upper shaft fins on recessed face
			if fi2 >= 2: # PROF13 fins only on the two glass towers
				for i in 11:
					var fz := zc - tw * 0.5 + 1.1 + i * (tw - 2.2) / 10.0
					put.call("alu", _xf(Vector3(front_x + dir * 0.06, (14.6 + split_y) * 0.5, fz), Vector3(0.12, split_y - 14.6, 0.14)))
					put.call("alu", _xf(Vector3(front_x - dir * 0.84, (split_y + h) * 0.5, fz), Vector3(0.12, h - split_y, 0.14)))
			else: # stone towers: balcony slabs + dark rails, 4 bays/floor
				var by := 20.9
				while by < h - 3.0:
					var recess13 := 0.9 if by > split_y else 0.0
					for bb in 4:
						var bz13 := zc - tw * 0.375 + bb * tw * 0.25
						if absf(bz13 - zc) < 1.6: continue # keep recess slot clear
						put.call("stone", _xf(Vector3(front_x + dir * (0.42 - recess13), by, bz13), Vector3(0.85, 0.16, 3.4)))
						put.call("alu", _xf(Vector3(front_x + dir * (0.82 - recess13), by + 0.55, bz13), Vector3(0.07, 0.95, 3.4)))
					by += 6.4
			var ly := 21.0
			while ly < h - 2.0:
				var recess := 0.9 if ly > split_y else 0.0
				put.call("stone", _xf(Vector3(front_x + dir * (0.08 - recess), ly, zc), Vector3(0.30, 0.14, tw - recess * 2.0)))
				put.call("dark", _xf(Vector3(front_x + dir * (0.05 - recess), ly - 0.16, zc), Vector3(0.20, 0.10, tw - recess * 2.0)))
				ly += 6.4
			# corner piers (lower shaft)
			for ez in [zc - tw * 0.5 + 0.35, zc + tw * 0.5 - 0.35]:
				put.call("stone", _xf(Vector3(front_x + dir * 0.16, (14.6 + split_y) * 0.5, ez), Vector3(0.5, split_y - 14.6, 0.7)))
				put.call("stone", _xf(Vector3(front_x - dir * 0.74, (split_y + h) * 0.5, ez), Vector3(0.5, h - split_y, 0.7))) # upper corner piers
			towers += 1
	# PROF18 wsC skyline backdrop: distant towers flanking both avenue
	# ends + E-W street ends close the grey void at the horizon (road
	# corridor left open). Same tower buckets = 0 new draws, no new
	# textures. Visual only like the tower skins above.
	var sky18 := [ # PROF20 wsC terminators stone facade, narrower than R19 72m wall
		[529.5, 44.0, 88.0, 35.0, 0], [570.5, 44.0, 74.0, 35.0, 1],
		[528.5, 104.0, 122.0, 34.0, 2], [571.1, 104.0, 106.0, 34.0, 3],
		[550.0, 185.0, 132.0, 56.0, 1],
		[528.5, -262.0, 100.0, 34.0, 1], [571.1, -262.0, 86.0, 34.0, 0],
		[550.0, -345.0, 128.0, 56.0, 0],
		[462.0, -206.0, 82.0, 34.0, 3], [462.0, -146.0, 68.0, 34.0, 0],
		[665.0, -206.0, 92.0, 34.0, 1], [665.0, -146.0, 74.0, 34.0, 2],
		[405.0, -176.0, 118.0, 52.0, 0], [725.0, -176.0, 122.0, 52.0, 1]]
	var sky_i20 := 0
	for sk18 in sky18:
		var sfi: int = int(sk18[4])
		if not tower_buckets.has(sfi): tower_buckets[sfi] = []; tower_tints[sfi] = []
		var sh18: float = sk18[2]
		var sw20: float = sk18[3]
		var ew18: bool = absf(float(sk18[0]) - 550.0) > 60.0
		# PROF20 wsC ROOT FIX: width ACROSS the street (R19 axes swapped:
		# 11m edge faced the street = flat pale pillar centre-frame).
		var tint20: Color = [Color(0.82, 0.76, 0.68), Color(0.74, 0.70, 0.64), Color(0.88, 0.80, 0.70), Color(0.70, 0.66, 0.60)][sky_i20 % 4]
		# stepped tiers: shaft / recessed upper / crown (same bucket)
		for tier20 in [[0.0, 0.62, 1.0], [0.62, 0.86, 0.82], [0.86, 1.0, 0.60]]:
			var y0_20: float = sh18 * tier20[0]
			var y1_20: float = sh18 * tier20[1]
			var w20: float = sw20 * tier20[2]
			var sz20 := Vector3(w20, y1_20 - y0_20, 12.0) if not ew18 else Vector3(12.0, y1_20 - y0_20, w20)
			tower_buckets[sfi].append(_xf(Vector3(sk18[0], (y0_20 + y1_20) * 0.5, sk18[1]), sz20))
			tower_tints[sfi].append(tint20 * (1.0 + tier20[0] * 0.10))
		# stone bands + dark slots + alu piers on the street-facing side
		# (existing stone/dark/alu batches = 0 new draws)
		var face20 := 6.15 # half depth + proud
		var fdir20 := 1.0
		if ew18:
			fdir20 = 1.0 if float(sk18[0]) < 550.0 else -1.0
		else:
			fdir20 = 1.0 if float(sk18[1]) < -176.0 else -1.0
		for band20 in [0.30, 0.62, 0.86]:
			var by20: float = sh18 * band20
			var bw20: float = sw20 * (1.0 if band20 < 0.5 else (0.86 if band20 < 0.8 else 0.64))
			if ew18:
				put.call("stone", _xf(Vector3(float(sk18[0]) + fdir20 * face20, by20, sk18[1]), Vector3(0.5, 1.1, bw20)))
			else:
				put.call("stone", _xf(Vector3(sk18[0], by20, float(sk18[1]) + fdir20 * face20), Vector3(bw20, 1.1, 0.5)))
		for slot20 in [-0.30, 0.0, 0.30]:
			var off20: float = sw20 * slot20
			if ew18:
				put.call("dark", _xf(Vector3(float(sk18[0]) + fdir20 * face20, sh18 * 0.45, float(sk18[1]) + off20), Vector3(0.4, sh18 * 0.80, 1.6)))
				put.call("alu", _xf(Vector3(float(sk18[0]) + fdir20 * (face20 + 0.1), sh18 * 0.45, float(sk18[1]) + off20 + 1.4), Vector3(0.4, sh18 * 0.80, 0.35)))
			else:
				put.call("dark", _xf(Vector3(float(sk18[0]) + off20, sh18 * 0.45, float(sk18[1]) + fdir20 * face20), Vector3(1.6, sh18 * 0.80, 0.4)))
				put.call("alu", _xf(Vector3(float(sk18[0]) + off20 + 1.4, sh18 * 0.45, float(sk18[1]) + fdir20 * (face20 + 0.1)), Vector3(0.35, sh18 * 0.80, 0.4)))
		sky_i20 += 1
	for fi2 in tower_buckets.keys():
		_batch(root, "box", facades[fi2], tower_buckets[fi2], true, 650.0, tower_tints[fi2])
	var mats := {"alu": alu, "stone": stone, "dark": dark, "ac": ac_mat, "beacon": beacon}
	for k in B.keys():
		_batch(root, "sph" if k == "beacon" else "box", mats[k], B[k], k in ["stone", "alu"], 650.0)
		stats["prof10_instances"] = int(stats.get("prof10_instances", 0)) + B[k].size()
	stats["prof10_towers"] = towers
	print("[WSE10] towers built ", stats)

# ---------------------------------------------------------------- phase4
## PHASE4 city: ready-made Poly Haven CC0 props (Assets/City/Phase4,
## CREDITS.md) dressing the blank podium wall + sidewalks with rich
## saturated colour (Ashraf: colours bad/unsaturated). Additive only,
## inherits showcase streaming, nothing east of x=586 (Atlanta clear),
## carriageways and Gun Shop door (566.8,-170) kept clear.
# PHASE2 (U02): camera-only proxy (layer 16, mask 0): the hero
# walks through foliage freely, but the camera rays pull in
# instead of parking inside leaves.
func _cam_proxy(parent: Node3D, pos: Vector3, radius: float, height := 0.0) -> void:
	var body := StaticBody3D.new()
	body.name = "CamFoliageProxy"
	body.collision_layer = 16
	body.collision_mask = 0
	body.position = pos
	var col := CollisionShape3D.new()
	if height > 0.0:
		var cyl := CylinderShape3D.new()
		cyl.radius = radius
		cyl.height = height
		col.shape = cyl
	else:
		var sph := SphereShape3D.new()
		sph.radius = radius
		col.shape = sph
	body.add_child(col)
	parent.add_child(body)

# PHASE10: camera-only facade proxies (layer 16). Showcase podium/
# tower fronts are visual-only batched geometry with no collision,
# so camera rays passed through and parked inside the facade
# (tan screen). Thin proxy walls on the facade lines pull the
# camera in; hero physics ignores layer 16.
func _cam_wall_proxy(parent: Node3D, pos: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = "CamFacadeProxy"
	body.collision_layer = 16
	body.collision_mask = 0
	body.position = pos
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	col.shape = box
	body.add_child(col)
	parent.add_child(body)

func _p4_prop(parent: Node3D, path: String, pos: Vector3, yaw_deg: float, scl: float) -> void:
	var ps = load(path)
	if ps == null:
		print("[P4] MISSING ", path)
		return
	var inst: Node3D = ps.instantiate()
	inst.position = pos
	inst.rotation_degrees.y = yaw_deg
	inst.scale = Vector3.ONE * scl
	parent.add_child(inst)
	if "fern_02" in path or "potted_plant" in path:
		_cam_proxy(parent, pos + Vector3(0, 0.75, 0), 0.90)
	for n in inst.find_children("*", "", true, false):
		if "rust" in n.name.to_lower():
			(n as Node3D).visible = false
		if n is MeshInstance3D:
			(n as MeshInstance3D).visibility_range_end = 190.0
			(n as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	stats["p4_props"] = int(stats.get("p4_props", 0)) + 1

func _build_phase4() -> void:
	var root := Node3D.new()
	root.name = "CityPhase4Props"
	add_child(root)
	# PHASE10 facade camera proxies: west/east avenue fronts +
	# E-W street fronts (facade lines probed in _build_prof10/_build_street).
	_cam_wall_proxy(root, Vector3(535.9, 3.5, -100), Vector3(1.4, 7.0, 190.0)) # incl. awning volume
	_cam_wall_proxy(root, Vector3(564.1, 3.5, -100), Vector3(1.4, 7.0, 190.0))
	_cam_wall_proxy(root, Vector3(562, 3.5, -188.4), Vector3(118.0, 7.0, 1.4))
	_cam_wall_proxy(root, Vector3(562, 3.5, -163.6), Vector3(118.0, 7.0, 1.4))
	var B := "res://Assets/City/Phase4/"
	# hero coffee cart + saturated shop dressing on the blank wall sidewalk
	_p4_prop(root, B + "CoffeeCart_01/CoffeeCart_01_1k.gltf", Vector3(543, 0.12, -159.6), 180.0, 1.35)
	for x in [552.0, 568.0]:
		_p4_prop(root, B + "painted_wooden_bench/painted_wooden_bench_1k.gltf", Vector3(x, 0.12, -160.2), 180.0, 1.5)
	for x in [538.0, 558.0, 574.0]:
		_p4_prop(root, B + "standing_chalkboard_01/standing_chalkboard_01_1k.gltf", Vector3(x, 0.12, -160.4), 180.0, 1.15)
	for x in [532.0, 548.0, 564.0, 580.0]:
		_p4_prop(root, B + "planter_box_01/planter_box_01_1k.gltf", Vector3(x, 0.12, -160.9), 0.0, 1.7)
		_p4_prop(root, B + "fern_02/fern_02_1k.gltf", Vector3(x, 0.62, -160.9), x, 1.5)
		_p4_prop(root, B + "potted_plant_04/potted_plant_04_1k.gltf", Vector3(x + 1.6, 0.12, -160.6), 0.0, 3.0)
	for x in [536.0, 560.0, 576.0]:
		_p4_prop(root, B + "wooden_crate_01/wooden_crate_01_1k.gltf", Vector3(x, 0.12, -161.2), 12.0, 1.4)
		_p4_prop(root, B + "wooden_crate_01/wooden_crate_01_1k.gltf", Vector3(x, 0.62, -161.2), -8.0, 1.4)
	for x in [540.0, 572.0]:
		_p4_prop(root, B + "plastic_crate_01/plastic_crate_01_1k.gltf", Vector3(x, 0.12, -161.0), 0.0, 2.0)
		_p4_prop(root, B + "plastic_crate_03/plastic_crate_03_1k.gltf", Vector3(x, 0.66, -161.0), 20.0, 2.0)
	for x in [534.0, 578.0]:
		_p4_prop(root, B + "Barrel_01/Barrel_01_1k.gltf", Vector3(x, 0.12, -160.8), 0.0, 1.15)
	for x in [546.0, 570.0]:
		_p4_prop(root, B + "metal_trash_can/metal_trash_can_1k.gltf", Vector3(x, 0.12, -159.4), 0.0, 1.1)
	_p4_prop(root, B + "WetFloorSign_01/WetFloorSign_01_1k.gltf", Vector3(550, 0.12, -158.2), 180.0, 1.3)
	_p4_prop(root, B + "utility_box_01/utility_box_01_1k.gltf", Vector3(583, 0.12, -161.0), 180.0, 1.2)
	for x in [529.0, 585.0]:
		_p4_prop(root, B + "street_lamp_01/street_lamp_01_1k.gltf", Vector3(x, 0.12, -159.2), 180.0, 1.45)
	# E-W street sidewalks (Gun Shop door x566.8 z-170 kept clear)
	for x in [520.0, 535.0, 592.0, 606.0]:
		_p4_prop(root, B + "planter_box_01/planter_box_01_1k.gltf", Vector3(x, 0.12, -167.6), 0.0, 1.7)
		_p4_prop(root, B + "fern_02/fern_02_1k.gltf", Vector3(x, 0.62, -167.6), x, 1.5)
	for x in [527.0, 599.0]:
		_p4_prop(root, B + "painted_wooden_bench/painted_wooden_bench_1k.gltf", Vector3(x, 0.12, -167.8), 0.0, 1.5)
	_p4_prop(root, B + "standing_chalkboard_01/standing_chalkboard_01_1k.gltf", Vector3(600, 0.12, -167.4), 0.0, 1.15)
	for x in [575.0, 595.0]:
		_p4_prop(root, B + "planter_box_01/planter_box_01_1k.gltf", Vector3(x, 0.12, -184.6), 0.0, 1.7)
		_p4_prop(root, B + "fern_02/fern_02_1k.gltf", Vector3(x, 0.62, -184.6), x, 1.5)
	# saturated sign bands + awnings on the blank podium wall
	var signs := [["COFFEE HOUSE", 538.0, Color(0.48, 0.16, 0.16)], ["FRESH MARKET", 555.0, Color(0.14, 0.38, 0.36)], ["FLORIST", 572.0, Color(0.16, 0.28, 0.48)]] # PHASE8 muted
	for s in signs:
		var col: Color = s[2]
		_box(root, Vector3(13.0, 1.15, 0.18), Vector3(s[1], 4.65, -162.75), _flat("p4sign" + str(s[0]), col, 0.42, 0.15, col, 0.35))
		_box(root, Vector3(12.4, 0.09, 1.7), Vector3(s[1], 3.85, -161.9), _flat("p4awn" + str(s[0]), col.lightened(0.18), 0.85), Vector3(-18, 0, 0))
		var l := Label3D.new()
		l.text = s[0]
		l.font_size = 160
		l.pixel_size = 0.0048
		l.modulate = Color(1.0, 0.94, 0.78)
		l.outline_size = 12
		l.outline_modulate = Color(0.04, 0.04, 0.06)
		l.position = Vector3(s[1], 4.65, -162.55)
		l.visibility_range_end = 160.0
		root.add_child(l)
	print("[P4] city props built ", stats.get("p4_props", 0))


# ---------------------------------------------------------------- slice D
## SLICE D complete district: district-entry gantry + name banner on
## entry (one top message, yields to objective/promo), ready CC-BY
## coconut palms (existing repo asset, CREDITS.md) at the hotel and
## cross-street corners, and ready Poly Haven CC0 street furniture
## density along the filmed avenue stretch. Nothing east of x=586
## (Atlanta sightline), hotel door (535..540, z -121..-114) clear.
var _district_banner: PanelContainer = null
var _district_inside := false
var _district_show_t := 0.0
var _district_pending := false
var _district_last_pos := Vector3(1e9, 0, 1e9)
var _district_cooldown_t := 0.0 # PHASE2 (U08) no refire on staged arrivals

func _build_district() -> void:
	var root := Node3D.new()
	root.name = "SliceDDistrict"
	add_child(root)
	var B := "res://Assets/City/Phase4/"
	# Street furniture density on the filmed stretch (ready CC0).
	for z in [-132.0, -126.0, -108.0, -102.0]:
		_p4_prop(root, B + "planter_box_01/planter_box_01_1k.gltf", Vector3(537.6, 0.12, z), 90.0, 1.7)
		_p4_prop(root, B + "fern_02/fern_02_1k.gltf", Vector3(537.6, 0.62, z), z, 1.5)
	for z in [-129.0, -105.0]:
		_p4_prop(root, B + "painted_wooden_bench/painted_wooden_bench_1k.gltf", Vector3(538.2, 0.12, z), 90.0, 1.5)
		_p4_prop(root, B + "standing_chalkboard_01/standing_chalkboard_01_1k.gltf", Vector3(536.8, 0.12, z + 2.2), 90.0, 1.15)
	for z in [-124.0, -110.0]:
		_p4_prop(root, B + "planter_box_01/planter_box_01_1k.gltf", Vector3(562.4, 0.12, z), 90.0, 1.7)
		_p4_prop(root, B + "potted_plant_04/potted_plant_04_1k.gltf", Vector3(562.4, 0.12, z + 1.8), 0.0, 3.0)
	_p4_prop(root, B + "CoffeeCart_01/CoffeeCart_01_1k.gltf", Vector3(562.0, 0.12, -131.0), -90.0, 1.35)
	_p4_prop(root, B + "metal_trash_can/metal_trash_can_1k.gltf", Vector3(537.8, 0.12, -113.2), 0.0, 1.1)
	_p4_prop(root, B + "street_lamp_01/street_lamp_01_1k.gltf", Vector3(537.8, 0.12, -122.6), 90.0, 1.45)
	# Ready coconut palms (CC-BY, already in repo + credited).
	var palm_ps: PackedScene = load("res://Assets/CityV2_Rehab/Optimized/coconut_palm_opt.scn")
	if palm_ps != null:
		var proto := palm_ps.instantiate() as Node3D
		var ab := _node_aabb(proto)
		var scl := 7.6 / maxf(ab.size.y, 0.01)
		proto.queue_free()
		# PHASE3 U21: 6 -> 12 ready palms, both kerbs, varied yaw/scale,
		# hotel door + Atlanta sightline (x<=586) still clear.
		var spots := [Vector3(537.6, 0, -124.8), Vector3(537.6, 0, -110.6),
			Vector3(537.6, 0, -140.5), Vector3(562.4, 0, -140.5),
			Vector3(537.6, 0, -163.5), Vector3(562.4, 0, -163.5),
			Vector3(562.4, 0, -124.8), Vector3(562.4, 0, -110.6),
			Vector3(537.6, 0, -96.0), Vector3(562.4, 0, -88.0),
			Vector3(537.6, 0, -78.0), Vector3(562.4, 0, -70.0)]
		var trunk_body := StaticBody3D.new()
		trunk_body.name = "PalmTrunks"
		trunk_body.collision_layer = 1
		trunk_body.collision_mask = 0
		root.add_child(trunk_body)
		for i in spots.size():
			var palm := palm_ps.instantiate() as Node3D
			palm.position = spots[i] + Vector3(-ab.get_center().x * scl, -ab.position.y * scl, -ab.get_center().z * scl)
			palm.rotation.y = float(i) * 1.13
			palm.scale = Vector3.ONE * scl * (0.92 + 0.07 * float(i % 3)) # PHASE3 U21 no twins
			root.add_child(palm)
			for n in palm.find_children("*", "MeshInstance3D", true, false):
				(n as MeshInstance3D).visibility_range_end = 190.0
			var col := CollisionShape3D.new()
			var shape := CylinderShape3D.new()
			shape.radius = 0.32
			shape.height = 4.0
			col.shape = shape
			col.position = spots[i] + Vector3(0, 2.0, 0)
			trunk_body.add_child(col)
			# PHASE2 (U02): canopy + fat trunk camera proxies.
			_cam_proxy(root, spots[i] + Vector3(0, 5.9, 0), 2.0)
			_cam_proxy(root, spots[i] + Vector3(0, 2.5, 0), 0.62, 5.0)
		stats["palm_instances"] = spots.size()
	# District-entry gantry over the avenue at the cross street.
	var gantry_col := Color(0.05, 0.30, 0.55)
	for px in [541.2, 558.8]:
		_cyl(root, 0.14, 0.14, 6.4, Vector3(px, 3.2, -140.0), _flat("gantry_iron", Color(0.16, 0.18, 0.22), 0.45, 0.6))
	_box(root, Vector3(18.4, 1.15, 0.22), Vector3(550, 6.15, -140.0),
		_flat("gantry_band", gantry_col, 0.42, 0.15, gantry_col, 0.35))
	_box(root, Vector3(18.4, 0.12, 0.26), Vector3(550, 5.52, -140.0),
		_flat("gantry_trim", Color(0.95, 0.78, 0.35), 0.42, 0.15, Color(0.95, 0.78, 0.35), 0.4))
	for side in [1.0, -1.0]:
		var gl := Label3D.new()
		gl.text = "FINANCIAL DISTRICT"
		gl.font_size = 160
		gl.pixel_size = 0.0052
		gl.modulate = Color(1.0, 0.94, 0.78)
		gl.outline_size = 12
		gl.outline_modulate = Color(0.04, 0.04, 0.06)
		gl.position = Vector3(550, 6.15, -140.0 + side * 0.16)
		gl.rotation.y = 0.0 if side > 0.0 else PI
		gl.visibility_range_end = 220.0
		root.add_child(gl)
	# District name banner (HUD, one top message).
	var layer := CanvasLayer.new()
	layer.name = "DistrictBannerLayer"
	layer.layer = 5
	add_child(layer)
	_district_banner = PanelContainer.new()
	_district_banner.name = "DistrictBanner"
	_district_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	# PHASE2 (U08): small top strip (was 420x52 at y54, painted
	# over HOTEL AZURE / shop sign bands).
	_district_banner.position = Vector2(-170, 14)
	_district_banner.size = Vector2(340, 40)
	_district_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.10, 0.20, 0.78)
	sb.border_color = Color(0.95, 0.78, 0.35, 0.9)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	_district_banner.add_theme_stylebox_override("panel", sb)
	var lbl := Label.new()
	lbl.name = "DistrictBannerLabel"
	lbl.text = "FINANCIAL DISTRICT"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 22)
	lbl.add_theme_color_override("font_color", Color(1.0, 0.94, 0.78))
	_district_banner.add_child(lbl)
	_district_banner.visible = false
	layer.add_child(_district_banner)
	print("[SD] district built ", stats)

func _node_aabb(n: Node) -> AABB:
	var out := AABB()
	var first := true
	var stack: Array = [n]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for c in cur.get_children():
			stack.append(c)
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			var local_ab := mi.get_aabb()
			# Node not in tree yet: use accumulated local transforms
			# via global_transform of the detached subtree root chain.
			var xf := Transform3D.IDENTITY
			var p: Node = mi
			while p != null and p != n:
				if p is Node3D:
					xf = (p as Node3D).transform * xf
				p = p.get_parent()
			var world_ab := xf * local_ab
			out = world_ab if first else out.merge(world_ab)
			first = false
	return out

func _process(delta: float) -> void:
	if _district_banner == null or _hero == null or not is_instance_valid(_hero):
		return
	var p := _hero.global_position
	# XZ only: an interior cell below the avenue is still in the
	# district, so exiting a building does not re-show the banner.
	var inside := p.x > 518.0 and p.x < 588.0 and p.z > -205.0 and p.z < -18.0
	# PHASE2 (U08): only a genuine outside->inside crossing queues
	# the banner, and at most once per 90 s. Teleport/staged
	# arrivals inside the district no longer refire it.
	_district_cooldown_t = maxf(_district_cooldown_t - delta, 0.0)
	if inside and not _district_inside and _district_cooldown_t <= 0.0:
		_district_pending = true
	_district_inside = inside
	_district_last_pos = p
	if _district_pending:
		# One top message: yield while objective/promo owns the top.
		var objective := get_tree().root.find_child("MissionObjectiveBanner", true, false) as Control
		var promo := get_tree().root.find_child("BannerPanel", true, false) as Control
		var intro_skip := get_tree().root.find_child("IntroSkipBtn", true, false) as Control
		var boot_done := true
		var parent := get_parent()
		if parent != null and parent.get("_boot_done") != null:
			boot_done = bool(parent.get("_boot_done"))
		var top_owned := not boot_done \
			or (objective != null and objective.is_visible_in_tree()) \
			or (promo != null and promo.is_visible_in_tree()) \
			or (intro_skip != null and intro_skip.is_visible_in_tree())
		if not top_owned:
			print("[SD] district banner show")
			_district_pending = false
			_district_show_t = 3.5
			_district_cooldown_t = 90.0
			_district_banner.visible = true
			_district_banner.modulate.a = 1.0
	if _district_show_t > 0.0:
		_district_show_t -= delta
		if _district_show_t < 0.6:
			_district_banner.modulate.a = clampf(_district_show_t / 0.6, 0.0, 1.0)
		if _district_show_t <= 0.0:
			_district_banner.visible = false


# ---------------------------------------------------------------- phase 3
## PHASE3 U23: ready licensed prop dressing at the filmed Harbor /
## Sahara / Port Umbra spots (whole-city dressing remains a declared
## gap). All models already credited in CREDITS.md: Poly Haven CC0
## Phase4 props, Kenney Watercraft/Graveyard CC0 kits. Visibility
## ranged so avenue residency is untouched.
func _p3_prop(parent: Node3D, path: String, pos: Vector3,
		yaw_deg: float, scl: float) -> void:
	var ps = load(path)
	if ps == null:
		print("[P3] MISSING district prop ", path)
		return
	var inst: Node3D = ps.instantiate()
	inst.name = "P3Prop_%d_%s" % [parent.get_child_count(), path.get_file().get_basename()]
	inst.position = pos
	inst.rotation_degrees.y = yaw_deg
	inst.scale = Vector3.ONE * scl
	parent.add_child(inst)
	for n in inst.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).visibility_range_end = 220.0
		(n as MeshInstance3D).cast_shadow = \
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _build_phase3_districts() -> void:
	# PHASE3 U23 fix: showcase streams out >560 m from the avenue, so
	# district props must live on the persistent scene root, not here.
	var host: Node = get_parent() # CoastalTestRoot, persistent (current_scene is null under harness)
	if host == null or host.has_node("Phase3DistrictProps"):
		return
	var root := Node3D.new()
	root.name = "Phase3DistrictProps"
	host.add_child.call_deferred(root)
	var B := "res://Assets/City/Phase4/"
	var W := "res://Assets/WatercraftKit/"
	var G := "res://Assets/GraveyardKit/"
	# Harbor (filmed spot -30,-2080): cargo corner.
	_p3_prop(root, W + "cargo-container-a.glb", Vector3(-54, 1.2, -2106), 18.0, 2.0) # PHASE15 red block shrunk/pushed to edge
	_p3_prop(root, W + "cargo-container-b.glb", Vector3(-6, 1.2, -2108), -12.0, 2.0) # PHASE15 blue block shrunk/pushed to edge
	_p3_prop(root, B + "wooden_crate_01/wooden_crate_01_1k.gltf", Vector3(-38, 1.2, -2090), 24.0, 1.6)
	_p3_prop(root, B + "wooden_crate_01/wooden_crate_01_1k.gltf", Vector3(-37.2, 1.85, -2090.4), -9.0, 1.6)
	_p3_prop(root, B + "Barrel_01/Barrel_01_1k.gltf", Vector3(-22, 1.2, -2092), 0.0, 1.3)
	_p3_prop(root, B + "Barrel_01/Barrel_01_1k.gltf", Vector3(-20.8, 1.2, -2091.2), 40.0, 1.3)
	_p3_prop(root, W + "buoy.glb", Vector3(-30, 1.2, -2094), 15.0, 2.2)
	_p3_prop(root, B + "street_lamp_01/street_lamp_01_1k.gltf", Vector3(-40, 1.2, -2086), 90.0, 1.45)
	_p3_prop(root, B + "painted_wooden_bench/painted_wooden_bench_1k.gltf", Vector3(-24, 1.2, -2087), 180.0, 1.5)
	# Sahara Desert (filmed spot -845,1520): fuel-stop dressing.
	_p3_prop(root, B + "wooden_crate_01/wooden_crate_01_1k.gltf", Vector3(-858, 0.0, 1506), 14.0, 1.6)
	_p3_prop(root, B + "Barrel_01/Barrel_01_1k.gltf", Vector3(-856.6, 0.0, 1505.2), 0.0, 1.3)
	_p3_prop(root, B + "Barrel_01/Barrel_01_1k.gltf", Vector3(-855.4, 0.0, 1506.0), 70.0, 1.3)
	_p3_prop(root, B + "plastic_crate_01/plastic_crate_01_1k.gltf", Vector3(-832, 0.0, 1508), -18.0, 2.0)
	_p3_prop(root, B + "plastic_crate_03/plastic_crate_03_1k.gltf", Vector3(-832, 0.55, 1508), 22.0, 2.0)
	_p3_prop(root, G + "rocks.glb", Vector3(-862, 0.0, 1514), 30.0, 3.0)
	_p3_prop(root, G + "trunk.glb", Vector3(-828, 0.0, 1516), -35.0, 2.6)
	_p3_prop(root, B + "painted_wooden_bench/painted_wooden_bench_1k.gltf", Vector3(-845, 0.0, 1504), 180.0, 1.5)
	_p3_prop(root, B + "street_lamp_01/street_lamp_01_1k.gltf", Vector3(-852, 0.0, 1510), 90.0, 1.45)
	# Port Umbra (filmed spot 1505,-238): dock dressing, gloom kept.
	_p3_prop(root, B + "wooden_crate_01/wooden_crate_01_1k.gltf", Vector3(1492, 1.4, -252), 18.0, 1.6)
	_p3_prop(root, B + "wooden_crate_01/wooden_crate_01_1k.gltf", Vector3(1492.8, 2.05, -252.4), -11.0, 1.6)
	_p3_prop(root, B + "Barrel_01/Barrel_01_1k.gltf", Vector3(1518, 1.4, -250), 0.0, 1.3)
	_p3_prop(root, B + "Barrel_01/Barrel_01_1k.gltf", Vector3(1519.2, 1.4, -249.2), 55.0, 1.3)
	# PHASE9 bright mint cone pine removed (grey shrubs instead)
	# PHASE9 bright mint cone pine removed (grey shrubs instead)
	_p3_prop(root, G + "rocks.glb", Vector3(1496, 1.2, -262), 65.0, 1.7) # PHASE15 rock blob shrunk/off-axis
	_p3_prop(root, G + "lightpost-single.glb", Vector3(1498, 1.4, -246), 0.0, 2.6)
	_p3_prop(root, B + "painted_wooden_bench/painted_wooden_bench_1k.gltf", Vector3(1512, 1.4, -246), 180.0, 1.5) # PHASE15 broken bench -> ready CC0 bench
	# PHASE8 whole-city dressing + district identity: more ready CC0
	# props at the same filmed spots (foreground/midground, not one
	# corner) + readable district name signs. Visibility-ranged via
	# _p3_prop, so avenue residency is untouched.
	var P8 := "res://Assets/City/Phase8/"
	# Harbor identity: cargo + coffee cart + signs/lamps/planters.
	_p3_prop(root, B + "CoffeeCart_01/CoffeeCart_01_1k.gltf", Vector3(-16, 1.2, -2092), -160.0, 1.4)
	_p3_prop(root, B + "standing_chalkboard_01/standing_chalkboard_01_1k.gltf", Vector3(-22, 1.2, -2089), 180.0, 1.5)
	_p3_prop(root, B + "planter_box_01/planter_box_01_1k.gltf", Vector3(-44, 1.2, -2090), 0.0, 1.7)
	_p3_prop(root, B + "planter_box_01/planter_box_01_1k.gltf", Vector3(-6, 1.2, -2090), 0.0, 1.7)
	_p3_prop(root, B + "metal_trash_can/metal_trash_can_1k.gltf", Vector3(-36, 1.2, -2088), 0.0, 1.3)
	_p3_prop(root, B + "utility_box_01/utility_box_01_1k.gltf", Vector3(-52, 1.2, -2084), 90.0, 1.4)
	_p3_prop(root, B + "street_lamp_01/street_lamp_01_1k.gltf", Vector3(-12, 1.2, -2088), -90.0, 1.45)
	_p3_prop(root, B + "wooden_crate_01/wooden_crate_01_1k.gltf", Vector3(-58, 1.2, -2096), -14.0, 1.8)
	_p3_prop(root, B + "Barrel_01/Barrel_01_1k.gltf", Vector3(-4, 1.2, -2090), 20.0, 1.3)
	_p8_district_sign(root, "HARBOR", Vector3(-24, 7.8, -2108), Color(0.16, 0.34, 0.44)) # PHASE12 not giant white-on-sky in face
	# Sahara identity: fuel-stop furniture + shade/planters/sign.
	_p3_prop(root, B + "CoffeeCart_01/CoffeeCart_01_1k.gltf", Vector3(-838, 0.0, 1512), 150.0, 1.4)
	_p3_prop(root, B + "standing_chalkboard_01/standing_chalkboard_01_1k.gltf", Vector3(-852, 0.0, 1514), 180.0, 1.5)
	_p3_prop(root, B + "planter_box_01/planter_box_01_1k.gltf", Vector3(-862, 0.0, 1524), 20.0, 1.7)
	_p3_prop(root, B + "planter_box_01/planter_box_01_1k.gltf", Vector3(-828, 0.0, 1526), -15.0, 1.7)
	_p3_prop(root, B + "metal_trash_can/metal_trash_can_1k.gltf", Vector3(-844, 0.0, 1508), 0.0, 1.3)
	_p3_prop(root, B + "utility_box_01/utility_box_01_1k.gltf", Vector3(-866, 0.0, 1512), 90.0, 1.4)
	_p3_prop(root, B + "street_lamp_01/street_lamp_01_1k.gltf", Vector3(-834, 0.0, 1518), -90.0, 1.45)
	_p3_prop(root, B + "wooden_crate_01/wooden_crate_01_1k.gltf", Vector3(-820, 0.0, 1510), 30.0, 1.7)
	_p8_district_sign(root, "SAHARA", Vector3(-845, 4.6, 1502), Color(0.62, 0.40, 0.16))
	# Port Umbra identity: dock furniture, gloom kept, name readable.
	_p3_prop(root, B + "standing_chalkboard_01/standing_chalkboard_01_1k.gltf", Vector3(1496, 1.4, -242), 180.0, 1.5)
	_p3_prop(root, B + "planter_box_01/planter_box_01_1k.gltf", Vector3(1486, 1.4, -244), 0.0, 1.7)
	_p3_prop(root, B + "planter_box_01/planter_box_01_1k.gltf", Vector3(1526, 1.4, -244), 0.0, 1.7)
	_p3_prop(root, B + "metal_trash_can/metal_trash_can_1k.gltf", Vector3(1516, 1.4, -242), 0.0, 1.3)
	_p3_prop(root, B + "utility_box_01/utility_box_01_1k.gltf", Vector3(1532, 1.4, -252), -90.0, 1.4)
	_p3_prop(root, B + "street_lamp_01/street_lamp_01_1k.gltf", Vector3(1490, 1.4, -238), 90.0, 1.45)
	_p3_prop(root, B + "wooden_crate_01/wooden_crate_01_1k.gltf", Vector3(1536, 1.4, -258), 12.0, 1.7)
	_p3_prop(root, B + "Barrel_01/Barrel_01_1k.gltf", Vector3(1478, 1.4, -250), 0.0, 1.3)
	_p8_district_sign(root, "PORT UMBRA", Vector3(1532, 7.6, -264), Color(0.24, 0.30, 0.38)) # PHASE14 clear of pole/rock, depth-tested letters
	# Umbra Hotel lobby: ready CC0 furniture (was overturned blocks).
	_p3_prop(root, B + "sofa_02/sofa_02_1k.gltf", Vector3(1769, 1.4, -328), 90.0, 1.15)
	_p3_prop(root, P8 + "modern_coffee_table_01/modern_coffee_table_01_1k.gltf", Vector3(1772.5, 1.4, -328), 90.0, 1.0)
	_p3_prop(root, P8 + "modern_arm_chair_01/modern_arm_chair_01_1k.gltf", Vector3(1775.5, 1.4, -325.5), -120.0, 1.0)
	_p3_prop(root, P8 + "modern_arm_chair_01/modern_arm_chair_01_1k.gltf", Vector3(1775.5, 1.4, -330.5), -60.0, 1.0)
	_p3_prop(root, P8 + "side_table_01/side_table_01_1k.gltf", Vector3(1769, 1.4, -324.5), 0.0, 1.2)
	_p3_prop(root, B + "potted_plant_04/potted_plant_04_1k.gltf", Vector3(1764, 1.4, -322), 0.0, 2.4)
	_p3_prop(root, B + "planter_box_01/planter_box_01_1k.gltf", Vector3(1772, 1.4, -314), 0.0, 1.7)
	_p3_prop(root, B + "planter_box_01/planter_box_01_1k.gltf", Vector3(1788, 1.4, -314), 0.0, 1.7)
	print("[P8] district dressing built ", root.get_child_count())

func _p8_district_sign(parent: Node3D, text: String, pos: Vector3, col: Color) -> void:
	var l := Label3D.new()
	l.name = "P8DistrictSign_" + text.replace(" ", "_")
	l.text = text
	l.font_size = 128
	l.pixel_size = 0.017 # PHASE12 district sign scale
	l.modulate = Color(0.98, 0.94, 0.82)
	l.outline_size = 16
	l.outline_modulate = col
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = false # PHASE14 district sign occludes with world
	l.render_priority = 0
	l.position = pos
	l.visibility_range_end = 220.0
	parent.add_child(l)

# ---------------------------------------------------------------- phase 9
## PHASE9 nature: ready CC0 Poly Haven shrub/quiver/mountainside
## (Assets/Nature/Phase9, credited) + already-credited CC-BY coconut
## palms lining Harbor/Sahara, shrubs breaking avenue hedge boxes,
## grass patches, far mountainside horizon dressing. Persistent host,
## visibility-ranged, shadows off (draw/memory guard).
func _p9_prop(parent: Node3D, path: String, pos: Vector3,
		yaw_deg: float, target_h: float, vis: float = 240.0) -> void:
	var ps = load(path)
	if ps == null:
		print("[P9] MISSING nature prop ", path)
		return
	var proto: Node3D = ps.instantiate()
	var ab := _node_aabb(proto)
	proto.queue_free()
	var scl := target_h / maxf(ab.size.y, 0.01)
	var inst: Node3D = ps.instantiate()
	inst.name = "P9Prop_%d_%s" % [parent.get_child_count(),
		path.get_file().get_basename()]
	inst.position = pos + Vector3(-ab.get_center().x * scl,
		-ab.position.y * scl, -ab.get_center().z * scl)
	inst.rotation_degrees.y = yaw_deg
	inst.scale = Vector3.ONE * scl
	parent.add_child(inst)
	for n in inst.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).visibility_range_end = vis
		(n as MeshInstance3D).cast_shadow = \
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _p9_palm(parent: Node3D, pos: Vector3, yaw_deg: float,
		height: float) -> void:
	var ps: PackedScene = load(
		"res://Assets/CityV2_Rehab/Optimized/coconut_palm_opt.scn")
	if ps == null:
		return
	var proto := ps.instantiate() as Node3D
	var ab := _node_aabb(proto)
	proto.queue_free()
	var scl := height / maxf(ab.size.y, 0.01)
	var palm := ps.instantiate() as Node3D
	palm.name = "P9Palm_%d" % parent.get_child_count()
	palm.position = pos + Vector3(-ab.get_center().x * scl,
		-ab.position.y * scl, -ab.get_center().z * scl)
	palm.rotation_degrees.y = yaw_deg
	palm.scale = Vector3.ONE * scl
	parent.add_child(palm)
	for n in palm.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).visibility_range_end = 300.0
		(n as MeshInstance3D).cast_shadow = \
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _build_phase9_nature() -> void:
	var host: Node = get_parent()
	if host == null or host.has_node("Phase9NatureProps"):
		return
	var root := Node3D.new()
	root.name = "Phase9NatureProps"
	host.add_child.call_deferred(root)
	var N := "res://Assets/Nature/Phase9/"
	var shrub := N + "shrub_02/shrub_02_1k.gltf"
	var quiver := N + "quiver_tree_01/quiver_tree_01_1k.gltf"
	var mount := N + "mountainside/mountainside_1k.gltf"
	# Avenue: ready shrubs on hedge line + planter shrubs
	# (breaks the hedge-box read; door/sightlines untouched).
	for i in range(6):
		var z := -158.0 + float(i) * 13.0
		_p9_prop(root, shrub, Vector3(540.6, 0.55, z), float(i) * 57.0, 1.5)
		_p9_prop(root, shrub, Vector3(559.4, 0.55, z - 6.0),
			float(i) * 71.0, 1.4)
	# Harbor Island: palms lining loop/landing, shrubs lawn.
	for i in range(7):
		_p9_palm(root, Vector3(-118.0 + float(i) * 22.0, 1.5, -2062.0),
			float(i) * 49.0, 8.2 + 0.5 * float(i % 3))
	for i in range(5):
		_p9_palm(root, Vector3(-62.0 + float(i) * 4.0, 1.5,
			-2118.0 - float(i) * 18.0), float(i) * 83.0, 7.8)
	for i in range(8):
		_p9_prop(root, shrub, Vector3(-72.0 + float(i) * 13.0, 1.5,
			-2096.0 + float(i % 3) * 7.0), float(i) * 61.0, 1.7)
	# Sahara: palms at fuel stop, quiver trees, shrubs scrub,
	# far mountainside east backdrop (horizon depth).
	for i in range(4):
		_p9_palm(root, Vector3(-872.0 + float(i) * 18.0, 0.0, 1492.0),
			float(i) * 67.0, 7.6 + 0.4 * float(i % 2))
	_p9_prop(root, quiver, Vector3(-884, 0, 1548), 24.0, 6.5, 420.0)
	_p9_prop(root, quiver, Vector3(-806, 0, 1562), 141.0, 5.6, 420.0)
	_p9_prop(root, quiver, Vector3(-892, 0, 1478), 260.0, 5.0, 420.0)
	for i in range(6):
		_p9_prop(root, shrub, Vector3(-878.0 + float(i) * 14.0, 0.0,
			1536.0 + float(i % 2) * 9.0), float(i) * 53.0, 1.5)
	_p9_prop(root, mount, Vector3(-330, -4, 1660), -72.0, 78.0, 1500.0)
	_p9_prop(root, mount, Vector3(-1180, -4, 1740), 38.0, 92.0, 1500.0)
	# Harbor sea horizon: distant mountainside across the water NW.
	_p9_prop(root, mount, Vector3(-760, -6, -2520), 115.0, 84.0, 1600.0)
	# Port Umbra: grey shrubs (gloom kept), no bright cones.
	for i in range(6):
		_p9_prop(root, shrub, Vector3(1476.0 + float(i) * 15.0, 1.4,
			-232.0 - float(i % 2) * 8.0), float(i) * 47.0, 1.6)
	print("[P9] nature built ", root.get_child_count())

# ---------------------------------------------------------------- phase 12
## PHASE12 density/coherence: continuous street lining on the avenue
## route + Harbor promenade + Port dock (one district route each),
## ready licensed props (Poly Haven CC0 Phase12 street_lamp_02 /
## cardboard_box_01 / trashbag + already-credited Phase4 set) plus
## MultiMesh wall/bollard/banner-pole/flag lining (one draw each,
## funded by the interior LOD tightening above). Persistent host,
## visibility-ranged, shadows off. Doors/carriageways kept clear.
func _p12_prop(parent: Node3D, path: String, pos: Vector3,
		yaw_deg: float, scl: float) -> void:
	var ps = load(path)
	if ps == null:
		print("[P12] MISSING density prop ", path)
		return
	var inst: Node3D = ps.instantiate()
	inst.name = "P12Prop_%d_%s" % [parent.get_child_count(),
		path.get_file().get_basename()]
	inst.position = pos
	inst.rotation_degrees.y = yaw_deg
	inst.scale = Vector3.ONE * scl
	parent.add_child(inst)
	for n in inst.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).visibility_range_end = 210.0
		(n as MeshInstance3D).cast_shadow = \
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _build_phase12_density() -> void:
	var host: Node = get_parent()
	if host == null or host.has_node("Phase12DensityProps"):
		return
	var root := Node3D.new()
	root.name = "Phase12DensityProps"
	host.add_child.call_deferred(root)
	var B := "res://Assets/City/Phase4/"
	var P := "res://Assets/City/Phase12/"
	var lamp := P + "street_lamp_02/street_lamp_02_1k.gltf"
	var card := P + "cardboard_box_01/cardboard_box_01_1k.gltf"
	var bag := P + "trashbag/trashbag_1k.gltf"
	# Harbor promenade: alternating ready furniture both edges.
	for i in range(13):
		var x := -96.0 + float(i) * 12.5
		match i % 4:
			0: _p12_prop(root, lamp, Vector3(x, 1.2, -2094.5), 180.0, 1.25)
			1:
				_p12_prop(root, B + "planter_box_01/planter_box_01_1k.gltf", Vector3(x, 1.2, -2094.0), 0.0, 1.7)
				_p12_prop(root, B + "fern_02/fern_02_1k.gltf", Vector3(x, 1.7, -2094.0), x, 1.5)
			2: _p12_prop(root, B + "painted_wooden_bench/painted_wooden_bench_1k.gltf", Vector3(x, 1.2, -2088.5), 180.0, 1.5)
			3:
				_p12_prop(root, card, Vector3(x, 1.2, -2095.0), float(i) * 37.0, 1.6)
				_p12_prop(root, bag, Vector3(x + 1.1, 1.2, -2094.6), float(i) * 61.0, 1.4)
		if i % 3 == 2:
			_p12_prop(root, B + "metal_trash_can/metal_trash_can_1k.gltf", Vector3(x + 3.0, 1.2, -2088.8), 0.0, 1.2)
	# Port dock route: lamps/crates/barrels/clutter, gloom kept.
	for i in range(14):
		var x := 1436.0 + float(i) * 13.0
		match i % 4:
			0: _p12_prop(root, lamp, Vector3(x, 1.4, -252.5), 180.0, 1.25)
			1:
				_p12_prop(root, B + "wooden_crate_01/wooden_crate_01_1k.gltf", Vector3(x, 1.4, -253.0), float(i) * 23.0, 1.6)
				_p12_prop(root, card, Vector3(x + 1.3, 1.4, -252.4), float(i) * 41.0, 1.5)
			2: _p12_prop(root, B + "Barrel_01/Barrel_01_1k.gltf", Vector3(x, 1.4, -240.5), 0.0, 1.3)
			3:
				_p12_prop(root, bag, Vector3(x, 1.4, -252.8), float(i) * 53.0, 1.4)
				_p12_prop(root, B + "metal_trash_can/metal_trash_can_1k.gltf", Vector3(x + 1.2, 1.4, -252.2), 0.0, 1.2)
	# Avenue route gaps (west hotel side + east side, doors clear):
	# clutter clusters at shopfront bases, not in the walk line.
	for z in [-84.0, -98.0, -134.0, -150.0]:
		_p12_prop(root, card, Vector3(536.4, 0.12, z), z, 1.5)
		_p12_prop(root, bag, Vector3(536.2, 0.12, z + 1.2), z * 2.0, 1.3)
	for z in [-90.0, -118.0, -144.0]:
		_p12_prop(root, lamp, Vector3(563.6, 0.12, z), -90.0, 1.2)
		_p12_prop(root, card, Vector3(563.8, 0.12, z + 4.0), z, 1.4)
	# MultiMesh lining: low walls, bollards, banner poles + flags.
	var walls: Array = []; var boll: Array = []
	var poles: Array = []; var flags: Array = []; var flag_col: Array = []
	var flag_palette := [Color(0.62, 0.20, 0.12), Color(0.14, 0.38, 0.36),
		Color(0.78, 0.48, 0.14), Color(0.16, 0.28, 0.48)]
	for i in range(26): # Harbor wall + bollards, promenade north edge
		var x := -100.0 + float(i) * 6.2
		walls.append(_xf(Vector3(x, 1.62, -2097.5), Vector3(6.0, 0.85, 0.45)))
		boll.append(_xf(Vector3(x + 3.0, 1.62, -2086.8), Vector3(0.22, 0.85, 0.22)))
	for i in range(9): # Harbor banner poles/flags
		var x := -92.0 + float(i) * 18.0
		poles.append(_xf(Vector3(x, 4.4, -2096.2), Vector3(0.14, 6.4, 0.14)))
		flags.append(_xf(Vector3(x + 0.55, 6.55, -2096.2), Vector3(1.05, 1.7, 0.05)))
		flag_col.append(flag_palette[i % 4])
	for i in range(30): # Port wall + bollards, dock edge
		var x := 1430.0 + float(i) * 6.2
		walls.append(_xf(Vector3(x, 1.82, -255.5), Vector3(6.0, 0.85, 0.45)))
		boll.append(_xf(Vector3(x + 3.0, 1.82, -243.5), Vector3(0.22, 0.85, 0.22)))
	for i in range(10): # Port banner poles, muted flags
		var x := 1442.0 + float(i) * 18.0
		poles.append(_xf(Vector3(x, 4.6, -254.2), Vector3(0.14, 6.4, 0.14)))
		flags.append(_xf(Vector3(x + 0.55, 6.75, -254.2), Vector3(1.05, 1.7, 0.05)))
		flag_col.append(flag_palette[i % 4].darkened(0.35))
	var lining := walls.size() + boll.size() + poles.size() + flags.size()
	_batch(root, "box", _pbr("stone", 3.0, 0.9, Color(1.05, 0.95, 0.82)), walls, false, 0.0)
	_batch(root, "cyl", _flat("p12boll", Color(0.16, 0.18, 0.22), 0.45, 0.6), boll, false, 0.0)
	_batch(root, "cyl", _flat("p12pole", Color(0.20, 0.22, 0.26), 0.45, 0.6), poles, false, 0.0)
	var flag_m := _pbr("16_fabric", 1.0, 0.9, Color.WHITE)
	flag_m.vertex_color_use_as_albedo = true
	_batch(root, "box", flag_m, flags, false, 0.0, flag_col)
	for n in root.find_children("*", "MultiMeshInstance3D", true, false):
		# PHASE12 world-space instances far from origin: without a
		# custom AABB the whole lining batch is frustum-culled.
		(n as MultiMeshInstance3D).custom_aabb = AABB(
			Vector3(-320, -10, -2750), Vector3(2100, 40, 5200))
	root.set_meta("lining_instances", lining) # PHASE12 vis=0: range cull used AABB centre, lining vanished
	print("[P12] density built props=", root.get_child_count(),
		" lining_instances=", lining)

# ---------------------------------------------------------------- phase 13
## PHASE13 buildings/fleet: ready Poly Haven CC0 modular apartment
## facade bays (subset+simplified, Assets/City/Phase13, credited)
## instanced as MultiMesh skin over the avenue podium upper floors
## (was flat textured slab + box windows), plus ready fire escape /
## exterior aircon / rollershutter / covered car. One MultiMesh draw
## per module type; visibility 260 m; shadows off (memory guard).
func _p13_prop(parent: Node3D, path: String, pos: Vector3,
		yaw_deg: float, scl: Vector3, nm: String) -> Node3D:
	var ps = load(path)
	if ps == null:
		print("[P13] MISSING prop ", path)
		return null
	var inst: Node3D = ps.instantiate()
	inst.name = nm
	inst.position = pos
	inst.rotation_degrees.y = yaw_deg
	inst.scale = scl
	parent.add_child(inst)
	for n in inst.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).visibility_range_end = 240.0
		(n as MeshInstance3D).cast_shadow = \
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return inst

func _build_phase13() -> void:
	var root := Node3D.new()
	root.name = "Phase13BuildingsFleet"
	add_child(root)
	var P := "res://Assets/City/Phase13/"
	# --- facade bay MultiMesh skin ---
	var ps = load(P + "facade_bays/facade_bays.gltf")
	if ps == null:
		print("[P13] MISSING facade_bays")
		return
	var proto: Node3D = ps.instantiate()
	var meshes := {}
	for n in proto.find_children("*", "MeshInstance3D", true, false):
		meshes[n.name] = (n as MeshInstance3D).mesh
	var walls := ["wall_window_centered_large_01",
		"wall_window_centered_double_01", "wall_window_offset_small_01"]
	var wins := ["window_centered_large_01",
		"window_centered_double_01", "window_offset_small_01"]
	var buckets := {}
	var seg_z := [-192.0, -134.0, -92.0, -34.0]
	var sx := 1.354 # 4.06 m bay, 6 cols per 26 m segment
	var sy := 0.95
	var bay_n := 0
	for side_i in 2:
		var sgn := -1.0 if side_i == 0 else 1.0
		var dir := -sgn
		var front := 550.0 + sgn * 15.0 + dir * 0.20
		var plane_x := front + dir * 0.32
		for seg_i in seg_z.size():
			var z0: float = seg_z[seg_i]
			for col in 6:
				var bay_z0 := z0 + 0.8 + float(col) * 3.0 * sx
				for fl in 3:
					var v := (col + fl * 2 + side_i + seg_i) % 3
					var y := 5.5 + float(fl) * 3.2
					# local X[-3,0] along street, local -Z outward
					var basis := Basis(
						Vector3(0, 0, sx if side_i == 0 else -sx),
						Vector3(0, sy, 0),
						Vector3(-dir, 0, 0))
					var oz := bay_z0 + 3.0 * sx if side_i == 0 else bay_z0
					var xf := Transform3D(basis, Vector3(plane_x, y, oz))
					for key in [walls[v], wins[v]]:
						if not buckets.has(key):
							buckets[key] = []
						buckets[key].append(xf)
					bay_n += 1
				# cornice strip over each bay column
				var cb := Basis(
					Vector3(0, 0, sx if side_i == 0 else -sx),
					Vector3(0, 1.6, 0), Vector3(-dir * 2.2, 0, 0))
				var coz := bay_z0 + 3.0 * sx if side_i == 0 else bay_z0
				var ck := "cornice_standard_standard_01"
				if not buckets.has(ck):
					buckets[ck] = []
				buckets[ck].append(Transform3D(cb,
					Vector3(plane_x, 14.62, coz)))
	var mm_n := 0
	var inst_n := 0
	for key in buckets.keys():
		if not meshes.has(key):
			print("[P13] facade mesh missing ", key)
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = meshes[key]
		mm.instance_count = buckets[key].size()
		for i in buckets[key].size():
			mm.set_instance_transform(i, buckets[key][i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "P13Facade_" + key
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 260.0
		mmi.custom_aabb = AABB(Vector3(500, 0, -230),
			Vector3(100, 30, 260))
		root.add_child(mmi)
		mm_n += 1
		inst_n += buckets[key].size()
	proto.queue_free()
	# --- fire escapes (ready modules, original part offsets) ---
	var fire_off := {
		"modular_fire_escape_platform_middle": Vector3(-0.08, 4.05, 0.08),
		"modular_fire_escape_stairs": Vector3(0.05, 1.51, 0.38),
		"modular_fire_escape_platform_railing": Vector3(-0.15, 5.91, 0.11),
		"modular_fire_escape_railing_middle": Vector3(-0.01, 5.76, 0.33)}
	for spec in [[534.1, -118.0, 90.0], [565.9, -96.0, -90.0],
			[534.1, -52.0, 90.0]]:
		var fe := _p13_prop(root, P + "fire_escape/fire_escape.gltf",
			Vector3(spec[0], 1.6, spec[1]), spec[2],
			Vector3.ONE * 0.92, "P13FireEscape")
		if fe:
			for n in fe.find_children("*", "MeshInstance3D", true, false):
				if fire_off.has(n.name):
					(n as Node3D).position = fire_off[n.name]
	# --- exterior aircon units under upper windows ---
	var ac_n := 0
	for side_i in 2:
		var sgn := -1.0 if side_i == 0 else 1.0
		var dir := -sgn
		var front := 550.0 + sgn * 15.0 + dir * 0.20
		for z in [-126.0, -104.0, -82.0, -60.0]:
			for y in [7.0, 10.2]:
				if (int(z) + int(y)) % 3 == 0:
					continue
				_p13_prop(root, P + "aircon_unit/aircon_unit.gltf",
					Vector3(front + dir * 0.78, y, z + float(side_i) * 5.0),
					90.0 if side_i == 0 else -90.0,
					Vector3.ONE * 1.15, "P13Aircon")
				ac_n += 1
	# --- rollershutters at segment-end ground bays ---
	for spec in [[535.9, -190.5, 90.0], [564.1, -132.5, -90.0],
			[535.9, -90.5, 90.0], [564.1, -32.5, -90.0]]:
		_p13_prop(root, P + "rollershutter/rollershutter.gltf",
			Vector3(spec[0], 0.05, spec[1]), spec[2],
			Vector3(2.2, 1.35, 1.0), "P13Shutter")
	# --- covered cars (ready CC0, static parked, collision) ---
	for spec in [[543.2, -150.0, 180.0], [556.9, -62.0, 0.0]]:
		var cc := _p13_prop(root, P + "covered_car/covered_car_1k.gltf",
			Vector3(spec[0], 0.02, spec[1]), spec[2],
			Vector3.ONE, "P13CoveredCar")
		if cc:
			var body := StaticBody3D.new()
			body.name = "P13CoveredCarBody"
			body.position = Vector3(spec[0], 0.7, spec[1])
			body.rotation_degrees.y = spec[2]
			var col := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = Vector3(1.85, 1.4, 4.45)
			col.shape = bs
			body.add_child(col)
			root.add_child(body)
	stats["p13_facade_bays"] = bay_n
	stats["p13_facade_mm"] = mm_n
	stats["p13_facade_inst"] = inst_n
	print("[P13] buildings/fleet built bays=", bay_n, " mm=", mm_n,
		" inst=", inst_n, " aircon=", ac_n)

# ---------------------------------------------------------------- phase 14
## PHASE14 districts/interiors/shops: extend the Phase13 ready CC0
## facade-bay MultiMesh skin (same meshes/textures, no new facade
## residency) to Harbor hotel/cafe/villas, Port Umbra street blocks/
## cafe/hotel/warehouse, Sahara shop/motel and the downtown E-W
## cross-street upper floors (toy blocks were the worst gap).
## Ready Poly Haven CC0 shelves (Assets/City/Phase14, credited) in
## avenue vitrines + Sahara shop + Umbra warehouse/hotel interiors.
## Hedge boxes shrunk under ready shrub_02 clump MultiMesh; ready
## palms/shrubs + pavement aprons give district ground coherence.
## Persistent host, per-district roots, visibility-ranged, shadows
## off. Doors kept clear (centre ground bay skipped where a door
## faces the skinned wall).
func _p14_face(buckets: Dictionary, centre: Vector3, normal: Vector3,
		width: float, floors: int, base_y: float, seed_v: int,
		skip_centre_ground: bool = false) -> int:
	var walls := ["wall_window_centered_large_01",
		"wall_window_centered_double_01", "wall_window_offset_small_01"]
	var wins := ["window_centered_large_01",
		"window_centered_double_01", "window_offset_small_01"]
	var along := Vector3(-normal.z, 0, normal.x)
	var cols := maxi(2, int(round(width / 4.1)))
	var bay_w := width / float(cols)
	var sx := bay_w / 3.0
	var n := 0
	for col in cols:
		var off := -width * 0.5 + (float(col) + 0.5) * bay_w
		for fl in floors:
			if skip_centre_ground and fl == 0 \
					and col == cols / 2:
				continue
			var v := (col + fl * 2 + seed_v) % 3
			var basis := Basis(along * sx, Vector3(0, 0.95, 0),
				-normal)
			var origin := centre + along * (off + bay_w * 0.5) \
				+ normal * 0.20
			origin.y = base_y + float(fl) * 3.2
			for key in [walls[v], wins[v]]:
				if not buckets.has(key):
					buckets[key] = []
				buckets[key].append(Transform3D(basis, origin))
			n += 1
		var cb := Basis(along * sx, Vector3(0, 1.6, 0),
			-normal * 2.2)
		var corigin := centre + along * (off + bay_w * 0.5) \
			+ normal * 0.20
		corigin.y = base_y + float(floors) * 3.2 - 0.48
		var ck := "cornice_standard_standard_01"
		if not buckets.has(ck):
			buckets[ck] = []
		buckets[ck].append(Transform3D(cb, corigin))
	return n

func _p14_flush(parent: Node3D, buckets: Dictionary,
		meshes: Dictionary, aabb: AABB, vis: float) -> int:
	var inst_n := 0
	for key in buckets.keys():
		if not meshes.has(key):
			print("[P14] facade mesh missing ", key)
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = meshes[key]
		mm.instance_count = buckets[key].size()
		for i in buckets[key].size():
			mm.set_instance_transform(i, buckets[key][i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "P14Facade_" + key
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = vis
		mmi.custom_aabb = aabb
		parent.add_child(mmi)
		inst_n += buckets[key].size()
	return inst_n

func _p14_prop(parent: Node3D, path: String, pos: Vector3,
		yaw_deg: float, target_h: float, nm: String,
		vis: float = 200.0) -> void:
	var ps = load(path)
	if ps == null:
		print("[P14] MISSING prop ", path)
		return
	var proto: Node3D = ps.instantiate()
	var ab := _node_aabb(proto)
	proto.queue_free()
	var scl := target_h / maxf(ab.size.y, 0.01)
	var inst: Node3D = ps.instantiate()
	inst.name = nm
	inst.position = pos
	inst.rotation_degrees.y = yaw_deg
	inst.scale = Vector3.ONE * scl
	parent.add_child(inst)
	# recentre on the rotated footprint centre, base on pos.y
	var ab2 := _node_aabb(inst)
	inst.position += Vector3(pos.x - ab2.get_center().x,
		pos.y - ab2.position.y, pos.z - ab2.get_center().z)
	for n in inst.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).visibility_range_end = vis
		(n as MeshInstance3D).cast_shadow = \
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _build_phase14() -> void:
	var host: Node = get_parent()
	if host == null or host.has_node("Phase14Districts"):
		return
	var root := Node3D.new()
	root.name = "Phase14Districts"
	host.add_child.call_deferred(root)
	var P := "res://Assets/City/Phase13/"
	var S := "res://Assets/City/Phase14/"
	var B := "res://Assets/City/Phase4/"
	var ps = load(P + "facade_bays/facade_bays.gltf")
	if ps == null:
		print("[P14] MISSING facade_bays")
		return
	var proto: Node3D = ps.instantiate()
	var meshes := {}
	for n in proto.find_children("*", "MeshInstance3D", true, false):
		meshes[n.name] = (n as MeshInstance3D).mesh
	proto.queue_free()
	var total_bays := 0
	var total_inst := 0
	# ---- Harbor: hotel west+south, cafe east, villas south ----
	var harbor := Node3D.new(); harbor.name = "P14Harbor"
	root.add_child(harbor)
	var hb := {}
	total_bays += _p14_face(hb, Vector3(-7, 0, -2180),
		Vector3(-1, 0, 0), 52.0, 4, 1.7, 0)
	total_bays += _p14_face(hb, Vector3(8, 0, -2154),
		Vector3(0, 0, 1), 30.0, 4, 1.7, 1)
	total_bays += _p14_face(hb, Vector3(-128, 0, -2180),
		Vector3(1, 0, 0), 26.0, 2, 1.7, 2)
	for i in 3:
		total_bays += _p14_face(hb,
			Vector3(-95.0 + float(i) * 55.0, 0, -2219),
			Vector3(0, 0, 1), 24.0, 2, 1.7, i, true)
	total_inst += _p14_flush(harbor, hb, meshes,
		AABB(Vector3(-170, 0, -2260), Vector3(220, 30, 180)), 460.0)
	# ---- Port Umbra: street blocks south, cafe, hotel, warehouse
	var port := Node3D.new(); port.name = "P14Port"
	root.add_child(port)
	var pb := {}
	var port_specs := [
		[1565, -179, 28, 3], [1705, -179, 32, 3],
		[1865, -184, 28, 2], [2015, -179, 26, 3],
		[1565, -318, 30, 3], [1700, -318, 30, 2],
		[1865, -324, 30, 4], [2015, -320, 24, 2],
		[1695, -291, 26, 2]]
	for si in port_specs.size():
		var sp: Array = port_specs[si]
		total_bays += _p14_face(pb,
			Vector3(float(sp[0]), 0, float(sp[1])),
			Vector3(0, 0, 1), float(sp[2]), int(sp[3]), 1.6, si, true)
	total_bays += _p14_face(pb, Vector3(1780, 0, -317),
		Vector3(0, 0, 1), 42.0, 3, 4.8, 2)
	total_bays += _p14_face(pb, Vector3(1913, 0, -95),
		Vector3(-1, 0, 0), 30.0, 2, 4.8, 1)
	total_inst += _p14_flush(port, pb, meshes,
		AABB(Vector3(1420, 0, -480), Vector3(680, 34, 460)), 620.0)
	# ---- Sahara: shop N/S/W walls, motel upper floor ----
	var sahara := Node3D.new(); sahara.name = "P14Sahara"
	root.add_child(sahara)
	var sb := {}
	total_bays += _p14_face(sb, Vector3(-908, 0, 1501),
		Vector3(0, 0, -1), 16.0, 2, 0.2, 0)
	total_bays += _p14_face(sb, Vector3(-908, 0, 1539),
		Vector3(0, 0, 1), 16.0, 2, 0.2, 1)
	total_bays += _p14_face(sb, Vector3(-915.5, 0, 1520),
		Vector3(-1, 0, 0), 38.0, 2, 0.2, 2)
	total_bays += _p14_face(sb, Vector3(-606.5, 0, 2180),
		Vector3(-1, 0, 0), 68.0, 1, 3.6, 1)
	total_inst += _p14_flush(sahara, sb, meshes,
		AABB(Vector3(-960, 0, 1440), Vector3(430, 24, 820)), 900.0)
	# ---- Downtown E-W cross street upper floors (x<=586) ----
	var down := Node3D.new(); down.name = "P14Downtown"
	root.add_child(down)
	var db := {}
	total_bays += _p14_face(db, Vector3(548, 0, -189.2),
		Vector3(0, 0, 1), 76.0, 2, 4.6, 0)
	total_bays += _p14_face(db, Vector3(548, 0, -162.8),
		Vector3(0, 0, -1), 76.0, 2, 4.6, 2)
	total_inst += _p14_flush(down, db, meshes,
		AABB(Vector3(495, 0, -205), Vector3(110, 24, 60)), 300.0)
	# ---- ready shelves: avenue vitrines ----
	var painted := S + "painted_wooden_shelves/painted_wooden_shelves_1k.gltf"
	var display := S + "wooden_display_shelves_01/wooden_display_shelves_01_1k.gltf"
	var steel := S + "steel_frame_shelves_01/steel_frame_shelves_01_1k.gltf"
	var shelf_n := 0
	for side_i in 2:
		var sgn := -1.0 if side_i == 0 else 1.0
		var dir := -sgn
		var front := 550.0 + sgn * 15.0 + dir * 0.20
		for seg_i in 4:
			var z0: float = [-192.0, -134.0, -92.0, -34.0][seg_i]
			for i in 4:
				if side_i == 0 and seg_i == 1 and i == 2:
					continue # Hotel Azure door bay
				var bz := z0 + 3.25 + float(i) * 6.5
				_p14_prop(down, painted,
					Vector3(front + dir * 0.34, 0.55, bz + 1.95),
					90.0 if side_i == 0 else -90.0, 2.3,
					"P14ShelfAvenue", 150.0)
				shelf_n += 1
	for side_i in 2:
		var north := side_i == 0
		var zf := -189.0 if north else -163.0
		var dir := 1.0 if north else -1.0
		for i in range(0, 16, 2):
			var x := 508.0 + float(i) * 7.2
			_p14_prop(down, display,
				Vector3(x + 5.9, 0.45, zf + dir * 0.34),
				0.0 if north else 180.0, 2.2,
				"P14ShelfCross", 150.0)
			shelf_n += 1
	# ---- ready shelves: Sahara shop / Umbra warehouse+hotel ----
	for r in 3:
		for k in 2:
			_p14_prop(sahara, steel,
				Vector3(-912.5 + float(r) * 3.4, 0.2,
					1509.0 + float(k) * 11.0),
				90.0, 2.6, "P14ShelfSahara", 160.0)
			shelf_n += 1
	_p14_prop(sahara, painted, Vector3(-902, 0.2, 1534),
		-90.0, 2.4, "P14ShelfSahara", 160.0)
	_p14_prop(sahara, display, Vector3(-902, 0.2, 1506),
		-90.0, 2.2, "P14ShelfSahara", 160.0)
	shelf_n += 2
	for i in 4:
		_p14_prop(port, steel,
			Vector3(1923.0 + float(i) * 8.0, 1.4, -104.0),
			0.0, 3.4, "P14ShelfWarehouse", 200.0)
		shelf_n += 1
	for i in 3:
		_p14_prop(port, painted,
			Vector3(1768.0 + float(i) * 12.0, 1.4, -340.0),
			0.0, 2.6, "P14ShelfHotel", 200.0)
		shelf_n += 1
	# ---- ground coherence: pavement aprons/paths (PBR batch) ----
	var pave := _pbr("15_asphalt", 2.5, 0.95, Color(1.15, 1.15, 1.18)) # PHASE14 grey asphalt aprons, tiled per 8 m slab below
	pave.uv1_scale = Vector3(0.35, 0.35, 0.35)
	var ground_specs := [
		[harbor, Vector3(-11, 1.60, -2180), Vector3(7, 0.10, 54)],
		[harbor, Vector3(-40, 1.60, -2214), Vector3(150, 0.10, 7)],
		[harbor, Vector3(-123, 1.60, -2180), Vector3(7, 0.10, 28)],
		[harbor, Vector3(-40, 1.60, -2148), Vector3(120, 0.10, 6)],
		[port, Vector3(1780, 1.48, -174), Vector3(520, 0.10, 6)],
		[port, Vector3(1780, 1.48, -286), Vector3(520, 0.10, 6)],
		[port, Vector3(1620, 1.48, -215), Vector3(6, 0.10, 80)],
		[sahara, Vector3(-896, 0.10, 1520), Vector3(8, 0.10, 40)],
		[sahara, Vector3(-864, 0.10, 1536), Vector3(56, 0.10, 5)],
		[sahara, Vector3(-864, 0.10, 1504), Vector3(56, 0.10, 5)],
	]
	var ground_n := 0
	for gs in ground_specs:
		var gparent: Node3D = gs[0]
		var c: Vector3 = gs[1]
		var sz: Vector3 = gs[2]
		var tiles: Array = []
		var nx := maxi(1, int(ceil(sz.x / 8.0)))
		var nz := maxi(1, int(ceil(sz.z / 8.0)))
		for ix in nx:
			for iz in nz:
				var tc := Vector3(
					c.x - sz.x * 0.5 + (float(ix) + 0.5) * sz.x / float(nx),
					c.y,
					c.z - sz.z * 0.5 + (float(iz) + 0.5) * sz.z / float(nz))
				tiles.append(_xf(tc, Vector3(sz.x / float(nx), sz.y, sz.z / float(nz))))
		_batch(gparent, "box", pave, tiles, false, 0.0)
		ground_n += tiles.size()
	for gparent2 in [harbor, port, sahara]:
		for n in gparent2.find_children("*", "MultiMeshInstance3D",
				true, false):
			var mmi := n as MultiMeshInstance3D
			if mmi.name.begins_with("P14Facade"):
				continue
			mmi.name = "P14Ground"
			mmi.custom_aabb = AABB(Vector3(-1000, -10, -2400),
				Vector3(3200, 40, 4800))
	# ---- hedge/blob: ready shrub clumps (one submesh, instanced)
	var shrub_ps = load(
		"res://Assets/Nature/Phase9/shrub_02/shrub_02_1k.gltf")
	var shrub_n := 0
	if shrub_ps != null:
		var sproto: Node3D = shrub_ps.instantiate()
		var clump: Mesh = null
		for n in sproto.find_children("*", "MeshInstance3D",
				true, false):
			if n.name == "shrub_02_d":
				clump = (n as MeshInstance3D).mesh
		sproto.queue_free()
		if clump != null:
			var spots := {}
			spots[down] = []
			for side_i in 2:
				var north := side_i == 0
				var zf := -189.0 if north else -163.0
				var dir := 1.0 if north else -1.0
				for i in 12:
					spots[down].append(Vector3(
						512.0 + float(i) * 9.5, 0.45,
						zf + dir * 4.35))
				var sgn := -1.0 if side_i == 0 else 1.0
				var z := -190.0
				while z < -12.0:
					if not (z > -162.0 and z < -140.0) \
							and not (z > -62.0 and z < -40.0):
						spots[down].append(Vector3(
							550.0 + sgn * 9.7, 0.62, z))
					z += 12.5
			spots[harbor] = []
			for i in 9:
				spots[harbor].append(Vector3(
					-104.0 + float(i) * 16.0, 1.55, -2211.0))
				spots[harbor].append(Vector3(
					-13.5, 1.55, -2200.0 + float(i) * 5.5))
			spots[port] = []
			for i in 12:
				spots[port].append(Vector3(
					1545.0 + float(i) * 42.0, 1.45, -170.5))
			for pp in [Vector3(1600, 1.45, -285),
					Vector3(1755, 1.45, -238),
					Vector3(1905, 1.45, -282),
					Vector3(1660, 1.45, -360),
					Vector3(1830, 1.45, -160),
					Vector3(1555, 1.45, -235)]:
				spots[port].append(pp)
				spots[port].append(pp + Vector3(1.6, 0, 0.8))
			spots[sahara] = []
			for i in 6:
				spots[sahara].append(Vector3(
					-894.0, 0.05, 1504.0 + float(i) * 6.5))
			for parent_key in spots.keys():
				var arr: Array = spots[parent_key]
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = clump
				mm.instance_count = arr.size()
				for i in arr.size():
					var yaw := float(i) * 0.83
					var bas := Basis(Vector3.UP, yaw) * Basis(
						Vector3(1.75, 0, 0), Vector3(0, 0.82, 0),
						Vector3(0, 0, 1.15))
					mm.set_instance_transform(i,
						Transform3D(bas, arr[i]))
				var mmi := MultiMeshInstance3D.new()
				mmi.name = "P14ShrubClumps"
				mmi.multimesh = mm
				mmi.cast_shadow = \
					GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mmi.visibility_range_end = 0.0
				mmi.custom_aabb = AABB(
					Vector3(-1000, -10, -2400),
					Vector3(3200, 40, 4800))
				(parent_key as Node3D).add_child(mmi)
				shrub_n += arr.size()
	# ready palms at district fronts (credited CC-BY, reused)
	var palm_n := 0
	for spec in [[harbor, Vector3(-16, 1.5, -2150)],
			[harbor, Vector3(-118, 1.5, -2212)],
			[harbor, Vector3(34, 1.5, -2212)],
			[sahara, Vector3(-892, 0, 1498)],
			[sahara, Vector3(-892, 0, 1542)]]:
		_p9_palm(spec[0], spec[1], float(palm_n) * 67.0, 7.8)
		palm_n += 1
	stats["p14_bays"] = total_bays
	stats["p14_facade_inst"] = total_inst
	stats["p14_shelves"] = shelf_n
	stats["p14_shrubs"] = shrub_n
	print("[P14] districts built bays=", total_bays,
		" inst=", total_inst, " shelves=", shelf_n,
		" shrubs=", shrub_n, " ground=", ground_n,
		" palms=", palm_n)

# ---------------------------------------------------------------- phase 15
## PHASE15 Port/Harbor ground coherence + nature ground textures:
## Harbor saturated flat lawn and Port flat green plane get ready
## CC0 ground texture slabs (Phase9 leafy-grass/coast-sand +
## Showcase asphalt PBR, already credited/resident -- no new
## residency), muted tints, tiled 8 m MultiMesh (few draws),
## ready shrub clumps + palms lining the filmed routes. Port
## gloom lightened in CityWorldAtmosphereSystem (fog/sun/sky).
func _p15_ground(parent: Node3D, mat: Material, centre: Vector3,
		sz: Vector3, nm: String) -> int:
	var tiles: Array = []
	var nx := maxi(1, int(ceil(sz.x / 8.0)))
	var nz := maxi(1, int(ceil(sz.z / 8.0)))
	for ix in nx:
		for iz in nz:
			var tc := Vector3(
				centre.x - sz.x * 0.5 + (float(ix) + 0.5) * sz.x / float(nx),
				centre.y,
				centre.z - sz.z * 0.5 + (float(iz) + 0.5) * sz.z / float(nz))
			tiles.append(_xf(tc, Vector3(sz.x / float(nx), sz.y, sz.z / float(nz))))
	var before := parent.get_child_count()
	_batch(parent, "box", mat, tiles, false, 0.0)
	if parent.get_child_count() > before:
		var mmi := parent.get_child(parent.get_child_count() - 1) as MultiMeshInstance3D
		mmi.name = nm
		mmi.custom_aabb = AABB(Vector3(-1000, -10, -2400),
			Vector3(3600, 40, 4800))
	return tiles.size()

func _build_phase15() -> void:
	var host: Node = get_parent()
	if host == null or host.has_node("Phase15Ground"):
		return
	var root := Node3D.new()
	root.name = "Phase15Ground"
	host.add_child.call_deferred(root)
	# Ready CC0 grass (Phase9 leafy_grass 512) muted/desaturated:
	# saturated flat lawn was the Harbor/Port ground read.
	var grass := StandardMaterial3D.new()
	grass.albedo_texture = load(
		"res://Assets/Nature/Phase9/leafy_grass_diff_512.jpg")
	grass.normal_enabled = true
	grass.normal_texture = load(
		"res://Assets/Nature/Phase9/leafy_grass_nor_512.jpg")
	grass.normal_scale = 0.7
	grass.albedo_color = Color(0.58, 0.68, 0.50) # PHASE15 muted lawn
	grass.roughness = 0.95
	grass.texture_repeat = 1 # TEXTURE_REPEAT_ENABLED
	grass.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	grass.uv1_scale = Vector3(2.0, 2.0, 2.0)
	var sand := StandardMaterial3D.new()
	sand.albedo_texture = load(
		"res://Assets/Nature/Phase9/coast_sand_diff_512.jpg")
	sand.normal_enabled = true
	sand.normal_texture = load(
		"res://Assets/Nature/Phase9/coast_sand_nor_512.jpg")
	sand.albedo_color = Color(0.92, 0.88, 0.78)
	sand.roughness = 0.95
	sand.texture_repeat = 1 # TEXTURE_REPEAT_ENABLED
	sand.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	sand.uv1_scale = Vector3(2.0, 2.0, 2.0)
	var dock := _pbr("15_asphalt", 2.5, 1.0, Color(0.60, 0.60, 0.58)) # PHASE15 dark warm grey, not blue-water specular
	dock.uv1_scale = Vector3(0.35, 0.35, 0.35)
	dock.normal_scale = 0.30
	dock.metallic_specular = 0.15
	var total := 0
	# Harbor: textured lawn field + sand promenade strip.
	total += _p15_ground(root, grass, Vector3(-45, 1.60, -2165), # top 1.64 above stock lawn
		Vector3(200, 0.08, 135), "P15GroundHarborGrass")
	total += _p15_ground(root, sand, Vector3(-30, 1.55, -2096),
		Vector3(170, 0.08, 10), "P15GroundHarborSand")
	# Port Umbra: asphalt dock apron over the flat green plane,
	# muted grass verges north/south of the dock street.
	# Port plateau is y1.4 (SeaData UMBRA_Y); west shore slopes to
	# y0.88 at the filmed spot -- stepped dock slabs follow it.
	total += _p15_ground(root, dock, Vector3(1680, 1.44, -250),
		Vector3(230, 0.08, 150), "P15GroundPortDock")
	total += _p15_ground(root, dock, Vector3(1520, 0.90, -250),
		Vector3(110, 0.08, 100), "P15GroundPortRamp")
	total += _p15_ground(root, grass, Vector3(1680, 1.42, -345),
		Vector3(230, 0.08, 40), "P15GroundPortGrassS")
	total += _p15_ground(root, grass, Vector3(1680, 1.42, -155),
		Vector3(230, 0.08, 40), "P15GroundPortGrassN")
	# Ready shrub clumps + palms lining filmed Harbor/Port routes.
	var shrub := "res://Assets/Nature/Phase9/shrub_02/shrub_02_1k.gltf"
	var prop_n := 0
	for i in 8:
		_p14_prop(root, shrub, Vector3(-110.0 + float(i) * 20.0, 1.5, -2104.0),
			float(i) * 47.0, 1.6, "P15ShrubHarbor", 240.0)
		prop_n += 1
	for i in 6:
		_p14_prop(root, shrub, Vector3(1490.0 + float(i) * 26.0, 1.4, -232.0),
			float(i) * 61.0, 1.5, "P15ShrubPort", 240.0)
		prop_n += 1
	for spec in [Vector3(-96, 1.5, -2112), Vector3(-52, 1.5, -2116),
			Vector3(18, 1.5, -2112), Vector3(1520, 1.4, -268),
			Vector3(1588, 1.4, -262)]:
		_p9_palm(root, spec, float(prop_n) * 53.0, 8.0)
		var palm := root.get_child(root.get_child_count() - 1)
		palm.name = "P15Palm"
		prop_n += 1
	stats["p15_ground_inst"] = total
	print("[P15] ground built inst=", total, " props=", prop_n)
