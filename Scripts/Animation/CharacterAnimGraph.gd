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
## LOD: near characters advance on the physics callback; far
## pedestrians switch to manual advance (manager time-slices them),
## which keeps the blend but cuts AnimationTree evaluation cost.

const LIB_PATH := "res://Assets/Animations/wsb_character_animations.res"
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
	return true

## model_root is the GLB instance root (the AnimationPlayer's root_node
## target); track paths in every clip are "Armature/Skeleton3D:<bone>".
func setup(model_root: Node3D, player: AnimationPlayer,
		p_speed_k: float = 0.80, idle_clip: String = "Idle",
		walk_clip: String = "wsb/Walk_Loop",
		lib_path: String = "") -> bool:
	if model_root == null or not ensure_library(player, lib_path):
		return false
	speed_k = p_speed_k
	_ts_target = 1.0 / maxf(speed_k, 0.05)
	var bt := AnimationNodeBlendTree.new()
	var loco := AnimationNodeBlendSpace2D.new()
	loco.min_space = Vector2(-3.3, -3.0)
	loco.max_space = Vector2(3.3, 5.3)
	loco.sync = true
	loco.x_label = "strafe"
	loco.y_label = "forward"
	var points := [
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
	for i in points.size():
		var n := AnimationNodeAnimation.new()
		n.animation = points[i][0]
		loco.add_blend_point(n, points[i][1], i)
	bt.add_node("loco", loco, Vector2(0, 0))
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
	full_shot.fadein_time = 0.07
	full_shot.fadeout_time = 0.18
	bt.add_node("full_shot", full_shot, Vector2(1100, 0))
	bt.connect_node("loco_ts", 0, "loco")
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
	tree.set("parameters/loco/blend_position", Vector2.ZERO)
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

## speed_local: x = strafe right m/s, y = forward m/s (character space).
## turn_rate: rad/s yaw while (nearly) stationary -> stepping turn.
func set_locomotion(speed_local: Vector2, turn_rate: float = 0.0) -> void:
	_blend_target = speed_local * speed_k
	_ts_target = 1.0 / maxf(speed_k, 0.05)
	if speed_local.length() < 0.35 and absf(turn_rate) > 0.35:
		# No dedicated turn-in-place clip exists in the free CC0
		# libraries (stated plainly in the WS-B report); step through
		# the walk blend at a cadence matched to the yaw rate instead
		# of pivoting frozen in Idle.
		_blend_target = Vector2(0.0, 0.95)
		_ts_target = clampf(absf(turn_rate) * 0.62, 0.75, 1.9)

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
		tree.set("parameters/loco/blend_position", _blend_pos)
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
	if clip != "":
		var node := (tree.tree_root as AnimationNodeBlendTree) \
				.get_node("action_anim") as AnimationNodeAnimation
		if node.animation != clip:
			node.animation = clip
	tree.set("parameters/action_ts/scale", time_scale)
	_action_rate = blend_rate
	_action_w_target = clampf(weight, 0.0, 1.0)

## Upper-body looping layer (aim/carry) over locomotion legs.
func set_upper_loop(clip: String, weight: float) -> void:
	if tree == null:
		return
	if clip != "":
		var node := (tree.tree_root as AnimationNodeBlendTree) \
				.get_node("upper_anim") as AnimationNodeAnimation
		if node.animation != clip:
			node.animation = clip
	_upper_w_target = clampf(weight, 0.0, 1.0)

func oneshot_upper(clip: String, time_scale: float = 1.0) -> void:
	_fire("upper_shot_anim", "upper_shot_ts", "upper_shot", clip, time_scale)

func oneshot_full(clip: String, time_scale: float = 1.0) -> void:
	_fire("full_shot_anim", "full_shot_ts", "full_shot", clip, time_scale)

func _fire(anim_node: String, ts_node: String, shot_node: String,
		clip: String, time_scale: float) -> void:
	if tree == null or not tree.active:
		return
	var bt := tree.tree_root as AnimationNodeBlendTree
	var node := bt.get_node(anim_node) as AnimationNodeAnimation
	node.animation = clip
	tree.set("parameters/" + ts_node + "/scale", time_scale)
	tree.set("parameters/" + shot_node + "/request",
			AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
	last_oneshot = clip
	oneshots_fired += 1

func _process(delta: float) -> void:
	if tree == null or not tree.active:
		return
	# Smooth blend travel: gait changes crossfade through the
	# BlendSpace instead of snapping between clips; synced points
	# keep foot phase aligned while travelling.
	var rate := clampf(7.5 * delta, 0.0, 1.0)
	_blend_pos = _blend_pos.lerp(_blend_target, rate)
	tree.set("parameters/loco/blend_position", _blend_pos)
	var cur_ts := float(tree.get("parameters/loco_ts/scale"))
	tree.set("parameters/loco_ts/scale",
			lerpf(cur_ts, _ts_target, clampf(9.0 * delta, 0.0, 1.0)))
	_action_w = move_toward(_action_w, _action_w_target, _action_rate * delta)
	tree.set("parameters/action_blend/blend_amount", _action_w)
	_upper_w = move_toward(_upper_w, _upper_w_target, 6.0 * delta)
	tree.set("parameters/upper_blend/blend_amount", _upper_w)
