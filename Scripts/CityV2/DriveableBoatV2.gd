class_name DriveableBoatV2
extends Node3D

## Driveable Marina Motorboat with water buoyancy, steering, water-boundary containment & safe dock exit.

@export var max_forward_speed: float = 24.0
@export var max_reverse_speed: float = 7.0
@export var accel_rate: float = 10.5
@export var brake_decel: float = 14.0
@export var turn_speed: float = 1.65

var current_speed: float = 0.0
var is_player_controlled: bool = false
var seat_anchor: Marker3D
var chase_cam: Camera3D
var _hull_pivot: Node3D
var _t: float = 0.0

var touch_throttle: float = 0.0
var touch_steer: float = 0.0
var touch_brake: bool = false
var use_auto_input: bool = false
var auto_throttle: float = 0.0
var auto_steer: float = 0.0

func _ready() -> void:
	position = Vector3(926.0, -0.32, -250.0)
	_build_visual_hull()

	seat_anchor = Marker3D.new()
	seat_anchor.name = "BoatSeatAnchor"
	seat_anchor.position = Vector3(0.0, 0.72, 0.25)
	_hull_pivot.add_child(seat_anchor)

	chase_cam = Camera3D.new()
	chase_cam.name = "BoatChaseCamera"
	chase_cam.far = 1400.0
	chase_cam.position = Vector3(0.0, 3.1, 6.8)
	chase_cam.rotation_degrees = Vector3(-14.0, 0.0, 0.0)
	add_child(chase_cam)
	set_physics_process(false)

func _build_visual_hull() -> void:
	_hull_pivot = Node3D.new()
	_hull_pivot.name = "HullPivot"
	add_child(_hull_pivot)

	var hull_mat := StandardMaterial3D.new()
	hull_mat.albedo_color = Color(0.95, 0.96, 0.98)
	hull_mat.roughness = 0.28

	var trim_mat := StandardMaterial3D.new()
	trim_mat.albedo_color = Color(0.08, 0.24, 0.48)
	trim_mat.roughness = 0.35

	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.10, 0.16, 0.22, 0.85)
	glass_mat.roughness = 0.10
	glass_mat.metallic = 0.25

	var hull := MeshInstance3D.new()
	var hm := BoxMesh.new(); hm.size = Vector3(2.3, 0.82, 5.8)
	hull.mesh = hm; hull.material_override = hull_mat; hull.position = Vector3(0.0, 0.35, 0.0)
	_hull_pivot.add_child(hull)

	var bow := MeshInstance3D.new()
	var bm := PrismMesh.new(); bm.size = Vector3(2.2, 0.80, 1.8)
	bow.mesh = bm; bow.material_override = hull_mat
	bow.position = Vector3(0.0, 0.36, -3.7)
	bow.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	_hull_pivot.add_child(bow)

	var deck := MeshInstance3D.new()
	var dm := BoxMesh.new(); dm.size = Vector3(2.0, 0.14, 4.4)
	deck.mesh = dm; deck.material_override = trim_mat; deck.position = Vector3(0.0, 0.78, 0.2)
	_hull_pivot.add_child(deck)

	var ws := MeshInstance3D.new()
	var wm := BoxMesh.new(); wm.size = Vector3(1.75, 0.48, 0.12)
	ws.mesh = wm; ws.material_override = glass_mat
	ws.position = Vector3(0.0, 1.05, -0.95); ws.rotation_degrees.x = -26.0
	_hull_pivot.add_child(ws)

func enter_player_control() -> void:
	is_player_controlled = true
	current_speed = 0.0
	set_physics_process(true)

func exit_player_control() -> void:
	is_player_controlled = false
	current_speed = 0.0
	touch_throttle = 0.0; touch_steer = 0.0; touch_brake = false
	set_physics_process(false)

func get_safe_exit_pos() -> Vector3:
	# Place player safely on the Grand Marina quay/pier edge (x <= 912.0 if near quay, else right beside boat)
	if global_position.x < 932.0 and global_position.z > -900.0:
		return Vector3(909.5, 0.55, clampf(global_position.z, -650.0, -140.0))
	return global_position + Vector3(-2.2, 0.9, 0.0)

func get_speed_kmh() -> float:
	return absf(current_speed) * 3.6

func _physics_process(delta: float) -> void:
	_t += delta
	if not is_player_controlled:
		return
	var throttle := 0.0
	var steer := 0.0
	var braking := false
	if use_auto_input:
		throttle = auto_throttle; steer = auto_steer
	else:
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): throttle += 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): throttle -= 1.0
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): steer += 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): steer -= 1.0
		braking = Input.is_key_pressed(KEY_SPACE) or touch_brake
		if absf(touch_throttle) > 0.01: throttle = clampf(throttle + touch_throttle, -1.0, 1.0)
		if absf(touch_steer) > 0.01: steer = clampf(steer + touch_steer, -1.0, 1.0)

	if braking:
		current_speed = move_toward(current_speed, 0.0, brake_decel * delta)
	elif throttle > 0.0:
		current_speed = move_toward(current_speed, max_forward_speed, accel_rate * delta)
	elif throttle < 0.0:
		current_speed = move_toward(current_speed, -max_reverse_speed, accel_rate * 0.7 * delta)
	else:
		current_speed = move_toward(current_speed, 0.0, 4.0 * delta)

	var spd_abs := absf(current_speed)
	if spd_abs > 0.25:
		rotation.y += steer * turn_speed * clampf(spd_abs / 4.0, 0.2, 1.0) * delta

	var fwd := -global_transform.basis.z
	var next_pos := global_position + Vector3(fwd.x, 0.0, fwd.z) * current_speed * delta
	# Water-boundary containment: prevent penetrating mainland quay (x < 919) when south of north ocean (z > -945)
	if next_pos.z > -945.0 and next_pos.x < 919.0:
		next_pos.x = 919.0
		current_speed *= 0.25
	next_pos.y = -0.32 + sin(_t * 2.2) * 0.05
	global_position = next_pos

	if _hull_pivot:
		_hull_pivot.rotation_degrees.z = lerpf(_hull_pivot.rotation_degrees.z, steer * 8.0 * clampf(spd_abs / 12.0, 0.0, 1.0), 6.0 * delta)
		_hull_pivot.rotation_degrees.x = lerpf(_hull_pivot.rotation_degrees.x, clampf(current_speed * 0.16, -2.0, 4.5), 5.0 * delta)
