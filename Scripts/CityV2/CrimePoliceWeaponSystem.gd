class_name CrimePoliceWeaponSystem
extends Node3D

## Unified Open-World Combat, Weapons, Gang AI, Police Wanted & Arrest/Jail System.
## Connects HeroV3, HeroStateController, TrafficManagerV4, CityServicesAndMissionsManager, and HUD.

const InteriorMgrScript = preload("res://Scripts/CityV2/InteriorManager.gd")
# Phase 2 WS-C: Nathan retired; faction bodies from CharacterBodies.
const _Bodies := preload("res://Scripts/Animation/CharacterBodies.gd")
const _DriverBuilder := preload("res://Scripts/CityV4/TrafficDriver.gd") # FIX WS-E

enum WeaponId { FIST, PISTOL, SMG, SHOTGUN, BAT, RIFLE } # RIFLE=5 appended P7 (director adds bat+rifle rows)
# GANG_FINANCIAL appended (Program 3 Phase B third territory); existing
# values unchanged so saved/test faction indices keep their meaning.
enum NpcFaction { CIVILIAN, GANG_EASTSIDE, GANG_HARBOR, POLICE, GANG_FINANCIAL }

# Program 3 Phase B hooks: the Gameplay layer (Scripts/Gameplay/) builds
# on this system instead of duplicating it. Signals report events;
# attack_delegate (when set) owns attack input incl. touch buttons;
# external_police_response / gang_aggro_external hand police spawning
# and gang hostility rules to the Gameplay layer.
signal wanted_changed(level: int, reason: String)
signal player_arrested(fine: int)
signal player_knocked_out
signal npc_damaged(npc: Node3D, dmg: float, knocked_out: bool)
var attack_delegate: Node = null
var external_police_response: bool = false
var gang_aggro_external: bool = false
# Program 5 item 3: when set, ATTACK-state melee (spacing/circling/
# telegraphed swing/contact-frame damage) is owned by the delegate
# (GameplayDirector -> MeleeSystem); this system keeps state/HP/wanted.
var external_melee_ai: bool = false
var melee_ai_delegate: Node = null
enum NpcState { PATROL, FLEE, ATTACK, KNOCKDOWN }

class FactionNPC extends Node3D:
	var faction: int = NpcFaction.CIVILIAN
	var ai_state: int = NpcState.PATROL
	var hp: float = 100.0
	var max_hp: float = 100.0
	var speed: float = 2.6
	var attack_cd: float = 0.0
	var state_timer: float = 0.0
	var home_pos: Vector3 = Vector3.ZERO
	var patrol_target: Vector3 = Vector3.ZERO
	var visual_mesh: MeshInstance3D = null
	var head_mesh: MeshInstance3D = null
	var hitbox: StaticBody3D = null
	var flinch_t: float = 0.0 # Program 4: hit-reaction timer
	var skel_root: Node3D = null
	var anim_player: AnimationPlayer = null
	var cur_anim: String = ""
	# Phase 2 WS-C body selection: kind in CharacterBodies.BODIES,
	# priority NPCs (mission/story givers) always win a skeletal
	# slot over nearer gang/police — never capsule beside the hero.
	var body_kind: String = ""
	var body_variant: int = 0
	var priority_body: bool = false
	var anim_graph = null
	var skeleton: Skeleton3D = null
	var stumble_t: float = 0.0 # FIX WS-E pulled-out driver stagger
	var stumble_total: float = 0.0 # natural2 WS-E: full stumble window
	var stumble_dir := Vector3.ZERO # step-back direction (away from car)
	var stumble_dist: float = 0.0 # metres stepped back (telemetry)
	var stumble_from := Vector3.ZERO # drag end-point (step origin)
	var stumble_target_dist: float = 0.78 # total step-back metres
	var is_ejected_driver: bool = false
	# WS-C directional hit reaction / knockdown / get-up state.
	var hit_dir: Vector3 = Vector3(0, 0, 1) # world dir the blow travels
	var fall_t: float = -1.0 # knockdown clock (<0 not falling)
	var getup_fired: bool = false
	var react_count: int = 0 # Hit_React2 clips fired (telemetry)
	var talk_facing: bool = false
	var patrol_wait: float = 0.0 # CARFIX WS-C idle pause at patrol points
	var idle_next_msec: int = 0 # PROF17 WS-D idle repertoire switch clock
	var idle_idx: int = -1 # PROF17 WS-D current idle clip index
	var talk_t: float = 0.0 # CARFIX WS-C talk stop timeout

var _hero: Node3D = null
var _settings_ref: Node = null # PROFESSIONAL2 WS-A: body-slot budget by tier
var _hero_state: Node = null
var _traffic_mgr: Node = null
var _svc_mgr: Node = null
var _game_ui: Node = null

var player_hp: float = 100.0
var player_max_hp: float = 100.0
var wanted_level: int = 0
var wanted_cooldown: float = 0.0
var is_jailed: bool = false
var jail_timer: float = 0.0
var jail_fine: int = 0
var _arrest_progress: float = 0.0
var _wanted_grace_until_msec: int = 0 # Phase 5 WS-A post-release grace
var _is_blocking: bool = false
var _dodge_cd: float = 0.0

# Program 7 localization: English-primary, Arabic toggle via
# Scripts/Gameplay/Localization.gd static t(en, ar) when present.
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

func weapon_display_name(wid: int) -> String:
	if wid < 0 or wid >= weapons.size():
		return ""
	return _t(str(weapons[wid].get("name", "")), str(weapons[wid].get("name_ar", weapons[wid].get("name", ""))))

var current_weapon: int = WeaponId.PISTOL # FIX WS-C: starter pistol in hand (was FIST: weapons read as absent)
var weapons: Array[Dictionary] = [
	{"name": "Fists", "unlocked": true, "mag": 0, "mag_size": 0, "reserve": 0, "dmg": 28.0, "rate": 0.42, "range": 2.6},
	{"name": "Pistol", "unlocked": true, "mag": 12, "mag_size": 12, "reserve": 48, "dmg": 34.0, "rate": 0.30, "range": 42.0},
	{"name": "Compact SMG", "unlocked": false, "mag": 30, "mag_size": 30, "reserve": 90, "dmg": 18.0, "rate": 0.11, "range": 38.0},
	{"name": "Shotgun", "unlocked": false, "mag": 6, "mag_size": 6, "reserve": 24, "dmg": 65.0, "rate": 0.75, "range": 22.0},
]
var _fire_cd: float = 0.0
var _reloading: bool = false
var _reload_notified: bool = false # WS-C rig reload-pose notify
var _reload_timer: float = 0.0

var _npcs: Array[FactionNPC] = []
# PROF18 WS-D memory: far-LOD capsule/head and KO disc meshes are
# identical for every NPC; share one mesh each instead of building
# a new CapsuleMesh/SphereMesh/CylinderMesh per spawn/KO (only the
# per-NPC material colour/alpha differs).
static var _shared_capsule_mesh: CapsuleMesh = null
static var _shared_head_mesh: SphereMesh = null
static var _shared_disc_mesh: CylinderMesh = null

static func _capsule_mesh() -> CapsuleMesh:
	if _shared_capsule_mesh == null:
		_shared_capsule_mesh = CapsuleMesh.new()
		_shared_capsule_mesh.radius = 0.28
		_shared_capsule_mesh.height = 1.45
		_shared_capsule_mesh.radial_segments = 8
		_shared_capsule_mesh.rings = 3
	return _shared_capsule_mesh

static func _head_mesh() -> SphereMesh:
	if _shared_head_mesh == null:
		_shared_head_mesh = SphereMesh.new()
		_shared_head_mesh.radius = 0.18
		_shared_head_mesh.height = 0.36
		_shared_head_mesh.radial_segments = 8
		_shared_head_mesh.rings = 4
	return _shared_head_mesh

static func _disc_mesh() -> CylinderMesh:
	if _shared_disc_mesh == null:
		_shared_disc_mesh = CylinderMesh.new()
		_shared_disc_mesh.top_radius = 0.5
		_shared_disc_mesh.bottom_radius = 0.5
		_shared_disc_mesh.height = 0.01
		_shared_disc_mesh.radial_segments = 18 # PROF18 was 24
	return _shared_disc_mesh
var _rng := RandomNumberGenerator.new()
var _muzzle_flash: OmniLight3D = null
var _flash_timer: float = 0.0
var last_fire_result: Dictionary = {"fired": false, "hit": false, "weapon": "Fists", "target_hp_after": -1.0}

# Telemetry
var crimes_committed: int = 0
var arrests_count: int = 0
var npc_knockdowns: int = 0

func setup(p_hero: Node3D, p_hero_state: Node, p_traffic: Node, p_svc: Node, p_game_ui: Node = null) -> void:
	_hero = p_hero
	_hero_state = p_hero_state
	_traffic_mgr = p_traffic
	_svc_mgr = p_svc
	_game_ui = p_game_ui
	_rng.seed = 20261202
	_muzzle_flash = OmniLight3D.new()
	_muzzle_flash.light_color = Color(1.0, 0.78, 0.35)
	_muzzle_flash.light_energy = 3.0
	_muzzle_flash.omni_range = 8.0
	_muzzle_flash.shadow_enabled = false
	_muzzle_flash.visible = false
	add_child(_muzzle_flash)
	_spawn_gang_territories()

func spawn_test_npc_at(pos: Vector3, faction: int = NpcFaction.GANG_EASTSIDE) -> FactionNPC:
	return _spawn_faction_npc(faction, NpcState.PATROL, pos)

## P8-B3: streamed-area NPCs (Port Umbra) despawn cleanly with their
## module instead of lingering in the roster forever.
func despawn_npc(npc) -> void:
	if npc == null or not is_instance_valid(npc):
		return
	_npcs.erase(npc)
	(npc as Node).queue_free()

func _spawn_gang_territories() -> void:
	# Eastside Syndicate (Industrial / East Downtown)
	for i in range(4):
		var pos := Vector3(360.0 + float(i % 2) * 18.0, 0.25, -40.0 + float(i / 2) * 16.0)
		_spawn_faction_npc(NpcFaction.GANG_EASTSIDE, NpcState.PATROL, pos)
	# Harbor Crew (South Marina / Coastal)
	for i in range(4):
		var pos := Vector3(840.0 + float(i % 2) * 14.0, 0.25, -340.0 + float(i / 2) * 18.0)
		_spawn_faction_npc(NpcFaction.GANG_HARBOR, NpcState.PATROL, pos)

func _spawn_faction_npc(faction: int, init_state: int, pos: Vector3,
		body_kind: String = "", priority_body: bool = false) -> FactionNPC:
	if _npcs.size() >= 18:
		for n in _npcs:
			if is_instance_valid(n) and n.ai_state == NpcState.KNOCKDOWN:
				n.queue_free()
				_npcs.erase(n)
				break
	var npc := FactionNPC.new()
	npc.faction = faction
	npc.priority_body = priority_body
	npc.body_variant = _npcs.size()
	if body_kind != "":
		npc.body_kind = body_kind
	elif faction == NpcFaction.POLICE:
		npc.body_kind = "chr_c04" # uniform body (+cap/vest on build)
	elif faction == NpcFaction.CIVILIAN:
		npc.body_kind = "mission"
	else:
		npc.body_kind = "gang"
	npc.ai_state = init_state
	npc.home_pos = pos
	npc.patrol_target = pos + Vector3(_rng.randf_range(-12.0, 12.0), 0.0, _rng.randf_range(-12.0, 12.0))
	npc.position = pos
	npc.speed = 4.6 if init_state == NpcState.FLEE else (3.8 if faction == NpcFaction.POLICE else 2.6)

	var body := MeshInstance3D.new()
	var cm := _capsule_mesh() # PROF18 WS-D shared
	var mat := StandardMaterial3D.new()
	# PROF7 WS-C: far-LOD capsule colours muted (was saturated
	# faction primaries = cartoon figures at 60-80 m).
	# PROF15 WS-D: faction colours still read as stiff blue/purple
	# figures in the prof14 clip (police blue, financial purple,
	# harbour teal). Far LOD now wears a natural clothes palette
	# rotated per variant (sand/olive/rust/slate/brown/charcoal);
	# police keep a desaturated uniform navy (readable as police,
	# not a blue mannequin).
	var capsule_cols := [Color(0.42, 0.38, 0.30), Color(0.30, 0.34, 0.28),
		Color(0.45, 0.28, 0.24), Color(0.30, 0.32, 0.35),
		Color(0.38, 0.32, 0.26), Color(0.25, 0.26, 0.25)]
	if faction == NpcFaction.POLICE:
		mat.albedo_color = Color(0.14, 0.18, 0.28) # PROF16 far police capsule was saturated blue
	else:
		mat.albedo_color = capsule_cols[absi(npc.body_variant
			+ faction * 3) % capsule_cols.size()]
	mat.roughness = 0.92
	mat.metallic_specular = 0.15
	body.mesh = cm
	body.material_override = mat
	body.position = Vector3(0.0, 0.85, 0.0)
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	npc.add_child(body)
	npc.visual_mesh = body

	var head := MeshInstance3D.new()
	var hm := _head_mesh() # PROF18 WS-D shared
	var hmat := StandardMaterial3D.new()
	# PROF15 WS-D: far-LOD head skin tones rotate per variant
	# (was one identical tone on every capsule figure).
	var capsule_skins := [Color(0.76, 0.63, 0.53), Color(0.62, 0.47, 0.36),
		Color(0.48, 0.34, 0.25), Color(0.84, 0.71, 0.60)]
	hmat.albedo_color = capsule_skins[absi(npc.body_variant)
		% capsule_skins.size()]
	hmat.roughness = 0.70
	hmat.metallic_specular = 0.25
	head.mesh = hm
	head.material_override = hmat
	head.position = Vector3(0.0, 1.72, 0.0)
	head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	npc.add_child(head)
	npc.head_mesh = head

	# Hitbox StaticBody3D on layer 8 for real PhysicsRayQueryParameters3D weapon hits
	var hb := StaticBody3D.new()
	hb.name = "NPCHitbox"
	hb.collision_layer = 8
	hb.collision_mask = 0
	hb.set_meta("faction_npc", npc)
	var col := CollisionShape3D.new()
	var cs := CapsuleShape3D.new()
	# P13 WS3: generous-but-fair touch hitbox (was r0.38/h1.75).
	cs.radius = 0.46; cs.height = 1.85
	col.shape = cs
	col.position = Vector3(0.0, 0.92, 0.0)
	hb.add_child(col)
	npc.add_child(hb)
	npc.hitbox = hb

	add_child(npc)
	_npcs.append(npc)
	return npc

