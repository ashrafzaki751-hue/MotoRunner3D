extends Node
## GameAudio — polish item 5: footsteps, street ambience, car sounds.
##
## Everything is SYNTHESIZED in code at startup into small AudioStreamWAV
## buffers (filtered noise + oscillator harmonics, same approach as the
## horn/radio synth in VehicleInteriorAndFX.gd). No external audio assets,
## no import step, ~0.55 MB of RAM buffers total, negligible CPU:
##   - footsteps: distance-accumulator cadence while ON_FOOT (stride length
##     grows with speed, so steps stay synced to actual ground speed),
##     alternating L/R variants with slight pitch/volume variation, plus a
##     soft landing thud after a fall.
##   - street ambience: seamless 6 s loop (brown-noise city rumble + air
##     hiss + faint mains hum, slow integer-cycle swells), very low volume.
##     Complements the coastal surf loop in CityWorldAtmosphereSystem
##     (-26 dB); this sits well below it.
##   - traffic: a fixed pool of 5 spatial AudioStreamPlayer3D emitters
##     re-assigned every 0.3 s to the nearest active traffic cars (never
##     per-car nodes). Volume/pitch follow each car's speed; Godot's
##     distance attenuation + physics-step Doppler give the pass-by feel.
##   - player vehicle: engine loop while ON_CAR / ON_BIKE / ON_SCOOTER,
##     pitch + volume follow speed, silent when the car engine is off.
##
## Mix (before MASTER_VOLUME_DB): ambience -32 dB (lowest), footsteps
## -19..-14 dB (subtle), traffic -26 idle .. -9 dB at speed (spatial),
## player engine -17 idle .. -11 dB at speed.

# Master controls: set MUTED = true to silence this whole system, or trim
# MASTER_VOLUME_DB to rebalance it against horn/radio/atmosphere audio.
const MUTED: bool = false
const MASTER_VOLUME_DB: float = 0.0

const MIX_RATE: int = 22050
const AMBIENCE_DB: float = -32.0
const FOOTSTEP_DB: float = -18.0
const TRAFFIC_POOL_SIZE: int = 5
const TRAFFIC_MAX_DIST: float = 75.0
const TRAFFIC_REASSIGN_SEC: float = 0.3

# HeroStateController.HeroState values (kept numeric to avoid a hard
# dependency on that script's class registration order).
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
# Polish item 1 (slow start): synthesis runs on a worker thread. It is
# pure buffer math (~145 ms on the VM) that used to serialise inside
# CoastalTestRoot._ready; players are built on the main thread when the
# task lands, a few frames later, behind the loading overlay.
var _synth_task_id: int = -1
var _synth_result: Dictionary = {}

var _ambience_player: AudioStreamPlayer = null
var _step_players: Array = [] # 2x AudioStreamPlayer, alternating
var _step_streams: Array = [] # 2 variants
var _step_idx: int = 0
var _engine_player: AudioStreamPlayer = null
var _engine_stream_car: AudioStreamWAV = null
var _engine_stream_bike: AudioStreamWAV = null
var _engine_kind: int = -1 # which stream is loaded: 0 car, 1 bike
var _engine_fading_out: bool = false

var _traffic_emitters: Array = [] # AudioStreamPlayer3D pool
var _traffic_cars: Array = [] # parallel: assigned car or null
var _traffic_timer: float = 0.0

var _step_distance_acc: float = 0.0
var _was_on_floor: bool = true
var _prev_vy: float = 0.0
var _rng := RandomNumberGenerator.new()

# Debug/telemetry (read by test_polish5_ harness; harmless in game).
var synth_ms: float = 0.0
var footsteps_played: int = 0
var landings_played: int = 0

func setup(hero: Node, hero_state: Node, bike: Node, traffic_mgr: Node) -> void:
	_hero = hero
	_hero_state = hero_state
	_bike = bike
	_traffic_mgr = traffic_mgr
	_rng.seed = 20261211 # deterministic buffers, same sound every run
	_synth_task_id = WorkerThreadPool.add_task(_synth_all, false, "GameAudioSynth")

## Worker-thread body: fills _synth_result only (no scene-tree access).
func _synth_all() -> void:
	var t0 := Time.get_ticks_usec()
	var result := {}
	result["ambience"] = _synth_ambience()
	result["steps"] = [_synth_footstep(0), _synth_footstep(1)]
	result["traffic"] = _synth_traffic_loop()
	result["engine_car"] = _synth_engine_loop(50.0, false)
	result["engine_bike"] = _synth_engine_loop(75.0, true)
	result["synth_ms"] = float(Time.get_ticks_usec() - t0) / 1000.0
	_synth_result = result

func startup_ready() -> bool:
	return _ready_done

