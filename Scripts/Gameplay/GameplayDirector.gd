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
## Everything is procedural/shared-material: no new textures, capped
## combatants, lazy spawns — spawn residency impact is < 1 MB.

const WeaponRigScript := preload("res://Scripts/Gameplay/WeaponRig.gd")
const PoliceSystemScript := preload("res://Scripts/Gameplay/PoliceSystem.gd")
const GangSystemScript := preload("res://Scripts/Gameplay/GangSystem.gd")
const MissionSystemScript := preload("res://Scripts/Gameplay/MissionSystem.gd")
const InteriorMgrScript := preload("res://Scripts/CityV2/InteriorManager.gd")

const W_FIST := 0
const W_PISTOL := 1
const W_SMG := 2
const W_SHOTGUN := 3
const W_BAT := 4
const WEAPON_AR := ["قبضة", "مسدس", "رشاش خفيف", "بندقية صيد", "مضرب"]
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

# Telemetry / verification surface
var events: Array[String] = []
var shots_fired: int = 0
var melee_swings: int = 0
var melee_hits: int = 0
var ped_kos: int = 0
var talks: int = 0
var pickups_taken: int = 0
var last_gunshot_msec: int = -100000
var last_gunshot_pos: Vector3 = Vector3.ZERO

var _rng := RandomNumberGenerator.new()
var _skeleton: Skeleton3D = null
var _fire_cd: float = 0.0
var _combo: int = 0
var _combo_window: float = 0.0
var _swing_t: float = 1.0 # 0..1 envelope progress, >=1 idle
var _swing_kind: int = 0 # 0 right punch, 1 left punch, 2 bat, 3 heavy
var _aiming: bool = false
var _lmb_prev: bool = false
var _j_prev: bool = false
var _last_damage_msec: int = -100000
var _crime_cd: Dictionary = {} # key -> msec when next report allowed
var _ped_state: Dictionary = {} # instance id -> Dictionary
var _pickups: Array = []
var _shop_node: Node3D = null
var _objective_text: String = ""
var _hud_t: float = 0.0
var _overlay_t: float = 0.0
var _damage_flash_a: float = 0.0
var _hitmarker_t: float = 0.0
var _controls_hint_t: float = 25.0
var _talk_lines: Array[String] = [
	"أهلاً! المدينة جميلة اليوم، صح؟",
	"سمعت إن في مهام عند العلامات الملونة جنوباً.",
	"خلي بالك من العصابات في الأحياء الجانبية!",
	"محل الأسلحة قريب من هنا، شمالاً على الرصيف.",
	"الشرطة لا ترحم من يطلق النار في الشارع.",
	"أنا رايح الشغل، يومك سعيد!",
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
var _damage_rect: ColorRect = null
var _overlay_lbl: Label = null
var _overlay_sub: Label = null
var _hint_lbl: Label = null

func setup(p_hero: Node3D, p_state: Node, p_crime: Node, p_svc: Node, p_peds: Node, p_traffic: Node, p_audio: Node, hud: Node) -> void:
	hero = p_hero
	hero_state = p_state
	crime = p_crime
	svc = p_svc
	ped_mgr = p_peds
	traffic = p_traffic
	audio_node = p_audio
	_rng.seed = 20261211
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
	rig = WeaponRigScript.new()
	rig.name = "WeaponRig"
	add_child(rig)
	rig.setup(hero)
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
	# Bat appended as index 4 so existing indices / shop menu stay valid.
	if weapons.size() == 4:
		weapons.append({"name": "Bat", "unlocked": false, "mag": 0, "mag_size": 0,
			"reserve": 0, "dmg": 34.0, "rate": 0.55, "range": 2.9})
	for i in range(mini(weapons.size(), WEAPON_AR.size())):
		weapons[i]["name_ar"] = WEAPON_AR[i]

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

func snd_punch(hit: bool) -> void:
	audio_call(["play_punch", "punch", "play_melee", "play_hit"],
		{0: [], 1: [player_pos()], 2: [player_pos(), hit]})

func snd_gunshot(wid: int) -> void:
	var wname: String = ["fist", "pistol", "smg", "shotgun", "bat"][wid]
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
func report_crime(stars: int, reason_ar: String, key: String, cooldown_s: float) -> void:
	var now := Time.get_ticks_msec()
	if int(_crime_cd.get(key, 0)) > now:
		return
	_crime_cd[key] = now + int(cooldown_s * 1000.0)
	crime.call("add_wanted", stars, reason_ar)
	_log("crime %s +%d stars -> %d" % [key, stars, wanted()])

func set_objective(text: String) -> void:
	_objective_text = text
	if _objective_lbl:
		_objective_lbl.text = text
		_objective_lbl.visible = text != ""

# ------------------------------------------------------------------ input
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1: select_weapon(W_FIST)
			KEY_2: select_weapon(W_PISTOL)
			KEY_3: select_weapon(W_SMG)
			KEY_4: select_weapon(W_SHOTGUN)
			KEY_5: select_weapon(W_BAT)
			KEY_Q: cycle_weapon()
			KEY_R: try_reload()
			KEY_G: try_interact()
			KEY_B:
				if missions and missions.has_method("abandon"):
					missions.call("abandon")
			KEY_6: _shop_buy(6)
			KEY_7: _shop_buy(7)
			KEY_8: _shop_buy(8)
			KEY_9: _shop_buy(9)

func select_weapon(wid: int) -> void:
	if crime == null or wid < 0 or wid >= (crime.get("weapons") as Array).size():
		return
	var w: Dictionary = (crime.get("weapons") as Array)[wid]
	if not bool(w.get("unlocked", false)):
		feedback("%s مقفل — اشتريه من محل الأسلحة شمالاً" % WEAPON_AR[wid])
		return
	crime.set("current_weapon", wid)
	crime.set("_reloading", false)
	rig.call("set_weapon", wid)
	if hero.has_method("set_action_pose") and wid != W_FIST:
		hero.call("set_action_pose", "aim", 0.30)
	feedback("السلاح: %s" % WEAPON_AR[wid])
	_log("equip %s" % WEAPON_AR[wid])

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
	crime.set("_reload_timer", 1.05)
	audio_call(["play_reload", "reload"],
		{0: [], 1: ["pistol" if current_weapon() == W_PISTOL else "clip"],
		2: ["pistol" if current_weapon() == W_PISTOL else "clip", player_pos()]})
	feedback("إعادة تعبئة %s..." % WEAPON_AR[current_weapon()])

func try_interact() -> void:
	if not can_act():
		return
	if missions and bool(missions.call("try_interact")):
		return
	if player_pos().distance_to(SHOP_POS) < 4.0:
		feedback("محل الأسلحة: اختر برقم 6-9 من القائمة")
		return
	var ped = nearest_ped(3.2)
	if ped != null:
		talk_to_ped(ped)

# ----------------------------------------------------------------- combat
## Delegate entry point (crime system + touch buttons route here).
func try_attack() -> bool:
	if not can_act() or _fire_cd > 0.0:
		return false
	if bool(crime.get("_reloading")):
		return false
	var wid := current_weapon()
	if wid == W_FIST or wid == W_BAT:
		return _melee_swing(wid)
	return _shoot(wid)

func _melee_swing(wid: int) -> bool:
	var w: Dictionary = (crime.get("weapons") as Array)[wid]
	_fire_cd = float(w["rate"])
	melee_swings += 1
	if _combo_window <= 0.0:
		_combo = 0
	_combo_window = 1.15
	_combo = (_combo + 1) % 3
	var heavy := _combo == 0 # every third swing
	_swing_t = 0.0
	_swing_kind = 2 if wid == W_BAT else (3 if heavy else _combo - 1)
	face_direction(camera_forward() if _aiming else hero_forward(), 0.85)
	if hero.has_method("set_action_pose"):
		hero.call("set_action_pose", "punch", 0.32)
	var reach := float(w["range"])
	var dmg := float(w["dmg"]) * (1.45 if heavy else 1.0)
	if wid == W_FIST:
		dmg = 22.0 if heavy else 15.0
	var fwd := hero_forward()
	var origin := player_pos()
	# Nearest valid target in the arc: realistic ped or faction NPC.
	var best = null
	var best_is_ped := false
	var best_d := reach + 0.4
	var ped = nearest_ped(reach + 0.4)
	if ped != null:
		var to_p: Vector3 = (ped as Node3D).global_position - origin
		to_p.y = 0.0
		if to_p.length() > 0.05 and fwd.dot(to_p.normalized()) > 0.25:
			best = ped
			best_is_ped = true
			best_d = to_p.length()
	for npc in crime.get("_npcs"):
		if not is_instance_valid(npc) or int(npc.get("ai_state")) == 3:
			continue
		var to_n: Vector3 = (npc as Node3D).global_position - origin
		to_n.y = 0.0
		var d := to_n.length()
		if d <= reach + 0.4 and d > 0.05 and d < best_d and fwd.dot(to_n.normalized()) > 0.25:
			best = npc
			best_is_ped = false
			best_d = d
	var hit := false
	if best != null:
		hit = true
		melee_hits += 1
		_show_hitmarker()
		if best_is_ped:
			damage_ped(best, dmg, fwd, "melee", heavy)
		else:
			damage_faction_npc(best, dmg, "melee")
	else:
		# Bat / fist vs police car bodywork.
		if police and bool(police.call("melee_hit_car", origin, fwd, reach, dmg)):
			hit = true
			melee_hits += 1
			_show_hitmarker()
	snd_punch(hit)
	_log("melee wid=%d combo=%d hit=%s" % [wid, _combo, str(hit)])
	return true

func _shoot(wid: int) -> bool:
	var weapons: Array = crime.get("weapons")
	var w: Dictionary = weapons[wid]
	if int(w["mag"]) <= 0:
		try_reload()
		feedback("الذخيرة فارغة! [R] إعادة تعبئة")
		return false
	w["mag"] = int(w["mag"]) - 1
	_fire_cd = float(w["rate"])
	shots_fired += 1
	last_gunshot_msec = Time.get_ticks_msec()
	last_gunshot_pos = player_pos()
	face_direction(camera_forward(), 0.9)
	if hero.has_method("set_action_pose"):
		hero.call("set_action_pose", "aim", 0.30)
	rig.call("play_muzzle_flash")
	snd_gunshot(wid)
	# Recoil kick on the camera pitch (runtime var only).
	if "_cam_pitch" in hero:
		hero.set("_cam_pitch", float(hero.get("_cam_pitch")) + (0.012 if wid == W_SHOTGUN else 0.005))
	var pellets := 6 if wid == W_SHOTGUN else 1
	var base_spread := 0.055 if wid == W_SHOTGUN else (0.013 if wid == W_SMG else 0.004)
	if not _aiming:
		base_spread *= 1.8
	var origin := camera_pos()
	var dir0 := camera_forward()
	dir0 = _aim_assist(origin, dir0, float(w["range"]))
	var muzzle: Vector3 = rig.call("muzzle_world")
	var any_hit := false
	for i in range(pellets):
		var dir := dir0
		if base_spread > 0.0:
			dir = (dir0 + Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * base_spread).normalized()
		var hit := _hitscan(origin, dir, float(w["range"]))
		var end_pos: Vector3 = hit["pos"]
		rig.call("spawn_tracer", muzzle, end_pos)
		if bool(hit["hit"]):
			any_hit = true
			rig.call("spawn_impact", end_pos, hit["normal"])
			var dmg := float(w["dmg"])
			if wid == W_SHOTGUN:
				dmg = 11.0
			var dist: float = origin.distance_to(end_pos)
			if wid == W_SHOTGUN and dist > 10.0:
				dmg *= clampf(1.0 - (dist - 10.0) / 18.0, 0.25, 1.0)
			match str(hit["kind"]):
				"ped":
					damage_ped(hit["target"], dmg, dir, "gun", false)
				"npc":
					damage_faction_npc(hit["target"], dmg, "gun")
				"police_car":
					police.call("damage_car", hit["target"], dmg)
					report_crime(1, "إطلاق نار على الشرطة", "shoot_police", 5.0)
				"vehicle":
					report_crime(1, "إطلاق نار على مركبة", "shoot_vehicle", 6.0)
	if any_hit:
		_show_hitmarker()
	# Gunfire is heard: panic nearby peds, report if in public.
	_panic_peds(player_pos(), 26.0)
	if wanted() < 2:
		report_crime(1, "إطلاق نار في الشارع", "gunfire", 8.0)
	if gangs:
		gangs.call("on_gunshot", player_pos())
	if police:
		police.call("on_gunshot", player_pos())
	_log("shot wid=%d mag=%d hit=%s" % [wid, int(w["mag"]), str(any_hit)])
	return true

## GTA-style soft lock: bend the shot toward a ped/NPC centre that is
## already within ~3.5 degrees of the crosshair.
func _aim_assist(origin: Vector3, dir: Vector3, max_range: float) -> Vector3:
	var best_dir := dir
	var best_ang := 0.061
	var targets: Array = []
	for ped in active_peds():
		targets.append((ped as Node3D).global_position + Vector3(0, 0.95, 0))
	for npc in crime.get("_npcs"):
		if is_instance_valid(npc) and int(npc.get("ai_state")) != 3:
			targets.append((npc as Node3D).global_position + Vector3(0, 0.95, 0))
	for t in targets:
		var to_t: Vector3 = t - origin
		var dist := to_t.length()
		if dist < 2.0 or dist > max_range:
			continue
		var ang := dir.angle_to(to_t / dist)
		if ang < best_ang:
			best_ang = ang
			best_dir = (dir * 0.3 + (to_t / dist) * 0.7).normalized()
	return best_dir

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
	# Realistic peds: capsule approximated as a vertical segment sphere.
	for ped in active_peds():
		var st := _ped_entry(ped)
		if int(st.get("mood", 0)) == 3:
			continue
		var centre: Vector3 = (ped as Node3D).global_position + Vector3(0, 0.95, 0)
		var t := _ray_sphere(origin, dir, centre, 0.50)
		if t > 0.0 and t < best_t:
			best_t = t
			best = {"hit": true, "pos": origin + dir * t, "normal": -dir, "kind": "ped", "target": ped}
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
	return t if t > 0.0 else -1.0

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
			"flinch": 0.0, "tough": (int(ped.get("ped_id")) % 3 == 0)}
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
	feedback("مواطن: %s" % _talk_lines[_rng.randi() % _talk_lines.size()])
	if _rng.randf() < 0.18:
		add_cash(10, "هدية من مواطن")
	_log("talk ped=%d" % int(ped.get("ped_id")))

