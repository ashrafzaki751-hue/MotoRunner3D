class_name CityLifeEnhancer
extends Node3D

## Task 17.17 Living City Motion & Diversity:
## - 6 Moving Yachts, Sailboats & Tourist Ships along North & East Coastlines
## - Emergency & Service Vehicle Visual Diversity (Police, Ambulance, Taxi) on TrafficV4
## - Expanded Pedestrian Diversity

var _vessels: Array = []
var _skyline: MeshInstance3D = null # P7-6
var _clouds: MeshInstance3D = null # P7-6
var _hero_ref: Node3D = null

func setup(traffic_mgr: Node, ped_mgr: Node) -> void:
	_spawn_skyline_and_clouds()
	_spawn_moving_vessels()
	_enhance_traffic_and_peds(traffic_mgr, ped_mgr)

func _process(delta: float) -> void:
	var t := Time.get_ticks_msec() * 0.001
	# P7-6: skyline ring + cloud layer follow the hero (25 m snap so
	# they read as distant, not attached). Two draw calls total.
	if _skyline:
		if _hero_ref == null or not is_instance_valid(_hero_ref):
			_hero_ref = get_tree().current_scene.find_child("HeroV3", true, false) as Node3D if get_tree().current_scene else null
		if _hero_ref:
			var hp := _hero_ref.global_position
			var snap := Vector3(snappedf(hp.x, 25.0), 0.0, snappedf(hp.z, 25.0))
			_skyline.global_position = snap
			if _clouds:
				_clouds.global_position = snap + Vector3(fmod(t * 2.2, 240.0) - 120.0, 0.0, 0.0)
	for v in _vessels:
		var node: Node3D = v["node"]
		var axis: Vector3 = v["axis"]
		var min_v: float = v["min"]
		var max_v: float = v["max"]
		var spd: float = v["speed"]
		node.global_position += axis * spd * delta
		node.position.y = -1.35 + sin(t * 1.4 + v["phase"]) * 0.10
		if axis.x != 0.0:
			if node.global_position.x > max_v:
				node.global_position.x = min_v
		elif axis.z != 0.0:
			if node.global_position.z > max_v:
				node.global_position.z = min_v

func _spawn_moving_vessels() -> void:
	var hull_mat := StandardMaterial3D.new()
	hull_mat.albedo_color = Color(0.95, 0.96, 0.98)
	hull_mat.roughness = 0.25

	var trim_mat := StandardMaterial3D.new()
	trim_mat.albedo_color = Color(0.12, 0.34, 0.62)
	trim_mat.roughness = 0.30

	var defs := [
		{"pos": Vector3(-550.0, -1.35, -1085.0), "axis": Vector3(1, 0, 0), "min": -850.0, "max": 850.0, "speed": 6.5, "scale": 1.2},
		{"pos": Vector3(-120.0, -1.35, -1140.0), "axis": Vector3(1, 0, 0), "min": -850.0, "max": 850.0, "speed": 8.0, "scale": 1.6},
		{"pos": Vector3(320.0, -1.35, -1060.0), "axis": Vector3(1, 0, 0), "min": -850.0, "max": 850.0, "speed": 5.5, "scale": 1.0},
		{"pos": Vector3(1065.0, -1.35, -550.0), "axis": Vector3(0, 0, 1), "min": -750.0, "max": 650.0, "speed": 7.0, "scale": 1.5},
		{"pos": Vector3(1110.0, -1.35, -120.0), "axis": Vector3(0, 0, 1), "min": -750.0, "max": 650.0, "speed": 9.0, "scale": 2.1},
		{"pos": Vector3(1045.0, -1.35, 220.0), "axis": Vector3(0, 0, 1), "min": -750.0, "max": 650.0, "speed": 6.0, "scale": 1.1}
	]

	for i in range(defs.size()):
		var d: Dictionary = defs[i]
		var boat := Node3D.new()
		boat.name = "MovingVessel_%02d" % i
		boat.position = d["pos"]
		boat.scale = Vector3.ONE * d["scale"]
		var dir: Vector3 = d["axis"]
		boat.rotation.y = atan2(dir.x, dir.z)

		var hull := MeshInstance3D.new()
		var hm := BoxMesh.new(); hm.size = Vector3(2.8, 1.1, 8.5)
		hull.mesh = hm; hull.material_override = hull_mat
		boat.add_child(hull)

		var cabin := MeshInstance3D.new()
		var cm := BoxMesh.new(); cm.size = Vector3(2.1, 1.3, 4.2)
		cabin.mesh = cm; cabin.position = Vector3(0.0, 1.1, -0.4); cabin.material_override = trim_mat
		boat.add_child(cabin)

		add_child(boat)
		_vessels.append({"node": boat, "axis": dir, "min": d["min"], "max": d["max"], "speed": d["speed"], "phase": float(i) * 1.1})

