class_name ProceduralBody
extends Node
## ANIMATION OVERHAUL WS-A: procedural body layer over the clip pose.
##
## Runs at process_priority 57 — after the AnimationTree physics
## callback and the hero/melee overlays (0/55), before WeaponRig (60)
## so weapon arm blending still wins over the arm-swing boost.
##
## What it owns:
##  - Foot placement: SkeletonIK3D two-bone chains (UpLeg->Foot) with
##    ground raycasts per foot, stance-gated influence (swing foot is
##    never dragged to the ground), foot orientation aligned to the
##    ground normal, and pelvis (Hips) height adjustment so the body
##    settles onto slopes/steps instead of floating or sinking.
##  - Torso counter-rotation + arm-swing boost + head bob, driven by
##    the graph gait phase (the old hero overlay read the legacy
##    AnimationPlayer phase, which is empty while the graph owns the
##    pose — that layer was silently dead).
##  - Head tracking API (WS-B/C): set_look_target(world_pos, weight)
##    / clear_look_target(). Yaw/pitch limited, smoothed, split
##    Neck 40% / Head 60%. A look target overrides the idle glance /
##    travel head-lead while its weight is up.
##  - Hand IK hooks (WS-C): set_hand_target(side, world_pos, weight)
##    / clear_hand_target(side), side = "left"/"right". Analytic
##    two-bone IK (Arm/ForeArm) with an elbow pole — SkeletonIK3D
##    arm chains measured not solving on this rig in the WS-A
##    harness (influence 1, hand unmoved), while its leg chains
##    solve reliably, so hands use the deterministic solver.
##
## The owner (HeroControllerV3) feeds state each physics frame via
## set_body_state(speed, grounded, active) and set_gait(phase01).
## Everything fades out when inactive (seated / swim / scripted), so
## pose-blend paths are never fought.

const ANKLE_H := 0.07 # foot bone origin sits near the sole (measured clip ymin ~0.01)
const RAY_UP := 0.55
const RAY_DOWN := 0.80
const LOOK_YAW_MAX := deg_to_rad(72.0)
const LOOK_PITCH_MAX := deg_to_rad(38.0)

var _hero: CharacterBody3D = null
var _skeleton: Skeleton3D = null
var _model_root: Node3D = null
var _active: bool = true
var _speed: float = 0.0
var _grounded: bool = true
var _gait_phase: float = 0.0
var _arm_swing_weight: float = 1.0 # WS-C: 0 while a weapon is held
# SHOOTFIX WS-B: athletic aim stance (WeaponRig owns the pose). While
# it is up, foot-IK plant-locks release so the staggered feet are not
# dragged back to the idle plant points, and the pelvis settle fades
# so WeaponRig's crouch drop is the only pelvis height change.
var _aim_stance: float = 0.0
var _aim_stance_target: float = 0.0
var _pelvis_offset: float = 0.0 # world metres, smoothed
var _look_target: Vector3 = Vector3.ZERO
var _look_weight: float = 0.0
var _look_weight_target: float = 0.0
var _look_yaw: float = 0.0
var _look_pitch: float = 0.0
var _phys_frame: int = -1

# Per-foot IK state, index 0 = left, 1 = right.
var _foot_ik: Array = [null, null]
var _foot_target: Array = [null, null]
var _foot_influence: Array[float] = [0.0, 0.0]
var _foot_ground_y: Array[float] = [0.0, 0.0]
var _foot_planted: Array[bool] = [false, false]
var _foot_locked: Array[bool] = [false, false]
var _foot_lock_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _foot_lock_t: Array[float] = [0.0, 0.0]
var _foot_cooldown: Array[float] = [0.0, 0.0]
var _foot_prev_h: Array[float] = [1.0, 1.0]
const _FOOT_BONES := [["LeftUpLeg", "LeftFoot"], ["RightUpLeg", "RightFoot"]]

# Hand IK hooks (lazy), index 0 = left, 1 = right.
var _hand_ik: Array = [null, null]
var _hand_target: Array = [null, null]
var _hand_weight: Array[float] = [0.0, 0.0]
var _hand_weight_target: Array[float] = [0.0, 0.0]
const _HAND_BONES := [["LeftArm", "LeftHand"], ["RightArm", "RightHand"]]

