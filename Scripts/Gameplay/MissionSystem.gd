extends Node3D
## Program 3 / Phase B — starter mission set.
## Program 4 / Phase D — unlock chain, Arabic briefings, MapSystem +
## 50 collectibles, shared progress save (format unchanged).
##
## Program 5 / Item 4 — MISSIONS REALISM (Ashraf: «المهام غير واقعيه»).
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
const SAVE_PATH := "user://motorunner_progress.json"

# Chain order = array order: each mission unlocks the next.
# pos = where the giver stands (map pin + marker ring + actor).
const MISSIONS := [
	{"id": "delivery", "name_ar": "شحنة الحاج محمود", "giver_ar": "الحاج محمود",
		"pos": Vector3(568, 0, -192), "reward": 450, "bonus_max": 150, "time": 180.0,
		"color": Color(0.45, 0.85, 0.45), "difficulty_ar": "سهلة ★",
		"brief_ar": "الحاج محمود: «يا ابني، ابن أخويا سامح مستنيك عند الناصية الشمالية الغربية بطرد قطع غيار، والست أم كريم مستنياه جنوباً قبل ما تقفل الورشة.»\nأنت: «والطرد ده فيه إيه يا حاج؟»\nالحاج محمود: «قطع حساسة، خبطه جامدة تبوّظه. سلّمه بنفسك وهات لي الإيصال، وأنا أظبطك.»",
		"objective_ar": "استلم الطرد من سامح، سلّمه لأم كريم جنوباً، وارجع بالإيصال للحاج محمود.",
		"fail_ar": "يفشل لو: انتهى الوقت، اتبوّظ الطرد من الخبطات، أو اتقبض عليك."},
	{"id": "race", "name_ar": "سباق كريم الميكانيكي", "giver_ar": "كريم الميكانيكي",
		"pos": Vector3(550, 0, -252), "reward": 700, "bonus_max": 250, "time": 110.0,
		"color": Color(0.35, 0.65, 1.0), "difficulty_ar": "متوسطة ★★",
		"brief_ar": "كريم: «الشباب عاملين رهان على رقمّي حوالين المربع ده، وأنا عربيتي في الورشة. هات عربية واكسر الرقم.»\nأنت: «والشرطة؟»\nكريم: «لو شافوك واتقبض عليك، الرهان راح. ومتكسّرش العربية، دي مش بتاعتك!»",
		"objective_ar": "هات عربية وعدّي البوابات الخمس حوالين المربع وارجع لخط النهاية عند كريم.",
		"fail_ar": "يفشل لو: انتهى الوقت، اتكسّرت العربية، أو اتقبض عليك."},
	{"id": "chase", "name_ar": "شنطة عم رضا", "giver_ar": "عم رضا صاحب الكشك",
		"pos": Vector3(568, 0, -164), "reward": 800, "bonus_max": 200, "time": 100.0,
		"color": Color(1.0, 0.65, 0.25), "difficulty_ar": "متوسطة ★★",
		"brief_ar": "عم رضا: «حرامي! خطف شنطة الفلوس من الكشك وجرى جنوباً! دي فلوس الإيجار يا ابني.»\nأنت: «شفته رايح فين؟»\nعم رضا: «هيحاول يوصل لمخبأه عند الناصية الجنوبية الغربية. اطرحه وخد الشنطة، بس ما تقتلوش!»",
		"objective_ar": "الحق اللص واطرحه قبل ما يوصل لمخبأه، خد الشنطة وارجع بيها لعم رضا.",
		"fail_ar": "يفشل لو: اللص وصل لمخبأه، قتلته، أو اتقبض عليك."},
	{"id": "escort", "name_ar": "حماية الشاهد", "giver_ar": "عم صابر الشاهد",
		"pos": Vector3(568, 0, -228), "reward": 1200, "bonus_max": 300, "time": 300.0,
		"color": Color(0.45, 0.95, 0.90), "difficulty_ar": "صعبة ★★★",
		"brief_ar": "عم صابر: «أنا شاهد في قضية كبيرة، وناس العصابة عايزين يسكتوني قبل ما أوصل للمحامي جنوباً.»\nأنت: «نركب عربية ونخلص؟»\nعم صابر: «لأ، العربية هتلفت النظر. نمشي على رجلينا وانت جنبي، ما تسيبنيش لوحدي.»",
		"objective_ar": "امشِ جنب عم صابر لحد مكتب المحامي جنوباً واحمه من المهاجمين.",
		"fail_ar": "يفشل لو: سقط عم صابر، سيبته لوحده مدة طويلة، أو اتقبض عليك."},
	{"id": "gang", "name_ar": "حساب قديم", "giver_ar": "أبو سامي صاحب الورشة",
		"pos": Vector3(550, 0, -152), "reward": 1700, "bonus_max": 400, "time": 300.0,
		"color": Color(0.85, 0.40, 1.0), "difficulty_ar": "صعبة جداً ★★★★",
		"brief_ar": "أبو سامي: «العصابة البنفسجية بياخدوا إتاوة من كل ورشة، وامبارح خدوا شنطة فلوسي وحاطينها في قلب حيّهم غرباً.»\nأنت: «وعايزني أدخل أجيبها؟»\nأبو سامي: «أسقط اللي بيحرسوها، خد الشنطة وارجع لي. بس خلي بالك، أول ما تاخدها الشرطة هتتحرك.»",
		"objective_ar": "ادخل حي العصابة البنفسجية، أسقط 3 من حراسها، خد شنطة الفلوس وارجع لأبو سامي.",
		"fail_ar": "يفشل لو: اتقبض عليك، سقطت، أو انتهى وقت الهرب بعد أخد الشنطة."},
]


