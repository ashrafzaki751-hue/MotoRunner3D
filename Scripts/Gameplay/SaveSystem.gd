extends Node
## Program 4 Phase G — unified save game.
##
## One file, user://motorunner_save.json (version 2), merging every
## progress store that existed before:
##   - GameFlowUI's moto_city_save.json fields (cash, old missions,
##     fuel, bike hp, upgrades, hero/bike pos) — same field names,
##     so the old file remains a readable subset;
##   - MissionSystem/MapSystem's motorunner_progress.json
##     (collectibles_found, missions_completed) — read fresh on
##     every save and written back in the v1 format on save AND
##     load, so Phase D persistence keeps working unchanged and a
##     unified load restores collectibles on the next boot (the map
##     reads progress in setup(); cash/weapons/HP/armor/position
##     restore immediately in the live session);
##   - weapons/ammo/current weapon + HP/armor (new), Phase G stats
##     (stunts/taxi/bribes), quality level.
## Backward compatible: load_game() falls back to the old
## moto_city_save.json if no unified file exists yet.
## Group "save_system": save_game()/load_game()/has_save() for the
## pause menu. Keys: F6 save, F7 load. Autosave every 90 s once the
## game has started (only after the first manual save or load, so a
## fresh "Start New Game" never silently overwrites an old save).

const InteriorMgrScript := preload("res://Scripts/CityV2/InteriorManager.gd")
const SAVE_PATH := "user://motorunner_save.json"
const LEGACY_PATH := "user://moto_city_save.json"
const PROGRESS_PATH := "user://motorunner_progress.json"
const AUTOSAVE_S := 90.0

var _hero: Node3D = null
var _bike: Node3D = null
var _crime: Node = null
var _svc: Node = null
var _flow: Node = null
var _autosave_t: float = AUTOSAVE_S
var _armed := false # autosave only after first save/load this session
var last_save_ok := false
var last_load_ok := false

func setup(hero: Node3D, bike: Node3D, crime: Node, svc: Node, flow: Node) -> void:
	_hero = hero
	_bike = bike
	_crime = crime
	_svc = svc
	_flow = flow
	add_to_group("save_system")
	print("[Save] ready unified=", has_save(), " legacy=", FileAccess.file_exists(LEGACY_PATH))

func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH) or FileAccess.file_exists(LEGACY_PATH)

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func _write_json(path: String, data: Dictionary) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data))
	f.close()
	return true

func _group(name: String) -> Node:
	var nodes := get_tree().get_nodes_in_group(name)
	return nodes[0] if not nodes.is_empty() else null

func collect_state() -> Dictionary:
	var progress := _read_json(PROGRESS_PATH)
	var weapons: Array = []
	if _crime:
		for w in _crime.get("weapons"):
			weapons.append({"unlocked": bool(w.get("unlocked", false)),
				"mag": int(w.get("mag", 0)), "reserve": int(w.get("reserve", 0))})
	var pickups := _group("pickups")
	var settings := _group("settings")
	var story := _group("story_system") # Phase 9 campaign state
	var economy := _group("economy") # P10-2B jobs/levels/property
	return {
		"version": 2,
		"saved_at_unix": int(Time.get_unix_time_from_system()),
		# --- legacy GameFlowUI fields (same names) ---
		"cash": int(_svc.call("get_cash")) if _svc else 250,
		"completed_missions": int(_svc.call("get_completed_missions")) if _svc else 0,
		"fuel_pct": float(_svc.call("get_fuel_pct")) if _svc else 100.0,
		"bike_hp": float(_svc.call("get_bike_hp")) if _svc else 100.0,
		"upgrade_speed_lv": int(_flow.get("upgrade_speed_lv")) if _flow else 0,
		"upgrade_fuel_lv": int(_flow.get("upgrade_fuel_lv")) if _flow else 0,
		"hero_pos": [_hero.global_position.x, _hero.global_position.y,
			_hero.global_position.z] if _hero else [561.0, 0.5, -176.0],
		"bike_pos": [_bike.global_position.x, _bike.global_position.y,
			_bike.global_position.z] if _bike else [564.0, 0.5, -176.0],
		# --- Phase D progress (merged, v1-compatible) ---
		"collectibles_found": progress.get("collectibles_found", []),
		"missions_completed": progress.get("missions_completed", []),
		# --- new in Phase G ---
		"player_hp": float(_crime.get("player_hp")) if _crime else 100.0,
		"armor": float(pickups.call("get_armor")) if pickups else 0.0,
		"current_weapon": int(_crime.get("current_weapon")) if _crime else 0,
		"weapons": weapons,
		"stats": pickups.get("stats") if pickups else {},
		"quality_level": int(settings.get("current_level")) if settings else 1,
		# Program 7: UI language mirrors into the save (v2-compatible
		# extra field; Localization's own cfg remains the boot source).
		"language": Localization.lang,
		# --- Phase 9 story campaign + interior secrets ---
		"story": story.call("collect_save") if story else {},
		"secrets_found": InteriorMgrScript.secrets_found_ids(),
		# --- P10-2B economy (v2-compatible extra field) ---
		"economy": economy.call("collect_save") if economy else {},
	}