func _face_node(node: Node3D, target: Vector3) -> void:
	var d := target - node.global_position
	d.y = 0.0
	if d.length_squared() > 0.01:
		node.look_at(node.global_position + d.normalized(), Vector3.UP)

func damage_ped(ped, dmg: float, dir: Vector3, source: String, heavy: bool) -> void:
	var st := _ped_entry(ped)
	if int(st["mood"]) == 3:
		return
	st["hp"] = float(st["hp"]) - dmg
	st["flinch"] = 1.0
	var node := ped as Node3D
	var kb := dir
	kb.y = 0.0
	if kb.length_squared() > 0.01:
		node.global_position += kb.normalized() * (0.55 if heavy else 0.30)
	_face_node(node, player_pos())
	snd_punch(true)
	var witnessed := _witness_near(node.global_position, ped)
	if float(st["hp"]) <= 0.0:
		st["mood"] = 3
		st["timer"] = 12.0
		ped.set("state", 0)
		node.rotation_degrees.x = -86.0
		node.global_position.y = 0.38
		var ap = ped.get("anim_player")
		if ap != null and is_instance_valid(ap):
			ap.pause()
		ped_kos += 1
		feedback("سقط المواطن فاقداً للوعي!")
		if _rng.randf() < 0.6:
			add_cash(_rng.randi_range(10, 35), "نقود ساقطة")
		report_crime(2 if source == "gun" else 1,
			"قتل مواطن" if source == "gun" else "الاعتداء على مواطن", "ped_ko", 4.0)
		_panic_peds(node.global_position, 18.0)
		_log("ped KO id=%d source=%s" % [int(ped.get("ped_id")), source])
	else:
		if witnessed or source == "gun":
			report_crime(1, "الاعتداء على مواطن", "assault", 6.0)
		if bool(st["tough"]) and source == "melee":
			st["mood"] = 2
			st["timer"] = 9.0
			feedback("المواطن يقاوم ويرد الضرب!")
		else:
			_start_flee(ped, st)
		_log("ped hit id=%d hp=%.0f mood=%d" % [int(ped.get("ped_id")), float(st["hp"]), int(st["mood"])])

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

