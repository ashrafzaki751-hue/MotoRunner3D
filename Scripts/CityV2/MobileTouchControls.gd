class_name MobileTouchControls
extends Control

## Program 5 Item 5 — reference-layout touch controls (Gangstar feel):
##  On foot: translucent joystick bottom-left; big FIRE disc
##  bottom-right with RUN / JUMP / AIM around it; ENTER, INTERACT,
##  WEAPON-swap and RELOAD as smaller discs.
##  Driving: steering discs bottom-left, BRAKE / GAS pedals
##  bottom-right, EXIT disc above the pedals (reference layout).
## All buttons are translucent dark discs with white Arabic labels;
## behaviour calls the same systems the old grid called.

var _hero: Node3D = null
var _bike: Node3D = null
var _hero_state: Node = null
var _crime_sys: Node = null
var _game_ui: Node = null

var _joy_center: Vector2 = Vector2(125.0, 560.0)
var _joy_radius: float = 68.0
var _joy_knob: Vector2 = Vector2.ZERO
var _joy_touch_idx: int = -1
var _joy_vec: Vector2 = Vector2.ZERO

var _foot_btns: Array[Button] = []
var _veh_btns: Array[Button] = []
var _in_vehicle: bool = false
var _fire_held: bool = false
var _fire_t: float = 0.0
var _steer_held: float = 0.0
var _gas_held: bool = false
var _brake_held: bool = false
var _i18n: Dictionary = {} # button name -> [en, ar, font_en, font_ar]
# WS2 declutter: touch discs/joystick only where touch exists (or
# MOTO_FORCE_TOUCH=1 for verification). Desktop keeps a clean screen;
# keyboard/mouse already cover every disc action.
var _touch_enabled: bool = false

func setup(p_hero: Node3D, p_bike: Node3D, p_state: Node, p_crime: Node, p_ui: Node) -> void:
	_hero = p_hero
	_bike = p_bike
	_hero_state = p_state
	_crime_sys = p_crime
	_game_ui = p_ui
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_touch_enabled = DisplayServer.is_touchscreen_available() \
		or OS.has_feature("android") or OS.has_feature("ios") \
		or OS.get_environment("MOTO_FORCE_TOUCH") == "1"
	add_to_group("localization_changed") # Program 7: live EN/AR relabel
	_build_buttons()
	refresh()
	resized.connect(_layout)
	_layout()

func _disc_style(alpha: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.10, 0.14, alpha)
	sb.border_color = Color(1, 1, 1, 0.25)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(999)
	sb.anti_aliasing = true
	return sb

func _add_disc(name: String, text_en: String, radius: float, font_sz: int,
		vehicle: bool, text_ar: String = "") -> Button:
	var b := Button.new()
	b.name = name
	b.text = text_en
	if text_ar != "":
		_i18n[name] = [text_en, text_ar, font_sz]
	b.custom_minimum_size = Vector2(radius * 2.0, radius * 2.0)
	b.size = Vector2(radius * 2.0, radius * 2.0)
	b.add_theme_font_size_override("font_size", font_sz)
	b.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_stylebox_override("normal", _disc_style(0.30))
	b.add_theme_stylebox_override("hover", _disc_style(0.42))
	b.add_theme_stylebox_override("pressed", _disc_style(0.68))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.focus_mode = Control.FOCUS_NONE
	add_child(b)
	if vehicle:
		_veh_btns.append(b)
	else:
		_foot_btns.append(b)
	return b

