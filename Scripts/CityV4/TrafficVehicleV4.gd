class_name TrafficVehicleV4
extends TrafficVehicleV3

## Extends TrafficVehicleV3 with:
## - Proportional headway following distance (smooth braking & acceleration)
## - Yellow-light stopping-distance decision via TrafficLightControllerV4
## - Cornering speed reduction & lane-keeping
## - Active/Standby pool flag for gradual density scaling
## - Prepared Service & Emergency role profiles (with emergency dispatch reserved for future phase)

const FleetRegistry := preload("res://Scripts/CityV2/VehicleFleetRegistry.gd")
const InteriorFX := preload("res://Scripts/CityV2/VehicleInteriorAndFX.gd")
const DriverBuilder := preload("res://Scripts/CityV4/TrafficDriver.gd")
const _Bodies := preload("res://Scripts/Animation/CharacterBodies.gd")
const WheelRigScript := preload("res://Scripts/CityV2/WheelRig.gd")
const WHEEL_NAMES := ["wheel-front-left", "wheel-front-right", "wheel-back-left", "wheel-back-right"]

var is_active: bool = true
# VRAM round 3: pool slots above the initial active target defer their
# model build until first activation — an inactive slot used to hold a
# full GLB's textures+buffers resident from startup for nothing.
var _pending_category: String = ""
var _pending_is_bike: bool = false
var wheel_radius: float = 0.34
var _wheel_nodes: Array[Node3D] = [] # spin pivots (compat for tests)
var wheel_spin_accum: float = 0.0
# Program 3 A2: geometric wheel rig (spin = speed/radius, front steer).
# The old name-match ("wheel-front-left") matched NO fleet model, so no
# wheel ever rotated. Visual only — driving physics untouched.
var _wheel_rig: RefCounted = null
var _wheel_prev_yaw: float = 0.0
var _wheel_yaw_rate: float = 0.0
var _desired_speed_limit: float = -1.0
# Perf WS-B: squared distance to the player bike, written by
# TrafficManagerV4 each physics tick (0 = near/full detail when
# no manager is driving this vehicle, e.g. test harnesses).
var _dist2_to_player: float = 0.0
var _brake_lit: bool = false
var _yellow_decided_clear: bool = false
var _last_sig_cell: Vector2i = Vector2i(-1, -1)
var _spawn_age: float = 0.0
var _rb_wait_timer: float = 0.0
var _wall_block_timer: float = 0.0 # polish2 item5: head-on barrier contact hold
var _rb_creep_timer: float = 0.0
var ped_collision_logs: Array[String] = []
var max_zero_speed_streak: float = 0.0
var _cur_zero_speed_streak: float = 0.0
var _prev_speed: float = 0.0
var _brake_lights: Node3D = null
static var _shared_brake_mat: StandardMaterial3D = null

# Hijacking, Player-Driving & Category Physics
var vehicle_category: String = "sedan"
var vehicle_display_name: String = "Sedan"
var is_motorcycle: bool = false
var has_npc_driver: bool = true
var is_player_controlled: bool = false
var is_parked_empty: bool = false
var is_hijack_reserved: bool = false
var player_max_speed: float = 28.0
var player_accel: float = 14.0
var player_brake: float = 28.0
var player_turn_rate: float = 2.0
# Round 8: the remaining slots of the bike's movement formulas, so
# the player core below is BikeControllerV2's code with the car's
# values in the bike's slots (see _physics_process_player).
var player_coast_decel: float = 6.5    # bike: coast_decel
var player_reverse_speed: float = 6.0  # Slice B: 31 km/h reverse was unusable; 6 m/s = 22 km/h
var player_gravity: float = 24.0       # bike: gravity (was a hard-coded 20.0 in the player branch)
var last_wall_impact_speed: float = 0.0
var impact_count: int = 0 # Slice B telemetry: genuine into-wall impacts
var _impact_damp_cd: float = 0.0
var _grip: float = 1.0 # P10 integration: Atmosphere grip_factor (player car)
var _grip_tick: int = 0
var _atm: Node = null # P10 WS2: scrape-proof impact damping # bike parity: recorded on wall impact (the bike exposes it for impact consumers)
var cam_distance: float = 5.4
var driver_door_offset: Vector3 = Vector3(-1.35, 0.0, 0.15)
var _seat_local_offset: Vector3 = Vector3(-0.34, 0.52, 0.05)
var touch_throttle: float = 0.0
var touch_steer: float = 0.0
var touch_brake: bool = false
var touch_handbrake: bool = false # Phase 3 WS-A DRIFT disc
var use_auto_input: bool = false
var auto_throttle: float = 0.0
var auto_steer: float = 0.0
var auto_brake: bool = false
var auto_handbrake: bool = false
# Phase 3 WS-A driving feel + damage (cars; bikes keep WS-B behaviour
# because every use below is guarded by `not is_motorcycle`).
var drift_amount: float = 0.0 # 0 grip .. 1 full slide (public: HUD/tests)
var damage_level: int = 0 # 0 clean .. 3 heavy (smoke; fire = CrashSystem)
var _damage_points: float = 0.0
var _punctured: bool = false
var _steer_smooth: float = 0.0
var _drift_vel := Vector3.ZERO
var _body_roll: float = 0.0
var _body_pitch: float = 0.0
var _prev_player_speed: float = 0.0
var _tyre_smoke: CPUParticles3D = null

# Round 5 (bike-identical grounding): pre-hijack ground state, saved on
# enter_player_control() and restored on exit_player_control().
var _snap_len_before_player: float = -1.0 # -1 = not currently saved
var _model_y_before_player: float = 0.0
var _last_grounded_y: float = 0.0

# Interior Cockpit & Interactive Vehicle Functions
var _cockpit: Dictionary = {}
var _interior_cam_active: bool = false # round 7: gates the cabin dome light
var _cockpit_cat: String = ""
var engine_on: bool = true
var headlight_mode: int = 0 # 0=OFF, 1=LOW, 2=HIGH
var blinker_mode: int = 0   # 0=OFF, -1=LEFT, 1=RIGHT
var radio_mode: int = 0     # P12 WS4: always 0=OFF, synth music removed
var horn_active_timer: float = 0.0
# Phase 5 WS-B traffic manners: predictive yield cap, honk request
# (manager sounds it, global cooldown), lateral avoidance offset.
var _want_honk: bool = false
var _avoid_offset: float = 0.0
var _avoid_target: float = 0.0
var yield_events: int = 0
var _was_yielding: bool = false
var _blinker_timer: float = 0.0
var _blinker_lit: bool = false
var _horn_player: AudioStreamPlayer3D = null
var _radio_player: AudioStreamPlayer = null
var _key_prev: Dictionary = {}

# Polish item 7: visible NPC driver (procedural, shared mesh — see
# TrafficDriver.gd) + minimal cabin kit for cars whose full cockpit
# has not been built yet. Parented to model_root so the figure rolls
# and pitches with the body (motorcycle lean); model_root children
# are freed on every category rebuild, so fresh nodes are created
# per rebuild (meshes/material are shared, creation is trivial) and
# lazily with the deferred model build — inactive slots cost nothing.
var _driver_node: MeshInstance3D = null
var _cabin_node: MeshInstance3D = null
# FIX WS-E real-body driver LOD: nearest cars (<=30 m, global cap 4)
# swap the procedural figure for a real MakeHuman/CHR body on the
# Driving_Loop clip (hands on wheel); far cars keep the 1-draw figure.
# Identity (variant/gender/outfit) is shared with the ejected actor.
static var _real_driver_count: int = 0
const REAL_DRIVER_MAX := 6 # PHASE7 more readable real drivers (was 4)
const REAL_DRIVER_NEAR2 := 1444.0 # PHASE7 38 m (was 30 m)
const REAL_DRIVER_FAR2 := 2704.0 # PHASE7 52 m release hysteresis (was 45 m)
var _real_driver: Node3D = null
var _real_driver_graph = null
var _driver_head_yaw: float = 0.0
var _pullout_t: float = -1.0 # >=0 while hero drags driver out
var driver_reaction: String = ""
var carjack_count: int = 0

func driver_variant() -> int:
	return DriverBuilder.variant_for_slot(vehicle_id)
func driver_is_police() -> bool:
	return vehicle_category == "police"
func driver_body_kind() -> String:
	return DriverBuilder.body_kind_for_variant(driver_variant(), driver_is_police())
func has_real_driver() -> bool:
	return is_instance_valid(_real_driver) and _real_driver.visible

func set_category_from_path(glb_path: String) -> void:
	var low := glb_path.to_lower()
	if "police" in low:
		vehicle_category = "police"; vehicle_display_name = "Police Cruiser"
		player_max_speed = 35.0; player_accel = 17.5; player_brake = 32.0; player_turn_rate = 2.2; cam_distance = 5.6
	elif "ambulance" in low:
		vehicle_category = "ambulance"; vehicle_display_name = "Ambulance"
		player_max_speed = 27.0; player_accel = 11.5; player_brake = 24.0; player_turn_rate = 1.7; cam_distance = 6.4
	elif "firetruck" in low:
		vehicle_category = "truck"; vehicle_display_name = "Fire Truck"
		player_max_speed = 24.0; player_accel = 9.0; player_brake = 21.0; player_turn_rate = 1.45; cam_distance = 7.4
	elif "sports" in low:
		vehicle_category = "sports"; vehicle_display_name = "Sports Car"
		player_max_speed = 38.0; player_accel = 19.5; player_brake = 34.0; player_turn_rate = 2.35; cam_distance = 5.2
	elif "suv" in low:
		vehicle_category = "suv"; vehicle_display_name = "SUV"
		player_max_speed = 28.0; player_accel = 13.0; player_brake = 26.0; player_turn_rate = 1.85; cam_distance = 5.8
	elif "taxi" in low:
		vehicle_category = "taxi"; vehicle_display_name = "City Taxi"
		player_max_speed = 29.0; player_accel = 14.5; player_brake = 28.0; player_turn_rate = 2.05; cam_distance = 5.4
	elif "truck" in low or "delivery" in low or "garbage" in low:
		vehicle_category = "truck"; vehicle_display_name = "Heavy Truck"
		player_max_speed = 22.0; player_accel = 8.5; player_brake = 20.0; player_turn_rate = 1.45; cam_distance = 7.0
	elif "van" in low:
		vehicle_category = "suv"; vehicle_display_name = "Utility Van"
		player_max_speed = 25.0; player_accel = 11.0; player_brake = 24.0; player_turn_rate = 1.75; cam_distance = 6.0
	else:
		vehicle_category = "sedan"; vehicle_display_name = "Sedan"
		player_max_speed = 29.0; player_accel = 14.5; player_brake = 28.0; player_turn_rate = 2.0; cam_distance = 5.4
	player_max_speed = _p10_top_speed(vehicle_category, player_max_speed)
	# Slice B feel: launch was 16.7 m/s2 on a taxi (0-125 km/h in
	# 3 s, speedo flattened, steering unusable). 0.72 keeps a
	# strong arcade launch (~8 m/s2) with the taper doing the rest.
	player_accel *= 0.55

