class_name HeroControllerV3
extends CharacterBody3D

const _AnimGraph := preload("res://Scripts/Animation/CharacterAnimGraph.gd")
const _ProceduralBody := preload("res://Scripts/Animation/ProceduralBody.gd")

## Independent Third-Person Human Hero Controller (CharacterBody3D).
## Features natural velocity/gravity jump arc (anticipation -> airborne -> landing recovery),
## SpringArm3D camera anti-clipping, and real-bone seated motorcycle pose.

enum JumpPhase {
	NONE,
	ANTICIPATION,
	AIRBORNE,
	LANDING
}

@export var hero_scene_path: String = "res://Assets/Heroes/GTA_Male_Hero.glb"
@export var model_scale: float = 0.90 # Scales ~2.04m GLB to ~1.84m realistic human height
# Polish2 item1 (Ashraf: walk unrealistic, jump wrong, player slow).
# Round 1 numbers were textbook but the FEEL was wrong, measured why:
# jog 4.3 on the raw Run clip = 5.2 steps/s with a 0.83 m stride (legs
# churning, ground crawling), sprint 7.8 steps/s, arm swing 0.26 m, no
# forward lean. Fix is stride length, not just playback rate: runtime
# stride-amplified clip variants (below) give a 1.22 m jog stride at
# 4.8 steps/s. Gaits: walk 3.0 (partial tilt), default JOG 5.8,
# sprint 8.8. Jump pose bone signs were INVERTED vs the measured
# seated convention (thigh forward = +X, knee fold = -X) — legs kicked
# backward with hyperextended knees; poses rebuilt + blended below.
# Program 3 A3 (Ashraf: still not fast; jump short/funny): gaits raised
# again WITH longer strides (variant amps below), jump apex ~0.87 m.
# WS-A anim overhaul: gaits lowered to speeds the mocap clips can
# actually foot-sync (old 3.2/7.0/10.6 forced a flat 2.15x timescale
# = 6.4 steps/s sprint churn + skating, the robotic look). With
# stride-amplified variants + speed anchors cadence is walk ~2.0,
# jog ~3.1, sprint ~4.6 steps/s and feet plant. FOV/camera/lean
# sell the speed; sprint 9.0 m/s is still 32 km/h.
# MOVEMENT-FIX 2026-12-27 (Ashraf: hero walks like disabled): pure
# Mixamo clips only for unarmed locomotion (mix/Walk native 1.67,
# mix/Run native 4.44 m/s). Gameplay speeds lowered to what the
# pure clips foot-sync at human cadence (TS = speed/native):
# walk 1.9 (TS 1.14), brisk full-tilt 2.3 (TS 1.38, pure Walk),
# jog 4.6 (TS 1.04), sprint 7.0 (TS 1.58). Naturalness over speed.
@export var walk_speed: float = 1.9
@export var brisk_walk_speed: float = 2.3
@export var jog_speed: float = 4.6
@export var run_speed: float = 7.0
@export var crouch_speed: float = 1.7
# FIX WS-A jump feel: snappier arc (apex ~0.83 m, air ~0.61 s vs
# 0.87 m / 0.68 s floaty), fall clearly faster than rise.
@export var jump_velocity: float = 4.9
@export var gravity: float = 14.5 # rise gravity; fall multiplied below
@export var fall_gravity_mult: float = 1.5
@export var turn_speed: float = 22.0

# Locomotion sync (Phase 6): measured native ground speeds of the in-place
# Mixamo clips (hero_audit.md §2.3 — Walk ≈1.70 m/s, Run ≈2.27 m/s).
# Playback scale = actual horizontal speed / native clip speed, so the
# feet track the ground instead of skating. Gameplay speeds are unchanged.
const WALK_CLIP_NATIVE_SPEED := 1.70
const RUN_CLIP_NATIVE_SPEED := 2.27
# Effective native speeds of the stride-amplified variants, from the
# measured foot excursion (native = 2*excursion/clip_len, verified on
# the raw clips: Walk 2*0.908/1.067=1.70, Run 2*0.848/0.733=2.31).
# Filled from test_polish2_item1.gd probe output.
const WALKFAST_NATIVE_SPEED := 2.23 # A3 amp 1.34, excursion measured in harness
const JOG_NATIVE_SPEED := 3.69 # A3 amp 1.78
const SPRINT_NATIVE_SPEED := 4.02 # A3 amp 2.02
const WALK_SCALE_MIN := 0.65
const WALK_SCALE_MAX := 1.60
const RUN_SCALE_MIN := 0.65
const RUN_SCALE_MAX := 2.55 # sprint cap: cadence ~6.7 steps/s max
# WS-A weight/momentum: old 58/74 m/s^2 reached jog in 0.12 s and
# stopped in 0.07 s (measured) — instant velocity, the core of the
# robotic feel. Now launch is eager then tapers (curve in physics),
# stops take a settling step, reversals scrub through an arc.
const GROUND_ACCEL := 15.5
const GROUND_DECEL := 30.0
const AIR_ACCEL := 10.0 # steerable in air, momentum mostly preserved
const TERMINAL_FALL_SPEED := 26.0
const COYOTE_TIME := 0.09
const JUMP_BUFFER_TIME := 0.16
const JUMP_ANTICIPATION_TIME := 0.09
const LANDING_TIME := 0.20 # WS-A recovery base; scales with impact, movement never fully blocked

## Late-process camera rig: runs at priority 90, after MeleeSystem's
## shake writer (55), so nothing can zero the camera into the hero.
class _CamRig:
	extends Node3D
	var hero: Node = null
	func _process(delta: float) -> void:
		if hero != null and is_instance_valid(hero):
			hero.call("_update_hero_camera", delta)

var model_root: Node3D
var camera_pivot: Node3D
var spring_arm: SpringArm3D
var camera: Camera3D
var _col_shape: CollisionShape3D
var _anim_player: AnimationPlayer
var _skeleton: Skeleton3D
## Phase 1 WS-B: AnimationTree graph (BlendSpace2D locomotion +
## upper-body aim/shoot layer + full-body one-shots). Owns the pose
## on foot; deactivated for seated/presentation pose blends and swim,
## where the legacy AnimationPlayer/pose paths run unchanged.
var anim_graph = null # CharacterAnimGraph (preloaded)
var _graph_model_inst: Node3D = null
var _current_anim: String = ""

var control_enabled: bool = true
var is_seated: bool = false
## WS-B carfix: which seated pose is authoritative while seated
## ("car"/"bike"/"scooter"/"" = presentation sequence owns the pose).
## Re-applied every physics frame in _physics_process: with the
## AnimationTree off, additive per-frame bone offsets from overlay
## systems (InteractionAnim driving/entering, ProceduralBody pelvis)
## otherwise ACCUMULATE on the static pose — the torso twisted up
## through the car roof while driving and the legs stayed locked
## straight through the door while entering (car_enter_natural.mp4).
var _seated_pose_kind: String = ""
# WS-B natural2: hand-IK targets (door handle/frame, wheel grips) +
# live steering feed for seated wheel work. Targets are world-space,
# set per-frame by HeroStateController during enter/exit; wheel grips
# are solved here from the steering angle so both hands stay on the
# rim and rotate with it (matching the cockpit wheel's 0.75 rad lock).
var _hand_ik_targets: Dictionary = {} # side -> [world_pos, weight]
var _presentation_pose_owned: bool = false # pose blends own bones; walk clip must not restart
var _car_steer: float = 0.0
var _car_steer_smooth: float = 0.0
var _car_seat_sink: float = 0.06
var jump_phase: int = JumpPhase.NONE
var _jump_timer: float = 0.0
var _coyote_timer: float = 0.0
var _jump_buffer_timer: float = 0.0
var _jump_held_prev: bool = false
var _base_fov: float = 62.0
var _was_in_air: bool = false
var _prev_jump_phase: int = JumpPhase.NONE
var _pose_blend_t: float = 0.0
var _land_strength: float = 0.5
var _peak_fall_speed: float = 0.0
var _prev_model_yaw: float = 0.0
var _yaw_rate_smooth: float = 0.0
# Program 5 item 7 (movement naturalness): rate-limited stepping turn
# with angular ease-in/out, accel/decel lean, head-look. _last_set_yaw
# detects external facing control (director aim/melee face_direction)
# so locomotion turning yields instead of fighting it.
var _yaw_vel: float = 0.0
var _last_set_yaw: float = 0.0
# PROFESSIONAL WS-A: last physics position, for teleport/staging
# detection (see _physics_process align block).
var _prev_phys_pos: Vector3 = Vector3.INF
var _face_lock_t: float = 0.0
var _turn_amount: float = 0.0 # 0..1 stepping-turn intensity (anim/bob)
var _prev_hv: Vector2 = Vector2.ZERO
var _lean_accel: Vector2 = Vector2.ZERO # smoothed (longitudinal, lateral) m/s^2
var _last_move_dir: Vector3 = Vector3.ZERO
var _head_yaw_smooth: float = 0.0
var _overlay_phys_frame: int = -1
var _base_spring_length: float = -1.0
var _cam_yaw: float = 0.0
var _cam_pitch: float = -0.20
# Program 7 item 1 (WHERE IS THE PLAYER): third-person framing rig.
# ROOT CAUSE found: MeleeSystem._apply_shake() (process_priority 55)
# writes cam.position = Vector3.ZERO every frame when not shaking.
# With the camera a SpringArm3D child, local position zero = camera
# AT the chest pivot, inside the hero's body — hero invisible, shirt
# filling a corner, ground-level view at pitch extremes (Ashraf's
# shots). The spring arm's physics-step placement was overwritten
# every render frame. Also: 3.6 m arm, pitch allowed +0.35 rad
# (camera 0.35 m above feet looking up), spring mask included
# vehicles, and pitch was unclamped against recoil writes.
# New rig: camera placed every render frame in _update_hero_camera()
# behind+above the hero, distance/shoulder/FOV smoothed, collision
# pull-in with a hard minimum distance so it can never enter the
# hero or the ground. Pitch sign: negative = camera above looking
# down, positive = camera low looking up.
const CAM_PITCH_MIN := -0.85 # high camera looking down
const CAM_PITCH_MAX := 0.12 # low camera, still ~1.0 m above feet
const CAM_DIST := 4.15 # PROF2 WS-B: hero bigger/clearer on foot (Ashraf)
const CAM_DIST_SPRINT := 4.90
const CAM_DIST_AIM := 1.95 # PROF2 WS-B: closer over-shoulder, hero+gun readable
const CAM_MIN_DIST := 0.95 # close-up floor: never inside the hero body (~0.35 m deep), never inside the wall behind him
const CAM_SHOULDER := 0.22
const CAM_SHOULDER_AIM := 0.50 # PROF2 WS-B: less lateral offset, hands nearer crosshair line
const CAM_PIVOT_H := 1.55
const CAM_MIN_H := 0.55 # camera floor above hero feet
var _cam_dist_smooth: float = CAM_DIST
var _cam_shoulder_smooth: float = CAM_SHOULDER
var _cam_aim_blend: float = 0.0
# PROF3 WS-A pistol-only aim camera (vars so the harness can sweep
# framing in one boot; long-gun framing below is untouched).
# PROF3 WS-A: was 1.95 m / 0.50 shoulder — hero filled the left
# frame and hid the pistol behind his head. 2.20 / 0.58 (sweep
# G) shrinks him ~12%, moves the head left of the gun line and
# puts the muzzle on the crosshair with the raised grip pose.
# PROF4 WS-A back-to-camera: 2.45 / 0.62 — hero smaller and further
# left of the crosshair line so both hands on the grip read clear
# of the head/torso from directly behind (sweep B framing with the
# PROF4 inboard grip pose; long-gun 2.15 / 0.68 untouched).
var pistol_aim_cam_dist: float = 2.50 # PROF5 WS-A exact-geometry framing
var pistol_aim_cam_shoulder: float = 0.65 # PROF5 WS-A: hero left of gun line, grip clear of torso
var _touch_controls_ref: Node = null # PROF WS-B cached lookups
var _weapon_rig_ref: Node = null
var cam_recoil_offset: float = 0.0 # telemetry: recoil micro-kick rad
# P10 Phase 2A camera feel: rendered yaw/pitch/pivot are spring-
# smoothed toward their targets (touch drag no longer snaps 1:1,
# sprinting gets a touch of lag), the camera auto-centres behind
# travel at jog/sprint when the player is not actively looking
# around, and landings dip the pivot. Movement/aim keep using the
# target _cam_yaw, so control directions never lag.
var _cam_yaw_smooth: float = 0.0
var _cam_pitch_smooth: float = -0.20
var _cam_pivot_smooth: Vector3 = Vector3.ZERO
var _cam_pivot_init: bool = false
var _cam_manual_t: float = 0.0 # seconds since last drag look
var _land_dip: float = 0.0
var step_assists: int = 0
var soft_slides: int = 0
var _step_cd: float = 0.0
var _soft_slide_vel: Vector2 = Vector2.ZERO

# Optional scripted/touch/combat inputs
var use_auto_input: bool = false
var auto_move_input: Vector2 = Vector2.ZERO
var auto_sprint: bool = false
var auto_jump: bool = false
var touch_move_input: Vector2 = Vector2.ZERO
var touch_sprint: bool = false
var touch_jump: bool = false
# WS-A crouch: touch disc does not exist yet in MobileTouchControls
# (read-only for WS-A; flagged in report for its owner). The hero API
# is ready: a CROUCH disc only needs to set touch_crouch / call
# set_crouch(). Desktop test: C key toggles.
var touch_crouch: bool = false
var is_crouching: bool = false
var _crouch_blend: float = 0.0 # 0 stand, 1 crouch (capsule/camera)
var _crouch_key_prev: bool = false
var _touch_crouch_prev: bool = false
var procedural_body = null # ProceduralBody (foot IK/head/hand APIs)
var _cam_pivot_h: float = CAM_PIVOT_H
var camera_sensitivity: float = 1.0
var action_pose: String = ""
var action_pose_timer: float = 0.0

# Program 8 B3 swimming: surface swim driven from here (input/camera/
# pose stay coherent); SeaLifeModule decides enter/exit by water zone,
# stamina, ladders and the buoy boundary. No drowning: exhausted only
# removes the sprint stroke.
var swim_mode: bool = false
var swim_exhausted: bool = false
var swim_stroke_phase: float = 0.0 # 0..1, splash sync for SeaLife
var _swim_t: float = 0.0
const SWIM_SURFACE_Y := -0.58 # hero origin (feet) while swimming
const SWIM_SPEED := 3.3
const SWIM_SPRINT_SPEED := 5.4

