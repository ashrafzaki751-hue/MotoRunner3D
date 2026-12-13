extends Node3D

## Program 8 Part B3 — professional trend ideas (four solid ones):
##  1. HARBOR SPRINT street race: checkpoint sprint down the Desert
##     Highway against a visible AI rival sports coupe, countdown,
##     position, best-time persistence.
##  2. PHOTO SPOTS: six framed viewpoints (Corniche, marina, bridge,
##     Harbor Island, desert motel, Port Umbra) with checklist.
##  3. HIDDEN SECRETS: five glowing caches (under the bridge, desert
##     turnaround, gas-station roof, graveyard crypt, marina swim).
##  4. COURIER side-jobs: timed deliveries across the expanded world
##     (marina -> Harbor Island, gas -> motel, Corniche -> Port Umbra
##     by boat). Progress persists in user://motorunner_b3.cfg.
## Markers are visibility-ranged; the rival car + race gate load only
## when the player nears the start, so spawn residency is untouched.

const Kit := preload("res://Scripts/CityV2/KitInstancer.gd")
const SAVE_PATH := "user://motorunner_b3.cfg"

var _hero: Node3D = null
var _hero_state: Node = null
var _director: Node = null
var _hud: Node = null
var _label: Label = null
var _flash: ColorRect = null
var _time := 0.0
var _cfg := ConfigFile.new()

# Race
const RACE_START := Vector3(-750, 0, 790)
const RACE_POINTS := [Vector3(-760, 0, 790), Vector3(-760, 0, 1150),
	Vector3(-760, 0, 1520), Vector3(-757, 0, 1950),
	Vector3(-753, 0, 2400), Vector3(-750, 0, 2720)]
var _race_state := "" # "", countdown, running
var _race_t := 0.0
var _countdown := 0.0
var _checkpoint := 0
var _rival: Node3D = null
var _rival_dist := 0.0
var _rival_speed := 0.0
var _gate: Node3D = null
var _rings: Array = []
var _out_of_vehicle_t := 0.0

# Photo spots / secrets / courier
const PHOTO_SPOTS := [
	["Corniche Sunset", "", Vector3(-350, 0.3, -966)],
	["Grand Marina", "", Vector3(909, 0.6, -250)],
	["Harbor Bridge Span", "", Vector3(-58.5, 16.4, -1400)],
	["Harbor Island Viewpoint", "", Vector3(-248, 2.0, -2118)],
	["Desert Rose Motel", "", Vector3(-625, 0.3, 2152)],
	["Port Umbra Dock", "", Vector3(1452, 1.2, -260)],
]
const SECRETS := [
	["Under the Harbor Bridge", "", Vector3(-38, -0.1, -1400),
		"The bridge hums a song only swimmers hear.",
		""],
	["Desert Turnaround Cache", "", Vector3(-796, 0.4, 2752),
		"Someone drove to the end of the world and left this.",
		""],
	["Sahara Fuel Roof", "", Vector3(-880, 7.6, 1520),
		"The attendant watches every sunset from here.",
		""],
	["Umbra Crypt Offering", "", Vector3(1959, 1.8, -348),
		"Fresh flowers. Nobody alive tends this grave.",
		""],
	["Marina Deep Cache", "", Vector3(988, -0.3, -250),
		"A smuggler's drop, still waiting for its boat.",
		""],
]
const COURIER_JOBS := [
	["Marina Café", "", Vector3(909, 0.6, -322),
		"Harbor Island Hotel", "", Vector3(-20, 1.8, -2180), 650],
	["Sahara Fuel", "", Vector3(-862, 0.3, 1520),
		"Desert Rose Motel", "", Vector3(-638, 0.3, 2180), 500],
	["Corniche Promenade", "", Vector3(-350, 0.3, -962),
		"Port Umbra Dock", "", Vector3(1452, 1.2, -260), 1100],
]
var _photo_nodes: Array = []
var _secret_nodes: Array = []
var _courier_state := "" # "", carrying
var _courier_done: int = 0 # P10-2B counters (XP polling)
var _race_wins: int = 0
var _courier_idx := 0
var _courier_t := 0.0
var _courier_marker: Node3D = null

func _t(en: String, ar: String) -> String:
	return Localization.t(en, ar)