## P10 WS2 (Ashraf: "car speed doesn't increase"): the fleet spec
## top speeds capped ordinary cars at 90-104 km/h (sedan 29 m/s =
## 104), so the speedometer flattened almost immediately. Player
## top speed is now 120+ km/h class for normal cars (sedan ~123,
## economy ~121, sports ~161); heavy vehicles keep a proportional
## lift. AI cruise speed is derived separately and stays capped.
func _p10_top_speed(cat: String, spec_spd: float) -> float:
	if cat in ["bus", "truck", "ambulance", "delivery"]:
		return spec_spd * 1.15
	return maxf(spec_spd * 1.18, 33.5)

func is_occupied_by_npc() -> bool:
	return has_npc_driver and not is_player_controlled

## Round 6: a vehicle is OUT of the traffic-pool economy while it is
## reserved by an in-progress hijack, player-driven, or parked after
## being driven. The TrafficManagerV4 lifecycle (recycle, despawn,
## route assignment, visual rebuild, FPS density scaling) must never
## touch it. Root cause of Ashraf's "car disappears and reappears in
## random places": _update_gradual_density worked the pool by index
## with no player check — scale-down called set_active_in_pool(false)
## on the player's car mid-drive (invisible, physics off, position
## (0,-60,0)) and scale-up teleported it to a random spawn via
## _place_vehicle_near/assign_route. Both reproduced in
## test_teleport6_drive.gd (results in v1_pilot/teleport/results).
func is_protected_from_pool() -> bool:
	return is_player_controlled or is_parked_empty or is_hijack_reserved

func get_driver_door_world_pos() -> Vector3:
	return global_transform * driver_door_offset

## Polish item 7 (anchor audit): for the long vehicles the registry
## seat/door anchors sit at positive Z — inside the cargo box / rear
## of the bus (screenshot-verified: bus driver at the rear window,
## truck driver inside the cargo bed, delivery driver inside the
## box). The cabs are at the -Z end like every other category, so
## the anchors are corrected here (registry itself is out of scope
## for this item). This also fixes the hero hijack seat/door for
## these categories, which shared the same wrong anchors.
const CAB_ANCHOR_OVERRIDE := {
	"delivery": {"seat": Vector3(-0.40, 0.82, -1.32), "door": Vector3(-1.48, 0.0, -1.32)},
	"ambulance": {"seat": Vector3(-0.42, 0.92, -2.05), "door": Vector3(-1.58, 0.0, -2.05)},
	"bus": {"seat": Vector3(-0.48, 0.98, -3.35), "door": Vector3(-1.60, 0.0, -3.35)},
	"truck": {"seat": Vector3(-0.46, 1.05, -3.55), "door": Vector3(-1.62, 0.0, -3.55)},
}

## Program 5 item 2: adopt_visual is the parked static car's EXISTING
## visual holder. Promotion used to rebuild from the category alone,
## which re-rolled the fleet model (variant anti-repeat in
## VehicleFleetRegistry._pick_model_path actively excludes the model
## the parked car was wearing) and the tintable paint — Ashraf's
## "     " (white BMW M4 became a blue
## vinish coupe on entry). Adopting the node keeps the exact same
## model, paint and plate; only spec/collider/driver/wheel-rig are
## applied around it, exactly as for a traffic build.
func apply_fleet_category(cat: String, rng: RandomNumberGenerator, adopt_visual: Node3D = null) -> void:
	is_motorcycle = false
	var spec: Dictionary = FleetRegistry.get_car_spec(cat)
	vehicle_category = cat
	vehicle_display_name = str(spec["name"])
	role = int(spec["role"])
	player_max_speed = float(spec["max_spd"])
	player_accel = float(spec["accel"])
	player_brake = float(spec["brake"])
	player_turn_rate = float(spec["turn"])
	cam_distance = float(spec["cam"])
	driver_door_offset = spec["door"]
	_seat_local_offset = spec["seat"]
	if CAB_ANCHOR_OVERRIDE.has(cat):
		driver_door_offset = CAB_ANCHOR_OVERRIDE[cat]["door"]
		_seat_local_offset = CAB_ANCHOR_OVERRIDE[cat]["seat"]
	player_max_speed = _p10_top_speed(cat, player_max_speed) # P10 WS2
	player_accel *= 0.55 # Slice B launch feel (see above)
	cruise_speed = clampf(player_max_speed * 0.45, 9.5, 16.0)
	# AI pull-away keeps the spec rate; only the player launch softened.
	accel_rate = clampf(float(spec["accel"]) * 0.65, 6.5, 12.5)

	var col_sz: Vector3 = spec["col"]
	for ch in get_children():
		if ch is CollisionShape3D and ch.shape is BoxShape3D:
			(ch.shape as BoxShape3D).size = col_sz
			ch.position = Vector3(0.0, col_sz.y * 0.5 + 0.05, 0.0)
			break
	if front_ray:
		front_ray.position = Vector3(0.0, 0.85, -(col_sz.z * 0.5 + 0.2))

	if model_root:
		for ch in model_root.get_children():
			ch.queue_free()
		var vis: Node3D
		if adopt_visual != null and is_instance_valid(adopt_visual):
			vis = adopt_visual
			if vis.get_parent():
				vis.get_parent().remove_child(vis)
			vis.transform = Transform3D.IDENTITY
		else:
			vis = FleetRegistry.build_normalized_vehicle(cat, false, rng, true)
		model_root.add_child(vis)
		_attach_wheel_rig(vis, false)
		_setup_brake_lights()
	# New identity (adopted parked car or category swap): any cockpit
	# built for this slot's previous car sampled that car's paint for
	# the door assembly — force a rebuild against the current visual.
	_cockpit = {}
	_cockpit_cat = ""
	damage_level = 0
	_damage_points = 0.0
	_punctured = false
	drift_amount = 0.0
	_attach_driver_car(spec)

## Polish item 7: seat the NPC driver (+ cabin kit) for this category.
## Driver origin = seat cushion anchor; Y scale keeps the head under
## low roofs (sports coupe head clearance is only ~0.69 m above the
## cushion vs the figure's 0.88 m), with a matching forward lean.
func _fresh_driver_nodes(with_cabin: bool) -> void:
	_release_real_driver() # category rebuild: identity may change
	# Old nodes may already be queue_free'd by the model rebuild;
	# never reuse a node that is on its way out. Detach immediately
	# so the fresh node keeps the canonical name (a still-attached
	# queued namesake makes add_child auto-rename the new node).
	for old in [_driver_node, _cabin_node]:
		if is_instance_valid(old):
			if old.get_parent():
				old.get_parent().remove_child(old)
			old.queue_free()
	_cabin_node = null
	var parent: Node3D = model_root if model_root else self
	_driver_node = DriverBuilder.make_instance(null, "NPCDriver")
	parent.add_child(_driver_node)
	if with_cabin:
		_cabin_node = DriverBuilder.make_instance(null, "NPCCabin")
		parent.add_child(_cabin_node)

func _attach_driver_car(spec: Dictionary) -> void:
	var variant := DriverBuilder.variant_for_slot(vehicle_id)
	_fresh_driver_nodes(true)
	var col_sz: Vector3 = spec["col"]
	# Collider tops overstate some roofs (classic sedan: hair poked
	# through at scale 1.0, screenshot-verified) — keep a margin.
	var height_scale := clampf((col_sz.y - 0.22 - _seat_local_offset.y) / 0.88, 0.72, 0.97)
	var bulk := 0.94 + float(variant % 5) * 0.035
	_driver_node.mesh = DriverBuilder.car_driver_mesh(variant, driver_is_police())
	_driver_node.position = _seat_local_offset
	_driver_node.scale = Vector3(bulk, height_scale, 1.0)
	_driver_node.rotation = Vector3(-0.42 * (1.0 - height_scale), 0.0, 0.0)
	_cabin_node.mesh = DriverBuilder.cabin_mesh(col_sz.x)
	_cabin_node.position = _seat_local_offset
	# Long-vehicle cabs are narrower/shorter than their collider:
	# unscaled, the dash slab poked through the truck cab window and
	# the ambulance windshield (screenshot-verified).
	var cabin_xz := Vector2(0.78, 0.72) if CAB_ANCHOR_OVERRIDE.has(vehicle_category) else Vector2.ONE
	_cabin_node.scale = Vector3(cabin_xz.x, height_scale, cabin_xz.y)
	_cabin_node.rotation = Vector3.ZERO
	_refresh_driver_visibility()

## Polish item 7: single visibility rule for the NPC driver. Visible
## only while this vehicle is live traffic with an NPC at the wheel:
## hidden the moment the driver is ejected (hero takes the seat — no
## double driver), while the player drives, and while parked empty
## after being driven. The cabin kit additionally hides once the
## full cockpit exists (it would double the seats/dash/wheel).
func _refresh_driver_visibility() -> void:
	var show := is_active and has_npc_driver and not is_player_controlled and not is_parked_empty
	if is_instance_valid(_driver_node):
		_driver_node.visible = show and not has_real_driver()
	if is_instance_valid(_real_driver):
		_real_driver.visible = show
	if is_instance_valid(_cabin_node):
		_cabin_node.visible = show and not is_motorcycle and _cockpit.is_empty()