func set_swim_mode(on: bool) -> void:
	if swim_mode == on:
		return
	if on:
		set_crouch(false)
	swim_mode = on
	jump_phase = JumpPhase.NONE
	_was_in_air = false
	_peak_fall_speed = 0.0
	if on:
		if anim_graph: anim_graph.set_active(false)
		floor_snap_length = 0.0
		velocity.y = minf(velocity.y, 0.0)
		_swim_t = 0.0
	else:
		floor_snap_length = 0.32
		velocity.y = 0.0
		if model_root:
			model_root.rotation.x = 0.0
			model_root.rotation.z = 0.0
			model_root.position = Vector3.ZERO
		if _skeleton:
			_skeleton.reset_bone_poses()
		if anim_graph: anim_graph.set_active(true)
		_play_anim("Idle", true)

## WS-A crouch (graph Crouch state + capsule/camera settle).
## Touch disc pending in MobileTouchControls; callers may set
## touch_crouch or call this directly. Sprint/jump/seated cancel it.
func set_crouch(on: bool) -> void:
	if on and (is_seated or swim_mode):
		on = false
	if on == is_crouching:
		return
	is_crouching = on
	if anim_graph:
		anim_graph.set_crouch(on)

## WS-A head tracking API for WS-B/C (NPC faces, pickups, threats).
func look_at_point(world_pos: Vector3, weight: float = 1.0) -> void:
	if procedural_body:
		procedural_body.set_look_target(world_pos, weight)

func clear_look() -> void:
	if procedural_body:
		procedural_body.clear_look_target()

## WS-A hand IK hooks for WS-C (carry/door/grip). side left/right.
func set_hand_ik_target(side: String, world_pos: Vector3,
		weight: float = 1.0) -> void:
	if procedural_body:
		procedural_body.set_hand_target(side, world_pos, weight)

func clear_hand_ik_target(side: String) -> void:
	if procedural_body:
		procedural_body.clear_hand_target(side)

# Telemetry
var walk_distance: float = 0.0
var jump_count: int = 0
var landing_count: int = 0
var anims_played: Dictionary = {}

func _ready() -> void:
	collision_layer = 4
	collision_mask = 1 | 2
	floor_max_angle = deg_to_rad(45.0)
	floor_snap_length = 0.32
	floor_constant_speed = true

	_col_shape = CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.34
	cap.height = 1.78
	_col_shape.shape = cap
	_col_shape.position = Vector3(0.0, 0.89, 0.0)
	add_child(_col_shape)

	model_root = Node3D.new()
	model_root.name = "ModelRoot"
	add_child(model_root)
	_load_hero_model(hero_scene_path)

	camera_pivot = Node3D.new()
	camera_pivot.name = "HeroCameraPivot"
	camera_pivot.position = Vector3(0.0, CAM_PIVOT_H, 0.0)
	add_child(camera_pivot)

	spring_arm = SpringArm3D.new()
	spring_arm.name = "HeroSpringArm"
	spring_arm.position = Vector3(CAM_SHOULDER, 0.0, 0.0) # subtle over-the-shoulder offset
	spring_arm.spring_length = CAM_DIST
	spring_arm.margin = 0.30
	# Static world only: vehicles (layer 2) passing/parking behind the
	# hero must never slam the camera into his body.
	# SpringArm cast disabled: in the full city its sphere cast starts
	# inside nearby prop/building colliders (bollards, planters, poles
	# at spawn) and collapses the camera into the hero's body — the
	# "where is the player" bug. _update_hero_camera() does its own
	# ray pull-in with a minimum distance instead.
	spring_arm.collision_mask = 0
	spring_arm.add_excluded_object(get_rid())
	spring_arm.rotation.x = _cam_pitch
	camera_pivot.add_child(spring_arm)

	camera = Camera3D.new()
	camera.name = "HeroCamera"
	camera.fov = 60.0
	_base_fov = camera.fov
	camera.near = 0.08
	camera.far = 900.0
	# NOT a spring-arm child: SpringArm3D rewrites its children's
	# local position every physics step from its cast, which in the
	# full city collapses into the hero (cast starts inside nearby
	# prop colliders) and overrides any render-frame placement.
	# _update_hero_camera() owns this camera's global transform.
	camera.top_level = true
	add_child(camera)
	var rig := _CamRig.new()
	rig.name = "HeroCameraRig"
	rig.hero = self
	rig.process_priority = 90
	add_child(rig)

func _load_hero_model(path: String) -> void:
	for ch in model_root.get_children():
		ch.queue_free()
	var sc: PackedScene = load(path)
	if sc == null:
		printerr("HeroControllerV3: Failed to load hero model at ", path)
		return
	var inst := sc.instantiate()
	inst.scale = Vector3(model_scale, model_scale, model_scale)
	inst.rotation_degrees.y = 180.0 # GLB faces +Z; Godot forward is -Z
	model_root.add_child(inst)
	_polish_hero_materials(inst)

	_skeleton = _find_node_of_class(inst, "Skeleton3D")
	_anim_player = _find_node_of_class(inst, "AnimationPlayer")
	if _anim_player:
		for a_name in ["Idle", "Walk", "Run"]:
			if _anim_player.has_animation(a_name):
				var anim := _anim_player.get_animation(a_name)
				anim.loop_mode = Animation.LOOP_LINEAR
		# Polish2 item1: only Idle/Walk/Run clips exist in the project
		# (no jump/fall clip anywhere). Build stride-amplified variants
		# at runtime so faster gaits lengthen the stride instead of
		# only spinning the legs faster (the treadmill look).
		_anim_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
		_AnimGraph.ensure_library(_anim_player) # wsb clips must exist before varianting them
		# PROF7 WS-A (limp): the Walk clip is asymmetric (hips bob
		# peaks one side, left arm 0.66 m vs right 0.47 m, toe
		# pitch -89 deg, knee to 0 — FK measured). Amplifying it
		# leg x1.22 / arm x1.40 / hips-bob x1.10 exaggerated the
		# limp and pushed foot excursion (+/-0.44 m) beyond leg
		# reach at double support (straight pointed legs, both
		# soles). Gentler amps, halved bob, hips track lowered
		# 0.035 so stance knees stay bent and feet plant; cadence
		# anchors raised ~9% below to keep foot-speed sync.
		# PROF8 WS-A: hips bob amp 0.50 -> 0.32 and hips track
		# lowered further (-0.035 -> -0.055): pelvis peaked at
		# passing (hips_h range 0.086 m) lifting the stance
		# sole 1-5 cm off its contact shadow in the square
		# both-soles phases. Flatter, lower pelvis + Procedural
		# Body settle keeps the planted foot down with weight.
		# PROF9 WS-A: arm amp 1.18 -> 1.08. The Walk clip's left arm
		# already swings 0.66 m vs right 0.47 m (FK asymmetry);
		# amplifying it drove the forward left hand inside the
		# torso silhouette (hidden half the cycle, square phases
		# f16/f22/f28). ProceduralBody adds the symmetric swing.
		_make_stride_variant("Walk", "WalkFast", 1.08, 1.08, 0.32, -0.055)
		_make_stride_variant("Run", "Jog", 1.78, 2.15, 1.38)
		_make_stride_variant("Run", "Sprint", 2.02, 2.55, 1.55)
		# WS-A: stride-amplified variants of the wsb mocap clips so
		# gait anchors sit on real blend points at human cadence.
		# Native speeds (excursion-measured, unscaled): Walk_Loop
		# 1.75 x1.28 amp -> 2.24, Jog_Fwd 3.44 x1.35 -> 4.64,
		# Sprint 4.94 x1.28 -> 6.32.
		_make_stride_variant("wsb/Walk_Loop", "HeroWalk", 1.28, 1.18, 1.10)
		_make_stride_variant("wsb/Jog_Fwd_Loop", "HeroJog", 1.35, 1.30, 1.15)
		_make_stride_variant("wsb/Sprint_Loop", "HeroSprint", 1.28, 1.35, 1.18)
		_graph_model_inst = inst
		if anim_graph == null:
			anim_graph = _AnimGraph.new()
			anim_graph.name = "HeroAnimGraph"
			add_child(anim_graph)
		anim_graph.setup(inst, _anim_player, 0.466, "Idle",
				"wsb/Walk_Loop", "", [
			["Idle", Vector2(0.0, 0.0)],
			# Walk/jog points are the hero's own stride variants:
			# measured stance-foot natives WalkFast 2.15 / Jog 5.68
			# m/s vs Quaternius Walk/Jog 0.85/5.48 with long
			# double-support — the wsb walk skated 46% at gait speed.
			["WalkFast", Vector2(0.0, 2.40)],
			["Jog", Vector2(0.0, 4.64)],
			["HeroSprint", Vector2(0.0, 6.32)],
			["wsb/Strafe_Left", Vector2(-2.97, 0.0)],
			["wsb/Strafe_Right", Vector2(2.97, 0.0)],
			["wsb/Run_Back", Vector2(0.0, -2.70)],
			["Jog", Vector2(-2.6, 3.4)],
			["Jog", Vector2(2.6, 3.4)],
		])
		# [gameplay speed, blend Y, TimeScale] — TimeScale from
		# measured stance speed: walk 2.8/2.15, jog 6.0/5.68,
		# sprint 9.0/(6.32*0.9) (slide measured 8.5%).
		# MOVEMENT-FIX anchors: [gameplay, blend Y, TimeScale] on
		# the PURE clip natives (Walk 1.67 / Run 4.44, model_scale
		# 1.0 for Remy). Brisk holds blend Y at Walk (pure Walk,
		# faster cadence); sprint holds blend Y at Run (pure Run);
		# 3.4 anchor smooths the walk->run transition; 8.4 covers
		# the EconomySystem level perk (+20% sprint) foot-sync.
		anim_graph.set_speed_anchors(
				[[0.0, 0.0, 1.0], [walk_speed, 1.67, 1.14],
				[brisk_walk_speed, 1.67, 1.38],
				[3.4, 3.05, 1.11],
				[jog_speed, 4.44, 1.04], [run_speed, 4.44, 1.58],
				[8.4, 4.44, 1.89]],
				model_scale)
		# MOVEMENT-FIX: swap locomotion points to the pure
		# downloaded Mixamo clips (mix/Idle, mix/Walk, mix/Run;
		# sprint + diagonals mix/Run). Strafe/back keep their
		# ready wsb clips (no Mixamo strafe/back clip exists).
		# The code stride-amplified WalkFast/Jog/Sprint variants
		# no longer drive unarmed locomotion.
		anim_graph.enable_ready_mixamo(
			"res://Assets/Animation/mixamo_ready_hero_animations.res",
			true)
		if procedural_body == null:
			procedural_body = _ProceduralBody.new()
			procedural_body.name = "ProceduralBody"
			add_child(procedural_body)
		if _skeleton:
			procedural_body.setup(self, _skeleton, model_root)
		_play_anim("Idle")

## Duplicate `base` amplifying limb-swing deviation from each track's
## mean pose: longer stride + real arm swing, same clip timing/phase,
## so gait crossfades stay phase-aligned. Knee/foot tracks untouched
## (amplifying them hyperextends the stance leg).
func _make_stride_variant(base: String, variant: String, leg_amp: float, arm_amp: float, hips_amp: float, hips_y_offset: float = 0.0) -> void:
	if _anim_player == null or not _anim_player.has_animation(base):
		return
	var lib := _anim_player.get_animation_library("")
	if lib == null or lib.has_animation(variant):
		return
	var anim: Animation = _anim_player.get_animation(base).duplicate()
	anim.loop_mode = Animation.LOOP_LINEAR
	for ti in anim.get_track_count():
		var path := anim.track_get_path(ti)
		if path.get_subname_count() == 0:
			continue
		var bone := String(path.get_subname(0))
		var amp := 1.0
		if bone in ["LeftUpLeg", "RightUpLeg"]:
			amp = leg_amp
		elif bone in ["LeftArm", "RightArm"]:
			amp = arm_amp
		elif bone in ["Spine", "Spine1", "Chest"]:
			amp = 1.0 + (leg_amp - 1.0) * 0.55
		if anim.track_get_type(ti) == Animation.TYPE_ROTATION_3D and amp != 1.0:
			var n := anim.track_get_key_count(ti)
			if n == 0:
				continue
			var mean_q: Quaternion = anim.track_get_key_value(ti, 0)
			var acc := Vector4(mean_q.x, mean_q.y, mean_q.z, mean_q.w)
			for ki in range(1, n):
				var q: Quaternion = anim.track_get_key_value(ti, ki)
				if q.dot(mean_q) < 0.0:
					q = -q
				acc += Vector4(q.x, q.y, q.z, q.w)
			mean_q = Quaternion(acc.x, acc.y, acc.z, acc.w).normalized()
			for ki in n:
				var q: Quaternion = anim.track_get_key_value(ti, ki)
				anim.track_set_key_value(ti, ki, mean_q.slerp(q, amp).normalized())
		elif anim.track_get_type(ti) == Animation.TYPE_POSITION_3D and bone == "Hips":
			var n := anim.track_get_key_count(ti)
			if n == 0:
				continue
			var mean_p := Vector3.ZERO
			for ki in n:
				mean_p += anim.track_get_key_value(ti, ki) as Vector3
			mean_p /= float(n)
			mean_p.y += hips_y_offset # PROF7 WS-A: WalkFast plant height
			for ki in n:
				var p: Vector3 = anim.track_get_key_value(ti, ki)
				var d := p - mean_p
				d.y *= hips_amp
				anim.track_set_key_value(ti, ki, mean_p + d)
	lib.add_animation(variant, anim)

## Program 6 Phase 6 hero look: material sanity only (rig/proportions/
## poses untouched, zero new textures, zero residency). Stock GLB values
## were skin rough=1.0 (chalk), hair 0.65, shirt 0.86 with default 0.5
## specular (plastic sheen under the Phase-1 sun). Fabric goes matte
## with a stronger weave normal, skin gets a soft sheen, hair/eyes a
## healthy specular. Materials are duplicated per surface so the shared
## GLB resources (also used by CHR-M02 peds) are never mutated.
var hero_materials_polished: int = 0
func _polish_hero_materials(root_node: Node) -> void:
	hero_materials_polished = 0
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for ch in n.get_children():
			stack.append(ch)
		if not (n is MeshInstance3D):
			continue
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.mesh.surface_get_material(s)
			if not (mat is StandardMaterial3D):
				continue
			var mname := mat.resource_name.to_lower()
			var dup := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
			if "skin" in mname:
				dup.roughness = 0.58
				dup.metallic_specular = 0.38
				dup.albedo_color = dup.albedo_color * Color(1.0, 0.97, 0.94)
			elif "hair" in mname or "beard" in mname:
				dup.roughness = 0.42
				dup.metallic_specular = 0.65
				dup.albedo_color = dup.albedo_color * Color(0.94, 0.92, 0.90)
			elif "eye" in mname:
				dup.roughness = 0.10
				dup.metallic_specular = 0.80
			elif "shirt" in mname or "shorts" in mname or "sleeve" in mname \
					or "collar" in mname or "waistband" in mname or "stitching" in mname:
				# Fabric: matte, weave normal reads at close range.
				dup.roughness = clampf(dup.roughness + 0.07, 0.0, 0.97)
				dup.metallic_specular = 0.28
				if dup.normal_texture != null:
					dup.normal_scale = 1.30
			elif "sneaker" in mname or "loafer" in mname or "shoes" in mname:
				dup.roughness = clampf(dup.roughness, 0.38, 0.80)
				dup.metallic_specular = 0.55
				if dup.normal_texture != null:
					dup.normal_scale = 1.15
			else:
				continue
			mi.set_surface_override_material(s, dup)
			hero_materials_polished += 1

