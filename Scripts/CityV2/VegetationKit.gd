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
# Perf WS-B: double-buffered chunked rebuild. A full rebuild is
# ~2800 hash-grid cells in one frame (measured 6-9 ms on the
# build VM, a visible hitch while driving); it now fills the
# hidden back buffer a few rows per frame and swaps visibility
# when done. Same deterministic placement, spread over ~5 frames.
var _back_tufts: MultiMeshInstance3D
var _back_bushes: MultiMeshInstance3D
const _ROWS_PER_FRAME := 12
var _rb_active := false
var _rb_focus := Vector3.ZERO
var _rb_radius := 55.0
var _rb_density := 1.0
var _rb_tuft_mm: MultiMesh
var _rb_bush_mm: MultiMesh
var _rb_ti := 0
var _rb_bi := 0
var _rb_span := 0
var _rb_cx := 0
var _rb_cz := 0
var _rb_ix := 0
var _grid: RefCounted
var _centre := Vector3(1.0e9, 0, 1.0e9)
var _check_t := 0.0
var _radius := 55.0
var _density := 1.0
# Perf WS-B: cached settings node (was a group scan per rebuild)
# and _zone() results via members (was an Array alloc per grid
# cell, ~2800 per rebuild at High radius).
var _settings: Node = null
var _zone_y := 0.0
var _zone_tint := Color.WHITE
var _zone_dens := 0.0
const _INTERIOR_PADS: Array[Vector2] = [Vector2(-434.6, -921.0),
		Vector2(-534.6, -921.0), Vector2(-165.4, -179.0), Vector2(-134.6, -179.0)]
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
	var tuft_mesh := _tuft_mesh()
	var tuft_mat := _wind_material(_blade_texture(), 0.055)
	_tufts = _make_multimesh(tuft_mesh, tuft_mat, TUFT_MAX, "GrassTufts")
	_back_tufts = _make_multimesh(tuft_mesh, tuft_mat, TUFT_MAX, "GrassTuftsBack")
	var bush_mesh := _bush_mesh()
	var bush_mat := _wind_material(
		load("res://Assets/CityV2/Textures/city_leaf_cutout_albedo.png"), 0.03)
	_bushes = _make_multimesh(bush_mesh, bush_mat, BUSH_MAX, "Bushes")
	_back_bushes = _make_multimesh(bush_mesh, bush_mat, BUSH_MAX, "BushesBack")
	add_child(_tufts)
	add_child(_bushes)
	add_child(_back_tufts)
	add_child(_back_bushes)
	_back_tufts.visible = false
	_back_bushes.visible = false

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
	if _settings == null or not is_instance_valid(_settings):
		_settings = get_tree().get_first_node_in_group("settings") if is_inside_tree() else null
	var level := 2
	if _settings != null and "current_level" in _settings:
		level = int(_settings.get("current_level"))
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
	if _rb_active:
		if _rebuild_rows(_ROWS_PER_FRAME):
			_finish_rebuild(true)
		return
	_check_t -= delta
	if _check_t > 0.0:
		return
	_check_t = 0.35
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var focus := cam.global_position
	var mdx := focus.x - _centre.x
	var mdz := focus.z - _centre.z
	if mdx * mdx + mdz * mdz < REBUILD_MOVE * REBUILD_MOVE:
		return
	_quality()
	_begin_rebuild(focus, _back_tufts, _back_bushes)

func _hash01(ix: int, iz: int, salt: int) -> float:
	var h := (ix * 374761393 + iz * 668265263 + salt * 2246822519) & 0x7fffffff
	h = (h ^ (h >> 13)) * 1274126177 & 0x7fffffff
	return float(h & 0xffff) / 65535.0

