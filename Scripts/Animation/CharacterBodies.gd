extends RefCounted
## Phase 2 WS-C shared character body library.
##
## One registry for every realistic body in the game so all spawner
## paths (street peds, interiors, gang/mission/story faction NPCs,
## police officers, living-world events, economy patient) dress from
## the same family instead of each system hard-coding a model:
##
## - CHR-M02 / CHR-C04: existing MakeHuman-derived male bodies on the
##   hero (Ara/Mixamo-name) rig, shared Phase 1 wsb clip library.
## - CHR-F01 Emma / CHR-F02 Laura: real female bodies, CC0 MakeHuman
##   (kblood CharacterCreator generated files, CC0-1.0; see CREDITS).
## - CHR-M03 Gang jacket / CHR-M04 Mission shirt: CC0 MakeHuman males.
##   The four MH bodies share one 53-joint skeleton (morphs change
##   only the mesh) and one retargeted clip library
##   (mh_character_animations.res, all 54 Phase 1 clips).
## - Nathan (incompatible 89-joint rig) is retired from every live
##   spawner.
## - PROF8 WS-E realistic cast (downloaded, licensed, see CREDITS):
##   police_usa = Ara 3D "Police Officer (USA)" CC0 on the exact
##   hero 69-bone rig (badge/belt/epaulettes authored; wsb clips +
##   WeaponR grip apply unchanged; dress() must NOT flatten it).
##   rb_* = Microsoft Rocketbox MIT realistic humans (Bip01 rig,
##   photographic clothes, 7-13.5k tris) animated by their own
##   25-clip library via RocketboxDriver below (no Ara-rig graph,
##   no foot IK; ambient/interior roles only, never weapon hold).
##
## Material-name outfit API (all bodies): shirt*/trousers*/shoes/
## skin/hair*/eyebrow/eye* — dressers tint by these keys.

const _AnimGraph := preload("res://Scripts/Animation/CharacterAnimGraph.gd")
const _Life := preload("res://Scripts/CityV2/NpcLifeSystem.gd")

const WSB_LIB := "res://Assets/Animations/wsb_character_animations.res"
const MH_LIB := "res://Assets/Animations/mh_character_animations.res"
const MODELS := "res://Character_Integration_Test/Models/"
const RB_DIR := "res://Assets/Characters/Rocketbox8/"
const RB9_DIR := "res://Assets/Characters/Rocketbox9/"
const ARA9_DIR := "res://Assets/Characters/Ara9/"
const MIX_DIR := "res://Assets/Characters/Mixamo/"
const RB_ANIM_M := RB_DIR + "rb_anims_male.res"
const RB_ANIM_F := RB_DIR + "rb_anims_female.res"

## kind -> {path, lib, height (rendered metres), gender, own_idle}
## PROFESSIONAL2 WS-A (Ashraf: enlarge people, everything clear):
## heights raised ~10% (1.59-1.68 -> 1.75-1.85 m) so people read
## clearly at combat range next to the 1.84 m hero; proportions
## unchanged (uniform scale), variety kept.
const BODIES := {
	"chr_m02": {"path": MODELS + "CHR-M02.glb", "lib": WSB_LIB,
		"height": 1.80, "gender": "male", "own_idle": true},
	"chr_c04": {"path": MODELS + "CHR-C04.glb", "lib": WSB_LIB,
		"height": 1.75, "gender": "male", "own_idle": true},
	"emma": {"path": MODELS + "CHR-F01_Emma.glb", "lib": MH_LIB,
		"height": 1.76, "gender": "female", "own_idle": false},
	"laura": {"path": MODELS + "CHR-F02_Laura.glb", "lib": MH_LIB,
		"height": 1.79, "gender": "female", "own_idle": false},
	"gang": {"path": MODELS + "CHR-M03_Gang.glb", "lib": MH_LIB,
		"height": 1.85, "gender": "male", "own_idle": false},
	"mission": {"path": MODELS + "CHR-M04_Mission.glb", "lib": MH_LIB,
		"height": 1.83, "gender": "male", "own_idle": false},
	# PROF8 WS-E: Ara CC0 police officer, hero-identical rig.
	# Native 1.97 m scaled to 1.85 (large/clear, beside 1.84 hero).
	"police_usa": {"path": "res://Assets/Characters/Ara/CHR-P01_PoliceUSA.glb",
		"lib": WSB_LIB, "height": 1.85, "gender": "male",
		"own_idle": false, "authored": true},
	# PROF8 WS-E: Rocketbox MIT cast. Skinned-mesh AABB is the
	# bind-pose +/-1 m box, so scale from measured native height
	# ("native") with feet already at y=0, never from the AABB.
	"rb_male": {"path": RB_DIR + "RB_Male_Adult_01.glb", "lib": "",
		"height": 1.82, "native": 1.78, "gender": "male",
		"own_idle": false, "authored": true},
	"rb_male2": {"path": RB_DIR + "RB_Male_Adult_02.glb", "lib": "",
		"height": 1.80, "native": 1.76, "gender": "male",
		"own_idle": false, "authored": true},
	"rb_female": {"path": RB_DIR + "RB_Female_Adult_01.glb", "lib": "",
		"height": 1.76, "native": 1.70, "gender": "female",
		"own_idle": false, "authored": true},
	"rb_female2": {"path": RB_DIR + "RB_Female_Adult_02.glb", "lib": "",
		"height": 1.74, "native": 1.68, "gender": "female",
		"own_idle": false, "authored": true},
	"rb_police": {"path": RB_DIR + "RB_Police_Male_01.glb", "lib": "",
		"height": 1.84, "native": 1.80, "gender": "male",
		"own_idle": false, "authored": true},
	"rb_swat": {"path": RB_DIR + "RB_Police_Female_01_SWAT.glb",
		"lib": "", "height": 1.78, "native": 1.72, "gender": "female",
		"own_idle": false, "authored": true},
	# PROF9 WS-D: remaining crowd half -> more Rocketbox MIT cast
	# (Male/Female_Adult_03/04 from the same staged 115-avatar zip,
	# sha256-verified, morphs stripped, textures capped 512).
	"rb_male3": {"path": RB9_DIR + "RB_Male_Adult_03.glb", "lib": "",
		"height": 1.81, "native": 1.77, "gender": "male",
		"own_idle": false, "authored": true},
	"rb_male4": {"path": RB9_DIR + "RB_Male_Adult_04.glb", "lib": "",
		"height": 1.79, "native": 1.75, "gender": "male",
		"own_idle": false, "authored": true},
	"rb_female3": {"path": RB9_DIR + "RB_Female_Adult_03.glb",
		"lib": "", "height": 1.75, "native": 1.69, "gender": "female",
		"own_idle": false, "authored": true},
	"rb_female4": {"path": RB9_DIR + "RB_Female_Adult_04.glb",
		"lib": "", "height": 1.73, "native": 1.67, "gender": "female",
		"own_idle": false, "authored": true},
	# PROF9 WS-D: gang enemies -> Ara CC0 presets on the exact hero
	# 69-bone rig (wsb combat clips, MeleeSystem procedural poses
	# and WeaponRig grip all use Ara bone names, so Rocketbox Bip01
	# bodies cannot fight; these can). Authored outfits: baggy
	# jeans/tee/chain/cap, suit/resort/aviators, worksuit brute.
	# Native 2.01/1.94/2.11 m scaled to gang height; textures
	# capped 512 (normals/small maps 256), morph targets pruned.
	"ara_gangster": {"path": ARA9_DIR + "CHR-G01_Gangster.glb",
		"lib": WSB_LIB, "height": 1.86, "gender": "male",
		"own_idle": false, "authored": true},
	"ara_dealer": {"path": ARA9_DIR + "CHR-G02_MiamiDealer.glb",
		"lib": WSB_LIB, "height": 1.84, "gender": "male",
		"own_idle": false, "authored": true},
	"ara_brute": {"path": ARA9_DIR + "CHR-G03_HeavyBrute.glb",
		"lib": WSB_LIB, "height": 1.88, "gender": "male",
		"own_idle": false, "authored": true},
	# PROF19 MIXAMO ready-made licensed people (Adobe Mixamo terms,
	# raw FBX not redistributed; see CREDITS.md). Converted to the
	# Ara rig in-house, heights baked, textures capped 1024/512.
	# The Boss 10.2k tris, Louise 52.8k, Racer 49.9k.
	"mix_boss": {"path": MIX_DIR + "npc_boss.glb",
		"lib": WSB_LIB, "height": 1.86, "native": 1.86,
		"gender": "male", "own_idle": false, "authored": true},
	"mix_louise": {"path": MIX_DIR + "npc_louise.glb",
		"lib": WSB_LIB, "height": 1.76, "native": 1.76,
		"gender": "female", "own_idle": false, "authored": true},
	"mix_racer": {"path": MIX_DIR + "npc_racer.glb",
		"lib": WSB_LIB, "height": 1.84, "native": 1.84,
		"gender": "male", "own_idle": false, "authored": true},
	# Clean-pro wrestler batch 2026-12-28: Mixamo SWAT soldier
	# (19.5k tris, 69 bones, textures capped 1024/512, height
	# baked 1.84 m, feet y=0; Adobe Mixamo terms, raw FBX not
	# redistributed; see CREDITS.md). Cast for SWAT slots below;
	# regular police keep police_usa. Own 68-clip ready library
	# mixamo_ready_mix_swat_animations.res via enable_ready_mixamo.
	"mix_swat": {"path": MIX_DIR + "npc_swat.glb",
		"lib": WSB_LIB, "height": 1.84, "native": 1.84,
		"gender": "male", "own_idle": false, "authored": true},
	# Clean-pro Phase 2 people 2026-12-28: five more ready Mixamo
	# bodies (Adobe Mixamo terms, raw FBX not redistributed; see
	# CREDITS.md). All 65 bones, heights baked, feet y=0, textures
	# capped 1024/512, GLB 2.1-2.3 MB each. Ch15 "Swat Guy" is a
	# DIFFERENT character from mix_swat above (46.3k tris, single
	# Ch15 mesh vs 19.5k Soldier_head/body), so both are cast,
	# alternating in the SWAT slots. Own 68-clip ready libraries
	# mixamo_ready_mix_<kind>_animations.res via enable_ready_mixamo.
	"mix_joe": {"path": MIX_DIR + "npc_joe.glb",
		"lib": WSB_LIB, "height": 1.80, "native": 1.80,
		"gender": "male", "own_idle": false, "authored": true},
	"mix_sophie": {"path": MIX_DIR + "npc_sophie.glb",
		"lib": WSB_LIB, "height": 1.70, "native": 1.70,
		"gender": "female", "own_idle": false, "authored": true},
	"mix_pete": {"path": MIX_DIR + "npc_pete.glb",
		"lib": WSB_LIB, "height": 1.82, "native": 1.82,
		"gender": "male", "own_idle": false, "authored": true},
	"mix_james": {"path": MIX_DIR + "npc_james.glb",
		"lib": WSB_LIB, "height": 1.78, "native": 1.78,
		"gender": "male", "own_idle": false, "authored": true},
	"mix_swatguy": {"path": MIX_DIR + "npc_swatguy.glb",
		"lib": WSB_LIB, "height": 1.84, "native": 1.84,
		"gender": "male", "own_idle": false, "authored": true},
}

