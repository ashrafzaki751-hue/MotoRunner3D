extends Node
## GameAudio — footsteps, street ambience, traffic pass-bys, player engine.
##
## POLISH ROUND 2 redesign (Ashraf's verdict on round 1: footsteps were
## "just banging", car/bike were "noise, not an engine sound"):
##   - footsteps: soft band-passed noise TAPS only — 90 ms, 2 ms attack,
##     fast exponential decay, NO low sine thump/body knock at all, quiet
##     (well under ambience peaks), 4 variants, per-step pitch/level jitter.
##   - player engine: REAL-TIME subtractive synthesis (AudioStreamGenerator)
##     instead of a pitch-shifted noise loop. RPM is modelled from speed
##     through a simple gearbox + throttle load; a saw oscillator at the
##     firing frequency + square/sine sub-octave run through a 2-pole
##     lowpass whose cutoff opens with load. Idle lope (uneven RPM wobble),
##     cruise, full-throttle and off-throttle decel (closed filter, burble)
##     are distinct by parameter. No white-noise hiss bed anywhere.
##   - traffic: softer, lower loop (harmonics + heavily low-passed road
##     noise, tire hiss removed), level/pitch tied to speed, spatial
##     attenuation + Doppler for pass-bys.
##   - ambience: unchanged seamless loop at -32 dB.
##
## Still 100% synthesized in code, 0 asset bytes. Every level is a named
## dB constant below — one-line tweaks after Ashraf's playtest verdict.
## NOTE: sound quality cannot be auditioned on the dev VM (dummy audio
## driver); parameters are reasoned and logged, not heard.

# ------------------------------------------------------------------- levels
const MUTED: bool = false
const MASTER_VOLUME_DB: float = 0.0
const AMBIENCE_DB: float = -32.0
const FOOTSTEP_WALK_DB: float = -27.0   # quiet tap at walk/jog
const FOOTSTEP_SPRINT_DB: float = -21.0 # a bit more present at sprint
const LANDING_DB: float = -20.0         # soft scuff, not a thud
const TRAFFIC_IDLE_DB: float = -30.0    # spatial; distance attenuates more
const TRAFFIC_SPEED_DB: float = -17.0
const CAR_IDLE_DB: float = -25.0
const CAR_CRUISE_DB: float = -20.0
const CAR_FULL_DB: float = -15.0
const BIKE_IDLE_DB: float = -26.0
const BIKE_CRUISE_DB: float = -20.0
const BIKE_FULL_DB: float = -14.0
const DECEL_DUCK_DB: float = -5.0       # off-throttle level drop

# ------------------------------------------------------------------- engine
const CAR_IDLE_RPM: float = 800.0
const CAR_REDLINE_RPM: float = 5500.0
const BIKE_IDLE_RPM: float = 1400.0
const BIKE_REDLINE_RPM: float = 10500.0
# Gear top speeds (m/s); RPM sweeps idle->redline inside each gear band,
# so acceleration audibly shifts up instead of one endless pitch ramp.
const CAR_GEAR_TOPS: Array = [9.0, 15.0, 22.0, 30.0, 42.0] # car top speed 24-38 m/s sits in 4th/5th, not on the limiter
const BIKE_GEAR_TOPS: Array = [10.0, 16.0, 23.0, 32.0, 44.0] # bike top speed ~32 m/s
# Lowpass cutoff (Hz): closed/muffled at idle & decel, opens with load.
const CAR_CUTOFF_IDLE_HZ: float = 300.0
const CAR_CUTOFF_FULL_HZ: float = 2600.0
const BIKE_CUTOFF_IDLE_HZ: float = 500.0
const BIKE_CUTOFF_FULL_HZ: float = 4600.0

const MIX_RATE: int = 22050
const TRAFFIC_POOL_SIZE: int = 5
const TRAFFIC_MAX_DIST: float = 75.0
const TRAFFIC_REASSIGN_SEC: float = 0.3
const STEP_VARIANTS: int = 4

const ST_ON_FOOT: int = 0
const ST_ON_BIKE: int = 1
const ST_ON_CAR: int = 2
const ST_ON_SCOOTER: int = 5

