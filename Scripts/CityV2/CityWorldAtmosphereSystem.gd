class_name CityWorldAtmosphereSystem
extends Node3D

## Task 17.17 Living World System:
## - Real 24h Day/Night cycle (sun arc, sky gradient, ambient light, night tint)
## - Mobile-friendly Weather system (Clear, Coastal Mist, Light Rain GPU particles)
## - Recorded city ambience loop (Phase 7: synth generator removed,
##   Ashraf recorded-ready-licensed only, no music/synth)

enum WeatherState { CLEAR, COASTAL_MIST, LIGHT_RAIN }

@export var day_duration_seconds: float = 600.0 # 10-minute full 24h cycle (was 240s: night hit every ~2 min)
@export var start_hour: float = 10.5

var time_of_day: float = 10.5 # 0.0 .. 24.0
var weather: int = WeatherState.CLEAR
# P8-B3 Port Umbra local gloom (0 bright day .. 1 fog-bound haunted
# port). Environment blend ONLY while near the second city; the
# permanent-daytime clock above is never touched; glow is High-tier only.
var gloom_factor: float = 0.0

func set_gloom_factor(f: float) -> void:
	gloom_factor = clampf(f, 0.0, 1.0)
var _weather_timer: float = 0.0
# P10 Phase 2A weather feel: states now BLEND over ~6 s (fog/sun/sky/
# rain density/grip) instead of snapping every 75 s, clear spells last
# longest, and weather is published for gameplay: grip_factor (bike +
# AI traffic), rain_blend (ped umbrellas/hurry). Permanent daytime and
# glow gating is untouched -- rain is a grey daytime shower, never night.
var rain_blend: float = 0.0 # 0 dry .. 1 full rain
var mist_blend: float = 0.0
var grip_factor: float = 1.0 # 1 dry, ~0.72 rain, ~0.92 mist
# P11-WS4 wet roads: wetness lags the rain -- soaks to full in
# ~10 s of rain, dries back over ~35 s after it stops (mist leaves
# a slight damp). Drives CityCellBuilder's shared-material registry
# (darken + sheen) and the pooled puddle MultiMesh below.
var wetness: float = 0.0 # 0 dry .. 1 soaked
var _wet_applied: float = -1.0
var _puddle_mm: MultiMeshInstance3D = null
var _puddle_mat: ShaderMaterial = null
var _puddle_spots: Array = [] # {pos:Vector3 local, size:Vector2, rot:float, a:float}
var _puddle_centre := Vector2.INF
var _puddle_t: float = 0.0
var _puddle_grid: CityGridData = null
const PUDDLE_MAX := 110
var routine_phase: String = "Midday"
var _weather_dur: float = 110.0
var _listener_pos: Vector3 = Vector3.ZERO
var _ped_tick: float = 0.0
var _ped_mgr: Node = null
var _umbrellas: Dictionary = {} # ped instance id -> MeshInstance3D
var _umb_mesh: PrimitiveMesh = null
var _umb_mats: Array = []
var weather_events: int = 0
var umbrellas_up: int = 0

var _sun: DirectionalLight3D = null
var _world_env: WorldEnvironment = null
var _sky_mat: ProceduralSkyMaterial = null
var _env: Environment = null
var _rain_particles: GPUParticles3D = null
# Phase 4 WS-B: cloud layer + ground-cover vegetation registration.
var _clouds: MultiMeshInstance3D = null
var _cloud_mat: ShaderMaterial = null
var _vignette: CanvasLayer = null
var _vignette_mat: ShaderMaterial = null
var _cloud_centre := Vector2(1.0e9, 1.0e9)
var _vegetation: Node3D = null
var _audio_player: AudioStreamPlayer = null
var _coastal_mix: float = 0.7

func setup(p_sun: DirectionalLight3D, p_world_env: WorldEnvironment) -> void:
	add_to_group("atmosphere") # P10-2A: grip/weather consumers find us
	_sun = p_sun
	_world_env = p_world_env
	# City Program 2 / Phase A: global shader parameter carrying the
	# night factor to the GLB-tower and streetlight shaders (declared
	# there as `global uniform float night_factor;`).
	if not RenderingServer.global_shader_parameter_get_list().has("night_factor"):
		RenderingServer.global_shader_parameter_add("night_factor", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0)
	time_of_day = start_hour
	if _world_env and _world_env.environment:
		_env = _world_env.environment
		if _env.sky and _env.sky.sky_material is ProceduralSkyMaterial:
			_sky_mat = _env.sky.sky_material as ProceduralSkyMaterial
	_setup_vignette()
	_apply_photographic_grade()
	_setup_clouds()
	_setup_vegetation()
	_setup_rain_particles()
	_setup_puddles()
	_setup_recorded_audio()
	_apply_atmosphere(0.0)