func _build_buttons() -> void:
	# ---- on foot cluster (bottom-right, reference arrangement)
	var fire := _add_disc("TouchFire", "◎\nFIRE", 50, 16, false, "")
	fire.button_down.connect(func() -> void:
		_fire_held = true
		_fire_t = 0.0
		if _crime_sys: _crime_sys.try_attack())
	fire.button_up.connect(func() -> void: _fire_held = false)
	var run := _add_disc("TouchRun", "RUN", 40, 16, false, "")
	run.button_down.connect(func() -> void:
		if _hero: _hero.touch_sprint = true)
	run.button_up.connect(func() -> void:
		if _hero: _hero.touch_sprint = false)
	var jump := _add_disc("TouchJump", "JUMP", 40, 16, false, "")
	jump.button_down.connect(func() -> void:
		if _hero: _hero.touch_jump = true)
	var aim := _add_disc("TouchAim", "AIM", 38, 15, false, "")
	aim.button_down.connect(func() -> void: _send_rmb(true))
	aim.button_up.connect(func() -> void: _send_rmb(false))
	var enter := _add_disc("TouchEnter", "RIDE", 38, 15, false, "")
	enter.pressed.connect(func() -> void:
		if _hero_state: _hero_state.try_toggle_mount())
	var interact := _add_disc("TouchInteract", "INTERACT", 36, 11, false, "")
	interact.pressed.connect(func() -> void: _send_key(KEY_G))
	var weapon := _add_disc("TouchWeapon", "WEAPON", 32, 12, false, "Weapon")
	weapon.pressed.connect(func() -> void:
		if _crime_sys: _crime_sys.cycle_weapon())
	var reload_b := _add_disc("TouchReload", "RELOAD", 30, 11, false, "")
	reload_b.pressed.connect(func() -> void:
		if _crime_sys: _crime_sys.try_reload())
	# ---- driving cluster
	var steer_l := _add_disc("TouchSteerLeft", "◀", 52, 28, true)
	steer_l.button_down.connect(func() -> void: _steer_held = -1.0)
	steer_l.button_up.connect(func() -> void:
		if _steer_held < 0.0: _steer_held = 0.0)
	var steer_r := _add_disc("TouchSteerRight", "▶", 52, 28, true)
	steer_r.button_down.connect(func() -> void: _steer_held = 1.0)
	steer_r.button_up.connect(func() -> void:
		if _steer_held > 0.0: _steer_held = 0.0)
	var gas := _add_disc("TouchGas", "GAS", 46, 17, true, "")
	gas.button_down.connect(func() -> void: _gas_held = true)
	gas.button_up.connect(func() -> void: _gas_held = false)
	var brake := _add_disc("TouchBrake", "BRAKE", 44, 15, true, "")
	brake.button_down.connect(func() -> void: _brake_held = true)
	brake.button_up.connect(func() -> void: _brake_held = false)
	var exit_b := _add_disc("TouchExit", "EXIT", 40, 15, true, "")
	exit_b.pressed.connect(func() -> void:
		if _hero_state: _hero_state.try_toggle_mount())

## Program 7: language toggled — relabel every disc.
func refresh() -> void:
	for btn_name in _i18n:
		var b := get_node_or_null(btn_name) as Button
		if b == null:
			continue
		var e: Array = _i18n[btn_name]
		b.text = Localization.t(str(e[0]), str(e[1]))
		# Arabic labels read larger at the same size; EN discs were
		# sized for the longer English word at build time.
		var sz := int(e[2]) + (2 if Localization.is_arabic() else 0)
		b.add_theme_font_size_override("font_size", sz)

func _place(b: Button, centre: Vector2) -> void:
	b.position = centre - b.size * 0.5

func _layout() -> void:
	var w := size.x
	var h := size.y
	if w < 10.0:
		var vp := get_viewport_rect().size
		w = vp.x
		h = vp.y
	# Foot: fire big bottom-right, run left of it, jump above fire,
	# aim above run, enter/interact further left, weapon+reload discs
	# tucked under the weapon disc top-right.
	_place(get_node("TouchFire") as Button, Vector2(w - 96, h - 104))
	_place(get_node("TouchRun") as Button, Vector2(w - 216, h - 84))
	_place(get_node("TouchJump") as Button, Vector2(w - 88, h - 232))
	_place(get_node("TouchAim") as Button, Vector2(w - 208, h - 196))
	_place(get_node("TouchEnter") as Button, Vector2(w - 324, h - 88))
	_place(get_node("TouchInteract") as Button, Vector2(w - 320, h - 196))
	_place(get_node("TouchWeapon") as Button, Vector2(w - 196, 112))
	_place(get_node("TouchReload") as Button, Vector2(w - 196, 188))
	# Driving: steering bottom-left, pedals bottom-right, exit above.
	_place(get_node("TouchSteerLeft") as Button, Vector2(96, h - 104))
	_place(get_node("TouchSteerRight") as Button, Vector2(240, h - 104))
	var gas := get_node("TouchGas") as Button
	gas.size = Vector2(92, 168)
	_place(gas, Vector2(w - 84, h - 118))
	var brake := get_node("TouchBrake") as Button
	brake.size = Vector2(88, 124)
	_place(brake, Vector2(w - 196, h - 96))
	_place(get_node("TouchExit") as Button, Vector2(w - 92, h - 272))
	_apply_visibility()
	queue_redraw()

