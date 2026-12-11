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

const PAINT_PALETTE: Array[Color] = [
	Color(0.84, 0.86, 0.89), # Pearl Silver
	Color(0.14, 0.16, 0.20), # Obsidian Graphite
	Color(0.68, 0.11, 0.13), # Crimson Red
	Color(0.11, 0.28, 0.56), # Cobalt Blue
	Color(0.12, 0.36, 0.28), # Emerald Metallic
	Color(0.76, 0.58, 0.24), # Champagne Gold
	Color(0.92, 0.93, 0.95), # Pure White
	Color(0.28, 0.22, 0.19)  # Espresso Bronze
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
const MAX_CACHED_GLBS: int = 8
const MAX_CACHED_PAINT_MATS: int = 48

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
	if not cached.is_empty() and rng.randf() < 0.65:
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
	var sc: PackedScene = load_cached_scene(_pick_model_path(cat, is_bike, rng))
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

	# Add non-trademarked procedural license plate on rear & front for cars
	if not is_bike:
		_attach_license_plate(holder, target_len, rng)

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

	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			# LOD: keep full quality close to player, cull small details early & disable shadows on sub-parts
			var b: AABB = n.mesh.get_aabb() if n.mesh else AABB()
			var max_dim := maxf(b.size.x, maxf(b.size.y, b.size.z))
			if max_dim < 0.6:
				n.visibility_range_end = 75.0
				n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			elif max_dim < 1.5:
				n.visibility_range_end = 125.0
				n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			else:
				n.visibility_range_end = 185.0
			n.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED

			if can_tint and n.mesh != null:
				var mname := n.name.to_lower()
				if "body" in mname or "paint" in mname or "car" in mname or "chassis" in mname or "door" in mname or "hood" in mname or "fender" in mname:
					for s_idx in range(n.mesh.get_surface_count()):
						var mat: Material = n.get_active_material(s_idx)
						if mat is StandardMaterial3D:
							var ckey := "%s_%d_%s" % [cat, mat.get_rid().get_id(), paint_col.to_html(false)]
							var sm: StandardMaterial3D = _paint_mat_cache.get(ckey, null)
							if sm == null:
								if _paint_mat_cache.size() >= MAX_CACHED_PAINT_MATS:
									_paint_mat_cache.clear()
								sm = mat.duplicate()
								sm.albedo_color = paint_col
								sm.metallic = 0.55 if cat in ["luxury", "sports", "supercar"] else 0.38
								sm.roughness = 0.22 if cat in ["luxury", "sports", "supercar"] else 0.30
								_paint_mat_cache[ckey] = sm
							n.set_surface_override_material(s_idx, sm)
		for ch in n.get_children():
			stack.append(ch)

static func _attach_license_plate(holder: Node3D, target_len: float, rng: RandomNumberGenerator) -> void:
	if _plate_mesh_cache == null:
		_plate_mesh_cache = BoxMesh.new()
		_plate_mesh_cache.size = Vector3(0.42, 0.12, 0.02)
	if _plate_mats_cache.is_empty():
		for tcol in [Color(0.92, 0.90, 0.82), Color(0.85, 0.91, 0.98), Color(0.96, 0.85, 0.38)]:
			var pm_mat := StandardMaterial3D.new()
			pm_mat.albedo_color = tcol
			pm_mat.roughness = 0.55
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
			mat.emission_energy_multiplier = 2.4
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
