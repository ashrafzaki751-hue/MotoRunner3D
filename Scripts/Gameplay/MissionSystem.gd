extends Node3D
## Program 3 / Phase B — starter mission set.
## Complements (does not replace) CityServicesAndMissionsManager's [M]
## waypoint missions: these are GTA-style jobs with start markers near
## spawn, Arabic objectives, timers, money rewards into the same cash,
## and complete/fail states with stinger sounds via the director's
## defensive GameAudio call. One active mission at a time; [B] abandons.
##
## Program 4 / Phase D: missions form an unlock chain (complete one to
## unlock the next), each with an Arabic briefing panel + difficulty
## label before start and scaling rewards. This node also owns
## MapSystem (full-screen map + 50 collectible goals + compass) and the
## shared progress save: user://motorunner_progress.json
##   {"version":1, "collectibles_found":[ids...],
##    "missions_completed":[ids...]}
## A later phase may unify saving; keep this format stable until then.

const MapSystemScript := preload("res://Scripts/Gameplay/MapSystem.gd")
const SAVE_PATH := "user://motorunner_progress.json"

# Chain order = array order: each mission unlocks the next.
const MISSIONS := [
	{"id": "delivery", "name_ar": "توصيل طرد", "pos": Vector3(568, 0, -192), "reward": 400, "time": 110.0, "color": Color(0.45, 0.85, 0.45), "difficulty_ar": "سهلة ★", "brief_ar": "استلم الطرد من الرصيف الغربي وسلّمه جنوباً قبل انتهاء الوقت. مهمة تعريفية بالحي المالي."},
	{"id": "race", "name_ar": "سباق نقاط", "pos": Vector3(568, 0, -204), "reward": 600, "time": 95.0, "color": Color(0.35, 0.65, 1.0), "difficulty_ar": "متوسطة ★★", "brief_ar": "مرّ بخمس نقاط سباق حول الحي المالي. سيارة سريعة ستختصر عليك الطريق كثيراً."},
	{"id": "chase", "name_ar": "مطاردة لص", "pos": Vector3(568, 0, -216), "reward": 750, "time": 80.0, "color": Color(1.0, 0.65, 0.25), "difficulty_ar": "متوسطة ★★", "brief_ar": "لص يهرب حول المربع السكني. الحقه على قدميك واطرحه أرضاً أو اسقطه قبل أن يفلت."},
	{"id": "escort", "name_ar": "حماية شاهد", "pos": Vector3(568, 0, -228), "reward": 1000, "time": 160.0, "color": Color(0.45, 0.95, 0.90), "difficulty_ar": "صعبة ★★★", "brief_ar": "رافق الشاهد جنوباً واحمه من ثلاث موجات مهاجمين. إذا سقط الشاهد فشلت المهمة."},
	{"id": "gang", "name_ar": "تطهير الحي", "pos": Vector3(568, 0, -240), "reward": 1400, "time": 190.0, "color": Color(0.85, 0.40, 1.0), "difficulty_ar": "صعبة جداً ★★★★", "brief_ar": "ادخل حي العصابة البنفسجية وأسقط ثلاثة من أفرادها. خذ سلاحاً وذخيرة قبل أن تذهب."},
]

var completed: int = 0
var failed: int = 0
var last_result: String = ""

