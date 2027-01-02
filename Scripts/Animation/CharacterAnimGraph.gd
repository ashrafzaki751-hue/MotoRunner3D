class_name CharacterAnimGraph
extends Node
## Phase 1 WS-B professional animation graph (AnimationTree).
##
## One graph per character (hero / pedestrian / NPC) built in code:
##
##   locomotion BlendSpace2D (sync) -> TimeScale
##     -> full-body action Blend2   (talk / sit / swim / driving loop)
##     -> upper-body Blend2         (aim / carry loop, bone-filtered)
##     -> upper-body OneShot        (shoot / reload, bone-filtered)
##     -> full-body OneShot         (melee / hit / death / mount)
##     -> output
##
## Clips come from the shared retargeted library
## res://Assets/Animations/wsb_character_animations.res (Quaternius
## Universal Animation Library + SWAT, CC0 — see CREDITS.md), added to
## the character's existing AnimationPlayer as library "wsb". The
## character's own Idle/Walk/Run clips stay untouched and remain the
## fallback whenever the graph is deactivated (seated pose blends,
## scripted presentation, Nathan-rig peds).
##
## Foot-sync: BlendSpace points sit at each clip's MEASURED native
## ground speed (foot excursion, see build_wsb_animation_library.gd):
## Walk 1.75, Jog 3.44, Sprint 4.94, Strafe ±2.97, Back -2.70 m/s.
## Callers pass real gameplay speed; blend position = speed * speed_k
## and the locomotion TimeScale = 1 / speed_k, so foot speed equals
## ground speed by construction at every blend point (hero gameplay
## speeds are superhuman — walk 3.2 / jog 7.0 / sprint 10.6 — hence
## hero speed_k 0.466; pedestrians use 0.80).
##
## ANIMATION OVERHAUL WS-A: the locomotion node is now an
## AnimationNodeStateMachine (Locomotion BlendSpace2D <-> Crouch
## BlendSpace2D, 0.28 s crossfades) so crouch is a real graph state,
## not a pose hack. Callers may also opt into piecewise speed anchors
## (set_speed_anchors): gameplay speed -> blend position through
## measured gait anchors, TimeScale = speed/(blend*model_scale), so
## cadence stays human (walk ~2.0, jog ~3.1, sprint ~4.6 steps/s)
## instead of the old flat 2.15x timescale churn, and the hero's
## 0.90 model scale no longer leaks ~10% foot slide. Characters that
## never call set_speed_anchors keep the legacy speed_k mapping
## exactly (pedestrians/NPCs unchanged). Source clips are IN-PLACE
## (hips horizontal range ~0 in every locomotion clip, measured
## WS-A): there is no root motion to extract, so velocity-from-clip
## stride matching above is the foot-sync mechanism.
##
## LOD: near characters advance on the physics callback; far
## pedestrians switch to manual advance (manager time-slices them),
## which keeps the blend but cuts AnimationTree evaluation cost.

const LIB_PATH := "res://Assets/Animations/wsb_character_animations.res"
# ANIMATION OVERHAUL integration (WS-D variety): 50 extra clips per rig
# (Quaternius UAL2 CC0 + CMU mocap + SWAT CC0, see CREDITS.md), loaded
# as library "wsd" beside "wsb" on EVERY character graph (hero, peds,
# faction/interior/event NPCs, drivers, officers) so wsd/* clips are
# playable everywhere a graph exists. Missing file = wsb-only fallback.
const WSD_LIB_PATH := "res://Assets/Animation/wsd_variety_animations.res"
const WSD_MH_LIB_PATH := "res://Assets/Animation/wsd_variety_mh_animations.res"
const UPPER_BONES := ["Spine", "Spine1", "Spine2", "Neck", "Head",
	"LeftShoulder", "LeftArm", "LeftForeArm", "LeftHand",
	"RightShoulder", "RightArm", "RightForeArm", "RightHand",
	"LeftHandThumb1", "LeftHandThumb2", "LeftHandThumb3",
	"LeftHandIndex1", "LeftHandIndex2", "LeftHandIndex3",
	"LeftHandMiddle1", "LeftHandMiddle2", "LeftHandMiddle3",
	"LeftHandRing1", "LeftHandRing2", "LeftHandRing3",
	"LeftHandPinky1", "LeftHandPinky2", "LeftHandPinky3",
	"RightHandThumb1", "RightHandThumb2", "RightHandThumb3",
	"RightHandIndex1", "RightHandIndex2", "RightHandIndex3",
	"RightHandMiddle1", "RightHandMiddle2", "RightHandMiddle3",
	"RightHandRing1", "RightHandRing2", "RightHandRing3",
	"RightHandPinky1", "RightHandPinky2", "RightHandPinky3"]

static var _shared_lib: AnimationLibrary = null
static var _lib_cache: Dictionary = {} # Phase 2 WS-C: per-body libraries
# Integration clip census: clip name -> times actually driven (one-shot
# fired, action loop engaged, or locomotion blend point weighted).
# Verification reads this to prove wired clips play in the full game,
# not merely exist in a library.
static var _clip_census: Dictionary = {}

static func clip_census() -> Dictionary:
	return _clip_census.duplicate()

static func reset_clip_census() -> void:
	_clip_census.clear()

static func _census(clip: String) -> void:
	if clip != "":
		_clip_census[clip] = int(_clip_census.get(clip, 0)) + 1

