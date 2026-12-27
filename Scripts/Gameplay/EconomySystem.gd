extends Node3D
## Program 10 Phase 2B — economy / side jobs / levels / property.
##
## One touch-first module, created by GangSystem.setup() (same pattern
## as CrashSystem under PoliceSystem — no GameplayDirector/scene edit).
## It EXTENDS the existing systems instead of duplicating them:
##   - Taxi job      -> PickupSystem.toggle_taxi() (was keyboard [X] only)
##   - Delivery job  -> ProIdeasModule courier (was keyboard [E] at marker)
##   - Race job      -> ProIdeasModule Harbor Sprint (was keyboard [R])
##   - Ambulance job -> NEW here (patient -> hospital, any vehicle)
##   - Fire job      -> NEW here, tied to CrashSystem fires: a controlled
##                      fire is lit via the crash system's own fire pool
##                      (no wanted/truck), the player stops beside it and
##                      sprays it out; real crash fires can be sprayed too.
##   - Property      -> buy any of the 5 enterable homes (InteriorManager
##                      defs); FOR SALE sign at the door, YOUR HOME sign +
##                      full-heal rest + rent once owned. Persisted.
##   - Outfits       -> buy shirt colours at the Fashion Boutique door;
##                      tints the hero GLB shirt/shorts surfaces only
##                      (material-name match, skin untouched). Persisted.
##   - Levels/XP     -> XP from missions, jobs, combat KOs, turf capture,
##                      property. Perks: +5 max HP/level, +2% run speed/
##                      level (cap +20%), weapon unlocks at L5/L8/L12.
## Persistence: user://motorunner_economy.cfg (immediate, like the B3
## cfg) AND embedded in the unified save v2 via SaveSystem group lookup
## (collect_save()/apply_save()).
##
## HUD integration (documented, not wired — HUD files owned elsewhere):
##   group "economy"; signals xp_gained(amount, source), level_up(level),
##   job_started(id), job_done(id, pay), property_bought(id),
##   outfit_changed(idx), income_paid(amount).
##   State: level(), xp(), xp_for_next(), respect(), owned_homes(),
##   active_job(), job_status(id) -> {label, state, detail},
##   territory income via GangSystem.territory_states().
## The only on-screen additions are ONE context button (bottom centre,
## "JOBS - LV n" when idle) and the panel it opens. English only.
##
## Program 11 WS1 — growing home + hero physique:
##   - Home tiers: every buyable home grows Apartment (T1) -> House
##     (T2, garage carport, store/retrieve 2 cars) -> Corniche Villa
##     (T3, 3-car garage + weapon room annex, store/swap weapons).
##     Buy/upgrade by touch (door context + panel), persisted in cfg
##     and save v2, rent scales with tier, visuals grow beside the
##     real enterable home (no colliders = no invisible barriers).
##   - Physique: muscle grows continuously with XP/level via
##     CoastalHeroAdapter.apply_physique() bone pose scales (original
##     hero at amount 0); outfit tiers unlock by level.

signal xp_gained(amount: int, source: String)
signal level_up(new_level: int)
signal job_started(id: String)
signal job_done(id: String, pay: int)
signal property_bought(id: String)
signal outfit_changed(idx: int)
signal income_paid(amount: int)
signal home_upgraded(id: String, tier: int)
signal garage_changed(home_id: String)
signal weapon_room_changed(idx: int, stored: bool)
signal physique_changed(amount: float, tier_name: String)
signal job_streak(streak: int, bonus: int) # Phase 5 WS-C

const _Bodies := preload("res://Scripts/Animation/CharacterBodies.gd")
const CFG_PATH := "user://motorunner_economy.cfg"
const INCOME_PERIOD_S := 240.0
const TURF_INCOME := 60
const HOME_INCOME := 30
const HOSPITAL_POS := Vector3(-137.5, 0.24, -138.0)
const BOUTIQUE_POS := Vector3(-134.6, 0.24, -165.0) # legacy door marker
const RACE_START := Vector3(-750, 0, 790)

# Buyable homes = the 5 enterable house defs in InteriorManager.
# "tier" = starting tier, "rot" = facade rot_y from the interior def
# (door faces local -Z; garage/annex grow in the front yard).
const HOMES := [
	{"id": "house_garden", "name": "Garden House", "price": 2500,
		"tier": 2, "rot": 0.0, "pos": Vector3(378.0, 0.24, 563.8)},
	{"id": "house", "name": "Suburb Apartment", "price": 3500,
		"tier": 1, "rot": 180.0, "pos": Vector3(578.0, 0.24, 536.2)},
	{"id": "apartment_sun", "name": "Sunrise Apartments", "price": 4500,
		"tier": 1, "rot": 0.0, "pos": Vector3(478.0, 0.24, 563.8)},
	{"id": "villa_sea", "name": "Sea Breeze House", "price": 6500,
		"tier": 2, "rot": 180.0, "pos": Vector3(678.0, 0.24, 536.2)},
	{"id": "villa_palm", "name": "Palm Villa", "price": 9000,
		"tier": 2, "rot": 180.0, "pos": Vector3(478.0, 0.24, 536.2)},
]
# Growing-home ladder (P11 WS1): 1 Apartment, 2 House (+garage),
# 3 Corniche Villa (+bigger garage + weapon room).
const TIER_NAMES := {1: "Apartment", 2: "House", 3: "Corniche Villa"}
const TIER_UPGRADE_PRICE := {2: 4000, 3: 12000} # price to REACH tier
const TIER_GARAGE_SLOTS := {1: 0, 2: 2, 3: 3}
const TIER_RENT := {1: 30, 2: 60, 3: 120}
# Shirt tints (texture x tint). Index 0 = original, always owned.
# Outfit tiers unlock by level (P11 WS1); already-owned outfits from
# older saves stay wearable (grandfathered in buy_or_wear_outfit).
const OUTFITS := [
	{"name": "Original", "price": 0, "level": 1, "shirt": Color(1, 1, 1),
		"shorts": Color(1, 1, 1)},
	{"name": "Red", "price": 150, "level": 5, "shirt": Color(1.6, 0.35, 0.35),
		"shorts": Color(0.5, 0.5, 0.55)},
	{"name": "Black", "price": 200, "level": 8, "shirt": Color(0.22, 0.22, 0.26),
		"shorts": Color(0.3, 0.3, 0.34)},
	{"name": "Green", "price": 150, "level": 3, "shirt": Color(0.4, 1.3, 0.55),
		"shorts": Color(0.55, 0.5, 0.4)},
	{"name": "Gold", "price": 400, "level": 15, "shirt": Color(1.7, 1.25, 0.35),
		"shorts": Color(0.35, 0.3, 0.45)},
	{"name": "Purple", "price": 250, "level": 11, "shirt": Color(0.85, 0.45, 1.5),
		"shorts": Color(0.3, 0.3, 0.4)},
	{"name": "Champion", "price": 600, "level": 10,
		"shirt": Color(1.35, 1.30, 1.22), "shorts": Color(0.85, 0.62, 0.18)},
	{"name": "Legend", "price": 1000, "level": 15,
		"shirt": Color(0.30, 0.38, 0.85), "shorts": Color(0.16, 0.16, 0.20)},
]
const PATIENT_POINTS := [
	Vector3(561, 0, -76), Vector3(461, 0, 24), Vector3(361, 0, -176),
	Vector3(661, 0, -276), Vector3(-137, 0, -76), Vector3(-337, 0, -176),
	Vector3(761, 0, -76), Vector3(561, 0, 224), Vector3(-437, 0, -876),
	Vector3(861, 0, -276),
]
const FIRE_POINTS := [
	Vector3(511, 0, -126), Vector3(411, 0, -26), Vector3(611, 0, -226),
	Vector3(-87, 0, -126), Vector3(711, 0, -126), Vector3(461, 0, 74),
]

var _d: Node = null # GameplayDirector
var _cfg := ConfigFile.new()
var _rng := RandomNumberGenerator.new()

var _xp: int = 0
var _owned_homes: Dictionary = {} # id -> true
var _owned_outfits: Dictionary = {0: true}
var _outfit_idx: int = 0
var _jobs_done: Dictionary = {} # id -> count
var _home_tiers: Dictionary = {} # home id -> tier 1..3 (owned only)
var _garage: Dictionary = {} # home id -> [{cat, name, bike}]
var _weapon_room: Dictionary = {} # weapon idx -> {mag, reserve}
var _home_nodes: Dictionary = {} # home id -> Node3D (grown visuals)
var _physique_applied: float = -1.0
var _income_t: float = INCOME_PERIOD_S

