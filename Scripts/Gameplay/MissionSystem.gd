extends Node3D
## Program 3 / Phase B — starter mission set.
## Program 4 / Phase D — unlock chain, Arabic briefings, MapSystem +
## 50 collectibles, shared progress save (format unchanged).
##
## Program 5 / Item 4 — MISSIONS REALISM (Ashraf: «  »).
## The five jobs are now GTA-style work for named people, not markers
## in a row: every mission has a giver standing in the world (streamed
## in near the player, named, dressed, faces you), an Egyptian-Arabic
## briefing conversation, staged objectives (go -> do -> return /
## escape), real NPC actors (client, thief, VIP, lawyer, attackers),
## premise-tied fail states (client/VIP down, package or car wrecked
## by hard impacts, thief reaches his hideout, police bust, timer),
## and rewards scaled by difficulty with a performance bonus
## (package/car condition, time left, VIP health, clean escape).
## Handovers happen on foot, race gates only count in a vehicle, the
## VIP walks with you and stops if you leave him, the thief actually
## flees toward a hideout and tires. No objective teleports: actors
## and props exist in the world and the beacon/map/compass all read
## the same objective_target(). Mission ids, chain order and the save
## format are unchanged, so progress/collectibles stay compatible.
## Only this file was edited for Item 4.

const MapSystemScript := preload("res://Scripts/Gameplay/MapSystem.gd")
const StorySystemScript := preload("res://Scripts/Gameplay/StorySystem.gd") # Program 6 Phase 9
const IntroGuideScript := preload("res://Scripts/Gameplay/IntroGuide.gd") # P10-WS3 opening guidance
const SAVE_PATH := "user://motorunner_progress.json"

# Chain order = array order: each mission unlocks the next.
# pos = where the giver stands (map pin + marker ring + actor).
const MISSIONS := [
	{"id": "delivery", "name_ar": "", "giver_ar": "Victor Hale",
		"pos": Vector3(568, 0, -192), "reward": 450, "bonus_max": 150, "time": 300.0,
		"color": Color(0.45, 0.85, 0.45), "difficulty_ar": "",
		"brief_ar": "",
		"objective_ar": "",
		"fail_ar": ""},
	{"id": "race", "name_ar": "", "giver_ar": "Danny Cole, the Mechanic",
		"pos": Vector3(550, 0, -252), "reward": 700, "bonus_max": 250, "time": 300.0,
		"color": Color(0.35, 0.65, 1.0), "difficulty_ar": "",
		"brief_ar": "",
		"objective_ar": "",
		"fail_ar": ""},
	{"id": "chase", "name_ar": "", "giver_ar": "Frank Doyle",
		"pos": Vector3(568, 0, -164), "reward": 800, "bonus_max": 200, "time": 180.0,
		"color": Color(1.0, 0.65, 0.25), "difficulty_ar": "",
		"brief_ar": "",
		"objective_ar": "",
		"fail_ar": ""},
	{"id": "escort", "name_ar": "", "giver_ar": "Henry Ward",
		"pos": Vector3(568, 0, -228), "reward": 1200, "bonus_max": 300, "time": 300.0,
		"color": Color(0.45, 0.95, 0.90), "difficulty_ar": "",
		"brief_ar": "",
		"objective_ar": "",
		"fail_ar": ""},
	{"id": "gang", "name_ar": "", "giver_ar": "Tony Russo",
		"pos": Vector3(550, 0, -152), "reward": 1700, "bonus_max": 400, "time": 300.0,
		"color": Color(0.85, 0.40, 1.0), "difficulty_ar": "",
		"brief_ar": "",
		"objective_ar": "",
		"fail_ar": ""},
]


# Program 7: English-primary mission text (global-standard briefings).
# Arabic originals stay in MISSIONS; _mfield() picks via Localization.
const MISSION_EN := {
	"delivery": {"name": "Victor Hale's Shipment", "giver": "Victor Hale, Logistics Manager",
		"difficulty": "Easy \u2605",
		"who": "Victor Hale runs a delivery company. He is giving you your first delivery job.",
		"route": "Harbor Island \u2192 Desert Rose Motel \u2192 Port Umbra \u2192 back to the city",
		"brief": "Victor Hale: \"My courier Marcus Reed is waiting on Harbor Island with a crate of spare parts. Take it to Elena Brooks at the Desert Rose Motel, then bring the receipt to my agent Sophia Reed in Port Umbra.\"\nYou: \"And after that?\"\nVictor Hale: \"After that you come back to the city and I pay you. One hard hit and the parts are scrap, so be careful.\"",
		"objective": "1) Collect the crate from Marcus Reed on Harbor Island.  2) Deliver it to Elena Brooks at the Desert Rose Motel.  3) Give the receipt to Sophia Reed in Port Umbra.",
		"fail": "Fails if: time runs out, the crate is wrecked by impacts, or you get arrested."},
	"race": {"name": "Danny Cole's Desert Race", "giver": "Danny Cole, the Mechanic",
		"difficulty": "Medium \u2605\u2605",
		"who": "Danny Cole is a street racer and mechanic. He is giving you a desert time-trial job.",
		"route": "Desert Highway \u2192 Desert Turnaround \u2192 back to the city",
		"brief": "Danny Cole: \"Nobody has beaten my Desert Highway time. I will send you to the desert gas station. Get a car, hit every checkpoint to the turnaround and back, and the bet money is yours.\"\nYou: \"And the police?\"\nDanny Cole: \"Get busted and the bet is gone. And do not wreck the car \u2014 it is not yours!\"",
		"objective": "Travel to the Desert Highway, get a car at the gas station, clear all five checkpoints, and finish back at the gas station.",
		"fail": "Fails if: time runs out, the car is wrecked, or you get arrested."},
	"chase": {"name": "Frank Doyle's Money Bag", "giver": "Frank Doyle, Kiosk Owner",
		"difficulty": "Medium \u2605\u2605",
		"who": "Frank Doyle owns a kiosk in the city. A thief stole his money bag and fled to Port Umbra.",
		"route": "Port Umbra \u2192 Umbra Dock \u2192 back to the city",
		"brief": "Frank Doyle: \"Thief! He snatched the money bag from my kiosk \u2014 that is the rent money! He ran to Port Umbra, to the old warehouse.\"\nYou: \"Where do I take him down?\"\nFrank Doyle: \"Catch him before the warehouse, take the bag, and bring it to me at Umbra Dock. Do not kill him!\"",
		"objective": "Travel to Port Umbra, chase the thief down before the warehouse, recover the bag, and return it to Frank Doyle at Umbra Dock.",
		"fail": "Fails if: the thief reaches the warehouse, you kill him, or you get arrested."},
	"escort": {"name": "Protect the Witness", "giver": "Henry Ward, the Witness",
		"difficulty": "Hard \u2605\u2605\u2605",
		"who": "Henry Ward is a witness in a big court case. The gang wants him silent before he reaches his lawyer.",
		"route": "Harbor Island south \u2192 Harbor Island north \u2192 back to the city",
		"brief": "Henry Ward: \"My lawyer is waiting on the north side of Harbor Island. Walk me there and keep me alive.\"\nYou: \"Shall we take a car?\"\nHenry Ward: \"No \u2014 a car draws attention. We walk, and you stay at my side. Do not leave me alone.\"",
		"objective": "Travel to Harbor Island, walk with Henry Ward to his lawyer on the north side, and protect him from attackers.",
		"fail": "Fails if: Henry Ward goes down, you abandon him for too long, or you get arrested."},
	"gang": {"name": "Old Scores", "giver": "Tony Russo, Workshop Owner",
		"difficulty": "Very Hard \u2605\u2605\u2605\u2605",
		"who": "Tony Russo owns a workshop in the city. A gang stole his money bag and hid it in Port Umbra.",
		"route": "Port Umbra Warehouse \u2192 Harbor Island \u2192 back to the city",
		"brief": "Tony Russo: \"The purple gang shakes down every workshop on the street. They took my money bag to their warehouse in Port Umbra.\"\nYou: \"You want me to walk in and take it back?\"\nTony Russo: \"Drop the guards, grab the bag, then travel to Harbor Island and give it to me there. The moment you take it, the police will move.\"",
		"objective": "Travel to the Port Umbra warehouse, drop 3 gang guards, take the money bag, then give it to Tony Russo on Harbor Island.",
		"fail": "Fails if: you get arrested, you go down, or the escape timer runs out after grabbing the bag."},
}

# P12-WS1 mission travel structure (Ashraf): a mission moves the
# player place to place through its stages, then returns him to the
# original city. Givers stay in the city (the offer point); every
# stage objective lives at an existing world place (Harbor Island,
# Desert Highway / Desert Rose Motel, Port Umbra). Travel is a
# touch card + TeleportService fade; mechanics are unchanged.
const CITY_HOME := Vector3(561, 0.5, -176) # original city spawn
const DELIVERY_PICKUP := Vector3(-30, 1.6, -2080)  # Marcus, Harbor Island
const DELIVERY_DROP := Vector3(-695, 0, 2180)      # Elena, Desert Rose Motel
const DELIVERY_RECEIPT := Vector3(1512, 1.4, -238) # Sophia, Port Umbra board
const RACE_START := Vector3(-845, 0, 1520)         # desert gas station
const RACE_GATES := [Vector3(-743, 0, 1750), Vector3(-743, 0, 2180),
	Vector3(-750, 0, 2680), Vector3(-757, 0, 2180), Vector3(-845, 0, 1520)]
const THIEF_SPAWN := Vector3(1780, 1.65, -300)     # Port Umbra hotel street
const THIEF_ROUTE := [Vector3(1780, 1.65, -210), Vector3(1880, 1.65, -160),
	Vector3(1935, 1.65, -95)] # last = warehouse hideout