func setup(hero: CharacterBody3D, skeleton: Skeleton3D,
		model_root: Node3D) -> bool:
	if hero == null or skeleton == null:
		return false
	_hero = hero
	_skeleton = skeleton
	_model_root = model_root
	process_priority = 57
	for i in 2:
		var ik := SkeletonIK3D.new()
		ik.name = "FootIK" + ("L" if i == 0 else "R")
		ik.root_bone = _FOOT_BONES[i][0]
		ik.tip_bone = _FOOT_BONES[i][1]
		# Knee pole: forward of the leg (model faces -Z after the
		# 180-degree GLB flip; magnet is in skeleton space).
		ik.use_magnet = true
		ik.magnet = Vector3(0.0, 0.45, -0.85) if i == 0 \
				else Vector3(0.0, 0.45, -0.85)
		ik.override_tip_basis = true
		ik.influence = 0.0
		_skeleton.add_child(ik)
		var tgt := Marker3D.new()
		tgt.name = "FootTarget" + ("L" if i == 0 else "R")
		tgt.top_level = true
		add_child(tgt)
		ik.target_node = ik.get_path_to(tgt)
		ik.start() # SkeletonIK3D does not auto-start
		_foot_ik[i] = ik
		_foot_target[i] = tgt
	return true

## Owner state feed (physics rate).
func set_body_state(speed: float, grounded: bool, active: bool) -> void:
	_speed = speed
	_grounded = grounded
	_active = active

func set_gait(phase01: float) -> void:
	_gait_phase = phase01

## WS-C: fade the unarmed arm-swing boost out while a weapon is held
## (WeaponRig owns the arms then); 1 = full swing.
func set_arm_swing_weight(w: float) -> void:
	_arm_swing_weight = clampf(w, 0.0, 1.0)

## SHOOTFIX WS-B: 1 while WeaponRig's staggered aim stance is up.
func set_aim_stance(w: float) -> void:
	_aim_stance_target = clampf(w, 0.0, 1.0)

# ------------------------------------------------------------ head API
## Track a world point with Neck+Head. Weight 0..1, smoothed in/out.
## Safe to call every frame with a moving target (NPC face, pickup).
func set_look_target(world_pos: Vector3, weight: float = 1.0) -> void:
	_look_target = world_pos
	_look_weight_target = clampf(weight, 0.0, 1.0)

func clear_look_target() -> void:
	_look_weight_target = 0.0

func look_weight() -> float:
	return _look_weight

# ------------------------------------------------------------ hand API
## Pin a hand to a world point (carry handle, door, weapon grip
## assist). side: "left" or "right". Weight smoothed; clear to release.
func set_hand_target(side: String, world_pos: Vector3,
		weight: float = 1.0) -> void:
	var i := 0 if side == "left" else 1
	_ensure_hand_ik(i)
	if _hand_target[i] != null:
		(_hand_target[i] as Marker3D).global_position = world_pos
	_hand_weight_target[i] = clampf(weight, 0.0, 1.0)

func clear_hand_target(side: String) -> void:
	_hand_weight_target[0 if side == "left" else 1] = 0.0

func _ensure_hand_ik(i: int) -> void:
	if _hand_target[i] != null:
		return
	var tgt := Marker3D.new()
	tgt.name = "HandTarget" + ("L" if i == 0 else "R")
	tgt.top_level = true
	add_child(tgt)
	_hand_target[i] = tgt

# ------------------------------------------------------------ telemetry
func foot_influence(side: int) -> float:
	return _foot_influence[side]

func foot_ground_y(side: int) -> float:
	return _foot_ground_y[side]

func pelvis_offset() -> float:
	return _pelvis_offset

# ------------------------------------------------------------ update
func _physics_process(delta: float) -> void:
	if _skeleton == null or _hero == null:
		return
	_aim_stance = move_toward(_aim_stance,
			_aim_stance_target if _active else 0.0, 6.0 * delta)
	_update_feet(delta)
	for i in 2:
		_hand_weight[i] = move_toward(_hand_weight[i],
				_hand_weight_target[i] if _active else 0.0, 5.0 * delta)

