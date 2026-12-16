class_name VehicleFleetRegistry
extends RefCounted

## Unified Realistic Vehicle Fleet Registry (14 Car Categories + 7 Motorcycle Categories).
## Handles:
## - District-weighted category selection with anti-repeat memory
## - Automatic AABB normalization, ground-plane stripping, and -Z orientation
## - Multi-color PBR metallic/clearcoat paint & non-trademarked license plates
## - Distance-based LOD visibility_range optimization for Forward Mobile

const CAR_SPECS: Dictionary = {
	"economy": {
		"name": "Economy Compact", "glb": "res://Assets/Vehicles/Cars/economy_sedan.glb",
		"role": 0, "len": 4.15, "max_spd": 25.0, "accel": 12.5, "brake": 26.0, "turn": 2.15, "cam": 5.0,
		"col": Vector3(1.85, 1.48, 4.15), "seat": Vector3(-0.32, 0.52, 0.05), "door": Vector3(-1.30, 0.0, 0.12),
		"yaw": 180.0, "tintable": true
	},
	"sedan": {
		"name": "Family Sedan", "glb": "res://Assets/Vehicles/Cars/classic_sedan.glb",
		"role": 0, "len": 4.65, "max_spd": 29.0, "accel": 14.5, "brake": 28.0, "turn": 2.0, "cam": 5.4,
		"col": Vector3(1.98, 1.52, 4.65), "seat": Vector3(-0.34, 0.52, 0.05), "door": Vector3(-1.35, 0.0, 0.15),
		# Polish item 1 (flagged in item 7): classic_sedan.glb is modelled
		# nose-+Z, unlike every other fleet GLB (nose--Z before the shared
		# 180 yaw). With yaw 180 it drove backwards, driver/hero facing the
		# trunk and the rear plate on the nose. Yaw 0 puts the nose on
		# vehicle-forward (-Z); seat/door anchors are vehicle-space (left
		# seat, z near cabin centre) and need no change.
		"yaw": 0.0, "tintable": true
	},
	"luxury": {
		"name": "Executive Luxury Sedan", "glb": "res://Assets/Vehicles/Cars/vinish_luxury_sedan.glb",
		"role": 0, "len": 4.95, "max_spd": 33.0, "accel": 16.5, "brake": 30.0, "turn": 2.05, "cam": 5.5,
		"col": Vector3(2.16, 1.50, 4.95), "seat": Vector3(-0.34, 0.52, 0.05), "door": Vector3(-1.38, 0.0, 0.15),
		"yaw": 180.0, "tintable": false
	},
	"sports": {
		"name": "Mid-Engine Sports Coupe", "glb": "res://Assets/Vehicles/Cars/vinish_sports_coupe.glb",
		"variants": ["res://Assets/Vehicles/Cars/sports_bmw_m4.glb"],
		"role": 0, "len": 4.50, "max_spd": 38.0, "accel": 19.5, "brake": 34.0, "turn": 2.35, "cam": 5.2,
		"col": Vector3(2.14, 1.18, 4.50), "seat": Vector3(-0.32, 0.46, 0.05), "door": Vector3(-1.34, 0.0, 0.12),
		"yaw": 180.0, "tintable": false
	},
	"supercar": {
		"name": "V12 Grand Tourer Supercar", "glb": "res://Assets/Vehicles/Cars/vinish_supercar_gt.glb",
		"role": 0, "len": 4.78, "max_spd": 43.0, "accel": 22.5, "brake": 37.0, "turn": 2.45, "cam": 5.2,
		"col": Vector3(2.08, 1.32, 4.78), "seat": Vector3(-0.32, 0.46, 0.05), "door": Vector3(-1.35, 0.0, 0.10),
		"yaw": 180.0, "tintable": false
	},
	"suv": {
		"name": "Rugged Urban SUV", "glb": "res://Assets/Vehicles/Cars/vinish_suv_rugged.glb",
		"variants": ["res://Assets/Vehicles/Cars/suv_evoque.glb", "res://Assets/Vehicles/Cars/offroad_defender.glb"],
		"role": 0, "len": 4.90, "max_spd": 28.0, "accel": 13.5, "brake": 26.5, "turn": 1.85, "cam": 5.8,
		"col": Vector3(2.30, 1.98, 4.90), "seat": Vector3(-0.38, 0.72, 0.05), "door": Vector3(-1.46, 0.0, 0.15),
		"yaw": 180.0, "tintable": false
	},
	"pickup": {
		"name": "Crew Cab Pickup", "glb": "res://Assets/Vehicles/Cars/vinish_pickup_crew.glb",
		"variants": ["res://Assets/Vehicles/Cars/pickup_cybertruck.glb"],
		"role": 0, "len": 5.45, "max_spd": 28.5, "accel": 14.0, "brake": 25.0, "turn": 1.75, "cam": 6.2,
		"col": Vector3(2.26, 1.90, 5.45), "seat": Vector3(-0.38, 0.74, 0.25), "door": Vector3(-1.46, 0.0, 0.25),
		"yaw": 180.0, "tintable": false
	},
	"offroad": {
		"name": "Boxy 4x4 Off-Roader", "glb": "res://Assets/Vehicles/Cars/vinish_offroad_4x4.glb",
		"role": 0, "len": 4.80, "max_spd": 26.5, "accel": 13.0, "brake": 25.0, "turn": 1.80, "cam": 6.0,
		"col": Vector3(2.26, 2.15, 4.80), "seat": Vector3(-0.38, 0.78, 0.05), "door": Vector3(-1.46, 0.0, 0.15),
		"yaw": 180.0, "tintable": false
	},
	"taxi": {
		"name": "City Taxi", "glb": "res://Assets/Vehicles/Cars/taxi_crown_vic.glb",
		"role": 0, "len": 4.85, "max_spd": 29.5, "accel": 14.8, "brake": 28.5, "turn": 2.05, "cam": 5.4,
		"col": Vector3(1.98, 1.54, 4.85), "seat": Vector3(-0.34, 0.54, 0.05), "door": Vector3(-1.35, 0.0, 0.15),
		"yaw": 180.0, "tintable": false
	},
	"police": {
		"name": "Police Cruiser", "glb": "res://Assets/Vehicles/Cars/police_cruiser.glb",
		"role": 2, "len": 4.90, "max_spd": 35.0, "accel": 17.5, "brake": 32.0, "turn": 2.20, "cam": 5.6,
		"col": Vector3(2.00, 1.62, 4.90), "seat": Vector3(-0.34, 0.54, 0.05), "door": Vector3(-1.36, 0.0, 0.15),
		"yaw": 180.0, "tintable": false
	},
	"ambulance": {
		"name": "Ambulance", "glb": "res://Assets/Vehicles/Cars/vinish_ambulance.glb",
		"role": 2, "len": 6.20, "max_spd": 28.0, "accel": 12.0, "brake": 24.5, "turn": 1.70, "cam": 6.8,
		"col": Vector3(2.55, 2.85, 6.20), "seat": Vector3(-0.42, 0.92, 0.95), "door": Vector3(-1.58, 0.0, 0.95),
		"yaw": 180.0, "tintable": false
	},
	"delivery": {
		"name": "Delivery Van", "glb": "res://Assets/Vehicles/Cars/delivery_van.glb",
		"variants": ["res://Assets/Vehicles/Cars/ambulance_unit.glb"],
		"role": 1, "len": 5.20, "max_spd": 25.0, "accel": 11.0, "brake": 24.0, "turn": 1.75, "cam": 6.2,
		"col": Vector3(2.15, 2.24, 5.20), "seat": Vector3(-0.40, 0.82, 0.65), "door": Vector3(-1.48, 0.0, 0.65),
		"yaw": 180.0, "tintable": true
	},
	"bus": {
		"name": "City Transit Bus", "glb": "res://Assets/Vehicles/Cars/bus_coach.glb",
		"role": 1, "len": 8.40, "max_spd": 21.0, "accel": 8.0, "brake": 19.5, "turn": 1.38, "cam": 8.6,
		"col": Vector3(2.45, 2.85, 8.40), "seat": Vector3(-0.48, 0.98, 2.20), "door": Vector3(-1.60, 0.0, 2.20),
		"yaw": 180.0, "tintable": false
	},
	"truck": {
		"name": "Cargo Truck", "glb": "res://Assets/Vehicles/Cars/truck_cargo.glb",
		"role": 1, "len": 9.20, "max_spd": 22.0, "accel": 8.6, "brake": 20.5, "turn": 1.40, "cam": 9.2,
		"col": Vector3(2.50, 3.10, 9.20), "seat": Vector3(-0.46, 1.05, 2.50), "door": Vector3(-1.62, 0.0, 2.50),
		"yaw": 180.0, "tintable": false
	}
}

