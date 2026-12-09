class_name HeroStateController
extends Node

## Coordinates ON_FOOT <-> ON_BIKE state switching, SeatAnchor attachment,
## proximity interaction, safe dismount speed limit, and camera/input handoff.
## Leaves BikeControllerV2.gd untouched.

enum HeroState {
	ON_FOOT,
	ON_BIKE,
	ON_CAR,
	ENTERING_CAR,
	EXITING_CAR,
	ON_SCOOTER,
	ON_BOAT
}

const MAX_DISMOUNT_SPEED_KMH: float = 12.0
const MOUNT_INTERACT_RADIUS: float = 2.6
const CAR_INTERACT_RADIUS: float = 4.8

@export var hero_path: NodePath = NodePath("../HeroV3")
@export var bike_path: NodePath = NodePath("../BikeV2")
@export var traffic_path: NodePath = NodePath("../TrafficManagerV4")

var state: int = HeroState.ON_FOOT
var hero: HeroControllerV3
var bike: BikeControllerV2
var scooter: Node3D = null
var boat: Node3D = null
var scooter_seat: Marker3D = null
var traffic_mgr: Node = null
var crime_sys: Node = null
var seat_anchor: Marker3D
var mount_area: Area3D
var active_car: TrafficVehicleV4 = null
var car_cam: Camera3D = null
var car_seat_anchor: Marker3D = null
var _hijack_car: TrafficVehicleV4 = null
var _hijack_timer: float = 0.0
var _hijack_ejected: bool = false
var _car_cam_yaw: float = 0.0
var car_interior_cam: bool = false
var _exit_car_ref: TrafficVehicleV4 = null
var _exit_timer: float = 0.0
var _exit_target_pos: Vector3 = Vector3.ZERO
var _exit_car_yaw: float = 0.0
var _v_was_pressed: bool = false

var _hero_in_mount_zone: bool = false
var _f_was_pressed: bool = false
var _e_was_pressed: bool = false

# Telemetry
var mount_count: int = 0
var dismount_count: int = 0
var car_enter_count: int = 0
var car_hijack_count: int = 0
var car_exit_count: int = 0
var high_speed_blocked_count: int = 0

func _ready() -> void:
	hero = get_node_or_null(hero_path)
	bike = get_node_or_null(bike_path)
	traffic_mgr = get_node_or_null(traffic_path)
	crime_sys = get_node_or_null(NodePath("../CrimePoliceWeaponSystem"))
	if bike == null or hero == null:
		printerr("HeroStateController: Missing hero or bike node!")
		return

	car_cam = Camera3D.new()
	car_cam.name = "CarChaseCamera"
	car_cam.far = 1400.0
	add_child(car_cam)
	# Round-10 Fix 2: start the entry camera at the hero instead of the
	# world origin, so its pre-first-use transform can never be a stray
	# location (a stale first frame was seen frozen inside a storefront).
	if hero:
		car_cam.global_position = (hero as Node3D).global_position + Vector3(0.0, 1.4, 0.0)

	# Round 6: anchor used to seat the (now visible) driver in a car —
	# set_seated_mode(true, anchor) is the path that pauses the hero's
	# AnimationPlayer and applies a seated bone pose.
	car_seat_anchor = Marker3D.new()
	car_seat_anchor.name = "CarSeatAnchor"
	add_child(car_seat_anchor)

	_setup_bike_anchors()
	_apply_state(HeroState.ON_FOOT)

func _setup_bike_anchors() -> void:
	var pivot := bike.get_node_or_null("BikePivot")
	var anchor_parent: Node3D = pivot if pivot != null else bike
	seat_anchor = anchor_parent.get_node_or_null("SeatAnchor")
	if seat_anchor == null:
		seat_anchor = Marker3D.new()
		seat_anchor.name = "SeatAnchor"
		# Calibrated for 0.0168-scaled bike.glb (height 1.13m, length 2.14m) & 0.90-scaled 1.84m hero
		seat_anchor.position = Vector3(0.0, -0.14, 0.26)
		anchor_parent.add_child(seat_anchor)

	mount_area = bike.get_node_or_null("MountInteractionArea")
	if mount_area == null:
		mount_area = Area3D.new()
		mount_area.name = "MountInteractionArea"
		mount_area.collision_layer = 0
		mount_area.collision_mask = 4 # HeroV3 layer
		var col := CollisionShape3D.new()
		var shp := SphereShape3D.new()
		shp.radius = MOUNT_INTERACT_RADIUS
		col.shape = shp
		mount_area.add_child(col)
		bike.add_child(mount_area)

	mount_area.body_entered.connect(_on_mount_zone_entered)
	mount_area.body_exited.connect(_on_mount_zone_exited)

