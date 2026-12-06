class_name DriveableScooterV2
extends BikeControllerV2

## Lightweight agile urban scooter reusing BikeControllerV2 physics with distinct scooter chassis & camera.

func _ready() -> void:
	max_forward_speed = 22.0
	max_reverse_speed = 6.0
	accel_rate = 14.0
	turn_speed = 2.75
	max_lean_deg = 20.0
	collision_layer = 2
	collision_mask = 1

	var col := CollisionShape3D.new()
	var cs := BoxShape3D.new()
	cs.size = Vector3(0.65, 1.0, 1.65)
	col.shape = cs
	col.position = Vector3(0.0, 0.55, 0.0)
	add_child(col)

	var pivot := Node3D.new()
	pivot.name = "BikePivot"
	add_child(pivot)
	bike_pivot = pivot

	_build_scooter_mesh(pivot)

	chase_cam = Camera3D.new()
	chase_cam.name = "ChaseCamera"
	chase_cam.far = 1400.0
	chase_cam.position = Vector3(0.0, 1.9, 3.6)
	chase_cam.rotation_degrees = Vector3(-12.0, 0.0, 0.0)
	add_child(chase_cam)

	super._ready()
	if chase_cam:
		chase_cam.current = false
	set_physics_process(false)

func _build_scooter_mesh(pivot: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261204
	var vis := FleetRegistry.build_normalized_vehicle("scooter", true, rng, false)
	pivot.add_child(vis)
