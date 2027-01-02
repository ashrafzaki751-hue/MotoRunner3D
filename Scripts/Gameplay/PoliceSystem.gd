extends Node3D
## Program 4 / Phase C — professional police response.
## Wanted state lives in CrimePoliceWeaponSystem; this system owns the
## response. Units are marked procedural cars from PoliceUnitFactory
## (white/black livery, POLICE lettering, emissive light bar + fake
## ground-glow pools, zero textures / zero real lights).
##
## Pursuit AI is role-based, not tail-chasing:
##   LEAD    — intercept course to the player's predicted position.
##   FLANK   — runs alongside, then PIT/ram attempts into the player.
##   BLOCKER — races ahead of the player's line and parks across it.
## At 3★+ roadblocks (2 angled cars + cones + spike strip + officers)
## are set on the road ahead; at 4★+ a helicopter joins with a visual
## (P10-2B tune: was 5★, which play rarely reached; roadblock also
## triggers at lower speed so bike riders actually meet one).
## searchlight. Officers deploy from stopped cars and chase on foot.
## Bust/escape fairness from Program 3 is unchanged: bust only when
## caught AND slow; escape by breaking line-of-sight, stars decay.
## Siren follows the lead car through the GameAudio API.

const FactoryScript := preload("res://Scripts/Gameplay/PoliceUnitFactory.gd")
const CrashSystemScript := preload("res://Scripts/Gameplay/CrashSystem.gd")
const MAX_CARS := 5
const MAX_OFFICERS := 6
const ROLE_LEAD := 0
const ROLE_FLANK := 1
const ROLE_BLOCKER := 2
const ROLE_PATTERN := [ROLE_LEAD, ROLE_FLANK, ROLE_BLOCKER, ROLE_FLANK, ROLE_LEAD]

var escaping: bool = false
var crash_system: Node3D = null # P10 WS2: explosion/fire/truck/unstuck
var bust_progress: float = 0.0
var escape_progress: float = 0.0 # Phase 5 WS-A: 0..1 to next star drop
var officer_shots: int = 0
var officer_reloads: int = 0
var cars_spawned: int = 0
var escapes: int = 0
var roadblocks_spawned: int = 0
var pit_hits: int = 0
var spike_hits: int = 0
var officers_deployed: int = 0
var heli_active: bool = false

var _d: Node3D = null
var _factory = null
var _rng := RandomNumberGenerator.new()
var _cars: Array = [] # pursuit unit dicts (see _spawn_car)
var _blockers: Array = [] # roadblock dicts {units, centre, dir, life, strip...}
var _officers: Array = []
var _heli: Dictionary = {}
var _spawn_cd: float = 0.0
var _roadblock_cd: float = 3.0
var _escape_t: float = 0.0
var _siren_on: bool = false
var _siren_retry_t: float = 0.0
var _siren_handle: int = -1
var _siren_follow: Node3D = null
var _time: float = 0.0
var _bust_warned: bool = false
var _shoot_cd: Dictionary = {}
var _gun_state: Dictionary = {} # Phase 5 WS-A officer mag/burst/reload
var _warned_drop_weapon: bool = false
var _last_seen_pos: Vector3 = Vector3.ZERO
var _unseen_t: float = 0.0
var _player_vel: Vector3 = Vector3.ZERO
var _prev_player_pos: Vector3 = Vector3.ZERO
var _vel_init: bool = false
var _prev_stars: int = 0 # SHOOTFIX WS-C dispatch pacing
var _dispatch_pending: bool = false # Slice F: first unit after an escalation always dispatches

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
	_d = director
	_factory = FactoryScript.new()
	_rng.seed = 424242
	_d.call("_log", "police system ready (phase C professional)")
	# P10 WS2: crash/fire/fire-truck + unstuck safeguard ride along
	# with the police response (wanted/chase/bust stay here).
	crash_system = CrashSystemScript.new()
	crash_system.name = "CrashSystem"
	add_child(crash_system)
	crash_system.setup(director)

func active_cars() -> Array:
	var out: Array = []
	for c in _cars:
		if is_instance_valid(c["node"]):
			out.append(c["node"])
	for b in _blockers:
		for u in b["units"]:
			if is_instance_valid(u["node"]):
				out.append(u["node"])
	return out

func officer_count() -> int:
	var n := 0
	for o in _officers:
		if is_instance_valid(o) and int(o.get("ai_state")) != 3:
			n += 1
	return n

## SHOOTFIX WS-C firing lane: the corridor the player is aiming /
## facing down. Police positioning keeps stopped cars and deployed
## officers out of it — a unit parked between camera and target
## blocks the shot and fills the screen (walk_shoot error 7).
func _lane_dir() -> Vector3:
	var dir: Vector3 = _d.call("camera_forward") \
		if bool(_d.call("is_aiming_weapon")) \
		else _d.call("hero_forward")
	dir.y = 0.0
	return dir.normalized() if dir.length_squared() > 0.01 \
		else Vector3.FORWARD

## {ahead, lateral} of a point in lane space (lateral signed).
func _lane_coords(pos: Vector3, player_pos: Vector3) -> Vector2:
	var lane := _lane_dir()
	var side := Vector3(-lane.z, 0, lane.x)
	var rel := pos - player_pos
	rel.y = 0.0
	return Vector2(rel.dot(lane), rel.dot(side))

func _in_lane(pos: Vector3, player_pos: Vector3) -> bool:
	var lc := _lane_coords(pos, player_pos)
	return lc.x > 1.5 and lc.x < 24.0 and absf(lc.y) < 3.4

## Harness/debug snapshot of the pursuit (roles, distances, speeds,
## lane coordinates so a harness can assert no unit blocks the lane).
func pursuit_info() -> Array:
	var out: Array = []
	var p: Vector3 = _d.call("player_pos")
	for c in _cars:
		var node := c["node"] as Node3D
		var lc := _lane_coords(node.global_position, p)
		out.append({"role": int(c["role"]), "dist": node.global_position.distance_to(p),
			"speed": float(c["speed"]), "disabled": bool(c["disabled"]),
			"lane_ahead": lc.x, "lane_lateral": lc.y,
			"pos": node.global_position})
	return out

