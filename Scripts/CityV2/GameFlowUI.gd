class_name GameFlowUI
extends Control

## Unified Main Menu, Pause Menu, Settings Menu, Garage & Shop Menu, Jail Overlay & Save/Load System.
##
## Program 4 / Phase F (restart flow, Ashraf: «   
##             
## »): Arabic main/pause/game-over screens with a real
## in-process restart — no game close needed. Wasted/busted raise
## show_game_over() (called by GameplayDirector, group
## "gameplay_director") with   /  /  ;
## restart resets run state via director.reset_run_state() (collectible
## progress KEPT, GTA-style) and warps hero+bike back to spawn through
## TeleportService. Pause = Esc or the touch «» button. Settings
## quality options belong to another phase: the pause/settings buttons
## emit settings_requested and delegate to a "settings_ui" group node
## (open_settings) when one exists, else open the built-in panel.

signal settings_requested
signal restart_requested

const CinematicIntroScript := preload("res://Scripts/Gameplay/CinematicIntro.gd")
const SAVE_PATH := "user://moto_city_save.json"
const SETTINGS_PATH := "user://moto_settings.cfg"

var _hero: Node3D = null
var _bike: Node3D = null
var _hero_state: Node = null
var _svc_mgr: Node = null
var _crime_sys: Node = null
var _atm_sys: Node = null
var _touch_ui: Control = null

var _main_menu: PanelContainer
# Polish item 1 (slow start): loading overlay shown from setup() until
# CoastalTestRoot reports the staged boot complete. Before this, the
# player stared at a frozen/black window for the whole synchronous
# startup cascade and the menu only appeared at the very end.
var _loading_overlay: ColorRect = null
var _loading_bar: ProgressBar = null
var _loading_lbl: Label = null
var _loading_done: bool = false
# Polish2 item6: professional loading screen — rotating full-bleed
# screenshots captured from the real game (Assets/UI/LoadingScreens),
# crossfade + slow zoom, title, real staged-boot progress, Arabic tips.
# [path, caption_ar, caption_en] — Program 7 bilingual loading screen.
const LOADING_SHOTS: Array = [
	["res://Assets/UI/LoadingScreens/load_financial_atlanta.jpg", "", "Financial District — Atlanta Tower"],
	["res://Assets/UI/LoadingScreens/load_corniche_hotels.jpg", "", "The Corniche — Hotel Row"],
	["res://Assets/UI/LoadingScreens/load_hero_bike.jpg", "", "The Hero & His Bike"],
	["res://Assets/UI/LoadingScreens/load_marina_yachts.jpg", "", "The Marina & Yachts"],
	["res://Assets/UI/LoadingScreens/load_downtown.jpg", "", "Downtown"],
	["res://Assets/UI/LoadingScreens/load_promenade.jpg", "", "The Seaside Promenade"],
]
# [tip_en, tip_ar]
const LOADING_TIPS: Array = [
	["Tip: Your PISTOL is ready - tap WEAPON to swap, FIRE to shoot", ""],
	["Tip: The red GUN SHOP beam behind spawn sells Bat 100 / SMG 450 / Shotgun 600 CR", ""],
	["Tip: Drag the left stick to move, tap INTERACT to talk", ""],
	["Tip: Follow the gold star to earn cash", ""],
	["Tip: Tap Map, then tap a marker for a GPS route", ""],
	["Tip: The red GUN SHOP sells stronger weapons", ""],
	["Tip: Hold RUN to sprint, tap WEAPON to swap guns", ""],
	["Tip: Coloured zones are gang turf — crime brings police", ""],
]
var _load_img_a: TextureRect = null
var _load_img_b: TextureRect = null
var _load_caption: Label = null
var _load_subtitle: Label = null
var _i18n: Array = [] # [{node, en, ar}] relabelled by refresh()
var _lang_btn: Button = null
var _game_over_penalty: String = ""
var _game_over_stats_data: Dictionary = {}
var _load_tip: Label = null
var _load_pct: Label = null
var _load_idx: int = 0
var _load_timer: float = 0.0
var _load_last_ms: int = 0
var _load_fade: float = 1.0
var _load_textures: Array = []
var _pause_menu: PanelContainer
var _settings_menu: PanelContainer
var _shop_menu: PanelContainer
var _jail_overlay: PanelContainer
var _jail_lbl: Label
var _shop_cash_lbl: Label

var _return_to_main: bool = true
var game_started: bool = false
var is_paused: bool = false

# Phase F: spawn capture (hero/bike transforms at setup = authored
# spawn) + game-over screen + touch pause button.
var _spawn_pos := Vector3(561.0, 0.5, -176.0)
var _spawn_yaw: float = 0.0
var _bike_spawn_transform := Transform3D.IDENTITY
var _game_over_menu: PanelContainer = null
var _game_over_dim: ColorRect = null
var _game_over_title: Label = null
var _game_over_stats: Label = null
var _game_over_kind: String = ""
var _touch_pause_btn: Button = null
var _continue_btn: Button = null
var _restarting: bool = false
# P10-2C menu backdrop (one real in-game shot, freed in gameplay),
# toast, photo capture, autosave arming.
var _menu_bg: TextureRect = null
var _menu_bg_tex: Texture2D = null
var _toast_lbl: Label = null
var _toast_t: float = 0.0
var _toast_pending: String = "" # SHOOTFIX WS-A: held over a fight
var _toast_combat_t: float = 0.0
var _photo_busy: bool = false
var _autosave_t: float = 90.0
var _autosave_armed: bool = false
var _cash_at_enter: int = -1
var _settings_btns: Dictionary = {}
var _menu_hidden_layers: Array[CanvasLayer] = []
# FIX WS-C cinematic intro: armed by Start/Continue/WATCH INTRO,
# played once before gameplay control is handed over.
var _intro: Node3D = null
var _intro_armed: bool = false
var _equip_starter: bool = false
var _menu_hide_t: float = 0.0

# Upgrades
var upgrade_speed_lv: int = 0
var upgrade_armor_lv: int = 0
var upgrade_fuel_lv: int = 0

func setup(p_hero: Node3D, p_bike: Node3D, p_state: Node, p_svc: Node, p_crime: Node, p_atm: Node, p_touch: Control, auto_start: bool = false) -> void:
	_hero = p_hero
	_bike = p_bike
	_hero_state = p_state
	_svc_mgr = p_svc
	_crime_sys = p_crime
	_atm_sys = p_atm
	_touch_ui = p_touch

	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT) # polish item 1: anchors alone left this rect tiny at top-left, so menus/loading never centred
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("game_flow_ui") # Phase F: GameplayDirector game-over calls
	add_to_group("localization_changed") # Program 7: live EN/AR relabel
	Localization.ensure_loaded()
	z_index = 50 # above HUD + TeleportService fade (wasted warp)
	if _hero:
		_spawn_pos = _hero.global_position
		if "_cam_yaw" in _hero:
			_spawn_yaw = float(_hero.get("_cam_yaw"))
	if _bike:
		_bike_spawn_transform = _bike.global_transform

	_build_menus()
	_build_touch_pause_btn()
	_intro = CinematicIntroScript.new()
	_intro.name = "CinematicIntro"
	if _hero and _hero.get_parent():
		_hero.get_parent().add_child(_intro)
	else:
		add_child(_intro)
	_intro.call("setup", _hero)
	_intro.connect("finished", _on_intro_finished)
	_load_settings()

	if auto_start:
		_loading_done = true
		start_new_game()
	else:
		show_loading()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if _game_over_menu != null and _game_over_menu.visible:
			get_viewport().set_input_as_handled() # choose a button first
			return
		if _settings_menu != null and _settings_menu.visible:
			_settings_menu.visible = false
			if _return_to_main: _main_menu.visible = true
			else: _pause_menu.visible = true
			get_viewport().set_input_as_handled()
			return
		if _shop_menu != null and _shop_menu.visible:
			_shop_menu.visible = false
			if _return_to_main: _main_menu.visible = true
			else: _pause_menu.visible = true
			get_viewport().set_input_as_handled()
			return
		if game_started:
			toggle_pause()
			get_viewport().set_input_as_handled()