# Ambulance / fire job state
var _amb_state: String = "" # "", to_patient, to_hospital
var _amb_target: Vector3 = Vector3.ZERO
var _amb_from: Vector3 = Vector3.ZERO
var _amb_marker: Node3D = null
var _patient: Node3D = null
# Phase 5 WS-C side-job depth: a streak chain (each finished side
# job +10% top-up, cap +50%) and a rotating FEATURED job (x2 top-up)
# so free-roam always has a paying next goal, not flat repeat pay.
const JOB_IDS := ["taxi", "delivery", "race", "ambulance", "fire"]
const FEATURED_PERIOD_S := 240.0
var _job_streak: int = 0
var _featured_job: String = "ambulance"
var _featured_t: float = FEATURED_PERIOD_S
var _fire_job: bool = false
var _fire_spray_t: float = 0.0
var _spray: CPUParticles3D = null

# XP polling baselines (existing systems, read-only)
var _base_missions: int = -1
var _base_taxi: int = -1
var _base_courier: int = -1
var _base_race_wins: int = -1
var _base_kos: int = -1
var _poll_t: float = 0.0
var _perks_applied_level: int = 0
var _outfit_applied: bool = false

# UI
var _ctx_btn: Button = null
var _panel: PanelContainer = null
var _panel_rows: Dictionary = {} # job id -> {status:Label, btn:Button}
var _panel_info: Label = null
var _ctx_action: String = ""
var _ctx_arg: String = ""
var _signs: Dictionary = {} # home id -> Label3D

func setup(director: Node) -> void:
	_d = director
	_rng.seed = 20261213
	_cfg.load(CFG_PATH)
	_xp = int(_cfg.get_value("eco", "xp", 0))
	for id in _cfg.get_value("eco", "homes", []):
		_owned_homes[str(id)] = true
	for i in _cfg.get_value("eco", "outfits", [0]):
		_owned_outfits[int(i)] = true
	_outfit_idx = clampi(int(_cfg.get_value("eco", "outfit", 0)),
		0, OUTFITS.size() - 1)
	_jobs_done = _cfg.get_value("eco", "jobs_done", {})
	_load_home_state(_cfg.get_value("eco", "home_tiers", {}),
		_cfg.get_value("eco", "garage", {}),
		_cfg.get_value("eco", "weapon_room", {}))
	add_to_group("economy")
	_build_signs()
	_rebuild_home_visuals()
	_build_ui()
	_apply_perks(false)
	print("[Economy] ready level=", level(), " xp=", _xp,
		" homes=", _owned_homes.keys(), " outfit=", _outfit_idx)

func _save_cfg() -> void:
	_cfg.set_value("eco", "xp", _xp)
	_cfg.set_value("eco", "homes", _owned_homes.keys())
	_cfg.set_value("eco", "outfits", _owned_outfits.keys())
	_cfg.set_value("eco", "outfit", _outfit_idx)
	_cfg.set_value("eco", "jobs_done", _jobs_done)
	_cfg.set_value("eco", "home_tiers", _home_tiers)
	_cfg.set_value("eco", "garage", _garage)
	_cfg.set_value("eco", "weapon_room", _weapon_room)
	_cfg.set_value("eco", "physique", physique_amount())
	_cfg.save(CFG_PATH)

func _load_home_state(tiers: Variant, garage: Variant,
		weapon_room: Variant) -> void:
	if typeof(tiers) == TYPE_DICTIONARY:
		for id in tiers:
			if home_def(str(id)).size() > 0:
				_home_tiers[str(id)] = clampi(int(tiers[id]), 1, 3)
				_owned_homes[str(id)] = true
	if typeof(garage) == TYPE_DICTIONARY:
		for id in garage:
			if typeof(garage[id]) == TYPE_ARRAY:
				_garage[str(id)] = (garage[id] as Array).duplicate(true)
	if typeof(weapon_room) == TYPE_DICTIONARY:
		for k in weapon_room:
			if typeof(weapon_room[k]) == TYPE_DICTIONARY:
				_weapon_room[int(k)] = {
					"mag": int(weapon_room[k].get("mag", 0)),
					"reserve": int(weapon_room[k].get("reserve", 0))}

# ------------------------------------------------------------- save v2
func collect_save() -> Dictionary:
	return {"xp": _xp, "homes": _owned_homes.keys(),
		"outfits": _owned_outfits.keys(), "outfit": _outfit_idx,
		"jobs_done": _jobs_done, "home_tiers": _home_tiers.duplicate(),
		"garage": _garage.duplicate(true),
		"weapon_room": _weapon_room.duplicate(true),
		"physique": physique_amount()}

func apply_save(data: Dictionary) -> void:
	if data.is_empty():
		return
	_xp = maxi(_xp, int(data.get("xp", 0)))
	for id in data.get("homes", []):
		_owned_homes[str(id)] = true
	for i in data.get("outfits", []):
		_owned_outfits[int(i)] = true
	_outfit_idx = clampi(int(data.get("outfit", _outfit_idx)),
		0, OUTFITS.size() - 1)
	if typeof(data.get("jobs_done")) == TYPE_DICTIONARY:
		_jobs_done = data["jobs_done"]
	_load_home_state(data.get("home_tiers", {}), data.get("garage", {}),
		data.get("weapon_room", {}))
	_save_cfg()
	_refresh_signs()
	_rebuild_home_visuals()
	_apply_weapon_room_locks()
	_outfit_applied = false
	_apply_perks(false)
	print("[Economy] save applied level=", level(), " homes=",
		_owned_homes.keys())

# ------------------------------------------------------------- levels
func level() -> int:
	return mini(20, int(sqrt(float(_xp) / 100.0)) + 1)

func xp() -> int:
	return _xp

func xp_for_next() -> int:
	var lv := level()
	return lv * lv * 100 # xp total needed for level+1

func respect() -> int:
	var gangs: Node = _d.get("gangs") if _d else null
	var turfs := 0
	if gangs and gangs.has_method("owned_turf_count"):
		turfs = int(gangs.call("owned_turf_count"))
	var jobs := 0
	for k in _jobs_done:
		jobs += int(_jobs_done[k])
	return turfs * 10 + level() * 2 + jobs

func add_xp(amount: int, source: String) -> void:
	if amount <= 0:
		return
	var before := level()
	_xp += amount
	xp_gained.emit(amount, source)
	_save_cfg()
	if level() > before:
		_apply_perks(true)
		level_up.emit(level())
		_feedback("LEVEL UP! Level %d - physique: %s (+5 max health)" % [
			level(), physique_name()])
		for i in OUTFITS.size():
			if int(OUTFITS[i].get("level", 1)) == level() \
					and not bool(_owned_outfits.get(i, false)):
				_feedback("👕 Outfit unlocked: %s (JOBS panel)" % str(
					OUTFITS[i]["name"]))
		if _d:
			_d.call("snd_stinger", "level_up")
	print("[Economy] +%d XP (%s) total=%d level=%d" % [amount, source,
		_xp, level()])

# ------------------------------------------------------------- physique
## Muscle grows continuously with XP: 0 at level 1 (original hero)
## to 1 at level 15+. Derived from XP so it persists with the save;
## also stored explicitly in cfg/save for other systems to read.
func physique_amount() -> float:
	var lv_f := sqrt(float(_xp) / 100.0) + 1.0
	return clampf((lv_f - 1.0) / 14.0, 0.0, 1.0)

func physique_name() -> String:
	var lv := level()
	if lv >= 15:
		return "Heroic"
	if lv >= 10:
		return "Muscular"
	if lv >= 6:
		return "Athletic"
	if lv >= 3:
		return "Fit"
	return "Original"

func _apply_physique() -> void:
	if _d == null:
		return
	var hero: Node = _d.get("hero")
	if hero == null or not hero.has_method("apply_physique"):
		return
	var amt := physique_amount()
	if absf(amt - _physique_applied) < 0.005:
		return
	if bool(hero.call("apply_physique", amt)):
		_physique_applied = amt
		physique_changed.emit(amt, physique_name())

func _apply_perks(heal_bonus: bool) -> void:
	if _d == null:
		return
	var lv := level()
	var crime: Node = _d.get("crime")
	if crime:
		# PROFESSIONAL WS-A: health is capped at 100, display and
		# logic (HEALTH 104-115 in walk_shoot_fixed.mp4 came from
		# this level perk raising max to 115 at level 4). Level
		# perks keep weapon access/physique; max HP stays 100.
		var new_max := 100.0
		var old_max := float(crime.get("player_max_hp"))
		crime.set("player_max_hp", new_max)
		if heal_bonus and new_max > old_max:
			crime.set("player_hp",
				minf(float(crime.get("player_hp")) + (new_max - old_max),
					new_max))
		# Weapon access perks (by name, table order-proof).
		var grants := {5: "Compact SMG", 8: "Shotgun", 12: "Assault Rifle"}
		var weapons: Array = crime.get("weapons")
		for need_lv in grants:
			if lv < int(need_lv):
				continue
			for wi in weapons.size():
				var w: Dictionary = weapons[wi]
				if _weapon_room.has(wi):
					continue # stored in weapon room stays stored
				if str(w.get("name", "")).contains(
						str(grants[need_lv]).split(" ")[-1]) \
						and not bool(w.get("unlocked", false)):
					w["unlocked"] = true
					if heal_bonus:
						_feedback("Level %d perk: %s unlocked!" % [lv,
							str(w["name"])])
	var hero: Node = _d.get("hero")
	if hero and "run_speed" in hero:
		# WS-A base sprint 8.7 (was 10.6, defeating foot-sync anchors);
		# level perk scaling retained.
		hero.set("run_speed", 7.0 * (1.0 + minf(0.02 * float(lv - 1), 0.20))) # MOVEMENT-FIX pure Run clip sprint base (anchor covers +20%)
	_perks_applied_level = lv
	_apply_physique()