var _d: Node3D = null
var _active: Dictionary = {}
var _step: int = 0
var _timer: float = 0.0
var _beacon: MeshInstance3D = null
var _hud_t: float = 0.0
var _spawned: Array = [] # mission NPCs to clean up
var _thief = null
var _vip = null
var _attackers: Array = []
var _wave_t: float = 0.0
var _waves_left: int = 0
var _gang_kos: int = 0
var _arrived: bool = false
var _completed_ids: Dictionary = {} # id -> true (persisted)
var _marker_nodes: Dictionary = {} # id -> {node, ring_mat, label}
var _briefing_id: String = ""
var _brief_panel: PanelContainer = null
var _brief_lbl: Label = null
var map_system: Node3D = null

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
	_d.call("_log", "missions ready: %d start markers, chain unlocked=%d" % [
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
		out.append({"id": id, "name_ar": m["name_ar"], "pos": m["pos"],
			"color": m["color"], "state": state,
			"difficulty_ar": m["difficulty_ar"], "reward": m["reward"]})
	return out

func objective_target() -> Vector3:
	return _objective_target() if is_active() else Vector3.ZERO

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
		label.text = "مهمة: %s%s" % [str(m["name_ar"]), suffix]
		label.modulate = col

func _build_start_marker(m: Dictionary) -> void:
	var node := Node3D.new()
	node.name = "MissionStart_" + str(m["id"])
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
	var pole := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.05
	cm.bottom_radius = 0.05
	cm.height = 2.6
	pole.mesh = cm
	pole.material_override = mat
	pole.position = Vector3(1.5, 1.3, 0)
	pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(pole)
	var label := Label3D.new()
	label.text = "مهمة: %s" % str(m["name_ar"])
	label.position = Vector3(0, 3.1, 0)
	label.font_size = 64
	label.pixel_size = 0.0072
	label.modulate = color
	label.outline_size = 12
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	node.add_child(label)
	_marker_nodes[str(m["id"])] = {"node": node, "mat": mat, "label": label}

func _build_briefing_panel() -> void:
	var layer := CanvasLayer.new()
	layer.name = "BriefingLayer"
	layer.layer = 30
	add_child(layer)
	_brief_panel = PanelContainer.new()
	_brief_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_brief_panel.position = Vector2(-290, -300)
	_brief_panel.custom_minimum_size = Vector2(580, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.07, 0.12, 0.93)
	sb.border_color = Color(1.0, 0.82, 0.25)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(18)
	_brief_panel.add_theme_stylebox_override("panel", sb)
	_brief_panel.visible = false
	layer.add_child(_brief_panel)
	_brief_lbl = Label.new()
	_brief_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_brief_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_brief_lbl.add_theme_font_size_override("font_size", 20)
	_brief_lbl.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	_brief_panel.add_child(_brief_lbl)

func _show_briefing(m: Dictionary) -> void:
	_briefing_id = str(m["id"])
	_brief_lbl.text = "مهمة: %s\nالصعوبة: %s\nالمكافأة: %d CR   •   الوقت: %d ثانية\n%s\n\n[G] ابدأ المهمة        [B] إلغاء" % [
		str(m["name_ar"]), str(m["difficulty_ar"]), int(m["reward"]),
		int(m["time"]), str(m["brief_ar"])]
	_brief_panel.visible = true
	_d.call("audio_call", ["play_ui"], {1: ["click"]})

func _hide_briefing() -> void:
	_briefing_id = ""
	if _brief_panel:
		_brief_panel.visible = false

func _build_beacon() -> void:
	_beacon = MeshInstance3D.new()
	_beacon.name = "GameplayMissionBeacon"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.9
	cyl.bottom_radius = 1.7
	cyl.height = 16.0
	cyl.radial_segments = 18
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.85, 0.25, 0.30)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.75, 0.15)
	mat.emission_energy_multiplier = 2.2
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cyl.material = mat
	_beacon.mesh = cyl
	_beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon.visible = false
	add_child(_beacon)

func is_active() -> bool:
	return not _active.is_empty()

func active_id() -> String:
	return str(_active.get("id", ""))

func _nearest_start() -> Dictionary:
	var player_pos: Vector3 = _d.call("player_pos")
	var best: Dictionary = {}
	var best_d := 3.6
	for m in MISSIONS:
		var d := (m["pos"] as Vector3).distance_to(player_pos)
		if d < best_d:
			best_d = d
			best = m
	return best

func prompt_text() -> String:
	if is_active() or _briefing_id != "":
		return ""
	var m := _nearest_start()
	if m.is_empty():
		return ""
	if not is_unlocked(str(m["id"])):
		var idx := _mission_index(str(m["id"]))
		return "🔒 مهمة مقفلة: %s — أنهِ «%s» أولاً" % [str(m["name_ar"]),
			str(MISSIONS[idx - 1]["name_ar"])]
	return "[G] مهمة: %s (%s) — مكافأة %d CR" % [str(m["name_ar"]),
		str(m["difficulty_ar"]), int(m["reward"])]