func save_game(quiet: bool = false) -> bool:
	var data := collect_state()
	last_save_ok = _write_json(SAVE_PATH, data)
	if last_save_ok:
		# Keep Phase D's file in sync (v1 format, unchanged).
		_write_json(PROGRESS_PATH, {"version": 1,
			"collectibles_found": data["collectibles_found"],
			"missions_completed": data["missions_completed"]})
		_armed = true
		if not quiet:
			InteriorMgrScript.show_feedback(
				Localization.t("Game saved ✓", "Game saved ✓"))
		print("[Save] saved cash=", data["cash"], " weapons=", data["weapons"].size(),
			" collectibles=", (data["collectibles_found"] as Array).size(),
			" missions=", (data["missions_completed"] as Array).size())
	return last_save_ok

func load_game() -> bool:
	var data := _read_json(SAVE_PATH)
	if data.is_empty():
		data = _read_json(LEGACY_PATH) # backward-compatible fallback
	if data.is_empty():
		last_load_ok = false
		return false
	if _svc:
		_svc.set("_player_cash", int(data.get("cash", 250)))
		_svc.set("_completed_missions", int(data.get("completed_missions", 0)))
		_svc.set("_fuel_pct", float(data.get("fuel_pct", 100.0)))
		_svc.set("_bike_hp", float(data.get("bike_hp", 100.0)))
	if _flow:
		_flow.set("upgrade_speed_lv", int(data.get("upgrade_speed_lv", 0)))
		_flow.set("upgrade_fuel_lv", int(data.get("upgrade_fuel_lv", 0)))
	if _crime:
		if data.has("player_hp"):
			_crime.set("player_hp", clampf(float(data["player_hp"]), 1.0,
				float(_crime.get("player_max_hp"))))
		var saved_weapons: Array = data.get("weapons", [])
		var live: Array = _crime.get("weapons")
		for i in range(mini(saved_weapons.size(), live.size())):
			var sw: Dictionary = saved_weapons[i]
			live[i]["unlocked"] = bool(sw.get("unlocked", live[i]["unlocked"]))
			live[i]["mag"] = int(sw.get("mag", live[i]["mag"]))
			live[i]["reserve"] = int(sw.get("reserve", live[i]["reserve"]))
		if data.has("current_weapon"):
			_crime.set("current_weapon",
				clampi(int(data["current_weapon"]), 0, maxi(live.size() - 1, 0)))
	var pickups := _group("pickups")
	if pickups:
		if data.has("armor"):
			pickups.call("set_armor", float(data["armor"]))
		if typeof(data.get("stats")) == TYPE_DICTIONARY:
			pickups.set("stats", data["stats"])
	# Phase 9: restore story chapter/objective/lore/unlocks/secrets.
	var story := _group("story_system")
	if story and typeof(data.get("story")) == TYPE_DICTIONARY \
			and not (data.get("story") as Dictionary).is_empty():
		story.call("apply_save", data["story"])
	elif data.has("secrets_found"):
		InteriorMgrScript.set_secrets_found(data.get("secrets_found", []))
	# P10-2B: restore XP/property/outfits/jobs.
	var economy := _group("economy")
	if economy and typeof(data.get("economy")) == TYPE_DICTIONARY \
			and not (data.get("economy") as Dictionary).is_empty():
		economy.call("apply_save", data["economy"])
	# Progress back to Phase D's file (applies to map/chain next boot;
	# if this load happens before MissionSystem setup it applies now).
	if data.has("collectibles_found") or data.has("missions_completed"):
		_write_json(PROGRESS_PATH, {"version": 1,
			"collectibles_found": data.get("collectibles_found", []),
			"missions_completed": data.get("missions_completed", [])})
	# Position last: the CoastalTestRoot teleport watchdog force-builds
	# the world around any >80 m jump, so this cannot void-fall.
	var hp_arr: Array = data.get("hero_pos", [])
	if _hero and hp_arr.size() == 3:
		var hy := float(hp_arr[1])
		# Phase 9: a save made inside an interior cell (y~-6) must not
		# reload under the street with no room built; surface at same XZ.
		if hy < -2.5 and InteriorMgrScript.inside_id == "":
			hy = 0.5
		_hero.global_position = Vector3(float(hp_arr[0]), hy, float(hp_arr[2]))
		if _hero is CharacterBody3D:
			(_hero as CharacterBody3D).velocity = Vector3.ZERO
	var bp_arr: Array = data.get("bike_pos", [])
	if _bike and bp_arr.size() == 3:
		_bike.global_position = Vector3(float(bp_arr[0]), float(bp_arr[1]), float(bp_arr[2]))
	_armed = true
	# Program 7: restore the saved UI language, if present.
	if data.has("language"):
		Localization.set_lang(str(data["language"]), get_tree())
	last_load_ok = true
	InteriorMgrScript.show_feedback(
		Localization.t("Game loaded ✓", "Game loaded ✓"))
	print("[Save] loaded cash=", data.get("cash"), " hp=", data.get("player_hp"),
		" armor=", data.get("armor"), " version=", data.get("version", 1))
	return true

func _process(delta: float) -> void:
	if not _armed:
		return
	if _flow and not bool(_flow.get("game_started")):
		return
	_autosave_t -= delta
	if _autosave_t <= 0.0:
		_autosave_t = AUTOSAVE_S
		save_game(true)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F6:
			save_game()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_F7:
			load_game()
			get_viewport().set_input_as_handled()
