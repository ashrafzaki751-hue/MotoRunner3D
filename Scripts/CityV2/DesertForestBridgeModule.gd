extends Node3D

## FIX WS-D — Desert Canyon Adventure Loop + Pinewood Forest +
## Pinewood River Bridge (new self-contained module, spawned by
## CoastalTestRoot next to ProIdeas; no scene edit).
##
## Ashraf's spec: mountains on BOTH sides of the desert road, road
## sometimes straight, sometimes curved, sometimes winding /
## serpentine — a varied adventure. The loop:
##   Desert Highway straight (existing, now mountain-flanked)
##   -> turn east at the z=1900 crossover onto Canyon Road
##   (sweeping curves, climbing)
##   -> Serpentine Pass switchbacks to a summit overlook
##   -> Pinewood River Bridge (cable-stayed, over a river gorge)
##   -> Pinewood Forest (dense varied trees, trails, clearings,
##      pond, ranger cabin, deer/birds) with a loop road.
## A touch-started timed race ("Desert Canyon Grand Tour") runs
## checkpoints through every section type; HUD timer/best, GPS
## quick buttons from spawn, map pins in MapSystem, road lines in
## WorldExpansionData.map_lines() so GPS routes along the loop.
##
## Performance: distance-streamed chunks (build 1 per check, free
## beyond radius), batched SurfaceTool per material, trees as
## MultiMesh (3 species), NO new textures/models — reuses the
## project's already-resident CC0 asphalt/rock/grass/leaf/bark
## textures, so residency adds geometry only, nothing at spawn.

const SAVE_PATH := "user://motorunner_wsd.cfg"
const RACE_START := Vector3(-760, 0, 860)
const RACE_CPS: Array[Vector3] = [
	Vector3(-760, 0, 1150), Vector3(-760, 0, 1550),
	Vector3(-725, 0, 1900), Vector3(-500, 3, 1938),
	Vector3(-250, 14, 1715), Vector3(20, 24, 1780),
	Vector3(120, 28, 1770), Vector3(350, 18, 1560),
	Vector3(650, 0, 1560),
]
const CP_NAMES := ["Straight", "Gas Station Straight", "Canyon Turnoff",
	"Sweeping Curve", "Canyon Climb", "Serpentine", "Summit Overlook",
	"River Bridge", "Forest Finish"]
# Canyon + serpentine + bridge + forest-descent centreline control
# points (x, elevation, z). Catmull-Rom sampled in _spline().
const LOOP_CTRL: Array[Vector3] = [
	Vector3(-770, 0, 1900), Vector3(-680, 0, 1902),
	Vector3(-590, 1, 1922), Vector3(-500, 3, 1938),
	Vector3(-415, 5, 1912), Vector3(-345, 8, 1855),
	Vector3(-290, 11, 1785), Vector3(-250, 14, 1715),
	Vector3(-165, 18, 1785), Vector3(-95, 21, 1710),
	Vector3(-20, 24, 1780), Vector3(55, 27, 1715),
	Vector3(120, 28, 1770), Vector3(170, 25, 1685),
	Vector3(205, 21, 1605), Vector3(240, 19, 1560),
	Vector3(350, 18, 1560), Vector3(460, 16.5, 1560),
	Vector3(540, 14, 1560), Vector3(600, 8, 1560),
	Vector3(645, 2, 1560), Vector3(665, 0, 1560),
]

var _hero: Node3D = null
var _hero_state: Node = null
var _director: Node = null
var _hud: Node = null
var _gps_btns: Array = [] # INTEGRATION: hidden in menu/intro
var _mats: Dictionary = {}
var _chunks: Dictionary = {}
var _built: Dictionary = {}
var _check_t := 0.0
var streaming_enabled := true
var _time := 0.0
var _detail := 1.0
var _cfg := ConfigFile.new()
var _birds: Array = []
var _butterflies: Array = []

# Race state
var _race_state := "" # "", countdown, running, finished
var _race_t := 0.0
var _countdown := 0.0
var _cp := 0
var _finish_t := 0.0
var _rings: Array = []
var _race_label: Label = null
var _flash_label: Label = null
var _flash_t := 0.0
var _start_btn: Button = null
var _trap_armed := true

const C_ROCK_A := Color(0.62, 0.48, 0.34)
const C_ROCK_B := Color(0.72, 0.52, 0.36)
const C_ROCK_C := Color(0.55, 0.46, 0.42)
const C_SAND := Color(0.66, 0.52, 0.32)
const C_SCRUB := Color(0.45, 0.48, 0.28)
const C_GRASS := Color(0.22, 0.38, 0.18) # PROF17 wsC
const C_GRASS_D := Color(0.16, 0.30, 0.14) # PROF17 wsC
const C_DIRT := Color(0.52, 0.42, 0.28)
const C_WHITE := Color(0.95, 0.96, 0.97)
const C_YELLOW := Color(0.98, 0.78, 0.18)
const C_STEEL := Color(0.42, 0.46, 0.50)
const C_RAIL := Color(0.75, 0.78, 0.82)
const C_TEAL := Color(0.05, 0.55, 0.62)
const C_RED := Color(0.72, 0.18, 0.16)
const C_WOOD := Color(0.48, 0.34, 0.20)
const C_WOOD_D := Color(0.36, 0.25, 0.15)

func setup(hero: Node3D, hero_state: Node, director: Node,
		hud: Node) -> void:
	_hero = hero
	_hero_state = hero_state
	_director = director
	_hud = hud
	_cfg.load(SAVE_PATH)
	_init_materials()
	_define_chunks()
	_build_hud()
	add_to_group("wsd_adventure")

func race_state() -> String:
	return _race_state

func race_info() -> Dictionary:
	return {"state": _race_state, "time": _race_t, "checkpoint": _cp,
		"checkpoints": RACE_CPS.size(),
		"best": float(_cfg.get_value("race", "best", 0.0))}

func built_chunk_ids() -> Array:
	var ids := _built.keys()
	ids.sort()
	return ids

# ============================================================ materials
func _init_materials() -> void:
	var vc := StandardMaterial3D.new()
	vc.vertex_color_use_as_albedo = true
	vc.albedo_texture = load("res://Assets/City/Realistic/wall_detail.png")
	vc.uv1_triplanar = true
	vc.uv1_world_triplanar = true
	vc.uv1_scale = Vector3(0.35, 0.35, 0.35)
	vc.roughness = 0.92
	_mats["vc"] = vc
	var rock := StandardMaterial3D.new()
	rock.vertex_color_use_as_albedo = true
	rock.albedo_texture = load("res://Assets/Environment/rock_albedo.png")
	rock.normal_enabled = true
	rock.normal_texture = load("res://Assets/Environment/rock_normal.png")
	rock.normal_scale = 0.8
	rock.uv1_triplanar = true
	rock.uv1_world_triplanar = true
	rock.uv1_scale = Vector3(0.22, 0.22, 0.22)
	rock.roughness = 0.96
	_mats["rock"] = rock
	var grass := StandardMaterial3D.new()
	grass.vertex_color_use_as_albedo = true
	grass.albedo_texture = load("res://Assets/Nature/Phase9/leafy_grass_diff_512.jpg") # PHASE9 ready CC0
	grass.normal_enabled = true
	grass.normal_texture = load("res://Assets/Nature/Phase9/leafy_grass_nor_512.jpg")
	grass.normal_scale = 0.5
	grass.uv1_triplanar = true
	grass.uv1_world_triplanar = true
	grass.uv1_scale = Vector3(0.16, 0.16, 0.16)
	grass.roughness = 0.97
	_mats["grass"] = grass
	var sand := StandardMaterial3D.new()
	sand.vertex_color_use_as_albedo = true
	sand.albedo_texture = load("res://Assets/Nature/Phase9/coast_sand_diff_512.jpg") # PHASE9 ready CC0
	sand.uv1_triplanar = true
	sand.uv1_world_triplanar = true
	sand.uv1_scale = Vector3(0.06, 0.06, 0.06)
	sand.roughness = 0.97
	_mats["sand"] = sand
	var asphalt := StandardMaterial3D.new()
	asphalt.albedo_texture = load("res://Assets/City/Realistic/asphalt_albedo.png")
	asphalt.albedo_color = Color(0.94, 0.96, 0.99)
	asphalt.normal_enabled = true
	asphalt.normal_texture = load("res://Assets/City/Realistic/asphalt_normal.png")
	asphalt.normal_scale = 0.7
	asphalt.roughness = 0.94
	asphalt.set("texture_repeat", 1)
	_mats["asphalt"] = asphalt
	var bark := StandardMaterial3D.new()
	bark.vertex_color_use_as_albedo = true
	bark.albedo_texture = load("res://Assets/Environment/palm_bark_albedo.png")
	bark.uv1_triplanar = true
	bark.uv1_world_triplanar = true
	bark.uv1_scale = Vector3(0.55, 0.55, 0.55)
	bark.roughness = 0.94
	_mats["bark"] = bark
	var leaf := StandardMaterial3D.new()
	leaf.vertex_color_use_as_albedo = true
	leaf.albedo_texture = load("res://Assets/CityV2/Textures/city_leaf_cutout_albedo.png")
	leaf.alpha_scissor_threshold = 0.34
	leaf.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	leaf.cull_mode = BaseMaterial3D.CULL_DISABLED
	leaf.roughness = 0.9
	_mats["leaf"] = leaf
	var water := StandardMaterial3D.new()
	water.albedo_color = Color(0.10, 0.42, 0.62, 0.88)
	water.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water.metallic = 0.35
	water.roughness = 0.18
	water.emission_enabled = true
	water.emission = Color(0.05, 0.22, 0.34)
	water.emission_energy_multiplier = 0.35
	_mats["water"] = water
	var led := StandardMaterial3D.new()
	led.albedo_color = Color(1.0, 0.97, 0.88)
	led.emission_enabled = true
	led.emission = Color(1.0, 0.95, 0.82)
	led.emission_energy_multiplier = 1.1
	_mats["led"] = led

# ============================================================ HUD
func _hud_btn(name: String, text: String, rect: Rect2,
		col: Color) -> Button:
	var b := Button.new()
	b.name = name
	b.text = text
	b.position = rect.position
	b.size = rect.size
	b.add_theme_font_size_override("font_size", 15)
	b.add_theme_color_override("font_color", Color.WHITE)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(col.r, col.g, col.b, 0.82)
	sb.border_color = Color(1, 1, 1, 0.55)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	b.add_theme_stylebox_override("normal", sb)
	var sb2 := sb.duplicate() as StyleBoxFlat
	sb2.bg_color = Color(col.r, col.g, col.b, 1.0)
	b.add_theme_stylebox_override("pressed", sb2)
	b.add_theme_stylebox_override("hover", sb2)
	b.focus_mode = Control.FOCUS_NONE
	_hud.add_child(b)
	return b