func on_gunshot(pos: Vector3) -> void:
	# SHOOTFIX WS-C: gunfire no longer fast-forwards dispatch to
	# 0.4 s (every rifle round pulled the next car in instantly and
	# the burst was swamped before it ended). Units already out
	# still converge; fresh backup keeps its dispatch interval.
	_spawn_cd = minf(_spawn_cd, 1.8)
	# Phase 5 WS-A: officers near the shot take cover (suppression).
	for o in _officers:
		if is_instance_valid(o) and int(o.get("ai_state")) == 2 \
				and (o as Node3D).global_position.distance_to(pos) < 36.0:
			(o as Node).set_meta("combat_suppressed_until",
				Time.get_ticks_msec() + 1100)

func _desired_cars(stars: int) -> int:
	return [0, 1, 2, 3, 4, 5][clampi(stars, 0, 5)]

func _desired_officers(stars: int) -> int:
	return [0, 1, 2, 3, 4, 5][clampi(stars, 0, 5)]

func _snap_road(pos: Vector3) -> Vector3:
	var snap_x := roundf((pos.x - 50.0) / 100.0) * 100.0 + 50.0
	var snap_z := roundf((pos.z - 50.0) / 100.0) * 100.0 + 50.0
	if absf(pos.x - snap_x) < absf(pos.z - snap_z):
		pos.x = snap_x
	else:
		pos.z = snap_z
	return pos

func _spawn_car() -> void:
	var player_pos: Vector3 = _d.call("player_pos")
	var role: int = ROLE_PATTERN[mini(_cars.size(), ROLE_PATTERN.size() - 1)]
	var back: Vector3 = -(_d.call("hero_forward") as Vector3)
	var side := Vector3(-back.z, 0, back.x)
	var dir := back
	match role:
		ROLE_FLANK:
			dir = (back + side * (1.0 if _cars.size() % 2 == 1 else -1.0)).normalized()
		ROLE_BLOCKER:
			# SHOOTFIX WS-C: blocker arrives from the flank, not
			# head-on down the player's firing lane (it used to
			# drive straight at the camera and park in the shot).
			dir = (side * (1.0 if _cars.size() % 2 == 0 else -1.0)
				+ back * 0.35).normalized()
	dir = dir.rotated(Vector3.UP, _rng.randf_range(-0.35, 0.35))
	var pos := _snap_road(player_pos + dir * _rng.randf_range(44.0, 54.0)) # Slice E: pursuit joins visibly sooner
	pos.y = 0.05
	var car: Dictionary = _factory.build_car()
	add_child(car["node"])
	(car["node"] as Node3D).global_position = pos
	(car["node"] as Node3D).look_at(Vector3(player_pos.x, pos.y, player_pos.z),
		Vector3.UP)
	car.merge({"speed": 0.0, "hp": 170.0, "ram_cd": 0.0, "pit_cd": 0.0,
		"disabled": false, "role": role, "phase": _rng.randf(),
		"crew_deployed": false, "parked": false, "despawn": false,
		"flank_sign": 1.0 if _cars.size() % 2 == 1 else -1.0,
		# SHOOTFIX WS-C: which side of the firing lane this unit
		# takes up its stop position on (alternating per unit).
		"lane_sign": 1.0 if _cars.size() % 2 == 0 else -1.0})
	_cars.append(car)
	cars_spawned += 1
	# A fresh unit is dispatched to the player's known position:
	# contact starts established (spawn range > sight range, so
	# without this the unit would search a stale last-seen point).
	_last_seen_pos = player_pos
	_unseen_t = 0.0
	_d.call("_log", "police car spawned role=%d at %s" % [role, str(pos)])

func _spawn_officer_at(pos: Vector3, hold_post: bool = false) -> void:
	if officer_count() >= MAX_OFFICERS:
		return
	var crime: Node = _d.get("crime")
	pos.y = 0.25
	var officer = crime.call("_spawn_faction_npc", 3, 2, pos)
	officer.set("speed", 4.45)
	# CARFIX WS-C: deploy facing the player, never a back-turned
	# statue pointing at traffic.
	var to_p: Vector3 = _d.call("player_pos") - pos
	to_p.y = 0.0
	if to_p.length_squared() > 0.04:
		(officer as Node3D).rotation.y = atan2(-to_p.x, -to_p.z)
	# Program 7: downloaded Quaternius SWAT officer model (CC0).
	_factory.dress_officer(officer)
	if hold_post:
		# PHASE7 U28: roadblock officers hold their post beside
		# the car (ready idle clips) until the hero closes in,
		# instead of sprinting 58 m and never reading as posted.
		officer.set_meta("roadblock_post", pos)
		officer.set("ai_state", 0) # PATROL at post
		officer.set("home_pos", pos)
		officer.set("patrol_target", pos)
		officer.set("patrol_wait", 30.0)
	_officers.append(officer)
	officers_deployed += 1
	_d.call("_log", "officer deployed at %s" % str(pos))

func damage_car(car_node: Node3D, dmg: float) -> void:
	var pools: Array = [_cars]
	for b in _blockers:
		pools.append(b["units"])
	for pool in pools:
		for c in pool:
			if c["node"] == car_node:
				c["hp"] = float(c.get("hp", 170.0)) - dmg
				_d.call("_log", "police car hp=%.0f" % float(c["hp"]))
				if float(c["hp"]) <= 0.0 and not bool(c.get("disabled", false)):
					c["disabled"] = true
					c["speed"] = 0.0
					_d.call("feedback", _t("Police car disabled!", ""))
					_d.call("report_crime", 1, _t("Destroyed a police car", ""),
						"destroy_police_car", 6.0)
				return

func melee_hit_car(origin: Vector3, fwd: Vector3, reach: float, dmg: float) -> bool:
	for node in active_cars():
		var to_c := (node as Node3D).global_position - origin
		to_c.y = 0.0
		if to_c.length() <= reach + 1.6 and to_c.length() > 0.05 \
				and fwd.dot(to_c.normalized()) > 0.2:
			damage_car(node, dmg)
			_d.call("report_crime", 1, _t("Smashed a police car", ""), "smash_police_car", 6.0)
			return true
	return false