func apply_bike_category(cat: String, rng: RandomNumberGenerator) -> void:
	is_motorcycle = true
	var spec: Dictionary = FleetRegistry.get_bike_spec(cat)
	vehicle_category = cat
	vehicle_display_name = str(spec["name"])
	role = 0
	player_max_speed = float(spec["max_spd"])
	player_accel = float(spec["accel"])
	player_brake = 28.0
	player_turn_rate = float(spec["turn"])
	cam_distance = 3.8
	driver_door_offset = Vector3(-1.1, 0.0, 0.0)
	_seat_local_offset = Vector3(0.0, 0.85, 0.0)
	cruise_speed = clampf(player_max_speed * 0.50, 11.0, 17.5)
	accel_rate = clampf(player_accel * 0.70, 7.5, 13.5)

	var col_sz := Vector3(0.85, 1.25, 2.20)
	for ch in get_children():
		if ch is CollisionShape3D and ch.shape is BoxShape3D:
			(ch.shape as BoxShape3D).size = col_sz
			ch.position = Vector3(0.0, col_sz.y * 0.5 + 0.05, 0.0)
			break
	if front_ray:
		front_ray.position = Vector3(0.0, 0.75, -1.25)

	if model_root:
		for ch in model_root.get_children():
			ch.queue_free()
		var vis := FleetRegistry.build_normalized_vehicle(cat, true, rng, false)
		model_root.add_child(vis)
		_attach_wheel_rig(vis, true)
		_setup_brake_lights()
	_attach_rider_bike(cat)

## Polish item 7: full procedural rider (replaces the old floating
## torso-box + helmet sphere, which had no arms or legs). Origin at
## the seat; hands reach the grips, boots sit back on the pegs.
## Police bikes keep the blue-jacket / white-helmet convention.
func _attach_rider_bike(cat: String) -> void:
	var variant := DriverBuilder.variant_for_slot(vehicle_id)
	_fresh_driver_nodes(false)
	var bulk := 0.94 + float(variant % 5) * 0.035
	_driver_node.mesh = DriverBuilder.bike_rider_mesh(variant, cat == "police_bike")
	_driver_node.position = Vector3(0.0, 0.80, 0.26)
	_driver_node.scale = Vector3(bulk, 1.0, 1.0)
	_driver_node.rotation = Vector3.ZERO
	_refresh_driver_visibility()

func get_seat_world_pos() -> Vector3:
	return global_transform * _seat_local_offset

## Round 6 (visible driver): world position for the hero's ORIGIN while
## seated in this car. get_seat_world_pos() is the cushion point, but
## the hero rig's Hips bone rides 1.0094 m above its origin (measured
## in test_teleport6_drive.gd probe, model_scale 1.0), so the origin
## must sit this far BELOW the cushion point for the pelvis to rest on
## the seat (pelvis bone ends ~0.02 m above the seat point). Measured
## head clearance with this offset (probe, car seated pose): sedan
## +0.12 m, sports +0.03 m (worst case, roof 1.206 m), SUV +0.61 m,
## truck +0.69 m — the driver never pokes through the roof.
const DRIVER_ORIGIN_BELOW_SEAT := 0.99

func get_driver_pose_world_pos() -> Vector3:
	return global_transform * (_seat_local_offset + Vector3(0.0, -DRIVER_ORIGIN_BELOW_SEAT, 0.0))

## FIX WS-E varied driver reaction (deterministic per slot+carjack so
## it is testable, varied across cars): police always resist; tough
## drivers fight, some shout then flee, most flee. The hero can beat
## a resisting/fleeing driver after exiting (melee owns damage).
func eject_npc_driver() -> String:
	carjack_count += 1
	var roll := absi(vehicle_id * 31 + carjack_count * 17) % 10
	var reaction := "FLEE"
	if vehicle_category == "police":
		reaction = "RESIST"
	elif roll < 3:
		reaction = "RESIST"
	elif roll < 5:
		reaction = "SHOUT_FLEE"
	driver_reaction = reaction
	has_npc_driver = false
	_pullout_t = -1.0
	_release_real_driver()
	_refresh_driver_visibility() # item 7: driver leaves with the eject
	current_speed = 0.0
	velocity = Vector3.ZERO
	return reaction

## FIX WS-E pull-out presentation: t 0..1 drags the visible driver
## (real body if LOD-near, else procedural figure) from the seat out
## of the open door to the ground beside the car, tipping as he
## stumbles. HeroStateController drives t; eject spawns the actor at
## get_pullout_ground_pos() so there is no pop/teleport.
func set_driver_pullout(t: float) -> void:
	_pullout_t = clampf(t, 0.0, 1.0)
	var k := _pullout_t * _pullout_t * (3.0 - 2.0 * _pullout_t)
	var seat := _seat_local_offset
	var out_pos := Vector3(driver_door_offset.x - 0.55, 0.52, driver_door_offset.z + 0.55)
	if is_instance_valid(_real_driver):
		_real_driver.visible = true
		_real_driver.position = seat.lerp(out_pos, k) + Vector3(0.0, -DRIVER_ORIGIN_BELOW_SEAT + sin(k * PI) * 0.10, 0.0)
		_real_driver.rotation = Vector3(0.35 * sin(k * PI), PI - 0.9 * k, 0.28 * sin(k * PI))
		if _real_driver_graph:
			_real_driver_graph.set_action_loop("wsb/Sitting_Exit", 1.0, 1.4)
	elif is_instance_valid(_driver_node):
		_driver_node.visible = true
		_driver_node.position = seat.lerp(out_pos, k) + Vector3(0.0, sin(k * PI) * 0.08, 0.0)
		_driver_node.rotation = Vector3(-0.42 * (1.0 - _driver_node.scale.y) + 0.55 * sin(k * PI), -0.9 * k, 0.30 * sin(k * PI))

func get_pullout_ground_pos() -> Vector3:
	return global_transform * Vector3(driver_door_offset.x - 0.75, 0.05, driver_door_offset.z + 0.65)

func _release_real_driver() -> void:
	if is_instance_valid(_real_driver):
		_real_driver.queue_free()
		_real_driver_count = maxi(0, _real_driver_count - 1)
	if is_instance_valid(_real_driver_graph):
		(_real_driver_graph as Node).queue_free() # graph lives on vehicle
	_real_driver = null
	_real_driver_graph = null

func _update_real_driver_lod() -> void:
	if is_motorcycle or not is_active or not has_npc_driver or is_player_controlled or is_parked_empty:
		if is_instance_valid(_real_driver):
			_release_real_driver()
			_refresh_driver_visibility()
		return
	if is_instance_valid(_real_driver):
		if _dist2_to_player > REAL_DRIVER_FAR2 and _pullout_t < 0.0:
			_release_real_driver()
			_refresh_driver_visibility()
		return
	if _dist2_to_player > REAL_DRIVER_NEAR2 or _real_driver_count >= REAL_DRIVER_MAX:
		return
	if model_root == null:
		return
	var built: Dictionary = _Bodies.build(driver_body_kind(), self)
	if built.is_empty():
		return
	var inst: Node3D = built["node"]
	inst.name = "RealDriver"
	model_root.add_child(inst)
	inst.position = _seat_local_offset + Vector3(0.0, -DRIVER_ORIGIN_BELOW_SEAT, 0.0)
	inst.rotation = Vector3(0.0, PI, 0.0) # body faces +Z natively (CharacterBodies)
	_real_driver = inst
	_real_driver_graph = built["graph"]
	_real_driver_count += 1
	if driver_is_police():
		_Bodies.dress_officer(built, driver_variant())
	else:
		var outfit: Dictionary = DriverBuilder.outfit_for_variant(driver_variant())
		_Bodies.dress(inst, outfit["top"], outfit["bottom"], outfit["skin"], outfit["hair"])
	for n in inst.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).visibility_range_end = 55.0
	if _real_driver_graph:
		_real_driver_graph.set_locomotion(Vector2.ZERO)
		# Phase 2: Mixamo drivers sit with the ready Mixamo
		# Driving clip (hips baked per body); other rigs keep
		# the wsb seat pose.
		if driver_body_kind().begins_with("mix_"):
			_real_driver_graph.set_action_loop("mix/Driving", 1.0)
		else:
			_real_driver_graph.set_action_loop(
				"wsb/Driving_Loop", 1.0)
	_refresh_driver_visibility()

## FIX WS-E natural driver: head/shoulders turn toward the upcoming
## turn (junction look), glance at the hero when blocked/stopped,
## small idle sway otherwise. Applied to whichever figure is shown.
func _update_driver_head(delta: float) -> void:
	if not has_npc_driver or is_player_controlled:
		return
	var target := sin(Time.get_ticks_msec() * 0.00035 + float(vehicle_id) * 1.7) * 0.10
	if wp_index >= 0 and wp_index < waypoints.size() and current_speed > 1.0:
		var to_tgt := waypoints[wp_index] - global_position
		to_tgt.y = 0.0
		if to_tgt.length_squared() > 4.0:
			var local_dir := global_transform.basis.inverse() * to_tgt.normalized()
			target = clampf(atan2(-local_dir.x, -local_dir.z), -0.55, 0.55)
	elif current_speed < 0.4 and _cached_must_yield:
		target = 0.38 # look at whoever is blocking the car
	_driver_head_yaw = lerpf(_driver_head_yaw, target, clampf(3.5 * delta, 0.0, 1.0))
	if _pullout_t >= 0.0:
		return
	if is_instance_valid(_real_driver) and _real_driver.visible:
		_real_driver.rotation.y = PI + _driver_head_yaw * 0.55
	elif is_instance_valid(_driver_node) and _driver_node.visible:
		_driver_node.rotation.y = _driver_head_yaw

func ensure_cockpit_built() -> void:
	if is_motorcycle:
		return
	if not _cockpit.is_empty() and _cockpit_cat == vehicle_category and is_instance_valid(_cockpit.get("rig")):
		return
	var cockpit_spec: Dictionary = FleetRegistry.get_car_spec(vehicle_category).duplicate()
	if CAB_ANCHOR_OVERRIDE.has(vehicle_category):
		cockpit_spec["seat"] = _seat_local_offset # item 7 anchor audit
	_cockpit = InteriorFX.build_car_cockpit(self, cockpit_spec)
	_cockpit_cat = vehicle_category
	_refresh_driver_visibility() # item 7: cabin kit yields to the cockpit
	_apply_headlight_visuals()

func set_door_open_amount(t: float) -> void:
	ensure_cockpit_built()
	var dp: Node3D = _cockpit.get("door_pivot", null)
	if dp and is_instance_valid(dp):
		dp.visible = (t > 0.02)
		dp.rotation_degrees.y = lerpf(0.0, -62.0, clampf(t, 0.0, 1.0))

func get_cockpit_cam_world_transform() -> Transform3D:
	# Phase 3 WS-A: eye at the driver's head, not 12 cm behind the
	# wheel (the old -0.22 z put the gauge cluster across the screen).
	var eye_local := _seat_local_offset + Vector3(0.0, 0.64, 0.10) # FIX WS-E: eye above dash line
	var eye_world := global_transform * eye_local
	var fwd := -global_transform.basis.z
	var look_pt := eye_world + fwd * 10.0 + Vector3(0.0, -0.85, 0.0)
	return Transform3D(Basis.looking_at(look_pt - eye_world, Vector3.UP), eye_world)

