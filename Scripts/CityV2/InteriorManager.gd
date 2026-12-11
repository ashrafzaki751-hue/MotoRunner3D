class_name InteriorManager
extends Node3D

# Polish item 1: loaded on first interior build, not preloaded — its
# parse (plus texture-generator/door/counter preloads) no longer sits
# in the main scene's load cascade. InteriorType values below are
# InteractiveInterior.InteriorType: CAFE=0 RESTAURANT=1 GROCERY=2 BOUTIQUE=3.
const _INTERIOR_SCRIPT_PATH := "res://Scripts/CityV2/InteractiveInterior.gd"
var _interior_script: Script = null

## Central manager for Task 16 Interactive Buildings & Interiors.
## Manages 4 accessible commercial interiors (Cafe, Restaurant, Grocery, Boutique),
## seamless entrance doorways, HUD interaction prompts, mobile touch support, and interior streaming.

static var instance: InteriorManager = null

@export var hero_path: NodePath = NodePath("../HeroV3")

var _hero: Node3D = null
var _interiors: Array = []
# Polish item 1 (slow start): interiors are distance-built. All four sit
# 700 m+ from the Financial spawn and only become visible at 42 m
# (set_streamed_state), yet all four were built inside _ready. Each now
# builds when the hero first comes within BUILD_DIST (hundreds of metres
# before it can be seen or entered) and stays built, as before.
const _BUILD_DIST: float = 320.0
var _pending_defs: Array = []
var _build_check_timer: float = 0.0
var _registered_interactables: Dictionary = {} # Object -> prompt String
var _active_interactable: Object = null

# HUD Elements
var _prompt_btn: Button = null
var _feedback_label: Label = null
var _feedback_timer: float = 0.0

static func register_interactable(obj: Object, prompt: String) -> void:
	if instance:
		instance._registered_interactables[obj] = prompt

static func unregister_interactable(obj: Object) -> void:
	if instance:
		instance._registered_interactables.erase(obj)
		if instance._active_interactable == obj:
			instance._active_interactable = null

static func update_prompt(obj: Object, prompt: String) -> void:
	if instance:
		instance._registered_interactables[obj] = prompt

static func show_feedback(msg: String) -> void:
	if instance:
		instance._display_feedback(msg)

func _enter_tree() -> void:
	instance = self

func _exit_tree() -> void:
	if instance == self:
		instance = null

func _ready() -> void:
	_hero = get_node_or_null(hero_path)
	_pending_defs = _interior_defs()
	_create_hud_ui()
	_update_pending_builds() # builds immediately if spawned next to one

## -----------------------------------------------------------------------------
## 1. SPAWN 4 ACCESSIBLE INTERIORS IN WORLD SPACE
## -----------------------------------------------------------------------------
func _interior_defs() -> Array:
	return [
		{
			"type": 0,
			"name": "مقهى الشاطئ (Coastal Cafe)",
			"pos": Vector3(-434.6, 0.22, -921.0),
			"rot_y": -90.0
		},
		{
			"type": 1,
			"name": "مطعم المأكولات البحرية (Seafood Restaurant)",
			"pos": Vector3(-534.6, 0.22, -921.0),
			"rot_y": -90.0
		},
		{
			"type": 2,
			"name": "سوبرماركت التموينات (Fresh Market & Grocery)",
			"pos": Vector3(-165.4, 0.24, -179.0),
			"rot_y": 90.0
		},
		{
			"type": 3,
			"name": "بوتيك الأزياء العصرية (Fashion Boutique)",
			"pos": Vector3(-134.6, 0.24, -179.0),
			"rot_y": -90.0
		}
	]

func _build_interior(d: Dictionary) -> void:
	if _interior_script == null:
		_interior_script = load(_INTERIOR_SCRIPT_PATH)
	var interior: Node3D = _interior_script.new()
	interior.name = "Interior_" + str(d["name"])
	interior.interior_type = d["type"]
	interior.interior_name_ar = d["name"]
	interior.position = d["pos"]
	interior.rotation_degrees.y = d["rot_y"]
	add_child(interior)
	_interiors.append(interior)

func _update_pending_builds() -> void:
	if _pending_defs.is_empty() or not is_instance_valid(_hero):
		return
	var hero_pos: Vector3 = _hero.global_position
	var still_pending: Array = []
	for d in _pending_defs:
		if hero_pos.distance_to(d["pos"]) <= _BUILD_DIST:
			_build_interior(d)
		else:
			still_pending.append(d)
	_pending_defs = still_pending