## Phase 4 WS-B: daytime cloud layer — one MultiMesh of camera-facing
## quads with procedural fbm alpha (no texture, 1 draw call). Puffs
## ring the listener at 700-1500 m, drift slowly, and tint with
## rain/mist/gloom in _apply_atmosphere. Permanent daytime only:
## clouds are white-to-grey, never night-lit.
const CLOUD_COUNT := 30
const CLOUD_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.99, 0.97, 0.82);
varying vec2 quad_uv;
varying float seed;
float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1, 0)), f.x),
		mix(hash21(i + vec2(0, 1)), hash21(i + vec2(1, 1)), f.x), f.y);
}
void vertex() {
	quad_uv = UV;
	seed = INSTANCE_CUSTOM.x;
	// Billboard around the instance origin, keeping instance scale.
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	vec3 right = normalize(vec3(VIEW_MATRIX[0][0], VIEW_MATRIX[1][0], VIEW_MATRIX[2][0]));
	vec3 up = normalize(vec3(VIEW_MATRIX[0][1], VIEW_MATRIX[1][1], VIEW_MATRIX[2][1]));
	vec3 wp = origin + right * VERTEX.x * sx + up * VERTEX.y * sy;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(wp, 1.0)).xyz;
}
void fragment() {
	vec2 p = quad_uv * vec2(3.2, 1.7) + seed * 17.0;
	float n = vnoise(p) * 0.55 + vnoise(p * 2.3 + 5.0) * 0.30
		+ vnoise(p * 5.1 + 9.0) * 0.15;
	vec2 d = (quad_uv - 0.5) * vec2(1.55, 2.6);
	float falloff = clamp(1.0 - dot(d, d), 0.0, 1.0);
	float edge = smoothstep(0.0, 0.34, quad_uv.x) * smoothstep(1.0, 0.66, quad_uv.x)
		* smoothstep(0.0, 0.30, quad_uv.y) * smoothstep(1.0, 0.70, quad_uv.y);
	float a = smoothstep(0.54, 0.94, n * 0.66 + falloff * 0.42) * tint.a * edge; # PHASE9 wispy, not cartoon blobs
	if (a < 0.004) discard;
	// Soft grey belly, bright crown.
	vec3 col = tint.rgb * mix(0.92, 1.04, quad_uv.y * 0.7 + n * 0.3); # PHASE9 soft belly
	ALBEDO = col;
	ALPHA = a;
}
"""

func _setup_clouds() -> void:
	if _clouds != null:
		return
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = CLOUD_COUNT
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	for i in range(CLOUD_COUNT):
		var a := TAU * float(i) / float(CLOUD_COUNT) + rng.randf_range(-0.14, 0.14)
		var r := rng.randf_range(900.0, 1700.0) # PHASE9 farther/higher/thinner
		var y := rng.randf_range(390.0, 580.0)
		var w := rng.randf_range(280.0, 560.0)
		var basis := Basis().scaled(Vector3(w, w * rng.randf_range(0.15, 0.25), 1.0))
		mm.set_instance_transform(i, Transform3D(basis,
			Vector3(cos(a) * r, y, sin(a) * r)))
		mm.set_instance_custom_data(i, Color(rng.randf() * 10.0, 0, 0, 0))
	var sh := Shader.new()
	sh.code = CLOUD_SHADER
	_cloud_mat = ShaderMaterial.new()
	_cloud_mat.shader = sh
	_cloud_mat.render_priority = -10
	_clouds = MultiMeshInstance3D.new()
	_clouds.name = "CloudLayer"
	_clouds.multimesh = mm
	_clouds.material_override = _cloud_mat
	_clouds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_clouds.custom_aabb = AABB(Vector3(-2200, -50, -2200), Vector3(4400, 700, 4400))
	add_child(_clouds)

## Ground cover lives in VegetationKit; registering it here keeps the
## cell builders (parallel workstream) untouched.
func _setup_vegetation() -> void:
	if _vegetation != null:
		return
	_vegetation = load("res://Scripts/CityV2/VegetationKit.gd").new()
	_vegetation.name = "VegetationKit"
	add_child(_vegetation)

func _process(delta: float) -> void:
	time_of_day = fmod(time_of_day + (24.0 / maxf(day_duration_seconds, 30.0)) * delta, 24.0)
	_wrap_to_daytime()
	_weather_timer += delta
	if _weather_timer >= _weather_dur:
		_weather_timer = 0.0
		# Weighted cycle: clear is home, mist/rain are events.
		match weather:
			WeatherState.CLEAR:
				weather = WeatherState.LIGHT_RAIN if randf() < 0.55 \
					else WeatherState.COASTAL_MIST
			_:
				weather = WeatherState.CLEAR
		_weather_dur = [randf_range(90.0, 150.0), randf_range(40.0, 60.0),
			randf_range(50.0, 75.0)][weather]
		weather_events += 1
	var k := clampf(delta / 4.5, 0.0, 1.0) # ~5 s blend in/out
	rain_blend = lerpf(rain_blend,
		1.0 if weather == WeatherState.LIGHT_RAIN else 0.0, k)
	mist_blend = lerpf(mist_blend,
		1.0 if weather == WeatherState.COASTAL_MIST else 0.0, k)
	grip_factor = 1.0 - 0.28 * rain_blend - 0.08 * mist_blend
	_update_wetness(delta)
	routine_phase = "Morning rush" if time_of_day < 9.5 else \
		("Midday" if time_of_day < 13.5 else \
		("Afternoon" if time_of_day < 16.0 else "Evening rush"))
	_apply_atmosphere(delta)
	if _clouds:
		# Ring follows the listener (snapped so puffs never swim),
		# with a slow eastward drift.
		var target := Vector2(_listener_pos.x, _listener_pos.z)
		if target.distance_to(_cloud_centre) > 120.0:
			_cloud_centre = target
		_clouds.position = Vector3(_cloud_centre.x + fmod(Time.get_ticks_msec() * 0.0011, 240.0) - 120.0,
			0.0, _cloud_centre.y)
	_ped_tick += delta
	if _ped_tick >= 0.5:
		_ped_tick = 0.0
		_update_ped_weather_routine()
	_update_recorded_audio()

## P10-2A public weather switch (debug key / harness / future phone
## forecast). Blend handles the transition; daytime never changes.
func set_weather(w: int) -> void:
	weather = clampi(w, 0, 2)
	_weather_timer = 0.0
	_weather_dur = [120.0, 50.0, 65.0][weather]
	weather_events += 1

## P11-WS4 wet-road driver. Soak fast, dry slow; publish to the
## shared road-material registry only when it actually moves.
func _update_wetness(delta: float) -> void:
	var target := maxf(rain_blend, mist_blend * 0.18)
	var rate := 0.11 if target > wetness else 0.028 # ~9 s soak, ~36 s dry
	wetness = move_toward(wetness, target, rate * delta)
	if absf(wetness - _wet_applied) > 0.004:
		_wet_applied = wetness
		CityCellBuilder.apply_wetness(wetness)
	_puddle_t += delta
	if _puddle_t >= 0.15:
		_puddle_t = 0.0
		_update_puddles()

## Debug/harness: jump wetness (shots, dry-back checks).
func force_wetness(w: float) -> void:
	wetness = clampf(w, 0.0, 1.0)
	_wet_applied = wetness
	CityCellBuilder.apply_wetness(wetness)
	_update_puddles()

const PUDDLE_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float rain : hint_range(0.0, 1.0) = 0.0;
varying vec2 luv;
varying float inst_a;
void vertex() {
	luv = UV;
	inst_a = COLOR.a;
}
void fragment() {
	vec2 c = luv - vec2(0.5);
	float d = length(c) * 2.0;
	float fall = smoothstep(1.0, 0.45, d);
	// Sky-reflecting core, dark wet rim; faint rain ripples.
	// Strong contrast so puddles read at gameplay distance.
	vec3 col = mix(vec3(0.03, 0.05, 0.08), vec3(0.74, 0.85, 0.97),
		pow(clamp(1.0 - d, 0.0, 1.0), 1.4));
	float ripple = sin(d * 26.0 - TIME * 7.0) * 0.5 + 0.5;
	col += vec3(0.12, 0.14, 0.16) * ripple * rain * fall;
	ALBEDO = col;
	ALPHA = fall * wetness * inst_a * 0.96;
	ROUGHNESS = 0.05;
	SPECULAR = 1.0;
}
"""