func setup(hero: Node3D, hero_state: Node, director: Node,
		hud: Node) -> void:
	_hero = hero
	_hero_state = hero_state
	_director = director
	_hud = hud
	_cfg.load(SAVE_PATH)
	_courier_idx = int(_cfg.get_value("pro", "courier_idx", 0)) \
		% COURIER_JOBS.size()
	_build_markers()
	_build_hud()
	add_to_group("pro_ideas")
	# P11 WS3: slow-mo director replay + photo share (new module,
	# self-contained; spawned here so no scene/root edit is needed).
	if is_inside_tree() \
			and get_tree().get_first_node_in_group("director_replay") == null:
		var replay = load("res://Scripts/Gameplay/DirectorReplay.gd").new()
		replay.name = "DirectorReplay"
		add_child(replay)
		replay.setup(hero, hero_state, director, hud)

func _save() -> void:
	_cfg.save(SAVE_PATH)

func _done_list(key: String) -> Array:
	return _cfg.get_value("pro", key, [])

func _mark_done(key: String, idx: int) -> bool:
	var list := _done_list(key)
	if list.has(idx):
		return false
	list.append(idx)
	_cfg.set_value("pro", key, list)
	_save()
	return true

func _feedback(msg: String) -> void:
	if _director:
		_director.call("feedback", msg)

func _build_hud() -> void:
	if _hud == null:
		return
	_label = Label.new()
	_label.name = "ProIdeasLabel"
	_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_label.offset_left = -470
	_label.offset_right = 470
	_label.offset_top = 46
	_label.offset_bottom = 72
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 16)
	_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.45))
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_label.add_theme_constant_override("outline_size", 7)
	_label.visible = false
	_hud.add_child(_label)
	_flash = ColorRect.new()
	_flash.name = "PhotoFlash"
	_flash.color = Color(1, 1, 1, 0)
	_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_flash)

func _ring(pos: Vector3, radius: float, col: Color,
		label_text: String, vis: float = 300.0) -> Node3D:
	var node := Node3D.new()
	node.position = pos
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = radius - 0.14
	tm.outer_radius = radius
	tm.rings = 36
	tm.ring_segments = 8
	mi.mesh = tm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(col.r, col.g, col.b, 0.85)
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 1.5
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	mi.rotation_degrees.x = 90.0
	mi.position.y = radius * 0.55
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = vis
	node.add_child(mi)
	if label_text != "":
		var label := Label3D.new()
		label.text = label_text
		label.font_size = 52
		label.pixel_size = 0.0038
		label.modulate = col.lightened(0.35)
		label.outline_size = 10
		label.outline_modulate = Color(0, 0, 0, 0.9)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position.y = radius * 1.25 + 1.6
		label.visibility_range_end = minf(vis, 25.0) # WS2 short-range text
		node.add_child(label)
	add_child(node)
	return node

func _build_markers() -> void:
	# Race start ring (gate GLB streams in near the start).
	_ring(RACE_START + Vector3(0, 0.2, 0), 6.5, Color(0.30, 0.75, 1.0),
		_t("🏁 Harbor Sprint — in a vehicle press [R]",
			"🏁 — [R]"), 340.0)
	# Photo spots: magenta frame rings.
	var photo_done := _done_list("photo_done")
	for i in range(PHOTO_SPOTS.size()):
		var spot: Array = PHOTO_SPOTS[i]
		var node := _ring(spot[2], 2.1, Color(0.95, 0.45, 0.90),
			_t("📸 Photo Spot: " + str(spot[0]) + " [E]",
				"" + str(spot[1]) + " [E]"), 260.0)
		node.visible = true
		_photo_nodes.append(node)
		if photo_done.has(i):
			node.scale = Vector3.ONE * 0.72
	# Secrets: small glowing crates, label only up close.
	var secret_done := _done_list("secret_done")
	for i in range(SECRETS.size()):
		var secret: Array = SECRETS[i]
		var node := Node3D.new()
		node.position = secret[2]
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.95, 0.75, 0.95)
		mi.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.95, 0.75, 0.25)
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.72, 0.20)
		mat.emission_energy_multiplier = 1.7
		mi.material_override = mat
		mi.rotation_degrees = Vector3(18, 35, 12)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 150.0
		node.add_child(mi)
		var label := Label3D.new()
		label.text = _t("✨ Secret Cache", "")
		label.font_size = 48
		label.pixel_size = 0.0038
		label.modulate = Color(1.0, 0.88, 0.45)
		label.outline_size = 10
		label.outline_modulate = Color(0, 0, 0, 0.9)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position.y = 1.5
		label.visibility_range_end = 25.0
		node.add_child(label)
		node.visible = not secret_done.has(i)
		add_child(node)
		_secret_nodes.append(node)
	_update_courier_marker()

