class_name PedestrianController
extends Node3D

## Pooled street pedestrian agent for CityGen v2.
## FIX WS-A: was a procedural box figure (box torso/legs/arms,
## sphere head) whose limbs swung around their centres while the
## body snapped instantly to each new heading at constant speed --
## Ashraf: "people move like chess pieces". Now every pool slot is
## a real rigged body (CharacterBodies: male + female Emma/Laura)
## driven by the shared CharacterAnimGraph BlendSpace, so the walk
## cycle is a real clip foot-synced to ground speed, and movement
## is steering-based: acceleration/deceleration, rate-limited
## turning with speed easing into corners, lean into turns.

enum State {
	IDLE,
	WALK,
	WAIT_CROSSING,
	AVOID_VEHICLE,
	TALK_SOCIAL,
	RUN,
	DUCK, # WS-B gunfire crouch
	STUMBLE # WS-B bumped reaction
}

const _Bodies := preload("res://Scripts/Animation/CharacterBodies.gd")
const _Life := preload("res://Scripts/CityV2/NpcLifeSystem.gd")

var ped_id: int = 0
var is_active: bool = false
var state: int = State.IDLE
var walk_speed: float = 1.45
var target_pos: Vector3 = Vector3.ZERO
var move_dir: Vector3 = Vector3.FORWARD
var _state_timer: float = 0.0
var _is_crossing: bool = false

# Real body + animation graph (built once per pool slot).
var body_kind: String = ""
var _body: Node3D = null
var _graph = null # CharacterAnimGraph
var _vel := Vector3.ZERO # current steering velocity (m/s)
var _yaw: float = 0.0
var _yaw_rate: float = 0.0
var _lean: float = 0.0
var _phase_seed: float = 0.0
var style_hash: int = 0
var talk_events: int = 0
# WS-B gait profile + separation/reaction state (NpcLifeSystem).
var stride_k: float = 1.0
var arm_amp_k: float = 1.0
var posture_lean: float = 0.0
var sway_k: float = 1.0
var turn_k: float = 1.0
var personal_space: float = 0.95
var idle_kind: int = 0
var gait_style: String = "standard" # WS-D variety style
var avoid_vec: Vector3 = Vector3.ZERO
var bump_cd: float = 0.0
var look_target: Vector3 = Vector3.ZERO
var look_weight: float = 0.0
var _spawn_serial: int = 0
var _duck_k: float = 0.0

# Telemetry for automated verification
var distance_walked: float = 0.0
var intersection_turns: int = 0
var vehicle_avoids: int = 0
var wait_events: int = 0

## Build the real body for this pool slot (called once by the pool
## at boot, while the loading screen is up). kind rotates through
## male/female bodies; palette = [top, bottom, skin_mul, hair].
func setup_body(kind: String, palette: Array, height_scale: float) -> void:
	if _body != null:
		return
	body_kind = kind
	set_meta("body_kind", kind)
	_phase_seed = float((ped_id * 37) % 100) / 100.0
	# PROF9 WS-D: every pool slot is now a Rocketbox MIT realistic
	# person (photographic clothes, own walk/idle/talk clips) —
	# the remaining MakeHuman half (chr_c04/laura/chr_m02/laura)
	# replaced by Male/Female_Adult_03/04, so the street crowd
	# is 8 distinct authored outfits, no flat-colour dresser.
	# Slot gender is preserved (pool census/spec lookups use
	# body_kind, which stays the original kind). Palette dress()
	# is a no-op on authored Rocketbox bodies by design.
	var build_kind := kind
	# PROF19 MIXAMO: ready-made Mixamo people on the Ara rig.
	# Clean-pro Phase 2: Joe/Sophie/Pete/James join the street
	# rotation (14 slots, interleaved so neighbours never twin;
	# Sophie is the female Mixamo slot beside Louise).
	match ped_id % 14:
		0:
			build_kind = "rb_male"
		1:
			build_kind = "mix_sophie"
		2:
			build_kind = "rb_male3"
		3:
			build_kind = "mix_joe"
		4:
			build_kind = "rb_male2"
		5:
			build_kind = "rb_female2"
		6:
			build_kind = "mix_pete"
		7:
			build_kind = "rb_female4"
		8:
			build_kind = "mix_louise"
		9:
			build_kind = "mix_james"
		10:
			build_kind = "rb_female"
		11:
			build_kind = "rb_male4"
		12:
			build_kind = "rb_female3"
		13:
			build_kind = "mix_boss"
	var built: Dictionary = _Bodies.build(build_kind, self, 0.80)
	if built.is_empty():
		return
	_body = built["node"]
	add_child(_body)
	_graph = built["graph"]
	_Bodies.dress(_body, palette[0], palette[1], palette[2], palette[3])
	if height_scale != 1.0:
		_body.scale *= height_scale
	for n in _body.find_children("*", "MeshInstance3D", true, false):
		# PROF9 WS-D distant people: peds spawn up to 95 m away
		# (PedestrianManager SPAWN_MAX_DIST) but culled at 75 m,
		# so they popped in as small dark figures. Rocketbox
		# bodies are 2-3 surfaces, so keep them visible to
		# 115 m with a 30 m self-fade instead of a hard pop.
		var mi := n as MeshInstance3D
		mi.visibility_range_end = 115.0
		mi.visibility_range_end_margin = 30.0
		mi.visibility_range_fade_mode = \
			GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		# PROF7 WS-C: cast_shadow left as CharacterBodies.build set
		# it (on at Medium/High) so peds ground like the hero.
	if _graph:
		_graph.set_active(false)

