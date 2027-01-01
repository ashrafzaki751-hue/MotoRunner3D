extends Node3D
## Program 3 / Phase B — gangs & territories.
## Builds on CrimePoliceWeaponSystem faction NPCs: Eastside (red) and
## Harbor (teal) already spawn there; this system adds the third
## territory (Financial back-streets, purple), subtle turf
## dressing/labels (P12-WS2: muted flags + pavement tags, realistic
## members with outfit tints and a bone-attached cap/bandana),
## and the hostility rules the old unconditional 15 m aggro lacked:
## a gang turns hostile when provoked (member attacked / gunshot in
## territory), when the player lingers inside the territory, or when
## the player walks in visibly armed. Hostile gang members fight as a
## group (crime ATTACK state) and shoot at range with poor accuracy;
## leaving the territory + time cools them down.
##
## Program 11 WS2 — turf retake attacks: a gang periodically tries to
## take back turf the player captured. Warning first (toast + phone
## message + news ticker + flashing map/minimap turf + red beacon +
## touch DEFEND/GPS pill), then attackers spawn on the turf and hunt
## the player; drop them all before the timer ends or the turf (and
## its income/respect) is lost and the gang colours return. One
## attack at a time; state persists in the gangs cfg and is exposed
## through territory_states() (under_attack / attack_time_left /
## attack_phase + flashing colour, so map + minimap warn with no
## edits on their side).

const _Bodies := preload("res://Scripts/Animation/CharacterBodies.gd")
const FACTION_EASTSIDE := 1
const FACTION_HARBOR := 2
const FACTION_FINANCIAL := 4
const TERRITORIES := [
	# P12-WS2: muted cloth colours, not neon (Ashraf: gang scene
	# unprofessional). Still distinct on map/minimap.
	{"faction": FACTION_EASTSIDE, "name_ar": "", "name_en": "Red Gang Turf", "centre": Vector3(369, 0, -32), "radius": 30.0, "color": Color(0.62, 0.22, 0.20)},
	{"faction": FACTION_HARBOR, "name_ar": "", "name_en": "Harbor Gang Turf", "centre": Vector3(847, 0, -331), "radius": 30.0, "color": Color(0.18, 0.50, 0.47)},
	{"faction": FACTION_FINANCIAL, "name_ar": "", "name_en": "Violet Gang Turf", "centre": Vector3(461, 0, -76), "radius": 30.0, "color": Color(0.47, 0.33, 0.63)},
]
const LINGER_SECONDS := 3.5
const MAX_SHOOTERS := 2
# P10-2B: turf takeover. Clear every living member while inside the
# turf (it must have turned hostile / been seen defended first) and
# the turf becomes the player's: green/gold marker, no hostility,
# passive income + respect via EconomySystem, persisted in cfg.
const EconomyScript := preload("res://Scripts/Gameplay/EconomySystem.gd")
const GANG_CFG := "user://motorunner_gangs.cfg"
signal turf_captured(faction: int, turf_name: String)
# P11-WS2 retake attacks.
signal turf_attack_started(faction: int, turf_name: String)
signal turf_defended(faction: int, turf_name: String)
signal turf_lost(faction: int, turf_name: String)
const ATTACK_FIRST_DELAY := 240.0 # grace after a capture / session start
const ATTACK_WARN_SECONDS := 150.0 # travel time before attackers move in
const ATTACK_FIGHT_SECONDS := 120.0 # drop them all or lose the turf
const ATTACKER_COUNT := 4
const DEFEND_REWARD := 400

var _d: Node3D = null # director
var _rng := RandomNumberGenerator.new()
var _hostile_until: Dictionary = {} # faction -> msec
var _linger: Dictionary = {} # faction -> seconds inside
var _warned: Dictionary = {}
var _entered: Dictionary = {} # P8-B1 territory entry toast shown
var _shoot_cd: Dictionary = {} # npc instance id -> seconds
# Phase 5 WS-A shooter state: id -> {mag, burst, cd, reload_until}
var _gun_state: Dictionary = {}
var shots_fired: int = 0
var reloads: int = 0
var suppressed_events: int = 0
var _gun_props: Dictionary = {} # npc instance id -> MeshInstance3D
var _tick: float = 0.0
var _markers: Dictionary = {}
var economy: Node3D = null # P10-2B jobs/levels/property (child, like CrashSystem)
var _owned: Dictionary = {} # faction -> true (captured turf)
var _seen_defended: Dictionary = {} # faction -> true (members seen alive+hostile)
var _ko_seen: Dictionary = {} # npc id -> true (KO counted for XP)
var _kos: int = 0
var _capture_baseline: Dictionary = {} # faction -> _kos when hostility began
var _capture_needed: Dictionary = {} # faction -> KOs needed to take turf
# P11-WS2 retake attack state (one at a time):
# {faction, phase: "warned"|"fighting", time_left, attackers: Array}
var _attack: Dictionary = {}
var _attack_cd: float = ATTACK_FIRST_DELAY # seconds to next attack
var _attack_save_t: float = 0.0
var _resume_toast_t: float = -1.0
var _attack_pill: PanelContainer = null
var _attack_pill_lbl: Label = null
var _attack_beacon: MeshInstance3D = null

# P8-1 localization helper (English primary, Arabic toggle).
var _loc_script: GDScript = null
var _loc_checked: bool = false
func _t(en: String, ar: String) -> String:
	if not _loc_checked:
		_loc_checked = true
		if ResourceLoader.exists("res://Scripts/Gameplay/Localization.gd"):
			_loc_script = load("res://Scripts/Gameplay/Localization.gd")
	if _loc_script != null:
		return str(_loc_script.call("t", en, ar))
	return en

