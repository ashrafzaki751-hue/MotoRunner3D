extends Node
## GameAudio — RECORDED sound (Program 3 Phase A1), replacing synthesis.
##
## Ashraf authorized downloading natural FREE recorded sounds after the
## synth rounds ("footsteps still banging; car and motorcycle identical
## and very annoying"). Every shipped file is CC0 / public domain,
## verified on its source page; full table in
## ~/workspace/v1_pilot/program3/audio.md. Sources in short:
##   - BigSoundBank (Joseph Sardin, CC0): Peugeot 107 car idle + driving,
##     Ducati Granturismo motorcycle idle (clearly different engine),
##     crossroads city ambience, car pass-by, punches, car horn,
##     pistol cocking / hammer click.
##   - Kenney (CC0 packs): footsteps (concrete/grass/wood/carpet),
##     landing/impacts/crash layers, UI, mission stingers.
##   - Wikimedia Commons Whelen.ogg (CC0): police wail siren loop.
##   - OpenGameArt (CC0): clip reload; Free Firearm Sound Library
##     gunshots (pistol/SMG/rifle/shotgun).
## Loops were cut from steady segments and crossfade-looped with ffmpeg/
## numpy, loudness-normalized (loops RMS -18 dBFS, ambience -22, one-shot
## peaks <= -1.4 dBFS). Files: res://Assets/Audio/Program3/*.ogg (~1.2 MB).
##
## Residency: only ambience + concrete footsteps load at boot. Engine,
## traffic, siren and all Phase-B one-shots load lazily on first use and
## are cached; Ogg Vorbis streams decode on the fly, nothing is decoded
## to a big PCM buffer at startup. Phase 7: ALL synth generation removed
## (Ashraf: recorded ready licensed sounds only, no music, no synth);
## a missing recorded file is silence + warning, never a substitute.
## NOTE: sound quality cannot be auditioned on the dev VM (dummy audio
## driver); levels/pitches below are named constants for one-line tweaks
## after Ashraf's playtest verdict.

# ------------------------------------------------------------------- levels
const MUTED: bool = false
const MASTER_VOLUME_DB: float = 0.0
const AMBIENCE_DB: float = -16.0       # (disabled, see AMBIENCE_ENABLED)
# Program 4 Phase E: Ashraf said the street bed sounded like annoying
# wind and asked for a talking radio instead. The bed no longer plays
# (traffic emitters/pass-bys/engines/footsteps stay); RadioSystem
# (Scripts/Gameplay/RadioSystem.gd) is instantiated below.
const AMBIENCE_ENABLED: bool = false
const RadioSystemScript = preload("res://Scripts/Gameplay/RadioSystem.gd")
const FOOTSTEP_WALK_DB: float = -26.0  # soft recorded shoe tap
const FOOTSTEP_SPRINT_DB: float = -20.0
const LANDING_DB: float = -18.0
const TRAFFIC_IDLE_DB: float = -28.0   # spatial; distance attenuates more
const TRAFFIC_SPEED_DB: float = -16.0
const CAR_IDLE_DB: float = -14.0
const CAR_FULL_DB: float = -7.0
const CAR_DRIVE_DB: float = -11.0      # driving/road layer at speed
const BIKE_IDLE_DB: float = -15.0
const BIKE_FULL_DB: float = -7.0
const DECEL_DUCK_DB: float = -4.0
const PUNCH_DB: float = -10.0
# Clean-pro Phase 1 fight SFX (2026-12-28): recorded CC0 files in
# Assets/Audio/Fight/ (BigSoundBank / Kenney Impact Sounds /
# OpenGameArt qubodup; per-file table in CREDITS.md). No synth, no
# music. Levels are starting points for Ashraf's ear verdict.
const WHOOSH_DB: float = -17.0        # swing layer under the impact
const DODGE_DB: float = -15.0
const KICK_DB: float = -8.0
const BLOCK_DB: float = -12.0
const BODY_FALL_DB: float = -9.0
const GRUNT_DB: float = -15.0         # pain grunt, probability-gated
const GRUNT_CHANCE_HEAVY: float = 0.4
const GRUNT_CHANCE_FALL: float = 0.5
const GUNSHOT_DB: float = -6.0         # loud but not clipping the mix
const SIREN_DB: float = -14.0 # PHASE11 siren under engine/voice          # spatial, unit_size below
const HORN_DB: float = -12.0 # PHASE11
const CRASH_DB: float = -8.0
const STINGER_DB: float = -12.0
const UI_DB: float = -16.0
const PASSBY_DB: float = -12.0
# Slice F: recorded tire skid (BigSoundBank CC0, Assets/Audio/SliceF/,
# credits in CREDITS.md). Loop RMS -18 dBFS; gain follows drift/hard
# brake intensity, pitch rises slightly with speed. No synth.
const SKID_DB: float = -16.0 # PHASE11 skid mean -18dBFS was loud
const BRAKE_SCREECH_DB: float = -14.0 # PHASE11
const PED_REACT_DB: float = -11.0 # PHASE11 reaction audible
const PED_REACT_COOLDOWN: float = 1.4

# ------------------------------------------------- radio/engine mix balance
# Program 5 Item 1 (Ashraf: radio clashed with the engine; balance
# them). RadioSystem owns the sidechain curves/levels; GameAudio
# feeds it engine effort + siren activity and ducks the engine
# slightly under the programme. Effort 0..1 blends RPM fraction,
# throttle load and speed: idle ~0, light cruise ~0.6, full
# throttle at speed ~1. Bike/scooter get a bias (open air: the
# engine/wind should win sooner than inside a car).
const MIX_EFFORT_RPM_W: float = 0.35
const MIX_EFFORT_LOAD_W: float = 0.45
const MIX_EFFORT_SPEED_W: float = 0.20
const MIX_EFFORT_SPEED_REF: float = 32.0 # m/s at full speed weight
const MIX_BIKE_EFFORT_BIAS: float = 0.12
const MIX_SCOOTER_EFFORT_BIAS: float = 0.06
# Engine duck under radio talk/music: depth comes from RadioSystem
# (ENGINE_UNDER_*_DB), slewed here slowly both ways so programme
# changes never make the engine pump.
const ENG_PROGRAM_DUCK_SLEW_DB_S: float = 1.2
# Event-duck depths passed to radio.duck() (gunfire uses the radio's
# EVENT_DUCK_DB default).
const CRASH_RADIO_DUCK_DB: float = -10.0
const HORN_RADIO_DUCK_DB: float = -6.0

