extends Node3D
## Program 5 / Item 3 — fighting realism (Ashraf: "   ").
##
## What was wrong before: damage + sound + hitmarker resolved INSTANTLY
## at button press (before the fist travelled), the swing was one
## symmetric sin() envelope with no wind-up / snap / hold / recovery,
## the torso twisted AWAY from the punch, whiffs played a contact
## sound (the hit flag was passed as play_punch's `heavy` arg), peds
## teleported 0.3 m and snapped flat on KO, and enemies stood still
## dealing instant metronome damage with no visible swing.
##
## This system owns the whole melee feel, layered procedurally on the
## existing rig (only Idle/Walk/Run clips exist):
##  - Strike timeline per blow: wind-up (anticipation, weight loads
##    back) -> strike (fast extension, hips->shoulders->arm chain) ->
##    contact frame (damage/sound/hit-stop/shake resolve HERE, never
##    at press) -> brief hold -> recovery back to guard. Input during
##    recovery is buffered and chains the combo jab -> cross -> hook.
##  - Body weight: hips yaw leads, spine follows, head counter-rotates
##    to keep eyes on target, rear heel pivot (leg twist), crouch dip,
##    step-in lunge with soft target magnet so punches connect at
##    honest range instead of whiffing at 2.7 m or hitting at 3.0 m.
##  - Guard stance between blows (fists up, bladed, bounce) whenever
##    fists/bat are out and a fight is live; block [K] forearms-up
##    (damage x0.25, shove-back, block thud); dodge [L] / middle-mouse
##    combat step with melee i-frames.
##  - Hit-stop micro-pause (Engine.time_scale dip, real-time restore,
##    never fights the stunt slow-mo) + small camera shake on connect,
##    scaled by blow. Whiff = no contact sound (whoosh asset requested
##    from the audio item; silence beats a fake thud).
##  - Enemy AI: spacing (hold ~1.9 m, don't crowd), circling strafe
##    with direction flips, guard bounce, telegraphed wind-up before
##    their swing, contact-frame damage only if still in range/arc
##    (so stepping back / dodging / blocking genuinely works),
##    recovery vulnerability, stagger interrupts their swing.
## Ped / faction-NPC reactions (knockback velocity, stumble steps,
## ragdoll-lite fall, delayed flee/fight decision) live in
## GameplayDirector's ped overlay, driven by the power values here.
##
## FIX WS-B wrestler moveset (Ashraf: hero must fight like a wrestler,
## varied moves + varied combat effects): punch chain jab -> cross ->
## hook -> uppercut, KICK, GRAB/THROW-lite, BLOCK with timed PARRY,
## DODGE/roll, and a FINISHER unlocked at x6 combo. Touch discs are
## contextual (fists/bat + foe near) so the HUD stays uncluttered.
## Clips from the Phase 1/2 CC0 library (Punch_Jab/Cross, Kick_Left/
## Right, Roll, Push_Loop accent); no throw clip exists in the
## library, so grapple/throw/uppercut are procedural poses layered
## over clip accents -- stated plainly, not faked as mocap. VFX:
## per-move GPUParticles3D bursts (amount fixed at build; amount_ratio
## is NEVER touched -- Phase 6 CPUParticles bug), shockwave rings on
## finisher/throw/KO, brief slow-mo on KO/parry, combo counter +
## move-name + K.O. labels. Nothing downloaded.
##
## Process priority 55: after AnimationPlayer (0) + director input (50),
## before WeaponRig pose (60); rig pose is disabled while melee owns
## the arms (director sets swing_active from is_active()).

const W_FIST := 0
const W_BAT := 4

# Strike kinds.
const K_JAB := 0
const K_CROSS := 1
const K_HOOK := 2
const K_BAT := 3
const K_UPPER := 4 # wrestler chain finisher-of-chain (procedural)
const K_KICK := 5
const K_FINISHER := 6 # unlocked at FINISHER_COMBO landed hits
const K_GRAB := 7 # grapple -> throw-lite (procedural, Push accent)
const FINISHER_COMBO := 6
const COMBO_HOLD := 2.4 # s to keep the combo counter alive

## Per-strike tuning. Times in seconds; contact = wind + strike.
## dmg/kb = damage / knockback impulse (m/s) fed to the reaction
## overlay. reach = honest fist range from hero origin.
const STRIKES := [
	{ # jab — fast lead hand, sets the combo up
		"name": "jab", "wind": 0.07, "strike": 0.09, "hold": 0.03,
		"recover": 0.17, "dmg": 13.0, "kb": 1.7, "reach": 2.45,
		"heavy": false, "stop_ms": 38, "shake": 0.016},
	{ # cross — rear hand, hips drive it, real weight
		"name": "cross", "wind": 0.11, "strike": 0.10, "hold": 0.04,
		"recover": 0.23, "dmg": 18.0, "kb": 2.6, "reach": 2.55,
		"heavy": false, "stop_ms": 52, "shake": 0.024},
	{ # hook — wide arc, big wind-up, finisher
		"name": "hook", "wind": 0.17, "strike": 0.11, "hold": 0.06,
		"recover": 0.36, "dmg": 26.0, "kb": 3.8, "reach": 2.45,
		"heavy": true, "stop_ms": 72, "shake": 0.034},
	{ # bat — two-hand overhead diagonal, slowest, heaviest
		"name": "bat", "wind": 0.21, "strike": 0.12, "hold": 0.05,
		"recover": 0.40, "dmg": 34.0, "kb": 4.6, "reach": 2.90,
		"heavy": true, "stop_ms": 85, "shake": 0.042},
	{ # uppercut — crouch load, rising fist, launches the stagger
		"name": "uppercut", "wind": 0.15, "strike": 0.10, "hold": 0.05,
		"recover": 0.32, "dmg": 22.0, "kb": 3.4, "reach": 2.40,
		"heavy": true, "stop_ms": 64, "shake": 0.030},
	{ # kick — long reach, big knockback, dust burst at the boot
		"name": "kick", "wind": 0.16, "strike": 0.12, "hold": 0.05,
		"recover": 0.38, "dmg": 20.0, "kb": 4.6, "reach": 2.80,
		"heavy": true, "stop_ms": 60, "shake": 0.032},
	{ # finisher — spinning heel kick, shockwave + KO slow-mo
		"name": "finisher", "wind": 0.20, "strike": 0.13, "hold": 0.08,
		"recover": 0.50, "dmg": 42.0, "kb": 6.8, "reach": 2.65,
		"heavy": true, "stop_ms": 90, "shake": 0.046},
	{ # grab — contact attaches, hold pins, release throws (dmg/kb
		# resolve at the throw, not at the grab)
		"name": "grab", "wind": 0.12, "strike": 0.10, "hold": 0.40,
		"recover": 0.34, "dmg": 24.0, "kb": 7.6, "reach": 2.30,
		"heavy": true, "stop_ms": 70, "shake": 0.038},
]

const COMBO_WINDOW := 1.15 # s after a swing to keep the chain alive
const BUFFER_AT := 0.15 # fraction of recovery where input buffers (P9: mashing chains)
const GUARD_HOLD := 1.6 # s of guard stance after last swing/threat
const BLOCK_DMG_MULT := 0.25
const DODGE_TIME := 0.34
const DODGE_CD := 0.75
const DODGE_DIST := 1.7

var _dir: Node = null # GameplayDirector
var _hero: Node3D = null
var _skel: Skeleton3D = null
var _bone_idx: Dictionary = {}

# Telemetry / verification surface.
var swings: int = 0
var contacts: int = 0
var whiffs: int = 0
var blocks: int = 0
var dodges: int = 0
var enemy_swings: int = 0
var enemy_contacts: int = 0
# Phase 5 WS-A ranged-tactics telemetry (gang/police shooters).
# FIX WS-B wrestler telemetry.
var kicks: int = 0
var grabs: int = 0
var throws: int = 0
var finishers: int = 0
var kos: int = 0
var parries: int = 0
var combo_hits: int = 0
var combo_best: int = 0
var shockwaves: int = 0
var dust_bursts: int = 0
var cover_moves: int = 0
var retreats: int = 0
var flank_moves: int = 0
var gunfire_holds: int = 0 # PROF WS-C foes held at range under fire
var silhouette_stepouts: int = 0 # PROF WS-C foes stepping out from behind hero
var last_strike_name: String = ""
var last_contact_msec: int = -100000
var last_press_msec: int = -100000

# Player swing state.
var _swing_kind: int = -1 # -1 idle
var _swing_t: float = 0.0
var _contact_done: bool = false
var _buffered: bool = false
var _buffered_kind: int = -1 # -1 = punch chain, else K_KICK/K_GRAB
var _combo_timer: float = 0.0
var _grab_node: Node3D = null
var _grab_is_ped: bool = false
var _grab_thrown: bool = false
var touch_block_held: bool = false
var _block_pressed_msec: int = -100000
var _parry_cd_until: int = 0
var _combo_step: int = 0 # next fist strike index in jab/cross/hook
var _combo_window: float = 0.0
var _lunge_left: float = 0.0 # metres of step-in still to travel
var _lunge_dir: Vector3 = Vector3.ZERO
var _guard_w: float = 0.0 # guard stance blend 0..1
var _guard_hold: float = 0.0
var _block_w: float = 0.0
var _dodge_t: float = 0.0
var _dodge_cd: float = 0.0
var _dodge_dir: Vector3 = Vector3.ZERO
var _hurt_t: float = 0.0 # player flinch envelope
var _hurt_side: float = 1.0
# WS-C: directional hit reaction. _hurt_local = blow direction in hero
# space (x right, y forward): a front hit recoils back, a back hit
# pitches forward, side hits roll away -- was a random side coin flip.
var _hurt_local := Vector2(0.0, 1.0)
var _stagger_vel := Vector3.ZERO # smooth shove travel (was a teleport step)
var _chain_from_pose: Dictionary = {} # pose snapshot a chained blow blends FROM
var _chain_pending: bool = false
var chain_blends: int = 0 # telemetry: buffered blows chained mid-recovery
var _bounce_t: float = 0.0

# Hit-stop + camera shake.
var _stop_until_msec: int = 0
var _stop_active: bool = false
var _shake: float = 0.0
var _shake_dir: float = 1.0 # P10-2A directional kick sign per strike
var impact_fx_count: int = 0
# FIX WS-B pooled VFX (built once, restarted; zero per-hit allocs).
var _fx_spark: GPUParticles3D = null # gold impact sparks (punches)
var _fx_dust: GPUParticles3D = null # tan dust (kick/throw/landing)
var _fx_burst: GPUParticles3D = null # orange burst (finisher/KO)
var _rings: Array = [] # {node, mat, t, dur, max_r}
var _pending_dust: Array = [] # {t, pos} landing dust after a throw
# Combo / move-name / K.O. labels (own CanvasLayer, no HUD clutter:
# visible only while a combo is live or a KO just landed).
var _combo_label: Label = null
var _move_label: Label = null
var _ko_label: Label = null
var _move_label_t: float = 0.0
var _ko_label_t: float = 0.0
var _rng := RandomNumberGenerator.new()

# Enemy overlay state: instance id -> Dictionary.
var _foes: Dictionary = {}