## FIX WS-E GTA carjacking consequence: the SAME driver who was at
## the wheel (body kind/outfit variant from the car) stumbles out at
## the drag end-point, then flees / shouts+flee / fights back.
## Wanted only when witnessed (ped/officer near, or already wanted);
## stealing a police car is always reported and escalates straight
## to a 3-star vehicle pursuit (PoliceSystem desired cars scale).
var last_carjack_witnessed: bool = false
var last_carjack_reaction: String = ""
func on_vehicle_hijacked(car: Node3D, door_pos: Vector3, reaction: String) -> void:
	crimes_committed += 1
	last_carjack_reaction = reaction
	var is_police_car: bool = ("vehicle_category" in car and str(car.get("vehicle_category")) == "police")
	var fac := NpcFaction.POLICE if is_police_car else NpcFaction.CIVILIAN
	var st := NpcState.ATTACK if reaction == "RESIST" else NpcState.FLEE
	var kind := ""
	if car.has_method("driver_body_kind"):
		kind = str(car.call("driver_body_kind"))
	var npc := _spawn_faction_npc(fac, st, door_pos, kind, true)
	npc.is_ejected_driver = true
	# natural2 WS-E: step-back stumble window. RESIST recovers fast
	# to fight; flee/shout gets the full two-step stagger.
	npc.stumble_total = 0.65 if reaction == "RESIST" else 1.35 # Slice B room for ready stumble clip
	npc.stumble_t = npc.stumble_total
	npc.stumble_from = door_pos
	npc.stumble_target_dist = 0.50 if reaction == "RESIST" else 0.78
	# Step back away from the car he was dragged from, drifting
	# slightly toward the rear quarter (clear of the open door swing
	# and of the hero hauling him out).
	var away := door_pos - car.global_position
	away.y = 0.0
	if away.length_squared() < 0.01 and _hero:
		away = door_pos - _hero.global_position
		away.y = 0.0
	var rear: Vector3 = car.global_transform.basis.z
	rear.y = 0.0
	npc.stumble_dir = (away.normalized() + rear.normalized() * 0.30).normalized() \
		if away.length_squared() > 0.01 else rear.normalized()
	npc.speed = 4.4 if st == NpcState.FLEE else 3.9
	if car.has_method("driver_variant"):
		npc.body_variant = int(car.call("driver_variant"))
	# Face the hero/car he was pulled from.
	if _hero:
		var to_h := _hero.global_position - door_pos
		to_h.y = 0.0
		if to_h.length_squared() > 0.01:
			npc.rotation.y = atan2(-to_h.x, -to_h.z)
	match reaction:
		"RESIST":
			InteriorMgrScript.show_feedback("Driver fights back!" if not is_police_car else "Officer pulled out — police pursuit!")
		"SHOUT_FLEE":
			InteriorMgrScript.show_feedback("\"Hey! My car!\"")
		_:
			InteriorMgrScript.show_feedback("Carjacked!")
	# Nearby citizens panic (director owns street peds).
	var director := get_tree().get_first_node_in_group("gameplay_director") if is_inside_tree() else null
	if director and director.has_method("_panic_peds"):
		director.call("_panic_peds", door_pos, 20.0)
	var witnessed := is_police_car or wanted_level > 0 or _witness_near(door_pos, npc)
	last_carjack_witnessed = witnessed
	if is_police_car:
		# Immediate pursuit response: floor at 3 stars.
		if wanted_level < 3:
			add_wanted(3 - wanted_level, "Police Car Stolen")
		else:
			add_wanted(1, "Police Car Stolen")
	elif witnessed:
		add_wanted(1, "Vehicle Theft")
	else:
		InteriorMgrScript.show_feedback("No witnesses — clean steal")

func _witness_near(pos: Vector3, exclude: Node) -> bool:
	for n in _npcs:
		if n != exclude and is_instance_valid(n) and n.ai_state != NpcState.KNOCKDOWN \
				and n.global_position.distance_to(pos) < 38.0:
			return true
	var director := get_tree().get_first_node_in_group("gameplay_director") if is_inside_tree() else null
	if director and director.has_method("_witness_near"):
		return bool(director.call("_witness_near", pos, null))
	return false

func add_wanted(stars: int, reason: String) -> void:
	# Phase 5 WS-A wanted fairness: no new wanted while jailed,
	# and minor (1-star) incidents during the short grace after
	# release/recovery do not instantly re-want the player.
	if is_jailed:
		return
	if stars <= 1 and wanted_level == 0 \
			and Time.get_ticks_msec() < _wanted_grace_until_msec:
		return
	var prev := wanted_level
	wanted_level = clampi(wanted_level + stars, 0, 5)
	wanted_cooldown = 16.0
	if wanted_level > prev:
		# SHOOTFIX WS-C: short banner text — the long form stacked
		# with mission/turf banners and covered the fight.
		InteriorMgrScript.show_feedback("WANTED %s — %s" % [
			"★".repeat(wanted_level), reason])
		wanted_changed.emit(wanted_level, reason)
		if not external_police_response:
			_spawn_police_response()

func _spawn_police_response() -> void:
	if _hero == null:
		return
	var active_cops := 0
	for n in _npcs:
		if is_instance_valid(n) and n.faction == NpcFaction.POLICE and n.ai_state != NpcState.KNOCKDOWN:
			active_cops += 1
	var target_cops := mini(wanted_level + 1, 4)
	# SHOOTFIX WS-C: fallback officers arrive from behind/side
	# quarters, never materialising in the player's firing lane.
	var fwd := -_hero.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 0.01 else Vector3.FORWARD
	var side := Vector3(-fwd.z, 0, fwd.x)
	while active_cops < target_cops:
		var sgn := 1.0 if active_cops % 2 == 0 else -1.0
		var spawn_pos := _hero.global_position \
			- fwd * _rng.randf_range(16.0, 24.0) \
			+ side * sgn * _rng.randf_range(8.0, 14.0)
		spawn_pos.y = 0.25
		_spawn_faction_npc(NpcFaction.POLICE, NpcState.ATTACK, spawn_pos)
		active_cops += 1

func _unhandled_input(event: InputEvent) -> void:
	if is_jailed or attack_delegate != null:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1: select_weapon(WeaponId.FIST)
			KEY_2: select_weapon(WeaponId.PISTOL)
			KEY_3: select_weapon(WeaponId.SMG)
			KEY_4: select_weapon(WeaponId.SHOTGUN)
			KEY_R: try_reload()
			KEY_J: try_attack()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _hero_state and _hero_state.state == 0: # ON_FOOT
			try_attack()

func select_weapon(id: int) -> void:
	if id < 0 or id >= weapons.size():
		return
	if not bool(weapons[id]["unlocked"]):
		InteriorMgrScript.show_feedback(_t("%s locked — buy it at the gun shop", "%s") % weapon_display_name(id))
		return
	current_weapon = id
	_reloading = false
	InteriorMgrScript.show_feedback(_t("Equipped: %s", ": %s") % weapon_display_name(id))

func cycle_weapon() -> void:
	for step in range(1, weapons.size() + 1):
		var idx := (current_weapon + step) % weapons.size()
		if bool(weapons[idx]["unlocked"]):
			select_weapon(idx)
			return

func try_reload() -> void:
	var w := weapons[current_weapon]
	if current_weapon == WeaponId.FIST or _reloading:
		return
	if int(w["mag"]) >= int(w["mag_size"]) or int(w["reserve"]) <= 0:
		return
	_reloading = true
	_reload_timer = float(w.get("reload_s", 1.05))
	_notify_rig_reload(_reload_timer)
	InteriorMgrScript.show_feedback(_t("Reloading %s...", "%s...") % weapon_display_name(current_weapon))

## WS-C: start the WeaponRig reload pose on its own clock. Polling
## _reloading from the rig misses the whole reload when one low-fps
## frame delta exceeds the reload duration (crime processes first).
func _notify_rig_reload(dur: float) -> void:
	_reload_notified = true
	# CLEAN-PRO P1: single choke point for touch + keyboard reload.
	# Rifle/SMG/shotgun play the downloaded Mixamo Reloading clip
	# (3.3 s native scaled to reload time); pistol has no Mixamo
	# reload clip in existence, ready wsb clip stays.
	if _hero and _hero.has_method("anim_oneshot_upper"):
		if current_weapon == WeaponId.PISTOL:
			_hero.call("anim_oneshot_upper", "wsb/Pistol_Reload",
					1.667 / maxf(dur, 0.2))
		elif current_weapon != WeaponId.FIST \
				and current_weapon != WeaponId.BAT:
			_hero.call("anim_oneshot_upper", "wsb/Rifle_Reload",
					3.3 / maxf(dur, 0.2))
	if not is_inside_tree():
		return
	var director := get_tree().get_first_node_in_group("gameplay_director")
	if director != null and "rig" in director:
		var rig = director.get("rig")
		if rig != null and is_instance_valid(rig) and rig.has_method("play_reload"):
			rig.call("play_reload", dur)

func try_dodge() -> void:
	if _hero == null or _dodge_cd > 0.0 or is_jailed:
		return
	if _hero_state and _hero_state.state != 0:
		return
	_dodge_cd = 0.85
	var side := _hero.global_transform.basis.x
	_hero.velocity += side * 9.5

## Phase 6 WS-B: the fallback (no-delegate) fire path used to show
## only an omni light -- no tracer, impact or blood. Route the same
## pooled WeaponRig VFX the director path uses when the rig is
## reachable through the delegate; otherwise the light still fires.
func _fire_vfx(from_pos: Vector3, to_pos: Vector3, hit_npc) -> void:
	if attack_delegate == null or not is_instance_valid(attack_delegate):
		return
	var rig = attack_delegate.get("rig") if "rig" in attack_delegate else null
	if rig == null or not is_instance_valid(rig):
		return
	if rig.has_method("spawn_tracer"):
		rig.call("spawn_tracer", from_pos, to_pos)
	if hit_npc == null and rig.has_method("spawn_impact"):
		rig.call("spawn_impact", to_pos, Vector3.UP, "dust")
	# flesh: realistic blood below replaces rig flesh puff
	if hit_npc != null:
		var dir := (to_pos - from_pos)
		dir.y = 0.0
		# PROF WS-C: director's realistic blood (dark mist/droplets,
		# irregular fading splat), not the rig's bright blob/pool.
		if attack_delegate.has_method("spawn_blood_realistic"):
			attack_delegate.call("spawn_blood_realistic", to_pos,
				dir.normalized() if dir.length_squared() > 0.01 else Vector3.FORWARD,
				hit_npc, (hit_npc as Node3D).global_position.y, false)
		elif rig.has_method("spawn_blood"):
			rig.call("spawn_blood", to_pos,
				dir.normalized() if dir.length_squared() > 0.01 else Vector3.FORWARD,
				hit_npc, (hit_npc as Node3D).global_position.y, false)