func _setup_puddles() -> void:
	_puddle_grid = CityGridData.new()
	var sh := Shader.new()
	sh.code = PUDDLE_SHADER
	_puddle_mat = ShaderMaterial.new()
	_puddle_mat.shader = sh
	_puddle_mat.render_priority = 2
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.orientation = QuadMesh.FACE_Y
	quad.material = _puddle_mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = quad
	mm.instance_count = PUDDLE_MAX
	_puddle_mm = MultiMeshInstance3D.new()
	_puddle_mm.name = "RainPuddles"
	_puddle_mm.multimesh = mm
	_puddle_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_puddle_mm.visibility_range_end = 120.0 # PERF WS-C flat rain discs, subpixel past ~120 m
	_puddle_mm.custom_aabb = AABB(Vector3(-170, -2, -170),
		Vector3(340, 4, 340))
	_puddle_mm.visible = false
	add_child(_puddle_mm)

func _puddle_hash(gx: int, gz: int, seed_i: int) -> float:
	var h := (gx * 73856093) ^ (gz * 19349663) ^ (seed_i * 83492791)
	return float(absi(h) % 10000) / 10000.0

## Re-spot puddles on the real road arms around the listener
## (deterministic per cell/arm, so they do not swim as you move;
## pool recentres after 45 m). City grid only -- bridge/desert/
## Umbra roads still get the wet material, just no pooled discs.
func _respot_puddles() -> void:
	_puddle_centre = Vector2(_listener_pos.x, _listener_pos.z)
	_puddle_mm.global_position = Vector3(_puddle_centre.x, 0.0,
		_puddle_centre.y)
	_puddle_spots.clear()
	if absf(_listener_pos.x) > 990.0 or absf(_listener_pos.z) > 990.0:
		return
	var cell := _puddle_grid.world_to_cell(_listener_pos)
	var cand: Array = []
	for gx in range(maxi(cell.x - 1, 0), mini(cell.x + 2, 20)):
		for gz in range(maxi(cell.y - 1, 0), mini(cell.y + 2, 20)):
			var cd = _puddle_grid.get_cell(gx, gz)
			if cd == null or cd.road_mask == 0 or cd.is_coastal_water:
				continue
			var ctr := _puddle_grid.cell_to_world_center(gx, gz)
			var arms: Array[Vector3] = []
			if cd.road_mask & CityGridData.DIR_N: arms.append(Vector3(0, 0, -1))
			if cd.road_mask & CityGridData.DIR_S: arms.append(Vector3(0, 0, 1))
			if cd.road_mask & CityGridData.DIR_E: arms.append(Vector3(1, 0, 0))
			if cd.road_mask & CityGridData.DIR_W: arms.append(Vector3(-1, 0, 0))
			for ai in range(arms.size()):
				var dir: Vector3 = arms[ai]
				var side := Vector3(-dir.z, 0, dir.x)
				for k in range(5):
					var s0 := ai * 11 + k * 13
					var h1 := _puddle_hash(gx, gz, s0 + 1)
					var h2 := _puddle_hash(gx, gz, s0 + 2)
					var h3 := _puddle_hash(gx, gz, s0 + 3)
					if h3 < 0.18:
						continue # gaps: not every arm floods
					var wp := ctr + dir * (10.0 + h1 * 34.0) \
						+ side * ((h2 - 0.5) * 10.5)
					wp.y = 0.045
					cand.append({"pos": wp - _puddle_mm.global_position,
						"size": Vector2(4.6 + h2 * 4.4, 6.0 + h1 * 5.6),
						"rot": atan2(dir.x, dir.z) + (h3 - 0.5) * 0.5,
						"a": 0.55 + h3 * 0.45,
						"d": wp.distance_squared_to(_listener_pos)})
	cand.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["d"]) < float(b["d"]))
	var cap := PUDDLE_MAX
	var settings := get_tree().get_first_node_in_group("settings") \
		if is_inside_tree() else null
	if settings != null and "current_level" in settings:
		cap = [45, 80, PUDDLE_MAX][clampi(
			int(settings.get("current_level")), 0, 2)]
	for i in range(mini(cand.size(), cap)):
		_puddle_spots.append(cand[i])

