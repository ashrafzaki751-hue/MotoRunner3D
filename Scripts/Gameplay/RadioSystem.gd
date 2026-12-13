extends Node
## PROGRAM 12 WS4 (Ashraf: the playing music is annoying; make it
## sound effects, not music): ALL music stations are REMOVED. This
## system is now SFX-only: one optional "City Sounds" station
## (recorded crossroads ambience) that is OFF by default, never
## auto-starts on a fresh profile, and only plays after the player
## explicitly taps the Sounds button / presses R. That explicit
## choice is persisted (user://motorunner_audio.cfg) and restored;
## no saved choice = OFF. Engine/footstep/gun/impact SFX live in
## GameAudio and are unaffected.
##
## RadioSystem — GTA-style switchable radio (Program 4 Phase E).
##
## Ashraf: street ambience sounded like annoying wind; he prefers a
## talking radio. GameAudio therefore no longer plays the ambience bed
## and instantiates this system instead (no other file needs editing).
##
## Stations (R key or the on-screen «» touch button cycles
## off -> talk -> music -> calm -> off; works on foot and in vehicles):
##   1. «  —  » spoken Arabic segments
##      (LibriVox public-domain readings: Kalila wa Dimna +
##      Adab al-Dunya wal-Din) with a short jingle between segments.
##   2. «  — » CC0 electronic loops (OpenGameArt).
##   3. «  — » CC0 calm loops (OpenGameArt).
## Full source/license table: ~/workspace/v1_pilot/program4/phaseE.md.
## Audio: res://Assets/Audio/Radio/*.ogg (~4.5 MB total, lazy-loaded
## one clip at a time, streamed by AudioStreamOggVorbis).
##
## R is also reload (CrimePoliceWeaponSystem). Smart share: on foot
## with a gun whose magazine is not full, plain R reloads (event left
## unhandled); in a vehicle, with fists, or with a full magazine, R
## cycles the radio; Shift+R always cycles. The touch button always
## cycles.
##
## MIX / BALANCE (Program 5 Item 1). Ashraf: «   
##       » — the radio clashed with the
## engine. Measured cause: talk file is -16.8 LUFS and played at
## -9 dB = -25.8 effective, while the car idle loop is -17.2 LUFS at
## -14 dB = -31.2 and cruise engine+drive layer combine to ~-27, so
## the radio sat ~5 dB OVER the idle engine and ~1 dB over cruise,
## at one fixed level, ducking only for gunshots and for 2.5 s after
## a siren STARTED (not while it wailed). The mix below is a small
## sidechain system, all constants named for one-line retuning after
## Ashraf's playtest (sound cannot be auditioned on the dev VM):
##   - Lower base levels (talk -12.5 / music -15 / jingle -16 dB):
##     talk ~-29.3 effective, clearly over a parked idle, under a
##     working engine.
##   - Engine-effort duck: GameAudio feeds effort 0..1 (RPM + load +
##     speed); radio ducks up to ENGINE_DUCK_MAX_DB with a deadband
##     (idle/light cruise unducked), hysteresis latch (engage above
##     EFFORT_ON, release below EFFORT_OFF) and slow attack/release
##     slew, so throttle wiggles cannot make it pump.
##   - Event duck (gunfire/crash/horn): fast attack, hold, slow
##     release. Siren duck: sustained for as long as any siren is
##     active, not just at start. Combined duck = deepest single
##     component (never stacked), floored at DUCK_FLOOR_DB.
##   - On foot the radio trims ON_FOOT_TRIM_DB (pocket/phone feel);
##     in a vehicle it plays at full car-speaker level.
##   - The engine ducks slightly under the programme in return
##     (engine_duck_target_db(), applied/smoothed by GameAudio),
##     scaled down when the radio itself is deeply ducked.
##   - Base level is slew-limited too, so station/clip changes and
##     the boot fade-in never jump.

