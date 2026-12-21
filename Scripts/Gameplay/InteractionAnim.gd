extends Node3D
## WS-C animation overhaul: INTERACTIONS layer.
##
## Vehicle enter/exit presentation, door reach/sit/stand and the
## driver pull-out already live in HeroStateController (WS-A/B,
## read-only this round) and are genuinely sequenced: walk-around
## routing from front/back/passenger side, door swing synced to the
## reach, seated blend, mirrored exit. What was missing around that
## core, and what this layer adds at process_priority 70 (after
## AnimationPlayer/graph 0, director 50, melee 55, weapon rig 60):
##  - ENTERING/EXITING: head/neck only (look at handle, scan
##    traffic). natural2 WS-E removed the left-arm SkeletonIK door
##    brace (targeted the door at ground height, fought WS-B's
##    frame-brace hand IK) and the spine/right-arm offsets that
##    shifted WS-B's handle grip.
##  - ON_CAR: head glance into turns only. natural2 WS-E removed
##    the arm/forearm/spine driving offsets that were added on top
##    of WS-B's wheel-grip IK (hands sat 0.08-0.11 m off the rim
##    at full lock); WS-B owns hands-on-wheel now.
##  - MOUNTING (bike/scooter/boat): brace arm + look at the machine.
##  - Building doors: a door-push gesture when the hero comes through
##    an interior door (teleport-service transition), talk/trade
##    gestures when a conversation starts (director talks counter).
##  - Traffic drivers: far baked figures lean/bob with the car's real
##    yaw-rate/accel (TrafficDriver.driver_life_pose); near real
##    bodies glance into turns with head/shoulders. Ejected drivers
##    step back with low balance arms while stumbling (natural2
##    WS-E; the old sin(_t*13) both-arms flail is gone).
##  - Public play_gesture()/play_sit()/play_stand() for bench/chair
##    and shop-counter callers. NOTE plainly: benches in the city are
##    baked geometry with no sit prompt owner (touch HUD is another
##    workstream), so no bench sit is wired to a button this round;
##    the sit/stand pose blend itself is here and used via API.
##
## No IK chains live here any more: WS-B's analytic hand IK owns
## door handle / frame brace / wheel grips, and any arm or spine
## offset from this layer (priority 70, after it) pulls hands off
## their contacts. This layer adds head life and gestures only.

const _DriverBuilder: GDScript = preload("res://Scripts/CityV4/TrafficDriver.gd")

# HeroStateController.HeroState values (read-only mirror).
const ST_ON_FOOT := 0
const ST_ON_BIKE := 1
const ST_ON_CAR := 2
const ST_ENTERING := 3
const ST_EXITING := 4
const ST_ON_SCOOTER := 5
const ST_ON_BOAT := 6
const ST_MOUNTING := 7

var _dir: Node = null
var _hero: Node3D = null
var _skel: Skeleton3D = null
var _bone_idx: Dictionary = {}
var _state: int = ST_ON_FOOT
var _state_t: float = 0.0
var _prev_hero_pos := Vector3.ZERO
var _gesture: String = ""
var _gesture_t: float = 0.0
var _gesture_dur: float = 1.0
var _last_talks: int = 0
var _driver_scan_t: float = 0.0
var _car_track: Dictionary = {} # id -> {yaw, speed, base_y}
var _t: float = 0.0

# Telemetry for verification.
var enter_count: int = 0
var exit_count: int = 0
var last_approach: String = "" # front/back/driver_side/passenger_side
var door_pushes: int = 0
var talk_gestures: int = 0
var drivers_animated: int = 0
var ik_peak_influence: float = 0.0 # deprecated WS-E: door IK removed, kept for telemetry compat

func setup(director: Node) -> void:
	_dir = director
	_hero = director.get("hero")
	_skel = director.get("_skeleton")
	process_priority = 70
	if _hero != null and is_instance_valid(_hero):
		_prev_hero_pos = _hero.global_position
	if _skel != null:
		for b in ["Hips", "Spine", "Spine1", "Spine2", "Neck", "Head",
				"LeftArm", "RightArm", "LeftForeArm", "RightForeArm",
				"LeftUpLeg", "RightUpLeg", "LeftLeg", "RightLeg"]:
			var idx := _skel.find_bone(b)
			if idx >= 0:
				_bone_idx[b] = idx
	if _dir != null and "talks" in _dir:
		_last_talks = int(_dir.get("talks"))

