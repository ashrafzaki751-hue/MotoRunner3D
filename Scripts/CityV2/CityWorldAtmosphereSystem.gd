class_name CityWorldAtmosphereSystem
extends Node3D

## Task 17.17 Living World System:
## - Real 24h Day/Night cycle (sun arc, sky gradient, ambient light, night tint)
## - Mobile-friendly Weather system (Clear, Coastal Mist, Light Rain GPU particles)
## - Procedural Coastal & Urban Ambient Audio (AudioStreamGenerator, zero external files)

enum WeatherState { CLEAR, COASTAL_MIST, LIGHT_RAIN }

@export var day_duration_seconds: float = 600.0 # 10-minute full 24h cycle (was 240s: night hit every ~2 min)
@export var start_hour: float = 10.5

var time_of_day: float = 10.5 # 0.0 .. 24.0
var weather: int = WeatherState.CLEAR
# P8-B3 Port Umbra local gloom (0 bright day .. 1 fog-bound haunted
# port). Environment blend ONLY while near the second city; the
# permanent-daytime clock above is never touched and glow stays OFF.
var gloom_factor: float = 0.0

func set_gloom_factor(f: float) -> void:
	gloom_factor = clampf(f, 0.0, 1.0)
var _weather_timer: float = 0.0

var _sun: DirectionalLight3D = null
var _world_env: WorldEnvironment = null
var _sky_mat: ProceduralSkyMaterial = null
var _env: Environment = null
var _rain_particles: GPUParticles3D = null
var _audio_player: AudioStreamPlayer = null
var _audio_gen: AudioStreamGenerator = null
var _audio_pb: AudioStreamGeneratorPlayback = null
var _audio_phase: float = 0.0
var _coastal_mix: float = 0.7
var _lp1: float = 0.0
var _lp2: float = 0.0

func setup(p_sun: DirectionalLight3D, p_world_env: WorldEnvironment) -> void:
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
	_setup_rain_particles()
	_setup_procedural_audio()
	_apply_atmosphere(0.0)

func _process(delta: float) -> void:
	time_of_day = fmod(time_of_day + (24.0 / maxf(day_duration_seconds, 30.0)) * delta, 24.0)
	_wrap_to_daytime()
	_weather_timer += delta
	if _weather_timer >= 75.0:
		_weather_timer = 0.0
		weather = (weather + 1) % 3
	_apply_atmosphere(delta)
	_fill_audio_buffer()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_T:
			time_of_day = fmod(time_of_day + 3.0, 24.0)
			_wrap_to_daytime()
			_apply_atmosphere(0.0)
		elif event.keycode == KEY_Y:
			weather = (weather + 1) % 3
			_apply_atmosphere(0.0)

func update_listener_position(pos: Vector3) -> void:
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

