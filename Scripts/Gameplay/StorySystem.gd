extends Node3D
## Program 6 / Phase 9 — STORY & ADVENTURE: « » (The City Ledger).
##
## A three-chapter Egyptian-Arabic campaign that ties the existing
## systems together instead of replacing them:
##   Chapter 1 « »      = the five named-giver jobs in
##     MissionSystem (unchanged, still standalone-completable/replayable).
##     The story layer only watches the chain finish, then opens Ch.2.
##   Chapter 2 « »      =   reveals the delivery
##     package hid an encrypted ledger chip;   (gun shop
##     interior) ->   (downtown garage interior) -> ambush ->
##       (hotel interior) ->   scenic beat.
##   Chapter 3 « »   =   warns the witness case is
##      's network; harbor shipment ledger + wanted escape to
##     the police station interior, defend   's house,
##     hotel-lobby reveal of  himself, promenade foot chase, arrest
##     epilogue. Unlocks: SMG (Ch.2), free hotel + half police fines +
##     armour (Ch.3), cash rewards per objective.
## Adventure layer: 5 hidden « » lore files inside enterable
## buildings (optional, +150 CR each, +1000 for the set) and the Phase 8
## interior secrets now persist + pay milestone bonuses (5/10).
##
## Cutscenes: letterbox + dialogue panel (advance [G]/Space/tap, skip
## [X]/button), own camera with slow push-in between authored shots,
## hero control locked, actors face the hero. No new textures/assets:
## actors are crime faction NPCs dressed like MissionSystem's, props are
## shared-material boxes, UI is 2D. Everything streams: actors/props
## exist only for the current objective, marker+beacon are 3 draw calls.
## Low tier drops cutscene bystanders; story geometry never casts
## shadows. Persistence: user://motorunner_story.json on every advance
## (chapter/objective/lore/unlocks/secrets snapshot), merged into the
## unified SaveSystem file via collect_save()/apply_save().
## Group "story_system" for InteriorManager/SaveSystem hooks.
##
## Program 11 WS2 — multiple endings: gang vs police vs independent
## choices are tracked through the story (three touch choice cards:
## the chip copy, the ledger photos, hotel backup — plus +1 Gang per
## turf captured mid-story). At the finale Vane makes his offer and
## the final pick weighs +3, but the ending is decided by the whole
## path (argmax alignment; the finale pick wins ties; if history
## overrules the pick, the scene says why). Three endings:
## kingpin (gang) / shield (police hero) / legend (independent),
## each with its own epilogue, rewards and ending screen (touch
## CONTINUE); seen endings persist across story resets (x/3).
## Testing: debug_jump_to_finale(choices) is a programmatic API only
## (same precedent as debug_grant_weapon / force_event) — no UI or
## key binds to it, so normal play never sees a cheat.

const InteriorMgrScript := preload("res://Scripts/CityV2/InteriorManager.gd")
const SAVE_PATH := "user://motorunner_story.json"

# Authored places (all previously proven reachable; interiors Phase 8).
const POS_VICTOR := Vector3(568, 0, -192)     # Ch.1 delivery giver
const POS_HENRY := Vector3(568, 0, -228)       # Ch.1 escort giver
const POS_GUNSHOP := Vector3(566.8, 0.24, -170)
const POS_GARAGE := Vector3(-137.5, 0.24, -115)
const POS_POLICE := Vector3(-137.5, 0.24, -162)
const POS_HOUSE := Vector3(578, 0.24, 536.2)
const POS_HOTEL := Vector3(-468, 0.05, -914.2)
const POS_CAFE := Vector3(-434.6, 0.22, -921)
const POS_HARBOR := Vector3(847, 0, -331)      # harbor gang territory
const POS_HARBOR_CRATE := Vector3(847, 0, -325)
const BARAI_ROUTE := [Vector3(-440, 0.25, -908), Vector3(-398, 0.25, -904),
	Vector3(-356, 0.25, -908), Vector3(-318, 0.25, -914)]

const CHAPTER_TITLES := {
	1: "",
	2: "",
	3: "",
}
const CHAPTER_TITLES_EN := {
	1: "Chapter One: Neighborhood Work",
	2: "Chapter Two: The Thread Tightens",
	3: "Chapter Three: The Final Account",
}
const OBJ_TITLES_EN := {
	"ch1_jobs": "Neighborhood Work",
	"ch2_talk": "Victor Hale's Word",
	"ch2_gunshop": "Visiting Jack Mercer",
	"ch2_garage": "Downtown Run",
	"ch2_ambush": "Garage Ambush",
	"ch2_hotel": "Eyes on the Corniche",
	"ch2_cafe": "Coffee by the Sea",
	"ch3_talk": "Henry Ward's Warning",
	"ch3_harbor": "The Harbor Shipment",
	"ch3_escape": "Run the Ledger",
	"ch3_house": "Mrs. Russo's House",
	"ch3_defend": "Defend the House",
	"ch3_finale": "Silas Vane",
	"ch3_chase": "Corniche Chase",
	"free_roam": "The City Breathes Easier",
}
const OBJ_TITLES := {
	"ch1_jobs": "",
	"ch2_talk": "",
	"ch2_gunshop": "",
	"ch2_garage": "",
	"ch2_ambush": "",
	"ch2_hotel": "",
	"ch2_cafe": "",
	"ch3_talk": "",
	"ch3_harbor": "",
	"ch3_escape": "",
	"ch3_house": "",
	"ch3_defend": "",
	"ch3_finale": "Silas Vane",
	"ch3_chase": "",
	"free_roam": "",
}
# Objective order; chapter of each objective.
const OBJ_ORDER := ["ch1_jobs", "ch2_talk", "ch2_gunshop", "ch2_garage",
	"ch2_ambush", "ch2_hotel", "ch2_cafe", "ch3_talk", "ch3_harbor",
	"ch3_escape", "ch3_house", "ch3_defend", "ch3_finale", "ch3_chase",
	"free_roam"]
const OBJ_CHAPTER := {
	"ch1_jobs": 1, "ch2_talk": 2, "ch2_gunshop": 2, "ch2_garage": 2,
	"ch2_ambush": 2, "ch2_hotel": 2, "ch2_cafe": 2, "ch3_talk": 3,
	"ch3_harbor": 3, "ch3_escape": 3, "ch3_house": 3, "ch3_defend": 3,
	"ch3_finale": 3, "ch3_chase": 3, "free_roam": 3,
}
# Hidden lore files inside enterable buildings (optional adventure).
const LORE := {
	"gunshop": "Vane File 1/5: Jack Mercer sold Vane's men 'hunting' ammo every Thursday. That hunt was hunting people.",
	"garage": "Vane File 2/5: Vane's cars are repaired here with no invoices, plates changed every week.",
	"police": "Vane File 3/5: Reports against Vane vanish from the board before they become cases. Someone inside is on the take.",
	"hotel": "Vane File 4/5: Suite 707 is booked under an alias all year, paid in cash from a black bag.",
	"house": "Vane File 5/5: Tony Russo hid a copy of the accounts at his mother's. Mrs. Russo knew everything and stayed silent.",
}
const SECRET_LINES := {
	"gunshop": "Jack Mercer left money behind the crates 'for a rainy day'. The rainy day came early.",
	"garage": "Walter Brooks hides a savings tin above the old tyres. Mechanics save in silence.",
	"police": "Money in the precinct safe with no case file. Captain Marcus Reed would love to hear about this.",
	"hospital": "The patients' family donations finally reached who deserves them: you.",
	"house": "Mrs. Russo left an envelope by the bed 'for whoever visits me'. Your visit paid off.",
	"hotel": "The guest's forgotten bag by the plants is still there. The Corniche rewards those who look.",
	"cafe": "Joseph hides the tips behind the counter. Seaside coffee is free today.",
	"restaurant": "Chef Martin saves from the fish tips. The sea is generous.",
	"grocery": "Mr. Grant forgot money in an old drawer. Groceries are a trust.",
	"boutique": "Madame Claire hid an envelope in the display dress. Fashion keeps secrets.",
}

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

func _is_en() -> bool:
	return _t("en", "ar") == "en"

# P8-1: English twins for ALL story dialogue/toasts/banners/lore.
# _say/_toast/_fail/_show_banner/_chapter_complete/cutscene render
# route through _tr(); Arabic originals stay for the language toggle.
const _LINE_EN := {
	  
	 
	 
	 
	 
	 
	 
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	 
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
}
func _tr(s: String) -> String:
	return _t(str(_LINE_EN.get(s, s)), s)

func chapter_title(ch: int) -> String:
	return _t(str(CHAPTER_TITLES_EN.get(ch, "")), str(CHAPTER_TITLES.get(ch, "")))

func objective_title(id: String) -> String:
	return _t(str(OBJ_TITLES_EN.get(id, id)), str(OBJ_TITLES.get(id, id)))

# P11-WS2 endings. Track -> ending id; finale pick adds +3.
const ENDING_BY_TRACK := {"gang": "kingpin", "police": "shield",
	"independent": "legend"}
const ENDINGS := {
	"kingpin": {"title": "THE NEW KINGPIN", "track": "Gang",
		"tagline": "Vane kept his word. So did you.",
		"body": "The harbor answers to you now, and the Violet crew guards your doors. Mrs. Russo's street pays no protection money — that was your first order. The city calls you Alex, the new boss... and somewhere, Captain Marcus Reed is building a new file with your name on it.",
		"reward": "+8,000 CR · free hotel · Violet turf is yours · wanted cleared"},
	"shield": {"title": "SHIELD OF THE CITY", "track": "Police",
		"tagline": "The ledger closed the case. You closed the story.",
		"body": "Vane is behind bars, his man inside the precinct is exposed, and Captain Marcus Reed calls you the bravest man in town. The hotel, the workshop and the precinct are your home now. The neighborhood sleeps safe — because Alex stood between it and the dark.",
		"reward": "+5,000 CR · free hotel · half-price fines · full armor"},
	"legend": {"title": "THE INDEPENDENT LEGEND", "track": "Independent",
		"tagline": "No boss. No badge. Just Alex.",
		"body": "You refused Vane's money and Marcus Reed's badge alike. The ledger photos stay in your pocket — insurance against every power in the city. Gangs nod when you pass, police look the other way, and the Corniche tells your story to anyone who listens.",
		"reward": "+6,500 CR · free hotel · full armor · +300 XP"},
}
# Touch choice cards. options: [track, label, desc, points, cash,
# phone_from, phone_text]. Order is always gang / police / independent.
const CHOICE_POINTS := {
	"chip": {"title": "THE CHIP — WHO GETS A COPY?",
		"subtitle": "Walter Brooks cracked Vane's ledger chip. A copy is worth a fortune to the right people.",
		"options": [
			["gang", "Sell a copy to the Violet gang", "Vane's rivals pay well for his secrets.", 2, 800, "Unknown Number", "Pleasure doing business. The Violet crew remembers its friends."],
			["police", "Send a copy to Captain Marcus Reed", "Proof, in the right hands, early.", 2, 0, "Captain Marcus Reed", "You just made my case, Alex. I owe you one."],
			["independent", "Keep it for yourself", "Insurance nobody knows about.", 2, 0, "Danny", "Whatever you're holding, don't tell me. Just stay safe."],
		]},
	"ledger": {"title": "THE LEDGER PHOTOS",
		"subtitle": "You photographed every page of the harbor ledger before handing it in. What happens to the photos?",
		"options": [
			["gang", "Sell the photos to the Harbor gang", "They want Vane gone — for a price.", 2, 1200, "Unknown Number", "Vane's days are numbered. Your name is safe with us."],
			["police", "Give Marcus Reed the photos too", "Everything on the table. Clean hands.", 2, 0, "Captain Marcus Reed", "Clean hands, Alex. That's why this city can trust you."],
			["independent", "Keep them as insurance", "If anyone comes for you, these come out.", 2, 0, "Danny", "Insurance, huh? Smart. Just don't get caught holding it."],
		]},
	"backup": {"title": "THE HOTEL — HOW DO YOU GO IN?",
		"subtitle": "Vane is waiting at the Corniche Hotel. Mrs. Russo is safe. How do you walk in?",
		"options": [
			["gang", "Call in a gang favor", "The Violet crew watches the hotel doors.", 2, 0, "Unknown Number", "Our boys are on the doors. Nobody touches you tonight."],
			["police", "Call Captain Marcus Reed for backup", "Uniforms outside, just in case.", 2, 0, "Captain Marcus Reed", "My men will be outside the hotel. Walk tall, Alex."],
			["independent", "Go in alone", "No debts. No witnesses. Just you.", 2, 0, "Danny", "Alone?! You're crazy. ...Come back alive, hero."],
		]},
	"finale": {"title": "BARAI'S OFFER",
		"subtitle": "Vane is offering you half the city. This choice weighs heaviest — but your whole path decides the ending.",
		"options": [
			["gang", "Take Vane's deal", "\"Run the harbor with me, Alex. Half of everything.\"", 3, 0, "", ""],
			["police", "Refuse — Marcus Reed gets him", "\"It's over, Vane. The ledger, the chip, all of it.\"", 3, 0, "", ""],
			["independent", "Walk your own path", "\"I don't work for you. I don't work for anyone.\"", 3, 0, "", ""],
		]},
}