# ------------------------------------------------------------ public API
## kind: talk | wave | trade | door_push | sit | stand
var _gesture_seq: int = 0
func play_gesture(kind: String, dur: float = 1.3) -> void:
	_gesture = kind
	_gesture_t = 0.0
	_gesture_dur = maxf(dur, 0.2)
	# WS-D real gesture clips (upper body) over the procedural pose:
	# talk alternates Gesture_Yes/No, wave is the mocap wave, trade a
	# handshake, door push the trunk/door reach clip.
	_gesture_seq += 1
	if _hero != null and _hero.has_method("anim_oneshot_upper"):
		match kind:
			"talk":
				_hero.call("anim_oneshot_upper",
						"wsd/Gesture_Yes" if _gesture_seq % 2 == 0
						else "wsd/Gesture_No", 1.8)
			"wave":
				_hero.call("anim_oneshot_upper", "wsd/Wave_Mocap", 1.4)
			"trade":
				_hero.call("anim_oneshot_upper", "wsd/ShakeHands", 1.5)
			"door_push":
				_hero.call("anim_oneshot_upper", "wsd/Open_Trunk", 1.6)
	if kind == "door_push":
		door_pushes += 1
	elif kind in ["talk", "trade", "wave"]:
		talk_gestures += 1

func play_sit(dur: float = 0.9) -> void:
	play_gesture("sit", dur)

func play_stand(dur: float = 0.9) -> void:
	play_gesture("stand", dur)

# ------------------------------------------------------------------ frame
func _process(delta: float) -> void:
	if _dir == null or _hero == null or not is_instance_valid(_hero):
		return
	_t += delta
	var hero_state: Node = _dir.get("hero_state")
	var st := int(hero_state.get("state")) if hero_state != null else ST_ON_FOOT
	if st != _state:
		_on_state_changed(_state, st, hero_state)
		_state = st
		_state_t = 0.0
	_state_t += delta
	_watch_talk_and_doors(delta, st)
	match st:
		ST_ENTERING:
			_pose_entering(hero_state)
		ST_EXITING:
			_pose_exiting(hero_state)
		ST_ON_CAR:
			_pose_driving(hero_state, delta)
		ST_MOUNTING, ST_ON_BIKE, ST_ON_SCOOTER, ST_ON_BOAT:
			_pose_mounting()
	if _gesture != "":
		_gesture_t += delta
		_pose_gesture()
		if _gesture_t >= _gesture_dur:
			_gesture = ""
	_driver_scan_t -= delta
	if _driver_scan_t <= 0.0:
		_driver_scan_t = 0.12
		_animate_drivers(hero_state)
	_animate_ejected_drivers()
	_prev_hero_pos = _hero.global_position

func _on_state_changed(from_st: int, to_st: int, hero_state: Node) -> void:
	if to_st == ST_ENTERING:
		enter_count += 1
		last_approach = _classify_approach(hero_state)
	elif from_st == ST_ON_CAR and to_st == ST_EXITING:
		exit_count += 1

## Which side of the car the player approached from (entry routing in
## HeroStateController walks him around; this records the approach so
## verification can prove all four approaches were exercised).
func _classify_approach(hero_state: Node) -> String:
	var car = hero_state.get("_hijack_car") if hero_state != null else null
	if car == null or not is_instance_valid(car):
		return "unknown"
	var local: Vector3 = (car as Node3D).global_transform.affine_inverse() \
		* _hero.global_position
	if absf(local.z) > absf(local.x) * 1.6:
		return "front" if local.z < 0.0 else "back"
	return "driver_side" if local.x < 0.0 else "passenger_side"

