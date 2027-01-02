class_name OceanHorizonV2
extends Node3D

## Lightweight continuous coastal ocean surface, horizon & animated offshore vessels.
## Covers the North (z < -938) and East (x > +912, reaching into the Grand Marina basin)
## using a single fast Mobile-friendly wave/depth ShaderMaterial, plus 5 lightweight
## cruising/bobbing vessels with zero physics overhead.
## Phase 6 WS-B: vessels trail foam wake ribbons + bow spray, and a
## pooled spawn_splash() serves boat/hero water entry (tier-scaled).

var _ocean_mat: ShaderMaterial
var _hull_mat: StandardMaterial3D
var _sail_mat: StandardMaterial3D
var _cabin_mat: StandardMaterial3D

var _vessels: Array[Dictionary] = []
var _time_acc: float = 0.0

func _ready() -> void:
	_init_material()
	_build_ocean_planes()
	_init_vessel_materials()
	_spawn_offshore_vessels()
	_build_splash_pool()
	_vfx_hook_tier()

func _init_material() -> void:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_back, specular_schlick_ggx;

uniform vec3 deep_color : source_color = vec3(0.02, 0.13, 0.24); // PHASE9 reference turquoise depth
uniform vec3 mid_color : source_color = vec3(0.04, 0.26, 0.38);
uniform vec3 shallow_color : source_color = vec3(0.10, 0.46, 0.50); // PHASE9 sunlit shallows
uniform vec3 sky_reflect_color : source_color = vec3(0.56, 0.71, 0.83); // PHASE9 matches new horizon
uniform vec3 foam_color : source_color = vec3(0.93, 0.97, 1.0);
uniform float rain_chop : hint_range(0.0, 1.0) = 0.0;

varying vec3 world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float wave = sin(world_pos.x * 0.085 + world_pos.z * 0.042 + TIME * 1.15) * 0.085
			   + cos(world_pos.z * 0.095 - world_pos.x * 0.035 + TIME * 0.95) * 0.065;
	VERTEX.y += wave;
}