## Perf WS-B: true where cover grows; ground_y/tint/density land
## in _zone_y/_zone_tint/_zone_dens (no per-cell Array alloc).
func _zone(px: float, pz: float) -> bool:
	# Desert highway corridor: dry scrub, clear of road and stops.
	if pz > 640.0 and px < -540.0 and px > -1320.0:
		if absf(px + 750.0) < 26.0:
			return false
		if px > -960.0 and px < -790.0 and pz > 1400.0 and pz < 1650.0:
			return false
		if px > -710.0 and px < -530.0 and pz > 2030.0 and pz < 2360.0:
			return false
		if px > -740.0 and pz > 1800.0 and pz < 2010.0:
			return false # WS-D Canyon Road
		var tdx := px + 750.0
		var tdz := pz - 2760.0
		if tdx * tdx + tdz * tdz < 3844.0: # 62 m turnaround
			return false
		_zone_y = 0.0
		_zone_tint = Color(1.38, 1.10, 0.40) # PROF17 wsC
		_zone_dens = 0.34
		return true
	# WS-D Pinewood Forest + canyon scrub (clear of loop roads).
	if pz > 1040.0 and pz < 2120.0 and px > -820.0 and px < 980.0:
		if absf(px - 650.0) < 10.0 and pz > 1150.0:
			return false
		if absf(pz - 1560.0) < 10.0 and px > 200.0:
			return false
		if absf(px - 900.0) < 10.0 and pz > 1530.0:
			return false
		if absf(pz - 1980.0) < 10.0 and px > 620.0:
			return false
		if px > 260.0 and px < 440.0 and pz < 1820.0:
			return false # river gorge
		if pz > 1660.0 and pz < 1840.0 and px > -300.0 and px < 200.0:
			return false # serpentine road band
		if pz > 1820.0 and pz < 1990.0 and px > -760.0 and px < -220.0:
			return false # canyon road band
		_zone_y = 0.05
		if px > 520.0:
			_zone_tint = Color(0.72, 0.92, 0.68) # PROF17 wsC
			_zone_dens = 1.0
		else:
			_zone_tint = Color(0.98, 0.88, 0.56) # PROF17 wsC
			_zone_dens = 0.45
		return true
	# Harbor Island: lawns inside the sand rim, clear of loop/landing.
	var idx := (px + 50.0) / 300.0
	var idz := (pz + 2180.0) / 230.0
	var ir := sqrt(idx * idx + idz * idz)
	if ir < 0.94 and pz < -1900.0:
		if absf(px + 50.0) < 11.0 and pz > -2100.0:
			return false # landing road
		var on_loop_x := (absf(pz + 2080.0) < 10.0 or absf(pz + 2280.0) < 10.0) \
			and px > -205.0 and px < 105.0
		var on_loop_z := (absf(px + 190.0) < 10.0 or absf(px - 90.0) < 10.0) \
			and pz > -2295.0 and pz < -2065.0
		if on_loop_x or on_loop_z:
			return false
		_zone_y = 1.5
		if ir > 0.72:
			_zone_y = lerpf(1.5, 0.55, clampf((ir - 0.72) / 0.20, 0.0, 1.0))
		_zone_tint = Color(0.68, 1.02, 0.60) # PHASE9 Harbor green
		_zone_dens = 1.0
		return true
	# Port Umbra: grey-green scrub on the island ellipse.
	var udx := (px - 1780.0) / 310.0
	var udz := (pz + 260.0) / 250.0
	if udx * udx + udz * udz < 0.92:
		_zone_y = 0.4
		_zone_tint = Color(0.62, 0.72, 0.60)
		_zone_dens = 0.42
		return true
	# Legacy walk-in interiors sit on lawn pads: never grow inside.
	for ip in _INTERIOR_PADS:
		var pdx := px - ip.x
		var pdz := pz - ip.y
		if pdx * pdx + pdz * pdz < 144.0:
			return false
	# City: suburb/coastal lawn pads + beach grass.
	if px > -1000.0 and px < 1000.0 and pz > -1000.0 and pz < 1000.0:
		if pz < -946.0 or px > 946.0:
			_zone_y = 0.08
			_zone_tint = Color(0.92, 0.88, 0.64) # PROF17 wsC
			_zone_dens = 0.30
			return true # dune grass
		var gx := clampi(int(floor((px + 1000.0) / 100.0)), 0, 19)
		var gz := clampi(int(floor((pz + 1000.0) / 100.0)), 0, 19)
		var cell = _grid.grid[gx][gz]
		if cell.district != GridData.District.SUBURBS_COASTAL:
			return false
		if gz == 0 or gx == 19:
			return false # corniche promenade pavement, not lawn
		var lx := absf(fposmod(px + 1000.0, 100.0) - 50.0)
		var lz := absf(fposmod(pz + 1000.0, 100.0) - 50.0)
		if lx < 8.5 or lx > 46.0 or lz < 8.5 or lz > 46.0:
			return false # roads / pavements between quadrant pads
		_zone_y = 0.14
		_zone_tint = Color(0.88, 0.96, 0.82) # PROF17 wsC
		_zone_dens = 0.8
		return true
	return false