func _watch_talk_and_doors(_delta: float, st: int) -> void:
	if "talks" in _dir:
		var talks := int(_dir.get("talks"))
		if talks > _last_talks:
			play_gesture("talk", 1.5)
		_last_talks = talks
	# Building-door transition: interior doors move the hero through
	# TeleportService in one step. A >7 m single-frame jump on foot
	# (alive, not a vehicle sequence) is coming through a door --
	# push it open with the right hand and step through.
	if st == ST_ON_FOOT and _state_t > 0.5:
		var jump := _hero.global_position.distance_to(_prev_hero_pos)
		if jump > 7.0:
			var crime: Node = _dir.get("crime")
			var hp := float(crime.get("player_hp")) if crime != null else 100.0
			if hp > 20.0:
				play_gesture("door_push", 0.85)

# ------------------------------------------------------------------ poses
func _offset(bone: String, euler: Vector3, w: float = 1.0) -> void:
	if _skel == null or w <= 0.001:
		return
	var idx: int = _bone_idx.get(bone, -1)
	if idx < 0:
		return
	_skel.set_bone_pose_rotation(idx,
		_skel.get_bone_pose_rotation(idx) * Quaternion.from_euler(euler * w))

func _pose_entering(_hero_state: Node) -> void:
	# Head/neck only: look at the handle, then into the cabin.
	# WS-B owns arms/spine (handle grip, frame brace, seat pivot);
	# the old left-arm door IK + spine/right-arm offsets fought it.
	var look := sin(clampf(_state_t / 1.6, 0.0, 1.0) * PI)
	_offset("Head", Vector3(0.16 * look, -0.38 * look, 0.0))
	_offset("Neck", Vector3(0.08 * look, -0.18 * look, 0.0))

func _pose_exiting(_hero_state: Node) -> void:
	# Head/neck only: stand out and scan traffic both ways.
	# WS-B owns arms/spine (frame brace, door push-shut grip).
	var brace := sin(clampf(_state_t / 0.62, 0.0, 1.0) * PI)
	var scan := sin(_state_t * 3.6) * 0.36 * brace
	_offset("Head", Vector3(0.05 * brace, scan, 0.0))
	_offset("Neck", Vector3(0.0, scan * 0.5, 0.0))

func _pose_driving(hero_state: Node, _delta: float) -> void:
	# Head only: glance into the turn, mirror glance at a stop.
	# natural2 WS-E: arm/forearm/spine steering offsets removed --
	# they stacked on WS-B's wheel-grip IK and pulled both hands
	# off the rim (0.08-0.11 m at full lock). WS-B rotates the
	# grips with the wheel; the head sells the turn.
	var car = hero_state.get("active_car") if hero_state != null else null
	if car == null or not is_instance_valid(car):
		return
	var steer := 0.0
	if "_steer_smooth" in car:
		steer = clampf(float(car.get("_steer_smooth")), -1.0, 1.0)
	elif "touch_steer" in car:
		steer = clampf(float(car.get("touch_steer")), -1.0, 1.0)
	var speed := absf(float(car.get("current_speed"))) if "current_speed" in car else 0.0
	var glance: Vector2 = _DriverBuilder.driver_glance(steer * clampf(speed / 9.0, 0.0, 1.0), false)
	_offset("Head", Vector3(0.0, glance.x, 0.0))
	_offset("Neck", Vector3(0.0, glance.x * 0.45, 0.0))
	if speed < 0.4:
		_offset("Head", Vector3(0.0, sin(_t * 0.45) * 0.14, 0.0))

func _pose_mounting() -> void:
	var brace := sin(clampf(_state_t / 0.8, 0.0, 1.0) * PI) if _state == ST_MOUNTING else 0.25
	_offset("LeftArm", Vector3(0.45 * brace, 0.0, 0.20 * brace))
	_offset("Head", Vector3(0.18 * brace, -0.15 * brace, 0.0))
	_offset("Spine1", Vector3(0.12 * brace, 0.0, 0.0))