var _hero: Node = null
var _hero_state: Node = null
var _bike: Node = null
var _traffic_mgr: Node = null
var _ready_done: bool = false
var _muted: bool = MUTED
var _synth_task_id: int = -1
var _synth_result: Dictionary = {}

var _ambience_player: AudioStreamPlayer = null
var _step_players: Array = []
var _step_streams: Array = []
var _step_idx: int = 0
var _landing_stream: AudioStreamWAV = null

var _engine_player: AudioStreamPlayer = null
var _engine_playback: AudioStreamGeneratorPlayback = null
var _engine_kind: int = -1 # 0 car, 1 bike/scooter
var _engine_active: bool = false
# Smoothed synthesis state (interpolated per-sample across each chunk,
# so there are no zipper steps when RPM/load change).
var _rpm: float = 0.0
var _load: float = 0.0          # smoothed throttle 0..1
var _throttle_raw: float = 0.0
var _eng_gain: float = 0.0      # linear, smoothed
var _eng_gain_prev: float = 0.0
var _eng_freq_prev: float = 30.0
var _eng_cutoff_prev: float = 300.0
var _osc_phase: float = 0.0     # firing-frequency saw phase 0..1
var _sub_phase: float = 0.0     # sub-octave phase 0..1
var _lp1: float = 0.0           # 2-pole lowpass state
var _lp2: float = 0.0
var _lope_t: float = 0.0
var _engine_time: float = 0.0
# Telemetry for the verification harness / report parameter table.
var dbg_rpm: float = 0.0
var dbg_firing_hz: float = 0.0
var dbg_cutoff_hz: float = 0.0
var dbg_load: float = 0.0
var dbg_engine_db: float = -60.0
var dbg_gear: int = 0
var engine_frames_pushed: int = 0
var engine_fill_ms_max: float = 0.0
var engine_fill_ms_total: float = 0.0
var engine_fill_chunks: int = 0

var _traffic_emitters: Array = []
var _traffic_cars: Array = []
var _traffic_timer: float = 0.0

var _step_distance_acc: float = 0.0
var _was_on_floor: bool = true
var _prev_vy: float = 0.0
var _rng := RandomNumberGenerator.new()

var synth_ms: float = 0.0
var footsteps_played: int = 0
var landings_played: int = 0

func setup(hero: Node, hero_state: Node, bike: Node, traffic_mgr: Node) -> void:
	_hero = hero
	_hero_state = hero_state
	_bike = bike
	_traffic_mgr = traffic_mgr
	_rng.seed = 20261211
	_synth_task_id = WorkerThreadPool.add_task(_synth_all, false, "GameAudioSynth")

func _synth_all() -> void:
	var t0 := Time.get_ticks_usec()
	var result := {}
	result["ambience"] = _synth_ambience()
	var steps: Array = []
	for i in range(STEP_VARIANTS):
		steps.append(_synth_footstep(i))
	result["steps"] = steps
	result["landing"] = _synth_landing()
	result["traffic"] = _synth_traffic_loop()
	result["synth_ms"] = float(Time.get_ticks_usec() - t0) / 1000.0
	_synth_result = result

func startup_ready() -> bool:
	return _ready_done

func finish_startup_now() -> void:
	if _ready_done:
		return
	if _synth_task_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_synth_task_id)
		_synth_task_id = -1
	_apply_synth_result()