const CHASE_RETURN := Vector3(1512, 1.4, -238)     # Frank at Umbra Dock board
const ESCORT_START := Vector3(-170, 1.6, -2080)    # Henry, Harbor Island SW
const ESCORT_SAFEHOUSE := Vector3(-170, 1.6, -2280) # lawyer, Harbor Island NW
const GANG_CENTRE := Vector3(1912, 1.4, -95)       # Port Umbra warehouse front
const GANG_RETURN := Vector3(-30, 1.6, -2080)      # Tony, Harbor Island
# id -> stage -> [place, arrive_pos, facing_yaw, objective_line]
const TRAVEL := {
	"delivery": {
		0: ["Harbor Island", Vector3(-30, 1.9, -2060), 0.0,
			"Collect the crate from Marcus Reed"],
		1: ["Desert Rose Motel", Vector3(-725, 0.5, 2180), -1.57,
			"Deliver the crate to Elena Brooks"],
		2: ["Port Umbra", Vector3(1500, 1.7, -238), -1.57,
			"Give the receipt to Sophia Reed"]},
	"race": {
		0: ["Desert Highway", Vector3(-845, 0.5, 1500), 3.14,
			"Get a car at the gas station, then hit every checkpoint"]},
	"chase": {
		0: ["Port Umbra", Vector3(1780, 1.7, -324), 0.0,
			"Chase the thief \u2014 stop him before the warehouse"],
		2: ["Umbra Dock", Vector3(1500, 1.7, -238), -1.57,
			"Give the money bag to Frank Doyle"]},
	"escort": {
		0: ["Harbor Island", Vector3(-170, 1.9, -2058), 0.0,
			"Walk with Henry Ward to his lawyer in the north"]},
	"gang": {
		0: ["Port Umbra Warehouse", Vector3(1880, 1.7, -95), -1.57,
			"Drop 3 gang guards and take the money bag"],
		3: ["Harbor Island", Vector3(-30, 1.9, -2060), 0.0,
			"Give the money bag to Tony Russo"]},
}

var completed: int = 0
var failed: int = 0
var last_result: String = ""

var _d: Node3D = null
var _active: Dictionary = {}
var _stage: int = 0
var _step: int = 0 # race gate / gang KOs counter within a stage
var _timer: float = 0.0
var _condition: float = 100.0 # package / car condition, impact-driven
var _beacon: MeshInstance3D = null
var _beacon_mat: StandardMaterial3D = null
var _hud_t: float = 0.0
var _tick_t: float = 0.0
var _actors: Dictionary = {} # role -> npc (client/thief/vip/lawyer)
var _attackers: Array = []
var _props: Array = []
var _carried: Node3D = null
var _giver_actors: Dictionary = {} # mission id -> npc (streamed)
var _temp_actors: Array = [] # mission people who stay in the world
var _standing: Dictionary = {} # npc -> home Vector3 (pinned, faces player)
var _toast_queue: Array = []
var _toast_t: float = 0.0
var _warned: Dictionary = {}
var _thief_prev_hp: float = 100.0
var _thief_t: float = 0.0
var _thief_route_i: int = 0
var _vip_abandon_t: float = 0.0
var _waves_done: int = 0
var _arrived: bool = false
var _prev_speed: float = 0.0
var _impact_cd: float = 0.0
var _last_impact_seen: float = 0.0
var _completed_ids: Dictionary = {} # id -> true (persisted)
var _marker_nodes: Dictionary = {} # id -> {node, mat, label}
var _briefing_id: String = ""
var _brief_panel: PanelContainer = null
var _brief_lbl: Label = null
# P12-WS1 travel UI: big touch START JOB button at the giver, one
# travel card per stage place, one return-to-city card at the end.
var _start_btn: Button = null
var _travel_card: PanelContainer = null
var _travel_lbl: Label = null
var _travel_btn: Button = null
var _return_card: PanelContainer = null
var _return_lbl: Label = null
var _return_btn: Button = null
var _travel_for_stage: int = -1 # stage whose travel card is open
var _traveled_stages: Dictionary = {} # stage -> true (this mission)
var _return_open: bool = false
var _beacon_label: Label3D = null
var _beacon_ring: MeshInstance3D = null
var _route_dashes: Array = [] # pooled GPS route dashes
var _last_failed_id: String = ""
var _last_fail_reason: String = ""
var _last_reward: Dictionary = {}
var _pulse_t: float = 0.0
# Program 7 localization: English-primary, Arabic toggle.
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

# P8-1: English twins for every mission dialogue/toast/fail line.
# _say/_toast/_fail/_handover route through _tr(); formatted strings
# are wrapped with _t() at their call sites. Arabic stays for the toggle.
const _LINE_EN := {
	 
	  
	  
	   
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	 
	
	
	
	
	
	
	 
}
func _tr(s: String) -> String:
	return _t(str(_LINE_EN.get(s, s)), s)

func _mfield(m: Dictionary, key: String) -> String:
	var en: Dictionary = MISSION_EN.get(str(m.get("id", "")), {})
	return _t(str(en.get(key, m.get(key + "_ar", ""))), str(m.get(key + "_ar", "")))

var map_system: Node3D = null
var story: Node3D = null # Program 6 Phase 9 campaign layer
var intro_guide: Node3D = null # P10-WS3: intro chain + gun-shop guidance

func setup(director: Node3D) -> void:
	_d = director
	var found_ids := _load_progress()
	for m in MISSIONS:
		_build_start_marker(m)
	_build_beacon()
	_build_briefing_panel()
	_build_mission_ui()
	_refresh_markers()
	map_system = MapSystemScript.new()
	map_system.name = "MapSystem"
	add_child(map_system)
	map_system.call("setup", _d, self, found_ids)
	# Phase 9: story campaign (Ch.1 = these five jobs; Ch.2-3 new).
	story = StorySystemScript.new()
	story.name = "StorySystem"
	add_child(story)
	story.call("setup", _d, self)
	# P10-WS3: one-line opening guidance (move -> first job -> earn ->
	# gun shop -> gang/police) + permanent gun-shop beam/signpost.
	intro_guide = IntroGuideScript.new()
	intro_guide.name = "IntroGuide"
	add_child(intro_guide)
	intro_guide.call("setup", _d, self)
	_d.call("_log", "missions ready: %d givers, chain unlocked=%d" % [
		MISSIONS.size(), _unlocked_count()])

# ------------------------------------------------------------ persistence
func _load_progress() -> Array:
	if not FileAccess.file_exists(SAVE_PATH):
		return []
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return []
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		return []
	for id in data.get("missions_completed", []):
		_completed_ids[str(id)] = true
	completed = _completed_ids.size()
	return data.get("collectibles_found", [])

func save_progress() -> void:
	var data := {
		"version": 1,
		"collectibles_found": map_system.call("found_ids") if map_system else [],
		"missions_completed": _completed_ids.keys(),
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data))

# ------------------------------------------------------------ chain state
func _mission_index(id: String) -> int:
	for i in range(MISSIONS.size()):
		if str(MISSIONS[i]["id"]) == id:
			return i
	return -1

func _mission(id: String) -> Dictionary:
	var idx := _mission_index(id)
	return MISSIONS[idx] if idx >= 0 else {}

func is_unlocked(id: String) -> bool:
	var idx := _mission_index(id)
	if idx <= 0:
		return idx == 0
	return _completed_ids.has(str(MISSIONS[idx - 1]["id"]))

func _unlocked_count() -> int:
	var n := 0
	for m in MISSIONS:
		if is_unlocked(str(m["id"])):
			n += 1
	return n

func mission_states() -> Array:
	var out: Array = []
	for m in MISSIONS:
		var id := str(m["id"])
		var state := "available"
		if _completed_ids.has(id):
			state = "done"
		elif not is_unlocked(id):
			state = "locked"
		out.append({"id": id, "name": _mfield(m, "name"), "name_ar": m["name_ar"],
			"pos": m["pos"], "color": m["color"], "state": state,
			"giver": _mfield(m, "giver"), "giver_ar": m["giver_ar"],
			"difficulty": _mfield(m, "difficulty"),
			"difficulty_ar": m["difficulty_ar"], "reward": m["reward"],
			"bonus_max": m["bonus_max"]})
	return out

func objective_target() -> Vector3:
	if is_active():
		return _objective_target()
	# Phase 9: compass/map follow the story objective between jobs.
	if story != null and bool(story.call("story_banner").get("show", false)):
		return story.call("objective_target")
	return Vector3.ZERO

func story_banner() -> Dictionary:
	return story.call("story_banner") if story != null else {"show": false}

func story_map_markers() -> Array:
	return story.call("story_map_markers") if story != null else []

func story_reset() -> void:
	if story != null:
		story.call("reset_story")

func story_on_quit() -> void:
	if story != null:
		story.call("on_quit_to_menu")

## Harness/debug snapshot (also handy for future HUD work).
func mission_debug() -> Dictionary:
	return {"id": active_id(), "stage": _stage, "step": _step,
		"timer": _timer, "condition": _condition,
		"actors": _actors.keys(), "attackers": _attackers.size(),
		"objective": _objective_text() if is_active() else "",
		"story": story.call("story_debug") if story != null else {}}

func _refresh_markers() -> void:
	for m in MISSIONS:
		var id := str(m["id"])
		var e: Dictionary = _marker_nodes.get(id, {})
		if e.is_empty():
			continue
		var col: Color = m["color"]
		var suffix := ""
		if _completed_ids.has(id):
			col = Color(0.35, 0.95, 0.45)
			suffix = " ✓"
		elif not is_unlocked(id):
			col = Color(0.45, 0.45, 0.48)
			suffix = " 🔒"
		var mat: StandardMaterial3D = e["mat"]
		mat.albedo_color = Color(col.r, col.g, col.b, 0.9)
		mat.emission = col
		var label: Label3D = e["label"]
		# P12-WS1: ONE short line (name + JOB); the offer card and
		# START JOB button carry the details. No stacked texts.
		label.text = "★ %s — JOB%s" % [_giver_short(m), suffix]
		label.modulate = col
		# P8-B1: beam only for the available next mission start.
		var beam: MeshInstance3D = e.get("beam")
		if beam:
			beam.visible = not _completed_ids.has(id) and is_unlocked(id)
			var bmat := beam.material_override as StandardMaterial3D
			if bmat:
				var gold := Color(1.0, 0.80, 0.22)
				bmat.albedo_color = Color(gold.r, gold.g, gold.b, 0.10)
				bmat.emission = gold
		if not _completed_ids.has(id) and is_unlocked(id):
			label.modulate = Color(1.0, 0.85, 0.30)