# ------------------------------------------------------------------- engine
const CAR_IDLE_RPM: float = 800.0
const CAR_REDLINE_RPM: float = 5500.0
const BIKE_IDLE_RPM: float = 1400.0
const BIKE_REDLINE_RPM: float = 10500.0
const CAR_GEAR_TOPS: Array = [9.0, 15.0, 22.0, 30.0, 42.0]
const BIKE_GEAR_TOPS: Array = [10.0, 16.0, 23.0, 32.0, 44.0]
# Recorded idle loops pitch-track RPM. Distinct ranges: the car loop is a
# 1.0 L petrol four (deep, pitch capped lower); the bike loop is a Ducati
# twin (raspier, pitches much higher). Scooter caps lower than the bike.
const CAR_PITCH_IDLE: float = 0.92
const CAR_PITCH_FULL: float = 2.35
const BIKE_PITCH_IDLE: float = 0.95
const BIKE_PITCH_FULL: float = 2.90
const SCOOTER_PITCH_FULL: float = 2.20

const AUDIO_DIR: String = "res://Assets/Audio/Program3/"
const FIGHT_DIR: String = "res://Assets/Audio/Fight/"
const PHASE7_DIR: String = "res://Assets/Audio/Phase7/"
const SLICEF_DIR: String = "res://Assets/Audio/SliceF/"
const SLICEF_FILES: Array = ["tire_skid_loop", "tire_screech_brake"]
const PHASE7_FILES: Array = ["objective_confirm", "checkpoint_bong", "cash_coins", "cash_coins2"]
## Fight one-shots, addressed as "fight/<name>" through _stream().
const FIGHT_FILES: Array = ["swing_whoosh_0", "swing_whoosh_1",
	"swing_whoosh_2", "dodge_whoosh_0", "dodge_whoosh_1",
	"punch_flesh_0", "punch_flesh_1", "punch_flesh_2",
	"punch_flesh_heavy", "kick_impact_0", "kick_impact_1",
	"block_0", "block_1", "body_fall_0", "body_fall_1",
	"grunt_pain_0", "grunt_pain_1", "grunt_pain_2"]
const TRAFFIC_POOL_SIZE: int = 5
const TRAFFIC_MAX_DIST: float = 75.0
const TRAFFIC_REASSIGN_SEC: float = 0.3
const POOL_2D_SIZE: int = 8
const POOL_3D_SIZE: int = 12
const SIREN_POOL_SIZE: int = 4
const STEP_SURFACES: Dictionary = {
	"concrete": 5, "grass": 3, "wood": 3, "carpet": 2,
}
## P10-2C every recorded SFX shipped in Assets/Audio/Program3.
## audit_streams() loads each once (verification / settings check);
## never called at boot, so spawn residency is unchanged.
const ALL_FILES: Array = ["bike_engine_idle", "car_drive_loop", "car_engine_idle", "car_passby", "city_ambience", "crash", "empty_click", "gun_pistol", "gun_rifle", "gun_shotgun", "gun_smg", "horn", "horn_long", "impact_metal", "impact_soft", "landing", "punch_0", "punch_1", "punch_2", "punch_3", "punch_heavy", "reload_clip", "reload_pistol", "siren_wail", "step_carpet_0", "step_carpet_1", "step_concrete_0", "step_concrete_1", "step_concrete_2", "step_concrete_3", "step_concrete_4", "step_grass_0", "step_grass_1", "step_grass_2", "step_wood_0", "step_wood_1", "step_wood_2", "stinger_fail", "stinger_success", "ui_click", "ui_confirm", "ui_error"]
const LOOP_FILES: Array = [
	"car_engine_idle", "car_drive_loop", "bike_engine_idle",
	"city_ambience", "siren_wail", "slicef/tire_skid_loop",
]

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
var _cache: Dictionary = {}        # name -> AudioStream (lazy)
var _missing: Dictionary = {}      # name -> true (avoid retry spam)
var _surface: String = "concrete"

var _ambience_player: AudioStreamPlayer = null
var radio: Node = null # RadioSystem (Phase E), public for harnesses/UI
var _step_players: Array = []
var _step_idx: int = 0
var _pool_2d: Array = []
var _pool_2d_idx: int = 0
var _pool_3d: Array = []
var _pool_3d_idx: int = 0
var _sirens: Array = []            # {player, follow:Node3D or null, active}

var _engine_player: AudioStreamPlayer = null       # recorded idle loop
var _engine_layer: AudioStreamPlayer = null        # drive/rasp layer
var _engine_kind: int = -1 # 0 car, 1 bike/scooter
var _engine_active: bool = false
var _rpm: float = 0.0
var _load: float = 0.0
var _eng_gain: float = 0.0 # linear smoothed, for fade-out telemetry
var _mix_effort: float = 0.0 # engine effort 0..1 fed to the radio
var _mix_in_vehicle: bool = false
var _eng_program_duck_db: float = 0.0 # smoothed engine-under-radio duck
var dbg_rpm: float = 0.0
var dbg_firing_hz: float = 0.0
var dbg_cutoff_hz: float = 0.0
var dbg_load: float = 0.0
var dbg_engine_db: float = -60.0
var dbg_gear: int = 0
var dbg_engine_pitch: float = 0.0
var engine_frames_pushed: int = 0 # legacy keys (synth era), kept for harness
var engine_fill_ms_max: float = 0.0
var engine_fill_ms_total: float = 0.0
var engine_fill_chunks: int = 0

