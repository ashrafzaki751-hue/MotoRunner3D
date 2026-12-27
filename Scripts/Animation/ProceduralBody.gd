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
##
## PROF4 WS-C: weapon-carry gait. WeaponRig (priority 60) blends the
## carry arm(s) to a static rest pose at weight 1, erasing clip +
## procedural swing — pistol/rifle carry walked stiff with a locked
## arm (professional3 integration item 3). A late child node
## (priority 61, after WeaponRig) re-adds stride-synced carry sway:
## the gun arm swings opposite its leg (pistol/bat), both hands ride
## the stride together on long guns, and the spine counter-rotation
## WeaponRig's long-carry Spine1 blend erases is restored. It fades
## out completely as aim comes up, so aim/grip alignment is untouched.
## HeroController feeds set_carry_state(weapon, pose_w, aim_blend).
##
## PROF5 WS-C (professional4 integration item 4: stiff upright torso,
## both feet airborne/pointed, legs straight+close, left arm wave,
## closing rifle right arm static): the main arm-swing boost was
## stacking on the clip's own amplified arm swing (free arm waved),
## walk lean was 0.05 rad (upright), plant-lock targets could sit
## beyond leg reach (IK straightened the leg and pointed the toe at
## an unreachable target), stance knee was near-locked, toe-off
## plantarflexion fired on both feet, and long-gun carry sway was
## too small/slow to read after aim release. Fixes below: moderated
## arm boost, real walk lean + counter-rotation re-added in the late
## layer, reach-clamped plant locks with a forced plant so one foot
## is always down at walk, bent stance/swing knees, gated toe pitch,
## wider step, stronger/faster long-gun carry sway.
##
## PROF6 WS-C (professional5 integration item 6: torso upright/stiff,
## wide steps, both feet pointed soles-to-camera with shadow gap in
## stills despite both_off=0, left arm hidden): root causes found by
## rig inspection — (1) the foot-IK tip target basis was the Godot
## identity frame Basis(right, up, back), but on this rig the toe
## points along the foot bone's local +Y (ToeBase rest origin
## (0, 0.074, 0)) and local +Z is up when flat, so the override
## basis pitched the planted foot ~90 degrees instead of laying it
## flat; (2) swing/toe-off foot pitch was open-loop (+0.32/-0.20 rad
## on a clip that plantarflexes to -57..-69 deg), so both shoes
## read pointed from behind even with an ankle at plant height —
## ankle height alone (both_off) cannot see sole orientation;
## (3) PROF5's outboard lock push + hip abduction widened the step
## to lat_sep 0.381 m; (4) lean offset 0.15 rad still netted
## lean_mean ~1 deg against the clip spine. Fixes below: correct
## flat tip basis Basis(right, fwd, normal), closed-loop measured
## foot-pitch correction (flat stance, capped toe-off, toe-up
## swing), lock-overlap so a stance foot never releases before the
## other plants at walk, inboard-clamped lock targets + hip
## adduction for a narrower step, stronger lean/roll/counter-yaw
## (main + late carry layer), and arm abduction breathing that
## carries the forward hand outboard of the torso silhouette.

## PROF9 WS-A (round8 square phases f16/f22/f28/stop/closing):
## PROF8 grounded the feet but passing still squared up, measured
## in its own capture (steady square |stride|<0.25, n=5): both
## feet flat 5/5 (pitch diff 4.2 deg), pelvis level (roll 0.008),
## sway 0.014 m, torso yaw 0.050, both plant-locked 4/5, left
## hand_lat 0.177 (hidden 3/5). Root causes: (1) every offset
## was proportional to stride (or its lag), so weight shift,
## pelvis obliquity and shoulder roll all zeroed at passing —
## exactly where a real gait has them MAXIMUM (midstance: hips
## over the stance foot, swing-side hip dropped, shoulders
## counter-tilted). Fix: quadrature phase _quad (normalised
## stride derivative, 90 deg out of phase) drives sway / pelvis
## roll / spine roll so they peak through passing. (2) Swing
## gates were calibrated for a 0.35 m sole lift but ankle height
## maxes at 0.228 m: swing-knee fold gate (foot_h-0.16)/0.22
## never exceeded 0.27 and foot-pitch swing_k smoothstep
## (0.10,0.20) sat at ~0.5, so the passing swing leg stayed
## straight with a flat white heel beside the stance heel.
## Gates recalibrated to ankle scale; mid-swing toe-down
## -0.26 rad, heel-strike dorsiflexion only late. (3) Double
## support 10/23 steady (lock2) — stance lock 0.50 s outlasted
## the ~0.7 s cycle's stance; shortened, plant later, cooldown
## longer, forced plant no longer re-locks a just-released foot.
## (4) Left forward hand: clip left swing is the big one
## (0.66 m FK) amplified x1.18 in WalkFast + symmetric boost;
## arm variant amp cut (HeroController), left boost trimmed,
## elbow fold deepens forward and forearm rides outboard.
##
## PROF8 WS-A (round7 both-soles/square phases): every procedural
## offset was proportional to stride, so at passing (stride~0) torso
## yaw/roll, arm swing and sway all zeroed together = square upright
## still, forward hand inside the torso silhouette (hand_lat ~0.15),
## swing foot held toe-UP (+0.14 rad) presenting its white sole to
## the chase camera, stance ankle 0.11-0.15 m (pelvis peak at
## passing + 0.22 rad stance-knee offset shortening reach), plant
## lock firing at 0.19 m height into long double support, and all
## abduction/knee offsets fading to zero at the stop. Fixes: spine
## driven by the lagged arm-stride (zero crossings desynced), real
## abduction floor + forward-hand clearance, idle/stop presence for
## arms/knees/carry, mid-swing toe-down pitch with late-swing
## dorsiflexion only, gentler toe-off/heel-roll, later plant,
## wider minimum step width, deeper steady settle + passing dip,
## smaller stance-knee offset so the planted leg reaches.
##
## PROF7 WS-A (Ashraf round6: limp/disabled walk): root causes measured
## in the integration geometry + source-clip FK. (1) ANKLE_H was 0.058
## but the ankle JOINT sits ~0.10 m above the sole (Walk/Idle clip
## ankle ymin 0.115 unscaled x0.90 model, toe ymin 0.074 = sole
## contact): IK targets 4 cm too low + a reactive ground-hug pelvis
## dip that cycled with lock release/plant (hips_h range 0.119 m)
## read as a limping bob. (2) The Walk clip itself is asymmetric:
## hips height peaks in left stance / troughs in right stance
## (1.132 vs 1.076 unscaled), left arm swing 0.66 m vs right 0.47 m,
## foot excursion L 0.98 vs R 0.94, toe pitch to -89 deg, knee to 0.
## Stride-amplifying it (leg x1.22, arm x1.40, hips bob x1.10 in
## HeroController) plus stacked procedural roll (hips+spine ~0.41 rad)
## turned that into the limp. Fixes: true ankle height, steady (not
## cyclic) pelvis settle, 1x-frequency bob compensation against the
## clip asymmetry, heel-rise roll extending stance so a foot never
## hard-releases into the both-soles square phase, early-swing knee
## fold, moderated torso roll/yaw and arm swing/abduction, flat-foot
## pitch correction kept through the stop (idle clip toes point -29
## deg, the f31 both-soles still).
## PROF11 WS-B (round10 remnants: both-heels f10/f13/f25, near-
## parallel stop f31-37/f148-157): measured before (own capture):
## lock2 11/23 steady, stop knee-diff 1.1 deg / lean -5.5 deg /
## toe-yaw ~0/1 deg (tip-basis toe-out not reaching the drawn
## foot). Root causes: swing pitch gate (0.07,0.12) sat BELOW the
## planted ankle height (~0.10 m) so the stance foot was also
## pitched toe-down = matching white heels; heel-rise gate
## (0.36,0.64) rarely reached; stop offsets all too small to read
## (knee asym ~3 deg, sway 0.022 m). Fixes: pitch gate above
## planted height (stance flat, swing clearly toe-down), earlier
## heel-rise, shorter asymmetric stance locks, later plant,
## stronger quadrature weight shift, asymmetric step width, and
## a much stronger asymmetric stop (stagger 0.20 m, pelvis/spine
## yaw+roll, one bent knee, weight sway, head turn).
## PROF10 WS-B (round9 remnants: both-white-heels frames, left arm
## hidden, parallel-leg stop): measured before (own capture):
## lock2 10/23 steady (double support = both heels), left hidden
## 10/23 steady + 4/6 square, stop knee-diff 1.9 deg / fwd-sep
## 0.024 m / lean -8.7 deg (idle clip leans BACK, legs parallel).
## Fixes: shorter stance lock + release when the other foot is
## descending low (not only locked), later plant, swing pitch
## gate lower so the passing foot is clearly toe-down vs the flat
## stance heel (toe-off/heel-roll gentler, pitch overshoot was
## -58 deg), left forward arm carried further outboard with a
## shorter forward reach, and a real stop pose: idle lean/yaw/
## roll, weight shift, asymmetric knees/elbows, staggered lock
## targets and toe-out so the settle never reads parallel.
## PROF12 WS-D (round11 remnants: level both-heels f4/f10/f19,
## stop legs straight/vertical from behind f31-37/f148-157):
## measured before (own capture, = prof11 after): steady
## bothflat 7/23, level-heel (both pitch >-15 deg, ankle diff
## <0.035 m) 3/23, lock2 6/23; stop knee-diff 8.7 deg,
## kneelatsep 0.202 m (knees INSIDE feet = knock-kneed vertical
## pair), fwd-sep 0.143 m, lean -1.0 deg. Root causes: heel-rise
## gate (behind 0.20-0.46 m) + toe-off pitch gate (0.32-0.52 m)
## both fired AFTER the double-support still, so trailing heel
## was still flat beside the planted heel; swing pitch gate sat
## above the passing ankle; stop thigh Z offsets ADDUCTED both
## knees inward (sign vs arm abduction) and the IK lock targets
## kept both legs straight because pelvis settle at idle was
## shallow. Fixes: heel-rise/toe-off much earlier, velocity-
## gated swing toe-down, shorter asymmetric stance, stop
## stagger/wider, thigh abduction signs flipped, deeper idle
## pelvis settle + stronger one-leg weight/knee asymmetry.
## PROF13 WS-D (round12 remnants: both-flat f10/f25, hiddenL 4->6,
## parallel wide stop, KO unreadable at range): measured before
## (own capture, UNARMED FIST to isolate hiddenL from weapon grip):
## steady bothflat 3/23, hiddenL 0/23 handlatL 0.333 (so the hiddenL
## regression lives in the weapon-carry path, not the main swing),
## stop latsep 0.401 knee 27/14 deg. Both-flat frames are double-
## support lock11 stills where the IK tip basis (dominant over the
## pitch correction for locked feet) held the trailing foot at only
## -10 deg, plus the first accelerating frame (both -5/-4). Fixes:
## IK heel-roll earlier/stronger, toe-off desired earlier/deeper +
## relative-stagger trailing floor, carry free-arm abduction up
## (pistol + long-gun elbow-out), stop narrower with deeper settle
## and stronger knee/weight asymmetry.
const ANKLE_H := 0.098 # PROF7: ankle joint height above sole (FK-measured)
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
# PROF4 WS-C carry state (fed by HeroController gait feed):
# weapon id (0 fists, 1 pistol, 2 SMG, 3 shotgun, 4 bat, 5 rifle),
# WeaponRig pose weight and aim blend, both 0..1.
var _carry_weapon: int = 0
var _carry_pose_w: float = 0.0
var _carry_aim: float = 0.0
var _carry_k: float = 0.0 # smoothed carry-sway presence
var _carry_phys_frame: int = -1