func _physics_process(delta: float) -> void:
	if state == HeroState.ON_BIKE and hero != null and seat_anchor != null:
		hero.global_transform = seat_anchor.global_transform
	elif state == HeroState.ON_SCOOTER and hero != null and scooter != null:
		hero.global_position = scooter.global_position + Vector3(0.0, 0.72, 0.20)
		hero.rotation.y = scooter.rotation.y
	elif state == HeroState.ON_BOAT and hero != null and boat != null and "seat_anchor" in boat and boat.seat_anchor != null:
		hero.global_transform = boat.seat_anchor.global_transform
	elif state == HeroState.ON_CAR and hero != null and is_instance_valid(active_car):
		hero.global_position = active_car.get_driver_pose_world_pos()
		hero.rotation.y = active_car.rotation.y
		_update_car_camera(delta)
	elif state == HeroState.ENTERING_CAR:
		_step_hijack_sequence(delta)
		if is_instance_valid(_hijack_car):
			_frame_entry_camera(_hijack_car, delta)
	elif state == HeroState.EXITING_CAR:
		_step_exit_car_sequence(delta)

func _process(_delta: float) -> void:
	if hero == null or bike == null:
		return

	if state == HeroState.ON_BIKE and seat_anchor:
		hero.global_transform = seat_anchor.global_transform
	elif state == HeroState.ON_SCOOTER and scooter:
		hero.global_position = scooter.global_position + Vector3(0.0, 0.72, 0.20)
		hero.rotation.y = scooter.rotation.y
	elif state == HeroState.ON_BOAT and boat and "seat_anchor" in boat and boat.seat_anchor:
		hero.global_transform = boat.seat_anchor.global_transform
	elif state == HeroState.ON_CAR and is_instance_valid(active_car) and car_cam:
		# Round 6: pin the visible driver to the seat at RENDER rate
		# as well (same glue pattern as bike/scooter/boat above). The
		# physics-rate glue in _physics_process runs before the car's
		# own physics step, so at speed the driver would trail the
		# seat by one physics tick of travel (~0.55 m at 33 m/s); this
		# pass runs after the tick and pins him exactly.
		if hero != null:
			hero.global_position = active_car.get_driver_pose_world_pos()
			hero.rotation.y = active_car.rotation.y
		# Only the V-key camera toggle is polled at render rate. Camera
		# POSITIONING moved to _update_car_camera(), driven from
		# _physics_process — see the round-3 stutter note there.
		var v_now := Input.is_key_pressed(KEY_V)
		if v_now and not _v_was_pressed:
			toggle_car_camera()
		_v_was_pressed = v_now

	var f_now := Input.is_key_pressed(KEY_F)
	if f_now and not _f_was_pressed:
		try_toggle_mount()
	_f_was_pressed = f_now

	var e_now := Input.is_key_pressed(KEY_E)
	if e_now and not _e_was_pressed:
		if state in [HeroState.ON_BIKE, HeroState.ON_SCOOTER, HeroState.ON_CAR, HeroState.ON_BOAT] or get_nearest_interact_prompt() != "":
			try_toggle_mount()
	_e_was_pressed = e_now