void fragment() {
	// Phase 4 WS-B: two-scale detail, sun glitter, island shore foam,
	// horizon blend. Still one shader, no textures, Mobile-cheap.
	vec2 uv1 = vec2(world_pos.x * 0.11 + world_pos.z * 0.07, -world_pos.x * 0.06 + world_pos.z * 0.12);
	float w1 = vnoise(uv1 + vec2(TIME * 0.18, TIME * 0.11));
	float w2 = sin(world_pos.x * 0.19 - world_pos.z * 0.14 + TIME * 0.9) * 0.5 + 0.5;
	vec2 uv2 = vec2(world_pos.x * 0.55 - world_pos.z * 0.38, world_pos.x * 0.34 + world_pos.z * 0.61);
	float w3 = vnoise(uv2 + vec2(-TIME * 0.42, TIME * 0.30));
	float w_mix = w1 * 0.62 + w2 * 0.13 + w3 * 0.25;

	float cam_dist = length(CAMERA_POSITION_WORLD - world_pos);
	float detail_fade = 1.0 - smoothstep(90.0, 520.0, cam_dist);
	float fine_fade = 1.0 - smoothstep(25.0, 160.0, cam_dist);

	// Shore distance: city north/east coast + Harbor Island ellipse
	// + Port Umbra ellipse, so every shoreline gets breaking foam.
	float dist_north = max(-920.0 - world_pos.z, 0.0);
	float dist_east = max(world_pos.x - 915.0, 0.0);
	float shore_dist = max(dist_north, dist_east);
	vec2 isl = vec2((world_pos.x + 50.0) / 300.0, (world_pos.z + 2180.0) / 230.0);
	float isl_r = length(isl);
	if (isl_r < 1.35) {
		shore_dist = min(shore_dist, max((isl_r - 1.0) * 265.0, 0.0));
	}
	vec2 umb = vec2((world_pos.x - 1780.0) / 310.0, (world_pos.z + 260.0) / 250.0);
	float umb_r = length(umb);
	if (umb_r < 1.35) {
		shore_dist = min(shore_dist, max((umb_r - 1.0) * 280.0, 0.0));
	}
	float t_shallow = clamp(shore_dist / 55.0, 0.0, 1.0);
	float t_deep = clamp((shore_dist - 40.0) / 280.0, 0.0, 1.0);

	vec3 water_col = mix(shallow_color, mid_color, t_shallow);
	water_col = mix(water_col, deep_color, t_deep);
	// Large slow tonal patches so the open sea is not one flat colour.
	water_col *= 0.92 + 0.16 * vnoise(world_pos.xz * 0.004 + vec2(TIME * 0.008, 0.0));

	// Two-scale perturbed normal: swell + fine chop for glitter.
	float nx = (w1 - 0.5) * 0.20 * detail_fade + (w3 - 0.5) * 0.16 * fine_fade;
	float nz = (w2 - 0.5) * 0.10 * detail_fade + (w1 - w3) * 0.14 * fine_fade;
	vec3 nrm = normalize(vec3(nx, 1.0, nz));

	vec3 view_dir = normalize(CAMERA_POSITION_WORLD - world_pos);
	float fresnel = pow(1.0 - clamp(dot(nrm, view_dir), 0.0, 1.0), 3.6);
	// Fresnel capped lower than before: the sea read washed-white.
	water_col = mix(water_col, sky_reflect_color, clamp(fresnel * 0.44, 0.0, 0.46));

	// Sun glitter path: sparkle where the reflected view meets the
	// sun azimuth (daytime sun from the south-west quadrant).
	vec3 sun_dir = normalize(vec3(-0.45, 0.72, 0.53));
	vec3 half_dir = normalize(view_dir + sun_dir);
	float glitter = pow(clamp(dot(nrm, half_dir), 0.0, 1.0), 240.0);
	glitter *= smoothstep(0.55, 0.92, w3) * (0.35 + 0.65 * detail_fade);
	water_col += vec3(1.0, 0.96, 0.86) * glitter * 0.85 * (1.0 - rain_chop * 0.7);

	// Shallow caustic shimmer near shore.
	float caustic = pow(w3, 3.0) * (1.0 - t_shallow) * fine_fade;
	water_col += vec3(0.35, 0.55, 0.52) * caustic * 0.35;

	// Animated shoreline breaking surf: two foam bands + lace edge.
	float shore_band = 1.0 - smoothstep(0.0, 7.5, shore_dist);
	float surf_wave = sin(shore_dist * 0.75 - TIME * 2.2 + w1 * 3.2) * 0.5 + 0.5;
	float surf_wave2 = sin(shore_dist * 1.7 - TIME * 3.1 + w3 * 4.0) * 0.5 + 0.5;
	float foam_mask = smoothstep(0.48, 0.78, w_mix * 0.60 + surf_wave * 0.48) * shore_band;
	foam_mask += smoothstep(0.72, 0.95, surf_wave2) * (1.0 - smoothstep(0.0, 16.0, shore_dist)) * 0.5;
	foam_mask *= 0.35 + 0.65 * detail_fade;
	water_col = mix(water_col, foam_color, clamp(foam_mask * 0.52, 0.0, 0.62));

	// Horizon blend into sky haze (no hard plane edge at distance).
	float horizon = smoothstep(650.0, 1900.0, cam_dist);
	water_col = mix(water_col, sky_reflect_color * 1.12, horizon * 0.38);

	ALBEDO = water_col;
	ROUGHNESS = mix(0.07, 0.22, w_mix * detail_fade) + rain_chop * 0.14;
	METALLIC = 0.10;
	SPECULAR = 0.72;
	NORMAL = nrm;
}
"""
	_ocean_mat = ShaderMaterial.new()
	_ocean_mat.shader = sh

func set_atmosphere_state(is_night: bool, is_rain: bool) -> void:
	if _ocean_mat == null:
		return
	if is_night:
		_ocean_mat.set_shader_parameter("sky_reflect_color", Color(0.10, 0.18, 0.30))
		_ocean_mat.set_shader_parameter("deep_color", Color(0.01, 0.05, 0.12))
	elif is_rain:
		_ocean_mat.set_shader_parameter("sky_reflect_color", Color(0.38, 0.46, 0.54))
		_ocean_mat.set_shader_parameter("deep_color", Color(0.015, 0.10, 0.20))
	else:
		_ocean_mat.set_shader_parameter("sky_reflect_color", Color(0.56, 0.71, 0.83))
		_ocean_mat.set_shader_parameter("deep_color", Color(0.02, 0.13, 0.24))
	_ocean_mat.set_shader_parameter("rain_chop", 1.0 if is_rain else 0.0)

## P8-B3: Port Umbra gloom darkens the sea toward slate green.
## Called by SeaLifeModule with the same factor as the atmosphere.
var _gloom := 0.0
func set_gloom(f: float) -> void:
	if _ocean_mat == null or absf(f - _gloom) < 0.02:
		return
	_gloom = clampf(f, 0.0, 1.0)
	_ocean_mat.set_shader_parameter("sky_reflect_color",
		Color(0.56, 0.71, 0.83).lerp(Color(0.30, 0.38, 0.38), _gloom))
	_ocean_mat.set_shader_parameter("deep_color",
		Color(0.02, 0.13, 0.24).lerp(Color(0.012, 0.07, 0.09), _gloom))
	_ocean_mat.set_shader_parameter("shallow_color",
		Color(0.10, 0.46, 0.50).lerp(Color(0.05, 0.24, 0.26), _gloom))

func _build_ocean_planes() -> void:
	# North ocean expanse (from z = -938m northwards to z = -2938m, x = -1800 to +2800)
	var north_mesh := PlaneMesh.new()
	north_mesh.size = Vector2(4600.0, 2000.0)
	north_mesh.subdivide_width = 56
	north_mesh.subdivide_depth = 28

	var north_mi := MeshInstance3D.new()
	north_mi.name = "OceanNorthHorizon"
	north_mi.mesh = north_mesh
	north_mi.material_override = _ocean_mat
	north_mi.position = Vector3(500.0, -0.42, -1938.0)
	north_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(north_mi)

	# East ocean expanse (from x = +912m eastwards to x = +2938m, z = -938 to +1800)
	# Extends to +912m so the Grand Marina basin (x = +914..+990) has continuous water under all piers
	var east_mesh := PlaneMesh.new()
	east_mesh.size = Vector2(2026.0, 2738.0)
	east_mesh.subdivide_width = 28
	east_mesh.subdivide_depth = 56

	var east_mi := MeshInstance3D.new()
	east_mi.name = "OceanEastHorizon"
	east_mi.mesh = east_mesh
	east_mi.material_override = _ocean_mat
	east_mi.position = Vector3(1925.0, -0.42, 431.0)
	east_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(east_mi)

func _init_vessel_materials() -> void:
	_hull_mat = StandardMaterial3D.new()
	_hull_mat.albedo_color = Color(0.95, 0.96, 0.98)
	_hull_mat.metallic = 0.20
	_hull_mat.roughness = 0.28

	_sail_mat = StandardMaterial3D.new()
	_sail_mat.albedo_color = Color(0.98, 0.95, 0.88)
	_sail_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_sail_mat.roughness = 0.72

	_cabin_mat = StandardMaterial3D.new()
	_cabin_mat.albedo_color = Color(0.10, 0.22, 0.34)
	_cabin_mat.metallic = 0.65
	_cabin_mat.roughness = 0.16

func _build_cruising_yacht_mesh(is_sailboat: bool, scale_len: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Simple clean tapered hull
	var l := scale_len
	var w := scale_len * 0.28
	var h := scale_len * 0.14
	_add_box(st, Vector3(0.0, h * 0.3, 0.0), Vector3(w, h, l * 0.72))
	_add_box(st, Vector3(0.0, h * 0.35, -l * 0.45), Vector3(w * 0.55, h * 0.9, l * 0.24))
	# Upper cabin
	_add_box(st, Vector3(0.0, h * 1.15, l * 0.05), Vector3(w * 0.70, h * 0.85, l * 0.40))

	if is_sailboat:
		# Mast
		_add_box(st, Vector3(0.0, h * 3.8, -l * 0.04), Vector3(0.18, h * 5.2, 0.18))
		# Main triangular sail
		var p0 := Vector3(0.0, h * 1.5, -l * 0.04)
		var p1 := Vector3(0.0, h * 6.2, -l * 0.04)
		var p2 := Vector3(0.0, h * 1.7, l * 0.38)
		st.set_normal(Vector3(1, 0, 0))
		st.add_vertex(p0); st.add_vertex(p1); st.add_vertex(p2)

	st.generate_normals()
	return st.commit()

func _add_box(st: SurfaceTool, center: Vector3, size: Vector3) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var faces := [
		[Vector3(0,0,1),  Vector3(-hx,-hy, hz), Vector3( hx,-hy, hz), Vector3( hx, hy, hz), Vector3(-hx, hy, hz)],
		[Vector3(0,0,-1), Vector3( hx,-hy,-hz), Vector3(-hx,-hy,-hz), Vector3(-hx, hy,-hz), Vector3( hx, hy,-hz)],
		[Vector3(1,0,0),  Vector3( hx,-hy, hz), Vector3( hx,-hy,-hz), Vector3( hx, hy,-hz), Vector3( hx, hy, hz)],
		[Vector3(-1,0,0), Vector3(-hx,-hy,-hz), Vector3(-hx,-hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, hy,-hz)],
		[Vector3(0,1,0),  Vector3(-hx, hy, hz), Vector3( hx, hy, hz), Vector3( hx, hy,-hz), Vector3(-hx, hy,-hz)]
	]
	for f in faces:
		st.set_normal(f[0])
		st.add_vertex(center + f[1]); st.add_vertex(center + f[3]); st.add_vertex(center + f[2])
		st.add_vertex(center + f[1]); st.add_vertex(center + f[4]); st.add_vertex(center + f[3])

func _spawn_offshore_vessels() -> void:
	var yacht_mesh := _build_cruising_yacht_mesh(false, 16.0)
	var sail_mesh := _build_cruising_yacht_mesh(true, 13.0)
	var ferry_mesh := _build_cruising_yacht_mesh(false, 26.0)

	var specs := [
		# East marina offshore lanes (moving N-S along Z)
		{"mesh": yacht_mesh, "pos": Vector3(1055.0, -0.36, -450.0), "vel": Vector3(0.0, 0.0, 5.5), "min_v": -850.0, "max_v": 750.0, "axis": "z", "yaw": 180.0, "phase": 0.0},
		{"mesh": sail_mesh,  "pos": Vector3(1110.0, -0.36, 200.0),  "vel": Vector3(0.0, 0.0, -4.2), "min_v": -850.0, "max_v": 750.0, "axis": "z", "yaw": 0.0,   "phase": 1.7},
		{"mesh": ferry_mesh, "pos": Vector3(1035.0, -0.32, -100.0), "vel": Vector3(0.0, 0.0, 3.8), "min_v": -850.0, "max_v": 750.0, "axis": "z", "yaw": 180.0, "phase": 3.1},
		# North coast offshore lanes (moving E-W along X)
		{"mesh": sail_mesh,  "pos": Vector3(-200.0, -0.36, -1060.0), "vel": Vector3(4.5, 0.0, 0.0), "min_v": -850.0, "max_v": 900.0, "axis": "x", "yaw": -90.0, "phase": 0.9},
		{"mesh": yacht_mesh, "pos": Vector3(450.0,  -0.36, -1120.0), "vel": Vector3(-5.0, 0.0, 0.0), "min_v": -850.0, "max_v": 900.0, "axis": "x", "yaw": 90.0,  "phase": 2.4}
	]

	for i in range(specs.size()):
		var s: Dictionary = specs[i]
		var mi := MeshInstance3D.new()
		mi.name = "OffshoreVessel_%d" % i
		mi.mesh = s["mesh"]
		mi.material_override = _hull_mat
		mi.position = s["pos"]
		mi.rotation_degrees.y = s["yaw"]
		mi.visibility_range_end = 700.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		var wake := _build_wake(mi, mi.mesh.get_aabb().size.z)
		_vessels.append({
			"node": mi,
			"base_y": s["pos"].y,
			"vel": s["vel"],
			"min_v": s["min_v"],
			"max_v": s["max_v"],
			"axis": s["axis"],
			"yaw": s["yaw"],
			"phase": s["phase"],
			"wake": wake,
			"wake_off": mi.mesh.get_aabb().size.z * 0.42 				+ mi.mesh.get_aabb().size.z * 3.4 * 0.5
		})

func _process(delta: float) -> void:
	if not _vfx_hooked:
		_vfx_hook_tier()
	_update_splashes(delta)
	if _vessels.is_empty():
		return
	_time_acc += delta
	for v in _vessels:
		var mi: MeshInstance3D = v["node"]
		var vel: Vector3 = v["vel"]
		var pos := mi.position + vel * delta
		if v["axis"] == "z":
			if pos.z > v["max_v"]:
				pos.z = v["min_v"]
			elif pos.z < v["min_v"]:
				pos.z = v["max_v"]
		else:
			if pos.x > v["max_v"]:
				pos.x = v["min_v"]
			elif pos.x < v["min_v"]:
				pos.x = v["max_v"]
		var ph: float = v["phase"]
		pos.y = float(v["base_y"]) + sin(_time_acc * 1.4 + ph) * 0.06
		mi.position = pos
		mi.rotation_degrees.z = sin(_time_acc * 1.1 + ph) * 1.8
		mi.rotation_degrees.x = cos(_time_acc * 0.9 + ph) * 1.2
		# Pin the flat wake ribbon to the sea astern (yaw only).
		var wake := v.get("wake") as MeshInstance3D
		if wake != null and is_instance_valid(wake):
			var yaw := deg_to_rad(float(v["yaw"]))
			var back := Vector3(sin(yaw), 0.0, cos(yaw))
			wake.global_position = Vector3(pos.x, -0.36, pos.z) 				+ back * float(v["wake_off"])
			wake.global_rotation = Vector3(0.0, yaw, 0.0)

# ============================================================ Phase 6 WS-B VFX
## Vessel wakes + bow spray + pooled water splash. Previously the
## offshore vessels moved with no wake at all. Each vessel now
## trails a foam wake ribbon (one shader draw, alpha/noise fade,
## V-widening astern) and a small bow-spray particle emitter
## (tier-scaled amount_ratio, visibility-ranged). spawn_splash()
## is the pooled splash API for boat/hero water entry: droplet
## burst + expanding foam ring, fixed pool, no per-call allocation.

var _vfx_tier: int = 2
var _vfx_ratio: float = 1.0
var _vfx_emitters: Array = []
var _vfx_hooked: bool = false
var _splash_pool: Array = []
var _splash_idx: int = 0
var _wake_mat: ShaderMaterial = null
static var _soft_tex: ImageTexture = null
static var _splat_tex: ImageTexture = null

static func _gen_texture(splat: bool) -> ImageTexture:
	var s := 96
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261219
	var blobs: Array = []
	for i in range(10):
		blobs.append(Vector3(rng.randf_range(0.28, 0.72),
			rng.randf_range(0.28, 0.72), rng.randf_range(0.14, 0.30)))
	for y in range(s):
		for x in range(s):
			var u := float(x) / float(s - 1) - 0.5
			var v := float(y) / float(s - 1) - 0.5
			var d := Vector2(u, v).length() * 2.0
			var ang := atan2(v, u)
			var a := 0.0
			if splat:
				var edge := 0.66 + 0.18 * sin(ang * 3.0 + 0.9) \
					+ 0.12 * sin(ang * 8.0) + 0.07 * sin(ang * 15.0 + 2.0)
				a = clampf((edge - d) * 4.0, 0.0, 1.0)
				for b in blobs:
					var bv := b as Vector3
					var bd := Vector2(u + 0.5 - bv.x, v + 0.5 - bv.y).length()
					a = maxf(a, clampf(1.0 - bd / (bv.z * 0.4), 0.0, 1.0) * 0.85)
			else:
				a = clampf(1.0 - d, 0.0, 1.0)
				a = a * a * (3.0 - 2.0 * a)
				var n := 0.0
				for b in blobs:
					var bv := b as Vector3
					n = maxf(n, clampf(1.0 - Vector2(u + 0.5 - bv.x,
						v + 0.5 - bv.y).length() / bv.z, 0.0, 1.0))
				a *= 0.45 + 0.55 * n
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(a, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)

static func _soft_texture() -> ImageTexture:
	if _soft_tex == null: _soft_tex = _gen_texture(false)
	return _soft_tex

static func _splat_texture() -> ImageTexture:
	if _splat_tex == null: _splat_tex = _gen_texture(true)
	return _splat_tex

func _ramp(points: Array) -> GradientTexture1D:
	var g := Gradient.new()
	var offs := PackedFloat32Array()
	var cols := PackedColorArray()
	for pt in points:
		offs.append(float(pt[0])); cols.append(pt[1] as Color)
	g.offsets = offs
	g.colors = cols
	var t := GradientTexture1D.new()
	t.gradient = g
	t.width = 64
	return t

func _scale_curve(points: Array) -> CurveTexture:
	var c := Curve.new()
	for pt in points:
		c.add_point(Vector2(float(pt[0]), float(pt[1])))
	var t := CurveTexture.new()
	t.curve = c
	t.width = 64
	return t

func _spray_emitter(amount: int, lifetime: float, vel_min: float,
		vel_max: float, spread: float, size: float) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = spread
	pm.initial_velocity_min = vel_min
	pm.initial_velocity_max = vel_max
	pm.gravity = Vector3(0, -6.5, 0)
	pm.damping_min = 0.8
	pm.damping_max = 1.6
	pm.scale_min = 0.6
	pm.scale_max = 1.35
	pm.color_ramp = _ramp(
		[[0.0, Color(0.95, 0.98, 1.0, 0.85)],
		 [0.55, Color(0.90, 0.95, 1.0, 0.50)],
		 [1.0, Color(0.92, 0.96, 1.0, 0.0)]])
	pm.scale_curve = _scale_curve([[0.0, 0.5], [0.6, 1.2], [1.0, 1.8]])
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -60.0
	pm.angular_velocity_max = 60.0
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.25
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var qm := StandardMaterial3D.new()
	qm.albedo_texture = _soft_texture()
	qm.vertex_color_use_as_albedo = true # particle ramp colour
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	qm.cull_mode = BaseMaterial3D.CULL_DISABLED
	qm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	quad.material = qm
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = lifetime
	p.emitting = false
	p.local_coords = false
	p.process_material = pm
	p.draw_pass_1 = quad
	p.visibility_aabb = AABB(Vector3(-10, -4, -10), Vector3(20, 12, 20))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.amount_ratio = _vfx_ratio
	_vfx_emitters.append(p)
	return p

func _vfx_hook_tier() -> void:
	if not is_inside_tree():
		return
	var settings := get_tree().get_first_node_in_group("settings")
	if settings == null:
		return # settings not up yet; retried from the process loop
	_vfx_hooked = true
	if "current_level" in settings:
		_apply_vfx_tier(int(settings.get("current_level")))
	if settings.has_signal("quality_changed") \
			and not settings.quality_changed.is_connected(_apply_vfx_tier):
		settings.quality_changed.connect(_apply_vfx_tier)

func _apply_vfx_tier(level: int) -> void:
	_vfx_tier = clampi(level, 0, 2)
	_vfx_ratio = [0.32, 0.58, 1.0][_vfx_tier]
	for p in _vfx_emitters:
		# FIX WS-A guard: amount_ratio exists only on GPUParticles3D.
		if is_instance_valid(p) and p is GPUParticles3D:
			(p as GPUParticles3D).amount_ratio = _vfx_ratio

func vfx_debug() -> Dictionary:
	var max_particles := 0
	for p in _vfx_emitters:
		if is_instance_valid(p) and p is GPUParticles3D:
			max_particles += int(round(float((p as GPUParticles3D).amount) \
				* (p as GPUParticles3D).amount_ratio))
	return {"tier": _vfx_tier, "ratio": _vfx_ratio,
		"emitters": _vfx_emitters.size(),
		"max_live_particles": max_particles,
		"vessels": _vessels.size(), "splash_pool": _splash_pool.size()}

## Wake ribbon: flat V astern (+Z local, bow is -Z), foam noise
## scrolling toward the stern, alpha fading with distance astern
## and at the V edges. One shared shader/material for all vessels.
func _build_wake(vessel: MeshInstance3D, length_m: float) -> MeshInstance3D:
	if _wake_mat == null:
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;
uniform vec4 foam_color : source_color = vec4(0.93, 0.97, 1.0, 1.0);
varying vec2 wuv;
float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}
void vertex() { wuv = UV; }
void fragment() {
	// UV.y: 0 at stern, 1 at wake tail. V widens astern, so the
	// foam band is |x| near the widening edge + churned centre.
	float tail = 1.0 - wuv.y;
	float edge = 0.16 + wuv.y * 0.34;
	float band = smoothstep(0.16, 0.0, abs(abs(wuv.x - 0.5) - edge));
	float churn = smoothstep(edge, 0.0, abs(wuv.x - 0.5)) * 0.55;
	float n = vnoise(vec2(wuv.x * 14.0, wuv.y * 46.0 - TIME * 1.6));
	float n2 = vnoise(vec2(wuv.x * 34.0 + 7.0, wuv.y * 90.0 - TIME * 2.6));
	float foam = (band * 0.9 + churn) * smoothstep(0.32, 0.75, n * 0.65 + n2 * 0.45);
	float alpha = foam * tail * tail * 0.85;
	ALBEDO = foam_color.rgb;
	ALPHA = alpha;
}
"""
		_wake_mat = ShaderMaterial.new()
		_wake_mat.shader = sh
		_wake_mat.render_priority = 1
	var wake_len := length_m * 3.4
	var quad := QuadMesh.new()
	quad.size = Vector2(length_m * 1.15, wake_len)
	quad.orientation = PlaneMesh.FACE_Y
	var mi := MeshInstance3D.new()
	mi.name = "Wake"
	mi.mesh = quad
	mi.material_override = _wake_mat
	# Quad FACE_Y: local +Z is UV.y=1 side after orientation; place
	# the ribbon astern with its head at the stern. Verified in
	# staged captures (flip here if the fade runs bow-ward).
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 650.0
	# Top-level + flat: _process pins it to the sea surface astern.
	# As a vessel child its tail would swing with pitch/roll.
	mi.top_level = true
	vessel.add_child(mi)
	mi.global_position = vessel.global_position \
		+ vessel.global_transform.basis.z * (length_m * 0.42 + wake_len * 0.5) \
		+ Vector3(0, 0.02, 0)
	mi.global_rotation.y = vessel.global_rotation.y
	# Bow spray: white water thrown up at the stem.
	var spray := _spray_emitter(22, 0.95, 1.1, 2.4, 42.0, 0.55)
	spray.name = "BowSpray"
	spray.position = Vector3(0, 0.15, -length_m * 0.46)
	spray.rotation_degrees.x = -28.0 # tilt axis toward bow/up
	spray.visibility_range_end = 450.0
	vessel.add_child(spray)
	spray.emitting = true
	return mi