## SHOOTFIX WS-A: flow toasts wait out combat (aiming / just
## fired + linger), held not dropped, mirroring ProfessionalHUD.
func _toast_combat(_delta: float) -> bool:
	var fighting := false
	var d := _director() if is_inside_tree() else null
	if d != null:
		if d.has_method("is_aiming_weapon") \
				and bool(d.call("is_aiming_weapon")):
			fighting = true
		elif float(d.get("_aim_hold_t")) > 0.0:
			fighting = true
	if fighting:
		_toast_combat_t = 2.5
	else:
		_toast_combat_t = maxf(_toast_combat_t - _delta, 0.0)
	return _toast_combat_t > 0.0

func _process(_delta: float) -> void:
	var toast_fight := _toast_combat(_delta)
	if _toast_pending != "" and not toast_fight:
		var held := _toast_pending
		_toast_pending = ""
		show_toast(held)
	if _toast_t > 0.0 and not toast_fight:
		_toast_t -= _delta
		if _toast_lbl:
			_toast_lbl.modulate.a = clampf(_toast_t / 0.6, 0.0, 1.0)
			_toast_lbl.visible = _toast_t > 0.0
	_autosave_tick(_delta)
	# HUD layers built after the menu first shows (boot order) must
	# not pop over it; re-hide twice a second while in menu/loading.
	if not game_started:
		_menu_hide_t -= _delta
		if _menu_hide_t <= 0.0:
			_menu_hide_t = 0.5
			_set_menu_hud_hidden(true)
	if _loading_overlay != null and _loading_overlay.visible and _load_textures.size() > 1:
		var _now_ms := Time.get_ticks_msec()
		var _wall_dt := float(_now_ms - _load_last_ms) / 1000.0 if _load_last_ms > 0 else _delta
		_load_last_ms = _now_ms
		_load_timer += _wall_dt
		_delta = minf(_wall_dt, 0.25)
		# slow zoom on the visible image
		var zoom := 1.0 + 0.05 * clampf(_load_timer / 4.0, 0.0, 1.0)
		for img in [_load_img_a, _load_img_b]:
			if img != null:
				img.pivot_offset = img.size * 0.5
				img.scale = Vector2.ONE * zoom
		if _load_fade < 1.0:
			_load_fade = clampf(_load_fade + _delta / 0.8, 0.0, 1.0)
			if _load_img_b:
				_load_img_b.modulate.a = _load_fade
			if _load_fade >= 1.0 and _load_img_a and _load_img_b:
				_load_img_a.texture = _load_img_b.texture
				_load_img_b.modulate.a = 0.0
		elif _load_timer >= 4.0:
			_load_timer = 0.0
			_load_idx = (_load_idx + 1) % _load_textures.size()
			if _load_img_b:
				_load_img_b.texture = _load_textures[_load_idx]
				_load_img_b.modulate.a = 0.0
			_load_fade = 0.0
			if _load_caption:
				_load_caption.text = Localization.t(
					str(LOADING_SHOTS[_load_idx][2]), str(LOADING_SHOTS[_load_idx][1]))
			if _load_tip:
				var tip: Array = LOADING_TIPS[_load_idx % LOADING_TIPS.size()]
				_load_tip.text = Localization.t(str(tip[0]), str(tip[1]))
	if _crime_sys and "is_jailed" in _crime_sys and _crime_sys.is_jailed \
			and not (_game_over_menu != null and _game_over_menu.visible):
		_jail_overlay.visible = true
		_jail_lbl.text = Localization.t(
			"In jail\nReleased in: %.1f s\nFine paid: %d CR",
			": %.1f : %d CR") % [maxf(_crime_sys.jail_timer, 0.0), _crime_sys.jail_fine]
	elif _jail_overlay:
		_jail_overlay.visible = false

var _center_box: CenterContainer

func _make_panel(w: float, h: float) -> PanelContainer:
	if _center_box == null:
		_center_box = CenterContainer.new()
		_center_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_center_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_center_box)
	var p := PanelContainer.new()
	# P10 WS2: panels must fit a phone in portrait too (440 px wide
	# overflowed narrow screens, pushing Restart off-screen).
	p.set_meta("want_size", Vector2(w, h))
	p.custom_minimum_size = _fit_panel_size(w, h)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.08, 0.14, 0.94)
	sb.border_color = Color(0.25, 0.65, 0.98, 0.85)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(20)
	p.add_theme_stylebox_override("panel", sb)
	_center_box.add_child(p)
	return p

func _fit_panel_size(w: float, h: float) -> Vector2:
	var vp := get_viewport().get_visible_rect().size
	return Vector2(minf(w, vp.x * 0.94), minf(h, vp.y * 0.92))

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _center_box != null:
		for p in _center_box.get_children():
			if p is PanelContainer and p.has_meta("want_size"):
				var want: Vector2 = p.get_meta("want_size")
				(p as PanelContainer).custom_minimum_size = \
					_fit_panel_size(want.x, want.y)

func _menu_label(parent: Node, text_en: String, size: int,
		color: Color = Color.WHITE, text_ar: String = "") -> Label:
	var l := Label.new()
	l.text = Localization.t(text_en, text_ar if text_ar != "" else text_en)
	if text_ar != "":
		_i18n.append({"node": l, "en": text_en, "ar": text_ar})
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	parent.add_child(l)
	return l