func set_interior_cam_active(active: bool) -> void:
	_interior_cam_active = active
	for sb in _cockpit.get("seat_backs", []):
		if is_instance_valid(sb):
			sb.visible = not active
	_update_cabin_dome()

## Round 7 (P1): cabin dome light — on while the player drives in chase
## view (off in interior cam, where the camera sits at the driver's eyes,
## and off whenever nobody is driving) so the seated driver is visible
## through the glass at night/dusk without washing out the day cabin.
func _update_cabin_dome() -> void:
	var dome: OmniLight3D = _cockpit.get("dome_light", null)
	if dome and is_instance_valid(dome):
		dome.light_energy = (0.55 if _interior_cam_active else 0.85) if is_player_controlled else 0.0 # FIX WS-E: cockpit readable in interior cam too

func toggle_engine() -> bool:
	engine_on = not engine_on
	if not engine_on and _radio_player:
		_radio_player.stop()
	elif engine_on and radio_mode > 0:
		_update_radio_audio()
	return engine_on

func cycle_headlights() -> int:
	headlight_mode = (headlight_mode + 1) % 3
	_apply_headlight_visuals()
	return headlight_mode

## Stutter/headlight fix: explicit setter for the automatic night sync in
## CoastalTestRoot (mirrors the bike's auto headlight). Sets the mode and
## re-applies visuals; safe before the cockpit exists (ensure_cockpit_built
## re-applies visuals when it builds). Manual L cycling still uses
## cycle_headlights(); the root keeps a manual-override latch.
func set_headlight_mode(m: int) -> int:
	headlight_mode = clampi(m, 0, 2)
	_apply_headlight_visuals()
	return headlight_mode

func _apply_headlight_visuals() -> void:
	if _cockpit.is_empty():
		return
	var mat := InteriorFX._mat_headlight_off
	if headlight_mode == 1: mat = InteriorFX._mat_headlight_low
	elif headlight_mode == 2: mat = InteriorFX._mat_headlight_high
	for hm in _cockpit.get("hl_meshes", []):
		if is_instance_valid(hm):
			hm.material_override = mat
	var spot: SpotLight3D = _cockpit.get("hl_spot", null)
	if spot and is_instance_valid(spot):
		spot.visible = (headlight_mode > 0)
		# Round 7 (P2): the old LOW 2.2 / HIGH 5.0 at attenuation 1.0 never
		# produced a visible pool on the road (playtest: 60 screenshots, no
		# pool in any). Raised energy + longer range + gentler attenuation;
		# tuned against night screenshots so LOW pools reach ~20 m and HIGH
		# reaches further without blowing out the near field.
		spot.light_energy = 16.0 if headlight_mode == 1 else (36.0 if headlight_mode == 2 else 0.0)
		spot.spot_range = 38.0 if headlight_mode == 1 else 60.0
		spot.spot_attenuation = 0.45 if headlight_mode == 1 else 0.4

func toggle_blinker(dir: int) -> int:
	blinker_mode = 0 if blinker_mode == dir else dir
	_blinker_timer = 0.0
	_blinker_lit = (blinker_mode != 0)
	_apply_blinker_visuals()
	return blinker_mode

func _apply_blinker_visuals() -> void:
	if _cockpit.is_empty():
		return
	for lm in _cockpit.get("left_blinkers", []):
		if is_instance_valid(lm):
			lm.material_override = InteriorFX._mat_blinker_on if (_blinker_lit and blinker_mode == -1) else InteriorFX._mat_blinker_off
	for rm in _cockpit.get("right_blinkers", []):
		if is_instance_valid(rm):
			rm.material_override = InteriorFX._mat_blinker_on if (_blinker_lit and blinker_mode == 1) else InteriorFX._mat_blinker_off

func sound_horn() -> void:
	horn_active_timer = 0.35
	if _horn_player == null:
		# Slice F: positional horn (was flat 2D at -6 dB, equally loud
		# across the map). Inverse-distance attenuation, 90 m cap.
		_horn_player = AudioStreamPlayer3D.new()
		_horn_player.stream = InteriorFX.get_horn_stream()
		_horn_player.volume_db = -7.0
		_horn_player.unit_size = 5.0
		_horn_player.max_distance = 90.0
		_horn_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		_horn_player.position = Vector3(0.0, 1.0, 0.0)
		add_child(_horn_player)
	_horn_player.play()

func cycle_radio() -> int:
	# P12 WS4: in-car synth music stations removed (Ashraf: SFX, not
	# music). R is handled by RadioSystem (optional City Sounds);
	# this vehicle player must never start a music loop.
	radio_mode = 0
	_update_radio_audio()
	return radio_mode

func _update_radio_audio() -> void:
	# P12 WS4: no in-car music, ever. Keep the player stopped even
	# if legacy state set radio_mode > 0.
	radio_mode = 0
	if _radio_player:
		_radio_player.stop()

func get_interactive_hud_text() -> String:
	var eng := "ON" if engine_on else "OFF"
	var lgt := "OFF" if headlight_mode == 0 else ("LOW" if headlight_mode == 1 else "HIGH")
	var sig := "--" if blinker_mode == 0 else ("LEFT" if blinker_mode == -1 else "RIGHT")
	var rad := "OFF" if radio_mode == 0 else ("SynthFM" if radio_mode == 1 else "CoastFM")
	var hrn := " [HORN!]" if horn_active_timer > 0.0 else ""
	return "Eng:%s | Lights:%s | Sig:%s | Radio:%s%s" % [eng, lgt, sig, rad, hrn]

func enter_player_control() -> void:
	_release_real_driver() # FIX WS-E: hero takes the seat
	is_player_controlled = true
	is_hijack_reserved = false
	is_parked_empty = false
	has_npc_driver = false
	_refresh_driver_visibility() # item 7: hero is the only driver now
	_cached_must_yield = false
	engine_on = true
	current_speed = 0.0
	velocity = Vector3.ZERO
	# Round 5: ground the player-driven car exactly like the bike
	# (BikeControllerV2 sets floor_snap_length = 0.35 in _ready). The
	# engine-default 0.1 never registered is_on_floor() under the old
	# floor-ray spring (round 4 measured on_floor = 0.000 for a whole
	# drive). Guarded by the sentinel so a re-enter without an exit
	# cannot stack the model offset twice.
	if _snap_len_before_player < 0.0:
		_snap_len_before_player = floor_snap_length
		floor_snap_length = 0.35
		if model_root:
			# The collider's bottom edge floats +0.05 above the body
			# origin (shape centre = col_h/2 + 0.05), so grounded rest
			# settles the origin ~0.05 lower than the old hover pose.
			# Lift the visual model by the same offset: the exterior
			# (wheels) keeps its exact pre-change world height while
			# the physics origin carries the settle.
			_model_y_before_player = model_root.position.y
			model_root.position.y = _model_y_before_player + 0.05
	_last_grounded_y = global_position.y
	ensure_cockpit_built()
	_update_cabin_dome()
	set_door_open_amount(0.0)

func exit_player_control() -> void:
	is_player_controlled = false
	is_parked_empty = true
	has_npc_driver = false
	_refresh_driver_visibility() # item 7: parked empty stays empty
	# Round 5: restore pre-hijack ground state (see enter_player_control).
	# Note: the traffic manager never recycles a parked_empty vehicle
	# back into AI traffic, so this is hygiene for re-hijack cycles.
	if _snap_len_before_player >= 0.0:
		floor_snap_length = _snap_len_before_player
		_snap_len_before_player = -1.0
		if model_root:
			model_root.position.y = _model_y_before_player
	use_auto_input = false
	auto_throttle = 0.0
	auto_steer = 0.0
	auto_brake = false
	touch_throttle = 0.0
	touch_steer = 0.0
	touch_brake = false
	current_speed = 0.0
	velocity = Vector3.ZERO
	_update_cabin_dome()
	if _radio_player:
		_radio_player.stop()

func get_speed_kmh() -> float:
	return absf(current_speed) * 3.6

func set_visual_scene(packed: PackedScene, model_scale: float = 1.0, yaw_offset_deg: float = 180.0) -> void:
	super.set_visual_scene(packed, model_scale, yaw_offset_deg)
	# Legacy visual path: rig over the whole model_root (holder contract
	# may not hold for Kenney scenes; detection just finds fewer wheels).
	_attach_wheel_rig(model_root, is_motorcycle)
	_setup_brake_lights()
	# Item 7: legacy visual path (V2/V3 managers) gets a driver too.
	_attach_driver_car(FleetRegistry.get_car_spec(vehicle_category))

func _setup_brake_lights() -> void:
	if _brake_lights and is_instance_valid(_brake_lights):
		_brake_lights.queue_free()
	if model_root == null:
		return
	if _shared_brake_mat == null:
		_shared_brake_mat = StandardMaterial3D.new()
		_shared_brake_mat.albedo_color = Color(1.0, 0.15, 0.10)
		_shared_brake_mat.emission_enabled = true
		_shared_brake_mat.emission = Color(1.0, 0.10, 0.06)
		_shared_brake_mat.emission_energy_multiplier = 3.0
	_brake_lights = Node3D.new()
	_brake_lights.name = "BrakeLights"
	var bm := BoxMesh.new()
	if is_motorcycle:
		bm.size = Vector3(0.14, 0.08, 0.05)
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		mi.material_override = _shared_brake_mat
		mi.position = Vector3(0.0, 0.72, 0.95)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_brake_lights.add_child(mi)
	else:
		bm.size = Vector3(0.24, 0.11, 0.06)
		for sx in [-0.62, 0.62]:
			var mi := MeshInstance3D.new()
			mi.mesh = bm
			mi.material_override = _shared_brake_mat
			mi.position = Vector3(sx, 0.62, 1.98)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_brake_lights.add_child(mi)
	_brake_lights.visible = false
	add_child(_brake_lights)

func _attach_wheel_rig(holder: Node3D, is_bike: bool) -> void:
	_wheel_nodes.clear()
	_wheel_rig = null
	if holder == null:
		return
	_wheel_rig = WheelRigScript.attach(holder, is_bike)
	if _wheel_rig != null and not _wheel_rig.wheels.is_empty():
		wheel_radius = _wheel_rig.radius_avg
		for w in _wheel_rig.wheels:
			_wheel_nodes.append(w["spin"])
	_wheel_prev_yaw = rotation.y
	_wheel_yaw_rate = 0.0