func _build_hud() -> void:
	if _hud == null:
		return
	# GPS quick buttons under the minimap: the three destinations
	# Ashraf asked for, one tap from spawn, route drawn by MapSystem.
	var gps_defs := [
		["WsDGpsDesertBtn", "GPS ▸ DESERT RACE", RACE_START,
			"Desert Canyon Race", Color(0.85, 0.45, 0.10)],
		["WsDGpsForestBtn", "GPS ▸ FOREST", Vector3(650, 0, 1560),
			"Pinewood Forest", Color(0.12, 0.48, 0.22)],
		["WsDGpsBridgeBtn", "GPS ▸ BRIDGE", Vector3(350, 18, 1560),
			"Pinewood River Bridge", Color(0.10, 0.42, 0.68)],
	]
	var y := 270.0 # below minimap + Map/Pause row (WS-C HUD)
	for d in gps_defs:
		var pos: Vector3 = d[2]
		var label: String = d[3]
		var b := _hud_btn(d[0], d[1], Rect2(14, y, 198, 36), d[4])
		b.visible = false
		_gps_btns.append(b)
		b.pressed.connect(func() -> void: _set_gps(pos, label))
		y += 42.0
	_race_label = Label.new()
	_race_label.name = "WsDRaceLabel"
	_race_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_race_label.offset_left = -470
	_race_label.offset_right = 470
	_race_label.offset_top = 80
	_race_label.offset_bottom = 108
	_race_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_race_label.add_theme_font_size_override("font_size", 19)
	_race_label.add_theme_color_override("font_color",
		Color(1.0, 0.88, 0.45))
	_race_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_race_label.add_theme_constant_override("outline_size", 7)
	_race_label.visible = false
	_hud.add_child(_race_label)
	_flash_label = Label.new()
	_flash_label.name = "WsDFlashLabel"
	_flash_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_flash_label.offset_left = -470
	_flash_label.offset_right = 470
	_flash_label.offset_top = 112
	_flash_label.offset_bottom = 140
	_flash_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_flash_label.add_theme_font_size_override("font_size", 17)
	_flash_label.add_theme_color_override("font_color",
		Color(0.55, 0.95, 1.0))
	_flash_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_flash_label.add_theme_constant_override("outline_size", 7)
	_flash_label.visible = false
	_hud.add_child(_flash_label)
	_start_btn = _hud_btn("WsDRaceStartBtn",
		"🏁 START DESERT RACE", Rect2(-150, -252, 300, 52),
		Color(0.85, 0.45, 0.10))
	_start_btn.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_start_btn.offset_left = -150
	_start_btn.offset_right = 150
	_start_btn.offset_top = -252
	_start_btn.offset_bottom = -200
	_start_btn.add_theme_font_size_override("font_size", 19)
	_start_btn.visible = false
	_start_btn.pressed.connect(func() -> void: try_start_race())

func _set_gps(pos: Vector3, label: String) -> void:
	var ms = get_tree().get_first_node_in_group("map_system")
	if ms and ms.has_method("set_gps"):
		ms.call("set_gps", pos, label)
	elif _director:
		_director.call("feedback", "GPS: " + label)

func _flash(msg: String) -> void:
	if _flash_label:
		_flash_label.text = msg
		_flash_label.visible = true
	_flash_t = 3.2

func _feedback(msg: String) -> void:
	if _director:
		_director.call("feedback", msg)

# ============================================================ focus
func _focus_pos() -> Vector3:
	if _hero_state:
		var state := int(_hero_state.get("state"))
		if state == 2 and is_instance_valid(_hero_state.get("active_car")):
			return (_hero_state.get("active_car") as Node3D).global_position
		if state == 6 and is_instance_valid(_hero_state.get("boat")):
			return (_hero_state.get("boat") as Node3D).global_position
		if state == 1 and is_instance_valid(_hero_state.get("bike")):
			return (_hero_state.get("bike") as Node3D).global_position
	return _hero.global_position if _hero else Vector3.ZERO

func _in_vehicle() -> bool:
	return _hero_state != null \
		and int(_hero_state.get("state")) in [1, 2, 5]

func _vehicle_speed_kmh() -> float:
	if _hero_state == null:
		return 0.0
	var state := int(_hero_state.get("state"))
	var v: Node = null
	if state == 2:
		v = _hero_state.get("active_car")
	elif state == 1:
		v = _hero_state.get("bike")
	if v and is_instance_valid(v) and "current_speed" in v:
		return absf(float(v.get("current_speed"))) * 3.6
	return 0.0

func _quality_detail() -> float:
	var s := get_tree().get_first_node_in_group("settings") \
		if is_inside_tree() else null
	if s != null and "current_level" in s:
		match int(s.current_level):
			0: return 0.55
			2: return 1.25
	return 1.0

# ============================================================ chunks
func _define_chunks() -> void:
	var defs := [
		["race_start", Vector3(-750, 0, 1000), 820.0, 1020.0],
		["mtn_north", Vector3(-750, 0, 1250), 980.0, 1180.0],
		["mtn_south", Vector3(-750, 0, 2300), 980.0, 1180.0],
		["canyon", Vector3(-470, 0, 1880), 850.0, 1050.0],
		["serpentine", Vector3(-30, 0, 1760), 850.0, 1050.0],
		["bridge", Vector3(370, 0, 1560), 920.0, 1120.0],
		["forest_west", Vector3(720, 0, 1380), 880.0, 1080.0],
		["forest_east", Vector3(760, 0, 1880), 880.0, 1080.0],
	]
	for d in defs:
		_chunks[d[0]] = {"centre": d[1], "build_r": d[2],
			"free_r": d[3]}

func _process(delta: float) -> void:
	_time += delta
	if _hero == null:
		return
	_check_t -= delta
	if streaming_enabled and _check_t <= 0.0:
		_check_t = 0.4
		_update_streaming()
	# INTEGRATION FIX: GPS quick buttons belong to gameplay only;
	# they were visible over the main menu and cinematic intro.
	var flow := get_tree().get_first_node_in_group("game_flow_ui")
	var in_game := flow != null and bool(flow.get("game_started"))
	for gb in _gps_btns:
		(gb as Button).visible = in_game
	_race_tick(delta)
	_animate_wildlife(delta)
	if _flash_t > 0.0:
		_flash_t -= delta
		if _flash_t <= 0.0 and _flash_label:
			_flash_label.visible = false
	# Start button: near the gantry, in a vehicle, not racing.
	if _start_btn:
		_start_btn.visible = _race_state == "" and _in_vehicle() \
			and _focus_pos().distance_to(RACE_START) < 55.0
	# Speed trap on the straight (southbound, z=1300).
	var f := _focus_pos()
	if _trap_armed and _in_vehicle() and f.x < -700.0 and f.x > -800.0 \
			and f.z > 1300.0 and f.z < 1340.0:
		_trap_armed = false
		var kmh := _vehicle_speed_kmh()
		if kmh > 40.0:
			var best := float(_cfg.get_value("race", "trap_best", 0.0))
			var is_best := kmh > best
			if is_best:
				_cfg.set_value("race", "trap_best", kmh)
				_cfg.save(SAVE_PATH)
			_flash("⚡ SPEED TRAP  %d km/h%s" % [int(kmh),
				"  (BEST!)" if is_best else ""])
	elif f.z < 1200.0 or f.z > 1500.0:
		_trap_armed = true

func _update_streaming() -> void:
	var focus := _focus_pos()
	for id in _built.keys():
		var c: Dictionary = _chunks[id]
		if Vector2(focus.x - c.centre.x,
				focus.z - c.centre.z).length() > c.free_r:
			(_built[id] as Node).queue_free()
			_built.erase(id)
	var best := ""
	var best_d := 1.0e9
	for id in _chunks.keys():
		if _built.has(id):
			continue
		var c: Dictionary = _chunks[id]
		var d := Vector2(focus.x - c.centre.x,
			focus.z - c.centre.z).length()
		if d <= c.build_r and d < best_d:
			best = id
			best_d = d
	if best != "":
		_build_chunk(best)

func force_build_all() -> void:
	for id in _chunks.keys():
		if not _built.has(id):
			_build_chunk(id)

func _build_chunk(id: String) -> void:
	_detail = _quality_detail()
	var b := {"batches": {}, "colliders": [], "deck": []}
	var node := Node3D.new()
	node.name = "WsD_" + id
	match id:
		"race_start": _chunk_race_start(b, node)
		"mtn_north": _chunk_mtn_north(b, node)
		"mtn_south": _chunk_mtn_south(b, node)
		"canyon": _chunk_canyon(b, node)
		"serpentine": _chunk_serpentine(b, node)
		"bridge": _chunk_bridge(b, node)
		"forest_west": _chunk_forest(b, node, true)
		"forest_east": _chunk_forest(b, node, false)
	_commit(b, node)
	add_child(node)
	_built[id] = node

const VIS := {"vc": 1100.0, "rock": 1250.0, "grass": 1100.0,
	"sand": 1150.0, "asphalt": 950.0, "bark": 620.0, "leaf": 560.0,
	"water": 1100.0, "led": 500.0}

func _commit(b: Dictionary, node: Node3D) -> void:
	var vis_scale := 0.8 if _detail < 0.8 else 1.0
	for batch_name in b.batches.keys():
		var st: SurfaceTool = b.batches[batch_name]
		var mesh := st.commit()
		if mesh == null:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Batch_" + batch_name
		mi.mesh = mesh
		mi.material_override = _mats[batch_name]
		mi.visibility_range_end = float(VIS[batch_name]) * vis_scale
		mi.visibility_range_end_margin = 80.0
		mi.visibility_range_fade_mode = \
			GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if batch_name in ["asphalt", "sand", "grass", "water", "led"]:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.custom_aabb = AABB(Vector3(-1900, -30, -400),
			Vector3(3400, 220, 3400))
		node.add_child(mi)
	for pair in [["deck", true], ["colliders", false]]:
		var list: Array = b[pair[0]]
		if list.is_empty():
			continue
		var body := StaticBody3D.new()
		body.name = "WsDDeckCol" if pair[1] else "WsDSolidCol"
		if pair[1]:
			body.add_to_group("cam_passthrough")
		for col in list:
			var cs := CollisionShape3D.new()
			var shape := BoxShape3D.new()
			shape.size = col[1]
			cs.shape = shape
			cs.transform = col[0]
			body.add_child(cs)
		node.add_child(body)

# ============================================================ batch helpers
func _st(b: Dictionary, batch: String) -> SurfaceTool:
	if not b.batches.has(batch):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_color(Color.WHITE)
		b.batches[batch] = st
	return b.batches[batch]

func _tri(st: SurfaceTool, a: Vector3, bb: Vector3, c: Vector3,
		col: Color) -> void:
	var n := (bb - a).cross(c - a)
	n = n.normalized() if n.length() > 0.0001 else Vector3.UP
	st.set_normal(n)
	st.set_color(col)
	st.set_uv(Vector2(a.x, a.z) * 0.05)
	st.add_vertex(a)
	st.set_uv(Vector2(bb.x, bb.z) * 0.05)
	st.add_vertex(bb)
	st.set_uv(Vector2(c.x, c.z) * 0.05)
	st.add_vertex(c)

func _quad(st: SurfaceTool, a: Vector3, bb: Vector3, c: Vector3,
		d: Vector3, col: Color) -> void:
	# a-b-c-d around the quad.
	_tri(st, a, bb, c, col)
	_tri(st, a, c, d, col)

func _quad_uv(st: SurfaceTool, a: Vector3, bb: Vector3, c: Vector3,
		d: Vector3, col: Color, uvs: Array) -> void:
	var n := (bb - a).cross(c - a)
	n = n.normalized() if n.length() > 0.0001 else Vector3.UP
	st.set_normal(n)
	st.set_color(col)
	for idx in [0, 1, 2, 0, 2, 3]:
		st.set_uv(uvs[idx])
		st.add_vertex([a, bb, c, d][idx])

func _box(b: Dictionary, batch: String, centre: Vector3,
		size: Vector3, col: Color, yaw_deg := 0.0) -> void:
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var xf := Transform3D(basis, centre)
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var faces := [
		[Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz),
			Vector3(hx, hy, hz), Vector3(-hx, hy, hz)],
		[Vector3(hx, -hy, -hz), Vector3(-hx, -hy, -hz),
			Vector3(-hx, hy, -hz), Vector3(hx, hy, -hz)],
		[Vector3(hx, -hy, hz), Vector3(hx, -hy, -hz),
			Vector3(hx, hy, -hz), Vector3(hx, hy, hz)],
		[Vector3(-hx, -hy, -hz), Vector3(-hx, -hy, hz),
			Vector3(-hx, hy, hz), Vector3(-hx, hy, -hz)],
		[Vector3(-hx, hy, hz), Vector3(hx, hy, hz),
			Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz)],
		[Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz),
			Vector3(hx, -hy, hz), Vector3(-hx, -hy, hz)],
	]
	var st := _st(b, batch)
	for f in faces:
		_quad(st, xf * f[0], xf * f[1], xf * f[2], xf * f[3], col)