func _panic_peds(centre: Vector3, radius: float) -> void:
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
		if float(st["flinch"]) > 0.0:
			st["flinch"] = maxf(0.0, float(st["flinch"]) - delta * 5.0)
			if int(st["mood"]) != 3:
				node.rotation_degrees.z = 14.0 * float(st["flinch"])
		match int(st["mood"]):
			1: # flee
				st["timer"] = float(st["timer"]) - delta
				if node.global_position.distance_to(player_pos()) < 14.0:
					_set_flee_target(ped)
				if float(st["timer"]) <= 0.0:
					_restore_ped(ped, st)
					dead_ids.append(id)
			2: # fight back
				st["timer"] = float(st["timer"]) - delta
				st["atk_cd"] = float(st["atk_cd"]) - delta
				var to_p := player_pos() - node.global_position
				to_p.y = 0.0
				var dist := to_p.length()
				_face_node(node, player_pos())
				if dist > 1.65:
					node.global_position += to_p.normalized() * 3.6 * delta
					ped.call("_play", "Run")
				else:
					ped.call("_play", "Idle")
					if float(st["atk_cd"]) <= 0.0 and on_foot():
						st["atk_cd"] = 1.15
						node.rotation_degrees.z = -18.0
						damage_player(7.0, "ped")
				if float(st["timer"]) <= 0.0 or dist > 30.0:
					_start_flee(ped, st)
			3: # KO
				st["timer"] = float(st["timer"]) - delta
				if float(st["timer"]) <= 0.0:
					node.rotation_degrees = Vector3(0, node.rotation_degrees.y, 0)
					node.global_position.y = 0.24
					st["hp"] = 40.0
					_start_flee(ped, st)
					feedback("المواطن استعاد وعيه وهرب!")
			4: # talk
				st["timer"] = float(st["timer"]) - delta
				_face_node(node, player_pos())
				if float(st["timer"]) <= 0.0:
					_restore_ped(ped, st)
					dead_ids.append(id)
	for id in dead_ids:
		_ped_state.erase(id)