var tree: AnimationTree = null
var speed_k: float = 0.80
var _blend_target := Vector2.ZERO
var _blend_pos := Vector2.ZERO
var _ts_target: float = 1.25
var _action_w: float = 0.0
var _action_w_target: float = 0.0
var _action_rate: float = 3.2 # blend speed; jump raises it (FIX WS-A)
var _pending_player: AnimationPlayer = null # deferred path fix below
var _pending_root: Node3D = null
var _upper_w: float = 0.0
var _upper_w_target: float = 0.0
var _manual: bool = false
var _ready_done: bool = false
var last_oneshot: String = ""
var oneshots_fired: int = 0
# WS-A speed anchors (opt-in): [[gameplay_speed, blend_y], ...]
var _anchors: Array = []
var _anchor_model_scale: float = 1.0
var _crouch_on: bool = false
var _gait_phase: float = 0.0
var _last_speed_local := Vector2.ZERO
var _last_turn_rate: float = 0.0
# WS-D variety wiring state.
var _loco_bs: AnimationNodeBlendSpace2D = null
var _crouch_bs: AnimationNodeBlendSpace2D = null
var _point_clips: Array = [] # blend point index -> clip name
var _point_lens: Array[float] = [] # blend point index -> clip length s
var _point_pos: Array = [] # blend point index -> Vector2 position
var _action_clip: String = ""
var _census_seen: Dictionary = {} # per-graph locomotion census dedupe
var turn_clips_enabled: bool = false # ped/NPC graphs opt in (setup)
var _turn_cd: float = 0.0
var walk_variety_clip: String = "" # applied walk blend clip (telemetry)
# READY-ANIM (Ashraf 2026-12-26: people move like disabled people,
# download ready movements and add them, do not fix by code):
# Mixamo bodies (hero Remy, Boss, Louise, Racer) play the downloaded
# Mixamo clips themselves (Breathing Idle / Walking / Running /
# Jump / Talking / Punching / Mma Kick / Pistol Idle / Firing Rifle,
# baked per body into Assets/Animation/mixamo_ready_*_animations.res)
# instead of retargeted variety gaits (limp/sad/drunk/hurry...) or
# code-amplified variants. States with no downloaded Mixamo clip
# (strafe/back/crouch/turn/hit/death/get-up/sit/drive/swim/reload)
# keep their ready Quaternius/CMU clips — stated plainly, not faked.
var ready_mixamo: bool = false

static func shared_library() -> AnimationLibrary:
	if _shared_lib == null:
		_shared_lib = load(LIB_PATH)
	return _shared_lib

## Phase 2 WS-C: bodies on a different skeleton (MakeHuman 53-joint
## female/gang/mission) ship a retargeted copy of the same 54 clips;
## it is added under the same "wsb" name so every clip path, blend
## point and oneshot caller works unchanged.
static func library_for(path: String) -> AnimationLibrary:
	if path == "" or path == LIB_PATH:
		return shared_library()
	if not _lib_cache.has(path):
		_lib_cache[path] = load(path)
	return _lib_cache[path]

static func ensure_library(player: AnimationPlayer,
		lib_path: String = "") -> bool:
	if player == null:
		return false
	if not player.has_animation_library("wsb"):
		var lib := library_for(lib_path)
		if lib == null:
			return false
		player.add_animation_library("wsb", lib)
	# WS-D variety library, rig-matched: MH bodies (mh_* lib) get the
	# MH retarget, Ara bodies (hero/CHR/police) the Ara retarget.
	if not player.has_animation_library("wsd"):
		var wsd_path := WSD_MH_LIB_PATH if "mh_" in lib_path else WSD_LIB_PATH
		var wsd := library_for(wsd_path)
		if wsd != null:
			player.add_animation_library("wsd", wsd)
	return true

## True when this graph's player really has the clip (fallback gate:
## every variety call site keeps its wsb clip when this is false).
func has_clip(clip: String) -> bool:
	return _pending_player != null and _pending_player.has_animation(clip)

## Length of the clip a caller asked for, for time_scale sync.
## Exact clip first: _fire() rescales a mapped wsb/wsd name by
## mapped/original, so returning the mapped length here would
## double-scale. Only when the exact name is absent (caller already
## targeting the mix clip, e.g. wsb/Rifle_Reload) is the mapped
## length returned. 0.0 when neither exists.
func clip_length(clip: String) -> float:
	if _pending_player == null or clip == "":
		return 0.0
	if _pending_player.has_animation(clip):
		return _pending_player.get_animation(clip).length
	var mapped := _map_ready(clip)
	if mapped != clip and _pending_player.has_animation(mapped):
		return _pending_player.get_animation(mapped).length
	return 0.0

## Swap locomotion blend points to variety clips (WS-D): walk point
## (index 1), jog/run point (index 2) and idle point (index 0) in
## both the default and hero custom layouts. Blend point Y moves to
## the clip's measured native ground speed so the existing
## speed_k/TimeScale foot-sync construction stays honest. Any clip
## the player lacks is skipped (previous clip kept). Returns the
## walk clip actually applied.
## READY-ANIM: attach the per-body Mixamo ready-clip library as
## "mix" and (for NPC bodies) swap locomotion points to the pure
## downloaded Idle/Walk/Run at their measured native speeds
## (Walking root travel 1.72 m / 1.033 s = 1.67 m/s; Running
## 3.11 m / 0.70 s = 4.44 m/s). Hero passes swap_locomotion=false:
## his blend points/anchors already sit on his own baked Mixamo
## Walk/Run, only action/oneshot/upper mapping changes.
func enable_ready_mixamo(lib_path: String,
		swap_locomotion: bool = true) -> bool:
	if _pending_player == null:
		return false
	if not _pending_player.has_animation_library("mix"):
		var lib := library_for(lib_path)
		if lib == null:
			return false
		_pending_player.add_animation_library("mix", lib)
	ready_mixamo = true
	if not swap_locomotion and _point_clips.size() > 3 \
			and str(_point_clips[3]) == "HeroSprint" \
			and _pending_player.has_animation("Sprint"):
		# Hero sprint: Mixamo Running variant, not Quaternius sprint.
		(_loco_bs.get_blend_point_node(3) \
			as AnimationNodeAnimation).animation = "Sprint"
		_point_clips[3] = "Sprint"
	if swap_locomotion:
		set_walk_variety("mix/Walk", 1.67, "mix/Run", 4.44,
			"mix/Idle")
		# Sprint + diagonal points: pure Mixamo Running too (no
		# Quaternius sprint/jog left on a Mixamo body).
		for idx in [3, 7, 8]:
			if idx < _point_clips.size():
				(_loco_bs.get_blend_point_node(idx) \
					as AnimationNodeAnimation).animation = "mix/Run"
				_point_clips[idx] = "mix/Run"
				_point_lens[idx] = maxf(
					_pending_player.get_animation("mix/Run").length,
					0.1)
		# CLEAN-PRO P1 (2026-12-27): downloaded Mixamo strafe/back
		# clips now exist — swap those blend points too, and the
		# crouch blend space, so no Quaternius clip drives a
		# Mixamo body's locomotion in any direction.
		var dir_points := {4: "mix/StrafeLeft", 5: "mix/StrafeRight",
			6: "mix/WalkingBackwards"}
		for idx in dir_points:
			if idx < _point_clips.size() \
					and has_clip(dir_points[idx]):
				(_loco_bs.get_blend_point_node(idx) \
					as AnimationNodeAnimation).animation = \
					dir_points[idx]
				_point_clips[idx] = dir_points[idx]
				_point_lens[idx] = maxf(_pending_player \
					.get_animation(dir_points[idx]).length, 0.1)
		if _crouch_bs != null:
			var crouch_points := ["mix/CrouchIdle", "mix/CrouchWalk",
				"mix/CrouchWalk", "mix/CrouchWalk",
				"mix/CrouchWalkBack"]
			for i in crouch_points.size():
				if has_clip(crouch_points[i]):
					(_crouch_bs.get_blend_point_node(i) \
						as AnimationNodeAnimation).animation = \
						crouch_points[i]
	return true