# ------------------------------------------------------------- property
func owned_homes() -> Array:
	return _owned_homes.keys()

func is_home_owned(id: String) -> bool:
	return bool(_owned_homes.get(id, false))

func home_def(id: String) -> Dictionary:
	for h in HOMES:
		if str(h["id"]) == id:
			return h
	return {}

func buy_home(id: String) -> bool:
	var h := home_def(id)
	if h.is_empty() or is_home_owned(id) or _d == null:
		return false
	var price := int(h["price"])
	if int(_d.call("cash")) < price:
		_feedback("%s costs %d CR - you need %d more" % [str(h["name"]),
			price, price - int(_d.call("cash"))])
		return false
	_d.call("add_cash", -price, "Bought " + str(h["name"]))
	_owned_homes[id] = true
	_home_tiers[id] = int(h.get("tier", 1))
	_save_cfg()
	_refresh_signs()
	_rebuild_home_visuals()
	property_bought.emit(id)
	add_xp(60, "property")
	_feedback("🏠 %s is YOURS! Tier %d %s - upgrade in JOBS panel." % [
		str(h["name"]), home_tier(id), tier_name(home_tier(id))])
	return true

func _build_signs() -> void:
	for h in HOMES:
		var lbl := Label3D.new()
		lbl.name = "HomeSign_" + str(h["id"])
		lbl.position = (h["pos"] as Vector3) + Vector3(0, 4.6, 0)
		lbl.font_size = 72
		lbl.pixel_size = 0.008
		lbl.outline_size = 14
		lbl.outline_modulate = Color(0, 0, 0, 0.9)
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = true
		lbl.visibility_range_end = 220.0
		add_child(lbl)
		_signs[str(h["id"])] = lbl
	_refresh_signs()

func _refresh_signs() -> void:
	for h in HOMES:
		var lbl: Label3D = _signs.get(str(h["id"]))
		if lbl == null:
			continue
		if is_home_owned(str(h["id"])):
			lbl.text = "🏠 YOUR %s" % tier_name(home_tier(str(h["id"]))).to_upper()
			lbl.modulate = Color(0.45, 1.0, 0.55)
		else:
			lbl.text = "🏠 FOR SALE %d CR · %s" % [int(h["price"]),
				tier_name(int(h.get("tier", 1)))]
			lbl.modulate = Color(1.0, 0.85, 0.35)

# ------------------------------------------------- growing home tiers
func tier_name(tier: int) -> String:
	return str(TIER_NAMES.get(clampi(tier, 1, 3), "Apartment"))

func home_tier(id: String) -> int:
	if not is_home_owned(id):
		return 0
	return clampi(int(_home_tiers.get(id,
		int(home_def(id).get("tier", 1)))), 1, 3)

func garage_slots(id: String) -> int:
	return int(TIER_GARAGE_SLOTS.get(home_tier(id), 0))

func garage_cars(id: String) -> Array:
	return _garage.get(id, [])

func has_weapon_room() -> bool:
	for id in _owned_homes:
		if home_tier(str(id)) >= 3:
			return true
	return false

func upgrade_price(id: String) -> int:
	var t := home_tier(id)
	return int(TIER_UPGRADE_PRICE.get(t + 1, 0)) if t in [1, 2] else 0

func upgrade_home(id: String) -> bool:
	var h := home_def(id)
	if h.is_empty() or not is_home_owned(id) or _d == null:
		return false
	var t := home_tier(id)
	if t >= 3:
		_feedback("🏠 %s is already a Corniche Villa!" % str(h["name"]))
		return false
	var price := upgrade_price(id)
	if int(_d.call("cash")) < price:
		_feedback("Upgrade to %s costs %d CR - you need %d more" % [
			tier_name(t + 1), price, price - int(_d.call("cash"))])
		return false
	_d.call("add_cash", -price, "Upgraded " + str(h["name"]))
	_home_tiers[id] = t + 1
	_save_cfg()
	_refresh_signs()
	_rebuild_home_visuals()
	home_upgraded.emit(id, t + 1)
	add_xp(80, "home_upgrade")
	if t + 1 == 2:
		_feedback("🏠 %s is now a HOUSE with a %d-car garage!" % [
			str(h["name"]), garage_slots(id)])
	else:
		_feedback("🏠 %s is now a CORNICHE VILLA! Garage + weapon room!" % str(h["name"]))
	_refresh_panel()
	return true

## Home-local point -> world (facade rot, door faces local -Z).
func _home_local(id: String, local: Vector3) -> Vector3:
	var h := home_def(id)
	var basis := Basis(Vector3.UP, deg_to_rad(float(h.get("rot", 0.0))))
	return (h["pos"] as Vector3) + basis * local

func garage_pos(id: String) -> Vector3:
	return _home_local(id, Vector3(11.0, 0.0, -3.5))

func weapon_room_pos(id: String) -> Vector3:
	return _home_local(id, Vector3(-11.0, 0.0, -3.5))

## Nearest owned home with a garage (panel target), else "".
func garage_home_id() -> String:
	var pos := _player_pos()
	var best := ""
	var best_d := 1e18
	for id in _owned_homes:
		if garage_slots(str(id)) <= 0:
			continue
		var d := pos.distance_to(garage_pos(str(id)))
		if d < best_d:
			best_d = d
			best = str(id)
	return best

func _traffic() -> Node:
	return _d.get("traffic") if _d else null

## Nearest empty (no NPC driver) vehicle that can be stored.
func storable_vehicle_near(id: String) -> Node3D:
	var traffic := _traffic()
	if traffic == null or not traffic.has_method(
			"get_nearest_interactable_vehicle"):
		return null
	var v: Node3D = traffic.call("get_nearest_interactable_vehicle",
		garage_pos(id), 17.0)
	if v == null or not is_instance_valid(v):
		return null
	if v.has_method("is_occupied_by_npc") and bool(v.call("is_occupied_by_npc")):
		return null
	if bool(v.get("is_player_controlled")):
		return null
	return v

func store_car_in_garage(id: String) -> bool:
	if garage_slots(id) <= 0:
		_feedback("🚗 Upgrade to a House first to get a garage")
		return false
	if garage_cars(id).size() >= garage_slots(id):
		_feedback("🚗 Garage full (%d/%d) - take a car out first" % [
			garage_cars(id).size(), garage_slots(id)])
		return false
	var v := storable_vehicle_near(id)
	if v == null:
		_feedback("🚗 Park an empty car by the garage, then store it")
		return false
	var entry := {"cat": str(v.get("vehicle_category")),
		"name": str(v.get("vehicle_display_name")),
		"bike": bool(v.get("is_motorcycle"))}
	var cars: Array = garage_cars(id).duplicate(true)
	cars.append(entry)
	_garage[id] = cars
	# Hand the slot back to the traffic pool (unprotect first, exactly
	# the pool's own despawn path: hidden, physics off, parked far).
	v.set("is_parked_empty", false)
	v.set("has_npc_driver", false)
	if v.has_method("set_active_in_pool"):
		v.call("set_active_in_pool", false)
	_save_cfg()
	garage_changed.emit(id)
	add_xp(10, "garage_store")
	_feedback("🚗 %s stored in your garage (%d/%d)" % [entry["name"],
		cars.size(), garage_slots(id)])
	_refresh_panel()
	return true