## Late carry-sway applier: runs after WeaponRig (60) so its static
## carry blend cannot erase the stride sway. Same once-per-physics
## -frame guard as the main layer (offsets never accumulate).
class _CarrySway:
	extends Node
	var owner_body: Node = null
	func _process(delta: float) -> void:
		if owner_body != null:
			owner_body.call("_apply_carry_sway", delta)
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
# PROF5 WS-C: per-foot cache for the forced-plant second pass.
var _foot_pos_cache: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _foot_h_cache: Array[float] = [9.0, 9.0]
var _foot_desc_cache: Array[bool] = [false, false]
var _foot_ok_cache: Array[bool] = [false, false]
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
	var sway := _CarrySway.new()
	sway.name = "CarrySway"
	sway.owner_body = self
	sway.process_priority = 61 # after WeaponRig (60)
	add_child(sway)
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

## PROF4 WS-C: weapon-carry feed (physics rate, from HeroController).
## pose_w/aim_blend mirror WeaponRig so carry sway exists exactly
## while its static carry pose owns the arms, and never in aim.
func set_carry_state(weapon: int, pose_w: float, aim_blend: float) -> void:
	_carry_weapon = weapon
	_carry_pose_w = clampf(pose_w, 0.0, 1.0)
	_carry_aim = clampf(aim_blend, 0.0, 1.0)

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