func _beam(b: Dictionary, batch: String, a: Vector3, c: Vector3,
		thick: float, col: Color) -> void:
	var mid := (a + c) * 0.5
	var dir := c - a
	var length := dir.length()
	if length < 0.01:
		return
	var basis := Basis.looking_at(dir.normalized(), Vector3.UP) \
		if absf(dir.normalized().dot(Vector3.UP)) < 0.95 \
		else Basis(Vector3.RIGHT, PI * 0.5)
	var xf := Transform3D(basis, mid)
	var hx := thick * 0.5
	var hy := thick * 0.5
	var hz := length * 0.5
	var st := _st(b, batch)
	var corners := [
		Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz),
		Vector3(hx, hy, hz), Vector3(-hx, hy, hz),
		Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz),
		Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz)]
	var faces := [[0, 1, 2, 3], [5, 4, 7, 6], [1, 5, 6, 2],
		[4, 0, 3, 7], [3, 2, 6, 7], [4, 5, 1, 0]]
	for f in faces:
		_quad(st, xf * corners[f[0]], xf * corners[f[1]],
			xf * corners[f[2]], xf * corners[f[3]], col)

func _cyl(b: Dictionary, batch: String, centre: Vector3,
		r: float, h: float, col: Color, seg := 8) -> void:
	var st := _st(b, batch)
	for i in range(seg):
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		var p0 := centre + Vector3(cos(a0) * r, -h * 0.5, sin(a0) * r)
		var p1 := centre + Vector3(cos(a1) * r, -h * 0.5, sin(a1) * r)
		var p2 := centre + Vector3(cos(a1) * r, h * 0.5, sin(a1) * r)
		var p3 := centre + Vector3(cos(a0) * r, h * 0.5, sin(a0) * r)
		_quad(st, p0, p1, p2, p3, col)
		_tri(st, centre + Vector3(0, h * 0.5, 0), p3, p2, col)

func _cone(b: Dictionary, batch: String, base: Vector3, r: float,
		h: float, col: Color, seg := 8) -> void:
	var st := _st(b, batch)
	var apex := base + Vector3(0, h, 0)
	for i in range(seg):
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		_tri(st, base + Vector3(cos(a0) * r, 0, sin(a0) * r),
			base + Vector3(cos(a1) * r, 0, sin(a1) * r), apex, col)

func _sphere(b: Dictionary, batch: String, centre: Vector3,
		r: float, col: Color, y_scale := 1.0, seg := 9,
		rings := 6) -> void:
	var st := _st(b, batch)
	for ri in range(rings):
		var t0 := PI * float(ri) / float(rings)
		var t1 := PI * float(ri + 1) / float(rings)
		for si in range(seg):
			var a0 := TAU * float(si) / float(seg)
			var a1 := TAU * float(si + 1) / float(seg)
			var p := func(t: float, a: float) -> Vector3:
				return centre + Vector3(sin(t) * cos(a) * r,
					cos(t) * r * y_scale, sin(t) * sin(a) * r)
			_quad(st, p.call(t0, a0), p.call(t0, a1),
				p.call(t1, a1), p.call(t1, a0), col)

func _collider(b: Dictionary, centre: Vector3, size: Vector3,
		yaw_deg := 0.0, pitch_deg := 0.0, deck := false) -> void:
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg)) \
		* Basis(Vector3.RIGHT, deg_to_rad(pitch_deg))
	var xf := Transform3D(basis, centre)
	if deck:
		b.deck.append([xf, size])
	else:
		b.colliders.append([xf, size])

func _rng(seed_val: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_val
	return r

func _hash01(x: float, z: float) -> float:
	return fposmod(sin(x * 12.9898 + z * 78.233) * 43758.5453, 1.0)

# ============================================================ signs
func _sign(b: Dictionary, node: Node3D, pos: Vector3, yaw_deg: float,
		text: String, sub: String, board_col: Color,
		w := 9.0, h := 2.6, board_y := 4.4) -> void:
	# Board + posts in vc batch; text as Label3D (English, daytime).
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var centre := pos + Vector3(0, board_y, 0)
	_box(b, "vc", centre, Vector3(w, h, 0.22), board_col, yaw_deg)
	_box(b, "vc", centre + basis * Vector3(0, h * 0.5 + 0.12, 0),
		Vector3(w + 0.3, 0.24, 0.3), C_WHITE, yaw_deg)
	for px: float in [-w * 0.38, w * 0.38]:
		var post := pos + basis * Vector3(px, 0, -0.15)
		_box(b, "vc", Vector3(post.x, board_y * 0.5, post.z),
			Vector3(0.26, board_y, 0.26), C_STEEL, yaw_deg)
		_collider(b, Vector3(post.x, board_y * 0.5, post.z),
			Vector3(0.7, board_y, 0.7))
	var label := Label3D.new()
	label.text = text + ("\n" + sub if sub != "" else "")
	label.font_size = 64
	label.pixel_size = 0.0095
	label.modulate = Color.WHITE
	label.outline_size = 8
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.position = centre + basis * Vector3(0, 0.15, 0.16)
	label.rotation.y = deg_to_rad(yaw_deg)
	label.visibility_range_end = 420.0
	node.add_child(label)

func _chevron_board(b: Dictionary, pos: Vector3, yaw_deg: float) -> void:
	# Yellow/black curve-warning board.
	_box(b, "vc", pos + Vector3(0, 1.5, 0), Vector3(2.6, 1.1, 0.14),
		C_YELLOW, yaw_deg)
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	for i in range(3):
		var c := pos + Vector3(0, 1.5, 0) \
			+ basis * Vector3(-0.8 + float(i) * 0.8, 0, 0.09)
		_box(b, "vc", c, Vector3(0.34, 0.95, 0.05),
			Color(0.10, 0.10, 0.10), yaw_deg + 35.0)
	_box(b, "vc", pos + Vector3(0, 0.5, 0), Vector3(0.16, 1.0, 0.16),
		C_STEEL)

func _lamp(b: Dictionary, pos: Vector3, yaw_deg: float,
		height := 8.0) -> void:
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	_cyl(b, "vc", pos + Vector3(0, height * 0.5, 0), 0.14, height,
		C_STEEL, 6)
	var arm_end := pos + Vector3(0, height, 0) + basis * Vector3(0, 0.25, 2.2)
	_beam(b, "vc", pos + Vector3(0, height, 0), arm_end, 0.16, C_STEEL)
	_box(b, "led", arm_end + Vector3(0, -0.08, 0),
		Vector3(0.5, 0.16, 1.1), Color.WHITE, yaw_deg)

func _cone_prop(b: Dictionary, pos: Vector3) -> void:
	_cone(b, "vc", pos, 0.32, 0.85, Color(0.95, 0.45, 0.10), 8)
	_cyl(b, "vc", pos + Vector3(0, 0.42, 0), 0.20, 0.18, C_WHITE, 8)

func _rock(b: Dictionary, pos: Vector3, s: float,
		rng: RandomNumberGenerator) -> void:
	_sphere(b, "rock", pos + Vector3(0, s * 0.25, 0), s,
		C_ROCK_C.lerp(C_ROCK_A, rng.randf()), 0.62, 7, 5)

func _bush(b: Dictionary, pos: Vector3, s: float,
		col: Color) -> void:
	_sphere(b, "leaf", pos + Vector3(0, s * 0.45, 0), s, col, 0.72, 7, 5)

func _cactus(b: Dictionary, pos: Vector3, s: float) -> void:
	var col := Color(0.18, 0.40, 0.24) # PROF17 wsC pine calmer
	_cyl(b, "vc", pos + Vector3(0, 1.5 * s, 0), 0.34 * s, 3.0 * s, col, 7)
	_sphere(b, "vc", pos + Vector3(0, 3.0 * s, 0), 0.34 * s, col, 0.8, 7, 4)
	for side: float in [-1.0, 1.0]:
		_beam(b, "vc", pos + Vector3(0.3 * s * side, 1.7 * s, 0),
			pos + Vector3(0.95 * s * side, 1.7 * s, 0), 0.4 * s, col)
		_cyl(b, "vc", pos + Vector3(0.95 * s * side, 2.2 * s, 0),
			0.22 * s, 1.1 * s, col, 6)

# ============================================================ terrain
func _mountain(b: Dictionary, pos: Vector3, r: float, h: float,
		seed_val: int, green_base := false) -> void:
	# Never bury the loop / forest roads: shrink to fit the gap.
	var d_loop := _dist_to_loop(pos.x, pos.z)
	if d_loop < r + 24.0:
		var fit := maxf(d_loop - 24.0, 38.0)
		h *= clampf(fit / r, 0.45, 1.0)
		r = fit
	while r > 42.0 and not _forest_road_clear(pos.x, pos.z, r * 0.92):
		r *= 0.75
		h *= 0.85
	var rng := _rng(seed_val)
	var seg := 15
	var levels := [0.0, 0.34, 0.60, 0.83, 1.0]
	var radii := [1.0, 0.76, 0.52, 0.27, 0.015]
	var cols := [Color(0.95, 0.92, 0.60) if green_base
			else Color(1.28, 1.00, 0.65),
		Color(1.36, 0.96, 0.63), Color(1.16, 0.96, 0.79),
		Color(1.00, 0.90, 0.84),
		Color(1.45, 1.43, 1.40) if h > 58.0 else Color(0.94, 0.86, 0.80)]
	var ring_pts: Array = []
	for li in range(levels.size()):
		var pts: Array = []
		for si in range(seg):
			var a := TAU * float(si) / float(seg) \
				+ float(li) * 0.16 + rng.randf_range(-0.05, 0.05)
			var rr: float = r * float(radii[li]) * rng.randf_range(0.82, 1.18)
			pts.append(pos + Vector3(cos(a) * rr,
				-3.0 + (h + 3.0) * levels[li], sin(a) * rr))
		ring_pts.append(pts)
	var st := _st(b, "vc")
	for li in range(levels.size() - 1):
		for si in range(seg):
			var sj := (si + 1) % seg
			var col: Color = cols[li].lerp(cols[li + 1], 0.4)
			col = col * rng.randf_range(0.88, 1.10)
			_quad(st, ring_pts[li][si], ring_pts[li][sj],
				ring_pts[li + 1][sj], ring_pts[li + 1][si], col)
	_collider(b, pos + Vector3(0, h * 0.22, 0),
		Vector3(r * 1.30, h * 0.55, r * 1.30), rng.randf() * 40.0)

func _mountain_row(b: Dictionary, from: Vector2, to: Vector2,
		step: float, r_min: float, r_max: float, h_min: float,
		h_max: float, seed_val: int, jitter := 45.0,
		skip: Array = [], green_base := false) -> void:
	var rng := _rng(seed_val)
	var length := from.distance_to(to)
	var n := int(length / step)
	for i in range(n + 1):
		var t := float(i) / float(maxi(n, 1))
		var p := from.lerp(to, t)
		p += Vector2(rng.randf_range(-jitter, jitter),
			rng.randf_range(-jitter, jitter))
		var skip_it := false
		for s in skip:
			if p.distance_to(s[0]) < float(s[1]):
				skip_it = true
		if skip_it:
			continue
		_mountain(b, Vector3(p.x, 0, p.y),
			rng.randf_range(r_min, r_max),
			rng.randf_range(h_min, h_max),
			seed_val + i * 131, green_base)

func _ground(b: Dictionary, x0: float, x1: float, z0: float,
		z1: float, mode: int, step := 25.0) -> void:
	# mode 0 canyon sand-scrub, 1 forest grass, 2 gorge (river cut)
	var batch := "grass" if mode == 1 else "sand"
	var st := _st(b, batch)
	var gx := x0
	while gx < x1:
		var gz := z0
		while gz < z1:
			var corners := [Vector2(gx, gz), Vector2(gx + step, gz),
				Vector2(gx + step, gz + step), Vector2(gx, gz + step)]
			var quad: Array = []
			var cols: Array = []
			for c2 in corners:
				var y := 0.03
				var col: Color
				var jit := 0.92 + 0.16 * _hash01(c2.x, c2.y)
				if mode == 1:
					col = C_GRASS.lerp(C_GRASS_D,
						_hash01(c2.x * 0.5, c2.y * 0.5)) * jit
					if c2.x > 905.0:
						col = C_SAND * jit # east shore
				elif mode == 2:
					var d := absf(c2.x - 350.0)
					y = 0.03 - 15.0 * exp(-d * d / (2.0 * 46.0 * 46.0))
					col = C_SCRUB.lerp(C_ROCK_C,
						clampf((2.0 - y) / 10.0, 0.0, 1.0)) * jit
					if y < -11.0:
						col = Color(0.35, 0.38, 0.30) * jit
				else:
					var scrub_t := clampf((c2.x + 700.0) / 800.0, 0.0, 1.0)
					col = C_SAND.lerp(C_SCRUB, scrub_t * 0.75) * jit
				quad.append(Vector3(c2.x, y, c2.y))
				cols.append(col)
			for idx in [0, 1, 2, 0, 2, 3]:
				st.set_normal(Vector3.UP)
				st.set_color(cols[idx])
				st.set_uv(Vector2(quad[idx].x, quad[idx].z) * 0.05)
				st.add_vertex(quad[idx])
			gz += step
		gx += step
	if mode == 2:
		# Colliders either side of the gorge + riverbed.
		_collider(b, Vector3((x0 + 288.0) * 0.5, -0.5, (z0 + z1) * 0.5),
			Vector3(288.0 - x0, 1.0, z1 - z0), 0, 0, true)
		_collider(b, Vector3((412.0 + x1) * 0.5, -0.5, (z0 + z1) * 0.5),
			Vector3(x1 - 412.0, 1.0, z1 - z0), 0, 0, true)
		_collider(b, Vector3(350, -13.5, (z0 + z1) * 0.5),
			Vector3(150.0, 1.0, z1 - z0), 0, 0, true)
	else:
		_collider(b, Vector3((x0 + x1) * 0.5, -0.5, (z0 + z1) * 0.5),
			Vector3(x1 - x0, 1.0, z1 - z0), 0, 0, true)

# ============================================================ roads
func _spline(ctrl: Array, step: float) -> Array[Vector3]:
	var pts: Array[Vector3] = []
	for i in range(ctrl.size() - 1):
		var p0: Vector3 = ctrl[maxi(i - 1, 0)]
		var p1: Vector3 = ctrl[i]
		var p2: Vector3 = ctrl[i + 1]
		var p3: Vector3 = ctrl[mini(i + 2, ctrl.size() - 1)]
		var seg_len := p1.distance_to(p2)
		var n := maxi(2, int(seg_len / step))
		for j in range(n):
			var t := float(j) / float(n)
			var t2 := t * t
			var t3 := t2 * t
			pts.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t
				+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
				+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3))
	pts.append(ctrl[ctrl.size() - 1])
	return pts