func retrieve_car_from_garage(id: String, slot: int) -> bool:
	var cars: Array = garage_cars(id)
	if slot < 0 or slot >= cars.size():
		return false
	var traffic := _traffic()
	if traffic == null:
		return false
	var pool: Array = traffic.get("_pool")
	var chosen: Node3D = null
	for v in pool:
		if is_instance_valid(v) and not bool(v.get("is_active")) \
				and not bool(v.get("is_player_controlled")) \
				and not bool(v.get("is_parked_empty")) \
				and not bool(v.get("is_hijack_reserved")):
			chosen = v
			break
	if chosen == null:
		_feedback("🚗 No free vehicle slot right now - try again soon")
		return false
	var entry: Dictionary = cars[slot]
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261213 + slot * 131 + cars.size()
	# Mirror TrafficManager.promote_static_car_to_driveable ordering.
	if chosen.has_method("clear_pending_category"):
		chosen.call("clear_pending_category")
	chosen.call("set_active_in_pool", true)
	if "waypoints" in chosen:
		(chosen.get("waypoints") as Array).clear()
	chosen.set("wp_index", 0)
	chosen.set("is_parked_empty", true)
	chosen.set("has_npc_driver", false)
	chosen.set("current_speed", 0.0)
	chosen.set("velocity", Vector3.ZERO)
	if bool(entry.get("bike", false)):
		chosen.call("apply_bike_category", str(entry["cat"]), rng)
	else:
		chosen.call("apply_fleet_category", str(entry["cat"]), rng)
	var slots := garage_slots(id)
	var local := Vector3(11.0 + (float(slot) - float(slots - 1) * 0.5) * 3.8,
		0.35, -3.5)
	chosen.global_position = _home_local(id, local)
	chosen.rotation.y = deg_to_rad(float(home_def(id).get("rot", 0.0)))
	var left: Array = cars.duplicate(true)
	left.remove_at(slot)
	_garage[id] = left
	_save_cfg()
	garage_changed.emit(id)
	_feedback("🚗 %s is out - drive it!" % str(entry.get("name", "Car")))
	_refresh_panel()
	return true

# --------------------------------------------------------- weapon room
func weapon_room_stored() -> Dictionary:
	return _weapon_room.duplicate(true)

func _apply_weapon_room_locks() -> void:
	if _d == null:
		return
	var crime: Node = _d.get("crime")
	if crime == null:
		return
	var weapons: Array = crime.get("weapons")
	for idx in _weapon_room:
		if int(idx) >= 1 and int(idx) < weapons.size():
			weapons[int(idx)]["unlocked"] = false
	if _weapon_room.has(int(crime.get("current_weapon"))):
		crime.set("current_weapon", 0)

func store_weapon(idx: int) -> bool:
	if not has_weapon_room():
		_feedback("🔫 Weapon room comes with a Corniche Villa (Tier 3)")
		return false
	var crime: Node = _d.get("crime") if _d else null
	if crime == null or idx < 1:
		return false
	var weapons: Array = crime.get("weapons")
	if idx >= weapons.size() or _weapon_room.has(idx) \
			or not bool(weapons[idx].get("unlocked", false)):
		return false
	_weapon_room[idx] = {"mag": int(weapons[idx].get("mag", 0)),
		"reserve": int(weapons[idx].get("reserve", 0))}
	weapons[idx]["unlocked"] = false
	if int(crime.get("current_weapon")) == idx:
		crime.call("select_weapon", 0)
	_save_cfg()
	weapon_room_changed.emit(idx, true)
	_feedback("🔫 %s stored in your weapon room" % str(weapons[idx]["name"]))
	_refresh_panel()
	return true

func take_weapon(idx: int) -> bool:
	if not _weapon_room.has(idx):
		return false
	var crime: Node = _d.get("crime") if _d else null
	if crime == null:
		return false
	var weapons: Array = crime.get("weapons")
	if idx < 1 or idx >= weapons.size():
		return false
	var saved: Dictionary = _weapon_room[idx]
	weapons[idx]["unlocked"] = true
	weapons[idx]["mag"] = int(saved.get("mag", weapons[idx].get("mag", 0)))
	weapons[idx]["reserve"] = int(saved.get("reserve",
		weapons[idx].get("reserve", 0)))
	_weapon_room.erase(idx)
	_save_cfg()
	weapon_room_changed.emit(idx, false)
	crime.call("select_weapon", idx)
	_feedback("🔫 %s taken from weapon room" % str(weapons[idx]["name"]))
	_refresh_panel()
	return true

# ------------------------------------------- grown-home visuals (cheap
# shared-material boxes, no colliders, labels culled at 220 m)
var _home_mats: Dictionary = {}

func _home_mat(key: String, color: Color) -> Material:
	if not _home_mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.85
		_home_mats[key] = m
	return _home_mats[key]

