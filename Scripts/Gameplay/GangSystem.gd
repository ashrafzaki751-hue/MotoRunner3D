extends Node3D
## Program 3 / Phase B — gangs & territories.
## Builds on CrimePoliceWeaponSystem faction NPCs: Eastside (red) and
## Harbor (teal) already spawn there; this system adds the third
## territory (Financial back-streets, purple), territory rings/labels,
## and the hostility rules the old unconditional 15 m aggro lacked:
## a gang turns hostile when provoked (member attacked / gunshot in
## territory), when the player lingers inside the territory, or when
## the player walks in visibly armed. Hostile gang members fight as a
## group (crime ATTACK state) and shoot at range with poor accuracy;
## leaving the territory + time cools them down.

const FACTION_EASTSIDE := 1
const FACTION_HARBOR := 2
const FACTION_FINANCIAL := 4
const TERRITORIES := [
	{"faction": FACTION_EASTSIDE, "name_ar": "", "name_en": "Red Gang Turf", "centre": Vector3(369, 0, -32), "radius": 30.0, "color": Color(0.90, 0.22, 0.22)},
	{"faction": FACTION_HARBOR, "name_ar": "", "name_en": "Harbor Gang Turf", "centre": Vector3(847, 0, -331), "radius": 30.0, "color": Color(0.20, 0.85, 0.78)},
	{"faction": FACTION_FINANCIAL, "name_ar": "", "name_en": "Violet Gang Turf", "centre": Vector3(461, 0, -76), "radius": 30.0, "color": Color(0.72, 0.38, 1.0)},
]
const LINGER_SECONDS := 3.5
const MAX_SHOOTERS := 2
# P10-2B: turf takeover. Clear every living member while inside the
# turf (it must have turned hostile / been seen defended first) and
# the turf becomes the player's: green/gold marker, no hostility,
# passive income + respect via EconomySystem, persisted in cfg.
const EconomyScript := preload("res://Scripts/Gameplay/EconomySystem.gd")
const GANG_CFG := "user://motorunner_gangs.cfg"
signal turf_captured(faction: int, turf_name: String)

var _d: Node3D = null # director
var _rng := RandomNumberGenerator.new()
var _hostile_until: Dictionary = {} # faction -> msec
var _linger: Dictionary = {} # faction -> seconds inside
var _warned: Dictionary = {}
var _entered: Dictionary = {} # P8-B1 territory entry toast shown
var _shoot_cd: Dictionary = {} # npc instance id -> seconds
var _gun_props: Dictionary = {} # npc instance id -> MeshInstance3D
var _tick: float = 0.0
var _markers: Dictionary = {}
var economy: Node3D = null # P10-2B jobs/levels/property (child, like CrashSystem)
var _owned: Dictionary = {} # faction -> true (captured turf)
var _seen_defended: Dictionary = {} # faction -> true (members seen alive+hostile)
var _ko_seen: Dictionary = {} # npc id -> true (KO counted for XP)
var _kos: int = 0
var _capture_baseline: Dictionary = {} # faction -> _kos when hostility began
var _capture_needed: Dictionary = {} # faction -> KOs needed to take turf

# P8-1 localization helper (English primary, Arabic toggle).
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

func setup(director: Node3D) -> void:
	add_to_group("localization_changed") # P8-B1 territory label relabel
	_d = director
	_rng.seed = 777001
	var cfg := ConfigFile.new()
	cfg.load(GANG_CFG)
	for f in cfg.get_value("gangs", "owned_turfs", []):
		_owned[int(f)] = true
	_spawn_financial_gang()
	for t in TERRITORIES:
		_build_territory_marker(t)
		if is_turf_owned(int(t["faction"])):
			_paint_owned_marker(int(t["faction"]))
	# P10-2B: economy/jobs/levels module (no director/scene edit).
	economy = EconomyScript.new()
	economy.name = "EconomySystem"
	add_child(economy)
	economy.setup(director)
	_d.call("_log", "gangs ready: 3 territories, owned=%s" % str(_owned.keys()))

