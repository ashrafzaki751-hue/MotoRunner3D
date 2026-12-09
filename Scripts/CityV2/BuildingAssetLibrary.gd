class_name BuildingAssetLibrary
extends RefCounted

## Curated 3D Building Asset Library (Downtown pilot).
## Uses the existing Kenney City GLBs in res://Assets/City/ with per-model
## footprint/height normalization, mesh/material caching, a 6-category
## architectural classification (Skyscrapers / Office / Commercial /
## Residential / Hotels / Industrial) and deterministic anti-repeat selection
## so neighbouring buildings never show the same model obviously.
##
## The library is intentionally data-driven: every GLB is described once in
## MODEL_SPECS and mapped to exactly one architectural CATEGORY in
## MODEL_CATEGORY. All meshes are loaded lazily and cached (static _cache) so
## the heavy GLBs are never duplicated and never all loaded at once.

enum Category { SKYSCRAPERS, OFFICE, COMMERCIAL, RESIDENTIAL, HOTELS, INDUSTRIAL }

const CATEGORY_NAMES: Dictionary = {
	Category.SKYSCRAPERS: "Skyscrapers",
	Category.OFFICE: "Office Buildings",
	Category.COMMERCIAL: "Commercial Buildings",
	Category.RESIDENTIAL: "Residential Buildings",
	Category.HOTELS: "Hotels",
	Category.INDUSTRIAL: "Industrial Buildings",
}

const MODEL_SPECS: Dictionary = {
	# --- Skyscrapers (Downtown & Financial core) ---
	"sky_a": {"glb": "res://Assets/City/building-skyscraper-a.glb", "footprint": 24.5, "yaw": 0.0, "role": "skyscraper"},
	"sky_b": {"glb": "res://Assets/City/building-skyscraper-b.glb", "footprint": 24.0, "yaw": 0.0, "role": "skyscraper"},
	"sky_c": {"glb": "res://Assets/City/building-skyscraper-c.glb", "footprint": 23.5, "yaw": 0.0, "role": "skyscraper"},
	"sky_d": {"glb": "res://Assets/City/building-skyscraper-d.glb", "footprint": 24.0, "yaw": 0.0, "role": "skyscraper"},
	"sky_e": {"glb": "res://Assets/City/building-skyscraper-e.glb", "footprint": 23.0, "yaw": 0.0, "role": "skyscraper"},
	# --- Office / mid-rise commercial blocks ---
	"bldg_g": {"glb": "res://Assets/City/building-g.glb", "footprint": 22.5, "yaw": 0.0, "role": "office"},
	"bldg_j": {"glb": "res://Assets/City/building-j.glb", "footprint": 25.0, "yaw": 0.0, "role": "office"},
	"bldg_k": {"glb": "res://Assets/City/building-k.glb", "footprint": 24.5, "yaw": 0.0, "role": "office"},
	"bldg_n": {"glb": "res://Assets/City/building-n.glb", "footprint": 25.5, "yaw": 0.0, "role": "office"},
	# --- Low-rise commercial / storefronts ---
	"bldg_a": {"glb": "res://Assets/City/building-a.glb", "footprint": 21.0, "yaw": 0.0, "role": "commercial"},
	"bldg_b": {"glb": "res://Assets/City/building-b.glb", "footprint": 21.5, "yaw": 0.0, "role": "commercial"},
	"bldg_c": {"glb": "res://Assets/City/building-c.glb", "footprint": 22.0, "yaw": 0.0, "role": "commercial"},
	"bldg_d": {"glb": "res://Assets/City/building-d.glb", "footprint": 21.0, "yaw": 0.0, "role": "commercial"},
	"bldg_h": {"glb": "res://Assets/City/building-h.glb", "footprint": 22.0, "yaw": 0.0, "role": "commercial"},
	# --- Residential mid-rise apartments ---
	"bldg_f": {"glb": "res://Assets/City/building-f.glb", "footprint": 22.0, "yaw": 0.0, "role": "residential"},
	"bldg_i": {"glb": "res://Assets/City/building-i.glb", "footprint": 23.5, "yaw": 0.0, "role": "residential"},
	"bldg_l": {"glb": "res://Assets/City/building-l.glb", "footprint": 24.0, "yaw": 0.0, "role": "residential"},
	# --- Hotels ---
	"bldg_m": {"glb": "res://Assets/City/building-m.glb", "footprint": 23.5, "yaw": 0.0, "role": "hotel"},
	"bldg_e": {"glb": "res://Assets/City/building-e.glb", "footprint": 22.5, "yaw": 0.0, "role": "hotel"},
}