func _build_menus() -> void:
	# Game-over dim backdrop (below the centre box, above the game).
	_game_over_dim = ColorRect.new()
	_game_over_dim.color = Color(0.01, 0.02, 0.05, 0.62)
	_game_over_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_game_over_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_game_over_dim.visible = false
	add_child(_game_over_dim)
	# 1. Main Menu (Phase F: Arabic, Continue only when a save exists,
	# controls list).
	_main_menu = _make_panel(440, 470)
	var mv := VBoxContainer.new(); mv.add_theme_constant_override("separation", 10)
	_main_menu.add_child(mv)
	var _title_lbl := _menu_label(mv, "MOTO RUNNER 3D", 46, Color.WHITE)
	if ResourceLoader.exists("res://Assets/UI/BebasNeue-Regular.ttf"):
		_title_lbl.add_theme_font_override("font",
			load("res://Assets/UI/BebasNeue-Regular.ttf"))
	_menu_label(mv, "OPEN CITY  •  ADVENTURES BY THE SEA", 15, Color(1.0, 0.80, 0.22))
	_menu_label(mv, "★ Jobs   🔫 Gun Shop   🏍 Ride   🌊 Corniche", 15, Color(0.85, 0.92, 1.0))
	# P10-2C fast start: CONTINUE is the first, biggest button when a
	# save exists (unified or legacy); START is the fresh-run path.
	_continue_btn = _add_menu_btn(mv, "▶  CONTINUE",
		func(): continue_saved_game(), "")
	_continue_btn.custom_minimum_size.y = 64
	_continue_btn.add_theme_font_size_override("font_size", 22)
	var _start_btn := _add_menu_btn(mv, "▶  START — YOUR CITY AWAITS", func(): start_new_game(), "Start Game")
	_start_btn.custom_minimum_size.y = 64
	_start_btn.add_theme_font_size_override("font_size", 21)
	_add_menu_btn(mv, "🎬  Watch Intro", func(): _watch_intro(), "")
	_add_menu_btn(mv, "Garage & Shop", func(): _return_to_main = true; _open_shop(),
		"")
	_add_menu_btn(mv, "Settings", func(): _return_to_main = true; _open_settings(),
		"")
	_add_menu_btn(mv, "Quit", func(): get_tree().quit(), "")
	_menu_label(mv, "🔫 Pistol ready at spawn — red GUN SHOP beam sells stronger weapons\nLeft stick move • INTERACT talk • Map = GPS • WEAPON swap gun",
		14, Color(0.85, 0.90, 0.98), "")

	# 2. Pause Menu (Phase F: resume / restart / settings hook / quit).
	_pause_menu = _make_panel(400, 560)
	_pause_menu.visible = false
	var pv := VBoxContainer.new(); pv.add_theme_constant_override("separation", 8)
	_pause_menu.add_child(pv)
	_menu_label(pv, "Paused", 26, Color(0.55, 0.80, 1.0), "")
	_add_menu_btn(pv, "Resume", func(): toggle_pause(), "")
	_add_menu_btn(pv, "Restart from Beginning", func(): restart_game(),
		"")
	_add_menu_btn(pv, "Save Progress", func(): save_progress_now(), "")
	_add_menu_btn(pv, "📷 Photo (clean shot)", func():
		toggle_pause()
		take_photo(), "")
	_add_menu_btn(pv, "Garage & Shop", func(): _return_to_main = false; _open_shop(),
		"")
	_add_menu_btn(pv, "Settings & Quality",
		func(): _return_to_main = false; _open_settings(), "")
	_add_menu_btn(pv, "Main Menu", func(): quit_to_menu(), "")

	# 3. Settings Menu (built-in fallback; a future quality-settings
	# phase can take over via the "settings_ui" group — see
	# _open_settings).
	_settings_menu = _make_panel(440, 580)
	_settings_menu.visible = false
	var sv := VBoxContainer.new(); sv.add_theme_constant_override("separation", 8)
	_settings_menu.add_child(sv)
	_menu_label(sv, "Settings", 24, Color(0.55, 0.80, 1.0), "")
	# P10-2C compact touch settings: quality tiers go through
	# SettingsSystem (render scale + shadows + density), not the old
	# render-scale-only buttons that fought it. One tap cycles.
	_settings_btns["quality"] = _add_menu_btn(sv, "Quality: Medium",
		func(): _cycle_quality(), "")
	_settings_btns["auto"] = _add_menu_btn(sv, "Auto Quality: Off",
		func(): _toggle_auto_quality(), "")
	_settings_btns["touch_size"] = _add_menu_btn(sv, "Touch Buttons: Normal",
		func(): _cycle_touch("size"), "")
	_settings_btns["touch_opacity"] = _add_menu_btn(sv, "Touch Opacity: Normal",
		func(): _cycle_touch("opacity"), "")
	_settings_btns["touch_swap"] = _add_menu_btn(sv, "Touch Layout: Normal",
		func(): _cycle_touch("swap"), "")
	_settings_btns["sound"] = _add_menu_btn(sv, "Sound: On",
		func(): _toggle_sound(), "")
	_settings_btns["sens"] = _add_menu_btn(sv, "Camera Sensitivity: Normal",
		func(): _cycle_sens(), "")
	_add_menu_btn(sv, "Back", func():
		_save_settings()
		_settings_menu.visible = false
		if _return_to_main: _main_menu.visible = true
		else: _pause_menu.visible = true
	, "")

	# 4. Garage & Shop Menu
	_shop_menu = _make_panel(460, 420)
	_shop_menu.visible = false
	var gv := VBoxContainer.new(); gv.add_theme_constant_override("separation", 8)
	_shop_menu.add_child(gv)
	_menu_label(gv, "Garage & Gun Shop", 22, Color(0.55, 0.80, 1.0),
		"")
	_shop_cash_lbl = Label.new(); _shop_cash_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gv.add_child(_shop_cash_lbl)
	_add_menu_btn(gv, "Engine Tuning (+12% bike speed) - 300 CR",
		func(): _buy_upgrade("speed", 300), "(+12% ) - 300 CR")
	_add_menu_btn(gv, "Bigger Fuel Tank (-25% consumption) - 200 CR",
		func(): _buy_upgrade("fuel", 200), "(-25% ) - 200 CR")
	_add_menu_btn(gv, "Buy/Refill Pistol Ammo - 150 CR",
		func(): _buy_weapon(1, 150), "150 CR")
	_add_menu_btn(gv, "Buy/Refill SMG Ammo - 450 CR",
		func(): _buy_weapon(2, 450), "450 CR")
	_add_menu_btn(gv, "Buy/Refill Shotgun Ammo - 600 CR",
		func(): _buy_weapon(3, 600), "600 CR")
	_add_menu_btn(gv, "Back", func():
		_shop_menu.visible = false
		if _return_to_main: _main_menu.visible = true
		else: _pause_menu.visible = true
	, "")

	# 5. Jail Overlay
	_jail_overlay = _make_panel(340, 150)
	_jail_overlay.visible = false
	_jail_lbl = Label.new()
	_jail_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_jail_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_jail_lbl.add_theme_font_size_override("font_size", 18)
	_jail_overlay.add_child(_jail_lbl)

	# 6. Game-over screen (Phase F): wasted / busted with run stats and
	# restart / continue / main-menu choices. Shown by
	# GameplayDirector through show_game_over(); tree pauses behind it.
	_game_over_menu = _make_panel(440, 440)
	_game_over_menu.visible = false
	var ov := VBoxContainer.new(); ov.add_theme_constant_override("separation", 12)
	_game_over_menu.add_child(ov)
	_game_over_title = _menu_label(ov, "Wasted", 40, Color(1.0, 0.35, 0.30),
		"Wasted")
	_game_over_stats = _menu_label(ov, "", 18, Color(0.90, 0.94, 1.0))
	_add_menu_btn(ov, "Restart from Beginning", func(): restart_game(),
		"")
	_add_menu_btn(ov, "Continue", func(): _on_game_over_continue(), "")
	_add_menu_btn(ov, "Main Menu", func(): quit_to_menu(), "")
	_menu_label(ov, "Restarting resets cash, weapons and missions,\nbut the golden objectives you collected stay with you",
		13, Color(0.70, 0.78, 0.90),
		"")