const BIKE_SPECS: Dictionary = {
	"sport": {
		"name": "Sport Bike", "glb": "res://Assets/Vehicles/Bikes/vinish_sport_bike.glb",
		"len": 2.05, "max_spd": 35.0, "accel": 17.5, "turn": 2.20, "lean": 26.0
	},
	"street": {
		"name": "Street Naked Bike", "glb": "res://Assets/Vehicles/Bikes/street_z1000.glb",
		"len": 2.08, "max_spd": 32.5, "accel": 16.5, "turn": 2.35, "lean": 25.0
	},
	"touring": {
		"name": "Touring Adventure", "glb": "res://Assets/Vehicles/Bikes/touring_bmw_f650gs.glb",
		"len": 2.22, "max_spd": 30.0, "accel": 14.5, "turn": 2.10, "lean": 22.0
	},
	"cruiser": {
		"name": "Highway Cruiser", "glb": "res://Assets/Vehicles/Bikes/cruiser_harley_72.glb",
		"len": 2.35, "max_spd": 28.0, "accel": 13.0, "turn": 1.85, "lean": 18.0
	},
	"scooter": {
		"name": "Urban Electric Scooter", "glb": "res://Assets/Vehicles/Bikes/scooter_ola_red.glb",
		"len": 1.85, "max_spd": 22.0, "accel": 14.0, "turn": 2.75, "lean": 20.0, "yaw": 180.0
	},
	"dirt": {
		"name": "Dirt Bike 450", "glb": "res://Assets/Vehicles/Bikes/dirt_beta_450rx.glb",
		"len": 2.15, "max_spd": 27.5, "accel": 16.0, "turn": 2.55, "lean": 28.0
	},
	"police_bike": {
		"name": "Police Interceptor Bike", "glb": "res://Assets/Vehicles/Bikes/vinish_police_bike.glb",
		"variants": ["res://Assets/Vehicles/Bikes/police_bmw_rt.glb"],
		"len": 2.30, "max_spd": 34.0, "accel": 17.0, "turn": 2.25, "lean": 24.0
	}
}