func setup(director: Node) -> void:
	_dir = director
	# WS-C interaction layer (vehicle door/seat accents, door push,
	# talk gestures, driver life) rides as a child at priority 70.
	if get_node_or_null("InteractionAnim") == null:
		var ia_script := load("res://Scripts/Gameplay/InteractionAnim.gd")
		if ia_script != null:
			var ia := Node3D.new()
			ia.name = "InteractionAnim"
			ia.set_script(ia_script)
			add_child(ia)
			ia.call("setup", director)
	_hero = director.get("hero")
	_skel = director.get("_skeleton")
	_rng.seed = 20261212
	process_priority = 55
	_build_combat_hud()
	_ensure_fx()
	if _skel:
		for b in ["Hips", "Spine", "Spine1", "Spine2", "Neck", "Head",
				"LeftArm", "RightArm", "LeftForeArm", "RightForeArm",
				"LeftHand", "RightHand", "LeftUpLeg", "RightUpLeg",
				"LeftLeg", "RightLeg", "LeftFoot", "RightFoot"]:
			var idx := _skel.find_bone(b)
			if idx >= 0:
				_bone_idx[b] = idx

func is_active() -> bool:
	## Melee owns the arms: swinging, guarding, blocking or dodging.
	return _swing_kind >= 0 or _guard_w > 0.03 or _block_w > 0.03 \
		or _dodge_t > 0.0 or _hurt_t > 0.0

func is_blocking() -> bool:
	return _block_w > 0.5 and _swing_kind < 0

func is_dodging() -> bool:
	return _dodge_t > 0.0

func swing_phase() -> String:
	if _swing_kind < 0:
		return "idle"
	var s: Dictionary = STRIKES[_swing_kind]
	if _swing_t < float(s["wind"]):
		return "windup"
	if _swing_t < float(s["wind"]) + float(s["strike"]):
		return "strike"
	if _swing_t < float(s["wind"]) + float(s["strike"]) + float(s["hold"]):
		return "hold"
	return "recover"

# ------------------------------------------------------------ player input
## Director try_attack() routes fist/bat here. Returns true if a swing
## started or was buffered into the combo chain.
func try_swing(wid: int, forced_kind: int = -1) -> bool:
	if _dir == null or not bool(_dir.call("can_act")):
		return false
	if _dodge_t > 0.0 or is_blocking():
		return false
	if _swing_kind >= 0:
		# Buffer the next combo blow if pressed late enough in recovery
		# (early mashing doesn't queue — timing is part of the feel).
		var s: Dictionary = STRIKES[_swing_kind]
		# WS-C: buffer from mid-strike onward. The old recovery-only
		# window ate touch taps at phone frame rates (a tap landing
		# between sampled frames was rejected and the chain died).
		if _swing_t >= float(s["wind"]) + float(s["strike"]) * 0.5:
			_buffered = true
			_buffered_kind = forced_kind
			return true
		return false
	_start_swing(wid, forced_kind)
	return true

## FIX WS-B touch KICK disc.
func try_kick() -> bool:
	return try_swing(W_FIST, K_KICK)

## FIX WS-B touch GRAB disc (grapple -> throw-lite).
func try_grapple() -> bool:
	return try_swing(W_FIST, K_GRAB)

## FIX WS-B touch BLOCK disc (hold). Rising edge arms the parry window.
func set_touch_block(held: bool) -> void:
	if held and not touch_block_held:
		_block_pressed_msec = Time.get_ticks_msec()
		# WS-D Block clip (upper body) on the guard raise.
		if _hero != null and _hero.has_method("anim_oneshot_upper"):
			_hero.call("anim_oneshot_upper", "wsd/Block", 1.6)
	touch_block_held = held

## Contextual-disc rule (Ashraf: screen must not be cluttered): the
## combat discs show only with fists/bat out AND a fight actually
## near (foe/ped within 9 m, combo live, or guard up).
func contextual_visible() -> bool:
	if _dir == null or not bool(_dir.call("on_foot")):
		return false
	# PROFESSIONAL WS-A: never while aiming a gun — GRAB/KICK discs
	# popped in mid-rifle-aim when a foe rushed to melee range
	# (walk_shoot_fixed.mp4). They return on aim release; fists/bat
	# have no gun-aim, so melee discoverability is unchanged.
	if _dir.has_method("is_aiming_weapon") \
			and bool(_dir.call("is_aiming_weapon")):
		return false
	# Any weapon: WS-C spawns pistol-in-hand, so the discs must be
	# discoverable with a gun out (KICK/GRAB auto-equip fists).
	if combo_hits > 0 or _swing_kind >= 0 or _guard_hold > 0.0:
		return true
	if _foes_near(9.0):
		return true
	return _dir.call("nearest_ped", 6.0) != null

func _start_swing(wid: int, forced_kind: int = -1) -> void:
	if not _chain_pending:
		_chain_from_pose = {}
	_chain_pending = false
	if _combo_window <= 0.0:
		_combo_step = 0
	if forced_kind >= 0:
		_swing_kind = forced_kind
	elif wid == W_BAT:
		_swing_kind = K_BAT
	elif combo_hits >= FINISHER_COMBO:
		# x6 combo banked: the next punch IS the finisher.
		_swing_kind = K_FINISHER
		finishers += 1
		combo_hits = 0 # bank spent; rebuild from the finisher hit
		_combo_step = 0
	else:
		_swing_kind = [K_JAB, K_CROSS, K_HOOK, K_UPPER][_combo_step]
		_combo_step = (_combo_step + 1) % 4
	if _swing_kind == K_KICK:
		kicks += 1
	_grab_node = null
	_grab_thrown = false
	_show_move_label(str(STRIKES[_swing_kind]["name"]).to_upper() + "!")
	_swing_t = 0.0
	_contact_done = false
	_buffered = false
	_buffered_kind = -1
	_combo_window = COMBO_WINDOW
	_guard_hold = GUARD_HOLD
	swings += 1
	last_press_msec = Time.get_ticks_msec()
	last_strike_name = str(STRIKES[_swing_kind]["name"])
	# Soft magnet: face the nearest target in a generous arc and plan
	# a step-in so the fist arrives at honest range. No target = swing
	# where the hero faces (camera if aiming, GTA-style).
	var reach := float(STRIKES[_swing_kind]["reach"])
	var tgt: Dictionary = _dir.call("melee_target_scan", reach + 1.15, 0.30)
	if not tgt.is_empty():
		var to_t: Vector3 = (tgt["pos"] as Vector3) - _dir.call("player_pos")
		to_t.y = 0.0
		var dist := to_t.length()
		if dist > 0.05:
			_dir.call("face_direction", to_t.normalized(), 0.92)
			_lunge_dir = to_t.normalized()
			_lunge_left = clampf(dist - (reach - 0.55), 0.0, 0.85)
	else:
		_lunge_left = 0.22 # small weight step even on a whiff
		_lunge_dir = _dir.call("hero_forward")
		_dir.call("face_direction",
			_dir.call("camera_forward") if bool(_dir.get("_aiming")) else _lunge_dir, 0.85)
	# WS-B: real punch/bat clip on the graph full-body one-shot,
	# timed to this strike's total duration; the procedural pose
	# overlay below becomes a 0.35 accent instead of the whole pose.
	if _hero.has_method("anim_oneshot_full"):
		# WS-D: hook is a real Melee_Hook clip (was Punch_Cross
		# reused), uppercut a real Punch_Right (was Punch_Jab reused).
		# Kind order: jab/cross/hook/bat/upper/kick/finisher/grab.
		var clip: String = ["wsb/Punch_Jab", "wsb/Punch_Cross",
				"wsd/Melee_Hook", "wsb/Sword_Attack", "wsd/Punch_Right",
				"wsb/Kick_Right", "wsb/Kick_Left", "wsb/Push_Loop"][_swing_kind]
		var clip_len: float = [0.867, 1.0, 0.467, 1.533, 0.833,
				0.917, 0.917, 1.15][_swing_kind]
		var st: Dictionary = STRIKES[_swing_kind]
		var total := float(st["wind"]) + float(st["strike"]) \
				+ float(st["hold"]) + float(st["recover"])
		_hero.call("anim_oneshot_full", clip, clip_len / total)
	_dir.call("_log", "melee swing %s combo_step=%d lunge=%.2f" % [
		last_strike_name, _combo_step, _lunge_left])

func try_dodge() -> bool:
	if _dir == null or not bool(_dir.call("can_act")):
		return false
	if _dodge_cd > 0.0 or _swing_kind >= 0:
		return false
	# Dodge toward held movement (camera-relative), default back-step.
	var cam_yaw := 0.0
	if "camera_pivot" in _hero and _hero.get("camera_pivot") != null:
		cam_yaw = (_hero.get("camera_pivot") as Node3D).rotation.y
	var input := Vector2.ZERO
	# Touch joystick first (Android is the target); keys are desktop QA.
	if "touch_move_input" in _hero:
		input = _hero.get("touch_move_input")
	if input.length_squared() < 0.04:
		input = Vector2.ZERO
		if Input.is_key_pressed(KEY_W): input.y -= 1.0
		if Input.is_key_pressed(KEY_S): input.y += 1.0
		if Input.is_key_pressed(KEY_A): input.x -= 1.0
		if Input.is_key_pressed(KEY_D): input.x += 1.0
	if input.length_squared() < 0.01:
		input = Vector2(0, 1) # back-step
	var dir := (Basis(Vector3.UP, cam_yaw) * Vector3(input.x, 0, input.y))
	dir.y = 0.0
	_dodge_dir = dir.normalized()
	_dodge_t = DODGE_TIME
	_dodge_cd = DODGE_CD
	if _hero.has_method("anim_oneshot_full"):
		# WS-D: a dodge thrown at sprint speed reads as a slide
		# (Slide_Start), a standing dodge keeps the roll.
		var hero_spd := 0.0
		if _hero is CharacterBody3D:
			var hv: Vector3 = (_hero as CharacterBody3D).velocity
			hero_spd = Vector2(hv.x, hv.z).length()
		if hero_spd > 4.2:
			_hero.call("anim_oneshot_full", "wsd/Slide_Start",
					0.833 / DODGE_TIME)
		else:
			_hero.call("anim_oneshot_full", "wsb/Roll", 1.467 / DODGE_TIME)
	_guard_hold = GUARD_HOLD
	dodges += 1
	_dir.call("_log", "melee dodge dir=%s" % str(_dodge_dir))
	return true