static var _scene_cache: Dictionary = {}
static var _aabb_cache: Dictionary = {}
static var _fabric_tex: ImageTexture = null
static var _rb_lib_cache: Dictionary = {}

static func _rb_library(gender: String) -> AnimationLibrary:
	var path := RB_ANIM_F if gender == "female" else RB_ANIM_M
	if not _rb_lib_cache.has(path):
		_rb_lib_cache[path] = load(path)
	return _rb_lib_cache[path]

## PROF8 WS-E: animation driver for Rocketbox (Bip01) bodies.
## Mirrors the CharacterAnimGraph call surface the ambient systems
## use (locomotion / action loop / oneshot / LOD / active) but plays
## Rocketbox's own MIT clips (walk/stroll/idle/talk/phone/wave/sit)
## on the body's AnimationPlayer. No Ara-rig clips ever reach a
## Bip01 skeleton, and no weapon/aim pose is faked: rb bodies are
## ambient people + interior staff, officers stay on the Ara rig.
class RocketboxDriver:
	extends Node
	var speed_k: float = 0.80
	var tree = null # graph-API parity (ped phase desync checks it)
	var walk_variety_clip: String = "walk"
	var _player: AnimationPlayer = null
	var _active: bool = true
	var _manual: bool = false
	var _speed: float = 0.0
	var _action: String = ""
	var _action_rate: float = 1.0
	var _current: String = ""
	var _oneshot_until: int = 0
	var _crouch: bool = false
	var _idle_clip: String = "idle_breathe"
	var _walk_clip: String = "walk"
	var _seed_value: int = 0 # PROF17 WS-D idle cycling
	var _idle_next_msec: int = 0
	var _idle_cycle: int = 0

	func setup(player: AnimationPlayer, lib: AnimationLibrary,
			seed_value: int) -> void:
		_player = player
		if _player == null:
			return
		if lib != null and not _player.has_animation_library("rb"):
			_player.add_animation_library("rb", lib)
		_player.callback_mode_process = \
			AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
		# Per-person idle/walk flavour, deterministic by seed.
		_idle_clip = ["idle_breathe", "idle_look_around",
			"idle_breathe"][absi(seed_value) % 3]
		_walk_clip = "stroll" if absi(seed_value >> 4) % 3 == 0 \
			else "walk"
		_seed_value = seed_value # PROF17 WS-D
		_idle_next_msec = Time.get_ticks_msec() + 3000 \
			+ absi(seed_value) % 4000
		walk_variety_clip = _walk_clip
		_refresh(true)

	func _map(clip: String) -> String:
		# wsb/wsd clip names from shared callers -> Rocketbox clips.
		var c := clip.get_file()
		if "Phone" in c:
			return "phone_talk"
		if "Talking" in c or "Gesture_Yes" in c:
			return "talk"
		if "Gesture_No" in c or "ShakeHands" in c:
			return "listen"
		if "Wave" in c:
			return "wave"
		if "Driving" in c or "Sit" in c:
			return "sit_chair_idle"
		if "FoldArms" in c or "Rail" in c:
			return "idle_look_around"
		if "Hit" in c or "Knock" in c:
			return "walk_stop"
		if "Death" in c or "GetUp" in c:
			return "idle_breathe"
		return _idle_clip

	func _play(clip: String, rate: float, force: bool = false) -> void:
		if _player == null or clip == "":
			return
		var full := "rb/" + clip
		if not _player.has_animation(full):
			full = "rb/idle_breathe"
			if not _player.has_animation(full):
				return
		_player.speed_scale = clampf(rate, 0.25, 2.2)
		if force or _current != full \
				or not _player.is_playing():
			_current = full
			_player.play(full, 0.25)

	func _refresh(force: bool = false) -> void:
		if not _active or _player == null:
			return
		if Time.get_ticks_msec() < _oneshot_until:
			return
		if _speed >= 0.20:
			# Walk clip native ~1.4 m/s; rate carries foot-sync.
			_play(_walk_clip, _speed / 1.4, force)
		elif _action != "":
			_play(_action, _action_rate, force)
		else:
			# PROF17 WS-D Rocketbox idle life: cycle the MIT
			# clips (breathe/look-around/listen) every 4-8 s
			# per person instead of one loop forever; crowd
			# far read was statues. Personal rate too.
			if Time.get_ticks_msec() >= _idle_next_msec:
				_idle_cycle += 1
				_idle_clip = ["idle_breathe",
					"idle_look_around", "listen",
					"idle_breathe"][
					(_idle_cycle + absi(_seed_value)) % 4]
				_idle_next_msec = Time.get_ticks_msec() \
					+ 4000 + absi(_seed_value * 7
					+ _idle_cycle * 131) % 4000
			_play(_idle_clip,
				0.90 + 0.05 * float(absi(_seed_value) % 5), force)

	func set_active(on: bool) -> void:
		_active = on
		if _player == null:
			return
		_player.active = on
		if on:
			_refresh(true)
		else:
			_player.stop()
			_current = ""

	func is_active_graph() -> bool:
		return _active

	func is_ready_graph() -> bool:
		return _player != null

	func has_clip(clip: String) -> bool:
		return _player != null and _player.has_animation(clip)

	func set_manual_lod(manual: bool) -> void:
		if manual == _manual:
			return
		_manual = manual
		if _player != null:
			_player.callback_mode_process = \
				AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL \
				if manual else \
				AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS

	func advance_lod(delta: float) -> void:
		if _player != null and _active:
			_player.advance(delta)

	func set_locomotion(speed_local: Vector2,
			_turn_rate: float = 0.0) -> void:
		_speed = speed_local.length()
		_refresh()

	func blend_position() -> Vector2:
		return Vector2(0.0, _speed)

	func reset_state(speed_local: Vector2) -> void:
		_speed = speed_local.length()
		_action = ""
		_oneshot_until = 0
		_refresh(true)

	func set_action_loop(clip: String, weight: float,
			rate: float = 1.0, _fade: float = 0.0) -> void:
		_action = _map(clip) if clip != "" and weight > 0.05 else ""
		_action_rate = rate
		_refresh()

	func set_upper_loop(clip: String, weight: float) -> void:
		# No upper-body layer on Bip01 clips; a standing aim/carry
		# request degrades to the mapped full-body idle, never T-pose.
		if _speed < 0.20:
			set_action_loop(clip, weight)

	func oneshot_full(clip: String, time_scale: float = 1.0) -> void:
		if _player == null:
			return
		var mapped := _map(clip)
		_oneshot_until = Time.get_ticks_msec() + 900
		_play(mapped, time_scale, true)

	func oneshot_upper(clip: String, time_scale: float = 1.0) -> void:
		oneshot_full(clip, time_scale)

	func set_crouch(on: bool) -> void:
		_crouch = on

	func is_crouching() -> bool:
		return _crouch

	func gait_phase() -> float:
		if _player != null and _player.is_playing():
			var a := _player.get_animation(_current)
			if a != null and a.length > 0.01:
				return fmod(_player.current_animation_position
					/ a.length, 1.0)
		return 0.0

	func gait_label() -> String:
		return "Walk" if _speed >= 0.20 else "Idle"

	func set_walk_variety(_w: String, _wn: float, _r: String = "",
			_rn: float = 0.0, _i: String = "") -> String:
		return _walk_clip

