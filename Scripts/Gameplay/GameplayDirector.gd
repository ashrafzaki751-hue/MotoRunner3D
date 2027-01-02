extends Node3D
## Program 3 / Phase B — GTA-style gameplay layer director.
##
## Architecture: this layer BUILDS ON the existing systems, it does not
## duplicate them:
##  - CrimePoliceWeaponSystem stays the canonical state for wanted
##    stars, player HP, weapon inventory/ammo, faction NPCs (gang +
##    police officers), arrest/jail and knockout/respawn. The director
##    registers as its attack_delegate and subscribes to its signals.
##  - CityServicesAndMissionsManager stays canonical for cash, fuel and
##    the old [M] waypoint missions; new missions pay into the same cash.
##  - TestPedestrianRealisticManager's pooled realistic peds get a
##    combat overlay here (health / flee / fight / KO / talk) without
##    editing the ped manager: mood is driven through the agent's own
##    state/target/speed fields and restored on recycle.
##  - InteriorManager.show_feedback is the toast channel (Arabic).
##  - GameAudio is called defensively (has_method + signature introspection):
##    the audio agent's recorded-sound API (play_punch / play_gunshot /
##    siren / stingers) is used when present, silently skipped otherwise.
## Sub-systems: WeaponRig (procedural held weapons + FX pools),
## PoliceSystem (police cars, pursuit, bust/escape), GangSystem
## (territories + hostility), MissionSystem (5 starter missions).
## Program 4 / Phase F (restart flow): wasted/busted no longer just
## flash an overlay — they raise a real game-over screen in GameFlowUI
## (group "game_flow_ui", show_game_over) with restart / continue /
## main-menu choices, and reset_run_state() below is the single
## in-process run reset (HP/money/wanted/weapons/mission chain;
## collectible progress is KEPT, GTA-style). GameFlowUI owns the
## screens + spawn teleport (TeleportService); this node owns state.
## Everything is procedural/shared-material: no new textures, capped
## combatants, lazy spawns — spawn residency impact is < 1 MB.

const WeaponRigScript := preload("res://Scripts/Gameplay/WeaponRig.gd")
const PoliceSystemScript := preload("res://Scripts/Gameplay/PoliceSystem.gd")
const GangSystemScript := preload("res://Scripts/Gameplay/GangSystem.gd")
const MissionSystemScript := preload("res://Scripts/Gameplay/MissionSystem.gd")
const MeleeSystemScript := preload("res://Scripts/Gameplay/MeleeSystem.gd")
const InteriorMgrScript := preload("res://Scripts/CityV2/InteriorManager.gd")

const W_FIST := 0
const W_PISTOL := 1
const W_SMG := 2
const W_SHOTGUN := 3
const W_BAT := 4
const W_RIFLE := 5 # Program 7 assault rifle
const WEAPON_AR := ["Fists", "Pistol", "SMG", "Shotgun", "", ""]
const WEAPON_EN := ["Fists", "Pistol", "Compact SMG", "Shotgun", "Bat", "Bolt Rifle"]
const WEAPON_ICONS := ["fist", "pistol", "smg", "shotgun", "bat", "rifle"]
# Shop prices by weapon id (buy = unlock + 2 mags reserve; re-buy = ammo).
const WEAPON_PRICE := {W_BAT: 100, W_SMG: 450, W_SHOTGUN: 600, W_RIFLE: 900}
const SHOP_POS := Vector3(568.5, 0.0, -158.0)
const SPAWN_POS := Vector3(561.0, 0.5, -176.0)

var hero: Node3D = null
var hero_state: Node = null
var crime: Node = null
var svc: Node = null
var ped_mgr: Node = null
var traffic: Node = null
var audio_node: Node = null

var rig: Node3D = null
var police: Node3D = null
var gangs: Node3D = null
var missions: Node3D = null
var melee: Node3D = null # Program 5 item 3: fighting realism

# Telemetry / verification surface
var events: Array[String] = []
var shots_fired: int = 0
var melee_swings: int = 0
var melee_hits: int = 0
var ped_kos: int = 0
var talks: int = 0
var pickups_taken: int = 0
var last_gunshot_msec: int = -100000
var projectile_hits: int = 0
var headshots: int = 0
var _bloom: float = 0.0 # recoil spread bloom, decays
var _recoil_owed: float = 0.0 # Phase 5 WS-A camera pitch to recover
var _aim_hold_t: float = 0.0 # keep aim pose briefly after firing
var last_gunshot_pos: Vector3 = Vector3.ZERO

var damage_numbers_shown: int = 0
var damage_numbers_coalesced: int = 0 # PROF2 WS-C burst merges
var _dmg_clock_ms: float = 0.0 # game-time clock for coalescing
var _dmg_numbers: Array = [] # pooled floating Label3D slots
var _dmg_idx: int = 0
# SHOOTFIX WS-C readable hit feedback at combat distance (10-20 m):
# pooled blood burst (expanding puff + flying droplets) layered over
# the WeaponRig spray, which alone read as a few dark specks.
var _hit_fx: Array = [] # pooled {puff,puff_mat,drops[],vels[],t,life,base}
var _hit_fx_idx: int = 0
var hit_bursts_shown: int = 0
# PROF WS-C: director-owned realistic blood (dark fine mist/droplets,
# small wound mark, irregular fading ground splat). Replaces the rig
# spray on flesh hits: its bright 0.105 m quads + 0.85x1.28 m flat
# pool read as cartoon blobs/spots on clothing (integration 4-8.5 s).
var _blood_pools: Array = [] # {node,mat,t,life,sx,sz}
var _blood_pool_idx: int = 0
var _blood_wounds: Array = [] # {node,mat,t,target,local}
var _blood_wound_idx: int = 0
var blood_pools_shown: int = 0
var blood_pools_merged: int = 0 # PROF2 WS-C nearby-pool growth
var blood_wounds_shown: int = 0
var _last_star_up_msec: int = -100000 # wanted escalation pacing
# Program 7 localization: English-primary, Arabic toggle.
var _loc_script: GDScript = null
var _loc_checked: bool = false
func _t(en: String, ar: String) -> String:
	if not _loc_checked:
		_loc_checked = true
		if ResourceLoader.exists("res://Scripts/Gameplay/Localization.gd"):
			_loc_script = load("res://Scripts/Gameplay/Localization.gd")
	if _loc_script != null:
		return str(_loc_script.call("t", en, ar))
	return en

func weapon_name(wid: int) -> String:
	return _t(WEAPON_EN[clampi(wid, 0, 5)], WEAPON_AR[clampi(wid, 0, 5)])

func weapon_icon_path(wid: int) -> String:
	return "res://Assets/UI/Weapons/%s.png" % WEAPON_ICONS[clampi(wid, 0, 5)]

var _rng := RandomNumberGenerator.new()
var _skeleton: Skeleton3D = null
var _fire_cd: float = 0.0
var _npc_falls: Dictionary = {} # instance id -> KO fall animation state
var _aiming: bool = false
var _death_t: float = -1.0 # WS-B: Death01 clip plays before knockout warp
var _hit_alt: bool = false
var _lmb_prev: bool = false
var _j_prev: bool = false
var _dodge_prev: bool = false
var _last_damage_msec: int = -100000
var _crime_cd: Dictionary = {} # key -> msec when next report allowed
var _ped_state: Dictionary = {} # instance id -> Dictionary
var _pickups: Array = []
var _shop_node: Node3D = null
var _objective_text: String = ""
# Phase F run-flow state. _run_started distinguishes the first Start
# after boot (keep persisted mission/collectible progress) from a
# Start after quit-to-menu (full run reset). See on_start_new_game().
var _run_started: bool = false
var _game_over_kind: String = "" # "" | "wasted" | "busted" while screen up
const START_CASH := 250 # CityServicesAndMissionsManager._player_cash default
var _hud_t: float = 0.0
var _overlay_t: float = 0.0
var _damage_flash_a: float = 0.0
var _hitmarker_t: float = 0.0
var _talk_lines: Array[String] = [
	"",
	"",
	"",
	"",
	"",
	"",
]
# P8-1 English twins (same order); _t picks per language.
const _TALK_LINES_EN: Array[String] = [
	"Hey! Beautiful day in the city, right?",
	"Heard there is work at the coloured markers down south.",
	"Watch out for the gangs in the side streets!",
	"The gun shop is near here, north on the sidewalk.",
	"The police show no mercy to street shooters.",
	"Off to work — have a good day!",
]

# HUD nodes
var _hud_root: Control = null
var _stars_lbl: Label = null
var _hp_fg: ColorRect = null
var _weapon_lbl: Label = null
var _objective_lbl: Label = null
var _prompt_lbl: Label = null
var _shop_panel: PanelContainer = null
var _crosshair: Control = null
var _hitmarker: Label = null
# P12 WS3 death-clarity: enemy HP bars + prominent player health.
var _hp_bars: Dictionary = {} # instance id -> bar slot
var _hp_bar_pool: Array = []
var _health_fg: ColorRect = null
var _health_bg: ColorRect = null
var _health_lbl: Label = null
var _low_hp_lbl: Label = null
var _edge_rects: Array = []
var _low_hp_active: bool = false
var _heartbeat_t: float = 0.0
var _hp_flash_t: float = 0.0
var assist_hits: int = 0 # telemetry: shots snapped by aim assist
# P13 WS3 touch-combat state.
var _touch_controls: Node = null
var _touches_down := {} # screen-touch index -> true
var _lock_target: Node3D = null # person the crosshair would hit now
var _lock_t: float = 0.0
var _vel_track := {} # instance id -> [pos, vel, msec] measured velocity
var _crosshair_parts: Array = [] # core rects (recoloured on lock)
var _damage_rect: ColorRect = null
var _dmg_dir_edge: int = -1 # Phase 5 WS-A directional damage flash
var _dmg_dir_t: float = 0.0
var _bust_lbl: Label = null
var _bust_bg: ColorRect = null
var _bust_fg: ColorRect = null
var _overlay_lbl: Label = null
var _overlay_sub: Label = null

func setup(p_hero: Node3D, p_state: Node, p_crime: Node, p_svc: Node, p_peds: Node, p_traffic: Node, p_audio: Node, hud: Node) -> void:
	hero = p_hero
	hero_state = p_state
	crime = p_crime
	svc = p_svc
	ped_mgr = p_peds
	traffic = p_traffic
	audio_node = p_audio
	_rng.seed = 20261211
	add_to_group("gameplay_director") # Phase F: GameFlowUI restart/stats calls
	_skeleton = _find_skeleton(hero)
	_extend_weapon_table()
	# Take over combat input + police spawning + gang hostility rules.
	crime.set("attack_delegate", self)
	crime.set("external_police_response", true)
	crime.set("gang_aggro_external", true)
	if crime.has_signal("player_arrested"):
		crime.player_arrested.connect(_on_player_arrested)
	if crime.has_signal("player_knocked_out"):
		crime.player_knocked_out.connect(_on_player_knocked_out)
	process_priority = 50 # swing overlay after AnimationPlayer
	rig = WeaponRigScript.new()
	rig.name = "WeaponRig"
	add_child(rig)
	rig.setup(hero, Callable(self, "_projectile_segment"))
	gangs = GangSystemScript.new()
	gangs.name = "GangSystem"
	add_child(gangs)
	gangs.setup(self)
	police = PoliceSystemScript.new()
	police.name = "PoliceSystem"
	add_child(police)
	police.setup(self)
	missions = MissionSystemScript.new()
	missions.name = "MissionSystem"
	add_child(missions)
	missions.setup(self)
	# Program 5 item 3: melee feel + enemy spacing/circling/wind-up.
	melee = MeleeSystemScript.new()
	melee.name = "MeleeSystem"
	add_child(melee)
	melee.setup(self)
	crime.set("external_melee_ai", true)
	crime.set("melee_ai_delegate", self)
	_build_shop()
	_build_pickups()
	if hud:
		_build_hud(hud)
	_log("gameplay director ready")

func _log(msg: String) -> void:
	events.append(msg)
	if events.size() > 200:
		events.pop_front()

func _find_skeleton(n: Node) -> Skeleton3D:
	if n == null:
		return null
	if n is Skeleton3D:
		return n as Skeleton3D
	for c in n.get_children():
		var r := _find_skeleton(c)
		if r != null:
			return r
	return null

func _extend_weapon_table() -> void:
	var weapons: Array = crime.get("weapons")
	# Bat (4) + assault rifle (5) appended so existing indices stay valid.
	if weapons.size() == 4:
		weapons.append({"name": "Bat", "unlocked": false, "mag": 0, "mag_size": 0,
			"reserve": 0, "dmg": 34.0, "rate": 0.55, "range": 2.9, "reload_s": 0.0})
	if weapons.size() == 5:
		# CLEAN-PRO P5: detailed Poly Haven bolt-action model, so
		# the weapon is a bolt rifle: slow, heavy, 5-round mag.
		weapons.append({"name": "Bolt Rifle", "unlocked": false, "mag": 5,
			"mag_size": 5, "reserve": 25, "dmg": 85.0, "rate": 0.90,
			"range": 90.0, "reload_s": 2.2})
	for i in range(mini(weapons.size(), WEAPON_AR.size())):
		weapons[i]["name_ar"] = WEAPON_AR[i]
		weapons[i]["icon"] = weapon_icon_path(i)
		if not weapons[i].has("reload_s"):
			weapons[i]["reload_s"] = {1: 0.95, 2: 1.25, 3: 1.9}.get(i, 1.05)
	# Phase 5 WS-A per-weapon handling table (data, not scattered
	# inline dicts): recoil kick + recovery share, spread cone,
	# bloom build/decay, movement penalty, auto, projectile speed
	# and damage falloff band. Pistol = accurate, slow bloom;
	# SMG = controllable spray; shotgun = wide, heavy kick;
	# rifle = flat, fast, long falloff.
	var feel := {
		W_PISTOL: {"kick": 0.0075, "recover": 0.78, "spread": 0.0012,
			"hip_mult": 2.4, "bloom_add": 0.0011, "bloom_cap_aim": 0.0050,
			"bloom_cap_hip": 0.0100, "bloom_decay": 0.0110,
			"move_spread": 0.0028, "auto": false, "pellets": 1,
			"proj_speed": 95.0, "fall_start": 18.0, "fall_end": 55.0},
		W_SMG: {"kick": 0.0038, "recover": 0.70, "spread": 0.0042,
			"hip_mult": 2.2, "bloom_add": 0.0015, "bloom_cap_aim": 0.0085,
			"bloom_cap_hip": 0.0150, "bloom_decay": 0.0080,
			"move_spread": 0.0022, "auto": true, "pellets": 1,
			"proj_speed": 100.0, "fall_start": 15.0, "fall_end": 48.0},
		W_SHOTGUN: {"kick": 0.0230, "recover": 0.62, "spread": 0.0340,
			"hip_mult": 1.5, "bloom_add": 0.0040, "bloom_cap_aim": 0.0100,
			"bloom_cap_hip": 0.0160, "bloom_decay": 0.0060,
			"move_spread": 0.0035, "auto": false, "pellets": 7,
			"proj_speed": 78.0, "fall_start": 7.0, "fall_end": 26.0},
		# PROF3 WS-B accuracy: kick 0.0090 -> 0.0055 and recover
		# 0.74 -> 0.88. Net permanent pitch walk per shot drops
		# 0.00234 -> 0.00066 rad, so a 9-round burst no longer
		# climbs off the target; visible recoil lives in the rig
		# spring/arm/model, not in walking the aim ray.
		# P5 bolt rifle: one heavy accurate shot, no auto.
		W_RIFLE: {"kick": 0.0160, "recover": 0.85, "spread": 0.0006,
			"hip_mult": 3.0, "bloom_add": 0.0020, "bloom_cap_aim": 0.0040,
			"bloom_cap_hip": 0.0140, "bloom_decay": 0.0060,
			"move_spread": 0.0032, "auto": false, "pellets": 1,
			"proj_speed": 170.0, "fall_start": 40.0, "fall_end": 95.0},
	}
	for wid in feel.keys():
		if wid < weapons.size():
			for k in (feel[wid] as Dictionary).keys():
				weapons[wid][k] = feel[wid][k]

# ---------------------------------------------------------------- helpers
func player_pos() -> Vector3:
	return hero.global_position if is_instance_valid(hero) else Vector3.ZERO

func on_foot() -> bool:
	return hero_state != null and int(hero_state.get("state")) == 0

func in_vehicle() -> bool:
	return hero_state != null and int(hero_state.get("state")) in [1, 2, 5, 6]

func player_speed() -> float:
	if in_vehicle():
		var car = hero_state.get("active_car")
		if car != null and is_instance_valid(car) and car.has_method("get_speed_kmh"):
			return absf(float(car.call("get_speed_kmh"))) / 3.6
		var bike = hero_state.get("bike")
		if bike != null and is_instance_valid(bike) and bike.has_method("get_speed_kmh"):
			return absf(float(bike.call("get_speed_kmh"))) / 3.6
		return 0.0
	if is_instance_valid(hero) and "velocity" in hero:
		var v: Vector3 = hero.get("velocity")
		return Vector2(v.x, v.z).length()
	return 0.0

func can_act() -> bool:
	if not is_instance_valid(hero) or crime == null:
		return false
	if bool(crime.get("is_jailed")):
		return false
	if "control_enabled" in hero and not bool(hero.get("control_enabled")):
		return false
	return on_foot()

func hero_forward() -> Vector3:
	var mr = hero.get("model_root") if is_instance_valid(hero) else null
	if mr != null and is_instance_valid(mr):
		var f: Vector3 = -(mr as Node3D).global_transform.basis.z
		f.y = 0.0
		if f.length_squared() > 0.001:
			return f.normalized()
	return Vector3(0, 0, -1)

func camera_forward() -> Vector3:
	var cam = hero.get("camera") if is_instance_valid(hero) else null
	if cam != null and is_instance_valid(cam):
		return -(cam as Camera3D).global_transform.basis.z
	return hero_forward()

func camera_pos() -> Vector3:
	var cam = hero.get("camera") if is_instance_valid(hero) else null
	if cam != null and is_instance_valid(cam):
		return (cam as Camera3D).global_position
	return player_pos() + Vector3(0, 1.6, 0)

func face_direction(dir: Vector3, snap: float = 1.0) -> void:
	var mr = hero.get("model_root") if is_instance_valid(hero) else null
	if mr == null or not is_instance_valid(mr):
		return
	var d := dir
	d.y = 0.0
	if d.length_squared() < 0.001:
		return
	var target_yaw := atan2(-d.x, -d.z)
	var node := mr as Node3D
	node.rotation.y = lerp_angle(node.rotation.y, target_yaw, clampf(snap, 0.0, 1.0))

func feedback(msg: String) -> void:
	InteriorMgrScript.show_feedback(msg)
	_log("feedback: " + msg)

func cash() -> int:
	return int(svc.get("_player_cash")) if svc != null else 0

func add_cash(amount: int, reason_ar: String = "") -> void:
	if svc == null:
		return
	svc.set("_player_cash", cash() + amount)
	if reason_ar != "":
		feedback("%s (%+d CR)" % [reason_ar, amount])
	_log("cash %+d -> %d %s" % [amount, cash(), reason_ar])

func wanted() -> int:
	return int(crime.get("wanted_level")) if crime != null else 0

func current_weapon() -> int:
	return int(crime.get("current_weapon")) if crime != null else 0

func is_armed() -> bool:
	return current_weapon() != W_FIST

## P6-10 awareness API for living people (ped manager).
func is_aiming_weapon() -> bool:
	return _aiming and current_weapon() not in [W_FIST, W_BAT] and on_foot()

func awareness_state() -> Dictionary:
	return {"aiming": is_aiming_weapon(), "armed": is_armed(),
		"wanted": wanted(), "fighting": ped_fighting_near(20.0),
		"last_gunshot_msec": last_gunshot_msec, "last_gunshot_pos": last_gunshot_pos}

## Defensive GameAudio call: tries candidate method names, introspects
## the real signature and passes exactly as many args as it declares.
func audio_call(candidates: Array, arg_sets: Dictionary) -> bool:
	if audio_node == null or not is_instance_valid(audio_node):
		return false
	for cand in candidates:
		var mname := str(cand)
		if not audio_node.has_method(mname):
			continue
		var argc := -1
		for mi in audio_node.get_method_list():
			if str(mi.get("name", "")) == mname:
				argc = (mi.get("args", []) as Array).size()
				break
		if arg_sets.has(argc):
			audio_node.callv(mname, arg_sets[argc])
			return true
		# Fall back: trim the longest provided set to the declared arity.
		var best: Array = []
		for k in arg_sets.keys():
			if (arg_sets[k] as Array).size() > best.size():
				best = arg_sets[k]
		if argc >= 0 and argc <= best.size():
			audio_node.callv(mname, best.slice(0, argc))
			return true
		if argc == 0:
			audio_node.call(mname)
			return true
	return false