# ---------------------------------------------------- P10-2B takeover
func is_turf_owned(faction: int) -> bool:
	return bool(_owned.get(faction, false))

func owned_turf_count() -> int:
	return _owned.size()

func ko_count() -> int:
	return _kos

## Map/HUD state for every turf (integration: colour owned gold/green).
func territory_states() -> Array:
	var out: Array = []
	for t in TERRITORIES:
		var f := int(t["faction"])
		out.append({"faction": f, "name": str(t["name_en"]),
			"centre": t["centre"], "radius": float(t["radius"]),
			"owner": "player" if is_turf_owned(f) else "gang",
			"color": Color(0.45, 1.0, 0.55) if is_turf_owned(f)
				else t["color"],
			"alive": alive_members(f), "hostile": is_hostile(f)})
	return out

func _paint_owned_marker(faction: int) -> void:
	var mk = _markers.get(faction)
	if mk == null:
		return
	var lbl = mk.get_node_or_null("TerritoryLabel")
	if lbl:
		lbl.text = "★ YOUR TURF"
		lbl.modulate = Color(0.45, 1.0, 0.55)
	for n in mk.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var m: Material = mi.material_override
		if m is StandardMaterial3D:
			var dup := (m as StandardMaterial3D).duplicate() \
				as StandardMaterial3D
			var c: Color = dup.albedo_color
			# Recolour gang-coloured dressing only (skip dark poles).
			if c.r + c.g + c.b > 0.55:
				dup.albedo_color = Color(0.30, 0.85, 0.42, c.a)
				if dup.emission_enabled:
					dup.emission = Color(0.30, 0.85, 0.42)
				mi.material_override = dup

func capture_turf(faction: int) -> bool:
	if is_turf_owned(faction):
		return false
	var tname := ""
	for t in TERRITORIES:
		if int(t["faction"]) == faction:
			tname = str(t["name_en"])
	_owned[faction] = true
	_hostile_until[faction] = 0
	var cfg := ConfigFile.new()
	cfg.load(GANG_CFG)
	cfg.set_value("gangs", "owned_turfs", _owned.keys())
	cfg.save(GANG_CFG)
	_paint_owned_marker(faction)
	turf_captured.emit(faction, tname)
	_d.call("feedback",
		"★ TURF TAKEN! %s is yours (+income, +respect)" % tname)
	_d.call("add_cash", 500, "Turf taken: " + tname)
	if economy:
		economy.call("add_xp", 150, "turf")
	_d.call("_log", "turf captured faction=%d" % faction)
	return true

func _check_takeover(player_pos: Vector3) -> void:
	# Count fresh KOs for combat XP.
	for terr in TERRITORIES:
		for npc in members(int(terr["faction"])):
			if int(npc.get("ai_state")) == 3:
				if not _ko_seen.has(npc.get_instance_id()):
					_ko_seen[npc.get_instance_id()] = true
					_kos += 1
			else:
				_ko_seen.erase(npc.get_instance_id()) # revived: can KO again
	var t := territory_at(player_pos)
	if t.is_empty():
		return
	var faction := int(t["faction"])
	if is_turf_owned(faction):
		return
	# Taken when every defender has been KO'd during this hostility
	# (members revive after knockdown, so count KOs, not bodies), or
	# when nobody is left standing.
	var needed := int(_capture_needed.get(faction, 0))
	var kos_now := _kos - int(_capture_baseline.get(faction, _kos))
	if is_hostile(faction) and (alive_members(faction) == 0
			or (needed > 0 and kos_now >= needed)):
		capture_turf(faction)

func _spawn_financial_gang() -> void:
	var crime: Node = _d.get("crime")
	for i in range(4):
		var pos := Vector3(461.0 + float(i % 2) * 16.0 - 8.0, 0.25, -76.0 + float(i / 2) * 15.0 - 7.0)
		crime.call("_spawn_faction_npc", FACTION_FINANCIAL, 0, pos)

