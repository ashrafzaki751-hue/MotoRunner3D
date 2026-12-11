extends Node3D
## Program 3 / Phase B — police pursuit.
## Wanted state lives in CrimePoliceWeaponSystem; this system owns the
## response: procedural police cars (fleet police GLB is already used
## by traffic; pursuit cars are lightweight shared-material builds so
## spawning one never loads a texture), officers spawned through the
## crime system's faction-NPC factory, ram/block driving, bust rules
## (only when caught AND slow), and escape by breaking line-of-sight /
## distance over time (stars decay one at a time). Siren sound goes
## through the director's defensive GameAudio call; flashing light-bar
## is emissive (glow stays OFF, no extra real lights).

const MAX_CARS := 3
const MAX_OFFICERS := 4

var escaping: bool = false
var bust_progress: float = 0.0
var cars_spawned: int = 0
var escapes: int = 0

var _d: Node3D = null
var _rng := RandomNumberGenerator.new()
var _cars: Array = [] # {node, speed, hp, ram_cd, red, blue}
var _officers: Array = []
var _spawn_cd: float = 0.0
var _escape_t: float = 0.0
var _siren_on: bool = false
var _siren_retry_t: float = 0.0
var _siren_handle: int = -1
var _flash_t: float = 0.0
var _bust_warned: bool = false
var _shoot_cd: Dictionary = {}
var _last_seen_pos: Vector3 = Vector3.ZERO
var _unseen_t: float = 0.0

func setup(director: Node3D) -> void:
	_d = director
	_rng.seed = 424242
	_d.call("_log", "police system ready")

func active_cars() -> Array:
	var out: Array = []
	for c in _cars:
		if is_instance_valid(c["node"]):
			out.append(c["node"])
	return out

func officer_count() -> int:
	var n := 0
	for o in _officers:
		if is_instance_valid(o) and int(o.get("ai_state")) != 3:
			n += 1
	return n

func on_gunshot(_pos: Vector3) -> void:
	_spawn_cd = minf(_spawn_cd, 0.4) # response converges faster

func _desired_cars(stars: int) -> int:
	return [0, 1, 2, 2, 3, 3][clampi(stars, 0, 5)]

func _desired_officers(stars: int) -> int:
	return [0, 1, 2, 3, 4, 4][clampi(stars, 0, 5)]