var _base_albedo: Dictionary = {} # PROF15 WS-D surface -> albedo

## Outfit re-tint on acquire (district shirt colour etc.).
func apply_appearance(top: Color, bottom: Color, skin: Color,
		hair: Color, p_hash: int) -> void:
	style_hash = p_hash
	if _body:
		_Bodies.dress(_body, top, bottom, skin, hair)
		# PROF19: Mixamo authored photo textures keep true colour;
		# the cloth tint would paint faces (no head/skin mat keys).
		if not str(_body.get_meta("authored_body", "")).begins_with("mix_"):
			_spawn_tint(top, skin, p_hash)

## PROF15 WS-D: Rocketbox bodies are authored, so dress() above
## is a no-op and every pool recycle showed the identical 8
## outfits (clone crowd, prof14 right-side purple suit read).
## Apply a subtle per-spawn multiply tint instead: cloth tint
## derived from the district top colour but heavily desaturated
## with blue capped (no blue/purple mannequins), skin tone
## rotated per spawn. Base albedos are captured once per slot
## so recycles never compound the tint.
func _spawn_tint(top: Color, skin: Color, p_hash: int) -> void:
	var lum := 0.299 * top.r + 0.587 * top.g + 0.114 * top.b
	var tint := top.lerp(Color(lum, lum, lum), 0.68)
	var mx := maxf(tint.r, maxf(tint.g, tint.b))
	if mx > 0.01:
		tint = tint * (1.04 / mx)
	tint.b = minf(tint.b, tint.r + 0.10) # cap blue dominance
	tint = tint.lerp(Color.WHITE, 0.35)
	var skin_muls := [Color(1.0, 1.0, 1.0), Color(0.93, 0.84, 0.74),
		Color(0.82, 0.67, 0.55), Color(1.03, 0.98, 0.93)]
	var skin_mul: Color = skin_muls[absi(p_hash) % skin_muls.size()] \
		* Color(minf(skin.r, 1.05), minf(skin.g, 1.02),
			minf(skin.b, 1.0)).lerp(Color.WHITE, 0.6)
	for n in _body.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		for surf in range(mi.mesh.get_surface_count()):
			var base := mi.get_surface_override_material(surf)
			if base == null:
				base = mi.mesh.surface_get_material(surf)
			if not (base is StandardMaterial3D):
				continue
			var mname := base.resource_name.to_lower()
			var skip := false
			for k in ["opacity", "eye", "eyebrow", "eyelash",
					"teeth", "tongue", "hair"]:
				if k in mname:
					skip = true
			if skip:
				continue
			var dup := base as StandardMaterial3D
			if mi.get_surface_override_material(surf) == null:
				dup = dup.duplicate() as StandardMaterial3D
				mi.set_surface_override_material(surf, dup)
			var key := "%d_%d" % [mi.get_instance_id(), surf]
			if not _base_albedo.has(key):
				_base_albedo[key] = dup.albedo_color
			var orig: Color = _base_albedo[key]
			# Rocketbox surfaces are body/head photo maps; the
			# head map carries the face, so it takes the skin
			# multiplier, the body map the cloth tint.
			if "head" in mname or "skin" in mname:
				dup.albedo_color = orig * skin_mul
			else:
				dup.albedo_color = orig * tint
			if dup.emission_enabled:
				dup.emission = dup.albedo_color