## Synchronous full rebuild into the front buffer (kept for
## harnesses/first build); play uses the chunked back-buffer path.
func _rebuild(focus: Vector3) -> void:
	_begin_rebuild(focus, _tufts, _bushes)
	_rebuild_rows(1000000)
	_finish_rebuild(false)

func _begin_rebuild(focus: Vector3, tufts: MultiMeshInstance3D,
		bushes: MultiMeshInstance3D) -> void:
	_centre = focus
	_rb_focus = focus
	_rb_radius = _radius
	_rb_density = _density
	_rb_tuft_mm = tufts.multimesh
	_rb_bush_mm = bushes.multimesh
	_rb_ti = 0
	_rb_bi = 0
	_rb_span = int(_rb_radius / 2.1)
	_rb_cx = int(floor(focus.x / 2.1))
	_rb_cz = int(floor(focus.z / 2.1))
	_rb_ix = _rb_cx - _rb_span
	_rb_active = true

## Fill up to max_rows hash-grid rows of the back buffer.
## Returns true when the disc is complete.
func _rebuild_rows(max_rows: int) -> bool:
	var step := 2.1
	var rows := 0
	while rows < max_rows and _rb_ix <= _rb_cx + _rb_span:
		var ix := _rb_ix
		_rb_ix += 1
		rows += 1
		for iz in range(_rb_cz - _rb_span, _rb_cz + _rb_span + 1):
			var jx := (_hash01(ix, iz, 1) - 0.5) * step * 1.5
			var jz := (_hash01(ix, iz, 2) - 0.5) * step * 1.5
			var px := float(ix) * step + jx
			var pz := float(iz) * step + jz
			var fdx := px - _rb_focus.x
			var fdz := pz - _rb_focus.z
			if fdx * fdx + fdz * fdz > _rb_radius * _rb_radius:
				continue
			if not _zone(px, pz):
				continue
			var dens := _zone_dens * _rb_density
			var roll := _hash01(ix, iz, 3)
			# Perf WS-B: tint jitter hashes only for cells that
			# actually grow something (most rolls reject).
			if roll >= dens:
				continue
			var tint: Color = _zone_tint
			# Per-tuft tint jitter: no adjacent twins.
			tint = tint.lerp(Color(1.12, 1.10, 0.78), _hash01(ix, iz, 4) * 0.45)
			tint = tint * lerpf(0.82, 1.14, _hash01(ix, iz, 5))
			if roll < dens * 0.10 and _rb_bi < BUSH_MAX: # PHASE9 more bushes
				var bs := lerpf(1.0, 2.1, _hash01(ix, iz, 6)) # PHASE9 readable shrubs
				var basis := Basis(Vector3.UP, _hash01(ix, iz, 7) * TAU) \
					.scaled(Vector3(bs, bs * lerpf(0.8, 1.15, _hash01(ix, iz, 8)), bs))
				_rb_bush_mm.set_instance_transform(_rb_bi,
					Transform3D(basis, Vector3(px, _zone_y, pz)))
				_rb_bush_mm.set_instance_color(_rb_bi, tint * 1.12) # PROF17 wsC
				_rb_bi += 1
			elif roll < dens and _rb_ti < TUFT_MAX:
				var ts := lerpf(0.85, 1.55, _hash01(ix, iz, 6)) # PHASE9 taller tufts
				var basis := Basis(Vector3.UP, _hash01(ix, iz, 7) * TAU) \
					.scaled(Vector3(ts, ts * lerpf(0.75, 1.3, _hash01(ix, iz, 8)), ts))
				_rb_tuft_mm.set_instance_transform(_rb_ti,
					Transform3D(basis, Vector3(px, _zone_y, pz)))
				_rb_tuft_mm.set_instance_color(_rb_ti, tint)
				_rb_ti += 1
	return _rb_ix > _rb_cx + _rb_span

func _finish_rebuild(swap: bool) -> void:
	_rb_active = false
	_rb_tuft_mm.visible_instance_count = _rb_ti
	_rb_bush_mm.visible_instance_count = _rb_bi
	stats["tufts"] = _rb_ti
	stats["bushes"] = _rb_bi
	if swap:
		_tufts.visible = false
		_bushes.visible = false
		_back_tufts.visible = true
		_back_bushes.visible = true
		var old_tufts := _tufts
		var old_bushes := _bushes
		_tufts = _back_tufts
		_bushes = _back_bushes
		_back_tufts = old_tufts
		_back_bushes = old_bushes