## Contact-frame impact. play_punch(pos, heavy): the second arg is
## the BLOW's weight — the old code passed "did it hit", so whiffs
## thudded and jabs sounded heavy. Whiffs now play nothing.
func snd_punch_at(pos: Vector3, heavy: bool) -> void:
	audio_call(["play_punch", "punch", "play_melee", "play_hit"],
		{0: [], 1: [pos], 2: [pos, heavy]})

func snd_block(pos: Vector3) -> void:
	audio_call(["play_impact"],
		{0: [], 1: ["soft"], 2: ["soft", pos], 3: ["soft", pos, 0.45]})

func snd_gunshot(wid: int) -> void:
	var wname: String = ["fist", "pistol", "smg", "shotgun", "bat", "rifle"][clampi(wid, 0, 5)]
	audio_call(["play_gunshot", "gunshot", "play_shot", "play_weapon_fire"],
		{0: [], 1: [wname], 2: [wname, player_pos()]})

func snd_stinger(kind: String) -> void:
	var success := kind in ["mission_complete", "mission_start", "escape"]
	audio_call(["play_stinger", "stinger", "play_mission_" + kind, "play_jingle"],
		{0: [], 1: [success]})

func snd_pickup() -> void:
	audio_call(["play_pickup", "pickup", "play_collect", "play_ui"],
		{0: [], 1: ["confirm"]})

## Report a crime: raises wanted stars with a per-type cooldown so one
## brawl does not instantly max the meter, but repeated crimes escalate.
## SHOOTFIX WS-C pacing: the per-key cooldowns did not stop DIFFERENT
## keys stacking inside one rifle burst (gunfire + assault + ped KO +
## hit police + shoot police car = 0->5 stars in ~6 s, five cars and
## five officers swamping the lane). Now the first crime lands at full
## weight, but once wanted, stars rise at most +1 and at most once
## every 3.5 s — a burst earns a real response (2-3 stars, cars
## arriving), sustained crime still climbs to 5 over ~15 s.
func report_crime(stars: int, reason_ar: String, key: String, cooldown_s: float) -> void:
	var now := Time.get_ticks_msec()
	if int(_crime_cd.get(key, 0)) > now:
		return
	_crime_cd[key] = now + int(cooldown_s * 1000.0)
	var cur := wanted()
	if cur > 0:
		if now - _last_star_up_msec < 3500:
			_log("crime %s paced (wanted stays %d)" % [key, cur])
			return
		stars = mini(stars, 1)
	_last_star_up_msec = now
	crime.call("add_wanted", stars, reason_ar)
	_log("crime %s +%d stars -> %d" % [key, stars, wanted()])

func set_objective(text: String) -> void:
	_objective_text = text
	if _objective_lbl:
		_objective_lbl.text = text
		_objective_lbl.visible = false # Item 5: mission banner owns the objective line

# ------------------------------------------------------------------ input
## P13 WS3: track real screen touches. Touch->mouse emulation turns
## every touch (drag-look swipe, AIM disc, FIRE disc) into a held
## left mouse button, and the desktop LMB poll below then fired the
## gun while the player was still dragging the camera / pressing AIM
## — rounds left before the aim settled, which reads as "bullets
## don't hit". While any touch is down, emulated LMB is ignored;
## the FIRE disc is the only touch fire path. Desktop mouse (no
## touches down) is unaffected.
func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches_down[event.index] = true
		else:
			_touches_down.erase(event.index)

func _touch_aim_held() -> bool:
	if _touch_controls == null or not is_instance_valid(_touch_controls):
		_touch_controls = get_tree().get_first_node_in_group("touch_controls")
	return _touch_controls != null \
		and bool(_touch_controls.get("touch_aim_held"))

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1: select_weapon(W_FIST)
			KEY_2: select_weapon(W_PISTOL)
			KEY_3: select_weapon(W_SMG)
			KEY_4: select_weapon(W_SHOTGUN)
			KEY_5: select_weapon(W_BAT)
			KEY_6:
				# At the gun shop 6 keeps its legacy meaning (buy bat);
				# everywhere else 6 equips the assault rifle.
				if _at_gun_shop() and on_foot():
					_shop_buy(6)
				else:
					select_weapon(W_RIFLE)
			KEY_0: _shop_buy(10) # buy assault rifle at the gun shop
			KEY_Q: cycle_weapon()
			KEY_R: try_reload()
			KEY_G: try_interact()
			KEY_B:
				if missions and missions.has_method("abandon"):
					missions.call("abandon")
			KEY_7: _shop_buy(7)
			KEY_8: _shop_buy(8)
			KEY_9: _shop_buy(9)

func select_weapon(wid: int) -> void:
	if crime == null or wid < 0 or wid >= (crime.get("weapons") as Array).size():
		return
	var w: Dictionary = (crime.get("weapons") as Array)[wid]
	if not bool(w.get("unlocked", false)):
		feedback(_t("%s locked — buy it at the gun shop", "%s") % weapon_name(wid))
		return
	crime.set("current_weapon", wid)
	crime.set("_reloading", false)
	rig.call("set_weapon", wid)
	# SLICE A: brief draw so the equip reads, then the gun holsters
	# (natural ready-clip arms) until AIM/FIRE draws it again.
	_aim_hold_t = 1.1
	feedback(_t("Equipped: %s", ": %s") % weapon_name(wid))
	_log("equip %s" % WEAPON_EN[wid])

func cycle_weapon() -> void:
	var weapons: Array = crime.get("weapons")
	for step in range(1, weapons.size() + 1):
		var idx := (current_weapon() + step) % weapons.size()
		if bool((weapons[idx] as Dictionary).get("unlocked", false)):
			select_weapon(idx)
			return

func try_reload() -> void:
	if crime == null or current_weapon() in [W_FIST, W_BAT]:
		return
	if bool(crime.get("_reloading")):
		return
	var w: Dictionary = (crime.get("weapons") as Array)[current_weapon()]
	if int(w["mag"]) >= int(w["mag_size"]) or int(w["reserve"]) <= 0:
		return
	# Crime system completes the reload in its own _process; we only arm it.
	crime.set("_reloading", true)
	crime.set("_reload_timer", float(w.get("reload_s", 1.05)))
	_aim_hold_t = maxf(_aim_hold_t, 1.4) # SLICE A: reload draws the gun
	audio_call(["play_reload", "reload"],
		{0: [], 1: ["pistol" if current_weapon() == W_PISTOL else "clip"],
		2: ["pistol" if current_weapon() == W_PISTOL else "clip", player_pos()]})
	feedback(_t("Reloading %s...", "%s...") % weapon_name(current_weapon()))
	# CLEAN-PRO P1: reload clip fires from the single choke point
	# CrimePoliceWeaponSystem._notify_rig_reload (touch + keyboard),
	# not here — firing in both places double-played it.

func try_interact() -> void:
	if not can_act():
		return
	if missions and bool(missions.call("try_interact")):
		return
	if player_pos().distance_to(SHOP_POS) < 4.0:
		feedback(_t("Gun shop: tap a weapon in the buy bar to buy", ""))
		return
	var ped = nearest_ped(3.2)
	if ped != null:
		talk_to_ped(ped)

# ----------------------------------------------------------------- combat
## Delegate entry point (crime system + touch buttons route here).
func try_attack() -> bool:
	if not can_act():
		return false
	if current_weapon() not in [W_FIST, W_BAT] and _fire_cd > 0.0:
		return false
	if bool(crime.get("_reloading")):
		return false
	var wid := current_weapon()
	if wid == W_FIST or wid == W_BAT:
		# MeleeSystem owns timing/contact/combo buffering; the fire
		# cooldown gate above must not eat buffered combo input.
		return bool(melee.call("try_swing", wid)) if melee else false
	return _shoot(wid)

## FIX WS-B wrestler moves: touch KICK/GRAB/BLOCK/DODGE discs route
## here (additive; WS-C weapon HUD untouched). Kick/grab need fists
## or bat out; block/dodge work with any weapon.
func try_melee_move(move: String) -> bool:
	if melee == null:
		return false
	match move:
		"kick", "grab":
			# Wrestler move with a gun out: holster to fists first
			# (WS-C pistol-in-hand spawn must not hide melee).
			if current_weapon() not in [W_FIST, W_BAT]:
				crime.set("current_weapon", W_FIST)
			return bool(melee.call("try_kick" if move == "kick" else "try_grapple"))
		"dodge":
			return bool(melee.call("try_dodge"))
		"block_on":
			melee.call("set_touch_block", true)
			return true
		"block_off":
			melee.call("set_touch_block", false)
			return true
	return false

## FIX WS-B: HP of a melee target before/after a blow (KO detection
## for slow-mo + K.O. label in MeleeSystem).
func melee_target_hp(node, is_ped: bool) -> float:
	if node == null or not is_instance_valid(node):
		return 0.0
	if is_ped:
		return float(_ped_entry(node).get("hp", 0.0))
	return float(node.get("hp"))

## Nearest melee target in the hero's arc (ped or faction NPC), used
## by MeleeSystem twice per swing: generous scan at press for the
## step-in magnet, honest scan at the contact frame for the hit.
## Returns {} or {node, is_ped, pos, dist}.
func melee_target_scan(max_dist: float, min_dot: float) -> Dictionary:
	var fwd := hero_forward()
	var origin := player_pos()
	var best := {}
	var best_d := max_dist
	var ped = nearest_ped(max_dist)
	if ped != null and int(_ped_entry(ped)["mood"]) != 3:
		var to_p: Vector3 = (ped as Node3D).global_position - origin
		to_p.y = 0.0
		if to_p.length() > 0.05 and fwd.dot(to_p.normalized()) > min_dot:
			best = {"node": ped, "is_ped": true,
				"pos": (ped as Node3D).global_position, "dist": to_p.length()}
			best_d = to_p.length()
	for npc in crime.get("_npcs"):
		if not is_instance_valid(npc) or int(npc.get("ai_state")) == 3:
			continue
		var to_n: Vector3 = (npc as Node3D).global_position - origin
		to_n.y = 0.0
		var d := to_n.length()
		if d <= max_dist and d > 0.05 and d < best_d and fwd.dot(to_n.normalized()) > min_dot:
			best = {"node": npc, "is_ped": false,
				"pos": (npc as Node3D).global_position, "dist": d}
			best_d = d
	return best

## Crime-system ATTACK delegate (external_melee_ai): spacing, circling
## and telegraphed swings live in MeleeSystem. Damage per blow by
## faction; block/dodge mitigation happens in hurt_player().
func melee_foe_tick(npc: Node3D, delta: float) -> void:
	if melee == null:
		return
	var faction := int(npc.get("faction"))
	var dmg := 10.0 if faction == 3 else 12.0 # police / gang
	# PROF WS-C: was speed*1.35 = 5.3 m/s sprint rush (gang closed
	# 12 m in ~2 s during pistol fire). Cap at a hard run.
	melee.call("foe_tick", npc, delta, dmg,
		minf(float(npc.get("speed")) * 1.05, 4.1))

func ped_fighting_near(radius: float) -> bool:
	for id in _ped_state:
		var st: Dictionary = _ped_state[id]
		if int(st["mood"]) == 2:
			var ped = st.get("ped")
			if ped != null and is_instance_valid(ped) and bool(ped.get("is_active")) \
					and (ped as Node3D).global_position.distance_to(player_pos()) < radius:
				return true
	return false

## Program 4 Phase B: REAL travelling projectiles. The shot converges
## on the crosshair point (camera ray), then flies straight from the
## muzzle with per-weapon spread + recoil bloom; damage, falloff and
## headshots resolve when the projectile actually arrives
## (_projectile_segment), not instantly at trigger pull.
func _shoot(wid: int) -> bool:
	var weapons: Array = crime.get("weapons")
	var w: Dictionary = weapons[wid]
	if int(w["mag"]) <= 0:
		try_reload()
		feedback(_t("Magazine empty! Tap RELOAD", "Magazine empty!"))
		return false
	w["mag"] = int(w["mag"]) - 1
	_fire_cd = float(w["rate"])
	shots_fired += 1
	last_gunshot_msec = Time.get_ticks_msec()
	last_gunshot_pos = player_pos()
	_aim_hold_t = 1.6 # SLICE A: gun stays up through the burst, then holsters
	# P13 WS3: facing applied AFTER assist (below). Facing the camera
	# first swung the muzzle and the assist occlusion ray then vetoed
	# locked off-axis hip shots (measured 0/6, world hit at ~7 m).
	rig.call("play_muzzle_flash", {W_PISTOL: 0.9, W_SMG: 0.8, W_SHOTGUN: 1.45, W_RIFLE: 1.15}.get(wid, 1.0))
	snd_gunshot(wid)
	# Per-weapon recoil (Phase 5 WS-A handling table): camera
	# kick + arm kick + spread bloom. Most of the camera kick is
	# recovered over ~0.4 s (see _process) instead of permanently
	# walking the pitch up a full magazine.
	var kick := float(w.get("kick", 0.006))
	if "_cam_pitch" in hero:
		hero.set("_cam_pitch", float(hero.get("_cam_pitch")) + kick)
	_recoil_owed += kick * float(w.get("recover", 0.72))
	rig.call("add_recoil", kick * 38.0)
	# CLEAN-PRO P1: fire is a ready-clip upper-body one-shot (legs
	# keep locomotion). Rifle/SMG/shotgun: downloaded Firing Rifle
	# clip (mix/RifleFire, 0.267 s). Pistol: NO pistol-fire clip
	# exists in the downloaded set -- gap named plainly; a short
	# mix/PistolAim one-shot (7.1 s clip scaled to ~0.38 s) keeps
	# the gun up through the shot and the gun-model recoil +
	# camera kick above supply the kick. No code arm pose.
	if hero and hero.has_method("anim_oneshot_upper"):
		if wid == W_PISTOL:
			hero.call("anim_oneshot_upper", "mix/PistolAim", 7.1 / 0.38)
		else:
			var ts: float = {W_SMG: 2.1, W_SHOTGUN: 0.85,
					W_RIFLE: 1.35}.get(wid, 1.35)
			hero.call("anim_oneshot_upper", "mix/RifleFire", ts)
	# P12 WS3 ROOT-CAUSE FIX (aimed shots missing people): the old
	# spread was a random CUBE vector (magnitude up to sqrt(3)x) with
	# bloom added BEFORE the shot and capped at 0.045 rad — after a
	# few shots a centred pistol round landed ~0.6-1.0 m off the
	# crosshair at 15 m, wider than a person. Now: disc spread,
	# bloom applied to the NEXT shot, tiny aimed cone, modest hip
	# cone (touch FIRE without AIM still hits what you face).
	var pellets := int(w.get("pellets", 1))
	var base_spread := float(w.get("spread", 0.002))
	if not _aiming:
		base_spread *= float(w.get("hip_mult", 2.4))
	var spread := base_spread + _bloom
	_bloom = minf(_bloom + float(w.get("bloom_add", 0.0012)),
		float(w.get("bloom_cap_aim", 0.0075)) if _aiming
		else float(w.get("bloom_cap_hip", 0.014)))
	var max_range := float(w["range"]) * 1.6
	# Crosshair point: where the camera ray lands (or max range).
	var cam_o := camera_pos()
	var cam_d := camera_forward()
	var cross := _hitscan(cam_o, cam_d, max_range)
	var aim_point: Vector3 = cross["pos"]
	var muzzle: Vector3 = rig.call("muzzle_world")
	var speed := float(w.get("proj_speed", 90.0))
	# Touch aim assist: if the crosshair is roughly on a person
	# (generous cone, occlusion-checked), converge on their chest
	# or head with movement lead — a thumb cannot pixel-aim.
	# P13 WS3: shotgun included (it had NO assist: hip pellets
	# converged on the ground point short of the target = guaranteed
	# miss); pellet spread still patterns around the chest.
	var assist := _aim_assist(cam_o, cam_d, max_range, speed, muzzle)
	if not assist.is_empty():
		aim_point = assist["point"]
		assist_hits += 1
		_lock_target = assist["target"]
		if wid != W_SHOTGUN:
			spread *= 0.22 # locked round goes to the point shown
	# Phase 5 WS-A movement penalty: firing on the move opens the
	# cone (less while aiming, less again on an assist lock, so
	# touch hits stay honest but standing/aiming is rewarded).
	var move_k := clampf(player_speed() / 6.0, 0.0, 1.0)
	if move_k > 0.05:
		spread += float(w.get("move_spread", 0.0025)) * move_k \
			* (0.45 if _aiming else 1.0) \
			* (0.35 if not assist.is_empty() else 1.0)
		# Hero visibly turns to the person he is about to hit.
		face_direction(aim_point - player_pos(), 1.0)
	else:
		face_direction(camera_forward(), 0.9)
	muzzle = rig.call("muzzle_world")
	var dmg := 11.0 if wid == W_SHOTGUN else float(w["dmg"])
	for i in range(pellets):
		var dir := (aim_point - muzzle).normalized()
		if spread > 0.0:
			var right := dir.cross(Vector3.UP)
			right = right.normalized() if right.length_squared() > 0.001 else Vector3.RIGHT
			var upv := right.cross(dir).normalized()
			var ang := _rng.randf() * TAU
			var rad := spread * sqrt(_rng.randf())
			dir = (dir + (right * cos(ang) + upv * sin(ang)) * rad).normalized()
		rig.call("spawn_projectile", muzzle, dir, speed, dmg, wid, max_range)
	# Ejected casing (shotgun ejects a shell too).
	var mr = hero.get("model_root")
	var right_dir := Vector3.RIGHT
	if mr != null and is_instance_valid(mr):
		right_dir = (mr as Node3D).global_transform.basis.x
	rig.call("eject_casing", muzzle + Vector3(0, 0.02, 0), right_dir, Vector3.UP, wid == W_SHOTGUN)
	_panic_peds(player_pos(), 26.0)
	# Phase 5 WS-A wanted fairness: gunfire only raises wanted
	# when witnessed (or already wanted) — firing alone in the
	# desert no longer summons police from nowhere. Gang turf
	# still reacts via gangs.on_gunshot below.
	if wanted() < 2 and (wanted() > 0 or _witness_near(player_pos(), null)):
		report_crime(1, _t("Gunfire in the street", ""), "gunfire", 8.0)
	if gangs:
		gangs.call("on_gunshot", player_pos())
	if police:
		police.call("on_gunshot", player_pos())
	_log("shot wid=%d mag=%d spread=%.4f" % [wid, int(w["mag"]), spread])
	return true

## Projectile segment resolver (called by WeaponRig each physics step).
## Returns true when the segment hit something. Damage falloff by
## distance travelled; headshots (hit above 1.42 m on the target) x2.
func _projectile_segment(a: Vector3, b: Vector3, proj: Dictionary) -> bool:
	var seg := b - a
	var seg_len := seg.length()
	if seg_len < 0.001:
		return false
	var dir := seg / seg_len
	var hit := _hitscan(a, dir, seg_len)
	if not bool(hit["hit"]):
		return false
	var pos: Vector3 = hit["pos"]
	var travelled := float(proj["travelled"]) + a.distance_to(pos)
	var wid := int(proj["wid"])
	var dmg := float(proj["dmg"])
	# Falloff: full damage close, tapering to a floor at long range.
	var wtab: Array = crime.get("weapons")
	var wrow: Dictionary = wtab[wid] if wid >= 0 and wid < wtab.size() else {}
	var fall_start := float(wrow.get("fall_start", 15.0))
	var fall_end := float(wrow.get("fall_end", 45.0))
	if travelled > fall_start:
		dmg *= clampf(1.0 - 0.75 * (travelled - fall_start) / maxf(fall_end - fall_start, 1.0), 0.25, 1.0)
	var headshot := false
	var kind := str(hit["kind"])
	if kind in ["ped", "npc"] and hit["target"] != null:
		headshot = pos.y > (hit["target"] as Node3D).global_position.y + 1.34
		if headshot:
			dmg *= 2.0
			headshots += 1
	projectile_hits += 1
	if kind in ["ped", "npc"]:
		show_damage_number(pos + Vector3(0, 0.25, 0), dmg, headshot,
			"", hit["target"] as Node3D)
	else:
		_show_hitmarker(false, false) # small white tick: wall/vehicle
	match kind:
		"ped":
			# PROF WS-C: no rig flesh puff (24 bright 0.14 m quads =
			# cartoon blob); spawn_blood_realistic is the flesh FX.
			damage_ped(hit["target"], dmg, dir, "gun", headshot, 0.0, pos)
		"npc":
			# PROF WS-C: no rig flesh puff (24 bright 0.14 m quads =
			# cartoon blob); spawn_blood_realistic is the flesh FX.
			damage_faction_npc(hit["target"], dmg, "gun", dir, 0.0, pos)
		"police_car":
			rig.call("spawn_impact", pos, hit["normal"], "spark")
			police.call("damage_car", hit["target"], dmg)
			report_crime(1, _t("Shooting at police", ""), "shoot_police", 5.0)
		"vehicle":
			rig.call("spawn_impact", pos, hit["normal"], "spark")
			report_crime(1, _t("Shooting at a vehicle", ""), "shoot_vehicle", 6.0)
		_:
			rig.call("spawn_impact", pos, hit["normal"], "dust")
	_log("proj hit kind=%s dist=%.1f dmg=%.1f head=%s" % [kind, travelled, dmg, str(headshot)])
	return true