## VRAM round 3: remember the category without building the model.
func defer_category(cat: String, is_bike: bool) -> void:
	_pending_category = cat
	_pending_is_bike = is_bike
	vehicle_category = cat
	is_motorcycle = is_bike

func clear_pending_category() -> void:
	_pending_category = ""

func _build_pending_category() -> void:
	if _pending_category == "":
		return
	var cat := _pending_category
	var is_bike := _pending_is_bike
	_pending_category = ""
	var rng := RandomNumberGenerator.new()
	rng.seed = 202611274 + vehicle_id * 7919
	if is_bike:
		apply_bike_category(cat, rng)
	else:
		apply_fleet_category(cat, rng)

func set_active_in_pool(active: bool) -> void:
	# Round 6: never despawn a protected vehicle (see
	# is_protected_from_pool) — this call is the vanish actuator
	# (visible=false + physics off + position (0,-60,0)).
	if not active and is_protected_from_pool():
		return
	if active:
		_build_pending_category()
		# Item 7: (re)entering live traffic means an NPC is at the
		# wheel again (first activation, density scale-up, or a car
		# whose driver was ejected in an aborted hijack). Protected
		# vehicles (player/parked/reserved) keep their empty seat;
		# promote_static_car_to_driveable re-clears this right after.
		if not is_protected_from_pool():
			has_npc_driver = true
	is_active = active
	visible = active
	set_physics_process(active)
	_refresh_driver_visibility()
	if not active:
		_release_real_driver()
		current_speed = 0.0
		velocity = Vector3.ZERO
		position = Vector3(0.0, -60.0, 0.0)

## Overrides V3 AI slice with proportional headway, yellow-light decision, and roundabout safety.
func evaluate_ai_slice(grid: CityGridData, signals: TrafficLightController, peds: Array, all_vehicles: Array, bike_pos: Vector3) -> void:
	if not is_active or is_player_controlled or is_parked_empty or is_hijack_reserved or waypoints.is_empty() or grid == null:
		_cached_must_yield = false
		_desired_speed_limit = -1.0
		return

	if global_position.distance_squared_to(bike_pos) > 25600.0:
		_cached_must_yield = false
		_desired_speed_limit = -1.0
		return

	var must_stop := false
	var speed_cap := cruise_speed
	# P8-B2: highway/bridge cruise (open road, no junctions).
	if has_meta("exp_route"):
		speed_cap = clampf(cruise_speed * 1.55, 18.0, 24.0)
	var cell := grid.get_cell(current_cell.x, current_cell.y)
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() > 0.001:
		fwd = fwd.normalized()

	if current_cell != _last_sig_cell:
		_last_sig_cell = current_cell
		_yellow_decided_clear = false

	# 1. Traffic light behavior (Red stop, Green go, Yellow stopping-distance decision)
	if cell != null and (cell.feature == CityGridData.RoadFeature.CROSSROAD or cell.feature == CityGridData.RoadFeature.T_JUNCTION):
		var center := grid.cell_to_world_center(cell.gx, cell.gz)
		var dcx := global_position.x - center.x
		var dcz := global_position.z - center.z
		var dist_center2 := dcx * dcx + dcz * dcz
		var to_center := Vector3(-dcx, 0.0, -dcz)
		var sig := signals.get_signal_for_cell(cell, entry_dir_to_inward_dir(entry_dir))

		if dist_center2 > TrafficLightController.INTERSECTION_HALF * TrafficLightController.INTERSECTION_HALF and dist_center2 < 576.0 and to_center.dot(fwd) > 0.0:
			var dist_center := sqrt(dist_center2)
			var dist_to_stop := dist_center - TrafficLightController.STOP_LINE_OFFSET
			if sig == TrafficLightController.SignalState.RED:
				must_stop = true
				if not _was_stopped_red:
					red_stop_count += 1
				_was_stopped_red = true
			elif sig == TrafficLightController.SignalState.YELLOW:
				if not _yellow_decided_clear and signals is TrafficLightControllerV4:
					if signals.should_stop_on_yellow(current_speed, brake_rate, maxf(dist_to_stop, 0.0)):
						must_stop = true
					else:
						_yellow_decided_clear = true
				elif not _yellow_decided_clear:
					must_stop = true
			else:
				_yellow_decided_clear = false
				if _was_stopped_red:
					_was_stopped_red = false
					green_go_count += 1
		elif _was_stopped_red and sig == TrafficLightController.SignalState.GREEN:
			_was_stopped_red = false
			green_go_count += 1

	# 2. Roundabout entry, circulation & exit (separated from car-following)
	var in_rb_ring := false
	if cell != null and cell.feature == CityGridData.RoadFeature.ROUNDABOUT:
		var center := grid.cell_to_world_center(cell.gx, cell.gz)
		var rcx := global_position.x - center.x
		var rcz := global_position.z - center.z
		var d_center2 := rcx * rcx + rcz * rcz
		var to_center := Vector3(-rcx, 0.0, -rcz)
		var approaching := to_center.dot(fwd) > 0.0
		if d_center2 < 368.64: # 19.2 m
			in_rb_ring = true
			speed_cap = minf(speed_cap, cruise_speed * 0.65)
			if not _was_in_roundabout:
				roundabout_entries += 1
				_was_in_roundabout = true
				_rb_wait_timer = 0.0
		elif _was_in_roundabout and d_center2 > 462.25: # 21.5 m
			_was_in_roundabout = false
			roundabout_exits += 1
			_rb_wait_timer = 0.0
			_rb_creep_timer = 0.0
		elif not _was_in_roundabout and approaching and d_center2 < 812.25: # 28.5 m
			# Approaching roundabout: yield ONLY to cars actually circulating inside the ring (< 19.2m)
			for other in all_vehicles:
				if other == self or not is_instance_valid(other) or not other.is_active:
					continue
				var ocx: float = other.global_position.x - center.x
				var ocz: float = other.global_position.z - center.z
				var o_center_d2: float = ocx * ocx + ocz * ocz
				if o_center_d2 < 368.64 and other.global_position.distance_squared_to(global_position) < 169.0:
					must_stop = true
					break
	elif _was_in_roundabout:
		_was_in_roundabout = false
		roundabout_exits += 1
		_rb_wait_timer = 0.0
		_rb_creep_timer = 0.0

	# 2b. Player avoidance check (Hero / Bike / Active Vehicle)
	# Slice E: predictive like the ped yield — ease off and swerve
	# within the lane from 26 m, hard-stop inside 12 m (was a late
	# 12 m stop only, so cars arrived at cruise then slammed).
	_want_honk = false
	_avoid_target = 0.0
	var to_player := Vector3(bike_pos.x - global_position.x, 0.0, bike_pos.z - global_position.z)
	var p_d2 := to_player.length_squared()
	if p_d2 < 676.0 and p_d2 > 0.01: # 26.0m
		var p_d := sqrt(p_d2)
		var p_lat := fwd.cross(to_player).y
		if fwd.dot(to_player / p_d) > 0.55 and absf(p_lat) < 3.4:
			if p_d < 12.0 and absf(p_lat) < 2.6:
				must_stop = true
			elif absf(p_lat) < 2.8:
				speed_cap = minf(speed_cap, cruise_speed * clampf((p_d - 10.0) / 16.0, 0.25, 1.0))
				_avoid_target = -signf(p_lat) * 1.0
	# FIX WS-E carjack window: hero at the driver door of a stopped/
	# slow car holds it stopped (driver frozen) instead of it driving
	# off the instant he steps out of the lane to reach the door.
	if has_npc_driver and current_speed < 3.5:
		var door_w := get_driver_door_world_pos()
		var dd := Vector2(door_w.x - bike_pos.x, door_w.z - bike_pos.z).length_squared()
		if dd < 12.25: # 3.5 m of the door
			must_stop = true

	# 3. Pedestrian right-of-way (wider cone for turning corners + crossing protection)
	var ped_blocked := false
	var yielding_now := false
	for ped in peds:
		if not is_instance_valid(ped) or not ped.is_active:
			continue
		var to_ped: Vector3 = ped.global_position - global_position
		if absf(to_ped.x) > 27.0 or absf(to_ped.z) > 27.0:
			_was_colliding_ped = false
			continue
		to_ped.y = 0.0
		var d_sq := to_ped.length_squared()
		if d_sq < 729.0: # 27.0m (Phase 5 predictive yield)
			var d := sqrt(d_sq)
			var forward_dot := fwd.dot(to_ped / maxf(d, 0.001))
			var lateral := absf(fwd.cross(to_ped).y)
			var cone := 0.25 if d < 7.5 else 0.48
			if forward_dot > cone:
				var stop_lat := 3.2 if ped._is_crossing else 2.1
				if d < 15.0 and (lateral < stop_lat or (ped._is_crossing and d < 12.5)):
					must_stop = true
					ped_blocked = true
					yielding_now = true
					pedestrian_yield_count += 1
					# Held up by someone in the road: ask for a honk
					# (manager rate-limits; never at a crossing ped who
					# has right of way and is already moving across).
					if not ped._is_crossing and current_speed < 1.2:
						_want_honk = true
					break
				elif d < 9.5 and lateral < 3.2:
					speed_cap = minf(speed_cap, cruise_speed * 0.45)
					# Swerve within the lane away from a near-miss ped.
					var side_sign := signf(fwd.cross(to_ped).y)
					_avoid_target = -side_sign * 1.1
			# Phase 5 WS-B predictive yield: a ped waiting at the curb
			# (behavior 8) or already crossing further ahead gets an
			# early, smooth slow-down instead of a late hard brake.
			if not ped_blocked and d >= 12.5 and d < 27.0 and forward_dot > 0.55:
				var waiting: bool = ped.behavior == 8
				if (ped._is_crossing or waiting) and lateral < 4.2:
					var ratio2 := clampf((d - 11.0) / 16.0, 0.18, 1.0)
					speed_cap = minf(speed_cap, cruise_speed * ratio2)
					yielding_now = true
		if d_sq < 3.24:
			if not _was_colliding_ped:
				ped_collision_count += 1
				var c_feat: int = cell.feature if cell != null else -1
				ped_collision_logs.append("t=%.1fs car=%d spd=%.1f spawn_age=%.2f cell=%s feat=%d ped=%d ped_state=%d crossing=%s dist=%.2f" % [
					Time.get_ticks_msec() / 1000.0, vehicle_id, current_speed, _spawn_age, str(current_cell), c_feat, ped.ped_id, ped.state, str(ped._is_crossing), sqrt(d_sq)
				])
			_was_colliding_ped = true
		else:
			_was_colliding_ped = false

	# 4. Proportional headway following & collision avoidance
	# Inside roundabout ring: use narrow forward cone (0.76) & shorter range (7.0m) so entry-arm cars don't block ring traffic
	var spacing_limit := 7.0 if in_rb_ring else 15.0
	var hard_stop_dist := 4.2 if in_rb_ring else 5.2
	var follow_cone := 0.76 if in_rb_ring else 0.62
	for other in all_vehicles:
		if other == self or not is_instance_valid(other) or not other.is_active:
			continue
		var to_other: Vector3 = other.global_position - global_position
		if absf(to_other.x) > spacing_limit or absf(to_other.z) > spacing_limit:
			continue
		to_other.y = 0.0
		var d_sq := to_other.length_squared()
		if d_sq < spacing_limit * spacing_limit:
			var d := sqrt(d_sq)
			var f_dot := fwd.dot(to_other / maxf(d, 0.001))
			if f_dot > follow_cone:
				if d <= hard_stop_dist:
					must_stop = true
				else:
					var ratio := clampf((d - hard_stop_dist) / (spacing_limit - hard_stop_dist), 0.0, 1.0)
					speed_cap = minf(speed_cap, cruise_speed * ratio)
			if d < 3.2:
				if not _was_colliding_car:
					car_collision_count += 1
				_was_colliding_car = true
		else:
			_was_colliding_car = false

	# Safe anti-deadlock priority creep if stuck inside ring > 4.0s and immediate 4.2m front is clear (NEVER override pedestrian safety!)
	if in_rb_ring and _rb_creep_timer > 0.0 and not ped_blocked:
		must_stop = false
		speed_cap = minf(speed_cap, 4.8)
		for other in all_vehicles:
			if other != self and is_instance_valid(other) and other.is_active:
				var to_o: Vector3 = other.global_position - global_position
				to_o.y = 0.0
				if to_o.length_squared() < 17.64 and fwd.dot(to_o.normalized()) > 0.75: # 4.2m safety guard
					must_stop = true
					break

	if yielding_now and not _was_yielding:
		yield_events += 1
	_was_yielding = yielding_now
	# Player standing in the lane ahead also earns a honk request.
	if must_stop and current_speed < 1.2 and p_d2 < 100.0:
		_want_honk = true
	_cached_must_yield = must_stop
	_desired_speed_limit = speed_cap