func _road(b: Dictionary, pts: Array, width: float,
		opts: Dictionary = {}) -> void:
	# Asphalt ribbon + edge lines + centre dashes + embankment
	# skirts + guardrails + deck/rail colliders.
	var rail: bool = opts.get("rail", true)
	var skirt: bool = opts.get("skirt", true)
	var viaduct: bool = opts.get("viaduct", false)
	var dash: bool = opts.get("dash", true)
	var hw := width * 0.5
	var st_a := _st(b, "asphalt")
	var st_v := _st(b, "vc")
	var v_acc := 0.0
	for i in range(pts.size() - 1):
		var a: Vector3 = pts[i]
		var c: Vector3 = pts[i + 1]
		var dir := c - a
		dir.y = 0
		var seg_len := dir.length()
		if seg_len < 0.1:
			continue
		dir = dir.normalized()
		var perp := Vector3(-dir.z, 0, dir.x)
		var a_l := a + perp * hw + Vector3(0, 0.06, 0)
		var a_r := a - perp * hw + Vector3(0, 0.06, 0)
		var c_l := c + perp * hw + Vector3(0, 0.06, 0)
		var c_r := c - perp * hw + Vector3(0, 0.06, 0)
		_quad_uv(st_a, a_r, a_l, c_l, c_r, Color.WHITE,
			[Vector2(0, v_acc), Vector2(width / 7.0, v_acc),
			Vector2(width / 7.0, v_acc + seg_len / 7.0),
			Vector2(0, v_acc + seg_len / 7.0)])
		# Edge lines
		for s: float in [1.0, -1.0]:
			var e0 := a + perp * (hw - 0.45) * s + Vector3(0, 0.10, 0)
			var e1 := a + perp * (hw - 0.15) * s + Vector3(0, 0.10, 0)
			var e2 := c + perp * (hw - 0.15) * s + Vector3(0, 0.10, 0)
			var e3 := c + perp * (hw - 0.45) * s + Vector3(0, 0.10, 0)
			if s > 0.0:
				_quad(st_v, e0, e1, e2, e3, C_WHITE)
			else:
				_quad(st_v, e1, e0, e3, e2, C_WHITE)
		# Centre dash every other segment
		if dash and i % 2 == 0:
			var d0 := a - perp * 0.11 + Vector3(0, 0.10, 0)
			var d1 := a + perp * 0.11 + Vector3(0, 0.10, 0)
			var d2 := c + perp * 0.11 + Vector3(0, 0.10, 0)
			var d3 := c - perp * 0.11 + Vector3(0, 0.10, 0)
			_quad(st_v, d0, d1, d2, d3, C_YELLOW)
		# Embankment skirts down to ground
		if skirt and maxf(a.y, c.y) > 2.2:
			for s: float in [1.0, -1.0]:
				var top0 := a + perp * hw * s + Vector3(0, 0.02, 0)
				var top1 := c + perp * hw * s + Vector3(0, 0.02, 0)
				var run := 3.5 + maxf(a.y, c.y) * 0.52
				var bot0 := a + perp * (hw + run) * s
				bot0.y = -0.6
				var bot1 := c + perp * (hw + run) * s
				bot1.y = -0.6
				var col := Color(1.05, 0.88, 0.62).lerp(Color(0.72, 0.74, 0.48), 0.35)
				if s > 0.0:
					_quad(_st(b, "sand"), top0, top1, bot1, bot0, col)
				else:
					_quad(_st(b, "sand"), top1, top0, bot0, bot1, col)
		# Viaduct: concrete edge beams + centre pillars (serpentine
		# and bridge descent read as engineered elevated road).
		if viaduct and maxf(a.y, c.y) > 3.0:
			for s: float in [1.0, -1.0]:
				_beam(b, "vc", a + perp * (hw + 0.25) * s
					+ Vector3(0, -0.85, 0),
					c + perp * (hw + 0.25) * s + Vector3(0, -0.85, 0),
					0.85, Color(0.72, 0.74, 0.77))
			if i % 3 == 0 and a.y > 6.0:
				_cyl(b, "vc", Vector3(a.x, a.y * 0.5 - 0.6, a.z),
					1.65, a.y + 1.2, Color(0.60, 0.62, 0.66), 10)
				_box(b, "vc", Vector3(a.x, a.y - 1.15, a.z),
					Vector3(width * 0.82, 0.7, 1.6),
					Color(0.66, 0.68, 0.71),
					rad_to_deg(atan2(dir.x, dir.z)))
		# Guardrails: posts + two rails, both sides
		if rail:
			for s: float in [1.0, -1.0]:
				var r0 := a + perp * (hw + 0.55) * s
				var r1 := c + perp * (hw + 0.55) * s
				_beam(b, "vc", r0 + Vector3(0, 0.78, 0),
					r1 + Vector3(0, 0.78, 0), 0.13, C_RAIL)
				_beam(b, "vc", r0 + Vector3(0, 0.48, 0),
					r1 + Vector3(0, 0.48, 0), 0.10, C_RAIL)
				_box(b, "vc", r0 + Vector3(0, 0.42, 0),
					Vector3(0.16, 0.85, 0.16), C_STEEL)
		v_acc += seg_len / 7.0
	# Colliders every ~2 segments
	var i := 0
	while i < pts.size() - 1:
		var a: Vector3 = pts[i]
		var c: Vector3 = pts[mini(i + 2, pts.size() - 1)]
		var mid := (a + c) * 0.5
		var dir := c - a
		var length := Vector2(dir.x, dir.z).length() + 1.5
		var yaw := rad_to_deg(atan2(dir.x, dir.z))
		var pitch := -rad_to_deg(atan2(dir.y,
			maxf(Vector2(dir.x, dir.z).length(), 0.1)))
		_collider(b, mid + Vector3(0, -0.24, 0),
			Vector3(width, 0.6, length), yaw, pitch, true)
		if rail:
			var perp := Vector3(-dir.z, 0, dir.x).normalized()
			for s: float in [1.0, -1.0]:
				_collider(b, mid + perp * (hw + 0.55) * s
					+ Vector3(0, 0.55, 0),
					Vector3(0.45, 1.15, length), yaw, pitch)
		i += 2

func _trail(b: Dictionary, ctrl: Array, width := 3.2) -> void:
	var pts := _spline(ctrl, 7.0)
	var st := _st(b, "sand")
	for i in range(pts.size() - 1):
		var a: Vector3 = pts[i] + Vector3(0, 0.09, 0)
		var c: Vector3 = pts[i + 1] + Vector3(0, 0.09, 0)
		var dir := c - a
		dir.y = 0
		if dir.length() < 0.1:
			continue
		dir = dir.normalized()
		var perp := Vector3(-dir.z, 0, dir.x) * width * 0.5
		_quad(st, a - perp, a + perp, c + perp, c - perp,
			C_DIRT.lightened(0.08))

func _jump_ramp(b: Dictionary, pos: Vector3, yaw_deg: float) -> void:
	# Wedge ramp; yaw 180 launches toward +Z (south).
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var w := 3.4
	var length := 16.0
	var h := 2.8
	var local := [Vector3(-w, 0, length * 0.5),
		Vector3(w, 0, length * 0.5), Vector3(w, h, -length * 0.5),
		Vector3(-w, h, -length * 0.5), Vector3(-w, 0, -length * 0.5),
		Vector3(w, 0, -length * 0.5)]
	var p: Array = []
	for v in local:
		p.append(pos + basis * v)
	var st := _st(b, "vc")
	_quad(st, p[0], p[1], p[2], p[3], Color(0.36, 0.38, 0.42))
	_quad(st, p[1], p[5], p[2], p[2], Color(0.5, 0.5, 0.52))
	_quad(st, p[5], p[4], p[3], p[2], Color(0.5, 0.5, 0.52))
	_quad(st, p[4], p[0], p[3], p[3], Color(0.5, 0.5, 0.52))
	for i in range(4):
		var c := pos + basis * Vector3(-2.55 + float(i) * 1.7,
			h + 0.06, -length * 0.5 + 0.8)
		_box(b, "vc", c, Vector3(0.85, 0.10, 1.2),
			C_YELLOW if i % 2 == 0 else Color(0.12, 0.12, 0.12),
			yaw_deg)
	var pitch := rad_to_deg(atan2(h, length))
	_collider(b, pos + Vector3(0, h * 0.42, 0),
		Vector3(w * 2.0, 0.5, length + 1.0), yaw_deg,
		-pitch if yaw_deg < 90.0 else pitch, true)