## P12-WS1: giver label/beam only while approaching (7-40 m).
## At the giver they hide: the START JOB button is the one text.
func _update_marker_distances() -> void:
	if _d == null:
		return
	var pp: Vector3 = _d.call("player_pos")
	for m in MISSIONS:
		var e: Dictionary = _marker_nodes.get(str(m["id"]), {})
		if e.is_empty():
			continue
		var label: Label3D = e["label"]
		var pos: Vector3 = m["pos"]
		var dist := Vector2(pp.x - pos.x, pp.z - pos.z).length()
		var suffix := ""
		if _completed_ids.has(str(m["id"])):
			suffix = " ✓"
		elif not is_unlocked(str(m["id"])):
			suffix = " 🔒"
		label.text = "★ %s — JOB%s · %d m" % [_giver_short(m), suffix,
			int(dist)]
		label.visible = dist > 7.0 and dist < 40.0
		var beam: MeshInstance3D = e.get("beam")
		if beam:
			beam.visible = dist > 7.0 \
				and not _completed_ids.has(str(m["id"])) \
				and is_unlocked(str(m["id"])) and not is_active()
		var ring: MeshInstance3D = e.get("ring")
		if ring:
			var pulse := 1.0 + sin(Time.get_ticks_msec() * 0.004) * 0.12
			ring.scale = Vector3(pulse, 1.0, pulse)

func _giver_short(m: Dictionary) -> String:
	return _mfield(m, "giver").split(",")[0]

func _build_start_marker(m: Dictionary) -> void:
	var node := Node3D.new()
	node.name = "MissionGiver_" + str(m["id"])
	node.position = m["pos"]
	add_child(node)
	var color: Color = m["color"]
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.45
	tm.outer_radius = 1.65
	tm.rings = 32
	tm.ring_segments = 6
	ring.mesh = tm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(color.r, color.g, color.b, 0.9)
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 1.8
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = mat
	ring.position.y = 0.12
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(ring)
	var label := Label3D.new()
	label.text = "★ %s" % _mfield(m, "giver")
	# WS2 declutter: giver name/distance only within 25 m, small.
	label.position = Vector3(0, 2.9, 0)
	label.font_size = 44
	label.pixel_size = 0.0026
	label.modulate = color
	label.outline_size = 10
	label.outline_modulate = Color(0, 0, 0, 0.9)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.visibility_range_end = 40.0
	node.add_child(label)
	ring.visibility_range_end = 160.0
	# P12-WS1: subtle narrow beam (Ashraf: the giant yellow beam
	# filled the screen). Ground ring stays; beam hides up close.
	var beam := MeshInstance3D.new()
	beam.name = "MissionStartBeam"
	var bm := CylinderMesh.new()
	bm.top_radius = 0.16
	bm.bottom_radius = 0.30
	bm.height = 30.0
	bm.radial_segments = 12
	beam.mesh = bm
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(color.r, color.g, color.b, 0.10)
	bmat.emission_enabled = true
	bmat.emission = color
	bmat.emission_energy_multiplier = 1.1
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	beam.material_override = bmat
	beam.position.y = 15.0
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.visibility_range_end = 600.0
	node.add_child(beam)
	_marker_nodes[str(m["id"])] = {"node": node, "mat": mat, "label": label,
		"beam": beam, "ring": ring}

func _build_briefing_panel() -> void:
	var layer := CanvasLayer.new()
	layer.name = "BriefingLayer"
	layer.layer = 30
	add_child(layer)
	_brief_panel = PanelContainer.new()
	_brief_panel.anchor_left = 0.5
	_brief_panel.anchor_right = 0.5
	_brief_panel.anchor_top = 0.5
	_brief_panel.anchor_bottom = 0.5
	_brief_panel.offset_left = -340
	_brief_panel.offset_right = 340
	_brief_panel.offset_top = -338
	_brief_panel.offset_bottom = 338
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.07, 0.12, 0.94)
	sb.border_color = Color(1.0, 0.82, 0.25)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(14)
	_brief_panel.add_theme_stylebox_override("panel", sb)
	_brief_panel.visible = false
	layer.add_child(_brief_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	_brief_panel.add_child(vbox)
	_brief_lbl = Label.new()
	_brief_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_brief_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_brief_lbl.add_theme_font_size_override("font_size", 15)
	_brief_lbl.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	vbox.add_child(_brief_lbl)
	# P10-WS3: touch-first briefing - big START / NOT NOW buttons
	# (keyboard [G]/[B] still work).
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	vbox.add_child(btn_row)
	var start_btn := _brief_button("▶ START JOB", Color(0.85, 0.62, 0.10))
	start_btn.name = "BriefingStartJob"
	start_btn.pressed.connect(func() -> void: try_interact())
	btn_row.add_child(start_btn)
	var later_btn := _brief_button("NOT NOW", Color(0.22, 0.26, 0.32))
	later_btn.pressed.connect(func() -> void: _hide_briefing())
	btn_row.add_child(later_btn)

func _brief_button(text: String, bg: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(252, 64)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 22)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	for state_name in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg if state_name == "normal" else bg.lightened(0.18)
		sb.set_corner_radius_all(10)
		b.add_theme_stylebox_override(state_name, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.focus_mode = Control.FOCUS_NONE
	return b

func _show_briefing(m: Dictionary) -> void:
	_briefing_id = str(m["id"])
	# P12-WS1 plain English offer: who, where you travel, what to
	# do, reward. One card, one decision.
	_brief_lbl.text = "★ %s\n%s\n\n%s\n\n%s\n\nWHAT TO DO:\n%s\n\n✈ YOU WILL TRAVEL:\n%s\n\n💰 REWARD: %d CR (+ bonus up to %d CR)   •   %s\n%s" % [
		_mfield(m, "name"), _mfield(m, "giver"), _mfield(m, "who"),
		_mfield(m, "brief"), _mfield(m, "objective"),
		_mfield(m, "route"), int(m["reward"]), int(m["bonus_max"]),
		_mfield(m, "difficulty"), _mfield(m, "fail")]
	_brief_panel.visible = true
	if _start_btn:
		_start_btn.visible = false
	_d.call("audio_call", ["play_ui"], {1: ["click"]})

func _hide_briefing() -> void:
	_briefing_id = ""
	if _brief_panel:
		_brief_panel.visible = false


# ------------------------------------------------- P12-WS1 travel UI
## Big touch START JOB button at a giver (replaces the old bottom
## prompt line that overlapped the JOBS button), one travel card
## per stage place, and a return-to-city card when the job ends.
func _build_mission_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "MissionTravelLayer"
	layer.layer = 32
	add_child(layer)
	_start_btn = Button.new()
	_start_btn.name = "MissionStartJobButton"
	_start_btn.anchor_left = 0.5
	_start_btn.anchor_right = 0.5
	_start_btn.anchor_top = 1.0
	_start_btn.anchor_bottom = 1.0
	_start_btn.offset_left = -230
	_start_btn.offset_right = 230
	_start_btn.offset_top = -182
	_start_btn.offset_bottom = -110
	_start_btn.add_theme_font_size_override("font_size", 23)
	_start_btn.add_theme_color_override("font_color", Color.WHITE)
	_start_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	_start_btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	for state_name in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.80, 0.55, 0.06, 0.96) if state_name == "normal" \
			else Color(0.95, 0.68, 0.10, 0.98)
		sb.border_color = Color(1.0, 0.90, 0.45)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(16)
		_start_btn.add_theme_stylebox_override(state_name, sb)
	_start_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_start_btn.focus_mode = Control.FOCUS_NONE
	_start_btn.visible = false
	_start_btn.pressed.connect(func() -> void: try_interact())
	layer.add_child(_start_btn)
	_travel_card = _make_card(layer, "MissionTravelCard")
	_travel_lbl = _travel_card.get_child(0).get_child(0) as Label
	_travel_btn = _travel_card.get_child(0).get_child(1) as Button
	_travel_btn.name = "MissionTravelButton"
	_travel_btn.pressed.connect(_do_travel)
	_return_card = _make_card(layer, "MissionReturnCard")
	_return_lbl = _return_card.get_child(0).get_child(0) as Label
	_return_btn = _return_card.get_child(0).get_child(1) as Button
	_return_btn.name = "MissionReturnButton"
	_return_btn.text = "🏠 RETURN TO THE CITY"
	_return_btn.pressed.connect(_do_return)

func _make_card(layer: CanvasLayer, card_name: String) -> PanelContainer:
	var card := PanelContainer.new()
	card.name = card_name
	card.anchor_left = 0.5
	card.anchor_right = 0.5
	card.anchor_top = 0.5
	card.anchor_bottom = 0.5
	card.offset_left = -300
	card.offset_right = 300
	card.offset_top = -170
	card.offset_bottom = 170
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.07, 0.12, 0.95)
	sb.border_color = Color(1.0, 0.82, 0.25)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(18)
	card.add_theme_stylebox_override("panel", sb)
	card.visible = false
	layer.add_child(card)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	card.add_child(vbox)
	var lbl := Label.new()
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 21)
	lbl.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	vbox.add_child(lbl)
	var btn := _brief_button("✈ TRAVEL", Color(0.80, 0.55, 0.06))
	btn.custom_minimum_size = Vector2(0, 72)
	btn.add_theme_font_size_override("font_size", 24)
	vbox.add_child(btn)
	return card

## True while a travel/return card owns the screen (intro pill and
## mission timer yield to it: one text at a time).
func travel_card_open() -> bool:
	return _travel_for_stage >= 0 or _return_open

func _update_start_button() -> void:
	if _start_btn == null or _d == null:
		return
	if is_active() or _briefing_id != "" or travel_card_open():
		_start_btn.visible = false
		return
	var m := _nearest_start()
	if m.is_empty():
		_start_btn.visible = false
		return
	_start_btn.visible = true
	if not is_unlocked(str(m["id"])):
		var idx := _mission_index(str(m["id"]))
		_start_btn.text = "🔒 Finish \"%s\" first" % _mfield(MISSIONS[idx - 1], "name")
	elif str(m["id"]) == _last_failed_id:
		_start_btn.text = "▶ RETRY JOB — %s · %d CR" % [_giver_short(m), int(m["reward"])]
	elif _completed_ids.has(str(m["id"])):
		_start_btn.text = "▶ PLAY AGAIN — %s · %d CR" % [_giver_short(m), int(m["reward"])]
	else:
		_start_btn.text = "▶ START JOB — %s · %d CR" % [_giver_short(m), int(m["reward"])]