# Program 7: English-primary mission text (global-standard briefings).
# Arabic originals stay in MISSIONS; _mfield() picks via Localization.
const MISSION_EN := {
	"delivery": {"name": "Haj Mahmoud's Shipment", "giver": "Haj Mahmoud",
		"difficulty": "Easy \u2605",
		"brief": "Haj Mahmoud: \"My nephew Samih is waiting at the north-west corner with a crate of spare parts. Um Karim needs it down south before her workshop closes.\"\nYou: \"What's in the crate, Haj?\"\nHaj Mahmoud: \"Sensitive parts. One hard hit and they're scrap. Deliver it yourself, bring me the receipt, and I'll make it worth your while.\"",
		"objective": "Pick up the crate from Samih, deliver it to Um Karim in the south, then return the receipt to Haj Mahmoud.",
		"fail": "Fails if: time runs out, the crate is wrecked by impacts, or you get arrested."},
	"race": {"name": "Karim's Street Race", "giver": "Karim the Mechanic",
		"difficulty": "Medium \u2605\u2605",
		"brief": "Karim: \"The boys bet nobody can beat my time around this block, and my car is in the shop. Grab a car and break the record.\"\nYou: \"And the police?\"\nKarim: \"Get busted and the bet is gone. And don't wreck the car — it isn't yours!\"",
		"objective": "Get a car, clear all five checkpoints around the block, and finish back at Karim.",
		"fail": "Fails if: time runs out, the car is wrecked, or you get arrested."},
	"chase": {"name": "Uncle Reda's Money Bag", "giver": "Uncle Reda, Kiosk Owner",
		"difficulty": "Medium \u2605\u2605",
		"brief": "Uncle Reda: \"Thief! He snatched the money bag from my kiosk and ran south — that's the rent money!\"\nYou: \"Where is he headed?\"\nUncle Reda: \"His hideout, south-west corner. Take him down and bring the bag back — but don't kill him!\"",
		"objective": "Chase the thief down before he reaches his hideout, recover the bag, and return it to Uncle Reda.",
		"fail": "Fails if: the thief reaches his hideout, you kill him, or you get arrested."},
	"escort": {"name": "Protect the Witness", "giver": "Uncle Sabir, the Witness",
		"difficulty": "Hard \u2605\u2605\u2605",
		"brief": "Uncle Sabir: \"I'm a witness in a big case, and the gang wants me silent before I reach my lawyer in the south.\"\nYou: \"Shall we take a car?\"\nUncle Sabir: \"No — a car draws attention. We walk, and you stay at my side. Don't leave me alone.\"",
		"objective": "Walk with Uncle Sabir to the lawyer's office in the south and protect him from attackers.",
		"fail": "Fails if: Uncle Sabir goes down, you abandon him for too long, or you get arrested."},
	"gang": {"name": "Old Scores", "giver": "Abu Sami, Workshop Owner",
		"difficulty": "Very Hard \u2605\u2605\u2605\u2605",
		"brief": "Abu Sami: \"The purple gang shakes down every workshop on the street. Yesterday they took my money bag and stashed it in the heart of their turf, west of here.\"\nYou: \"You want me to walk in and take it back?\"\nAbu Sami: \"Drop the guards, grab the bag, and run. The moment you take it, the police will move.\"",
		"objective": "Enter the purple gang's turf, drop 3 of its guards, take the money bag, and return to Abu Sami.",
		"fail": "Fails if: you get arrested, you go down, or the escape timer runs out after grabbing the bag."},
}

# Authored stage locations (all previously proven reachable streets).
const DELIVERY_PICKUP := Vector3(538, 0, -150)   # Samih, NW corner
const DELIVERY_DROP := Vector3(568, 0, -292)     # Um Karim, south sidewalk
const RACE_GATES := [Vector3(450, 0, -252), Vector3(450, 0, -152),
	Vector3(550, 0, -152), Vector3(550, 0, -222), Vector3(550, 0, -252)]
const THIEF_SPAWN := Vector3(566, 0.25, -170)
const THIEF_ROUTE := [Vector3(550, 0.25, -206), Vector3(538, 0.25, -252),
	Vector3(500, 0.25, -292), Vector3(450, 0.25, -292)] # last = hideout