func _home_box(parent: Node3D, size: Vector3, pos: Vector3,
		mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func _home_label(parent: Node3D, text: String, pos: Vector3,
		color: Color) -> void:
	var lbl := Label3D.new()
	lbl.text = text
	lbl.position = pos
	lbl.font_size = 64
	lbl.pixel_size = 0.011
	lbl.modulate = color
	lbl.outline_size = 12
	lbl.outline_modulate = Color(0, 0, 0, 0.9)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.visibility_range_end = 220.0
	parent.add_child(lbl)

func _rebuild_home_visuals() -> void:
	for id in _home_nodes:
		var n: Node = _home_nodes[id]
		if is_instance_valid(n):
			n.queue_free()
	_home_nodes.clear()
	for h in HOMES:
		var id := str(h["id"])
		if home_tier(id) < 2:
			continue
		var root := Node3D.new()
		root.name = "GrownHome_" + id
		root.position = h["pos"]
		root.rotation.y = deg_to_rad(float(h.get("rot", 0.0)))
		add_child(root)
		_home_nodes[id] = root
		_build_garage_visual(root, id)
		if home_tier(id) >= 3:
			_build_weapon_room_visual(root)
			# Corniche Villa dressing: hedges + gold lamp posts.
			var hedge := _home_mat("hedge", Color(0.16, 0.42, 0.20))
			_home_box(root, Vector3(7.0, 0.8, 0.7), Vector3(0, 0.4, -6.6), hedge)
			var gold := _home_mat("gold", Color(0.85, 0.62, 0.18))
			for sx in [-5.5, 5.5]:
				_home_box(root, Vector3(0.16, 2.6, 0.16),
					Vector3(sx, 1.3, -6.6), gold)
				_home_box(root, Vector3(0.42, 0.42, 0.42),
					Vector3(sx, 2.8, -6.6),
					_home_mat("lamp", Color(1.0, 0.9, 0.55)))

func _build_garage_visual(root: Node3D, id: String) -> void:
	var tier := home_tier(id)
	var slots := garage_slots(id)
	var w := float(slots) * 3.8 + 0.8
	var cx := 11.0
	var cz := -3.5
	var concrete := _home_mat("concrete", Color(0.62, 0.63, 0.65))
	var wall := _home_mat("gwall", Color(0.88, 0.84, 0.76))
	var inner := _home_mat("ginner", Color(0.32, 0.34, 0.38))
	var roof := _home_mat("groof3" if tier >= 3 else "groof2",
		Color(0.72, 0.52, 0.16) if tier >= 3 else Color(0.16, 0.45, 0.48))
	_home_box(root, Vector3(w, 0.14, 7.6), Vector3(cx, 0.07, cz), concrete)
	_home_box(root, Vector3(w + 0.7, 0.28, 8.0), Vector3(cx, 3.25, cz), roof)
	_home_box(root, Vector3(w, 3.1, 0.25), Vector3(cx, 1.55, cz + 3.65), inner)
	_home_box(root, Vector3(w + 0.4, 0.55, 0.3), Vector3(cx, 2.95, cz - 3.8), roof)
	for sx in [-0.5, 0.5]:
		for sz in [-3.55, 3.55]:
			_home_box(root, Vector3(0.3, 3.1, 0.3),
				Vector3(cx + sx * (w - 0.4), 1.55, cz + sz), wall)
	var line := _home_mat("slotline", Color(0.95, 0.85, 0.30))
	for i in slots:
		var lx := cx + (float(i) - float(slots - 1) * 0.5) * 3.8
		_home_box(root, Vector3(0.14, 0.03, 6.4), Vector3(lx - 1.7, 0.16, cz), line)
		_home_box(root, Vector3(0.14, 0.03, 6.4), Vector3(lx + 1.7, 0.16, cz), line)
	_home_label(root, "🚗 GARAGE · %d CARS" % slots,
		Vector3(cx, 4.3, cz - 2.0), Color(0.45, 0.95, 1.0))

func _build_weapon_room_visual(root: Node3D) -> void:
	var cx := -11.0
	var cz := -3.5
	var concrete := _home_mat("concrete", Color(0.62, 0.63, 0.65))
	var wall := _home_mat("wwall", Color(0.30, 0.30, 0.36))
	var roof := _home_mat("groof3", Color(0.72, 0.52, 0.16))
	_home_box(root, Vector3(6.4, 0.14, 7.6), Vector3(cx, 0.07, cz), concrete)
	_home_box(root, Vector3(7.1, 0.28, 8.0), Vector3(cx, 3.25, cz), roof)
	_home_box(root, Vector3(6.4, 3.1, 0.25), Vector3(cx, 1.55, cz + 3.65), wall)
	_home_box(root, Vector3(0.25, 3.1, 7.4), Vector3(cx - 3.1, 1.55, cz), wall)
	_home_box(root, Vector3(0.25, 3.1, 7.4), Vector3(cx + 3.1, 1.55, cz), wall)
	# Gun rack on the back wall: panel + 3 rifle silhouettes + crates.
	_home_box(root, Vector3(5.2, 2.0, 0.12), Vector3(cx, 1.5, cz + 3.45),
		_home_mat("rack", Color(0.18, 0.16, 0.14)))
	var gun := _home_mat("gun", Color(0.08, 0.08, 0.10))
	for i in 3:
		var gx := cx - 1.6 + float(i) * 1.6
		_home_box(root, Vector3(0.16, 1.5, 0.16), Vector3(gx, 1.55, cz + 3.3), gun)
		_home_box(root, Vector3(0.30, 0.5, 0.18), Vector3(gx, 0.95, cz + 3.3), gun)
	var crate := _home_mat("crate", Color(0.25, 0.38, 0.20))
	_home_box(root, Vector3(1.1, 0.7, 0.8), Vector3(cx - 2.2, 0.5, cz + 2.6), crate)
	_home_box(root, Vector3(1.1, 0.7, 0.8), Vector3(cx + 2.2, 0.5, cz + 2.6), crate)
	_home_box(root, Vector3(0.9, 0.6, 0.7), Vector3(cx + 2.2, 1.15, cz + 2.6), crate)
	_home_label(root, "🔫 WEAPON ROOM", Vector3(cx, 4.3, cz - 2.0),
		Color(1.0, 0.55, 0.45))

# ------------------------------------------------------------- outfits
func outfit_idx() -> int:
	return _outfit_idx

func buy_or_wear_outfit(idx: int) -> bool:
	if idx < 0 or idx >= OUTFITS.size() or _d == null:
		return false
	var o: Dictionary = OUTFITS[idx]
	if not bool(_owned_outfits.get(idx, false)):
		if level() < int(o.get("level", 1)):
			_feedback("👕 %s outfit unlocks at level %d (you: %d)" % [
				str(o["name"]), int(o.get("level", 1)), level()])
			return false
		var price := int(o["price"])
		if int(_d.call("cash")) < price:
			_feedback("%s outfit costs %d CR" % [str(o["name"]), price])
			return false
		_d.call("add_cash", -price, str(o["name"]) + " outfit")
		_owned_outfits[idx] = true
		add_xp(15, "outfit")
	_outfit_idx = idx
	_save_cfg()
	_outfit_applied = false
	_apply_outfit()
	outfit_changed.emit(idx)
	_feedback("👕 Wearing: %s outfit" % str(o["name"]))
	return true

func _apply_outfit() -> void:
	if _d == null:
		return
	var hero: Node = _d.get("hero")
	if hero == null:
		return
	var o: Dictionary = OUTFITS[_outfit_idx]
	var done := false
	for n in hero.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var m: Material = mi.get_surface_override_material(s)
			if m == null:
				m = mi.mesh.surface_get_material(s)
			if not (m is StandardMaterial3D):
				continue
			var nm := (m as StandardMaterial3D).resource_name.to_lower()
			var tint := Color(0, 0, 0, 0)
			if nm.contains("shirt") and not nm.contains("button"):
				tint = o["shirt"]
			elif nm.contains("shorts"):
				tint = o["shorts"]
			if tint.a == 0.0:
				continue
			var dup := (m as StandardMaterial3D).duplicate() \
				as StandardMaterial3D
			# Preserve authored albedo for untextured parts (collar etc.):
			# tint multiplies it; textured parts authored white.
			var base: Color = (m as StandardMaterial3D).albedo_color
			dup.albedo_color = Color(base.r * tint.r, base.g * tint.g,
				base.b * tint.b, base.a)
			mi.set_surface_override_material(s, dup)
			done = true
	_outfit_applied = done
	if done:
		print("[Economy] outfit applied idx=", _outfit_idx)

# ------------------------------------------------------------- jobs
func active_job() -> String:
	if _amb_state != "":
		return "ambulance"
	if _fire_job:
		return "fire"
	var pickups := _pickups()
	if pickups and int(pickups.call("taxi_state")) != 0:
		return "taxi"
	var pro := _pro()
	if pro and str(pro.call("courier_state")) != "":
		return "delivery"
	if pro and str(pro.call("race_state")) != "":
		return "race"
	return ""

func job_status(id: String) -> Dictionary:
	var pos := _player_pos()
	match id:
		"taxi":
			var p := _pickups()
			var on := p != null and int(p.call("taxi_state")) != 0
			return {"label": "🚕 Taxi", "state": "active" if on else "idle",
				"detail": "passenger waiting" if on else "fares anywhere"}
		"delivery":
			var pro := _pro()
			var st := str(pro.call("courier_state")) if pro else ""
			var info: Dictionary = pro.call("courier_info") if pro else {}
			return {"label": "📦 Delivery",
				"state": "active" if st != "" else "idle",
				"detail": str(info.get("detail", ""))}
		"race":
			var pro2 := _pro()
			var st2 := str(pro2.call("race_state")) if pro2 else ""
			return {"label": "🏁 Harbor Sprint race",
				"state": "active" if st2 != "" else "idle",
				"detail": "%d m to start" % int(pos.distance_to(RACE_START))}
		"ambulance":
			return {"label": "🚑 Ambulance",
				"state": "active" if _amb_state != "" else "idle",
				"detail": ("patient %d m" % int(pos.distance_to(_amb_target))
					if _amb_state == "to_patient" else
					"hospital %d m" % int(pos.distance_to(HOSPITAL_POS))
					if _amb_state == "to_hospital" else "save a patient")}
		"fire":
			var crash := _crash()
			var fp: Vector3 = crash.call("active_fire_pos") if crash \
				else Vector3.INF
			return {"label": "🚒 Firefighter",
				"state": "active" if _fire_job else "idle",
				"detail": ("fire %d m" % int(pos.distance_to(fp))
					if fp != Vector3.INF else "put out a fire")}
	return {}

func job_streak_count() -> int:
	return _job_streak

func featured_job() -> String:
	return _featured_job

## WS-C: call on every finished side job. Pays the streak/featured
## top-up on top of the job's own pay and announces the chain.
func _register_job_done(id: String, base_pay: int) -> int:
	_job_streak += 1
	var pct := mini(_job_streak, 5) * 10 # +10% per chain link, cap +50%
	var bonus := int(base_pay * pct / 100.0)
	var featured := id == _featured_job
	if featured:
		bonus += base_pay # featured job: x2 total top-up
	if bonus > 0 and _d:
		_d.call("add_cash", bonus, "Job streak bonus")
	job_streak.emit(_job_streak, bonus)
	if featured:
		_feedback("⭐ FEATURED job done! Streak x%d — bonus +%d CR. Keep the chain going!" % [
			_job_streak, bonus])
		_rotate_featured()
	elif bonus > 0:
		_feedback("🔥 Job streak x%d — bonus +%d CR! Next job pays +%d%%" % [
			_job_streak, bonus, mini(_job_streak + 1, 5) * 10])
	return bonus

func _rotate_featured() -> void:
	var i := JOB_IDS.find(_featured_job)
	_featured_job = JOB_IDS[(i + 1) % JOB_IDS.size()]
	_featured_t = FEATURED_PERIOD_S
	_feedback("⭐ New FEATURED job: %s — finish it for x2 bonus (JOBS panel)" %
		str(job_status(_featured_job)["label"]))

func toggle_job(id: String) -> void:
	match id:
		"taxi":
			var p := _pickups()
			if p:
				var was := int(p.call("taxi_state")) != 0
				p.call("toggle_taxi")
				if not was:
					job_started.emit(id)
		"delivery":
			var pro := _pro()
			if pro:
				if str(pro.call("courier_state")) != "":
					_feedback("📦 Delivery in progress - follow the marker")
				elif bool(pro.call("try_start_courier")):
					job_started.emit(id)
				else:
					var info: Dictionary = pro.call("courier_info")
					_feedback("📦 Pick up at %s (%d m) - orange marker" % [
						str(info.get("from", "the marker")),
						int(_player_pos().distance_to(
							info.get("pickup_pos", _player_pos())))])
		"race":
			var pro2 := _pro()
			if pro2:
				if str(pro2.call("race_state")) != "":
					_feedback("🏁 Race in progress!")
				elif bool(pro2.call("try_start_race")):
					job_started.emit(id)
				else:
					_feedback("🏁 Race start is %d m away - drive there in a vehicle" % int(_player_pos().distance_to(RACE_START)))
		"ambulance":
			if _amb_state != "":
				_end_ambulance(false)
			else:
				_start_ambulance()
		"fire":
			if _fire_job:
				_fire_job = false
				_feedback("🚒 Fire shift ended")
			else:
				_start_fire_job()
	_refresh_panel()

func _start_ambulance() -> void:
	var pos := _player_pos()
	var best: Vector3 = PATIENT_POINTS[0]
	var best_score := -1.0
	for p in PATIENT_POINTS:
		var d := pos.distance_to(p)
		if d < 80.0:
			continue
		var score := _rng.randf() * 300.0 - absf(d - 300.0)
		if score > best_score:
			best_score = score
			best = p
	_amb_state = "to_patient"
	_amb_target = best
	_amb_from = best
	_place_job_marker(best, Color(1.0, 0.35, 0.4), "🚑 PATIENT")
	_build_patient(best)
	job_started.emit("ambulance")
	_feedback("🚑 Ambulance: reach the patient (%d m)" % int(
		pos.distance_to(best)))

func _end_ambulance(done: bool) -> void:
	if done:
		var dist := _amb_from.distance_to(HOSPITAL_POS)
		var pay := 120 + int(dist * 0.4)
		if _d:
			_d.call("add_cash", pay, "Ambulance rescue")
			_d.call("snd_stinger", "mission_complete")
		_jobs_done["ambulance"] = int(_jobs_done.get("ambulance", 0)) + 1
		_save_cfg()
		job_done.emit("ambulance", pay)
		add_xp(35, "ambulance")
		_feedback("🚑 Patient saved! +%d CR" % pay)
		_register_job_done("ambulance", pay)
	else:
		_feedback("🚑 Ambulance shift ended")
	_amb_state = ""
	if _amb_marker and is_instance_valid(_amb_marker):
		_amb_marker.queue_free()
	_amb_marker = null
	if _patient and is_instance_valid(_patient):
		_patient.queue_free()
	_patient = null

func _start_fire_job() -> void:
	var crash := _crash()
	if crash == null:
		return
	_fire_job = true
	_fire_spray_t = 0.0
	job_started.emit("fire")
	var fp: Vector3 = crash.call("active_fire_pos")
	if fp != Vector3.INF:
		_feedback("🚒 Fire reported %d m away - stop beside it to spray!" % int(_player_pos().distance_to(fp)))
		return
	# Controlled training fire via CrashSystem's own fire pool (no
	# wanted, no truck — the player is the firefighter).
	var pos := _player_pos()
	var best: Vector3 = FIRE_POINTS[0]
	var bd := 1e9
	for p in FIRE_POINTS:
		var d := pos.distance_to(p)
		if d < bd and d > 60.0:
			bd = d
			best = p
	crash.call("ignite_at", best, 0.7)
	_feedback("🚒 Fire reported %d m away - stop beside it to spray!" % int(pos.distance_to(best)))

func _place_job_marker(pos: Vector3, color: Color, text: String) -> void:
	if _amb_marker and is_instance_valid(_amb_marker):
		_amb_marker.queue_free()
	_amb_marker = Node3D.new()
	_amb_marker.position = pos
	add_child(_amb_marker)
	var cyl := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.8
	cm.bottom_radius = 1.8
	cm.height = 16.0
	cyl.mesh = cm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, 0.35)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.no_depth_test = true
	cyl.material_override = m
	cyl.position.y = 8.0
	cyl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_amb_marker.add_child(cyl)
	var lbl := Label3D.new()
	lbl.text = text
	lbl.position.y = 4.6
	lbl.font_size = 64
	lbl.pixel_size = 0.005
	lbl.modulate = color
	lbl.outline_size = 12
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.visibility_range_end = 400.0
	_amb_marker.add_child(lbl)