func _add_menu_btn(parent: Node, text_en: String, cb: Callable,
		text_ar: String = "") -> Button:
	var b := Button.new()
	b.text = Localization.t(text_en, text_ar if text_ar != "" else text_en)
	if text_ar != "":
		_i18n.append({"node": b, "en": text_en, "ar": text_ar})
	b.custom_minimum_size.y = 52 # P10 WS2: finger-sized touch target
	b.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	b.add_theme_font_size_override("font_size", 18)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

# Phase F touch pause button (below the Phase D map button, top-left).
# Visible only while a run is live; on desktop Esc does the same job.
func _build_touch_pause_btn() -> void:
	_touch_pause_btn = Button.new()
	_touch_pause_btn.name = "TouchPauseBtn"
	_touch_pause_btn.text = Localization.t("Pause", "Pause")
	# WS2: small translucent pill beside Map, under the minimap.
	_touch_pause_btn.position = Vector2(84, 242)
	_touch_pause_btn.custom_minimum_size = Vector2(64, 30)
	_touch_pause_btn.size = Vector2(64, 30)
	# PROF17 wsB: Map/Pause must READ at phone size (R16 frames:
	# both washed out at a0.42) -- near-full alpha, darker pill,
	# outlined label. Size/centre unchanged (arbiter places it).
	_touch_pause_btn.modulate.a = 0.92
	_touch_pause_btn.add_theme_font_size_override("font_size", 13)
	_touch_pause_btn.add_theme_color_override("font_color", Color.WHITE)
	_touch_pause_btn.add_theme_color_override("font_outline_color",
		Color(0.02, 0.03, 0.05, 0.65))
	_touch_pause_btn.add_theme_constant_override("outline_size", 4)
	_touch_pause_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	_touch_pause_btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	for state_name in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.06, 0.08, 0.12, 0.66 if state_name == "normal" else 0.82)
		sb.border_color = Color(1, 1, 1, 0.45)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(999)
		sb.anti_aliasing = true
		_touch_pause_btn.add_theme_stylebox_override(state_name, sb)
	_touch_pause_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_touch_pause_btn.focus_mode = Control.FOCUS_NONE
	_touch_pause_btn.visible = false
	_touch_pause_btn.pressed.connect(func():
		if game_started and not (_game_over_menu and _game_over_menu.visible):
			toggle_pause()
	)
	add_child(_touch_pause_btn)

func _sync_touch_pause_btn() -> void:
	if _touch_pause_btn:
		_touch_pause_btn.visible = game_started

func _load_shot_texture(path: String) -> Texture2D:
	var tex: Texture2D = load(path) as Texture2D
	if tex != null:
		return tex
	# Pre-import fallback (fresh checkout before the editor imports the
	# new JPEGs): decode the file directly.
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	if img != null:
		return ImageTexture.create_from_image(img)
	return null

func _build_loading_overlay() -> void:
	_loading_overlay = ColorRect.new()
	_loading_overlay.name = "LoadingOverlay"
	_loading_overlay.color = Color(0.02, 0.04, 0.08, 1.0)
	_loading_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_loading_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_loading_overlay)
	_load_textures.clear()
	for shot in LOADING_SHOTS:
		var t := _load_shot_texture(shot[0])
		if t != null:
			_load_textures.append(t)
	for which in range(2):
		var tr := TextureRect.new()
		tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if not _load_textures.is_empty():
			tr.texture = _load_textures[0]
		_loading_overlay.add_child(tr)
		if which == 0:
			_load_img_a = tr
		else:
			_load_img_b = tr
			tr.modulate.a = 0.0
	# Bottom gradient scrim for legibility.
	var grad := Gradient.new()
	grad.set_color(0, Color(0.0, 0.0, 0.0, 0.0))
	grad.set_color(1, Color(0.0, 0.0, 0.0, 0.82))
	var grad_tex := GradientTexture2D.new()
	grad_tex.gradient = grad
	grad_tex.fill_from = Vector2(0.5, 0.0)
	grad_tex.fill_to = Vector2(0.5, 1.0)
	var scrim := TextureRect.new()
	scrim.texture = grad_tex
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim.stretch_mode = TextureRect.STRETCH_SCALE
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_loading_overlay.add_child(scrim)
	var title_font: Font = null
	if ResourceLoader.exists("res://Assets/UI/BebasNeue-Regular.ttf"):
		title_font = load("res://Assets/UI/BebasNeue-Regular.ttf")
	# Title block, top-left.
	var title := Label.new()
	title.text = "MOTO RUNNER 3D"
	title.position = Vector2(48, 34)
	title.add_theme_font_size_override("font_size", 64)
	title.add_theme_color_override("font_color", Color(1, 1, 1))
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	title.add_theme_constant_override("shadow_offset_x", 3)
	title.add_theme_constant_override("shadow_offset_y", 3)
	if title_font:
		title.add_theme_font_override("font", title_font)
	_loading_overlay.add_child(title)
	var subtitle := Label.new()
	_load_subtitle = subtitle
	subtitle.text = Localization.t("OPEN CITY  •  CORNICHE  •  GUN SHOP  •  YOUR CITY, YOUR RULES",
		"")
	subtitle.position = Vector2(52, 108)
	subtitle.add_theme_font_size_override("font_size", 20)
	subtitle.add_theme_color_override("font_color", Color(0.85, 0.92, 1.0))
	subtitle.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	subtitle.add_theme_constant_override("shadow_offset_x", 2)
	subtitle.add_theme_constant_override("shadow_offset_y", 2)
	_loading_overlay.add_child(subtitle)
	_load_caption = Label.new()
	_load_caption.text = Localization.t(str(LOADING_SHOTS[0][2]),
		str(LOADING_SHOTS[0][1])) if not LOADING_SHOTS.is_empty() else ""
	_load_caption.position = Vector2(52, 140)
	_load_caption.size = Vector2(520, 30)
	_load_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_load_caption.add_theme_font_size_override("font_size", 18)
	_load_caption.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
	_load_caption.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_load_caption.add_theme_constant_override("shadow_offset_x", 2)
	_load_caption.add_theme_constant_override("shadow_offset_y", 2)
	_loading_overlay.add_child(_load_caption)
	# Bottom block: tip, status + percent, progress bar (centred column).
	var bottom := VBoxContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_left = 190
	bottom.offset_right = -190
	bottom.offset_top = -150
	bottom.offset_bottom = -36
	bottom.add_theme_constant_override("separation", 8)
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_loading_overlay.add_child(bottom)
	_load_tip = Label.new()
	_load_tip.text = Localization.t(str(LOADING_TIPS[0][0]), str(LOADING_TIPS[0][1]))
	_load_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_load_tip.add_theme_font_size_override("font_size", 17)
	_load_tip.add_theme_color_override("font_color", Color(1.0, 0.90, 0.55))
	_load_tip.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	_load_tip.add_theme_constant_override("shadow_offset_x", 2)
	_load_tip.add_theme_constant_override("shadow_offset_y", 2)
	bottom.add_child(_load_tip)
	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 12)
	bottom.add_child(status_row)
	_loading_lbl = Label.new()
	_loading_lbl.text = Localization.t("Loading city...", "Loading city...")
	_loading_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_loading_lbl.add_theme_font_size_override("font_size", 17)
	_loading_lbl.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	status_row.add_child(_loading_lbl)
	_load_pct = Label.new()
	_load_pct.text = "0%"
	_load_pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_load_pct.add_theme_font_size_override("font_size", 17)
	_load_pct.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	status_row.add_child(_load_pct)
	_loading_bar = ProgressBar.new()
	_loading_bar.custom_minimum_size = Vector2(0, 14)
	_loading_bar.min_value = 0.0
	_loading_bar.max_value = 100.0
	_loading_bar.value = 0.0
	_loading_bar.show_percentage = false
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(1, 1, 1, 0.22)
	bar_bg.set_corner_radius_all(7)
	var bar_fill := StyleBoxFlat.new()
	bar_fill.bg_color = Color(1.0, 0.72, 0.18, 1.0) # FIX WS-C gold title treatment
	bar_fill.set_corner_radius_all(7)
	_loading_bar.add_theme_stylebox_override("background", bar_bg)
	_loading_bar.add_theme_stylebox_override("fill", bar_fill)
	bottom.add_child(_loading_bar)