func setup(director: Node3D) -> void:
	add_to_group("localization_changed") # P8-B1 territory label relabel
	_d = director
	_rng.seed = 777001
	var cfg := ConfigFile.new()
	cfg.load(GANG_CFG)
	for f in cfg.get_value("gangs", "owned_turfs", []):
		_owned[int(f)] = true
	# PHASE2 (U03): session-start grace is real — a saved countdown
	# near zero no longer ambushes the player at spawn every boot.
	_attack_cd = maxf(float(cfg.get_value("gangs", "attack_cd",
		ATTACK_FIRST_DELAY)), ATTACK_FIRST_DELAY)
	_spawn_financial_gang()
	for t in TERRITORIES:
		_build_territory_marker(t)
		if is_turf_owned(int(t["faction"])):
			_paint_owned_marker(int(t["faction"]))
	# P11-WS2: attack warning pill + beacon; resume a saved attack
	# (fair restart: warning phase, at least 60 s to respond).
	_build_attack_ui()
	_build_attack_beacon()
	var saved_faction := int(cfg.get_value("gangs", "attack_faction", 0))
	var saved_left := float(cfg.get_value("gangs", "attack_time_left", 0.0))
	if saved_faction != 0 and saved_left > 0.0 \
			and is_turf_owned(saved_faction):
		# PHASE2 (U03): a saved attack is POSTPONED to the session
		# grace instead of resuming at spawn — short sessions used
		# to re-show the DEFEND chip on every boot and never resolve
		# it (near-permanent chip). The attack still comes.
		_attack_cd = maxf(_attack_cd, ATTACK_FIRST_DELAY)
		_d.call("_log", "turf attack postponed faction=%d" % saved_faction)
		_save_cfg()
	# P10-2B: economy/jobs/levels module (no director/scene edit).
	economy = EconomyScript.new()
	economy.name = "EconomySystem"
	add_child(economy)
	economy.setup(director)
	_d.call("_log", "gangs ready: 3 territories, owned=%s" % str(_owned.keys()))

# ---------------------------------------------------- P10-2B takeover
func is_turf_owned(faction: int) -> bool:
	return bool(_owned.get(faction, false))

func owned_turf_count() -> int:
	return _owned.size()

func ko_count() -> int:
	return _kos

## Map/HUD state for every turf (integration: colour owned gold/green).
## P11-WS2: a turf under retake attack flashes red/orange here, so the
## full map and minimap (which draw centre/colour/radius from this)
## warn the player with no edits on their side; the extra keys carry
## the exact state for any HUD that wants it.
func territory_states() -> Array:
	var out: Array = []
	for t in TERRITORIES:
		var f := int(t["faction"])
		var under := not _attack.is_empty() \
			and int(_attack.get("faction", 0)) == f
		var col: Color = Color(0.42, 0.78, 0.48) if is_turf_owned(f) \
			else t["color"]
		if under:
			var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.010)
			col = Color(1.0, 0.16, 0.12).lerp(Color(1.0, 0.62, 0.10),
				pulse)
		out.append({"faction": f, "name": str(t["name_en"]),
			"centre": t["centre"], "radius": float(t["radius"]),
			"owner": "player" if is_turf_owned(f) else "gang",
			"color": col,
			"alive": alive_members(f), "hostile": is_hostile(f),
			"under_attack": under,
			"attack_phase": str(_attack.get("phase", "")) if under else "",
			"attack_time_left": float(_attack.get("time_left", 0.0))
				if under else 0.0})
	return out

## P11-WS2: one writer for the gangs cfg (owned turfs + attack state
## + next-attack countdown), so every path persists consistently.
func _save_cfg() -> void:
	var cfg := ConfigFile.new()
	cfg.load(GANG_CFG)
	cfg.set_value("gangs", "owned_turfs", _owned.keys())
	cfg.set_value("gangs", "attack_cd", _attack_cd)
	if _attack.is_empty():
		cfg.set_value("gangs", "attack_faction", 0)
		cfg.set_value("gangs", "attack_time_left", 0.0)
	else:
		cfg.set_value("gangs", "attack_faction",
			int(_attack.get("faction", 0)))
		cfg.set_value("gangs", "attack_time_left",
			float(_attack.get("time_left", 0.0)))
	cfg.save(GANG_CFG)

func _territory(faction: int) -> Dictionary:
	for t in TERRITORIES:
		if int(t["faction"]) == faction:
			return t
	return {}

func turf_name(faction: int) -> String:
	return str(_territory(faction).get("name_en", "Turf"))

func _paint_owned_marker(faction: int) -> void:
	var mk = _markers.get(faction)
	if mk == null:
		return
	var lbl = mk.get_node_or_null("TerritoryLabel")
	if lbl:
		lbl.text = "★ YOUR TURF"
		lbl.modulate = Color(0.42, 0.78, 0.48)
	for n in mk.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var m: Material = mi.material_override
		if m is StandardMaterial3D:
			var dup := (m as StandardMaterial3D).duplicate() \
				as StandardMaterial3D
			var c: Color = dup.albedo_color
			# Recolour gang-coloured dressing only (skip dark poles).
			if c.r + c.g + c.b > 0.55:
				dup.albedo_color = Color(0.34, 0.60, 0.38, c.a)
				mi.material_override = dup

func capture_turf(faction: int) -> bool:
	if is_turf_owned(faction):
		return false
	var tname := ""
	for t in TERRITORIES:
		if int(t["faction"]) == faction:
			tname = str(t["name_en"])
	_owned[faction] = true
	_hostile_until[faction] = 0
	# P11-WS2: fresh turf gets a grace period before any retake.
	if _attack.is_empty():
		_attack_cd = maxf(_attack_cd, ATTACK_FIRST_DELAY)
	_save_cfg()
	_paint_owned_marker(faction)
	turf_captured.emit(faction, tname)
	_d.call("feedback",
		"★ TURF TAKEN! %s is yours (+income, +respect)" % tname)
	_d.call("add_cash", 500, "Turf taken: " + tname)
	if economy:
		economy.call("add_xp", 150, "turf")
	_d.call("_log", "turf captured faction=%d" % faction)
	return true

func _check_takeover(player_pos: Vector3) -> void:
	# Count fresh KOs for combat XP.
	for terr in TERRITORIES:
		for npc in members(int(terr["faction"])):
			if int(npc.get("ai_state")) == 3:
				if not _ko_seen.has(npc.get_instance_id()):
					_ko_seen[npc.get_instance_id()] = true
					_kos += 1
			else:
				_ko_seen.erase(npc.get_instance_id()) # revived: can KO again
	var t := territory_at(player_pos)
	if t.is_empty():
		return
	var faction := int(t["faction"])
	if is_turf_owned(faction):
		return
	# Taken when every defender has been KO'd during this hostility
	# (members revive after knockdown, so count KOs, not bodies), or
	# when nobody is left standing.
	var needed := int(_capture_needed.get(faction, 0))
	var kos_now := _kos - int(_capture_baseline.get(faction, _kos))
	if is_hostile(faction) and (alive_members(faction) == 0
			or (needed > 0 and kos_now >= needed)):
		capture_turf(faction)

# ------------------------------------------------- P11-WS2 retake attacks
## Public state for HUD/harness: {} when quiet, else the live attack.
func attack_state() -> Dictionary:
	if _attack.is_empty():
		return {"active": false, "next_in": _attack_cd}
	var f := int(_attack.get("faction", 0))
	return {"active": true, "faction": f, "name": turf_name(f),
		"phase": str(_attack.get("phase", "")),
		"time_left": float(_attack.get("time_left", 0.0)),
		"attackers_left": _attackers_left(),
		"attackers_total": (_attack.get("attackers", []) as Array).size(),
		"centre": _territory(f).get("centre", Vector3.ZERO)}