static func spec(kind: String) -> Dictionary:
	return BODIES.get(kind, BODIES["chr_m02"])

static func path_of(kind: String) -> String:
	return str(spec(kind)["path"])

static func lib_of(kind: String) -> String:
	return str(spec(kind)["lib"])

static func kind_for_path(path: String) -> String:
	for kind in BODIES:
		if str(BODIES[kind]["path"]) == path:
			return kind
	return ""

static func _scene(path: String) -> PackedScene:
	if not _scene_cache.has(path):
		_scene_cache[path] = load(path)
	return _scene_cache[path]

static func _measure_aabb(root: Node3D) -> AABB:
	var out := AABB()
	var has := false
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		var a := mi.mesh.get_aabb()
		out = a if not has else out.merge(a)
		has = true
	return out if has else AABB(Vector3(-0.3, 0, -0.3), Vector3(0.6, 1.8, 0.6))

## Build a body instance + AnimationPlayer + CharacterAnimGraph.
## Returns {node, anim_player, graph, skeleton, kind} or {} on failure.
## The graph node is added under `parent_for_graph` (must outlive the
## body; usually the NPC root). Body faces +Z natively; rotated PI so
## game forward (-Z) matches, same convention as ped/faction code.
## True when the build parent is a CrimePoliceWeaponSystem faction
## NPC of POLICE faction (enum value 3) — those callers pass the old
## "chr_c04" uniform kind from a file this round does not own, so
## the officer-body swap is resolved here, in the registry.
static func _is_police_faction_parent(parent: Node) -> bool:
	if parent == null:
		return false
	var names := {}
	for p in parent.get_property_list():
		names[str(p["name"])] = true
	return names.has("faction") and names.has("body_kind") \
		and names.has("ai_state") \
		and int(parent.get("faction")) == 3