## P13 WS3 touch aim assist (rewritten after Ashraf's device verdict
## "bullets don't hit" despite P12's perfect-aim harness):
## - aimed cone sized for thumb error (perp cap grows with range);
## - hip cone is HORIZONTAL (facing = intent, pitch = framing) and
##   ALSO accepts a target the hero is facing even when the camera
##   yaw is off-axis (player reads hero facing as aim);
## - close range included (was t>=2.5: point-blank had no assist);
## - lead uses MEASURED velocity (position tracking), so strafing
##   gang / fleeing peds are led correctly, not just approachers;
## - occlusion ray from the MUZZLE, not the camera (camera behind a
##   corner must not veto a clear shot, and vice versa).
func _tracked_vel(node: Node3D) -> Vector3:
	var e = _vel_track.get(node.get_instance_id())
	return e[1] if e != null else Vector3.ZERO

func _update_vel_track(delta: float) -> void:
	if delta <= 0.0:
		return
	var now := Time.get_ticks_msec()
	var seen := {}
	var pp := player_pos()
	var nodes: Array = active_peds()
	if crime != null:
		nodes.append_array(crime.get("_npcs"))
	for n in nodes:
		if not is_instance_valid(n):
			continue
		var node := n as Node3D
		if node.global_position.distance_squared_to(pp) > 4900.0:
			continue
		var id := node.get_instance_id()
		seen[id] = true
		var pos := node.global_position
		var e = _vel_track.get(id)
		if e == null:
			_vel_track[id] = [pos, Vector3.ZERO, now]
		else:
			var dt := maxf((now - int(e[2])) / 1000.0, 0.001)
			var v := (pos - (e[0] as Vector3)) / dt
			v.y = 0.0
			if v.length() > 9.0:
				v = Vector3.ZERO # teleport/respawn, not movement
			e[0] = pos
			e[1] = (e[1] as Vector3).lerp(v, 0.55)
			e[2] = now
	for id in _vel_track.keys():
		if not seen.has(id) and now - int(_vel_track[id][2]) > 4000:
			_vel_track.erase(id)

func _aim_assist(cam_o: Vector3, cam_d: Vector3, max_range: float,
		speed: float, muzzle: Vector3) -> Dictionary:
	var best := {}
	var best_score := 1.0
	var candidates: Array = []
	for ped in active_peds():
		if int(_ped_entry(ped).get("mood", 0)) == 3:
			continue
		candidates.append(ped)
	if crime != null:
		for npc in crime.get("_npcs"):
			if is_instance_valid(npc) and int(npc.get("ai_state")) != 3:
				candidates.append(npc)
	var fh := Vector3(cam_d.x, 0, cam_d.z)
	fh = fh.normalized() if fh.length_squared() > 0.001 else hero_forward()
	var hero_f := hero_forward()
	for cand in candidates:
		var node := cand as Node3D
		# Chest first; head only when aiming (hip = centre mass).
		for h in ([1.18, 1.62] if _aiming else [1.18]):
			var point := node.global_position + Vector3(0, h, 0)
			var to_t := point - cam_o
			var t := to_t.dot(cam_d)
			if t < 0.7 or t > max_range:
				continue
			var perp: float
			var thresh: float
			if _aiming:
				perp = (to_t - cam_d * t).length()
				thresh = clampf(0.70 + t * 0.060, 0.85, 2.60)
			else:
				if cam_d.angle_to(to_t.normalized()) > 0.55:
					continue # not even on screen
				var th := Vector3(to_t.x, 0, to_t.z)
				var t_h := th.dot(fh)
				perp = (th - fh * t_h).length() if t_h > 0.0 else 999.0
				thresh = clampf(0.70 + maxf(t_h, 0.0) * 0.060, 0.85, 2.60)
				# Hero-facing path: enemy in front of the hero counts
				# even if camera yaw drifted off-axis (<= ~20 deg,
				# <= 26 m) — that is what the player sees as "aimed".
				var th2 := node.global_position - player_pos()
				th2.y = 0.0
				var d2 := th2.length()
				if d2 > 0.7 and d2 < 26.0:
					var hero_perp := (th2 - hero_f * th2.dot(hero_f)).length()
					var hero_thresh := clampf(0.60 + d2 * 0.055, 0.75, 1.90)
					if th2.dot(hero_f) > 0.0 \
							and hero_perp / hero_thresh < perp / thresh:
						perp = hero_perp
						thresh = hero_thresh
			var score := perp / thresh
			# PROF3 WS-B sticky lock: the person already locked
			# (crosshair was on them when the burst started) keeps
			# assist through recoil/movement instead of the lock
			# dropping mid-burst and rounds walking off. Only
			# while aiming; a clearly better target still wins.
			if _aiming and _lock_target != null \
					and is_instance_valid(_lock_target) \
					and node == _lock_target:
				score *= 0.55
			if score < best_score:
				best_score = score
				var vel := _tracked_vel(node)
				var lead: Vector3 = vel \
					* (muzzle.distance_to(point) / maxf(speed, 1.0))
				if lead.length() > 1.3:
					lead = lead.normalized() * 1.3
				best = {"point": point + lead, "target": node, "t": t}
	if best.is_empty():
		return {}
	# Cover check from the muzzle: world geometry blocks the shot.
	var space := hero.get_world_3d().direct_space_state
	var target_point: Vector3 = best["point"]
	var q := PhysicsRayQueryParameters3D.create(muzzle, target_point, 1 | 2)
	q.exclude = [hero.get_rid()]
	var res := space.intersect_ray(q)
	if not res.is_empty() \
			and (res["position"] as Vector3).distance_to(target_point) > 0.85:
		return {}
	return best

## P12 WS3: people hit volume as a sphere chain (legs/hips/chest/
## head). The old single sphere (centre 0.95, r 0.50) made heads
## and legs invulnerable — aiming at a head guaranteed a miss.
# P13 WS3: +~0.05 m per sphere (generous-but-fair touch hitbox).
const PEOPLE_SPHERES := [[0.42, 0.48], [0.92, 0.53], [1.38, 0.49], [1.64, 0.34]]
func _ray_people(origin: Vector3, dir: Vector3, base: Vector3) -> float:
	var best_t := -1.0
	var head_t := -1.0
	for i in range(PEOPLE_SPHERES.size()):
		var s: Array = PEOPLE_SPHERES[i]
		var t := _ray_sphere(origin, dir,
			base + Vector3(0, float(s[0]), 0), float(s[1]))
		if t > 0.0 and (best_t < 0.0 or t < best_t):
			best_t = t
		if i == PEOPLE_SPHERES.size() - 1:
			head_t = t
	# A round through the head sphere counts as a head hit even
	# though the overlapping chest sphere's surface is met first.
	if head_t > 0.0 and (best_t < 0.0 or head_t < best_t + 0.45):
		return head_t
	return best_t

## Hitscan against physics (walls 1 | vehicles 2 | NPC hitboxes 8) plus
## manual sphere tests for realistic peds and police cars (no colliders).
func _hitscan(origin: Vector3, dir: Vector3, max_range: float) -> Dictionary:
	var best := {"hit": false, "pos": origin + dir * max_range, "normal": -dir, "kind": "", "target": null}
	var best_t := max_range
	var space := hero.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * max_range, 1 | 2 | 8)
	q.exclude = [hero.get_rid()]
	var res := space.intersect_ray(q)
	if not res.is_empty():
		var pos: Vector3 = res["position"]
		best_t = origin.distance_to(pos)
		best = {"hit": true, "pos": pos, "normal": res.get("normal", -dir), "kind": "world", "target": null}
		var collider: Object = res.get("collider", null)
		if collider != null and collider.has_meta("faction_npc"):
			best["kind"] = "npc"
			best["target"] = collider.get_meta("faction_npc")
		elif collider != null and (collider as Node).is_in_group("enterable_static_cars"):
			best["kind"] = "vehicle"
			best["target"] = collider
		elif collider != null and collider is CharacterBody3D:
			best["kind"] = "vehicle"
			best["target"] = collider
	# Realistic peds + faction NPCs: sphere-chain body volume
	# (manual test also covers NPCs, so gang/police are exactly as
	# hittable as peds regardless of physics hitbox size).
	for ped in active_peds():
		var st := _ped_entry(ped)
		if int(st.get("mood", 0)) == 3:
			continue
		var t := _ray_people(origin, dir, (ped as Node3D).global_position)
		if t > 0.0 and t < best_t:
			best_t = t
			best = {"hit": true, "pos": origin + dir * t, "normal": -dir, "kind": "ped", "target": ped}
	if crime != null:
		for npc in crime.get("_npcs"):
			if not is_instance_valid(npc) or int(npc.get("ai_state")) == 3:
				continue
			var t3 := _ray_people(origin, dir, (npc as Node3D).global_position)
			if t3 > 0.0 and t3 < best_t:
				best_t = t3
				best = {"hit": true, "pos": origin + dir * t3, "normal": -dir, "kind": "npc", "target": npc}
	# Police cars.
	if police:
		for car in police.call("active_cars"):
			var centre2: Vector3 = (car as Node3D).global_position + Vector3(0, 0.65, 0)
			var t2 := _ray_sphere(origin, dir, centre2, 1.55)
			if t2 > 0.0 and t2 < best_t:
				best_t = t2
				best = {"hit": true, "pos": origin + dir * t2, "normal": -dir, "kind": "police_car", "target": car}
	return best

func _ray_sphere(origin: Vector3, dir: Vector3, centre: Vector3, radius: float) -> float:
	var oc := origin - centre
	var b := oc.dot(dir)
	var c := oc.dot(oc) - radius * radius
	var disc := b * b - c
	if disc < 0.0:
		return -1.0
	var t := -b - sqrt(disc)
	if t > 0.0:
		return t
	# Origin inside the sphere (point-blank): counts as a hit.
	return 0.05 if c < 0.0 else -1.0

# ------------------------------------------------------------ ped overlay
func active_peds() -> Array:
	var out: Array = []
	if ped_mgr == null:
		return out
	var pool = ped_mgr.get("_pool")
	if pool == null:
		return out
	for p in pool.call("get_all"):
		if is_instance_valid(p) and bool(p.get("is_active")):
			out.append(p)
	return out

func nearest_ped(max_dist: float):
	var best = null
	var best_d := max_dist
	for ped in active_peds():
		var d := (ped as Node3D).global_position.distance_to(player_pos())
		if d < best_d:
			best_d = d
			best = ped
	return best

func _ped_entry(ped) -> Dictionary:
	var id: int = (ped as Object).get_instance_id()
	if not _ped_state.has(id):
		_ped_state[id] = {"ped": ped, "hp": 70.0, "mood": 0, "timer": 0.0,
			"atk_cd": 0.0, "orig_speed": float(ped.get("walk_speed")),
			"flinch": 0.0, "tough": (int(ped.get("ped_id")) % 3 == 0),
			"kb_vel": Vector3.ZERO, "stagger": 0.0, "decide_t": 0.0,
			"fall_t": -1.0, "getup_t": -1.0, "foe_state": "circle",
			"foe_t": 0.0, "circle_dir": 1.0, "phase": _rng.randf() * TAU}
	return _ped_state[id]

func talk_to_ped(ped) -> void:
	var st := _ped_entry(ped)
	if int(st["mood"]) == 3:
		return
	st["mood"] = 4
	st["timer"] = 3.2
	ped.set("state", 4)
	ped.set("_state_timer", 3.2)
	_face_node(ped, player_pos())
	talks += 1
	var _ti := _rng.randi() % _talk_lines.size()
	feedback(_t("Citizen: %s", ": %s") % _t(_TALK_LINES_EN[_ti], _talk_lines[_ti]))
	if _rng.randf() < 0.18:
		add_cash(10, _t("Gift from a citizen", ""))
	_log("talk ped=%d" % int(ped.get("ped_id")))

func _face_node(node: Node3D, target: Vector3) -> void:
	var d := target - node.global_position
	d.y = 0.0
	if d.length_squared() > 0.01:
		node.look_at(node.global_position + d.normalized(), Vector3.UP)

## Program 5 item 3 reaction overlay: a blow now carries knockback
## IMPULSE (kb m/s) — the ped is shoved, stumbles with scissoring
## legs and windmilling arms while friction eats the velocity, reels
## (head/torso snap), and only THEN decides to flee or fight. KO is
## an animated ragdoll-lite fall with a landing thud, not a snap.
func damage_ped(ped, dmg: float, dir: Vector3, source: String, heavy: bool, kb_power: float = 0.0, hit_pos: Vector3 = Vector3.ZERO) -> void:
	var st := _ped_entry(ped)
	if int(st["mood"]) == 3:
		return
	st["hp"] = float(st["hp"]) - dmg
	st["flinch"] = 1.0
	# P12 WS3: blood splatter + enemy HP bar + red hit marker on
	# every flesh hit (gun exact point, melee chest approximation).
	if source in ["gun", "melee"]:
		var bp := hit_pos if hit_pos != Vector3.ZERO \
			else (ped as Node3D).global_position + Vector3(0, 1.15, 0)
		# SHOOTFIX WS-C: gun hits always use the rig's full blood
		# count (pistol/rifle dmg sat under the old heavy threshold,
		# so every round sprayed the thin 62% burst) + our readable
		# burst layer scaled for combat distance.
		spawn_blood_realistic(bp, dir, ped,
			(ped as Node3D).global_position.y, heavy)
	show_enemy_hp_bar(ped, float(st["hp"]), 70.0)
	_show_hitmarker(true, heavy or float(st["hp"]) <= 0.0)
	var node := ped as Node3D
	var kb := dir
	kb.y = 0.0
	if kb_power <= 0.0:
		kb_power = 3.6 if source == "gun" else (2.6 if heavy else 1.7)
	if kb.length_squared() > 0.01:
		st["kb_vel"] = kb.normalized() * kb_power
	# SHOOTFIX WS-C: a bullet stagger must still be readable at
	# 15 m — longer reel window (was 0.55 s, over before the eye
	# lands on a small distant figure).
	st["stagger"] = clampf(0.30 + kb_power * 0.09, 0.34, 0.72) \
		if source == "melee" else 0.72
	st["foe_state"] = "stagger" # interrupts a tough ped's swing
	st["foe_t"] = 0.0
	_face_node(node, player_pos())
	var witnessed := _witness_near(node.global_position, ped)
	if ped.has_method("anim_oneshot_full"):
		if float(st["hp"]) <= 0.0:
			ped.call("anim_oneshot_full", "wsb/Death01", 1.25) # PROF9 WS-C damped, not launched
			st["wsb_ko"] = true
		else:
			# CLEAN-PRO P1: ONE ready-clip reaction per hit (the
			# old reel path fired a second clip over this one).
			# Heavy knockback -> mix/StumbleBackwards, else
			# mix/HitReaction (wsb Hit_Head/Chest map to it).
			_hit_alt = not _hit_alt
			ped.call("anim_oneshot_full",
					"wsd/Hit_Knockback" if kb_power >= 4.0
					else ("wsb/Hit_Head" if _hit_alt
					else "wsb/Hit_Chest"), 1.5)
	if float(st["hp"]) <= 0.0:
		st["mood"] = 3
		st["timer"] = 7.0 # SLICE C: fall, lie a beat, get up + flee (was 20 s prone)
		st["fall_t"] = 0.0
		st["getup_t"] = -1.0
		ped.set("state", 0) # IDLE: manager leaves the body to us
		ped.set("_state_timer", 30.0)
		ped_kos += 1
		feedback(_t("Citizen knocked out!", ""))
		if _rng.randf() < 0.6:
			add_cash(_rng.randi_range(10, 35), _t("Dropped cash", ""))
		report_crime(2 if source == "gun" else 1,
			_t("Killed a citizen", "") if source == "gun" else _t("Assaulted a citizen", ""), "ped_ko", 4.0)
		_panic_peds(node.global_position, 18.0)
		_log("ped KO id=%d source=%s kb=%.1f" % [int(ped.get("ped_id")), source, kb_power])
	else:
		if witnessed or source == "gun":
			report_crime(1, _t("Assaulted a citizen", ""), "assault", 6.0)
		_bystander_react(node.global_position, ped) # SLICE C crowd reacts to first blow
		# Reel first; flee/fight decision lands when the stagger ends.
		st["decide_t"] = float(st["stagger"])
		st["pending_fight"] = bool(st["tough"]) and source == "melee"
		ped.set("state", 0)
		ped.set("_state_timer", 30.0)
		_log("ped hit id=%d hp=%.0f kb=%.1f stagger=%.2f" % [
			int(ped.get("ped_id")), float(st["hp"]), kb_power, float(st["stagger"])])

func _start_flee(ped, st: Dictionary) -> void:
	st["mood"] = 1
	st["timer"] = 8.0
	ped.set("walk_speed", 3.4)
	_set_flee_target(ped)

func _set_flee_target(ped) -> void:
	var node := ped as Node3D
	var away := node.global_position - player_pos()
	away.y = 0.0
	away = away.normalized() if away.length_squared() > 0.01 else Vector3(1, 0, 0)
	var target := node.global_position + away * 26.0
	target.y = node.global_position.y
	ped.set("target_pos", target)
	ped.set("state", 5)

## SLICE C bystander reaction on the FIRST blow (was: street peds
## only panicked on KO/gunfire/carjack, so a sidewalk beating drew
## no crowd reaction until somebody fell). Near witnesses scatter,
## farther ones stop and watch the fight (mood 4 faces the hero,
## then restores); a deterministic share flees at any range so the
## crowd never reacts in lockstep. Victim excluded.
func _bystander_react(centre: Vector3, exclude) -> void:
	# Slice F: nearest witness cries out (recorded vocal, cooldown in
	# GameAudio keeps the crowd from chorusing).
	audio_call(["play_ped_react"], {0: [], 1: [centre]})
	for ped in active_peds():
		if ped == exclude:
			continue
		var d: float = (ped as Node3D).global_position.distance_to(centre)
		if d > 16.0:
			continue
		var st := _ped_entry(ped)
		if int(st["mood"]) not in [0, 4]:
			continue
		if d < 8.0 or int(ped.get("ped_id")) % 3 == 0:
			_start_flee(ped, st)
		else:
			st["mood"] = 4 # watch: face hero, restore on timer
			st["timer"] = 3.5
			ped.set("state", 0)
			ped.set("_state_timer", 30.0)
			_face_node(ped, player_pos())

func _panic_peds(centre: Vector3, radius: float) -> void:
	audio_call(["play_ped_react"], {0: [], 1: [centre]})
	for ped in active_peds():
		if (ped as Node3D).global_position.distance_to(centre) <= radius:
			var st := _ped_entry(ped)
			if int(st["mood"]) in [0, 4]:
				_start_flee(ped, st)

func _witness_near(pos: Vector3, exclude) -> bool:
	for ped in active_peds():
		if ped == exclude:
			continue
		if (ped as Node3D).global_position.distance_to(pos) < 32.0:
			return true
	for npc in crime.get("_npcs"):
		if is_instance_valid(npc) and int(npc.get("faction")) == 3 \
				and (npc as Node3D).global_position.distance_to(pos) < 40.0:
			return true
	return false