func _apply_synth_result() -> void:
	if _ready_done or _synth_result.is_empty():
		return
	var ambience_stream: AudioStreamWAV = _synth_result["ambience"]
	_step_streams = _synth_result["steps"]
	_landing_stream = _synth_result["landing"]
	var traffic_stream: AudioStreamWAV = _synth_result["traffic"]
	synth_ms = float(_synth_result["synth_ms"])
	_synth_result = {}

	_ambience_player = AudioStreamPlayer.new()
	_ambience_player.name = "StreetAmbience"
	_ambience_player.stream = ambience_stream
	_ambience_player.volume_db = AMBIENCE_DB + MASTER_VOLUME_DB
	add_child(_ambience_player)

	for i in range(2):
		var p := AudioStreamPlayer.new()
		p.name = "Footstep%d" % i
		p.volume_db = FOOTSTEP_WALK_DB + MASTER_VOLUME_DB
		add_child(p)
		_step_players.append(p)

	_engine_player = AudioStreamPlayer.new()
	_engine_player.name = "PlayerEngine"
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = float(MIX_RATE)
	gen.buffer_length = 0.4 # absorbs frame hitches; ~0.2 s typical latency
	_engine_player.stream = gen
	_engine_player.volume_db = MASTER_VOLUME_DB
	add_child(_engine_player)

	for i in range(TRAFFIC_POOL_SIZE):
		var e := AudioStreamPlayer3D.new()
		e.name = "TrafficEmitter%d" % i
		e.stream = traffic_stream
		e.unit_size = 5.0
		e.max_distance = TRAFFIC_MAX_DIST
		e.max_db = -10.0
		e.volume_db = -60.0
		e.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		e.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
		add_child(e)
		_traffic_emitters.append(e)
		_traffic_cars.append(null)

	_ready_done = true
	if not _muted:
		_ambience_player.play()
	print("[GameAudio] ready synth_ms=%.1f muted=%s" % [synth_ms, str(_muted)])

func set_muted(m: bool) -> void:
	_muted = m
	if not _ready_done:
		return
	if m:
		_ambience_player.stop()
		_engine_player.stop()
		_engine_playback = null
		_engine_active = false
		for e in _traffic_emitters:
			e.stop()
	elif not _ambience_player.playing:
		_ambience_player.play()

func _process(delta: float) -> void:
	if not _ready_done:
		if _synth_task_id >= 0 and WorkerThreadPool.is_task_completed(_synth_task_id):
			WorkerThreadPool.wait_for_task_completion(_synth_task_id)
			_synth_task_id = -1
			_apply_synth_result()
		return
	if _muted:
		return
	var state: int = int(_hero_state.get("state")) if _hero_state else ST_ON_FOOT
	_update_footsteps(delta, state)
	_update_player_engine(delta, state)
	_update_traffic(delta)

# ---------------------------------------------------------------- footsteps
func _update_footsteps(delta: float, state: int) -> void:
	if state != ST_ON_FOOT or _hero == null:
		_step_distance_acc = 0.0
		_was_on_floor = true
		return
	var vel: Vector3 = _hero.velocity
	var speed := Vector2(vel.x, vel.z).length()
	var on_floor: bool = _hero.is_on_floor()
	if on_floor and not _was_on_floor and _prev_vy < -2.5:
		_play_landing(clampf((-_prev_vy - 2.5) / 6.0, 0.0, 1.0))
		landings_played += 1
		_step_distance_acc = 0.0
	_was_on_floor = on_floor
	_prev_vy = vel.y
	if not on_floor or speed < 0.6:
		return
	# Stride length grows with speed: cadence stays synced to ground speed
	# (~2.2 steps/s at walk/jog, ~2.8/s at sprint).
	var stride := clampf(0.55 + 0.28 * speed, 0.7, 2.6)
	_step_distance_acc += speed * delta
	if _step_distance_acc >= stride:
		_step_distance_acc = fmod(_step_distance_acc, stride)
		# Walk (2.5 m/s) quiet -> sprint (7 m/s) a bit more present.
		var frac := clampf((speed - 2.0) / 5.0, 0.0, 1.0)
		var db := lerpf(FOOTSTEP_WALK_DB, FOOTSTEP_SPRINT_DB, frac) \
				+ _rng.randf_range(-1.5, 1.5)
		_play_step(_rng.randf_range(0.94, 1.07), db)
		footsteps_played += 1

func _play_step(pitch: float, db: float) -> void:
	var p: AudioStreamPlayer = _step_players[_step_idx % 2]
	p.stream = _step_streams[_step_idx % STEP_VARIANTS]
	_step_idx += 1
	p.pitch_scale = pitch
	p.volume_db = db + MASTER_VOLUME_DB
	p.play()

