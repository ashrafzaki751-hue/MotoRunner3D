extends Marker3D

## Lightweight free-fly preview camera for inspecting OpenWorld.tscn on Windows.
## Supports WASD/Arrows to move, Shift for fast fly, and right-mouse drag to look around.

@export var move_speed: float = 35.0
var _yaw: float = 0.0
var _pitch: float = 0.0

func _ready() -> void:
	_yaw = rotation.y
	_pitch = rotation.x

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_yaw -= event.relative.x * 0.004
		_pitch = clampf(_pitch - event.relative.y * 0.004, -1.35, 1.35)
		rotation = Vector3(_pitch, _yaw, 0.0)

func _process(delta: float) -> void:
	var dir := Vector3.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): dir.z -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): dir.z += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): dir.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): dir.x += 1.0
	if Input.is_key_pressed(KEY_E): dir.y += 1.0
	if Input.is_key_pressed(KEY_Q): dir.y -= 1.0

	if dir != Vector3.ZERO:
		var spd := move_speed * (2.5 if Input.is_key_pressed(KEY_SHIFT) else 1.0)
		global_position += (global_transform.basis * dir.normalized()) * spd * delta