func _enhance_traffic_and_peds(_traffic_mgr: Node, ped_mgr: Node) -> void:
	if ped_mgr and "active_ped_target" in ped_mgr:
		# City Program 2 / Phase C: 16 -> 22 (+37.5%) — this assignment is
		# the live pedestrian density knob (it overrides the scene export
		# at runtime). The manager's pool grew 22 -> 30 in the same phase,
		# so the higher target has headroom for pair/district spawns.
		ped_mgr.active_ped_target = 26 # P6-5 street life (pool 30, settings cap still wins)


# ============================================================
# Program 7 item 6 — distant skyline silhouette ring + cloud layer.
# Buildings stream out at 460-600 m, so the horizon was empty sky.
# One merged mesh of ~96 fog-hazed towers at 760-850 m (inside the
# 900 m camera far, deep in the fog = silhouette depth) and one
# merged mesh of soft cloud quads. Both follow the hero snapped;
# +2 draw calls, no shadows, no colliders, ~1.2k tris, one 128px
# procedural alpha texture. Low tier keeps them (cheaper than the
# dressing it sheds) — they carry the horizon on every tier.
# ============================================================
func _spawn_skyline_and_clouds() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 712367
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# P8-6: deeper blue-grey silhouettes (were near-white, read as
	# unfinished cylinders in fog) + window-grid texture below.
	var tints := [Color(0.42, 0.52, 0.66), Color(0.48, 0.57, 0.70), Color(0.38, 0.48, 0.62), Color(0.52, 0.60, 0.72)]
	for i in range(96):
		var ang := TAU * float(i) / 96.0 + rng.randf_range(-0.02, 0.02)
		var radius := rng.randf_range(810.0, 880.0)
		var centre := Vector3(cos(ang) * radius, 0.0, sin(ang) * radius)
		var w := rng.randf_range(38.0, 84.0)
		var h := rng.randf_range(26.0, 84.0) * (1.18 if i % 9 == 0 else 1.0) # P7-6 silhouette, not slabs
		var tint: Color = tints[i % 4]
		# Two stacked boxes (setback) facing the centre.
		_sky_box(st, centre, ang, w, h, 42.0, tint)
		if h > 70.0:
			_sky_box(st, centre, ang, w * 0.62, h * 1.22, 34.0, tint.lightened(0.06))
	st.generate_normals()
	_skyline = MeshInstance3D.new()
	_skyline.name = "P7SkylineRing"
	_skyline.mesh = st.commit()
	var smat := StandardMaterial3D.new()
	smat.vertex_color_use_as_albedo = true
	smat.albedo_texture = _skyline_facade_texture() # P8-6 windows
	smat.texture_repeat = 1 # TEXTURE_REPEAT_ENABLED (P8-6)
	smat.texture_filter = 3 # linear+mipmaps
	smat.roughness = 1.0
	smat.metallic = 0.0
	_skyline.material_override = smat
	_skyline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_skyline.custom_aabb = AABB(Vector3(-950, -10, -950), Vector3(1900, 220, 1900))
	add_child(_skyline)

	# Clouds: soft radial-alpha horizontal quads, merged.
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	for y in range(128):
		for x in range(128):
			var d := Vector2(float(x) - 64.0, float(y) - 64.0).length() / 62.0
			var a := clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a * 0.55))
	var ctex := ImageTexture.create_from_image(img)
	var cst := SurfaceTool.new()
	cst.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(30):
		var ang2 := rng.randf() * TAU
		var rad2 := rng.randf_range(120.0, 680.0)
		var cc := Vector3(cos(ang2) * rad2, rng.randf_range(235.0, 310.0), sin(ang2) * rad2)
		for puff in range(3):
			var off := Vector3(rng.randf_range(-46.0, 46.0), rng.randf_range(-4.0, 5.0), rng.randf_range(-20.0, 20.0))
			var sz := Vector2(rng.randf_range(110.0, 230.0), rng.randf_range(46.0, 84.0))
			_cloud_quad(cst, cc + off, sz, rng.randf_range(0.0, 180.0))
	cst.generate_normals()
	_clouds = MeshInstance3D.new()
	_clouds.name = "P7CloudLayer"
	_clouds.mesh = cst.commit()
	var cmat := StandardMaterial3D.new()
	cmat.albedo_texture = ctex
	cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	cmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	cmat.no_depth_test = false
	_clouds.material_override = cmat
	_clouds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_clouds.custom_aabb = AABB(Vector3(-900, 200, -900), Vector3(1800, 160, 1800))
	add_child(_clouds)