static func build(kind: String, parent_for_graph: Node,
		speed_k: float = 0.80, rotate_y_deg: float = 180.0,
		variety_seed: int = -1, style_override: String = "") -> Dictionary:
	# PROF8 WS-E officer swap: PoliceUnitFactory officers arrive
	# with style "swat", faction police with a POLICE parent; both
	# get the authored Ara police body (same rig/clips/weapon grip
	# as the CHR uniform body they replace). Street peds, interior
	# staff and civilian drivers asking for chr_c04 are untouched.
	if kind in ["chr_c04", "chr_m02"] and style_override == "swat":
		# Clean-pro 2026-12-28: SWAT slots (PoliceUnitFactory
		# officers) get the ready Mixamo SWAT soldier; regular
		# police faction below keeps police_usa unchanged.
		# Phase 2: Ch15 Swat Guy is a second, different SWAT body;
		# alternate by seed so neighbouring officers differ.
		var swat_seed := variety_seed
		if swat_seed < 0 and parent_for_graph != null:
			swat_seed = int(parent_for_graph.get_instance_id())
		kind = "mix_swatguy" if absi(swat_seed) % 2 == 1 \
			else "mix_swat"
	elif kind in ["chr_c04", "chr_m02"] \
			and _is_police_faction_parent(parent_for_graph):
		kind = "police_usa"
	# PROF9 WS-D gang swap, resolved in the registry like the
	# officer swap: every "gang" request (faction territories,
	# turf attackers, mission/story gang givers, living-world
	# robbers) builds one of the three Ara CC0 gang bodies,
	# rotating by faction + body_variant so neighbours and
	# territories differ. Combat rig/clips/grip unchanged.
	var gang_seed := -1 # PROF21: deterministic tint/size seed
	if kind == "gang":
		var gseed := variety_seed
		var pnames := {}
		if parent_for_graph != null:
			for p in parent_for_graph.get_property_list():
				pnames[str(p["name"])] = true
		if pnames.has("faction") and pnames.has("body_variant"):
			gseed = int(parent_for_graph.get("body_variant")) \
				+ int(parent_for_graph.get("faction")) * 7
		elif gseed < 0:
			gseed = int(parent_for_graph.get_instance_id() % 100000)
		# PROF19 WS-D: licensed Mixamo cast leads the enemy
		# rotation. R18 integration trio (faction1 variants
		# 8/9/10, gseed 15/16/17) landed on ara_gangster/
		# dealer/brute -- zero Mixamo, dealer tan-red suit +
		# brute mint overalls read cartoon at chase distance.
		# New order: trio = louise/boss/gangster, census 8/10
		# Mixamo, dealer/brute retired from enemy paths, and
		# total tris DROP (boss 10k vs ara 56-70k measured).
		# mix_racer deliberately NOT in the enemy rotation:
		# wsD19 after-shot showed its authored suit is bright
		# saturated red head-to-toe -- the exact red-suit
		# cartoon defect named in R18 f135.
		# PROF21 WS-D repetition: R20 census row was louise x4 +
		# boss x4 of 10 (same tint, near-same size). Rotation is
		# now 7 long over the same three licensed bodies (census
		# gangster3/louise3/boss4, trio gseed 15/16/17 stays
		# louise/boss/gangster) and per-seed outfit tint + build
		# size below breaks the same-body clones. The other two
		# licensed Ara CC0 gang bodies (dealer/brute) were tried
		# in this rotation and REVERTED same round: loading them
		# measured +4.3 MB texture / +42.5 MB buffer residency in
		# the wsD21 harness (tex 64.06->68.40, buf 64.36->106.82)
		# against the 550 MB cap (coastal route already ~547),
		# and both read pale/lavender-cream in the row shot.
		# Phase 2 people: Joe (suit) + James join the enemy
		# rotation; 10-long, no adjacent twins, census spread
		# over 5 bodies instead of 3.
		kind = ["mix_joe", "mix_louise", "mix_boss",
			"ara_gangster", "mix_james", "mix_louise",
			"mix_boss", "mix_joe", "ara_gangster",
			"mix_james"][absi(gseed) % 10]
		gang_seed = gseed
	var sp := spec(kind)
	var packed := _scene(str(sp["path"]))
	if packed == null:
		return {}
	var inst := packed.instantiate() as Node3D
	inst.name = "Body_" + kind
	if bool(sp.get("authored", false)):
		inst.set_meta("authored_body", kind)
	if not _aabb_cache.has(kind):
		_aabb_cache[kind] = _measure_aabb(inst)
	var ab: AABB = _aabb_cache[kind]
	# Rocketbox AABB is bind-pose fiction (+/-1 m); its feet are at
	# y=0 at native scale, so scale by measured native height.
	var s := float(sp["height"]) / maxf(ab.size.y, 0.001)
	if sp.has("native"):
		s = float(sp["height"]) / float(sp["native"])
	# PROF7 WS-C build variety: same-mesh neighbours (gang trio in the
	# clip) read as clones at one height/width. Deterministic per-seed
	# height 0.97-1.03 / bulk 0.96-1.04 breaks the clone read without
	# touching rig, clips or foot planting (<=3% stride change).
	var seed0 := variety_seed
	if gang_seed >= 0:
		seed0 = gang_seed # PROF21 neighbours differ by variant
	if seed0 < 0:
		seed0 = int(parent_for_graph.get_instance_id() % 100000) * 31 \
				+ absi(hash(kind)) % 997
	# PROF21 WS-D: hash the seed first -- gang seeds are small
	# (variant+faction*7), so raw shifts gave nearly every enemy
	# h=0.97-0.98/w=0.96 (measured clones in the R21 before
	# census). Enemy bodies also get a wider build range.
	var hs := absi((seed0 * 1103515245 + 12345) >> 8)
	var h_mul := 0.97 + float(hs % 7) * 0.01
	var w_mul := 0.96 + float((hs >> 4) % 9) * 0.01
	if kind.begins_with("mix_") or kind.begins_with("ara_"):
		h_mul = 0.95 + float(hs % 10) * 0.01 # 0.95-1.04
		w_mul = 0.93 + float((hs >> 4) % 14) * 0.01 # 0.93-1.06
	if kind == "mix_boss":
		# PROF22 WS-D: Boss is already the bulkiest body (1.86 m,
		# wide authored build); R21 f186 he loomed large at the
		# right frame edge. Cap his build range (h 0.95-1.01,
		# w 0.93-1.00) so no seed makes a 1.93 m-wide outlier;
		# variety kept, other bodies untouched, no memory change.
		h_mul = 0.95 + float(hs % 7) * 0.01
		w_mul = 0.93 + float((hs >> 4) % 8) * 0.01
	inst.scale = Vector3(s * w_mul, s * h_mul, s * w_mul)
	inst.rotation_degrees.y = rotate_y_deg
	inst.position.y = 0.0 if sp.has("native") \
		else -ab.position.y * s * h_mul
	var skeleton: Skeleton3D = null
	var player: AnimationPlayer = null
	for n in inst.find_children("*", "Skeleton3D", true, false):
		skeleton = n as Skeleton3D
		break
	for n in inst.find_children("*", "AnimationPlayer", true, false):
		player = n as AnimationPlayer
		break
	if player == null:
		# MH GLBs ship no clips; graph drives the retarget library.
		player = AnimationPlayer.new()
		player.name = "AnimationPlayer"
		inst.add_child(player)
		player.root_node = player.get_path_to(inst)
	var graph
	if kind.begins_with("rb_"):
		# Rocketbox Bip01 body: own MIT clips via RocketboxDriver.
		graph = RocketboxDriver.new()
		graph.name = "BodyAnimGraph"
		graph.speed_k = speed_k
		parent_for_graph.add_child(graph)
		var rseed := variety_seed
		if rseed < 0:
			rseed = int(parent_for_graph.get_instance_id() % 100000) \
				* 31 + absi(hash(kind)) % 997
		graph.setup(player,
			_rb_library(str(sp.get("gender", "male"))), rseed)
	else:
		graph = _AnimGraph.new()
		graph.name = "BodyAnimGraph"
		parent_for_graph.add_child(graph)
		var idle_clip := "Idle" if bool(sp["own_idle"]) \
			else "wsb/Idle_Loop"
		# Integration: NPC graphs opt into WS-D turn-in-place clips,
		# and every built body gets a gait/idle variety assignment
		# (female mocap for Emma/Laura, casual/hurry/sad/... for
		# males, SWAT gait for officers via style_override) instead
		# of one shared walk.
		graph.setup(inst, player, speed_k, idle_clip, "wsb/Walk_Loop",
			str(sp["lib"]), [], true)
		# PROF20 WS-D: ready Mixamo clips for every Ara-rig
		# people path, not only mix_ bodies. wsD20 census: the
		# downloaded mix_boss Walk resolves 43/43 tracks on the
		# Ara rig (ara_gangster/police_usa/chr_m02/chr_c04),
		# while those paths still walked wsd variety gaits
		# (hurry/casual). No new download: same licensed Adobe
		# Mixamo library already on disk (CREDITS.md), mix_boss
		# bake for non-mix Ara bodies (heights 1.75-1.88 m vs
		# boss 1.86, lineup-checked standing, feet planted).
		# MakeHuman bodies (emma/laura/mission/gang base) are
		# EXCLUDED: their bone names also resolve 43/43, but the
		# wsD20 after lineup showed the mission body collapsed
		# on the ground (boss hips-height bake vs MH skeleton
		# scale) -- they keep their ready mh/wsd clips until a
		# per-rig Mixamo bake exists. Rocketbox crowd keeps its
		# own MIT clips (0/43 tracks, Bip01 rig). Special-role
		# styles keep their ready wsd clips: swat
		# (PoliceUnitFactory officers), limp/carry/drunk/zombie.
		if (kind.begins_with("mix_") or kind.begins_with("ara_")
				or kind in ["police_usa", "chr_m02", "chr_c04"]) \
				and (style_override not in ["swat", "limp",
				"carry", "drunk", "zombie"]
				or kind == "mix_swat"):
			graph.enable_ready_mixamo(
				"res://Assets/Animation/mixamo_ready_%s_animations.res"
				% (kind if kind.begins_with("mix_") else "mix_boss"))
	var vseed := variety_seed
	if vseed < 0:
		vseed = int(parent_for_graph.get_instance_id() % 100000) * 31 \
				+ absi(hash(kind)) % 997
	apply_variety(graph, vseed, str(sp.get("gender", "male")),
			style_override)
	# PROF7 WS-C: people cast real shadows (hero/vehicles already
	# did; unshadowed NPCs floated = cartoon read). Low tier keeps
	# them off for the shadow-atlas budget; Medium/High cast.
	var cast := GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if parent_for_graph.is_inside_tree():
		var settings = parent_for_graph.get_tree() \
			.get_first_node_in_group("settings")
		if settings != null and int(settings.get("current_level")) == 0:
			cast = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for n in inst.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		mi.cast_shadow = cast
		# Phase 4 draw calls: teeth/tongue/eyes/brows/lashes cast no
		# readable shadow at any distance; keep them out of both
		# shadow cascades. The parts themselves render unchanged.
		var pn := mi.name.to_lower()
		for k in ["teeth", "tongue", "eyebrow", "eyelash", "eyes", "eye_"]:
			if k in pn:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				break
	if bool(sp.get("authored", false)):
		_authored_tint(inst, kind, seed0) # PROF21 per-seed tint
		_distance_lift(inst)
	return {"node": inst, "anim_player": player, "graph": graph,
		"skeleton": skeleton, "kind": kind}