## Car camera follow — runs at PHYSICS rate (called from _physics_process),
## NOT render rate. Stutter round-3 fix: the car body advances only on physics
## steps, while this camera is a plain Camera3D child of this controller (not
## parented to the car, not a physics body). When it lerped toward the body's
## stepped position from _process, it closed a variable fraction per rendered
## frame whenever render rate != physics rate (e.g. ~40 fps vs 60 Hz), so the
## car juddered relative to the camera. With physics interpolation ON it was
## worse: the body then RENDERS smoothly interpolated while script reads in
## _process still return the stepped physics transform, so the camera chased
## steps around a smooth car — perceived as hard shaking. Advancing the
## camera inside the physics callback puts camera and body on one timebase —
## the same coupling the bike gets for free because its chase camera is a
## child of the bike body. Identical math to the old _process version; only
## the callback (and therefore the delta) changed.
## Entry camera (selftest fix): during ENTERING_CAR, frame the car from
## the driver-door side so the player watches the hero walk to the door,
## open it and sit down — instead of the on-foot camera being dragged
## inside his body. delta >= 1.0 snaps (used for the first frame).
func _frame_entry_camera(car: TrafficVehicleV4, delta: float) -> void:
	if car_cam == null or not is_instance_valid(car):
		return
	# Round-10 Fix 2: never lose the entry view to another camera, whatever
	# else touches `current` during the entry frames.
	if not car_cam.current:
		car_cam.current = true
	var door_pos := car.get_driver_door_world_pos()
	var back_dir := car.global_transform.basis.z
	back_dir.y = 0.0
	back_dir = back_dir.normalized() if back_dir.length_squared() > 0.001 else Vector3.BACK
	var side_dir := -car.global_transform.basis.x # driver-door side
	side_dir.y = 0.0
	side_dir = side_dir.normalized() if side_dir.length_squared() > 0.001 else Vector3.LEFT
	var desired := door_pos + side_dir * 2.4 + back_dir * 2.8 + Vector3(0.0, 1.15, 0.0)
	# Door height only — never up at the roofline.
	desired.y = car.global_position.y + 1.25
	if delta >= 1.0:
		car_cam.global_position = _clamp_entry_cam_pos(car, desired)
	else:
		# Round-10 Fix 2: move in CAR-LOCAL space, clamped to the door side
		# at door height. The old world-space lerp cut straight across the
		# car when the hero approached from behind, swinging the view over
		# the hood/roof; a local-space path can never leave the door flank.
		var inv := car.global_transform.affine_inverse()
		var local := inv * car_cam.global_position
		var target_local := inv * desired
		local = local.lerp(target_local, clampf(6.0 * delta, 0.0, 1.0))
		local.x = minf(local.x, -1.15) # stay on the driver-door side
		local.y = clampf(local.y, 0.75, 1.45) # stay at door height
		car_cam.global_position = _clamp_entry_cam_pos(car, car.global_transform * local)
	car_cam.look_at(car.global_position + Vector3(0.0, 1.0, 0.0), Vector3.UP)
	car_cam.fov = lerpf(car_cam.fov, 58.0, clampf(8.0 * delta, 0.0, 1.0))

## Round-10 Fix 2: keep the entry camera out of solid geometry — cast from
## the car toward the wanted position on the static layer and pull the
## camera in front of the first obstruction (a building face, a deck slab),
## so the entry view can never end up inside a wall or storefront.
func _clamp_entry_cam_pos(car: TrafficVehicleV4, pos: Vector3) -> Vector3:
	var world := car.get_world_3d()
	if world == null:
		return pos
	var from := car.global_position + Vector3(0.0, 1.1, 0.0)
	var to := pos
	if from.distance_squared_to(to) < 0.04:
		return pos
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	q.exclude = [car.get_rid()]
	if hero:
		q.exclude.append(hero.get_rid())
	var hit := world.direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		var hp: Vector3 = hit["position"]
		var dir := (to - from).normalized()
		var d := maxf(from.distance_to(hp) - 0.30, 1.1)
		return from + dir * d
	return pos

