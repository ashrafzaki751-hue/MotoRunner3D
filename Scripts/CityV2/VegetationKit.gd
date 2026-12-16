class_name VegetationKit
extends Node3D

## Phase 4 WS-B — ground-cover vegetation layer (new module; registered
## by CityWorldAtmosphereSystem.setup(), the owned file that already
## owns sky/weather, so no cell-builder edits were needed).
##
## Two MultiMeshes total (2 draw calls): wind-swayed grass tufts
## (crossed alpha quads, in-house generated blade texture) and leafy
## bushes (crossed quads on the city's existing CC0 leaf-cutout
## texture). Instances stream in a disc around the camera on a
## deterministic hash grid: every tuft gets its own scale, yaw and
## tint from its world cell, so neighbours are never twins, and the
## same spot always regrows identically. Placement is zone-aware:
## suburb/coastal lawn pads, beach grass, Harbor Island lawns, dry
## desert scrub (clear of the highway/gas/motel/turnaround), and
## grey-green Port Umbra scrub. Roads, the island loop and building
## pads are avoided by construction where the layout is known.
## No colliders (ground cover), no shadows cast, distance-faded in
## the shader so the disc edge never pops.

const GridData := preload("res://Scripts/CityV2/CityGridData.gd")

const TUFT_MAX := 2600
const BUSH_MAX := 240
const REBUILD_MOVE := 16.0

var _tufts: MultiMeshInstance3D
var _bushes: MultiMeshInstance3D
var _grid: RefCounted
var _centre := Vector3(1.0e9, 0, 1.0e9)
var _check_t := 0.0
var _radius := 55.0
var _density := 1.0
var stats := {"tufts": 0, "bushes": 0}

const WIND_SHADER := """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform float sway_amp = 0.06;
uniform float fade_start = 38.0;
uniform float fade_end = 58.0;
varying vec3 world_pos;
varying vec4 inst_col;
void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_pos = wp;
	inst_col = COLOR;
	float weight = clamp(1.0 - UV.y, 0.0, 1.0);
	weight *= weight;
	float gust = sin(TIME * 2.0 + wp.x * 0.31 + wp.z * 0.27)
		+ 0.4 * sin(TIME * 4.6 + wp.x * 0.83 - wp.z * 0.5);
	VERTEX.x += gust * sway_amp * weight;
	VERTEX.z += cos(TIME * 1.7 + wp.z * 0.37 + wp.x * 0.2) * sway_amp * 0.7 * weight;
}
void fragment() {
	float cam_d = distance(CAMERA_POSITION_WORLD, world_pos);
	if (cam_d > fade_start) {
		float keep = 1.0 - smoothstep(fade_start, fade_end, cam_d);
		float bayer = fract(sin(dot(floor(FRAGCOORD.xy), vec2(12.9898, 78.233))) * 43758.5453);
		if (bayer > keep) discard;
	}
	vec4 tex = texture(albedo_tex, UV);
	if (tex.a < 0.32) discard;
	float ao = mix(0.78, 1.22, 1.0 - UV.y);
	vec3 veg_col = tex.rgb * inst_col.rgb * ao;
	ALBEDO = veg_col;
	EMISSION = veg_col * 0.22;
	ROUGHNESS = 0.92;
	SPECULAR = 0.18;
}
"""

func _ready() -> void:
	_grid = GridData.new()
	_tufts = _make_multimesh(_tuft_mesh(), _wind_material(_blade_texture(), 0.055), TUFT_MAX, "GrassTufts")
	_bushes = _make_multimesh(_bush_mesh(),
		_wind_material(load("res://Assets/CityV2/Textures/city_leaf_cutout_albedo.png"), 0.03),
		BUSH_MAX, "Bushes")
	add_child(_tufts)
	add_child(_bushes)

func _make_multimesh(mesh: Mesh, mat: Material, cap: int, node_name: String) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = cap
	mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Instances span the disc; the default AABB is one tuft at origin.
	mmi.custom_aabb = AABB(Vector3(-3400, -60, -3400), Vector3(6800, 240, 6800))
	return mmi

func _wind_material(tex: Texture2D, sway: float) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = WIND_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("albedo_tex", tex)
	mat.set_shader_parameter("sway_amp", sway)
	return mat