# ============================================================ race chunks
func _chunk_race_start(b: Dictionary, node: Node3D) -> void:
	# Start gantry over the southbound carriageway + signs + ramp.
	for s: float in [-1.0, 1.0]:
		_cyl(b, "vc", Vector3(-750 + 19.8 * s, 4.8, 862), 0.34, 9.6,
			C_STEEL, 9)
		_collider(b, Vector3(-750 + 19.8 * s, 4.8, 862),
			Vector3(0.9, 9.6, 0.9))
	_box(b, "vc", Vector3(-750, 9.7, 862), Vector3(41.0, 0.55, 0.55),
		C_STEEL)
	_box(b, "vc", Vector3(-760.5, 7.55, 862), Vector3(17.0, 3.4, 0.3),
		Color(0.10, 0.12, 0.16))
	# Chequered strip under the board
	for i in range(12):
		_box(b, "vc", Vector3(-768.4 + float(i) * 1.45, 5.72, 861.8),
			Vector3(1.45, 0.42, 0.1),
			C_WHITE if i % 2 == 0 else Color(0.08, 0.08, 0.08))
	var label := Label3D.new()
	label.text = "🏁 DESERT CANYON RACE\nStraight · Curves · Serpentine · Bridge"
	label.font_size = 64
	label.pixel_size = 0.016
	label.modulate = Color(1.0, 0.85, 0.40)
	label.outline_size = 8
	label.outline_modulate = Color(0, 0, 0, 0.9)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.position = Vector3(-760.5, 7.7, 861.75)
	label.rotation.y = PI # face northbound approach (drivers head south)
	label.visibility_range_end = 500.0
	node.add_child(label)
	_sign(b, node, Vector3(-724, 0, 1010), 180.0,
		"DESERT CANYON RACE →", "Checkpoints to Pinewood Forest",
		Color(0.65, 0.32, 0.06), 10.5, 2.8, 4.6)
	_sign(b, node, Vector3(-776, 0, 1240), 180.0,
		"⚡ SPEED TRAP", "How fast is your car?",
		Color(0.10, 0.30, 0.55), 8.0, 2.4, 4.2)
	_sign(b, node, Vector3(-724, 0, 1400), 180.0,
		"MOUNTAIN PASS AHEAD", "Curves + serpentine in 500 m",
		Color(0.10, 0.40, 0.25), 10.5, 2.8, 4.6)
	# Stunt ramp on the west shoulder, southbound launch + landing.
	_jump_ramp(b, Vector3(-782, 0, 1580), 180.0)
	var land := [Vector3(-782, 0.05, 1615), Vector3(-782, 0.05, 1705)]
	var st := _st(b, "asphalt")
	_quad_uv(st, land[0] + Vector3(-4, 0, 0), land[0] + Vector3(4, 0, 0),
		land[1] + Vector3(4, 0, 0), land[1] + Vector3(-4, 0, 0),
		Color.WHITE, [Vector2.ZERO, Vector2(1.1, 0),
		Vector2(1.1, 12.0), Vector2(0, 12.0)])
	for i in range(5):
		_cone_prop(b, Vector3(-787.5, 0, 1625 + float(i) * 18.0))
		_cone_prop(b, Vector3(-776.5, 0, 1625 + float(i) * 18.0))
	# Cones marking the start grid
	for i in range(4):
		_cone_prop(b, Vector3(-769.5, 0, 845 + float(i) * 9.0))
		_cone_prop(b, Vector3(-751.5, 0, 845 + float(i) * 9.0))

func _chunk_mtn_north(b: Dictionary, node: Node3D) -> void:
	# Mountains BOTH sides of the straight, z 820..1720.
	_mountain_row(b, Vector2(-1060, 800), Vector2(-1100, 1750), 145.0,
		150.0, 225.0, 52.0, 88.0, 7101)
	_mountain_row(b, Vector2(-1330, 850), Vector2(-1360, 1800), 230.0,
		210.0, 300.0, 85.0, 128.0, 7102, 60.0)
	_mountain_row(b, Vector2(-455, 1150), Vector2(-470, 1750), 145.0,
		130.0, 200.0, 46.0, 80.0, 7103, 40.0,
		[[Vector2(-455, 1400), 0.0]])
	_mountain_row(b, Vector2(-250, 1250), Vector2(-270, 1800), 210.0,
		180.0, 260.0, 70.0, 112.0, 7104, 55.0)
	# Foothill rocks + cacti between road and ranges
	var rng := _rng(7105)
	for i in range(int(46 * _detail)):
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		var px := -750.0 + side * rng.randf_range(42.0, 210.0)
		var pz := rng.randf_range(860.0, 1720.0)
		if px > -960.0 and px < -790.0 and pz > 1400.0 and pz < 1650.0:
			continue # gas station
		if rng.randf() < 0.45:
			_cactus(b, Vector3(px, 0, pz), rng.randf_range(0.8, 1.5))
		else:
			_rock(b, Vector3(px, 0, pz), rng.randf_range(0.9, 2.8), rng)
	_sign(b, node, Vector3(-724, 0, 1720), 180.0,
		"CANYON ROAD → FOREST", "Bridge · Serpentine · Overlook",
		Color(0.10, 0.40, 0.25), 11.5, 3.0, 4.8)

func _chunk_mtn_south(b: Dictionary, node: Node3D) -> void:
	# Both sides z 1720..2780 (gaps: canyon turnoff, motel, turnaround)
	_mountain_row(b, Vector2(-1080, 1720), Vector2(-1120, 2800), 150.0,
		155.0, 235.0, 55.0, 95.0, 7201, 45.0,
		[[Vector2(-750, 2760), 420.0]])
	_mountain_row(b, Vector2(-1350, 1800), Vector2(-1380, 2850), 240.0,
		220.0, 310.0, 90.0, 135.0, 7202, 60.0)
	_mountain_row(b, Vector2(-460, 2050), Vector2(-480, 2720), 150.0,
		135.0, 205.0, 48.0, 84.0, 7203, 40.0,
		[[Vector2(-625, 2180), 260.0], [Vector2(-750, 2760), 380.0]])
	_mountain_row(b, Vector2(-255, 2100), Vector2(-275, 2750), 220.0,
		185.0, 265.0, 72.0, 115.0, 7204, 55.0,
		[[Vector2(-750, 2760), 520.0]])
	var rng := _rng(7205)
	for i in range(int(40 * _detail)):
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		var px := -750.0 + side * rng.randf_range(40.0, 200.0)
		var pz := rng.randf_range(1760.0, 2660.0)
		if px > -710.0 and px < -530.0 and pz > 2030.0 and pz < 2360.0:
			continue # motel
		if rng.randf() < 0.45:
			_cactus(b, Vector3(px, 0, pz), rng.randf_range(0.8, 1.5))
		else:
			_rock(b, Vector3(px, 0, pz), rng.randf_range(0.9, 2.8), rng)
	_sign(b, node, Vector3(-724, 0, 1990), 0.0,
		"← CANYON ROAD", "Forest via bridge + serpentine",
		Color(0.10, 0.40, 0.25), 10.5, 2.8, 4.6)

func _loop_pts(x_min: float, x_max: float) -> Array[Vector3]:
	var all := _spline(LOOP_CTRL, 11.0)
	var out: Array[Vector3] = []
	for p in all:
		if p.x >= x_min and p.x <= x_max:
			out.append(p)
	return out

func _chunk_canyon(b: Dictionary, node: Node3D) -> void:
	_ground(b, -770.0, -300.0, 1590.0, 2070.0, 0)
	_road(b, _loop_pts(-1000.0, -255.0), 11.5)
	# Mountains flanking the canyon road (north + south rows)
	_mountain_row(b, Vector2(-700, 1720), Vector2(-260, 1640), 140.0,
		120.0, 185.0, 44.0, 76.0, 7301, 35.0)
	_mountain_row(b, Vector2(-680, 2090), Vector2(-240, 2060), 150.0,
		130.0, 200.0, 48.0, 82.0, 7302, 40.0)
	_mountain_row(b, Vector2(-620, 1560), Vector2(-300, 1500), 200.0,
		180.0, 260.0, 75.0, 118.0, 7303, 50.0)
	# Curve chevrons + signs
	_chevron_board(b, Vector3(-500, 3, 1962), 180.0)
	_chevron_board(b, Vector3(-345, 8, 1882), 140.0)
	_chevron_board(b, Vector3(-272, 12, 1760), 95.0)
	_sign(b, node, Vector3(-712, 0, 1948), 180.0,
		"CANYON ROAD", "Sweeping curves — enjoy the drive",
		Color(0.10, 0.40, 0.25), 10.0, 2.7, 4.5)
	# Overlook pullout on the climb (south side, valley view)
	_box(b, "vc", Vector3(-318, 9.6, 1838), Vector3(26.0, 0.5, 13.0),
		Color(0.55, 0.52, 0.48), 38.0)
	_collider(b, Vector3(-318, 9.35, 1838), Vector3(26.0, 0.6, 13.0),
		38.0, 0, true)
	_sign(b, node, Vector3(-326, 9.8, 1846), 215.0,
		"CANYON OVERLOOK", "Photo spot — mountains both sides",
		Color(0.10, 0.35, 0.50), 8.5, 2.4, 3.6)
	for i in range(3):
		_box(b, "vc", Vector3(-330 + float(i) * 9.0, 10.35,
			1844 - float(i) * 5.0), Vector3(2.4, 0.18, 0.7), C_WOOD,
			38.0)
	# Rocks / cacti / scrub
	var rng := _rng(7304)
	for i in range(int(52 * _detail)):
		var px := rng.randf_range(-720.0, 150.0)
		var pz := rng.randf_range(1620.0, 2040.0)
		if _dist_to_loop(px, pz) < 26.0:
			continue
		var roll := rng.randf()
		if roll < 0.35:
			_cactus(b, Vector3(px, 0, pz), rng.randf_range(0.7, 1.4))
		elif roll < 0.7:
			_rock(b, Vector3(px, 0, pz), rng.randf_range(0.8, 2.6), rng)
		else:
			_bush(b, Vector3(px, 0, pz), rng.randf_range(0.8, 1.6),
				C_SCRUB.lerp(C_GRASS, rng.randf() * 0.5))

var _loop_sampled: Array[Vector3] = []

func _dist_to_loop(px: float, pz: float) -> float:
	if _loop_sampled.is_empty():
		_loop_sampled = _spline(LOOP_CTRL, 14.0)
	var best := 1.0e9
	for p in _loop_sampled:
		best = minf(best, Vector2(px - p.x, pz - p.z).length())
	return best

func _chunk_serpentine(b: Dictionary, node: Node3D) -> void:
	_ground(b, -300.0, 260.0, 1430.0, 2070.0, 0)
	_road(b, _loop_pts(-262.0, 238.0), 11.0,
		{"skirt": false, "viaduct": true})
	# Backdrop ranges north + south of the switchbacks
	_mountain_row(b, Vector2(-280, 1490), Vector2(230, 1460), 135.0,
		125.0, 190.0, 48.0, 82.0, 7401, 35.0, [], true)
	_mountain_row(b, Vector2(-260, 1990), Vector2(220, 2020), 160.0,
		140.0, 210.0, 50.0, 88.0, 7402, 40.0)
	_mountain_row(b, Vector2(-200, 1330), Vector2(260, 1310), 220.0,
		190.0, 270.0, 80.0, 122.0, 7403, 50.0, [], true)
	# Hairpin chevrons on the outer edge of each switchback
	_chevron_board(b, Vector3(-165, 18, 1808), 180.0)
	_chevron_board(b, Vector3(-95, 21, 1687), 0.0)
	_chevron_board(b, Vector3(-20, 24, 1803), 180.0)
	_chevron_board(b, Vector3(55, 27, 1692), 0.0)
	_chevron_board(b, Vector3(120, 28, 1793), 180.0)
	_sign(b, node, Vector3(-236, 9, 1696), 125.0,
		"SERPENTINE PASS", "Winding road — slow for hairpins",
		Color(0.65, 0.32, 0.06), 10.0, 2.7, 4.5)
	# Summit overlook: paved bay south of the top hairpin
	_box(b, "vc", Vector3(122, 27.6, 1806), Vector3(34.0, 0.5, 15.0),
		Color(0.55, 0.52, 0.48))
	_collider(b, Vector3(122, 27.35, 1806), Vector3(34.0, 0.6, 15.0),
		0, 0, true)
	# Support pillars under the bay + railing on the drop edge
	for px: float in [108.0, 122.0, 136.0]:
		_cyl(b, "vc", Vector3(px, 13.5, 1810), 1.1, 27.0,
			Color(0.58, 0.60, 0.63), 8)
	_beam(b, "vc", Vector3(106, 28.7, 1813), Vector3(138, 28.7, 1813),
		0.13, C_RAIL)
	for i in range(9):
		_box(b, "vc", Vector3(106 + float(i) * 4.0, 28.3, 1813),
			Vector3(0.15, 0.9, 0.15), C_STEEL)
	_collider(b, Vector3(122, 28.3, 1813), Vector3(34.0, 1.15, 0.45))
	_sign(b, node, Vector3(122, 27.8, 1800), 180.0,
		"SUMMIT OVERLOOK 28 m", "Desert · Canyon · Forest · Bridge",
		Color(0.10, 0.35, 0.50), 10.5, 2.7, 4.0)
	for i in range(3):
		_box(b, "vc", Vector3(112 + float(i) * 10.0, 28.35, 1810),
			Vector3(2.6, 0.18, 0.75), C_WOOD)
		_box(b, "vc", Vector3(112 + float(i) * 10.0, 28.05, 1810),
			Vector3(2.4, 0.45, 0.6), C_WOOD_D)
	# Pines start appearing on the pass (forest preview)
	_scatter_trees(b, node, Rect2(-280, 1560, 500, 380), 90, 7404, true)
	var rng := _rng(7405)
	for i in range(int(36 * _detail)):
		var px := rng.randf_range(-280.0, 240.0)
		var pz := rng.randf_range(1500.0, 1960.0)
		if _dist_to_loop(px, pz) < 24.0:
			continue
		_rock(b, Vector3(px, 0, pz), rng.randf_range(0.8, 2.4), rng)

