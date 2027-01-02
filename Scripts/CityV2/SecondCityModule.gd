extends Node3D

## Program 8 Part B3 — Port Umbra, the second (scarier) city.
## A fog-bound abandoned island port east across the sea, reached by
## boat only (no car bridge). Streamed whole by SeaLifeModule when
## the player approaches (never resident at spawn): batched
## procedural streets/buildings, Kenney Graveyard/Watercraft CC0
## dressing via MultiMesh, walk-in warehouse/hotel/house, hostile
## Umbra gang NPCs (crime-system faction actors), crows, drifting
## mist, flickering lamps, ghost apparitions and two missions.
## The gloom itself is an atmosphere blend (SeaLifeModule feeds
## CityWorldAtmosphereSystem.set_gloom_factor); permanent daytime
## and glow OFF are untouched.

const SeaDataScript := preload("res://Scripts/CityV2/SeaData.gd")
const Kit := preload("res://Scripts/CityV2/KitInstancer.gd")
const SIGN_ATLAS := "res://Assets/CityV2/Textures/port_umbra_signs_atlas.png"
const ASPHALT_TEX := "res://Assets/City/Realistic/asphalt_albedo.png"
const GRAVE := "res://Assets/GraveyardKit/"
const WATER_KIT := "res://Assets/WatercraftKit/"

const SIGNS := {
	"port_umbra": Rect2(0, 0, 512, 205),
	"hotel": Rect2(512, 0, 512, 205),
	"warehouse": Rect2(0, 205, 512, 205),
	"no_entry": Rect2(512, 205, 256, 205),
	"keep_out": Rect2(768, 205, 256, 205),
	"cafe": Rect2(0, 410, 512, 205),
	"graffiti": Rect2(512, 410, 512, 205),
	"ferry": Rect2(0, 615, 512, 205),
	"danger": Rect2(512, 615, 512, 205),
	"chapel": Rect2(0, 820, 512, 204),
}

const C_WALL := [Color(0.46, 0.43, 0.40), Color(0.40, 0.42, 0.39),
	Color(0.48, 0.41, 0.36), Color(0.38, 0.40, 0.46),
	Color(0.44, 0.37, 0.39), Color(0.36, 0.38, 0.35)]
const C_ROOF := Color(0.16, 0.15, 0.17)
const C_CONCRETE := Color(0.42, 0.43, 0.42)
const C_DARK := Color(0.10, 0.11, 0.12)
const C_RUST := Color(0.42, 0.24, 0.14)
const C_WOOD := Color(0.32, 0.23, 0.15)
const C_GRASS_DEAD := Color(0.20, 0.28, 0.16) # PHASE9 readable dead grass
const C_ROCK := Color(0.34, 0.34, 0.33)
const C_SAND := Color(0.45, 0.40, 0.30)

var _director: Node = null
var _crime: Node = null
var _hero: Node3D = null
var _hero_state: Node = null
var _boat: Node3D = null
var _state: Dictionary = {} # shared with SeaLifeModule (persists)
var _mats: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _time := 0.0
var _detail := 1.0
var _npcs: Array = []
var _crows: Array = []
var _mists: Array = []
var _ghosts: Array = [] # {node, home, gone_t, seen}
var _obj_label: Label = null
var _marker: Node3D = null
var _marker_label: Label3D = null
var _cargo_node: Node3D = null
var _mission := "" # "", m1_go, m1_cargo, m1_return, m2_chapel, m2_escape
var _mission_t := 0.0
var _warned_t := 0.0
var _arrived := false

func _t(en: String, ar: String) -> String:
	return Localization.t(en, ar)

func setup(director: Node, crime: Node, hero: Node3D,
		hero_state: Node, boat: Node3D, state: Dictionary,
		hud: Node) -> void:
	_director = director
	_crime = crime
	_hero = hero
	_hero_state = hero_state
	_boat = boat
	_state = state
	_rng.seed = 131313
	_detail = _quality_detail()
	_init_materials()
	_build_town()
	_spawn_npcs()
	_build_marker()
	if hud:
		_obj_label = Label.new()
		_obj_label.name = "UmbraObjective"
		_obj_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
		_obj_label.offset_left = -420
		_obj_label.offset_right = 420
		_obj_label.offset_top = 118
		_obj_label.offset_bottom = 150
		_obj_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_obj_label.add_theme_font_size_override("font_size", 21)
		_obj_label.add_theme_color_override("font_color",
			Color(0.85, 0.92, 0.88))
		_obj_label.add_theme_color_override("font_outline_color",
			Color(0, 0, 0))
		_obj_label.add_theme_constant_override("outline_size", 7)
		_obj_label.visible = false
		hud.add_child(_obj_label)

func _exit_tree() -> void:
	for npc in _npcs:
		if _crime and is_instance_valid(npc):
			_crime.call("despawn_npc", npc)
	_npcs.clear()
	if is_instance_valid(_obj_label):
		_obj_label.queue_free()

func _quality_detail() -> float:
	var s := get_tree().get_first_node_in_group("settings") \
		if is_inside_tree() else null
	if s != null and "current_level" in s:
		match int(s.current_level):
			0: return 0.55
			2: return 1.25
	return 1.0

func _init_materials() -> void:
	var vc := StandardMaterial3D.new()
	vc.vertex_color_use_as_albedo = true
	vc.albedo_texture = load("res://Assets/City/Realistic/wall_detail.png") # P13 grain
	vc.uv1_triplanar = true
	vc.uv1_world_triplanar = true
	vc.uv1_scale = Vector3(0.35, 0.35, 0.35)
	vc.roughness = 0.94
	_mats["vc"] = vc
	var asphalt := StandardMaterial3D.new()
	asphalt.albedo_texture = load(ASPHALT_TEX)
	asphalt.albedo_color = Color(0.62, 0.65, 0.68) # P13 asphalt_02 under gloom
	asphalt.normal_enabled = true
	asphalt.normal_texture = load("res://Assets/City/Realistic/asphalt_normal.png")
	asphalt.normal_scale = 0.7
	asphalt.roughness_texture = load("res://Assets/City/Realistic/asphalt_roughness.png")
	asphalt.roughness = 0.98
	asphalt.set("texture_repeat", 1)
	_mats["asphalt"] = asphalt
	CityCellBuilder.register_wet_material(asphalt, 1.0) # P11-WS4 wet roads
	var sign := StandardMaterial3D.new()
	sign.albedo_texture = load(SIGN_ATLAS)
	sign.roughness = 0.8
	_mats["sign"] = sign
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.04, 0.07, 0.09) # P13 dead reflective glass
	glass.metallic = 0.45
	glass.roughness = 0.18
	glass.metallic_specular = 0.6
	glass.roughness = 0.25
	glass.metallic = 0.4
	_mats["glass"] = glass
	var flicker := StandardMaterial3D.new()
	flicker.albedo_color = Color(1.0, 0.82, 0.55)
	flicker.emission_enabled = true
	flicker.emission = Color(1.0, 0.72, 0.38)
	flicker.emission_energy_multiplier = 1.6
	flicker.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mats["flicker"] = flicker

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
	var n := (bb - a).cross(d - a)
	if n.length_squared() < 0.000001:
		return
	n = n.normalized()
	_tri(st, a, bb, c, col, n)
	_tri(st, a, c, d, col, n)

func _box(b: Dictionary, batch: String, centre: Vector3, size: Vector3,
		col: Color, yaw_deg := 0.0, pitch_deg := 0.0,
		roll_deg := 0.0) -> void:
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
		thick: float, col: Color) -> void:
	var dir := c - a
	var len := dir.length()
	if len < 0.01:
		return
	dir /= len
	var up := Vector3.UP if absf(dir.y) < 0.92 else Vector3.RIGHT
	var side := dir.cross(up).normalized()
	var up2 := side.cross(dir).normalized()
	var basis := Basis(side, up2, -dir)
	_box_xf(b, batch, Transform3D(basis, (a + c) * 0.5),
		Vector3(thick, thick, len), col)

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
		r_top: float, height: float, col: Color, sides := 9) -> void:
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
		if r_top > 0.01:
			_tri(st, Vector3(centre.x, y1, centre.z), p2, p3, col, Vector3.UP)