const ESCORT_SAFEHOUSE := Vector3(568, 0, -322)  # lawyer's office, south
const GANG_CENTRE := Vector3(461, 0, -76)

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
	"الحاج محمود": "Haj Mahmoud", "كريم الميكانيكي": "Karim the Mechanic",
	"عم رضا": "Uncle Reda", "عم صابر": "Uncle Sabir", "أبو سامي": "Abu Sami",
	"سامح": "Samih", "أم كريم": "Um Karim", "المحامي": "The Lawyer",
	"اللص": "The Thief", "مهاجم": "Attacker", "صاحب الشغل": "The Boss", "الراجل": "The Man",
	"إيه ده؟! أنا صاحب الشغل، ركّز!": "Hey! I'm the one paying you — focus!",
	"تمام! الشنطة في قلب الحي، خدها واجري.": "Good! The bag is in the heart of the turf — grab it and run.",
	"سامح مستنيك عند الناصية الشمالية الغربية، متتأخرش عليه.": "Samih is waiting at the north-west corner. Don't keep him waiting.",
	"البوابات حوالين المربع، وخط النهاية عندي هنا. ورّينا سواقتك!": "Checkpoints around the block, finish line right here. Show us your driving!",
	"أهو بيجري جنوباً! الحقوه قبل ما يوصل لمخبأه!": "There he goes, running south! Catch him before his hideout!",
	"المحامي مستنينا جنوباً. خليك جنبي ومتسيبنيش.": "The lawyer is waiting south. Stay beside me, don't leave me.",
	"حيّهم غرباً، والشنطة في قلب الحي. خد سلاحك قبل ما تروح.": "Their turf is west, bag in the middle. Take a weapon before you go.",
	"خد الطرد، وأوعى تخبطه. أم كريم مستنياك جنوباً.": "Take the crate, and mind the bumps. Um Karim waits south.",
	"وصل الطرد سليم، تسلم إيدك. خد الإيصال للحاج محمود.": "Crate arrived safe, bless you. Take the receipt to Haj Mahmoud.",
	"الإيصال وصل والطرد سليم. انت راجل يعتمد عليه.": "Receipt delivered, crate intact. You're a man who can be relied on.",
	"تمام، العربية جاهزة. انطلق!": "Good, the car is ready. Go!",
	"انت نزلت من العربية؟ الوقت بيجري يا بطل!": "You got out of the car? The clock is running, champ!",
	"كسرت الرقم! الشباب مش مصدقين، والرهان بتاعك.": "You broke the record! The boys can't believe it — the bet is yours.",
	"ما تقتلوش يا ابني! اطرحه بس!": "Don't kill him, son! Just take him down!",
	"فلوس الإيجار رجعت! ربنا يخليك يا ابني.": "The rent money is back! God bless you, son.",
	"انت فين؟! أنا لوحدي هنا!": "Where are you?! I'm alone here!",
	"استناني! مش هقدر أجري وراك.": "Wait for me! I can't run after you.",
	"دول هما! جايين عليّا، احميني!": "That's them! They're coming for me — protect me!",
	"وصل الشاهد سالم. القضية دي هتتقلب عليهم، شكراً ليك.": "The witness arrived safe. This case will turn on them now. Thank you.",
	"الشرطة اتحركت! ارجع لي بسرعة وادخل الورشة.": "Police are moving! Get back here fast, into the workshop.",
	"الشنطة رجعت والعصابة اتعلمت الدرس. حسابنا اتقفل.": "The bag is back and the gang learned its lesson. Our account is closed.",
	"سيبت الشغل في نصه": "You abandoned the job",
	"سقطت أثناء المهمة": "You went down during the job",
	"قتلت اللص! عم رضا كان عايز الشنطة مش جريمة": "You killed the thief! Uncle Reda wanted the bag, not a body",
	"اتقبض عليك أثناء المهمة": "Arrested during the job",
	"انتهى الوقت": "Time ran out",
	"اللص وصل لمخبأه واختفى بالشنطة": "The thief reached his hideout and vanished with the bag",
	"سقط عم صابر!": "Uncle Sabir is down!",
	"سيبت عم صابر لوحده فهرب وخاف يكمل": "You left Uncle Sabir alone; he fled in fear",
	"اللص تعب وسرعته قلّت — دي فرصتك!": "The thief is tiring and slowing — this is your chance!",
	"خدت الشنطة! ارجع بيها لعم رضا عند الكشك": "Bag recovered! Return it to Uncle Reda at the kiosk",
	"طرحته أرضاً": "You took him down", "طرحت اللص أرضاً": "You took the thief down",
	"انزل من العربية واستلم الطرد بنفسك": "Get out and collect the crate yourself",
	"انزل وسلّم الطرد لأم كريم بنفسك": "Get out and hand the crate to Um Karim yourself",
	"انزل وادّي الإيصال للحاج محمود": "Get out and give the receipt to Haj Mahmoud",
	"انزل وخد الشنطة بنفسك": "Get out and grab the bag yourself",
	"انزل وادّي الشنطة لعم رضا": "Get out and give the bag to Uncle Reda",
	"انزل وادخل الورشة بالشنطة": "Get out and bring the bag into the workshop",
	"الطرد": "The crate", "العربية": "The car",
}
func _tr(s: String) -> String:
	return _t(str(_LINE_EN.get(s, s)), s)

func _mfield(m: Dictionary, key: String) -> String:
	var en: Dictionary = MISSION_EN.get(str(m.get("id", "")), {})
	return _t(str(en.get(key, m.get(key + "_ar", ""))), str(m.get(key + "_ar", "")))

var map_system: Node3D = null
var story: Node3D = null # Program 6 Phase 9 campaign layer

func setup(director: Node3D) -> void:
	_d = director
	var found_ids := _load_progress()
	for m in MISSIONS:
		_build_start_marker(m)
	_build_beacon()
	_build_briefing_panel()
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
		# P8-B1: giver + mission name on the floating label.
		label.text = "★ %s%s\n%s" % [_mfield(m, "giver"), suffix, _mfield(m, "name")]
		label.modulate = col
		# P8-B1: beam only for the available next mission start.
		var beam: MeshInstance3D = e.get("beam")
		if beam:
			beam.visible = not _completed_ids.has(id) and is_unlocked(id)
			var bmat := beam.material_override as StandardMaterial3D
			if bmat:
				var gold := Color(1.0, 0.80, 0.22)
				bmat.albedo_color = Color(gold.r, gold.g, gold.b, 0.30)
				bmat.emission = gold
		if not _completed_ids.has(id) and is_unlocked(id):
			label.modulate = Color(1.0, 0.85, 0.30)


## P8-B1: floating giver label carries live distance (4 Hz).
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
		var dist := int(Vector2(pp.x - pos.x, pp.z - pos.z).length())
		var suffix := ""
		if _completed_ids.has(str(m["id"])):
			suffix = " ✓"
		elif not is_unlocked(str(m["id"])):
			suffix = " 🔒"
		label.text = "★ %s%s\n%s — %d m" % [_mfield(m, "giver"), suffix,
			_mfield(m, "name"), dist]
		var ring: MeshInstance3D = e.get("ring")
		if ring:
			var pulse := 1.0 + sin(Time.get_ticks_msec() * 0.004) * 0.12
			ring.scale = Vector3(pulse, 1.0, pulse)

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
	label.position = Vector3(0, 3.6, 0)
	label.font_size = 84
	label.pixel_size = 0.010
	label.modulate = color
	label.outline_size = 14
	label.outline_modulate = Color(0, 0, 0, 0.9)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.visibility_range_end = 260.0
	node.add_child(label)
	ring.visibility_range_end = 160.0
	# P8-B1: tall gold beam over the available mission START, visible
	# across the district like the objective beam.
	var beam := MeshInstance3D.new()
	beam.name = "MissionStartBeam"
	var bm := CylinderMesh.new()
	bm.top_radius = 0.55
	bm.bottom_radius = 1.05
	bm.height = 42.0
	bm.radial_segments = 12
	beam.mesh = bm
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(color.r, color.g, color.b, 0.20)
	bmat.emission_enabled = true
	bmat.emission = color
	bmat.emission_energy_multiplier = 1.7
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	beam.material_override = bmat
	beam.position.y = 21.0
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
	_brief_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_brief_panel.position = Vector2(-330, -505)
	_brief_panel.custom_minimum_size = Vector2(660, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.07, 0.12, 0.94)
	sb.border_color = Color(1.0, 0.82, 0.25)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(18)
	_brief_panel.add_theme_stylebox_override("panel", sb)
	_brief_panel.visible = false
	layer.add_child(_brief_panel)
	_brief_lbl = Label.new()
	_brief_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_brief_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_brief_lbl.add_theme_font_size_override("font_size", 19)
	_brief_lbl.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	_brief_panel.add_child(_brief_lbl)