func _update_puddles() -> void:
	if _puddle_mm == null:
		return
	if wetness < 0.03:
		_puddle_mm.visible = false
		return
	if Vector2(_listener_pos.x, _listener_pos.z).distance_to(
			_puddle_centre) > 45.0 or _puddle_spots.is_empty():
		_respot_puddles()
	_puddle_mm.visible = not _puddle_spots.is_empty()
	if not _puddle_mm.visible:
		return
	_puddle_mat.set_shader_parameter("wetness",
		smoothstep(0.03, 0.55, wetness))
	_puddle_mat.set_shader_parameter("rain", rain_blend)
	# Puddles grow as it soaks, shrink as it dries.
	var grow := 0.30 + 0.70 * smoothstep(0.05, 0.85, wetness)
	var mm := _puddle_mm.multimesh
	for i in range(PUDDLE_MAX):
		if i < _puddle_spots.size():
			var s: Dictionary = _puddle_spots[i]
			var size: Vector2 = s["size"]
			var basis := Basis(Vector3.UP, float(s["rot"])) \
				.scaled(Vector3(size.x * grow, 1.0, size.y * grow))
			mm.set_instance_transform(i,
				Transform3D(basis, s["pos"]))
			mm.set_instance_color(i, Color(1, 1, 1, float(s["a"])))
		else:
			mm.set_instance_transform(i, Transform3D(
				Basis().scaled(Vector3.ZERO), Vector3(0, -5, 0)))

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_T:
			time_of_day = fmod(time_of_day + 3.0, 24.0)
			_wrap_to_daytime()
			_apply_atmosphere(0.0)
		elif event.keycode == KEY_Y:
			set_weather((weather + 1) % 3)

func update_listener_position(pos: Vector3) -> void:
	_listener_pos = pos
	if _rain_particles:
		_rain_particles.global_position = pos + Vector3(0.0, 14.0, 0.0)
	# Closer to North (z < -850) or East (x > 800) coast = stronger ocean surf, inland = city hum
	var dist_north := maxf(pos.z + 950.0, 0.0)
	var dist_east := maxf(950.0 - pos.x, 0.0)
	var coast_dist := minf(dist_north, dist_east)
	_coastal_mix = clampf(1.0 - (coast_dist / 400.0), 0.15, 0.95)

func get_time_string() -> String:
	var h := int(floor(time_of_day)) % 24
	var m := int(floor((time_of_day - floor(time_of_day)) * 60.0))
	return "%02d:%02d" % [h, m]

func get_weather_name() -> String:
	match weather:
		WeatherState.COASTAL_MIST: return "Mist"
		WeatherState.LIGHT_RAIN: return "Rain"
		_: return "Clear"

func is_night() -> bool:
	# Headlight auto-sync is the ONLY consumer of is_night() (verified by
	# grep 2026-12-08). Dusk threshold lowered 18.5 -> 17.9: the sun hits
	# the horizon at 18:00, so 18:00-18:30 was a dead window where the
	# world was already dark but headlights stayed off (Ashraf's 18:11
	# screenshot). Lights now come on just before sunset.
	return time_of_day < 6.0 or time_of_day >= 17.9

# Permanent daytime (Ashraf's decision, 2026-12-10 — night mode removed
# from the game): the clock runs 07:00 -> 17:00 and wraps back to 07:00,
# so dusk/night never occurs. 17:00 is just before the 17.3 dusk ramp,
# and 07:00 is just after the 5.3-6.3 dawn ramp, so get_night_factor()
# stays 0 at all times. The Phase A night system (night_factor, lit
# windows, LED pools, headlight auto-on) is NOT removed — it simply
# stays dormant, keeping this change small and reversible.
const DAY_START_HOUR := 7.0
const DAY_END_HOUR := 17.0

func _wrap_to_daytime() -> void:
	# Called after every clock advance (natural _process advance, the
	# [T] debug step). Carries the overflow past 17:00 into the morning
	# so a step landing at 19:30 arrives at 09:30, and pulls any
	# externally-set out-of-window value (e.g. an old save's night hour
	# restored by GameFlowUI) back into the morning on the next frame.
	if time_of_day >= DAY_END_HOUR:
		time_of_day = DAY_START_HOUR + (time_of_day - DAY_END_HOUR)
	elif time_of_day < DAY_START_HOUR:
		time_of_day = DAY_START_HOUR