# Program 13 WS1: desaturated, real-world paint tones (toy-bright
# primaries were a big part of the cartoon read).
const PAINT_PALETTE: Array[Color] = [
	Color(0.72, 0.74, 0.77), # Pearl Silver
	Color(0.13, 0.14, 0.17), # Obsidian Graphite
	Color(0.48, 0.13, 0.14), # Deep Crimson
	Color(0.16, 0.27, 0.45), # Steel Blue
	Color(0.17, 0.32, 0.27), # British Green
	Color(0.62, 0.52, 0.34), # Champagne
	Color(0.86, 0.87, 0.88), # Glacier White
	Color(0.30, 0.25, 0.21)  # Espresso Bronze
]

# District spawn weights matching CityGridData.District:
# 0=DOWNTOWN, 1=FINANCIAL, 2=INDUSTRIAL, 3=HIGHWAY, 4=SUBURBS_COASTAL
const DISTRICT_WEIGHTS: Dictionary = {
	0: {"economy": 14, "sedan": 18, "taxi": 18, "suv": 12, "delivery": 10, "bus": 8, "sports": 6, "luxury": 5, "police": 5, "ambulance": 4},
	1: {"luxury": 22, "sports": 18, "supercar": 14, "suv": 18, "sedan": 10, "taxi": 10, "police": 4, "ambulance": 4},
	2: {"truck": 28, "delivery": 24, "pickup": 18, "bus": 10, "suv": 6, "economy": 6, "offroad": 4, "police": 4},
	3: {"sedan": 18, "suv": 16, "sports": 14, "supercar": 8, "pickup": 12, "truck": 12, "bus": 6, "police": 8, "taxi": 6},
	4: {"economy": 24, "sedan": 24, "suv": 16, "pickup": 10, "offroad": 8, "delivery": 6, "taxi": 6, "police": 3, "ambulance": 3}
}

static var _packed_cache: Dictionary = {}
static var _cache_order: Array[String] = []
static var _last_model_for_cat: Dictionary = {}
static var _recent_categories: Array[String] = []
static var _paint_mat_cache: Dictionary = {} # key -> StandardMaterial3D (bounded)
static var _plate_mesh_cache: BoxMesh = null
static var _plate_mats_cache: Array[StandardMaterial3D] = []
static var _lightbar_mesh_cache: BoxMesh = null
static var _lightbar_mats_cache: Dictionary = {}
## City Program 2 / Phase C — VRAM budget (measured per-GLB texture
## footprints, see ~/workspace/v1_pilot/city2/variety_report.md): residency
## is bounded by this cache, so the worst case is the 8 heaviest models of
## the rotation. 27-model rotation (21 primaries + 6 light variants):
## ~191.8 MB decoded vs ~176.5 MB for the old 21-model rotation = +8.7%,
## inside the +15% cap that keeps Ashraf's HD 620-class iGPU clear of the
## Phase-6 vmaCreateImage OOM. The fleet's two heaviest models
## (supercar_centenario ~50.3 MB, sport_honda_nr750 ~35.3 MB decoded) are
## deliberately NOT in any "variants" list — the same two Hotfix 1 removed.
## Variant homes are chosen among categories that actually circulate in
## live traffic: the Defender rides as a second "suv" variant and the
## ambulance unit as a "delivery" variant, because the "offroad" and
## "ambulance" categories themselves are unreachable in live traffic today
## (pre-existing: no build path — initial pool, parked pools or the
## cache-guarded district swap — ever selects them first). The models keep
## their own look; only the physics/AI spec family is shared.
# Phase 4 WS-C: 8->6 resident GLBs; generic categories wear resident
# models once full (below), specials still load+evict.
const MAX_CACHED_GLBS: int = 6
const MAX_CACHED_PAINT_MATS: int = 48
# Phase 1 WS-A: was 384 with clear-all; duplicated mats retain their
# source vehicle textures after the packed GLB is LRU-evicted, so an
# oversized cache defeats fleet eviction. FIFO cap instead: live
# vehicles hold their mats; evicted entries just re-duplicate.
# Phase 4 WS-C: 256 saturated already at spawn (measured) and each
# duplicated mat retains its source GLB textures after packed-cache
# eviction, defeating fleet LRU on long routes. 96 still covers the
# live pool + parked variety; evicted entries re-duplicate on build.
const MAX_CACHED_UPGRADED_MATS: int = 96
static var _upgraded_mat_cache: Dictionary = {}
static var _upgraded_mat_order: Array[String] = []
static var _rough_noise_tex: NoiseTexture2D = null
## Program 13 (Ashraf 2026-12-14): modern phones are the target
## (Android 10+/API 29, arm64, Vulkan, 4 GB min / 6 GB+ recommended).
## High (2) is the default: clearcoat paint, anisotropic filtering,
## longer detail ranges, part shadows. Medium (1) is the 4 GB
## fallback: no clearcoat, shorter ranges. SettingsSystem/integration
## may set this from the player's tier; builds read it per vehicle.
static var quality_level: int = 2

static func get_car_spec(cat: String) -> Dictionary:
	return CAR_SPECS.get(cat, CAR_SPECS["sedan"])

static func get_bike_spec(cat: String) -> Dictionary:
	return BIKE_SPECS.get(cat, BIKE_SPECS["sport"])

static func get_all_car_categories() -> Array[String]:
	var out: Array[String] = []
	for k in CAR_SPECS.keys():
		out.append(str(k))
	return out