func _play_landing(strength: float) -> void:
	var p: AudioStreamPlayer = _step_players[_step_idx % 2]
	_step_idx += 1
	p.stream = _landing_stream
	p.pitch_scale = _rng.randf_range(0.92, 1.0)
	p.volume_db = LANDING_DB + strength * 4.0 + MASTER_VOLUME_DB
	p.play()

# ------------------------------------------------------------ player engine
func _read_throttle(vehicle: Node) -> float:
	# Vehicles keep throttle as a local; reconstruct it from the same
	# inputs they read (keys + auto/touch members) — no other file touched.
	var t := 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		t += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		t -= 1.0
	if vehicle:
		var auto_t = vehicle.get("auto_throttle")
		if auto_t != null and absf(float(auto_t)) > 0.01:
			t = float(auto_t)
		var touch_t = vehicle.get("touch_throttle")
		if touch_t != null and absf(float(touch_t)) > 0.01:
			t = clampf(t + float(touch_t), -1.0, 1.0)
	return clampf(t, -1.0, 1.0)

func _rpm_for_speed(speed: float, kind: int) -> float:
	var idle := CAR_IDLE_RPM if kind == 0 else BIKE_IDLE_RPM
	var redline := CAR_REDLINE_RPM if kind == 0 else BIKE_REDLINE_RPM
	var tops: Array = CAR_GEAR_TOPS if kind == 0 else BIKE_GEAR_TOPS
	var lo := 0.0
	dbg_gear = tops.size()
	for g in range(tops.size()):
		var hi := float(tops[g])
		if speed <= hi or g == tops.size() - 1:
			dbg_gear = g + 1
			var frac := clampf((speed - lo) / maxf(hi - lo, 0.1), 0.0, 1.0)
			# Bottom of each gear sits above idle (clutch engaged).
			var gear_floor := idle if g == 0 else idle + (redline - idle) * 0.38
			return lerpf(gear_floor, redline * 0.96, frac)
		lo = hi
	return redline * 0.96