## Synchronous completion (auto-test harnesses): the old _ready world.
func build_all_now() -> void:
	for d in _pending_defs:
		_build_interior(d)
	_pending_defs.clear()

## -----------------------------------------------------------------------------
## 2. HUD PROMPTS & TOUCH INTERACTION UI
## -----------------------------------------------------------------------------
func _create_hud_ui() -> void:
	var hud := get_node_or_null("../HUD")
	if not hud:
		return

	# 1. Sleek rounded Interaction Button / Pill (Center-Bottom)
	_prompt_btn = Button.new()
	_prompt_btn.name = "InteriorInteractButton"
	_prompt_btn.text = "تفاعل [E]"
	_prompt_btn.custom_minimum_size = Vector2(240, 56)
	_prompt_btn.anchor_left = 0.5
	_prompt_btn.anchor_right = 0.5
	_prompt_btn.anchor_top = 0.82
	_prompt_btn.anchor_bottom = 0.82
	_prompt_btn.offset_left = -120
	_prompt_btn.offset_right = 120
	_prompt_btn.offset_top = -28
	_prompt_btn.offset_bottom = 28
	_prompt_btn.visible = false
	_prompt_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	_prompt_btn.pressed.connect(_on_prompt_pressed)
	hud.add_child(_prompt_btn)

	# 2. Feedback Notification Toast Banner (Top-Center)
	_feedback_label = Label.new()
	_feedback_label.name = "InteriorFeedbackBanner"
	_feedback_label.text = ""
	_feedback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_feedback_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_feedback_label.anchor_left = 0.5
	_feedback_label.anchor_right = 0.5
	_feedback_label.anchor_top = 0.12
	_feedback_label.anchor_bottom = 0.12
	_feedback_label.offset_left = -260
	_feedback_label.offset_right = 260
	_feedback_label.offset_top = -22
	_feedback_label.offset_bottom = 22
	_feedback_label.visible = false
	_feedback_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(_feedback_label)

func _display_feedback(msg: String) -> void:
	if _feedback_label:
		_feedback_label.text = msg
		_feedback_label.visible = true
		_feedback_timer = 3.5

## -----------------------------------------------------------------------------
## 3. INPUT HANDLING (E Key & Touch Button)
## -----------------------------------------------------------------------------
func _has_vehicle_interact_priority() -> bool:
	var hsc := get_node_or_null(NodePath("../HeroStateController"))
	if hsc == null:
		return false
	if "state" in hsc and int(hsc.state) != 0:
		return true
	if hsc.has_method("get_nearest_interact_prompt") and str(hsc.get_nearest_interact_prompt()) != "":
		return true
	return false

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_E:
			if _has_vehicle_interact_priority():
				return
			if _active_interactable and _active_interactable.has_method("interact"):
				_active_interactable.interact()
				get_viewport().set_input_as_handled()

func _on_prompt_pressed() -> void:
	if _active_interactable and _active_interactable.has_method("interact"):
		_active_interactable.interact()

## -----------------------------------------------------------------------------
## 4. PROCESS: STREAMING LOD & NEAREST INTERACTABLE SELECTION
## -----------------------------------------------------------------------------
func _process(delta: float) -> void:
	if not is_instance_valid(_hero):
		_hero = get_node_or_null(hero_path)
		return

	var hero_pos: Vector3 = _hero.global_position

	_build_check_timer -= delta
	if _build_check_timer <= 0.0:
		_build_check_timer = 0.25
		_update_pending_builds()

	# 1. Update Interior Streaming (35m activate / 45m deactivate)
	for interior: Node3D in _interiors:
		var dist: float = interior.global_position.distance_to(hero_pos)
		if interior.has_method("set_streamed_state"):
			interior.set_streamed_state(dist <= 42.0)

	# 2. Select Nearest Registered Interactable
	var nearest_obj: Object = null
	var nearest_dist := 9999.0

	for obj in _registered_interactables.keys():
		if not is_instance_valid(obj):
			continue
		var n := obj as Node3D
		if n:
			var d := n.global_position.distance_to(hero_pos)
			if d < nearest_dist:
				nearest_dist = d
				nearest_obj = obj

	_active_interactable = nearest_obj
	if _prompt_btn:
		if not _has_vehicle_interact_priority() and _active_interactable and _registered_interactables.has(_active_interactable):
			_prompt_btn.text = _registered_interactables[_active_interactable]
			_prompt_btn.visible = true
		else:
			_prompt_btn.visible = false

	# 3. Update Feedback Toast Timer
	if _feedback_timer > 0.0:
		_feedback_timer -= delta
		if _feedback_timer <= 0.0 and _feedback_label:
			_feedback_label.visible = false