func _ribbon(b: Dictionary, pts: Array, width: float, y: float) -> void:
	var st := _st(b, "asphalt")
	var dist := 0.0
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var c: Vector2 = pts[i + 1]
		var dir := (c - a).normalized()
		var side := Vector2(-dir.y, dir.x) * width * 0.5
		var quad := [Vector3(a.x - side.x, y, a.y - side.y),
			Vector3(a.x + side.x, y, a.y + side.y),
			Vector3(c.x + side.x, y, c.y + side.y),
			Vector3(c.x - side.x, y, c.y - side.y)]
		var seg := a.distance_to(c)
		var uv := [Vector2(0, dist / 9.0), Vector2(width / 9.0, dist / 9.0),
			Vector2(width / 9.0, (dist + seg) / 9.0),
			Vector2(0, (dist + seg) / 9.0)]
		st.set_normal(Vector3.UP)
		st.set_color(Color.WHITE)
		for idx in [0, 2, 1, 0, 3, 2]:
			st.set_uv(uv[idx])
			st.add_vertex(quad[idx])
		dist += seg

func _collider(b: Dictionary, centre: Vector3, size: Vector3,
		yaw_deg := 0.0, deck := false, pitch_deg := 0.0,
		roll_deg := 0.0) -> void:
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg)) \
		* Basis(Vector3.RIGHT, deg_to_rad(pitch_deg)) \
		* Basis(Vector3.BACK, deg_to_rad(roll_deg))
	b.colliders.append([Transform3D(basis, centre), size, 1 if deck else 0])

func _sign_quad(b: Dictionary, centre: Vector3, w: float, h: float,
		sign_id: String, yaw_deg: float) -> void:
	var r: Rect2 = SIGNS[sign_id]
	var uv0 := Vector2(r.position.x / 1024.0, r.position.y / 1024.0)
	var uv1 := Vector2((r.position.x + r.size.x) / 1024.0,
		(r.position.y + r.size.y) / 1024.0)
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var st := _st(b, "sign")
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

func _sign(b: Dictionary, pos: Vector3, w: float, h: float,
		sign_id: String, yaw_deg: float, ground_y: float) -> void:
	_box(b, "vc", pos, Vector3(w + 0.15, h + 0.15, 0.10), C_DARK, yaw_deg)
	_sign_quad(b, pos, w, h, sign_id, yaw_deg)
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	for sx in [-0.32, 0.32]:
		var top := pos + basis * Vector3(w * sx, -h * 0.5, -0.08)
		_beam(b, "vc", Vector3(top.x, ground_y, top.z), top, 0.14, C_ROCK)

# ============================================================ town build
func _build_town() -> void:
	var b := {"batches": {}, "colliders": []}
	var cy := SeaDataScript.UMBRA_Y
	_ground(b)
	_streets(b)
	_dock(b)
	_buildings(b)
	_warehouse(b)
	_hotel(b)
	_house(b)
	_chapel(b)
	_street_dressing(b)
	# Commit batches.
	var vis := {"vc": 900.0, "asphalt": 900.0, "sign": 620.0,
		"glass": 520.0, "flicker": 520.0}
	for batch_name in b.batches.keys():
		var mesh: ArrayMesh = (b.batches[batch_name] as SurfaceTool).commit()
		if mesh == null:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "UmbraBatch_" + batch_name
		mi.mesh = mesh
		mi.material_override = _mats[batch_name]
		mi.visibility_range_end = float(vis.get(batch_name, 700.0))
		mi.visibility_range_end_margin = 60.0
		if batch_name in ["asphalt", "sign", "glass", "flicker"]:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	var deck_body := StaticBody3D.new()
	deck_body.name = "UmbraDeckCol"
	deck_body.add_to_group("cam_passthrough")
	var solid_body := StaticBody3D.new()
	solid_body.name = "UmbraSolidCol"
	for col in b.colliders:
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = col[1]
		cs.shape = shape
		cs.transform = col[0]
		if int(col[2]) == 1:
			deck_body.add_child(cs)
		else:
			solid_body.add_child(cs)
	add_child(deck_body)
	add_child(solid_body)
	_scatter_kit()
	_ghost_ship()
	_mist_and_crows()
	_ghosts_spawn()
	_door_labels()
	_cargo_node = _make_cargo()
	_cargo_node.position = SeaDataScript.UMBRA_WAREHOUSE \
		+ Vector3(-8.0, 0.75, 4.0)
	add_child(_cargo_node)

func _ground(b: Dictionary) -> void:
	var centre := SeaDataScript.UMBRA_CENTRE
	var radii := SeaDataScript.UMBRA_RADII
	var st := _st(b, "vc")
	var step := 20.0
	var gx := centre.x - 340.0
	while gx < centre.x + 340.0:
		var gz := centre.y - 280.0
		while gz < centre.y + 280.0:
			var corners := [Vector2(gx, gz), Vector2(gx + step, gz),
				Vector2(gx + step, gz + step), Vector2(gx, gz + step)]
			var pts: Array = []
			var cols: Array = []
			var inside := false
			for c2 in corners:
				var p3 := Vector3(c2.x, 0, c2.y)
				var r := SeaDataScript.ellipse_r(p3, centre, radii)
				if r < 1.08:
					inside = true
				pts.append(Vector3(c2.x,
					SeaDataScript.umbra_ground_y(p3), c2.y))
				var jitter := 0.88 + 0.20 * fposmod(
					sin(c2.x * 12.9898 + c2.y * 78.233) * 43758.5453, 1.0)
				var col := C_GRASS_DEAD.lerp(C_SAND,
					clampf((r - 0.80) / 0.20, 0.0, 1.0))
				if r > 0.97:
					col = C_ROCK
				cols.append(col * jitter)
			if inside:
				st.set_normal(Vector3.UP)
				for idx in [0, 1, 2, 0, 2, 3]:
					st.set_color(cols[idx])
					st.add_vertex(pts[idx])
			gz += step
		gx += step
	# Town plateau collider (top at UMBRA_Y).
	_collider(b, Vector3(centre.x, SeaDataScript.UMBRA_Y - 1.0, centre.y),
		Vector3(545.0, 2.0, 435.0), 0.0, true)
	# P10 WS2: sloped shore ring following the ground visual down
	# to the waterline. The plateau slab alone was a 1.4 m invisible
	# wall/floor past the elliptical shore; swimming ashore or
	# driving off the plateau edge now meets the visible slope.
	for i in range(28):
		var a := TAU * float(i) / 28.0
		var mid := Vector3(centre.x + cos(a) * radii.x * 0.94, 0,
			centre.y + sin(a) * radii.y * 0.94)
		var inner := Vector3(centre.x + cos(a) * radii.x * 0.84, 0,
			centre.y + sin(a) * radii.y * 0.84)
		var outer := Vector3(centre.x + cos(a) * radii.x * 1.05, 0,
			centre.y + sin(a) * radii.y * 1.05)
		var run := Vector2(outer.x - inner.x, outer.z - inner.z).length()
		var pitch := rad_to_deg(atan2(
			SeaDataScript.umbra_ground_y(inner)
			- SeaDataScript.umbra_ground_y(outer), run))
		mid.y = SeaDataScript.umbra_ground_y(mid) - 0.6
		_collider(b, mid, Vector3(64.0, 1.2, run + 6.0),
			rad_to_deg(atan2(cos(a), sin(a))), true, pitch)

func _streets(b: Dictionary) -> void:
	var y := SeaDataScript.UMBRA_Y + 0.04
	_ribbon(b, [Vector2(1490, -260), Vector2(2075, -260)], 14.0, y)
	for sx in [1620.0, 1780.0, 1940.0]:
		_ribbon(b, [Vector2(sx, -475), Vector2(sx, -45)], 12.0, y)
	_ribbon(b, [Vector2(1560, -400), Vector2(2010, -400)], 10.0, y)
	_ribbon(b, [Vector2(1560, -120), Vector2(2010, -120)], 10.0, y)
	# Cracked centre dashes + sidewalks on the main street.
	var x := 1510.0
	while x < 2060.0:
		_box(b, "vc", Vector3(x, y + 0.02, -260), Vector3(3.2, 0.03, 0.22),
			Color(0.62, 0.58, 0.40))
		x += 13.0
	for sz in [-268.6, -251.4]:
		_box(b, "vc", Vector3(1780, y + 0.03, sz), Vector3(585, 0.10, 3.0),
			C_CONCRETE.darkened(0.18))