func _chunk_bridge(b: Dictionary, node: Node3D) -> void:
	_ground(b, 260.0, 570.0, 1340.0, 1790.0, 2)
	_ground(b, 220.0, 570.0, 1060.0, 1340.0, 1) # meadow + river source
	# River: blue ribbon down the gorge, lake at the north end
	var st_w := _st(b, "water")
	_quad(st_w, Vector3(302, -11.2, 1080), Vector3(398, -11.2, 1080),
		Vector3(398, -11.2, 2060), Vector3(302, -11.2, 2060),
		Color.WHITE)
	_sphere(b, "water", Vector3(350, -15.1, 1140), 62.0, Color.WHITE,
		0.06, 14, 4)
	# Approach + deck road (elevated, no skirt over the gorge)
	_road(b, _loop_pts(232.0, 1000.0), 12.5,
		{"skirt": false, "viaduct": true})
	# Deck side beams + sidewalk strips
	for s: float in [-1.0, 1.0]:
		_box(b, "vc", Vector3(390, 16.9, 1560 + 6.9 * s),
			Vector3(330.0, 1.5, 0.7), Color(0.58, 0.60, 0.63))
		_box(b, "vc", Vector3(390, 17.85, 1560 + 6.15 * s),
			Vector3(330.0, 0.22, 1.6), Color(0.70, 0.72, 0.75))
	# Cable-stayed towers (H-frame) at the gorge edges
	for tx: float in [300.0, 428.0]:
		var deck_y := 18.4 if tx < 364.0 else 17.1
		for s: float in [-1.0, 1.0]:
			_box(b, "vc", Vector3(tx, deck_y + 10.0, 1560 + 7.6 * s),
				Vector3(1.7, 34.0, 1.7), C_TEAL)
			_collider(b, Vector3(tx, deck_y + 4.0, 1560 + 7.6 * s),
				Vector3(2.2, 20.0, 2.2))
		_box(b, "vc", Vector3(tx, deck_y + 24.5, 1560),
			Vector3(1.5, 1.6, 17.0), C_TEAL)
		_box(b, "vc", Vector3(tx, deck_y + 8.0, 1560),
			Vector3(1.3, 1.4, 17.0), C_TEAL)
		# Stay cables fanning to the deck
		for s: float in [-1.0, 1.0]:
			var top := Vector3(tx, deck_y + 25.5, 1560 + 7.6 * s)
			for k in range(-4, 5):
				if k == 0:
					continue
				var ax := tx + float(k) * 17.0
				if ax < 245.0 or ax > 535.0:
					continue
				var ay := lerpf(19.2, 14.6, (ax - 240.0) / 300.0)
				_beam(b, "vc", top, Vector3(ax, ay, 1560 + 6.6 * s),
					0.14, C_WHITE)
	# Lamps along the deck
	var lx := 262.0
	var lamp_side := 1.0
	while lx < 530.0:
		var ly := lerpf(19.0, 14.8, (lx - 240.0) / 300.0)
		_lamp(b, Vector3(lx, ly, 1560 + 6.4 * lamp_side),
			180.0 if lamp_side > 0.0 else 0.0, 7.5)
		lamp_side = -lamp_side
		lx += 44.0
	# Mid-bridge viewpoint bay (south side) + sign
	_box(b, "vc", Vector3(364, 17.55, 1572.5), Vector3(44.0, 0.5, 7.0),
		Color(0.62, 0.64, 0.67))
	_collider(b, Vector3(364, 17.3, 1572.5), Vector3(44.0, 0.6, 7.0),
		0, 0, true)
	_beam(b, "vc", Vector3(343, 18.7, 1575.8), Vector3(385, 18.7, 1575.8),
		0.13, C_RAIL)
	for i in range(11):
		_box(b, "vc", Vector3(343 + float(i) * 4.2, 18.25, 1575.8),
			Vector3(0.15, 0.9, 0.15), C_STEEL)
	_collider(b, Vector3(364, 18.25, 1575.8), Vector3(44.0, 1.15, 0.45))
	for i in range(3):
		_box(b, "vc", Vector3(352 + float(i) * 12.0, 18.15, 1573.5),
			Vector3(2.6, 0.18, 0.75), C_WOOD)
	_sign(b, node, Vector3(258, 19.0, 1550), -90.0,
		"PINEWOOD RIVER BRIDGE", "Viewpoint mid-span — forest ahead",
		Color(0.08, 0.35, 0.55), 11.5, 3.0, 4.6)
	_sign(b, node, Vector3(528, 14.8, 1574), -90.0,
		"← SERPENTINE PASS", "Canyon · Desert Highway",
		Color(0.08, 0.35, 0.55), 10.0, 2.7, 4.4)
	# Gorge rocks + pines on the banks + birds over the river
	var rng := _rng(7501)
	for i in range(int(40 * _detail)):
		var px := rng.randf_range(210.0, 550.0)
		var pz := rng.randf_range(1380.0, 1760.0)
		if absf(pz - 1560.0) < 26.0:
			continue
		_rock(b, Vector3(px, 0, pz), rng.randf_range(0.9, 3.0), rng)
	_scatter_trees(b, node, Rect2(230, 1100, 320, 240), 70, 7502, true)
	_scatter_trees(b, node, Rect2(450, 1620, 110, 150), 36, 7503, true)
	_make_birds(node, Vector3(350, 34, 1560), 7, 7504)
	_make_birds(node, Vector3(350, 26, 1300), 5, 7505)

# ============================================================ forest
func _forest_road_clear(px: float, pz: float, margin: float) -> bool:
	# True when clear of forest roads / clearings / pond / cabin.
	if absf(px - 650.0) < margin and pz > 1150.0 and pz < 2010.0:
		return false
	if absf(pz - 1560.0) < margin and px > 520.0 and px < 930.0:
		return false
	if absf(px - 900.0) < margin and pz > 1530.0 and pz < 2010.0:
		return false
	if absf(pz - 1980.0) < margin and px > 620.0 and px < 930.0:
		return false
	if Vector2(px, pz).distance_to(Vector2(760, 1750)) < 42.0:
		return false # picnic clearing
	if Vector2(px, pz).distance_to(Vector2(825, 1885)) < 40.0:
		return false # pond
	if Vector2(px, pz).distance_to(Vector2(565, 1345)) < 30.0:
		return false # cabin
	if Vector2(px, pz).distance_to(Vector2(650, 1195)) < 34.0:
		return false # north turnaround
	return true

func _chunk_forest(b: Dictionary, node: Node3D, west: bool) -> void:
	if west:
		_ground(b, 570.0, 965.0, 1060.0, 1685.0, 1)
		_road(b, [Vector3(650, 0, 1195), Vector3(650, 0, 1685)],
			11.0, {"rail": false})
		_road(b, [Vector3(660, 0, 1560), Vector3(905, 0, 1560)],
			11.0, {"rail": false})
		# North turnaround circle + viewpoint sign
		_sphere(b, "asphalt", Vector3(650, -0.72, 1195), 17.0,
			Color.WHITE, 0.045, 16, 4)
		_sign(b, node, Vector3(632, 0, 1218), 180.0,
			"PINEWOOD FOREST", "Trails · Pond · Ranger Cabin",
			Color(0.10, 0.42, 0.20), 11.0, 3.0, 4.8)
		_sign(b, node, Vector3(668, 0, 1532), 90.0,
			"← RIVER BRIDGE", "Serpentine · Canyon · Desert",
			Color(0.10, 0.42, 0.20), 10.0, 2.7, 4.5)
		_cabin(b, node, Vector3(565, 0, 1345), 55.0)
		_trail(b, [Vector3(650, 0, 1400), Vector3(610, 0, 1380),
			Vector3(578, 0, 1358)])
		_trail(b, [Vector3(720, 0, 1560), Vector3(745, 0, 1650),
			Vector3(760, 0, 1725)])
		_scatter_trees(b, node, Rect2(575, 1085, 375, 585), 720, 7601)
		_forest_undergrowth(b, Rect2(575, 1085, 375, 585), 7602)
		# Backdrop hills north of the forest
		_mountain_row(b, Vector2(330, 1075), Vector2(930, 1065), 150.0,
			75.0, 115.0, 20.0, 36.0, 7603, 30.0,
			[[Vector2(650, 1080), 150.0]], true)
	else:
		_ground(b, 570.0, 965.0, 1685.0, 2090.0, 1)
		_road(b, [Vector3(650, 0, 1685), Vector3(650, 0, 1985)],
			11.0, {"rail": false})
		_road(b, [Vector3(900, 0, 1560), Vector3(900, 0, 1985)],
			11.0, {"rail": false})
		_road(b, [Vector3(650, 0, 1980), Vector3(905, 0, 1980)],
			11.0, {"rail": false})
		# Picnic clearing: tables, campfire, tents
		_sphere(b, "sand", Vector3(760, -0.86, 1750), 30.0,
			C_DIRT.lightened(0.1), 0.03, 16, 4)
		for i in range(4):
			var tp := Vector3(742 + float(i % 2) * 30.0, 0,
				1736 + float(i / 2) * 26.0)
			_box(b, "vc", tp + Vector3(0, 0.85, 0),
				Vector3(2.6, 0.16, 1.3), C_WOOD)
			_box(b, "vc", tp + Vector3(0, 0.45, 0.95),
				Vector3(2.6, 0.14, 0.45), C_WOOD_D)
			_box(b, "vc", tp + Vector3(0, 0.45, -0.95),
				Vector3(2.6, 0.14, 0.45), C_WOOD_D)
			_box(b, "vc", tp + Vector3(0, 0.4, 0),
				Vector3(0.3, 0.8, 0.9), C_WOOD_D)
		var rng := _rng(7701)
		for i in range(9):
			var a := TAU * float(i) / 9.0
			_rock(b, Vector3(760 + cos(a) * 2.2, 0, 1752 + sin(a) * 2.2),
				0.55, rng)
		_cone(b, "vc", Vector3(760, 0.1, 1752), 1.1, 1.0,
			Color(0.30, 0.20, 0.12), 7)
		_box(b, "led", Vector3(760, 0.55, 1752), Vector3(0.7, 0.7, 0.7),
			Color(1.0, 0.55, 0.15), 30.0)
		for t in [[Vector3(728, 0, 1778), Color(0.85, 0.45, 0.12), 20.0],
				[Vector3(794, 0, 1722), Color(0.15, 0.50, 0.65), -35.0]]:
			var tp2: Vector3 = t[0]
			var yaw: float = t[2]
			var basis := Basis(Vector3.UP, deg_to_rad(yaw))
			var st := _st(b, "vc")
			var l := [Vector3(-2.2, 0, 1.6), Vector3(2.2, 0, 1.6),
				Vector3(2.2, 0, -1.6), Vector3(-2.2, 0, -1.6),
				Vector3(-2.2, 2.0, 0), Vector3(2.2, 2.0, 0)]
			var pp: Array = []
			for v in l:
				pp.append(tp2 + basis * v)
			_quad(st, pp[0], pp[1], pp[5], pp[4], t[1])
			_quad(st, pp[2], pp[3], pp[4], pp[5], t[1].darkened(0.15))
			_tri(st, pp[1], pp[2], pp[5], t[1].darkened(0.3))
			_tri(st, pp[3], pp[0], pp[4], t[1].darkened(0.3))
		_sign(b, node, Vector3(712, 0, 1718), 140.0,
			"FOREST CLEARING", "Picnic · Campfire · Trails",
			Color(0.10, 0.42, 0.20), 9.0, 2.5, 3.8)
		# Pond with reeds + rocks
		_sphere(b, "water", Vector3(825, -0.90, 1885), 27.0,
			Color.WHITE, 0.035, 16, 4)
		for i in range(26):
			var a := TAU * float(i) / 26.0 + rng.randf() * 0.2
			var rp := Vector3(825 + cos(a) * 27.5, 0,
				1885 + sin(a) * 27.5)
			if i % 3 == 0:
				_rock(b, rp, rng.randf_range(0.7, 1.4), rng)
			else:
				_cone(b, "leaf", rp, 0.55, rng.randf_range(1.6, 2.6),
					Color(0.30, 0.55, 0.25), 6)
		_trail(b, [Vector3(760, 0, 1775), Vector3(790, 0, 1830),
			Vector3(812, 0, 1862)])
		_trail(b, [Vector3(650, 0, 1900), Vector3(700, 0, 1925),
			Vector3(770, 0, 1910), Vector3(800, 0, 1895)])
		# Deer family at the clearing edge (static, scenic)
		_deer(b, Vector3(788, 0, 1796), -50.0, 1.0, true)
		_deer(b, Vector3(792, 0, 1802), -95.0, 0.85, false)
		_deer(b, Vector3(784, 0, 1804), -20.0, 0.55, false)
		# Forest stunt ramp on the clearing edge
		_jump_ramp(b, Vector3(700, 0, 1810), 90.0)
		_scatter_trees(b, node, Rect2(575, 1695, 375, 380), 600, 7702)
		_forest_undergrowth(b, Rect2(575, 1695, 375, 380), 7703)
		_mountain_row(b, Vector2(420, 2150), Vector2(960, 2140), 160.0,
			110.0, 170.0, 34.0, 62.0, 7704, 35.0, [], true)
		_make_birds(node, Vector3(760, 30, 1800), 6, 7705)
		_make_butterflies(node, Vector3(760, 1.6, 1750), 8, 7706)

