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
	ON_BOAT,
	MOUNTING, # polish item 2: walk-to-side + swing-over mount/dismount
}

const MAX_DISMOUNT_SPEED_KMH: float = 12.0
const MOUNT_INTERACT_RADIUS: float = 3.2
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
var _hijack_was_occupied: bool = false # FIX WS-E
var _car_cam_yaw: float = 0.0
# P10-2A car camera feel: touch-drag look-around while driving (was
# rigidly locked behind the car -- no way to check mirrors/traffic on
# a phone) with auto-centre: the offset eases back behind the car
# once released, faster at speed. Buttons still win their touches
# (drag only starts on the right 55% and unhandled input).
var _car_cam_orbit: float = 0.0 # yaw offset from behind-car
var _car_cam_lift: float = 0.0 # extra height offset
var _car_cam_touch_idx: int = -1
var _car_cam_hold_t: float = 0.0
var car_interior_cam: bool = false
var _exit_car_ref: TrafficVehicleV4 = null
var _exit_timer: float = 0.0
var _exit_target_pos: Vector3 = Vector3.ZERO
var _exit_car_yaw: float = 0.0
var _v_was_pressed: bool = false

# Polish items 2+6: scripted mount/entry presentation state.
# Paths are planned in vehicle-local space so the hero walks around the
# body to a door/bike-side staging point instead of sliding through it.
var _seq_path: Array[Vector3] = [] # local-space walk waypoints (incl. start)
var _seq_path_len: float = 0.0
var _seq_walk_dur: float = 0.3
var _seq_model_yaw: float = 0.0
var _seq_captured: bool = false
var _wsb_clip_mode: bool = false # WS-B Sitting_Enter/Exit clip owns swing
var _mount_veh: Node3D = null
var _mount_is_scooter: bool = false
var _mount_is_boat: bool = false # Phase 3 WS-B boat boarding
var _mount_reverse: bool = false
var _mount_timer: float = 0.0
var _mount_seat_local: Vector3 = Vector3.ZERO
var _mount_stage_local: Vector3 = Vector3.ZERO
var _entry_stage_local: Vector3 = Vector3.ZERO
var _entry_seat_local: Vector3 = Vector3.ZERO
# WS-B carfix: sideways-sit entry geometry (car-local). Threshold =
# standing spot in the open doorway facing OUT; edge = butt on the
# seat edge, feet planted outside; seat = final driver pose origin.
var _entry_thresh_local: Vector3 = Vector3.ZERO
var _entry_edge_local: Vector3 = Vector3.ZERO
var _entry_cushion_local: Vector3 = Vector3.ZERO
var _entry_hw: float = 1.0
# WS-B natural2 hand targets (car-local): door handle (tracks the
# swinging panel), B-pillar frame brace, A-pillar/roof-rail brace.
var _door_pivot_local: Vector3 = Vector3.ZERO
var _frame_rear_local: Vector3 = Vector3.ZERO
var _frame_front_local: Vector3 = Vector3.ZERO
var _sit_captured: bool = false
var _entry_cam_start_local: Vector3 = Vector3.ZERO
var _entry_cam_t: float = 1.0
const SEQ_SWING_DUR := 0.45
# P12 hotfix: turn-to-forward settle at the staging point before the
# swing-over, so the seated pose blend can never start (or pass
# through) facing backwards, whatever yaw the walk ended with.
const SEQ_SETTLE_DUR := 0.16
var _mount_settle_yaw: float = 0.0
var _mount_settle_started: bool = false
# WS-B carfix: reach/door-swing and sit were 0.14 s / 0.36 s — the
# door blinked open and the hero slid diagonally through the
# B-pillar with straight legs (car_enter_natural.mp4). Now the door
# swings visibly over the reach, then a GTA-style sideways sit:
# step to the doorway facing out, sit on the seat edge with feet
# planted, swing legs in while turning forward, pull door shut.
const ENTRY_REACH_DUR := 0.50
const ENTRY_PULLOUT_DUR := 0.85 # FIX WS-E drag-driver-out phase
const CARJACK_MAX_SPEED := 3.5 # m/s: stop/block the car first (GTA feel)
var _cam_touch_btn: Button = null
var _cam_last_toggle_ms: int = 0 # FIX WS-E: touch+emulated-mouse double-fire guard
const ENTRY_SIT_DUR := 1.15
const EXIT_DOOR_DUR := 0.35
const EXIT_SIT_DUR := 1.15
const SCOOTER_SEAT_LOCAL := Vector3(0.0, -0.20, 0.16)

var _hero_in_mount_zone: bool = false
# Program 9 WS1: spawn vehicles park down the sidewalk, not beside
# the hero; curb motorcycles are mountable (see _nearest_curb_bike).
var _scooter_parked: bool = false
var _curb_cache: Array = []
var _curb_cache_msec: int = -100000
var _curb_scan_pos := Vector3(1e9, 0, 1e9)
const BIKE_PARK_POS := Vector3(564.5, 0.5, -196.0)
const SCOOTER_PARK_POS := Vector3(564.5, 0.25, -191.5)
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
	car_cam.near = 0.10
	car_cam.fov = 62.0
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

	# Program 9 WS1 (motorcycle always beside the hero): BikeV2 used
	# to spawn 3.0 m from the hero, so every start/restart put a bike
	# at his elbow with a permanent [E] Mount prompt. Park it 20 m
	# north along the shopfront instead; GameFlowUI captures this
	# transform as the restart spot, so restarts park it there too.
	if bike.global_position.distance_to(Vector3(564.0, 0.5, -176.0)) < 2.0:
		bike.global_position = BIKE_PARK_POS
	_setup_bike_anchors()
	# FIX WS-E touch-only: interior/chase camera was V-key only, so a
	# phone player could never see the cockpit. CAM disc, ON_CAR only,
	# stacked above the EXIT disc (MobileTouchControls owns EXIT).
	var layer := CanvasLayer.new()
	layer.name = "CarCamTouchLayer"
	layer.layer = 30
	add_child(layer)
	_cam_touch_btn = Button.new()
	_cam_touch_btn.name = "TouchCarCam"
	_cam_touch_btn.text = "CAM"
	_cam_touch_btn.custom_minimum_size = Vector2(76, 76)
	_cam_touch_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_cam_touch_btn.position = Vector2(-130, -430)
	_cam_touch_btn.add_theme_font_size_override("font_size", 17)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.08, 0.12, 0.62)
	sb.corner_radius_top_left = 38; sb.corner_radius_top_right = 38
	sb.corner_radius_bottom_left = 38; sb.corner_radius_bottom_right = 38
	sb.border_color = Color(1, 1, 1, 0.55)
	sb.set_border_width_all(2)
	_cam_touch_btn.add_theme_stylebox_override("normal", sb)
	_cam_touch_btn.add_theme_stylebox_override("hover", sb)
	_cam_touch_btn.add_theme_stylebox_override("pressed", sb)
	_cam_touch_btn.visible = false
	_cam_touch_btn.pressed.connect(func() -> void:
		var now := Time.get_ticks_msec()
		if state == HeroState.ON_CAR and now - _cam_last_toggle_ms > 450:
			_cam_last_toggle_ms = now
			toggle_car_camera())
	layer.add_child(_cam_touch_btn)
	_apply_state(HeroState.ON_FOOT)

