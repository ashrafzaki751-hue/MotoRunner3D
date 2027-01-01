extends Node3D
## Program 10 Phase 3 — OUT-OF-THE-BOX living world (autoload, self-wiring).
## New module only: finds the GameplayDirector via its group, hooks the
## CrashSystem signals (police.crash_system), polls wanted/missions/cash.
## No HUD/mission/gang/save/police/traffic/hero files edited; own touch UI.
## 1 Phone (calls/messages/feed/selfie/map)  2 Breaking-news ticker +
## ped speech bubbles  3 District reputation (hero/menace, price hook)
## 4 Random events with choices  5 Daily challenges + records (persisted)
## 6 Street dogs/cats (pooled) + rideable desert horse
## 7 Port Umbra lore secrets + treasure-diver / boat-smuggler odd jobs.
## All procedural, pooled, no textures/downloads, English only, daytime
## and glow untouched. State persists in user://motorunner_living.cfg.

signal news_published(headline: String)
signal reputation_changed(district: String, value: int)
signal phone_message(from_name: String, text: String)
signal event_started(kind: String, pos: Vector3)
signal event_resolved(kind: String, helped: bool)
signal record_broken(kind: String, value: float)
signal lore_found(id: String, title: String)

const _Bodies := preload("res://Scripts/Animation/CharacterBodies.gd")
const SAVE_PATH := "user://motorunner_living.cfg"
const DISTRICTS := ["Financial District", "Downtown", "Coastal", "Harbor",
	"Eastside", "Desert", "Port Umbra", "Harbor Island"]
const GIVER_LINES := {
	"Victor Hale": "The shipment went smooth. More work soon, Alex.",
	"Danny Cole": "Your driving is getting famous. Race again?",
	"Frank Doyle": "You saved my money bag. Coffee is on me!",
	"Henry Ward": "I sleep safe thanks to you.",
	"Tony Russo": "The workshop respects you now.",
}
const LORE := [
	["umbra_chapel", "Chapel Note", Vector3(1786, 1.7, -424),
		"\"Day 41. The bell rings by itself at noon. We stopped asking why.\""],
	["umbra_grave", "Graveyard Note", Vector3(1985, 1.7, -322),
		"\"Here lies Captain Umbra. He buried his gold where the gulls argue.\""],
	["umbra_hotel", "Hotel Note", Vector3(1772, 1.7, -322),
		"\"Room 13 checks in every Friday. Room 13 does not exist.\""],
	["umbra_warehouse", "Warehouse Note", Vector3(1928, 1.7, -88),
		"\"Crates marked FISH. Nothing inside ever swam.\""],
	["umbra_ghost", "Ghost Ship Note", Vector3(1620, 0.6, -632),
		"\"The ship sails empty, but its lantern is always lit.\""],
]
const HORSE_HOME := Vector3(-612, 0.3, 2140) # by the Desert Rose Motel

var _d: Node = null # GameplayDirector
var _hero: Node3D = null
var _rng := RandomNumberGenerator.new()
var _time := 0.0
var _cfg := ConfigFile.new()
var _wired_crash := false

# Reputation / records / daily (persisted)
var _rep: Dictionary = {} # district -> -100..100 (hero +, menace -)
var _records := {"longest_chase_s": 0.0, "highest_jump_m": 0.0,
	"fastest_kmh": 0.0, "events_helped": 0, "photos": 0, "lore": 0}
var _daily_date := ""
var _daily: Array = [] # {id,label,target,progress,done}
var _lore_found: Dictionary = {}

# Phone / feed / news
var _messages: Array = [] # {from,text}
var _feed: Array = [] # strings, newest first
var _news_queue: Array = []
var _ticker_text := ""
var _ticker_x := 0.0
var _combat_t := 0.0 # SHOOTFIX WS-A combat-focus linger
var _pending_toast := "" # toast held until the fight ends
var _call: Dictionary = {} # {from,line,t}
var _phone_open := false
var _phone_tab := "msgs"
var _unread := 0
var _selfie_tex: Texture2D = null

# Poll state
var _prev_wanted := 0
var _chase_t := 0.0
var _chase_peak := 0
var _air_peak := 0.0
var _air_ground := 0.0
var _was_air := false
var _last_pos := Vector3.ZERO
var _drive_m_today := 0.0
var _bubble_t := 2.0
var _event_cd := 55.0
var _call_cd := 40.0
var _district_now := "Coastal"
var _known_missions_done := -1

# Random event state
var _event: Dictionary = {} # {kind,pos,node,t,stage,...}
var _events_done := 0

# Animals / horse
var _animals: Array = [] # {node,kind,vel,target,t,phase,legs,tail,head}
var _horse: Dictionary = {}
var _mounted := false
var _horse_speed := 0.0

# Lore / odd jobs
var _lore_nodes: Dictionary = {}
var _job: Dictionary = {} # {kind,stage,pos,node,t}
var _job_markers: Array = []

# UI
var _ui: CanvasLayer
var _phone_btn: Button
var _ticker_bar: PanelContainer
var _ticker_lbl: Label
var _phone_panel: PanelContainer
var _phone_body: VBoxContainer
var _call_banner: PanelContainer
var _call_lbl: Label
var _event_card: PanelContainer
var _event_lbl: Label
var _event_btn_a: Button
var _event_btn_b: Button
var _action_btn: Button # contextual: HELP / RIDE / DIVE / TAKE CRATE...
var _toast_lbl: Label
var _toast_t := 0.0
var _flash: ColorRect
var _bubbles: Array = [] # pooled Label3D {node,t}
var _mats: Dictionary = {}

func _ready() -> void:
	_rng.seed = 20261213
	add_to_group("living_world")
	_load_cfg()
	_build_ui()
	_build_bubbles()
	_build_animals()
	_build_horse()
	_build_lore_and_jobs()
	_ensure_daily()
	_news("Moto City wakes up: another bright day on the coast")
	_feed_add("Welcome to Moto City. Your story starts now.")
	_message("Victor Hale", "You have my number now. Jobs pay well, Alex.", false)

# ------------------------------------------------------------- persistence
func _load_cfg() -> void:
	if _cfg.load(SAVE_PATH) != OK:
		return
	for dist in DISTRICTS:
		_rep[dist] = int(_cfg.get_value("rep", dist, 0))
	for k in _records.keys():
		_records[k] = _cfg.get_value("records", k, _records[k])
	_daily_date = str(_cfg.get_value("daily", "date", ""))
	_daily = _cfg.get_value("daily", "list", [])
	for id in _cfg.get_value("lore", "found", []):
		_lore_found[str(id)] = true
	_records["lore"] = _lore_found.size()

func _save_cfg() -> void:
	for dist in DISTRICTS:
		_cfg.set_value("rep", dist, int(_rep.get(dist, 0)))
	for k in _records.keys():
		_cfg.set_value("records", k, _records[k])
	_cfg.set_value("daily", "date", _daily_date)
	_cfg.set_value("daily", "list", _daily)
	_cfg.set_value("lore", "found", _lore_found.keys())
	_cfg.save(SAVE_PATH)

func _ensure_daily() -> void:
	var today := Time.get_date_string_from_system()
	if _daily_date == today and _daily.size() == 3:
		return
	_daily_date = today
	var seed_rng := RandomNumberGenerator.new()
	seed_rng.seed = hash(today)
	var pool := [
		["drive_km", "Drive 3 km", 3000.0],
		["help", "Help 2 people in events", 2.0],
		["photo", "Take 2 selfies", 2.0],
		["escape", "Escape a police chase", 1.0],
		["speed", "Reach 130 km/h", 130.0],
		["lore", "Find 1 Umbra secret", 1.0],
	]
	pool.shuffle()
	# deterministic-ish pick: rotate by day hash
	var off := absi(seed_rng.randi()) % pool.size()
	_daily = []
	for i in range(3):
		var p: Array = pool[(off + i) % pool.size()]
		_daily.append({"id": p[0], "label": p[1], "target": p[2],
			"progress": 0.0, "done": false})
	_save_cfg()

func _daily_add(id: String, amount: float, absolute := false) -> void:
	for c in _daily:
		if str(c["id"]) != id or bool(c["done"]):
			continue
		c["progress"] = maxf(float(c["progress"]), amount) if absolute \
			else float(c["progress"]) + amount
		if float(c["progress"]) >= float(c["target"]):
			c["done"] = true
			_feed_add("Daily challenge done: " + str(c["label"]) + " (+150 CR)")
			_news("Local hero completes daily challenge: " + str(c["label"]))
			if _d:
				_d.call("add_cash", 150, "Daily challenge")
				_d.call("feedback", "Daily challenge done! +150 CR")
			_save_cfg()

# ------------------------------------------------------------- public API
func district_at(pos: Vector3) -> String:
	if Vector2(pos.x - 1780, pos.z + 260).length() < 420.0:
		return "Port Umbra"
	if Vector2(pos.x + 50, pos.z + 2180).length() < 380.0:
		return "Harbor Island"
	if pos.z > 900.0 or pos.x < -620.0:
		return "Desert"
	if pos.x > 760.0:
		return "Harbor"
	if pos.x < 430.0 and pos.z > -260.0:
		return "Eastside"
	if pos.z < -700.0:
		return "Coastal"
	if pos.x > 500.0 and pos.z < 60.0:
		return "Financial District"
	return "Downtown"