func _update_peds(delta: float) -> void:
	var dead_ids: Array = []
	for id in _ped_state.keys():
		var st: Dictionary = _ped_state[id]
		var ped = st.get("ped")
		if ped == null or not is_instance_valid(ped) or not bool(ped.get("is_active")):
			if ped != null and is_instance_valid(ped):
				_restore_ped(ped, st)
			dead_ids.append(id)
			continue
		var node := ped as Node3D
		# Knockback travel: shoved, then friction. While moving fast
		# the ped stumbles (limbs scissor, torso pitches back, arms
		# windmill) instead of sliding like a chess piece.
		var kb: Vector3 = st.get("kb_vel", Vector3.ZERO)
		var kb_speed := kb.length()
		if kb_speed > 0.02:
			node.global_position += kb * delta
			st["kb_vel"] = kb * exp(-4.6 * delta)
		if float(st.get("stagger", 0.0)) > 0.0:
			st["stagger"] = maxf(0.0, float(st["stagger"]) - delta)
			if float(st["stagger"]) <= 0.0:
				st["reel_clip_fired"] = false
		if float(st["flinch"]) > 0.0:
			# SHOOTFIX WS-C: slower flinch decay (3.4 -> 2.4/s) so
			# the reel pose survives long enough to read at range.
			st["flinch"] = maxf(0.0, float(st["flinch"]) - delta * 2.4)
		var mood := int(st["mood"])
		if mood != 3 and float(st.get("decide_t", 0.0)) > 0.0:
			st["decide_t"] = float(st["decide_t"]) - delta
			if float(st["decide_t"]) <= 0.0:
				if bool(st.get("pending_fight", false)):
					st["mood"] = 2
					st["timer"] = 9.0
					st["foe_state"] = "circle"
					st["atk_cd"] = _rng.randf_range(0.5, 1.0)
					feedback(_t("The citizen fights back!", ""))
				else:
					_start_flee(ped, st)
			continue
		match mood:
			1: # flee (stagger still slows the first steps)
				st["timer"] = float(st["timer"]) - delta
				ped.set("walk_speed", 1.2 if float(st["stagger"]) > 0.0 else 3.4)
				if node.global_position.distance_to(player_pos()) < 14.0:
					_set_flee_target(ped)
				if float(st["timer"]) <= 0.0:
					_restore_ped(ped, st)
					dead_ids.append(id)
			2: # fight back — same spacing/circle/wind-up brain as gangs
				st["timer"] = float(st["timer"]) - delta
				_update_fighting_ped(ped, st, delta, kb_speed)
				if float(st["timer"]) <= 0.0 \
						or node.global_position.distance_to(player_pos()) > 30.0:
					_start_flee(ped, st)
			3: # KO: animated fall, lie, get up, flee
				_update_ko_ped(ped, st, delta)
			4: # talk
				st["timer"] = float(st["timer"]) - delta
				_face_node(node, player_pos())
				if float(st["timer"]) <= 0.0:
					_restore_ped(ped, st)
					dead_ids.append(id)
	for id in dead_ids:
		_ped_state.erase(id)

## Tough-ped fight brain: circle at striking distance, telegraphed
## wind-up, contact-frame damage (block/dodge/step-out all work),
## recovery. Mirrors MeleeSystem.foe_tick for faction NPCs.
func _update_fighting_ped(ped, st: Dictionary, delta: float, kb_speed: float) -> void:
	var node := ped as Node3D
	ped.set("state", 0) # we drive position/pose; manager idles limbs
	ped.set("_state_timer", 30.0)
	var to_p := player_pos() - node.global_position
	to_p.y = 0.0
	var dist := to_p.length()
	var fwd := to_p / maxf(dist, 0.01)
	_face_node(node, player_pos())
	st["atk_cd"] = maxf(0.0, float(st["atk_cd"]) - delta)
	st["foe_t"] = float(st["foe_t"]) + delta
	if float(st["stagger"]) > 0.0:
		st["foe_state"] = "circle"
		st["foe_t"] = 0.0
		st["atk_cd"] = maxf(float(st["atk_cd"]), 0.6)
		return
	match str(st["foe_state"]):
		"circle":
			if dist > 3.2:
				node.global_position += fwd * 3.4 * delta
				ped.set("state", 5)
				ped.set("target_pos", player_pos())
				ped.set("walk_speed", 2.2)
			else:
				var side := Vector3(-fwd.z, 0, fwd.x) * float(st["circle_dir"])
				var radial := clampf((dist - 1.9) * 1.6, -1.0, 1.0)
				node.global_position += (side * 0.85 + fwd * radial).normalized() * 1.35 * delta
				if _rng.randf() < delta * 0.35:
					st["circle_dir"] = -float(st["circle_dir"])
			if float(st["atk_cd"]) <= 0.0 and dist < 2.3 and on_foot():
				st["foe_state"] = "windup"
				st["foe_t"] = 0.0
				if melee:
					melee.set("enemy_swings", int(melee.get("enemy_swings")) + 1)
		"windup":
			# READY-ANIM: telegraph+strike+recover = one ready
			# clip (Mixamo peds route to Punching/Mma Kick).
			if not bool(st.get("atk_clip_fired", false)):
				st["atk_clip_fired"] = true
				if ped.has_method("anim_oneshot_full"):
					ped.call("anim_oneshot_full",
						["wsb/Punch_Jab", "wsb/Punch_Cross",
						"wsb/Kick_Right"][
						int(ped.get("ped_id")) % 3], 1.25)
			if float(st["foe_t"]) >= 0.36:
				st["foe_state"] = "strike"
				st["foe_t"] = 0.0
				st["struck"] = false
		"strike":
			node.global_position += fwd * 1.4 * delta
			if not bool(st.get("struck", false)) and float(st["foe_t"]) >= 0.10:
				st["struck"] = true
				if dist < 2.1 and melee:
					var dealt := float(melee.call("hurt_player", 8.0, node.global_position, false))
					if dealt > 0.0:
						melee.set("enemy_contacts", int(melee.get("enemy_contacts")) + 1)
			if float(st["foe_t"]) >= 0.16:
				st["foe_state"] = "recover"
				st["foe_t"] = 0.0
		"recover":
			st["atk_clip_fired"] = false
			if float(st["foe_t"]) >= 0.55:
				st["foe_state"] = "circle"
				st["foe_t"] = 0.0
				st["atk_cd"] = _rng.randf_range(0.9, 1.8)
		_:
			st["foe_state"] = "circle"

## KO: ready Death clip fall + get-up clip; landing thud timed to
## the clip. No code fall pose (CLEAN-PRO P1).
func _update_ko_ped(ped, st: Dictionary, delta: float) -> void:
	var node := ped as Node3D
	st["timer"] = float(st["timer"]) - delta
	if bool(st.get("wsb_ko", false)):
		# WS-B: Death01 clip fall + kneeling get-up; node stays upright.
		if float(st["fall_t"]) >= 0.0:
			st["fall_t"] = float(st["fall_t"]) + delta
			if float(st["fall_t"]) >= 1.26:
				st["fall_t"] = -1.0
				audio_call(["play_impact"],
						{0: [], 1: ["soft"], 2: ["soft", node.global_position],
						3: ["soft", node.global_position, 0.8]})
				_log("ped KO landed (clip) id=%d" % int(ped.get("ped_id")))
			return
		if float(st["timer"]) <= 0.85 and float(st["getup_t"]) < 0.0:
			st["getup_t"] = 0.0
			if ped.has_method("anim_oneshot_full"):
				ped.call("anim_oneshot_full", "wsb/Fixing_Kneeling", 4.5)
		if float(st["getup_t"]) >= 0.0:
			st["getup_t"] = float(st["getup_t"]) + delta
			if float(st["getup_t"]) >= 0.85:
				st["getup_t"] = -1.0
				st["wsb_ko"] = false
				st["hp"] = 40.0
				_start_flee(ped, st)
				feedback(_t("The citizen woke up and ran!", ""))
		return
	# CLEAN-PRO P1: no code fall/get-up pose. A ped without the
	# ready Death clip is a named gap (batch-3/death clips); it
	# stays in place until the wake timer, never code-posed.
	if float(st["timer"]) <= 0.85 and float(st["getup_t"]) < 0.0:
		st["getup_t"] = 0.0
	if float(st["getup_t"]) >= 0.0:
		st["getup_t"] = float(st["getup_t"]) + delta
		if float(st["getup_t"]) >= 0.85:
			st["getup_t"] = -1.0
			st["hp"] = 40.0
			_start_flee(ped, st)
			feedback(_t("The citizen woke up and ran!", ""))

func _restore_ped(ped, st: Dictionary) -> void:
	var node := ped as Node3D
	node.rotation_degrees.x = 0.0
	node.rotation_degrees.z = 0.0
	st["kb_vel"] = Vector3.ZERO
	st["stagger"] = 0.0
	st["decide_t"] = 0.0
	st["fall_t"] = -1.0
	st["getup_t"] = -1.0
	ped.set("walk_speed", float(st.get("orig_speed", 1.45)))
	if bool(ped.get("is_active")) and int(ped.get("state")) in [0, 4, 5]:
		ped.set("state", 1)

# ------------------------------------------------------- faction NPC hits
## Returns true if the NPC was knocked out by this hit.
func damage_faction_npc(npc, dmg: float, source: String, dir: Vector3 = Vector3.ZERO, kb_power: float = 0.0, hit_pos: Vector3 = Vector3.ZERO) -> bool:
	if npc == null or not is_instance_valid(npc):
		return false
	var faction := int(npc.get("faction"))
	var was_ko := int(npc.get("ai_state")) == 3
	if source in ["gun", "melee"] and not was_ko:
		var bp := hit_pos if hit_pos != Vector3.ZERO \
			else (npc as Node3D).global_position + Vector3(0, 1.15, 0)
		# SHOOTFIX WS-C: full-count rig blood + readable burst on
		# every gun hit (see damage_ped).
		spawn_blood_realistic(bp, dir, npc,
			(npc as Node3D).global_position.y, dmg >= 40.0)
	_bystander_react((npc as Node3D).global_position, null) # SLICE C
	crime.call("_damage_npc", npc, dmg)
	show_enemy_hp_bar(npc, float(npc.get("hp")),
		maxf(float(npc.get("max_hp")), 1.0))
	# Program 5 item 3: knockback impulse + stagger that interrupts
	# their swing (MeleeSystem foe brain); KO fall is animated here
	# instead of the crime system's instant snap-flat.
	if kb_power <= 0.0:
		kb_power = 3.5 if source == "gun" else 2.2
	if melee and int(npc.get("ai_state")) != 3:
		# SHOOTFIX WS-C: gun stagger window long enough to read at
		# combat distance (was <=0.52 s for a rifle round).
		melee.call("foe_kb", npc, dir, kb_power,
			clampf(0.40 + kb_power * 0.09, 0.50, 0.85)
			if source == "gun"
			else clampf(0.28 + kb_power * 0.08, 0.32, 0.65))
	var ko := int(npc.get("ai_state")) == 3 and not was_ko
	if ko and faction not in [0, 3] and source in ["gun", "melee"]:
		# P13 WS3 reward loop: gang KO pays out immediately + toast.
		add_cash(30, "")
		feedback("KO +30 CR")
	if ko:
		# Phase 5 WS-A: unmistakable KO confirmation at the body.
		show_damage_number((npc as Node3D).global_position
			+ Vector3(0, 1.9, 0), 0.0, true, "KO!", npc as Node3D)
		if melee:
			melee.call("foe_forget", npc)
		_npc_falls[(npc as Object).get_instance_id()] = {"npc": npc, "t": 0.0}
		var vm = npc.get("visual_mesh")
		if vm != null and is_instance_valid(vm):
			(vm as Node3D).rotation_degrees.x = -8.0 # PROF8 WS-C damped fall start
			(vm as Node3D).position.y = 0.85
		var hm = npc.get("head_mesh")
		if hm != null and is_instance_valid(hm):
			(hm as Node3D).position = Vector3(0.0, 1.72, 0.0)
	_show_hitmarker(true, ko)
	if faction == 3: # police
		report_crime(2 if ko else 1, _t("Assaulted the police", ""), "hit_police", 4.0)
	elif faction == 0: # civilian faction NPC (hijack victim etc.)
		report_crime(1, _t("Assaulted a citizen", ""), "assault", 6.0)
	else: # gang
		if gangs:
			gangs.call("on_member_attacked", npc)
	if missions:
		missions.call("on_npc_damaged", npc, ko)
	_log("npc hit faction=%d hp=%.0f ko=%s source=%s" % [faction, float(npc.get("hp")), str(ko), source])
	return ko

func damage_player(amount: float, source: String,
		from_pos: Vector3 = Vector3.ZERO) -> void:
	if crime == null or bool(crime.get("is_jailed")):
		return
	var dmg := amount
	# Melee block/dodge resolved in MeleeSystem.hurt_player (x0.25);
	# K-block here only softens other sources (ram, gang fire).
	if Input.is_key_pressed(KEY_K) and on_foot() and not source.begins_with("melee"):
		dmg *= 0.4
	crime.set("player_hp", maxf(float(crime.get("player_hp")) - dmg, 0.0))
	_last_damage_msec = Time.get_ticks_msec()
	_damage_flash_a = clampf(0.18 + dmg / 60.0, 0.18, 0.55)
	# Phase 5 WS-A directional damage: flash the screen edge the
	# attack came from (front/back/left/right vs camera), so the
	# player can turn toward the shooter on a phone screen.
	if from_pos != Vector3.ZERO:
		var to_a := from_pos - player_pos()
		to_a.y = 0.0
		if to_a.length_squared() > 0.04:
			to_a = to_a.normalized()
			var cf := camera_forward(); cf.y = 0.0
			cf = cf.normalized() if cf.length_squared() > 0.001 else Vector3.FORWARD
			var cr := Vector3(-cf.z, 0, cf.x)
			var f_dot := cf.dot(to_a)
			var r_dot := cr.dot(to_a)
			_dmg_dir_edge = 0 if f_dot > 0.55 else (1 if f_dot < -0.55 \
				else (3 if r_dot > 0.0 else 2))
			_dmg_dir_t = 0.85
	_hp_flash_t = 0.35
	if dmg >= 3.0 and is_instance_valid(hero):
		spawn_blood_realistic(
			player_pos() + Vector3(0, 1.15, 0), -hero_forward(), hero,
			player_pos().y, dmg >= 12.0)
	if float(crime.get("player_hp")) <= 0.0:
		# WS-B: play the real Death01 clip first, then the knockout
		# warp (countdown in _process). Gameplay outcome unchanged.
		if _death_t < 0.0 and on_foot() and hero != null \
				and hero.has_method("anim_oneshot_full"):
			_death_t = 1.55
			hero.call("anim_oneshot_full", "wsb/Death01", 1.55)
			if "control_enabled" in hero:
				hero.set("control_enabled", false)
		elif _death_t < 0.0:
			crime.call("_handle_player_knockout")
	elif dmg >= 2.0 and source != "melee_blocked" and on_foot() \
			and hero != null and hero.has_method("anim_oneshot_full"):
		# Ready mix/HitReaction; a blocked blow keeps the block
		# state instead of flinching over it.
		_hit_alt = not _hit_alt
		hero.call("anim_oneshot_full",
				"wsb/Hit_Head" if _hit_alt else "wsb/Hit_Chest", 1.6)
	_log("player damaged %.0f from %s hp=%.0f" % [dmg, source, float(crime.get("player_hp"))])

func heal_player(amount: float) -> void:
	# PROFESSIONAL WS-A: hard cap 100 (see EconomySystem perk note).
	crime.set("player_hp", minf(float(crime.get("player_hp")) + amount,
		minf(float(crime.get("player_max_hp")), 100.0)))

func _on_player_arrested(fine: int) -> void:
	snd_stinger("busted")
	_log("BUSTED fine=%d" % fine)
	# Phase F: real game-over screen (continue = serve the sentence as
	# before; the fine above is already paid). Fallback keeps the old
	# overlay if GameFlowUI is absent (headless harnesses).
	if not _request_game_over("busted", _t("Fine %d CR — serve the sentence, then you walk free", "%d CR") % fine):
		_show_overlay(_t("BUSTED!", ""), _t("BUSTED — Fine %d CR", "BUSTED — %d CR") % fine, Color(0.35, 0.55, 1.0))

func _on_player_knocked_out() -> void:
	var penalty := mini(cash(), maxi(50, int(cash() * 0.10)))
	if penalty > 0:
		add_cash(-penalty)
	snd_stinger("wasted")
	if missions:
		missions.call("on_player_down")
	_log("WASTED penalty=%d" % penalty)
	# Phase F: crime already warped the hero to the medical centre and
	# restored HP/wanted; the screen pauses over that state. Continue
	# resumes there (program-3 penalty above), restart resets the run
	# and warps to spawn, main menu quits the run.
	if not _request_game_over("wasted", _t("Medical bill %d CR", "%d CR") % penalty):
		_show_overlay(_t("WASTED!", ""), _t("WASTED — Medical bill %d CR", "WASTED — %d CR") % penalty, Color(1.0, 0.30, 0.25))

# ------------------------------------------------- Phase F: restart flow
## Ask GameFlowUI to raise the game-over screen. Returns false when no
## flow UI is present or gameplay is not running (e.g. bust resolving
## behind the main menu), so callers keep the legacy overlay behaviour.
func _request_game_over(kind: String, penalty_ar: String) -> bool:
	if _game_over_kind != "":
		return true # screen already up; swallow duplicates
	var flow := get_tree().get_first_node_in_group("game_flow_ui")
	if flow == null or not flow.has_method("show_game_over"):
		return false
	if "game_started" in flow and not bool(flow.get("game_started")):
		return false
	_game_over_kind = kind
	flow.call("show_game_over", kind, penalty_ar, run_stats())
	_log("game over screen: %s" % kind)
	return true

func clear_game_over() -> void:
	_game_over_kind = ""

func game_over_kind() -> String:
	return _game_over_kind

## Stats for the game-over / pause screens.
func run_stats() -> Dictionary:
	var missions_done := 0
	var missions_total := 5
	var found := 0
	var found_total := 50
	if missions:
		missions_done = int(missions.get("completed"))
		if missions.has_method("mission_states"):
			missions_total = (missions.call("mission_states") as Array).size()
		var ms = missions.get("map_system")
		if ms != null and is_instance_valid(ms):
			if ms.has_method("found_count"):
				found = int(ms.call("found_count"))
			var col = ms.get("COLLECTIBLES")
			if col is Array and not (col as Array).is_empty():
				found_total = (col as Array).size()
	return {"cash": cash(), "missions_done": missions_done,
		"missions_total": missions_total, "collectibles": found,
		"collectibles_total": found_total, "wanted": wanted()}

## Called by GameFlowUI.start_new_game(). First Start after boot keeps
## persisted progress (mission chain + collectibles from Phase D);
## a Start after quit-to-menu is a fresh run and resets. Returns true
## when a reset was performed.
func on_start_new_game() -> bool:
	var did_reset := false
	if _run_started:
		reset_run_state()
		did_reset = true
	_run_started = true
	return did_reset

## Continue-saved-game path: a run is live, but no reset.
func mark_run_started() -> void:
	_run_started = true

## Quit-to-menu cleanup so nothing resolves behind the menu: wanted and
## jail cleared, police stand down, gangs calm, active mission
## abandoned (its timer would otherwise run behind the menu). Cash and
## mission-chain progress are left for Start (reset) / Continue (save).
func prepare_quit_to_menu() -> void:
	clear_game_over()
	if missions and missions.has_method("is_active") and bool(missions.call("is_active")):
		missions.call("abandon")
	if missions and missions.has_method("story_on_quit"):
		missions.call("story_on_quit") # Phase 9: cancel cutscene/actors
	_clear_threat_state()
	if crime:
		crime.set("player_hp", float(crime.get("player_max_hp")))
	_log("prepared quit to menu")

func _clear_threat_state() -> void:
	if crime:
		crime.set("wanted_level", 0)
		crime.set("wanted_cooldown", 0.0)
		crime.set("is_jailed", false)
		crime.set("jail_timer", 0.0)
		crime.set("_arrest_progress", 0.0)
		var npcs: Array = crime.get("_npcs")
		for n in npcs:
			if is_instance_valid(n) and int(n.get("ai_state")) == 2: # ATTACK -> PATROL
				n.set("ai_state", 0)
	if police and police.has_method("_stand_down"):
		police.call("_stand_down")
	if gangs:
		gangs.set("_hostile_until", {})
		gangs.set("_linger", {})
		gangs.set("_warned", {})