var _skid_player: AudioStreamPlayer = null
var _skid_gain: float = 0.0 # linear smoothed
var _skid_prev_speed: float = 0.0
var _skid_brake_cd: float = 0.0
var dbg_skid_db: float = -60.0
var _ped_react_cd: float = 0.0
var _traffic_emitters: Array = []
var _traffic_cars: Array = []
var _traffic_timer: float = 0.0
var _traffic_stream_ready: bool = false

var _step_distance_acc: float = 0.0
var _was_on_floor: bool = true
var _prev_vy: float = 0.0
var _rng := RandomNumberGenerator.new()

var synth_ms: float = 0.0 # legacy key; now boot-load time of recorded bed
var footsteps_played: int = 0
var landings_played: int = 0
var api_calls: Dictionary = {} # Phase-B API usage counters (verification)

# -------------------------------------------------------------------- setup
func setup(hero: Node, hero_state: Node, bike: Node, traffic_mgr: Node) -> void:
	_hero = hero
	_hero_state = hero_state
	if radio:
		radio.setup(hero_state)
	_bike = bike
	_traffic_mgr = traffic_mgr
	_rng.seed = 20261211

func startup_ready() -> bool:
	return _ready_done

func finish_startup_now() -> void:
	if _ready_done:
		return
	var t0 := Time.get_ticks_usec()
	_install_master_limiter()
	_build_players()
	# Boot residency: concrete steps only; ambience bed disabled
	# (Phase E) and radio clips load lazily, one at a time.
	for i in range(STEP_SURFACES["concrete"]):
		_stream("step_concrete_%d" % i)
	radio = RadioSystemScript.new()
	radio.name = "RadioSystem"
	add_child(radio)
	radio.setup(_hero_state)
	synth_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	_ready_done = true
	if AMBIENCE_ENABLED and not _muted:
		_ambience_player.play()
	# P12 WS4: NO auto-start. Music stations are removed and the
	# optional City Sounds station stays OFF unless the player
	# explicitly enabled it (persisted choice restored by
	# RadioSystem itself). Boot/spawn/driving = SFX only.
	print("[GameAudio] ready recorded boot_ms=%.1f muted=%s cached=%d music=OFF sounds_station=%d" % [
		synth_ms, str(_muted), _cache.size(),
		int(radio.get_debug_state().get("station", -1))])

## Slice F mix safety: one limiter on Master so stacked recorded
## layers (engine+skid+crash+siren+horn) cannot clip the output.
## Ceiling -1 dBFS; threshold -4 dB so normal levels pass untouched.
func _install_master_limiter() -> void:
	var bus := AudioServer.get_bus_index("Master")
	if bus < 0:
		return
	for i in range(AudioServer.get_bus_effect_count(bus)):
		if AudioServer.get_bus_effect(bus, i) is AudioEffectLimiter:
			return
	var lim := AudioEffectLimiter.new()
	lim.ceiling_db = -1.0
	lim.threshold_db = -4.0
	AudioServer.add_bus_effect(bus, lim)
	print("[GameAudio] master limiter ceiling=-1dB threshold=-4dB")

func _build_players() -> void:
	_ambience_player = AudioStreamPlayer.new()
	_ambience_player.name = "StreetAmbience"
	_ambience_player.volume_db = AMBIENCE_DB + MASTER_VOLUME_DB
	add_child(_ambience_player)
	for i in range(2):
		var p := AudioStreamPlayer.new()
		p.name = "Footstep%d" % i
		add_child(p)
		_step_players.append(p)
	_engine_player = AudioStreamPlayer.new()
	_engine_player.name = "PlayerEngine"
	add_child(_engine_player)
	_engine_layer = AudioStreamPlayer.new()
	_engine_layer.name = "PlayerEngineLayer"
	add_child(_engine_layer)
	_skid_player = AudioStreamPlayer.new()
	_skid_player.name = "TireSkid"
	_skid_player.volume_db = -60.0
	add_child(_skid_player)
	for i in range(POOL_2D_SIZE):
		var p := AudioStreamPlayer.new()
		p.name = "OneShot2D_%d" % i
		add_child(p)
		_pool_2d.append(p)
	for i in range(POOL_3D_SIZE):
		var p := AudioStreamPlayer3D.new()
		p.name = "OneShot3D_%d" % i
		p.unit_size = 4.0
		p.max_distance = 90.0
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(p)
		_pool_3d.append(p)
	for i in range(SIREN_POOL_SIZE):
		var p := AudioStreamPlayer3D.new()
		p.name = "Siren_%d" % i
		p.unit_size = 6.0
		p.max_distance = 160.0
		p.volume_db = SIREN_DB + MASTER_VOLUME_DB
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
		add_child(p)
		_sirens.append({"player": p, "follow": null, "active": false})
	for i in range(TRAFFIC_POOL_SIZE):
		var e := AudioStreamPlayer3D.new()
		e.name = "TrafficEmitter%d" % i
		e.unit_size = 5.0
		e.max_distance = TRAFFIC_MAX_DIST
		e.max_db = -8.0
		e.volume_db = -60.0
		e.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		e.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
		add_child(e)
		_traffic_emitters.append(e)
		_traffic_cars.append(null)