func _build_patient(pos: Vector3) -> void:
	if _patient and is_instance_valid(_patient):
		_patient.queue_free()
	_patient = Node3D.new()
	_patient.position = pos + Vector3(2.5, 0, 0)
	add_child(_patient)
	# Phase 2 WS-C: real body lying under a blanket (was capsule+box).
	var built: Dictionary = _Bodies.build("mission", _patient)
	if not built.is_empty():
		var body: Node3D = built["node"]
		body.rotation_degrees.x = -90.0 # lying on back, head toward -Z
		body.position = Vector3(0, 0.32, 0.85)
		_patient.add_child(body)
		_Bodies.dress(body, Color(0.92, 0.92, 0.94),
			Color(0.55, 0.65, 0.75), Color(1.05, 0.95, 0.88),
			Color(0.35, 0.25, 0.18))
		built["graph"].set_locomotion(Vector2.ZERO)
		built["graph"].set_action_loop("wsb/Idle_Loop", 0.55)
	var blanket := MeshInstance3D.new()
	var bb := BoxMesh.new()
	bb.size = Vector3(0.62, 0.14, 1.05)
	blanket.mesh = bb
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(0.85, 0.2, 0.22)
	blanket.material_override = rm
	blanket.position = Vector3(0, 0.42, 0.25)
	blanket.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_patient.add_child(blanket)

# ------------------------------------------------------------- helpers
func _feedback(msg: String) -> void:
	if _d:
		_d.call("feedback", msg)

func _player_pos() -> Vector3:
	return _d.call("player_pos") if _d else Vector3.ZERO

func _pickups() -> Node:
	return get_tree().get_first_node_in_group("pickups")

func _pro() -> Node:
	return get_tree().get_first_node_in_group("pro_ideas")

func _crash() -> Node:
	if _d == null:
		return null
	var police: Node = _d.get("police")
	return police.get("crash_system") if police else null

# ------------------------------------------------------------- process
func _process(delta: float) -> void:
	if _d == null:
		return
	if not _outfit_applied:
		_apply_outfit()
	_apply_physique()
	_poll_t -= delta
	if _poll_t <= 0.0:
		_poll_t = 0.5
		_poll_xp()
		_update_context()
		if _panel and _panel.visible:
			_refresh_panel()
	# Ambulance legs.
	if _amb_state == "to_patient":
		if _player_pos().distance_to(_amb_target) < 5.0:
			_amb_state = "to_hospital"
			_place_job_marker(HOSPITAL_POS, Color(0.4, 1.0, 0.55),
				"🏥 HOSPITAL")
			if _patient and is_instance_valid(_patient):
				_patient.visible = false # aboard
			_feedback("🚑 Patient aboard - drive to the hospital!")
	elif _amb_state == "to_hospital":
		if _player_pos().distance_to(HOSPITAL_POS) < 9.0:
			_end_ambulance(true)
			_refresh_panel()
	# Fire spraying: stopped/slow beside the fire.
	if _fire_job:
		_update_fire_job(delta)
	# WS-C featured-job rotation.
	_featured_t -= delta
	if _featured_t <= 0.0:
		_rotate_featured()
	# Passive income (turf + rent).
	_income_t -= delta
	if _income_t <= 0.0:
		_income_t = INCOME_PERIOD_S
		var gangs: Node = _d.get("gangs")
		var turfs := int(gangs.call("owned_turf_count")) if gangs \
			and gangs.has_method("owned_turf_count") else 0
		var rent := 0
		for hid in _owned_homes:
			rent += int(TIER_RENT.get(home_tier(str(hid)), HOME_INCOME))
		var amount := turfs * TURF_INCOME + rent
		if amount > 0:
			_d.call("add_cash", amount, "Turf + rent income")
			income_paid.emit(amount)

func _update_fire_job(delta: float) -> void:
	var crash := _crash()
	if crash == null:
		return
	var fp: Vector3 = crash.call("active_fire_pos")
	if fp == Vector3.INF:
		return # truck/burnout beat the player; shift stays open
	var dist := _player_pos().distance_to(fp)
	var speed := float(_d.call("player_speed"))
	var spraying := dist < 11.0 and speed < 2.5
	if _spray == null:
		_spray = CPUParticles3D.new()
		_spray.amount = 70
		_spray.lifetime = 0.7
		_spray.direction = Vector3(0, 0.55, -1)
		_spray.spread = 14.0
		_spray.initial_velocity_min = 9.0
		_spray.initial_velocity_max = 12.0
		_spray.gravity = Vector3(0, -9.8, 0)
		_spray.emitting = false
		var sm := SphereMesh.new()
		sm.radius = 0.07
		sm.height = 0.14
		sm.radial_segments = 6
		sm.rings = 3
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.55, 0.8, 1.0, 0.8)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.material = mat
		_spray.mesh = sm
		add_child(_spray)
	_spray.emitting = spraying
	if spraying:
		var from := _player_pos() + Vector3(0, 1.4, 0)
		_spray.global_position = from
		_spray.look_at(fp + Vector3(0, 0.6, 0), Vector3.UP)
		_fire_spray_t += delta
		var put_out := bool(crash.call("extinguish_by_player", delta))
		if _fire_spray_t >= 3.5 or put_out:
			if not put_out:
				crash.call("extinguish_by_player", 99.0)
			_spray.emitting = false
			_fire_job = false
			var pay := 180
			_d.call("add_cash", pay, "Fire put out")
			_d.call("snd_stinger", "mission_complete")
			_jobs_done["fire"] = int(_jobs_done.get("fire", 0)) + 1
			_save_cfg()
			job_done.emit("fire", pay)
			add_xp(40, "fire")
			_feedback("🚒 You put out the fire! +%d CR" % pay)
			_register_job_done("fire", pay)
			_refresh_panel()