func _build_splash_pool() -> void:
	for i in range(4):
		var burst := _spray_emitter(64, 1.05, 2.2, 5.2, 46.0, 0.34)
		burst.name = "SplashBurst"
		burst.one_shot = true
		burst.explosiveness = 0.92
		burst.top_level = true
		add_child(burst)
		var ring_mat := StandardMaterial3D.new()
		ring_mat.albedo_texture = _splat_texture()
		ring_mat.albedo_color = Color(0.93, 0.97, 1.0, 0.55)
		ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		ring_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		ring_mat.render_priority = 1
		var ring := MeshInstance3D.new()
		ring.name = "SplashRing"
		var rq := QuadMesh.new()
		rq.size = Vector2(2.2, 2.2)
		rq.orientation = PlaneMesh.FACE_Y
		ring.mesh = rq
		ring.material_override = ring_mat
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.visible = false
		ring.top_level = true
		add_child(ring)
		_splash_pool.append({"burst": burst, "ring": ring,
			"mat": ring_mat, "t": 99.0, "strength": 1.0})

## Pooled water splash (boat/hero entry, hull slap): droplet burst
## + expanding foam ring at the water surface. strength ~0.5..2.
func spawn_splash(pos: Vector3, strength: float = 1.0) -> void:
	if _splash_pool.is_empty():
		return
	var slot: Dictionary = _splash_pool[_splash_idx % _splash_pool.size()]
	_splash_idx += 1
	var burst := slot["burst"] as GPUParticles3D
	burst.global_position = Vector3(pos.x, maxf(pos.y, -0.35), pos.z)
	burst.amount_ratio = _vfx_ratio * clampf(strength, 0.3, 1.0)
	burst.restart()
	burst.emitting = true
	var ring := slot["ring"] as MeshInstance3D
	ring.global_position = Vector3(pos.x, -0.34, pos.z)
	ring.scale = Vector3.ONE * 0.5
	ring.visible = true
	(slot["mat"] as StandardMaterial3D).albedo_color.a = 0.55
	slot["t"] = 0.0
	slot["strength"] = clampf(strength, 0.3, 2.0)

func _update_splashes(delta: float) -> void:
	for slot in _splash_pool:
		var t := float(slot["t"])
		if t > 1.4:
			continue
		t += delta
		slot["t"] = t
		var ring := slot["ring"] as MeshInstance3D
		var k := clampf(t / 1.3, 0.0, 1.0)
		var s := lerpf(0.5, 2.6 * float(slot["strength"]), sqrt(k))
		ring.scale = Vector3(s, 1.0, s)
		(slot["mat"] as StandardMaterial3D).albedo_color.a = 0.55 * (1.0 - k)
		if k >= 1.0:
			ring.visible = false