func _travel_entry(stage: int) -> Array:
	var plan: Dictionary = TRAVEL.get(active_id(), {})
	return plan.get(stage, [])

## Stage reached a new place: show its travel card (timer paused).
func _maybe_show_travel_card() -> void:
	if not is_active() or _travel_for_stage >= 0 or _return_open:
		return
	if _traveled_stages.has(_stage):
		return
	var entry := _travel_entry(_stage)
	if entry.is_empty():
		_traveled_stages[_stage] = true
		return
	_travel_for_stage = _stage
	_travel_lbl.text = "✈ TRAVEL TO:\n%s\n\n★ %s\n\n%s" % [
		str(entry[0]), str(entry[3]), _mfield(_active, "name")]
	_travel_btn.text = "✈ TRAVEL TO %s" % str(entry[0]).to_upper()
	_travel_card.visible = true
	if _start_btn:
		_start_btn.visible = false

func _do_travel() -> void:
	if _travel_for_stage < 0:
		return
	var entry := _travel_entry(_travel_for_stage)
	_traveled_stages[_travel_for_stage] = true
	_travel_for_stage = -1
	_travel_card.visible = false
	if entry.is_empty():
		return
	_teleport(entry[1], float(entry[2]))
	_d.call("feedback", "📍 %s — %s" % [str(entry[0]), str(entry[3])])
	_refresh_objective()

func _teleport(dest: Vector3, yaw: float) -> void:
	var svc := get_tree().get_first_node_in_group("teleport_service")
	if svc != null and svc.has_method("teleport_hero"):
		svc.call("teleport_hero", dest, yaw)
	else:
		_d.call("_log", "mission travel: no teleport service")

func _show_return_card(title: String, body: String) -> void:
	_return_open = true
	_travel_for_stage = -1
	if _travel_card:
		_travel_card.visible = false
	if _start_btn:
		_start_btn.visible = false
	_return_lbl.text = "%s\n\n%s" % [title, body]
	_return_card.visible = true

func _do_return() -> void:
	if not _return_open:
		return
	if not bool(_d.call("on_foot")):
		_return_lbl.text += "\n\nGet out of the vehicle first."
		return
	_return_open = false
	_return_card.visible = false
	_teleport(CITY_HOME, 0.0)
	_d.call("feedback", "🏠 Back in the city")

func _build_beacon() -> void:
	# Program 7: tall vertical light beam (visible across the district,
	# like the reference) + ground ring + floating distance readout.
	_beacon = MeshInstance3D.new()
	_beacon.name = "GameplayMissionBeacon"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.16
	cyl.bottom_radius = 0.42
	cyl.height = 30.0
	cyl.radial_segments = 18
	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beacon_mat.emission_enabled = true
	_beacon_mat.emission_energy_multiplier = 1.2
	cyl.material = _beacon_mat
	_beacon.mesh = cyl
	_beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon.visible = false
	add_child(_beacon)
	_set_beacon_color(Color(1.0, 0.80, 0.20))
	_beacon_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.85
	tm.outer_radius = 2.15
	tm.rings = 36
	tm.ring_segments = 6
	_beacon_ring.mesh = tm
	_beacon_ring.material_override = _beacon_mat
	_beacon_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon_ring.visible = false
	add_child(_beacon_ring)
	_beacon_label = Label3D.new()
	_beacon_label.font_size = 56
	_beacon_label.pixel_size = 0.0032
	_beacon_label.visibility_range_end = 40.0
	_beacon_label.modulate = Color(1.0, 0.88, 0.40)
	_beacon_label.outline_size = 16
	_beacon_label.outline_modulate = Color(0, 0, 0, 0.9)
	_beacon_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_beacon_label.visible = false
	add_child(_beacon_label)
	# GPS route: pooled glowing dashes along a Manhattan route.
	var dash_mat := StandardMaterial3D.new()
	dash_mat.albedo_color = Color(0.25, 0.85, 1.0, 0.55)
	dash_mat.emission_enabled = true
	dash_mat.emission = Color(0.25, 0.85, 1.0)
	dash_mat.emission_energy_multiplier = 1.6
	dash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var dash_mesh := BoxMesh.new()
	dash_mesh.size = Vector3(0.34, 0.06, 1.5)
	for i in range(30):
		var d := MeshInstance3D.new()
		d.mesh = dash_mesh
		d.material_override = dash_mat
		d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		d.visible = false
		add_child(d)
		_route_dashes.append(d)

func _set_beacon_color(c: Color) -> void:
	if _beacon_mat:
		_beacon_mat.albedo_color = Color(c.r, c.g, c.b, 0.10)
		_beacon_mat.emission = c

# ------------------------------------------------------------ dialogue
## One toast slot in the HUD, so lines queue instead of overwriting.
func _say(speaker_ar: String, line_ar: String) -> void:
	_toast_queue.append(_t("%s: \"%s\"", "%s: «%s»") % [_tr(speaker_ar), _tr(line_ar)]) # P8-1
	_d.call("_log", "mission dialogue %s: %s" % [speaker_ar, line_ar])

func _toast(msg_ar: String) -> void:
	_toast_queue.append(_tr(msg_ar)) # P8-1

func _update_toasts(delta: float) -> void:
	_toast_t -= delta
	if _toast_t <= 0.0 and not _toast_queue.is_empty():
		_d.call("feedback", str(_toast_queue.pop_front()))
		_toast_t = 3.6

# ------------------------------------------------------------ actors
# P12 hotfix WS1 (Ashraf "why are people like this" screenshot): the
# P8-5 vest panels/straps/stripe + cap dome/brim were children of the
# NPC root, not the animated body. Side-on the front/back panels +
# straps read as a hollow pink goalpost frame, the cap disc floated
# off the moving head, on far capsule LOD only panel edges poked out,
# and on KO the frame stayed upright over the fallen body. Program 12
# WS2 removed this pattern from GangSystem only; the duplicated
# _dress_actor here (and in the sibling system) kept it. Now, like
# the gang fix: no root-attached boxes/discs at all -- identity is a
# muted outfit tint on the model's own clothes, a muted far-capsule
# colour, and one small bone-attached cap in a muted identity colour
# (Nathan head-bone axes X=up/Y=back/Z=left, holder basis as measured
# in GangSystem). Skeletal LOD builds lazily, so dress is polled.
var _dress_pending: Dictionary = {} # npc -> identity Color

func _muted(c: Color) -> Color:
	return c.lerp(Color(0.34, 0.35, 0.38), 0.42)

func _dress_actor(npc, vest: Color, name_ar: String, prop: String = "") -> void:
	var node := npc as Node3D
	# Far capsule LOD: muted clothing colour, never neon.
	var vm = npc.get("visual_mesh") as MeshInstance3D
	if vm != null:
		var m := StandardMaterial3D.new()
		m.albedo_color = vest.lerp(Color(0.34, 0.35, 0.38), 0.58).darkened(0.14)
		m.roughness = 0.92
		vm.material_override = m
	_dress_pending[npc] = vest
	_poll_dress()
	if prop != "":
		var p := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.42, 0.30, 0.30) if prop == "package" else Vector3(0.46, 0.34, 0.18)
		p.mesh = pm
		var pmat := StandardMaterial3D.new()
		pmat.albedo_color = Color(0.72, 0.55, 0.34) if prop == "package" else Color(0.16, 0.12, 0.10)
		p.material_override = pmat
		p.position = Vector3(0, 0.95, -0.34) if prop == "package" else Vector3(0.42, 0.62, 0)
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p.visibility_range_end = 90.0
		p.name = "ActorProp"
		node.add_child(p)
	if name_ar == "":
		return
	var label := Label3D.new()
	label.text = _tr(name_ar) # P8-1
	label.visibility_range_end = 25.0
	label.position = Vector3(0, 2.32, 0)
	label.font_size = 44
	label.pixel_size = 0.0038
	label.modulate = Color(1.0, 0.96, 0.85)
	label.outline_size = 10
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	node.add_child(label)

func _poll_dress() -> void:
	for npc in _dress_pending.keys():
		if not is_instance_valid(npc):
			_dress_pending.erase(npc)
			continue
		var skel_root = npc.get("skel_root")
		if skel_root != null:
			_dress_skeletal(skel_root, _dress_pending[npc])
			_dress_pending.erase(npc)

func _dress_skeletal(skel_root: Node, vest: Color) -> void:
	# Outfit tint on the model's own clothes (muted identity colour).
	var tint := vest.lerp(Color(0.42, 0.43, 0.46), 0.38).darkened(0.10)
	for n in skel_root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		for surf in range(mi.mesh.get_surface_count()):
			var base := mi.get_surface_override_material(surf)
			if base == null:
				base = mi.mesh.surface_get_material(surf)
			if base is StandardMaterial3D:
				var dup := (base as StandardMaterial3D).duplicate() \
					as StandardMaterial3D
				dup.albedo_color = tint
				dup.emission_enabled = false
				mi.set_surface_override_material(surf, dup)
	# GangSystem may already have dressed this NPC (faction-4 mission/
	# story attackers are gang members too): never stack two caps.
	for n in skel_root.find_children("*", "BoneAttachment3D", true, false):
		if n.name in ["GangHeadwear", "ActorHeadwear"]:
			return
	var skeleton: Skeleton3D = null
	for n in skel_root.find_children("*", "Skeleton3D", true, false):
		skeleton = n as Skeleton3D
		break
	if skeleton == null:
		return
	var head_bone := ""
	for i in range(skeleton.get_bone_count()):
		var bn := skeleton.get_bone_name(i)
		var low := bn.to_lower()
		if "head" in low and "top" not in low and "end" not in low:
			head_bone = bn
			break
	if head_bone == "":
		return
	var f := 1.0
	var bi := skeleton.find_bone(head_bone)
	if bi >= 0:
		var by := absf(skeleton.get_bone_global_rest(bi).origin.y)
		if by > 20.0:
			f = by / 1.55 # centimetre rig
	var attach := BoneAttachment3D.new()
	attach.name = "ActorHeadwear"
	attach.bone_name = head_bone
	skeleton.add_child(attach)
	var holder := Node3D.new()
	holder.name = "ActorHeadwearHolder"
	# Bone axes (measured, GangSystem): X=up, Y=back, Z=left.
	holder.transform = Transform3D(
		Basis(Vector3(0, 0, -1), Vector3(1, 0, 0),
			Vector3(0, -1, 0)).scaled(Vector3.ONE * f), Vector3.ZERO)
	attach.add_child(holder)
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = _muted(vest).darkened(0.34)
	cloth.roughness = 0.92
	cloth.metallic_specular = 0.20
	# Baseball cap: hemisphere dome + small front brim, on the head.
	var dome := SphereMesh.new()
	dome.radius = 0.100
	dome.height = 0.200
	dome.radial_segments = 16
	dome.rings = 8
	dome.is_hemisphere = true
	var cap := MeshInstance3D.new()
	cap.name = "ActorCap"
	cap.mesh = dome
	cap.material_override = cloth
	cap.position = Vector3(0, 0.104, -0.006)
	cap.scale = Vector3(0.92, 0.55, 1.0)
	cap.rotation.x = -0.10
	cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cap.visibility_range_end = 70.0
	holder.add_child(cap)
	var brim_m := CylinderMesh.new()
	brim_m.top_radius = 0.076
	brim_m.bottom_radius = 0.076
	brim_m.height = 0.012
	brim_m.radial_segments = 16
	var brim := MeshInstance3D.new()
	brim.name = "ActorCapBrim"
	brim.mesh = brim_m
	brim.material_override = cloth
	brim.position = Vector3(0, 0.096, 0.104)
	brim.scale = Vector3(1.0, 1.0, 1.50)
	brim.rotation.x = 0.16
	brim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	brim.visibility_range_end = 70.0
	holder.add_child(brim)