func try_attack() -> bool:
	if attack_delegate != null and attack_delegate.has_method("try_attack"):
		return bool(attack_delegate.try_attack())
	last_fire_result = {"fired": false, "hit": false, "weapon": weapons[current_weapon]["name"], "target_hp_after": -1.0}
	if is_jailed or _hero == null or _fire_cd > 0.0 or _reloading:
		return false
	if _hero_state and _hero_state.state != 0:
		return false

	var w := weapons[current_weapon]
	if current_weapon != WeaponId.FIST:
		if int(w["mag"]) <= 0:
			try_reload()
			return false
		w["mag"] = int(w["mag"]) - 1
		if _muzzle_flash:
			_muzzle_flash.global_position = _hero.global_position + Vector3(0.0, 1.35, 0.0) - _hero.global_transform.basis.z * 0.8
			_muzzle_flash.visible = true
			_flash_timer = 0.08
		if Global and Global.has_method("play_sfx"):
			Global.play_sfx("crash")
		# Program 4: hero "aim"/"punch" action-pose overlays removed —
		# their arm-swing sign was backwards; WeaponRig owns poses now.

	_fire_cd = float(w["rate"])
	var dmg := float(w["dmg"])
	var rng := float(w["range"])
	var fwd := -_hero.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 0.001 else Vector3.FORWARD

	last_fire_result["fired"] = true
	var hit_any := false

	if current_weapon == WeaponId.FIST:
		for npc in _npcs:
			if not is_instance_valid(npc) or npc.ai_state == NpcState.KNOCKDOWN:
				continue
			var to_npc := npc.global_position - _hero.global_position
			to_npc.y = 0.0
			var dist := to_npc.length()
			if dist <= rng and dist > 0.01 and fwd.dot(to_npc / dist) > 0.45:
				_damage_npc(npc, dmg)
				hit_any = true
				last_fire_result["target_hp_after"] = npc.hp
				break
	else:
		# Real PhysicsRayQueryParameters3D hitscan against walls (1|2) and NPC hitboxes (8)
		var space := _hero.get_world_3d().direct_space_state
		var origin := _hero.global_position + Vector3(0.0, 1.25, 0.0)
		var q := PhysicsRayQueryParameters3D.create(origin, origin + fwd * rng, 1 | 2 | 8)
		q.exclude = [_hero.get_rid()]
		var res := space.intersect_ray(q)
		var hit_pos := origin + fwd * rng
		var hit_npc_vfx = null
		if not res.is_empty():
			hit_pos = res.get("position", hit_pos)
			var collider: Object = res.get("collider", null)
			if collider and collider.has_meta("faction_npc"):
				var hit_npc: FactionNPC = collider.get_meta("faction_npc")
				if is_instance_valid(hit_npc) and hit_npc.ai_state != NpcState.KNOCKDOWN:
					_damage_npc(hit_npc, dmg)
					hit_any = true
					hit_npc_vfx = hit_npc
					last_fire_result["target_hp_after"] = hit_npc.hp
		_fire_vfx(origin + fwd * 0.8, hit_pos, hit_npc_vfx)

	last_fire_result["hit"] = hit_any
	if current_weapon != WeaponId.FIST:
		crimes_committed += 1
		if wanted_level == 0:
			add_wanted(1, "Public Weapon Discharge")
	elif hit_any and wanted_level == 0:
		add_wanted(1, "Street Assault")
	return true

func _damage_npc(npc: FactionNPC, dmg: float) -> void:
	npc.hp -= dmg
	npc.flinch_t = 1.0 # visible stagger (decayed in _update_npcs)
	# WS-C: blow direction (attacker approx = hero; director resolves
	# damage without passing a vector). Drives flinch tilt axis,
	# stagger step and the knockdown fall direction for gang, police
	# and civilian paths alike -- was one fixed +Z tilt for everyone.
	if _hero != null and is_instance_valid(_hero):
		var hd: Vector3 = npc.global_position - _hero.global_position
		hd.y = 0.0
		if hd.length_squared() > 0.04:
			npc.hit_dir = hd.normalized()
	if npc.hp <= 0.0:
		npc.ai_state = NpcState.KNOCKDOWN
		# SLICE C: fall -> lie -> get up in view (was 45 s prone for
		# everyone, so the get-up half of the reference never read).
		npc.state_timer = 8.0 if npc.faction == NpcFaction.CIVILIAN else 16.0
		npc.fall_t = 0.0
		npc.getup_fired = false
		npc_knockdowns += 1
		if npc.skel_root != null and is_instance_valid(npc.skel_root):
			# WS-C ragdoll-lite: the REAL body falls (Death01 clip +
			# directional root tilt/settle in _update_npcs) instead of
			# vanishing and snapping to a flat capsule.
			# PROF8 WS-C: Hit_Knockback is a launched-back clip (body
			# bends/flips through the air, prof7 f126-133) and the
			# leftover flinch tilt compounded it. Death01 collapses
			# to the ground; clear flinch + root tilt first so the
			# fall starts from the standing pose, damped, no flip.
			npc.flinch_t = 0.0
			npc.skel_root.visible = true
			npc.skel_root.rotation_degrees = Vector3.ZERO
			npc.skel_root.position.y = 0.0
			if npc.visual_mesh: npc.visual_mesh.visible = false
			if npc.head_mesh: npc.head_mesh.visible = false
			if npc.anim_graph:
				npc.anim_graph.set_locomotion(Vector2.ZERO)
				npc.anim_graph.set_action_loop("", 0.0)
				npc.anim_graph.oneshot_full("wsb/Death01", 0.95) # PROF9 WS-C crumple only; frozen at kneel, tip procedural
		else:
			# Far LOD capsule: director animates the fall; get-up
			# rise is animated in _update_npcs (was a snap upright).
			# PROFESSIONAL2 WS-A: within 60 m stay hidden until the
			# knockdown slot build in _update_npcs rigs the body —
			# never a flat capsule corpse at readable range.
			var show_cap := _hero == null \
				or not is_instance_valid(_hero) \
				or npc.global_position.distance_squared_to(
					_hero.global_position) > 3600.0
			if npc.visual_mesh:
				npc.visual_mesh.visible = show_cap
				npc.visual_mesh.rotation_degrees.x = 85.0
				npc.visual_mesh.position.y = 0.28
			if npc.head_mesh:
				npc.head_mesh.visible = show_cap
				npc.head_mesh.position = Vector3(0.0, 0.30, -0.85)
		if npc.faction in [NpcFaction.GANG_EASTSIDE, NpcFaction.GANG_HARBOR, NpcFaction.GANG_FINANCIAL]:
			if _svc_mgr and "_player_cash" in _svc_mgr:
				_svc_mgr._player_cash += 75
				InteriorMgrScript.show_feedback("Gang Member Defeated! (+75 CR)")
	else:
		# SLICE C: a hit civilian runs (was: every faction NPC,
		# civilians included, turned ATTACK and fought the hero).
		# A resisting ejected driver already in ATTACK keeps fighting.
		if npc.faction == NpcFaction.CIVILIAN \
				and npc.ai_state != NpcState.ATTACK:
			npc.ai_state = NpcState.FLEE
			npc.state_timer = 0.0
			npc.speed = 4.4
		else:
			npc.ai_state = NpcState.ATTACK
		_alert_nearby_allies(npc.faction, npc.global_position)
		# WS-C: real hit-reaction clip on the skeletal body (the clip
		# existed in the library; faction NPCs never played it).
		if npc.anim_graph and npc.skel_root != null and npc.skel_root.visible:
			# WS-D: alternate the two hit-reaction clips.
			npc.anim_graph.oneshot_full(
					"wsd/Hit_React1" if npc.react_count % 2 == 0
					else "wsb/Hit_React2", 1.35)
			npc.react_count += 1
	npc_damaged.emit(npc, dmg, npc.ai_state == NpcState.KNOCKDOWN)

## PROF15 WS-D: per-NPC ground-speed multiplier (0.88..1.12,
## deterministic from variant+faction). Every faction NPC used
## to patrol/attack/flee at one identical speed in lockstep
## straight lines — the "stiff" read in the prof14 clip. The
## same multiplier feeds the animation locomotion speed in
## _ensure_npc_skeletal_lod, so feet stay synced to travel.
func _move_mul(npc: FactionNPC) -> float:
	# PROF16 WS-D bugfix: variant*7 % 7 is always 0, so every
	# member of a faction shared ONE multiplier (wsD16 harness:
	# all six gang patrol speeds identical 2.24 m/s) — the
	# lockstep stiffness prof15 meant to remove. Coprime step
	# gives each variant its own pace 0.88..1.12.
	return 0.88 + 0.04 * float(absi(npc.body_variant * 3
		+ npc.faction * 5) % 7)

## PROF15 WS-D natural outfit/skin variety for authored gang
## bodies. Prof14 clip: the distant enemy is a saturated BLUE
## figure — the Ara brute's pale worksuit multiplied by a blue
## correction tint in CharacterBodies (not this file), and the
## dealer reads purple-grey. Fix from this file, once per body
## build: cloth surfaces are desaturated toward luminance and
## multiplied by a warm natural tint rotated per variant
## (sand/olive/rust/charcoal/brown/burgundy family, red >= blue
## so no blue mannequin survives), skin tones rotate through
## four natural multipliers, hair darkens slightly per variant.
## Police (authored uniform) and ejected drivers (dressed from
## their car outfit) are untouched. Materials are duplicated
## before mutation so shared mesh materials never leak a tint
## to other bodies; emission (distance-lift bounce) follows
## the new albedo.
func _naturalize_body(npc: FactionNPC) -> void:
	if npc.skel_root == null or npc.faction == NpcFaction.POLICE \
			or npc.is_ejected_driver:
		return
	if npc.skel_root.has_meta("wsd15_natural"):
		return
	# PROF19 WS-D: Mixamo authored photo textures keep true
	# colour (same rule as PedestrianController PROF19) -- the
	# cloth tint below has no skin/head material keys to spare
	# on mix bodies and would paint faces warm/desaturated.
	if str(npc.skel_root.get_meta("authored_body", "")) \
			.begins_with("mix_"):
		npc.skel_root.set_meta("wsd15_natural", true)
		return
	npc.skel_root.set_meta("wsd15_natural", true)
	# PROF16 WS-D: the slate tint (0.90,0.92,0.94) was the one
	# blue-leaning entry; every variant tint is warm now (r >= b)
	# on top of the central texture-hue correction in
	# CharacterBodies._authored_tint.
	var cloth_tints := [Color(1.14, 1.05, 0.84), Color(0.94, 1.04, 0.86),
		Color(1.10, 0.94, 0.82), Color(0.94, 0.90, 0.84),
		Color(1.06, 0.98, 0.88), Color(1.12, 0.90, 0.86)]
	var skin_muls := [Color(1.0, 1.0, 1.0), Color(0.92, 0.82, 0.72),
		Color(0.80, 0.64, 0.52), Color(1.04, 0.98, 0.92)]
	var v := absi(npc.body_variant + npc.faction * 3)
	var cloth_tint: Color = cloth_tints[v % cloth_tints.size()]
	var skin_mul: Color = skin_muls[v % skin_muls.size()]
	var skip_keys := ["eye", "eyebrow", "eyelash", "teeth", "tongue",
		"opacity", "lens", "glass", "gold", "watch", "chain",
		"aviator", "sneaker", "shoe", "loafer", "cap underbrim"]
	for n in npc.skel_root.find_children("*", "MeshInstance3D",
			true, false):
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
			for k in skip_keys:
				if k in mname:
					skip = true
			if skip:
				continue
			var dup := (base as StandardMaterial3D).duplicate() \
				as StandardMaterial3D
			if "skin" in mname:
				dup.albedo_color = dup.albedo_color * skin_mul
			elif "hair" in mname or "beard" in mname:
				dup.albedo_color = dup.albedo_color \
					* Color(0.92, 0.90, 0.88)
			else:
				var c := dup.albedo_color
				var lum := 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
				c = c.lerp(Color(lum, lum, lum, c.a), 0.45)
				c = c * cloth_tint
				dup.albedo_color = Color(minf(c.r, 1.0),
					minf(c.g, 1.0), minf(c.b, 1.0), c.a)
			if dup.emission_enabled:
				dup.emission = dup.albedo_color
			mi.set_surface_override_material(surf, dup)