## Full in-process run reset (Phase F restart / fresh Start). Resets
## HP, money, wanted, jail, weapons+ammo to the starting table and
## the mission chain to its first mission. Collectible progress is
## KEPT (GTA-style: hidden packages survive a restart) — save_progress
## rewrites user://motorunner_progress.json with missions cleared and
## the found collectibles intact. Position is GameFlowUI's job
## (TeleportService warp to spawn); this only resets state.
func reset_run_state() -> void:
	clear_game_over()
	if melee:
		melee.call("reset")
	_clear_threat_state()
	if crime:
		crime.set("player_hp", float(crime.get("player_max_hp")))
		# Starting weapon table = CrimePoliceWeaponSystem defaults +
		# the bat this director appends (index 4).
		var weapons: Array = crime.get("weapons")
		var defaults := [
			{"name": "Fists", "unlocked": true, "mag": 0, "mag_size": 0, "reserve": 0, "dmg": 28.0, "rate": 0.42, "range": 2.6},
			{"name": "Pistol", "unlocked": true, "mag": 12, "mag_size": 12, "reserve": 48, "dmg": 34.0, "rate": 0.30, "range": 42.0},
			{"name": "Compact SMG", "unlocked": false, "mag": 30, "mag_size": 30, "reserve": 90, "dmg": 18.0, "rate": 0.11, "range": 38.0},
			{"name": "Shotgun", "unlocked": false, "mag": 6, "mag_size": 6, "reserve": 24, "dmg": 65.0, "rate": 0.75, "range": 22.0},
			{"name": "Bat", "unlocked": false, "mag": 0, "mag_size": 0, "reserve": 0, "dmg": 34.0, "rate": 0.55, "range": 2.9, "reload_s": 0.0},
			{"name": "Bolt Rifle", "unlocked": false, "mag": 5, "mag_size": 5, "reserve": 25, "dmg": 85.0, "rate": 0.90, "range": 90.0, "reload_s": 2.2},
		]
		weapons.clear()
		for i in range(defaults.size()):
			var w: Dictionary = (defaults[i] as Dictionary).duplicate()
			w["name_ar"] = WEAPON_AR[i]
			w["icon"] = weapon_icon_path(i)
			weapons.append(w)
		crime.set("current_weapon", W_FIST)
		crime.set("_reloading", false)
		crime.set("_fire_cd", 0.0)
		var npcs: Array = crime.get("_npcs")
		for n in npcs:
			if is_instance_valid(n) and int(n.get("ai_state")) != 3: # leave KNOCKDOWN to recover
				n.set("hp", float(n.get("max_hp")))
	if svc:
		svc.set("_player_cash", START_CASH)
		svc.set("_completed_missions", 0)
		svc.set("_fuel_pct", 100.0)
		svc.set("_bike_hp", 100.0)
	if missions:
		if missions.has_method("is_active") and bool(missions.call("is_active")):
			missions.call("abandon")
		missions.set("_completed_ids", {})
		missions.set("completed", 0)
		missions.set("failed", 0)
		if missions.has_method("_refresh_markers"):
			missions.call("_refresh_markers")
		if missions.has_method("save_progress"):
			missions.call("save_progress") # collectibles kept, chain cleared
		if missions.has_method("story_reset"):
			missions.call("story_reset") # Phase 9: campaign back to Ch.1
	set_objective("")
	# Ped combat overlay back to neutral.
	for id in _ped_state.keys():
		var st: Dictionary = _ped_state[id]
		var ped = st.get("ped")
		if ped != null and is_instance_valid(ped):
			_restore_ped(ped, st)
	_ped_state.clear()
	for pk in _pickups:
		pk["active"] = true
		pk["respawn"] = 0.0
		var node = pk.get("node")
		if node != null and is_instance_valid(node):
			(node as Node3D).visible = true
	_crime_cd.clear()
	_aiming = false
	_overlay_t = 0.0
	_damage_flash_a = 0.0
	if _overlay_lbl:
		_overlay_lbl.visible = false
	if _overlay_sub:
		_overlay_sub.visible = false
	if rig:
		rig.call("set_weapon", W_FIST)
	_run_started = true
	_log("run state reset (collectibles kept)")