func _update_car_camera(delta: float) -> void:
	if car_cam == null or not is_instance_valid(active_car) or hero == null:
		return
	if car_interior_cam:
		var cock_xf: Transform3D = active_car.get_cockpit_cam_world_transform()
		car_cam.global_transform = cock_xf
		car_cam.fov = lerpf(car_cam.fov, 72.0, clampf(14.0 * delta, 0.0, 1.0))
	else:
		var back_dir := active_car.global_transform.basis.z
		back_dir.y = 0.0
		back_dir = back_dir.normalized() if back_dir.length_squared() > 0.001 else Vector3.BACK
		var pivot_world := active_car.global_position + Vector3(0.0, 1.35, 0.0)
		var desired := active_car.global_position + back_dir * active_car.cam_distance + Vector3(0.0, 2.35, 0.0)
		var space := active_car.get_world_3d().direct_space_state if active_car.get_world_3d() else null
		if space != null:
			var q := PhysicsRayQueryParameters3D.create(pivot_world, desired, 1)
			q.exclude = [active_car.get_rid(), hero.get_rid()]
			var hit := space.intersect_ray(q)
			# Selftest fix: the bridge deck / ramp slabs (group
			# "cam_passthrough") must not clamp the chase camera — the
			# car legitimately drives UNDER the bridge and BESIDE the
			# ramp, and the ray kept slamming the camera onto the car's
			# roof for the whole underpass. Re-cast past them.
			var _cam_guard := 0
			while not hit.is_empty() and _cam_guard < 3:
				var col_obj: Object = hit.get("collider")
				if col_obj is Node and (col_obj as Node).is_in_group("cam_passthrough"):
					q.exclude.append(hit["rid"])
					hit = space.intersect_ray(q)
					_cam_guard += 1
				else:
					break
			if not hit.is_empty():
				var hit_pos: Vector3 = hit["position"]
				var safe_vec := hit_pos - pivot_world
				var dist := maxf(safe_vec.length() - 0.35, 1.6)
				desired = pivot_world + safe_vec.normalized() * dist
		desired.y = maxf(desired.y, active_car.global_position.y + 0.85)
		car_cam.global_position = car_cam.global_position.lerp(desired, clampf(12.0 * delta, 0.0, 1.0))
		car_cam.look_at(active_car.global_position + Vector3(0.0, 1.1, 0.0), Vector3.UP)
		car_cam.fov = lerpf(car_cam.fov, 64.0, clampf(10.0 * delta, 0.0, 1.0))

func try_toggle_mount() -> bool:
	if state == HeroState.ON_FOOT:
		if is_hero_near_bike():
			return try_mount()
		if is_hero_near_scooter():
			return try_mount_scooter()
		if is_hero_near_boat():
			return try_enter_boat()
		return try_begin_car_enter()
	elif state == HeroState.ON_BIKE:
		return try_dismount()
	elif state == HeroState.ON_SCOOTER:
		return try_dismount_scooter()
	elif state == HeroState.ON_BOAT:
		return try_exit_boat()
	elif state == HeroState.ON_CAR:
		return try_exit_car()
	return false

func is_hero_near_scooter() -> bool:
	return hero != null and scooter != null and is_instance_valid(scooter) and hero.global_position.distance_to(scooter.global_position) <= 2.8

func is_hero_near_boat() -> bool:
	return hero != null and boat != null and is_instance_valid(boat) and hero.global_position.distance_to(boat.global_position) <= 6.5

func try_mount_scooter() -> bool:
	if state != HeroState.ON_FOOT or not is_hero_near_scooter():
		return false
	_apply_state(HeroState.ON_SCOOTER)
	return true

func _pick_safe_side_exit_pos(veh: Node3D, dist: float) -> Vector3:
	var left_dir := -veh.global_transform.basis.x
	left_dir.y = 0.0
	left_dir = left_dir.normalized() if left_dir.length_squared() > 0.01 else Vector3.LEFT
	var left_pos := veh.global_position + left_dir * dist
	var right_pos := veh.global_position - left_dir * dist
	var space := veh.get_world_3d().direct_space_state if veh.get_world_3d() else null
	if space != null and hero != null:
		var origin := veh.global_position + Vector3(0.0, 0.9, 0.0)
		var q_left := PhysicsRayQueryParameters3D.create(origin, left_pos + Vector3(0.0, 0.9, 0.0), 1)
		q_left.exclude = [hero.get_rid()]
		if veh is CollisionObject3D:
			q_left.exclude.append((veh as CollisionObject3D).get_rid())
		if space.intersect_ray(q_left).is_empty():
			return Vector3(left_pos.x, maxf(veh.global_position.y, 0.05), left_pos.z)
		var q_right := PhysicsRayQueryParameters3D.create(origin, right_pos + Vector3(0.0, 0.9, 0.0), 1)
		q_right.exclude = q_left.exclude
		if space.intersect_ray(q_right).is_empty():
			return Vector3(right_pos.x, maxf(veh.global_position.y, 0.05), right_pos.z)
	return Vector3(left_pos.x, maxf(veh.global_position.y, 0.05), left_pos.z)

