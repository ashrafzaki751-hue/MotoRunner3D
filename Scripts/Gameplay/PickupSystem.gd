extends Node3D
## Program 4 Phase G — pickups + side activities (all runtime nodes,
## shared materials, no textures: census + residency untouched).
##
## - Health / armor pickups (drive-through friendly). Armor is a real
##   0-100 pool owned here: GameplayDirector.damage_player() writes
##   crime.player_hp directly (file not owned by Phase G), so armor
##   absorption is applied by watching player_hp drops each frame and
##   refunding 70% of the drop from the armor pool. Knockout/jail
##   resets raise HP, so they never trigger absorption.
## - Bribe stars: drive/walk through to drop one wanted star
##   (only collectible while wanted > 0, GTA-style).
## - Stunt jumps: any vehicle airborne >= 0.9 s at speed counts on
##   landing (bridge decks, curbs, terrain) — brief slow-mo, Arabic
##   banner, cash reward scaled by airtime. No ramp prop: every
##   candidate spot is a live traffic lane or the promenade, and an
##   untested collider there risks the parked car-physics thread.
## - Taxi side-job: [X] or the touch button toggles; fare pickup and
##   dropoff beacons, distance fare + speed tip.
## Group "pickups": get_armor()/set_armor(), stats for SaveSystem.

const InteriorMgrScript := preload("res://Scripts/CityV2/InteriorManager.gd")

# kind, position, respawn seconds
const SPAWNS := [
	["armor", Vector3(572.0, 0.0, -190.0), 60.0],    # near spawn, Financial
	["bribe", Vector3(545.0, 0.0, -140.0), 90.0],    # Financial avenue
	["health", Vector3(-115.0, 0.0, -136.0), 60.0],  # Downtown medical point
	["armor", Vector3(-132.0, 0.0, -160.0), 60.0],   # Downtown precinct
	["bribe", Vector3(-96.0, 0.0, -124.0), 90.0],    # Downtown
	["health", Vector3(-350.0, 0.0, -918.0), 60.0],  # Corniche promenade
	["bribe", Vector3(-505.0, 0.0, -918.0), 90.0],   # Corniche west
	["armor", Vector3(461.0, 0.0, -84.0), 60.0],     # east side
]
const LABELS := {"health": "علاج +", "armor": "درع", "bribe": "رشوة ★"}
const COLORS := {
	"health": Color(0.95, 0.35, 0.35),
	"armor": Color(0.35, 0.65, 1.0),
	"bribe": Color(1.0, 0.85, 0.25),
}
const TAXI_POINTS := [
	Vector3(548.0, 0.0, -176.0), Vector3(548.0, 0.0, -60.0),
	Vector3(-108.0, 0.0, -145.0), Vector3(-50.0, 0.0, 50.0),
	Vector3(369.0, 0.0, -18.0), Vector3(-350.0, 0.0, -885.0),
	Vector3(461.0, 0.0, -60.0), Vector3(-350.0, 0.0, -650.0),
]

var armor: float = 0.0
var stats := {"pickups": 0, "bribes": 0, "stunts": 0, "taxi_fares": 0, "taxi_earned": 0}

var _hero: Node3D = null
var _hero_state: Node = null
var _crime: Node = null
var _svc: Node = null
var _bike: Node3D = null
var _items: Array = []
var _mats: Dictionary = {}
var _last_hp: float = -1.0
var _banner: Label = null
var _banner_t: float = 0.0
var _taxi_lbl: Label = null
# Stunt state
var _air_t: float = 0.0
var _air_peak_speed: float = 0.0
var _stunt_cd: float = 0.0
var _slowmo_t: float = 0.0
# Taxi state: 0 idle, 1 to pickup, 2 to dropoff
var _taxi_state: int = 0
var _taxi_target: Vector3 = Vector3.ZERO
var _taxi_from: Vector3 = Vector3.ZERO
var _taxi_t: float = 0.0
var _taxi_beacon: Node3D = null
var _rng := RandomNumberGenerator.new()

