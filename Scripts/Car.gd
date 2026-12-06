extends Area3D

@export var speed: float = 12.0
@export var max_z_travel: float = 6.0 # Keep car within safe pattern envelope so it never invades adjacent patterns
var move_direction = 1.0
var lane_offset = 0.0
var rot_offset = 0.0

func _ready():
	body_entered.connect(_on_body_entered)
	
	var car_audio = AudioStreamPlayer3D.new()
	car_audio.stream = load("res://Assets/Audio/car.mp3")
	car_audio.autoplay = false
	car_audio.max_distance = 25.0
	car_audio.unit_size = 4.0
	car_audio.volume_db = -8.0
	add_child(car_audio)

func _process(delta):
	if not visible:
		return
	# Move car smoothly within bounded local Z travel so it cannot drift into adjacent patterns
	position.z = clampf(position.z + speed * delta * move_direction, -max_z_travel, max_z_travel)

func _on_body_entered(body):
	if body.name == "player" or body is CharacterBody3D:
		if body.has_method("die"):
			body.die(self)

func collect():
	hide()
	var col = get_node_or_null("CollisionShape3D")
	if col:
		col.set_deferred("disabled", true)