func try_dismount_scooter() -> bool:
	if state != HeroState.ON_SCOOTER or scooter == null:
		return false
	if scooter.get_speed_kmh() > MAX_DISMOUNT_SPEED_KMH:
		return false
	var safe_pos := _pick_safe_side_exit_pos(scooter, 1.35)
	var sc_yaw := scooter.rotation.y
	_apply_state(HeroState.ON_FOOT)
	hero.global_position = safe_pos
	if hero.has_method("reset_on_foot_after_exit"):
		hero.reset_on_foot_after_exit(sc_yaw)
	else:
		hero.rotation = Vector3.ZERO
		hero.velocity = Vector3.ZERO
	return true

func try_enter_boat() -> bool:
	if state != HeroState.ON_FOOT or not is_hero_near_boat():
		return false
	_apply_state(HeroState.ON_BOAT)
	return true

func try_exit_boat() -> bool:
	if state != HeroState.ON_BOAT or boat == null:
		return false
	if boat.get_speed_kmh() > MAX_DISMOUNT_SPEED_KMH + 4.0:
		return false
	var safe_pos: Vector3 = boat.get_safe_exit_pos() if boat.has_method("get_safe_exit_pos") else (boat.global_position + Vector3(-2.0, 1.0, 0.0))
	_apply_state(HeroState.ON_FOOT)
	hero.global_position = safe_pos
	hero.velocity = Vector3.ZERO
	return true

func try_begin_car_enter() -> bool:
	if state != HeroState.ON_FOOT or hero == null:
		return false
	if traffic_mgr == null:
		traffic_mgr = get_node_or_null(traffic_path)
	if traffic_mgr == null or not traffic_mgr.has_method("get_nearest_interactable_vehicle"):
		return false
	var car: TrafficVehicleV4 = traffic_mgr.get_nearest_interactable_vehicle(hero.global_position, CAR_INTERACT_RADIUS)
	if car == null:
		var sc: StaticBody3D = _find_nearest_static_car(hero.global_position, CAR_INTERACT_RADIUS)
		if sc != null and traffic_mgr.has_method("promote_static_car_to_driveable"):
			car = traffic_mgr.promote_static_car_to_driveable(sc)
	if car == null:
		return false
	_hijack_car = car
	_hijack_timer = 0.0
	_hijack_ejected = false
	# Round 6: reserve the car for the whole enter sequence. Until
	# enter_player_control() runs (~0.74 s), is_player_controlled is
	# still false and the traffic manager could recycle/despawn this
	# exact car mid-sequence (its lifecycle now skips reserved cars,
	# and the car itself holds still instead of driving its route).
	car.is_hijack_reserved = true
	car.current_speed = 0.0
	hero.control_enabled = false
	state = HeroState.ENTERING_CAR
	# Selftest fix (2026-12-09): hand the view to the car camera NOW,
	# framed on the driver door. Previously the on-foot camera stayed
	# current for the whole 0.74 s entry while the hero was lerped
	# through the door, so it ended up inside his body / the door panel
	# — a visible full-screen glitch at every single car entry, right
	# at the moment the player reports the game "hanging".
	if car_cam:
		if hero.camera:
			hero.camera.current = false
		_frame_entry_camera(car, 1.0)
		car_cam.current = true
	return true

