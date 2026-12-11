extends Node
## RadioSystem — GTA-style switchable radio (Program 4 Phase E).
##
## Ashraf: street ambience sounded like annoying wind; he prefers a
## talking radio. GameAudio therefore no longer plays the ambience bed
## and instantiates this system instead (no other file needs editing).
##
## Stations (R key or the on-screen «راديو» touch button cycles
## off -> talk -> music -> calm -> off; works on foot and in vehicles):
##   1. «راديو المدينة — برنامج حواري» spoken Arabic segments
##      (LibriVox public-domain readings: Kalila wa Dimna +
##      Adab al-Dunya wal-Din) with a short jingle between segments.
##   2. «محطة الموسيقى — إلكتروني» CC0 electronic loops (OpenGameArt).
##   3. «محطة الموسيقى — هادئة» CC0 calm loops (OpenGameArt).
## Full source/license table: ~/workspace/v1_pilot/program4/phaseE.md.
## Audio: res://Assets/Audio/Radio/*.ogg (~4.5 MB total, lazy-loaded
## one clip at a time, streamed by AudioStreamOggVorbis).
##
## R is also reload (CrimePoliceWeaponSystem). Smart share: on foot
## with a gun whose magazine is not full, plain R reloads (event left
## unhandled); in a vehicle, with fists, or with a full magazine, R
## cycles the radio; Shift+R always cycles. The touch button always
## cycles. Radio ducks under gunfire/sirens via duck() from GameAudio.
## NOTE: sound cannot be auditioned on the dev VM (dummy driver).

const RADIO_DIR: String = "res://Assets/Audio/Radio/"
const TALK_DB: float = -9.0
const MUSIC_DB: float = -12.0
const JINGLE_DB: float = -14.0
const DUCK_DB: float = -13.0
const BANNER_SEC: float = 3.2

const STATIONS: Array = [
	{
		"name": "راديو المدينة — برنامج حواري",
		"db": TALK_DB,
		"clips": [
			"radio_jingle", "talk_kalila_1",
			"radio_jingle", "talk_adab_1",
			"radio_jingle", "talk_kalila_2",
			"radio_jingle", "talk_adab_2",
		],
	},
	{
		"name": "محطة الموسيقى — إلكتروني",
		"db": MUSIC_DB,
		"clips": ["music_electronic_1", "music_electronic_2", "music_electronic_3"],
	},
	{
		"name": "محطة الموسيقى — هادئة",
		"db": MUSIC_DB,
		"clips": ["music_calm_1", "music_calm_2"],
	},
]

var _hero_state: Node = null
var _crime: Node = null
var _muted: bool = false
var _station: int = -1 # -1 = off
var _clip_idx: int = 0
var _player: AudioStreamPlayer = null
var _cache: Dictionary = {}
var _duck_timer: float = 0.0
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
	print("[Radio] ready stations=%d" % STATIONS.size())
	if _station >= 0 and not _muted and not _player.playing:
		_play_clip(_clip_idx) # station was set before _ready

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
	_button.text = "راديو [R]"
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
	_apply_station(true)

func set_station(idx: int, show_banner: bool = true) -> void:
	_station = clampi(idx, -1, STATIONS.size() - 1)
	_apply_station(show_banner)

func _apply_station(show_banner: bool) -> void:
	_clip_idx = 0
	if _player == null:
		return # _ready will start playback
	if _station < 0:
		_player.stop()
		if show_banner:
			_show_banner("الراديو — إيقاف")
		print("[Radio] off")
		return
	if show_banner:
		_show_banner(String(STATIONS[_station]["name"]))
	print("[Radio] station=%d name=%s" % [_station, String(STATIONS[_station]["name"])])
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
	_player.volume_db = _target_db()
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
	var path := RADIO_DIR + clip_name + ".ogg"
	var s: AudioStream = null
	var imported := "res://.godot/imported/%s.ogg-%s.oggvorbisstr" % [
		clip_name, path.md5_text()]
	if FileAccess.file_exists(imported):
		s = load(path) as AudioStream
	if s == null and FileAccess.file_exists(path):
		s = AudioStreamOggVorbis.load_from_file(path)
	if s != null:
		_cache[clip_name] = s
	return s

# ------------------------------------------------------------------ levels
func duck(seconds: float = 1.2) -> void:
	_duck_timer = maxf(_duck_timer, seconds)

func set_muted(m: bool) -> void:
	_muted = m
	if m:
		_player.stop()
	elif _station >= 0 and not _player.playing:
		_play_clip(_clip_idx)

func _target_db() -> float:
	if _station < 0:
		return -60.0
	var clips: Array = STATIONS[_station]["clips"]
	var base: float = JINGLE_DB if String(clips[_clip_idx]) == "radio_jingle" \
			else float(STATIONS[_station]["db"])
	return base + (DUCK_DB if _duck_timer > 0.0 else 0.0)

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
	if _duck_timer > 0.0:
		_duck_timer -= delta
	if _player != null and _player.playing:
		_player.volume_db = move_toward(
			_player.volume_db, _target_db(), 30.0 * delta)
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
	}
