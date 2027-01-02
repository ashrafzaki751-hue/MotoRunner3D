extends Node3D

## Program 8 Part B2 — World Expansion (land).
## Harbor Bridge + Harbor Island (north) and Desert Highway + desert
## (south-west), built as distance-streamed procedural chunks in the
## coastal-district pattern: nothing here exists at spawn (the root
## lazy-loads this script on first approach), each chunk builds when
## the focus comes within its build radius and frees beyond its free
## radius, one build per frame. Geometry is batched SurfaceTool per
## shared material (~8 draw calls per chunk), vertex-coloured, with
## one in-house sign atlas; the asphalt texture is the city's own
## already-resident one. Layout numbers live in WorldExpansionData.

const Data := preload("res://Scripts/CityV2/WorldExpansionData.gd")
const SIGN_ATLAS := "res://Assets/CityV2/Textures/expansion_signs_atlas.png"
const ASPHALT_TEX := "res://Assets/City/Realistic/asphalt_albedo.png"

# Sign atlas cells (px in 1024x1024) -> UV rects.
const SIGNS := {
	"harbor_bridge": Rect2(0, 0, 512, 205),
	"harbor_island": Rect2(512, 0, 512, 205),
	"desert_highway": Rect2(0, 205, 512, 205),
	"exit1_gas": Rect2(512, 205, 256, 205),
	"exit2_rest": Rect2(768, 205, 256, 205),
	"motocity": Rect2(0, 410, 512, 205),
	"gas_food_motel": Rect2(512, 410, 512, 205),
	"sahara_fuel": Rect2(0, 615, 512, 205),
	"desert_rose": Rect2(512, 615, 512, 205),
	"speed90": Rect2(0, 820, 204, 204),
	"viewpoint": Rect2(204, 820, 512, 204),
	"turnaround": Rect2(716, 820, 308, 204),
}

const C_CONCRETE := Color(0.78, 0.80, 0.82)
const C_CONCRETE_D := Color(0.58, 0.60, 0.63)
const C_WHITE := Color(0.95, 0.96, 0.97)
const C_TEAL := Color(0.05, 0.55, 0.62)
const C_STEEL := Color(0.42, 0.46, 0.50)
const C_RAIL := Color(0.72, 0.75, 0.78)
const C_YELLOW := Color(0.98, 0.78, 0.18)
const C_SAND := Color(0.72, 0.58, 0.38) # PHASE9 sunlit sand
const C_SAND_D := Color(0.52, 0.38, 0.22)
const C_ROCK := Color(0.55, 0.48, 0.42)
const C_CACTUS := Color(0.22, 0.52, 0.30)
const C_BUSH := Color(0.55, 0.55, 0.32)
const C_PALM := Color(0.17, 0.42, 0.22) # PROF17 wsC
const C_BARK := Color(0.45, 0.34, 0.24)
const C_GRASS := Color(0.20, 0.46, 0.18) # PHASE9 green heart, not dry yellow
const C_RED := Color(0.72, 0.18, 0.16)
const C_CREAM := Color(0.96, 0.90, 0.78)
const C_POOL := Color(0.15, 0.62, 0.78)

var _mats: Dictionary = {}
var _chunks: Dictionary = {} # id -> {node, centre, build_r, free_r}
var _built: Dictionary = {}  # id -> Node3D
var _focus := Vector3.ZERO
var _detail := 1.0 # quality density factor, read at chunk build
var _tumble: Array = []
var _time := 0.0

func _ready() -> void:
	_init_materials()
	_define_chunks()
	_make_tumbleweeds()

func _init_materials() -> void:
	var vc := StandardMaterial3D.new()
	vc.vertex_color_use_as_albedo = true
	vc.albedo_texture = load("res://Assets/City/Realistic/wall_detail.png") # P13 grain
	vc.uv1_triplanar = true
	vc.uv1_world_triplanar = true
	vc.uv1_scale = Vector3(0.35, 0.35, 0.35)
	vc.roughness = 0.90
	_mats["vc_far"] = vc
	_mats["vc_near"] = vc
	var asphalt := StandardMaterial3D.new()
	asphalt.albedo_texture = load(ASPHALT_TEX)
	asphalt.albedo_color = Color(0.94, 0.96, 0.99) # P13 asphalt_02
	asphalt.normal_enabled = true
	asphalt.normal_texture = load("res://Assets/City/Realistic/asphalt_normal.png")
	asphalt.normal_scale = 0.7
	asphalt.roughness_texture = load("res://Assets/City/Realistic/asphalt_roughness.png")
	asphalt.roughness = 0.94
	asphalt.set("texture_repeat", 1) # TEXTURE_REPEAT_ENABLED
	_mats["asphalt"] = asphalt
	CityCellBuilder.register_wet_material(asphalt, 1.0) # P11-WS4 wet roads
	var sand := StandardMaterial3D.new()
	sand.vertex_color_use_as_albedo = true
	sand.albedo_texture = load("res://Assets/Nature/Phase9/coast_sand_diff_512.jpg") # PHASE9 ready CC0
	sand.uv1_triplanar = true
	sand.uv1_world_triplanar = true
	sand.uv1_scale = Vector3(0.06, 0.06, 0.06)
	sand.normal_enabled = true
	sand.normal_texture = load("res://Assets/City/Realistic/desert_sand_normal.png")
	sand.normal_scale = 0.5
	sand.roughness = 0.97
	_mats["sand"] = sand
	var sign := StandardMaterial3D.new()
	sign.albedo_texture = load(SIGN_ATLAS)
	sign.roughness = 0.55
	sign.emission_enabled = true
	sign.emission_texture = sign.albedo_texture
	sign.emission_energy_multiplier = 0.18 # P13 day signs do not glow
	_mats["sign"] = sign
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.22, 0.36, 0.46, 0.62) # P13 photographic glass
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.metallic = 0.55
	glass.roughness = 0.16
	_mats["glass"] = glass
	var led := StandardMaterial3D.new()
	led.albedo_color = Color(1.0, 0.97, 0.88)
	led.emission_enabled = true
	led.emission = Color(1.0, 0.95, 0.82)
	led.emission_energy_multiplier = 1.1
	_mats["led"] = led
	# Phase 4 WS-B vegetation/terrain batches. Palm bark + rock are
	# new CC0 downloads (Poly Haven, 512px, credited in CREDITS.md);
	# grass/leaf/frond reuse the city's already-resident CC0 textures,
	# so they add no residency. All triplanar or alpha-cutout, batched
	# per chunk like everything else here.
	var bark := StandardMaterial3D.new()
	bark.vertex_color_use_as_albedo = true
	bark.albedo_texture = load("res://Assets/Environment/palm_bark_albedo.png")
	bark.normal_enabled = true
	bark.normal_texture = load("res://Assets/Environment/palm_bark_normal.png")
	bark.normal_scale = 0.7
	bark.uv1_triplanar = true
	bark.uv1_world_triplanar = true
	bark.uv1_scale = Vector3(0.55, 0.55, 0.55)
	bark.roughness = 0.94
	_mats["bark"] = bark
	var rock := StandardMaterial3D.new()
	rock.vertex_color_use_as_albedo = true
	rock.albedo_texture = load("res://Assets/Environment/rock_albedo.png")
	rock.normal_enabled = true
	rock.normal_texture = load("res://Assets/Environment/rock_normal.png")
	rock.normal_scale = 0.8
	rock.uv1_triplanar = true
	rock.uv1_world_triplanar = true
	rock.uv1_scale = Vector3(0.4, 0.4, 0.4)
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
	_mats["frond"] = _wind_alpha_material(
		"res://Assets/CityV2/Textures/city_palm_frond_albedo.png", 0.20)
	_mats["leaf"] = _wind_alpha_material(
		"res://Assets/CityV2/Textures/city_leaf_cutout_albedo.png", 0.09)