func _pose_gesture() -> void:
	var k := clampf(_gesture_t / _gesture_dur, 0.0, 1.0)
	var env := sin(k * PI)
	match _gesture:
		"talk", "trade":
			# Open-hand talking: right hand rises and beats time,
			# head nods, slight bow toward the other person.
			var beat := sin(_gesture_t * 7.0) * 0.16 * env
			_offset("RightArm", Vector3(0.75 * env + beat, 0.0, -0.30 * env))
			_offset("RightForeArm", Vector3(0.55 * env - beat, 0.0, 0.0))
			_offset("LeftArm", Vector3(0.35 * env, 0.0, 0.22 * env))
			_offset("Head", Vector3(0.14 * env + sin(_gesture_t * 5.0) * 0.05 * env, 0.0, 0.0))
			_offset("Spine1", Vector3(0.10 * env, 0.0, 0.0))
		"wave":
			_offset("RightArm", Vector3(2.35 * env, 0.0, -0.35 * env))
			_offset("RightForeArm", Vector3(sin(_gesture_t * 10.0) * 0.45 * env, 0.0, 0.0))
			_offset("Head", Vector3(-0.08 * env, 0.10 * env, 0.0))
		"door_push":
			# Palm on the door, push through, step after it.
			var push := sin(clampf(k / 0.7, 0.0, 1.0) * PI * 0.5)
			_offset("RightArm", Vector3(1.05 * push * env + 0.4 * env, 0.0, -0.08 * env))
			_offset("RightForeArm", Vector3(0.25 * env - 0.35 * push * env, 0.0, 0.0))
			_offset("Spine1", Vector3(0.18 * env, -0.14 * env, 0.0))
			_offset("Head", Vector3(0.06 * env, -0.12 * env, 0.0))
			_offset("LeftArm", Vector3(-0.25 * env, 0.0, 0.18 * env))
		"sit", "stand":
			# Sit/stand blend: hips fold, knees bend, arms brace on
			# thighs/armrests, torso pitches then settles upright.
			var fold := env if _gesture == "sit" else (1.0 - k)
			if _gesture == "stand":
				fold = sin(k * PI)
			_offset("LeftUpLeg", Vector3(1.25 * fold, 0.0, 0.05 * fold))
			_offset("RightUpLeg", Vector3(1.25 * fold, 0.0, -0.05 * fold))
			_offset("LeftLeg", Vector3(-1.30 * fold, 0.0, 0.0))
			_offset("RightLeg", Vector3(-1.30 * fold, 0.0, 0.0))
			_offset("Spine", Vector3(0.34 * fold, 0.0, 0.0))
			_offset("Head", Vector3(-0.20 * fold, 0.0, 0.0))
			_offset("LeftArm", Vector3(0.55 * fold, 0.0, 0.25 * fold))
			_offset("RightArm", Vector3(0.55 * fold, 0.0, -0.25 * fold))

# ---------------------------------------------------------------- drivers
func _animate_drivers(hero_state: Node) -> void:
	if hero_state == null:
		return
	var mgr: Node = hero_state.get("traffic_mgr")
	if mgr == null or not ("_pool" in mgr):
		return
	var pool: Array = mgr.get("_pool")
	var animated := 0
	for car in pool:
		if car == null or not is_instance_valid(car):
			continue
		if not ("has_npc_driver" in car) or not bool(car.get("has_npc_driver")):
			continue
		if bool(car.get("is_player_controlled")):
			continue
		var dist := (car as Node3D).global_position.distance_to(_hero.global_position)
		if dist > 48.0:
			continue
		if "_pullout_t" in car and float(car.get("_pullout_t")) >= 0.0:
			continue # pull-out presentation owns the figure
		var id := (car as Object).get_instance_id()
		var yaw := (car as Node3D).rotation.y
		var speed := float(car.get("current_speed")) if "current_speed" in car else 0.0
		var tr: Dictionary = _car_track.get(id, {"yaw": yaw, "speed": speed, "base_y": 0.0, "init": false})
		var yaw_rate := angle_difference(float(tr["yaw"]), yaw) / 0.12
		var accel := (speed - float(tr["speed"])) / 0.12
		tr["yaw"] = yaw
		tr["speed"] = speed
		var pose: Vector3 = _DriverBuilder.driver_life_pose(
			yaw_rate, accel, absf(speed), float(id % 17), _t)
		var real_driver = car.get("_real_driver") if "_real_driver" in car else null
		if real_driver != null and is_instance_valid(real_driver) \
				and (real_driver as Node3D).visible:
			# Near body: head/shoulders glance into the turn.
			var skels := (real_driver as Node).find_children("*", "Skeleton3D", true, false)
			if not skels.is_empty():
				var sk := skels[0] as Skeleton3D
				var blocked := absf(speed) < 0.4 and bool(car.get("_cached_must_yield")) \
					if "_cached_must_yield" in car else false
				var glance: Vector2 = _DriverBuilder.driver_glance(yaw_rate, blocked)
				_offset_skel(sk, "Head", Vector3(0.0, glance.x, pose.z * 0.5))
				_offset_skel(sk, "Spine1", Vector3(pose.x, glance.y, pose.z))
				animated += 1
		else:
			var fig = car.get("_driver_node") if "_driver_node" in car else null
			if fig != null and is_instance_valid(fig) and (fig as Node3D).visible:
				var node := fig as Node3D
				if not bool(tr["init"]) or absf(node.position.y - float(tr["base_y"])) > 0.6:
					tr["base_y"] = node.position.y
					tr["init"] = true
				node.rotation.x = pose.x
				node.rotation.z = pose.z
				node.position.y = float(tr["base_y"]) + pose.y
				animated += 1
		_car_track[id] = tr
	drivers_animated = animated