# ------------------------------------------------------------- contact
func _resolve_contact() -> void:
	_contact_done = true
	var s: Dictionary = STRIKES[_swing_kind]
	var reach := float(s["reach"])
	var tgt: Dictionary = _dir.call("melee_target_scan", reach + 0.30, 0.18)
	var hit := false
	if _swing_kind == K_GRAB:
		# Grapple contact only ATTACHES; damage resolves at the throw.
		if not tgt.is_empty():
			hit = true
			grabs += 1
			_grab_node = tgt["node"]
			_grab_is_ped = bool(tgt["is_ped"])
			_show_move_label("GRAB!")
			_dir.call("snd_punch_at", _dir.call("player_pos"), false)
			_shake = maxf(_shake, 0.014)
			_shake_dir = 0.0
		else:
			whiffs += 1
		_dir.call("_log", "melee grab attached=%s" % str(hit))
		return
	if not tgt.is_empty():
		hit = true
		var fwd: Vector3 = _dir.call("hero_forward")
		_dir.call("_show_hitmarker")
		var hp_before := float(_dir.call("melee_target_hp",
			tgt["node"], bool(tgt["is_ped"])))
		if bool(tgt["is_ped"]):
			_dir.call("damage_ped", tgt["node"], float(s["dmg"]), fwd,
				"melee", bool(s["heavy"]), float(s["kb"]))
		else:
			_dir.call("damage_faction_npc", tgt["node"], float(s["dmg"]),
				"melee", fwd, float(s["kb"]))
		var hp_after := float(_dir.call("melee_target_hp",
			tgt["node"], bool(tgt["is_ped"])))
		_register_landed_hit(tgt["pos"], hp_before, hp_after)
	else:
		# Fist/bat vs police car bodywork (existing hook).
		var police = _dir.get("police")
		if police and bool(police.call("melee_hit_car",
				_dir.call("player_pos"), _dir.call("hero_forward"),
				reach, float(s["dmg"]))):
			hit = true
			_dir.call("_show_hitmarker")
	if hit:
		contacts += 1
		last_contact_msec = Time.get_ticks_msec()
		# Impact sound AT the contact frame, heavy flag = the blow,
		# not "did it hit" (the old bug made whiffs thud).
		_dir.call("snd_punch_at", _dir.call("player_pos"), bool(s["heavy"]))
		_hit_stop(int(s["stop_ms"]))
		_shake = maxf(_shake, float(s["shake"]))
		# P10-2A: kick direction follows the blow (jab/hook push right,
		# cross left, bat drops) + a pooled impact puff at the contact
		# point so the hit reads even with sound off / on a phone.
		_shake_dir = [1.0, -1.0, 1.0, 0.3, 0.0, 0.6, 0.0, 0.0][_swing_kind]
		var cp: Vector3 = _dir.call("player_pos") \
			+ (_dir.call("hero_forward") as Vector3) * float(s["reach"]) * 0.82
		cp.y += 0.75 if _swing_kind in [K_KICK, K_FINISHER] else 1.35
		_spawn_move_fx(cp)
	else:
		whiffs += 1
		# No contact sound on a whiff. (Whoosh requested from audio item.)
	_dir.set("melee_hits", contacts)
	_dir.call("_log", "melee contact %s hit=%s press->contact=%dms" % [
		last_strike_name, str(hit), Time.get_ticks_msec() - last_press_msec])

## Landed-hit bookkeeping: combo counter, finisher bank, KO moment.
func _register_landed_hit(target_pos: Vector3, hp_before: float,
		hp_after: float) -> void:
	combo_hits += 1
	combo_best = maxi(combo_best, combo_hits)
	_combo_timer = COMBO_HOLD
	if combo_hits == FINISHER_COMBO:
		_show_move_label("FINISHER READY!")
	if hp_before > 0.0 and hp_after <= 0.0:
		_on_ko(target_pos)

func _on_ko(target_pos: Vector3) -> void:
	kos += 1
	combo_hits = 0
	_combo_timer = 0.0
	# Brief slow-mo so the fall reads; real-time restore in _process.
	_slowmo(0.32, 480)
	_spawn_ring(target_pos + Vector3(0, 0.12, 0), 3.4, Color(1.0, 0.55, 0.2, 0.85))
	_burst(_fx_burst, target_pos + Vector3(0, 1.0, 0))
	_burst(_fx_dust, target_pos + Vector3(0, 0.25, 0))
	dust_bursts += 1
	_ko_label_t = 1.15
	if _ko_label:
		_ko_label.visible = true
		_ko_label.modulate = Color(1, 1, 1, 1)
		_ko_label.scale = Vector2(1.6, 1.6)
	_dir.call("_log", "melee KO slow-mo + ring")

## Throw release at the end of the grab hold: the enemy is hurled
## forward with big knockback (ped stumble / foe stagger + slide),
## dust where he lands, ring at the hero's feet.
func _throw_release() -> void:
	_grab_thrown = true
	if _grab_node == null or not is_instance_valid(_grab_node):
		return
	throws += 1
	var s: Dictionary = STRIKES[K_GRAB]
	var fwd: Vector3 = _dir.call("hero_forward")
	var node := _grab_node
	var hp_before := float(_dir.call("melee_target_hp", node, _grab_is_ped))
	_dir.call("_show_hitmarker")
	if _grab_is_ped:
		_dir.call("damage_ped", node, float(s["dmg"]), fwd,
			"melee", true, float(s["kb"]))
	else:
		_dir.call("damage_faction_npc", node, float(s["dmg"]),
			"melee", fwd, float(s["kb"]))
	var hp_after := float(_dir.call("melee_target_hp", node, _grab_is_ped))
	_show_move_label("THROW!")
	_dir.call("snd_punch_at", _dir.call("player_pos"), true)
	_hit_stop(int(s["stop_ms"]))
	_shake = maxf(_shake, float(s["shake"]))
	_shake_dir = 0.0
	_spawn_ring(_dir.call("player_pos") + Vector3(0, 0.12, 0), 2.6,
		Color(0.95, 0.85, 0.6, 0.7))
	_burst(_fx_dust, node.global_position + Vector3(0, 0.4, 0))
	dust_bursts += 1
	_pending_dust.append({"t": 0.45,
		"pos": node.global_position + fwd * 2.6 + Vector3(0, 0.2, 0)})
	_register_landed_hit(node.global_position, hp_before, hp_after)
	_grab_node = null
	_dir.call("_log", "melee throw released")

func _hit_stop(ms: int) -> void:
	_slowmo(0.07, ms)

## One slow-mo owner for hit-stop / KO / parry. Never fights the
## stunt-jump slow-mo (PickupSystem owns 0.35); restore is real-time.
func _slowmo(scale: float, ms: int) -> void:
	if Engine.time_scale < 0.99 and not _stop_active:
		return
	Engine.time_scale = scale
	_stop_active = true
	_stop_until_msec = Time.get_ticks_msec() + ms

# ------------------------------------------------------- player being hit
## Enemy punch resolution against the player: dodge i-frames, block
## mitigation + shove, flinch pose, shake, honest sound. Returns the
## damage actually dealt (0 = dodged/blocked clean).
func hurt_player(amount: float, from_pos: Vector3, heavy: bool) -> float:
	if _dir == null or not bool(_dir.call("on_foot")):
		return 0.0
	if _dodge_t > 0.0:
		_dir.call("_log", "melee enemy swing dodged")
		return 0.0
	var away: Vector3 = (_dir.call("player_pos") as Vector3) - from_pos
	away.y = 0.0
	away = away.normalized() if away.length_squared() > 0.01 else Vector3(0, 0, 1)
	if is_blocking():
		var now_ms := Time.get_ticks_msec()
		if now_ms - _block_pressed_msec < 220 and now_ms >= _parry_cd_until:
			# Timed block = PARRY: no damage, attacker staggered back,
			# spark burst + brief slow-mo. Skill move, 1.2 s cooldown.
			_parry_cd_until = now_ms + 1200
			parries += 1
			blocks += 1
			_dir.call("snd_block", from_pos)
			_show_move_label("PARRIED!")
			_slowmo(0.45, 190)
			_shake = maxf(_shake, 0.010)
			_burst(_fx_spark, _dir.call("player_pos") + Vector3(0, 1.35, 0))
			impact_fx_count += 1
			for id in _foes:
				var fn = (_foes[id] as Dictionary).get("node")
				if fn != null and is_instance_valid(fn) \
						and (fn as Node3D).global_position.distance_to(from_pos) < 1.2:
					foe_kb(fn, ((fn as Node3D).global_position
						- _dir.call("player_pos")), 2.6, 0.85)
					break
			_dir.call("_log", "melee PARRY")
			return 0.0
		blocks += 1
		_dir.call("snd_block", from_pos)
		_shake = maxf(_shake, 0.008)
		_hurt_t = maxf(_hurt_t, 0.35)
		_hurt_side = 0.0
		_set_hurt_direction(from_pos)
		_stagger_vel = away * 1.1 # shoved back, travelled smoothly
		_dir.call("damage_player", amount * BLOCK_DMG_MULT, "melee_blocked", from_pos)
		return amount * BLOCK_DMG_MULT
	_dir.call("snd_punch_at", from_pos, heavy)
	_shake = maxf(_shake, 0.020 if heavy else 0.013)
	_hurt_t = 1.0
	_set_hurt_direction(from_pos)
	_guard_hold = GUARD_HOLD
	# Stagger travel over ~0.25 s with decay (was an instant 0.13-0.22 m
	# teleport that read as a pop, especially at phone frame rates).
	_stagger_vel = away * (1.9 if heavy else 1.15)
	_dir.call("damage_player", amount, "melee", from_pos)
	return amount

## WS-C: blow direction in hero space for the flinch pose.
func _set_hurt_direction(from_pos: Vector3) -> void:
	var to_atk: Vector3 = from_pos - (_dir.call("player_pos") as Vector3)
	to_atk.y = 0.0
	if to_atk.length_squared() < 0.01:
		_hurt_local = Vector2(0.0, 1.0)
		_hurt_side = 1.0
		return
	to_atk = to_atk.normalized()
	var fwd: Vector3 = _dir.call("hero_forward")
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 0.01 else Vector3(0, 0, -1)
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	_hurt_local = Vector2(to_atk.dot(right), to_atk.dot(fwd))
	_hurt_side = 1.0 if _hurt_local.x >= 0.0 else -1.0

# ------------------------------------------------------------------ frame
func _process(delta: float) -> void:
	if _dir == null or _hero == null:
		return
	# Hit-stop restore runs on real time (delta is scaled to ~0).
	if _stop_active and Time.get_ticks_msec() >= _stop_until_msec:
		Engine.time_scale = 1.0
		_stop_active = false
	_combo_window = maxf(0.0, _combo_window - delta)
	if _combo_timer > 0.0:
		_combo_timer -= delta
		if _combo_timer <= 0.0:
			combo_hits = 0
	_update_grab_pin(delta)
	_update_vfx(delta)
	_update_combat_hud(delta)
	_guard_hold = maxf(0.0, _guard_hold - delta)
	_dodge_cd = maxf(0.0, _dodge_cd - delta)
	_hurt_t = maxf(0.0, _hurt_t - delta * 3.2)
	_bounce_t += delta
	if _stagger_vel.length_squared() > 0.001 and bool(_dir.call("on_foot")):
		_hero.global_position += _stagger_vel * delta
		_stagger_vel *= exp(-7.0 * delta)
	_update_swing(delta)
	_update_dodge(delta)
	_update_guard(delta)
	_apply_pose(delta)
	_apply_shake(delta)

func _update_swing(delta: float) -> void:
	if _swing_kind < 0:
		return
	var s: Dictionary = STRIKES[_swing_kind]
	var wind := float(s["wind"])
	var contact_t := wind + float(s["strike"])
	var total := contact_t + float(s["hold"]) + float(s["recover"])
	var prev_t := _swing_t
	_swing_t += delta
	# Step-in lunge travels during wind-up+strike (weight transfer),
	# easing out as the fist lands. Position nudge, capped small; the
	# hero controller keeps owning velocity/collision next frame.
	if _lunge_left > 0.001 and prev_t < contact_t:
		var frac := clampf(delta / maxf(contact_t - prev_t, 0.001), 0.0, 1.0)
		var step := _lunge_left * frac
		_hero.global_position += _lunge_dir * step
		_lunge_left -= step
	if not _contact_done and _swing_t >= contact_t:
		_resolve_contact()
	if _swing_kind == K_GRAB and _grab_node != null and not _grab_thrown \
			and _swing_t >= contact_t + float(s["hold"]):
		_throw_release()
	# WS-C combo continuity: a buffered blow starts at 45% of recovery
	# (not after a full return to guard + dead frame) and its wind-up
	# blends from a snapshot of the CURRENT pose, so jab->cross->hook
	# ->uppercut flows with no pose pop between moves.
	var hold_end := contact_t + float(s["hold"])
	if _buffered and _contact_done and _swing_kind != K_GRAB \
			and _swing_t >= hold_end + float(s["recover"]) * 0.45:
		var wid_c := int(_dir.call("current_weapon"))
		if wid_c in [W_FIST, W_BAT] and bool(_dir.call("can_act")):
			_chain_from_pose = _swing_pose()
			_chain_pending = true
			chain_blends += 1
			_start_swing(wid_c, _buffered_kind)
			return
	if _swing_t >= total:
		var wid := int(_dir.call("current_weapon"))
		_swing_kind = -1
		_swing_t = 0.0
		if _buffered and wid in [W_FIST, W_BAT] and bool(_dir.call("can_act")):
			_start_swing(wid, _buffered_kind) # chained blow, no dead frame
		else:
			_buffered = false

