extends Node3D

## Isolated test pedestrian manager using realistic CHR-M02.glb & CHR-C04.glb models.
## Mirrors PedestrianManager's sidewalk navigation & TrafficV4 compatibility without modifying CityV2/V3/V4.

const SPAWN_MIN_DIST: float = 11.0 # PHASE12 readable band (was 17)
const SPAWN_MAX_DIST: float = 48.0 # PHASE12 spawn inside readable range (was 92 ring: 0-2 in frame)
const RECYCLE_RADIUS: float = 88.0 # PHASE12
const AI_SLICE_GROUPS: int = 3
## City Program 2 / Phase C: pool 22 -> 30 (+36%) for a modest density
## lift in the core districts. All 30 agents instance the same 3 shared
## models, so no new textures are loaded; the peripheral-district cap and
## the FPS-protective caps below keep their existing philosophy.
const MAX_REALISTIC_PEDS: int = 30

@export var active_ped_target: int = 30
@export var optimize_textures: bool = false
# Phase 2 WS-C: Nathan retired (incompatible rig). Export kept for
# scene compatibility; ignored — pool is CHR + MakeHuman bodies.
@export var enable_nathan_pedestrian: bool = false
@export var streamer_path: NodePath = NodePath("../CityStreamerV2")
@export var bike_path: NodePath = NodePath("../BikeV2")
@export var traffic_path: NodePath = NodePath("../TrafficManagerV4")

class PoolWrapper extends RefCounted:
	var items: Array = []
	func get_all() -> Array:
		return items

var _streamer = null
var _bike: Node3D = null
var _focus_anchor: Node3D = null
var _traffic = null
var _grid: CityGridData = null
var _pool: PoolWrapper = PoolWrapper.new()
var _rng := RandomNumberGenerator.new()
var _slice_index: int = 0
var _spawn_cooldown: float = 0.0
# Polish item 1: initial ped activations staged over the first frames
# behind the loading overlay (was: up to ~8 skinned model builds inside
# _ready). Same spawn logic/RNG order, one attempt per frame; the
# normal FPS-gated ramp takes over once boot completes.
var _boot_done: bool = false
var _boot_fails: int = 0
# Polish2 item4/6: prebuild pool models during loading (one per frame)
# so first-activation skinned-model builds do not land in play. Capped
# at 16: prebuilding all 30 measured +~37 MB residency (450 MB cap);
# spawns beyond 16 already ramp one per 0.08 s in _process.
const _PREBUILD_CAP: int = 16
var _prebuild_idx: int = 0
const _BOOT_TARGET: int = 12 # PHASE12 populated first street # what the old synchronous loop reached at spawn

var total_spawns: int = 0
var total_recycles: int = 0
# ---- Program 6 Phase 10 living people (manager side) ----
var _aware_cap: int = 14 # near peds that get awareness reactions
var _bubble_cap: int = 4 # concurrent Arabic speech bubbles
var _prop_cap: int = 8 # concurrent phone/bag props
var _living_level: int = 1
var _aware_timer: float = 0.0
var _director: Node = null
var _atmosphere: Node = null
var _bubbles: Array = [] # pooled {label, ped, timer}
var _last_gunshot_seen: int = -100000
var _last_honk_seen: int = -100000
var _ambient_event_timer: float = 9.0
var living_stats: Dictionary = {"aware": 0, "reactions": 0, "bubbles": 0,
	"greets": 0, "anchors": 0, "films": 0, "hands_up": 0, "startles": 0,
	"bumps": 0, "ducks": 0, "step_backs": 0, "glances": 0, "cover_flees": 0}
# Phase 5 WS-B counters + witness/interaction/props state.
var wsb_stats: Dictionary = {"talks": 0, "trades": 0, "helps": 0,
	"police_calls": 0, "witness_reactions": 0, "witness_helps": 0,
	"vehicle_hits": 0, "crossing_waits": 0, "props_knocked": 0}
var _pending_calls: Array = [] # {ped, t, kind}
var _crime_cd: float = 0.0
var _props_node: Node = null
var _interact_panel: PanelContainer = null
var _interact_title: Label = null
var _interact_target = null
var _interact_tick: float = 0.0
var _interact_debounce: float = 0.0
const _PropsScript := preload("res://Scripts/CityV2/KnockableProps.gd")
const _ROLE_LINES := {
	0: ["Bus is late again...", "Heading to work, friend.", "Traffic is wild today."],
	1: ["Fresh bread at the market!", "Just doing my shopping.", "Great prices today!"],
	2: ["Keeping the pace up!", "Morning run, best run.", "Almost at my goal!"],
	3: ["Come, see my stall!", "Best goods on this street!", "Special price for you!"],
	4: ["This city is beautiful!", "Where is the Corniche?", "What a view here!"],
	5: ["Long shift today.", "Work keeps me busy.", "Break time soon."],
}
const _CHATTER: Array[String] = [
	"Lovely weather today!", "Heard the latest news?", "Prices are crazy, man",
	"What are you getting at the market?", "The Corniche at night is stunning", "Wait for me here",
	"You crack me up!", "We are running late", "Look at that car!",
	"Coffee by the sea?", "The city is alive today", "Mind the road",
]
const _GREETS: Array[String] = ["Good morning!", "Welcome!", "Have a nice day!", "How are you, champ?"]
const _REACT_LINES: Array[String] = ["Oh no!", "What was that?!", "Stay back!", "Film it, film it!"]
# P8-1: English twins for every ped bubble line (say() translates).
const _LINE_EN := {
	 
	 
	 
	 
	 
	 
	  
	  
	 
	 
	 
	 
	  
}
const _Localization := preload("res://Scripts/Gameplay/Localization.gd")
const _AnimGraph := preload("res://Scripts/Animation/CharacterAnimGraph.gd")
const _Bodies := preload("res://Scripts/Animation/CharacterBodies.gd")
const _Life := preload("res://Scripts/CityV2/NpcLifeSystem.gd")