func _update_player_engine(delta: float, state: int) -> void:
	var kind := -1
	var speed := 0.0
	var engine_on := true
	var vehicle: Node = null
	if state == ST_ON_CAR and _hero_state:
		var car: Node = _hero_state.get("active_car")
		if is_instance_valid(car):
			kind = 0
			vehicle = car
			speed = absf(float(car.get("current_speed")))
			engine_on = bool(car.get("engine_on"))
	elif state == ST_ON_BIKE and _bike:
		kind = 1
		vehicle = _bike
		speed = absf(float(_bike.get("current_speed")))
	elif state == ST_ON_SCOOTER and _hero_state:
		var scooter: Node = _hero_state.get("scooter")
		if is_instance_valid(scooter):
			kind = 1
			vehicle = scooter
			speed = absf(float(scooter.get("current_speed")))

	if kind == -1 or not engine_on:
		# Fade the synth gain to zero, keep pushing (silence) until quiet,
		# then stop the player so it costs nothing on foot.
		_load = move_toward(_load, 0.0, 3.0 * delta)
		_eng_gain = move_toward(_eng_gain, 0.0, 2.5 * delta)
		dbg_engine_db = -60.0 if _eng_gain <= 0.0001 else linear_to_db(_eng_gain)
		if _engine_player.playing:
			_fill_engine_buffer()
			if _eng_gain <= 0.0001:
				_engine_player.stop()
				_engine_playback = null
				_engine_active = false
				_engine_kind = -1
		return

	if kind != _engine_kind:
		_engine_kind = kind
		_rpm = CAR_IDLE_RPM if kind == 0 else BIKE_IDLE_RPM
		_load = 0.0
		_eng_gain = 0.0
		_eng_gain_prev = 0.0
		_lp1 = 0.0
		_lp2 = 0.0
	if not _engine_player.playing:
		_engine_player.play()
		_engine_playback = _engine_player.get_stream_playback()
	_engine_active = true

	_throttle_raw = _read_throttle(vehicle)
	var throttle_pos := maxf(_throttle_raw, 0.0)
	# Load opens fast on tip-in, closes a little slower on lift-off.
	var load_rate := 6.0 if throttle_pos > _load else 3.5
	_load = move_toward(_load, throttle_pos, load_rate * delta)

	var idle := CAR_IDLE_RPM if kind == 0 else BIKE_IDLE_RPM
	var redline := CAR_REDLINE_RPM if kind == 0 else BIKE_REDLINE_RPM
	var rpm_target := _rpm_for_speed(speed, kind)
	# Revving against the clutch at a standstill / launch flare.
	if speed < 2.0:
		rpm_target = maxf(rpm_target, idle + _load * (redline - idle) * 0.45)
	# Idle lope: uneven low pulse from two incommensurate wobbles,
	# fading out as revs rise.
	_lope_t += delta
	var idle_factor := clampf(1.0 - (_rpm - idle) / (idle * 1.2), 0.0, 1.0)
	var lope := (sin(_lope_t * TAU * 6.3) + 0.6 * sin(_lope_t * TAU * 9.7 + 1.7)) / 1.6
	rpm_target *= 1.0 + lope * 0.035 * idle_factor
	# Rate-limited RPM: rises eagerly, falls a touch slower (no zipper).
	var rpm_rate := 3800.0 if kind == 0 else 9000.0
	if rpm_target < _rpm:
		rpm_rate *= 0.65
	_rpm = move_toward(_rpm, rpm_target, rpm_rate * delta)
	var rpm_frac := clampf((_rpm - idle) / (redline - idle), 0.0, 1.0)

	# Firing frequency: 4-cyl car / twin bike both fire twice per rev.
	var firing_hz := _rpm / 30.0
	# Cutoff opens with load first, revs second; slams shut off-throttle.
	var cut_lo := CAR_CUTOFF_IDLE_HZ if kind == 0 else BIKE_CUTOFF_IDLE_HZ
	var cut_hi := CAR_CUTOFF_FULL_HZ if kind == 0 else BIKE_CUTOFF_FULL_HZ
	var cutoff := lerpf(cut_lo, cut_hi, clampf(_load * 0.75 + rpm_frac * 0.45, 0.0, 1.0))
	var decel := _load < 0.05 and rpm_frac > 0.18 and speed > 3.0
	if decel:
		cutoff *= 0.45

	var idle_db := CAR_IDLE_DB if kind == 0 else BIKE_IDLE_DB
	var cruise_db := CAR_CRUISE_DB if kind == 0 else BIKE_CRUISE_DB
	var full_db := CAR_FULL_DB if kind == 0 else BIKE_FULL_DB
	var target_db := lerpf(idle_db, cruise_db, rpm_frac)
	target_db = lerpf(target_db, full_db, _load * clampf(rpm_frac * 2.0, 0.25, 1.0))
	if decel:
		target_db += DECEL_DUCK_DB
	_eng_gain = move_toward(_eng_gain, db_to_linear(target_db), 1.8 * delta)

	dbg_rpm = _rpm
	dbg_firing_hz = firing_hz
	dbg_cutoff_hz = cutoff
	dbg_load = _load
	dbg_engine_db = target_db
	_engine_time += delta
	_fill_engine_buffer(firing_hz, cutoff, idle_factor, decel)