var _hero_cam_touch_idx: int = -1

func _unhandled_input(event: InputEvent) -> void:
	if not control_enabled or is_seated:
		_hero_cam_touch_idx = -1
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			var vp_w := get_viewport().get_visible_rect().size.x
			# P13 WS3: touches on FIRE/AIM/etc discs are button
			# presses, not camera drags. Claiming them froze
			# drag-aim while AIM/FIRE was held (yaw change 0.0).
			var tc := get_tree().get_first_node_in_group("touch_controls")
			var on_button: bool = tc != null \
				and tc.has_method("is_touch_button_at") \
				and bool(tc.call("is_touch_button_at", event.position))
			if _hero_cam_touch_idx == -1 and not on_button \
					and event.position.x >= vp_w * 0.45:
				_hero_cam_touch_idx = event.index
		elif event.index == _hero_cam_touch_idx:
			_hero_cam_touch_idx = -1
	elif event is InputEventScreenDrag and event.index == _hero_cam_touch_idx:
		_cam_manual_t = 2.5
		_cam_yaw -= event.relative.x * 0.005 * camera_sensitivity
		_cam_pitch = clampf(_cam_pitch - event.relative.y * 0.004 * camera_sensitivity, CAM_PITCH_MIN, CAM_PITCH_MAX)
		_sync_camera_angles()
	elif event is InputEventMouseMotion and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)):
		_cam_manual_t = 2.5
		_cam_yaw -= event.relative.x * 0.004 * camera_sensitivity
		_cam_pitch = clampf(_cam_pitch - event.relative.y * 0.0035 * camera_sensitivity, CAM_PITCH_MIN, CAM_PITCH_MAX)
		_sync_camera_angles()

func _sync_camera_angles() -> void:
	_cam_pitch = clampf(_cam_pitch, CAM_PITCH_MIN, CAM_PITCH_MAX)
	if camera_pivot:
		camera_pivot.rotation.y = _cam_yaw
	if spring_arm:
		spring_arm.rotation.x = _cam_pitch

## P8-B3 surface swimming: camera-relative stroke movement, buoyant
## spring to the surface, body pitched horizontal with a freestyle
## roll; the Jog clip at low rate reads as arm strokes + leg kick
## once horizontal (arm windmill overlay in _process).
func _swim_physics(delta: float) -> void:
	_swim_t += delta
	var input_vec := Vector2.ZERO
	var sprinting := false
	if control_enabled:
		if use_auto_input:
			input_vec = auto_move_input
			sprinting = auto_sprint
		else:
			if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
				input_vec.y -= 1.0
			if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
				input_vec.y += 1.0
			if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
				input_vec.x -= 1.0
			if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
				input_vec.x += 1.0
			sprinting = Input.is_key_pressed(KEY_SHIFT) or touch_sprint
			if input_vec.length_squared() < 0.01 and touch_move_input.length_squared() > 0.01:
				input_vec = touch_move_input
			var joy_x := Input.get_joy_axis(0, JOY_AXIS_LEFT_X)
			var joy_y := Input.get_joy_axis(0, JOY_AXIS_LEFT_Y)
			if absf(joy_x) > 0.18 or absf(joy_y) > 0.18:
				input_vec = Vector2(joy_x, joy_y)
	if camera_pivot:
		camera_pivot.rotation.y = _cam_yaw
	var move_dir := Vector3.ZERO
	if input_vec.length_squared() > 0.01:
		var cam_basis := Basis(Vector3.UP, _cam_yaw)
		move_dir = (cam_basis * Vector3(input_vec.x, 0.0, input_vec.y)).normalized()
	var target_spd := 0.0
	if move_dir.length_squared() > 0.01:
		target_spd = SWIM_SPRINT_SPEED if (sprinting and not swim_exhausted) else SWIM_SPEED
	var hv := Vector2(velocity.x, velocity.z)
	hv = hv.move_toward(Vector2(move_dir.x, move_dir.z) * target_spd, 8.5 * delta)
	velocity.x = hv.x
	velocity.z = hv.y
	# Buoyancy: spring the feet-origin to just under the surface.
	var bob := sin(_swim_t * 2.1) * 0.045
	var target_y := SWIM_SURFACE_Y + bob
	velocity.y = clampf((target_y - global_position.y) * 5.5, -3.2, 3.2)
	var prev_pos := global_position
	move_and_slide()
	walk_distance += Vector2(global_position.x - prev_pos.x,
		global_position.z - prev_pos.z).length()
	var hspd := hv.length()
	swim_stroke_phase = fmod(swim_stroke_phase + delta * (0.55 + hspd * 0.16), 1.0)
	if model_root:
		if move_dir.length_squared() > 0.01:
			var target_yaw := atan2(-move_dir.x, -move_dir.z)
			model_root.rotation.y = lerp_angle(model_root.rotation.y,
				target_yaw, clampf(5.5 * delta, 0.0, 1.0))
			_last_move_dir = move_dir
		_last_set_yaw = model_root.rotation.y
		var stroke := sin(swim_stroke_phase * TAU)
		var k := clampf(6.0 * delta, 0.0, 1.0)
		model_root.rotation.x = lerpf(model_root.rotation.x,
			-1.32 + stroke * 0.05 * clampf(hspd / 3.0, 0.0, 1.0), k)
		model_root.rotation.z = lerpf(model_root.rotation.z,
			stroke * 0.16 * clampf(hspd / 3.5, 0.0, 1.0), k)
		model_root.position = model_root.position.lerp(
			Vector3(0.0, 0.10, 0.62), k)
	if _anim_player:
		if hspd > 0.35:
			_anim_player.speed_scale = clampf(0.45 + hspd * 0.14, 0.5, 1.25)
			_play_anim("Jog", true)
		else:
			_anim_player.speed_scale = 0.55
			_play_anim("WalkFast", true) # gentle tread-water kick
	if camera:
		camera.fov = lerpf(camera.fov, _base_fov + 2.0, clampf(5.0 * delta, 0.0, 1.0))