## Lazy recorded-stream loader with cache. Tries the imported resource
## first (export path), then load_from_file (pre-import editor/dev path).
func _stream(name: String) -> AudioStream:
	if _cache.has(name):
		return _cache[name]
	if _missing.has(name):
		return null
	var base := name
	var dir := AUDIO_DIR
	if name.begins_with("fight/"):
		base = name.trim_prefix("fight/")
		dir = FIGHT_DIR
	elif name.begins_with("phase7/"):
		base = name.trim_prefix("phase7/")
		dir = PHASE7_DIR
	elif name.begins_with("slicef/"):
		base = name.trim_prefix("slicef/")
		dir = SLICEF_DIR
	var path := dir + base + ".ogg"
	var s: AudioStream = null
	# Only load() once the editor has generated the imported binary;
	# before that load() would spam Debugger errors, so go straight to
	# load_from_file (same audio, no import step needed in dev).
	var imported := "res://.godot/imported/%s.ogg-%s.oggvorbisstr" % [base, path.md5_text()]
	if FileAccess.file_exists(imported):
		s = load(path) as AudioStream
	if s == null and FileAccess.file_exists(path):
		s = AudioStreamOggVorbis.load_from_file(path)
	if s == null:
		_missing[name] = true
		push_warning("[GameAudio] recorded file missing: " + path)
		return null
	if name in LOOP_FILES and s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	_cache[name] = s
	return s

## Load every recorded stream once; report any missing file (a
## missing file is the only path to a synth fallback / silence).
func audit_streams() -> Dictionary:
	var missing: Array = []
	var loaded := 0
	for name in ALL_FILES:
		if _stream(str(name)) != null:
			loaded += 1
		else:
			missing.append(name)
	for name in FIGHT_FILES:
		if _stream("fight/" + str(name)) != null:
			loaded += 1
		else:
			missing.append("fight/" + str(name))
	for name in PHASE7_FILES:
		if _stream("phase7/" + str(name)) != null:
			loaded += 1
		else:
			missing.append("phase7/" + str(name))
	for name in SLICEF_FILES:
		if _stream("slicef/" + str(name)) != null:
			loaded += 1
		else:
			missing.append("slicef/" + str(name))
	var total := ALL_FILES.size() + FIGHT_FILES.size() + PHASE7_FILES.size() + SLICEF_FILES.size()
	print("[GameAudio] audit loaded=", loaded, "/", total, " missing=", missing)
	return {"loaded": loaded,
		"total": total,
		"missing": missing, "fallback_used": false}

func set_muted(m: bool) -> void:
	_muted = m
	if not _ready_done:
		return
	if radio:
		radio.set_muted(m)
	if m:
		_ambience_player.stop()
		_engine_player.stop()
		_engine_layer.stop()
		if _skid_player:
			_skid_player.stop()
		_skid_gain = 0.0
		_engine_active = false
		for e in _traffic_emitters:
			e.stop()
		for s in _sirens:
			s["player"].stop()
			s["active"] = false
	elif AMBIENCE_ENABLED and not _ambience_player.playing:
		_ambience_player.play()

func _process(delta: float) -> void:
	if not _ready_done:
		finish_startup_now()
		return
	if _muted:
		return
	var state: int = int(_hero_state.get("state")) if _hero_state else ST_ON_FOOT
	_update_footsteps(delta, state)
	_update_player_engine(delta, state)
	_update_skid(delta, state)
	_ped_react_cd = maxf(0.0, _ped_react_cd - delta)
	_update_mix(delta)
	_update_traffic(delta)
	for s in _sirens:
		if s["active"] and is_instance_valid(s["follow"]):
			s["player"].global_position = (s["follow"] as Node3D).global_position + Vector3(0, 1.2, 0)

# ---------------------------------------------------------------- footsteps
## Other systems may set the ground surface ("concrete"/"grass"/"wood"/
## "carpet"); default concrete matches the city.
func set_surface(surface: String) -> void:
	if STEP_SURFACES.has(surface):
		_surface = surface

func _update_footsteps(delta: float, state: int) -> void:
	if state != ST_ON_FOOT or _hero == null:
		_step_distance_acc = 0.0
		_was_on_floor = true
		return
	var vel: Vector3 = _hero.velocity
	var speed := Vector2(vel.x, vel.z).length()
	var on_floor: bool = _hero.is_on_floor()
	if on_floor and not _was_on_floor and _prev_vy < -2.5:
		play_landing(clampf((-_prev_vy - 2.5) / 6.0, 0.0, 1.0))
		_step_distance_acc = 0.0
	_was_on_floor = on_floor
	_prev_vy = vel.y
	if not on_floor or speed < 0.6:
		return
	var stride := clampf(0.55 + 0.28 * speed, 0.7, 2.6)
	_step_distance_acc += speed * delta
	if _step_distance_acc >= stride:
		_step_distance_acc = fmod(_step_distance_acc, stride)
		var frac := clampf((speed - 2.0) / 5.0, 0.0, 1.0)
		play_footstep(_surface, frac)

func play_footstep(surface: String = "concrete", speed_frac: float = 0.0) -> void:
	if _muted or not _ready_done:
		return
	var count: int = int(STEP_SURFACES.get(surface, 5))
	var idx := _rng.randi_range(0, count - 1)
	if idx == _step_idx % count:
		idx = (idx + 1) % count # never the same take twice in a row
	_step_idx += 1
	var p: AudioStreamPlayer = _step_players[_step_idx % 2]
	var s := _stream("step_%s_%d" % [surface, idx])
	p.stream = s
	if s == null:
		return
	p.pitch_scale = _rng.randf_range(0.94, 1.07)
	p.volume_db = lerpf(FOOTSTEP_WALK_DB, FOOTSTEP_SPRINT_DB, clampf(speed_frac, 0.0, 1.0)) \
			+ _rng.randf_range(-1.5, 1.5) + MASTER_VOLUME_DB
	p.play()
	footsteps_played += 1

func play_landing(strength: float = 0.5) -> void:
	if _muted or not _ready_done:
		return
	var p: AudioStreamPlayer = _step_players[_step_idx % 2]
	_step_idx += 1
	var s := _stream("landing")
	p.stream = s
	if s == null:
		return
	p.pitch_scale = _rng.randf_range(0.92, 1.0)
	p.volume_db = LANDING_DB + clampf(strength, 0.0, 1.0) * 4.0 + MASTER_VOLUME_DB
	p.play()
	landings_played += 1