## WS-D variety on an already-built graph (also used by ped systems
## per spawn). style_override: "swat" (officers), "limp" (injured /
## patient), "carry" (shopper with bags), "drunk" (bar patrons),
## "zombie" (Port Umbra). Empty = seeded personality variety.
static func apply_variety(graph, seed_value: int, gender: String,
		style_override: String = "") -> Dictionary:
	if graph is RocketboxDriver:
		# Rocketbox bodies keep their own clips; report the gait
		# the driver will actually play (ped speed maths uses it).
		return {"walk": graph.walk_variety_clip, "walk_native": 1.4,
			"run": graph.walk_variety_clip, "run_native": 2.6,
			"idle": "idle_breathe", "speed_mul": 1.0,
			"style": "rocketbox"}
	if graph != null and graph.get("ready_mixamo") == true:
		# READY-ANIM: no limp/sad/drunk/hurry variety on Mixamo
		# people — pure downloaded Walking/Running/Breathing Idle
		# at natural ground speed.
		return {"walk": "mix/Walk", "walk_native": 1.67,
			"run": "mix/Run", "run_native": 4.44,
			"idle": "mix/Idle", "speed_mul": 1.0,
			"style": "mixamo_ready"}
	var v: Dictionary = _Life.walk_variety(seed_value, gender)
	match style_override:
		"swat":
			v = {"walk": "wsd/Walk_Swat_Loop", "walk_native": 1.28,
				"run": "wsd/Run_Swat_Loop", "run_native": 2.50,
				"idle": "wsd/Idle_Neutral_Loop", "speed_mul": 1.05,
				"style": "swat"}
		"limp":
			v["walk"] = "wsd/Walk_Limp_Loop"; v["walk_native"] = 1.15
			v["speed_mul"] = 0.62; v["style"] = "limp"
		"carry":
			v["walk"] = "wsd/Walk_Carry_Loop"; v["walk_native"] = 1.03
			v["speed_mul"] = 0.82; v["style"] = "carry"
		"drunk":
			v["walk"] = "wsd/Walk_Drunk_Loop"; v["walk_native"] = 1.88
			v["speed_mul"] = 0.88; v["style"] = "drunk"
		"zombie":
			v = {"walk": "wsd/Walk_Zombie_Loop", "walk_native": 1.52,
				"run": "wsd/Walk_Zombie_Loop", "run_native": 1.52,
				"idle": "wsd/Idle_Zombie_Loop", "speed_mul": 0.80,
				"style": "zombie"}
	if graph != null and graph.has_method("set_walk_variety"):
		graph.set_walk_variety(str(v["walk"]), float(v["walk_native"]),
				str(v["run"]), float(v["run_native"]), str(v["idle"]))
	return v

## PROF7 WS-C: pull a colour toward its luminance (desaturate).
## Every dresser palette in the game (ped pool, gang, drivers,
## mission/story/living-world) was authored as saturated primaries;
## muting centrally in dress() fixes every actor path at once,
## including callers that pass >1.0 skin multipliers.
static func _muted(c: Color, amt: float) -> Color:
	var lum := 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
	return c.lerp(Color(lum, lum, lum, c.a), amt)

## Shared procedural cloth: woven threads + fibre noise + soft
## large-scale mottling (folds/dirt read at clip distance instead of
## the old flat 2-px checker, which rendered as solid plastic).
## One 256x256 texture for every dressed body (~0.26 MB with mips).
static func fabric() -> ImageTexture:
	if _fabric_tex == null:
		var img := Image.create(256, 256, true, Image.FORMAT_RGB8)
		for y in 256:
			for x in 256:
				var weave := 0.035 * sin(float(x) * PI * 0.5) \
					+ 0.035 * sin(float(y) * PI * 0.5)
				var mottle := 0.045 * sin(float(x) * 0.049 \
						+ sin(float(y) * 0.031) * 2.1) \
					+ 0.035 * sin(float(y) * 0.073 \
						+ sin(float(x) * 0.021) * 1.7)
				var n := float(absi(hash(Vector2i(x, y))) % 100) \
					/ 100.0
				var v := clampf(0.905 + weave + mottle \
					+ (n - 0.5) * 0.055, 0.72, 1.0)
				img.set_pixel(x, y, Color(v, v, v))
		img.generate_mipmaps()
		_fabric_tex = ImageTexture.create_from_image(img)
	return _fabric_tex