func apply_shirt_material(shirt_mat: Material) -> void:
	if shirt_mat is StandardMaterial3D and _body:
		apply_appearance((shirt_mat as StandardMaterial3D).albedo_color,
				Color(0.18, 0.20, 0.26), Color.WHITE, Color(0.16, 0.12, 0.09),
				style_hash)

func activate(spawn_pos: Vector3, p_target: Vector3, p_speed: float) -> void:
	_spawn_serial += 1
	var gait: Dictionary = _Life.gait_profile(ped_id * 131 + _spawn_serial * 17)
	stride_k = float(gait["stride_k"]); arm_amp_k = float(gait["arm_amp"])
	posture_lean = float(gait["posture_lean"]); sway_k = float(gait["sway"])
	turn_k = float(gait["turn_k"]); personal_space = float(gait["space"])
	idle_kind = int(gait["idle_kind"]); _phase_seed = float(gait["phase"])
	avoid_vec = Vector3.ZERO; bump_cd = 0.0; _duck_k = 0.0
	is_active = true
	visible = true
	global_position = spawn_pos
	target_pos = p_target
	# WS-D gait variety per spawn (female mocap, hurry/casual/sad/
	# slow/limp...) with ground speed matched to the gait.
	var vv: Dictionary = _Bodies.apply_variety(_graph,
			ped_id * 131 + _spawn_serial * 17,
			str(_Bodies.spec(body_kind).get("gender", "male")))
	gait_style = str(vv["style"])
	# PROF15 WS-D: individual pace per spawn (0.90..1.10) on top
	# of the gait multiplier; locomotion graph reads actual
	# velocity, so foot-sync is preserved.
	walk_speed = p_speed * float(vv["speed_mul"]) \
		* (0.90 + 0.05 * float((ped_id + _spawn_serial) % 5))
	_is_crossing = false
	state = State.WALK
	_state_timer = 0.0
	var diff := target_pos - global_position
	diff.y = 0.0
	if diff.length_squared() > 0.001:
		move_dir = diff.normalized()
	# Spawn already walking at speed, facing travel (spawn is
	# 12 m+ from the player, never seen popping in).
	_yaw = atan2(-move_dir.x, -move_dir.z)
	rotation.y = _yaw
	_vel = move_dir * walk_speed
	_yaw_rate = 0.0
	_lean = 0.0
	if _graph:
		# READY-ANIM: every ped walks at the ready clip's own
		# cadence; no tempo/stride code distortion on top.
		_graph.speed_k = 0.80
		_graph.set_active(true)
		_graph.set_action_loop("", 0.0)
		_graph.reset_state(Vector2(0.0, walk_speed))
		# Desync walk phase per ped so the crowd never marches
		# in lockstep.
		if _graph.tree:
			_graph.tree.advance(_phase_seed * 1.33)

func deactivate() -> void:
	is_active = false
	visible = false
	state = State.IDLE
	_vel = Vector3.ZERO
	if _graph:
		_graph.set_active(false)
	position = Vector3(0.0, -50.0, 0.0)

## Animation LOD from the manager: far peds advance their graph
## time-sliced instead of every physics tick.
func set_anim_lod(manual: bool) -> void:
	if _graph:
		_graph.set_manual_lod(manual)

func advance_anim(delta: float) -> void:
	if _graph and is_active:
		_graph.advance_lod(delta)

func current_speed() -> float:
	return Vector2(_vel.x, _vel.z).length()