## PROF15 WS-D KO contrast: the prone body read as a small dark
## smudge on dark asphalt at chase distance (prof14 f135/f186,
## KO pose itself was code-only in round 14, never measured).
## While knocked down, body materials get a warm albedo lift
## plus a faint texture-shaped emission (ambient bounce, same
## family as the authored distance-lift) that ramps in with
## the fall and out on get-up, so the sprawled silhouette
## separates from the road without glowing or cartoon outline.
## Original values are stored once per NPC and restored at
## k<=0; materials are duplicated before first mutation.
func _ko_contrast(npc: FactionNPC, k: float) -> void:
	if npc.skel_root == null or not is_instance_valid(npc.skel_root):
		return
	# PROF18 WS-D: contrast scales with hero distance. The prof17
	# fixed lift still read small at chase range yet washed the
	# body pale up close (wsD17 report) -- one fixed value cannot
	# serve both. Near (<=10 m) keeps the prof17 lift exactly;
	# by 30 m it is ~1.7x, so the prone silhouette separates
	# from asphalt where it is actually judged.
	var ko_df := 0.0 # PROF20 WS-D far factor, emission below
	if k > 0.001 and _hero != null and is_instance_valid(_hero):
		var dist := npc.global_position.distance_to(_hero.global_position)
		ko_df = smoothstep(8.0, 26.0, dist) # PROF22 far ramp completes before 28 m chase, near <=8 m unchanged
		# PROF19 WS-D: ramp 0.7 -> 1.0 (2.0x at 30 m); R18
		# f135 KO body still small at chase distance. Near
		# (<=10 m) value unchanged, no close wash added.
		# PROF20 WS-D: cap 1.5 -> 1.6, chase body still small
		# in R19 integration; near value untouched.
		# PROF21 WS-D: cap 1.6 -> 1.68 (R20 f135 body still
		# small at chase distance); near still untouched.
		k = minf(k * (1.0 + 1.0 * ko_df), 1.88) # PROF24 cap up far only, near <=8m unchanged
	var last := float(npc.get_meta("wsd15_ko_k", -1.0))
	# PROF20 WS-D: cache key carries ko_df so the far emission
	# bonus still updates while k sits at its cap.
	var cache_key := k + ko_df * 0.1
	if absf(cache_key - last) < 0.02 and last >= 0.0:
		return
	npc.set_meta("wsd15_ko_k", cache_key)
	if not npc.has_meta("wsd15_ko_mats"):
		var store: Array = []
		for n in npc.skel_root.find_children("*", "MeshInstance3D",
				true, false):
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
				for key in ["opacity", "eye", "eyebrow", "eyelash",
						"teeth", "tongue", "lens", "glass"]:
					if key in mname:
						skip = true
				if skip:
					continue
				var dup := (base as StandardMaterial3D).duplicate() \
					as StandardMaterial3D
				mi.set_surface_override_material(surf, dup)
				store.append([dup, dup.albedo_color,
					dup.emission_enabled, dup.emission,
					dup.emission_energy_multiplier])
		npc.set_meta("wsd15_ko_mats", store)
	var mats: Array = npc.get_meta("wsd15_ko_mats")
	for entry in mats:
		var m := entry[0] as StandardMaterial3D
		if m == null:
			continue
		var orig_albedo: Color = entry[1]
		if k <= 0.001:
			m.albedo_color = orig_albedo
			m.emission_enabled = bool(entry[2])
			m.emission = entry[3]
			m.emission_energy_multiplier = float(entry[4])
		else:
			# PROF16 WS-D: prof15 lift (+16% albedo, +0.15
			# emission) still read small/dark at chase distance
			# (f135). Stronger warm separation, judged in the
			# wsD16 chase shot; still texture-shaped bounce,
			# no outline/glow.
			# PROF17 WS-D: prof16 lift still read small/dark at
			# chase distance (f135, wsD17 before red_px=64).
			# PROF19 WS-D: lift/emission gentled + k capped
			# above -- wsD19 before/after close shots showed
			# the prone body washed WHITE (pale brute/louise
			# + 1.7-2.0x lift + 0.37-0.44 emission), losing
			# the outfit colour that identifies the body.
			var lift := Color(1.0 + 0.15 * k, 1.0 + 0.13 * k,
				1.0 + 0.07 * k)
			m.albedo_color = orig_albedo * lift
			m.emission_enabled = true
			m.emission = m.albedo_color
			m.emission_texture = m.albedo_texture
			m.emission_energy_multiplier = float(entry[4]) \
				+ (0.13 + 0.19 * ko_df) * k # PROF24 far bonus up, near = PROF19

func _ensure_npc_skeletal_lod(npc: FactionNPC, use_skel: bool) -> void:
	# Phase 2 WS-C: real body (gang jacket / mission shirt / CHR
	# variety / police uniform) on the Phase 1 AnimationTree graph,
	# replacing the incompatible-rig Nathan LOD. Far LOD stays the
	# 2-draw capsule+head. Dressers (gang/mission/story) poll
	# skel_root and dress once, as before.
	if npc.body_kind == "officer":
		return # visual owned by PoliceUnitFactory.dress_officer
	if use_skel:
		if npc.skel_root == null:
			var built: Dictionary = _Bodies.build(
				npc.body_kind if npc.body_kind != "" else "mission", npc)
			if not built.is_empty():
				var inst: Node3D = built["node"]
				inst.name = "SkeletalLOD0"
				npc.add_child(inst)
				npc.skel_root = inst
				npc.anim_player = built["anim_player"]
				npc.anim_graph = built["graph"]
				npc.skeleton = built["skeleton"]
				if npc.faction == NpcFaction.POLICE:
					_Bodies.dress_officer(built, npc.body_variant)
				elif npc.is_ejected_driver:
					var outfit: Dictionary = _DriverBuilder.outfit_for_variant(npc.body_variant)
					_Bodies.dress(inst, outfit["top"], outfit["bottom"], outfit["skin"], outfit["hair"])
				else:
					_naturalize_body(npc) # PROF15 WS-D natural colours
		if npc.skel_root:
			npc.skel_root.visible = true
		if npc.visual_mesh: npc.visual_mesh.visible = false
		if npc.head_mesh: npc.head_mesh.visible = false
		if npc.anim_graph:
			npc.anim_graph.set_active(true)
			var spd := 0.0
			if npc.talk_facing:
				# WS-C talk gesture + WS-D gesture variety by variant.
				npc.anim_graph.set_locomotion(Vector2.ZERO)
				npc.anim_graph.set_action_loop(
						["wsb/Idle_Talking_Loop", "wsd/Gesture_Yes",
						"wsd/Gesture_No"][absi(npc.body_variant) % 3], 0.9)
				npc.cur_anim = "Talk"
				spd = -1.0
			elif npc.ai_state == NpcState.ATTACK or npc.ai_state == NpcState.FLEE:
				spd = npc.speed * _move_mul(npc) # PROF15 WS-D
			elif npc.speed > 0.1 and npc.patrol_wait <= 0.0:
				spd = npc.speed * 0.65 * _move_mul(npc) # PROF15 WS-D
			# CARFIX WS-C: patrol pause = feet planted (idle loop
			# below), not walk-cycle marching on the spot.
			if spd >= 0.0:
				npc.anim_graph.set_locomotion(Vector2(0.0, spd))
			if spd >= 0.0 and spd < 0.1:
				# PROF17 WS-D idle repertoire: prof16 idle was ONE
				# clip per variant at one rate forever (wsD17
				# before: hand travel 0.004-0.150 m in 3 s =
				# statues at distance). Each person cycles a
				# seeded repertoire of EXISTING licensed clips
				# (wsb/wsd) every 3.5-7 s at a personal rate;
				# police keep a duty subset (no phone/wave). No
				# new download: Quaternius UAL needs retargeting
				# to Ara/RB rigs, licence ambiguous (QAL/CC0).
				var idle_clips := ["wsd/Idle_FoldArms_Loop",
					"wsd/Idle_Neutral_Loop", "wsd/Idle_Rail_Loop",
					"wsb/Idle_Talking_Loop",
					"wsd/Idle_TalkingPhone_Loop",
					"wsd/Idle_Rail_Call", "wsd/Gesture_Yes",
					"wsd/Wave_Mocap"]
				if npc.faction == NpcFaction.POLICE:
					idle_clips = ["wsd/Idle_Neutral_Loop",
						"wsd/Idle_FoldArms_Loop",
						"wsd/Idle_Rail_Loop",
						"wsb/Idle_Talking_Loop"]
				var now_ms := Time.get_ticks_msec()
				if npc.idle_idx < 0:
					npc.idle_idx = absi(npc.body_variant * 3
						+ npc.faction) % idle_clips.size()
					npc.idle_next_msec = now_ms + 2500 \
						+ int(npc.get_instance_id() % 4000)
				elif now_ms >= npc.idle_next_msec:
					npc.idle_idx = (npc.idle_idx + 1
						+ int(npc.get_instance_id() % 3)) \
						% idle_clips.size()
					npc.idle_next_msec = now_ms + 3500 \
						+ int(npc.get_instance_id() % 3500)
				var idle_rate := 0.82 + 0.05 * float(
					absi(npc.body_variant + npc.faction * 2) % 5)
				npc.anim_graph.set_action_loop(
					idle_clips[npc.idle_idx % idle_clips.size()],
					0.9, idle_rate)
				npc.cur_anim = "Idle"
			elif spd >= 0.0:
				npc.anim_graph.set_action_loop("", 0.0)
				npc.cur_anim = "Run" if spd > 3.0 else "Walk"
			# READY-ANIM: skeletal NPCs play the ready clip pure;
			# no code root roll/bob/sway layered on top (Ashraf:
			# download ready movements, do not fix by code).
			if npc.skel_root != null:
				npc.skel_root.rotation_degrees.z = 0.0
				npc.skel_root.position.y = 0.0
	else:
		if npc.skel_root:
			npc.skel_root.visible = false
		if npc.anim_graph:
			npc.anim_graph.set_active(false)
		# PROFESSIONAL2 WS-A: no limbless capsule people at readable
		# range. Without a rigged slot, hide within 60 m (the slot
		# budget makes this rare); 60-80 m keeps the far capsule as
		# a small world-life figure beyond combat readability.
		var show_capsule := _hero == null or not is_instance_valid(_hero) \
			or npc.global_position.distance_squared_to(
				_hero.global_position) > 3600.0
		if npc.visual_mesh: npc.visual_mesh.visible = show_capsule
		if npc.head_mesh: npc.head_mesh.visible = show_capsule
		# PROF18 WS-D: the 60-80 m capsule was a rigid figure
		# sliding with zero bob/sway (wsD18 before: head travel
		# 0.000 m, roll range 0.00 deg over 3 s while patrolling)
		# -- the distant-stiffness read. Same personal
		# weight-shift as the skeletal root, sized for a
		# limbless far figure: step bob + roll while moving,
		# slow weight shift while standing, head counter-offset.
		# KO/flinch own these transforms while active (this
		# branch is not reached during knockdown; flinch guard).
		if show_capsule and npc.flinch_t <= 0.0 \
				and npc.ai_state != NpcState.KNOCKDOWN:
			var ph2 := float(npc.get_instance_id() % 628) * 0.01
			var tt2 := float(Time.get_ticks_msec()) * 0.001
			var moving := npc.speed > 0.1 and npc.patrol_wait <= 0.0
			if moving:
				var step_f2 := 4.4 + npc.speed * 0.55 \
					+ float(absi(npc.body_variant) % 3) * 0.3
				var sw := sin(tt2 * step_f2 + ph2)
				if npc.visual_mesh:
					npc.visual_mesh.rotation_degrees.z = sw * 2.6
					npc.visual_mesh.position.y = 0.85 \
						+ absf(cos(tt2 * step_f2 + ph2)) * 0.030
				if npc.head_mesh:
					npc.head_mesh.position = Vector3(sw * 0.035,
						1.72 + absf(cos(tt2 * step_f2 + ph2)) * 0.036,
						0.0)
			else:
				var sw2 := sin(tt2 * (0.5 + float(absi(
					npc.body_variant + npc.faction) % 4) * 0.08) + ph2)
				if npc.visual_mesh:
					npc.visual_mesh.rotation_degrees.z = sw2 * 1.3
					npc.visual_mesh.position.y = 0.85
				if npc.head_mesh:
					npc.head_mesh.position = Vector3(sw2 * 0.025,
						1.72, 0.0)

func _measure_local_aabb(root: Node3D) -> AABB:
	var out := AABB()
	var has := false
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D and (cur as MeshInstance3D).mesh != null:
			var mi := cur as MeshInstance3D
			var a := mi.mesh.get_aabb()
			if not has:
				out = a; has = true
			else:
				out = out.merge(a)
		for ch in cur.get_children():
			stack.append(ch)
	return out if has else AABB(Vector3(-0.3, 0, -0.3), Vector3(0.6, 1.8, 0.6))

func _find_anim_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n as AnimationPlayer
	for c in n.get_children():
		var found := _find_anim_player(c)
		if found != null:
			return found
	return null

func _alert_nearby_allies(faction: int, center: Vector3) -> void:
	if faction == NpcFaction.CIVILIAN:
		return
	for n in _npcs:
		if is_instance_valid(n) and n.faction == faction and n.ai_state == NpcState.PATROL:
			if n.global_position.distance_squared_to(center) < 625.0:
				n.ai_state = NpcState.ATTACK