func get_night_factor() -> float:
	# City Program 2 / Phase A: continuous 0..1 night factor driving all
	# lit-night emissives (procedural facades via CityCellBuilder's
	# registry; GLB towers + streetlights via the global shader param).
	# Dusk ramp 17.3 -> 18.4 (the 17.9 headlight threshold sits mid-ramp,
	# so windows/signs fade in alongside the headlights); dawn ramp
	# 5.3 -> 6.3. Zero all day, one all deep night.
	if time_of_day >= 17.3:
		return smoothstep(17.3, 18.4, time_of_day)
	if time_of_day <= 6.3:
		return 1.0 - smoothstep(5.3, 6.3, time_of_day)
	return 0.0

## Phase 6 WS-A professional daytime grade (modern-phone target:
## Android 10+/Vulkan Forward Mobile, High baseline, Medium fallback,
## Low emergency). ACES + saturation 0.96 kept from Program 13;
## contrast eased 1.07 -> 1.04 and hemisphere fill raised so shadow
## sides stop crushing to navy-black. Glow High-tier only, tighter
## levels, threshold above 1.0 so only true emissives bloom.
## Forward Mobile has NO SSR/SSAO/SSIL/SDFGI/volumetric fog (Godot
## renderer docs) -- explicitly disabled here so a scene default can
## never enable a no-op/costly path. ReflectionProbe exists on Mobile
## but rebaking one in this streamed open world would hitch and go
## stale between districts, so reflections come from the sky
## (reflected_light_source + ambient sky contribution + warm ground
## bounce in the procedural sky), stated plainly in the WS-A report.
## Shadow ownership: SettingsSystem owns enabled/distance/atlas/
## scale/MSAA; this system owns cascade mode/splits/blur/opacity/bias
## per tier. Tier is read from the settings group, re-checked on
## every _apply_atmosphere, so auto step-down re-grades immediately.
var _grade_level := -1
var _settings_node: Node = null

func _quality_level() -> int:
	if _settings_node == null or not is_instance_valid(_settings_node):
		_settings_node = get_tree().get_first_node_in_group("settings") \
			if is_inside_tree() else null
	if _settings_node != null and "current_level" in _settings_node:
		return int(_settings_node.get("current_level"))
	return 2 # no settings yet: modern-phone High baseline

const VIGNETTE_SHADER := """
shader_type canvas_item;
uniform float strength : hint_range(0.0, 0.4) = 0.16;
void fragment() {
	vec2 p = UV - vec2(0.5);
	p.x *= 1.15;
	float d = length(p) * 2.0;
	float a = pow(smoothstep(0.70, 1.55, d), 1.5) * strength;
	COLOR = vec4(vec3(0.015, 0.025, 0.045), a);
}
"""

## Subtle corner vignette (Environment has none in Godot 4). One
## full-screen canvas quad, layer 1 (below HUD layers), input-blind.
## High/Medium only; Low sheds the full-screen pass.
func _setup_vignette() -> void:
	if _vignette != null:
		return
	var sh := Shader.new()
	sh.code = VIGNETTE_SHADER
	_vignette_mat = ShaderMaterial.new()
	_vignette_mat.shader = sh
	var rect := ColorRect.new()
	rect.name = "VignetteRect"
	rect.material = _vignette_mat
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette = CanvasLayer.new()
	_vignette.name = "Phase6Vignette"
	_vignette.layer = 1
	_vignette.add_child(rect)
	add_child(_vignette)

func _apply_photographic_grade() -> void:
	var level := _quality_level()
	if level == _grade_level:
		return
	_grade_level = level
	if _vignette:
		_vignette.visible = level >= 1
		if _vignette_mat:
			_vignette_mat.set_shader_parameter("strength",
				0.12 if level >= 2 else 0.09)
	if _env:
		_env.tonemap_mode = Environment.TONE_MAPPER_ACES
		_env.tonemap_exposure = 0.98 # PHASE8 controlled grade (was 0.90 dark + sat crush)
		_env.tonemap_white = 1.0
		_env.adjustment_enabled = true
		_env.adjustment_brightness = 1.00 # PHASE8
		_env.adjustment_contrast = 1.10 # PHASE8 controlled (was 1.20 toy crush)
		_env.adjustment_saturation = 1.22 # PHASE8 saturated but controlled (was 1.48 neon/toy)
		_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
		if _env.sky:
			_env.sky.radiance_size = Sky.RADIANCE_SIZE_256
			_env.sky.process_mode = Sky.PROCESS_MODE_AUTOMATIC
		# Forward Mobile: none of these exist; keep them off explicitly.
		_env.ssr_enabled = false
		_env.ssao_enabled = false
		_env.ssil_enabled = false
		_env.sdfgi_enabled = false
		_env.volumetric_fog_enabled = false
		_env.fog_enabled = true
		_env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
		_env.fog_sky_affect = 0.38 # PHASE9 horizon haze blends sky/sea/land
		_env.fog_light_energy = 1.0
		_env.fog_sun_scatter = 0.2
		# Glow: High only. Never on Medium/Low.
		_env.glow_enabled = level >= 2
		if _env.glow_enabled:
			_env.glow_intensity = 0.28
			_env.glow_strength = 0.75
			_env.glow_bloom = 0.02
			_env.glow_hdr_threshold = 1.08
			_env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
			# Tight levels: scene defaults (6=0.5, 7=0.25) haloed wide.
			var weights := [0.55, 0.45, 0.35, 0.25, 0.16, 0.09, 0.04]
			for i in range(weights.size()):
				_env.set("glow_levels/%d" % (i + 1), weights[i])
	if _sky_mat:
		_sky_mat.sky_curve = 0.055 # PHASE9 wider horizon gradient
		_sky_mat.sky_energy_multiplier = 1.0
		# Hemisphere ground bounce: warm sunlit-concrete bounce below,
		# so undersides/shadow sides pick up warm fill, not grey-blue.
		_sky_mat.ground_bottom_color = Color(0.23, 0.21, 0.19)
		_sky_mat.ground_horizon_color = Color(0.66, 0.60, 0.52)
		_sky_mat.sun_angle_max = 10.0
		_sky_mat.sun_curve = 0.05
	if _sun:
		_sun.light_angular_distance = 0.5
		_sun.directional_shadow_blend_splits = true
		match level:
			2: # High: 4 cascades to 190 m (Settings owns distance/atlas)
				_sun.directional_shadow_mode = \
					DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
				_sun.directional_shadow_split_1 = 0.06
				_sun.directional_shadow_split_2 = 0.20
				_sun.directional_shadow_split_3 = 0.48
				_sun.shadow_blur = 1.0
				_sun.shadow_opacity = 0.78 # PHASE8 softer shadow sides
				_sun.shadow_bias = 0.04
				_sun.shadow_normal_bias = 0.6
			1: # Medium: 2 cascades, softer (smaller atlas hides aliasing)
				_sun.directional_shadow_mode = \
					DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
				_sun.directional_shadow_split_1 = 0.18
				_sun.shadow_blur = 1.2
				_sun.shadow_opacity = 0.76 # PHASE8
				_sun.shadow_bias = 0.05
				_sun.shadow_normal_bias = 0.8
			_: # Low: single orthogonal cascade, still shadowed (flat
				# unshadowed daylight read as cartoon; 70 m/512 in Settings)
				_sun.directional_shadow_mode = \
					DirectionalLight3D.SHADOW_ORTHOGONAL
				_sun.shadow_blur = 1.4
				_sun.shadow_opacity = 0.80
				_sun.shadow_bias = 0.06
				_sun.shadow_normal_bias = 1.0