func _dock(b: Dictionary) -> void:
	var dy := 0.9
	# Pier deck from berth to shore + posts.
	_box(b, "vc", Vector3(1466, dy - 0.18, -260), Vector3(76, 0.36, 11),
		C_WOOD.darkened(0.15))
	_collider(b, Vector3(1466, dy - 0.5, -260), Vector3(76, 1.0, 11),
		0.0, true)
	# P10 WS2: ramp from dock deck (0.9) up to town plateau (1.4).
	_collider(b, Vector3(1506, 0.92, -260), Vector3(7.0, 0.5, 11.0),
		0.0, true, 0.0, rad_to_deg(atan2(0.5, 7.0)))
	for px in range(1434, 1502, 9):
		for pz in [-264.6, -255.4]:
			_cyl(b, "vc", Vector3(px, 0.1, pz), 0.28, 0.24, 2.2,
				C_WOOD.darkened(0.35), 7)
	# Gateway arch + signs.
	for pz in [-268.5, -251.5]:
		_box(b, "vc", Vector3(1506, 5.4, pz), Vector3(0.7, 8.0, 0.7),
			C_DARK)
	_box(b, "vc", Vector3(1506, 9.6, -260), Vector3(0.6, 0.6, 18.4), C_DARK)
	_sign(b, Vector3(1505.4, 7.6, -260), 15.0, 3.4, "port_umbra", -90.0, dy)
	_sign(b, Vector3(1488, 3.4, -250.5), 7.5, 2.2, "ferry", -90.0, dy)
	_sign(b, Vector3(1488, 3.2, -269.5), 6.5, 2.0, "danger", -90.0, dy)
	# Notice board (mission starts) + dock bell (boat recall).
	var nb := SeaDataScript.UMBRA_NOTICE
	_box(b, "vc", nb + Vector3(0, 1.5, 0), Vector3(0.25, 3.0, 3.4), C_WOOD)
	_box(b, "vc", nb + Vector3(0, 3.15, 0), Vector3(0.7, 0.18, 3.9),
		C_ROOF, 0, 0, 8)
	_sign_quad(b, nb + Vector3(-0.16, 1.7, 0), 3.0, 1.5, "graffiti", -90.0)
	_collider(b, nb + Vector3(0, 1.5, 0), Vector3(0.5, 3.0, 3.6))
	var bell := Vector3(1448, dy, -253.2)
	_box(b, "vc", bell + Vector3(0, 1.5, 0), Vector3(0.28, 3.0, 0.28), C_DARK)
	_box(b, "vc", bell + Vector3(0, 3.05, 0), Vector3(0.9, 0.18, 0.9), C_ROOF)
	_cyl(b, "flicker", bell + Vector3(0, 2.55, 0), 0.30, 0.16, 0.55,
		Color.WHITE, 9)
	# Crane silhouette over the pier.
	_box(b, "vc", Vector3(1496, 7.5, -272), Vector3(1.1, 13.0, 1.1), C_RUST)
	_beam(b, "vc", Vector3(1496, 13.6, -272), Vector3(1468, 16.5, -264),
		0.55, C_RUST)
	_beam(b, "vc", Vector3(1472, 16.1, -265), Vector3(1472, 8.5, -265),
		0.09, C_DARK)
	_box(b, "vc", Vector3(1472, 8.0, -265), Vector3(1.4, 1.0, 1.4), C_RUST)

func _building(b: Dictionary, cx: float, cz: float, w: float, d: float,
		h: float, yaw: float, ci: int, pitched: bool) -> void:
	var gy := SeaDataScript.UMBRA_Y
	var col: Color = C_WALL[ci % C_WALL.size()]
	_box(b, "vc", Vector3(cx, gy + h * 0.5, cz), Vector3(w, h, d), col, yaw)
	_collider(b, Vector3(cx, gy + h * 0.5, cz), Vector3(w, h, d), yaw)
	# Roof: pitched pair or flat parapet, some collapsed (tilted).
	if pitched:
		var rh := minf(w, d) * 0.26
		_box(b, "vc", Vector3(cx, gy + h + rh * 0.5, cz),
			Vector3(w + 0.7, 0.35, d * 0.62), C_ROOF, yaw, 26.0)
		_box(b, "vc", Vector3(cx, gy + h + rh * 0.5, cz),
			Vector3(w + 0.7, 0.35, d * 0.62), C_ROOF.darkened(0.15), yaw, -26.0)
	else:
		_box(b, "vc", Vector3(cx, gy + h + 0.28, cz),
			Vector3(w + 0.5, 0.55, d + 0.5), C_ROOF, yaw,
			_rng.randf_range(-2.5, 2.5) if _rng.randf() < 0.3 else 0.0)
	if _rng.randf() < 0.65:
		_box(b, "vc", Vector3(cx + w * 0.28, gy + h + 1.1, cz - d * 0.2),
			Vector3(1.1, 2.4, 1.1), col.darkened(0.25), yaw)
	# Broken windows on both long faces; a few boarded, a few lit.
	var basis := Basis(Vector3.UP, deg_to_rad(yaw))
	var floors := maxi(1, int(h / 3.4))
	var cols := maxi(2, int(w / 4.2))
	for face in [-1.0, 1.0]:
		for fl in range(floors):
			for cix in range(cols):
				if _rng.randf() < 0.24:
					continue
				var lx := -w * 0.5 + (float(cix) + 0.5) * (w / float(cols))
				var ly := gy + 2.1 + float(fl) * 3.3
				if ly > gy + h - 1.0:
					continue
				var pos := Vector3(cx, 0, cz) + basis * Vector3(lx, 0,
					face * (d * 0.5 + 0.07))
				pos.y = ly
				var lit := _rng.randf() < 0.10
				_box(b, "flicker" if lit else "glass", pos,
					Vector3(1.35, 1.9, 0.10), Color.WHITE, yaw)
				if _rng.randf() < 0.30: # boarded planks
					_box(b, "vc", pos + basis * Vector3(0, 0.3,
						face * 0.09), Vector3(1.7, 0.34, 0.07),
						C_WOOD, yaw, 0, _rng.randf_range(-14, 14))
	# Dark doorway + torn awning + graffiti panel on some.
	var door_pos := Vector3(cx, 0, cz) + basis * Vector3(0, 0, d * 0.5 + 0.07)
	door_pos.y = gy + 1.35
	_box(b, "glass", door_pos, Vector3(1.7, 2.7, 0.10), Color.WHITE, yaw)
	if _rng.randf() < 0.5:
		var awn := Vector3(cx, 0, cz) + basis * Vector3(0, 0, d * 0.5 + 1.1)
		awn.y = gy + 3.1
		_box(b, "vc", awn, Vector3(4.6, 0.14, 2.3),
			Color(0.30, 0.16, 0.16), yaw, 18.0, 4.0)
	if _rng.randf() < 0.45:
		var gp := Vector3(cx, 0, cz) + basis * Vector3(w * 0.24, 0,
			d * 0.5 + 0.10)
		gp.y = gy + 1.9
		_sign_quad(b, gp, 5.2, 2.4, "graffiti", yaw)

func _buildings(b: Dictionary) -> void:
	# [x, z, w, d, h, yaw, colour, pitched] — hand-placed blocks
	# between the streets; hotel/warehouse/chapel/house are bespoke.
	var specs := [
		[1565, -330, 30, 24, 13, 0, 0, false], [1565, -190, 28, 22, 10, 0, 1, true],
		[1565, -455, 26, 20, 9, 0, 2, true], [1565, -75, 30, 22, 12, 0, 3, false],
		[1700, -455, 34, 22, 15, 0, 4, false], [1860, -455, 32, 22, 11, 0, 5, true],
		[2015, -440, 28, 24, 14, 0, 0, false], [1700, -330, 30, 24, 9, 0, 2, true],
		[1865, -335, 30, 22, 16, 0, 1, false], [1705, -190, 32, 22, 12, 0, 3, false],
		[1865, -195, 28, 22, 8, 0, 4, true], [2015, -190, 26, 22, 11, 0, 5, true],
		[1700, -75, 34, 22, 10, 0, 0, true], [2015, -80, 28, 22, 13, 0, 2, false],
		[1565, -120, 24, 18, 7, 0, 5, true], [1860, -75, 26, 20, 9, 0, 3, true],
		[2015, -330, 24, 20, 8, 0, 4, true], [1650, -260, 0, 0, 0, 0, 0, false],
	]
	for s in specs:
		if float(s[2]) <= 0.0:
			continue
		_building(b, s[0], s[1], s[2], s[3], s[4], s[5], s[6], s[7])
	# Cafe ruin on the main street with its sign.
	_building(b, 1695, -300, 26, 18, 7.5, 0, 1, true)
	_sign(b, Vector3(1695, SeaDataScript.UMBRA_Y + 6.4, -290.6),
		11.0, 2.6, "cafe", 0.0, SeaDataScript.UMBRA_Y)
	_sign(b, Vector3(1628, SeaDataScript.UMBRA_Y + 3.4, -246),
		5.0, 2.4, "no_entry", 0.0, SeaDataScript.UMBRA_Y)
	_sign(b, Vector3(1932, SeaDataScript.UMBRA_Y + 3.4, -274),
		5.0, 2.4, "keep_out", 180.0, SeaDataScript.UMBRA_Y)
	# Water tower silhouette.
	var wt := Vector3(1995, SeaDataScript.UMBRA_Y, -455)
	for lx in [-3.4, 3.4]:
		for lz in [-3.4, 3.4]:
			_beam(b, "vc", wt + Vector3(lx, 0, lz),
				wt + Vector3(lx * 0.55, 17, lz * 0.55), 0.4, C_RUST)
	_cyl(b, "vc", wt + Vector3(0, 20.5, 0), 5.6, 5.6, 7.0,
		Color(0.30, 0.26, 0.24), 12)
	_cyl(b, "vc", wt + Vector3(0, 25.6, 0), 6.0, 0.4, 3.4, C_ROOF, 12)
	_collider(b, wt + Vector3(0, 9, 0), Vector3(8, 18, 8))