func _physics_process(delta: float) -> void:
	# PROFESSIONAL WS-A first-frame facing: a teleport/staging jump
	# (>4 m in one physics step, on foot) that only moved the body
	# and camera left the model facing the camera in a wave/idle
	# pose until the first step turned him (walk_shoot_fixed.mp4
	# frame 1). Align model to camera yaw and clear any upper-body
	# gesture loop on such jumps. Normal play never moves 4 m in
	# one step, and camera orbiting alone does not trigger this,
	# so looking at the hero's face on purpose still works.
	if _prev_phys_pos.is_finite() and not is_seated and not swim_mode:
		var jump := global_position - _prev_phys_pos
		jump.y = 0.0
		if jump.length() > 4.0 and model_root:
			model_root.rotation = Vector3(0.0, _cam_yaw, 0.0)
			_last_set_yaw = _cam_yaw
			_prev_model_yaw = _cam_yaw
			_yaw_vel = 0.0
			_turn_amount = 0.0
			if anim_graph:
				anim_graph.set_action_loop("", 0.0)
				anim_graph.set_upper_loop("", 0.0)
				anim_graph.set_locomotion(Vector2.ZERO)
	_prev_phys_pos = global_position
	if is_seated:
		# WS-B carfix root cause: the procedural-body state feed lives
		# at the END of the on-foot branch below, so once seated it was
		# never told to deactivate. Foot IK kept ground-locking the
		# legs (straight through the door sill) and its pelvis offset
		# accumulated on the static seated pose every frame, lifting
		# the hips/torso through the roof while driving. Feed inactive
		# here and re-assert the authoritative seated pose so additive
		# overlay offsets (InteractionAnim) apply once per frame on a
		# clean base instead of accumulating.
		if procedural_body:
			procedural_body.set_body_state(0.0, false, false)
		_car_steer_smooth = lerpf(_car_steer_smooth, _car_steer,
				clampf(10.0 * delta, 0.0, 1.0))
		match _seated_pose_kind:
			"car":
				_apply_pose_full(POSE_CAR)
				_apply_wheel_grip_ik()
			"scooter":
				_apply_pose_full(POSE_SCOOTER)
			"bike":
				_apply_pose_full(POSE_BIKE)
		return
	if swim_mode:
		_swim_physics(delta)
		return

	var on_floor := is_on_floor()
	if not on_floor:
		# Snappier fall than rise: no float at apex, believable arc.
		var g := gravity * (fall_gravity_mult if velocity.y < 0.0 else 1.0)
		velocity.y = maxf(velocity.y - g * delta, -TERMINAL_FALL_SPEED)
		_peak_fall_speed = maxf(_peak_fall_speed, -velocity.y)
		_was_in_air = true
		_coyote_timer = maxf(_coyote_timer - delta, 0.0)
		if jump_phase != JumpPhase.AIRBORNE:
			jump_phase = JumpPhase.AIRBORNE
	else:
		_coyote_timer = COYOTE_TIME
		# Grounded stick velocity. Previously the landing fall speed was
		# retained while grounded, so walking off a ledge could start
		# with a huge downward velocity (sudden illogical drop).
		if jump_phase != JumpPhase.ANTICIPATION and velocity.y < -2.0:
			velocity.y = -2.0
		if _was_in_air:
			_was_in_air = false
			jump_phase = JumpPhase.LANDING
			_land_strength = clampf(_peak_fall_speed / 6.5, 0.35, 1.0)
			_land_dip = 0.11 * _land_strength # P10-2A camera landing dip
			_jump_timer = LANDING_TIME * (0.65 + 0.55 * _land_strength)
			landing_count += 1

	var input_vec := Vector2.ZERO
	var sprinting := false
	var want_jump := false

	if control_enabled:
		if use_auto_input:
			input_vec = auto_move_input
			sprinting = auto_sprint
			want_jump = auto_jump
			auto_jump = false
		else:
			if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
				input_vec.y -= 1.0
			if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
				input_vec.y += 1.0
			if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
				input_vec.x -= 1.0
			if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
				input_vec.x += 1.0
			sprinting = Input.is_key_pressed(KEY_SHIFT) or touch_sprint
			want_jump = Input.is_key_pressed(KEY_SPACE) or touch_jump
			var crouch_key := Input.is_key_pressed(KEY_C)
			if crouch_key and not _crouch_key_prev:
				set_crouch(not is_crouching)
			_crouch_key_prev = crouch_key
			if touch_crouch != _touch_crouch_prev:
				set_crouch(touch_crouch)
			_touch_crouch_prev = touch_crouch
			touch_jump = false
			if input_vec.length_squared() < 0.01 and touch_move_input.length_squared() > 0.01:
				input_vec = touch_move_input
			# Gamepad / Controller support
			var joy_x := Input.get_joy_axis(0, JOY_AXIS_LEFT_X)
			var joy_y := Input.get_joy_axis(0, JOY_AXIS_LEFT_Y)
			if absf(joy_x) > 0.18 or absf(joy_y) > 0.18:
				input_vec = Vector2(joy_x, joy_y)
			var rjoy_x := Input.get_joy_axis(0, JOY_AXIS_RIGHT_X)
			if absf(rjoy_x) > 0.18:
				_cam_yaw -= rjoy_x * 2.2 * camera_sensitivity * delta
			if Input.is_joy_button_pressed(0, JOY_BUTTON_A):
				want_jump = true

	if camera_pivot:
		camera_pivot.rotation.y = _cam_yaw

	# Jump: edge-triggered (holding Space no longer bunny-hops), with a
	# short input buffer + coyote time so presses near landing/ledge
	# edges still register. Brief anticipation crouch -> impulse.
	if want_jump and not _jump_held_prev:
		_jump_buffer_timer = JUMP_BUFFER_TIME
	_jump_held_prev = want_jump
	_jump_buffer_timer = maxf(_jump_buffer_timer - delta, 0.0)
	var land_ready := jump_phase == JumpPhase.NONE or (jump_phase == JumpPhase.LANDING \
			and _jump_timer < LANDING_TIME * (0.65 + 0.55 * _land_strength) * 0.35)
	if _jump_buffer_timer > 0.0 and (on_floor or _coyote_timer > 0.0) and land_ready:
		if is_crouching:
			set_crouch(false)
			touch_crouch = false
			_touch_crouch_prev = false
		_jump_buffer_timer = 0.0
		_coyote_timer = 0.0
		jump_phase = JumpPhase.ANTICIPATION
		_jump_timer = JUMP_ANTICIPATION_TIME

	if jump_phase == JumpPhase.ANTICIPATION:
		_jump_timer -= delta
		if _jump_timer <= 0.0:
			velocity.y = jump_velocity
			# Forward carry: a running jump launches, it does not just
			# go up (the short/funny hop). Boost along current travel,
			# scaled by speed, capped so sprint+jump stays controllable.
			var hv_now := Vector2(velocity.x, velocity.z)
			if hv_now.length() > 2.0:
				var boost := hv_now.normalized() * minf(1.35, hv_now.length() * 0.13)
				velocity.x += boost.x
				velocity.z += boost.y
			jump_phase = JumpPhase.AIRBORNE
			jump_count += 1
			_was_in_air = true
	elif jump_phase == JumpPhase.LANDING:
		_jump_timer -= delta
		if _jump_timer <= 0.0:
			jump_phase = JumpPhase.NONE

	var move_dir := Vector3.ZERO
	var input_mag := clampf(input_vec.length(), 0.0, 1.0)
	if input_vec.length_squared() > 0.01:
		var cam_basis := Basis(Vector3.UP, _cam_yaw)
		move_dir = (cam_basis * Vector3(input_vec.x, 0.0, input_vec.y)).normalized()

	# WS-A crouch settle: capsule + camera pivot ease with the graph
	# crossfade; sprinting or jumping stands him back up.
	if sprinting and is_crouching:
		set_crouch(false)
		touch_crouch = false
		_touch_crouch_prev = false
	_crouch_blend = move_toward(_crouch_blend,
			1.0 if is_crouching else 0.0, 3.6 * delta)
	if _col_shape and _col_shape.shape is CapsuleShape3D:
		var cap := _col_shape.shape as CapsuleShape3D
		cap.height = lerpf(1.78, 1.22, _crouch_blend)
		_col_shape.position.y = cap.height * 0.5
	_cam_pivot_h = lerpf(CAM_PIVOT_H, 1.02, _crouch_blend)
	if camera_pivot:
		camera_pivot.position.y = _cam_pivot_h

	# Analog magnitude matters (PROF3 WS-C): stick alone is WALK at
	# every tilt — partial tilt strolls, full tilt is a brisk walk
	# (2.70), never the jog the integration clip's walk phase read
	# as (0.81 tilt used to target ~4.3 m/s). Jog/sprint need the
	# RUN disc (or Shift): RUN + partial tilt jogs, RUN + full tilt
	# sprints. Crouch caps at a careful shuffle.
	var gait_spd := lerpf(jog_speed, run_speed, smoothstep(0.55, 1.0, input_mag)) if sprinting \
		else brisk_walk_speed * pow(smoothstep(0.08, 1.0, input_mag), 0.8)
	if is_crouching:
		gait_spd = crouch_speed * clampf(input_mag * 1.6, 0.0, 1.0)
	# WS-A strafe/backpedal caps: when facing is locked by aim and
	# travel diverges from facing, sideways/backward speed is capped
	# (was full jog sideways = skating strafe blend).
	if _face_lock_t > 0.0 and move_dir.length_squared() > 0.01 and model_root:
		var facing := Vector3(-sin(model_root.rotation.y), 0.0,
				-cos(model_root.rotation.y))
		var diverge := facing.dot(move_dir)
		if diverge < -0.35:
			gait_spd = minf(gait_spd, 2.6) # backpedal
		elif diverge < 0.45:
			gait_spd = minf(gait_spd, 3.4) # strafe
	var target_spd := gait_spd if move_dir.length_squared() > 0.01 else 0.0
	# Vector accel (per-axis move_toward skewed diagonals): snappy
	# start, harder stop, reversals scrub speed instead of skating.
	var hv := Vector2(velocity.x, velocity.z)
	var target_hv := Vector2(move_dir.x, move_dir.z) * target_spd
	# Air: preserve launch momentum (jump carry) — input steers the
	# velocity vector instead of clamping it back to gait speed.
	if (not on_floor or jump_phase == JumpPhase.AIRBORNE) and target_hv.length() > 0.01 and hv.length() > target_hv.length():
		target_hv = target_hv.normalized() * minf(hv.length(), run_speed + 1.6)
	var accel := AIR_ACCEL
	if not on_floor and target_hv.length_squared() < 0.0001:
		# FIX WS-A: airborne with no input keeps launch momentum;
		# only input steers (air control), gravity owns the arc.
		target_hv = hv
	if on_floor and jump_phase != JumpPhase.AIRBORNE:
		# WS-A weight curves: launch eager (first step drives), then
		# taper into top speed; stopping bites then settles into a
		# final step instead of a linear slide; a reversal scrubs
		# speed through a wide arc (momentum), never a snap flip.
		var spd_ratio := clampf(hv.length() / maxf(run_speed, 0.01), 0.0, 1.0)
		if target_hv.length() < hv.length():
			accel = GROUND_DECEL * lerpf(0.85, 1.25, spd_ratio)
		else:
			accel = GROUND_ACCEL * lerpf(1.05, 0.55, spd_ratio)
		if hv.length() > 1.2 and target_hv.length() > 0.01 \
				and hv.normalized().dot(target_hv.normalized()) < -0.25:
			accel *= 1.45 # reversal scrub
		if jump_phase == JumpPhase.LANDING:
			# Landing recovery: impact absorbs momentum, harder
			# falls scrub more; input still steers out of it.
			accel *= lerpf(1.35, 0.85, _land_strength)
	# P10-2A soft-body slide velocity (around NPCs/vehicles, below).
	if _soft_slide_vel.length_squared() > 0.001:
		hv += _soft_slide_vel
		_soft_slide_vel = _soft_slide_vel.move_toward(Vector2.ZERO, 14.0 * delta)
	hv = hv.move_toward(target_hv, accel * delta)
	velocity.x = hv.x
	velocity.z = hv.y
	# Item 7: longitudinal/lateral acceleration in facing space drives
	# accel/decel lean (surge forward on start, pitch back on stop,
	# roll into lateral scrub) in _update_locomotion_and_jump_pose.
	if delta > 0.0 and model_root:
		var acc := (hv - _prev_hv) / delta
		var fwd2 := Vector2(-sin(model_root.rotation.y), -cos(model_root.rotation.y))
		var right2 := Vector2(cos(model_root.rotation.y), -sin(model_root.rotation.y))
		var acc_local := Vector2(acc.dot(fwd2), acc.dot(right2))
		acc_local.x = clampf(acc_local.x, -34.0, 34.0)
		acc_local.y = clampf(acc_local.y, -34.0, 34.0)
		_lean_accel = _lean_accel.lerp(acc_local, clampf(7.0 * delta, 0.0, 1.0))
	_prev_hv = hv
	if move_dir.length_squared() > 0.01:
		_last_move_dir = move_dir

	var prev_pos := global_position
	var intended := hv.length() * delta
	move_and_slide()
	var moved := Vector2(global_position.x - prev_pos.x, global_position.z - prev_pos.z).length()
	walk_distance += moved
	# P10-2A step assist + soft-body slide: a <=0.34 m lip (kerb
	# notch, threshold, planter edge) no longer wedges the hero --
	# if he is grounded, pushing, and barely moved, try lift-step-
	# settle with collision tests at each stage (cars/walls still
	# block: the forward test fails against them). If the blocker
	# is a character body (NPC/vehicle), slide around it instead of
	# sticking face-first (WS3 giver-NPC wedge).
	_step_cd = maxf(_step_cd - delta, 0.0)
	if on_floor and jump_phase == JumpPhase.NONE and _step_cd <= 0.0 \
			and intended > 0.02 and moved < intended * 0.45 \
			and hv.length() > 1.2 and move_dir.length_squared() > 0.01:
		var stepped := false
		var lift := Vector3(0.0, 0.34, 0.0)
		var fwd_step := move_dir * 0.42
		if not test_move(global_transform, lift) \
				and not test_move(global_transform.translated(lift), fwd_step) \
				and test_move(global_transform.translated(lift + fwd_step),
					Vector3(0.0, -0.42, 0.0)):
			global_position += lift + fwd_step
			velocity.y = -1.2 # settle onto the step, snap does the rest
			step_assists += 1
			stepped = true
			_step_cd = 0.25
		if not stepped:
			for i in get_slide_collision_count():
				var col := get_slide_collision(i)
				var body := col.get_collider()
				if body is CharacterBody3D or (body is Node \
						and (body as Node).has_meta("faction_npc")):
					var to_body: Vector3 = (body as Node3D).global_position \
						- global_position
					to_body.y = 0.0
					var side := signf(move_dir.cross(to_body).y)
					if side == 0.0:
						side = 1.0
					var perp := Vector3(-move_dir.z, 0.0, move_dir.x) * side
					_soft_slide_vel = Vector2(perp.x, perp.z) * \
						clampf(hv.length() * 0.55, 0.8, 2.4)
					soft_slides += 1
					_step_cd = 0.18
					break

	# Speed feel: FOV widens (+~3 deg jog, +7 sprint) and the camera
	# eases back slightly at sprint — in this huge-scale city a fixed
	# FOV/camera made even a jog read as slow.
	var hspd_now := Vector2(velocity.x, velocity.z).length()
	if camera:
		var target_fov := lerpf(_base_fov + 7.0 * smoothstep(3.0, run_speed, hspd_now), 50.0, _cam_aim_blend) # PROF2: tighter aim FOV, gun bigger
		camera.fov = lerpf(camera.fov, target_fov, clampf(6.0 * delta, 0.0, 1.0))
	if spring_arm:
		# Keep the spring arm's own length in step with the rig so any
		# physics-rate reader (aim ray origin) sees ~the render camera.
		spring_arm.spring_length = _cam_dist_smooth

	if model_root:
		# Item 7 turn-in-place: the old exponential lerp (rate 22) snapped
		# the body around in ~0.1 s with feet planted. Now yaw has a
		# capped angular velocity with ease-in/out, so a reversal is a
		# visible stepping turn (~0.45 s for 180 deg at standstill, wider
		# arc at sprint) and the walk clip plays through it (below).
		if absf(angle_difference(_last_set_yaw, model_root.rotation.y)) > 0.03:
			_face_lock_t = 0.15 # director aim/melee owns facing right now
		_face_lock_t = maxf(_face_lock_t - delta, 0.0)
		if move_dir.length_squared() > 0.01 and _face_lock_t <= 0.0:
			var target_yaw := atan2(-move_dir.x, -move_dir.z)
			var diff := angle_difference(model_root.rotation.y, target_yaw)
			var max_rate := lerpf(5.6, 3.1, smoothstep(walk_speed, run_speed, hspd_now)) # WS-A: no snap rotation; sprint turns are wide arcs
			var want_vel := clampf(diff * 8.5, -max_rate, max_rate)
			_yaw_vel = move_toward(_yaw_vel, want_vel, 30.0 * delta)
			var step := _yaw_vel * delta
			if absf(step) > absf(diff):
				step = diff
				_yaw_vel = 0.0
			model_root.rotation.y += step
		else:
			_yaw_vel = move_toward(_yaw_vel, 0.0, 30.0 * delta)
		_last_set_yaw = model_root.rotation.y
		var want_turn := clampf(absf(_yaw_vel) / 3.2, 0.0, 1.0) * (1.0 - smoothstep(1.2, 2.6, hspd_now))
		_turn_amount = lerpf(_turn_amount, want_turn, clampf(10.0 * delta, 0.0, 1.0))
	if model_root and delta > 0.0:
		var yaw_rate := angle_difference(_prev_model_yaw, model_root.rotation.y) / delta
		_prev_model_yaw = model_root.rotation.y
		_yaw_rate_smooth = lerpf(_yaw_rate_smooth, clampf(yaw_rate, -6.0, 6.0), clampf(10.0 * delta, 0.0, 1.0))

	_update_locomotion_and_jump_pose(delta)
	if procedural_body:
		if _weapon_rig_ref == null or not is_instance_valid(_weapon_rig_ref):
			_weapon_rig_ref = get_tree().get_first_node_in_group("weapon_rig")
		# MOVEMENT-FIX: ProceduralBody overlay (arm-swing boost /
		# foot-IK plant-locks / pelvis settle) is OFF during
		# unarmed stand/walk/run on the ground — the pure Mixamo
		# clip alone drives the body. It stays on for weapon
		# carry/aim, combat action poses, crouch and jump
		# anticipation/landing exactly as before.
		procedural_body.set_body_state(hspd_now, on_floor,
				not is_seated and not swim_mode
				and jump_phase != JumpPhase.AIRBORNE
				and not _unarmed_ground_locomotion())
		if anim_graph:
			procedural_body.set_gait(anim_graph.gait_phase())
		if _weapon_rig_ref != null and procedural_body.has_method("set_carry_state"):
			procedural_body.set_carry_state(
					int(_weapon_rig_ref.get("_current")),
					float(_weapon_rig_ref.get("_pose_weight")),
					float(_weapon_rig_ref.call("aim_blend_value"))
					if _weapon_rig_ref.has_method("aim_blend_value") else 0.0)
	if action_pose_timer > 0.0:
		action_pose_timer -= delta
		_apply_action_pose_overlay()
		if action_pose_timer <= 0.0:
			action_pose = ""
			if _skeleton:
				_skeleton.reset_bone_poses()

## Jump poses (Polish2 item1). Sign convention MEASURED for the seated
## poses: positive X swings thigh/arm FORWARD, knee fold is NEGATIVE X,
## spine +X leans forward. The old crouch/airborne poses used the exact
## opposite signs (thighs kicked back, knees hyperextended, arms behind)
## — that was the "jump completely wrong" Ashraf saw. No jump/fall clip
## exists in the project, so these blend from the live locomotion pose.
const POSE_CROUCH := {
	"Hips": Vector3(0.20, 0.0, 0.0), "Spine": Vector3(0.32, 0.0, 0.0),
	"Spine1": Vector3(0.20, 0.0, 0.0), "Head": Vector3(-0.30, 0.0, 0.0),
	"LeftUpLeg": Vector3(0.92, 0.0, 0.05), "RightUpLeg": Vector3(0.92, 0.0, -0.05),
	"LeftLeg": Vector3(-1.35, 0.0, 0.0), "RightLeg": Vector3(-1.35, 0.0, 0.0),
	"LeftFoot": Vector3(0.42, 0.0, 0.0), "RightFoot": Vector3(0.42, 0.0, 0.0),
	"LeftArm": Vector3(-0.55, 0.0, 0.50), "RightArm": Vector3(-0.55, 0.0, -0.50),
	"LeftForeArm": Vector3(0.15, 0.0, 0.0), "RightForeArm": Vector3(0.15, 0.0, 0.0),
}
const POSE_JUMP_RISE := {
	"Hips": Vector3(0.10, 0.0, 0.0), "Spine": Vector3(0.14, 0.0, 0.0),
	"Spine1": Vector3(0.10, 0.0, 0.0), "Head": Vector3(-0.16, 0.0, 0.0),
	"LeftUpLeg": Vector3(1.15, 0.0, 0.05), "RightUpLeg": Vector3(-0.45, 0.0, -0.05),
	"LeftLeg": Vector3(-1.30, 0.0, 0.0), "RightLeg": Vector3(-0.35, 0.0, 0.0),
	"LeftFoot": Vector3(0.35, 0.0, 0.0), "RightFoot": Vector3(-0.35, 0.0, 0.0),
	"LeftArm": Vector3(0.95, 0.0, 0.45), "RightArm": Vector3(0.95, 0.0, -0.45),
	"LeftForeArm": Vector3(0.30, 0.0, 0.0), "RightForeArm": Vector3(0.30, 0.0, 0.0),
}
const POSE_JUMP_FALL := {
	"Hips": Vector3(0.14, 0.0, 0.0), "Spine": Vector3(0.20, 0.0, 0.0),
	"Spine1": Vector3(0.14, 0.0, 0.0), "Head": Vector3(-0.22, 0.0, 0.0),
	"LeftUpLeg": Vector3(0.55, 0.0, 0.05), "RightUpLeg": Vector3(0.30, 0.0, -0.05),
	"LeftLeg": Vector3(-0.30, 0.0, 0.0), "RightLeg": Vector3(-0.45, 0.0, 0.0),
	"LeftFoot": Vector3(0.15, 0.0, 0.0), "RightFoot": Vector3(0.15, 0.0, 0.0),
	"LeftArm": Vector3(0.15, 0.0, 0.85), "RightArm": Vector3(0.15, 0.0, -0.85),
	"LeftForeArm": Vector3(0.22, 0.0, 0.0), "RightForeArm": Vector3(0.22, 0.0, 0.0),
}
const POSE_LAND := {
	"Hips": Vector3(0.22, 0.0, 0.0), "Spine": Vector3(0.34, 0.0, 0.0),
	"Spine1": Vector3(0.22, 0.0, 0.0), "Head": Vector3(-0.32, 0.0, 0.0),
	"LeftUpLeg": Vector3(0.98, 0.0, 0.07), "RightUpLeg": Vector3(0.82, 0.0, -0.07),
	"LeftLeg": Vector3(-1.42, 0.0, 0.0), "RightLeg": Vector3(-1.25, 0.0, 0.0),
	"LeftFoot": Vector3(0.42, 0.0, 0.0), "RightFoot": Vector3(0.42, 0.0, 0.0),
	"LeftArm": Vector3(0.45, 0.0, 0.58), "RightArm": Vector3(0.45, 0.0, -0.58),
	"LeftForeArm": Vector3(0.30, 0.0, 0.0), "RightForeArm": Vector3(0.30, 0.0, 0.0),
}