## In-house grass-blade alpha sprite: ~110 tapered blades with
## per-blade hue/lean variation and a few pale seed heads.
func _blade_texture() -> ImageTexture:
	var s := 256
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 4177
	for i in range(120):
		var bx := rng.randf_range(14.0, float(s - 14))
		var lean := rng.randf_range(-46.0, 46.0)
		var h := rng.randf_range(120.0, 238.0)
		var w0 := rng.randf_range(2.6, 4.6)
		var hue := rng.randf()
		var base := Color(0.13, 0.30, 0.10).lerp(Color(0.30, 0.44, 0.16), hue)
		var tip := Color(0.42, 0.58, 0.24).lerp(Color(0.62, 0.66, 0.34), hue)
		var steps := 26
		for k in range(steps):
			var t := float(k) / float(steps - 1)
			var cx := bx + lean * t * t
			var cy := float(s - 2) - h * t
			var w := maxf(w0 * (1.0 - t * 0.92), 0.6)
			var col := base.lerp(tip, t)
			for dx in range(-2, 3):
				if absf(float(dx)) <= w:
					var px := int(cx) + dx
					var py := int(cy)
					if px >= 0 and px < s and py >= 0 and py < s:
						img.set_pixel(px, py, Color(col.r, col.g, col.b, 1.0))
		if i % 9 == 0: # seed head
			var hx := int(bx + lean)
			var hy := int(float(s - 2) - h)
			for dy in range(-7, 8):
				for dx in range(-2, 3):
					var px := hx + dx
					var py := hy + dy
					if px >= 0 and px < s and py >= 0 and py < s \
							and absf(float(dx)) + absf(float(dy)) * 0.35 < 3.0:
						img.set_pixel(px, py, Color(0.78, 0.70, 0.42, 1.0))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _cross_quads(width: float, height: float, planes: int, y_base: float) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for p in range(planes):
		var a := PI * float(p) / float(planes)
		var dir := Vector3(cos(a), 0, sin(a)) * width * 0.5
		var base := verts.size()
		verts.append_array([-dir + Vector3(0, y_base, 0), dir + Vector3(0, y_base, 0),
			dir + Vector3(0, y_base + height, 0), -dir + Vector3(0, y_base + height, 0)])
		for k in range(4):
			normals.append(Vector3.UP)
		uvs.append_array([Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)])
		indices.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _tuft_mesh() -> ArrayMesh:
	return _cross_quads(0.80, 0.46, 3, 0.0)

func _bush_mesh() -> ArrayMesh:
	return _cross_quads(1.5, 1.05, 3, 0.05)

func _quality() -> void:
	var settings := get_tree().get_first_node_in_group("settings") if is_inside_tree() else null
	var level := 2
	if settings != null and "current_level" in settings:
		level = int(settings.get("current_level"))
	match level:
		0:
			_radius = 34.0
			_density = 0.45
		1:
			_radius = 44.0
			_density = 0.75
		_:
			_radius = 56.0
			_density = 1.0
	for mmi in [_tufts, _bushes]:
		var mat := mmi.material_override as ShaderMaterial
		mat.set_shader_parameter("fade_start", _radius * 0.68)
		mat.set_shader_parameter("fade_end", _radius * 1.02)

func _process(delta: float) -> void:
	_check_t -= delta
	if _check_t > 0.0:
		return
	_check_t = 0.35
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var focus := cam.global_position
	if Vector2(focus.x - _centre.x, focus.z - _centre.z).length() < REBUILD_MOVE:
		return
	_quality()
	_rebuild(focus)

func _hash01(ix: int, iz: int, salt: int) -> float:
	var h := (ix * 374761393 + iz * 668265263 + salt * 2246822519) & 0x7fffffff
	h = (h ^ (h >> 13)) * 1274126177 & 0x7fffffff
	return float(h & 0xffff) / 65535.0

