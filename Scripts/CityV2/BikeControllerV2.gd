class_name BikeControllerV2
extends CharacterBody3D

const FleetRegistry := preload("res://Scripts/CityV2/VehicleFleetRegistry.gd")
const WheelRigScript := preload("res://Scripts/CityV2/WheelRig.gd")
@export var bike_category: String = "sport"

## Independent free-drive motorcycle controller for CityV2_PlayableTest.tscn.
## Uses WASD / Arrow keys + Space without modifying project.godot InputMap or Player.gd.

@export var max_forward_speed: float = 32.0   # ~115 km/h
@export var max_reverse_speed: float = 8.0
@export var accel_rate: float = 16.0
@export var brake_decel: float = 30.0
@export var coast_decel: float = 6.5
@export var turn_speed: float = 2.1
@export var gravity: float = 24.0
@export var max_lean_deg: float = 24.0

var bike_pivot: Node3D = null
var chase_cam: Camera3D = null

var current_speed: float = 0.0
var _lean_angle: float = 0.0
var _base_fov: float = 64.0
var fuel_speed_scale: float = 1.0
var headlight_on: bool = false
var _headlight: SpotLight3D = null
var _taillight_mat: StandardMaterial3D = null
var last_wall_impact_speed: float = 0.0
var _wheel_rig: RefCounted = null # Program 3 A2: spin + fork steer (visual only)

# Optional scripted/touch input overrides
var auto_throttle: float = 0.0
var auto_steer: float = 0.0
var auto_brake: bool = false
var use_auto_input: bool = false
var touch_throttle: float = 0.0
var touch_steer: float = 0.0
var touch_brake: bool = false

func _ready() -> void:
	if bike_pivot == null:
		bike_pivot = get_node_or_null("BikePivot")
	if chase_cam == null:
		chase_cam = get_node_or_null("ChaseCamera")
	floor_max_angle = deg_to_rad(45.0)
	floor_snap_length = 0.35
	if chase_cam:
		_base_fov = chase_cam.fov
		chase_cam.current = true
	_setup_bike_lights()
	if bike_pivot and bike_pivot.get_node_or_null("bike") != null:
		set_bike_category(bike_category)
	elif bike_pivot and _wheel_rig == null:
		# Scooter path: visual already built by DriveableScooterV2.
		for ch in bike_pivot.get_children():
			if ch is Node3D and ch.name.begins_with("VehicleVisual"):
				_wheel_rig = WheelRigScript.attach(ch, true)
				break

func set_bike_category(cat: String) -> void:
	bike_category = cat
	var spec: Dictionary = FleetRegistry.get_bike_spec(cat)
	max_forward_speed = float(spec["max_spd"])
	accel_rate = float(spec["accel"])
	turn_speed = float(spec["turn"])
	max_lean_deg = float(spec["lean"])
	if bike_pivot == null:
		return
	for ch in bike_pivot.get_children():
		if ch.name in ["SeatAnchor", "BikeHeadlight", "BikeTaillight"]:
			continue
		ch.queue_free()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261203
	var vis := FleetRegistry.build_normalized_vehicle(cat, true, rng, false)
	bike_pivot.add_child(vis)
	_wheel_rig = WheelRigScript.attach(vis, true)

func _setup_bike_lights() -> void:
	var host := bike_pivot if bike_pivot else self
	_headlight = SpotLight3D.new()
	_headlight.name = "BikeHeadlight"
	_headlight.position = Vector3(0.0, 0.92, -0.85)
	_headlight.rotation_degrees = Vector3(-6.0, 0.0, 0.0)
	_headlight.light_color = Color(1.0, 0.96, 0.85)
	_headlight.light_energy = 2.4
	_headlight.spot_range = 36.0
	_headlight.spot_angle = 32.0
	_headlight.shadow_enabled = false
	_headlight.visible = headlight_on
	host.add_child(_headlight)

	var tail := MeshInstance3D.new()
	tail.name = "BikeTaillight"
	var bm := BoxMesh.new()
	bm.size = Vector3(0.18, 0.07, 0.06)
	_taillight_mat = StandardMaterial3D.new()
	_taillight_mat.albedo_color = Color(0.55, 0.04, 0.04)
	_taillight_mat.emission_enabled = true
	_taillight_mat.emission = Color(1.0, 0.08, 0.05)
	_taillight_mat.emission_energy_multiplier = 0.6
	tail.mesh = bm
	tail.material_override = _taillight_mat
	tail.position = Vector3(0.0, 0.78, 0.92)
	host.add_child(tail)