func _cabin(b: Dictionary, node: Node3D, pos: Vector3,
		yaw_deg: float) -> void:
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	# Log walls, pitched roof, porch, chimney, sign. Scenic (closed).
	_box(b, "bark", pos + Vector3(0, 1.7, 0), Vector3(9.0, 3.4, 7.0),
		Color(0.72, 0.55, 0.38), yaw_deg)
	for i in range(5):
		_box(b, "vc", pos + Vector3(0, 0.5 + float(i) * 0.65, 0),
			Vector3(9.25, 0.16, 7.25), C_WOOD_D, yaw_deg)
	var roof_c := pos + Vector3(0, 4.6, 0)
	_box(b, "vc", roof_c + basis * Vector3(0, 0, 1.9),
		Vector3(10.4, 0.28, 4.9), Color(0.45, 0.22, 0.16), yaw_deg)
	_box(b, "vc", roof_c + basis * Vector3(0, 0, -1.9),
		Vector3(10.4, 0.28, 4.9), Color(0.50, 0.25, 0.18), yaw_deg)
	_box(b, "vc", pos + basis * Vector3(3.2, 5.2, -1.4),
		Vector3(0.9, 2.2, 0.9), Color(0.55, 0.50, 0.48), yaw_deg)
	# Door + windows (warm daytime glass) + porch
	_box(b, "vc", pos + basis * Vector3(0, 1.25, 3.56),
		Vector3(1.3, 2.5, 0.14), C_WOOD_D, yaw_deg)
	for wx: float in [-2.8, 2.8]:
		_box(b, "led", pos + basis * Vector3(wx, 1.9, 3.56),
			Vector3(1.5, 1.3, 0.12), Color(1.0, 0.85, 0.55), yaw_deg)
	_box(b, "vc", pos + basis * Vector3(0, 0.22, 5.2),
		Vector3(8.0, 0.44, 3.2), C_WOOD, yaw_deg)
	for px: float in [-3.6, 3.6]:
		_cyl(b, "vc", pos + basis * Vector3(px, 1.7, 6.4), 0.16, 3.4,
			C_WOOD_D, 6)
	_box(b, "vc", pos + basis * Vector3(0, 3.55, 5.4),
		Vector3(8.4, 0.22, 3.6), Color(0.45, 0.22, 0.16), yaw_deg)
	_collider(b, pos + Vector3(0, 1.8, 0), Vector3(9.4, 3.6, 7.4),
		yaw_deg)
	_sign(b, node, pos + basis * Vector3(5.6, 0, 6.2), yaw_deg + 15.0,
		"RANGER CABIN", "Pinewood Forest", Color(0.35, 0.22, 0.12),
		6.5, 2.0, 3.2)

func _deer(b: Dictionary, pos: Vector3, yaw_deg: float, s: float,
		antlers: bool) -> void:
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var col := Color(0.55, 0.38, 0.24)
	var belly := Color(0.78, 0.64, 0.48)
	_box(b, "vc", pos + Vector3(0, 1.05 * s, 0),
		Vector3(0.62 * s, 0.72 * s, 1.45 * s), col, yaw_deg)
	_box(b, "vc", pos + Vector3(0, 0.82 * s, 0),
		Vector3(0.56 * s, 0.3 * s, 1.3 * s), belly, yaw_deg)
	for lx: float in [-0.22, 0.22]:
		for lz: float in [-0.55, 0.55]:
			_cyl(b, "vc", pos + basis * Vector3(lx * s, 0.38 * s, lz * s),
				0.075 * s, 0.78 * s, col.darkened(0.15), 6)
	var neck_a := pos + basis * Vector3(0, 1.25 * s, 0.72 * s)
	var head := pos + basis * Vector3(0, 1.78 * s, 1.05 * s)
	_beam(b, "vc", neck_a, head, 0.30 * s, col)
	_box(b, "vc", head + basis * Vector3(0, 0.05 * s, 0.22 * s),
		Vector3(0.34 * s, 0.38 * s, 0.62 * s), col.lightened(0.08),
		yaw_deg)
	for ex: float in [-0.24, 0.24]:
		_cone(b, "vc", head + basis * Vector3(ex * s, 0.18 * s, -0.05 * s),
			0.11 * s, 0.30 * s, belly, 5)
	if antlers:
		for ax: float in [-0.16, 0.16]:
			var base := head + basis * Vector3(ax * s, 0.24 * s, 0)
			_beam(b, "vc", base,
				base + basis * Vector3(ax * 1.6 * s, 0.75 * s, -0.25 * s),
				0.07 * s, Color(0.72, 0.62, 0.48))
			_beam(b, "vc",
				base + basis * Vector3(ax * 0.8 * s, 0.38 * s, -0.12 * s),
				base + basis * Vector3(ax * 2.2 * s, 0.62 * s, 0.18 * s),
				0.05 * s, Color(0.72, 0.62, 0.48))
	_cone(b, "vc", pos + basis * Vector3(0, 1.15 * s, -0.78 * s),
		0.13 * s, 0.4 * s, belly, 5)

func _forest_undergrowth(b: Dictionary, rect: Rect2,
		seed_val: int) -> void:
	var rng := _rng(seed_val)
	for i in range(int(120 * _detail)):
		var px := rng.randf_range(rect.position.x,
			rect.position.x + rect.size.x)
		var pz := rng.randf_range(rect.position.y,
			rect.position.y + rect.size.y)
		if not _forest_road_clear(px, pz, 9.0):
			continue
		var roll := rng.randf()
		if roll < 0.55:
			_bush(b, Vector3(px, 0, pz), rng.randf_range(0.7, 1.7),
				Color(0.20, 0.44, 0.18).lerp(Color(0.45, 0.58, 0.22),
					rng.randf()))
		elif roll < 0.8:
			_rock(b, Vector3(px, 0, pz), rng.randf_range(0.5, 1.6), rng)
		else:
			_cone(b, "leaf", Vector3(px, 0, pz), 0.7,
				rng.randf_range(1.0, 1.8), Color(0.24, 0.50, 0.22), 6)

# ============================================================ trees (MultiMesh)
func _tree_mesh(species: int) -> ArrayMesh:
	var b := {"batches": {}, "colliders": [], "deck": []}
	if species == 0: # pine: trunk + 3 layered cones
		_cyl(b, "vc", Vector3(0, 1.1, 0), 0.24, 2.2,
			Color(0.42, 0.30, 0.20), 6)
		_cone(b, "vc", Vector3(0, 1.7, 0), 2.05, 3.4,
			Color(0.13, 0.36, 0.17), 8)
		_cone(b, "vc", Vector3(0, 3.5, 0), 1.55, 3.0,
			Color(0.16, 0.42, 0.20), 8)
		_cone(b, "vc", Vector3(0, 5.2, 0), 1.0, 2.6,
			Color(0.20, 0.48, 0.23), 8)
	elif species == 1: # oak: trunk + 3 canopy blobs
		_cyl(b, "vc", Vector3(0, 1.5, 0), 0.34, 3.0,
			Color(0.45, 0.33, 0.22), 7)
		_beam(b, "vc", Vector3(0, 2.6, 0), Vector3(1.1, 3.9, 0.3),
			0.34, Color(0.45, 0.33, 0.22))
		_beam(b, "vc", Vector3(0, 2.6, 0), Vector3(-1.0, 3.8, -0.4),
			0.34, Color(0.45, 0.33, 0.22))
		_sphere(b, "vc", Vector3(0, 5.1, 0), 2.35,
			Color(0.22, 0.48, 0.20), 0.88, 9, 6)
		_sphere(b, "vc", Vector3(1.5, 4.3, 0.5), 1.55,
			Color(0.28, 0.54, 0.22), 0.88, 8, 5)
		_sphere(b, "vc", Vector3(-1.45, 4.4, -0.5), 1.45,
			Color(0.18, 0.42, 0.18), 0.88, 8, 5)
	else: # poplar/birch: pale slim trunk + tall teardrop canopy
		_cyl(b, "vc", Vector3(0, 1.9, 0), 0.17, 3.8,
			Color(0.82, 0.80, 0.74), 6)
		_sphere(b, "vc", Vector3(0, 5.6, 0), 1.25,
			Color(0.38, 0.62, 0.26), 1.9, 8, 6)
		_cone(b, "vc", Vector3(0, 7.2, 0), 0.75, 1.9,
			Color(0.44, 0.68, 0.30), 7)
	var st: SurfaceTool = b.batches["vc"]
	return st.commit()