func _build_territory_marker(t: Dictionary) -> void:
	var node := Node3D.new()
	node.name = "Territory_%d" % int(t["faction"])
	node.position = t["centre"]
	node.visible = false
	_markers[int(t["faction"])] = node
	add_child(node)
	var color: Color = t["color"]
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = float(t["radius"]) - 0.35
	tm.outer_radius = float(t["radius"])
	tm.rings = 48
	tm.ring_segments = 6
	ring.mesh = tm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, 0.55)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 1.1
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = m
	ring.position.y = 0.12
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(ring)
	var label := Label3D.new()
	label.name = "TerritoryLabel"
	label.text = _t("⚠ " + str(t.get("name_en", t["name_ar"])), "⚠ " + str(t["name_ar"]))
	label.position = Vector3(0, 7.5, 0)
	label.font_size = 80
	label.pixel_size = 0.011
	label.modulate = color
	label.outline_size = 16
	label.outline_modulate = Color(0, 0, 0, 0.9)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.visibility_range_end = 280.0
	node.add_child(label)
	_build_territory_dressing(node, t, color)

## P8-B1: gang turf you can SEE — coloured banners on poles around the
## perimeter, flags, and graffiti panels with the gang initial near the
## centre. All visibility-ranged; ~20 small meshes per territory.
func _build_territory_dressing(node: Node3D, t: Dictionary, color: Color) -> void:
	var radius := float(t["radius"])
	var banner_mat := StandardMaterial3D.new()
	banner_mat.albedo_color = color
	banner_mat.emission_enabled = true
	banner_mat.emission = color
	banner_mat.emission_energy_multiplier = 0.55
	banner_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	banner_mat.roughness = 0.85
	var dark_mat := StandardMaterial3D.new()
	dark_mat.albedo_color = Color(0.16, 0.16, 0.18)
	dark_mat.roughness = 0.7
	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.06
	pole_mesh.bottom_radius = 0.08
	pole_mesh.height = 5.6
	pole_mesh.radial_segments = 8
	var banner_mesh := QuadMesh.new()
	banner_mesh.size = Vector2(1.15, 2.6)
	var flag_mesh := QuadMesh.new()
	flag_mesh.size = Vector2(1.7, 1.0)
	for k in range(8):
		var ang := TAU * float(k) / 8.0 + 0.2
		var px := cos(ang) * (radius - 1.5)
		var pz := sin(ang) * (radius - 1.5)
		var pole := MeshInstance3D.new()
		pole.mesh = pole_mesh
		pole.material_override = dark_mat
		pole.position = Vector3(px, 2.8, pz)
		pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pole.visibility_range_end = 240.0
		node.add_child(pole)
		var banner := MeshInstance3D.new()
		banner.mesh = banner_mesh
		banner.material_override = banner_mat
		banner.position = Vector3(px, 3.9, pz)
		banner.rotation.y = -ang + PI * 0.5
		banner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		banner.visibility_range_end = 240.0
		node.add_child(banner)
		if k % 2 == 0:
			var flag := MeshInstance3D.new()
			flag.mesh = flag_mesh
			flag.material_override = banner_mat
			flag.position = Vector3(px + cos(ang) * 0.85, 5.25, pz + sin(ang) * 0.85)
			flag.rotation.y = -ang
			flag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			flag.visibility_range_end = 240.0
			node.add_child(flag)
	# Graffiti panels: dark wall slabs with gang-colour spray stripes +
	# big initial, angled around the centre like tagged barriers.
	var initial := str(t.get("name_en", "G")).substr(0, 1)
	var panel_mesh := BoxMesh.new()
	panel_mesh.size = Vector3(4.6, 2.3, 0.35)
	for k in range(3):
		var ang2 := TAU * float(k) / 3.0 + 0.7
		var panel := MeshInstance3D.new()
		panel.mesh = panel_mesh
		panel.material_override = dark_mat
		panel.position = Vector3(cos(ang2) * 9.0, 1.15, sin(ang2) * 9.0)
		panel.rotation.y = -ang2 + PI * 0.5
		panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		panel.visibility_range_end = 200.0
		node.add_child(panel)
		var spray := MeshInstance3D.new()
		var sm := QuadMesh.new()
		sm.size = Vector2(4.2, 1.9)
		spray.mesh = sm
		var spray_mat := StandardMaterial3D.new()
		spray_mat.albedo_color = Color(color.r, color.g, color.b, 0.88)
		spray_mat.emission_enabled = true
		spray_mat.emission = color
		spray_mat.emission_energy_multiplier = 0.7
		spray_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		spray_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		spray.material_override = spray_mat
		spray.position = Vector3(0, 0, -0.20)
		spray.rotation.y = PI
		spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		spray.visibility_range_end = 200.0
		panel.add_child(spray)
		var tag := Label3D.new()
		tag.text = initial
		tag.font_size = 160
		tag.pixel_size = 0.011
		tag.modulate = Color.WHITE
		tag.outline_size = 18
		tag.outline_modulate = Color(0, 0, 0, 0.85)
		tag.position = Vector3(0, 0.1, -0.26)
		tag.rotation.y = PI
		tag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tag.visibility_range_end = 200.0
		panel.add_child(tag)