## Phase 4 WS-B: alpha-cutout foliage with wind sway (same shader
## family as the city cell builder's, owned here for expansion chunks).
func _wind_alpha_material(tex_path: String, sway: float) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform float sway_amp = 0.12;
varying vec3 world_pos;
varying vec4 vcol;
void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_pos = wp;
	vcol = COLOR;
	float weight = clamp(1.0 - UV.y, 0.0, 1.0);
	float gust = sin(TIME * 2.1 + wp.x * 0.27 + wp.z * 0.23)
		+ 0.35 * sin(TIME * 4.3 + wp.x * 0.7);
	VERTEX.x += gust * sway_amp * weight;
	VERTEX.z += cos(TIME * 1.6 + wp.z * 0.31) * sway_amp * 0.65 * weight;
	VERTEX.y += sin(TIME * 3.2 + wp.x * 0.5 + wp.z * 0.5) * sway_amp * 0.18 * weight;
}
void fragment() {
	float cam_d = distance(CAMERA_POSITION_WORLD, world_pos);
	if (cam_d < 2.4) {
		float keep = smoothstep(0.9, 2.4, cam_d);
		float bayer = fract(sin(dot(floor(FRAGCOORD.xy), vec2(12.9898, 78.233))) * 43758.5453);
		if (bayer > keep) discard;
	}
	vec4 tex = texture(albedo_tex, UV);
	if (tex.a < 0.34) discard;
	float ao_grad = mix(0.66, 1.14, 1.0 - UV.y);
	ALBEDO = tex.rgb * vcol.rgb * ao_grad * 1.28;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ROUGHNESS = 0.86;
	SPECULAR = 0.22;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("albedo_tex", load(tex_path))
	mat.set_shader_parameter("sway_amp", sway)
	return mat

# P9-WS3 task 5: vc_near 430 -> 620 (vegetation/dressing pop-in)
const VIS := {"vc_far": 1250.0, "vc_near": 620.0, "asphalt": 950.0,
	"sand": 1150.0, "sign": 560.0, "glass": 430.0, "led": 430.0,
	"bark": 620.0, "rock": 700.0, "grass": 1150.0, "frond": 620.0,
	"leaf": 520.0}
const NO_SHADOW := ["asphalt", "sand", "sign", "glass", "led", "grass"]

func _define_chunks() -> void:
	# id, centre, build radius, free radius
	var defs := [
		["bridge_approach", Vector3(-50, 0, -850), 800.0, 1000.0],
		["bridge_span1", Vector3(-50, 0, -1250), 900.0, 1100.0],
		["bridge_span2", Vector3(-50, 0, -1650), 900.0, 1100.0],
		["island", Vector3(-50, 0, -2150), 870.0, 1070.0],
		["hwy_city", Vector3(-750, 0, 920), 780.0, 980.0],
		["hwy_gas", Vector3(-800, 0, 1450), 740.0, 940.0],
		["hwy_mid", Vector3(-750, 0, 1950), 720.0, 920.0],
		["desert_motel", Vector3(-700, 0, 2320), 740.0, 940.0],
		["desert_end", Vector3(-750, 0, 2700), 740.0, 940.0],
	]
	for d in defs:
		_chunks[d[0]] = {"centre": d[1], "build_r": d[2], "free_r": d[3]}

## Called every frame by CoastalTestRoot with the player focus.
func update_streaming(focus: Vector3) -> void:
	_focus = focus
	# Free far chunks first (cheap), then build at most one.
	for id in _built.keys():
		var c: Dictionary = _chunks[id]
		if Vector2(focus.x - c.centre.x, focus.z - c.centre.z).length() > c.free_r:
			(_built[id] as Node).queue_free()
			_built.erase(id)
	var best := ""
	var best_d := 1.0e9
	for id in _chunks.keys():
		if _built.has(id):
			continue
		var c: Dictionary = _chunks[id]
		var d := Vector2(focus.x - c.centre.x, focus.z - c.centre.z).length()
		if d <= c.build_r and d < best_d:
			best = id
			best_d = d
	if best != "":
		_build_chunk(best)

func built_chunk_ids() -> Array:
	var ids := _built.keys()
	ids.sort()
	return ids

## Harness/census: build everything now.
func force_build_all() -> void:
	for id in _chunks.keys():
		if not _built.has(id):
			_build_chunk(id)

func _quality_detail() -> float:
	var s := get_tree().get_first_node_in_group("settings") if is_inside_tree() else null
	if s != null and "current_level" in s:
		match int(s.current_level):
			0: return 0.55
			2: return 1.25
	return 1.0

func _build_chunk(id: String) -> void:
	_detail = _quality_detail()
	var b := {"batches": {}, "colliders": []}
	match id:
		"bridge_approach":
			_bridge_deck(b, -772.0, -1050.0)
			_bridge_approach_extras(b)
		"bridge_span1":
			_bridge_deck(b, -1050.0, -1450.0)
			_bridge_tower(b, -1220.0)
		"bridge_span2":
			_bridge_deck(b, -1450.0, -1950.0)
			_bridge_tower(b, -1580.0)
		"island":
			_island(b)
		"hwy_city":
			_highway(b, 680.0, 1200.0, true)
			_hwy_city_extras(b)
		"hwy_gas":
			_highway(b, 1200.0, 1700.0, false)
			_gas_station(b)
		"hwy_mid":
			_highway(b, 1700.0, 2150.0, false)
			_hwy_mid_extras(b)
		"desert_motel":
			_desert_road(b, 2150.0, 2520.0)
			_motel(b)
		"desert_end":
			_desert_road(b, 2520.0, 2680.0)
			_turnaround(b)
	var node := Node3D.new()
	node.name = "Expansion_" + id
	var vis_scale := 0.78 if _detail < 0.8 else 1.0
	for batch_name in b.batches.keys():
		var st: SurfaceTool = b.batches[batch_name]
		var mesh := st.commit()
		if mesh == null:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Batch_" + batch_name
		mi.mesh = mesh
		mi.material_override = _mats[batch_name]
		mi.visibility_range_end = float(VIS[batch_name]) * (1.0 if batch_name == "vc_near" else vis_scale)
		mi.visibility_range_end_margin = 60.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if NO_SHADOW.has(batch_name):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(mi)
	# Colliders: one deck body (camera passthrough, like the city
	# bridge decks) + one solid body for barriers/buildings.
	var deck_body := StaticBody3D.new()
	deck_body.name = "ExpansionDeckCol"
	deck_body.add_to_group("cam_passthrough")
	var solid_body := StaticBody3D.new()
	solid_body.name = "ExpansionSolidCol"
	# P8-B3: island sea-wall ring in its own body so SeaLifeModule can
	# grant the hero (only) a swim-past exception; cars still stop.
	var sea_wall_body := StaticBody3D.new()
	sea_wall_body.name = "ExpansionSeaWallCol"
	sea_wall_body.add_to_group("sea_wall")
	for col in b.colliders:
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = col[1]
		cs.shape = shape
		cs.transform = col[0]
		if int(col[2]) == 2:
			sea_wall_body.add_child(cs)
		elif int(col[2]) == 1:
			deck_body.add_child(cs)
		else:
			solid_body.add_child(cs)
	if deck_body.get_child_count() > 0:
		node.add_child(deck_body)
	if solid_body.get_child_count() > 0:
		node.add_child(solid_body)
	if sea_wall_body.get_child_count() > 0:
		node.add_child(sea_wall_body)
	add_child(node)
	_built[id] = node

# ============================================================ batch helpers
func _st(b: Dictionary, batch: String) -> SurfaceTool:
	if not b.batches.has(batch):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_color(Color.WHITE)
		b.batches[batch] = st
	return b.batches[batch]

func _tri(st: SurfaceTool, a: Vector3, bb: Vector3, c: Vector3,
		col: Color, n: Vector3) -> void:
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(a)
	st.add_vertex(bb)
	st.add_vertex(c)

func _quad4(st: SurfaceTool, a: Vector3, bb: Vector3, c: Vector3,
		d: Vector3, col: Color) -> void:
	# a-b-c-d around the perimeter; normal from winding.
	var n := (bb - a).cross(d - a)
	if n.length_squared() < 0.000001:
		return
	n = n.normalized()
	_tri(st, a, bb, c, col, n)
	_tri(st, a, c, d, col, n)

func _box(b: Dictionary, batch: String, centre: Vector3, size: Vector3,
		col: Color, yaw_deg := 0.0, pitch_deg := 0.0, roll_deg := 0.0) -> void:
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg)) \
		* Basis(Vector3.RIGHT, deg_to_rad(pitch_deg)) \
		* Basis(Vector3.FORWARD, deg_to_rad(roll_deg))
	var xf := Transform3D(basis, centre)
	var h := size * 0.5
	var st := _st(b, batch)
	var faces := [
		[Vector3(0, 0, 1), Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)],
		[Vector3(0, 0, -1), Vector3(h.x, -h.y, -h.z), Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z)],
		[Vector3(1, 0, 0), Vector3(h.x, -h.y, h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z)],
		[Vector3(-1, 0, 0), Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, -h.y, h.z), Vector3(-h.x, h.y, h.z), Vector3(-h.x, h.y, -h.z)],
		[Vector3(0, 1, 0), Vector3(-h.x, h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z)],
		[Vector3(0, -1, 0), Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z)],
	]
	for f in faces:
		var n: Vector3 = basis * f[0]
		st.set_normal(n)
		st.set_color(col)
		var p: Array = []
		for i in range(1, 5):
			p.append(xf * f[i])
		st.add_vertex(p[0]); st.add_vertex(p[2]); st.add_vertex(p[1])
		st.add_vertex(p[0]); st.add_vertex(p[3]); st.add_vertex(p[2])

func _beam(b: Dictionary, batch: String, a: Vector3, c: Vector3,
		thick: float, col: Color, thick_y := -1.0) -> void:
	var dir := c - a
	var len := dir.length()
	if len < 0.01:
		return
	dir /= len
	var up := Vector3.UP if absf(dir.y) < 0.92 else Vector3.RIGHT
	var side := dir.cross(up).normalized()
	var up2 := side.cross(dir).normalized()
	var basis := Basis(side, up2, -dir)
	var ty := thick if thick_y < 0.0 else thick_y
	_box_xf(b, batch, Transform3D(basis, (a + c) * 0.5),
		Vector3(thick, ty, len), col)

func _box_xf(b: Dictionary, batch: String, xf: Transform3D,
		size: Vector3, col: Color) -> void:
	var h := size * 0.5
	var st := _st(b, batch)
	var faces := [
		[Vector3(0, 0, 1), Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)],
		[Vector3(0, 0, -1), Vector3(h.x, -h.y, -h.z), Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z)],
		[Vector3(1, 0, 0), Vector3(h.x, -h.y, h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z)],
		[Vector3(-1, 0, 0), Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, -h.y, h.z), Vector3(-h.x, h.y, h.z), Vector3(-h.x, h.y, -h.z)],
		[Vector3(0, 1, 0), Vector3(-h.x, h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z)],
		[Vector3(0, -1, 0), Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z)],
	]
	for f in faces:
		st.set_normal(xf.basis * f[0])
		st.set_color(col)
		var p: Array = []
		for i in range(1, 5):
			p.append(xf * f[i])
		st.add_vertex(p[0]); st.add_vertex(p[2]); st.add_vertex(p[1])
		st.add_vertex(p[0]); st.add_vertex(p[3]); st.add_vertex(p[2])

func _cyl(b: Dictionary, batch: String, centre: Vector3, r_bot: float,
		r_top: float, height: float, col: Color, sides := 9,
		cap_top := true) -> void:
	var st := _st(b, batch)
	var y0 := centre.y - height * 0.5
	var y1 := centre.y + height * 0.5
	for i in range(sides):
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		var p0 := Vector3(centre.x + cos(a0) * r_bot, y0, centre.z + sin(a0) * r_bot)
		var p1 := Vector3(centre.x + cos(a1) * r_bot, y0, centre.z + sin(a1) * r_bot)
		var p2 := Vector3(centre.x + cos(a1) * r_top, y1, centre.z + sin(a1) * r_top)
		var p3 := Vector3(centre.x + cos(a0) * r_top, y1, centre.z + sin(a0) * r_top)
		_quad4(st, p0, p1, p2, p3, col)
		if cap_top and r_top > 0.01:
			_tri(st, Vector3(centre.x, y1, centre.z), p2, p3, col, Vector3.UP)

func _sphere(b: Dictionary, batch: String, centre: Vector3, r: float,
		col: Color, squash_y := 1.0, yaw_deg := 0.0) -> void:
	var st := _st(b, batch)
	var rings := 5
	var segs := 9
	var yaw := deg_to_rad(yaw_deg)
	for ri in range(rings):
		var t0 := PI * float(ri) / float(rings)
		var t1 := PI * float(ri + 1) / float(rings)
		for si in range(segs):
			var a0 := TAU * float(si) / float(segs) + yaw
			var a1 := TAU * float(si + 1) / float(segs) + yaw
			var pts: Array = []
			for tt in [t0, t1]:
				for aa in [a0, a1]:
					pts.append(centre + Vector3(
						sin(tt) * cos(aa) * r,
						cos(tt) * r * squash_y,
						sin(tt) * sin(aa) * r))
			_quad4(st, pts[0], pts[1], pts[3], pts[2], col)

## Phase 4 WS-B: one alpha foliage quad (palm frond / bush cluster).
## a/b are the base corners (UV.y=1, no sway), c/d the tip corners.
func _foliage_quad(b: Dictionary, batch: String, a: Vector3, bb: Vector3,
		c: Vector3, d: Vector3, col: Color) -> void:
	var st := _st(b, batch)
	var n := (bb - a).cross(d - a)
	n = n.normalized() if n.length_squared() > 0.000001 else Vector3.UP
	var pts := [a, bb, c, d]
	var uvs := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	for idx in [0, 1, 2, 0, 2, 3]:
		st.set_normal(n)
		st.set_color(col)
		st.set_uv(uvs[idx])
		st.add_vertex(pts[idx])

## Flat ribbon along a centreline (road surface). UVs in metres/9 so
## the city asphalt texture tiles at city scale.
func _ribbon(b: Dictionary, batch: String, pts: Array, width: float,
		col: Color, skirt := 0.0) -> void:
	var st := _st(b, batch)
	var dist := 0.0
	for i in range(pts.size() - 1):
		var a: Vector3 = pts[i]
		var c: Vector3 = pts[i + 1]
		var dir := Vector3(c.x - a.x, 0.0, c.z - a.z)
		var seg_len := dir.length()
		if seg_len < 0.01:
			continue
		dir /= seg_len
		var side := Vector3(-dir.z, 0.0, dir.x) * width * 0.5
		var a0 := a - side
		var a1 := a + side
		var c0 := c - side
		var c1 := c + side
		var uv := [Vector2(0, dist / 9.0), Vector2(width / 9.0, dist / 9.0),
			Vector2(width / 9.0, (dist + seg_len) / 9.0),
			Vector2(0, (dist + seg_len) / 9.0)]
		var quad := [a0, a1, c1, c0]
		st.set_normal(Vector3.UP)
		st.set_color(col)
		for idx in [0, 2, 1, 0, 3, 2]:
			st.set_uv(uv[idx])
			st.add_vertex(quad[idx])
		if skirt > 0.0:
			_quad4(st, a1, c1, c1 + Vector3(0, -skirt, 0),
				a1 + Vector3(0, -skirt, 0), col.darkened(0.25))
			_quad4(st, c0, a0, a0 + Vector3(0, -skirt, 0),
				c0 + Vector3(0, -skirt, 0), col.darkened(0.25))
		dist += seg_len

func _collider(b: Dictionary, centre: Vector3, size: Vector3,
		yaw_deg := 0.0, pitch_deg := 0.0, deck := false,
		sea_wall := false) -> void:
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg)) \
		* Basis(Vector3.RIGHT, deg_to_rad(pitch_deg))
	# kind: 0 solid, 1 deck (cam passthrough), 2 sea wall (P8-B3)
	var kind := 2 if sea_wall else (1 if deck else 0)
	b.colliders.append([Transform3D(basis, centre), size, kind])

func _sign_quad(b: Dictionary, centre: Vector3, w: float, h: float,
		sign_id: String, yaw_deg: float) -> void:
	var r: Rect2 = SIGNS[sign_id]
	var uv0 := Vector2(r.position.x / 1024.0, r.position.y / 1024.0)
	var uv1 := Vector2((r.position.x + r.size.x) / 1024.0,
		(r.position.y + r.size.y) / 1024.0)
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var st := _st(b, "sign")
	# Front (+Z local) and back (mirrored UV so text reads correctly).
	for flip in [0, 1]:
		var sgn := 1.0 if flip == 0 else -1.0
		var corners := [Vector3(-w * 0.5 * sgn, -h * 0.5, 0.06 * sgn),
			Vector3(w * 0.5 * sgn, -h * 0.5, 0.06 * sgn),
			Vector3(w * 0.5 * sgn, h * 0.5, 0.06 * sgn),
			Vector3(-w * 0.5 * sgn, h * 0.5, 0.06 * sgn)]
		var uvs := [Vector2(uv0.x, uv1.y), Vector2(uv1.x, uv1.y),
			Vector2(uv1.x, uv0.y), Vector2(uv0.x, uv0.y)]
		st.set_normal(basis * Vector3(0, 0, sgn))
		st.set_color(Color.WHITE)
		for idx in [0, 2, 1, 0, 3, 2]:
			st.set_uv(uvs[idx])
			st.add_vertex(centre + basis * corners[idx])

