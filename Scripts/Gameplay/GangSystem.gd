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
	{"faction": FACTION_EASTSIDE, "name_ar": "حي العصابة الحمراء", "centre": Vector3(369, 0, -32), "radius": 30.0, "color": Color(0.90, 0.22, 0.22)},
	{"faction": FACTION_HARBOR, "name_ar": "حي عصابة الميناء", "centre": Vector3(847, 0, -331), "radius": 30.0, "color": Color(0.20, 0.85, 0.78)},
	{"faction": FACTION_FINANCIAL, "name_ar": "حي العصابة البنفسجية", "centre": Vector3(461, 0, -76), "radius": 30.0, "color": Color(0.72, 0.38, 1.0)},
]
const LINGER_SECONDS := 6.0
const MAX_SHOOTERS := 4

var _d: Node3D = null # director
var _rng := RandomNumberGenerator.new()
var _hostile_until: Dictionary = {} # faction -> msec
var _linger: Dictionary = {} # faction -> seconds inside
var _warned: Dictionary = {}
var _shoot_cd: Dictionary = {} # npc instance id -> seconds
var _gun_props: Dictionary = {} # npc instance id -> MeshInstance3D
var _tick: float = 0.0
var _markers: Dictionary = {}

func setup(director: Node3D) -> void:
	_d = director
	_rng.seed = 777001
	_spawn_financial_gang()
	for t in TERRITORIES:
		_build_territory_marker(t)
	_d.call("_log", "gangs ready: 3 territories")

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
	label.text = str(t["name_ar"])
	label.position = Vector3(0, 6.5, 0)
	label.font_size = 64
	label.pixel_size = 0.010
	label.modulate = color
	label.outline_size = 14
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	node.add_child(label)

func territory_at(pos: Vector3) -> Dictionary:
	for t in TERRITORIES:
		var c: Vector3 = t["centre"]
		if Vector2(pos.x - c.x, pos.z - c.z).length() <= float(t["radius"]):
			return t
	return {}

func is_hostile(faction: int) -> bool:
	return int(_hostile_until.get(faction, 0)) > Time.get_ticks_msec()

func make_hostile(faction: int, reason_ar: String, seconds: float = 45.0) -> void:
	var was := is_hostile(faction)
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
		make_hostile(faction, "العصابة تهاجمك دفاعاً عن صاحبها!")

func on_gunshot(pos: Vector3) -> void:
	var t := territory_at(pos)
	if not t.is_empty():
		make_hostile(int(t["faction"]), "أطلقت النار في حي العصابة!")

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
			var cap := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.36, 0.13, 0.36)
			cap.mesh = bm
			var m := StandardMaterial3D.new()
			m.albedo_color = colors[faction]
			m.emission_enabled = true
			m.emission = colors[faction]
			m.emission_energy_multiplier = 0.55
			cap.material_override = m
			cap.position = Vector3(0, 1.88, 0)
			cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			(npc as Node3D).add_child(cap)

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
				mk.visible = player_pos.distance_to(terr0["centre"]) < 130.0
		var t := territory_at(player_pos)
		for terr in TERRITORIES:
			var faction := int(terr["faction"])
			if not t.is_empty() and int(t["faction"]) == faction:
				_linger[faction] = float(_linger.get(faction, 0.0)) + 0.25
				if bool(_d.call("is_armed")) and float(_linger[faction]) > 1.5:
					make_hostile(faction, "دخلت حي العصابة مسلحاً!")
				elif float(_linger[faction]) > LINGER_SECONDS:
					make_hostile(faction, "العصابة لا تريدك في حيها!")
				elif float(_linger[faction]) > 2.5 and not bool(_warned.get(faction, false)):
					_warned[faction] = true
					_d.call("feedback", "أنت في %s — غادر قبل أن يغضبوا" % str(terr["name_ar"]))
			else:
				_linger[faction] = 0.0
				_warned[faction] = false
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
			if dist < 4.0 or dist > 34.0:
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