static func get_all_bike_categories() -> Array[String]:
	var out: Array[String] = []
	for k in BIKE_SPECS.keys():
		out.append(str(k))
	return out

static func load_cached_scene(glb_path: String) -> PackedScene:
	if _packed_cache.has(glb_path):
		# Phase C: true LRU — a hit refreshes recency, so eviction removes
		# the least-recently-USED model, not the least-recently-loaded one.
		# Actively used models stay resident; idle ones cycle out, which is
		# what lets the enlarged rotation actually rotate within the cap.
		_cache_order.erase(glb_path)
		_cache_order.append(glb_path)
		return _packed_cache[glb_path]
	if _cache_order.size() >= MAX_CACHED_GLBS:
		var evict: String = _cache_order.pop_front()
		_packed_cache.erase(evict)
	var sc: PackedScene = load(glb_path)
	if sc:
		_packed_cache[glb_path] = sc
		_cache_order.append(glb_path)
	return sc

## Phase C: all models a category can wear (primary first, then variants).
static func get_model_paths(cat: String, is_bike: bool) -> Array[String]:
	var spec: Dictionary = get_bike_spec(cat) if is_bike else get_car_spec(cat)
	var out: Array[String] = [str(spec["glb"])]
	if spec.has("variants"):
		for p in spec["variants"]:
			out.append(str(p))
	return out

## Phase C: true when ANY of the category's models is already resident —
## the traffic manager's anti-spike swap guard uses this, so a category
## unlocked by a parked car or an earlier spawn stays swappable when only
## its variant happens to be cached.
static func category_has_cached_model(cat: String, is_bike: bool) -> bool:
	for p in get_model_paths(cat, is_bike):
		if _packed_cache.has(p):
			return true
	return false

## Phase C: model choice per build. Variety comes from ROTATION, not
## residency: ~65% of builds reuse a model of the category that is already
## cached (zero new loads in steady state); the rest roll the category's
## full model list, so an uncached variant enters by evicting the LRU
## cached GLB. The resident set stays bounded by MAX_CACHED_GLBS either
## way. A category never repeats its previous model when it has a choice.
static func _pick_model_path(cat: String, is_bike: bool, rng: RandomNumberGenerator) -> String:
	var paths := get_model_paths(cat, is_bike)
	if paths.size() == 1:
		return paths[0]
	var key := ("bike:" if is_bike else "car:") + cat
	var last := str(_last_model_for_cat.get(key, ""))
	var cached: Array[String] = []
	for p in paths:
		if _packed_cache.has(p):
			cached.append(p)
	var choices: Array[String] = paths
	# Phase 4 WS-C: always reuse a resident variant (was 65%); a fresh
	# variant load retains its textures in the live vehicle even after
	# packed-cache eviction, which is how long drives accumulated.
	if not cached.is_empty():
		choices = cached
	var options: Array[String] = []
	for p in choices:
		if p != last:
			options.append(p)
	if options.is_empty():
		options = choices
	var chosen: String = options[rng.randi() % options.size()]
	_last_model_for_cat[key] = chosen
	return chosen

static func pick_category_for_district(district: int, rng: RandomNumberGenerator) -> String:
	var weights: Dictionary = DISTRICT_WEIGHTS.get(district, DISTRICT_WEIGHTS[0])
	var total: int = 0
	var candidates: Array[String] = []
	for k in weights.keys():
		var cat: String = str(k)
		var w: int = int(weights[k])
		# Anti-repeat: heavily penalize last 2 spawned categories
		if cat in _recent_categories:
			w = maxi(1, int(w / 5))
		total += w
		candidates.append(cat)

	var roll: int = rng.randi_range(0, maxi(0, total - 1))
	var acc: int = 0
	var chosen: String = "sedan"
	for cat in candidates:
		var w: int = int(weights[cat])
		if cat in _recent_categories:
			w = maxi(1, int(w / 5))
		acc += w
		if roll < acc:
			chosen = cat
			break

	_recent_categories.append(chosen)
	if _recent_categories.size() > 3:
		_recent_categories.pop_front()
	return chosen