## PROF5 WS-C: plant-lock target, clamped inside leg reach and pushed
## a touch outboard (wider step). An unclamped target up to 0.80 m
## behind the hero is beyond the leg's reach: IK straightened the
## knee and pointed the toe at the unreachable target, which is the
## straight/pointed/airborne read in the integration stills.
func _clamp_lock_pos(i: int, foot: Vector3, ground_y: float) -> Vector3:
	var rel := Vector3(foot.x - _hero.global_position.x, 0.0,
			foot.z - _hero.global_position.z)
	if _model_root != null:
		var fwd := -_model_root.global_transform.basis.z
		fwd.y = 0.0
		if fwd.length_squared() > 0.01:
			fwd = fwd.normalized()
			var right := Vector3(-fwd.z, 0.0, fwd.x)
			# PROF6 WS-C: narrow the step. PROF5 pushed locks
			# outboard (+ hip abduction) and lat_sep measured
			# 0.381 m — a wide, bow-legged read from behind.
			# Real brisk-walk step width puts each foot centre
			# ~0.08-0.13 m from the midline. Clamp the lateral
			# component inboard (keeping each foot on its own
			# side) and cap fore-aft reach inside leg length.
			# PROF8: wider minimum step width — feet locked
			# 0.04 m from midline merged into one square pair
			# of white heels from behind (lat_sep mean 0.218).
			var lat := clampf(rel.dot(right), -0.15, 0.15)
			# PROF11: asymmetric step width (left tracks wider
			# than right) so the heel pair never reads mirrored.
			lat = clampf(lat, 0.065, 0.13) if i == 1 \
					else clampf(lat, -0.17, -0.09)
			var fore := clampf(rel.dot(fwd), -0.50, 0.50)
			rel = right * lat + fwd * fore
	if rel.length() > 0.56:
		rel = rel.normalized() * 0.56
	return Vector3(_hero.global_position.x + rel.x,
			ground_y + ANKLE_H, _hero.global_position.z + rel.z)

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
	var min_foot_h := 99.0 # PROF4 WS-C: lowest sole above its ground
	for i in 2:
		var foot := _foot_world(i)
		var from := foot + Vector3(0.0, RAY_UP, 0.0)
		var to := foot - Vector3(0.0, RAY_DOWN, 0.0)
		var q := PhysicsRayQueryParameters3D.create(from, to, 1)
		q.exclude = [_hero.get_rid()]
		var hit := world.direct_space_state.intersect_ray(q)
		var want := 0.0
		_foot_planted[i] = false
		_foot_ok_cache[i] = false
		if not hit.is_empty() and _active and _grounded:
			var ground_y: float = (hit["position"] as Vector3).y
			var normal: Vector3 = hit["normal"]
			_foot_ground_y[i] = ground_y
			var height_above := foot.y - ANKLE_H - ground_y
			min_foot_h = minf(min_foot_h, height_above)
			_foot_pos_cache[i] = foot
			_foot_h_cache[i] = height_above
			_foot_ok_cache[i] = normal.y > 0.55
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
			_foot_desc_cache[i] = descending
			# PROF8: plant later (0.19 -> 0.13 m sole height).
			# Locking a still-swinging foot pulled it down into
			# long double support (lock2 0.48-0.59 of steady
			# frames) — both feet flat/square together.
			if not _foot_locked[i] and _foot_cooldown[i] <= 0.0 \
					and height_above < 0.070 and (descending # PROF11 later plant
					or height_above < 0.05 or _speed < 0.35) \
					and normal.y > 0.55 \
					and speed_fade > 0.03:
				_foot_locked[i] = true
				_foot_lock_t[i] = 0.0
				_foot_lock_pos[i] = _clamp_lock_pos(i, foot, ground_y)
				# PROF6: plant reads on the NEXT drawn frame at
				# 15 fps capture — influence floor at touchdown
				# instead of ramping from the swing value.
				_foot_influence[i] = maxf(_foot_influence[i], 0.65)
			if _foot_locked[i]:
				_foot_lock_t[i] += delta
				var behind := Vector2(_foot_lock_pos[i].x
						- _hero.global_position.x,
						_foot_lock_pos[i].z - _hero.global_position.z)
				# Stance duration by speed. PROF4 WS-C: walk lock
				# 0.34 -> 0.44 s and cooldown 0.24 -> 0.08 s. The
				# brisk-walk cycle is ~0.77 s with ~0.46 s stance;
				# releasing at 0.34 + 0.24 s cooldown left the foot
				# unlocked through late stance and the next
				# touchdown, so clip flight showed as both feet
				# airborne/pointed (integration 1.4/2.0 s frames).
				# Lock now spans stance; cooldown only covers the
				# visible swing arc before the next plant.
				# PROF9: stance lock 0.50 -> 0.42 s. Cycle ~0.7 s
				# at brisk walk, real stance ~0.42 s; the longer
				# lock held both feet planted flat through
				# passing (lock2 10/23 steady, 4/5 square).
				# PROF11: shorter + asymmetric stance (was 0.37
				# both) — lock2 measured 11/23 steady.
				var stance_dur := lerpf(0.255 if i == 0 else 0.235, # PROF12
						0.16, smoothstep(2.8, 6.0, _speed))
				if _speed < 0.35:
					stance_dur = 10.0 # idle: feet stay planted
				# PROF5 WS-C: release at 0.68 m behind (was 0.80,
				# beyond reach -> straight pointed leg); the
				# forced plant below guarantees the other foot is
				# down before this one lets go at walk speed.
				# PROF6 WS-C: lock overlap (double support). A
				# stance foot may not time-release at walk speed
				# until the other foot is locked down — timed
				# release into the clip's passing/flight pose is
				# exactly the both-soles-up still, even though
				# an ankle still read below the both_off line.
				# Hard release stays at 0.66 m behind (reach).
				var other_locked := _foot_locked[1 - i]
				# PROF10: also release when the other foot is
				# descending low toward touchdown — waiting for
				# its lock kept both heels planted flat together
				# (lock2 10/23 steady, the both-white-heels frames).
				var other_landing := _foot_desc_cache[1 - i] \
						and _foot_h_cache[1 - i] < 0.17 # PROF12 release earlier
				var timed_out := _foot_lock_t[i] > stance_dur \
						and (other_locked or other_landing
						or _speed > 3.3 \
						or _speed < 0.35 or behind.length() > 0.40) # PROF11
				if timed_out or behind.length() > 0.78 \
						or not _active or not _grounded:
					_foot_locked[i] = false
					_foot_cooldown[i] = lerpf(0.20, 0.06, # PROF11 swing arc visible # PROF9: swing arc stays visible before replant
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
				# PROF6 WS-C: flat foot frame for THIS rig. Toe
				# points along foot-bone local +Y (ToeBase rest
				# (0,0.074,0)), local +Z is up when flat, +X is
				# the side axis (+X rotation dorsiflexes). The
				# old Basis(right, normal, -fwd) was the Godot
				# identity frame — it pitched the planted shoe
				# ~90 deg (sole to camera) instead of laying it
				# flat on the road.
				# PROF7 WS-A heel-rise roll: late stance rolls
				# over the toe (target travels forward + rises,
				# tip plantarflexes capped) instead of the leg
				# straightening toward a flat unreachable target
				# and hard-releasing into the square both-soles
				# phase. Fades by jog where toe-off is ballistic.
				var behind_d := -(_foot_lock_pos[i]
						- _hero.global_position).dot(fwd)
				# PROF12 heel up before double support
				# PROF13 heel up through double support
				var roll_k := smoothstep(0.0, 0.18, behind_d) \
						* (1.0 - smoothstep(3.0, 4.2, _speed)) \
						* smoothstep(0.35, 1.2, _speed)
				# PROF8: heel-rise capped at walk toe-off
				# (~-17 deg tip, was -24 + pitch correction
				# stacking to -32 measured): sole presented
				# to camera is smaller, heel still rolls.
				# PROF10 stop stagger: as speed dies the lock
				# targets settle into a staggered stance (left
				# foot a touch forward, right back) instead of
				# the parallel pair; ramps with deceleration so
				# it reads as the settling step, not a slide.
				var idle_f := 1.0 - smoothstep(0.35, 1.2, _speed)
				# PROF11: stop stagger 0.10 -> 0.20 m total plus
				# lateral asymmetry (left foot wider/forward).
				var stagger := (0.17 if i == 0 else -0.13) * idle_f # PROF12
				var roll_pos := _foot_lock_pos[i] \
						+ fwd * (0.10 * roll_k + stagger) \
						+ right * ((-0.030 if i == 0 else 0.008) # PROF13 narrower stop
						* idle_f) \
						+ normal * (0.075 * roll_k) # PROF13 trailing heel clearly raised
				# PROF10 toe-out: natural foot yaw (more at the
				# stop) breaks the parallel white-heel pair.
				var toe_yaw := ((0.10 + 0.24 * idle_f) if i == 0
						else -(0.06 + 0.04 * idle_f)) # PROF12 asym
				tgt.global_transform = Transform3D(
						Basis(right, fwd, normal).rotated(
								normal, toe_yaw).rotated(
								right, -0.44 * roll_k), roll_pos) # PROF13 trailing heel up (tip basis dominates locked foot)
				planted_deltas.append(_foot_lock_pos[i].y - ANKLE_H
						- _hero.global_position.y)
		else:
			_foot_locked[i] = false
		_foot_influence[i] = move_toward(_foot_influence[i], want,
				20.0 * delta) # PROF6: plant fast at touchdown
		if _foot_ik[i] != null:
			(_foot_ik[i] as SkeletonIK3D).influence = \
					_foot_influence[i] * 0.98 \
					* (1.0 - 0.92 * _aim_stance)
	# PROF5 WS-C forced plant: at walk speed a real gait always has a
	# foot down. If neither foot is locked (both released / cooldown
	# overlap at the passing pose — the both-feet-airborne stills),
	# lock the lower descending foot now, ignoring its cooldown.
	if _active and _grounded and _speed > 0.35 and _speed < 3.3 \
			and not _foot_locked[0] and not _foot_locked[1] \
			and _aim_stance < 0.5:
		var bi := 0 if _foot_h_cache[0] <= _foot_h_cache[1] else 1
		# PROF9: never re-lock a just-released foot (it is still
		# the lower one at toe-off, so forced plant undid every
		# release and both feet stayed flat/square). Prefer the
		# other foot when it is descending toward touchdown.
		if _foot_cooldown[bi] > 0.0 and _foot_h_cache[bi] >= 0.06 \
				and _foot_ok_cache[1 - bi] \
				and _foot_h_cache[1 - bi] < 0.16:
			bi = 1 - bi
		if _foot_ok_cache[bi] and _foot_h_cache[bi] < 0.16 \
				and (_foot_cooldown[bi] <= 0.0
				or _foot_h_cache[bi] < 0.06) \
				and (_foot_desc_cache[bi] or _foot_h_cache[bi] < 0.10):
			_foot_locked[bi] = true
			_foot_lock_t[bi] = 0.0
			_foot_cooldown[bi] = 0.0
			_foot_lock_pos[bi] = _clamp_lock_pos(bi,
					_foot_pos_cache[bi], _foot_ground_y[bi])
			_foot_planted[bi] = true
			var tgt2 := _foot_target[bi] as Marker3D
			var fwd2 := -_model_root.global_transform.basis.z \
					if _model_root else Vector3.FORWARD
			fwd2.y = 0.0
			fwd2 = fwd2.normalized() if fwd2.length_squared() > 0.01 \
					else Vector3.FORWARD
			var right2 := Vector3(-fwd2.z, 0.0, fwd2.x)
			var toe_yaw2 := 0.05 * (1.0 if bi == 0 else -1.0)
			tgt2.global_transform = Transform3D(
					Basis(right2, fwd2, Vector3.UP).rotated(
							Vector3.UP, toe_yaw2),
					_foot_lock_pos[bi])
			planted_deltas.append(_foot_lock_pos[bi].y - ANKLE_H
					- _hero.global_position.y)
			_foot_influence[bi] = maxf(_foot_influence[bi], 0.75)
			if _foot_ik[bi] != null:
				(_foot_ik[bi] as SkeletonIK3D).influence = \
						_foot_influence[bi] * 0.98 \
						* (1.0 - 0.92 * _aim_stance)
	if not planted_deltas.is_empty() and _active and _grounded:
		# Pelvis settles toward the lower planted foot (step down /
		# slope), capped so a kerb never yanks the whole body.
		var lowest := planted_deltas[0]
		for d in planted_deltas:
			lowest = minf(lowest, d)
		want_pelvis = clampf(lowest * 0.55, -0.16, 0.04) * speed_fade \
				* (1.0 - _aim_stance)
	# PROF4 WS-C ground-hug: at walk speed a real gait always has a
	# foot down. Measured drawn pose: lowest ankle never below
	# 0.106 m (planted ankle = ANKLE_H 0.07), mean 0.124 — the clip
	# pelvis rides ~5 cm too high for the leg to reach the road, so
	# foot IK alone cannot plant and both shoes float. Dip the
	# pelvis by ~the measured gap (capped 9 cm) whenever the lower
	# foot reads above its ground; knees take the weight bend.
	# Fades out by jog, where flight is real; raycast ground per
	# foot keeps slopes/steps honest.
	if _active and _grounded:
		# PROF7 WS-A: STEADY settle, not a reactive hug. The old
		# min-foot-height hug dipped the pelvis up to 14 cm every
		# time a lock released and let it rise at the next plant —
		# a cyclic dip synced to one side = the limp Ashraf saw
		# (hips_h range 0.119 m in PROF6 metrics). With ANKLE_H at
		# the true joint height the clip plants on its own; only a
		# small constant walk settle + a capped step term remain.
		# Settle kept at idle/stop too (0.7) so the stopping
		# stills plant instead of floating square.
		var walk_k := (0.7 + 0.3 * smoothstep(0.35, 1.4, _speed)) \
				* (1.0 - smoothstep(3.0, 4.2, _speed))
		# PROF8: deeper steady settle (-0.018 -> -0.034):
		# stance ankle measured 0.11-0.15 m at passing, i.e.
		# the sole hovered 1-5 cm with a shadow gap. Weight
		# now sits into the planted leg; reactive term capped
		# lower so it cannot reintroduce the cyclic limp dip.
		var hug := -0.034 * walk_k \
				- 0.038 * (1.0 - smoothstep(0.35, 1.2, _speed)) # PROF13 idle knees bend, weight reads
		if min_foot_h > 0.01 and min_foot_h < 90.0:
			hug -= clampf(min_foot_h * 0.5, 0.0, 0.020) * walk_k
		want_pelvis = minf(want_pelvis, hug * (1.0 - _aim_stance))
	_pelvis_offset = lerpf(_pelvis_offset, want_pelvis,
			clampf(10.0 * delta, 0.0, 1.0))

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
var _arm_stride: float = 0.0 # PROF3 WS-C: arms lag the legs slightly (organic, not metronome-locked)
var _quad: float = 0.0 # PROF9 WS-A: quadrature phase (stride derivative), peaks at passing/midstance

func _process(delta: float) -> void:
	if _skeleton == null or not _active:
		return
	# Once per physics frame: bone offsets must never accumulate at
	# render rates above the physics/anim rate.
	var pf := Engine.get_physics_frames()
	if pf == _phys_frame:
		return
	# PROF3 WS-C: scale smoothing by ELAPSED physics steps, not one
	# tick per render call. At render rates below physics (30 fps
	# phones, movie capture) the old fixed pdt damped stride/arm
	# swing toward a stiff near-static pose. 60 fps: steps=1, same.
	var steps := clampi(pf - _phys_frame, 1, 12) if _phys_frame >= 0 else 1
	_phys_frame = pf
	var pdt := float(steps) / maxf(float(Engine.physics_ticks_per_second), 1.0)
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
	# PROF9 WS-A: quadrature phase. stride ~ A*sin(theta) peaks at
	# double support; its derivative peaks at passing (midstance),
	# when weight is fully over the stance foot. _quad > 0 while
	# stride rises through 0 = right foot swinging forward, LEFT
	# stance; _quad < 0 = right stance. Normalised by the measured
	# stride-velocity scale (amp 0.85, cycle ~0.7 s -> peak ~7.6/s).
	var quad_raw := clampf(((stride - _prev_stride) / pdt) / 6.5,
			-1.0, 1.0)
	_quad = lerpf(_quad, quad_raw, clampf(14.0 * pdt, 0.0, 1.0))
	_prev_stride = stride
	# PROF7 WS-A: block also runs at idle/stop (k~0 zeroes the gait
	# offsets) so the flat-foot pitch correction below can flatten
	# the Idle clip's -29 deg pointed toes in the stopping stills.
	if k > 0.01 or _speed < 1.2:
		# PROF8: arm-stride (lagged) updates before the spine so
		# torso counter-rotation can ride it — see Spine below.
		_arm_stride = lerpf(_arm_stride, stride,
				clampf(11.0 * pdt, 0.0, 1.0))
		# --- pelvis: yaw + obliquity (swing-side hip drops) -------
		# PROF3 WS-C: pelvis roll + lateral sway up — from the chase
		# camera roll/sway is what reads as weight shifting over the
		# stance foot; yaw alone was invisible and the torso read as
		# a stiff square (integration walk crop).
		# PROF7 WS-A: roll/yaw moderated — hips+spine roll summed
		# ~0.41 rad at stride peak on top of the clip's own roll,
		# the sideways lurch in f19/f21. Weight shift still reads
		# via sway + pelvis obliquity, without the limp lurch.
		# PROF9: pelvis obliquity rides stride AND quadrature —
		# swing-side hip drop is maximal at midstance (passing),
		# not zero there. Sign: stride>0 (right stance, left
		# swing starting) and _quad<0 (right midstance) both
		# drop the left hip, hence (stride - _quad).
		var idle_k0 := 1.0 - smoothstep(0.35, 1.2, _speed)
		# PROF10 stop: pelvis yawed/rolled onto one leg, not
		# square-on parallel (stop pelvis_roll measured 0.002).
		_add_offset("Hips", Vector3(0.0,
				-stride * 0.075 * k - 0.14 * idle_k0, # PROF12 stop yaw
				(stride * 0.050 - _quad * 0.088) * k # PROF11 quad
				* (1.0 - 0.5 * run_k) + 0.140 * idle_k0)) # PROF13 stop roll, weight leg
		# --- torso counter-rotation + shoulder roll (opposite
		# pelvis) + speed lean. The sprint clip + hero model lean
		# stack into a dive (hands near the ground in the before
		# strip); the spine counter-leans at sprint so the chest
		# stays up and the arms can pump, while walk/jog get the
		# small natural forward inclination.
		# PROF5 WS-C: walk lean 0.05 -> 0.15 rad total. Drawn-frame
		# measurement: clip spine cancels ~0.11 of it (lean_mean
		# ~0 deg at 0.11), so 0.15 lands a visible inclination.
		# 0.05 read as a stiff upright torso in every integration
		# still; a walking human inclines into the stride. Sprint
		# counter-lean unchanged.
		var lean := (0.33 + 0.06 * run_k
				- 0.34 * smoothstep(5.8, 8.7, _speed)) * k
		# SHOOTFIX WS-B error 8: stronger counter-rotation so the
		# shoulder line visibly works against the pelvis from the
		# chase (rear) camera, not just from the side.
		# PROF WS-B: counter-rotation + shoulder roll up again —
		# integration clip still read stiff from behind (arms as
		# straight sticks, shoulder line barely working).
		# PROF2 WS-B: counter-rotation/roll up again; rear view must
		# show the shoulder line working against the pelvis.
		# PROF5 WS-C: yaw/roll up ~15% more, and the late carry
		# layer re-adds its share after WeaponRig so the long-gun
		# Spine1 blend cannot erase the torso work.
		# PROF8: spine yaw/roll ride the LAGGED arm-stride, not
		# stride. With everything proportional to stride, the
		# passing pose (stride~0, twice per cycle) zeroed pelvis,
		# spine, arms and sway together — the square stiff
		# stills (walk f16/f22/f28). The lag keeps the shoulder
		# line working through passing, as a real torso does.
		var sp := _arm_stride
		# PROF9: yaw amps restored/up (PROF8 lag attenuated torso
		# yaw range 0.308 -> 0.211 rad, shoulder line barely
		# worked) and spine roll gets the quadrature counter-tilt
		# opposite the pelvis obliquity, so the shoulder line is
		# visibly tilted through passing instead of level/square.
		var qr := _quad * k * (1.0 - 0.5 * run_k)
		# PROF10 stop lean: idle clip leans back (stop lean
		# measured -8.7 deg); idle term brings the settle to a
		# slight natural inclination with yaw/roll asymmetry.
		var idle_lean := 0.44 * idle_k0 # PROF12 stop lean was -1.0 deg at 0.38
		# PROF11: stop spine yaw/roll ~x2.2, quad counter-roll up.
		_add_offset("Spine", Vector3(lean * 0.45 + idle_lean * 0.45,
				sp * 0.085 * k + 0.060 * idle_k0,
				-sp * 0.058 * k + qr * 0.050 - 0.048 * idle_k0))
		_add_offset("Spine1", Vector3(lean * 0.35 + idle_lean * 0.35,
				sp * 0.105 * k + 0.072 * idle_k0,
				-sp * 0.072 * k + qr * 0.062 - 0.060 * idle_k0))
		_add_offset("Spine2", Vector3(lean * 0.20 + idle_lean * 0.20,
				sp * 0.085 * k + 0.060 * idle_k0,
				-sp * 0.088 * k + qr * 0.075 - 0.066 * idle_k0))
		# --- arms: opposite-leg swing, bent elbows, relaxed hands.
		# Walk clip elbows measured near-straight (mean ~154 deg);
		# a constant bend + extra fold as the arm comes forward is
		# what reads human. Run pumps from the shoulder with the
		# elbow held ~90 deg. Slight abduction keeps hands off the
		# thighs (no stiff straight arms pinned to the sides).
		# PROF5 WS-C: arm-stride lag updates unconditionally — the
		# late carry layer reads it even when this boost is faded.
		# PROF8: abduction/elbow presence kept at the stop
		# (idle_k) — aw faded to 0 with speed, so stopping
		# arms pinned inside the torso silhouette (left hand
		# lat 0.135 m, hidden; f31-35). Swing still scales
		# with k via as_ decaying to ~0 at standstill.
		var idle_k := 1.0 - smoothstep(0.35, 1.2, _speed)
		var aw := _arm_swing_weight * maxf(k, 0.80 * idle_k) # PROF9: stop arms clear of torso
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
			# PROF3 WS-C: integration walk still read stiff/jog-like
			# from behind — hands hovered at the hips because the
			# constant 0.72 rad elbow fold carried the forearms in
			# front and ate the fore-aft hand travel. Natural walk:
			# near-straight hanging arms (small elbow bend that only
			# deepens as the hand comes forward), a bigger shoulder
			# arc biased slightly behind midline so hands visibly
			# pass BEHIND the thighs, abduction breathing wider, and
			# the whole arm swing lagging the legs a beat.
			# PROF5 WS-C: that arc overshot — it stacks on the
			# clip's own arm swing (WalkFast amplifies arms x1.40),
			# so the free left arm waved up beside the head at
			# stride peak (integration 0.7 s). Boost is now a
			# moderator, not a second swing: amp 0.64 -> 0.40,
			# elbow fold trimmed (drawn hand_y_max 1.32 m at the
			# first tuning — forearm folded up like a wave),
			# shoulder drive 0.22 -> 0.10, abduction breathing
			# narrowed. Hand stays at hip height, fore-aft travel
			# still reads opposite the leg.
			var as_ := _arm_stride
			# PROF7 WS-A: amp down + left trimmed — the clip's
			# left arm already swings 0.66 m vs right 0.47 m
			# (FK), amplified x1.40 in the variant; stacking a
			# symmetric 0.43 boost made the left arm wave/stick
			# out (hand_lat max 0.412 m) while the right hung.
			var amp := lerpf(0.38, 0.40, run_k)
			var bias := lerpf(-0.16, 0.20, run_k) # walk hands trail behind midline; run carries in front
			# PROF6 WS-C: abduction breathing carries the
			# FORWARD hand outboard of the torso silhouette —
			# from the chase camera a forward arm pinned to
			# the ribs is invisible, which is why the left
			# swing read weak/hidden in integration stills.
			# PROF8: forward hand must clear the torso
			# silhouette from behind (half-width ~0.23 m;
			# forward hand_lat measured 0.15-0.17 = hidden).
			# Abduction floor up and forward bonus x3: the
			# elbow/hand ride outboard through the forward
			# half of the swing, opposite arm visible in
			# every phase, not only when trailing.
			var abd := lerpf(0.175, 0.13, run_k)
			# PROF10: forward abduction up again, left most —
			# left hand still hidden 10/23 steady, 4/6 square
			# (hand_lat square 0.199 vs torso half-width ~0.23).
			# PROF13 small boost (unarmed already clear)
			var abd_l := abd + 0.27 * maxf(as_, 0.0) \
					+ 0.08 * maxf(-as_, 0.0) + 0.07 * idle_k # PROF11
			var abd_r := abd + 0.19 * maxf(-as_, 0.0) \
					+ 0.06 * maxf(as_, 0.0) - 0.02 * idle_k # PROF11 asym stop
			# PROF9: left boost trimmed harder (0.88 -> 0.55) and
			# biased back — the clip's left swing is already the
			# large one; stacking drove the forward hand to
			# hand_fwd ~0.6 m inside the torso silhouette where
			# Z-abduction cannot carry it outboard (PROF8 metric
			# got worse). Shorter forward reach + deeper elbow
			# fold keeps the hand beside the thigh, visible.
			_add_offset("LeftArm", Vector3(as_ * amp * 0.48 * aw
					+ (bias - 0.10) * aw, 0.0, abd_l * aw))
			_add_offset("RightArm", Vector3(-as_ * amp * 0.96 * aw + bias * aw,
					0.0, -abd_r * aw))
			_add_offset("LeftShoulder", Vector3(as_ * 0.09 * aw,
					0.0, as_ * 0.06 * aw))
			_add_offset("RightShoulder", Vector3(-as_ * 0.09 * aw,
					0.0, as_ * 0.06 * aw))
			var elbow_base := lerpf(0.20, 0.48, run_k) # relaxed hanging elbow at walk
			var elbow_swing := lerpf(0.34, 0.30, run_k) # PROF9: forward elbow folds, hand stays visible beside torso
			# PROF9: forearm rides OUTBOARD as the arm comes
			# forward (was -0.07/+0.07 inboard, tucking the
			# forward hand behind the torso from the chase cam).
			# PROF10: forearm outboard harder forward; stop
			# elbows asymmetric (left folded more than right).
			_add_offset("LeftForeArm", Vector3(
					(elbow_base + elbow_swing * maxf(as_, 0.0)
					+ 0.22 * idle_k) * aw, # PROF11 stop elbow asym
					0.0, (0.02 + 0.24 * maxf(as_, 0.0)) * aw)) # PROF13 forearm outboard
			_add_offset("RightForeArm", Vector3(
					(elbow_base + elbow_swing * maxf(-as_, 0.0)
					- 0.08 * idle_k) * aw, # PROF11
					0.0, -(0.02 + 0.16 * maxf(-as_, 0.0)) * aw))
			# Relaxed wrist: slight droop, lagging the swing.
			_add_offset("LeftHand", Vector3((-0.14 + 0.26 * as_) * aw,
					0.0, 0.08 * aw))
			_add_offset("RightHand", Vector3((-0.14 - 0.26 * as_) * aw,
					0.0, -0.08 * aw))
		# --- legs: swing knee fold + soft stance knee + heel-toe --
		for i in 2:
			var leg := "LeftLeg" if i == 0 else "RightLeg"
			var thigh := "LeftUpLeg" if i == 0 else "RightUpLeg"
			var foot := "LeftFoot" if i == 0 else "RightFoot"
			var sgn := -1.0 if i == 0 else 1.0
			# PROF2 WS-B sole-lift cap: at walk speed the clip
			# lifts the swing sole ~0.35 m with flight frames
			# (jog read). Pull the thigh back as the foot rises
			# past ~0.22 m so the sole skims; fades out by jog
			# where flight is real. Measured pre-offset each
			# frame, so it cannot accumulate.
			var walk_k := 1.0 - smoothstep(3.0, 4.2, _speed) # PROF3: cap covers brisk walk (2.70) too
			# PROF4 WS-C: cap starts lower (0.12 m) and pulls
			# harder — integration walk still showed high,
			# pointed swing feet at brisk walk.
			var lift_excess := clampf((foot_h[i] - 0.12) / 0.10,
					0.0, 1.0) * walk_k
			# Sign measured in run 1: rotating the thigh BACK
			# raised the sole further (foot hangs below/behind
			# the hip pivot in swing); forward rotation brings
			# the leg toward vertical and lowers the sole.
			# PROF5 WS-C: slight hip abduction (Z, mirrored like
			# the arms) so the legs track a natural step width
			# instead of scissoring close together.
			# PROF6: hip ADDUCTION (was +0.055 abduction) —
			# swing foot tracks toward the midline for the
			# narrower step; stance foot is placed by the
			# inboard-clamped lock target.
			# PROF10 stop stagger in the thigh too (IK keeps
			# the foot planted, so this becomes knee asymmetry).
			# PROF11: stop thigh stagger/yaw up (tip-basis
			# toe-out measured ~0 deg drawn; pose yaw is the
			# channel that reaches the leg).
			_add_offset(thigh, Vector3(sgn * stride * 0.04 * k
					+ lift_excess * 0.40 * k
					+ (0.28 if i == 0 else -0.20) * idle_k0, # PROF13 stop stagger in thigh
					(0.21 if i == 0 else -0.11) * idle_k0,
					(-0.015 if i == 0 else 0.015) * k
					+ (0.085 if i == 0 else -0.045) * idle_k0)) # PROF12 knees out, not knock-kneed
			# Swing: foot lifted and travelling forward -> fold the
			# knee so the toe clears and the shin hangs naturally
			# instead of the leg swinging as one stiff plank.
			# PROF9: gates recalibrated to ANKLE height (measured
			# max 0.228 m steady; old (foot_h-0.16)/0.22 gate
			# peaked at 0.27, so the swing knee barely folded and
			# the passing leg read as a straight plank parallel
			# to the stance leg).
			var swing := clampf((foot_h[i] - 0.10) / 0.08, 0.0, 1.0) \
					* clampf(_foot_fwd_vel[i] / 1.6, 0.0, 1.0)
			# Passing fold: swing foot beside the stance leg
			# (|foot_fwd| small, lifted) is where knee flexion
			# peaks in a real gait — break the parallel pair.
			var passing_fold := clampf(1.0 - absf(foot_fwd[i]) / 0.20,
					0.0, 1.0) * clampf((foot_h[i] - 0.09) / 0.07,
					0.0, 1.0) * clampf(_foot_fwd_vel[i] / 1.2, 0.0, 1.0)
			# Stance: foot low under/behind the body -> soft knee.
			# PROF5 WS-C: stance knee 0.05 -> 0.16 and walk swing
			# fold 0.04 -> 0.20 — legs read as straight planks in
			# the integration stills; a loaded knee is never
			# locked straight and the swing shin folds under.
			var stance := clampf((0.14 - foot_h[i]) / 0.06, 0.0, 1.0) # PROF9 ankle-scale gate
			# PROF7 WS-A early-swing fold: foot low + well behind
			# (toe-off) folded neither by stance nor swing gates,
			# so the leg trailed straight and pointed — the
			# square-phase straight legs. Fold through toe-off
			# into swing like a real knee.
			var toeoff_fold := smoothstep(0.25, 0.55, -foot_fwd[i]) \
					* (1.0 - smoothstep(0.28, 0.48, foot_h[i])) \
					* (1.0 - run_k)
			# PROF8: stance-knee offset 0.22 -> 0.08 rad. It
			# stacked on clip+IK bend (stance knee measured
			# 33-43 deg) shortening leg reach so the planted
			# ankle hovered 0.11-0.15 m, while thigh-forward/
			# shin-back cancelled into a straight vertical
			# silhouette. Weight bend now comes from the
			# deeper pelvis settle + IK reaching the plant.
			# Stance term keeps 0.55 presence at the stop so
			# stopping legs are soft, not locked straight.
			# PROF12 relaxed leg bent at stop
			var knee := (0.10 * stance
					+ (0.85 if i == 0 else 0.18) * stance * idle_k0) \
					* maxf(k, 0.85 * idle_k) \
					+ (lerpf(0.48, 0.42, run_k) * swing
					+ 0.30 * passing_fold
					+ 0.34 * toeoff_fold) * k
			_add_offset(leg, Vector3(-knee, 0.0, 0.0))
			# Heel-toe: dorsiflex through swing (toe up for heel
			# strike), plantarflex at toe-off (foot behind, low).
			# PROF5 WS-C: toe-off -0.38 -> -0.20 and gated to a
			# truly low, well-behind foot — the old gate fired on
			# both feet at the passing pose (both pointed).
			# Swing dorsiflexion up so the toe clears toe-up.
			# PROF6 WS-C: CLOSED-LOOP foot pitch. Open-loop
			# offsets could not cancel the clip's -57..-69 deg
			# plantarflexion, so both soles faced the chase
			# camera in stills while ankle metrics said
			# "planted". Measure the drawn toe pitch
			# (ankle->ToeBase) and rotate the foot bone to a
			# phase target: flat (0) in stance, heel-rise
			# toe-off capped at -0.48 rad only well behind
			# and low, toe-up +0.14 rad through swing.
			# +X dorsiflexes on this rig. Pose is reset by
			# the AnimationTree each physics step and this
			# layer runs once per physics frame, so the
			# correction cannot accumulate.
			var toe_name := "LeftToeBase" if i == 0 else "RightToeBase"
			var toe_idx := _skeleton.find_bone(toe_name)
			if toe_idx >= 0:
				var ank_w := _foot_world(i)
				var toe_w := _skeleton.global_transform \
						* _skeleton.get_bone_global_pose(toe_idx).origin
				var d := toe_w - ank_w
				var measured := atan2(d.y,
						maxf(Vector2(d.x, d.z).length(), 0.001))
				# PROF8: mid-swing toe slightly DOWN (-0.12
				# rad), dorsiflexing only in late swing as
				# the foot comes forward for heel strike.
				# The old +0.14 toe-up through all swing
				# presented the white sole to the chase
				# camera on every step — half of the
				# both-soles read. Toe-off cap -0.40 -> -0.30
				# and gated further behind, matching the
				# gentler IK heel-roll above.
				# PROF9: ankle-scale swing gate + real mid-swing
				# toe-down (-0.26 rad). PROF8 square phase: both
				# feet flat 5/5, pitch diff 4.2 deg — two white
				# heels side by side. A passing swing foot hangs
				# toe-down with the heel raised; dorsiflexion is
				# only for heel strike, late and well forward.
				# PROF12: swing toe-down also when the foot is
				# travelling forward fast just above plant
				# height (passing), but never for a locked
				# stance foot — level-heel stills were the
				# passing foot hanging flat at ankle ~0.10 m.
				var swing_k := maxf(smoothstep(0.115, 0.165, foot_h[i]),
						smoothstep(0.082, 0.122, foot_h[i])
						* clampf(_foot_fwd_vel[i] / 1.3, 0.0, 1.0)
						* (0.0 if _foot_locked[i] else 1.0))
				var late_k := smoothstep(0.02, 0.22, foot_fwd[i]) \
						* swing_k
				var desired := lerpf(0.0, -0.35 if i == 0 else -0.31, swing_k) # PROF12 asym toe-down
				desired = lerpf(desired, 0.02, late_k)
				# PROF11 earlier toe-off
				var toeoff_k := smoothstep(0.08, 0.26, -foot_fwd[i]) \
						* (1.0 - smoothstep(0.16, 0.26, foot_h[i]))
				desired = lerpf(desired, -0.42 if i == 0 else -0.38, toeoff_k) # PROF13 heel rises before double support
				# PROF13 relative-stagger trailing floor: in double
				# support / first accelerating frame the trailing
				# foot sat flat (-5..-10 deg) beside the planted
				# heel. A low foot clearly behind its pair is in
				# heel-rise by definition; floor its pitch so the
				# pair never reads level both-flat. Passing (feet
				# level) and the forward foot are untouched.
				var behind_rel := foot_fwd[1 - i] - foot_fwd[i]
				var trail_k := smoothstep(0.04, 0.16, behind_rel) \
						* clampf((0.20 - foot_h[i]) / 0.08, 0.0, 1.0) \
						* smoothstep(0.8, 1.6, _speed)
				desired = minf(desired, -0.34 * trail_k)
				var corr := clampf(desired - measured, -1.7, 1.7)
				# PROF7 WS-A: keep flat-foot correction through
				# the stop — the Idle clip points both toes
				# -29 deg and k faded out as speed dropped,
				# giving the f31 square both-soles still.
				var pitch_k := maxf(k, 0.85
						* (1.0 - smoothstep(0.35, 1.2, _speed)))
				var pitch_w := pitch_k * (1.0 - 0.65 * run_k) \
						* (1.0 - 0.5 * _aim_stance)
				_add_offset(foot, Vector3(corr * pitch_w, 0.0, 0.0))
	# --- pelvis height: foot-IK settle + gait bob + lateral sway --
	# Bob from stride shape: lowest at double support (feet apart,
	# |stride| max), highest at passing — synced by construction.
	var hips_idx := _skeleton.find_bone("Hips")
	if hips_idx >= 0:
		var scale_y := _skeleton.global_transform.basis.get_scale().y
		# PROF7 WS-A: +stride term cancels the clip's 1x bob
		# asymmetry (hips peak in left stance, trough in right
		# stance — FK 1.132 vs 1.076 unscaled), the vertical
		# half of the limp. Normal 2x bob stays in the |stride|
		# term and the clip (variant hips_amp now 0.50).
		# PROF8: passing DIP instead of peak — clip hips peak
		# at passing (hips_h 0.96 vs 0.915 double support,
		# range 0.086 m) lifting the stance sole off its
		# shadow exactly in the square phase. Counter it so
		# pelvis height stays planted through passing; run
		# bob (real flight) unchanged.
		var bob := (lerpf(-(1.0 - absf(stride)) * 0.014 - 0.004,
				(0.5 - absf(stride)) * 0.055, run_k)
				+ stride * 0.020 * (1.0 - run_k)) * k
		var pos := _skeleton.get_bone_pose_position(hips_idx)
		pos.y += (_pelvis_offset + bob) / maxf(scale_y, 0.01)
		# Weight shifts over the stance foot (hip sway). The
		# armature is Y-flipped (model faces -Z), so skeleton
		# local +X is the character's LEFT: shift -X for right
		# stance (stride > 0). Measured: wrong sign anti-correlated
		# with stance at walk.
		# PROF9: weight shift peaks at MIDSTANCE (passing), not
		# double support: sway was -stride*0.050 = zero at
		# passing (measured sway_abs 0.014 in square phase).
		# _quad > 0 = left stance -> shift +X (skeleton local
		# +X is character left); stride term keeps double-
		# support shift toward the new stance foot.
		_sway_x = lerpf(_sway_x,
				-(stride * 0.028 - _quad * 0.060) * k # PROF11 weight shift at passing
				* (1.0 - 0.4 * run_k)
				+ 0.085 * (1.0 - smoothstep(0.35, 1.2, _speed)), # PROF13 stop weight on one leg
				clampf(16.0 * pdt, 0.0, 1.0))
		pos.x += _sway_x / maxf(scale_y, 0.01)
		_skeleton.set_bone_pose_position(hips_idx, pos)
	_update_head(delta, stride, k)
	for i in 2:
		if _hand_weight[i] > 0.01 and _hand_target[i] != null:
			_solve_hand(i, (_hand_target[i] as Marker3D).global_position,
					_hand_weight[i])

## PROF4 WS-C: stride-synced weapon-carry sway, applied by the late
## child node AFTER WeaponRig's static carry blend (priority 61 > 60).
## _arm_stride > 0 <=> right foot forward, so the right (gun) arm
## swings BACK, opposite its leg — the natural carry counter-swing
## the static blend erased. Fades to zero in aim (grip alignment
## untouched), seated/swim/airborne (via _active/_grounded), and
## scales down at jog/sprint where the carry tightens up.
func _apply_carry_sway(delta: float) -> void:
	if _skeleton == null:
		return
	var pf := Engine.get_physics_frames()
	if pf == _carry_phys_frame:
		return
	_carry_phys_frame = pf
	var want := 0.0
	if _active and _grounded and _carry_weapon != 0:
		want = _carry_pose_w * (1.0 - _carry_aim)
	# PROF5 WS-C: sway returns fast after aim release (6 -> 11/s)
	# and gait presence ramps earlier — the closing rifle walk
	# starts from aim at speed 0 and the old lag read as a static
	# right arm for the first stride or two.
	_carry_k = move_toward(_carry_k, want, 11.0 * delta)
	# PROF8: carry presence kept at the stop (0.5 floor) so
	# gun-arm/support elbows stay outboard in the settle
	# instead of collapsing square into the torso (f31-35,
	# closing-walk stop). Still zero in aim via _carry_k.
	var k := maxf(smoothstep(0.25, 1.6, _speed),
			0.5 * (1.0 - smoothstep(0.35, 1.2, _speed)))
	var ck := _carry_k * k
	if ck < 0.01:
		return
	var run_k := smoothstep(3.4, 8.0, _speed)
	var amp_k := ck * (1.0 - 0.35 * run_k)
	var as_ := _arm_stride
	if _carry_weapon in [2, 3, 5]:
		# Long gun, two hands on it: both arms ride the stride in
		# the SAME direction (hands stay on the gun, which is
		# parented to the right hand; WeaponRig's support IK
		# re-pins the left hand to the moved gun next frame), plus
		# the spine counter-rotation/roll/lean WeaponRig's Spine1
		# carry blend erased — torso visibly works against the
		# pelvis again.
		# PROF5 WS-C: amp 0.17 -> 0.32 — at 0.17 the closing
		# rifle walk still read as a straight static right arm
		# at the hip. Elbow/shoulder drive up with it.
		# PROF8: elbow-out floors (0.04 -> 0.11) — support
		# hand_lat measured mean 0.171 m, inside the torso
		# silhouette, so the left arm vanished in closing
		# walk square phases (f140-156). Sway amp up a touch.
		# PROF9: elbow-out floors 0.11 -> 0.16 (closing walk
		# square phases f142-156, support arm hidden) and
		# quadrature spine counter-roll below.
		# PROF10: elbow-out floors 0.16 -> 0.22 (support elbow
		# lat measured 0.058 steady / 0.007 stop — pinned to
		# the midline, arm hidden behind the torso).
		_add_offset("RightArm", Vector3(-as_ * 0.36 * amp_k, 0.0,
				-(0.28 + 0.05 * as_) * amp_k)) # PROF13 elbow-out
		_add_offset("LeftArm", Vector3(-as_ * 0.36 * amp_k, 0.0,
				(0.28 + 0.05 * as_) * amp_k)) # PROF13 support elbow clear of torso
		_add_offset("RightForeArm", Vector3(
				0.10 * maxf(-as_, 0.0) * amp_k, 0.0, 0.0))
		_add_offset("LeftForeArm", Vector3(
				0.10 * maxf(-as_, 0.0) * amp_k, 0.0, 0.0))
		_add_offset("Spine1", Vector3(0.050 * amp_k,
				as_ * 0.065 * amp_k,
				-as_ * 0.052 * amp_k + _quad * 0.048 * amp_k))
		_add_offset("Spine2", Vector3(0.040 * amp_k,
				as_ * 0.055 * amp_k,
				-as_ * 0.064 * amp_k + _quad * 0.058 * amp_k))
		_add_offset("RightShoulder", Vector3(-as_ * 0.14 * amp_k,
				0.0, as_ * 0.08 * amp_k))
		_add_offset("LeftShoulder", Vector3(-as_ * 0.14 * amp_k,
				0.0, as_ * 0.08 * amp_k))
	else:
		# Pistol/bat: gun arm counter-swings opposite the right leg
		# (hand + gun travel fore-aft ~0.25 m at walk), elbow folds
		# a touch as it comes forward, shoulder rolls with it. The
		# free left arm already swings in the main layer; extra
		# abduction breathing here moves its hand outboard of the
		# torso silhouette so the swing reads from the chase camera
		# (integration: left swing barely visible from behind).
		_add_offset("RightArm", Vector3(-as_ * 0.30 * amp_k, 0.0,
				-(0.05 + 0.07 * as_) * amp_k))
		_add_offset("RightForeArm", Vector3(
				0.12 * maxf(-as_, 0.0) * amp_k, 0.0, 0.04 * amp_k))
		_add_offset("RightShoulder", Vector3(-as_ * 0.14 * amp_k,
				0.0, as_ * 0.08 * amp_k))
		# PROF5 WS-C: free-arm abduction breathing trimmed
		# (0.09/0.08 -> 0.05/0.05) with the main-layer amp cut —
		# together they were the left-arm wave.
		# PROF6: free arm also gets a fore-aft boost here and
		# real abduction so its swing clears the torso from
		# behind (main layer alone read hidden).
		# PROF8: free-arm forward clearance x3 (see main
		# layer) so the forward left hand clears the torso
		# from behind instead of hiding for half the cycle.
		# PROF13: hiddenL regression isolated to this carry path
		# (unarmed hiddenL 0/23, pistol carry 6/23 prof12) — free
		# arm abduction + forearm outboard up so the forward hand
		# clears the torso silhouette in pistol carry too.
		_add_offset("LeftArm", Vector3(as_ * 0.08 * amp_k, 0.0,
				(0.16 + 0.30 * maxf(as_, 0.0)
				+ 0.06 * maxf(-as_, 0.0)) * amp_k))
		_add_offset("LeftForeArm", Vector3(0.0, 0.0,
				(0.04 + 0.14 * maxf(as_, 0.0)) * amp_k))
		_add_offset("LeftShoulder", Vector3(as_ * 0.08 * amp_k,
				0.0, as_ * 0.07 * amp_k))
		# Torso sway the static carry read lacked: shoulder line
		# rolls/yaws against the pelvis through the stride, with
		# the walk lean re-added after WeaponRig (PROF5).
		_add_offset("Spine1", Vector3(0.050 * amp_k,
				as_ * 0.045 * amp_k,
				-as_ * 0.048 * amp_k + _quad * 0.048 * amp_k))
		_add_offset("Spine2", Vector3(0.040 * amp_k,
				as_ * 0.052 * amp_k,
				-as_ * 0.064 * amp_k + _quad * 0.058 * amp_k))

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
		_add_offset("Head", Vector3(-0.06 * k, -stride * 0.05 * k,
				-stride * 0.018 * k))
	# PROF11: stop head turn/tilt — a square-on head completed
	# the parallel mannequin read at the settle.
	var idle_h := 1.0 - smoothstep(0.35, 1.2, _speed)
	if idle_h > 0.01 and _look_weight <= 0.001:
		_add_offset("Neck", Vector3(0.03, 0.10, 0.03) * idle_h)
		_add_offset("Head", Vector3(0.05, 0.20, 0.06) * idle_h)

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