func _lerp_pose(a: Dictionary, b: Dictionary, k: float) -> Dictionary:
	var out := {}
	for bone_name in b:
		out[bone_name] = (a.get(bone_name, Vector3.ZERO) as Vector3).lerp(b[bone_name], k)
	return out

func _scale_pose(a: Dictionary, k: float) -> Dictionary:
	var out := {}
	for bone_name in a:
		out[bone_name] = (a[bone_name] as Vector3) * k
	return out

## MOVEMENT-FIX 2026-12-27: true only for unarmed stand/walk/run
## on the ground (no weapon out, no aim, no combat action pose,
## no crouch/seated/swim/jump). In this state NO code overlay may
## touch the body: pure mix/Idle/Walk/Run clip only.
func _unarmed_ground_locomotion() -> bool:
	if is_seated or swim_mode or is_crouching:
		return false
	if jump_phase != JumpPhase.NONE or action_pose_timer > 0.0:
		return false
	if _weapon_rig_ref == null or not is_instance_valid(_weapon_rig_ref):
		_weapon_rig_ref = get_tree().get_first_node_in_group("weapon_rig")
	if _weapon_rig_ref != null:
		# WeaponRig W_FIST = 0; _pose_weight/aim cover transitions.
		if int(_weapon_rig_ref.get("_current")) != 0:
			return false
		if float(_weapon_rig_ref.get("_pose_weight")) > 0.05:
			return false
		if bool(_weapon_rig_ref.get("aiming")):
			return false
		if _weapon_rig_ref.has_method("aim_blend_value") \
				and float(_weapon_rig_ref.call("aim_blend_value")) > 0.05:
			return false
	return true

func _update_locomotion_and_jump_pose(delta: float) -> void:
	var horiz_spd := Vector2(velocity.x, velocity.z).length()
	# MOVEMENT-FIX: unarmed ground locomotion gets NO code lean/
	# roll/bob either (pure clip); ease model_root back to neutral.
	var pure_clip := _unarmed_ground_locomotion()
	if pure_clip and model_root:
		model_root.rotation.x = lerpf(model_root.rotation.x, 0.0,
				clampf(7.0 * delta, 0.0, 1.0))
		model_root.rotation.z = lerpf(model_root.rotation.z, 0.0,
				clampf(7.0 * delta, 0.0, 1.0))
		model_root.position.y = lerpf(model_root.position.y, 0.0,
				clampf(14.0 * delta, 0.0, 1.0))
	# Forward lean grows with speed (walk ~2 deg, jog ~6, sprint ~10);
	# roll leans into turns. Model forward is -Z, so lean is -X.
	if model_root and not pure_clip:
		var lean := -deg_to_rad(2.0 + 10.0 * smoothstep(walk_speed, run_speed, horiz_spd)) \
				* smoothstep(0.3, 1.2, horiz_spd)
		# Item 7: surge lean from real acceleration — pitch into the
		# start, rock back on a hard stop (clamped, smoothed upstream).
		if jump_phase == JumpPhase.NONE:
			lean -= clampf(_lean_accel.x * 0.0032, -0.075, 0.085)
		if jump_phase == JumpPhase.AIRBORNE:
			lean -= deg_to_rad(2.0)
		model_root.rotation.x = lerpf(model_root.rotation.x, lean, clampf(7.0 * delta, 0.0, 1.0))
		var roll := clampf(_yaw_rate_smooth * horiz_spd * 0.006 - _lean_accel.y * 0.0026, -0.16, 0.16)
		if jump_phase != JumpPhase.NONE:
			roll *= 0.4
		model_root.rotation.z = lerpf(model_root.rotation.z, roll, clampf(7.0 * delta, 0.0, 1.0))

	if jump_phase != JumpPhase.NONE:
		# FIX WS-A jump animation: the library has real takeoff /
		# airborne / landing clips (Jump_Start / Jump_Loop /
		# Jump_Land) but only Jump_Loop was used, at timescale 1
		# (2.5 s clip crawled through a 0.68 s arc) with a slow
		# 3.2/s weight ramp, while anticipation/landing gated the
		# graph OFF and pose-blended -- three pose owners per jump
		# = the funny/unrealistic jump Ashraf saw. Now the graph
		# stays active for the whole jump: Jump_Start crouch ->
		# Jump_Loop at 2.1x -> Jump_Land one-shot at 2.6x over
		# live locomotion, fast action ramps.
		if anim_graph:
			anim_graph.set_active(true)
			if jump_phase == JumpPhase.ANTICIPATION:
				anim_graph.set_action_loop("wsb/Jump_Start", 1.0, 0.55, 10.0)
				anim_graph.set_locomotion(Vector2.ZERO)
				_current_anim = "Jump_Start"
				if model_root:
					model_root.position.y = 0.0
			elif jump_phase == JumpPhase.AIRBORNE:
				anim_graph.set_action_loop("wsb/Jump_Loop", 1.0, 2.1, 9.0)
				anim_graph.set_locomotion(Vector2.ZERO)
				_current_anim = "Jump_Loop"
				if model_root:
					model_root.position.y = 0.0
			else: # LANDING
				if jump_phase != _prev_jump_phase:
					anim_graph.oneshot_full("wsb/Jump_Land", 2.6)
					anims_played["Jump_Land"] = anims_played.get("Jump_Land", 0) + 1
				anim_graph.set_action_loop("", 0.0, 1.0, 9.0)
				var yaw_l := model_root.rotation.y if model_root else 0.0
				var fwd_l := Vector2(-sin(yaw_l), -cos(yaw_l))
				var right_l := Vector2(cos(yaw_l), -sin(yaw_l))
				var vel_l := Vector2(velocity.x, velocity.z)
				anim_graph.set_locomotion(
						Vector2(vel_l.dot(right_l), vel_l.dot(fwd_l)), _yaw_vel)
				# Label coherence: landing one-shot plays over
				# locomotion; at run speed the gait is the label.
				var hspd_l := Vector2(velocity.x, velocity.z).length()
				_current_anim = "Jump_Land" if hspd_l < 3.4 else \
						("Sprint" if hspd_l > 7.7 else "Jog")
				if model_root:
					var dur_l := LANDING_TIME * (0.65 + 0.55 * _land_strength)
					var k_l := clampf(_pose_blend_t / maxf(dur_l, 0.001), 0.0, 1.0)
					model_root.position.y = -0.05 * _land_strength * sin(PI * k_l)
			if jump_phase != _prev_jump_phase:
				_pose_blend_t = 0.0
				if jump_phase == JumpPhase.AIRBORNE:
					_peak_fall_speed = 0.0
					anims_played["Jump_Loop"] = anims_played.get("Jump_Loop", 0) + 1
			_prev_jump_phase = jump_phase
			_pose_blend_t += delta
			return
		if jump_phase != _prev_jump_phase:
			# Blend FROM the live pose (locomotion/crouch/air) — no snaps.
			capture_pose_blend_start()
			_pose_blend_t = 0.0
			if jump_phase == JumpPhase.AIRBORNE:
				_peak_fall_speed = 0.0
		_prev_jump_phase = jump_phase
		_pose_blend_t += delta
		if _anim_player and _anim_player.is_playing():
			_anim_player.pause()
		if jump_phase == JumpPhase.ANTICIPATION:
			var k := clampf(_pose_blend_t / maxf(JUMP_ANTICIPATION_TIME, 0.001), 0.0, 1.0)
			apply_pose_blend(_scale_pose(POSE_CROUCH, 0.55), k * k)
			if model_root:
				model_root.position.y = -0.075 * k
		elif jump_phase == JumpPhase.AIRBORNE:
			# Distinct rise (tuck + arms up) vs fall (legs reach down,
			# arms out) crossfaded by vertical velocity through apex.
			var fall_k := smoothstep(1.4, -1.4, velocity.y)
			var target := _lerp_pose(POSE_JUMP_RISE, POSE_JUMP_FALL, fall_k)
			var k := clampf(_pose_blend_t / 0.16, 0.0, 1.0)
			apply_pose_blend(target, 1.0 - (1.0 - k) * (1.0 - k))
			if model_root:
				model_root.position.y = 0.0
		elif jump_phase == JumpPhase.LANDING:
			# Dip depth/duration scale with impact speed; movement is
			# never blocked, pose recovers into the locomotion clip.
			var dur := LANDING_TIME * (0.65 + 0.55 * _land_strength)
			var k := clampf(_pose_blend_t / maxf(dur, 0.001), 0.0, 1.0)
			if k < 0.45:
				apply_pose_blend(_scale_pose(POSE_LAND, _land_strength), smoothstep(0.0, 0.45, k))
			else:
				apply_pose_blend(POSE_STAND, smoothstep(0.45, 1.0, k))
			if model_root:
				model_root.position.y = -0.13 * _land_strength * sin(PI * k)
		return

	_prev_jump_phase = JumpPhase.NONE
	if anim_graph and not is_seated and not swim_mode:
		anim_graph.set_active(true)
		anim_graph.set_action_loop("", 0.0)
	if model_root and not pure_clip:
		# Stepping-turn bob: small weight shift while turning in place.
		var bob := sin(float(Time.get_ticks_msec()) * 0.011) * 0.018 * _turn_amount
		model_root.position.y = lerpf(model_root.position.y, bob, clampf(14.0 * delta, 0.0, 1.0))

	# Gait by speed with hysteresis; playback scale matched to each
	# variant's measured native speed so feet track the ground.
	var target_anim := "Idle"
	var native := 1.0
	var scale_cap := 1.0
	var jog_lo := 4.0 if _current_anim in ["Jog", "Sprint"] else 4.4
	var sprint_lo := 7.3 if _current_anim == "Sprint" else 7.7
	if horiz_spd <= 0.35 and _turn_amount > 0.22:
		# Item 7: feet step through the turn instead of pivoting frozen
		# in Idle. Cadence follows yaw rate.
		target_anim = "WalkFast"
		native = WALKFAST_NATIVE_SPEED
		scale_cap = WALK_SCALE_MAX
	elif horiz_spd > sprint_lo:
		target_anim = "Sprint"
		native = SPRINT_NATIVE_SPEED
		scale_cap = RUN_SCALE_MAX
	elif horiz_spd > jog_lo:
		target_anim = "Jog"
		native = JOG_NATIVE_SPEED
		scale_cap = RUN_SCALE_MAX
	elif horiz_spd > 0.35:
		target_anim = "WalkFast"
		native = WALKFAST_NATIVE_SPEED
		scale_cap = WALK_SCALE_MAX
	if anim_graph and anim_graph.is_active_graph():
		# WS-B BlendSpace2D: real local velocity (strafe/backpedal
		# while aiming included), foot-synced by speed_k/TimeScale.
		var yaw := model_root.rotation.y if model_root else 0.0
		var fwd2 := Vector2(-sin(yaw), -cos(yaw))
		var right2 := Vector2(cos(yaw), -sin(yaw))
		var vel2 := Vector2(velocity.x, velocity.z)
		anim_graph.set_locomotion(
				Vector2(vel2.dot(right2), vel2.dot(fwd2)), _yaw_vel)
		# WS-A label coherence: the label IS the blend state
		# (Walk/Jog/Sprint/Strafe/Backpedal/Crouch/TurnInPlace),
		# never a separate threshold table that can disagree.
		target_anim = anim_graph.gait_label()
		if _current_anim != target_anim:
			anims_played[target_anim] = anims_played.get(target_anim, 0) + 1
		_current_anim = target_anim
	elif _anim_player:
		if target_anim == "Idle":
			_anim_player.speed_scale = 1.0
		elif horiz_spd <= 0.35 and target_anim == "WalkFast":
			_anim_player.speed_scale = clampf(absf(_yaw_vel) * 0.42, 0.55, 1.35)
		else:
			var want_scale := clampf(horiz_spd / native, WALK_SCALE_MIN, scale_cap)
			if _current_anim == target_anim:
				_anim_player.speed_scale = lerpf(_anim_player.speed_scale, want_scale, clampf(11.0 * delta, 0.0, 1.0))
			else:
				_anim_player.speed_scale = want_scale
		_play_anim(target_anim, true)