func _foot_world(i: int) -> Vector3:
	var idx := _skeleton.find_bone(_FOOT_BONES[i][1])
	return _skeleton.global_transform \
			* _skeleton.get_bone_global_pose(idx).origin

func _update_feet(delta: float) -> void:
	var world := _hero.get_world_3d()
	if world == null:
		return
	# IK strongest at idle/walk (slopes, kerbs, steps read clearly),
	# fading through jog so it never fights the sprint clip's flight
	# phase; off airborne/seated/swim via _active/_grounded.
	var speed_fade := 1.0 - smoothstep(3.4, 6.4, _speed)
	var want_pelvis := 0.0
	var planted_deltas: Array[float] = []
	for i in 2:
		var foot := _foot_world(i)
		var from := foot + Vector3(0.0, RAY_UP, 0.0)
		var to := foot - Vector3(0.0, RAY_DOWN, 0.0)
		var q := PhysicsRayQueryParameters3D.create(from, to, 1)
		q.exclude = [_hero.get_rid()]
		var hit := world.direct_space_state.intersect_ray(q)
		var want := 0.0
		_foot_planted[i] = false
		if not hit.is_empty() and _active and _grounded:
			var ground_y: float = (hit["position"] as Vector3).y
			var normal: Vector3 = hit["normal"]
			_foot_ground_y[i] = ground_y
			var height_above := foot.y - ANKLE_H - ground_y
			# Plant-lock: the target XZ locks at touchdown and stays
			# world-fixed through stance (that is what kills slide
			# and plants the foot on a step/slope); it releases when
			# the clip lifts the foot or the body has passed it.
			# A swinging foot is never dragged to the ground.
			# NOTE: foot height here is post-IK, so release cannot
			# rely on it alone (a locked foot reads height ~0
			# forever). Lock is timed to the stance duration for
			# the current speed, with a cooldown so the swing arc
			# is visible before the next plant.
			_foot_cooldown[i] = maxf(_foot_cooldown[i] - delta, 0.0)
			var descending := height_above < _foot_prev_h[i] - 0.002
			if not _foot_locked[i] and _foot_cooldown[i] <= 0.0 \
					and height_above < 0.09 and (descending
					or height_above < 0.035 or _speed < 0.35) \
					and normal.y > 0.55 \
					and speed_fade > 0.03:
				_foot_locked[i] = true
				_foot_lock_t[i] = 0.0
				_foot_lock_pos[i] = Vector3(foot.x,
						ground_y + ANKLE_H, foot.z)
			if _foot_locked[i]:
				_foot_lock_t[i] += delta
				var behind := Vector2(_foot_lock_pos[i].x
						- _hero.global_position.x,
						_foot_lock_pos[i].z - _hero.global_position.z)
				# Stance duration by speed: walk ~0.42 s of a
				# 0.82 s cycle, jog ~0.24/0.69, fading out by sprint.
				var stance_dur := lerpf(0.34, 0.18,
						smoothstep(2.8, 6.0, _speed))
				if _speed < 0.35:
					stance_dur = 10.0 # idle: feet stay planted
				if _foot_lock_t[i] > stance_dur \
						or behind.length() > 0.80 \
						or not _active or not _grounded:
					_foot_locked[i] = false
					_foot_cooldown[i] = lerpf(0.24, 0.14,
							smoothstep(2.8, 6.0, _speed))
			_foot_prev_h[i] = height_above
			if _foot_locked[i]:
				want = speed_fade
				_foot_planted[i] = true
				var tgt := _foot_target[i] as Marker3D
				var fwd := -_model_root.global_transform.basis.z \
						if _model_root else Vector3.FORWARD
				fwd = (fwd - normal * fwd.dot(normal)).normalized()
				if fwd.length_squared() < 0.01:
					fwd = Vector3.FORWARD
				var right := normal.cross(-fwd).normalized() # right = up x back
				tgt.global_transform = Transform3D(
						Basis(right, normal, -fwd), _foot_lock_pos[i])
				planted_deltas.append(_foot_lock_pos[i].y - ANKLE_H
						- _hero.global_position.y)
		else:
			_foot_locked[i] = false
		_foot_influence[i] = move_toward(_foot_influence[i], want,
				(14.0 if want < _foot_influence[i] else 9.0) * delta)
		if _foot_ik[i] != null:
			(_foot_ik[i] as SkeletonIK3D).influence = \
					_foot_influence[i] * 0.92 \
					* (1.0 - 0.92 * _aim_stance)
	if not planted_deltas.is_empty() and _active and _grounded:
		# Pelvis settles toward the lower planted foot (step down /
		# slope), capped so a kerb never yanks the whole body.
		var lowest := planted_deltas[0]
		for d in planted_deltas:
			lowest = minf(lowest, d)
		want_pelvis = clampf(lowest * 0.55, -0.16, 0.04) * speed_fade \
				* (1.0 - _aim_stance)
	_pelvis_offset = lerpf(_pelvis_offset, want_pelvis,
			clampf(8.0 * delta, 0.0, 1.0))