## P8-B1: language toggled — relabel territory signs.
func refresh() -> void:
	for terr in TERRITORIES:
		var mk = _markers.get(int(terr["faction"]))
		if mk != null:
			var lbl = mk.get_node_or_null("TerritoryLabel")
			if lbl:
				lbl.text = _t("⚠ " + str(terr.get("name_en", terr["name_ar"])),
					"⚠ " + str(terr["name_ar"]))

func territory_at(pos: Vector3) -> Dictionary:
	for t in TERRITORIES:
		var c: Vector3 = t["centre"]
		if Vector2(pos.x - c.x, pos.z - c.z).length() <= float(t["radius"]):
			return t
	return {}

func is_hostile(faction: int) -> bool:
	return int(_hostile_until.get(faction, 0)) > Time.get_ticks_msec()

func make_hostile(faction: int, reason_ar: String, seconds: float = 45.0) -> void:
	if is_turf_owned(faction):
		return # P10-2B: your turf never turns on you
	var was := is_hostile(faction)
	if not was:
		_capture_baseline[faction] = _kos
		_capture_needed[faction] = maxi(members(faction).size(), 1)
	_hostile_until[faction] = Time.get_ticks_msec() + int(seconds * 1000.0)
	var crime: Node = _d.get("crime")
	for npc in crime.get("_npcs"):
		if is_instance_valid(npc) and int(npc.get("faction")) == faction \
				and int(npc.get("ai_state")) == 0:
			npc.set("ai_state", 2) # ATTACK
			npc.set("speed", 3.9)
	if not was:
		_d.call("feedback", reason_ar)
		_d.call("_log", "gang %d hostile: %s" % [faction, reason_ar])

func on_member_attacked(npc) -> void:
	var faction := int(npc.get("faction"))
	if faction in [FACTION_EASTSIDE, FACTION_HARBOR, FACTION_FINANCIAL]:
		make_hostile(faction, _t("The gang attacks to defend its own!", ""))

func on_gunshot(pos: Vector3) -> void:
	var t := territory_at(pos)
	if not t.is_empty():
		make_hostile(int(t["faction"]), _t("You fired in gang turf!", ""))

## Mission support: count living members of a faction near a centre.
func alive_members(faction: int) -> int:
	var n := 0
	for npc in (_d.get("crime") as Node).get("_npcs"):
		if is_instance_valid(npc) and int(npc.get("faction")) == faction \
				and int(npc.get("ai_state")) != 3:
			n += 1
	return n

func members(faction: int) -> Array:
	var out: Array = []
	for npc in (_d.get("crime") as Node).get("_npcs"):
		if is_instance_valid(npc) and int(npc.get("faction")) == faction:
			out.append(npc)
	return out

