class_name CityCellBuilder
extends RefCounted

## CityGen v2: Builds all 5 districts (Downtown, Financial, Industrial, Highway, Suburbs & Coastal Park)
## using CityGridData + Assets/CityV2/Textures.
## Applies Per-Cell Material Batching, Alpha-Cutout organic foliage, LOD Visibility Ranges, and StaticBody3D collisions.

const FleetRegistry := preload("res://Scripts/CityV2/VehicleFleetRegistry.gd")
const ROAD_WIDTH: float = 16.0
const HALF_CELL: float = 50.0
const CENTER_HALF: float = 8.0

var _initialized := false

# Program 6 (Ashraf Android requirement): quality-tier dressing scale.
# SettingsSystem sets these; Low sheds far/small detail first.
# dressing_range_scale multiplies visibility_range_end of detail
# batches at commit (and SettingsSystem re-ranges live batches);
# dressing_density gates NEW phase 2-4 dressing at cell-build time
# (newly streamed cells; already-built cells keep geometry but their
# detail batches are re-ranged immediately).
static var dressing_range_scale: float = 1.0
static var dressing_density: float = 1.0
static func set_dressing_quality(range_scale: float, density: float) -> void:
	dressing_range_scale = range_scale
	dressing_density = density

# Shared PBR Materials (never duplicated per building)
var _asphalt_mat: StandardMaterial3D
var _sidewalk_mat: StandardMaterial3D
var _facade_mat: StandardMaterial3D
var _glass_tower_mat: StandardMaterial3D
var _signage_mat: StandardMaterial3D
var _banner_mat: StandardMaterial3D # P8-2 avenue banner atlas
var _p8_tree_colliders: Array = [] # P8-7 [pos, size(Vector3 box) or radius(float trunk)]
var _concrete_mat: StandardMaterial3D
var _tunnel_dark_mat: StandardMaterial3D
var _metal_mat: StandardMaterial3D
var _wood_mat: StandardMaterial3D
var _yellow_line_mat: StandardMaterial3D
var _white_line_mat: StandardMaterial3D
var _lamp_led_mat: Material
var _sig_green_mat: StandardMaterial3D
var _sig_red_mat: StandardMaterial3D
var _bark_mat: StandardMaterial3D
var _leaf_cutout_mat: ShaderMaterial
var _palm_frond_mat: ShaderMaterial
var _grass_mat: StandardMaterial3D
var _water_mat: StandardMaterial3D
var _container_red_mat: StandardMaterial3D
var _container_blue_mat: StandardMaterial3D
var _container_green_mat: StandardMaterial3D
var _curb_mat: StandardMaterial3D
var _tactile_mat: StandardMaterial3D
var _hazard_curb_mat: StandardMaterial3D
var _traffic_sign_mat: StandardMaterial3D
var _manhole_mat: StandardMaterial3D
var _storefront_mat: StandardMaterial3D
var _awning_mat: StandardMaterial3D
var _roof_equip_mat: StandardMaterial3D
var _travertine_mat: StandardMaterial3D
var _balcony_glass_mat: StandardMaterial3D
var _wall_ac_mat: StandardMaterial3D

# Luxury Skyline & Multi-Palette Architectural Materials (Task 17.1 + 17.2.3)
var _luxury_glass_mat: StandardMaterial3D
var _luxury_crown_mat: StandardMaterial3D
var _luxury_accent_mat: StandardMaterial3D
var _luxury_spire_mat: StandardMaterial3D
var _glass_emerald_mat: StandardMaterial3D
var _stone_travertine_tower_mat: StandardMaterial3D
var _platinum_silver_mat: StandardMaterial3D
var _warm_terracotta_mat: StandardMaterial3D
# Program 7 item 5: per-district procedural facade family (same atlas,
# district tints; assigned by _district_mat with no-adjacent-repeat).
var _p7_mats: Dictionary = {}

const StreetTextureGen = preload("res://Scripts/CityV2/StreetTextureGenerator.gd")
const ArchTextureGen = preload("res://Scripts/CityV2/ArchitectureTextureGenerator.gd")
const BuildingLib = preload("res://Scripts/CityV2/BuildingAssetLibrary.gd")

# Shared base meshes & collision shapes
var _asphalt_plane_mesh: BoxMesh
var _sidewalk_quad_mesh: BoxMesh
var _grass_quad_mesh: BoxMesh
var _water_plane_mesh: BoxMesh
var _floor_col_shape: BoxShape3D
var _bldg_col_shape: BoxShape3D
var _bldg_upper_col_shape: BoxShape3D
var _tall_col_shape: BoxShape3D
var _low_col_shape: BoxShape3D
var _pad_col_shape: BoxShape3D
var _pad_col_shape_a: BoxShape3D
var _pad_col_shape_b: BoxShape3D
var _curb_ramp_shape_42: BoxShape3D
var _curb_ramp_shape_32: BoxShape3D
var _curb_ramp_shape_16: BoxShape3D
var _curb_ramp_shape_10: BoxShape3D # P10-2A L-notch edges

# Cached architectural meshes (shared across all cells)
var _building_meshes: Dictionary = {}
var _sign_quads: Dictionary = {}

# ============================================================
# City Program 2 / Phase A — Lit Night (emissive only, no new
# textures, no new real lights, glow stays OFF).
#
# Two mechanisms, both driven by CityWorldAtmosphereSystem's night
# factor (dusk ramp 17.3->18.4, dawn 5.3->6.3):
#  1. A static registry of shared StandardMaterial3Ds whose emission
#     energy lerps day->night. The facade materials already carry the
#     facade-atlas EMISSION MAP (a sparse warm/cool lit-window pattern),
#     so raising energy after dark lights a believable random subset of
#     windows with zero new textures. Day energies equal the values the
#     materials were created with, so day appearance is unchanged.
#  2. One shared ShaderMaterial for every LED batch (streetlight heads,
#     V1.5 sign bands, tunnel strips, coastal lanterns): heads keep
#     their exact day albedo/emission at night_factor 0 and brighten at
#     night, and flat "light pool" quads appended into the SAME batch
#     (marked with a dark vertex colour) fade in only after dark.
#     One material for the whole batch => zero extra draw calls.
# ============================================================
const LED_SHADER_CODE := """
shader_type spatial;
render_mode blend_mix, depth_draw_never;

global uniform float night_factor;

varying float pool_flag;

void vertex() {
	pool_flag = 1.0 - step(0.5, COLOR.r);
}

void fragment() {
	if (pool_flag > 0.5) {
		vec2 c = UV - vec2(0.5);
		float d = length(c) * 2.0;
		float fall = pow(clamp(1.0 - d, 0.0, 1.0), 1.7);
		ALBEDO = vec3(1.0, 0.78, 0.50);
		EMISSION = vec3(1.0, 0.76, 0.46) * (fall * 1.6);
		ALPHA = fall * night_factor * 0.85;
		ROUGHNESS = 1.0;
		SPECULAR = 0.0;
	} else {
		ALBEDO = vec3(1.0, 0.94, 0.82);
		EMISSION = vec3(1.0, 0.90, 0.72) * (2.0 + 1.6 * night_factor);
		ROUGHNESS = 0.6;
		SPECULAR = 0.25;
	}
}
"""

const POOL_MARKER_COLOR := Color(0.25, 0.25, 0.25)

static var _night_mats: Array = []
static var _shared_led_mat: ShaderMaterial = null

## Phase 1 WS-A: registries hold WEAK refs. Strong refs pinned every
## material ever registered -- incl. coastal-district glass materials
## and their textures -- for the whole session after the owning
## module was freed. Shared city materials are held by the builder
## instance / live meshes, so weak refs change no visuals; dead
## entries are pruned on register/apply and re-register on rebuild.
static func register_night_material(mat: Material, day_e: float, night_e: float) -> void:
	if mat == null:
		return
	var alive: Array = []
	for e in _night_mats:
		var m: Material = (e["mat"] as WeakRef).get_ref()
		if m == mat:
			return
		if m != null:
			alive.append(e)
	_night_mats = alive
	_night_mats.append({"mat": weakref(mat), "day": day_e, "night": night_e})

static func apply_night_factor(f: float) -> void:
	var alive: Array = []
	for e in _night_mats:
		var m := (e["mat"] as WeakRef).get_ref() as StandardMaterial3D
		if m != null:
			alive.append(e)
			m.emission_energy_multiplier = lerpf(float(e["day"]), float(e["night"]), f)
	_night_mats = alive

static func get_shared_led_material() -> ShaderMaterial:
	if _shared_led_mat != null:
		return _shared_led_mat
	var sh := Shader.new()
	sh.code = LED_SHADER_CODE
	_shared_led_mat = ShaderMaterial.new()
	_shared_led_mat.shader = sh
	return _shared_led_mat

func ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	_init_materials()
	_init_shared_meshes()

# ============================================================
# P11-WS4 wet roads: ONE static registry of the shared road
# materials (city asphalt/sidewalk/markings + expansion bridge &
# desert asphalt + Port Umbra asphalt + marina deck). Atmosphere
# publishes a 0..1 wetness (soaks in ~10 s of rain, dries over
# ~35 s after); apply_wetness lerps albedo darker/cooler,
# roughness down and specular/metallic up for a sky sheen.
# Shared materials only: zero per-cell materials, zero extra
# draw calls, no glow/post. Dry values are captured at register
# time so drying restores the exact original look.
# ============================================================
static var _wet_mats: Array = [] # {mat, dry_color, dry_rough, dry_spec, dry_metal, strength}
static var wetness: float = 0.0

static func register_wet_material(mat: StandardMaterial3D,
		strength: float = 1.0) -> void:
	if mat == null:
		return
	var alive: Array = []
	for e in _wet_mats:
		var m: Material = (e["mat"] as WeakRef).get_ref()
		if m == mat:
			return
		if m != null:
			alive.append(e)
	_wet_mats = alive
	_wet_mats.append({"mat": weakref(mat), "dry_color": mat.albedo_color,
		"dry_rough": mat.roughness, "dry_spec": mat.metallic_specular,
		"dry_metal": mat.metallic, "strength": strength})
	if wetness > 0.001:
		apply_wetness(wetness) # late registrant joins current weather

static func apply_wetness(w: float) -> void:
	wetness = clampf(w, 0.0, 1.0)
	var alive: Array = []
	for e in _wet_mats:
		var m := (e["mat"] as WeakRef).get_ref() as StandardMaterial3D
		if m == null:
			continue
		alive.append(e)
		var k := wetness * float(e["strength"])
		var dry: Color = e["dry_color"]
		# Wet asphalt reads ~55% darker with a cool sky tint.
		m.albedo_color = Color(
			dry.r * lerpf(1.0, 0.42, k),
			dry.g * lerpf(1.0, 0.46, k),
			dry.b * lerpf(1.0, 0.58, k), dry.a)
		m.roughness = lerpf(float(e["dry_rough"]), 0.12, k)
		m.metallic_specular = lerpf(float(e["dry_spec"]), 0.92, k)
		m.metallic = lerpf(float(e["dry_metal"]), 0.18, k)
	_wet_mats = alive

## Legacy binary hook (CoastalTestRoot weather flip). Atmosphere's
## blended wetness overrides it within a frame, so roads still
## soak/dry gradually instead of snapping.
func set_rain_wetness(is_rain: bool) -> void:
	apply_wetness(1.0 if is_rain else wetness)

func _init_materials() -> void:
	_asphalt_mat = StandardMaterial3D.new()
	_asphalt_mat.albedo_texture = load("res://Assets/City/ColorPass/asphalt_02_diff_1k.jpg") # COLOR Poly Haven CC0
	_asphalt_mat.albedo_color = Color(0.62, 0.60, 0.58) # COLORFIX deep warm asphalt, was blown blue-grey
	_asphalt_mat.normal_enabled = true
	_asphalt_mat.normal_texture = load("res://Assets/City/ColorPass/asphalt_02_nor_gl_1k.jpg")
	_asphalt_mat.normal_scale = 0.70
	_asphalt_mat.roughness_texture = load("res://Assets/City/ColorPass/asphalt_02_rough_1k.jpg")
	_asphalt_mat.roughness = 0.86
	_asphalt_mat.metallic_specular = 0.30
	_asphalt_mat.uv1_scale = Vector3(11.0, 11.0, 1.0) # P4-A finer aggregate grain

	_sidewalk_mat = StandardMaterial3D.new()
	_sidewalk_mat.albedo_texture = load("res://Assets/City/ColorPass/concrete_pavement_diff_1k.jpg") # COLOR Poly Haven CC0
	_sidewalk_mat.albedo_color = Color(0.82, 0.76, 0.68) # COLORFIX warm pavers, highlight-safe, clear road contrast
	_sidewalk_mat.normal_enabled = true
	_sidewalk_mat.normal_texture = load("res://Assets/City/ColorPass/concrete_pavement_nor_gl_1k.jpg")
	_sidewalk_mat.normal_scale = 0.75
	_sidewalk_mat.roughness_texture = load("res://Assets/City/ColorPass/concrete_pavement_rough_1k.jpg")
	_sidewalk_mat.roughness = 0.82
	_sidewalk_mat.metallic_specular = 0.26
	_sidewalk_mat.uv1_scale = Vector3(10.0, 10.0, 1.0)
	# P11-WS4 wet-road registry (shared mats, see apply_wetness).
	register_wet_material(_asphalt_mat, 1.0)
	register_wet_material(_sidewalk_mat, 0.72)

	_curb_mat = StreetTextureGen.get_curb_material()
	_tactile_mat = StreetTextureGen.get_tactile_material()
	_hazard_curb_mat = StreetTextureGen.get_hazard_curb_material()
	_traffic_sign_mat = StreetTextureGen.get_sign_material()
	_manhole_mat = StreetTextureGen.get_manhole_material()
	_storefront_mat = ArchTextureGen.get_storefront_material()
	_awning_mat = ArchTextureGen.get_awning_material()
	_roof_equip_mat = ArchTextureGen.get_roof_equipment_material()
	_travertine_mat = ArchTextureGen.get_travertine_stone_material()
	_balcony_glass_mat = ArchTextureGen.get_balcony_glass_material()
	_wall_ac_mat = ArchTextureGen.get_wall_ac_material()

	# --- Luxury Skyline Materials (Task 17.1 + 17.2.3 realistic daytime reflection) ---
	_luxury_glass_mat = StandardMaterial3D.new()
	_luxury_glass_mat.albedo_texture = load("res://Assets/City/Realistic/facade_atlas_albedo.png")
	_luxury_glass_mat.albedo_color = Color(1.18, 1.08, 0.92) # PROF14 wsD warm bronze, de-blued
	_luxury_glass_mat.normal_enabled = true
	_luxury_glass_mat.normal_texture = load("res://Assets/City/Realistic/facade_atlas_normal.png")
	_luxury_glass_mat.normal_scale = 0.65
	_luxury_glass_mat.metallic = 0.12 # PROF14 wsD less blue-sky reflection
	_luxury_glass_mat.roughness = 0.50
	_luxury_glass_mat.emission_enabled = true
	_luxury_glass_mat.emission_texture = load("res://Assets/City/Realistic/facade_atlas_emission.png")
	_luxury_glass_mat.emission_energy_multiplier = 0.10

	_glass_emerald_mat = StandardMaterial3D.new()
	_glass_emerald_mat.albedo_texture = load("res://Assets/City/Realistic/facade_atlas_albedo.png")
	_glass_emerald_mat.albedo_color = Color(1.06, 1.08, 0.94) # PROF14 wsD muted warm stone-green
	_glass_emerald_mat.normal_enabled = true
	_glass_emerald_mat.normal_texture = load("res://Assets/City/Realistic/facade_atlas_normal.png")
	_glass_emerald_mat.normal_scale = 0.65
	_glass_emerald_mat.metallic = 0.12
	_glass_emerald_mat.roughness = 0.52
	_glass_emerald_mat.emission_enabled = true
	_glass_emerald_mat.emission_texture = load("res://Assets/City/Realistic/facade_atlas_emission.png")
	_glass_emerald_mat.emission_energy_multiplier = 0.09

	_stone_travertine_tower_mat = StandardMaterial3D.new()
	_stone_travertine_tower_mat.albedo_texture = load("res://Assets/City/Realistic/facade_atlas_albedo.png")
	_stone_travertine_tower_mat.albedo_color = Color(1.02, 0.97, 0.88)  # P8-B1 limestone
	_stone_travertine_tower_mat.normal_enabled = true
	_stone_travertine_tower_mat.normal_texture = load("res://Assets/City/Realistic/facade_atlas_normal.png")
	_stone_travertine_tower_mat.normal_scale = 0.85
	_stone_travertine_tower_mat.metallic = 0.16
	_stone_travertine_tower_mat.roughness = 0.56
	_stone_travertine_tower_mat.emission_enabled = true
	_stone_travertine_tower_mat.emission_texture = load("res://Assets/City/Realistic/facade_atlas_emission.png")
	_stone_travertine_tower_mat.emission_energy_multiplier = 0.08

	_platinum_silver_mat = StandardMaterial3D.new()
	_platinum_silver_mat.albedo_texture = load("res://Assets/City/Realistic/facade_atlas_albedo.png")
	_platinum_silver_mat.albedo_color = Color(1.20, 1.14, 1.02)  # PROF14 wsD warm platinum
	_platinum_silver_mat.normal_enabled = true
	_platinum_silver_mat.normal_texture = load("res://Assets/City/Realistic/facade_atlas_normal.png")
	_platinum_silver_mat.normal_scale = 0.70
	_platinum_silver_mat.metallic = 0.12
	_platinum_silver_mat.roughness = 0.52
	_platinum_silver_mat.emission_enabled = true
	_platinum_silver_mat.emission_texture = load("res://Assets/City/Realistic/facade_atlas_emission.png")
	_platinum_silver_mat.emission_energy_multiplier = 0.09

	_warm_terracotta_mat = StandardMaterial3D.new()
	_warm_terracotta_mat.albedo_texture = load("res://Assets/City/Realistic/facade_atlas_albedo.png")
	_warm_terracotta_mat.albedo_color = Color(1.0, 0.92, 0.86)  # P8-B1 terracotta
	_warm_terracotta_mat.normal_enabled = true
	_warm_terracotta_mat.normal_texture = load("res://Assets/City/Realistic/facade_atlas_normal.png")
	_warm_terracotta_mat.normal_scale = 0.90
	_warm_terracotta_mat.metallic = 0.12
	_warm_terracotta_mat.roughness = 0.66
	_warm_terracotta_mat.emission_enabled = true
	_warm_terracotta_mat.emission_texture = load("res://Assets/City/Realistic/facade_atlas_emission.png")
	_warm_terracotta_mat.emission_energy_multiplier = 0.08

	_luxury_crown_mat = StandardMaterial3D.new()
	_luxury_crown_mat.albedo_color = Color(0.82, 0.72, 0.52) # P13 brushed bronze, not cartoon gold
	_luxury_crown_mat.metallic = 0.65
	_luxury_crown_mat.roughness = 0.25
	_luxury_crown_mat.emission_enabled = true
	_luxury_crown_mat.emission = Color(1.0, 0.88, 0.60)
	_luxury_crown_mat.emission_energy_multiplier = 0.85

	_luxury_accent_mat = StandardMaterial3D.new()
	_luxury_accent_mat.albedo_color = Color(0.90, 0.92, 0.95)  # Platinum silver
	_luxury_accent_mat.metallic = 0.78
	_luxury_accent_mat.roughness = 0.18

	_luxury_spire_mat = StandardMaterial3D.new()
	_luxury_spire_mat.albedo_color = Color(0.88, 0.90, 0.95)
	_luxury_spire_mat.metallic = 0.85
	_luxury_spire_mat.roughness = 0.12
	_luxury_spire_mat.emission_enabled = true
	_luxury_spire_mat.emission = Color(0.95, 0.92, 0.85)
	_luxury_spire_mat.emission_energy_multiplier = 0.65

	_concrete_mat = StandardMaterial3D.new()
	_concrete_mat.albedo_texture = load("res://Assets/City/Realistic/sidewalk_albedo.png")
	_concrete_mat.vertex_color_use_as_albedo = true # P6-2/3 tinted planter soil/contact shade/string courses
	_concrete_mat.albedo_color = Color(0.78, 0.74, 0.68) # COLORFIX warm concrete
	_concrete_mat.normal_enabled = true
	_concrete_mat.normal_texture = load("res://Assets/City/Realistic/sidewalk_normal.png")
	_concrete_mat.normal_scale = 0.65
	_concrete_mat.roughness = 0.88
	_concrete_mat.metallic_specular = 0.18
	_concrete_mat.uv1_triplanar = true # P13 world-space grain on dummy-UV batch
	_concrete_mat.uv1_world_triplanar = true
	_concrete_mat.uv1_scale = Vector3(0.22, 0.22, 0.22)

	_tunnel_dark_mat = StandardMaterial3D.new()
	_tunnel_dark_mat.albedo_color = Color(0.18, 0.19, 0.21)
	_tunnel_dark_mat.roughness = 0.92

	_facade_mat = StandardMaterial3D.new()
	_facade_mat.albedo_texture = load("res://Assets/City/Realistic/facade_atlas_albedo.png")
	_facade_mat.normal_enabled = true
	_facade_mat.normal_texture = load("res://Assets/City/Realistic/facade_atlas_normal.png")
	_facade_mat.normal_scale = 0.9
	_facade_mat.roughness_texture = load("res://Assets/City/Realistic/facade_atlas_roughness.png")
	_facade_mat.metallic = 0.08
	_facade_mat.emission_enabled = true
	_facade_mat.emission_texture = load("res://Assets/City/Realistic/facade_atlas_emission.png")
	_facade_mat.emission_energy_multiplier = 0.22

	_glass_tower_mat = StandardMaterial3D.new()
	_glass_tower_mat.albedo_texture = load("res://Assets/City/Realistic/facade_atlas_albedo.png")
	_glass_tower_mat.albedo_color = Color(0.45, 0.75, 1.05) # COLORFIX blue glass identity
	_glass_tower_mat.normal_enabled = true
	_glass_tower_mat.normal_texture = load("res://Assets/City/Realistic/facade_atlas_normal.png")
	_glass_tower_mat.normal_scale = 0.75
	_glass_tower_mat.metallic = 0.35
	_glass_tower_mat.roughness = 0.32
	_glass_tower_mat.emission_enabled = true
	_glass_tower_mat.emission_texture = load("res://Assets/City/Realistic/facade_atlas_emission.png")
	_glass_tower_mat.emission_energy_multiplier = 0.10

	_signage_mat = StandardMaterial3D.new()
	_signage_mat.albedo_texture = load("res://Assets/CityV2/Textures/city_signage_albedo.png")
	_signage_mat.roughness = 0.42
	_signage_mat.emission_enabled = true
	_signage_mat.emission_texture = load("res://Assets/CityV2/Textures/city_signage_emission.png")
	_signage_mat.emission_energy_multiplier = 0.55

	# P8-2: avenue banners / bus-stop signs (English atlas, in-house).
	_banner_mat = StandardMaterial3D.new()
	_banner_mat.albedo_texture = load("res://Assets/CityV2/Textures/city_banner_albedo.png")
	_banner_mat.roughness = 0.55
	_banner_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_metal_mat = StandardMaterial3D.new()
	# Item 6: vertex colours tint dressing in the shared metal batch
	# (wet road patches, green railings/bins). Uncoloured geometry is
	# white by default, so existing furniture renders unchanged.
	_metal_mat.vertex_color_use_as_albedo = true
	_metal_mat.albedo_texture = load("res://Assets/City/Realistic/wall_detail.png") # P13 grain
	_metal_mat.uv1_triplanar = true
	_metal_mat.uv1_world_triplanar = true
	_metal_mat.uv1_scale = Vector3(0.55, 0.55, 0.55)
	_metal_mat.albedo_color = Color(0.20, 0.22, 0.24)
	_metal_mat.metallic = 0.62
	_metal_mat.roughness = 0.44

	_wood_mat = StandardMaterial3D.new()
	_wood_mat.albedo_texture = load("res://Assets/City/Realistic/wall_detail.png") # P13 grain
	_wood_mat.uv1_triplanar = true
	_wood_mat.uv1_world_triplanar = true
	_wood_mat.uv1_scale = Vector3(0.8, 0.8, 0.8)
	_wood_mat.albedo_color = Color(0.50, 0.37, 0.25) # P13 weathered timber
	_wood_mat.roughness = 0.86

	_yellow_line_mat = StandardMaterial3D.new()
	_yellow_line_mat.albedo_color = Color(0.72, 0.55, 0.16) # P4-A faded centre paint
	_yellow_line_mat.roughness = 0.65

	_white_line_mat = StandardMaterial3D.new()
	# Item 6: vertex colours tint flower carpets / plaza paving /
	# banners in the shared white batch; markings stay white.
	_white_line_mat.vertex_color_use_as_albedo = true
	_white_line_mat.albedo_texture = load("res://Assets/City/Realistic/wall_detail.png") # P13 worn-paint grain
	_white_line_mat.uv1_triplanar = true
	_white_line_mat.uv1_world_triplanar = true
	_white_line_mat.uv1_scale = Vector3(0.7, 0.7, 0.7)
	_white_line_mat.albedo_color = Color(0.84, 0.85, 0.86) # P4-A worn markings
	_white_line_mat.roughness = 0.72
	# P11-WS4: markings get a wet sheen too (half strength: this
	# batch also carries plaza paving / flower carpets).
	register_wet_material(_yellow_line_mat, 0.55)
	register_wet_material(_white_line_mat, 0.45)

	# Phase A: shared night shader for the whole LED batch (see the
	# Phase-A block above). At night_factor 0 the head mode reproduces
	# this material's previous day look exactly (albedo (1,0.94,0.82),
	# emission (1,0.90,0.72) x 2.0).
	_lamp_led_mat = get_shared_led_material()

	_sig_green_mat = StandardMaterial3D.new()
	_sig_green_mat.albedo_color = Color(0.15, 0.95, 0.35)
	_sig_green_mat.emission_enabled = true
	_sig_green_mat.emission = Color(0.15, 0.95, 0.35)
	_sig_green_mat.emission_energy_multiplier = 1.35

	_sig_red_mat = StandardMaterial3D.new()
	_sig_red_mat.albedo_color = Color(0.98, 0.15, 0.12)
	_sig_red_mat.emission_enabled = true
	_sig_red_mat.emission = Color(0.98, 0.15, 0.12)
	_sig_red_mat.emission_energy_multiplier = 1.35

	_bark_mat = StandardMaterial3D.new()
	_bark_mat.albedo_texture = load("res://Assets/CityV2/Textures/city_bark_albedo.png")
	_bark_mat.normal_enabled = true
	_bark_mat.normal_texture = load("res://Assets/CityV2/Textures/city_bark_normal.png")
	_bark_mat.albedo_color = Color(0.92, 0.90, 0.86)
	_bark_mat.roughness = 0.92

	var wind_sh := Shader.new()
	wind_sh.code = """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform float sway_amp = 0.10;
varying vec3 world_pos;
void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_pos = wp;
	float weight = clamp(1.0 - UV.y, 0.0, 1.0);
	float gust = sin(TIME * 2.1 + wp.x * 0.27 + wp.z * 0.23) + 0.35 * sin(TIME * 4.3 + wp.x * 0.7);
	VERTEX.x += gust * sway_amp * weight;
	VERTEX.z += cos(TIME * 1.6 + wp.z * 0.31) * sway_amp * 0.65 * weight;
	VERTEX.y += sin(TIME * 3.2 + wp.x * 0.5 + wp.z * 0.5) * sway_amp * 0.18 * weight;
}
void fragment() {
	// P8-7: leaves very close to the camera dither out instead of
	// filling the screen (bike-in-planter photo). Full discard <0.9 m,
	// Bayer-style fade to 2.4 m; normal viewing distances untouched.
	float cam_d = distance(CAMERA_POSITION_WORLD, world_pos);
	if (cam_d < 2.4) {
		float keep = smoothstep(0.9, 2.4, cam_d);
		float bayer = fract(sin(dot(floor(FRAGCOORD.xy), vec2(12.9898, 78.233))) * 43758.5453);
		if (bayer > keep) discard;
	}
	vec4 tex = texture(albedo_tex, UV);
	if (tex.a < 0.40) discard; // PROF23 wsC lacier canopy vs solid blob
	// P6-2: vertical AO gradient (dark canopy underside, lit crown) + desat
	float ao_grad = mix(0.90, 1.30, 1.0 - UV.y); // PROF25 wsC underside floor raised (R24 dark blob)
	// PROF20 wsC world-pos patch variation: sunlit warm patches vs cool
	// shade patches across the canopy (uniform tint read flat blob).
	float patch20 = sin(world_pos.x * 1.7 + world_pos.y * 2.3) * sin(world_pos.z * 1.9 - world_pos.y * 1.4);
	vec3 patch_tint20 = mix(vec3(0.45, 0.78, 0.48), vec3(1.05, 0.95, 0.48), patch20 * 0.5 + 0.5); // COLOR saturated patches
	vec3 leaf21 = tex.rgb * COLOR.rgb * vec3(0.62, 1.02, 0.58) * ao_grad * patch_tint20; // COLOR rich green
	float lum21 = dot(leaf21, vec3(0.333));
	ALBEDO = leaf21; // COLOR desat removed (Ashraf: unsaturated)
	ROUGHNESS = 0.78;
	SPECULAR = 0.25;
}
"""
	_leaf_cutout_mat = ShaderMaterial.new()
	_leaf_cutout_mat.shader = wind_sh
	_leaf_cutout_mat.set_shader_parameter("albedo_tex", load("res://Assets/CityV2/Textures/city_leaf_cutout_albedo.png"))
	_leaf_cutout_mat.set_shader_parameter("sway_amp", 0.11)

	_palm_frond_mat = ShaderMaterial.new()
	_palm_frond_mat.shader = wind_sh
	_palm_frond_mat.set_shader_parameter("albedo_tex", load("res://Assets/CityV2/Textures/city_palm_frond_albedo.png"))
	_palm_frond_mat.set_shader_parameter("sway_amp", 0.18)

	_grass_mat = StandardMaterial3D.new()
	_grass_mat.albedo_texture = load("res://Assets/City/ColorPass/leafy_grass_diff_1k.jpg") # COLOR Poly Haven CC0
	_grass_mat.albedo_color = Color(0.42, 0.82, 0.38) # COLORFIX deep saturated green
	_grass_mat.normal_enabled = true
	_grass_mat.normal_texture = load("res://Assets/City/ColorPass/leafy_grass_nor_gl_1k.jpg")
	_grass_mat.normal_scale = 0.55
	_grass_mat.roughness_texture = load("res://Assets/City/ColorPass/leafy_grass_rough_1k.jpg")
	_grass_mat.roughness = 0.88
	_grass_mat.metallic_specular = 0.08
	_grass_mat.uv1_scale = Vector3(9.0, 9.0, 1.0)

	_water_mat = StandardMaterial3D.new()
	_water_mat.albedo_color = Color(0.03, 0.15, 0.23) # P13 deep harbour water
	_water_mat.metallic = 0.10
	_water_mat.metallic_specular = 0.65
	_water_mat.roughness = 0.09

	_container_red_mat = StandardMaterial3D.new()
	_container_red_mat.albedo_color = Color(0.52, 0.24, 0.20) # P13 muted freight
	_container_red_mat.albedo_texture = load("res://Assets/City/Realistic/corrugated_albedo.png") # P13 corrugated skin
	_container_red_mat.uv1_triplanar = true
	_container_red_mat.uv1_world_triplanar = true
	_container_red_mat.uv1_scale = Vector3(0.30, 0.30, 0.30)
	_container_red_mat.normal_enabled = true
	_container_red_mat.normal_texture = load("res://Assets/City/Realistic/corrugated_normal.png")
	_container_red_mat.normal_scale = 0.8
	_container_red_mat.metallic = 0.28
	_container_red_mat.roughness = 0.62

	_container_blue_mat = StandardMaterial3D.new()
	_container_blue_mat.albedo_color = Color(0.22, 0.34, 0.48) # P13 muted freight
	_container_blue_mat.albedo_texture = load("res://Assets/City/Realistic/corrugated_albedo.png") # P13 corrugated skin
	_container_blue_mat.uv1_triplanar = true
	_container_blue_mat.uv1_world_triplanar = true
	_container_blue_mat.uv1_scale = Vector3(0.30, 0.30, 0.30)
	_container_blue_mat.normal_enabled = true
	_container_blue_mat.normal_texture = load("res://Assets/City/Realistic/corrugated_normal.png")
	_container_blue_mat.normal_scale = 0.8
	_container_blue_mat.metallic = 0.28
	_container_blue_mat.roughness = 0.62

	_container_green_mat = StandardMaterial3D.new()
	_container_green_mat.albedo_color = Color(0.24, 0.40, 0.30) # P13 muted freight
	_container_green_mat.albedo_texture = load("res://Assets/City/Realistic/corrugated_albedo.png") # P13 corrugated skin
	_container_green_mat.uv1_triplanar = true
	_container_green_mat.uv1_world_triplanar = true
	_container_green_mat.uv1_scale = Vector3(0.30, 0.30, 0.30)
	_container_green_mat.normal_enabled = true
	_container_green_mat.normal_texture = load("res://Assets/City/Realistic/corrugated_normal.png")
	_container_green_mat.normal_scale = 0.8
	_container_green_mat.metallic = 0.28
	_container_green_mat.roughness = 0.62

	# Phase A: register the emissive facade / signage / storefront
	# materials for the night blend. Day energies are the values set
	# above (day appearance unchanged by construction); night energies
	# raise the EXISTING emission maps (facade-atlas lit windows,
	# signage art, storefront interiors) to believable lit levels.
	register_night_material(_facade_mat, 0.22, 1.70)
	register_night_material(_glass_tower_mat, 0.10, 1.15)
	register_night_material(_luxury_glass_mat, 0.10, 1.25)
	register_night_material(_glass_emerald_mat, 0.09, 1.05)
	register_night_material(_stone_travertine_tower_mat, 0.08, 0.95)
	register_night_material(_platinum_silver_mat, 0.09, 1.05)
	register_night_material(_warm_terracotta_mat, 0.08, 0.90)
	register_night_material(_signage_mat, 0.55, 2.60)
	register_night_material(_storefront_mat, 0.22, 1.35)

	# --- Program 7 item 5: district facade family ---
	# One atlas, district identity by tint/roughness/metallic. Financial
	# keeps the glass family above; Downtown brick/warm, Suburbs pastel,
	# Industrial grey/rust, Coastal white/aqua, Highway concrete.
	var p7_defs := {
		"brick": [Color(0.92, 0.50, 0.38), 0.82, 0.05],
		"sandstone": [Color(0.94, 0.74, 0.48), 0.78, 0.05],
		"sage": [Color(0.48, 0.78, 0.52), 0.80, 0.05],
		"dusty_blue": [Color(0.42, 0.60, 0.92), 0.72, 0.08], # PROF14 wsD neutral stone-grey, name kept
		"pastel_rose": [Color(0.94, 0.54, 0.50), 0.80, 0.04],
		"pastel_mint": [Color(0.44, 0.86, 0.64), 0.80, 0.04],
		"pastel_sky": [Color(0.44, 0.68, 0.98), 0.78, 0.04], # PROF14 wsD de-blued
		"pastel_cream": [Color(0.96, 0.80, 0.52), 0.80, 0.04],
		"pastel_lilac": [Color(0.64, 0.54, 0.92), 0.80, 0.04],
		"pastel_peach": [Color(0.96, 0.64, 0.44), 0.80, 0.04],
		"industrial_grey": [Color(0.827, 0.837, 0.846), 0.86, 0.30],
		"industrial_rust": [Color(0.88, 0.50, 0.34), 0.88, 0.22],
		"industrial_slate": [Color(0.77, 0.798, 0.827), 0.84, 0.30],
		"coastal_white": [Color(0.99, 0.995, 0.99), 0.62, 0.08],
		"coastal_aqua": [Color(0.36, 0.84, 0.80), 0.62, 0.08], # PROF14 wsD de-blued
		"coastal_sand": [Color(0.94, 0.78, 0.50), 0.72, 0.05],
		"highway_concrete": [Color(0.904, 0.909, 0.914), 0.88, 0.10],
	}
	for mname in p7_defs:
		var d: Array = p7_defs[mname]
		var m := StandardMaterial3D.new()
		m.albedo_texture = load("res://Assets/City/Realistic/facade_atlas_albedo.png")
		m.albedo_color = d[0]
		m.normal_enabled = true
		m.normal_texture = load("res://Assets/City/Realistic/facade_atlas_normal.png")
		m.normal_scale = 0.85
		m.roughness = d[1]
		m.metallic = d[2]
		m.emission_enabled = true
		m.emission_texture = load("res://Assets/City/Realistic/facade_atlas_emission.png")
		m.emission_energy_multiplier = 0.08 # P13 day emission halved
		_p7_mats[mname] = m
		register_night_material(m, 0.08, 0.95)



## Program 7 item 5: deterministic district material, no two
## edge-adjacent buildings alike (index qx + 2*qz mod N, N >= 6).
func _district_mat(district: int, gx: int, gz: int, i: int) -> Material:
	var pool: Array = []
	match district:
		CityGridData.District.FINANCIAL:
			pool = [_glass_tower_mat, _platinum_silver_mat, _luxury_glass_mat, _glass_emerald_mat, _p7_mats["dusty_blue"], _stone_travertine_tower_mat]
		CityGridData.District.DOWNTOWN:
			pool = [_p7_mats["brick"], _p7_mats["sandstone"], _facade_mat, _warm_terracotta_mat, _p7_mats["sage"], _p7_mats["dusty_blue"], _stone_travertine_tower_mat, _platinum_silver_mat]
		CityGridData.District.INDUSTRIAL:
			pool = [_p7_mats["industrial_grey"], _p7_mats["industrial_rust"], _p7_mats["industrial_slate"], _facade_mat, _p7_mats["brick"], _platinum_silver_mat]
		CityGridData.District.HIGHWAY:
			pool = [_p7_mats["highway_concrete"], _p7_mats["industrial_grey"], _facade_mat, _p7_mats["sandstone"], _p7_mats["industrial_slate"], _stone_travertine_tower_mat]
		_:
			pool = [_p7_mats["pastel_cream"], _p7_mats["pastel_mint"], _p7_mats["pastel_sky"], _p7_mats["pastel_rose"], _p7_mats["pastel_lilac"], _p7_mats["pastel_peach"]]
	var qx := gx * 2 + (i % 2)
	var qz := gz * 2 + (i / 2)
	return pool[(qx + 2 * qz) % pool.size()]

## Coastal hotel variant of the district picker (white/aqua identity).
func _coastal_mat(gx: int, gz: int, i: int) -> Material:
	var pool: Array = [_p7_mats["coastal_white"], _p7_mats["coastal_aqua"], _p7_mats["coastal_sand"], _platinum_silver_mat, _glass_emerald_mat, _p7_mats["pastel_sky"]]
	var qx := gx * 2 + (i % 2)
	var qz := gz * 2 + (i / 2)
	return pool[(qx + 2 * qz) % pool.size()]

func _init_shared_meshes() -> void:
	_asphalt_plane_mesh = BoxMesh.new()
	_asphalt_plane_mesh.size = Vector3(CityGridData.CELL_SIZE, 0.1, CityGridData.CELL_SIZE)

	_sidewalk_quad_mesh = BoxMesh.new()
	_sidewalk_quad_mesh.size = Vector3(42.0, 0.24, 42.0)

	_grass_quad_mesh = BoxMesh.new()
	_grass_quad_mesh.size = Vector3(42.0, 0.22, 42.0)

	_water_plane_mesh = BoxMesh.new()
	_water_plane_mesh.size = Vector3(CityGridData.CELL_SIZE, 0.2, CityGridData.CELL_SIZE)

	_floor_col_shape = BoxShape3D.new()
	_floor_col_shape.size = Vector3(CityGridData.CELL_SIZE, 1.0, CityGridData.CELL_SIZE)

	_bldg_col_shape = BoxShape3D.new()
	_bldg_col_shape.size = Vector3(26.0, 28.0, 26.0)

	_bldg_upper_col_shape = BoxShape3D.new()
	_bldg_upper_col_shape.size = Vector3(26.0, 24.2, 26.0)

	_tall_col_shape = BoxShape3D.new()
	_tall_col_shape.size = Vector3(28.0, 72.0, 28.0)

	_low_col_shape = BoxShape3D.new()
	_low_col_shape.size = Vector3(22.0, 12.0, 22.0)

	_pad_col_shape = BoxShape3D.new()
	_pad_col_shape.size = Vector3(42.0, 0.24, 42.0)

	# Round 7 (P4): L-shaped pad collider pair — together they cover the
	# 42x42 pad except the 10x10 corner nearest the cell centre, so the
	# junction corner arc is collision-free (see build_cell).
	_pad_col_shape_a = BoxShape3D.new()
	_pad_col_shape_a.size = Vector3(32.0, 0.24, 42.0)
	_pad_col_shape_b = BoxShape3D.new()
	_pad_col_shape_b.size = Vector3(10.0, 0.24, 32.0)
	# P10 WS2 curb ramps: the 0.24 m pad lip was a vertical wall to
	# every box-collider vehicle (hero capsule could scramble up,
	# bike/car wedged or scraped speed away). Sloped collider wedges
	# on the pad edges make the kerb mountable everywhere, like a
	# dropped kerb; the visual pad is unchanged.
	_curb_ramp_shape_42 = BoxShape3D.new()
	_curb_ramp_shape_42.size = Vector3(1.62, 0.10, 42.0)
	_curb_ramp_shape_32 = BoxShape3D.new()
	_curb_ramp_shape_32.size = Vector3(1.62, 0.10, 32.0)
	_curb_ramp_shape_16 = BoxShape3D.new()
	_curb_ramp_shape_16.size = Vector3(1.62, 0.10, 16.0)
	_curb_ramp_shape_10 = BoxShape3D.new()
	_curb_ramp_shape_10.size = Vector3(1.62, 0.10, 10.0)

## Pre-warm all 14 Downtown building mesh variants (7 styles x 2 variants) into _building_meshes cache
func prewarm_downtown_meshes() -> int:
	ensure_initialized()
	for style_id in range(7):
		for variant in range(2):
			_get_or_build_downtown_building(style_id, variant)
	# Phase 2 pilot: pre-warm the real Kenney GLB building library (Downtown only)
	# so streaming never hitches on first GLB load.
	BuildingLib.prewarm_downtown_pilot()
	return _building_meshes.size()

## Stutter fix: build every grid cell once, detached, and free it, so ALL
## first-use costs (procedural mesh variants, texture/material generation,
## BuildingAssetLibrary GLB loads) are paid during startup instead of
## hitching mid-drive on the streaming thread. Placement in this builder is
## coordinate-hash deterministic (no RNG state), so a prewarm build produces
## exactly the content the later real build will produce; the warmed caches
## (per-instance mesh caches + the library's static cache) are what carry
## over. Returns the number of cells pre-built.
func prewarm_all_cells(grid_data: CityGridData) -> int:
	ensure_initialized()
	if grid_data == null:
		return 0
	var built := 0
	for gx in range(CityGridData.GRID_SIZE):
		for gz in range(CityGridData.GRID_SIZE):
			var c := grid_data.get_cell(gx, gz)
			if c == null:
				continue
			var node := build_cell(c, grid_data.cell_to_world_center(gx, gz), grid_data)
			if node != null:
				node.free()
				built += 1
	return built

## Backward-compatible entry point for DowntownTestRoot.gd
func build_downtown_cell(cell: CityGridData.CellData, world_center: Vector3) -> Node3D:
	return build_cell(cell, world_center, null)

## Main entry point for all 5 districts
## Polish round 2 / item 4 (play hitches): cell builds are staged so
## no single frame pays a whole cell. begin_cell_build + step_cell_build
## run the exact same code in 5 phases (ground/roads/feature, quadrant
## population, static curbside vehicles, batch commits x2); the cell
## node stays DETACHED until the streamer adds it when complete.
## build_cell() loops the phases synchronously (census/harnesses) and
## produces byte-identical content.
func begin_cell_build(cell: CityGridData.CellData, world_center: Vector3, grid_data: CityGridData = null) -> Dictionary:
	return {"cell": cell, "world_center": world_center, "grid_data": grid_data, "phase": 0, "root": null, "done": false}

func build_cell(cell: CityGridData.CellData, world_center: Vector3, grid_data: CityGridData = null) -> Node3D:
	var job := begin_cell_build(cell, world_center, grid_data)
	while not step_cell_build(job):
		pass
	return job["root"]

## Advance one build phase. Returns true when the cell is complete.
func step_cell_build(job: Dictionary) -> bool:
	if job.get("done", false):
		return true
	var cell: CityGridData.CellData = job["cell"]
	var world_center: Vector3 = job["world_center"]
	var grid_data: CityGridData = job["grid_data"]
	var phase: int = job["phase"]
	job["phase"] = phase + 1
	match phase:
		0:
			ensure_initialized()
			_p8_tree_colliders.clear() # P8-7
			var root := Node3D.new()
			root.name = "CityV2_%d_%d_%d" % [cell.district, cell.gx, cell.gz]
			root.position = world_center

			# Coastal Water cell shortcut
			if cell.is_coastal_water:
				_build_coastal_water_cell(root)
				job["done"] = true
				job["root"] = root
				return true

			# 1. Road floor collision + base asphalt (or grass for off-road Suburbs/Park)
			var road_body := StaticBody3D.new()
			road_body.name = "RoadFloorCol"
			var floor_col := CollisionShape3D.new()
			floor_col.shape = _floor_col_shape
			road_body.position.y = -0.5
			road_body.add_child(floor_col)
			root.add_child(road_body)

			var base_ground := MeshInstance3D.new()
			base_ground.mesh = _asphalt_plane_mesh
			base_ground.material_override = _grass_mat if (cell.district == CityGridData.District.SUBURBS_COASTAL and cell.road_mask == 0) else _asphalt_mat
			base_ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # PERF WS-C flat ground
			base_ground.position.y = -0.05
			root.add_child(base_ground)

			var quad_centers := [
				Vector3(-29.0, 0.12, -29.0),
				Vector3(29.0, 0.12, -29.0),
				Vector3(-29.0, 0.12, 29.0),
				Vector3(29.0, 0.12, 29.0)
			]

			# 2. Quadrant pads (concrete sidewalks for urban, grass lawns for suburbs/park, minimal shoulders for highway)
			if cell.district != CityGridData.District.HIGHWAY:
				var pad_mesh := _grass_quad_mesh if cell.district == CityGridData.District.SUBURBS_COASTAL else _sidewalk_quad_mesh
				var pad_mat := _grass_mat if cell.district == CityGridData.District.SUBURBS_COASTAL else _sidewalk_mat
				for qpos in quad_centers:
					var sw := MeshInstance3D.new()
					sw.mesh = pad_mesh
					sw.material_override = pad_mat
					sw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # PERF WS-C flat pad
					sw.position = qpos
					root.add_child(sw)

					var pad_body := StaticBody3D.new()
					pad_body.name = "SidewalkPadCol"
					pad_body.position = qpos
					# Round 7 (P4): two-box L instead of the full 42x42 square —
					# the 10x10 corner of the pad nearest the cell centre (the
					# junction corner arc, where the corner planter tree stands)
					# carries NO collision, so a vehicle that clips the corner
					# rolls over the pad lip instead of wedging nose-first
					# against it (playtest traps at (9,0) and (9,11)). The
					# visual pad is unchanged; the rest of the sidewalk keeps
					# its collision for on-foot use.
					var psx := 1.0 if qpos.x > 0.0 else -1.0
					var psz := 1.0 if qpos.z > 0.0 else -1.0
					var p_col_a := CollisionShape3D.new()
					p_col_a.shape = _pad_col_shape_a
					p_col_a.position = Vector3(psx * 5.0, 0.0, 0.0)
					pad_body.add_child(p_col_a)
					var p_col_b := CollisionShape3D.new()
					p_col_b.shape = _pad_col_shape_b
					p_col_b.position = Vector3(-psx * 16.0, 0.0, psz * 5.0)
					pad_body.add_child(p_col_b)
					root.add_child(pad_body)
					_add_pad_curb_ramps(root, qpos)
			else:
				# Highway grass/gravel shoulders outside the 16m expressway
				for qpos in quad_centers:
					var sh := MeshInstance3D.new()
					sh.mesh = _grass_quad_mesh
					sh.material_override = _grass_mat
					sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # PERF WS-C flat shoulder
					sh.position = Vector3(qpos.x, 0.04, qpos.z)
					root.add_child(sh)

			# 3. Per-Cell Batched SurfaceTools (1 ArrayMesh per shared material!)
			var st_yellow := _begin_st()
			var st_white := _begin_st()
			# Item 6: prime vertex-colour format (see foliage note below)
			# so dressing tints later in the build are not dropped.
			st_white.set_color(Color.WHITE)
			var st_metal := _begin_st()
			st_metal.set_color(Color.WHITE)
			var st_concrete := _begin_st()
			st_concrete.set_color(Color.WHITE) # P6 tint format prime
			var st_tunnel := _begin_st()
			var st_led := _begin_st()
			# Prime the LED batch with a vertex colour BEFORE its first vertex
			# (same SurfaceTool format lock as the foliage batch below): Phase-A
			# light pools mark their vertices with POOL_MARKER_COLOR and the LED
			# shader keys on COLOR. White = head mode = the no-colour default.
			st_led.set_color(Color.WHITE)
			var st_green := _begin_st()
			var st_red := _begin_st()
			var st_bark := _begin_st()
			var st_leaf := _begin_st()
			# Prime the foliage batch with a vertex colour BEFORE its first vertex.
			# Phase-5 species tint via set_color() mid-build, but SurfaceTool locks
			# the vertex format from the first vertex added: if a species-0 card (or
			# a shrub tuft) lands first, the format has no ARRAY_FORMAT_COLOR and
			# every later set_color() errors out and is dropped, so species 1-3 lose
			# their tint. White is exactly the no-colour-array shader default, so
			# species 0 renders bit-identically and the tints now apply everywhere.
			st_leaf.set_color(Color.WHITE)
			var st_palm := _begin_st()
			st_palm.set_color(Color.WHITE) # P6 frond tint prime
			var st_wood := _begin_st()
			var st_c_red := _begin_st()
			var st_c_blue := _begin_st()
			var st_c_green := _begin_st()
			var st_curb := _begin_st()
			var st_tactile := _begin_st()
			var st_signs := _begin_st()
			var st_manhole := _begin_st()
			var st_hazard := _begin_st()
			var st_storefront := _begin_st()
			var st_awning := _begin_st()
			var st_banner := _begin_st() # P8-2
			var st_roof_equip := _begin_st()
			var st_balcony_glass := _begin_st()
			var st_wall_ac := _begin_st()
			var st_luxury_crown := _begin_st()
			var st_luxury_accent := _begin_st()
			var st_luxury_spire := _begin_st()

			if cell.road_mask != 0:
				_batch_road_markings(cell, st_yellow, st_white, st_metal, st_concrete, st_green, st_red, st_curb, st_tactile, st_signs, st_manhole, st_hazard)

			# Phase 4 (Streets System): pad-level groundworks — cross-band infill
			# ending the asphalt "dip" between the quadrant pads, plus street-edge
			# sidewalks for Suburbs_Coastal road cells (see _p4_street_groundworks).
			_p4_street_groundworks(root, cell, st_concrete)

			# Special Road Features: Bridges, Ramps, Tunnels, Roundabouts
			match cell.feature:
				CityGridData.RoadFeature.BRIDGE:
					_build_bridge_feature(root, cell, st_concrete, st_metal, st_yellow, st_white)
				CityGridData.RoadFeature.RAMP_ENTRY:
					_build_ramp_feature(root, cell, grid_data, st_concrete, st_metal)
				CityGridData.RoadFeature.TUNNEL:
					_build_tunnel_feature(root, cell, st_concrete, st_tunnel, st_led)
				CityGridData.RoadFeature.ROUNDABOUT:
					_build_roundabout_feature(root, st_concrete, st_bark, st_palm, st_luxury_crown, st_wood, st_metal)

			job["root"] = root
			job["quad_centers"] = quad_centers
			job["st_awning"] = st_awning
			job["st_banner"] = st_banner
			job["st_balcony_glass"] = st_balcony_glass
			job["st_bark"] = st_bark
			job["st_c_blue"] = st_c_blue
			job["st_c_green"] = st_c_green
			job["st_c_red"] = st_c_red
			job["st_concrete"] = st_concrete
			job["st_curb"] = st_curb
			job["st_green"] = st_green
			job["st_hazard"] = st_hazard
			job["st_leaf"] = st_leaf
			job["st_led"] = st_led
			job["st_luxury_accent"] = st_luxury_accent
			job["st_luxury_crown"] = st_luxury_crown
			job["st_luxury_spire"] = st_luxury_spire
			job["st_manhole"] = st_manhole
			job["st_metal"] = st_metal
			job["st_palm"] = st_palm
			job["st_red"] = st_red
			job["st_roof_equip"] = st_roof_equip
			job["st_signs"] = st_signs
			job["st_storefront"] = st_storefront
			job["st_tactile"] = st_tactile
			job["st_tunnel"] = st_tunnel
			job["st_wall_ac"] = st_wall_ac
			job["st_white"] = st_white
			job["st_wood"] = st_wood
			job["st_yellow"] = st_yellow
		1:
			var root: Node3D = job["root"]
			var quad_centers: Array = job["quad_centers"]
			var st_awning: SurfaceTool = job["st_awning"]
			var st_balcony_glass: SurfaceTool = job["st_balcony_glass"]
			var st_bark: SurfaceTool = job["st_bark"]
			var st_c_blue: SurfaceTool = job["st_c_blue"]
			var st_c_green: SurfaceTool = job["st_c_green"]
			var st_c_red: SurfaceTool = job["st_c_red"]
			var st_concrete: SurfaceTool = job["st_concrete"]
			var st_curb: SurfaceTool = job["st_curb"]
			var st_green: SurfaceTool = job["st_green"]
			var st_hazard: SurfaceTool = job["st_hazard"]
			var st_leaf: SurfaceTool = job["st_leaf"]
			var st_led: SurfaceTool = job["st_led"]
			var st_luxury_accent: SurfaceTool = job["st_luxury_accent"]
			var st_luxury_crown: SurfaceTool = job["st_luxury_crown"]
			var st_luxury_spire: SurfaceTool = job["st_luxury_spire"]
			var st_manhole: SurfaceTool = job["st_manhole"]
			var st_metal: SurfaceTool = job["st_metal"]
			var st_palm: SurfaceTool = job["st_palm"]
			var st_red: SurfaceTool = job["st_red"]
			var st_roof_equip: SurfaceTool = job["st_roof_equip"]
			var st_signs: SurfaceTool = job["st_signs"]
			var st_storefront: SurfaceTool = job["st_storefront"]
			var st_tactile: SurfaceTool = job["st_tactile"]
			var st_tunnel: SurfaceTool = job["st_tunnel"]
			var st_wall_ac: SurfaceTool = job["st_wall_ac"]
			var st_white: SurfaceTool = job["st_white"]
			var st_wood: SurfaceTool = job["st_wood"]
			var st_yellow: SurfaceTool = job["st_yellow"]
			# District Quadrant Population
			match cell.district:
				CityGridData.District.DOWNTOWN:
					_populate_downtown_quadrants(root, cell, quad_centers, st_metal, st_concrete, st_led, st_bark, st_leaf, st_wood, st_storefront, st_awning, st_roof_equip, st_balcony_glass, st_wall_ac)
				CityGridData.District.FINANCIAL:
					_populate_financial_quadrants(root, cell, quad_centers, st_metal, st_concrete, st_led, st_bark, st_leaf, st_roof_equip, st_luxury_crown, st_luxury_accent, st_luxury_spire, st_white, st_storefront, st_awning)
				CityGridData.District.INDUSTRIAL:
					_populate_industrial_quadrants(root, cell, quad_centers, st_metal, st_concrete, st_led, st_c_red, st_c_blue, st_c_green, st_roof_equip, st_wall_ac, st_bark, st_leaf)
				CityGridData.District.HIGHWAY:
					_populate_highway_corridor(root, cell, st_concrete, st_metal, st_led, st_bark, st_leaf)
				CityGridData.District.SUBURBS_COASTAL:
					_populate_suburbs_coastal_quadrants(root, cell, grid_data, quad_centers, st_metal, st_concrete, st_led, st_bark, st_leaf, st_palm, st_wood, st_storefront, st_awning, st_roof_equip, st_balcony_glass, st_wall_ac)
			# Item 6 (city realism): flower beds, hedges, railings, bins,
			# banners, plaza paving, wet/tar road patches — all appended
			# to the EXISTING per-cell batches (0 new draw calls/textures).
			_p6_city_dressing(cell, st_metal, st_white, st_leaf, st_concrete, st_bark, st_wood, job.get("st_banner", null))

		2:
			var root: Node3D = job["root"]
			var quad_centers: Array = job["quad_centers"]
			var st_awning: SurfaceTool = job["st_awning"]
			var st_balcony_glass: SurfaceTool = job["st_balcony_glass"]
			var st_bark: SurfaceTool = job["st_bark"]
			var st_c_blue: SurfaceTool = job["st_c_blue"]
			var st_c_green: SurfaceTool = job["st_c_green"]
			var st_c_red: SurfaceTool = job["st_c_red"]
			var st_concrete: SurfaceTool = job["st_concrete"]
			var st_curb: SurfaceTool = job["st_curb"]
			var st_green: SurfaceTool = job["st_green"]
			var st_hazard: SurfaceTool = job["st_hazard"]
			var st_leaf: SurfaceTool = job["st_leaf"]
			var st_led: SurfaceTool = job["st_led"]
			var st_luxury_accent: SurfaceTool = job["st_luxury_accent"]
			var st_luxury_crown: SurfaceTool = job["st_luxury_crown"]
			var st_luxury_spire: SurfaceTool = job["st_luxury_spire"]
			var st_manhole: SurfaceTool = job["st_manhole"]
			var st_metal: SurfaceTool = job["st_metal"]
			var st_palm: SurfaceTool = job["st_palm"]
			var st_red: SurfaceTool = job["st_red"]
			var st_roof_equip: SurfaceTool = job["st_roof_equip"]
			var st_signs: SurfaceTool = job["st_signs"]
			var st_storefront: SurfaceTool = job["st_storefront"]
			var st_tactile: SurfaceTool = job["st_tactile"]
			var st_tunnel: SurfaceTool = job["st_tunnel"]
			var st_wall_ac: SurfaceTool = job["st_wall_ac"]
			var st_white: SurfaceTool = job["st_white"]
			var st_wood: SurfaceTool = job["st_wood"]
			var st_yellow: SurfaceTool = job["st_yellow"]
			job["static_rng"] = _populate_static_curbside_vehicles(root, cell, 1, null)
		3:
			var root: Node3D = job["root"]
			_populate_static_curbside_vehicles(root, cell, 2, job.get("static_rng", null))

		4:
			var root: Node3D = job["root"]
			var quad_centers: Array = job["quad_centers"]
			var st_awning: SurfaceTool = job["st_awning"]
			var st_balcony_glass: SurfaceTool = job["st_balcony_glass"]
			var st_bark: SurfaceTool = job["st_bark"]
			var st_c_blue: SurfaceTool = job["st_c_blue"]
			var st_c_green: SurfaceTool = job["st_c_green"]
			var st_c_red: SurfaceTool = job["st_c_red"]
			var st_concrete: SurfaceTool = job["st_concrete"]
			var st_curb: SurfaceTool = job["st_curb"]
			var st_green: SurfaceTool = job["st_green"]
			var st_hazard: SurfaceTool = job["st_hazard"]
			var st_leaf: SurfaceTool = job["st_leaf"]
			var st_led: SurfaceTool = job["st_led"]
			var st_luxury_accent: SurfaceTool = job["st_luxury_accent"]
			var st_luxury_crown: SurfaceTool = job["st_luxury_crown"]
			var st_luxury_spire: SurfaceTool = job["st_luxury_spire"]
			var st_manhole: SurfaceTool = job["st_manhole"]
			var st_metal: SurfaceTool = job["st_metal"]
			var st_palm: SurfaceTool = job["st_palm"]
			var st_red: SurfaceTool = job["st_red"]
			var st_roof_equip: SurfaceTool = job["st_roof_equip"]
			var st_signs: SurfaceTool = job["st_signs"]
			var st_storefront: SurfaceTool = job["st_storefront"]
			var st_tactile: SurfaceTool = job["st_tactile"]
			var st_tunnel: SurfaceTool = job["st_tunnel"]
			var st_wall_ac: SurfaceTool = job["st_wall_ac"]
			var st_white: SurfaceTool = job["st_white"]
			var st_wood: SurfaceTool = job["st_wood"]
			var st_yellow: SurfaceTool = job["st_yellow"]
			# Commit Per-Cell Batches with LOD Visibility Ranges (first half)
			_commit_batch(root, st_yellow, _yellow_line_mat, "Batch_YellowLines", 210.0)
			_commit_batch(root, st_white, _white_line_mat, "Batch_WhiteLines", 210.0)
			_commit_batch(root, st_concrete, _concrete_mat, "Batch_ConcreteStructures", 450.0)
			_commit_batch(root, st_tunnel, _tunnel_dark_mat, "Batch_TunnelInterior", 420.0)
			_commit_batch(root, st_metal, _metal_mat, "Batch_MetalFurniture", 200.0)
			_commit_batch(root, st_led, _lamp_led_mat, "Batch_StreetLampLEDs", 200.0)
			_commit_batch(root, st_green, _sig_green_mat, "Batch_SignalGreen", 180.0)
			_commit_batch(root, st_red, _sig_red_mat, "Batch_SignalRed", 180.0)
			_commit_batch(root, st_bark, _bark_mat, "Batch_TreeTrunks", 260.0)
			_commit_batch(root, st_leaf, _leaf_cutout_mat, "Batch_TreeFoliage", 240.0)
			_commit_batch(root, st_palm, _palm_frond_mat, "Batch_PalmFronds", 260.0)
			_commit_batch(root, st_wood, _wood_mat, "Batch_Benches", 170.0)
			_commit_batch(root, st_c_red, _container_red_mat, "Batch_ContainersRed", 360.0)
			_commit_batch(root, st_c_blue, _container_blue_mat, "Batch_ContainersBlue", 360.0)
		5:
			var root: Node3D = job["root"]
			var quad_centers: Array = job["quad_centers"]
			var st_awning: SurfaceTool = job["st_awning"]
			var st_balcony_glass: SurfaceTool = job["st_balcony_glass"]
			var st_bark: SurfaceTool = job["st_bark"]
			var st_c_blue: SurfaceTool = job["st_c_blue"]
			var st_c_green: SurfaceTool = job["st_c_green"]
			var st_c_red: SurfaceTool = job["st_c_red"]
			var st_concrete: SurfaceTool = job["st_concrete"]
			var st_curb: SurfaceTool = job["st_curb"]
			var st_green: SurfaceTool = job["st_green"]
			var st_hazard: SurfaceTool = job["st_hazard"]
			var st_leaf: SurfaceTool = job["st_leaf"]
			var st_led: SurfaceTool = job["st_led"]
			var st_luxury_accent: SurfaceTool = job["st_luxury_accent"]
			var st_luxury_crown: SurfaceTool = job["st_luxury_crown"]
			var st_luxury_spire: SurfaceTool = job["st_luxury_spire"]
			var st_manhole: SurfaceTool = job["st_manhole"]
			var st_metal: SurfaceTool = job["st_metal"]
			var st_palm: SurfaceTool = job["st_palm"]
			var st_red: SurfaceTool = job["st_red"]
			var st_roof_equip: SurfaceTool = job["st_roof_equip"]
			var st_signs: SurfaceTool = job["st_signs"]
			var st_storefront: SurfaceTool = job["st_storefront"]
			var st_tactile: SurfaceTool = job["st_tactile"]
			var st_tunnel: SurfaceTool = job["st_tunnel"]
			var st_wall_ac: SurfaceTool = job["st_wall_ac"]
			var st_white: SurfaceTool = job["st_white"]
			var st_wood: SurfaceTool = job["st_wood"]
			var st_yellow: SurfaceTool = job["st_yellow"]
			# Commit Per-Cell Batches (second half)
			_commit_batch(root, st_c_green, _container_green_mat, "Batch_ContainersGreen", 360.0)
			_commit_batch(root, st_curb, _curb_mat, "Batch_StreetCurbs", 210.0)
			_commit_batch(root, st_tactile, _tactile_mat, "Batch_TactilePaving", 150.0)
			_commit_batch(root, st_signs, _traffic_sign_mat, "Batch_TrafficSigns", 190.0)
			_commit_batch(root, st_manhole, _manhole_mat, "Batch_ManholesAndDrains", 140.0)
			_commit_batch(root, st_hazard, _hazard_curb_mat, "Batch_HazardCurbs", 180.0)
			_commit_batch(root, st_storefront, _storefront_mat, "Batch_Storefronts", 220.0)
			_commit_batch(root, st_awning, _awning_mat, "Batch_Awnings", 190.0)
			if job.has("st_banner"):
				_commit_batch(root, job["st_banner"], _banner_mat, "Batch_Banners", 170.0) # P8-2
			_commit_batch(root, st_roof_equip, _roof_equip_mat, "Batch_RooftopEquipment", 260.0)
			_commit_batch(root, st_balcony_glass, _balcony_glass_mat, "Batch_BalconyGlass", 200.0)
			_commit_batch(root, st_wall_ac, _wall_ac_mat, "Batch_WallACUnits", 150.0)
			_commit_batch(root, st_luxury_crown, _luxury_crown_mat, "Batch_LuxuryCrown", 360.0)
			_commit_batch(root, st_luxury_accent, _luxury_accent_mat, "Batch_LuxuryAccent", 300.0)
			_commit_batch(root, st_luxury_spire, _luxury_spire_mat, "Batch_LuxurySpire", 440.0)
			_p8_flush_tree_colliders(root) # P8-7 planter/trunk collision
			job["done"] = true
			return true
	return false

## P8-7: planters/trees were visual-only, so the bike could ride into
## a planter and wedge against the trunk (Ashraf photo). One static
## body per cell carries every planter box + trunk cylinder recorded
## during this cell's build; shapes are shared/cached by size.
var _p8_shape_cache: Dictionary = {}
func _p8_flush_tree_colliders(root: Node3D) -> void:
	if _p8_tree_colliders.is_empty():
		return
	var body := StaticBody3D.new()
	body.name = "PlanterTreeColliders"
	for entry in _p8_tree_colliders:
		var pos: Vector3 = entry[0]
		var col := CollisionShape3D.new()
		if entry[1] is Vector3:
			var size: Vector3 = entry[1]
			var key := "b" + str(size)
			if not _p8_shape_cache.has(key):
				var bs := BoxShape3D.new()
				bs.size = size
				_p8_shape_cache[key] = bs
			col.shape = _p8_shape_cache[key]
			col.position = pos + Vector3(0, size.y * 0.5, 0)
		else:
			var radius := float(entry[1])
			var key2 := "c" + str(radius)
			if not _p8_shape_cache.has(key2):
				var cs := CylinderShape3D.new()
				cs.radius = radius
				cs.height = 3.2
				_p8_shape_cache[key2] = cs
			col.shape = _p8_shape_cache[key2]
			col.position = pos + Vector3(0, 1.6, 0)
		body.add_child(col)
	root.add_child(body)
	_p8_tree_colliders.clear()

## P10 WS2: one sloped kerb-ramp collider. edge = pad edge line,
## dir = outward normal (axis-aligned), length along the edge.
func _add_curb_ramp(body: StaticBody3D, edge_centre: Vector3,
		dir: Vector3, length: float) -> void:
	var col := CollisionShape3D.new()
	col.shape = _curb_ramp_shape_42 if length > 37.0 else \
		(_curb_ramp_shape_32 if length > 24.0 else \
		(_curb_ramp_shape_16 if length > 12.0 else _curb_ramp_shape_10))
	var ang := atan2(0.24, 1.6)
	# Basis columns: width axis (outward + down the slope), surface
	# normal, length axis along the kerb. Top of the wedge is flush
	# with the pad top (0.24) at the edge line, ~0 at 1.6 m out.
	var w_axis := dir * cos(ang) - Vector3.UP * sin(ang)
	var n_axis := dir * sin(ang) + Vector3.UP * cos(ang)
	var l_axis := w_axis.cross(n_axis)
	col.transform = Transform3D(Basis(w_axis, n_axis, l_axis),
		edge_centre + dir * 0.8 + Vector3(0, 0.07, 0))
	body.add_child(col)

## Ramps on all four pad edges. Inner (road-facing) edges skip the
## 10 m junction-corner cut so the corner arc stays collision-free
## exactly as the Round-7 L-collider intended.
func _add_pad_curb_ramps(root: Node3D, qpos: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = "CurbRamps"
	var psx := 1.0 if qpos.x > 0.0 else -1.0
	var psz := 1.0 if qpos.z > 0.0 else -1.0
	# Inner edges (facing the cell-centre roads), 32 m, offset away
	# from the cut corner.
	_add_curb_ramp(body, Vector3(qpos.x - psx * 21.0, 0, qpos.z + psz * 5.0),
		Vector3(-psx, 0, 0), 32.0)
	_add_curb_ramp(body, Vector3(qpos.x + psx * 5.0, 0, qpos.z - psz * 21.0),
		Vector3(0, 0, -psz), 32.0)
	# Outer edges (cell boundary: neighbour may be road/water).
	_add_curb_ramp(body, Vector3(qpos.x + psx * 21.0, 0, qpos.z),
		Vector3(psx, 0, 0), 42.0)
	_add_curb_ramp(body, Vector3(qpos.x, 0, qpos.z + psz * 21.0),
		Vector3(0, 0, psz), 42.0)
	# P10 Phase 2A curb-wedge leftover (WS3: hero wedges northbound at
	# z=-167.6, x 558.6-566, Financial avenue): the L-collider's 10x10
	# junction-corner cut leaves two INNER notch edges with no ramp --
	# box B's road-facing end (world z=-168 on the spawn pad) and box
	# A's road-facing side (x=568). Crossing the cut at road height
	# then meeting either 0.24 m vertical face wedged the hero (and
	# would scrape vehicles). Ramp both notch edges like every other
	# pad edge; visual unchanged.
	_add_curb_ramp(body, Vector3(qpos.x - psx * 16.0, 0, qpos.z - psz * 11.0),
		Vector3(0, 0, -psz), 10.0)
	_add_curb_ramp(body, Vector3(qpos.x - psx * 11.0, 0, qpos.z - psz * 16.0),
		Vector3(-psx, 0, 0), 10.0)
	root.add_child(body)

func _build_coastal_water_cell(root: Node3D) -> void:
	var water := MeshInstance3D.new()
	water.name = "CoastalWater"
	water.mesh = _water_plane_mesh
	water.material_override = _water_mat
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # PERF WS-C flat water
	water.position.y = -0.35
	root.add_child(water)

	# Boundary barrier so vehicles cannot drive into deep water.
	# P10 WS2: in the sea_wall group like every other deep-water
	# edge, so the hero can swim past it (it was a 3.5 m invisible
	# wall that also trapped the hero on foot).
	var body := StaticBody3D.new()
	body.name = "WaterCol"
	body.add_to_group("sea_wall")
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(CityGridData.CELL_SIZE, 2.6, CityGridData.CELL_SIZE)
	col.shape = shape
	body.position.y = 0.8
	body.add_child(col)
	root.add_child(body)

func _begin_st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st

const _DETAIL_BATCHES := ["Batch_TreeFoliage", "Batch_PalmFronds", "Batch_TreeTrunks",
	"Batch_MetalFurniture", "Batch_Benches", "Batch_WhiteLines", "Batch_YellowLines",
	"Batch_StreetCurbs", "Batch_TactilePaving", "Batch_TrafficSigns", "Batch_ManholesAndDrains",
	"Batch_HazardCurbs", "Batch_Awnings", "Batch_BalconyGlass", "Batch_WallACUnits",
	"Batch_StreetLampLEDs", "Batch_SignalGreen", "Batch_SignalRed", "Batch_Storefronts",
	"Batch_PromenadeBollards", "Batch_CoastalUmbrellas", "Batch_CoastalPalmsFrond",
	"Batch_CoastalPalmsBark", "Batch_MarinaPalmsFrond", "Batch_BeachPalmsFrond",
	"Batch_OutskirtTreesFrond", "Batch_OutskirtTreesBark", "Batch_TurnaroundBollards"]

# P9-WS3 task 5 (tree pop-in): vegetation batches are exempt from
# dressing range cuts on every tier. Their range is measured from the
# CELL CENTRE (batch origin), so the old 240 m foliage / 260 m trunk
# ranges (132 m on Low) hid whole cells of trees well inside the
# 5x5 load window / 7x7 unload window -- trees popped in behind the
# hero as cell centres crossed the range. 520 m covers the farthest
# resident cell centre (~495 m diagonal at unload) with a fade margin.
const _VEG_BATCHES := ["Batch_TreeFoliage", "Batch_PalmFronds",
	"Batch_TreeTrunks", "Batch_CoastalPalmsFrond", "Batch_CoastalPalmsBark",
	"Batch_MarinaPalmsFrond", "Batch_MarinaPalmsBark",
	"Batch_BeachPalmsFrond", "Batch_BeachPalmsBark",
	"Batch_OutskirtTreesFrond", "Batch_OutskirtTreesBark",
	"Dressing_PalmFronds", "Dressing_PalmBark", "Row_PalmFronds", "Row_PalmBark"]
const _VEG_VIS_END := 520.0

# PERF WS-C (HD620): batches whose geometry is flat paint/paving,
# emissive lenses, thin facade dressing or ground slabs cast no
# readable shadow at street level, but every one was redrawn into
# the directional shadow cascades (High: 4 splits to 190 m). Turning
# these OFF removes roughly half the per-cell shadow casters; the
# batches that ground the street (concrete structures, metal
# furniture/lamp posts, trees/palms, containers, crowns/spires,
# yachts, umbrellas, benches/wood) keep casting, as do procedural
# buildings, hero and vehicles (GLB buildings already cast OFF).
const _NO_SHADOW_BATCHES := ["Batch_YellowLines", "Batch_WhiteLines",
	"Batch_StreetLampLEDs", "Batch_SignalGreen", "Batch_SignalRed",
	"Batch_TactilePaving", "Batch_ManholesAndDrains", "Batch_HazardCurbs",
	"Batch_StreetCurbs", "Batch_TrafficSigns", "Batch_Awnings",
	"Batch_BalconyGlass", "Batch_WallACUnits", "Batch_Banners",
	"Batch_Storefronts", "Batch_RooftopEquipment", "Batch_LuxuryAccent",
	"Batch_TunnelInterior", "Batch_MarinaLanterns", "Batch_MarinaAccents",
	"Batch_MarinaQuay", "Batch_MarinaDecks", "Batch_Boardwalk",
	"Batch_Promenade", "Batch_CoastalSand", "Batch_WetSandShore",
	"Batch_TurnaroundPlaza", "Batch_PromenadeBollards",
	"Batch_CoastalBollards", "Batch_TurnaroundBollards"]

static func dressing_vis_scale(node_name: String) -> float:
	if node_name in _VEG_BATCHES:
		return 1.0 # P9-WS3: vegetation range is never tier-cut
	# Detail batches shed range fully on Low; structural batches less.
	if node_name in _DETAIL_BATCHES or node_name.begins_with("Dressing_") or node_name.begins_with("Row_"):
		return dressing_range_scale
	return lerpf(1.0, dressing_range_scale, 0.45)

func _commit_batch(root: Node3D, st: SurfaceTool, mat: Material, node_name: String, vis_end: float = 0.0) -> void:
	var mesh := st.commit()
	if mesh.get_surface_count() > 0:
		var mi := MeshInstance3D.new()
		mi.name = node_name
		mi.mesh = mesh
		mi.material_override = mat
		if node_name in _NO_SHADOW_BATCHES:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if vis_end > 0.0:
			var eff_end := vis_end
			if node_name in _VEG_BATCHES:
				eff_end = maxf(vis_end, _VEG_VIS_END) # P9-WS3 task 5
				mi.visibility_range_end_margin = 60.0
				mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			elif node_name in _DETAIL_BATCHES or node_name in ["Batch_RooftopEquipment",
					"Batch_LuxuryAccent", "Batch_MarinaLanterns", "Batch_MarinaAccents"]:
				# (ground batches -- boardwalk/sand/quay/plaza -- never
				# fade: a dithered hole in the ground reads as void)
				# PERF WS-C: detail ranges are measured from the CELL
				# CENTRE, so a hard cut pops a whole cell of dressing.
				# A 35 m self-fade (same mechanism the vegetation
				# batches already use) turns the tightened ranges
				# below into a fade instead of a pop at street level.
				mi.visibility_range_end_margin = 35.0
				mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			mi.set_meta("p6_vis_base", eff_end)
			mi.visibility_range_end = eff_end * dressing_vis_scale(node_name)
		root.add_child(mi)

# ==============================================================================
# ROAD MARKINGS, INTERSECTIONS, BRIDGES, RAMPS, TUNNELS, ROUNDABOUTS
# ==============================================================================

func _batch_road_markings(cell: CityGridData.CellData, st_y: SurfaceTool, st_w: SurfaceTool, st_m: SurfaceTool, st_c: SurfaceTool, st_g: SurfaceTool, st_r: SurfaceTool, st_curb: SurfaceTool, st_tactile: SurfaceTool, st_signs: SurfaceTool, st_manhole: SurfaceTool, st_hazard: SurfaceTool) -> void:
	var arm_mid := CENTER_HALF + (HALF_CELL - CENTER_HALF) * 0.5
	var has_n := (cell.road_mask & CityGridData.DIR_N) != 0
	var has_s := (cell.road_mask & CityGridData.DIR_S) != 0
	var has_e := (cell.road_mask & CityGridData.DIR_E) != 0
	var has_w := (cell.road_mask & CityGridData.DIR_W) != 0
	var is_junc := (cell.feature == CityGridData.RoadFeature.CROSSROAD or cell.feature == CityGridData.RoadFeature.T_JUNCTION or cell.feature == CityGridData.RoadFeature.ROUNDABOUT)

	if has_n: _append_arm_road_enhanced(st_y, st_w, st_manhole, Vector3(0.0, 0.015, -arm_mid), 0.0, is_junc, cell.district)
	if has_s: _append_arm_road_enhanced(st_y, st_w, st_manhole, Vector3(0.0, 0.015, arm_mid), 0.0, is_junc, cell.district)
	if has_e: _append_arm_road_enhanced(st_y, st_w, st_manhole, Vector3(arm_mid, 0.015, 0.0), 90.0, is_junc, cell.district)
	if has_w: _append_arm_road_enhanced(st_y, st_w, st_manhole, Vector3(-arm_mid, 0.015, 0.0), 90.0, is_junc, cell.district)

	# Phase 4: centre-line continuity across the cell-centre band. The
	# arm renderer covers |coord| 8..50 only, so through roads broke
	# their double-yellow centre line (and the 10 m lane-dash pattern)
	# at every cell centre, and corner centrelines stopped short of
	# the bend. Fill the centre band for through pairs — STRAIGHT
	# cells and the through direction of T-junctions (crossroads keep
	# the standard open junction box) — and connect corner bends.
	if cell.feature == CityGridData.RoadFeature.STRAIGHT or cell.feature == CityGridData.RoadFeature.T_JUNCTION:
		if has_e and has_w:
			for dx in [-0.18, 0.18]:
				_add_flat_quad(st_y, Vector3(0.0, 0.015, dx), 0.15, 16.0, 90.0)
			for cx in [-4.0, 4.0]:
				for lx in [-3.65, 3.65]:
					_add_flat_quad(st_w, Vector3(cx, 0.015, lx), 0.15, 3.5, 90.0)
		if has_n and has_s:
			for dx in [-0.18, 0.18]:
				_add_flat_quad(st_y, Vector3(dx, 0.015, 0.0), 0.15, 16.0, 0.0)
			for cz in [-4.0, 4.0]:
				for lz in [-3.65, 3.65]:
					_add_flat_quad(st_w, Vector3(lz, 0.015, cz), 0.15, 3.5, 0.0)
	elif cell.feature == CityGridData.RoadFeature.CORNER:
		var sn := -1.0 if has_n else 1.0
		var se := 1.0 if has_e else -1.0
		for o in [-0.18, 0.18]:
			_add_flat_quad(st_y, Vector3(o, 0.015, sn * 4.0), 0.15, 8.0, 0.0)
			_add_flat_quad(st_y, Vector3(se * 4.0, 0.015, o), 0.15, 8.0, 90.0)

	# 2. 3D Beveled Curbs, Pedestrian Ramps & Hazard Corners
	_batch_cell_curbs_and_ramps(cell, st_curb, st_tactile, st_hazard, is_junc)

	# 3. Intersections: Traffic Lights & Street Signs
	if is_junc:
		_append_traffic_light_enhanced(st_m, st_g, st_r, Vector3(-9.2, 0.24, -9.2), 0.0)
		_append_traffic_light_enhanced(st_m, st_g, st_r, Vector3(9.2, 0.24, 9.2), 180.0)
		_append_street_signpost(st_m, st_signs, Vector3(-9.4, 0.24, -14.5), 0.0, StreetTextureGen.UV_STOP)
		_append_street_signpost(st_m, st_signs, Vector3(9.4, 0.24, 14.5), 180.0, StreetTextureGen.UV_STREET_NAME)
		_append_street_signpost(st_m, st_signs, Vector3(-14.5, 0.24, 9.4), 90.0, StreetTextureGen.UV_CROSSWALK)
		_append_fire_hydrant(st_hazard, st_m, Vector3(-9.4, 0.24, -12.0))
	elif cell.feature == CityGridData.RoadFeature.STRAIGHT:
		var rot_sign := 0.0 if not _is_ew_road(cell) else 90.0
		var p_sign := Vector3(-9.4, 0.24, 0.0) if not _is_ew_road(cell) else Vector3(0.0, 0.24, -9.4)
		_append_street_signpost(st_m, st_signs, p_sign, rot_sign, StreetTextureGen.UV_SPEED_50)
		var p_name := Vector3(9.4, 0.24, 0.0) if not _is_ew_road(cell) else Vector3(0.0, 0.24, 9.4)
		_append_street_signpost(st_m, st_signs, p_name, rot_sign + 180.0, StreetTextureGen.UV_STREET_NAME)

func _append_arm_road_enhanced(st_y: SurfaceTool, st_w: SurfaceTool, st_manhole: SurfaceTool, pos: Vector3, rot_y: float, is_junc: bool, _district: int) -> void:
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), pos)
	# 1. Double Solid Yellow Centerline
	for dx in [-0.18, 0.18]:
		_add_flat_quad(st_y, xf * Vector3(dx, 0.0, 0.0), 0.15, 42.0, rot_y)
	# 2. Outer Solid White Fog Lines (Road Edge Borders)
	for fx in [-7.30, 7.30]:
		_add_flat_quad(st_w, xf * Vector3(fx, 0.0, 0.0), 0.16, 42.0, rot_y)
	# 3. Broken White Lane Dividers
	for dz in [-15.0, -5.0, 5.0, 15.0]:
		for lx in [-3.65, 3.65]:
			_add_flat_quad(st_w, xf * Vector3(lx, 0.0, dz), 0.15, 3.5, rot_y)
	# 4. Storm Drain Grates in Gutter
	for gx in [-7.60, 7.60]:
		_append_drain_grate(st_manhole, xf * Vector3(gx, 0.005, -12.0), rot_y)
		_append_drain_grate(st_manhole, xf * Vector3(gx, 0.005, 12.0), rot_y)
	# 5. Sewer Manhole Cover
	_append_manhole_cover(st_manhole, xf * Vector3(-3.65, 0.005, 0.0))
	# 6. Stop Bar, Crosswalk & Road Arrows
	if is_junc:
		var stop_z := -16.2 if pos.z > 0.0 or pos.x < 0.0 else 16.2
		var cw_z := -18.5 if pos.z > 0.0 or pos.x < 0.0 else 18.5
		# Stop Bar
		_add_flat_quad(st_w, xf * Vector3(3.65, 0.006, stop_z), 6.8, 0.45, rot_y)
		# Zebra Stripes
		for cx in range(-5, 6):
			_add_flat_quad(st_w, xf * Vector3(float(cx) * 1.25, 0.005, cw_z), 0.60, 3.2, rot_y)
		# Road Arrows
		var arr_z := stop_z + (8.5 if stop_z < 0.0 else -8.5)
		var arr_rot := rot_y + (0.0 if stop_z < 0.0 else 180.0)
		_add_straight_arrow(st_w, xf * Vector3(5.2, 0.006, arr_z), arr_rot)
		_add_turn_arrow(st_w, xf * Vector3(1.8, 0.006, arr_z), arr_rot, true)

func _batch_cell_curbs_and_ramps(_cell: CityGridData.CellData, st_curb: SurfaceTool, st_tactile: SurfaceTool, st_hazard: SurfaceTool, is_junc: bool) -> void:
	for qx: float in [-1.0, 1.0]:
		for qz: float in [-1.0, 1.0]:
			var cx: float = qx * 7.95
			var cz: float = qz * 7.95
			# Along Z-axis (running z = 8 to 50)
			if is_junc:
				_add_textured_box_xf(st_curb, Transform3D.IDENTITY, Vector3(cx, 0.10, qz * 13.0), Vector3(0.28, 0.20, 9.6))
				_add_textured_box_xf(st_curb, Transform3D.IDENTITY, Vector3(cx, 0.04, qz * 18.5), Vector3(0.28, 0.08, 2.4))
				_add_textured_box_xf(st_tactile, Transform3D.IDENTITY, Vector3(cx + qx * 0.8, 0.245, qz * 18.5), Vector3(1.2, 0.01, 2.4))
				_add_textured_box_xf(st_curb, Transform3D.IDENTITY, Vector3(cx, 0.10, qz * 34.8), Vector3(0.28, 0.20, 30.4))
			else:
				_add_textured_box_xf(st_curb, Transform3D.IDENTITY, Vector3(cx, 0.10, qz * 29.0), Vector3(0.28, 0.20, 42.0))
				
			# Along X-axis (running x = 8 to 50)
			if is_junc:
				_add_textured_box_xf(st_curb, Transform3D.IDENTITY, Vector3(qx * 13.0, 0.10, cz), Vector3(9.6, 0.20, 0.28))
				_add_textured_box_xf(st_curb, Transform3D.IDENTITY, Vector3(qx * 18.5, 0.04, cz), Vector3(2.4, 0.08, 0.28))
				_add_textured_box_xf(st_tactile, Transform3D.IDENTITY, Vector3(qx * 18.5, 0.245, cz + qz * 0.8), Vector3(2.4, 0.01, 1.2))
				_add_textured_box_xf(st_curb, Transform3D.IDENTITY, Vector3(qx * 34.8, 0.10, cz), Vector3(30.4, 0.20, 0.28))
			else:
				_add_textured_box_xf(st_curb, Transform3D.IDENTITY, Vector3(qx * 29.0, 0.10, cz), Vector3(42.0, 0.20, 0.28))

			# Corner Hazard Striping at intersection corner
			_add_textured_box_xf(st_hazard, Transform3D.IDENTITY, Vector3(cx, 0.10, cz), Vector3(0.60, 0.20, 0.60))

func _append_traffic_light_enhanced(st_m: SurfaceTool, st_g: SurfaceTool, st_r: SurfaceTool, pos: Vector3, rot_y: float) -> void:
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), pos)
	_add_box_xf(st_m, xf, Vector3(0.0, 0.35, 0.0), Vector3(0.55, 0.70, 0.55))
	_add_box_xf(st_m, xf, Vector3(0.0, 3.2, 0.0), Vector3(0.28, 5.8, 0.28))
	_add_box_xf(st_m, xf, Vector3(2.6, 5.8, 0.0), Vector3(5.6, 0.18, 0.18))
	_add_box_xf(st_m, xf, Vector3(4.8, 5.5, 0.0), Vector3(0.48, 1.25, 0.40))
	_add_box_xf(st_g, xf, Vector3(4.8, 5.15, 0.21), Vector3(0.24, 0.24, 0.06))
	_add_box_xf(st_r, xf, Vector3(4.8, 5.85, 0.21), Vector3(0.24, 0.24, 0.06))
	_add_box_xf(st_m, xf, Vector3(0.0, 2.4, 0.18), Vector3(0.32, 0.65, 0.24))
	_add_box_xf(st_r, xf, Vector3(0.0, 2.58, 0.31), Vector3(0.18, 0.18, 0.04))
	_add_box_xf(st_g, xf, Vector3(0.0, 2.22, 0.31), Vector3(0.18, 0.18, 0.04))

func _append_street_signpost(st_m: SurfaceTool, st_signs: SurfaceTool, pos: Vector3, rot_y: float, uv_rect: Rect2) -> void:
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), pos)
	_add_box_xf(st_m, xf, Vector3(0.0, 1.4, 0.0), Vector3(0.08, 2.8, 0.08))
	_add_box_xf(st_m, xf, Vector3(0.0, 0.04, 0.0), Vector3(0.25, 0.08, 0.25))
	_add_box_xf(st_m, xf, Vector3(0.0, 2.35, -0.02), Vector3(0.68, 0.68, 0.04))
	_add_sign_quad(st_signs, xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 2.35, 0.01)), 0.65, 0.65, uv_rect)

func _append_coastal_lantern(st_m: SurfaceTool, st_led: SurfaceTool, pos: Vector3, rot_y: float) -> void:
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), pos)
	_add_box_xf(st_m, xf, Vector3(0.0, 0.45, 0.0), Vector3(0.50, 0.90, 0.50))
	_add_tapered_cylinder(st_m, pos + Vector3(0.0, 0.90, 0.0), 0.18, 0.11, 4.8, 6, false)
	_add_box_xf(st_m, xf, Vector3(0.65, 5.75, 0.0), Vector3(1.4, 0.10, 0.10))
	_add_box_xf(st_m, xf, Vector3(0.40, 5.45, 0.0), Vector3(0.70, 0.10, 0.10))
	_add_box_xf(st_m, xf, Vector3(1.30, 5.85, 0.0), Vector3(0.48, 0.12, 0.48))
	_add_box_xf(st_m, xf, Vector3(1.30, 5.35, 0.0), Vector3(0.36, 0.10, 0.36))
	_add_box_xf(st_led, xf, Vector3(1.30, 5.58, 0.0), Vector3(0.32, 0.42, 0.32))
	# Phase A: small warm pool under the lantern head (same LED batch).
	_append_light_pool(st_led, xf * Vector3(1.30, 0.035, 0.0), rot_y, Vector2(2.6, 3.2))

func _append_fire_hydrant(st_hazard: SurfaceTool, st_m: SurfaceTool, pos: Vector3) -> void:
	var xf := Transform3D.IDENTITY.translated(pos)
	_add_box_xf(st_hazard, xf, Vector3(0.0, 0.32, 0.0), Vector3(0.32, 0.64, 0.32))
	_add_box_xf(st_hazard, xf, Vector3(0.0, 0.68, 0.0), Vector3(0.24, 0.12, 0.24))
	_add_box_xf(st_m, xf, Vector3(-0.20, 0.42, 0.0), Vector3(0.12, 0.12, 0.12))
	_add_box_xf(st_m, xf, Vector3(0.20, 0.42, 0.0), Vector3(0.12, 0.12, 0.12))
	_add_box_xf(st_m, xf, Vector3(0.0, 0.42, 0.20), Vector3(0.14, 0.14, 0.12))

func _append_drain_grate(st_manhole: SurfaceTool, pos: Vector3, rot_y: float) -> void:
	_add_textured_flat_quad(st_manhole, pos, 0.40, 0.60, rot_y) # PROF22 wsC

func _append_manhole_cover(st_manhole: SurfaceTool, pos: Vector3) -> void:
	_add_textured_flat_quad(st_manhole, pos, 0.42, 0.42, 0.0) # PROF23 wsC smaller still

func _add_straight_arrow(st_w: SurfaceTool, center: Vector3, rot_y: float) -> void:
	var b := Basis(Vector3.UP, deg_to_rad(rot_y))
	_add_flat_quad(st_w, center + b * Vector3(0.0, 0.0, 0.4), 0.32, 2.4, rot_y)
	_add_flat_quad(st_w, center + b * Vector3(-0.35, 0.0, -1.0), 0.32, 1.1, rot_y + 35.0)
	_add_flat_quad(st_w, center + b * Vector3(0.35, 0.0, -1.0), 0.32, 1.1, rot_y - 35.0)

func _add_turn_arrow(st_w: SurfaceTool, center: Vector3, rot_y: float, turn_left: bool) -> void:
	var b := Basis(Vector3.UP, deg_to_rad(rot_y))
	var s := -1.0 if turn_left else 1.0
	_add_flat_quad(st_w, center + b * Vector3(0.0, 0.0, 0.6), 0.32, 1.8, rot_y)
	_add_flat_quad(st_w, center + b * Vector3(s * 0.45, 0.0, -0.3), 1.0, 0.32, rot_y + (s * 30.0))
	_add_flat_quad(st_w, center + b * Vector3(s * 1.1, 0.0, -0.45), 0.32, 0.9, rot_y + (s * 75.0))
	_add_flat_quad(st_w, center + b * Vector3(s * 0.95, 0.0, -0.85), 0.32, 0.9, rot_y + (s * 15.0))

func _add_sign_quad(st: SurfaceTool, xf: Transform3D, w: float, h: float, uv_rect: Rect2) -> void:
	var hw := w * 0.5; var hh := h * 0.5
	var p0: Vector3 = xf * Vector3(-hw, -hh, 0.0)
	var p1: Vector3 = xf * Vector3(hw, -hh, 0.0)
	var p2: Vector3 = xf * Vector3(hw, hh, 0.0)
	var p3: Vector3 = xf * Vector3(-hw, hh, 0.0)
	st.set_normal((xf.basis * Vector3(0, 0, 1)).normalized())
	st.set_uv(Vector2(uv_rect.position.x, uv_rect.end.y)); st.add_vertex(p0)
	st.set_uv(Vector2(uv_rect.end.x, uv_rect.position.y)); st.add_vertex(p2)
	st.set_uv(Vector2(uv_rect.end.x, uv_rect.end.y)); st.add_vertex(p1)
	st.set_uv(Vector2(uv_rect.position.x, uv_rect.end.y)); st.add_vertex(p0)
	st.set_uv(Vector2(uv_rect.position.x, uv_rect.position.y)); st.add_vertex(p3)
	st.set_uv(Vector2(uv_rect.end.x, uv_rect.position.y)); st.add_vertex(p2)

func _is_ew_road(cell: CityGridData.CellData) -> bool:
	return (cell.road_mask & (CityGridData.DIR_E | CityGridData.DIR_W)) != 0 and (cell.road_mask & (CityGridData.DIR_N | CityGridData.DIR_S)) == 0

# ==============================================================================
# PHASE 4 (STREETS SYSTEM) — GROUNDWORKS: cross-band infill + suburb sidewalks
# ==============================================================================

var _p4_grass_strip_mesh: ArrayMesh = null
var _p4_infill_shapes: Dictionary = {}

## Shared collider shape for one infill/sidewalk segment (cached per
## size; shapes are shared across all cells, like the pad shapes).
func _p4_get_infill_shape(size: Vector3) -> BoxShape3D:
	var key := "%d,%d,%d" % [int(size.x * 10.0), int(size.y * 10.0), int(size.z * 10.0)]
	if _p4_infill_shapes.has(key):
		return _p4_infill_shapes[key]
	var shp := BoxShape3D.new()
	shp.size = size
	_p4_infill_shapes[key] = shp
	return shp

## Emits a five-face box (no bottom — same winding/UV pattern as
## _add_textured_box_xf) into a batch, with the TOP face's UVs
## world-scaled for _concrete_mat (uv1_scale 6): one texture repeat
## per 5.25 m, the density the quadrant pads show through
## _sidewalk_mat (uv1_scale 8 over 0..1 BoxMesh UVs across 42 m).
func _p4_append_paved_box(st: SurfaceTool, center: Vector3, size: Vector3) -> void:
	var hx := size.x * 0.5; var hy := size.y * 0.5; var hz := size.z * 0.5
	var u_span := size.x / 31.5
	var v_span := size.z / 31.5
	var faces := [
		[Vector3(0,0,1),  Vector3(-hx,-hy, hz), Vector3( hx,-hy, hz), Vector3( hx, hy, hz), Vector3(-hx, hy, hz)],
		[Vector3(0,0,-1), Vector3( hx,-hy,-hz), Vector3(-hx,-hy,-hz), Vector3(-hx, hy,-hz), Vector3( hx, hy,-hz)],
		[Vector3(1,0,0),  Vector3( hx,-hy, hz), Vector3( hx,-hy,-hz), Vector3( hx, hy,-hz), Vector3( hx, hy, hz)],
		[Vector3(-1,0,0), Vector3(-hx,-hy,-hz), Vector3(-hx,-hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, hy,-hz)],
		[Vector3(0,1,0),  Vector3(-hx, hy, hz), Vector3( hx, hy, hz), Vector3( hx, hy,-hz), Vector3(-hx, hy,-hz)]
	]
	for fi in range(faces.size()):
		var f: Array = faces[fi]
		st.set_normal(f[0])
		var p0: Vector3 = center + f[1]
		var p1: Vector3 = center + f[2]
		var p2: Vector3 = center + f[3]
		var p3: Vector3 = center + f[4]
		if fi == 4:
			st.set_uv(Vector2(0.0, v_span)); st.add_vertex(p0)
			st.set_uv(Vector2(u_span, 0.0)); st.add_vertex(p2)
			st.set_uv(Vector2(u_span, v_span)); st.add_vertex(p1)
			st.set_uv(Vector2(0.0, v_span)); st.add_vertex(p0)
			st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(p3)
			st.set_uv(Vector2(u_span, 0.0)); st.add_vertex(p2)
		else:
			st.set_uv(Vector2(0, 1)); st.add_vertex(p0)
			st.set_uv(Vector2(1, 0)); st.add_vertex(p2)
			st.set_uv(Vector2(1, 1)); st.add_vertex(p1)
			st.set_uv(Vector2(0, 1)); st.add_vertex(p0)
			st.set_uv(Vector2(0, 0)); st.add_vertex(p3)
			st.set_uv(Vector2(1, 0)); st.add_vertex(p2)

## Grass twin of the One-Street sidewalk strip mesh (42 x 0.22 x 16 m,
## grass-pad height), built with the same face helper and UV
## convention (0..1 across 42 m — the density the grass pads show
## through _grass_mat). Fills the asphalt trench bands of
## Suburbs_Coastal road cells so the lawns read at one level.
func _p4_get_grass_strip_mesh() -> ArrayMesh:
	if _p4_grass_strip_mesh != null:
		return _p4_grass_strip_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hx := 21.0
	var hy := 0.11
	var hz := 8.0
	_fin_strip_face(st, Vector3.UP,
		Vector3(-hx, hy, hz), Vector3(hx, hy, hz), Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz),
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, -16.0 / 42.0), Vector2(0.0, -16.0 / 42.0))
	_fin_strip_face(st, Vector3(0, 0, 1),
		Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz), Vector3(hx, hy, hz), Vector3(-hx, hy, hz),
		Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0))
	_fin_strip_face(st, Vector3(0, 0, -1),
		Vector3(hx, -hy, -hz), Vector3(-hx, -hy, -hz), Vector3(-hx, hy, -hz), Vector3(hx, hy, -hz),
		Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0))
	_fin_strip_face(st, Vector3(1, 0, 0),
		Vector3(hx, -hy, hz), Vector3(hx, -hy, -hz), Vector3(hx, hy, -hz), Vector3(hx, hy, hz),
		Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0))
	_fin_strip_face(st, Vector3(-1, 0, 0),
		Vector3(-hx, -hy, -hz), Vector3(-hx, -hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, hy, -hz),
		Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0))
	_p4_grass_strip_mesh = st.commit()
	return _p4_grass_strip_mesh

## Phase 4 groundworks, called once per standard cell from build_cell:
##  1. Cross-band infill. The four quadrant pads leave the cell-centre
##     cross bands (16 m wide, between the pads) at base-asphalt
##     height — the "dip" the One-Street pilot fixed for its two
##     avenue cells. Every band whose direction carries NO road arm
##     is raised to pad height: concrete (batched, zero extra draw
##     calls) in the urban districts, grass strips in Suburbs_Coastal
##     road cells (off-road suburb cells are grass throughout and
##     have no dip). The One-Street pilot cells keep their own
##     strips — their E/W bands are skipped here, never doubled.
##  2. Suburbs street-edge sidewalks: a 3.1 m concrete strip along
##     every road frontage of a Suburbs_Coastal road cell (quadrant
##     segments + a centre segment where no perpendicular road
##     crosses), so houses, shops and hotels front a sidewalk
##     instead of the carriageway.
## Highway cells (grass shoulders by design) and the special-feature
## cells (bridge/ramp/tunnel/roundabout own their centre bands) are
## excluded. Coastal-edge suburb cells skip the seaward side — the
## promenade strip owns it (CoastalCellBuilder promenade pass).
func _p4_street_groundworks(root: Node3D, cell: CityGridData.CellData, st_c: SurfaceTool) -> void:
	if cell.district == CityGridData.District.HIGHWAY:
		return
	match cell.feature:
		CityGridData.RoadFeature.BRIDGE, CityGridData.RoadFeature.RAMP_ENTRY, CityGridData.RoadFeature.TUNNEL, CityGridData.RoadFeature.ROUNDABOUT:
			return
	var has_n := (cell.road_mask & CityGridData.DIR_N) != 0
	var has_s := (cell.road_mask & CityGridData.DIR_S) != 0
	var has_e := (cell.road_mask & CityGridData.DIR_E) != 0
	var has_w := (cell.road_mask & CityGridData.DIR_W) != 0
	var is_suburb := cell.district == CityGridData.District.SUBURBS_COASTAL
	var col_specs: Array = [] # entries: [position, shape size, rotate 90°]

	# ---- 1. Cross-band infill (bands: 0=N, 1=S, 2=E, 3=W) ----
	var band_missing := [not has_n, not has_s, not has_e, not has_w]
	var band_pos := [Vector3(0.0, 0.12, -29.0), Vector3(0.0, 0.12, 29.0), Vector3(29.0, 0.12, 0.0), Vector3(-29.0, 0.12, 0.0)]
	var band_ns := [true, true, false, false] # long axis runs along Z
	for b in range(4):
		if not band_missing[b]:
			continue
		if cell.gx == 15 and (cell.gz == 7 or cell.gz == 8) and b >= 2:
			continue # One-Street pilot strips already fill these bands
		if is_suburb and ((b == 0 and cell.gz == 0) or (b == 2 and cell.gx == 19)):
			continue # seaward band belongs to the promenade/beach build
		var pos: Vector3 = band_pos[b]
		if is_suburb:
			if cell.road_mask == 0:
				continue # grass base throughout — no trench to fill
			var strip := MeshInstance3D.new()
			strip.name = "LawnInfillStrip"
			strip.mesh = _p4_get_grass_strip_mesh()
			strip.material_override = _grass_mat
			strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # PERF WS-C flat lawn strip
			strip.position = pos
			if band_ns[b]:
				strip.rotation_degrees.y = 90.0
			root.add_child(strip)
			col_specs.append([pos, Vector3(42.0, 0.22, 16.0), band_ns[b]])
		else:
			var size := Vector3(16.0, 0.24, 42.0) if band_ns[b] else Vector3(42.0, 0.24, 16.0)
			_p4_append_paved_box(st_c, pos, size)
			col_specs.append([pos, Vector3(42.0, 0.24, 16.0), band_ns[b]])

	# ---- 2. Suburbs street-edge sidewalks ----
	if is_suburb and cell.road_mask != 0:
		if has_e or has_w:
			for sz in [-1.0, 1.0]:
				if sz < 0.0 and cell.gz == 0:
					continue # promenade side
				_p4_append_paved_box(st_c, Vector3(-29.0, 0.25, sz * 9.55), Vector3(42.0, 0.08, 3.1))
				_p4_append_paved_box(st_c, Vector3(29.0, 0.25, sz * 9.55), Vector3(42.0, 0.08, 3.1))
				if not has_n and not has_s:
					_p4_append_paved_box(st_c, Vector3(0.0, 0.25, sz * 9.55), Vector3(16.0, 0.08, 3.1))
					col_specs.append([Vector3(0.0, 0.24, sz * 9.55), Vector3(16.0, 0.10, 3.1), false])
		if has_n or has_s:
			var both := has_e or has_w
			for sx in [-1.0, 1.0]:
				if sx > 0.0 and cell.gx == 19:
					continue # promenade side
				if both:
					# The E/W strips already cover the corner squares.
					_p4_append_paved_box(st_c, Vector3(sx * 9.55, 0.25, -30.55), Vector3(3.1, 0.08, 38.9))
					_p4_append_paved_box(st_c, Vector3(sx * 9.55, 0.25, 30.55), Vector3(3.1, 0.08, 38.9))
				else:
					_p4_append_paved_box(st_c, Vector3(sx * 9.55, 0.25, -29.0), Vector3(3.1, 0.08, 42.0))
					_p4_append_paved_box(st_c, Vector3(sx * 9.55, 0.25, 29.0), Vector3(3.1, 0.08, 42.0))
					_p4_append_paved_box(st_c, Vector3(sx * 9.55, 0.25, 0.0), Vector3(3.1, 0.08, 16.0))
					col_specs.append([Vector3(sx * 9.55, 0.24, 0.0), Vector3(3.1, 0.10, 16.0), false])

	# ---- Colliders: one pad-style body per cell ----
	if not col_specs.is_empty():
		var body := StaticBody3D.new()
		body.name = "StreetInfillCol"
		for spec in col_specs:
			var col := CollisionShape3D.new()
			col.shape = _p4_get_infill_shape(spec[1])
			col.position = spec[0]
			if bool(spec[2]):
				col.rotation_degrees.y = 90.0
			body.add_child(col)
			# P10 WS2: kerb ramps on the long edges of raised infill
			# bands (same 0.24 m lip as the quadrant pads).
			var sz: Vector3 = spec[1]
			if sz.y > 0.15 and sz.x >= 40.0:
				var c: Vector3 = spec[0]
				if bool(spec[2]): # long axis along Z
					_add_curb_ramp(body, Vector3(c.x - 8.0, 0, c.z),
						Vector3(-1, 0, 0), 42.0)
					_add_curb_ramp(body, Vector3(c.x + 8.0, 0, c.z),
						Vector3(1, 0, 0), 42.0)
				else:
					_add_curb_ramp(body, Vector3(c.x, 0, c.z - 8.0),
						Vector3(0, 0, -1), 42.0)
					_add_curb_ramp(body, Vector3(c.x, 0, c.z + 8.0),
						Vector3(0, 0, 1), 42.0)
		root.add_child(body)

## Phase 4: the road-side lot fence of a street-addressed suburb
## house, emitted in the house frame (local +Z = street side) at the
## legacy fence height, in three segments leaving openings where the
## front walkway (local x 0, 4.2 m wide) and the garage driveway
## (local x 7.2, 5.6 m wide) cross it.
func _p4_front_fence(st_wd: SurfaceTool, v_xf: Transform3D) -> void:
	_add_box_xf(st_wd, v_xf, Vector3(-10.65, 0.40, 17.5), Vector3(16.7, 0.85, 0.28))
	_add_box_xf(st_wd, v_xf, Vector3(3.25, 0.40, 17.5), Vector3(1.9, 0.85, 0.28))
	_add_box_xf(st_wd, v_xf, Vector3(14.6, 0.40, 17.5), Vector3(8.8, 0.85, 0.28))

func _build_bridge_feature(root: Node3D, cell: CityGridData.CellData, st_c: SurfaceTool, st_m: SurfaceTool, st_y: SurfaceTool, st_w: SurfaceTool) -> void:
	var rot_y := 90.0 if _is_ew_road(cell) else 0.0
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), Vector3.ZERO)
	var elev := cell.elevation if cell.elevation > 0.1 else 5.5

	# Elevated concrete deck + girder beams
	_add_box_xf(st_c, xf, Vector3(0.0, elev - 0.35, 0.0), Vector3(17.2, 0.7, 100.0))
	for gx_off in [-6.5, 0.0, 6.5]:
		_add_box_xf(st_c, xf, Vector3(gx_off, elev - 1.1, 0.0), Vector3(1.1, 0.9, 100.0))
	# Piers
	for pz in [-32.0, 32.0]:
		for px in [-5.8, 5.8]:
			_add_box_xf(st_c, xf, Vector3(px, (elev - 1.2) * 0.5, pz), Vector3(1.6, elev - 1.2, 2.2))
	# Side guardrails
	for sx in [-8.1, 8.1]:
		_add_box_xf(st_c, xf, Vector3(sx, elev + 0.55, 0.0), Vector3(0.55, 1.1, 100.0))
		_add_box_xf(st_m, xf, Vector3(sx, elev + 1.25, 0.0), Vector3(0.18, 0.3, 100.0))

	# Deck asphalt markings
	_add_flat_quad(st_y, xf * Vector3(-0.18, elev + 0.02, 0.0), 0.16, 98.0, rot_y)
	_add_flat_quad(st_y, xf * Vector3(0.18, elev + 0.02, 0.0), 0.16, 98.0, rot_y)
	for dz in range(-40, 44, 12):
		for lx in [-4.0, 4.0]:
			_add_flat_quad(st_w, xf * Vector3(lx, elev + 0.02, float(dz)), 0.16, 4.5, rot_y)

	# Bridge deck collision
	var b_body := StaticBody3D.new()
	b_body.name = "BridgeDeckCol"
	b_body.add_to_group("cam_passthrough") # chase cam must not clamp on it (selftest fix)
	b_body.rotation_degrees.y = rot_y
	var col := CollisionShape3D.new()
	var shp := BoxShape3D.new()
	shp.size = Vector3(17.2, 0.7, 100.0)
	col.shape = shp
	b_body.position = Vector3(0.0, elev - 0.35, 0.0)
	b_body.add_child(col)
	root.add_child(b_body)

func _build_ramp_feature(root: Node3D, cell: CityGridData.CellData, grid_data: CityGridData, st_c: SurfaceTool, st_m: SurfaceTool) -> void:
	# Determine which neighbor has the BRIDGE so the high end points toward it
	var ramp_rot := 0.0 # +Z is high by default
	if grid_data:
		var n := grid_data.get_cell(cell.gx, cell.gz - 1)
		var s := grid_data.get_cell(cell.gx, cell.gz + 1)
		var e := grid_data.get_cell(cell.gx + 1, cell.gz)
		var w := grid_data.get_cell(cell.gx - 1, cell.gz)
		if n and n.feature == CityGridData.RoadFeature.BRIDGE: ramp_rot = 180.0
		elif s and s.feature == CityGridData.RoadFeature.BRIDGE: ramp_rot = 0.0
		elif e and e.feature == CityGridData.RoadFeature.BRIDGE: ramp_rot = 90.0
		elif w and w.feature == CityGridData.RoadFeature.BRIDGE: ramp_rot = -90.0

	var elev := 5.5
	var ramp_len := 100.0
	var slope_ang := atan2(elev, ramp_len)
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(ramp_rot)), Vector3.ZERO)
	# Sloped deck mesh (10 stepped-smooth segments for clean visuals + exact angled collision)
	var segs := 5
	var seg_l := ramp_len / float(segs)
	for i in range(segs):
		var t0 := float(i) / float(segs)
		var t1 := float(i + 1) / float(segs)
		var h_mid := (t0 + t1) * 0.5 * elev
		var z_mid := -50.0 + (t0 + t1) * 0.5 * ramp_len
		var seg_xf := xf * Transform3D(Basis(Vector3.RIGHT, -slope_ang), Vector3(0.0, h_mid - 0.3, z_mid))
		_add_box_xf(st_c, seg_xf, Vector3.ZERO, Vector3(16.6, 0.6, seg_l + 0.4))
		for sx in [-8.0, 8.0]:
			_add_box_xf(st_m, seg_xf, Vector3(sx, 0.65, 0.0), Vector3(0.3, 0.9, seg_l + 0.4))

	# Smooth continuous sloped BoxShape3D collision
	var r_body := StaticBody3D.new()
	r_body.name = "RampDeckCol"
	r_body.add_to_group("cam_passthrough") # chase cam must not clamp on it (selftest fix)
	var col := CollisionShape3D.new()
	var shp := BoxShape3D.new()
	shp.size = Vector3(16.6, 0.6, sqrt(ramp_len * ramp_len + elev * elev))
	col.shape = shp
	r_body.transform = xf * Transform3D(Basis(Vector3.RIGHT, -slope_ang), Vector3(0.0, elev * 0.5 - 0.3, 0.0))
	r_body.add_child(col)
	# Selftest fix (2026-12-09): solid embankment under the sloped deck.
	# The deck slab used to float with open air beneath it. A car that
	# left the road axis could drive in under the slab's low edge and
	# wedge there at full throttle — speedometer at max, zero movement,
	# camera trapped against the slab (reproduced in a real play
	# session at the (5,2) ramp). Fill the under-ramp space with a
	# concrete embankment (visual + collision, top glued to the deck
	# underside, bottom buried) so the ramp behaves as a solid
	# earthwork from every side; the driving surface on top is
	# unchanged.
	var emb_len := sqrt(ramp_len * ramp_len + elev * elev)
	_add_box_xf(st_c, xf * Transform3D(Basis(Vector3.RIGHT, -slope_ang), Vector3(0.0, elev * 0.5 - 0.3 - 3.8, 0.0)), Vector3.ZERO, Vector3(16.6, 7.1, emb_len))
	var emb_col := CollisionShape3D.new()
	var emb_shp := BoxShape3D.new()
	emb_shp.size = Vector3(16.6, 7.1, emb_len)
	emb_col.shape = emb_shp
	emb_col.position = Vector3(0.0, -3.8, 0.0)
	r_body.add_child(emb_col)
	root.add_child(r_body)

func _build_tunnel_feature(root: Node3D, cell: CityGridData.CellData, st_c: SurfaceTool, st_t: SurfaceTool, st_led: SurfaceTool) -> void:
	var rot_y := 90.0 if _is_ew_road(cell) else 0.0
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), Vector3.ZERO)

	# Side walls + roof slab + portals
	for sx in [-8.6, 8.6]:
		_add_box_xf(st_t, xf, Vector3(sx, 3.2, 0.0), Vector3(1.2, 6.4, 98.0))
	_add_box_xf(st_t, xf, Vector3(0.0, 6.7, 0.0), Vector3(18.4, 1.0, 98.0))
	# Concrete exterior portals at both ends
	for pz in [-48.5, 48.5]:
		_add_box_xf(st_c, xf, Vector3(0.0, 7.2, pz), Vector3(20.0, 2.2, 2.8))
		_add_box_xf(st_c, xf, Vector3(-9.2, 3.6, pz), Vector3(1.6, 7.2, 2.8))
		_add_box_xf(st_c, xf, Vector3(9.2, 3.6, pz), Vector3(1.6, 7.2, 2.8))
	# Overhead tunnel LED strips
	for lz in range(-40, 44, 16):
		_add_box_xf(st_led, xf, Vector3(0.0, 6.12, float(lz)), Vector3(3.6, 0.12, 1.8))

	# Tunnel side wall collisions
	for sx in [-8.6, 8.6]:
		var w_body := StaticBody3D.new()
		w_body.rotation_degrees.y = rot_y
		var col := CollisionShape3D.new()
		var shp := BoxShape3D.new()
		shp.size = Vector3(1.2, 6.4, 98.0)
		col.shape = shp
		w_body.position = xf * Vector3(sx, 3.2, 0.0)
		w_body.add_child(col)
		root.add_child(w_body)

func _build_roundabout_feature(root: Node3D, st_c: SurfaceTool, st_bark: SurfaceTool, st_palm: SurfaceTool, st_crown: SurfaceTool, st_wd: SurfaceTool, st_m: SurfaceTool) -> void:
	# Grand Tourist Plaza & Fountain with Egyptian-inspired modern obelisk monument
	# Outer stepped travertine/stone curb ring
	_add_textured_box_xf(st_c, Transform3D.IDENTITY, Vector3(0.0, 0.22, 0.0), Vector3(13.2, 0.44, 13.2))
	_add_textured_box_xf(st_c, Transform3D(Basis(Vector3.UP, deg_to_rad(45.0)), Vector3.ZERO), Vector3(0.0, 0.22, 0.0), Vector3(13.2, 0.44, 13.2))
	# Inner raised fountain rim
	_add_textured_box_xf(st_c, Transform3D.IDENTITY, Vector3(0.0, 0.56, 0.0), Vector3(7.6, 0.36, 7.6))
	# Central tapered Egyptian-inspired modern obelisk + gold pyramidion cap
	_add_box_xf(st_c, Transform3D.IDENTITY, Vector3(0.0, 1.4, 0.0), Vector3(2.8, 1.6, 2.8))
	_add_tapered_cylinder(st_c, Vector3(0.0, 2.2, 0.0), 1.05, 0.52, 8.5, 4, true)
	_add_tapered_cylinder(st_crown, Vector3(0.0, 10.7, 0.0), 0.55, 0.04, 1.6, 4, false)
	# Fountain water surface (lightweight single MeshInstance3D)
	var pool_mi := MeshInstance3D.new()
	var pool_mesh := CylinderMesh.new()
	pool_mesh.top_radius = 4.6
	pool_mesh.bottom_radius = 4.6
	pool_mesh.height = 0.14
	pool_mi.mesh = pool_mesh
	pool_mi.material_override = _water_mat
	pool_mi.position = Vector3(0.0, 0.68, 0.0)
	pool_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(pool_mi)
	# 4 corner palms & perimeter plaza benches
	for p_off in [Vector3(-4.6, 0.44, -4.6), Vector3(4.6, 0.44, -4.6), Vector3(-4.6, 0.44, 4.6), Vector3(4.6, 0.44, 4.6)]:
		_append_palm_tree(st_bark, st_palm, p_off, 0.95)
	for b_ang in [0.0, 90.0, 180.0, 270.0]:
		var b_pos := Basis(Vector3.UP, deg_to_rad(b_ang)) * Vector3(0.0, 0.44, 5.8)
		_append_bench(st_wd, st_m, b_pos, b_ang)

	var body := StaticBody3D.new()
	body.name = "RoundaboutIslandCol"
	var col := CollisionShape3D.new()
	var shp := CylinderShape3D.new()
	# P10 WS2: was r=7.2/h=2.4 — an invisible bulge past the 6.6 m
	# flat sides of the plaza ring and 1.7 m above its rim.
	shp.radius = 6.6
	shp.height = 1.6
	col.shape = shp
	body.position.y = 0.8
	body.add_child(col)
	root.add_child(body)

# ==============================================================================
# DISTRICT 1: DOWNTOWN (Commercial, Shopfronts, Balconies, Realistic Trees)
# ==============================================================================


# ==============================================================================
# PROGRAM 6 PHASE 3 — BUILDING FACADE DETAIL PASS
# Batched overlays at measured footprints (GLB towers) + richer
# storefronts. No new materials/draw calls/colliders; Atlanta and
# district identity untouched. Density-gated extras for Low tier.
# ==============================================================================

const _P234_SHUTTERS: Array[Color] = [Color(0.16, 0.42, 0.44), Color(0.62, 0.30, 0.20), Color(0.20, 0.28, 0.48), Color(0.30, 0.44, 0.28)]
const _P234_BANDS: Array[Color] = [Color(0.96, 0.94, 0.90), Color(0.72, 0.60, 0.52), Color(0.80, 0.84, 0.88), Color(0.62, 0.70, 0.76)] # P7-5 stone/slate bands

## Horizontal band around a footprint (4 thin boxes, concrete tint).
func _p234_band(st_c: SurfaceTool, centre: Vector3, size: Vector3, y: float, protrude: float, h: float, tint: Color) -> void:
	st_c.set_color(tint)
	var hx := size.x * 0.5 + protrude
	var hz := size.z * 0.5 + protrude
	_add_box_xf(st_c, Transform3D.IDENTITY, centre + Vector3(0.0, y, hz), Vector3(size.x + protrude * 2.0, h, protrude * 2.0))
	_add_box_xf(st_c, Transform3D.IDENTITY, centre + Vector3(0.0, y, -hz), Vector3(size.x + protrude * 2.0, h, protrude * 2.0))
	_add_box_xf(st_c, Transform3D.IDENTITY, centre + Vector3(hx, y, 0.0), Vector3(protrude * 2.0, h, size.z + protrude * 2.0))
	_add_box_xf(st_c, Transform3D.IDENTITY, centre + Vector3(-hx, y, 0.0), Vector3(protrude * 2.0, h, size.z + protrude * 2.0))
	st_c.set_color(Color.WHITE)

## Facade detail for a GLB/procedural block at qpos with footprint
## size (x,z) and height size.y. sx/sz = quadrant signs (street faces
## are the inner -sx / -sz faces). seed_i varies palette/balconies.
func _p234_facade_detail(st_c: SurfaceTool, st_m: SurfaceTool, st_bglass: SurfaceTool, st_ac: SurfaceTool, qpos: Vector3, size: Vector3, sx: float, sz: float, seed_i: int) -> void:
	var top := size.y
	if top < 9.0:
		return
	# P7-6 contact AO: soft dark apron grounding the building.
	st_c.set_color(Color(0.58, 0.59, 0.58))
	_add_flat_quad(st_c, qpos + Vector3(0.0, 0.03, 0.0), size.x + 2.4, size.z + 2.4, 0.0)
	st_c.set_color(Color(0.70, 0.71, 0.70))
	_add_flat_quad(st_c, qpos + Vector3(0.0, 0.04, 0.0), size.x + 1.2, size.z + 1.2, 0.0)
	st_c.set_color(Color.WHITE)
	var band_col: Color = _P234_BANDS[absi(seed_i) % 4]
	var shut_col: Color = _P234_SHUTTERS[absi(seed_i / 2) % 4]
	# Grime/plinth band at street level + string courses + cornice.
	_p234_band(st_c, qpos, size, 0.85, 0.07, 1.5, Color(0.52, 0.50, 0.48))
	if top > 15.0:
		_p234_band(st_c, qpos, size, top * 0.40, 0.14, 0.34, band_col)
	if top > 22.0:
		_p234_band(st_c, qpos, size, top * 0.68, 0.14, 0.34, band_col)
	_p234_band(st_c, qpos, size, top - 0.55, 0.26, 0.55, band_col)
	# Corner pilasters (street corners only, cheaper + most visible).
	st_c.set_color(band_col * 0.94)
	for cx in [-sx]:
		for cz in [-sz, sz]:
			_add_box_xf(st_c, Transform3D.IDENTITY, qpos + Vector3(cx * (size.x * 0.5 + 0.06), top * 0.5, cz * (size.z * 0.5 + 0.06)), Vector3(0.62, top - 1.2, 0.62))
	st_c.set_color(Color.WHITE)
	# Balconies + shutters + AC on the two street faces.
	var levels: Array[float] = []
	if top > 13.0: levels.append(8.6)
	if top > 20.0 and dressing_density > 0.6: levels.append(14.8)
	for li in range(levels.size()):
		var ly: float = levels[li]
		for face in range(2):
			var along_x := face == 1  # face0 = inner-x (bays along z), face1 = inner-z (bays along x)
			var span: float = size.z if not along_x else size.x
			for bay in [-0.26, 0.26]:
				var off: float = bay * span
				var slab_c: Vector3 = qpos + (Vector3(off, ly, -sz * (size.z * 0.5 + 0.85)) if along_x else Vector3(-sx * (size.x * 0.5 + 0.85), ly, off))
				var slab_sz: Vector3 = Vector3(4.6, 0.30, 1.7) if along_x else Vector3(1.7, 0.30, 4.6)
				st_c.set_color(band_col)
				_add_box_xf(st_c, Transform3D.IDENTITY, slab_c, slab_sz)
				st_c.set_color(Color.WHITE)
				# Glass railing panel + metal top rail on the outer edge.
				var rail_c: Vector3 = slab_c + (Vector3(0.0, 0.62, -sz * 0.78) if along_x else Vector3(-sx * 0.78, 0.62, 0.0))
				var rail_xf := Transform3D(Basis(Vector3.UP, deg_to_rad(0.0 if along_x else 90.0)), rail_c)
				_add_vertical_wall_quad_uv(st_bglass, rail_xf, Vector3.ZERO, 4.6, 0.95, Rect2(0, 0, 1, 1))
				_add_box_xf(st_m, Transform3D.IDENTITY, rail_c + Vector3(0.0, 0.52, 0.0), Vector3(4.7, 0.07, 0.09) if along_x else Vector3(0.09, 0.07, 4.7))
				# FIX WS-E window depth: projecting sill + header bars
				# over each balcony bay window (batched, no new draws).
				st_c.set_color(band_col.lightened(0.18))
				var sill_c: Vector3 = qpos + (Vector3(off, ly + 0.42, -sz * (size.z * 0.5 + 0.14)) if along_x else Vector3(-sx * (size.x * 0.5 + 0.14), ly + 0.42, off))
				_add_box_xf(st_c, Transform3D.IDENTITY, sill_c, Vector3(2.6, 0.12, 0.28) if along_x else Vector3(0.28, 0.12, 2.6))
				var head_c: Vector3 = sill_c + Vector3(0.0, 2.45, 0.0)
				_add_box_xf(st_c, Transform3D.IDENTITY, head_c, Vector3(2.6, 0.16, 0.28) if along_x else Vector3(0.28, 0.16, 2.6))
				st_c.set_color(Color.WHITE)
				# Shutters flanking the implied window behind the balcony.
				if dressing_density > 0.45:
					st_c.set_color(shut_col)
					for so in [-1.55, 1.55]:
						var sh_c: Vector3 = qpos + (Vector3(off + so, ly + 1.55, -sz * (size.z * 0.5 + 0.09)) if along_x else Vector3(-sx * (size.x * 0.5 + 0.09), ly + 1.55, off + so))
						_add_box_xf(st_c, Transform3D.IDENTITY, sh_c, Vector3(0.62, 2.3, 0.12) if along_x else Vector3(0.12, 2.3, 0.62))
					st_c.set_color(Color.WHITE)
	# P4-A rainwater downpipes on the two street corners + shoe bend.
	for cz2 in [-sz, sz]:
		var dp := qpos + Vector3(-sx * (size.x * 0.5 + 0.16), top * 0.5, cz2 * (size.z * 0.5 - 0.55))
		_add_box_xf(st_m, Transform3D.IDENTITY, dp, Vector3(0.14, top - 1.0, 0.14))
		_add_box_xf(st_m, Transform3D.IDENTITY, Vector3(dp.x - sx * 0.14, 0.55, dp.z), Vector3(0.42, 0.14, 0.14))
	# Wall AC units on inner-x face (one per level, offset from bays).
	if st_ac != null:
		for li in range(levels.size()):
			var ac_pos := qpos + Vector3(-sx * (size.x * 0.5 + 0.30), levels[li] + 2.6, 0.0)
			_add_box_xf(st_m, Transform3D.IDENTITY, ac_pos + Vector3(0.0, -0.42, 0.0), Vector3(0.55, 0.10, 1.0))
			var ac_xf := Transform3D(Basis(Vector3.UP, deg_to_rad(90.0 if sx < 0.0 else -90.0)), ac_pos)
			_add_vertical_wall_quad_uv(st_ac, ac_xf, Vector3.ZERO, 1.1, 0.78, Rect2(0, 0, 1, 1))

## P8-B1 roof silhouettes: deterministic per quadrant, batched into the
## concrete batch (vertex-tinted), zero new draw calls. Variants:
## 0 parapet+penthouse, 1 pitched, 2 dome, 3 spire, 4 stepped crown.
func _p8_roof_variant(st_c: SurfaceTool, qpos: Vector3, top_y: float, w: float, seed_i: int) -> void:
	var variant := absi(seed_i * 2654435761 >> 8) % 5
	var roof_cols := [Color(0.50, 0.32, 0.24), Color(0.32, 0.36, 0.42),
		Color(0.34, 0.47, 0.45), Color(0.25, 0.26, 0.29), Color(0.66, 0.58, 0.47)] # P4-A weathered, no cartoon teal
	var col: Color = roof_cols[variant]
	var y := top_y + 0.24
	match variant:
		0:
			_p6_tint_box(st_c, Transform3D.IDENTITY, Vector3(qpos.x, y + 0.35, qpos.z),
				Vector3(w * 0.96, 0.7, w * 0.96), col.lightened(0.25))
			_p6_tint_box(st_c, Transform3D.IDENTITY, Vector3(qpos.x - w * 0.14, y + 1.7, qpos.z + w * 0.10),
				Vector3(w * 0.42, 2.2, w * 0.40), col)
		1:
			var slab_w := w * 0.62
			for side in [-1.0, 1.0]:
				var xf := Transform3D(Basis(Vector3(0, 0, 1), side * 0.62),
					Vector3(qpos.x + side * w * 0.24, y + w * 0.16, qpos.z))
				_p6_tint_box(st_c, xf, Vector3.ZERO, Vector3(slab_w, 0.35, w * 0.98), col)
			_p6_tint_box(st_c, Transform3D.IDENTITY, Vector3(qpos.x, y + w * 0.30, qpos.z),
				Vector3(0.7, 0.5, w * 0.98), col.darkened(0.25))
		2:
			_p6_tint_box(st_c, Transform3D.IDENTITY, Vector3(qpos.x, y + 0.8, qpos.z),
				Vector3(w * 0.62, 1.6, w * 0.62), col.lightened(0.35))
			st_c.set_color(col)
			_add_tapered_cylinder(st_c, Vector3(qpos.x, y + 1.6, qpos.z), w * 0.30, w * 0.20, w * 0.16, 12)
			_add_tapered_cylinder(st_c, Vector3(qpos.x, y + 1.6 + w * 0.16, qpos.z), w * 0.20, 0.4, w * 0.18, 12)
			st_c.set_color(Color.WHITE)
			_p6_tint_box(st_c, Transform3D.IDENTITY, Vector3(qpos.x, y + 2.0 + w * 0.36, qpos.z),
				Vector3(0.55, 1.6, 0.55), Color(0.85, 0.70, 0.34))
		3:
			_p6_tint_box(st_c, Transform3D.IDENTITY, Vector3(qpos.x, y + 1.1, qpos.z),
				Vector3(w * 0.44, 2.2, w * 0.44), col.lightened(0.2))
			st_c.set_color(col)
			_add_tapered_cylinder(st_c, Vector3(qpos.x, y + 2.2, qpos.z), w * 0.17, 0.25, w * 0.52, 4)
			st_c.set_color(Color.WHITE)
		_:
			_p6_tint_box(st_c, Transform3D.IDENTITY, Vector3(qpos.x, y + 0.9, qpos.z),
				Vector3(w * 0.72, 1.8, w * 0.72), col)
			_p6_tint_box(st_c, Transform3D.IDENTITY, Vector3(qpos.x, y + 2.5, qpos.z),
				Vector3(w * 0.48, 1.6, w * 0.48), col.lightened(0.18))
			_p6_tint_box(st_c, Transform3D.IDENTITY, Vector3(qpos.x, y + 3.9, qpos.z),
				Vector3(w * 0.26, 1.4, w * 0.26), col.lightened(0.36))

func _populate_downtown_quadrants(root: Node3D, cell: CityGridData.CellData, quad_centers: Array, st_m: SurfaceTool, st_c: SurfaceTool, st_led: SurfaceTool, st_bark: SurfaceTool, st_leaf: SurfaceTool, st_wd: SurfaceTool, st_store: SurfaceTool, st_awn: SurfaceTool, st_roof: SurfaceTool, st_bglass: SurfaceTool, st_ac: SurfaceTool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = cell.seed_val

	for i in range(quad_centers.size()):
		var qpos: Vector3 = quad_centers[i]
		var style_id := (cell.gx * 2 + cell.gz + i) % 7
		var variant := rng.randi() % 2
		var rot_y := float((i + cell.gx + cell.gz) % 4) * 90.0

		var is_interactive := (cell.gx == 8 and cell.gz == 8 and (i == 0 or i == 1))

		# Phase 2 pilot (Downtown only): use the real Kenney building GLB with its
		# true geometric detail. Falls back to the procedural mesh if the GLB is
		# unavailable, so Downtown never loses a building.
		var lib_cat := BuildingLib.pick_category_for_cell(cell.gx, cell.gz, i)
		var lib_key := BuildingLib.pick_key_for_cell(cell.gx, cell.gz, i, variant)
		var built: Dictionary = BuildingLib.build_building_node(lib_key, 460.0, CityGridData.District.DOWNTOWN, cell.gx, cell.gz, i)
		var top_y := 20.0
		if not built.is_empty():
			var b_root: Node3D = built["node"]
			var b_size: Vector3 = built["size"]
			b_root.position = Vector3(qpos.x, 0.24, qpos.z)
			b_root.rotation_degrees.y = rot_y
			# Tag the node with its architectural category + source GLB key so the
			# classification is observable from the scene tree (validation/reporting).
			b_root.set_meta("asset_category", BuildingLib.get_category_name(lib_cat))
			b_root.set_meta("asset_key", lib_key)
			root.add_child(b_root)
			top_y = b_size.y
			# P6-3 facade detail at the measured GLB footprint.
			var eff_size: Vector3 = Vector3(b_size.z, b_size.y, b_size.x) if int(rot_y) % 180 == 90 else b_size
			_p234_facade_detail(st_c, st_m, st_bglass, st_ac, Vector3(qpos.x, 0.24, qpos.z), eff_size, -1.0 if qpos.x < 0.0 else 1.0, -1.0 if qpos.z < 0.0 else 1.0, cell.gx * 7 + cell.gz * 3 + i)
			var b_col := BoxShape3D.new()
			b_col.size = eff_size # P9-WS3: real extents, not max-axis square
			_add_box_collider(root, Vector3(qpos.x, 0.24 + b_size.y * 0.5, qpos.z), b_col)
		else:
			var b_inst := MeshInstance3D.new()
			b_inst.mesh = _get_or_build_downtown_building(style_id, variant)
			b_inst.material_override = _district_mat(CityGridData.District.DOWNTOWN, cell.gx, cell.gz, i) # P7-5
			var h_scale := 0.84 + float(absi((cell.gx * 7 + cell.gz * 13 + i * 29) * 2654435761 >> 6) % 100) / 100.0 * 0.52 # P8-B1 0.84..1.36
			b_inst.position = Vector3(qpos.x, 0.24, qpos.z)
			b_inst.rotation_degrees.y = rot_y
			b_inst.scale = Vector3(0.92 + float((cell.gx + i) % 3) * 0.06, h_scale, 0.92 + float((cell.gz + i) % 3) * 0.06)
			b_inst.visibility_range_end = 480.0
			root.add_child(b_inst)
			top_y = 20.0 * h_scale
			if is_interactive:
				_add_box_collider(root, Vector3(qpos.x, 15.8, qpos.z), _bldg_upper_col_shape)
			elif style_id == 4:
				_add_box_collider(root, Vector3(qpos.x, 36.24, qpos.z), _tall_col_shape)
			else:
				_add_box_collider(root, Vector3(qpos.x, 14.24, qpos.z), _bldg_col_shape)

		var sx := -1.0 if qpos.x < 0.0 else 1.0
		var sz := -1.0 if qpos.z < 0.0 else 1.0

		# Street-level Commercial Storefront (Cafe, Seafood, Supermarket, Boutique)
		var shop_idx := (cell.gx + cell.gz + i) % 4
		var store_pos := Vector3(qpos.x - sx * 12.6, 0.24, qpos.z)
		var store_rot := 90.0 if sx < 0.0 else -90.0
		_append_commercial_storefront(st_store, st_awn, st_m, store_pos, store_rot, 16.0, shop_idx, is_interactive)
		if not is_interactive and i % 2 == 0:
			var store_pos_z := Vector3(qpos.x, 0.24, qpos.z - sz * 12.6)
			var store_rot_z := 0.0 if sz < 0.0 else 180.0
			_append_commercial_storefront(st_store, st_awn, st_m, store_pos_z, store_rot_z, 14.0, (shop_idx + 1) % 4, false)

		# Rooftop Equipment (HVAC Chiller, Louvers, Antenna) seated on the real roof
		_append_rooftop_equipment(st_roof, st_m, qpos, rot_y, top_y > 40.0, false, top_y + 0.24)
		# P8-B1 distinct roof silhouette per building (not on interactive lots).
		if not is_interactive:
			_p8_roof_variant(st_c, qpos, top_y, 21.0, cell.gx * 31 + cell.gz * 17 + i * 7)

		# Corner Infill Kiosk / Cafe Pavilion or Marked Parking Bay on outer block corner (keeps sidewalks clear)
		if not is_interactive:
			var corner_pos := Vector3(qpos.x + sx * 15.5, 0.24, qpos.z + sz * 15.5)
			if (cell.gx + cell.gz + i) % 2 == 0:
				_add_box_xf(st_c, Transform3D.IDENTITY, corner_pos + Vector3(0.0, 2.0, 0.0), Vector3(7.5, 4.0, 7.5))
				_add_box_xf(st_m, Transform3D.IDENTITY, corner_pos + Vector3(0.0, 4.15, 0.0), Vector3(8.4, 0.3, 8.4))
				_append_commercial_storefront(st_store, st_awn, st_m, corner_pos + Vector3(-sx * 3.8, 0.0, 0.0), store_rot, 6.5, (shop_idx + 2) % 4, false)
			else:
				# Marked urban parking bay with concrete wheel stops
				for pb in [-2.2, 2.2]:
					_add_box_xf(st_c, Transform3D.IDENTITY, corner_pos + Vector3(pb, 0.09, 0.0), Vector3(1.8, 0.14, 0.28))

		# Wall-mounted AC compressor split units (procedural facades only; real GLBs
		# already carry their own facade detail, so skip to avoid clipping).
		if built.is_empty() and (style_id == 0 or style_id == 1):
			_append_wall_ac_units(st_ac, st_m, qpos + Vector3(0.0, 0.0, -sz * 11.4), rot_y + 90.0, 2, 12.0)

		# Upper floor balconies with glass/metal railing (procedural facades only)
		if built.is_empty() and (style_id == 1 or style_id == 3):
			_append_glass_balconies(st_bglass, st_m, qpos + Vector3(sx * 12.4, 0.0, 0.0), store_rot + 180.0, 2 + variant, 8.0, 1.8)

		var lamp_pos := Vector3(sx * 9.5, 0.24, sz * 26.0) if i % 2 == 0 else Vector3(sx * 26.0, 0.24, sz * 9.5)
		var lamp_rot := (0.0 if sx < 0.0 else 180.0) if i % 2 == 0 else (-90.0 if sz < 0.0 else 90.0)
		_append_streetlight(st_m, st_led, lamp_pos, lamp_rot, 7.5)

		var tree_pos := Vector3(sx * (11.0 + rng.randf_range(-0.6, 0.6)), 0.24, sz * (15.5 + rng.randf_range(-1.5, 1.5)))
		# Phase 5: species variety per quadrant (hash pick, no rng draw).
		_append_broadleaf_tree(st_c, st_bark, st_leaf, tree_pos, rng.randf_range(0.9, 1.25), true, _p5_species_pick(cell.gx, cell.gz, i, 501, [0, 1, 2, 3]))

		if i % 2 == 0:
			_append_bench(st_wd, st_m, Vector3(sx * 11.4, 0.24, sz * 21.5), 0.0 if sx < 0.0 else 180.0)
			_add_box_xf(st_m, Transform3D.IDENTITY, Vector3(sx * 11.4, 0.69, sz * 23.8), Vector3(0.65, 0.90, 0.65))
		else:
			# Outdoor sidewalk cafe seating cluster (table + 2 chairs + shade canopy)
			var cafe_c := Vector3(sx * 12.2, 0.24, sz * 19.5)
			_add_box_xf(st_wd, Transform3D.IDENTITY, cafe_c + Vector3(0.0, 0.72, 0.0), Vector3(1.1, 0.08, 1.1))
			_add_box_xf(st_m, Transform3D.IDENTITY, cafe_c + Vector3(0.0, 0.36, 0.0), Vector3(0.14, 0.72, 0.14))
			_add_box_xf(st_m, Transform3D.IDENTITY, cafe_c + Vector3(0.0, 1.5, 0.0), Vector3(0.08, 2.2, 0.08))
			_add_textured_flat_quad_uv(st_awn, Transform3D.IDENTITY, cafe_c + Vector3(0.0, 2.55, 0.0), Vector2(2.2, 2.2), ArchTextureGen.UV_AWN_BLUE_WHITE if shop_idx % 2 == 0 else ArchTextureGen.UV_AWN_RED_WHITE)
			_add_box_xf(st_wd, Transform3D.IDENTITY, cafe_c + Vector3(0.0, 0.44, -0.85), Vector3(0.48, 0.44, 0.48))
			_add_box_xf(st_wd, Transform3D.IDENTITY, cafe_c + Vector3(0.0, 0.44,  0.85), Vector3(0.48, 0.44, 0.48))
			for kb in range(3):
				_add_box_xf(st_m, Transform3D.IDENTITY, Vector3(sx * (9.2 + float(kb) * 1.8), 0.64, sz * 9.2), Vector3(0.22, 0.80, 0.22))

		if (cell.gx + cell.gz + i) % 3 == 0:
			var sign_y := top_y + 6.0
			_add_signage_board(root, st_m, Vector3(qpos.x, sign_y, qpos.z), rot_y, (cell.gx + i) % 4)

# ==============================================================================
# DISTRICT 2: LUXURY SKYLINE — FINANCIAL DISTRICT (Task 17.1 Upgrade)
# Tall Glass Skyscrapers + 4 New Luxury Signature Towers with Distinctive Silhouettes
# ==============================================================================

func _populate_financial_quadrants(root: Node3D, cell: CityGridData.CellData, quad_centers: Array, st_m: SurfaceTool, st_c: SurfaceTool, st_led: SurfaceTool, st_bark: SurfaceTool, st_leaf: SurfaceTool, st_roof: SurfaceTool, st_crown: SurfaceTool, st_accent: SurfaceTool, st_spire: SurfaceTool, st_w: SurfaceTool, st_store: SurfaceTool, st_awn: SurfaceTool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = cell.seed_val + 77

	for i in range(quad_centers.size()):
		var qpos: Vector3 = quad_centers[i]
		var style_id := (cell.gx * 3 + cell.gz + i) % 8  # 8 styles now (4 original + 4 luxury)
		var height_tier := rng.randi() % 3
		var rot_y := float((i + cell.gx * 2 + cell.gz) % 4) * 90.0

		# V1 pilot, generalised district-wide by B1 (Plan B phase 1, approved):
		# try a real GLB tower from BuildingAssetLibrary (+ Atlanta signature).
		# The helper returns {} only when a GLB fails to build, and such a
		# quadrant falls back to the procedural tower below.
		var pilot_res: Dictionary = _fin_pilot_try_tower(root, cell, i, qpos, rot_y)
		var pilot_built := not pilot_res.is_empty()
		var pilot_top_y: float = float(pilot_res.get("top_y", 0.0))

		# V1.5 street upgrade (GLB quadrants; district-wide since B1):
		# fitted ground floors, measured crowns and streetscape detail,
		# all in the existing batches.
		if pilot_built:
			var p_size: Vector3 = pilot_res.get("size", Vector3.ZERO)
			if p_size != Vector3.ZERO:
				_fin_pilot_ground_floor(st_store, st_awn, st_m, st_c, st_led, cell, i, qpos, p_size)
				# Atlanta (category -1) keeps its authored silhouette: no crown.
				if int(pilot_res.get("category", -1)) >= 0:
					_fin_pilot_crown(st_crown, st_accent, st_spire, qpos, p_size)
			_fin_pilot_streetscape(st_w, st_m, st_c, st_bark, st_leaf, st_led, cell, i, qpos)

		# One-street phase (avenue cells only, once per cell): continuous
		# sidewalks across the cell-centre band, and the parked-vehicle
		# pair the shared parity rule skips in cell (15,8).
		if i == 0 and cell.gx == 15 and _fin_is_pilot_cell(cell.gx, cell.gz):
			_fin_pilot_sidewalk_infill(root)
			if cell.gz == 8:
				_fin_pilot_parked_vehicles(root, cell)

		if not pilot_built:
			var tower := MeshInstance3D.new()

			if style_id < 4:
				# Original 4 financial skyscraper styles with varied architectural palettes
				tower.mesh = _get_or_build_skyscraper(style_id, height_tier)
				var fin_pal_a := (cell.gx + cell.gz + i) % 3
				tower.material_override = _glass_tower_mat if fin_pal_a == 0 else (_platinum_silver_mat if fin_pal_a == 1 else _stone_travertine_tower_mat)
			else:
				# NEW 4 luxury signature tower styles with contrasting luxury glass & stone palettes
				tower.mesh = _get_or_build_luxury_tower(style_id - 4, height_tier)
				var fin_pal_b := (cell.gx * 2 + cell.gz + i) % 4
				match fin_pal_b:
					0: tower.material_override = _luxury_glass_mat
					1: tower.material_override = _glass_emerald_mat
					2: tower.material_override = _stone_travertine_tower_mat
					_: tower.material_override = _platinum_silver_mat

			tower.position = Vector3(qpos.x, 0.24, qpos.z)
			tower.rotation_degrees.y = rot_y
			tower.visibility_range_end = 600.0
			root.add_child(tower)

			_add_box_collider(root, Vector3(qpos.x, 36.24, qpos.z), _tall_col_shape)

		var sx := -1.0 if qpos.x < 0.0 else 1.0
		var sz := -1.0 if qpos.z < 0.0 else 1.0

		# Rooftop Architecture: Chillers, Antenna, and Helipad
		var base_floors := 7 + height_tier * 3
		var top_y: float
		if pilot_built:
			top_y = pilot_top_y
		elif style_id < 4:
			top_y = 7.0 + float(base_floors) * 6.4 if style_id == 0 else (6.0 + float(base_floors) * 6.4)
		else:
			top_y = _get_luxury_tower_top_y(style_id - 4, height_tier)
		# Rooftop gear is sized for the procedural tower bodies; GLB towers carry
		# their own roof geometry, so it is skipped for pilot quadrants.
		if not pilot_built:
			_append_rooftop_equipment(st_roof, st_m, qpos, rot_y, style_id == 2 or style_id >= 6, false, top_y)

		# Luxury tower crown lighting and spire (uses single Batch_LuxuryCrown for low draw calls)
		if style_id >= 4 and not pilot_built:
			_append_luxury_crown_lighting(st_crown, st_m, st_crown, qpos, rot_y, style_id - 4, height_tier, top_y)

		# Ground Floor Travertine Colonnade Portico (procedural towers only:
		# it is sized for the 28 m procedural podiums and, in front of the
		# narrower pilot GLB facades, its dark columns stand free of the
		# building and hide the fitted V1.5 storefronts from the street —
		# pilot towers get their entrance portico from the storefront
		# system itself: pillars, cornice, awning, threshold).
		if not pilot_built:
			var ent_pos := Vector3(qpos.x - sx * 13.8, 0.24, qpos.z)
			var ent_rot := 90.0 if sx < 0.0 else -90.0
			var xf_ent := Transform3D(Basis(Vector3.UP, deg_to_rad(ent_rot)), ent_pos)
			for px in [-6.0, -2.0, 2.0, 6.0]:
				_add_box_xf(st_c, xf_ent, Vector3(px, 3.2, 0.0), Vector3(0.9, 6.4, 0.9))
			_add_box_xf(st_m, xf_ent, Vector3(0.0, 6.5, 0.0), Vector3(15.0, 0.5, 2.2))
			_add_box_xf(st_m, xf_ent, Vector3(0.0, 2.2, -0.8), Vector3(3.2, 4.2, 0.4)) # Revolving door frame

		# Luxury upgrade: ground-level lobby cornice accent flush with podium (no floating upper strips)
		if style_id >= 4 and not pilot_built:
			var strip_xf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), qpos)
			_add_box_xf(st_crown, strip_xf, Vector3(0.0, 7.2, 13.2), Vector3(24.0, 0.35, 0.35))
			_add_box_xf(st_crown, strip_xf, Vector3(0.0, 7.2, -13.2), Vector3(24.0, 0.35, 0.35))

		var lamp_pos := Vector3(sx * 9.4, 0.24, sz * 25.0)
		_append_streetlight(st_m, st_led, lamp_pos, 0.0 if sx < 0.0 else 180.0, 9.0)
		# Phase 5: species + hash scale jitter at the same fixed position.
		_append_broadleaf_tree(st_c, st_bark, st_leaf, Vector3(sx * 11.2, 0.24, sz * 14.0), 1.0 * _p5_scale_jitter(cell.gx, cell.gz, i, 602, 0.15), true, _p5_species_pick(cell.gx, cell.gz, i, 502, [0, 1, 3]))
		if i % 2 == 0:
			_append_bench(st_c, st_m, Vector3(sx * 11.4, 0.24, sz * 21.0), 0.0 if sx < 0.0 else 180.0)

		# Luxury upgrade: add palm trees and planters near luxury towers + outer corner parking stops
		if style_id >= 4:
			_append_broadleaf_tree(st_c, st_bark, st_leaf, Vector3(sx * 20.0, 0.24, sz * 20.0), 0.8 * _p5_scale_jitter(cell.gx, cell.gz, i, 603, 0.15), true, _p5_species_pick(cell.gx, cell.gz, i, 503, [0, 1, 3]))
		var fin_park := Vector3(qpos.x + sx * 15.8, 0.24, qpos.z + sz * 15.8)
		for fb in [-2.4, 2.4]:
			_add_box_xf(st_c, Transform3D.IDENTITY, fin_park + Vector3(fb, 0.09, 0.0), Vector3(1.9, 0.14, 0.30))

# ==============================================================================
# V1 FINANCIAL PILOT → B1 GENERALISATION (Plan B phase 1, approved 2026-12-07)
# V1 built real GLB towers from BuildingAssetLibrary in cells
# (15,7),(16,7),(15,8),(16,8) only; B1 widens that gate to the WHOLE
# Financial district (43 cells) — this section's helpers now run for every
# Financial quadrant, and the procedural path above remains only as the
# build-failure fallback. Street-level elements (colonnade, streetlight,
# tree, bench, parking) are shared between both paths; procedural rooftop
# gear / lobby strip are skipped for GLB towers because they are sized for
# the procedural tower bodies. V1.5 fitted ground floors, measured crowns
# and streetscape detail (see _fin_pilot_ground_floor/_crown/_streetscape)
# generalise with the towers. Still pilot-only by design: the Atlanta
# signature guard below, the one-street sidewalk infill + parked pair, and
# the avenue zebra / tree-rhythm blocks inside _fin_pilot_streetscape
# (all keep their _fin_is_pilot_cell guards).
# ==============================================================================

const FIN_PILOT_ATLANTA_CELL := Vector2i(16, 8)
const FIN_PILOT_ATLANTA_QUADRANT := 2  # south-west quadrant: on the gz=9 expressway side, centred in the pilot viewpoint
const FIN_ATLANTA_PATH := "res://Assets/CityV2_Rehab/Optimized/atlanta_office_building_opt.scn"
const FIN_ATLANTA_TARGET_HEIGHT := 72.0  # same target height as the existing Downtown Atlanta placement

static var _fin_atlanta_norm_cache: Dictionary = {}

static func _fin_is_pilot_cell(gx: int, gz: int) -> bool:
	return (gx == 15 or gx == 16) and (gz == 7 or gz == 8)

## Returns {"top_y": float} when a GLB tower was built for this quadrant,
## {} for any build failure (procedural fallback). Called solely from
## _populate_financial_quadrants, so every call is a Financial cell; the
## V1 pilot-cell gate was removed by B1 to generalise the treatment to
## the whole district. The Atlanta guard below is unchanged and still
## pins the signature tower to exactly (16,8) quadrant 2.
func _fin_pilot_try_tower(root: Node3D, cell: CityGridData.CellData, i: int, qpos: Vector3, rot_y: float) -> Dictionary:
	if cell.gx == FIN_PILOT_ATLANTA_CELL.x and cell.gz == FIN_PILOT_ATLANTA_CELL.y and i == FIN_PILOT_ATLANTA_QUADRANT:
		return _fin_pilot_atlanta(root, qpos)
	var lib_cat := BuildingLib.pick_category_for_financial(cell.gx, cell.gz, i)
	var lib_key := BuildingLib.pick_key_for_financial(cell.gx, cell.gz, i)
	var built: Dictionary = BuildingLib.build_building_node(lib_key, 460.0, CityGridData.District.FINANCIAL, cell.gx, cell.gz, i)
	if built.is_empty():
		return {}
	var b_root: Node3D = built["node"]
	var b_size: Vector3 = built["size"]
	b_root.position = Vector3(qpos.x, 0.24, qpos.z)
	b_root.rotation_degrees.y = rot_y
	b_root.set_meta("asset_category", BuildingLib.get_category_name(lib_cat))
	b_root.set_meta("asset_key", lib_key)
	b_root.set_meta("fin_pilot", true)
	root.add_child(b_root)
	var b_col := BoxShape3D.new()
	# World-axis extents (rot_y is a multiple of 90°, so odd rotations swap
	# the horizontal axes) — used by the V1.5 ground-floor/crown fitting.
	var odd_rot := int(round(absf(rot_y) / 90.0)) % 2 == 1
	var world_size := Vector3(b_size.z, b_size.y, b_size.x) if odd_rot else b_size
	b_col.size = world_size # P9-WS3: real extents, not max-axis square
	_add_box_collider(root, Vector3(qpos.x, 0.24 + b_size.y * 0.5, qpos.z), b_col)
	return {"top_y": b_size.y, "size": world_size, "key": lib_key, "category": lib_cat}

func _fin_pilot_atlanta(root: Node3D, qpos: Vector3) -> Dictionary:
	var norm := _fin_atlanta_norm()
	if norm.is_empty():
		return {}
	var inst := (norm["scene"] as PackedScene).instantiate() as Node3D
	if inst == null:
		return {}
	var ab: AABB = norm["aabb"]
	var s: float = norm["scale"]
	inst.scale = Vector3.ONE * s
	var c := ab.get_center()
	# Same grounding convention as Task17_24's _normalize_height_and_ground:
	# AABB centre-x/z lands on the target point, AABB base lands on the ground.
	inst.position = Vector3(qpos.x - c.x * s, 0.24 - ab.position.y * s, qpos.z - c.z * s)
	inst.name = "AtlantaSignature"
	inst.set_meta("asset_category", "Signature")
	inst.set_meta("asset_key", "ATLANTA")
	inst.set_meta("fin_pilot", true)
	root.add_child(inst)
	var a_col := BoxShape3D.new()
	a_col.size = Vector3(ab.size.x * s, FIN_ATLANTA_TARGET_HEIGHT, ab.size.z * s)
	_add_box_collider(root, Vector3(qpos.x, 0.24 + FIN_ATLANTA_TARGET_HEIGHT * 0.5, qpos.z), a_col)
	return {"top_y": FIN_ATLANTA_TARGET_HEIGHT, "size": Vector3(ab.size.x * s, FIN_ATLANTA_TARGET_HEIGHT, ab.size.z * s), "key": "ATLANTA", "category": -1}

# ==============================================================================
# V1.5 STREET UPGRADE (called solely when the GLB branch built a tower;
# district-wide since B1). Fitted ground floors, measured crowns and
# streetscape detail, all appended to the existing per-cell batches (no
# new draw calls, no collision/streaming changes). See street_upgrade/plan.md.
# ==============================================================================

## Detailed architectural ground floor for a pilot tower, fitted to its
## measured world-axis footprint (size). The Kenney GLBs' own lowest storey is
## a tall blank dark band; this wraps all four faces with the project's
## existing storefront system (glazed shopfront/lobby panels, awning, metal
## pillars and cornice, entry planters, emissive signage strip): the inner-x
## face (colonnade side) carries the open main entrance + threshold slab, the
## other three faces get solid frontage — every face of a pilot tower fronts
## a pad or a street seam, so no blank dark band remains visible.
## Fitted ground-floor wrap (V1.5/B1, Financial GLB towers). B2 adds the
## optional centre_offset for buildings whose ground-floor main mass is
## not centred on the quadrant point (coastal hotel variant 1); the
## default ZERO leaves every Financial placement bit-identical.
func _fin_pilot_ground_floor(st_store: SurfaceTool, st_awn: SurfaceTool, st_m: SurfaceTool, st_c: SurfaceTool, st_led: SurfaceTool, cell: CityGridData.CellData, i: int, qpos: Vector3, size: Vector3, centre_offset: Vector3 = Vector3.ZERO) -> void:
	var sx := -1.0 if qpos.x < 0.0 else 1.0
	var sz := -1.0 if qpos.z < 0.0 else 1.0
	var cpos := qpos + centre_offset
	var shop_idx := absi(cell.gx + cell.gz + i) % 4

	# Main entrance face (inner-x, colonnade side): open doorway storefront.
	var main_w := clampf(size.z - 1.5, 6.0, 20.0)
	var main_pos := Vector3(cpos.x - sx * (size.x * 0.5 + 0.10), 0.24, cpos.z)
	var main_rot := 90.0 if sx < 0.0 else -90.0
	_append_commercial_storefront(st_store, st_awn, st_m, main_pos, main_rot, main_w, shop_idx, true)
	# P6-3: plinth grime band + string course above storefronts.
	_p234_band(st_c, Vector3(cpos.x, 0.24, cpos.z), size, 0.80, 0.07, 1.4, Color(0.54, 0.52, 0.50))
	_p234_band(st_c, Vector3(cpos.x, 0.24, cpos.z), size, 5.55, 0.16, 0.36, _P234_BANDS[shop_idx % 4])
	var main_xf := Transform3D(Basis(Vector3.UP, deg_to_rad(main_rot)), main_pos)
	# Emissive signage band just above the storefront cornice.
	_add_box_xf(st_led, main_xf, Vector3(0.0, 5.05, 0.16), Vector3(main_w, 0.26, 0.14))
	# Entrance threshold slab, flush with the pad.
	_add_box_xf(st_c, main_xf, Vector3(0.0, 0.04, 0.95), Vector3(3.6, 0.08, 1.9))

	# Remaining three faces: solid glazed storefront / lobby frontage, each
	# with its own signage strip. Rotations follow the Downtown convention:
	# the storefront's local +Z points out of the face.
	var faces: Array = [
		# [position, rot_y, width, shop offset]
		[Vector3(cpos.x + sx * (size.x * 0.5 + 0.10), 0.24, cpos.z), -90.0 if sx < 0.0 else 90.0, clampf(size.z - 1.5, 6.0, 16.0), 2],
		[Vector3(cpos.x, 0.24, cpos.z - sz * (size.z * 0.5 + 0.10)), 0.0 if sz < 0.0 else 180.0, clampf(size.x - 1.5, 6.0, 16.0), 1],
		[Vector3(cpos.x, 0.24, cpos.z + sz * (size.z * 0.5 + 0.10)), 180.0 if sz < 0.0 else 0.0, clampf(size.x - 1.5, 6.0, 16.0), 3],
	]
	for f in faces:
		var f_pos: Vector3 = f[0]
		var f_rot: float = f[1]
		var f_w: float = f[2]
		_append_commercial_storefront(st_store, st_awn, st_m, f_pos, f_rot, f_w, (shop_idx + int(f[3])) % 4, false)
		var f_xf := Transform3D(Basis(Vector3.UP, deg_to_rad(f_rot)), f_pos)
		_add_box_xf(st_led, f_xf, Vector3(0.0, 5.05, 0.16), Vector3(f_w, 0.26, 0.14))

## Measured crown treatment for pilot GLB towers >= 30 m: a platinum parapet
## slab and a gold emissive cornice strip seated on the tower's true roof
## line, a stepped cap on tall skyscrapers and a spire on the tallest. (V1
## skipped crowns because the procedural crown sizes did not fit GLB roofs;
## these are sized from each model's measured footprint/height instead.)
func _fin_pilot_crown(st_crown: SurfaceTool, st_accent: SurfaceTool, st_spire: SurfaceTool, qpos: Vector3, size: Vector3) -> void:
	if size.y < 30.0:
		return
	var roof_y := 0.24 + size.y
	_add_box_xf(st_accent, Transform3D.IDENTITY, qpos + Vector3(0.0, roof_y + 0.28, 0.0), Vector3(size.x + 0.7, 0.55, size.z + 0.7))
	_add_box_xf(st_crown, Transform3D.IDENTITY, qpos + Vector3(0.0, roof_y + 0.66, 0.0), Vector3(size.x + 1.0, 0.22, size.z + 1.0))
	if size.y >= 55.0:
		_add_box_xf(st_accent, Transform3D.IDENTITY, qpos + Vector3(0.0, roof_y + 1.02, 0.0), Vector3(size.x * 0.55, 0.5, size.z * 0.55))
	if size.y >= 75.0:
		_add_tapered_cylinder(st_spire, qpos + Vector3(0.0, roof_y + 1.2, 0.0), 0.35, 0.05, 6.5, 6, false)

## Streetscape detail for GLB-tower quadrants: bollards along the pad's
## inner-x edge (with a clear gap on the entrance axis), an extra planter
## tree at the outer corner opposite the parking stops, and extra
## streetlights in the roadless gx=16 cells — these generalise with B1.
## The mid-block crosswalk across the Financial avenue in the gx=15 cells
## and the one-street tree rhythm stay pilot-guarded (the zebra's landings
## depend on the pilot-only sidewalk infill; the shared
## _batch_road_markings() is not modified).
func _fin_pilot_streetscape(st_w: SurfaceTool, st_m: SurfaceTool, st_c: SurfaceTool, st_bark: SurfaceTool, st_leaf: SurfaceTool, st_led: SurfaceTool, cell: CityGridData.CellData, i: int, qpos: Vector3) -> void:
	var sx := -1.0 if qpos.x < 0.0 else 1.0
	var sz := -1.0 if qpos.z < 0.0 else 1.0

	for bz in [-13.5, -4.5, 4.5, 13.5]:
		_add_box_xf(st_m, Transform3D.IDENTITY, Vector3(qpos.x - sx * 20.6, 0.66, qpos.z + bz), Vector3(0.22, 0.84, 0.22))

	# Phase 5: species + small hash scale jitter; position unchanged.
	_append_broadleaf_tree(st_c, st_bark, st_leaf, Vector3(qpos.x + sx * 17.5, 0.24, qpos.z - sz * 17.5), 0.9 * _p5_scale_jitter(cell.gx, cell.gz, i, 604, 0.12), true, _p5_species_pick(cell.gx, cell.gz, i, 504, [0, 1, 3]))

	# One-street phase (avenue cells gx==15 only): an even ~25 m
	# planter-tree rhythm along the avenue — the shared populate plants
	# only at |z|=14, which clusters trees around each cell centre and
	# leaves ~72 m gaps at the cell seams — plus the east-side benches
	# the shared i%2 rule never places (its benches land on the west
	# side only), mirrored with the same facing convention.
	# B1: this block stays pilot-only — it composes the one-street
	# showcase stretch and is not part of the generalised treatment.
	if cell.gx == 15 and _fin_is_pilot_cell(cell.gx, cell.gz):
		# Phase 5: the ~25 m rhythm positions are untouched; species
		# alternate round/legacy and scale breathes only ±10% so the
		# avenue's even cadence survives.
		_append_broadleaf_tree(st_c, st_bark, st_leaf, Vector3(sx * 11.2, 0.24, sz * 39.0), 1.0 * _p5_scale_jitter(cell.gx, cell.gz, i, 605, 0.10), true, _p5_species_pick(cell.gx, cell.gz, i, 505, [0, 1]))
		if i % 2 == 1:
			_append_bench(st_c, st_m, Vector3(sx * 11.4, 0.24, sz * 21.0), 0.0 if sx < 0.0 else 180.0)

	if cell.gx == 16:
		_append_streetlight(st_m, st_led, Vector3(sx * 25.0, 0.24, sz * 9.4), 0.0 if sx < 0.0 else 180.0, 9.0)

	if cell.gx == 15 and i == 0 and _fin_is_pilot_cell(cell.gx, cell.gz):
		# Zebra stripes + stop bars across the avenue at the block's mid-line,
		# same geometry style as the junction crossings in
		# _append_arm_road_enhanced(), plus low curb-ramp blocks at both ends.
		for cx in range(-5, 6):
			_add_flat_quad(st_w, Vector3(float(cx) * 1.25, 0.02, 0.0), 0.6, 3.4, 0.0)
		_add_flat_quad(st_w, Vector3(3.65, 0.021, -5.6), 6.8, 0.45, 0.0)
		_add_flat_quad(st_w, Vector3(-3.65, 0.021, 5.6), 6.8, 0.45, 0.0)
		for rx in [-8.55, 8.55]:
			_add_box_xf(st_c, Transform3D.IDENTITY, Vector3(rx, 0.05, 0.0), Vector3(1.7, 0.10, 3.2))

# ==============================================================================
# ONE-STREET SHOWCASE (pilot avenue cells (15,7)/(15,8) only). Continuous
# sidewalks across the cell-centre band and the (15,8) parked-vehicle pair.
# All pilot-guarded; shared systems and every other cell are untouched.
# ==============================================================================

var _fin_strip_mesh: ArrayMesh = null

## Sidewalk infill strips for the avenue cells: the quadrant pads leave
## the cell-centre band (|z| < 8) as bare asphalt at road height, so the
## avenue sidewalks dip 0.24 m twice per cell and the mid-block zebra
## lands on asphalt. These strips fill the band on both sides of the
## avenue with the shared sidewalk material at pad height (top y=0.24);
## their colliders mirror the quadrant pads.
func _fin_pilot_sidewalk_infill(root: Node3D) -> void:
	for sx in [-1.0, 1.0]:
		var side_tag := "W" if sx < 0.0 else "E"
		var strip := MeshInstance3D.new()
		strip.name = "FinPilotSidewalkInfill_" + side_tag
		strip.mesh = _fin_get_sidewalk_strip_mesh()
		strip.material_override = _sidewalk_mat
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # PERF WS-C flat sidewalk strip
		strip.position = Vector3(sx * 29.0, 0.12, 0.0)
		root.add_child(strip)
		var body := StaticBody3D.new()
		body.name = "SidewalkStripCol_" + side_tag
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(42.0, 0.24, 16.0)
		col.shape = shape
		body.position = Vector3(sx * 29.0, 0.12, 0.0)
		body.add_child(col)
		root.add_child(body)
		# P10 WS2: kerb ramps along the avenue edge of the strip.
		var ramps := StaticBody3D.new()
		ramps.name = "SidewalkStripRamps_" + side_tag
		_add_curb_ramp(ramps, Vector3(sx * 8.0, 0, 0),
			Vector3(-sx, 0, 0), 16.0)
		_add_curb_ramp(ramps, Vector3(sx * 29.0, 0, -8.0),
			Vector3(0, 0, -1), 42.0)
		_add_curb_ramp(ramps, Vector3(sx * 29.0, 0, 8.0),
			Vector3(0, 0, 1), 42.0)
		root.add_child(ramps)

## 42 x 0.24 x 16 m sidewalk strip mesh. The top face's UVs are
## world-scaled to the quadrant pads (one texture repeat per 42 m, so
## the paver density matches the pads exactly instead of stretching);
## side faces use plain 0..1 UVs (0.24 m tall, barely visible). Face
## winding/normals follow the _add_box_xf convention of this builder.
func _fin_get_sidewalk_strip_mesh() -> ArrayMesh:
	if _fin_strip_mesh != null:
		return _fin_strip_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hx := 21.0
	var hy := 0.12
	var hz := 8.0
	# Top (+Y): u = (x + 21) / 42, v spans 16/42 of one repeat.
	_fin_strip_face(st, Vector3.UP,
		Vector3(-hx, hy, hz), Vector3(hx, hy, hz), Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz),
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, -16.0 / 42.0), Vector2(0.0, -16.0 / 42.0))
	# +Z side
	_fin_strip_face(st, Vector3(0, 0, 1),
		Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz), Vector3(hx, hy, hz), Vector3(-hx, hy, hz),
		Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0))
	# -Z side
	_fin_strip_face(st, Vector3(0, 0, -1),
		Vector3(hx, -hy, -hz), Vector3(-hx, -hy, -hz), Vector3(-hx, hy, -hz), Vector3(hx, hy, -hz),
		Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0))
	# +X side
	_fin_strip_face(st, Vector3(1, 0, 0),
		Vector3(hx, -hy, hz), Vector3(hx, -hy, -hz), Vector3(hx, hy, -hz), Vector3(hx, hy, hz),
		Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0))
	# -X side
	_fin_strip_face(st, Vector3(-1, 0, 0),
		Vector3(-hx, -hy, -hz), Vector3(-hx, -hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, hy, -hz),
		Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0))
	_fin_strip_mesh = st.commit()
	return _fin_strip_mesh

## Emits one quad as two triangles in the _add_box_xf winding order
## (c1, c3, c2) + (c1, c4, c3) with per-corner UVs uv1..uv4.
func _fin_strip_face(st: SurfaceTool, n: Vector3, c1: Vector3, c2: Vector3, c3: Vector3, c4: Vector3, uv1: Vector2, uv2: Vector2, uv3: Vector2, uv4: Vector2) -> void:
	st.set_normal(n)
	st.set_uv(uv1); st.add_vertex(c1)
	st.set_uv(uv3); st.add_vertex(c3)
	st.set_uv(uv2); st.add_vertex(c2)
	st.set_uv(uv1); st.add_vertex(c1)
	st.set_uv(uv4); st.add_vertex(c4)
	st.set_uv(uv3); st.add_vertex(c3)

## Parked-vehicle pair for cell (15,8): the shared
## _populate_static_curbside_vehicles() skips this cell only because of
## its (gx + gz) % 2 parity rule, leaving the avenue's southern half
## without the parked car + bike its northern half (15,7) gets. This
## mirrors the shared function's construction exactly (same Financial
## pools, same N-S curb positions/orientations, same group, metas and
## colliders), seeded independently for a different car/bike + colours.
func _fin_pilot_parked_vehicles(root: Node3D, cell: CityGridData.CellData) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = cell.seed_val ^ 0x5A17 ^ 0x9E37
	var car_pool: Array[String] = ["luxury", "sports", "supercar", "suv"]
	var bike_pool: Array[String] = ["sport", "street", "cruiser"]

	var car_cat: String = car_pool[rng.randi_range(0, car_pool.size() - 1)]
	var car_vis := FleetRegistry.build_normalized_vehicle(car_cat, false, rng, true)
	var car_body := StaticBody3D.new()
	car_body.name = "StaticCurbCar_" + car_cat
	car_body.position = Vector3(6.85, 0.0, -24.0)
	car_body.rotation_degrees.y = 0.0
	car_body.add_to_group("enterable_static_cars")
	car_body.set_meta("car_cat", car_cat)
	car_body.set_meta("car_name", str(FleetRegistry.get_car_spec(car_cat)["name"]))
	var ccol := CollisionShape3D.new()
	var cbs := BoxShape3D.new()
	cbs.size = FleetRegistry.get_car_spec(car_cat)["col"]
	ccol.shape = cbs
	ccol.position = Vector3(0.0, cbs.size.y * 0.5, 0.0)
	car_body.add_child(ccol)
	car_body.add_child(car_vis)
	root.add_child(car_body)

	var bike_cat: String = bike_pool[rng.randi_range(0, bike_pool.size() - 1)]
	var bike_vis := FleetRegistry.build_normalized_vehicle(bike_cat, true, rng, false)
	var bike_body := StaticBody3D.new()
	bike_body.name = "StaticCurbBike_" + bike_cat
	bike_body.position = Vector3(-6.85, 0.0, 22.0)
	bike_body.rotation_degrees.y = 180.0
	var bcol := CollisionShape3D.new()
	var bbs := BoxShape3D.new()
	bbs.size = Vector3(0.85, 1.15, 2.2)
	bcol.shape = bbs
	bcol.position = Vector3(0.0, 0.58, 0.0)
	bike_body.add_child(bcol)
	bike_body.add_child(bike_vis)
	root.add_child(bike_body)

## P11 integration residency trim: the Atlanta .scn embeds 22 uncompressed
## ImageTextures (RGB8/RGBA8, no mipmaps, ~45 MB) — the single biggest
## texture block at spawn, pushing Medium residency over the 450 MB cap.
## Compress them in place once (ETC2 on Android, S3TC on desktop; same
## resolution, mipmaps added so distant views shimmer less, not more).
## Measured in isolation: 45.3 MB -> 10.9 MB data, ~49 MB GPU texture
## memory back, ~0.2-0.6 s one-time cost inside the boot loading stage.
## Any device without a supported format keeps the original textures.
static var _fin_atlanta_tex_trimmed := false

static func _fin_atlanta_compress_textures(inst: Node) -> void:
	if _fin_atlanta_tex_trimmed:
		return
	_fin_atlanta_tex_trimmed = true
	var mode := -1
	if OS.has_feature("etc2"):
		mode = Image.COMPRESS_ETC2
	elif OS.has_feature("s3tc"):
		mode = Image.COMPRESS_S3TC
	elif OS.has_feature("astc"):
		mode = Image.COMPRESS_ASTC
	if mode < 0:
		return
	var seen := {}
	var stack: Array = [inst]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for ch in n.get_children():
			stack.append(ch)
		if not (n is MeshInstance3D):
			continue
		var mesh := (n as MeshInstance3D).mesh
		if mesh == null:
			continue
		for s in range(mesh.get_surface_count()):
			var m := mesh.surface_get_material(s)
			if not (m is StandardMaterial3D):
				continue
			var sm := m as StandardMaterial3D
			for t in [sm.albedo_texture, sm.normal_texture,
					sm.roughness_texture, sm.metallic_texture,
					sm.emission_texture, sm.ao_texture,
					sm.heightmap_texture]:
				if t is ImageTexture and not seen.has(t.get_rid()):
					seen[t.get_rid()] = t
	var count := 0
	var before := 0
	var after := 0
	for rid in seen:
		var tex := seen[rid] as ImageTexture
		var img := tex.get_image()
		if img == null:
			continue
		before += img.get_data_size()
		if img.get_format() in [Image.FORMAT_RGB8, Image.FORMAT_RGBA8] \
				and img.get_width() % 4 == 0 and img.get_height() % 4 == 0 \
				and img.get_width() >= 64 and img.get_height() >= 64:
			if not img.has_mipmaps():
				img.generate_mipmaps()
			if img.compress(mode) == OK:
				tex.set_image(img)
				count += 1
		after += tex.get_image().get_data_size()
	print("[Residency] Atlanta textures compressed n=", count,
		" data_mb=", snappedf(float(before) / 1048576.0, 0.1), "->",
		snappedf(float(after) / 1048576.0, 0.1))

## One-time (statically cached) raw AABB + uniform scale for the Atlanta
## scene, height-normalised to the project's existing 72 m convention.
func _fin_atlanta_norm() -> Dictionary:
	if not _fin_atlanta_norm_cache.is_empty():
		return _fin_atlanta_norm_cache
	var ps: PackedScene = load(FIN_ATLANTA_PATH)
	if ps == null:
		return {}
	var inst := ps.instantiate() as Node3D
	if inst == null:
		return {}
	_fin_atlanta_compress_textures(inst)
	var ab := AABB()
	var has := false
	var stack: Array = [[inst, inst.transform]]
	while not stack.is_empty():
		var pair: Array = stack.pop_back()
		var n: Node = pair[0]
		var xf: Transform3D = pair[1]
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var ma := _fin_xf_aabb(xf, (n as MeshInstance3D).mesh.get_aabb())
			if not has:
				ab = ma
				has = true
			else:
				ab = ab.merge(ma)
		for ch in n.get_children():
			var cxf: Transform3D = xf * (ch as Node3D).transform if ch is Node3D else xf
			stack.append([ch, cxf])
	inst.free()
	if not has or ab.size.y <= 0.001:
		return {}
	_fin_atlanta_norm_cache = {"scene": ps, "aabb": ab, "scale": FIN_ATLANTA_TARGET_HEIGHT / ab.size.y}
	return _fin_atlanta_norm_cache

static func _fin_xf_aabb(xf: Transform3D, aabb: AABB) -> AABB:
	var out := AABB()
	var first := true
	for ix in [0.0, 1.0]:
		for iy in [0.0, 1.0]:
			for iz in [0.0, 1.0]:
				var pt := xf * (aabb.position + Vector3(aabb.size.x * ix, aabb.size.y * iy, aabb.size.z * iz))
				if first:
					out = AABB(pt, Vector3.ZERO)
					first = false
				else:
					out = out.expand(pt)
	return out

# ==============================================================================
# DISTRICT 3: INDUSTRIAL ZONE (Factories, Warehouses, Containers, Silos)
# ==============================================================================


## P8-B1: procedural warehouse when a Kenney industrial GLB fails.
func _p8_industrial_fallback(root: Node3D, cell: CityGridData.CellData, i: int, qpos: Vector3, style_id: int, variant: int, rot_y: float, st_roof: SurfaceTool, st_m: SurfaceTool) -> void:
	var ind := MeshInstance3D.new()
	ind.mesh = _get_or_build_industrial(style_id, variant)
	ind.material_override = _district_mat(CityGridData.District.INDUSTRIAL, cell.gx, cell.gz, i)
	ind.position = Vector3(qpos.x, 0.24, qpos.z)
	ind.rotation_degrees.y = rot_y
	ind.visibility_range_end = 450.0
	root.add_child(ind)
	_add_box_collider(root, Vector3(qpos.x, 14.24, qpos.z), _bldg_col_shape)

func _populate_industrial_quadrants(root: Node3D, cell: CityGridData.CellData, quad_centers: Array, st_m: SurfaceTool, st_c: SurfaceTool, st_led: SurfaceTool, st_cr: SurfaceTool, st_cb: SurfaceTool, st_cg: SurfaceTool, st_roof: SurfaceTool, st_ac: SurfaceTool, st_bark: SurfaceTool, st_leaf: SurfaceTool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = cell.seed_val + 144

	for i in range(quad_centers.size()):
		var qpos: Vector3 = quad_centers[i]
		var style_id := (cell.gx + cell.gz * 2 + i) % 5
		var variant := rng.randi() % 4 # Phase 3: 4 atlas variants (was 2)
		var rot_y := float((i + cell.gz) % 4) * 90.0

		if (cell.gx + cell.gz + i) % 5 == 4:
			# Freight Container Yard quadrant (stacked containers + concrete blocks)
			for c_idx in range(4):
				var cx := qpos.x + (-8.5 if c_idx % 2 == 0 else 8.5)
				var cz := qpos.z + (-8.0 if c_idx < 2 else 8.0)
				var target_st: SurfaceTool = [st_cr, st_cb, st_cg][(c_idx + cell.gx + i) % 3]
				_add_box_xf(target_st, Transform3D.IDENTITY, Vector3(cx, 1.74, cz), Vector3(12.2, 3.0, 3.2))
				if c_idx % 2 == 0:
					var top_st: SurfaceTool = [st_cb, st_cg, st_cr][(c_idx + cell.gz) % 3]
					_add_box_xf(top_st, Transform3D.IDENTITY, Vector3(cx, 4.74, cz), Vector3(12.2, 3.0, 3.2))
			_add_box_collider(root, Vector3(qpos.x, 6.24, qpos.z), _low_col_shape)
		elif absi((cell.gx * 11 + cell.gz * 7 + i * 13) * 2654435761 >> 5) % 100 < 58:
			# P8-B1: Kenney City Kit (Industrial) CC0 warehouse — real
			# varied silhouettes (sheds, plants, chimneys) vs procedural.
			var ind_key := BuildingLib.pick_industrial_key(cell.gx, cell.gz, i)
			var ind_built: Dictionary = BuildingLib.build_building_node(ind_key, 450.0,
				CityGridData.District.INDUSTRIAL, cell.gx, cell.gz, i)
			if not ind_built.is_empty():
				var ind_root: Node3D = ind_built["node"]
				var ind_size: Vector3 = ind_built["size"]
				ind_root.position = Vector3(qpos.x, 0.24, qpos.z)
				ind_root.rotation_degrees.y = rot_y
				ind_root.set_meta("asset_key", ind_key)
				root.add_child(ind_root)
				var ind_col := BoxShape3D.new()
				ind_col.size = Vector3(ind_size.z, ind_size.y, ind_size.x) if absi(int(rot_y)) % 180 == 90 else ind_size # P9-WS3 real extents
				_add_box_collider(root, Vector3(qpos.x, 0.24 + ind_size.y * 0.5, qpos.z), ind_col)
				# Landmark plant beside some warehouses: chimney / water
				# tower / tank — district silhouette from any street.
				var lm_roll := absi((cell.gx * 3 + cell.gz * 19 + i * 23) * 2246822519 >> 4) % 100
				if lm_roll < 34:
					var lm_key: String = ["ind_chimney", "ind_watertower", "ind_tank"][lm_roll % 3]
					var lm: Dictionary = BuildingLib.build_building_node(lm_key, 520.0,
						CityGridData.District.INDUSTRIAL, cell.gx, cell.gz, i)
					if not lm.is_empty():
						var lm_root: Node3D = lm["node"]
						lm_root.position = Vector3(qpos.x + (16.0 if qpos.x < 0.0 else -16.0),
							0.24, qpos.z + (15.0 if qpos.z < 0.0 else -15.0))
						root.add_child(lm_root)
			else:
				_p8_industrial_fallback(root, cell, i, qpos, style_id, variant, rot_y, st_roof, st_m)
		else:
			var ind := MeshInstance3D.new()
			ind.mesh = _get_or_build_industrial(style_id, variant)
			# Phase 3: per-style materials from the existing facade family
			# (every warehouse shared _facade_mat before): the brick
			# factory reads warm terracotta, logistics reads platinum
			# metal panel, distribution reads stone, cold storage reads
			# glassy blue-white; the silo plant keeps the base facade.
			ind.material_override = _district_mat(CityGridData.District.INDUSTRIAL, cell.gx, cell.gz, i) # P7-5
			ind.position = Vector3(qpos.x, 0.24, qpos.z)
			ind.rotation_degrees.y = rot_y
			ind.scale = Vector3(1.0, 0.85 + float(absi((cell.gx + cell.gz * 3 + i) * 40503 >> 3) % 50) / 100.0, 1.0) # P8-B1 height variety
			ind.visibility_range_end = 450.0
			root.add_child(ind)
			_add_box_collider(root, Vector3(qpos.x, 14.24, qpos.z), _bldg_col_shape)

			# Industrial Rooftop Ventilators — Phase 3: seated on each
			# style's real roof height (style 4's kit was buried inside
			# its 10 m hall at the old shared 8.8) + solar arrays on a
			# deterministic third of warehouses.
			var roof_top := 9.5 if style_id == 0 else (11.0 if style_id == 4 else 8.8)
			_append_rooftop_equipment(st_roof, st_m, qpos, rot_y, false, (cell.gx + cell.gz + i) % 3 == 0, roof_top)

		var sx := -1.0 if qpos.x < 0.0 else 1.0
		var sz := -1.0 if qpos.z < 0.0 else 1.0
		_append_streetlight(st_m, st_led, Vector3(sx * 9.5, 0.24, sz * 22.0), 0.0 if sx < 0.0 else 180.0, 8.5)
		_add_box_xf(st_c, Transform3D.IDENTITY, Vector3(sx * 9.6, 0.74, sz * 15.0), Vector3(0.6, 1.0, 4.5))
		# Industrial perimeter fence rails on outer lot edges
		_add_box_xf(st_m, Transform3D.IDENTITY, Vector3(qpos.x, 1.05, qpos.z + sz * 19.5), Vector3(34.0, 0.14, 0.14))
		_add_box_xf(st_m, Transform3D.IDENTITY, Vector3(qpos.x + sx * 19.5, 1.05, qpos.z), Vector3(0.14, 0.14, 34.0))

		# Phase 4: street-edge rhythm on industrial roads — a bollard
		# row along the road-facing lot edge (the Financial streetscape
		# vocabulary) and a planter tree on a deterministic third of
		# warehouse lots, softening the freight streets. Batched only.
		if cell.road_mask != 0:
			var is_yard := (cell.gx + cell.gz + i) % 5 == 4
			if (cell.road_mask & (CityGridData.DIR_E | CityGridData.DIR_W)) != 0:
				for bz in [-13.5, -4.5, 4.5, 13.5]:
					_add_box_xf(st_m, Transform3D.IDENTITY, Vector3(qpos.x + bz, 0.66, qpos.z - sz * 20.6), Vector3(0.22, 0.84, 0.22))
				if not is_yard and (cell.gx + cell.gz + i) % 3 == 0:
					# Phase 5: species + hash scale jitter on the planter tree.
					_append_broadleaf_tree(st_c, st_bark, st_leaf, Vector3(qpos.x - sx * 12.0, 0.24, qpos.z - sz * 16.0), 0.95 * _p5_scale_jitter(cell.gx, cell.gz, i, 606, 0.15), true, _p5_species_pick(cell.gx, cell.gz, i, 506, [0, 1, 3]))
				else:
					# Phase 5: shrub tufts along the lot edge where no
					# planter tree stands (yards included) — the freight
					# streets' bare aprons get a green edge, batched into
					# the existing foliage batch only.
					_append_shrub_tuft(st_leaf, Vector3(qpos.x - sx * 12.0, 0.24, qpos.z - sz * 17.6), 0.85)
					_append_shrub_tuft(st_leaf, Vector3(qpos.x + sx * 5.0, 0.24, qpos.z - sz * 17.6), 0.7)
			elif (cell.road_mask & (CityGridData.DIR_N | CityGridData.DIR_S)) != 0:
				for bz in [-13.5, -4.5, 4.5, 13.5]:
					_add_box_xf(st_m, Transform3D.IDENTITY, Vector3(qpos.x - sx * 20.6, 0.66, qpos.z + bz), Vector3(0.22, 0.84, 0.22))
				if not is_yard and (cell.gx + cell.gz + i) % 3 == 0:
					_append_broadleaf_tree(st_c, st_bark, st_leaf, Vector3(qpos.x - sx * 16.0, 0.24, qpos.z - sz * 12.0), 0.95 * _p5_scale_jitter(cell.gx, cell.gz, i, 606, 0.15), true, _p5_species_pick(cell.gx, cell.gz, i, 506, [0, 1, 3]))
				else:
					_append_shrub_tuft(st_leaf, Vector3(qpos.x - sx * 17.6, 0.24, qpos.z - sz * 12.0), 0.85)
					_append_shrub_tuft(st_leaf, Vector3(qpos.x - sx * 17.6, 0.24, qpos.z + sz * 5.0), 0.7)

# ==============================================================================
# DISTRICT 4: HIGHWAY CORRIDOR (Jersey Barriers, Gantries, High-Mast Lamps)
# ==============================================================================

func _populate_highway_corridor(root: Node3D, cell: CityGridData.CellData, st_c: SurfaceTool, st_m: SurfaceTool, st_led: SurfaceTool, st_bark: SurfaceTool, st_leaf: SurfaceTool) -> void:
	if cell.feature == CityGridData.RoadFeature.STRAIGHT:
		var rot_y := 90.0 if _is_ew_road(cell) else 0.0
		var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), Vector3.ZERO)
		# Continuous concrete Jersey edge barriers along highway shoulders
		for sx in [-8.4, 8.4]:
			_add_box_xf(st_c, xf, Vector3(sx, 0.55, 0.0), Vector3(0.65, 1.1, 96.0))
			# P10 WS2: honest collider matching the visual barrier
			# (was visual-only: cars drove through concrete).
			var jb := StaticBody3D.new()
			jb.name = "JerseyBarrierCol"
			jb.rotation_degrees.y = rot_y
			var jc := CollisionShape3D.new()
			var js := BoxShape3D.new()
			js.size = Vector3(0.65, 1.1, 96.0)
			jc.shape = js
			jb.position = xf * Vector3(sx, 0.55, 0.0)
			jb.add_child(jc)
			root.add_child(jb)
		# Highway gantry sign arch every 3rd cell
		if (cell.gx + cell.gz) % 3 == 0:
			for sx in [-9.2, 9.2]:
				_add_box_xf(st_m, xf, Vector3(sx, 4.2, 0.0), Vector3(0.45, 8.4, 0.45))
			_add_box_xf(st_m, xf, Vector3(0.0, 8.2, 0.0), Vector3(18.8, 0.55, 0.55))
			_add_signage_board(root, st_m, xf * Vector3(0.0, 8.0, 0.2), rot_y, (cell.gx + cell.gz) % 4)
		# Dual high-mast highway lamps
		_append_streetlight(st_m, st_led, xf * Vector3(-9.2, 0.0, -24.0), rot_y, 10.5)
		_append_streetlight(st_m, st_led, xf * Vector3(9.2, 0.0, 24.0), rot_y + 180.0, 10.5)

	# Roadside trees & commercial beltway buildings set well back from the highway
	var rng := RandomNumberGenerator.new()
	rng.seed = cell.seed_val + 313
	if cell.feature == CityGridData.RoadFeature.STRAIGHT or cell.feature == CityGridData.RoadFeature.CORNER:
		var hw_idx := (cell.gx + cell.gz) % 3
		for side_i in range(2):
			var b_pos := Vector3(-34.0 if side_i == 0 else 34.0, 0.10, -26.0 if side_i == 0 else 26.0)
			if _is_ew_road(cell):
				b_pos = Vector3(-26.0 if side_i == 0 else 26.0, 0.10, -34.0 if side_i == 0 else 34.0)
			var hw_b := MeshInstance3D.new()
			if hw_idx == 0:
				hw_b.mesh = _get_or_build_industrial(3 + side_i, (cell.gx + side_i) % 2)
				hw_b.material_override = _district_mat(CityGridData.District.HIGHWAY, cell.gx, cell.gz, side_i) # P7-5 concrete
			elif hw_idx == 1:
				hw_b.mesh = _get_or_build_downtown_building(6 if side_i == 0 else 3, side_i)
				hw_b.material_override = _district_mat(CityGridData.District.HIGHWAY, cell.gx, cell.gz, side_i + 2) # P7-5
			else:
				hw_b.mesh = _get_or_build_suburb_building(6 if side_i == 0 else 4)
				hw_b.material_override = _district_mat(CityGridData.District.HIGHWAY, cell.gx, cell.gz, side_i + 4) # P7-5
			hw_b.position = b_pos
			hw_b.rotation_degrees.y = (90.0 if side_i == 0 else -90.0) if not _is_ew_road(cell) else (0.0 if side_i == 0 else 180.0)
			hw_b.visibility_range_end = 380.0
			root.add_child(hw_b)
			_add_box_collider(root, b_pos + Vector3(0.0, 6.0, 0.0), _low_col_shape)
	# Phase 5: species mix on the verge trees (same rng draw order/count —
	# the species pick and tuft scale are hash-based) plus a shrub tuft
	# beside each tree so the verges read as scrub, not lone stamps.
	var hw_k := 0
	for sx in [-28.0, 28.0]:
		for sz in [-26.0, 26.0]:
			var hw_pos := Vector3(sx + rng.randf_range(-3.0, 3.0), 0.1, sz + rng.randf_range(-3.0, 3.0))
			_append_broadleaf_tree(st_c, st_bark, st_leaf, hw_pos, rng.randf_range(0.95, 1.35), false, _p5_species_pick(cell.gx, cell.gz, hw_k, 507, [0, 1, 2, 3]))
			_append_shrub_tuft(st_leaf, hw_pos + Vector3(3.4, 0.02, 2.4), 0.7 + 0.3 * _p5_hash01(cell.gx, cell.gz, hw_k, 607))
			hw_k += 1

# ==============================================================================
# B3 (Plan B, Phase 3): NEIGHBOURHOOD RETAIL ( ) for inland
# Suburbs_Coastal. The B2 survey proved the inland suburbs have no
# commercial building type at all (houses/villas/condos + gardens only;
# hotels/apartments live on the coastal strip). B3 adds ONE new type —
# a low-rise procedural retail block — placed sparsely and
# deterministically on inland road-fronting residential quadrants.
# Selection is a pure function of (gx, gz, quadrant), independent of
# build order: an eligible quadrant (inland, not a garden, cell carries
# a road) whose retail hash is a candidate (1 in SUBURB_RETAIL_MODULUS)
# and the strict priority maximum among eligible candidates in its
# 4-neighbourhood in global quadrant space — so two shops can never be
# edge-adjacent. A selected quadrant replaces the house that would
# have been built there; everything else is untouched.
#
# PINNING (Ashraf's decision after the 1-in-3 density retune): the
# original B3 selection at SUBURB_RETAIL_PIN_MODULUS is computed first
# and PINNED — those quadrants always become shops. The density layer
# (SUBURB_RETAIL_MODULUS) then adds shops only where it neither
# displaces nor edge-touches a pinned shop: a density candidate
# edge-adjacent to any pinned shop is rejected outright, and the
# priority competition runs among the remaining candidates with the
# pinned shops treated as already-occupied blockers.
# ==============================================================================

const SUBURB_RETAIL_MODULUS := 3
const SUBURB_RETAIL_PIN_MODULUS := 6

static func _suburb_retail_hash(gx: int, gz: int, i: int, salt: int) -> int:
	var h := gx * 374761393 + gz * 668265263 + i * 1442695041 + salt * 2246822519
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return h

static func _suburb_retail_posmod(v: int, m: int) -> int:
	var r := v % m
	return r + m if r < 0 else r

## The populate's own near_water test, factored for an arbitrary cell.
static func _suburb_cell_near_water(grid_data: CityGridData, c: CityGridData.CellData) -> bool:
	if c.gz == 0 or c.gx == 19:
		return true
	if grid_data:
		for off in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0)]:
			var nb := grid_data.get_cell(c.gx + off.x, c.gz + off.y)
			if nb and nb.is_coastal_water:
				return true
	return false

## Eligibility mirrors the tests the populate itself applies: a
## residential (non-garden) quadrant of an inland Suburbs_Coastal cell
## that carries a road. Coastal-strip, reserved, marina, beach and
## water cells can never qualify (strip cells are near_water, reserved
## cells are near_water or roadless, water cells fail the water test).
func _suburb_retail_eligible(grid_data: CityGridData, gx: int, gz: int, i: int) -> bool:
	if grid_data == null:
		return false
	var c := grid_data.get_cell(gx, gz)
	if c == null:
		return false
	if c.district != CityGridData.District.SUBURBS_COASTAL:
		return false
	if c.is_coastal_water:
		return false
	if c.road_mask == 0:
		return false
	if (gx * 3 + gz + i) % 8 == 7:
		return false
	if _suburb_cell_near_water(grid_data, c):
		return false
	return true

static func _suburb_retail_candidate_m(gx: int, gz: int, i: int, modulus: int) -> bool:
	return _suburb_retail_posmod(_suburb_retail_hash(gx, gz, i, 13), modulus) == 0

static func _suburb_retail_candidate(gx: int, gz: int, i: int) -> bool:
	return _suburb_retail_candidate_m(gx, gz, i, SUBURB_RETAIL_MODULUS)

## Strict priority maximum among eligible candidates at `modulus` in
## the 4-neighbourhood (global quadrant space): this quadrant wins iff
## no eligible candidate neighbour carries a higher salt-77 priority
## (lexicographic global-quadrant tie-break). In the density layer
## (`density` set), neighbours blocked by a pinned shop do not
## compete — the competition runs among the remaining candidates only.
func _suburb_retail_priority_max(grid_data: CityGridData, gx: int, gz: int, i: int, modulus: int, density: bool) -> bool:
	var qx := gx * 2 + (i % 2)
	var qz := gz * 2 + (i / 2)
	var my_prio := _suburb_retail_hash(gx, gz, i, 77)
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nqx: int = qx + d.x
		var nqz: int = qz + d.y
		if nqx < 0 or nqz < 0 or nqx > 39 or nqz > 39:
			continue
		var ngx: int = nqx / 2
		var ngz: int = nqz / 2
		var ni: int = (nqx % 2) + (nqz % 2) * 2
		if not _suburb_retail_eligible(grid_data, ngx, ngz, ni):
			continue
		if not _suburb_retail_candidate_m(ngx, ngz, ni, modulus):
			continue
		if density and _suburb_retail_touches_pin(grid_data, ngx, ngz, ni):
			continue
		var np := _suburb_retail_hash(ngx, ngz, ni, 77)
		if np > my_prio:
			return false
		if np == my_prio and (nqx > qx or (nqx == qx and nqz > qz)):
			return false
	return true

## The original B3 selection, reproduced exactly (the pre-density
## rule): an eligible candidate at SUBURB_RETAIL_PIN_MODULUS that is
## the strict priority maximum among eligible pin-modulus candidates.
## These quadrants are PINNED — they always become shops, whatever
## the density layer decides around them.
func _suburb_retail_pinned(grid_data: CityGridData, gx: int, gz: int, i: int) -> bool:
	if not _suburb_retail_eligible(grid_data, gx, gz, i):
		return false
	if not _suburb_retail_candidate_m(gx, gz, i, SUBURB_RETAIL_PIN_MODULUS):
		return false
	return _suburb_retail_priority_max(grid_data, gx, gz, i, SUBURB_RETAIL_PIN_MODULUS, false)

## True when any 4-neighbour in global quadrant space is a pinned shop.
func _suburb_retail_touches_pin(grid_data: CityGridData, gx: int, gz: int, i: int) -> bool:
	var qx := gx * 2 + (i % 2)
	var qz := gz * 2 + (i / 2)
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nqx: int = qx + d.x
		var nqz: int = qz + d.y
		if nqx < 0 or nqz < 0 or nqx > 39 or nqz > 39:
			continue
		if _suburb_retail_pinned(grid_data, nqx / 2, nqz / 2, (nqx % 2) + (nqz % 2) * 2):
			return true
	return false

func _suburb_retail_selected(grid_data: CityGridData, gx: int, gz: int, i: int) -> bool:
	if not _suburb_retail_eligible(grid_data, gx, gz, i):
		return false
	# Layer 1 — the pinned originals (B3 selection): always shops.
	if _suburb_retail_pinned(grid_data, gx, gz, i):
		return true
	if not _suburb_retail_candidate(gx, gz, i):
		return false
	# Layer 2 — density additions: a candidate edge-adjacent to any
	# pinned shop is rejected (pinned shops are already-occupied
	# blockers, so no pinned quadrant can be a competitor below)...
	if _suburb_retail_touches_pin(grid_data, gx, gz, i):
		return false
	# ...and the priority competition runs among the remaining
	# candidates only.
	return _suburb_retail_priority_max(grid_data, gx, gz, i, SUBURB_RETAIL_MODULUS, true)

## One neighbourhood retail block: a 1–2 storey procedural shop fitted
## to the quadrant. The body is a plain concrete-batch block; the
## retail read comes from the fitted ground-floor machinery proven in
## B1/B2 (open-doorway storefront on the inner-x face, glazed returns
## on the other faces, LED signage bands), a forecourt apron, a
## parapet cap and the shared rooftop-equipment helper. A hash third
## of shops get a second storey with a glass window band. Placement is
## world-axis aligned like the fitted ground floor itself, so the
## frontage faces the cell-centre road exactly as the district's other
## storefronts do. Consumes no rng: the decorative vegetation of every
## other quadrant in the cell stays bit-identical.
func _append_suburb_retail_shop(root: Node3D, st_store: SurfaceTool, st_awn: SurfaceTool, st_m: SurfaceTool, st_c: SurfaceTool, st_led: SurfaceTool, st_roof: SurfaceTool, st_bglass: SurfaceTool, st_bark: SurfaceTool, st_leaf: SurfaceTool, cell: CityGridData.CellData, i: int, qpos: Vector3) -> void:
	var sx := -1.0 if qpos.x < 0.0 else 1.0
	var sz := -1.0 if qpos.z < 0.0 else 1.0
	var vh := _suburb_retail_hash(cell.gx, cell.gz, i, 29)
	var two_storey := _suburb_retail_posmod(vh, 3) == 0
	var has_solar := _suburb_retail_posmod(vh, 2) == 0
	var depth_x := 18.0 if two_storey else 16.0
	var width_z := 24.0 if two_storey else 22.0
	var wall_h := 10.4 if two_storey else 5.6
	var base_y := 0.22

	# Body: one concrete-batch block + the same low collider the house
	# it replaces would have used.
	_add_box_xf(st_c, Transform3D.IDENTITY, Vector3(qpos.x, base_y + wall_h * 0.5, qpos.z), Vector3(depth_x, wall_h, width_z))
	_add_box_collider(root, Vector3(qpos.x, 6.22, qpos.z), _low_col_shape)

	# Fitted retail ground floor (B1/B2 machinery).
	_fin_pilot_ground_floor(st_store, st_awn, st_m, st_c, st_led, cell, i, qpos, Vector3(depth_x, wall_h, width_z))
	# Dark recess panel just inside the open doorway: without it the
	# solid body's culled interior would show through the opening.
	_add_box_xf(st_m, Transform3D.IDENTITY, Vector3(qpos.x - sx * (depth_x * 0.5 - 0.30), base_y + 1.45, qpos.z), Vector3(0.7, 2.9, 2.6))

	# Forecourt apron in front of the entrance face.
	_add_box_xf(st_c, Transform3D.IDENTITY, Vector3(qpos.x - sx * (depth_x * 0.5 + 2.5), 0.24, qpos.z), Vector3(5.0, 0.08, width_z * 0.85))

	# Second storey: glass window band + metal sill/header strips on
	# the front and both side faces (rear stays a plain service wall).
	if two_storey:
		var band_faces: Array = [
			[Vector3(qpos.x - sx * (depth_x * 0.5 + 0.06), base_y, qpos.z), 90.0 if sx < 0.0 else -90.0, clampf(width_z - 3.0, 6.0, 20.0)],
			[Vector3(qpos.x, base_y, qpos.z - sz * (width_z * 0.5 + 0.06)), 0.0 if sz < 0.0 else 180.0, clampf(depth_x - 3.0, 6.0, 16.0)],
			[Vector3(qpos.x, base_y, qpos.z + sz * (width_z * 0.5 + 0.06)), 180.0 if sz < 0.0 else 0.0, clampf(depth_x - 3.0, 6.0, 16.0)],
		]
		for f in band_faces:
			var f_pos: Vector3 = f[0]
			var f_rot: float = f[1]
			var f_w: float = f[2]
			var f_xf := Transform3D(Basis(Vector3.UP, deg_to_rad(f_rot)), f_pos)
			_add_vertical_wall_quad_uv(st_bglass, f_xf, Vector3(0.0, 7.9, 0.0), f_w, 2.3, Rect2(0.0, 0.0, 1.0, 1.0))
			_add_box_xf(st_m, f_xf, Vector3(0.0, 9.18, 0.02), Vector3(f_w, 0.22, 0.18))
			_add_box_xf(st_m, f_xf, Vector3(0.0, 6.62, 0.02), Vector3(f_w, 0.22, 0.18))

	# Flat roof: cap slab + parapet rim on all four sides.
	var roof_y := base_y + wall_h
	_add_box_xf(st_c, Transform3D.IDENTITY, Vector3(qpos.x, roof_y + 0.08, qpos.z), Vector3(depth_x + 0.4, 0.16, width_z + 0.4))
	_add_box_xf(st_c, Transform3D.IDENTITY, Vector3(qpos.x - (depth_x * 0.5 + 0.17), roof_y + 0.38, qpos.z), Vector3(0.35, 0.6, width_z + 0.7))
	_add_box_xf(st_c, Transform3D.IDENTITY, Vector3(qpos.x + (depth_x * 0.5 + 0.17), roof_y + 0.38, qpos.z), Vector3(0.35, 0.6, width_z + 0.7))
	_add_box_xf(st_c, Transform3D.IDENTITY, Vector3(qpos.x, roof_y + 0.38, qpos.z - (width_z * 0.5 + 0.17)), Vector3(depth_x + 0.7, 0.6, 0.35))
	_add_box_xf(st_c, Transform3D.IDENTITY, Vector3(qpos.x, roof_y + 0.38, qpos.z + (width_z * 0.5 + 0.17)), Vector3(depth_x + 0.7, 0.6, 0.35))

	# Shared rooftop equipment (chiller, bulkhead, mast; solar panels
	# on hash-selected shops), seated on the roof slab.
	_append_rooftop_equipment(st_roof, st_m, qpos, 0.0, false, has_solar, roof_y + 0.16)

	# One broadleaf at the lot's back corner, as on residential lots.
	# Phase 5: species + small hash scale jitter (consumes no rng, so the
	# B3 bit-identity argument for neighbouring quadrants still holds).
	_append_broadleaf_tree(st_c, st_bark, st_leaf, Vector3(qpos.x + sx * 16.5, 0.22, qpos.z + sz * 16.0), 0.95 * _p5_scale_jitter(cell.gx, cell.gz, i, 608, 0.10), false, _p5_species_pick(cell.gx, cell.gz, i, 508, [0, 1]))

# ==============================================================================
# DISTRICT 5: SUBURBS & COASTAL PARK (Hotels, Apartments, Villas, Palms)
# ==============================================================================

func _populate_suburbs_coastal_quadrants(root: Node3D, cell: CityGridData.CellData, grid_data: CityGridData, quad_centers: Array, st_m: SurfaceTool, st_c: SurfaceTool, st_led: SurfaceTool, st_bark: SurfaceTool, st_leaf: SurfaceTool, st_palm: SurfaceTool, st_wd: SurfaceTool, st_store: SurfaceTool, st_awn: SurfaceTool, st_roof: SurfaceTool, st_bglass: SurfaceTool, st_ac: SurfaceTool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = cell.seed_val + 509

	# Check if on coastal strip (gz == 0 / gx == 19) or adjacent to coastal water
	var near_water := (cell.gz == 0 or cell.gx == 19)
	if not near_water and grid_data:
		for off in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0)]:
			var nb := grid_data.get_cell(cell.gx + off.x, cell.gz + off.y)
			if nb and nb.is_coastal_water:
				near_water = true
				break

	for i in range(quad_centers.size()):
		var qpos: Vector3 = quad_centers[i]
		# Never generate buildings/storefronts/rooftops on the seaward beach half of North (gz==0) or East (gx==19) coastal road cells
		if (cell.gz == 0 and qpos.z < 0.0) or (cell.gx == 19 and qpos.x > 0.0):
			continue
		var sx := -1.0 if qpos.x < 0.0 else 1.0
		var sz := -1.0 if qpos.z < 0.0 else 1.0
		var rot_y := float((i + cell.gx) % 4) * 90.0

		if near_water:
			# Coastal Strip: alternating Seaside Parks, Beachfront Resort Hotels, and Modern Sea-View Apartments!
			var coastal_role := (cell.gx + cell.gz + i) % 3
			# Force Beachfront Resort Hotel (27x27m) on the interactive Coastal Cafe (5,0 i=3) & Seafood Restaurant (4,0 i=3) lots
			if (cell.gx == 5 and cell.gz == 0 and i == 3) or (cell.gx == 4 and cell.gz == 0 and i == 3):
				coastal_role = 1
			match coastal_role:
				0: # Coastal Park / Promenade Walkway with Gazebo, Palms & Benches
					_add_box_xf(st_c, Transform3D.IDENTITY, Vector3(qpos.x, 0.25, qpos.z), Vector3(32.0, 0.08, 3.2))
					_add_box_xf(st_c, Transform3D.IDENTITY, Vector3(qpos.x, 0.25, qpos.z), Vector3(3.2, 0.08, 32.0))
					_append_bench(st_wd, st_m, Vector3(qpos.x - 4.0, 0.26, qpos.z + 2.6), 90.0)
					_append_palm_tree(st_bark, st_palm, Vector3(qpos.x - 10.0, 0.22, qpos.z - 10.0), rng.randf_range(0.95, 1.25))
					_append_palm_tree(st_bark, st_palm, Vector3(qpos.x + 10.0, 0.22, qpos.z + 10.0), rng.randf_range(0.90, 1.20))
					_append_broadleaf_tree(st_c, st_bark, st_leaf, Vector3(qpos.x + 9.0, 0.22, qpos.z - 9.0), rng.randf_range(0.9, 1.2), false, _p5_species_pick(cell.gx, cell.gz, i, 509, [0, 1, 3]))

				1: # Luxury Beachfront Resort Hotel (3 distinct resort silhouettes + contrasting materials)
					var hotel := MeshInstance3D.new()
					hotel.mesh = _get_or_build_coastal_hotel((cell.gx + cell.gz + i) % 3)
					var h_pal := (cell.gx + i) % 3
					hotel.material_override = _coastal_mat(cell.gx, cell.gz, i) # P7-5 white/aqua hotels
					hotel.position = Vector3(qpos.x, 0.22, qpos.z)
					hotel.rotation_degrees.y = rot_y
					hotel.scale = Vector3(1.0, 0.86 + float(absi((cell.gx + cell.gz * 7 + i) * 2654435761 >> 9) % 44) / 100.0, 1.0) # P8-B1
					hotel.visibility_range_end = 500.0
					root.add_child(hotel)
					var is_interactive_cafe := (cell.gx == 5 and cell.gz == 0 and i == 3)
					var is_interactive_rest := (cell.gx == 4 and cell.gz == 0 and i == 3)
					var is_interactive := is_interactive_cafe or is_interactive_rest
					if is_interactive:
						_add_box_collider(root, Vector3(qpos.x, 15.8, qpos.z), _bldg_upper_col_shape)
					else:
						_add_box_collider(root, Vector3(qpos.x, 14.22, qpos.z), _bldg_col_shape)

					if cell.road_mask != 0:
						# B2 (Plan B, Phase 2): road-fronting resort hotels
						# get the fitted ground-floor treatment proven in
						# Financial (B1) — open-doorway entrance on the
						# inner-x face, glazed frontage + signage on the
						# remaining faces — sized from the variant's
						# ground-floor main mass (see
						# _get_or_build_coastal_hotel): v0 27x27 @ centre,
						# v1 28x22 @ (0,-2), v2 28x28 @ centre. The plan
						# offset rotates with the hotel; x/z swap on odd
						# 90-degree rotations, as B1 did for GLB towers.
						var h_variant := (cell.gx + cell.gz + i) % 3
						var h_size := Vector3(27.0, 34.8, 27.0)
						var h_off := Vector3.ZERO
						if h_variant == 1:
							h_size = Vector3(28.0, 31.2, 22.0)
							h_off = Vector3(0.0, 0.0, -2.0)
						elif h_variant == 2:
							h_size = Vector3(28.0, 37.8, 28.0)
						var h_off_world := Basis(Vector3.UP, deg_to_rad(rot_y)) * h_off
						var h_size_world := h_size
						if int(absf(rot_y)) % 180 == 90:
							h_size_world = Vector3(h_size.z, h_size.y, h_size.x)
						_fin_pilot_ground_floor(st_store, st_awn, st_m, st_c, st_led, cell, i, qpos, h_size_world, h_off_world)
					else:
						# Roadless coastal lots keep the original
						# single-face Coastal Cafe / Dining Terrace.
						var store_pos := Vector3(qpos.x - sx * 13.6, 0.22, qpos.z)
						var store_rot := 90.0 if sx < 0.0 else -90.0
						var shop_idx := 0 if is_interactive_cafe else (1 if is_interactive_rest else 0)
						_append_commercial_storefront(st_store, st_awn, st_m, store_pos, store_rot, 16.0, shop_idx, is_interactive)

					# Wrap-around oceanfront glass railings
					_append_glass_balconies(st_bglass, st_m, qpos + Vector3(0.0, 0.0, 12.8), rot_y, 4, 22.0, 2.2)

					# Rooftop equipment
					_append_rooftop_equipment(st_roof, st_m, qpos, rot_y, false, false, 30.0)
					# P8-B1 hotel roof silhouette (dome/spire/stepped mix).
					_p8_roof_variant(st_c, qpos, 33.0, 20.0, cell.gx * 13 + cell.gz * 29 + i * 3)
					_append_palm_tree(st_bark, st_palm, Vector3(qpos.x - sx * 13.0, 0.22, qpos.z - sz * 13.0), 1.15)

				2: # Modern Coastal Terrace Apartments (Staggered balconies, solar panels, grocery store)
					var apt := MeshInstance3D.new()
					# Phase 3: variant keyed on the cell as well as the
					# quadrant (was i % 2 — the identical twin repeated
					# in every cell at the same quadrant index) and a
					# third height (5 floors) joins the set; the formula
					# shifts by +2/+1/+1 across east/south/in-cell
					# neighbours, so no two edge-neighbours match.
					var apt_variant := (cell.gx * 2 + cell.gz + i) % 3
					apt.mesh = _get_or_build_modern_apartments(apt_variant)
					apt.material_override = _coastal_mat(cell.gx, cell.gz, i) if near_water else _district_mat(CityGridData.District.SUBURBS_COASTAL, cell.gx, cell.gz, i) # P7-5
					apt.position = Vector3(qpos.x, 0.22, qpos.z)
					apt.rotation_degrees.y = rot_y
					apt.visibility_range_end = 450.0
					root.add_child(apt)
					_add_box_collider(root, Vector3(qpos.x, 12.22, qpos.z), _bldg_col_shape)

					# Street-level Supermarket / Fresh Market with green awning
					var store_pos := Vector3(qpos.x - sx * 12.6, 0.22, qpos.z)
					var store_rot := 90.0 if sx < 0.0 else -90.0
					_append_commercial_storefront(st_store, st_awn, st_m, store_pos, store_rot, 14.0, 2)

					# Solar panels on roof — Phase 3: kit seated on the
					# variant's real roof (local top = 5.6 + floors*5.6);
					# at the old fixed 22.0 the taller variants' chiller
					# and solar array were buried inside the top floor.
					_append_rooftop_equipment(st_roof, st_m, qpos, rot_y, false, true, 5.6 + float(3 + apt_variant) * 5.6)
					_append_glass_balconies(st_bglass, st_m, qpos + Vector3(0.0, 0.0, 11.8), rot_y, 3, 16.0, 1.8)
					_append_palm_tree(st_bark, st_palm, Vector3(qpos.x + sx * 12.5, 0.22, qpos.z - sz * 12.5), 1.05)

		else:
			# Inland Suburbs: ~87.5% American Detached Houses, Villas & Neighborhood Condos + ~12.5% Gardens
			if (cell.gx * 3 + cell.gz + i) % 8 == 7:
				# Cross stone pathways + octagonal garden gazebo pavilion + multi-species trees
				_add_textured_box_xf(st_c, Transform3D.IDENTITY, Vector3(qpos.x, 0.25, qpos.z), Vector3(28.0, 0.08, 2.8))
				_add_textured_box_xf(st_c, Transform3D.IDENTITY, Vector3(qpos.x, 0.25, qpos.z), Vector3(2.8, 0.08, 28.0))
				# Central garden gazebo / pergola
				_add_textured_box_xf(st_c, Transform3D.IDENTITY, Vector3(qpos.x, 0.32, qpos.z), Vector3(6.4, 0.20, 6.4))
				for gx_p in [-2.4, 2.4]:
					for gz_p in [-2.4, 2.4]:
						_add_box_xf(st_m, Transform3D.IDENTITY, Vector3(qpos.x + gx_p, 1.85, qpos.z + gz_p), Vector3(0.24, 3.0, 0.24))
				_add_box_xf(st_wd, Transform3D.IDENTITY, Vector3(qpos.x, 3.45, qpos.z), Vector3(6.8, 0.24, 6.8))
				_append_bench(st_wd, st_m, Vector3(qpos.x - 4.2, 0.26, qpos.z + 2.2), 90.0)
				_append_bench(st_wd, st_m, Vector3(qpos.x + 4.2, 0.26, qpos.z - 2.2), -90.0)
				_append_palm_tree(st_bark, st_palm, Vector3(qpos.x - 8.5, 0.22, qpos.z - 8.5), rng.randf_range(0.9, 1.2))
				_append_palm_tree(st_bark, st_palm, Vector3(qpos.x + 8.5, 0.22, qpos.z - 8.5), rng.randf_range(0.85, 1.1))
				_append_broadleaf_tree(st_c, st_bark, st_leaf, Vector3(qpos.x + 8.0, 0.22, qpos.z + 8.0), rng.randf_range(0.9, 1.25), false, _p5_species_pick(cell.gx, cell.gz, i, 510, [0, 1, 3]))
				_append_broadleaf_tree(st_c, st_bark, st_leaf, Vector3(qpos.x - 8.0, 0.22, qpos.z + 8.0), rng.randf_range(0.8, 1.1), false, _p5_species_pick(cell.gx, cell.gz, i, 511, [1, 0, 3]))
			elif cell.road_mask != 0 and _suburb_retail_selected(grid_data, cell.gx, cell.gz, i):
				# B3 (Plan B, Phase 3): a deterministic sparse minority
				# of inland road-fronting residential quadrants host
				# the new neighbourhood retail block instead of a
				# house (see the B3 section above the populate).
				_append_suburb_retail_shop(root, st_store, st_awn, st_m, st_c, st_led, st_roof, st_bglass, st_bark, st_leaf, cell, i, qpos)
			else:
				# Phase 4: on road cells the house is addressed to its
				# street — its front (the walkway/driveway side, local
				# +Z) turns to face the road instead of a random
				# compass point. Off-road lots keep the legacy rotation.
				var house_rot := rot_y
				var fronts_ew := (cell.road_mask & (CityGridData.DIR_E | CityGridData.DIR_W)) != 0
				if cell.road_mask != 0:
					if fronts_ew:
						house_rot = 0.0 if sz < 0.0 else 180.0
					else:
						house_rot = 90.0 if sx < 0.0 else -90.0
				# P8-B1: Kenney City Kit (Suburban) CC0 houses on a
				# deterministic ~45% of lots — 21 real house silhouettes
				# (gables, dormers, porches) among the procedural villas.
				if absi((cell.gx * 17 + cell.gz * 5 + i * 11) * 2654435761 >> 7) % 100 < 45:
					var house_key := BuildingLib.pick_house_key(cell.gx, cell.gz, i)
					var house_built: Dictionary = BuildingLib.build_building_node(house_key,
						400.0, CityGridData.District.SUBURBS_COASTAL, cell.gx, cell.gz, i)
					if not house_built.is_empty():
						var house_root: Node3D = house_built["node"]
						var house_size: Vector3 = house_built["size"]
						house_root.position = Vector3(qpos.x, 0.22, qpos.z)
						house_root.rotation_degrees.y = house_rot
						house_root.set_meta("asset_key", house_key)
						root.add_child(house_root)
						var house_col := BoxShape3D.new()
						house_col.size = Vector3(house_size.z, house_size.y, house_size.x) if absi(int(house_rot)) % 180 == 90 else house_size # P9-WS3 real extents
						_add_box_collider(root, Vector3(qpos.x, 0.22 + house_size.y * 0.5, qpos.z), house_col)
						# Lot dressing shared with procedural houses below
						# is skipped; trees/fences follow after this branch
						# via the common tail (walkway/driveway/fence).
						var hv_xf := Transform3D(Basis(Vector3.UP, deg_to_rad(house_rot)), Vector3(qpos.x, 0.22, qpos.z))
						_add_textured_box_xf(st_c, hv_xf, Vector3(0.0, 0.04, 13.5), Vector3(4.2, 0.08, 10.5))
						_add_textured_box_xf(st_c, hv_xf, Vector3(7.2, 0.04, 11.5), Vector3(5.6, 0.08, 12.0))
						_append_palm_tree(st_bark, st_palm, Vector3(qpos.x - sx * 13.0, 0.22, qpos.z - sz * 13.0), 1.05)
						_append_broadleaf_tree(st_c, st_bark, st_leaf, Vector3(qpos.x + sx * 12.5, 0.22, qpos.z + sz * 12.0), rng.randf_range(0.85, 1.15), false, _p5_species_pick(cell.gx, cell.gz, i, 512, [0, 1, 3]))
						continue
				var res := MeshInstance3D.new()
				var v_var := (cell.gx * 3 + cell.gz * 2 + i) % 7
				res.mesh = _get_or_build_suburb_building(v_var)
				var v_pal := (cell.gx + cell.gz + i) % 4
				res.material_override = _district_mat(CityGridData.District.SUBURBS_COASTAL, cell.gx, cell.gz, i) # P7-5 pastel houses
				res.position = Vector3(qpos.x, 0.22, qpos.z)
				res.rotation_degrees.y = house_rot
				res.scale = Vector3(0.94 + float((cell.gx + i) % 3) * 0.05,
					0.88 + float(absi((cell.gx * 3 + cell.gz + i * 7) * 40503 >> 2) % 40) / 100.0,
					0.94 + float((cell.gz + i) % 3) * 0.05) # P8-B1 size variety
				res.visibility_range_end = 400.0
				root.add_child(res)
				_add_box_collider(root, Vector3(qpos.x, 6.22, qpos.z), _low_col_shape)

				# Phase 3: roof life for the flat-roofed house variants
				# (twin-volume townhouse v3, condo v6) on a deterministic
				# half of lots — the shared rooftop kit (chiller /
				# bulkhead / mast; solar on a hash third) seated on each
				# variant's real cap height. Pitched, pergola and
				# portico roofs (v0/v1/v2/v4/v5) keep their silhouettes.
				if (v_var == 3 or v_var == 6) and (cell.gx + cell.gz + i) % 2 == 0:
					var house_top := 10.1 if v_var == 3 else 14.4
					_append_rooftop_equipment(st_roof, st_m, qpos, house_rot, false, (cell.gx * 3 + cell.gz + i) % 3 == 0, house_top)

				# Residential lot enclosure: driveway, wooden yard fence, porch lamp & garden trees
				var v_xf := Transform3D(Basis(Vector3.UP, deg_to_rad(house_rot)), Vector3(qpos.x, 0.22, qpos.z))
				_add_textured_box_xf(st_c, v_xf, Vector3(0.0, 0.04, 13.5), Vector3(4.2, 0.08, 10.5)) # Front walkway
				_add_textured_box_xf(st_c, v_xf, Vector3(7.2, 0.04, 11.5), Vector3(5.6, 0.08, 12.0)) # Garage driveway
				if cell.road_mask != 0:
					# Phase 4: walkway + driveway apron extended across
					# the street-edge sidewalk to the curb, and the
					# road-side fence rebuilt in the house frame with
					# openings at the walkway and driveway. The
					# perpendicular fence keeps its legacy placement.
					_add_textured_box_xf(st_c, v_xf, Vector3(0.0, 0.04, 19.9), Vector3(4.2, 0.08, 2.4)) # Walkway to sidewalk
					_add_textured_box_xf(st_c, v_xf, Vector3(7.2, 0.04, 19.3), Vector3(5.6, 0.08, 3.8)) # Driveway apron
					if fronts_ew:
						_add_box_xf(st_wd, Transform3D.IDENTITY, Vector3(qpos.x - sx * 19.5, 0.62, qpos.z), Vector3(0.28, 0.85, 38.0))
					else:
						_add_box_xf(st_wd, Transform3D.IDENTITY, Vector3(qpos.x, 0.62, qpos.z - sz * 19.5), Vector3(38.0, 0.85, 0.28))
					_p4_front_fence(st_wd, v_xf)
				else:
					_add_box_xf(st_wd, Transform3D.IDENTITY, Vector3(qpos.x, 0.62, qpos.z - sz * 19.5), Vector3(38.0, 0.85, 0.28))
					_add_box_xf(st_wd, Transform3D.IDENTITY, Vector3(qpos.x - sx * 19.5, 0.62, qpos.z), Vector3(0.28, 0.85, 38.0))
				_append_palm_tree(st_bark, st_palm, Vector3(qpos.x - sx * 13.0, 0.22, qpos.z - sz * 13.0), 1.05)
				_append_broadleaf_tree(st_c, st_bark, st_leaf, Vector3(qpos.x + sx * 12.5, 0.22, qpos.z + sz * 12.0), rng.randf_range(0.85, 1.15), false, _p5_species_pick(cell.gx, cell.gz, i, 512, [0, 1, 3]))
				# Phase 4 furniture rhythm: a front-yard planter tree
				# on a deterministic half of road-fronting houses, set
				# in the house frame clear of walkway and driveway.
				if cell.road_mask != 0 and (cell.gx + cell.gz + i) % 2 == 1:
					# Phase 5: species + small hash scale jitter; the
					# Phase 4 position and planter are untouched.
					_append_broadleaf_tree(st_c, st_bark, st_leaf, v_xf * Vector3(-13.5, 0.01, 14.5), 0.95 * _p5_scale_jitter(cell.gx, cell.gz, i, 613, 0.10), true, _p5_species_pick(cell.gx, cell.gz, i, 513, [0, 1]))
				for ti in range(3):
					var t_off := Vector3(rng.randf_range(-14.0, 14.0), 0.22, rng.randf_range(-14.0, 14.0))
					if t_off.length() > 10.5:
						_append_shrub_tuft(st_leaf, Vector3(qpos.x + t_off.x, 0.22, qpos.z + t_off.z), rng.randf_range(0.55, 0.90))

		if cell.road_mask != 0:
			_append_streetlight(st_m, st_led, Vector3(sx * 9.5, 0.22, sz * 22.0), 0.0 if sx < 0.0 else 180.0, 6.8)

			# Phase 4 furniture rhythm: a bench on the street-edge
			# sidewalk on a deterministic half of inland quadrants,
			# facing the carriageway (the Financial bench convention).
			if not near_water and (cell.gx + cell.gz + i) % 2 == 0:
				if (cell.road_mask & (CityGridData.DIR_E | CityGridData.DIR_W)) != 0:
					_append_bench(st_wd, st_m, Vector3(qpos.x - sx * 10.0, 0.29, qpos.z - sz * 19.1), sz * 90.0)
				elif (cell.road_mask & (CityGridData.DIR_N | CityGridData.DIR_S)) != 0:
					_append_bench(st_wd, st_m, Vector3(qpos.x - sx * 19.1, 0.29, qpos.z - sz * 10.0), 0.0 if sx < 0.0 else 180.0)

# ==============================================================================
# ORGANIC ALPHA-CUTOUT TREES & PALMS (NO BLOCKY CUBES)
# ==============================================================================

# ==============================================================================
# PROGRAM 6 PHASE 2 — VEGETATION OVERHAUL
# Lollipop cause was threefold: cartoon-blob leaf texture (regenerated
# procedurally, same 256px/import), every foliage card centred on the
# trunk axis, and uniform tint. Now: cards sit in two radial rings
# offset from the axis with outward tilt, per-card tint variation, a
# shader AO gradient, thicker trunks/branches, dark soil + contact
# shade in the planter, two-tier palm crowns with coconut clusters.
# Same batches/materials => 0 new draw calls, 0 new textures.
# ==============================================================================

## Planter + soil + soft contact shade (concrete batch, vertex tint).
func _p234_planter(st_c: SurfaceTool, pos: Vector3, sc: float) -> void:
	# P9-WS3 task 6: NO planter-box collider. It was 2.6x0.75 over a
	# 0.36 m visual (invisible wall blocking walking across plaza/
	# sidewalk); even lowered to 0.34 the hero cannot step onto it.
	# The low planter is visual-only like hedges/flower beds; the
	# trunk cylinder (appended by the tree builders) still stops
	# hero/bike at the tree itself, so no wedging into the trunk.
	# Contact shade: two nested flat quads just above the pad/grass.
	st_c.set_color(Color(0.74, 0.76, 0.74))
	_add_flat_quad(st_c, pos + Vector3(0.0, 0.015, 0.0), 4.4 * sc, 4.4 * sc, 12.0)
	st_c.set_color(Color(0.60, 0.62, 0.60))
	_add_flat_quad(st_c, pos + Vector3(0.0, 0.022, 0.0), 3.4 * sc, 3.4 * sc, 12.0)
	st_c.set_color(Color.WHITE)
	_add_box_xf(st_c, Transform3D.IDENTITY.translated(pos), Vector3(0.0, 0.17, 0.0), Vector3(2.6, 0.36, 2.6))
	st_c.set_color(Color(0.34, 0.29, 0.24))
	_add_box_xf(st_c, Transform3D.IDENTITY.translated(pos), Vector3(0.0, 0.36, 0.0), Vector3(2.3, 0.06, 2.3))
	st_c.set_color(Color.WHITE)

## One ring of foliage cards offset radially from the trunk axis.
func _p234_card_ring(st_leaf: SurfaceTool, pos: Vector3, sc: float, rot: float, tint: Color, count: int, y: float, radial: float, w: float, h: float, tilt_deg: float) -> void:
	for k in range(count):
		var ang := rot + float(k) * (360.0 / float(count)) + float(k % 2) * 9.0
		var dir := Vector3(sin(deg_to_rad(ang)), 0.0, cos(deg_to_rad(ang)))
		var bright := 0.80 + fmod(absf(pos.x * 3.7 + pos.z * 5.3 + float(k) * 17.31), 1.0) * 0.38
		var warm := 0.96 + fmod(absf(pos.x * 1.3 + float(k) * 7.7), 1.0) * 0.10
		st_leaf.set_color(Color(tint.r * bright * warm, tint.g * bright, tint.b * bright * (2.0 - warm)))
		var basis := Basis(Vector3.UP, deg_to_rad(ang)) * Basis(Vector3.RIGHT, deg_to_rad(tilt_deg))
		var cpos := pos + dir * (radial * sc) + Vector3(0.0, (y + float(k % 3) * 0.28) * sc, 0.0)
		_add_textured_quad_xf(st_leaf, Transform3D(basis, cpos), w * sc, h * sc)
	st_leaf.set_color(Color.WHITE)

func _append_shrub_tuft(st_leaf: SurfaceTool, pos: Vector3, sc: float) -> void:
	var seed_rot := fmod(absf(pos.x * 19.1 + pos.z * 11.7), 180.0)
	for k in range(4):
		var ang := seed_rot + float(k) * 45.0
		var bright := 0.82 + fmod(absf(pos.x * 2.9 + float(k) * 11.3), 1.0) * 0.34
		st_leaf.set_color(Color(0.94 * bright, 1.00 * bright, 0.88 * bright)) # PROF23 wsC shrub desat
		var dir := Vector3(sin(deg_to_rad(ang)), 0.0, cos(deg_to_rad(ang)))
		_add_textured_quad_xf(st_leaf, Transform3D(Basis(Vector3.UP, deg_to_rad(ang)), pos + dir * 0.28 * sc + Vector3(0.0, 0.70 * sc, 0.0)), 2.2 * sc, 1.55 * sc) # P7-6
	st_leaf.set_color(Color.WHITE)

func _append_broadleaf_tree(st_c: SurfaceTool, st_bark: SurfaceTool, st_leaf: SurfaceTool, pos: Vector3, sc: float, with_planter: bool, species: int = 0) -> void:
	if species != 0:
		_append_tree_species(st_c, st_bark, st_leaf, pos, sc, with_planter, species)
		return
	if with_planter:
		_p234_planter(st_c, pos, sc)
	_p8_tree_colliders.append([pos, 0.30 * sc]) # P9-WS3 slimmer trunk
	_add_tapered_cylinder(st_bark, pos, 0.42 * sc, 0.20 * sc, 4.1 * sc, 7) # P7-6 sturdier trunk
	var b_rot := fmod(absf(pos.x * 13.7 + pos.z * 7.3), 180.0)
	for bi in range(3):
		var br_basis := Basis(Vector3.UP, deg_to_rad(b_rot + float(bi) * 120.0)) * Basis(Vector3.FORWARD, deg_to_rad(34.0))
		var br_xf := Transform3D(br_basis, pos + Vector3(0.0, 2.6 * sc, 0.0))
		_add_box_xf(st_bark, br_xf, Vector3(0.0, 0.85 * sc, 0.0), Vector3(0.15 * sc, 1.7 * sc, 0.15 * sc))
	# Big leafy canopy: lower ring + crown ring, offset from axis.
	_p234_card_ring(st_leaf, pos, sc, b_rot, Color(0.84, 0.90, 0.74), 6, 4.5, 1.35, 6.3, 4.7, -14.0) # PROF23 wsC desat tint
	_p234_card_ring(st_leaf, pos, sc, b_rot + 30.0, Color(0.88, 0.94, 0.76), 5, 6.1, 0.70, 5.1, 3.9, -8.0) # PROF23 wsC

# ==============================================================================
# PHASE 5 (VEGETATION) — DETERMINISTIC TREE SPECIES
# Until now every broadleaf in the city was the single 9-card tree above,
# so streets read as cloned stamps. Phase 5 adds three sibling species
# built from the same builder vocabulary (tapered-cylinder trunks into the
# bark batch, branch boxes, crossed alpha-cutout cards into the foliage
# batch, the same planter box) plus a per-species foliage tint carried in
# vertex colours — the wind shader multiplies COLOR, and geometry that
# never sets a colour defaults to white, so species 0 (the legacy tree,
# the default at every call site this phase does not touch) renders
# bit-identically. Species choice and scale jitter are pure functions of
# (gx, gz, quadrant, salt): NO rng draws are added anywhere, so every
# existing rng stream (building variants, B3 selection, vehicle pools)
# is provably unshifted. Trees stay visual-only, exactly as before — no
# tree gains or loses a collider in this phase.
#   species 1 — round canopy: shorter trunk, 3 branches, two card rings
#   species 2 — poplar: tall thin trunk, narrow stacked card column
#   species 3 — spreading shade tree: wide flat umbrella card arrangement
# ==============================================================================

static func _p5_hash01(a: int, b: int, c: int, salt: int) -> float:
	var h := a * 374761393 + b * 668265263 + c * 1442695041 + salt * 2246822519
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	var r := h % 100003
	if r < 0:
		r += 100003
	return float(r) / 100003.0

static func _p5_species_pick(gx: int, gz: int, i: int, salt: int, pool: Array) -> int:
	var idx := int(_p5_hash01(gx, gz, i, salt) * float(pool.size())) % pool.size()
	return int(pool[idx])

static func _p5_scale_jitter(gx: int, gz: int, i: int, salt: int, amt: float) -> float:
	return 1.0 + (_p5_hash01(gx, gz, i, salt) * 2.0 - 1.0) * amt

func _append_tree_species(st_c: SurfaceTool, st_bark: SurfaceTool, st_leaf: SurfaceTool, pos: Vector3, sc: float, with_planter: bool, species: int) -> void:
	if with_planter:
		_p234_planter(st_c, pos, sc)
	_p8_tree_colliders.append([pos, 0.29 * sc]) # P9-WS3 slimmer trunk
	var rot := fmod(absf(pos.x * 13.7 + pos.z * 7.3), 180.0) + float(species) * 47.0
	match species:
		1: # Round canopy — dense ball, shorter trunk
			_add_tapered_cylinder(st_bark, pos, 0.32 * sc, 0.16 * sc, 2.9 * sc, 7)
			for bi in range(3):
				var br_basis := Basis(Vector3.UP, deg_to_rad(rot + float(bi) * 120.0)) * Basis(Vector3.FORWARD, deg_to_rad(36.0))
				_add_box_xf(st_bark, Transform3D(br_basis, pos + Vector3(0.0, 2.2 * sc, 0.0)), Vector3(0.0, 0.75 * sc, 0.0), Vector3(0.14 * sc, 1.5 * sc, 0.14 * sc))
			_p234_card_ring(st_leaf, pos, sc, rot, Color(0.82, 0.90, 0.72), 6, 4.1, 1.30, 6.1, 4.6, -16.0) # P7-6
			_p234_card_ring(st_leaf, pos, sc, rot + 30.0, Color(0.86, 0.94, 0.74), 5, 5.7, 0.65, 5.0, 3.8, -8.0)
		2: # Poplar — tall columnar
			_add_tapered_cylinder(st_bark, pos, 0.24 * sc, 0.12 * sc, 4.6 * sc, 7)
			for br in [-1.0, 1.0]:
				var br_basis2 := Basis(Vector3.UP, deg_to_rad(rot)) * Basis(Vector3.FORWARD, deg_to_rad(16.0 * br))
				_add_box_xf(st_bark, Transform3D(br_basis2, pos + Vector3(0.0, 3.6 * sc, 0.0)), Vector3(0.0, 0.6 * sc, 0.0), Vector3(0.12 * sc, 1.2 * sc, 0.12 * sc))
			_p234_card_ring(st_leaf, pos, sc, rot, Color(0.76, 0.86, 0.70), 5, 4.8, 0.45, 3.2, 5.7, -6.0) # P7-6
			_p234_card_ring(st_leaf, pos, sc, rot + 36.0, Color(0.78, 0.88, 0.72), 4, 7.0, 0.30, 2.9, 4.4, -4.0)
		3: # Spreading shade tree — wide umbrella
			_add_tapered_cylinder(st_bark, pos, 0.36 * sc, 0.19 * sc, 2.7 * sc, 7)
			for bi in range(3):
				var br_basis3 := Basis(Vector3.UP, deg_to_rad(rot + float(bi) * 120.0)) * Basis(Vector3.FORWARD, deg_to_rad(46.0))
				_add_box_xf(st_bark, Transform3D(br_basis3, pos + Vector3(0.0, 2.0 * sc, 0.0)), Vector3(0.0, 0.95 * sc, 0.0), Vector3(0.15 * sc, 1.9 * sc, 0.15 * sc))
			_p234_card_ring(st_leaf, pos, sc, rot, Color(0.82, 0.90, 0.74), 7, 4.2, 2.0, 6.7, 3.7, -24.0) # P7-6 wide shade canopy
			_p234_card_ring(st_leaf, pos, sc, rot + 26.0, Color(0.86, 0.93, 0.76), 5, 5.4, 1.0, 5.6, 3.3, -14.0)

func _append_palm_tree(st_bark: SurfaceTool, st_palm: SurfaceTool, pos: Vector3, sc: float) -> void:
	_p8_tree_colliders.append([pos, 0.26 * sc]) # P9-WS3 slimmer palm trunk
	var seed_hash := fmod(absf(pos.x * 0.37 + pos.z * 0.53), 1.0)
	var varied_sc := sc * (0.85 + seed_hash * 0.35)
	var lean_ang := seed_hash * TAU
	var lean_dir := Vector3(cos(lean_ang), 0.0, sin(lean_ang))
	var seg_h := 2.4 * varied_sc
	var p0 := pos
	var p1 := pos + Vector3(0.0, seg_h, 0.0) + lean_dir * (0.28 * varied_sc)
	var p2 := pos + Vector3(0.0, seg_h * 2.0, 0.0) + lean_dir * (0.72 * varied_sc)
	_add_tapered_cylinder(st_bark, p0, 0.27 * varied_sc, 0.21 * varied_sc, seg_h, 7)
	_add_tapered_cylinder(st_bark, p1, 0.21 * varied_sc, 0.17 * varied_sc, seg_h, 7)
	_add_tapered_cylinder(st_bark, p2, 0.17 * varied_sc, 0.13 * varied_sc, seg_h * 0.8, 7)
	# Trunk ring scars
	for ri in range(4):
		var rp := pos + lean_dir * (0.14 * float(ri) * varied_sc) + Vector3(0.0, (0.9 + float(ri) * 1.45) * varied_sc, 0.0)
		_add_tapered_cylinder(st_bark, rp, (0.29 - float(ri) * 0.03) * varied_sc, (0.29 - float(ri) * 0.03) * varied_sc, 0.10 * varied_sc, 7)
	var crown := p2 + Vector3(0.0, seg_h * 0.8, 0.0)
	# Coconut cluster under the crown
	for ci in range(3):
		var ca := seed_hash * TAU + float(ci) * 2.1
		_add_box_xf(st_bark, Transform3D.IDENTITY, crown + Vector3(cos(ca) * 0.30 * sc, -0.28 * sc, sin(ca) * 0.30 * sc), Vector3(0.34, 0.38, 0.34) * sc)
	# Two-tier crown: 6 drooping lower fronds + 5 upright upper fronds
	for tier in range(2):
		var count := 6 if tier == 0 else 5
		var pitch := 64.0 if tier == 0 else 38.0
		var flen := 4.8 if tier == 0 else 4.3 # P7-6 bigger palm crown
		for k in range(count):
			var yaw := float(k) * (360.0 / float(count)) + float(tier) * 33.0 + seed_hash * 40.0
			var bright := 0.84 + fmod(absf(pos.x * 2.3 + float(k * 3 + tier) * 13.7), 1.0) * 0.32
			st_palm.set_color(Color(0.94 * bright, 1.04 * bright, 0.88 * bright))
			var b := Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(pitch))
			var frond_xf := Transform3D(b, crown + b * Vector3(0.0, flen * 0.42 * sc, 0.0))
			_add_textured_quad_xf(st_palm, frond_xf, 3.4 * sc, flen * sc)
	st_palm.set_color(Color.WHITE)

# Phase A: fake light pool — a flat quad appended into the SAME LED
# batch as the lamp heads (no extra draw call). Vertices carry
# POOL_MARKER_COLOR; the LED shader renders the quad as a warm radial
# pool whose alpha is the night factor (invisible by day). UVs span the
# full 0..1 range (unlike _add_flat_quad's dummy UVs) because the
# falloff is computed from UV.
func _append_light_pool(st_led: SurfaceTool, centre: Vector3, rot_y: float, extents: Vector2) -> void:
	var b := Basis(Vector3.UP, deg_to_rad(rot_y))
	var hx := extents.x
	var hz := extents.y
	var p0 := centre + b * Vector3(-hx, 0.0, -hz)
	var p1 := centre + b * Vector3(hx, 0.0, -hz)
	var p2 := centre + b * Vector3(hx, 0.0, hz)
	var p3 := centre + b * Vector3(-hx, 0.0, hz)
	st_led.set_color(POOL_MARKER_COLOR)
	st_led.set_normal(Vector3.UP)
	# Winding (p0,p1,p2)/(p0,p2,p3): faces +Y. Verified empirically —
	# the (p0,p2,p1) order faces DOWN and the pools were backface-culled
	# from street level (isolated shader test, 2026-12-09).
	st_led.set_uv(Vector2(0.0, 1.0))
	st_led.add_vertex(p0)
	st_led.set_uv(Vector2(1.0, 1.0))
	st_led.add_vertex(p1)
	st_led.set_uv(Vector2(1.0, 0.0))
	st_led.add_vertex(p2)
	st_led.set_uv(Vector2(0.0, 1.0))
	st_led.add_vertex(p0)
	st_led.set_uv(Vector2(1.0, 0.0))
	st_led.add_vertex(p2)
	st_led.set_uv(Vector2(0.0, 0.0))
	st_led.add_vertex(p3)
	st_led.set_color(Color.WHITE)

func _append_streetlight(st_m: SurfaceTool, st_led: SurfaceTool, pos: Vector3, rot_y: float, height: float) -> void:
	var lxf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), pos)
	# Base mounting pedestal
	_add_box_xf(st_m, lxf, Vector3(0.0, 0.25, 0.0), Vector3(0.42, 0.50, 0.42))
	# Tapered hexagonal steel mast
	_add_tapered_cylinder(st_m, pos + Vector3(0.0, 0.50, 0.0), 0.16, 0.10, height - 0.50, 6, false)
	# Roadside curved cantilever arm
	_add_box_xf(st_m, lxf, Vector3(1.15, height - 0.12, 0.0), Vector3(2.3, 0.12, 0.12))
	# Aerodynamic luminaire fixture head
	_add_box_xf(st_m, lxf, Vector3(2.15, height - 0.10, 0.0), Vector3(0.95, 0.12, 0.38))
	_add_box_xf(st_led, lxf, Vector3(2.15, height - 0.17, 0.0), Vector3(0.85, 0.04, 0.30))
	# Pedestrian sidewalk luminaire arm (lower height facing backwards)
	_add_box_xf(st_m, lxf, Vector3(-0.55, height * 0.52, 0.0), Vector3(0.95, 0.08, 0.08))
	_add_box_xf(st_led, lxf, Vector3(-0.95, height * 0.52 - 0.06, 0.0), Vector3(0.35, 0.04, 0.22))
	# Phase A: warm pools under both heads (road head + pedestrian head),
	# sized loosely by pole height. Same LED batch => no extra draw call.
	var pool_scale := clampf(height / 8.0, 0.7, 1.4)
	_append_light_pool(st_led, lxf * Vector3(2.15, 0.035, 0.0), rot_y, Vector2(3.4, 4.6) * pool_scale)
	_append_light_pool(st_led, lxf * Vector3(-0.95, 0.035, 0.0), rot_y, Vector2(1.9, 2.4) * pool_scale)

# ==============================================================================
# ITEM 6 (PROGRAM 5) — CITY REALISM / DIVERSITY DRESSING
# Reference feel (Gangstar New Orleans + Vice City video): lush flower
# beds, clipped hedges, iron railings, litter bins, avenue banners,
# terracotta plaza paving, wet-look road patches + tar repairs.
# Budget rules: NO new textures/materials/draw calls — every element is
# appended to the existing per-cell batches (metal / white / foliage)
# and coloured by vertex tint; placement is a pure (gx,gz,quadrant)
# hash (no rng draws, so no existing stream shifts); visual only, no
# colliders, nothing in the carriageway or across a walking line.
# Geometry added is offset by the card/slat trims in the tree, shrub
# and bench builders above. Census delta is reported in item6.md.
# ==============================================================================

const _P6_FLOWERS: Array[Color] = [Color(1.05, 0.30, 0.55), Color(0.95, 0.16, 0.20), Color(1.05, 0.72, 0.18), Color(1.0, 0.55, 0.80), Color(0.98, 0.95, 0.90)]
const _P6_BANNERS: Array[Color] = [Color(0.10, 0.55, 0.62), Color(0.92, 0.42, 0.14), Color(0.16, 0.42, 0.85), Color(0.85, 0.18, 0.32), Color(0.20, 0.62, 0.34)]

func _p6_tint_quad(st: SurfaceTool, center: Vector3, w: float, l: float, rot_y: float, tint: Color) -> void:
	st.set_color(tint)
	_add_flat_quad(st, center, w, l, rot_y)
	st.set_color(Color.WHITE)

func _p6_tint_box(st: SurfaceTool, xf: Transform3D, c: Vector3, size: Vector3, tint: Color) -> void:
	st.set_color(tint)
	_add_box_xf(st, xf, c, size)
	st.set_color(Color.WHITE)

## Raised flower bed: soil block (white batch tinted), foliage mound
## cards, flat flower-carpet quads. size = footprint (x, z).
func _p6_flower_bed(cell: CityGridData.CellData, st_w: SurfaceTool, st_leaf: SurfaceTool, center: Vector3, size: Vector2, seed_i: int) -> void:
	_p6_tint_box(st_w, Transform3D.IDENTITY, center + Vector3(0.0, 0.17, 0.0), Vector3(size.x, 0.34, size.y), Color(0.30, 0.22, 0.18))
	var long_z := size.y >= size.x
	for k in range(2):
		var t := -0.25 if k == 0 else 0.25
		var p := center + (Vector3(0.0, 0.60, t * size.y) if long_z else Vector3(t * size.x, 0.60, 0.0))
		st_leaf.set_color(Color(0.45, 0.68, 0.42)) # PROF17 wsC
		_add_textured_quad_xf(st_leaf, Transform3D(Basis(Vector3.UP, deg_to_rad(20.0 + float(k) * 65.0)), p), 1.25, 0.60)
		st_leaf.set_color(Color.WHITE)
	for d in range(20): # P6-2 denser flower carpet
		var hx := _p5_hash01(cell.gx, cell.gz, seed_i * 31 + d, 701)
		var hz := _p5_hash01(cell.gx, cell.gz, seed_i * 31 + d, 702)
		var p := center + Vector3((hx - 0.5) * (size.x - 0.30), 0.76 + hx * 0.10, (hz - 0.5) * (size.y - 0.30))
		var col: Color = _P6_FLOWERS[int(_p5_hash01(cell.gx, cell.gz, seed_i * 31 + d, 703) * 5.0) % 5]
		_p6_tint_quad(st_w, p, 0.34 + hz * 0.24, 0.34 + hx * 0.24, hx * 90.0, col)

## Clipped hedge in a stone planter: dense dark-tinted leaf cards.
func _p6_hedge(st_w: SurfaceTool, st_leaf: SurfaceTool, center: Vector3, size: Vector2) -> void:
	_p6_tint_box(st_w, Transform3D.IDENTITY, center + Vector3(0.0, 0.14, 0.0), Vector3(size.x + 0.16, 0.28, size.y + 0.16), Color(0.88, 0.84, 0.78))
	var long_z := size.y >= size.x
	var length := maxf(size.x, size.y)
	st_leaf.set_color(Color(0.36, 0.58, 0.34)) # PROF17 wsC
	for k in range(4):
		var t := float(k) / 3.0 - 0.5
		var p := center + (Vector3(0.0, 0.66, t * (length - 0.8)) if long_z else Vector3(t * (length - 0.8), 0.66, 0.0))
		_add_textured_quad_xf(st_leaf, Transform3D(Basis(Vector3.UP, deg_to_rad(0.0 if long_z else 90.0)), p), 1.15, 0.92)
	for e in [-0.5, 0.5]:
		var p := center + (Vector3(0.0, 0.66, e * (length - 0.3)) if long_z else Vector3(e * (length - 0.3), 0.66, 0.0))
		_add_textured_quad_xf(st_leaf, Transform3D(Basis(Vector3.UP, deg_to_rad(90.0 if long_z else 0.0)), p), minf(size.x, size.y) + 0.3, 0.92)
	# P6-2: tilted top cards so hedges read as clipped volumes from above
	st_leaf.set_color(Color(0.43, 0.67, 0.40)) # PROF17 wsC
	for k in range(3):
		var t2 := float(k) / 2.0 - 0.5
		var p2 := center + (Vector3(0.0, 0.92, t2 * (length - 1.0)) if long_z else Vector3(t2 * (length - 1.0), 0.92, 0.0))
		var basis := Basis(Vector3.UP, deg_to_rad(0.0 if long_z else 90.0)) * Basis(Vector3.RIGHT, deg_to_rad(-52.0))
		_add_textured_quad_xf(st_leaf, Transform3D(basis, p2), 1.25, 1.05)
	st_leaf.set_color(Color.WHITE)

## Iron railing along local +Z (posts + two rails, deep-green tint).
func _p6_railing(st_m: SurfaceTool, pos: Vector3, rot_y: float, length: float) -> void:
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), pos)
	var tint := Color(0.55, 1.05, 0.72)
	_p6_tint_box(st_m, xf, Vector3(0.0, 1.02, 0.0), Vector3(0.06, 0.07, length), tint)
	_p6_tint_box(st_m, xf, Vector3(0.0, 0.55, 0.0), Vector3(0.05, 0.05, length), tint)
	for t in [-0.5, 0.0, 0.5]:
		_p6_tint_box(st_m, xf, Vector3(0.0, 0.52, t * (length - 0.2)), Vector3(0.09, 1.04, 0.09), tint)

# P8-2: one banner quad into the per-cell banner batch. Atlas layout:
# idx 0..3 vertical banners (128x384 each), 4 = BUS STOP, 5 = TAXI.
func _p8_banner_quad(st: SurfaceTool, centre: Vector3, w: float, hgt: float, idx: int) -> void:
	var u0: float; var u1: float; var v0: float; var v1: float
	if idx < 4:
		u0 = float(idx) * 0.25; u1 = u0 + 0.25; v0 = 0.0; v1 = 0.75
	else:
		u0 = 0.0 if idx == 4 else 0.5; u1 = u0 + 0.5; v0 = 0.75; v1 = 1.0
	var hw := w * 0.5; var hh := hgt * 0.5
	st.set_normal(Vector3(0, 0, 1))
	st.set_uv(Vector2(u0, v1)); st.add_vertex(centre + Vector3(-hw, -hh, 0))
	st.set_uv(Vector2(u1, v0)); st.add_vertex(centre + Vector3(hw, hh, 0))
	st.set_uv(Vector2(u1, v1)); st.add_vertex(centre + Vector3(hw, -hh, 0))
	st.set_uv(Vector2(u0, v1)); st.add_vertex(centre + Vector3(-hw, -hh, 0))
	st.set_uv(Vector2(u0, v0)); st.add_vertex(centre + Vector3(-hw, hh, 0))
	st.set_uv(Vector2(u1, v0)); st.add_vertex(centre + Vector3(hw, hh, 0))

func _p6_city_dressing(cell: CityGridData.CellData, st_m: SurfaceTool, st_w: SurfaceTool, st_leaf: SurfaceTool, st_c: SurfaceTool = null, st_bark: SurfaceTool = null, st_wd: SurfaceTool = null, st_banner: SurfaceTool = null) -> void:
	if cell.road_mask == 0:
		return
	var dist: int = cell.district
	var urban := dist == CityGridData.District.DOWNTOWN or dist == CityGridData.District.FINANCIAL
	# ---- Road surface detail per arm: wet patch + tar repair ----
	var arms: Array[Vector3] = []
	if cell.road_mask & CityGridData.DIR_N: arms.append(Vector3(0.0, 0.0, -1.0))
	if cell.road_mask & CityGridData.DIR_S: arms.append(Vector3(0.0, 0.0, 1.0))
	if cell.road_mask & CityGridData.DIR_E: arms.append(Vector3(1.0, 0.0, 0.0))
	if cell.road_mask & CityGridData.DIR_W: arms.append(Vector3(-1.0, 0.0, 0.0))
	for ai in range(arms.size()):
		var dir: Vector3 = arms[ai]
		var side := Vector3(-dir.z, 0.0, dir.x)
		var h1 := _p5_hash01(cell.gx, cell.gz, ai, 711)
		if h1 < 0.82:
			var lane := (1.9 if h1 < 0.41 else -3.6) + (h1 - 0.5) * 1.6
			var c := dir * (16.0 + h1 * 26.0) + side * lane + Vector3(0.0, 0.012, 0.0)
			var rot := rad_to_deg(atan2(dir.x, dir.z)) + (h1 - 0.5) * 24.0
			# P6-4 puddle, PROF11: irregular overlapping quads in
			# asphalt-close tones (was one sharp blue-grey rectangle
			# reading as a floating panel centre-road).
			for pk in range(5):
				var poff := side * (float(pk % 3) - 1.0) * 0.85 + dir * (float(pk / 3) - 0.5) * 1.7
				_p6_tint_quad(st_w, c + poff + Vector3(0.0, -0.002 + float(pk) * 0.001, 0.0),
					1.5 + h1 * 1.1, 1.9 + h1 * 1.3, rot + float(pk) * 23.0 - 40.0, Color(0.40, 0.42, 0.44))
			_p6_tint_quad(st_w, c + Vector3(0.0, 0.004, 0.0), 1.3 + h1 * 0.9, 1.8 + h1 * 1.1, rot + 12.0, Color(0.47, 0.50, 0.54))
			_p6_tint_quad(st_w, c + side * 1.3 + dir * 1.8 + Vector3(0.0, 0.003, 0.0), 1.1, 1.6, rot + 31.0, Color(0.45, 0.48, 0.52))
		var h2 := _p5_hash01(cell.gx, cell.gz, ai, 712)
		if h2 < 0.75:
			var c2 := dir * (13.0 + h2 * 30.0) + side * ((h2 - 0.5) * 7.0) + Vector3(0.0, 0.013, 0.0)
			var rot2 := rad_to_deg(atan2(dir.x, dir.z)) + 90.0 + (h2 - 0.5) * 16.0
			_p6_tint_quad(st_m, c2, 0.55, 5.5 + h2 * 3.0, rot2, Color(0.85, 0.85, 0.95))
			# P6-4 repair patch + cracks, PROF11: smaller, lower
			# contrast, slight rotation, broken edge (was a sharp
			# 3.0x4.6 light rectangle = panel read).
			var pc := dir * (22.0 + h2 * 18.0) + side * ((0.5 - h2) * 6.0) + Vector3(0.0, 0.011, 0.0)
			var prot := rad_to_deg(atan2(dir.x, dir.z)) + (h2 - 0.5) * 7.0
			_p6_tint_quad(st_w, pc, 2.55, 3.85, prot, Color(0.38, 0.38, 0.40))
			_p6_tint_quad(st_w, pc + Vector3(0.0, 0.002, 0.0), 2.32, 3.62, prot, Color(0.46, 0.45, 0.44))
			_p6_tint_quad(st_w, pc + side * 1.15 + dir * 1.4 + Vector3(0.0, 0.003, 0.0), 0.9, 1.3, prot + 24.0, Color(0.42, 0.42, 0.43))
			for ck in range(3):
				var cc := dir * (14.0 + h2 * 24.0 + float(ck) * 2.2) + side * ((h2 - 0.5) * 8.0 + float(ck - 1) * 0.8) + Vector3(0.0, 0.014, 0.0)
				_p6_tint_quad(st_w, cc, 0.14, 2.4, prot + (h2 - 0.5) * 70.0 + float(ck) * 24.0, Color(0.30, 0.30, 0.32))
	# P6-4 gutter grime along both curbs of each arm.
	for ai2 in range(arms.size()):
		var dir2: Vector3 = arms[ai2]
		var side2 := Vector3(-dir2.z, 0.0, dir2.x)
		var grot := rad_to_deg(atan2(dir2.x, dir2.z))
		for gs in [-7.55, 7.55]:
			_p6_tint_quad(st_w, dir2 * 29.0 + side2 * gs + Vector3(0.0, 0.009, 0.0), 0.85, 42.0, grot, Color(0.50, 0.50, 0.51))
	if dist == CityGridData.District.HIGHWAY or dist == CityGridData.District.INDUSTRIAL:
		return
	# ---- Quadrant dressing (sidewalk band only) ----
	for i in range(4):
		var sx := -1.0 if i % 2 == 0 else 1.0
		var sz := -1.0 if i < 2 else 1.0
		# Never dress the seaward beach half of coastal-strip cells.
		if dist == CityGridData.District.SUBURBS_COASTAL and ((cell.gz == 0 and sz < 0.0) or (cell.gx == 19 and sx > 0.0)):
			continue
		var h := _p5_hash01(cell.gx, cell.gz, i, 721)
		if h < 0.50:
			# Terracotta plaza paving at the junction corner.
			_p6_tint_quad(st_w, Vector3(sx * 12.6, 0.246, sz * 12.6), 7.4, 7.4, 0.0, Color(0.94, 0.90, 0.84)) # P7-5 stone plaza (was terracotta wash)
		if _p5_hash01(cell.gx, cell.gz, i, 722) < 0.65:
			_p6_flower_bed(cell, st_w, st_leaf, Vector3(sx * 10.9, 0.24, sz * 18.4), Vector2(1.35, 3.2), i)
		if _p5_hash01(cell.gx, cell.gz, i, 723) < 0.60:
			_p6_hedge(st_w, st_leaf, Vector3(sx * 18.7, 0.24, sz * 10.9), Vector2(3.6, 1.25))
		if _p5_hash01(cell.gx, cell.gz, i, 724) < (0.32 if urban else 0.48):
			_p6_railing(st_m, Vector3(sx * 13.6, 0.24, sz * 27.0), 0.0, 7.0)
		if _p5_hash01(cell.gx, cell.gz, i, 725) < 0.55:
			st_m.set_color(Color(0.35, 0.85, 0.50)) # P4-A dark-green litter bin
			_add_tapered_cylinder(st_m, Vector3(sx * 12.9, 0.24, sz * 9.9), 0.30, 0.34, 0.78, 7, false)
			st_m.set_color(Color.WHITE)
		if _p5_hash01(cell.gx, cell.gz, i, 726) < 0.45:
			# Flowering shrub (Vice-City red/pink) at the plaza corner.
			var p := Vector3(sx * 15.8, 0.24, sz * 15.8)
			_p6_tint_box(st_w, Transform3D.IDENTITY, p + Vector3(0.0, 0.20, 0.0), Vector3(1.7, 0.40, 1.7), Color(0.88, 0.84, 0.78)) # hotfix planter base
			st_leaf.set_color(Color(1.35, 0.62, 0.72))
			for k in range(3):
				_add_textured_quad_xf(st_leaf, Transform3D(Basis(Vector3.UP, deg_to_rad(float(k) * 60.0 + h * 40.0)), p + Vector3(0.0, 0.55, 0.0)), 1.5, 1.1)
			st_leaf.set_color(Color.WHITE)
		# P6-2: second planter tree per urban quadrant (street rhythm
		# where the player walks; clear of lamp/bench/cafe/banner spots)
		# + grass tufts softening the sidewalk/building seam.
		if urban and st_c != null and st_bark != null and _p5_hash01(cell.gx, cell.gz, i, 728) < 0.60 * dressing_density:
			_append_broadleaf_tree(st_c, st_bark, st_leaf, Vector3(sx * 11.2, 0.24, sz * 36.8), 0.95 * _p5_scale_jitter(cell.gx, cell.gz, i, 729, 0.14), true, _p5_species_pick(cell.gx, cell.gz, i, 730, [0, 1, 3]))
		if _p5_hash01(cell.gx, cell.gz, i, 731) < 0.70 * dressing_density:
			# Hotfix: free-standing shrub tufts sat mid-sidewalk at the
			# hero's feet ("tree from nowhere"). Planted hedge in a stone
			# planter against the building line instead, clear of walking.
			_p6_hedge(st_w, st_leaf, Vector3(sx * 19.3, 0.24, sz * 24.6), Vector2(1.25, 3.6))

		# ---- P6-4 street props + activity anchors (Phase 10 support) ----
		# All batched, visual-only, clear of carriageway/walking lines.
		var hprop := _p5_hash01(cell.gx, cell.gz, i, 741)
		if urban and hprop < 0.50 * dressing_density:
			# Fire hydrant (red) near the corner.
			var hp := Vector3(sx * 10.3, 0.24, sz * 13.2)
			st_m.set_color(Color(3.6, 0.45, 0.35))
			_add_tapered_cylinder(st_m, hp, 0.20, 0.16, 0.62, 7, false)
			_add_box_xf(st_m, Transform3D.IDENTITY, hp + Vector3(0.0, 0.68, 0.0), Vector3(0.30, 0.16, 0.30))
			_add_box_xf(st_m, Transform3D.IDENTITY, hp + Vector3(0.0, 0.42, 0.0), Vector3(0.52, 0.14, 0.20))
			st_m.set_color(Color.WHITE)
		if urban and _p5_hash01(cell.gx, cell.gz, i, 742) < 0.38 * dressing_density:
			# Newsstand: kiosk box + slanted paper roof + paper stacks.
			var np := Vector3(sx * 13.4, 0.24, sz * 33.5)
			st_m.set_color(Color(0.45, 0.75, 0.70)) # P4-A muted newsstand
			_add_box_xf(st_m, Transform3D.IDENTITY, np + Vector3(0.0, 0.85, 0.0), Vector3(1.7, 1.7, 1.1))
			st_m.set_color(Color.WHITE)
			_p6_tint_box(st_w, Transform3D(Basis(Vector3.RIGHT, deg_to_rad(18.0 * sz)), np + Vector3(0.0, 1.85, 0.0)), Vector3.ZERO, Vector3(2.0, 0.08, 1.5), Color(0.92, 0.90, 0.86))
			_p6_tint_box(st_w, Transform3D.IDENTITY, np + Vector3(-0.45, 0.55, -sz * 0.62), Vector3(0.55, 0.35, 0.08), Color(1.02, 1.0, 0.96))
			_p6_tint_box(st_w, Transform3D.IDENTITY, np + Vector3(0.35, 0.55, -sz * 0.62), Vector3(0.55, 0.35, 0.08), Color(0.95, 0.72, 0.35))
		if urban and _p5_hash01(cell.gx, cell.gz, i, 743) < 0.42 * dressing_density:
			# Parked bicycle at a rack (frame + wheels, side-on to road).
			var bp2 := Vector3(sx * 10.6, 0.24, sz * 28.6)
			var bxf := Transform3D(Basis(Vector3.UP, deg_to_rad(0.0 if sx < 0.0 else 180.0)), bp2)
			st_m.set_color(Color(1.4, 1.5, 1.6))
			for wz in [-0.62, 0.62]:
				_add_box_xf(st_m, bxf, Vector3(0.0, 0.34, wz), Vector3(0.05, 0.68, 0.05))
				_add_box_xf(st_m, bxf, Vector3(0.0, 0.66, wz), Vector3(0.05, 0.05, 0.34))
				_add_box_xf(st_m, bxf, Vector3(0.0, 0.04, wz), Vector3(0.05, 0.05, 0.34))
			_add_box_xf(st_m, bxf, Vector3(0.0, 0.62, 0.0), Vector3(0.06, 0.07, 1.15))
			_add_box_xf(st_m, bxf, Vector3(0.0, 0.42, -0.30), Vector3(0.06, 0.55, 0.07))
			_add_box_xf(st_m, bxf, Vector3(0.0, 0.45, 0.38), Vector3(0.06, 0.50, 0.07))
			_add_box_xf(st_m, bxf, Vector3(0.0, 0.92, -0.52), Vector3(0.42, 0.06, 0.08))
			st_m.set_color(Color.WHITE)
			# Rack hoop
			_add_box_xf(st_m, bxf, Vector3(0.35, 0.40, 0.0), Vector3(0.06, 0.80, 0.06))
			_add_box_xf(st_m, bxf, Vector3(-0.35, 0.40, 0.0), Vector3(0.06, 0.80, 0.06))
			_add_box_xf(st_m, bxf, Vector3(0.0, 0.82, 0.0), Vector3(0.76, 0.06, 0.06))
		if urban and st_wd != null and _p5_hash01(cell.gx, cell.gz, i, 744) < 0.34 * dressing_density:
			# Bus-stop anchor: shelter + bench + sign pole (sit/wait spot).
			var bsp := Vector3(sx * 11.6, 0.24, sz * 43.5)
			for px2 in [-1.9, 1.9]:
				_add_box_xf(st_m, Transform3D.IDENTITY, bsp + Vector3(px2, 1.30, sx * 0.85), Vector3(0.10, 2.6, 0.10))
			_p6_tint_box(st_w, Transform3D(Basis(Vector3.FORWARD, deg_to_rad(-7.0 * sx)), bsp + Vector3(0.0, 2.68, 0.0)), Vector3.ZERO, Vector3(4.6, 0.09, 2.1), Color(0.30, 0.36, 0.40)) # P4-A slate bus-stop roof
			# P4-A shelter depth: tinted glass back + framed ad panel.
			_p6_tint_box(st_w, Transform3D.IDENTITY, bsp + Vector3(0.0, 1.35, sx * 0.88), Vector3(3.9, 2.1, 0.05), Color(0.42, 0.52, 0.58))
			_p6_tint_box(st_w, Transform3D.IDENTITY, bsp + Vector3(-1.55, 1.25, sx * 0.80), Vector3(0.85, 1.5, 0.06), Color(0.80, 0.78, 0.72))
			_append_bench(st_wd, st_m, bsp + Vector3(0.0, 0.0, sx * 0.55), 0.0 if sx < 0.0 else 180.0)
			_add_box_xf(st_m, Transform3D.IDENTITY, bsp + Vector3(2.6, 1.55, -sx * 0.6), Vector3(0.08, 3.1, 0.08))
			if st_banner != null: # P8-2 BUS STOP sign, was plain blue box
				_p8_banner_quad(st_banner, bsp + Vector3(2.6, 3.05, -sx * 0.6), 0.95, 0.48, 4)
			else:
				_p6_tint_box(st_w, Transform3D.IDENTITY, bsp + Vector3(2.6, 3.05, -sx * 0.6), Vector3(0.85, 0.60, 0.06), Color(0.16, 0.50, 0.85))
		if _p5_hash01(cell.gx, cell.gz, i, 745) < 0.30 * dressing_density:
			# Market/vendor stall anchor: striped canopy + counter + crates.
			var mp := Vector3(sx * 19.6, 0.24, sz * 19.6)
			for cx2 in [-1.5, 1.5]:
				for cz2 in [-1.1, 1.1]:
					_add_box_xf(st_m, Transform3D.IDENTITY, mp + Vector3(cx2, 1.25, cz2), Vector3(0.09, 2.5, 0.09))
			for stripe in range(4):
				var scol := Color(0.72, 0.34, 0.28) if stripe % 2 == 0 else Color(0.92, 0.90, 0.86) # P4-A faded canvas
				_p6_tint_box(st_w, Transform3D(Basis(Vector3.RIGHT, deg_to_rad(10.0)), mp + Vector3(-1.35 + float(stripe) * 0.9, 2.62, 0.0)), Vector3.ZERO, Vector3(0.92, 0.07, 2.9), scol)
			if st_wd != null:
				_add_box_xf(st_wd, Transform3D.IDENTITY, mp + Vector3(0.0, 0.55, -sz * 0.75), Vector3(3.2, 1.1, 0.9))
				_add_box_xf(st_wd, Transform3D.IDENTITY, mp + Vector3(-1.9, 0.32, 0.4), Vector3(0.65, 0.65, 0.65))
				_add_box_xf(st_wd, Transform3D.IDENTITY, mp + Vector3(1.9, 0.32, -0.3), Vector3(0.65, 0.65, 0.65))
			# Produce piles on the counter
			for pp in range(4):
				var pcol: Color = _P6_FLOWERS[pp % 5]
				_p6_tint_box(st_w, Transform3D.IDENTITY, mp + Vector3(-1.2 + float(pp) * 0.8, 1.22, -sz * 0.75), Vector3(0.62, 0.24, 0.62), pcol)
		if urban:
			# Crossing waiting pad + bollards at the junction corner.
			_p6_tint_quad(st_w, Vector3(sx * 10.4, 0.248, sz * 10.4), 3.6, 3.6, 0.0, Color(0.90, 0.88, 0.84)) # P7-5 neutral crossing pad
			for bo in [Vector3(sx * 9.3, 0.24, sz * 11.6), Vector3(sx * 11.6, 0.24, sz * 9.3)]:
				_add_tapered_cylinder(st_m, bo, 0.11, 0.11, 0.78, 7, false)
				_p6_tint_box(st_w, Transform3D.IDENTITY, bo + Vector3(0.0, 0.62, 0.0), Vector3(0.24, 0.09, 0.24), Color(0.88, 0.88, 0.86)) # P4-A reflective band
		if urban and _p5_hash01(cell.gx, cell.gz, i, 727) < 0.45:
			# Avenue banner pole: district-colour flag on the sidewalk.
			var bp := Vector3(sx * 10.2, 0.24, sz * 31.0)
			_p6_tint_box(st_m, Transform3D.IDENTITY, bp + Vector3(0.0, 2.6, 0.0), Vector3(0.09, 5.2, 0.09), Color.WHITE)
			# P8-2: was a plain tinted box (blank mint-green board in
			# Ashraf's spawn photo); now a real English banner from the
			# atlas, batched per cell. Falls back to tint if no batch.
			if st_banner != null:
				_p8_banner_quad(st_banner, bp + Vector3(sx * 0.55, 4.15, 0.0), 1.0, 1.9, int(h * 4.0) % 4)
			else:
				_p6_tint_box(st_w, Transform3D.IDENTITY, bp + Vector3(sx * 0.55, 4.15, 0.0), Vector3(1.0, 1.9, 0.06), _P6_BANNERS[int(h * 5.0) % 5])

func _append_bench(st_wd: SurfaceTool, st_m: SurfaceTool, pos: Vector3, rot_y: float) -> void:
	var b_xf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), pos)
	# Teak wood seat slats (Item 6 trim: 3 wider slats, was 4)
	for s in range(3):
		_add_box_xf(st_wd, b_xf, Vector3(-0.22 + float(s) * 0.22, 0.46, 0.0), Vector3(0.17, 0.04, 2.3))
	# Teak wood backrest slats (Item 6 trim: 2, was 3)
	for b in range(2):
		_add_box_xf(st_wd, b_xf, Vector3(-0.36, 0.66 + float(b) * 0.24, 0.0), Vector3(0.04, 0.15, 2.3))
	# Cast iron end supports & armrests
	for end_z in [-0.95, 0.95]:
		# Item 6 trim: support + back post merged into one taller block
		# with the armrest bar (was 3 boxes per end).
		_add_box_xf(st_m, b_xf, Vector3(-0.10, 0.31, end_z), Vector3(0.62, 0.62, 0.08))
		_add_box_xf(st_m, b_xf, Vector3(-0.05, 0.65, end_z), Vector3(0.55, 0.06, 0.08))

func _add_box_collider(root: Node3D, pos: Vector3, shape: Shape3D) -> void:
	var b_body := StaticBody3D.new()
	var b_col := CollisionShape3D.new()
	b_col.shape = shape
	b_body.position = pos
	b_body.add_child(b_col)
	root.add_child(b_body)

func _add_signage_board(root: Node3D, st_m: SurfaceTool, pos: Vector3, rot_y: float, idx: int) -> void:
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), pos)
	_add_box_xf(st_m, xf, Vector3.ZERO, Vector3(10.4, 5.4, 0.4))
	var face := MeshInstance3D.new()
	face.mesh = _get_sign_quad(idx)
	face.material_override = _signage_mat
	face.position = pos + Basis(Vector3.UP, deg_to_rad(rot_y)) * Vector3(0.0, 0.0, 0.24)
	face.rotation_degrees.y = rot_y
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # PERF WS-C flat sign face
	face.visibility_range_end = 240.0
	face.visibility_range_end_margin = 35.0
	face.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	root.add_child(face)
	# P8-2: back face too — the board's rear was a blank pale slab
	# visible down the avenue (every sign board shows real signage).
	var back := MeshInstance3D.new()
	back.mesh = _get_sign_quad(idx)
	back.material_override = _signage_mat
	back.position = pos - Basis(Vector3.UP, deg_to_rad(rot_y)) * Vector3(0.0, 0.0, 0.24)
	back.rotation_degrees.y = rot_y + 180.0
	back.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # PERF WS-C flat sign face
	back.visibility_range_end = 240.0
	back.visibility_range_end_margin = 35.0
	back.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	root.add_child(back)

func _get_sign_quad(idx: int) -> ArrayMesh:
	if _sign_quads.has(idx):
		return _sign_quads[idx]
	var st := _begin_st()
	var col := float(idx % 2) * 0.5
	var row := float(idx / 2) * 0.5
	var u0 := col; var u1 := col + 0.5
	var v0 := row; var v1 := row + 0.5
	var hw := 5.0; var hh := 2.5
	st.set_normal(Vector3(0, 0, 1))
	st.set_uv(Vector2(u0, v1)); st.add_vertex(Vector3(-hw, -hh, 0))
	st.set_uv(Vector2(u1, v0)); st.add_vertex(Vector3(hw, hh, 0))
	st.set_uv(Vector2(u1, v1)); st.add_vertex(Vector3(hw, -hh, 0))
	st.set_uv(Vector2(u0, v1)); st.add_vertex(Vector3(-hw, -hh, 0))
	st.set_uv(Vector2(u0, v0)); st.add_vertex(Vector3(-hw, hh, 0))
	st.set_uv(Vector2(u1, v0)); st.add_vertex(Vector3(hw, hh, 0))
	var m := st.commit()
	_sign_quads[idx] = m
	return m

# ==============================================================================
# CACHED PROCEDURAL ARCHITECTURAL MESHES (DOWNTOWN / FINANCIAL / INDUSTRIAL / SUBURBS)
# ==============================================================================

func _get_or_build_downtown_building(style_id: int, variant: int) -> ArrayMesh:
	var key := 100 + style_id * 10 + variant
	if _building_meshes.has(key):
		return _building_meshes[key]

	var st := _begin_st()
	match style_id:
		0: # Glass & Steel Mid-Rise with vertical mullions + canopy + penthouse
			var floors := 4 + variant
			_add_uv_box(st, Vector3(0, 2.7, 0), Vector3(25.0, 5.4, 25.0), 0, variant % 4)
			_add_uv_box(st, Vector3(0, 5.5, 13.4), Vector3(19.0, 0.4, 2.2), 3, 3)
			_add_uv_box(st, Vector3(0, 5.5, -13.4), Vector3(19.0, 0.4, 2.2), 3, 3)
			for f in range(floors):
				_add_uv_box(st, Vector3(0, 5.4 + 3.2 + float(f) * 6.4, 0), Vector3(22.5, 6.4, 22.5), 1, (f + variant) % 4)
			var top_y := 5.4 + float(floors) * 6.4
			for fx in [-9.5, -3.2, 3.2, 9.5]:
				_add_uv_box(st, Vector3(fx, 5.4 + float(floors) * 3.2, 11.4), Vector3(0.65, float(floors) * 6.4, 0.65), 3, 3)
				_add_uv_box(st, Vector3(fx, 5.4 + float(floors) * 3.2, -11.4), Vector3(0.65, float(floors) * 6.4, 0.65), 3, 3)
			_add_uv_box(st, Vector3(0, top_y + 0.45, 0), Vector3(23.2, 0.9, 23.2), 3, 2)
			_add_uv_box(st, Vector3(-3.0, top_y + 2.2, -2.0), Vector3(7.0, 2.6, 6.0), 3, 3)

		1: # Urban Brick Commercial Block with projecting balconies + cornice
			var floors := 3 + variant
			_add_uv_box(st, Vector3(0, 2.6, 0), Vector3(26.0, 5.2, 24.0), 0, 1 + variant)
			_add_uv_box(st, Vector3(0, 5.3, 12.9), Vector3(21.0, 0.35, 2.0), 3, 3)
			for f in range(floors):
				var fy := 5.2 + 3.0 + float(f) * 6.0
				_add_uv_box(st, Vector3(0, fy, 0), Vector3(24.0, 6.0, 22.0), 2, (f + variant) % 4)
				for bx in [-6.0, 6.0]:
					_add_uv_box(st, Vector3(bx, fy - 2.6, 11.9), Vector3(6.4, 0.35, 1.9), 3, 2)
					_add_uv_box(st, Vector3(bx, fy - 1.85, 12.75), Vector3(6.4, 1.1, 0.2), 3, 3)
					_add_uv_box(st, Vector3(bx, fy - 2.6, -11.9), Vector3(6.4, 0.35, 1.9), 3, 2)
					_add_uv_box(st, Vector3(bx, fy - 1.85, -12.75), Vector3(6.4, 1.1, 0.2), 3, 3)
			var top_y := 5.2 + float(floors) * 6.0
			_add_uv_box(st, Vector3(0, top_y + 0.5, 0), Vector3(25.0, 1.0, 23.0), 3, 2)

		2: # Corporate Twin-Tier Setback Tower with ground colonnade
			_add_uv_box(st, Vector3(0, 3.0, 0), Vector3(26.0, 6.0, 26.0), 0, 2)
			for px in [-10.5, -3.5, 3.5, 10.5]:
				_add_uv_box(st, Vector3(px, 3.0, 13.6), Vector3(1.1, 6.0, 1.1), 3, 2)
				_add_uv_box(st, Vector3(px, 3.0, -13.6), Vector3(1.1, 6.0, 1.1), 3, 2)
			for f in range(2):
				if variant == 0:
					_add_uv_box(st, Vector3(0, 9.0 + float(f) * 6.0, 0), Vector3(24.0, 6.0, 24.0), 3, 1)
				else:
					_add_uv_box(st, Vector3(0, 9.0 + float(f) * 6.0, 0), Vector3(24.0, 6.0, 24.0), 1, (f + 1) % 4)
			var upper_floors := 2 + variant
			for f in range(upper_floors):
				_add_uv_box(st, Vector3(-2.0, 21.0 + float(f) * 6.0, -1.5), Vector3(16.0, 6.0, 16.0), 1, 2 + (f % 2))
			var top_y := 18.0 + float(upper_floors) * 6.0
			_add_uv_box(st, Vector3(-2.0, top_y + 0.4, -1.5), Vector3(16.6, 0.8, 16.6), 3, 2)
			_add_uv_box(st, Vector3(2.0, top_y + 3.0, -1.5), Vector3(1.0, 4.5, 1.0), 3, 3)

		# 4. Corporate Twin-Tier Setback Tower with ground colonnade
		3: # Boutique Commercial Plaza
			var floors := 2 + variant
			_add_uv_box(st, Vector3(0, 2.8, 0), Vector3(26.0, 5.6, 26.0), 0, 3)
			_add_uv_box(st, Vector3(0, 5.7, 13.9), Vector3(24.0, 0.4, 2.2), 3, 3)
			for f in range(floors):
				_add_uv_box(st, Vector3(0, 5.6 + 3.0 + float(f) * 6.0, 0), Vector3(22.0, 6.0, 22.0), 2 if f % 2 == 0 else 1, (variant + f) % 4)
			var top_y := 5.6 + float(floors) * 6.0
			_add_uv_box(st, Vector3(0, top_y + 0.45, 0), Vector3(22.8, 0.9, 22.8), 3, 2)

		4: # Modern Downtown Skyscraper / Mixed-Use Office Tower
			var mid_floors := 4 + variant
			var top_floors := 3 + variant
			_add_uv_box(st, Vector3(0, 3.0, 0), Vector3(27.0, 6.0, 27.0), 0, variant % 4)
			_add_uv_box(st, Vector3(0, 6.1, 14.2), Vector3(20.0, 0.45, 2.4), 3, 3)
			for f in range(mid_floors):
				_add_uv_box(st, Vector3(0, 6.0 + 3.0 + float(f) * 6.0, 0), Vector3(23.5, 6.0, 23.5), 1, (f + variant) % 4)
			var mid_top := 6.0 + float(mid_floors) * 6.0
			for f in range(top_floors):
				_add_uv_box(st, Vector3(0, mid_top + 3.0 + float(f) * 6.0, 0), Vector3(17.5, 6.0, 17.5), 1, (f + 2) % 4)
			var top_y := mid_top + float(top_floors) * 6.0
			_add_uv_box(st, Vector3(0, top_y + 0.6, 0), Vector3(18.4, 1.2, 18.4), 3, 2)
			_add_uv_box(st, Vector3(0, top_y + 3.5, 0), Vector3(1.1, 5.0, 1.1), 3, 3)

		5: # Multi-Story Urban Residential Apartment Block (U-Shape Wing + Balconies)
			var floors := 4 + variant
			_add_uv_box(st, Vector3(0, 2.7, 0), Vector3(26.5, 5.4, 24.5), 0, 2)
			_add_uv_box(st, Vector3(0, 5.5, 13.0), Vector3(16.0, 0.35, 2.0), 3, 3)
			for f in range(floors):
				var fy := 5.4 + 2.8 + float(f) * 5.6
				_add_uv_box(st, Vector3(-6.8, fy, 0), Vector3(10.5, 5.6, 22.5), 2, (f + variant) % 4)
				_add_uv_box(st, Vector3( 6.8, fy, 0), Vector3(10.5, 5.6, 22.5), 2, (f + variant + 1) % 4)
				_add_uv_box(st, Vector3(0, fy, -4.0), Vector3(5.5, 5.6, 13.5), 2, f % 4)
			var top_y := 5.4 + float(floors) * 5.6
			_add_uv_box(st, Vector3(-6.8, top_y + 0.45, 0), Vector3(11.2, 0.9, 23.2), 3, 2)
			_add_uv_box(st, Vector3( 6.8, top_y + 0.45, 0), Vector3(11.2, 0.9, 23.2), 3, 2)

		6: # Downtown Boutique Hotel & Restaurant Plaza
			var floors := 3 + variant
			_add_uv_box(st, Vector3(0, 3.0, 0), Vector3(26.5, 6.0, 26.5), 0, 1)
			_add_uv_box(st, Vector3(0, 5.8, 14.4), Vector3(12.0, 0.45, 3.6), 3, 2) # Porte-cochere
			for px in [-5.2, 5.2]:
				_add_uv_box(st, Vector3(px, 2.9, 15.6), Vector3(0.6, 5.8, 0.6), 3, 3)
			for f in range(floors):
				var w := 24.0 - float(f / 2) * 2.5
				_add_uv_box(st, Vector3(0, 6.0 + 2.9 + float(f) * 5.8, 0), Vector3(w, 5.8, w), 2 if variant == 0 else 1, (f + 1) % 4)
			var top_y := 6.0 + float(floors) * 5.8
			_add_uv_box(st, Vector3(0, top_y + 0.5, 0), Vector3(20.0, 1.0, 20.0), 3, 2)
			_add_uv_box(st, Vector3(2.5, top_y + 2.0, 2.5), Vector3(8.5, 2.4, 7.5), 3, 3)

	st.generate_normals()
	st.generate_tangents()
	var mesh := st.commit()
	_building_meshes[key] = mesh
	return mesh

func _get_or_build_skyscraper(style_id: int, tier: int) -> ArrayMesh:
	var key := 200 + style_id * 10 + tier
	if _building_meshes.has(key):
		return _building_meshes[key]

	var st := _begin_st()
	var base_floors := 7 + tier * 3
	match style_id:
		0: # Tapered Stepped Glass Spire
			_add_uv_box(st, Vector3(0, 3.5, 0), Vector3(28.0, 7.0, 28.0), 0, 0)
			for f in range(base_floors):
				var shrink := clampf(1.0 - float(f) * 0.025, 0.55, 1.0)
				_add_uv_box(st, Vector3(0, 7.0 + 3.2 + float(f) * 6.4, 0), Vector3(24.0 * shrink, 6.4, 24.0 * shrink), 3 if f % 3 == 0 else 1, 1 if f % 3 == 0 else (f % 4))
			var top_y := 7.0 + float(base_floors) * 6.4
			_add_uv_box(st, Vector3(0, top_y + 5.0, 0), Vector3(1.2, 10.0, 1.2), 3, 3)

		1: # Twin Glass Towers + Skybridge
			_add_uv_box(st, Vector3(0, 3.0, 0), Vector3(28.0, 6.0, 26.0), 0, 2)
			for f in range(base_floors):
				var fy := 6.0 + 3.2 + float(f) * 6.4
				_add_uv_box(st, Vector3(-7.0, fy, 0), Vector3(11.0, 6.4, 18.0), 1, f % 4)
				_add_uv_box(st, Vector3(7.0, fy, 0), Vector3(11.0, 6.4, 18.0), 3, 1)
			var bridge_y := 6.0 + float(base_floors / 2) * 6.4
			_add_uv_box(st, Vector3(0, bridge_y, 0), Vector3(6.0, 4.8, 8.0), 3, 1)

		2: # Executive Curtain-Wall Monolith with Vertical Fins & Helipad
			_add_uv_box(st, Vector3(0, 3.2, 0), Vector3(27.0, 6.4, 27.0), 0, 3)
			for f in range(base_floors + 1):
				_add_uv_box(st, Vector3(0, 6.4 + 3.2 + float(f) * 6.4, 0), Vector3(23.5, 6.4, 23.5), 3 if f % 2 == 0 else 1, 1)
			var h_tot := float(base_floors + 1) * 6.4
			for fx in [-8.0, 0.0, 8.0]:
				_add_uv_box(st, Vector3(fx, 6.4 + h_tot * 0.5, 12.0), Vector3(0.8, h_tot, 0.9), 3, 3)
				_add_uv_box(st, Vector3(fx, 6.4 + h_tot * 0.5, -12.0), Vector3(0.8, h_tot, 0.9), 3, 3)
			_add_uv_box(st, Vector3(0, 6.4 + h_tot + 0.6, 0), Vector3(18.0, 1.2, 18.0), 3, 2)

		3: # Cantilevered Executive Tower
			_add_uv_box(st, Vector3(0, 3.0, 0), Vector3(26.0, 6.0, 26.0), 0, 1)
			for f in range(base_floors):
				var off_x := 2.5 if f >= base_floors / 2 else -1.5
				_add_uv_box(st, Vector3(off_x, 6.0 + 3.2 + float(f) * 6.4, 0), Vector3(21.0, 6.4, 21.0), 1, (f + 1) % 4)
			var top_y := 6.0 + float(base_floors) * 6.4
			_add_uv_box(st, Vector3(2.5, top_y + 1.5, 0), Vector3(14.0, 3.0, 14.0), 3, 3)

	st.generate_normals()
	st.generate_tangents()
	var mesh := st.commit()
	_building_meshes[key] = mesh
	return mesh

# ==============================================================================
# LUXURY SIGNATURE TOWERS (Task 17.1 — 4 distinctive silhouettes)
# ==============================================================================

func _get_or_build_luxury_tower(style_id: int, tier: int) -> ArrayMesh:
	var key := 700 + style_id * 10 + tier
	if _building_meshes.has(key):
		return _building_meshes[key]

	var st := _begin_st()
	var base_floors := 8 + tier * 3
	match style_id:
		0: # TWISTED SPIRAL TOWER — Each floor rotates 3° creating a helical silhouette
			# Grand double-height lobby with glass curtain wall
			_add_uv_box(st, Vector3(0, 4.0, 0), Vector3(26.0, 8.0, 26.0), 0, 0)
			# Twisted floors
			for f in range(base_floors):
				var fy := 8.0 + 3.2 + float(f) * 6.4
				var twist_rad := deg_to_rad(3.0 * float(f))
				var cos_t := cos(twist_rad)
				var sin_t := sin(twist_rad)
				# Approximate twist with slightly offset position
				var off_x := sin_t * 1.5
				var off_z := (1.0 - cos_t) * 1.5
				var shrink := clampf(1.0 - float(f) * 0.018, 0.65, 1.0)
				var w := 22.0 * shrink
				_add_uv_box(st, Vector3(off_x, fy, off_z), Vector3(w, 6.4, w), 1 if f % 2 == 0 else 3, f % 4)
			var top0 := 8.0 + float(base_floors) * 6.4
			# Decorative crown: angled glass pyramid cap
			_add_uv_box(st, Vector3(0, top0 + 2.5, 0), Vector3(16.0, 5.0, 16.0), 3, 1)
			_add_uv_box(st, Vector3(0, top0 + 6.5, 0), Vector3(10.0, 3.0, 10.0), 3, 2)
			# Spire
			_add_uv_box(st, Vector3(0, top0 + 11.0, 0), Vector3(1.0, 8.0, 1.0), 3, 3)

		1: # CROWN TIERED SETBACK TOWER — Stepped Art Deco profile with illuminated crown
			_add_uv_box(st, Vector3(0, 4.0, 0), Vector3(28.0, 8.0, 28.0), 0, 1)
			# Lower section: full-width floors
			var lower_count := maxi(base_floors / 3, 3)
			for f in range(lower_count):
				var fy := 8.0 + 3.2 + float(f) * 6.4
				_add_uv_box(st, Vector3(0, fy, 0), Vector3(25.0, 6.4, 25.0), 1, (f + 1) % 4)
			# Middle section: first setback
			var mid_start := 8.0 + float(lower_count) * 6.4
			var mid_count := maxi(base_floors / 3, 2)
			for f in range(mid_count):
				var fy := mid_start + 3.2 + float(f) * 6.4
				_add_uv_box(st, Vector3(0, fy, 0), Vector3(20.0, 6.4, 20.0), 3, f % 4)
			# Upper section: second setback — distinctive slim top
			var upper_start := mid_start + float(mid_count) * 6.4
			var upper_count := base_floors - lower_count - mid_count
			for f in range(upper_count):
				var fy := upper_start + 3.2 + float(f) * 6.4
				_add_uv_box(st, Vector3(0, fy, 0), Vector3(14.0, 6.4, 14.0), 1, 2)
			var top1 := upper_start + float(upper_count) * 6.4
			# Crown: stepped ornamental cap
			_add_uv_box(st, Vector3(0, top1 + 1.5, 0), Vector3(16.0, 3.0, 16.0), 3, 2)
			_add_uv_box(st, Vector3(0, top1 + 4.0, 0), Vector3(12.0, 2.0, 12.0), 3, 3)
			_add_uv_box(st, Vector3(0, top1 + 6.5, 0), Vector3(8.0, 3.0, 8.0), 3, 1)
			# Decorative corner pinnacles
			for cx in [-7.0, 7.0]:
				for cz in [-7.0, 7.0]:
					_add_uv_box(st, Vector3(cx, top1 + 3.0, cz), Vector3(1.6, 6.0, 1.6), 3, 3)

		2: # SAIL TOWER — Asymmetric curved profile like a billowing sail
			_add_uv_box(st, Vector3(0, 3.5, 0), Vector3(27.0, 7.0, 25.0), 0, 2)
			# Main body with progressive asymmetric widening
			for f in range(base_floors):
				var fy := 7.0 + 3.2 + float(f) * 6.4
				var t := float(f) / float(maxi(base_floors - 1, 1))
				# Width narrows on one side, maintains on the other = sail profile
				var w_left := 12.0 * (1.0 - t * 0.4)   # narrows
				var w_right := 12.0 * (1.0 + t * 0.15)  # slightly wider
				var total_w := w_left + w_right
				var center_x := (w_right - w_left) * 0.5
				var depth := 22.0 * clampf(1.0 - t * 0.15, 0.7, 1.0)
				_add_uv_box(st, Vector3(center_x, fy, 0), Vector3(total_w, 6.4, depth), 1 if f % 3 != 0 else 3, f % 4)
			var top2 := 7.0 + float(base_floors) * 6.4
			# Curved crown plate
			_add_uv_box(st, Vector3(1.5, top2 + 1.0, 0), Vector3(18.0, 2.0, 16.0), 3, 2)
			# Observation deck cantilever
			_add_uv_box(st, Vector3(4.0, top2 + 3.0, 0), Vector3(10.0, 2.0, 12.0), 3, 1)
			# Mast/spire
			_add_uv_box(st, Vector3(2.0, top2 + 8.0, 0), Vector3(0.8, 10.0, 0.8), 3, 3)

		3: # TRIPLE-FIN TOWER — Three interlocking glass volumes creating a star footprint
			_add_uv_box(st, Vector3(0, 3.5, 0), Vector3(28.0, 7.0, 28.0), 0, 3)
			# Three fins arranged at 120° conceptual (approximated with 3 rectangular volumes)
			for f in range(base_floors):
				var fy := 7.0 + 3.2 + float(f) * 6.4
				var shrink := clampf(1.0 - float(f) * 0.02, 0.6, 1.0)
				# Central core
				_add_uv_box(st, Vector3(0, fy, 0), Vector3(10.0 * shrink, 6.4, 10.0 * shrink), 3, 1)
				# Fin 1: North
				_add_uv_box(st, Vector3(0, fy, -7.0 * shrink), Vector3(8.0 * shrink, 6.4, 8.0 * shrink), 1, f % 4)
				# Fin 2: South-West
				_add_uv_box(st, Vector3(-6.0 * shrink, fy, 5.0 * shrink), Vector3(8.0 * shrink, 6.4, 8.0 * shrink), 1, (f + 1) % 4)
				# Fin 3: South-East
				_add_uv_box(st, Vector3(6.0 * shrink, fy, 5.0 * shrink), Vector3(8.0 * shrink, 6.4, 8.0 * shrink), 1, (f + 2) % 4)
			var top3 := 7.0 + float(base_floors) * 6.4
			# Central spire platform
			_add_uv_box(st, Vector3(0, top3 + 1.5, 0), Vector3(12.0, 3.0, 12.0), 3, 2)
			# Tall antenna spire
			_add_uv_box(st, Vector3(0, top3 + 7.5, 0), Vector3(1.2, 12.0, 1.2), 3, 3)

	st.generate_normals()
	st.generate_tangents()
	var mesh := st.commit()
	_building_meshes[key] = mesh
	return mesh

func _get_luxury_tower_top_y(style_id: int, tier: int) -> float:
	var base_floors := 8 + tier * 3
	match style_id:
		0: return 8.0 + float(base_floors) * 6.4  # Twisted Spiral
		1: return 8.0 + float(base_floors) * 6.4  # Crown Tiered
		2: return 7.0 + float(base_floors) * 6.4  # Sail
		3: return 7.0 + float(base_floors) * 6.4  # Triple-Fin
	return 7.0 + float(base_floors) * 6.4

func _append_luxury_crown_lighting(st_crown: SurfaceTool, st_accent: SurfaceTool, st_spire: SurfaceTool, pos: Vector3, rot_y: float, style_id: int, tier: int, top_y: float) -> void:
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), pos)

	match style_id:
		0: # Twisted Spiral — glowing ring bands on crown
			for ring_y in [top_y + 1.0, top_y + 4.0, top_y + 7.0]:
				_add_box_xf(st_crown, xf, Vector3(0.0, ring_y, 0.0), Vector3(14.0, 0.4, 14.0))
			# Spire glow
			_add_box_xf(st_spire, xf, Vector3(0.0, top_y + 11.0, 0.0), Vector3(0.6, 8.0, 0.6))

		1: # Crown Tiered — corner pinnacle lights + horizontal crown bands
			for cx in [-7.0, 7.0]:
				for cz in [-7.0, 7.0]:
					_add_box_xf(st_crown, xf, Vector3(cx, top_y + 5.0, cz), Vector3(0.8, 0.8, 0.8))
			# Horizontal crown emission bands
			_add_box_xf(st_crown, xf, Vector3(0.0, top_y + 2.0, 0.0), Vector3(17.0, 0.3, 17.0))
			_add_box_xf(st_crown, xf, Vector3(0.0, top_y + 5.5, 0.0), Vector3(13.0, 0.3, 13.0))

		2: # Sail — observation deck edge glow + mast beacon
			_add_box_xf(st_crown, xf, Vector3(4.0, top_y + 2.5, 0.0), Vector3(11.0, 0.3, 13.0))
			_add_box_xf(st_spire, xf, Vector3(2.0, top_y + 12.5, 0.0), Vector3(0.5, 1.5, 0.5))

		3: # Triple-Fin — spire beacon + ring light
			_add_box_xf(st_crown, xf, Vector3(0.0, top_y + 2.0, 0.0), Vector3(13.0, 0.3, 13.0))
			_add_box_xf(st_spire, xf, Vector3(0.0, top_y + 13.0, 0.0), Vector3(0.8, 1.5, 0.8))

func _get_or_build_industrial(style_id: int, variant: int) -> ArrayMesh:
	var key := 300 + style_id * 10 + variant
	if _building_meshes.has(key):
		return _building_meshes[key]

	var st := _begin_st()
	# Phase 3 (Building Detail): the variant now steers the facade-atlas
	# region of nearly every box (previously only styles 0/3 used it, so
	# most warehouses repeated one window grid), and every style carries
	# loading-bay doors on a working face — bays were style 1/3 only,
	# the rest read as blank tinted sheds.
	match style_id:
		0: # Brick Factory with Sawtooth Roof + Smokestack
			_add_uv_box(st, Vector3(0, 4.5, 0), Vector3(28.0, 9.0, 24.0), 2, variant % 4)
			for sx in [-8.0, 0.0, 8.0]:
				_add_uv_box(st, Vector3(sx, 10.5, 0), Vector3(6.5, 3.0, 23.0), 3, variant % 4)
			# Tall industrial smokestack
			_add_uv_box(st, Vector3(11.0, 13.0, -9.0), Vector3(2.6, 26.0, 2.6), 3, 3)
			# Loading bays on the +z working face
			for bx in [-8.0, 0.0, 8.0]:
				_add_uv_box(st, Vector3(bx, 2.1, 12.2), Vector3(5.2, 4.2, 0.5), 3, 3)

		1: # Corrugated Logistics Warehouse with Loading Bays
			_add_uv_box(st, Vector3(0, 4.0, 0), Vector3(30.0, 8.0, 26.0), 3, variant % 4)
			for bx in [-9.0, 0.0, 9.0]:
				_add_uv_box(st, Vector3(bx, 2.2, 13.2), Vector3(5.2, 4.2, 0.5), 3, 3)
			_add_uv_box(st, Vector3(0, 8.5, 0), Vector3(30.8, 1.0, 26.8), 3, (variant + 2) % 4)
			# Canopy strip sheltering the loading bays
			_add_uv_box(st, Vector3(0, 4.6, 13.9), Vector3(30.0, 0.35, 2.4), 3, 2)

		2: # Silo & Processing Plant
			_add_uv_box(st, Vector3(-5.0, 4.5, 0), Vector3(16.0, 9.0, 22.0), 2, variant % 4)
			for sz in [-6.5, 0.0, 6.5]:
				_add_uv_box(st, Vector3(8.0, 8.5, sz), Vector3(5.6, 17.0, 5.6), 3, variant % 4)
			_add_uv_box(st, Vector3(8.0, 17.4, 0), Vector3(4.5, 0.8, 18.0), 3, 3)
			# Parapet cap on the process hall + loading bays on its +z face
			_add_uv_box(st, Vector3(-5.0, 9.25, 0), Vector3(16.8, 0.5, 22.8), 3, 2)
			for bx in [-9.5, -0.5]:
				_add_uv_box(st, Vector3(bx, 2.1, 11.2), Vector3(5.2, 4.2, 0.5), 3, 3)

		3: # Twin-Bay Distribution Warehouse with Pitched Roof & Office Wing
			_add_uv_box(st, Vector3(-2.0, 4.2, 0), Vector3(24.0, 8.4, 26.0), 3, variant % 4)
			_add_uv_gable_roof(st, Vector3(-2.0, 8.4, 0), Vector3(25.2, 3.2, 26.8), 3, 2)
			_add_uv_box(st, Vector3(11.5, 3.0, 5.0), Vector3(6.5, 6.0, 12.0), 1, (variant + 1) % 4) # Attached 2-story office
			for bz in [-7.5, -2.5, 2.5, 7.5]:
				_add_uv_box(st, Vector3(-14.2, 2.1, bz), Vector3(0.5, 4.0, 3.6), 3, 3) # Loading docks

		4: # Modern Manufacturing / Cold-Storage Facility with Pipe Racks
			_add_uv_box(st, Vector3(0, 5.0, -2.0), Vector3(28.0, 10.0, 20.0), 3, variant % 4)
			_add_uv_box(st, Vector3(0, 10.5, -2.0), Vector3(28.8, 1.0, 20.8), 3, (variant + 1) % 4)
			_add_uv_box(st, Vector3(-6.0, 3.0, 10.5), Vector3(14.0, 6.0, 6.0), 0, 2)
			for sx in [-7.0, 0.0, 7.0]:
				_add_uv_box(st, Vector3(sx, 12.5, -2.0), Vector3(2.2, 3.6, 2.2), 3, 3)
			# Loading bays on the +z face, clear of the front annex (x -13..1)
			for bx in [5.5, 11.0]:
				_add_uv_box(st, Vector3(bx, 2.1, 8.2), Vector3(5.2, 4.2, 0.5), 3, 3)

	st.generate_normals()
	st.generate_tangents()
	var mesh := st.commit()
	_building_meshes[key] = mesh
	return mesh

func _get_or_build_suburb_building(variant: int) -> ArrayMesh:
	var key := 400 + variant
	if _building_meshes.has(key):
		return _building_meshes[key]

	var st := _begin_st()
	match variant % 7:
		0: # Mediterranean Courtyard L-Shape Villa
			_add_uv_box(st, Vector3(-2.0, 2.4, 0.0), Vector3(14.0, 4.8, 16.0), 2, 0)
			_add_uv_box(st, Vector3(6.0, 2.2, -3.5), Vector3(6.5, 4.4, 9.0), 2, 1)
			_add_uv_box(st, Vector3(0.0, 2.2, 8.8), Vector3(6.5, 4.4, 2.4), 2, 1)
			_add_uv_box(st, Vector3(0.0, 4.5, 9.2), Vector3(7.5, 0.4, 3.2), 3, 2)
			_add_uv_box(st, Vector3(-2.0, 7.0, 0.0), Vector3(12.8, 4.4, 14.5), 2, 2)
			_add_uv_box(st, Vector3(-2.0, 9.55, 0.0), Vector3(14.2, 0.7, 16.0), 3, 2)
			_add_uv_box(st, Vector3(-2.0, 10.4, 0.0), Vector3(10.0, 1.0, 11.0), 3, 3)

		1: # Modern Cantilevered Glass Villa with Rooftop Pergola
			_add_uv_box(st, Vector3(0.0, 2.4, -1.0), Vector3(16.0, 4.8, 13.0), 1, 1)
			_add_uv_box(st, Vector3(2.0, 7.0, 1.0), Vector3(18.0, 4.4, 15.0), 1, 2) # Cantilever
			_add_uv_box(st, Vector3(-5.5, 2.2, 6.5), Vector3(0.7, 4.4, 0.7), 3, 2)
			_add_uv_box(st, Vector3( 7.5, 2.2, 6.5), Vector3(0.7, 4.4, 0.7), 3, 2)
			_add_uv_box(st, Vector3(2.0, 9.5, 1.0), Vector3(19.0, 0.55, 16.0), 3, 3)
			_add_uv_box(st, Vector3(-2.0, 11.2, -1.0), Vector3(8.5, 0.3, 8.5), 3, 2) # Pergola

		2: # Egyptian-Modern Limestone Villa with Recessed Portico & Crown Cornice
			_add_uv_box(st, Vector3(0.0, 2.6, 0.0), Vector3(18.5, 5.2, 16.5), 2, 3)
			for px in [-6.0, -2.0, 2.0, 6.0]:
				_add_uv_box(st, Vector3(px, 2.6, 8.9), Vector3(0.75, 5.2, 0.75), 3, 2)
			_add_uv_box(st, Vector3(0.0, 5.3, 9.0), Vector3(14.5, 0.6, 2.4), 3, 2)
			_add_uv_box(st, Vector3(0.0, 7.6, -0.5), Vector3(15.0, 4.6, 13.5), 2, 1)
			_add_uv_box(st, Vector3(0.0, 10.2, -0.5), Vector3(16.2, 0.75, 14.8), 3, 2)
			_add_uv_box(st, Vector3(0.0, 11.2, -0.5), Vector3(9.0, 1.3, 8.0), 3, 3)

		3: # Twin-Volume Coastal Townhouse
			_add_uv_box(st, Vector3(-4.8, 2.5, 0.0), Vector3(8.4, 5.0, 15.0), 2, 0)
			_add_uv_box(st, Vector3( 4.8, 2.5, 0.0), Vector3(8.4, 5.0, 15.0), 2, 2)
			_add_uv_box(st, Vector3(-4.8, 7.2, 0.0), Vector3(8.0, 4.4, 14.0), 2, 1)
			_add_uv_box(st, Vector3( 4.8, 7.2, 0.0), Vector3(8.0, 4.4, 14.0), 2, 3)
			_add_uv_box(st, Vector3(-4.8, 9.75, 0.0), Vector3(9.0, 0.7, 15.0), 3, 2)
			_add_uv_box(st, Vector3( 4.8, 9.75, 0.0), Vector3(9.0, 0.7, 15.0), 3, 3)

		4: # Classic American Detached House (2-Story Gabled Roof + Front Porch + 2-Car Garage)
			_add_uv_box(st, Vector3(-2.5, 2.3, 0.0), Vector3(13.0, 4.6, 13.0), 2, 1)
			_add_uv_box(st, Vector3(-2.5, 6.7, 0.0), Vector3(12.6, 4.2, 12.2), 2, 2)
			_add_uv_gable_roof(st, Vector3(-2.5, 8.8, 0.0), Vector3(14.0, 3.2, 13.6), 3, 2)
			# Front Porch + Columns
			_add_uv_box(st, Vector3(-2.5, 0.35, 7.8), Vector3(10.0, 0.7, 2.8), 3, 2)
			_add_uv_box(st, Vector3(-2.5, 4.4, 7.8), Vector3(10.4, 0.4, 3.2), 3, 3)
			for px in [-6.8, -2.5, 1.8]:
				_add_uv_box(st, Vector3(px, 2.4, 8.9), Vector3(0.45, 4.0, 0.45), 3, 2)
			# Attached 2-Car Garage + Chimney
			_add_uv_box(st, Vector3(7.2, 2.0, 1.5), Vector3(7.2, 4.0, 9.5), 2, 0)
			_add_uv_gable_roof(st, Vector3(7.2, 4.0, 1.5), Vector3(8.0, 2.0, 10.2), 3, 1) # P8-B1 corrugated roof
			_add_uv_box(st, Vector3(7.2, 1.6, 6.35), Vector3(5.4, 3.0, 0.25), 3, 3) # Garage door
			_add_uv_box(st, Vector3(-6.8, 10.5, -3.5), Vector3(1.2, 3.4, 1.2), 2, 0) # Brick chimney

		5: # Craftsman Suburban Family Home (Wide Veranda + Bay Window + Carport)
			_add_uv_box(st, Vector3(0.0, 2.4, -0.5), Vector3(16.5, 4.8, 12.5), 2, 3)
			_add_uv_gable_roof(st, Vector3(0.0, 4.8, -0.5), Vector3(18.0, 3.4, 14.0), 3, 2)
			_add_uv_box(st, Vector3(0.0, 6.2, 2.5), Vector3(8.0, 2.4, 5.5), 2, 1) # Upper dormer
			_add_uv_gable_roof(st, Vector3(0.0, 7.4, 2.5), Vector3(8.8, 1.8, 6.0), 3, 2)
			_add_uv_box(st, Vector3(0.0, 3.8, 7.2), Vector3(13.0, 0.35, 3.0), 3, 2) # Veranda roof
			for px in [-5.8, -1.8, 2.2, 5.8]:
				_add_uv_box(st, Vector3(px, 2.0, 8.4), Vector3(0.5, 3.6, 0.5), 3, 2)

		_: # 3-Story Suburban Apartment / Condo Building
			_add_uv_box(st, Vector3(0.0, 2.4, 0.0), Vector3(21.0, 4.8, 17.5), 0, 2)
			_add_uv_box(st, Vector3(0.0, 7.0, 0.0), Vector3(20.0, 4.4, 16.5), 2, 1)
			_add_uv_box(st, Vector3(0.0, 11.4, 0.0), Vector3(20.0, 4.4, 16.5), 2, 3)
			_add_uv_box(st, Vector3(0.0, 14.0, 0.0), Vector3(21.2, 0.8, 17.6), 3, 2)
			_add_uv_box(st, Vector3(0.0, 4.8, 9.6), Vector3(8.0, 0.4, 2.4), 3, 3) # Lobby canopy

	st.generate_normals()
	st.generate_tangents()
	var mesh := st.commit()
	_building_meshes[key] = mesh
	return mesh

func _get_or_build_coastal_hotel(variant: int) -> ArrayMesh:
	var key := 500 + variant
	if _building_meshes.has(key):
		return _building_meshes[key]

	var st := _begin_st()
	match variant % 3:
		0: # Classic Grand Terraced Resort
			var floors := 4
			_add_uv_box(st, Vector3(0, 3.2, 0), Vector3(27.0, 6.4, 27.0), 0, 0)
			_add_uv_box(st, Vector3(0, 5.8, 14.2), Vector3(14.0, 0.6, 6.5), 3, 3)
			_add_uv_box(st, Vector3(-6.0, 2.9, 16.8), Vector3(0.8, 5.8, 0.8), 3, 2)
			_add_uv_box(st, Vector3( 6.0, 2.9, 16.8), Vector3(0.8, 5.8, 0.8), 3, 2)
			for f in range(floors):
				var fy := 6.4 + 3.0 + float(f) * 6.0
				_add_uv_box(st, Vector3(0, fy, 0), Vector3(25.0, 6.0, 24.0), 1, f % 4)
				_add_uv_box(st, Vector3(0, fy - 2.6, 12.8), Vector3(23.0, 0.4, 2.4), 3, 2)
				_add_uv_box(st, Vector3(0, fy - 2.6, -12.8), Vector3(23.0, 0.4, 2.4), 3, 2)
			var top_y := 6.4 + float(floors) * 6.0
			_add_uv_box(st, Vector3(0, top_y + 0.4, 0), Vector3(25.8, 0.8, 24.8), 3, 2)
			_add_uv_box(st, Vector3(-2.0, top_y + 2.4, -1.0), Vector3(16.0, 4.0, 14.0), 1, 1)
			_add_uv_box(st, Vector3(4.0, top_y + 3.8, 4.0), Vector3(8.0, 0.3, 8.0), 3, 3)

		1: # U-Shaped Palm Courtyard Resort
			_add_uv_box(st, Vector3(0, 3.2, -2.0), Vector3(28.0, 6.4, 22.0), 0, 2)
			for f in range(4):
				var fy := 6.4 + 3.0 + float(f) * 6.0
				# Back spine + two projecting wings
				_add_uv_box(st, Vector3(0, fy, -7.0), Vector3(26.0, 6.0, 10.0), 1, (f + 1) % 4)
				_add_uv_box(st, Vector3(-9.0, fy, 4.0), Vector3(8.0, 6.0, 14.0), 1, (f + 2) % 4)
				_add_uv_box(st, Vector3( 9.0, fy, 4.0), Vector3(8.0, 6.0, 14.0), 1, (f + 2) % 4)
			var top1 := 6.4 + 4.0 * 6.0
			_add_uv_box(st, Vector3(0, top1 + 0.4, -7.0), Vector3(26.8, 0.8, 10.8), 3, 2)

		_: # Stepped Ziggurat Egyptian-Inspired Luxury Resort
			_add_uv_box(st, Vector3(0, 3.2, 0), Vector3(28.0, 6.4, 28.0), 0, 3)
			for f in range(5):
				var fy := 6.4 + 3.0 + float(f) * 5.8
				var shrink := 1.0 - float(f) * 0.11
				_add_uv_box(st, Vector3(0, fy, 0), Vector3(26.0 * shrink, 5.8, 26.0 * shrink), 1 if f % 2 == 0 else 3, f % 4)
			var top2 := 6.4 + 5.0 * 5.8
			_add_uv_box(st, Vector3(0, top2 + 1.2, 0), Vector3(11.0, 2.4, 11.0), 3, 2)

	st.generate_normals()
	st.generate_tangents()
	var mesh := st.commit()
	_building_meshes[key] = mesh
	return mesh

func _get_or_build_modern_apartments(variant: int) -> ArrayMesh:
	var key := 600 + variant
	if _building_meshes.has(key):
		return _building_meshes[key]

	var st := _begin_st()
	var floors := 3 + variant

	# 1. Retail / Residential Entry Base (row 0, col 2)
	_add_uv_box(st, Vector3(0, 2.8, 0), Vector3(25.0, 5.6, 24.0), 0, 2)

	# 2. Residential Apartment Floors with staggered balconies (row 2, col 1)
	for f in range(floors):
		var fy := 5.6 + 2.8 + float(f) * 5.6
		_add_uv_box(st, Vector3(0, fy, 0), Vector3(23.0, 5.6, 22.0), 2, (variant + f) % 4)
		# Alternating staggered balcony blocks
		var bal_side := -6.0 if f % 2 == 0 else 6.0
		_add_uv_box(st, Vector3(bal_side, fy - 2.4, 11.8), Vector3(8.0, 0.35, 2.0), 3, 2)
		_add_uv_box(st, Vector3(-bal_side, fy - 2.4, -11.8), Vector3(8.0, 0.35, 2.0), 3, 2)

	var top_y := 5.6 + float(floors) * 5.6

	# 3. Terraced Roof Parapet
	_add_uv_box(st, Vector3(0, top_y + 0.45, 0), Vector3(23.8, 0.9, 22.8), 3, 2)
	_add_uv_box(st, Vector3(0, top_y + 1.8, 0), Vector3(10.0, 2.6, 10.0), 3, 3)

	st.generate_normals()
	st.generate_tangents()
	var mesh := st.commit()
	_building_meshes[key] = mesh
	return mesh

# ==============================================================================
# LOW-LEVEL GEOMETRY HELPERS
# ==============================================================================

func _add_uv_gable_roof(st: SurfaceTool, base_center: Vector3, size: Vector3, row: int, col: int) -> void:
	var hx := size.x * 0.5; var hy := size.y; var hz := size.z * 0.5
	# P4-A: roof planes sample the atlas gravel/shingle strip only
	# (was the whole facade cell: stretched windows on pitched roofs).
	var u0 := 0.505; var u1 := 0.745
	var v0 := 0.755; var v1 := 0.815
	var fl := base_center + Vector3(-hx, 0.0, hz)
	var fr := base_center + Vector3( hx, 0.0, hz)
	var bl := base_center + Vector3(-hx, 0.0, -hz)
	var br := base_center + Vector3( hx, 0.0, -hz)
	var tf := base_center + Vector3(0.0, hy, hz)
	var tb := base_center + Vector3(0.0, hy, -hz)
	# Left & Right sloped roof planes
	var ln := Vector3(-hy, hx, 0.0).normalized()
	st.set_normal(ln)
	st.set_uv(Vector2(u0, v1)); st.add_vertex(fl)
	st.set_uv(Vector2(u1, v0)); st.add_vertex(tb)
	st.set_uv(Vector2(u1, v1)); st.add_vertex(bl)
	st.set_uv(Vector2(u0, v1)); st.add_vertex(fl)
	st.set_uv(Vector2(u0, v0)); st.add_vertex(tf)
	st.set_uv(Vector2(u1, v0)); st.add_vertex(tb)
	var rn := Vector3(hy, hx, 0.0).normalized()
	st.set_normal(rn)
	st.set_uv(Vector2(u0, v1)); st.add_vertex(br)
	st.set_uv(Vector2(u1, v0)); st.add_vertex(tf)
	st.set_uv(Vector2(u1, v1)); st.add_vertex(fr)
	st.set_uv(Vector2(u0, v1)); st.add_vertex(br)
	st.set_uv(Vector2(u0, v0)); st.add_vertex(tb)
	st.set_uv(Vector2(u1, v0)); st.add_vertex(tf)
	# Front & Back gable triangles
	st.set_normal(Vector3(0, 0, 1))
	st.set_uv(Vector2(u0, v1)); st.add_vertex(fl)
	st.set_uv(Vector2(u1, v1)); st.add_vertex(fr)
	st.set_uv(Vector2((u0 + u1) * 0.5, v0)); st.add_vertex(tf)
	st.set_normal(Vector3(0, 0, -1))
	st.set_uv(Vector2(u0, v1)); st.add_vertex(br)
	st.set_uv(Vector2(u1, v1)); st.add_vertex(bl)
	st.set_uv(Vector2((u0 + u1) * 0.5, v0)); st.add_vertex(tb)

func _add_uv_box(st: SurfaceTool, center: Vector3, size: Vector3, row: int, col: int) -> void:
	var hx := size.x * 0.5; var hy := size.y * 0.5; var hz := size.z * 0.5
	var u0 := float(col) * 0.25 + 0.004; var u1 := float(col + 1) * 0.25 - 0.004
	var v0 := float(row) * 0.25 + 0.004; var v1 := float(row + 1) * 0.25 - 0.004
	var faces := [
		[Vector3(0,0,1),  Vector3(-hx,-hy, hz), Vector3( hx,-hy, hz), Vector3( hx, hy, hz), Vector3(-hx, hy, hz)],
		[Vector3(0,0,-1), Vector3( hx,-hy,-hz), Vector3(-hx,-hy,-hz), Vector3(-hx, hy,-hz), Vector3( hx, hy,-hz)],
		[Vector3(1,0,0),  Vector3( hx,-hy, hz), Vector3( hx,-hy,-hz), Vector3( hx, hy,-hz), Vector3( hx, hy, hz)],
		[Vector3(-1,0,0), Vector3(-hx,-hy,-hz), Vector3(-hx,-hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, hy,-hz)],
		[Vector3(0,1,0),  Vector3(-hx, hy, hz), Vector3( hx, hy, hz), Vector3( hx, hy,-hz), Vector3(-hx, hy,-hz)]
	]
	for fi in range(faces.size()):
		var f: Array = faces[fi]
		var fu0 := u0 if fi < 4 else 0.505; var fu1 := u1 if fi < 4 else 0.745
		var fv0 := v0 if fi < 4 else 0.755; var fv1 := v1 if fi < 4 else 0.815 # P8-B1 roof gravel strip
		st.set_normal(f[0])
		st.set_uv(Vector2(fu0, fv1)); st.add_vertex(center + f[1])
		st.set_uv(Vector2(fu1, fv0)); st.add_vertex(center + f[3])
		st.set_uv(Vector2(fu1, fv1)); st.add_vertex(center + f[2])
		st.set_uv(Vector2(fu0, fv1)); st.add_vertex(center + f[1])
		st.set_uv(Vector2(fu0, fv0)); st.add_vertex(center + f[4])
		st.set_uv(Vector2(fu1, fv0)); st.add_vertex(center + f[3])

func _add_box_xf(st: SurfaceTool, xf: Transform3D, local_center: Vector3, size: Vector3) -> void:
	var hx := size.x * 0.5; var hy := size.y * 0.5; var hz := size.z * 0.5
	var faces := [
		[Vector3(0,0,1),  Vector3(-hx,-hy, hz), Vector3( hx,-hy, hz), Vector3( hx, hy, hz), Vector3(-hx, hy, hz)],
		[Vector3(0,0,-1), Vector3( hx,-hy,-hz), Vector3(-hx,-hy,-hz), Vector3(-hx, hy,-hz), Vector3( hx, hy,-hz)],
		[Vector3(1,0,0),  Vector3( hx,-hy, hz), Vector3( hx,-hy,-hz), Vector3( hx, hy,-hz), Vector3( hx, hy, hz)],
		[Vector3(-1,0,0), Vector3(-hx,-hy,-hz), Vector3(-hx,-hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, hy,-hz)],
		[Vector3(0,1,0),  Vector3(-hx, hy, hz), Vector3( hx, hy, hz), Vector3( hx, hy,-hz), Vector3(-hx, hy,-hz)]
	]
	for f in faces:
		st.set_normal((xf.basis * f[0]).normalized())
		var p0: Vector3 = xf * (local_center + f[1])
		var p1: Vector3 = xf * (local_center + f[2])
		var p2: Vector3 = xf * (local_center + f[3])
		var p3: Vector3 = xf * (local_center + f[4])
		# Dummy UVs on every vertex: this helper shares batch SurfaceTools
		# with the textured helpers, and SurfaceTool locks the vertex format
		# from the first vertex — a UV-less first vertex makes every later
		# set_uv() fail (ARRAY_FORMAT_TEX_UV) and strips the committed
		# surface's whole UV array. (0,0) is the same texel a UV-less
		# surface samples by default, so untextured batches render as before.
		st.set_uv(Vector2(0.125, 0.125)); st.add_vertex(p0)
		st.set_uv(Vector2(0.125, 0.125)); st.add_vertex(p2)
		st.set_uv(Vector2(0.125, 0.125)); st.add_vertex(p1)
		st.set_uv(Vector2(0.125, 0.125)); st.add_vertex(p0)
		st.set_uv(Vector2(0.125, 0.125)); st.add_vertex(p3)
		st.set_uv(Vector2(0.125, 0.125)); st.add_vertex(p2)

func _add_textured_box_xf(st: SurfaceTool, xf: Transform3D, local_center: Vector3, size: Vector3) -> void:
	var hx := size.x * 0.5; var hy := size.y * 0.5; var hz := size.z * 0.5
	var faces := [
		[Vector3(0,0,1),  Vector3(-hx,-hy, hz), Vector3( hx,-hy, hz), Vector3( hx, hy, hz), Vector3(-hx, hy, hz)],
		[Vector3(0,0,-1), Vector3( hx,-hy,-hz), Vector3(-hx,-hy,-hz), Vector3(-hx, hy,-hz), Vector3( hx, hy,-hz)],
		[Vector3(1,0,0),  Vector3( hx,-hy, hz), Vector3( hx,-hy,-hz), Vector3( hx, hy,-hz), Vector3( hx, hy, hz)],
		[Vector3(-1,0,0), Vector3(-hx,-hy,-hz), Vector3(-hx,-hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, hy,-hz)],
		[Vector3(0,1,0),  Vector3(-hx, hy, hz), Vector3( hx, hy, hz), Vector3( hx, hy,-hz), Vector3(-hx, hy,-hz)]
	]
	for f in faces:
		st.set_normal((xf.basis * f[0]).normalized())
		var p0: Vector3 = xf * (local_center + f[1])
		var p1: Vector3 = xf * (local_center + f[2])
		var p2: Vector3 = xf * (local_center + f[3])
		var p3: Vector3 = xf * (local_center + f[4])
		st.set_uv(Vector2(0, 1)); st.add_vertex(p0)
		st.set_uv(Vector2(1, 0)); st.add_vertex(p2)
		st.set_uv(Vector2(1, 1)); st.add_vertex(p1)
		st.set_uv(Vector2(0, 1)); st.add_vertex(p0)
		st.set_uv(Vector2(0, 0)); st.add_vertex(p3)
		st.set_uv(Vector2(1, 0)); st.add_vertex(p2)

func _add_tapered_cylinder(st: SurfaceTool, base_pos: Vector3, r_bot: float, r_top: float, height: float, sides: int, with_uv: bool = true) -> void:
	for i in range(sides):
		var a0 := float(i) * TAU / float(sides)
		var a1 := float(i + 1) * TAU / float(sides)
		var b0 := base_pos + Vector3(cos(a0) * r_bot, 0.0, sin(a0) * r_bot)
		var b1 := base_pos + Vector3(cos(a1) * r_bot, 0.0, sin(a1) * r_bot)
		var t0 := base_pos + Vector3(cos(a0) * r_top, height, sin(a0) * r_top)
		var t1 := base_pos + Vector3(cos(a1) * r_top, height, sin(a1) * r_top)
		var nrm := Vector3(cos((a0 + a1) * 0.5), 0.1, sin((a0 + a1) * 0.5)).normalized()
		st.set_normal(nrm)
		if with_uv:
			st.set_uv(Vector2(float(i) / float(sides), 1.0)); st.add_vertex(b0)
			st.set_uv(Vector2(float(i + 1) / float(sides), 0.0)); st.add_vertex(t1)
			st.set_uv(Vector2(float(i + 1) / float(sides), 1.0)); st.add_vertex(b1)
			st.set_uv(Vector2(float(i) / float(sides), 1.0)); st.add_vertex(b0)
			st.set_uv(Vector2(float(i) / float(sides), 0.0)); st.add_vertex(t0)
			st.set_uv(Vector2(float(i + 1) / float(sides), 0.0)); st.add_vertex(t1)
		else:
			# Dummy UVs for the same shared-SurfaceTool format reason as
			# _add_box_xf: with_uv=false must not lock the batch format
			# without ARRAY_FORMAT_TEX_UV for later textured helpers.
			st.set_uv(Vector2.ZERO); st.add_vertex(b0)
			st.set_uv(Vector2.ZERO); st.add_vertex(t1)
			st.set_uv(Vector2.ZERO); st.add_vertex(b1)
			st.set_uv(Vector2.ZERO); st.add_vertex(b0)
			st.set_uv(Vector2.ZERO); st.add_vertex(t0)
			st.set_uv(Vector2.ZERO); st.add_vertex(t1)

func _add_textured_flat_quad(st: SurfaceTool, center: Vector3, w: float, l: float, rot_y: float) -> void:
	var b := Basis(Vector3.UP, deg_to_rad(rot_y))
	var hw := w * 0.5; var hl := l * 0.5
	var p0 := center + b * Vector3(-hw, 0.0, hl)
	var p1 := center + b * Vector3(hw, 0.0, hl)
	var p2 := center + b * Vector3(hw, 0.0, -hl)
	var p3 := center + b * Vector3(-hw, 0.0, -hl)
	st.set_normal(Vector3.UP)
	st.set_uv(Vector2(0, 1)); st.add_vertex(p0)
	st.set_uv(Vector2(1, 0)); st.add_vertex(p2)
	st.set_uv(Vector2(1, 1)); st.add_vertex(p1)
	st.set_uv(Vector2(0, 1)); st.add_vertex(p0)
	st.set_uv(Vector2(0, 0)); st.add_vertex(p3)
	st.set_uv(Vector2(1, 0)); st.add_vertex(p2)

func _add_textured_quad_xf(st: SurfaceTool, xf: Transform3D, w: float, h: float) -> void:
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

func _add_flat_quad(st: SurfaceTool, center: Vector3, w: float, l: float, rot_y: float) -> void:
	var b := Basis(Vector3.UP, deg_to_rad(rot_y))
	var hw := w * 0.5; var hl := l * 0.5
	var p0 := center + b * Vector3(-hw, 0.0, hl)
	var p1 := center + b * Vector3(hw, 0.0, hl)
	var p2 := center + b * Vector3(hw, 0.0, -hl)
	var p3 := center + b * Vector3(-hw, 0.0, -hl)
	st.set_normal(Vector3.UP)
	# Dummy UVs (slab-centre texel) for the shared-format reason in _add_box_xf.
	st.set_uv(Vector2(0.125, 0.125)); st.add_vertex(p0)
	st.set_uv(Vector2(0.125, 0.125)); st.add_vertex(p2)
	st.set_uv(Vector2(0.125, 0.125)); st.add_vertex(p1)
	st.set_uv(Vector2(0.125, 0.125)); st.add_vertex(p0)
	st.set_uv(Vector2(0.125, 0.125)); st.add_vertex(p3)
	st.set_uv(Vector2(0.125, 0.125)); st.add_vertex(p2)

func _add_textured_flat_quad_uv(st: SurfaceTool, xf: Transform3D, local_center: Vector3, size: Vector2, uv_rect: Rect2, normal: Vector3 = Vector3.UP) -> void:
	var hw := size.x * 0.5; var hh := size.y * 0.5
	st.set_normal((xf.basis * normal).normalized())
	var u0 := uv_rect.position.x; var u1 := uv_rect.position.x + uv_rect.size.x
	var v0 := uv_rect.position.y; var v1 := uv_rect.position.y + uv_rect.size.y
	var p0 := xf * (local_center + Vector3(-hw, 0.0, -hh))
	var p1 := xf * (local_center + Vector3( hw, 0.0, -hh))
	var p2 := xf * (local_center + Vector3( hw, 0.0,  hh))
	var p3 := xf * (local_center + Vector3(-hw, 0.0,  hh))
	st.set_uv(Vector2(u0, v0)); st.add_vertex(p0)
	st.set_uv(Vector2(u1, v1)); st.add_vertex(p2)
	st.set_uv(Vector2(u1, v0)); st.add_vertex(p1)
	st.set_uv(Vector2(u0, v0)); st.add_vertex(p0)
	st.set_uv(Vector2(u0, v1)); st.add_vertex(p3)
	st.set_uv(Vector2(u1, v1)); st.add_vertex(p2)

func _add_vertical_wall_quad_uv(st: SurfaceTool, xf: Transform3D, local_center: Vector3, width: float, height: float, uv_rect: Rect2) -> void:
	var hw := width * 0.5; var hh := height * 0.5
	st.set_normal((xf.basis * Vector3(0.0, 0.0, 1.0)).normalized())
	var u0 := uv_rect.position.x; var u1 := uv_rect.position.x + uv_rect.size.x
	var v0 := uv_rect.position.y; var v1 := uv_rect.position.y + uv_rect.size.y
	var p0 := xf * (local_center + Vector3(-hw, -hh, 0.0))
	var p1 := xf * (local_center + Vector3( hw, -hh, 0.0))
	var p2 := xf * (local_center + Vector3( hw,  hh, 0.0))
	var p3 := xf * (local_center + Vector3(-hw,  hh, 0.0))
	st.set_uv(Vector2(u0, v1)); st.add_vertex(p0)
	st.set_uv(Vector2(u1, v0)); st.add_vertex(p2)
	st.set_uv(Vector2(u1, v1)); st.add_vertex(p1)
	st.set_uv(Vector2(u0, v1)); st.add_vertex(p0)
	st.set_uv(Vector2(u0, v0)); st.add_vertex(p3)
	st.set_uv(Vector2(u1, v0)); st.add_vertex(p2)

func _add_awning_wedge(st: SurfaceTool, xf: Transform3D, pos: Vector3, width: float, depth: float, drop: float, uv_rect: Rect2) -> void:
	var hw := width * 0.5
	var u0 := uv_rect.position.x; var u1 := uv_rect.position.x + uv_rect.size.x
	var v0 := uv_rect.position.y; var v1 := uv_rect.position.y + uv_rect.size.y
	var p_tl := xf * (pos + Vector3(-hw, 0.0, 0.0))
	var p_tr := xf * (pos + Vector3( hw, 0.0, 0.0))
	var p_bl := xf * (pos + Vector3(-hw, -drop, depth))
	var p_br := xf * (pos + Vector3( hw, -drop, depth))
	var norm := (xf.basis * Vector3(0.0, depth, drop)).normalized()
	st.set_normal(norm)
	st.set_uv(Vector2(u0, v0)); st.add_vertex(p_tl)
	st.set_uv(Vector2(u1, v1)); st.add_vertex(p_br)
	st.set_uv(Vector2(u1, v0)); st.add_vertex(p_tr)
	st.set_uv(Vector2(u0, v0)); st.add_vertex(p_tl)
	st.set_uv(Vector2(u0, v1)); st.add_vertex(p_bl)
	st.set_uv(Vector2(u1, v1)); st.add_vertex(p_br)
	var p_vbl := xf * (pos + Vector3(-hw, -drop - 0.25, depth))
	var p_vbr := xf * (pos + Vector3( hw, -drop - 0.25, depth))
	st.set_normal((xf.basis * Vector3(0.0, 0.0, 1.0)).normalized())
	st.set_uv(Vector2(u0, v1)); st.add_vertex(p_bl)
	st.set_uv(Vector2(u1, v1)); st.add_vertex(p_vbr)
	st.set_uv(Vector2(u1, v1)); st.add_vertex(p_br)
	st.set_uv(Vector2(u0, v1)); st.add_vertex(p_bl)
	st.set_uv(Vector2(u0, v1)); st.add_vertex(p_vbl)
	st.set_uv(Vector2(u1, v1)); st.add_vertex(p_vbr)

func _append_commercial_storefront(st_store: SurfaceTool, st_awn: SurfaceTool, st_m: SurfaceTool, pos: Vector3, rot_y: float, width: float, shop_idx: int, open_doorway: bool = false) -> void:
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), pos)
	var store_uv: Rect2 = [
		ArchTextureGen.UV_STORE_CAFE,
		ArchTextureGen.UV_STORE_SEAFOOD,
		ArchTextureGen.UV_STORE_MARKET,
		ArchTextureGen.UV_STORE_BOUTIQUE
	][shop_idx % 4]
	var awn_uv: Rect2 = [
		ArchTextureGen.UV_AWN_RED_WHITE,
		ArchTextureGen.UV_AWN_BLUE_WHITE,
		ArchTextureGen.UV_AWN_GREEN_CREAM,
		ArchTextureGen.UV_AWN_NAVY_GOLD
	][shop_idx % 4]

	var door_w := 2.4
	var door_h := 2.8

	if open_doorway:
		# Split storefront into left display window, right display window, and upper transom/signboard
		var side_w := (width - door_w) * 0.5
		# Left window & wall
		var uv_lw := Rect2(store_uv.position.x, store_uv.position.y, store_uv.size.x * (side_w / width), store_uv.size.y * (door_h / 4.8))
		_add_vertical_wall_quad_uv(st_store, xf, Vector3(-door_w * 0.5 - side_w * 0.5, door_h * 0.5, 0.06), side_w, door_h, uv_lw)
		# Right window & wall
		var uv_rw := Rect2(store_uv.position.x + store_uv.size.x * ((width - side_w) / width), store_uv.position.y, store_uv.size.x * (side_w / width), store_uv.size.y * (door_h / 4.8))
		_add_vertical_wall_quad_uv(st_store, xf, Vector3(door_w * 0.5 + side_w * 0.5, door_h * 0.5, 0.06), side_w, door_h, uv_rw)
		# Upper transom / signboard across the top (from Y=door_h to Y=4.8)
		var sign_h := 4.8 - door_h
		var uv_sign := Rect2(store_uv.position.x, store_uv.position.y + store_uv.size.y * (door_h / 4.8), store_uv.size.x, store_uv.size.y * (sign_h / 4.8))
		_add_vertical_wall_quad_uv(st_store, xf, Vector3(0.0, door_h + sign_h * 0.5, 0.06), width, sign_h, uv_sign)
	else:
		# Solid storefront quad: width x 4.8m height
		_add_vertical_wall_quad_uv(st_store, xf, Vector3(0.0, 2.4, 0.06), width, 4.8, store_uv)

	# FIX WS-E readable signage: a raised signboard in FRONT of the
	# facade and ABOVE the awning, carrying only the sign-band crop of
	# the shop texture. Before, the sign lived inside the 4.8 m quad
	# behind the awning wedge + pillars, so letters vanished
	# ("BOUTI UE" in the assessment) from every street angle.
	var sign_w := clampf(width * 0.78, 3.2, 10.5)
	var uv_board := Rect2(store_uv.position.x + store_uv.size.x * 0.04,
		store_uv.position.y + store_uv.size.y * 0.035,
		store_uv.size.x * 0.92, store_uv.size.y * 0.19)
	_add_box_xf(st_m, xf, Vector3(0.0, 5.16, 0.42), Vector3(sign_w + 0.24, 1.06, 0.16)) # PROF23 wsC sign prouder+higher vs tree/awning
	_add_vertical_wall_quad_uv(st_store, xf, Vector3(0.0, 5.16, 0.515), sign_w, 0.94, uv_board) # PROF23 wsC
	# 3D Fabric sun awning protruding 1.35m over the storefront
	# (lowered below the signboard: FIX WS-E)
	_add_awning_wedge(st_awn, xf, Vector3(0.0, 3.42, 0.08), width * 0.88, 1.35, 0.65, awn_uv) # PROF21 wsC awning lowered

	# Side stone pillars, vertical window mullions & cornice frame for 3D depth
	_add_box_xf(st_m, xf, Vector3(-width * 0.5 + 0.25, 2.4, 0.08), Vector3(0.5, 4.8, 0.24))
	_add_box_xf(st_m, xf, Vector3( width * 0.5 - 0.25, 2.4, 0.08), Vector3(0.5, 4.8, 0.24))
	_add_box_xf(st_m, xf, Vector3(0.0, 4.75, 0.10), Vector3(width, 0.28, 0.28))
	if not open_doorway:
		for mx in [-width * 0.25, 0.0, width * 0.25]:
			# FIX WS-E: mullions stop at the transom, never cross the sign
			_add_box_xf(st_m, xf, Vector3(mx, 1.72, 0.09), Vector3(0.14, 3.44, 0.16))
		# Kickplate base across whole width
		_add_box_xf(st_m, xf, Vector3(0.0, 0.15, 0.06), Vector3(width, 0.30, 0.22))
	else:
		# Kickplate on sides only, leaving doorway threshold flush with ground
		var side_w := (width - door_w) * 0.5
		_add_box_xf(st_m, xf, Vector3(-door_w * 0.5 - side_w * 0.5, 0.15, 0.04), Vector3(side_w, 0.30, 0.2))
		_add_box_xf(st_m, xf, Vector3( door_w * 0.5 + side_w * 0.5, 0.15, 0.04), Vector3(side_w, 0.30, 0.2))

	# Entry decorative planters flanking door (P6-3: green shrub caps
	# via metal-batch tint, coloured fascia band above the cornice)
	_add_box_xf(st_m, xf, Vector3(-width * 0.38, 0.40, 0.75), Vector3(0.9, 0.80, 0.7))
	_add_box_xf(st_m, xf, Vector3( width * 0.38, 0.40, 0.75), Vector3(0.9, 0.80, 0.7))
	var fascia: Color = _P234_SHUTTERS[shop_idx % 4]
	st_m.set_color(Color(fascia.r * 3.2, fascia.g * 3.2, fascia.b * 3.2))
	_add_box_xf(st_m, xf, Vector3(0.0, 4.98, 0.12), Vector3(width, 0.34, 0.18))
	st_m.set_color(Color(0.35, 1.15, 0.45))
	_add_box_xf(st_m, xf, Vector3(-width * 0.38, 0.95, 0.75), Vector3(0.82, 0.34, 0.62))
	_add_box_xf(st_m, xf, Vector3( width * 0.38, 0.95, 0.75), Vector3(0.82, 0.34, 0.62))
	st_m.set_color(Color.WHITE)
	# P6-3 window sill / transom bar for storefront depth
	_add_box_xf(st_m, xf, Vector3(0.0, 3.55, 0.10), Vector3(width * 0.96, 0.10, 0.14))
	# FIX WS-E facade depth: projecting window sill ledge + sign
	# brackets + wall lanterns flanking the shopfront.
	_add_box_xf(st_m, xf, Vector3(0.0, 0.62, 0.20), Vector3(width * 0.94, 0.09, 0.30))
	for bx in [-sign_w * 0.42, sign_w * 0.42]:
		_add_box_xf(st_m, xf, Vector3(bx, 4.52, 0.28), Vector3(0.09, 0.40, 0.24)) # PROF23 wsC brackets follow sign
	for lx in [-width * 0.44, width * 0.44]:
		_add_box_xf(st_m, xf, Vector3(lx, 3.05, 0.24), Vector3(0.16, 0.30, 0.16))

func _append_rooftop_equipment(st_roof: SurfaceTool, st_m: SurfaceTool, pos: Vector3, rot_y: float, has_helipad: bool, has_solar: bool, top_y: float) -> void:
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), pos)

	# 1. Main HVAC Chiller unit
	var chiller_pos := Vector3(-4.0, top_y + 0.9, -3.5)
	_add_box_xf(st_m, xf, chiller_pos, Vector3(4.2, 1.8, 3.2))
	_add_textured_flat_quad_uv(st_roof, xf, chiller_pos + Vector3(0.0, 0.91, 0.0), Vector2(3.8, 2.8), ArchTextureGen.UV_ROOF_CHILLER)

	# 2. Elevator motor penthouse / service bulkhead
	var bulk_pos := Vector3(3.5, top_y + 1.6, 2.5)
	_add_box_xf(st_m, xf, bulk_pos, Vector3(4.8, 3.2, 5.0))
	_add_vertical_wall_quad_uv(st_roof, xf, bulk_pos + Vector3(0.0, 0.0, 2.52), 4.2, 2.6, ArchTextureGen.UV_ROOF_LOUVER)

	# 3. Communications antenna mast
	_add_tapered_cylinder(st_m, xf * (Vector3(bulk_pos.x, top_y + 3.2, bulk_pos.z)), 0.18, 0.04, 6.5, 6, false)

	# 4. Optional Helipad (Financial towers)
	if has_helipad:
		var heli_pos := Vector3(0.0, top_y + 0.08, 0.0)
		_add_textured_flat_quad_uv(st_roof, xf, heli_pos, Vector2(16.0, 16.0), ArchTextureGen.UV_ROOF_HELIPAD)
		_add_box_xf(st_m, xf, heli_pos + Vector3(0.0, 0.20, -8.1), Vector3(16.4, 0.40, 0.3))
		_add_box_xf(st_m, xf, heli_pos + Vector3(0.0, 0.20,  8.1), Vector3(16.4, 0.40, 0.3))
		_add_box_xf(st_m, xf, heli_pos + Vector3(-8.1, 0.20, 0.0), Vector3(0.3, 0.40, 16.4))
		_add_box_xf(st_m, xf, heli_pos + Vector3( 8.1, 0.20, 0.0), Vector3(0.3, 0.40, 16.4))

	# 5. Optional Solar Panel Array
	if has_solar:
		for s in range(3):
			var sol_pos := Vector3(-2.0 + float(s) * 3.5, top_y + 0.6, 3.0)
			_add_textured_flat_quad_uv(st_roof, xf, sol_pos, Vector2(2.8, 1.8), ArchTextureGen.UV_ROOF_SOLAR)
			_add_box_xf(st_m, xf, sol_pos - Vector3(0.0, 0.3, 0.0), Vector3(2.6, 0.6, 0.15))

func _append_wall_ac_units(st_ac: SurfaceTool, st_m: SurfaceTool, pos: Vector3, rot_y: float, floors: int, width: float) -> void:
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), pos)
	for f in range(floors):
		var fy := 6.5 + float(f) * 5.8
		for side in [-1.0, 1.0]:
			var ac_pos := Vector3(side * (width * 0.32), fy, 0.35)
			_add_box_xf(st_m, xf, ac_pos - Vector3(0.0, 0.35, 0.1), Vector3(0.85, 0.10, 0.55))
			_add_vertical_wall_quad_uv(st_ac, xf, ac_pos, 1.1, 0.75, Rect2(0.0, 0.0, 1.0, 1.0))

func _append_glass_balconies(st_glass: SurfaceTool, st_m: SurfaceTool, pos: Vector3, rot_y: float, floors: int, width: float, depth: float) -> void:
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), pos)
	for f in range(floors):
		var fy := 6.0 + float(f) * 6.0
		var bal_pos := Vector3(0.0, fy, depth * 0.5)
		_add_box_xf(st_m, xf, bal_pos, Vector3(width, 0.32, depth))
		_add_vertical_wall_quad_uv(st_glass, xf, bal_pos + Vector3(0.0, 0.65, depth * 0.5), width, 1.0, Rect2(0, 0, 1, 1))
		_add_box_xf(st_m, xf, bal_pos + Vector3(0.0, 1.18, depth * 0.5), Vector3(width, 0.06, 0.06))

## part: 0 = car+bike (compat), 1 = car only (returns rng state),
## 2 = bike only with the rng from part 1. Polish2 item4 staging.
func _populate_static_curbside_vehicles(root: Node3D, cell: CityGridData.CellData, part: int = 0, rng_in: RandomNumberGenerator = null) -> RandomNumberGenerator:
	if cell.feature != CityGridData.RoadFeature.STRAIGHT or cell.district == CityGridData.District.HIGHWAY:
		return rng_in
	if (cell.gx + cell.gz) % 2 != 0:
		return rng_in
	# Skip CoastalDistrictModule reserved cells (gx=4..7, gz=0..1) so we don't duplicate
	if cell.gx >= 4 and cell.gx <= 7 and cell.gz <= 1:
		return rng_in

	var rng := rng_in
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.seed = cell.seed_val ^ 0x5A17

	var car_pool: Array[String]
	var bike_pool: Array[String]
	match cell.district:
		CityGridData.District.FINANCIAL:
			car_pool = ["luxury", "sports", "supercar", "suv"]
			bike_pool = ["sport", "street", "cruiser"]
		CityGridData.District.DOWNTOWN:
			car_pool = ["taxi", "sedan", "economy", "delivery", "luxury"]
			bike_pool = ["street", "scooter", "police_bike"]
		CityGridData.District.INDUSTRIAL:
			car_pool = ["pickup", "delivery", "suv", "economy"]
			bike_pool = ["cruiser", "street", "police_bike"]
		_:
			car_pool = ["economy", "sedan", "suv", "pickup"]
			bike_pool = ["scooter", "cruiser", "sport"]

	var is_ns := (cell.road_mask & (CityGridData.DIR_N | CityGridData.DIR_S)) != 0
	var car_pos := Vector3(6.85, 0.0, -24.0) if is_ns else Vector3(24.0, 0.0, 6.85)
	var car_yaw := 0.0 if is_ns else 90.0
	var bike_pos := Vector3(-6.85, 0.0, 22.0) if is_ns else Vector3(-22.0, 0.0, -6.85)
	var bike_yaw := 180.0 if is_ns else -90.0

	if part != 2:
		var car_cat: String = car_pool[rng.randi_range(0, car_pool.size() - 1)]
		var car_vis := FleetRegistry.build_normalized_vehicle(car_cat, false, rng, true)
		var car_body := StaticBody3D.new()
		car_body.name = "StaticCurbCar_" + car_cat
		car_body.position = car_pos
		car_body.rotation_degrees.y = car_yaw
		car_body.add_to_group("enterable_static_cars")
		car_body.set_meta("car_cat", car_cat)
		car_body.set_meta("car_name", str(FleetRegistry.get_car_spec(car_cat)["name"]))
		var ccol := CollisionShape3D.new()
		var cbs := BoxShape3D.new()
		cbs.size = FleetRegistry.get_car_spec(car_cat)["col"]
		ccol.shape = cbs
		ccol.position = Vector3(0.0, cbs.size.y * 0.5, 0.0)
		car_body.add_child(ccol)
		car_body.add_child(car_vis)
		root.add_child(car_body)

	if part == 1:
		return rng
	var bike_cat: String = bike_pool[rng.randi_range(0, bike_pool.size() - 1)]
	var bike_vis := FleetRegistry.build_normalized_vehicle(bike_cat, true, rng, false)
	var bike_body := StaticBody3D.new()
	bike_body.name = "StaticCurbBike_" + bike_cat
	bike_body.position = bike_pos
	bike_body.rotation_degrees.y = bike_yaw
	var bcol := CollisionShape3D.new()
	var bbs := BoxShape3D.new()
	bbs.size = Vector3(0.85, 1.15, 2.2)
	bcol.shape = bbs
	bcol.position = Vector3(0.0, 0.58, 0.0)
	bike_body.add_child(bcol)
	bike_body.add_child(bike_vis)
	root.add_child(bike_body)
	return rng