# ------------------------------------------------------------ player engine
func _read_throttle(vehicle: Node) -> float:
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
			var gear_floor := idle if g == 0 else idle + (redline - idle) * 0.38
			return lerpf(gear_floor, redline * 0.96, frac)
		lo = hi
	return redline * 0.96

func _update_player_engine(delta: float, state: int) -> void:
	var kind := -1
	var speed := 0.0
	var engine_on := true
	var vehicle: Node = null
	var scooter := false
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
		var sc: Node = _hero_state.get("scooter")
		if is_instance_valid(sc):
			kind = 1
			scooter = true
			vehicle = sc
			speed = absf(float(sc.get("current_speed")))

	_mix_in_vehicle = state == ST_ON_CAR or state == ST_ON_BIKE \
			or state == ST_ON_SCOOTER
	if kind == -1 or not engine_on:
		_mix_effort = 0.0 # parked/on foot: radio unducked, trim decides
		_load = move_toward(_load, 0.0, 3.0 * delta)
		_eng_gain = move_toward(_eng_gain, 0.0, 2.5 * delta)
		dbg_engine_db = -60.0 if _eng_gain <= 0.0001 else linear_to_db(_eng_gain)
		if _engine_player.playing:
			var fade_db := linear_to_db(maxf(_eng_gain, 0.0001))
			_engine_player.volume_db = fade_db
			_engine_layer.volume_db = fade_db - 6.0
			if _eng_gain <= 0.0001:
				_engine_player.stop()
				_engine_layer.stop()
				_engine_active = false
				_engine_kind = -1
		return

	if kind != _engine_kind:
		_engine_kind = kind
		_rpm = CAR_IDLE_RPM if kind == 0 else BIKE_IDLE_RPM
		_load = 0.0
		_eng_gain = 0.0
		# Recorded loops load lazily on first vehicle entry (~170 KB).
		_engine_player.stream = _stream("car_engine_idle" if kind == 0 else "bike_engine_idle")
		_engine_layer.stream = _stream("car_drive_loop" if kind == 0 else "bike_engine_idle")
		_engine_player.stop()
		_engine_layer.stop()
	if _engine_player.stream == null:
		return
	if not _engine_player.playing:
		_engine_player.play()
		_engine_layer.play()
	_engine_active = true

	var throttle_pos := maxf(_read_throttle(vehicle), 0.0)
	var load_rate := 6.0 if throttle_pos > _load else 3.5
	_load = move_toward(_load, throttle_pos, load_rate * delta)
	var idle := CAR_IDLE_RPM if kind == 0 else BIKE_IDLE_RPM
	var redline := CAR_REDLINE_RPM if kind == 0 else BIKE_REDLINE_RPM
	var rpm_target := _rpm_for_speed(speed, kind)
	if speed < 2.0:
		rpm_target = maxf(rpm_target, idle + _load * (redline - idle) * 0.45)
	var rpm_rate := 3800.0 if kind == 0 else 9000.0
	if rpm_target < _rpm:
		rpm_rate *= 0.65
	_rpm = move_toward(_rpm, rpm_target, rpm_rate * delta)
	var rpm_frac := clampf((_rpm - idle) / (redline - idle), 0.0, 1.0)
	var decel := _load < 0.05 and rpm_frac > 0.18 and speed > 3.0
	# Engine effort for the radio sidechain (Program 5 Item 1).
	# _load/_rpm are already smoothed, and RadioSystem slew-limits
	# the duck itself, so this cannot pump with throttle wiggles.
	_mix_effort = clampf(MIX_EFFORT_RPM_W * rpm_frac \
			+ MIX_EFFORT_LOAD_W * _load \
			+ MIX_EFFORT_SPEED_W * clampf(speed / MIX_EFFORT_SPEED_REF, 0.0, 1.0) \
			+ (MIX_SCOOTER_EFFORT_BIAS if scooter else \
				MIX_BIKE_EFFORT_BIAS if kind == 1 else 0.0), 0.0, 1.0)

	var pitch_idle := CAR_PITCH_IDLE if kind == 0 else BIKE_PITCH_IDLE
	var pitch_full := CAR_PITCH_FULL if kind == 0 else (SCOOTER_PITCH_FULL if scooter else BIKE_PITCH_FULL)
	# Pitch follows RPM with a load lift, so tip-in is audible at once.
	var pitch := lerpf(pitch_idle, pitch_full, pow(rpm_frac, 0.85)) * (1.0 + _load * 0.06)
	var idle_db := CAR_IDLE_DB if kind == 0 else BIKE_IDLE_DB
	var full_db := CAR_FULL_DB if kind == 0 else BIKE_FULL_DB
	var target_db := lerpf(idle_db, full_db, clampf(rpm_frac * 0.7 + _load * 0.45, 0.0, 1.0))
	if decel:
		target_db += DECEL_DUCK_DB
	# Engine gives way slightly under radio talk/music (smoothed in
	# _update_mix); the drive/rasp layers below inherit it too.
	target_db += _eng_program_duck_db
	_eng_gain = move_toward(_eng_gain, db_to_linear(target_db), 1.8 * delta)
	_engine_player.pitch_scale = pitch
	_engine_player.volume_db = linear_to_db(maxf(_eng_gain, 0.0001)) + MASTER_VOLUME_DB
	# Second layer: car = recorded driving/road loop fading in with speed
	# (idle loop ducks under it); bike = same Ducati loop an octave-ish up
	# at high RPM for rasp. Both keep the two engines clearly distinct.
	if kind == 0:
		var drive_frac := clampf((speed - 5.0) / 14.0, 0.0, 1.0)
		_engine_layer.pitch_scale = lerpf(0.85, 1.35, clampf(speed / 34.0, 0.0, 1.0))
		_engine_layer.volume_db = lerpf(-40.0, CAR_DRIVE_DB, drive_frac) \
				+ _eng_program_duck_db * drive_frac + MASTER_VOLUME_DB
		_engine_player.volume_db -= drive_frac * 5.0
	else:
		var rasp_frac := clampf((rpm_frac - 0.45) / 0.55, 0.0, 1.0)
		_engine_layer.pitch_scale = pitch * 1.5
		_engine_layer.volume_db = lerpf(-40.0, target_db - 9.0, rasp_frac) + MASTER_VOLUME_DB

	dbg_rpm = _rpm
	dbg_firing_hz = _rpm / 30.0
	dbg_load = _load
	dbg_engine_db = target_db
	dbg_engine_pitch = pitch