func setup(hero: Node3D, hero_state: Node, crime: Node, svc: Node, bike: Node3D, hud: Node) -> void:
	_hero = hero
	_hero_state = hero_state
	_crime = crime
	_svc = svc
	_bike = bike
	_rng.seed = 20261212
	add_to_group("pickups")
	for s in SPAWNS:
		_add_item(str(s[0]), s[1], float(s[2]))
	if hud:
		_banner = Label.new()
		_banner.name = "StuntBanner"
		_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
		_banner.offset_left = -320.0
		_banner.offset_right = 320.0
		_banner.offset_top = 120.0
		_banner.offset_bottom = 170.0
		_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_banner.add_theme_font_size_override("font_size", 34)
		_banner.add_theme_color_override("font_color", Color(1.0, 0.85, 0.25))
		_banner.add_theme_color_override("font_outline_color", Color(0, 0, 0))
		_banner.add_theme_constant_override("outline_size", 8)
		_banner.visible = false
		hud.add_child(_banner)
		_taxi_lbl = Label.new()
		_taxi_lbl.name = "TaxiLabel"
		_taxi_lbl.set_anchors_preset(Control.PRESET_CENTER_TOP)
		_taxi_lbl.offset_left = -320.0
		_taxi_lbl.offset_right = 320.0
		_taxi_lbl.offset_top = 86.0
		_taxi_lbl.offset_bottom = 116.0
		_taxi_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_taxi_lbl.add_theme_font_size_override("font_size", 20)
		_taxi_lbl.add_theme_color_override("font_color", Color(1.0, 0.9, 0.4))
		_taxi_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0))
		_taxi_lbl.add_theme_constant_override("outline_size", 6)
		_taxi_lbl.visible = false
		hud.add_child(_taxi_lbl)
	print("[Pickups] ready items=", _items.size())

func get_armor() -> float:
	return armor

func set_armor(v: float) -> void:
	armor = clampf(v, 0.0, 100.0)

func _mat(kind: String) -> StandardMaterial3D:
	if not _mats.has(kind):
		var m := StandardMaterial3D.new()
		var c: Color = COLORS[kind]
		m.albedo_color = c
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 1.4
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mats[kind] = m
	return _mats[kind]

func _add_item(kind: String, pos: Vector3, respawn_s: float) -> void:
	var node := Node3D.new()
	node.name = "PickupG_" + kind
	node.position = pos + Vector3(0, 1.0, 0)
	add_child(node)
	var core := MeshInstance3D.new()
	if kind == "bribe":
		var prism := PrismMesh.new()
		prism.size = Vector3(0.9, 0.9, 0.25)
		core.mesh = prism
	elif kind == "armor":
		var bm := BoxMesh.new()
		bm.size = Vector3(0.7, 0.85, 0.3)
		core.mesh = bm
	else:
		var bm2 := BoxMesh.new()
		bm2.size = Vector3(0.75, 0.28, 0.28)
		core.mesh = bm2
		var cross := MeshInstance3D.new()
		var bm3 := BoxMesh.new()
		bm3.size = Vector3(0.28, 0.75, 0.28)
		cross.mesh = bm3
		cross.material_override = _mat(kind)
		cross.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cross.visibility_range_end = 140.0
		node.add_child(cross)
	core.material_override = _mat(kind)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.visibility_range_end = 140.0
	node.add_child(core)
	var lbl := Label3D.new()
	lbl.text = LABELS[kind]
	lbl.position = Vector3(0, 0.95, 0)
	lbl.font_size = 72
	lbl.pixel_size = 0.0075
	lbl.modulate = COLORS[kind]
	lbl.outline_size = 12
	lbl.outline_modulate = Color(0, 0, 0, 0.85)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.visibility_range_end = 140.0
	node.add_child(lbl)
	_items.append({"kind": kind, "pos": pos, "node": node, "core": core,
		"active": true, "respawn": 0.0, "respawn_s": respawn_s})

func _focus_pos() -> Vector3:
	if _hero_state and int(_hero_state.get("state")) == 2 \
			and is_instance_valid(_hero_state.get("active_car")):
		return (_hero_state.get("active_car") as Node3D).global_position
	if _hero_state and int(_hero_state.get("state")) == 1 and _bike:
		return _bike.global_position
	return _hero.global_position if _hero else Vector3.ZERO

func _feedback(msg: String) -> void:
	InteriorMgrScript.show_feedback(msg)

func _add_cash(amount: int) -> void:
	if _svc:
		_svc.set("_player_cash", int(_svc.get("_player_cash")) + amount)