func _process(delta: float) -> void:
	# PROFESSIONAL WS-A: health hard-capped at 100, logic + display
	# (level perk used to raise max to 115; saved profiles may
	# still carry hp/max above 100 — normalise here, centrally).
	if player_max_hp > 100.0:
		player_max_hp = 100.0
	if player_hp > 100.0:
		player_hp = 100.0
	if is_jailed:
		jail_timer -= delta
		if jail_timer <= 0.0:
			_release_from_jail()
		return

	if _fire_cd > 0.0:
		_fire_cd -= delta
	if _dodge_cd > 0.0:
		_dodge_cd -= delta
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _muzzle_flash:
			_muzzle_flash.light_energy = 3.0 * clampf(_flash_timer / 0.08, 0.0, 1.0)
			if _flash_timer <= 0.0:
				_muzzle_flash.visible = false
	if _reloading:
		if not _reload_notified:
			# Director-armed reload (sets _reloading directly).
			_notify_rig_reload(maxf(_reload_timer, 0.2))
		_reload_timer -= delta
		if _reload_timer <= 0.0:
			_reloading = false
			_reload_notified = false
			var w := weapons[current_weapon]
			var need := int(w["mag_size"]) - int(w["mag"])
			var take := mini(need, int(w["reserve"]))
			w["mag"] = int(w["mag"]) + take
			w["reserve"] = int(w["reserve"]) - take

	_is_blocking = Input.is_key_pressed(KEY_K)
	_update_npcs(delta)
	_update_wanted_and_arrest(delta)

## CARFIX WS-C: push a point off the carriageway onto the sidewalk.
## Road centre-lines sit at 50 + 100k on both axes; officers
## searching/patrolling around a last-seen point in the road used
## to stand/wander mid-traffic. 11 m from centre clears the lanes.
func _sidewalk_snap(pos: Vector3) -> Vector3:
	var cx := roundf((pos.x - 50.0) / 100.0) * 100.0 + 50.0
	var cz := roundf((pos.z - 50.0) / 100.0) * 100.0 + 50.0
	var dx := pos.x - cx
	var dz := pos.z - cz
	if absf(dx) < 9.0 and absf(dx) <= absf(dz):
		pos.x = cx + (11.0 if dx >= 0.0 else -11.0)
	elif absf(dz) < 9.0:
		pos.z = cz + (11.0 if dz >= 0.0 else -11.0)
	return pos

## CARFIX WS-C: turn toward travel direction (patrol/flee NPCs
## used to slide sideways/backwards facing wherever they spawned).
func _face_toward(npc: FactionNPC, dir: Vector3, delta: float,
		rate: float = 5.0) -> void:
	var d := dir
	d.y = 0.0
	if d.length_squared() < 0.0004:
		return
	npc.rotation.y = lerp_angle(npc.rotation.y,
		atan2(-d.x, -d.z), clampf(rate * delta, 0.0, 1.0))

# PROF12 WS-D: KO readability + grounding. Round11 integration:
# no flip/stand-up (good) but body a small dark prone shape at
# scenario range (f140/f150/f157), lowest bone -0.104 m rel NPC
# root unproven close. Measured before (own capture): final
# extent 1.177x1.972 m, centroid 0.264 m, min bone RightFoot
# -0.104 m rel root, head 0.048 m, foot-sep 0.744 m. NPC roots
# spawn at y=0.25 while the avenue ground raycasts near y=0, so
# the prone body also floated ~0.14 m with no contact shadow —
# at range it read as a dark smudge, not a grounded body.
# Fixes (KO path only): wider asymmetric sprawl, 30 deg diagonal
# yaw (long silhouette across the view, not foreshortened),
# root grounded by a one-time ground raycast so the lowest
# bone rests just above the actual surface (no sink, no float),
# and a soft elliptical contact shadow under the prone body
# that fades in with the fall and out on get-up. No flip, no
# stand-up: timers/pose-hold untouched.
# PROF11 WS-B: KO prone readability. PROF10 unfold measured
# (own capture): end max bone height 0.534 m, centroid 0.325 m,
# extent 1.198x1.790 m, hand-sep 0.935 m, foot-sep 0.413 m —
# still a small heap at range, not a readable prone body.
# Causes: unfold weights stopped short (arms 0.72/forearms
# 0.65), tip axis followed the diagonal hit direction (roll
# 20 deg lifted one side), tip 87 deg, limbs tucked parallel.
# Now: near-full unfold + asymmetric sprawl offsets (one arm
# overhead, one trailing, legs separated, one knee bent, head
# turned), tip 90 deg biased fore-aft, root lower. No flip,
# no stand-up: pose held until the existing get-up timer.
# PROF10 WS-B: KO prone unfold. PROF9 froze Death01 at its kneeling
# crumple and tipped the frozen heap 76 deg: measured end pose
# max bone height 0.509 m, centroid 0.283 m, sunk to -0.100 m —
# a kneeling heap, not flat prone. Now, while the root tips to
# 87 deg, the frozen pose is slerped toward the rig rest pose
# (straight spine/legs, arms sprawled) so the body unfolds flat
# as it lands and stays down. Arms/feet stop short of rest
# (sprawl / plantarflex, not a T-pose mannequin).
const _KO_UNFOLD := {
	"Hips": 1.0, "Spine": 1.0, "Spine1": 1.0, "Spine2": 1.0,
	"Neck": 0.95, "Head": 0.95,
	"LeftUpLeg": 1.0, "LeftLeg": 1.0, "LeftFoot": 0.8,
	"RightUpLeg": 1.0, "RightLeg": 1.0, "RightFoot": 0.8,
	"LeftShoulder": 0.95, "LeftArm": 0.95, "LeftForeArm": 0.9,
	"RightShoulder": 0.95, "RightArm": 0.95, "RightForeArm": 0.9,
}
# PROF11 sprawl: euler offsets (rad) layered on the unfolded
# rest pose, scaled by the same unfold k (reverses on get-up).
# Signs follow this rig family: arm +X swings forward (overhead
# once prone), LeftArm +Z / RightArm -Z abducts, knee fold -X,
# thigh abduction Left +Z / Right -Z.
# PROF13 WS-D: wider sprawl + stronger contact shadow so the prone
# body reads as a person at scenario range (prof12 integration:
# small dark shape by the cones f140/f150/f157). Measured before
# (own capture): extent 1.564x1.871 m, hand-sep 1.020, foot-sep
# 0.936, lowest bone -0.004 m world (grounded), head 0.171 m.
# Grounding/timers untouched: no sink, no flip, no stand-up.
const _KO_SPRAWL := {
	"Spine1": Vector3(0.0, 0.10, 0.0),
	"Spine2": Vector3(0.0, 0.12, 0.0),
	"Neck": Vector3(0.0, 0.22, 0.0),
	"Head": Vector3(0.10, 0.80, 0.0), # PROF14 head turned more, reads at range
	"LeftArm": Vector3(1.15, 0.0, 1.24), # PROF23 wider sprawl, silhouette not scale
	"LeftForeArm": Vector3(0.30, 0.0, 0.30), # PROF14 forearm flatter on ground
	"RightArm": Vector3(-0.85, 0.0, -1.24), # PROF23
	"RightForeArm": Vector3(0.40, 0.0, -0.30), # PROF14 forearm flatter
	"LeftUpLeg": Vector3(0.08, 0.0, 0.66), # PROF23 legs separated more
	"LeftLeg": Vector3(-0.62, 0.0, 0.0), # PROF14 bent knee reads at range
	"RightUpLeg": Vector3(-0.05, 0.0, -0.68), # PROF23
	"RightLeg": Vector3(-0.10, 0.0, 0.0), # PROF14 straight leg scissor vs bent knee
	"LeftFoot": Vector3(-0.16, 0.0, 0.0),
	"RightFoot": Vector3(-0.20, 0.0, 0.0),
}

func _ko_capture_pose(npc: FactionNPC) -> void:
	if npc.skeleton == null or not is_instance_valid(npc.skeleton):
		return
	var pose := {}
	for bone_name in _KO_UNFOLD:
		var idx := npc.skeleton.find_bone(bone_name)
		if idx >= 0:
			pose[bone_name] = npc.skeleton.get_bone_pose_rotation(idx)
	var hips_idx := npc.skeleton.find_bone("Hips")
	if hips_idx >= 0:
		pose["_hips_pos"] = npc.skeleton.get_bone_pose_position(hips_idx)
	npc.set_meta("wsb_ko_pose", pose)

func _ko_unfold(npc: FactionNPC, k: float) -> void:
	if npc.skeleton == null or not is_instance_valid(npc.skeleton) \
			or not npc.has_meta("wsb_ko_pose"):
		return
	var pose: Dictionary = npc.get_meta("wsb_ko_pose")
	for bone_name in _KO_UNFOLD:
		if not pose.has(bone_name):
			continue
		var idx := npc.skeleton.find_bone(bone_name)
		if idx < 0:
			continue
		var rest_q := npc.skeleton.get_bone_rest(idx).basis \
				.get_rotation_quaternion()
		var w := clampf(k * float(_KO_UNFOLD[bone_name]), 0.0, 1.0)
		var q := (pose[bone_name] as Quaternion).slerp(rest_q, w)
		if _KO_SPRAWL.has(bone_name):
			q = q * Quaternion.from_euler(
					(_KO_SPRAWL[bone_name] as Vector3) * k)
		npc.skeleton.set_bone_pose_rotation(idx, q)
	var hips_idx := npc.skeleton.find_bone("Hips")
	if hips_idx >= 0 and pose.has("_hips_pos"):
		var rest_pos := npc.skeleton.get_bone_rest(hips_idx).origin
		npc.skeleton.set_bone_pose_position(hips_idx,
				(pose["_hips_pos"] as Vector3).lerp(rest_pos, k))

## PROF12 WS-D: world Y of the surface under a KO body, raycast
## once per knockdown (cached in meta, cleared on get-up) so the
## prone root can rest ON the ground wherever the NPC fell —
## spawn roots sit at y=0.25, kerbs/slabs differ, and a fixed
## root offset either floated or sank the body.
func _ko_ground_y(npc: FactionNPC) -> float:
	if npc.has_meta("wsd_ko_ground"):
		return float(npc.get_meta("wsd_ko_ground"))
	var gy := npc.global_position.y - 0.25
	var world := npc.get_world_3d()
	if world != null:
		var from := npc.global_position + Vector3(0.0, 0.8, 0.0)
		var q := PhysicsRayQueryParameters3D.create(from,
				from + Vector3(0.0, -2.4, 0.0), 1)
		if _hero is CollisionObject3D:
			q.exclude = [(_hero as CollisionObject3D).get_rid()]
		var hit := world.direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			gy = (hit["position"] as Vector3).y
	npc.set_meta("wsd_ko_ground", gy)
	return gy

## PROF12 WS-D: soft contact shadow under the prone body. At
## scenario range the dark body on dark asphalt had no grounding
## cue and read as a smudge; a flat elliptical shadow (fades
## with the fall, out on get-up) anchors the silhouette.
func _ko_shadow(npc: FactionNPC, k: float, ground_y: float,
		slide: Vector2, yaw_deg: float) -> void:
	var blob := npc.get_node_or_null("KoContactShadow") as MeshInstance3D
	if blob == null:
		blob = MeshInstance3D.new()
		blob.name = "KoContactShadow"
		blob.mesh = _disc_mesh() # PROF18 WS-D shared
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.0, 0.0, 0.0, 0.0)
		blob.material_override = mat
		blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		npc.add_child(blob)
	blob.visible = k > 0.02
	if not blob.visible:
		return
	# PROF19 WS-D: footprint grows with hero distance (near
	# keeps R18 1.90x2.90 -- the enlarged disc read as a
	# cartoon red ellipse in the close shot; chase 28 m gets
	# 2.15x3.30 where the body is actually judged small).
	var df := 1.0
	if _hero != null and is_instance_valid(_hero):
		df = smoothstep(8.0, 26.0, # PROF22 (see _ko_contrast)
			npc.global_position.distance_to(_hero.global_position))
	blob.scale = Vector3(lerpf(1.90, 2.72, df), 1.0,
		lerpf(2.90, 3.96, df)) # PROF24 WS-D far footprint up, near same
	# PROF17 WS-D centre shadow on torso bones like the pool
	# (slide offset left a separate dark disc beside the body).
	var blob_centre := Vector3(slide.x * 0.15, 0.0, slide.y * 0.15)
	if npc.skeleton != null and is_instance_valid(npc.skeleton):
		var bhi := npc.skeleton.find_bone("Hips")
		var bsi := npc.skeleton.find_bone("Spine2")
		if bhi >= 0 and bsi >= 0:
			var bhw: Vector3 = npc.skeleton.global_transform \
				* npc.skeleton.get_bone_global_pose(bhi).origin
			var bsw: Vector3 = npc.skeleton.global_transform \
				* npc.skeleton.get_bone_global_pose(bsi).origin
			blob_centre = npc.to_local((bhw + bsw) * 0.5)
	blob.position = Vector3(blob_centre.x,
			ground_y - npc.global_position.y + 0.015,
			blob_centre.z)
	blob.rotation_degrees.y = yaw_deg
	var m := blob.material_override as StandardMaterial3D
	if m != null:
		m.albedo_color.a = lerpf(0.34, 0.57, df) \
		* clampf(k, 0.0, 1.0) # PROF24 far alpha up, near same