func assign_route(p_cell: Vector2i, p_entry_dir: int, p_travel_dir: int, p_waypoints: Array[Vector3]) -> void:
	# Round 6: route assignment teleports the body to waypoints[0]
	# (V3 assign_route) — never on a protected vehicle.
	if is_protected_from_pool():
		return
	# Polish2 item5: contiguous route advance (next cell's start is
	# ~4 m ahead of the previous cell's end waypoint) must NOT
	# teleport: the V3 snap popped the car 4 m forward, snapped its
	# yaw to the next leg and popped its height at every cell
	# boundary — through bridge rails/embankment edges and tunnel
	# portals included. Keep position/heading and drive the gap.
	# True spawns/recycles (start far away) still teleport.
	if is_active and p_waypoints.size() > 1 and current_speed > 0.05 \
			and global_position.distance_squared_to(p_waypoints[0]) < 49.0:
		current_cell = p_cell
		entry_dir = p_entry_dir
		travel_dir = p_travel_dir
		waypoints = p_waypoints
		wp_index = 1
	else:
		super.assign_route(p_cell, p_entry_dir, p_travel_dir, p_waypoints)
	# Item 7: a routed traffic vehicle always has its driver back
	# (recycle / return-to-traffic after any empty-seat episode).
	has_npc_driver = true
	_refresh_driver_visibility()
	_spawn_age = 0.0
	if waypoints.is_empty():
		wp_index = 0
		current_speed = 0.0
		velocity = Vector3.ZERO
	elif wp_index >= waypoints.size():
		wp_index = waypoints.size() - 1

func clear_route() -> void:
	waypoints.clear()
	wp_index = 0
	current_speed = 0.0
	velocity = Vector3.ZERO
	_cached_must_yield = false
	_desired_speed_limit = -1.0

func _physics_process(delta: float) -> void:
	if not is_active:
		return
	_update_real_driver_lod()
	_update_driver_head(delta)
	if is_player_controlled:
		_physics_process_player(delta)
		return
	if is_parked_empty or is_hijack_reserved:
		# Parked after driving — or reserved by an in-progress hijack:
		# hold still. (Before round 6 a car being hijacked kept driving
		# its AI route through the whole enter sequence.)
		current_speed = move_toward(current_speed, 0.0, player_brake * delta)
		velocity = Vector3.ZERO
		if _brake_lights and is_instance_valid(_brake_lights):
			_brake_lights.visible = false
		return
	if waypoints.is_empty():
		return
	_spawn_age += delta
	if current_speed < 0.15:
		_cur_zero_speed_streak += delta
		max_zero_speed_streak = maxf(max_zero_speed_streak, _cur_zero_speed_streak)
		if _was_in_roundabout:
			_rb_wait_timer += delta
			if _rb_wait_timer > 4.0 and _rb_creep_timer <= 0.0:
				_rb_creep_timer = 1.6
				_rb_wait_timer = 0.0
	else:
		_cur_zero_speed_streak = 0.0
		if _was_in_roundabout:
			_rb_wait_timer = 0.0
	if _rb_creep_timer > 0.0:
		_rb_creep_timer -= delta

	# Shorten front_ray inside roundabout ring so tangential rays don't hit cars waiting on entry arms
	if front_ray:
		var want_ray_z := -5.5 if _was_in_roundabout else -13.0
		if front_ray.target_position.z != want_ray_z:
			front_ray.target_position.z = want_ray_z

	var blocked := _cached_must_yield
	# Perf WS-B: this guard rescanned the whole ped pool for every
	# vehicle every physics tick. It now walks the manager's
	# active-only cache, and far vehicles (>120 m, invisible
	# detail) run it on alternate ticks — at cruise speed that is
	# ~0.2 m of travel, still well inside the 6 m guard radius.
	if not blocked and current_speed > 0.8 and is_instance_valid(_manager) \
			and (_dist2_to_player <= 14400.0 \
					or (Engine.get_physics_frames() + vehicle_id) % 2 == 0):
		var fwd_chk := -global_transform.basis.z
		fwd_chk.y = 0.0
		if fwd_chk.length_squared() > 0.001:
			fwd_chk = fwd_chk.normalized()
			for ped in _manager._refresh_active_peds():
				if is_instance_valid(ped) and ped.is_active:
					var tp: Vector3 = ped.global_position - global_position
					tp.y = 0.0
					var d2 := tp.length_squared()
					if d2 < 36.0 and fwd_chk.dot(tp.normalized()) > 0.25: # < 6m immediate emergency guard
						blocked = true
						break
	if _wall_block_timer > 0.0:
		_wall_block_timer -= delta
		blocked = true
	if not blocked and front_ray and front_ray.is_colliding():
		var col := front_ray.get_collider()
		if col is CharacterBody3D:
			blocked = true
		elif col is StaticBody3D and not _is_ground_collider(col):
			# Polish2 item5: stop for a real barrier/structure ahead
			# (sea wall, embankment side, tunnel wall, parked fleet)
			# instead of grinding through it. Short range only, so
			# junction furniture across the road never blocks flow;
			# ground/deck/pad colliders are excluded (ramps!).
			if front_ray.get_collision_point().distance_squared_to(global_position) < 20.25:
				blocked = true

	var target_speed := 0.0 if blocked else (_desired_speed_limit if _desired_speed_limit >= 0.0 else cruise_speed)
	if not blocked and is_instance_valid(_manager) and "_grid" in _manager and _manager._grid != null:
		var c: CityGridData.CellData = _manager._grid.get_cell(current_cell.x, current_cell.y)
		if c != null and (c.feature == CityGridData.RoadFeature.CROSSROAD or c.feature == CityGridData.RoadFeature.T_JUNCTION):
			target_speed = minf(target_speed, cruise_speed * 0.72)

	if blocked:
		current_speed = move_toward(current_speed, 0.0, brake_rate * delta)
	else:
		var rate := brake_rate * 0.65 if current_speed > target_speed else accel_rate
		current_speed = move_toward(current_speed, target_speed, rate * delta)

	if wp_index < 0 or wp_index >= waypoints.size():
		if is_instance_valid(_manager) and _manager.has_method("advance_vehicle_route"):
			_manager.advance_vehicle_route(self)
		if wp_index < 0 or wp_index >= waypoints.size():
			clear_route()
		return

	var tgt := waypoints[wp_index]
	var to_tgt := Vector3(tgt.x - global_position.x, 0.0, tgt.z - global_position.z)
	var dist := to_tgt.length()

	if dist < 2.2:
		wp_index += 1
		if wp_index >= waypoints.size():
			if _manager and _manager.has_method("advance_vehicle_route"):
				_manager.advance_vehicle_route(self)
			return
		tgt = waypoints[wp_index]
		to_tgt = Vector3(tgt.x - global_position.x, 0.0, tgt.z - global_position.z)
		dist = to_tgt.length()

	_avoid_offset = move_toward(_avoid_offset, _avoid_target, 1.6 * delta)
	if dist > 0.05 and current_speed > 0.05:
		var desired_dir := to_tgt / dist
		if absf(_avoid_offset) > 0.03 and dist > 6.0:
			var perp := Vector3(-desired_dir.z, 0.0, desired_dir.x)
			desired_dir = (desired_dir + perp * (_avoid_offset / maxf(dist, 6.0))).normalized()
		var target_yaw := atan2(-desired_dir.x, -desired_dir.z)
		var yaw_diff := wrapf(target_yaw - rotation.y, -PI, PI)
		rotation.y = lerp_angle(rotation.y, target_yaw, clampf(8.5 * delta, 0.0, 1.0))
		if model_root:
			# Natural motorcycle lean vs subtle car body roll into turns
			var max_roll := 0.42 if is_motorcycle else 0.05 # Phase 3 WS-B: 24deg bike lean (was 15)
			var roll_gain := 0.58 if is_motorcycle else 0.12
			var target_roll := clampf(-yaw_diff * roll_gain * clampf(current_speed / 10.0, 0.0, 1.0), -max_roll, max_roll)
			model_root.rotation.z = lerpf(model_root.rotation.z, target_roll, clampf(7.5 * delta, 0.0, 1.0))

	# Suspension pitch on braking/acceleration + brake light activation
	var accel_dt := (current_speed - _prev_speed) / maxf(delta, 0.001)
	_prev_speed = current_speed
	var is_braking := blocked or accel_dt < -1.5 or current_speed < 0.25
	if is_braking != _brake_lit:
		_brake_lit = is_braking
		if _brake_lights and is_instance_valid(_brake_lights):
			_brake_lights.visible = is_braking
	if model_root and _dist2_to_player <= 12100.0: # 110 m: pitch invisible beyond
		var target_pitch := clampf(-accel_dt * 0.0035, -0.04, 0.03)
		model_root.rotation.x = lerpf(model_root.rotation.x, target_pitch, clampf(8.0 * delta, 0.0, 1.0))

	var fwd := -global_transform.basis.z
	velocity.x = fwd.x * current_speed
	velocity.z = fwd.z * current_speed

	var target_y := tgt.y
	if floor_ray and floor_ray.is_colliding():
		var hit_y := floor_ray.get_collision_point().y
		if absf(hit_y - tgt.y) < 3.5:
			target_y = hit_y
	velocity.y = (target_y - global_position.y) * 10.0

	move_and_slide()
	# Polish2 item5: head-on barrier contact kills speed and holds
	# the car briefly instead of letting the kinematic body grind /
	# slide through the barrier while current_speed stays at cruise
	# (the AI branch previously had no wall response at all).
	if is_on_wall() and current_speed > 0.5:
		var fwd_h := -global_transform.basis.z
		fwd_h.y = 0.0
		if fwd_h.length_squared() > 0.001:
			fwd_h = fwd_h.normalized()
			for i in range(get_slide_collision_count()):
				var sc := get_slide_collision(i)
				var col := sc.get_collider()
				if col is StaticBody3D:
					var n := sc.get_normal()
					n.y = 0.0
					if n.length_squared() > 0.001 and fwd_h.dot(n.normalized()) < -0.4:
						current_speed *= 0.35
						_wall_block_timer = 0.35
						break
	# Perf WS-B: wheel spin/steer rig is invisible past ~110 m.
	if _dist2_to_player <= 12100.0:
		_spin_wheels(delta)