## Programmatic trigger (same precedent as LivingWorld.force_event;
## no UI binds to it). faction -1 = a random owned turf.
func force_turf_attack(faction: int = -1) -> bool:
	if not _attack.is_empty() or _owned.is_empty():
		return false
	var f := faction
	if f == -1 or not is_turf_owned(f):
		var keys := _owned.keys()
		f = int(keys[_rng.randi_range(0, keys.size() - 1)])
	return _start_attack(f)

func _fmt_time(seconds: float) -> String:
	var s := maxi(int(ceil(seconds)), 0)
	return "%d:%02d" % [s / 60, s % 60]

func _phone_message(from_name: String, text: String) -> void:
	var living := get_tree().get_first_node_in_group("living_world")
	if living != null and living.has_method("_message"):
		living.call("_message", from_name, text)

func _publish_news(headline: String) -> void:
	var living := get_tree().get_first_node_in_group("living_world")
	if living != null and living.has_method("publish_news"):
		living.call("publish_news", headline)

func _start_attack(faction: int) -> bool:
	if not _attack.is_empty() or not is_turf_owned(faction):
		return false
	_attack = {"faction": faction, "phase": "warned",
		"time_left": ATTACK_WARN_SECONDS, "attackers": [],
		"warned60": false, "warned30": false}
	var tname := turf_name(faction)
	_paint_attack_marker(faction, true)
	turf_attack_started.emit(faction, tname)
	_d.call("feedback",
		"⚠ TURF UNDER ATTACK! The gang is coming for %s — defend it!" % tname)
	_phone_message("Turf Watch",
		"⚠ %s under attack — defend it!" % tname)
	_publish_news("Gang war: %s under attack — will its new owner defend it?" % tname)
	_d.call("snd_stinger", "mission_fail")
	_d.call("_log", "turf attack started faction=%d" % faction)
	_save_cfg()
	# Already standing on the turf: the fight starts right away.
	var centre: Vector3 = _territory(faction)["centre"]
	var pp: Vector3 = _d.call("player_pos")
	if Vector2(pp.x - centre.x, pp.z - centre.z).length() \
			<= float(_territory(faction)["radius"]) + 6.0:
		_begin_attack_fight()
	return true

func _begin_attack_fight() -> void:
	if _attack.is_empty() or str(_attack.get("phase", "")) == "fighting":
		return
	var faction := int(_attack["faction"])
	_attack["phase"] = "fighting"
	_attack["time_left"] = ATTACK_FIGHT_SECONDS
	_spawn_attackers(faction)
	_d.call("feedback",
		"⚔ They are here! Drop all %d attackers to keep %s!" % [
			ATTACKER_COUNT, turf_name(faction)])
	_d.call("_log", "turf attack fight faction=%d attackers=%d" % [
		faction, (_attack["attackers"] as Array).size()])
	_save_cfg()

func _spawn_attackers(faction: int) -> void:
	var crime: Node = _d.get("crime")
	var centre: Vector3 = _territory(faction)["centre"]
	var radius := float(_territory(faction)["radius"])
	var list: Array = []
	for i in range(ATTACKER_COUNT):
		var ang := TAU * float(i) / float(ATTACKER_COUNT) \
			+ _rng.randf_range(-0.3, 0.3)
		var pos := centre + Vector3(cos(ang) * (radius - 5.0), 0.25,
			sin(ang) * (radius - 5.0))
		var npc = crime.call("_spawn_faction_npc", faction, 2, pos)
		npc.set("home_pos", centre)
		npc.set("patrol_target", centre)
		npc.set("speed", 4.0)
		var label := Label3D.new()
		label.text = "⚠ ATTACKER"
		label.position = Vector3(0, 2.15, 0)
		label.font_size = 52
		label.pixel_size = 0.0038
		label.modulate = Color(0.92, 0.55, 0.42, 0.92) # PROF19 WS-D softened (was saturated red)
		label.outline_size = 10
		label.outline_modulate = Color(0, 0, 0, 0.85)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.visibility_range_end = 35.0
		(npc as Node3D).add_child(label)
		list.append(npc)
	_attack["attackers"] = list

func _attackers_left() -> int:
	if _attack.is_empty():
		return 0
	var n := 0
	for npc in _attack.get("attackers", []):
		if is_instance_valid(npc) and int(npc.get("ai_state")) != 3:
			n += 1
	return n

func _free_attackers() -> void:
	if _attack.is_empty():
		return
	var crime: Node = _d.get("crime")
	for npc in _attack.get("attackers", []):
		if is_instance_valid(npc):
			if crime != null:
				(crime.get("_npcs") as Array).erase(npc)
			(npc as Node3D).queue_free()
	_attack["attackers"] = []

func _end_attack(next_cd: float) -> void:
	_free_attackers()
	_attack = {}
	_attack_cd = next_cd
	if _attack_pill != null:
		_attack_pill.visible = false
	if _attack_beacon != null:
		_attack_beacon.visible = false
	_save_cfg()

func _defend_turf() -> void:
	var faction := int(_attack.get("faction", 0))
	var tname := turf_name(faction)
	_paint_owned_marker(faction) # label back to ★ YOUR TURF
	_d.call("add_cash", DEFEND_REWARD, "Turf defended: " + tname)
	if economy:
		economy.call("add_xp", 100, "turf_defense")
	_d.call("feedback",
		"★ TURF DEFENDED! %s stays yours (+%d CR)" % [tname, DEFEND_REWARD])
	_d.call("snd_stinger", "mission_complete")
	_phone_message("Turf Watch",
		"★ You held %s. Well defended!" % tname)
	_publish_news("Turf held: the owner of %s drove the gang off" % tname)
	turf_defended.emit(faction, tname)
	_d.call("_log", "turf defended faction=%d" % faction)
	_end_attack(_rng.randf_range(360.0, 540.0))