## Returns [ground_y, tint, density] or [] where no cover grows.
func _zone(px: float, pz: float) -> Array:
	# Desert highway corridor: dry scrub, clear of road and stops.
	if pz > 640.0 and px < -540.0 and px > -1320.0:
		if absf(px + 750.0) < 26.0:
			return []
		if px > -960.0 and px < -790.0 and pz > 1400.0 and pz < 1650.0:
			return []
		if px > -710.0 and px < -530.0 and pz > 2030.0 and pz < 2360.0:
			return []
		if Vector2(px, pz).distance_to(Vector2(-750, 2760)) < 62.0:
			return []
		return [0.0, Color(1.65, 1.28, 0.42), 0.34]
	# Harbor Island: lawns inside the sand rim, clear of loop/landing.
	var idx := (px + 50.0) / 300.0
	var idz := (pz + 2180.0) / 230.0
	var ir := sqrt(idx * idx + idz * idz)
	if ir < 0.94 and pz < -1900.0:
		if absf(px + 50.0) < 11.0 and pz > -2100.0:
			return [] # landing road
		var on_loop_x := (absf(pz + 2080.0) < 10.0 or absf(pz + 2280.0) < 10.0) \
			and px > -205.0 and px < 105.0
		var on_loop_z := (absf(px + 190.0) < 10.0 or absf(px - 90.0) < 10.0) \
			and pz > -2295.0 and pz < -2065.0
		if on_loop_x or on_loop_z:
			return []
		var gy := 1.5
		if ir > 0.72:
			gy = lerpf(1.5, 0.55, clampf((ir - 0.72) / 0.20, 0.0, 1.0))
		return [gy, Color(0.95, 1.08, 0.88), 0.95]
	# Port Umbra: grey-green scrub on the island ellipse.
	var udx := (px - 1780.0) / 310.0
	var udz := (pz + 260.0) / 250.0
	if udx * udx + udz * udz < 0.92:
		return [0.4, Color(0.62, 0.72, 0.60), 0.42]
	# Legacy walk-in interiors sit on lawn pads: never grow inside.
	for ip in [Vector2(-434.6, -921.0), Vector2(-534.6, -921.0),
			Vector2(-165.4, -179.0), Vector2(-134.6, -179.0)]:
		if Vector2(px, pz).distance_to(ip) < 12.0:
			return []
	# City: suburb/coastal lawn pads + beach grass.
	if px > -1000.0 and px < 1000.0 and pz > -1000.0 and pz < 1000.0:
		if pz < -946.0 or px > 946.0:
			return [0.08, Color(1.08, 1.02, 0.72), 0.30] # dune grass
		var gx := clampi(int(floor((px + 1000.0) / 100.0)), 0, 19)
		var gz := clampi(int(floor((pz + 1000.0) / 100.0)), 0, 19)
		var cell = _grid.grid[gx][gz]
		if cell.district != GridData.District.SUBURBS_COASTAL:
			return []
		if gz == 0 or gx == 19:
			return [] # corniche promenade pavement, not lawn
		var lx := absf(fposmod(px + 1000.0, 100.0) - 50.0)
		var lz := absf(fposmod(pz + 1000.0, 100.0) - 50.0)
		if lx < 8.5 or lx > 46.0 or lz < 8.5 or lz > 46.0:
			return [] # roads / pavements between quadrant pads
		return [0.14, Color(1.05, 1.14, 0.96), 0.8]
	return []

func _rebuild(focus: Vector3) -> void:
	_centre = focus
	var tuft_mm := _tufts.multimesh
	var bush_mm := _bushes.multimesh
	var ti := 0
	var bi := 0
	var step := 2.1
	var span := int(_radius / step)
	var cx := int(floor(focus.x / step))
	var cz := int(floor(focus.z / step))
	for ix in range(cx - span, cx + span + 1):
		for iz in range(cz - span, cz + span + 1):
			var jx := (_hash01(ix, iz, 1) - 0.5) * step * 1.5
			var jz := (_hash01(ix, iz, 2) - 0.5) * step * 1.5
			var px := float(ix) * step + jx
			var pz := float(iz) * step + jz
			if Vector2(px - focus.x, pz - focus.z).length() > _radius:
				continue
			var zone := _zone(px, pz)
			if zone.is_empty():
				continue
			var dens := float(zone[2]) * _density
			var roll := _hash01(ix, iz, 3)
			var tint: Color = zone[1]
			# Per-tuft tint jitter: no adjacent twins.
			tint = tint.lerp(Color(1.12, 1.10, 0.78), _hash01(ix, iz, 4) * 0.45)
			tint = tint * lerpf(0.82, 1.14, _hash01(ix, iz, 5))
			if roll < dens * 0.055 and bi < BUSH_MAX:
				var bs := lerpf(0.75, 1.65, _hash01(ix, iz, 6))
				var basis := Basis(Vector3.UP, _hash01(ix, iz, 7) * TAU) \
					.scaled(Vector3(bs, bs * lerpf(0.8, 1.15, _hash01(ix, iz, 8)), bs))
				bush_mm.set_instance_transform(bi,
					Transform3D(basis, Vector3(px, float(zone[0]), pz)))
				bush_mm.set_instance_color(bi, tint * 1.35)
				bi += 1
			elif roll < dens and ti < TUFT_MAX:
				var ts := lerpf(0.65, 1.25, _hash01(ix, iz, 6))
				var basis := Basis(Vector3.UP, _hash01(ix, iz, 7) * TAU) \
					.scaled(Vector3(ts, ts * lerpf(0.75, 1.3, _hash01(ix, iz, 8)), ts))
				tuft_mm.set_instance_transform(ti,
					Transform3D(basis, Vector3(px, float(zone[0]), pz)))
				tuft_mm.set_instance_color(ti, tint)
				ti += 1
	tuft_mm.visible_instance_count = ti
	bush_mm.visible_instance_count = bi
	stats = {"tufts": ti, "bushes": bi}