var chapter: int = 1
var objective: String = "ch1_jobs"
# P11-WS2 alignment + endings (persisted; seen survives story reset).
var choices: Dictionary = {"gang": 0, "police": 0, "independent": 0}
var choice_log: Array = []
var seen_endings: Array = []
var ending_id: String = "" # this run's ending once decided
var stage: int = 0
var failed: bool = false
var fail_reason: String = ""
var timer: float = -1.0
var story_done: bool = false
var lore_found: Array = []
var unlocks: Dictionary = {}
var flags: Dictionary = {}
var save_path: String = SAVE_PATH # harness may redirect

var _d: Node3D = null        # GameplayDirector
var _missions: Node3D = null
var _actors: Dictionary = {} # role -> npc (cutscene / )
var _attackers: Array = []
var _standing: Dictionary = {} # npc -> Vector3 pin (faces hero)
var _props: Array = []
var _mat_cache: Dictionary = {}
var _beacon: MeshInstance3D = null
var _beacon_mat: StandardMaterial3D = null
var _marker: Node3D = null
var _marker_label: Label3D = null
var _lore_prop: Node3D = null
var _lore_prop_id: String = ""
var _toast_queue: Array = []
var _toast_t: float = 0.0
var _tick_t: float = 0.0
var _time: float = 0.0
var _barai_route_i: int = 0
var _barai_t: float = 0.0
var _leave_t: float = 0.0
var _warned: Dictionary = {}
var _quality_level: int = 1
var _pending_chapter_banner: int = 0

# Cutscene state.
var _cs: Dictionary = {} # {lines, shots, idx, t, on_done_id}
var _cs_cam: Camera3D = null
var _cs_layer: CanvasLayer = null
var _cs_top: ColorRect = null
var _cs_bottom: ColorRect = null
var _cs_panel: PanelContainer = null
var _cs_speaker: Label = null
var _cs_text: Label = null
var _cs_skip_btn: Button = null
var _cs_last_advance_msec: int = 0
# P11-WS2 choice card + ending screen UI.
var _choice_open: String = ""
var _choice_layer: CanvasLayer = null
var _choice_title: Label = null
var _choice_sub: Label = null
var _choice_btns: Array = []
var _ending_layer: CanvasLayer = null
var _ending_title: Label = null
var _ending_tag: Label = null
var _ending_body: Label = null
var _ending_stats: Label = null

func setup(director: Node3D, missions: Node3D) -> void:
	_d = director
	_missions = missions
	add_to_group("story_system")
	_load_from_disk()
	_build_beacon()
	_build_marker()
	_build_cutscene_ui()
	_build_choice_ui() # P11-WS2
	_build_ending_ui()
	# P11-WS2: capturing turf mid-story leans the path gang-ward.
	var gangs: Node = _d.get("gangs")
	if gangs != null and gangs.has_signal("turf_captured"):
		gangs.turf_captured.connect(_on_turf_captured)
	var crime: Node = _d.get("crime")
	if crime != null:
		if crime.has_signal("player_knocked_out"):
			crime.player_knocked_out.connect(_on_player_down)
		if crime.has_signal("player_arrested"):
			crime.player_arrested.connect(_on_player_arrested)
	_refresh_marker()
	_d.call("_log", "story ready chapter=%d objective=%s lore=%d done=%s" % [
		chapter, objective, lore_found.size(), str(story_done)])

# ------------------------------------------------------------ persistence
func collect_save() -> Dictionary:
	return {
		"version": 1, "chapter": chapter, "objective": objective,
		"story_done": story_done, "lore_found": lore_found.duplicate(),
		"unlocks": unlocks.duplicate(), "flags": flags.duplicate(),
		"secrets_found": InteriorMgrScript.secrets_found_ids(),
		# P11-WS2 alignment + endings (extra fields, old saves load).
		"choices": choices.duplicate(),
		"choice_log": choice_log.duplicate(),
		"seen_endings": seen_endings.duplicate(),
		"ending_id": ending_id,
	}

func apply_save(data: Dictionary) -> void:
	if data.is_empty():
		return
	_cancel_cutscene()
	_cleanup_actors()
	chapter = clampi(int(data.get("chapter", 1)), 1, 3)
	objective = str(data.get("objective", "ch1_jobs"))
	if not OBJ_TITLES.has(objective):
		objective = "ch1_jobs"
	story_done = bool(data.get("story_done", false))
	lore_found = (data.get("lore_found", []) as Array).duplicate()
	unlocks = (data.get("unlocks", {}) as Dictionary).duplicate()
	flags = (data.get("flags", {}) as Dictionary).duplicate()
	# P11-WS2 (defaults keep pre-P11 saves valid).
	var saved_choices: Dictionary = data.get("choices", {})
	choices = {"gang": int(saved_choices.get("gang", 0)),
		"police": int(saved_choices.get("police", 0)),
		"independent": int(saved_choices.get("independent", 0))}
	choice_log = (data.get("choice_log", []) as Array).duplicate()
	seen_endings = (data.get("seen_endings", []) as Array).duplicate()
	ending_id = str(data.get("ending_id", ""))
	_hide_choice_card()
	_hide_ending_screen()
	stage = 0
	failed = false
	timer = _objective_timer(objective)
	if data.has("secrets_found"):
		InteriorMgrScript.set_secrets_found(data.get("secrets_found", []))
	_refresh_marker()
	_enter_objective() # crate /  exist after a mid-objective load
	_d.call("_log", "story loaded chapter=%d objective=%s" % [chapter, objective])

func save_to_disk() -> void:
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(collect_save()))
		f.close()

func _load_from_disk() -> void:
	if not FileAccess.file_exists(save_path):
		return
	var f := FileAccess.open(save_path, FileAccess.READ)
	if f == null:
		return
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(data) == TYPE_DICTIONARY:
		apply_save(data)

## Full story reset (director run reset). Lore/secrets survive like the
## collectibles do; chapter/unlocks restart.
func reset_story() -> void:
	_cancel_cutscene()
	_cleanup_actors()
	chapter = 1
	objective = "ch1_jobs"
	stage = 0
	failed = false
	story_done = false
	unlocks.clear()
	flags.erase("ch2_reward")
	flags.erase("ch3_reward")
	# P11-WS2: a new run chooses again; seen endings + lore survive.
	choices = {"gang": 0, "police": 0, "independent": 0}
	choice_log.clear()
	ending_id = ""
	flags.erase("pending_choice")
	flags.erase("ending_pending")
	for k in flags.keys():
		if str(k).begins_with("turf_choice_"):
			flags.erase(k)
	_hide_choice_card()
	_hide_ending_screen()
	timer = -1.0
	_refresh_marker()
	save_to_disk()
	_d.call("_log", "story reset to chapter 1")

func on_quit_to_menu() -> void:
	_cancel_cutscene()
	_cleanup_actors()
	stage = 0
	failed = false
	# P11-WS2: an unanswered choice stays pending and re-shows on
	# continue; the ending screen simply closes.
	_hide_choice_card()
	_hide_ending_screen()

func has_unlock(id: String) -> bool:
	return bool(unlocks.get(id, false))

# ------------------------------------------------- P11-WS2 choices/endings
func alignment() -> Dictionary:
	return choices.duplicate()

func endings_seen() -> Array:
	return seen_endings.duplicate()

func _lean_text() -> String:
	return "Gang %d · Police %d · Independent %d" % [
		int(choices.get("gang", 0)), int(choices.get("police", 0)),
		int(choices.get("independent", 0))]

## Ending decided by the whole path: argmax alignment, finale pick
## wins ties (its +3 is already inside `scores` when called live).
func ending_for_scores(scores: Dictionary, pick: String) -> String:
	var best := pick
	var best_v := int(scores.get(pick, 0))
	for track in ["gang", "police", "independent"]:
		if int(scores.get(track, 0)) > best_v:
			best = track
			best_v = int(scores.get(track, 0))
	return str(ENDING_BY_TRACK.get(best, "shield"))

func _lock_hero(locked: bool) -> void:
	var hero: Node3D = _d.get("hero") if _d else null
	if is_instance_valid(hero) and "control_enabled" in hero:
		hero.set("control_enabled", not locked)
		if locked and "velocity" in hero:
			hero.set("velocity", Vector3.ZERO)

func _phone_message(from_name: String, text: String) -> void:
	var living := get_tree().get_first_node_in_group("living_world")
	if living != null and living.has_method("_message"):
		living.call("_message", from_name, text)

func _publish_news(headline: String) -> void:
	var living := get_tree().get_first_node_in_group("living_world")
	if living != null and living.has_method("publish_news"):
		living.call("publish_news", headline)

## Capturing turf while the story runs leans the path gang-ward
## (once per turf per run). After the finale it is just business.
func _on_turf_captured(faction: int, _turf_name: String) -> void:
	if story_done or objective == "free_roam":
		return
	var key := "turf_choice_%d" % faction
	if bool(flags.get(key, false)):
		return
	flags[key] = true
	choices["gang"] = int(choices.get("gang", 0)) + 1
	choice_log.append("turf:%d:gang" % faction)
	_toast("The gangs respect you now — Gang +1 (%s)" % _lean_text())
	save_to_disk()
	_d.call("_log", "story choice turf gang+1 -> %s" % _lean_text())

func _queue_choice(id: String) -> void:
	if not CHOICE_POINTS.has(id):
		return
	flags["pending_choice"] = id
	save_to_disk()
	_d.call("_log", "story choice queued %s" % id)

func _maybe_show_pending_choice() -> void:
	var pending := str(flags.get("pending_choice", ""))
	if pending == "" or _choice_open != "" or not _cs.is_empty() \
			or failed or not CHOICE_POINTS.has(pending):
		return
	var flow := get_tree().get_first_node_in_group("game_flow_ui")
	if flow != null and not bool(flow.get("game_started")):
		return # never behind the menu
	_show_choice(pending)