func _mat(c: Color, emission: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.5
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emission
	return m

func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func _build_police_car() -> Dictionary:
	var node := Node3D.new()
	node.name = "PolicePursuitCar"
	var white := _mat(Color(0.92, 0.93, 0.95))
	var dark := _mat(Color(0.08, 0.10, 0.16))
	var blue := _mat(Color(0.10, 0.25, 0.75))
	_box(node, Vector3(1.9, 0.55, 4.4), Vector3(0, 0.55, 0), white)
	_box(node, Vector3(1.7, 0.5, 2.1), Vector3(0, 1.05, 0.15), dark)
	_box(node, Vector3(1.94, 0.22, 4.42), Vector3(0, 0.62, 0), blue)
	_box(node, Vector3(1.7, 0.18, 0.5), Vector3(0, 0.42, -2.05), dark)
	var wheel_mat := _mat(Color(0.05, 0.05, 0.06))
	for wx in [-0.85, 0.85]:
		for wz in [-1.45, 1.45]:
			var wheel := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.34
			cm.bottom_radius = 0.34
			cm.height = 0.24
			cm.radial_segments = 12
			wheel.mesh = cm
			wheel.material_override = wheel_mat
			wheel.position = Vector3(wx, 0.34, wz)
			wheel.rotation_degrees = Vector3(0, 0, 90)
			wheel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.add_child(wheel)
	var red_mat := _mat(Color(1.0, 0.15, 0.15), 2.5)
	var blue_mat := _mat(Color(0.20, 0.40, 1.0), 2.5)
	_box(node, Vector3(0.62, 0.16, 0.34), Vector3(-0.34, 1.42, 0.15), red_mat)
	_box(node, Vector3(0.62, 0.16, 0.34), Vector3(0.34, 1.42, 0.15), blue_mat)
	var head_mat := _mat(Color(1.0, 0.95, 0.80), 1.6)
	_box(node, Vector3(0.42, 0.16, 0.06), Vector3(-0.62, 0.62, -2.21), head_mat)
	_box(node, Vector3(0.42, 0.16, 0.06), Vector3(0.62, 0.62, -2.21), head_mat)
	var label := Label3D.new()
	label.text = "شرطة"
	label.position = Vector3(0, 1.95, 0)
	label.font_size = 64
	label.pixel_size = 0.0068
	label.modulate = Color(0.55, 0.75, 1.0)
	label.outline_size = 12
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	node.add_child(label)
	add_child(node)
	return {"node": node, "speed": 0.0, "hp": 160.0, "ram_cd": 0.0,
		"red": red_mat, "blue": blue_mat, "disabled": false}

func _spawn_car() -> void:
	var player_pos: Vector3 = _d.call("player_pos")
	var back: Vector3 = -(_d.call("hero_forward") as Vector3)
	var ang := _rng.randf_range(-0.7, 0.7)
	var dir := back.rotated(Vector3.UP, ang)
	var pos := player_pos + dir * _rng.randf_range(58.0, 70.0)
	# Snap onto the nearest road centre-line (roads run through cell
	# centres: ..., 450, 550, 650, ...) so cars arrive on asphalt.
	var snap_x := roundf((pos.x - 50.0) / 100.0) * 100.0 + 50.0
	var snap_z := roundf((pos.z - 50.0) / 100.0) * 100.0 + 50.0
	if absf(pos.x - snap_x) < absf(pos.z - snap_z):
		pos.x = snap_x
	else:
		pos.z = snap_z
	pos.y = 0.05
	var car := _build_police_car()
	(car["node"] as Node3D).global_position = pos
	(car["node"] as Node3D).look_at(Vector3(player_pos.x, pos.y, player_pos.z), Vector3.UP)
	_cars.append(car)
	cars_spawned += 1
	_d.call("_log", "police car spawned at %s" % str(pos))

func _spawn_officer() -> void:
	var crime: Node = _d.get("crime")
	var player_pos: Vector3 = _d.call("player_pos")
	var pos := player_pos + Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)).normalized() * 22.0
	# Prefer deploying from the nearest pursuit car.
	var best_d := 1.0e9
	for c in _cars:
		var node := c["node"] as Node3D
		var d := node.global_position.distance_to(player_pos)
		if d < best_d:
			best_d = d
			pos = node.global_position + node.global_transform.basis.x * 2.2
	pos.y = 0.25
	var officer = crime.call("_spawn_faction_npc", 3, 2, pos)
	officer.set("speed", 4.35)
	var cap := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.38, 0.14, 0.38)
	cap.mesh = bm
	cap.material_override = _mat(Color(0.08, 0.18, 0.55), 0.5)
	cap.position = Vector3(0, 1.88, 0)
	cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(officer as Node3D).add_child(cap)
	_officers.append(officer)
	_d.call("_log", "officer deployed at %s" % str(pos))

func damage_car(car_node: Node3D, dmg: float) -> void:
	for c in _cars:
		if c["node"] == car_node:
			c["hp"] = float(c["hp"]) - dmg
			_d.call("_log", "police car hp=%.0f" % float(c["hp"]))
			if float(c["hp"]) <= 0.0 and not bool(c["disabled"]):
				c["disabled"] = true
				c["speed"] = 0.0
				_d.call("feedback", "عطّلت سيارة شرطة!")
				_d.call("report_crime", 1, "تدمير سيارة شرطة", "destroy_police_car", 6.0)
			return

func melee_hit_car(origin: Vector3, fwd: Vector3, reach: float, dmg: float) -> bool:
	for c in _cars:
		var node := c["node"] as Node3D
		var to_c := node.global_position - origin
		to_c.y = 0.0
		if to_c.length() <= reach + 1.6 and to_c.length() > 0.05 \
				and fwd.dot(to_c.normalized()) > 0.2:
			damage_car(node, dmg)
			_d.call("report_crime", 1, "تحطيم سيارة شرطة", "smash_police_car", 6.0)
			return true
	return false