# ------------------------------------------------------- radio/engine mix
## Program 5 Item 1: feed the radio sidechain (engine effort, siren
## activity) and smooth the engine's duck under the programme.
## Split out of _process so harnesses can step the mix directly.
func _update_mix(delta: float) -> void:
	if radio == null:
		_eng_program_duck_db = move_toward(_eng_program_duck_db, 0.0,
				ENG_PROGRAM_DUCK_SLEW_DB_S * delta)
		return
	radio.set_engine_context(_mix_effort, _mix_in_vehicle)
	var siren_on := false
	for s in _sirens:
		if s["active"]:
			siren_on = true
			break
	radio.set_siren_active(siren_on)
	_eng_program_duck_db = move_toward(_eng_program_duck_db,
			radio.engine_duck_target_db(),
			ENG_PROGRAM_DUCK_SLEW_DB_S * delta)

# ------------------------------------------------------------ tire skid
## Slice F: recorded skid loop for the player car. Intensity from the
## car's own slide state (drift_amount, set by handbrake+steer in
## TrafficVehicleV4) plus hard braking (brake input while decelerating
## fast from speed); a recorded brake screech one-shot layers the
## onset. Gain slews both ways so it never clicks on/off.
func _update_skid(delta: float, state: int) -> void:
	_skid_brake_cd = maxf(0.0, _skid_brake_cd - delta)
	var intensity := 0.0
	var speed := 0.0
	if state == ST_ON_CAR and _hero_state:
		var car: Node = _hero_state.get("active_car")
		if is_instance_valid(car):
			speed = absf(float(car.get("current_speed")))
			var drift := float(car.get("drift_amount")) if "drift_amount" in car else 0.0
			intensity = drift * clampf(speed / 13.0, 0.0, 1.0)
			var throttle := float(car.get("touch_throttle")) if "touch_throttle" in car else 0.0
			var decel := (_skid_prev_speed - speed) / maxf(delta, 0.001)
			var hard_brake := throttle < -0.5 and speed > 9.0 and decel > 5.0
			if hard_brake:
				intensity = maxf(intensity, 0.6)
				if _skid_brake_cd <= 0.0:
					_skid_brake_cd = 2.5
					_count("brake_screech")
					_play_one("slicef/tire_screech_brake", BRAKE_SCREECH_DB,
						null, _rng.randf_range(0.96, 1.04))
			if "touch_handbrake" in car and bool(car.get("touch_handbrake")) and speed > 6.0:
				intensity = maxf(intensity, 0.45)
	_skid_prev_speed = speed
	var was_on := _skid_gain > 0.22
	_skid_gain = move_toward(_skid_gain, intensity, delta * (3.2 if intensity > _skid_gain else 2.2))
	if _skid_gain > 0.22 and not was_on:
		_count("skid_on")
	if _skid_gain <= 0.01:
		if _skid_player.playing:
			_skid_player.stop()
		dbg_skid_db = -60.0
		return
	if _skid_player.stream == null:
		_skid_player.stream = _stream("slicef/tire_skid_loop")
	if _skid_player.stream == null:
		return
	if not _skid_player.playing:
		_skid_player.play()
	_skid_player.pitch_scale = 0.92 + 0.28 * _skid_gain + clampf(speed / 90.0, 0.0, 0.18)
	dbg_skid_db = SKID_DB + linear_to_db(maxf(_skid_gain, 0.001))
	_skid_player.volume_db = dbg_skid_db + MASTER_VOLUME_DB

## Slice F ped reaction vocal: a bystander who flees/watch-reacts
## cries out (recorded slight-scream grunt takes, pitched up a touch
## so it reads as alarm, not pain). Global cooldown keeps a crowd
## from chorusing; positional so distance attenuates.
func play_ped_react(pos = null) -> void:
	if _muted or not _ready_done or _ped_react_cd > 0.0:
		return
	_ped_react_cd = PED_REACT_COOLDOWN
	_count("ped_react")
	_play_one("fight/grunt_pain_%d" % _rng.randi_range(0, 2),
		PED_REACT_DB, pos, _rng.randf_range(1.04, 1.16))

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
		if not _traffic_stream_ready:
			# Recorded driving loop, loaded on first traffic assignment.
			var s := _stream("car_drive_loop")
			for em in _traffic_emitters:
				em.stream = s
			_traffic_stream_ready = true
		e.global_position = (car as Node3D).global_position + Vector3(0.0, 0.6, 0.0)
		var speed := absf(float(car.get("current_speed")))
		var frac := clampf(speed / 14.0, 0.0, 1.0)
		var target_db := lerpf(TRAFFIC_IDLE_DB, TRAFFIC_SPEED_DB, frac) + MASTER_VOLUME_DB
		var target_pitch := lerpf(0.68, 1.05, clampf(speed / 18.0, 0.0, 1.0))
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

# ------------------------------------------------------- Phase B public API
## All Phase-B sounds load lazily on first call. `pos` = Vector3 for a
## positional (3D) one-shot, or null for a flat (2D) one-shot.
func _count(key: String) -> void:
	api_calls[key] = int(api_calls.get(key, 0)) + 1