func _restore_ped(ped, st: Dictionary) -> void:
	var node := ped as Node3D
	node.rotation_degrees.x = 0.0
	node.rotation_degrees.z = 0.0
	ped.set("walk_speed", float(st.get("orig_speed", 1.45)))
	if bool(ped.get("is_active")) and int(ped.get("state")) in [0, 4, 5]:
		ped.set("state", 1)

# ------------------------------------------------------- faction NPC hits
## Returns true if the NPC was knocked out by this hit.
func damage_faction_npc(npc, dmg: float, source: String) -> bool:
	if npc == null or not is_instance_valid(npc):
		return false
	var faction := int(npc.get("faction"))
	var was_ko := int(npc.get("ai_state")) == 3
	crime.call("_damage_npc", npc, dmg)
	var ko := int(npc.get("ai_state")) == 3 and not was_ko
	_show_hitmarker()
	if faction == 3: # police
		report_crime(2 if ko else 1, "الاعتداء على الشرطة", "hit_police", 4.0)
	elif faction == 0: # civilian faction NPC (hijack victim etc.)
		report_crime(1, "الاعتداء على مواطن", "assault", 6.0)
	else: # gang
		if gangs:
			gangs.call("on_member_attacked", npc)
	if missions:
		missions.call("on_npc_damaged", npc, ko)
	_log("npc hit faction=%d hp=%.0f ko=%s source=%s" % [faction, float(npc.get("hp")), str(ko), source])
	return ko