const RADIO_DIR: String = "res://Assets/Audio/Radio/"
# Base programme levels (files loudnormed ~-16 LUFS; music elec -14.3).
const TALK_DB: float = -12.5    # was -9.0 (5 dB over idle engine)
const MUSIC_DB: float = -15.0   # legacy, unused: music removed (P12 WS4)
const CITY_SOUNDS_DB: float = -18.0 # recorded ambience, optional only
const SAVE_PATH: String = "user://motorunner_audio.cfg"
const JINGLE_DB: float = -16.0  # was -14.0
const ON_FOOT_TRIM_DB: float = -3.0
# Engine-effort sidechain.
const ENGINE_DUCK_MAX_DB: float = -8.0
const EFFORT_ON: float = 0.35    # latch engages above this effort
const EFFORT_OFF: float = 0.27   # ...and releases below this (hysteresis)
const EFFORT_FULL: float = 1.0   # effort at which duck reaches max
const ENGINE_DUCK_ATTACK_DB_S: float = 5.0
const ENGINE_DUCK_RELEASE_DB_S: float = 2.0
# Event sidechain (gunfire default; crash/horn pass shallower depths).
const EVENT_DUCK_DB: float = -12.0  # was a binary -13 dB
const EVENT_ATTACK_DB_S: float = 45.0
const EVENT_RELEASE_DB_S: float = 3.5
# Siren sidechain (sustained while any siren is active).
const SIREN_DUCK_DB: float = -10.0
const SIREN_ATTACK_DB_S: float = 8.0
const SIREN_RELEASE_DB_S: float = 2.5
const DUCK_FLOOR_DB: float = -14.0  # combined duck never deeper
# Engine-under-programme duck (applied by GameAudio).
const ENGINE_UNDER_TALK_DB: float = -2.0
const ENGINE_UNDER_MUSIC_DB: float = -1.0
const ENGINE_UNDER_JINGLE_DB: float = -1.0
# Slew limits that keep every transition smooth (anti-pumping).
const BASE_RISE_DB_S: float = 12.0
const BASE_FALL_DB_S: float = 10.0
const TRIM_SLEW_DB_S: float = 3.0
const BANNER_SEC: float = 3.2

# P12 WS4: SFX only. The clip is a full res:// path (see _stream);
# it is the same recorded crossroads ambience GameAudio ships,
# crossfade-looped, played only on explicit player request.
const STATIONS: Array = [
	{
		"name": "City Sounds", "name_ar": "",
		"db": CITY_SOUNDS_DB,
		"clips": ["res://Assets/Audio/Program3/city_ambience"],
	},
]

var _hero_state: Node = null
var _crime: Node = null
var _muted: bool = false
var _station: int = -1 # -1 = off
var _clip_idx: int = 0
var _player: AudioStreamPlayer = null
var _cache: Dictionary = {}
# Mix state (Program 5 Item 1). All *_db components are smoothed in
# _process; _player.volume_db is their sum, never set directly.
var _effort: float = 0.0          # engine effort 0..1 from GameAudio
var _in_vehicle: bool = false
var _effort_latched: bool = false # hysteresis state for engine duck
var _duck_engine_db: float = 0.0
var _duck_event_db: float = 0.0
var _duck_siren_db: float = 0.0
var _duck_timer: float = 0.0      # event-duck hold time remaining
var _event_depth_db: float = EVENT_DUCK_DB
var _siren_active: bool = false
var _base_db: float = -60.0       # smoothed programme level (fade-in)
var _trim_db: float = ON_FOOT_TRIM_DB # smoothed on-foot trim
var _stall_timer: float = 0.0
var _banner_timer: float = 0.0
var _banner: PanelContainer = null
var _banner_lbl: Label = null
var _button: Button = null
var clips_started: int = 0
var cycles: int = 0

func setup(hero_state: Node) -> void:
	_hero_state = hero_state