func _shell(b: Dictionary, cx: float, cz: float, w: float, d: float,
		h: float, col: Color, door_side: int) -> void:
	## Walk-in shell: 4 walls (door gap in one), roof, floor.
	## door_side: 0 south(+z) 1 north(-z) 2 west(-x) 3 east(+x)
	var gy := SeaDataScript.UMBRA_Y
	var t := 0.45
	_box(b, "vc", Vector3(cx, gy + 0.06, cz), Vector3(w, 0.12, d),
		C_CONCRETE.darkened(0.25))
	_box(b, "vc", Vector3(cx, gy + h + 0.25, cz), Vector3(w + 0.8, 0.5, d + 0.8),
		C_ROOF)
	var gap := 3.4
	# North / south walls.
	for side in [-1.0, 1.0]:
		var is_door: bool = (door_side == 0 and side > 0) \
			or (door_side == 1 and side < 0)
		var wz: float = cz + side * d * 0.5
		if is_door:
			var seg := (w - gap) * 0.5
			for sx in [-1.0, 1.0]:
				_box(b, "vc", Vector3(cx + sx * (gap * 0.5 + seg * 0.5),
					gy + h * 0.5, wz), Vector3(seg, h, t), col)
				_collider(b, Vector3(cx + sx * (gap * 0.5 + seg * 0.5),
					gy + h * 0.5, wz), Vector3(seg, h, t))
			_box(b, "vc", Vector3(cx, gy + h - 0.7, wz),
				Vector3(gap, 1.4, t), col)
		else:
			_box(b, "vc", Vector3(cx, gy + h * 0.5, wz),
				Vector3(w, h, t), col)
			_collider(b, Vector3(cx, gy + h * 0.5, wz), Vector3(w, h, t))
	# West / east walls.
	for side in [-1.0, 1.0]:
		var is_door: bool = (door_side == 2 and side < 0) \
			or (door_side == 3 and side > 0)
		var wx: float = cx + side * w * 0.5
		if is_door:
			var seg := (d - gap) * 0.5
			for sz in [-1.0, 1.0]:
				_box(b, "vc", Vector3(wx, gy + h * 0.5,
					cz + sz * (gap * 0.5 + seg * 0.5)),
					Vector3(t, h, seg), col)
				_collider(b, Vector3(wx, gy + h * 0.5,
					cz + sz * (gap * 0.5 + seg * 0.5)),
					Vector3(t, h, seg))
			_box(b, "vc", Vector3(wx, gy + h - 0.7, cz),
				Vector3(t, 1.4, gap), col)
		else:
			_box(b, "vc", Vector3(wx, gy + h * 0.5, cz),
				Vector3(t, h, d), col)
			_collider(b, Vector3(wx, gy + h * 0.5, cz), Vector3(t, h, d))

## One shadowless omni per enterable shell so interiors read in the
## gloom (emissive lamps alone do not light the room).
func _interior_light(pos: Vector3, col: Color, energy: float = 2.4) -> void: # PHASE3 U07
	var light := OmniLight3D.new()
	light.position = pos
	light.light_color = col
	light.light_energy = energy
	light.omni_range = 27.0
	light.shadow_enabled = false
	add_child(light)

func _warehouse(b: Dictionary) -> void:
	var c := SeaDataScript.UMBRA_WAREHOUSE
	_shell(b, c.x, c.z, 44, 30, 10.5, Color(0.34, 0.30, 0.26), 2)
	_sign(b, Vector3(c.x - 22.6, SeaDataScript.UMBRA_Y + 8.2, c.z),
		16.0, 3.6, "warehouse", -90.0, SeaDataScript.UMBRA_Y)
	# Interior: shelving rows, crates, hanging flicker lamps.
	for i in range(3):
		var sx := c.x - 12.0 + float(i) * 11.0
		for lvl in range(3):
			_box(b, "vc", Vector3(sx, SeaDataScript.UMBRA_Y + 1.1
				+ float(lvl) * 2.0, c.z - 9.0), Vector3(8.5, 0.18, 2.2),
				C_RUST)
		for px in [-4.0, 4.0]:
			_box(b, "vc", Vector3(sx + px, SeaDataScript.UMBRA_Y + 3.2,
				c.z - 9.0), Vector3(0.3, 6.4, 2.2), C_DARK)
		for k in range(6):
			_box(b, "vc", Vector3(sx - 3.4 + float(k % 3) * 3.2,
				SeaDataScript.UMBRA_Y + 1.75 + float(k / 3) * 2.0,
				c.z - 9.0), Vector3(2.2, 1.1, 1.8),
				C_WOOD.lightened(_rng.randf_range(-0.08, 0.14)))
	for i in range(4):
		var lx := c.x - 15.0 + float(i) * 10.0
		_beam(b, "vc", Vector3(lx, SeaDataScript.UMBRA_Y + 10.4, c.z),
			Vector3(lx, SeaDataScript.UMBRA_Y + 8.3, c.z), 0.07, C_DARK)
		_cyl(b, "flicker", Vector3(lx, SeaDataScript.UMBRA_Y + 8.05, c.z),
			0.55, 0.22, 0.5, Color.WHITE, 9)
	_interior_light(Vector3(c.x - 8, SeaDataScript.UMBRA_Y + 7.4, c.z),
		Color(0.85, 0.92, 0.88))
	_interior_light(Vector3(c.x + 12, SeaDataScript.UMBRA_Y + 7.4, c.z),
		Color(0.85, 0.92, 0.88))

