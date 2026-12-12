class_name GameFlowUI
extends Control

## Unified Main Menu, Pause Menu, Settings Menu, Garage & Shop Menu, Jail Overlay & Save/Load System.
##
## Program 4 / Phase F (restart flow, Ashraf: «عند انتهاء اللعبه حاولت
## اعمل اعاده تشغيل من الاول بس للاسف غير مسموح لازم اقفل اللعبه واعيد
## تشغيلها»): Arabic main/pause/game-over screens with a real
## in-process restart — no game close needed. Wasted/busted raise
## show_game_over() (called by GameplayDirector, group
## "gameplay_director") with إعادة البدء / متابعة / القائمة الرئيسية;
## restart resets run state via director.reset_run_state() (collectible
## progress KEPT, GTA-style) and warps hero+bike back to spawn through
## TeleportService. Pause = Esc or the touch «إيقاف» button. Settings
## quality options belong to another phase: the pause/settings buttons
## emit settings_requested and delegate to a "settings_ui" group node
## (open_settings) when one exists, else open the built-in panel.

signal settings_requested
signal restart_requested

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
	z_index = 50 # above HUD + TeleportService fade (wasted warp)
	if _hero:
		_spawn_pos = _hero.global_position
		if "_cam_yaw" in _hero:
			_spawn_yaw = float(_hero.get("_cam_yaw"))
	if _bike:
		_bike_spawn_transform = _bike.global_transform

	_build_menus()
	_build_touch_pause_btn()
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
	if _crime_sys and "is_jailed" in _crime_sys and _crime_sys.is_jailed \
			and not (_game_over_menu != null and _game_over_menu.visible):
		_jail_overlay.visible = true
		_jail_lbl.text = "في السجن\nالإفراج بعد: %.1f ثانية\nالغرامة المدفوعة: %d CR" % [maxf(_crime_sys.jail_timer, 0.0), _crime_sys.jail_fine]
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