func _show_briefing(m: Dictionary) -> void:
	_briefing_id = str(m["id"])
	_brief_lbl.text = _t("%s — %s\n%s\n\nOBJECTIVE: %s\n%s\nREWARD: %d CR + performance bonus up to %d CR   •   %s\n\n[G] Start job        [B] Not now",
		"%s — %s\n%s\n\nالهدف: %s\n%s\nالمكافأة: %d CR + مكافأة أداء لحد %d CR   •   الصعوبة: %s\n\n[G] ابدأ الشغل        [B] مش دلوقتي") % [
		_mfield(m, "name"), _mfield(m, "giver"), _mfield(m, "brief"),
		_mfield(m, "objective"), _mfield(m, "fail"), int(m["reward"]),
		int(m["bonus_max"]), _mfield(m, "difficulty")]
	_brief_panel.visible = true
	_d.call("audio_call", ["play_ui"], {1: ["click"]})

func _hide_briefing() -> void:
	_briefing_id = ""
	if _brief_panel:
		_brief_panel.visible = false

func _build_beacon() -> void:
	# Program 7: tall vertical light beam (visible across the district,
	# like the reference) + ground ring + floating distance readout.
	_beacon = MeshInstance3D.new()
	_beacon.name = "GameplayMissionBeacon"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.55
	cyl.bottom_radius = 1.55
	cyl.height = 44.0
	cyl.radial_segments = 18
	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beacon_mat.emission_enabled = true
	_beacon_mat.emission_energy_multiplier = 2.2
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
	_beacon_label.font_size = 96
	_beacon_label.pixel_size = 0.010
	_beacon_label.modulate = Color(1.0, 0.88, 0.40)
	_beacon_label.outline_size = 16
	_beacon_label.outline_modulate = Color(0, 0, 0, 0.9)
	_beacon_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_beacon_label.no_depth_test = true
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
		_beacon_mat.albedo_color = Color(c.r, c.g, c.b, 0.22)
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
# P8-5: the old dress was ONE solid box (0.46x0.58x0.30) buried in
# the torso — only its sides poked out as two light-blue slabs
# (Ashraf photo), plus a slab cap, and neither had a visibility
# range, so they floated when the body LOD hid. Now: thin front/back
# vest panels on the torso surface + shoulder straps + reflective
# stripe, a domed cap with brim, all LOD-matched to the body.
func _dress_part(node: Node3D, mesh: Mesh, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 90.0
	node.add_child(mi)
	return mi

func _dress_actor(npc, vest: Color, name_ar: String, prop: String = "") -> void:
	var node := npc as Node3D
	var vm := StandardMaterial3D.new()
	vm.albedo_color = vest
	vm.roughness = 0.8
	var stripe := StandardMaterial3D.new()
	stripe.albedo_color = Color(0.92, 0.94, 0.96)
	stripe.roughness = 0.4
	stripe.metallic = 0.3
	for sz in [-1.0, 1.0]: # front / back panels hugging the torso
		var panel := BoxMesh.new()
		panel.size = Vector3(0.40, 0.54, 0.035)
		_dress_part(node, panel, vm, Vector3(0, 1.10, sz * 0.185))
		var band := BoxMesh.new()
		band.size = Vector3(0.41, 0.07, 0.040)
		_dress_part(node, band, stripe, Vector3(0, 1.02, sz * 0.187))
	for sx in [-0.13, 0.13]: # shoulder straps joining the panels
		var strap := BoxMesh.new()
		strap.size = Vector3(0.09, 0.035, 0.40)
		_dress_part(node, strap, vm, Vector3(sx, 1.39, 0))
	# Domed cap + brim (was a floating slab box).
	var dome := SphereMesh.new()
	dome.radius = 0.150
	dome.height = 0.20
	dome.radial_segments = 14
	dome.rings = 7
	var cap_mi := _dress_part(node, dome, vm, Vector3(0, 1.71, 0))
	cap_mi.scale = Vector3(1.0, 0.78, 1.05)
	var brim := CylinderMesh.new()
	brim.top_radius = 0.13
	brim.bottom_radius = 0.13
	brim.height = 0.018
	brim.radial_segments = 14
	var brim_mi := _dress_part(node, brim, vm, Vector3(0, 1.68, -0.15))
	brim_mi.scale = Vector3(1.15, 1.0, 1.5)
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
	label.visibility_range_end = 90.0
	label.position = Vector3(0, 2.32, 0)
	label.font_size = 52
	label.pixel_size = 0.0058
	label.modulate = Color(1.0, 0.96, 0.85)
	label.outline_size = 10
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	node.add_child(label)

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
	if is_active() or _briefing_id != "":
		return ""
	if story != null:
		var sp := str(story.call("prompt_text"))
		if sp != "":
			return sp
	var m := _nearest_start()
	if m.is_empty():
		return ""
	if not is_unlocked(str(m["id"])):
		var idx := _mission_index(str(m["id"]))
		return _t("🔒 %s won't work with you yet — finish \"%s\" first",
			"🔒 %s مش هيشتغل معاك لسه — خلّص «%s» الأول") % [
			_mfield(m, "giver"), _mfield(MISSIONS[idx - 1], "name")]
	if str(m["id"]) == _last_failed_id:
		return _t("[G] Retry: %s — %s", "[G] حاول تاني: %s — %s") % [
			_mfield(m, "name"), _mfield(m, "giver")]
	if _completed_ids.has(str(m["id"])):
		return _t("[G] Talk to %s — \"%s\" (replay)", "[G] كلّم %s — «%s» (تتعاد)") % [
			_mfield(m, "giver"), _mfield(m, "name")]
	return _t("[G] Talk to %s — %s (%s)", "[G] كلّم %s — %s (%s)") % [
		_mfield(m, "giver"), _mfield(m, "name"), _mfield(m, "difficulty")]

func try_interact() -> bool:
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
		_d.call("feedback", prompt_text())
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
		_d.call("feedback", _t("Finish the job in hand first, or press [B] to abandon it",
			"خلّص الشغل اللي في إيدك الأول أو اضغط [B] للإلغاء"))
		return false
	if not force and not is_unlocked(id):
		var idx := _mission_index(id)
		if idx > 0:
			_d.call("feedback", _t("🔒 Too early for this job — finish \"%s\" first",
				"🔒 لسه بدري على الشغل ده — خلّص «%s» الأول") %
				_mfield(MISSIONS[idx - 1], "name"))
		return false
	_hide_briefing()
	var m := _mission(id)
	if m.is_empty():
		return false
	_active = m.duplicate()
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
	return true

func abandon() -> void:
	if is_active():
		_fail("سيبت الشغل في نصه")
	elif story != null:
		story.call("abandon")

func on_player_down() -> void:
	if is_active():
		_fail("سقطت أثناء المهمة")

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
			_fail(_t("You attacked %s and he went down!", "اعتدت على %s وسقط!") % _tr(_role_name_ar(role)))
		elif not _warned.has("hit_" + role):
			_warned["hit_" + role] = true
			_say(_role_name_ar(role), "إيه ده؟! أنا صاحب الشغل، ركّز!")
		return
	match active_id():
		"chase":
			if npc == _actors.get("thief") and ko and _stage == 0:
				# A >45 hp single hit is a gunshot/headshot, not a tackle.
				if _thief_prev_hp - float(npc.get("hp")) > 45.0:
					_warned["thief_shot"] = true
					_fail("قتلت اللص! عم رضا كان عايز الشنطة مش جريمة")
				else:
					_thief_down("طرحته أرضاً")
		"gang":
			if int(npc.get("faction")) == 4 and ko and _stage <= 1:
				_step += 1
				_toast(_t("Dropped %d of 3 gang guards", "أسقطت %d من 3 من حراس العصابة") % _step)
				if _step >= 3 and _stage == 1:
					_stage = 2
					_say("أبو سامي", "تمام! الشنطة في قلب الحي، خدها واجري.")
					_refresh_objective()

func _role_name_ar(role: String) -> String:
	match role:
		"client": return "سامح"
		"drop": return "أم كريم"
		"vip": return "عم صابر"
		"lawyer": return "المحامي"
		"giver": return str(_active.get("giver_ar", "صاحب الشغل"))
	return "الراجل"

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
		"اكتملت مهمة %s! الأجر %d CR + مكافأة أداء %d CR") % [done_name, base + bonus, base, bonus]
		if _t("en", "ar") == "en" else
		"اكتملت مهمة %s! الأجر %d CR + مكافأة أداء %d CR" % [name_ar, base, bonus])
	_show_reward_banner()
	var idx := _mission_index(done_id)
	if idx >= 0 and idx + 1 < MISSIONS.size():
		var nxt: Dictionary = MISSIONS[idx + 1]
		_toast(_t("🔓 New job with %s: \"%s\" — marked on the map [M]",
			"🔓 شغل جديد عند %s: «%s» — مكانه على الخريطة [M]") % [
			_mfield(nxt, "giver"), _mfield(nxt, "name")])
	elif idx == MISSIONS.size() - 1:
		_toast(_t("🏆 All jobs done! The city's golden collectibles remain",
			"🏆 خلّصت كل الشغل! تبقّى جمع الأهداف الذهبية في المدينة"))
	_d.call("add_cash", base + bonus) # no toast: the queue owns the slot
	_d.call("snd_stinger", "mission_complete")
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
	_toast((_t("MISSION FAILED — %s: %s. Return to the giver and press [G] to retry.",
		"فشلت مهمة %s: %s — ارجع لصاحب الشغل واضغط [G] للمحاولة تاني") % [fail_name, _tr(msg_ar)])
		if _t("en", "ar") == "en" else
		"فشلت مهمة %s: %s — ارجع لصاحب الشغل واضغط [G] للمحاولة تاني" % [name_ar, msg_ar])
	_d.call("snd_stinger", "mission_fail")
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
			_t("MISSION PASSED", "اكتملت المهمة"),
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
	var samih = _spawn_actor(0, DELIVERY_PICKUP + Vector3(0, 0.25, 0),
		Color(0.30, 0.55, 0.85), "سامح", "package")
	var um = _spawn_actor(0, DELIVERY_DROP + Vector3(0, 0.25, 0),
		Color(0.75, 0.35, 0.55), "أم كريم")
	_actors["client"] = samih
	_actors["drop"] = um
	_say("الحاج محمود", "سامح مستنيك عند الناصية الشمالية الغربية، متتأخرش عليه.")