func _spawn_actor(faction: int, pos: Vector3, vest: Color, name_ar: String,
		prop: String = "", standing: bool = true):
	var crime: Node = _d.get("crime")
	var npc = crime.call("_spawn_faction_npc", faction, 0, pos)
	npc.set("home_pos", pos)
	npc.set("patrol_target", pos)
	if standing:
		npc.set("speed", 0.0)
		_standing[npc] = pos
	_dress_actor(npc, vest, name_ar, prop)
	return npc

func _free_actor(npc) -> void:
	if npc == null or not is_instance_valid(npc):
		return
	_standing.erase(npc)
	_temp_actors.erase(npc)
	var crime: Node = _d.get("crime")
	(crime.get("_npcs") as Array).erase(npc)
	(npc as Node3D).queue_free()

## Givers are people in the world, streamed like the city: they appear
## when you come near their corner and leave when you go far, so the
## five of them cost nothing at spawn residency.
func _update_givers() -> void:
	var player_pos: Vector3 = _d.call("player_pos")
	for m in MISSIONS:
		var id := str(m["id"])
		var pos: Vector3 = m["pos"]
		var dist := Vector2(player_pos.x - pos.x, player_pos.z - pos.z).length()
		var npc = _giver_actors.get(id)
		if npc != null and not is_instance_valid(npc):
			_giver_actors.erase(id)
			npc = null
		if npc == null and dist < 75.0:
			npc = _spawn_actor(0, pos + Vector3(0, 0.25, 0), m["color"], "")
			_giver_actors[id] = npc
			_d.call("_log", "mission giver %s present" % id)
		elif npc != null and dist > 100.0 and active_id() != id \
				and _briefing_id != id:
			_free_actor(npc)
			_giver_actors.erase(id)
	# Mission people left behind (clients, VIP, thief) despawn far away.
	for npc in _temp_actors.duplicate():
		if not is_instance_valid(npc):
			_temp_actors.erase(npc)
		elif (npc as Node3D).global_position.distance_to(player_pos) > 110.0 \
				and not _actors.values().has(npc):
			_free_actor(npc)

func _update_standing(delta: float) -> void:
	var player_pos: Vector3 = _d.call("player_pos")
	for npc in _standing.keys():
		if not is_instance_valid(npc):
			_standing.erase(npc)
			continue
		if int(npc.get("ai_state")) == 3:
			continue # knocked down: leave the body alone
		if int(npc.get("ai_state")) == 2:
			npc.set("ai_state", 0) # protected people don't brawl
		var home: Vector3 = _standing[npc]
		var node := npc as Node3D
		node.global_position.x = home.x
		node.global_position.z = home.z
		npc.set("patrol_target", home)
		npc.set("home_pos", home)
		var to_p := player_pos - node.global_position
		to_p.y = 0.0
		if to_p.length() < 14.0 and to_p.length() > 0.5:
			var yaw := atan2(-to_p.x, -to_p.z)
			node.rotation.y = lerp_angle(node.rotation.y, yaw, clampf(delta * 5.0, 0.0, 1.0))
		# Standing people idle instead of walking on the spot: crime
		# only (re)plays Walk when cur_anim changes, so park it there.
		var ap = npc.get("anim_player")
		if ap != null and ap.has_animation("Idle") and str(ap.current_animation) != "Idle":
			ap.play("Idle", 0.25)
			npc.set("cur_anim", "Walk")

func _make_prop(pos: Vector3, kind: String) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.5, 0.36, 0.36) if kind == "package" else Vector3(0.52, 0.38, 0.22)
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.72, 0.55, 0.34) if kind == "package" else Color(0.16, 0.12, 0.10)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.82, 0.25)
	mat.emission_energy_multiplier = 0.35
	mi.material_override = mat
	mi.position.y = 0.35
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	add_child(root)
	_props.append(root)
	return root

# ------------------------------------------------------------ interaction
func is_active() -> bool:
	return not _active.is_empty()

func active_id() -> String:
	return str(_active.get("id", ""))

func _nearest_start() -> Dictionary:
	var player_pos: Vector3 = _d.call("player_pos")
	var best: Dictionary = {}
	var best_d := 3.8
	for m in MISSIONS:
		var d := (m["pos"] as Vector3).distance_to(player_pos)
		if d < best_d:
			best_d = d
			best = m
	return best

func prompt_text() -> String:
	if is_active() or _briefing_id != "" or travel_card_open():
		return ""
	if story != null:
		var sp := str(story.call("prompt_text"))
		if sp != "":
			return sp
	return ""

func try_interact() -> bool:
	if travel_card_open():
		return true # a travel/return card owns the screen; tap it
	if story != null and bool(story.call("try_interact")):
		return true
	if is_active():
		return false
	if _briefing_id != "":
		var id := _briefing_id
		_hide_briefing()
		start_mission(id)
		return true
	var m := _nearest_start()
	if m.is_empty():
		return false
	if str(m["id"]) == _last_failed_id and is_unlocked(str(m["id"])):
		return retry_mission()
	if not is_unlocked(str(m["id"])):
		var idx := _mission_index(str(m["id"]))
		_d.call("feedback", "🔒 Finish \"%s\" first" % _mfield(MISSIONS[idx - 1], "name"))
		return true
	_show_briefing(m)
	return true

func _unhandled_input(event: InputEvent) -> void:
	if _briefing_id != "" and event is InputEventKey and event.pressed \
			and not event.echo and event.keycode == KEY_B:
		_hide_briefing()

# ------------------------------------------------------------ lifecycle
func start_mission(id: String, force: bool = false) -> bool:
	if is_active():
		_d.call("feedback", "Finish the job in hand first")
		return false
	if not force and not is_unlocked(id):
		var idx := _mission_index(id)
		if idx > 0:
			_d.call("feedback", _t("🔒 Too early for this job — finish \"%s\" first",
				"🔒 — «%s»") %
				_mfield(MISSIONS[idx - 1], "name"))
		return false
	_hide_briefing()
	var m := _mission(id)
	if m.is_empty():
		return false
	_active = m.duplicate()
	_traveled_stages.clear()
	_travel_for_stage = -1
	_stage = 0
	_step = 0
	_timer = float(m["time"])
	_condition = 100.0
	_arrived = false
	_warned.clear()
	_impact_cd = 0.0
	_prev_speed = 0.0
	_d.call("snd_stinger", "mission_start")
	_d.call("_log", "mission start %s giver=%s" % [id, str(m["giver_ar"])])
	match id:
		"delivery": _setup_delivery()
		"race": _setup_race()
		"chase": _setup_chase()
		"escort": _setup_escort()
		"gang": _setup_gang()
	_last_failed_id = "" if _last_failed_id == id else _last_failed_id
	_refresh_objective()
	_maybe_show_travel_card() # accept -> travel to the first place
	return true

func abandon() -> void:
	if is_active():
		_fail("You abandoned the job")
	elif story != null:
		story.call("abandon")

func on_player_down() -> void:
	if is_active():
		_fail("You went down during the job")

func _protected_role(npc) -> String:
	for role in _actors.keys():
		if _actors[role] == npc:
			return str(role)
	var giver = _giver_actors.get(active_id())
	if giver != null and giver == npc:
		return "giver"
	return ""

func on_npc_damaged(npc, ko: bool) -> void:
	if not is_active():
		return
	var role := _protected_role(npc)
	if role != "" and role != "thief":
		if ko:
			_fail(_t("You attacked %s and he went down!", "%s !") % _tr(_role_name_ar(role)))
		elif not _warned.has("hit_" + role):
			_warned["hit_" + role] = true
			_say(_role_name_ar(role), "Hey! I'm the one paying you — focus!")
		return
	match active_id():
		"chase":
			if npc == _actors.get("thief") and ko and _stage == 0:
				# A >45 hp single hit is a gunshot/headshot, not a tackle.
				if _thief_prev_hp - float(npc.get("hp")) > 45.0:
					_warned["thief_shot"] = true
					_fail("You killed the thief! Frank Doyle wanted the bag, not a body")
				else:
					_thief_down("You took him down")
		"gang":
			if int(npc.get("faction")) == 4 and ko and _stage <= 1:
				_step += 1
				_toast(_t("Dropped %d of 3 gang guards", "%d 3") % _step)
				if _step >= 3 and _stage == 1:
					_stage = 2
					_say("Tony Russo", "Good! The bag is in the heart of the turf — grab it and run.")
					_refresh_objective()

func _role_name_ar(role: String) -> String:
	match role:
		"client": return "Marcus Reed"
		"drop": return "Elena Brooks"
		"vip": return "Henry Ward"
		"lawyer": return "The Lawyer"
		"receipt": return "Sophia Reed"
		"return": return str(_active.get("giver_ar", "Your contact"))
		"giver": return str(_active.get("giver_ar", "The Boss"))
	return "The Man"