## READY-ANIM clip routing: every caller asking for a talk/fight/
## weapon/jump clip by its old wsb/wsd name gets the downloaded
## Mixamo clip on a Mixamo body. Unmapped names pass through to
## their ready Quaternius/CMU clip unchanged.
func _map_ready(clip: String) -> String:
	if not ready_mixamo or clip == "" or clip.begins_with("mix/"):
		return clip
	var c := clip.get_file()
	match c:
		"Idle_Talking_Loop", "Gesture_Yes", "Gesture_No", \
		"Sitting_Talking_Loop":
			return "mix/Talking"
		"Idle_Loop", "Idle_Neutral_Loop", "Idle_Torch_Loop":
			return "mix/Idle"
		# PHASE15 arms-wide idle audit (hand span measured on Remy:
		# mix/Idle 0.53-0.58, Idle_FoldArms 0.30, Idle_Lady 0.08-0.27,
		# Idle_Talking 0.20-0.25): FoldArms/Lady/Rail standing
		# variety was collapsed to mix/Idle here, so every standing
		# person shared one arms-out pose. Keep the ready CC0
		# wsd clips themselves (relaxed/folded/clasped) instead.
		"Idle_Lady_Loop", "Idle_FoldArms_Loop", "Idle_Rail_Loop", \
		"Idle_Rail_Call":
			return "wsd/" + c
		"Punch_Jab", "Punch_Cross", "Punch_Left", "Punch_Right", \
		"Melee_Hook", "Melee_Hook_Rec", "Sword_Attack":
			return "mix/Punch"
		"Kick_Left", "Kick_Right":
			return "mix/Kick"
		"Jump_Start", "Jump_Loop", \
		"Jump_Ninja_Start", "Jump_Ninja_Land":
			return "mix/Jump"
		# CLEAN-PRO P1 WS-B: armed upper body is owned by the
		# downloaded Mixamo clips (no code carry/aim overlay).
		# Aim names get the real aim clips, carry names the real
		# carry clips; each falls back to a wsb clip that exists
		# if this body somehow lacks the mix clip, so the upper
		# node never points at a missing animation.
		"Pistol_Aim_Neutral", "Pistol_Aim_Up", "Pistol_Aim_Down":
			# PistolAim is a 7.1 s sequence that lowers the gun
			# mid-loop; PistolIdle holds the gun up stably.
			return "mix/PistolIdle" if has_clip("mix/PistolIdle") \
				else clip
		"Pistol_Idle_Loop", "Gun_Idle_Low_Loop":
			return "mix/PistolIdle" if has_clip("mix/PistolIdle") \
				else clip
		"Pistol_Shoot", "Gun_Shoot_OneHand":
			# No downloaded pistol-fire clip exists; the aim
			# clip keeps the gun up through the shot and the
			# rig's model recoil + camera kick supply the kick.
			return "mix/PistolAim" if has_clip("mix/PistolAim") \
				else clip
		"Rifle_Aim", "Rifle_Aim_Idle":
			return "mix/RifleAimIdle" \
				if has_clip("mix/RifleAimIdle") else "wsb/Rifle_Aim"
		"Rifle_Carry_Walk":
			return "mix/WalkWithRifle" \
				if has_clip("mix/WalkWithRifle") \
				else "wsb/Pistol_Idle_Loop"
		"Rifle_Run":
			return "mix/RifleRun" if has_clip("mix/RifleRun") \
				else "wsb/Rifle_Run_Shoot"
		"Rifle_Run_Shoot":
			return "mix/RifleFire" if has_clip("mix/RifleFire") \
				else clip
		"Walk_Loop", "Walk_Formal_Loop", "Walk_Casual_Loop", \
		"Walk_Female_Loop", "Walk_Happy_Loop", "Walk_Hurry_Loop", \
		"Walk_Sad_Loop", "Walk_Slow_Loop", "Walk_Limp_Loop", \
		"Walk_Carry_Loop", "Walk_Drunk_Loop", "Walk_Swat_Loop", \
		"Walk_Zombie_Loop":
			return "mix/Walk"
		"Jog_Fwd_Loop", "Sprint_Loop", "Run_Female_Loop", \
		"Run_Swat_Loop":
			return "mix/Run"
		# CLEAN-PRO P1 (2026-12-27): batch 1+2 downloaded clips.
		# Every state below now plays the ready Mixamo clip on a
		# Mixamo body instead of the Quaternius/CMU stand-in.
		# Pistol reload has NO Mixamo clip (searched, does not
		# exist) — it stays on its ready wsb clip, stated plainly.
		"Rifle_Reload", "Shotgun_Reload", "SMG_Reload":
			return "mix/RifleReload"
		"Driving_Loop":
			return "mix/Driving"
		"Sitting_Enter":
			return "mix/SittingDown"
		"Sitting_Exit":
			return "mix/StandUp"
		"Sitting_Idle_Loop":
			return "mix/SittingIdle"
		"Swim_Idle_Loop":
			return "mix/TreadingWater"
		"Swim_Fwd_Loop":
			return "mix/Swimming"
		"Death01", "Death":
			return "mix/DeathFront"
		"Hit_Chest", "Hit_Head", "Hit_React1", "Hit_React2", \
		"HitRecieve", "HitRecieve_2":
			return "mix/HitReaction"
		"Hit_Knockback":
			return "mix/StumbleBackwards"
		"GetUp_FromGround":
			return "mix/GettingUp"
		"Roll":
			return "mix/FallingToRoll"
		"Turn_Left_90":
			return "wsd/Turn_Left_90" # PHASE15 span 0.02-0.35 vs mix 0.63-0.78 arms-wide
		"Turn_Right_90":
			return "wsd/Turn_Right_90"
		"Crouch_Idle_Loop":
			return "mix/CrouchIdle"
		"Crouch_Fwd_Loop":
			return "mix/CrouchWalk"
		"Strafe_Left":
			return "mix/StrafeLeft"
		"Strafe_Right":
			return "mix/StrafeRight"
		"Run_Back":
			return "mix/WalkingBackwards"
		"Wave", "Wave_Mocap":
			return "mix/Waving"
		"Idle_TalkingPhone_Loop":
			return "mix/TalkingOnPhone"
		"Push_Loop":
			return "mix/Pushing"
		"Jump_Land":
			return "mix/Landing"
	return clip