func _setup_race() -> void:
	_stage = 1 if bool(_d.call("in_vehicle")) else 0
	_say("كريم الميكانيكي", "البوابات حوالين المربع، وخط النهاية عندي هنا. ورّينا سواقتك!")

func _setup_chase() -> void:
	var thief = _spawn_actor(0, THIEF_SPAWN, Color(0.85, 0.30, 0.20),
		"اللص", "bag", false)
	thief.set("speed", 10.2) # crime PATROL moves at speed*0.65 ~= 6.6 m/s
	_actors["thief"] = thief
	_thief_prev_hp = 100.0
	_thief_t = 0.0
	_thief_route_i = 0
	_say("عم رضا", "أهو بيجري جنوباً! الحقوه قبل ما يوصل لمخبأه!")

func _setup_escort() -> void:
	var vip = _spawn_actor(0, Vector3(568, 0.25, -228),
		Color(0.20, 0.22, 0.30), "عم صابر", "bag", false)
	vip.set("speed", 0.0)
	var lawyer = _spawn_actor(0, ESCORT_SAFEHOUSE + Vector3(0, 0.25, 0),
		Color(0.35, 0.30, 0.55), "المحامي")
	_actors["vip"] = vip
	_actors["lawyer"] = lawyer
	_waves_done = 0
	_vip_abandon_t = 0.0
	_say("عم صابر", "المحامي مستنينا جنوباً. خليك جنبي ومتسيبنيش.")