func reputation(district: String = "") -> int:
	var dist := district if district != "" else _district_now
	return int(_rep.get(dist, 0))

func reputation_title(district: String = "") -> String:
	var r := reputation(district)
	if r >= 40: return "Beloved Hero"
	if r >= 15: return "Local Hero"
	if r <= -40: return "Most Wanted Menace"
	if r <= -15: return "Street Menace"
	return "Unknown"

## Shop hook: heroes get discounts, menaces pay more (0.85 .. 1.20).
func price_multiplier(district: String = "") -> float:
	return clampf(1.0 - float(reputation(district)) * 0.003, 0.85, 1.20)

func add_reputation(delta: int, reason: String = "") -> void:
	var dist := _district_now
	_rep[dist] = clampi(int(_rep.get(dist, 0)) + delta, -100, 100)
	reputation_changed.emit(dist, int(_rep[dist]))
	if reason != "":
		_feed_add(reason + " (" + dist + " rep " + str(_rep[dist]) + ")")
	_save_cfg()

func publish_news(headline: String) -> void:
	_news(headline)

func records() -> Dictionary:
	return _records.duplicate()

func daily_challenges() -> Array:
	return _daily.duplicate(true)

func debug_state() -> Dictionary:
	return {"wired": _d != null, "crash_wired": _wired_crash,
		"district": _district_now, "rep": reputation(),
		"rep_title": reputation_title(), "price_mult": price_multiplier(),
		"messages": _messages.size(), "feed": _feed.size(),
		"news_queued": _news_queue.size(), "ticker": _ticker_text,
		"unread": _unread, "phone_open": _phone_open,
		"event": str(_event.get("kind", "")), "events_done": _events_done,
		"animals": _animals.size(), "mounted": _mounted,
		"records": _records.duplicate(), "daily": _daily.duplicate(true),
		"lore_found": _lore_found.size(), "job": str(_job.get("kind", "")),
		"call_from": str(_call.get("from", ""))}

# ------------------------------------------------------------- wiring
func _find_director() -> void:
	_d = get_tree().get_first_node_in_group("gameplay_director")
	if _d == null:
		return
	_hero = _d.get("hero")
	_last_pos = _hero.global_position if _hero else Vector3.ZERO
	var police: Node = _d.get("police")
	var crash: Node = police.get("crash_system") if police else null
	if crash:
		crash.crash_detected.connect(_on_crash)
		crash.fire_started.connect(_on_fire_started)
		crash.fire_extinguished.connect(_on_fire_out)
		crash.fire_truck_arrived.connect(_on_truck)
		crash.player_unstuck.connect(_on_unstuck)
		_wired_crash = true

func _on_crash(pos: Vector3, severity: float, _other: String) -> void:
	_news("BREAKING: huge crash in " + district_at(pos) +
		" — police and fire truck racing to the scene!")
	add_reputation(-6, "You caused a fiery crash")
	_bubbles_near(pos, ["Did you see that?!", "That driver is crazy!",
		"Call the police!"])

func _on_fire_started(pos: Vector3) -> void:
	_news("BREAKING: vehicle fire in " + district_at(pos) +
		" — flames visible across the district")

func _on_fire_out(_pos: Vector3) -> void:
	_news("Fire crews put out the vehicle fire. Traffic moving again.")

func _on_truck(_pos: Vector3) -> void:
	_news("Fire truck on scene, spraying the wreck")

func _on_unstuck(_pos: Vector3) -> void:
	_feed_add("You squeezed free from a tight spot.")

# ------------------------------------------------------------- main loop
## SHOOTFIX WS-A: aiming / just fired = combat focus; ticker,
## toast and incoming calls wait it out (held, not dropped) so
## the fight HUD stays health/ammo/wanted/crosshair only.
func _combat_focus(delta: float) -> bool:
	var fighting := false
	if _d != null and is_instance_valid(_d):
		if _d.has_method("is_aiming_weapon") \
				and bool(_d.call("is_aiming_weapon")):
			fighting = true
		elif float(_d.get("_aim_hold_t")) > 0.0:
			fighting = true
		# SLICE C: melee swings hold calls/events too (was gun-only,
		# so ANSWER/DECLINE + INTERVENE/IGNORE covered the fight).
		var melee_ref = _d.get("melee")
		if melee_ref != null and is_instance_valid(melee_ref) \
				and (int(melee_ref.get("combo_hits")) > 0 \
				or float(melee_ref.get("_combo_timer")) > 0.0 \
				or float(melee_ref.get("_guard_hold")) > 0.0 \
				or int(melee_ref.get("_swing_kind")) >= 0):
			fighting = true
	if fighting:
		_combat_t = 2.5
	else:
		_combat_t = maxf(_combat_t - delta, 0.0)
	return _combat_t > 0.0

func _process(delta: float) -> void:
	_time += delta
	_cycle_persons() # PROF18 WS-D
	_combat_focus(delta)
	if _d == null:
		_find_director()
		if _d == null:
			return
	if not is_instance_valid(_hero):
		_hero = _d.get("hero")
		if _hero == null:
			return
	var pos: Vector3 = _hero.global_position
	_district_now = district_at(pos)
	_poll_wanted(delta)
	_poll_records(delta, pos)
	_poll_missions()
	_update_ticker(delta)
	_update_bubbles(delta)
	_update_call(delta)
	_update_events(delta, pos)
	_update_animals(delta, pos)
	_update_horse(delta, pos)
	_update_lore_jobs(delta, pos)
	_update_action_button(pos)
	if _toast_t > 0.0 and _combat_t <= 0.0:
		_toast_t -= delta
		_toast_lbl.visible = _toast_t > 0.0
	elif _pending_toast != "" and _combat_t <= 0.0:
		var held := _pending_toast
		_pending_toast = ""
		_toast(held)
	_last_pos = pos

func _poll_wanted(delta: float) -> void:
	var w := int(_d.call("wanted"))
	if w > _prev_wanted and w >= 2:
		_news("BREAKING: police chase in " + _district_now +
			" — suspect wanted at " + str(w) + " stars!")
		_bubbles_near(_hero.global_position,
			["It's him! The wanted driver!", "Run! Police coming!"])
		add_reputation(-3)
	if w > 0:
		_chase_t += delta
		_chase_peak = maxi(_chase_peak, w)
	elif _prev_wanted > 0 and _chase_t > 3.0:
		# escaped (or busted — busted resets cash; treat long chase as news)
		_news("Chase over in " + _district_now + " after " +
			str(int(_chase_t)) + " seconds — driver vanished!")
		_feed_add("You survived a " + str(int(_chase_t)) + "s chase.")
		_daily_add("escape", 1.0)
		if _chase_t > float(_records["longest_chase_s"]):
			_records["longest_chase_s"] = _chase_t
			record_broken.emit("longest_chase_s", _chase_t)
			_feed_add("New record: longest chase " + str(int(_chase_t)) + "s!")
			_save_cfg()
		_chase_t = 0.0
		_chase_peak = 0
	_prev_wanted = w

func _poll_records(delta: float, pos: Vector3) -> void:
	var speed_ms := float(_d.call("player_speed"))
	var kmh := speed_ms * 3.6
	if kmh > float(_records["fastest_kmh"]) and kmh > 40.0:
		_records["fastest_kmh"] = kmh
		record_broken.emit("fastest_kmh", kmh)
		_save_cfg()
	_daily_add("speed", kmh, true)
	var moved := Vector2(pos.x - _last_pos.x, pos.z - _last_pos.z).length()
	if moved < 60.0 and bool(_d.call("in_vehicle")):
		_drive_m_today += moved
		_daily_add("drive_km", moved)
	# Highest jump: airborne apex above takeoff ground (on foot / bike).
	var vy := 0.0
	if "velocity" in _hero:
		vy = (_hero.get("velocity") as Vector3).y
	var on_floor := true
	if _hero.has_method("is_on_floor"):
		on_floor = bool(_hero.call("is_on_floor"))
	if not on_floor and bool(_d.call("on_foot")):
		if not _was_air:
			_air_ground = pos.y
			_air_peak = pos.y
		_air_peak = maxf(_air_peak, pos.y)
	elif _was_air:
		var jump := _air_peak - _air_ground
		if jump > 0.8 and jump > float(_records["highest_jump_m"]):
			_records["highest_jump_m"] = jump
			record_broken.emit("highest_jump_m", jump)
			_feed_add("New record: highest jump %.1f m!" % jump)
			_save_cfg()
	_was_air = not on_floor and bool(_d.call("on_foot"))
	# Incoming calls from mission givers now and then.
	_call_cd -= delta
	if _call_cd <= 0.0 and _call.is_empty() and not _phone_open:
		_call_cd = _rng.randf_range(90.0, 160.0)
		_start_call()

func _poll_missions() -> void:
	var missions: Node = _d.get("missions")
	if missions == null or not missions.has_method("mission_states"):
		return
	var done := 0
	for m in missions.call("mission_states"):
		if str(m.get("state", "")) == "done":
			done += 1
	if _known_missions_done >= 0 and done > _known_missions_done:
		add_reputation(8, "You finished a job for the city")
		_news("Local hero completes another job in " + _district_now)
		_start_call()
	_known_missions_done = done