var _cap_done: Dictionary = {}

## Coloured cap so faction identity survives the Nathan skeletal LOD
## (which hides the coloured capsule).
func _ensure_caps() -> void:
	var colors := {FACTION_EASTSIDE: Color(0.85, 0.15, 0.15),
		FACTION_HARBOR: Color(0.10, 0.70, 0.65), FACTION_FINANCIAL: Color(0.60, 0.25, 0.90)}
	for faction in colors.keys():
		for npc in members(faction):
			var id: int = npc.get_instance_id()
			if _cap_done.has(id):
				continue
			_cap_done[id] = true
			# P8-5: domed gang cap + brim (was a floating slab box with
			# no visibility range, left behind when the body LOD hid).
			var m := StandardMaterial3D.new()
			m.albedo_color = colors[faction]
			m.emission_enabled = true
			m.emission = colors[faction]
			m.emission_energy_multiplier = 0.35
			var dome := SphereMesh.new()
			dome.radius = 0.150
			dome.height = 0.20
			dome.radial_segments = 14
			dome.rings = 7
			var cap := MeshInstance3D.new()
			cap.mesh = dome
			cap.material_override = m
			cap.position = Vector3(0, 1.71, 0)
			cap.scale = Vector3(1.0, 0.78, 1.05)
			cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			cap.visibility_range_end = 90.0
			(npc as Node3D).add_child(cap)
			var brim_m := CylinderMesh.new()
			brim_m.top_radius = 0.13
			brim_m.bottom_radius = 0.13
			brim_m.height = 0.018
			brim_m.radial_segments = 14
			var brim := MeshInstance3D.new()
			brim.mesh = brim_m
			brim.material_override = m
			brim.position = Vector3(0, 1.68, -0.15)
			brim.scale = Vector3(1.15, 1.0, 1.5)
			brim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			brim.visibility_range_end = 90.0
			(npc as Node3D).add_child(brim)
			# P8-B1 gang colours on the torso too (front+back vest
			# panels), so members read as a gang from any angle.
			for vz in [-0.21, 0.21]:
				var vest_mesh := BoxMesh.new()
				vest_mesh.size = Vector3(0.46, 0.62, 0.05)
				var vest := MeshInstance3D.new()
				vest.mesh = vest_mesh
				vest.material_override = m
				vest.position = Vector3(0, 1.18, vz)
				vest.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				vest.visibility_range_end = 90.0
				(npc as Node3D).add_child(vest)

func _process(delta: float) -> void:
	if _d == null:
		return
	_ensure_caps()
	_tick -= delta
	var player_pos: Vector3 = _d.call("player_pos")
	# Territory presence rules (checked at 4 Hz).
	if _tick <= 0.0:
		_tick = 0.25
		for terr0 in TERRITORIES:
			var mk = _markers.get(int(terr0["faction"]))
			if mk != null:
				mk.visible = player_pos.distance_to(terr0["centre"]) < 280.0 # P8-B1 seen from afar
		_check_takeover(player_pos) # P10-2B
		var t := territory_at(player_pos)
		for terr in TERRITORIES:
			var faction := int(terr["faction"])
			if not t.is_empty() and int(t["faction"]) == faction \
					and not is_turf_owned(faction):
				if not bool(_entered.get(faction, false)):
					_entered[faction] = true
					_d.call("feedback", _t("⚠ %s — gang turf. They are watching you.",
						"⚠ %s — . .") % _t(str(terr.get("name_en", terr["name_ar"])), str(terr["name_ar"])))
				_linger[faction] = float(_linger.get(faction, 0.0)) + 0.25
				if bool(_d.call("is_armed")) and float(_linger[faction]) > 0.8:
					make_hostile(faction, _t("You entered gang turf armed!", ""))
				elif float(_linger[faction]) > LINGER_SECONDS:
					make_hostile(faction, _t("The gang wants you out of its turf!", ""))
				elif float(_linger[faction]) > 1.8 and not bool(_warned.get(faction, false)):
					_warned[faction] = true
					_d.call("feedback", _t("You are in %s — leave before they turn hostile", "%s") % _t(str(terr.get("name_en", terr["name_ar"])), str(terr["name_ar"])))
			else:
				_linger[faction] = 0.0
				_warned[faction] = false
				_entered[faction] = false
		# Cool-down: hostile gang far from the player stands down.
		for terr in TERRITORIES:
			var faction2 := int(terr["faction"])
			if is_hostile(faction2):
				var c: Vector3 = terr["centre"]
				if Vector2(player_pos.x - c.x, player_pos.z - c.z).length() > float(terr["radius"]) + 55.0:
					_hostile_until[faction2] = 0
					for npc in members(faction2):
						if int(npc.get("ai_state")) == 2:
							npc.set("ai_state", 0)
							npc.set("speed", 2.6)
					_d.call("_log", "gang %d cooled down" % faction2)
	_update_shooters(delta, player_pos)