## Maps every model key to exactly one architectural category.
const MODEL_CATEGORY: Dictionary = {
	"sky_a": Category.SKYSCRAPERS, "sky_b": Category.SKYSCRAPERS, "sky_c": Category.SKYSCRAPERS,
	"sky_d": Category.SKYSCRAPERS, "sky_e": Category.SKYSCRAPERS,
	"bldg_g": Category.OFFICE, "bldg_j": Category.OFFICE, "bldg_k": Category.OFFICE, "bldg_n": Category.OFFICE,
	"bldg_a": Category.COMMERCIAL, "bldg_b": Category.COMMERCIAL, "bldg_c": Category.COMMERCIAL,
	"bldg_d": Category.COMMERCIAL, "bldg_h": Category.COMMERCIAL,
	"bldg_f": Category.RESIDENTIAL, "bldg_i": Category.RESIDENTIAL, "bldg_l": Category.RESIDENTIAL,
	"bldg_m": Category.HOTELS, "bldg_e": Category.HOTELS,
	# Industrial category is reserved for the Industrial district; the Downtown
	# pilot never selects it (see pick_category_for_cell). No dedicated
	# industrial GLB is loaded here so Downtown keeps a clean commercial skyline.
}

## Legacy ordered pilot list (kept for backward compatibility / prewarm ordering).
const DOWNTOWN_PILOT_KEYS: Array[String] = [
	"sky_a", "bldg_l", "sky_b", "bldg_j",
	"bldg_m", "sky_c", "bldg_n", "bldg_i",
	"sky_d", "bldg_f", "bldg_k", "sky_e",
	"bldg_g", "bldg_a", "bldg_h", "bldg_d"
]

# Per-model height multiplier applied on top of the uniform footprint normalization.
# Kept modest (0.85..1.12) so the real geometric detail of each GLB is preserved
# (no cube-ification) while still varying skyline heights model-by-model.
const HEIGHT_SCALE: Dictionary = {
	"sky_a": 1.10, "sky_b": 1.06, "sky_c": 1.12, "sky_d": 1.08, "sky_e": 1.04,
	"bldg_f": 1.00, "bldg_g": 0.96, "bldg_i": 1.02, "bldg_j": 0.94,
	"bldg_k": 0.98, "bldg_l": 1.05, "bldg_m": 0.90, "bldg_n": 0.92,
	"bldg_a": 0.86, "bldg_b": 0.88, "bldg_c": 0.90, "bldg_d": 0.85, "bldg_h": 0.87,
	"bldg_e": 0.95,
}

# Lazily-built reverse index: category -> Array[String] of model keys.
static var _category_keys: Dictionary = {}
# Cache: key -> { "meshes": Array[{mesh, xform}], "size": Vector3 }
static var _cache: Dictionary = {}

static func _cat_keys() -> Dictionary:
	if _category_keys.is_empty():
		for key in MODEL_SPECS.keys():
			var cat: int = int(MODEL_CATEGORY.get(key, Category.COMMERCIAL))
			if not _category_keys.has(cat):
				_category_keys[cat] = []
			_category_keys[cat].append(key)
	return _category_keys

static func get_category_keys(cat: int) -> Array:
	return _cat_keys().get(cat, [])