func set_walk_variety(walk_clip: String, walk_native: float,
		run_clip: String = "", run_native: float = 0.0,
		idle_clip: String = "") -> String:
	if _loco_bs == null:
		return ""
	if ready_mixamo and not walk_clip.begins_with("mix/"):
		# Variety gaits never overwrite the ready Mixamo locomotion.
		return walk_variety_clip
	if idle_clip != "" and has_clip(idle_clip) and _point_clips.size() > 0:
		(_loco_bs.get_blend_point_node(0) as AnimationNodeAnimation).animation = idle_clip
		_point_clips[0] = idle_clip
	if walk_clip != "" and has_clip(walk_clip) and _point_clips.size() > 1:
		(_loco_bs.get_blend_point_node(1) as AnimationNodeAnimation).animation = walk_clip
		if walk_native > 0.2 and _loco_bs.has_method("set_blend_point_position"):
			_loco_bs.set_blend_point_position(1, Vector2(0.0, walk_native))
		_point_clips[1] = walk_clip
		if _point_pos.size() > 1 and walk_native > 0.2:
			_point_pos[1] = Vector2(0.0, walk_native)
		if _point_lens.size() > 1 and _pending_player.has_animation(walk_clip):
			_point_lens[1] = maxf(_pending_player.get_animation(walk_clip).length, 0.1)
		walk_variety_clip = walk_clip
		_census_seen.erase(walk_clip)
	if run_clip != "" and has_clip(run_clip) and _point_clips.size() > 2:
		(_loco_bs.get_blend_point_node(2) as AnimationNodeAnimation).animation = run_clip
		if run_native > 0.2 and _loco_bs.has_method("set_blend_point_position"):
			_loco_bs.set_blend_point_position(2, Vector2(0.0, run_native))
		_point_clips[2] = run_clip
		if _point_pos.size() > 2 and run_native > 0.2:
			_point_pos[2] = Vector2(0.0, run_native)
		if _point_lens.size() > 2 and _pending_player.has_animation(run_clip):
			_point_lens[2] = maxf(_pending_player.get_animation(run_clip).length, 0.1)
		_census_seen.erase(run_clip)
	return walk_variety_clip

func _make_blend_space(points: Array) -> AnimationNodeBlendSpace2D:
	var bs := AnimationNodeBlendSpace2D.new()
	var mn := Vector2(1e9, 1e9)
	var mx := Vector2(-1e9, -1e9)
	for p in points:
		mn = mn.min(p[1])
		mx = mx.max(p[1])
	bs.min_space = mn - Vector2(0.35, 0.35)
	bs.max_space = mx + Vector2(0.35, 0.35)
	bs.sync = true
	bs.x_label = "strafe"
	bs.y_label = "forward"
	for i in points.size():
		var n := AnimationNodeAnimation.new()
		n.animation = points[i][0]
		bs.add_blend_point(n, points[i][1], i)
	return bs

## WS-A opt-in piecewise speed mapping. anchors: [[gameplay m/s,
## blend-space Y at that gait], ...] ascending, first [0, 0].
## model_scale = world scale of the skeleton (hero 0.90): foot
## excursion in world space shrinks by it, so it belongs in the
## TimeScale or every step slides by (1 - scale).
func set_speed_anchors(anchors: Array, model_scale: float) -> void:
	_anchors = anchors
	_anchor_model_scale = maxf(model_scale, 0.05)