# NATURAL-GAIT state: stride derived from the ACTUAL feet each frame
# (closed loop), so arm swing / torso twist / hip roll can never
# drift out of phase with the legs the way an open-loop phase can.
# _stride > 0  <=>  right foot forward / right stance, so the LEFT
# arm swings forward (opposite-limb gait). Signs measured on this
# rig: +X swings thigh/arm forward, knee fold is -X, spine +X leans
# forward, foot +X dorsiflexes (toe up), LeftArm +Z / RightArm -Z
# abducts away from the torso.
var _stride: float = 0.0
var _prev_foot_fwd: Array[float] = [0.0, 0.0]
var _foot_fwd_vel: Array[float] = [0.0, 0.0]
var _sway_x: float = 0.0
var _prev_stride: float = 0.0

func _process(delta: float) -> void:
	if _skeleton == null or not _active:
		return
	# Once per physics frame: bone offsets must never accumulate at
	# render rates above the physics/anim rate.
	var pf := Engine.get_physics_frames()
	if pf == _phys_frame:
		return
	_phys_frame = pf
	var pdt := 1.0 / maxf(float(Engine.physics_ticks_per_second), 1.0)
	var k := smoothstep(0.35, 2.2, _speed) # gait presence (walk+)
	var run_k := smoothstep(3.4, 8.0, _speed) # jog -> sprint shaping
	# --- closed-loop stride from the feet ---------------------------
	var fwd := Vector3.FORWARD
	var right := Vector3.RIGHT
	if _model_root != null:
		var b := _model_root.global_transform.basis
		fwd = -b.z
		fwd.y = 0.0
		fwd = fwd.normalized() if fwd.length_squared() > 0.01 else Vector3.FORWARD
		right = Vector3(-fwd.z, 0.0, fwd.x)
	var hips_w := _bone_world_pos("Hips")
	var foot_fwd: Array[float] = [0.0, 0.0]
	var foot_h: Array[float] = [0.0, 0.0]
	for i in 2:
		var fw := _foot_world(i)
		foot_fwd[i] = (fw - hips_w).dot(fwd)
		foot_h[i] = fw.y - _hero.global_position.y
		var vel := (foot_fwd[i] - _prev_foot_fwd[i]) / pdt
		_foot_fwd_vel[i] = lerpf(_foot_fwd_vel[i], vel,
				clampf(14.0 * pdt, 0.0, 1.0))
		_prev_foot_fwd[i] = foot_fwd[i]
	var span := lerpf(0.95, 1.55, run_k)
	var stride_raw := clampf((foot_fwd[1] - foot_fwd[0]) / span, -1.0, 1.0)
	_stride = lerpf(_stride, stride_raw, clampf(20.0 * pdt, 0.0, 1.0))
	var stride := _stride
	# Keep the graph phase (hero overlay + camera bob read it)
	# locked to the real feet; see CharacterAnimGraph.phase_lock.
	if k > 0.05 and _hero != null:
		var graph := _hero.get_node_or_null("HeroAnimGraph")
		if graph != null and graph.has_method("phase_lock"):
			graph.call("phase_lock", stride,
					(stride - _prev_stride) / pdt, pdt)
	_prev_stride = stride
	if k > 0.01:
		# --- pelvis: yaw + obliquity (swing-side hip drops) -------
		_add_offset("Hips", Vector3(0.0, -stride * 0.045 * k,
				stride * 0.055 * k))
		# --- torso counter-rotation + shoulder roll (opposite
		# pelvis) + speed lean. The sprint clip + hero model lean
		# stack into a dive (hands near the ground in the before
		# strip); the spine counter-leans at sprint so the chest
		# stays up and the arms can pump, while walk/jog get the
		# small natural forward inclination.
		var lean := (0.05 + 0.09 * run_k
				- 0.34 * smoothstep(5.8, 8.7, _speed)) * k
		# SHOOTFIX WS-B error 8: stronger counter-rotation so the
		# shoulder line visibly works against the pelvis from the
		# chase (rear) camera, not just from the side.
		# PROF WS-B: counter-rotation + shoulder roll up again —
		# integration clip still read stiff from behind (arms as
		# straight sticks, shoulder line barely working).
		_add_offset("Spine", Vector3(lean * 0.40, stride * 0.055 * k,
				-stride * 0.032 * k))
		_add_offset("Spine1", Vector3(lean * 0.35, stride * 0.070 * k,
				-stride * 0.042 * k))
		_add_offset("Spine2", Vector3(lean * 0.25, stride * 0.055 * k,
				-stride * 0.065 * k))
		# --- arms: opposite-leg swing, bent elbows, relaxed hands.
		# Walk clip elbows measured near-straight (mean ~154 deg);
		# a constant bend + extra fold as the arm comes forward is
		# what reads human. Run pumps from the shoulder with the
		# elbow held ~90 deg. Slight abduction keeps hands off the
		# thighs (no stiff straight arms pinned to the sides).
		var aw := _arm_swing_weight * k
		if aw > 0.01:
			# SHOOTFIX WS-B error 8 (walk arm swing stiff from
			# behind): the natural2 boost (amp 0.20, elbow base
			# 0.32) read from the side but vanished from the chase
			# camera. Bigger shoulder swing, a real elbow fold that
			# deepens as the hand comes forward, abduction that
			# breathes with the stride (hands clear the thighs and
			# move in/out in rear view), and shoulder roll. Legs,
			# bob, sway and phase are untouched (natural2 gait).
			# PROF WS-B rear-view read: bigger swing arc, abduction
			# breathing wider (hands move in/out against the torso
			# silhouette from behind), shoulder roll, deeper elbow
			# fold so the forearm visibly breaks the straight line.
			var amp := lerpf(0.38, 0.42, run_k)
			var bias := 0.20 * run_k # hands carry in front at run
			var abd := lerpf(0.13, 0.12, run_k)
			_add_offset("LeftArm", Vector3(stride * amp * aw + bias * aw,
					0.0, (abd + 0.07 * stride) * aw))
			_add_offset("RightArm", Vector3(-stride * amp * aw + bias * aw,
					0.0, -(abd - 0.07 * stride) * aw))
			_add_offset("LeftShoulder", Vector3(stride * 0.12 * aw,
					0.0, stride * 0.06 * aw))
			_add_offset("RightShoulder", Vector3(-stride * 0.12 * aw,
					0.0, stride * 0.06 * aw))
			var elbow_base := lerpf(0.58, 0.48, run_k)
			var elbow_swing := lerpf(0.44, 0.30, run_k)
			_add_offset("LeftForeArm", Vector3(
					(elbow_base + elbow_swing * maxf(stride, 0.0)) * aw,
					0.0, -0.07 * aw))
			_add_offset("RightForeArm", Vector3(
					(elbow_base + elbow_swing * maxf(-stride, 0.0)) * aw,
					0.0, 0.07 * aw))
			# Relaxed wrist: slight droop, lagging the swing.
			_add_offset("LeftHand", Vector3((-0.20 + 0.22 * stride) * aw,
					0.0, 0.08 * aw))
			_add_offset("RightHand", Vector3((-0.20 - 0.22 * stride) * aw,
					0.0, -0.08 * aw))
		# --- legs: swing knee fold + soft stance knee + heel-toe --
		for i in 2:
			var leg := "LeftLeg" if i == 0 else "RightLeg"
			var thigh := "LeftUpLeg" if i == 0 else "RightUpLeg"
			var foot := "LeftFoot" if i == 0 else "RightFoot"
			var sgn := -1.0 if i == 0 else 1.0
			_add_offset(thigh, Vector3(sgn * stride * 0.04 * k, 0.0, 0.0))
			# Swing: foot lifted and travelling forward -> fold the
			# knee so the toe clears and the shin hangs naturally
			# instead of the leg swinging as one stiff plank.
			var swing := clampf((foot_h[i] - 0.13) / 0.22, 0.0, 1.0) \
					* clampf(_foot_fwd_vel[i] / 2.2, 0.0, 1.0)
			# Stance: foot low under/behind the body -> soft knee.
			var stance := clampf((0.20 - foot_h[i]) / 0.10, 0.0, 1.0)
			var knee := (0.05 * stance
					+ lerpf(0.20, 0.42, run_k) * swing) * k
			_add_offset(leg, Vector3(-knee, 0.0, 0.0))
			# Heel-toe: dorsiflex through swing (toe up for heel
			# strike), plantarflex at toe-off (foot behind, low).
			var toe_off := clampf((-foot_fwd[i] - 0.22) / 0.30, 0.0, 1.0) \
					* stance
			var pitch := (0.20 * swing - 0.38 * toe_off) * k
			_add_offset(foot, Vector3(pitch, 0.0, 0.0))
	# --- pelvis height: foot-IK settle + gait bob + lateral sway --
	# Bob from stride shape: lowest at double support (feet apart,
	# |stride| max), highest at passing — synced by construction.
	var hips_idx := _skeleton.find_bone("Hips")
	if hips_idx >= 0:
		var scale_y := _skeleton.global_transform.basis.get_scale().y
		var bob := (0.5 - absf(stride)) * lerpf(0.030, 0.055, run_k) * k
		var pos := _skeleton.get_bone_pose_position(hips_idx)
		pos.y += (_pelvis_offset + bob) / maxf(scale_y, 0.01)
		# Weight shifts over the stance foot (hip sway). The
		# armature is Y-flipped (model faces -Z), so skeleton
		# local +X is the character's LEFT: shift -X for right
		# stance (stride > 0). Measured: wrong sign anti-correlated
		# with stance at walk.
		_sway_x = lerpf(_sway_x, -stride * 0.024 * k,
				clampf(16.0 * pdt, 0.0, 1.0))
		pos.x += _sway_x / maxf(scale_y, 0.01)
		_skeleton.set_bone_pose_position(hips_idx, pos)
	_update_head(delta, stride, k)
	for i in 2:
		if _hand_weight[i] > 0.01 and _hand_target[i] != null:
			_solve_hand(i, (_hand_target[i] as Marker3D).global_position,
					_hand_weight[i])