## Procedural overlay (Program 5 item 7), applied in _process AFTER the
## AnimationPlayer's physics-callback update so it adds to the clip pose.
## Guarded to once per physics frame so render-rate > physics-rate can
## never accumulate offsets. WeaponRig (priority 60) runs after this and
## blends the arms to carry/aim, so arm offsets here only show unarmed.
## Program 7 item 1: place the on-foot camera every render frame.
## Position is computed from the hero's CURRENT transform (no positional
## lag/jitter); only distance/shoulder/aim blend are smoothed, pull-in
## fast (collision) and push-out slow. Collision is a ray from the
## chest pivot on the static layer, re-cast past cam_passthrough slabs,
## clamped to CAM_MIN_DIST so the camera can never enter the hero body
## (backed against a wall it may clip the wall, never the hero — he
## stays visible, no fade needed) and floored at CAM_MIN_H above his
## feet so it can never go under the ground. Orientation is the exact
## yaw/pitch basis, so movement/aim directions are unchanged.
func _update_hero_camera(delta: float) -> void:
	if camera == null or camera_pivot == null or is_seated:
		return
	if not camera.current:
		return
	if not camera.top_level:
		camera.top_level = true
	# Hero must never stay hidden on foot (stuck interior-cam hide).
	if control_enabled and not visible:
		visible = true
	_cam_pitch = clampf(_cam_pitch, CAM_PITCH_MIN, CAM_PITCH_MAX)
	_cam_yaw = wrapf(_cam_yaw, -PI, PI)
	# PROF WS-B ROOT CAUSE (pistol hidden in aim from behind): the
	# over-shoulder aim camera only ever triggered on desktop RMB —
	# touch AIM (the actual Android control) never moved the camera,
	# so the gun stayed behind the torso at chase distance. Aim now
	# also reads the touch AIM disc and the WeaponRig aim state
	# (covers the post-shot aim-hold through a burst).
	if _touch_controls_ref == null or not is_instance_valid(_touch_controls_ref):
		_touch_controls_ref = get_tree().get_first_node_in_group("touch_controls")
	if _weapon_rig_ref == null or not is_instance_valid(_weapon_rig_ref):
		_weapon_rig_ref = get_tree().get_first_node_in_group("weapon_rig")
	var touch_aim := _touch_controls_ref != null \
		and bool(_touch_controls_ref.get("touch_aim_held"))
	var rig_aim := _weapon_rig_ref != null \
		and bool(_weapon_rig_ref.get("aiming")) \
		and bool(_weapon_rig_ref.get("pose_enabled"))
	var aiming := control_enabled and not swim_mode and (Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or touch_aim or rig_aim)
	_cam_aim_blend = move_toward(_cam_aim_blend, 1.0 if aiming else 0.0, delta * 7.0)
	var hspd := Vector2(velocity.x, velocity.z).length()
	# P10-2A auto-centre: at jog/sprint with no recent drag look, the
	# camera eases behind the direction of travel (GTA-style) so the
	# player is not steering blind after a look-around. Slow enough
	# to never fight input; aiming/manual look always wins.
	_cam_manual_t = maxf(_cam_manual_t - delta, 0.0)
	if control_enabled and not aiming and not swim_mode \
			and _cam_manual_t <= 0.0 and hspd > 4.5:
		var travel_yaw := atan2(-velocity.x, -velocity.z)
		var diff := angle_difference(_cam_yaw, travel_yaw)
		if absf(diff) > 0.04:
			_cam_yaw = wrapf(_cam_yaw + clampf(diff,
				-0.55 * delta, 0.55 * delta), -PI, PI)
	# P10-2A spring smoothing of the RENDERED angles (target stays
	# exact for movement/aim). Snap on teleports/big scripted turns.
	if absf(angle_difference(_cam_yaw_smooth, _cam_yaw)) > 1.2:
		_cam_yaw_smooth = _cam_yaw
	else:
		_cam_yaw_smooth = lerp_angle(_cam_yaw_smooth, _cam_yaw,
			clampf(15.0 * delta, 0.0, 1.0))
	_cam_pitch_smooth = lerpf(_cam_pitch_smooth, _cam_pitch,
		clampf(15.0 * delta, 0.0, 1.0))
	_land_dip = lerpf(_land_dip, 0.0, clampf(9.0 * delta, 0.0, 1.0))
	var want_dist := lerpf(CAM_DIST, CAM_DIST_SPRINT, smoothstep(jog_speed, run_speed, hspd))
	# PROF2 WS-B weapon-dependent aim framing: pistol reads best
	# tight/centred (hands near crosshair); long guns need more
	# shoulder offset + a touch more distance or the receiver/
	# barrel hide behind the head/torso (only stock visible).
	var aim_dist := pistol_aim_cam_dist # PROF3 WS-A pistol framing
	var aim_shoulder := pistol_aim_cam_shoulder
	if _weapon_rig_ref != null and _weapon_rig_ref.has_method("current_weapon"):
		if int(_weapon_rig_ref.call("current_weapon")) in [2, 3, 5]:
			aim_dist = 2.15
			aim_shoulder = 0.68
	want_dist = lerpf(want_dist, aim_dist, _cam_aim_blend)
	var want_shoulder := lerpf(CAM_SHOULDER, aim_shoulder, _cam_aim_blend)
	_cam_shoulder_smooth = lerpf(_cam_shoulder_smooth, want_shoulder, clampf(8.0 * delta, 0.0, 1.0))
	# PROF WS-B recoil camera micro-kick: pitch rides the WeaponRig
	# recoil spring (peak ~1.5 deg, settles with it) so each shot
	# visibly nudges the frame at 15 fps without walking the aim.
	cam_recoil_offset = 0.0
	if _weapon_rig_ref != null and _weapon_rig_ref.has_method("recoil_value"):
		cam_recoil_offset = 0.14 * clampf( # PROF2: recoil nudge readable at 15 fps
			float(_weapon_rig_ref.call("recoil_value")), 0.0, 0.6) \
			* _cam_aim_blend
	var basis_cam := Basis(Vector3.UP, _cam_yaw_smooth) * Basis(Vector3.RIGHT, _cam_pitch_smooth + cam_recoil_offset)
	# P8-B3: swim camera rides low over the water, pivot at the head.
	# P10-2A: pivot spring-lags a touch at speed + landing dip +
	# stride-synced bob (phase from the locomotion clip, so the bob
	# lands with the feet -- footstep-sync feel without new audio).
	# PROF WS-B: aim pivot rises toward eye level so the camera
	# looks along the raised gun, not down over the chest.
	var pivot_target := global_position + Vector3(0.0,
		0.42 if swim_mode else _cam_pivot_h + 0.10 * _cam_aim_blend, 0.0)
	if not _cam_pivot_init or _cam_pivot_smooth.distance_to(pivot_target) > 5.0:
		_cam_pivot_smooth = pivot_target
		_cam_pivot_init = true
	else:
		var prate := clampf((13.0 + hspd * 1.1) * delta, 0.0, 1.0)
		_cam_pivot_smooth.x = lerpf(_cam_pivot_smooth.x, pivot_target.x, prate)
		_cam_pivot_smooth.z = lerpf(_cam_pivot_smooth.z, pivot_target.z, prate)
		_cam_pivot_smooth.y = lerpf(_cam_pivot_smooth.y, pivot_target.y,
			clampf(24.0 * delta, 0.0, 1.0))
	var pivot_world := _cam_pivot_smooth
	pivot_world.y -= _land_dip
	if not swim_mode and is_on_floor() and hspd > 1.0 and anim_graph \
			and anim_graph.is_active_graph():
		var phase: float = anim_graph.gait_phase()
		pivot_world.y += sin(phase * TAU * 2.0) * 0.012 * \
			clampf(hspd / jog_speed, 0.0, 1.0)
	var desired := pivot_world + basis_cam * Vector3(_cam_shoulder_smooth, 0.0, want_dist)
	# Collision pull-in (static layer only; vehicles never collapse it).
	var allowed := want_dist
	var world := get_world_3d()
	if world != null:
		var q := PhysicsRayQueryParameters3D.create(pivot_world, desired, 1)
		q.exclude = [get_rid()]
		var hit := world.direct_space_state.intersect_ray(q)
		var guard := 0
		while not hit.is_empty() and guard < 3:
			var col_obj: Object = hit.get("collider")
			if col_obj is Node and (col_obj as Node).is_in_group("cam_passthrough"):
				q.exclude.append(hit["rid"])
				hit = world.direct_space_state.intersect_ray(q)
				guard += 1
			else:
				break
		if not hit.is_empty():
			var hit_pos: Vector3 = hit["position"]
			allowed = clampf(pivot_world.distance_to(hit_pos) - 0.30, CAM_MIN_DIST, want_dist)
	# Asymmetric smoothing: snap in for walls, ease back out.
	var rate := 20.0 if allowed < _cam_dist_smooth else 5.0
	_cam_dist_smooth = lerpf(_cam_dist_smooth, allowed, clampf(rate * delta, 0.0, 1.0))
	_cam_dist_smooth = clampf(_cam_dist_smooth, CAM_MIN_DIST, CAM_DIST_SPRINT)
	var cam_pos := pivot_world + basis_cam * Vector3(_cam_shoulder_smooth, 0.0, _cam_dist_smooth)
	cam_pos.y = maxf(cam_pos.y, global_position.y + (0.34 if swim_mode else CAM_MIN_H))
	# Preserve melee camera shake: MeleeSystem writes a small random
	# cam.position offset while shaking (and ZERO otherwise — the
	# original bug). A near-origin position here is that shake offset.
	if camera.position.length() > 0.0001 and camera.position.length() < 0.10:
		cam_pos += basis_cam * camera.position
	camera.global_transform = Transform3D(basis_cam, cam_pos)
	if camera_pivot:
		camera_pivot.rotation.y = _cam_yaw
	if spring_arm:
		spring_arm.rotation.x = _cam_pitch
		spring_arm.position.x = _cam_shoulder_smooth

func _process(delta: float) -> void:
	if is_seated:
		# WS-B natural2 root cause: CoastalHeroAdapter._physics_process
		# returns early while seated and never calls super, so the
		# seated pose re-assert + wheel IK in _physics_process NEVER
		# ran in the main scene (hands stayed at the static base pose,
		# steering smooth stayed 0). Re-assert at render rate here:
		# authoritative seated pose, both hands IK'd to the wheel grips
		# rotating with steering; during enter/exit presentation
		# (kind == "") the stored hand targets (handle/frame) are
		# re-applied after the walk clip / pose blend writes bones.
		_car_steer_smooth = lerpf(_car_steer_smooth, _car_steer,
				clampf(10.0 * delta, 0.0, 1.0))
		match _seated_pose_kind:
			"car":
				_apply_pose_full(POSE_CAR)
				_apply_wheel_grip_ik()
			"scooter":
				_apply_pose_full(POSE_SCOOTER)
			"bike":
				_apply_pose_full(POSE_BIKE)
			_:
				_apply_hand_ik()
		return
	if jump_phase != JumpPhase.NONE or _skeleton == null:
		return
	if swim_mode:
		# P8-B3 freestyle overlay: alternating arm windmill + head up,
		# added to the slowed Jog clip once per physics frame.
		var pf2 := Engine.get_physics_frames()
		if pf2 == _overlay_phys_frame:
			return
		_overlay_phys_frame = pf2
		var hspd2 := Vector2(velocity.x, velocity.z).length()
		var amp := clampf(hspd2 / 3.2, 0.25, 1.15)
		var ph := swim_stroke_phase * TAU
		_add_bone_offset("LeftArm", Vector3(sin(ph) * 1.55 * amp, 0.0, 0.35))
		_add_bone_offset("RightArm", Vector3(sin(ph + PI) * 1.55 * amp, 0.0, -0.35))
		_add_bone_offset("LeftForeArm", Vector3(0.55 + cos(ph) * 0.4, 0.0, 0.0))
		_add_bone_offset("RightForeArm", Vector3(0.55 + cos(ph + PI) * 0.4, 0.0, 0.0))
		_add_bone_offset("Head", Vector3(-0.62, sin(ph) * 0.30 * amp, 0.0))
		_add_bone_offset("Spine", Vector3(0.10, sin(ph) * 0.14 * amp, 0.0))
		return
	if not is_on_floor():
		return
	# MOVEMENT-FIX: no torso/shoulder/head code overlay during
	# unarmed idle/locomotion — the pure Mixamo clip alone.
	# Armed/combat/crouch keep the overlay as before.
	if _unarmed_ground_locomotion():
		return
	var pf := Engine.get_physics_frames()
	if pf == _overlay_phys_frame:
		return
	_overlay_phys_frame = pf
	var t := float(Time.get_ticks_msec()) * 0.001
	var horiz_spd := Vector2(velocity.x, velocity.z).length()
	if _current_anim == "Idle":
		# Idle variety: breathing, slow weight shift, look-around with
		# occasional larger glances, subtle shoulder shrug/roll.
		var weight_shift := sin(t * 0.65) + sin(t * 0.23) * 0.4
		_add_bone_offset("Hips", Vector3(0.0, weight_shift * 0.022, weight_shift * 0.016))
		_add_bone_offset("Spine", Vector3(sin(t * 2.1) * 0.024, weight_shift * 0.03, -weight_shift * 0.014))
		_add_bone_offset("Spine1", Vector3(sin(t * 2.1) * 0.016, 0.0, 0.0))
		var shrug := pow(maxf(sin(t * 0.31 + 1.7), 0.0), 6.0) * 0.05
		_add_bone_offset("LeftShoulder", Vector3(0.0, 0.0, sin(t * 2.1) * 0.014 + shrug))
		_add_bone_offset("RightShoulder", Vector3(0.0, 0.0, -sin(t * 2.1) * 0.014 - shrug))
		var glance := sin(t * 0.37) * 0.55 + sin(t * 0.91 + 2.0) * 0.30
		var want_head := clampf(glance, -0.62, 0.62)
		_head_yaw_smooth = lerpf(_head_yaw_smooth, want_head, clampf(2.2 * delta, 0.0, 1.0))
		_add_bone_offset("Head", Vector3(cos(t * 0.9) * 0.02 + pow(maxf(sin(t * 0.43), 0.0), 4.0) * 0.10,
				_head_yaw_smooth, sin(t * 0.53) * 0.03))
		return
	# Locomotion: shoulder counter-rotation against the hips (the clips'
	# arm swing is already stride-amplified; this adds the torso twist
	# that sells it), head leads toward travel/aim direction.
	var phase := 0.0
	if anim_graph and anim_graph.is_active_graph():
		phase = anim_graph.gait_phase() # WS-A: legacy player is empty under the graph
	elif _anim_player and _anim_player.current_animation != "" and _anim_player.current_animation_length > 0.0:
		phase = _anim_player.current_animation_position / _anim_player.current_animation_length
	var stride := sin(phase * TAU)
	var k := smoothstep(0.4, 6.5, horiz_spd)
	if k > 0.01:
		_add_bone_offset("Spine1", Vector3(0.0, stride * 0.085 * k, stride * 0.020 * k))
		_add_bone_offset("Chest", Vector3(0.0, stride * 0.055 * k, 0.0))
		_add_bone_offset("Hips", Vector3(0.0, -stride * 0.035 * k, -stride * 0.016 * k))
		_add_bone_offset("LeftShoulder", Vector3(stride * 0.05 * k, 0.0, stride * 0.035 * k))
		_add_bone_offset("RightShoulder", Vector3(-stride * 0.05 * k, 0.0, stride * 0.035 * k))
	var want_head := 0.0
	if model_root and _last_move_dir.length_squared() > 0.01 and horiz_spd > 0.4:
		var move_yaw := atan2(-_last_move_dir.x, -_last_move_dir.z)
		want_head = clampf(angle_difference(model_root.rotation.y, move_yaw), -0.75, 0.75) * 0.58
	_head_yaw_smooth = lerpf(_head_yaw_smooth, want_head, clampf(7.0 * delta, 0.0, 1.0))
	_add_bone_offset("Head", Vector3(0.05 * k, _head_yaw_smooth, -stride * 0.018 * k))

func _add_bone_offset(bone_name: String, euler_rad: Vector3) -> void:
	var idx := _skeleton.find_bone(bone_name)
	if idx < 0:
		return
	var q := _skeleton.get_bone_pose_rotation(idx) * Quaternion.from_euler(euler_rad)
	_skeleton.set_bone_pose_rotation(idx, q)