## PROF9 WS-D authored outfit correction, PROF16 WS-D re-measured:
## the hue lives in the authored TEXTURE, so a mild albedo tint
## cannot fix it (prof15 clip: centre enemy still bright blue
## overalls, dealer purple-pink suit). Measured texture averages
## (wsD16 harness dump): brute Outfit tex (0.259,0.339,0.451)
## saturated blue; dealer Suit tex (0.874,0.693,0.713) pink,
## Resort tex (0.699,0.724,0.678); gangster Jeans tex
## (0.211,0.342,0.499) bright blue denim. Multipliers below are
## solved so albedo x texture lands on natural cloth (before the
## x1.12 distance lift): brute -> warm olive-khaki workwear
## ~(0.30,0.30,0.23), dealer suit -> warm taupe ~(0.38,0.33,0.27)
## with olive resort shirt, gangster -> muted denim
## ~(0.25,0.35,0.39). rb_female3's photographic top is saturated
## magenta in the crowd lineup; a mild warm-grey multiply mutes
## it toward dusty rose-brown without repainting the outfit.
## Police navy is a justified uniform colour, untouched.
static func _authored_tint(root_node: Node, kind: String,
		seed_value: int = 0) -> void:
	var mul := Color.WHITE
	var keys: Array = []
	# PROF21 WS-D per-person outfit tint: same licensed body,
	# different muted outfit colour per seed (single-atlas mats
	# share the multiply with the face, so channel spread stays
	# modest). Index 0 of each palette = the R19/R16 tuned value.
	var hs := absi((seed_value * 1103515245 + 12345) >> 8)
	var vi := hs % 5
	if kind == "ara_dealer":
		mul = [Color(0.39, 0.43, 0.35), Color(0.44, 0.40, 0.34),
			Color(0.36, 0.42, 0.44), Color(0.46, 0.38, 0.36),
			Color(0.40, 0.44, 0.38)][vi]
		keys = ["suit", "resort"]
	elif kind == "ara_brute":
		mul = [Color(1.02, 0.60, 0.28), # PROF16 v3 base
			Color(0.88, 0.62, 0.40), Color(0.96, 0.70, 0.34),
			Color(0.80, 0.66, 0.46), Color(1.06, 0.56, 0.36)][vi]
		keys = ["outfit"]
	elif kind == "ara_gangster":
		# All variants keep the warm mute (b << r): a neutral or
		# blue-boosting multiply brought back saturated royal
		# denim in the first wsD21 row shot.
		mul = [Color(1.08, 0.80, 0.50), # PROF16 v3 base jeans
			Color(0.95, 0.78, 0.58), Color(1.16, 0.88, 0.55),
			Color(0.88, 0.72, 0.48), Color(1.02, 0.70, 0.42)][vi]
		keys = ["jeans"]
	elif kind == "mix_boss":
		# PROF19 WS-D: authored yellow trousers + red shirt read
		# cartoon saturated in wsD19 trio/census shots; warm mute
		# toward tan/rust (single-atlas mats, face shares the
		# multiply so keep it mild). PROF21: tan/olive/slate/
		# burgundy/charcoal variants per person.
		# PROF22 WS-D: palette darkened/desaturated one step --
		# R21 f186 + wsD22 boss_row before: every variant still
		# read maroon shirt + saturated tan/yellow trousers and
		# dominated the frame edge. Channel spread narrowed so
		# the authored yellow trousers land grey-brown/olive/
		# slate instead of orange-tan (face shares the multiply,
		# kept mild enough to stay natural in shadow).
		# PROF23 WS-D: harness BOSSSURF dump proved the Boss is
		# NOT one atlas surface -- Jacket/Pants/Head/Hat/Arms/
		# Shoes are separate named geos, so the R22 single mild
		# multiply (kept weak to spare the face) left the yellow
		# trousers saturated tan in every variant (neutral
		# multiply cannot desaturate). Per-part multiplies below
		# in the loop: Pants get a blue-boosted multiply that
		# actually neutralises yellow, Jacket a muted variant,
		# Head/Arms near-neutral skin, teeth/eyes/cigar skipped.
		mul = [Color(0.56, 0.54, 0.51), # fallback if renamed
			Color(0.50, 0.56, 0.47), Color(0.50, 0.55, 0.64),
			Color(0.46, 0.43, 0.47), Color(0.50, 0.49, 0.48)][vi]
		keys = ["bossmat"]
	elif kind == "mix_racer":
		# PROF19 WS-D: bright red racing suit -> deep maroon if
		# this body is ever cast again (out of enemy rotation).
		mul = Color(0.60, 0.56, 0.60)
		keys = ["racermat"]
	elif kind == "mix_louise":
		# PROF21 WS-D: navy/teal-slate/plum/olive-grey/charcoal-
		# blue suit variants (R20 row: 4 identical royal-blue
		# suits). Base navy also deepened vs R19 0.92/0.92/0.96.
		mul = [Color(0.78, 0.82, 0.98), Color(0.70, 0.90, 0.90),
			Color(0.92, 0.74, 0.88), Color(0.80, 0.88, 0.70),
			Color(0.66, 0.72, 0.86)][vi]
		keys = ["louisemat"]
	elif kind in ["mix_joe", "mix_sophie", "mix_pete", "mix_james"]:
		# PHASE7 people variety: these ready Mixamo bodies had NO
		# per-person variant (identical outfit every spawn, unlike
		# boss/louise). Per-part multiplies below separate suit/
		# cloth/shirt/pants colours per seed; face/hair/eyes keep
		# near-neutral so identity stays natural. No new download.
		mul = Color.WHITE # fallback; part_mul carries the variant
		keys = ["joemat", "sophiemat", "petemat", "jamesmat"]
	elif kind == "rb_female3":
		mul = Color(0.80, 0.78, 0.60) # PROF16 v2 purple top -> mauve
		keys = ["body"]
	else:
		return
	for n in root_node.find_children("*", "MeshInstance3D", true, false):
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
			var hit := false
			for k in keys:
				if k in mname:
					hit = true
			if not hit:
				continue
			var part_mul := mul
			if kind in ["mix_joe", "mix_sophie", "mix_pete", "mix_james"]:
				var pn := mi.name.to_lower()
				# PHASE15 people variety round 2: 8 outfit palettes
				# (was 5, neighbours repeated) -- rust/olive/mustard/
				# slate/burgundy/teal/cream/charcoal tops, distinct
				# bottoms/shoes/skin-hair per seed.
				var vi8 := hs % 8
				if "body" in pn or "head" in pn or "hair" in pn or "eye" in pn or "lash" in pn or "teeth" in pn:
					part_mul = [Color(1.0, 1.0, 1.0), Color(0.94, 0.88, 0.80), Color(0.86, 0.74, 0.62), Color(1.03, 0.99, 0.94), Color(0.90, 0.82, 0.74), Color(0.78, 0.66, 0.54), Color(0.97, 0.90, 0.82), Color(0.88, 0.78, 0.68)][vi8]
				elif "pants" in pn or "bottom" in pn:
					part_mul = [Color(0.72, 0.78, 1.05), Color(0.95, 0.88, 0.72), Color(0.62, 0.72, 0.62), Color(0.80, 0.72, 0.88), Color(0.58, 0.62, 0.72), Color(0.88, 0.80, 0.66), Color(0.66, 0.74, 0.84), Color(0.52, 0.54, 0.58)][vi8]
				elif "shoe" in pn or "boot" in pn or "sneaker" in pn or "heel" in pn or "sock" in pn:
					part_mul = [Color(0.85, 0.85, 0.85), Color(1.05, 0.92, 0.78), Color(0.62, 0.58, 0.55), Color(0.95, 0.80, 0.72), Color(0.72, 0.76, 0.85), Color(0.90, 0.70, 0.55), Color(1.0, 1.0, 0.96), Color(0.45, 0.45, 0.48)][vi8]
				else:
					part_mul = [Color(1.10, 0.72, 0.55), Color(0.72, 0.95, 0.92), Color(1.08, 0.88, 0.55), Color(0.70, 0.80, 0.98), Color(0.98, 0.62, 0.68), Color(0.62, 0.88, 0.78), Color(1.06, 1.0, 0.88), Color(0.60, 0.62, 0.68)][vi8]
			if kind == "mix_boss":
				var nname := mi.name.to_lower()
				if "pants" in nname:
					part_mul = [Color(0.34, 0.42, 0.74),
						Color(0.36, 0.48, 0.58),
						Color(0.30, 0.40, 0.80),
						Color(0.30, 0.36, 0.58),
						Color(0.40, 0.44, 0.62)][vi]
				elif "jacket" in nname:
					# PROF24 WS-D: jacket still maroon + hat pale straw near
					# camera (R23 f169-188). Red cut harder, g/b kept:
					# maroon lands muted slate/olive/charcoal, no size change.
					# PROF25 WS-D: R24 row read as 10 identical near-black
					# jackets (5 variants collapsed in shadow). Red stays
					# cut (no maroon return); g/b lifted unevenly per
					# variant so slate/olive/steel/charcoal/sage separate.
					part_mul = [Color(0.34, 0.60, 0.76),
						Color(0.36, 0.70, 0.50),
						Color(0.30, 0.56, 0.90),
						Color(0.30, 0.50, 0.58),
						Color(0.42, 0.60, 0.52)][vi]
				elif "head" in nname or "arms" in nname:
					part_mul = Color(0.94, 0.90, 0.86)
				elif "hat" in nname:
					# PROF24 WS-D: pale straw hat darkened/cooled one step.
					# PROF25 WS-D: hat was one identical tone on every
					# variant (same silhouette stamp); muted per-variant
					# slate/olive/blue-grey/charcoal/warm-grey, still dark.
					part_mul = [Color(0.38, 0.44, 0.52),
						Color(0.42, 0.48, 0.36),
						Color(0.34, 0.40, 0.54),
						Color(0.36, 0.38, 0.38),
						Color(0.46, 0.44, 0.38)][vi]
				elif "shoes" in nname:
					part_mul = Color(0.45, 0.44, 0.44)
				elif "teeth" in nname or "eye" in nname \
						or "cigar" in nname:
					continue
			var dup := (base as StandardMaterial3D).duplicate() \
				as StandardMaterial3D
			dup.albedo_color = dup.albedo_color * part_mul
			mi.set_surface_override_material(surf, dup)