func _update_head(delta: float, stride: float, k: float) -> void:
	_look_weight = move_toward(_look_weight, _look_weight_target,
			3.5 * delta)
	if _look_weight > 0.001 and _model_root != null:
		var head_idx := _skeleton.find_bone("Head")
		var head_pos := _skeleton.global_transform \
				* _skeleton.get_bone_global_pose(head_idx).origin
		var to := _look_target - head_pos
		if to.length_squared() > 0.04:
			var facing_yaw := _model_root.rotation.y
			var want_yaw := clampf(angle_difference(facing_yaw,
					atan2(-to.x, -to.z)), -LOOK_YAW_MAX, LOOK_YAW_MAX)
			var flat := Vector2(to.x, to.z).length()
			var want_pitch := clampf(atan2(to.y, flat),
					-LOOK_PITCH_MAX, LOOK_PITCH_MAX)
			var rate := clampf(6.0 * delta, 0.0, 1.0)
			_look_yaw = lerpf(_look_yaw, want_yaw, rate)
			_look_pitch = lerpf(_look_pitch, want_pitch, rate)
		var w := _look_weight
		# Bone euler convention (measured): +X pitches face down
		# toward travel lean; looking up is -X.
		_add_offset("Neck", Vector3(-_look_pitch * 0.4 * w,
				_look_yaw * 0.4 * w, 0.0))
		_add_offset("Head", Vector3(-_look_pitch * 0.6 * w,
				_look_yaw * 0.6 * w, -stride * 0.018 * k))
	elif k > 0.01:
		# No look target: head stabilises against torso twist so the
		# gaze stays on travel instead of wagging with the shoulders.
		_add_offset("Head", Vector3(0.04 * k, -stride * 0.05 * k,
				-stride * 0.018 * k))