## P10-2C: gameplay HUD (minimap pills, radio, jobs, ticker, intro)
## must not float over the menu/loading screens. Hide every other
## CanvasLayer; restore exactly those on entering gameplay. Pause
## and game-over keep the HUD (they are in-run screens).
func _set_menu_hud_hidden(hidden: bool) -> void:
	if hidden:
		var own: Node = self
		while own != null and not (own is CanvasLayer):
			own = own.get_parent()
		for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
			var layer := n as CanvasLayer
			# INTEGRATION FIX: never menu-hide/restore the cinematic
			# layer -- restoring it left the final intro beat + SKIP
			# stuck over gameplay after the intro finished.
			if layer.name == "CinematicIntroLayer":
				continue
			if layer != own and layer.visible \
					and not _menu_hidden_layers.has(layer):
				layer.visible = false
				_menu_hidden_layers.append(layer)
	else:
		for layer in _menu_hidden_layers:
			if is_instance_valid(layer):
				layer.visible = true
		_menu_hidden_layers.clear()

func show_loading() -> void:
	game_started = false
	is_paused = false
	get_tree().paused = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	if _hero and "control_enabled" in _hero:
		_hero.control_enabled = false
	if _touch_ui:
		_touch_ui.visible = false
	if _loading_overlay == null:
		_build_loading_overlay()
	_loading_overlay.visible = true
	_set_game_over_visible(false)
	_main_menu.visible = false
	_pause_menu.visible = false
	_settings_menu.visible = false
	_shop_menu.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func set_loading_progress(frac: float, status: String) -> void:
	if _loading_bar:
		_loading_bar.value = clampf(frac, 0.0, 1.0) * 100.0
	if _load_pct:
		_load_pct.text = "%d%%" % int(round(clampf(frac, 0.0, 1.0) * 100.0))
	if _loading_lbl and status != "":
		_loading_lbl.text = status

func finish_loading() -> void:
	if _loading_done:
		return
	_loading_done = true
	# Polish2 item6: release the loading screenshots (~22 MB of textures)
	# so menu/spawn residency stays inside the 450 MB cap.
	_load_textures.clear()
	if _loading_overlay:
		_loading_overlay.queue_free()
		_loading_overlay = null
		_load_img_a = null
		_load_img_b = null
	if not game_started:
		show_main_menu()

func is_loading() -> bool:
	return not _loading_done

func show_main_menu() -> void:
	game_started = false
	is_paused = false
	get_tree().paused = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	if _hero and "control_enabled" in _hero:
		_hero.control_enabled = false
	if _touch_ui:
		_touch_ui.visible = false
	_show_menu_bg(true)
	_set_menu_hud_hidden(true)
	_main_menu.visible = true
	_pause_menu.visible = false
	_settings_menu.visible = false
	_shop_menu.visible = false
	_set_game_over_visible(false)
	if _continue_btn:
		_continue_btn.visible = _has_any_save()
	_sync_touch_pause_btn()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _set_game_over_visible(v: bool) -> void:
	if _game_over_menu: _game_over_menu.visible = v
	if _game_over_dim: _game_over_dim.visible = v

func _director() -> Node:
	return get_tree().get_first_node_in_group("gameplay_director")

## Phase F: Start from the main menu. First Start after boot keeps
## persisted progress; Start after quit-to-menu is a fresh run
## (director resets state, hero+bike warp back to spawn).
func _watch_intro() -> void:
	_intro_armed = true
	_equip_starter = true
	# Replay path: enter gameplay through the cinematic even if seen.
	if _intro:
		_intro.set_meta("force_once", true)
	start_new_game()

func start_new_game() -> void:
	# INTEGRATION FIX: ignore a delayed double START tap once
	# gameplay/intro is already running (replayed intro over game).
	if game_started or (_intro != null and bool(_intro.call("is_playing"))):
		return
	_intro_armed = true
	_equip_starter = true
	var d := _director()
	var did_reset := false
	if d and d.has_method("on_start_new_game"):
		did_reset = bool(d.call("on_start_new_game"))
	if did_reset:
		_reset_upgrades()
		_reset_bike_to_spawn()
		_teleport_hero_to_spawn()
	_enter_gameplay()

func _has_any_save() -> bool:
	var ss := get_tree().get_first_node_in_group("save_system")
	if ss and ss.has_method("has_save"):
		return bool(ss.call("has_save"))
	return FileAccess.file_exists(SAVE_PATH)

func continue_saved_game() -> void:
	if game_started or (_intro != null and bool(_intro.call("is_playing"))):
		return
	_intro_armed = true
	# P10-2C: unified save first (weapons/HP/story/position), legacy
	# GameFlowUI file only as fallback. Loading arms autosave.
	var ss := get_tree().get_first_node_in_group("save_system")
	var loaded := false
	if ss and ss.has_method("load_game"):
		loaded = bool(ss.call("load_game"))
	if not loaded:
		loaded = load_city_save()
	if loaded:
		_autosave_armed = true
		var d := _director()
		if d and d.has_method("mark_run_started"):
			d.call("mark_run_started")
		_enter_gameplay()
	else:
		start_new_game()

func _reset_upgrades() -> void:
	upgrade_speed_lv = 0
	upgrade_armor_lv = 0
	upgrade_fuel_lv = 0
	if _bike and "max_forward_speed" in _bike:
		_bike.max_forward_speed = 32.0

func _reset_bike_to_spawn() -> void:
	if _bike == null:
		return
	# Never yank the bike while the hero is seated on it; restart
	# exits the vehicle first, this is just belt-and-braces.
	if _hero_state and int(_hero_state.get("state")) == 1:
		return
	_bike.global_transform = _bike_spawn_transform
	if "velocity" in _bike:
		_bike.set("velocity", Vector3.ZERO)
	_bike.reset_physics_interpolation()

func _teleport_hero_to_spawn() -> void:
	var svc := get_tree().get_first_node_in_group("teleport_service")
	if svc and svc.has_method("teleport_hero"):
		svc.call("teleport_hero", _spawn_pos, _spawn_yaw)
	elif _hero:
		_hero.global_position = _spawn_pos
		if "velocity" in _hero:
			_hero.set("velocity", Vector3.ZERO)