func try_interact() -> bool:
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
	if not is_unlocked(str(m["id"])):
		_d.call("feedback", prompt_text())
		return true
	_show_briefing(m)
	return true

func _unhandled_input(event: InputEvent) -> void:
	if _briefing_id != "" and event is InputEventKey and event.pressed \
			and not event.echo and event.keycode == KEY_B:
		_hide_briefing()

func start_mission(id: String, force: bool = false) -> bool:
	if is_active():
		_d.call("feedback", "أنهِ المهمة الحالية أولاً أو اضغط [B] للإلغاء")
		return false
	if not force and not is_unlocked(id):
		var idx := _mission_index(id)
		if idx > 0:
			_d.call("feedback", "🔒 هذه المهمة مقفلة — أنهِ «%s» أولاً" %
				str(MISSIONS[idx - 1]["name_ar"]))
		return false
	_hide_briefing()
	for m in MISSIONS:
		if str(m["id"]) == id:
			_active = m.duplicate()
			_step = 0
			_timer = float(m["time"])
			_gang_kos = 0
			_arrived = false
			_d.call("feedback", "بدأت مهمة: %s" % str(m["name_ar"]))
			_d.call("snd_stinger", "mission_start")
			_d.call("_log", "mission start %s" % id)
			match id:
				"chase": _setup_chase()
				"escort": _setup_escort()
				"gang": _setup_gang()
			_refresh_objective()
			return true
	return false

func abandon() -> void:
	if is_active():
		_fail("ألغيت المهمة")

func on_player_down() -> void:
	if is_active():
		_fail("سقطت أثناء المهمة")

func on_npc_damaged(npc, ko: bool) -> void:
	if not is_active() or not ko:
		return
	match active_id():
		"chase":
			if npc == _thief:
				_complete("أمسكت اللص!")
		"gang":
			if int(npc.get("faction")) == 4:
				_gang_kos += 1
				_d.call("feedback", "أسقطت %d من 3 من العصابة" % _gang_kos)
				if _gang_kos >= 3:
					_complete("طهّرت الحي من العصابة!")
		"escort":
			if npc == _vip:
				_fail("سقط الشاهد!")

func _complete(msg_ar: String) -> void:
	var reward := int(_active.get("reward", 0))
	var name_ar := str(_active.get("name_ar", ""))
	var done_id := active_id()
	_completed_ids[done_id] = true
	completed = _completed_ids.size()
	last_result = "complete:" + done_id
	_cleanup()
	_refresh_markers()
	save_progress()
	_d.call("feedback", "اكتملت مهمة %s! %s" % [name_ar, msg_ar])
	var idx := _mission_index(done_id)
	if idx >= 0 and idx + 1 < MISSIONS.size():
		_d.call("feedback", "🔓 فُتحت مهمة جديدة: %s (%s) — ابحث عن علامتها أو افتح الخريطة [M]" % [
			str(MISSIONS[idx + 1]["name_ar"]), str(MISSIONS[idx + 1]["difficulty_ar"])])
	elif idx == MISSIONS.size() - 1:
		_d.call("feedback", "🏆 أنهيت كل مهام السلسلة! تبقّى جمع الأهداف الذهبية في المدينة")
	_d.call("add_cash", reward, "مكافأة مهمة")
	_d.call("snd_stinger", "mission_complete")
	_d.call("_log", "mission complete %s reward=%d" % [name_ar, reward])

func _fail(msg_ar: String) -> void:
	var name_ar := str(_active.get("name_ar", ""))
	failed += 1
	last_result = "fail:" + active_id()
	_cleanup()
	_d.call("feedback", "فشلت مهمة %s: %s" % [name_ar, msg_ar])
	_d.call("snd_stinger", "mission_fail")
	_d.call("_log", "mission fail %s: %s" % [name_ar, msg_ar])