## Instantiates, strips ground planes, auto-scales to target_len, grounds Y=0,
## applies PBR paint / Forward Mobile LOD visibility_range, and attaches non-trademarked plate.
static func build_normalized_vehicle(cat: String, is_bike: bool, rng: RandomNumberGenerator, apply_livery: bool = true) -> Node3D:
	var spec: Dictionary = get_bike_spec(cat) if is_bike else get_car_spec(cat)
	var model_path := _pick_model_path(cat, is_bike, rng)
	# Phase 4 WS-C resident-set bound: generic categories do not load a
	# new GLB once the packed cache is full — they wear an already
	# resident model of the same vehicle kind. Live parked/traffic
	# variety was unbounded (every cell's parked car could pin a new
	# model's textures for the session; tex 268->432 MB on the long
	# drive). Special categories (police/ambulance/bus/truck/taxi/
	# supercar, hero bike) still load their real model and evict.
	const GENERIC_CARS: Array[String] = ["economy", "sedan", "suv", "sports", "luxury", "pickup", "offroad", "delivery", "taxi", "supercar"]
	const GENERIC_BIKES: Array[String] = ["sport", "street", "cruiser", "dirt", "scooter"]
	if not _packed_cache.has(model_path) and _packed_cache.size() >= MAX_CACHED_GLBS \
			and ((not is_bike and cat in GENERIC_CARS) or (is_bike and cat in GENERIC_BIKES)):
		var resident: Array[String] = []
		for p in _cache_order:
			if ("/Bikes/" in p) == is_bike:
				resident.append(p)
		if not resident.is_empty():
			model_path = resident[rng.randi() % resident.size()]
	var sc: PackedScene = load_cached_scene(model_path)
	var holder := Node3D.new()
	holder.name = "VehicleVisual_" + cat
	if sc == null:
		return holder

	var inst := sc.instantiate()
	var target_len: float = float(spec["len"])
	_strip_ground_planes(inst, target_len)

	var aabb := _compute_aabb(inst)
	var max_horiz := maxf(aabb.size.x, aabb.size.z)
	if max_horiz < 0.01:
		max_horiz = 1.0
	var norm_scale: float = target_len / max_horiz

	# Orient longest horizontal axis along Z (Godot forward/back)
	var auto_yaw: float = 0.0
	if aabb.size.x > aabb.size.z * 1.15:
		auto_yaw = 90.0
	if not is_bike and spec.has("yaw"):
		auto_yaw += float(spec["yaw"])
	elif is_bike:
		auto_yaw += float(spec.get("yaw", 180.0))

	var pivot := Node3D.new()
	pivot.name = "NormalizedPivot"
	pivot.add_child(inst)
	inst.scale = Vector3(norm_scale, norm_scale, norm_scale)
	inst.rotation_degrees.y = auto_yaw
	holder.add_child(pivot)

	# Re-measure after scale + rotation to center XZ and ground Y=0
	var final_aabb := _compute_aabb(pivot)
	var center_x := final_aabb.position.x + final_aabb.size.x * 0.5
	var center_z := final_aabb.position.z + final_aabb.size.z * 0.5
	pivot.position = Vector3(-center_x, -final_aabb.position.y, -center_z)

	# Apply LOD visibility range & Forward Mobile PBR tuning
	_optimize_meshes_for_mobile(inst, cat, spec, rng, apply_livery)

	# Phase 3 WS-B: emergency dressing + bike road lights. The
	# lightbar builder existed but was never called, so traffic
	# police/ambulance read as plain cars in daylight.
	if cat == "police":
		_attach_emergency_lightbar(holder, target_len,
			Color(1.0, 0.12, 0.12), Color(0.15, 0.35, 1.0), 1.66, -0.10)
		_attach_side_label(holder, "POLICE", 1.02, 0.78,
			Color(0.10, 0.25, 0.85))
	elif cat == "ambulance":
		_attach_emergency_lightbar(holder, target_len,
			Color(1.0, 0.12, 0.12), Color(1.0, 0.55, 0.08), 2.92, -1.55)
		_attach_side_label(holder, "AMBULANCE", 1.30, 1.75,
			Color(0.85, 0.12, 0.12))
	elif cat == "police_bike":
		_attach_emergency_lightbar(holder, target_len,
			Color(1.0, 0.12, 0.12), Color(0.15, 0.35, 1.0), 1.18, 0.72)
		_attach_side_label(holder, "POLICE", 0.34, 0.72,
			Color(0.10, 0.25, 0.85), 0.0032)
	# NOTE: generic bike head/tail lenses were tried and removed —
	# screenshot-verified floating off the fairing on sport models;
	# the GLBs' own lamps get emissive upgrade in _upgrade_material.
	# Add non-trademarked procedural license plate on rear & front for cars
	if not is_bike:
		_attach_license_plate(holder, target_len, rng)
		# Phase 3 WS-A: mirrors/grille/DRL/tail-bar/trim/handles/front
		# plate (shared meshes+mats, 55 m detail range).
		load("res://Scripts/CityV2/CarDetailKit.gd").attach_detail(holder, cat, spec)

	return holder

static func _strip_ground_planes(root: Node, target_len: float) -> void:
	var to_remove: Array[Node] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and n.mesh != null:
			var lname := n.name.to_lower()
			var b: AABB = n.mesh.get_aabb()
			var flat_huge := (b.size.y < maxf(0.05, maxf(b.size.x, b.size.z) * 0.025)) and (maxf(b.size.x, b.size.z) > target_len * 1.35)
			if "plane" in lname or "shadow" in lname or "floor" in lname or "ground" in lname or "logo" in lname or "backdrop" in lname or flat_huge:
				to_remove.append(n)
				continue
		for ch in n.get_children():
			stack.append(ch)
	for r in to_remove:
		if r.get_parent():
			r.get_parent().remove_child(r)
		r.queue_free()

static func _optimize_meshes_for_mobile(root: Node, cat: String, spec: Dictionary, rng: RandomNumberGenerator, apply_livery: bool) -> void:
	var paint_col: Color = PAINT_PALETTE[rng.randi_range(0, PAINT_PALETTE.size() - 1)]
	if spec.has("force_color"):
		paint_col = spec["force_color"]
	var can_tint: bool = apply_livery and bool(spec.get("tintable", false))
	var high: bool = quality_level >= 2

	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and n.mesh != null:
			# Detail ranges: High (modern phones) keeps mirrors/lamps/
			# trim visible across a street; Medium keeps the old ranges.
			var b: AABB = n.mesh.get_aabb()
			var max_dim := maxf(b.size.x, maxf(b.size.y, b.size.z))
			if max_dim < 0.6:
				n.visibility_range_end = 95.0 if high else 75.0
				n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			elif max_dim < 1.5:
				n.visibility_range_end = 160.0 if high else 125.0
				n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if (high and max_dim > 0.9) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			else:
				n.visibility_range_end = 240.0 if high else 185.0
			n.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
			# Program 13 WS1: every surface gets the realistic-PBR
			# upgrade (paint clearcoat, tinted glass, tyres, chrome,
			# emissive lamps, de-washed emission), tintable paint
			# additionally recolours. Cached per source material.
			for s_idx in range(n.mesh.get_surface_count()):
				var mat: Material = n.get_active_material(s_idx)
				if mat is StandardMaterial3D:
					var tint := paint_col if (can_tint and _is_paint_name(n.name.to_lower(), (mat as StandardMaterial3D).resource_name.to_lower())) else Color(0, 0, 0, 0)
					n.set_surface_override_material(s_idx, _upgrade_material(mat as StandardMaterial3D, n.name, tint))
		for ch in n.get_children():
			stack.append(ch)