## Called every frame: steering movement + graph locomotion.
func step_movement(delta: float) -> void:
	if not is_active:
		return
	if delta <= 0.0:
		return

	bump_cd = maxf(0.0, bump_cd - delta)
	_duck_k = move_toward(_duck_k, 1.0 if state == State.DUCK else 0.0, 5.0 * delta)
	if state == State.IDLE or state == State.WAIT_CROSSING or state == State.DUCK or state == State.STUMBLE:
		# Personal-space shuffle while standing (yield, don't clip).
		var shuffle := avoid_vec * 0.55 if state == State.IDLE else Vector3.ZERO
		_vel = _vel.move_toward(shuffle, 5.0 * delta)
		_apply_motion(delta, 0.0)
		_drive_graph(current_speed(), false)
		return
	if state == State.TALK_SOCIAL:
		_vel = _vel.move_toward(Vector3.ZERO, 3.2 * delta)
		_apply_motion(delta, 0.0)
		_drive_graph(0.0, true)
		return

	var speed_mul := 1.85 if state == State.AVOID_VEHICLE \
			else (1.55 if state == State.RUN else 1.0)
	var to_target := target_pos - global_position
	to_target.y = 0.0
	var dist := to_target.length()
	if dist <= 0.05:
		_vel = _vel.move_toward(Vector3.ZERO, 3.2 * delta)
		_apply_motion(delta, 0.0)
		_drive_graph(current_speed(), false)
		return

	var desired_dir := to_target / dist
	# Ease speed into sharp turns instead of pivoting at full
	# pace (the chess-piece corner snap): a 90-degree corner is
	# taken at ~62% speed, a reversal at ~45%, then accelerates
	# back out. Waypoint approach keeps a floor so peds do not
	# stop-start at every segment end.
	var heading := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	var turn_cos := clampf(heading.dot(desired_dir), -1.0, 1.0)
	var turn_k := lerpf(0.45, 1.0, smoothstep(-1.0, 0.35, turn_cos))
	var desired_speed := walk_speed * speed_mul * turn_k
	var desired_vel := desired_dir * desired_speed + avoid_vec
	# Steering acceleration: velocity chases the desired vector,
	# so direction changes arc over ~0.4 s instead of snapping.
	var accel := 4.2 if state == State.AVOID_VEHICLE else 2.6
	_vel = _vel.move_toward(desired_vel, accel * delta)
	move_dir = desired_dir
	_apply_motion(delta, desired_speed)
	_drive_graph(current_speed(), false)

## PROFESSIONAL WS-A camera-lane avoidance (ambient peds): a ped
## crossing the camera->hero corridor within 8 m of the camera is
## eased sideways off the centre line instead of filling the
## foreground with his back. Same corridor idea as the crime
## NPCs (CrimePoliceWeaponSystem._avoid_camera_lane); capped
## push, no teleport, walk cycle/facing untouched.
func _avoid_camera_lane(delta: float) -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return
	var a := cam.global_position
	a.y = 0.0
	var p := global_position
	p.y = 0.0
	if p.distance_squared_to(a) > 64.0:
		return
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.01:
		return
	var b := a + fwd.normalized() * 8.0
	var ab := b - a
	var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	if t < 0.05 or t > 0.95:
		return
	var off := p - (a + ab * t)
	var d := off.length()
	if d >= 0.95:
		return
	var side := off / d if d > 0.05 else Vector3(-ab.z, 0.0, ab.x).normalized() \
		* (1.0 if ped_id % 2 == 0 else -1.0)
	global_position += side * minf((0.95 - d) * 2.4, 1.8) * delta

func _apply_motion(delta: float, _desired_speed: float) -> void:
	var step := _vel * delta
	global_position += step
	_avoid_camera_lane(delta)
	global_position.y = PedestrianNavigation.SIDEWALK_Y
	distance_walked += Vector2(step.x, step.z).length()
	# Facing follows velocity with a capped turn rate (walkers
	# turn at ~140 deg/s max, easing as they align).
	var spd := current_speed()
	if spd > 0.12:
		var target_yaw := atan2(-_vel.x, -_vel.z)
		var diff := angle_difference(_yaw, target_yaw)
		var max_rate := lerpf(2.6, 1.7, clampf(spd / 2.6, 0.0, 1.0)) * turn_k
		var want_rate := clampf(diff * 6.0, -max_rate, max_rate)
		_yaw_rate = move_toward(_yaw_rate, want_rate, 14.0 * delta)
		var dyaw := _yaw_rate * delta
		if absf(dyaw) > absf(diff):
			dyaw = diff
			_yaw_rate = 0.0
		_yaw = wrapf(_yaw + dyaw, -PI, PI)
	else:
		_yaw_rate = move_toward(_yaw_rate, 0.0, 14.0 * delta)
	rotation.y = _yaw
	# Lean into the turn + slight forward lean at speed, on the
	# body node so the graph pose stays clean.
	var want_lean := clampf(-_yaw_rate * spd * 0.055, -0.14, 0.14)
	_lean = lerpf(_lean, want_lean, clampf(6.0 * delta, 0.0, 1.0))
	if _body:
		# READY-ANIM: pure downloaded clip (Mixamo / Rocketbox MIT)
		# for every street ped — no code glance sway, hip sway,
		# posture lean, turn lean or step bob layered on top.
		# Duck is a gameplay crouch offset only.
		_body.rotation = Vector3(-0.55 * _duck_k, 0.0, 0.0)
		_body.position.y = -0.42 * _duck_k