func _show_choice(id: String) -> void:
	var def: Dictionary = CHOICE_POINTS[id]
	_choice_open = id
	_choice_title.text = str(def["title"])
	_choice_sub.text = "%s\nYour path so far: %s — the city remembers." % [
		str(def["subtitle"]), _lean_text()]
	var track_names := {"gang": "Gang", "police": "Police",
		"independent": "Independent"}
	var options: Array = def["options"]
	for i in range(_choice_btns.size()):
		var btn := _choice_btns[i] as Button
		if i >= options.size():
			btn.visible = false
			continue
		var opt: Array = options[i]
		var cash := int(opt[4])
		btn.text = "%s\n%s  (+%d %s%s)" % [str(opt[1]), str(opt[2]),
			int(opt[3]), str(track_names.get(str(opt[0]), "")),
			" · +%d CR" % cash if cash > 0 else ""]
		btn.visible = true
	_choice_layer.visible = true
	_lock_hero(true)
	_d.call("_log", "story choice shown %s (%s)" % [id, _lean_text()])

func _hide_choice_card() -> void:
	if _choice_layer != null:
		_choice_layer.visible = false
	if _choice_open != "":
		_choice_open = ""
		_lock_hero(false)

func _pick_choice(idx: int) -> void:
	if _choice_open == "":
		return
	var id := _choice_open
	var options: Array = CHOICE_POINTS[id]["options"]
	if idx < 0 or idx >= options.size():
		return
	var opt: Array = options[idx]
	var track := str(opt[0])
	choices[track] = int(choices.get(track, 0)) + int(opt[3])
	choice_log.append("%s:%s" % [id, track])
	flags.erase("pending_choice")
	_choice_open = ""
	_choice_layer.visible = false
	_lock_hero(false)
	if int(opt[4]) > 0:
		_d.call("add_cash", int(opt[4]), "Story choice")
	_toast("Choice recorded — %s" % _lean_text())
	if str(opt[5]) != "":
		_phone_message(str(opt[5]), str(opt[6]))
	_d.call("snd_pickup")
	save_to_disk()
	_d.call("_log", "story choice %s -> %s (%s)" % [id, track, _lean_text()])
	if id == "finale":
		_resolve_finale(track)

## The finale pick weighs +3 (already added); history can overrule
## it, and when it does the scene says why before the chase/deal.
func _resolve_finale(pick: String) -> void:
	ending_id = ending_for_scores(choices, pick)
	flags["ending_pending"] = ending_id
	save_to_disk()
	_d.call("_log", "story finale pick=%s ending=%s (%s)" % [
		pick, ending_id, _lean_text()])
	var end_track := str(ENDINGS[ending_id]["track"]).to_lower()
	if end_track != pick:
		var line := ""
		if pick == "gang":
			line = "Vane laughs: \"After everything you did for Marcus Reed? No deal, boy.\" He runs!"
		elif pick == "police":
			line = "Marcus Reed, on the phone: \"After the deals you cut, Alex? You're on your own.\" Vane smiles..."
		else:
			line = "Vane shakes his head: \"Alone? After the side you chose all along? No.\""
		_toast(line)
	if ending_id == "kingpin":
		_cutscene_gang_epilogue()
	else:
		_set_objective("ch3_chase")
		_toast("Vane fled the hotel! Get out after him, fast")

func _cutscene_gang_epilogue() -> void:
	var barai = _actors.get("barai")
	var focus: Vector3 = (barai as Node3D).global_position \
		if is_instance_valid(barai) else POS_HOTEL
	var lines := [
		["Silas Vane", "Half the harbor, Alex. The hotel, the shipments, the crews — ours. I keep my word to partners."],
		["Alex", "Then hear my terms: Mrs. Russo's street pays no protection money. Ever. And nobody touches my people."],
		["Silas Vane", "Ha! A kingpin with a conscience. Fine — your street is sacred. The rest of the city pays."],
		["Alex", "Then we have a deal, boss. This city just changed owners."],
	]
	play_cutscene(lines, _two_shots(focus), "epilogue")

var _ending_open: bool = false

func _show_ending_screen(ending: String) -> void:
	var def: Dictionary = ENDINGS.get(ending, ENDINGS["shield"])
	_ending_title.text = str(def["title"])
	_ending_tag.text = str(def["tagline"])
	_ending_body.text = str(def["body"])
	var seen_lines: Array = []
	for eid in ["kingpin", "shield", "legend"]:
		seen_lines.append(("✓ " + str(ENDINGS[eid]["title"]))
			if seen_endings.has(eid) else "???")
	_ending_stats.text = "Your path: %s\nVane files %d/5 · Secrets %d/10\nRewards: %s\nEndings seen: %d/3 — %s\nStart a new game and choose differently to see them all." % [
		_lean_text(), lore_found.size(),
		InteriorMgrScript.secrets_found_ids().size(),
		str(def["reward"]), seen_endings.size(),
		" · ".join(PackedStringArray(seen_lines))]
	_ending_open = true
	_ending_layer.visible = true
	_lock_hero(true)
	_d.call("_log", "story ending screen %s seen=%d/3" % [
		ending, seen_endings.size()])

func _hide_ending_screen() -> void:
	if _ending_layer != null:
		_ending_layer.visible = false
	if _ending_open:
		_ending_open = false
		_lock_hero(false)

func _on_ending_continue() -> void:
	_hide_ending_screen()
	_d.call("snd_pickup")
	_toast("The city is yours to roam — secrets, turf and jobs await.")

## Testing only (programmatic, no UI/key): jump straight to the
## finale with a given alignment so each ending can be verified
## without replaying three chapters. Call from the street (not
## inside a building), then enter the hotel and use the counter.
func debug_jump_to_finale(pick_choices: Dictionary = {}) -> void:
	choices = {"gang": int(pick_choices.get("gang", 0)),
		"police": int(pick_choices.get("police", 0)),
		"independent": int(pick_choices.get("independent", 0))}
	choice_log.append("debug_jump")
	ending_id = ""
	story_done = false
	failed = false
	flags.erase("pending_choice")
	flags.erase("ending_pending")
	_hide_choice_card()
	_hide_ending_screen()
	_set_objective("ch3_finale")
	stage = 0
	var hero: Node3D = _d.get("hero")
	if is_instance_valid(hero):
		hero.global_position = POS_HOTEL + Vector3(0, 0.6, 8)
		if "velocity" in hero:
			hero.set("velocity", Vector3.ZERO)
	_d.call("_log", "story debug jump to finale (%s)" % _lean_text())

func _card_style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(16)
	return sb

func _build_choice_ui() -> void:
	_choice_layer = CanvasLayer.new()
	_choice_layer.name = "StoryChoiceLayer"
	_choice_layer.layer = 45
	_choice_layer.visible = false
	add_child(_choice_layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_choice_layer.add_child(dim)
	var panel := PanelContainer.new()
	panel.name = "StoryChoicePanel"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-410, -270)
	panel.custom_minimum_size = Vector2(820, 0)
	panel.add_theme_stylebox_override("panel",
		_card_style(Color(0.03, 0.05, 0.09, 0.97), Color(1.0, 0.82, 0.25)))
	_choice_layer.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)
	_choice_title = Label.new()
	_choice_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_choice_title.add_theme_font_size_override("font_size", 30)
	_choice_title.add_theme_color_override("font_color",
		Color(1.0, 0.82, 0.25))
	vbox.add_child(_choice_title)
	_choice_sub = Label.new()
	_choice_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_choice_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_choice_sub.add_theme_font_size_override("font_size", 19)
	_choice_sub.add_theme_color_override("font_color",
		Color(0.88, 0.92, 1.0))
	vbox.add_child(_choice_sub)
	var borders := [Color(0.90, 0.30, 0.35), Color(0.30, 0.60, 1.0),
		Color(1.0, 0.82, 0.25)] # gang / police / independent
	for i in range(3):
		var btn := Button.new()
		btn.name = "ChoiceBtn%d" % i
		btn.custom_minimum_size = Vector2(0, 84)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.add_theme_font_size_override("font_size", 22)
		btn.add_theme_color_override("font_color", Color(0.96, 0.97, 1.0))
		btn.add_theme_stylebox_override("normal",
			_card_style(Color(0.07, 0.09, 0.14, 0.98), borders[i]))
		btn.add_theme_stylebox_override("hover",
			_card_style(Color(0.13, 0.16, 0.24, 0.98), borders[i]))
		btn.add_theme_stylebox_override("pressed",
			_card_style(Color(0.20, 0.24, 0.34, 0.98), borders[i].lightened(0.3)))
		btn.pressed.connect(_pick_choice.bind(i))
		vbox.add_child(btn)
		_choice_btns.append(btn)

func _build_ending_ui() -> void:
	_ending_layer = CanvasLayer.new()
	_ending_layer.name = "StoryEndingLayer"
	_ending_layer.layer = 46
	_ending_layer.visible = false
	add_child(_ending_layer)
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.02, 0.05, 0.94)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ending_layer.add_child(dim)
	var panel := PanelContainer.new()
	panel.name = "StoryEndingPanel"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-430, -310)
	panel.custom_minimum_size = Vector2(860, 0)
	panel.add_theme_stylebox_override("panel",
		_card_style(Color(0.03, 0.05, 0.09, 0.98), Color(1.0, 0.82, 0.25)))
	_ending_layer.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)
	var the_end := Label.new()
	the_end.text = "★ THE END ★"
	the_end.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	the_end.add_theme_font_size_override("font_size", 22)
	the_end.add_theme_color_override("font_color", Color(0.75, 0.82, 0.92))
	vbox.add_child(the_end)
	_ending_title = Label.new()
	_ending_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ending_title.add_theme_font_size_override("font_size", 46)
	_ending_title.add_theme_color_override("font_color",
		Color(1.0, 0.82, 0.25))
	vbox.add_child(_ending_title)
	_ending_tag = Label.new()
	_ending_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ending_tag.add_theme_font_size_override("font_size", 22)
	_ending_tag.add_theme_color_override("font_color",
		Color(0.92, 0.95, 1.0))
	vbox.add_child(_ending_tag)
	_ending_body = Label.new()
	_ending_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ending_body.add_theme_font_size_override("font_size", 21)
	_ending_body.add_theme_color_override("font_color",
		Color(0.88, 0.92, 1.0))
	vbox.add_child(_ending_body)
	_ending_stats = Label.new()
	_ending_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ending_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ending_stats.add_theme_font_size_override("font_size", 19)
	_ending_stats.add_theme_color_override("font_color",
		Color(0.70, 0.90, 0.75))
	vbox.add_child(_ending_stats)
	var btn := Button.new()
	btn.name = "EndingContinueBtn"
	btn.text = "CONTINUE ▶"
	btn.custom_minimum_size = Vector2(0, 72)
	btn.add_theme_font_size_override("font_size", 28)
	btn.add_theme_color_override("font_color", Color(0.05, 0.07, 0.10))
	btn.add_theme_stylebox_override("normal",
		_card_style(Color(1.0, 0.82, 0.25), Color(1.0, 0.92, 0.55)))
	btn.add_theme_stylebox_override("hover",
		_card_style(Color(1.0, 0.88, 0.40), Color(1.0, 0.95, 0.65)))
	btn.add_theme_stylebox_override("pressed",
		_card_style(Color(0.92, 0.74, 0.20), Color(1.0, 0.92, 0.55)))
	btn.pressed.connect(_on_ending_continue)
	vbox.add_child(btn)

## InteriorManager hook: story visits / earned unlocks make the counter
## service free (no hotel bill before the reveal, no fine when handing
## the ledger to  , free hotel + half fines after the finale
## is handled there via has_unlock).
func counter_service_free(id: String) -> bool:
	if id == "hotel" and (has_unlock("hotel_free")
			or objective in ["ch2_hotel", "ch3_finale"]):
		return true
	if id == "police" and objective == "ch3_escape":
		return true
	return false

# ------------------------------------------------------------ guidance
func _objective_timer(id: String) -> float:
	match id:
		"ch3_escape": return 240.0
		"ch3_chase": return 150.0
	return -1.0