## Phase F full restart, in-process: exit any vehicle, reset run
## state (collectibles kept), warp to spawn, resume playing. Works
## from the pause menu and the game-over screen alike.
func restart_game() -> void:
	if _restarting:
		return
	_equip_starter = true
	_restarting = true
	restart_requested.emit()
	_game_over_kind = ""
	_set_game_over_visible(false)
	_pause_menu.visible = false
	_settings_menu.visible = false
	_shop_menu.visible = false
	is_paused = false
	get_tree().paused = false
	await _exit_vehicle_for_restart()
	var d := _director()
	if d and d.has_method("reset_run_state"):
		d.call("reset_run_state")
	_reset_upgrades()
	_reset_bike_to_spawn()
	_teleport_hero_to_spawn()
	_restarting = false
	_enter_gameplay()

## Leave car/bike/scooter before a restart warp so the hero is not
## teleported while seated. Vehicles are stopped first (exit refuses
## at speed); transitions are awaited with a timeout + force fallback.
func _exit_vehicle_for_restart() -> void:
	if _hero_state == null:
		return
	var st := int(_hero_state.get("state"))
	if st == 0:
		return
	for key in ["active_car", "bike", "scooter", "boat"]:
		var v = _hero_state.get(key)
		if v != null and is_instance_valid(v) and "velocity" in v:
			v.set("velocity", Vector3.ZERO)
	if st == 2 and _hero_state.has_method("try_exit_car"):
		_hero_state.call("try_exit_car")
	elif st == 1 and _hero_state.has_method("try_dismount"):
		_hero_state.call("try_dismount")
	elif st == 5 and _hero_state.has_method("try_dismount_scooter"):
		_hero_state.call("try_dismount_scooter")
	var t0 := Time.get_ticks_msec()
	while int(_hero_state.get("state")) != 0 and Time.get_ticks_msec() - t0 < 3000:
		await get_tree().process_frame
	if int(_hero_state.get("state")) != 0:
		# Transition stuck (should not happen): force on-foot so the
		# restart warp cannot strand a seated hero.
		_hero_state.set("state", 0)
		if _hero and "is_seated" in _hero:
			_hero.set("is_seated", false)
		if _hero:
			_hero.visible = true

## Phase F quit to main menu: director clears threats/jail/mission so
## nothing resolves behind the menu; Start then begins a fresh run.
func quit_to_menu() -> void:
	_game_over_kind = ""
	var d := _director()
	if d and d.has_method("prepare_quit_to_menu"):
		d.call("prepare_quit_to_menu")
	show_main_menu()

## Phase F game-over screen, raised by GameplayDirector on
## wasted/busted. The penalty (treatment bill / fine) is already
## applied by then;  resumes exactly where program 3 left the
## hero (medical centre / jail sentence),   resets the run.
func show_game_over(kind: String, penalty_ar: String, stats: Dictionary) -> void:
	_game_over_kind = kind
	_game_over_penalty = penalty_ar
	_game_over_stats_data = stats
	game_started = true
	is_paused = true
	_set_menu_hud_hidden(true)
	get_tree().paused = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_render_game_over()
	_main_menu.visible = false
	_pause_menu.visible = false
	_settings_menu.visible = false
	_shop_menu.visible = false
	_set_game_over_visible(true)
	_sync_touch_pause_btn()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

## Game-over title/stats in the active language. The penalty line
## arrives from GameplayDirector; when it is already localized (or
## Arabic mode) it shows as-is.
func _render_game_over() -> void:
	if _game_over_title == null:
		return
	if _game_over_kind == "busted":
		_game_over_title.text = Localization.t("Busted", "Busted")
		_game_over_title.add_theme_color_override("font_color", Color(0.45, 0.65, 1.0))
	else:
		_game_over_title.text = Localization.t("Wasted", "Wasted")
		_game_over_title.add_theme_color_override("font_color", Color(1.0, 0.35, 0.30))
	var stats := _game_over_stats_data
	_game_over_stats.text = Localization.t(
		"%s\nCash: %d CR\nMissions complete: %d / %d\nGolden objectives: %d / %d",
		"%s\n: %d CR : %d / %d : %d / %d") % [
		_game_over_penalty, int(stats.get("cash", 0)),
		int(stats.get("missions_done", 0)), int(stats.get("missions_total", 5)),
		int(stats.get("collectibles", 0)), int(stats.get("collectibles_total", 50))]

func _on_game_over_continue() -> void:
	_game_over_kind = ""
	_set_game_over_visible(false)
	var d := _director()
	if d and d.has_method("clear_game_over"):
		d.call("clear_game_over")
	# Busted: hero stays jailed with control off until release (crime
	# system owns that); wasted: hero is already recovered on foot.
	_enter_gameplay()
	if _crime_sys and "is_jailed" in _crime_sys and bool(_crime_sys.is_jailed):
		if _hero and "control_enabled" in _hero:
			_hero.control_enabled = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _on_intro_finished() -> void:
	_intro_armed = false
	_enter_gameplay()

func _enter_gameplay() -> void:
	# INTEGRATION FIX: a double START tap (native + touch bridge)
	# re-entered here while the cinematic was playing and showed
	# HUD/control under it -- the SKIP tap then hit the FIRE disc,
	# fired the starter pistol and got the hero arrested at spawn.
	if _intro != null and bool(_intro.call("is_playing")):
		return
	# FIX WS-C: first Start (or WATCH INTRO) plays the cinematic
	# sweep; control/HUD hand over only when it finishes or is
	# skipped by touch. Restart/game-over/pause never replay it.
	if _intro_armed and _intro != null \
			and not bool(_intro.call("is_playing")) \
			and (bool(_intro.get_meta("force_once", false)) \
				or CinematicIntroScript.should_play()):
		_intro.set_meta("force_once", false)
		_show_menu_bg(false)
		_set_menu_hud_hidden(true)
		_main_menu.visible = false
		_pause_menu.visible = false
		_settings_menu.visible = false
		_shop_menu.visible = false
		_set_game_over_visible(false)
		if _touch_ui:
			_touch_ui.visible = false
		if _hero and "control_enabled" in _hero:
			_hero.control_enabled = false
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_intro.call("play")
		return
	_intro_armed = false
	_show_menu_bg(false)
	_set_menu_hud_hidden(false)
	_autosave_t = 90.0
	_cash_at_enter = int(_svc_mgr.get_cash()) if _svc_mgr else -1
	# Polish item 1: entering gameplay before the staged boot finished
	# (auto-test harnesses call start_new_game() directly) completes it
	# synchronously first — same world, no half-built city.
	if not _loading_done:
		get_tree().call_group("startup_gate", "finish_startup_now")
		_loading_done = true
		if _loading_overlay:
			_loading_overlay.visible = false
	game_started = true
	is_paused = false
	get_tree().paused = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _hero and "control_enabled" in _hero:
		_hero.control_enabled = true
	if _equip_starter:
		_equip_starter = false
		var d2 := _director()
		if d2 and d2.has_method("select_weapon") \
				and int(d2.call("current_weapon")) == 0:
			d2.call("select_weapon", 1) # starter pistol in hand
	if _touch_ui:
		_touch_ui.visible = true
	_main_menu.visible = false
	_pause_menu.visible = false
	_settings_menu.visible = false
	_shop_menu.visible = false
	_set_game_over_visible(false)
	_sync_touch_pause_btn()
	if not DisplayServer.is_touchscreen_available():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func toggle_pause() -> void:
	if not game_started or _restarting:
		return
	if _game_over_menu != null and _game_over_menu.visible:
		return # game-over screen must be answered, not paused over
	is_paused = not is_paused
	_set_menu_hud_hidden(is_paused)
	get_tree().paused = is_paused
	mouse_filter = Control.MOUSE_FILTER_STOP if is_paused else Control.MOUSE_FILTER_IGNORE
	if _hero and "control_enabled" in _hero:
		_hero.control_enabled = not is_paused
	_pause_menu.visible = is_paused
	_settings_menu.visible = false
	_shop_menu.visible = false
	if is_paused:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif not DisplayServer.is_touchscreen_available():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _open_settings() -> void:
	# Phase F hook: quality/settings phase can register a
	# "settings_ui" group node with open_settings() and take over;
	# until then the built-in panel below is the fallback.
	settings_requested.emit()
	var ext := get_tree().get_first_node_in_group("settings_ui")
	if ext != null and ext != self and ext.has_method("open_settings"):
		_main_menu.visible = false
		_pause_menu.visible = false
		ext.call("open_settings")
		return
	_main_menu.visible = false
	_pause_menu.visible = false
	_settings_menu.visible = true
	_refresh_settings_labels()