static func _is_paint_name(node_name: String, mat_name: String) -> bool:
	var s := node_name + " " + mat_name
	return "paint" in s or "body" in s or "chassis" in s or "door" in s or "hood" in s or "fender" in s

static func _desaturate(c: Color, amount: float) -> Color:
	var lum := 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
	return Color(lerpf(c.r, lum, amount), lerpf(c.g, lum, amount), lerpf(c.b, lum, amount), c.a)

## Shared 256px seamless noise used as roughness variation (dust /
## road film) on paint, tyres and trim. One tiny texture for the
## whole fleet; only applied where the source has no roughness map.
static func _get_rough_noise() -> NoiseTexture2D:
	if _rough_noise_tex != null:
		return _rough_noise_tex
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.045
	noise.fractal_octaves = 3
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.55, 0.55, 0.55))
	ramp.set_color(1, Color(1.0, 1.0, 1.0))
	_rough_noise_tex = NoiseTexture2D.new()
	_rough_noise_tex.width = 256
	_rough_noise_tex.height = 256
	_rough_noise_tex.seamless = true
	_rough_noise_tex.noise = noise
	_rough_noise_tex.color_ramp = ramp
	return _rough_noise_tex

## Program 13 WS1 — realistic material upgrade. The fleet GLBs are
## already textured, detailed models; they read cartoon because the
## imported glTF materials were used raw: metallic=1/roughness=1
## defaults, white emissive wash on body materials, flat
## metallic .5/roughness .5 on bus/truck/ambulance, saturated flat
## paint, pale opaque glass. Classify each surface by material +
## node name and apply real-world PBR values. Textures, UVs, mesh
## structure and WheelRig pivots are untouched, so rolling/steering,
## entry, speed and traffic AI are unaffected. No new textures are
## loaded (one shared 256px noise), so residency is flat and draw
## calls are unchanged (same surfaces, cached shared materials).
static func _upgrade_material(src: StandardMaterial3D, node_name: String, tint: Color) -> StandardMaterial3D:
	var key := "%d|%s|%d" % [src.get_rid().get_id(), tint.to_html(false), quality_level]
	var cached: StandardMaterial3D = _upgraded_mat_cache.get(key, null)
	if cached != null:
		return cached
	while _upgraded_mat_order.size() >= MAX_CACHED_UPGRADED_MATS:
		_upgraded_mat_cache.erase(_upgraded_mat_order.pop_front())
	var m: StandardMaterial3D = src.duplicate()
	var high: bool = quality_level >= 2
	var s := (node_name + " " + src.resource_name).to_lower()
	var has_tex: bool = m.albedo_texture != null
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC if high else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	# Kill the white/grey emissive wash several GLBs ship on body and
	# generic materials (it flattens all shading). Coloured emission
	# (screens, lamps) is kept and handled by class below.
	var is_lamp := "light" in s or "lamp" in s or "headlight" in s or "taillight" in s
	if m.emission_enabled and not is_lamp:
		var e := m.emission
		if absf(e.r - e.g) < 0.08 and absf(e.g - e.b) < 0.08:
			m.emission_enabled = false
	if ("glass" in s or "window" in s or "windshield" in s) and not is_lamp:
		# Tinted, reflective automotive glass.
		if has_tex:
			m.albedo_color = Color(0.16, 0.20, 0.24, m.albedo_color.a)
		else:
			m.albedo_color = Color(0.05, 0.08, 0.11, maxf(m.albedo_color.a, 0.62) if m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED else 1.0)
		m.metallic = 0.85
		m.roughness = 0.06
		m.metallic_specular = 0.9
		if high:
			m.clearcoat_enabled = true
			m.clearcoat = 0.6
			m.clearcoat_roughness = 0.05
	elif "headlight" in s or "headlamp" in s or "head_light" in s:
		m.metallic = 0.1
		m.roughness = 0.14
		m.emission_enabled = true
		m.emission = Color(1.0, 0.95, 0.82)
		m.emission_energy_multiplier = 1.5
		if not has_tex:
			m.albedo_color = Color(0.92, 0.94, 0.95, m.albedo_color.a)
	elif "taillight" in s or "tail_light" in s or "brakelight" in s or "brake_light" in s or "red_light" in s or "redlight" in s:
		m.metallic = 0.1
		m.roughness = 0.18
		m.emission_enabled = true
		m.emission = Color(0.9, 0.05, 0.05)
		m.emission_energy_multiplier = 1.7
		if not has_tex:
			m.albedo_color = Color(0.45, 0.04, 0.04, m.albedo_color.a)
	elif "amber" in s or "indicator" in s or "signal" in s or "blinker" in s or "orange_light" in s:
		m.metallic = 0.1
		m.roughness = 0.2
		m.emission_enabled = true
		m.emission = Color(1.0, 0.55, 0.08)
		m.emission_energy_multiplier = 1.3
	elif is_lamp:
		# Generic lamp/lens: gentle emissive from its own colour so
		# lenses read as glass optics, not flat plastic.
		m.metallic = 0.15
		m.roughness = 0.16
		if not m.emission_enabled:
			m.emission_enabled = true
			m.emission = _desaturate(m.albedo_color, 0.15) if not has_tex else Color(0.9, 0.92, 0.95)
			m.emission_energy_multiplier = 0.55
	elif "tyre" in s or "tire" in s or "rubber" in s:
		# Real rubber: near-black, matte, dusty variation. (Textured
		# tyre maps keep their tread detail, just darkened.)
		m.albedo_color = Color(m.albedo_color.r * 0.55, m.albedo_color.g * 0.55, m.albedo_color.b * 0.58, m.albedo_color.a)
		m.metallic = 0.0
		m.roughness = 0.94
		m.metallic_specular = 0.25
		if m.roughness_texture == null:
			m.roughness_texture = _get_rough_noise()
			m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	elif "rim" in s or "hub" in s or "alloy" in s:
		m.metallic = 0.92
		m.roughness = 0.30
		m.metallic_specular = 0.8
		if not has_tex and m.albedo_color.get_luminance() < 0.25:
			m.albedo_color = Color(0.55, 0.57, 0.60, m.albedo_color.a)
	elif "wheel" in s:
		# Combined wheel maps (tyre + rim in one texture): compromise
		# so rims shine without making the tyre look wet.
		m.metallic = 0.38
		m.roughness = 0.44
		m.metallic_specular = 0.6
	elif "chrome" in s or "mirror" in s:
		m.metallic = 1.0
		m.roughness = 0.13
		m.metallic_specular = 0.95
		if not has_tex and m.albedo_color.get_luminance() < 0.4:
			m.albedo_color = Color(0.72, 0.75, 0.78, m.albedo_color.a)
	elif _is_paint_name(node_name.to_lower(), src.resource_name.to_lower()) or tint.a > 0.0:
		# Automotive paint: coloured base + clearcoat (the single
		# biggest realism cue in daylight). Metallic stays low so
		# the colour survives; clearcoat carries the reflections.
		if tint.a > 0.0:
			m.albedo_color = tint
		elif has_tex:
			# Pull textured paint off pure white so panels stop
			# blowing out in midday sun.
			m.albedo_color = Color(m.albedo_color.r * 0.90, m.albedo_color.g * 0.90, m.albedo_color.b * 0.91, m.albedo_color.a)
		elif not has_tex:
			m.albedo_color = _desaturate(m.albedo_color, 0.35)
			# Lift near-black paint slightly so panels read in sun.
			if m.albedo_color.get_luminance() < 0.03:
				m.albedo_color = Color(0.05, 0.05, 0.06, m.albedo_color.a)
		m.metallic = 0.28
		m.roughness = 0.34
		m.metallic_specular = 0.65
		if high:
			m.clearcoat_enabled = true
			m.clearcoat = 1.0
			m.clearcoat_roughness = 0.07
		if m.roughness_texture == null:
			m.roughness_texture = _get_rough_noise()
			m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	elif "plastic" in s or "trim" in s or "interior" in s or "seat" in s or "dash" in s or "leather" in s or "carpet" in s or "undercarriage" in s or "bottom" in s:
		m.metallic = 0.0
		m.roughness = 0.78
		m.metallic_specular = 0.3
		if not has_tex:
			m.albedo_color = _desaturate(m.albedo_color, 0.25)
	elif "metal" in s or "steel" in s or "disc" in s or "brake" in s:
		m.metallic = 0.9
		m.roughness = clampf(m.roughness, 0.22, 0.45)
		m.metallic_specular = 0.8
	elif has_tex:
		# Generic textured surface (bus/truck/ambulance body maps,
		# liveries, decals): keep the artwork, give it a painted-
		# metal sheen instead of flat metallic .5 / rough .5 or
		# the glTF metallic 1 / rough 1 default.
		m.metallic = clampf(m.metallic, 0.12, 0.30)
		m.roughness = clampf(m.roughness, 0.30, 0.50)
		m.metallic_specular = 0.6
		if high and m.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
			m.clearcoat_enabled = true
			m.clearcoat = 0.55
			m.clearcoat_roughness = 0.10
	else:
		# Generic flat colour: mute saturation, keep it in a
		# plausible roughness band.
		m.albedo_color = _desaturate(m.albedo_color, 0.18)
		m.metallic = clampf(m.metallic, 0.0, 0.45)
		m.roughness = clampf(m.roughness, 0.35, 0.68)
	_upgraded_mat_cache[key] = m
	_upgraded_mat_order.append(key)
	return m