func objective_target() -> Vector3:
	match objective:
		"ch2_talk": return POS_VICTOR
		"ch2_gunshop": return POS_GUNSHOP
		"ch2_garage", "ch2_ambush": return POS_GARAGE
		"ch2_hotel", "ch3_finale": return POS_HOTEL
		"ch2_cafe": return POS_CAFE
		"ch3_talk": return POS_HENRY
		"ch3_harbor": return POS_HARBOR_CRATE
		"ch3_escape": return POS_POLICE
		"ch3_house", "ch3_defend": return POS_HOUSE
		"ch3_chase":
			var b = _actors.get("barai")
			if is_instance_valid(b):
				return (b as Node3D).global_position
			return POS_HOTEL
	return Vector3.ZERO

func _dist_to(target: Vector3) -> int:
	var pp: Vector3 = _d.call("player_pos")
	return int(Vector2(pp.x - target.x, pp.z - target.z).length())

func objective_text() -> String:
	if failed:
		return "Objective failed: %s — tap INTERACT to retry" % _tr(fail_reason)
	var dist := _dist_to(objective_target())
	var secs := int(ceil(maxf(timer, 0.0)))
	var inside := InteriorMgrScript.inside_id
	var en := _is_en()
	var txt := ""
	match objective:
		"ch2_talk":
			txt = ("Go to Victor Hale — he needs to talk to you about something important (%d m)" % dist) if en else ("(%d)" % dist)
		"ch2_gunshop":
			txt = (("Enter the gun shop and talk to Jack Mercer at the counter - tap ENTER (%d m)" % dist) if inside != "gunshop" else "Talk to Jack Mercer at the counter - tap ENTER") if en else (("(%d m)" % dist) if inside != "gunshop" else "")
		"ch2_garage":
			txt = (("Drive to Danny's downtown workshop and talk to Walter Brooks (%d m)" % dist) if inside != "garage" else "Talk to Walter Brooks at the counter — tap INTERACT") if en else (("(%d)" % dist) if inside != "garage" else "")
		"ch2_ambush":
			txt = ("Leave the workshop... someone is waiting outside" if inside == "garage" else ("Drop the purple gang's men (%d/%d)" % [_attackers_ko(), _attackers.size()])) if en else ("" if inside == "garage" else ("(%d/%d)" % [_attackers_ko(), _attackers.size()]))
		"ch2_hotel":
			txt = (("Drive to the Corniche and enter the Grand Corniche Hotel (%d m)" % dist) if inside != "hotel" else "Talk to Mr. Parker at reception — tap INTERACT") if en else (("(%d)" % dist) if inside != "hotel" else "")
		"ch2_cafe":
			txt = ("Meet Danny at the Seaside Café on the Corniche (%d m)" % dist) if en else ("(%d)" % dist)
		"ch3_talk":
			txt = ("Henry Ward needs you urgently at his spot (%d m)" % dist) if en else ("(%d)" % dist)
		"ch3_harbor":
			txt = ("Go to the harbor gang's turf and take the shipment ledger from the crates (%d m)" % dist) if en else ("(%d)" % dist)
		"ch3_escape":
			txt = ("Escape with the ledger to the downtown police station and hand it to Captain Marcus Reed (%d m) — %d s" % [dist, secs]) if en else ("(%d) — %d" % [dist, secs])
		"ch3_house":
			txt = (("Drive to the suburban apartment and check on Mrs. Russo (%d m)" % dist) if inside != "house" else "Talk to Mrs. Russo — tap INTERACT") if en else (("(%d)" % dist) if inside != "house" else "")
		"ch3_defend":
			txt = ("Get outside... Vane's men have arrived" if inside == "house" else ("Protect Mrs. Russo's house and drop the attackers (%d/%d)" % [_attackers_ko(), _attackers.size()])) if en else ("" if inside == "house" else ("(%d/%d)" % [_attackers_ko(), _attackers.size()]))
		"ch3_finale":
			if str(flags.get("ending_pending", "")) == "kingpin":
				txt = "Seal the deal with Vane at the Corniche Hotel (%d m)" % dist if en else "(%d)" % dist
			elif str(flags.get("pending_choice", "")) == "finale" or _choice_open == "finale":
				txt = "Decide Vane's fate — the city remembers your choices" if en else ""
			else:
				txt = (("Return to the Corniche Hotel and face whoever is waiting for you (%d m)" % dist) if inside != "hotel" else "Talk to Mr. Parker at reception — tap INTERACT") if en else (("(%d)" % dist) if inside != "hotel" else "")
		"ch3_chase":
			txt = ("Get out after Vane, fast!" if inside == "hotel" else ("Chase Silas Vane and take him down before he escapes (%d m) — %d s" % [dist, secs])) if en else ("" if inside == "hotel" else ("(%d) — %d" % [dist, secs]))
		_:
			txt = ""
	if inside != "" and LORE.has(inside) and not lore_found.has(inside):
		txt += _t("  •  (Optional: a hidden file is here — look for it)",
			"")
	return txt

## HUD banner payload for CoastalTestRoot. Hidden during Chapter 1
## (the next-mission banner owns guidance there) and after the finale.
func story_banner() -> Dictionary:
	if objective == "ch1_jobs" or objective == "free_roam" \
			or not _cs.is_empty() or _choice_open != "" or _ending_open:
		return {"show": false}
	return {
		"show": true,
		"title": ("%s — %s" % [chapter_title(chapter),
			objective_title(objective)]).to_upper(),
		"desc": objective_text(),
		"target": objective_target(),
		"distance": _dist_to(objective_target()),
		"timer": timer if objective in ["ch3_escape", "ch3_chase"]
			and not failed else -1.0,
	}

func story_map_markers() -> Array:
	var out: Array = []
	var b := story_banner()
	if bool(b.get("show", false)):
		out.append({"pos": objective_target(),
			"label": _t("★ Story: ", "") + objective_title(objective),
			"label_ar": "" + str(OBJ_TITLES[objective]),
			"color": Color(1.0, 0.82, 0.25)})
	# P11-WS2: a turf retake attack gets a red DEFEND diamond on the
	# full map (drawn by MapSystem's existing story-marker pass),
	# even in free roam when the story marker is gone.
	var gangs: Node = _d.get("gangs") if _d else null
	if gangs != null and gangs.has_method("attack_state"):
		var atk: Dictionary = gangs.call("attack_state")
		if bool(atk.get("active", false)):
			var left := maxi(int(ceil(float(atk.get("time_left", 0.0)))), 0)
			var label := "⚠ DEFEND: %s (%d:%02d)" % [
				str(atk.get("name", "Turf")), left / 60, left % 60]
			out.append({"pos": atk.get("centre", Vector3.ZERO),
				"label": label, "label_ar": label,
				"color": Color(1.0, 0.25, 0.20)})
	return out

func story_debug() -> Dictionary:
	return {"chapter": chapter, "objective": objective, "stage": stage,
		"failed": failed, "timer": timer, "lore": lore_found.size(),
		"secrets": InteriorMgrScript.secrets_found_ids().size(),
		"unlocks": unlocks.keys(), "done": story_done,
		"choices": choices.duplicate(), "ending": ending_id,
		"seen_endings": seen_endings.duplicate(),
		"pending_choice": str(flags.get("pending_choice", "")),
		"choice_open": _choice_open, "ending_open": _ending_open,
		"cutscene": not _cs.is_empty(),
		"attackers": _attackers.size(), "attackers_ko": _attackers_ko(),
		"text": objective_text()}

# ------------------------------------------------------------ interaction
func _near(pos: Vector3, radius: float) -> bool:
	var pp: Vector3 = _d.call("player_pos")
	return Vector2(pp.x - pos.x, pp.z - pos.z).length() < radius \
		and absf(pp.y - pos.y) < 3.0

func prompt_text() -> String:
	if not _cs.is_empty() or _choice_open != "" or _ending_open:
		return ""
	if failed:
		return "INTERACT - Retry: %s" % objective_title(objective)
	if _lore_prop != null and is_instance_valid(_lore_prop) \
			and _near(_lore_prop.global_position, 2.8):
		return "INTERACT - Take the hidden Vane file"
	match objective:
		"ch2_talk":
			if _near(POS_VICTOR, 3.8) and bool(_d.call("on_foot")):
				return "INTERACT - Talk to Victor Hale — Story"
		"ch2_cafe":
			if _near(POS_CAFE + Vector3(0, 0, 6), 5.0) \
					and bool(_d.call("on_foot")):
				return "INTERACT - Sit with Danny Cole at the café — Story"
		"ch3_talk":
			if _near(POS_HENRY, 3.8) and bool(_d.call("on_foot")):
				return "INTERACT - Talk to Henry Ward — Story"
		"ch3_harbor":
			if _near(POS_HARBOR_CRATE, 3.2) and bool(_d.call("on_foot")):
				return "INTERACT - Take the shipment ledger"
	return ""

func try_interact() -> bool:
	if _choice_open != "" or _ending_open:
		return true # a card owns the screen; touch a choice
	if not _cs.is_empty():
		advance_cutscene()
		return true
	if failed:
		retry_objective()
		return true
	if _lore_prop != null and is_instance_valid(_lore_prop) \
			and _near(_lore_prop.global_position, 2.8):
		_collect_lore(_lore_prop_id)
		return true
	match objective:
		"ch2_talk":
			if _near(POS_VICTOR, 3.8) and bool(_d.call("on_foot")):
				_cutscene_ch2_intro()
				return true
		"ch2_cafe":
			if _near(POS_CAFE + Vector3(0, 0, 6), 5.0) \
					and bool(_d.call("on_foot")):
				_cutscene_cafe()
				return true
		"ch3_talk":
			if _near(POS_HENRY, 3.8) and bool(_d.call("on_foot")):
				_cutscene_ch3_intro()
				return true
		"ch3_harbor":
			if _near(POS_HARBOR_CRATE, 3.2) and bool(_d.call("on_foot")):
				_take_ledger()
				return true
	return false

## [B] abandon: reset a started fight/escape to its checkpoint.
func abandon() -> bool:
	if _choice_open != "" or _ending_open:
		return true
	if failed:
		retry_objective()
		return true
	if objective in ["ch2_ambush", "ch3_defend", "ch3_escape", "ch3_chase"] \
			and stage > 0:
		_fail("You abandoned the objective")
		return true
	return false

func retry_objective() -> void:
	var cp := _checkpoint()
	_cleanup_actors()
	failed = false
	fail_reason = ""
	stage = 0
	_leave_t = 0.0
	_warned.clear()
	if objective == "ch3_escape":
		objective = "ch3_harbor" # ledger back on the crates
		chapter = 3
	timer = _objective_timer(objective)
	var crime: Node = _d.get("crime")
	if crime != null:
		crime.set("wanted_level", 0)
		crime.set("wanted_cooldown", 0.0)
		crime.set("is_jailed", false)
	_d.call("heal_player", 100.0)
	if cp != Vector3.ZERO:
		var hero: Node3D = _d.get("hero")
		if is_instance_valid(hero):
			hero.global_position = cp
			if "velocity" in hero:
				hero.set("velocity", Vector3.ZERO)
	_enter_objective()
	_refresh_marker()
	_toast(_t("Try again: %s", ": %s") % objective_title(objective))
	_d.call("_log", "story retry %s at %s" % [objective, str(cp)])

func _checkpoint() -> Vector3:
	match objective:
		"ch2_ambush": return POS_GARAGE + Vector3(6, 0.3, 0)
		"ch3_harbor", "ch3_escape": return POS_HARBOR + Vector3(-34, 0.3, 6)
		"ch3_defend": return POS_HOUSE + Vector3(0, 0.3, -7)
		"ch3_chase": return POS_HOTEL + Vector3(0, 0.3, 7)
	return Vector3.ZERO