# ------------------------------------------------------------- shop/pickup
func _prop_mat(c: Color, emission: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.7
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emission
	return m

func _prop_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func _label3d(parent: Node3D, text: String, pos: Vector3, color: Color, size: int = 96) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.position = pos
	l.font_size = size
	l.pixel_size = 0.0042 # P8-8 was 0.0075 (oversized pickup/shop text)
	l.modulate = color
	l.outline_size = 12
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = false
	parent.add_child(l)
	return l

func _ring(parent: Node3D, pos: Vector3, radius: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = radius - 0.14
	tm.outer_radius = radius
	tm.rings = 28
	tm.ring_segments = 6
	mi.mesh = tm
	var m := _prop_mat(color, 0.85) # CARFIX WS-C no white blow-out
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color.a = 0.85
	mi.material_override = m
	mi.position = pos + Vector3(0, 0.10, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func _build_shop() -> void:
	_shop_node = Node3D.new()
	_shop_node.name = "GunShop"
	_shop_node.position = SHOP_POS
	add_child(_shop_node)
	var dark := _prop_mat(Color(0.13, 0.14, 0.18))
	var accent := _prop_mat(Color(0.85, 0.55, 0.12), 0.7)
	_prop_box(_shop_node, Vector3(1.0, 1.05, 3.4), Vector3(0.6, 0.52, 0), dark) # counter
	_prop_box(_shop_node, Vector3(0.18, 2.6, 3.8), Vector3(1.55, 1.3, 0), dark) # back wall
	_prop_box(_shop_node, Vector3(2.2, 0.14, 4.0), Vector3(0.55, 2.65, 0), accent) # canopy
	_prop_box(_shop_node, Vector3(0.7, 0.7, 0.7), Vector3(1.1, 0.35, 1.5), _prop_mat(Color(0.35, 0.30, 0.20)))
	_prop_box(_shop_node, Vector3(0.7, 0.7, 0.7), Vector3(1.1, 0.35, -1.5), _prop_mat(Color(0.30, 0.34, 0.22)))
	# Display weapons on the counter (simple silhouettes).
	_prop_box(_shop_node, Vector3(0.06, 0.08, 0.55), Vector3(0.45, 1.12, -0.8), _prop_mat(Color(0.08, 0.08, 0.1)))
	_prop_box(_shop_node, Vector3(0.06, 0.08, 0.85), Vector3(0.45, 1.12, 0.5), _prop_mat(Color(0.30, 0.20, 0.10)))
	_label3d(_shop_node, _t("GUN SHOP", ""), Vector3(0.2, 3.05, 0), Color(1.0, 0.72, 0.15), 72) # P5 smaller sign
	_ring(_shop_node, Vector3(-0.8, 0, 0), 1.7, Color(1.0, 0.72, 0.20))

func _build_pickups() -> void:
	_add_pickup("weapon", W_BAT, Vector3(568.0, 0, -116.0), _t("Bat", ""), Color(0.95, 0.75, 0.35))
	_add_pickup("ammo", 0, Vector3(566.0, 0, -150.0), _t("Ammo", ""), Color(0.45, 0.85, 0.45))
	_add_pickup("health", 0, Vector3(566.0, 0, -166.0), _t("Heart +60", ""), Color(0.95, 0.16, 0.22))
	_add_pickup("weapon", W_SMG, Vector3(369.0, 0, -18.0), _t("Compact SMG", "SMG"), Color(0.95, 0.35, 0.35))
	_add_pickup("weapon", W_SHOTGUN, Vector3(847.0, 0, -313.0), _t("Shotgun", "Shotgun"), Color(0.35, 0.85, 0.80))
	_add_pickup("armor_cash", 0, Vector3(461.0, 0, -60.0), _t("Cash", ""), Color(0.75, 0.45, 1.0))
	_add_pickup("weapon", W_RIFLE, Vector3(847.0, 0, -349.0), _t("Bolt Rifle", ""), Color(0.45, 1.0, 0.55)) # harbor gang stash

func _add_pickup(kind: String, wid: int, pos: Vector3, label_ar: String, color: Color) -> void:
	var node := Node3D.new()
	node.name = "Pickup_" + kind + "_" + str(wid)
	node.position = pos
	node.visible = false
	add_child(node)
	_ring(node, Vector3.ZERO, 0.67, color) # P8-8 subtle ring (was 1.05)
	var core := _prop_box(node, Vector3(0.55, 0.16, 0.16) if kind == "weapon" else Vector3(0.42, 0.42, 0.42),
		Vector3(0, 0.85, 0), _prop_mat(color, 1.2))
	_label3d(node, label_ar, Vector3(0, 1.72, 0), color, 64)
	_pickups.append({"kind": kind, "wid": wid, "pos": pos, "node": node, "core": core,
		"active": true, "respawn": 0.0, "label": label_ar})

func _update_pickups(delta: float) -> void:
	for pk in _pickups:
		var node := pk["node"] as Node3D
		if not bool(pk["active"]):
			pk["respawn"] = float(pk["respawn"]) - delta
			if float(pk["respawn"]) <= 0.0:
				pk["active"] = true
				node.visible = true
			continue
		var d := node.global_position.distance_to(player_pos())
		node.visible = d < 90.0
		if d < 90.0:
			(pk["core"] as MeshInstance3D).rotate_y(delta * 2.2)
			(pk["core"] as MeshInstance3D).position.y = 0.85 + sin(Time.get_ticks_msec() / 380.0) * 0.10
		if d < 1.7 and on_foot():
			_collect_pickup(pk)

func _collect_pickup(pk: Dictionary) -> void:
	match str(pk["kind"]):
		"weapon":
			var wid := int(pk["wid"])
			var w: Dictionary = (crime.get("weapons") as Array)[wid]
			var was_locked := not bool(w["unlocked"])
			w["unlocked"] = true
			if wid not in [W_FIST, W_BAT]:
				w["reserve"] = int(w["reserve"]) + int(w["mag_size"]) * 2
			select_weapon(wid)
			feedback(_t("Picked up %s%s", "%s%s") % [weapon_name(wid), "!" if was_locked else _t(" + ammo", "")])
		"ammo":
			for w in crime.get("weapons"):
				if int(w["mag_size"]) > 0:
					w["reserve"] = int(w["reserve"]) + int(w["mag_size"])
			feedback(_t("Ammo for all weapons", ""))
		"health":
			heal_player(60.0)
			feedback(_t("Heart +60 health", ""))
		"armor_cash":
			add_cash(120, _t("Cash bag", ""))
	pickups_taken += 1
	snd_pickup()
	pk["active"] = false
	pk["respawn"] = 45.0
	(pk["node"] as Node3D).visible = false
	_log("pickup %s wid=%d" % [str(pk["kind"]), int(pk["wid"])])

## Phase 8: the gun shop is enterable; buying works at the outdoor
## kiosk (SHOP_POS) and inside the interior cell alike.
func _at_gun_shop() -> bool:
	return player_pos().distance_to(SHOP_POS) < 4.5 or InteriorMgrScript.is_inside("gunshop")

func _shop_buy(key_num: int) -> void:
	if not _at_gun_shop() or not on_foot():
		return
	match key_num:
		6:
			if bool(crime.call("buy_weapon_or_ammo", W_BAT, 100)):
				select_weapon(W_BAT)
				feedback(_t("Bought the Bat (-100 CR)", "(-100 CR)"))
		7:
			if bool(crime.call("buy_weapon_or_ammo", W_SMG, 450)):
				select_weapon(W_SMG)
				feedback(_t("Bought the Compact SMG (-450 CR)", "(-450 CR)"))
		8:
			if bool(crime.call("buy_weapon_or_ammo", W_SHOTGUN, 600)):
				select_weapon(W_SHOTGUN)
				feedback(_t("Bought the Shotgun (-600 CR)", "(-600 CR)"))
		10:
			if bool(crime.call("buy_weapon_or_ammo", W_RIFLE, 900)):
				select_weapon(W_RIFLE)
				feedback(_t("Bought the Bolt Rifle (-900 CR)", "(-900 CR)"))
		9:
			if cash() >= 150:
				add_cash(-150)
				for w in crime.get("weapons"):
					if int(w["mag_size"]) > 0 and bool(w["unlocked"]):
						w["reserve"] = int(w["reserve"]) + int(w["mag_size"]) * 2
				feedback(_t("Full ammo (-150 CR)", "(-150 CR)"))
			else:
				feedback(_t("Ammo costs 150 CR", "150 CR"))
	snd_pickup()

## Harness/debug helper: grant + equip a weapon without the shop.
func debug_grant_weapon(wid: int) -> void:
	var w: Dictionary = (crime.get("weapons") as Array)[wid]
	w["unlocked"] = true
	if int(w["mag_size"]) > 0:
		w["mag"] = int(w["mag_size"])
		w["reserve"] = maxi(int(w["reserve"]), int(w["mag_size"]) * 3)
	select_weapon(wid)

# -------------------------------------------------------------------- HUD
func _hud_label(parent: Control, text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l

func _build_hud(hud: Node) -> void:
	_hud_root = Control.new()
	_hud_root.name = "GameplayHUD"
	_hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(_hud_root)
	# Wanted stars + health + weapon, top-right under the minimap.
	_stars_lbl = _hud_label(_hud_root, "", 20, Color(1.0, 0.85, 0.25))
	_stars_lbl.anchor_left = 1.0
	_stars_lbl.anchor_right = 1.0
	_stars_lbl.offset_left = -240
	_stars_lbl.offset_right = -16
	_stars_lbl.offset_top = 196
	_stars_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stars_lbl.visible = false # Item 5: ProfessionalHUD owns stars/HP/weapon
	var hp_bg := ColorRect.new()
	hp_bg.color = Color(0, 0, 0, 0.55)
	hp_bg.anchor_left = 1.0
	hp_bg.anchor_right = 1.0
	hp_bg.offset_left = -216
	hp_bg.offset_right = -16
	hp_bg.offset_top = 238
	hp_bg.offset_bottom = 254
	hp_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(hp_bg)
	_hp_fg = ColorRect.new()
	_hp_fg.color = Color(0.35, 0.90, 0.45)
	_hp_fg.anchor_left = 1.0
	_hp_fg.anchor_right = 1.0
	_hp_fg.offset_left = -214
	_hp_fg.offset_right = -18
	_hp_fg.offset_top = 240
	_hp_fg.offset_bottom = 252
	_hp_fg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(_hp_fg)
	hp_bg.visible = false
	_hp_fg.visible = false
	_weapon_lbl = _hud_label(_hud_root, "", 20, Color(1, 1, 1))
	_weapon_lbl.anchor_left = 1.0
	_weapon_lbl.anchor_right = 1.0
	_weapon_lbl.offset_left = -440
	_weapon_lbl.offset_right = -16
	_weapon_lbl.offset_top = 258
	_weapon_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_weapon_lbl.visible = false
	# Objective, top-centre below the feedback toast.
	_objective_lbl = _hud_label(_hud_root, "", 20, Color(1.0, 0.90, 0.45))
	_objective_lbl.anchor_left = 0.5
	_objective_lbl.anchor_right = 0.5
	_objective_lbl.offset_left = -420
	_objective_lbl.offset_right = 420
	_objective_lbl.offset_top = 92
	_objective_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_objective_lbl.visible = false
	# Interaction prompt, bottom-centre above the interior prompt pill.
	_prompt_lbl = _hud_label(_hud_root, "", 20, Color(1.0, 0.95, 0.75))
	_prompt_lbl.anchor_left = 0.5
	_prompt_lbl.anchor_right = 0.5
	_prompt_lbl.anchor_top = 1.0
	_prompt_lbl.anchor_bottom = 1.0
	_prompt_lbl.offset_left = -360
	_prompt_lbl.offset_right = 360
	_prompt_lbl.offset_top = -248
	_prompt_lbl.offset_bottom = -216
	_prompt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Shop panel.
	_shop_panel = PanelContainer.new()
	_shop_panel.anchor_left = 0.5
	_shop_panel.anchor_right = 0.5
	_shop_panel.anchor_top = 0.5
	_shop_panel.anchor_bottom = 0.5
	_shop_panel.offset_left = -580
	_shop_panel.offset_right = -220
	_shop_panel.offset_top = -130
	_shop_panel.offset_bottom = 60
	_shop_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.09, 0.88)
	sb.corner_radius_top_left = 12
	sb.corner_radius_top_right = 12
	sb.corner_radius_bottom_left = 12
	sb.corner_radius_bottom_right = 12
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	_shop_panel.add_theme_stylebox_override("panel", sb)
	var shop_lbl := _hud_label(_shop_panel,
		_t("GUN SHOP\nBat — 100 CR\nCompact SMG — 450 CR\nShotgun — 600 CR\nFull ammo — 150 CR", "GUN SHOP"),
		20, Color(1.0, 0.92, 0.80))
	shop_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shop_panel.visible = false
	_hud_root.add_child(_shop_panel)
	# Crosshair + hitmarker.
	_crosshair = Control.new()
	_crosshair.set_anchors_preset(Control.PRESET_FULL_RECT)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(_crosshair)
	# P13 WS3: phone-readable crosshair — dark outline under a bright
	# core + centre dot (old 2px white ticks vanished on bright
	# daytime roads). Core recolours orange-red on aim-assist lock,
	# so the player SEES when the shot will hit.
	_crosshair_parts.clear()
	for spec in [[-19, -2, 13, 4], [6, -2, 13, 4], [-2, -19, 4, 13],
			[-2, 6, 4, 13], [-2, -2, 4, 4]]:
		for layer in range(2):
			var r := ColorRect.new()
			var grow := 2 if layer == 0 else 0
			r.color = Color(0, 0, 0, 0.75) if layer == 0 \
				else Color(1, 1, 1, 0.95)
			r.anchor_left = 0.5
			r.anchor_right = 0.5
			r.anchor_top = 0.5
			r.anchor_bottom = 0.5
			r.offset_left = spec[0] - grow
			r.offset_top = spec[1] - grow
			r.offset_right = spec[0] + spec[2] + grow
			r.offset_bottom = spec[1] + spec[3] + grow
			r.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_crosshair.add_child(r)
			if layer == 1:
				_crosshair_parts.append(r)
	_crosshair.visible = false
	_hitmarker = _hud_label(_hud_root, "✕", 20, Color(1.0, 0.35, 0.30))
	_hitmarker.anchor_left = 0.5
	_hitmarker.anchor_right = 0.5
	_hitmarker.anchor_top = 0.5
	_hitmarker.anchor_bottom = 0.5
	# SHOOTFIX WS-C: centred ON the crosshair (was floating 6-34 px
	# above it, disconnected from the point of aim) with a dark
	# outline so it reads against bright daytime roads/buildings.
	_hitmarker.offset_left = -26
	_hitmarker.offset_right = 26
	_hitmarker.offset_top = -26
	_hitmarker.offset_bottom = 26
	_hitmarker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hitmarker.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hitmarker.add_theme_color_override("font_outline_color",
		Color(0, 0, 0, 0.95))
	_hitmarker.add_theme_constant_override("outline_size", 6)
	_hitmarker.visible = false
	# Phase 5 WS-A bust/escape meter: the arrest and escape
	# timers were invisible (one toast, then BUSTED).
	# SHOOTFIX WS-C: moved out of the top banner stack (mission +
	# WANTED + turf banners already own the top centre; the arrest
	# label/bar piled under them mid-firefight) to a compact
	# bottom-centre meter above the prompt line, clear of the
	# touch discs on the right and health on the left.
	_bust_bg = ColorRect.new()
	_bust_bg.color = Color(0.02, 0.03, 0.05, 0.78)
	_bust_bg.anchor_left = 0.5; _bust_bg.anchor_right = 0.5
	_bust_bg.anchor_top = 0.0; _bust_bg.anchor_bottom = 0.0
	_bust_bg.offset_left = -150; _bust_bg.offset_right = 150
	_bust_bg.offset_top = 130; _bust_bg.offset_bottom = 146
	_bust_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bust_bg.visible = false
	_hud_root.add_child(_bust_bg)
	_bust_fg = ColorRect.new()
	_bust_fg.color = Color(0.35, 0.55, 1.0, 0.95)
	_bust_fg.anchor_left = 0.5; _bust_fg.anchor_right = 0.5
	_bust_fg.anchor_top = 0.0; _bust_fg.anchor_bottom = 0.0
	_bust_fg.offset_left = -147; _bust_fg.offset_right = -147
	_bust_fg.offset_top = 133; _bust_fg.offset_bottom = 143
	_bust_fg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bust_fg.visible = false
	_hud_root.add_child(_bust_fg)
	_bust_lbl = _hud_label(_hud_root, "", 20, Color(1, 1, 1))
	_bust_lbl.anchor_left = 0.5; _bust_lbl.anchor_right = 0.5
	# PHASE2 (U12): top-centre under the card row (was bottom-
	# centre, painted across the car body / hero while hiding).
	_bust_lbl.anchor_top = 0.0; _bust_lbl.anchor_bottom = 0.0
	_bust_lbl.offset_left = -160; _bust_lbl.offset_right = 160
	_bust_lbl.offset_top = 104; _bust_lbl.offset_bottom = 128
	_bust_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bust_lbl.visible = false
	# Damage flash + busted/wasted overlay + controls hint.
	_damage_rect = ColorRect.new()
	_damage_rect.color = Color(0.85, 0.10, 0.08, 0.0)
	_damage_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_damage_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(_damage_rect)
	_build_health_overlay()
	_overlay_lbl = _hud_label(_hud_root, "", 48, Color.WHITE)
	_overlay_lbl.anchor_left = 0.5
	_overlay_lbl.anchor_right = 0.5
	_overlay_lbl.anchor_top = 0.30
	_overlay_lbl.anchor_bottom = 0.30
	_overlay_lbl.offset_left = -420
	_overlay_lbl.offset_right = 420
	_overlay_lbl.offset_top = -50
	_overlay_lbl.offset_bottom = 30
	_overlay_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_lbl.visible = false
	_overlay_sub = _hud_label(_hud_root, "", 20, Color(1, 1, 1))
	_overlay_sub.anchor_left = 0.5
	_overlay_sub.anchor_right = 0.5
	_overlay_sub.anchor_top = 0.30
	_overlay_sub.anchor_bottom = 0.30
	_overlay_sub.offset_left = -420
	_overlay_sub.offset_right = 420
	_overlay_sub.offset_top = 36
	_overlay_sub.offset_bottom = 76
	_overlay_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_sub.visible = false
	# PHASE2 (U04): desktop-style controls hint DELETED at owner.
	# Touch-only game; the intro pill teaches the discs. (The HUD
	# declutter used to race-hide this line — root cause gone.)

## Floating damage numbers (pooled Label3D, zero per-hit allocation).
## PROF2 WS-C: a rifle burst (0.13 s/round) used to spawn one label
## per round, alternating sides and rising 0.85 m/s for ~1 s, so 7-9
## labels piled into a garbled stack floating well above/right of
## the enemy (integration 8.6-9.3 s). Now hits on the SAME target
## within 0.5 s coalesce into ONE running total ("-156 x3"); a later
## hit after the window takes the next vertical slot above it (cap
## 3 active per target, then it merges into the newest). Labels are
## anchored just above the target's head and FOLLOW the target each
## frame with a slow, capped rise, so they stay attached to the
## enemy instead of drifting off into the sky.
const DMG_COALESCE_MS := 500
const DMG_MAX_PER_TARGET := 3

func _dmg_key(pos: Vector3, target: Node3D) -> String:
	if target != null and is_instance_valid(target):
		return "t%d" % target.get_instance_id()
	return "p%d_%d" % [int(round(pos.x / 2.0)), int(round(pos.z / 2.0))]

func _dmg_text(slot: Dictionary) -> String:
	if str(slot.get("override", "")) != "":
		return str(slot["override"])
	var s := "-%d" % int(round(float(slot["total"])))
	if bool(slot["headshot"]):
		s += "!"
	if int(slot["hits"]) > 1:
		s += " x%d" % int(slot["hits"])
	return s

func show_damage_number(pos: Vector3, dmg: float, headshot: bool = false,
		text_override: String = "", target: Node3D = null) -> void:
	if _dmg_numbers.is_empty():
		for i in range(14):
			var l := Label3D.new()
			l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			l.no_depth_test = true
			l.font_size = 46 # PROF10 WS-D: prof9 numbers borderline small in motion
			l.pixel_size = 0.0050
			l.outline_size = 10
			l.outline_modulate = Color(0, 0, 0, 0.95)
			l.visible = false
			l.top_level = true
			add_child(l)
			_dmg_numbers.append({"node": l, "t": 0.0, "life": 1.0,
				"key": "", "total": 0.0, "hits": 0, "headshot": false,
				"override": "", "target": null, "anchor": Vector3.ZERO,
				"slot_i": 0, "side": 1.0, "rise": 0.0,
				"clear": Vector3.ZERO, "last_ms": -100000})
	var key := _dmg_key(pos, target)
	# PROF8 WS-C: damage text on an already-down target never
	# refreshes to full life (burst round landing after KO).
	var target_down: bool = target != null and is_instance_valid(target) \
		and "ai_state" in target and int(target.get("ai_state")) == 3
	# PROF9 WS-C: a plain number landing after the KO label on a
	# down target only garbles it; KO label alone confirms.
	if target_down and text_override == "":
		for s in _dmg_numbers:
			if float(s["t"]) > 0.0 and str(s["key"]) == key \
					and str(s["override"]) != "":
				return
	# PROF8 WS-C: a KO label REPLACES the running total instead of
	# stacking over it ("KO! / -260! x5" lingered into the closing
	# walk, prof7 f136-144). Same-target damage labels fade out
	# within 0.3 s; the KO label itself lives 0.95 s.
	if text_override != "":
		for s in _dmg_numbers:
			if float(s["t"]) > 0.0 and str(s["key"]) == key \
					and str(s["override"]) == "":
				# PROF8 resume: hide now, not 0.3s fade in same slot
				# (wsC capture read garbled "-1KO!x3" overlap).
				s["t"] = 0.0
				(s["node"] as Label3D).visible = false
	# Game time, not wall clock: on a slow device (or fixed-fps
	# capture) wall gaps between rounds exceed the window and
	# the burst would never coalesce.
	var now := int(_dmg_clock_ms)
	damage_numbers_shown += 1
	if text_override == "":
		# Coalesce into the newest live label for this target when
		# the burst is still running, or when the per-target cap is
		# already reached (never a 4th stacked label).
		var newest: Dictionary = {}
		var active := 0
		for s in _dmg_numbers:
			if float(s["t"]) > 0.0 and str(s["key"]) == key \
					and str(s["override"]) == "":
				active += 1
				if newest.is_empty() or int(s["last_ms"]) \
						> int(newest["last_ms"]):
					newest = s
		if not newest.is_empty() and (now - int(newest["last_ms"]) \
				<= DMG_COALESCE_MS or active >= DMG_MAX_PER_TARGET):
			newest["total"] = float(newest["total"]) + dmg
			newest["hits"] = int(newest["hits"]) + 1
			newest["headshot"] = bool(newest["headshot"]) or headshot
			newest["last_ms"] = now
			newest["anchor"] = pos
			if target != null and is_instance_valid(target):
				newest["target"] = target
			newest["life"] = 0.35 if target_down else (1.05 if bool(newest["headshot"]) else 0.95) # PROF10 WS-D readable in motion
			newest["t"] = float(newest["life"])
			var mlbl := newest["node"] as Label3D
			mlbl.text = _dmg_text(newest)
			mlbl.modulate = Color(1.0, 0.42, 0.30) \
				if bool(newest["headshot"]) else Color(1.0, 0.97, 0.90)
			mlbl.font_size = 52 if bool(newest["headshot"]) else 46
			mlbl.scale = Vector3.ONE * 1.06 # PROF10 WS-D slight pop, not arcade
			mlbl.visible = true
			damage_numbers_coalesced += 1
			_place_damage_number(newest, 1.0)
			return
	# New label: vertical slot = live labels already on this target
	# (KO sits above the running total), spaced in _place below.
	var slot_i := 0
	for s in _dmg_numbers:
		if float(s["t"]) > 0.0 and str(s["key"]) == key:
			slot_i += 1
	# PROF8 WS-C: KO sits in slot 0 (it replaced the total), not
	# floating a full slot above the fallen body.
	slot_i = mini(slot_i, DMG_MAX_PER_TARGET - 1) \
		if text_override == "" else 0
	var slot: Dictionary = {}
	for i in range(_dmg_numbers.size()):
		var cand: Dictionary = _dmg_numbers[
			(_dmg_idx + i) % _dmg_numbers.size()]
		if float(cand["t"]) <= 0.0:
			slot = cand
			_dmg_idx = (_dmg_idx + i + 1) % _dmg_numbers.size()
			break
	if slot.is_empty(): # pool exhausted: recycle round-robin
		slot = _dmg_numbers[_dmg_idx % _dmg_numbers.size()]
		_dmg_idx += 1
	slot["key"] = key
	slot["total"] = dmg
	slot["hits"] = 1
	slot["headshot"] = headshot
	slot["override"] = text_override
	slot["target"] = target if target != null \
		and is_instance_valid(target) else null
	slot["anchor"] = pos
	slot["slot_i"] = slot_i
	slot["side"] = 1.0 if slot_i % 2 == 0 else -1.0
	slot["rise"] = 0.0
	slot["clear"] = Vector3.ZERO
	slot["last_ms"] = now
	slot["life"] = 1.10 if text_override != "" else (0.35 if target_down else (1.05 if headshot else 0.95)) # PROF10 WS-D
	slot["t"] = float(slot["life"])
	var lbl := slot["node"] as Label3D
	lbl.text = _dmg_text(slot)
	lbl.modulate = Color(1.0, 0.42, 0.30) if headshot \
		else Color(1.0, 0.97, 0.90) # PROF10 WS-D brighter, still not arcade
	lbl.font_size = 56 if text_override != "" else (52 if headshot else 46)
	lbl.scale = Vector3.ONE * 1.10
	lbl.visible = true
	_place_damage_number(slot, 1.0)

## Anchor a damage label just above its target's head (or at the
## hit point when targetless), small side offset, vertical slot
## spacing, capped hero-clearance push, slow capped rise.
func _place_damage_number(slot: Dictionary, clear_lerp: float) -> void:
	var lbl := slot["node"] as Label3D
	var tgt = slot["target"]
	var base: Vector3 = slot["anchor"]
	if tgt != null and is_instance_valid(tgt):
		# PROF8 WS-C: once the target is down (ai_state 3) the
		# label sits over the fallen body, not floating at
		# standing head height where it reads over the hero.
		var down: bool = "ai_state" in tgt and int(tgt.get("ai_state")) == 3
		base = (tgt as Node3D).global_position \
			+ Vector3(0, 1.30 if down else 1.98, 0)
	var dist := base.distance_to(camera_pos())
	var dscale := clampf(dist / 11.0, 0.75, 1.75)
	lbl.pixel_size = 0.0050 * dscale # PROF10 WS-D +51% glyph at 11 m
	var cam_r := camera_forward().cross(Vector3.UP)
	cam_r = cam_r.normalized() if cam_r.length_squared() > 0.001 \
		else Vector3.RIGHT
	var want_clear := _feedback_clear_offset(base)
	var clear: Vector3 = slot["clear"]
	clear = clear.lerp(want_clear, clampf(clear_lerp, 0.0, 1.0))
	slot["clear"] = clear
	# When pushed clear of the hero, keep the number on that same
	# side so side-offset and clearance never fight each other.
	var side := float(slot["side"])
	if clear.length_squared() > 0.001 \
			and absf(clear.dot(cam_r)) > 0.01:
		side = signf(clear.dot(cam_r))
	# Slot 0 sits above the HP bar (2.05 m) + diamond marker so
	# the bar never strikes through the digits (run3 crop); slot
	# spacing exceeds glyph height at every distance scale.
	lbl.global_position = base \
		+ cam_r * side * 0.12 * dscale + clear \
		+ Vector3(0, (0.34 + float(slot["slot_i"]) * 0.34) * dscale # PROF10 WS-D slots clear bigger glyph
			+ float(slot["rise"]), 0)

func _update_damage_numbers(delta: float) -> void:
	_dmg_clock_ms += delta * 1000.0
	for slot in _dmg_numbers:
		if float(slot["t"]) > 0.0:
			slot["t"] = float(slot["t"]) - delta
			var lbl := slot["node"] as Label3D
			# Slow rise, capped: the old 0.85 m/s for ~1 s left
			# numbers ~0.9 m above the enemy's head.
			slot["rise"] = minf(float(slot["rise"]) + delta * 0.20,
				0.14) # PROF8 WS-C: less drift off the body
			_place_damage_number(slot, delta * 8.0)
			lbl.scale = lbl.scale.lerp(Vector3.ONE,
				clampf(delta * 10.0, 0.0, 1.0))
			lbl.modulate.a = clampf(float(slot["t"]) / 0.28, 0.0, 1.0) # PROF8 WS-C fade
			if float(slot["t"]) <= 0.0:
				lbl.visible = false
				slot["key"] = ""

## Telemetry for harnesses: live damage labels (text/pos/hits).
func damage_number_debug() -> Array:
	var out: Array = []
	for slot in _dmg_numbers:
		if float(slot["t"]) > 0.0:
			out.append({"text": (slot["node"] as Label3D).text,
				"pos": (slot["node"] as Label3D).global_position,
				"hits": int(slot["hits"]),
				"total": float(slot["total"])})
	return out

## Red X = flesh hit (bigger on headshot/KO), small white = world.
func _show_hitmarker(flesh: bool = true, strong: bool = false) -> void:
	# SHOOTFIX WS-C: flesh marker bigger and held longer — at phone
	# size in a bright street the old 36 px / 0.34 s tick was gone
	# before it registered, especially between rifle rounds.
	# PROF11 WS-D: prof10 integration flagged the red X as large
	# (54 px font x 1.60 pop = ~86 px, over twice the crosshair
	# span). 34 px x 1.25 pop = ~43 px still reads at phone size
	# without covering the target; hold shortened to match.
	_hitmarker_t = 0.45 if strong else (0.35 if flesh else 0.18)
	if _hitmarker:
		_hitmarker.visible = true
		_hitmarker.add_theme_color_override("font_color",
			Color(1.0, 0.20, 0.16) if flesh else Color(1, 1, 1, 0.85))
		_hitmarker.add_theme_font_size_override("font_size",
			34 if strong else (28 if flesh else 18))
		# Phase 5 WS-A pop: marker lands big and settles, so a
		# hit reads in peripheral vision at phone size.
		_hitmarker.pivot_offset = _hitmarker.size * 0.5
		var pop := 1.25 if strong else (1.18 if flesh else 1.05)
		_hitmarker.scale = Vector2(pop, pop)

## PROF WS-C: if `pos` projects inside the hero silhouette (target
## beyond the hero, near the camera->hero axis), return a camera-
## right offset that moves feedback beside the hero's head instead
## of on top of it. Zero when the target is already clear.
func _feedback_clear_offset(pos: Vector3) -> Vector3:
	var cam := camera_pos()
	var hero_p := player_pos() + Vector3(0, 1.55, 0)
	var axis := hero_p - cam
	var axis_len := axis.length()
	if axis_len < 0.5:
		return Vector3.ZERO
	axis /= axis_len
	var to_pos := pos - cam
	var along := to_pos.dot(axis)
	if along < axis_len + 0.4:
		return Vector3.ZERO # in front of / beside hero, not behind
	var lateral := to_pos - axis * along
	# PROF2 WS-C: hero HEAD half-width projected at target depth.
	# The old 0.62 factor (full shoulder width used as a radius)
	# plus +0.22 up pushed feedback metres right/above the enemy
	# at 8-12 m (integration item 5). 0.40 + small margin, no
	# vertical lift, and the push itself is capped so feedback
	# stays visually attached to its enemy; the silhouette
	# step-out means the foe is usually beside the hero anyway.
	var clear_r := 0.40 * (along / axis_len) + 0.06
	if lateral.length() >= clear_r:
		return Vector3.ZERO
	var cam_r := camera_forward().cross(Vector3.UP)
	cam_r = cam_r.normalized() if cam_r.length_squared() > 0.001 \
		else Vector3.RIGHT
	var side := 1.0 if lateral.dot(cam_r) >= 0.0 else -1.0
	var push := minf(clear_r - absf(lateral.dot(cam_r)), 1.25)
	return cam_r * side * push

## Irregular splat alpha texture: clustered dark lobes + satellite
## speckles with transparent gaps, so a pool never reads as a flat
## ellipse/disc. Deterministic (seeded) — same texture every run.
func _blood_splat_texture() -> Texture2D:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261222
	var lobes: Array = []
	for i in range(9):
		var ang := rng.randf() * TAU
		var rad := rng.randf_range(0.0, 0.42)
		lobes.append([Vector2(0.5 + cos(ang) * rad * 0.8,
			0.5 + sin(ang) * rad), rng.randf_range(0.10, 0.30)])
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	for y in range(128):
		for x in range(128):
			var uv := Vector2(float(x) / 127.0, float(y) / 127.0)
			var a := 0.0
			for lobe in lobes:
				var d := uv.distance_to(lobe[0]) / float(lobe[1])
				a = maxf(a, clampf(1.0 - d, 0.0, 1.0))
			a = a * a * (3.0 - 2.0 * a)
			# ragged edge breakup
			var n := sin(float(x) * 12.9898 + float(y) * 78.233) * 43758.5453
			n = n - floorf(n)
			if a > 0.02 and a < 0.55:
				a *= clampf(n * 1.6, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)

## PROF WS-C realistic blood entry point (gun/melee flesh hits).
## Fine dark mist + droplets at the wound, a small dark wound mark
## riding the victim, and a small irregular ground splat behind
## them that spreads slightly then fades. No bright blob, no big
## flat pool, no spots spattered over the hero.
## PROF2 WS-C: at 8-12 m that read as nothing (integration items
## 4/11: no readable droplets/wound, pool unverifiable). Sizes and
## alpha are up ~40-60% but colours stay dark dried red; repeated
## hits on one victim grow ONE wound mark and ONE ground pool
## (merged, capped ~1.05 m) instead of stacking faint copies, so
## sustained fire leaves a pool that actually reads at range.
func spawn_blood_realistic(pos: Vector3, dir: Vector3,
		target: Node3D = null, ground_y: float = -999.0,
		heavy: bool = false) -> void:
	spawn_hit_burst(pos, dir, heavy)
	_ensure_blood_pools()
	var d := dir
	d.y = 0.0
	d = d.normalized() if d.length_squared() > 0.01 else Vector3.FORWARD
	if target != null and is_instance_valid(target):
		# Reuse this victim's recent wound mark and grow it a
		# little per hit (cap 0.24 m) instead of stacking marks.
		var wslot: Dictionary = {}
		for s in _blood_wounds:
			if float(s["t"]) > 3.5 and s["target"] == target:
				wslot = s
				break
		var ws := 0.27 if heavy else 0.22 # PHASE11 wound reads at 6-10m
		if wslot.is_empty():
			for i in range(_blood_wounds.size()):
				var cand: Dictionary = _blood_wounds[
					(_blood_wound_idx + i) % _blood_wounds.size()]
				if float(cand["t"]) <= 0.0:
					wslot = cand
					_blood_wound_idx = (_blood_wound_idx + i + 1) \
						% _blood_wounds.size()
					break
			if wslot.is_empty():
				wslot = _blood_wounds[
					_blood_wound_idx % _blood_wounds.size()]
				_blood_wound_idx += 1
		else:
			ws = minf(float(wslot.get("size", ws)) * 1.12 + 0.01, 0.24)
		wslot["target"] = target
		wslot["local"] = target.global_transform.affine_inverse() * pos
		wslot["t"] = 6.0
		wslot["size"] = ws
		var wmi := wslot["node"] as MeshInstance3D
		# Billboard material ignores node scale in this path:
		# size the quad itself (was a 1 m dark blob on the victim).
		(wmi.mesh as QuadMesh).size = Vector2(ws, ws * 1.25)
		wmi.scale = Vector3.ONE
		wmi.global_position = pos
		wmi.visible = true
		(wslot["mat"] as StandardMaterial3D).albedo_color.a = 0.88
		blood_wounds_shown += 1
	var gy := ground_y if ground_y > -900.0 else pos.y - 1.1
	var center := Vector3(pos.x + d.x * 0.30, gy + 0.03,
		pos.z + d.z * 0.30)
	# Merge into a young pool already on this patch of ground:
	# it grows and refreshes instead of a second faint splat
	# landing beside/under it. Cap keeps it a pool, not a rug.
	for s in _blood_pools:
		if float(s["t"]) <= 0.0:
			continue
		var age := float(s["life"]) - float(s["t"])
		var p := (s["node"] as MeshInstance3D).global_position
		if age < 5.0 and Vector2(p.x - center.x, p.z - center.z) \
				.length() < 1.30:
			s["sx"] = minf(float(s["sx"]) * 1.16 + 0.03, 1.05)
			s["sz"] = minf(float(s["sz"]) * 1.16 + 0.02, 0.92)
			# Refresh life but keep age past the spread ramp so
			# the pool does not shrink and re-spread per hit.
			s["t"] = float(s["life"]) - minf(age, 1.2)
			var mi := s["node"] as MeshInstance3D
			mi.global_position = p.lerp(center, 0.25)
			mi.visible = true
			blood_pools_merged += 1
			blood_pools_shown += 1
			return
	var gslot: Dictionary = {}
	for i in range(_blood_pools.size()):
		var cand: Dictionary = _blood_pools[
			(_blood_pool_idx + i) % _blood_pools.size()]
		if float(cand["t"]) <= 0.0:
			gslot = cand
			_blood_pool_idx = (_blood_pool_idx + i + 1) \
				% _blood_pools.size()
			break
	if gslot.is_empty():
		gslot = _blood_pools[_blood_pool_idx % _blood_pools.size()]
		_blood_pool_idx += 1
	var gmi := gslot["node"] as MeshInstance3D
	# Irregular splat 0.58-0.80 m across (was 0.42-0.62 at alpha
	# 0.62 near-black: invisible on asphalt at 10 m), x/z unequal,
	# random yaw. Still far under the old rig rug (0.85x1.5 m).
	var sx := _rng.randf_range(0.72, 0.98) * (1.18 if heavy else 1.0)
	var sz := sx * _rng.randf_range(0.68, 0.95)
	gslot["sx"] = sx
	gslot["sz"] = sz
	gslot["yaw"] = _rng.randf() * TAU
	gslot["t"] = 11.0
	gslot["life"] = 11.0
	gmi.global_position = center
	gmi.rotation = Vector3(-PI * 0.5, 0.0, float(gslot["yaw"]))
	gmi.scale = Vector3(sx * 0.55, sz * 0.55, 1.0)
	gmi.visible = true
	(gslot["mat"] as StandardMaterial3D).albedo_color.a = 0.92 # PHASE3 U24
	blood_pools_shown += 1

func _ensure_blood_pools() -> void:
	if not _blood_pools.is_empty():
		return
	var splat := _blood_splat_texture()
	for i in range(24):
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_texture = splat
		# Dark dried red (PROF2: 0.14 read as nothing on asphalt
		# at 10 m); unshaded so it stays dark in sun, not bright.
		mat.albedo_color = Color(0.30, 0.012, 0.012, 0.0) # PHASE3 U24 dark red, not pink on pale stone # P5 visible saturated blood
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		mat.render_priority = 1
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2.ONE
		mi.mesh = q
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.top_level = true
		mi.visible = false
		add_child(mi)
		_blood_pools.append({"node": mi, "mat": mat, "t": 0.0,
			"life": 11.0, "sx": 0.5, "sz": 0.4, "yaw": 0.0})
	for i in range(20):
		var wmat := StandardMaterial3D.new()
		wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		wmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		wmat.albedo_texture = splat
		wmat.albedo_color = Color(0.34, 0.015, 0.015, 0.0) # P5
		wmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		wmat.cull_mode = BaseMaterial3D.CULL_DISABLED
		wmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		wmat.render_priority = 2
		var wmi := MeshInstance3D.new()
		var wq := QuadMesh.new()
		wq.size = Vector2.ONE
		wmi.mesh = wq
		wmi.material_override = wmat
		wmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wmi.top_level = true
		wmi.visible = false
		add_child(wmi)
		_blood_wounds.append({"node": wmi, "mat": wmat, "t": 0.0,
			"target": null, "local": Vector3.ZERO})

func _update_blood_pools(delta: float) -> void:
	for slot in _blood_pools:
		if float(slot["t"]) <= 0.0:
			continue
		slot["t"] = float(slot["t"]) - delta
		var mi := slot["node"] as MeshInstance3D
		if float(slot["t"]) <= 0.0:
			mi.visible = false
			continue
		var age := float(slot["life"]) - float(slot["t"])
		# Spread over ~1.2 s, hold dark, fade out over last 4 s.
		var spread := lerpf(0.55, 1.0, clampf(age / 1.2, 0.0, 1.0))
		mi.scale = Vector3(float(slot["sx"]) * spread,
			float(slot["sz"]) * spread, 1.0)
		var fade := clampf(float(slot["t"]) / 4.0, 0.0, 1.0)
		(slot["mat"] as StandardMaterial3D).albedo_color.a = \
			0.80 * fade * clampf(age / 0.25, 0.0, 1.0)
	for slot in _blood_wounds:
		if float(slot["t"]) <= 0.0:
			continue
		slot["t"] = float(slot["t"]) - delta
		var wmi := slot["node"] as MeshInstance3D
		var tgt = slot["target"]
		if float(slot["t"]) <= 0.0 or tgt == null \
				or not is_instance_valid(tgt):
			wmi.visible = false
			slot["t"] = 0.0
			continue
		wmi.global_position = (tgt as Node3D).global_transform \
			* (slot["local"] as Vector3)
		(slot["mat"] as StandardMaterial3D).albedo_color.a = \
			0.88 * clampf(float(slot["t"]) / 1.5, 0.0, 1.0)

## SHOOTFIX WS-C readable blood burst. The WeaponRig spray (0.105 m
## soft quads, thin count on normal hits) vanished at 10-20 m, so a
## landed round looked like nothing happened. This pooled layer adds
## what the eye actually catches at that range: a deep-red puff that
## blooms at the wound and six droplets thrown along the bullet's
## travel with gravity. Size scales mildly with camera distance so
## it reads at rifle range without turning cartoonish up close.
## Pooled, zero per-hit allocation; depth-tested (never through
## walls), unshaded for contrast against bright daytime streets.
func _hit_burst_texture() -> Texture2D:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in range(64):
		for x in range(64):
			var d := Vector2(x - 31.5, y - 31.5).length() / 31.5
			var a := clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a * (3.0 - 2.0 * a)))
	return ImageTexture.create_from_image(img)

func spawn_hit_burst(pos: Vector3, dir: Vector3, heavy: bool) -> void:
	if _hit_fx.is_empty():
		var tex := _hit_burst_texture()
		# PROF2 WS-C: core mist uses the irregular splat texture
		# (ragged lobes) instead of a radial disc, so a slightly
		# larger/darker core still never reads as a round blob.
		var splat_tex := _blood_splat_texture()
		for i in range(16):
			var puff_mat := StandardMaterial3D.new()
			puff_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			puff_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			puff_mat.albedo_texture = splat_tex
			puff_mat.albedo_color = Color(0.32, 0.015, 0.015, 0.0) # P5
			puff_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
			puff_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
			puff_mat.render_priority = 3
			var puff := MeshInstance3D.new()
			var pq := QuadMesh.new()
			pq.size = Vector2.ONE
			puff.mesh = pq
			puff.material_override = puff_mat
			puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			puff.top_level = true
			puff.visible = false
			add_child(puff)
			var drops: Array = []
			for j in range(14):
				var dm := StandardMaterial3D.new()
				dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				dm.albedo_texture = tex
				dm.albedo_color = Color(0.36, 0.02, 0.02, 0.0) # P5
				dm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
				dm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
				dm.render_priority = 3
				var drop := MeshInstance3D.new()
				var dq := QuadMesh.new()
				dq.size = Vector2.ONE
				drop.mesh = dq
				drop.material_override = dm
				drop.cast_shadow = \
					GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				drop.top_level = true
				drop.visible = false
				add_child(drop)
				drops.append({"node": drop, "mat": dm,
					"vel": Vector3.ZERO})
			_hit_fx.append({"puff": puff, "puff_mat": puff_mat,
				"drops": drops, "t": 0.0, "life": 0.4, "base": 0.6})
	var slot: Dictionary = _hit_fx[_hit_fx_idx % _hit_fx.size()]
	_hit_fx_idx += 1
	var d := dir
	d.y = 0.0
	d = d.normalized() if d.length_squared() > 0.01 else Vector3.FORWARD
	var dist := pos.distance_to(camera_pos())
	# PROF WS-C: fine mist, not a blob. PROF2 WS-C: that was
	# nearly invisible at 8-12 m (droplets 1.4-3.2 cm = sub-pixel
	# at 720p, core alpha 0.12). Droplets/core up ~50% and the
	# distance scale steepened, colours stay dark dried red, so
	# a hit registers at range without a bright cartoon spray.
	var dscale := clampf(dist / 9.5, 0.85, 1.85)
	var base := (0.26 if heavy else 0.21) * dscale
	slot["base"] = base
	slot["life"] = 0.50 if heavy else 0.44
	slot["t"] = float(slot["life"])
	var puff := slot["puff"] as MeshInstance3D
	puff.global_position = pos + d * 0.10
	(puff.mesh as QuadMesh).size = Vector2.ONE * base * 0.6
	puff.scale = Vector3.ONE
	puff.visible = true
	(slot["puff_mat"] as StandardMaterial3D).albedo_color.a = 0.20
	var side := Vector3(-d.z, 0, d.x)
	var di := 0
	for drop in slot["drops"]:
		var node := drop["node"] as MeshInstance3D
		node.global_position = pos + d * _rng.randf_range(0.0, 0.08)
		var mist := di < 3 # faint larger mist motes, slow
		var s := (_rng.randf_range(0.06, 0.10) if mist \
			else _rng.randf_range(0.024, 0.048)) * dscale \
			* (1.2 if heavy else 1.0)
		(node.mesh as QuadMesh).size = Vector2(s, s)
		node.scale = Vector3.ONE
		node.visible = true
		var dm := drop["mat"] as StandardMaterial3D
		dm.albedo_color = Color(_rng.randf_range(0.30, 0.50),
			0.010, 0.010, 0.10 if mist else 0.88)
		drop["a0"] = 0.10 if mist else 0.88
		drop["vel"] = d * _rng.randf_range(0.5, 1.1) \
			+ side * _rng.randf_range(-0.35, 0.35) \
			+ Vector3(0, _rng.randf_range(0.05, 0.45), 0) if mist else \
			d * _rng.randf_range(2.6, 5.2) \
			+ side * _rng.randf_range(-0.55, 0.55) \
			+ Vector3(0, _rng.randf_range(0.3, 1.3), 0)
		di += 1
	hit_bursts_shown += 1

func _update_hit_bursts(delta: float) -> void:
	for slot in _hit_fx:
		if float(slot["t"]) <= 0.0:
			continue
		slot["t"] = float(slot["t"]) - delta
		var life := maxf(float(slot["life"]), 0.01)
		var k := clampf(1.0 - float(slot["t"]) / life, 0.0, 1.0)
		var puff := slot["puff"] as MeshInstance3D
		var grow := lerpf(0.55, 1.05, sqrt(k)) * float(slot["base"])
		(puff.mesh as QuadMesh).size = Vector2(grow, grow)
		(slot["puff_mat"] as StandardMaterial3D).albedo_color.a = \
			0.20 * (1.0 - k * k)
		for drop in slot["drops"]:
			var node := drop["node"] as MeshInstance3D
			var vel: Vector3 = drop["vel"]
			vel.y -= 9.8 * delta
			drop["vel"] = vel
			node.global_position += vel * delta
			(drop["mat"] as StandardMaterial3D).albedo_color.a = \
				float(drop.get("a0", 0.88)) * (1.0 - k)
		if float(slot["t"]) <= 0.0:
			puff.visible = false
			for drop in slot["drops"]:
				(drop["node"] as MeshInstance3D).visible = false

## P12 WS3 prominent player health: big bar bottom-left with heart
## + number, low-health red edge pulse + flashing warning. Separate
## overlay in the director HUD (ProfessionalHUD untouched).
func _build_health_overlay() -> void:
	for i in range(4):
		var e := ColorRect.new()
		e.color = Color(0.85, 0.06, 0.05, 0.0)
		e.mouse_filter = Control.MOUSE_FILTER_IGNORE
		match i:
			0: e.set_anchors_preset(Control.PRESET_TOP_WIDE); e.offset_bottom = 74
			1: e.set_anchors_preset(Control.PRESET_BOTTOM_WIDE); e.offset_top = -74
			2: e.set_anchors_preset(Control.PRESET_LEFT_WIDE); e.offset_right = 74
			3: e.set_anchors_preset(Control.PRESET_RIGHT_WIDE); e.offset_left = -74
		_hud_root.add_child(e)
		_edge_rects.append(e)
	_health_bg = ColorRect.new()
	_health_bg.color = Color(0.02, 0.03, 0.05, 0.78)
	_health_bg.anchor_top = 1.0
	_health_bg.anchor_bottom = 1.0
	_health_bg.offset_left = 14 # P5 taller clear bar
	_health_bg.offset_right = 200
	_health_bg.offset_top = -62
	_health_bg.offset_bottom = -42
	_health_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(_health_bg)
	_health_fg = ColorRect.new()
	_health_fg.color = Color(0.12, 0.95, 0.30) # P5 saturated
	_health_fg.anchor_top = 1.0
	_health_fg.anchor_bottom = 1.0
	_health_fg.offset_left = 17
	_health_fg.offset_right = 197
	_health_fg.offset_top = -59
	_health_fg.offset_bottom = -45
	_health_fg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(_health_fg)
	_health_lbl = _hud_label(_hud_root, "\u2665 100", 17, # P5 heart+number, less text
		Color(0.92, 0.94, 0.96, 0.92))
	_health_lbl.anchor_top = 1.0
	_health_lbl.anchor_bottom = 1.0
	_health_lbl.offset_left = 16
	_health_lbl.offset_right = 200
	_health_lbl.offset_top = -80
	_health_lbl.offset_bottom = -60
	_low_hp_lbl = _hud_label(_hud_root, "LOW HEALTH - FIND A HEART!",
		26, Color(1.0, 0.25, 0.20))
	_low_hp_lbl.anchor_left = 0.5
	_low_hp_lbl.anchor_right = 0.5
	_low_hp_lbl.offset_left = -300
	_low_hp_lbl.offset_right = 300
	_low_hp_lbl.offset_top = 318 # P5 clear of banner
	_low_hp_lbl.offset_bottom = 354
	_low_hp_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_low_hp_lbl.visible = false

func _update_health_overlay(delta: float) -> void:
	if _health_fg == null or crime == null:
		return
	var hp := float(crime.get("player_hp"))
	var frac := clampf(hp / maxf(float(crime.get("player_max_hp")), 1.0),
		0.0, 1.0)
	_health_fg.offset_right = 17.0 + 180.0 * frac
	# PROF9 WS-C contextual fade: full HP + calm = quiet bar;
	# any damage/flash brings it fully back. Touch discs untouched.
	var health_a := 1.0 if (frac < 0.999 or _hp_flash_t > 0.0) else 0.60 # PROF9 WS-C calm but readable
	_health_bg.modulate.a = health_a
	_health_fg.modulate.a = health_a
	_health_lbl.modulate.a = health_a
	_health_fg.color = Color(1.0, 0.10, 0.12) if frac < 0.30 else \
		(Color(1.0, 0.62, 0.05) if frac < 0.55 else Color(0.12, 0.95, 0.30)) # P5 saturated
	_health_lbl.text = "\u2665 %d" % int(ceil(minf(hp, 100.0))) # P5
	_hp_flash_t = maxf(0.0, _hp_flash_t - delta)
	_health_bg.color = Color(0.55, 0.10, 0.08, 0.9) if _hp_flash_t > 0.0 \
		else Color(0.02, 0.03, 0.05, 0.78)
	_low_hp_active = frac < 0.35 and hp > 0.0
	var t := Time.get_ticks_msec() * 0.001
	if _low_hp_active:
		var pulse := 0.5 + 0.5 * sin(t * 6.2)
		var a := (0.16 + 0.30 * pulse) * clampf((0.35 - frac) / 0.35 + 0.45, 0.45, 1.0)
		for e in _edge_rects:
			(e as ColorRect).color.a = a
		_low_hp_lbl.visible = sin(t * 5.0) > -0.35
		_heartbeat_t -= delta
		if _heartbeat_t <= 0.0:
			_heartbeat_t = lerpf(0.55, 1.0, frac / 0.35)
			if not audio_call(["play_heartbeat", "heartbeat"],
					{0: [], 1: [0.9]}):
				# Fallback thump until GameAudio gains a heartbeat
				# sample (play_heartbeat hook above takes over).
				audio_call(["play_impact"],
					{3: ["soft", player_pos(), 0.15]})
	else:
		for e in _edge_rects:
			(e as ColorRect).color.a = 0.0
		_low_hp_lbl.visible = false
		_heartbeat_t = 0.0
	# Phase 5 WS-A directional damage edge (over low-HP pulse).
	if _dmg_dir_t > 0.0 and _dmg_dir_edge >= 0 \
			and _dmg_dir_edge < _edge_rects.size():
		_dmg_dir_t = maxf(0.0, _dmg_dir_t - delta)
		var er := _edge_rects[_dmg_dir_edge] as ColorRect
		er.color.a = maxf(er.color.a, 0.55 * clampf(_dmg_dir_t / 0.85, 0.0, 1.0))

## P12 WS3 enemy HP bar above the head once damaged: pooled quads,
## green->amber->red, lingers 4.5 s after the last hit (empty red
## bar on KO so death reads clearly).
## SHOOTFIX WS-C: bar scales with camera distance (fixed 0.96 m was
## a sliver at 18 m), a white ghost segment shows the chunk just
## lost and drains to the new value, and a red diamond marker above
## the bar keeps the damaged enemy findable at combat distance.
func show_enemy_hp_bar(target: Node3D, hp: float, max_hp: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	var id := target.get_instance_id()
	var slot: Dictionary = _hp_bars.get(id, {})
	if slot.is_empty():
		slot = _hp_bar_slot()
		if slot.is_empty():
			return
		_hp_bars[id] = slot
		slot["ghost"] = 1.0
	slot["target"] = target
	var new_frac := clampf(hp / maxf(max_hp, 1.0), 0.0, 1.0)
	# Ghost holds the pre-hit value, then drains (update below).
	slot["ghost"] = maxf(float(slot.get("ghost", new_frac)),
		float(slot.get("frac", new_frac)))
	slot["ghost_delay"] = 0.35
	slot["frac"] = new_frac
	# PROF20 WS-D KO marker: empty bar lingers 6.0 s (was 2.8)
	# so the downed body stays findable during the chase-in.
	# PROF21 WS-D: 6.0 -> 8.0 s (body still small at chase
	# distance in R20; marker carries the findability).
	slot["t"] = 4.5 if hp > 0.0 else 10.0 # PROF22 KO marker 8->10 s, chase findability
	slot["pop"] = 1.0
	(slot["node"] as Node3D).visible = true
	var frac := float(slot["frac"])
	(slot["fg"] as MeshInstance3D).scale.x = maxf(frac, 0.001)
	(slot["ghost_mi"] as MeshInstance3D).scale.x = \
		maxf(float(slot["ghost"]), 0.001)
	(slot["mat"] as StandardMaterial3D).albedo_color = \
		Color(1.0, 0.10, 0.10) if frac < 0.30 else \
		(Color(1.0, 0.62, 0.05) if frac < 0.55 else Color(0.12, 0.95, 0.30)) # P5 saturated

func _hp_bar_slot() -> Dictionary:
	for slot in _hp_bar_pool:
		if float(slot["t"]) <= 0.0:
			return slot
	if _hp_bar_pool.size() >= 16:
		return {}
	var node := Node3D.new()
	node.name = "EnemyHPBar"
	node.top_level = true
	node.visible = false
	add_child(node)
	var bgmat := StandardMaterial3D.new()
	bgmat.albedo_color = Color(0.03, 0.03, 0.04, 0.78) # P5 clear bar backing
	bgmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bgmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bgmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	bgmat.no_depth_test = true
	bgmat.render_priority = 0
	var bg := MeshInstance3D.new()
	var bq := QuadMesh.new()
	bq.size = Vector2(0.98, 0.19) # P5 taller
	bg.mesh = bq
	bg.material_override = bgmat
	bg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(bg)
	# White ghost (recently lost HP) behind the coloured fill.
	var ghostmat := StandardMaterial3D.new()
	ghostmat.albedo_color = Color(0.90, 0.90, 0.92, 0.55)
	ghostmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ghostmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ghostmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ghostmat.no_depth_test = true
	ghostmat.render_priority = 1
	var ghost := MeshInstance3D.new()
	var gq := QuadMesh.new()
	gq.size = Vector2(0.90, 0.135) # P5
	gq.center_offset = Vector3(-0.45, 0, 0)
	ghost.mesh = gq
	ghost.material_override = ghostmat
	ghost.position = Vector3(0.45, 0, -0.005)
	ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(ghost)
	var fgmat := StandardMaterial3D.new()
	fgmat.albedo_color = Color(0.42, 0.72, 0.44)
	fgmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fgmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	fgmat.no_depth_test = true
	fgmat.render_priority = 2
	var fg := MeshInstance3D.new()
	var fq := QuadMesh.new()
	fq.size = Vector2(0.90, 0.135) # P5
	fq.center_offset = Vector3(-0.45, 0, 0) # anchored at viewer-left
	fg.mesh = fq
	fg.material_override = fgmat
	fg.position = Vector3(0.45, 0, -0.01)
	fg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(fg)
	# Red diamond marker above the bar (damaged-enemy indicator).
	var markmat := StandardMaterial3D.new()
	markmat.albedo_color = Color(1.0, 0.10, 0.10) # P5 saturated
	markmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	markmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	markmat.no_depth_test = true
	markmat.render_priority = 2
	var marker := MeshInstance3D.new()
	var mq := QuadMesh.new()
	mq.size = Vector2(0.07, 0.07)
	marker.mesh = mq
	marker.material_override = markmat
	marker.position = Vector3(0, 0.16, -0.01)
	marker.rotation_degrees.z = 45.0
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(marker)
	var slot := {"node": node, "fg": fg, "mat": fgmat, "t": 0.0,
		"frac": 1.0, "ghost": 1.0, "ghost_mi": ghost,
		"ghost_delay": 0.0, "marker": marker,
		"pop": 0.0, "target": null}
	_hp_bar_pool.append(slot)
	return slot

func _update_hp_bars(delta: float) -> void:
	var cam := camera_pos()
	var dead: Array = []
	for id in _hp_bars.keys():
		var slot: Dictionary = _hp_bars[id]
		slot["t"] = float(slot["t"]) - delta
		var tgt = slot["target"]
		if float(slot["t"]) <= 0.0 or tgt == null \
				or not is_instance_valid(tgt):
			(slot["node"] as Node3D).visible = false
			slot["t"] = 0.0
			dead.append(id)
			continue
		var node := slot["node"] as Node3D
		# PROF20 WS-D: on KO (frac 0) the bar/marker drops from
		# standing head height 2.05 to 0.95, just above the
		# prone body, instead of floating disconnected at chase
		# distance. Standing targets unchanged.
		var bar_y := 1.18 if float(slot.get("frac", 1.0)) <= 0.001 else 2.05 # PROF24 KO only
		var pos := (tgt as Node3D).global_position + Vector3(0, bar_y, 0)
		# PROF WS-C: enemy behind hero -> bar slid beside hero's
		# head (smoothed), never parked on top of it.
		var want_off := _feedback_clear_offset(pos)
		var cur_off: Vector3 = slot.get("off", Vector3.ZERO)
		cur_off = cur_off.lerp(want_off, clampf(delta * 8.0, 0.0, 1.0))
		slot["off"] = cur_off
		node.global_position = pos + cur_off
		var dist := pos.distance_to(cam)
		node.visible = dist < 60.0
		if node.visible and dist > 0.2:
			node.look_at(cam, Vector3.UP)
		slot["pop"] = maxf(0.0, float(slot["pop"]) - delta * 5.0)
		# SHOOTFIX WS-C: near-constant screen size from 8 m out to
		# rifle range instead of shrinking with the enemy.
		# Cap close size too: min 0.85 made a 2 m bar fill the
		# frame (integration 8.5 s). 0.36 at melee, ~1.7 at 18 m.
		# PROF19 scale cap 1.85->1.35 (calmer floating bar)
		var s := clampf(dist / 10.5, 0.36, 1.35) \
			* (1.0 + float(slot["pop"]) * 0.12)
		# PROF21 WS-D: KO bar/marker 1.22x at chase distance so
		# the downed body stays readable; standing unchanged.
		if float(slot.get("frac", 1.0)) <= 0.001:
			s *= 1.46 # PROF24 KO bar/marker scale, standing unchanged
		node.scale = Vector3(s, s, s)
		# Ghost drains to the real value after a short hold.
		if float(slot.get("ghost_delay", 0.0)) > 0.0:
			slot["ghost_delay"] = float(slot["ghost_delay"]) - delta
		elif float(slot.get("ghost", 0.0)) > float(slot["frac"]):
			slot["ghost"] = maxf(float(slot["frac"]),
				float(slot["ghost"]) - delta * 0.45)
			(slot["ghost_mi"] as MeshInstance3D).scale.x = \
				maxf(float(slot["ghost"]), 0.001)
		var marker := slot.get("marker") as MeshInstance3D
		if marker != null:
			# PROF20 WS-D: KO diamond 1.6x (calm colour kept),
			# readable at 28 m chase; damaged-standing unchanged.
			var ko_mul := 2.45 if float(slot.get("frac", 1.0)) <= 0.001 else 1.0 # PROF24 2.35->2.45
			var pulse := (1.0 + 0.12 * sin(Time.get_ticks_msec() * 0.012)) * ko_mul
			marker.scale = Vector3(pulse, pulse, 1.0)
	for id in dead:
		_hp_bars.erase(id)

func _show_overlay(title: String, sub: String, color: Color) -> void:
	_overlay_t = 3.6
	if _overlay_lbl:
		_overlay_lbl.text = title
		_overlay_lbl.add_theme_color_override("font_color", color)
		_overlay_lbl.visible = true
		_overlay_sub.text = sub
		_overlay_sub.visible = true

func _update_hud(delta: float) -> void:
	if _hud_root == null:
		return
	# Slice E: bust/escape meter lives in this root, which was
	# hidden while driving (control_enabled false in a car) — the
	# ARRESTING meter never showed exactly when it mattered.
	_hud_root.visible = bool(hero.get("control_enabled")) or _overlay_t > 0.0 \
		or bool(crime.get("is_jailed")) \
		or (police != null and float(police.get("bust_progress")) > 0.02) \
		or (police != null and bool(police.get("escaping")) and wanted() > 0)
	_hud_t -= delta
	if _overlay_t > 0.0:
		_overlay_t -= delta
		if _overlay_t <= 0.0:
			_overlay_lbl.visible = false
			_overlay_sub.visible = false
	if _hitmarker_t > 0.0:
		_hitmarker_t -= delta
		if _hitmarker:
			_hitmarker.scale = _hitmarker.scale.lerp(
				Vector2.ONE, clampf(delta * 14.0, 0.0, 1.0))
		if _hitmarker_t <= 0.0:
			_hitmarker.visible = false
	if _damage_flash_a > 0.0:
		_damage_flash_a = maxf(0.0, _damage_flash_a - delta * 1.4)
		_damage_rect.color.a = _damage_flash_a
	# CARFIX WS-C: crosshair ONLY while aiming (Ashraf: it sat on
	# screen while just walking with the pistol selected). The brief
	# post-shot / post-equip aim hold (_aim_hold_t, same window the
	# rig holds the aim pose) keeps it up so hip-fire still reads.
	_crosshair.visible = can_act() and current_weapon() not in [W_FIST, W_BAT] \
		and (_aiming or _aim_hold_t > 0.0)
	if _crosshair.visible:
		_crosshair.modulate.a = 1.0 if _aiming else 0.85
		var locked := _lock_target != null \
			and is_instance_valid(_lock_target)
		for r in _crosshair_parts:
			(r as ColorRect).color = Color(1.0, 0.38, 0.16, 1.0) \
				if locked else Color(1, 1, 1, 0.95)
		_crosshair.pivot_offset = _crosshair.size * 0.5
		# Phase 5 WS-A dynamic crosshair: opens with bloom and
		# movement, tightens while aiming — spread you can see.
		var cs := (0.82 if _aiming else 1.05) + _bloom * 26.0 \
			+ clampf(player_speed() / 6.0, 0.0, 1.0) * 0.22
		_crosshair.scale = Vector2(cs, cs)
	_update_health_overlay(delta)
	_update_hp_bars(delta)
	# Phase 5 WS-A bust/escape meter refresh.
	if _bust_lbl != null:
		var bust := float(police.get("bust_progress")) if police else 0.0
		var esc := float(police.get("escape_progress")) if police else 0.0
		var is_escaping: bool = police != null and bool(police.get("escaping"))
		if bust > 0.05:
			_bust_lbl.text = "ARRESTING — MOVE!"
			_bust_lbl.add_theme_color_override("font_color",
				Color(0.55, 0.72, 1.0))
			_bust_fg.color = Color(0.35, 0.55, 1.0, 0.95)
			_bust_fg.offset_right = -147.0 + 294.0 * clampf(bust, 0.0, 1.0)
			_bust_lbl.visible = true; _bust_bg.visible = true
			_bust_fg.visible = true
		elif is_escaping and wanted() > 0 and esc > 0.02 \
				and police != null \
				and (not (police.call("active_cars") as Array).is_empty()
					or int(police.call("officer_count")) > 0):
			_bust_lbl.text = "STAY HIDDEN"
			_bust_lbl.add_theme_color_override("font_color",
				Color(0.55, 0.95, 0.60))
			_bust_fg.color = Color(0.35, 0.90, 0.45, 0.95)
			_bust_fg.offset_right = -147.0 + 294.0 * clampf(esc, 0.0, 1.0)
			_bust_lbl.visible = true; _bust_bg.visible = true
			_bust_fg.visible = true
		else:
			_bust_lbl.visible = false; _bust_bg.visible = false
			_bust_fg.visible = false
	if _hud_t > 0.0:
		return
	_hud_t = 0.12
	var stars := wanted()
	var escaping: bool = police != null and bool(police.get("escaping"))
	var flash := escaping and (Time.get_ticks_msec() / 350) % 2 == 0
	_stars_lbl.text = "★".repeat(stars) + "☆".repeat(5 - stars) if stars > 0 else ""
	_stars_lbl.add_theme_color_override("font_color",
		Color(1, 1, 1, 0.45) if flash else Color(1.0, 0.85, 0.25))
	var hp_frac := clampf(float(crime.get("player_hp")) / maxf(float(crime.get("player_max_hp")), 1.0), 0.0, 1.0)
	_hp_fg.offset_left = -214.0
	_hp_fg.offset_right = -214.0 + 196.0 * hp_frac
	_hp_fg.color = Color(0.90, 0.30, 0.25) if hp_frac < 0.3 else Color(0.35, 0.90, 0.45)
	var wid := current_weapon()
	var w: Dictionary = (crime.get("weapons") as Array)[wid]
	if wid in [W_FIST, W_BAT]:
		_weapon_lbl.text = weapon_name(wid)
	elif bool(crime.get("_reloading")):
		_weapon_lbl.text = "%s — %s" % [weapon_name(wid), _t("RELOADING", "")]
	else:
		_weapon_lbl.text = "%s  %d / %d" % [weapon_name(wid), int(w["mag"]), int(w["reserve"])]
	_shop_panel.visible = _at_gun_shop() and on_foot()
	# Prompt priority: mission > shop > talk.
	var prompt := ""
	if missions:
		prompt = str(missions.call("prompt_text"))
	if prompt == "" and _at_gun_shop() and on_foot():
		prompt = _t("Gun shop — tap a weapon below to buy", "Gun shop")
	# PHASE2 (U14): no Talk prompt over a fist fight — melee live,
	# or the nearest ped is hostile/fleeing/KO, suppresses it.
	var melee_live := melee != null and melee.has_method("is_active") \
			and bool(melee.call("is_active"))
	if prompt == "" and can_act() and not melee_live:
		var ped = nearest_ped(3.2)
		if ped != null and int(_ped_entry(ped)["mood"]) == 0:
			prompt = _t("Talk", "Talk")
	_prompt_lbl.text = prompt

# ------------------------------------------------------------------ frame
func _process(delta: float) -> void:
	if hero == null or crime == null:
		return
	_fire_cd = maxf(0.0, _fire_cd - delta)
	# Weapon visual follows inventory changes made elsewhere (shop menu).
	if rig and int(rig.call("current_weapon")) != current_weapon():
		rig.call("set_weapon", current_weapon())
	# Aim + attack polling (hold-to-fire for SMG / repeat melee).
	_aiming = can_act() and (Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
		or _touch_aim_held())
	_update_vel_track(delta)
	# Aim-assist lock indicator refresh (throttled): crosshair turns
	# orange-red when a shot now would snap to a person.
	_lock_t -= delta
	if _lock_t <= 0.0:
		_lock_t = 0.06
		if can_act() and current_weapon() not in [W_FIST, W_BAT] and rig \
				and (_aiming or _aim_hold_t > 0.0):
			var w_now: Dictionary = (crime.get("weapons") as Array)[current_weapon()]
			var lk := _aim_assist(camera_pos(), camera_forward(),
				float(w_now["range"]) * 1.6, 95.0,
				rig.call("muzzle_world"))
			_lock_target = lk.get("target") if not lk.is_empty() else null
		else:
			_lock_target = null
	if _aiming:
		face_direction(camera_forward(), clampf(14.0 * delta, 0.0, 1.0))
	_aim_hold_t = maxf(0.0, _aim_hold_t - delta)
	# Phase 5 WS-A: bloom decay per weapon. The old flat 0.10/s
	# cleared all bloom between SMG rounds, so sustained fire
	# never actually bloomed.
	var w_now2: Dictionary = (crime.get("weapons") as Array)[current_weapon()]
	_bloom = maxf(0.0, _bloom - delta * float(w_now2.get("bloom_decay", 0.008)))
	# Recoil recovery: return most of the camera kick smoothly.
	if _recoil_owed > 0.00001 and "_cam_pitch" in hero:
		var rec := minf(_recoil_owed, _recoil_owed * delta * 3.4 + delta * 0.004)
		hero.set("_cam_pitch", float(hero.get("_cam_pitch")) - rec)
		_recoil_owed -= rec
	# Weapon pose state for the rig (carry/aim/fire poses, A2).
	# SLICE A holster: a selected gun is NOT held up at spawn or
	# while walking/running (permanent pistol-aim pose, Phase-7
	# error 1). It is drawn only while AIM is held or briefly
	# after firing/equipping/reloading; otherwise the model is
	# hidden and the pure ready-clip locomotion owns the arms.
	var gun_drawn := on_foot() and current_weapon() not in [W_FIST, W_BAT] \
		and (_aiming or _aim_hold_t > 0.0)
	if rig:
		var seated := bool(hero.get("is_seated"))
		var jumping := int(hero.get("jump_phase")) != 0
		rig.set("pose_enabled", on_foot() and not seated and not jumping)
		rig.set("aiming", gun_drawn)
		rig.set("swing_active", melee != null and bool(melee.call("is_active")))
		rig.call("set_weapon_visible", on_foot()
			and (gun_drawn or current_weapon() in [W_FIST, W_BAT]))
	# CLEAN-PRO P1 WS-B: armed upper body is owned by the ready
	# Mixamo clips at full weight (bone-filtered over the leg
	# locomotion blend); WeaponRig no longer poses arms/torso
	# by code, it only attaches the gun model + recoil feedback.
	# Routing by weapon + ground speed + aiming (hero speeds:
	# walk ~2.3, jog 4.6, run 7.0 m/s):
	#   pistol aim/carry -> mix/PistolIdle (stable gun-up hold;
	#   PistolAim lowers the gun mid-loop, fire one-shot only)
	#   long aim / standing ready -> mix/RifleAimIdle
	#   long carry walk -> mix/WalkWithRifle, run -> mix/RifleRun
	# Names go through CharacterAnimGraph._map_ready, which falls
	# back to an existing wsb clip on a body without the mix clip.
	if hero.has_method("anim_set_upper_loop"):
		var wid_now := current_weapon()
		if gun_drawn:
			# Drawn: ready aim clip owns the upper body (unchanged
			# Phase-1 clips). Holstered: no upper loop at all, so
			# idle/walk/run arms are the pure locomotion clip.
			var upper_clip := "wsb/Pistol_Aim_Neutral" \
				if wid_now == W_PISTOL else "wsb/Rifle_Aim"
			hero.call("anim_set_upper_loop", upper_clip, 1.0)
		else:
			hero.call("anim_set_upper_loop", "", 0.0)
	# WS-B death clip countdown -> knockout warp.
	if _death_t >= 0.0:
		_death_t -= delta
		if _death_t < 0.0:
			crime.call("_handle_player_knockout")
	# T-pose guard: a paused AnimationPlayer on foot = rest pose.
	# (WS-B: the AnimationTree drives the player, so is_playing()
	# is false while the graph is active — do not fight it.)
	if on_foot() and not bool(hero.get("is_seated")) and int(hero.get("jump_phase")) == 0 \
			and not (hero.has_method("anim_graph_active")
				and bool(hero.call("anim_graph_active"))):
		var ap = hero.get("_anim_player")
		if ap != null and is_instance_valid(ap) and not ap.is_playing():
			hero.call("_play_anim", "Idle", true)
	# Emulated mouse from touches must not fire (see _input).
	var lmb := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) \
		and _touches_down.is_empty()
	var jkey := Input.is_key_pressed(KEY_J)
	if can_act():
		var wid := current_weapon()
		# Phase 5 WS-A: rifle is automatic like the SMG (touch
		# FIRE repeat already behaved this way; desktop now matches).
		var auto := wid in [W_SMG, W_RIFLE]
		if (lmb and (auto or not _lmb_prev)) or (jkey and (auto or not _j_prev)):
			try_attack()
	_lmb_prev = lmb
	_j_prev = jkey
	var dodge_key := Input.is_key_pressed(KEY_L) \
		or Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)
	if dodge_key and not _dodge_prev and melee:
		melee.call("try_dodge")
	_dodge_prev = dodge_key
	if melee:
		melee_swings = int(melee.get("swings"))
	_update_npc_falls(delta)
	_update_peds(delta)
	_update_pickups(delta)
	# Health regen after 6 s without damage.
	if float(crime.get("player_hp")) > 0.0 and float(crime.get("player_hp")) < float(crime.get("player_max_hp")) \
			and Time.get_ticks_msec() - _last_damage_msec > 6000 and not bool(crime.get("is_jailed")):
		heal_player(4.0 * delta)
	_update_hud(delta)
	_update_damage_numbers(delta)
	_update_hit_bursts(delta)
	_update_blood_pools(delta)