func _hotel(b: Dictionary) -> void:
	var c := SeaDataScript.UMBRA_HOTEL
	_shell(b, c.x, c.z, 42, 26, 15.0, Color(0.44, 0.38, 0.36), 0) # PHASE8 warm plaster, gloom kept outside
	_sign(b, Vector3(c.x, SeaDataScript.UMBRA_Y + 13.2, c.z + 13.6),
		19.0, 3.8, "hotel", 0.0, SeaDataScript.UMBRA_Y)
	# Upper windows on the south face, mostly dark, two lit.
	for fl in range(3):
		for cix in range(8):
			var lit := (fl == 1 and cix == 5) or (fl == 2 and cix == 1)
			_box(b, "flicker" if lit else "glass",
				Vector3(c.x - 17.5 + float(cix) * 5.0,
					SeaDataScript.UMBRA_Y + 6.2 + float(fl) * 3.4,
					c.z + 13.3), Vector3(2.0, 2.5, 0.10), Color.WHITE)
	# Lobby: reception desk, stairs, chandelier, overturned chairs.
	var gy := SeaDataScript.UMBRA_Y
	_box(b, "vc", Vector3(c.x, gy + 0.65, c.z - 6.0), Vector3(9, 1.3, 1.6),
		C_WOOD.darkened(0.2))
	_box(b, "vc", Vector3(c.x, gy + 1.38, c.z - 6.0), Vector3(9.4, 0.16, 1.9),
		C_WOOD.lightened(0.15))
	# SLICE A: 10 gentle risers (0.38 m) the hero can actually
	# climb; the old 7 x 0.55 m steps defeated the step assist.
	# Solid staircase: each step top is one 0.38 m riser above
	# the last (first step 0.38 over the lobby floor), with a
	# matching collider — steps were visual-only before, and a
	# floating tread's first riser defeated the step assist.
	for i in range(10):
		var top_y := gy + float(i + 1) * 0.38
		var step_h := float(i + 1) * 0.38
		_box(b, "vc", Vector3(c.x + 14.5, gy + step_h * 0.5,
			c.z + 7.6 - float(i) * 0.95), Vector3(4.2, step_h, 1.05),
			C_CONCRETE.lightened(0.25)) # SLICE D readable treads
		_collider(b, Vector3(c.x + 14.5, gy + step_h * 0.5,
			c.z + 7.6 - float(i) * 0.95), Vector3(4.2, step_h, 1.05))
	# Top landing so the climb ends standing, not falling through.
	_box(b, "vc", Vector3(c.x + 14.5, gy + 1.90, c.z - 2.4),
		Vector3(4.2, 3.80, 2.2), C_CONCRETE.lightened(0.25))
	_collider(b, Vector3(c.x + 14.5, gy + 1.90, c.z - 2.4),
		Vector3(4.2, 3.80, 2.2))
	_cyl(b, "flicker", Vector3(c.x, gy + 7.6, c.z + 2.0), 1.5, 0.5, 1.1,
		Color.WHITE, 10)
	_beam(b, "vc", Vector3(c.x, gy + 14.8, c.z + 2.0),
		Vector3(c.x, gy + 8.2, c.z + 2.0), 0.09, C_DARK)
	for i in range(5):
		_box(b, "vc", Vector3(c.x - 12.0 + float(i) * 5.5, gy + 0.4,
			c.z + 5.5), Vector3(1.1, 0.8, 1.1), Color(0.30, 0.16, 0.20),
			_rng.randf_range(0, 180), 0, 65.0 if i % 2 == 0 else 0.0)
	_sign_quad(b, Vector3(c.x - 10.0, gy + 4.6, c.z - 12.7), 6.0, 3.0,
		"graffiti", 0.0)
	_interior_light(Vector3(c.x, gy + 6.6, c.z + 2.0),
		Color(1.0, 0.85, 0.62), 3.4) # PHASE3 U07 lobby reads
	# SLICE D: Slice A lobby/stairs were near-silhouette (one omni
	# 15 m from the staircase in Umbra fog). Warm light over the
	# stairs + desk so hero and treads read clearly.
	_interior_light(Vector3(c.x + 14.5, gy + 6.2, c.z + 2.0),
		Color(1.0, 0.88, 0.66), 3.4)
	_interior_light(Vector3(c.x, gy + 5.4, c.z - 6.0),
		Color(1.0, 0.88, 0.66), 3.2)
	# PHASE3 U07: entry + stair-landing pools (still gloom outside).
	_interior_light(Vector3(c.x, gy + 5.0, c.z + 10.0),
		Color(1.0, 0.88, 0.66), 3.0)
	_interior_light(Vector3(c.x + 14.5, gy + 7.0, c.z - 4.0),
		Color(1.0, 0.88, 0.66), 3.0)

func _house(b: Dictionary) -> void:
	var c := Vector3(1650, SeaDataScript.UMBRA_Y, -160)
	_shell(b, c.x, c.z, 19, 15, 6.5, Color(0.36, 0.33, 0.28), 0)
	var gy := SeaDataScript.UMBRA_Y
	_box(b, "vc", Vector3(c.x, gy + 7.6, c.z), Vector3(20.5, 0.35, 10.5),
		C_ROOF, 0, 24.0)
	_box(b, "vc", Vector3(c.x, gy + 7.6, c.z), Vector3(20.5, 0.35, 10.5),
		C_ROOF.darkened(0.12), 0, -24.0)
	_box(b, "vc", Vector3(c.x - 4.0, gy + 0.55, c.z), Vector3(3.6, 1.1, 1.8),
		C_WOOD)
	_box(b, "flicker", Vector3(c.x - 4.0, gy + 1.35, c.z),
		Vector3(0.22, 0.5, 0.22), Color.WHITE)

func _chapel(b: Dictionary) -> void:
	var c := SeaDataScript.UMBRA_CHAPEL
	var gy := SeaDataScript.UMBRA_Y
	_shell(b, c.x, c.z, 24, 34, 11.0, Color(0.30, 0.30, 0.32), 0)
	_box(b, "vc", Vector3(c.x, gy + 12.6, c.z), Vector3(25.5, 0.4, 20),
		C_ROOF, 0, 30.0)
	_box(b, "vc", Vector3(c.x, gy + 12.6, c.z), Vector3(25.5, 0.4, 20),
		C_ROOF.darkened(0.12), 0, -30.0)
	# Bell tower + spire + cross.
	_box(b, "vc", Vector3(c.x, gy + 13.0, c.z + 15.0), Vector3(7, 26, 7),
		Color(0.28, 0.28, 0.31))
	_collider(b, Vector3(c.x, gy + 13.0, c.z + 15.0), Vector3(7, 26, 7))
	_cyl(b, "vc", Vector3(c.x, gy + 29.5, c.z + 15.0), 5.2, 0.3, 7.0,
		C_ROOF, 8)
	_box(b, "vc", Vector3(c.x, gy + 34.6, c.z + 15.0), Vector3(0.35, 3.4, 0.35),
		C_DARK)
	_box(b, "vc", Vector3(c.x, gy + 35.0, c.z + 15.0), Vector3(1.9, 0.35, 0.35),
		C_DARK)
	_box(b, "flicker", Vector3(c.x, gy + 21.5, c.z + 18.6),
		Vector3(2.6, 4.6, 0.12), Color.WHITE)
	_cyl(b, "flicker", Vector3(c.x, gy + 18.2, c.z + 15.0), 0.85, 0.4, 1.5,
		Color.WHITE, 9)
	_sign(b, Vector3(c.x, gy + 5.2, c.z + 17.6), 12.0, 2.8, "chapel", 0.0, gy)
	# Pews inside.
	for i in range(4):
		for sx in [-5.5, 5.5]:
			_box(b, "vc", Vector3(c.x + sx, gy + 0.55, c.z - 8.0
				+ float(i) * 4.2), Vector3(7.5, 1.1, 1.3), C_WOOD.darkened(0.25))
	_box(b, "vc", Vector3(c.x, gy + 0.8, c.z - 14.0), Vector3(4.5, 1.6, 1.8),
		C_CONCRETE)

func _street_dressing(b: Dictionary) -> void:
	var gy := SeaDataScript.UMBRA_Y
	# Flickering street lamps along main + cross streets.
	var lamp_pts: Array = []
	var x := 1545.0
	while x < 2050.0:
		lamp_pts.append(Vector3(x, gy, -269.5))
		lamp_pts.append(Vector3(x + 27.0, gy, -250.5))
		x += 55.0
	for sx in [1620.0, 1780.0, 1940.0]:
		var z := -450.0
		while z < -70.0:
			lamp_pts.append(Vector3(sx - 7.5, gy, z))
			z += 62.0
	for p in lamp_pts:
		_cyl(b, "vc", p + Vector3(0, 3.4, 0), 0.13, 0.09, 6.8, C_DARK, 7)
		_box(b, "flicker", p + Vector3(0, 6.95, 0), Vector3(0.85, 0.22, 0.4),
			Color.WHITE)
	# Wrecked cars.
	var wrecks := [[1685, -256, 12, 0], [1855, -264, -8, 1],
		[1786, -180, 84, 0], [1946, -330, 96, 1], [1590, -264, 4, 0]]
	for wk in wrecks:
		var wp := Vector3(wk[0], gy + (0.95 if wk[3] == 1 else 0.55), wk[1])
		var rust := Color(0.34, 0.22, 0.16) if wk[3] == 0 \
			else Color(0.22, 0.26, 0.30)
		_box(b, "vc", wp, Vector3(4.4, 0.85, 1.9), rust, wk[2],
			0, 172.0 if wk[3] == 1 else 2.0)
		_box(b, "glass", wp + Vector3(0, 0.62, 0), Vector3(2.3, 0.65, 1.7),
			Color.WHITE, wk[2])
		_collider(b, wp, Vector3(4.4, 1.4, 1.9), wk[2])
	# Barricades + crates on streets.
	for bp in [Vector3(1620, gy, -300), Vector3(1780, gy, -150),
			Vector3(1940, gy, -400), Vector3(1720, gy, -260)]:
		var byaw := _rng.randf_range(-12, 12)
		_box(b, "vc", bp + Vector3(0, 0.7, 0), Vector3(5.5, 1.4, 0.5),
			C_CONCRETE.darkened(0.2), byaw)
		_box(b, "vc", bp + Vector3(0, 1.15, 0), Vector3(5.5, 0.3, 0.56),
			Color(0.55, 0.30, 0.12), byaw)
		# P10 WS2: honest collider (was visual-only, drove through).
		_collider(b, bp + Vector3(0, 0.7, 0), Vector3(5.5, 1.4, 0.56), byaw)