## PROF16 WS-D KO blood pool: at chase distance the prone body
## (2.02x2.13 m measured prof15) is a few dozen dark pixels on
## dark asphalt; the director's KO marker + hit blood burst are
## transient. A dark-red pool spreading under the torso/head
## over ~2 s and staying while he is down is the persistent
## readable cue (and the realistic consequence of the hits).
## Two overlapping flattened ellipses, unshaded alpha, above the
## contact shadow, fades out on get-up (grow factor carries the
## rise). No cartoon splash, no bright red.
func _ko_blood_pool(npc: FactionNPC, grow: float, ground_y: float,
		slide: Vector2, yaw_deg: float) -> void:
	var pool := npc.get_node_or_null("KoBloodPool") as MeshInstance3D
	if pool == null:
		pool = MeshInstance3D.new()
		pool.name = "KoBloodPool"
		pool.mesh = _disc_mesh() # PROF18 WS-D shared
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.36, 0.030, 0.030, 0.0) # PROF17
		pool.material_override = mat
		pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		npc.add_child(pool)
		var pool2 := MeshInstance3D.new()
		pool2.name = "KoBloodPool2"
		pool2.mesh = _disc_mesh() # PROF18 WS-D shared
		var mat2 := StandardMaterial3D.new()
		mat2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat2.albedo_color = Color(0.27, 0.020, 0.020, 0.0) # PROF17
		pool2.material_override = mat2
		pool2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		npc.add_child(pool2)
		# PROF18 WS-D: a third elongated smear trailing off the
		# pool widens the readable footprint at chase distance
		# without a cartoon splash (one extra draw per KO only,
		# shared disc mesh).
		var pool3 := MeshInstance3D.new()
		pool3.name = "KoBloodPool3"
		pool3.mesh = _disc_mesh()
		var mat3 := StandardMaterial3D.new()
		mat3.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat3.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat3.albedo_color = Color(0.30, 0.025, 0.025, 0.0)
		pool3.material_override = mat3
		pool3.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		npc.add_child(pool3)
		# PROF20 WS-D KO edge: a dark rim disc just wider than
		# the pool, alpha only at chase distance (df below), so
		# the prone silhouette has a readable edge at 28 m
		# without a cartoon outline up close (alpha 0 near).
		# One extra draw per KO, shared disc mesh.
		var ring := MeshInstance3D.new()
		ring.name = "KoEdgeRing"
		ring.mesh = _disc_mesh()
		var rmat := StandardMaterial3D.new()
		rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rmat.albedo_color = Color(0.16, 0.020, 0.020, 0.0)
		ring.material_override = rmat
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		npc.add_child(ring)
	var g := clampf(grow, 0.0, 1.0)
	pool.visible = g > 0.02
	var pool2 := npc.get_node_or_null("KoBloodPool2") as MeshInstance3D
	if pool2 != null:
		pool2.visible = pool.visible
	var pool3 := npc.get_node_or_null("KoBloodPool3") as MeshInstance3D
	if pool3 != null:
		pool3.visible = pool.visible
	var ring := npc.get_node_or_null("KoEdgeRing") as MeshInstance3D
	if ring != null:
		ring.visible = pool.visible
	if not pool.visible:
		return
	var spread := 0.45 + 0.55 * g
	# PROF19 WS-D distance-scaled footprint (see _ko_shadow):
	# near R18 1.60x2.60, chase 1.85x3.05.
	var df := 1.0
	if _hero != null and is_instance_valid(_hero):
		df = smoothstep(8.0, 26.0, # PROF22 (see _ko_contrast)
			npc.global_position.distance_to(_hero.global_position))
	pool.scale = Vector3(lerpf(1.60, 2.42, df) * spread, 1.0,
		lerpf(2.60, 3.76, df) * spread) # PROF24 WS-D far up, near same
	# PROF16 v4: centre on the torso bones (slide-direction
	# offsets landed beside the body in the close shot).
	var centre := Vector3(-slide.x * 0.35, 0.0, -slide.y * 0.35)
	if npc.skeleton != null and is_instance_valid(npc.skeleton):
		var hips_i := npc.skeleton.find_bone("Hips")
		var spine_i := npc.skeleton.find_bone("Spine2")
		if hips_i >= 0 and spine_i >= 0:
			var hw: Vector3 = npc.skeleton.global_transform \
				* npc.skeleton.get_bone_global_pose(hips_i).origin
			var sw: Vector3 = npc.skeleton.global_transform \
				* npc.skeleton.get_bone_global_pose(spine_i).origin
			centre = npc.to_local((hw + sw) * 0.5)
	pool.position = Vector3(centre.x,
			ground_y - npc.global_position.y + 0.028, centre.z)
	pool.rotation_degrees.y = yaw_deg
	var m := pool.material_override as StandardMaterial3D
	if m != null:
		# PROF23 WS-D: far pool red deepens slightly so the
		# footprint separates from dark asphalt at 28 m; near
		# colour/alpha exactly PROF19.
		m.albedo_color = Color(lerpf(0.36, 0.50, df), 0.030,
			0.030, lerpf(0.66, 0.76, df) * g) # PROF24 far only
	if pool2 != null:
		pool2.scale = Vector3(lerpf(1.10, 1.30, df) * spread, 1.0,
			lerpf(1.60, 1.90, df) * spread) # PROF19 WS-D
		pool2.position = Vector3(centre.x + 0.22,
				ground_y - npc.global_position.y + 0.034,
				centre.z - 0.18)
		pool2.rotation_degrees.y = yaw_deg + 24.0
		var m2 := pool2.material_override as StandardMaterial3D
		if m2 != null:
			m2.albedo_color.a = lerpf(0.68, 0.72, df) * g # PROF19 WS-D
	if pool3 != null:
		pool3.scale = Vector3(lerpf(0.55, 0.70, df) * spread, 1.0,
			lerpf(2.00, 2.40, df) * spread) # PROF19 WS-D
		pool3.position = Vector3(centre.x - 0.55,
			ground_y - npc.global_position.y + 0.025,
			centre.z + 0.45)
		pool3.rotation_degrees.y = yaw_deg + 52.0
		var m3 := pool3.material_override as StandardMaterial3D
		if m3 != null:
			m3.albedo_color.a = lerpf(0.50, 0.56, df) * g # PROF19 WS-D
	if ring != null:
		ring.scale = Vector3(pool.scale.x * 1.40, 1.0,
			pool.scale.z * 1.40) # PROF24 WS-D wider far edge
		ring.position = Vector3(centre.x,
			ground_y - npc.global_position.y + 0.022, centre.z)
		ring.rotation_degrees.y = yaw_deg
		var rm := ring.material_override as StandardMaterial3D
		if rm != null:
			rm.albedo_color.a = 0.66 * df * g # PROF24 far only, stronger