func damage_player(amount: float, source: String) -> void:
	if crime == null or bool(crime.get("is_jailed")):
		return
	var dmg := amount
	if Input.is_key_pressed(KEY_K) and on_foot():
		dmg *= 0.4 # block
	crime.set("player_hp", maxf(float(crime.get("player_hp")) - dmg, 0.0))
	_last_damage_msec = Time.get_ticks_msec()
	_damage_flash_a = clampf(0.18 + dmg / 60.0, 0.18, 0.55)
	if float(crime.get("player_hp")) <= 0.0:
		crime.call("_handle_player_knockout") # teleports + resets + signal
	_log("player damaged %.0f from %s hp=%.0f" % [dmg, source, float(crime.get("player_hp"))])

func heal_player(amount: float) -> void:
	crime.set("player_hp", minf(float(crime.get("player_hp")) + amount, float(crime.get("player_max_hp"))))

func _on_player_arrested(fine: int) -> void:
	_show_overlay("تم القبض عليك!", "BUSTED — غرامة %d CR" % fine, Color(0.35, 0.55, 1.0))
	snd_stinger("busted")
	_log("BUSTED fine=%d" % fine)

func _on_player_knocked_out() -> void:
	var penalty := mini(cash(), maxi(50, int(cash() * 0.10)))
	if penalty > 0:
		add_cash(-penalty)
	_show_overlay("سقطت!", "WASTED — فاتورة علاج %d CR" % penalty, Color(1.0, 0.30, 0.25))
	snd_stinger("wasted")
	if missions:
		missions.call("on_player_down")
	_log("WASTED penalty=%d" % penalty)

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
	l.pixel_size = 0.0075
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
	var m := _prop_mat(color, 1.6)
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
	_label3d(_shop_node, "محل أسلحة", Vector3(0.2, 3.25, 64), Color(1.0, 0.80, 0.30), 110)
	_ring(_shop_node, Vector3(-0.8, 0, 0), 1.7, Color(1.0, 0.72, 0.20))