## Generate one chunk of engine audio. Frequency / cutoff / gain are
## linearly interpolated from the previous chunk's end values to the new
## targets across the chunk — smooth sweeps, no stepping.
func _fill_engine_buffer(firing_hz: float = -1.0, cutoff_hz: float = -1.0,
		idle_factor: float = 0.0, decel: bool = false) -> void:
	if _engine_playback == null:
		return
	var avail := _engine_playback.get_frames_available()
	if avail <= 0:
		return
	var t0 := Time.get_ticks_usec()
	var count := mini(avail, 1024) # bound per-frame synth cost
	var freq_end := _eng_freq_prev if firing_hz < 0.0 else firing_hz
	var cut_end := _eng_cutoff_prev if cutoff_hz < 0.0 else cutoff_hz
	var frames := PackedVector2Array()
	frames.resize(count)
	var bike := _engine_kind == 1
	# Oscillator blend: car deeper/smoother (more sub sine), bike raspier
	# (more raw saw, less sub).
	var saw_amt := 0.85 if bike else 0.62
	var square_amt := 0.18 if bike else 0.22
	var sub_amt := 0.30 if bike else 0.55
	var am_depth := lerpf(0.10, 0.30, idle_factor) # exhaust pulse emphasis
	if decel:
		am_depth = 0.22 # burble
	# Filter coefficient once per chunk (cutoff moves slowly frame to
	# frame); freq/gain ramped per sample via increments. All state in
	# locals — this loop is the only per-sample cost in the system.
	var a := clampf(TAU * cut_end / MIX_RATE, 0.0, 1.0)
	var inv_rate := 1.0 / float(MIX_RATE)
	var freq := _eng_freq_prev
	var freq_step := (freq_end - freq) / float(count)
	var gain := _eng_gain_prev
	var gain_step := (_eng_gain - gain) / float(count)
	var phase := _osc_phase
	var sub_phase := _sub_phase
	var lp1 := _lp1
	var lp2 := _lp2
	var pulse_base := 1.0 - am_depth
	for i in range(count):
		freq += freq_step
		gain += gain_step
		phase += freq * inv_rate
		if phase >= 1.0:
			phase -= 1.0
		sub_phase += freq * 0.5 * inv_rate
		if sub_phase >= 1.0:
			sub_phase -= 1.0
		var saw := 2.0 * phase - 1.0
		var square := 1.0 if sub_phase < 0.5 else -1.0
		var raw := saw * saw_amt + square * square_amt \
				+ sin(TAU * sub_phase) * sub_amt
		# 2-pole one-pole cascade lowpass (12 dB/oct).
		lp1 += a * (raw - lp1)
		lp2 += a * (lp1 - lp2)
		var pulse := pulse_base + am_depth * (1.0 - absf(saw)) # triangle
		var v := lp2 * pulse * gain * 1.6
		v = v / (1.0 + absf(v) * 0.6) # gentle soft-clip, no harsh peaks
		frames[i] = Vector2(v, v)
	_osc_phase = phase
	_sub_phase = sub_phase
	_lp1 = lp1
	_lp2 = lp2
	_eng_freq_prev = freq_end
	_eng_cutoff_prev = cut_end
	_eng_gain_prev = _eng_gain
	if _engine_playback.push_buffer(frames):
		engine_frames_pushed += count
	var fill_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	engine_fill_ms_max = maxf(engine_fill_ms_max, fill_ms)
	engine_fill_ms_total += fill_ms
	engine_fill_chunks += 1

# ------------------------------------------------------------------ traffic
func _focus_pos() -> Vector3:
	if _hero_state:
		var state: int = int(_hero_state.get("state"))
		if state == ST_ON_CAR:
			var car: Node = _hero_state.get("active_car")
			if is_instance_valid(car):
				return (car as Node3D).global_position
		if state == ST_ON_BIKE and _bike:
			return (_bike as Node3D).global_position
	if _hero:
		return (_hero as Node3D).global_position
	return Vector3.ZERO

func _update_traffic(delta: float) -> void:
	_traffic_timer -= delta
	if _traffic_timer <= 0.0:
		_traffic_timer = TRAFFIC_REASSIGN_SEC
		_reassign_traffic()
	for i in range(_traffic_emitters.size()):
		var e: AudioStreamPlayer3D = _traffic_emitters[i]
		var car: Node = _traffic_cars[i]
		if not is_instance_valid(car) or not bool(car.get("is_active")) \
				or bool(car.get("is_player_controlled")):
			if e.playing:
				e.stop()
			_traffic_cars[i] = null
			continue
		e.global_position = (car as Node3D).global_position + Vector3(0.0, 0.6, 0.0)
		var speed := absf(float(car.get("current_speed")))
		var frac := clampf(speed / 14.0, 0.0, 1.0)
		var target_db := lerpf(TRAFFIC_IDLE_DB, TRAFFIC_SPEED_DB, frac) + MASTER_VOLUME_DB
		# Narrow pitch range: a low hum that rises slightly, never a whine.
		var target_pitch := lerpf(0.85, 1.22, clampf(speed / 18.0, 0.0, 1.0))
		var k := clampf(5.0 * delta, 0.0, 1.0)
		e.volume_db = lerpf(e.volume_db, target_db, k) if e.playing else target_db
		e.pitch_scale = lerpf(e.pitch_scale, target_pitch, k)
		if not e.playing:
			e.play()