func _setup_gang() -> void:
	# Defenders are at their posts in their own turf when work starts.
	var gangs: Node = _d.get("gangs")
	var posts := [Vector3(453, 0.25, -68), Vector3(469, 0.25, -68),
		Vector3(453, 0.25, -84), Vector3(469, 0.25, -84)]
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
	_say("أبو سامي", "حيّهم غرباً، والشنطة في قلب الحي. خد سلاحك قبل ما تروح.")

# ------------------------------------------------------------ objectives
func _objective_target() -> Vector3:
	match active_id():
		"delivery":
			match _stage:
				0: return DELIVERY_PICKUP
				1: return DELIVERY_DROP
				_: return _active["pos"]
		"race":
			return RACE_GATES[clampi(_step, 0, RACE_GATES.size() - 1)] \
				if _stage == 1 else _active["pos"]
		"chase":
			match _stage:
				0:
					var thief = _actors.get("thief")
					return (thief as Node3D).global_position \
						if is_instance_valid(thief) else THIEF_ROUTE[-1]
				1:
					return (_props[0] as Node3D).global_position \
						if not _props.is_empty() and is_instance_valid(_props[0]) \
						else _active["pos"]
				_: return _active["pos"]
		"escort":
			var vip = _actors.get("vip")
			if is_instance_valid(vip):
				var pp: Vector3 = _d.call("player_pos")
				if pp.distance_to((vip as Node3D).global_position) > 25.0:
					return (vip as Node3D).global_position
			return ESCORT_SAFEHOUSE
		"gang":
			return _active["pos"] if _stage == 3 else GANG_CENTRE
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
				0: return _t("%s Go to Samih at the north-west corner and collect the crate (%d m) — %d s", "روح لسامح عند الناصية الشمالية الغربية واستلم الطرد (%dم) — %dث") % [arrow, dist, secs] if _t("en", "ar") == "en" else "روح لسامح عند الناصية الشمالية الغربية واستلم الطرد (%dم) — %dث" % [dist, secs]
				1: return _t("%s Deliver the crate to Um Karim in the south (%d m) — crate condition %d%% — %d s", "سلّم الطرد لأم كريم جنوباً (%dم) — حالة الطرد %d%% — %dث") % [arrow, dist, int(_condition), secs] if _t("en", "ar") == "en" else "سلّم الطرد لأم كريم جنوباً (%dم) — حالة الطرد %d%% — %dث" % [dist, int(_condition), secs]
				_: return _t("%s Return the receipt to Haj Mahmoud (%d m) — %d s", "ارجع بالإيصال للحاج محمود (%dم) — %dث") % [arrow, dist, secs] if _t("en", "ar") == "en" else "ارجع بالإيصال للحاج محمود (%dم) — %dث" % [dist, secs]
		"race":
			if _stage == 0:
				return _t("%s Get a car and return to the start line at Karim (%d m) — %d s", "هات عربية وارجع لخط البداية عند كريم (%dم) — %dث") % [arrow, dist, secs] if _t("en", "ar") == "en" else "هات عربية وارجع لخط البداية عند كريم (%dم) — %dث" % [dist, secs]
			return _t("%s Checkpoint %d/5 (%d m) — car condition %d%% — %d s", "بوابة %d/5 (%dم) — حالة العربية %d%% — %dث") % [arrow, _step + 1, dist, int(_condition), secs] if _t("en", "ar") == "en" else "بوابة %d/5 (%dم) — حالة العربية %d%% — %dث" % [_step + 1, dist, int(_condition), secs]
		"chase":
			match _stage:
				0: return _t("%s Chase the thief and take him down before his hideout (%d m) — %d s", "الحق اللص واطرحه قبل مخبأه (%dم) — %dث") % [arrow, dist, secs] if _t("en", "ar") == "en" else "الحق اللص واطرحه قبل مخبأه (%dم) — %dث" % [dist, secs]
				1: return _t("%s Pick up the money bag (%d m)", "خد شنطة الفلوس من الأرض (%dم)") % [arrow, dist] if _t("en", "ar") == "en" else "خد شنطة الفلوس من الأرض (%dم)" % dist
				_: return _t("%s Return the bag to Uncle Reda at the kiosk (%d m)", "ارجع بالشنطة لعم رضا عند الكشك (%dم)") % [arrow, dist] if _t("en", "ar") == "en" else "ارجع بالشنطة لعم رضا عند الكشك (%dم)" % dist
		"escort":
			var vip = _actors.get("vip")
			var hp := int(vip.get("hp")) if is_instance_valid(vip) else 0
			return _t("%s Escort Uncle Sabir to the lawyer in the south (%d m) — his health %d — stay close", "وصّل عم صابر للمحامي جنوباً (%dم) — صحته %d — خليك جنبه") % [arrow, dist, hp] if _t("en", "ar") == "en" else "وصّل عم صابر للمحامي جنوباً (%dم) — صحته %d — خليك جنبه" % [dist, hp]
		"gang":
			match _stage:
				0: return _t("%s Go to the purple gang's turf in the west (%d m)", "روح لحي العصابة البنفسجية غرباً (%dم)") % [arrow, dist] if _t("en", "ar") == "en" else "روح لحي العصابة البنفسجية غرباً (%dم)" % dist
				1: return _t("%s Drop the gang guards (%d/3) — the bag is in the heart of the turf (%d m)", "أسقط حراس العصابة (%d/3) — الشنطة في قلب الحي (%dم)") % [arrow, _step, dist] if _t("en", "ar") == "en" else "أسقط حراس العصابة (%d/3) — الشنطة في قلب الحي (%dم)" % [_step, dist]
				2: return _t("%s Take the money bag from the heart of the turf (%d m)", "خد شنطة الفلوس من قلب الحي (%dم)") % [arrow, dist] if _t("en", "ar") == "en" else "خد شنطة الفلوس من قلب الحي (%dم)" % dist
				_: return _t("%s Escape and return the bag to Abu Sami (%d m) — police on you, %d s", "اهرب وارجع بالشنطة لأبو سامي (%dم) — الشرطة وراك، %dث") % [arrow, dist, secs] if _t("en", "ar") == "en" else "اهرب وارجع بالشنطة لأبو سامي (%dم) — الشرطة وراك، %dث" % [dist, secs]
	return ""