class RealisticPedAgent extends Node3D:
	# Program 10 WS1 people variety. Root cause of the unchanged look:
	# tints only multiplied the stock textures - C04 trousers are near-
	# black (mean RGB 23) so bottom tints were invisible, M02's green
	# resort pattern muddied every top tint, skin/hair were never varied,
	# and every 3rd ped is the identical single-material Nathan.
	# Fix in-house (CC0 rigged humans remain low-poly/wrong-rig per the
	# P9 download verdict, so no download): 16 curated outfits with
	# procedural fabric patterns replacing the clothing albedo (true
	# colour regardless of stock texture), skin-tone and hair-colour
	# palettes, width variety, and bone-attached caps/bucket hats/
	# beanies/backpacks/sunglasses from shared meshes+materials.
	# Adjacent pool ids get strongly different outfits by construction.
	# [top colour, top pattern, bottom colour, bottom pattern, shoe]
	# patterns: 0 weave, 1 stripes, 2 check, 3 denim twill
	const OUTFITS := [
		[Color(0.93, 0.92, 0.89), 0, Color(0.13, 0.20, 0.38), 3, Color(0.36, 0.22, 0.13)],
		[Color(0.72, 0.13, 0.14), 1, Color(0.16, 0.16, 0.18), 0, Color(0.92, 0.92, 0.94)],
		[Color(0.07, 0.46, 0.44), 0, Color(0.72, 0.62, 0.44), 0, Color(0.30, 0.19, 0.11)],
		[Color(0.88, 0.62, 0.10), 0, Color(0.18, 0.32, 0.55), 3, Color(0.90, 0.90, 0.92)],
		[Color(0.12, 0.18, 0.36), 2, Color(0.78, 0.74, 0.66), 0, Color(0.42, 0.27, 0.16)],
		[Color(0.38, 0.44, 0.20), 0, Color(0.13, 0.13, 0.15), 3, Color(0.14, 0.14, 0.16)],
		[Color(0.46, 0.12, 0.20), 1, Color(0.42, 0.44, 0.48), 0, Color(0.16, 0.15, 0.17)],
		[Color(0.42, 0.66, 0.88), 0, Color(0.88, 0.86, 0.80), 0, Color(0.92, 0.92, 0.94)],
		[Color(0.84, 0.38, 0.20), 2, Color(0.20, 0.34, 0.52), 3, Color(0.38, 0.24, 0.14)],
		[Color(0.20, 0.21, 0.24), 0, Color(0.66, 0.56, 0.40), 0, Color(0.90, 0.88, 0.86)],
		[Color(0.52, 0.78, 0.62), 1, Color(0.14, 0.22, 0.40), 3, Color(0.92, 0.92, 0.94)],
		[Color(0.40, 0.20, 0.48), 0, Color(0.24, 0.24, 0.27), 0, Color(0.15, 0.14, 0.16)],
		[Color(0.90, 0.82, 0.64), 2, Color(0.40, 0.46, 0.26), 0, Color(0.34, 0.21, 0.12)],
		[Color(0.14, 0.32, 0.72), 0, Color(0.12, 0.12, 0.14), 3, Color(0.92, 0.92, 0.94)],
		[Color(0.70, 0.30, 0.16), 1, Color(0.80, 0.76, 0.68), 0, Color(0.40, 0.26, 0.15)],
		[Color(0.12, 0.38, 0.24), 0, Color(0.22, 0.36, 0.56), 3, Color(0.30, 0.19, 0.11)],
	]
	const SKIN_TINTS: Array[Color] = [ # multiply skin texture (M02 light base)
		Color(1.0, 1.0, 1.0), Color(0.94, 0.84, 0.72), Color(0.80, 0.62, 0.47),
		Color(0.64, 0.47, 0.35), Color(0.50, 0.36, 0.27), Color(1.02, 0.94, 0.86),
	]
	const SKIN_TINTS_DARK: Array[Color] = [ # C04 deep base: shade/warm only
		Color(1.15, 1.08, 1.0), Color(1.0, 1.0, 1.0), Color(0.88, 0.82, 0.78),
		Color(1.22, 1.05, 0.92), Color(0.78, 0.72, 0.68), Color(1.05, 0.95, 0.88),
	]
	const HAIR_TINTS: Array[Color] = [ # >1 lifts the dark hair texture to grey/blond
		Color(0.35, 0.30, 0.28), Color(0.70, 0.48, 0.34), Color(1.15, 0.82, 0.55),
		Color(1.45, 1.45, 1.52), Color(1.55, 0.72, 0.42), Color(0.55, 0.42, 0.36),
	]
	# P12 hotfix WS1: muted cloth tones (candy-bright accents made
	# hats/backpacks read as toy blocks in Ashraf's screenshots).
	const ACCENT_COLS: Array[Color] = [
		Color(0.58, 0.22, 0.20), Color(0.24, 0.34, 0.52), Color(0.72, 0.58, 0.24),
		Color(0.22, 0.44, 0.40), Color(0.20, 0.20, 0.22), Color(0.80, 0.78, 0.74),
		Color(0.42, 0.30, 0.48), Color(0.64, 0.40, 0.24),
	]
	const TOP_KEYS: Array[String] = ["shirt", "uniform", "resort", "fitted", "sleeve", "collar", "pocket"]
	const BOTTOM_KEYS: Array[String] = ["trousers", "shorts", "waistband", "stitching", "creases"]
	const SHOE_KEYS: Array[String] = ["loafer", "shoes", "boot", "sneaker", "horsebit"]

	# Round-10 Fix 4: the coastal district (reserved cells gx 4..7, gz 0..1)
	# has no grid sidewalks at all, so grid-based spawning/waypoints never
	# reach it and it stood empty (Peds:0 in the outskirts). District peds
	# walk these world-space segments on the module's own ground instead:
	# the waterfront promenade, the hotel forecourt and the south-road
	# sidewalk. Ground height there is the deck (~0.05), not SIDEWALK_Y.
	const DISTRICT_RECT := Rect2(-600.0, -1010.0, 400.0, 220.0) # world XZ
	const DISTRICT_GROUND_Y := 0.05
	const DISTRICT_SEGS: Array = [
		[Vector2(-585.0, -993.0), Vector2(-215.0, -993.0)], # promenade
		[Vector2(-575.0, -872.0), Vector2(-445.0, -872.0)], # forecourt (west)
		[Vector2(-575.0, -822.0), Vector2(-225.0, -822.0)], # south-road sidewalk
	]

	# P8-B2: expansion walk segments (island promenade/loop, gas
	# forecourt, motel walkway). No peds on the desert road itself.
	const EXPANSION_SEGS: Array = [
		[Vector3(-180.0, 1.65, -2066.0), Vector3(60.0, 1.65, -2066.0)],
		[Vector3(-238.0, 1.65, -2132.0), Vector3(-238.0, 1.65, -2108.0)],
		[Vector3(-892.0, 0.10, 1488.0), Vector3(-838.0, 0.10, 1488.0)],
		[Vector3(-892.0, 0.10, 1544.0), Vector3(-838.0, 0.10, 1544.0)],
		[Vector3(-612.0, 0.10, 2152.0), Vector3(-612.0, 0.10, 2210.0)],
		[Vector3(-656.0, 0.10, 2276.0), Vector3(-626.0, 0.10, 2276.0)],
		[Vector3(-110.0, 1.65, -2092.0), Vector3(55.0, 1.65, -2092.0)], # PHASE12 Harbor promenade (filmed route)
		[Vector3(1430.0, 1.55, -246.0), Vector3(1620.0, 1.55, -246.0)], # PHASE12 Port dock (was no ped zone)
	]
	var ground_y: float = DISTRICT_GROUND_Y # P8-B2 per-ped ground
	var ped_id: int = 0
	var height_scale: float = 1.0 # Phase 6: per-agent height variety (0.94–1.05)
	var width_scale: float = 1.0 # P10 WS1 build variety (0.90-1.14), set from ped_id
	static var _fabric_tex: Array = [] # P10 shared procedural fabrics
	static var _acc_meshes: Dictionary = {} # P10 shared accessory meshes
	static var _acc_mats: Dictionary = {} # P10 shared accessory materials
	var is_active: bool = false
	var on_district_ground: bool = false # Round-10 Fix 4
	var state: int = 0 # 0=IDLE, 1=WALK, 2=WAIT, 3=AVOID, 4=SOCIAL, 5=RUN/CROSS, 6=PANIC_FLEE (item 7)
	var walk_speed: float = 1.45
	var target_pos: Vector3 = Vector3.ZERO
	var move_dir: Vector3 = Vector3.FORWARD
	var _state_timer: float = 0.0
	var _is_crossing: bool = false
	var anim_player: AnimationPlayer
	var skeleton: Skeleton3D
	## Phase 1 WS-B AnimationTree graph (Ara-rig peds only; Nathan's
	## rig is incompatible and keeps the legacy Take 001 path).
	var anim_graph = null # CharacterAnimGraph (preloaded)
	var _lod_accum: float = 0.0
	# Perf WS-B: manager-side throttling accumulators (far movement/AI
	# steps run staggered with the accumulated dt, so timers and
	# trajectories are unchanged, only the update rate drops).
	var _move_accum: float = 0.0
	var _ai_accum: float = 0.0
	var _dist2_to_player: float = 0.0
	var _prev_behavior: int = 0
	var _current_anim: String = ""
	var _idle_snapshot: Array = [] # P8-5 Nathan passing-frame pose
	var distance_walked: float = 0.0
	var crossing_waits: int = 0
	var _fade_in_timer: float = 0.0
	# Program 5 item 7 (movement naturalness): smoothed speed (accel/
	# decel instead of instant full pace), rate-limited turning, panic
	# reaction (arms up -> sprint away, scatter), idle variety. Bone
	# signs probed on CHR-M02/C04: arm +X swings forward/up, LeftArm
	# +Z abducts up, spine +X leans forward, forearm +X flexes.
	var _cur_speed: float = 0.0
	var _panic_age: float = 99.0 # seconds since panic trigger
	var _threat_pos: Vector3 = Vector3.ZERO
	var _prev_state: int = 0
	var _phase: float = 0.0 # per-ped idle/gesture phase offset
	var _bone_cache: Dictionary = {}
	var _yaw_rate: float = 0.0
	# ---- Program 6 Phase 10 living people ----
	# behavior: 0 none, 1 chat, 2 phone-scroll, 3 phone-talk, 4 window-shop,
	# 5 sit, 6 vendor, 7 customer, 8 wait-crossing, 9 wait-bus, 10 jog,
	# 11 bag-carry, 12 couple-walk, 13 laugh, 14 argue, 15 greet, 16 film,
	# 17 hands-up, 18 watch, 19 startle, 20 newsstand, 21 clap/cheer
	var behavior: int = 0
	# Phase 5 WS-B: routine role (0 commuter, 1 shopper, 2 jogger,
	# 3 vendor, 4 tourist, 5 worker) biases anchors/walk variants;
	# behaviors 22 call-police, 23 help-victim, 24 trade, 25 knocked.
	var routine_role: int = 0
	var knock_t: float = 0.0
	var knock_vel: Vector3 = Vector3.ZERO
	var knock_dir: Vector3 = Vector3.FORWARD
	var interact_cd: float = 0.0
	var behavior_timer: float = 0.0
	var anchor_pos: Vector3 = Vector3.ZERO
	var anchor_yaw: float = 0.0
	var partner: Node3D = null
	var tempo: float = 1.0 # per-ped cadence/personality multiplier
	var bravery: float = 0.5 # 0 flees early, 1 films/holds ground
	var sociability: float = 0.5
	var spawn_serial: int = 0
	var look_target: Vector3 = Vector3.ZERO
	var look_weight: float = 0.0 # smoothed head-tracking weight 0..1
	var look_want: float = 0.0
	var greet_cd: float = 0.0
	var bubble_cd: float = 0.0
	var prop_allowed: bool = false # manager prop budget slot (near peds only)
	var sit_blend: float = 0.0
	# ANIMATION OVERHAUL WS-B: per-spawn gait profile (NpcLifeSystem)
	# + separation/bump/duck/glance state. Behaviors 26 duck-cover,
	# 27 bumped-stumble, 28 stretch, 29 near-miss step-back.
	var stride_k: float = 1.0
	var arm_amp_k: float = 1.0
	var posture_lean: float = 0.0
	var sway_k: float = 1.0
	var turn_k: float = 1.0
	var personal_space: float = 0.95
	var idle_kind: int = 0
	# Integration WS-D variety: per-spawn gait style + speed multiplier.
	var gait_style: String = "standard"
	var _variety_mul: float = 1.0
	var _variety_seed: int = 0
	var _getup_fired: bool = false
	var avoid_vec: Vector3 = Vector3.ZERO # manager separation pass
	var vel_vec: Vector3 = Vector3.ZERO # smoothed steering velocity
	var bump_cd: float = 0.0
	var stumble_dir: Vector3 = Vector3.ZERO
	var step_target: Vector3 = Vector3.ZERO
	var cover_duck: bool = false # crouch at end of a cover flee
	var look_hold: float = 0.0 # glance timer (awareness respects it)
	var glance_cd: float = 0.0
	var duck_k: float = 0.0
	var _model_node: Node3D = null
	var _phone_prop: MeshInstance3D = null
	var _bag_prop: Node3D = null # P8-11 assembled bag (body/rim/handles/stripe)
	static var _phone_mesh: BoxMesh = null
	static var _phone_mat: StandardMaterial3D = null
	static var _bag_meshes: Dictionary = {} # P8-11 shared bag part meshes

	# VRAM round 3: model build deferred until first activation. Each
	# skinned instance duplicates ~1.5-2.1 MB of geometry buffers, and
	# only ~10 of the 30 pool agents are active at spawn — building all
	# 30 at startup held ~36 MB of buffers for invisible people.
	var _pending_model_path: String = ""
	var _pending_opt_tex: bool = false
	var _pending_kind: String = ""
	var body_kind: String = "" # Phase 2 WS-C CharacterBodies kind
	var gender: String = "male"

	# Polish item 1 (slow start): per-model caches shared by all agents.
	# _measure_local_aabb iterates EVERY vertex of the skinned model and
	# _downscale_tex copies the whole image via get_image() — both were
	# repeated for every agent built from the same 3 models, at startup
	# and on every later first activation. The AABB is a property of the
	# model, and the texture downscale mutates the shared texture once;
	# caching both is result-identical.
	static var behavior_rate: float = 1.0 # quality tier (Low 0.45)
	static var day_phase: int = 1 # 0 morning, 1 midday, 2 afternoon
	static var _aabb_cache: Dictionary = {} # model path -> AABB
	static var _tex_done: Dictionary = {} # "rid:max_dim" -> true
	var _model_path: String = ""

	func defer_model(path: String, opt_tex: bool, kind: String = "") -> void:
		_pending_model_path = path
		_pending_opt_tex = opt_tex
		_pending_kind = kind

	func has_pending_model() -> bool:
		return _pending_model_path != ""

	func build_pending_model() -> void:
		_build_pending_model()

	func _build_pending_model() -> void:
		if _pending_model_path == "":
			return
		_model_path = _pending_model_path
		var packed: PackedScene = load(_pending_model_path)
		var opt := _pending_opt_tex
		var kind := _pending_kind
		_pending_model_path = ""
		setup_model(packed, opt, kind)

	func setup_model(packed: PackedScene, opt_tex: bool, kind: String = "") -> void:
		if packed == null:
			return
		if kind == "":
			kind = _Bodies.kind_for_path(_model_path)
		body_kind = kind
		var sp: Dictionary = _Bodies.spec(kind)
		gender = str(sp.get("gender", "male"))
		if kind.begins_with("mix_"):
			# READY-ANIM: Mixamo street people build through the
			# registry (native height, authored clothes, mix/*
			# ready-clip library). No outfit tint / cap accessories
			# over authored photo textures.
			var built: Dictionary = _Bodies.build(kind, self, 0.80,
				180.0, ped_id * 131 + 7)
			if built.is_empty():
				return
			var minst: Node3D = built["node"]
			add_child(minst)
			_model_node = minst
			_build_props()
			skeleton = built["skeleton"]
			anim_player = built["anim_player"]
			anim_graph = built["graph"]
			anim_graph.set_active(false) # until activate()
			_configure_meshes(minst, opt_tex)
			width_scale = 1.0
			return
		var inst := packed.instantiate()
		# Rendered height per body (female 1.60-1.63 m, male 1.59-1.68 m);
		# per-agent height_scale variety multiplies at the agent node.
		var ab2 := _cached_aabb(inst)
		var s2 := float(sp.get("height", 1.64)) / maxf(ab2.size.y, 0.001)
		inst.scale = Vector3.ONE * s2
		inst.rotation_degrees.y = 180.0
		inst.position.y = -ab2.position.y * s2
		add_child(inst)
		_model_node = inst
		_build_props()
		skeleton = _find_cls(inst, "Skeleton3D")
		anim_player = _find_cls(inst, "AnimationPlayer")
		if anim_player == null:
			# MakeHuman GLBs ship no clips; graph drives retarget lib.
			anim_player = AnimationPlayer.new()
			anim_player.name = "AnimationPlayer"
			inst.add_child(anim_player)
			anim_player.root_node = anim_player.get_path_to(inst)
		if anim_player:
			for a in ["Idle", "Walk", "Run", "Take 001"]:
				if anim_player.has_animation(a):
					anim_player.get_animation(a).loop_mode = Animation.LOOP_LINEAR
		if anim_player != null:
			if anim_graph == null:
				anim_graph = _AnimGraph.new()
				anim_graph.name = "PedAnimGraph"
				add_child(anim_graph)
			# Idle/walk variety per pool slot so the crowd does not
			# share one gait: formal walk + UAL idle on some slots.
			var own_idle := bool(sp.get("own_idle", true))
			var idle_clip := "wsb/Idle_Loop" if (ped_id % 3 == 0 or not own_idle) else "Idle"
			var walk_clip := "wsb/Walk_Formal_Loop" if ped_id % 4 == 1 \
					else "wsb/Walk_Loop"
			anim_graph.setup(inst, anim_player, 0.80, idle_clip, walk_clip,
				str(sp.get("lib", "")), [], true)
			_Bodies.apply_variety(anim_graph, ped_id * 131 + 7, gender)
			anim_graph.set_active(false) # until activate()
		_configure_meshes(inst, opt_tex)
		width_scale = 0.90 + 0.24 * _hash01(ped_id * 37 + 11, 77)
		_apply_outfit_tint(inst)
		_build_accessories()

	## P6-10 pooled props: one shared phone mesh/material + one shared bag
	## mesh for the whole pool; per-ped instances stay hidden unless the
	## manager grants a prop slot (near-player behavior peds only), so the
	## draw-call cost is capped by quality tier, not by pool size.
	func _build_props() -> void:
		if _phone_mesh == null:
			_phone_mesh = BoxMesh.new()
			_phone_mesh.size = Vector3(0.075, 0.15, 0.016)
			_phone_mat = StandardMaterial3D.new()
			_phone_mat.albedo_color = Color(0.08, 0.09, 0.12)
			_phone_mat.roughness = 0.35
			_phone_mat.metallic_specular = 0.7
			# P8-11: shared part meshes for a real shopping bag
			# (tapered-look body, dark opening rim, handles, stripe)
			# instead of one plain pink box.
			for spec in [["body", Vector3(0.34, 0.38, 0.16)],
					["base", Vector3(0.30, 0.05, 0.13)],
					["rim", Vector3(0.355, 0.045, 0.175)],
					["stripe", Vector3(0.345, 0.09, 0.165)],
					["handle_v", Vector3(0.018, 0.13, 0.018)],
					["handle_h", Vector3(0.018, 0.018, 0.11)]]:
				var bm := BoxMesh.new()
				bm.size = spec[1]
				_bag_meshes[spec[0]] = bm
		_phone_prop = MeshInstance3D.new()
		_phone_prop.mesh = _phone_mesh
		_phone_prop.material_override = _phone_mat
		_phone_prop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_phone_prop.visible = false
		add_child(_phone_prop)
		# Natural retail palette (kraft/cream/navy/burgundy/teal);
		# the old flat pink box read as a toy block in Ashraf's photo.
		var bag_cols: Array[Color] = [Color(0.76, 0.62, 0.42), Color(0.92, 0.88, 0.78),
			Color(0.16, 0.24, 0.42), Color(0.45, 0.16, 0.22), Color(0.14, 0.42, 0.44)]
		var bag_mat := StandardMaterial3D.new()
		bag_mat.albedo_color = bag_cols[ped_id % bag_cols.size()]
		bag_mat.roughness = 0.85
		var dark_mat := StandardMaterial3D.new()
		dark_mat.albedo_color = bag_mat.albedo_color.darkened(0.45)
		dark_mat.roughness = 0.9
		var stripe_mat := StandardMaterial3D.new()
		stripe_mat.albedo_color = Color(0.95, 0.93, 0.88) if ped_id % 2 == 0 else Color(0.85, 0.62, 0.20)
		stripe_mat.roughness = 0.7
		_bag_prop = Node3D.new()
		for part in [["body", bag_mat, Vector3.ZERO],
				["base", dark_mat, Vector3(0, -0.185, 0)],
				["rim", dark_mat, Vector3(0, 0.20, 0)],
				["stripe", stripe_mat, Vector3(0, 0.08, 0)]]:
			var mi := MeshInstance3D.new()
			mi.mesh = _bag_meshes[part[0]]
			mi.material_override = part[1]
			mi.position = part[2]
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_bag_prop.add_child(mi)
		for hx in [-0.09, 0.09]: # two loop handles rising to the hand
			for hz in [-0.045, 0.045]:
				var hv := MeshInstance3D.new()
				hv.mesh = _bag_meshes["handle_v"]
				hv.material_override = dark_mat
				hv.position = Vector3(hx, 0.28, hz)
				hv.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_bag_prop.add_child(hv)
			var hh := MeshInstance3D.new()
			hh.mesh = _bag_meshes["handle_h"]
			hh.material_override = dark_mat
			hh.position = Vector3(hx, 0.345, 0)
			hh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_bag_prop.add_child(hh)
		_bag_prop.visible = false
		add_child(_bag_prop)

	## P10 WS1: curated outfit + skin/hair variety. Clothing albedo is
	## replaced by a shared procedural fabric tinted to the outfit
	## colour (stock textures made tints invisible/muddy - see OUTFITS).
	## Nathan's single atlas gets only a subtle warm/cool shift plus
	## accessories/proportions, so his skin never turns a clothing colour.
	func _apply_outfit_tint(root_node: Node) -> void:
		var outfit: Array = OUTFITS[ped_id % OUTFITS.size()]
		var dark_base := "C04" in _model_path or body_kind == "gang"
		var skin: Color = (SKIN_TINTS_DARK if dark_base else SKIN_TINTS)[(ped_id * 7 + 2) % 6]
		var hair: Color = HAIR_TINTS[(ped_id * 5 + 1) % HAIR_TINTS.size()]
		if body_kind in ["emma", "laura", "gang", "mission"]:
			# MH hair albedo is mid-grey detail (CHR hair is near-black):
			# lift the palette so brown/blond/grey read at distance.
			hair = Color(minf(hair.r * 1.3, 1.35), minf(hair.g * 1.3, 1.35),
				minf(hair.b * 1.3, 1.35))
		var stack: Array[Node] = [root_node]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n is MeshInstance3D:
				var mi := n as MeshInstance3D
				if mi.mesh != null:
					for s in range(mi.mesh.get_surface_count()):
						var mat := mi.mesh.surface_get_material(s)
						if not (mat is StandardMaterial3D):
							continue
						var mname := mat.resource_name.to_lower()
						var dup := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
						if "nathan" in mname:
							var shifts := [Color(1, 1, 1), Color(0.94, 0.97, 1.06),
								Color(1.06, 0.98, 0.90), Color(0.90, 0.93, 0.97)]
							dup.albedo_color = shifts[ped_id % shifts.size()]
						elif _key_hit(mname, SHOE_KEYS):
							dup.albedo_texture = _fabric(0)
							dup.albedo_color = outfit[4]
							dup.roughness = 0.55
							dup.metallic_specular = 0.35
						elif _key_hit(mname, TOP_KEYS):
							dup.albedo_texture = _fabric(int(outfit[1]))
							dup.albedo_color = outfit[0]
							dup.roughness = 0.88
							dup.metallic_specular = 0.28
							if dup.normal_texture != null:
								dup.normal_scale = 0.55
						elif _key_hit(mname, BOTTOM_KEYS):
							dup.albedo_texture = _fabric(int(outfit[3]))
							dup.albedo_color = outfit[2]
							dup.roughness = 0.90
							dup.metallic_specular = 0.28
							if dup.normal_texture != null:
								dup.normal_scale = 0.55
						elif "skin" in mname:
							dup.albedo_color = dup.albedo_color * skin
							dup.roughness = 0.58
							dup.metallic_specular = 0.38
						elif "hair" in mname or "beard" in mname or "eyebrow" in mname:
							dup.albedo_color = hair if "hair" in mname else Color(
								minf(hair.r, 1.0), minf(hair.g, 1.0), minf(hair.b, 1.0))
							dup.roughness = 0.48
							dup.metallic_specular = 0.55
						elif "eye" in mname:
							dup.roughness = 0.10
							dup.metallic_specular = 0.80
						else:
							continue
						mi.set_surface_override_material(s, dup)
			for ch in n.get_children():
				stack.append(ch)

	static func _key_hit(mname: String, keys: Array[String]) -> bool:
		for k in keys:
			if k in mname:
				return true
		return false

	## Shared near-white procedural fabrics; outfit colour multiplies.
	static func _fabric(pattern: int) -> ImageTexture:
		if _fabric_tex.is_empty():
			var rng := RandomNumberGenerator.new()
			rng.seed = 101010
			for p in range(4):
				var img := Image.create(128, 128, false, Image.FORMAT_RGB8)
				for y in 128:
					for x in 128:
						var v := 0.94 + 0.06 * float((x + y) % 2)
						if p == 1 and (y % 32) < 13:
							v *= 0.68 # horizontal stripes
						elif p == 2 and ((x % 32) < 4 or (y % 32) < 4):
							v *= 0.62 # check grid
						elif p == 3:
							v *= 0.90 + 0.10 * float(((x + y * 2) % 6) < 3) # denim twill
						v *= rng.randf_range(0.96, 1.0)
						img.set_pixel(x, y, Color(v, v, v))
				_fabric_tex.append(ImageTexture.create_from_image(img))
		return _fabric_tex[clampi(pattern, 0, 3)]

	static func _acc_mat(col: Color) -> StandardMaterial3D:
		var key := col.to_html()
		if not _acc_mats.has(key):
			var m := StandardMaterial3D.new()
			m.albedo_color = col
			m.roughness = 0.82
			m.metallic_specular = 0.30
			_acc_mats[key] = m
		return _acc_mats[key]

	static func _acc_mesh(key: String) -> Mesh:
		if not _acc_meshes.has(key):
			var mesh: Mesh
			match key:
				"dome":
					var sm := SphereMesh.new()
					sm.radius = 0.118
					sm.height = 0.236
					sm.radial_segments = 16
					sm.rings = 8
					sm.is_hemisphere = true
					mesh = sm
				"brim":
					var cm := CylinderMesh.new()
					cm.top_radius = 0.095
					cm.bottom_radius = 0.095
					cm.height = 0.012
					cm.radial_segments = 16
					mesh = cm
				"bucket_top":
					var cm2 := CylinderMesh.new()
					cm2.top_radius = 0.104
					cm2.bottom_radius = 0.126
					cm2.height = 0.115
					cm2.radial_segments = 16
					mesh = cm2
				"bucket_brim":
					var cm3 := CylinderMesh.new()
					cm3.top_radius = 0.162
					cm3.bottom_radius = 0.168
					cm3.height = 0.011
					cm3.radial_segments = 20
					mesh = cm3
				"band":
					var cm4 := CylinderMesh.new()
					cm4.top_radius = 0.121
					cm4.bottom_radius = 0.123
					cm4.height = 0.038
					cm4.radial_segments = 16
					mesh = cm4
				"pack":
					var bm := BoxMesh.new()
					bm.size = Vector3(0.30, 0.42, 0.17)
					mesh = bm
				"pack_flap":
					var bm2 := BoxMesh.new()
					bm2.size = Vector3(0.27, 0.20, 0.035)
					mesh = bm2
				"pack_pocket":
					var bm3 := BoxMesh.new()
					bm3.size = Vector3(0.19, 0.17, 0.04)
					mesh = bm3
				"strap":
					var bm4 := BoxMesh.new()
					bm4.size = Vector3(0.055, 0.36, 0.018)
					mesh = bm4
				"glasses":
					var bm5 := BoxMesh.new()
					bm5.size = Vector3(0.165, 0.048, 0.022)
					mesh = bm5
				_:
					var bm6 := BoxMesh.new()
					bm6.size = Vector3(0.02, 0.02, 0.11)
					mesh = bm6
			_acc_meshes[key] = mesh
		return _acc_meshes[key]

	func _bone_like(candidates: Array[String]) -> String:
		if skeleton == null:
			return ""
		for i in range(skeleton.get_bone_count()):
			var bn := skeleton.get_bone_name(i)
			var low := bn.to_lower()
			for c in candidates:
				if low == c or low.ends_with(":" + c) or low.ends_with("_" + c):
					return bn
		for i in range(skeleton.get_bone_count()):
			var bn2 := skeleton.get_bone_name(i)
			var low2 := bn2.to_lower()
			for c in candidates:
				if c in low2 and "top" not in low2 and "end" not in low2:
					return bn2
		return ""

	## P10 WS1 accessories: cap / bucket hat / beanie, backpack with
	## chest straps, sunglasses. Deterministic per pool slot, shared
	## meshes/materials, shadow off, culled past 70 m - light on phone.
	## CHR bone-space +Y up / +Z front. P12 hotfix WS1: Nathan's rig
	## is NOT that family -- head-bone axes are X=up/Y=back/Z=left
	## (measured in GangSystem P12-WS2), so Nathan hat/glasses sat
	## behind the head as a floating disc. Nathan parts now go under
	## a holder basis that maps part-space to bone-space, exactly as
	## the gang cap does. (Nathan peds never get backpacks: ped_id%3
	## is always 2 for Nathan slots, backpack wants 1.)
	## Unit factor adapts metre vs centimetre rigs (Nathan).
	func _build_accessories() -> void:
		if skeleton == null:
			return
		var accent: Color = ACCENT_COLS[(ped_id * 3 + 1) % ACCENT_COLS.size()]
		var dark := Color(0.13, 0.13, 0.15)
		var head_bone := _bone_like(["head"])
		var chest_bone := _bone_like(["spine2", "spine_02", "chest", "spine1"])
		var hat_kind: int = [0, 1, 0, 2, 0, 3, 1, 0][ped_id % 8] # 0 none 1 cap 2 bucket 3 beanie
		if gender == "female":
			hat_kind = 0 # caps clip through bob/long hair
		if head_bone != "" and hat_kind != 0:
			var f := _bone_unit(head_bone)
			var attach := _head_parent(head_bone, "P10Hat")
			if "nathan" in _model_path.to_lower():
				f = 1.0 # holder carries the centimetre scale
			if hat_kind == 1:
				_acc_part(attach, "dome", accent, Vector3(0, 0.112, -0.008) * f,
					Vector3(0.94, 0.78, 1.0) * f, Vector3(-0.10, 0, 0))
				_acc_part(attach, "brim", accent.darkened(0.18), Vector3(0, 0.100, 0.128) * f,
					Vector3(1.0, 1.0, 1.45) * f, Vector3(0.16, 0, 0))
			elif hat_kind == 2:
				_acc_part(attach, "bucket_top", accent, Vector3(0, 0.152, -0.005) * f,
					Vector3.ONE * f, Vector3.ZERO)
				_acc_part(attach, "bucket_brim", accent.darkened(0.12), Vector3(0, 0.100, 0) * f,
					Vector3(1.0, 1.0, 1.05) * f, Vector3(0.05, 0, 0))
			else:
				_acc_part(attach, "dome", accent, Vector3(0, 0.122, -0.008) * f,
					Vector3(0.97, 0.85, 1.02) * f, Vector3.ZERO)
				_acc_part(attach, "band", accent.darkened(0.25), Vector3(0, 0.112, -0.005) * f,
					Vector3(1.0, 1.0, 1.05) * f, Vector3.ZERO)
		if head_bone != "" and ped_id % 5 == 2:
			var f2 := _bone_unit(head_bone)
			var gattach := _head_parent(head_bone, "P10Glasses")
			if "nathan" in _model_path.to_lower():
				f2 = 1.0 # holder carries the centimetre scale
			_acc_part(gattach, "glasses", dark, Vector3(0, 0.082, 0.108) * f2,
				Vector3.ONE * f2, Vector3(0.06, 0, 0))
			_acc_part(gattach, "temple", dark, Vector3(-0.088, 0.088, 0.045) * f2,
				Vector3.ONE * f2, Vector3.ZERO)
			_acc_part(gattach, "temple", dark, Vector3(0.088, 0.088, 0.045) * f2,
				Vector3.ONE * f2, Vector3.ZERO)
		if chest_bone != "" and ped_id % 3 == 1:
			var f3 := _bone_unit(chest_bone)
			var pattach := _attach(chest_bone, "P10Backpack")
			var pack_col: Color = ACCENT_COLS[(ped_id * 5 + 3) % ACCENT_COLS.size()]
			_acc_part(pattach, "pack", pack_col, Vector3(0, -0.06, -0.232) * f3,
				Vector3.ONE * f3, Vector3(0.06, 0, 0))
			_acc_part(pattach, "pack_flap", pack_col.darkened(0.30), Vector3(0, 0.06, -0.335) * f3,
				Vector3.ONE * f3, Vector3(0.06, 0, 0))
			_acc_part(pattach, "pack_pocket", pack_col.darkened(0.15), Vector3(0, -0.16, -0.340) * f3,
				Vector3.ONE * f3, Vector3(0.06, 0, 0))
			_acc_part(pattach, "strap", dark, Vector3(-0.125, -0.03, 0.152) * f3,
				Vector3.ONE * f3, Vector3(-0.10, 0, 0))
			_acc_part(pattach, "strap", dark, Vector3(0.125, -0.03, 0.152) * f3,
				Vector3.ONE * f3, Vector3(-0.10, 0, 0))

	func _bone_unit(bone_name: String) -> float:
		var idx := skeleton.find_bone(bone_name)
		if idx < 0:
			return 1.0
		var y := absf(skeleton.get_bone_global_rest(idx).origin.y)
		if y > 20.0:
			return y / 1.55 # centimetre rig
		return 1.0

	func _attach(bone_name: String, node_name: String) -> BoneAttachment3D:
		var attach := BoneAttachment3D.new()
		attach.name = node_name
		attach.bone_name = bone_name
		skeleton.add_child(attach)
		return attach

	## Parent node for head accessories: the BoneAttachment itself on
	## CHR rigs; on Nathan a holder under it whose basis maps
	## part-space (+Y up, +Z front) to Nathan bone-space
	## (X=up, Y=back, Z=left), scaled by the centimetre factor.
	func _head_parent(bone_name: String, node_name: String) -> Node3D:
		var attach := _attach(bone_name, node_name)
		if "nathan" not in _model_path.to_lower():
			return attach
		var f := _bone_unit(bone_name)
		var holder := Node3D.new()
		holder.name = node_name + "Holder"
		holder.transform = Transform3D(
			Basis(Vector3(0, 0, -1), Vector3(1, 0, 0),
				Vector3(0, -1, 0)).scaled(Vector3.ONE * f),
			Vector3.ZERO)
		attach.add_child(holder)
		return holder

	func _acc_part(parent: Node3D, key: String, col: Color, pos: Vector3,
			scl: Vector3, rot: Vector3) -> void:
		var mi := MeshInstance3D.new()
		mi.mesh = _acc_mesh(key)
		mi.material_override = _acc_mat(col)
		mi.position = pos
		mi.scale = scl
		mi.rotation = rot
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 70.0
		parent.add_child(mi)

	func _cached_aabb(inst: Node3D) -> AABB:
		if _model_path != "" and _aabb_cache.has(_model_path):
			return _aabb_cache[_model_path]
		var ab := _measure_local_aabb(inst)
		if _model_path != "":
			_aabb_cache[_model_path] = ab
		return ab

	func _measure_local_aabb(root: Node3D) -> AABB:
		var box := AABB()
		var first := true
		var stack: Array[Dictionary] = [{"node": root, "xf": Transform3D.IDENTITY}]
		while not stack.is_empty():
			var item: Dictionary = stack.pop_back()
			var n: Node = item["node"]
			var xf: Transform3D = item["xf"]
			for ch in n.get_children():
				var cxf := xf * (ch as Node3D).transform if ch is Node3D else xf
				stack.append({"node": ch, "xf": cxf})
			if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
				var mi := n as MeshInstance3D
				for s in range(mi.mesh.get_surface_count()):
					var arr := mi.mesh.surface_get_arrays(s)
					var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
					for v in verts:
						var wv := xf * v
						if first:
							box = AABB(wv, Vector3.ZERO); first = false
						else:
							box = box.expand(wv)
		return box

	func _configure_meshes(n: Node, opt_tex: bool) -> void:
		if n is MeshInstance3D:
			var mi: MeshInstance3D = n
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if opt_tex:
				mi.visibility_range_end = 90.0
				if mi.mesh:
					for s in range(mi.mesh.get_surface_count()):
						var mat := mi.mesh.surface_get_material(s)
						if mat is StandardMaterial3D:
							var mname := mat.resource_name.to_lower()
							var is_face := ("skin" in mname or "head" in mname or "face" in mname or "eye" in mname or "mouth" in mname or "hair" in mname)
							var max_dim := 512 if is_face else 256
							_downscale_tex(mat.albedo_texture, max_dim)
							_downscale_tex(mat.normal_texture, 256)
							_downscale_tex(mat.roughness_texture, 256)
		for ch in n.get_children():
			_configure_meshes(ch, opt_tex)

	func _downscale_tex(tex: Texture2D, max_sz: int) -> void:
		if tex is ImageTexture:
			var key := "%d:%d" % [tex.get_rid().get_id(), max_sz]
			if _tex_done.has(key):
				return
			_tex_done[key] = true
			var img: Image = tex.get_image()
			if img and (img.get_width() > max_sz or img.get_height() > max_sz):
				var w := mini(img.get_width(), max_sz)
				var h := mini(img.get_height(), max_sz)
				img.resize(w, h, Image.INTERPOLATE_BILINEAR)
				tex.set_image(img)

	func activate(spawn_pos: Vector3, p_target: Vector3, p_speed: float, start_social: bool = false, social_dur: float = 0.0) -> void:
		_build_pending_model()
		is_active = true
		spawn_serial += 1
		# Personality: stable per pool slot, jittered per spawn so the same
		# slot is not the same person every recycle. Tempo spreads cadence
		# +-14% so crowds never march in lockstep.
		var h1 := _hash01(ped_id * 131 + spawn_serial * 17, 41)
		var h2 := _hash01(ped_id * 57 + spawn_serial * 29, 42)
		var h3 := _hash01(ped_id * 91 + spawn_serial * 7, 43)
		bravery = h2
		sociability = h3
		# WS-B gait profile: stride/arm/posture/sway/phase/turn/space
		# all vary per spawn so no two neighbours walk alike and the
		# crowd never marches in lockstep (was tempo-only, same phase).
		var gait: Dictionary = _Life.gait_profile(ped_id * 131 + spawn_serial * 17)
		tempo = float(gait["tempo"])
		stride_k = float(gait["stride_k"])
		arm_amp_k = float(gait["arm_amp"])
		posture_lean = float(gait["posture_lean"])
		sway_k = float(gait["sway"])
		turn_k = float(gait["turn_k"])
		personal_space = float(gait["space"])
		idle_kind = int(gait["idle_kind"])
		_phase = float(gait["phase"]) * TAU
		avoid_vec = Vector3.ZERO
		vel_vec = Vector3.ZERO
		bump_cd = 0.0
		cover_duck = false
		look_hold = 0.0
		glance_cd = 1.0 + h1 * 4.0
		# WS-D gait variety per spawn: female mocap / hurry / casual /
		# happy / sad / slow / limp + idle variant, speed matched.
		_variety_seed = ped_id * 131 + spawn_serial * 17
		_getup_fired = false
		if anim_graph:
			var vv: Dictionary = _Bodies.apply_variety(anim_graph,
					_variety_seed, gender)
			gait_style = str(vv["style"])
			_variety_mul = float(vv["speed_mul"])
		# Routine role by personality + day phase: morning commuters/
		# joggers, midday shoppers/vendors, afternoon tourists.
		var rr := _hash01(ped_id * 73 + spawn_serial * 31, 44)
		if day_phase == 0:
			routine_role = 0 if rr < 0.42 else (2 if rr < 0.60 else (5 if rr < 0.80 else 1))
		elif day_phase == 2:
			routine_role = 4 if rr < 0.34 else (1 if rr < 0.62 else (0 if rr < 0.82 else 3))
		else:
			routine_role = 1 if rr < 0.36 else (3 if rr < 0.54 else (0 if rr < 0.78 else 4))
		knock_t = 0.0
		knock_vel = Vector3.ZERO
		interact_cd = 0.0
		behavior = 1 if start_social else 0
		behavior_timer = social_dur
		partner = null
		look_weight = 0.0
		look_want = 0.0
		greet_cd = 2.0 + h1 * 6.0
		bubble_cd = 1.0 + h2 * 5.0
		sit_blend = 0.0
		prop_allowed = false
		if _model_node:
			_model_node.position.y = 0.0
		_cur_speed = 0.0
		if anim_graph:
			anim_graph.speed_k = 0.80 # READY-ANIM: clip own cadence
			anim_graph.set_active(true)
			anim_graph.set_action_loop("", 0.0)
			anim_graph.set_locomotion(Vector2.ZERO)
			# WS-B phase desync: start mid-cycle at this ped's own
			# offset (BlendSpace sync otherwise aligns every walker).
			if anim_graph.tree:
				anim_graph.tree.advance(_phase / TAU * 1.33)
		_panic_age = 99.0
		_prev_state = 0
		_yaw_rate = 0.0
		rotation.x = 0.0
		rotation.z = 0.0
		if _model_node:
			_model_node.rotation = Vector3.ZERO
		visible = true
		global_position = spawn_pos
		target_pos = p_target
		walk_speed = p_speed * _variety_mul
		_is_crossing = false
		_fade_in_timer = 0.40
		scale = Vector3(width_scale, 1.0, width_scale) * 0.05 * height_scale
		if start_social:
			state = 4
			_state_timer = social_dur
			var look_d := p_target - spawn_pos
			look_d.y = 0.0
			if look_d.length_squared() > 0.001:
				look_at(spawn_pos + look_d.normalized(), Vector3.UP)
			_play("Idle")
		else:
			state = 1
			_state_timer = 0.0
			_play("Walk")

	# Round-10 Fix 4 helpers (coastal district walk segments).
	func _in_district() -> bool:
		if DISTRICT_RECT.has_point(Vector2(global_position.x, global_position.z)):
			return true
		# P8-B2 expansion ped zones.
		var p := Vector2(global_position.x, global_position.z)
		return Rect2(-330.0, -2420.0, 560.0, 520.0).has_point(p) \
			or Rect2(-940.0, 1440.0, 160.0, 170.0).has_point(p) \
			or Rect2(-700.0, 2080.0, 160.0, 230.0).has_point(p) \
			or Rect2(1400.0, -360.0, 260.0, 240.0).has_point(p) # PHASE12 Port

	func _active_segs() -> Array:
		# Segment set for wherever this ped currently is.
		if DISTRICT_RECT.has_point(Vector2(global_position.x, global_position.z)):
			return DISTRICT_SEGS.map(func(seg): return [
				Vector3(seg[0].x, DISTRICT_GROUND_Y, seg[0].y),
				Vector3(seg[1].x, DISTRICT_GROUND_Y, seg[1].y)])
		return EXPANSION_SEGS

	func _district_next_target(rng: RandomNumberGenerator) -> Vector3:
		# Nearest segment (district or P8-B2 expansion): head to its
		# far end; not on it yet: head to its nearest point first.
		var segs := _active_segs()
		var best: Array = segs[0]
		var best_d := 1.0e9
		var here := Vector2(global_position.x, global_position.z)
		for seg in segs:
			var a := Vector2(seg[0].x, seg[0].z)
			var b := Vector2(seg[1].x, seg[1].z)
			var ab := b - a
			var t := clampf((here - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
			var d := (a + ab * t).distance_squared_to(here)
			if d < best_d:
				best_d = d
				best = seg
		ground_y = float(best[0].y)
		if best_d > 36.0:
			var a2 := Vector2(best[0].x, best[0].z)
			var b2 := Vector2(best[1].x, best[1].z)
			var ab2 := b2 - a2
			var t2 := clampf((here - a2).dot(ab2) / ab2.length_squared(), 0.0, 1.0)
			var np := a2 + ab2 * t2
			return Vector3(np.x, ground_y, np.y)
		if rng.randf() < 0.25: # occasionally stroll to another segment
			var seg2: Array = segs[rng.randi() % segs.size()]
			# Only stroll within the same zone (segments are far apart
			# between island/gas/motel; the walk would cross the road).
			if (seg2[0] as Vector3).distance_to(global_position) < 260.0:
				ground_y = float(seg2[0].y)
				return seg2[0] if rng.randf() < 0.5 else seg2[1]
		var da := here.distance_squared_to(Vector2(best[0].x, best[0].z))
		var db := here.distance_squared_to(Vector2(best[1].x, best[1].z))
		return best[1] if da >= db else best[0]

	static func _hash01(a: int, salt: int) -> float:
		var h := a * 374761393 + salt * 2246822519
		h = (h ^ (h >> 13)) * 1274126177
		h = h ^ (h >> 16)
		var r := h % 100003
		if r < 0:
			r += 100003
		return float(r) / 100003.0

	func deactivate() -> void:
		is_active = false
		behavior = 0
		partner = null
		look_want = 0.0
		if _phone_prop: _phone_prop.visible = false
		if _bag_prop: _bag_prop.visible = false
		if _model_node:
			_model_node.position.y = 0.0
			_model_node.rotation = Vector3.ZERO
		knock_t = 0.0
		on_district_ground = false
		visible = false
		state = 0
		if anim_graph:
			anim_graph.set_active(false)
		position = Vector3(0.0, -50.0, 0.0)
		if anim_player and anim_player.is_playing():
			anim_player.pause()
		_move_accum = 0.0
		_ai_accum = 0.0
		_current_anim = "" # P8-5: was kept, so _play() early-returned
		# on recycle and the ped stayed paused in rest/T pose.

	func step_movement(delta: float) -> void:
		if not is_active:
			return
		if _fade_in_timer > 0.0:
			_fade_in_timer = maxf(0.0, _fade_in_timer - delta)
			var sc := lerpf(1.0, 0.05, _fade_in_timer / 0.40)
			scale = Vector3(width_scale, 1.0, width_scale) * sc * height_scale
		_panic_age += delta
		interact_cd = maxf(0.0, interact_cd - delta)
		greet_cd = maxf(0.0, greet_cd - delta)
		bubble_cd = maxf(0.0, bubble_cd - delta)
		look_weight = move_toward(look_weight, look_want, 2.6 * delta)
		bump_cd = maxf(0.0, bump_cd - delta)
		look_hold = maxf(0.0, look_hold - delta)
		glance_cd = maxf(0.0, glance_cd - delta)
		duck_k = move_toward(duck_k, 1.0 if behavior == 26 and state == 9 else 0.0, 4.5 * delta)
		var want_sit := 1.0 if (behavior == 5 and state == 8) else 0.0
		sit_blend = move_toward(sit_blend, want_sit, 1.8 * delta)
		if _model_node:
			_model_node.position.y = 0.0 if anim_graph else -0.44 * sit_blend
			if behavior == 26 and state == 9:
				_model_node.position.y = -0.27 * duck_k # duck: hips drop with bent knees
		_update_props()
		# Item 7: gunfire/KO flee arrives from GameplayDirector as
		# state 5 with walk_speed 3.4 — detect the transition and play
		# the panic reaction (arms up, then sprint) even though the
		# director owns the flee target.
		var fleeing := state == 6 or (state == 5 and walk_speed >= 2.6)
		var was_fleeing := _prev_state == 6 or (_prev_state == 5 and walk_speed >= 2.6)
		if fleeing and not was_fleeing and _panic_age > 2.0:
			_panic_age = 0.0
			behavior = 0
			partner = null
		_prev_state = state
		if state == 10:
			# Ragdoll-lite knockdown: slide with friction, body tips
			# over (model pitch), small bounce, then get up startled.
			knock_t += delta
			global_position += knock_vel * delta
			global_position.y = ground_y if on_district_ground else PedestrianNavigation.SIDEWALK_Y
			knock_vel = knock_vel.move_toward(Vector3.ZERO, 6.5 * delta)
			_cur_speed = 0.0
			if knock_t > 2.45 and not _getup_fired:
				_getup_fired = true
				if anim_graph and anim_graph.is_active_graph():
					# WS-D get-up mocap instead of root-tip reversal.
					anim_graph.set_action_loop("wsd/GetUp_FromGround",
							0.95, 1.7, 6.0)
			if _model_node:
				var fall := clampf(knock_t / 0.38, 0.0, 1.0)
				var rise := clampf((knock_t - 2.6) / 0.7, 0.0, 1.0)
				# Hit_Knockback clip owns the fall to the back now;
				# root tip is only a directional accent (was -1.32,
				# which with the clip would rotate through the floor).
				var tip := -0.30 * fall * (1.0 - rise)
				_model_node.rotation.x = tip
				_model_node.position.y = 0.16 * sin(fall * PI) * (1.0 - rise)
			if knock_t > 3.4:
				if _model_node:
					_model_node.rotation = Vector3.ZERO
					_model_node.position.y = 0.0
				behavior = 19
				state = 9
				_state_timer = 1.1
				_panic_age = 0.4
			return
		if state == 0 or state == 2 or state == 4 or state == 8 or state == 9:
			_cur_speed = move_toward(_cur_speed, 0.0, 7.0 * delta)
			_play("Idle")
			_update_graph_action()
			# WS-B: chat partners keep facing each other (was fixed
			# spawn facing; reactions/turns left them talking past
			# each other), reactions face their anchor/threat.
			if state == 4 and partner != null and is_instance_valid(partner):
				var to_p: Vector3 = partner.global_position - global_position
				to_p.y = 0.0
				if to_p.length_squared() > 0.04:
					anchor_yaw = atan2(-to_p.x, -to_p.z)
			if state == 4 or state == 8 or state == 9:
				var dyaw := angle_difference(rotation.y, anchor_yaw)
				var step_yaw := clampf(dyaw, -2.4 * turn_k * delta, 2.4 * turn_k * delta)
				rotation.y += step_yaw
				# Feed real yaw rate so the graph can play WS-D
				# Turn_Left/Right_90 on decisive stationary turns.
				_yaw_rate = step_yaw / maxf(delta, 0.001)
				if anim_graph and anim_graph.is_active_graph() and absf(_yaw_rate) > 1.1:
					anim_graph.set_locomotion(Vector2.ZERO, _yaw_rate)
			# WS-B personal-space shuffle / step-back / stumble travel:
			# a standing ped yields ground instead of letting the
			# player (or another ped) clip through them.
			var shuffle := Vector3.ZERO
			if behavior == 29: # near-miss step-back to a clear point
				var to_s := step_target - global_position
				to_s.y = 0.0
				if to_s.length() > 0.08:
					shuffle = to_s.normalized() * minf(2.2, to_s.length() * 4.0)
			elif behavior == 27: # bumped: stumble away, decaying
				shuffle = stumble_dir * clampf(_state_timer, 0.0, 1.0) * 1.5
			elif avoid_vec.length_squared() > 0.30 and state != 2:
				shuffle = avoid_vec * 0.55
			vel_vec = vel_vec.move_toward(shuffle, 9.0 * delta)
			if vel_vec.length_squared() > 0.0004:
				global_position += vel_vec * delta
				global_position.y = ground_y if on_district_ground else PedestrianNavigation.SIDEWALK_Y
				if anim_graph and anim_graph.is_active_graph():
					var f2 := Vector2(-sin(rotation.y), -cos(rotation.y))
					var r2 := Vector2(cos(rotation.y), -sin(rotation.y))
					var v2 := Vector2(vel_vec.x, vel_vec.z)
					anim_graph.set_locomotion(Vector2(v2.dot(r2), v2.dot(f2)), 0.0)
			return
		var spd := walk_speed * (1.75 if state == 3 else (1.45 if state == 5 else 1.0))
		if state == 6:
			spd = 3.75 # panic sprint, independent of stroll speed
		# Accel/decel smoothing: peds push off and settle instead of
		# teleporting between speeds; panic burst accelerates hardest.
		var accel := 10.0 if (state == 6 or fleeing) else (6.5 if state == 3 else 4.2)
		if spd < _cur_speed:
			accel = 7.5
		_cur_speed = move_toward(_cur_speed, spd, accel * delta)
		var to_t := target_pos - global_position
		to_t.y = 0.0
		var dist := to_t.length()
		if dist > 0.05:
			move_dir = to_t / dist
			# WS-B steering: velocity vector chases desired velocity
			# (target dir * speed + separation veer), so peds arc
			# around each other / props / the player instead of
			# walking through them on rails. Corner easing: sharp
			# heading changes bleed speed instead of pivoting.
			var heading := Vector3(-sin(rotation.y), 0.0, -cos(rotation.y))
			var turn_cos := clampf(heading.dot(move_dir), -1.0, 1.0)
			var corner_k := lerpf(0.55, 1.0, smoothstep(-1.0, 0.4, turn_cos))
			var desired_vel := move_dir * _cur_speed * corner_k + avoid_vec
			vel_vec = vel_vec.move_toward(desired_vel, (7.0 if fleeing else 4.6) * delta)
			var mv := vel_vec * delta
			if mv.length() > dist + 0.35:
				mv = mv.normalized() * (dist + 0.35)
			global_position += mv
			# Round-10 Fix 4: district peds stand on the module deck, not on
			# the grid sidewalk height.
			global_position.y = ground_y if on_district_ground else PedestrianNavigation.SIDEWALK_Y
			distance_walked += mv.length()
			# Rate-limited turning (was look_at snap): stroll turns are
			# lazy, panic turns whip around; ease-out near heading.
			var face_dir := vel_vec.normalized() if vel_vec.length_squared() > 0.04 else move_dir
			var target_yaw := atan2(-face_dir.x, -face_dir.z)
			var diff := angle_difference(rotation.y, target_yaw)
			var max_rate := (6.5 if (state == 6 or fleeing) else (4.5 if state == 3 else 2.9)) * turn_k
			var want_rate := clampf(diff * 7.0, -max_rate, max_rate)
			_yaw_rate = move_toward(_yaw_rate, want_rate, 18.0 * delta)
			var step := clampf(_yaw_rate * delta, -absf(diff), absf(diff)) * signf(diff) if diff != 0.0 else 0.0
			rotation.y += step
			_play("Run" if (state == 3 or state == 5 or state == 6 or behavior == 10) else "Walk")
			if anim_graph and anim_graph.is_active_graph():
				anim_graph.set_action_loop("", 0.0)
				# WS-D: phone-talk walkers hold the phone (upper body
				# over the gait); bag carriers already walk Carry via
				# roll_walk_variant variety swap.
				if behavior == 3:
					anim_graph.set_upper_loop("wsd/Idle_TalkingPhone_Loop", 0.85)
				else:
					anim_graph.set_upper_loop("", 0.0)
				# Local velocity incl. strafe: sidesteps around people
				# read as real steps (BlendSpace strafe), not sliding.
				var fwd2 := Vector2(-sin(rotation.y), -cos(rotation.y))
				var right2 := Vector2(cos(rotation.y), -sin(rotation.y))
				var vel2 := Vector2(vel_vec.x, vel_vec.z)
				anim_graph.set_locomotion(Vector2(vel2.dot(right2), vel2.dot(fwd2)), _yaw_rate)
			# Cadence follows actual (smoothed) speed, not target speed.
			if anim_player and spd > 0.01 and anim_graph == null:
				anim_player.speed_scale *= clampf(_cur_speed / spd, 0.35, 1.12)

	## Item 7: panic flee from a threat (fast car, gunfire via manager
	## API). Scatter: each ped breaks at its own angle, biased
	## perpendicular to a vehicle's path so crowds split both ways.
	func trigger_panic(threat: Vector3, threat_dir: Vector3 = Vector3.ZERO, cover: bool = false) -> void:
		if not is_active or state == 6:
			return
		behavior = 0
		partner = null
		_threat_pos = threat
		_panic_age = 0.0
		var away := global_position - threat
		away.y = 0.0
		away = away.normalized() if away.length_squared() > 0.01 else -move_dir
		var flee := away
		if threat_dir.length_squared() > 0.01:
			var td := threat_dir
			td.y = 0.0
			td = td.normalized()
			var perp := Vector3(-td.z, 0.0, td.x)
			if perp.dot(away) < 0.0:
				perp = -perp
			flee = (perp * 0.85 + away * 0.5).normalized()
		var scatter := sin(float(ped_id) * 2.399) * 0.55 # golden-angle spread
		flee = flee.rotated(Vector3.UP, scatter)
		target_pos = global_position + flee * (19.0 if cover else 15.0)
		target_pos.y = global_position.y
		cover_duck = cover # crouch behind cover at the end of the run
		state = 6
		_state_timer = 3.8 if cover else 3.2
		_is_crossing = false

	## Phase 5 WS-B vehicle-ped knockdown (ragdoll-lite). Director KO
	## (mood 3, Death01 clip) still owns lethal/combat falls; this is
	## the survivable traffic hit: fling, tip over, slide, get up.
	func knock_down(dir: Vector3, power: float) -> bool:
		if not is_active or state == 10:
			return false
		behavior = 25
		partner = null
		knock_t = 0.0
		var d := dir
		d.y = 0.0
		knock_dir = d.normalized() if d.length_squared() > 0.01 else -move_dir
		knock_vel = knock_dir * clampf(power, 2.0, 7.5)
		_panic_age = 0.0
		state = 10
		_state_timer = 3.4
		_is_crossing = false
		_getup_fired = false
		if anim_graph and anim_graph.is_active_graph():
			# WS-D: real knockback fall (ends on back), paired with
			# GetUp_FromGround in step_movement. Fallback inside the
			# graph if the clip is missing.
			anim_graph.oneshot_full("wsd/Hit_Knockback", 1.15)
		return true

	## WS-B bumped by the player on foot: stumble away, turn to face
	## them, hands half-up gesture, annoyed look. Not a knockdown.
	func react_bump(from_pos: Vector3, strength: float) -> bool:
		if not is_active or state in [6, 10] or bump_cd > 0.0:
			return false
		bump_cd = 1.6
		partner = null
		behavior = 27
		state = 9
		_state_timer = 1.35
		var away := global_position - from_pos
		away.y = 0.0
		stumble_dir = away.normalized() if away.length_squared() > 0.01 else -move_dir
		anchor_yaw = atan2(-(from_pos.x - global_position.x), -(from_pos.z - global_position.z))
		look_target = from_pos + Vector3(0, 1.5, 0)
		look_want = 0.95
		look_hold = 1.3
		_panic_age = 0.85 # arms half-up flinch, melts into gesture
		if anim_graph and anim_graph.is_active_graph():
			anim_graph.oneshot_full("wsb/Hit_Chest", 1.35)
		return true

	## WS-B duck/cover crouch where they stand (point-blank danger).
	func react_duck(threat: Vector3, dur: float = 2.0) -> bool:
		if not is_active or state in [6, 10]:
			return false
		partner = null
		behavior = 26
		state = 9
		_state_timer = dur
		var to_t := threat - global_position
		to_t.y = 0.0
		if to_t.length_squared() > 0.04:
			anchor_yaw = atan2(-to_t.x, -to_t.z)
		look_target = threat + Vector3(0, 1.2, 0)
		look_want = 0.9
		look_hold = dur
		_panic_age = 1.15 # brief flinch, then duck pose owns the body
		return true

	## WS-B near-miss / honk step-back: hop clear, stare at vehicle.
	func react_step_back(from_pos: Vector3) -> bool:
		if not is_active or state in [6, 10] or behavior == 29:
			return false
		partner = null
		behavior = 29
		state = 9
		_state_timer = 1.15
		var away := global_position - from_pos
		away.y = 0.0
		away = away.normalized() if away.length_squared() > 0.01 else -move_dir
		step_target = global_position + away * 1.35
		step_target.y = global_position.y
		var to_f := from_pos - global_position
		to_f.y = 0.0
		if to_f.length_squared() > 0.04:
			anchor_yaw = atan2(-to_f.x, -to_f.z)
		look_target = from_pos + Vector3(0, 1.0, 0)
		look_want = 0.95
		look_hold = 1.1
		_panic_age = 0.55
		return true

	func routine_name() -> String:
		return ["Commuter", "Shopper", "Jogger", "Vendor", "Tourist", "Worker"][clampi(routine_role, 0, 5)]

	func _bone(nm: String) -> int:
		if _bone_cache.has(nm):
			return int(_bone_cache[nm])
		var idx := -1
		if skeleton != null:
			idx = skeleton.find_bone(nm)
			if idx < 0:
				idx = skeleton.find_bone("mixamorig:" + nm)
			if idx < 0:
				for i in skeleton.get_bone_count():
					if nm in skeleton.get_bone_name(i):
						idx = i
						break
		_bone_cache[nm] = idx
		return idx

	func _offset(nm: String, e: Vector3) -> void:
		if skeleton == null:
			return
		var idx := _bone(nm)
		if idx < 0:
			return
		var q := skeleton.get_bone_pose_rotation(idx) * Quaternion.from_euler(e)
		skeleton.set_bone_pose_rotation(idx, q)

	## Procedural pose overlay, called by the manager at priority 40
	## (after AnimationPlayer, before GameplayDirector's 50 so its
	## reel/KO poses still win). Adds to the clip pose; when the clip
	## is paused (Nathan idle) resets first so offsets never accumulate.
	func apply_overlay(delta: float) -> void:
		if not is_active or skeleton == null:
			return
		if (anim_player == null or not anim_player.is_playing()) \
				and not (anim_graph and anim_graph.is_active_graph()):
			if not _idle_snapshot.is_empty():
				# P8-5: restore Nathan's standing snapshot (reset put
				# him in T-pose); overlay offsets then add on top.
				for bi in range(mini(_idle_snapshot.size(), skeleton.get_bone_count())):
					skeleton.set_bone_pose_rotation(bi, _idle_snapshot[bi][0])
					skeleton.set_bone_pose_position(bi, _idle_snapshot[bi][1])
			else:
				skeleton.reset_bone_poses()
		# READY-ANIM (Ashraf: download ready movements, do not fix
		# by code): when the animation graph is live, the ready
		# clip owns the whole body. The old procedural overlay
		# (lean/stoop, arm-swing, panic arms, ~20 sin behaviour/
		# idle poses, phase read from the legacy player) fought
		# the clip and read as disabled movement. Head tracking
		# toward look_target is the only offset left.
		if anim_graph and anim_graph.is_active_graph():
			_apply_head_track()
			return
		var t := float(Time.get_ticks_msec()) * 0.001 + _phase
		var fleeing := state == 6 or (state == 5 and walk_speed >= 2.6)
		# Panic arms-up weight: fast raise, hold, melt into sprint pump.
		var panic_w := 0.0
		if _panic_age < 1.6:
			panic_w = clampf(minf(_panic_age / 0.16, (1.6 - _panic_age) / 0.55), 0.0, 1.0)
		if panic_w > 0.01:
			# Reference flee: both arms thrown up/forward, palms out,
			# torso arching away, head turned toward the threat.
			_offset("LeftArm", Vector3(2.05 * panic_w, 0.0, 0.75 * panic_w))
			_offset("RightArm", Vector3(2.05 * panic_w, 0.0, -0.75 * panic_w))
			_offset("LeftForeArm", Vector3(0.55 * panic_w, 0.0, 0.0))
			_offset("RightForeArm", Vector3(0.55 * panic_w, 0.0, 0.0))
			_offset("Spine", Vector3(-0.20 * panic_w, 0.0, 0.0))
			_offset("Head", Vector3(-0.30 * panic_w, 0.45 * panic_w, 0.0))
			_offset("LeftShoulder", Vector3(0.0, 0.0, 0.30 * panic_w))
			_offset("RightShoulder", Vector3(0.0, 0.0, -0.30 * panic_w))
			return
		if state == 0 or state == 2 or state == 4 or state == 8 or state == 9 or state == 10:
			# WS-B: chat/sit/greet/cheer are real clips now; the
			# procedural overlay only adds head tracking on top.
			# Phone/film/hands-up keep their overlay poses (no
			# licensed clip in the free library for those).
			var clip_owned: bool = anim_graph != null \
					and anim_graph.is_active_graph() \
					and behavior in [1, 5, 6, 7, 13, 14, 15, 21]
			if clip_owned:
				pass
			elif behavior != 0:
				_apply_behavior_overlay(t)
			else:
				_apply_idle_overlay(t)
			_apply_head_track()
			return
		# Locomotion: forward lean by speed, shoulder counter-rotation,
		# head looks toward travel; flee adds sprint pump + deeper lean.
		var phase := 0.0
		if anim_player and anim_player.current_animation != "" and anim_player.current_animation_length > 0.0:
			phase = anim_player.current_animation_position / anim_player.current_animation_length
		var stride := sin(phase * TAU + _phase * 0.0)
		var k := clampf(_cur_speed / 3.6, 0.0, 1.0)
		var lean := 0.05 + posture_lean + 0.16 * k + (0.10 if fleeing else 0.0)
		_offset("Spine", Vector3(lean, stride * 0.05 * k * sway_k, clampf(-_yaw_rate * 0.03, -0.10, 0.10)))
		_offset("Spine1", Vector3(lean * 0.5, stride * 0.075 * k * sway_k, stride * 0.02 * k * sway_k))
		_offset("Hips", Vector3(0.0, -stride * 0.03 * k * sway_k, -stride * 0.02 * k * sway_k))
		_offset("LeftShoulder", Vector3(stride * (0.10 if fleeing else 0.045) * k, 0.0, 0.0))
		_offset("RightShoulder", Vector3(-stride * (0.10 if fleeing else 0.045) * k, 0.0, 0.0))
		# P6-10 arm-swing variation: per-ped amplitude/asymmetry, jog pump,
		# bag arm pinned, phone-to-ear arm, couple hand-swing toward partner.
		var swing_amp := (0.10 + sociability * 0.16) * arm_amp_k * k
		if behavior == 10:
			swing_amp = 0.42 * k
			_offset("Spine", Vector3(0.14, 0.0, 0.0))
		_offset("LeftArm", Vector3(stride * swing_amp, 0.0, 0.04 + (0.05 if gender == "female" else 0.0)))
		if behavior == 11:
			_offset("RightArm", Vector3(-stride * 0.03, 0.0, -0.16))
			_offset("RightForeArm", Vector3(0.22, 0.0, 0.0))
			_offset("Spine", Vector3(0.0, 0.0, 0.045)) # bag-side lean
		elif behavior == 3:
			_offset("RightArm", Vector3(0.30, 0.0, -0.55))
			_offset("RightForeArm", Vector3(2.05, 0.0, 0.0))
			_offset("Head", Vector3(0.06, 0.28, 0.10))
		elif behavior == 12:
			_offset("RightArm", Vector3(stride * swing_amp * 0.55, 0.0, -0.20))
			_offset("Head", Vector3(0.0, sin(t * 0.7) * 0.30, 0.0)) # glances at partner
		else:
			_offset("RightArm", Vector3(-stride * swing_amp * (0.82 + bravery * 0.3), 0.0, -0.04))
		# Head leads into turns, glances back while fleeing.
		var head_yaw := clampf(_yaw_rate * 0.14, -0.5, 0.5)
		if fleeing and _panic_age < 3.5:
			head_yaw += sin(t * 2.6) * 0.35
		_offset("Head", Vector3(-lean * 0.55, head_yaw, 0.0))
		_apply_head_track()

	## Head/eye tracking toward look_target (player / fight / threat),
	## weight smoothed in step_movement; clamped to a natural neck range
	## with a little spine follow so it never looks like an owl.
	func _apply_head_track() -> void:
		if look_weight < 0.02:
			return
		var d := look_target - global_position
		d.y = 0.0
		if d.length_squared() < 0.04:
			return
		var want_yaw := atan2(-d.x, -d.z)
		var rel := clampf(angle_difference(rotation.y, want_yaw), -0.85, 0.85)
		_offset("Head", Vector3(0.03, rel * 0.78 * look_weight, 0.0))
		_offset("Spine1", Vector3(0.0, rel * 0.22 * look_weight, 0.0))

	## P6-10 behavior pose repertoire (procedural bone offsets on the Idle
	## clip, same convention as the item-7 idle overlay). Every pose has
	## micro-motion (breath/weight-shift/gesture cycles at per-ped phase)
	## so no two peds freeze or loop in sync.
	func _apply_behavior_overlay(t: float) -> void:
		var shift := sin(t * 0.55) + sin(t * 0.21 + 1.3) * 0.5
		_offset("Hips", Vector3(0.0, shift * 0.02, shift * 0.018))
		_offset("Spine", Vector3(sin(t * 1.9) * 0.02, shift * 0.025, -shift * 0.012))
		var g := sin(t * 2.3)
		var g2 := sin(t * 1.7 + 1.9)
		match behavior:
			1, 13, 14: # chat / laugh / argue (social pair or group)
				# Cycle moods by time+personality: mostly chat, bursts of
				# laughter (sociable) or argument (low sociability).
				var mood := behavior
				if behavior == 1:
					var cyc := fmod(t * 0.11 + sociability * 3.0, 1.0)
					if cyc > 0.86 and sociability > 0.45:
						mood = 13
					elif cyc < 0.10 and sociability < 0.42:
						mood = 14
				if mood == 13: # laugh: head back, shoulders shake, hand to belly
					var shake := sin(t * 11.0) * 0.05
					_offset("Head", Vector3(-0.34 + shake, sin(t * 1.3) * 0.12, 0.0))
					_offset("Spine", Vector3(-0.10 + shake * 0.7, 0.0, 0.0))
					_offset("LeftShoulder", Vector3(shake, 0.0, 0.10))
					_offset("RightShoulder", Vector3(-shake, 0.0, -0.10))
					_offset("RightArm", Vector3(0.45, 0.0, -0.30))
					_offset("RightForeArm", Vector3(1.05, 0.0, 0.0))
					_offset("LeftArm", Vector3(0.30 + g * 0.15, 0.0, 0.35))
				elif mood == 14: # argue: pointing, head shake, emphatic chops
					_offset("RightArm", Vector3(1.25 + g * 0.18, 0.0, -0.12))
					_offset("RightForeArm", Vector3(0.12 + maxf(g2, 0.0) * 0.25, 0.0, 0.0))
					_offset("LeftArm", Vector3(0.55, 0.0, 0.55))
					_offset("LeftForeArm", Vector3(1.25, 0.0, 0.0))
					_offset("Head", Vector3(0.10, sin(t * 5.2) * 0.16, 0.0))
					_offset("Spine", Vector3(0.14, sin(t * 2.3) * 0.06, 0.0))
				else: # chat gestures + nods
					_offset("RightArm", Vector3(0.35 + g * 0.22, 0.0, -0.25))
					_offset("RightForeArm", Vector3(0.85 + g2 * 0.30, 0.0, 0.0))
					_offset("LeftArm", Vector3(0.30 + g2 * 0.20, 0.0, 0.25))
					_offset("LeftForeArm", Vector3(0.80 + g * 0.28, 0.0, 0.0))
					_offset("Head", Vector3(sin(t * 2.9) * 0.07, sin(t * 0.61) * 0.16, sin(t * 1.3) * 0.04))
			2, 20: # phone scroll / reading papers at newsstand
				_offset("Head", Vector3(0.42 + sin(t * 0.9) * 0.03, sin(t * 0.4) * 0.08, 0.0))
				_offset("RightArm", Vector3(0.55, 0.0, -0.18))
				_offset("RightForeArm", Vector3(1.18 + sin(t * 7.0) * 0.04, 0.0, 0.0))
				_offset("LeftArm", Vector3(0.42, 0.0, 0.22))
				_offset("LeftForeArm", Vector3(0.95, 0.0, 0.0))
				_offset("Spine", Vector3(0.10, 0.0, 0.0))
			3: # phone talk standing: pace-in-place sway, free-hand gestures
				_offset("RightArm", Vector3(0.30, 0.0, -0.55))
				_offset("RightForeArm", Vector3(2.05, 0.0, 0.0))
				_offset("LeftArm", Vector3(0.35 + g * 0.25, 0.0, 0.30))
				_offset("LeftForeArm", Vector3(0.70 + g2 * 0.35, 0.0, 0.0))
				_offset("Head", Vector3(0.05 + sin(t * 2.2) * 0.05, 0.30, 0.12))
				_offset("Hips", Vector3(0.0, sin(t * 1.1) * 0.06, 0.0))
			4: # window shopping: hands clasped/behind, slow scan, lean in
				_offset("LeftArm", Vector3(0.30, 0.0, -0.34))
				_offset("RightArm", Vector3(0.30, 0.0, 0.34))
				_offset("LeftForeArm", Vector3(0.85, 0.0, 0.0))
				_offset("RightForeArm", Vector3(0.85, 0.0, 0.0))
				_offset("Head", Vector3(0.08, sin(t * 0.42) * 0.42, 0.0))
				_offset("Spine", Vector3(0.07 + sin(t * 0.8) * 0.02, sin(t * 0.42) * 0.08, 0.0))
			5: # sitting on bench: thighs forward, shins down, lap hands/phone
				var sb := sit_blend
				_offset("LeftUpLeg", Vector3(1.38 * sb, 0.0, 0.07 * sb))
				_offset("RightUpLeg", Vector3(1.38 * sb, 0.0, -0.07 * sb))
				_offset("LeftLeg", Vector3(-1.34 * sb, 0.0, 0.0))
				_offset("RightLeg", Vector3(-1.34 * sb, 0.0, 0.0))
				_offset("LeftFoot", Vector3(0.08 * sb, 0.0, 0.0))
				_offset("RightFoot", Vector3(0.08 * sb, 0.0, 0.0))
				_offset("Spine", Vector3(0.06, shift * 0.02, 0.0))
				if ped_id % 2 == 0: # phone on bench
					_offset("Head", Vector3(0.40, sin(t * 0.5) * 0.07, 0.0))
					_offset("RightArm", Vector3(0.55, 0.0, -0.15))
					_offset("RightForeArm", Vector3(1.05 + sin(t * 6.0) * 0.03, 0.0, 0.0))
					_offset("LeftArm", Vector3(0.45, 0.0, 0.18))
					_offset("LeftForeArm", Vector3(0.80, 0.0, 0.0))
				else: # people-watching, arms spread on bench back
					_offset("Head", Vector3(0.0, sin(t * 0.36) * 0.48, 0.0))
					_offset("LeftArm", Vector3(-0.25, 0.0, 0.85))
					_offset("RightArm", Vector3(-0.25, 0.0, -0.85))
					_offset("LeftLeg", Vector3(sin(t * 1.4) * 0.06, 0.0, 0.0))
			6: # vendor: beckon, hand over goods, point at produce
				var wave := maxf(sin(t * 1.6), 0.0)
				_offset("RightArm", Vector3(0.85 + wave * 0.45, 0.0, -0.20))
				_offset("RightForeArm", Vector3(0.35 + sin(t * 4.4) * 0.22 * wave, 0.0, 0.0))
				_offset("LeftArm", Vector3(0.55 + g2 * 0.18, 0.0, 0.30))
				_offset("LeftForeArm", Vector3(0.65, 0.0, 0.0))
				_offset("Head", Vector3(sin(t * 1.8) * 0.06, sin(t * 0.55) * 0.30, 0.0))
				_offset("Spine", Vector3(0.09, sin(t * 0.9) * 0.05, 0.0))
			7: # customer: lean over counter, point, nod, bag in other hand
				_offset("Spine", Vector3(0.16, 0.0, 0.0))
				_offset("RightArm", Vector3(0.95 + g * 0.20, 0.0, -0.10))
				_offset("RightForeArm", Vector3(0.25, 0.0, 0.0))
				_offset("LeftArm", Vector3(0.15, 0.0, 0.18))
				_offset("LeftForeArm", Vector3(0.30, 0.0, 0.0))
				_offset("Head", Vector3(0.22 + sin(t * 2.6) * 0.06, sin(t * 0.8) * 0.20, 0.0))
			8, 9: # waiting crossing / bus: look both ways, foot tap, watch check
				var look2 := sin(t * 0.85)
				_offset("Head", Vector3(0.02, clampf(look2, -0.85, 0.85), 0.0))
				_offset("Spine", Vector3(0.0, clampf(look2, -0.85, 0.85) * 0.22, 0.0))
				_offset("RightFoot", Vector3(maxf(sin(t * 5.6), 0.0) * 0.22, 0.0, 0.0))
				if behavior == 9 and ped_id % 2 == 0:
					_offset("Head", Vector3(0.38, 0.0, 0.0))
					_offset("RightArm", Vector3(0.55, 0.0, -0.18))
					_offset("RightForeArm", Vector3(1.18, 0.0, 0.0))
				elif fmod(t * 0.23 + float(ped_id), 1.0) > 0.82: # check watch
					_offset("Head", Vector3(0.34, -0.18, 0.0))
					_offset("LeftArm", Vector3(0.62, 0.0, 0.12))
					_offset("LeftForeArm", Vector3(1.30, 0.0, 0.0))
			15: # greet: wave + slight bow + smile nod
				_offset("RightArm", Vector3(2.45, 0.0, -0.35))
				_offset("RightForeArm", Vector3(sin(t * 9.0) * 0.42, 0.0, 0.0))
				_offset("LeftArm", Vector3(0.20, 0.0, 0.22))
				_offset("Head", Vector3(sin(t * 3.2) * 0.08, 0.0, sin(t * 3.2) * 0.05))
				_offset("Spine", Vector3(0.10, 0.0, 0.0))
			16: # filming with phone, both hands up, slight tracking sway
				_offset("RightArm", Vector3(1.30, 0.0, -0.28))
				_offset("RightForeArm", Vector3(0.42, 0.0, 0.0))
				_offset("LeftArm", Vector3(1.28, 0.0, 0.30))
				_offset("LeftForeArm", Vector3(0.45, 0.0, 0.0))
				_offset("Head", Vector3(-0.04, sin(t * 0.9) * 0.10, 0.0))
				_offset("Spine", Vector3(-0.04, sin(t * 0.9) * 0.05, 0.0))
			17: # hands up (aimed at): palms out, tremble, lean back
				var tr := sin(t * 13.0) * 0.03
				_offset("LeftArm", Vector3(2.85 + tr, 0.0, 0.42))
				_offset("RightArm", Vector3(2.85 - tr, 0.0, -0.42))
				_offset("LeftForeArm", Vector3(0.18, 0.0, 0.0))
				_offset("RightForeArm", Vector3(0.18, 0.0, 0.0))
				_offset("Spine", Vector3(-0.13, 0.0, 0.0))
				_offset("Head", Vector3(-0.16, sin(t * 2.4) * 0.10, 0.0))
				_offset("LeftShoulder", Vector3(0.0, 0.0, 0.22))
				_offset("RightShoulder", Vector3(0.0, 0.0, -0.22))
			18, 21: # watching a fight / cheering: hands on hips or clapping
				if behavior == 21 or sociability > 0.62:
					var clap := absf(sin(t * 6.5)) * 0.5
					_offset("LeftArm", Vector3(0.95, 0.0, 0.42 - clap * 0.55))
					_offset("RightArm", Vector3(0.95, 0.0, -0.42 + clap * 0.55))
					_offset("LeftForeArm", Vector3(0.55, 0.0, 0.0))
					_offset("RightForeArm", Vector3(0.55, 0.0, 0.0))
					_offset("Hips", Vector3(0.0, 0.0, sin(t * 6.5) * 0.03))
				else:
					_offset("LeftArm", Vector3(0.18, 0.0, 0.72))
					_offset("RightArm", Vector3(0.18, 0.0, -0.72))
					_offset("LeftForeArm", Vector3(1.15, 0.0, 0.0))
					_offset("RightForeArm", Vector3(1.15, 0.0, 0.0))
				_offset("Head", Vector3(sin(t * 3.4) * 0.05, sin(t * 1.7) * 0.22, 0.0))
				_offset("Spine", Vector3(0.08, sin(t * 1.7) * 0.06, 0.0))
			19: # startle (honk / near miss): flinch crouch, arms half-up
				var fl := clampf(_state_timer / 0.9, 0.0, 1.0)
				_offset("Spine", Vector3(0.30 * fl, 0.0, 0.0))
				_offset("Head", Vector3(-0.28 * fl, 0.35 * fl, 0.0))
				_offset("LeftArm", Vector3(1.15 * fl, 0.0, 0.55 * fl))
				_offset("RightArm", Vector3(1.15 * fl, 0.0, -0.55 * fl))
				_offset("LeftUpLeg", Vector3(0.35 * fl, 0.0, 0.0))
				_offset("RightUpLeg", Vector3(0.28 * fl, 0.0, 0.0))
				_offset("LeftLeg", Vector3(-0.42 * fl, 0.0, 0.0))
				_offset("RightLeg", Vector3(-0.36 * fl, 0.0, 0.0))
			22: # calling police: phone to ear, point at the scene
				_offset("RightArm", Vector3(0.30, 0.0, -0.55))
				_offset("RightForeArm", Vector3(2.05, 0.0, 0.0))
				_offset("LeftArm", Vector3(1.15 + sin(t * 3.1) * 0.10, 0.0, 0.18))
				_offset("LeftForeArm", Vector3(0.10, 0.0, 0.0))
				_offset("Head", Vector3(0.06, sin(t * 2.2) * 0.14, 0.10))
				_offset("Spine", Vector3(0.08, sin(t * 1.4) * 0.05, 0.0))
			23: # helping a victim: crouch/kneel, reach out a hand
				_offset("LeftUpLeg", Vector3(0.85, 0.0, 0.10))
				_offset("RightUpLeg", Vector3(1.25, 0.0, -0.08))
				_offset("LeftLeg", Vector3(-0.95, 0.0, 0.0))
				_offset("RightLeg", Vector3(-1.45, 0.0, 0.0))
				_offset("Spine", Vector3(0.42, 0.0, 0.0))
				_offset("RightArm", Vector3(0.95 + sin(t * 1.8) * 0.08, 0.0, -0.15))
				_offset("RightForeArm", Vector3(0.30, 0.0, 0.0))
				_offset("LeftArm", Vector3(0.45, 0.0, 0.35))
				_offset("Head", Vector3(0.34, sin(t * 1.1) * 0.12, 0.0))
			24: # trade: hand over goods, nod, pocket the cash
				_offset("RightArm", Vector3(1.05 + sin(t * 2.6) * 0.07, 0.0, -0.12))
				_offset("RightForeArm", Vector3(0.22, 0.0, 0.0))
				_offset("LeftArm", Vector3(0.55, 0.0, 0.30))
				_offset("LeftForeArm", Vector3(0.95, 0.0, 0.0))
				_offset("Head", Vector3(0.16 + sin(t * 3.0) * 0.06, 0.0, 0.0))
				_offset("Spine", Vector3(0.10, 0.0, 0.0))
			25: # knocked: flail while falling, then lie still
				var fl2 := clampf(1.0 - knock_t / 0.8, 0.0, 1.0)
				_offset("LeftArm", Vector3(2.4 * fl2, 0.0, 0.8 * fl2))
				_offset("RightArm", Vector3(2.2 * fl2, 0.0, -0.9 * fl2))
				_offset("LeftUpLeg", Vector3(0.5 * fl2, 0.0, 0.15 * fl2))
				_offset("RightUpLeg", Vector3(-0.3 * fl2, 0.0, -0.1 * fl2))
				_offset("Head", Vector3(-0.3 * fl2, 0.3 * fl2, 0.0))
			26: # duck/cover crouch: knees bent, torso down, arms guard head
				var dk := duck_k
				_offset("LeftUpLeg", Vector3(0.95 * dk, 0.0, 0.10))
				_offset("RightUpLeg", Vector3(0.80 * dk, 0.0, -0.10))
				_offset("LeftLeg", Vector3(-1.05 * dk, 0.0, 0.0))
				_offset("RightLeg", Vector3(-0.92 * dk, 0.0, 0.0))
				_offset("Spine", Vector3(0.52 * dk, sin(t * 1.4) * 0.05, 0.0))
				_offset("Head", Vector3(-0.30 * dk, sin(t * 2.0) * 0.28, 0.0))
				_offset("LeftArm", Vector3(2.15 * dk, 0.0, 0.55 * dk))
				_offset("RightArm", Vector3(2.15 * dk, 0.0, -0.55 * dk))
				_offset("LeftForeArm", Vector3(1.15 * dk, 0.0, 0.0))
				_offset("RightForeArm", Vector3(1.15 * dk, 0.0, 0.0))
			27: # bumped: recoil, palms-out "hey!", head shake, point
				var rc := clampf(_state_timer / 1.35, 0.0, 1.0)
				_offset("Spine", Vector3(-0.16 * rc + 0.08, sin(t * 3.0) * 0.06, 0.0))
				_offset("Head", Vector3(-0.12, sin(t * 6.0) * 0.18 * rc, 0.0))
				_offset("LeftArm", Vector3(1.05, 0.0, 0.45))
				_offset("RightArm", Vector3(1.25 + sin(t * 5.0) * 0.12, 0.0, -0.30))
				_offset("LeftForeArm", Vector3(0.35, 0.0, 0.0))
				_offset("RightForeArm", Vector3(0.15, 0.0, 0.0))
			29: # near-miss step-back: flinch + stare, hands raised
				var sb2 := clampf(_state_timer / 1.15, 0.0, 1.0)
				_offset("Spine", Vector3(-0.14 * sb2, 0.0, 0.0))
				_offset("Head", Vector3(-0.18 * sb2, 0.0, 0.0))
				_offset("LeftArm", Vector3(1.35 * sb2, 0.0, 0.55 * sb2))
				_offset("RightArm", Vector3(1.35 * sb2, 0.0, -0.55 * sb2))
			28: # stretch: slow arms overhead, arch, side bend, yawn nod
				var env := 0.5 + 0.5 * sin(t * 0.9)
				_offset("LeftArm", Vector3(2.95 * env, 0.0, 0.35 * env))
				_offset("RightArm", Vector3(2.95 * env, 0.0, -0.35 * env))
				_offset("LeftForeArm", Vector3(0.25 * env, 0.0, 0.0))
				_offset("RightForeArm", Vector3(0.25 * env, 0.0, 0.0))
				_offset("Spine", Vector3(-0.20 * env, 0.0, sin(t * 0.45) * 0.14 * env))
				_offset("Head", Vector3(-0.32 * env, sin(t * 0.45) * 0.20, 0.0))
				_offset("LeftShoulder", Vector3(0.0, 0.0, 0.30 * env))
				_offset("RightShoulder", Vector3(0.0, 0.0, -0.30 * env))
			_: # bag/jog/couple standing fallback = chat-lite idle
				_apply_idle_overlay(t)

	func _apply_idle_overlay(t: float) -> void:
		# Idle variety by ped_id: look-around / phone / chat gestures /
		# weight-shift / hands-clasped. Social pairs (state 4) always
		# gesture-chat. Pose only — no prop meshes (residency budget).
		var kind := idle_kind # per-spawn, not fixed per pool slot
		if state == 4:
			kind = 2
		var shift := sin(t * 0.55) + sin(t * 0.21 + 1.3) * 0.5
		_offset("Hips", Vector3(0.0, shift * 0.02, shift * 0.018))
		_offset("Spine", Vector3(sin(t * 1.9) * 0.02, shift * 0.025, -shift * 0.012))
		match kind:
			0: # look around, occasional glance up the street
				var look := sin(t * 0.33) * 0.6 + sin(t * 0.83 + 2.0) * 0.3
				_offset("Head", Vector3(sin(t * 0.47) * 0.06, clampf(look, -0.7, 0.7), 0.0))
			1: # phone: head down, one hand up holding it, thumb taps
				_offset("Head", Vector3(0.42 + sin(t * 0.9) * 0.03, sin(t * 0.4) * 0.08, 0.0))
				_offset("RightArm", Vector3(0.55, 0.0, -0.18))
				_offset("RightForeArm", Vector3(1.18 + sin(t * 7.0) * 0.04, 0.0, 0.0))
				_offset("LeftArm", Vector3(0.08, 0.0, 0.10))
				_offset("Spine", Vector3(0.10, 0.0, 0.0))
			2: # chat: alternating hand gestures, nods, weight shifts
				var g := sin(t * 2.3)
				var g2 := sin(t * 1.7 + 1.9)
				_offset("RightArm", Vector3(0.35 + g * 0.22, 0.0, -0.25))
				_offset("RightForeArm", Vector3(0.85 + g2 * 0.30, 0.0, 0.0))
				_offset("LeftArm", Vector3(0.30 + g2 * 0.20, 0.0, 0.25))
				_offset("LeftForeArm", Vector3(0.80 + g * 0.28, 0.0, 0.0))
				_offset("Head", Vector3(sin(t * 2.9) * 0.07, sin(t * 0.61) * 0.16, sin(t * 1.3) * 0.04))
				_offset("Spine", Vector3(0.05, sin(t * 0.9) * 0.05, 0.0))
			3: # waiting: look both ways (crossing check), foot tap sway
				var look2 := sin(t * 0.85)
				_offset("Head", Vector3(0.02, clampf(look2, -0.85, 0.85), 0.0))
				_offset("Spine", Vector3(0.0, clampf(look2, -0.85, 0.85) * 0.22, 0.0))
			5: # stretch + look around (occasional, slow envelope)
				var env2 := pow(0.5 + 0.5 * sin(t * 0.55), 2.0)
				_offset("LeftArm", Vector3(2.9 * env2, 0.0, 0.30 * env2))
				_offset("RightArm", Vector3(2.9 * env2, 0.0, -0.30 * env2))
				_offset("Spine", Vector3(-0.18 * env2, 0.0, sin(t * 0.3) * 0.10 * env2))
				_offset("Head", Vector3(-0.28 * env2, sin(t * 0.4) * 0.35, 0.0))
			4: # hands clasped in front, calm breathing, slow scan
				_offset("LeftArm", Vector3(0.42, 0.0, -0.38))
				_offset("RightArm", Vector3(0.42, 0.0, 0.38))
				_offset("LeftForeArm", Vector3(0.95, 0.0, 0.0))
				_offset("RightForeArm", Vector3(0.95, 0.0, 0.0))
				_offset("Head", Vector3(0.10, sin(t * 0.29) * 0.38, 0.0))

	func _update_props() -> void:
		var show_phone := (prop_allowed or behavior == 22) and (behavior in [2, 3, 16, 20, 22]
				or (behavior in [5, 9] and ped_id % 2 == 0)
				or (behavior == 0 and idle_kind == 1 and state in [0, 2, 4]))
		if _phone_prop:
			_phone_prop.visible = show_phone and state != 6
			if _phone_prop.visible:
				match behavior:
					3, 22: # at the ear
						_phone_prop.position = Vector3(0.24, 1.60, -0.06)
						_phone_prop.rotation = Vector3(0.15, 0.0, -0.12)
					16: # filming, held up in front
						_phone_prop.position = Vector3(0.10, 1.48, -0.44)
						_phone_prop.rotation = Vector3(-0.25, 0.0, 1.35)
					_: # scrolling / reading
						_phone_prop.position = Vector3(0.16, 1.14 - 0.30 * sit_blend, -0.34)
						_phone_prop.rotation = Vector3(-0.55, 0.0, 0.0)
		if _bag_prop:
			_bag_prop.visible = prop_allowed and behavior in [7, 11] and state != 6 and state != 10
			if _bag_prop.visible:
				var swing := sin(float(Time.get_ticks_msec()) * 0.004 + _phase) * 0.06 * clampf(_cur_speed, 0.0, 1.0)
				_bag_prop.position = Vector3(0.44, 0.60, swing)
				_bag_prop.rotation = Vector3(swing * 1.6, 0.0, 0.06)

	## Exact replica of CityCellBuilder._p5_hash01 so anchor existence
	## matches the built dressing (bus stop / stall / newsstand / rack).
	static func _cell_hash(gx: int, gz: int, i: int, salt: int) -> float:
		var h := gx * 374761393 + gz * 668265263 + i * 1442695041 + salt * 2246822519
		h = (h ^ (h >> 13)) * 1274126177
		h = h ^ (h >> 16)
		var r := h % 100003
		if r < 0:
			r += 100003
		return float(r) / 100003.0

	## Pick a Phase 2-4 activity anchor near the ped and walk to it.
	## Returns true if an anchor behavior was started (state 7).
	func try_anchor_behavior(grid: CityGridData, rng: RandomNumberGenerator) -> bool:
		if on_district_ground or grid == null:
			return false
		if rng.randf() > 0.72 * behavior_rate:
			return false
		var coords := grid.world_to_cell(global_position)
		var cell := grid.get_cell(coords.x, coords.y)
		if cell == null or not PedestrianNavigation.is_walkable_cell(cell):
			return false
		var urban := cell.district == CityGridData.District.DOWNTOWN or cell.district == CityGridData.District.FINANCIAL
		var centre := grid.cell_to_world_center(cell.gx, cell.gz)
		var dens := CityCellBuilder.dressing_density
		var cands: Array = [] # [weight, behavior, pos, yaw, dur]
		for i in range(4):
			var sx := -1.0 if i % 2 == 0 else 1.0
			var sz := -1.0 if i < 2 else 1.0
			if urban and _cell_hash(cell.gx, cell.gz, i, 744) < 0.34 * dens:
				var bp := centre + Vector3(sx * 11.6, 0.24, sz * 43.5 + sx * 0.55 + rng.randf_range(-0.6, 0.6))
				cands.append([1.5 if day_phase == 2 else 1.0, 5, bp, sx * PI * 0.5, rng.randf_range(8.0, 15.0)])
				var wp := centre + Vector3(sx * 11.4, 0.24, sz * 43.5 - 2.4)
				cands.append([1.4 if day_phase == 0 else 0.8, 9, wp, sx * PI * 0.5, rng.randf_range(5.0, 10.0)])
			if _cell_hash(cell.gx, cell.gz, i, 745) < 0.30 * dens:
				var mp := centre + Vector3(sx * 19.6, 0.24, sz * 19.6)
				var vend := rng.randf() < (0.42 if day_phase == 0 else 0.30)
				if vend:
					cands.append([1.3, 6, mp + Vector3(rng.randf_range(-0.7, 0.7), 0.0, sz * 0.45),
						0.0 if sz > 0.0 else PI, rng.randf_range(10.0, 18.0)])
				else:
					cands.append([1.2, 7, mp + Vector3(rng.randf_range(-0.9, 0.9), 0.0, -sz * 2.1),
						PI if sz > 0.0 else 0.0, rng.randf_range(5.0, 9.0)])
			if urban and _cell_hash(cell.gx, cell.gz, i, 742) < 0.38 * dens:
				var np := centre + Vector3(sx * 13.4, 0.24, sz * 33.5 - sz * 1.45)
				cands.append([0.9, 20, np, PI if sz > 0.0 else 0.0, rng.randf_range(4.0, 8.0)])
			if urban:
				var cp := centre + Vector3(sx * 10.4, 0.24, sz * 10.4)
				cands.append([0.7, 8, cp, atan2(sx, sz), rng.randf_range(3.5, 7.0)])
				var win := centre + Vector3(sx * 13.9, 0.24, sz * rng.randf_range(20.0, 30.0))
				cands.append([1.1 if day_phase == 2 else 0.7, 4, win, -sx * PI * 0.5, rng.randf_range(4.0, 8.0)])
		# Phase 5 WS-B routine bias: shoppers seek stalls/windows,
		# commuters bus/crossing, tourists benches/windows, workers
		# newsstand/stalls, joggers rarely anchor at all.
		if routine_role == 2 and rng.randf() < 0.75:
			return false
		for c in cands:
			var beh := int(c[1])
			var bias := 1.0
			match routine_role:
				0: bias = 1.9 if beh in [8, 9] else (0.55 if beh in [5, 6] else 1.0)
				1: bias = 2.0 if beh in [6, 7, 4] else 0.8
				3: bias = 2.4 if beh == 6 else (1.4 if beh == 20 else 0.7)
				4: bias = 2.0 if beh in [5, 4] else (1.3 if beh == 9 else 0.8)
				5: bias = 1.8 if beh in [20, 6, 9] else 0.85
			c[0] = float(c[0]) * bias
		# Nearest-weighted choice within a short stroll.
		var best: Array = []
		var best_score := 1.0e9
		for c in cands:
			var d := global_position.distance_to(c[2])
			if d > 46.0:
				continue
			var score := d / float(c[0]) + rng.randf() * 9.0
			if score < best_score:
				best_score = score
				best = c
		if best.is_empty():
			return false
		behavior = int(best[1])
		anchor_pos = best[2]
		anchor_yaw = float(best[3])
		behavior_timer = float(best[4])
		target_pos = anchor_pos
		_is_crossing = false
		state = 7
		_state_timer = 26.0 # walk-to-anchor timeout
		return true

	## Walking-variant roll on (re)joining the flow: jog / bag / phone-talk.
	## Bag-carry walk clip while behavior 11, seeded gait otherwise.
	func _apply_carry_variety(carry: bool) -> void:
		if anim_graph == null:
			return
		if carry:
			_Bodies.apply_variety(anim_graph, _variety_seed, gender, "carry")
		else:
			_Bodies.apply_variety(anim_graph, _variety_seed, gender)

	func roll_walk_variant(rng: RandomNumberGenerator) -> void:
		if partner != null and is_instance_valid(partner):
			behavior = 12
			return
		_apply_carry_variety(false)
		# Phase 5 WS-B routine gaits: joggers jog, shoppers carry bags,
		# commuters phone-talk, tourists stroll slowly.
		var role_roll := rng.randf()
		if routine_role == 2 and role_roll < 0.85:
			behavior = 10
			walk_speed = rng.randf_range(2.5, 2.95) * tempo
			return
		if routine_role == 1 and role_roll < 0.55:
			behavior = 11
			_apply_carry_variety(true)
			walk_speed = rng.randf_range(1.15, 1.45) * tempo * _variety_mul
			return
		if routine_role == 0 and role_roll < 0.45:
			behavior = 3
			walk_speed = rng.randf_range(1.35, 1.65) * tempo * _variety_mul
			return
		if routine_role == 4 and role_roll < 0.6:
			behavior = 0
			walk_speed = rng.randf_range(1.0, 1.3) * tempo * _variety_mul
			return
		var r := rng.randf()
		var jog_p := 0.13 if day_phase == 0 else 0.07
		if r < jog_p:
			behavior = 10
			walk_speed = rng.randf_range(2.45, 2.85) * tempo
		elif r < jog_p + 0.20:
			behavior = 11
			_apply_carry_variety(true)
			walk_speed = rng.randf_range(1.15, 1.45) * tempo * _variety_mul
		elif r < jog_p + 0.32:
			behavior = 3
			walk_speed = rng.randf_range(1.20, 1.50) * tempo * _variety_mul
		else:
			behavior = 0
			walk_speed = rng.randf_range(1.22, 1.68) * tempo * _variety_mul

	func step_ai(slice_dt: float, grid: CityGridData, rng: RandomNumberGenerator, vehicles: Array, bike_pos: Vector3) -> void:
		if not is_active:
			return
		# 1. Vehicle check. Item 7: a FAST vehicle bearing down on the
		# ped (traffic or, via manager, the player) triggers a panic
		# scatter — arms up, sprint perpendicular out of the path —
		# instead of the old polite 2.4 m sidestep at any speed.
		for v in vehicles:
			if not is_instance_valid(v):
				continue
			var vnode := v as Node3D
			var d2 := vnode.global_position.distance_squared_to(global_position)
			if d2 > 324.0:
				continue
			var v_speed := absf(v.current_speed)
			var vfwd := -vnode.global_transform.basis.z
			vfwd.y = 0.0
			var to_ped := global_position - vnode.global_position
			to_ped.y = 0.0
			# Program 9 WS1 (people flee on sight): panic used to fire
			# for ANY car over 5.5 m/s heading generally toward a ped
			# within 9-18 m, so normal traffic passing on the road
			# scattered everyone on the sidewalk (measured 4-5 of 12
			# peds panicking at spawn with the hero standing still).
			# Real danger only: the ped is actually IN the vehicle's
			# path (lateral offset < 2.1 m), it is closing fast, and
			# impact is under ~1.3 s away.
			var fwd_n := vfwd.normalized() if vfwd.length_squared() > 0.01 else Vector3.ZERO
			var along := fwd_n.dot(to_ped)
			var lateral := (to_ped - fwd_n * along).length()
			var in_path := along > 0.5 and lateral < 2.1
			var approaching := v_speed > 8.0 and in_path \
					and along < clampf(v_speed * 1.3, 8.0, 20.0)
			# Phase 5 WS-B vehicle-ped contact: a traffic vehicle
				# that actually reaches the ped knocks them down
			# (ragdoll-lite) instead of passing through.
			if d2 < 2.9 and v_speed > 3.0 and state != 10:
				knock_down(vfwd, v_speed * 0.55)
				return
			if approaching:
				if state != 6:
					trigger_panic(vnode.global_position, vfwd)
				return
			# WS-B near-miss: fast vehicle sweeping past within ~2.6 m
			# (not in-path enough to panic) -> step back + stare.
			if v_speed > 7.0 and along > -1.0 and along < 6.0 \
					and lateral > 1.1 and lateral < 2.7 and state in [0, 1, 4, 8]:
				if react_step_back(vnode.global_position):
					return
			if d2 < 23.04 and (in_path or d2 < 6.25): # in-path or point-blank: sidestep
				if state != 3 and state != 6:
					state = 3
					_state_timer = 1.1
					if v_speed > 3.0 and _panic_age > 2.0:
						_panic_age = 0.4 # startled flinch, arms half-up
					var away := global_position - vnode.global_position
					away.y = 0.0
					away = away.normalized() if away.length_squared() > 0.01 else -move_dir
					var evade_pt := global_position + away * 2.4
					evade_pt.y = PedestrianNavigation.SIDEWALK_Y
					if PedestrianNavigation.is_safe_sidewalk_point(evade_pt, grid):
						target_pos = evade_pt
				return
		if state == 7:
			# Walking to an activity anchor; arrive -> perform (state 8).
			_state_timer -= slice_dt
			var ad2 := Vector2(anchor_pos.x - global_position.x, anchor_pos.z - global_position.z).length_squared()
			if ad2 < 0.30:
				state = 8
				_state_timer = behavior_timer
				_play("Idle")
			elif _state_timer <= 0.0:
				behavior = 0
				state = 1
				var nxt7 := PedestrianNavigation.pick_next_waypoint(global_position, move_dir, grid, rng, vehicles, bike_pos)
				if not nxt7.is_empty():
					target_pos = nxt7["pos"]
					_is_crossing = nxt7["is_crossing"]
			return
		if state == 2 and _is_crossing and behavior == 8:
			_state_timer -= slice_dt
			if _state_timer <= 0.0:
				if crossing_danger(vehicles, bike_pos):
					_state_timer = 0.9
					crossing_waits += 1
				else:
					behavior = 0
					state = 5 # cross briskly once traffic yields/clears
			return
		if state == 0 or state == 2 or state == 3 or state == 4 or state == 6 or state == 8 or state == 9:
			_state_timer -= slice_dt
			if _state_timer <= 0.0 and state == 6 and cover_duck:
				cover_duck = false
				react_duck(_threat_pos, rng.randf_range(1.6, 2.6))
				return
			if _state_timer <= 0.0:
				if state == 8 or state == 9 or state == 4:
					# Finished an activity/reaction/chat: rejoin the flow
					# with a fresh walking variant (jog/bag/phone/couple).
					if state == 4:
						partner = null
					roll_walk_variant(rng)
				elif state == 3 and behavior in [4, 5, 6, 7, 8, 9, 20]:
					behavior = 0
				state = 5 if (_is_crossing or rng.randf() < 0.12) else 1
				if behavior == 10:
					state = 1
				var nxt := PedestrianNavigation.pick_next_waypoint(global_position, move_dir, grid, rng, vehicles, bike_pos)
				if not nxt.is_empty():
					target_pos = nxt["pos"]
					_is_crossing = nxt["is_crossing"]
					if _is_crossing and crossing_danger(vehicles, bike_pos):
						behavior = 8
						state = 2
						_state_timer = rng.randf_range(1.0, 1.8)
						anchor_yaw = rotation.y
						crossing_waits += 1
				elif on_district_ground and _in_district():
					# Round-10 Fix 4: no grid waypoints exist in the coastal
					# district — keep strolling its own segments instead of
					# idling forever.
					target_pos = _district_next_target(rng)
					state = 1
			return
		var flat_d2 := Vector2(target_pos.x - global_position.x, target_pos.z - global_position.z).length_squared()
		if flat_d2 <= 0.35:
			if not _is_crossing and behavior != 10 and rng.randf() < 0.46:
				# P6-10: most pauses become a purposeful activity at a
				# Phase 2-4 anchor (sit/vendor/customer/window/wait...).
				if try_anchor_behavior(grid, rng):
					return
				if rng.randf() < 0.62:
					behavior = 1 if rng.randf() < 0.50 else (2 if rng.randf() < 0.42 else (28 if rng.randf() < 0.30 else 4))
					state = 4 if behavior == 1 else 8
					anchor_yaw = rotation.y + rng.randf_range(-0.7, 0.7)
					_state_timer = rng.randf_range(3.0, 7.0)
					behavior_timer = _state_timer
					return
			var nxt := PedestrianNavigation.pick_next_waypoint(global_position, move_dir, grid, rng, vehicles, bike_pos)
			if not nxt.is_empty():
				target_pos = nxt["pos"]
				_is_crossing = nxt["is_crossing"]
				state = 5 if _is_crossing else 1
				if _is_crossing and crossing_danger(vehicles, bike_pos):
					behavior = 8
					state = 2
					_state_timer = rng.randf_range(1.0, 1.8)
					anchor_yaw = rotation.y
					crossing_waits += 1
			elif on_district_ground and _in_district():
				# Round-10 Fix 4: district segment stroll (see above).
				target_pos = _district_next_target(rng)
				state = 1

	## Phase 5 WS-B crossing check: is a vehicle bearing down on the
	## crosswalk corridor? Peds wait at the curb (look both ways)
	## instead of stepping in front of traffic; traffic yielding to
	## a waiting/crossing ped lives in TrafficVehicleV4.
	func crossing_danger(vehicles: Array, bike_pos: Vector3) -> bool:
		var mid := (global_position + target_pos) * 0.5
		for v in vehicles:
			if not is_instance_valid(v):
				continue
			var vnode := v as Node3D
			var d2 := vnode.global_position.distance_squared_to(mid)
			if d2 > 484.0:
				continue
			var v_speed := absf(v.current_speed)
			if v_speed < 2.0:
				continue # stopped/yielding traffic is safe to cross
			var vfwd := -vnode.global_transform.basis.z
			vfwd.y = 0.0
			if vfwd.length_squared() < 0.01:
				continue
			vfwd = vfwd.normalized()
			var to_mid := mid - vnode.global_position
			to_mid.y = 0.0
			var along := vfwd.dot(to_mid)
			var lateral := (to_mid - vfwd * along).length()
			if along > 0.0 and lateral < 3.4 and along < clampf(v_speed * 2.2, 10.0, 30.0):
				return true
		return false

	## WS-B behavior -> real clip on the graph action layer.
	func _update_graph_action() -> void:
		if anim_graph == null or not anim_graph.is_active_graph():
			return
		if behavior == 19 and _prev_behavior != 19:
			anim_graph.oneshot_full("wsb/Hit_Head", 1.4) # startle flinch
		_prev_behavior = behavior
		match behavior:
			1, 13, 14, 6, 7: # chat / laugh / argue / vendor / customer
				# WS-B turn-taking + WS-D gestures: talker alternates
				# talking loop with Gesture_Yes/No by time bucket,
				# listener fold-arms/neutral at low weight.
				var talking_now := behavior != 1 or partner == null \
						or _Life.chat_talker(float(Time.get_ticks_msec()) * 0.001, ped_id)
				if talking_now:
					var bucket := int(Time.get_ticks_msec() / 5600) + ped_id
					var gclip := "wsb/Idle_Talking_Loop"
					if bucket % 3 == 1:
						gclip = "wsd/Gesture_Yes"
					elif bucket % 3 == 2:
						gclip = "wsd/Gesture_No"
					anim_graph.set_action_loop(gclip, 0.92, 1.0)
				else:
					anim_graph.set_action_loop(
							"wsd/Idle_FoldArms_Loop" if ped_id % 2 == 0
							else "wsd/Idle_Neutral_Loop", 0.55, 1.0)
			2, 3: # phone scroll / phone talk (standing)
				anim_graph.set_action_loop("wsd/Idle_TalkingPhone_Loop", 0.92, 1.0)
			27: # bumped: annoyed gesture after the stumble flinch
				anim_graph.set_action_loop("wsd/Gesture_No", 0.70, 1.15)
			5: # sit (talking variant on even slots)
				anim_graph.set_action_loop(
						"wsb/Sitting_Talking_Loop" if ped_id % 2 == 0
						else "wsb/Sitting_Idle_Loop", sit_blend)
			15: # greet: mocap wave on half the slots, UAL wave else
				anim_graph.set_action_loop(
						"wsd/Wave_Mocap" if ped_id % 2 == 0 else "wsb/Wave", 0.92)
			21: # clap/cheer (dance loop reads as celebration)
				anim_graph.set_action_loop("wsb/Dance_Loop", 0.85)
			4, 18, 8, 9: # window-shop / watch / wait: WS-D idle variety
				anim_graph.set_action_loop(
						_Life.idle_variant(idle_kind, gender), 0.88, 1.0)
			_:
				anim_graph.set_action_loop("", 0.0)

	## WS-B animation LOD: near peds advance on physics callback;
	## far peds manual-advance every 3rd frame (time-sliced by slot).
	func update_anim_lod(dist2: float, delta: float, frame: int) -> void:
		if anim_graph == null or not anim_graph.is_active_graph():
			return
		if dist2 <= 1444.0: # 38 m
			anim_graph.set_manual_lod(false)
			_lod_accum = 0.0
		else:
			anim_graph.set_manual_lod(true)
			_lod_accum += delta
			if frame % 3 == ped_id % 3:
				anim_graph.advance_lod(_lod_accum)
				_lod_accum = 0.0

	func anim_oneshot_full(clip: String, time_scale: float = 1.0) -> void:
		if anim_graph and anim_graph.is_active_graph():
			anim_graph.oneshot_full(clip, time_scale)

	func graph_active() -> bool:
		return anim_graph != null and anim_graph.is_active_graph()

	func _play(anim_name: String) -> void:
		if anim_player == null:
			return
		if anim_graph and anim_graph.is_active_graph():
			_current_anim = anim_name
			if anim_name == "Idle":
				anim_graph.set_locomotion(Vector2.ZERO, _yaw_rate)
			return
		if anim_player.has_animation("Take 001") and not anim_player.has_animation("Walk"):
			if anim_name == "Idle":
				# P8-5: Nathan has no Idle clip. Pausing + the overlay's
				# reset_bone_poses() put him in T-pose. Instead seek to
				# the walk cycle's passing frame (legs together, arms
				# by his sides), snapshot that pose once, and let
				# apply_overlay restore it while idle.
				if _idle_snapshot.is_empty() and skeleton != null:
					anim_player.play("Take 001")
					anim_player.seek(anim_player.current_animation_length * 0.25, true)
					anim_player.advance(0.0)
					for bi in range(skeleton.get_bone_count()):
						_idle_snapshot.append([skeleton.get_bone_pose_rotation(bi),
							skeleton.get_bone_pose_position(bi)])
				if anim_player.is_playing():
					anim_player.pause()
				_current_anim = "Idle"
			else:
				anim_player.speed_scale = (walk_speed / 1.45) * (1.55 if anim_name == "Run" else 1.0)
				if not anim_player.is_playing() or _current_anim != anim_name:
					anim_player.play("Take 001", 0.16)
					_current_anim = anim_name
			return
		# Phase 6: stride tempo follows the agent's own walk speed, so the
		# crowd no longer marches in lockstep (same convention the Nathan
		# "Take 001" branch above already used).
		if anim_name == "Walk":
			anim_player.speed_scale = (walk_speed / 1.45) * tempo
		elif anim_name == "Run":
			anim_player.speed_scale = (walk_speed / 1.45) * 1.5 * tempo
		elif anim_name == "Idle":
			anim_player.speed_scale = 1.0
		if _current_anim == anim_name and anim_player.is_playing():
			return # P8-5: same-but-paused must replay (T-pose bug)
		if anim_player.has_animation(anim_name):
			anim_player.play(anim_name, 0.16)
			_current_anim = anim_name

	func _find_cls(n: Node, cls: String):
		if n.get_class() == cls:
			return n
		for ch in n.get_children():
			var r = _find_cls(ch, cls)
			if r != null:
				return r
		return null

var _no_vehicles: Array = []
var _prev_player_pos: Vector3 = Vector3.ZERO
var _player_vel: Vector3 = Vector3.ZERO
var _prev_ppos_for_hit: Vector3 = Vector3.ZERO

func _ready() -> void:
	# Item 7: overlays must land after AnimationPlayer (0) and before
	# GameplayDirector (50) so director reel/KO poses still win.
	process_priority = 40
	_rng.seed = 20261128
	_streamer = get_node_or_null(streamer_path)
	_bike = get_node_or_null(bike_path)
	_focus_anchor = get_node_or_null(NodePath("../PlayerFocusAnchor"))
	_traffic = get_node_or_null(traffic_path)
	_grid = _streamer.grid_data if (_streamer and "grid_data" in _streamer and _streamer.grid_data) else CityGridData.new()

	# VRAM round 3: model paths only — each agent loads/builds on first
	# activation (see defer_model), so unspawned agents cost nothing.
	# Phase 2 WS-C crowd: male + female variety, no Nathan. Pattern of
	# 10 (x3 = pool 30): 12 female (Emma bob/casual, Laura dress),
	# 12 CHR male, 3 gang-jacket male, 3 mission-shirt male. Adjacent
	# slots never share a body; outfit/skin/hair vary per slot on top.
	# READY-ANIM: gang/mission slots recast to downloaded Mixamo
	# Boss/Louise so street people play Mixamo Walking/Running/
	# Talking/Punch/Kick, not only retargeted variety gaits.
	const POOL_KINDS := ["chr_m02", "chr_c04", "emma", "chr_m02", "laura",
		"mix_boss", "chr_c04", "emma", "mix_louise", "laura"]

	# Phase 6: heights come from a dedicated rng so the shared spawn
	# stream (_rng) is bit-identical to the pre-Phase-6 sequence.
	var hs_rng := RandomNumberGenerator.new()
	hs_rng.seed = 987654321
	for i in range(MAX_REALISTIC_PEDS):
		var ped := RealisticPedAgent.new()
		ped.name = "RealisticPed_%d" % i
		ped.ped_id = i
		ped.height_scale = 0.94 + 0.11 * hs_rng.randf() # 0.94–1.05
		add_child(ped)
		var kind: String = POOL_KINDS[i % POOL_KINDS.size()]
		ped.defer_model(_Bodies.path_of(kind), optimize_textures, kind)
		ped.deactivate()
		_pool.items.append(ped)

	# Phase 5 WS-B: knockable street props + touch interaction panel.
	_props_node = _PropsScript.new()
	_props_node.name = "KnockableProps"
	add_child(_props_node)
	_props_node.call("setup", _focus_anchor, _traffic)
	_build_interact_ui()
	# Polish item 1: do not activate synchronously; _process_boot ramps
	# to the same initial count over the first frames.
	_boot_done = false
	_boot_fails = 0
	_prebuild_idx = 0

## Polish item 1: one initial spawn attempt per frame. Mirrors the old
## synchronous loop's stopping rule (it broke on the first failed
## attempt after reaching its count); a few consecutive failures also
## end boot so a sparse spawn area can never stall the loading screen.
func _process_boot() -> void:
	if _prebuild_idx < mini(_PREBUILD_CAP, _pool.items.size()):
		var ped = _pool.items[_prebuild_idx]
		_prebuild_idx += 1
		if ped.has_pending_model():
			ped.build_pending_model()
			ped.deactivate()
		return
	if get_active_count() >= mini(_BOOT_TARGET, active_ped_target):
		_boot_done = true
		return
	var ppos := _focus_anchor.global_position if is_instance_valid(_focus_anchor) else (_bike.global_position if is_instance_valid(_bike) else Vector3(-350, 0, -350))
	if _try_spawn_near(ppos):
		_boot_fails = 0
	else:
		_boot_fails += 1
		if _boot_fails >= 3:
			_boot_done = true

func startup_ready() -> bool:
	return _boot_done

func startup_progress() -> float:
	var pre := clampf(float(_prebuild_idx) / float(maxi(mini(_PREBUILD_CAP, _pool.items.size()), 1)), 0.0, 1.0)
	var act := clampf(float(get_active_count()) / float(maxi(mini(_BOOT_TARGET, active_ped_target), 1)), 0.0, 1.0)
	return pre * 0.7 + act * 0.3

## Synchronous completion (auto-test harnesses / Start pressed early).
func finish_startup_now() -> void:
	var guard := 0
	while not _boot_done and guard < 80:
		guard += 1
		_process_boot()
	_boot_done = true

func set_active_target(target_count: int) -> void:
	active_ped_target = clampi(target_count, 1, MAX_REALISTIC_PEDS)
	for i in range(_pool.items.size()):
		if i >= active_ped_target and _pool.items[i].is_active:
			_pool.items[i].deactivate()
	var ppos := _focus_anchor.global_position if is_instance_valid(_focus_anchor) else (_bike.global_position if is_instance_valid(_bike) else Vector3(-350, 0, -350))
	while get_active_count() < active_ped_target:
		if not _try_spawn_near(ppos):
			break

## Quality tier for living people (SettingsSystem). Low keeps near-player
## life but sheds aware count, bubbles and props first.
func set_living_quality(level: int) -> void:
	_living_level = clampi(level, 0, 2)
	match _living_level:
		0:
			_aware_cap = 6; _bubble_cap = 2; _prop_cap = 3
			RealisticPedAgent.behavior_rate = 0.45
		2:
			_aware_cap = 20; _bubble_cap = 6; _prop_cap = 12
			RealisticPedAgent.behavior_rate = 1.15
		_:
			_aware_cap = 14; _bubble_cap = 4; _prop_cap = 8
			RealisticPedAgent.behavior_rate = 1.0

func living_debug() -> Dictionary:
	var beh: Dictionary = {}
	var active := 0
	for ped in _pool.items:
		if ped.is_active:
			active += 1
			beh[ped.behavior] = int(beh.get(ped.behavior, 0)) + 1
	return {"active": active, "behaviors": beh, "stats": living_stats.duplicate(),
		"level": _living_level, "aware_cap": _aware_cap,
		"bubble_cap": _bubble_cap, "prop_cap": _prop_cap,
		"day_phase": RealisticPedAgent.day_phase}

## Pooled Arabic speech bubble (Label3D, billboard). Hard cap by tier;
## a ped must be near, off cooldown, and a slot must be free — chatter
## is seasoning, never spam.
func say(ped, text: String, dur: float = 2.6) -> bool:
	text = _Localization.t(str(_LINE_EN.get(text, text)), text) # P8-1
	if ped == null or not ped.is_active or ped.bubble_cd > 0.0:
		return false
	var slot: Dictionary = {}
	for b in _bubbles:
		if float(b["timer"]) <= 0.0:
			slot = b
			break
	if slot.is_empty():
		if _bubbles.size() >= _bubble_cap:
			return false
		var lbl := Label3D.new()
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = false
		lbl.font_size = 96
		lbl.pixel_size = 0.0028
		lbl.modulate = Color(1.0, 0.98, 0.92)
		lbl.outline_size = 16
		lbl.outline_modulate = Color(0.05, 0.05, 0.08, 0.85)
		lbl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(lbl)
		slot = {"label": lbl, "ped": null, "timer": 0.0}
		_bubbles.append(slot)
	slot["ped"] = ped
	slot["timer"] = dur
	var label: Label3D = slot["label"]
	label.text = text
	label.visible = true
	label.global_position = ped.global_position + Vector3(0, 2.15, 0)
	ped.bubble_cd = dur + _rng.randf_range(7.0, 16.0)
	living_stats["bubbles"] = int(living_stats["bubbles"]) + 1
	return true

func _update_bubbles(delta: float) -> void:
	for b in _bubbles:
		if float(b["timer"]) <= 0.0:
			continue
		b["timer"] = float(b["timer"]) - delta
		var ped = b["ped"]
		var label: Label3D = b["label"]
		if ped == null or not is_instance_valid(ped) or not ped.is_active or float(b["timer"]) <= 0.0:
			label.visible = false
			b["timer"] = 0.0
			b["ped"] = null
		else:
			label.global_position = ped.global_position + Vector3(0, 2.15 - 0.35 * ped.sit_blend, 0)

func _director_node() -> Node:
	if _director == null or not is_instance_valid(_director):
		_director = get_tree().get_first_node_in_group("gameplay_director")
	return _director

func _ped_director_mood(ped, states = null) -> int:
	if states == null:
		var d := _director_node()
		if d == null:
			return 0
		states = d.get("_ped_state")
		if states == null:
			return 0
	var st = states.get(ped.get_instance_id())
	return int(st.get("mood", 0)) if st != null else 0

## Throttled awareness scan (8 Hz, nearest _aware_cap peds within 30 m):
## head tracking, greetings, aim/hands-up, fight gather/film, gunfire,
## honk startle, wanted/police/gang wariness. Director-owned peds
## (talk/fight/KO/flee moods) are left to the director.
func _awareness_tick(player_pos: Vector3) -> void:
	var d := _director_node()
	# Day phase within permanent daytime (morning/midday/afternoon shifts).
	if _atmosphere == null or not is_instance_valid(_atmosphere):
		_atmosphere = get_node_or_null(NodePath("../CityWorldAtmosphere"))
	if _atmosphere != null and "time_of_day" in _atmosphere:
		var tod := float(_atmosphere.get("time_of_day"))
		RealisticPedAgent.day_phase = 0 if tod < 10.5 else (2 if tod > 14.0 else 1)
	var aiming := false
	var armed := false
	var wanted := 0
	var fighting := false
	var gunshot_fresh := false
	var threat_pos := player_pos
	var director_states = d.get("_ped_state") if d != null else null
	if d != null:
		var weapon := int(d.call("current_weapon"))
		aiming = bool(d.get("_aiming")) and weapon != 0 and weapon != 4 and bool(d.call("on_foot"))
		armed = weapon != 0 and weapon != 4
		wanted = int(d.call("wanted"))
		fighting = bool(d.call("ped_fighting_near", 20.0)) or \
				(d.get("melee") != null and bool(d.get("melee").call("is_active")))
		var gs_msec := int(d.get("last_gunshot_msec"))
		if gs_msec != _last_gunshot_seen and Time.get_ticks_msec() - gs_msec < 900:
			gunshot_fresh = true
			_last_gunshot_seen = gs_msec
			threat_pos = d.get("last_gunshot_pos")
			# Phase 5 WS-B: witnesses call police / help / film.
			notify_crime(threat_pos, "gunfire")
	# Honk: any traffic vehicle (incl. player's) sounding its horn.
	var honk_pos := Vector3.INF
	if is_instance_valid(_traffic) and "_pool" in _traffic:
		for v in _traffic._pool:
			if is_instance_valid(v) and "horn_active_timer" in v and float(v.get("horn_active_timer")) > 0.18:
				honk_pos = v.global_position
				break
	# Police/gang attack presence near the player.
	var police_near := false
	var gang_near := false
	if d != null and d.get("crime") != null:
		for npc in d.get("crime").get("_npcs"):
			if not is_instance_valid(npc) or int(npc.get("ai_state")) != 2:
				continue
			if (npc as Node3D).global_position.distance_squared_to(player_pos) > 900.0:
				continue
			if int(npc.get("faction")) == 3:
				police_near = true
			else:
				gang_near = true
	# Nearest-first aware set + prop budget.
	var near: Array = []
	for ped in _pool.items:
		if not ped.is_active:
			continue
		var d2: float = ped.global_position.distance_squared_to(player_pos)
		if d2 < 1600.0:
			near.append([d2, ped])
	near.sort_custom(func(a, b): return a[0] < b[0])
	var props_left := _prop_cap
	for idx in range(near.size()):
		var ped = near[idx][1]
		ped.prop_allowed = props_left > 0
		if props_left > 0:
			props_left -= 1
		if idx >= _aware_cap:
			ped.look_want = 0.0
			continue
		var dist := sqrt(float(near[idx][0]))
		if _ped_director_mood(ped, director_states) != 0 or ped.state == 6:
			continue
		# Head tracking: near peds notice the player, more if armed/wanted.
		var notice := 0.0
		if dist < 7.0:
			notice = 0.85
		elif dist < 13.0:
			notice = 0.5
		elif dist < 20.0 and (armed or wanted > 0):
			notice = 0.45
		# WS-B natural glances: when the player is not the focus,
		# peds glance at nearby people / passing vehicles for a
		# couple of seconds (head limits in _apply_head_track).
		if notice >= 0.5 or ped.look_hold <= 0.0:
			ped.look_target = player_pos + Vector3(0, 1.5, 0)
			ped.look_want = notice
		if notice < 0.5 and ped.look_hold <= 0.0 and ped.glance_cd <= 0.0 \
				and ped.state in [0, 1, 4, 8] and _rng.randf() < 0.30:
			var glance_at := Vector3.INF
			var best_gd := 100.0
			for other in _pool.items:
				if other == ped or not other.is_active:
					continue
				var gd: float = ped.global_position.distance_squared_to(other.global_position)
				if gd > 6.25 and gd < best_gd:
					best_gd = gd
					glance_at = other.global_position + Vector3(0, 1.5, 0)
			if glance_at == Vector3.INF and is_instance_valid(_traffic) and "_pool" in _traffic:
				for v in _traffic._pool:
					if is_instance_valid(v) and ped.global_position.distance_squared_to(v.global_position) < 225.0:
						glance_at = v.global_position + Vector3(0, 1.0, 0)
						break
			if glance_at != Vector3.INF:
				ped.look_target = glance_at
				ped.look_want = 0.6
				ped.look_hold = _rng.randf_range(1.1, 2.4)
				ped.glance_cd = _rng.randf_range(2.5, 6.0)
				living_stats["glances"] = int(living_stats["glances"]) + 1
		# Reactions, strongest first.
		if gunshot_fresh and ped.global_position.distance_squared_to(threat_pos) < 576.0:
			# WS-B danger variety: point-blank duck, mid cover-flee
			# (crouch at end), brave film, timid scatter.
			var shot_dist: float = ped.global_position.distance_to(threat_pos)
			match _Life.danger_reaction(shot_dist, ped.bravery, _rng.randf()):
				"duck":
					if ped.react_duck(threat_pos, _rng.randf_range(1.6, 2.6)):
						living_stats["ducks"] = int(living_stats["ducks"]) + 1
				"cover":
					ped.trigger_panic(threat_pos, Vector3.ZERO, true)
					living_stats["cover_flees"] = int(living_stats["cover_flees"]) + 1
				"film":
					_set_react(ped, 16, 3.2, threat_pos)
					living_stats["films"] = int(living_stats["films"]) + 1
				"watch":
					_set_react(ped, 18, 2.6, threat_pos)
				_:
					ped.trigger_panic(threat_pos)
			living_stats["reactions"] = int(living_stats["reactions"]) + 1
			continue
		if aiming and dist < 16.0:
			var to_ped: Vector3 = ped.global_position - player_pos
			to_ped.y = 0.0
			var fwd: Vector3 = d.call("camera_forward")
			fwd.y = 0.0
			if to_ped.length() > 0.1 and fwd.normalized().dot(to_ped.normalized()) > 0.55:
				if ped.bravery < 0.22 and dist < 7.0:
					ped.trigger_panic(player_pos, fwd)
				else:
					_set_react(ped, 17, 1.6, player_pos)
					living_stats["hands_up"] = int(living_stats["hands_up"]) + 1
					if _rng.randf() < 0.4:
						say(ped, _REACT_LINES[_rng.randi() % 3], 1.8)
				living_stats["reactions"] = int(living_stats["reactions"]) + 1
				continue
		if honk_pos != Vector3.INF and ped.global_position.distance_squared_to(honk_pos) < 121.0:
			if ped.global_position.distance_squared_to(honk_pos) < 25.0 \
					and ped.react_step_back(honk_pos):
				living_stats["step_backs"] = int(living_stats["step_backs"]) + 1
			else:
				_set_react(ped, 19, 0.9, honk_pos)
			living_stats["startles"] = int(living_stats["startles"]) + 1
			continue
		if fighting and dist < 22.0 and ped.state in [0, 1, 2, 4, 8]:
			# Gather/watch/film a nearby fight instead of walking through it.
			if ped.bravery > 0.55:
				_set_react(ped, 16, 3.6, player_pos)
				living_stats["films"] = int(living_stats["films"]) + 1
			elif ped.sociability > 0.5:
				_set_react(ped, 21, 3.6, player_pos)
			else:
				_set_react(ped, 18, 3.6, player_pos)
			if _rng.randf() < 0.25:
				say(ped, _REACT_LINES[3], 2.0)
			continue
		if wanted >= 3 and dist < 10.0 and ped.bravery < 0.35:
			# Program 9 WS1: wanted>=2 / police-or-gang-nearby used to
			# make half the street run from the hero on sight. Only a
			# heavily wanted hero close by makes timid people walk
			# (not run) away; everyone else stays and watches.
			var away: Vector3 = ped.global_position - player_pos
			away.y = 0.0
			if away.length() > 0.1 and ped.state in [0, 1, 2, 4, 8]:
				ped.behavior = 0
				ped.target_pos = ped.global_position + away.normalized() * 6.0
				ped.target_pos.y = ped.global_position.y
				ped.state = 1
				ped._state_timer = 2.2
			continue
		# Greeting: a sociable near ped waves once in a while.
		if dist < 6.5 and ped.sociability > 0.55 and ped.greet_cd <= 0.0 \
				and ped.state in [0, 1, 2, 4, 8] and not armed:
			_set_react(ped, 15, 1.8, player_pos)
			ped.greet_cd = _rng.randf_range(25.0, 60.0)
			say(ped, _GREETS[_rng.randi() % _GREETS.size()], 2.2)
			living_stats["greets"] = int(living_stats["greets"]) + 1
	living_stats["aware"] = mini(near.size(), _aware_cap)

func _set_react(ped, beh: int, dur: float, face_pos: Vector3) -> void:
	ped.behavior = beh
	ped.state = 9
	ped._state_timer = dur
	ped.behavior_timer = dur
	var to_f: Vector3 = face_pos - ped.global_position
	to_f.y = 0.0
	if to_f.length() > 0.1:
		ped.anchor_yaw = atan2(-to_f.x, -to_f.z)
	ped.look_target = face_pos + Vector3(0, 1.4, 0)
	ped.look_want = 0.9

## Ambient social life: chatter bubbles from chat/vendor/customer/sit
## peds near the player + occasional trend moments (laugh burst with a
## line, vendor call). Rate-limited hard.
var _ambient_cands: Array = []
func _ambient_tick(player_pos: Vector3) -> void:
	var cands := _ambient_cands
	cands.clear()
	for ped in _pool.items:
		if ped.is_active and ped.behavior in [1, 5, 6, 7, 13, 14, 4] \
				and ped.global_position.distance_squared_to(player_pos) < 484.0:
			cands.append(ped)
	if cands.is_empty():
		return
	var ped = cands[_rng.randi() % cands.size()]
	if ped.behavior == 6:
		say(ped, ["Come here, fresh goods!", "Best vegetables in town!", "Step closer, great prices!"][_rng.randi() % 3], 2.8)
	elif ped.behavior == 14:
		say(ped, ["I told you no!", "Just hear me out first!", "That won't fly!"][_rng.randi() % 3], 2.4)
	elif ped.behavior == 13:
		say(ped, ["Hahaha!", "Oh my!", "I can't, you killed me!"][_rng.randi() % 3], 2.2)
	else:
		say(ped, _CHATTER[_rng.randi() % _CHATTER.size()], 2.8)

## WS-B separation pass (near peds only, pool is 30 so O(n^2) is
## trivial): ped-ped predictive veer, prop avoidance, player
## personal space, and on-foot bump reaction. Writes ped.avoid_vec
## consumed by step_movement steering; far peds get zero (their
## spacing is already guaranteed by spawn/waypoint separation).
func _separation_pass(ppos: Vector3, player_in_vehicle: bool) -> void:
	var near_peds: Array = []
	for ped in _pool.items:
		ped.avoid_vec = Vector3.ZERO
		if ped.is_active and ped.global_position.distance_squared_to(ppos) < 2025.0:
			near_peds.append(ped)
	var prop_pts: Array = []
	if _props_node != null and "_props" in _props_node:
		for pr in _props_node.get("_props"):
			if pr is Dictionary and pr.has("home"):
				prop_pts.append(pr["home"])
	for ped in near_peds:
		if ped.state in [6, 10]:
			continue # fleeing/knocked peds do not politely veer
		var neighbours: Array = []
		for other in near_peds:
			if other != ped:
				neighbours.append([other.global_position, other.vel_vec, 0.42])
		for hp in prop_pts:
			if ped.global_position.distance_squared_to(hp) < 9.0:
				neighbours.append([hp, Vector3.ZERO, 0.45])
		# Player personal space (on foot: yield; in vehicle the
		# panic/knockdown path owns the reaction).
		var to_player: Vector3 = ppos - ped.global_position
		to_player.y = 0.0
		var player_dist := to_player.length()
		if not player_in_vehicle:
			neighbours.append([ppos, _player_vel, 0.55])
			# Bump: player walks/runs into the ped.
			var player_spd := Vector2(_player_vel.x, _player_vel.z).length()
			if player_dist < 0.68 and player_spd > 1.1 \
					and _ped_director_mood(ped) == 0:
				if ped.react_bump(ppos, player_spd):
					living_stats["bumps"] = int(living_stats["bumps"]) + 1
					say(ped, ["Hey! Watch it!", "Excuse you!", "Careful, friend!"][_rng.randi() % 3], 1.8)
		ped.avoid_vec = _Life.separation(ped.global_position,
				ped.vel_vec, neighbours, ped.personal_space)

func _process(delta: float) -> void:
	if not _boot_done:
		_process_boot()
	if _streamer and "grid_data" in _streamer and _streamer.grid_data and _grid != _streamer.grid_data:
		_grid = _streamer.grid_data
	var ppos := _focus_anchor.global_position if is_instance_valid(_focus_anchor) else (_bike.global_position if is_instance_valid(_bike) else Vector3(-350, 0, -350))
	var vehicles: Array = _traffic._pool if (is_instance_valid(_traffic) and "_pool" in _traffic) else _no_vehicles
	var frame := Engine.get_process_frames()

	# Item 7: player velocity (car/bike/on foot) for panic reactions.
	if delta > 0.0 and _prev_player_pos != Vector3.ZERO:
		var raw_vel := (ppos - _prev_player_pos) / delta
		if raw_vel.length() < 60.0: # ignore teleports/streamer jumps
			_player_vel = _player_vel.lerp(raw_vel, clampf(6.0 * delta, 0.0, 1.0))
	_prev_player_pos = ppos
	var player_spd := Vector2(_player_vel.x, _player_vel.z).length()
	# Vehicle hits only count in a vehicle: on foot, teleports/re-pins
	# spike the smoothed velocity and must not knock citizens down.
	var _dn := _director_node()
	var player_in_vehicle: bool = _dn != null and _dn.has_method("on_foot") and not bool(_dn.call("on_foot"))
	_crime_cd = maxf(0.0, _crime_cd - delta)
	_interact_debounce = maxf(0.0, _interact_debounce - delta)
	_update_pending_calls(delta)
	_interact_tick -= delta
	if _interact_tick <= 0.0:
		_interact_tick = 0.18
		_update_interact_panel(ppos)
	_aware_timer -= delta
	if _aware_timer <= 0.0:
		_aware_timer = 0.12
		_awareness_tick(ppos)
	_update_bubbles(delta)
	_ambient_event_timer -= delta
	if _ambient_event_timer <= 0.0:
		_ambient_event_timer = _rng.randf_range(6.0, 11.0)
		_ambient_tick(ppos)

	# Perf WS-B: swept-hit segment + panic cone constants are the same
	# for every ped; compute once, not 30x per frame.
	var seg: Vector3 = ppos - _prev_ppos_for_hit
	var seg_len2: float = seg.length_squared()
	# consistency: a teleport step is far longer than speed*dt
	var seg_valid := seg_len2 > 0.01 and seg_len2 < 1600.0 \
			and sqrt(seg_len2) < player_spd * delta * 3.0 + 1.5
	_separation_pass(ppos, player_in_vehicle)
	var panic_check := player_spd > 12.5
	var vel_n := _player_vel.normalized() if panic_check else Vector3.ZERO
	var panic_range := clampf(player_spd * 1.1, 9.0, 22.0)
	var recycle_r2 := RECYCLE_RADIUS * RECYCLE_RADIUS
	var active_count := 0
	for ped in _pool.items:
		if not ped.is_active:
			continue
		var dist2: float = ped.global_position.distance_squared_to(ppos)
		ped._dist2_to_player = dist2
		if dist2 > recycle_r2:
			ped.deactivate()
			total_recycles += 1
			continue
		active_count += 1
		# Reckless player VEHICLE bearing down -> panic scatter.
		# Program 9 WS1: threshold was 7.0 m/s, which is the hero's
		# on-foot jog (sprint 10.6), so running toward people on foot
		# scattered them. 12.5 m/s is only reachable in a vehicle,
		# and the ped must actually be in its path.
		# Phase 5 WS-B player-vehicle contact: knockdown + witnesses.
		# Swept segment prev->now: at speed + low fps the car steps
		# metres per frame and a point check tunnels through the ped.
		# Perf WS-B: the sweep only matters within knockdown range of
		# the segment; far peds skip the projection entirely.
		if player_in_vehicle and player_spd > 4.5 and ped.state != 10 and dist2 < 2500.0:
			var hit_d2: float = dist2
			if seg_valid:
				var tt: float = clampf((ped.global_position - _prev_ppos_for_hit).dot(seg) / seg_len2, 0.0, 1.0)
				hit_d2 = ped.global_position.distance_squared_to(_prev_ppos_for_hit + seg * tt)
			if hit_d2 < 4.84:
				if ped.knock_down(_player_vel, player_spd * 0.55):
					wsb_stats["vehicle_hits"] = int(wsb_stats["vehicle_hits"]) + 1
					notify_crime(ped.global_position, "hit_and_run", ped)
		if panic_check and ped.state != 6 and dist2 < 576.0:
			var to_ped: Vector3 = ped.global_position - ppos
			to_ped.y = 0.0
			var along := vel_n.dot(to_ped)
			if along > 0.5 and along < panic_range:
				var lateral2 := to_ped.length_squared() - along * along
				if lateral2 < 4.0 and dist2 > 0.25:
					ped.trigger_panic(ppos, _player_vel)
		# Perf WS-B movement tiers: near peds (<=55 m) and anyone
		# panicking/knocked step every frame exactly as before. Far
		# peds step every 3rd frame (staggered by slot) with the
		# accumulated dt: same trajectory/timers at 1/3 the calls
		# (step_movement also drives _play/set_locomotion/props).
		ped._move_accum += delta
		if dist2 <= 3025.0 or ped.state == 6 or ped.state == 10 \
				or frame % 3 == ped.ped_id % 3:
			ped.step_movement(ped._move_accum)
			ped._move_accum = 0.0
		ped.update_anim_lod(dist2, delta, frame)
		# Perf WS-B overlay tiers: the procedural bone overlay was
		# the only per-frame cost left on far peds (8-12 bone
		# offsets each) even though their clip already advances
		# every 3rd frame past 38 m. Past 45 m apply it on that
		# same advance frame, so the pose is identical, just not
		# recomputed on frames where nothing moved. Non-graph peds
		# (clip advances every frame) keep the full-rate overlay.
		if dist2 <= 2025.0 or frame % 3 == ped.ped_id % 3 \
				or not ped.graph_active():
			ped.apply_overlay(delta)

	_prev_ppos_for_hit = ppos
	_slice_index = (_slice_index + 1) % AI_SLICE_GROUPS
	# Perf WS-B AI tiers: near peds (<=40 m) keep the 3-group slice
	# (~20 Hz at 60 fps); far peds drop to a 6-group slice (~10 Hz).
	# Each ped steps with its own accumulated dt, so state timers
	# expire on schedule either way. step_ai's vehicle scan (12
	# vehicles per ped) is the cost being halved for the far half
	# of the crowd.
	if is_instance_valid(_grid):
		for i in range(_pool.items.size()):
			var ped = _pool.items[i]
			if not ped.is_active:
				continue
			ped._ai_accum += delta
			var due := i % AI_SLICE_GROUPS == frame % AI_SLICE_GROUPS \
					if ped._dist2_to_player <= 1600.0 \
					else i % 6 == frame % 6
			if due:
				ped.step_ai(ped._ai_accum, _grid, _rng, vehicles, ppos)
				ped._ai_accum = 0.0

	_spawn_cooldown -= delta
	if not _boot_done:
		return # boot ramp owns spawning until the initial count is reached
	var fps := Engine.get_frames_per_second()
	var dist_cap := MAX_REALISTIC_PEDS
	if is_instance_valid(_grid):
		var center_cell := _grid.world_to_cell(ppos)
		var cdata := _grid.get_cell(center_cell.x, center_cell.y)
		if cdata != null:
			if cdata.district == CityGridData.District.INDUSTRIAL or cdata.district == CityGridData.District.SUBURBS_COASTAL:
				# Phase C: 14 -> 18, keeping the peripheral cap at ~60% of
				# the core target (was 14/22 = 64%, now 18/30 = 60%).
				dist_cap = 20 # P6-5: peripheral streets alive too
	var eff_target := mini(active_ped_target, dist_cap)
	if fps > 0.0 and fps < 14.0:
		eff_target = mini(eff_target, 18) # PHASE12 was 12: empty street at low fps
	elif fps >= 14.0 and fps < 18.0:
		eff_target = mini(eff_target, 24) # PHASE12 was 20
	if _spawn_cooldown <= 0.0 and active_count < eff_target:
		_try_spawn_near(ppos)
		_spawn_cooldown = 0.04 # PHASE12 faster refill

## Round-10 Fix 4: spawn pedestrians inside the coastal district, whose
## reserved cells have no grid sidewalks for the normal spawner. Active
## while the player is in or near the district rectangle.
func _try_spawn_district(player_pos: Vector3) -> bool:
	if not Rect2(-640.0, -1050.0, 480.0, 300.0).has_point(Vector2(player_pos.x, player_pos.z)):
		return false
	for _a in range(10):
		var seg: Array = RealisticPedAgent.DISTRICT_SEGS[_rng.randi() % RealisticPedAgent.DISTRICT_SEGS.size()]
		var a: Vector2 = seg[0]
		var b: Vector2 = seg[1]
		var t := _rng.randf()
		var sp := Vector3(lerpf(a.x, b.x, t), RealisticPedAgent.DISTRICT_GROUND_Y, lerpf(a.y, b.y, t))
		var d2 := sp.distance_squared_to(player_pos)
		if d2 < SPAWN_MIN_DIST * SPAWN_MIN_DIST or d2 > SPAWN_MAX_DIST * SPAWN_MAX_DIST:
			continue
		for ped in _pool.items:
			if not ped.is_active:
				var far: Vector2 = b if t < 0.5 else a
				ped.on_district_ground = true
				ped.activate(sp, Vector3(far.x, RealisticPedAgent.DISTRICT_GROUND_Y, far.y), _rng.randf_range(1.25, 1.65))
				ped.roll_walk_variant(_rng)
				total_spawns += 1
				return true
	return false

func _try_spawn_expansion(player_pos: Vector3) -> bool:
	# P8-B2: island / gas station / motel strollers.
	var p := Vector2(player_pos.x, player_pos.z)
	var in_zone := Rect2(-330.0, -2420.0, 560.0, 520.0).has_point(p) \
		or Rect2(-940.0, 1440.0, 160.0, 170.0).has_point(p) \
		or Rect2(-700.0, 2080.0, 160.0, 230.0).has_point(p) \
			or Rect2(1400.0, -360.0, 260.0, 240.0).has_point(p) # PHASE12 Port
	if not in_zone:
		return false
	for _a in range(10):
		var seg: Array = RealisticPedAgent.EXPANSION_SEGS[
			_rng.randi() % RealisticPedAgent.EXPANSION_SEGS.size()]
		var a: Vector3 = seg[0]
		var b: Vector3 = seg[1]
		if a.distance_to(player_pos) > 300.0 and b.distance_to(player_pos) > 300.0:
			continue
		var t := _rng.randf()
		var sp := a.lerp(b, t)
		var d2 := sp.distance_squared_to(player_pos)
		if d2 < SPAWN_MIN_DIST * SPAWN_MIN_DIST or d2 > SPAWN_MAX_DIST * SPAWN_MAX_DIST:
			continue
		for ped in _pool.items:
			if not ped.is_active:
				ped.on_district_ground = true
				ped.ground_y = sp.y
				ped.activate(sp, b if t < 0.5 else a,
					_rng.randf_range(1.25, 1.65))
				ped.roll_walk_variant(_rng)
				total_spawns += 1
				return true
	return false

func _try_spawn_near(player_pos: Vector3) -> bool:
	if not is_instance_valid(_grid):
		return false
	if _try_spawn_expansion(player_pos):
		return true
	# Round-10 Fix 4: district first when the player is there — the grid
	# spawner below can never place anyone on the district's sidewalks.
	if _try_spawn_district(player_pos):
		return true
	var center := _grid.world_to_cell(player_pos)
	var cells: Array[CityGridData.CellData] = []
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			var c := _grid.get_cell(center.x + dx, center.y + dz)
			if PedestrianNavigation.is_walkable_cell(c):
				var w := 1
				if c.district == CityGridData.District.DOWNTOWN or c.district == CityGridData.District.FINANCIAL:
					w = 3
				elif c.district == CityGridData.District.SUBURBS_COASTAL:
					w = 2
				for _wi in range(w):
					cells.append(c)
	if cells.is_empty():
		return false
	# PHASE12 front-bias: uniform ring spawns left 0-2 readable peds
	# in frame (measured before). Prefer camera-hemisphere spawns,
	# keep best off-axis candidate as fallback.
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var view_dir := Vector3.ZERO
	if cam:
		view_dir = -cam.global_transform.basis.z
		view_dir.y = 0.0
		view_dir = view_dir.normalized()
	var fallback_seg: Dictionary = {}
	for _a in range(24):
		var c: CityGridData.CellData = cells[_rng.randi() % cells.size()]
		var seg := PedestrianNavigation.pick_spawn_segment(c, _grid, _rng)
		if seg.is_empty():
			continue
		var sp: Vector3 = seg["spawn"]
		var d2 := sp.distance_squared_to(player_pos)
		if d2 < SPAWN_MIN_DIST * SPAWN_MIN_DIST or d2 > SPAWN_MAX_DIST * SPAWN_MAX_DIST:
			continue
		if view_dir != Vector3.ZERO and _a < 18:
			var to_sp := sp - player_pos
			to_sp.y = 0.0
			if to_sp.normalized().dot(view_dir) < 0.35:
				if fallback_seg.is_empty():
					fallback_seg = seg
				continue
		var p1: RealisticPedAgent = null
		var p2: RealisticPedAgent = null
		for ped in _pool.items:
			if not ped.is_active:
				if p1 == null:
					p1 = ped
				elif p2 == null:
					p2 = ped
					break
		if p1 != null:
			# P6-10 social spawns: walking couple/friends, chatting pair,
			# or a trio — density that serves behavior, not dummy crowds.
			if p2 != null and _rng.randf() < 0.34:
				var roll := _rng.randf()
				if roll < 0.48:
					# Couple/friends walking side by side, matched tempo.
					var dir: Vector3 = (seg["target"] as Vector3) - sp
					dir.y = 0.0
					if dir.length() > 0.1:
						dir = dir.normalized()
						var side := Vector3(-dir.z, 0.0, dir.x) * 0.85
						var partner_pos := sp + side
						if PedestrianNavigation.is_safe_sidewalk_point(partner_pos, _grid):
							var spd := _rng.randf_range(1.25, 1.50)
							p1.activate(sp, seg["target"], spd)
							p2.activate(partner_pos, (seg["target"] as Vector3) + side, spd)
							p1.behavior = 12; p2.behavior = 12
							p1.partner = p2; p2.partner = p1
							total_spawns += 2
							return true
				else:
					var partner_pos2 := sp + Vector3(1.25, 0.0, 0.0)
					if PedestrianNavigation.is_safe_sidewalk_point(partner_pos2, _grid):
						var dur := _rng.randf_range(6.0, 12.0)
						p1.activate(sp, partner_pos2, _rng.randf_range(1.25, 1.55), true, dur)
						p2.activate(partner_pos2, sp, _rng.randf_range(1.25, 1.55), true, dur)
						p1.partner = p2; p2.partner = p1
						total_spawns += 2
						# Trio: a third friend joins the circle when free.
						if _rng.randf() < 0.35:
							for ped3 in _pool.items:
								if not ped3.is_active:
									var third_pos := sp + Vector3(0.62, 0.0, 1.05)
									if PedestrianNavigation.is_safe_sidewalk_point(third_pos, _grid):
										ped3.activate(third_pos, sp + Vector3(0.62, 0.0, 0.0),
											_rng.randf_range(1.25, 1.55), true, dur)
										total_spawns += 1
									break
						return true
			p1.activate(sp, seg["target"], _rng.randf_range(1.25, 1.65))
			p1.roll_walk_variant(_rng)
			total_spawns += 1
			return true
	if not fallback_seg.is_empty(): # PHASE12 off-axis fallback
		for ped in _pool.items:
			if not ped.is_active:
				ped.activate(fallback_seg["spawn"], fallback_seg["target"],
					_rng.randf_range(1.25, 1.65))
				ped.roll_walk_variant(_rng)
				total_spawns += 1
				return true
	return false

func get_active_count() -> int:
	var c := 0
	for p in _pool.items:
		if p.is_active:
			c += 1
	return c

func get_pool_size() -> int:
	return _pool.items.size()

## Item 7 public API: panic every ped within radius of a threat point
## (gunfire, explosion, crash). GameplayDirector's existing gunfire
## flee also triggers the same reaction via transition detection in
## step_movement; this is for direct callers that want scatter dirs.
func panic_at(centre: Vector3, radius: float) -> int:
	var n := 0
	for ped in _pool.items:
		if ped.is_active and ped.global_position.distance_to(centre) <= radius:
			ped.trigger_panic(centre)
			n += 1
	return n


## Phase 5 WS-B witness system: a crime in public splits the crowd
## by personality — timid flee, brave film, sociable help the victim,
## and ONE witness phones the police (report lands after ~2.4 s, so
## leaving the scene / the call being interrupted matters). Director
## still owns wanted stars; this only reports through its API.
func notify_crime(pos: Vector3, kind: String, victim = null) -> int:
	if _crime_cd > 0.0 and kind != "hit_and_run":
		return 0
	_crime_cd = 6.0
	var witnesses: Array = []
	for ped in _pool.items:
		if not ped.is_active or ped == victim or ped.state in [6, 10]:
			continue
		if _ped_director_mood(ped) != 0:
			continue
		var d2: float = ped.global_position.distance_squared_to(pos)
		if d2 < 676.0: # 26 m
			witnesses.append([d2, ped])
	if witnesses.is_empty():
		return 0
	witnesses.sort_custom(func(a, b): return a[0] < b[0])
	var caller = null
	var helper = null
	for w in witnesses:
		var ped = w[1]
		if caller == null and ped.sociability > 0.35 and ped.bravery > 0.25:
			caller = ped
		elif helper == null and victim != null and ped.sociability > 0.55 \
				and ped.bravery > 0.4:
			helper = ped
	var reacted := 0
	for w in witnesses:
		var ped = w[1]
		if ped == caller:
			_set_react(ped, 22, 3.4, pos)
			ped.prop_allowed = true
			say(ped, "Calling the police!", 2.6)
			_pending_calls.append({"ped": ped, "t": 2.4, "kind": kind})
			reacted += 1
		elif ped == helper:
			# Walk to the victim, then kneel/help (state 7 -> 8).
			ped.behavior = 23
			ped.anchor_pos = (victim as Node3D).global_position \
				+ (ped.global_position - pos).normalized() * 1.1
			ped.anchor_pos.y = ped.global_position.y
			ped.anchor_yaw = atan2(-(pos.x - ped.global_position.x),
				-(pos.z - ped.global_position.z))
			ped.behavior_timer = 5.0
			ped.target_pos = ped.anchor_pos
			ped.state = 7
			ped._state_timer = 12.0
			say(ped, "Are you okay? Help is coming!", 2.8)
			wsb_stats["witness_helps"] = int(wsb_stats["witness_helps"]) + 1
			reacted += 1
		elif ped.bravery > 0.68 and float(w[0]) > 64.0:
			_set_react(ped, 16, 3.4, pos) # film it
			reacted += 1
		elif ped.bravery < 0.38:
			ped.trigger_panic(pos)
			reacted += 1
		else:
			_set_react(ped, 18, 3.0, pos) # watch from a safe spot
			reacted += 1
	wsb_stats["witness_reactions"] = int(wsb_stats["witness_reactions"]) + reacted
	return reacted

func _update_pending_calls(delta: float) -> void:
	for i in range(_pending_calls.size() - 1, -1, -1):
		var c: Dictionary = _pending_calls[i]
		c["t"] = float(c["t"]) - delta
		var ped = c["ped"]
		if float(c["t"]) <= 0.0:
			_pending_calls.remove_at(i)
			if ped != null and is_instance_valid(ped) and ped.is_active \
					and ped.state != 10:
				wsb_stats["police_calls"] = int(wsb_stats["police_calls"]) + 1
				say(ped, "Police are on the way!", 2.4)
				var d := _director_node()
				if d != null and d.has_method("report_crime"):
					d.call("report_crime", 1, "Reported by a witness",
						"witness_" + str(c["kind"]), 10.0)
		else:
			_pending_calls[i] = c

## Phase 5 WS-B touch interaction panel (TALK / TRADE / HELP).
## Appears only beside a citizen on foot; compact, English only.
func _build_interact_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "PedInteractLayer"
	layer.layer = 28
	add_child(layer)
	_interact_panel = PanelContainer.new()
	_interact_panel.name = "PedInteractPanel"
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.07, 0.12, 0.88)
	sb.border_color = Color(1, 1, 1, 0.35)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(16)
	sb.set_content_margin_all(10)
	_interact_panel.add_theme_stylebox_override("panel", sb)
	_interact_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_interact_panel.offset_left = -215
	_interact_panel.offset_right = 215
	_interact_panel.offset_top = -168
	_interact_panel.offset_bottom = -96
	_interact_panel.visible = false
	layer.add_child(_interact_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_interact_panel.add_child(vbox)
	_interact_title = Label.new()
	_interact_title.name = "PedInteractTitle"
	_interact_title.text = "CITIZEN"
	_interact_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_interact_title.add_theme_font_size_override("font_size", 17)
	_interact_title.add_theme_color_override("font_color", Color(1, 0.95, 0.85))
	vbox.add_child(_interact_title)
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(hbox)
	for spec in [["PedTalkBtn", "TALK", "talk"], ["PedTradeBtn", "TRADE $5", "trade"],
			["PedHelpBtn", "HELP", "help"]]:
		var b := Button.new()
		b.name = spec[0]
		b.text = spec[1]
		b.custom_minimum_size = Vector2(126, 52)
		b.add_theme_font_size_override("font_size", 19)
		b.focus_mode = Control.FOCUS_NONE
		var bs := StyleBoxFlat.new()
		bs.bg_color = Color(0.10, 0.16, 0.24, 0.95)
		bs.border_color = Color(1, 1, 1, 0.45)
		bs.set_border_width_all(2)
		bs.set_corner_radius_all(14)
		b.add_theme_stylebox_override("normal", bs)
		var bp := bs.duplicate() as StyleBoxFlat
		bp.bg_color = Color(0.85, 0.45, 0.12, 0.98)
		b.add_theme_stylebox_override("pressed", bp)
		b.add_theme_stylebox_override("hover", bs)
		var action: String = spec[2]
		b.pressed.connect(func() -> void: _on_interact(action))
		hbox.add_child(b)

func _update_interact_panel(player_pos: Vector3) -> void:
	if _interact_panel == null:
		return
	var d := _director_node()
	var on_foot := true
	if d != null and d.has_method("on_foot"):
		on_foot = bool(d.call("on_foot"))
	# SLICE C: no TALK/TRADE/HELP card over a fist fight (it sat
	# bottom-centre through the whole sidewalk beating).
	if d != null:
		var melee_ref = d.get("melee")
		if melee_ref != null and is_instance_valid(melee_ref) \
				and (int(melee_ref.get("combo_hits")) > 0 \
				or float(melee_ref.get("_combo_timer")) > 0.0 \
				or float(melee_ref.get("_guard_hold")) > 0.0 \
				or int(melee_ref.get("_swing_kind")) >= 0):
			_interact_target = null
			_interact_panel.visible = false
			return
	var best = null
	var best_d2 := 17.6 # 4.2 m
	var director_states = d.get("_ped_state") if d != null else null
	if on_foot:
		for ped in _pool.items:
			if not ped.is_active or ped.state in [6, 10]:
				continue
			var mood := _ped_director_mood(ped, director_states)
			if mood == 1 or mood == 2 or mood == 3:
				continue
			var d2: float = ped.global_position.distance_squared_to(player_pos)
			if d2 < best_d2:
				best_d2 = d2
				best = ped
	_interact_target = best
	_interact_panel.visible = best != null
	if best != null and _interact_title != null:
		_interact_title.text = best.routine_name().to_upper() + " - tap to interact"

func _on_interact(action: String) -> void:
	# Touch->mouse emulation delivers one tap twice (measured:
	# trades=2 per tap); debounce so one tap = one action.
	if _interact_debounce > 0.0:
		return
	_interact_debounce = 0.7
	var ped = _interact_target
	if ped == null or not is_instance_valid(ped) or not ped.is_active:
		# Fallback: nearest citizen within 6 m (panel target can be
		# cleared by a tick between the tap landing and this call).
		var fp := _focus_anchor.global_position if is_instance_valid(_focus_anchor) else Vector3.ZERO
		var bd := 36.0
		for cand in _pool.items:
			if cand.is_active and cand.state not in [6, 10]:
				var dd: float = cand.global_position.distance_squared_to(fp)
				if dd < bd:
					bd = dd
					ped = cand
	if ped == null or not is_instance_valid(ped) or not ped.is_active:
		return
	var d := _director_node()
	var ppos: Vector3 = _focus_anchor.global_position if is_instance_valid(_focus_anchor) else ped.global_position
	# Face the player, stop and engage.
	var to_p: Vector3 = ppos - ped.global_position
	to_p.y = 0.0
	if to_p.length() > 0.1:
		ped.anchor_yaw = atan2(-to_p.x, -to_p.z)
		ped.rotation.y = ped.anchor_yaw
	ped.look_target = ppos + Vector3(0, 1.5, 0)
	ped.look_want = 0.9
	ped.prop_allowed = true
	match action:
		"talk":
			ped.behavior = 1
			ped.state = 9
			ped._state_timer = 3.2
			var lines: Array = _ROLE_LINES.get(ped.routine_role, _CHATTER)
			ped.bubble_cd = 0.0
			say(ped, str(lines[_rng.randi() % lines.size()]), 2.8)
			wsb_stats["talks"] = int(wsb_stats["talks"]) + 1
			if ped.sociability > 0.7 and ped.interact_cd <= 0.0 and d != null \
					and d.has_method("add_cash"):
				ped.interact_cd = 60.0
				d.call("add_cash", 5, "Gift from a citizen")
		"trade":
			var cash := int(d.call("cash")) if d != null and d.has_method("cash") else 0
			ped.bubble_cd = 0.0
			if cash >= 5 and d != null:
				d.call("add_cash", -5, "Street snack")
				if d.has_method("heal_player"):
					d.call("heal_player", 18.0)
				if d.has_method("feedback"):
					d.call("feedback", "Snack +18 health")
				ped.behavior = 24
				ped.state = 9
				ped._state_timer = 2.4
				say(ped, "Fresh snack, enjoy!", 2.4)
				wsb_stats["trades"] = int(wsb_stats["trades"]) + 1
			else:
				ped.behavior = 1
				ped.state = 9
				ped._state_timer = 2.0
				say(ped, "You need $5, friend.", 2.2)
		"help":
			ped.bubble_cd = 0.0
			var hp := 100.0
			if d != null and d.get("crime") != null:
				hp = float(d.get("crime").get("player_hp"))
			if hp < 45.0 and d != null and d.has_method("heal_player"):
				d.call("heal_player", 25.0)
				if d.has_method("feedback"):
					d.call("feedback", "Citizen helped you +25 health")
				say(ped, "Sit down, I will help you.", 2.6)
			elif ped.interact_cd <= 0.0:
				ped.interact_cd = 90.0
				if d != null and d.has_method("add_cash"):
					d.call("add_cash", 15, "Helped a citizen")
				if d != null and d.has_method("feedback"):
					d.call("feedback", "You helped a citizen +$15")
				say(ped, "Thank you! You are kind.", 2.6)
			else:
				say(ped, "Thanks again, friend!", 2.2)
			ped.behavior = 15
			ped.state = 9
			ped._state_timer = 2.2
			wsb_stats["helps"] = int(wsb_stats["helps"]) + 1

func wsb_debug() -> Dictionary:
	var out := wsb_stats.duplicate()
	var waits := 0
	var roles: Dictionary = {}
	for ped in _pool.items:
		waits += ped.crossing_waits
		if ped.is_active:
			roles[ped.routine_name()] = int(roles.get(ped.routine_name(), 0)) + 1
	out["crossing_waits"] = waits
	out["roles"] = roles
	out["props_knocked"] = int(_props_node.get("knocked_count")) if _props_node else 0
	out["props_down_now"] = int(_props_node.call("knocked_now")) if _props_node else 0
	out["panel_visible"] = _interact_panel.visible if _interact_panel else false
	out["pending_calls"] = _pending_calls.size()
	return out