func _reassign_traffic() -> void:
	var focus := _focus_pos()
	var pool: Array = []
	if _traffic_mgr:
		var p = _traffic_mgr.get("_pool")
		if p is Array:
			pool = p
	var candidates: Array = []
	for car in pool:
		if not is_instance_valid(car):
			continue
		if not bool(car.get("is_active")) or bool(car.get("is_player_controlled")) \
				or bool(car.get("is_parked_empty")):
			continue
		var d2 := focus.distance_squared_to((car as Node3D).global_position)
		if d2 <= TRAFFIC_MAX_DIST * TRAFFIC_MAX_DIST:
			candidates.append([d2, car])
	candidates.sort_custom(func(a, b): return a[0] < b[0])
	for i in range(_traffic_cars.size()):
		_traffic_cars[i] = candidates[i][1] if i < candidates.size() else null

# -------------------------------------------------------------------- debug
func get_debug_state() -> Dictionary:
	var traffic_playing := 0
	var traffic_assigned := 0
	for i in range(_traffic_emitters.size()):
		if _traffic_emitters[i].playing:
			traffic_playing += 1
		if _traffic_cars[i] != null:
			traffic_assigned += 1
	return {
		"synth_ms": synth_ms,
		"ambience_playing": _ambience_player.playing if _ambience_player else false,
		"ambience_db": _ambience_player.volume_db if _ambience_player else 0.0,
		"footsteps_played": footsteps_played,
		"landings_played": landings_played,
		"engine_playing": _engine_player.playing if _engine_player else false,
		"engine_pitch": dbg_firing_hz / 50.0, # legacy key for old harness
		"engine_db": dbg_engine_db,
		"engine_kind": _engine_kind,
		"engine_rpm": dbg_rpm,
		"engine_firing_hz": dbg_firing_hz,
		"engine_cutoff_hz": dbg_cutoff_hz,
		"engine_load": dbg_load,
		"engine_gear": dbg_gear,
		"engine_frames_pushed": engine_frames_pushed,
		"engine_fill_ms_max": engine_fill_ms_max,
		"engine_fill_ms_avg": engine_fill_ms_total / maxf(float(engine_fill_chunks), 1.0),
		"traffic_assigned": traffic_assigned,
		"traffic_playing": traffic_playing,
	}