# ---------------------------------------------------------------- roadblock
## Public so a harness can force one; normal play calls it on the timer.
func force_roadblock() -> bool:
	var stars: int = _d.call("wanted")
	if stars < 3 or not _blockers.is_empty():
		return false
	var player_pos: Vector3 = _d.call("player_pos")
	var dir := _player_vel
	dir.y = 0.0
	if dir.length() < 2.0:
		dir = _d.call("hero_forward")
	dir = dir.normalized()
	# Phase 5 WS-A fairness: placement distance scales with player
	# speed so a fast driver still gets reaction time (58 m at
	# 90 km/h was ~2.3 s, often around a corner).
	var rb_dist := clampf(58.0 + float(_d.call("player_speed")) * 1.35,
		58.0, 98.0)
	var centre := player_pos + dir * rb_dist
	# Snap the cross axis onto the road centre-line the player is using.
	if absf(dir.x) > absf(dir.z):
		centre.z = roundf((centre.z - 50.0) / 100.0) * 100.0 + 50.0
	else:
		centre.x = roundf((centre.x - 50.0) / 100.0) * 100.0 + 50.0
	centre.y = 0.05
	var lateral := Vector3(-dir.z, 0, dir.x)
	var holder := Node3D.new()
	holder.name = "PoliceRoadblock"
	add_child(holder)
	var units: Array = []
	for s in [-1.0, 1.0]:
		var unit: Dictionary = _factory.build_car()
		holder.add_child(unit["node"])
		var node := unit["node"] as Node3D
		node.global_position = centre + lateral * (3.6 * s)
		# Angled across the road, nose toward the approaching player.
		var fwd := (-dir).rotated(Vector3.UP, 0.55 * s)
		node.rotation.y = atan2(-fwd.x, -fwd.z)
		unit.merge({"speed": 0.0, "hp": 170.0, "disabled": false,
			"phase": _rng.randf(), "spins": unit["spins"],
			"steers": unit["steers"]})
		units.append(unit)
		_spawn_officer_at(node.global_position + lateral * (2.6 * s)
			- dir * 1.5, true)
	for i in range(7):
		_factory.build_cone(holder, centre - dir * 10.0
			+ lateral * (-9.0 + 3.0 * float(i)))
	# Phase 5 WS-A: strip covers most of the road but leaves a
	# threadable gap on one side — skill beats the roadblock.
	var strip: Node3D = _factory.build_spike_strip(8.0)
	holder.add_child(strip)
	strip.global_position = centre - dir * 6.5 + lateral * 1.8
	strip.rotation.y = atan2(-lateral.z, lateral.x)
	_blockers.append({"holder": holder, "units": units, "centre": centre,
		"dir": dir, "lateral": lateral, "life": 50.0, "strip": strip,
		"strip_pos": strip.global_position, "strip_used": false})
	roadblocks_spawned += 1
	_roadblock_cd = 42.0
	_d.call("feedback", _t("Police roadblock ahead!", ""))
	_d.call("_log", "roadblock set at %s dir=%s" % [str(centre), str(dir)])
	return true

func _update_roadblocks(delta: float, player_pos: Vector3) -> void:
	for i in range(_blockers.size() - 1, -1, -1):
		var b: Dictionary = _blockers[i]
		b["life"] = float(b["life"]) - delta
		var centre: Vector3 = b["centre"]
		var passed := (player_pos - centre).dot(b["dir"]) > 55.0
		if float(b["life"]) <= 0.0 or passed \
				or player_pos.distance_to(centre) > 130.0:
			(b["holder"] as Node3D).queue_free()
			_blockers.remove_at(i)
			continue
		# Spike strip: player vehicle crossing the mat loses speed hard.
		if not bool(b["strip_used"]) and bool(_d.call("in_vehicle")):
			var rel := player_pos - (b["strip_pos"] as Vector3)
			var along: float = rel.dot(b["lateral"])
			var across: float = rel.dot(b["dir"])
			if absf(along) < 4.0 and absf(across) < 1.1 \
					and float(_d.call("player_speed")) > 6.0:
				b["strip_used"] = true
				spike_hits += 1
				_apply_spike_slow()
				(b["strip"] as Node3D).scale.y = 0.35 # flattened, spent
				_d.call("feedback", _t("Spike strip! Tyres deflating — speed collapsing", ""))
				_d.call("_log", "spike strip hit player")

func _apply_spike_slow() -> void:
	# Existing vehicle state only (velocity / current_speed); the
	# driving model itself is untouched.
	var hs: Node = _d.get("hero_state")
	if hs == null:
		return
	for key in ["active_car", "bike", "scooter"]:
		var veh = hs.get(key)
		if veh != null and is_instance_valid(veh):
			if "velocity" in veh:
				veh.set("velocity", (veh.get("velocity") as Vector3) * 0.42)
			if "current_speed" in veh:
				veh.set("current_speed", float(veh.get("current_speed")) * 0.42)

# ---------------------------------------------------------------- helicopter
func _update_heli(delta: float, stars: int, player_pos: Vector3) -> void:
	if stars >= 4 and _heli.is_empty():
		_heli = _factory.build_helicopter()
		add_child(_heli["node"])
		add_child(_heli["cone"])
		add_child(_heli["pool"])
		var start := player_pos + Vector3(-40, 30, -40)
		(_heli["node"] as Node3D).global_position = start
		heli_active = true
		_d.call("feedback", _t("Police helicopter overhead!", ""))
		_d.call("_log", "police helicopter deployed")
	elif stars < 4 and not _heli.is_empty():
		_free_heli()
	if _heli.is_empty():
		return
	var node := _heli["node"] as Node3D
	var orbit := Vector3(sin(_time * 0.22), 0, cos(_time * 0.22)) * 13.0
	# Phase 5 WS-A fairness: once contact is lost the helicopter
	# searches the last-seen point instead of omnisciently
	# tracking the hidden player (cover/underpass escape works).
	var track_pos := player_pos if _unseen_t < 1.5 else _last_seen_pos
	var target := track_pos + orbit + Vector3(0, 27, 0)
	node.global_position = node.global_position.lerp(target,
		clampf(delta * 0.55, 0.0, 1.0))
	var to_p := track_pos - node.global_position
	to_p.y = 0.0
	if to_p.length() > 1.0:
		var yaw := atan2(-to_p.x, -to_p.z)
		node.rotation.y = lerp_angle(node.rotation.y, yaw, delta * 1.6)
	node.rotation.z = clampf(sin(_time * 0.9) * 0.05, -0.06, 0.06)
	(_heli["rotor"] as Node3D).rotation.y += delta * 26.0
	(_heli["tail_rotor"] as Node3D).rotation.x += delta * 34.0
	# Searchlight cone from belly to a pool centred on the player.
	var belly := node.global_position + Vector3(0, -1.0, 0)
	var ground := Vector3(track_pos.x, 0.07, track_pos.z)
	var cone := _heli["cone"] as MeshInstance3D
	var span := ground - belly
	cone.global_position = belly + span * 0.5
	cone.scale = Vector3(9.5, span.length(), 9.5)
	cone.global_transform.basis = Basis(
		Quaternion(Vector3.UP, -span.normalized())).scaled(cone.scale)
	(_heli["pool"] as MeshInstance3D).global_position = ground