func _step_hijack_sequence(delta: float) -> void:
	if not is_instance_valid(_hijack_car) or hero == null:
		if is_instance_valid(_hijack_car):
			_hijack_car.is_hijack_reserved = false
		_hijack_car = null
		_apply_state(HeroState.ON_FOOT)
		return
	_hijack_timer += delta
	var door_pos := _hijack_car.get_driver_door_world_pos()
	if _hijack_timer < 0.28:
		# Phase 1: Smoothly approach driver door, reach for handle & swing door open
		if hero.has_method("set_action_pose"):
			hero.set_action_pose("door_reach", 0.25)
		_hijack_car.set_door_open_amount(_hijack_timer / 0.28)
		hero.global_position = hero.global_position.lerp(door_pos, clampf(12.0 * delta, 0.0, 1.0))
		var look_dir := door_pos - hero.global_position
		look_dir.y = 0.0
		if look_dir.length_squared() > 0.01:
			hero.rotation.y = lerp_angle(hero.rotation.y, atan2(-look_dir.x, -look_dir.z), 0.35)
		return

	if not _hijack_ejected:
		_hijack_ejected = true
		if hero.has_method("set_action_pose"):
			hero.set_action_pose("pull_out", 0.25)
		if _hijack_car.is_occupied_by_npc():
			var reaction := _hijack_car.eject_npc_driver()
			car_hijack_count += 1
			if crime_sys == null:
				crime_sys = get_node_or_null(NodePath("../CrimePoliceWeaponSystem"))
			if crime_sys and crime_sys.has_method("on_vehicle_hijacked"):
				crime_sys.on_vehicle_hijacked(_hijack_car, door_pos, reaction)
		else:
			car_enter_count += 1

	if _hijack_timer < 0.56:
		# Phase 2: Smoothly step into driver seat while door is open
		_hijack_car.set_door_open_amount(1.0)
		var seat_pos := _hijack_car.get_seat_world_pos()
		hero.global_position = hero.global_position.lerp(seat_pos, clampf(14.0 * delta, 0.0, 1.0))
		return

	if _hijack_timer < 0.74:
		# Phase 3: Swing door shut & place hands on steering wheel.
		# Round 6: ease the hero down from the standing seat point to
		# the seated driver pose point (pelvis onto the cushion).
		_hijack_car.set_door_open_amount(1.0 - (_hijack_timer - 0.56) / 0.18)
		hero.global_position = hero.global_position.lerp(_hijack_car.get_driver_pose_world_pos(), clampf(10.0 * delta, 0.0, 1.0))
		if hero.has_method("set_action_pose"):
			hero.set_action_pose("driving", 0.25)
		return

	# Phase 4: Hand control to player in car
	_hijack_car.set_door_open_amount(0.0)
	active_car = _hijack_car
	_hijack_car = null
	car_interior_cam = false
	active_car.enter_player_control()
	_apply_state(HeroState.ON_CAR)

func toggle_car_camera() -> bool:
	car_interior_cam = not car_interior_cam
	# Round 6: the driver is visible in chase view and hidden only in
	# interior view (the camera sits at his eye point there).
	if hero != null and state == HeroState.ON_CAR:
		hero.visible = not car_interior_cam
	if car_cam and is_instance_valid(active_car):
		if active_car.has_method("set_interior_cam_active"):
			active_car.set_interior_cam_active(car_interior_cam)
		if car_interior_cam:
			car_cam.global_transform = active_car.get_cockpit_cam_world_transform()
			car_cam.fov = 72.0
		else:
			car_cam.global_position = active_car.global_position + active_car.global_transform.basis.z * active_car.cam_distance + Vector3(0.0, 2.35, 0.0)
			car_cam.look_at(active_car.global_position + Vector3(0.0, 1.1, 0.0), Vector3.UP)
			car_cam.fov = 64.0
	return car_interior_cam

func try_exit_car() -> bool:
	if state != HeroState.ON_CAR or not is_instance_valid(active_car) or hero == null:
		return false
	if active_car.get_speed_kmh() > MAX_DISMOUNT_SPEED_KMH + 2.0:
		high_speed_blocked_count += 1
		return false
	_exit_car_ref = active_car
	_exit_target_pos = _pick_safe_side_exit_pos(active_car, 1.55)
	_exit_car_yaw = active_car.rotation.y
	_exit_timer = 0.0
	active_car.current_speed = 0.0
	active_car.velocity = Vector3.ZERO
	hero.visible = true
	hero.global_position = active_car.get_driver_pose_world_pos()
	state = HeroState.EXITING_CAR
	return true