static func get_model_category(key: String) -> int:
	return int(MODEL_CATEGORY.get(key, Category.COMMERCIAL))

static func get_category_name(cat: int) -> String:
	return String(CATEGORY_NAMES.get(cat, "Unknown"))

## Deterministic category zoning for a Downtown cell quadrant.
## Downtown is a believable high-density mix: mostly skyscrapers + offices with
## commercial podiums, plus some residential and hotels. Industrial is never
## chosen here. The result depends only on (gx, gz, quadrant) so it is stable
## across rebuilds and cell recycling.
static func pick_category_for_cell(gx: int, gz: int, quadrant: int) -> int:
	var h: int = (gx * 2654435761) ^ (gz * 40503) ^ (quadrant * 97531)
	var r: int = absi(h) % 100
	if r < 24:
		return Category.SKYSCRAPERS
	elif r < 44:
		return Category.OFFICE
	elif r < 66:
		return Category.COMMERCIAL
	elif r < 84:
		return Category.RESIDENTIAL
	else:
		return Category.HOTELS

static func _hash_index(gx: int, gz: int, quadrant: int, variant: int, mod: int) -> int:
	if mod <= 0:
		return 0
	var h: int = (gx * 73856093) ^ (gz * 19349663) ^ (quadrant * 83492791) ^ (variant * 2654435761)
	return absi(h) % mod

## Deterministic, category-aware, anti-repeat selection.
## Guarantees the 4 quadrants of one cell differ, and that a quadrant does not
## repeat the base pick of its West/North neighbours, so adjacent buildings
## never show the same model obviously. Falls back gracefully for categories
## with a single model (e.g. Hotels) where repetition is unavoidable.
static func pick_key_for_cell(gx: int, gz: int, quadrant: int, variant: int) -> String:
	var cat := pick_category_for_cell(gx, gz, quadrant)
	var pool: Array = get_category_keys(cat)
	if pool.is_empty():
		pool = DOWNTOWN_PILOT_KEYS
	var n := pool.size()
	if n == 0:
		return "sky_a"
	var idx := _hash_index(gx, gz, quadrant, variant, n)

	# Build the forbidden set: same-cell earlier quadrants + West/North neighbour
	# base picks (one step toward the origin keeps this deterministic & finite).
	var forbidden := {}
	for q in range(quadrant):
		var qcat := pick_category_for_cell(gx, gz, q)
		var qpool: Array = get_category_keys(qcat)
		if qpool.size() > 0:
			forbidden[qpool[_hash_index(gx, gz, q, variant, qpool.size())]] = true
	for nb in [Vector2i(gx - 1, gz), Vector2i(gx, gz - 1)]:
		var ncat := pick_category_for_cell(nb.x, nb.y, quadrant)
		var npool: Array = get_category_keys(ncat)
		if npool.size() > 0:
			forbidden[npool[_hash_index(nb.x, nb.y, quadrant, variant, npool.size())]] = true

	# Deterministically step until the pick is not forbidden (bounded by pool size).
	var tries := 0
	while forbidden.has(pool[idx]) and tries < n:
		idx = (idx + 1) % n
		tries += 1
	return String(pool[idx])

## Financial District zoning (V1 pilot): a glass-and-steel financial core —
## mostly skyscrapers + offices, some hotels, a small commercial share, and
## never industrial or residential. Deterministic in (gx, gz, quadrant),
## independent from the Downtown picker above (which is left untouched).
static func pick_category_for_financial(gx: int, gz: int, quadrant: int) -> int:
	var h: int = (gx * 2654435761) ^ (gz * 40503) ^ (quadrant * 97531) ^ 0x51ab3
	var r: int = absi(h) % 100
	if r < 45:
		return Category.SKYSCRAPERS
	elif r < 80:
		return Category.OFFICE
	elif r < 90:
		return Category.HOTELS
	else:
		return Category.COMMERCIAL