func _poll_xp() -> void:
	var missions: Node = _d.get("missions")
	if missions:
		var done := int(missions.get("completed"))
		if _base_missions < 0:
			_base_missions = done
		elif done > _base_missions:
			add_xp(50 * (done - _base_missions), "mission")
			_base_missions = done
	var pickups := _pickups()
	if pickups:
		var stats: Dictionary = pickups.get("stats")
		var fares := int(stats.get("taxi_fares", 0))
		if _base_taxi < 0:
			_base_taxi = fares
		elif fares > _base_taxi:
			add_xp(25 * (fares - _base_taxi), "taxi")
			_jobs_done["taxi"] = int(_jobs_done.get("taxi", 0)) \
				+ (fares - _base_taxi)
			_register_job_done("taxi", 90)
			_save_cfg()
			_base_taxi = fares
	var pro := _pro()
	if pro and pro.has_method("courier_done_count"):
		var cd := int(pro.call("courier_done_count"))
		if _base_courier < 0:
			_base_courier = cd
		elif cd > _base_courier:
			add_xp(35 * (cd - _base_courier), "delivery")
			_jobs_done["delivery"] = int(_jobs_done.get("delivery", 0)) \
				+ (cd - _base_courier)
			_register_job_done("delivery", 200)
			_save_cfg()
			_base_courier = cd
		var rw := int(pro.call("race_wins"))
		if _base_race_wins < 0:
			_base_race_wins = rw
		elif rw > _base_race_wins:
			add_xp(60 * (rw - _base_race_wins), "race")
			_jobs_done["race"] = int(_jobs_done.get("race", 0)) \
				+ (rw - _base_race_wins)
			_register_job_done("race", 500)
			_save_cfg()
			_base_race_wins = rw
	var gangs: Node = _d.get("gangs")
	if gangs and gangs.has_method("ko_count"):
		var kos := int(gangs.call("ko_count"))
		if _base_kos < 0:
			_base_kos = kos
		elif kos > _base_kos:
			add_xp(12 * (kos - _base_kos), "combat")
			_base_kos = kos

# ------------------------------------------------------------- touch UI
func _style(bg: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.corner_radius_top_left = 16
	s.corner_radius_top_right = 16
	s.corner_radius_bottom_left = 16
	s.corner_radius_bottom_right = 16
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "EconomyUI"
	layer.layer = 6
	add_child(layer)
	_ctx_btn = Button.new()
	_ctx_btn.name = "EconomyContextButton"
	_ctx_btn.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_ctx_btn.offset_left = -145
	_ctx_btn.offset_right = 145
	_ctx_btn.offset_top = -252
	_ctx_btn.offset_bottom = -196
	_ctx_btn.add_theme_font_size_override("font_size", 20)
	_ctx_btn.add_theme_stylebox_override("normal",
		_style(Color(0.08, 0.10, 0.16, 0.88)))
	_ctx_btn.add_theme_stylebox_override("pressed",
		_style(Color(0.16, 0.30, 0.20, 0.95)))
	_ctx_btn.add_theme_color_override("font_color", Color(1, 0.92, 0.6))
	_ctx_btn.pressed.connect(_on_context_pressed)
	layer.add_child(_ctx_btn)
	# Panel (jobs / outfits / homes), hidden until tapped.
	_panel = PanelContainer.new()
	_panel.name = "EconomyPanel"
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.offset_left = -330
	_panel.offset_right = 330
	_panel.offset_top = -300
	_panel.offset_bottom = 300
	_panel.add_theme_stylebox_override("panel",
		_style(Color(0.05, 0.07, 0.12, 0.94)))
	_panel.visible = false
	layer.add_child(_panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_panel.add_child(scroll)
	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 8)
	scroll.add_child(vbox)
	_panel_info = Label.new()
	_panel_info.add_theme_font_size_override("font_size", 19)
	_panel_info.add_theme_color_override("font_color", Color(1, 0.92, 0.6))
	vbox.add_child(_panel_info)
	# START JOB check (2026-12-15): the only CLOSE sat below the
	# scroll fold and the context button that toggles this panel is
	# covered by the panel itself, so on touch the panel could trap
	# the screen (covering shop bar / START JOB) with no visible
	# way out. A CLOSE at the top is always reachable.
	var close_top := Button.new()
	close_top.name = "EconomyCloseTop"
	close_top.text = "✕ CLOSE"
	close_top.custom_minimum_size = Vector2(0, 54)
	close_top.add_theme_font_size_override("font_size", 19)
	close_top.pressed.connect(func() -> void: _panel.visible = false)
	vbox.add_child(close_top)
	for id in ["taxi", "delivery", "race", "ambulance", "fire"]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 18)
		lbl.add_theme_color_override("font_color", Color.WHITE)
		row.add_child(lbl)
		var btn := Button.new()
		btn.name = "JobBtn_" + id
		btn.custom_minimum_size = Vector2(130, 52)
		btn.add_theme_font_size_override("font_size", 18)
		btn.pressed.connect(toggle_job.bind(id))
		row.add_child(btn)
		vbox.add_child(row)
		_panel_rows[id] = {"status": lbl, "btn": btn}
	var outfit_lbl := Label.new()
	outfit_lbl.text = "👕 Outfits (Fashion Boutique)"
	outfit_lbl.add_theme_font_size_override("font_size", 18)
	outfit_lbl.add_theme_color_override("font_color", Color.WHITE)
	vbox.add_child(outfit_lbl)
	var orow := GridContainer.new()
	orow.columns = 4
	orow.add_theme_constant_override("h_separation", 8)
	orow.add_theme_constant_override("v_separation", 8)
	for i in OUTFITS.size():
		var ob := Button.new()
		ob.name = "OutfitBtn_%d" % i
		ob.custom_minimum_size = Vector2(150, 52)
		ob.add_theme_font_size_override("font_size", 15)
		ob.pressed.connect(buy_or_wear_outfit.bind(i))
		orow.add_child(ob)
		_panel_rows["outfit_%d" % i] = {"btn": ob}
	vbox.add_child(orow)
	var home_lbl := Label.new()
	home_lbl.text = "🏠 Homes: Apartment → House (garage) → Corniche Villa (weapon room)"
	home_lbl.add_theme_font_size_override("font_size", 18)
	home_lbl.add_theme_color_override("font_color", Color.WHITE)
	vbox.add_child(home_lbl)
	for h in HOMES:
		var hrow := HBoxContainer.new()
		hrow.add_theme_constant_override("separation", 10)
		var hl := Label.new()
		hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hl.add_theme_font_size_override("font_size", 16)
		hl.add_theme_color_override("font_color", Color(0.85, 0.9, 1.0))
		hrow.add_child(hl)
		var hb := Button.new()
		hb.name = "HomeBtn_" + str(h["id"])
		hb.custom_minimum_size = Vector2(210, 52)
		hb.add_theme_font_size_override("font_size", 16)
		hb.pressed.connect(_on_home_btn.bind(str(h["id"])))
		hrow.add_child(hb)
		vbox.add_child(hrow)
		_panel_rows["home_" + str(h["id"])] = {"status": hl, "btn": hb}
	# Garage section (nearest owned House/Villa).
	var garage_lbl := Label.new()
	garage_lbl.name = "GarageHeader"
	garage_lbl.add_theme_font_size_override("font_size", 18)
	garage_lbl.add_theme_color_override("font_color", Color.WHITE)
	vbox.add_child(garage_lbl)
	_panel_rows["garage_header"] = {"status": garage_lbl}
	var store_btn := Button.new()
	store_btn.name = "GarageStoreBtn"
	store_btn.custom_minimum_size = Vector2(0, 52)
	store_btn.add_theme_font_size_override("font_size", 17)
	store_btn.pressed.connect(_on_garage_store_btn)
	vbox.add_child(store_btn)
	_panel_rows["garage_store"] = {"btn": store_btn}
	for i in 3:
		var tb := Button.new()
		tb.name = "GarageTakeBtn_%d" % i
		tb.custom_minimum_size = Vector2(0, 52)
		tb.add_theme_font_size_override("font_size", 17)
		tb.pressed.connect(_on_garage_take_btn.bind(i))
		vbox.add_child(tb)
		_panel_rows["garage_take_%d" % i] = {"btn": tb}
	# Weapon room section (Corniche Villa).
	var weapon_lbl := Label.new()
	weapon_lbl.name = "WeaponRoomHeader"
	weapon_lbl.add_theme_font_size_override("font_size", 18)
	weapon_lbl.add_theme_color_override("font_color", Color.WHITE)
	vbox.add_child(weapon_lbl)
	_panel_rows["weapon_header"] = {"status": weapon_lbl}
	var wgrid := GridContainer.new()
	wgrid.columns = 3
	wgrid.add_theme_constant_override("h_separation", 8)
	wgrid.add_theme_constant_override("v_separation", 8)
	for i in range(1, 6):
		var wb := Button.new()
		wb.name = "WeaponRoomBtn_%d" % i
		wb.custom_minimum_size = Vector2(200, 52)
		wb.add_theme_font_size_override("font_size", 15)
		wb.pressed.connect(_on_weapon_room_btn.bind(i))
		wgrid.add_child(wb)
		_panel_rows["weapon_%d" % i] = {"btn": wb}
	vbox.add_child(wgrid)
	var close := Button.new()
	close.name = "EconomyClose"
	close.text = "CLOSE"
	close.custom_minimum_size = Vector2(0, 54)
	close.add_theme_font_size_override("font_size", 19)
	close.pressed.connect(func() -> void: _panel.visible = false)
	vbox.add_child(close)
	_update_context()