# ------------------------------------------------------------- news/feed
func _news(headline: String) -> void:
	_news_queue.append(headline)
	if _news_queue.size() > 6:
		_news_queue.pop_front()
	news_published.emit(headline)
	_feed_add("NEWS: " + headline)

func _feed_add(text: String) -> void:
	_feed.push_front(text)
	if _feed.size() > 30:
		_feed.pop_back()
	if _phone_open and _phone_tab == "feed":
		_refresh_phone()

func _message(from_name: String, text: String, notify := true) -> void:
	_messages.push_front({"from": from_name, "text": text})
	if _messages.size() > 30:
		_messages.pop_back()
	if notify and not _phone_open:
		_unread += 1
		_update_phone_btn()
		if not _mission_card_open():
			_toast("💬 " + from_name + ": " + text)
	phone_message.emit(from_name, text)
	if _phone_open and _phone_tab == "msgs":
		_refresh_phone()

func _toast(text: String) -> void:
	if _combat_t > 0.0:
		_pending_toast = text # SHOOTFIX WS-A: show after the fight
		return
	_toast_lbl.text = text
	_toast_lbl.visible = true
	_toast_t = 4.0

func _update_ticker(delta: float) -> void:
	if _combat_t > 0.0:
		# SHOOTFIX WS-A: pause scroll + queue during a fight;
		# ProfessionalHUD also alphas the bar out same-frame.
		if _ticker_bar != null:
			_ticker_bar.visible = false
		return
	if _ticker_text != "" and _ticker_bar != null \
			and not _ticker_bar.visible:
		_ticker_bar.visible = true # resume after combat hold
	if _ticker_text == "" and not _news_queue.is_empty():
		_ticker_text = "🔴 " + str(_news_queue.pop_front()) + "   •••   "
		_ticker_lbl.text = _ticker_text
		_ticker_x = _ticker_bar.size.x # WS-C: chip width, not screen
		_ticker_bar.visible = true
	if _ticker_text != "":
		_ticker_x -= delta * 110.0
		_ticker_lbl.position.x = _ticker_x
		if _ticker_x < -_ticker_lbl.get_minimum_size().x - 40.0:
			_ticker_text = ""
			_ticker_bar.visible = false

# ------------------------------------------------------------- bubbles
func _build_bubbles() -> void:
	for i in range(6):
		var l := Label3D.new()
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.font_size = 42
		l.pixel_size = 0.0042 # PHASE2 (U15) was 0.006: bubbles overlapped/clipped
		l.width = 560.0
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.modulate = Color(1, 1, 1)
		l.outline_size = 10
		l.outline_modulate = Color(0, 0, 0, 0.75)
		l.visible = false
		add_child(l)
		_bubbles.append({"node": l, "t": 0.0, "follow": null})

func _say(node: Node3D, text: String, height := 2.1) -> void:
	# PHASE2 (U15): at most 2 bubbles on screen, never two on the
	# same person, staggered heights so lines cannot overlap.
	var active := 0
	for b in _bubbles:
		if float(b["t"]) > 0.0:
			active += 1
			if b.get("follow") == node:
				return
	if active >= 2:
		return
	for b in _bubbles:
		if float(b["t"]) <= 0.0:
			var l: Label3D = b["node"]
			l.text = "💬 " + text
			l.visible = true
			b["t"] = 3.2
			b["follow"] = node
			b["h"] = height + float(active) * 0.42
			return

func _bubbles_near(pos: Vector3, lines: Array) -> void:
	var peds := _nearby_peds(pos, 26.0)
	var i := 0
	for ped in peds:
		if i >= lines.size():
			break
		_say(ped, str(lines[i]))
		i += 1

func _nearby_peds(pos: Vector3, radius: float) -> Array:
	var out: Array = []
	if _d == null:
		return out
	var mgr: Node = _d.get("ped_mgr")
	if mgr == null:
		return out
	var pool = mgr.get("_pool") # RefCounted pool, not a Node
	if pool == null or not pool.has_method("get_all"):
		return out
	for ped in pool.call("get_all"):
		if ped is Node3D and bool(ped.get("is_active")):
			if (ped as Node3D).global_position.distance_to(pos) <= radius:
				out.append(ped)
	return out

func _update_bubbles(delta: float) -> void:
	for b in _bubbles:
		if float(b["t"]) > 0.0:
			b["t"] = float(b["t"]) - delta
			var follow = b["follow"]
			var l: Label3D = b["node"]
			if is_instance_valid(follow):
				l.global_position = (follow as Node3D).global_position \
					+ Vector3(0, float(b.get("h", 2.1)), 0)
			if float(b["t"]) <= 0.0:
				l.visible = false
	# Ambient chatter about you, coloured by reputation / wanted.
	_bubble_t -= delta
	if _bubble_t <= 0.0 and _hero:
		_bubble_t = _rng.randf_range(6.0, 11.0)
		var peds := _nearby_peds(_hero.global_position, 18.0)
		if not peds.is_empty():
			var ped: Node3D = peds[_rng.randi() % peds.size()]
			var rep := reputation()
			var lines: Array
			if int(_d.call("wanted")) >= 2:
				lines = ["That's the wanted driver!", "Don't look at him!",
					"Police are hunting that one."]
			elif rep >= 15:
				lines = ["Hey, it's our hero!", "He helped my cousin!",
					"Morning, hero!", "Moto City loves you!"]
			elif rep <= -15:
				lines = ["Watch out, it's the menace...",
					"He crashed near my shop!", "Keep your distance."]
			else:
				lines = ["Nice day, right?", "Heard about the boat to Umbra?",
					"The gangs watch the side streets.",
					"Try the desert highway at full speed!"]
			_say(ped, str(lines[_rng.randi() % lines.size()]))
			# Menace: peds hurry away. Hero: they stop and wave (bubble).
			if rep <= -15 and "target_pos" in ped:
				var away: Vector3 = ped.global_position \
					+ (ped.global_position - _hero.global_position).normalized() * 14.0
				ped.set("target_pos", away)
				ped.set("walk_speed", 2.6)

# ------------------------------------------------------------- calls
## P12 integration: a mission briefing/travel/return card owns the
## screen - the phone never rings (or toasts) over it.
func _mission_card_open() -> bool:
	if _d == null:
		return false
	var missions: Node = _d.get("missions")
	if missions == null or not is_instance_valid(missions):
		return false
	if missions.has_method("travel_card_open") \
			and bool(missions.call("travel_card_open")):
		return true
	return str(missions.get("_briefing_id")) != ""

## START JOB check (2026-12-15): the random-event card sits bottom-
## centre on layer 35, exactly over the START JOB button (layer 32)
## and the briefing buttons — at a giver the mission button was
## visible but untappable until the event was answered. Like calls,
## the event card now yields while mission UI owns that spot.
func _mission_ui_open() -> bool:
	if _mission_card_open():
		return true
	if _d == null:
		return false
	var missions: Node = _d.get("missions")
	if missions == null or not is_instance_valid(missions):
		return false
	var start_btn := missions.get("_start_btn") as Control
	return start_btn != null and start_btn.visible

func _start_call() -> void:
	if not _call.is_empty():
		return
	if _mission_card_open() or _combat_t > 0.0:
		_call_cd = maxf(_call_cd, 25.0) # ring later, not over card/fight
		return
	var names := GIVER_LINES.keys()
	var from_name := str(names[_rng.randi() % names.size()])
	_call = {"from": from_name, "line": str(GIVER_LINES[from_name]), "t": 18.0}
	_call_lbl.text = "📞 " + from_name + " is calling..."
	_call_banner.visible = true

func _update_call(delta: float) -> void:
	if _call.is_empty():
		return
	if _mission_card_open() or _combat_t > 0.0:
		_call_banner.visible = false # paused over card / in a fight
		return
	# PHASE2 (U01): held behind a higher-priority card by the HUD
	# arbiter (alpha 0) — pause the ring timer so the call is
	# queued, not silently dropped while invisible.
	if _call_banner.modulate.a < 0.05:
		return
	_call_banner.visible = true
	_call["t"] = float(_call["t"]) - delta
	if float(_call["t"]) <= 0.0:
		_message(str(_call["from"]), "Missed your call. " + str(_call["line"]))
		_call = {}
		_call_banner.visible = false

func answer_call() -> void:
	if _call.is_empty():
		return
	_message(str(_call["from"]), str(_call["line"]), false)
	_toast("📞 " + str(_call["from"]) + ": " + str(_call["line"]))
	add_reputation(1)
	_call = {}
	_call_banner.visible = false

func decline_call() -> void:
	if _call.is_empty():
		return
	_message(str(_call["from"]), "Call declined. " + str(_call["line"]), false)
	_call = {}
	_call_banner.visible = false

# ------------------------------------------------------------- phone UI
func _mat(color: Color) -> StandardMaterial3D:
	var key := color.to_html()
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.85
		_mats[key] = m
	return _mats[key]

func _style(bg: Color, radius := 14) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.corner_radius_top_left = radius
	s.corner_radius_top_right = radius
	s.corner_radius_bottom_left = radius
	s.corner_radius_bottom_right = radius
	s.content_margin_left = 12
	s.content_margin_right = 12
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s

