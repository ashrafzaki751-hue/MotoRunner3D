extends Node3D
## FIX WS-C — professional cinematic intro / promo (Ashraf: the
## intro/promo was unprofessional; "where are the weapons").
##
## A 16 s in-world camera sweep over the streamed spawn district
## (Financial avenue -> Atlanta signature tower -> first-job giver
## -> red GUN SHOP -> hero showcase in his original look), ending
## exactly behind the hero at spawn so gameplay starts seamlessly
## with the IntroGuide next-goal pill. Letterbox bars, Bebas title
## treatment, feature beats, progress dots and a big touch SKIP.
## SFX/ambience only (GameAudio play_stinger/play_passby/play_ui) —
## no music, ever. Shows on first Start, replayable from the main
## menu (WATCH INTRO); MOTO_INTRO=force|0 overrides for harnesses.
## One Camera3D + one CanvasLayer; no textures, no downloads.

signal finished

const SAVE_PATH := "user://cinematic_intro.cfg"
const DURATION := 16.0
const SPAWN := Vector3(561.0, 0.5, -176.0)
const SHOP := Vector3(568.5, 0.0, -158.0)
const GOLD := Color(1.0, 0.80, 0.22)
const RED := Color(1.0, 0.42, 0.32)

# [t, cam_pos, look_at, fov] — all inside the 5x5 streamed cells
# around spawn, so nothing pops in during the sweep.
const KEYS := [
	[0.0, Vector3(520, 34, -108), Vector3(625, 34, -140), 55.0],
	[4.0, Vector3(540, 16, -138), Vector3(620, 26, -148), 57.0],
	[7.0, Vector3(547, 6.5, -208), Vector3(566, 2.0, -190), 60.0],
	[10.0, Vector3(550, 4.5, -138), Vector3(568, 2.2, -158), 60.0],
	[12.5, Vector3(557.6, 1.9, -181.6), Vector3(561, 1.25, -176), 58.0],
	[14.5, Vector3(565.2, 2.1, -179.5), Vector3(561, 1.25, -176), 58.0],
	[16.0, Vector3(561, 2.6, -170.2), Vector3(561, 1.3, -182), 62.0],
]
# [t_start, kicker, headline]
const BEATS := [
	[0.0, "OPEN CITY  •  ADVENTURES BY THE SEA", "MOTO RUNNER 3D"],
	[4.2, "FINANCIAL DISTRICT — ATLANTA TOWER", "OWN THE CITY"],
	[7.2, "★ FIRST JOB AHEAD — 16 m", "TAKE JOBS  •  EARN CASH"],
	[10.2, "🔫 PISTOL READY  •  RED GUN SHOP BEHIND SPAWN", "BUY STRONGER WEAPONS"],
	[12.7, "RIDE  •  FIGHT  •  EXPLORE THE CORNICHE", "YOUR CITY. YOUR RULES."],
]

var _hero: Node3D = null
var _cam: Camera3D = null
var _playing: bool = false
var _t: float = 0.0
var _beat: int = -1
var _layer: CanvasLayer = null
var _bar_top: ColorRect = null
var _bar_bot: ColorRect = null
var _fade: ColorRect = null
var _kicker: Label = null
var _headline: Label = null
var _skip_btn: Button = null
var _dots: Label = null
var _prev_cam: Camera3D = null

static func should_play() -> bool:
	var env := OS.get_environment("MOTO_INTRO")
	if env == "force":
		return true
	if env == "0":
		return false
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK and bool(cfg.get_value("intro", "seen", false)):
		return false
	return true

func setup(hero: Node3D) -> void:
	_hero = hero
	add_to_group("cinematic_intro")
	_cam = Camera3D.new()
	_cam.name = "IntroCamera"
	_cam.far = 900.0
	_cam.near = 0.08
	add_child(_cam)
	_build_ui()

func is_playing() -> bool:
	return _playing

func intro_debug() -> Dictionary:
	return {"playing": _playing, "t": _t, "beat": _beat,
		"headline": _headline.text if _headline else ""}

func play() -> void:
	if _playing:
		return
	_playing = true
	_t = 0.0
	_beat = -1
	_prev_cam = get_viewport().get_camera_3d()
	_cam.current = true
	_layer.visible = true
	_skip_btn.visible = true
	if _hero and "control_enabled" in _hero:
		_hero.set("control_enabled", false)
	_apply_key(0.0)
	_sfx("stinger")

func skip() -> void:
	if _playing:
		_finish(true)

func _finish(skipped: bool) -> void:
	_playing = false
	_layer.visible = false
	# Hand the view back to the hero camera (it re-owns its transform
	# every frame; making it current again is the seamless cut).
	var hero_cam := _hero.get("camera") as Camera3D if _hero else null
	if hero_cam != null:
		hero_cam.current = true
	elif _prev_cam != null and is_instance_valid(_prev_cam):
		_prev_cam.current = true
	_cam.current = false
	var cfg := ConfigFile.new()
	cfg.set_value("intro", "seen", true)
	cfg.save(SAVE_PATH)
	# Starter weapon in hand from second one: the pistol was always
	# unlocked but fists were selected, so weapons read as absent.
	var director := get_tree().get_first_node_in_group("gameplay_director")
	if director != null and director.has_method("select_weapon") \
			and int(director.call("current_weapon")) == 0:
		director.call("select_weapon", 1)
	_sfx("ui")
	print("[Intro] finished skipped=", skipped)
	finished.emit()