func _drive_graph(spd: float, talking: bool) -> void:
	if _graph == null:
		return
	if talking:
		_graph.set_locomotion(Vector2.ZERO)
		var talker := _Life.chat_talker(float(Time.get_ticks_msec()) * 0.001, ped_id)
		if talker:
			var bucket := int(Time.get_ticks_msec() / 5600) + ped_id
			var gclip := "wsb/Idle_Talking_Loop"
			if bucket % 3 == 1:
				gclip = "wsd/Gesture_Yes"
			elif bucket % 3 == 2:
				gclip = "wsd/Gesture_No"
			_graph.set_action_loop(gclip, 0.92, 0.9 + arm_amp_k * 0.15)
		else:
			_graph.set_action_loop("wsd/Idle_FoldArms_Loop", 0.55, 0.9)
		return
	if state == State.IDLE and current_speed() < 0.15:
		# Idle repertoire by per-spawn kind: talk/phone-look/stretch
		# read through existing CC0 loops at personal rates.
		# WS-D idle repertoire: fold-arms / phone / rail / lady...
		# PROF17 WS-D idle life cycles every ~6 s per ped
		# (was one clip forever): own idle -> talk/phone ->
		# fold-arms, bucket offset by ped so a waiting crowd
		# never switches as one. Existing licensed clips.
		var idle_bucket := int(Time.get_ticks_msec() / 6000) \
			+ ped_id * 3 + _spawn_serial
		if idle_kind == 5 and idle_bucket % 3 == 0:
			_graph.set_action_loop("wsb/Wave", 0.5, 0.45) # slow stretch-wave
		elif idle_bucket % 3 == 1:
			_graph.set_action_loop(["wsb/Idle_Talking_Loop",
				"wsd/Idle_TalkingPhone_Loop",
				"wsd/Gesture_Yes"][absi(ped_id) % 3],
				0.85, 0.88 + sway_k * 0.12)
		elif idle_bucket % 3 == 2:
			_graph.set_action_loop("wsd/Idle_FoldArms_Loop",
				0.8, 0.82 + sway_k * 0.12)
		else:
			_graph.set_action_loop(_Life.idle_variant(idle_kind,
					str(_Bodies.spec(body_kind).get("gender", "male"))),
					0.85, 0.85 + sway_k * 0.15)
		_graph.set_locomotion(Vector2.ZERO)
		return
	_graph.set_action_loop("", 0.0)
	# Local velocity in facing space: the BlendSpace foot-syncs
	# the walk clip to this exact ground speed (no skating),
	# including the slow-down through corners.
	var fwd2 := Vector2(-sin(_yaw), -cos(_yaw))
	var right2 := Vector2(cos(_yaw), -sin(_yaw))
	var vel2 := Vector2(_vel.x, _vel.z)
	_graph.set_locomotion(
			Vector2(vel2.dot(right2), vel2.dot(fwd2)), _yaw_rate)