func _open_shop() -> void:
	_main_menu.visible = false
	_pause_menu.visible = false
	_shop_menu.visible = true
	_refresh_shop_cash()

func _refresh_shop_cash() -> void:
	if _svc_mgr and _shop_cash_lbl:
		_shop_cash_lbl.text = Localization.t("Your balance: %d CR",
			": %d CR") % _svc_mgr.get_cash()

func _set_render_scale(s: float) -> void:
	get_viewport().scaling_3d_scale = s

func _set_mouse_sens(s: float) -> void:
	if _hero and "camera_sensitivity" in _hero:
		_hero.camera_sensitivity = s

func _toggle_bus_mute(bus_name: String) -> void:
	var bus := AudioServer.get_bus_index(bus_name)
	if bus >= 0:
		AudioServer.set_bus_mute(bus, not AudioServer.is_bus_mute(bus))

func _buy_upgrade(kind: String, cost: int) -> void:
	if _svc_mgr == null or _svc_mgr.get_cash() < cost:
		return
	_svc_mgr._player_cash -= cost
	if kind == "speed":
		upgrade_speed_lv += 1
		if _bike and "max_forward_speed" in _bike:
			_bike.max_forward_speed = 32.0 + float(upgrade_speed_lv) * 3.8
	elif kind == "fuel":
		upgrade_fuel_lv += 1
	_refresh_shop_cash()

func _buy_weapon(wid: int, cost: int) -> void:
	if _crime_sys and _crime_sys.has_method("buy_weapon_or_ammo"):
		_crime_sys.buy_weapon_or_ammo(wid, cost)
	_refresh_shop_cash()

func save_city_game() -> bool:
	var data := {
		"cash": _svc_mgr.get_cash() if _svc_mgr else 250,
		"completed_missions": _svc_mgr.get_completed_missions() if _svc_mgr else 0,
		"fuel_pct": _svc_mgr.get_fuel_pct() if _svc_mgr else 100.0,
		"bike_hp": _svc_mgr.get_bike_hp() if _svc_mgr else 100.0,
		"upgrade_speed_lv": upgrade_speed_lv,
		"upgrade_fuel_lv": upgrade_fuel_lv,
		"hero_pos": [_hero.global_position.x, _hero.global_position.y, _hero.global_position.z] if _hero else [0.0, 0.5, 0.0],
		"bike_pos": [_bike.global_position.x, _bike.global_position.y, _bike.global_position.z] if _bike else [2.5, 0.5, 0.0],
		"time_of_day": _atm_sys.time_of_day if _atm_sys and "time_of_day" in _atm_sys else 10.5
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data))
	f.close()
	return true

func load_city_save() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return false
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	var d: Dictionary = parsed
	if _svc_mgr:
		_svc_mgr._player_cash = int(d.get("cash", 250))
		_svc_mgr._completed_missions = int(d.get("completed_missions", 0))
		_svc_mgr._fuel_pct = float(d.get("fuel_pct", 100.0))
		_svc_mgr._bike_hp = float(d.get("bike_hp", 100.0))
	upgrade_speed_lv = int(d.get("upgrade_speed_lv", 0))
	upgrade_fuel_lv = int(d.get("upgrade_fuel_lv", 0))
	if _bike and "max_forward_speed" in _bike:
		_bike.max_forward_speed = 32.0 + float(upgrade_speed_lv) * 3.8
	var hp_arr: Array = d.get("hero_pos", [])
	if _hero and hp_arr.size() == 3:
		# Phase F: route through TeleportService so the destination
		# streamer window is built before control returns (void bug).
		var dest := Vector3(float(hp_arr[0]), float(hp_arr[1]), float(hp_arr[2]))
		var tsvc := get_tree().get_first_node_in_group("teleport_service")
		if tsvc and tsvc.has_method("teleport_hero"):
			tsvc.call("teleport_hero", dest)
		else:
			_hero.global_position = dest
	var bp_arr: Array = d.get("bike_pos", [])
	if _bike and bp_arr.size() == 3:
		_bike.global_position = Vector3(float(bp_arr[0]), float(bp_arr[1]), float(bp_arr[2]))
		if "velocity" in _bike:
			_bike.set("velocity", Vector3.ZERO)
		_bike.reset_physics_interpolation()
	if _atm_sys and "time_of_day" in _atm_sys:
		_atm_sys.time_of_day = float(d.get("time_of_day", 10.5))
	return true

## Program 7: language toggled — relabel every registered menu
## control plus the dynamic texts (pause disc, shop balance,
## loading captions, game-over stats, language button itself).
func refresh() -> void:
	for e in _i18n:
		var n: Node = e["node"]
		if is_instance_valid(n):
			n.set("text", Localization.t(str(e["en"]), str(e["ar"])))
	if _touch_pause_btn:
		_touch_pause_btn.text = Localization.t("Pause", "Pause")
	_refresh_shop_cash()
	if _load_subtitle and is_instance_valid(_load_subtitle):
		_load_subtitle.text = Localization.t(
			"Open City • Adventures by the Sea",
			"")
	if _load_caption and is_instance_valid(_load_caption) \
			and not LOADING_SHOTS.is_empty():
		_load_caption.text = Localization.t(
			str(LOADING_SHOTS[_load_idx][2]), str(LOADING_SHOTS[_load_idx][1]))
	if _load_tip and is_instance_valid(_load_tip):
		var tip: Array = LOADING_TIPS[_load_idx % LOADING_TIPS.size()]
		_load_tip.text = Localization.t(str(tip[0]), str(tip[1]))
	if _game_over_menu and _game_over_menu.visible:
		_render_game_over()

func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "render_scale", get_viewport().scaling_3d_scale)
	cfg.set_value("audio", "muted", AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")))
	cfg.set_value("localization", "language", Localization.lang)
	cfg.save(SETTINGS_PATH)

func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		# P10-2C: render scale belongs to SettingsSystem quality tiers
		# (applied after this in boot order); do not fight it here.
		AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), bool(cfg.get_value("audio", "muted", false)))
		# Language boot source is Localization's own cfg; only fall
		# back to this file when that cfg does not exist yet.
		if not FileAccess.file_exists(Localization.SAVE_PATH) \
				and cfg.has_section_key("localization", "language"):
			Localization.set_lang(str(cfg.get_value(
				"localization", "language", "en")), get_tree())
	refresh()