func _ready() -> void:
	_player = AudioStreamPlayer.new()
	_player.name = "RadioPlayer"
	_player.volume_db = -60.0
	_player.finished.connect(_on_clip_finished)
	add_child(_player)
	_build_ui()
	_station = _load_saved_station() # -1 (off) unless player chose on
	print("[Radio] ready stations=%d music=OFF station=%d" % [
		STATIONS.size(), _station])
	if _station >= 0 and not _muted and not _player.playing:
		_play_clip(_clip_idx) # explicit saved choice, never a default

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "RadioUI"
	layer.layer = 30
	add_child(layer)
	# Station banner, top-centre, shown briefly on every switch.
	_banner = PanelContainer.new()
	_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner.offset_left = -260.0
	_banner.offset_right = 260.0
	_banner.offset_top = 84.0
	_banner.offset_bottom = 140.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.03, 0.06, 0.78)
	sb.border_color = Color(0.95, 0.75, 0.25, 0.9)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 16.0
	sb.content_margin_right = 16.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	_banner.add_theme_stylebox_override("panel", sb)
	_banner_lbl = Label.new()
	_banner_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_lbl.add_theme_font_size_override("font_size", 30)
	_banner_lbl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.75))
	_banner.add_child(_banner_lbl)
	_banner.visible = false
	layer.add_child(_banner)
	# Touch-friendly station button, left side above the joystick
	# (top-right is the minimap; bottom-right is the speed card).
	_button = Button.new()
	_button.name = "RadioButton"
	_button.text = Localization.t("Sounds [R]", "Sounds [R]")
	add_to_group("localization_changed")
	_button.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_button.offset_left = 14.0
	_button.offset_right = 158.0
	_button.offset_top = -250.0
	_button.offset_bottom = -194.0
	_button.add_theme_font_size_override("font_size", 24)
	var bb := StyleBoxFlat.new()
	bb.bg_color = Color(0.02, 0.03, 0.06, 0.65)
	bb.border_color = Color(0.95, 0.75, 0.25, 0.75)
	bb.set_border_width_all(2)
	bb.set_corner_radius_all(10)
	_button.add_theme_stylebox_override("normal", bb)
	var bh := bb.duplicate() as StyleBoxFlat
	bh.bg_color = Color(0.15, 0.12, 0.03, 0.85)
	_button.add_theme_stylebox_override("hover", bh)
	_button.add_theme_stylebox_override("pressed", bh)
	_button.add_theme_color_override("font_color", Color(1.0, 0.92, 0.75))
	_button.focus_mode = Control.FOCUS_NONE
	_button.pressed.connect(cycle_station)
	layer.add_child(_button)

# ------------------------------------------------------------------ input
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_R:
		if event.shift_pressed or not _reload_wanted():
			cycle_station()
			get_viewport().set_input_as_handled()
		# else: leave unhandled so CrimePoliceWeaponSystem reloads.

## True only when plain R should reload instead of switching radio:
## on foot, gun equipped, magazine not full, reserve available.
func _reload_wanted() -> bool:
	if _hero_state != null and int(_hero_state.get("state")) != 0:
		return false # in a vehicle R is always the radio
	if not is_instance_valid(_crime):
		_crime = get_tree().root.find_child("CrimePoliceWeaponSystem", true, false)
	if _crime == null:
		return false
	var weapon: int = int(_crime.get("current_weapon"))
	if weapon == 0: # fists
		return false
	var weapons = _crime.get("weapons")
	if weapons is Array and weapon < weapons.size():
		var w: Dictionary = weapons[weapon]
		return int(w.get("mag", 0)) < int(w.get("mag_size", 0)) \
				and int(w.get("reserve", 0)) > 0
	return false

# --------------------------------------------------------------- stations
func cycle_station() -> void:
	cycles += 1
	_station += 1
	if _station >= STATIONS.size():
		_station = -1
	_save_station()
	_apply_station(true)

func _load_saved_station() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return -1 # fresh profile: OFF, no music/ambience auto-start
	return clampi(int(cfg.get_value("audio", "sounds_station", -1)),
			-1, STATIONS.size() - 1)

func _save_station() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "sounds_station", _station)
	cfg.save(SAVE_PATH)

func refresh() -> void:
	if _button:
		_button.text = Localization.t("Sounds [R]", "Sounds [R]")

func set_station(idx: int, show_banner: bool = true) -> void:
	_station = clampi(idx, -1, STATIONS.size() - 1)
	_save_station()
	_apply_station(show_banner)

func _apply_station(show_banner: bool) -> void:
	_clip_idx = 0
	if _player == null:
		return # _ready will start playback
	if _station < 0:
		_player.stop()
		if show_banner:
			_show_banner(Localization.t("Sounds — Off", "Sounds — Off"))
		print("[Radio] off")
		return
	if show_banner:
		_show_banner(Localization.t(String(STATIONS[_station]["name"]), String(STATIONS[_station].get("name_ar", STATIONS[_station]["name"]))))
	print("[Radio] station=%d name=%s" % [_station, String(STATIONS[_station]["name"])])
	# Fade the new station in from below its level instead of
	# snapping: dip ~8 dB under target when switching live, but
	# never start deeper than 14 dB under (boot fade ~1.2 s).
	_base_db = clampf(_base_db, _station_base_db() - 14.0,
			_station_base_db() - 8.0)
	if not _muted:
		_play_clip(0)

func _play_clip(idx: int) -> void:
	var clips: Array = STATIONS[_station]["clips"]
	_clip_idx = idx % clips.size()
	var clip_name: String = String(clips[_clip_idx])
	var stream := _stream(clip_name)
	if stream == null:
		push_warning("[Radio] missing clip: " + clip_name)
		return
	_player.stream = stream
	# No volume snap: _process sums the smoothed mix components, so
	# jingle<->talk and station changes glide instead of jumping.
	_player.volume_db = _mix_db()
	_player.play()
	clips_started += 1
	print("[Radio] play station=%d clip=%s len=%.1fs" % [
		_station, clip_name, stream.get_length()])