## The gang takes the turf back: ownership/income/respect end, gang
## colours and hostility return, and it can be captured again.
func lose_turf(faction: int) -> bool:
	if not is_turf_owned(faction):
		return false
	var tname := turf_name(faction)
	_owned.erase(faction)
	_hostile_until.erase(faction)
	_rebuild_marker(faction)
	_d.call("feedback",
		"✖ TURF LOST! The gang retook %s — no more income from it." % tname)
	_d.call("snd_stinger", "mission_fail")
	_phone_message("Turf Watch",
		"✖ %s has fallen to the gang." % tname)
	_publish_news("Gang retakes %s — its former owner was nowhere to be seen" % tname)
	turf_lost.emit(faction, tname)
	_d.call("_log", "turf lost faction=%d owned=%s" % [
		faction, str(_owned.keys())])
	_end_attack(_rng.randf_range(300.0, 480.0))
	return true

func _paint_attack_marker(faction: int, on: bool) -> void:
	var mk = _markers.get(faction)
	if mk == null:
		return
	var lbl = mk.get_node_or_null("TerritoryLabel")
	if lbl == null:
		return
	if on:
		lbl.text = "⚠ UNDER ATTACK!"
		lbl.modulate = Color(1.0, 0.30, 0.25)
	elif is_turf_owned(faction):
		lbl.text = "★ YOUR TURF"
		lbl.modulate = Color(0.42, 0.78, 0.48)

## Restore gang colours after a loss (the owned paint duplicated
## materials per mesh, so rebuilding the marker is the clean undo).
func _rebuild_marker(faction: int) -> void:
	var mk = _markers.get(faction)
	if mk != null and is_instance_valid(mk):
		(mk as Node3D).queue_free()
	_markers.erase(faction)
	_build_territory_marker(_territory(faction))

func _attack_fighting_faction() -> int:
	if not _attack.is_empty() \
			and str(_attack.get("phase", "")) == "fighting":
		return int(_attack.get("faction", 0))
	return 0

## 4 Hz attack tick (called from _process): scheduling, timers,
## defend/lose resolution, pill + beacon refresh, periodic save.
func _update_attack(tick: float, player_pos: Vector3) -> void:
	# Frozen behind the menu (backdrop world): no ambush, no timer burn.
	var flow := get_tree().get_first_node_in_group("game_flow_ui")
	if flow != null and not bool(flow.get("game_started")):
		if _attack_pill != null:
			_attack_pill.visible = false
		return
	if _resume_toast_t > 0.0:
		_resume_toast_t -= tick
		if _resume_toast_t <= 0.0 and not _attack.is_empty():
			_d.call("feedback", "⚠ Your turf is still under attack: %s (%s left)!" % [
				turf_name(int(_attack["faction"])),
				_fmt_time(float(_attack["time_left"]))])
	_attack_save_t += tick
	if _attack_save_t >= 10.0:
		_attack_save_t = 0.0
		if not _owned.is_empty() or not _attack.is_empty():
			_save_cfg()
	if _attack.is_empty():
		if _owned.is_empty():
			return
		_attack_cd -= tick
		if _attack_cd <= 0.0:
			# Never ambush a cutscene or a jailed player.
			var story := get_tree().get_first_node_in_group("story_system")
			var crime: Node = _d.get("crime")
			if (story != null and story.has_method("story_debug")
					and bool(story.call("story_debug").get("cutscene", false))) \
					or (crime != null and bool(crime.get("is_jailed"))):
				_attack_cd = 40.0
				return
			var keys := _owned.keys()
			_start_attack(int(keys[_rng.randi_range(0, keys.size() - 1)]))
		return
	var faction := int(_attack["faction"])
	if not is_turf_owned(faction):
		_end_attack(_rng.randf_range(300.0, 480.0)) # safety net
		return
	_attack["time_left"] = float(_attack["time_left"]) - tick
	var centre: Vector3 = _territory(faction)["centre"]
	var dist := Vector2(player_pos.x - centre.x,
		player_pos.z - centre.z).length()
	var phase := str(_attack["phase"])
	if phase == "warned":
		if float(_attack["time_left"]) <= 60.0 \
				and not bool(_attack.get("warned60", false)):
			_attack["warned60"] = true
			_d.call("feedback", "⚠ 1 minute left to defend %s!" \
				% turf_name(faction))
		if float(_attack["time_left"]) <= 30.0 \
				and not bool(_attack.get("warned30", false)):
			_attack["warned30"] = true
			_d.call("feedback", "⚠ 30 seconds! %s is about to fall!" \
				% turf_name(faction))
		if dist <= float(_territory(faction)["radius"]) + 6.0 \
				or float(_attack["time_left"]) <= 0.0:
			_begin_attack_fight()
	elif phase == "fighting":
		# Dropped attackers stay down for the fight (no 10 s revive).
		for npc in _attack.get("attackers", []):
			if is_instance_valid(npc) and int(npc.get("ai_state")) == 3 \
					and float(npc.get("state_timer")) < 900.0:
				npc.set("state_timer", 999.0)
		if _attackers_left() == 0 \
				and not (_attack.get("attackers", []) as Array).is_empty():
			_defend_turf()
			return
		if float(_attack["time_left"]) <= 0.0:
			lose_turf(faction)
			return
	_refresh_attack_pill(player_pos)

func _build_attack_beacon() -> void:
	_attack_beacon = MeshInstance3D.new()
	_attack_beacon.name = "TurfAttackBeacon"
	var cyl := CylinderMesh.new()
	# P12-WS2: short, faint marker only (was a 46 m emissive beam).
	# The warning pill + flashing map turf carry the alert.
	cyl.top_radius = 0.30
	cyl.bottom_radius = 0.65
	cyl.height = 9.0
	cyl.radial_segments = 14
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.85, 0.30, 0.24, 0.16)
	cyl.material = mat
	_attack_beacon.mesh = cyl
	_attack_beacon.cast_shadow = \
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_attack_beacon.visible = false
	add_child(_attack_beacon)

## Touch warning pill: what, where, how long, how far + one big
## DEFEND button that drops a GPS route on the existing map system.
func _build_attack_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "TurfAttackLayer"
	layer.layer = 35
	add_child(layer)
	_attack_pill = PanelContainer.new()
	_attack_pill.name = "TurfAttackPill"
	_attack_pill.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_attack_pill.position = Vector2(-330, 150)
	_attack_pill.custom_minimum_size = Vector2(660, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.03, 0.03, 0.94)
	sb.border_color = Color(1.0, 0.30, 0.25)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(12)
	_attack_pill.add_theme_stylebox_override("panel", sb)
	_attack_pill.visible = false
	layer.add_child(_attack_pill)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	_attack_pill.add_child(vbox)
	_attack_pill_lbl = Label.new()
	_attack_pill_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_attack_pill_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_attack_pill_lbl.add_theme_font_size_override("font_size", 21)
	_attack_pill_lbl.add_theme_color_override("font_color",
		Color(1.0, 0.92, 0.88))
	vbox.add_child(_attack_pill_lbl)
	var btn := Button.new()
	btn.name = "TurfDefendGpsBtn"
	btn.text = "🧭 DEFEND — SET GPS"
	btn.custom_minimum_size = Vector2(0, 56)
	btn.add_theme_font_size_override("font_size", 22)
	btn.pressed.connect(_on_defend_gps)
	vbox.add_child(btn)