## Faction-NPC KO fall: gravity-eased tip-over of the capsule body
## (crime system snaps it flat; we rewind and animate), head follows,
## landing thud at floor contact.
func _update_npc_falls(delta: float) -> void:
	if _npc_falls.is_empty():
		return
	var done: Array = []
	for id in _npc_falls.keys():
		var st: Dictionary = _npc_falls[id]
		var npc = st.get("npc")
		if npc == null or not is_instance_valid(npc) or int(npc.get("ai_state")) != 3:
			done.append(id)
			continue
		st["t"] = float(st["t"]) + delta
		# PROF8 WS-C: damped tip-over with ground contact, not a
		# flip. Was -14 -> 85 deg in 0.52 s at k^2 (fastest at
		# impact, airborne read). Now 0.9 s smoothstep to 82 deg,
		# then a small damped settle to 85 deg as the body rests;
		# height follows the same curve so it never floats.
		# PROF9 WS-C crumple then tip: sink/kneel first (0-0.35 s),
		# then gravity-accelerating tip to prone, damped settle.
		var t := float(st["t"])
		var kneel := clampf(t / 0.35, 0.0, 1.0)
		kneel = kneel * kneel * (3.0 - 2.0 * kneel)
		var k := clampf((t - 0.35) / 0.8, 0.0, 1.0)
		var ease := pow(k, 1.6)
		var settle_k := clampf((t - 1.15) / 0.45, 0.0, 1.0)
		var settle := sin(settle_k * PI) * (1.0 - settle_k) * 2.0
		var vm = npc.get("visual_mesh")
		if vm != null and is_instance_valid(vm):
			(vm as Node3D).rotation_degrees.x = \
				lerpf(lerpf(-8.0, 16.0, kneel), 84.0, ease) + settle
			(vm as Node3D).position.y = \
				lerpf(lerpf(0.85, 0.60, kneel), 0.28, ease)
		var hm = npc.get("head_mesh")
		if hm != null and is_instance_valid(hm):
			(hm as Node3D).position = Vector3(0.0,
				lerpf(lerpf(1.72, 1.18, kneel), 0.30, ease),
				lerpf(0.0, -0.85, ease))
		if t >= 1.6:
			done.append(id)
			audio_call(["play_impact"],
				{0: [], 1: ["soft"], 2: ["soft", (npc as Node3D).global_position],
				3: ["soft", (npc as Node3D).global_position, 0.85]})
	for id in done:
		_npc_falls.erase(id)
