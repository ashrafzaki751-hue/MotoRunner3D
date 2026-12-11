extends Node3D
## Program 3 / Phase B — starter mission set.
## Complements (does not replace) CityServicesAndMissionsManager's [M]
## waypoint missions: these are GTA-style jobs with start markers near
## spawn, Arabic objectives, timers, money rewards into the same cash,
## and complete/fail states with stinger sounds via the director's
## defensive GameAudio call. One active mission at a time; [B] abandons.

const MISSIONS := [
	{"id": "delivery", "name_ar": "توصيل طرد", "pos": Vector3(568, 0, -192), "reward": 400, "time": 110.0, "color": Color(0.45, 0.85, 0.45)},
	{"id": "race", "name_ar": "سباق نقاط", "pos": Vector3(568, 0, -204), "reward": 500, "time": 95.0, "color": Color(0.35, 0.65, 1.0)},
	{"id": "chase", "name_ar": "مطاردة لص", "pos": Vector3(568, 0, -216), "reward": 450, "time": 80.0, "color": Color(1.0, 0.65, 0.25)},
	{"id": "escort", "name_ar": "حماية شاهد", "pos": Vector3(568, 0, -228), "reward": 650, "time": 160.0, "color": Color(0.45, 0.95, 0.90)},
	{"id": "gang", "name_ar": "تطهير الحي", "pos": Vector3(568, 0, -240), "reward": 700, "time": 190.0, "color": Color(0.85, 0.40, 1.0)},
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

func setup(director: Node3D) -> void:
	_d = director
	for m in MISSIONS:
		_build_start_marker(m)
	_build_beacon()
	_d.call("_log", "missions ready: %d start markers" % MISSIONS.size())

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
	if is_active():
		return ""
	var m := _nearest_start()
	if m.is_empty():
		return ""
	return "[G] ابدأ مهمة: %s — مكافأة %d CR" % [str(m["name_ar"]), int(m["reward"])]

func try_interact() -> bool:
	if is_active():
		return false
	var m := _nearest_start()
	if m.is_empty():
		return false
	start_mission(str(m["id"]))
	return true

func start_mission(id: String) -> bool:
	if is_active():
		_d.call("feedback", "أنهِ المهمة الحالية أولاً أو اضغط [B] للإلغاء")
		return false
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
	completed += 1
	last_result = "complete:" + active_id()
	_cleanup()
	_d.call("feedback", "اكتملت مهمة %s! %s" % [name_ar, msg_ar])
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