func _on_defend_gps() -> void:
	if _attack.is_empty():
		return
	var faction := int(_attack["faction"])
	var map_sys := get_tree().get_first_node_in_group("map_system")
	if map_sys != null and map_sys.has_method("set_gps"):
		map_sys.call("set_gps", _territory(faction)["centre"],
			"DEFEND: " + turf_name(faction))
	else:
		_d.call("feedback", "Head to %s — follow the red beacon!" \
			% turf_name(faction))

func _refresh_attack_pill(player_pos: Vector3) -> void:
	if _attack_pill == null:
		return
	if _attack.is_empty():
		_attack_pill.visible = false
		if _attack_beacon != null:
			_attack_beacon.visible = false
		return
	var faction := int(_attack["faction"])
	var centre: Vector3 = _territory(faction)["centre"]
	var dist := int(Vector2(player_pos.x - centre.x,
		player_pos.z - centre.z).length())
	var left := _fmt_time(float(_attack["time_left"]))
	if str(_attack["phase"]) == "warned":
		_attack_pill_lbl.text = "⚠ TURF UNDER ATTACK — %s\nGet there and drop the attackers!  %s left · %d m" % [
			turf_name(faction), left, dist]
	else:
		_attack_pill_lbl.text = "⚔ DEFEND YOUR TURF — %s\nAttackers left: %d  ·  %s left · %d m" % [
			turf_name(faction), _attackers_left(), left, dist]
	_attack_pill.visible = true
	if _attack_beacon != null:
		_attack_beacon.visible = true
		_attack_beacon.global_position = centre + Vector3(0, 4.5, 0)
		_attack_beacon.rotate_y(0.06)

func _spawn_financial_gang() -> void:
	var crime: Node = _d.get("crime")
	for i in range(4):
		var pos := Vector3(461.0 + float(i % 2) * 16.0 - 8.0, 0.25, -76.0 + float(i / 2) * 15.0 - 7.0)
		crime.call("_spawn_faction_npc", FACTION_FINANCIAL, 0, pos)

func _build_territory_marker(t: Dictionary) -> void:
	var node := Node3D.new()
	node.name = "Territory_%d" % int(t["faction"])
	node.position = t["centre"]
	node.visible = false
	_markers[int(t["faction"])] = node
	add_child(node)
	var color: Color = t["color"]
	# P12-WS2: no neon ground ring, no giant banners. Subtle street
	# dressing only (small flags + pavement tags, see below) and a
	# small label readable only when close.
	var label := Label3D.new()
	label.name = "TerritoryLabel"
	label.text = _t("⚠ " + str(t.get("name_en", t["name_ar"])), "⚠ " + str(t["name_ar"]))
	label.position = Vector3(0, 2.6, 0)
	label.font_size = 56
	label.pixel_size = 0.0052
	label.modulate = color.lightened(0.25)
	label.outline_size = 10
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = false
	label.visibility_range_end = 42.0
	node.add_child(label)
	_build_territory_dressing(node, t, color)

## P12-WS2 subtle turf dressing (replaces P8-B1 neon banners/flags/
## graffiti slabs): four small cloth flags on short dark poles near
## the perimeter and flat spray-paint tags on the pavement with the
## gang initial. Muted colours, no emission, short visibility ranges
## (~12 small meshes per territory, lighter than before).
func _build_territory_dressing(node: Node3D, t: Dictionary, color: Color) -> void:
	var radius := float(t["radius"])
	var cloth_mat := StandardMaterial3D.new()
	cloth_mat.albedo_color = color
	cloth_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	cloth_mat.roughness = 0.95
	cloth_mat.metallic_specular = 0.15
	var dark_mat := StandardMaterial3D.new()
	dark_mat.albedo_color = Color(0.17, 0.17, 0.19)
	dark_mat.roughness = 0.75
	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.03
	pole_mesh.bottom_radius = 0.045
	pole_mesh.height = 3.1
	pole_mesh.radial_segments = 8
	var flag_mesh := QuadMesh.new()
	flag_mesh.size = Vector2(0.58, 0.40)
	for k in range(4):
		var ang := TAU * float(k) / 4.0 + 0.45
		var px := cos(ang) * (radius - 3.0)
		var pz := sin(ang) * (radius - 3.0)
		var pole := MeshInstance3D.new()
		pole.name = "TurfFlagPole"
		pole.mesh = pole_mesh
		pole.material_override = dark_mat
		pole.position = Vector3(px, 1.55, pz)
		pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pole.visibility_range_end = 85.0
		node.add_child(pole)
		var flag := MeshInstance3D.new()
		flag.name = "TurfFlag"
		flag.mesh = flag_mesh
		flag.material_override = cloth_mat
		# Hang from the pole top, slight per-flag angle variety.
		flag.position = Vector3(px + cos(ang + 1.57) * 0.30, 2.82,
			pz + sin(ang + 1.57) * 0.30)
		flag.rotation.y = -ang + 0.35 * float(k % 2)
		flag.rotation.z = 0.05 * float(k - 1)
		flag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flag.visibility_range_end = 85.0
		node.add_child(flag)
	# Pavement spray tags: flat faded paint patch + gang initial,
	# like a tag sprayed on the ground. No freestanding slabs.
	var initial := str(t.get("name_en", "G")).substr(0, 1)
	var paint_mat := StandardMaterial3D.new()
	paint_mat.albedo_color = Color(color.r, color.g, color.b, 0.50)
	paint_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint_mat.roughness = 1.0
	paint_mat.metallic_specular = 0.05
	var patch_mesh := QuadMesh.new()
	patch_mesh.size = Vector2(1.7, 1.1)
	patch_mesh.orientation = QuadMesh.FACE_Y
	for k in range(5):
		var ang2 := TAU * float(k) / 5.0 + 0.9
		var dist := 8.0 + 3.5 * float(k % 2)
		var patch := MeshInstance3D.new()
		patch.name = "TurfGroundTag"
		patch.mesh = patch_mesh
		patch.material_override = paint_mat
		patch.position = Vector3(cos(ang2) * dist, 0.20,
			sin(ang2) * dist)
		patch.rotation.y = -ang2 + 0.4
		patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		patch.visibility_range_end = 55.0
		node.add_child(patch)
		var tag := Label3D.new()
		tag.text = initial
		tag.font_size = 128
		tag.pixel_size = 0.0042
		tag.modulate = Color(0.96, 0.95, 0.92, 0.80)
		tag.outline_size = 8
		tag.outline_modulate = Color(color.r, color.g, color.b, 0.75)
		tag.position = Vector3(0, 0.02, 0)
		tag.rotation_degrees.x = -90.0
		tag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tag.visibility_range_end = 45.0
		patch.add_child(tag)