func _update_npcs(delta: float) -> void:
	if _hero == null:
		return
	var ppos := _hero.global_position
	var cop_near := false
	# P12 hotfix WS1: skeletal LOD slots go to the 4 NEAREST NPCs
	# (the comment always said nearest, but slots were first-4 in
	# list order -- late-spawned mission/story people beside the hero
	# stayed capsule men while distant gang members held real bodies;
	# Ashraf's "why are people like this"). Same cap/budget.
	# PROFESSIONAL2 WS-A root cause of capsule people in the combat
	# frame: only 4 slots within 38 m, and priority mission NPCs
	# (two standing 15-28 m away, behind the hero) took half of
	# them, leaving the gang enemy in the lane at 25-38 m a purple/
	# brown limbless capsule. Fix: tier-scaled slot budget
	# (High 12 / Med 9 / Low 7) out to 55 m, combat-relevant
	# people (attacking/fleeing/damaged/knocked down) ahead of
	# far priority givers, priority only absolute within 20 m
	# (talk range). Non-rigged figures within 60 m are hidden
	# rather than shown as capsules (see _ensure_npc_skeletal_lod);
	# the far capsule remains only as a 60-80 m world-life dot.
	if _settings_ref == null or not is_instance_valid(_settings_ref):
		_settings_ref = get_tree().get_first_node_in_group("settings")
	var quality := int(_settings_ref.get("current_level")) \
		if _settings_ref != null else 2
	var slot_cap := 16 if quality >= 2 else (13 if quality == 1 else 8) # PHASE7 U20 fewer far capsules (shared bodies)
	var skel_ids := {}
	if true:
		var cand: Array = []
		for n0 in _npcs:
			if is_instance_valid(n0) and n0.body_kind != "officer":
				var dd := n0.global_position.distance_squared_to(ppos)
				if dd <= 3844.0: # PHASE3 U20 62 m: combat-readable range
					var tier := 3
					if n0.priority_body and dd <= 400.0:
						tier = 0 # giver at talk range: never capsule
					elif n0.ai_state in [NpcState.ATTACK,
							NpcState.FLEE, NpcState.KNOCKDOWN] \
							or n0.hp < n0.max_hp:
						tier = 1 # people in the fight read first
					elif n0.priority_body:
						tier = 2
					cand.append([tier, dd, n0.get_instance_id()])
		cand.sort_custom(func(a, b):
			return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
		for i in range(mini(slot_cap, cand.size())):
			skel_ids[cand[i][2]] = true
	for npc in _npcs:
		if not is_instance_valid(npc):
			continue
		if npc.attack_cd > 0.0:
			npc.attack_cd -= delta
		if npc.flinch_t > 0.0:
			# SHOOTFIX WS-C: flinch held longer and thrown harder —
			# 17 deg for 0.22 s was invisible on a small figure at
			# 15 m. Now ~26 deg over ~0.42 s with a weight dip and
			# a stagger step for attackers too (they used to absorb
			# rounds without giving ground).
			npc.flinch_t = maxf(0.0, npc.flinch_t - delta * 2.4)
			if npc.ai_state != NpcState.KNOCKDOWN:
				# WS-C directional flinch: tilt away along the blow
				# (front hit leans back, side hit rolls), plus a
				# decaying stagger step in the blow direction.
				var local_hit: Vector3 = npc.global_transform.basis.inverse() * npc.hit_dir
				var env := npc.flinch_t * npc.flinch_t
				var tilt_x := -26.0 * env * clampf(local_hit.z, -1.0, 1.0)
				var tilt_z := 21.0 * env * clampf(local_hit.x, -1.0, 1.0)
				if npc.visual_mesh:
					npc.visual_mesh.rotation_degrees.x = tilt_x
					npc.visual_mesh.rotation_degrees.z = tilt_z
				if npc.skel_root:
					npc.skel_root.rotation_degrees.x = tilt_x
					npc.skel_root.rotation_degrees.z = tilt_z
					npc.skel_root.position.y = -0.07 * env
				npc.global_position += npc.hit_dir * env * 0.85 * delta
				if npc.flinch_t <= 0.0:
					if npc.visual_mesh:
						npc.visual_mesh.rotation_degrees.x = 0.0
						npc.visual_mesh.rotation_degrees.z = 0.0
					if npc.skel_root:
						npc.skel_root.rotation_degrees.x = 0.0
						npc.skel_root.rotation_degrees.z = 0.0
						npc.skel_root.position.y = 0.0
		if npc.ai_state == NpcState.KNOCKDOWN:
			# PROFESSIONAL2 WS-A: a knocked-down person in slot range
			# gets the real body even if the killing blow landed while
			# unrigged (was: flat capsule corpse in the combat frame).
			if skel_ids.has(npc.get_instance_id()) \
					and (npc.skel_root == null \
					or not npc.skel_root.visible):
				_ensure_npc_skeletal_lod(npc, true)
				if npc.anim_graph:
					npc.anim_graph.set_locomotion(Vector2.ZERO)
					# PROF8 WS-C: body rigged after the KO blow
					# never got the fall clip (standing corpse).
					npc.anim_graph.set_action_loop("", 0.0)
					npc.anim_graph.oneshot_full("wsb/Death01", 0.95) # PROF9 WS-C crumple only; frozen at kneel, tip procedural
			npc.state_timer -= delta
			if npc.fall_t >= 0.0:
				npc.fall_t += delta
			# WS-C fall settle + get-up recovery. Fall: directional
			# root tilt easing in with a small ground bounce. Get-up
			# (last 1.15 s): Push_Loop arms + root rises back to
			# standing instead of snapping upright at timer end.
			var getup_k := clampf(1.0 - npc.state_timer / 1.15, 0.0, 1.0) \
				if npc.state_timer < 1.15 else 0.0
			var rise := getup_k * getup_k * (3.0 - 2.0 * getup_k)
			if npc.skel_root != null and is_instance_valid(npc.skel_root) \
					and npc.skel_root.visible:
				var local_hit2: Vector3 = npc.global_transform.basis.inverse() * npc.hit_dir
				# PROF8 WS-C: damped settle, not a throw. The clip
				# does the falling; root tilt only leans the body
				# a few degrees along the blow over 0.9 s with a
				# smoothstep (was 16/13 deg k^2 in 0.55 s + a
				# ground-bounce dip, which read as a cartoon flip).
				# No negative y: the body never sinks/bounces.
				# PROF9 WS-C: Death01 itself flips legs-up mid-clip
				# (prof8 ko t0.6). Play only its kneeling crumple
				# (frozen at fall_t 0.50 below), then tip the frozen
				# crumpled body to prone along the blow direction:
				# gravity-accelerating ease, small damped settle,
				# no airborne bend/flip, ends prone and stays prone.
				var fk := clampf((npc.fall_t - 0.50) / 0.75, 0.0, 1.0) \
					if npc.fall_t >= 0.0 else 1.0
				var fall_ease := pow(fk, 1.7)
				var settle_k := clampf((npc.fall_t - 1.25) / 0.5, 0.0, 1.0) \
					if npc.fall_t >= 0.0 else 0.0
				var settle := sin(settle_k * PI) * (1.0 - settle_k) * 1.5 # PROF10 flatter settle
				var tip := (90.0 * fall_ease + settle) * (1.0 - rise) # PROF11 fully prone
				# PROF11: bias tip fore-aft — a diagonal hit
				# rolled the body 20 deg onto one side (heap).
				var lh := Vector2(local_hit2.x * 0.45, local_hit2.z)
				if lh.length_squared() < 0.01:
					lh = Vector2(0.0, 1.0)
				lh = lh.normalized()
				# PROF14 wsD: side-lying bias. Flat prone read as a
				# thin dark smudge at scenario range (prof13 f140-157);
				# rolling 24 deg around the body long axis stacks
				# torso/shoulder thickness into the silhouette like a
				# real knocked-out person, no cartoon exaggeration.
				# Basis compose (euler YXZ cannot roll the long axis):
				# yaw * tip-x * roll-y(long axis) * tip-z.
				var ko_yaw := 40.0 * fall_ease * (1.0 - rise) \
						* (1.0 if lh.x >= 0.0 else -1.0)
				# PROF15 WS-D: roll 24 -> 30 deg, thicker silhouette.
				var ko_roll := 38.0 * fall_ease * (1.0 - rise) \
						* (1.0 if lh.x >= 0.0 else -1.0)
				npc.skel_root.basis = Basis(Vector3.UP, deg_to_rad(ko_yaw)) \
						* Basis(Vector3.RIGHT, deg_to_rad(tip * lh.y)) \
						* Basis(Vector3.UP, deg_to_rad(ko_roll)) \
						* Basis(Vector3(0.0, 0.0, 1.0), deg_to_rad(-tip * lh.x))
				# PROF10: root rides higher (heap sank to
				# -0.100 m) and slides a touch along the blow
				# as the body lands flat.
				# PROF12: rest the prone body on the raycast
				# ground (lowest bone ~2 cm above surface),
				# not at a fixed offset from a y=0.25 root.
				var ko_ground := _ko_ground_y(npc)
				# PROF13 wider sprawl dug RightFoot 4.9 cm under
				# the surface at the old +0.115 rest offset; raise
				# the prone rest so the lowest bone sits on the
				# ground again (shadow keeps the contact read).
				var grounded_root := clampf(ko_ground
					- npc.global_position.y + 0.30, -0.35, 0.18) # PROF17 roll-38 clearance (foot was -0.325)
				npc.skel_root.position.y = grounded_root * fall_ease \
					* (1.0 - rise) - sin(rise * PI) * 0.10
				npc.skel_root.position.x = lh.x * 0.15 * fall_ease * (1.0 - rise)
				npc.skel_root.position.z = lh.y * 0.15 * fall_ease * (1.0 - rise)
				# PROF14: diagonal yaw folded into the basis above.
				_ko_shadow(npc, fall_ease * (1.0 - rise), ko_ground,
					lh, ko_yaw)
				_ko_contrast(npc, fall_ease * (1.0 - rise)) # PROF15
				# PROF16 WS-D blood pool spreads after landing.
				var pool_grow := clampf((npc.fall_t - 0.9) / 2.2,
						0.0, 1.0) * (1.0 - rise) \
					if npc.fall_t >= 0.0 else 0.0
				_ko_blood_pool(npc, pool_grow, ko_ground, lh, ko_yaw)
				# PROF8 WS-C: hold the prone end pose. The
				# oneshot ends ~1.8 s in and locomotion idle
				# stood the KO body back up (capture ko_06+)
				# long before the get-up timer. Freeze the
				# graph on the settled pose; unfreeze for
				# the get-up clip below.
				# PROF8 resume: freeze at 0.95s (clip ends ~1.1s at 1.30x,
				# wsC capture stood corpse back up at t1.2 with 1.65 freeze).
				if npc.anim_graph and getup_k <= 0.0 \
						and npc.fall_t >= 0.50 \
						and not npc.has_meta("wsc_ko_held"):
					npc.set_meta("wsc_ko_held", true)
					_ko_capture_pose(npc) # PROF10 frozen kneel = unfold start
					npc.anim_graph.set_active(false)
				# PROF10: unfold kneel -> flat prone through the
				# tip; reverses with the get-up rise.
				if npc.has_meta("wsc_ko_held"):
					var unfold_k := smoothstep(0.55, 1.35, npc.fall_t) \
							* (1.0 - rise) if npc.fall_t >= 0.0 else 0.0
					_ko_unfold(npc, unfold_k)
				if getup_k > 0.0 and not npc.getup_fired:
					npc.getup_fired = true
					_ko_contrast(npc, 0.0) # PROF15 restore materials
					if npc.has_meta("wsc_ko_held"):
						npc.remove_meta("wsc_ko_held")
					if npc.has_meta("wsb_ko_pose"):
						npc.remove_meta("wsb_ko_pose")
					if npc.has_meta("wsd_ko_ground"):
						npc.remove_meta("wsd_ko_ground")
					if npc.anim_graph:
						npc.anim_graph.set_active(true)
						npc.anim_graph.set_action_loop("wsd/GetUp_FromGround", 0.95, 1.35, 6.0) # WS-D
			elif npc.visual_mesh and getup_k > 0.0:
				# Capsule LOD get-up: rise from flat, head follows.
				npc.visual_mesh.rotation_degrees.x = lerpf(85.0, 0.0, rise)
				npc.visual_mesh.position.y = lerpf(0.28, 0.85, rise)
				if npc.head_mesh:
					npc.head_mesh.position = Vector3(0.0,
						lerpf(0.30, 1.72, rise), lerpf(-0.85, 0.0, rise))
			if npc.state_timer <= 0.0:
				# SLICE C: civilians wake hurt and run; gang/police
				# recover to patrol as before.
				if npc.faction == NpcFaction.CIVILIAN:
					npc.hp = npc.max_hp * 0.5
					npc.ai_state = NpcState.FLEE
					npc.speed = 4.4
				else:
					npc.hp = npc.max_hp
					npc.ai_state = NpcState.PATROL
				npc.state_timer = 0.0
				npc.fall_t = -1.0
				_ko_contrast(npc, 0.0) # PROF15 restore materials
				if npc.visual_mesh:
					npc.visual_mesh.rotation_degrees.x = 0.0
					npc.visual_mesh.rotation_degrees.z = 0.0
					npc.visual_mesh.position.y = 0.85
				if npc.head_mesh:
					npc.head_mesh.position = Vector3(0.0, 1.72, 0.0)
				if npc.skel_root:
					npc.skel_root.rotation_degrees.x = 0.0
					npc.skel_root.rotation_degrees.y = 0.0 # PROF11 yaw
					npc.skel_root.rotation_degrees.z = 0.0
					npc.skel_root.position = Vector3.ZERO # PROF10 incl. landing slide
				if npc.has_meta("wsc_ko_held"):
					npc.remove_meta("wsc_ko_held")
				if npc.has_meta("wsb_ko_pose"):
					npc.remove_meta("wsb_ko_pose")
				if npc.has_meta("wsd_ko_ground"):
					npc.remove_meta("wsd_ko_ground")
				if npc.anim_graph:
					npc.anim_graph.set_active(true) # PROF8 WS-C unfreeze
					npc.anim_graph.set_action_loop("", 0.0)
			continue

		var d2 := npc.global_position.distance_squared_to(ppos)
		# CARFIX WS-C: police never freeze mid-road at the 80 m
		# pause ring (a deployed officer the player drove away from
		# stood pointing in traffic). Officers stay live to 160 m;
		# everyone else keeps the 80 m mobile pause.
		var pause_d2 := 25600.0 if npc.faction == NpcFaction.POLICE \
			else 6400.0
		if d2 > pause_d2:
			continue

		# Distance-scaled skeletal LOD (4 slots within 38m, giver priority)
		_ensure_npc_skeletal_lod(npc,
			skel_ids.has(npc.get_instance_id()) or npc.is_ejected_driver)
		# natural2 WS-E: pulled-out driver STEP-BACK stumble before
		# flee/fight. Was: frozen in place, constant 10-degree root
		# roll, Hit_React oneshot + InteractionAnim sin flail. Now he
		# actually steps back from the car (quick first step, smaller
		# catch step, settle), backpedal locomotion matching ground
		# speed, eyes on the hero, low balance arms (InteractionAnim),
		# then recovers clean into flee/fight.
		if npc.stumble_t > 0.0:
			npc.stumble_t = maxf(npc.stumble_t - delta, 0.0)
			var total := maxf(npc.stumble_total, 0.01)
			var k := clampf(1.0 - npc.stumble_t / total, 0.0, 1.0)
			# Two-step profile, analytic in k (frame-delta proof: a
			# long frame cannot eat the step): quick first step back
			# (62% of the distance by k=0.45), smaller catch step,
			# planted settle. Position is set from the drag point.
			var s1 := smoothstep(0.0, 0.45, k)
			var s2 := smoothstep(0.40, 0.92, k)
			npc.stumble_dist = npc.stumble_target_dist * (0.62 * s1 + 0.38 * s2)
			if npc.stumble_dir.length_squared() > 0.01:
				var np: Vector3 = npc.stumble_from \
					+ npc.stumble_dir * npc.stumble_dist
				np.y = npc.stumble_from.y
				npc.global_position = np
			# Ground speed for the backpedal clip (derivative of the
			# profile), capped so the clip stays a walk-back, not a
			# run-back with pumping arms.
			var u1 := clampf(k / 0.45, 0.0, 1.0)
			var u2 := clampf((k - 0.40) / 0.52, 0.0, 1.0)
			var step_speed := npc.stumble_target_dist / total * (
				0.62 * 6.0 * u1 * (1.0 - u1) / 0.45
				+ 0.38 * 6.0 * u2 * (1.0 - u2) / 0.52)
			step_speed = minf(step_speed, 0.65)
			# Keep facing the hero/car while backpedaling.
			_face_toward(npc, ppos - npc.global_position, delta, 3.0)
			if npc.anim_graph:
				npc.anim_graph.set_action_loop("", 0.0)
				npc.anim_graph.set_locomotion(Vector2(0.0, -step_speed))
				# Slice B: ready Mixamo stumble clip owns the body
				# (fall back, catch himself), fired once. The old
				# code arm offsets in InteractionAnim are deleted.
				if not npc.has_meta("sb_stumble_clip"):
					npc.set_meta("sb_stumble_clip", true)
					npc.anim_graph.oneshot_full("mix/StumbleBackwards", 1.15)
			# Weight: sink + slight lean/roll that recovers to zero
			# (envelope, no oscillation).
			var env := smoothstep(0.0, 0.22, k) * (1.0 - smoothstep(0.68, 1.0, k))
			if npc.skel_root:
				npc.skel_root.rotation_degrees.x = -6.0 * env
				npc.skel_root.rotation_degrees.z = 4.0 * env
				npc.skel_root.position.y = -0.05 * env
			if npc.stumble_t <= 0.0 and npc.skel_root:
				npc.skel_root.rotation_degrees.x = 0.0
				npc.skel_root.rotation_degrees.z = 0.0
				npc.skel_root.position.y = 0.0
			continue
		elif npc.is_ejected_driver and npc.skel_root \
				and (npc.skel_root.rotation_degrees.x != 0.0 \
				or npc.skel_root.rotation_degrees.z != 0.0 \
				or npc.skel_root.position.y != 0.0):
			npc.skel_root.rotation_degrees.x = 0.0
			npc.skel_root.rotation_degrees.z = 0.0
			npc.skel_root.position.y = 0.0

		if npc.ai_state == NpcState.PATROL and npc.has_meta("roadblock_post") \
				and npc.global_position.distance_to(ppos) < 26.0:
			npc.ai_state = NpcState.ATTACK # PHASE7 U28 engage
			npc.patrol_wait = 0.0
		if npc.ai_state == NpcState.PATROL:
			# WS-C talk/trade gesture: a patrolling civilian/officer
			# near the hero stops, turns to face him and talks with
			# his hands (Idle_Talking_Loop) instead of walking through
			# the conversation. Gang aggro below still takes over.
			# CARFIX WS-C: talk stop times out (4 s) and cools down —
			# an officer the hero stands next to must not freeze
			# facing him forever; he resumes his patrol.
			npc.talk_t = maxf(0.0, npc.talk_t - delta) \
				if not npc.talk_facing else npc.talk_t + delta
			if npc.faction in [NpcFaction.CIVILIAN, NpcFaction.POLICE] \
					and d2 < 12.25 and npc.skel_root != null \
					and npc.skel_root.visible \
					and (npc.talk_t < 4.0 if npc.talk_facing \
						else npc.talk_t <= 0.0):
				var to_h2 := ppos - npc.global_position
				to_h2.y = 0.0
				if to_h2.length_squared() > 0.04:
					npc.rotation.y = lerp_angle(npc.rotation.y,
						atan2(-to_h2.x, -to_h2.z), clampf(5.0 * delta, 0.0, 1.0))
				if not npc.talk_facing:
					npc.talk_facing = true
					npc.talk_t = 0.0
					if npc.anim_graph:
						npc.anim_graph.set_locomotion(Vector2.ZERO)
						npc.anim_graph.set_action_loop(
								["wsb/Idle_Talking_Loop", "wsd/Gesture_Yes",
								"wsd/Wave_Mocap"][absi(npc.body_variant) % 3], 0.9)
				continue
			elif npc.talk_facing:
				npc.talk_facing = false
				npc.talk_t = 6.0 # cooldown before the next talk stop
				if npc.anim_graph:
					npc.anim_graph.set_action_loop("", 0.0)
			# Gang territory aggro check
			if not gang_aggro_external and npc.faction in [NpcFaction.GANG_EASTSIDE, NpcFaction.GANG_HARBOR, NpcFaction.GANG_FINANCIAL] and d2 < 225.0:
				npc.ai_state = NpcState.ATTACK
			elif npc.speed > 0.1:
				# CARFIX WS-C living patrol: walk to the point FACING
				# travel, pause there idling/scanning (OfficerDriver /
				# idle variety plays), then pick the next point.
				# Police points snap to the sidewalk, never mid-road.
				# Standing actors (speed 0, mission givers) untouched.
				if npc.patrol_wait > 0.0:
					npc.patrol_wait -= delta
					# Slow scan while paused: head/body sweeps the
					# street instead of a frozen statue stare.
					# PROF17 WS-D scan tempo/phase per person.
					npc.rotation.y += sin(Time.get_ticks_msec()
						* (0.00045 + 0.00004 * float(npc.get_instance_id() % 5))
						+ float(npc.get_instance_id() % 628) * 0.01) * 0.42 * delta
				else:
					var to_t := npc.patrol_target - npc.global_position
					to_t.y = 0.0
					if to_t.length() < 1.2:
						npc.patrol_wait = _rng.randf_range(1.2, 4.4) # PROF17 wider spread
						var np := npc.home_pos + Vector3(
							_rng.randf_range(-14.0, 14.0), 0.0,
							_rng.randf_range(-14.0, 14.0))
						if npc.faction == NpcFaction.POLICE:
							np = _sidewalk_snap(np)
						npc.patrol_target = np
					else:
						# PROF15 WS-D: individual pace + gentle
						# path weave + varied turn rate, so a
						# patrol group never marches as one stiff
						# unit (anim speed uses the same _move_mul).
						var pdir := to_t.normalized()
						var perp := Vector3(-pdir.z, 0.0, pdir.x)
						# PROF16 WS-D weave amplitude varies per
						# member (was one shared 0.14 sway).
						# PROF17 WS-D weave freq/phase per person.
						var weave := sin(Time.get_ticks_msec()
							* (0.0007 + 0.00006 * float(npc.get_instance_id() % 6))
							+ float(npc.get_instance_id() % 628) * 0.01) \
							* (0.10 + 0.03 * float(absi(npc.body_variant) % 4))
						_face_toward(npc, pdir + perp * weave, delta,
							4.0 + 0.35 * float(absi(npc.body_variant) % 6))
						npc.global_position += (pdir + perp * weave) \
							.normalized() * npc.speed * 0.65 \
							* _move_mul(npc) * delta
		elif npc.ai_state == NpcState.FLEE:
			var away := npc.global_position - ppos
			away.y = 0.0
			if away.length_squared() > 0.01:
				_face_toward(npc, away, delta, 7.0)
				npc.global_position += away.normalized() * npc.speed \
					* _move_mul(npc) * delta # PROF15 WS-D pace
			# Phase 5 WS-A: fleeing ends (was forever — victims ran
			# to the map edge and never came back).
			npc.state_timer += delta
			if npc.state_timer > 8.0 or d2 > 2025.0:
				npc.state_timer = 0.0
				npc.ai_state = NpcState.PATROL
				npc.speed = 2.6
		elif npc.ai_state == NpcState.ATTACK:
			# PHASE7 U28: roadblock officers hold post (ready idle
			# via OfficerDriver) until hero closes within 26 m.
			if npc.has_meta("roadblock_post") \
					and npc.global_position.distance_to(ppos) >= 26.0:
				npc.ai_state = NpcState.PATROL
				npc.patrol_wait = maxf(npc.patrol_wait, 2.0)
				npc.patrol_target = npc.get_meta("roadblock_post")
				continue
			var to_p := ppos - npc.global_position
			to_p.y = 0.0
			var dist := to_p.length()
			if npc.faction == NpcFaction.POLICE and dist <= 2.6:
				cop_near = true
			if external_melee_ai and melee_ai_delegate != null:
				melee_ai_delegate.call("melee_foe_tick", npc, delta)
			elif dist > 1.7:
				# PROF15 WS-D: individual pace + slight approach
				# weave (non-delegate path; melee delegate owns
				# its own spacing when external_melee_ai is set).
				var adir := to_p / maxf(dist, 0.01)
				var aperp := Vector3(-adir.z, 0.0, adir.x)
				var aweave := sin(Time.get_ticks_msec()
					* (0.0010 + 0.00008 * float(npc.get_instance_id() % 6))
					+ float(npc.get_instance_id() % 628) * 0.01) \
					* (0.11 + 0.035 * float(absi(npc.body_variant) % 4)) # PROF17 per-person
				npc.global_position += (adir + aperp * aweave) \
					.normalized() * npc.speed * _move_mul(npc) * delta
			elif npc.attack_cd <= 0.0:
				npc.attack_cd = 1.15
				var dmg := 6.0 if _is_blocking else 14.0
				player_hp = maxf(player_hp - dmg, 0.0)
				if player_hp <= 0.0:
					_handle_player_knockout()

	_avoid_camera_lane(delta, ppos)
	# Phase 5 WS-A: when the Gameplay police system owns the
	# response, its bust meter (caught AND slow, slow unit) is
	# authoritative — this legacy proximity arrest could bust a
	# fast-moving player the police system judged uncatchable.
	if cop_near and wanted_level > 0 and not external_police_response:
		_arrest_progress += delta
		if _arrest_progress >= 1.6:
			arrest_player()
	else:
		_arrest_progress = maxf(_arrest_progress - delta * 0.5, 0.0)

## PROFESSIONAL WS-A camera-lane avoidance: chasing NPCs used to
## run straight through the camera->hero line and fill the lower
## frame with their backs at clip end (walk_shoot_fixed.mp4
## 9.5-10 s). Any upright NPC inside a 1.05 m corridor around the
## camera->hero segment (or within 1.5 m of the camera itself) is
## eased sideways off the line, faster the closer to the camera.
## They still reach and fight the hero — just offset from centre,
## GTA-style — and nobody is teleported or faded.
func _avoid_camera_lane(delta: float, ppos: Vector3) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var a := cam.global_position
	a.y = 0.0
	var b := ppos
	b.y = 0.0
	var ab := b - a
	var len2 := ab.length_squared()
	if len2 < 1.0:
		return
	for npc in _npcs:
		if not is_instance_valid(npc) \
				or npc.ai_state == NpcState.KNOCKDOWN:
			continue
		var p := npc.global_position
		p.y = 0.0
		var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
		if t < 0.08 or t > 0.97:
			continue # behind camera / at the hero: leave them
		var closest := a + ab * t
		var off := p - closest
		var d := off.length()
		var lane_r := 1.05
		if d >= lane_r:
			continue
		var side: Vector3
		if d > 0.05:
			side = off / d
		else:
			# Dead centre: pick a stable side per NPC.
			var perp := Vector3(-ab.z, 0.0, ab.x).normalized()
			side = perp if npc.get_instance_id() % 2 == 0 else -perp
		# Push speed grows toward the camera (foreground backs are
		# the defect) and with corridor depth; capped, no snap.
		var push := (lane_r - d) * lerpf(3.2, 1.2, t)
		npc.global_position += side * minf(push, 2.6) * delta

func _update_wanted_and_arrest(delta: float) -> void:
	if wanted_level <= 0:
		return
	wanted_cooldown -= delta
	if wanted_cooldown <= 0.0:
		wanted_level = 0
		_arrest_progress = 0.0
		for n in _npcs:
			if is_instance_valid(n) and n.faction == NpcFaction.POLICE and n.ai_state == NpcState.ATTACK:
				n.ai_state = NpcState.PATROL
		InteriorMgrScript.show_feedback("Escaped Police Pursuit — Wanted Cleared!")

func arrest_player() -> void:
	if is_jailed:
		return
	is_jailed = true
	arrests_count += 1
	jail_timer = 4.5
	jail_fine = wanted_level * 100
	if _svc_mgr and "_player_cash" in _svc_mgr:
		var paid := mini(int(_svc_mgr._player_cash), jail_fine)
		_svc_mgr._player_cash -= paid
		jail_fine = paid
	if _hero_state and _hero_state.state != 0:
		if _hero_state.state == 2 and _hero_state.has_method("try_exit_car"):
			_hero_state.try_exit_car()
		elif _hero_state.state == 1 and _hero_state.has_method("try_dismount"):
			_hero_state.try_dismount()
	if _hero and "control_enabled" in _hero:
		_hero.control_enabled = false
	InteriorMgrScript.show_feedback("BUSTED! Serving sentence (Fine: %d CR)" % jail_fine)
	player_arrested.emit(jail_fine)

## Program 4 Phase A1: NEVER set hero position directly — route every
## warp through TeleportService so the streamer window is force-built
## around the destination before control returns (the blue-void bug).
func _warp_hero(dest: Vector3) -> void:
	if _hero == null:
		return
	var svc := get_tree().get_first_node_in_group("teleport_service")
	if svc and svc.has_method("teleport_hero"):
		svc.call("teleport_hero", dest)
	else:
		_hero.global_position = dest
		_hero.velocity = Vector3.ZERO

func _release_from_jail() -> void:
	is_jailed = false
	wanted_level = 0
	_wanted_grace_until_msec = Time.get_ticks_msec() + 8000
	_arrest_progress = 0.0
	player_hp = player_max_hp
	if _hero:
		_warp_hero(Vector3(-115.0, 0.5, -145.0))
		if "control_enabled" in _hero:
			_hero.control_enabled = true
	for n in _npcs:
		if is_instance_valid(n) and n.faction == NpcFaction.POLICE:
			n.ai_state = NpcState.PATROL
	InteriorMgrScript.show_feedback("Released from Downtown Precinct! Stay out of trouble.")

func _handle_player_knockout() -> void:
	player_hp = player_max_hp
	wanted_level = 0
	_wanted_grace_until_msec = Time.get_ticks_msec() + 8000
	if _hero:
		_warp_hero(Vector3(-115.0, 0.5, -145.0))
		if "control_enabled" in _hero:
			_hero.control_enabled = true
	InteriorMgrScript.show_feedback("Recovered at Downtown Medical Center!")
	player_knocked_out.emit()

func buy_weapon_or_ammo(wid: int, cost: int) -> bool:
	if wid < 0 or wid >= weapons.size() or _svc_mgr == null:
		return false
	if int(_svc_mgr._player_cash) < cost:
		InteriorMgrScript.show_feedback(_t("Need %d CR", "%d CR") % cost)
		return false
	_svc_mgr._player_cash -= cost
	var w := weapons[wid]
	w["unlocked"] = true
	w["reserve"] = int(w["reserve"]) + int(w["mag_size"]) * 2
	current_weapon = wid
	return true

func get_weapon_hud_text() -> String:
	var w := weapons[current_weapon]
	if current_weapon == WeaponId.FIST:
		return weapon_display_name(current_weapon)
	if _reloading:
		return "%s [%s]" % [weapon_display_name(current_weapon), _t("RELOADING", "")]
	return "%s %d/%d" % [weapon_display_name(current_weapon), int(w["mag"]), int(w["reserve"])]