func _update_dodge(delta: float) -> void:
	if _dodge_t <= 0.0:
		return
	_dodge_t = maxf(0.0, _dodge_t - delta)
	# Fast start, settle at the end (ease-out travel).
	var k := 1.0 - _dodge_t / DODGE_TIME
	var speed := DODGE_DIST / DODGE_TIME * (1.6 - 1.2 * k)
	_hero.global_position += _dodge_dir * speed * delta

func _update_guard(delta: float) -> void:
	var wid := int(_dir.call("current_weapon"))
	var want_guard := 0.0
	if wid in [W_FIST, W_BAT] and bool(_dir.call("on_foot")) \
			and bool(_hero.get("control_enabled")):
		if _swing_kind >= 0 or _guard_hold > 0.0 or _foes_near(7.0):
			want_guard = 1.0
	_guard_w = move_toward(_guard_w, want_guard, delta * 5.0)
	var want_block := 1.0 if ((touch_block_held or Input.is_key_pressed(KEY_K)) \
		and bool(_dir.call("can_act")) and _swing_kind < 0 \
		and _dodge_t <= 0.0) else 0.0
	_block_w = move_toward(_block_w, want_block, delta * 9.0)
	if _block_w > 0.03:
		_guard_hold = GUARD_HOLD

func _foes_near(radius: float) -> bool:
	for id in _foes:
		var f: Dictionary = _foes[id]
		var n = f.get("node")
		if n != null and is_instance_valid(n) \
				and (n as Node3D).global_position.distance_to(_dir.call("player_pos")) < radius:
			return true
	# Tough peds fighting back count as a live threat too.
	return bool(_dir.call("ped_fighting_near", radius))

# ------------------------------------------------------------------ poses
## Pose = dictionary bone -> euler offset from the live clip pose,
## applied multiplicatively (clip_q * offset_q) like the old overlay,
## so locomotion legs keep animating underneath. Sign conventions
## MEASURED on this rig: arm +X = forward/up swing, spine +X = lean
## forward, knee fold = -X. Torso yaw: right shoulder drives forward
## with +Y (the old code had it backwards, twisting away).
func _pose_guard(bounce: float) -> Dictionary:
	var b := sin(_bounce_t * 7.0) * 0.03 * bounce
	return {
		"Hips": Vector3(0.10, 0.22, 0.0),
		"Spine": Vector3(0.16, 0.18, 0.0),
		"Spine1": Vector3(0.10, 0.12, 0.0),
		"Head": Vector3(-0.14, -0.30, 0.0),
		"LeftArm": Vector3(0.85 + b, 0.10, 0.18),
		"LeftForeArm": Vector3(1.55, 0.0, 0.0),
		"RightArm": Vector3(0.55 - b, -0.05, -0.22),
		"RightForeArm": Vector3(1.85, 0.0, 0.0),
		"LeftUpLeg": Vector3(0.18, 0.0, 0.04),
		"RightUpLeg": Vector3(-0.14, 0.0, -0.04),
		"LeftLeg": Vector3(-0.30, 0.0, 0.0),
		"RightLeg": Vector3(-0.34, 0.0, 0.0),
	}

func _pose_block() -> Dictionary:
	return {
		"Hips": Vector3(0.16, 0.10, 0.0),
		"Spine": Vector3(0.24, 0.08, 0.0),
		"Spine1": Vector3(0.14, 0.05, 0.0),
		"Head": Vector3(-0.05, -0.10, 0.0),
		"LeftArm": Vector3(1.05, 0.35, 0.30),
		"LeftForeArm": Vector3(2.05, 0.0, 0.0),
		"RightArm": Vector3(1.05, -0.35, -0.30),
		"RightForeArm": Vector3(2.05, 0.0, 0.0),
		"LeftUpLeg": Vector3(0.22, 0.0, 0.05),
		"RightUpLeg": Vector3(-0.10, 0.0, -0.05),
		"LeftLeg": Vector3(-0.38, 0.0, 0.0),
		"RightLeg": Vector3(-0.40, 0.0, 0.0),
	}

## Wind-up (loaded) and contact (extended) key poses per strike; the
## timeline eases guard -> wind-up -> contact -> guard with different
## curves per phase (slow load, explosive strike, soft recovery).
func _pose_strike(kind: int, extended: bool) -> Dictionary:
	match kind:
		K_JAB:
			if extended:
				return {
					"Hips": Vector3(0.12, -0.30, 0.0),
					"Spine": Vector3(0.20, -0.34, 0.0),
					"Spine1": Vector3(0.10, -0.20, 0.0),
					"Head": Vector3(-0.12, 0.42, 0.0),
					"LeftArm": Vector3(1.52, 0.05, 0.05),
					"LeftForeArm": Vector3(0.06, 0.0, 0.0),
					"RightArm": Vector3(0.55, -0.05, -0.22),
					"RightForeArm": Vector3(1.90, 0.0, 0.0),
					"LeftUpLeg": Vector3(0.30, 0.0, 0.04),
					"RightUpLeg": Vector3(-0.22, 0.0, -0.04),
					"LeftLeg": Vector3(-0.42, 0.0, 0.0),
					"RightLeg": Vector3(-0.18, 0.0, 0.0),
					"RightFoot": Vector3(0.35, 0.45, 0.0),
				}
			return {
				"Hips": Vector3(0.10, 0.34, 0.0),
				"Spine": Vector3(0.14, 0.28, 0.0),
				"Spine1": Vector3(0.08, 0.16, 0.0),
				"Head": Vector3(-0.12, -0.38, 0.0),
				"LeftArm": Vector3(0.62, 0.12, 0.22),
				"LeftForeArm": Vector3(1.95, 0.0, 0.0),
				"RightArm": Vector3(0.55, -0.05, -0.22),
				"RightForeArm": Vector3(1.90, 0.0, 0.0),
			}
		K_CROSS:
			if extended:
				return {
					"Hips": Vector3(0.14, 0.52, 0.0),
					"Spine": Vector3(0.24, 0.55, 0.0),
					"Spine1": Vector3(0.12, 0.34, 0.0),
					"Head": Vector3(-0.14, -0.72, 0.0),
					"RightArm": Vector3(1.55, -0.02, -0.04),
					"RightForeArm": Vector3(0.04, 0.0, 0.0),
					"LeftArm": Vector3(0.80, 0.15, 0.20),
					"LeftForeArm": Vector3(1.95, 0.0, 0.0),
					"LeftUpLeg": Vector3(0.34, 0.0, 0.04),
					"RightUpLeg": Vector3(-0.30, 0.0, -0.04),
					"LeftLeg": Vector3(-0.48, 0.0, 0.0),
					"RightLeg": Vector3(-0.12, 0.0, 0.0),
					"RightFoot": Vector3(0.55, 0.70, 0.0),
				}
			return {
				"Hips": Vector3(0.08, -0.18, 0.0),
				"Spine": Vector3(0.12, -0.30, 0.0),
				"Spine1": Vector3(0.06, -0.18, 0.0),
				"Head": Vector3(-0.10, 0.30, 0.0),
				"RightArm": Vector3(0.30, -0.25, -0.38),
				"RightForeArm": Vector3(2.05, 0.0, 0.0),
				"LeftArm": Vector3(0.90, 0.10, 0.18),
				"LeftForeArm": Vector3(1.60, 0.0, 0.0),
			}
		K_HOOK:
			if extended:
				return {
					"Hips": Vector3(0.16, -0.55, 0.06),
					"Spine": Vector3(0.22, -0.62, 0.10),
					"Spine1": Vector3(0.10, -0.38, 0.06),
					"Head": Vector3(-0.10, 0.80, -0.08),
					"LeftArm": Vector3(1.30, -0.85, 0.55),
					"LeftForeArm": Vector3(1.35, 0.0, 0.0),
					"RightArm": Vector3(0.55, -0.05, -0.22),
					"RightForeArm": Vector3(1.90, 0.0, 0.0),
					"LeftUpLeg": Vector3(0.26, 0.0, 0.06),
					"RightUpLeg": Vector3(-0.26, 0.0, -0.06),
					"LeftLeg": Vector3(-0.40, 0.0, 0.0),
					"RightLeg": Vector3(-0.22, 0.0, 0.0),
					"LeftFoot": Vector3(0.45, -0.60, 0.0),
				}
			return {
				"Hips": Vector3(0.10, 0.48, -0.05),
				"Spine": Vector3(0.14, 0.55, -0.08),
				"Spine1": Vector3(0.08, 0.32, -0.05),
				"Head": Vector3(-0.12, -0.65, 0.05),
				"LeftArm": Vector3(0.45, 0.75, 0.85),
				"LeftForeArm": Vector3(1.80, 0.0, 0.0),
				"RightArm": Vector3(0.60, -0.05, -0.22),
				"RightForeArm": Vector3(1.90, 0.0, 0.0),
			}
		K_UPPER:
			if extended:
				return {
					"Hips": Vector3(-0.06, 0.30, 0.0),
					"Spine": Vector3(-0.18, 0.34, 0.0),
					"Spine1": Vector3(-0.10, 0.20, 0.0),
					"Head": Vector3(0.10, -0.42, 0.0),
					"RightArm": Vector3(2.05, -0.05, -0.10),
					"RightForeArm": Vector3(0.55, 0.0, 0.0),
					"LeftArm": Vector3(0.80, 0.15, 0.20),
					"LeftForeArm": Vector3(1.95, 0.0, 0.0),
					"LeftUpLeg": Vector3(0.10, 0.0, 0.04),
					"RightUpLeg": Vector3(-0.34, 0.0, -0.04),
					"LeftLeg": Vector3(-0.20, 0.0, 0.0),
					"RightLeg": Vector3(-0.10, 0.0, 0.0),
					"RightFoot": Vector3(0.60, 0.50, 0.0),
				}
			return { # deep crouch load — wrestler telegraph
				"Hips": Vector3(0.42, -0.20, 0.0),
				"Spine": Vector3(0.48, -0.26, 0.0),
				"Spine1": Vector3(0.24, -0.14, 0.0),
				"Head": Vector3(-0.30, 0.30, 0.0),
				"RightArm": Vector3(0.05, -0.20, -0.35),
				"RightForeArm": Vector3(2.20, 0.0, 0.0),
				"LeftArm": Vector3(0.90, 0.10, 0.18),
				"LeftForeArm": Vector3(1.60, 0.0, 0.0),
				"LeftUpLeg": Vector3(0.55, 0.0, 0.05),
				"RightUpLeg": Vector3(0.35, 0.0, -0.05),
				"LeftLeg": Vector3(-0.85, 0.0, 0.0),
				"RightLeg": Vector3(-0.80, 0.0, 0.0),
			}
		K_KICK, K_FINISHER:
			if extended:
				return {
					"Hips": Vector3(0.10, 0.55, 0.10),
					"Spine": Vector3(0.16, 0.45, 0.08),
					"Head": Vector3(-0.12, -0.55, 0.0),
					"LeftArm": Vector3(0.40, 0.30, 0.75),
					"LeftForeArm": Vector3(1.40, 0.0, 0.0),
					"RightArm": Vector3(0.40, -0.30, -0.75),
					"RightForeArm": Vector3(1.40, 0.0, 0.0),
					"RightUpLeg": Vector3(1.45, 0.0, -0.08),
					"RightLeg": Vector3(-0.08, 0.0, 0.0),
					"LeftUpLeg": Vector3(-0.10, 0.0, 0.05),
					"LeftLeg": Vector3(-0.25, 0.0, 0.0),
				}
			return {
				"Hips": Vector3(0.06, -0.35, -0.05),
				"Spine": Vector3(0.10, -0.30, 0.0),
				"Head": Vector3(-0.10, 0.35, 0.0),
				"LeftArm": Vector3(0.85, 0.10, 0.18),
				"LeftForeArm": Vector3(1.55, 0.0, 0.0),
				"RightArm": Vector3(0.55, -0.05, -0.22),
				"RightForeArm": Vector3(1.85, 0.0, 0.0),
				"RightUpLeg": Vector3(0.85, 0.0, -0.05),
				"RightLeg": Vector3(-1.55, 0.0, 0.0),
				"LeftLeg": Vector3(-0.35, 0.0, 0.0),
			}
		K_GRAB:
			if extended: # both hands on the collar, hauling him in
				return {
					"Hips": Vector3(0.20, 0.0, 0.0),
					"Spine": Vector3(0.30, 0.0, 0.0),
					"Spine1": Vector3(0.16, 0.0, 0.0),
					"Head": Vector3(-0.18, 0.0, 0.0),
					"LeftArm": Vector3(1.35, 0.28, 0.12),
					"LeftForeArm": Vector3(0.45, 0.0, 0.0),
					"RightArm": Vector3(1.35, -0.28, -0.12),
					"RightForeArm": Vector3(0.45, 0.0, 0.0),
					"LeftUpLeg": Vector3(0.38, 0.0, 0.06),
					"RightUpLeg": Vector3(-0.28, 0.0, -0.06),
					"LeftLeg": Vector3(-0.55, 0.0, 0.0),
					"RightLeg": Vector3(-0.25, 0.0, 0.0),
				}
			return { # reach-out wind-up
				"Hips": Vector3(0.08, 0.0, 0.0),
				"Spine": Vector3(0.12, 0.0, 0.0),
				"Head": Vector3(-0.10, 0.0, 0.0),
				"LeftArm": Vector3(0.95, 0.35, 0.30),
				"LeftForeArm": Vector3(0.90, 0.0, 0.0),
				"RightArm": Vector3(0.95, -0.35, -0.30),
				"RightForeArm": Vector3(0.90, 0.0, 0.0),
				"LeftUpLeg": Vector3(0.20, 0.0, 0.05),
				"RightUpLeg": Vector3(-0.16, 0.0, -0.05),
				"LeftLeg": Vector3(-0.35, 0.0, 0.0),
				"RightLeg": Vector3(-0.35, 0.0, 0.0),
			}
		_: # K_BAT — two hands, overhead diagonal chop
			if extended:
				return {
					"Hips": Vector3(0.22, 0.42, 0.0),
					"Spine": Vector3(0.38, 0.45, 0.0),
					"Spine1": Vector3(0.18, 0.26, 0.0),
					"Head": Vector3(-0.20, -0.55, 0.0),
					"RightArm": Vector3(1.15, -0.30, -0.25),
					"RightForeArm": Vector3(0.35, 0.0, 0.0),
					"LeftArm": Vector3(1.30, 0.25, 0.15),
					"LeftForeArm": Vector3(0.55, 0.0, 0.0),
					"LeftUpLeg": Vector3(0.42, 0.0, 0.05),
					"RightUpLeg": Vector3(-0.32, 0.0, -0.05),
					"LeftLeg": Vector3(-0.55, 0.0, 0.0),
					"RightLeg": Vector3(-0.15, 0.0, 0.0),
					"RightFoot": Vector3(0.50, 0.60, 0.0),
				}
			return {
				"Hips": Vector3(-0.04, -0.35, 0.0),
				"Spine": Vector3(-0.16, -0.42, 0.0),
				"Spine1": Vector3(-0.10, -0.26, 0.0),
				"Head": Vector3(0.05, 0.40, 0.0),
				"RightArm": Vector3(2.55, -0.45, -0.55),
				"RightForeArm": Vector3(0.85, 0.0, 0.0),
				"LeftArm": Vector3(2.20, 0.35, 0.30),
				"LeftForeArm": Vector3(1.10, 0.0, 0.0),
			}

