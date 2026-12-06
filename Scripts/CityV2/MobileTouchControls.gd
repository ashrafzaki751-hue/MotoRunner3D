class_name MobileTouchControls
extends Control

## Android & Touch Virtual Joystick + Action Buttons for On-Foot, Bike, Car & Combat.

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

func setup(p_hero: Node3D, p_bike: Node3D, p_state: Node, p_crime: Node, p_ui: Node) -> void:
	_hero = p_hero
	_bike = p_bike
	_hero_state = p_state
	_crime_sys = p_crime
	_game_ui = p_ui
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_buttons()

func _build_buttons() -> void:
	var btn_box := GridContainer.new()
	btn_box.columns = 2
	btn_box.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	btn_box.offset_left = -220.0
	btn_box.offset_top = -340.0
	btn_box.offset_right = -18.0
	btn_box.offset_bottom = -190.0
	btn_box.add_theme_constant_override("h_separation", 8)
	btn_box.add_theme_constant_override("v_separation", 8)
	add_child(btn_box)

	_add_btn(btn_box, "JUMP/BRK", func():
		if _hero_state and _hero_state.state == HeroStateController.HeroState.ON_FOOT and _hero:
			_hero.touch_jump = true
		elif _hero_state and _hero_state.state == HeroStateController.HeroState.ON_BIKE and _bike:
			_bike.touch_brake = true
		elif _hero_state and _hero_state.state == HeroStateController.HeroState.ON_CAR and _hero_state.active_car:
			_hero_state.active_car.touch_brake = true
	, func():
		if _bike: _bike.touch_brake = false
		if _hero_state and _hero_state.active_car: _hero_state.active_car.touch_brake = false
	)
	_add_btn(btn_box, "MOUNT/CAR", func():
		if _hero_state: _hero_state.try_toggle_mount()
	)
	_add_btn(btn_box, "ATTACK", func():
		if _crime_sys: _crime_sys.try_attack()
	)
	_add_btn(btn_box, "WEAPON", func():
		if _crime_sys: _crime_sys.cycle_weapon()
	)
	_add_btn(btn_box, "RELOAD", func():
		if _crime_sys: _crime_sys.try_reload()
	)
	_add_btn(btn_box, "PAUSE", func():
		if _game_ui and _game_ui.has_method("toggle_pause"):
			_game_ui.toggle_pause()
	)

func _add_btn(parent: Node, label: String, on_down: Callable, on_up: Callable = Callable()) -> void:
	var b := Button.new()
	b.text = label
	b.custom_minimum_size = Vector2(92, 40)
	b.button_down.connect(on_down)
	if on_up.is_valid():
		b.button_up.connect(on_up)
	parent.add_child(b)

func _input(event: InputEvent) -> void:
	if not visible:
		return
	var vp_h := get_viewport_rect().size.y
	_joy_center = Vector2(115.0, vp_h - 115.0)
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
	if _bike:
		_bike.touch_steer = -_joy_vec.x
		_bike.touch_throttle = -_joy_vec.y
	if _hero_state and "active_car" in _hero_state and _hero_state.active_car:
		_hero_state.active_car.touch_steer = -_joy_vec.x
		_hero_state.active_car.touch_throttle = -_joy_vec.y
	if _hero_state and "scooter" in _hero_state and _hero_state.scooter:
		_hero_state.scooter.touch_steer = -_joy_vec.x
		_hero_state.scooter.touch_throttle = -_joy_vec.y
	if _hero_state and "boat" in _hero_state and _hero_state.boat:
		_hero_state.boat.touch_steer = -_joy_vec.x
		_hero_state.boat.touch_throttle = -_joy_vec.y

func _draw() -> void:
	var vp_h := get_viewport_rect().size.y
	_joy_center = Vector2(115.0, vp_h - 115.0)
	draw_circle(_joy_center, _joy_radius, Color(0.08, 0.12, 0.18, 0.45))
	draw_arc(_joy_center, _joy_radius, 0.0, TAU, 28, Color(0.55, 0.78, 1.0, 0.65), 2.0)
	draw_circle(_joy_center + _joy_knob, 26.0, Color(0.35, 0.72, 1.0, 0.78))