func _apply_atmosphere(_delta: float) -> void:
	# Sun elevation: noon (12:00) = +70 deg, 6:00/18:00 = 0 deg, midnight = -50 deg
	var day_frac := (time_of_day - 6.0) / 12.0 # 0 at 6am, 1 at 6pm
	var sun_angle := sin(day_frac * PI)
	var is_day := time_of_day >= 5.5 and time_of_day <= 18.5

	if _sun:
		# Program 6 Phase 1: lower, raking sun (noon pitch ~54deg, was 68)
		# so facades model and shadows read, Gangstar-style rich daylight.
		var pitch := clampf(sun_angle * 54.0, -45.0, 60.0)
		_sun.rotation_degrees = Vector3(-pitch, -48.0 + time_of_day * 5.0, 0.0)
		_sun.shadow_enabled = (sun_angle > -0.02)
		if sun_angle > 0.25:
			_sun.light_color = Color(1.0, 0.97, 0.91) # P7-6 neutral daylight (was warm wash)
			_sun.light_energy = lerpf(0.95, 1.35, sun_angle)
		elif sun_angle > -0.05:
			_sun.light_color = Color(1.0, 0.68, 0.42) # Golden sunset/sunrise
			_sun.light_energy = lerpf(0.25, 0.85, (sun_angle + 0.05) / 0.30)
		else:
			_sun.light_color = Color(0.55, 0.70, 0.96) # Crisp Moonlight
			_sun.light_energy = 0.85 # Lit-night pilot: roads/markings must read at night (was 0.48)
			# Lit-night pilot: the sun-arc math leaves the night light below
			# the horizon (rotation.x > 0), so it can never strike the road
			# plane. Give the moon a fixed above-horizon elevation, same yaw.
			_sun.rotation_degrees = Vector3(-38.0, -32.0 + time_of_day * 4.0, 0.0)

	if _sky_mat:
		if sun_angle > 0.2:
			_sky_mat.sky_top_color = Color(0.10, 0.42, 0.88) # P7-6 reference sky
			_sky_mat.sky_horizon_color = Color(0.74, 0.87, 0.95)
		elif sun_angle > -0.1:
			_sky_mat.sky_top_color = Color(0.16, 0.26, 0.48)
			_sky_mat.sky_horizon_color = Color(0.88, 0.56, 0.42)
		else:
			_sky_mat.sky_top_color = Color(0.07, 0.12, 0.26)
			_sky_mat.sky_horizon_color = Color(0.16, 0.24, 0.40)

	if _env:
		var base_amb := 0.55 if is_day else 0.85 # P7-6 less blue shadow wash
		_env.ambient_light_color = Color(0.80, 0.86, 0.94) if is_day else Color(0.26, 0.36, 0.54)
		_env.ambient_light_energy = 0.50 if is_day else 2.0
		if weather == WeatherState.LIGHT_RAIN:
			_env.ambient_light_sky_contribution = base_amb * 0.78
			_env.fog_density = 0.0028
			_env.fog_light_color = Color(0.56, 0.64, 0.72) if is_day else Color(0.13, 0.19, 0.29)
		elif weather == WeatherState.COASTAL_MIST:
			_env.ambient_light_sky_contribution = base_amb * 0.90
			_env.fog_density = 0.0022
			_env.fog_light_color = Color(0.74, 0.82, 0.88) if is_day else Color(0.15, 0.22, 0.33)
		else:
			_env.ambient_light_sky_contribution = base_amb
			_env.fog_density = 0.0012
			_env.fog_light_color = Color(0.72, 0.84, 0.94) if is_day else Color(0.14, 0.21, 0.34) # P7-6 skyline haze

	# P8-B3: Port Umbra gloom blend over the (permanent) daytime.
	# Dense grey-green fog, dimmed sun, overcast sky/ambient. At
	# gloom 0 every value above is exactly the pre-B3 daytime look,
	# so returning to MotoCity fully restores it.
	if gloom_factor > 0.001:
		var g := gloom_factor
		if _sun:
			_sun.light_energy *= lerpf(1.0, 0.38, g)
			_sun.light_color = _sun.light_color.lerp(
				Color(0.62, 0.68, 0.66), g)
		if _sky_mat:
			_sky_mat.sky_top_color = _sky_mat.sky_top_color.lerp(
				Color(0.16, 0.20, 0.22), g)
			_sky_mat.sky_horizon_color = _sky_mat.sky_horizon_color.lerp(
				Color(0.42, 0.48, 0.47), g)
		if _env:
			_env.fog_density = lerpf(_env.fog_density, 0.0105, g)
			_env.fog_light_color = _env.fog_light_color.lerp(
				Color(0.40, 0.47, 0.45), g)
			_env.ambient_light_color = _env.ambient_light_color.lerp(
				Color(0.42, 0.50, 0.48), g)
			_env.ambient_light_energy = lerpf(
				_env.ambient_light_energy, 0.34, g)
			_env.ambient_light_sky_contribution = lerpf(
				_env.ambient_light_sky_contribution, 0.25, g)

	if _rain_particles:
		_rain_particles.emitting = (weather == WeatherState.LIGHT_RAIN)

	# City Program 2 / Phase A: publish the night factor. Runs inside
	# _apply_atmosphere so it also applies when time is set directly
	# (debug keys, test harnesses) — no new lights, no post-processing.
	var nf := get_night_factor()
	RenderingServer.global_shader_parameter_set("night_factor", nf)
	CityCellBuilder.apply_night_factor(nf)

func _setup_rain_particles() -> void:
	_rain_particles = GPUParticles3D.new()
	_rain_particles.name = "WeatherRain"
	_rain_particles.amount = 220
	_rain_particles.lifetime = 0.55
	_rain_particles.emitting = false
	_rain_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(18.0, 2.5, 18.0)
	pm.direction = Vector3(0.10, -1.0, 0.05)
	pm.spread = 2.5
	pm.initial_velocity_min = 24.0
	pm.initial_velocity_max = 32.0
	_rain_particles.process_material = pm

	var drop := QuadMesh.new()
	drop.size = Vector2(0.018, 1.45)
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.78, 0.88, 0.98, 0.28)
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dmat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	drop.material = dmat
	_rain_particles.draw_pass_1 = drop
	add_child(_rain_particles)

func _setup_procedural_audio() -> void:
	_audio_gen = AudioStreamGenerator.new()
	_audio_gen.mix_rate = 22050.0
	_audio_gen.buffer_length = 0.15
	_audio_player = AudioStreamPlayer.new()
	_audio_player.name = "AmbientWorldAudio"
	_audio_player.stream = _audio_gen
	_audio_player.bus = "Ambient" if AudioServer.get_bus_index("Ambient") >= 0 else "Master"
	_audio_player.volume_db = -26.0
	add_child(_audio_player)
	_audio_player.play()
	_audio_pb = _audio_player.get_stream_playback() as AudioStreamGeneratorPlayback

func _fill_audio_buffer() -> void:
	if _audio_pb == null:
		return
	var frames := _audio_pb.get_frames_available()
	if frames <= 0:
		return
	var cap := mini(frames, 512)
	for i in range(cap):
		_audio_phase += 0.00045
		var surf_env := 0.5 + 0.5 * sin(_audio_phase * 1.4)
		var raw := (randf() * 2.0 - 1.0) * (0.18 * _coastal_mix + 0.05 * (1.0 - _coastal_mix)) * surf_env
		_lp1 = lerpf(_lp1, raw, 0.025)
		_lp2 = lerpf(_lp2, _lp1, 0.045)
		_audio_pb.push_frame(Vector2(_lp2, _lp2))