## Time-sliced AI tick (called every N frames by PedestrianManager).
func step_ai(slice_dt: float, grid: CityGridData, rng: RandomNumberGenerator, vehicles: Array, bike_pos: Vector3) -> void:
	if not is_active:
		return

	# 1. Vehicle / Bike avoidance check (within 4.8m)
	var danger_pos := _find_nearest_vehicle(vehicles, bike_pos, 4.8)
	if danger_pos != Vector3.INF:
		if state != State.AVOID_VEHICLE:
			vehicle_avoids += 1
			state = State.AVOID_VEHICLE
			_state_timer = 1.1
			var away := global_position - danger_pos
			away.y = 0.0
			if away.length_squared() < 0.01:
				away = -move_dir
			away = away.normalized()
			var evade_pt := global_position + away * 2.4
			evade_pt.y = PedestrianNavigation.SIDEWALK_Y
			if PedestrianNavigation.is_safe_sidewalk_point(evade_pt, grid):
				target_pos = evade_pt
			else:
				state = State.WAIT_CROSSING
				_state_timer = 0.9
		return

	# 2. Handle timers for IDLE / WAIT_CROSSING / AVOID_VEHICLE / TALK_SOCIAL
	if state == State.IDLE or state == State.WAIT_CROSSING or state == State.AVOID_VEHICLE or state == State.TALK_SOCIAL or state == State.DUCK or state == State.STUMBLE:
		_state_timer -= slice_dt
		if _state_timer <= 0.0:
			state = State.RUN if (_is_crossing or rng.randf() < 0.12) else State.WALK
			_advance_waypoint(grid, rng, vehicles, bike_pos)
		return

	# 3. Check if reached current waypoint
	var flat_dist_sq := Vector2(target_pos.x - global_position.x, target_pos.z - global_position.z).length_squared()
	if flat_dist_sq <= 0.35:
		# PHASE15: pause/social idle 45% (was 30%) -- standing readable people in frame, not only walkers at corners
		if not _is_crossing and rng.randf() < 0.45:
			if rng.randf() < 0.45:
				state = State.TALK_SOCIAL
				_state_timer = rng.randf_range(3.0, 6.0) # PHASE15 longer social stand
				talk_events += 1
			else:
				state = State.IDLE
				_state_timer = rng.randf_range(2.0, 4.5) # PHASE15 longer idle stand
				wait_events += 1
			return
		_advance_waypoint(grid, rng, vehicles, bike_pos)

## WS-B reactions (manager/director callable, same names as the
## realistic agent so callers need no per-system branching).
func react_bump(from_pos: Vector3, _strength: float = 1.0) -> bool:
	if not is_active or bump_cd > 0.0 or state == State.AVOID_VEHICLE:
		return false
	bump_cd = 1.6
	state = State.STUMBLE
	_state_timer = 1.2
	var away := global_position - from_pos
	away.y = 0.0
	_vel = (away.normalized() if away.length_squared() > 0.01 else -move_dir) * 1.4
	_yaw = atan2(-(from_pos.x - global_position.x), -(from_pos.z - global_position.z))
	look_target = from_pos
	if _graph:
		_graph.oneshot_full("wsb/Hit_Chest", 1.35)
	return true

func react_duck(_threat: Vector3, dur: float = 2.0) -> bool:
	if not is_active or state == State.AVOID_VEHICLE:
		return false
	state = State.DUCK
	_state_timer = dur
	if _graph:
		_graph.oneshot_full("wsb/Hit_Head", 1.2)
	return true

func react_step_back(from_pos: Vector3) -> bool:
	if not is_active or state == State.AVOID_VEHICLE or state == State.STUMBLE:
		return false # PHASE15 cooldown via state, no per-frame retrigger
	state = State.AVOID_VEHICLE
	_state_timer = 1.1
	var away := global_position - from_pos
	away.y = 0.0
	target_pos = global_position + (away.normalized() if away.length_squared() > 0.01 else -move_dir) * 1.6
	target_pos.y = PedestrianNavigation.SIDEWALK_Y
	return true

func _advance_waypoint(grid: CityGridData, rng: RandomNumberGenerator, vehicles: Array, bike_pos: Vector3) -> void:
	var nxt := PedestrianNavigation.pick_next_waypoint(global_position, move_dir, grid, rng, vehicles, bike_pos)
	if nxt.is_empty():
		state = State.IDLE
		_state_timer = 1.0
		return
	target_pos = nxt["pos"]
	_is_crossing = nxt["is_crossing"]
	intersection_turns += 1

func _find_nearest_vehicle(vehicles: Array, bike_pos: Vector3, radius: float) -> Vector3:
	var r_sq := radius * radius
	var best := Vector3.INF
	var best_sq := r_sq

	var b_sq := global_position.distance_squared_to(bike_pos)
	if b_sq < best_sq:
		best_sq = b_sq
		best = bike_pos

	for v in vehicles:
		if is_instance_valid(v):
			var d_sq := global_position.distance_squared_to(v.global_position)
			if d_sq < best_sq:
				best_sq = d_sq
				best = v.global_position
	return best