func _fail(reason_ar: String) -> void:
	if failed or objective in ["ch1_jobs", "free_roam"]:
		return
	failed = true
	fail_reason = reason_ar
	_show_banner("Objective Failed", "%s — tap INTERACT to retry" % _tr(reason_ar),
		"mission_fail")
	_d.call("snd_stinger", "mission_fail")
	_d.call("_log", "story fail %s: %s" % [objective, reason_ar])
	save_to_disk()

func _on_player_down() -> void:
	if objective in ["ch2_ambush", "ch3_defend", "ch3_harbor",
			"ch3_escape", "ch3_chase"]:
		_fail("You went down during the objective")

func _on_player_arrested(_fine: int) -> void:
	if objective in ["ch2_ambush", "ch3_defend", "ch3_harbor",
			"ch3_escape", "ch3_chase"]:
		_fail("Arrested during the objective")

# ------------------------------------------------------------ progression
func _set_objective(id: String) -> void:
	_cleanup_actors()
	objective = id
	chapter = int(OBJ_CHAPTER[id])
	stage = 0
	failed = false
	fail_reason = ""
	_leave_t = 0.0
	_warned.clear()
	timer = _objective_timer(id)
	_enter_objective()
	_refresh_marker()
	save_to_disk()
	_d.call("_log", "story objective -> %s (chapter %d)" % [id, chapter])

func _next_objective() -> String:
	var i := OBJ_ORDER.find(objective)
	return str(OBJ_ORDER[i + 1]) if i >= 0 and i + 1 < OBJ_ORDER.size() \
		else "free_roam"

func _complete_objective(reward: int, toast_ar: String = "") -> void:
	var was := objective
	if reward > 0:
		_d.call("add_cash", reward)
	if toast_ar != "":
		_toast(toast_ar)
	_d.call("snd_stinger", "mission_complete")
	_set_objective(_next_objective())
	# P11-WS2: how you walk into the hotel is a choice.
	if was == "ch3_defend":
		_queue_choice("backup")

func _enter_objective() -> void:
	# Objective props/actors that exist from the start (streamed by
	# objective, freed on advance — nothing resident at spawn).
	match objective:
		"ch3_harbor":
			_make_prop(POS_HARBOR_CRATE, "ledger")
		"ch3_chase":
			_spawn_barai_outside()

func _chapter_complete(ch: int, sub_ar: String) -> void:
	_show_banner(_t("%s Complete", "%s") % chapter_title(ch), _tr(sub_ar),
		"mission_complete", 5.0)
	_d.call("snd_stinger", "mission_complete")
	_d.call("_log", "story chapter %d complete" % ch)

func _show_banner(title: String, sub: String, kind: String,
		hold: float = 3.6) -> void:
	title = _tr(title) # P8-1
	sub = _tr(sub)
	var banners := get_tree().get_first_node_in_group("promo_banners")
	if banners != null and banners.has_method("show_banner"):
		banners.call("show_banner", title, sub, kind, hold)
	else:
		_d.call("feedback", title + " — " + sub)

func _say(speaker_ar: String, line_ar: String) -> void:
	_toast_queue.append(_t("%s: \"%s\"", "%s: «%s»") % [_tr(speaker_ar), _tr(line_ar)]) # P8-1
	_d.call("_log", "story dialogue %s: %s" % [speaker_ar, line_ar])

func _toast(msg_ar: String) -> void:
	_toast_queue.append(_tr(msg_ar)) # P8-1

func _update_toasts(delta: float) -> void:
	_toast_t -= delta
	if _toast_t <= 0.0 and not _toast_queue.is_empty():
		_d.call("feedback", str(_toast_queue.pop_front()))
		_toast_t = 3.8

# ------------------------------------------------------------ interior hooks
## Called by InteriorManager.use_counter after the service action.
func on_counter_used(id: String) -> void:
	if not _cs.is_empty() or failed:
		return
	match objective:
		"ch2_gunshop":
			if id == "gunshop":
				_cutscene_counter("gunshop", "Jack Mercer", [
					["Jack Mercer", "That chip isn't spare parts, Alex. It's Silas Vane's whole ledger: protection money, shipments, and the names of everyone on his payroll."],
					["Alex", "Did Victor Hale know?"],
					["Jack Mercer", "Victor was protecting it without knowing. The chip is encrypted — the only man who can crack it is Walter Brooks at the downtown workshop."],
					["Jack Mercer", "And watch yourself: the thief who took Frank Doyle's bag and the men who attacked Henry Ward — all Vane's. You're on his radar now."],
				], "ch2_garage", 300)
		"ch2_garage":
			if id == "garage":
				_cutscene_counter("garage", "Walter Brooks", [
					["Walter Brooks", "I cracked the chip... unbelievable. Vane launders his money through the Corniche Hotel, and his shipments come through the harbor."],
					["Alex", "And the names on the payroll?"],
					["Walter Brooks", "One name is from inside the precinct, encrypted separately. Go to the hotel, ask Mr. Parker about suite 707, and watch his face."],
					["Walter Brooks", "Wait... that purple car outside isn't a customer's. Walk out with your eyes open, Alex."],
				], "ch2_ambush", 0)
		"ch2_hotel":
			if id == "hotel":
				_cutscene_counter("hotel", "Mr. Parker", [
					["Alex", "Suite 707 — whose name is the booking under?"],
					["Mr. Parker", "I... I don't know anything about that suite! Bookings come straight from management."],
					["Alex", "Your face just said everything, Mr. Parker."],
					["Mr. Parker", "Listen, Danny the mechanic is waiting for you at the Seaside Café. He told me to tell you. And don't come back here... please."],
				], "ch2_cafe", 500)
		"ch3_escape":
			if id == "police":
				var crime: Node = _d.get("crime")
				if crime != null:
					crime.set("wanted_level", 0)
					crime.set("wanted_cooldown", 0.0)
					if crime.has_signal("wanted_changed"):
						crime.wanted_changed.emit(0, "Story ledger handed in")
				_cutscene_counter("police", "Captain Marcus Reed", [
					["Captain Marcus Reed", "The harbor shipment ledger in your hand, with half the city chasing you? You're either mad or the bravest man in town."],
					["Alex", "The ledger has the name of the man on the take inside the precinct, sir."],
					["Captain Marcus Reed", "I know. I've been waiting for proof to nail him. From today you're under my protection — and Vane is under my eye."],
					["Captain Marcus Reed", "But be careful: when Vane loses a shipment, he goes after the people you love. Go check on Mrs. Russo."],
				], "ch3_house", 1500)
		"ch3_house":
			if id == "house":
				_cutscene_counter("house", "Mrs. Russo", [
					["Mrs. Russo", "Alex! You've grown, my boy. Sit, food is ready, and don't tell me you're full — I know you."],
					["Alex", "Mrs. Russo, was Tony hiding Vane's accounts here?"],
					["Mrs. Russo", "I knew, and I stayed silent to protect him. But Vane sent me a threat yesterday... he said he'd come take what's his."],
					["Alex", "Nobody touches this house while I'm here."],
				], "ch3_defend", 0)
		"ch3_finale":
			if id == "hotel":
				# P11-WS2: resume a kingpin deal interrupted by a
				# quit; never replay the confrontation over a
				# pending finale choice.
				if str(flags.get("ending_pending", "")) == "kingpin":
					_cutscene_gang_epilogue()
				elif stage == 0 \
						and str(flags.get("pending_choice", "")) == "":
					_cutscene_finale()

## Called by InteriorManager.collect_secret.
func on_secret_collected(id: String) -> void:
	if SECRET_LINES.has(id):
		_toast(str(SECRET_LINES[id]))
	var n := InteriorMgrScript.secrets_found_ids().size()
	if n >= 5 and not bool(flags.get("secrets_5", false)):
		flags["secrets_5"] = true
		_d.call("add_cash", 500)
		_show_banner("5 Hidden Secrets!", "Exploration bonus +500 CR", "milestone")
	if n >= 10 and not bool(flags.get("secrets_10", false)):
		flags["secrets_10"] = true
		_d.call("add_cash", 1500)
		_show_banner("All 10 Secrets!", "You know this city better than its own people +1500 CR",
			"milestone", 5.0)
	save_to_disk()

func _collect_lore(id: String) -> void:
	if id == "" or lore_found.has(id):
		return
	lore_found.append(id)
	_d.call("add_cash", 150)
	_d.call("snd_pickup")
	_toast(str(LORE.get(id, "Vane File")))
	_show_banner(_t("Vane File %d/5", "%d/5") % lore_found.size(),
		"+150 CR — the truth comes together piece by piece", "reward")
	if lore_found.size() >= LORE.size() and not bool(flags.get("lore_all", false)):
		flags["lore_all"] = true
		_d.call("add_cash", 1000)
		_show_banner("Vane Files Complete!", "The picture is complete +1000 CR", "milestone", 5.0)
	if _lore_prop != null and is_instance_valid(_lore_prop):
		_lore_prop.queue_free()
	_lore_prop = null
	_lore_prop_id = ""
	save_to_disk()

## Lore prop exists only while the hero is inside its building.
func _update_lore_prop() -> void:
	var inside := InteriorMgrScript.inside_id
	var want := inside if LORE.has(inside) and not lore_found.has(inside) \
		else ""
	if want == _lore_prop_id and (want == "" or is_instance_valid(_lore_prop)):
		if _lore_prop != null and is_instance_valid(_lore_prop):
			_lore_prop.rotation.y += 0.02
		return
	if _lore_prop != null and is_instance_valid(_lore_prop):
		_lore_prop.queue_free()
	_lore_prop = null
	_lore_prop_id = want
	if want == "":
		return
	var mgr := InteriorMgrScript.instance
	if mgr == null:
		return
	var e: Node3D = mgr.call("get_enterable", want)
	if e == null or not bool(e.get("built")):
		_lore_prop_id = ""
		return
	var secret_pos: Vector3 = e.call("secret_world_pos")
	var entry_pos: Vector3 = e.call("entry_spawn_world")
	var pos := secret_pos.lerp(entry_pos, 0.35) + Vector3(0, 0.55, 0)
	_lore_prop = _make_prop(pos, "lore", false)
	_d.call("_log", "story lore prop %s at %s" % [want, str(pos)])

# ------------------------------------------------------------ actors/props
func _shared_mat(c: Color, emission: float = 0.0) -> StandardMaterial3D:
	var key := "%s|%.2f" % [c.to_html(), emission]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.8
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emission
	_mat_cache[key] = m
	return m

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

func _dress_actor(npc, vest: Color, name_ar: String) -> void:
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
	if name_ar != "":
		var label := Label3D.new()
		label.text = _tr(name_ar) # P8-1
		label.visibility_range_end = 90.0
		label.position = Vector3(0, 2.32, 0)
		label.font_size = 52
		label.pixel_size = 0.0058
		label.modulate = Color(1.0, 0.85, 0.35)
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
		standing: bool = true):
	var crime: Node = _d.get("crime")
	var npc = crime.call("_spawn_faction_npc", faction, 0, pos)
	npc.set("home_pos", pos)
	npc.set("patrol_target", pos)
	if standing:
		npc.set("speed", 0.0)
		_standing[npc] = pos
	_dress_actor(npc, vest, name_ar)
	return npc

func _free_actor(npc) -> void:
	if npc == null or not is_instance_valid(npc):
		return
	_standing.erase(npc)
	var crime: Node = _d.get("crime")
	if crime != null:
		(crime.get("_npcs") as Array).erase(npc)
	(npc as Node3D).queue_free()

func _cleanup_actors() -> void:
	for role in _actors.keys():
		_free_actor(_actors[role])
	_actors.clear()
	for a in _attackers:
		_free_actor(a)
	_attackers.clear()
	for p in _props:
		if is_instance_valid(p):
			(p as Node3D).queue_free()
	_props.clear()
	_standing.clear()

func _attackers_ko() -> int:
	var n := 0
	for a in _attackers:
		if is_instance_valid(a) and int(a.get("ai_state")) == 3:
			n += 1
	return n