func _setup_bike_anchors() -> void:
	var pivot := bike.get_node_or_null("BikePivot")
	var anchor_parent: Node3D = pivot if pivot != null else bike
	seat_anchor = anchor_parent.get_node_or_null("SeatAnchor")
	if seat_anchor == null:
		seat_anchor = Marker3D.new()
		seat_anchor.name = "SeatAnchor"
		# Polish item 2: measured against the sport-bike visual + new
		# seated pose (hands on grips, hips on seat, feet on pegs).
		seat_anchor.position = Vector3(0.0, -0.16, 0.18)
		anchor_parent.add_child(seat_anchor)
	else:
		seat_anchor.position = Vector3(0.0, -0.16, 0.18)
	# P12 hotfix: the seat anchor defines seated facing (hero transform
	# is glued to it). Its rotation must stay identity so the hero can
	# never seat rotated/backwards relative to the bike, even if a
	# scene-authored SeatAnchor ever carries a rotation.
	seat_anchor.rotation = Vector3.ZERO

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

func _ensure_scooter_anchor() -> Marker3D:
	if scooter == null or not is_instance_valid(scooter):
		return null
	if scooter_seat != null and is_instance_valid(scooter_seat):
		return scooter_seat
	var pivot := scooter.get_node_or_null("BikePivot")
	var parent: Node3D = pivot if pivot != null else scooter
	scooter_seat = parent.get_node_or_null("ScooterSeatAnchor")
	if scooter_seat == null:
		scooter_seat = Marker3D.new()
		scooter_seat.name = "ScooterSeatAnchor"
		scooter_seat.position = SCOOTER_SEAT_LOCAL
		parent.add_child(scooter_seat)
	scooter_seat.rotation = Vector3.ZERO # seated facing = scooter forward
	return scooter_seat

func _unhandled_input(event: InputEvent) -> void:
	if state != HeroState.ON_CAR or car_interior_cam:
		_car_cam_touch_idx = -1
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			var vp_w := get_viewport().get_visible_rect().size.x
			if _car_cam_touch_idx == -1 and event.position.x >= vp_w * 0.45:
				_car_cam_touch_idx = event.index
		elif event.index == _car_cam_touch_idx:
			_car_cam_touch_idx = -1
	elif event is InputEventScreenDrag and event.index == _car_cam_touch_idx:
		_car_cam_orbit = clampf(_car_cam_orbit - event.relative.x * 0.005,
			-2.6, 2.6)
		_car_cam_lift = clampf(_car_cam_lift + event.relative.y * 0.012,
			-0.7, 2.2)
		_car_cam_hold_t = 1.6 # auto-centre waits after release
	elif event is InputEventMouseMotion and \
			Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_car_cam_orbit = clampf(_car_cam_orbit - event.relative.x * 0.004,
			-2.6, 2.6)
		_car_cam_lift = clampf(_car_cam_lift + event.relative.y * 0.010,
			-0.7, 2.2)
		_car_cam_hold_t = 1.6

func _physics_process(delta: float) -> void:
	if state == HeroState.MOUNTING:
		_step_mount_sequence(delta)
	elif state == HeroState.ON_BIKE and hero != null and seat_anchor != null:
		hero.global_transform = seat_anchor.global_transform
	elif state == HeroState.ON_SCOOTER and hero != null and _ensure_scooter_anchor() != null:
		hero.global_transform = scooter_seat.global_transform
	elif state == HeroState.ON_BOAT and hero != null and boat != null and "seat_anchor" in boat and boat.seat_anchor != null:
		hero.global_transform = boat.seat_anchor.global_transform
	elif state == HeroState.ON_CAR and hero != null and is_instance_valid(active_car):
		hero.global_position = _driver_pose_world(active_car)
		hero.rotation.y = active_car.rotation.y
		# WS-B natural2: both hands stay on the rim, turning with the
		# actual steering (same _steer_smooth the cockpit wheel uses).
		hero.set_car_steering(float(active_car.get("_steer_smooth")),
				_seat_sink(active_car))
		_update_car_camera(delta)
	elif state == HeroState.ENTERING_CAR:
		_step_hijack_sequence(delta)
		if is_instance_valid(_hijack_car):
			_frame_entry_camera(_hijack_car, delta)
	elif state == HeroState.EXITING_CAR:
		_step_exit_car_sequence(delta)
		if is_instance_valid(_exit_car_ref):
			_frame_entry_camera(_exit_car_ref, delta)

func _process(_delta: float) -> void:
	if _cam_touch_btn:
		_cam_touch_btn.visible = state == HeroState.ON_CAR
		_cam_touch_btn.text = "CHASE" if car_interior_cam else "CAM"
	if hero == null or bike == null:
		return
	# Scooter is assigned by CoastalTestRoot after _ready at 10 m from
	# spawn; move it beside the parked bike once, same reason as above.
	if not _scooter_parked and scooter != null and is_instance_valid(scooter):
		_scooter_parked = true
		if scooter.global_position.distance_to(Vector3(560.5, 0.25, -166.0)) < 2.0:
			scooter.global_position = SCOOTER_PARK_POS

	if state == HeroState.ON_BIKE and seat_anchor:
		hero.global_transform = seat_anchor.global_transform
	elif state == HeroState.ON_SCOOTER and _ensure_scooter_anchor() != null:
		hero.global_transform = scooter_seat.global_transform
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
			hero.global_position = _driver_pose_world(active_car)
			hero.rotation.y = active_car.rotation.y
		# Only the V-key camera toggle is polled at render rate. Camera
		# POSITIONING moved to _update_car_camera(), driven from
		# _physics_process — see the round-3 stutter note there.
		var v_now := Input.is_key_pressed(KEY_V)
		if v_now and not _v_was_pressed:
			toggle_car_camera()
		_v_was_pressed = v_now

	# Program 7 item 1: the on-foot camera must never be stolen/stuck
	# (bike chase cam claims current in its _ready; order changes or a
	# cutscene return could leave the player watching from elsewhere).
	# Reclaim only while the player actually controls the hero, so
	# story cutscenes (control_enabled=false) keep their camera.
	if state == HeroState.ON_FOOT and hero.control_enabled and hero.camera and not hero.camera.current:
		hero.camera.current = true
		if not hero.visible:
			hero.visible = true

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
	# Polish item 6: no hard cut. The camera starts where the on-foot
	# camera was and eases in CAR-LOCAL space to the door-side framing
	# over ~0.65 s (round-10 door-side/height clamps still apply to the
	# destination, so the path settles on the door flank, never over
	# the hood/roof), then tracks it with a soft follow.
	var inv := car.global_transform.affine_inverse()
	var target_local := inv * desired
	target_local.x = minf(target_local.x, -1.15)
	target_local.y = clampf(target_local.y, 0.75, 1.45)
	if delta >= 1.0:
		_entry_cam_start_local = inv * car_cam.global_position
		_entry_cam_t = 0.0
		return
	_entry_cam_t = minf(_entry_cam_t + delta / 0.65, 1.0)
	var ease_t := _entry_cam_t * _entry_cam_t * (3.0 - 2.0 * _entry_cam_t)
	var local := _entry_cam_start_local.lerp(target_local, ease_t)
	if _entry_cam_t >= 1.0:
		var cur_local := inv * car_cam.global_position
		local = cur_local.lerp(target_local, clampf(6.0 * delta, 0.0, 1.0))
		local.x = minf(local.x, -1.15)
		local.y = clampf(local.y, 0.75, 1.45)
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
		var d := maxf(from.distance_to(hp) - 0.30, 2.2) # keep hero+door framed, never inside the car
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
		# P10-2A auto-centre: orbit/lift ease home after the drag ends,
		# quicker the faster the car travels (eyes forward at speed).
		_car_cam_hold_t = maxf(_car_cam_hold_t - delta, 0.0)
		if _car_cam_hold_t <= 0.0 and _car_cam_touch_idx == -1:
			var spd := absf(float(active_car.get("current_speed"))) \
				if "current_speed" in active_car else 0.0
			var home := clampf((0.55 + spd * 0.045) * delta, 0.0, 1.0)
			_car_cam_orbit = lerpf(_car_cam_orbit, 0.0, home)
			_car_cam_lift = lerpf(_car_cam_lift, 0.0, home)
		if absf(_car_cam_orbit) > 0.001:
			back_dir = Basis(Vector3.UP, _car_cam_orbit) * back_dir
		var pivot_world := active_car.global_position + Vector3(0.0, 1.35, 0.0)
		var desired := active_car.global_position + back_dir * active_car.cam_distance + Vector3(0.0, 2.35 + _car_cam_lift, 0.0)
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
				# Program 7 item 1: never pull inside the car body
				# (was 1.6 m from pivot = on the roof/in the cabin).
				var dist := maxf(safe_vec.length() - 0.35, 3.4)
				desired = pivot_world + safe_vec.normalized() * dist
		desired.y = maxf(desired.y, active_car.global_position.y + 1.6)
		# Asymmetric follow: pull in fast for walls, ease back out.
		var cur_d := car_cam.global_position.distance_to(pivot_world)
		var want_d := desired.distance_to(pivot_world)
		var rate := 16.0 if want_d < cur_d else 7.0
		car_cam.global_position = car_cam.global_position.lerp(desired, clampf(rate * delta, 0.0, 1.0))
		# FIX WS-E smooth chase: look slightly ahead of travel and
		# widen FOV with speed (sense of speed, no snap).
		var spd2 := absf(active_car.current_speed)
		var ahead := -active_car.global_transform.basis.z * clampf(spd2 * 0.10, 0.0, 2.4)
		car_cam.look_at(active_car.global_position + Vector3(0.0, 1.25, 0.0) + ahead, Vector3.UP)
		car_cam.fov = lerpf(car_cam.fov, clampf(62.0 + spd2 * 0.28, 62.0, 72.0), clampf(4.0 * delta, 0.0, 1.0))