## Roadside sign: backing board + atlas face + posts to the ground.
func _sign(b: Dictionary, pos: Vector3, w: float, h: float,
		sign_id: String, yaw_deg: float, ground_y := 0.0) -> void:
	_box(b, "vc_near", pos, Vector3(w + 0.15, h + 0.15, 0.10),
		Color(0.16, 0.18, 0.20), yaw_deg)
	_sign_quad(b, pos, w, h, sign_id, yaw_deg)
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	for sx in [-0.32, 0.32]:
		var top := pos + basis * Vector3(w * sx, -h * 0.5, -0.08)
		_beam(b, "vc_near", Vector3(top.x, ground_y, top.z), top,
			0.14, C_STEEL)

func _lamp(b: Dictionary, pos: Vector3, yaw_deg: float, height := 9.0,
		double_arm := false) -> void:
	_cyl(b, "vc_near", pos + Vector3(0, height * 0.5, 0), 0.14, 0.10,
		height, C_STEEL, 7)
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var arms := [1.0, -1.0] if double_arm else [1.0]
	for s in arms:
		var tip := pos + basis * Vector3(2.6 * s, height - 0.15, 0)
		_beam(b, "vc_near", pos + Vector3(0, height - 0.4, 0), tip,
			0.11, C_STEEL)
		_box(b, "led", tip + Vector3(0, -0.10, 0),
			Vector3(1.15, 0.10, 0.34), Color.WHITE, yaw_deg)

func _palm(b: Dictionary, pos: Vector3, scale_f := 1.0,
		lean_deg := 6.0, yaw_deg := 0.0) -> void:
	# Phase 4 WS-B: real palm-bark trunk (segmented, ringed) + alpha
	# frond quads with wind sway, replacing the solid beam fronds.
	var lean := Basis(Vector3.UP, deg_to_rad(yaw_deg)) \
		* Basis(Vector3.RIGHT, deg_to_rad(lean_deg))
	var top := pos + lean * Vector3(0, 5.6 * scale_f, 0)
	var prev := pos
	for i in range(1, 5):
		var t := float(i) / 4.0
		var p := pos + lean * Vector3(0, 5.6 * scale_f * t, 0) \
			+ lean * Vector3(0.35 * scale_f * t * t, 0, 0)
		_beam(b, "bark", prev, p, lerpf(0.42, 0.26, t) * scale_f,
			Color(1.05, 0.98, 0.90))
		prev = p
	top = prev
	# Coconut cluster under the crown.
	for i in range(4):
		var a := TAU * float(i) / 4.0 + yaw_deg * 0.05
		_sphere(b, "vc_near", top + Vector3(cos(a) * 0.30, -0.22, sin(a) * 0.30) * scale_f,
			0.17 * scale_f, Color(0.42, 0.34, 0.18), 0.9)
	var fronds := 9
	for i in range(fronds):
		var a := TAU * float(i) / float(fronds) + yaw_deg * 0.02 \
			+ 0.13 * sin(float(i) * 2.7 + yaw_deg)
		var dir := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-sin(a), 0, cos(a))
		var len_f := (3.4 + 0.45 * sin(float(i) * 1.9 + yaw_deg * 0.3)) * scale_f
		var mid := top + dir * len_f * 0.52 + Vector3(0, 0.62 * scale_f, 0)
		var tip := top + dir * len_f + Vector3(0, -0.75 * scale_f, 0)
		var w0 := 0.42 * scale_f
		var w1 := 0.30 * scale_f
		var tint := Color(0.92, 1.05, 0.88).lerp(Color(1.10, 1.08, 0.80),
			0.5 + 0.5 * sin(float(i) * 3.1 + yaw_deg))
		_foliage_quad(b, "frond", top - side * w0 * 0.4, top + side * w0 * 0.4,
			mid + side * w0, mid - side * w0, tint)
		_foliage_quad(b, "frond", mid - side * w0, mid + side * w0,
			tip + side * w1, tip - side * w1, tint.darkened(0.08))

func _cactus(b: Dictionary, pos: Vector3, scale_f := 1.0,
		yaw_deg := 0.0) -> void:
	var h := 3.4 * scale_f
	_cyl(b, "vc_near", pos + Vector3(0, h * 0.5, 0), 0.34 * scale_f,
		0.30 * scale_f, h, C_CACTUS, 8)
	_sphere(b, "vc_near", pos + Vector3(0, h, 0), 0.31 * scale_f,
		C_CACTUS, 0.7)
	# Phase 4 WS-B: rib shading stripes + a desert flower crown.
	for i in range(6):
		var ra := TAU * float(i) / 6.0 + deg_to_rad(yaw_deg)
		_beam(b, "vc_near",
			pos + Vector3(cos(ra) * 0.33, 0.15, sin(ra) * 0.33) * scale_f,
			pos + Vector3(cos(ra) * 0.29, h - 0.1, sin(ra) * 0.29) * scale_f,
			0.07 * scale_f, C_CACTUS.darkened(0.28))
	_sphere(b, "vc_near", pos + Vector3(0, h + 0.24 * scale_f, 0),
		0.15 * scale_f, Color(0.88, 0.36, 0.42), 0.75)
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	for s in [1.0, -1.0]:
		var sh := pos + basis * Vector3(0.30 * scale_f * s, h * (0.55 + 0.14 * s), 0)
		var elbow := sh + basis * Vector3(0.62 * scale_f * s, 0, 0)
		var hand := elbow + Vector3(0, 1.05 * scale_f, 0)
		_beam(b, "vc_near", sh, elbow, 0.30 * scale_f, C_CACTUS)
		_beam(b, "vc_near", elbow, hand, 0.30 * scale_f, C_CACTUS)
		_sphere(b, "vc_near", hand, 0.16 * scale_f, C_CACTUS, 0.8)

func _rock(b: Dictionary, pos: Vector3, scale_f: float,
		rng: RandomNumberGenerator) -> void:
	# Phase 4 WS-B: real rock texture (triplanar) + a companion stone.
	_sphere(b, "rock", pos + Vector3(0, scale_f * 0.32, 0), scale_f,
		Color(1.02, 0.98, 0.94).lerp(Color(0.88, 0.80, 0.72), rng.randf()),
		0.62, rng.randf() * 360.0)
	_sphere(b, "rock", pos + Vector3(scale_f * 0.85, scale_f * 0.16, scale_f * 0.4),
		scale_f * 0.45, Color(0.95, 0.90, 0.84), 0.6, rng.randf() * 360.0)

func _bush(b: Dictionary, pos: Vector3, scale_f: float,
		rng: RandomNumberGenerator) -> void:
	# Phase 4 WS-B: crossed leaf-cutout clusters over twig stems,
	# replacing the bare beam star. Tint varies per bush (anti-twin).
	for i in range(4):
		var a := rng.randf() * TAU
		var tip := pos + Vector3(cos(a) * 0.55, 0.55, sin(a) * 0.55) * scale_f
		_beam(b, "vc_near", pos + Vector3(0, 0.05, 0), tip,
			0.08 * scale_f, Color(0.36, 0.30, 0.22), 0.12 * scale_f)
	var tint := Color(0.85, 0.95, 0.72).lerp(Color(1.18, 1.05, 0.66), rng.randf())
	for i in range(3):
		var a := rng.randf() * TAU
		var dir := Vector3(cos(a), 0, sin(a)) * 0.85 * scale_f
		var h := rng.randf_range(0.95, 1.35) * scale_f
		_foliage_quad(b, "leaf",
			pos - dir + Vector3(0, 0.04, 0), pos + dir + Vector3(0, 0.04, 0),
			pos + dir * 0.82 + Vector3(0, h, 0), pos - dir * 0.82 + Vector3(0, h, 0),
			tint)