## P8-B1: language toggled — relabel territory signs.
func refresh() -> void:
	for terr in TERRITORIES:
		var faction := int(terr["faction"])
		var mk = _markers.get(faction)
		if mk != null:
			var lbl = mk.get_node_or_null("TerritoryLabel")
			if lbl:
				# P11-WS2: never paint over YOUR TURF / UNDER ATTACK.
				if not _attack.is_empty() \
						and int(_attack.get("faction", 0)) == faction:
					lbl.text = "⚠ UNDER ATTACK!"
				elif is_turf_owned(faction):
					lbl.text = "★ YOUR TURF"
				else:
					lbl.text = _t("⚠ " + str(terr.get("name_en", terr["name_ar"])),
						"⚠ " + str(terr["name_ar"]))

func territory_at(pos: Vector3) -> Dictionary:
	for t in TERRITORIES:
		var c: Vector3 = t["centre"]
		if Vector2(pos.x - c.x, pos.z - c.z).length() <= float(t["radius"]):
			return t
	return {}

func is_hostile(faction: int) -> bool:
	return int(_hostile_until.get(faction, 0)) > Time.get_ticks_msec()

func make_hostile(faction: int, reason_ar: String, seconds: float = 45.0) -> void:
	if is_turf_owned(faction):
		return # P10-2B: your turf never turns on you
	var was := is_hostile(faction)
	if not was:
		_capture_baseline[faction] = _kos
		_capture_needed[faction] = maxi(members(faction).size(), 1)
	_hostile_until[faction] = Time.get_ticks_msec() + int(seconds * 1000.0)
	var crime: Node = _d.get("crime")
	for npc in crime.get("_npcs"):
		if is_instance_valid(npc) and int(npc.get("faction")) == faction \
				and int(npc.get("ai_state")) == 0:
			npc.set("ai_state", 2) # ATTACK
			npc.set("speed", 3.9)
	if not was:
		_d.call("feedback", reason_ar)
		_d.call("_log", "gang %d hostile: %s" % [faction, reason_ar])

func on_member_attacked(npc) -> void:
	var faction := int(npc.get("faction"))
	if faction in [FACTION_EASTSIDE, FACTION_HARBOR, FACTION_FINANCIAL]:
		make_hostile(faction, _t("The gang attacks to defend its own!", ""))
		# Phase 5 WS-A: being hit suppresses the victim + nearby
		# allies — they dive for cover (MeleeSystem ranged brain)
		# and shoot worse for a moment.
		var until := Time.get_ticks_msec() + 1300
		(npc as Node).set_meta("combat_suppressed_until", until)
		for ally in members(faction):
			if is_instance_valid(ally) and ally != npc \
					and (ally as Node3D).global_position.distance_to(
						(npc as Node3D).global_position) < 22.0:
				(ally as Node).set_meta("combat_suppressed_until",
					Time.get_ticks_msec() + 900)
		suppressed_events += 1

func on_gunshot(pos: Vector3) -> void:
	var t := territory_at(pos)
	if not t.is_empty():
		make_hostile(int(t["faction"]), _t("You fired in gang turf!", ""))
	# Phase 5 WS-A suppression: hostile members near the shot take
	# cover instead of standing in the open trading fire.
	for terr in TERRITORIES:
		var faction := int(terr["faction"])
		if not is_hostile(faction) and faction != _attack_fighting_faction():
			continue
		for npc in members(faction):
			if is_instance_valid(npc) and int(npc.get("ai_state")) == 2 \
					and (npc as Node3D).global_position.distance_to(pos) < 34.0:
				(npc as Node).set_meta("combat_suppressed_until",
					Time.get_ticks_msec() + 1200)
				suppressed_events += 1

## Mission support: count living members of a faction near a centre.
func alive_members(faction: int) -> int:
	var n := 0
	for npc in (_d.get("crime") as Node).get("_npcs"):
		if is_instance_valid(npc) and int(npc.get("faction")) == faction \
				and int(npc.get("ai_state")) != 3:
			n += 1
	return n

func members(faction: int) -> Array:
	var out: Array = []
	for npc in (_d.get("crime") as Node).get("_npcs"):
		if is_instance_valid(npc) and int(npc.get("faction")) == faction:
			out.append(npc)
	return out

var _cap_done: Dictionary = {}
var _skel_done: Dictionary = {}
var _prev_pos: Dictionary = {}

## P12-WS2 realistic gang members (replaces the emissive cap disc +
## front/back vest BOXES that floated off the body in Ashraf's
## screenshot). Members now look like ordinary people: the Nathan
## model's own clothes get a per-member outfit tint (adjacent
## members strongly different), the far capsule LOD gets a muted
## varied clothing colour instead of a solid neon body, and gang
## identity is one subtle bone-attached cap or bandana in a muted
## gang colour (same proportions as the pedestrian accessories, so
## it follows the head animation and never floats).
const _OUTFIT_TINTS: Array[Color] = [
	Color(1.0, 1.0, 1.0),        # white tee / blue jeans (stock)
	Color(0.45, 0.55, 0.72),     # slate-blue top (PROF16 WS-D softened)
	Color(0.86, 0.50, 0.40),     # dusty rust top
	Color(0.47, 0.64, 0.40),     # olive top
	Color(0.34, 0.35, 0.40),     # charcoal top
	Color(0.86, 0.73, 0.50),     # sand top
]
const _CAPSULE_COLS: Array[Color] = [
	Color(0.30, 0.34, 0.46), Color(0.42, 0.30, 0.26),
	Color(0.32, 0.38, 0.28), Color(0.24, 0.24, 0.28),
	Color(0.48, 0.42, 0.34), Color(0.38, 0.32, 0.28), # PROF16 WS-D was purple capsule
]
const _SKIN_COLS: Array[Color] = [
	Color(0.84, 0.68, 0.56), Color(0.72, 0.54, 0.42),
	Color(0.58, 0.42, 0.32), Color(0.90, 0.74, 0.62),
]

func _member_variant(faction: int, idx: int) -> int:
	# Faction offset keeps neighbouring gangs from matching too.
	return (idx + faction) % _OUTFIT_TINTS.size()