func _on_clip_finished() -> void:
	if _station >= 0 and not _muted:
		_play_clip(_clip_idx + 1) # broadcast continues, playlist loops

func _stream(clip_name: String) -> AudioStream:
	if _cache.has(clip_name):
		return _cache[clip_name]
	var path := clip_name + ".ogg" if clip_name.begins_with("res://") \
			else RADIO_DIR + clip_name + ".ogg"
	var s: AudioStream = null
	var imported := "res://.godot/imported/%s.ogg-%s.oggvorbisstr" % [
		clip_name.get_file(), path.md5_text()]
	if FileAccess.file_exists(imported):
		s = load(path) as AudioStream
	if s == null and FileAccess.file_exists(path):
		s = AudioStreamOggVorbis.load_from_file(path)
	if s != null:
		if s is AudioStreamOggVorbis:
			(s as AudioStreamOggVorbis).loop = true # ambience bed loops
		_cache[clip_name] = s
	return s

# ------------------------------------------------------------------ levels
## Event duck (gunfire/crash/horn): fast attack to depth_db, hold for
## `seconds`, then slow release. Repeated events extend the hold and
## deepen (never shallow) the current duck.
## P10-2C: verify every station clip + jingle file loads.
func audit_clips() -> Dictionary:
	var names: Array = [] # P12 WS4: no jingle/music clips to audit
	for st in STATIONS:
		for clip_name in st["clips"]:
			names.append(clip_name)
	var missing: Array = []
	var loaded := 0
	for clip_name in names:
		if _stream(str(clip_name)) != null:
			loaded += 1
		else:
			missing.append(clip_name)
	print("[Radio] audit loaded=", loaded, "/", names.size(),
		" missing=", missing)
	return {"loaded": loaded, "total": names.size(), "missing": missing}

func duck(seconds: float = 1.2, depth_db: float = EVENT_DUCK_DB) -> void:
	var was_holding := _duck_timer > 0.0
	_duck_timer = maxf(_duck_timer, seconds)
	_event_depth_db = minf(_event_depth_db, depth_db) \
			if was_holding else depth_db

## Sustained siren duck: GameAudio reports every frame whether any
## siren is active, so the radio stays under the wail for the whole
## pursuit instead of recovering 2.5 s after the siren started.
func set_siren_active(active: bool) -> void:
	_siren_active = active

## Engine context from GameAudio each frame: effort 0..1 blends RPM,
## throttle load and speed; in_vehicle lifts the on-foot trim.
func set_engine_context(effort: float, in_vehicle: bool) -> void:
	_effort = clampf(effort, 0.0, 1.0)
	_in_vehicle = in_vehicle

func set_muted(m: bool) -> void:
	_muted = m
	if m:
		_player.stop()
	elif _station >= 0 and not _player.playing:
		_base_db = clampf(_base_db, _station_base_db() - 14.0,
				_station_base_db() - 8.0)
		_play_clip(_clip_idx)

func _station_base_db() -> float:
	if _station < 0:
		return -60.0
	return float(STATIONS[_station]["db"])

## Combined duck: deepest single sidechain wins (ducking never
## stacks), floored so the programme never vanishes entirely.
func duck_db() -> float:
	return maxf(minf(_duck_engine_db,
			minf(_duck_event_db, _duck_siren_db)), DUCK_FLOOR_DB)

func _mix_db() -> float:
	if _station < 0:
		return -60.0
	return _base_db + _trim_db + duck_db()

## How far the ENGINE should duck under the current programme
## (GameAudio smooths and applies it). Scaled by radio audibility:
## when gunfire/sirens have already buried the radio, the engine
## does not need to give way as well.
func engine_duck_target_db() -> float:
	if _station < 0 or _muted or _player == null or not _player.playing:
		return 0.0
	var depth := ENGINE_UNDER_MUSIC_DB # ambience ducks engine slightly
	var audible := clampf(1.0 - absf(duck_db()) / 10.0, 0.0, 1.0)
	return depth * audible

