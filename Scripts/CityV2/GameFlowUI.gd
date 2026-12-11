class_name GameFlowUI
extends Control

## Unified Main Menu, Pause Menu, Settings Menu, Garage & Shop Menu, Jail Overlay & Save/Load System.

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
const LOADING_SHOTS: Array = [
	["res://Assets/UI/LoadingScreens/load_financial_atlanta.jpg", "الحي المالي — برج أتلانتا"],
	["res://Assets/UI/LoadingScreens/load_corniche_hotels.jpg", "الكورنيش — صف الفنادق"],
	["res://Assets/UI/LoadingScreens/load_hero_bike.jpg", "البطل والموتوسيكل"],
	["res://Assets/UI/LoadingScreens/load_marina_yachts.jpg", "المارينا واليخوت"],
	["res://Assets/UI/LoadingScreens/load_downtown.jpg", "وسط المدينة"],
	["res://Assets/UI/LoadingScreens/load_promenade.jpg", "الممشى البحري"],
]
const LOADING_TIPS: Array[String] = [
	"نصيحة: اضغط F لركوب الموتوسيكل، و E للتفاعل مع السيارات",
	"نصيحة: الكورنيش والمارينا في الشمال الغربي — جرّب القيادة على البحر",
	"نصيحة: اضغط M لبدء مهمة وكسب النقود",
	"نصيحة: Shift للجري السريع أثناء المشي",
	"نصيحة: زر L يشغّل أنوار السيارة",
	"نصيحة: استكشف وسط المدينة والحي المالي والميناء",
]
var _load_img_a: TextureRect = null
var _load_img_b: TextureRect = null
var _load_caption: Label = null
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

	_build_menus()
	_load_settings()

	if auto_start:
		_loading_done = true
		start_new_game()
	else:
		show_loading()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if game_started:
			toggle_pause()
			get_viewport().set_input_as_handled()

func _process(_delta: float) -> void:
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
				_load_caption.text = LOADING_SHOTS[_load_idx][1]
			if _load_tip:
				_load_tip.text = LOADING_TIPS[_load_idx % LOADING_TIPS.size()]
	if _crime_sys and "is_jailed" in _crime_sys and _crime_sys.is_jailed:
		_jail_overlay.visible = true
		_jail_lbl.text = "ARRESTED / IN JAIL\nRelease in: %.1fs\nFine Paid: %d CR" % [maxf(_crime_sys.jail_timer, 0.0), _crime_sys.jail_fine]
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
	p.custom_minimum_size = Vector2(w, h)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.08, 0.14, 0.94)
	sb.border_color = Color(0.25, 0.65, 0.98, 0.85)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(20)
	p.add_theme_stylebox_override("panel", sb)
	_center_box.add_child(p)
	return p

func _build_menus() -> void:
	# 1. Main Menu
	_main_menu = _make_panel(380, 340)
	var mv := VBoxContainer.new(); mv.add_theme_constant_override("separation", 10)
	_main_menu.add_child(mv)
	var mt := Label.new(); mt.text = "MOTO RUNNER 3D"; mt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mt.add_theme_font_size_override("font_size", 24)
	mv.add_child(mt)
	_add_menu_btn(mv, "Continue Saved Game", func(): load_city_save(); _enter_gameplay())
	_add_menu_btn(mv, "Start New Game", func(): start_new_game())
	_add_menu_btn(mv, "Garage & Shop", func(): _return_to_main = true; _open_shop())
	_add_menu_btn(mv, "Settings", func(): _return_to_main = true; _open_settings())
	_add_menu_btn(mv, "Quit", func(): get_tree().quit())

	# 2. Pause Menu
	_pause_menu = _make_panel(340, 320)
	_pause_menu.visible = false
	var pv := VBoxContainer.new(); pv.add_theme_constant_override("separation", 10)
	_pause_menu.add_child(pv)
	var pt := Label.new(); pt.text = "PAUSED"; pt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pt.add_theme_font_size_override("font_size", 22)
	pv.add_child(pt)
	_add_menu_btn(pv, "Resume Game", func(): toggle_pause())
	_add_menu_btn(pv, "Save Progress", func(): save_city_game())
	_add_menu_btn(pv, "Garage & Shop", func(): _return_to_main = false; _open_shop())
	_add_menu_btn(pv, "Settings", func(): _return_to_main = false; _open_settings())
	_add_menu_btn(pv, "Main Menu", func(): show_main_menu())

	# 3. Settings Menu
	_settings_menu = _make_panel(400, 330)
	_settings_menu.visible = false
	var sv := VBoxContainer.new(); sv.add_theme_constant_override("separation", 10)
	_settings_menu.add_child(sv)
	var st := Label.new(); st.text = "SETTINGS"; st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	st.add_theme_font_size_override("font_size", 20)
	sv.add_child(st)
	_add_menu_btn(sv, "Graphics: Low (0.65x)", func(): _set_render_scale(0.65))
	_add_menu_btn(sv, "Graphics: Medium (0.85x)", func(): _set_render_scale(0.85))
	_add_menu_btn(sv, "Graphics: High (1.0x)", func(): _set_render_scale(1.0))
	_add_menu_btn(sv, "Mouse Sensitivity: Low (0.6x)", func(): _set_mouse_sens(0.6))
	_add_menu_btn(sv, "Mouse Sensitivity: Normal (1.0x)", func(): _set_mouse_sens(1.0))
	_add_menu_btn(sv, "Mouse Sensitivity: High (1.6x)", func(): _set_mouse_sens(1.6))
	_add_menu_btn(sv, "Toggle Touch Controls", func():
		if _touch_ui: _touch_ui.visible = not _touch_ui.visible
	)
	_add_menu_btn(sv, "Toggle Ambient Audio", func(): _toggle_bus_mute("Ambient"))
	_add_menu_btn(sv, "Toggle SFX Audio", func(): _toggle_bus_mute("SFX"))
	_add_menu_btn(sv, "Toggle Mute All Audio", func(): _toggle_bus_mute("Master"))
	_add_menu_btn(sv, "Back", func():
		_save_settings()
		_settings_menu.visible = false
		if _return_to_main: _main_menu.visible = true
		else: _pause_menu.visible = true
	)

	# 4. Garage & Shop Menu
	_shop_menu = _make_panel(430, 390)
	_shop_menu.visible = false
	var gv := VBoxContainer.new(); gv.add_theme_constant_override("separation", 8)
	_shop_menu.add_child(gv)
	var gt := Label.new(); gt.text = "GARAGE & WEAPON SHOP"; gt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gt.add_theme_font_size_override("font_size", 20)
	gv.add_child(gt)
	_shop_cash_lbl = Label.new(); _shop_cash_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gv.add_child(_shop_cash_lbl)
	_add_menu_btn(gv, "Engine Tune (+12% Bike Speed) - 300 CR", func(): _buy_upgrade("speed", 300))
	_add_menu_btn(gv, "Fuel Tank Upgrade (-25% Burn) - 200 CR", func(): _buy_upgrade("fuel", 200))
	_add_menu_btn(gv, "Buy/Refill Pistol Ammo - 150 CR", func(): _buy_weapon(1, 150))
	_add_menu_btn(gv, "Buy/Refill Compact SMG - 450 CR", func(): _buy_weapon(2, 450))
	_add_menu_btn(gv, "Buy/Refill Shotgun - 600 CR", func(): _buy_weapon(3, 600))
	_add_menu_btn(gv, "Back", func():
		_shop_menu.visible = false
		if _return_to_main: _main_menu.visible = true
		else: _pause_menu.visible = true
	)

	# 5. Jail Overlay
	_jail_overlay = _make_panel(340, 150)
	_jail_overlay.visible = false
	_jail_lbl = Label.new()
	_jail_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_jail_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_jail_overlay.add_child(_jail_lbl)