# ---------------------------------------------------------------- synthesis
func _make_wav(samples: PackedFloat32Array, loop: bool, target_peak: float, peak: float) -> AudioStreamWAV:
	var gain := target_peak / maxf(peak, 0.0001)
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in range(samples.size()):
		data.encode_s16(i * 2, int(clampf(samples[i] * gain, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = data
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = samples.size()
	return wav

func _crossfade_loop(samples: PackedFloat32Array, fade_sec: float) -> void:
	var fade := int(fade_sec * MIX_RATE)
	var n := samples.size()
	for i in range(fade):
		var w := float(i) / float(fade)
		samples[n - fade + i] = lerpf(samples[n - fade + i], samples[i], w)

## Soft shoe tap: band-passed noise only (lowpass ~1.1 kHz minus slow
## lowpass ~220 Hz), 2 ms attack, exponential decay (tau ~20 ms), 90 ms
## total. Deliberately NO low sine thump — that was the round-1 "banging".
func _synth_footstep(variant: int) -> AudioStreamWAV:
	var n := int(0.09 * MIX_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp_hi := 0.0
	var lp_lo := 0.0
	# Variants differ slightly in brightness so steps don't machine-gun.
	var a_hi := 0.30 - 0.03 * float(variant)  # ~1.25 kHz -> ~0.9 kHz
	var a_lo := 0.062                        # ~220 Hz highpass edge
	var tau := 0.020 + 0.002 * float(variant % 2)
	var peak := 0.0
	for i in range(n):
		var t := float(i) / MIX_RATE
		var white := _rng.randf_range(-1.0, 1.0)
		lp_hi += a_hi * (white - lp_hi)
		lp_lo += a_lo * (white - lp_lo)
		var band := lp_hi - lp_lo
		var attack := clampf(t / 0.002, 0.0, 1.0)
		var env := attack * exp(-t / tau)
		out[i] = band * env
		peak = maxf(peak, absf(out[i]))
	return _make_wav(out, false, 0.45, peak)

## Landing: same family, slightly longer/duller scuff — still no thump.
func _synth_landing() -> AudioStreamWAV:
	var n := int(0.13 * MIX_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp_hi := 0.0
	var lp_lo := 0.0
	var peak := 0.0
	for i in range(n):
		var t := float(i) / MIX_RATE
		var white := _rng.randf_range(-1.0, 1.0)
		lp_hi += 0.20 * (white - lp_hi)
		lp_lo += 0.045 * (white - lp_lo)
		var attack := clampf(t / 0.004, 0.0, 1.0)
		out[i] = (lp_hi - lp_lo) * attack * exp(-t / 0.035)
		peak = maxf(peak, absf(out[i]))
	return _make_wav(out, false, 0.5, peak)

func _synth_ambience() -> AudioStreamWAV:
	var dur := 6.0
	var n := int(dur * MIX_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var brown := 0.0
	var peak := 0.0
	var lp_rumble := 0.0
	var lp_air := 0.0
	for i in range(n):
		var t := float(i) / MIX_RATE
		var white := _rng.randf_range(-1.0, 1.0)
		brown = (brown + 0.02 * white) / 1.02
		lp_rumble += 0.04 * (brown * 14.0 - lp_rumble)
		lp_air += 0.22 * (white - lp_air)
		var swell := 0.78 + 0.22 * sin(TAU * 2.0 * t / dur + 1.3) \
				+ 0.10 * sin(TAU * 3.0 * t / dur + 4.0)
		var hum := 0.030 * sin(TAU * 50.0 * t) + 0.014 * sin(TAU * 100.0 * t)
		out[i] = (lp_rumble * 0.9 + lp_air * 0.10) * swell + hum
		peak = maxf(peak, absf(out[i]))
	_crossfade_loop(out, 0.6)
	return _make_wav(out, true, 0.55, peak)

func _harmonic_period(f0: float, amps: Array) -> PackedFloat32Array:
	var period := int(round(float(MIX_RATE) / f0))
	var wave := PackedFloat32Array()
	wave.resize(period)
	for i in range(period):
		var ph := TAU * float(i) / float(period)
		var v := 0.0
		for k in range(amps.size()):
			v += float(amps[k]) * sin(ph * float(k + 1))
		wave[i] = v
	return wave

## Traffic pass-by loop, round 2: lower and softer. 55 Hz harmonic stack
## (4 harmonics, steep rolloff) + heavily low-passed road noise, then the
## whole buffer through a 2-pole ~700 Hz lowpass. Tire hiss removed.
func _synth_traffic_loop() -> AudioStreamWAV:
	var dur := 2.0
	var f0 := 55.0 # 110 whole cycles in 2 s -> seamless harmonics
	var n := int(dur * MIX_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var wave := _harmonic_period(f0, [0.55, 0.30, 0.15, 0.07])
	var period := wave.size()
	var lp_road := 0.0
	var lp1 := 0.0
	var lp2 := 0.0
	var peak := 0.0
	var am_step := TAU * f0 / MIX_RATE
	var am_phase := 0.0
	for i in range(n):
		var white := _rng.randf_range(-1.0, 1.0)
		lp_road += 0.05 * (white - lp_road) # deep road rumble only
		am_phase += am_step
		var engine := wave[i % period] * (0.88 + 0.12 * sin(am_phase))
		var raw := engine * 0.6 + lp_road * 0.9
		var a := TAU * 700.0 / MIX_RATE
		lp1 += a * (raw - lp1)
		lp2 += a * (lp1 - lp2)
		out[i] = lp2
		peak = maxf(peak, absf(out[i]))
	_crossfade_loop(out, 0.4) # 22 whole 55 Hz cycles
	return _make_wav(out, true, 0.60, peak)