func _bonus() -> int:
	var maxb := int(_active.get("bonus_max", 0))
	match active_id():
		"delivery", "race":
			var frac := _condition / 100.0
			if active_id() == "race":
				frac = 0.5 * frac + 0.5 * clampf(_timer / 60.0, 0.0, 1.0)
			return int(round(maxb * clampf(frac, 0.0, 1.0)))
		"chase":
			return 0 if _warned.has("thief_shot") else maxb
		"escort":
			var vip = _actors.get("vip")
			var hp := float(vip.get("hp")) if is_instance_valid(vip) else 0.0
			return int(round(maxb * clampf(hp / 100.0, 0.0, 1.0)))
		"gang":
			return maxb if int(_d.call("wanted")) == 0 else int(maxb * 0.25)
	return 0

func _complete(closing_speaker: String, closing_line: String) -> void:
	var base := int(_active.get("reward", 0))
	var bonus := _bonus()
	var name_ar := str(_active.get("name_ar", ""))
	var done_id := active_id()
	var done_name := _mfield(_active, "name")
	_completed_ids[done_id] = true
	completed = _completed_ids.size()
	last_result = "complete:" + done_id
	_cleanup()
	_refresh_markers()
	save_progress()
	if closing_line != "":
		_say(closing_speaker, closing_line)
	_last_reward = {"id": done_id, "name": done_name, "base": base,
		"bonus": bonus, "total": base + bonus, "show": true}
	_toast(_t("MISSION PASSED — %s!  +%d CR (pay %d + bonus %d)",
		"%s! %d CR + %d CR") % [done_name, base + bonus, base, bonus]
		if _t("en", "ar") == "en" else
		"%s! %d CR + %d CR" % [name_ar, base, bonus])
	_show_reward_banner()
	var idx := _mission_index(done_id)
	if idx >= 0 and idx + 1 < MISSIONS.size():
		var nxt: Dictionary = MISSIONS[idx + 1]
		_toast(_t("🔓 New job with %s: \"%s\" — marked ★ in the city",
			"🔓 %s: «%s»") % [
			_mfield(nxt, "giver"), _mfield(nxt, "name")])
	elif idx == MISSIONS.size() - 1:
		_toast(_t("🏆 All jobs done! The city's golden collectibles remain",
			""))
	_d.call("add_cash", base + bonus) # no toast: the queue owns the slot
	_d.call("snd_stinger", "mission_complete")
	_show_return_card("🏆 MISSION COMPLETE",
		"%s\n\n💰 You earned %d CR (pay %d + bonus %d).\n\nNow return to the original city." % [
			done_name, base + bonus, base, bonus])
	_d.call("_log", "mission complete %s base=%d bonus=%d" % [done_id, base, bonus])

func _fail(msg_ar: String) -> void:
	var name_ar := str(_active.get("name_ar", ""))
	var fail_id := active_id()
	var fail_name := _mfield(_active, "name")
	failed += 1
	last_result = "fail:" + fail_id
	_last_failed_id = fail_id
	_last_fail_reason = msg_ar
	_cleanup()
	_toast("MISSION FAILED — %s: %s" % [fail_name, _tr(msg_ar)])
	_d.call("snd_stinger", "mission_fail")
	if fail_id != "":
		_show_return_card("✖ MISSION FAILED",
			"%s\n\n%s.\n\nReturn to the city, then tap RETRY JOB at the giver to try again." % [
				fail_name, _tr(msg_ar)])
	_d.call("_log", "mission fail %s: %s" % [name_ar, msg_ar])

## Program 7 guidance APIs for HUD/map agents.
func retry_id() -> String:
	return _last_failed_id

func retry_mission() -> bool:
	if _last_failed_id == "" or is_active():
		return false
	var id := _last_failed_id
	_last_failed_id = ""
	return start_mission(id, true)

func last_reward_banner() -> Dictionary:
	return _last_reward.duplicate()

func _show_reward_banner() -> void:
	var banners := get_tree().get_first_node_in_group("promo_banners")
	if banners != null and banners.has_method("show_banner"):
		banners.call("show_banner",
			_t("MISSION PASSED", ""),
			"%s  +%d CR" % [str(_last_reward.get("name", "")),
				int(_last_reward.get("total", 0))],
			"mission_complete", 4.0)

func _direction_arrow(target: Vector3) -> String:
	var pp: Vector3 = _d.call("player_pos")
	var to := target - pp
	to.y = 0.0
	if to.length() < 2.0:
		return "◎"
	var fwd: Vector3 = _d.call("hero_forward")
	var ang := rad_to_deg(fwd.signed_angle_to(to.normalized(), Vector3.UP))
	var arrows := ["↑", "↗", "→", "↘", "↓", "↙", "←", "↖"]
	return arrows[((int(round(-ang / 45.0)) % 8) + 8) % 8]

func gps_route_points() -> Array:
	if not is_active():
		return []
	var pp: Vector3 = _d.call("player_pos")
	var target := _objective_target()
	# Manhattan route: run north/south first, then east/west (city grid).
	return [pp, Vector3(pp.x, pp.y, target.z), target]

func mission_banner() -> Dictionary:
	if not is_active():
		return {"show": false}
	var target := _objective_target()
	var pp: Vector3 = _d.call("player_pos")
	var dist := int(Vector2(pp.x - target.x, pp.z - target.z).length())
	return {"show": true, "id": active_id(),
		"title": _mfield(_active, "name").to_upper(),
		"desc": _objective_text(), "target": target,
		"distance": dist, "direction": _direction_arrow(target),
		"timer": _timer, "stage": _stage, "step": _step,
		"reward": int(_active.get("reward", 0)),
		"giver": _mfield(_active, "giver")}

func _cleanup() -> void:
	for a in _attackers:
		_free_actor(a)
	_attackers.clear()
	for p in _props:
		if is_instance_valid(p):
			(p as Node3D).queue_free()
	_props.clear()
	_carried = null
	# Mission people stay in the world; distance streaming removes them.
	for role in _actors.keys():
		var npc = _actors[role]
		if is_instance_valid(npc) and not _temp_actors.has(npc):
			_temp_actors.append(npc)
	_actors.clear()
	_active = {}
	_stage = 0
	_step = 0
	_beacon.visible = false
	if _beacon_ring: _beacon_ring.visible = false
	if _beacon_label: _beacon_label.visible = false
	for d in _route_dashes:
		(d as MeshInstance3D).visible = false
	_d.call("set_objective", "")

# ------------------------------------------------------------ setups
func _setup_delivery() -> void:
	var marcus = _spawn_actor(0, DELIVERY_PICKUP + Vector3(0, 0.25, 0),
		Color(0.30, 0.55, 0.85), "Marcus Reed", "package")
	var elena = _spawn_actor(0, DELIVERY_DROP + Vector3(0, 0.25, 0),
		Color(0.75, 0.35, 0.55), "Elena Brooks")
	var sophia = _spawn_actor(0, DELIVERY_RECEIPT + Vector3(0, 0.25, 0),
		Color(0.25, 0.65, 0.55), "Sophia Reed")
	_actors["client"] = marcus
	_actors["drop"] = elena
	_actors["receipt"] = sophia
	_say("Victor Hale", "Marcus Reed is waiting on Harbor Island. Do not keep him waiting.")

func _setup_race() -> void:
	_stage = 0 # travel separates you from any city car; get one there
	_say("Danny Cole", "Desert Highway, five checkpoints, finish at the gas station. Show us your driving!")

func _setup_chase() -> void:
	var thief = _spawn_actor(0, THIEF_SPAWN, Color(0.85, 0.30, 0.20),
		"The Thief", "bag", false)
	thief.set("speed", 10.2) # crime PATROL moves at speed*0.65 ~= 6.6 m/s
	_actors["thief"] = thief
	var frank = _spawn_actor(0, CHASE_RETURN + Vector3(0, 0.25, 0),
		Color(1.0, 0.65, 0.25), "Frank Doyle")
	_actors["return"] = frank
	_thief_prev_hp = 100.0
	_thief_t = 0.0
	_thief_route_i = 0
	_say("Frank Doyle", "There he goes, running to the warehouse! Catch him before he gets there!")

func _setup_escort() -> void:
	var vip = _spawn_actor(0, ESCORT_START + Vector3(0, 0.25, 0),
		Color(0.20, 0.22, 0.30), "Henry Ward", "bag", false)
	vip.set("speed", 0.0)
	var lawyer = _spawn_actor(0, ESCORT_SAFEHOUSE + Vector3(0, 0.25, 0),
		Color(0.35, 0.30, 0.55), "The Lawyer")
	_actors["vip"] = vip
	_actors["lawyer"] = lawyer
	_waves_done = 0
	_vip_abandon_t = 0.0
	_say("Henry Ward", "The lawyer is waiting on the north side of the island. Stay beside me, do not leave me.")

func _setup_gang() -> void:
	# Defenders hold the Port Umbra warehouse when work starts.
	var gangs: Node = _d.get("gangs")
	var posts := [Vector3(1900, 1.65, -80), Vector3(1924, 1.65, -80),
		Vector3(1900, 1.65, -110), Vector3(1924, 1.65, -110)]
	var members: Array = gangs.call("members", 4)
	for i in range(members.size()):
		var npc = members[i]
		npc.set("hp", 100.0)
		npc.set("ai_state", 0)
		var post: Vector3 = posts[i % posts.size()]
		(npc as Node3D).global_position = post
		npc.set("home_pos", post)
		npc.set("patrol_target", post)
		var vm = npc.get("visual_mesh")
		if vm != null:
			vm.visible = true
			vm.rotation_degrees.x = 0.0
			vm.position.y = 0.85
		var hm = npc.get("head_mesh")
		if hm != null:
			hm.visible = true
			hm.position = Vector3(0, 1.72, 0)
	_make_prop(GANG_CENTRE + Vector3(0, 0, 2), "bag")
	var tony = _spawn_actor(0, GANG_RETURN + Vector3(0, 0.25, 0),
		Color(0.85, 0.40, 1.0), "Tony Russo")
	_actors["return"] = tony
	_say("Tony Russo", "The warehouse guards have the bag. Take a weapon before you go.")