func _build_pickups() -> void:
	_add_pickup("weapon", W_BAT, Vector3(568.0, 0, -116.0), "مضرب", Color(0.95, 0.75, 0.35))
	_add_pickup("ammo", 0, Vector3(566.0, 0, -150.0), "ذخيرة", Color(0.45, 0.85, 0.45))
	_add_pickup("health", 0, Vector3(566.0, 0, -166.0), "علاج", Color(0.95, 0.40, 0.40))
	_add_pickup("weapon", W_SMG, Vector3(369.0, 0, -18.0), "رشاش خفيف", Color(0.95, 0.35, 0.35))
	_add_pickup("weapon", W_SHOTGUN, Vector3(847.0, 0, -313.0), "بندقية صيد", Color(0.35, 0.85, 0.80))
	_add_pickup("armor_cash", 0, Vector3(461.0, 0, -60.0), "نقود", Color(0.75, 0.45, 1.0))

func _add_pickup(kind: String, wid: int, pos: Vector3, label_ar: String, color: Color) -> void:
	var node := Node3D.new()
	node.name = "Pickup_" + kind + "_" + str(wid)
	node.position = pos
	node.visible = false
	add_child(node)
	_ring(node, Vector3.ZERO, 1.05, color)
	var core := _prop_box(node, Vector3(0.55, 0.16, 0.16) if kind == "weapon" else Vector3(0.42, 0.42, 0.42),
		Vector3(0, 0.85, 0), _prop_mat(color, 1.2))
	_label3d(node, label_ar, Vector3(0, 1.55, 64), color, 72)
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
			feedback("التقطت %s%s" % [WEAPON_AR[wid], "!" if was_locked else " + ذخيرة"])
		"ammo":
			for w in crime.get("weapons"):
				if int(w["mag_size"]) > 0:
					w["reserve"] = int(w["reserve"]) + int(w["mag_size"])
			feedback("التقطت ذخيرة لكل الأسلحة")
		"health":
			heal_player(60.0)
			feedback("استعدت صحتك (+60)")
		"armor_cash":
			add_cash(120, "حقيبة نقود")
	pickups_taken += 1
	snd_pickup()
	pk["active"] = false
	pk["respawn"] = 45.0
	(pk["node"] as Node3D).visible = false
	_log("pickup %s wid=%d" % [str(pk["kind"]), int(pk["wid"])])