func _spawn_attackers(faction: int, centre: Vector3, count: int,
		vest: Color, name_ar: String) -> void:
	for i in range(count):
		var ang := TAU * float(i) / float(count) + 0.6
		var pos := centre + Vector3(cos(ang) * 9.0, 0.25, sin(ang) * 9.0)
		var npc = _spawn_actor(faction, pos, vest, name_ar, false)
		npc.set("ai_state", 2) # ATTACK: hunt the hero as a group
		npc.set("speed", 4.2)
		_attackers.append(npc)
	_d.call("_log", "story attackers x%d faction=%d at %s" % [
		count, faction, str(centre)])

func _make_prop(pos: Vector3, kind: String, tracked: bool = true) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.52, 0.38, 0.22) if kind == "ledger" \
		else Vector3(0.44, 0.08, 0.32)
	mi.mesh = bm
	mi.material_override = _shared_mat(
		Color(0.16, 0.12, 0.10) if kind == "ledger"
		else Color(0.95, 0.78, 0.30), 0.55)
	mi.position.y = 0.35 if kind == "ledger" else 0.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	var label := Label3D.new()
	label.text = _t("Shipment Ledger", "Shipment Ledger") if kind == "ledger" else _t("Vane File", "Vane File")
	label.position = Vector3(0, 1.05 if kind == "ledger" else 0.55, 0)
	label.font_size = 48
	label.pixel_size = 0.0058
	label.modulate = Color(1.0, 0.85, 0.35)
	label.outline_size = 10
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	root.add_child(label)
	add_child(root)
	if tracked:
		_props.append(root)
	return root

func _build_beacon() -> void:
	_beacon = MeshInstance3D.new()
	_beacon.name = "StoryBeacon"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.55
	cyl.bottom_radius = 1.55
	cyl.height = 44.0
	cyl.radial_segments = 18
	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beacon_mat.albedo_color = Color(1.0, 0.82, 0.25, 0.22)
	_beacon_mat.emission_enabled = true
	_beacon_mat.emission = Color(1.0, 0.82, 0.25)
	_beacon_mat.emission_energy_multiplier = 2.2
	cyl.material = _beacon_mat
	_beacon.mesh = cyl
	_beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon.visible = false
	add_child(_beacon)

func _build_marker() -> void:
	_marker = Node3D.new()
	_marker.name = "StoryMarker"
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.45
	tm.outer_radius = 1.65
	tm.rings = 32
	tm.ring_segments = 6
	ring.mesh = tm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.82, 0.25, 0.9)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.82, 0.25)
	mat.emission_energy_multiplier = 1.8
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = mat
	ring.position.y = 0.12
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.add_child(ring)
	_marker_label = Label3D.new()
	_marker_label.position = Vector3(0, 3.1, 0)
	_marker_label.font_size = 64
	_marker_label.pixel_size = 0.0072
	_marker_label.modulate = Color(1.0, 0.82, 0.25)
	_marker_label.outline_size = 12
	_marker_label.outline_modulate = Color(0, 0, 0, 0.85)
	_marker_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_marker.add_child(_marker_label)
	_marker.visible = false
	add_child(_marker)

func _refresh_marker() -> void:
	if _marker == null:
		return
	var talk := {"ch2_talk": [POS_VICTOR, _t("★ Story: Victor Hale", "")],
		"ch3_talk": [POS_HENRY, _t("★ Story: Henry Ward", "")],
		"ch2_cafe": [POS_CAFE + Vector3(0, 0, 6), _t("★ Story: Danny", "")]}
	if talk.has(objective) and not failed:
		_marker.position = talk[objective][0]
		_marker_label.text = str(talk[objective][1])
		_marker.visible = true
	else:
		_marker.visible = false

# ------------------------------------------------------------ cutscenes
func _build_cutscene_ui() -> void:
	_cs_cam = Camera3D.new()
	_cs_cam.name = "StoryCutsceneCamera"
	_cs_cam.fov = 55.0
	_cs_cam.near = 0.05
	_cs_cam.far = 1400.0
	add_child(_cs_cam)
	_cs_layer = CanvasLayer.new()
	_cs_layer.name = "StoryCutsceneLayer"
	_cs_layer.layer = 40
	add_child(_cs_layer)
	_cs_top = ColorRect.new()
	_cs_top.color = Color(0, 0, 0, 0.92)
	_cs_top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_cs_top.custom_minimum_size = Vector2(0, 64)
	_cs_top.offset_bottom = 64
	_cs_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cs_top.visible = false
	_cs_layer.add_child(_cs_top)
	_cs_bottom = ColorRect.new()
	_cs_bottom.color = Color(0, 0, 0, 0.92)
	_cs_bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_cs_bottom.offset_top = -64
	_cs_bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cs_bottom.visible = false
	_cs_layer.add_child(_cs_bottom)
	_cs_panel = PanelContainer.new()
	_cs_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_cs_panel.position = Vector2(-390, -215)
	_cs_panel.custom_minimum_size = Vector2(780, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.05, 0.09, 0.94)
	sb.border_color = Color(1.0, 0.82, 0.25)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(18)
	_cs_panel.add_theme_stylebox_override("panel", sb)
	_cs_panel.visible = false
	_cs_panel.gui_input.connect(_on_cs_panel_input)
	_cs_layer.add_child(_cs_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_cs_panel.add_child(vbox)
	_cs_speaker = Label.new()
	_cs_speaker.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_cs_speaker.add_theme_font_size_override("font_size", 20)
	_cs_speaker.add_theme_color_override("font_color", Color(1.0, 0.82, 0.25))
	vbox.add_child(_cs_speaker)
	_cs_text = Label.new()
	_cs_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_cs_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_cs_text.add_theme_font_size_override("font_size", 22)
	_cs_text.add_theme_color_override("font_color", Color(0.96, 0.97, 1.0))
	vbox.add_child(_cs_text)
	var hint := Label.new()
	hint.text = "Tap NEXT to continue"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.add_theme_font_size_override("font_size", 14)
	hint.add_theme_color_override("font_color", Color(0.70, 0.78, 0.88))
	vbox.add_child(hint)
	_cs_skip_btn = Button.new()
	_cs_skip_btn.text = "Skip scene"
	_cs_skip_btn.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_cs_skip_btn.position = Vector2(224, 76) # clear of minimap + weapon disc
	_cs_skip_btn.custom_minimum_size = Vector2(110, 44)
	_cs_skip_btn.visible = false
	_cs_skip_btn.pressed.connect(skip_cutscene)
	_cs_layer.add_child(_cs_skip_btn)

func _on_cs_panel_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		advance_cutscene()

## lines: [[speaker, text], ...]; shots: [[cam_pos, look_pos], ...]
## (shot i frames line i, clamped). on_done_id is dispatched in
## _cutscene_done so saves/harness never hold callables.
func play_cutscene(lines: Array, shots: Array, on_done_id: String) -> void:
	if lines.is_empty():
		_cutscene_done(on_done_id)
		return
	_cs = {"lines": lines, "shots": shots, "idx": 0, "t": 0.0,
		"on_done": on_done_id}
	var hero: Node3D = _d.get("hero")
	if is_instance_valid(hero) and "control_enabled" in hero:
		hero.set("control_enabled", false)
	_cs_top.visible = true
	_cs_bottom.visible = true
	_cs_panel.visible = true
	_cs_skip_btn.visible = true
	_cs_cam.current = true
	_show_cs_line()
	_d.call("_log", "story cutscene start %s lines=%d" % [on_done_id, lines.size()])

func _show_cs_line() -> void:
	var idx := int(_cs["idx"])
	var line: Array = _cs["lines"][idx]
	_cs_speaker.text = _tr(str(line[0])) # P8-1 cutscene dialogue
	_cs_text.text = _t("\"%s\"", "«%s»") % _tr(str(line[1]))
	_cs_speaker.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if _is_en() else HORIZONTAL_ALIGNMENT_RIGHT
	_cs_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if _is_en() else HORIZONTAL_ALIGNMENT_RIGHT
	_cs["t"] = 0.0
	_d.call("_log", "story cutscene %s: %s" % [str(line[0]), str(line[1])])

func advance_cutscene() -> void:
	if _cs.is_empty():
		return
	var now := Time.get_ticks_msec()
	if now - _cs_last_advance_msec < 250:
		return # G reaches us via director + own input; count once
	_cs_last_advance_msec = now
	_cs["idx"] = int(_cs["idx"]) + 1
	if int(_cs["idx"]) >= (_cs["lines"] as Array).size():
		_end_cutscene()
	else:
		_show_cs_line()

func skip_cutscene() -> void:
	if not _cs.is_empty():
		_d.call("_log", "story cutscene skipped %s" % str(_cs["on_done"]))
		_end_cutscene()

func _end_cutscene() -> void:
	var done_id := str(_cs.get("on_done", ""))
	_cancel_cutscene()
	_cutscene_done(done_id)

func _cancel_cutscene() -> void:
	_cs = {}
	if _cs_top:
		_cs_top.visible = false
		_cs_bottom.visible = false
		_cs_panel.visible = false
		_cs_skip_btn.visible = false
	var hero: Node3D = _d.get("hero") if _d else null
	if is_instance_valid(hero):
		if "control_enabled" in hero:
			hero.set("control_enabled", true)
		var cam = hero.get("camera")
		if cam != null and is_instance_valid(cam):
			(cam as Camera3D).current = true

func _update_cutscene(delta: float) -> void:
	if _cs.is_empty():
		return
	_cs["t"] = float(_cs["t"]) + delta
	var hero: Node3D = _d.get("hero")
	if is_instance_valid(hero) and "velocity" in hero:
		hero.set("velocity", Vector3.ZERO)
	var shots: Array = _cs["shots"]
	if not shots.is_empty():
		var idx := mini(int(_cs["idx"]), shots.size() - 1)
		var shot: Array = shots[idx]
		var cam_pos: Vector3 = shot[0]
		var look: Vector3 = shot[1]
		# Slow push-in over the line; smooth between shots.
		var push := clampf(float(_cs["t"]) / 5.0, 0.0, 1.0) * 0.10
		var target_pos := cam_pos.lerp(look, push)
		if _cs_cam.global_position == Vector3.ZERO \
				or _cs_cam.global_position.distance_to(target_pos) > 60.0:
			_cs_cam.global_position = target_pos
		else:
			_cs_cam.global_position = _cs_cam.global_position.lerp(
				target_pos, clampf(delta * 2.2, 0.0, 1.0))
		if _cs_cam.global_position.distance_squared_to(look) > 0.01:
			_cs_cam.look_at(look, Vector3.UP)
	if float(_cs["t"]) > 6.5:
		advance_cutscene()

func _unhandled_input(event: InputEvent) -> void:
	# P11-WS2 desktop convenience; touch buttons are the real UI.
	if _choice_open != "":
		if event is InputEventKey and event.pressed and not event.echo \
				and event.keycode in [KEY_1, KEY_2, KEY_3]:
			_pick_choice(int(event.keycode) - KEY_1)
			get_viewport().set_input_as_handled()
		return
	if _ending_open:
		if event is InputEventKey and event.pressed and not event.echo \
				and event.keycode in [KEY_SPACE, KEY_ENTER, KEY_E]:
			_on_ending_continue()
			get_viewport().set_input_as_handled()
		return
	if _cs.is_empty():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_SPACE, KEY_E]:
			advance_cutscene()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_X:
			skip_cutscene()
			get_viewport().set_input_as_handled()