func _add_menu_btn(parent: Node, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 36
	b.pressed.connect(cb)
	parent.add_child(b)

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
	subtitle.text = "مدينة مفتوحة • مغامرات على البحر"
	subtitle.position = Vector2(52, 108)
	subtitle.add_theme_font_size_override("font_size", 20)
	subtitle.add_theme_color_override("font_color", Color(0.85, 0.92, 1.0))
	subtitle.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	subtitle.add_theme_constant_override("shadow_offset_x", 2)
	subtitle.add_theme_constant_override("shadow_offset_y", 2)
	_loading_overlay.add_child(subtitle)
	_load_caption = Label.new()
	_load_caption.text = LOADING_SHOTS[0][1] if not LOADING_SHOTS.is_empty() else ""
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
	_load_tip.text = LOADING_TIPS[0]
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
	_loading_lbl.text = "Loading city..."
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
	bar_fill.bg_color = Color(0.15, 0.65, 1.0, 1.0)
	bar_fill.set_corner_radius_all(7)
	_loading_bar.add_theme_stylebox_override("background", bar_bg)
	_loading_bar.add_theme_stylebox_override("fill", bar_fill)
	bottom.add_child(_loading_bar)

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
	_main_menu.visible = true
	_pause_menu.visible = false
	_settings_menu.visible = false
	_shop_menu.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func start_new_game() -> void:
	_enter_gameplay()

func _enter_gameplay() -> void:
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
	if _touch_ui:
		_touch_ui.visible = true
	_main_menu.visible = false
	_pause_menu.visible = false
	_settings_menu.visible = false
	_shop_menu.visible = false
	if not DisplayServer.is_touchscreen_available():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func toggle_pause() -> void:
	if not game_started:
		return
	is_paused = not is_paused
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
	_main_menu.visible = false
	_pause_menu.visible = false
	_settings_menu.visible = true

func _open_shop() -> void:
	_main_menu.visible = false
	_pause_menu.visible = false
	_shop_menu.visible = true
	_refresh_shop_cash()

func _refresh_shop_cash() -> void:
	if _svc_mgr and _shop_cash_lbl:
		_shop_cash_lbl.text = "Balance: %d CR" % _svc_mgr.get_cash()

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
		_hero.global_position = Vector3(float(hp_arr[0]), float(hp_arr[1]), float(hp_arr[2]))
	var bp_arr: Array = d.get("bike_pos", [])
	if _bike and bp_arr.size() == 3:
		_bike.global_position = Vector3(float(bp_arr[0]), float(bp_arr[1]), float(bp_arr[2]))
	if _atm_sys and "time_of_day" in _atm_sys:
		_atm_sys.time_of_day = float(d.get("time_of_day", 10.5))
	return true

func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "render_scale", get_viewport().scaling_3d_scale)
	cfg.set_value("audio", "muted", AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")))
	cfg.save(SETTINGS_PATH)

func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		get_viewport().scaling_3d_scale = float(cfg.get_value("graphics", "render_scale", 0.85))
		AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), bool(cfg.get_value("audio", "muted", false)))