func _shop_buy(key_num: int) -> void:
	if player_pos().distance_to(SHOP_POS) > 4.5 or not on_foot():
		return
	match key_num:
		6:
			if bool(crime.call("buy_weapon_or_ammo", W_BAT, 100)):
				select_weapon(W_BAT)
				feedback("اشتريت المضرب (-100 CR)")
		7:
			if bool(crime.call("buy_weapon_or_ammo", W_SMG, 450)):
				select_weapon(W_SMG)
				feedback("اشتريت الرشاش الخفيف (-450 CR)")
		8:
			if bool(crime.call("buy_weapon_or_ammo", W_SHOTGUN, 600)):
				select_weapon(W_SHOTGUN)
				feedback("اشتريت بندقية الصيد (-600 CR)")
		9:
			if cash() >= 150:
				add_cash(-150)
				for w in crime.get("weapons"):
					if int(w["mag_size"]) > 0 and bool(w["unlocked"]):
						w["reserve"] = int(w["reserve"]) + int(w["mag_size"]) * 2
				feedback("ذخيرة كاملة (-150 CR)")
			else:
				feedback("تحتاج 150 CR للذخيرة")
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
	_weapon_lbl = _hud_label(_hud_root, "", 20, Color(1, 1, 1))
	_weapon_lbl.anchor_left = 1.0
	_weapon_lbl.anchor_right = 1.0
	_weapon_lbl.offset_left = -440
	_weapon_lbl.offset_right = -16
	_weapon_lbl.offset_top = 258
	_weapon_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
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
	_prompt_lbl.offset_top = -196
	_prompt_lbl.offset_bottom = -164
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
		"محل الأسلحة\n[6] مضرب — 100 CR\n[7] رشاش خفيف — 450 CR\n[8] بندقية صيد — 600 CR\n[9] ذخيرة كاملة — 150 CR",
		20, Color(1.0, 0.92, 0.80))
	shop_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shop_panel.visible = false
	_hud_root.add_child(_shop_panel)
	# Crosshair + hitmarker.
	_crosshair = Control.new()
	_crosshair.set_anchors_preset(Control.PRESET_FULL_RECT)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(_crosshair)
	for spec in [[-11, -1, 8, 2], [3, -1, 8, 2], [-1, -11, 2, 8], [-1, 3, 2, 8]]:
		var r := ColorRect.new()
		r.color = Color(1, 1, 1, 0.9)
		r.anchor_left = 0.5
		r.anchor_right = 0.5
		r.anchor_top = 0.5
		r.anchor_bottom = 0.5
		r.offset_left = spec[0]
		r.offset_top = spec[1]
		r.offset_right = spec[0] + spec[2]
		r.offset_bottom = spec[1] + spec[3]
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_crosshair.add_child(r)
	_crosshair.visible = false
	_hitmarker = _hud_label(_hud_root, "✕", 20, Color(1.0, 0.35, 0.30))
	_hitmarker.anchor_left = 0.5
	_hitmarker.anchor_right = 0.5
	_hitmarker.anchor_top = 0.5
	_hitmarker.anchor_bottom = 0.5
	_hitmarker.offset_left = -14
	_hitmarker.offset_right = 14
	_hitmarker.offset_top = -34
	_hitmarker.offset_bottom = -6
	_hitmarker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hitmarker.visible = false
	# Damage flash + busted/wasted overlay + controls hint.
	_damage_rect = ColorRect.new()
	_damage_rect.color = Color(0.85, 0.10, 0.08, 0.0)
	_damage_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_damage_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(_damage_rect)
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
	_hint_lbl = _hud_label(_hud_root,
		"[G] تفاعل • [1-5] أسلحة • [Q] تبديل • تصويب زر أيمن • [R] تعبئة",
		20, Color(0.85, 0.90, 1.0, 0.9))
	_hint_lbl.anchor_top = 1.0
	_hint_lbl.anchor_bottom = 1.0
	_hint_lbl.offset_left = 14
	_hint_lbl.offset_top = -34
	_hint_lbl.offset_bottom = -10

func _show_hitmarker() -> void:
	_hitmarker_t = 0.16
	if _hitmarker:
		_hitmarker.visible = true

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
	_hud_root.visible = bool(hero.get("control_enabled")) or _overlay_t > 0.0 \
		or bool(crime.get("is_jailed"))
	_hud_t -= delta
	if _overlay_t > 0.0:
		_overlay_t -= delta
		if _overlay_t <= 0.0:
			_overlay_lbl.visible = false
			_overlay_sub.visible = false
	if _hitmarker_t > 0.0:
		_hitmarker_t -= delta
		if _hitmarker_t <= 0.0:
			_hitmarker.visible = false
	if _damage_flash_a > 0.0:
		_damage_flash_a = maxf(0.0, _damage_flash_a - delta * 1.4)
		_damage_rect.color.a = _damage_flash_a
	if _controls_hint_t > 0.0:
		_controls_hint_t -= delta
		_hint_lbl.visible = _controls_hint_t > 0.0
	_crosshair.visible = _aiming and current_weapon() not in [W_FIST, W_BAT]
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
		_weapon_lbl.text = WEAPON_AR[wid]
	elif bool(crime.get("_reloading")):
		_weapon_lbl.text = "%s — تعبئة..." % WEAPON_AR[wid]
	else:
		_weapon_lbl.text = "%s  %d / %d" % [WEAPON_AR[wid], int(w["mag"]), int(w["reserve"])]
	_shop_panel.visible = player_pos().distance_to(SHOP_POS) < 4.5 and on_foot()
	# Prompt priority: mission > shop > talk.
	var prompt := ""
	if missions:
		prompt = str(missions.call("prompt_text"))
	if prompt == "" and player_pos().distance_to(SHOP_POS) < 4.5 and on_foot():
		prompt = "[G] محل الأسلحة — اختر 6-9"
	if prompt == "" and can_act():
		var ped = nearest_ped(3.2)
		if ped != null and int(_ped_entry(ped)["mood"]) != 3:
			prompt = "[G] تحدث مع المواطن"
	_prompt_lbl.text = prompt

