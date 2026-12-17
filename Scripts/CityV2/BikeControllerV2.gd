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
var headlight_on: bool = true # Phase 3 WS-B: daytime running light (permanent daytime)
var _headlight: SpotLight3D = null
var _taillight_mat: StandardMaterial3D = null
var last_wall_impact_speed: float = 0.0
var _impact_damp_cd: float = 0.0 # P10-2A scrape-proof impact damping
var _grip: float = 1.0 # P10-2A weather grip (1 dry, ~0.72 rain)
var _atm: Node = null
var _grip_tick: int = 0
var _exhaust: GPUParticles3D = null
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
	_headlight.light_energy = 1.6 # DRL level in daylight; lens emissive carries the read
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
	# Phase 3 WS-B: exhaust vapour puffs (SFX-only game, visual cue
	# for throttle). FIX WS-A: this was CPUParticles3D while the
	# per-tick throttle scaling below assigned amount_ratio, a
	# GPUParticles3D-only property -- every physics tick while
	# mounted raised "Invalid assignment of property 'amount_ratio'
	# ... on CPUParticles3D" (272 errors in Ashraf's session, error
	# spam stalling the game). Converted to GPUParticles3D like the
	# Phase 6 car exhaust: 18 quads, one draw, amount_ratio scaling.
	_exhaust = GPUParticles3D.new()
	_exhaust.name = "BikeExhaust"
	_exhaust.amount = 18
	_exhaust.lifetime = 0.55
	_exhaust.local_coords = false
	_exhaust.emitting = false
	_exhaust.position = Vector3(0.16, 0.34, 0.92)
	var epm := ParticleProcessMaterial.new()
	epm.direction = Vector3(0.15, 0.35, 1.0)
	epm.spread = 14.0
	epm.initial_velocity_min = 1.4
	epm.initial_velocity_max = 2.6
	epm.gravity = Vector3(0, 0.7, 0)
	epm.scale_min = 0.35
	epm.scale_max = 0.85
	epm.color = Color(0.82, 0.85, 0.88, 0.32)
	_exhaust.process_material = epm
	var eq := QuadMesh.new()
	eq.size = Vector2(0.16, 0.16)
	var em := StandardMaterial3D.new()
	em.albedo_color = Color(0.82, 0.85, 0.88, 0.30)
	em.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	em.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	em.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	eq.material = em
	_exhaust.draw_pass_1 = eq
	_exhaust.visibility_range_end = 45.0
	host.add_child(_exhaust)

func set_headlight_enabled(enabled: bool) -> void:
	headlight_on = enabled
	if _headlight:
		_headlight.visible = enabled

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_L:
		set_headlight_enabled(not headlight_on)

func _physics_process(delta: float) -> void:
	# P10-2A weather grip: rain lengthens braking and softens steering
	# authority (never top speed -- the bike still goes, it just needs
	# more road). Atmosphere publishes grip_factor; dry = exactly 1.
	_grip_tick += 1
	if _grip_tick % 30 == 1:
		if _atm == null or not is_instance_valid(_atm):
			_atm = get_tree().get_first_node_in_group("atmosphere")
		_grip = clampf(float(_atm.get("grip_factor")), 0.55, 1.0) \
			if _atm != null and "grip_factor" in _atm else 1.0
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
		current_speed = move_toward(current_speed, 0.0, brake_decel * lerpf(0.62, 1.0, _grip) * delta)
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
		rotation.y += steer * turn_speed * steer_factor * dir_sign * lerpf(0.78, 1.0, _grip) * delta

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

	# P10-2A (WS2 flag): the old rule multiplied speed by 0.35 EVERY
	# physics tick while touching anything, so scraping a kerb/planter/
	# parked car collapsed speed to walking pace and it never climbed
	# while contact lasted -- same bug WS2 fixed on cars. Now only a
	# genuine into-wall impact (slide normal opposing travel) damps,
	# once per 0.5 s, proportional to how head-on it was. Scrapes
	# slide along and keep their speed.
	_impact_damp_cd = maxf(_impact_damp_cd - delta, 0.0)
	if is_on_wall() and absf(current_speed) > 4.0 and _impact_damp_cd <= 0.0:
		var into := 0.0
		for i in get_slide_collision_count():
			var n := get_slide_collision(i).get_normal()
			n.y = 0.0
			if n.length_squared() > 0.01:
				into = maxf(into, -n.normalized().dot(forward_dir) \
					* (1.0 if current_speed >= 0.0 else -1.0))
		if into > 0.45:
			last_wall_impact_speed = absf(current_speed)
			current_speed *= lerpf(0.72, 0.30, clampf((into - 0.45) / 0.55, 0.0, 1.0))
			_impact_damp_cd = 0.5

	if _taillight_mat:
		var is_braking_vis := braking or (throttle < -0.1 and current_speed > 0.5)
		_taillight_mat.emission_energy_multiplier = 4.5 if is_braking_vis else (1.2 if headlight_on else 0.4)

	# Phase 3 WS-B: physical lean — lean angle from speed x yaw rate
	# (atan(v*w/g)), capped per bike type, instead of a fixed steer
	# fraction that leaned fully at walking pace and no more at speed.
	# Rider sits on SeatAnchor inside BikePivot, so bike+rider lean
	# together; the anchor adds a small extra body roll into the turn.
	var yaw_rate := steer * turn_speed * steer_factor * dir_sign \
		* lerpf(0.78, 1.0, _grip)
	var phys_lean := rad_to_deg(atan2(absf(current_speed) * absf(yaw_rate), 9.8))
	var target_lean := clampf(phys_lean, 0.0, max_lean_deg) \
		* (1.0 if steer * dir_sign >= 0.0 else -1.0)
	# Low-speed balance wobble while rolling slowly with steer input.
	if speed_abs > 0.4 and speed_abs < 3.0 and absf(steer) > 0.1:
		target_lean += sin(Time.get_ticks_msec() * 0.006) * 1.6
	_lean_angle = lerpf(_lean_angle, target_lean, clampf(7.5 * delta, 0.0, 1.0))
	var target_pitch := 0.0
	if braking and speed_abs > 1.0:
		target_pitch = -3.2 # Front fork dive on braking
	elif throttle > 0.1 and speed_abs < max_forward_speed * 0.85:
		target_pitch = 2.4 # Rear squat on acceleration
	if bike_pivot:
		bike_pivot.rotation_degrees.z = _lean_angle
		bike_pivot.rotation_degrees.x = lerpf(bike_pivot.rotation_degrees.x, target_pitch, clampf(8.0 * delta, 0.0, 1.0))
		var anchor := bike_pivot.get_node_or_null("SeatAnchor") as Node3D
		if anchor:
			anchor.rotation_degrees.z = _lean_angle * 0.16
	if _exhaust:
		_exhaust.emitting = throttle > 0.15 and speed_abs > 0.5
		_exhaust.amount_ratio = clampf(0.35 + absf(throttle) * 0.65, 0.0, 1.0)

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