func _update_courier_marker() -> void:
	if _courier_marker and is_instance_valid(_courier_marker):
		_courier_marker.queue_free()
	var job: Array = COURIER_JOBS[_courier_idx]
	var pos: Vector3 = job[5] if _courier_state == "carrying" else job[2]
	var text := _t("📦 Deliver: " + str(job[3]),
		"" + str(job[4])) if _courier_state == "carrying" \
		else _t("📦 Courier Job [E]: " + str(job[0]) + " → " + str(job[3]),
			"📦 [E]:" + str(job[1]) + " ← " + str(job[4]))
	_courier_marker = _ring(pos, 3.0, Color(1.0, 0.62, 0.20), text, 420.0)

func _focus_pos() -> Vector3:
	if _hero_state:
		var state := int(_hero_state.get("state"))
		if state == 2 and is_instance_valid(_hero_state.get("active_car")):
			return (_hero_state.get("active_car") as Node3D).global_position
		if state == 6 and is_instance_valid(_hero_state.get("boat")):
			return (_hero_state.get("boat") as Node3D).global_position
		if state == 1 and is_instance_valid(_hero_state.get("bike")):
			return (_hero_state.get("bike") as Node3D).global_position
	return _hero.global_position if _hero else Vector3.ZERO

func _in_vehicle() -> bool:
	return _hero_state != null \
		and int(_hero_state.get("state")) in [1, 2, 5]

# ============================================================ race
func _spawn_rival() -> void:
	if _rival and is_instance_valid(_rival):
		_rival.queue_free()
	_rival = Node3D.new()
	_rival.name = "RaceRival"
	var ps: PackedScene = load(
		"res://Assets/Vehicles/Cars/vinish_sports_coupe.glb")
	if ps:
		var car := ps.instantiate() as Node3D
		car.rotation_degrees.y = 180.0 # fleet nose convention
		# Normalize to 4.5 m length from the combined AABB.
		var aabb := AABB()
		var first := true
		for n in car.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			var box := mi.transform * mi.get_aabb()
			aabb = box if first else aabb.merge(box)
			first = false
		if aabb.size.z > 0.1:
			var s := 4.5 / aabb.size.z
			car.scale = Vector3.ONE * s
			car.position.y = -aabb.position.y * s
		for n in car.find_children("*", "MeshInstance3D", true, false):
			(n as MeshInstance3D).visibility_range_end = 520.0
		_rival.add_child(car)
	var label := Label3D.new()
	label.text = _t("🏎 RIVAL", "")
	label.font_size = 52
	label.pixel_size = 0.0045
	label.modulate = Color(1.0, 0.45, 0.35)
	label.outline_size = 10
	label.outline_modulate = Color(0, 0, 0, 0.9)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position.y = 2.6
	label.visibility_range_end = 120.0
	_rival.add_child(label)
	_rival.position = Vector3(-767.5, 0.05, 790)
	_rival.rotation.y = PI # nose south (+Z travel)
	add_child(_rival)
	_rival_dist = 0.0
	_rival_speed = 0.0

func _route_length() -> float:
	var total := 0.0
	for i in range(RACE_POINTS.size() - 1):
		total += RACE_POINTS[i].distance_to(RACE_POINTS[i + 1])
	return total

func _route_pos(dist: float) -> Vector3:
	var acc := 0.0
	for i in range(RACE_POINTS.size() - 1):
		var seg: float = RACE_POINTS[i].distance_to(RACE_POINTS[i + 1])
		if dist <= acc + seg:
			return RACE_POINTS[i].lerp(RACE_POINTS[i + 1],
				(dist - acc) / seg)
		acc += seg
	return RACE_POINTS[RACE_POINTS.size() - 1]