func _ensure_caps() -> void:
	for terr in TERRITORIES:
		var faction := int(terr["faction"])
		var accent: Color = terr["color"]
		var idx := 0
		for npc in members(faction):
			var variant := _member_variant(faction, idx)
			idx += 1
			var id: int = npc.get_instance_id()
			if not _cap_done.has(id):
				_cap_done[id] = true
				# Far LOD: muted varied clothes, varied skin.
				var vm = npc.get("visual_mesh") as MeshInstance3D
				if vm != null:
					var m := StandardMaterial3D.new()
					m.albedo_color = _CAPSULE_COLS[variant]
					m.roughness = 0.92
					vm.material_override = m
				var hm = npc.get("head_mesh") as MeshInstance3D
				if hm != null:
					var hmat := StandardMaterial3D.new()
					hmat.albedo_color = _SKIN_COLS[variant
						% _SKIN_COLS.size()]
					hmat.roughness = 0.65
					hm.material_override = hmat
			# Skeletal LOD appears later (near player): dress it once.
			var skel_root = npc.get("skel_root")
			if skel_root != null and not _skel_done.has(id):
				_skel_done[id] = true
				_dress_member(skel_root, variant, accent)
			_face_movement(npc)

## Phase 2 WS-C: material-aware outfit on the gang-jacket body
## (top/bottom/skin/hair by material-name keys — the old whole-atlas
## tint would paint skin/hair the outfit colour on multi-material
## bodies) + bone-attached cap/bandana in muted gang colour
## (Ara/MH bone space +Y up/+Z front).
func _dress_member(skel_root: Node, variant: int, accent: Color) -> void:
	var tops: Array[Color] = [Color(0.32, 0.33, 0.38), Color(0.27, 0.33, 0.43), # PROF16 WS-D blue softened
		Color(0.52, 0.26, 0.20), Color(0.30, 0.38, 0.22),
		Color(0.16, 0.16, 0.19), Color(0.55, 0.45, 0.30)]
	var skins: Array[Color] = [Color(1.15, 1.05, 0.95), Color(0.95, 0.82, 0.70),
		Color(0.78, 0.62, 0.50), Color(1.30, 1.15, 1.0)]
	var hairs: Array[Color] = [Color(0.14, 0.11, 0.09), Color(0.42, 0.26, 0.15),
		Color(0.10, 0.09, 0.09), Color(0.70, 0.68, 0.66)]
	_Bodies.dress(skel_root, tops[variant % tops.size()],
		_CAPSULE_COLS[variant % _CAPSULE_COLS.size()].darkened(0.25),
		skins[variant % skins.size()], hairs[variant % hairs.size()],
		Color(0.12, 0.11, 0.12))
	var skeleton := _Bodies.find_skeleton(skel_root)
	var cloth: Color = accent.lerp(Color(0.24, 0.24, 0.27), 0.38) \
		.darkened(0.10 + 0.06 * float(variant % 3))
	if variant % 2 == 0:
		_Bodies.add_cap(skeleton, cloth, "GangHeadwear")
	else:
		_Bodies.add_bandana(skeleton, cloth)

## Patrol members face where they walk (the crime system never
## rotates them, so they slid sideways/backwards). Presentation
## only: combat facing stays with the melee system (state 2).
func _face_movement(npc) -> void:
	var node := npc as Node3D
	var id: int = npc.get_instance_id()
	var pos := node.global_position
	var prev: Vector3 = _prev_pos.get(id, pos)
	_prev_pos[id] = pos
	if int(npc.get("ai_state")) != 0:
		return
	var delta := pos - prev
	delta.y = 0.0
	var step := delta.length()
	if step < 0.002 or step > 0.6:
		return # idle, or a teleport/respawn jump
	var dir := delta / step
	# Model front is the npc's -Z.
	var target_yaw := atan2(-dir.x, -dir.z)
	node.rotation.y = lerp_angle(node.rotation.y, target_yaw, 0.18)

func _process(delta: float) -> void:
	if _d == null:
		return
	_ensure_caps()
	_tick -= delta
	var player_pos: Vector3 = _d.call("player_pos")
	# Territory presence rules (checked at 4 Hz).
	if _tick <= 0.0:
		_tick = 0.25
		for terr0 in TERRITORIES:
			var mk = _markers.get(int(terr0["faction"]))
			if mk != null:
				mk.visible = player_pos.distance_to(terr0["centre"]) < 95.0 # P12-WS2 near-only dressing
		_check_takeover(player_pos) # P10-2B
		_update_attack(0.25, player_pos) # P11-WS2 retake attacks
		var t := territory_at(player_pos)
		for terr in TERRITORIES:
			var faction := int(terr["faction"])
			if not t.is_empty() and int(t["faction"]) == faction \
					and not is_turf_owned(faction):
				if not bool(_entered.get(faction, false)):
					_entered[faction] = true
					_d.call("feedback", _t("⚠ %s — gang turf. They are watching you.",
						"⚠ %s — . .") % _t(str(terr.get("name_en", terr["name_ar"])), str(terr["name_ar"])))
				_linger[faction] = float(_linger.get(faction, 0.0)) + 0.25
				if bool(_d.call("is_armed")) and float(_linger[faction]) > 0.8:
					make_hostile(faction, _t("You entered gang turf armed!", ""))
				elif float(_linger[faction]) > LINGER_SECONDS:
					make_hostile(faction, _t("The gang wants you out of its turf!", ""))
				elif float(_linger[faction]) > 1.8 and not bool(_warned.get(faction, false)):
					_warned[faction] = true
					_d.call("feedback", _t("You are in %s — leave before they turn hostile", "%s") % _t(str(terr.get("name_en", terr["name_ar"])), str(terr["name_ar"])))
			else:
				_linger[faction] = 0.0
				_warned[faction] = false
				_entered[faction] = false
		# Phase 5 WS-A: members who revived from knockdown while
		# their gang is still hostile rejoin the fight (they used
		# to revive into PATROL and wander off mid-battle).
		for terr_r in TERRITORIES:
			var fr := int(terr_r["faction"])
			if is_hostile(fr) or fr == _attack_fighting_faction():
				for npc_r in members(fr):
					if is_instance_valid(npc_r) \
							and int(npc_r.get("ai_state")) == 0 \
							and (npc_r as Node3D).global_position.distance_to(player_pos) < 55.0:
						npc_r.set("ai_state", 2)
						npc_r.set("speed", 3.9)
		# Cool-down: hostile gang far from the player stands down.
		for terr in TERRITORIES:
			var faction2 := int(terr["faction"])
			if is_hostile(faction2):
				var c: Vector3 = terr["centre"]
				if Vector2(player_pos.x - c.x, player_pos.z - c.z).length() > float(terr["radius"]) + 55.0:
					_hostile_until[faction2] = 0
					for npc in members(faction2):
						if int(npc.get("ai_state")) == 2:
							npc.set("ai_state", 0)
							npc.set("speed", 2.6)
					_d.call("_log", "gang %d cooled down" % faction2)
	_update_shooters(delta, player_pos)