func _offset_skel(sk: Skeleton3D, bone: String, euler: Vector3) -> void:
	var idx := sk.find_bone(bone)
	if idx < 0:
		return
	sk.set_bone_pose_rotation(idx,
		sk.get_bone_pose_rotation(idx) * Quaternion.from_euler(euler))

## Pulled-out driver (natural2 WS-E): low balance arms during the
## step-back stumble owned by CrimePoliceWeaponSystem. Arms stay
## low and slightly out, palms-down ready, one side a touch higher
## (asymmetry by outfit variant), elbows soft, spine leaning back
## a few degrees, head up watching the hero. Single smooth
## envelope over the stumble window -- the old sin(_t*13)*0.55
## both-arms-up flail is deleted; nothing oscillates.
func _animate_ejected_drivers() -> void:
	var crime: Node = _dir.get("crime")
	if crime == null or not ("_npcs" in crime):
		return
	for npc in crime.get("_npcs"):
		if npc == null or not is_instance_valid(npc):
			continue
		if not bool(npc.get("is_ejected_driver")):
			continue
		var t_left := float(npc.get("stumble_t"))
		if t_left <= 0.0:
			continue
		var sk: Skeleton3D = npc.get("skeleton")
		if sk == null or not is_instance_valid(sk):
			continue
		var total := maxf(float(npc.get("stumble_total")), 0.01) \
			if "stumble_total" in npc else 1.05
		var k := clampf(1.0 - t_left / total, 0.0, 1.0)
		# Rise as he is released, hold through the catch step,
		# settle back to a natural guard as he recovers.
		var env := smoothstep(0.0, 0.20, k) * (1.0 - smoothstep(0.66, 1.0, k))
		if env <= 0.001:
			continue
		var asym := 1.0 if int(npc.get("body_variant")) % 2 == 0 else -1.0
		# Mostly lateral (abduction), barely forward: hands stay
		# below shoulder height, out to the sides like a tightrope
		# correction, not raised in front.
		# Slight negative pitch counters the backpedal clip's arm
		# swing so hands stay clearly below shoulder height
		# (strip-measured: pure abduction rode up to horizontal).
		_offset_skel(sk, "LeftArm", Vector3(
			(-0.30 + 0.05 * asym) * env, 0.0, 0.30 * env))
		_offset_skel(sk, "RightArm", Vector3(
			(-0.34 - 0.05 * asym) * env, 0.0, -0.27 * env))
		_offset_skel(sk, "LeftForeArm", Vector3(0.10 * env, 0.0, 0.0))
		_offset_skel(sk, "RightForeArm", Vector3(0.08 * env, 0.0, 0.0))
		_offset_skel(sk, "Spine1", Vector3(-0.10 * env, 0.0, 0.05 * asym * env))
		_offset_skel(sk, "Head", Vector3(0.08 * env, 0.06 * asym * env, 0.0))