## --- Polish items 2+6: scripted presentation helpers ---
func _smooth(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

func _local_yaw(dir: Vector3) -> float:
	return atan2(-dir.x, -dir.z)

## Plan a walk path in vehicle-local space from the hero's current spot
## to `stage`, routing around the body (half extents hw/hl) via the
## nearer bumper when he starts on the wrong side / in front / behind.
## P12 hotfix (mounted backwards): with `rear_approach` (bike/scooter
## mount) the route NEVER comes around the front wheel. The old
## nearer-bumper route sent front/right approaches around the nose, so
## the final leg travelled +Z (toward the tail) and the hero arrived at
## the seat facing backwards, then swung into the seat still rotating
## from ~180 degrees. Now he always loops around the rear and walks the
## last leg forward (-Z) into the staging point, arriving facing the
## same way as the bike regardless of approach angle/side.
func _plan_walk_path(veh: Node3D, stage: Vector3, hw: float, hl: float,
		rear_approach: bool = false) -> void:
	var start: Vector3 = veh.global_transform.affine_inverse() * hero.global_position
	start.y = 0.0
	_seq_path.clear()
	_seq_path.append(start)
	var clear_x := -(hw + 0.85)
	if rear_approach:
		# Penultimate point behind the stage: final leg is pure -Z.
		var approach := Vector3(stage.x, 0.0, stage.z + 1.25)
		var rear_z := hl + 0.95
		if start.x > clear_x + 0.25:
			# Right side / in front of the body: loop around the rear.
			if start.z < rear_z - 0.2:
				_seq_path.append(Vector3(maxf(start.x, hw + 0.85), 0.0, rear_z))
			_seq_path.append(Vector3(clear_x, 0.0, rear_z))
		elif start.z < approach.z - 0.2:
			# Front-left: walk down the left side past the stage to the
			# approach point, then turn and walk forward into stage.
			_seq_path.append(Vector3(clear_x, 0.0, approach.z))
		_seq_path.append(approach)
		_seq_path.append(stage)
	else:
		if start.x > clear_x + 0.25:
			var route_z := -(hl + 0.95) if start.z < stage.z else (hl + 0.95)
			if absf(start.z) < hl + 0.55:
				_seq_path.append(Vector3(start.x, 0.0, route_z))
			_seq_path.append(Vector3(clear_x, 0.0, route_z))
		_seq_path.append(stage)
	_seq_path_len = 0.0
	for i in range(1, _seq_path.size()):
		_seq_path_len += _seq_path[i].distance_to(_seq_path[i - 1])
	# Snappy: ~3.2 m/s walk, faster (jog) only when the route is long.
	# Rear-approach mount routes are longer; allow a little more time so
	# he jogs around the back instead of sprint-sliding.
	_seq_walk_dur = clampf(_seq_path_len / 3.2, 0.22, 0.85 if rear_approach else 0.62)

## Position/facing along the planned path at time t (seconds).
## Returns walk speed (m/s) for animation sync.
func _walk_path_at(veh: Node3D, t: float, delta: float) -> float:
	var frac := _smooth(t / _seq_walk_dur) if _seq_walk_dur > 0.0 else 1.0
	var dist := frac * _seq_path_len
	var pos := _seq_path[_seq_path.size() - 1]
	var dir := Vector3(0.0, 0.0, -1.0)
	var acc := 0.0
	for i in range(1, _seq_path.size()):
		var seg := _seq_path[i].distance_to(_seq_path[i - 1])
		if seg > 0.001 and dist <= acc + seg:
			var k := (dist - acc) / seg
			pos = _seq_path[i - 1].lerp(_seq_path[i], k)
			dir = (_seq_path[i] - _seq_path[i - 1]).normalized()
			break
		acc += seg
	hero.global_position = veh.global_transform * pos
	var speed := 0.0
	if t < _seq_walk_dur:
		speed = _seq_path_len / _seq_walk_dur
		_seq_model_yaw = lerp_angle(_seq_model_yaw, _local_yaw(dir), clampf(11.0 * delta, 0.0, 1.0))
	hero.set_presentation_walk(speed, _seq_model_yaw)
	return speed

## Face the vehicle (+X local) while standing at the staging point.
func _face_vehicle(delta: float) -> void:
	_seq_model_yaw = lerp_angle(_seq_model_yaw, _local_yaw(Vector3.RIGHT), clampf(12.0 * delta, 0.0, 1.0))
	hero.set_presentation_walk(0.0, _seq_model_yaw)

func _begin_presentation(veh: Node3D) -> void:
	# Preserve the hero's visual facing while switching his body yaw to
	# the vehicle's, so model yaw becomes vehicle-local from here on.
	var world_model_yaw := hero.global_rotation.y + (hero.model_root.rotation.y if hero.model_root else 0.0)
	# Vehicle WORLD yaw (not local): a parented vehicle must not skew
	# the vehicle-local model yaw the mount sequence animates.
	hero.rotation = Vector3(0.0, veh.global_rotation.y, 0.0)
	_seq_model_yaw = wrapf(world_model_yaw - veh.global_rotation.y, -PI, PI)
	_seq_captured = false
	hero.control_enabled = false
	hero.begin_scripted_presentation()
	hero.set_presentation_model_yaw(_seq_model_yaw)

## Program 9 WS1 (won't mount): the city parks a static motorcycle
## on many curbs (StaticCurbBike_*) but only the single BikeV2 and
## the scooter were mountable, so pressing E beside the motorcycle
## next to the hero did nothing. Curb bikes are now mountable: the
## rideable bike takes the curb bike's place (curb visual hidden)
## and the normal mount sequence runs. Selection is nearest-first
## so E acts on the vehicle the player is actually standing at.
func _nearest_curb_bike(max_dist: float) -> Node3D:
	if hero == null:
		return null
	var now := Time.get_ticks_msec()
	# Rescan at most every 2 s and only after moving 15 m, keeping
	# candidates within 70 m (prompt calls this every frame).
	if now - _curb_cache_msec > 2000 and hero.global_position.distance_to(_curb_scan_pos) > 15.0:
		_curb_cache_msec = now
		_curb_scan_pos = hero.global_position
		_curb_cache.clear()
		var stack: Array[Node] = [get_tree().root]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			for ch in n.get_children():
				stack.append(ch)
			if n is Node3D and String(n.name).begins_with("StaticCurbBike") and (n as Node3D).visible \
					and (n as Node3D).global_position.distance_to(hero.global_position) < 70.0:
				_curb_cache.append(n)
	var best: Node3D = null
	var best_d := max_dist
	for cb in _curb_cache:
		if not is_instance_valid(cb) or not (cb as Node3D).visible:
			continue
		var d: float = hero.global_position.distance_to((cb as Node3D).global_position)
		if d < best_d:
			best_d = d
			best = cb
	return best

func try_mount_curb_bike() -> bool:
	if state != HeroState.ON_FOOT or hero == null or bike == null:
		return false
	var cb := _nearest_curb_bike(MOUNT_INTERACT_RADIUS + 0.6)
	if cb == null:
		return false
	# The rideable bike replaces the parked visual in place.
	bike.global_transform = Transform3D(
		Basis(Vector3.UP, cb.global_rotation.y), cb.global_position + Vector3(0, 0.5, 0))
	bike.velocity = Vector3.ZERO
	bike.current_speed = 0.0
	cb.visible = false
	var col := cb.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col == null:
		for ch in cb.get_children():
			if ch is CollisionShape3D:
				col = ch
	if col:
		col.disabled = true
	_curb_cache_msec = -100000
	_begin_mount(bike, false, false)
	return true

func try_toggle_mount() -> bool:
	# Phase 3 integration: touch discs stay live behind pause/game-over
	# dialogs; starting an enter/exit sequence while the tree is paused
	# strands it in ENTERING/EXITING_CAR (physics step frozen) until
	# unpause. Refuse the toggle while paused instead.
	if get_tree().paused:
		return false
	if state == HeroState.ON_FOOT:
		# Nearest mountable vehicle wins (bike / scooter / curb bike).
		var best_d := 1e9
		var best := ""
		if is_hero_near_bike():
			best_d = hero.global_position.distance_to(bike.global_position)
			best = "bike"
		if is_hero_near_scooter():
			var d := hero.global_position.distance_to(scooter.global_position)
			if d < best_d:
				best_d = d
				best = "scooter"
		var cb := _nearest_curb_bike(MOUNT_INTERACT_RADIUS + 0.6)
		if cb != null:
			var d := hero.global_position.distance_to(cb.global_position)
			if d < best_d:
				best_d = d
				best = "curb"
		# A nearer car door wins over a farther bike (prompt agrees).
		if best != "" and traffic_mgr and traffic_mgr.has_method("get_nearest_interactable_vehicle"):
			var near_car: TrafficVehicleV4 = traffic_mgr.get_nearest_interactable_vehicle(hero.global_position, CAR_INTERACT_RADIUS)
			if near_car != null and hero.global_position.distance_to(near_car.global_position) < best_d - 0.5:
				return try_begin_car_enter()
		match best:
			"bike": return try_mount()
			"scooter": return try_mount_scooter()
			"curb": return try_mount_curb_bike()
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
	return hero != null and boat != null and is_instance_valid(boat) and hero.global_position.distance_to(boat.global_position) <= 9.5

func try_mount_scooter() -> bool:
	if state != HeroState.ON_FOOT or not is_hero_near_scooter():
		return false
	_begin_mount(scooter, true, false)
	return true

## Polish item 2: mount = walk to the left side, face the bike, swing
## over into the seat with a pose blend — instead of an instant
## teleport-flip into a frozen pose (read as mounting backwards).
## Dismount runs the same sequence in reverse.
func _begin_mount(veh: Node3D, is_scooter: bool, reverse: bool,
		is_boat: bool = false) -> void:
	_mount_veh = veh
	_mount_is_scooter = is_scooter
	_mount_is_boat = is_boat
	_mount_reverse = reverse
	_mount_timer = 0.0
	if is_boat:
		# Phase 3 WS-B: step aboard from the side nearest the hero
		# (dock side at a berth), swing over the gunwale into the
		# helm seat. Seat local matches DriveableBoatV2 seat_anchor
		# (hull pivot at boat origin).
		var inv := veh.global_transform.affine_inverse()
		var hero_local: Vector3 = inv * hero.global_position
		var side := -1.0 if hero_local.x < 0.0 else 1.0
		_mount_stage_local = Vector3(side * 1.85, 0.55, 0.55)
		_mount_seat_local = Vector3(0.0, 1.04, 0.55)
	else:
		_mount_stage_local = Vector3(-0.95, 0.0, 0.30) if is_scooter else Vector3(-1.05, 0.0, 0.35)
		_mount_seat_local = SCOOTER_SEAT_LOCAL if is_scooter else Vector3(0.0, -0.16, 0.18)
	if reverse:
		veh.set_physics_process(false)
		if "current_speed" in veh:
			veh.set("current_speed", 0.0)
		_seq_path.clear()
		_seq_path.append(_mount_stage_local)
		_seq_path_len = 0.0
		_seq_walk_dur = 0.0
		_seq_model_yaw = 0.0
		_seq_captured = false
		hero.control_enabled = false
		hero.begin_scripted_presentation()
	else:
		_begin_presentation(veh)
		_mount_settle_started = false
		_plan_walk_path(veh, _mount_stage_local, 1.55 if is_boat else 0.45, 3.40 if is_boat else 1.10, not is_boat)
	state = HeroState.MOUNTING
	# Frame the mount from the vehicle's chase camera.
	if hero.camera:
		hero.camera.current = false
	if "chase_cam" in veh and veh.chase_cam:
		veh.chase_cam.current = true

func _step_mount_sequence(delta: float) -> void:
	if hero == null or _mount_veh == null or not is_instance_valid(_mount_veh):
		_mount_veh = null
		_apply_state(HeroState.ON_FOOT)
		return
	_mount_timer += delta
	var veh := _mount_veh
	if not _mount_reverse and _mount_timer < _seq_walk_dur:
		_walk_path_at(veh, _mount_timer, delta)
		return
	if not _mount_reverse and _mount_timer < _seq_walk_dur + SEQ_SETTLE_DUR:
		# P12 hotfix settle: standing at the left side, turn to face
		# bike-forward (-Z local, model yaw 0) BEFORE swinging over.
		# Rear-approach routing already arrives facing forward, so this
		# is normally a no-op; it guarantees the swing/seated blend can
		# never start from a backwards yaw on any approach.
		if not _mount_settle_started:
			_mount_settle_started = true
			_mount_settle_yaw = _seq_model_yaw
		var sk := _smooth((_mount_timer - _seq_walk_dur) / SEQ_SETTLE_DUR)
		_seq_model_yaw = lerp_angle(_mount_settle_yaw, 0.0, sk)
		hero.global_position = veh.global_transform * _mount_stage_local
		hero.set_presentation_walk(0.0, _seq_model_yaw)
		return
	var swing_t := (_mount_timer - (0.0 if _mount_reverse else _seq_walk_dur + SEQ_SETTLE_DUR)) / SEQ_SWING_DUR
	if swing_t < 1.0:
		if not _seq_captured:
			_seq_captured = true
			hero.capture_pose_blend_start()
			_wsb_clip_mode = hero.has_method("play_mount_clip") \
					and bool(hero.call("play_mount_clip",
							not _mount_reverse, SEQ_SWING_DUR))
			if not _wsb_clip_mode:
				hero.pause_presentation_anim()
		var k := _smooth(swing_t)
		var from_local := _mount_seat_local if _mount_reverse else _mount_stage_local
		var to_local := _mount_stage_local if _mount_reverse else _mount_seat_local
		var local := from_local.lerp(to_local, k)
		local.y += sin(k * PI) * 0.22 # leg-swing arc over the seat
		hero.global_position = veh.global_transform * local
		var yaw_from := 0.0 if _mount_reverse else _seq_model_yaw
		var yaw_to := _local_yaw(Vector3.RIGHT) if _mount_reverse else 0.0
		hero.set_presentation_model_yaw(lerp_angle(yaw_from, yaw_to, k))
		if _wsb_clip_mode:
			pass # Sitting_Enter/Exit clip owns the swing pose
		elif _mount_reverse:
			hero.apply_stand_pose_blend(k)
		elif _mount_is_scooter:
			hero.apply_scooter_seated_pose_blend(k)
		else:
			hero.apply_bike_seated_pose_blend(k)
		return
	# Sequence complete.
	var was_scooter := _mount_is_scooter
	var was_boat := _mount_is_boat
	var was_reverse := _mount_reverse
	_mount_veh = null
	_mount_is_boat = false
	if was_reverse and was_boat:
		# Step ashore: land on the dock when the safe exit is the
		# staging side, else the open-water safe point (swim).
		var safe_pos: Vector3 = veh.get_safe_exit_pos() \
			if veh.has_method("get_safe_exit_pos") \
			else veh.global_transform * _mount_stage_local
		_apply_state(HeroState.ON_FOOT)
		hero.global_position = safe_pos
		hero.velocity = Vector3.ZERO
		hero.reset_on_foot_after_exit(veh.rotation.y)
		dismount_count += 1
	elif was_reverse:
		_apply_state(HeroState.ON_FOOT)
		hero.global_position = veh.global_transform * _mount_stage_local
		hero.reset_on_foot_after_exit(veh.rotation.y)
		dismount_count += 1
	elif was_boat:
		_apply_state(HeroState.ON_BOAT)
		mount_count += 1
	elif was_scooter:
		_apply_state(HeroState.ON_SCOOTER)
		mount_count += 1
	else:
		_apply_state(HeroState.ON_BIKE)
		mount_count += 1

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
	_begin_mount(scooter, true, true)
	return true

func try_enter_boat() -> bool:
	if state != HeroState.ON_FOOT or not is_hero_near_boat():
		return false
	# Phase 3 WS-B: boarding presentation (walk to gunwale, step
	# aboard, sit) instead of instant teleport into the helm seat.
	_begin_mount(boat, false, false, true)
	return true

func try_exit_boat() -> bool:
	if state != HeroState.ON_BOAT or boat == null:
		return false
	if boat.get_speed_kmh() > MAX_DISMOUNT_SPEED_KMH + 4.0:
		return false
	# Phase 3 WS-B: stand up and step ashore (reverse boarding);
	# completion lands on get_safe_exit_pos().
	_begin_mount(boat, false, true, true)
	return true

## WS-B carfix: extra seat sink for low-roof categories. The driver
## pose origin puts the pelvis on the cushion with only ~3 cm (sports)
## to ~12 cm (sedan) of head clearance; sinking a few cm into the
## cushion (soft seat) plus the deeper POSE_CAR recline keeps the
## head below the roofline on every enterable car.
func _seat_sink(car: TrafficVehicleV4) -> float:
	match car.vehicle_category:
		"sports", "supercar":
			return 0.10
		"pickup":
			return 0.09
		"sedan":
			return 0.09
		"taxi":
			return 0.07
		"economy", "luxury", "police":
			return 0.06
		"delivery":
			return 0.03
		_:
			return 0.02

func _driver_pose_world(car: TrafficVehicleV4) -> Vector3:
	return car.get_driver_pose_world_pos() \
			- car.global_transform.basis.y * _seat_sink(car)

## WS-B carfix: plan stage/threshold/edge/seat points in car-local
## space from the car's own seat anchor + collider half-width, so the
## same sequence works for every category. Stage sits behind the
## door's swing arc; threshold is in the open doorway; edge puts the
## butt on the seat edge with feet still planted outside the sill.
func _plan_entry_geometry(car: TrafficVehicleV4) -> void:
	var inv := car.global_transform.affine_inverse()
	_entry_cushion_local = inv * car.get_seat_world_pos()
	_entry_seat_local = inv * _driver_pose_world(car)
	var hw := 1.0
	var col := car.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col and col.shape is BoxShape3D:
		hw = (col.shape as BoxShape3D).size.x * 0.5
	_entry_hw = hw
	var cz := _entry_cushion_local.z
	# Stage within arm's reach of the handle (was 0.82 behind the seat
	# centre — the reach pose pointed at empty air past the B-pillar).
	# Still clear of the panel swing arc (panel end sweeps to
	# z ~= cz-0.02 at full open; hero stands at cz+0.34 and steps back).
	_entry_stage_local = Vector3(-(hw + 0.50), 0.0, cz + 0.12)
	_entry_thresh_local = Vector3(-(hw + 0.40), 0.0, cz + 0.04)
	# Cockpit door assembly geometry (VehicleInteriorAndFX): pivot at
	# (-hw+0.04, cushion+0.18, cz-0.45), handle child at
	# (-0.065, +0.16, +0.72), panel swings -62 deg about the pivot.
	_door_pivot_local = Vector3(-hw + 0.04,
			_entry_cushion_local.y + 0.18, cz - 0.45)
	_frame_rear_local = Vector3(-hw + 0.02,
			_entry_cushion_local.y + 0.44, cz + 0.46)
	_frame_front_local = Vector3(-hw + 0.04,
			_entry_cushion_local.y + 0.46, cz - 0.40)
	_entry_edge_local = Vector3(
			maxf(_entry_seat_local.x - 0.30, -(hw - 0.16)),
			_entry_seat_local.y, cz)
	_sit_captured = false

## WS-B natural2: world position of the door handle at a given open
## amount (0 closed, 1 = -62 deg), so the reaching/pulling hand stays
## glued to the handle while the panel swings.
func _door_handle_world(car: TrafficVehicleV4, open_amt: float) -> Vector3:
	var local := _door_pivot_local + Basis(Vector3.UP,
			deg_to_rad(-62.0) * clampf(open_amt, 0.0, 1.0)) \
			* Vector3(-0.065, 0.16, 0.72)
	return car.global_transform * local

func _frame_world(car: TrafficVehicleV4, rear: bool) -> Vector3:
	return car.global_transform * \
			(_frame_rear_local if rear else _frame_front_local)

## Wheel grip world target during the final entry / first exit beats,
## so hands land on the rim before ON_CAR steering IK takes over.
func _wheel_grip_world(car: TrafficVehicleV4, side: String) -> Vector3:
	var centre := _entry_cushion_local + Vector3(0.0, 0.39, -0.34)
	var gx := -0.165 if side == "left" else 0.165
	return car.global_transform * (centre + Vector3(gx, 0.0, -0.02))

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
	# FIX WS-E: no teleport-jacking a car at speed. Block it / wait
	# for a stop (traffic yields to the hero in the lane), then pull
	# the driver out. Empty parked cars enter at any (zero) speed.
	if car.is_occupied_by_npc() and absf(car.current_speed) > CARJACK_MAX_SPEED:
		return false
	_hijack_car = car
	_hijack_timer = 0.0
	_hijack_ejected = false
	_hijack_was_occupied = car.is_occupied_by_npc()
	# Round 6: reserve the car for the whole enter sequence. Until
	# enter_player_control() runs (~0.74 s), is_player_controlled is
	# still false and the traffic manager could recycle/despawn this
	# exact car mid-sequence (its lifecycle now skips reserved cars,
	# and the car itself holds still instead of driving its route).
	car.is_hijack_reserved = true
	car.current_speed = 0.0
	# Polish item 6 + WS-B carfix: plan the approach in car-local
	# space (stage behind the door swing, doorway threshold, seat
	# edge, seat); the walk routes around the body from
	# front/rear/passenger side.
	_plan_entry_geometry(car)
	var hw := _entry_hw
	var hl := 2.5
	var col := car.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col and col.shape is BoxShape3D:
		hl = (col.shape as BoxShape3D).size.z * 0.5
	_begin_presentation(car)
	_plan_walk_path(car, _entry_stage_local, hw, hl)
	car.set_door_open_amount(0.0)
	state = HeroState.ENTERING_CAR
	# Hand the view to the car camera NOW (selftest fix), but start it
	# exactly where the on-foot camera is and ease to the door framing
	# (polish item 6) instead of cutting.
	if car_cam:
		if hero.camera:
			car_cam.global_transform = hero.camera.global_transform
			car_cam.fov = hero.camera.fov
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
	var car := _hijack_car
	# Phase 1: walk around the body to the door-side staging point.
	# (Was: exponential slide straight at the door — through the hood /
	# trunk / passenger side — in Idle pose, then stuck on the capsule
	# collision outside the door and popped into the seat.)
	if _hijack_timer < _seq_walk_dur:
		_walk_path_at(car, _hijack_timer, delta)
		return
	var t2 := _hijack_timer - _seq_walk_dur
	# Phase 2: face the door, reach for the handle, door swings open
	# in sync with the reach (not while he is still walking up).
	if t2 < ENTRY_REACH_DUR:
		if not _seq_captured:
			_seq_captured = true
			hero.capture_pose_blend_start()
			hero.pause_presentation_anim()
		_face_vehicle(delta)
		var rk := _smooth(t2 / ENTRY_REACH_DUR)
		# WS-B natural2: hand travels to the handle FIRST (grip by
		# ~40%), only then does the panel swing, hand glued to the
		# handle as it arcs; left hand braces the B-pillar frame.
		# Hero steps back/up-stage as the panel arcs toward him so it
		# never sweeps through his legs.
		var door_amt := _smooth(clampf((rk - 0.38) / 0.62, 0.0, 1.0))
		car.set_door_open_amount(door_amt)
		# Step IN to the handle as the hand reaches (shoulder must get
		# within ~0.2 m horizontal of it — handle is 0.51 m below the
		# shoulder, near full arm extension), then step back/rear as
		# the panel swings, hand glued to the handle throughout.
		var step_in := _smooth(clampf(rk / 0.40, 0.0, 1.0))
		var back := _entry_stage_local \
				+ Vector3(0.26 * step_in, 0.0, -0.02 * step_in) \
				+ Vector3(-0.28, 0.0, 0.14) * door_amt
		hero.global_position = car.global_transform * back
		# Grip + pull, then RELEASE as the handle arcs forward beyond
		# arm reach (holding on would stretch the arm through the
		# panel); right hand moves to brace the front door frame.
		var grip_w := _smooth(clampf(rk / 0.40, 0.0, 1.0)) \
				* (1.0 - _smooth(clampf((door_amt - 0.55) / 0.30, 0.0, 1.0)))
		if grip_w > 0.05:
			hero.set_presentation_hand("right",
					_door_handle_world(car, door_amt), grip_w)
		else:
			hero.set_presentation_hand("right",
					_frame_world(car, false), 0.9)
		# Left hand stays free for balance during the reach (the rear
		# frame is out of arm's reach while facing the car; it braces
		# once he turns his back to the seat in the doorway).
		hero.set_presentation_hand("left", _frame_world(car, true), 0.0)
		hero.apply_door_reach_pose_blend(rk)
		return
	# FIX WS-E Phase 2b: pull the driver out. Door fully open, hero
	# hauls him from the seat to the ground beside the car (visible
	# drag + stumble, Sitting_Exit on the real body); only then does
	# the ejected actor spawn, exactly where the drag ends.
	var pull_dur := ENTRY_PULLOUT_DUR if (car.is_occupied_by_npc() or not _hijack_ejected and _hijack_was_occupied) else 0.0
	if t2 < ENTRY_REACH_DUR + pull_dur:
		var pt := (t2 - ENTRY_REACH_DUR) / maxf(pull_dur, 0.001)
		_face_vehicle(delta)
		car.set_door_open_amount(1.0)
		# WS-B natural2: haul with a braced left hand on the frame and
		# step well back/rear, so the ejected driver lands clear of the
		# hero with room for a natural step-back stumble (his balance
		# arms are InteractionAnim's layer — see report flag).
		hero.set_presentation_hand("left", _frame_world(car, true), 0.9)
		hero.set_presentation_hand("right",
				_door_handle_world(car, 1.0), 0.0)
		hero.apply_door_reach_pose_blend(1.0)
		car.set_driver_pullout(pt)
		var haul := _entry_stage_local + Vector3(-0.02, 0.0, 0.12) \
				+ Vector3(-0.62 * _smooth(pt), 0.0, 0.42 * _smooth(pt))
		hero.global_position = car.global_transform * haul
		return
	if not _hijack_ejected:
		_hijack_ejected = true
		_seq_captured = false
		if _hijack_was_occupied:
			var ground_pos: Vector3 = car.get_pullout_ground_pos()
			var reaction := car.eject_npc_driver()
			car_hijack_count += 1
			if crime_sys == null:
				crime_sys = get_node_or_null(NodePath("../CrimePoliceWeaponSystem"))
			if crime_sys and crime_sys.has_method("on_vehicle_hijacked"):
				crime_sys.on_vehicle_hijacked(car, ground_pos, reaction)
		else:
			car_enter_count += 1
	# Phase 3 (WS-B carfix): GTA-style sideways sit in three beats.
	# A: step from staging into the open doorway, turning to face OUT
	#    (back to the seat) with the walk clip.
	# B: sit back onto the seat edge — hips descend to cushion height
	#    while legs fold (feet planted outside the sill, then lift).
	# C: swing legs in over the sill while turning forward into the
	#    seat, hands to the wheel, door pulled shut at the end.
	# The old single diagonal lerp slid him through the B-pillar.
	var t3 := (t2 - ENTRY_REACH_DUR - pull_dur) / ENTRY_SIT_DUR
	if t3 < 1.0:
		_wsb_clip_mode = false
		var stage_back := _entry_stage_local + Vector3(-0.02, 0.0, 0.12)
		if pull_dur > 0.0:
			stage_back = _entry_stage_local + Vector3(-0.78, 0.0, 0.62)
		if t3 < 0.30:
			hero.resume_presentation_anim()
			var ka := _smooth(t3 / 0.30)
			var local_a := stage_back.lerp(_entry_thresh_local, ka)
			hero.global_position = car.global_transform * local_a
			# Face car (-PI/2) -> rear (-PI) -> out (-3PI/2 == PI/2):
			# turn away from the car, back to the seat.
			_seq_model_yaw = lerpf(-PI * 0.5, -PI * 1.5, ka)
			hero.set_presentation_walk(1.4 * sin(ka * PI) + 0.01,
					_seq_model_yaw)
			# Left hand keeps the B-pillar frame as he turns his back
			# to the seat (support while stepping into the doorway).
			hero.set_presentation_hand("left",
					_frame_world(car, true), 0.9)
			hero.set_presentation_hand("right",
					_frame_world(car, false), 0.9)
			hero.apply_hand_ik_now()
			car.set_door_open_amount(1.0)
			return
		if not _sit_captured:
			_sit_captured = true
			hero.capture_pose_blend_start()
			hero.pause_presentation_anim()
		if t3 < 0.62:
			var kb := _smooth((t3 - 0.30) / 0.32)
			var local_b := _entry_thresh_local.lerp(_entry_edge_local, kb)
			# Descend onto the cushion late; small lift so the folding
			# feet clear the sill instead of dragging through it.
			local_b.y = lerpf(0.0, _entry_edge_local.y,
					_smooth(clampf((kb - 0.25) / 0.75, 0.0, 1.0))) \
					+ sin(kb * PI) * 0.04
			hero.global_position = car.global_transform * local_b
			_seq_model_yaw = -PI * 1.5
			hero.set_presentation_model_yaw(_seq_model_yaw)
			# Both hands brace the door frame (left rear pillar,
			# right front pillar) while the hips lower to the cushion
			# edge — weight through the arms, feet planted outside.
			hero.set_presentation_hand("left",
					_frame_world(car, true), 0.95)
			hero.set_presentation_hand("right",
					_frame_world(car, false), 0.95)
			hero.apply_car_entry_pose_blend(kb * 0.72)
			car.set_door_open_amount(1.0)
			return
		var kc := _smooth((t3 - 0.62) / 0.38)
		# WS-B natural2 seat pivot: yaw (legs swinging in together)
		# leads, hip translation follows — he pivots on the cushion
		# edge instead of sliding diagonally, hips bow slightly out
		# and feet lift over the sill, then he settles into the seat.
		var trans := _smooth(clampf((kc - 0.18) / 0.82, 0.0, 1.0))
		var local_c := _entry_edge_local.lerp(_entry_seat_local, trans)
		local_c.x -= sin(kc * PI) * 0.07
		local_c.z += sin(kc * PI) * 0.04
		local_c.y += sin(kc * PI) * 0.05
		hero.global_position = car.global_transform * local_c
		# Out (-3PI/2) -> forward (-2PI == 0): legs arc in through
		# the rear half of the door opening, never through the pillar.
		_seq_model_yaw = lerpf(-PI * 1.5, -PI * 2.0, kc)
		hero.set_presentation_model_yaw(_seq_model_yaw)
		# Right hand pulls the door shut (glued to the handle as it
		# closes), then both hands land on the wheel rim; left hand
		# leaves the frame as the pivot completes.
		var door_amt := 1.0 - _smooth(clampf((kc - 0.45) / 0.35, 0.0, 1.0))
		car.set_door_open_amount(door_amt)
		var wheel_k := _smooth(clampf((kc - 0.82) / 0.18, 0.0, 1.0))
		if wheel_k > 0.0:
			hero.set_presentation_hand("left",
					_wheel_grip_world(car, "left"), wheel_k)
			hero.set_presentation_hand("right",
					_wheel_grip_world(car, "right"), wheel_k)
		else:
			hero.set_presentation_hand("left",
					_frame_world(car, true), 0.95 * (1.0 - kc))
			hero.set_presentation_hand("right",
					_door_handle_world(car, door_amt),
					_smooth(clampf((kc - 0.30) / 0.25, 0.0, 1.0)))
		hero.apply_car_entry_pose_blend(0.72 + kc * 0.28)
		return
	# Phase 4: hand control to player in car (pose/pos already match
	# the ON_CAR glue exactly, so there is no snap).
	car.set_door_open_amount(0.0)
	active_car = car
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
			car_cam.look_at(active_car.global_position + Vector3(0.0, 1.25, 0.0), Vector3.UP)
			car_cam.fov = 62.0
	return car_interior_cam

func try_exit_car() -> bool:
	if state != HeroState.ON_CAR or not is_instance_valid(active_car) or hero == null:
		return false
	if active_car.get_speed_kmh() > MAX_DISMOUNT_SPEED_KMH + 2.0:
		high_speed_blocked_count += 1
		return false
	_exit_car_ref = active_car
	_exit_car_yaw = active_car.rotation.y
	_exit_timer = 0.0
	active_car.current_speed = 0.0
	active_car.velocity = Vector3.ZERO
	hero.visible = true
	hero.global_position = _driver_pose_world(active_car)
	# Polish item 6 + WS-B carfix: exit mirrors the sideways-sit
	# entry — door opens, legs swing out, stand from the seat edge
	# facing out, step clear and shut the door.
	_plan_entry_geometry(active_car)
	_exit_target_pos = active_car.global_transform * _entry_stage_local
	_seq_model_yaw = 0.0
	_seq_captured = false
	hero.control_enabled = false
	hero.begin_scripted_presentation()
	state = HeroState.EXITING_CAR
	return true

func _step_exit_car_sequence(delta: float) -> void:
	if not is_instance_valid(_exit_car_ref) or hero == null:
		_exit_car_ref = null
		active_car = null
		_apply_state(HeroState.ON_FOOT)
		return
	_exit_timer += delta
	if _exit_timer < EXIT_DOOR_DUR:
		# Door swings open while he is still seated (visible swing);
		# right hand leaves the wheel for the handle, left braces.
		var dk := _smooth(_exit_timer / EXIT_DOOR_DUR)
		_exit_car_ref.set_door_open_amount(dk)
		hero.global_position = _driver_pose_world(_exit_car_ref)
		if not _seq_captured:
			_seq_captured = true
			hero.capture_pose_blend_start()
			hero.pause_presentation_anim()
		hero.set_presentation_hand("right",
				_door_handle_world(_exit_car_ref, dk), dk)
		hero.set_presentation_hand("left",
				_frame_world(_exit_car_ref, true), 0.8 * dk)
		hero.apply_car_exit_pose_blend(dk * 0.08)
		return
	# WS-B carfix exit beats, mirroring entry:
	# A: turn out + slide to seat edge (legs swing over the sill).
	# B: stand up from the edge facing out, legs unfold, feet plant.
	# C: step back clear of the door arc, turning forward, door shut.
	var t := (_exit_timer - EXIT_DOOR_DUR) / EXIT_SIT_DUR
	if t < 1.0:
		_wsb_clip_mode = false
		if _seq_captured and t < 0.02:
			_seq_captured = false # re-capture seated pose for swing-out
		if not _seq_captured:
			_seq_captured = true
			hero.capture_pose_blend_start()
			hero.pause_presentation_anim()
		if t < 0.38:
			var ka := _smooth(t / 0.38)
			# Seat pivot in reverse: slide to the cushion edge first,
			# then pivot out, legs swinging together over the sill.
			var trans_a := _smooth(clampf(ka / 0.72, 0.0, 1.0))
			var yaw_a := _smooth(clampf((ka - 0.22) / 0.78, 0.0, 1.0))
			var local_a := _entry_seat_local.lerp(_entry_edge_local, trans_a)
			local_a.x -= sin(ka * PI) * 0.06
			local_a.y += sin(ka * PI) * 0.05
			hero.global_position = _exit_car_ref.global_transform * local_a
			_seq_model_yaw = lerpf(0.0, PI * 0.5, yaw_a) # forward -> out
			hero.set_presentation_model_yaw(_seq_model_yaw)
			hero.set_presentation_hand("left",
					_frame_world(_exit_car_ref, true), 0.95)
			hero.set_presentation_hand("right",
					_frame_world(_exit_car_ref, false), 0.95)
			hero.apply_car_exit_pose_blend(ka * 0.30)
			_exit_car_ref.set_door_open_amount(1.0)
			return
		if t < 0.72:
			var kb := _smooth((t - 0.38) / 0.34)
			var local_b := _entry_edge_local.lerp(_entry_thresh_local, kb)
			local_b.y = lerpf(_entry_edge_local.y, 0.0,
					_smooth(clampf((kb - 0.20) / 0.80, 0.0, 1.0)))
			hero.global_position = _exit_car_ref.global_transform * local_b
			_seq_model_yaw = PI * 0.5
			hero.set_presentation_model_yaw(_seq_model_yaw)
			# Hands push off the frame as he stands, releasing as the
			# feet plant and weight comes onto the legs.
			hero.set_presentation_hand("left",
					_frame_world(_exit_car_ref, true), 0.95 * (1.0 - kb))
			hero.set_presentation_hand("right",
					_frame_world(_exit_car_ref, false), 0.95 * (1.0 - kb))
			hero.apply_car_exit_pose_blend(0.30 + kb * 0.70)
			_exit_car_ref.set_door_open_amount(1.0)
			return
		var kc := _smooth((t - 0.72) / 0.28)
		hero.resume_presentation_anim()
		var local_c := _entry_thresh_local.lerp(_entry_stage_local, kc)
		hero.global_position = _exit_car_ref.global_transform * local_c
		# Out (PI/2) -> forward (0) while stepping clear; door shuts
		# behind him over the same beat.
		_seq_model_yaw = lerpf(PI * 0.5, 0.0, kc)
		hero.set_presentation_walk(1.2 * sin(kc * PI) + 0.01,
				_seq_model_yaw)
		var door_amt := 1.0 - _smooth(kc)
		_exit_car_ref.set_door_open_amount(door_amt)
		# Right hand pushes the panel shut, glued to the handle,
		# releasing as he steps clear of the arc.
		hero.set_presentation_hand("right",
				_door_handle_world(_exit_car_ref, door_amt),
				sin(clampf(kc, 0.0, 1.0) * PI))
		hero.set_presentation_hand("left",
				_frame_world(_exit_car_ref, true), 0.0)
		hero.apply_hand_ik_now()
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

## Hotfix: a car prompt must mean a car the player can SEE, near
## him. The 4.8 m entry radius showed "[E] Enter Executive Luxury
## Sedan" for a car behind the camera. Prompt radius is tighter and
## the target must be in front of the camera; E-entry radius itself
## is unchanged.
const CAR_PROMPT_RADIUS: float = 3.6
func _prompt_target_visible(target_pos: Vector3) -> bool:
	if hero == null:
		return false
	if hero.global_position.distance_to(target_pos) > CAR_PROMPT_RADIUS:
		return false
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return true
	var to_t := target_pos - cam.global_position
	to_t.y = 0.0
	if to_t.length() < 0.01:
		return true
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0.0
	return fwd.normalized().dot(to_t.normalized()) > 0.15

func get_nearest_interact_prompt() -> String:
	if state in [HeroState.ON_BIKE, HeroState.ON_CAR, HeroState.ON_SCOOTER, HeroState.ON_BOAT, HeroState.MOUNTING, HeroState.ENTERING_CAR, HeroState.EXITING_CAR]:
		return ""
	var prompt_d := 1e9
	var prompt := ""
	if is_hero_near_bike():
		prompt_d = hero.global_position.distance_to(bike.global_position)
		prompt = "Mount Bike"
	if is_hero_near_scooter():
		var d := hero.global_position.distance_to(scooter.global_position)
		if d < prompt_d:
			prompt_d = d
			prompt = "Mount Scooter"
	var cb := _nearest_curb_bike(MOUNT_INTERACT_RADIUS + 0.6)
	if cb != null and hero.global_position.distance_to(cb.global_position) < prompt_d:
		prompt = "Mount Motorcycle"
	if prompt != "":
		# A nearer car door still wins over a farther bike.
		if traffic_mgr and traffic_mgr.has_method("get_nearest_interactable_vehicle"):
			var near_car: TrafficVehicleV4 = traffic_mgr.get_nearest_interactable_vehicle(hero.global_position, CAR_INTERACT_RADIUS)
			if near_car != null and _prompt_target_visible(near_car.get_driver_door_world_pos()) and hero.global_position.distance_to(near_car.get_driver_door_world_pos()) < prompt_d - 0.5:
				if near_car.is_occupied_by_npc():
					return _carjack_prompt(near_car)
				return "Enter %s" % near_car.vehicle_display_name
		return prompt
	if is_hero_near_boat():
		return Localization.t("Board Boat — sail to Port Umbra",
			"Board Boat")
	if traffic_mgr == null:
		traffic_mgr = get_node_or_null(traffic_path)
	if traffic_mgr and traffic_mgr.has_method("get_nearest_interactable_vehicle"):
		var car: TrafficVehicleV4 = traffic_mgr.get_nearest_interactable_vehicle(hero.global_position, CAR_PROMPT_RADIUS)
		if car != null and _prompt_target_visible(car.get_driver_door_world_pos()): # FIX WS-E door, not centre (long vehicles)
			if car.is_occupied_by_npc():
				return _carjack_prompt(car)
			return "Enter %s" % car.vehicle_display_name
	var static_car: StaticBody3D = _find_nearest_static_car(hero.global_position, CAR_PROMPT_RADIUS)
	if static_car != null and _prompt_target_visible(static_car.global_position):
		return "Enter %s" % str(static_car.get_meta("car_name", "Vehicle"))
	return ""

## FIX WS-E clear GTA prompt: what will happen, and what to do first
## when the car is still moving.
func _carjack_prompt(car: TrafficVehicleV4) -> String:
	if absf(car.current_speed) > CARJACK_MAX_SPEED:
		return "Block the %s to stop it" % car.vehicle_display_name
	if car.vehicle_category == "police":
		return "STEAL POLICE CAR"
	return "CARJACK %s" % car.vehicle_display_name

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
	_begin_mount(bike, false, false)
	return true

func try_dismount() -> bool:
	if state != HeroState.ON_BIKE or hero == null or bike == null:
		return false
	if bike.get_speed_kmh() > MAX_DISMOUNT_SPEED_KMH:
		high_speed_blocked_count += 1
		return false
	_begin_mount(bike, false, true)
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
		HeroState.MOUNTING: return "MOUNTING"
		HeroState.EXITING_CAR: return "EXITING"
		_: return "ON_FOOT"

func _apply_state(new_state: int) -> void:
	state = new_state
	# WS-A: crouch/head-track are on-foot states; never carry them
	# into a seat (foot IK fades via hero seated state).
	if state != HeroState.ON_FOOT and hero:
		hero.set_crouch(false)
		hero.touch_crouch = false
		hero.clear_look()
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
		# P12 hotfix seat invariant: seated facing is bike-forward,
		# independent of approach angle/side or sequence history.
		if hero.model_root:
			hero.model_root.rotation = Vector3.ZERO
		hero.global_transform = seat_anchor.global_transform
		if hero.camera: hero.camera.current = false
		bike.set_physics_process(true)
		if bike.chase_cam: bike.chase_cam.current = true
	elif state == HeroState.ON_SCOOTER and scooter:
		# Polish item 2: seated on the scooter seat with a scooter pose
		# (was: standing Idle on top of the seat, +0.72 m offset).
		hero.visible = true; hero.control_enabled = false
		var anchor := _ensure_scooter_anchor()
		hero.set_seated_mode(true, anchor)
		if hero.model_root:
			hero.model_root.rotation = Vector3.ZERO
		if anchor:
			hero.global_transform = anchor.global_transform
		if hero.has_method("apply_scooter_seated_pose"):
			hero.apply_scooter_seated_pose()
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
			car_seat_anchor.global_transform = Transform3D(Basis(Vector3.UP, active_car.rotation.y), _driver_pose_world(active_car))
			hero.set_seated_mode(true, car_seat_anchor)
			if hero.has_method("apply_car_seated_pose"):
				hero.apply_car_seated_pose()
		else:
			hero.set_seated_mode(true)
		if hero.camera: hero.camera.current = false
		if car_cam and is_instance_valid(active_car):
			if active_car.has_method("set_interior_cam_active"):
				active_car.set_interior_cam_active(car_interior_cam)
			# Polish item 6: keep the entry camera where it is; the
			# chase follow lerps it behind the car instead of snapping.
			car_cam.current = true

func _on_mount_zone_entered(body: Node3D) -> void:
	if body == hero:
		_hero_in_mount_zone = true

func _on_mount_zone_exited(body: Node3D) -> void:
	if body == hero:
		_hero_in_mount_zone = false