func _collect(it: Dictionary) -> bool:
	match str(it["kind"]):
		"health":
			var hp := float(_crime.get("player_hp"))
			var mx := float(_crime.get("player_max_hp"))
			if hp >= mx - 0.5:
				return false
			_crime.set("player_hp", minf(hp + 50.0, mx))
			_last_hp = float(_crime.get("player_hp"))
			_feedback("علاج +50")
		"armor":
			if armor >= 99.5:
				return false
			armor = 100.0
			_feedback("درع كامل!")
		"bribe":
			var w := int(_crime.get("wanted_level"))
			if w <= 0:
				return false
			_crime.set("wanted_level", w - 1)
			if _crime.has_signal("wanted_changed"):
				_crime.emit_signal("wanted_changed", w - 1, "Bribe")
			stats["bribes"] = int(stats["bribes"]) + 1
			_feedback("رشوة! نجمة مطاردة أقل (%d)" % (w - 1))
	stats["pickups"] = int(stats["pickups"]) + 1
	it["active"] = false
	it["respawn"] = float(it["respawn_s"])
	(it["node"] as Node3D).visible = false
	print("[Pickups] collected ", it["kind"], " armor=", armor,
		" wanted=", _crime.get("wanted_level"))
	return true

## Test/harness + future UI hook: force-collect nearest active item.
func collect_nearest(kind: String = "") -> bool:
	var fp := _focus_pos()
	var best: Dictionary = {}
	var best_d := 1e9
	for it in _items:
		if not bool(it["active"]):
			continue
		if kind != "" and str(it["kind"]) != kind:
			continue
		var d := fp.distance_to(it["pos"])
		if d < best_d:
			best_d = d
			best = it
	return _collect(best) if not best.is_empty() else false

func _process(delta: float) -> void:
	if _crime == null:
		return
	# Armor absorption (see header).
	var hp := float(_crime.get("player_hp"))
	if _last_hp >= 0.0 and hp < _last_hp - 0.01 and armor > 0.0 \
			and not bool(_crime.get("is_jailed")):
		var drop := _last_hp - hp
		var absorbed := minf(armor, drop * 0.7)
		armor -= absorbed
		hp += absorbed
		_crime.set("player_hp", hp)
	_last_hp = hp

	var fp := _focus_pos()
	for it in _items:
		var node := it["node"] as Node3D
		if not bool(it["active"]):
			it["respawn"] = float(it["respawn"]) - delta
			if float(it["respawn"]) <= 0.0:
				it["active"] = true
				node.visible = true
			continue
		var d := fp.distance_to(it["pos"])
		node.visible = d < 160.0
		if d < 160.0:
			(it["core"] as MeshInstance3D).rotate_y(delta * 2.4)
			node.position.y = 1.0 + sin(Time.get_ticks_msec() / 420.0) * 0.12
		if d < 2.6:
			_collect(it)

	if _banner_t > 0.0:
		_banner_t -= delta
		if _banner_t <= 0.0 and _banner:
			_banner.visible = false
	if _slowmo_t > 0.0:
		_slowmo_t -= delta / maxf(Engine.time_scale, 0.01)
		if _slowmo_t <= 0.0:
			Engine.time_scale = 1.0
	_stunt_cd = maxf(_stunt_cd - delta, 0.0)
	_update_stunt(delta, fp)
	_update_taxi(delta, fp)

func _vehicle() -> Node3D:
	if _hero_state == null:
		return null
	var st := int(_hero_state.get("state"))
	if st == 2 and is_instance_valid(_hero_state.get("active_car")):
		return _hero_state.get("active_car")
	if st == 1:
		return _bike
	if st == 5 and is_instance_valid(_hero_state.get("scooter")):
		return _hero_state.get("scooter")
	return null

func _update_stunt(delta: float, fp: Vector3) -> void:
	var veh := _vehicle()
	if veh == null:
		_air_t = 0.0
		return
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(
		veh.global_position + Vector3(0, 0.5, 0),
		veh.global_position + Vector3(0, -30.0, 0), 1)
	if veh is CollisionObject3D:
		q.exclude = [(veh as CollisionObject3D).get_rid()]
	var hit := space.intersect_ray(q)
	var clearance := 99.0
	if not hit.is_empty():
		clearance = veh.global_position.y - float((hit["position"] as Vector3).y)
	var speed := 0.0
	if veh.has_method("get_speed_kmh"):
		speed = float(veh.call("get_speed_kmh"))
	if clearance > 1.6 and speed > 25.0:
		_air_t += delta
		_air_peak_speed = maxf(_air_peak_speed, speed)
	elif clearance <= 1.6:
		if _air_t >= 0.9 and _stunt_cd <= 0.0:
			var reward := 50 + int(_air_t * 60.0)
			_add_cash(reward)
			stats["stunts"] = int(stats["stunts"]) + 1
			_stunt_cd = 5.0
			Engine.time_scale = 0.35
			_slowmo_t = 0.7
			if _banner:
				_banner.text = "قفزة بهلوانية! + %d CR" % reward
				_banner.visible = true
				_banner_t = 2.6
			_feedback("قفزة بهلوانية! +%d CR" % reward)
			print("[Pickups] stunt air=", snappedf(_air_t, 0.01),
				" peak_kmh=", int(_air_peak_speed), " reward=", reward)
		_air_t = 0.0
		_air_peak_speed = 0.0