func _anchor_blend_y(speed: float) -> float:
	if _anchors.is_empty():
		return speed * speed_k
	if speed <= float(_anchors[0][0]):
		return float(_anchors[0][1])
	for i in range(1, _anchors.size()):
		var s1 := float(_anchors[i][0])
		if speed <= s1:
			var s0 := float(_anchors[i - 1][0])
			var b0 := float(_anchors[i - 1][1])
			var b1 := float(_anchors[i][1])
			return lerpf(b0, b1, (speed - s0) / maxf(s1 - s0, 0.001))
	# Beyond top anchor: extrapolate at the last segment's slope.
	var n := _anchors.size()
	var slope := (float(_anchors[n - 1][1]) - float(_anchors[n - 2][1])) \
			/ maxf(float(_anchors[n - 1][0]) - float(_anchors[n - 2][0]), 0.001)
	return float(_anchors[n - 1][1]) + (speed - float(_anchors[n - 1][0])) * slope

func _anchor_ts(speed: float) -> float:
	if _anchors.is_empty() or (_anchors[0] as Array).size() < 3:
		return -1.0
	if speed <= float(_anchors[0][0]):
		return float(_anchors[0][2])
	for i in range(1, _anchors.size()):
		var s1 := float(_anchors[i][0])
		if speed <= s1:
			var s0 := float(_anchors[i - 1][0])
			return lerpf(float(_anchors[i - 1][2]),
					float(_anchors[i][2]),
					(speed - s0) / maxf(s1 - s0, 0.001))
	return float(_anchors[_anchors.size() - 1][2])

## WS-A crouch graph state (0.28 s crossfade in the StateMachine).
func set_crouch(on: bool) -> void:
	if on == _crouch_on:
		return
	_crouch_on = on
	if tree != null:
		var playback = tree.get("parameters/loco_sm/playback")
		if playback != null:
			playback.travel("Crouch" if on else "Locomotion")

func is_crouching() -> bool:
	return _crouch_on

## Gait cycle phase 0..1, integrated from blend cadence. Procedural
## overlays (torso twist, arm swing, bob) sync to this instead of
## the legacy AnimationPlayer, which is empty under the graph.
## NATURAL-GAIT FIX: this phase was declared and read by
## ProceduralBody + the hero overlay + camera bob, but NOTHING ever
## advanced it — it sat at 0.0 forever, so every stride-synced
## overlay (shoulder counter-rotation, arm-swing boost, pelvis bob)
## was silently dead and the upper body read stiff/robotic
## (Ashraf, car_enter_fixed.mp4). It now integrates the real
## cadence: rate = locomotion TimeScale / dominant clip length,
## weighted by inverse distance to the blend points (the BlendSpace
## is synced, so one normalized phase serves every point). Phase
## freezes at idle (blend near origin) instead of free-running.
func gait_phase() -> float:
	return _gait_phase

## Phase-lock to the measured feet (ProceduralBody closed loop):
## stride > 0 = right foot forward, so sin(phase*TAU) must equal
## stride. Clip start poses differ per gait (walk measured
## anti-phase, sprint in phase), so open-loop integration alone
## leaves the hero overlay twisting against the legs at walk.
## The lock nudges phase toward the branch matching stride and
## its direction; integration above keeps it advancing between
## corrections and for characters without a ProceduralBody.
func phase_lock(stride: float, stride_vel: float, delta: float) -> void:
	var base := asin(clampf(stride, -1.0, 1.0)) / TAU
	var cand := base
	if absf(stride_vel) > 0.15:
		# d(sin)/dt sign = cos sign: pick the matching branch.
		cand = base if stride_vel > 0.0 else 0.5 - base
	else:
		var d0 := absf(wrapf(base - _gait_phase, -0.5, 0.5))
		var d1 := absf(wrapf(0.5 - base - _gait_phase, -0.5, 0.5))
		cand = base if d0 <= d1 else 0.5 - base
	var diff := wrapf(cand - _gait_phase, -0.5, 0.5)
	_gait_phase = fposmod(_gait_phase
			+ diff * clampf(6.0 * delta, 0.0, 1.0), 1.0)

func _advance_gait(delta: float) -> void:
	if delta <= 0.0 or tree == null or not tree.active:
		return
	if _blend_pos.length() < 0.22 and not _crouch_on:
		return # idle: hold phase, overlays fade by speed anyway
	var ts := float(tree.get("parameters/loco_ts/scale"))
	if ts <= 0.01:
		return
	var wsum := 0.0
	var rate := 0.0
	for i in _point_lens.size():
		var d: float = _blend_pos.distance_to(_point_pos[i])
		var w := 1.0 / (0.12 + d * d)
		wsum += w
		rate += w * ts / _point_lens[i]
	if wsum > 0.0:
		_gait_phase = fposmod(_gait_phase + delta * rate / wsum, 1.0)

## Label coherent with the actual blend position (assessment defect:
## "Idle" label at sprint speed). Derived from blend space, never
## from a separate speed threshold table.
func gait_label() -> String:
	if _crouch_on:
		return "CrouchMove" if _blend_pos.length() > 0.25 else "CrouchIdle"
	var b := _blend_pos
	if b.length() < 0.30:
		return "TurnInPlace" if absf(_last_turn_rate) > 0.35 else "Idle"
	if b.y < -0.55 and absf(b.y) >= absf(b.x):
		return "Backpedal"
	if absf(b.x) > absf(b.y) * 1.15:
		return "StrafeLeft" if b.x < 0.0 else "StrafeRight"
	# MOVEMENT-FIX: hero jog/sprint share the pure mix/Run blend
	# point, so label by real speed when anchors are in use.
	if not _anchors.is_empty():
		var spd := _last_speed_local.length()
		if spd <= 0.35:
			return "TurnInPlace" if absf(_last_turn_rate) > 0.35 else "Idle" # PHASE10 stop label
		if spd > 6.0:
			return "Sprint"
		if spd > 3.4:
			return "Jog"
		return "Walk"
	var top := 4.94
	if b.y > top * 0.86:
		return "Sprint"
	if b.y > top * 0.52:
		return "Jog"
	return "Walk"

