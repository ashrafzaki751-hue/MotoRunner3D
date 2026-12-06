class_name InteractiveDoor
extends Node3D

const InteriorTexGen = preload("res://Scripts/CityV2/InteriorTextureGenerator.gd")

## Interactive double or single door for Task 16 Interactive Buildings & Interiors.
## Provides smooth swinging animation, collision updates, and interaction prompts.

signal door_state_changed(is_open: bool)

@export var is_open: bool = false
@export var is_double_door: bool = true
@export var open_angle_deg: float = 90.0
@export var door_width: float = 1.15
@export var door_height: float = 2.6
@export var prompt_text_open: String = "فتح الباب [E]"
@export var prompt_text_close: String = "إغلاق الباب [E]"

var _left_wing: Node3D = null
var _right_wing: Node3D = null
var _left_col: CollisionShape3D = null
var _right_col: CollisionShape3D = null
var _interact_area: Area3D = null
var _is_animating: bool = false

func _ready() -> void:
	_build_door_geometry()
	_update_wings_transform(is_open, true)

func _build_door_geometry() -> void:
	var glass_mat := InteriorTexGen.get_door_glass_material()
	var metal_mat := InteriorTexGen.get_interior_metal_material()

	# Left wing pivot at x = -door_width
	_left_wing = Node3D.new()
	_left_wing.name = "LeftWing"
	_left_wing.position = Vector3(-door_width, 0.0, 0.0)
	add_child(_left_wing)

	var left_body := StaticBody3D.new()
	left_body.name = "LeftDoorBody"
	_left_wing.add_child(left_body)

	_left_col = CollisionShape3D.new()
	var col_box := BoxShape3D.new()
	col_box.size = Vector3(door_width, door_height, 0.08)
	_left_col.shape = col_box
	_left_col.position = Vector3(door_width * 0.5, door_height * 0.5, 0.0)
	left_body.add_child(_left_col)

	# Left glass panel
	var l_glass := MeshInstance3D.new()
	var l_box := BoxMesh.new()
	l_box.size = Vector3(door_width * 0.92, door_height * 0.92, 0.04)
	l_glass.mesh = l_box
	l_glass.material_override = glass_mat
	l_glass.position = Vector3(door_width * 0.5, door_height * 0.5, 0.0)
	_left_wing.add_child(l_glass)

	# Left frame & brass handle
	var l_frame := MeshInstance3D.new()
	var lf_box := BoxMesh.new()
	lf_box.size = Vector3(door_width, door_height, 0.07)
	l_frame.mesh = lf_box
	l_frame.material_override = metal_mat
	l_frame.position = Vector3(door_width * 0.5, door_height * 0.5, 0.0)
	# Push handle
	var l_handle := MeshInstance3D.new()
	var lh_box := BoxMesh.new()
	lh_box.size = Vector3(0.06, 0.45, 0.12)
	l_handle.mesh = lh_box
	l_handle.material_override = metal_mat
	l_handle.position = Vector3(door_width * 0.88, door_height * 0.45, 0.0)
	_left_wing.add_child(l_handle)

	if is_double_door:
		# Right wing pivot at x = +door_width
		_right_wing = Node3D.new()
		_right_wing.name = "RightWing"
		_right_wing.position = Vector3(door_width, 0.0, 0.0)
		add_child(_right_wing)

		var right_body := StaticBody3D.new()
		right_body.name = "RightDoorBody"
		_right_wing.add_child(right_body)

		_right_col = CollisionShape3D.new()
		var r_col_box := BoxShape3D.new()
		r_col_box.size = Vector3(door_width, door_height, 0.08)
		_right_col.shape = r_col_box
		_right_col.position = Vector3(-door_width * 0.5, door_height * 0.5, 0.0)
		right_body.add_child(_right_col)

		var r_glass := MeshInstance3D.new()
		var r_box := BoxMesh.new()
		r_box.size = Vector3(door_width * 0.92, door_height * 0.92, 0.04)
		r_glass.mesh = r_box
		r_glass.material_override = glass_mat
		r_glass.position = Vector3(-door_width * 0.5, door_height * 0.5, 0.0)
		_right_wing.add_child(r_glass)

		var r_handle := MeshInstance3D.new()
		var rh_box := BoxMesh.new()
		rh_box.size = Vector3(0.06, 0.45, 0.12)
		r_handle.mesh = rh_box
		r_handle.material_override = metal_mat
		r_handle.position = Vector3(-door_width * 0.88, door_height * 0.45, 0.0)
		_right_wing.add_child(r_handle)

	# Interaction trigger area
	_interact_area = Area3D.new()
	_interact_area.name = "DoorInteractArea"
	_interact_area.collision_layer = 0
	_interact_area.collision_mask = 4 # Hero layer
	var a_col := CollisionShape3D.new()
	var a_shp := BoxShape3D.new()
	a_shp.size = Vector3(door_width * 2.8, 3.0, 3.2)
	a_col.shape = a_shp
	a_col.position = Vector3(0.0, 1.5, 0.0)
	_interact_area.add_child(a_col)
	add_child(_interact_area)

	_interact_area.body_entered.connect(_on_body_entered)
	_interact_area.body_exited.connect(_on_body_exited)

var _hero_in_range: bool = false

func _on_body_entered(body: Node3D) -> void:
	if body.name.begins_with("Hero") or body.is_in_group("player"):
		_hero_in_range = true
		InteriorManager.register_interactable(self, get_prompt())

func _on_body_exited(body: Node3D) -> void:
	if body.name.begins_with("Hero") or body.is_in_group("player"):
		_hero_in_range = false
		InteriorManager.unregister_interactable(self)

func get_prompt() -> String:
	return prompt_text_close if is_open else prompt_text_open

func interact() -> void:
	if _is_animating:
		return
	toggle_door()

func toggle_door() -> void:
	is_open = not is_open
	_is_animating = true
	var target_left := deg_to_rad(-open_angle_deg if is_open else 0.0)
	var target_right := deg_to_rad(open_angle_deg if is_open else 0.0)

	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(_left_wing, "rotation:y", target_left, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if _right_wing:
		tween.tween_property(_right_wing, "rotation:y", target_right, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.chain().tween_callback(func():
		_is_animating = false
		door_state_changed.emit(is_open)
		if _hero_in_range:
			InteriorManager.update_prompt(self, get_prompt())
	)

func _update_wings_transform(open: bool, immediate: bool = false) -> void:
	if _left_wing:
		var target_l := deg_to_rad(-open_angle_deg if open else 0.0)
		_left_wing.rotation.y = target_l
	if _right_wing:
		var target_r := deg_to_rad(open_angle_deg if open else 0.0)
		_right_wing.rotation.y = target_r