## Ground/deck/pad colliders the AI legitimately drives on or brushes;
## never treated as barriers (polish2 item5).
const _GROUND_COLLIDERS: Array[StringName] = [&"RoadFloorCol",
		&"DistrictGroundCollider", &"SidewalkPadCol", &"RoundaboutIslandCol"]
func _is_ground_collider(col: Object) -> bool:
	var nm: StringName = (col as Node).name if col is Node else &""
	# Deck/embankment bodies are NOT excluded: a horizontal front
	# ray can only meet their side faces (the ramp surface rises
	# 0.055/m, below ray height over its whole 13 m length), and
	# meeting a deck/embankment side head-on must stop the car.
	return nm in _GROUND_COLLIDERS

## Visual only. steer_target < -10 means "derive from AI yaw rate".
func _spin_wheels(delta: float, steer_target: float = -99.0) -> void:
	if _wheel_rig == null or _wheel_rig.wheels.is_empty():
		return
	if steer_target < -10.0:
		var raw_rate := angle_difference(_wheel_prev_yaw, rotation.y) / maxf(delta, 0.001)
		_wheel_yaw_rate = lerpf(_wheel_yaw_rate, clampf(raw_rate, -2.5, 2.5), clampf(8.0 * delta, 0.0, 1.0))
		steer_target = _wheel_rig.steer_from_yaw_rate(_wheel_yaw_rate, current_speed)
	_wheel_prev_yaw = rotation.y
	_wheel_rig.update(delta, current_speed, steer_target)
	wheel_spin_accum = -_wheel_rig.spin_angle # legacy sign: + forward

func _physics_process_player(delta: float) -> void:
	# ==================================================================
	# Round 8: MOVEMENT CORE — structurally identical to
	# BikeControllerV2._physics_process, per Ashraf's instruction
	# ("the same code as the bike — apply it to the cars"). Same order:
	# input -> speed -> steer -> velocity -> gravity/snap ->
	# move_and_slide -> wall. The bike's formulas are used verbatim;
	# the car's per-category values (player_max_speed / player_accel /
	# player_brake / player_turn_rate) occupy the same slots the bike's
	# exports occupy. Car-only systems (engine gate; and after the
	# core: key toggles, horn/blinker timers, brake-light visual,
	# wheel spin, cockpit animation) are layered around the core
	# exactly as the bike layers its taillight/lean/FOV extras after
	# its own core — they never alter the core's math.
	# ==================================================================
	var throttle := 0.0
	var steer := 0.0
	var braking := false
	var handbrake := false
	if use_auto_input:
		throttle = auto_throttle
		steer = auto_steer
		braking = auto_brake
		handbrake = auto_handbrake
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
		handbrake = touch_handbrake or Input.is_key_pressed(KEY_CTRL)
		if absf(touch_throttle) > 0.01:
			throttle = clampf(throttle + touch_throttle, -1.0, 1.0)
		if absf(touch_steer) > 0.01:
			steer = clampf(steer + touch_steer, -1.0, 1.0)

	# P10 integration: rain grip for the PLAYER car, mirroring the
	# bike (Phase 2A): braking -38% / steering -22% in full rain,
	# top speed untouched. AI cars are capped by TrafficManagerV4.
	_grip_tick += 1
	if _grip_tick % 30 == 1:
		if _atm == null or not is_instance_valid(_atm):
			_atm = get_tree().get_first_node_in_group("atmosphere")
		_grip = clampf(float(_atm.get("grip_factor")), 0.55, 1.0) \
			if _atm != null and "grip_factor" in _atm else 1.0
	# Car extra (input gate, pre-core): engine off = no throttle.
	if not engine_on:
		throttle = 0.0

	# Longitudinal acceleration / braking / reverse. Phase 3 WS-A
	# (cars): per-class curves instead of linear ramps — strong launch
	# tapering to top speed (cap unchanged: sedan ~123, sports ~161
	# km/h), brake bite strongest at speed. Damage level 3 costs
	# power/top speed; a puncture pulls the steering (below).
	var spd_ratio := clampf(absf(current_speed) / maxf(player_max_speed, 1.0), 0.0, 1.0)
	var dmg_power := 0.72 if (damage_level >= 3 and not is_motorcycle) else 1.0
	var top_speed := player_max_speed * (0.85 if (damage_level >= 3 and not is_motorcycle) else 1.0)
	var accel_curve := player_accel * dmg_power * (1.0 - 0.52 * spd_ratio * spd_ratio)
	var brake_curve := player_brake * (1.14 - 0.28 * spd_ratio)
	# Slice B: the touch BRAKE disc is brake+reverse (it sets
	# touch_brake AND touch_throttle=-1). The old order let the
	# braking branch win forever, so touch players could NEVER
	# reverse. Brake while rolling forward (or with no reverse
	# input, e.g. keyboard Space); once stopped with reverse
	# held, fall through to the throttle<0 reverse branch.
	if braking and (current_speed > 0.5 or throttle > -0.1):
		current_speed = move_toward(current_speed, 0.0, brake_curve * lerpf(0.62, 1.0, _grip) * delta)
	elif throttle > 0.0:
		if current_speed < 0.0:
			current_speed = move_toward(current_speed, 0.0, brake_curve * lerpf(0.62, 1.0, _grip) * delta)
		else:
			current_speed = move_toward(current_speed, top_speed, accel_curve * maxf(throttle, 0.35) * delta)
	elif throttle < 0.0:
		if current_speed > 0.5:
			current_speed = move_toward(current_speed, 0.0, brake_curve * delta)
		else:
			current_speed = move_toward(current_speed, -player_reverse_speed, player_accel * 0.7 * delta)
	else:
		current_speed = move_toward(current_speed, 0.0, player_coast_decel * delta)
	# Handbrake / drift (cars): rear grip breaks, yaw authority rises,
	# speed scrubs. drift_amount is the slide state the velocity
	# composition and tyre smoke read.
	if not is_motorcycle:
		var want_drift := 1.0 if (handbrake and absf(current_speed) > 6.0 and absf(steer) > 0.22) else 0.0
		drift_amount = move_toward(drift_amount, want_drift, delta * (2.6 if want_drift > drift_amount else 1.8))
		if handbrake and absf(current_speed) > 1.0:
			current_speed = move_toward(current_speed, 0.0, (5.0 + 4.0 * drift_amount) * delta)
	else:
		drift_amount = 0.0

	# Speed-dependent steering (bike formula: / 4.0 ramp).
	# Phase 3 WS-A: smoothed steer input (fast attack for touch,
	# gentler return), drift yaw boost, puncture pull.
	var steer_rate := 11.0 if absf(steer) > absf(_steer_smooth) else 7.0
	_steer_smooth = lerpf(_steer_smooth, steer, clampf(steer_rate * delta, 0.0, 1.0))
	var speed_abs := absf(current_speed)
	var steer_factor := clampf(speed_abs / 4.0, 0.0, 1.0)
	var dir_sign := 1.0 if current_speed >= 0.0 else -1.0
	if speed_abs > 0.2:
		# P10 WS2: steering authority eases with speed so holding GAS
		# through a street does not twitch the car into the kerb.
		var speed_turn := clampf(1.12 - speed_abs / maxf(player_max_speed, 1.0) * 0.75, 0.32, 1.0) # Slice B calmer at speed
		var eff_steer := _steer_smooth * (1.0 + 0.55 * drift_amount)
		if _punctured and not is_motorcycle:
			eff_steer += 0.07 # flat front tyre pulls right
		rotation.y += eff_steer * player_turn_rate * steer_factor * speed_turn * lerpf(0.78, 1.0, _grip) * dir_sign * delta

	# Horizontal velocity along the car's forward (-Z), composed
	# AFTER the steering rotation — same order as the bike. While
	# drifting the velocity vector lags the heading (real slide).
	var forward_dir := -global_transform.basis.z
	var grip_vel := Vector3(forward_dir.x, 0.0, forward_dir.z) * current_speed
	if drift_amount > 0.02 and not is_motorcycle:
		if _drift_vel.length() < 0.1:
			_drift_vel = grip_vel
		_drift_vel = _drift_vel.lerp(grip_vel, clampf(delta * lerpf(6.0, 1.6, drift_amount), 0.0, 1.0))
		velocity.x = _drift_vel.x
		velocity.z = _drift_vel.z
	else:
		_drift_vel = grip_vel
		velocity.x = grip_vel.x
		velocity.z = grip_vel.z
	# Suspension body roll/pitch (cars): roll out of the turn, pitch
	# under braking/acceleration; sports/supercar stiffer.
	if model_root and not is_motorcycle:
		var stiff := 0.45 if vehicle_category in ["sports", "supercar", "luxury"] else (1.25 if vehicle_category in ["suv", "pickup", "offroad", "bus", "truck"] else 0.85)
		var accel_dt := (current_speed - _prev_player_speed) / maxf(delta, 0.001)
		var roll_t := clampf(_steer_smooth * clampf(speed_abs / 14.0, 0.0, 1.0) * 0.055 * stiff, -0.075, 0.075)
		var pitch_t := clampf(-accel_dt * 0.0042 * stiff, -0.045, 0.035)
		_body_roll = lerpf(_body_roll, roll_t, clampf(6.5 * delta, 0.0, 1.0))
		_body_pitch = lerpf(_body_pitch, pitch_t, clampf(6.5 * delta, 0.0, 1.0))
		model_root.rotation.z = _body_roll
		model_root.rotation.x = _body_pitch
	_prev_player_speed = current_speed
	_update_tyre_smoke()

	# Gravity / floor — the bike's ground model (round 5): gravity
	# while airborne, a small constant -0.1 while on the floor, with
	# floor_snap_length = 0.35 set in enter_player_control(). This
	# replaced the floor-ray spring (velocity.y = (hit_y - y) * 12.0):
	# the spring never produced floor contact (round 4: is_on_floor =
	# 0.000 over a full drive, body hovering at y = 0), so every floor
	# query saw the driven car as permanently airborne. The ray is not
	# used in the player branch at all — move_and_slide + snap handles
	# slopes up to floor_max_angle (45°) exactly as it does for the
	# bike in the same world. The AI branch keeps its own ray
	# following for waypoint heights (ramps/bridges) and is untouched.
	# Round 8 unified the gravity constant to the bike's 24.0
	# (player_gravity); it was a hard-coded 20.0 here before.
	if not is_on_floor():
		velocity.y -= player_gravity * delta
	else:
		velocity.y = -0.1
		_last_grounded_y = global_position.y

	move_and_slide()

	# Round 5: fall-through safety ONLY (void / missing floor). The old
	# post-move clamp (y < 0 -> y = 0) would fight the grounded rest
	# pose, whose origin now sits at ~-0.05 on flat ground.
	if global_position.y < -5.0:
		global_position.y = _last_grounded_y
		velocity.y = 0.0
		reset_physics_interpolation() # teleport guard, as above

	# P10 WS2 impact damping. The old rule multiplied speed by 0.35
	# on EVERY physics tick spent touching a wall, so scraping a
	# kerb/planter/parked car at speed collapsed the speedometer to
	# walking pace and it never climbed again while contact lasted
	# (Ashraf: "car speed doesn't increase"). Now only a genuine
	# into-the-wall impact damps speed, once, proportional to the
	# into-wall component; a scrape (normal across the direction of
	# travel) slides along and keeps its speed.
	_impact_damp_cd = maxf(0.0, _impact_damp_cd - delta)
	if is_on_wall() and absf(current_speed) > 4.0 and _impact_damp_cd <= 0.0:
		var move_dir := forward_dir * (1.0 if current_speed >= 0.0 else -1.0)
		var into := 0.0
		for i in get_slide_collision_count():
			var n := get_slide_collision(i).get_normal()
			n.y = 0.0
			if n.length() > 0.1:
				into = maxf(into, -move_dir.dot(n.normalized()))
		if into > 0.45:
			last_wall_impact_speed = absf(current_speed)
			impact_count += 1
			# Phase 3 WS-A: progressive visual damage from real impacts.
			if not is_motorcycle:
				_apply_impact_damage(last_wall_impact_speed * into, move_dir)
				# Slice B: a crash must READ at the contact point --
				# sparks + smoke puff + recorded metal/crash sound.
				# Before, a wall crash was silent with no FX until
				# cumulative damage reached the smoke level.
				var hit_local := Vector3(0.0, 0.55, -1.9)
				if get_slide_collision_count() > 0:
					hit_local = global_transform.affine_inverse() \
						* get_slide_collision(0).get_position()
				load("res://Scripts/CityV2/CarDamageKit.gd") \
					.spawn_impact_fx(self, hit_local,
						clampf(last_wall_impact_speed / 14.0, 0.35, 1.2))
				var director := get_tree().get_first_node_in_group(
					"gameplay_director") if is_inside_tree() else null
				if director and director.has_method("audio_call"):
					var kind := "crash" if last_wall_impact_speed >= 11.0 else "metal"
					director.call("audio_call", ["play_impact"],
						{3: [kind, global_position,
							clampf(last_wall_impact_speed / 14.0, 0.3, 1.0)],
						2: [kind, global_position], 1: [kind], 0: []})
			current_speed *= clampf(1.0 - 0.65 * into, 0.30, 0.72)
			_impact_damp_cd = 0.5

	# ---- non-movement extras, layered after the core (as the bike
	# layers its taillight / lean / FOV extras after move_and_slide).
	# Key toggles therefore take effect from the next tick — the same
	# relationship the bike's KEY_L headlight (via _unhandled_input)
	# has to its physics step.
	if _brake_lights and is_instance_valid(_brake_lights):
		_brake_lights.visible = braking or (throttle < -0.1 and current_speed > 0.5)

	if not use_auto_input:
		if _just_pressed(KEY_K): toggle_engine()
		if _just_pressed(KEY_L): cycle_headlights()
		if _just_pressed(KEY_Z): toggle_blinker(-1)
		if _just_pressed(KEY_X): toggle_blinker(1)
		if _just_pressed(KEY_H): sound_horn()
		if _just_pressed(KEY_R): cycle_radio()

	if horn_active_timer > 0.0:
		horn_active_timer = maxf(0.0, horn_active_timer - delta)
	if blinker_mode != 0:
		_blinker_timer += delta
		if _blinker_timer >= 0.40:
			_blinker_timer = 0.0
			_blinker_lit = not _blinker_lit
			_apply_blinker_visuals()

	_spin_wheels(delta, WheelRigScript.steer_from_input(steer, absf(current_speed), is_motorcycle))
	_animate_cockpit(steer, throttle, delta)