func _free_heli() -> void:
	for key in ["node", "cone", "pool"]:
		if _heli.has(key) and is_instance_valid(_heli[key]):
			(_heli[key] as Node).queue_free()
	_heli.clear()
	heli_active = false

# ---------------------------------------------------------------- lifecycle
func _stand_down() -> void:
	for c in _cars:
		(c["node"] as Node3D).queue_free()
	_cars.clear()
	for b in _blockers:
		(b["holder"] as Node3D).queue_free()
	_blockers.clear()
	_free_heli()
	var crime: Node = _d.get("crime")
	var npcs: Array = crime.get("_npcs")
	for o in _officers:
		if is_instance_valid(o):
			npcs.erase(o)
			(o as Node3D).queue_free()
	_officers.clear()
	bust_progress = 0.0
	escape_progress = 0.0
	_prev_stars = 0
	_warned_drop_weapon = false
	escaping = false
	_escape_t = 0.0
	_roadblock_cd = 6.0
	_set_siren(false)

func _set_siren(active: bool) -> void:
	if active == _siren_on and active:
		# Re-point the siren if its follow car is gone / no longer lead.
		if is_instance_valid(_siren_follow) and not _cars.is_empty() \
				and _siren_follow == _cars[0]["node"]:
			return
		_set_siren(false)
	if active == _siren_on:
		return
	_siren_on = active
	var audio: Node = _d.get("audio_node")
	var ok := false
	if audio != null and is_instance_valid(audio) and audio.has_method("start_siren"):
		if active and _cars.is_empty():
			_siren_on = false # retry once a car exists to follow
			return
		if active:
			_siren_follow = _cars[0]["node"] as Node3D
			_siren_handle = int(audio.call("start_siren", _siren_follow,
				_d.call("player_pos")))
			ok = _siren_handle >= 0
		else:
			if audio.has_method("stop_siren") and _siren_handle >= 0:
				audio.call("stop_siren", _siren_handle)
			_siren_handle = -1
			_siren_follow = null
			ok = true
	if not ok:
		ok = bool(_d.call("audio_call", ["set_siren", "siren_active",
			"set_siren_active"], {1: [active]}))
	if not ok and active:
		_siren_retry_t = 0.0
	_d.call("_log", "siren %s (api=%s handle=%d)" % [str(active), str(ok),
		_siren_handle])

func _los_clear(from_pos: Vector3, to_pos: Vector3) -> bool:
	var hero: Node3D = _d.get("hero")
	var space := hero.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from_pos + Vector3(0, 1.5, 0),
		to_pos + Vector3(0, 1.2, 0), 1 | 2) # Phase 5 WS-A: vehicles block sight/fire
	q.exclude = [hero.get_rid()]
	return space.intersect_ray(q).is_empty()

func _process(delta: float) -> void:
	if _d == null:
		return
	_time += delta
	var crime: Node = _d.get("crime")
	var stars: int = _d.call("wanted")
	var player_pos: Vector3 = _d.call("player_pos")
	# Track player velocity for intercept courses (teleport-safe).
	if _vel_init and delta > 0.0001:
		var raw := (player_pos - _prev_player_pos) / delta
		if raw.length() < 60.0:
			_player_vel = _player_vel.lerp(raw, clampf(delta * 5.0, 0, 1))
		else:
			_player_vel = Vector3.ZERO
	_prev_player_pos = player_pos
	_vel_init = true
	if _siren_on:
		_siren_retry_t -= delta
		if _siren_retry_t <= 0.0:
			_siren_retry_t = 2.4
			_d.call("audio_call", ["play_siren", "siren"], {0: [], 1: [true]})
	if stars <= 0:
		if not _cars.is_empty() or not _officers.is_empty() \
				or not _blockers.is_empty() or heli_active:
			_stand_down()
		return
	if bool(crime.get("is_jailed")):
		_stand_down()
		return
	crime.set("wanted_cooldown", 9999.0) # LOS escape below is authoritative
	_set_siren(true)
	# SHOOTFIX WS-C dispatch pacing: first unit is dispatched after
	# a beat (not materialised the frame the first round lands) and
	# backup trickles in — more units at higher stars, but a rifle
	# burst is answered by the first car/officer, not instantly
	# swamped by the full desired count.
	if stars > _prev_stars:
		_spawn_cd = clampf(_spawn_cd, 1.4, 2.2 if _prev_stars == 0 else 1.4)
		_dispatch_pending = true
		# Slice F: a fresh escalation is a fresh report — dispatch
		# knows where it happened. Without this, _unseen_t from an
		# earlier episode stayed >3 forever (no unit exists to see
		# the player), so no pursuit car ever spawned and the siren
		# never sounded at 3 stars while driving.
		_unseen_t = 0.0
		_last_seen_pos = player_pos
	_prev_stars = stars
	_spawn_cd -= delta
	if _spawn_cd <= 0.0:
		_spawn_cd = maxf(2.6, 5.4 - 0.55 * float(stars))
		if _unseen_t > 3.0 and not _dispatch_pending:
			pass # Phase 5 WS-A: hiding works at every star level —
			# no fresh units materialise on a hidden player; the
			# units already out search the last-seen point.
		elif _cars.size() < mini(_desired_cars(stars), MAX_CARS):
			_dispatch_pending = false
			_spawn_car()
	# Roadblocks at 3★+ against a driving player.
	_roadblock_cd -= delta
	if stars >= 3 and _roadblock_cd <= 0.0 and _unseen_t < 1.0 \
			and bool(_d.call("in_vehicle")) \
			and float(_d.call("player_speed")) > 5.0:
		force_roadblock()
	_update_cars(delta, stars, player_pos)
	_update_roadblocks(delta, player_pos)
	_update_heli(delta, stars, player_pos)
	_update_officers(delta, stars, player_pos)
	_update_bust_and_escape(delta, stars, player_pos)
	_update_strobes()