func _start_race() -> void:
	_race_state = "countdown"
	_countdown = 3.2
	_race_t = 0.0
	_checkpoint = 1
	_out_of_vehicle_t = 0.0
	_spawn_rival()
	for ring in _rings:
		if is_instance_valid(ring):
			ring.queue_free()
	_rings.clear()
	for i in range(1, RACE_POINTS.size()):
		var is_finish := i == RACE_POINTS.size() - 1
		_rings.append(_ring(RACE_POINTS[i] + Vector3(0, 0.2, 0),
			8.5 if is_finish else 7.0,
			Color(1.0, 0.85, 0.25) if is_finish else Color(0.35, 0.95, 0.55),
			_t("🏁 FINISH", "") if is_finish
			else _t("Checkpoint %d" % i, "%d" % i), 900.0))
	_feedback(_t("🏁 Harbor Sprint vs the Rival — Desert Highway to the turnaround!",
		""))

func _end_race(finished: bool) -> void:
	var total := _route_length()
	var player_won := finished and _rival_dist < total
	if player_won:
		_race_wins += 1 # P10-2B
	if finished:
		var best := float(_cfg.get_value("pro", "race_best", 0.0))
		var is_best := best <= 0.0 or _race_t < best
		if is_best:
			_cfg.set_value("pro", "race_best", _race_t)
			_save()
		var reward := 900 if player_won else 350
		if _director:
			_director.call("add_cash", reward,
				_t("Harbor Sprint " + ("WIN" if player_won else "2nd place"),
					"" + ("" if player_won else "")))
			_director.call("snd_stinger", "mission_complete")
		_feedback(_t("🏁 %s Time %.1fs%s — +%d CR",
			"🏁 %s %.1f %s — +%d CR") % [
			_t("YOU WIN!", "") if player_won
			else _t("Rival wins — 2nd place.", ""),
			_race_t,
			_t(" (NEW BEST!)", "") if is_best else "",
			reward])
	else:
		_feedback(_t("🏁 Race abandoned. The rival sends his regards.",
			""))
	_race_state = ""
	if _rival and is_instance_valid(_rival):
		_rival.queue_free()
	_rival = null
	for ring in _rings:
		if is_instance_valid(ring):
			ring.queue_free()
	_rings.clear()
	if _label:
		_label.visible = false

func _race_tick(delta: float) -> void:
	if _race_state == "":
		return
	var focus := _focus_pos()
	if _race_state == "countdown":
		_countdown -= delta
		if _label:
			_label.text = _t("🏁 Harbor Sprint — %d",
				"🏁 — %d") % maxi(1, int(ceil(_countdown)))
			_label.visible = true
		if _countdown <= 0.0:
			_race_state = "running"
			_feedback(_t("🏁 GO!", ""))
		return
	_race_t += delta
	if not _in_vehicle():
		_out_of_vehicle_t += delta
		if _out_of_vehicle_t > 10.0:
			_end_race(false)
			return
	else:
		_out_of_vehicle_t = 0.0
	if _race_t > 260.0:
		_end_race(false)
		return
	# Rival AI: pace profile + mild rubber-banding.
	var total := _route_length()
	var player_progress := 0.0
	for i in range(mini(_checkpoint, RACE_POINTS.size() - 1)):
		player_progress += RACE_POINTS[i].distance_to(RACE_POINTS[i + 1])
	player_progress -= focus.distance_to(RACE_POINTS[_checkpoint])
	var gap := _rival_dist - player_progress
	var target_speed := 21.5 - clampf(gap * 0.012, -2.6, 2.6)
	if _rival_dist > total - 260.0:
		target_speed = minf(target_speed, 17.0)
	_rival_speed = move_toward(_rival_speed, target_speed, 7.5 * delta)
	_rival_dist += _rival_speed * delta
	if _rival and is_instance_valid(_rival):
		var pos := _route_pos(minf(_rival_dist, total))
		_rival.position = Vector3(pos.x - 7.5, 0.05, pos.z)
		_rival.rotation.y = PI
	var rival_finished := _rival_dist >= total
	# Player checkpoints.
	if _checkpoint < RACE_POINTS.size() \
			and focus.distance_to(RACE_POINTS[_checkpoint]) < 30.0:
		_checkpoint += 1
		if _checkpoint >= RACE_POINTS.size():
			_end_race(true)
			return
		_feedback(_t("✔ Checkpoint %d/%d — %.1fs",
			"✔ %d/%d — %.1f") % [_checkpoint - 1,
			RACE_POINTS.size() - 1, _race_t])
	if _label:
		var pos_text := _t("1st 🥇", "") if player_progress >= _rival_dist \
			else _t("2nd — chase the rival!", "")
		_label.text = _t("🏁 Harbor Sprint  %s  ⏱ %.1fs  Checkpoint %d/%d",
			"🏁 %s ⏱ %.1f %d/%d") % [
			pos_text, _race_t, _checkpoint - 1, RACE_POINTS.size() - 1]
		_label.visible = true
	if rival_finished and _race_t > 20.0:
		# Rival home first: player can still finish for 2nd-place pay
		# until the timer; nothing to do here.
		pass