func _cleanup() -> void:
	var crime: Node = _d.get("crime")
	var npcs: Array = crime.get("_npcs")
	for n in _spawned:
		if is_instance_valid(n):
			npcs.erase(n)
			(n as Node3D).queue_free()
	_spawned.clear()
	_attackers.clear()
	_thief = null
	_vip = null
	_active = {}
	_beacon.visible = false
	_d.call("set_objective", "")

func _spawn_mission_npc(faction: int, pos: Vector3, speed: float):
	var crime: Node = _d.get("crime")
	var npc = crime.call("_spawn_faction_npc", faction, 0, pos)
	npc.set("speed", speed)
	_spawned.append(npc)
	return npc

func _setup_chase() -> void:
	_thief = _spawn_mission_npc(0, Vector3(568, 0.25, -246), 8.0)
	_thief.set("home_pos", Vector3(568, 0.25, -246))
	_thief.set("patrol_target", Vector3(568, 0.25, -292))

func _setup_escort() -> void:
	_vip = _spawn_mission_npc(0, Vector3(568, 0.25, -232), 3.4)
	_vip.set("home_pos", Vector3(568, 0.25, -322))
	_vip.set("patrol_target", Vector3(568, 0.25, -322))
	_waves_left = 3
	_wave_t = 4.0

func _setup_gang() -> void:
	# Fresh defenders for the job.
	var gangs: Node = _d.get("gangs")
	for npc in gangs.call("members", 4):
		npc.set("hp", 100.0)
		if int(npc.get("ai_state")) == 3:
			npc.set("ai_state", 0)
			var vm = npc.get("visual_mesh")
			if vm != null:
				vm.rotation_degrees.x = 0.0
				vm.position.y = 0.85
			var hm = npc.get("head_mesh")
			if hm != null:
				hm.position = Vector3(0, 1.72, 0)

func _objective_target() -> Vector3:
	match active_id():
		"delivery":
			return Vector3(538, 0, -150) if _step == 0 else Vector3(568, 0, -292)
		"race":
			var cps := [Vector3(550, 0, -252), Vector3(450, 0, -252), Vector3(450, 0, -152),
				Vector3(550, 0, -152), Vector3(550, 0, -222)]
			return cps[clampi(_step, 0, cps.size() - 1)]
		"chase":
			return (_thief as Node3D).global_position if is_instance_valid(_thief) else Vector3.ZERO
		"escort":
			return Vector3(568, 0, -322)
		"gang":
			return Vector3(461, 0, -76)
	return Vector3.ZERO

func _objective_text() -> String:
	var target := _objective_target()
	var player_pos: Vector3 = _d.call("player_pos")
	var dist := int(Vector2(player_pos.x - target.x, player_pos.z - target.z).length())
	var secs := int(ceil(_timer))
	match active_id():
		"delivery":
			return ("استلم الطرد من الرصيف الغربي (%dم) — %dث" % [dist, secs]) if _step == 0 \
				else ("سلّم الطرد جنوباً (%dم) — %dث" % [dist, secs])
		"race":
			return "نقطة السباق %d/5 (%dم) — %dث" % [_step + 1, dist, secs]
		"chase":
			return "أمسك اللص! (%dم) — %dث" % [dist, secs]
		"escort":
			var vip_hp := int(_vip.get("hp")) if is_instance_valid(_vip) else 0
			return "احمِ الشاهد حتى يصل جنوباً (%dم) — صحته %d — %dث" % [dist, vip_hp, secs]
		"gang":
			return "أسقط 3 من العصابة البنفسجية (%d/3) — الحي (%dم) — %dث" % [_gang_kos, dist, secs]
	return ""

func _refresh_objective() -> void:
	if not is_active():
		return
	_d.call("set_objective", _objective_text())
	var target := _objective_target()
	_beacon.global_position = target + Vector3(0, 7.0, 0)
	_beacon.visible = true