# ------------------------------------------------------------------ frame
func _process(delta: float) -> void:
	if hero == null or crime == null:
		return
	_fire_cd = maxf(0.0, _fire_cd - delta)
	_combo_window = maxf(0.0, _combo_window - delta)
	# Weapon visual follows inventory changes made elsewhere (shop menu).
	if rig and int(rig.call("current_weapon")) != current_weapon():
		rig.call("set_weapon", current_weapon())
	# Aim + attack polling (hold-to-fire for SMG / repeat melee).
	_aiming = can_act() and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	if _aiming:
		face_direction(camera_forward(), clampf(14.0 * delta, 0.0, 1.0))
		if hero.has_method("set_action_pose"):
			hero.call("set_action_pose", "aim", 0.12)
	var lmb := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	var jkey := Input.is_key_pressed(KEY_J)
	if can_act():
		var wid := current_weapon()
		var auto := wid in [W_FIST, W_BAT, W_SMG]
		if (lmb and (auto or not _lmb_prev)) or (jkey and (auto or not _j_prev)):
			try_attack()
	_lmb_prev = lmb
	_j_prev = jkey
	_apply_swing_overlay(delta)
	_update_peds(delta)
	_update_pickups(delta)
	# Health regen after 6 s without damage.
	if float(crime.get("player_hp")) > 0.0 and float(crime.get("player_hp")) < float(crime.get("player_max_hp")) \
			and Time.get_ticks_msec() - _last_damage_msec > 6000 and not bool(crime.get("is_jailed")):
		heal_player(4.0 * delta)
	_update_hud(delta)

## Procedural combo overlay on the existing hero rig (no controller edit):
## left punch / heavy / bat arc layered over the locomotion clip.
func _apply_swing_overlay(delta: float) -> void:
	if _swing_t >= 1.0 or _skeleton == null:
		return
	_swing_t = minf(1.0, _swing_t + delta / 0.34)
	var env := sin(PI * _swing_t)
	match _swing_kind:
		0: # right punch (hero pose overlay does most; add torso twist)
			_bone_offset("Spine", Vector3(0, -0.38 * env, 0))
		1: # left punch
			_bone_offset("LeftArm", Vector3(-1.45 * env, 0.15 * env, 0.10 * env))
			_bone_offset("LeftForeArm", Vector3(-0.15 * env, 0, 0))
			_bone_offset("Spine", Vector3(0, 0.38 * env, 0))
		2: # bat overhead arc
			var arc := lerpf(-2.35, -0.55, _swing_t)
			_bone_offset("RightArm", Vector3(arc * env if _swing_t < 0.45 else arc, 0, -0.35 * env))
			_bone_offset("Spine", Vector3(0.22 * env, -0.30 * env, 0))
		3: # heavy third hit
			_bone_offset("RightArm", Vector3(-1.65 * env, 0, -0.2 * env))
			_bone_offset("LeftArm", Vector3(-0.9 * env, 0.3 * env, 0.2 * env))
			_bone_offset("Spine", Vector3(0.18 * env, -0.45 * env, 0))

func _bone_offset(bone_name: String, euler: Vector3) -> void:
	var idx := _skeleton.find_bone(bone_name)
	if idx < 0:
		return
	var q := _skeleton.get_bone_pose_rotation(idx) * Quaternion.from_euler(euler)
	_skeleton.set_bone_pose_rotation(idx, q)