func _play_one(name: String, db: float, pos, pitch: float = 1.0) -> bool:
	if _muted or not _ready_done:
		return false
	var s := _stream(name)
	if s == null:
		return false
	if pos is Vector3:
		var p: AudioStreamPlayer3D = _pool_3d[_pool_3d_idx % POOL_3D_SIZE]
		_pool_3d_idx += 1
		p.stream = s
		p.global_position = pos
		p.volume_db = db + MASTER_VOLUME_DB
		p.pitch_scale = pitch
		p.play()
	else:
		var p: AudioStreamPlayer = _pool_2d[_pool_2d_idx % POOL_2D_SIZE]
		_pool_2d_idx += 1
		p.stream = s
		p.volume_db = db + MASTER_VOLUME_DB
		p.pitch_scale = pitch
		p.play()
	return true

func play_punch(pos = null, heavy: bool = false) -> void:
	_count("punch")
	# Swing whoosh fires at wind-up via play_fight_sfx("swing")
	# from MeleeSystem; contact is impact only (no double whoosh).
	if heavy:
		_play_one("fight/punch_flesh_heavy", PUNCH_DB + 3.0, pos,
			_rng.randf_range(0.92, 1.02))
		_play_one("punch_heavy", PUNCH_DB - 2.0, pos,
			_rng.randf_range(0.95, 1.05))
		if _rng.randf() < GRUNT_CHANCE_HEAVY:
			play_fight_sfx("grunt", pos)
	else:
		# Rotation widened: 4 original BigSoundBank takes + 3 new
		# qubodup flesh takes, never a synth substitute.
		var take := _rng.randi_range(0, 6)
		if take < 4:
			_play_one("punch_%d" % take, PUNCH_DB, pos,
				_rng.randf_range(0.94, 1.08))
		else:
			_play_one("fight/punch_flesh_%d" % (take - 4), PUNCH_DB,
				pos, _rng.randf_range(0.94, 1.08))

## kind: "soft" (body fall / block / faint thump by strength),
## "metal" (car/prop hit), "crash" (vehicle).
## Existing callers already encode the event in `strength`:
## snd_block = 0.45, KO/npc fall landing = 0.8-0.85, low-HP
## heartbeat fallback = 0.15 (must stay a faint soft thump).
func play_impact(kind: String = "soft", pos = null, strength: float = 1.0) -> void:
	_count("impact_" + kind)
	if kind == "crash" and radio:
		radio.duck(1.2, CRASH_RADIO_DUCK_DB)
	if kind == "soft" and strength >= 0.7:
		play_fight_sfx("body_fall", pos, strength)
		return
	if kind == "soft" and strength >= 0.3:
		play_fight_sfx("block", pos, strength)
		return
	var db := CRASH_DB if kind == "crash" else PUNCH_DB
	db += clampf(strength, 0.0, 1.0) * 4.0 - 2.0
	_play_one("impact_" + kind if kind != "crash" else "crash", db, pos, _rng.randf_range(0.94, 1.06))
	if kind == "crash":
		# Slice F: recorded metal layer under the crash body so a
		# hard hit reads as panels, not a thud (crash.ogg is 0.27 s).
		_play_one("impact_metal", db - 5.0, pos, _rng.randf_range(0.82, 0.92))

## Fight SFX API (clean-pro Phase 1). Names: "swing" (punch whoosh),
## "kick_swing", "dodge", "kick" (kick impact), "block",
## "body_fall", "grunt" (pain), "punch", "punch_heavy".
## Coordinator call sites still needed (MeleeSystem/Director are
## parallel workstreams, untouched here): swing start -> "swing",
## kick contact -> "kick" (today it routes through snd_punch_at
## heavy), dodge start -> "dodge", grab/throw landing -> "body_fall".
func play_fight_sfx(sfx_name: String, pos = null, strength: float = 1.0) -> void:
	_count("fight_" + sfx_name)
	var lift := clampf(strength, 0.0, 1.0) * 3.0 - 1.5
	match sfx_name:
		"swing":
			_play_one("fight/swing_whoosh_%d" % _rng.randi_range(0, 2),
				WHOOSH_DB + 3.0 + lift, pos, _rng.randf_range(0.94, 1.10))
		"kick_swing":
			_play_one("fight/dodge_whoosh_%d" % _rng.randi_range(0, 1),
				WHOOSH_DB + 2.0 + lift, pos, _rng.randf_range(0.85, 0.95))
		"dodge":
			_play_one("fight/dodge_whoosh_%d" % _rng.randi_range(0, 1),
				DODGE_DB + lift, pos, _rng.randf_range(0.95, 1.08))
		"kick":
			_play_one("fight/kick_impact_%d" % _rng.randi_range(0, 1),
				KICK_DB + lift, pos, _rng.randf_range(0.92, 1.05))
			if _rng.randf() < GRUNT_CHANCE_HEAVY:
				play_fight_sfx("grunt", pos)
		"block":
			_play_one("fight/block_%d" % _rng.randi_range(0, 1),
				BLOCK_DB + lift, pos, _rng.randf_range(0.92, 1.08))
		"body_fall":
			_play_one("fight/body_fall_%d" % _rng.randi_range(0, 1),
				BODY_FALL_DB + lift, pos, _rng.randf_range(0.94, 1.04))
			if _rng.randf() < GRUNT_CHANCE_FALL:
				play_fight_sfx("grunt", pos)
		"grunt":
			_play_one("fight/grunt_pain_%d" % _rng.randi_range(0, 2),
				GRUNT_DB + lift, pos, _rng.randf_range(0.92, 1.06))
		"punch":
			play_punch(pos, false)
		"punch_heavy":
			play_punch(pos, true)
		_:
			push_warning("[GameAudio] unknown fight sfx: " + sfx_name)