# ============================================================ input
# ------------------------------------------------ P10-2B public job API
## Touch entry points for EconomySystem's JOBS panel (the keyboard
## [E]/[R] paths below keep working unchanged).
func courier_state() -> String:
	return _courier_state

func race_state() -> String:
	return _race_state

func courier_done_count() -> int:
	return _courier_done

func race_wins() -> int:
	return _race_wins

func courier_info() -> Dictionary:
	var job: Array = COURIER_JOBS[_courier_idx]
	return {"from": str(job[0]), "to": str(job[3]),
		"pickup_pos": job[2], "drop_pos": job[5], "pay": int(job[6]),
		"detail": ("deliver to %s" % str(job[3]))
			if _courier_state == "carrying"
			else "pick up: %s (%d CR)" % [str(job[0]), int(job[6])]}

func try_start_courier() -> bool:
	if _courier_state != "" or _hero == null:
		return false
	var job: Array = COURIER_JOBS[_courier_idx]
	if _hero.global_position.distance_to(job[2]) >= 8.0:
		return false
	_courier_state = "carrying"
	_courier_t = 330.0
	_update_courier_marker()
	_feedback(_t("📦 Courier: deliver to %s — any vehicle, boat included!",
		"") % str(job[3]))
	return true

func try_start_race() -> bool:
	if _race_state != "" or not _in_vehicle():
		return false
	if _focus_pos().distance_to(RACE_START) >= 42.0:
		return false
	_start_race()
	return true

func _unhandled_input(event: InputEvent) -> void:
	if _hero == null or not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	var focus := _focus_pos()
	if key.keycode == KEY_R and _race_state == "" and _in_vehicle() \
			and focus.distance_to(RACE_START) < 42.0:
		_start_race()
		return
	if key.keycode != KEY_E:
		return
	var hp := _hero.global_position
	# Photo spots.
	for i in range(PHOTO_SPOTS.size()):
		var spot: Array = PHOTO_SPOTS[i]
		if hp.distance_to(spot[2]) < 4.5:
			var first := _mark_done("photo_done", i)
			var count := _done_list("photo_done").size()
			if _flash:
				_flash.color = Color(1, 1, 1, 0.85)
			if first and _director:
				_director.call("add_cash", 150,
					_t("Photo spot: " + str(spot[0]),
						"" + str(spot[1])))
			_feedback(_t("📸 %s — photo spots %d/%d. Press [P] for a clean shot!",
				"📸 %s — %d/%d. [P] !") % [
				_t(str(spot[0]), str(spot[1])), count, PHOTO_SPOTS.size()])
			if count >= PHOTO_SPOTS.size() and first and _director:
				_director.call("add_cash", 1000,
					_t("All photo spots complete!", ""))
			return
	# Courier pickup.
	if _courier_state == "":
		var job: Array = COURIER_JOBS[_courier_idx]
		if hp.distance_to(job[2]) < 6.0:
			_courier_state = "carrying"
			_courier_t = 330.0
			_update_courier_marker()
			_feedback(_t("📦 Courier: deliver to %s — any vehicle, boat included!",
				"📦 : %s — !") % _t(
				str(job[3]), str(job[4])))
			return