func _scatter_trees(b: Dictionary, node: Node3D, rect: Rect2,
		count: int, seed_val: int, pines_only := false) -> void:
	var rng := _rng(seed_val)
	var by_species: Array = [[], [], [], []] # pine, oak, poplar, autumn oak
	var placed := 0
	var guard := 0
	var target := int(count * _detail)
	while placed < target and guard < target * 32:
		guard += 1
		var px := rng.randf_range(rect.position.x,
			rect.position.x + rect.size.x)
		var pz := rng.randf_range(rect.position.y,
			rect.position.y + rect.size.y)
		if not _forest_road_clear(px, pz, 15.0):
			continue
		if _dist_to_loop(px, pz) < 24.0:
			continue
		if absf(px - 350.0) < 70.0 and pz > 1060.0 and pz < 1790.0:
			continue # river gorge
		var roll := rng.randf()
		var species := 0
		if not pines_only:
			if roll < 0.42:
				species = 0
			elif roll < 0.72:
				species = 1
			elif roll < 0.88:
				species = 2
			else:
				species = 3
		var s := rng.randf_range(0.85, 1.65)
		if species == 0:
			s *= rng.randf_range(1.0, 1.35)
		var xf := Transform3D(
			Basis(Vector3.UP, rng.randf() * TAU)
				.scaled(Vector3(s, s * rng.randf_range(0.9, 1.25), s)),
			Vector3(px, -0.1, pz))
		by_species[species].append(xf)
		# Trunk collider only near roads (deep-forest trees are scenery)
		if not _forest_road_clear(px, pz, 30.0):
			_collider(b, Vector3(px, 1.6, pz), Vector3(0.9, 3.4, 0.9))
		placed += 1
	var tints := [Color.WHITE, Color.WHITE, Color.WHITE,
		Color(1.55, 0.72, 0.30)] # autumn oak via material tint
	for species in range(4):
		var list: Array = by_species[species]
		if list.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _tree_mesh(1 if species == 3 else species)
		mm.instance_count = list.size()
		for i in range(list.size()):
			mm.set_instance_transform(i, list[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Trees_%d_%d" % [seed_val, species]
		mmi.multimesh = mm
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.albedo_color = tints[species]
		mat.albedo_texture = load(
			"res://Assets/City/Realistic/wall_detail.png")
		mat.uv1_triplanar = true
		mat.uv1_world_triplanar = true
		mat.uv1_scale = Vector3(0.4, 0.4, 0.4)
		mat.roughness = 0.92
		mmi.material_override = mat
		mmi.visibility_range_end = 680.0 if _detail >= 0.8 else 500.0
		mmi.visibility_range_end_margin = 70.0
		mmi.visibility_range_fade_mode = \
			GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if _detail < 0.8:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.custom_aabb = AABB(Vector3(-400, -5, 800),
			Vector3(1600, 60, 1500))
		node.add_child(mmi)

# ============================================================ wildlife
func _make_birds(node: Node3D, centre: Vector3, count: int,
		seed_val: int) -> void:
	var rng := _rng(seed_val)
	var wing_mesh := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3(0, 0, 0.55), Vector3(0.18, 0, -0.45),
		Vector3(-0.18, 0, -0.45)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([
		Vector3.UP, Vector3.UP, Vector3.UP])
	wing_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.16, 0.18, 0.24)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i in range(count):
		var bird := Node3D.new()
		bird.name = "WsDBird"
		for side: float in [-1.0, 1.0]:
			var wing := MeshInstance3D.new()
			wing.mesh = wing_mesh
			wing.material_override = mat
			wing.scale = Vector3(2.6 * side, 1.0, 1.6)
			wing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			wing.visibility_range_end = 420.0
			bird.add_child(wing)
		node.add_child(bird)
		_birds.append({"node": bird, "centre": centre,
			"r": rng.randf_range(38.0, 95.0),
			"h": rng.randf_range(-4.0, 9.0),
			"speed": rng.randf_range(0.10, 0.20)
				* (1.0 if rng.randf() < 0.5 else -1.0),
			"phase": rng.randf() * TAU})

func _make_butterflies(node: Node3D, centre: Vector3, count: int,
		seed_val: int) -> void:
	var rng := _rng(seed_val)
	var cols := [Color(0.95, 0.55, 0.15), Color(0.45, 0.65, 1.0),
		Color(0.95, 0.85, 0.30), Color(0.90, 0.45, 0.75)]
	for i in range(count):
		var bf := Node3D.new()
		bf.name = "WsDButterfly"
		var mat := StandardMaterial3D.new()
		mat.albedo_color = cols[i % cols.size()]
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		for side: float in [-1.0, 1.0]:
			var wing := MeshInstance3D.new()
			var qm := QuadMesh.new()
			qm.size = Vector2(0.34, 0.26)
			qm.orientation = PlaneMesh.FACE_Y
			wing.mesh = qm
			wing.material_override = mat
			wing.position.x = 0.17 * side
			wing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			wing.visibility_range_end = 90.0
			bf.add_child(wing)
		node.add_child(bf)
		_butterflies.append({"node": bf, "centre": centre,
			"r": rng.randf_range(4.0, 16.0),
			"speed": rng.randf_range(0.35, 0.7),
			"phase": rng.randf() * TAU})

func _animate_wildlife(_delta: float) -> void:
	for i in range(_birds.size() - 1, -1, -1):
		var bd: Dictionary = _birds[i]
		var bird = bd.node
		if not is_instance_valid(bird):
			_birds.remove_at(i)
			continue
		var a: float = bd.phase + _time * bd.speed
		var pos: Vector3 = bd.centre + Vector3(cos(a) * bd.r,
			bd.h + sin(_time * 0.7 + bd.phase) * 1.6, sin(a) * bd.r)
		bird.global_position = pos
		var tangent := Vector3(-sin(a), 0, cos(a)) * signf(bd.speed)
		bird.rotation.y = atan2(-tangent.x, -tangent.z)
		var flap := sin(_time * 9.0 + bd.phase * 3.0) * 0.55
		if bird.get_child_count() >= 2:
			(bird.get_child(0) as Node3D).rotation.z = flap
			(bird.get_child(1) as Node3D).rotation.z = -flap
	for i in range(_butterflies.size() - 1, -1, -1):
		var bd2: Dictionary = _butterflies[i]
		var bf = bd2.node
		if not is_instance_valid(bf):
			_butterflies.remove_at(i)
			continue
		var a2: float = bd2.phase + _time * bd2.speed
		bf.global_position = bd2.centre + Vector3(cos(a2) * bd2.r,
			sin(_time * 2.3 + bd2.phase) * 0.7, sin(a2 * 1.3) * bd2.r)
		bf.rotation.y = -a2
		var flap2 := sin(_time * 16.0 + bd2.phase * 5.0) * 0.9
		if bf.get_child_count() >= 2:
			(bf.get_child(0) as Node3D).rotation.z = flap2
			(bf.get_child(1) as Node3D).rotation.z = -flap2

# ============================================================ race
func _ring(pos: Vector3, radius: float, col: Color,
		label_text: String) -> Node3D:
	var node := Node3D.new()
	node.position = pos
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = radius - 0.22
	tm.outer_radius = radius
	tm.rings = 40
	tm.ring_segments = 8
	mi.mesh = tm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(col.r, col.g, col.b, 0.9)
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 1.6
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	mi.rotation_degrees.x = 90.0
	mi.position.y = radius * 0.62
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 950.0
	node.add_child(mi)
	# Light pillar so the next checkpoint reads from far away
	var beam := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.55
	cm.bottom_radius = 0.55
	cm.height = 46.0
	cm.radial_segments = 10
	beam.mesh = cm
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(col.r, col.g, col.b, 0.20)
	bmat.emission_enabled = true
	bmat.emission = col
	bmat.emission_energy_multiplier = 1.2
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	beam.material_override = bmat
	beam.position.y = 23.0
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.visibility_range_end = 1100.0
	node.add_child(beam)
	var label := Label3D.new()
	label.text = label_text
	label.font_size = 56
	label.pixel_size = 0.005
	label.modulate = col.lightened(0.35)
	label.outline_size = 10
	label.outline_modulate = Color(0, 0, 0, 0.9)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position.y = radius * 1.3 + 2.2
	label.visibility_range_end = 300.0
	node.add_child(label)
	add_child(node)
	return node

func try_start_race() -> bool:
	if _race_state != "" or not _in_vehicle():
		return false
	if _focus_pos().distance_to(RACE_START) >= 55.0:
		return false
	_race_state = "countdown"
	_countdown = 3.2
	_race_t = 0.0
	_cp = 0
	for ring in _rings:
		if is_instance_valid(ring):
			ring.queue_free()
	_rings.clear()
	for i in range(RACE_CPS.size()):
		var is_finish := i == RACE_CPS.size() - 1
		_rings.append(_ring(RACE_CPS[i] + Vector3(0, 0.3, 0),
			9.0 if is_finish else 7.5,
			Color(1.0, 0.85, 0.25) if is_finish
				else Color(0.35, 0.95, 0.55),
			"🏁 FINISH" if is_finish
				else "CP %d · %s" % [i + 1, CP_NAMES[i]]))
	_set_gps(RACE_CPS[0], "Race CP 1 · " + CP_NAMES[0])
	_feedback("🏁 Desert Canyon Grand Tour — straight, curves, "
		+ "serpentine, bridge, forest finish!")
	return true

func _end_race(finished: bool) -> void:
	for ring in _rings:
		if is_instance_valid(ring):
			ring.queue_free()
	_rings.clear()
	if finished:
		_race_state = "finished"
		_finish_t = 9.0
		var best := float(_cfg.get_value("race", "best", 0.0))
		var is_best := best <= 0.0 or _race_t < best
		if is_best:
			_cfg.set_value("race", "best", _race_t)
			_cfg.save(SAVE_PATH)
		if _director:
			_director.call("add_cash", 1500, "Desert Canyon Grand Tour")
			if _director.has_method("snd_stinger"):
				_director.call("snd_stinger", "mission_complete")
		_flash("🏁 FINISH  %s%s  +1500 CR" % [_fmt_time(_race_t),
			"  (NEW BEST!)" if is_best else ""])
		_feedback("🏁 Grand Tour complete in %s — welcome to "
			% _fmt_time(_race_t) + "Pinewood Forest!")
	else:
		_race_state = ""
		_feedback("🏁 Race abandoned.")
		if _race_label:
			_race_label.visible = false

func _fmt_time(t: float) -> String:
	return "%d:%05.2f" % [int(t) / 60, fmod(t, 60.0)]

func _race_tick(delta: float) -> void:
	if _race_state == "":
		return
	if _race_state == "finished":
		_finish_t -= delta
		if _race_label:
			_race_label.text = "🏁 Desert Canyon Grand Tour  %s  BEST %s" \
				% [_fmt_time(_race_t),
				_fmt_time(float(_cfg.get_value("race", "best", 0.0)))]
			_race_label.visible = true
		if _finish_t <= 0.0:
			_race_state = ""
			if _race_label:
				_race_label.visible = false
		return
	var focus := _focus_pos()
	if _race_state == "countdown":
		_countdown -= delta
		if _race_label:
			_race_label.text = "🏁 Desert Canyon Grand Tour — %d" \
				% maxi(1, int(ceil(_countdown)))
			_race_label.visible = true
		if _countdown <= 0.0:
			_race_state = "running"
			_flash("🏁 GO!")
		return
	_race_t += delta
	if _race_t > 600.0:
		_end_race(false)
		return
	# Pulse the next checkpoint ring
	if _cp < _rings.size() and is_instance_valid(_rings[_cp]):
		var s := 1.0 + sin(_time * 3.2) * 0.07
		(_rings[_cp] as Node3D).scale = Vector3.ONE * s
	if _cp < RACE_CPS.size() \
			and focus.distance_to(RACE_CPS[_cp]) < 44.0:
		_cp += 1
		if _cp >= RACE_CPS.size():
			_end_race(true)
			return
		_flash("✔ CP %d/%d · %s — %s" % [_cp, RACE_CPS.size(),
			CP_NAMES[_cp - 1], _fmt_time(_race_t)])
		if _director and _director.has_method("snd_pickup"):
			_director.call("snd_pickup")
		_set_gps(RACE_CPS[_cp], "Race CP %d · %s"
			% [_cp + 1, CP_NAMES[_cp]])
	if _race_label:
		var best := float(_cfg.get_value("race", "best", 0.0))
		_race_label.text = "🏁 Grand Tour  ⏱ %s  CP %d/%d%s" % [
			_fmt_time(_race_t), _cp, RACE_CPS.size(),
			"  BEST " + _fmt_time(best) if best > 0.0 else ""]
		_race_label.visible = true