func _process(delta: float) -> void:
	if _briefing_id != "" and _d != null:
		var bm := _nearest_start()
		if bm.is_empty() or str(bm["id"]) != _briefing_id:
			_hide_briefing()
	if not is_active():
		return
	_timer -= delta
	if _timer <= 0.0:
		_fail("انتهى الوقت")
		return
	_beacon.rotate_y(delta * 1.6)
	_hud_t -= delta
	if _hud_t <= 0.0:
		_hud_t = 0.2
		_refresh_objective()
	var player_pos: Vector3 = _d.call("player_pos")
	match active_id():
		"delivery":
			var target := _objective_target()
			if Vector2(player_pos.x - target.x, player_pos.z - target.z).length() < 3.2:
				if _step == 0:
					_step = 1
					_d.call("feedback", "استلمت الطرد! سلّمه جنوباً")
					_d.call("snd_pickup")
					_refresh_objective()
				else:
					_complete("تم التسليم!")
		"race":
			var target2 := _objective_target()
			if Vector2(player_pos.x - target2.x, player_pos.z - target2.z).length() < 7.0:
				_step += 1
				_d.call("snd_pickup")
				if _step >= 5:
					_complete("أنهيت السباق!")
				else:
					_d.call("feedback", "نقطة %d/5 — تابع!" % _step)
					_refresh_objective()
		"chase":
			if is_instance_valid(_thief):
				var thief_node := _thief as Node3D
				# Loop the block: retarget at corners.
				var corners := [Vector3(568, 0.25, -292), Vector3(538, 0.25, -292),
					Vector3(538, 0.25, -206), Vector3(568, 0.25, -206)]
				var pt: Vector3 = _thief.get("patrol_target")
				if thief_node.global_position.distance_to(pt) < 3.0:
					var idx := 0
					for i in range(corners.size()):
						if corners[i].distance_to(pt) < 1.0:
							idx = (i + 1) % corners.size()
					_thief.set("patrol_target", corners[idx])
					_thief.set("home_pos", corners[idx])
				if player_pos.distance_to(thief_node.global_position) < 2.4 \
						and bool(_d.call("on_foot")):
					_complete("طرحت اللص أرضاً!")
		"escort":
			_update_escort(delta)
		"gang":
			if not _arrived and player_pos.distance_to(Vector3(461, 0, -76)) < 34.0:
				_arrived = true
				var gangs: Node = _d.get("gangs")
				gangs.call("make_hostile", 4, "العصابة البنفسجية تهاجمك!")

func _update_escort(delta: float) -> void:
	if not is_instance_valid(_vip):
		return
	var vip_node := _vip as Node3D
	if vip_node.global_position.distance_to(Vector3(568, 0.25, -322)) < 4.0:
		_complete("وصل الشاهد سالماً!")
		return
	_wave_t -= delta
	var alive_attackers := 0
	for a in _attackers:
		if is_instance_valid(a) and int(a.get("ai_state")) != 3:
			alive_attackers += 1
	if _waves_left > 0 and _wave_t <= 0.0 and alive_attackers < 3:
		_wave_t = 14.0
		_waves_left -= 1
		for i in range(2):
			var pos := vip_node.global_position + Vector3(
				-16.0 if i == 0 else 10.0, 0, -12.0 + float(i) * 18.0)
			pos.y = 0.25
			var attacker = _spawn_mission_npc(4, pos, 5.4)
			_attackers.append(attacker)
		_d.call("feedback", "مهاجمون يقتربون من الشاهد!")
	# Attackers hunt the VIP until the player engages them (crime ATTACK
	# then switches them onto the player).
	for a in _attackers:
		if not is_instance_valid(a) or int(a.get("ai_state")) == 3:
			continue
		var node := a as Node3D
		if int(a.get("ai_state")) == 0:
			a.set("patrol_target", vip_node.global_position)
			a.set("home_pos", vip_node.global_position)
			if node.global_position.distance_to(vip_node.global_position) < 1.9:
				a.set("patrol_target", node.global_position)
				var cd := float(a.get("attack_cd")) - delta
				a.set("attack_cd", cd)
				if cd <= 0.0:
					a.set("attack_cd", 1.2)
					var crime: Node = _d.get("crime")
					crime.call("_damage_npc", _vip, 8.0)
					_d.call("feedback", "الشاهد يُضرب! صحته %d" % int(_vip.get("hp")))
					if int(_vip.get("ai_state")) == 3:
						_fail("سقط الشاهد!")
						return