# ============================================================ process
func _process(delta: float) -> void:
	_time += delta
	if _flash and _flash.color.a > 0.0:
		_flash.color.a = maxf(_flash.color.a - delta * 2.4, 0.0)
	if _hero == null:
		return
	var focus := _focus_pos()
	# Race gate streams in near the start.
	var near_start := focus.distance_to(RACE_START) < 300.0
	if near_start and _gate == null:
		_gate = Kit.instance(
			"res://Assets/WatercraftKit/gate-finish.glb",
			RACE_START + Vector3(0, 0, -6), 0, 2.6, 420.0)
		if _gate:
			add_child(_gate)
	elif not near_start and _gate != null and _race_state == "":
		_gate.queue_free()
		_gate = null
	_race_tick(delta)
	# Secrets: proximity collect (swim / walk / drive through).
	var secret_done := _done_list("secret_done")
	for i in range(SECRETS.size()):
		if secret_done.has(i):
			continue
		var node := _secret_nodes[i] as Node3D
		if node and is_instance_valid(node):
			node.rotation.y += delta * 1.6
			node.position.y = float(SECRETS[i][2].y) \
				+ sin(_time * 2.2 + float(i)) * 0.16
			if focus.distance_to(node.global_position) < 3.4:
				_mark_done("secret_done", i)
				node.visible = false
				var count := _done_list("secret_done").size()
				if _director:
					_director.call("add_cash", 250,
						_t("Secret: " + str(SECRETS[i][0]),
							"" + str(SECRETS[i][1])))
					_director.call("snd_pickup")
				_feedback(_t("✨ Secret %d/%d — %s",
					"✨ %d/%d — %s") % [count, SECRETS.size(),
					_t(str(SECRETS[i][3]), str(SECRETS[i][4]))])
				if count >= SECRETS.size() and _director:
					_director.call("add_cash", 1500,
						_t("All secrets found!", ""))
	# Photo rings pulse.
	for i in range(_photo_nodes.size()):
		var node := _photo_nodes[i] as Node3D
		if node and is_instance_valid(node) and node.visible:
			var s := 1.0 + sin(_time * 2.6 + float(i) * 1.3) * 0.06
			node.scale = Vector3.ONE * s \
				* (0.72 if _done_list("photo_done").has(i) else 1.0)
	# Courier delivery.
	if _courier_state == "carrying":
		_courier_t -= delta
		var job: Array = COURIER_JOBS[_courier_idx]
		if _label and _race_state == "":
			_label.text = _t("📦 Deliver to %s — %d m  ⏱ %d:%02d",
				"📦 %s — %d ⏱ %d:%02d") % [
				_t(str(job[3]), str(job[4])),
				int(focus.distance_to(job[5])),
				int(_courier_t) / 60, int(_courier_t) % 60]
			_label.visible = true
		if focus.distance_to(job[5]) < 17.0:
			var reward := int(job[6])
			if _director:
				_director.call("add_cash", reward,
					_t("Courier delivered: " + str(job[3]),
						"" + str(job[4])))
				_director.call("snd_stinger", "mission_complete")
			_feedback(_t("📦 Delivered! +%d CR", "📦 ! +%d CR")
				% reward)
			_courier_state = ""
			_courier_done += 1
			_courier_idx = (_courier_idx + 1) % COURIER_JOBS.size()
			_cfg.set_value("pro", "courier_idx", _courier_idx)
			_save()
			_update_courier_marker()
			if _label:
				_label.visible = false
		elif _courier_t <= 0.0:
			_courier_state = ""
			_update_courier_marker()
			_feedback(_t("📦 Courier job expired. Pick it up again at the marker.",
				""))
			if _label:
				_label.visible = false
	elif _label and _race_state == "":
		# Context prompt near race start.
		if _in_vehicle() and focus.distance_to(RACE_START) < 42.0:
			var best := float(_cfg.get_value("pro", "race_best", 0.0))
			_label.text = _t("🏁 Harbor Sprint vs Rival — tap JOBS > START to race%s",
				"🏁 — [R]%s") % (
				_t("  (best %.1fs)", "( %.1f )") % best
				if best > 0.0 else "")
			_label.visible = true
		else:
			_label.visible = false