func _scatter_kit() -> void:
	var gy := SeaDataScript.UMBRA_Y
	var centre := SeaDataScript.UMBRA_CENTRE
	# Dead crooked pines around the shore + streets.
	var pines: Array = []
	var n_pine := int(52.0 * _detail)
	for i in range(n_pine):
		var a := _rng.randf_range(0, TAU)
		var r := _rng.randf_range(0.80, 0.97)
		var p := Vector3(centre.x + cos(a) * SeaDataScript.UMBRA_RADII.x * r,
			0, centre.y + sin(a) * SeaDataScript.UMBRA_RADII.y * r)
		p.y = SeaDataScript.umbra_ground_y(p) - 0.1
		pines.append(Kit.xf(p, _rng.randf_range(0, 360),
			_rng.randf_range(2.6, 4.2), _rng.randf_range(-7, 7)))
	for p in [Vector3(1600, gy, -285), Vector3(1755, gy, -238),
			Vector3(1905, gy, -282), Vector3(1660, gy, -360),
			Vector3(1830, gy, -160), Vector3(1555, gy, -235)]:
		pines.append(Kit.xf(p, _rng.randf_range(0, 360), 3.4,
			_rng.randf_range(-6, 6)))
	_add_mm(GRAVE + "pine-crooked.glb", pines, 520.0)
	# Shore rocks.
	var rocks: Array = []
	for i in range(int(38.0 * _detail)):
		var a := TAU * float(i) / 38.0 + _rng.randf_range(-0.05, 0.05)
		var p := Vector3(centre.x + cos(a) * SeaDataScript.UMBRA_RADII.x * 0.99,
			-0.25, centre.y + sin(a) * SeaDataScript.UMBRA_RADII.y * 0.99)
		rocks.append(Kit.xf(p, _rng.randf_range(0, 360),
			_rng.randf_range(2.2, 4.6), _rng.randf_range(-8, 8)))
	_add_mm(GRAVE + "rocks.glb", rocks, 620.0)
	# Graveyard: stones, graves, iron fence, crypts, crosses.
	var gv := SeaDataScript.UMBRA_GRAVEYARD
	var stones: Array = []
	var stone_files := ["gravestone-cross", "gravestone-round",
		"gravestone-broken", "gravestone-wide"]
	var per_file: Dictionary = {}
	for i in range(int(30.0 * _detail)):
		var p := gv + Vector3(_rng.randf_range(-34, 34), 0,
			_rng.randf_range(-30, 30))
		var f: String = stone_files[i % stone_files.size()]
		if not per_file.has(f):
			per_file[f] = []
		per_file[f].append(Kit.xf(p, _rng.randf_range(-24, 24) + 180.0,
			_rng.randf_range(1.7, 2.3), _rng.randf_range(-9, 9)))
	for f in per_file.keys():
		_add_mm(GRAVE + f + ".glb", per_file[f], 380.0)
	var graves: Array = []
	for i in range(12):
		graves.append(Kit.xf(gv + Vector3(-30.0 + float(i % 4) * 17.0, 0.02,
			-24.0 + float(i / 4) * 20.0), 180.0, 2.6))
	_add_mm(GRAVE + "grave.glb", graves, 380.0)
	var fences: Array = []
	var fx := gv.x - 40.0
	while fx <= gv.x + 40.0:
		fences.append(Kit.xf(Vector3(fx, gy, gv.z - 36.0), 0, 2.6))
		fences.append(Kit.xf(Vector3(fx, gy, gv.z + 36.0), 0, 2.6))
		fx += 2.6
	var fz := gv.z - 36.0
	while fz <= gv.z + 36.0:
		fences.append(Kit.xf(Vector3(gv.x - 40.0, gy, fz), 90, 2.6))
		fences.append(Kit.xf(Vector3(gv.x + 40.0, gy, fz), 90, 2.6))
		fz += 2.6
	_add_mm(GRAVE + "iron-fence.glb", fences, 420.0)
	for spec in [[gv + Vector3(-26, 0, -18), 20.0, 4.2, "crypt-large"],
			[gv + Vector3(24, 0, 14), -35.0, 3.6, "crypt"],
			[gv + Vector3(6, 0, -28), 8.0, 3.8, "crypt-large"]]:
		var node := Kit.instance(GRAVE + spec[3] + ".glb", spec[0],
			spec[1], spec[2], 460.0)
		if node:
			add_child(node)
	var benches: Array = []
	for p in [Vector3(1645, gy, -248), Vector3(1760, gy, -272),
			Vector3(1890, gy, -248), Vector3(1788, gy, -395)]:
		benches.append(Kit.xf(p, _rng.randf_range(0, 360), 2.4, 4.0))
	_add_mm(GRAVE + "bench-damaged.glb", benches, 340.0)
	var debris: Array = []
	for i in range(int(26.0 * _detail)):
		debris.append(Kit.xf(Vector3(_rng.randf_range(1540, 2040), gy,
			_rng.randf_range(-460, -60)), _rng.randf_range(0, 360),
			_rng.randf_range(2.0, 3.6)))
	_add_mm(GRAVE + "debris.glb", debris, 340.0)
	# Dock cargo: containers + piles + rowboat wreck.
	for spec in [[Vector3(1518, gy, -286), 4.0, "cargo-container-a"],
			[Vector3(1518, gy + 2.7, -286), -3.0, "cargo-container-b"],
			[Vector3(1546, gy, -238), 88.0, "cargo-container-b"],
			[Vector3(1496, 0.9, -248), 12.0, "cargo-pile-a"]]:
		var node := Kit.instance(WATER_KIT + spec[2] + ".glb", spec[0],
			spec[1], 3.4, 520.0)
		if node:
			_tint_kit(node, WATER_KIT)
			if spec[2].begins_with("cargo-container"):
				node.scale = Vector3(3.6, 2.45, 3.6)
			add_child(node)
	var wreck := Kit.instance(WATER_KIT + "boat-row-large.glb",
		Vector3(1528, 0.15, -196), 38.0, 2.6, 420.0)
	if wreck:
		_tint_kit(wreck, WATER_KIT)
		wreck.rotation_degrees.z = 24.0
		add_child(wreck)
	var coffin := Kit.instance(GRAVE + "coffin-old.glb",
		Vector3(1656, gy + 0.05, -164), 24.0, 2.5, 300.0)
	if coffin:
		_tint_kit(coffin, GRAVE)
		add_child(coffin)

## Kenney colormaps are cheerful; tint everything in Port Umbra
## toward dead grey-green so pines/fences/graves read haunted.
func _kit_tint_mat(kit_dir: String) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load(kit_dir + "Textures/colormap.png")
	mat.albedo_color = Color(0.30, 0.38, 0.34) # PHASE9 pines grey-green, not mint cones
	mat.roughness = 0.95
	return mat

func _tint_kit(node: Node, kit_dir: String) -> void:
	var mat := _kit_tint_mat(kit_dir)
	for n in node.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).material_override = mat
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_override = mat

func _add_mm(path: String, transforms: Array, vis: float) -> void:
	var mmi := Kit.multimesh(path, transforms, vis)
	if mmi:
		mmi.material_override = _kit_tint_mat(
			GRAVE if path.begins_with(GRAVE) else WATER_KIT)
		add_child(mmi)

func _ghost_ship() -> void:
	var ship := Kit.instance(WATER_KIT + "ship-small-ghost.glb",
		SeaDataScript.GHOST_SHIP + Vector3(0, -0.7, 0), 24.0, 3.4, 1100.0)
	if ship:
		_tint_kit(ship, WATER_KIT)
		ship.rotation_degrees.z = 5.5
		add_child(ship)
	var label := Label3D.new()
	label.text = _t("☠ The Drowned Bride", "")
	label.font_size = 72
	label.pixel_size = 0.010
	label.modulate = Color(0.75, 0.85, 0.82, 0.9)
	label.outline_size = 14
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = SeaDataScript.GHOST_SHIP + Vector3(0, 26, 0)
	label.visibility_range_end = 800.0
	add_child(label)