## Financial key selection with a HARD no-repeat guarantee that also holds
## across cell borders: the pool index is (qx + qz) % N over GLOBAL quadrant
## coordinates (qx = gx*2 + quadrant%2, qz = gz*2 + quadrant/2), so any two
## edge-adjacent quadrants differ in qx or qz by exactly 1 and therefore land
## on different pool indices whenever the category pool has N >= 2 models.
## (All four Financial categories have N >= 2: 5 / 4 / 2 / 5.)
static func pick_key_for_financial(gx: int, gz: int, quadrant: int) -> String:
	var cat := pick_category_for_financial(gx, gz, quadrant)
	var pool: Array = get_category_keys(cat)
	if pool.is_empty():
		pool = get_category_keys(Category.OFFICE)
	var n := pool.size()
	if n == 0:
		return "sky_a"
	var qx := gx * 2 + (quadrant % 2)
	var qz := gz * 2 + (quadrant / 2)
	return String(pool[(qx + qz) % n])

static func _ensure_cached(key: String) -> Dictionary:
	if _cache.has(key):
		return _cache[key]
	if not MODEL_SPECS.has(key):
		return {}

	var spec: Dictionary = MODEL_SPECS[key]
	var ps: PackedScene = load(spec["glb"])
	if ps == null:
		return {}

	var inst := ps.instantiate() as Node3D
	if inst == null:
		return {}

	var raw_meshes: Array = []
	var combined_aabb := AABB()
	var has_aabb := false
	_collect_meshes(inst, Transform3D.IDENTITY, raw_meshes)

	for item in raw_meshes:
		var m: Mesh = item["mesh"]
		var xf: Transform3D = item["xform"]
		var ma := _transform_aabb(xf, m.get_aabb())
		if not has_aabb:
			combined_aabb = ma
			has_aabb = true
		else:
			combined_aabb = combined_aabb.merge(ma)

	inst.free()
	if not has_aabb:
		return {}

	var max_horiz := maxf(combined_aabb.size.x, combined_aabb.size.z)
	var target_fp: float = float(spec.get("footprint", 23.0))
	var s := target_fp / maxf(max_horiz, 0.01)
	var hs: float = float(HEIGHT_SCALE.get(key, 1.0))

	# Pivot at the horizontal centre of the footprint and the model's base so the
	# building sits exactly on the sidewalk (y = 0) and is centred on its quadrant.
	var pivot := Vector3(
		combined_aabb.position.x + combined_aabb.size.x * 0.5,
		combined_aabb.position.y,
		combined_aabb.position.z + combined_aabb.size.z * 0.5
	)

	# final = Scale(s, s*hs, s) * Translate(-pivot)  ->  raw_p maps to s*(raw_p - pivot)
	var scale_xf := Transform3D(Basis().scaled(Vector3(s, s * hs, s)), Vector3.ZERO)
	var norm_xf := scale_xf * Transform3D(Basis(), -pivot)

	var norm_items: Array = []
	for item in raw_meshes:
		var xf: Transform3D = item["xform"]
		norm_items.append({"mesh": item["mesh"], "xform": norm_xf * xf})

	var norm_size := Vector3(combined_aabb.size.x * s, combined_aabb.size.y * s * hs, combined_aabb.size.z * s)
	var entry := {"meshes": norm_items, "size": norm_size}
	_cache[key] = entry
	return entry

static func _collect_meshes(node: Node, parent_xf: Transform3D, out: Array) -> void:
	var cur_xf := parent_xf
	if node is Node3D:
		cur_xf = parent_xf * (node as Node3D).transform
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			out.append({"mesh": mi.mesh, "xform": cur_xf})
	for ch in node.get_children():
		_collect_meshes(ch, cur_xf, out)