func _just_pressed(kc: int) -> bool:
	var now := Input.is_key_pressed(kc)
	var prev := bool(_key_prev.get(kc, false))
	_key_prev[kc] = now
	return now and not prev

func _animate_cockpit(steer: float, throttle: float, delta: float) -> void:
	if _cockpit.is_empty():
		return
	var sw: Node3D = _cockpit.get("sw_pivot", null)
	if sw and is_instance_valid(sw):
		sw.rotation.z = lerpf(sw.rotation.z, steer * 0.75, clampf(10.0 * delta, 0.0, 1.0))
	var spd_n: Node3D = _cockpit.get("spd_needle", null)
	if spd_n and is_instance_valid(spd_n):
		var ratio := clampf(absf(current_speed) / maxf(player_max_speed, 1.0), 0.0, 1.0)
		spd_n.rotation.z = lerpf(spd_n.rotation.z, lerpf(1.4, -1.4, ratio), clampf(8.0 * delta, 0.0, 1.0))
	var rpm_n: Node3D = _cockpit.get("rpm_needle", null)
	if rpm_n and is_instance_valid(rpm_n):
		var rpm_r := 0.0 if not engine_on else clampf(0.18 + absf(throttle) * 0.5 + absf(current_speed) / maxf(player_max_speed, 1.0) * 0.45, 0.0, 1.0)
		rpm_n.rotation.z = lerpf(rpm_n.rotation.z, lerpf(1.4, -1.4, rpm_r), clampf(10.0 * delta, 0.0, 1.0))
	var sh: Node3D = _cockpit.get("shifter", null)
	if sh and is_instance_valid(sh):
		var target_x := -18.0 if current_speed < -0.3 else 14.0
		sh.rotation_degrees.x = lerpf(sh.rotation_degrees.x, target_x, clampf(10.0 * delta, 0.0, 1.0))
	# Phase 3 WS-A: pedals depress with GAS/BRAKE input.
	var pg: Node3D = _cockpit.get("pedal_gas", null)
	if pg and is_instance_valid(pg):
		pg.rotation_degrees.x = lerpf(pg.rotation_degrees.x, -28.0 - clampf(throttle, 0.0, 1.0) * 16.0, clampf(12.0 * delta, 0.0, 1.0))
	var pb: Node3D = _cockpit.get("pedal_brake", null)
	if pb and is_instance_valid(pb):
		var brake_in := 1.0 if (touch_brake or auto_brake) else clampf(-throttle, 0.0, 1.0)
		pb.rotation_degrees.x = lerpf(pb.rotation_degrees.x, -25.0 - brake_in * 14.0, clampf(12.0 * delta, 0.0, 1.0))

## Phase 3 WS-A: accumulate impact damage; dress the car at level
## thresholds (1 dent, 2 crumple+cracked glass+puncture, 3 smoke).
## Fire/explosion remain CrashSystem's pooled system.
func _apply_impact_damage(severity: float, move_dir: Vector3) -> void:
	_damage_points += severity
	var new_level := 0
	if _damage_points >= 34.0:
		new_level = 3
	elif _damage_points >= 17.0:
		new_level = 2
	elif _damage_points >= 7.0:
		new_level = 1
	if new_level <= damage_level:
		return
	damage_level = new_level
	var local_dir := global_transform.basis.inverse() * move_dir
	var spec: Dictionary = FleetRegistry.get_car_spec(vehicle_category)
	load("res://Scripts/CityV2/CarDamageKit.gd").apply_damage_visual(self, damage_level, local_dir, spec)
	if damage_level >= 2 and not _punctured and _wheel_rig != null:
		for w in _wheel_rig.wheels:
			if bool(w["front"]) and (w["center"] as Vector3).x > 0.0:
				load("res://Scripts/CityV2/CarDamageKit.gd").apply_puncture(w["steer"])
				_punctured = true
				break

func _update_tyre_smoke() -> void:
	var want := drift_amount > 0.35 and absf(current_speed) > 7.0
	if want and _tyre_smoke == null:
		load("res://Scripts/CityV2/CarDamageKit.gd").spawn_tyre_smoke(self, 1.0)
		_tyre_smoke = get_node_or_null("TyreSmoke")
	if _tyre_smoke and is_instance_valid(_tyre_smoke):
		_tyre_smoke.emitting = want