func _mist_and_crows() -> void:
	var mist_mat := StandardMaterial3D.new()
	mist_mat.albedo_color = Color(0.82, 0.88, 0.86, 0.13)
	mist_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mist_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mist_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var n_mist := int(16.0 * _detail) + 4
	for i in range(n_mist):
		var mi := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(_rng.randf_range(70, 150),
			_rng.randf_range(40, 90))
		quad.orientation = QuadMesh.FACE_Y
		mi.mesh = quad
		mi.material_override = mist_mat
		mi.position = Vector3(_rng.randf_range(1520, 2050),
			_rng.randf_range(2.2, 5.5), _rng.randf_range(-470, -50))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 700.0
		add_child(mi)
		_mists.append({"node": mi, "speed": _rng.randf_range(0.7, 1.8)})
	# Crows circling the chapel tower: two flapping wing quads each.
	var crow_mat := StandardMaterial3D.new()
	crow_mat.albedo_color = Color(0.04, 0.04, 0.06)
	crow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	crow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var n_crow := int(9.0 * _detail) + 3
	for i in range(n_crow):
		var crow := Node3D.new()
		for sx in [-1.0, 1.0]:
			var wing := MeshInstance3D.new()
			var quad := QuadMesh.new()
			quad.size = Vector2(1.15, 0.42)
			quad.orientation = QuadMesh.FACE_Y
			wing.mesh = quad
			wing.material_override = crow_mat
			wing.position = Vector3(sx * 0.58, 0, 0)
			wing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			crow.add_child(wing)
		add_child(crow)
		_crows.append({"node": crow, "phase": _rng.randf_range(0, TAU),
			"radius": _rng.randf_range(26, 58),
			"height": _rng.randf_range(30, 44),
			"speed": _rng.randf_range(0.14, 0.24)})

func _ghosts_spawn() -> void:
	var ghost_mat := StandardMaterial3D.new()
	ghost_mat.albedo_color = Color(0.78, 0.92, 0.94, 0.55)
	ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ghost_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ghost_mat.emission_enabled = true
	ghost_mat.emission = Color(0.55, 0.80, 0.85)
	ghost_mat.emission_energy_multiplier = 0.7
	var spots := [SeaDataScript.UMBRA_HOTEL + Vector3(0, 1.15, -7.6),
		SeaDataScript.UMBRA_WAREHOUSE + Vector3(14, 0.4, 6),
		SeaDataScript.UMBRA_CHAPEL + Vector3(0, 0.4, -13.0)]
	for spot in spots:
		var ghost := Kit.instance(GRAVE + "character-ghost.glb", spot,
			_rng.randf_range(0, 360), 2.7, 190.0)
		if ghost == null:
			continue
		for n in ghost.find_children("*", "MeshInstance3D", true, false):
			(n as MeshInstance3D).material_override = ghost_mat
		var ap := ghost.find_child("AnimationPlayer", true, false) \
			as AnimationPlayer
		if ap and ap.has_animation("idle"):
			ap.play("idle")
		add_child(ghost)
		_ghosts.append({"node": ghost, "home": spot, "gone_t": 0.0,
			"seen": false})

func _door_labels() -> void:
	var gy := SeaDataScript.UMBRA_Y
	var labels := [
		[_t("⌂ Warehouse 13 — walk in", ""),
			SeaDataScript.UMBRA_WAREHOUSE + Vector3(-23, 6.5, 0)],
		[_t("⌂ Hotel Nocturne — walk in", ""),
			SeaDataScript.UMBRA_HOTEL + Vector3(0, 6.0, 14.5)],
		[_t("⌂ Abandoned House — walk in", ""),
			Vector3(1650, gy + 5.2, -151)],
		[_t("⌂ St. Fog Chapel — walk in", ""),
			SeaDataScript.UMBRA_CHAPEL + Vector3(0, 6.4, 19.5)],
		[_t("★ Notice Board — tap INTERACT for missions", "★ INTERACT"),
			SeaDataScript.UMBRA_NOTICE + Vector3(0, 4.6, 0)],
		[_t("🔔 Dock Bell — tap INTERACT to call the boat", "🔔 INTERACT"),
			Vector3(1448, 5.2, -253.2)],
	]
	for item in labels:
		var label := Label3D.new()
		label.text = item[0]
		label.font_size = 64
		label.pixel_size = 0.0075
		label.modulate = Color(0.88, 0.93, 0.90)
		label.outline_size = 14
		label.outline_modulate = Color(0, 0, 0, 0.9)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.position = item[1]
		label.visibility_range_end = 240.0
		add_child(label)

func _make_cargo() -> Node3D:
	var node := Node3D.new()
	node.name = "DrownedCargo"
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.5, 1.1, 1.5)
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.30, 0.42, 0.40)
	mat.emission_enabled = true
	mat.emission = Color(0.25, 0.85, 0.75)
	mat.emission_energy_multiplier = 0.85
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(mi)
	var label := Label3D.new()
	label.text = _t("📦 Drowned Cargo — tap INTERACT", "📦 INTERACT")
	label.font_size = 64
	label.pixel_size = 0.007
	label.modulate = Color(0.65, 1.0, 0.92)
	label.outline_size = 14
	label.outline_modulate = Color(0, 0, 0, 0.9)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.position.y = 1.6
	label.visibility_range_end = 260.0
	node.add_child(label)
	return node

func _build_marker() -> void:
	_marker = Node3D.new()
	_marker.name = "UmbraObjectiveMarker"
	var beam := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.55
	cyl.bottom_radius = 1.15
	cyl.height = 34.0
	cyl.radial_segments = 12
	beam.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.55, 0.95, 0.85, 0.30)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam.material_override = mat
	beam.position.y = 17.0
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.visibility_range_end = 900.0
	_marker.add_child(beam)
	_marker_label = Label3D.new()
	_marker_label.font_size = 72
	_marker_label.pixel_size = 0.009
	_marker_label.modulate = Color(0.75, 1.0, 0.92)
	_marker_label.outline_size = 16
	_marker_label.outline_modulate = Color(0, 0, 0, 0.9)
	_marker_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_marker_label.no_depth_test = true
	_marker_label.position.y = 7.5
	_marker_label.visibility_range_end = 900.0
	_marker.add_child(_marker_label)
	_marker.visible = false
	add_child(_marker)

# ============================================================ NPCs
func _spawn_npcs() -> void:
	if _crime == null:
		return
	var gy := SeaDataScript.UMBRA_Y
	var homes := [Vector3(1605, gy, -252), Vector3(1752, gy, -268),
		Vector3(1908, gy, -252), Vector3(1788, gy, -368),
		Vector3(1932, gy, -150), Vector3(1652, gy, -132)]
	for home in homes:
		# Faction 4 (violet) = the Umbra gang in this town.
		var npc = _crime.call("_spawn_faction_npc", 4, 0,
			home + Vector3(0, 0.1, 0))
		if npc:
			_npcs.append(npc)

func _ambush(count: int) -> void:
	var sorted := _npcs.duplicate()
	sorted.sort_custom(func(a, b):
		return a.global_position.distance_squared_to(_hero.global_position) \
			< b.global_position.distance_squared_to(_hero.global_position))
	for i in range(mini(count, sorted.size())):
		var npc = sorted[i]
		if is_instance_valid(npc) and int(npc.get("ai_state")) != 3:
			npc.set("ai_state", 2)
			npc.set("speed", 4.3)

func _stand_down() -> void:
	for npc in _npcs:
		if is_instance_valid(npc) and int(npc.get("ai_state")) == 2:
			npc.set("ai_state", 0)
			npc.set("speed", 2.6)

# ============================================================ missions
func _feedback(msg: String) -> void:
	if _director:
		_director.call("feedback", msg)

func _set_objective(text: String, marker_pos: Vector3,
		marker_text: String) -> void:
	if _obj_label:
		_obj_label.text = text
		_obj_label.visible = text != ""
	if _marker:
		_marker.visible = text != ""
		_marker.global_position = marker_pos
		_marker_label.text = marker_text

func _start_mission() -> void:
	if _mission != "":
		_feedback(_t("Finish the current job first.",
			""))
		return
	if not bool(_state.get("m1_done", false)):
		_mission = "m1_go"
		_mission_t = 300.0
		_feedback(_t("★ Cargo of the Drowned — recover the crate from Warehouse 13.",
			""))
		_set_objective(_t("★ Cargo of the Drowned: enter Warehouse 13",
			""),
			SeaDataScript.UMBRA_WAREHOUSE + Vector3(-23, 0, 0),
			_t("Warehouse 13", "Warehouse 13"))
	elif not bool(_state.get("m2_done", false)):
		_mission = "m2_chapel"
		_mission_t = 300.0
		_feedback(_t("★ Escape the Fog — ring the chapel bell… if you dare.",
			""))
		_set_objective(_t("★ Escape the Fog: ring the St. Fog chapel bell — tap INTERACT",
			"★ INTERACT"),
			SeaDataScript.UMBRA_CHAPEL + Vector3(0, 0, 19.5),
			_t("Chapel Bell", ""))
	else:
		_feedback(_t("Port Umbra has no more work. The fog keeps the rest.",
			""))