func _step_exit_car_sequence(delta: float) -> void:
	if not is_instance_valid(_exit_car_ref) or hero == null:
		_exit_car_ref = null
		active_car = null
		_apply_state(HeroState.ON_FOOT)
		return
	_exit_timer += delta
	if _exit_timer < 0.22:
		_exit_car_ref.set_door_open_amount(_exit_timer / 0.22)
		hero.global_position = hero.global_position.lerp(_exit_target_pos, clampf(14.0 * delta, 0.0, 1.0))
		return
	if _exit_timer < 0.40:
		_exit_car_ref.set_door_open_amount(1.0 - (_exit_timer - 0.22) / 0.18)
		hero.global_position = _exit_target_pos
		return
	_exit_car_ref.set_door_open_amount(0.0)
	_exit_car_ref.exit_player_control()
	_exit_car_ref = null
	active_car = null
	car_interior_cam = false
	_apply_state(HeroState.ON_FOOT)
	hero.global_position = _exit_target_pos
	if hero.has_method("reset_on_foot_after_exit"):
		hero.reset_on_foot_after_exit(_exit_car_yaw)
	else:
		hero.rotation = Vector3.ZERO
		hero.velocity = Vector3.ZERO
	car_exit_count += 1

func get_nearest_interact_prompt() -> String:
	if state in [HeroState.ON_BIKE, HeroState.ON_CAR, HeroState.ON_SCOOTER, HeroState.ON_BOAT]:
		return ""
	if is_hero_near_bike():
		return "[E] Mount Bike"
	if is_hero_near_scooter():
		return "[E] Mount Scooter"
	if is_hero_near_boat():
		return "[E] Board Boat"
	if traffic_mgr == null:
		traffic_mgr = get_node_or_null(traffic_path)
	if traffic_mgr and traffic_mgr.has_method("get_nearest_interactable_vehicle"):
		var car: TrafficVehicleV4 = traffic_mgr.get_nearest_interactable_vehicle(hero.global_position, CAR_INTERACT_RADIUS)
		if car != null:
			if car.is_occupied_by_npc():
				return "[E] Hijack %s" % car.vehicle_display_name
			return "[E] Enter %s" % car.vehicle_display_name
	var static_car: StaticBody3D = _find_nearest_static_car(hero.global_position, CAR_INTERACT_RADIUS)
	if static_car != null:
		return "[E] Enter %s" % str(static_car.get_meta("car_name", "Vehicle"))
	return ""

func _find_nearest_static_car(world_pos: Vector3, max_dist: float) -> StaticBody3D:
	if not is_inside_tree():
		return null
	var best: StaticBody3D = null
	var best_d2 := max_dist * max_dist
	for node in get_tree().get_nodes_in_group("enterable_static_cars"):
		if not (node is StaticBody3D) or not is_instance_valid(node):
			continue
		var sb := node as StaticBody3D
		if not sb.is_inside_tree() or not sb.visible:
			continue
		var d2 := sb.global_position.distance_squared_to(world_pos)
		var door_pos := sb.global_transform * Vector3(-1.4, 0.0, 0.2)
		d2 = minf(d2, door_pos.distance_squared_to(world_pos))
		if d2 <= best_d2:
			best_d2 = d2
			best = sb
	return best

func try_mount() -> bool:
	if state != HeroState.ON_FOOT or hero == null or bike == null:
		return false
	if not is_hero_near_bike():
		return false
	_apply_state(HeroState.ON_BIKE)
	mount_count += 1
	return true

func try_dismount() -> bool:
	if state != HeroState.ON_BIKE or hero == null or bike == null:
		return false
	if bike.get_speed_kmh() > MAX_DISMOUNT_SPEED_KMH:
		high_speed_blocked_count += 1
		return false

	# Place hero safely to the left or right of the motorcycle
	var safe_pos := _pick_safe_side_exit_pos(bike, 1.55)
	var bike_yaw := bike.rotation.y
	_apply_state(HeroState.ON_FOOT)
	hero.global_position = safe_pos
	if hero.has_method("reset_on_foot_after_exit"):
		hero.reset_on_foot_after_exit(bike_yaw)
	else:
		hero.rotation = Vector3.ZERO
		hero.velocity = Vector3.ZERO
	dismount_count += 1
	return true