## Advance every smoothed mix component by delta. Split out of
## _process so harnesses can step the mix deterministically.
func update_mix(delta: float) -> void:
	# Engine-effort duck with hysteresis latch + smoothstep curve:
	# at the latch point the curve is already ~0 dB, so engaging or
	# releasing never jumps, and effort hovering near the deadband
	# cannot chatter the level.
	if _effort > EFFORT_ON:
		_effort_latched = true
	elif _effort < EFFORT_OFF:
		_effort_latched = false
	var engine_target := 0.0
	if _effort_latched:
		var frac := clampf((_effort - EFFORT_OFF) \
				/ (EFFORT_FULL - EFFORT_OFF), 0.0, 1.0)
		engine_target = ENGINE_DUCK_MAX_DB * frac * frac * (3.0 - 2.0 * frac)
	var erate := ENGINE_DUCK_ATTACK_DB_S if engine_target < _duck_engine_db \
			else ENGINE_DUCK_RELEASE_DB_S
	_duck_engine_db = move_toward(_duck_engine_db, engine_target, erate * delta)
	# Event duck: hold, then release; depth resets once fully released.
	if _duck_timer > 0.0:
		_duck_timer -= delta
		_duck_event_db = move_toward(_duck_event_db, _event_depth_db,
				EVENT_ATTACK_DB_S * delta)
	else:
		_duck_event_db = move_toward(_duck_event_db, 0.0,
				EVENT_RELEASE_DB_S * delta)
		if _duck_event_db >= -0.01:
			_event_depth_db = EVENT_DUCK_DB
	# Siren duck: sustained while active.
	var siren_target := SIREN_DUCK_DB if _siren_active else 0.0
	var srate := SIREN_ATTACK_DB_S if siren_target < _duck_siren_db \
			else SIREN_RELEASE_DB_S
	_duck_siren_db = move_toward(_duck_siren_db, siren_target, srate * delta)
	# Programme base + on-foot trim, slew-limited.
	var base_target := _station_base_db()
	var brate := BASE_RISE_DB_S if base_target > _base_db else BASE_FALL_DB_S
	_base_db = move_toward(_base_db, base_target, brate * delta)
	var trim_target := 0.0 if _in_vehicle else ON_FOOT_TRIM_DB
	_trim_db = move_toward(_trim_db, trim_target, TRIM_SLEW_DB_S * delta)
	if _player != null and _player.playing:
		_player.volume_db = _mix_db()

func _process(delta: float) -> void:
	# Watchdog: if a clip ends without `finished` firing (seen once
	# under the dummy driver after a seek), advance the playlist
	# instead of going silent.
	if _station >= 0 and not _muted and _player != null \
			and not _player.playing and _player.stream != null:
		_stall_timer += delta
		if _stall_timer > 1.5:
			_stall_timer = 0.0
			print("[Radio] watchdog advance from clip=%s" % \
				String(STATIONS[_station]["clips"][_clip_idx]))
			_play_clip(_clip_idx + 1)
	else:
		_stall_timer = 0.0
	update_mix(delta)
	if _banner_timer > 0.0:
		_banner_timer -= delta
		if _banner_timer <= 0.0 and _banner != null:
			_banner.visible = false

func _show_banner(text: String) -> void:
	if _banner_lbl == null:
		return
	_banner_lbl.text = text
	_banner.visible = true
	_banner_timer = BANNER_SEC

# ------------------------------------------------------------------- debug
func get_debug_state() -> Dictionary:
	var clip_name := ""
	if _station >= 0:
		clip_name = String(STATIONS[_station]["clips"][_clip_idx])
	return {
		"music_enabled": false,
		"station": _station,
		"station_name": String(STATIONS[_station]["name"]) if _station >= 0 else "off",
		"clip": clip_name,
		"playing": _player.playing if _player else false,
		"volume_db": _player.volume_db if _player else -60.0,
		"playback_pos": _player.get_playback_position() if _player else 0.0,
		"banner_visible": _banner.visible if _banner else false,
		"banner_text": _banner_lbl.text if _banner_lbl else "",
		"button_visible": _button.visible if _button else false,
		"clips_started": clips_started,
		"cycles": cycles,
		"cached_clips": _cache.size(),
		"duck_timer": _duck_timer,
		"mix_effort": _effort,
		"mix_in_vehicle": _in_vehicle,
		"effort_latched": _effort_latched,
		"duck_db": duck_db(),
		"duck_engine_db": _duck_engine_db,
		"duck_event_db": _duck_event_db,
		"duck_siren_db": _duck_siren_db,
		"siren_active": _siren_active,
		"base_db": _base_db,
		"trim_db": _trim_db,
		"engine_duck_target_db": engine_duck_target_db(),
	}