func _refresh_objective() -> void:
	if not is_active():
		return
	_d.call("set_objective", _objective_text())
	var target := _objective_target()
	_beacon.global_position = target + Vector3(0, 21.0, 0)
	_beacon.visible = true
	if _beacon_ring:
		_beacon_ring.global_position = target + Vector3(0, 0.18, 0)
		_beacon_ring.visible = true
	if _beacon_label:
		var pp: Vector3 = _d.call("player_pos")
		var dist := int(Vector2(pp.x - target.x, pp.z - target.z).length())
		_beacon_label.text = "%s %d m" % [_direction_arrow(target), dist]
		_beacon_label.global_position = target + Vector3(0, 5.2, 0)
		_beacon_label.visible = dist > 4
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
			d.global_position = Vector3(pos.x, 0.32, pos.z)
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
	_toast(_t("Hard hit! %s condition now %d%%", "خبطة جامدة! حالة %s بقت %d%%") % [_tr(what_ar), int(_condition)])
	_d.call("_log", "mission condition impact=%.1f -> %.0f" % [impact, _condition])
	if _condition <= 0.0:
		_fail(_t("%s was wrecked by impacts", "اتبوّظ %s من الخبطات") % _tr(what_ar))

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
		_update_marker_distances() # P8-B1
	_update_standing(delta)
	if _briefing_id != "":
		var bm := _nearest_start()
		if bm.is_empty() or str(bm["id"]) != _briefing_id:
			_hide_briefing()
	if not is_active():
		return
	# Police bust ends any job (polled: no shared-file hook needed).
	var crime: Node = _d.get("crime")
	if crime != null and bool(crime.get("is_jailed")):
		_fail("اتقبض عليك أثناء المهمة")
		return
	# Timers only where the premise has one: chase stages after the
	# tackle and the gang approach are not clock races.
	var timed := not ((active_id() == "chase" and _stage > 0) \
		or (active_id() == "gang" and _stage < 3) \
		or active_id() == "escort")
	if timed:
		_timer -= delta
		if _timer <= 0.0:
			_fail("انتهى الوقت")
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

func _update_delivery(delta: float) -> void:
	match _stage:
		0:
			if _handover(DELIVERY_PICKUP, 3.0, "انزل من العربية واستلم الطرد بنفسك"):
				_stage = 1
				var samih = _actors.get("client")
				if is_instance_valid(samih):
					var prop = (samih as Node3D).get_node_or_null("ActorProp")
					if prop:
						prop.visible = false
				_carried = _make_prop(_d.call("player_pos"), "package")
				_say("سامح", "خد الطرد، وأوعى تخبطه. أم كريم مستنياك جنوباً.")
				_d.call("snd_pickup")
				_refresh_objective()
		1:
			_update_condition(delta, "الطرد")
			if not is_active():
				return
			if _handover(DELIVERY_DROP, 3.0, "انزل وسلّم الطرد لأم كريم بنفسك"):
				_stage = 2
				if _carried != null and is_instance_valid(_carried):
					_props.erase(_carried)
					_carried.queue_free()
					_carried = null
				_say("أم كريم", "وصل الطرد سليم، تسلم إيدك. خد الإيصال للحاج محمود.")
				_d.call("snd_pickup")
				_refresh_objective()
		2:
			if _handover(_active["pos"], 3.4, "انزل وادّي الإيصال للحاج محمود"):
				_complete("الحاج محمود", "الإيصال وصل والطرد سليم. انت راجل يعتمد عليه.")