func is_hero_near_bike() -> bool:
	if hero == null or bike == null:
		return false
	return _hero_in_mount_zone or hero.global_position.distance_to(bike.global_position) <= MOUNT_INTERACT_RADIUS + 0.4

func get_state_name() -> String:
	match state:
		HeroState.ON_BIKE: return "ON_BIKE"
		HeroState.ON_CAR: return "ON_CAR"
		HeroState.ON_SCOOTER: return "ON_SCOOTER"
		HeroState.ON_BOAT: return "ON_BOAT"
		HeroState.ENTERING_CAR: return "ENTERING"
		_: return "ON_FOOT"

func _apply_state(new_state: int) -> void:
	state = new_state
	if bike:
		bike.current_speed = 0.0; bike.velocity = Vector3.ZERO; bike.set_physics_process(false)
		if bike.chase_cam: bike.chase_cam.current = false
	if scooter and is_instance_valid(scooter):
		scooter.current_speed = 0.0; scooter.velocity = Vector3.ZERO; scooter.set_physics_process(false)
		if "chase_cam" in scooter and scooter.chase_cam: scooter.chase_cam.current = false
	if boat and is_instance_valid(boat) and boat.has_method("exit_player_control"):
		if state != HeroState.ON_BOAT: boat.exit_player_control()
		if "chase_cam" in boat and boat.chase_cam: boat.chase_cam.current = false
	if car_cam:
		car_cam.current = false

	if state == HeroState.ON_FOOT:
		hero.visible = true; hero.control_enabled = true; hero.set_seated_mode(false)
		if hero.camera: hero.camera.current = true
	elif state == HeroState.ON_BIKE:
		hero.visible = true; hero.control_enabled = false; hero.set_seated_mode(true, seat_anchor)
		if hero.camera: hero.camera.current = false
		bike.set_physics_process(true)
		if bike.chase_cam: bike.chase_cam.current = true
	elif state == HeroState.ON_SCOOTER and scooter:
		hero.visible = true; hero.control_enabled = false; hero.set_seated_mode(true)
		if hero.camera: hero.camera.current = false
		scooter.set_physics_process(true)
		if "chase_cam" in scooter and scooter.chase_cam: scooter.chase_cam.current = true
	elif state == HeroState.ON_BOAT and boat:
		hero.visible = true; hero.control_enabled = false; hero.set_seated_mode(true, boat.seat_anchor)
		if hero.camera: hero.camera.current = false
		boat.enter_player_control()
		if "chase_cam" in boat and boat.chase_cam: boat.chase_cam.current = true
	elif state == HeroState.ON_CAR:
		# Round 6: the driver is VISIBLE in the car (he was hard-hidden
		# here before — Ashraf: "why don't I see the driver inside the
		# car"). He is seated via the anchor path (pauses his
		# AnimationPlayer) plus the car-specific seated pose, glued to
		# TrafficVehicleV4.get_driver_pose_world_pos() every physics
		# tick so his pelvis rests on the cushion and his head clears
		# the roof. Hidden ONLY in interior camera mode, where the
		# camera sits at his eye point — see toggle_car_camera().
		hero.visible = not car_interior_cam
		hero.control_enabled = false
		if car_seat_anchor != null and is_instance_valid(active_car):
			car_seat_anchor.global_transform = Transform3D(Basis(Vector3.UP, active_car.rotation.y), active_car.get_driver_pose_world_pos())
			hero.set_seated_mode(true, car_seat_anchor)
			if hero.has_method("apply_car_seated_pose"):
				hero.apply_car_seated_pose()
		else:
			hero.set_seated_mode(true)
		if hero.camera: hero.camera.current = false
		if car_cam and is_instance_valid(active_car):
			if active_car.has_method("set_interior_cam_active"):
				active_car.set_interior_cam_active(car_interior_cam)
			car_cam.global_position = active_car.global_position + active_car.global_transform.basis.z * active_car.cam_distance + Vector3(0.0, 2.35, 0.0)
			car_cam.current = true

func _on_mount_zone_entered(body: Node3D) -> void:
	if body == hero:
		_hero_in_mount_zone = true

func _on_mount_zone_exited(body: Node3D) -> void:
	if body == hero:
		_hero_in_mount_zone = false