func _stand_down() -> void:
	for c in _cars:
		(c["node"] as Node3D).queue_free()
	_cars.clear()
	var crime: Node = _d.get("crime")
	var npcs: Array = crime.get("_npcs")
	for o in _officers:
		if is_instance_valid(o):
			npcs.erase(o)
			(o as Node3D).queue_free()
	_officers.clear()
	bust_progress = 0.0
	escaping = false
	_escape_t = 0.0
	_set_siren(false)

func _set_siren(active: bool) -> void:
	if active == _siren_on:
		return
	_siren_on = active
	var audio: Node = _d.get("audio_node")
	var ok := false
	if audio != null and is_instance_valid(audio) and audio.has_method("start_siren"):
		if active and _cars.is_empty():
			_siren_on = false # retry next frame once a car exists to follow
			return
		if active:
			var follow: Node3D = (_cars[0]["node"] as Node3D) if not _cars.is_empty() else null
			_siren_handle = int(audio.call("start_siren", follow, _d.call("player_pos")))
			ok = _siren_handle >= 0
		else:
			if audio.has_method("stop_siren") and _siren_handle >= 0:
				audio.call("stop_siren", _siren_handle)
			_siren_handle = -1
			ok = true
	if not ok:
		ok = bool(_d.call("audio_call", ["set_siren", "siren_active", "set_siren_active"], {1: [active]}))
	if not ok and active:
		_siren_retry_t = 0.0 # periodic play_siren fallback in _process
	_d.call("_log", "siren %s (api=%s handle=%d)" % [str(active), str(ok), _siren_handle])

func _los_clear(from_pos: Vector3, to_pos: Vector3) -> bool:
	var hero: Node3D = _d.get("hero")
	var space := hero.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from_pos + Vector3(0, 1.5, 0),
		to_pos + Vector3(0, 1.2, 0), 1)
	q.exclude = [hero.get_rid()]
	return space.intersect_ray(q).is_empty()

func _process(delta: float) -> void:
	if _d == null:
		return
	var crime: Node = _d.get("crime")
	var stars: int = _d.call("wanted")
	var player_pos: Vector3 = _d.call("player_pos")
	# Siren periodic fallback if only a one-shot API exists.
	if _siren_on:
		_siren_retry_t -= delta
		if _siren_retry_t <= 0.0:
			_siren_retry_t = 2.4
			_d.call("audio_call", ["play_siren", "siren"], {0: [], 1: [true]})
	if stars <= 0:
		if not _cars.is_empty() or not _officers.is_empty():
			_stand_down()
		return
	if bool(crime.get("is_jailed")):
		_stand_down()
		return
	# Crime system's flat 16 s auto-clear is replaced by LOS escape.
	crime.set("wanted_cooldown", 9999.0) # LOS escape below is authoritative
	_set_siren(true)
	# Spawn response, staggered.
	_spawn_cd -= delta
	if _spawn_cd <= 0.0:
		_spawn_cd = 2.5
		if escaping and stars < 3:
			pass # hiding works: no fresh units materialise on a hidden player
		elif _cars.size() < mini(_desired_cars(stars), MAX_CARS):
			_spawn_car()
		elif officer_count() < mini(_desired_officers(stars), MAX_OFFICERS):
			_spawn_officer()
	_update_cars(delta, stars, player_pos)
	_update_officers(delta, stars, player_pos)
	_update_bust_and_escape(delta, stars, player_pos)
	# Light-bar strobe.
	_flash_t -= delta
	if _flash_t <= 0.0:
		_flash_t = 0.18
		for c in _cars:
			var red := c["red"] as StandardMaterial3D
			var blue := c["blue"] as StandardMaterial3D
			var tmp := red.emission_energy_multiplier
			red.emission_energy_multiplier = blue.emission_energy_multiplier
			blue.emission_energy_multiplier = tmp
			if red.emission_energy_multiplier == blue.emission_energy_multiplier:
				red.emission_energy_multiplier = 3.2
				blue.emission_energy_multiplier = 0.4