func _update_strobes() -> void:
	var units: Array = _cars.duplicate()
	for b in _blockers:
		units.append_array(b["units"])
	for c in units:
		var t := fposmod(_time * 1.9 + float(c.get("phase", 0.0)), 1.0)
		# Double-flash each side in turn, like a real light bar.
		var red_on := t < 0.14 or (t > 0.22 and t < 0.36)
		var blue_on := (t > 0.5 and t < 0.64) or (t > 0.72 and t < 0.86)
		(c["red"] as StandardMaterial3D).emission_energy_multiplier = \
			4.6 if red_on else 0.25 # daytime-visible strobe
		(c["blue"] as StandardMaterial3D).emission_energy_multiplier = \
			4.6 if blue_on else 0.25
		var rg := c["red_glow"] as StandardMaterial3D
		var bg := c["blue_glow"] as StandardMaterial3D
		rg.albedo_color.a = 0.13 if red_on else 0.02 # daytime-subtle
		bg.albedo_color.a = 0.13 if blue_on else 0.02

func _role_target(c: Dictionary, player_pos: Vector3, in_vehicle: bool) -> Vector3:
	if _unseen_t >= 1.0:
		return _last_seen_pos # search last-seen, never home omnisciently
	var vel := _player_vel
	vel.y = 0.0
	var speed := vel.length()
	var dir := vel / speed if speed > 1.5 else (_d.call("hero_forward") as Vector3)
	var lateral := Vector3(-dir.z, 0, dir.x)
	var node := c["node"] as Node3D
	var dist := node.global_position.distance_to(player_pos)
	if not in_vehicle:
		# SHOOTFIX WS-C on-foot stops: every role takes an OFFSET
		# position beside the firing lane instead of driving at
		# the player. Old targets were the player himself (LEAD),
		# 3.5 m to his side (FLANK) and 6 m straight ahead of him
		# (BLOCKER — parked between camera and target, error 7).
		# Now: LEAD pulls up at the side-rear quarter, FLANK wide
		# on its side, BLOCKER ahead-side angled across the escape
		# line but well clear of the lane axis. Officers deploy
		# from the far side and close on foot (cover side).
		var lane := _lane_dir()
		var lane_side := Vector3(-lane.z, 0, lane.x)
		var sgn := float(c.get("lane_sign", 1.0))
		var target: Vector3
		match int(c["role"]):
			ROLE_FLANK:
				target = player_pos + lane_side * sgn * 9.0 \
					+ lane * 2.0
			ROLE_BLOCKER:
				target = player_pos + lane * 14.0 \
					+ lane_side * sgn * 8.0
			_:
				target = player_pos + lane_side * sgn * 6.5 \
					- lane * 3.0
		# Lane guard: a unit transiting through the corridor ahead
		# of an aiming player steers out of it instead of slowing
		# to a stop in the shot.
		if bool(_d.call("is_aiming_weapon")) \
				and _in_lane(node.global_position, player_pos):
			var lc := _lane_coords(node.global_position, player_pos)
			var out_sign := sgn if absf(lc.y) < 0.5 \
				else (1.0 if lc.y > 0.0 else -1.0)
			target += lane_side * out_sign * 7.0
		return target
	match int(c["role"]):
		ROLE_FLANK:
			# Alongside point; once alongside, cut in for the PIT.
			var alongside := player_pos + lateral * 4.3 * float(c["flank_sign"]) \
				- dir * 1.2
			if node.global_position.distance_to(alongside) < 5.0 \
					and float(c["pit_cd"]) <= 0.0 and speed > 5.0:
				return player_pos + dir * 1.5 # steer into the player's flank
			return alongside + vel * clampf(dist / 18.0, 0.0, 1.6)
		ROLE_BLOCKER:
			return player_pos + dir * 17.0 + vel * 0.7
		_: # LEAD: true intercept — where the player will be, not is.
			var t := clampf(dist / maxf(float(c["speed"]), 9.0), 0.0, 2.4)
			return player_pos + vel * t * 0.9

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
		c["pit_cd"] = maxf(0.0, float(c["pit_cd"]) - delta)
		if bool(c["disabled"]):
			c["speed"] = move_toward(float(c["speed"]), 0.0, 14.0 * delta)
			_drive_unit(c, delta, 0.0)
			continue
		var target := _role_target(c, player_pos, in_vehicle)
		var to_t := target - node.global_position
		to_t.y = 0.0
		var dist_t := to_t.length()
		var pd := node.global_position.distance_to(player_pos)
		# Blocker parks across the player's line once it gets ahead.
		if int(c["role"]) == ROLE_BLOCKER and in_vehicle and _unseen_t < 1.0:
			var vel := _player_vel
			vel.y = 0.0
			if vel.length() > 3.0:
				var ahead := (node.global_position - player_pos).dot(
					vel.normalized())
				if ahead > 9.0 and ahead < 26.0 and dist_t < 9.0:
					c["parked"] = true
				elif ahead < -4.0 or pd > 48.0:
					c["parked"] = false
		var max_speed := 15.0 + 2.2 * float(stars) # Slice E: 3★ 21.6, 5★ 26 m/s (was too slow to catch a driven car)
		if pd > 65.0:
			max_speed += 4.5 # catch-up rubber band, only from far behind
		elif in_vehicle and pd < 35.0:
			# Phase 5 WS-A: taper the rubber band near the player
			# so units match pace instead of slamming in.
			max_speed = minf(max_speed, player_speed + 4.5)
		var desired := max_speed
		var target_yaw := node.rotation.y
		if dist_t > 0.6:
			target_yaw = atan2(-to_t.x, -to_t.z)
		var yaw_err := absf(angle_difference(node.rotation.y, target_yaw))
		desired *= clampf(1.15 - yaw_err / 1.4, 0.30, 1.0) # brake for turns
		if bool(c["parked"]):
			desired = 0.0
			var vel2 := _player_vel
			vel2.y = 0.0
			if vel2.length() > 1.0:
				var across := Vector3(-vel2.normalized().z, 0,
					vel2.normalized().x)
				target_yaw = atan2(-across.x, -across.z)
		elif not in_vehicle and dist_t < 14.0:
			# SHOOTFIX WS-C: brake to a stop AT the offset position
			# (was: stop 4.5 m from the player, i.e. on top of the
			# camera / in the lane wherever the approach came from).
			desired = clampf((dist_t - 1.2) * 1.15, 0.0, max_speed)
		elif in_vehicle and pd < 5.5 and int(c["role"]) == ROLE_LEAD:
			desired = clampf(player_speed + 1.5, 0.0, max_speed)
		var accel := 10.5 if desired > float(c["speed"]) else 16.0
		c["speed"] = move_toward(float(c["speed"]), desired, accel * delta)
		# Steering: turn rate falls with speed, like a real car.
		var turn_rate := clampf(2.1 - float(c["speed"]) * 0.055, 0.85, 2.1)
		var turn := clampf(angle_difference(node.rotation.y, target_yaw),
			-turn_rate * delta, turn_rate * delta)
		node.rotation.y += turn
		_drive_unit(c, delta, turn / maxf(delta, 0.001))
		# Separation so units do not stack inside each other.
		for other in _cars:
			if other == c:
				continue
			var onode := other["node"] as Node3D
			var sep := node.global_position - onode.global_position
			sep.y = 0.0
			if sep.length() > 0.01 and sep.length() < 3.4:
				node.global_position += sep.normalized() \
					* (3.4 - sep.length()) * 0.5 * delta * 4.0
		_handle_contact(c, player_pos, in_vehicle, player_speed, stars)
		_maybe_deploy_crew(c, stars, pd)
		if pd > 230.0:
			c["despawn"] = true