func _bone_world_pos(bone_name: String) -> Vector3:
	var idx := _skeleton.find_bone(bone_name)
	return _skeleton.global_transform \
			* _skeleton.get_bone_global_pose(idx).origin

## Rotate a bone so its limb (+Y toward child) points along
## desired_dir (world), blended by weight from the clip pose.
func _aim_bone(bone_name: String, current_dir: Vector3,
		desired_dir: Vector3, weight: float) -> Quaternion:
	var idx := _skeleton.find_bone(bone_name)
	if idx < 0 or current_dir.length_squared() < 0.001 \
			or desired_dir.length_squared() < 0.001:
		return Quaternion.IDENTITY
	var rw := Quaternion(current_dir.normalized(),
			desired_dir.normalized())
	var rw_blend := Quaternion.IDENTITY.slerp(rw, weight)
	var skel_basis := _skeleton.global_transform.basis.orthonormalized()
	var global_basis := _skeleton.get_bone_global_pose(idx).basis \
			.orthonormalized()
	var new_global := (skel_basis.inverse() * Basis(rw_blend) \
			* skel_basis * global_basis).orthonormalized()
	var parent := _skeleton.get_bone_parent(idx)
	var parent_basis := _skeleton.get_bone_global_pose(parent).basis \
			.orthonormalized() if parent >= 0 else Basis.IDENTITY
	var local_basis := (parent_basis.inverse() * new_global).orthonormalized()
	_skeleton.set_bone_pose_rotation(idx,
			local_basis.get_rotation_quaternion())
	return rw_blend