## PROF9 WS-D distant-people readability (Ashraf clip: distant
## people = small dark silhouettes / black blobs). Root causes:
## photographic dark clothes on the shadow/backlit side under a
## 0.68-opacity sun shadow + ACES, at 20-60 m where a person is
## 20-60 px. Fix on the body materials themselves (every spawner
## path, no environment change): albedo lifted x1.12, plastic
## specular capped, and a faint texture-shaped emission
## (emission_texture = albedo texture, energy 0.07) that acts as
## ambient bounce on the shadow side without flattening the
## photographic detail or glowing at close range. Hair/eye/teeth/
## opacity-card surfaces are skipped (alpha cards would halo).
static func _distance_lift(root_node: Node) -> void:
	for n in root_node.find_children("*", "MeshInstance3D", true, false):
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
			for k in ["opacity", "eye", "hair", "teeth", "tongue",
					"eyebrow", "eyelash", "lens", "glass"]:
				if k in mname:
					skip = true
			if skip:
				continue
			var dup := (base as StandardMaterial3D).duplicate() \
				as StandardMaterial3D
			dup.albedo_color = dup.albedo_color * Color(1.16, 1.15, 1.13) # PHASE7 far readability
			dup.roughness = maxf(dup.roughness, 0.72)
			dup.metallic_specular = minf(dup.metallic_specular, 0.28)
			dup.emission_enabled = true
			dup.emission = dup.albedo_color
			dup.emission_texture = dup.albedo_texture
			dup.emission_energy_multiplier = 0.13 # PHASE15 shadow-side bounce (was 0.10; people read dark at 20-40m)
			mi.set_surface_override_material(surf, dup)

## Outfit/skin/hair tint by material-name keys (shared dresser core).
## top/bottom replace cloth albedo with procedural fabric so the
## colour reads true; skin/hair multiply the photo/grey detail maps.
##
## PROF7 WS-C realistic-look pass (Ashraf: people cartoon/orange):
## root cause was compounding saturation — GLB skin baseColorFactor
## (e.g. gang 0.62/0.32/0.20 linear, Emma 1.05/0.52/0.30) x grey
## detail map x dresser skin multipliers up to 1.30/1.15/1.00, cloth
## as flat saturated colour at default 0.5 specular (plastic sheen),
## hair as flat near-black at roughness 0.48 (glossy helmet). Now:
## every colour is desaturated toward luminance, skin multipliers
## are clamped <=1.02, cloth is matte woven fabric, hair/skin lose
## the plastic specular. Identity/variety (which colour, which
## skin tone) is preserved; only saturation/gloss come down.
static func dress(root_node: Node, top: Color, bottom: Color,
		skin: Color, hair: Color, shoe := Color(0.16, 0.15, 0.16)) -> void:
	# PROF8 WS-E: authored realistic bodies (Ara police uniform,
	# Rocketbox photographic clothes) are never repainted by the
	# palette dresser — their material names would otherwise match
	# the shirt/uniform/skin keys and flatten to solid colour.
	if root_node.has_meta("authored_body"):
		return
	var top_c := _muted(top, 0.10) # COLOR saturated clothes
	var bottom_c := _muted(bottom, 0.08)
	var skin_mul := _muted(Color(minf(skin.r, 1.02),
		minf(skin.g, 1.0), minf(skin.b, 1.0)), 0.12) # COLORFIX living skin
	var hair_c := _muted(Color(minf(hair.r, 1.0),
		minf(hair.g, 1.0), minf(hair.b, 1.0)), 0.18)
	# Lift near-black hair off the helmet read (sun rim needs a
	# mid-tone to land on); blonde/grey hair is untouched.
	var hair_lum := 0.299 * hair_c.r + 0.587 * hair_c.g \
		+ 0.114 * hair_c.b
	if hair_lum < 0.20:
		hair_c = hair_c.lerp(Color(0.30, 0.26, 0.23), 0.38)
	for n in root_node.find_children("*", "MeshInstance3D", true, false):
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
			var dup := (base as StandardMaterial3D).duplicate() \
				as StandardMaterial3D
			if _is_top(mname):
				dup.albedo_texture = fabric()
				dup.texture_repeat = 1 # TEXTURE_REPEAT_ENABLED
				dup.uv1_scale = Vector3(3.0, 3.0, 1.0)
				dup.albedo_color = top_c
				dup.roughness = 0.94
				dup.metallic_specular = 0.16
				if dup.normal_texture != null:
					dup.normal_scale = 0.45
			elif _is_bottom(mname):
				dup.albedo_texture = fabric()
				dup.texture_repeat = 1 # TEXTURE_REPEAT_ENABLED
				dup.uv1_scale = Vector3(3.0, 3.0, 1.0)
				dup.albedo_color = bottom_c
				dup.roughness = 0.95
				dup.metallic_specular = 0.15
				if dup.normal_texture != null:
					dup.normal_scale = 0.45
			elif _is_shoe(mname):
				dup.albedo_texture = fabric()
				dup.albedo_color = _muted(shoe, 0.25)
				dup.roughness = 0.68
				dup.metallic_specular = 0.30
			elif "skin" in mname:
				dup.albedo_color = _muted(dup.albedo_color, 0.12) \
					* skin_mul
				dup.roughness = 0.64
				dup.metallic_specular = 0.30
			elif "hair" in mname:
				dup.albedo_color = hair_c
				dup.roughness = 0.66
				dup.metallic_specular = 0.32
			elif "eyebrow" in mname or "beard" in mname \
					or "eyelash" in mname:
				dup.albedo_color = _muted(hair_c, 0.10)
				dup.roughness = 0.72
				dup.metallic_specular = 0.25
			elif "button" in mname:
				dup.albedo_color = _muted(dup.albedo_color, 0.35)
				dup.roughness = 0.52
				dup.metallic_specular = 0.30
			else:
				continue
			# PROF9 WS-D: same distant-readability bounce as
			# _distance_lift for dressed (non-authored) bodies;
			# hair/brow/beard stay emission-free (alpha cards).
			if _is_top(mname) or _is_bottom(mname) \
					or _is_shoe(mname) or "skin" in mname:
				dup.emission_enabled = true
				dup.emission = dup.albedo_color
				dup.emission_texture = dup.albedo_texture
				dup.emission_energy_multiplier = 0.055
			else:
				dup.emission_enabled = false
			mi.set_surface_override_material(surf, dup)

static func _is_top(mname: String) -> bool:
	for k in ["shirt", "uniform", "resort", "fitted", "sleeve",
			"collar", "pocket"]:
		if k in mname:
			return true
	return false

static func _is_bottom(mname: String) -> bool:
	for k in ["trousers", "shorts", "waistband", "stitching", "creases"]:
		if k in mname:
			return true
	return false

static func _is_shoe(mname: String) -> bool:
	for k in ["loafer", "shoes", "boot", "sneaker", "horsebit"]:
		if k in mname:
			return true
	return false

static func find_skeleton(root_node: Node) -> Skeleton3D:
	for n in root_node.find_children("*", "Skeleton3D", true, false):
		return n as Skeleton3D
	return null

static func head_bone(skeleton: Skeleton3D) -> String:
	if skeleton == null:
		return ""
	if skeleton.find_bone("Head") >= 0:
		return "Head"
	for i in range(skeleton.get_bone_count()):
		var bn := skeleton.get_bone_name(i)
		var low := bn.to_lower()
		if "head" in low and "top" not in low and "end" not in low:
			return bn
	return ""