func _rng(seed_val: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_val
	return r

# ============================================================ bridge
func _bridge_deck(b: Dictionary, z_from: float, z_to: float) -> void:
	var x := Data.BRIDGE_X
	var pts: Array = []
	var z := z_from
	while z > z_to:
		pts.append(Vector3(x, Data.bridge_deck_y(z) + 0.04, z))
		z -= 25.0
	pts.append(Vector3(x, Data.bridge_deck_y(z_to) + 0.04, z_to))
	_ribbon(b, "asphalt", pts, 17.0, Color.WHITE, 0.0)
	# Walkways outside the barriers + teal edge stripe.
	for s in [1.0, -1.0]:
		var wpts: Array = []
		for p in pts:
			wpts.append(Vector3(x + 8.05 * s, p.y + 0.05, p.z))
		_ribbon(b, "vc_far", wpts, 1.15, C_CONCRETE, 0.0)
	# Lane markings: centre double-yellow (on median), lane dashes.
	for i in range(pts.size() - 1):
		var a: Vector3 = pts[i]
		var c: Vector3 = pts[i + 1]
		var mid := (a + c) * 0.5
		var pitch := rad_to_deg(atan2(c.y - a.y, a.z - c.z))
		# Deck slab + fascia.
		_box(b, "vc_far", mid + Vector3(0, -0.72, 0),
			Vector3(17.7, 1.15, 24.6), C_CONCRETE, 0.0, pitch)
		_box(b, "vc_far", mid + Vector3(0, -0.32, 0),
			Vector3(17.85, 0.30, 24.6), C_TEAL, 0.0, pitch)
		# Collider top flush with deck profile (no step at ramp foot).
		_collider(b, mid + Vector3(0, -0.64, 0),
			Vector3(17.7, 1.2, 25.8), 0.0, pitch, true)
		# Median barrier.
		_box(b, "vc_near", mid + Vector3(0, 0.48, 0),
			Vector3(0.62, 0.92, 25.4), C_CONCRETE_D, 0.0, pitch)
		_collider(b, mid + Vector3(0, 0.48, 0),
			Vector3(0.7, 1.0, 25.6), 0.0, pitch)
		# Side barriers: concrete base + steel rails + posts.
		for s in [1.0, -1.0]:
			var bx: float = x + 7.55 * s
			_box(b, "vc_near", Vector3(bx, mid.y + 0.30, mid.z),
				Vector3(0.45, 0.60, 25.4), C_CONCRETE, 0.0, pitch)
			for ry in [0.82, 1.12]:
				_box(b, "vc_near", Vector3(bx, mid.y + ry, mid.z),
					Vector3(0.10, 0.13, 25.4), C_RAIL, 0.0, pitch)
			_collider(b, Vector3(bx, mid.y + 0.62, mid.z),
				Vector3(0.55, 1.3, 25.6), 0.0, pitch)
			for pz in [a.z - 6.0, a.z - 18.0]:
				var py := Data.bridge_deck_y(pz)
				_box(b, "vc_near", Vector3(bx, py + 0.85, pz),
					Vector3(0.13, 0.62, 0.13), C_STEEL)
		# Outer railing on walkway edge.
		for s in [1.0, -1.0]:
			var rx: float = x + 8.62 * s
			_box(b, "vc_near", Vector3(rx, mid.y + 1.05, mid.z),
				Vector3(0.09, 0.11, 25.4), C_TEAL, 0.0, pitch)
		# Lane dashes (both carriageways) every other segment.
		if i % 2 == 0:
			for lx in [-4.0, 4.0]:
				_box(b, "vc_near", Vector3(x + lx, mid.y + 0.035, mid.z),
					Vector3(0.18, 0.03, 7.0), C_WHITE, 0.0, pitch)
		for lx in [-6.9, 6.9]:
			_box(b, "vc_near", Vector3(x + lx, mid.y + 0.03, mid.z),
				Vector3(0.16, 0.03, 25.2), C_WHITE, 0.0, pitch)
	# Median lamps + piers.
	var lz := z_from - 30.0
	while lz > z_to:
		_lamp(b, Vector3(x, Data.bridge_deck_y(lz) + 0.9, lz), 0.0, 8.2, true)
		lz -= 60.0
	var pz2 := ceilf(z_from / 100.0) * 100.0
	while pz2 > z_to:
		var dy := Data.bridge_deck_y(pz2)
		if dy > 3.0:
			for s in [1.0, -1.0]:
				_cyl(b, "vc_far", Vector3(x + 6.4 * s, (dy - 2.0) * 0.5, pz2),
					1.15, 1.0, dy + 0.5, C_CONCRETE_D, 10)
				_collider(b, Vector3(x + 6.4 * s, dy * 0.5, pz2),
					Vector3(2.4, dy + 2.0, 2.4))
			_box(b, "vc_far", Vector3(x, dy - 1.7, pz2),
				Vector3(15.5, 1.1, 2.2), C_CONCRETE_D)
		pz2 -= 100.0

func _bridge_tower(b: Dictionary, tz: float) -> void:
	var x := Data.BRIDGE_X
	var deck_y := Data.BRIDGE_DECK_Y
	for s in [1.0, -1.0]:
		var lx: float = x + 8.9 * s
		# Tapered legs (two stacked, slightly inward-leaning segments).
		_box(b, "vc_far", Vector3(lx, 14.0, tz), Vector3(2.5, 32.0, 3.4), C_WHITE)
		_box(b, "vc_far", Vector3(lx - 0.45 * s, 44.0, tz),
			Vector3(2.1, 30.0, 2.9), C_WHITE, 0.0, 0.0, 1.7 * s)
		_box(b, "vc_far", Vector3(lx - 0.75 * s, 59.5, tz),
			Vector3(2.3, 1.6, 3.1), C_TEAL)
		_collider(b, Vector3(lx, 20.0, tz), Vector3(2.8, 44.0, 3.8))
		# Cable stays fanning to deck anchors both ways.
		for k in range(6):
			var top_y := 34.0 + float(k) * 4.6
			var reach := 34.0 + float(k) * 26.0
			for dir_s in [1.0, -1.0]:
				var anchor_z: float = tz + reach * dir_s
				var ay := Data.bridge_deck_y(anchor_z) + 0.9
				_beam(b, "vc_far",
					Vector3(lx - 0.5 * s, top_y, tz),
					Vector3(x + 8.15 * s, ay, anchor_z), 0.15, C_WHITE)
	# Cross beams between legs.
	for by in [deck_y + 4.5, 38.0, 56.0]:
		_box(b, "vc_far", Vector3(x, by, tz), Vector3(19.5, 1.7, 2.6), C_WHITE)
	_box(b, "vc_far", Vector3(x, deck_y + 4.5, tz),
		Vector3(19.5, 0.5, 2.75), C_TEAL)

func _bridge_approach_extras(b: Dictionary) -> void:
	var x := Data.BRIDGE_X
	# Gateway gantry over the northbound approach, before the ramp.
	for s in [1.0, -1.0]:
		_cyl(b, "vc_far", Vector3(x + 9.3 * s, 4.6, -735.0), 0.32, 0.26, 9.2, C_TEAL, 9)
		_collider(b, Vector3(x + 9.3 * s, 4.6, -735.0), Vector3(0.8, 9.2, 0.8))
	_box(b, "vc_far", Vector3(x, 9.3, -735.0), Vector3(19.4, 0.55, 0.55), C_TEAL)
	_sign(b, Vector3(x + 3.4, 7.35, -735.0), 9.6, 2.5, "harbor_bridge", 0.0, 6.1)
	_sign(b, Vector3(x - 4.6, 7.35, -735.0), 6.4, 2.5, "speed90", 0.0, 6.1)
	# Roadside direction signs.
	_sign(b, Vector3(x + 11.5, 3.4, -660.0), 6.8, 2.7, "harbor_island", 0.0)
	_sign(b, Vector3(x - 12.5, 3.4, -715.0), 6.8, 2.7, "motocity", 180.0)
	# Approach embankment walls where the ramp is low.
	for s in [1.0, -1.0]:
		for i in range(6):
			var z0 := -790.0 - float(i) * 45.0
			var dy := Data.bridge_deck_y(z0 - 22.0)
			if dy < 0.6:
				continue
			_box(b, "vc_far", Vector3(x + 9.4 * s, dy * 0.5 - 0.3, z0 - 22.0),
				Vector3(1.1, dy + 0.6, 46.0), C_CONCRETE_D)

# ============================================================ island
func _island_ground_y(px: float, pz: float) -> float:
	var dx := (px - Data.ISLAND_CENTRE.x) / Data.ISLAND_RADII.x
	var dz := (pz - Data.ISLAND_CENTRE.y) / Data.ISLAND_RADII.y
	var r := sqrt(dx * dx + dz * dz)
	if r < 0.72:
		return 1.5
	if r < 0.92:
		return lerpf(1.5, 0.55, (r - 0.72) / 0.20)
	return lerpf(0.55, -1.1, clampf((r - 0.92) / 0.14, 0.0, 1.0))

func _island(b: Dictionary) -> void:
	var rng := _rng(8151)
	# Landmass: vertex-coloured grid. Phase 4 WS-B: the grass heart
	# uses the real grass texture batch, the rim keeps coast sand.
	var st_sand := _st(b, "sand")
	var st_grass := _st(b, "grass")
	var step := 20.0
	var gx := Data.ISLAND_CENTRE.x - 320.0
	while gx < Data.ISLAND_CENTRE.x + 320.0:
		var gz := Data.ISLAND_CENTRE.y - 260.0
		while gz < Data.ISLAND_CENTRE.y + 260.0:
			var corners := [Vector2(gx, gz), Vector2(gx + step, gz),
				Vector2(gx + step, gz + step), Vector2(gx, gz + step)]
			var pts: Array = []
			var cols: Array = []
			var inside := false
			for c2 in corners:
				var dx: float = (c2.x - Data.ISLAND_CENTRE.x) / Data.ISLAND_RADII.x
				var dz: float = (c2.y - Data.ISLAND_CENTRE.y) / Data.ISLAND_RADII.y
				var r := sqrt(dx * dx + dz * dz)
				if r < 1.06:
					inside = true
				pts.append(Vector3(c2.x, _island_ground_y(c2.x, c2.y), c2.y))
				var jitter := 0.94 + 0.10 * fposmod(
					sin(c2.x * 12.9898 + c2.y * 78.233) * 43758.5453, 1.0)
				var col := C_GRASS.lerp(C_SAND,
					clampf((r - 0.78) / 0.18, 0.0, 1.0)) # PHASE9 grass to near rim
				cols.append(col * jitter)
			if inside:
				var rc := Vector2(gx + step * 0.5 - Data.ISLAND_CENTRE.x,
					gz + step * 0.5 - Data.ISLAND_CENTRE.y)
				var rr := sqrt(pow(rc.x / Data.ISLAND_RADII.x, 2.0)
					+ pow(rc.y / Data.ISLAND_RADII.y, 2.0))
				var st: SurfaceTool = st_grass if rr < 0.80 else st_sand
				st.set_normal(Vector3.UP)
				for idx in [0, 1, 2, 0, 2, 3]:
					# Grass batch: near-white tint so the texture reads;
					# sand batch keeps the green->sand vertex blend.
					st.set_color(Color(0.52, 0.82, 0.46) * (0.94 + 0.10 * fposmod(
						sin(pts[idx].x * 12.9898 + pts[idx].z * 78.233) * 43758.5453, 1.0))
						if rr < 0.80 else cols[idx])
					st.add_vertex(pts[idx])
			gz += step
		gx += step
	# P10 WS2: the old 560x420 flat slab (top 1.55) floated metres
	# above the sloped shore visual and past the ellipse over open
	# water — an invisible floor/wall ring that trapped swimmers
	# and drivers at the rim. Plateau slab now covers the built
	# heart only; a sloped collider ring follows the shore visual
	# down to the waterline so hero/bike/car can climb ashore.
	_collider(b, Vector3(Data.ISLAND_CENTRE.x, 0.55, Data.ISLAND_CENTRE.y),
		Vector3(440.0, 2.0, 340.0), 0.0, 0.0, true)
	for i in range(28):
		var a := TAU * float(i) / 28.0
		var mx := Data.ISLAND_CENTRE.x + cos(a) * Data.ISLAND_RADII.x * 0.87
		var mz := Data.ISLAND_CENTRE.y + sin(a) * Data.ISLAND_RADII.y * 0.87
		var ix := Data.ISLAND_CENTRE.x + cos(a) * Data.ISLAND_RADII.x * 0.70
		var iz := Data.ISLAND_CENTRE.y + sin(a) * Data.ISLAND_RADII.y * 0.70
		var ox := Data.ISLAND_CENTRE.x + cos(a) * Data.ISLAND_RADII.x * 1.04
		var oz := Data.ISLAND_CENTRE.y + sin(a) * Data.ISLAND_RADII.y * 1.04
		var run := Vector2(ox - ix, oz - iz).length()
		var pitch := rad_to_deg(atan2(
			_island_ground_y(ix, iz) - _island_ground_y(ox, oz), run))
		_collider(b, Vector3(mx, _island_ground_y(mx, mz) - 0.6, mz),
			Vector3(68.0, 1.2, run + 6.0),
			rad_to_deg(atan2(cos(a), sin(a))), pitch, true)
	# Edge rock ring + barrier: rocks visual, collider ring segments.
	# P8-B3: sea-wall kind — cars stop, the hero swims past to shore.
	for i in range(40):
		var a := TAU * float(i) / 40.0
		var px := Data.ISLAND_CENTRE.x + cos(a) * Data.ISLAND_RADII.x * 0.985
		var pz := Data.ISLAND_CENTRE.y + sin(a) * Data.ISLAND_RADII.y * 0.985
		if i % 2 == 0:
			_rock(b, Vector3(px, 0.1, pz), rng.randf_range(1.6, 2.8), rng)
		var yaw := rad_to_deg(atan2(-cos(a), sin(a)))
		_collider(b, Vector3(px, 1.0, pz), Vector3(46.0, 2.6, 2.0), yaw,
			0.0, false, true)
	# Landing road + loop road.
	var landing: Array = []
	var lz := -1930.0
	while lz >= Data.LOOP_Z1:
		landing.append(Vector3(Data.BRIDGE_X, Data.ISLAND_Y + 0.04, lz))
		lz -= 25.0
	_ribbon(b, "asphalt", landing, 14.0, Color.WHITE, 0.35)
	var loop_pts: Array = []
	var corners_c := [Vector2(Data.LOOP_X1 - Data.LOOP_R, Data.LOOP_Z1 - Data.LOOP_R),
		Vector2(Data.LOOP_X1 - Data.LOOP_R, Data.LOOP_Z0 + Data.LOOP_R),
		Vector2(Data.LOOP_X0 + Data.LOOP_R, Data.LOOP_Z0 + Data.LOOP_R),
		Vector2(Data.LOOP_X0 + Data.LOOP_R, Data.LOOP_Z1 - Data.LOOP_R)]
	var angs := [[PI * 0.5, 0.0], [0.0, -PI * 0.5],
		[-PI * 0.5, -PI], [PI, PI * 0.5]]
	loop_pts.append(Vector3(Data.LOOP_X0 + Data.LOOP_R, Data.ISLAND_Y + 0.04, Data.LOOP_Z1))
	loop_pts.append(Vector3(Data.LOOP_X1 - Data.LOOP_R, Data.ISLAND_Y + 0.04, Data.LOOP_Z1))
	for ci in range(4):
		for i in range(1, 7):
			var a: float = lerpf(float(angs[ci][0]), float(angs[ci][1]), float(i) / 6.0)
			var p: Vector2 = corners_c[ci] + Vector2(cos(a), sin(a)) * Data.LOOP_R
			loop_pts.append(Vector3(p.x, Data.ISLAND_Y + 0.04, p.y))
		if ci == 0:
			loop_pts.append(Vector3(Data.LOOP_X1, Data.ISLAND_Y + 0.04, Data.LOOP_Z0 + Data.LOOP_R))
		elif ci == 1:
			loop_pts.append(Vector3(Data.LOOP_X0 + Data.LOOP_R, Data.ISLAND_Y + 0.04, Data.LOOP_Z0))
		elif ci == 2:
			loop_pts.append(Vector3(Data.LOOP_X0, Data.ISLAND_Y + 0.04, Data.LOOP_Z1 - Data.LOOP_R))
	loop_pts.append(loop_pts[0])
	_ribbon(b, "asphalt", loop_pts, 13.0, Color.WHITE, 0.35)
	# Centre dashes + kerbs on the loop straights.
	for i in range(loop_pts.size() - 1):
		var a: Vector3 = loop_pts[i]
		var c: Vector3 = loop_pts[i + 1]
		if a.distance_to(c) > 30.0:
			var n := int(a.distance_to(c) / 12.0)
			for k in range(n):
				var p := a.lerp(c, float(k) / float(n))
				var yaw := rad_to_deg(atan2(-(c.x - a.x), -(c.z - a.z)))
				_box(b, "vc_near", p + Vector3(0, 0.03, 0),
					Vector3(0.18, 0.03, 4.5), C_YELLOW, yaw)
	# Landing gateway sign.
	for s in [1.0, -1.0]:
		_cyl(b, "vc_far", Vector3(Data.BRIDGE_X + 8.6 * s, 5.6, -1985.0),
			0.3, 0.24, 8.0, C_TEAL, 9)
	_box(b, "vc_far", Vector3(Data.BRIDGE_X, 9.7, -1985.0),
		Vector3(18.0, 0.5, 0.5), C_TEAL)
	_sign(b, Vector3(Data.BRIDGE_X, 7.9, -1985.0), 10.5, 2.6,
		"harbor_island", 0.0, 6.6)
	_sign(b, Vector3(Data.BRIDGE_X + 10.5, 3.6, -2055.0), 6.4, 2.6,
		"viewpoint", 0.0, Data.ISLAND_Y)
	# Resort hotel (east, inside loop) + pool.
	_building(b, Vector3(8.0, 1.5, -2180.0), Vector3(52.0, 15.0, 30.0),
		Color(0.94, 0.88, 0.76), C_TEAL, 90.0, 3)
	_cyl(b, "vc_near", Vector3(-32.0, 1.75, -2180.0), 9.0, 9.0, 0.5, C_POOL, 18)
	_cyl(b, "vc_near", Vector3(-32.0, 1.62, -2180.0), 9.7, 9.7, 0.28, C_CREAM, 18)
	_sign(b, Vector3(-20.0, 6.4, -2180.0), 9.0, 2.4, "harbor_island", -90.0, 1.5)
	# Cafe (west) + villas (north-east inside loop).
	_building(b, Vector3(-138.0, 1.5, -2180.0), Vector3(26.0, 6.5, 20.0),
		Color(0.97, 0.93, 0.84), C_RED, -90.0, 1)
	for i in range(3):
		_building(b, Vector3(-95.0 + float(i) * 55.0, 1.5, -2228.0),
			Vector3(24.0, 8.0, 18.0),
			[Color(0.96, 0.85, 0.72), Color(0.88, 0.92, 0.94),
				Color(0.95, 0.80, 0.78)][i],
			[Color(0.72, 0.36, 0.24), C_TEAL, Color(0.45, 0.40, 0.55)][i],
			0.0, 2)
	# Lighthouse on the NW point.
	var lh := Vector3(-252.0, 0.6, -2318.0)
	for i in range(5):
		_cyl(b, "vc_far", lh + Vector3(0, 2.6 + float(i) * 5.0, 0),
			3.1 - float(i) * 0.22, 2.9 - float(i) * 0.22, 5.0,
			C_WHITE if i % 2 == 0 else C_RED, 14)
	_cyl(b, "glass", lh + Vector3(0, 28.6, 0), 1.9, 1.9, 3.2, Color.WHITE, 12)
	_cyl(b, "vc_far", lh + Vector3(0, 31.6, 0), 2.6, 0.2, 3.0, C_RED, 12)
	_box(b, "led", lh + Vector3(0, 28.6, 0), Vector3(1.1, 1.6, 1.1), Color.WHITE)
	_collider(b, lh + Vector3(0, 8.0, 0), Vector3(6.4, 18.0, 6.4))
	# Viewpoint platform (west) with railing + benches.
	_box(b, "vc_near", Vector3(-238.0, 1.35, -2120.0),
		Vector3(26.0, 0.5, 34.0), C_CONCRETE)
	for i in range(7):
		var pz := -2136.0 + float(i) * 5.3
		_box(b, "vc_near", Vector3(-250.5, 2.1, pz), Vector3(0.12, 1.1, 0.12), C_STEEL)
	_box(b, "vc_near", Vector3(-250.5, 2.62, -2120.0), Vector3(0.10, 0.12, 33.0), C_TEAL)
	_collider(b, Vector3(-250.5, 2.0, -2120.0), Vector3(0.6, 1.6, 34.0))
	for pz in [-2130.0, -2120.0, -2110.0]:
		_box(b, "vc_near", Vector3(-244.0, 1.95, pz), Vector3(2.2, 0.14, 0.6), C_BARK)
		_box(b, "vc_near", Vector3(-244.0, 1.72, pz), Vector3(2.0, 0.35, 0.5), C_STEEL)
	# Palms, lamps, parking bays.
	var palm_spots := []
	for i in range(int(26.0 * _detail)):
		var a := rng.randf() * TAU
		var rr := rng.randf_range(0.55, 0.88)
		var px := Data.ISLAND_CENTRE.x + cos(a) * Data.ISLAND_RADII.x * rr
		var pz := Data.ISLAND_CENTRE.y + sin(a) * Data.ISLAND_RADII.y * rr
		if px > Data.LOOP_X0 - 14.0 and px < Data.LOOP_X1 + 14.0 \
				and pz > Data.LOOP_Z0 - 14.0 and pz < Data.LOOP_Z1 + 14.0:
			continue
		palm_spots.append(Vector3(px, _island_ground_y(px, pz), pz))
	for p_v in palm_spots:
		var p: Vector3 = p_v
		_palm(b, p, rng.randf_range(0.9, 1.25), rng.randf_range(3.0, 10.0),
			rng.randf() * 360.0)
	# Phase 4 WS-B: bush clusters + flower drifts on the lawns,
	# clear of the loop road; spacing-checked against palm spots.
	for i in range(int(46.0 * _detail)):
		var ba := rng.randf() * TAU
		var br := rng.randf_range(0.30, 0.86)
		var bx := Data.ISLAND_CENTRE.x + cos(ba) * Data.ISLAND_RADII.x * br
		var bz := Data.ISLAND_CENTRE.y + sin(ba) * Data.ISLAND_RADII.y * br
		if bx > Data.LOOP_X0 - 12.0 and bx < Data.LOOP_X1 + 12.0 \
				and bz > Data.LOOP_Z0 - 12.0 and bz < Data.LOOP_Z1 + 12.0:
			continue
		var bp := Vector3(bx, _island_ground_y(bx, bz), bz)
		var too_close := false
		for p_v in palm_spots:
			if bp.distance_to(p_v) < 7.0:
				too_close = true
				break
		if too_close:
			continue
		_bush(b, bp, rng.randf_range(0.9, 1.7), rng)
		if i % 3 == 0: # flower drift: small bright heads on stems
			for k in range(7):
				var fp := bp + Vector3(rng.randf_range(-2.4, 2.4), 0,
					rng.randf_range(-2.4, 2.4))
				fp.y = _island_ground_y(fp.x, fp.z)
				_beam(b, "vc_near", fp, fp + Vector3(0, 0.42, 0), 0.035,
					Color(0.24, 0.46, 0.22))
				_sphere(b, "vc_near", fp + Vector3(0, 0.50, 0), 0.11,
					[Color(0.92, 0.44, 0.52), Color(0.96, 0.78, 0.30),
					Color(0.94, 0.92, 0.88)][k % 3], 0.8)
	for lx in [-150.0, -50.0, 50.0]:
		_lamp(b, Vector3(lx, Data.ISLAND_Y, Data.LOOP_Z1 + 8.2), 180.0, 7.5)
		_lamp(b, Vector3(lx, Data.ISLAND_Y, Data.LOOP_Z0 - 8.2), 0.0, 7.5)
	for i in range(8):
		_box(b, "vc_near", Vector3(-150.0 + float(i) * 6.0, 1.68, -2052.0),
			Vector3(0.16, 0.03, 9.0), C_WHITE)

## Simple professional building: walls, roof slab, window bands,
## entrance canopy. yaw = facing direction of the front (+Z local).
func _building(b: Dictionary, pos: Vector3, size: Vector3, wall: Color,
		roof: Color, yaw_deg: float, floors: int) -> void:
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	_box(b, "vc_far", pos + Vector3(0, size.y * 0.5, 0), size, wall, yaw_deg)
	_box(b, "vc_far", pos + Vector3(0, size.y + 0.45, 0),
		Vector3(size.x + 1.6, 0.9, size.z + 1.6), roof, yaw_deg)
	_collider(b, pos + Vector3(0, size.y * 0.5, 0), size, yaw_deg)
	var fh := size.y / float(maxi(floors, 1))
	for f in range(floors):
		var wy := pos.y + fh * (float(f) + 0.58)
		# Window bands front + back.
		for s in [1.0, -1.0]:
			var c := pos + basis * Vector3(0, 0, (size.z * 0.5 + 0.06) * s)
			_box(b, "glass", Vector3(c.x, wy, c.z),
				Vector3(size.x * 0.86, fh * 0.42, 0.12),
				Color.WHITE, yaw_deg)
		for s in [1.0, -1.0]:
			var c := pos + basis * Vector3((size.x * 0.5 + 0.06) * s, 0, 0)
			_box(b, "glass", Vector3(c.x, wy, c.z),
				Vector3(0.12, fh * 0.42, size.z * 0.8),
				Color.WHITE, yaw_deg)
	# Entrance canopy + door (front).
	var door := pos + basis * Vector3(0, 0, size.z * 0.5 + 0.1)
	_box(b, "glass", Vector3(door.x, pos.y + 1.7, door.z),
		Vector3(3.4, 3.4, 0.16), Color.WHITE, yaw_deg)
	var can := pos + basis * Vector3(0, 0, size.z * 0.5 + 2.2)
	_box(b, "vc_near", Vector3(can.x, pos.y + 3.9, can.z),
		Vector3(9.0, 0.35, 4.6), roof, yaw_deg)

# ============================================================ highway/desert
func _desert_ground(b: Dictionary, z0: float, z1: float,
		x0 := -1300.0, x1 := -200.0) -> void:
	# Phase 4 WS-B: real grass texture on the city-side verge cells,
	# sand texture beyond; vertex tint still blends the transition.
	var st_sand := _st(b, "sand")
	var st_grass := _st(b, "grass")
	var step := 25.0
	var gx := x0
	while gx < x1:
		var gz := z0
		while gz < z1:
			var corners := [Vector2(gx, gz), Vector2(gx + step, gz),
				Vector2(gx + step, gz + step), Vector2(gx, gz + step)]
			var st: SurfaceTool = st_grass if gz + step * 0.5 < 1180.0 else st_sand
			st.set_normal(Vector3.UP)
			var quad: Array = []
			var cols: Array = []
			for c2 in corners:
				quad.append(Vector3(c2.x, 0.0, c2.y))
				var sand_t := clampf((c2.y - 1120.0) / 380.0, 0.0, 1.0)
				var jitter := 0.93 + 0.12 * fposmod(
					sin(c2.x * 12.9898 + c2.y * 78.233) * 43758.5453, 1.0)
				if gz + step * 0.5 < 1180.0:
					cols.append(Color(0.92, 1.0, 0.88).lerp(C_SAND, sand_t * 0.55) * jitter)
				else:
					cols.append(C_GRASS.lerp(C_SAND, sand_t) * jitter)
			for idx in [0, 1, 2, 0, 2, 3]:
				st.set_color(cols[idx])
				st.add_vertex(quad[idx])
			gz += step
		gx += step
	_collider(b, Vector3((x0 + x1) * 0.5, -0.5, (z0 + z1) * 0.5),
		Vector3(x1 - x0, 1.0, z1 - z0), 0.0, 0.0, true)
	# Perimeter berms (professional boundary, no void): west/east/south
	# edges of the desert ground get a sand ridge + rock line.
	if x0 <= -1290.0:
		_berm(b, Vector3(x0 + 8.0, 0.0, (z0 + z1) * 0.5), z1 - z0, 0.0)
	if x1 >= -210.0 and z0 > 1000.0:
		# WS-D: gap where Canyon Road / serpentine crosses the berm.
		if z0 < 1640.0:
			var bz1 := minf(z1, 1640.0)
			_berm(b, Vector3(x1 - 8.0, 0.0, (z0 + bz1) * 0.5),
				bz1 - z0, 0.0)
		if z1 > 1840.0:
			var bz0 := maxf(z0, 1840.0)
			_berm(b, Vector3(x1 - 8.0, 0.0, (bz0 + z1) * 0.5),
				z1 - bz0, 0.0)
	if z1 >= 2860.0:
		_berm(b, Vector3((x0 + x1) * 0.5, 0.0, z1 - 8.0), x1 - x0, 90.0)

func _berm(b: Dictionary, centre: Vector3, length: float,
		yaw_deg: float) -> void:
	var n := int(length / 46.0)
	var rng := _rng(int(centre.x * 3.0 + centre.z))
	for i in range(n):
		var t := -length * 0.5 + 23.0 + float(i) * 46.0
		var off := Vector3(t, 0, 0) if yaw_deg > 45.0 else Vector3(0, 0, t)
		_sphere(b, "sand", centre + off + Vector3(0, -1.2, 0),
			rng.randf_range(20.0, 27.0), C_SAND_D, 0.16, rng.randf() * 360.0)
		if i % 2 == 0:
			_rock(b, centre + off + Vector3(rng.randf_range(-4, 4), 0.6,
				rng.randf_range(-4, 4)), rng.randf_range(1.8, 3.0), rng)
	_collider(b, centre + Vector3(0, 1.4, 0),
		Vector3(length, 3.2, 4.0) if yaw_deg > 45.0
		else Vector3(4.0, 3.2, length))

func _scatter_desert(b: Dictionary, z0: float, z1: float,
		seed_val: int) -> void:
	var rng := _rng(seed_val)
	var count := int((z1 - z0) / 9.0 * _detail)
	for i in range(count):
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		var px := Data.HWY_X + side * rng.randf_range(30.0, 430.0)
		var pz := rng.randf_range(z0, z1)
		if pz < 1030.0 and px > -1010.0:
			continue # still inside the city grid
		if px > -950.0 and px < -780.0 and pz > 1400.0 and pz < 1640.0:
			continue # gas station
		if px > -700.0 and px < -540.0 and pz > 2040.0 and pz < 2350.0:
			continue # motel / rest stop
		if px > -740.0 and pz > 1800.0 and pz < 2010.0:
			continue # WS-D Canyon Road corridor
		if Vector2(px, pz).distance_to(Data.TURN_CENTRE) < 78.0:
			continue
		var roll := rng.randf()
		if roll < 0.30:
			_cactus(b, Vector3(px, 0, pz), rng.randf_range(0.7, 1.5),
				rng.randf() * 360.0)
		elif roll < 0.58:
			_rock(b, Vector3(px, 0, pz), rng.randf_range(0.7, 2.6), rng)
		elif roll < 0.88:
			_bush(b, Vector3(px, 0, pz), rng.randf_range(0.8, 1.7), rng)
		else:
			_palm(b, Vector3(px, 0, pz), rng.randf_range(0.8, 1.1),
				rng.randf_range(2.0, 8.0), rng.randf() * 360.0)
	# Dunes (flattened mounds) well clear of the road.
	var dunes := int((z1 - z0) / 130.0 * _detail) + 1
	for i in range(dunes):
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		var px := Data.HWY_X + side * rng.randf_range(110.0, 420.0)
		var pz := rng.randf_range(z0, z1)
		if pz < 1030.0 and px > -1010.0:
			continue
		var r := rng.randf_range(26.0, 58.0)
		_sphere(b, "sand", Vector3(px, -r * 0.10, pz), r,
			C_SAND.lerp(C_SAND_D, rng.randf() * 0.6), 0.16,
			rng.randf() * 360.0)
		# P10 WS2: was a square box 1.3r wide with top at 0.13r —
		# invisible corners/height past the flattened-sphere visual
		# (top 0.06r). Honest footprint/top now; dunes are drive-over.
		_collider(b, Vector3(px, 0.0, pz),
			Vector3(r * 0.95, r * 0.12, r * 0.95))

func _guardrail(b: Dictionary, x: float, z0: float, z1: float) -> void:
	if z1 - z0 < 8.0:
		return
	for ry in [0.55, 0.85]:
		_box(b, "vc_near", Vector3(x, ry, (z0 + z1) * 0.5),
			Vector3(0.09, 0.26, z1 - z0), C_RAIL)
	var pz := z0 + 6.0
	while pz < z1:
		_box(b, "vc_near", Vector3(x, 0.42, pz), Vector3(0.16, 0.85, 0.16), C_STEEL)
		pz += 12.0
	_collider(b, Vector3(x, 0.55, (z0 + z1) * 0.5),
		Vector3(0.5, 1.15, z1 - z0))

func _median(b: Dictionary, z0: float, z1: float) -> void:
	if z1 - z0 < 8.0:
		return
	_box(b, "vc_near", Vector3(Data.HWY_X, 0.48, (z0 + z1) * 0.5),
		Vector3(0.85, 0.95, z1 - z0), C_CONCRETE_D)
	_box(b, "vc_near", Vector3(Data.HWY_X, 1.0, (z0 + z1) * 0.5),
		Vector3(0.5, 0.14, z1 - z0), C_YELLOW)
	_collider(b, Vector3(Data.HWY_X, 0.55, (z0 + z1) * 0.5),
		Vector3(1.0, 1.2, z1 - z0))

func _highway(b: Dictionary, z0: float, z1: float,
		city_edge: bool) -> void:
	_desert_ground(b, z0, z1, -1300.0, -560.0 if city_edge else -200.0)
	var div_z1 := minf(z1, 1985.0)
	if div_z1 > z0:
		for cx in [Data.HWY_X - 10.5, Data.HWY_X + 10.5]:
			var pts: Array = []
			var z := z0
			while z < div_z1:
				pts.append(Vector3(cx, 0.05, z))
				z += 50.0
			pts.append(Vector3(cx, 0.05, div_z1))
			_ribbon(b, "asphalt", pts, 15.0, Color.WHITE, 0.12)
			# Edge lines + lane dashes.
			for ex in [cx - 6.9, cx + 6.9]:
				_box(b, "vc_near", Vector3(ex, 0.09, (z0 + div_z1) * 0.5),
					Vector3(0.17, 0.03, div_z1 - z0), C_WHITE)
			var dz := z0 + 6.0
			while dz < div_z1 - 4.0:
				_box(b, "vc_near", Vector3(cx, 0.09, dz),
					Vector3(0.18, 0.03, 5.0), C_WHITE)
				dz += 14.0
		# Median (gaps: city junction, crossover at 1900).
		_median(b, maxf(z0, 792.0), minf(div_z1, 1884.0))
		_median(b, maxf(z0, 1916.0), minf(div_z1, 1952.0))
		# Outer guardrails (gaps: gas ramps west, stunt jump east).
		var west_x := Data.HWY_X - 19.2
		var east_x := Data.HWY_X + 19.2
		if z0 < 1200.0:
			_guardrail(b, west_x, maxf(z0, 800.0), minf(z1, 1280.0))
			_guardrail(b, east_x, maxf(z0, 800.0), minf(z1, 1115.0))
			_guardrail(b, east_x, 1185.0, minf(z1, 1200.0))
		elif z0 < 1700.0:
			_guardrail(b, east_x, z0, z1)
		else:
			_guardrail(b, west_x, maxf(z0, 1860.0), minf(z1, 1990.0))
			# WS-D: gap in the east rail for the Canyon Road turnoff.
			_guardrail(b, east_x, z0, minf(z1, 1870.0))
			_guardrail(b, east_x, maxf(z0, 1930.0), minf(z1, 1990.0))
		# Median lamps.
		var lz := z0 + 40.0
		while lz < div_z1:
			if lz > 800.0:
				_lamp(b, Vector3(Data.HWY_X, 0.95, lz), 0.0, 9.5, true)
			lz += 75.0
	if z1 > 1950.0:
		_desert_road_surface(b, maxf(z0, 1900.0), z1)
	_scatter_desert(b, z0, z1, int(z0 * 7.0) + 31)
	# Distance markers every 250 m (small green boards).
	var mz := ceilf(z0 / 250.0) * 250.0
	while mz < z1:
		if mz > 800.0:
			var side := 1.0 if int(mz / 250.0) % 2 == 0 else -1.0
			_box(b, "vc_near", Vector3(Data.HWY_X + 21.5 * side, 1.5, mz),
				Vector3(1.5, 1.1, 0.12), Color(0.0, 0.40, 0.25))
			_box(b, "vc_near", Vector3(Data.HWY_X + 21.5 * side, 1.62, mz),
				Vector3(1.2, 0.22, 0.14), C_WHITE)
			_box(b, "vc_near", Vector3(Data.HWY_X + 21.5 * side, 0.7, mz),
				Vector3(0.14, 1.4, 0.14), C_STEEL)
		mz += 250.0

func _desert_road_surface(b: Dictionary, z0: float, z1: float) -> void:
	var pts: Array = []
	var z := z0
	while z < z1:
		pts.append(Vector3(Data.HWY_X, 0.05, z))
		z += 50.0
	pts.append(Vector3(Data.HWY_X, 0.05, z1))
	_ribbon(b, "asphalt", pts, 13.0, Color.WHITE, 0.12)
	for ex in [Data.HWY_X - 5.9, Data.HWY_X + 5.9]:
		_box(b, "vc_near", Vector3(ex, 0.09, (z0 + z1) * 0.5),
			Vector3(0.17, 0.03, z1 - z0), C_WHITE)
	var dz := z0 + 5.0
	while dz < z1 - 4.0:
		_box(b, "vc_near", Vector3(Data.HWY_X, 0.09, dz),
			Vector3(0.20, 0.03, 4.5), C_YELLOW)
		dz += 13.0
	# Reflector posts.
	var pz := z0 + 20.0
	while pz < z1:
		for s in [1.0, -1.0]:
			_box(b, "vc_near", Vector3(Data.HWY_X + 7.6 * s, 0.5, pz),
				Vector3(0.14, 1.0, 0.14), C_WHITE)
			_box(b, "led", Vector3(Data.HWY_X + 7.6 * s, 0.92, pz),
				Vector3(0.20, 0.16, 0.20), Color(1.0, 0.45, 0.2))
		pz += 55.0

func _desert_road(b: Dictionary, z0: float, z1: float) -> void:
	_desert_ground(b, z0, z1)
	_desert_road_surface(b, z0, z1)
	_scatter_desert(b, z0, z1, int(z0 * 7.0) + 77)
	var lz := z0 + 60.0
	while lz < z1:
		_lamp(b, Vector3(Data.HWY_X + 8.6, 0.0, lz), 180.0, 8.5)
		lz += 130.0

func _hwy_city_extras(b: Dictionary) -> void:
	# Gantry over southbound carriageway leaving the city.
	for s in [1.0, -1.0]:
		_cyl(b, "vc_far", Vector3(Data.HWY_X + 19.6 * s, 4.8, 862.0),
			0.32, 0.26, 9.6, C_STEEL, 9)
		_collider(b, Vector3(Data.HWY_X + 19.6 * s, 4.8, 862.0),
			Vector3(0.8, 9.6, 0.8))
	_box(b, "vc_far", Vector3(Data.HWY_X, 9.7, 862.0),
		Vector3(40.0, 0.55, 0.55), C_STEEL)
	_sign(b, Vector3(Data.HWY_X - 9.5, 7.7, 862.0), 11.5, 2.8,
		"desert_highway", 180.0, 6.3)
	_sign(b, Vector3(Data.HWY_X + 9.5, 7.7, 862.0), 11.5, 2.8,
		"gas_food_motel", 180.0, 6.3)
	_sign(b, Vector3(Data.HWY_X - 21.5, 3.2, 980.0), 5.6, 2.4,
		"exit1_gas", 180.0)
	_sign(b, Vector3(Data.HWY_X + 21.5, 3.2, 980.0), 5.6, 2.4,
		"motocity", 0.0)
	_sign(b, Vector3(Data.HWY_X + 21.5, 2.9, 1080.0), 3.4, 3.4,
		"speed90", 0.0)
	# Stunt jump: east shoulder, northbound, landing strip beyond.
	_jump_ramp(b, Vector3(Data.HWY_X + 30.0, 0.0, 1150.0), 0.0)
	var land: Array = [Vector3(Data.HWY_X + 30.0, 0.06, 1118.0),
		Vector3(Data.HWY_X + 30.0, 0.06, 1030.0)]
	_ribbon(b, "asphalt", land, 8.0, Color.WHITE, 0.1)
	for i in range(5):
		_cyl(b, "vc_near", Vector3(Data.HWY_X + 25.2, 0.4, 1110.0 - float(i) * 18.0),
			0.30, 0.06, 0.8, Color(0.95, 0.45, 0.10), 8)
		_cyl(b, "vc_near", Vector3(Data.HWY_X + 34.8, 0.4, 1110.0 - float(i) * 18.0),
			0.30, 0.06, 0.8, Color(0.95, 0.45, 0.10), 8)

## Wedge jump ramp. yaw 0 = launch toward -Z (north), 180 = +Z.
func _jump_ramp(b: Dictionary, pos: Vector3, yaw_deg: float) -> void:
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var st := _st(b, "vc_near")
	var w := 3.2
	var len := 15.0
	var h := 2.6
	var local := [Vector3(-w, 0, len * 0.5), Vector3(w, 0, len * 0.5),
		Vector3(w, h, -len * 0.5), Vector3(-w, h, -len * 0.5),
		Vector3(-w, 0, -len * 0.5), Vector3(w, 0, -len * 0.5)]
	var p: Array = []
	for v in local:
		p.append(pos + basis * v)
	_quad4(st, p[0], p[1], p[2], p[3], Color(0.36, 0.38, 0.42))
	_quad4(st, p[1], p[5], p[2], p[2], Color(0.5, 0.5, 0.52))
	_quad4(st, p[5], p[4], p[3], p[2], Color(0.5, 0.5, 0.52))
	_quad4(st, p[4], p[0], p[3], p[3], Color(0.5, 0.5, 0.52))
	# Chevron stripes on the lip.
	for i in range(4):
		var c := pos + basis * Vector3(-2.4 + float(i) * 1.6, h + 0.06,
			-len * 0.5 + 0.7)
		_box(b, "vc_near", c, Vector3(0.8, 0.10, 1.1),
			C_YELLOW if i % 2 == 0 else Color(0.12, 0.12, 0.12), yaw_deg)
	var pitch := rad_to_deg(atan2(h, len))
	_collider(b, pos + Vector3(0, h * 0.42, 0),
		Vector3(w * 2.0, 0.5, len + 1.0), yaw_deg,
		-pitch if yaw_deg < 90.0 else pitch, true)

func _hwy_mid_extras(b: Dictionary) -> void:
	_sign(b, Vector3(Data.HWY_X + 21.5, 3.2, 2010.0), 5.6, 2.4,
		"exit2_rest", 180.0)
	_sign(b, Vector3(Data.HWY_X - 21.5, 3.2, 2010.0), 5.6, 2.4,
		"motocity", 0.0)
	# Crossover turning bay markings.
	_box(b, "vc_near", Vector3(Data.HWY_X, 0.09, 1900.0),
		Vector3(24.0, 0.03, 3.2), C_YELLOW)
	# Desert dune jump west of the road (southbound launch).
	_jump_ramp(b, Vector3(Data.HWY_X - 34.0, 0.0, 2440.0), 180.0)
	_sphere(b, "sand", Vector3(Data.HWY_X - 34.0, -1.6, 2505.0), 17.0,
		C_SAND, 0.18, 20.0)

func _gas_station(b: Dictionary) -> void:
	var rng := _rng(4242)
	# Slip roads (exit southbound, re-entry merge).
	var exit_pts: Array = [Vector3(-766, 0.06, 1300), Vector3(-784, 0.06, 1385),
		Vector3(-804, 0.06, 1450), Vector3(-824, 0.06, 1495),
		Vector3(-838, 0.06, 1520)]
	_ribbon(b, "asphalt", exit_pts, 7.5, Color.WHITE, 0.12)
	var entry_pts: Array = [Vector3(-838, 0.06, 1552), Vector3(-818, 0.06, 1615),
		Vector3(-798, 0.06, 1685), Vector3(-782, 0.06, 1760),
		Vector3(-768, 0.06, 1835)]
	_ribbon(b, "asphalt", entry_pts, 7.5, Color.WHITE, 0.12)
	# Forecourt.
	_box(b, "vc_near", Vector3(-868, 0.03, 1520), Vector3(104, 0.10, 96),
		Color(0.34, 0.33, 0.31)) # PHASE14 forecourt concrete, was near-black
	# Canopy + pumps.
	for cx in [-884.0, -844.0]:
		for cz in [1492.0, 1518.0]:
			_cyl(b, "vc_near", Vector3(cx, 3.1, cz), 0.30, 0.30, 6.2, C_WHITE, 9)
			_collider(b, Vector3(cx, 3.1, cz), Vector3(0.8, 6.2, 0.8))
	_box(b, "vc_far", Vector3(-864, 6.55, 1505), Vector3(50, 0.7, 34), C_WHITE)
	_box(b, "vc_far", Vector3(-864, 6.05, 1505), Vector3(50.6, 0.45, 34.6), C_RED)
	_sign_quad(b, Vector3(-838.6, 6.5, 1505), 20.0, 2.6, "sahara_fuel", 90.0)
	for i in range(4):
		var px := -878.0 + float(i % 2) * 24.0
		var pz := 1496.0 + float(i / 2) * 18.0
		_box(b, "vc_near", Vector3(px, 0.18, pz), Vector3(4.6, 0.36, 1.6), C_CONCRETE)
		_box(b, "vc_near", Vector3(px, 1.05, pz), Vector3(1.1, 1.75, 0.65), C_RED)
		_box(b, "glass", Vector3(px + 0.58, 1.35, pz), Vector3(0.08, 0.7, 0.5), Color.WHITE)
		_box(b, "vc_near", Vector3(px, 2.05, pz), Vector3(1.3, 0.28, 0.8), C_WHITE)
		_collider(b, Vector3(px, 1.0, pz), Vector3(1.5, 2.0, 1.1))
	# Walk-in shop (west): walls, glass front with door gap, interior.
	var shop := Vector3(-908, 0, 1520)
	_box(b, "vc_far", shop + Vector3(-7.5, 3.6, 0), Vector3(1.0, 7.2, 38), C_CREAM)
	for s in [1.0, -1.0]:
		_box(b, "vc_far", shop + Vector3(0, 3.6, 19.0 * s),
			Vector3(16, 7.2, 1.0), C_CREAM)
	_box(b, "vc_far", shop + Vector3(0, 7.55, 0), Vector3(18.5, 0.7, 41), C_RED)
	_box(b, "vc_near", shop + Vector3(0, 0.10, 0), Vector3(16, 0.2, 38),
		Color(0.82, 0.80, 0.74))
	_collider(b, shop + Vector3(-7.5, 3.6, 0), Vector3(1.2, 7.2, 38))
	for s in [1.0, -1.0]:
		_collider(b, shop + Vector3(0, 3.6, 19.0 * s), Vector3(16, 7.2, 1.2))
	# Front glass panels either side of the 2.4 m door gap.
	for seg in [[-19.0, -1.2], [1.2, 19.0]]:
		var cz: float = (float(seg[0]) + float(seg[1])) * 0.5
		var len_z: float = seg[1] - seg[0]
		_box(b, "glass", shop + Vector3(8.0, 2.2, cz),
			Vector3(0.16, 4.4, len_z), Color.WHITE)
		_box(b, "vc_far", shop + Vector3(8.0, 5.9, cz),
			Vector3(0.7, 2.6, len_z), C_CREAM)
		_collider(b, shop + Vector3(8.0, 2.2, cz), Vector3(0.7, 4.4, len_z))
	_sign_quad(b, shop + Vector3(8.45, 5.9, 0), 24.0, 2.3, "sahara_fuel", 90.0)
	# Interior: shelf rows, counter, fridges, ceiling lights.
	for r in range(3):
		var sx := shop.x - 4.5 + float(r) * 3.4
		_box(b, "vc_near", Vector3(sx, 1.15, shop.z - 6.0),
			Vector3(1.1, 2.3, 17.0), Color(0.75, 0.77, 0.80))
		for k in range(7):
			_box(b, "vc_near", Vector3(sx + 0.62, 0.75 + float(k % 3) * 0.72,
				shop.z - 13.0 + float(k) * 2.3),
				Vector3(0.28, 0.55, 1.5),
				[Color(0.85, 0.35, 0.25), Color(0.30, 0.60, 0.85),
					Color(0.95, 0.75, 0.30), Color(0.40, 0.75, 0.45)][k % 4])
	_box(b, "vc_near", shop + Vector3(5.2, 0.65, 10.5),
		Vector3(2.2, 1.3, 7.5), Color(0.35, 0.30, 0.26))
	_collider(b, shop + Vector3(5.2, 0.65, 10.5), Vector3(2.4, 1.3, 7.7))
	for i in range(3):
		_box(b, "glass", shop + Vector3(-6.2, 1.5, -12.0 + float(i) * 5.0),
			Vector3(1.2, 3.0, 4.2), Color.WHITE)
	for i in range(4):
		_box(b, "led", shop + Vector3(0, 6.9, -14.0 + float(i) * 9.0),
			Vector3(7.0, 0.12, 1.1), Color.WHITE)
	# Pylon sign + price board by the slip road.
	_cyl(b, "vc_far", Vector3(-796, 5.5, 1452), 0.34, 0.28, 11.0, C_STEEL, 9)
	_collider(b, Vector3(-796, 5.5, 1452), Vector3(0.9, 11.0, 0.9))
	_sign(b, Vector3(-796, 12.6, 1452), 10.5, 3.4, "sahara_fuel", 90.0, 11.0)
	_box(b, "vc_near", Vector3(-796, 8.6, 1452), Vector3(0.25, 3.4, 5.6),
		Color(0.10, 0.12, 0.14))
	for i in range(3):
		_box(b, "led", Vector3(-795.8, 9.7 - float(i) * 1.05, 1452),
			Vector3(0.1, 0.62, 4.4), Color(0.55, 1.0, 0.65))
	_sign(b, Vector3(-778, 3.2, 1330), 5.6, 2.4, "exit1_gas", 180.0)
	# Parked box truck + props.
	_box(b, "vc_near", Vector3(-862, 1.9, 1558), Vector3(9.5, 3.1, 3.4), C_WHITE)
	_box(b, "vc_near", Vector3(-855.6, 1.25, 1558), Vector3(3.2, 2.2, 3.2),
		Color(0.25, 0.45, 0.70))
	_box(b, "glass", Vector3(-854.2, 1.75, 1558), Vector3(0.5, 1.0, 2.9), Color.WHITE)
	for wx in [-865.5, -856.5]:
		for wz in [1556.2, 1559.8]:
			_cyl(b, "vc_near", Vector3(wx, 0.55, wz), 0.55, 0.55, 0.4,
				Color(0.10, 0.10, 0.11), 10)
	_collider(b, Vector3(-860, 1.6, 1558), Vector3(13.5, 3.2, 3.8))
	_box(b, "vc_near", Vector3(-898, 0.8, 1496), Vector3(2.4, 1.6, 1.4),
		Color(0.55, 0.75, 0.90)) # ice chest
	_lamp(b, Vector3(-828, 0, 1484), 90.0, 8.0)
	_lamp(b, Vector3(-828, 0, 1556), 90.0, 8.0)
	for p in [Vector3(-824, 0, 1478), Vector3(-824, 0, 1564),
			Vector3(-918, 0, 1482), Vector3(-918, 0, 1560)]:
		_palm(b, p, rng.randf_range(0.95, 1.2), rng.randf_range(2.0, 7.0),
			rng.randf() * 360.0)

func _motel(b: Dictionary) -> void:
	var rng := _rng(777)
	# Driveway + parking apron.
	var drive: Array = [Vector3(-744, 0.06, 2180), Vector3(-700, 0.06, 2180),
		Vector3(-662, 0.06, 2180)]
	_ribbon(b, "asphalt", drive, 8.5, Color.WHITE, 0.12)
	_box(b, "vc_near", Vector3(-640, 0.03, 2180), Vector3(46, 0.10, 96),
		Color(0.10, 0.11, 0.12))
	for i in range(9):
		_box(b, "vc_near", Vector3(-652, 0.10, 2144.0 + float(i) * 9.0),
			Vector3(11.0, 0.03, 0.18), C_WHITE)
	# Room block (front faces west/-X).
	var blk := Vector3(-598, 0, 2180)
	_box(b, "vc_far", blk + Vector3(0, 3.6, 0), Vector3(17, 7.2, 68),
		Color(0.93, 0.84, 0.70))
	_box(b, "vc_far", blk + Vector3(0, 7.55, 0), Vector3(19.5, 0.7, 71),
		Color(0.55, 0.30, 0.20))
	_box(b, "vc_near", blk + Vector3(-10.5, 3.35, 0), Vector3(4.2, 0.35, 68),
		Color(0.55, 0.30, 0.20)) # walkway canopy
	for i in range(6):
		_cyl(b, "vc_near", blk + Vector3(-12.2, 1.65, -30.0 + float(i) * 12.0),
			0.14, 0.14, 3.3, C_STEEL, 7)
	_collider(b, blk + Vector3(0, 3.6, 0), Vector3(17.4, 7.2, 68.4))
	for i in range(8):
		var rz := blk.z - 29.75 + float(i) * 8.5
		_box(b, "vc_near", Vector3(blk.x - 8.62, 1.25, rz - 1.6),
			Vector3(0.16, 2.5, 1.15), Color(0.30, 0.42, 0.55))
		_box(b, "glass", Vector3(blk.x - 8.62, 1.7, rz + 1.7),
			Vector3(0.16, 1.5, 2.6), Color.WHITE)
		_box(b, "led", Vector3(blk.x - 8.75, 2.85, rz - 1.6),
			Vector3(0.14, 0.22, 0.5), Color.WHITE)
	# Office (south end, walk-in glass front).
	var off := Vector3(-612, 0, 2232)
	_box(b, "vc_far", off + Vector3(4.5, 3.0, 0), Vector3(1.0, 6.0, 20), C_CREAM)
	for s in [1.0, -1.0]:
		_box(b, "vc_far", off + Vector3(0, 3.0, 10.0 * s),
			Vector3(10, 6.0, 1.0), C_CREAM)
		_collider(b, off + Vector3(0, 3.0, 10.0 * s), Vector3(10, 6.0, 1.2))
	_box(b, "vc_far", off + Vector3(0, 6.3, 0), Vector3(12, 0.6, 22),
		Color(0.55, 0.30, 0.20))
	_collider(b, off + Vector3(4.5, 3.0, 0), Vector3(1.2, 6.0, 20))
	for seg in [[-10.0, -1.1], [1.1, 10.0]]:
		var cz: float = (float(seg[0]) + float(seg[1])) * 0.5
		var len_z: float = seg[1] - seg[0]
		_box(b, "glass", off + Vector3(-5.0, 2.0, cz),
			Vector3(0.16, 4.0, len_z), Color.WHITE)
		_box(b, "vc_far", off + Vector3(-5.0, 5.0, cz),
			Vector3(0.7, 2.0, len_z), C_CREAM)
		_collider(b, off + Vector3(-5.0, 2.0, cz), Vector3(0.7, 4.0, len_z))
	_box(b, "vc_near", off + Vector3(-1.5, 0.6, 3.5), Vector3(2.0, 1.2, 6.5),
		Color(0.40, 0.32, 0.26)) # reception desk
	_collider(b, off + Vector3(-1.5, 0.6, 3.5), Vector3(2.2, 1.2, 6.7))
	_box(b, "vc_near", off + Vector3(3.4, 1.1, -4.0), Vector3(1.0, 2.2, 6.0),
		Color(0.70, 0.55, 0.38)) # key rack / shelves
	_box(b, "led", off + Vector3(0, 5.7, 0), Vector3(5.0, 0.12, 1.0), Color.WHITE)
	_sign_quad(b, off + Vector3(-5.45, 5.0, 0), 13.0, 1.9, "desert_rose", -90.0)
	# Pool (north) with fence.
	_box(b, "vc_near", Vector3(-612, 0.25, 2122), Vector3(30, 0.5, 20), C_CREAM)
	_box(b, "vc_near", Vector3(-612, 0.55, 2122), Vector3(26, 0.25, 16), C_POOL)
	for i in range(9):
		_box(b, "vc_near", Vector3(-628.0 + float(i) * 4.0, 0.95, 2110.5),
			Vector3(0.10, 1.1, 0.10), C_STEEL)
		_box(b, "vc_near", Vector3(-628.0 + float(i) * 4.0, 0.95, 2133.5),
			Vector3(0.10, 1.1, 0.10), C_STEEL)
	_box(b, "vc_near", Vector3(-612, 1.45, 2110.5), Vector3(33, 0.09, 0.09), C_TEAL)
	_box(b, "vc_near", Vector3(-612, 1.45, 2133.5), Vector3(33, 0.09, 0.09), C_TEAL)
	_collider(b, Vector3(-612, 0.8, 2122), Vector3(31, 1.6, 21))
	# Pylon sign + rest picnic shade.
	_cyl(b, "vc_far", Vector3(-726, 5.0, 2128), 0.32, 0.26, 10.0, C_STEEL, 9)
	_collider(b, Vector3(-726, 5.0, 2128), Vector3(0.9, 10.0, 0.9))
	_sign(b, Vector3(-726, 11.6, 2128), 11.5, 3.2, "desert_rose", 180.0, 10.0)
	_sign(b, Vector3(-738, 3.2, 2062), 5.6, 2.4, "exit2_rest", 180.0)
	for tx in [-648.0, -634.0]:
		_box(b, "vc_near", Vector3(tx, 0.78, 2276), Vector3(2.6, 0.14, 1.5), C_BARK)
		_box(b, "vc_near", Vector3(tx, 0.40, 2276), Vector3(2.2, 0.7, 0.4), C_STEEL)
		for s in [1.0, -1.0]:
			_box(b, "vc_near", Vector3(tx, 0.48, 2276 + 1.05 * s),
				Vector3(2.6, 0.12, 0.45), C_BARK)
	for sx in [-656.0, -626.0]:
		_cyl(b, "vc_near", Vector3(sx, 1.7, 2276), 0.16, 0.16, 3.4, C_BARK, 7)
	_box(b, "vc_near", Vector3(-641, 3.55, 2276), Vector3(34, 0.22, 7.5),
		Color(0.72, 0.52, 0.34))
	for p in [Vector3(-660, 0, 2136), Vector3(-660, 0, 2224),
			Vector3(-588, 0, 2108), Vector3(-588, 0, 2252)]:
		_palm(b, p, rng.randf_range(0.95, 1.2), rng.randf_range(2.0, 7.0),
			rng.randf() * 360.0)
	_lamp(b, Vector3(-656, 0, 2152), -90.0, 8.0)
	_lamp(b, Vector3(-656, 0, 2208), -90.0, 8.0)

func _turnaround(b: Dictionary) -> void:
	var rng := _rng(99)
	_desert_ground(b, 2680.0, 2900.0)
	_scatter_desert(b, 2680.0, 2900.0, 5150)
	# Loop road.
	var pts: Array = []
	for i in range(25):
		var a := TAU * float(i) / 24.0
		pts.append(Vector3(Data.TURN_CENTRE.x + cos(a) * Data.TURN_R, 0.06,
			Data.TURN_CENTRE.y + sin(a) * Data.TURN_R))
	_ribbon(b, "asphalt", pts, 12.5, Color.WHITE, 0.12)
	# Centre island: sand, rocks, cactus, sign.
	_cyl(b, "sand", Vector3(Data.TURN_CENTRE.x, 0.35, Data.TURN_CENTRE.y),
		30.0, 31.5, 0.7, C_SAND, 22)
	for i in range(9):
		var a := rng.randf() * TAU
		var rr := rng.randf_range(8.0, 25.0)
		_rock(b, Vector3(Data.TURN_CENTRE.x + cos(a) * rr, 0.6,
			Data.TURN_CENTRE.y + sin(a) * rr), rng.randf_range(0.8, 2.0), rng)
	_cactus(b, Vector3(Data.TURN_CENTRE.x - 6.0, 0.65, Data.TURN_CENTRE.y + 4.0), 1.5, 30.0)
	_cactus(b, Vector3(Data.TURN_CENTRE.x + 11.0, 0.65, Data.TURN_CENTRE.y - 8.0), 1.1, 140.0)
	_sign(b, Vector3(Data.TURN_CENTRE.x, 3.6, Data.TURN_CENTRE.y - 17.0),
		6.2, 3.4, "turnaround", 180.0, 0.65)
	# Outer guardrail ring (gap at north entry) + collider segments.
	for i in range(24):
		var a0 := TAU * float(i) / 24.0
		var a1 := TAU * float(i + 1) / 24.0
		var mid_a := (a0 + a1) * 0.5
		# North gap where the desert road joins (angle ~ -PI/2).
		if absf(wrapf(mid_a + PI * 0.5, -PI, PI)) < 0.30:
			continue
		var p0 := Vector3(Data.TURN_CENTRE.x + cos(a0) * 45.5, 0.8,
			Data.TURN_CENTRE.y + sin(a0) * 45.5)
		var p1 := Vector3(Data.TURN_CENTRE.x + cos(a1) * 45.5, 0.8,
			Data.TURN_CENTRE.y + sin(a1) * 45.5)
		_beam(b, "vc_near", p0, p1, 0.10, C_RAIL, 0.28)
		_beam(b, "vc_near", p0 + Vector3(0, -0.32, 0),
			p1 + Vector3(0, -0.32, 0), 0.10, C_RAIL, 0.28)
		var yaw := rad_to_deg(atan2(-(p1.x - p0.x), -(p1.z - p0.z)))
		_collider(b, (p0 + p1) * 0.5 + Vector3(0, -0.25, 0),
			Vector3(0.55, 1.2, p0.distance_to(p1) + 0.4), yaw)
	# Viewpoint parking spur (east) + signs home.
	_box(b, "vc_near", Vector3(-668, 0.03, 2760), Vector3(52, 0.10, 30),
		Color(0.10, 0.11, 0.12))
	_sign(b, Vector3(-676, 3.4, 2736), 8.6, 2.8, "viewpoint", -90.0)
	_sign(b, Vector3(-732, 3.2, 2635), 6.8, 2.7, "motocity", 0.0)
	for i in range(4):
		_box(b, "vc_near", Vector3(-690.0 + float(i) * 7.0, 0.10, 2760),
			Vector3(0.18, 0.03, 16.0), C_WHITE)
	# Chevron end boards south of the loop.
	for i in range(3):
		var cx := Data.TURN_CENTRE.x - 14.0 + float(i) * 14.0
		_box(b, "vc_near", Vector3(cx, 1.15, Data.TURN_CENTRE.y + 49.0),
			Vector3(4.6, 1.5, 0.18), C_YELLOW)
		_box(b, "vc_near", Vector3(cx, 1.15, Data.TURN_CENTRE.y + 48.88),
			Vector3(1.1, 1.5, 0.10), Color(0.12, 0.12, 0.12), 0.0, 0.0, 32.0)
		_box(b, "vc_near", Vector3(cx, 0.4, Data.TURN_CENTRE.y + 49.0),
			Vector3(0.16, 0.8, 0.16), C_STEEL)

# ============================================================ tumbleweed
func _make_tumbleweeds() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.72, 0.60, 0.38)
	mat.wireframe = true
	mat.roughness = 1.0
	for i in range(3):
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.48
		sm.height = 0.96
		sm.radial_segments = 9
		sm.rings = 5
		mi.mesh = sm
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 260.0
		add_child(mi)
		_tumble.append({"node": mi, "z": [1610.0, 2260.0, 2590.0][i],
			"phase": float(i) * 0.37, "speed": 0.045 + float(i) * 0.012})

func _process(delta: float) -> void:
	_time += delta
	var in_desert := _focus.z > 1050.0 and _focus.x < -480.0
	for t in _tumble:
		var mi: MeshInstance3D = t.node
		mi.visible = in_desert
		if not in_desert:
			continue
		var u := fposmod(_time * float(t.speed) + float(t.phase), 1.0)
		var px := lerpf(-838.0, -662.0, u)
		mi.position = Vector3(px, 0.48 + absf(sin(u * 40.0)) * 0.22,
			float(t.z) + sin(u * 9.0) * 6.0)
		mi.rotation.z -= delta * 5.5
		mi.rotation.x += delta * 1.3