func _drive_unit(c: Dictionary, delta: float, yaw_rate: float) -> void:
	var node := c["node"] as Node3D
	var fwd: Vector3 = -node.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() > 0.001:
		node.global_position += fwd.normalized() * float(c["speed"]) * delta
	node.global_position.y = 0.05
	# Phase 3 WS-B: body roll into steering + pitch under accel so
	# pursuit cars lean like cars, not sliding boxes. Yaw is owned
	# above; roll/pitch ease on the node (origin at ground plane).
	var roll_t := clampf(-yaw_rate * float(c["speed"]) * 0.006, -0.055, 0.055)
	node.rotation.z = lerpf(node.rotation.z, roll_t, clampf(delta * 6.0, 0, 1))
	for spin in c["spins"]:
		(spin as Node3D).rotation.x += float(c["speed"]) / 0.315 * delta # phase3 wheel radius 0.345*0.9116
	var steer := clampf(yaw_rate * 0.22, -0.5, 0.5)
	for s in c["steers"]:
		(s as Node3D).rotation.y = lerpf((s as Node3D).rotation.y, steer,
			clampf(delta * 8.0, 0, 1))

func _handle_contact(c: Dictionary, player_pos: Vector3, in_vehicle: bool,
		player_speed: float, stars: int = 1) -> void:
	var node := c["node"] as Node3D
	var pd := node.global_position.distance_to(player_pos)
	var fwd: Vector3 = -node.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	if not in_vehicle:
		# Phase 5 WS-A fairness: at 1 star units brake for the
		# on-foot player (arrest, not vehicular assault); ramming
		# is a 2-star+ escalation, with cooldown + knockback.
		if pd < 3.2 and stars < 2:
			c["speed"] = minf(float(c["speed"]), 2.0)
			return
		if pd < 2.3 and float(c["speed"]) > 5.0 and float(c["ram_cd"]) <= 0.0:
			c["ram_cd"] = 2.2
			var hero: Node3D = _d.get("hero")
			if "velocity" in hero:
				var v: Vector3 = hero.get("velocity")
				hero.set("velocity", v + fwd * 8.0 + Vector3(0, 2.2, 0))
			_d.call("damage_player", 10.0, "police_ram", node.global_position)
			_d.call("feedback", _t("A police car rammed you!", ""))
		return
	# Slice E: hard separation — lead intercept target is the
	# player himself, so units drove INTO his car (dist 0.8 m,
	# interpenetrating) and bust completed inside his vehicle.
	if pd < 4.6:
		c["speed"] = minf(float(c["speed"]), player_speed + 1.0)
		var away0 := node.global_position - player_pos
		away0.y = 0.0
		if away0.length() > 0.05:
			node.global_position += away0.normalized() * (4.6 - pd)
	if pd >= 4.6 or float(c["speed"]) < 4.0:
		return
	# PIT / ram into the player's vehicle: shove + speed scrub.
	# Phase 5 WS-A: PIT is a 3-star+ tactic (below that units
	# follow/block), on a longer cooldown, and gentler on a
	# motorcycle where a full PIT is a guaranteed crash.
	if int(c["role"]) == ROLE_FLANK and float(c["pit_cd"]) <= 0.0 \
			and player_speed > 5.0 and stars >= 3:
		c["pit_cd"] = 6.5
		pit_hits += 1
		var hs: Node = _d.get("hero_state")
		var veh = hs.get("active_car") if hs != null else null
		var on_bike := false
		if veh == null and hs != null:
			veh = hs.get("bike")
			on_bike = veh != null
		if veh != null and is_instance_valid(veh) and "velocity" in veh:
			var v: Vector3 = veh.get("velocity")
			veh.set("velocity", v * (0.90 if on_bike else 0.80)
				+ fwd * (2.2 if on_bike else 4.5))
		c["speed"] = float(c["speed"]) * 0.72
		_d.call("feedback", _t("Police are forcing a stop!", ""))
		_d.call("_log", "PIT hit on player vehicle")
	else:
		# Ordinary contact: match speed, push the unit out sideways.
		c["speed"] = minf(float(c["speed"]), player_speed + 1.0)
		var away := node.global_position - player_pos
		away.y = 0.0
		if away.length() > 0.05:
			node.global_position += away.normalized() * (4.6 - pd) * 0.6