## model_root is the GLB instance root (the AnimationPlayer's root_node
## target); track paths in every clip are "Armature/Skeleton3D:<bone>".
func setup(model_root: Node3D, player: AnimationPlayer,
		p_speed_k: float = 0.80, idle_clip: String = "Idle",
		walk_clip: String = "wsb/Walk_Loop",
		lib_path: String = "",
		custom_points: Array = [],
		p_turn_clips: bool = false) -> bool:
	turn_clips_enabled = p_turn_clips
	if model_root == null or not ensure_library(player, lib_path):
		return false
	speed_k = p_speed_k
	_ts_target = 1.0 / maxf(speed_k, 0.05)
	var bt := AnimationNodeBlendTree.new()
	var points := custom_points
	if points.is_empty():
		points = [
			[idle_clip, Vector2(0.0, 0.0)],
			[walk_clip, Vector2(0.0, 1.75)],
			["wsb/Jog_Fwd_Loop", Vector2(0.0, 3.44)],
			["wsb/Sprint_Loop", Vector2(0.0, 4.94)],
			["wsb/Strafe_Left", Vector2(-2.97, 0.0)],
			["wsb/Strafe_Right", Vector2(2.97, 0.0)],
			["wsb/Run_Back", Vector2(0.0, -2.70)],
			["wsb/Jog_Fwd_Loop", Vector2(-2.2, 2.4)],
			["wsb/Jog_Fwd_Loop", Vector2(2.2, 2.4)],
		]
	var loco := _make_blend_space(points)
	_loco_bs = loco
	_point_clips.clear()
	_point_lens.clear()
	_point_pos.clear()
	for pt in points:
		_point_clips.append(str(pt[0]))
		_point_pos.append(pt[1])
		# Clip length feeds gait-phase integration (below): the
		# BlendSpace is synced, so every point shares one normalized
		# phase and phase rate = TimeScale / dominant clip length.
		var clen := 0.8
		if player.has_animation(str(pt[0])):
			clen = maxf(player.get_animation(str(pt[0])).length, 0.1)
		_point_lens.append(clen)
	# WS-A crouch state: real Crouch_Idle/Crouch_Fwd CC0 clips.
	var crouch := _make_blend_space([
		["wsb/Crouch_Idle_Loop", Vector2(0.0, 0.0)],
		["wsb/Crouch_Fwd_Loop", Vector2(0.0, 1.20)],
		["wsb/Crouch_Fwd_Loop", Vector2(-0.85, 0.55)],
		["wsb/Crouch_Fwd_Loop", Vector2(0.85, 0.55)],
		["wsb/Crouch_Idle_Loop", Vector2(0.0, -0.70)],
	])
	_crouch_bs = crouch
	var sm := AnimationNodeStateMachine.new()
	sm.add_node("Locomotion", loco, Vector2(0, 0))
	sm.add_node("Crouch", crouch, Vector2(0, 220))
	var tr := AnimationNodeStateMachineTransition.new()
	tr.xfade_time = 0.28
	sm.add_transition("Locomotion", "Crouch", tr)
	var tr2 := AnimationNodeStateMachineTransition.new()
	tr2.xfade_time = 0.28
	sm.add_transition("Crouch", "Locomotion", tr2)
	var tr0 := AnimationNodeStateMachineTransition.new()
	tr0.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	sm.add_transition("Start", "Locomotion", tr0)
	bt.add_node("loco_sm", sm, Vector2(0, 0))
	bt.add_node("loco_ts", AnimationNodeTimeScale.new(), Vector2(220, 0))
	_add_anim_node(bt, "action_anim", "wsb/Idle_Talking_Loop", Vector2(220, 220))
	bt.add_node("action_blend", AnimationNodeBlend2.new(), Vector2(440, 0))
	bt.add_node("action_ts", AnimationNodeTimeScale.new(), Vector2(330, 220))
	_add_anim_node(bt, "upper_anim", "wsb/Pistol_Aim_Neutral", Vector2(440, 220))
	var upper_blend := AnimationNodeBlend2.new()
	_apply_upper_filter(upper_blend)
	bt.add_node("upper_blend", upper_blend, Vector2(660, 0))
	_add_anim_node(bt, "upper_shot_anim", "wsb/Pistol_Shoot", Vector2(660, 220))
	bt.add_node("upper_shot_ts", AnimationNodeTimeScale.new(), Vector2(820, 220))
	var upper_shot := AnimationNodeOneShot.new()
	upper_shot.fadein_time = 0.06
	upper_shot.fadeout_time = 0.14
	_apply_upper_filter(upper_shot)
	bt.add_node("upper_shot", upper_shot, Vector2(880, 0))
	_add_anim_node(bt, "full_shot_anim", "wsb/Punch_Jab", Vector2(880, 220))
	bt.add_node("full_shot_ts", AnimationNodeTimeScale.new(), Vector2(1040, 220))
	var full_shot := AnimationNodeOneShot.new()
	full_shot.fadein_time = 0.09 # PHASE10 U30 lean snap softened (blend timing only)
	full_shot.fadeout_time = 0.26
	bt.add_node("full_shot", full_shot, Vector2(1100, 0))
	bt.connect_node("loco_ts", 0, "loco_sm")
	bt.connect_node("action_blend", 0, "loco_ts")
	bt.connect_node("action_ts", 0, "action_anim")
	bt.connect_node("action_blend", 1, "action_ts")
	bt.connect_node("upper_blend", 0, "action_blend")
	bt.connect_node("upper_blend", 1, "upper_anim")
	bt.connect_node("upper_shot", 0, "upper_blend")
	bt.connect_node("upper_shot_ts", 0, "upper_shot_anim")
	bt.connect_node("upper_shot", 1, "upper_shot_ts")
	bt.connect_node("full_shot", 0, "upper_shot")
	bt.connect_node("full_shot_ts", 0, "full_shot_anim")
	bt.connect_node("full_shot", 1, "full_shot_ts")
	bt.connect_node("output", 0, "full_shot")

	tree = AnimationTree.new()
	tree.name = "WSBAnimTree"
	tree.tree_root = bt
	add_child(tree)
	# FIX WS-A: callers (CharacterBodies.build) set up the graph
	# BEFORE the body instance is added to the tree, so get_path_to
	# raised "common_parent is null" and left anim_player/root_node
	# unset (assessment error spam; body never animated by the
	# graph). Defer path assignment until both share the tree.
	_pending_player = player
	_pending_root = model_root
	_apply_tree_paths()
	if not model_root.is_inside_tree():
		model_root.tree_entered.connect(_apply_tree_paths)
	# Physics callback: pose lands before the _process procedural
	# overlays (ped 40 / director 50 / melee 55 / weapon rig 60),
	# exactly where the AnimationPlayer used to write.
	tree.callback_mode_process = \
			AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	tree.active = true
	tree.set("parameters/loco_sm/Locomotion/blend_position", Vector2.ZERO)
	tree.set("parameters/loco_sm/Crouch/blend_position", Vector2.ZERO)
	tree.set("parameters/loco_ts/scale", _ts_target)
	tree.set("parameters/action_blend/blend_amount", 0.0)
	tree.set("parameters/upper_blend/blend_amount", 0.0)
	_ready_done = true
	return true