## Phase 3 WS-B: side lettering for emergency vehicles (English
## only). Two Label3D draws, 90 m range, shared nothing per build
## beyond the label itself.
static func _attach_side_label(holder: Node3D, text: String,
		half_width: float, y_pos: float, color: Color,
		pixel: float = 0.0052) -> void:
	for sx in [-1.0, 1.0]:
		var l := Label3D.new()
		l.name = "EmergencyLabel"
		l.text = text
		l.font_size = 96
		l.pixel_size = pixel
		l.modulate = color
		l.outline_size = 10
		l.outline_modulate = Color(1, 1, 1, 0.9)
		l.position = Vector3(sx * half_width, y_pos, 0.05)
		l.rotation.y = sx * PI * 0.5
		l.double_sided = false
		l.visibility_range_end = 90.0
		holder.add_child(l)

static var _bike_light_mesh: SphereMesh = null
static var _bike_light_mats: Dictionary = {}

## Phase 3 WS-B: daytime-running headlight lens + tail/brake lens +
## rear plate for every motorcycle type. The GLBs carry the detailed
## wheels/chain/exhaust; what they lack in traffic is a lit lens
## readable in permanent daytime. Shared mesh/materials, 70 m range:
## 3 draws per bike, zero new textures.
static func _attach_bike_road_lights(holder: Node3D, target_len: float) -> void:
	if _bike_light_mesh == null:
		_bike_light_mesh = SphereMesh.new()
		_bike_light_mesh.radius = 0.075
		_bike_light_mesh.height = 0.15
		_bike_light_mesh.radial_segments = 10
		_bike_light_mesh.rings = 5
		for key in ["head", "tail"]:
			var m := StandardMaterial3D.new()
			var c := Color(1.0, 0.96, 0.85) if key == "head" \
				else Color(0.95, 0.10, 0.08)
			m.albedo_color = c
			m.emission_enabled = true
			m.emission = c
			m.emission_energy_multiplier = 2.2 if key == "head" else 1.8
			m.roughness = 0.15
			_bike_light_mats[key] = m
	var head := MeshInstance3D.new()
	head.name = "BikeDayHeadlight"
	head.mesh = _bike_light_mesh
	head.material_override = _bike_light_mats["head"]
	head.scale = Vector3(1.25, 0.9, 0.55)
	head.position = Vector3(0.0, 0.88, -target_len * 0.47)
	head.visibility_range_end = 70.0
	head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(head)
	var tail := MeshInstance3D.new()
	tail.name = "BikeTailLight"
	tail.mesh = _bike_light_mesh
	tail.material_override = _bike_light_mats["tail"]
	tail.scale = Vector3(1.5, 0.55, 0.45)
	tail.position = Vector3(0.0, 0.82, target_len * 0.48)
	tail.visibility_range_end = 70.0
	tail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(tail)