## type: "pistol" / "smg" / "rifle" / "shotgun" (recorded, CC0 library).
## Program 7: layered crack+body — main recorded shot plus a quieter
## pitch-shifted body layer and, for long guns, a low mechanical
## action layer (reload clip at low level). Same CC0 files, no new
## residency; pool players are reused round-robin.
func play_gunshot(type: String = "pistol", pos = null) -> void:
	_count("gunshot_" + type)
	if radio:
		radio.duck(0.9)
	var db := GUNSHOT_DB + (3.0 if type == "shotgun" else (1.5 if type == "rifle" else 0.0))
	_play_one("gun_" + type, db, pos, _rng.randf_range(0.97, 1.04))
	# Body/thump layer: same recording pitched down, -7 dB under.
	_play_one("gun_" + type, db - 7.0, pos, _rng.randf_range(0.72, 0.80))
	if type in ["rifle", "shotgun", "smg"]:
		# Bolt/pump action clack under the shot.
		_play_one("reload_clip", db - 13.0, pos, _rng.randf_range(1.25, 1.40))

## kind: "pistol" (slide cock), "clip" (magazine), "empty" (dry click).
func play_reload(kind: String = "clip", pos = null) -> void:
	_count("reload_" + kind)
	if kind == "empty":
		_play_one("empty_click", PUNCH_DB, pos)
	else:
		_play_one("reload_" + kind, PUNCH_DB, pos, _rng.randf_range(0.97, 1.03))

func play_empty_click(pos = null) -> void:
	play_reload("empty", pos)

## Start a looping positional siren following `follow` (a Node3D, e.g. a
## police car), or fixed at `pos` if follow is null. Returns a handle
## for stop_siren(), or -1 if the pool is full / muted.
func start_siren(follow: Node3D = null, pos: Vector3 = Vector3.ZERO) -> int:
	_count("siren_start")
	# No one-shot duck here: _update_mix reports siren activity every
	# frame, so the radio stays ducked for the whole pursuit.
	if _muted or not _ready_done:
		return -1
	var s := _stream("siren_wail")
	if s == null:
		return -1
	for i in range(_sirens.size()):
		if not _sirens[i]["active"]:
			var p: AudioStreamPlayer3D = _sirens[i]["player"]
			p.stream = s
			p.global_position = follow.global_position + Vector3(0, 1.2, 0) if follow else pos
			p.play()
			_sirens[i]["follow"] = follow
			_sirens[i]["active"] = true
			return i
	return -1

func stop_siren(handle: int) -> void:
	_count("siren_stop")
	if handle >= 0 and handle < _sirens.size():
		_sirens[handle]["player"].stop()
		_sirens[handle]["follow"] = null
		_sirens[handle]["active"] = false

func stop_all_sirens() -> void:
	for i in range(_sirens.size()):
		stop_siren(i)

func play_stinger(success: bool = true) -> void:
	_count("stinger_success" if success else "stinger_fail")
	_play_one("stinger_success" if success else "stinger_fail", STINGER_DB, null)

## kind: "click" / "confirm" / "error".
func play_ui(kind: String = "click") -> void:
	_count("ui_" + kind)
	_play_one("ui_" + kind, UI_DB, null)

func play_horn(pos = null, long_horn: bool = false) -> void:
	_count("horn")
	if radio:
		radio.duck(0.5, HORN_RADIO_DUCK_DB)
	_play_one("horn_long" if long_horn else "horn", HORN_DB, pos, _rng.randf_range(0.97, 1.03))

func play_crash(pos = null, strength: float = 1.0) -> void:
	play_impact("crash", pos, strength)

## Recorded city pass-by one-shot (stereo file; positional if pos given).
func play_passby(pos = null) -> void:
	_count("passby")
	_play_one("car_passby", PASSBY_DB, pos, _rng.randf_range(0.95, 1.05))

## Phase 7 mission sounds: recorded Kenney CC0 ready files
## (Assets/Audio/Phase7/, credits in CREDITS.md). No music/synth.
func play_objective() -> void:
	_count("objective")
	_play_one("phase7/objective_confirm", -8.0, null, 1.0)

func play_checkpoint() -> void:
	_count("checkpoint")
	_play_one("phase7/checkpoint_bong", -10.0, null, 1.0)

func play_cash() -> void:
	_count("cash")
	_play_one("phase7/cash_coins", -7.0, null, _rng.randf_range(0.98, 1.04))

## Cycle City Sounds (off -> city ambience SFX -> off). No music.
func cycle_radio() -> void:
	if radio:
		radio.cycle_station()

# -------------------------------------------------------------------- debug
func get_debug_state() -> Dictionary:
	var traffic_playing := 0
	var traffic_assigned := 0
	for i in range(_traffic_emitters.size()):
		if _traffic_emitters[i].playing:
			traffic_playing += 1
		if _traffic_cars[i] != null:
			traffic_assigned += 1
	var sirens_active := 0
	for s in _sirens:
		if s["active"]:
			sirens_active += 1
	return {
		"synth_ms": synth_ms,
		"recorded": true,
		"cached_streams": _cache.size(),
		"missing_streams": _missing.keys(),
		"ambience_playing": _ambience_player.playing if _ambience_player else false,
		"ambience_enabled": AMBIENCE_ENABLED,
		"music_enabled": false,
		"radio": radio.get_debug_state() if radio else {},
		"ambience_db": _ambience_player.volume_db if _ambience_player else 0.0,
		"footsteps_played": footsteps_played,
		"landings_played": landings_played,
		"engine_playing": _engine_player.playing if _engine_player else false,
		"engine_layer_playing": _engine_layer.playing if _engine_layer else false,
		"engine_pitch": dbg_engine_pitch,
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
		"skid_db": dbg_skid_db,
		"skid_playing": _skid_player.playing if _skid_player else false,
		"traffic_assigned": traffic_assigned,
		"traffic_playing": traffic_playing,
		"sirens_active": sirens_active,
		"mix_effort": _mix_effort,
		"mix_in_vehicle": _mix_in_vehicle,
		"eng_program_duck_db": _eng_program_duck_db,
		"api_calls": api_calls.duplicate(),
	}