func _on_home_btn(id: String) -> void:
	if is_home_owned(id):
		upgrade_home(id)
	else:
		buy_home(id)
	_refresh_panel()
	_update_context()

func _on_garage_store_btn() -> void:
	var id := garage_home_id()
	if id != "":
		store_car_in_garage(id)
	_refresh_panel()

func _on_garage_take_btn(slot: int) -> void:
	var id := garage_home_id()
	if id != "":
		retrieve_car_from_garage(id, slot)
	_refresh_panel()

func _on_weapon_room_btn(idx: int) -> void:
	if _weapon_room.has(idx):
		take_weapon(idx)
	else:
		store_weapon(idx)
	_refresh_panel()

func _update_context() -> void:
	if _ctx_btn == null or _d == null:
		return
	var pos := _player_pos()
	_ctx_action = "panel"
	_ctx_arg = ""
	var text := "💼 JOBS · ⭐ %s x2 · LV %d" % [
		str(job_status(_featured_job)["label"]), level()]
	# Near your garage / weapon room?
	for h in HOMES:
		var hid := str(h["id"])
		if home_tier(hid) >= 3 and pos.distance_to(weapon_room_pos(hid)) < 9.0:
			text = "🔫 WEAPON ROOM - tap to store/swap"
			break
		if garage_slots(hid) > 0 and pos.distance_to(garage_pos(hid)) < 11.0:
			if garage_cars(hid).size() < garage_slots(hid) \
					and storable_vehicle_near(hid) != null:
				_ctx_action = "store_car"
				_ctx_arg = hid
				text = "🚗 STORE CAR IN GARAGE (%d/%d)" % [
					garage_cars(hid).size(), garage_slots(hid)]
			else:
				text = "🚗 GARAGE (%d/%d) - tap to take a car" % [
					garage_cars(hid).size(), garage_slots(hid)]
			break
	# Near a home door?
	for h in HOMES:
		if not text.begins_with("💼 JOBS"):
			break
		if pos.distance_to(h["pos"]) < 8.0:
			if is_home_owned(str(h["id"])):
				_ctx_action = "rest"
				_ctx_arg = str(h["id"])
				text = "🏠 YOUR HOME - tap to rest"
			else:
				_ctx_action = "buy_home"
				_ctx_arg = str(h["id"])
				text = "🏠 BUY %s - %d CR" % [str(h["name"]),
					int(h["price"])]
			break
	if _ctx_action == "panel" and pos.distance_to(BOUTIQUE_POS) < 9.0:
		_ctx_action = "outfits"
		text = "👕 OUTFITS - tap to shop"
	if _ctx_action == "panel" and _amb_state != "":
		text = "🚑 %s" % str(job_status("ambulance")["detail"])
	elif _ctx_action == "panel" and _fire_job:
		text = "🚒 %s" % str(job_status("fire")["detail"])
	_ctx_btn.text = text

func _on_context_pressed() -> void:
	match _ctx_action:
		"store_car":
			store_car_in_garage(_ctx_arg)
		"buy_home":
			buy_home(_ctx_arg)
		"rest":
			if _d:
				_d.call("heal_player", 1000.0)
			_feedback("🏠 Rested at home - full health!")
		"outfits", "panel":
			_panel.visible = not _panel.visible
			if _panel.visible:
				_refresh_panel()
	_update_context()

func _refresh_panel() -> void:
	if _panel == null or not _panel.visible:
		return
	var gangs: Node = _d.get("gangs") if _d else null
	var turfs := int(gangs.call("owned_turf_count")) if gangs \
		and gangs.has_method("owned_turf_count") else 0
	_panel_info.text = "⭐ Level %d · XP %d/%d · Respect %d · Turf %d/3 · 💪 %s\n🔥 Job streak x%d (+%d%%) · ⭐ Featured: %s (x2 bonus)" % [
		level(), _xp, xp_for_next(), respect(), turfs, physique_name(),
		_job_streak, mini(_job_streak + 1, 5) * 10,
		str(job_status(_featured_job)["label"])]
	for id in ["taxi", "delivery", "race", "ambulance", "fire"]:
		var st := job_status(id)
		var row: Dictionary = _panel_rows[id]
		(row["status"] as Label).text = "%s%s\n%s" % [str(st["label"]),
			" ⭐ FEATURED x2" if id == _featured_job else "",
			str(st["detail"])]
		(row["btn"] as Button).text = "STOP" if str(st["state"]) == "active" \
			else "START"
	for i in OUTFITS.size():
		var ob: Button = _panel_rows["outfit_%d" % i]["btn"]
		var o: Dictionary = OUTFITS[i]
		if i == _outfit_idx:
			ob.text = "✓ " + str(o["name"])
		elif bool(_owned_outfits.get(i, false)):
			ob.text = str(o["name"])
		elif level() < int(o.get("level", 1)):
			ob.text = "🔒 %s\nLv %d" % [str(o["name"]), int(o.get("level", 1))]
		else:
			ob.text = "%s\n%d CR" % [str(o["name"]), int(o["price"])]
	var pos := _player_pos()
	for h in HOMES:
		var hid := str(h["id"])
		var hl: Label = _panel_rows["home_" + hid]["status"]
		var hb: Button = _panel_rows["home_" + hid]["btn"]
		if is_home_owned(hid):
			hl.text = "%s - Tier %d %s ✓ (%d m)" % [str(h["name"]),
				home_tier(hid), tier_name(home_tier(hid)),
				int(pos.distance_to(h["pos"]))]
			if home_tier(hid) >= 3:
				hb.text = "CORNICHE VILLA ✓"
				hb.disabled = true
			else:
				hb.text = "UPGRADE: %s\n%d CR" % [
					tier_name(home_tier(hid) + 1), upgrade_price(hid)]
				hb.disabled = false
		else:
			hl.text = "%s - %s (%d m)" % [str(h["name"]),
				tier_name(int(h.get("tier", 1))),
				int(pos.distance_to(h["pos"]))]
			hb.text = "BUY %d CR" % int(h["price"])
			hb.disabled = false
	# Garage section.
	var gid := garage_home_id()
	var ghead: Label = _panel_rows["garage_header"]["status"]
	var gstore: Button = _panel_rows["garage_store"]["btn"]
	if gid == "":
		ghead.text = "🚗 Garage - upgrade a home to a House (Tier 2)"
		gstore.text = "STORE NEARBY CAR"
		gstore.disabled = true
	else:
		ghead.text = "🚗 Garage at %s (%d/%d cars)" % [
			str(home_def(gid)["name"]), garage_cars(gid).size(),
			garage_slots(gid)]
		gstore.text = "STORE NEARBY CAR"
		gstore.disabled = false
	for i in 3:
		var tb: Button = _panel_rows["garage_take_%d" % i]["btn"]
		if gid != "" and i < garage_cars(gid).size():
			tb.visible = true
			tb.text = "TAKE OUT: %s" % str(garage_cars(gid)[i].get("name", "Car"))
		else:
			tb.visible = false
	# Weapon room section.
	var whead: Label = _panel_rows["weapon_header"]["status"]
	whead.text = "🔫 Weapon Room - store / swap" if has_weapon_room() \
		else "🔫 Weapon Room - comes with a Corniche Villa (Tier 3)"
	var crime: Node = _d.get("crime") if _d else null
	var weapons: Array = crime.get("weapons") if crime else []
	for i in range(1, 6):
		var wb: Button = _panel_rows["weapon_%d" % i]["btn"]
		if i >= weapons.size():
			wb.visible = false
			continue
		wb.visible = true
		var wname := str(weapons[i].get("name", "Weapon"))
		if _weapon_room.has(i):
			wb.text = "TAKE: %s" % wname
			wb.disabled = false
		elif bool(weapons[i].get("unlocked", false)):
			wb.text = "STORE: %s" % wname
			wb.disabled = not has_weapon_room()
		else:
			wb.text = "🔒 %s" % wname
			wb.disabled = true