func _apply_tree_paths() -> void:
	if tree == null or _pending_player == null or _pending_root == null:
		return
	if not is_inside_tree() or not _pending_root.is_inside_tree():
		return
	tree.anim_player = tree.get_path_to(_pending_player)
	tree.root_node = tree.get_path_to(_pending_root)

func _add_anim_node(bt: AnimationNodeBlendTree, node_name: String,
		clip: String, pos: Vector2) -> void:
	var n := AnimationNodeAnimation.new()
	n.animation = clip
	bt.add_node(node_name, n, pos)

func _apply_upper_filter(node: AnimationNode) -> void:
	node.set("filter_enabled", true)
	for bone in UPPER_BONES:
		node.call("set_filter_path",
				NodePath("Armature/Skeleton3D:" + bone), true)

func is_ready_graph() -> bool:
	return _ready_done and tree != null

func set_active(on: bool) -> void:
	if tree != null:
		tree.active = on

func is_active_graph() -> bool:
	return tree != null and tree.active

## Far-LOD: manual advance (manager calls advance_lod time-sliced).
func set_manual_lod(manual: bool) -> void:
	if tree == null or manual == _manual:
		return
	_manual = manual
	tree.callback_mode_process = \
			AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL if manual \
			else AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS

func advance_lod(delta: float) -> void:
	if tree != null and tree.active and _manual:
		tree.advance(delta)
		_advance_gait(delta)

## speed_local: x = strafe right m/s, y = forward m/s (character space).
## turn_rate: rad/s yaw while (nearly) stationary -> stepping turn.
func set_locomotion(speed_local: Vector2, turn_rate: float = 0.0) -> void:
	_last_speed_local = speed_local
	_last_turn_rate = turn_rate
	if _crouch_on:
		# Crouch blend space is in clip-native units (fwd 1.20);
		# TimeScale matches foot speed to ground the same way.
		_blend_target = Vector2(clampf(speed_local.x * 0.45, -0.85, 0.85),
				clampf(speed_local.y * 0.72, -0.70, 1.20))
		var cs := speed_local.length()
		_ts_target = clampf(cs / maxf(_blend_target.length()
				* _anchor_model_scale, 0.05), 0.55, 1.65) if cs > 0.08 else 1.0
		return
	if _anchors.is_empty():
		_blend_target = speed_local * speed_k
		_ts_target = 1.0 / maxf(speed_k, 0.05)
	else:
		# WS-A anchors: forward through the gait anchors, lateral /
		# backpedal at their measured native ratios (strafe native
		# 2.97 at ~3.2 m/s aim-strafe, back 2.70 at ~2.6 m/s).
		var by := _anchor_blend_y(absf(speed_local.y)) \
				* signf(speed_local.y) if speed_local.y >= 0.0 \
				else -absf(speed_local.y) * 1.04
		_blend_target = Vector2(speed_local.x * 0.93 * clampf(1.15 - absf(turn_rate) * 0.18, 0.45, 1.0), by) # PHASE10 U29 lateral damp while turning (blend only)
		var spd := speed_local.length()
		if spd > 0.08 and _blend_target.length() > 0.05:
			# Anchors may carry an explicit TimeScale (3rd element)
			# tuned from measured stance-foot speed; the formula is
			# the fallback. Excursion-based natives overestimate
			# walk/jog stance speed (long double-support), which is
			# exactly the skating WS-A measured.
			var ats := _anchor_ts(spd)
			_ts_target = ats if ats > 0.0 else clampf(spd
					/ (_blend_target.length() * _anchor_model_scale),
					0.55, 1.85)
		else:
			_ts_target = 1.0
	# WS-D turn-in-place mocap (ped/NPC graphs): a decisive stationary
	# turn plays Turn_Left/Right_90 instead of the stepping blend.
	# Node yaw rotates during the clip and the one-shot fade-out
	# blends the hips' 90-degree end pose back to locomotion facing,
	# so no node snap is needed. Hero keeps WS-A stepping turn (his
	# yaw cap is fast enough that clip+node would double-turn).
	if turn_clips_enabled and not _crouch_on \
			and speed_local.length() < 0.35 and absf(turn_rate) > 1.1 \
			and _turn_cd <= 0.0 and _action_w_target < 0.3:
		var tclip := "wsd/Turn_Left_90" if turn_rate > 0.0 else "wsd/Turn_Right_90"
		# PHASE15: ready CC0 wsd turn for every body (span 0.02-0.35);
		# mix/TurnLeft90 spreads arms to 0.78 (measured).
		if has_clip(tclip):
			oneshot_full(tclip, 2.6)
			_turn_cd = 1.15
	if speed_local.length() < 0.35 and absf(turn_rate) > 0.35:
		# Turn-in-place: no dedicated turn clip exists in the free
		# CC0 libraries (stated plainly); step sideways-forward in
		# the turn direction at a cadence matched to yaw rate
		# instead of pivoting frozen or marching forward.
		_blend_target = Vector2(signf(turn_rate) * 0.38, 0.95) # PHASE10 U29: walk-dominant turn, strafe point arms-wide
		_ts_target = clampf(absf(turn_rate) * 0.50, 0.70, 1.35)

