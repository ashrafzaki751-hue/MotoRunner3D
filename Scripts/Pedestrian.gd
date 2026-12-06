extends Node3D

@export var speed: float = 1.2
var move_direction = 1.0
var sidewalk_offset = 7.2

func _ready():
	if randf() > 0.5:
		move_direction = 1.0
		rotation_degrees.y = 180 # Facing +Z
	else:
		move_direction = -1.0
		rotation_degrees.y = 0 # Facing -Z

func _process(delta):
	# المشي محلياً فوق رصيف القطعة دون الاعتماد على احداثيات العالم الخارجية
	position.z += speed * delta * move_direction
	
	# البقاء داخل نطاق القطعة الخاصة بهم (بين -5m و +5m) لمنع أي طيران في الأفق
	if position.z > 5.0:
		move_direction = -1.0
		rotation_degrees.y = 0
	elif position.z < -5.0:
		move_direction = 1.0
		rotation_degrees.y = 180