## Synchronous completion (auto-test harnesses / Start pressed early).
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
	var traffic_stream: AudioStreamWAV = _synth_result["traffic"]
	_engine_stream_car = _synth_result["engine_car"]
	_engine_stream_bike = _synth_result["engine_bike"]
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
		p.volume_db = FOOTSTEP_DB + MASTER_VOLUME_DB
		add_child(p)
		_step_players.append(p)

	_engine_player = AudioStreamPlayer.new()
	_engine_player.name = "PlayerEngine"
	_engine_player.volume_db = -60.0
	add_child(_engine_player)

	for i in range(TRAFFIC_POOL_SIZE):
		var e := AudioStreamPlayer3D.new()
		e.name = "TrafficEmitter%d" % i
		e.stream = traffic_stream
		e.unit_size = 5.0
		e.max_distance = TRAFFIC_MAX_DIST
		e.max_db = -6.0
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
	# Landing thud: was falling, now grounded.
	if on_floor and not _was_on_floor and _prev_vy < -2.5:
		_play_step(0.78, 5.0)
		landings_played += 1
		_step_distance_acc = 0.0
	_was_on_floor = on_floor
	_prev_vy = vel.y
	if not on_floor or speed < 0.6:
		return
	# Stride length grows with speed: ~1.45 m at the 3.2 m/s walk
	# (~2.2 steps/s), ~2.45 m at the 6.8 m/s run (~2.8 steps/s).
	var stride := clampf(0.55 + 0.28 * speed, 0.7, 2.6)
	_step_distance_acc += speed * delta
	if _step_distance_acc >= stride:
		_step_distance_acc = fmod(_step_distance_acc, stride)
		var loudness := clampf((speed - 0.6) / 6.0, 0.0, 1.0)
		_play_step(_rng.randf_range(0.92, 1.08), lerpf(-2.0, 3.0, loudness))
		footsteps_played += 1

func _play_step(pitch: float, db_offset: float) -> void:
	var p: AudioStreamPlayer = _step_players[_step_idx]
	p.stream = _step_streams[_step_idx]
	_step_idx = 1 - _step_idx
	p.pitch_scale = pitch
	p.volume_db = FOOTSTEP_DB + db_offset + MASTER_VOLUME_DB
	p.play()

# ------------------------------------------------------------ player engine
func _update_player_engine(delta: float, state: int) -> void:
	var kind := -1 # 0 car, 1 bike/scooter
	var speed := 0.0
	var engine_on := true
	if state == ST_ON_CAR and _hero_state:
		var car: Node = _hero_state.get("active_car")
		if is_instance_valid(car):
			kind = 0
			speed = absf(float(car.get("current_speed")))
			engine_on = bool(car.get("engine_on"))
	elif state == ST_ON_BIKE and _bike:
		kind = 1
		speed = absf(float(_bike.get("current_speed")))
	elif state == ST_ON_SCOOTER and _hero_state:
		var scooter: Node = _hero_state.get("scooter")
		if is_instance_valid(scooter):
			kind = 1
			speed = absf(float(scooter.get("current_speed")))

	if kind == -1 or not engine_on:
		if _engine_player.playing:
			# Quick fade instead of a hard cut when exiting / engine off.
			_engine_fading_out = true
			_engine_player.volume_db = move_toward(_engine_player.volume_db, -60.0, 90.0 * delta)
			if _engine_player.volume_db <= -59.0:
				_engine_player.stop()
				_engine_fading_out = false
		return

	if kind != _engine_kind:
		_engine_kind = kind
		_engine_player.stream = _engine_stream_car if kind == 0 else _engine_stream_bike
		_engine_player.volume_db = -60.0
	_engine_fading_out = false
	if not _engine_player.playing:
		_engine_player.play()
	# Idle putter -> rising revs. Car: 0.8x idle, ~2.1x at 28 m/s.
	# Bike: 0.9x idle, ~2.4x at 32 m/s (higher, raspier base loop).
	var frac := clampf(speed / (28.0 if kind == 0 else 32.0), 0.0, 1.0)
	var target_pitch := lerpf(0.8, 2.1, frac) if kind == 0 else lerpf(0.9, 2.4, frac)
	var target_db := lerpf(-17.0, -11.0, frac) + MASTER_VOLUME_DB
	var k := clampf(6.0 * delta, 0.0, 1.0)
	_engine_player.pitch_scale = lerpf(_engine_player.pitch_scale, target_pitch, k)
	_engine_player.volume_db = lerpf(_engine_player.volume_db, target_db, k)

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
		# Idle rumble at a light, present road/engine noise at speed.
		var frac := clampf(speed / 14.0, 0.0, 1.0)
		var target_db := lerpf(-26.0, -9.0, frac) + MASTER_VOLUME_DB
		var target_pitch := lerpf(0.75, 1.5, clampf(speed / 18.0, 0.0, 1.0))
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
	var candidates: Array = [] # [dist_sq, car]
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
		"engine_pitch": _engine_player.pitch_scale if _engine_player else 0.0,
		"engine_db": _engine_player.volume_db if _engine_player else 0.0,
		"engine_kind": _engine_kind,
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

