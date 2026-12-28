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

enum Category { SKYSCRAPERS, OFFICE, COMMERCIAL, RESIDENTIAL, HOTELS, INDUSTRIAL, HOUSES }

const CATEGORY_NAMES: Dictionary = {
	Category.SKYSCRAPERS: "Skyscrapers",
	Category.OFFICE: "Office Buildings",
	Category.COMMERCIAL: "Commercial Buildings",
	Category.RESIDENTIAL: "Residential Buildings",
	Category.HOTELS: "Hotels",
	Category.INDUSTRIAL: "Industrial Buildings",
	Category.HOUSES: "Suburban Houses",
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
	# --- Program 8 B1: Kenney City Kit (Suburban) CC0 houses a-u ---
	"house_a": {"glb": "res://Assets/CityKitSuburban/building-type-a.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	"house_b": {"glb": "res://Assets/CityKitSuburban/building-type-b.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	"house_c": {"glb": "res://Assets/CityKitSuburban/building-type-c.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	"house_d": {"glb": "res://Assets/CityKitSuburban/building-type-d.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	"house_e": {"glb": "res://Assets/CityKitSuburban/building-type-e.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	"house_f": {"glb": "res://Assets/CityKitSuburban/building-type-f.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	"house_g": {"glb": "res://Assets/CityKitSuburban/building-type-g.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	"house_h": {"glb": "res://Assets/CityKitSuburban/building-type-h.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	"house_i": {"glb": "res://Assets/CityKitSuburban/building-type-i.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	"house_j": {"glb": "res://Assets/CityKitSuburban/building-type-j.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	"house_k": {"glb": "res://Assets/CityKitSuburban/building-type-k.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	"house_l": {"glb": "res://Assets/CityKitSuburban/building-type-l.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	"house_m": {"glb": "res://Assets/CityKitSuburban/building-type-m.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	"house_n": {"glb": "res://Assets/CityKitSuburban/building-type-n.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	"house_o": {"glb": "res://Assets/CityKitSuburban/building-type-o.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	"house_p": {"glb": "res://Assets/CityKitSuburban/building-type-p.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	"house_q": {"glb": "res://Assets/CityKitSuburban/building-type-q.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	"house_r": {"glb": "res://Assets/CityKitSuburban/building-type-r.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	"house_s": {"glb": "res://Assets/CityKitSuburban/building-type-s.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	"house_t": {"glb": "res://Assets/CityKitSuburban/building-type-t.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	"house_u": {"glb": "res://Assets/CityKitSuburban/building-type-u.glb", "footprint": 19.5, "yaw": 0.0, "role": "house", "kit": 1, "hscale": 1.12},
	# --- Program 8 B1: Kenney City Kit (Industrial) CC0 warehouses a-t + landmarks ---
	"ind_a": {"glb": "res://Assets/CityKitIndustrial/building-a.glb", "footprint": 29.0, "yaw": 0.0, "role": "warehouse", "kit": 2, "hscale": 0.58},
	"ind_b": {"glb": "res://Assets/CityKitIndustrial/building-b.glb", "footprint": 29.0, "yaw": 0.0, "role": "warehouse", "kit": 2, "hscale": 0.58},
	"ind_c": {"glb": "res://Assets/CityKitIndustrial/building-c.glb", "footprint": 29.0, "yaw": 0.0, "role": "warehouse", "kit": 2, "hscale": 0.58},
	"ind_d": {"glb": "res://Assets/CityKitIndustrial/building-d.glb", "footprint": 29.0, "yaw": 0.0, "role": "warehouse", "kit": 2, "hscale": 0.58},
	"ind_e": {"glb": "res://Assets/CityKitIndustrial/building-e.glb", "footprint": 29.0, "yaw": 0.0, "role": "warehouse", "kit": 2, "hscale": 0.58},
	"ind_f": {"glb": "res://Assets/CityKitIndustrial/building-f.glb", "footprint": 29.0, "yaw": 0.0, "role": "warehouse", "kit": 2, "hscale": 0.58},
	"ind_g": {"glb": "res://Assets/CityKitIndustrial/building-g.glb", "footprint": 29.0, "yaw": 0.0, "role": "warehouse", "kit": 2, "hscale": 0.58},
	"ind_h": {"glb": "res://Assets/CityKitIndustrial/building-h.glb", "footprint": 29.0, "yaw": 0.0, "role": "warehouse", "kit": 2, "hscale": 0.58},
	"ind_i": {"glb": "res://Assets/CityKitIndustrial/building-i.glb", "footprint": 29.0, "yaw": 0.0, "role": "warehouse", "kit": 2, "hscale": 0.58},
	"ind_j": {"glb": "res://Assets/CityKitIndustrial/building-j.glb", "footprint": 29.0, "yaw": 0.0, "role": "warehouse", "kit": 2, "hscale": 0.58},
	"ind_k": {"glb": "res://Assets/CityKitIndustrial/building-k.glb", "footprint": 29.0, "yaw": 0.0, "role": "warehouse", "kit": 2, "hscale": 0.58},
	"ind_l": {"glb": "res://Assets/CityKitIndustrial/building-l.glb", "footprint": 29.0, "yaw": 0.0, "role": "warehouse", "kit": 2, "hscale": 0.58},
	"ind_m": {"glb": "res://Assets/CityKitIndustrial/building-m.glb", "footprint": 29.0, "yaw": 0.0, "role": "warehouse", "kit": 2, "hscale": 0.58},
	"ind_n": {"glb": "res://Assets/CityKitIndustrial/building-n.glb", "footprint": 29.0, "yaw": 0.0, "role": "warehouse", "kit": 2, "hscale": 0.58},
	"ind_o": {"glb": "res://Assets/CityKitIndustrial/building-o.glb", "footprint": 29.0, "yaw": 0.0, "role": "warehouse", "kit": 2, "hscale": 0.58},
	"ind_p": {"glb": "res://Assets/CityKitIndustrial/building-p.glb", "footprint": 29.0, "yaw": 0.0, "role": "warehouse", "kit": 2, "hscale": 0.58},
	"ind_q": {"glb": "res://Assets/CityKitIndustrial/building-q.glb", "footprint": 29.0, "yaw": 0.0, "role": "warehouse", "kit": 2, "hscale": 0.58},
	"ind_r": {"glb": "res://Assets/CityKitIndustrial/building-r.glb", "footprint": 29.0, "yaw": 0.0, "role": "warehouse", "kit": 2, "hscale": 0.58},
	"ind_s": {"glb": "res://Assets/CityKitIndustrial/building-s.glb", "footprint": 29.0, "yaw": 0.0, "role": "warehouse", "kit": 2, "hscale": 0.58},
	"ind_t": {"glb": "res://Assets/CityKitIndustrial/building-t.glb", "footprint": 29.0, "yaw": 0.0, "role": "warehouse", "kit": 2, "hscale": 0.58},
	"ind_chimney": {"glb": "res://Assets/CityKitIndustrial/chimney-large.glb", "footprint": 7.0, "yaw": 0.0, "role": "landmark", "kit": 2, "hscale": 1.6},
	"ind_watertower": {"glb": "res://Assets/CityKitIndustrial/water-tower.glb", "footprint": 9.0, "yaw": 0.0, "role": "landmark", "kit": 2, "hscale": 1.25},
	"ind_tank": {"glb": "res://Assets/CityKitIndustrial/detail-tank-large.glb", "footprint": 13.0, "yaw": 0.0, "role": "landmark", "kit": 2, "hscale": 1.1},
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
	"house_a": Category.HOUSES,
	"house_b": Category.HOUSES,
	"house_c": Category.HOUSES,
	"house_d": Category.HOUSES,
	"house_e": Category.HOUSES,
	"house_f": Category.HOUSES,
	"house_g": Category.HOUSES,
	"house_h": Category.HOUSES,
	"house_i": Category.HOUSES,
	"house_j": Category.HOUSES,
	"house_k": Category.HOUSES,
	"house_l": Category.HOUSES,
	"house_m": Category.HOUSES,
	"house_n": Category.HOUSES,
	"house_o": Category.HOUSES,
	"house_p": Category.HOUSES,
	"house_q": Category.HOUSES,
	"house_r": Category.HOUSES,
	"house_s": Category.HOUSES,
	"house_t": Category.HOUSES,
	"house_u": Category.HOUSES,
	"ind_a": Category.INDUSTRIAL,
	"ind_b": Category.INDUSTRIAL,
	"ind_c": Category.INDUSTRIAL,
	"ind_d": Category.INDUSTRIAL,
	"ind_e": Category.INDUSTRIAL,
	"ind_f": Category.INDUSTRIAL,
	"ind_g": Category.INDUSTRIAL,
	"ind_h": Category.INDUSTRIAL,
	"ind_i": Category.INDUSTRIAL,
	"ind_j": Category.INDUSTRIAL,
	"ind_k": Category.INDUSTRIAL,
	"ind_l": Category.INDUSTRIAL,
	"ind_m": Category.INDUSTRIAL,
	"ind_n": Category.INDUSTRIAL,
	"ind_o": Category.INDUSTRIAL,
	"ind_p": Category.INDUSTRIAL,
	"ind_q": Category.INDUSTRIAL,
	"ind_r": Category.INDUSTRIAL,
	"ind_s": Category.INDUSTRIAL,
	"ind_t": Category.INDUSTRIAL,
	"ind_chimney": Category.INDUSTRIAL, "ind_watertower": Category.INDUSTRIAL, "ind_tank": Category.INDUSTRIAL,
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
# Phase 1 WS-A: LRU-bounded. Unbounded, every district ever visited
# kept its models resident for the session (19 at spawn -> 54 after
# a 4-region tour). Live cells hold their own mesh refs, so evicting
# the cache entry changes no visuals; a revisited model re-loads.
const MAX_CACHED_MODELS: int = 20  # Phase 4 integration (WS-C follow-up): 26->20; spawn working set 19
static var _cache: Dictionary = {}
static var _cache_order: Array[String] = []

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
		_cache_order.erase(key)
		_cache_order.append(key)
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
	var hs: float = float(spec.get("hscale", HEIGHT_SCALE.get(key, 1.0)))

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
	while _cache_order.size() >= MAX_CACHED_MODELS:
		_cache.erase(_cache_order.pop_front())
	_cache[key] = entry
	_cache_order.append(key)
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
uniform sampler2D detail_tex : source_color, filter_linear_mipmap, repeat_enable; // P13 photographic wall grain
uniform sampler2D roof_tex : source_color, filter_linear_mipmap, repeat_enable; // P4-A Poly Haven CC0 roof tiles
global uniform float night_factor;
// Program 7 item 5: per-building palette (instance uniforms, one shared
// material => zero new draw calls). Defaults = neutral blue-grey tower.
instance uniform vec4 wall_color : source_color = vec4(0.62, 0.68, 0.74, 1.0);
instance uniform vec4 glass_color : source_color = vec4(0.30, 0.48, 0.66, 1.0);
instance uniform vec4 accent_color : source_color = vec4(0.16, 0.34, 0.52, 1.0);
instance uniform float win_density = 1.0;
instance uniform float palette_mode = 0.0; // P8-B1 0 commercial, 1 suburban, 2 industrial
instance uniform float win_scale = 1.0; // P9-WS3 facade window rhythm
instance uniform vec4 roof_color : source_color = vec4(1.0, 1.0, 1.0, 1.0); // P4-A per-building roof tint

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash13(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.17, 0.13));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void fragment() {
	vec3 tex = texture(colormap_tex, UV).rgb;
	float lum = dot(tex, vec3(0.299, 0.587, 0.114));
	// --- Kenney palette classification (measured colormap entries) ---
	// Peach/cream/orange wall family: the "all similar peach slabs".
	float peach = smoothstep(0.55, 0.75, tex.r) * smoothstep(0.02, 0.10, tex.r - tex.b)
		* smoothstep(0.30, 0.45, tex.g);
	// Saturated orange/red trim + awnings.
	float hot = smoothstep(0.70, 0.85, tex.r) * smoothstep(0.25, 0.45, tex.r - tex.g);
	// Blue glass family.
	float blueness = tex.b - tex.r;
	float greenness = tex.g - tex.r;
	float glass_tex = smoothstep(0.10, 0.18, blueness) * smoothstep(0.03, 0.08, greenness)
		* smoothstep(0.45, 0.62, tex.b);
	// Purple/pink/green palette entries -> muted accent.
	float exotic = clamp(smoothstep(0.25, 0.45, tex.b - tex.g) * smoothstep(0.45, 0.65, tex.r)
		+ smoothstep(0.30, 0.50, tex.g - tex.r) * smoothstep(0.55, 0.75, tex.g), 0.0, 1.0)
		* (1.0 - glass_tex);

	vec3 albedo = tex;
	// Neutralise remaining grey-blue trim slightly (kills blue wash).
	albedo = mix(albedo, vec3(lum) * vec3(0.96, 0.99, 1.05), 0.06 * (1.0 - peach) * (1.0 - glass_tex)); // COLOR grey-mix removed
	// Wall: palette colour carrying the texel's own light/shade steps.
	float wall_shade = clamp(lum / 0.80, 0.50, 1.08);
	albedo = mix(albedo, wall_color.rgb * wall_shade, peach);
	// Accent trim / exotic entries. P8-B1: suburban houses keep their
	// coloured roofs (hot/exotic mostly untouched); industrial mutes
	// saturated entries toward grey-accent so warehouses read as plant.
	float accent_mix = max(hot, exotic * 0.85);
	if (palette_mode > 0.5 && palette_mode < 1.5) {
		accent_mix = exotic * 0.25;
	} else if (palette_mode > 1.5) {
		accent_mix = max(hot * 0.85, exotic * 0.9);
	}
	albedo = mix(albedo, accent_color.rgb * clamp(lum / 0.45, 0.6, 1.3), accent_mix);
	if (palette_mode > 1.5) {
		albedo = mix(albedo, vec3(lum) * vec3(0.98, 1.0, 1.04), 0.05 * (1.0 - peach) * (1.0 - glass_tex)); // COLOR
	}
	// Modelled glass: palette glass with sky-bright top texels kept bright.
	float glass_shade = clamp(lum / 0.52, 0.50, 1.22); // P4-A no neon-blue glass
	albedo = mix(albedo, glass_color.rgb * glass_shade, glass_tex);

	// --- Procedural windows on EVERY wall face (blank-slab killer) ---
	// World-space grid on vertical wall texels above the ground floor;
	// modelled blue windows (glass_tex) and trim are left untouched.
	float vertical = 1.0 - smoothstep(0.25, 0.55, abs(world_normal.y));
	float wall_mask = peach * vertical * smoothstep(3.6, 4.6, world_pos.y) * win_density;
	vec3 tangent = normalize(cross(vec3(0.0, 1.0, 0.0), world_normal) + vec3(0.0001));
	float u = dot(world_pos, tangent);
	vec2 cell_sz = vec2(2.05, 3.05) * win_scale; // P9-WS3
	vec2 cell_id = floor(vec2(u, world_pos.y) / cell_sz);
	vec2 f = fract(vec2(u, world_pos.y) / cell_sz);
	float win = step(0.24, f.x) * step(f.x, 0.76) * step(0.30, f.y) * step(f.y, 0.84);
	float frame = step(0.19, f.x) * step(f.x, 0.81) * step(0.25, f.y) * step(f.y, 0.89) - win;
	float wh = hash13(vec3(cell_id, floor(dot(world_pos, world_normal) * 0.37)));
	vec3 win_col = glass_color.rgb * (0.40 + 0.60 * wh) + vec3(0.07, 0.09, 0.11) * f.y; // P4-A deeper glass
	// A few windows read as warm interiors / blinds by day.
	win_col = mix(win_col, vec3(0.62, 0.55, 0.44), step(0.86, wh) * 0.7);
	albedo = mix(albedo, win_col, win * wall_mask);
	albedo = mix(albedo, wall_color.rgb * 0.42, clamp(frame, 0.0, 1.0) * wall_mask);
	// P4-A window depth: mullion cross, lit sill, lintel shadow line.
	float mull = win * max(1.0 - smoothstep(0.0, 0.035, abs(f.x - 0.5)), 1.0 - smoothstep(0.0, 0.03, abs(f.y - 0.57)));
	albedo = mix(albedo, wall_color.rgb * 0.30, mull * wall_mask);
	float sill = step(0.24, f.x) * step(f.x, 0.76) * step(0.255, f.y) * step(f.y, 0.30);
	albedo = mix(albedo, wall_color.rgb * 1.12, sill * wall_mask);
	float lintel = step(0.24, f.x) * step(f.x, 0.76) * step(0.84, f.y) * step(f.y, 0.885);
	albedo *= 1.0 - lintel * wall_mask * 0.28;
	// Floor slab shadow line under each storey.
	float slab = (1.0 - smoothstep(0.0, 0.07, f.y)) * wall_mask;
	albedo *= 1.0 - slab * 0.22;
	// Contact AO at the base + gentle vertical gradient (grounding).
	albedo *= mix(0.72, 1.0, smoothstep(0.0, 2.2, world_pos.y));
	albedo *= 0.96 + 0.07 * smoothstep(0.0, 42.0, world_pos.y);

	// P13 photographic detail: world-space triplanar grain on walls so
	// Kenney slabs stop reading as flat cartoon colour; panel seams and
	// rain grime under windows; fresnel sky reflection on glass.
	vec3 an = abs(world_normal);
	vec2 duv = an.x > an.z ? world_pos.zy : world_pos.xy;
	if (an.y > max(an.x, an.z)) { duv = world_pos.xz; }
	float grain = texture(detail_tex, duv * 0.16).r;
	float grain2 = texture(detail_tex, duv * 0.035 + 0.37).r;
	float wall_all = clamp(peach + (1.0 - glass_tex) * 0.35, 0.0, 1.0);
	albedo *= mix(1.0, (0.76 + grain * 0.34) * (0.90 + grain2 * 0.16), wall_all * (1.0 - win * wall_mask));
	float seam_v = 1.0 - smoothstep(0.0, 0.045, abs(fract(u / 3.1) - 0.5) * 3.1 - 1.50);
	albedo *= 1.0 - seam_v * wall_mask * 0.10;
	float grime = smoothstep(0.86, 1.0, f.y) * step(0.30, f.x) * step(f.x, 0.70);
	albedo *= 1.0 - grime * wall_mask * (0.10 + 0.14 * wh);
	float glass_all2 = max(glass_tex, win * wall_mask);
	float fres = pow(1.0 - clamp(dot(normalize(world_normal), VIEW), 0.0, 1.0), 3.0);
	albedo += vec3(0.42, 0.52, 0.62) * fres * glass_all2 * 0.22;
	// P4-A stone plinth at street level (vertical wall faces only).
	float plinth = peach * vertical * (1.0 - smoothstep(0.9, 1.25, world_pos.y));
	albedo = mix(albedo, vec3(0.30, 0.29, 0.27) * (0.8 + grain * 0.4), plinth * 0.85);
	// P4-A ROOFS. Suburban kit: saturated sloped faces (the mint/teal
	// Kenney roofs) become photographic clay tiles (Poly Haven CC0),
	// tinted per building. Commercial/industrial flat tops become
	// dark gravel membrane with seams; industrial slopes standing-seam.
	float sat = max(tex.r, max(tex.g, tex.b)) - min(tex.r, min(tex.g, tex.b));
	float roof_mask = 0.0;
	if (palette_mode > 0.5 && palette_mode < 1.5) {
		// Mint Kenney roofs classify as "glass" (green+blue), so do
		// not gate on glass_tex; gate on hue instead (roofs are
		// green/red-dominant, true glass is blue-dominant).
		roof_mask = smoothstep(0.30, 0.48, world_normal.y) * smoothstep(0.07, 0.16, sat)
			* smoothstep(-0.04, 0.02, tex.g - tex.b);
		vec2 ruv = vec2(u, world_pos.y * 1.35) * 0.5; // 2 m tile repeat
		vec3 tile = texture(roof_tex, ruv).rgb;
		albedo = mix(albedo, tile * roof_color.rgb * 1.12, roof_mask);
	} else if (world_normal.y > 0.82) {
		roof_mask = smoothstep(0.82, 0.95, world_normal.y);
		float seam = max(1.0 - smoothstep(0.0, 0.05, abs(fract(world_pos.x / 3.0) - 0.5) * 3.0 - 1.45),
			1.0 - smoothstep(0.0, 0.05, abs(fract(world_pos.z / 3.0) - 0.5) * 3.0 - 1.45));
		vec3 membrane = vec3(0.30, 0.29, 0.27) * (0.72 + grain * 0.55) * (1.0 - seam * 0.35);
		albedo = mix(albedo, membrane, roof_mask * 0.92);
	} else if (palette_mode > 1.5 && world_normal.y > 0.30) {
		roof_mask = smoothstep(0.30, 0.50, world_normal.y) * smoothstep(0.05, 0.14, sat) * (1.0 - glass_tex);
		float ribs = 0.82 + 0.30 * smoothstep(0.35, 0.5, abs(fract(u / 0.45) - 0.5));
		vec3 metal_roof = vec3(0.34, 0.36, 0.38) * ribs * (0.85 + grain * 0.3);
		albedo = mix(albedo, metal_roof, roof_mask);
	}
	// P4-A suburban trim: mint fascia/awnings edges -> painted white
	// timber; house glass deepened (was pale cyan cartoon).
	if (palette_mode > 0.5 && palette_mode < 1.5) {
		albedo = mix(albedo, vec3(0.80, 0.81, 0.80) * clamp(lum / 0.62, 0.45, 1.05),
			max(exotic, smoothstep(0.10, 0.28, sat) * (1.0 - peach)) * 0.85
			* (1.0 - roof_mask) * smoothstep(-0.04, 0.02, tex.g - tex.b));
		albedo *= 1.0 - glass_tex * 0.30;
	}
	// Final desaturation: photographic, not toy-like. Glass gets a
	// stronger pull toward grey-blue (cyan slabs were the cartoon tell).
	float fl = dot(albedo, vec3(0.299, 0.587, 0.114));
	albedo = mix(albedo, vec3(fl) * vec3(0.94, 0.99, 1.05), (0.10 + glass_all2 * 0.30) * (1.0 - roof_mask)); // P4-A glass grey-blue, roofs keep tile colour
	ALBEDO = albedo;
	ROUGHNESS = mix(mix(0.84 - grain * 0.10, 0.16, glass_all2), 0.93, roof_mask); // P4-A matte roofs
	METALLIC = mix(0.0, 0.42, glass_all2) * (1.0 - roof_mask);
	SPECULAR = mix(0.36, 0.62, glass_all2);

	// Night: modelled glass + procedural windows light up (dormant in
	// permanent daytime, night_factor == 0).
	float glass_all = max(glass_tex, win * wall_mask);
	vec3 ncell = floor(world_pos / vec3(1.45, 2.90, 1.45));
	float h1 = hash13(ncell);
	float h2 = hash13(ncell + vec3(7.7, 3.1, 5.3));
	float lit = step(h1, 0.50);
	vec3 lit_col = mix(vec3(1.0, 0.76, 0.42), vec3(0.72, 0.83, 1.0), step(0.80, h2));
	float bright = 0.75 + 0.65 * h2;
	EMISSION = lit_col * (glass_all * lit * bright * night_factor * 1.5);
}
"""


# ============================================================
# Program 7 item 5 — per-district building palettes.
# The Kenney colormap's dominant wall entries are peach/cream, so every
# GLB building read as the same peach slab. The shader above remaps that
# wall family (and the orange trim / blue glass families) to a
# per-building palette carried in instance uniforms: one shared
# material, zero new draw calls, zero new textures. Palette index
# (qx + 2*qz + category*3) % N over global quadrant coordinates
# guarantees edge-adjacent buildings never share a palette (dx shifts
# the index by 1, dz by 2, neither is 0 mod N for N >= 6), and a hash
# height jitter (0.90..1.20) breaks the uniform skyline.
# District ids match CityGridData.District.
# ============================================================
const PALETTES: Dictionary = {
	# FINANCIAL: P9-WS3 task 10 -- was 6 blue-grey near-duplicates, so
	# the spawn avenue read as one repeated glass slab. Now 10 distinct
	# families (glass blue/teal/emerald, white stone, sandstone, bronze,
	# brick, charcoal, champagne, slate) with contrasting glass/accent.
	1: [
		[Color(0.42, 0.55, 0.70), Color(0.16, 0.38, 0.66), Color(0.08, 0.20, 0.40)],
		[Color(0.88, 0.87, 0.83), Color(0.28, 0.48, 0.62), Color(0.55, 0.42, 0.24)],
		[Color(0.31, 0.44, 0.46), Color(0.20, 0.44, 0.48), Color(0.72, 0.60, 0.38)],
		[Color(0.80, 0.66, 0.48), Color(0.30, 0.44, 0.56), Color(0.42, 0.28, 0.16)],
		[Color(0.26, 0.30, 0.38), Color(0.20, 0.42, 0.66), Color(0.80, 0.62, 0.26)],
		[Color(0.62, 0.36, 0.28), Color(0.30, 0.44, 0.54), Color(0.88, 0.80, 0.66)],
		[Color(0.56, 0.65, 0.61), Color(0.26, 0.47, 0.44), Color(0.20, 0.34, 0.31)],
		[Color(0.72, 0.58, 0.42), Color(0.36, 0.50, 0.62), Color(0.30, 0.20, 0.12)],
		[Color(0.50, 0.54, 0.61), Color(0.24, 0.39, 0.53), Color(0.64, 0.36, 0.28)],
		[Color(0.84, 0.76, 0.62), Color(0.24, 0.52, 0.60), Color(0.16, 0.44, 0.48)],
	],
	# DOWNTOWN: brick / warm varied
	0: [
		[Color(0.62, 0.38, 0.30), Color(0.30, 0.42, 0.52), Color(0.30, 0.18, 0.14)],
		[Color(0.78, 0.68, 0.54), Color(0.32, 0.46, 0.56), Color(0.44, 0.30, 0.18)],
		[Color(0.86, 0.82, 0.72), Color(0.34, 0.50, 0.60), Color(0.20, 0.42, 0.40)],
		[Color(0.72, 0.48, 0.36), Color(0.28, 0.40, 0.50), Color(0.24, 0.34, 0.30)],
		[Color(0.56, 0.64, 0.54), Color(0.30, 0.46, 0.54), Color(0.26, 0.36, 0.24)],
		[Color(0.50, 0.60, 0.70), Color(0.24, 0.42, 0.58), Color(0.62, 0.34, 0.24)],
		[Color(0.66, 0.62, 0.58), Color(0.32, 0.48, 0.62), Color(0.18, 0.30, 0.44)],
		[Color(0.68, 0.50, 0.46), Color(0.36, 0.48, 0.56), Color(0.30, 0.22, 0.20)],
	],
	# INDUSTRIAL: grey / rust / slate warehouses (P8-B1)
	2: [
		[Color(0.62, 0.64, 0.66), Color(0.30, 0.42, 0.52), Color(0.55, 0.30, 0.20)],
		[Color(0.72, 0.52, 0.40), Color(0.28, 0.40, 0.50), Color(0.30, 0.32, 0.36)],
		[Color(0.52, 0.58, 0.64), Color(0.24, 0.40, 0.54), Color(0.68, 0.42, 0.22)],
		[Color(0.78, 0.74, 0.66), Color(0.32, 0.44, 0.52), Color(0.24, 0.40, 0.44)],
		[Color(0.58, 0.62, 0.56), Color(0.26, 0.42, 0.48), Color(0.60, 0.34, 0.24)],
		[Color(0.66, 0.60, 0.52), Color(0.30, 0.44, 0.56), Color(0.20, 0.30, 0.42)],
		[Color(0.48, 0.52, 0.58), Color(0.22, 0.38, 0.52), Color(0.72, 0.50, 0.26)],
		[Color(0.70, 0.66, 0.60), Color(0.34, 0.48, 0.56), Color(0.44, 0.26, 0.20)],
	],
	# SUBURBS_COASTAL / coastal hotels: white + aqua
	4: [
		[Color(0.92, 0.93, 0.92), Color(0.28, 0.58, 0.66), Color(0.10, 0.52, 0.58)],
		[Color(0.72, 0.86, 0.86), Color(0.22, 0.52, 0.64), Color(0.08, 0.44, 0.52)],
		[Color(0.90, 0.86, 0.76), Color(0.30, 0.56, 0.62), Color(0.72, 0.44, 0.24)],
		[Color(0.84, 0.90, 0.94), Color(0.26, 0.54, 0.70), Color(0.14, 0.40, 0.62)],
		[Color(0.94, 0.90, 0.84), Color(0.32, 0.60, 0.64), Color(0.16, 0.56, 0.50)],
		[Color(0.76, 0.88, 0.82), Color(0.24, 0.56, 0.60), Color(0.66, 0.40, 0.26)],
		[Color(0.96, 0.88, 0.76), Color(0.30, 0.48, 0.62), Color(0.62, 0.30, 0.24)],
		[Color(0.88, 0.92, 0.80), Color(0.28, 0.50, 0.58), Color(0.30, 0.48, 0.34)],
		[Color(0.94, 0.84, 0.84), Color(0.32, 0.50, 0.64), Color(0.52, 0.34, 0.44)],
		[Color(0.86, 0.90, 0.96), Color(0.26, 0.48, 0.66), Color(0.24, 0.38, 0.58)],
	],
}

## P4-A roof tints multiplied over the CC0 terracotta tile texture:
## terracotta / aged brown / slate / charcoal / weathered grey / muted
## red. (qx + 2*qz) % 6 => edge neighbours never share a roof colour.
const ROOF_TINTS: Array[Color] = [Color(1.0, 1.0, 1.0), Color(0.74, 0.60, 0.52),
	Color(0.44, 0.50, 0.60), Color(0.40, 0.40, 0.42), Color(0.64, 0.62, 0.58),
	Color(0.88, 0.64, 0.56)]

static func roof_tint_for(gx: int, gz: int, quadrant: int) -> Color:
	var qx := gx * 2 + (quadrant % 2)
	var qz := gz * 2 + (quadrant / 2)
	return ROOF_TINTS[(qx + 2 * qz) % ROOF_TINTS.size()]

static func palette_for(district: int, gx: int, gz: int, quadrant: int, key: String) -> Array:
	var pool: Array = PALETTES.get(district, PALETTES[0])
	var qx := gx * 2 + (quadrant % 2)
	var qz := gz * 2 + (quadrant / 2)
	var idx := (qx + 2 * qz + get_model_category(key) * 3) % pool.size()
	return pool[idx]

static func height_jitter(gx: int, gz: int, quadrant: int) -> float:
	var h := (gx * 374761393) ^ (gz * 668265263) ^ (quadrant * 1442695041)
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	var r := float(absi(h) % 1000) / 1000.0
	return 0.78 + r * 0.64 # P9-WS3 task 10: 0.78..1.42 skyline variety

static var _glb_night_mat: ShaderMaterial = null
static var _kit_mats: Dictionary = {} # P8-B1 kit id -> ShaderMaterial

## P8-B1: one shared shader material per Kenney kit (each kit ships its
## own colormap palette; instance uniforms still carry per-building
## colours, so draw calls stay 1 per surface).
static func get_kit_material(kit: int) -> ShaderMaterial:
	if _kit_mats.has(kit):
		return _kit_mats[kit]
	var sh := Shader.new()
	sh.code = GLB_NIGHT_SHADER_CODE
	var m := ShaderMaterial.new()
	m.shader = sh
	var path := "res://Assets/City/Textures/colormap.png"
	if kit == 1:
		path = "res://Assets/CityKitSuburban/Textures/colormap.png"
	elif kit == 2:
		path = "res://Assets/CityKitIndustrial/Textures/colormap.png"
	m.set_shader_parameter("colormap_tex", load(path))
	m.set_shader_parameter("detail_tex", load("res://Assets/City/Realistic/wall_detail.png")) # P13
	m.set_shader_parameter("roof_tex", load("res://Assets/City/Realistic/roof_tiles_albedo.png")) # P4-A CC0 tiles
	_kit_mats[kit] = m
	return m

static func get_glb_night_material() -> ShaderMaterial:
	if _glb_night_mat != null:
		return _glb_night_mat
	_glb_night_mat = get_kit_material(0)
	return _glb_night_mat

## P8-B1 anti-adjacent pickers for the new kits: global quadrant index
## (qx + 2*qz) % N — edge neighbours always differ (N >= 20).
static func pick_house_key(gx: int, gz: int, quadrant: int) -> String:
	var pool: Array = get_category_keys(Category.HOUSES)
	var qx := gx * 2 + (quadrant % 2)
	var qz := gz * 2 + (quadrant / 2)
	return String(pool[(qx + 2 * qz) % pool.size()])

static func pick_industrial_key(gx: int, gz: int, quadrant: int) -> String:
	var pool: Array = []
	for k in get_category_keys(Category.INDUSTRIAL):
		if not String(k).begins_with("ind_") or String(k).length() == 5:
			pool.append(k)
	var qx := gx * 2 + (quadrant % 2)
	var qz := gz * 2 + (quadrant / 2)
	return String(pool[(qx + 2 * qz) % pool.size()])

static func build_building_node(key: String, vis_end: float = 460.0, district: int = 0, gx: int = 0, gz: int = 0, quadrant: int = 0) -> Dictionary:
	var data := _ensure_cached(key)
	if data.is_empty():
		return {}

	# Program 7 item 5: per-district palette + height jitter. Callers
	# that pass no cell (coastal signature tower) get the coastal
	# palette at identity height.
	var pal := palette_for(district, gx, gz, quadrant, key)
	var hj := height_jitter(gx, gz, quadrant) if (gx != 0 or gz != 0) else 1.0
	# P9-WS3 task 10: per-building footprint jitter (0.90..1.07 per
	# axis, hash of the quadrant) so neighbours differ in bulk as well
	# as height/colour; returned size carries it, so colliders and the
	# fitted ground floors stay truthful.
	var fx := 1.0
	var fz := 1.0
	var win_sc := 1.0
	if gx != 0 or gz != 0:
		var fh := (gx * 2246822519) ^ (gz * 3266489917) ^ (quadrant * 668265263)
		fx = 0.90 + float(absi(fh) % 100) / 100.0 * 0.17
		fz = 0.90 + float(absi(fh >> 7) % 100) / 100.0 * 0.17
		win_sc = [0.78, 1.0, 1.28][absi(fh >> 13) % 3]
	# PERF WS-C: low-rise categories cap below the tower range.
	# Origin is the building itself; 400 m still covers the whole
	# 5x5 load ring (farthest centre ~291 m with hero at a cell
	# edge) plus most of the unload ring, so no street-level pop
	# or grey-void hole; skyscrapers/offices keep the caller's
	# range for the skyline. Atlanta does not pass through here.
	var cat := get_model_category(key)
	var range_cap := vis_end
	if cat == Category.HOUSES:
		range_cap = minf(vis_end, 400.0)
	elif cat == Category.INDUSTRIAL or cat == Category.COMMERCIAL:
		range_cap = minf(vis_end, 420.0)
	var root := Node3D.new()
	root.name = "LibBldg_" + key
	root.scale = Vector3(fx, hj, fz)
	for item in data["meshes"]:
		var mi := MeshInstance3D.new()
		mi.mesh = item["mesh"]
		mi.transform = item["xform"]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = range_cap
		# Phase A night-window shader, extended by Program 7 item 5
		# with palette remapping + procedural windows on blank wall
		# faces. Instance uniforms keep one shared material per kit.
		var kit := int(MODEL_SPECS.get(key, {}).get("kit", 0))
		var night_mat := get_kit_material(kit)
		for s in range(mi.mesh.get_surface_count()):
			mi.set_surface_override_material(s, night_mat)
		mi.set_instance_shader_parameter("wall_color", pal[0])
		mi.set_instance_shader_parameter("glass_color", pal[1])
		mi.set_instance_shader_parameter("accent_color", pal[2])
		mi.set_instance_shader_parameter("palette_mode", float(kit))
		mi.set_instance_shader_parameter("roof_color", roof_tint_for(gx, gz, quadrant)) # P4-A
		mi.set_instance_shader_parameter("win_scale", win_sc) # P9-WS3
		# Houses carry modelled windows; warehouses get sparse ones.
		mi.set_instance_shader_parameter("win_density",
			0.0 if kit == 1 else (0.45 if kit == 2 else 1.0))
		root.add_child(mi)

	var size: Vector3 = data["size"]
	size.x *= fx
	size.y *= hj
	size.z *= fz
	return {"node": root, "size": size}

## Pre-warms every model in the library (all categories) so streaming never
## hitches on a first GLB load. Returns the number of cached models.
static func prewarm_downtown_pilot() -> int:
	for k in MODEL_SPECS.keys():
		_ensure_cached(k)
	return _cache.size()