func _big_btn(text: String, bg: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 54)
	b.add_theme_font_size_override("font_size", 20)
	b.add_theme_stylebox_override("normal", _style(bg, 12))
	b.add_theme_stylebox_override("pressed", _style(bg.lightened(0.25), 12))
	b.add_theme_color_override("font_color", Color.WHITE)
	return b

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 35
	add_child(_ui)
	# Phone button, right edge mid-height (thumb reach, clear of discs).
	_phone_btn = Button.new()
	_phone_btn.name = "LivingPhoneBtn"
	_phone_btn.text = "📱"
	_phone_btn.custom_minimum_size = Vector2(56, 56)
	_phone_btn.add_theme_font_size_override("font_size", 26)
	_phone_btn.add_theme_stylebox_override("normal",
		_style(Color(0.08, 0.10, 0.16, 0.72), 28))
	_phone_btn.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_phone_btn.position = Vector2(-68, -104)
	_phone_btn.pressed.connect(func() -> void: toggle_phone())
	_ui.add_child(_phone_btn)
	# Breaking-news ticker (WS-C): was a full-width 38 px red
	# strip across the whole screen; now a small translucent
	# bottom-centre chip (560x26, clipped scroll), clear of the
	# health bar, joystick and drive discs. Transient only.
	var ticker_style := _style(Color(0.30, 0.04, 0.04, 0.78), 13)
	ticker_style.border_color = Color(1.0, 0.40, 0.35, 0.45)
	ticker_style.set_border_width_all(1)
	ticker_style.content_margin_left = 12
	ticker_style.content_margin_right = 12
	ticker_style.content_margin_top = 2
	ticker_style.content_margin_bottom = 2
	_ticker_bar = PanelContainer.new()
	_ticker_bar.name = "NewsTicker"
	_ticker_bar.add_theme_stylebox_override("panel", ticker_style)
	_ticker_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_ticker_bar.offset_left = -210
	_ticker_bar.offset_right = 210
	_ticker_bar.offset_top = -32
	_ticker_bar.offset_bottom = -8
	_ticker_bar.clip_contents = true
	_ticker_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ticker_bar.visible = false
	_ticker_lbl = Label.new()
	_ticker_lbl.add_theme_font_size_override("font_size", 13)
	_ticker_lbl.add_theme_color_override("font_color", Color.WHITE)
	_ticker_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_ticker_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	_ticker_lbl.clip_text = false
	_ticker_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ticker_bar.add_child(_ticker_lbl)
	_ui.add_child(_ticker_bar)
	# Toast (messages / lore): WS-A small transient line; the
	# ProfessionalHUD arbiter slots it in the top banner queue
	# (named so it can find it), defaults here are already small.
	_toast_lbl = Label.new()
	_toast_lbl.name = "LivingToast"
	_toast_lbl.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast_lbl.position = Vector2(-226, 84)
	_toast_lbl.size = Vector2(452, 26)
	_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	_toast_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_toast_lbl.add_theme_font_size_override("font_size", 14)
	_toast_lbl.add_theme_color_override("font_color", Color(1, 0.95, 0.75))
	_toast_lbl.add_theme_color_override("font_shadow_color", Color.BLACK)
	_toast_lbl.add_theme_constant_override("shadow_offset_x", 2)
	_toast_lbl.add_theme_constant_override("shadow_offset_y", 2)
	_toast_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_lbl.visible = false
	_ui.add_child(_toast_lbl)
	# Incoming call banner (WS-A: compact, arbiter-slotted).
	_call_banner = PanelContainer.new()
	_call_banner.name = "LivingCallBanner"
	_call_banner.add_theme_stylebox_override("panel",
		_style(Color(0.07, 0.16, 0.10, 0.92), 16))
	_call_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_call_banner.position = Vector2(-190, 130)
	_call_banner.size = Vector2(380, 92)
	_call_banner.visible = false
	var cv := VBoxContainer.new()
	_call_lbl = Label.new()
	_call_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_call_lbl.add_theme_font_size_override("font_size", 16)
	_call_lbl.add_theme_color_override("font_color", Color.WHITE)
	cv.add_child(_call_lbl)
	var ch := HBoxContainer.new()
	var ans := _big_btn("📞 ANSWER", Color(0.10, 0.55, 0.22))
	ans.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ans.pressed.connect(answer_call)
	var dec := _big_btn("✕ DECLINE", Color(0.65, 0.15, 0.15))
	dec.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dec.pressed.connect(decline_call)
	ch.add_child(ans)
	ch.add_child(dec)
	cv.add_child(ch)
	_call_banner.add_child(cv)
	_ui.add_child(_call_banner)
	# Random-event choice card (WS-A: compact; arbiter places it
	# as the single bottom-centre CTA, clear of START JOB/JOBS).
	_event_card = PanelContainer.new()
	_event_card.name = "LivingEventCard"
	_event_card.add_theme_stylebox_override("panel",
		_style(Color(0.10, 0.10, 0.18, 0.92), 16))
	_event_card.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_event_card.position = Vector2(-220, -176)
	_event_card.size = Vector2(440, 104)
	_event_card.visible = false
	var ev := VBoxContainer.new()
	_event_lbl = Label.new()
	_event_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_event_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_event_lbl.add_theme_font_size_override("font_size", 16)
	_event_lbl.add_theme_color_override("font_color", Color.WHITE)
	ev.add_child(_event_lbl)
	var eh := HBoxContainer.new()
	_event_btn_a = _big_btn("HELP", Color(0.10, 0.55, 0.22))
	_event_btn_a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_event_btn_a.pressed.connect(func() -> void: _event_choice(true))
	_event_btn_b = _big_btn("IGNORE", Color(0.35, 0.35, 0.40))
	_event_btn_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_event_btn_b.pressed.connect(func() -> void: _event_choice(false))
	eh.add_child(_event_btn_a)
	eh.add_child(_event_btn_b)
	ev.add_child(eh)
	_event_card.add_child(ev)
	_ui.add_child(_event_card)
	# Context action button (ride horse / dive / crate / dismount).
	_action_btn = _big_btn("", Color(0.85, 0.45, 0.05, 0.95))
	_action_btn.name = "LivingActionBtn"
	_action_btn.custom_minimum_size = Vector2(190, 52)
	_action_btn.add_theme_font_size_override("font_size", 17)
	_action_btn.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_action_btn.position = Vector2(-206, 30)
	_action_btn.visible = false
	_action_btn.pressed.connect(_on_action_pressed)
	_ui.add_child(_action_btn)
	# Selfie flash.
	_flash = ColorRect.new()
	_flash.color = Color(1, 1, 1, 0)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_flash)
	_build_phone_panel()

func _update_phone_btn() -> void:
	_phone_btn.text = "📱" + ((" " + str(_unread)) if _unread > 0 else "")

func toggle_phone(tab := "") -> void:
	if tab != "":
		_phone_tab = tab
	_phone_open = not _phone_open
	_phone_panel.visible = _phone_open
	if _phone_open:
		_unread = 0
		_update_phone_btn()
		_refresh_phone()

func open_phone(tab := "msgs") -> void:
	_phone_tab = tab
	if not _phone_open:
		toggle_phone()
	else:
		_refresh_phone()

func _build_phone_panel() -> void:
	_phone_panel = PanelContainer.new()
	_phone_panel.add_theme_stylebox_override("panel",
		_style(Color(0.05, 0.06, 0.10, 0.97), 26))
	_phone_panel.anchor_left = 1.0
	_phone_panel.anchor_right = 1.0
	_phone_panel.anchor_top = 0.5
	_phone_panel.anchor_bottom = 0.5
	_phone_panel.offset_left = -360
	_phone_panel.offset_right = -24
	_phone_panel.offset_top = -300
	_phone_panel.offset_bottom = 300
	_phone_panel.visible = false
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	var title := Label.new()
	title.text = "📱  MOTO PHONE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color.WHITE)
	v.add_child(title)
	var tabs := HBoxContainer.new()
	for t in [["msgs", "💬"], ["feed", "📰"], ["cam", "📸"],
			["records", "🏆"], ["map", "🗺"]]:
		var b := _big_btn(str(t[1]), Color(0.16, 0.20, 0.32))
		b.custom_minimum_size = Vector2(56, 52)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var tab_name := str(t[0])
		b.pressed.connect(func() -> void:
			if tab_name == "map":
				_open_map()
			else:
				_phone_tab = tab_name
				_refresh_phone())
		tabs.add_child(b)
	v.add_child(tabs)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_phone_body = VBoxContainer.new()
	_phone_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_phone_body.add_theme_constant_override("separation", 8)
	scroll.add_child(_phone_body)
	v.add_child(scroll)
	var close := _big_btn("✕ CLOSE", Color(0.35, 0.35, 0.40))
	close.pressed.connect(func() -> void: toggle_phone())
	v.add_child(close)
	_phone_panel.add_child(v)
	_ui.add_child(_phone_panel)

func _open_map() -> void:
	if _phone_open:
		toggle_phone()
	if _d == null:
		return
	var missions: Node = _d.get("missions")
	var map_system: Node = missions.get("map_system") if missions else null
	if map_system and map_system.has_method("toggle_map"):
		map_system.call("toggle_map")