func _update_cars(delta: float, stars: int, player_pos: Vector3) -> void:
	for i in range(_cars.size() - 1, -1, -1):
		if bool(_cars[i].get("despawn", false)):
			(_cars[i]["node"] as Node3D).queue_free()
			_cars.remove_at(i)
	var player_speed: float = _d.call("player_speed")
	var in_vehicle: bool = _d.call("in_vehicle")
	for c in _cars:
		var node := c["node"] as Node3D
		c["ram_cd"] = maxf(0.0, float(c["ram_cd"]) - delta)
		if bool(c["disabled"]):
			continue
		# Target: intercept point; block ahead when the player drives.
		# When the player has broken contact, search the last-seen spot
		# instead of homing omnisciently (that is what makes escape real).
		var target := player_pos if _unseen_t < 1.0 else _last_seen_pos
		if in_vehicle:
			var hero: Node3D = _d.get("hero")
			var fwd: Vector3 = -hero.global_transform.basis.z
			fwd.y = 0.0
			if fwd.length_squared() > 0.01:
				target = player_pos + fwd.normalized() * 7.0
		var to_t := target - node.global_position
		to_t.y = 0.0
		var dist := to_t.length()
		var max_speed := 12.0 + 2.2 * float(stars)
		var desired := max_speed
		if not in_vehicle and dist < 9.0:
			desired = clampf(dist * 1.1, 0.0, max_speed) # pull up, deploy
		elif in_vehicle and dist < 6.0:
			desired = clampf(player_speed, 0.0, max_speed)
		c["speed"] = move_toward(float(c["speed"]), desired, 9.0 * delta)
		if dist > 0.5:
			var target_yaw := atan2(-to_t.x, -to_t.z)
			var turn := clampf(angle_difference(node.rotation.y, target_yaw),
				-1.5 * delta, 1.5 * delta)
			node.rotation.y += turn
		var fwd2: Vector3 = -node.global_transform.basis.z
		fwd2.y = 0.0
		node.global_position += fwd2.normalized() * float(c["speed"]) * delta
		node.global_position.y = 0.05
		# Ram: only vs on-foot player, with cooldown + knockback.
		var pd := node.global_position.distance_to(player_pos)
		if not in_vehicle and pd < 2.3 and float(c["speed"]) > 5.0 and float(c["ram_cd"]) <= 0.0:
			c["ram_cd"] = 1.6
			var hero2: Node3D = _d.get("hero")
			if "velocity" in hero2:
				var v: Vector3 = hero2.get("velocity")
				hero2.set("velocity", v + fwd2.normalized() * 8.0 + Vector3(0, 2.2, 0))
			_d.call("damage_player", 12.0, "police_ram")
			_d.call("feedback", "سيارة الشرطة صدمتك!")
		# A car left far behind drops out; the spawn logic may send a
		# fresh unit later (never teleports onto a hiding player).
		if pd > 215.0:
			c["despawn"] = true

func _update_officers(delta: float, stars: int, player_pos: Vector3) -> void:
	# Officers use crime ATTACK chase/melee; here: ranged fire at 3+ stars
	# when the player is armed or has fired recently.
	var recently_fired := Time.get_ticks_msec() - int(_d.get("last_gunshot_msec")) < 6000
	if stars < 3 or not (bool(_d.call("is_armed")) or recently_fired):
		return
	var shooters := 0
	for o in _officers:
		if shooters >= 2:
			return
		if not is_instance_valid(o) or int(o.get("ai_state")) != 2:
			continue
		var node := o as Node3D
		var dist := node.global_position.distance_to(player_pos)
		if dist < 5.0 or dist > 36.0:
			continue
		shooters += 1
		var id: int = o.get_instance_id()
		_shoot_cd[id] = float(_shoot_cd.get(id, _rng.randf_range(0.5, 1.3))) - delta
		if float(_shoot_cd[id]) <= 0.0:
			_shoot_cd[id] = _rng.randf_range(1.3, 2.1)
			var from_pos := node.global_position + Vector3(0, 1.35, 0)
			var target := player_pos + Vector3(0, 1.15, 0)
			var speed: float = _d.call("player_speed")
			var hit := _rng.randf() < clampf(0.40 - speed * 0.04, 0.08, 0.40) \
				and bool(_d.call("on_foot"))
			var end_pos := target if hit else target + Vector3(
				_rng.randf_range(-1.5, 1.5), _rng.randf_range(-0.4, 0.8), _rng.randf_range(-1.5, 1.5))
			var rig: Node = _d.get("rig")
			if rig:
				rig.call("spawn_tracer", from_pos, end_pos)
				rig.call("spawn_impact", end_pos, Vector3.UP)
			_d.call("snd_gunshot", 1)
			if hit:
				_d.call("damage_player", _rng.randf_range(6.0, 10.0), "police")
			_d.call("_log", "officer shot hit=%s" % str(hit))