func _sky_box(st: SurfaceTool, centre: Vector3, ang: float, w: float, h: float, depth: float, tint: Color) -> void:
	var fwd := Vector3(-cos(ang), 0.0, -sin(ang)) # toward city centre
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var hw := w * 0.5
	var hd := depth * 0.5
	var corners := [
		centre - right * hw - fwd * hd, centre + right * hw - fwd * hd,
		centre + right * hw + fwd * hd, centre - right * hw + fwd * hd]
	st.set_color(tint)
	for face in range(4):
		var a: Vector3 = corners[face]
		var b: Vector3 = corners[(face + 1) % 4]
		var face_w := a.distance_to(b)
		var u1 := face_w / 16.0 # P8-6 window bays ~16 m per texture tile
		var v1 := h / 16.0
		st.set_normal((b - a).cross(Vector3.UP).normalized())
		st.set_uv(Vector2(0, v1)); st.add_vertex(a)
		st.set_uv(Vector2(u1, v1)); st.add_vertex(b)
		st.set_uv(Vector2(u1, 0)); st.add_vertex(b + Vector3(0, h, 0))
		st.set_uv(Vector2(0, v1)); st.add_vertex(a)
		st.set_uv(Vector2(u1, 0)); st.add_vertex(b + Vector3(0, h, 0))
		st.set_uv(Vector2(0, 0)); st.add_vertex(a + Vector3(0, h, 0))
	# P8-6 roof cap (darker parapet slab) so towers end like buildings.
	st.set_color(tint.darkened(0.38))
	st.set_normal(Vector3.UP)
	var top := centre + Vector3(0, h, 0)
	var tc := [top - right * hw - fwd * hd, top + right * hw - fwd * hd,
		top + right * hw + fwd * hd, top - right * hw + fwd * hd]
	st.set_uv(Vector2(0.02, 0.02)); st.add_vertex(tc[0])
	st.set_uv(Vector2(0.06, 0.02)); st.add_vertex(tc[1])
	st.set_uv(Vector2(0.06, 0.06)); st.add_vertex(tc[2])
	st.set_uv(Vector2(0.02, 0.02)); st.add_vertex(tc[0])
	st.set_uv(Vector2(0.06, 0.06)); st.add_vertex(tc[2])
	st.set_uv(Vector2(0.02, 0.06)); st.add_vertex(tc[3])
	st.set_color(Color.WHITE)

## P8-6: 256px procedural facade (concrete + window grid, some lit)
## generated in code — no download, ~64 KB, one shared texture.
func _skyline_facade_texture() -> ImageTexture:
	var img := Image.create(256, 256, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for y in range(256):
		for x in range(256):
			var n := rng.randf_range(-0.03, 0.03)
			img.set_pixel(x, y, Color(0.78 + n, 0.80 + n, 0.84 + n))
	for row in range(8):
		for col in range(6):
			var x0 := 14 + col * 40
			var y0 := 12 + row * 30
			var lit := rng.randf() < 0.16
			var glass := Color(0.98, 0.82, 0.45) if lit else Color(0.16, 0.24, 0.36).lightened(rng.randf_range(0.0, 0.25))
			for y in range(y0, y0 + 19):
				for x in range(x0, x0 + 26):
					img.set_pixel(x, y, glass)
			for x in range(x0 - 2, x0 + 28): # sill shadow
				img.set_pixel(x, y0 + 20, Color(0.45, 0.47, 0.52))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _cloud_quad(st: SurfaceTool, centre: Vector3, size: Vector2, rot_deg: float) -> void:
	var b := Basis(Vector3.UP, deg_to_rad(rot_deg))
	var hx := size.x * 0.5
	var hz := size.y * 0.5
	var p := [centre + b * Vector3(-hx, 0, -hz), centre + b * Vector3(hx, 0, -hz),
		centre + b * Vector3(hx, 0, hz), centre + b * Vector3(-hx, 0, hz)]
	var uv := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	st.set_normal(Vector3.DOWN)
	for idx in [0, 1, 2, 0, 2, 3]:
		st.set_uv(uv[idx])
		st.add_vertex(p[idx])