func _apply_atmosphere(_delta: float) -> void:
	_apply_photographic_grade()
	# Sun elevation: noon (12:00) = +70 deg, 6:00/18:00 = 0 deg, midnight = -50 deg
	var day_frac := (time_of_day - 6.0) / 12.0 # 0 at 6am, 1 at 6pm
	var sun_angle := sin(day_frac * PI)
	var is_day := time_of_day >= 5.5 and time_of_day <= 18.5

	# Phase 6 WS-A: continuous sun/sky across permanent daytime.
	# Golden low sun at 07:00/17:00 -> neutral noon, instead of the
	# old step (noon-white from 07:00, sunset colour never reached
	# inside the 07:00-17:00 window). Night branch stays dormant.
	var low_sun := 1.0 - smoothstep(0.22, 0.78, sun_angle)
	if _sun:
		# Lower, raking sun (noon pitch ~54deg) so facades model and
		# shadows read, Gangstar-style rich daylight.
		var pitch := clampf(sun_angle * 54.0, -45.0, 60.0)
		_sun.rotation_degrees = Vector3(-pitch, -48.0 + time_of_day * 5.0, 0.0)
		if sun_angle > -0.05:
			_sun.light_color = Color(1.0, 0.86, 0.64).lerp( # COLORFIX golden daylight
				Color(1.0, 0.62, 0.34), low_sun * 0.9)
			_sun.light_energy = lerpf(0.78, 1.38, # COLORFIX golden, no burn
				smoothstep(0.05, 0.95, sun_angle))
		else:
			_sun.light_color = Color(0.55, 0.70, 0.96) # Crisp Moonlight (dormant)
			_sun.light_energy = 0.85
			_sun.rotation_degrees = Vector3(-38.0, -32.0 + time_of_day * 4.0, 0.0)
		# SettingsSystem owns shadow_enabled (per tier); only force off
		# below the horizon (never in permanent daytime). The old code
		# rewrote it every frame and fought the Low tier.
		if sun_angle <= -0.02:
			_sun.shadow_enabled = false

	if _sky_mat:
		if is_day:
			_sky_mat.sky_top_color = Color(0.14, 0.37, 0.72).lerp( # PHASE9 gradient, not flat electric blue
				Color(0.32, 0.47, 0.68), low_sun)
			_sky_mat.sky_horizon_color = Color(0.68, 0.82, 0.92).lerp( # PHASE9 pale cyan horizon (reference)
				Color(0.96, 0.83, 0.66), low_sun)
		else:
			_sky_mat.sky_top_color = Color(0.07, 0.12, 0.26)
			_sky_mat.sky_horizon_color = Color(0.16, 0.24, 0.40)

	# P10-2A: weather blends over the daytime base (sun dims + greys,
	# fog thickens, sky washes out) -- a passing shower, still day.
	if _sun and is_day:
		_sun.light_energy *= 1.0 - 0.50 * rain_blend - 0.16 * mist_blend
		_sun.light_color = _sun.light_color.lerp(
			Color(0.72, 0.78, 0.86), rain_blend * 0.75)
	if _sky_mat and is_day:
		_sky_mat.sky_top_color = _sky_mat.sky_top_color.lerp(
			Color(0.30, 0.38, 0.48), rain_blend * 0.95)
		_sky_mat.sky_horizon_color = _sky_mat.sky_horizon_color.lerp(
			Color(0.55, 0.61, 0.68), rain_blend * 0.95)
		_sky_mat.sky_horizon_color = _sky_mat.sky_horizon_color.lerp(
			Color(0.80, 0.86, 0.90), mist_blend * 0.7)
	if _env:
		# Hemisphere fill: sky contribution + energy raised (was
		# 0.42/0.34 -> 0.70/0.68) so shadow sides keep modelling instead of
		# crushing to navy-black; sun stays the modelling key.
		var base_amb := 0.42 if is_day else 0.85 # COLORFIX less wash
		_env.ambient_light_color = Color(0.72, 0.76, 0.84) if is_day else Color(0.26, 0.36, 0.54)
		_env.ambient_light_energy = 0.30 if is_day else 2.0 # COLORFIX
		var fog_c := Color(0.63, 0.77, 0.88).lerp( # PHASE9 fog = horizon colour, aerial depth
			Color(0.88, 0.78, 0.66), low_sun) if is_day else Color(0.14, 0.21, 0.34)
		fog_c = fog_c.lerp(Color(0.74, 0.82, 0.88), mist_blend)
		fog_c = fog_c.lerp(Color(0.52, 0.60, 0.68), rain_blend)
		_env.fog_light_color = fog_c
		# Aerial perspective: clear density eased (0.00062 -> 0.00048)
		# so districts keep colour; landmarks still separate by haze.
		_env.fog_density = lerpf(lerpf(0.00036, 0.0022, mist_blend), # PHASE9 depth haze (was 0.00022 flat)
			0.0050, rain_blend)
		_env.ambient_light_sky_contribution = base_amb * \
			(1.0 - 0.10 * mist_blend - 0.24 * rain_blend)

	# P8-B3: Port Umbra gloom blend over the (permanent) daytime.
	# Dense grey-green fog, dimmed sun, overcast sky/ambient. At
	# gloom 0 every value above is exactly the pre-B3 daytime look,
	# so returning to MotoCity fully restores it.
	if gloom_factor > 0.001:
		var g := gloom_factor
		if _sun:
			_sun.light_energy *= lerpf(1.0, 0.80, g) # PHASE15 Port readable daylight, muted identity kept (was 0.50: facade skin hid in gloom)
			_sun.light_color = _sun.light_color.lerp(
				Color(0.78, 0.84, 0.82), g) # PHASE15
		if _sky_mat:
			_sky_mat.sky_top_color = _sky_mat.sky_top_color.lerp(
				Color(0.34, 0.44, 0.50), g) # PHASE15 overcast-coastal, not night
			_sky_mat.sky_horizon_color = _sky_mat.sky_horizon_color.lerp(
				Color(0.62, 0.68, 0.66), g) # PHASE15
		if _env:
			_env.fog_density = lerpf(_env.fog_density, 0.0030, g) # PHASE15 was 0.0078: buildings vanished at 60m
			_env.fog_light_color = _env.fog_light_color.lerp(
				Color(0.58, 0.64, 0.62), g) # PHASE15
			_env.ambient_light_color = _env.ambient_light_color.lerp(
				Color(0.60, 0.66, 0.64), g) # PHASE15
			_env.ambient_light_energy = lerpf(
				_env.ambient_light_energy, 0.66, g) # PHASE15
			_env.ambient_light_sky_contribution = lerpf(
				_env.ambient_light_sky_contribution, 0.30, g)

	if _cloud_mat:
		var ct := Color(1.0, 0.99, 0.97, 0.30) # PHASE9 translucent cirrus-cumulus
		ct = ct.lerp(Color(0.62, 0.66, 0.72, 0.92), rain_blend)
		ct = ct.lerp(Color(0.90, 0.93, 0.95, 0.55), mist_blend * 0.7)
		ct = ct.lerp(Color(0.62, 0.66, 0.66, 0.80), gloom_factor) # PHASE15
		_cloud_mat.set_shader_parameter("tint", ct)
		if _clouds and _clouds.multimesh:
			var lvl := _quality_level()
			_clouds.multimesh.visible_instance_count = \
				CLOUD_COUNT if lvl >= 2 else (22 if lvl == 1 else 14)
	if _rain_particles:
		# Pooled single system; density follows the blend and the
		# quality tier (Low = sparse drizzle, still readable as rain).
		var q := 1
		var settings := get_tree().get_first_node_in_group("settings") \
			if is_inside_tree() else null
		if settings != null and "current_level" in settings:
			q = int(settings.get("current_level"))
		var qf: float = [0.22, 0.65, 1.0][clampi(q, 0, 2)]
		_rain_particles.amount_ratio = clampf(rain_blend * qf, 0.0, 1.0)
		_rain_particles.emitting = rain_blend > 0.02

	# City Program 2 / Phase A: publish the night factor. Runs inside
	# _apply_atmosphere so it also applies when time is set directly
	# (debug keys, test harnesses) — no new lights, no post-processing.
	var nf := get_night_factor()
	RenderingServer.global_shader_parameter_set("night_factor", nf)
	CityCellBuilder.apply_night_factor(nf)