func _fail_mission(reason_en: String, reason_ar: String) -> void:
	_feedback(_t("✖ Mission failed — ", "")
		+ _t(reason_en, reason_ar)
		+ _t(" Retry at the notice board.", ""))
	_mission = ""
	_stand_down()
	_set_objective("", Vector3.ZERO, "")
	if _cargo_node:
		_cargo_node.position = SeaDataScript.UMBRA_WAREHOUSE \
			+ Vector3(-8.0, 0.75, 4.0)

func _complete_mission(reward: int, en: String, ar: String) -> void:
	if _director:
		_director.call("add_cash", reward, _t(en, ar))
		_director.call("snd_stinger", "mission_complete")
	_mission = ""
	_stand_down()
	_set_objective("", Vector3.ZERO, "")

func _mission_tick(delta: float) -> void:
	if _mission == "" or _hero == null:
		return
	_mission_t -= delta
	if _mission_t <= 0.0:
		_fail_mission("the fog closed in.", "")
		return
	var hp := _hero.global_position
	var mins := int(_mission_t) / 60
	var secs := int(_mission_t) % 60
	var clock := "  ⏱ %d:%02d" % [mins, secs]
	match _mission:
		"m1_go":
			if _obj_label:
				_obj_label.text = _t(
					"★ Cargo of the Drowned: take the crate in Warehouse 13 — tap INTERACT",
					"★ 13 INTERACT") + clock
		"m1_cargo", "m1_return":
			if _cargo_node:
				_cargo_node.global_position = hp + Vector3(0, 2.25, 0)
				_cargo_node.rotation.y += delta * 1.4
			if _obj_label:
				_obj_label.text = _t(
					"★ Carry the cargo back to your boat at the dock!",
					"") + clock
			if hp.distance_to(SeaDataScript.UMBRA_DOCK) < 16.0 \
					or (_boat and hp.distance_to(_boat.global_position) < 9.0):
				_state["m1_done"] = true
				if _cargo_node:
					_cargo_node.position = SeaDataScript.UMBRA_DOCK \
						+ Vector3(2.0, 1.6, 3.0)
				_complete_mission(800, "Cargo of the Drowned complete",
					"")
				_feedback(_t("The crate whispers. You do not open it. +800 CR",
					". . +800 CR"))
		"m2_chapel":
			if _obj_label:
				_obj_label.text = _t(
					"★ Escape the Fog: ring the chapel bell — tap INTERACT",
					"★ INTERACT") + clock
		"m2_escape":
			if _obj_label:
				_obj_label.text = _t(
					"★ ESCAPE! Reach the boat and sail away from Port Umbra!",
					"") + clock
			var on_boat := _hero_state != null \
				and int(_hero_state.get("state")) == 6 # ON_BOAT
			if on_boat and _boat and _boat.global_position.distance_to(
					SeaDataScript.UMBRA_DOCK) > 175.0:
				_state["m2_done"] = true
				_complete_mission(1000, "Escape the Fog complete",
					"")
				_feedback(_t("The bell stops. The fog lets you go. +1000 CR",
					". . +1000 CR"))

func _unhandled_input(event: InputEvent) -> void:
	if _hero == null or not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	var hp := _hero.global_position
	if key.keycode == KEY_G \
			and hp.distance_to(Vector3(1448, 0.9, -253.2)) < 7.0:
		if _boat and _boat.has_method("recall_to"):
			_boat.call("recall_to", SeaDataScript.UMBRA_BERTH, -PI * 0.5)
			_feedback(_t("🔔 The boat drifts back to the pier.",
				""))
		return
	if key.keycode != KEY_E:
		return
	if hp.distance_to(SeaDataScript.UMBRA_NOTICE) < 6.5:
		_start_mission()
	elif _mission == "m1_go" and _cargo_node \
			and hp.distance_to(_cargo_node.global_position) < 4.5:
		_mission = "m1_return"
		_mission_t = maxf(_mission_t, 210.0)
		_feedback(_t("⚠ The Umbra gang heard that. RUN to the boat!",
			""))
		_ambush(3)
		_set_objective(_t("★ Carry the cargo back to your boat!",
			""),
			SeaDataScript.UMBRA_DOCK, _t("Your Boat", ""))
	elif _mission == "m2_chapel" and hp.distance_to(
			SeaDataScript.UMBRA_CHAPEL + Vector3(0, 0, 19.5)) < 8.0:
		_mission = "m2_escape"
		_mission_t = 240.0
		_feedback(_t("🔔 The bell tolls itself. They are coming — ESCAPE!",
			""))
		_ambush(5)
		for crow in _crows:
			crow["speed"] = float(crow["speed"]) * 2.6
			crow["radius"] = float(crow["radius"]) * 1.7
		_set_objective(_t("★ ESCAPE to your boat!", ""),
			SeaDataScript.UMBRA_DOCK, _t("Your Boat", ""))

# ============================================================ process
func _process(delta: float) -> void:
	_time += delta
	# Lamp flicker: mostly on, random dropouts.
	var flick := _mats.get("flicker") as StandardMaterial3D
	if flick:
		var drop := 0.25 if fposmod(sin(_time * 23.7) * 43758.5, 1.0) < 0.06 \
			else 1.0
		flick.emission_energy_multiplier = (1.25
			+ sin(_time * 31.0) * 0.22 + sin(_time * 7.3) * 0.30) * drop
	for m in _mists:
		var node := m["node"] as MeshInstance3D
		node.position.x += float(m["speed"]) * delta
		if node.position.x > 2080.0:
			node.position.x = 1500.0
	var tower := SeaDataScript.UMBRA_CHAPEL + Vector3(0, 0, 15.0)
	for crow in _crows:
		crow["phase"] = float(crow["phase"]) + float(crow["speed"]) * delta
		var ph: float = crow["phase"]
		var node := crow["node"] as Node3D
		node.position = Vector3(tower.x + cos(ph) * float(crow["radius"]),
			SeaDataScript.UMBRA_Y + float(crow["height"])
			+ sin(_time * 0.9 + ph * 3.0) * 2.2,
			tower.z + sin(ph) * float(crow["radius"]))
		node.rotation.y = -ph
		var flap := sin(_time * 9.0 + ph * 7.0) * 0.75
		var wings := node.get_children()
		if wings.size() == 2:
			(wings[0] as Node3D).rotation.z = flap
			(wings[1] as Node3D).rotation.z = -flap
	if _hero == null:
		return
	var hp := _hero.global_position
	if not _arrived and SeaDataScript.in_umbra(hp):
		_arrived = true
		_feedback(_t("🌫 Port Umbra — population 0. Missions at the notice board.",
			""))
	# Ghosts vanish when approached, return later.
	for g in _ghosts:
		var node := g["node"] as Node3D
		if float(g["gone_t"]) > 0.0:
			g["gone_t"] = float(g["gone_t"]) - delta
			if float(g["gone_t"]) <= 0.0:
				node.visible = true
			continue
		node.position.y = float((g["home"] as Vector3).y) \
			+ sin(_time * 1.7 + node.position.x) * 0.16
		if hp.distance_to(node.global_position) < 6.0:
			node.visible = false
			g["gone_t"] = 24.0
			if not bool(g["seen"]):
				g["seen"] = true
				_feedback(_t("👻 Something was standing there…",
					""))
	# Gang proximity hostility (outside scripted ambushes).
	_warned_t = maxf(_warned_t - delta, 0.0)
	for npc in _npcs:
		if not is_instance_valid(npc) or int(npc.get("ai_state")) == 3:
			continue
		var d := (npc as Node3D).global_position.distance_to(hp)
		if d < 12.0 and int(npc.get("ai_state")) == 0:
			npc.set("ai_state", 2)
			npc.set("speed", 4.2)
			if _warned_t <= 0.0:
				_warned_t = 14.0
				_feedback(_t("⚠ The Umbra gang attacks!",
					""))
		elif d > 75.0 and int(npc.get("ai_state")) == 2 \
				and _mission == "":
			npc.set("ai_state", 0)
			npc.set("speed", 2.6)
	_mission_tick(delta)
	if _marker and _marker.visible:
		_marker.rotation.y += delta * 0.8
