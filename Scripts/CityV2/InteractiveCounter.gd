class_name InteractiveCounter
extends Node3D

## Usable service counter / checkout for Task 16 Interactive Buildings & Interiors.
## Handles proximity detection, action prompts, and gameplay feedback.

signal counter_used(counter_name: String, feedback_text: String)

@export var counter_name: String = "Service Counter"
@export var prompt_text: String = "تفاعل [E]"
@export var feedback_message: String = "تمت الخدمة بنجاح"
@export var trigger_radius: float = 2.2

var _interact_area: Area3D = null
var _hero_in_range: bool = false

func _ready() -> void:
	_interact_area = Area3D.new()
	_interact_area.name = "CounterTriggerArea"
	_interact_area.collision_layer = 0
	_interact_area.collision_mask = 4 # Hero layer
	var col := CollisionShape3D.new()
	var shp := SphereShape3D.new()
	shp.radius = trigger_radius
	col.shape = shp
	col.position = Vector3(0.0, 1.0, 0.0)
	_interact_area.add_child(col)
	add_child(_interact_area)

	_interact_area.body_entered.connect(_on_body_entered)
	_interact_area.body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node3D) -> void:
	if body.name.begins_with("Hero") or body.is_in_group("player"):
		_hero_in_range = true
		InteriorManager.register_interactable(self, prompt_text)

func _on_body_exited(body: Node3D) -> void:
	if body.name.begins_with("Hero") or body.is_in_group("player"):
		_hero_in_range = false
		InteriorManager.unregister_interactable(self)

func get_prompt() -> String:
	return prompt_text

func interact() -> void:
	counter_used.emit(counter_name, feedback_message)
	InteriorManager.show_feedback(feedback_message)