func reset_on_foot_after_exit(facing_yaw: float) -> void:
	if swim_mode:
		set_swim_mode(false)
	rotation = Vector3.ZERO
	velocity = Vector3.ZERO
	touch_move_input = Vector2.ZERO
	touch_sprint = false
	touch_jump = false
	auto_move_input = Vector2.ZERO
	auto_sprint = false
	auto_jump = false
	jump_phase = JumpPhase.NONE
	_prev_jump_phase = JumpPhase.NONE
	_was_in_air = false
	_peak_fall_speed = 0.0
	_jump_timer = 0.0
	set_crouch(false)
	touch_crouch = false
	_touch_crouch_prev = false
	clear_look()
	action_pose = ""
	action_pose_timer = 0.0
	_hand_ik_targets.clear()
	_presentation_pose_owned = false
	_car_steer = 0.0
	_car_steer_smooth = 0.0
	_yaw_vel = 0.0
	_turn_amount = 0.0
	_lean_accel = Vector2.ZERO
	_last_set_yaw = facing_yaw
	_cam_yaw = facing_yaw
	if _cam_pitch < CAM_PITCH_MIN or _cam_pitch > CAM_PITCH_MAX:
		_cam_pitch = -0.20
	_cam_aim_blend = 0.0
	_cam_yaw_smooth = _cam_yaw
	_cam_pitch_smooth = _cam_pitch
	_cam_pivot_init = false
	_land_dip = 0.0
	_cam_dist_smooth = 3.2 # ease out to full framing, no snap
	_sync_camera_angles()
	if model_root:
		model_root.rotation = Vector3(0.0, facing_yaw, 0.0)
	if _skeleton:
		_skeleton.reset_bone_poses()
	if anim_graph:
		anim_graph.set_active(true)
		anim_graph.set_action_loop("", 0.0)
		anim_graph.set_upper_loop("", 0.0)
		anim_graph.set_locomotion(Vector2.ZERO)
	_play_anim("Idle")

func set_seated_mode(seated: bool, seat_anchor: Node3D = null) -> void:
	if seated and swim_mode:
		set_swim_mode(false)
	if seated:
		set_crouch(false)
		touch_crouch = false
		_touch_crouch_prev = false
	is_seated = seated
	if not seated:
		_hand_ik_targets.clear()
		_presentation_pose_owned = false
		_car_steer = 0.0
		_car_steer_smooth = 0.0
	# WS-B carfix: default seated pose is the bike pose; car/scooter
	# callers immediately override via apply_car/scooter_seated_pose().
	_seated_pose_kind = "bike" if seated else ""
	if procedural_body:
		procedural_body.set_body_state(0.0, false, not seated)
		if seated:
			procedural_body.clear_look_target()
			procedural_body.clear_hand_target("left")
			procedural_body.clear_hand_target("right")
	if anim_graph:
		anim_graph.set_action_loop("", 0.0)
		anim_graph.set_upper_loop("", 0.0)
		anim_graph.set_active(not seated)
	jump_phase = JumpPhase.NONE
	_was_in_air = false
	if _col_shape:
		_col_shape.disabled = seated
	if seated and seat_anchor != null:
		velocity = Vector3.ZERO
		global_transform = seat_anchor.global_transform
		if model_root:
			model_root.position = Vector3.ZERO
			model_root.rotation = Vector3.ZERO
		if _anim_player and _anim_player.is_playing():
			_anim_player.pause()
		_apply_seated_pose(true)
	elif seated:
		# Polish item 2: seated without an anchor used to fall into the
		# on-foot branch (Idle clip, standing pose) — the scooter rider
		# stood upright on the seat. Seat him properly instead.
		velocity = Vector3.ZERO
		if model_root:
			model_root.position = Vector3.ZERO
			model_root.rotation = Vector3.ZERO
		if _anim_player and _anim_player.is_playing():
			_anim_player.pause()
		_apply_seated_pose(true)
	else:
		_apply_seated_pose(false)
		if model_root:
			model_root.position = Vector3.ZERO
			model_root.rotation = Vector3.ZERO
		_play_anim("Idle", true)

## Polish items 2+6: seated poses as blendable bone targets.
## Measured with test_polish26_pose.gd (bone positions rel. hero origin,
## forward = -Z): positive arm/leg X rotation swings the limb FORWARD.
## The old bike pose left hands 0.51 m ahead of the origin at grip
## height but 0.25 m short of the bars once anchored, and feet dangling
## at y 0.25; the values below put hands on the grips and feet up/back
## on the pegs. Blending captures the live standing/walking pose first,
## so mount/entry transitions ease instead of snapping from a frozen
## pose (the instant teleport-flip Ashraf read as "mounting backwards").
const POSE_BIKE := {
	"Hips": Vector3(0.15, 0.0, 0.0), "Spine": Vector3(0.30, 0.0, 0.0),
	"Spine1": Vector3(0.20, 0.0, 0.0), "Neck": Vector3(-0.10, 0.0, 0.0), "Head": Vector3(-0.38, 0.0, 0.0),
	"LeftUpLeg": Vector3(1.25, 0.0, 0.28), "RightUpLeg": Vector3(1.25, 0.0, -0.28),
	"LeftLeg": Vector3(-1.55, 0.0, 0.0), "RightLeg": Vector3(-1.55, 0.0, 0.0),
	"LeftFoot": Vector3(0.25, 0.0, 0.0), "RightFoot": Vector3(0.25, 0.0, 0.0),
	"LeftArm": Vector3(0.95, 0.72, 0.68), "RightArm": Vector3(0.95, -0.72, -0.68),
	"LeftForeArm": Vector3(0.10, 0.0, 0.0), "RightForeArm": Vector3(0.10, 0.0, 0.0),
}
const POSE_SCOOTER := {
	"Hips": Vector3(0.06, 0.0, 0.0), "Spine": Vector3(0.14, 0.0, 0.0),
	"Spine1": Vector3(0.08, 0.0, 0.0), "Neck": Vector3(-0.04, 0.0, 0.0), "Head": Vector3(-0.14, 0.0, 0.0),
	"LeftUpLeg": Vector3(1.05, 0.0, 0.10), "RightUpLeg": Vector3(1.05, 0.0, -0.10),
	"LeftLeg": Vector3(-1.05, 0.0, 0.0), "RightLeg": Vector3(-1.05, 0.0, 0.0),
	"LeftFoot": Vector3(0.10, 0.0, 0.0), "RightFoot": Vector3(0.10, 0.0, 0.0),
	"LeftArm": Vector3(1.00, 0.50, 0.50), "RightArm": Vector3(1.00, -0.50, -0.50),
	"LeftForeArm": Vector3(0.08, 0.0, 0.0), "RightForeArm": Vector3(0.08, 0.0, 0.0),
}
const POSE_CAR := {
	# WS-B carfix: deeper recline than the old pose — head sits lower
	# and further back under the roofline (sports/sedan clearance was
	# ~3-12 cm before overlay accumulation pushed it through).
	"Hips": Vector3(0.22, 0.0, 0.0), "Spine": Vector3(0.36, 0.0, 0.0),
	"Spine1": Vector3(0.24, 0.0, 0.0), "Neck": Vector3(-0.14, 0.0, 0.0),
	"Head": Vector3(-0.42, 0.0, 0.0),
	# Knees up / shins folded so feet rest at pedal height instead of
	# poking below the sill (old pose: feet 0.15 m under the floor).
	"LeftUpLeg": Vector3(1.62, 0.0, 0.06), "RightUpLeg": Vector3(1.62, 0.0, -0.06),
	"LeftLeg": Vector3(-1.15, 0.0, 0.0), "RightLeg": Vector3(-1.15, 0.0, 0.0),
	"LeftFoot": Vector3(0.20, 0.0, 0.0), "RightFoot": Vector3(0.20, 0.0, 0.0),
	# Hands up on the wheel rim (probe-measured vs cockpit wheel at
	# seat+(0,0.39,-0.34); old arms left hands in his lap).
	"LeftArm": Vector3(0.55, 0.30, 0.34), "RightArm": Vector3(0.55, -0.30, -0.34),
	"LeftForeArm": Vector3(0.95, 0.0, 0.0), "RightForeArm": Vector3(0.95, 0.0, 0.0),
}
## Standing pose target for dismount/exit blends (legs straight, arms down).
const POSE_STAND := {
	"Hips": Vector3.ZERO, "Spine": Vector3(0.04, 0.0, 0.0),
	"Spine1": Vector3(0.02, 0.0, 0.0), "Neck": Vector3.ZERO, "Head": Vector3.ZERO,
	"LeftUpLeg": Vector3(0.03, 0.0, 0.03), "RightUpLeg": Vector3(0.03, 0.0, -0.03),
	"LeftLeg": Vector3(-0.05, 0.0, 0.0), "RightLeg": Vector3(-0.05, 0.0, 0.0),
	"LeftFoot": Vector3.ZERO, "RightFoot": Vector3.ZERO,
	"LeftArm": Vector3(0.12, 0.20, 0.52), "RightArm": Vector3(0.12, -0.20, -0.52),
	"LeftForeArm": Vector3(0.08, 0.0, 0.0), "RightForeArm": Vector3(0.08, 0.0, 0.0),
}
## Standing door-reach (partial pose: unlisted bones keep captured pose).
const POSE_DOOR_REACH := {
	# WS-B natural2: base pose only — the right hand itself is IK-pinned
	# to the real handle (HeroStateController feeds the world target and
	# it tracks the swinging panel), left arm rises to brace the frame,
	# torso/head turn toward the handle instead of staring forward.
	"Hips": Vector3(0.10, -0.10, 0.0),
	"Spine": Vector3(0.24, -0.16, 0.0), "Spine1": Vector3(0.14, -0.10, 0.0),
	"Neck": Vector3(0.04, -0.14, 0.0), "Head": Vector3(0.10, -0.18, 0.0),
	"RightArm": Vector3(0.85, 0.0, -0.20), "RightForeArm": Vector3(0.25, 0.0, 0.0),
	"LeftArm": Vector3(0.55, 0.0, 0.42), "LeftForeArm": Vector3(0.35, 0.0, 0.0),
}

var _pose_blend_from: Dictionary = {}

func capture_pose_blend_start() -> void:
	_pose_blend_from.clear()
	if _skeleton == null:
		return
	for bone_name in POSE_CAR.keys():
		var idx := _skeleton.find_bone(bone_name)
		if idx >= 0:
			_pose_blend_from[bone_name] = _skeleton.get_bone_pose_rotation(idx)

## Ease listed bones from the captured pose to `targets` (t 0..1).
## Caller pauses the AnimationPlayer first so it cannot overwrite bones.
func apply_pose_blend(targets: Dictionary, t: float) -> void:
	if _skeleton == null:
		return
	var k := clampf(t, 0.0, 1.0)
	for bone_name in targets:
		var idx := _skeleton.find_bone(bone_name)
		if idx < 0:
			continue
		var rest_q := _skeleton.get_bone_rest(idx).basis.get_rotation_quaternion()
		var target_q := rest_q * Quaternion.from_euler(targets[bone_name])
		var from_q: Quaternion = _pose_blend_from.get(bone_name, rest_q)
		_skeleton.set_bone_pose_rotation(idx, from_q.slerp(target_q, k))
	_apply_hand_ik()

func _apply_pose_full(targets: Dictionary) -> void:
	if _skeleton == null:
		return
	_skeleton.reset_bone_poses()
	for bone_name in targets:
		_rotate_bone_local(bone_name, targets[bone_name])

func apply_bike_seated_pose_blend(t: float) -> void:
	apply_pose_blend(POSE_BIKE, t)

func apply_scooter_seated_pose_blend(t: float) -> void:
	apply_pose_blend(POSE_SCOOTER, t)

func apply_car_seated_pose_blend(t: float) -> void:
	apply_pose_blend(POSE_CAR, t)

## WS-B carfix: car entry/exit pose blends with per-group timing.
## Entry: legs fold FIRST (feet lift and tuck before the body slides
## across the sill — the old single-k blend dragged straight legs
## through the door/body), torso/arms settle onto the wheel after.
## Exit: torso/arms release first, legs unfold LAST (feet stay tucked
## until the hips are clear of the seat, then plant on the ground).
const _LEG_BONES := ["LeftUpLeg", "RightUpLeg", "LeftLeg", "RightLeg",
		"LeftFoot", "RightFoot"]
func _apply_pose_blend_timed(targets: Dictionary, leg_t: float,
		upper_t: float) -> void:
	if _skeleton == null:
		return
	for bone_name in targets:
		var idx := _skeleton.find_bone(bone_name)
		if idx < 0:
			continue
		var k := clampf(leg_t if bone_name in _LEG_BONES else upper_t,
				0.0, 1.0)
		var rest_q := _skeleton.get_bone_rest(idx).basis.get_rotation_quaternion()
		var target_q := rest_q * Quaternion.from_euler(targets[bone_name])
		var from_q: Quaternion = _pose_blend_from.get(bone_name, rest_q)
		_skeleton.set_bone_pose_rotation(idx, from_q.slerp(target_q, k))
	_apply_hand_ik()

## WS-B natural2 head-duck envelope: torso pitches and chin tucks as
## the head passes under the roof rail, then releases once seated /
## standing clear. Without it the head travelled at full seated height
## through the door frame plane.
func _apply_head_duck(env: float) -> void:
	if env <= 0.01:
		return
	_add_bone_offset("Spine", Vector3(0.20, 0.0, 0.0) * env)
	_add_bone_offset("Spine1", Vector3(0.15, 0.0, 0.0) * env)
	_add_bone_offset("Neck", Vector3(0.12, 0.0, 0.0) * env)
	_add_bone_offset("Head", Vector3(0.10, 0.0, 0.0) * env)

func apply_car_entry_pose_blend(t: float) -> void:
	var tc := clampf(t, 0.0, 1.0)
	# Legs fold together first (both feet lift/tuck as one), torso and
	# arms settle after; duck peaks while swinging under the rail.
	var leg := smoothstep(0.0, 0.55, tc)
	var upper := smoothstep(0.30, 1.0, tc)
	_apply_pose_blend_timed(POSE_CAR, leg, upper)
	_apply_head_duck(sin(PI * clampf((tc - 0.18) / 0.78, 0.0, 1.0)))
	_apply_hand_ik()

func apply_car_exit_pose_blend(t: float) -> void:
	var tc := clampf(t, 0.0, 1.0)
	# Reverse of entry: torso releases and ducks out first, legs stay
	# tucked together until the hips clear, then unfold to plant.
	var upper := smoothstep(0.0, 0.55, tc)
	var leg := smoothstep(0.40, 1.0, tc)
	_apply_pose_blend_timed(POSE_STAND, leg, upper)
	_apply_head_duck(sin(PI * clampf(tc / 0.82, 0.0, 1.0)))
	_apply_hand_ik()

func apply_door_reach_pose_blend(t: float) -> void:
	apply_pose_blend(POSE_DOOR_REACH, t)

func apply_stand_pose_blend(t: float) -> void:
	apply_pose_blend(POSE_STAND, t)