func _lerp_pose(a: Dictionary, b: Dictionary, k: float) -> Dictionary:
	var out := {}
	for bone in b:
		out[bone] = (a.get(bone, Vector3.ZERO) as Vector3).lerp(b[bone], k)
	for bone in a:
		if not out.has(bone):
			out[bone] = (a[bone] as Vector3).lerp(Vector3.ZERO, k)
	return out

func _swing_pose() -> Dictionary:
	var s: Dictionary = STRIKES[_swing_kind]
	var wind := float(s["wind"])
	var contact_t := wind + float(s["strike"])
	var hold_end := contact_t + float(s["hold"])
	var total := hold_end + float(s["recover"])
	var guard := _pose_guard(0.0)
	var loaded := _pose_strike(_swing_kind, false)
	var extended := _pose_strike(_swing_kind, true)
	if _swing_t < wind:
		# Anticipation: ease INTO the load (slow start, coiled end).
		# Chained blows blend from the previous move's live pose.
		var from_pose: Dictionary = _chain_from_pose if not _chain_from_pose.is_empty() else guard
		var k := _swing_t / wind
		return _lerp_pose(from_pose, loaded, k * k * (3.0 - 2.0 * k))
	if _swing_t < contact_t:
		# Strike: explosive ease-out — most travel in the first half.
		var k := (_swing_t - wind) / float(s["strike"])
		return _lerp_pose(loaded, extended, 1.0 - pow(1.0 - k, 3.0))
	if _swing_t < hold_end:
		return extended # fist dwells on the target — weight reads
	# Recovery: soft return to guard, slight overshoot settle.
	var k := (_swing_t - hold_end) / maxf(total - hold_end, 0.001)
	return _lerp_pose(extended, guard, k * k * (3.0 - 2.0 * k))

func _apply_pose(_delta: float) -> void:
	if _skel == null or not bool(_dir.call("on_foot")):
		return
	if bool(_hero.get("is_seated")) or int(_hero.get("jump_phase")) != 0:
		return
	var pose: Dictionary = {}
	var weight := 0.0
	if _swing_kind >= 0:
		pose = _swing_pose()
		weight = 1.0
	elif _dodge_t > 0.0:
		var k := sin(PI * (1.0 - _dodge_t / DODGE_TIME))
		pose = {
			"Hips": Vector3(0.35 * k, 0.0, 0.0),
			"Spine": Vector3(0.45 * k, 0.0, 0.0),
			"Head": Vector3(-0.35 * k, 0.0, 0.0),
			"LeftArm": Vector3(0.7 * k, 0.0, 0.45 * k),
			"RightArm": Vector3(0.7 * k, 0.0, -0.45 * k),
			"LeftForeArm": Vector3(0.8 * k, 0.0, 0.0),
			"RightForeArm": Vector3(0.8 * k, 0.0, 0.0),
			"LeftUpLeg": Vector3(0.75 * k, 0.0, 0.05),
			"RightUpLeg": Vector3(0.55 * k, 0.0, -0.05),
			"LeftLeg": Vector3(-1.05 * k, 0.0, 0.0),
			"RightLeg": Vector3(-0.85 * k, 0.0, 0.0),
		}
		weight = 1.0
	elif _block_w > 0.03:
		pose = _lerp_pose(_pose_guard(1.0), _pose_block(), _block_w)
		weight = maxf(_guard_w, _block_w)
	elif _guard_w > 0.03:
		pose = _pose_guard(1.0)
		weight = _guard_w
	if _hurt_t > 0.0:
		# Flinch layers over whatever else: head snaps, torso recoils.
		var h := _hurt_t * _hurt_t
		# Directional: front hit (local.y>0) recoils back, back hit
		# pitches forward, side hit rolls + turns away from the blow.
		var fx := _hurt_local.x
		var fy := _hurt_local.y
		var flinch := {
			"Hips": Vector3(-0.10 * h * fy, 0.14 * h * fx, -0.10 * h * fx),
			"Spine": Vector3(-0.26 * h * fy, 0.32 * h * fx, -0.16 * h * fx),
			"Spine1": Vector3(-0.18 * h * fy, 0.22 * h * fx, -0.10 * h * fx),
			"Head": Vector3(-0.46 * h * fy, 0.50 * h * fx, -0.14 * h * fx),
			"LeftArm": Vector3(0.55 * h, 0.0, 0.55 * h),
			"RightArm": Vector3(0.55 * h, 0.0, -0.55 * h),
			"LeftUpLeg": Vector3(0.22 * h * fy, 0.0, 0.06 * h * fx),
			"RightUpLeg": Vector3(-0.18 * h * fy, 0.0, -0.06 * h * fx),
		}
		for bone in flinch:
			pose[bone] = (pose.get(bone, Vector3.ZERO) as Vector3) + flinch[bone]
		weight = maxf(weight, h)
	if weight <= 0.01:
		return
	# WS-B: clip owns the swing/dodge pose; overlay accents at 0.35.
	if (_swing_kind >= 0 or _dodge_t > 0.0) and _hero.has_method("anim_graph_active") \
			and bool(_hero.call("anim_graph_active")):
		# Clip-owned moves accent lightly; procedural moves (hook /
		# uppercut / grab, no dedicated clip) carry more pose weight.
		weight *= [0.35, 0.35, 0.55, 0.35, 0.60, 0.30, 0.45, 0.65][_swing_kind] \
			if _swing_kind >= 0 else 0.35
	# Crouch dip: guard/swing lowers the hips a touch (weight sits in
	# the legs). Bone-pose offset, rewritten by the clip each frame,
	# so it can never accumulate between physics frames.
	var hips_idx: int = _bone_idx.get("Hips", -1)
	if hips_idx >= 0:
		var dip := 0.055 * weight
		if _dodge_t > 0.0:
			dip = 0.16 * sin(PI * (1.0 - _dodge_t / DODGE_TIME))
		_skel.set_bone_pose_position(hips_idx,
			_skel.get_bone_pose_position(hips_idx) + Vector3(0, -dip, 0))
	for bone in pose:
		var idx: int = _bone_idx.get(bone, -1)
		if idx < 0:
			continue
		var offset_q := Quaternion.from_euler((pose[bone] as Vector3) * weight)
		_skel.set_bone_pose_rotation(idx,
			_skel.get_bone_pose_rotation(idx) * offset_q)

## FIX WS-B pooled combat VFX. Three GPUParticles3D systems built
## once (spark / dust / burst), amount fixed at build and NEVER
## scaled via amount_ratio (Phase 6 bug); per-move character comes
## from which pool fires, where, and the ring/shake/slow-mo layer.
func _make_burst(name_: String, amount: int, color: Color, size: float,
		vel: float, gravity: float, lifetime: float) -> GPUParticles3D:
	var fx := GPUParticles3D.new()
	fx.name = name_
	fx.amount = amount
	fx.lifetime = lifetime
	fx.one_shot = true
	fx.explosiveness = 0.92
	fx.local_coords = false
	fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fx.visibility_aabb = AABB(Vector3(-4, -4, -4), Vector3(8, 8, 8))
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0.45, 0)
	pm.spread = 68.0
	pm.initial_velocity_min = vel * 0.45
	pm.initial_velocity_max = vel
	pm.gravity = Vector3(0, gravity, 0)
	pm.damping_min = 1.2
	pm.damping_max = 2.4
	pm.scale_min = 0.55
	pm.scale_max = 1.25
	pm.color = color
	fx.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.vertex_color_use_as_albedo = true
	quad.material = m
	fx.draw_pass_1 = quad
	add_child(fx)
	return fx