func _phone_line(text: String, size := 18, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(292, 0)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

func _refresh_phone() -> void:
	if _phone_body == null:
		return
	for c in _phone_body.get_children():
		c.queue_free()
	# Fit phone height to viewport (portrait + landscape).
	var vh := get_viewport().get_visible_rect().size.y
	var ph := clampf(vh * 0.92, 380.0, 640.0)
	_phone_panel.offset_left = -360
	_phone_panel.offset_right = -24
	_phone_panel.offset_top = -ph * 0.5
	_phone_panel.offset_bottom = ph * 0.5
	match _phone_tab:
		"msgs":
			_phone_body.add_child(_phone_line("💬 Messages", 21,
				Color(0.55, 0.85, 1)))
			if _messages.is_empty():
				_phone_body.add_child(_phone_line("No messages yet."))
			for m in _messages:
				_phone_body.add_child(_phone_line(
					str(m["from"]) + "\n" + str(m["text"]), 17,
					Color(0.9, 0.95, 1)))
		"feed":
			_phone_body.add_child(_phone_line("📰 City Feed — you are famous",
				21, Color(1, 0.85, 0.4)))
			_phone_body.add_child(_phone_line(
				"⭐ " + _district_now + ": " + reputation_title() +
				" (" + str(reputation()) + ")  •  shop prices x%.2f"
				% price_multiplier(), 17, Color(0.8, 1, 0.8)))
			for f in _feed:
				_phone_body.add_child(_phone_line("• " + str(f), 16))
		"cam":
			_phone_body.add_child(_phone_line("📸 Selfie camera", 21,
				Color(1, 0.7, 0.85)))
			if _selfie_tex:
				var pic := TextureRect.new()
				pic.texture = _selfie_tex
				pic.custom_minimum_size = Vector2(292, 200)
				pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
				_phone_body.add_child(pic)
			var shot := _big_btn("📸 TAKE SELFIE", Color(0.75, 0.25, 0.45))
			shot.pressed.connect(take_selfie)
			_phone_body.add_child(shot)
			_phone_body.add_child(_phone_line(
				"Photos taken: " + str(int(_records["photos"])), 16))
		"records":
			_phone_body.add_child(_phone_line("🏆 Records", 21,
				Color(1, 0.85, 0.4)))
			_phone_body.add_child(_phone_line(
				"Longest chase: %ds\nHighest jump: %.1f m\nFastest: %d km/h\nPeople helped: %d\nUmbra secrets: %d / %d"
				% [int(float(_records["longest_chase_s"])),
				float(_records["highest_jump_m"]),
				int(float(_records["fastest_kmh"])),
				int(_records["events_helped"]),
				_lore_found.size(), LORE.size()], 18))
			_phone_body.add_child(_phone_line("📅 Daily challenges", 21,
				Color(0.55, 0.85, 1)))
			for c in _daily:
				var mark := "✅" if bool(c["done"]) else "⬜"
				_phone_body.add_child(_phone_line(
					"%s %s  (%d/%d)" % [mark, str(c["label"]),
					int(float(c["progress"])), int(float(c["target"]))], 17))
			_phone_body.add_child(_phone_line("⭐ Reputation", 21,
				Color(0.8, 1, 0.8)))
			for dist in DISTRICTS:
				_phone_body.add_child(_phone_line(
					"%s: %s (%d)" % [dist, reputation_title(dist),
					reputation(dist)], 16))

func take_selfie() -> void:
	_flash.color = Color(1, 1, 1, 0.9)
	var tw := create_tween()
	tw.tween_property(_flash, "color:a", 0.0, 0.45)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png("user://motorunner_selfie.png")
		_selfie_tex = ImageTexture.create_from_image(img)
	_records["photos"] = int(_records["photos"]) + 1
	_daily_add("photo", 1.0)
	_feed_add("You posted a selfie in " + _district_now + ". Likes incoming!")
	_message("Danny Cole", "Nice selfie! The city loves it.", false)
	_save_cfg()
	if _phone_open:
		_refresh_phone()

# ------------------------------------------------------------- builders
func _box(parent: Node3D, size: Vector3, pos: Vector3, color: Color,
		rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = _mat(color)
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi

func _ball(parent: Node3D, r: float, pos: Vector3, color: Color,
		scale_v := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = r
	mesh.height = r * 2.0
	mesh.radial_segments = 12
	mesh.rings = 8
	mesh.material = _mat(color)
	mi.mesh = mesh
	mi.position = pos
	mi.scale = scale_v
	parent.add_child(mi)
	return mi

func _capsule(parent: Node3D, r: float, h: float, pos: Vector3,
		color: Color, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CapsuleMesh.new()
	mesh.radius = r
	mesh.height = h
	mesh.radial_segments = 10
	mesh.material = _mat(color)
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi

## Phase 2 WS-C: event people are real bodies (was the last capsule-
## man path). Kind rotates by call so driver/robbers/racer differ;
## outfit colours dress the body by material-name keys; talk loop.
var _person_seq: int = 0
# PROF18 WS-D: event people kept ONE idle clip forever (prof17
# widened the choice per spawn but never rotated it), so a driver/
# robber standing through an event froze into one gesture. Track
# spawned persons and rotate through the same existing licensed
# repertoire every 4-7 s at a personal rate. Few persons, cheap.
var _persons: Array = [] # [node, graph, seq, next_msec, idx]
const _PERSON_IDLES := ["wsb/Idle_Talking_Loop", "wsd/Gesture_Yes",
	"wsd/Idle_FoldArms_Loop", "wsd/Wave_Mocap",
	"wsd/Idle_TalkingPhone_Loop", "wsd/Idle_Rail_Loop",
	"wsd/Gesture_No", "wsd/Idle_Neutral_Loop"]

func _cycle_persons() -> void:
	if _persons.is_empty():
		return
	var now := Time.get_ticks_msec()
	for i in range(_persons.size() - 1, -1, -1):
		var e: Array = _persons[i]
		if not is_instance_valid(e[0]) or e[1] == null:
			_persons.remove_at(i)
			continue
		if now >= int(e[3]):
			e[4] = (int(e[4]) + 1 + int(e[2]) % 3) % _PERSON_IDLES.size()
			e[3] = now + 4000 + (int(e[2]) * 733) % 3000
			e[1].set_action_loop(_PERSON_IDLES[int(e[4])], 0.9,
				0.84 + 0.04 * float(int(e[2]) % 5))
func _person(shirt: Color, pants: Color, skin := Color(0.72, 0.52, 0.38),
		kind: String = "") -> Node3D:
	_person_seq += 1
	if kind == "":
		# PROF19 WS-D: licensed Mixamo people join the event
		# rotation (boss/louise authored clothes; dress() is a
		# no-op on them by design, shirt colour ignored).
		# Phase 2 people join the event rotation, interleaved.
		kind = ["mix_joe", "emma", "mix_sophie", "gang",
			"mix_pete", "laura", "mix_james", "mix_louise",
			"mix_boss"][_person_seq % 9]
	var n := Node3D.new()
	var built: Dictionary = _Bodies.build(kind, n)
	if built.is_empty():
		return n
	n.add_child(built["node"])
	var skin_mul := Color(minf(skin.r * 1.5, 1.3), minf(skin.g * 1.5, 1.25),
		minf(skin.b * 1.5, 1.2))
	# PROF17 WS-D mute saturated event shirts (bright blue/
	# purple callers) toward warm grey at the source.
	var shirt_muted := shirt.lerp(Color(0.40, 0.38, 0.36), 0.55) # PROF17 v2
	_Bodies.dress(built["node"], shirt_muted, pants, skin_mul,
		Color(0.22, 0.15, 0.10))
	built["graph"].set_locomotion(Vector2.ZERO)
	# PROF17 WS-D wider idle repertoire + personal rate by
	# spawn sequence (existing licensed clips).
	built["graph"].set_action_loop(["wsb/Idle_Talking_Loop",
			"wsd/Gesture_Yes", "wsd/Idle_FoldArms_Loop",
			"wsd/Wave_Mocap", "wsd/Idle_TalkingPhone_Loop",
			"wsd/Idle_Rail_Loop", "wsd/Gesture_No",
			"wsd/Idle_Neutral_Loop"][_person_seq % 8], 0.9,
		0.84 + 0.04 * float(_person_seq % 5))
	n.set_meta("body_graph", built["graph"])
	_persons.append([n, built["graph"], _person_seq,
		Time.get_ticks_msec() + 3500 + (_person_seq * 733) % 3000,
		_person_seq % 8]) # PROF18 WS-D idle cycling
	return n

func _marker(parent: Node3D, text: String, color: Color) -> Array:
	var beam := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.35
	cyl.bottom_radius = 0.55
	cyl.height = 26.0
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, 0.35)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cyl.material = m
	beam.mesh = cyl
	beam.position = Vector3(0, 13, 0)
	parent.add_child(beam)
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.font_size = 64
	l.pixel_size = 0.008
	l.modulate = color
	l.outline_size = 12
	l.outline_modulate = Color(0, 0, 0, 0.8)
	l.position = Vector3(0, 3.4, 0)
	parent.add_child(l)
	return [beam, l]

func _ground_y(pos: Vector3, fallback: float) -> float:
	var space := get_world_3d().direct_space_state
	if space == null:
		return fallback
	var q := PhysicsRayQueryParameters3D.create(
		pos + Vector3(0, 30, 0), pos + Vector3(0, -30, 0))
	var hit := space.intersect_ray(q)
	if hit.has("position"):
		return (hit["position"] as Vector3).y
	return fallback

# ------------------------------------------------------------- events
const EVENT_KINDS := ["broken_car", "bank_robbery", "street_race", "drowning"]

func force_event(kind: String) -> bool:
	if not _event.is_empty() or _hero == null:
		return false
	_spawn_event(kind)
	return true

func _spawn_event(kind: String) -> void:
	var base: Vector3 = _hero.global_position
	var fwd := Vector3(0, 0, -1)
	if _d:
		fwd = _d.call("hero_forward")
	var side := Vector3(-fwd.z, 0, fwd.x)
	var pos := base + fwd * 26.0 + side * _rng.randf_range(-8.0, 8.0)
	if kind == "drowning":
		# In the sea north of the coast, or nearest water edge.
		pos = Vector3(base.x + 12.0, -0.4, minf(base.z - 60.0, -1010.0))
	pos.y = _ground_y(pos, base.y) if kind != "drowning" else -0.4
	var node := Node3D.new()
	node.position = pos
	add_child(node)
	_event = {"kind": kind, "pos": pos, "node": node, "t": 75.0,
		"stage": "choice", "title": ""}
	var title := ""
	var btn_a := "HELP"
	match kind:
		"broken_car":
			title = "🚗 A driver's car broke down! Help fix it?"
			_build_broken_car(node)
		"bank_robbery":
			title = "🏦 Bank robbery! Intervene or walk away?"
			btn_a = "INTERVENE"
			_build_robbery(node)
		"street_race":
			title = "🏁 Street racer challenges you! Race to the ring?"
			btn_a = "RACE!"
			_build_racer(node)
		"drowning":
			title = "🆘 Someone is drowning! Swim out and rescue?"
			btn_a = "RESCUE"
			_build_swimmer(node)
	_event["title"] = title
	_event_lbl.text = title
	_event_btn_a.text = btn_a
	_event_btn_b.text = "IGNORE"
	_event_card.visible = true
	_news("Something is happening in " + district_at(pos) + ": " + title)
	event_started.emit(kind, pos)

func _build_broken_car(node: Node3D) -> void:
	var car := Node3D.new()
	_box(car, Vector3(1.8, 0.55, 4.2), Vector3(0, 0.55, 0), Color(0.75, 0.2, 0.2))
	_box(car, Vector3(1.6, 0.5, 2.0), Vector3(0, 1.05, 0.2), Color(0.15, 0.18, 0.25))
	_box(car, Vector3(1.7, 0.08, 1.1), Vector3(0, 1.05, -1.9),
		Color(0.75, 0.2, 0.2), Vector3(-0.9, 0, 0)) # open hood
	for wx in [-0.85, 0.85]:
		for wz in [-1.4, 1.4]:
			var wheel := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.34
			cyl.bottom_radius = 0.34
			cyl.height = 0.24
			cyl.material = _mat(Color(0.05, 0.05, 0.05))
			wheel.mesh = cyl
			wheel.position = Vector3(wx, 0.34, wz)
			wheel.rotation.z = PI / 2.0
			car.add_child(wheel)
	node.add_child(car)
	var smoke := CPUParticles3D.new()
	smoke.amount = 14
	smoke.lifetime = 1.6
	smoke.direction = Vector3(0, 1, 0)
	smoke.spread = 18.0
	smoke.initial_velocity_min = 0.8
	smoke.initial_velocity_max = 1.4
	smoke.scale_amount_min = 0.18
	smoke.scale_amount_max = 0.4
	smoke.color = Color(0.35, 0.35, 0.35, 0.7)
	smoke.position = Vector3(0, 0.95, -1.7)
	node.add_child(smoke)
	var driver := _person(Color(0.34, 0.42, 0.50), Color(0.2, 0.2, 0.25)) # PROF16 WS-D was bright blue
	driver.position = Vector3(1.6, 0, -1.2)
	driver.rotation.y = -PI / 2.0
	node.add_child(driver)
	_event["actor"] = driver
	_marker(node, "🚗 HELP?", Color(1, 0.8, 0.2))
	_say(driver, "My car died! Please help!", 2.2)

func _build_robbery(node: Node3D) -> void:
	_box(node, Vector3(10, 4.5, 1.2), Vector3(0, 2.25, -4), Color(0.75, 0.72, 0.65))
	_box(node, Vector3(10, 0.7, 1.4), Vector3(0, 4.8, -4), Color(0.15, 0.35, 0.2))
	var sign := Label3D.new()
	sign.text = "🏦 BANK"
	sign.font_size = 96
	sign.pixel_size = 0.01
	sign.modulate = Color(0.1, 0.3, 0.15)
	sign.position = Vector3(0, 4.8, -3.2)
	node.add_child(sign)
	_event["actors"] = []
	for i in range(3):
		var robber := _person(Color(0.08, 0.08, 0.1), Color(0.08, 0.08, 0.1),
			Color(0.72, 0.52, 0.38), "gang")
		robber.position = Vector3(-2.0 + i * 2.0, 0, -2.2)
		_ball(robber, 0.16, Vector3(0, 1.56, -0.02), Color(0.05, 0.05, 0.05),
			Vector3(1, 1, 0.7)) # mask
		_box(robber, Vector3(0.45, 0.55, 0.3), Vector3(0.45, 0.75, 0),
			Color(0.25, 0.45, 0.25)) # money bag
		node.add_child(robber)
		(_event["actors"] as Array).append(robber)
	_marker(node, "🏦 ROBBERY!", Color(1, 0.25, 0.25))

func _build_racer(node: Node3D) -> void:
	var car := Node3D.new()
	_box(car, Vector3(1.9, 0.45, 4.6), Vector3(0, 0.45, 0), Color(0.95, 0.75, 0.1))
	_box(car, Vector3(1.6, 0.42, 2.0), Vector3(0, 0.85, 0.3), Color(0.1, 0.1, 0.14))
	_box(car, Vector3(1.9, 0.1, 0.5), Vector3(0, 0.95, 2.2), Color(0.1, 0.1, 0.1))
	for wx in [-0.9, 0.9]:
		for wz in [-1.5, 1.5]:
			_ball(car, 0.36, Vector3(wx, 0.36, wz), Color(0.05, 0.05, 0.05))
	node.add_child(car)
	var driver := _person(Color(0.9, 0.6, 0.1), Color(0.15, 0.15, 0.2))
	driver.position = Vector3(1.7, 0, 0)
	node.add_child(driver)
	_event["actor"] = driver
	_marker(node, "🏁 RACE?", Color(1, 0.85, 0.1))
	_say(driver, "Think you're fast? Prove it!", 2.2)

func _build_swimmer(node: Node3D) -> void:
	# Phase 2 WS-C: real body treading water (Swim_Idle_Loop).
	var swimmer := _person(Color(0.85, 0.30, 0.35), Color(0.15, 0.25, 0.45),
		Color(0.80, 0.58, 0.44), "laura")
	swimmer.position = Vector3(0, -0.85, 0)
	var graph = swimmer.get_meta("body_graph")
	if graph:
		graph.set_action_loop("wsb/Swim_Idle_Loop", 0.95)
	node.add_child(swimmer)
	_event["actor"] = swimmer
	_marker(node, "🆘 HELP!", Color(0.3, 0.8, 1))
	_say(swimmer, "Help! I can't swim!", 1.2)

func _event_choice(helped: bool) -> void:
	if _event.is_empty() or str(_event.get("stage", "")) != "choice":
		return
	_event_card.visible = false
	var kind := str(_event["kind"])
	if not helped:
		_resolve_event(false, "You walked away.")
		if kind == "bank_robbery":
			_news("Robbers escaped with the bank's money. No hero stepped up.")
			add_reputation(-4, "You let the robbers escape")
		elif kind == "drowning":
			add_reputation(-4, "You ignored a drowning swimmer")
		return
	match kind:
		"broken_car":
			_event["stage"] = "goto"
			_toast("🚗 Go to the broken car and fix it!")
		"bank_robbery":
			_event["stage"] = "goto"
			_toast("🏦 Get close to the robbers to stop them!")
		"drowning":
			_event["stage"] = "goto"
			_toast("🆘 Swim to the swimmer!")
		"street_race":
			# Checkpoint ring 350 m ahead; beat 45 s.
			var fwd: Vector3 = _d.call("hero_forward")
			var target: Vector3 = _hero.global_position + fwd * 350.0
			target.y = _ground_y(target, _hero.global_position.y) + 1.5
			var ring := Node3D.new()
			ring.position = target
			add_child(ring)
			var torus := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 3.2
			tm.outer_radius = 3.8
			tm.material = _mat(Color(1, 0.85, 0.1))
			torus.mesh = tm
			ring.add_child(torus)
			_marker(ring, "🏁 FINISH", Color(1, 0.85, 0.1))
			_event["ring"] = ring
			_event["target"] = target
			_event["race_t"] = 0.0
			_event["stage"] = "race"
			_toast("🏁 GO! Reach the gold ring in 45s!")

func _resolve_event(helped: bool, msg: String) -> void:
	if _event.is_empty():
		return
	var kind := str(_event["kind"])
	if is_instance_valid(_event.get("node")):
		(_event["node"] as Node).queue_free()
	if is_instance_valid(_event.get("ring")):
		(_event["ring"] as Node).queue_free()
	_event = {}
	_event_card.visible = false
	_events_done += 1
	_event_cd = _rng.randf_range(80.0, 140.0)
	if msg != "":
		_toast(msg)
		if _d:
			_d.call("feedback", msg)
	event_resolved.emit(kind, helped)

func _event_helped(cash: int, rep: int, news: String, msg: String) -> void:
	if _d:
		_d.call("add_cash", cash, "Event")
	add_reputation(rep, msg)
	_news(news)
	_records["events_helped"] = int(_records["events_helped"]) + 1
	_daily_add("help", 1.0)
	_save_cfg()
	_resolve_event(true, msg + " +" + str(cash) + " CR")

func _update_events(delta: float, pos: Vector3) -> void:
	# Event card yields to START JOB / briefing / travel cards.
	if _event_card:
		_event_card.visible = not _event.is_empty() \
			and str(_event.get("stage", "")) == "choice" \
			and not _mission_ui_open()
	if _event.is_empty():
		_event_cd -= delta
		if _event_cd <= 0.0 and int(_d.call("wanted")) == 0:
			_spawn_event(str(EVENT_KINDS[_rng.randi() % EVENT_KINDS.size()]))
		return
	# PHASE2 (U01): choice card held by the arbiter (alpha 0,
	# e.g. behind a call / while driving / in an interior) pauses
	# its expiry timer; goto/race stages keep running.
	if str(_event.get("stage", "")) == "choice" \
			and _event_card != null and _event_card.modulate.a < 0.05:
		return
	_event["t"] = float(_event["t"]) - delta
	var kind := str(_event["kind"])
	var epos: Vector3 = _event["pos"]
	# Animate actors a little.
	if kind == "drowning" and is_instance_valid(_event.get("actor")):
		var a := _event["actor"] as Node3D
		a.position.y = sin(_time * 3.0) * 0.16
		a.rotation.z = sin(_time * 2.2) * 0.25
	if float(_event["t"]) <= 0.0:
		_resolve_event(false, "The moment passed.")
		return
	match str(_event["stage"]):
		"goto":
			if pos.distance_to(epos) < 4.5:
				match kind:
					"broken_car":
						_event_helped(120, 8,
							"Kind driver fixes stranger's car in " + _district_now,
							"🚗 Car fixed! The driver thanks you.")
					"bank_robbery":
						_event_helped(400, 14,
							"BREAKING: lone hero stops bank robbery in " +
							_district_now + "!",
							"🏦 Robbers fled! The bank rewards you.")
					"drowning":
						_event_helped(200, 12,
							"Hero rescues drowning swimmer off the coast!",
							"🆘 Rescued! You saved a life.")
		"race":
			_event["race_t"] = float(_event["race_t"]) + delta
			var target: Vector3 = _event["target"]
			if Vector2(pos.x - target.x, pos.z - target.z).length() < 7.0:
				var t := float(_event["race_t"])
				if t <= 45.0:
					_event_helped(300, 6,
						"Street racer beaten in " + _district_now +
						" — new king of the road!",
						"🏁 You won the race in %ds!" % int(t))
				else:
					_resolve_event(false, "🏁 Too slow — the racer wins.")
			elif float(_event["race_t"]) > 60.0:
				_resolve_event(false, "🏁 Race lost.")

# ------------------------------------------------------------- animals
func _build_animal(kind: String, coat: Color) -> Dictionary:
	var n := Node3D.new()
	var s := 1.0 if kind == "dog" else 0.62
	var body := _capsule(n, 0.20 * s, 0.72 * s, Vector3(0, 0.48 * s, 0),
		coat, Vector3(PI / 2.0, 0, 0))
	var head := Node3D.new()
	head.position = Vector3(0, 0.66 * s, -0.42 * s)
	n.add_child(head)
	_ball(head, 0.17 * s, Vector3.ZERO, coat)
	_box(head, Vector3(0.16, 0.13, 0.22) * s, Vector3(0, -0.05 * s, -0.18 * s),
		coat.lightened(0.25)) # snout
	_ball(head, 0.045 * s, Vector3(0, -0.02 * s, -0.30 * s), Color(0.08, 0.06, 0.06))
	for ex in [-0.11, 0.11]:
		_box(head, Vector3(0.09, 0.20, 0.04) * s,
			Vector3(ex * s, 0.18 * s, 0.02), coat.darkened(0.25),
			Vector3(0, 0, -ex * 1.6)) # ears
	var tail := _capsule(n, 0.045 * s, 0.42 * s, Vector3(0, 0.62 * s, 0.42 * s),
		coat.darkened(0.15), Vector3(0.9, 0, 0))
	var legs: Array = []
	for lx in [-0.13, 0.13]:
		for lz in [-0.24, 0.24]:
			var leg := _capsule(n, 0.055 * s, 0.42 * s,
				Vector3(lx * s, 0.22 * s, lz * s), coat.darkened(0.1))
			legs.append(leg)
	n.visible = false
	add_child(n)
	return {"node": n, "kind": kind, "target": Vector3.ZERO, "t": 0.0,
		"phase": _rng.randf() * 6.0, "legs": legs, "tail": tail,
		"head": head, "body": body, "active": false, "speed": 0.0}

func _build_animals() -> void:
	var coats := [Color(0.55, 0.38, 0.22), Color(0.85, 0.80, 0.72),
		Color(0.25, 0.22, 0.20), Color(0.75, 0.55, 0.30),
		Color(0.45, 0.45, 0.48), Color(0.90, 0.60, 0.25)]
	for i in range(6):
		_animals.append(_build_animal("dog" if i % 2 == 0 else "cat",
			coats[i]))

func _update_animals(delta: float, pos: Vector3) -> void:
	for a in _animals:
		var n := a["node"] as Node3D
		if not bool(a["active"]):
			# Respawn on a sidewalk ring around the player.
			if _rng.randf() < delta * 0.25:
				var ang := _rng.randf() * TAU
				var p := pos + Vector3(cos(ang), 0, sin(ang)) \
					* _rng.randf_range(24.0, 40.0)
				p.y = _ground_y(p, pos.y)
				if absf(p.y - pos.y) < 3.0:
					n.global_position = p
					a["target"] = p
					a["active"] = true
					n.visible = true
			continue
		var dist := n.global_position.distance_to(pos)
		if dist > 75.0:
			a["active"] = false
			n.visible = false
			continue
		a["t"] = float(a["t"]) - delta
		var target: Vector3 = a["target"]
		var to := target - n.global_position
		to.y = 0
		if to.length() < 1.2 or float(a["t"]) <= 0.0:
			a["t"] = _rng.randf_range(4.0, 9.0)
			var ang2 := _rng.randf() * TAU
			var np := n.global_position + Vector3(cos(ang2), 0, sin(ang2)) \
				* _rng.randf_range(6.0, 16.0)
			np.y = _ground_y(np, n.global_position.y)
			a["target"] = np
			# Dogs bark at heroes / menaces; cats ignore everyone.
			if str(a["kind"]) == "dog" and dist < 9.0 \
					and _rng.randf() < 0.5:
				_say(n, "Woof! 🐶" if reputation() >= 0 else "Grr! 🐶", 1.0)
			continue
		var speed := 1.5 if str(a["kind"]) == "dog" else 1.1
		if dist < 3.0:
			speed = 2.6 # shy: trot away from feet
			to = n.global_position - pos
			to.y = 0
		var dir := to.normalized()
		n.global_position += dir * speed * delta
		n.global_position.y = _ground_y(n.global_position,
			n.global_position.y)
		n.rotation.y = lerp_angle(n.rotation.y, atan2(-dir.x, -dir.z),
			clampf(delta * 6.0, 0, 1))
		a["phase"] = float(a["phase"]) + delta * speed * 7.0
		var ph := float(a["phase"])
		var legs: Array = a["legs"]
		for i in range(legs.size()):
			(legs[i] as Node3D).rotation.x = sin(ph + (PI if i % 2 else 0.0)) * 0.55
		(a["tail"] as Node3D).rotation.z = sin(ph * 1.4) * 0.45
		(a["head"] as Node3D).position.y = (0.66 if str(a["kind"]) == "dog"
			else 0.41) + sin(ph * 2.0) * 0.02

# ------------------------------------------------------------- horse
func _build_horse() -> void:
	var n := Node3D.new()
	var coat := Color(0.42, 0.26, 0.15)
	var dark := Color(0.16, 0.10, 0.06)
	_capsule(n, 0.42, 1.9, Vector3(0, 1.35, 0), coat, Vector3(PI / 2.0, 0, 0))
	var neck := _capsule(n, 0.26, 1.0, Vector3(0, 1.85, -0.95), coat,
		Vector3(0.7, 0, 0))
	_box(n, Vector3(0.34, 0.42, 0.85), Vector3(0, 2.25, -1.45), coat,
		Vector3(0.5, 0, 0)) # head
	_box(n, Vector3(0.16, 0.5, 0.9), Vector3(0, 2.15, -0.85), dark,
		Vector3(0.7, 0, 0)) # mane
	for ex in [-0.13, 0.13]:
		_box(n, Vector3(0.09, 0.3, 0.06), Vector3(ex, 2.62, -1.25), coat,
			Vector3(-0.3, 0, -ex))
	_capsule(n, 0.10, 1.0, Vector3(0, 1.25, 1.05), dark, Vector3(-0.35, 0, 0))
	_box(n, Vector3(0.85, 0.16, 0.95), Vector3(0, 1.82, -0.05),
		Color(0.55, 0.12, 0.12)) # saddle blanket
	_box(n, Vector3(0.6, 0.18, 0.7), Vector3(0, 1.95, -0.05),
		Color(0.35, 0.20, 0.10)) # saddle
	var legs: Array = []
	for lx in [-0.26, 0.26]:
		for lz in [-0.72, 0.72]:
			var leg := Node3D.new()
			leg.position = Vector3(lx, 1.15, lz)
			n.add_child(leg)
			_capsule(leg, 0.11, 1.15, Vector3(0, -0.55, 0), coat)
			_box(leg, Vector3(0.2, 0.12, 0.26), Vector3(0, -1.1, -0.03), dark)
			legs.append(leg)
	n.position = HORSE_HOME
	n.rotation.y = 0.6
	add_child(n)
	var mk := _marker(n, "🐴 HORSE", Color(0.95, 0.75, 0.4))
	_horse = {"node": n, "legs": legs, "phase": 0.0, "neck": neck,
		"marker": mk}

func _update_horse(delta: float, pos: Vector3) -> void:
	var n := _horse["node"] as Node3D
	if _mounted:
		var input_v := Vector2.ZERO
		if "touch_move_input" in _hero:
			input_v = _hero.get("touch_move_input")
		var yaw := 0.0
		if "_cam_yaw" in _hero:
			yaw = float(_hero.get("_cam_yaw"))
		var wish := Basis(Vector3.UP, yaw) * Vector3(input_v.x, 0, input_v.y)
		var target_speed := clampf(wish.length(), 0.0, 1.0) * 13.5
		_horse_speed = move_toward(_horse_speed, target_speed, delta * 9.0)
		if wish.length() > 0.12:
			var dir := wish.normalized()
			n.rotation.y = lerp_angle(n.rotation.y, atan2(-dir.x, -dir.z),
				clampf(delta * 3.2, 0, 1))
		var fwd := -n.global_transform.basis.z
		fwd.y = 0
		n.global_position += fwd.normalized() * _horse_speed * delta
		n.global_position.y = _ground_y(n.global_position + Vector3(0, 2, 0),
			n.global_position.y)
		_horse["phase"] = float(_horse["phase"]) + delta \
			* (2.0 + _horse_speed * 1.15)
		var ph := float(_horse["phase"])
		var amp := clampf(_horse_speed / 13.5, 0.0, 1.0) * 0.75
		var legs: Array = _horse["legs"]
		for i in range(legs.size()):
			(legs[i] as Node3D).rotation.x = sin(ph + (PI if i % 2 else 0.0)) * amp
		n.position.y += sin(ph * 2.0) * 0.05 * amp
		# Hero rides the saddle.
		_hero.global_position = n.global_position + Vector3(0, 1.45, 0)
		if "velocity" in _hero:
			_hero.set("velocity", Vector3.ZERO)
		if _horse_speed > 10.0:
			_daily_add("speed", _horse_speed * 3.6, true)
	else:
		# Idle graze near home.
		_horse["phase"] = float(_horse["phase"]) + delta
		var neck := _horse["neck"] as Node3D
		neck.rotation.x = 0.7 + sin(float(_horse["phase"]) * 0.6) * 0.18

func mount_horse() -> void:
	if _mounted or _hero == null:
		return
	_mounted = true
	_horse_speed = 0.0
	for m in _horse.get("marker", []):
		(m as Node3D).visible = false
	if "control_enabled" in _hero:
		_hero.set("control_enabled", false)
	_toast("🐴 Riding! Left stick to gallop, tap DISMOUNT to get off.")
	_feed_add("You rode the desert horse.")
	_news("Rider on horseback spotted in the " + _district_now)

func dismount_horse() -> void:
	if not _mounted:
		return
	_mounted = false
	_horse_speed = 0.0
	for m in _horse.get("marker", []):
		(m as Node3D).visible = true
	var n := _horse["node"] as Node3D
	var side := n.global_transform.basis.x
	_hero.global_position = n.global_position + side * 1.6 + Vector3(0, 0.4, 0)
	if "control_enabled" in _hero:
		_hero.set("control_enabled", true)
	_toast("🐴 You dismounted.")

# ------------------------------------------------------------- lore/jobs
func _build_lore_and_jobs() -> void:
	for entry in LORE:
		var id := str(entry[0])
		if _lore_found.has(id):
			continue
		var n := Node3D.new()
		n.position = entry[2]
		add_child(n)
		_box(n, Vector3(0.55, 0.75, 0.06), Vector3.ZERO,
			Color(0.95, 0.90, 0.75), Vector3(-0.4, 0.4, 0))
		_marker(n, "📜 ?", Color(0.75, 0.55, 1))
		_lore_nodes[id] = n
	# Odd-job boards: treasure diver (ghost ship) + smuggler (Umbra dock).
	_job_marker(Vector3(1620, 0.4, -628), "🤿 TREASURE DIVE",
		Color(0.3, 0.9, 0.9), "dive")
	_job_marker(Vector3(1458, 1.6, -248), "📦 SMUGGLER JOB",
		Color(1, 0.6, 0.2), "smuggle")

func _job_marker(pos: Vector3, text: String, color: Color, kind: String) -> void:
	var n := Node3D.new()
	n.position = pos
	add_child(n)
	if kind == "smuggle":
		_box(n, Vector3(0.9, 0.9, 0.9), Vector3(0, 0.45, 0),
			Color(0.45, 0.32, 0.18))
		_box(n, Vector3(0.95, 0.14, 0.95), Vector3(0, 0.92, 0),
			Color(0.35, 0.24, 0.13))
	else:
		_box(n, Vector3(0.9, 0.55, 0.6), Vector3(0, -0.6, 0),
			Color(0.4, 0.25, 0.1))
		_box(n, Vector3(0.95, 0.16, 0.65), Vector3(0, -0.28, 0),
			Color(0.95, 0.8, 0.2))
	_marker(n, text, color)
	_job_markers.append({"kind": kind, "pos": pos, "node": n})

func _update_lore_jobs(delta: float, pos: Vector3) -> void:
	for entry in LORE:
		var id := str(entry[0])
		if _lore_found.has(id):
			continue
		if pos.distance_to(entry[2]) < 3.2:
			_lore_found[id] = true
			_records["lore"] = _lore_found.size()
			if is_instance_valid(_lore_nodes.get(id)):
				(_lore_nodes[id] as Node).queue_free()
			_lore_nodes.erase(id)
			_toast("📜 " + str(entry[1]) + ": " + str(entry[3]))
			_feed_add("Umbra secret found: " + str(entry[1]))
			_message("Unknown Number",
				"You found a note. Port Umbra is watching.", false)
			add_reputation(3, "You uncovered an Umbra secret")
			_daily_add("lore", 1.0)
			lore_found.emit(id, str(entry[1]))
			_save_cfg()
	# Job progress.
	if not _job.is_empty():
		_job["t"] = float(_job["t"]) - delta
		if float(_job["t"]) <= 0.0:
			_toast("⏰ Job failed — too slow.")
			_job = {}
		elif str(_job["kind"]) == "smuggle" \
				and Vector2(pos.x - 909.5, pos.z + 250.0).length() < 22.0:
			_job = {}
			_d.call("add_cash", 650, "Smuggler job")
			add_reputation(-5, "You smuggled a crate to the marina")
			_news("Mysterious crate delivered to the marina at speed")
			_toast("📦 Delivered! +650 CR")
		elif str(_job["kind"]) == "dive" \
				and pos.distance_to(Vector3(1620, 0, -640)) < 9.0:
			_job = {}
			_d.call("add_cash", 500, "Treasure dive")
			add_reputation(6, "You recovered the ghost ship treasure")
			_news("Treasure recovered from the ghost ship wreck!")
			_toast("🤿 Treasure chest! +500 CR")

func _start_job(kind: String) -> void:
	if kind == "dive":
		_job = {"kind": "dive", "t": 240.0}
		_toast("🤿 Dive at the ghost ship wreck (gold chest). 4 minutes!")
	else:
		_job = {"kind": "smuggle", "t": 300.0}
		_d.call("report_crime", 1, "Smuggling", "smuggle", 60.0)
		_toast("📦 Take the crate to Grand Marina quay! Police noticed...")

# ------------------------------------------------------------- action btn
func _update_action_button(pos: Vector3) -> void:
	var label := ""
	if _mounted:
		label = "🐴 DISMOUNT"
	elif _horse.has("node") and is_instance_valid(_horse["node"]) \
			and pos.distance_to((_horse["node"] as Node3D).global_position) < 4.5 \
			and bool(_d.call("on_foot")):
		label = "🐴 RIDE HORSE"
	elif _job.is_empty():
		for jm in _job_markers:
			if pos.distance_to(jm["pos"]) < 6.0:
				label = "🤿 START DIVE" if str(jm["kind"]) == "dive" \
					else "📦 TAKE CRATE"
				break
	_action_btn.visible = label != "" and not _phone_open
	if label != "":
		_action_btn.text = label

func _on_action_pressed() -> void:
	if _mounted:
		dismount_horse()
		return
	var pos: Vector3 = _hero.global_position
	if pos.distance_to((_horse["node"] as Node3D).global_position) < 5.5:
		mount_horse()
		return
	for jm in _job_markers:
		if pos.distance_to(jm["pos"]) < 7.0 and _job.is_empty():
			_start_job(str(jm["kind"]))
			return