func _setup_rain_particles() -> void:
	_rain_particles = GPUParticles3D.new()
	_rain_particles.name = "WeatherRain"
	_rain_particles.amount = 1400 # P10-2A: 220 over a 36 m box was invisible
	_rain_particles.lifetime = 0.55
	_rain_particles.emitting = false
	_rain_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# P10-2A: emitter rides 14 m above the camera, so the default
	# visibility AABB was frustum-culled and rain never drew at all.
	_rain_particles.visibility_aabb = AABB(Vector3(-20.0, -20.0, -20.0), Vector3(40.0, 26.0, 40.0))
	_rain_particles.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(14.0, 2.5, 14.0)
	pm.direction = Vector3(0.10, -1.0, 0.05)
	pm.spread = 2.5
	pm.initial_velocity_min = 19.0
	pm.initial_velocity_max = 26.0
	_rain_particles.process_material = pm

	var drop := QuadMesh.new()
	drop.size = Vector2(0.030, 1.55)
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.80, 0.88, 0.98, 0.50)
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dmat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	drop.material = dmat
	_rain_particles.draw_pass_1 = drop
	add_child(_rain_particles)

## P10-2A living routines + rain behaviour, driven from here because
## the ped manager is another workstream's file: we only read its pool
## and nudge public fields. Time-of-day shift inside permanent daytime:
## morning/evening rush hurries (+14%), midday strolls (-6%); rain adds
## a hurry (+30%) and umbrellas on half the nearby peds. Walk-speed
## base is tracked per ped so recycles never accumulate multipliers.
func _update_ped_weather_routine() -> void:
	if _ped_mgr == null or not is_instance_valid(_ped_mgr):
		_ped_mgr = get_parent().get_node_or_null("PedestrianManager") \
			if get_parent() else null
		if _ped_mgr == null:
			return
	if not ("_pool" in _ped_mgr):
		return
	var pool = _ped_mgr.get("_pool")
	if pool == null or not pool.has_method("get_all"):
		return
	var hour_mult := 1.14 if (time_of_day < 9.5 or time_of_day >= 16.0) \
		else (0.94 if time_of_day < 13.5 else 1.04)
	var mult := hour_mult * (1.0 + 0.30 * rain_blend)
	umbrellas_up = 0
	for ped in pool.get_all():
		if not is_instance_valid(ped) or not bool(ped.get("is_active")):
			continue
		var pp: Vector3 = (ped as Node3D).global_position
		if pp.distance_squared_to(_listener_pos) > 4900.0: # 70 m
			continue
		var cur := float(ped.get("walk_speed"))
		if not ped.has_meta("p10_base_speed") or \
				absf(cur - float(ped.get_meta("p10_set_speed", -1.0))) > 0.02:
			# External change = fresh spawn speed = the new base.
			ped.set_meta("p10_base_speed", cur)
		var want := float(ped.get_meta("p10_base_speed")) * mult
		ped.set("walk_speed", want)
		ped.set_meta("p10_set_speed", want)
		# Umbrellas: shared canopy mesh/materials, one node per ped,
		# created lazily, shown only while it actually rains.
		var pid := int(ped.get("ped_id")) if "ped_id" in ped else 0
		var show := rain_blend > 0.35 and pid % 2 == 0
		var umb: MeshInstance3D = _umbrellas.get(ped.get_instance_id())
		if show and (umb == null or not is_instance_valid(umb)):
			umb = _make_umbrella(pid)
			(ped as Node3D).add_child(umb)
			_umbrellas[ped.get_instance_id()] = umb
		if umb != null and is_instance_valid(umb):
			umb.visible = show
			if show:
				umbrellas_up += 1