func _update_race(delta: float) -> void:
	if _stage == 0:
		if bool(_d.call("in_vehicle")) and _near(_active["pos"], 30.0):
			_stage = 1
			_say("كريم الميكانيكي", "تمام، العربية جاهزة. انطلق!")
			_refresh_objective()
		return
	_update_condition(delta, "العربية")
	if not is_active():
		return
	if not bool(_d.call("in_vehicle")):
		if not _warned.has("race_foot"):
			_warned["race_foot"] = true
			_say("كريم الميكانيكي", "انت نزلت من العربية؟ الوقت بيجري يا بطل!")
		return
	_warned.erase("race_foot")
	var gate: Vector3 = RACE_GATES[_step]
	if _near(gate, 8.5):
		_step += 1
		_d.call("snd_pickup")
		if _step >= RACE_GATES.size():
			_complete("كريم الميكانيكي", "كسرت الرقم! الشباب مش مصدقين، والرهان بتاعك.")
		else:
			_toast(_t("Checkpoint %d/5 — keep going!", "بوابة %d/5 — كمّل!") % _step)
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
	_toast(_t("%s! The bag is on the ground", "%s! الشنطة وقعت على الأرض") % _tr(how_ar))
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
					_fail("قتلت اللص! عم رضا كان عايز الشنطة مش جريمة")
					return
				_say("عم رضا", "ما تقتلوش يا ابني! اطرحه بس!")
			_thief_prev_hp = hp
			if int(thief.get("ai_state")) == 2:
				thief.set("ai_state", 0) # he keeps running, doesn't brawl
			_thief_t += delta
			# He tires: fresh legs early, catchable later.
			var pace := 6.6 if _thief_t < 25.0 else 5.2
			if _thief_t >= 25.0 and not _warned.has("thief_tired"):
				_warned["thief_tired"] = true
				_toast("اللص تعب وسرعته قلّت — دي فرصتك!")
			thief.set("speed", pace / 0.65)
			var node := thief as Node3D
			var wp: Vector3 = THIEF_ROUTE[_thief_route_i]
			if node.global_position.distance_to(wp) < 4.0:
				if _thief_route_i >= THIEF_ROUTE.size() - 1:
					_fail("اللص وصل لمخبأه واختفى بالشنطة")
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
			target.y = 0.25
			thief.set("patrol_target", target)
			thief.set("home_pos", target)
			if pp.distance_to(node.global_position) < 2.3 \
					and bool(_d.call("on_foot")):
				_thief_down("طرحت اللص أرضاً")
		1:
			if not _props.is_empty() and is_instance_valid(_props[0]) \
					and _handover((_props[0] as Node3D).global_position, 2.6,
						"انزل وخد الشنطة بنفسك"):
				_carried = _props[0]
				_stage = 2
				_toast("خدت الشنطة! ارجع بيها لعم رضا عند الكشك")
				_d.call("snd_pickup")
				_refresh_objective()
		2:
			if _handover(_active["pos"], 3.4, "انزل وادّي الشنطة لعم رضا"):
				_complete("عم رضا", "فلوس الإيجار رجعت! ربنا يخليك يا ابني.")

func _update_escort(delta: float) -> void:
	var vip = _actors.get("vip")
	if not is_instance_valid(vip):
		return
	if int(vip.get("ai_state")) == 3:
		_fail("سقط عم صابر!")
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
			_say("عم صابر", "انت فين؟! أنا لوحدي هنا!")
		if _vip_abandon_t > 20.0:
			_fail("سيبت عم صابر لوحده فهرب وخاف يكمل")
			return
	else:
		_vip_abandon_t = 0.0
		_warned.erase("vip_alone")
	if dist_player > 18.0:
		vip.set("speed", 0.0)
		vip.set("patrol_target", vip_node.global_position)
		if not _warned.has("vip_wait"):
			_warned["vip_wait"] = true
			_say("عم صابر", "استناني! مش هقدر أجري وراك.")
	elif dist_player > 3.2:
		_warned.erase("vip_wait")
		vip.set("speed", 3.6 / 0.65)
		var target := pp
		target.y = 0.25
		vip.set("patrol_target", target)
		vip.set("home_pos", target)
	else:
		vip.set("speed", 0.0)
		vip.set("patrol_target", vip_node.global_position)
	# Ambushes at street progress points, not on a magic timer: they
	# run in from side streets ahead of the VIP.
	var thresholds := [-262.0, -292.0, -312.0]
	if _waves_done < thresholds.size() \
			and vip_node.global_position.z < thresholds[_waves_done]:
		_waves_done += 1
		for i in range(2):
			var pos := vip_node.global_position + Vector3(
				-20.0 if i == 0 else 12.0, 0, -16.0 + float(i) * 8.0)
			pos.y = 0.25
			var attacker = _spawn_actor(4, pos, Color(0.55, 0.20, 0.75),
				"مهاجم", "", false)
			attacker.set("speed", 5.4)
			_attackers.append(attacker)
		_say("عم صابر", "دول هما! جايين عليّا، احميني!")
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
				_toast(_t("Uncle Sabir is being attacked! Health %d", "عم صابر بيُضرب! صحته %d") % int(vip.get("hp")))
				if int(vip.get("ai_state")) == 3:
					_fail("سقط عم صابر!")
					return
	if vip_node.global_position.distance_to(ESCORT_SAFEHOUSE + Vector3(0, 0.25, 0)) < 6.0 \
			and dist_player < 10.0 and bool(_d.call("on_foot")):
		# He stays with the lawyer; both remain in the world.
		_standing[vip] = ESCORT_SAFEHOUSE + Vector3(-1.5, 0.25, 0)
		_complete("المحامي", "وصل الشاهد سالم. القضية دي هتتقلب عليهم، شكراً ليك.")

func _update_gang(delta: float) -> void:
	match _stage:
		0:
			if _near(GANG_CENTRE, 34.0):
				_stage = 1
				_arrived = true
				var gangs: Node = _d.get("gangs")
				gangs.call("make_hostile", 4, _t("Gang guards spotted you in their turf!", "حراس العصابة شافوك داخل حيّهم!"))
				_refresh_objective()
		1:
			pass # KOs counted in on_npc_damaged
		2:
			if _handover(GANG_CENTRE + Vector3(0, 0, 2), 3.0,
					"انزل وخد الشنطة بنفسك"):
				if not _props.is_empty() and is_instance_valid(_props[0]):
					_carried = _props[0]
				_stage = 3
				_timer = 120.0 # police response window for the escape
				_d.call("report_crime", 2, _t("Robbed the gang turf", "سرقة من حي العصابة"), "gang_bag", 1.0)
				_say("أبو سامي", "الشرطة اتحركت! ارجع لي بسرعة وادخل الورشة.")
				_refresh_objective()
		3:
			if _handover(_active["pos"], 4.0, "انزل وادخل الورشة بالشنطة"):
				var crime: Node = _d.get("crime")
				if crime != null:
					crime.set("wanted_level", 0) # hidden inside the workshop
					crime.set("wanted_cooldown", 0.0)
				_complete("أبو سامي", "الشنطة رجعت والعصابة اتعلمت الدرس. حسابنا اتقفل.")