## Hostile gang members shoot at mid range (capped shooters, low
## accuracy, tracer through the weapon rig pools). Melee range is
## handled by the crime system's ATTACK state.
## Phase 5 WS-A squad roles + fire discipline. Per hostile faction
## the first MAX_SHOOTERS living members are ranged (meta
## combat_ranged: MeleeSystem holds them at range, flanks and
## seeks cover); the rest are melee flankers. Shooters fire in
## bursts from a magazine, reload behind cover, and NEVER fire
## without line-of-sight (the old roll hit through walls).
func _update_shooters(delta: float, player_pos: Vector3) -> void:
	var now := Time.get_ticks_msec()
	for terr in TERRITORIES:
		var faction := int(terr["faction"])
		# P11-WS2: retake attackers shoot too (owned turf is never
		# "hostile", so the fight phase needs its own gate).
		var active := is_hostile(faction) \
			or faction == _attack_fighting_faction()
		var ranged_count := 0
		for npc in members(faction):
			if not is_instance_valid(npc):
				continue
			var is_ranged := active and int(npc.get("ai_state")) == 2 \
				and ranged_count < MAX_SHOOTERS
			if is_ranged:
				ranged_count += 1
			(npc as Node).set_meta("combat_ranged", is_ranged)
			if is_ranged:
				(npc as Node).set_meta("combat_flank_sign",
					1.0 if ranged_count % 2 == 1 else -1.0)
				_ensure_gun_prop(npc)
				_tick_shooter(npc, delta, player_pos, now)
			elif _gun_props.has(npc.get_instance_id()) \
					and is_instance_valid(_gun_props[npc.get_instance_id()]):
				(_gun_props[npc.get_instance_id()] as MeshInstance3D).visible = false

func _tick_shooter(npc, delta: float, player_pos: Vector3, now: int) -> void:
	var node := npc as Node3D
	var id: int = npc.get_instance_id()
	var g: Dictionary = _gun_state.get(id, {})
	if g.is_empty():
		g = {"mag": 9, "burst": 0, "cd": _rng.randf_range(0.4, 1.1),
			"reload_until": 0}
		_gun_state[id] = g
	if now < int(g["reload_until"]):
		return # reloading behind cover (meta set at reload start)
	if int(g["mag"]) <= 0:
		g["mag"] = 9
		g["burst"] = 0
		g["reload_until"] = now + 1700
		g["cd"] = 0.25
		(npc as Node).set_meta("combat_reload_until", int(g["reload_until"]))
		reloads += 1
		_d.call("_log", "gang shooter reloading")
		return
	g["cd"] = float(g["cd"]) - delta
	if float(g["cd"]) > 0.0:
		return
	var dist := node.global_position.distance_to(player_pos)
	if dist < 4.5 or dist > 34.0 or not bool(_d.call("on_foot")):
		g["cd"] = 0.22
		return
	if not _los_clear(node.global_position, player_pos):
		g["cd"] = 0.30 # hold fire: no shooting through cover
		return
	_fire_at_player(node, player_pos, dist, now)
	g["mag"] = int(g["mag"]) - 1
	g["burst"] = int(g["burst"]) + 1
	if int(g["burst"]) >= 3:
		g["burst"] = 0
		g["cd"] = _rng.randf_range(0.95, 1.65) # burst pause: move/peek
	else:
		g["cd"] = _rng.randf_range(0.17, 0.24)

## Chest-height line-of-sight vs world geometry (layer 1).
func _los_clear(from_pos: Vector3, to_pos: Vector3) -> bool:
	var hero: Node3D = _d.get("hero")
	var space := hero.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(
		from_pos + Vector3(0, 1.35, 0), to_pos + Vector3(0, 1.15, 0), 1 | 2)
	q.exclude = [hero.get_rid()]
	return space.intersect_ray(q).is_empty()

func _ensure_gun_prop(npc) -> void:
	var id: int = npc.get_instance_id()
	if _gun_props.has(id) and is_instance_valid(_gun_props[id]):
		(_gun_props[id] as MeshInstance3D).visible = true
		return
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.05, 0.07, 0.24)
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.08, 0.08, 0.10)
	mi.material_override = m
	mi.position = Vector3(0.38, 1.32, -0.28)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(npc as Node3D).add_child(mi)
	_gun_props[id] = mi

func _fire_at_player(from_node: Node3D, player_pos: Vector3,
		dist: float, now: int) -> void:
	var from_pos := from_node.global_position + Vector3(0, 1.35, 0)
	var target := player_pos + Vector3(0, 1.15, 0)
	# Accuracy: range, player speed, suppression, and whether the
	# player is aiming back at this shooter all matter.
	var speed: float = _d.call("player_speed")
	var hit_chance := clampf(0.50 - dist * 0.008 - speed * 0.040, 0.07, 0.46)
	if now < int(from_node.get_meta("combat_suppressed_until", 0)):
		hit_chance *= 0.45
	if bool(_d.call("is_aiming_weapon")):
		var cam_f: Vector3 = _d.call("camera_forward")
		var to_s := (from_node.global_position - player_pos).normalized()
		if cam_f.dot(to_s) > 0.92:
			hit_chance *= 0.55 # aimed at: shooter flinches
	var hit := _rng.randf() < hit_chance
	var end_pos := target if hit else target + Vector3(
		_rng.randf_range(-1.6, 1.6), _rng.randf_range(-0.5, 0.9), _rng.randf_range(-1.6, 1.6))
	var rig: Node = _d.get("rig")
	if rig:
		rig.call("spawn_tracer", from_pos, end_pos)
		rig.call("spawn_impact", end_pos, Vector3.UP)
	_d.call("snd_gunshot", 1)
	shots_fired += 1
	if hit:
		var dmg := lerpf(8.5, 4.5, clampf((dist - 6.0) / 26.0, 0.0, 1.0))
		_d.call("damage_player", dmg * _rng.randf_range(0.8, 1.15),
			"gang", from_node.global_position)
	_d.call("_log", "gang shot hit=%s" % str(hit))