func _ensure_fx() -> void:
	if _fx_spark != null and is_instance_valid(_fx_spark):
		return
	_fx_spark = _make_burst("MeleeSparkFX", 18,
		Color(1.0, 0.82, 0.38, 0.85), 0.13, 3.4, -2.6, 0.34)
	_fx_dust = _make_burst("MeleeDustFX", 22,
		Color(0.82, 0.72, 0.55, 0.42), 0.34, 2.2, -0.7, 0.62)
	_fx_burst = _make_burst("MeleeBurstFX", 30,
		Color(1.0, 0.52, 0.18, 0.9), 0.17, 4.6, -3.0, 0.45)

func _burst(fx: GPUParticles3D, pos: Vector3) -> void:
	_ensure_fx()
	var use := fx
	if use == null or not is_instance_valid(use):
		use = _fx_spark
	use.global_position = pos
	use.restart()

## Per-move impact character: jab = tight gold tick, cross = bigger
## gold, hook/uppercut = orange burst, kick/finisher = boot dust +
## burst (finisher adds the shockwave ring), bat = dust + gold.
func _spawn_move_fx(pos: Vector3) -> void:
	_ensure_fx()
	impact_fx_count += 1
	match _swing_kind:
		K_JAB:
			_burst(_fx_spark, pos)
		K_CROSS, K_BAT:
			_burst(_fx_spark, pos)
			_burst(_fx_dust, pos + Vector3(0, -0.5, 0))
			dust_bursts += 1
		K_HOOK, K_UPPER:
			_burst(_fx_burst, pos)
			_burst(_fx_spark, pos)
		K_KICK:
			_burst(_fx_dust, pos)
			_burst(_fx_spark, pos)
			dust_bursts += 1
		K_FINISHER:
			_burst(_fx_burst, pos)
			_burst(_fx_dust, pos + Vector3(0, -0.45, 0))
			dust_bursts += 1
			_spawn_ring(_dir.call("player_pos") + Vector3(0, 0.12, 0),
				3.8, Color(1.0, 0.55, 0.2, 0.9))
		_:
			_burst(_fx_spark, pos)

## Shockwave ring: pooled flat torus scaling out + fading (finisher,
## throw, KO). 3 rings max, reused round-robin by oldest.
func _spawn_ring(pos: Vector3, max_r: float, color: Color) -> void:
	shockwaves += 1
	var entry: Dictionary = {}
	for e in _rings:
		if float(e["t"]) >= float(e["dur"]):
			entry = e
			break
	if entry.is_empty():
		if _rings.size() >= 3:
			entry = _rings[0]
		else:
			var mi := MeshInstance3D.new()
			mi.name = "MeleeShockwave"
			var torus := TorusMesh.new()
			torus.inner_radius = 0.86
			torus.outer_radius = 1.0
			torus.rings = 40
			torus.ring_segments = 6
			mi.mesh = torus
			var mat := StandardMaterial3D.new()
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.no_depth_test = false
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
			entry = {"node": mi, "mat": mat, "t": 9.0, "dur": 0.45,
				"max_r": 3.0, "color": color}
			_rings.append(entry)
	entry["t"] = 0.0
	entry["dur"] = 0.45
	entry["max_r"] = max_r
	entry["color"] = color
	var node := entry["node"] as MeshInstance3D
	node.global_position = pos
	node.scale = Vector3(0.25, 0.35, 0.25)
	node.visible = true

func _update_vfx(delta: float) -> void:
	for e in _rings:
		if float(e["t"]) >= float(e["dur"]):
			continue
		e["t"] = float(e["t"]) + delta
		var k := clampf(float(e["t"]) / float(e["dur"]), 0.0, 1.0)
		var r := lerpf(0.25, float(e["max_r"]), 1.0 - pow(1.0 - k, 2.5))
		var node := e["node"] as MeshInstance3D
		node.scale = Vector3(r, 0.35, r)
		var c: Color = e["color"]
		c.a *= (1.0 - k)
		(e["mat"] as StandardMaterial3D).albedo_color = c
		if k >= 1.0:
			node.visible = false
	if not _pending_dust.is_empty():
		var keep: Array = []
		for d in _pending_dust:
			d["t"] = float(d["t"]) - delta
			if float(d["t"]) <= 0.0:
				_burst(_fx_dust, d["pos"])
				dust_bursts += 1
			else:
				keep.append(d)
		_pending_dust = keep

## While grabbed, the enemy is pinned in front of the hero (collar
## grip) and turned to face him; the throw releases the pin.
func _update_grab_pin(_delta: float) -> void:
	if _grab_node == null or not is_instance_valid(_grab_node) \
			or _grab_thrown or _swing_kind != K_GRAB:
		return
	var fwd: Vector3 = _dir.call("hero_forward")
	var pin: Vector3 = _dir.call("player_pos") + fwd * 1.02
	pin.y = _grab_node.global_position.y
	_grab_node.global_position = _grab_node.global_position.lerp(pin, 0.55)
	var to_hero: Vector3 = _dir.call("player_pos") - _grab_node.global_position
	to_hero.y = 0.0
	if to_hero.length_squared() > 0.01:
		_grab_node.rotation.y = atan2(-to_hero.x, -to_hero.z)

# ------------------------------------------------------- combat HUD
## Combo counter + move name + K.O. — visible only in the moment,
## never permanent screen furniture (Ashraf: no clutter).
func _build_combat_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "MeleeCombatHUD"
	layer.layer = 40
	add_child(layer)
	_combo_label = _hud_label(layer, 36, Color(1.0, 0.78, 0.30))
	_combo_label.anchor_left = 1.0
	_combo_label.anchor_right = 1.0
	_combo_label.offset_left = -330
	_combo_label.offset_right = -36
	_combo_label.offset_top = 150
	_combo_label.offset_bottom = 200
	_combo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_move_label = _hud_label(layer, 30, Color(1, 1, 1))
	_move_label.anchor_left = 0.5
	_move_label.anchor_right = 0.5
	_move_label.offset_left = -220
	_move_label.offset_right = 220
	_move_label.offset_top = 104
	_move_label.offset_bottom = 146
	_move_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ko_label = _hud_label(layer, 88, Color(1.0, 0.30, 0.18))
	_ko_label.anchor_left = 0.5
	_ko_label.anchor_right = 0.5
	_ko_label.anchor_top = 0.5
	_ko_label.anchor_bottom = 0.5
	_ko_label.offset_left = -260
	_ko_label.offset_right = 260
	_ko_label.offset_top = -150
	_ko_label.offset_bottom = -40
	_ko_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ko_label.text = "K.O.!"
	_ko_label.pivot_offset = Vector2(260, 55)
	for l in [_combo_label, _move_label, _ko_label]:
		l.visible = false
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE

func _hud_label(parent: Node, size_: int, color: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size_)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 8)
	parent.add_child(l)
	return l

func _show_move_label(text: String) -> void:
	if _move_label == null:
		return
	_move_label.text = text
	_move_label.visible = true
	_move_label.modulate = Color(1, 1, 1, 1)
	_move_label_t = 0.85

func _update_combat_hud(delta: float) -> void:
	if _combo_label == null:
		return
	if combo_hits >= 2:
		_combo_label.visible = true
		_combo_label.text = ("x%d FINISHER READY!" % combo_hits) \
			if combo_hits >= FINISHER_COMBO else ("x%d COMBO" % combo_hits)
		_combo_label.modulate = Color(1, 1, 1,
			clampf(_combo_timer / 0.5, 0.25, 1.0))
	else:
		_combo_label.visible = false
	if _move_label_t > 0.0:
		_move_label_t -= delta
		_move_label.modulate = Color(1, 1, 1,
			clampf(_move_label_t / 0.35, 0.0, 1.0))
		if _move_label_t <= 0.0:
			_move_label.visible = false
	if _ko_label_t > 0.0:
		_ko_label_t -= delta
		var k := clampf(_ko_label_t / 1.15, 0.0, 1.0)
		_ko_label.scale = Vector2.ONE * lerpf(1.0, 1.6, k)
		_ko_label.modulate = Color(1, 1, 1, clampf(k / 0.35, 0.0, 1.0))
		if _ko_label_t <= 0.0:
			_ko_label.visible = false

func _apply_shake(delta: float) -> void:
	var cam = _hero.get("camera")
	if cam == null or not is_instance_valid(cam):
		return
	if _shake > 0.0005:
		_shake = maxf(0.0, _shake - delta * 0.065)
		# Program 7: shake via frustum offsets ONLY. Writing
		# cam.position here zeroed the SpringArm child camera into
		# the hero's chest every frame (invisible-player bug).
		# P10-2A: directional kick + small jitter (was pure random
		# noise, which read as vibration, not weight).
		(cam as Camera3D).h_offset = _shake_dir * _shake * 0.85 \
			+ _rng.randf_range(-_shake, _shake) * 0.35
		(cam as Camera3D).v_offset = -_shake * 0.45 \
			+ _rng.randf_range(-_shake, _shake) * 0.30
	elif (cam as Camera3D).h_offset != 0.0 or (cam as Camera3D).v_offset != 0.0:
		(cam as Camera3D).h_offset = 0.0
		(cam as Camera3D).v_offset = 0.0

# ------------------------------------------------------------- enemy AI
## Faction-NPC melee brain, called by CrimePoliceWeaponSystem's ATTACK
## branch via the director (external_melee_ai). The NPC node itself is
## a capsule + optional Nathan LOD; we pose what exists: facing, guard
## bounce/tilt on the visual roots, telegraphed wind-up lean, strike
## lunge. Spacing/circling replace the old stand-and-metronome.
## PROF WS-C: lateral step-out direction if this foe is hidden
## behind the hero from the camera (beyond hero, inside hero
## silhouette corridor). ZERO when already visible beside hero.
func _silhouette_avoid(npc: Node3D, f: Dictionary,
		ppos: Vector3) -> Vector3:
	if _dir == null or not _dir.has_method("camera_pos"):
		return Vector3.ZERO
	var cam: Vector3 = _dir.call("camera_pos")
	var hero_p := ppos + Vector3(0, 1.55, 0)
	var axis := hero_p - cam
	var axis_len := axis.length()
	if axis_len < 0.5:
		return Vector3.ZERO
	axis /= axis_len
	var to_npc := npc.global_position + Vector3(0, 1.2, 0) - cam
	var along := to_npc.dot(axis)
	if along < axis_len + 0.3:
		return Vector3.ZERO
	var lateral := to_npc - axis * along
	var clear_r := 0.60 * (along / axis_len) + 0.15
	if lateral.length() >= clear_r:
		f["in_silhouette"] = false
		return Vector3.ZERO
	var cam_r := axis.cross(Vector3.UP)
	cam_r = cam_r.normalized() if cam_r.length_squared() > 0.001 \
		else Vector3.RIGHT
	var lat_r := lateral.dot(cam_r)
	var side := signf(lat_r) if absf(lat_r) > 0.08 \
		else float(f.get("circle_dir", 1.0))
	if not bool(f.get("in_silhouette", false)):
		f["in_silhouette"] = true
		if not bool(f.get("stepout_counted", false)):
			f["stepout_counted"] = true
			silhouette_stepouts += 1
	return cam_r * side

