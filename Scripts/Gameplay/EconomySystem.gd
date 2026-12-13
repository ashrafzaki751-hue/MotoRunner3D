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

signal xp_gained(amount: int, source: String)
signal level_up(new_level: int)
signal job_started(id: String)
signal job_done(id: String, pay: int)
signal property_bought(id: String)
signal outfit_changed(idx: int)
signal income_paid(amount: int)

const CFG_PATH := "user://motorunner_economy.cfg"
const INCOME_PERIOD_S := 240.0
const TURF_INCOME := 60
const HOME_INCOME := 30
const HOSPITAL_POS := Vector3(-137.5, 0.24, -138.0)
const BOUTIQUE_POS := Vector3(-134.6, 0.24, -165.0) # legacy door marker
const RACE_START := Vector3(-750, 0, 790)

# Buyable homes = the 5 enterable house defs in InteriorManager.
const HOMES := [
	{"id": "house_garden", "name": "Garden House", "price": 2500,
		"pos": Vector3(378.0, 0.24, 563.8)},
	{"id": "house", "name": "Suburb Apartment", "price": 3500,
		"pos": Vector3(578.0, 0.24, 536.2)},
	{"id": "apartment_sun", "name": "Sunrise Apartments", "price": 4500,
		"pos": Vector3(478.0, 0.24, 563.8)},
	{"id": "villa_sea", "name": "Sea Breeze House", "price": 6500,
		"pos": Vector3(678.0, 0.24, 536.2)},
	{"id": "villa_palm", "name": "Palm Villa", "price": 9000,
		"pos": Vector3(478.0, 0.24, 536.2)},
]
# Shirt tints (texture x tint). Index 0 = original, always owned.
const OUTFITS := [
	{"name": "Original", "price": 0, "shirt": Color(1, 1, 1),
		"shorts": Color(1, 1, 1)},
	{"name": "Red", "price": 150, "shirt": Color(1.6, 0.35, 0.35),
		"shorts": Color(0.5, 0.5, 0.55)},
	{"name": "Black", "price": 200, "shirt": Color(0.22, 0.22, 0.26),
		"shorts": Color(0.3, 0.3, 0.34)},
	{"name": "Green", "price": 150, "shirt": Color(0.4, 1.3, 0.55),
		"shorts": Color(0.55, 0.5, 0.4)},
	{"name": "Gold", "price": 400, "shirt": Color(1.7, 1.25, 0.35),
		"shorts": Color(0.35, 0.3, 0.45)},
	{"name": "Purple", "price": 250, "shirt": Color(0.85, 0.45, 1.5),
		"shorts": Color(0.3, 0.3, 0.4)},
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
var _income_t: float = INCOME_PERIOD_S

# Ambulance / fire job state
var _amb_state: String = "" # "", to_patient, to_hospital
var _amb_target: Vector3 = Vector3.ZERO
var _amb_from: Vector3 = Vector3.ZERO
var _amb_marker: Node3D = null
var _patient: Node3D = null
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
	add_to_group("economy")
	_build_signs()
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
	_cfg.save(CFG_PATH)

# ------------------------------------------------------------- save v2
func collect_save() -> Dictionary:
	return {"xp": _xp, "homes": _owned_homes.keys(),
		"outfits": _owned_outfits.keys(), "outfit": _outfit_idx,
		"jobs_done": _jobs_done}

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
	_save_cfg()
	_refresh_signs()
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
		_feedback("LEVEL UP! You are level %d (+5 max health)" % level())
		if _d:
			_d.call("snd_stinger", "level_up")
	print("[Economy] +%d XP (%s) total=%d level=%d" % [amount, source,
		_xp, level()])

func _apply_perks(heal_bonus: bool) -> void:
	if _d == null:
		return
	var lv := level()
	var crime: Node = _d.get("crime")
	if crime:
		var new_max := 100.0 + 5.0 * float(lv - 1)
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
			for w in weapons:
				if str(w.get("name", "")).contains(
						str(grants[need_lv]).split(" ")[-1]) \
						and not bool(w.get("unlocked", false)):
					w["unlocked"] = true
					if heal_bonus:
						_feedback("Level %d perk: %s unlocked!" % [lv,
							str(w["name"])])
	var hero: Node = _d.get("hero")
	if hero and "run_speed" in hero:
		hero.set("run_speed", 10.6 * (1.0 + minf(0.02 * float(lv - 1), 0.20)))
	_perks_applied_level = lv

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
	_save_cfg()
	_refresh_signs()
	property_bought.emit(id)
	add_xp(60, "property")
	_feedback("🏠 %s is YOURS! Rest inside for full health." % str(h["name"]))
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
			lbl.text = "🏠 YOUR HOME"
			lbl.modulate = Color(0.45, 1.0, 0.55)
		else:
			lbl.text = "🏠 FOR SALE %d CR" % int(h["price"])
			lbl.modulate = Color(1.0, 0.85, 0.35)

# ------------------------------------------------------------- outfits
func outfit_idx() -> int:
	return _outfit_idx

func buy_or_wear_outfit(idx: int) -> bool:
	if idx < 0 or idx >= OUTFITS.size() or _d == null:
		return false
	var o: Dictionary = OUTFITS[idx]
	if not bool(_owned_outfits.get(idx, false)):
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
	# Lying patient: simple capsule + head, white/red blanket colours.
	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.32
	cap.height = 1.7
	body.mesh = cap
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(0.92, 0.92, 0.94)
	body.material_override = bm
	body.rotation.z = PI * 0.5
	body.position.y = 0.35
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_patient.add_child(body)
	var blanket := MeshInstance3D.new()
	var bb := BoxMesh.new()
	bb.size = Vector3(1.0, 0.18, 0.62)
	blanket.mesh = bb
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(0.85, 0.2, 0.22)
	blanket.material_override = rm
	blanket.position = Vector3(-0.15, 0.52, 0)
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
	# Passive income (turf + rent).
	_income_t -= delta
	if _income_t <= 0.0:
		_income_t = INCOME_PERIOD_S
		var gangs: Node = _d.get("gangs")
		var turfs := int(gangs.call("owned_turf_count")) if gangs \
			and gangs.has_method("owned_turf_count") else 0
		var amount := turfs * TURF_INCOME \
			+ _owned_homes.size() * HOME_INCOME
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
			_save_cfg()
			_base_courier = cd
		var rw := int(pro.call("race_wins"))
		if _base_race_wins < 0:
			_base_race_wins = rw
		elif rw > _base_race_wins:
			add_xp(60 * (rw - _base_race_wins), "race")
			_jobs_done["race"] = int(_jobs_done.get("race", 0)) \
				+ (rw - _base_race_wins)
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
	var orow := HBoxContainer.new()
	orow.add_theme_constant_override("separation", 8)
	for i in OUTFITS.size():
		var ob := Button.new()
		ob.name = "OutfitBtn_%d" % i
		ob.custom_minimum_size = Vector2(96, 52)
		ob.add_theme_font_size_override("font_size", 15)
		ob.pressed.connect(buy_or_wear_outfit.bind(i))
		orow.add_child(ob)
		_panel_rows["outfit_%d" % i] = {"btn": ob}
	vbox.add_child(orow)
	var home_lbl := Label.new()
	home_lbl.text = "🏠 Homes (buy at the door sign)"
	home_lbl.add_theme_font_size_override("font_size", 18)
	home_lbl.add_theme_color_override("font_color", Color.WHITE)
	vbox.add_child(home_lbl)
	for h in HOMES:
		var hl := Label.new()
		hl.add_theme_font_size_override("font_size", 16)
		hl.add_theme_color_override("font_color", Color(0.85, 0.9, 1.0))
		vbox.add_child(hl)
		_panel_rows["home_" + str(h["id"])] = {"status": hl}
	var close := Button.new()
	close.name = "EconomyClose"
	close.text = "CLOSE"
	close.custom_minimum_size = Vector2(0, 54)
	close.add_theme_font_size_override("font_size", 19)
	close.pressed.connect(func() -> void: _panel.visible = false)
	vbox.add_child(close)
	_update_context()

func _update_context() -> void:
	if _ctx_btn == null or _d == null:
		return
	var pos := _player_pos()
	_ctx_action = "panel"
	_ctx_arg = ""
	var text := "💼 JOBS · LV %d" % level()
	# Near a home door?
	for h in HOMES:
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
	_panel_info.text = "⭐ Level %d · XP %d/%d · Respect %d · Turf %d/3" % [
		level(), _xp, xp_for_next(), respect(), turfs]
	for id in ["taxi", "delivery", "race", "ambulance", "fire"]:
		var st := job_status(id)
		var row: Dictionary = _panel_rows[id]
		(row["status"] as Label).text = "%s\n%s" % [str(st["label"]),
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
		else:
			ob.text = "%s\n%d CR" % [str(o["name"]), int(o["price"])]
	var pos := _player_pos()
	for h in HOMES:
		var hl: Label = _panel_rows["home_" + str(h["id"])]["status"]
		hl.text = "%s - %s (%d m)" % [str(h["name"]),
			"YOURS ✓" if is_home_owned(str(h["id"]))
			else "%d CR" % int(h["price"]),
			int(pos.distance_to(h["pos"]))]