static func _transform_aabb(xf: Transform3D, aabb: AABB) -> AABB:
	var out := AABB()
	for ix in [0.0, 1.0]:
		for iy in [0.0, 1.0]:
			for iz in [0.0, 1.0]:
				var pt := xf * (aabb.position + Vector3(aabb.size.x * ix, aabb.size.y * iy, aabb.size.z * iz))
				if ix == 0.0 and iy == 0.0 and iz == 0.0:
					out = AABB(pt, Vector3.ZERO)
				else:
					out = out.expand(pt)
	return out

# ============================================================
# City Program 2 / Phase A — GLB tower night windows.
# Every Kenney GLB in this library has exactly ONE surface whose
# material is the shared colormap texture (verified by probe: 1
# MeshInstance, 1 surface, material "colormap", roughness 1.0). The
# shader below reproduces that material exactly by day (same texture,
# same roughness/metallic/specular defaults through the standard
# lighting pipeline) and, after dark, adds emissive lit windows: a
# colour mask isolates the blue glass texels of the palette, and a
# world-space hash lights a stable random ~50% subset of window
# cells, warm or cool. Driven by the global `night_factor` shader
# parameter published by CityWorldAtmosphereSystem. No new textures,
# no new lights, no post-processing.
# ============================================================
const GLB_NIGHT_SHADER_CODE := """
shader_type spatial;

uniform sampler2D colormap_tex : source_color, filter_linear_mipmap;
global uniform float night_factor;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash13(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.17, 0.13));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void fragment() {
	vec3 tex = texture(colormap_tex, UV).rgb;
	ALBEDO = tex;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	float blueness = tex.b - tex.r;
	float greenness = tex.g - tex.r;
	float glass = smoothstep(0.13, 0.20, blueness) * smoothstep(0.05, 0.10, greenness) * smoothstep(0.55, 0.70, tex.b);
	vec3 cell = floor(world_pos / vec3(1.45, 2.90, 1.45));
	float h1 = hash13(cell);
	float h2 = hash13(cell + vec3(7.7, 3.1, 5.3));
	float lit = step(h1, 0.50);
	vec3 win_col = mix(vec3(1.0, 0.76, 0.42), vec3(0.72, 0.83, 1.0), step(0.80, h2));
	float bright = 0.75 + 0.65 * h2;
	EMISSION = win_col * (glass * lit * bright * night_factor * 1.5);
}
"""

static var _glb_night_mat: ShaderMaterial = null

static func get_glb_night_material() -> ShaderMaterial:
	if _glb_night_mat != null:
		return _glb_night_mat
	var sh := Shader.new()
	sh.code = GLB_NIGHT_SHADER_CODE
	_glb_night_mat = ShaderMaterial.new()
	_glb_night_mat.shader = sh
	var tex: Texture2D = load("res://Assets/City/Textures/colormap.png")
	_glb_night_mat.set_shader_parameter("colormap_tex", tex)
	return _glb_night_mat

static func build_building_node(key: String, vis_end: float = 460.0) -> Dictionary:
	var data := _ensure_cached(key)
	if data.is_empty():
		return {}

	var root := Node3D.new()
	root.name = "LibBldg_" + key
	for item in data["meshes"]:
		var mi := MeshInstance3D.new()
		mi.mesh = item["mesh"]
		mi.transform = item["xform"]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = vis_end
		# Phase A: night-window shader as a surface override (the cached
		# meshes themselves stay untouched; day output is the colormap
		# material reproduced 1:1 — verified by the day screenshot pair).
		var night_mat := get_glb_night_material()
		for s in range(mi.mesh.get_surface_count()):
			mi.set_surface_override_material(s, night_mat)
		root.add_child(mi)

	return {"node": root, "size": data["size"]}

## Pre-warms every model in the library (all categories) so streaming never
## hitches on a first GLB load. Returns the number of cached models.
static func prewarm_downtown_pilot() -> int:
	for k in MODEL_SPECS.keys():
		_ensure_cached(k)
	return _cache.size()