## Hostile gang members shoot at mid range (capped shooters, low
## accuracy, tracer through the weapon rig pools). Melee range is
## handled by the crime system's ATTACK state.
func _update_shooters(delta: float, player_pos: Vector3) -> void:
	var shooters := 0
	for terr in TERRITORIES:
		var faction := int(terr["faction"])
		if not is_hostile(faction):
			continue
		for npc in members(faction):
			if shooters >= MAX_SHOOTERS:
				return
			if int(npc.get("ai_state")) != 2:
				continue
			var node := npc as Node3D
			var dist := node.global_position.distance_to(player_pos)
			# Program 9 WS1 (no fighting): shooters engaged from 4 m,
			# so a hostile gang mostly shot and rarely brawled. Inside
			# 9 m they close and fight hand-to-hand instead.
			if dist < 9.0 or dist > 34.0:
				continue
			shooters += 1
			var id: int = npc.get_instance_id()
			_ensure_gun_prop(npc)
			_shoot_cd[id] = float(_shoot_cd.get(id, _rng.randf_range(0.4, 1.2))) - delta
			if float(_shoot_cd[id]) <= 0.0:
				_shoot_cd[id] = _rng.randf_range(1.1, 1.9)
				_fire_at_player(node, player_pos)

func _ensure_gun_prop(npc) -> void:
	var id: int = npc.get_instance_id()
	if _gun_props.has(id) and is_instance_valid(_gun_props[id]):
		(_gun_props[id] as MeshInstance3D).visible = true
		return
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.05, 0.07, 0.24)
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.08, 0.08, 0.10)
	mi.material_override = m
	mi.position = Vector3(0.38, 1.32, -0.28)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(npc as Node3D).add_child(mi)
	_gun_props[id] = mi

func _fire_at_player(from_node: Node3D, player_pos: Vector3) -> void:
	var from_pos := from_node.global_position + Vector3(0, 1.35, 0)
	var target := player_pos + Vector3(0, 1.15, 0)
	# Accuracy falls with player speed; cover is the player's friend.
	var speed: float = _d.call("player_speed")
	var hit_chance := clampf(0.42 - speed * 0.045, 0.08, 0.42)
	var hit := _rng.randf() < hit_chance and bool(_d.call("on_foot"))
	var end_pos := target if hit else target + Vector3(
		_rng.randf_range(-1.6, 1.6), _rng.randf_range(-0.5, 0.9), _rng.randf_range(-1.6, 1.6))
	var rig: Node = _d.get("rig")
	if rig:
		rig.call("spawn_tracer", from_pos, end_pos)
		rig.call("spawn_impact", end_pos, Vector3.UP)
	_d.call("snd_gunshot", 1)
	if hit:
		_d.call("damage_player", _rng.randf_range(5.0, 9.0), "gang")
	_d.call("_log", "gang shot hit=%s" % str(hit))