## Two-shot framing for a conversation at `focus` (NPC) with the hero.
func _two_shots(focus: Vector3) -> Array:
	var pp: Vector3 = _d.call("player_pos")
	var mid := (focus + pp) * 0.5 + Vector3(0, 1.25, 0)
	var axis := pp - focus
	axis.y = 0.0
	if axis.length() < 0.5:
		axis = Vector3(0, 0, 1)
	axis = axis.normalized()
	var side := Vector3(-axis.z, 0, axis.x)
	return [
		[mid + side * 3.4 + axis * 1.2 + Vector3(0, 0.9, 0), mid],
		[focus + axis * 2.4 + side * 1.1 + Vector3(0, 1.65, 0),
			focus + Vector3(0, 1.35, 0)],
		[pp + axis * -2.2 + side * -1.0 + Vector3(0, 1.65, 0),
			pp + Vector3(0, 1.35, 0)],
		[mid - side * 3.2 + Vector3(0, 1.1, 0), mid],
	]

## Interior counter conversation: camera stays inside the room cell,
## framed from the entry side toward counter NPC + hero.
func _cutscene_counter(building_id: String, npc_name: String, lines: Array,
		next_objective: String, reward: int) -> void:
	var mgr := InteriorMgrScript.instance
	var shots: Array = []
	if mgr != null:
		var e: Node3D = mgr.call("get_enterable", building_id)
		if e != null and bool(e.get("built")):
			var counter: Vector3 = e.call("counter_world_pos")
			var npc_pos: Vector3 = e.call("npc_world_pos")
			var entry: Vector3 = e.call("entry_spawn_world")
			var pp: Vector3 = _d.call("player_pos")
			var mid := (npc_pos + pp) * 0.5 + Vector3(0, 1.2, 0)
			var to_entry := entry - counter
			to_entry.y = 0.0
			to_entry = to_entry.normalized() if to_entry.length() > 0.5 \
				else Vector3(0, 0, 1)
			var side := Vector3(-to_entry.z, 0, to_entry.x)
			shots = [
				[mid + to_entry * 2.6 + side * 1.5 + Vector3(0, 0.8, 0), mid],
				[npc_pos + to_entry * 2.3 + side * 0.9 + Vector3(0, 1.6, 0),
					npc_pos + Vector3(0, 1.35, 0)],
				[pp + to_entry * 2.0 - side * 0.9 + Vector3(0, 1.6, 0),
					pp + Vector3(0, 1.35, 0)],
				[mid + to_entry * 3.1 - side * 1.4 + Vector3(0, 1.0, 0), mid],
			]
	if shots.is_empty():
		shots = _two_shots(_d.call("player_pos") + Vector3(0, 0, -2))
	_cs_pending_next = next_objective
	_cs_pending_reward = reward
	play_cutscene(lines, shots, "counter_next")

var _cs_pending_next: String = ""
var _cs_pending_reward: int = 0

func _cutscene_done(done_id: String) -> void:
	match done_id:
		"counter_next":
			var nxt := _cs_pending_next
			var reward := _cs_pending_reward
			_cs_pending_next = ""
			_cs_pending_reward = 0
			if reward > 0:
				_d.call("add_cash", reward)
			_d.call("snd_stinger", "mission_complete")
			_set_objective(nxt)
			# P11-WS2 choice cards at the two evidence beats.
			if nxt == "ch2_ambush":
				_queue_choice("chip")
			elif nxt == "ch3_house":
				_queue_choice("ledger")
		"ch2_intro":
			_set_objective("ch2_gunshop")
		"cafe":
			_finish_chapter2()
		"ch3_intro":
			_set_objective("ch3_harbor")
		"finale":
			# P11-WS2: Vane's offer — the choice card decides
			# deal vs chase (see _resolve_finale).
			stage = 1
			_queue_choice("finale")
		"epilogue":
			_finish_chapter3()

# ------------------------------------------------------------ story beats
func _giver_actor(mission_id: String, pos: Vector3, vest: Color,
		name_ar: String):
	# Reuse MissionSystem's streamed giver when present (no doubles).
	var givers: Dictionary = _missions.get("_giver_actors")
	var npc = givers.get(mission_id)
	if npc != null and is_instance_valid(npc):
		return npc
	npc = _spawn_actor(0, pos + Vector3(0, 0.25, 0), vest, name_ar)
	_actors["talk"] = npc
	return npc

func _cutscene_ch2_intro() -> void:
	_giver_actor("delivery", POS_VICTOR, Color(0.45, 0.85, 0.45), "Victor Hale")
	var lines := [
		["Victor Hale", "Alex... the crate you delivered to Elena Brooks wasn't only spare parts. There was an accounts chip hidden in the lining."],
		["Alex", "What chip, Victor? And how do you know?"],
		["Victor Hale", "Marcus Reed confessed to me. He works for Silas Vane in secret, and the chip fell into his hands by mistake."],
		["Victor Hale", "Vane is behind Tony Russo's protection money, Frank Doyle's bag, and the attack on Henry Ward. Every job you did was bringing you closer to him."],
		["Alex", "Where is the chip now?"],
		["Victor Hale", "Elena Brooks hid it with Jack Mercer at the gun shop. Go to him, he'll tell you what to do. And take care of yourself, son."],
	]
	play_cutscene(lines, _two_shots(POS_VICTOR), "ch2_intro")

func _cutscene_cafe() -> void:
	var karim_pos := POS_CAFE + Vector3(1.5, 0.25, 6)
	var karim = _spawn_actor(0, karim_pos, Color(0.35, 0.65, 1.0),
		"Danny Cole, the Mechanic")
	_actors["karim"] = karim
	# Scenic opener: high over the promenade, sea + hotel row behind.
	var scenic := [Vector3(-398, 12, -884), Vector3(-472, 3, -928)]
	var shots := [scenic] + _two_shots(karim_pos)
	var lines := [
		["Danny Cole, the Mechanic", "Look at the sea, Alex... this Corniche is the most beautiful thing in the city, and Vane wants to buy it all with dirty money."],
		["Alex", "Mr. Parker said you were waiting for me. How did you know I was coming?"],
		["Danny Cole, the Mechanic", "I repair the hotel's cars, I hear everything. Vane has a big shipment coming into the harbor, and its ledger is the proof that brings him down."],
		["Danny Cole, the Mechanic", "But before you move, Henry Ward the witness needs you. He says Vane has started threatening the people around you."],
		["Alex", "Then we end this story at the roots."],
	]
	play_cutscene(lines, shots, "cafe")

func _finish_chapter2() -> void:
	if not bool(flags.get("ch2_reward", false)):
		flags["ch2_reward"] = true
		_d.call("add_cash", 2500)
		#  's gift: SMG unlocked with reserve ammo.
		var crime: Node = _d.get("crime")
		if crime != null:
			var weapons: Array = crime.get("weapons")
			if weapons.size() > 2:
				weapons[2]["unlocked"] = true
				weapons[2]["reserve"] = int(weapons[2]["reserve"]) + 120
		unlocks["smg_gift"] = true
		_show_banner("A Gift from Jack Mercer", "The Compact SMG is yours — tap WEAPON + ammo", "weapon")
	_chapter_complete(2, "Vane knows your name now. Go to Henry Ward")
	_set_objective("ch3_talk")

func _cutscene_ch3_intro() -> void:
	_giver_actor("escort", POS_HENRY, Color(0.45, 0.95, 0.90), "Henry Ward")
	var lines := [
		["Henry Ward", "Alex, my lawyer says my case has become Vane's whole case. And he won't stay quiet."],
		["Alex", "Danny says the next shipment is at the harbor, and its ledger is complete proof."],
		["Henry Ward", "The ledger sits in the heart of the harbor gang's turf, and its guards don't joke around. Take it, and police and gang will chase you at once."],
		["Henry Ward", "Hand it to Captain Marcus Reed at the downtown precinct yourself. He's the only one I trust there."],
		["Alex", "I'll get it. And Vane will learn this city has people who protect it."],
	]
	play_cutscene(lines, _two_shots(POS_HENRY), "ch3_intro")

func _take_ledger() -> void:
	for p in _props:
		if is_instance_valid(p):
			(p as Node3D).queue_free()
	_props.clear()
	_d.call("snd_pickup")
	_d.call("report_crime", 2, _t("Stole the harbor shipment ledger", ""), "story_ledger", 1.0)
	var gangs: Node = _d.get("gangs")
	if gangs != null:
		gangs.call("make_hostile", 2, _t("The harbor gang saw you take the ledger!", ""))
	_spawn_attackers(2, POS_HARBOR_CRATE, 2, Color(0.20, 0.85, 0.78),
		"Harbor Guard")
	_say("Captain Awad", "That ledger will cost you your neck, Alex!")
	_toast("Ledger taken! Escape to the downtown police station")
	_set_objective_keep_attackers("ch3_escape")

## Advance without freeing the attackers spawned for the escape.
func _set_objective_keep_attackers(id: String) -> void:
	var keep := _attackers.duplicate()
	_attackers.clear()
	_set_objective(id)
	_attackers = keep

func _spawn_barai_outside() -> void:
	if is_instance_valid(_actors.get("barai")):
		return
	var pos := POS_HOTEL + Vector3(3.0, 0.25, 6.0)
	var barai = _spawn_actor(4, pos, Color(0.12, 0.10, 0.16),
		"Silas Vane")
	_actors["barai"] = barai
	_barai_route_i = 0
	_barai_t = 0.0

func _cutscene_finale() -> void:
	#  himself waits in the lobby, beside the counter.
	var mgr := InteriorMgrScript.instance
	var shots: Array = []
	var barai_pos := POS_HOTEL + Vector3(0, -5.9, 0)
	if mgr != null:
		var e: Node3D = mgr.call("get_enterable", "hotel")
		if e != null and bool(e.get("built")):
			var npc_pos: Vector3 = e.call("npc_world_pos")
			var entry: Vector3 = e.call("entry_spawn_world")
			barai_pos = npc_pos + Vector3(2.8, 0.1, 0) # clear of  label
			var pp: Vector3 = _d.call("player_pos")
			var mid := (barai_pos + pp) * 0.5 + Vector3(0, 1.2, 0)
			var to_entry := entry - npc_pos
			to_entry.y = 0.0
			to_entry = to_entry.normalized() if to_entry.length() > 0.5 \
				else Vector3(0, 0, 1)
			var side := Vector3(-to_entry.z, 0, to_entry.x)
			shots = [
				[mid + to_entry * 3.0 + side * 1.6 + Vector3(0, 0.9, 0), mid],
				[barai_pos + to_entry * 2.4 + side * 0.8 + Vector3(0, 1.6, 0),
					barai_pos + Vector3(0, 1.4, 0)],
				[pp + to_entry * 2.1 - side * 0.9 + Vector3(0, 1.6, 0),
					pp + Vector3(0, 1.35, 0)],
				[mid + to_entry * 3.4 - side * 1.5 + Vector3(0, 1.1, 0), mid],
				[barai_pos + to_entry * 1.9 + Vector3(0, 1.7, 0),
					barai_pos + Vector3(0, 1.45, 0)],
			]
	var barai = _spawn_actor(4, barai_pos, Color(0.12, 0.10, 0.16),
		"Silas Vane")
	_actors["barai"] = barai
	# Low tier: no lobby bystanders (cutscene dressing scale).
	var settings := get_tree().get_first_node_in_group("settings")
	_quality_level = int(settings.get("current_level")) if settings else 1
	if _quality_level > 0 and mgr != null:
		var e2: Node3D = mgr.call("get_enterable", "hotel")
		if e2 != null and bool(e2.get("built")):
			var entry2: Vector3 = e2.call("entry_spawn_world")
			for i in range(2):
				var by = _spawn_actor(0,
					entry2 + Vector3(-2.5 + float(i) * 5.0, 0.1, -1.5),
					Color(0.55, 0.50, 0.45), "")
				_actors["bystander%d" % i] = by
	if shots.is_empty():
		shots = _two_shots(barai_pos)
	var lines := [
		["Silas Vane", "Alex... the boy who ruined a year of my work in a week. Do you know what I paid just to learn your name?"],
		["Alex", "I saved you the trouble. I came myself."],
		["Silas Vane", "This city is mine: the harbor, the hotel, even the precinct has my man on payroll. You're just a kid chasing an illusion."],
		["Alex", "The ledger and the chip are with Captain Marcus Reed now. The illusion is the one you're living in, Vane."],
		["Silas Vane", "Then there's nothing left to say... Get him!"],
	]
	play_cutscene(lines, shots, "finale")