func _solve_hand(i: int, target: Vector3, weight: float) -> void:
	var names := ["LeftArm", "LeftForeArm", "LeftHand"] if i == 0 \
			else ["RightArm", "RightForeArm", "RightHand"]
	var shoulder := _bone_world_pos(names[0])
	var elbow := _bone_world_pos(names[1])
	var hand := _bone_world_pos(names[2])
	var len1 := shoulder.distance_to(elbow)
	var len2 := elbow.distance_to(hand)
	var to_target := target - shoulder
	var dist := clampf(to_target.length(), 0.05,
			len1 + len2 - 0.012)
	if to_target.length_squared() < 0.001:
		return
	var dir := to_target.normalized()
	var clamped := shoulder + dir * dist
	# Elbow pole: back + out + down in hero space.
	var pole := Vector3(0.0, -0.35, 0.7)
	if _model_root != null:
		var b := _model_root.global_transform.basis
		pole = b.z * 0.7 + b.x * (0.55 if i == 1 else -0.55) \
				+ Vector3.DOWN * 0.35
	var perp := pole - dir * pole.dot(dir)
	if perp.length_squared() < 0.001:
		perp = Vector3.DOWN - dir * dir.y
	perp = perp.normalized()
	var cos_a := clampf((len1 * len1 + dist * dist - len2 * len2)
			/ (2.0 * len1 * dist), -1.0, 1.0)
	var a1 := acos(cos_a)
	var upper_dir := dir * cos(a1) + perp * sin(a1)
	var rw := _aim_bone(names[0], elbow - shoulder, upper_dir, weight)
	var elbow_new := shoulder + (rw * (elbow - shoulder))
	var fore_dir := (clamped - elbow_new).normalized()
	_aim_bone(names[1], rw * (hand - elbow), fore_dir, weight)

func _add_offset(bone_name: String, euler_rad: Vector3) -> void:
	var idx := _skeleton.find_bone(bone_name)
	if idx < 0:
		return
	var q := _skeleton.get_bone_pose_rotation(idx) \
			* Quaternion.from_euler(euler_rad)
	_skeleton.set_bone_pose_rotation(idx, q)