## WS-B natural2 hand IK (analytic two-bone, elbow pole down/out/back).
## Same deterministic approach as ProceduralBody's hand solver, but owned
## here because that layer is inactive while seated/scripted — exactly
## when door/wheel grips must hold. Targets are world-space.
func set_presentation_hand(side: String, world_pos: Vector3,
		weight: float) -> void:
	if weight <= 0.01:
		_hand_ik_targets.erase(side)
	else:
		_hand_ik_targets[side] = [world_pos, clampf(weight, 0.0, 1.0)]

func clear_presentation_hands() -> void:
	_hand_ik_targets.clear()

## Apply stored hand targets immediately (walk-clip beats where no
## pose blend runs this frame).
func apply_hand_ik_now() -> void:
	_apply_hand_ik()

## Live steering feed from HeroStateController (ON_CAR). sink = seat
## sink for this category, so grip height matches the glued origin.
func set_car_steering(steer: float, sink: float) -> void:
	_car_steer = clampf(steer, -1.0, 1.0)
	_car_seat_sink = sink

func _bone_world_pos(bone_name: String) -> Vector3:
	var idx := _skeleton.find_bone(bone_name)
	if idx < 0:
		return global_position
	return _skeleton.global_transform \
			* _skeleton.get_bone_global_pose(idx).origin

func _aim_arm_bone(bone_name: String, current_dir: Vector3,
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
	var new_global := (skel_basis.inverse() * Basis(rw_blend)
			* skel_basis * global_basis).orthonormalized()
	var parent := _skeleton.get_bone_parent(idx)
	var parent_basis := _skeleton.get_bone_global_pose(parent).basis \
			.orthonormalized() if parent >= 0 else Basis.IDENTITY
	var local_basis := (parent_basis.inverse() * new_global).orthonormalized()
	_skeleton.set_bone_pose_rotation(idx,
			local_basis.get_rotation_quaternion())
	return rw_blend

func _solve_hand_ik(side: String, target: Vector3, weight: float) -> void:
	var names := ["LeftArm", "LeftForeArm", "LeftHand"] if side == "left" \
			else ["RightArm", "RightForeArm", "RightHand"]
	var shoulder := _bone_world_pos(names[0])
	var elbow := _bone_world_pos(names[1])
	var hand := _bone_world_pos(names[2])
	var len1 := shoulder.distance_to(elbow)
	var len2 := elbow.distance_to(hand)
	var to_target := target - shoulder
	if to_target.length_squared() < 0.001 or len1 < 0.01 or len2 < 0.01:
		return
	var dist := clampf(to_target.length(), 0.05, len1 + len2 - 0.012)
	var dir := to_target.normalized()
	var clamped := shoulder + dir * dist
	# Elbow pole: down + out + back in hero space (natural arm hang).
	var b := global_transform.basis
	var pole := b.z * 0.65 + b.x * (0.55 if side == "right" else -0.55) \
			+ Vector3.DOWN * 0.45
	var perp := pole - dir * pole.dot(dir)
	if perp.length_squared() < 0.001:
		perp = Vector3.DOWN - dir * dir.y
	perp = perp.normalized()
	var cos_a := clampf((len1 * len1 + dist * dist - len2 * len2)
			/ (2.0 * len1 * dist), -1.0, 1.0)
	var a1 := acos(cos_a)
	var upper_dir := dir * cos(a1) + perp * sin(a1)
	var rw := _aim_arm_bone(names[0], elbow - shoulder, upper_dir, weight)
	var elbow_new := shoulder + (rw * (elbow - shoulder))
	var fore_dir := (clamped - elbow_new).normalized()
	_aim_arm_bone(names[1], rw * (hand - elbow), fore_dir, weight)

func _apply_hand_ik() -> void:
	if _skeleton == null or _hand_ik_targets.is_empty():
		return
	for side in _hand_ik_targets:
		var entry: Array = _hand_ik_targets[side]
		_solve_hand_ik(side, entry[0], float(entry[1]))

## Both hands on the wheel rim at 9-and-3, rotating with steering.
## Wheel centre rel. hero origin: seat+(0,0.39,-0.34) in car space,
## origin glued at seat-(0,0.99+sink,0) -> (0,1.38+sink,-0.34).
## Rim radius 0.165 (cockpit torus outer 0.17); grip angle matches the
## cockpit wheel visual (rotation.z = steer*0.75, TrafficVehicleV4).
func wheel_grip_local(side: String, steer: float) -> Vector3:
	var centre := Vector3(0.0, 1.38 + _car_seat_sink, -0.34)
	var ang := steer * 0.75
	var r := 0.165
	var gx := -r if side == "left" else r
	return centre + Vector3(gx * cos(ang), gx * sin(ang),
			-0.02 * cos(ang))

func _apply_wheel_grip_ik() -> void:
	if _skeleton == null:
		return
	for side in ["left", "right"]:
		var grip := global_transform * wheel_grip_local(
				side, _car_steer_smooth)
		_solve_hand_ik(side, grip, 1.0)

## Scripted mount/entry presentation: gate locomotion physics (the
## state controller drives transform + pose), drop capsule collision so
## the hero no longer fights the car body and pops into the seat, and
## keep the walk/idle clip available for the approach leg.
func begin_scripted_presentation() -> void:
	is_seated = true
	# WS-B carfix: the sequence (walk/reach/sit blends) owns the pose;
	# no authoritative seated pose may be re-asserted over it, and the
	# procedural foot-IK/pelvis layer must fade out NOW (it previously
	# stayed active for the whole enter/drive — see _physics_process).
	_seated_pose_kind = ""
	_hand_ik_targets.clear()
	_presentation_pose_owned = false
	_car_steer = 0.0
	_car_steer_smooth = 0.0
	if procedural_body:
		procedural_body.set_body_state(0.0, false, false)
		procedural_body.clear_look_target()
		procedural_body.clear_hand_target("left")
		procedural_body.clear_hand_target("right")
	velocity = Vector3.ZERO
	if model_root:
		model_root.rotation.x = 0.0
		model_root.rotation.z = 0.0
		model_root.position.y = 0.0
	action_pose = ""
	action_pose_timer = 0.0
	if _col_shape:
		_col_shape.disabled = true
	if anim_graph:
		anim_graph.set_active(true)
		anim_graph.set_locomotion(Vector2.ZERO)
	elif _anim_player and not _anim_player.is_playing():
		_anim_player.play(_current_anim if _current_anim != "" else "Idle")

func set_presentation_walk(speed_mps: float, model_yaw: float) -> void:
	if model_root:
		model_root.rotation.y = model_yaw
	# WS-B natural2 root cause (hand never reached handle): during the
	# reach/sit beats _face_vehicle() called this every physics frame,
	# and with the graph paused it fell through to _play_anim("Idle",
	# force_resume) — restarting the Idle clip, which overwrote the
	# pose blend + hand IK at render rate. Arms hung straight down
	# through the whole reach. While a pose beat owns the bones, only
	# the model yaw updates here.
	if _presentation_pose_owned:
		return
	if anim_graph and anim_graph.is_active_graph():
		anim_graph.set_locomotion(Vector2(0.0, speed_mps))
		_current_anim = "WalkFast" if speed_mps > 0.4 else "Idle"
		return
	if _anim_player == null:
		return
	if speed_mps > 3.6:
		_anim_player.speed_scale = clampf(speed_mps / JOG_NATIVE_SPEED, 0.60, 2.15)
		_play_anim("Jog", true)
	elif speed_mps > 0.4:
		_anim_player.speed_scale = clampf(speed_mps / WALKFAST_NATIVE_SPEED, 0.60, 1.70)
		_play_anim("WalkFast", true)
	else:
		_anim_player.speed_scale = 1.0
		_play_anim("Idle", true)

func set_presentation_model_yaw(model_yaw: float) -> void:
	if model_root:
		model_root.rotation.y = model_yaw

## WS-B carfix: resume the walk/idle graph after a paused pose-blend
## beat (door reach) for the step into the doorway.
func resume_presentation_anim() -> void:
	_presentation_pose_owned = false
	if anim_graph:
		anim_graph.set_active(true)
		anim_graph.set_locomotion(Vector2.ZERO)
	elif _anim_player and not _anim_player.is_playing():
		_anim_player.play(_current_anim if _current_anim != "" else "Idle")

func pause_presentation_anim() -> void:
	_presentation_pose_owned = true
	if anim_graph:
		anim_graph.set_active(false)
	if _anim_player and _anim_player.is_playing():
		_anim_player.pause()

## WS-B mount/enter swing: real Sitting_Enter/Exit clip on the graph
## full-body one-shot, timed to the state controller's swing duration.
## Returns false when the graph is unavailable (caller pose-blends).
func play_mount_clip(entering: bool, swing_dur: float) -> bool:
	if anim_graph == null:
		return false
	anim_graph.set_active(true)
	anim_graph.set_locomotion(Vector2.ZERO)
	var clip := "wsb/Sitting_Enter" if entering else "wsb/Sitting_Exit"
	var clip_len := 1.30 if entering else 1.033
	anim_graph.oneshot_full(clip, clip_len / maxf(swing_dur, 0.05))
	return true

## WS-B combat layer passthroughs (director / melee / weapon rig).
func anim_oneshot_upper(clip: String, time_scale: float = 1.0) -> void:
	if anim_graph and anim_graph.is_active_graph():
		anim_graph.oneshot_upper(clip, time_scale)

func anim_oneshot_full(clip: String, time_scale: float = 1.0) -> void:
	if anim_graph and anim_graph.is_active_graph():
		anim_graph.oneshot_full(clip, time_scale)

func anim_set_upper_loop(clip: String, weight: float) -> void:
	if anim_graph:
		anim_graph.set_upper_loop(clip, weight)

func anim_graph_active() -> bool:
	return anim_graph != null and anim_graph.is_active_graph()

func _apply_seated_pose(seated: bool) -> void:
	if _skeleton == null:
		return
	if not seated:
		_skeleton.reset_bone_poses()
		return
	_apply_pose_full(POSE_BIKE)

## Round 6: car-driver seated pose. The generic seated pose above is
## a sport-bike crouch (knees splayed to straddle a tank) — wrong
## inside a car. This variant: thighs forward together, shins down
## toward the pedals, modest torso lean, hands forward to the steering
## wheel. Applied once on car entry (after set_seated_mode(true,
## anchor) pauses the AnimationPlayer); the bone poses persist for
## the whole drive because hero physics is gated off while seated.
## Torso lean is kept close to the bike pose so the head stays at
## ~1.69 m above the hero origin — with the seat glue offset in
## TrafficVehicleV4.get_driver_pose_world_pos() the driver's head
## clears even the lowest roof (sports, 1.205 m) with margin.
func apply_car_seated_pose() -> void:
	_seated_pose_kind = "car"
	_apply_pose_full(POSE_CAR)

func apply_scooter_seated_pose() -> void:
	_seated_pose_kind = "scooter"
	_apply_pose_full(POSE_SCOOTER)

func _rotate_bone_local(bone_name: String, euler_rad: Vector3) -> void:
	var idx := _skeleton.find_bone(bone_name)
	if idx < 0:
		return
	var rest := _skeleton.get_bone_rest(idx)
	var rot_q := Quaternion.from_euler(euler_rad)
	_skeleton.set_bone_pose_rotation(idx, rest.basis.get_rotation_quaternion() * rot_q)

func set_action_pose(pose_name: String, duration: float = 0.35) -> void:
	action_pose = pose_name
	action_pose_timer = duration

func _apply_action_pose_overlay() -> void:
	if _skeleton == null or action_pose == "":
		return
	match action_pose:
		# Polish item 6: arm X sign was backwards (positive swings the
		# arm forward, measured) — reach/pull/driving pointed behind him.
		"door_reach":
			_rotate_bone_local("RightArm", Vector3(0.95, 0.0, -0.25))
			_rotate_bone_local("RightForeArm", Vector3(0.10, 0.0, 0.0))
		"pull_out":
			_rotate_bone_local("LeftArm", Vector3(0.85, 0.35, 0.25))
			_rotate_bone_local("RightArm", Vector3(0.85, -0.35, -0.25))
		"driving":
			_rotate_bone_local("LeftArm", Vector3(0.85, 0.35, 0.35))
			_rotate_bone_local("RightArm", Vector3(0.85, -0.35, -0.35))
			_rotate_bone_local("LeftForeArm", Vector3(0.15, 0.0, 0.0))
			_rotate_bone_local("RightForeArm", Vector3(0.15, 0.0, 0.0))
		"punch":
			_rotate_bone_local("RightArm", Vector3(-1.35, 0.0, -0.15))
			_rotate_bone_local("RightForeArm", Vector3(-0.20, 0.0, 0.0))
		"aim":
			_rotate_bone_local("RightArm", Vector3(-1.30, 0.0, -0.10))
			_rotate_bone_local("LeftArm", Vector3(-1.10, 0.45, 0.15))
		"block":
			_rotate_bone_local("LeftArm", Vector3(-1.05, 0.55, 0.35))
			_rotate_bone_local("RightArm", Vector3(-1.05, -0.55, -0.35))

func _play_anim(anim_name: String, force_resume: bool = false) -> void:
	if _anim_player == null:
		return
	if anim_graph and anim_graph.is_active_graph():
		# Graph owns the pose; keep telemetry name only. Playing the
		# AnimationPlayer directly would fight the AnimationTree.
		_current_anim = anim_name
		return
	if _current_anim == anim_name and not (force_resume and not _anim_player.is_playing()):
		return
	if _anim_player.has_animation(anim_name):
		# Phase-synced crossfade between locomotion gaits: start the new
		# clip at the same stride phase so feet don't pop/teleport.
		var phase := -1.0
		if _current_anim in ["Walk", "WalkFast", "Run", "Jog", "Sprint"] \
				and anim_name in ["WalkFast", "Jog", "Sprint"] \
				and _anim_player.current_animation != "" and _anim_player.current_animation_length > 0.0:
			phase = _anim_player.current_animation_position / _anim_player.current_animation_length
		var blend_time := 0.22
		if _current_anim == "Idle" or anim_name == "Idle":
			blend_time = 0.24
		elif anim_name == "Sprint" or _current_anim == "Sprint":
			blend_time = 0.16
		_anim_player.play(anim_name, blend_time)
		if phase >= 0.0:
			_anim_player.seek(phase * _anim_player.current_animation_length, true)
		_current_anim = anim_name
		anims_played[anim_name] = anims_played.get(anim_name, 0) + 1

func get_current_anim() -> String:
	return _current_anim

func get_bone_count() -> int:
	return _skeleton.get_bone_count() if _skeleton else 0

func _find_node_of_class(node: Node, cls_name: String):
	if node.get_class() == cls_name:
		return node
	for ch in node.get_children():
		var res = _find_node_of_class(ch, cls_name)
		if res != null:
			return res
	return null