func _cutscene_epilogue() -> void:
	# / arrive where  actually fell, not at the hotel door.
	var pp0: Vector3 = _d.call("player_pos")
	var samih_pos := pp0 + Vector3(-2.2, 0.25, 2.2)
	var samih = _spawn_actor(3, samih_pos, Color(0.14, 0.26, 0.58),
		"Captain Marcus Reed")
	_actors["samih"] = samih
	var karim_pos := pp0 + Vector3(2.6, 0.25, 2.6)
	var karim = _spawn_actor(0, karim_pos, Color(0.35, 0.65, 1.0),
		"Danny Cole, the Mechanic")
	_actors["karim"] = karim
	var scenic := [pp0 + Vector3(24, 12, 18), pp0 + Vector3(-30, 2, -6)]
	var shots := _two_shots(samih_pos) + [scenic]
	# P11-WS2: the epilogue speaks the ending the path earned.
	var lines := [
		["Captain Marcus Reed", "Silas Vane is under arrest, and the ledger and chip closed the case. This city owes you, Alex."],
		["Danny Cole, the Mechanic", "I came to the Corniche for fish and ended up in an action movie. Next time, the sea — no gangs."],
		["Captain Marcus Reed", "The hotel, the workshop and the precinct are your home now: free stays at the hotel, and your fines with me at half price."],
		["Alex", "This city is home to all of us. And it still holds secrets and stories worth living."],
	]
	if str(flags.get("ending_pending", "")) == "legend":
		lines = [
			["Captain Marcus Reed", "Vane is under arrest, Alex. The badge is yours if you want it — my precinct could use a man like you."],
			["Alex", "Thank you, Captain. But I don't wear badges, and I don't take orders. From anyone."],
			["Danny Cole, the Mechanic", "He turned down Vane's money AND the police badge. The Corniche will tell this story for years!"],
			["Alex", "This city is home to all of us. And it still holds secrets and stories worth living."],
		]
	play_cutscene(lines, shots, "epilogue")

func _finish_chapter3() -> void:
	# P11-WS2: the ending the path earned (old saves mid-chase with
	# no pending ending get the original police-hero ending).
	var ending := str(flags.get("ending_pending", ""))
	if not ENDINGS.has(ending):
		ending = "shield"
	ending_id = ending
	flags.erase("ending_pending")
	story_done = true
	if not seen_endings.has(ending):
		seen_endings.append(ending)
	if not bool(flags.get("ch3_reward", false)):
		flags["ch3_reward"] = true
		unlocks["hotel_free"] = true
		var pickups := get_tree().get_first_node_in_group("pickups")
		match ending:
			"kingpin":
				_d.call("add_cash", 8000, "Vane's partner")
				unlocks["gang_kingpin"] = true
				var crime: Node = _d.get("crime")
				if crime != null:
					crime.set("wanted_level", 0)
					crime.set("wanted_cooldown", 0.0)
				# The Violet crew answers to you now.
				var gangs: Node = _d.get("gangs")
				if gangs != null and gangs.has_method("capture_turf") \
						and not bool(gangs.call("is_turf_owned", 4)):
					gangs.call("capture_turf", 4)
			"legend":
				_d.call("add_cash", 6500, "The legend's reward")
				unlocks["legend"] = true
				if pickups != null and pickups.has_method("set_armor"):
					pickups.call("set_armor", 100.0)
				var gangs2: Node = _d.get("gangs")
				var eco: Node = gangs2.get("economy") if gangs2 else null
				if eco != null and eco.has_method("add_xp"):
					eco.call("add_xp", 300, "legend_ending")
			_: # shield — the original ending's rewards
				_d.call("add_cash", 5000, "Key to the City")
				unlocks["fine_half"] = true
				if pickups != null and pickups.has_method("set_armor"):
					pickups.call("set_armor", 100.0)
	_d.call("snd_stinger", "mission_complete")
	_d.call("_log", "story chapter 3 complete ending=%s seen=%s" % [
		ending, str(seen_endings)])
	_publish_news("The Vane story ends: %s" % str(ENDINGS[ending]["title"]))
	_phone_message("Danny", "It's over, hero. %s — that's what they're calling you now." % str(ENDINGS[ending]["title"]))
	_set_objective("free_roam") # saves ending + seen_endings too
	_show_ending_screen(ending)

# ------------------------------------------------------------ per-frame
func _process(delta: float) -> void:
	if _d == null:
		return
	_time += delta
	_update_toasts(delta)
	_update_cutscene(delta)
	_update_standing(delta)
	_poll_dress()
	if _beacon != null:
		var show := not bool(_missions.call("is_active")) \
			and bool(story_banner().get("show", false)) and not failed
		_beacon.visible = show
		if show:
			_beacon.global_position = objective_target() + Vector3(0, 21, 0)
			_beacon.rotate_y(delta * 1.6)
	_tick_t -= delta
	if _tick_t > 0.0:
		return
	_tick_t = 0.15
	_update_lore_prop()
	_maybe_show_pending_choice() # P11-WS2
	# Resume an interrupted kingpin deal once back inside the hotel.
	if objective == "ch3_finale" and _cs.is_empty() \
			and _choice_open == "" and not failed \
			and str(flags.get("ending_pending", "")) == "kingpin" \
			and InteriorMgrScript.inside_id == "hotel":
		_cutscene_gang_epilogue()
	if failed or not _cs.is_empty():
		return
	if bool(_missions.call("is_active")):
		return # a Chapter-1 job owns the stage right now
	match objective:
		"ch1_jobs":
			if int(_missions.get("completed")) >= 5:
				_chapter_complete(1,
					"All the jobs are done... but the story is just beginning. Victor Hale needs you")
				_set_objective("ch2_talk")
		"ch2_ambush":
			_update_fight(POS_GARAGE, 4, 3, Color(0.55, 0.20, 0.75),
				"Gang Man", "Walter Brooks", "They were waiting for you! The chip is yours now — go to the hotel and ask about suite 707.",
				800)
		"ch3_defend":
			_update_fight(POS_HOUSE, 1, 4, Color(0.85, 0.20, 0.20),
				"Vane's Man", "Mrs. Russo", "God protect you, son. Vane himself is waiting at the hotel... go face him and finish this.",
				1200)
		"ch3_escape":
			timer -= 0.15
			if timer <= 0.0:
				_fail("The ledger reached Vane's men before the precinct")
			elif bool((_d.get("crime") as Node).get("is_jailed")):
				_fail("Arrested with the ledger on you")
		"ch3_chase":
			_update_chase(0.15)
		"ch3_harbor":
			if _near(POS_HARBOR_CRATE, 26.0) and not _warned.has("harbor"):
				_warned["harbor"] = true
				_say("Captain Awad", "Who's this entering our turf? Eyes on the crates, boy!")

func _update_standing(delta: float) -> void:
	var pp: Vector3 = _d.call("player_pos")
	for npc in _standing.keys():
		if not is_instance_valid(npc):
			_standing.erase(npc)
			continue
		if int(npc.get("ai_state")) == 3:
			continue
		if int(npc.get("ai_state")) == 2:
			npc.set("ai_state", 0)
		var home: Vector3 = _standing[npc]
		var node := npc as Node3D
		node.global_position.x = home.x
		node.global_position.z = home.z
		if home.y < -2.0:
			node.global_position.y = home.y # interior cell actor
		npc.set("patrol_target", home)
		npc.set("home_pos", home)
		var to_p := pp - node.global_position
		to_p.y = 0.0
		if to_p.length() < 16.0 and to_p.length() > 0.5:
			var yaw := atan2(-to_p.x, -to_p.z)
			node.rotation.y = lerp_angle(node.rotation.y, yaw,
				clampf(delta * 5.0, 0.0, 1.0))
		var ap = npc.get("anim_player")
		if ap != null and ap.has_animation("Idle") \
				and str(ap.current_animation) != "Idle":
			ap.play("Idle", 0.25)
			npc.set("cur_anim", "Walk")

## Ambush/defend: attackers spawn when the hero steps back outside.
func _update_fight(door: Vector3, faction: int, count: int, vest: Color,
		name_ar: String, thanks_speaker: String, thanks_line: String,
		reward: int) -> void:
	if stage == 0:
		if InteriorMgrScript.inside_id == "" and _near(door, 16.0):
			stage = 1
			_spawn_attackers(faction, door + Vector3(0, 0, 4), count, vest,
				name_ar)
			_say(name_ar, "That's Alex! Vane said he doesn't walk out of here!")
			_toast(_t("Ambush! Drop the attackers (%d)", "! (%d)") % count)
		return
	if _attackers_ko() >= _attackers.size() and not _attackers.is_empty():
		_say(thanks_speaker, thanks_line)
		_complete_objective(reward)
		return
	# Leaving the fight resets it instead of soft-locking the story.
	if not _near(door, 110.0):
		_leave_t += 0.15
		if _leave_t > 12.0:
			for a in _attackers:
				_free_actor(a)
			_attackers.clear()
			stage = 0
			_leave_t = 0.0
			_toast("The attackers vanished... return to the spot and they'll show again")
	else:
		_leave_t = 0.0

func _update_chase(delta: float) -> void:
	var barai = _actors.get("barai")
	if not is_instance_valid(barai):
		_spawn_barai_outside()
		barai = _actors.get("barai")
		if not is_instance_valid(barai):
			return
	if int(barai.get("ai_state")) == 3:
		_say("Captain Marcus Reed", "I wanted him walking to the police car... but this works too.")
		_cutscene_epilogue()
		return
	if stage == 0:
		if InteriorMgrScript.inside_id == "":
			stage = 1
			_standing.erase(barai)
			_say("Silas Vane", "This city is mine! Nobody catches me!")
		else:
			return
	timer -= delta
	if timer <= 0.0:
		_fail("Vane escaped the Corniche and vanished")
		return
	_barai_t += delta
	var pace := 6.3 if _barai_t < 30.0 else 5.1
	if _barai_t >= 30.0 and not _warned.has("barai_tired"):
		_warned["barai_tired"] = true
		_toast("Vane is tiring and slowing — this is your chance!")
	barai.set("speed", pace / 0.65)
	if int(barai.get("ai_state")) == 2:
		barai.set("ai_state", 0) # he runs, he doesn't brawl
	var node := barai as Node3D
	var wp: Vector3 = BARAI_ROUTE[mini(_barai_route_i, BARAI_ROUTE.size() - 1)]
	if node.global_position.distance_to(wp) < 4.0 \
			and _barai_route_i < BARAI_ROUTE.size() - 1:
		_barai_route_i += 1
		wp = BARAI_ROUTE[_barai_route_i]
	var pp: Vector3 = _d.call("player_pos")
	var away := node.global_position - pp
	away.y = 0.0
	var target := wp
	if away.length() < 16.0 and away.length() > 0.1:
		target = wp + away.normalized() * 7.0
	target.y = 0.25
	barai.set("patrol_target", target)
	barai.set("home_pos", target)
	if pp.distance_to(node.global_position) < 2.4 \
			and bool(_d.call("on_foot")):
		barai.set("ai_state", 3) # tackled
		barai.set("state_timer", 60.0)
		barai.set("hp", maxf(float(barai.get("hp")), 25.0))
		_toast("You took Silas Vane down on the Corniche!")
		_d.call("snd_pickup")
		_cutscene_epilogue()