# ---------------------------------------------------------------- taxi
func toggle_taxi() -> void:
	if _taxi_state != 0:
		_taxi_state = 0
		_clear_beacon()
		if _taxi_lbl:
			_taxi_lbl.visible = false
		_feedback("انتهت وردية التاكسي")
		return
	_taxi_state = 1
	_taxi_target = _pick_taxi_point(_focus_pos())
	_taxi_t = 0.0
	_place_beacon(_taxi_target, Color(1.0, 0.85, 0.2))
	_feedback("تاكسي: اذهب لالتقاط الراكب")
	print("[Pickups] taxi pickup at ", _taxi_target)

func _pick_taxi_point(from: Vector3) -> Vector3:
	var best := TAXI_POINTS[0]
	var best_score := -1.0
	for p in TAXI_POINTS:
		var d := from.distance_to(p)
		if d < 60.0:
			continue
		var score := _rng.randf() * 400.0 - absf(d - 320.0)
		if score > best_score:
			best_score = score
			best = p
	return best

func _place_beacon(pos: Vector3, color: Color) -> void:
	_clear_beacon()
	_taxi_beacon = Node3D.new()
	_taxi_beacon.position = pos
	add_child(_taxi_beacon)
	var cyl := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.6
	cm.bottom_radius = 1.6
	cm.height = 14.0
	cyl.mesh = cm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, 0.35)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.no_depth_test = true
	cyl.material_override = m
	cyl.position.y = 7.0
	cyl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_taxi_beacon.add_child(cyl)
	var lbl := Label3D.new()
	lbl.text = "تاكسي"
	lbl.position.y = 4.2
	lbl.font_size = 96
	lbl.pixel_size = 0.008
	lbl.modulate = color
	lbl.outline_size = 12
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	_taxi_beacon.add_child(lbl)

func _clear_beacon() -> void:
	if _taxi_beacon:
		_taxi_beacon.queue_free()
		_taxi_beacon = null

func _update_taxi(delta: float, fp: Vector3) -> void:
	if _taxi_state == 0:
		return
	_taxi_t += delta
	var d := fp.distance_to(_taxi_target)
	if _taxi_lbl:
		_taxi_lbl.visible = true
		_taxi_lbl.text = ("التقط الراكب — %dم" if _taxi_state == 1 else "وصّل الراكب — %dم") % int(d)
	if d > 4.0:
		return
	if _taxi_state == 1:
		_taxi_from = _taxi_target
		_taxi_target = _pick_taxi_point(_taxi_from)
		_taxi_state = 2
		_taxi_t = 0.0
		_place_beacon(_taxi_target, Color(0.4, 1.0, 0.5))
		_feedback("ركب الراكب! وصّله بسرعة")
		print("[Pickups] taxi dropoff at ", _taxi_target)
	else:
		var dist := _taxi_from.distance_to(_taxi_target)
		var fare := 40 + int(dist * 0.35)
		var tip := 30 if _taxi_t < dist / 14.0 else 0
		_add_cash(fare + tip)
		stats["taxi_fares"] = int(stats["taxi_fares"]) + 1
		stats["taxi_earned"] = int(stats["taxi_earned"]) + fare + tip
		_feedback("أجرة التاكسي +%d CR%s" % [fare + tip, " (بقشيش!)" if tip > 0 else ""])
		print("[Pickups] taxi fare=", fare, " tip=", tip, " dist=", int(dist))
		# Next fare immediately (shift continues until toggled off).
		_taxi_state = 1
		_taxi_target = _pick_taxi_point(fp)
		_taxi_t = 0.0
		_place_beacon(_taxi_target, Color(1.0, 0.85, 0.2))

func taxi_state() -> int:
	return _taxi_state

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_X:
		toggle_taxi()
		get_viewport().set_input_as_handled()