func _apply_visibility() -> void:
	for b in _foot_btns:
		b.visible = _touch_enabled and not _in_vehicle
	for b in _veh_btns:
		b.visible = _touch_enabled and _in_vehicle

func _send_rmb(pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_RIGHT
	ev.pressed = pressed
	Input.parse_input_event(ev)

func _send_key(keycode: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.pressed = true
	Input.parse_input_event(ev)
	var ev2 := InputEventKey.new()
	ev2.keycode = keycode
	ev2.pressed = false
	Input.parse_input_event(ev2)

func _process(delta: float) -> void:
	var in_veh := _hero_state != null \
		and int(_hero_state.get("state")) != 0 # HeroState.ON_FOOT
	if in_veh != _in_vehicle:
		_in_vehicle = in_veh
		_fire_held = false
		_steer_held = 0.0
		_gas_held = false
		_brake_held = false
		if _in_vehicle:
			_reset_joy()
		_apply_visibility()
		queue_redraw()
	if _fire_held and _crime_sys:
		_fire_t -= delta
		if _fire_t <= 0.0:
			_fire_t = 0.13
			_crime_sys.try_attack()
	if _in_vehicle:
		_push_vehicle_input()

func _active_vehicle() -> Node:
	if _hero_state == null:
		return null
	var st := int(_hero_state.get("state"))
	# HeroState: ON_FOOT 0, ON_BIKE 1, ON_CAR 2, ... scooter/boat later.
	if st == 1:
		return _bike
	if st == 2 and is_instance_valid(_hero_state.get("active_car")):
		return _hero_state.get("active_car")
	if st == 5 and is_instance_valid(_hero_state.get("scooter")):
		return _hero_state.get("scooter")
	if st == 6 and is_instance_valid(_hero_state.get("boat")):
		return _hero_state.get("boat")
	return null

func _push_vehicle_input() -> void:
	var v := _active_vehicle()
	if v == null:
		return
	if "touch_steer" in v:
		v.set("touch_steer", -_steer_held)
	if "touch_throttle" in v:
		v.set("touch_throttle",
			1.0 if _gas_held else (-1.0 if _brake_held else 0.0))
	if "touch_brake" in v:
		v.set("touch_brake", _brake_held)

func _input(event: InputEvent) -> void:
	if not visible or _in_vehicle or not _touch_enabled:
		return
	var vp_h := get_viewport_rect().size.y
	_joy_center = Vector2(118.0, vp_h - 118.0)
	if event is InputEventScreenTouch:
		if event.pressed:
			if _joy_touch_idx == -1 and event.position.distance_to(_joy_center) <= _joy_radius * 1.8:
				_joy_touch_idx = event.index
				_update_joy(event.position)
				get_viewport().set_input_as_handled()
		elif event.index == _joy_touch_idx:
			_reset_joy()
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and event.index == _joy_touch_idx:
		_update_joy(event.position)
		get_viewport().set_input_as_handled()

func _update_joy(pos: Vector2) -> void:
	var diff := pos - _joy_center
	if diff.length() > _joy_radius:
		diff = diff.normalized() * _joy_radius
	_joy_knob = diff
	_joy_vec = diff / _joy_radius
	_push_joy()
	queue_redraw()

func _reset_joy() -> void:
	_joy_touch_idx = -1
	_joy_knob = Vector2.ZERO
	_joy_vec = Vector2.ZERO
	_push_joy()
	queue_redraw()

func _push_joy() -> void:
	if _hero:
		_hero.touch_move_input = _joy_vec

func _draw() -> void:
	if _in_vehicle or not _touch_enabled:
		return
	var vp_h := get_viewport_rect().size.y
	_joy_center = Vector2(118.0, vp_h - 118.0)
	draw_circle(_joy_center, _joy_radius, Color(0.08, 0.10, 0.14, 0.28))
	draw_arc(_joy_center, _joy_radius, 0.0, TAU, 40,
		Color(1, 1, 1, 0.35), 2.0, true)
	draw_arc(_joy_center, _joy_radius * 0.62, 0.0, TAU, 32,
		Color(1, 1, 1, 0.14), 1.5, true)
	draw_circle(_joy_center + _joy_knob, 27.0, Color(1, 1, 1, 0.34))
	draw_arc(_joy_center + _joy_knob, 27.0, 0.0, TAU, 32,
		Color(1, 1, 1, 0.55), 2.0, true)