func blend_position() -> Vector2:
	return _blend_pos

## Pooled characters: snap blend/action state on (re)spawn so the
## first visible frames already walk instead of blending from idle.
func reset_state(speed_local: Vector2) -> void:
	_blend_target = speed_local * speed_k
	_blend_pos = _blend_target
	_action_w = 0.0
	_action_w_target = 0.0
	if tree != null:
		tree.set("parameters/loco_sm/Locomotion/blend_position", _blend_pos)
		tree.set("parameters/action_blend/blend_amount", 0.0)

## Full-body looping action layer (talk/sit/swim/driving/dance...).
## Empty clip or weight 0 releases back to locomotion. time_scale
## lets short physics phases (jump airborne ~0.6 s) play a long
## clip (Jump_Loop 2.5 s) at a matching rate instead of crawling
## through its first quarter (FIX WS-A funny jump); blend_rate
## raises the weight ramp for those phases.
func set_action_loop(clip: String, weight: float,
		time_scale: float = 1.0, blend_rate: float = 3.2) -> void:
	if tree == null:
		return
	clip = _map_ready(clip)
	if clip != "":
		var node := (tree.tree_root as AnimationNodeBlendTree) \
				.get_node("action_anim") as AnimationNodeAnimation
		if node.animation != clip:
			node.animation = clip
		if weight > 0.05 and _action_clip != clip:
			_action_clip = clip
			_census(clip)
	elif weight <= 0.05:
		_action_clip = ""
	tree.set("parameters/action_ts/scale", time_scale)
	_action_rate = blend_rate
	_action_w_target = clampf(weight, 0.0, 1.0)

## Upper-body looping layer (aim/carry) over locomotion legs.
var _upper_clip: String = ""
func set_upper_loop(clip: String, weight: float) -> void:
	if tree == null:
		return
	clip = _map_ready(clip)
	if clip != "":
		var node := (tree.tree_root as AnimationNodeBlendTree) \
				.get_node("upper_anim") as AnimationNodeAnimation
		if node.animation != clip:
			node.animation = clip
		if weight > 0.05 and _upper_clip != clip:
			_upper_clip = clip
			_census(clip)
	elif weight <= 0.05:
		_upper_clip = ""
	_upper_w_target = clampf(weight, 0.0, 1.0)

func oneshot_upper(clip: String, time_scale: float = 1.0) -> void:
	_fire("upper_shot_anim", "upper_shot_ts", "upper_shot", clip, time_scale)

func oneshot_full(clip: String, time_scale: float = 1.0) -> void:
	_fire("full_shot_anim", "full_shot_ts", "full_shot", clip, time_scale)

func _fire(anim_node: String, ts_node: String, shot_node: String,
		clip: String, time_scale: float) -> void:
	if tree == null or not tree.active:
		return
	var mapped := _map_ready(clip)
	if mapped != clip and has_clip(mapped):
		# Preserve the caller's intended duration with the ready
		# clip's own length (Mma Kick 1.67 s vs Kick_Right 0.92 s).
		# Original may not exist at all (wsb/Rifle_Reload) — then
		# the caller's time_scale already targets the mix clip.
		if has_clip(clip):
			time_scale *= _pending_player.get_animation(mapped).length \
				/ maxf(_pending_player.get_animation(clip).length, 0.01)
		clip = mapped
	if not has_clip(clip):
		return # variety fallback: never fire a missing clip (T-pose)
	_census(clip)
	var bt := tree.tree_root as AnimationNodeBlendTree
	var node := bt.get_node(anim_node) as AnimationNodeAnimation
	node.animation = clip
	tree.set("parameters/" + ts_node + "/scale", time_scale)
	tree.set("parameters/" + shot_node + "/request",
			AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
	last_oneshot = clip
	oneshots_fired += 1

func _process(delta: float) -> void:
	_turn_cd = maxf(0.0, _turn_cd - delta)
	if tree == null or not tree.active:
		return
	if not _manual:
		_advance_gait(delta)
	# Locomotion census: record idle/walk/run blend clips once per
	# graph when the blend actually weights them (proof of play).
	if _point_clips.size() > 2 and _action_w < 0.5:
		var by := _blend_pos.y
		var idx := -1
		if by < 0.30 and absf(_blend_pos.x) < 0.30:
			idx = 0
		elif by >= 0.55 and by < 2.9:
			idx = 1
		elif by >= 2.9:
			idx = 2
		if idx >= 0:
			var c := str(_point_clips[idx])
			if not _census_seen.has(c):
				_census_seen[c] = true
				_census(c)
	# Smooth blend travel: gait changes crossfade through the
	# BlendSpace instead of snapping between clips; synced points
	# keep foot phase aligned while travelling.
	var rate := clampf((11.0 if _blend_target.length() < 0.30 else 7.5) * delta, 0.0, 1.0) # PHASE10 stop settles to idle
	_blend_pos = _blend_pos.lerp(_blend_target, rate)
	tree.set("parameters/loco_sm/Locomotion/blend_position", _blend_pos)
	var cur_ts := float(tree.get("parameters/loco_ts/scale"))
	tree.set("parameters/loco_ts/scale",
			lerpf(cur_ts, _ts_target, clampf(9.0 * delta, 0.0, 1.0)))
	_action_w = move_toward(_action_w, _action_w_target, _action_rate * delta)
	tree.set("parameters/action_blend/blend_amount", _action_w)
	_upper_w = move_toward(_upper_w, _upper_w_target, 6.0 * delta)
	tree.set("parameters/upper_blend/blend_amount", _upper_w)