# ------------------------------------------------------------ objectives
func _objective_target() -> Vector3:
	match active_id():
		"delivery":
			match _stage:
				0: return DELIVERY_PICKUP
				1: return DELIVERY_DROP
				_: return DELIVERY_RECEIPT
		"race":
			return RACE_GATES[clampi(_step, 0, RACE_GATES.size() - 1)] \
				if _stage == 1 else RACE_START
		"chase":
			match _stage:
				0:
					var thief = _actors.get("thief")
					return (thief as Node3D).global_position \
						if is_instance_valid(thief) else THIEF_ROUTE[-1]
				1:
					return (_props[0] as Node3D).global_position \
						if not _props.is_empty() and is_instance_valid(_props[0]) \
						else CHASE_RETURN
				_: return CHASE_RETURN
		"escort":
			var vip = _actors.get("vip")
			if is_instance_valid(vip):
				var pp: Vector3 = _d.call("player_pos")
				if pp.distance_to((vip as Node3D).global_position) > 25.0:
					return (vip as Node3D).global_position
			return ESCORT_SAFEHOUSE
		"gang":
			return GANG_RETURN if _stage == 3 else GANG_CENTRE
	return Vector3.ZERO

func _objective_text() -> String:
	var target := _objective_target()
	var player_pos: Vector3 = _d.call("player_pos")
	var dist := int(Vector2(player_pos.x - target.x, player_pos.z - target.z).length())
	var secs := int(ceil(_timer))
	var arrow := _direction_arrow(target)
	match active_id():
		"delivery":
			match _stage:
				0: return "%s Harbor Island: collect crate from Marcus (%d m) — %d s" % [arrow, dist, secs]
				1: return "%s Desert Motel: deliver crate to Elena (%d m) — %d s" % [arrow, dist, secs]
				_: return "%s Port Umbra: give receipt to Sophia (%d m) — %d s" % [arrow, dist, secs]
		"race":
			if _stage == 0:
				return "%s Desert Highway: get a car at the gas station (%d m)" % [arrow, dist] % [arrow, dist, secs]
			return "%s Checkpoint %d/5 (%d m) — %d s" % [arrow, _step + 1, dist, secs]
		"chase":
			match _stage:
				0: return "%s Port Umbra: stop the thief (%d m) — %d s" % [arrow, dist, secs]
				1: return "%s Pick up the money bag (%d m)" % [arrow, dist]
				_: return "%s Umbra Dock: give the bag to Frank Doyle (%d m)" % [arrow, dist]
		"escort":
			var vip = _actors.get("vip")
			var hp := int(vip.get("hp")) if is_instance_valid(vip) else 0
			return "%s Harbor Island: walk Henry to his lawyer (%d m) — health %d" % [arrow, dist, hp]
		"gang":
			match _stage:
				0: return "%s Port Umbra warehouse: get inside (%d m)" % [arrow, dist]
				1: return "%s Drop the gang guards (%d/3) — the bag is here (%d m)" % [arrow, _step, dist]
				2: return "%s Take the money bag (%d m)" % [arrow, dist]
				_: return "%s Harbor Island: give bag to Tony (%d m) — %d s" % [arrow, dist, secs]
	return ""

func _refresh_objective() -> void:
	if not is_active():
		return
	_d.call("set_objective", _objective_text())
	var target := _objective_target()
	_beacon.global_position = target + Vector3(0, 15.0, 0)
	_beacon.visible = true
	if _beacon_ring:
		_beacon_ring.global_position = target + Vector3(0, 0.18, 0)
		_beacon_ring.visible = true
	if _beacon_label:
		var pp: Vector3 = _d.call("player_pos")
		var dist := int(Vector2(pp.x - target.x, pp.z - target.z).length())
		_beacon_label.text = "%s %d m" % [_direction_arrow(target), dist]
		_beacon_label.global_position = target + Vector3(0, 4.2, 0)
		_beacon_label.visible = dist > 7
	_update_route_dashes(target)
	# Gold = go/do, red = danger/escape, green = bring it back.
	var returning := (active_id() == "delivery" and _stage == 2) \
		or (active_id() == "chase" and _stage == 2)
	var danger := (active_id() == "chase" and _stage == 0) \
		or (active_id() == "gang" and _stage == 3)
	_set_beacon_color(Color(0.40, 0.95, 0.45) if returning else
		(Color(1.0, 0.35, 0.25) if danger else Color(1.0, 0.80, 0.20)))

func _update_route_dashes(target: Vector3) -> void:
	var pts := gps_route_points()
	if pts.size() < 3:
		return
	var idx := 0
	for seg in range(2):
		var a: Vector3 = pts[seg]
		var b: Vector3 = pts[seg + 1]
		var length := Vector2(b.x - a.x, b.z - a.z).length()
		var steps := int(length / 7.0)
		for i in range(steps):
			if idx >= _route_dashes.size():
				break
			var t := (float(i) + 0.5) / maxf(float(steps), 1.0)
			var pos := a.lerp(b, t)
			var d := _route_dashes[idx] as MeshInstance3D
			idx += 1
			# Only draw the near route (readable, cheap, no clutter far away).
			var pp: Vector3 = _d.call("player_pos")
			if Vector2(pos.x - pp.x, pos.z - pp.z).length() > 130.0:
				d.visible = false
				continue
			d.global_position = Vector3(pos.x, target.y + 0.32, pos.z)
			d.rotation.y = atan2(b.x - a.x, b.z - a.z)
			d.visible = true
	while idx < _route_dashes.size():
		(_route_dashes[idx] as MeshInstance3D).visible = false
		idx += 1

# ------------------------------------------------------------ condition
## Hard impacts wreck the package / the race car. Read-only on the
## vehicle (impact var + speed-drop); driving physics untouched.
func _update_condition(delta: float, what_ar: String) -> void:
	_impact_cd = maxf(0.0, _impact_cd - delta)
	var speed: float = _d.call("player_speed")
	var impact := 0.0
	var hs: Node = _d.get("hero_state")
	if hs != null:
		for key in ["active_car", "bike", "scooter"]:
			var veh = hs.get(key)
			if veh != null and is_instance_valid(veh) \
					and "last_wall_impact_speed" in veh:
				var v := float(veh.get("last_wall_impact_speed"))
				if v > _last_impact_seen + 0.5:
					impact = maxf(impact, v)
				_last_impact_seen = v
	if bool(_d.call("in_vehicle")) and _prev_speed > 13.0 \
			and speed < _prev_speed - 9.0:
		impact = maxf(impact, _prev_speed - speed)
	_prev_speed = speed
	if impact > 5.0 and _impact_cd <= 0.0:
		apply_impact(impact, what_ar)

## One hard impact against the carried package / race car.
func apply_impact(impact: float, what_ar: String) -> void:
	if not is_active() or impact <= 5.0:
		return
	_impact_cd = 1.0
	_condition = maxf(0.0, _condition - (impact - 4.0) * 3.5)
	_toast(_t("Hard hit! %s condition now %d%%", "! %s %d%%") % [_tr(what_ar), int(_condition)])
	_d.call("_log", "mission condition impact=%.1f -> %.0f" % [impact, _condition])
	if _condition <= 0.0:
		_fail(_t("%s was wrecked by impacts", "%s") % _tr(what_ar))

func _near(pos: Vector3, radius: float) -> bool:
	var pp: Vector3 = _d.call("player_pos")
	return Vector2(pp.x - pos.x, pp.z - pos.z).length() < radius

func _handover(pos: Vector3, radius: float, hint_ar: String) -> bool:
	if not _near(pos, radius):
		return false
	if not bool(_d.call("on_foot")):
		if not _warned.has(hint_ar):
			_warned[hint_ar] = true
			_toast(hint_ar)
		return false
	return true

# ------------------------------------------------------------ per-frame
func _process(delta: float) -> void:
	if _d == null:
		return
	_update_toasts(delta)
	_tick_t -= delta
	if _tick_t <= 0.0:
		_tick_t = 0.25
		_update_givers()
		_poll_dress()
		_update_marker_distances()
		_update_start_button()
	_update_standing(delta)
	if travel_card_open():
		return # card owns the screen; timer and stages pause
	if _briefing_id != "":
		var bm := _nearest_start()
		if bm.is_empty() or str(bm["id"]) != _briefing_id:
			_hide_briefing()
	if not is_active():
		return
	# Police bust ends any job (polled: no shared-file hook needed).
	var crime: Node = _d.get("crime")
	if crime != null and bool(crime.get("is_jailed")):
		_fail("Arrested during the job")
		return
	# Timers only where the premise has one: chase stages after the
	# tackle and the gang approach are not clock races.
	var timed := not ((active_id() == "chase" and _stage > 0) \
		or (active_id() == "gang" and _stage < 3) \
		or active_id() == "escort")
	if timed:
		_timer -= delta
		if _timer <= 0.0:
			_fail("Time ran out")
			return
	_beacon.rotate_y(delta * 1.6)
	_pulse_t += delta
	var pulse := 1.0 + sin(_pulse_t * 3.2) * 0.10
	_beacon.scale = Vector3(pulse, 1.0, pulse)
	if _beacon_ring:
		_beacon_ring.scale = Vector3.ONE * (1.0 + sin(_pulse_t * 3.2) * 0.07)
	_hud_t -= delta
	if _hud_t <= 0.0:
		_hud_t = 0.2
		_refresh_objective()
	if _carried != null and is_instance_valid(_carried):
		var pp: Vector3 = _d.call("player_pos")
		_carried.global_position = pp + Vector3(0.45, 0.55, 0)
		_carried.visible = bool(_d.call("on_foot"))
	match active_id():
		"delivery": _update_delivery(delta)
		"race": _update_race(delta)
		"chase": _update_chase(delta)
		"escort": _update_escort(delta)
		"gang": _update_gang(delta)
	if is_active():
		_maybe_show_travel_card() # stage moved to a new place