func foe_tick(npc: Node3D, delta: float, dmg: float, speed: float) -> void:
	var id := npc.get_instance_id()
	if not _foes.has(id):
		_foes[id] = {"node": npc, "state": "approach", "t": 0.0,
			"cd": _rng.randf_range(0.4, 1.1), "circle_dir": 1.0 if _rng.randf() < 0.5 else -1.0,
			"circle_t": _rng.randf_range(1.2, 2.6), "kb_vel": Vector3.ZERO,
			"stagger": 0.0, "phase": _rng.randf() * TAU}
	var f: Dictionary = _foes[id]
	f["node"] = npc
	var ppos: Vector3 = _dir.call("player_pos")
	var to_p := ppos - npc.global_position
	to_p.y = 0.0
	var dist := to_p.length()
	var fwd := to_p / maxf(dist, 0.01)
	# Knockback velocity from player blows (director feeds foe_kb()).
	var kb: Vector3 = f["kb_vel"]
	if kb.length_squared() > 0.0004:
		npc.global_position += kb * delta
		f["kb_vel"] = kb * exp(-5.5 * delta)
	# Face the player (old AI never turned — punches came from statues).
	if dist > 0.05:
		var target_yaw := atan2(-fwd.x, -fwd.z)
		npc.rotation.y = lerp_angle(npc.rotation.y, target_yaw,
			clampf(9.0 * delta, 0.0, 1.0))
	f["cd"] = maxf(0.0, float(f["cd"]) - delta)
	f["t"] = float(f["t"]) + delta
	# Stagger interrupts everything (getting hit stops their swing).
	if float(f["stagger"]) > 0.0:
		f["stagger"] = maxf(0.0, float(f["stagger"]) - delta)
		f["state"] = "stagger"
		var kb_local: Vector3 = f.get("kb_local", Vector3(0, 0, 1))
		# SHOOTFIX WS-C: stagger lean thrown harder so a hit foe
		# visibly reels at 10-20 m, not just up close.
		_foe_pose(npc, -0.50 * clampf(kb_local.z, -1.0, 1.0),
			0.44 * clampf(kb_local.x, -1.0, 1.0), f)
		if float(f["stagger"]) <= 0.0:
			f["state"] = "circle"
			f["t"] = 0.0
			f["cd"] = maxf(float(f["cd"]), 0.55)
		return
	# Phase 5 WS-A: ranged foes (gang/police shooters, marked by
	# their systems via meta) fight at range instead of charging
	# into melee while shooting — the old behaviour for every
	# ATTACK npc. Cover/flank/retreat live here; firing, bursts
	# and reload timing live in GangSystem/PoliceSystem.
	if npc.has_meta("combat_ranged") and bool(npc.get_meta("combat_ranged")):
		# READY-ANIM: ranged foes aim with the ready clip
		# (Pistol_Aim_Neutral; Mixamo bodies route to the
		# downloaded Pistol Idle), not a code lean.
		var rg = npc.get("anim_graph")
		if rg != null and rg.has_method("set_upper_loop"):
			rg.set_upper_loop("wsb/Pistol_Aim_Neutral", 0.85)
		_ranged_foe_tick(npc, f, delta, speed, ppos, dist, fwd)
		return
	# Phase 5 WS-A (finish): badly hurt gang rushers break off and
	# fall back toward home instead of brawling to the death;
	# police (faction 3) never retreat. Suppressed rushers also
	# hesitate/strafe under fire instead of charging through it.
	var foe_faction := int(npc.get("faction"))
	var foe_hp_frac := float(npc.get("hp")) \
		/ maxf(float(npc.get("max_hp")), 1.0)
	if foe_faction in [1, 2, 4] and foe_hp_frac < 0.18 and dist < 22.0:
		var home2: Vector3 = npc.get("home_pos")
		var away2 := (-fwd * 1.3
			+ (home2 - npc.global_position).normalized() * 0.7)
		away2.y = 0.0
		if away2.length_squared() > 0.01:
			npc.global_position += away2.normalized() * speed * 1.1 * delta
		npc.set_meta("combat_state", "retreat")
		if str(f.get("ranged_state", "")) != "retreat":
			retreats += 1
		f["ranged_state"] = "retreat"
		_foe_pose(npc, 0.14, float(f["circle_dir"]) * 0.08, f)
		return
	if Time.get_ticks_msec() \
			< int(npc.get_meta("combat_suppressed_until", 0)) and dist > 3.0:
		var side_s := Vector3(-fwd.z, 0, fwd.x) * float(f["circle_dir"])
		npc.global_position += (side_s * 0.8 - fwd * 0.25
			+ _silhouette_avoid(npc, f, ppos) * 1.1).normalized() \
			* speed * 0.55 * delta
		npc.set_meta("combat_state", "suppressed")
		_foe_pose(npc, 0.22, float(f["circle_dir"]) * 0.12, f)
		return
	# PROF WS-C: gang rushers no longer sprint straight into melee
	# while the player is shooting at them (integration: 18 m rifle
	# target at melee in seconds, scramble hid the weapon read).
	# Under recent gunfire / aimed gun, gang foes at 4.5-26 m hold
	# a 6.5-10 m band — strafing, edging in slowly — for a per-foe
	# budget (~2.2-3.4 s), then commit to the rush so they never
	# freeze forever. Police excluded (arrest must still close).
	var now_ms := Time.get_ticks_msec()
	var under_fire := _dir != null and (
		now_ms - int(_dir.get("last_gunshot_msec")) < 2600
		or (_dir.has_method("is_aiming_weapon")
			and bool(_dir.call("is_aiming_weapon"))))
	if not under_fire:
		f["gun_hold_t"] = 0.0
	elif foe_faction in [1, 2, 4] and dist > 4.5 and dist < 26.0:
		var budget := 2.2 + fmod(float(f["phase"]), 1.2)
		if float(f.get("gun_hold_t", 0.0)) < budget:
			if float(f.get("gun_hold_t", 0.0)) <= 0.0:
				gunfire_holds += 1
			f["gun_hold_t"] = float(f.get("gun_hold_t", 0.0)) + delta
			var side_h := Vector3(-fwd.z, 0, fwd.x) \
				* float(f["circle_dir"])
			var move_h: Vector3
			var spd_h: float
			if dist > 10.0:
				move_h = fwd * 0.55 + side_h * 0.75
				spd_h = speed * 0.34 # edge in, don't charge
			elif dist < 6.5:
				move_h = -fwd * 0.45 + side_h * 0.9
				spd_h = speed * 0.42 # give ground, keep facing
			else:
				move_h = side_h + fwd * clampf((dist - 8.0) * 0.12,
					-0.3, 0.3)
				spd_h = speed * 0.38 # strafe in the band
			move_h += _silhouette_avoid(npc, f, ppos) * 1.2
			npc.global_position += move_h.normalized() * spd_h * delta
			npc.set_meta("combat_state", "gunfire_hold")
			_foe_pose(npc, 0.20, float(f["circle_dir"]) * 0.12, f)
			return
	npc.set_meta("combat_state", "melee")
	match str(f["state"]):
		"approach":
			_foe_pose(npc, 0.06, 0.0, f)
			if dist > 2.6:
				# Phase 5 WS-A: rushers approach on a flank arc
				# (own circle_dir) instead of single-file at the
				# player, so a group spreads around him.
				var side_a := Vector3(-fwd.z, 0, fwd.x) \
					* float(f["circle_dir"])
				var arc := clampf((dist - 2.6) / 7.0, 0.0, 0.55)
				var move_a := fwd + side_a * arc
				# SHOOTFIX WS-C: an officer caught in the player's
				# aim lane (PoliceSystem flags it) strafes out of
				# the corridor while closing instead of walking
				# down the barrel and filling the camera.
				if npc.has_meta("lane_avoid"):
					var avoid: Vector3 = npc.get_meta("lane_avoid")
					if avoid.length_squared() > 0.01:
						move_a += avoid.normalized() * 1.15
				# PROF WS-C: step out from directly behind the
				# hero (pistol target was invisible, feedback
				# floated over hero's head, integration 4.0 s).
				move_a += _silhouette_avoid(npc, f, ppos) * 1.35
				npc.global_position += move_a.normalized() \
					* speed * delta
			elif dist > 1.95:
				npc.global_position += fwd * speed * 0.55 * delta
			else:
				f["state"] = "circle"
				f["t"] = 0.0
		"circle":
			# Hold striking distance, strafe around the player, bounce
			# in guard; flip direction now and then. Attack only when
			# the cooldown says so — reads as thinking, not a metronome.
			f["circle_t"] = float(f["circle_t"]) - delta
			if float(f["circle_t"]) <= 0.0:
				f["circle_dir"] = -float(f["circle_dir"])
				f["circle_t"] = _rng.randf_range(1.0, 2.4)
			var side := Vector3(-fwd.z, 0, fwd.x) * float(f["circle_dir"])
			var radial := clampf((dist - 1.95) * 1.6, -1.0, 1.0)
			var move := (side * 0.85 + fwd * radial
				+ _silhouette_avoid(npc, f, ppos) * 0.9).normalized()
			npc.global_position += move * speed * 0.42 * delta
			_foe_pose(npc, 0.10, float(f["circle_dir"]) * 0.10, f)
			if float(f["cd"]) <= 0.0 and dist < 2.35 and bool(_dir.call("on_foot")) \
					and _attack_token_free(id):
				f["state"] = "windup"
				f["t"] = 0.0
				enemy_swings += 1
				# READY-ANIM: enemy strike is a ready clip
				# (Mixamo bodies route Punch/Kick to the
				# downloaded Punching/Mma Kick), fired at
				# windup so it spans telegraph+strike+recover.
				var eg = npc.get("anim_graph")
				if eg != null and eg.has_method("oneshot_full"):
					var atk: String = ["wsb/Punch_Jab", "wsb/Punch_Cross",
						"wsd/Melee_Hook", "wsb/Kick_Right"][
						enemy_swings % 4]
					eg.oneshot_full(atk, 1.25)
			elif dist > 3.4:
				f["state"] = "approach"
		"windup":
			# Telegraph: lean back, fist cocks — player can block/dodge/
			# step out. 0.34 s is fair at human reaction speed.
			# Program 9 WS1: step in during wind-up so the strike
			# starts inside honest fist range, not whiffing from
			# the 1.95 m circling distance.
			if dist > 1.55:
				npc.global_position += fwd * speed * 0.45 * delta
			var k := clampf(float(f["t"]) / 0.34, 0.0, 1.0)
			_foe_pose(npc, lerpf(0.10, -0.34, k), 0.22 * k, f)
			if float(f["t"]) >= 0.34:
				f["state"] = "strike"
				f["t"] = 0.0
				f["struck"] = false
		"strike":
			var k := clampf(float(f["t"]) / 0.13, 0.0, 1.0)
			_foe_pose(npc, lerpf(-0.34, 0.42, 1.0 - pow(1.0 - k, 3.0)), -0.28 * k, f)
			npc.global_position += fwd * 1.5 * delta # lunge in
			if not bool(f.get("struck", false)) and float(f["t"]) >= 0.10:
				f["struck"] = true
				# Contact frame: only lands if still in range + arc.
				if dist < 2.35:
					var dealt := hurt_player(dmg, npc.global_position, false)
					if dealt > 0.0:
						enemy_contacts += 1
				else:
					_dir.call("_log", "melee enemy swing whiffed (dist=%.2f)" % dist)
			if float(f["t"]) >= 0.16:
				f["state"] = "recover"
				f["t"] = 0.0
		"recover":
			var k := clampf(float(f["t"]) / 0.55, 0.0, 1.0)
			_foe_pose(npc, lerpf(0.42, 0.10, k * k), 0.0, f)
			if float(f["t"]) >= 0.55:
				f["state"] = "circle"
				f["t"] = 0.0
				f["cd"] = _rng.randf_range(0.55, 1.15)
		_:
			f["state"] = "approach"