func _maybe_deploy_crew(c: Dictionary, stars: int, pd: float) -> void:
	var node := c["node"] as Node3D
	if bool(c["crew_deployed"]):
		if pd > 48.0 and float(c["speed"]) > 8.0:
			c["crew_deployed"] = false # crew back aboard, can deploy again
		return
	if float(c["speed"]) > 2.2 or pd > 24.0 or bool(c["disabled"]):
		return
	if officer_count() >= mini(_desired_officers(stars), MAX_OFFICERS):
		return
	# SHOOTFIX WS-C: never deploy into the firing lane — if the car
	# is still transiting the corridor ahead of an aiming player,
	# the crew stays aboard until it reaches its offset stop.
	var player_pos: Vector3 = _d.call("player_pos")
	if bool(_d.call("is_aiming_weapon")) \
			and _in_lane(node.global_position, player_pos):
		return
	c["crew_deployed"] = true
	var side: Vector3 = node.global_transform.basis.x
	side.y = 0.0
	side = side.normalized() if side.length_squared() > 0.01 \
		else Vector3.RIGHT
	# Officer exits on the FAR side of the car from the player, so
	# the car is his cover and he does not step into the lane /
	# camera foreground; he then closes from the cover side.
	var to_player := player_pos - node.global_position
	to_player.y = 0.0
	var far_sign := -1.0 if side.dot(to_player) > 0.0 else 1.0
	var rear: Vector3 = node.global_transform.basis.z
	rear.y = 0.0
	_spawn_officer_at(node.global_position + side * far_sign * 2.2
		+ rear.normalized() * 0.9)
	if stars >= 4 and officer_count() \
			< mini(_desired_officers(stars), MAX_OFFICERS):
		_spawn_officer_at(node.global_position - side * far_sign * 2.2
			+ rear.normalized() * 0.9)

## Phase 5 WS-A officer fire discipline. Below 3 stars officers
## close for arrest (melee/bust). At 3+ stars, against an armed
## player who has fired recently, up to 2 (3 at 4+ stars) officers
## are ranged: MeleeSystem holds them at range / in cover, they
## fire bursts from a magazine, reload behind cover, never fire
## without line-of-sight, and warn once before opening fire.
func _update_officers(delta: float, stars: int, player_pos: Vector3) -> void:
	var recently_fired := Time.get_ticks_msec() \
		- int(_d.get("last_gunshot_msec")) < 8000
	var armed_response := stars >= 3 and bool(_d.call("is_armed")) \
		and recently_fired
	var max_shooters := 3 if stars >= 4 else 2
	var shooters := 0
	var now := Time.get_ticks_msec()
	for o in _officers:
		if not is_instance_valid(o):
			continue
		# PHASE7 U28: release post-hold when hero closes in.
		if (o as Node).has_meta("roadblock_post"):
			var post_d := (o as Node3D).global_position.distance_to(player_pos)
			if post_d < 26.0 and int(o.get("ai_state")) == 0:
				o.set("ai_state", 2) # ATTACK: engage
				o.set("patrol_wait", 0.0)
			elif post_d >= 26.0 and int(o.get("ai_state")) == 2:
				# Hold post (ready idle) until hero closes in.
				o.set("ai_state", 0)
				o.set("patrol_wait", maxf(float(o.get("patrol_wait")), 2.0))
				o.set("patrol_target", (o as Node).get_meta("roadblock_post"))
		# SHOOTFIX WS-C: flag officers standing in the player's aim
		# corridor; MeleeSystem strafes them out of the lane while
		# they close (arrest approach from the side, not down the
		# barrel into the camera).
		if bool(_d.call("is_aiming_weapon")) \
				and int(o.get("ai_state")) == 2 \
				and _in_lane((o as Node3D).global_position, player_pos):
			var lane := _lane_dir()
			var lane_side := Vector3(-lane.z, 0, lane.x)
			var lc := _lane_coords((o as Node3D).global_position,
				player_pos)
			var out_sign := 1.0 if lc.y >= 0.0 else -1.0
			(o as Node).set_meta("lane_avoid", lane_side * out_sign)
		elif (o as Node).has_meta("lane_avoid"):
			(o as Node).remove_meta("lane_avoid")
		var is_ranged := armed_response and int(o.get("ai_state")) == 2 \
			and shooters < max_shooters
		if is_ranged:
			shooters += 1
		(o as Node).set_meta("combat_ranged", is_ranged)
		if not is_ranged:
			continue
		(o as Node).set_meta("combat_flank_sign",
			1.0 if shooters % 2 == 1 else -1.0)
		if not _warned_drop_weapon:
			_warned_drop_weapon = true
			_d.call("feedback", _t("Police: drop the weapon!", ""))
		var node := o as Node3D
		var id: int = o.get_instance_id()
		var g: Dictionary = _gun_state.get(id, {})
		if g.is_empty():
			g = {"mag": 10, "burst": 0, "cd": _rng.randf_range(0.6, 1.3),
				"reload_until": 0}
			_gun_state[id] = g
		if now < int(g["reload_until"]):
			continue
		if int(g["mag"]) <= 0:
			g["mag"] = 10
			g["burst"] = 0
			g["reload_until"] = now + 1500
			g["cd"] = 0.25
			(o as Node).set_meta("combat_reload_until", int(g["reload_until"]))
			officer_reloads += 1
			_d.call("_log", "officer reloading")
			continue
		g["cd"] = float(g["cd"]) - delta
		if float(g["cd"]) > 0.0:
			continue
		var dist := node.global_position.distance_to(player_pos)
		if dist < 4.5 or dist > 38.0 or not bool(_d.call("on_foot")):
			g["cd"] = 0.22
			continue
		if not _los_clear(node.global_position, player_pos):
			g["cd"] = 0.30 # hold fire: cover protects the player
			continue
		var from_pos := node.global_position + Vector3(0, 1.35, 0)
		var target := player_pos + Vector3(0, 1.15, 0)
		var speed: float = _d.call("player_speed")
		var hit_chance := clampf(0.54 - dist * 0.008 - speed * 0.038,
			0.08, 0.48)
		if now < int(node.get_meta("combat_suppressed_until", 0)):
			hit_chance *= 0.45
		if bool(_d.call("is_aiming_weapon")):
			var cam_f: Vector3 = _d.call("camera_forward")
			var to_s := (node.global_position - player_pos).normalized()
			if cam_f.dot(to_s) > 0.92:
				hit_chance *= 0.55
		var hit := _rng.randf() < hit_chance
		var end_pos := target if hit else target + Vector3(
			_rng.randf_range(-1.5, 1.5), _rng.randf_range(-0.4, 0.8),
			_rng.randf_range(-1.5, 1.5))
		var rig: Node = _d.get("rig")
		if rig:
			rig.call("spawn_tracer", from_pos, end_pos)
			rig.call("spawn_impact", end_pos, Vector3.UP)
		_d.call("snd_gunshot", 1)
		# CARFIX WS-C: visible shot reaction on the officer body
		# (play_action existed but nothing ever called it).
		var drv := node.get_node_or_null("OfficerAnimDriver")
		if drv != null and drv.has_method("play_action"):
			drv.call("play_action", "Gun_Shoot")
		officer_shots += 1
		if hit:
			var dmg := lerpf(9.5, 5.5, clampf((dist - 6.0) / 28.0, 0.0, 1.0))
			_d.call("damage_player", dmg * _rng.randf_range(0.8, 1.15),
				"police", node.global_position)
		_d.call("_log", "officer shot hit=%s" % str(hit))
		g["mag"] = int(g["mag"]) - 1
		g["burst"] = int(g["burst"]) + 1
		if int(g["burst"]) >= 2:
			g["burst"] = 0
			g["cd"] = _rng.randf_range(0.85, 1.45)
		else:
			g["cd"] = _rng.randf_range(0.20, 0.28)