func _update_delivery(delta: float) -> void:
	match _stage:
		0:
			if _handover(DELIVERY_PICKUP, 3.0, "Get out and collect the crate yourself"):
				_stage = 1
				var samih = _actors.get("client")
				if is_instance_valid(samih):
					var prop = (samih as Node3D).get_node_or_null("ActorProp")
					if prop:
						prop.visible = false
				_carried = _make_prop(_d.call("player_pos"), "package")
				_say("Marcus Reed", "Take the crate, and mind the bumps. Elena Brooks is at the Desert Rose Motel.")
				_d.call("snd_pickup")
				_refresh_objective()
		1:
			_update_condition(delta, "The crate")
			if not is_active():
				return
			if _handover(DELIVERY_DROP, 3.0, "Get out and hand the crate to Elena Brooks yourself"):
				_stage = 2
				if _carried != null and is_instance_valid(_carried):
					_props.erase(_carried)
					_carried.queue_free()
					_carried = null
				_say("Elena Brooks", "Crate arrived safe, thank you. Take the receipt to Sophia Reed in Port Umbra.")
				_d.call("snd_pickup")
				_refresh_objective()
		2:
			if _handover(DELIVERY_RECEIPT, 3.4, "Get out and give the receipt to Sophia Reed"):
				_complete("Sophia Reed", "Receipt delivered, crate intact. Victor Hale will pay you back in the city.")

func _update_race(delta: float) -> void:
	if _stage == 0:
		if bool(_d.call("in_vehicle")) and _near(RACE_START, 40.0):
			_stage = 1
			_say("Danny Cole", "Good, the car is ready. Go!")
			_refresh_objective()
		return
	_update_condition(delta, "The car")
	if not is_active():
		return
	if not bool(_d.call("in_vehicle")):
		if not _warned.has("race_foot"):
			_warned["race_foot"] = true
			_say("Danny Cole", "You got out of the car? The clock is running, champ!")
		return
	_warned.erase("race_foot")
	var gate: Vector3 = RACE_GATES[_step]
	if _near(gate, 8.5):
		_step += 1
		_d.call("snd_pickup")
		if _step >= RACE_GATES.size():
			_complete("Danny Cole", "You broke the record! Nobody can believe it — the bet money is yours.")
		else:
			_toast(_t("Checkpoint %d/5 — keep going!", "%d/5 — !") % _step)
			_refresh_objective()

func _thief_down(how_ar: String) -> void:
	var thief = _actors.get("thief")
	if is_instance_valid(thief):
		thief.set("ai_state", 3) # KNOCKDOWN
		thief.set("state_timer", 30.0)
		thief.set("hp", maxf(float(thief.get("hp")), 25.0))
		var prop = (thief as Node3D).get_node_or_null("ActorProp")
		if prop:
			prop.visible = false
		_make_prop((thief as Node3D).global_position + Vector3(0.8, 0, 0), "bag")
	_stage = 1
	_toast(_t("%s! The bag is on the ground", "%s!") % _tr(how_ar))
	_refresh_objective()

func _update_chase(delta: float) -> void:
	var thief = _actors.get("thief")
	match _stage:
		0:
			if not is_instance_valid(thief):
				return
			var hp := float(thief.get("hp"))
			if hp < _thief_prev_hp - 45.0: # a gunshot, not a tackle
				_warned["thief_shot"] = true
				if int(thief.get("ai_state")) == 3 or hp <= 0.0:
					_fail("You killed the thief! Frank Doyle wanted the bag, not a body")
					return
				_say("Frank Doyle", "Don't kill him, son! Just take him down!")
			_thief_prev_hp = hp
			if int(thief.get("ai_state")) == 2:
				thief.set("ai_state", 0) # he keeps running, doesn't brawl
			_thief_t += delta
			# He tires: fresh legs early, catchable later.
			var pace := 6.6 if _thief_t < 25.0 else 5.2
			if _thief_t >= 25.0 and not _warned.has("thief_tired"):
				_warned["thief_tired"] = true
				_toast("The thief is tiring and slowing — this is your chance!")
			thief.set("speed", pace / 0.65)
			var node := thief as Node3D
			var wp: Vector3 = THIEF_ROUTE[_thief_route_i]
			if node.global_position.distance_to(wp) < 4.0:
				if _thief_route_i >= THIEF_ROUTE.size() - 1:
					_fail("The thief reached his hideout and vanished with the bag")
					return
				_thief_route_i += 1
				wp = THIEF_ROUTE[_thief_route_i]
			# Flee steering: toward the hideout, biased away from you.
			var pp: Vector3 = _d.call("player_pos")
			var away := node.global_position - pp
			away.y = 0.0
			var target := wp
			if away.length() < 16.0 and away.length() > 0.1:
				target = wp + away.normalized() * 7.0
			target.y = THIEF_SPAWN.y
			thief.set("patrol_target", target)
			thief.set("home_pos", target)
			if pp.distance_to(node.global_position) < 2.3 \
					and bool(_d.call("on_foot")):
				_thief_down("You took the thief down")
		1:
			if not _props.is_empty() and is_instance_valid(_props[0]) \
					and _handover((_props[0] as Node3D).global_position, 2.6,
						"Get out and grab the bag yourself"):
				_carried = _props[0]
				_stage = 2
				_toast("Bag recovered! Travel to Umbra Dock and give it to Frank Doyle")
				_d.call("snd_pickup")
				_refresh_objective()
		2:
			if _handover(CHASE_RETURN, 3.4, "Get out and give the bag to Frank Doyle"):
				_complete("Frank Doyle", "The rent money is back! Thank you, my friend.")

func _update_escort(delta: float) -> void:
	var vip = _actors.get("vip")
	if not is_instance_valid(vip):
		return
	if int(vip.get("ai_state")) == 3:
		_fail("Henry Ward is down!")
		return
	if int(vip.get("ai_state")) == 2:
		vip.set("ai_state", 0) # he cowers/follows, never brawls
	var vip_node := vip as Node3D
	var pp: Vector3 = _d.call("player_pos")
	var dist_player := pp.distance_to(vip_node.global_position)
	# He walks with you: follows at a respectful distance, stops and
	# calls out if you run off, and is exposed if you abandon him.
	if dist_player > 55.0:
		_vip_abandon_t += delta
		if _vip_abandon_t > 6.0 and not _warned.has("vip_alone"):
			_warned["vip_alone"] = true
			_say("Henry Ward", "Where are you?! I'm alone here!")
		if _vip_abandon_t > 20.0:
			_fail("You left Henry Ward alone; he fled in fear")
			return
	else:
		_vip_abandon_t = 0.0
		_warned.erase("vip_alone")
	if dist_player > 18.0:
		vip.set("speed", 0.0)
		vip.set("patrol_target", vip_node.global_position)
		if not _warned.has("vip_wait"):
			_warned["vip_wait"] = true
			_say("Henry Ward", "Wait for me! I can't run after you.")
	elif dist_player > 3.2:
		_warned.erase("vip_wait")
		vip.set("speed", 3.6 / 0.65)
		var target := pp
		target.y = vip_node.global_position.y
		vip.set("patrol_target", target)
		vip.set("home_pos", target)
	else:
		vip.set("speed", 0.0)
		vip.set("patrol_target", vip_node.global_position)
	# Ambushes at street progress points, not on a magic timer: they
	# run in from side streets ahead of the VIP.
	var thresholds := [-2140.0, -2200.0, -2260.0] # island west loop
	if _waves_done < thresholds.size() \
			and vip_node.global_position.z < thresholds[_waves_done]:
		_waves_done += 1
		for i in range(2):
			var pos := vip_node.global_position + Vector3(
				-20.0 if i == 0 else 12.0, 0, -16.0 + float(i) * 8.0)
			pos.y = vip_node.global_position.y
			var attacker = _spawn_actor(4, pos, Color(0.55, 0.20, 0.75),
				"Attacker", "", false)
			attacker.set("speed", 5.4)
			_attackers.append(attacker)
		_say("Henry Ward", "That's them! They're coming for me — protect me!")
		_d.call("_log", "escort ambush %d at vip z=%.0f" % [
			_waves_done, vip_node.global_position.z])
	# Attackers hunt the VIP until the player engages them.
	for a in _attackers:
		if not is_instance_valid(a) or int(a.get("ai_state")) == 3:
			continue
		if int(a.get("ai_state")) != 0:
			continue # engaged with the player (crime ATTACK)
		var node := a as Node3D
		a.set("patrol_target", vip_node.global_position)
		a.set("home_pos", vip_node.global_position)
		if node.global_position.distance_to(vip_node.global_position) < 1.9:
			a.set("patrol_target", node.global_position)
			var cd := float(a.get("attack_cd")) - delta
			a.set("attack_cd", cd)
			if cd <= 0.0:
				a.set("attack_cd", 1.2)
				var crime: Node = _d.get("crime")
				crime.call("_damage_npc", vip, 7.0)
				_toast(_t("Henry Ward is being attacked! Health %d", "! %d") % int(vip.get("hp")))
				if int(vip.get("ai_state")) == 3:
					_fail("Henry Ward is down!")
					return
	if vip_node.global_position.distance_to(ESCORT_SAFEHOUSE + Vector3(0, 0.25, 0)) < 6.0 \
			and dist_player < 10.0 and bool(_d.call("on_foot")):
		# He stays with the lawyer; both remain in the world.
		_standing[vip] = ESCORT_SAFEHOUSE + Vector3(-1.5, 0.25, 0)
		_complete("The Lawyer", "The witness arrived safe. This case will turn on them now. Thank you.")

func _update_gang(delta: float) -> void:
	match _stage:
		0:
			if _near(GANG_CENTRE, 34.0):
				_stage = 1
				_arrived = true
				var gangs: Node = _d.get("gangs")
				gangs.call("make_hostile", 4, "Gang guards spotted you at the warehouse!")
				_refresh_objective()
		1:
			pass # KOs counted in on_npc_damaged
		2:
			if _handover(GANG_CENTRE + Vector3(0, 0, 2), 3.0,
					"Get out and grab the bag yourself"):
				if not _props.is_empty() and is_instance_valid(_props[0]):
					_carried = _props[0]
				_stage = 3
				_timer = 120.0 # police response window for the escape
				_d.call("report_crime", 2, "Robbed the gang warehouse", "gang_bag", 1.0)
				_say("Tony Russo", "Police are moving! Travel to Harbor Island and give me the bag there.")
				_refresh_objective()
		3:
			if _handover(GANG_RETURN, 4.0, "Get out and give the bag to Tony Russo"):
				var crime: Node = _d.get("crime")
				if crime != null:
					crime.set("wanted_level", 0) # escaped to Harbor Island
					crime.set("wanted_cooldown", 0.0)
				_complete("Tony Russo", "The bag is back and the gang learned its lesson. Our account is closed.")