# ------------------------------------------------------------ P10-2C
## Menu backdrop: one real in-game screenshot behind the main menu
## (the loading shots), dimmed; freed on entering gameplay so spawn
## residency is unchanged, reloaded on quit-to-menu.
func _show_menu_bg(on: bool) -> void:
	if on:
		if _menu_bg == null:
			_menu_bg = TextureRect.new()
			_menu_bg.name = "MenuBackdrop"
			_menu_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			_menu_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			_menu_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			_menu_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_menu_bg.modulate = Color(0.55, 0.62, 0.75, 1.0) # dim for text
			add_child(_menu_bg)
			move_child(_menu_bg, 0)
		if _menu_bg_tex == null and not LOADING_SHOTS.is_empty():
			_menu_bg_tex = _load_shot_texture(str(LOADING_SHOTS[2][0]))
		_menu_bg.texture = _menu_bg_tex
		_menu_bg.visible = _menu_bg_tex != null
	elif _menu_bg:
		_menu_bg.visible = false
		_menu_bg.texture = null
		_menu_bg_tex = null # release ~4 MB before gameplay residency

func show_toast(msg: String) -> void:
	if _toast_combat_t > 0.0:
		_toast_pending = msg # SHOOTFIX WS-A: after the fight
		return
	if _toast_lbl == null:
		# WS-A: small transient line; ProfessionalHUD's arbiter
		# slots it into the top banner queue (it used to sit
		# bottom-centre over START JOB / JOBS).
		_toast_lbl = Label.new()
		_toast_lbl.name = "FlowToast"
		_toast_lbl.set_anchors_preset(Control.PRESET_CENTER_TOP)
		_toast_lbl.position = Vector2(-226, 120)
		_toast_lbl.size = Vector2(452, 26)
		_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_toast_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_toast_lbl.text_overrun_behavior = \
			TextServer.OVERRUN_TRIM_ELLIPSIS
		_toast_lbl.add_theme_font_size_override("font_size", 14)
		_toast_lbl.add_theme_color_override("font_color", Color.WHITE)
		_toast_lbl.add_theme_color_override("font_shadow_color",
			Color(0, 0, 0, 0.9))
		_toast_lbl.add_theme_constant_override("shadow_offset_x", 2)
		_toast_lbl.add_theme_constant_override("shadow_offset_y", 2)
		_toast_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_toast_lbl)
	_toast_lbl.text = msg
	_toast_lbl.visible = true
	_toast_lbl.modulate.a = 1.0
	_toast_t = 2.2 # WS-C: brief glance, not a resident banner

## Photo moment: hide every HUD layer, capture a clean frame to
## user://photos/, restore, toast. Touch PHOTO disc + pause menu.
func take_photo() -> void:
	if _photo_busy or not game_started:
		return
	_photo_busy = true
	var hidden: Array[CanvasLayer] = []
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		var layer := n as CanvasLayer
		if layer.visible:
			layer.visible = false
			hidden.append(layer)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	for layer in hidden:
		if is_instance_valid(layer):
			layer.visible = true
	var ok := false
	var path := ""
	if img != null:
		DirAccess.make_dir_recursive_absolute(
			ProjectSettings.globalize_path("user://photos"))
		path = "user://photos/photo_%d.png" % int(Time.get_unix_time_from_system())
		ok = img.save_png(path) == OK
	print("[Photo] saved=", ok, " path=", path,
		" size=", img.get_size() if img else Vector2i.ZERO)
	show_toast("📷 Photo saved ✓" if ok else "Photo failed")
	# P11 WS3: offer the Android share sheet for this photo moment.
	if ok:
		var replay := get_tree().get_first_node_in_group("director_replay")
		if replay != null and replay.has_method("on_photo_saved"):
			replay.call("on_photo_saved", path)
	_photo_busy = false

## Manual save through the unified SaveSystem (arms autosave).
func save_progress_now() -> bool:
	var ss := get_tree().get_first_node_in_group("save_system")
	var ok := false
	if ss and ss.has_method("save_game"):
		ok = bool(ss.call("save_game"))
	if not ok:
		ok = save_city_game()
	if ok:
		_autosave_armed = true
		show_toast("Game saved ✓")
	return ok

## Autosave every 90 s once armed: after Continue, after a manual
## save, or once the player has actually earned/spent cash this run
## (a fresh Start never silently overwrites an old save at t=90 s).
func _autosave_tick(delta: float) -> void:
	if not game_started or is_paused:
		return
	if not _autosave_armed and _svc_mgr and _cash_at_enter >= 0 \
			and int(_svc_mgr.get_cash()) != _cash_at_enter:
		_autosave_armed = true
	if not _autosave_armed:
		return
	_autosave_t -= delta
	if _autosave_t <= 0.0:
		_autosave_t = 90.0
		var ss := get_tree().get_first_node_in_group("save_system")
		if ss and ss.has_method("save_game"):
			ss.call("save_game", true)
			print("[Save] autosave (GameFlowUI)")

# Settings rows ------------------------------------------------------
func _settings_node() -> Node:
	return get_tree().get_first_node_in_group("settings")

func _refresh_settings_labels() -> void:
	var st := _settings_node()
	if st:
		(_settings_btns["quality"] as Button).text = "Quality: " + \
			str(st.call("quality_name_en"))
		(_settings_btns["auto"] as Button).text = "Auto Quality: " + \
			("On (FPS)" if bool(st.get("auto_enabled")) else "Off")
	if _touch_ui and _touch_ui.has_method("touch_size_label"):
		(_settings_btns["touch_size"] as Button).text = \
			"Touch Buttons: " + str(_touch_ui.call("touch_size_label"))
		(_settings_btns["touch_opacity"] as Button).text = \
			"Touch Opacity: " + str(_touch_ui.call("touch_opacity_label"))
		(_settings_btns["touch_swap"] as Button).text = \
			"Touch Layout: " + str(_touch_ui.call("touch_swap_label"))
	var bus := AudioServer.get_bus_index("Master")
	(_settings_btns["sound"] as Button).text = "Sound: " + \
		("Off" if bus >= 0 and AudioServer.is_bus_mute(bus) else "On")

func _cycle_quality() -> void:
	var st := _settings_node()
	if st:
		st.call("apply_quality", (int(st.get("current_level")) + 1) % 3)
	_refresh_settings_labels()

func _toggle_auto_quality() -> void:
	var st := _settings_node()
	if st:
		st.call("set_auto_quality", not bool(st.get("auto_enabled")))
	_refresh_settings_labels()

func _cycle_touch(kind: String) -> void:
	if _touch_ui == null:
		return
	match kind:
		"size": _touch_ui.call("cycle_touch_size")
		"opacity": _touch_ui.call("cycle_touch_opacity")
		"swap": _touch_ui.call("toggle_touch_swap")
	_refresh_settings_labels()

func _toggle_sound() -> void:
	_toggle_bus_mute("Master")
	_save_settings()
	_refresh_settings_labels()

var _sens_idx: int = 1
func _cycle_sens() -> void:
	_sens_idx = (_sens_idx + 1) % 3
	var vals := [0.6, 1.0, 1.6]
	_set_mouse_sens(vals[_sens_idx])
	(_settings_btns["sens"] as Button).text = \
		"Camera Sensitivity: " + ["Low", "Normal", "High"][_sens_idx]