## Blend the tail into the head so the loop point is click-free. Fade
## lengths are chosen as whole cycles of the harmonic fundamental.
func _crossfade_loop(samples: PackedFloat32Array, fade_sec: float) -> void:
	var fade := int(fade_sec * MIX_RATE)
	var n := samples.size()
	for i in range(fade):
		var w := float(i) / float(fade)
		samples[n - fade + i] = lerpf(samples[n - fade + i], samples[i], w)

func _synth_footstep(variant: int) -> AudioStreamWAV:
	var n := int(0.16 * MIX_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var lp_a := 0.16 if variant == 0 else 0.13 # right foot slightly duller
	var phase := 0.0
	var peak := 0.0
	var f0 := 95.0 if variant == 0 else 88.0
	for i in range(n):
		var t := float(i) / MIX_RATE
		var white := _rng.randf_range(-1.0, 1.0)
		lp += lp_a * (white - lp)
		var noise_env := exp(-t * 30.0)
		var freq := lerpf(f0, 56.0, clampf(t / 0.16, 0.0, 1.0))
		phase += TAU * freq / MIX_RATE
		var thump := sin(phase) * exp(-t * 20.0)
		var click := white * exp(-t * 220.0) * 0.35 # shoe scuff transient
		out[i] = lp * 1.6 * noise_env + thump * 0.85 + click
		peak = maxf(peak, absf(out[i]))
	return _make_wav(out, false, 0.85, peak)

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
		# Slow swells with whole cycles per loop -> seamless.
		var swell := 0.78 + 0.22 * sin(TAU * 2.0 * t / dur + 1.3) \
				+ 0.10 * sin(TAU * 3.0 * t / dur + 4.0)
		var hum := 0.030 * sin(TAU * 50.0 * t) + 0.014 * sin(TAU * 100.0 * t)
		out[i] = (lp_rumble * 0.9 + lp_air * 0.10) * swell + hum
		peak = maxf(peak, absf(out[i]))
	_crossfade_loop(out, 0.6)
	return _make_wav(out, true, 0.55, peak)

## One period of a harmonic stack, tiled across the loop: the waveform is
## exactly periodic, so this replaces ~8 sin() calls per sample with a
## table lookup (startup synth cost matters — item 1 is slow start).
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

func _synth_traffic_loop() -> AudioStreamWAV:
	var dur := 2.0
	var f0 := 60.0 # 120 whole cycles in 2 s -> seamless harmonics
	var n := int(dur * MIX_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var wave := _harmonic_period(f0, [0.50, 0.34, 0.21, 0.12, 0.07])
	var period := wave.size()
	var lp_road := 0.0
	var lp_hiss_hi := 0.0
	var lp_hiss_lo := 0.0
	var peak := 0.0
	var am_step := TAU * f0 / MIX_RATE
	var am_phase := 0.0
	for i in range(n):
		var white := _rng.randf_range(-1.0, 1.0)
		lp_road += 0.10 * (white - lp_road)
		lp_hiss_hi += 0.55 * (white - lp_hiss_hi)
		lp_hiss_lo += 0.08 * (white - lp_hiss_lo)
		var hiss := lp_hiss_hi - lp_hiss_lo # band-passed tire noise
		am_phase += am_step
		var engine := wave[i % period] * (0.85 + 0.15 * sin(am_phase))
		out[i] = engine * 0.55 + lp_road * 1.1 + hiss * 0.35
		peak = maxf(peak, absf(out[i]))
	_crossfade_loop(out, 0.3) # 18 whole 60 Hz cycles
	return _make_wav(out, true, 0.70, peak)

func _synth_engine_loop(f0: float, rasp: bool) -> AudioStreamWAV:
	var dur := 2.0 # car 50 Hz = 100 cycles, bike 75 Hz = 150 cycles
	var n := int(dur * MIX_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var amps: Array = []
	for k in range(1, 9):
		var amp := 0.55 / pow(float(k), 0.8)
		if rasp and k % 2 == 1:
			amp *= 1.35 # odd-harmonic rasp for the bike
		amps.append(amp)
	var wave := _harmonic_period(f0, amps)
	var period := wave.size()
	var lp_breath := 0.0
	var peak := 0.0
	var am_depth := 0.30 if rasp else 0.20
	var breath_amt := 0.16 if rasp else 0.10
	var am_step := TAU * f0 / MIX_RATE
	var am_phase := 0.0
	for i in range(n):
		var white := _rng.randf_range(-1.0, 1.0)
		lp_breath += 0.30 * (white - lp_breath)
		am_phase += am_step
		var engine := wave[i % period] * ((1.0 - am_depth) + am_depth * sin(am_phase))
		out[i] = engine + lp_breath * breath_amt
		peak = maxf(peak, absf(out[i]))
	_crossfade_loop(out, 0.2) # whole cycles of both 50 and 75 Hz
	return _make_wav(out, true, 0.80, peak)