func _update_bust_and_escape(delta: float, stars: int, player_pos: Vector3) -> void:
	var crime: Node = _d.get("crime")
	var speed: float = _d.call("player_speed")
	var in_vehicle: bool = _d.call("in_vehicle")
	# Nearest police presence + line of sight.
	var nearest := 1.0e9
	var seen := false
	for c in _cars:
		var node := c["node"] as Node3D
		var d := node.global_position.distance_to(player_pos)
		nearest = minf(nearest, d)
		if d < 52.0 and (d < 18.0 or _los_clear(node.global_position, player_pos)):
			seen = true
	for o in _officers:
		if not is_instance_valid(o) or int(o.get("ai_state")) == 3:
			continue
		var node2 := o as Node3D
		var d2 := node2.global_position.distance_to(player_pos)
		nearest = minf(nearest, d2)
		if d2 < 46.0 and (d2 < 16.0 or _los_clear(node2.global_position, player_pos)):
			seen = true
	if seen:
		_last_seen_pos = player_pos
		_unseen_t = 0.0
		for o in _officers:
			if is_instance_valid(o) and int(o.get("ai_state")) == 0:
				o.set("ai_state", 2)
				o.set("speed", 4.35)
	else:
		_unseen_t += delta
		if _unseen_t > 3.0:
			for o in _officers:
				if is_instance_valid(o) and int(o.get("ai_state")) == 2:
					o.set("ai_state", 0) # search around last-seen area
					o.set("speed", 2.6)
					o.set("patrol_target", _last_seen_pos)
					o.set("home_pos", _last_seen_pos)
	# Bust: caught AND slow. Fast players cannot be arrested.
	var slow_enough := speed < (1.6 if in_vehicle else 2.4)
	var caught := nearest < (4.2 if in_vehicle else 3.2)
	if caught and slow_enough:
		if not _bust_warned:
			_bust_warned = true
			_d.call("feedback", "الشرطة تقبض عليك — تحرك بسرعة!")
		bust_progress += delta / 2.2
		crime.set("_arrest_progress", 0.0) # our meter is authoritative
		if bust_progress >= 1.0:
			bust_progress = 0.0
			_bust_warned = false
			crime.call("arrest_player")
			return
	else:
		bust_progress = maxf(0.0, bust_progress - delta * 0.7)
		if bust_progress <= 0.0:
			_bust_warned = false
		crime.set("_arrest_progress", 0.0)
	# Escape: break LOS / get far, hold it, stars decay one by one.
	if seen:
		escaping = false
		_escape_t = maxf(0.0, _escape_t - delta * 1.5)
	else:
		escaping = true
		_escape_t += delta
		var needed := 7.0 + 3.0 * float(stars)
		if _escape_t >= needed:
			_escape_t = 0.0
			crime.set("wanted_level", maxi(0, stars - 1))
			if stars - 1 <= 0:
				escapes += 1
				_d.call("feedback", "هربت من الشرطة! النجوم صفر")
				_d.call("snd_stinger", "escape")
				_stand_down()
			else:
				_d.call("feedback", "النجوم تنخفض... اختبئ أكثر (%d)" % (stars - 1))
			_d.call("_log", "escape decay stars %d -> %d" % [stars, stars - 1])