static func _attach_license_plate(holder: Node3D, target_len: float, rng: RandomNumberGenerator) -> void:
	if _plate_mesh_cache == null:
		_plate_mesh_cache = BoxMesh.new()
		_plate_mesh_cache.size = Vector3(0.42, 0.12, 0.02)
	if _plate_mats_cache.is_empty():
		for tcol in [Color(1, 1, 1), Color(0.92, 0.95, 1.0), Color(1.0, 0.94, 0.78)]:
			var pm_mat := StandardMaterial3D.new()
			# Phase 3 WS-A: generated digit plate texture, tinted per car.
			pm_mat.albedo_texture = load("res://Scripts/CityV2/CarDetailKit.gd").plate_texture()
			pm_mat.albedo_color = tcol
			pm_mat.roughness = 0.5
			_plate_mats_cache.append(pm_mat)

	var rear := MeshInstance3D.new()
	rear.name = "FictionalPlateRear"
	rear.mesh = _plate_mesh_cache
	rear.material_override = _plate_mats_cache[rng.randi_range(0, _plate_mats_cache.size() - 1)]
	rear.position = Vector3(0.0, 0.54, target_len * 0.48)
	rear.visibility_range_end = 65.0
	rear.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(rear)

static func _attach_emergency_lightbar(holder: Node3D, target_len: float, col_a: Color, col_b: Color, y_pos: float = 1.85, z_pos: float = -999.0) -> void:
	if _lightbar_mesh_cache == null:
		_lightbar_mesh_cache = BoxMesh.new()
		_lightbar_mesh_cache.size = Vector3(0.32, 0.11, 0.16)
	var bar := Node3D.new()
	bar.name = "EmergencyLightbar"
	var zp := (-target_len * 0.05) if z_pos < -900.0 else z_pos
	bar.position = Vector3(0.0, y_pos, zp)

	for i in range(2):
		var m := MeshInstance3D.new()
		var c := col_a if i == 0 else col_b
		var ckey := c.to_html(false)
		var mat: StandardMaterial3D = _lightbar_mats_cache.get(ckey, null)
		if mat == null:
			mat = StandardMaterial3D.new()
			mat.albedo_color = c
			mat.emission_enabled = true
			mat.emission = c
			mat.emission_energy_multiplier = 3.6
			_lightbar_mats_cache[ckey] = mat
		m.mesh = _lightbar_mesh_cache
		m.material_override = mat
		m.position = Vector3(-0.20 if i == 0 else 0.20, 0.0, 0.0)
		m.visibility_range_end = 120.0
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bar.add_child(m)
	holder.add_child(bar)

static func _compute_aabb(node: Node) -> AABB:
	var combined := AABB()
	var first := true
	var stack: Array = [[node, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var item = stack.pop_back()
		var n: Node = item[0]
		var xf: Transform3D = item[1]
		if n is Node3D and n != node:
			xf = xf * n.transform
		if n is MeshInstance3D and n.mesh != null:
			var b: AABB = xf * n.mesh.get_aabb()
			if first:
				combined = b
				first = false
			else:
				combined = combined.merge(b)
		for ch in n.get_children():
			stack.append([ch, xf])
	return combined