## Phase 5 WS-A fairness: at most 2 melee foes wind up / strike at
## once; the rest keep circling. A 4-man gang no longer lands 4
## telegraphed blows in the same frame.
func _attack_token_free(self_id: int) -> bool:
	var active := 0
	for oid in _foes.keys():
		if oid == self_id:
			continue
		var of: Dictionary = _foes[oid]
		if str(of.get("state", "")) in ["windup", "strike"]:
			active += 1
	return active < 2

## Phase 5 WS-A: is the chest-height line from->to blocked by world
## geometry (layer 1)? Shared cover/LOS test for ranged foes.
func _los_blocked(from_pos: Vector3, to_pos: Vector3) -> bool:
	var space := _hero.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(
		from_pos + Vector3(0, 1.30, 0), to_pos + Vector3(0, 1.15, 0), 1 | 2)
	q.exclude = [_hero.get_rid()]
	return not space.intersect_ray(q).is_empty()

## Phase 5 WS-A cover search: sample a ring around the foe, keep
## points the player cannot see (chest ray blocked), reachable
## without crossing a wall, and inside a useful range band.
## Re-evaluated on a staggered timer, not every frame.
func _find_cover(npc: Node3D, ppos: Vector3) -> Vector3:
	var best := Vector3.INF
	var best_score := -1.0e9
	var base_ang := _rng.randf() * TAU
	for i in range(10):
		var ang := base_ang + TAU * float(i) / 10.0
		var radius := 3.5 + float(i % 3) * 2.0
		var cand := npc.global_position \
			+ Vector3(cos(ang) * radius, 0, sin(ang) * radius)
		cand.y = npc.global_position.y
		var d_player := Vector2(cand.x - ppos.x, cand.z - ppos.z).length()
		if d_player < 7.0 or d_player > 30.0:
			continue
		if not _los_blocked(ppos, cand):
			continue # player can see it: not cover
		if _los_blocked(npc.global_position, cand):
			continue # wall between foe and cover point
		var score := -radius * 2.0 - absf(d_player - 16.0) * 0.8
		# SHOOTFIX WS-C: prefer cover on the officer's assigned
		# flank side, so the squad spreads around the lane instead
		# of both officers stacking in front of the camera.
		if npc.has_meta("combat_flank_sign"):
			var to_p2 := ppos - npc.global_position
			to_p2.y = 0.0
			if to_p2.length_squared() > 0.04:
				var fwd2 := to_p2.normalized()
				var side2 := Vector3(-fwd2.z, 0, fwd2.x) \
					* float(npc.get_meta("combat_flank_sign"))
				score += (cand - npc.global_position).dot(side2) * 1.4
		if score > best_score:
			best_score = score
			best = cand
	return best

## Phase 5 WS-A ranged-foe movement brain. States (mirrored to
## npc meta "combat_state" for HUD/harness): advance / flank /
## hold (shooting stance) / cover / reload_cover / retreat.
## Firing itself is owned by GangSystem/PoliceSystem, which set
## meta combat_reload_until / combat_suppressed_until (msec) and
## combat_flank_sign (+1/-1 squad side).
func _ranged_foe_tick(npc: Node3D, f: Dictionary, delta: float,
		speed: float, ppos: Vector3, dist: float, fwd: Vector3) -> void:
	var now := Time.get_ticks_msec()
	var faction := int(npc.get("faction"))
	var hp_frac := float(npc.get("hp")) / maxf(float(npc.get("max_hp")), 1.0)
	var reloading := now < int(npc.get_meta("combat_reload_until", 0))
	var suppressed := now < int(npc.get_meta("combat_suppressed_until", 0))
	var flank_sign := float(npc.get_meta("combat_flank_sign", f["circle_dir"]))
	# SHOOTFIX WS-C: officers hold a wider band (16-22 m) — at
	# 15 m with the old band they crowded the aim lane and the
	# camera; cover/flank movement below does the rest.
	var band_lo := 16.0 if faction == 3 else 13.5
	var band_hi := 22.0 if faction == 3 else 19.0
	var side := Vector3(-fwd.z, 0, fwd.x) * flank_sign
	f["cover_t"] = float(f.get("cover_t", 0.0)) - delta
	f["repos_t"] = float(f.get("repos_t", _rng.randf_range(0.5, 2.0))) - delta
	# Retreat: badly hurt gang members fall back toward home/cover
	# instead of dying in place; police hold and use cover.
	if faction != 3 and hp_frac < 0.24 and dist < 26.0:
		var home: Vector3 = npc.get("home_pos")
		var away := (-fwd * 1.4 + (home - npc.global_position).normalized() * 0.6)
		away.y = 0.0
		if away.length_squared() > 0.01:
			npc.global_position += away.normalized() * speed * 1.12 * delta
		npc.set_meta("combat_state", "retreat")
		if str(f.get("ranged_state", "")) != "retreat":
			retreats += 1
		f["ranged_state"] = "retreat"
		_foe_pose(npc, 0.16, flank_sign * 0.08, f)
		return
	# Cover: while reloading, suppressed, or hurt, get behind
	# something solid; peek from there (firing systems check LOS).
	var want_cover := reloading or suppressed or hp_frac < 0.38
	if want_cover:
		var cover: Vector3 = f.get("cover_pos", Vector3.INF)
		if (cover == Vector3.INF or float(f["cover_t"]) <= 0.0) \
				and dist > 5.0:
			cover = _find_cover(npc, ppos)
			f["cover_pos"] = cover
			f["cover_t"] = _rng.randf_range(2.2, 3.6)
		if cover != Vector3.INF:
			var to_c := cover - npc.global_position
			to_c.y = 0.0
			if to_c.length() > 0.7:
				npc.global_position += to_c.normalized() * speed * 1.08 * delta
				npc.set_meta("combat_state",
					"reload_cover" if reloading else "cover")
				if str(f.get("ranged_state", "")) not in ["cover", "reload_cover"]:
					cover_moves += 1
				f["ranged_state"] = "cover"
				_foe_pose(npc, 0.14, flank_sign * 0.10, f)
				return
			# At cover: crouch-lean, small peek strafe.
			npc.global_position += side * speed * 0.16 * delta \
				* sin(now * 0.0016 + float(f["phase"]))
			npc.set_meta("combat_state",
				"reload_cover" if reloading else "cover")
			f["ranged_state"] = "cover"
			_foe_pose(npc, 0.30, flank_sign * 0.12, f)
			return
		# No cover found: suppressed/reloading/hurt foes fall back
		# and strafe hard sideways (harder to hit, opening range)
		# instead of standing in the open trading fire.
		if dist > 5.0:
			npc.global_position += (side * 0.85 - fwd * 0.45).normalized() \
				* speed * 0.85 * delta
			npc.set_meta("combat_state",
				"reload_cover" if reloading else "cover")
			if str(f.get("ranged_state", "")) not in ["cover", "reload_cover"]:
				cover_moves += 1
			f["ranged_state"] = "cover"
			_foe_pose(npc, 0.18, flank_sign * 0.14, f)
			return
	# Range band + flanking reposition between shooting stances.
	var move := Vector3.ZERO
	var state := "hold"
	if dist > band_hi + 2.0:
		move = (fwd + side * 0.35).normalized()
		state = "advance"
	elif dist < band_lo - 3.5:
		move = (-fwd + side * 0.45).normalized() # backpedal, keep facing
		state = "flank"
	elif float(f["repos_t"]) > 0.0:
		move = side * 0.8 + fwd * clampf((dist - (band_lo + band_hi) * 0.5) * 0.08, -0.4, 0.4)
		move = move.normalized()
		state = "flank"
		if float(f["repos_t"]) <= delta:
			f["hold_t"] = _rng.randf_range(1.3, 2.4)
	else:
		# Shooting stance, then reposition to the other flank angle.
		# CARFIX WS-C: slow strafe while holding — planted feet +
		# static aim loop read as a frozen statue pointing mid-road.
		move = side * 0.32
		f["hold_t"] = float(f.get("hold_t", 1.6)) - delta
		if float(f["hold_t"]) <= 0.0:
			f["repos_t"] = _rng.randf_range(1.2, 2.4)
			flank_moves += 1
	npc.global_position += move * speed * (0.92 if state == "advance" else 0.62) * delta
	npc.set_meta("combat_state", state)
	f["ranged_state"] = state
	_foe_pose(npc, 0.10 if state != "hold" else 0.20, flank_sign * 0.10, f)

func _foe_pose(npc: Node3D, lean_x: float, twist_z: float, f: Dictionary) -> void:
	## Lean/twist/bounce on whichever visual root exists. Crime system
	## also writes rotation_degrees.z for flinch; we write x (lean) and
	## add z only while not flinching, to avoid fighting it.
	var bounce := sin(Time.get_ticks_msec() * 0.009 + float(f["phase"])) * 0.02
	# READY-ANIM: skeletal foes are owned by their ready clip;
	# code lean/twist/bounce only remains on the far capsule
	# (limbless LOD, no clip exists for it — stated plainly).
	for key in ["visual_mesh"]:
		var v = npc.get(key)
		if v != null and is_instance_valid(v) and (v as Node3D).visible:
			var node := v as Node3D
			if float(npc.get("flinch_t")) <= 0.0:
				node.rotation.x = lerpf(node.rotation.x, lean_x, 0.55)
			if float(npc.get("flinch_t")) <= 0.0:
				node.rotation.z = lerpf(node.rotation.z, twist_z, 0.4)

## Director feeds player-blow knockback/stagger into a foe.
func foe_kb(npc: Node3D, dir: Vector3, power: float, stagger_s: float) -> void:
	var id := npc.get_instance_id()
	if not _foes.has(id):
		_foes[id] = {"node": npc, "state": "stagger", "t": 0.0, "cd": 0.8,
			"circle_dir": 1.0, "circle_t": 1.5, "kb_vel": Vector3.ZERO,
			"stagger": 0.0, "phase": 0.0}
	var f: Dictionary = _foes[id]
	var d := dir
	d.y = 0.0
	if d.length_squared() > 0.01:
		f["kb_vel"] = d.normalized() * power
		# Blow direction in NPC space drives the stagger lean/roll.
		f["kb_local"] = npc.global_transform.basis.inverse() * d.normalized()
	f["stagger"] = maxf(float(f["stagger"]), stagger_s)
	f["state"] = "stagger"
	# READY-ANIM: hit reaction is the ready Hit clip.
	var hg = npc.get("anim_graph")
	if hg != null and hg.has_method("oneshot_full"):
		hg.oneshot_full("wsb/Hit_Chest", 1.35)
	f["t"] = 0.0

func foe_forget(npc: Node3D) -> void:
	_foes.erase(npc.get_instance_id())

func reset() -> void:
	_swing_kind = -1
	_buffered = false
	_buffered_kind = -1
	combo_hits = 0
	_combo_timer = 0.0
	_grab_node = null
	touch_block_held = false
	_combo_step = 0
	_guard_w = 0.0
	_block_w = 0.0
	_dodge_t = 0.0
	_hurt_t = 0.0
	_foes.clear()
	if _stop_active:
		Engine.time_scale = 1.0
		_stop_active = false