func _make_umbrella(pid: int) -> MeshInstance3D:
	if _umb_mesh == null:
		# One shared canopy: flattened cone + stick, vertex-colour free,
		# 3 shared materials. Shadow off, culled past 70 m.
		var cone := CylinderMesh.new()
		cone.top_radius = 0.06
		cone.bottom_radius = 0.78
		cone.height = 0.30
		cone.radial_segments = 10
		_umb_mesh = cone
		for c in [Color(0.16, 0.22, 0.42), Color(0.55, 0.16, 0.18),
				Color(0.14, 0.34, 0.30)]:
			var m := StandardMaterial3D.new()
			m.albedo_color = c
			m.roughness = 0.65
			_umb_mats.append(m)
	var mi := MeshInstance3D.new()
	mi.name = "RainUmbrella"
	mi.mesh = _umb_mesh
	mi.material_override = _umb_mats[abs(pid) % _umb_mats.size()]
	mi.position = Vector3(0.18, 2.08, 0.0)
	mi.rotation_degrees = Vector3(6.0, 0.0, -8.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 70.0
	var stick := MeshInstance3D.new()
	var sm := CylinderMesh.new()
	sm.top_radius = 0.014
	sm.bottom_radius = 0.014
	sm.height = 0.95
	sm.radial_segments = 6
	stick.mesh = sm
	stick.material_override = _umb_mats[0]
	stick.position = Vector3(0.0, -0.55, 0.0)
	stick.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.add_child(stick)
	return mi

func _setup_recorded_audio() -> void:
	# Phase 7: recorded BigSoundBank CC0 crossroads ambience (already
	# shipped in Program3), looped. No generated audio anywhere.
	_audio_player = AudioStreamPlayer.new()
	_audio_player.name = "AmbientWorldAudio"
	var path := "res://Assets/Audio/Program3/city_ambience.ogg"
	var stream: AudioStream = null
	var imported := "res://.godot/imported/city_ambience.ogg-%s.oggvorbisstr" % path.md5_text()
	if FileAccess.file_exists(imported):
		stream = load(path) as AudioStream
	if stream == null and FileAccess.file_exists(path):
		stream = AudioStreamOggVorbis.load_from_file(path)
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	_audio_player.stream = stream
	_audio_player.bus = "Ambient" if AudioServer.get_bus_index("Ambient") >= 0 else "Master"
	_audio_player.volume_db = -30.0
	add_child(_audio_player)
	if stream != null:
		_audio_player.play()

func _update_recorded_audio() -> void:
	if _audio_player == null:
		return
	_audio_player.volume_db = lerpf(-34.0, -27.0, _coastal_mix)