func set_headlight_enabled(enabled: bool) -> void:
	headlight_on = enabled
	if _headlight:
		_headlight.visible = enabled

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_L:
		set_headlight_enabled(not headlight_on)

func _physics_process(delta: float) -> void:
	var throttle := 0.0
	var steer := 0.0
	var braking := false

	if use_auto_input:
		throttle = auto_throttle
		steer = auto_steer
		braking = auto_brake
	else:
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			throttle += 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			throttle -= 1.0
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			steer += 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			steer -= 1.0
		braking = Input.is_key_pressed(KEY_SPACE) or touch_brake
		if absf(touch_throttle) > 0.01:
			throttle = clampf(throttle + touch_throttle, -1.0, 1.0)
		if absf(touch_steer) > 0.01:
			steer = clampf(steer + touch_steer, -1.0, 1.0)

	var effective_max := max_forward_speed * clampf(fuel_speed_scale, 0.45, 1.0)

	# Longitudinal acceleration / braking / reverse
	if braking:
		current_speed = move_toward(current_speed, 0.0, brake_decel * delta)
	elif throttle > 0.0:
		if current_speed < 0.0:
			current_speed = move_toward(current_speed, 0.0, brake_decel * delta)
		else:
			current_speed = move_toward(current_speed, effective_max, accel_rate * delta)
	elif throttle < 0.0:
		if current_speed > 0.5:
			current_speed = move_toward(current_speed, 0.0, brake_decel * delta)
		else:
			current_speed = move_toward(current_speed, -max_reverse_speed, accel_rate * 0.7 * delta)
	else:
		current_speed = move_toward(current_speed, 0.0, coast_decel * delta)

	# Speed-dependent steering
	var speed_abs := absf(current_speed)
	var steer_factor := clampf(speed_abs / 4.0, 0.0, 1.0)
	var dir_sign := 1.0 if current_speed >= 0.0 else -1.0
	if speed_abs > 0.2:
		rotation.y += steer * turn_speed * steer_factor * dir_sign * delta

	# Horizontal velocity along bike's forward (-Z)
	var forward_dir := -global_transform.basis.z
	velocity.x = forward_dir.x * current_speed
	velocity.z = forward_dir.z * current_speed

	# Gravity
	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = -0.1

	move_and_slide()

	# Damp speed on wall/building collision & record impact
	if is_on_wall() and absf(current_speed) > 4.0:
		last_wall_impact_speed = absf(current_speed)
		current_speed *= 0.35

	if _taillight_mat:
		var is_braking_vis := braking or (throttle < -0.1 and current_speed > 0.5)
		_taillight_mat.emission_energy_multiplier = 4.5 if is_braking_vis else (1.2 if headlight_on else 0.4)

	# Visual bike lean when turning + subtle suspension pitch on accel/brake
	var target_lean := steer * max_lean_deg * steer_factor * dir_sign
	_lean_angle = lerpf(_lean_angle, target_lean, clampf(10.0 * delta, 0.0, 1.0))
	var target_pitch := 0.0
	if braking and speed_abs > 1.0:
		target_pitch = -3.2 # Front fork dive on braking
	elif throttle > 0.1 and speed_abs < max_forward_speed * 0.85:
		target_pitch = 2.4 # Rear squat on acceleration
	if bike_pivot:
		bike_pivot.rotation_degrees.z = _lean_angle
		bike_pivot.rotation_degrees.x = lerpf(bike_pivot.rotation_degrees.x, target_pitch, clampf(8.0 * delta, 0.0, 1.0))

	# Wheel roll = ground speed / radius; front wheel + fork yaw with
	# steering and return smoothly (visual only, physics untouched).
	if _wheel_rig != null:
		_wheel_rig.update(delta, current_speed,
			WheelRigScript.steer_from_input(steer, speed_abs, true))

	# Smooth chase camera FOV & subtle look-ahead
	if chase_cam:
		var speed_ratio := clampf(absf(current_speed) / max_forward_speed, 0.0, 1.0)
		chase_cam.fov = lerpf(chase_cam.fov, _base_fov + 12.0 * speed_ratio, clampf(6.0 * delta, 0.0, 1.0))

func get_speed_kmh() -> float:
	return absf(current_speed) * 3.6