func _update_bust_and_escape(delta: float, stars: int, player_pos: Vector3) -> void:
	var crime: Node = _d.get("crime")
	var speed: float = _d.call("player_speed")
	var in_vehicle: bool = _d.call("in_vehicle")
	var nearest := 1.0e9
	var nearest_bust := 1.0e9 # Phase 5 WS-A: arrest-capable unit
	var seen := false
	for c in _cars:
		var cnode := c["node"] as Node3D
		if is_instance_valid(cnode) and float(c["speed"]) < 6.0 \
				and not bool(c["disabled"]):
			nearest_bust = minf(nearest_bust,
				cnode.global_position.distance_to(player_pos))
	for node in active_cars():
		var d := (node as Node3D).global_position.distance_to(player_pos)
		nearest = minf(nearest, d)
		if d < 78.0 and (d < 18.0 or _los_clear(
				(node as Node3D).global_position, player_pos)):
			seen = true
	for o in _officers:
		if not is_instance_valid(o) or int(o.get("ai_state")) == 3:
			continue
		var node2 := o as Node3D
		var d2 := node2.global_position.distance_to(player_pos)
		nearest = minf(nearest, d2)
		nearest_bust = minf(nearest_bust, d2) # officer on foot can arrest
		if d2 < 46.0 and (d2 < 16.0 or _los_clear(node2.global_position,
				player_pos)):
			seen = true
	if heli_active and not _heli.is_empty():
		var hpos := (_heli["node"] as Node3D).global_position
		if hpos.distance_to(player_pos) < 75.0 \
				and _los_clear(hpos + Vector3(0, -24, 0), player_pos):
			seen = true # searchlight holds contact unless under cover
	if seen:
		_last_seen_pos = player_pos
		_unseen_t = 0.0
		for o in _officers:
			if is_instance_valid(o) and int(o.get("ai_state")) == 0:
				o.set("ai_state", 2)
				o.set("speed", 4.45)
	else:
		_unseen_t += delta
		if _unseen_t > 3.0:
			for o in _officers:
				if is_instance_valid(o) and int(o.get("ai_state")) == 2:
					o.set("ai_state", 0) # search around last-seen area
					o.set("speed", 2.6)
					# CARFIX WS-C: search from the sidewalk, not
					# standing mid-road at the last-seen point.
					var search_pos: Vector3 = crime.call(
						"_sidewalk_snap", _last_seen_pos) \
						if crime.has_method("_sidewalk_snap") \
						else _last_seen_pos
					o.set("patrol_target", search_pos)
					o.set("home_pos", search_pos)
	# Bust: caught AND slow, by a unit that has itself slowed to
	# make the arrest (a speeding pass cannot bust you).
	var slow_enough := speed < (1.6 if in_vehicle else 2.4)
	var caught := nearest_bust < (5.2 if in_vehicle else 3.8) # Slice E: flank-alongside (4.5 m) counts as caught when slow
	if caught and slow_enough:
		if not _bust_warned:
			_bust_warned = true
			_d.call("feedback", _t("Police are arresting you — move!", ""))
		bust_progress += delta / 3.5 # Slice E: 2.2 s gave no escape chance once stopped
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
	# Phase 5 WS-A: escape_progress feeds the HUD meter so the
	# player can see hiding is working.
	var needed := 7.0 + 3.0 * float(stars)
	if seen:
		escaping = false
		_escape_t = maxf(0.0, _escape_t - delta * 1.5)
	else:
		escaping = true
		_escape_t += delta
	escape_progress = clampf(_escape_t / needed, 0.0, 1.0)
	if not seen:
		if _escape_t >= needed:
			_escape_t = 0.0
			crime.set("wanted_level", maxi(0, stars - 1))
			if stars - 1 <= 0:
				escapes += 1
				_d.call("feedback", _t("You escaped the police! Wanted cleared", ""))
				_d.call("snd_stinger", "escape")
				_stand_down()
			else:
				_d.call("feedback", _t("Wanted level dropping... stay hidden (%d)", "... (%d)") % (stars - 1))
			_d.call("_log", "escape decay stars %d -> %d" % [stars, stars - 1])