## Bone-attached cap (Ara/MH bone space: +Y up, +Z front — same
## placement as pedestrian/interior caps, screenshot-verified).
static func add_cap(skeleton: Skeleton3D, col: Color,
		node_name := "BodyCap") -> void:
	# PROF9 WS-D: the Ara gangster wears an authored cap and the
	# dealer hair+aviators; dressers must not stack in-house
	# headwear on either (lineup: cap read as a bowler hat).
	var anc: Node = skeleton
	while anc != null:
		if anc.has_meta("authored_body") \
				and (str(anc.get_meta("authored_body")) in \
				["ara_gangster", "ara_dealer"]
				or str(anc.get_meta("authored_body")) \
					.begins_with("mix_")):
			return
		anc = anc.get_parent()
	var hb := head_bone(skeleton)
	if hb == "":
		return
	var attach := BoneAttachment3D.new()
	attach.name = node_name
	attach.bone_name = hb
	skeleton.add_child(attach)
	var cloth := StandardMaterial3D.new()
	cloth.albedo_texture = fabric()
	cloth.albedo_color = _muted(col, 0.10) # COLOR
	cloth.roughness = 0.94
	cloth.metallic_specular = 0.14
	var dome := SphereMesh.new()
	dome.radius = 0.118
	dome.height = 0.236
	dome.radial_segments = 16
	dome.rings = 8
	dome.is_hemisphere = true
	var cap := MeshInstance3D.new()
	cap.name = "CapDome"
	cap.mesh = dome
	cap.material_override = cloth
	cap.position = Vector3(0, 0.112, -0.008)
	cap.scale = Vector3(0.94, 0.78, 1.0)
	cap.rotation.x = -0.10
	cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cap.visibility_range_end = 70.0
	attach.add_child(cap)
	var brim_m := CylinderMesh.new()
	brim_m.top_radius = 0.095
	brim_m.bottom_radius = 0.095
	brim_m.height = 0.012
	brim_m.radial_segments = 16
	var brim := MeshInstance3D.new()
	brim.name = "CapBrim"
	brim.mesh = brim_m
	brim.material_override = cloth
	brim.position = Vector3(0, 0.100, 0.128)
	brim.scale = Vector3(1.0, 1.0, 1.45)
	brim.rotation.x = 0.16
	brim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	brim.visibility_range_end = 70.0
	attach.add_child(brim)

## Bandana variant for gang members (forehead band, gang colour).
static func add_bandana(skeleton: Skeleton3D, col: Color) -> void:
	# PROF9 WS-D: the Ara gangster wears an authored cap and the
	# dealer hair+aviators; dressers must not stack in-house
	# headwear on either (lineup: cap read as a bowler hat).
	var anc: Node = skeleton
	while anc != null:
		if anc.has_meta("authored_body") \
				and (str(anc.get_meta("authored_body")) in \
				["ara_gangster", "ara_dealer"]
				or str(anc.get_meta("authored_body")) \
					.begins_with("mix_")):
			return
		anc = anc.get_parent()
	var hb := head_bone(skeleton)
	if hb == "":
		return
	var attach := BoneAttachment3D.new()
	attach.name = "BodyBandana"
	attach.bone_name = hb
	skeleton.add_child(attach)
	var cloth := StandardMaterial3D.new()
	cloth.albedo_texture = fabric()
	cloth.albedo_color = _muted(col, 0.45)
	cloth.roughness = 0.94
	cloth.metallic_specular = 0.14
	var band_m := CylinderMesh.new()
	band_m.top_radius = 0.112
	band_m.bottom_radius = 0.115
	band_m.height = 0.045
	band_m.radial_segments = 16
	var band := MeshInstance3D.new()
	band.name = "Bandana"
	band.mesh = band_m
	band.material_override = cloth
	band.position = Vector3(0, 0.105, -0.004)
	band.scale = Vector3(1.0, 1.0, 1.08)
	band.rotation.x = -0.06
	band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	band.visibility_range_end = 70.0
	attach.add_child(band)

## Police uniform dressing on a CHR body: navy uniform shirt/trousers,
## skin/hair variety, cap + fitted vest + POLICE chest/back patches.
## Vest is a flattened, torso-hugging shell on Spine2 (not a root
## box): follows the animation, reads as body armour at play distance.
static func dress_officer(built: Dictionary, variant: int) -> void:
	var node: Node3D = built["node"]
	# PROF8 WS-E: authored officer bodies keep their uniform.
	# Ara police gets only a subtle per-variant multiply tint on
	# skin/shirt (texture, badge, belt, epaulettes untouched; no
	# in-house cap/vest/POLICE patch over the authored kit).
	# Rocketbox police/SWAT are fully authored: nothing to add.
	if str(built.get("kind", "")) == "police_usa":
		var skin_tints := [Color(1.0, 1.0, 1.0),
			Color(0.94, 0.86, 0.78), Color(0.84, 0.70, 0.60),
			Color(1.04, 1.0, 0.96)]
		var shirt_tints := [Color(1.0, 1.0, 1.0),
			Color(0.94, 0.96, 1.0), Color(0.90, 0.93, 0.98), # PROF16 no blue boost
			Color(1.02, 1.02, 1.0)]
		for n in node.find_children("*", "MeshInstance3D", true, false):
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
				var tint := Color.WHITE
				if mname == "skin":
					tint = skin_tints[variant % skin_tints.size()]
				elif "uniform shirt" in mname:
					tint = shirt_tints[variant % shirt_tints.size()]
				else:
					continue
				var dup := (base as StandardMaterial3D).duplicate() \
					as StandardMaterial3D
				dup.albedo_color = dup.albedo_color * tint
				dup.roughness = maxf(dup.roughness, 0.62)
				dup.metallic_specular = minf(dup.metallic_specular, 0.32)
				mi.set_surface_override_material(surf, dup)
		return
	if str(built.get("kind", "")).begins_with("rb_"):
		return
	# Clean-pro 2026-12-28: Mixamo SWAT kit is fully authored
	# (helmet/vest/uniform); no in-house cap/vest/POLICE labels.
	if str(built.get("kind", "")) in ["mix_swat", "mix_swatguy"]:
		return
	var skins := [Color(1.0, 1.0, 1.0), Color(0.92, 0.80, 0.68),
		Color(0.78, 0.60, 0.46), Color(1.0, 0.98, 0.94)]
	var hairs := [Color(0.16, 0.12, 0.10), Color(0.38, 0.24, 0.14),
		Color(0.62, 0.62, 0.64), Color(0.10, 0.09, 0.09)]
	var navy := Color(0.10, 0.16, 0.34) if variant % 2 == 0 \
		else Color(0.13, 0.20, 0.40)
	dress(node, navy, Color(0.09, 0.12, 0.24),
		skins[variant % skins.size()], hairs[variant % hairs.size()],
		Color(0.08, 0.08, 0.09))
	var skeleton: Skeleton3D = built["skeleton"]
	add_cap(skeleton, Color(0.08, 0.12, 0.28), "OfficerCap")
	if skeleton == null or skeleton.find_bone("Spine2") < 0:
		return
	var attach := BoneAttachment3D.new()
	attach.name = "OfficerVest"
	attach.bone_name = "Spine2"
	skeleton.add_child(attach)
	var vest_mat := StandardMaterial3D.new()
	vest_mat.albedo_texture = fabric()
	vest_mat.albedo_color = Color(0.13, 0.14, 0.17)
	vest_mat.roughness = 0.82
	vest_mat.metallic_specular = 0.20
	var vest_m := BoxMesh.new()
	vest_m.size = Vector3(0.40, 0.46, 0.27)
	var vest := MeshInstance3D.new()
	vest.name = "Vest"
	vest.mesh = vest_m
	vest.material_override = vest_mat
	vest.position = Vector3(0, -0.06, 0.01)
	vest.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	vest.visibility_range_end = 70.0
	attach.add_child(vest)
	for spec2 in [[0.145, 0.0], [-0.145, PI]]:
		var lbl := Label3D.new()
		lbl.text = "POLICE"
		lbl.font_size = 64
		lbl.pixel_size = 0.0016
		lbl.modulate = Color(0.95, 0.96, 1.0)
		lbl.outline_size = 6
		lbl.outline_modulate = Color(0, 0, 0, 0.7)
		lbl.position = Vector3(0, 0.02, spec2[0])
		lbl.rotation.y = spec2[1]
		lbl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lbl.visibility_range_end = 45.0
		attach.add_child(lbl)