func _menu_label(parent: Node, text: String, size: int, color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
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
	_menu_label(mv, "MOTO RUNNER 3D", 30, Color(0.55, 0.80, 1.0))
	_menu_label(mv, "مدينة مفتوحة • مغامرات على البحر", 16, Color(0.85, 0.92, 1.0))
	_add_menu_btn(mv, "ابدأ اللعب", func(): start_new_game())
	_continue_btn = _add_menu_btn(mv, "متابعة اللعبة المحفوظة", func(): continue_saved_game())
	_add_menu_btn(mv, "الجراج والمتجر", func(): _return_to_main = true; _open_shop())
	_add_menu_btn(mv, "الإعدادات", func(): _return_to_main = true; _open_settings())
	_add_menu_btn(mv, "خروج", func(): get_tree().quit())
	_menu_label(mv, "التحكم: WASD للحركة • Shift للجري • مسافة للقفز\nE للسيارات • F للموتوسيكل • G للتفاعل والمهام\nM للخريطة • 1-5 للأسلحة • زر أيسر للضرب/إطلاق النار\nزر أيمن للتصويب • R للتعبئة • Esc للإيقاف المؤقت", 14, Color(0.75, 0.82, 0.92))

	# 2. Pause Menu (Phase F: resume / restart / settings hook / quit).
	_pause_menu = _make_panel(380, 420)
	_pause_menu.visible = false
	var pv := VBoxContainer.new(); pv.add_theme_constant_override("separation", 10)
	_pause_menu.add_child(pv)
	_menu_label(pv, "إيقاف مؤقت", 26, Color(0.55, 0.80, 1.0))
	_add_menu_btn(pv, "استئناف اللعب", func(): toggle_pause())
	_add_menu_btn(pv, "إعادة البدء من الأول", func(): restart_game())
	_add_menu_btn(pv, "حفظ التقدم", func(): save_city_game())
	_add_menu_btn(pv, "الجراج والمتجر", func(): _return_to_main = false; _open_shop())
	_add_menu_btn(pv, "الإعدادات والجودة", func(): _return_to_main = false; _open_settings())
	_add_menu_btn(pv, "القائمة الرئيسية", func(): quit_to_menu())

	# 3. Settings Menu (built-in fallback; a future quality-settings
	# phase can take over via the "settings_ui" group — see
	# _open_settings).
	_settings_menu = _make_panel(420, 430)
	_settings_menu.visible = false
	var sv := VBoxContainer.new(); sv.add_theme_constant_override("separation", 10)
	_settings_menu.add_child(sv)
	_menu_label(sv, "الإعدادات", 22, Color(0.55, 0.80, 1.0))
	_add_menu_btn(sv, "الرسومات: منخفضة (0.65x)", func(): _set_render_scale(0.65))
	_add_menu_btn(sv, "الرسومات: متوسطة (0.85x)", func(): _set_render_scale(0.85))
	_add_menu_btn(sv, "الرسومات: عالية (1.0x)", func(): _set_render_scale(1.0))
	_add_menu_btn(sv, "حساسية الفأرة: منخفضة (0.6x)", func(): _set_mouse_sens(0.6))
	_add_menu_btn(sv, "حساسية الفأرة: عادية (1.0x)", func(): _set_mouse_sens(1.0))
	_add_menu_btn(sv, "حساسية الفأرة: عالية (1.6x)", func(): _set_mouse_sens(1.6))
	_add_menu_btn(sv, "إظهار/إخفاء أزرار اللمس", func():
		if _touch_ui: _touch_ui.visible = not _touch_ui.visible
	)
	_add_menu_btn(sv, "كتم/تشغيل صوت الأجواء", func(): _toggle_bus_mute("Ambient"))
	_add_menu_btn(sv, "كتم/تشغيل المؤثرات الصوتية", func(): _toggle_bus_mute("SFX"))
	_add_menu_btn(sv, "كتم/تشغيل كل الأصوات", func(): _toggle_bus_mute("Master"))
	_add_menu_btn(sv, "رجوع", func():
		_save_settings()
		_settings_menu.visible = false
		if _return_to_main: _main_menu.visible = true
		else: _pause_menu.visible = true
	)

	# 4. Garage & Shop Menu
	_shop_menu = _make_panel(460, 420)
	_shop_menu.visible = false
	var gv := VBoxContainer.new(); gv.add_theme_constant_override("separation", 8)
	_shop_menu.add_child(gv)
	_menu_label(gv, "الجراج ومتجر الأسلحة", 22, Color(0.55, 0.80, 1.0))
	_shop_cash_lbl = Label.new(); _shop_cash_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gv.add_child(_shop_cash_lbl)
	_add_menu_btn(gv, "تعديل المحرك (+12% سرعة الموتوسيكل) - 300 CR", func(): _buy_upgrade("speed", 300))
	_add_menu_btn(gv, "خزان وقود أكبر (-25% استهلاك) - 200 CR", func(): _buy_upgrade("fuel", 200))
	_add_menu_btn(gv, "شراء/تعبئة ذخيرة المسدس - 150 CR", func(): _buy_weapon(1, 150))
	_add_menu_btn(gv, "شراء/تعبئة الرشاش الخفيف - 450 CR", func(): _buy_weapon(2, 450))
	_add_menu_btn(gv, "شراء/تعبئة بندقية الصيد - 600 CR", func(): _buy_weapon(3, 600))
	_add_menu_btn(gv, "رجوع", func():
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
	_jail_lbl.add_theme_font_size_override("font_size", 18)
	_jail_overlay.add_child(_jail_lbl)

	# 6. Game-over screen (Phase F): wasted / busted with run stats and
	# restart / continue / main-menu choices. Shown by
	# GameplayDirector through show_game_over(); tree pauses behind it.
	_game_over_menu = _make_panel(440, 440)
	_game_over_menu.visible = false
	var ov := VBoxContainer.new(); ov.add_theme_constant_override("separation", 12)
	_game_over_menu.add_child(ov)
	_game_over_title = _menu_label(ov, "انتهت اللعبة", 40, Color(1.0, 0.35, 0.30))
	_game_over_stats = _menu_label(ov, "", 18, Color(0.90, 0.94, 1.0))
	_add_menu_btn(ov, "إعادة البدء من الأول", func(): restart_game())
	_add_menu_btn(ov, "متابعة", func(): _on_game_over_continue())
	_add_menu_btn(ov, "القائمة الرئيسية", func(): quit_to_menu())
	_menu_label(ov, "إعادة البدء تصفّر النقود والأسلحة والمهام،\nلكن الأهداف الذهبية التي جمعتها تبقى معك", 13, Color(0.70, 0.78, 0.90))

func _add_menu_btn(parent: Node, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 40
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
	_touch_pause_btn.text = "إيقاف"
	_touch_pause_btn.position = Vector2(118, 254)
	_touch_pause_btn.custom_minimum_size = Vector2(94, 42)
	_touch_pause_btn.add_theme_font_size_override("font_size", 16)
	_touch_pause_btn.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
	_touch_pause_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	_touch_pause_btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	for state_name in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.08, 0.10, 0.14, 0.42 if state_name == "normal" else 0.62)
		sb.border_color = Color(1, 1, 1, 0.35)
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
	_main_menu.visible = true
	_pause_menu.visible = false
	_settings_menu.visible = false
	_shop_menu.visible = false
	_set_game_over_visible(false)
	if _continue_btn: _continue_btn.visible = FileAccess.file_exists(SAVE_PATH)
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
func start_new_game() -> void:
	var d := _director()
	var did_reset := false
	if d and d.has_method("on_start_new_game"):
		did_reset = bool(d.call("on_start_new_game"))
	if did_reset:
		_reset_upgrades()
		_reset_bike_to_spawn()
		_teleport_hero_to_spawn()
	_enter_gameplay()

func continue_saved_game() -> void:
	if load_city_save():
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
## applied by then; متابعة resumes exactly where program 3 left the
## hero (medical centre / jail sentence), إعادة البدء resets the run.
func show_game_over(kind: String, penalty_ar: String, stats: Dictionary) -> void:
	_game_over_kind = kind
	game_started = true
	is_paused = true
	get_tree().paused = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	if kind == "busted":
		_game_over_title.text = "تم القبض عليك"
		_game_over_title.add_theme_color_override("font_color", Color(0.45, 0.65, 1.0))
	else:
		_game_over_title.text = "انتهت اللعبة"
		_game_over_title.add_theme_color_override("font_color", Color(1.0, 0.35, 0.30))
	_game_over_stats.text = "%s\nالنقود: %d CR\nمهام مكتملة: %d / %d\nأهداف ذهبية: %d / %d" % [
		penalty_ar, int(stats.get("cash", 0)),
		int(stats.get("missions_done", 0)), int(stats.get("missions_total", 5)),
		int(stats.get("collectibles", 0)), int(stats.get("collectibles_total", 50))]
	_main_menu.visible = false
	_pause_menu.visible = false
	_settings_menu.visible = false
	_shop_menu.visible = false
	_set_game_over_visible(true)
	_sync_touch_pause_btn()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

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

func _open_shop() -> void:
	_main_menu.visible = false
	_pause_menu.visible = false
	_shop_menu.visible = true
	_refresh_shop_cash()

func _refresh_shop_cash() -> void:
	if _svc_mgr and _shop_cash_lbl:
		_shop_cash_lbl.text = "رصيدك: %d CR" % _svc_mgr.get_cash()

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