func _process(delta: float) -> void:
	if not _playing:
		return
	_t += delta
	if _t >= DURATION:
		_finish(false)
		return
	_apply_key(_t)
	# Letterbox in over 0.8 s, out over the last 1.2 s.
	var bar := clampf(_t / 0.8, 0.0, 1.0)
	bar = minf(bar, clampf((DURATION - _t) / 1.2, 0.0, 1.0))
	var vp := get_viewport().get_visible_rect().size
	var bh := vp.y * 0.11 * bar
	_bar_top.size = Vector2(vp.x, bh)
	_bar_bot.position = Vector2(0, vp.y - bh)
	_bar_bot.size = Vector2(vp.x, bh)
	# Fade from black at the head, dip to black at the tail cut.
	var fade_a := clampf(1.0 - _t / 0.9, 0.0, 1.0)
	fade_a = maxf(fade_a, clampf((_t - (DURATION - 0.7)) / 0.7, 0.0, 1.0))
	_fade.color = Color(0, 0, 0, fade_a)
	# Beat text.
	var b := 0
	for i in range(BEATS.size()):
		if _t >= float(BEATS[i][0]):
			b = i
	if b != _beat:
		_beat = b
		_kicker.text = str(BEATS[b][1])
		_headline.text = str(BEATS[b][2])
		_headline.add_theme_color_override("font_color",
			RED if b == 3 else (GOLD if b == 2 else Color.WHITE))
		_dots.text = ""
		for i in range(BEATS.size()):
			_dots.text += "● " if i == b else "○ "
		if b > 0:
			_sfx("passby")
	# Headline settles in (scale + fade) each beat.
	var bt := _t - float(BEATS[_beat][0])
	var k := clampf(bt / 0.7, 0.0, 1.0)
	var e := 1.0 - pow(1.0 - k, 3.0)
	_headline.modulate.a = e
	_kicker.modulate.a = e
	_headline.pivot_offset = _headline.size * 0.5
	_headline.scale = Vector2.ONE * lerpf(1.06, 1.0, e)

func _apply_key(t: float) -> void:
	var i := 0
	while i < KEYS.size() - 2 and t > float(KEYS[i + 1][0]):
		i += 1
	var a: Array = KEYS[i]
	var b: Array = KEYS[i + 1]
	var span := maxf(float(b[0]) - float(a[0]), 0.001)
	var k := clampf((t - float(a[0])) / span, 0.0, 1.0)
	k = k * k * (3.0 - 2.0 * k) # smoothstep: ease in/out per leg
	_cam.global_position = (a[1] as Vector3).lerp(b[1], k)
	var look: Vector3 = (a[2] as Vector3).lerp(b[2], k)
	if _cam.global_position.distance_squared_to(look) > 0.01:
		_cam.look_at(look, Vector3.UP)
	_cam.fov = lerpf(float(a[3]), float(b[3]), k)

func _sfx(kind: String) -> void:
	var audio := get_tree().root.find_child("GameAudio", true, false)
	if audio == null:
		return
	match kind:
		"stinger":
			if audio.has_method("play_stinger"):
				audio.call("play_stinger", true)
		"passby":
			if audio.has_method("play_passby"):
				audio.call("play_passby")
		"ui":
			if audio.has_method("play_ui"):
				audio.call("play_ui", "confirm")

func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.name = "CinematicIntroLayer"
	_layer.layer = 60 # above HUD/menu, below nothing interactive
	_layer.visible = false
	add_child(_layer)
	_bar_top = ColorRect.new()
	_bar_top.color = Color(0, 0, 0, 1)
	_bar_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_bar_top)
	_bar_bot = ColorRect.new()
	_bar_bot.color = Color(0, 0, 0, 1)
	_bar_bot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_bar_bot)
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 1)
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_fade)
	var title_font: Font = null
	if ResourceLoader.exists("res://Assets/UI/BebasNeue-Regular.ttf"):
		title_font = load("res://Assets/UI/BebasNeue-Regular.ttf")
	_kicker = _label(19, GOLD, title_font)
	_kicker.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_kicker.offset_left = -620
	_kicker.offset_right = 620
	_kicker.offset_top = -168
	_kicker.offset_bottom = -140
	_headline = _label(64, Color.WHITE, title_font)
	_headline.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_headline.offset_left = -620
	_headline.offset_right = 620
	_headline.offset_top = -142
	_headline.offset_bottom = -72
	# Gold rule under the headline.
	var rule := ColorRect.new()
	rule.color = GOLD
	rule.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	rule.offset_left = -150
	rule.offset_right = 150
	rule.offset_top = -70
	rule.offset_bottom = -66
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(rule)
	_dots = _label(15, Color(1, 1, 1, 0.85), null)
	_dots.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_dots.offset_left = -120
	_dots.offset_right = 120
	_dots.offset_top = -58
	_dots.offset_bottom = -34
	_skip_btn = Button.new()
	_skip_btn.name = "IntroSkipBtn"
	_skip_btn.text = "SKIP  ▶▶"
	_skip_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_skip_btn.offset_left = -196
	_skip_btn.offset_right = -28
	_skip_btn.offset_top = -84
	_skip_btn.offset_bottom = -28
	_skip_btn.custom_minimum_size = Vector2(168, 56)
	_skip_btn.add_theme_font_size_override("font_size", 20)
	_skip_btn.add_theme_color_override("font_color", Color.WHITE)
	_skip_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	_skip_btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	for state_name in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.04, 0.07, 0.12, 0.72 if state_name == "normal" else 0.92)
		sb.border_color = GOLD
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(999)
		_skip_btn.add_theme_stylebox_override(state_name, sb)
	_skip_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_skip_btn.focus_mode = Control.FOCUS_NONE
	_skip_btn.pressed.connect(skip)
	_layer.add_child(_skip_btn)

func _label(size: int, col: Color, font: Font) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	if font:
		l.add_theme_font_override("font", font)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(l)
	return l
