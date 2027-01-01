class_name TrafficManagerV4
extends Node3D

## Advanced Traffic System V4:
## - Builds on V3 architecture with TrafficLightControllerV4 & TrafficVehicleV4
## - Gradual density scaling using pre-allocated Object Pool (6 -> 10 active cars based on FPS)
## - Civilian, Service, and Standby Emergency vehicle profiles

const LANE_OFFSET: float = 4.0
const RECYCLE_RADIUS: float = 210.0
const SPAWN_MIN_DIST: float = 65.0
const SPAWN_MAX_DIST: float = 175.0
const SAFE_PLAYER_SPAWN_RADIUS: float = 65.0
const AI_SLICE_GROUPS: int = 2

@export var pool_capacity: int = 12
@export var initial_active_cars: int = 8
@export var target_active_cars: int = 12
@export var streamer_path: NodePath = NodePath("../CityStreamerV2")
@export var bike_path: NodePath = NodePath("../BikeV2")
@export var pedestrian_manager_path: NodePath = NodePath("../PedestrianManager")

@export var civilian_glb_paths: Array[String] = [
	"res://Assets/Cars/sedan.glb",
	"res://Assets/Cars/sedan-sports.glb",
	"res://Assets/Cars/hatchback-sports.glb",
	"res://Assets/Cars/suv.glb",
	"res://Assets/Cars/taxi.glb",
	"res://Assets/Cars/van.glb"
]

@export var service_glb_paths: Array[String] = [
	"res://Assets/Cars/delivery.glb",
	"res://Assets/Cars/truck.glb",
	"res://Assets/Cars/garbage-truck.glb"
]

@export var emergency_glb_paths: Array[String] = [
	"res://Assets/Cars/police.glb",
	"res://Assets/Cars/ambulance.glb",
	"res://Assets/Cars/firetruck.glb"
]

const VehicleV4Script := preload("res://Scripts/CityV4/TrafficVehicleV4.gd")
const TrafficLightV4Script := preload("res://Scripts/CityV4/TrafficLightControllerV4.gd")
const SignalVisualSyncScript := preload("res://Scripts/CityV4/TrafficSignalVisualSyncV4.gd")
const FleetRegistry := preload("res://Scripts/CityV2/VehicleFleetRegistry.gd")
# P8-B2: expansion excursions (Harbor Bridge / Desert Highway).
const ExpansionData := preload("res://Scripts/CityV2/WorldExpansionData.gd")
var _exp_route_cache: Dictionary = {}

var _streamer = null
var _bike: Node3D = null
var _hero: Node3D = null
var _ped_manager = null
var _grid: CityGridData = null
var _pool: Array = []
var _rng := RandomNumberGenerator.new()
var _signals: TrafficLightControllerV4 = TrafficLightV4Script.new(7.5, 2.5, 1.0)
var _signal_visuals: TrafficSignalVisualSyncV4
var _slice_index: int = 0
var _density_timer: float = 2.0
var _active_target: int = 6

var recycle_count: int = 0
# Polish item 1 (slow start): initial pool builds are staged across the
# first frames behind the loading overlay instead of serialising 8 GLB
# builds inside _ready. Slot order (and therefore the manager RNG
# sequence for paint/model choice and placement) is preserved exactly:
# builds happen in slot order, placement after all builds, as before.
var _boot_queue: Array = [] # [{v, cat, is_bike}] initial slots not yet built
var _boot_done: bool = false
# Polish2 item4/6: recycle/density placements (which may swap/build the
# visual model) are queued and processed ONE per frame in _process,
# never several inside one physics tick. (Prebuilding all 12 slots was
# measured over the 450 MB residency cap; queued activation spreads
# the remaining first builds one per frame, far from the player.)
var _place_queue: Array = [] # [{v, ref, activate}]
# Phase 3 WS-B: dead-category unlock + anti-twin rotation. District
# swaps used to require an already-cached GLB, so bus/truck/offroad/
# ambulance (never in the initial pool or parked pools) could never
# enter the cache and never spawn; the pool collapsed to the cached
# luxury/sports/suv/sedan set with visible twins. Placements already
# run one-per-frame through _place_queue at 65-175 m, so an uncached
# build is allowed there at most once per UNLOCK_INTERVAL (LRU cache
# in VehicleFleetRegistry still bounds residency at 8 GLBs).
const UNLOCK_INTERVAL := 9.0
const BIKE_ROTATION: Array[String] = ["sport", "street", "touring",
	"cruiser", "dirt", "scooter", "police_bike"]
var _unlock_cd: float = 45.0 # keep spawn residency clean; unlocks start in play
var _bike_rotate_idx: int = 0
var unlock_count: int = 0 # telemetry: uncached category builds allowed
var route_advances: int = 0
var density_scale_events: int = 0
# P10 Phase 2A traffic feel (manager-level, vehicle AI untouched):
# horn use when genuinely blocked, wet-road AI speed caps from the
# atmosphere grip, and signal/horn telemetry for verification. Signal
# cycling + stop/go + ped/player avoidance braking already live in
# TrafficLightControllerV4 + TrafficVehicleV4.evaluate_ai_slice.
var horn_count: int = 0
var _horn_cd: float = 0.0 # global: one horn at a time, city-wide
var _blocked_t: Dictionary = {} # vehicle id -> seconds held up
var _atm: Node = null
# Perf WS-B: active-only ped list rebuilt once per physics tick.
# _get_active_peds() returns the whole 30-slot pool; every AI
# slice and every vehicle's emergency guard used to rescan it
# (inactive slots included) each tick.
var _active_peds_cache: Array = []
var _active_peds_frame: int = -1
var _grip: float = 1.0

## Round 6: vehicles reserved by an in-progress hijack, player-driven,
## or parked after being driven are OUT of the pool economy. EVERY
## lifecycle path in this manager (recycle, route advance, placement,
## FPS density scaling, static-car promotion) consults this guard.
## Before round 6 the density scaler worked the pool purely by index:
## on a low-FPS machine it deactivated the player's car mid-drive
## (vanish to (0,-60,0)), and on a high-FPS machine it teleported the
## player's promoted car to a random spawn via _place_vehicle_near.
## Both reproduced in test_teleport6_drive.gd.
func _is_protected(v) -> bool:
	if not is_instance_valid(v):
		return false
	return v.is_player_controlled or v.is_parked_empty or v.is_hijack_reserved

func _ready() -> void:
	_rng.seed = 202611274
	_active_target = clampi(initial_active_cars, 1, pool_capacity)
	_streamer = get_node_or_null(streamer_path)
	_bike = get_node_or_null(bike_path)
	_hero = get_node_or_null(NodePath("../HeroV3"))
	_ped_manager = get_node_or_null(pedestrian_manager_path)

	if _streamer and "grid_data" in _streamer and _streamer.grid_data:
		_grid = _streamer.grid_data
	else:
		_grid = CityGridData.new()

	_signal_visuals = SignalVisualSyncScript.new()
	_signal_visuals.name = "SignalVisualSyncV4"
	add_child(_signal_visuals)

	_init_pool()

func _init_pool() -> void:
	# Pool mixes realistic cars + 3 AI motorcycles (i % 4 == 3) for authentic urban traffic
	# Phase 3 WS-B: slots 8/9/10 are deferred (built one-per-frame by
	# the density scaler far from the player), so they seed the dead
	# categories bus/offroad/ambulance into the GLB cache; truck
	# (heaviest model) enters via the timed unlock, High only. The first
	# eight slots (spawn residency) are unchanged.
	# Slice E: police at slot 1 (slot 3 is a bike slot, so the old
	# "police" entry there never spawned; no patrol car in traffic).
	var initial_cats: Array[String] = ["sedan", "police", "taxi", "delivery", "suv", "economy", "luxury", "sports", "bus", "offroad", "ambulance", "truck"]
	# Phase C: police_bike moved into the first three — only 3 bike slots
	# exist (i % 4 == 3) and bikes are never re-categorised on placement,
	# so the third slot is the only way its new BMW RT variant can ever
	# spawn. The cruiser keeps its registry slot (and parked spawns).
	var bike_cats: Array[String] = ["sport", "street", "police_bike", "cruiser", "scooter"]
	var bike_idx := 0
	for i in range(pool_capacity):
		var v: TrafficVehicleV4 = VehicleV4Script.new()
		v.name = "TrafficV4_%d" % i
		v.vehicle_id = i
		v._manager = self
		v._ai_slice_group = i % AI_SLICE_GROUPS
		add_child(v)

		# VRAM round 3: slots above the initial active target defer their
		# model build until the density scaler first activates them.
		# Polish item 1: initial slots defer too, into the staged boot
		# queue (built over the first frames; see _process_boot).
		if i % 4 == 3:
			var bcat: String = bike_cats[bike_idx % bike_cats.size()]
			bike_idx += 1
			v.defer_category(bcat, true)
			if i < _active_target:
				_boot_queue.append({"v": v, "cat": bcat, "is_bike": true})
		else:
			var init_cat: String = initial_cats[i % initial_cats.size()]
			v.defer_category(init_cat, false)
			if i < _active_target:
				_boot_queue.append({"v": v, "cat": init_cat, "is_bike": false})
		v.set_active_in_pool(false)
		_pool.append(v)
	if _boot_queue.is_empty():
		_boot_done = true

## Polish item 1: build queued initial vehicles within a small per-frame
## budget so the loading overlay can paint between builds. Placement and
## activation happen once, after the last build (same order as the old
## synchronous _ready), so traffic appears exactly as before — just a
## few frames later, behind the loading screen.
func _process(_delta: float) -> void:
	if not _boot_done:
		var t0 := Time.get_ticks_usec()
		while not _boot_queue.is_empty():
			_build_boot_slot(_boot_queue.pop_front())
			if float(Time.get_ticks_usec() - t0) / 1000.0 >= 6.0:
				break
		if _boot_queue.is_empty():
			_finish_boot()
		return
	# Polish2 item4: at most one queued placement per frame.
	if not _place_queue.is_empty():
		var job: Dictionary = _place_queue.pop_front()
		var v = job["v"]
		if is_instance_valid(v) and not _is_protected(v):
			if bool(job["activate"]):
				v.set_active_in_pool(true)
			_place_vehicle_near(v, job["ref"])
			v.visible = v.is_active
			v.set_physics_process(v.is_active)

func _queue_place(v, ref_pos: Vector3, activate: bool) -> void:
	for job in _place_queue:
		if job["v"] == v:
			job["ref"] = ref_pos
			job["activate"] = activate or bool(job["activate"])
			return
	v.visible = false
	v.set_physics_process(false)
	_place_queue.append({"v": v, "ref": ref_pos, "activate": activate})

func _build_boot_slot(job: Dictionary) -> void:
	var v: TrafficVehicleV4 = job["v"]
	if not is_instance_valid(v):
		return
	v.clear_pending_category()
	if bool(job["is_bike"]):
		v.apply_bike_category(str(job["cat"]), _rng)
	else:
		v.apply_fleet_category(str(job["cat"]), _rng)

func _finish_boot() -> void:
	if _boot_done:
		return
	_boot_done = true
	for i in range(mini(_active_target, _pool.size())):
		_pool[i].set_active_in_pool(true)
	_spawn_initial_cars()

func startup_ready() -> bool:
	return _boot_done

func startup_progress() -> float:
	var total := maxi(_active_target, 1)
	return clampf(1.0 - float(_boot_queue.size()) / float(total), 0.0, 1.0)

## Synchronous completion (auto-test harnesses / Start pressed early):
## identical end state to the staged path.
func finish_startup_now() -> void:
	while not _boot_queue.is_empty():
		_build_boot_slot(_boot_queue.pop_front())
	_finish_boot()

func _load_scenes(paths: Array[String]) -> Array[PackedScene]:
	var out: Array[PackedScene] = []
	for p in paths:
		var sc: PackedScene = load(p)
		if sc:
			out.append(sc)
	return out

func _spawn_initial_cars() -> void:
	var ref_pos := _bike.global_position if is_instance_valid(_bike) else Vector3(-150.0, 0.0, -150.0)
	for v in _pool:
		if v.is_active:
			_place_vehicle_near(v, ref_pos)

func _physics_process(delta: float) -> void:
	if _streamer and "grid_data" in _streamer and _streamer.grid_data and _grid != _streamer.grid_data:
		_grid = _streamer.grid_data

	_unlock_cd = maxf(_unlock_cd - delta, 0.0)
	_signals.update(delta)
	if _signal_visuals:
		_signal_visuals.sync_signals(_signals, _streamer)
	_update_gradual_density(delta)

	var bpos := _bike.global_position if is_instance_valid(_bike) else Vector3(-150.0, 0.0, -150.0)
	var peds := _refresh_active_peds()
	var phys_frame := Engine.get_physics_frames()

	_horn_cd = maxf(_horn_cd - delta, 0.0)
	if _atm == null or not is_instance_valid(_atm):
		_atm = get_tree().get_first_node_in_group("atmosphere")
	_grip = clampf(float(_atm.get("grip_factor")), 0.55, 1.0) \
		if _atm != null and "grip_factor" in _atm else 1.0
	_slice_index = (_slice_index + 1) % AI_SLICE_GROUPS
	for v in _pool:
		if not is_instance_valid(v) or not v.is_active:
			continue
		if _is_protected(v):
			continue
		var dx: float = v.global_position.x - bpos.x
		var dz: float = v.global_position.z - bpos.z
		var d2: float = dx * dx + dz * dz
		v._dist2_to_player = d2
		var recycle_r := 270.0 if v.has_meta("exp_route") else RECYCLE_RADIUS
		if d2 > recycle_r * recycle_r or v.waypoints.is_empty():
			_queue_place(v, bpos, false)
			recycle_count += 1
			continue
		# Perf WS-B AI tiers: near vehicles (<=95 m) keep the
		# 2-group slice (30 Hz); far ones drop to 6 groups (10 Hz).
		# evaluate_ai_slice scans every ped + vehicle, so the far
		# half of the pool was paying full price for decisions
		# nobody can see; its speed/yield cache simply refreshes
		# less often while far away.
		var ai_due: bool = v._ai_slice_group == _slice_index \
				if d2 <= 9025.0 else v.vehicle_id % 6 == phys_frame % 6
		if ai_due:
			v.evaluate_ai_slice(_grid, _signals, peds, _pool, bpos)
		# P10-2A wet roads: AI cruises slower and leaves more room in
		# rain (cap only -- signal/ped/headway logic above still wins
		# whenever it wants less). Dry grip leaves limits untouched.
		if _grip < 0.99:
			var wet_cap: float = v.cruise_speed * (0.55 + 0.45 * _grip)
			if v._desired_speed_limit < 0.0 or v._desired_speed_limit > wet_cap:
				v._desired_speed_limit = wet_cap
		# P10-2A horn: a driver held up (yielding, near-stopped, not at
		# a red light queue head) for >2.5 s gives one short honk --
		# the classic "move!" when the player/ped blocks the lane.
		# Global cooldown keeps it city ambience, not a chorus.
		var held: bool = v._cached_must_yield \
			and absf(v.current_speed) < 0.6 and not v._was_stopped_red
		# Perf WS-B: hero distance + blocked-timer dict writes only
		# for actually-held vehicles (was: sqrt + dict write for
		# every vehicle every physics tick).
		var focus_d2: float = d2
		if held and is_instance_valid(_hero):
			focus_d2 = minf(focus_d2, v.global_position.distance_squared_to(_hero.global_position))
		var vid: int = v.get_instance_id()
		if held and focus_d2 < 2304.0:
			_blocked_t[vid] = float(_blocked_t.get(vid, 0.0)) + delta
			# Phase 5 WS-B: a driver who wants to honk (person in the
			# lane) honks sooner; plain queueing keeps the 2.5 s rule.
			var honk_after := 1.1 if v._want_honk else 2.5
			if float(_blocked_t[vid]) > honk_after and _horn_cd <= 0.0:
				v.sound_horn()
				horn_count += 1
				_horn_cd = 4.0
				_blocked_t[vid] = -6.0 # this driver waits before again
		elif held:
			# Held but too far to hear: keep the timer reset so a
			# driver who becomes audible does not honk instantly.
			_blocked_t[vid] = 0.0
		elif float(_blocked_t.get(vid, 0.0)) != 0.0:
			_blocked_t[vid] = 0.0

func _update_gradual_density(delta: float) -> void:
	if not _boot_done:
		return
	_density_timer -= delta
	if _density_timer > 0.0:
		return
	_density_timer = 2.5

	var fps := Engine.get_frames_per_second()
	var bpos := _bike.global_position if is_instance_valid(_bike) else Vector3(-150.0, 0.0, -150.0)
	if fps >= 26.0 and _active_target < clampi(target_active_cars, 1, pool_capacity):
		# Round 6: skip slots that are already active or protected —
		# a promoted static car sits exactly at index _active_target
		# and the player's hijacked car can sit inside the active
		# range. Count past them; NEVER re-place them (the old code
		# teleported the player's car to a random spawn here).
		var i := _active_target
		while i < pool_capacity and (_is_protected(_pool[i]) or _pool[i].is_active):
			i += 1
		_active_target = i
		if i < clampi(target_active_cars, 1, pool_capacity) and i < pool_capacity:
			var v: TrafficVehicleV4 = _pool[i]
			_queue_place(v, bpos, true)
			_active_target = i + 1
			density_scale_events += 1
	elif fps > 0.0 and fps < 22.0 and _active_target > 4:
		# Round 6: deactivate the highest-index ACTIVE AI vehicle at
		# or below the boundary — never a protected vehicle (the old
		# code deactivated whatever sat at the boundary index,
		# including the player's car: vanish + teleport to (0,-60,0)).
		var i := _active_target - 1
		while i >= 4 and (_is_protected(_pool[i]) or not _pool[i].is_active):
			i -= 1
		if i >= 4:
			_pool[i].set_active_in_pool(false)
			_active_target = i
			density_scale_events += 1

func advance_vehicle_route(v: CharacterBody3D) -> void:
	if not is_instance_valid(v) or _grid == null:
		return
	if _is_protected(v):
		return
	# P8-B2: an expansion excursion just finished — hand back to the
	# city graph at its return cell and continue normally below.
	if v.has_meta("exp_route"):
		var end: Dictionary = ExpansionData.route_end(str(v.get_meta("exp_route")))
		v.remove_meta("exp_route")
		v.current_cell = end["cell"]
		v.travel_dir = int(end["dir"])
	# P8-B2 intercepts: city traffic reaching the bridge approach
	# (9,3 heading north) or the desert highway junction (2,17
	# heading south, where the grid ends) may take the excursion.
	elif v.current_cell == Vector2i(9, 3) \
			and v.travel_dir == CityGridData.DIR_N and _rng.randf() < 0.62:
		_assign_expansion_route(v, "bridge", 0)
		route_advances += 1
		return
	elif v.current_cell == Vector2i(2, 17) \
			and v.travel_dir == CityGridData.DIR_S:
		_assign_expansion_route(v, "desert", 0)
		route_advances += 1
		return
	route_advances += 1
	var nxt_cell := _step_cell(v.current_cell, v.travel_dir)
	var c := _grid.get_cell(nxt_cell.x, nxt_cell.y)
	if c == null or c.road_mask == 0:
		_recycle_vehicle(v)
		return
	# Polish2 item5 safety net: never enter the reserved coastal
	# district or a bridge/ramp/tunnel cell from its side. The exit
	# filter in _choose_exit_dir already prevents this in normal
	# flow (the car U-turns in the approach cell instead); this
	# catches any legacy/forced route state.
	if _is_reserved_district(c) or (_is_special_cell(c) and not _special_axis(c).has(_opposite_dir(v.travel_dir))):
		_recycle_vehicle(v)
		return

	if is_instance_valid(_bike):
		var dx: float = v.global_position.x - _bike.global_position.x
		var dz: float = v.global_position.z - _bike.global_position.z
		if dx * dx + dz * dz > RECYCLE_RADIUS * RECYCLE_RADIUS:
			_recycle_vehicle(v)
			return

	var entry_dir := _opposite_dir(v.travel_dir)
	var exit_dir := _choose_exit_dir(c, entry_dir)
	if exit_dir == 0:
		_recycle_vehicle(v)
		return

	var wps := _build_cell_waypoints(c, entry_dir, exit_dir)
	v.assign_route(nxt_cell, entry_dir, exit_dir, wps)

func _recycle_vehicle(v: CharacterBody3D) -> void:
	if _is_protected(v):
		return
	var ref_pos := _bike.global_position if is_instance_valid(_bike) else Vector3(-150.0, 0.0, -150.0)
	_queue_place(v, ref_pos, false)
	recycle_count += 1

func get_nearest_interactable_vehicle(world_pos: Vector3, max_dist: float = 4.8) -> TrafficVehicleV4:
	var best: TrafficVehicleV4 = null
	var best_d2 := max_dist * max_dist
	for v in _pool:
		if is_instance_valid(v) and v.is_active and not v.is_player_controlled:
			var d2: float = (v as Node3D).global_position.distance_squared_to(world_pos)
			if v.has_method("get_driver_door_world_pos"):
				d2 = minf(d2, v.get_driver_door_world_pos().distance_squared_to(world_pos))
			if d2 <= best_d2:
				best_d2 = d2
				best = v
	return best

func promote_static_car_to_driveable(static_car: StaticBody3D) -> TrafficVehicleV4:
	finish_startup_now() # polish item 1: queued initial slots are not spare slots
	if not is_instance_valid(static_car):
		return null
	var cat: String = str(static_car.get_meta("car_cat", "sedan"))
	var target_xf: Transform3D = static_car.global_transform
	var chosen: TrafficVehicleV4 = null
	for v in _pool:
		if is_instance_valid(v) and not v.is_active and not v.is_player_controlled and not v.is_hijack_reserved:
			chosen = v
			break
	if chosen == null:
		var best_dist := -1.0
		var ref_pos := target_xf.origin
		for v in _pool:
			if is_instance_valid(v) and not v.is_player_controlled and not v.is_parked_empty and not v.is_hijack_reserved:
				var d: float = (v as Node3D).global_position.distance_squared_to(ref_pos)
				if d > best_dist:
					best_dist = d
					chosen = v
	if chosen == null:
		return null
	chosen.clear_pending_category() # apply_fleet_category below builds it
	chosen.set_active_in_pool(true)
	chosen.waypoints.clear()
	chosen.wp_index = 0
	chosen.is_parked_empty = true
	chosen.has_npc_driver = false
	chosen.current_speed = 0.0
	chosen.velocity = Vector3.ZERO
	# Program 5 item 2: hand the static car's own visual to the
	# driveable slot instead of rebuilding from the category — a
	# rebuild re-rolls model variant + paint, so the car visibly
	# turned into a different (scrap-looking) car on entry. Detach
	# before static_car.queue_free() below so it survives.
	var adopt_visual: Node3D = null
	for ch in static_car.get_children():
		if ch is Node3D and ch.name.begins_with("VehicleVisual"):
			adopt_visual = ch
			break
	if adopt_visual != null:
		static_car.remove_child(adopt_visual)
	chosen.apply_fleet_category(cat, _rng, adopt_visual)
	chosen.global_transform = target_xf
	static_car.remove_from_group("enterable_static_cars")
	for ch in static_car.get_children():
		if ch is CollisionShape3D:
			ch.disabled = true
	static_car.visible = false
	static_car.queue_free()
	return chosen

func get_police_vehicles() -> Array[TrafficVehicleV4]:
	var out: Array[TrafficVehicleV4] = []
	for v in _pool:
		if is_instance_valid(v) and v.is_active and v.vehicle_category == "police" and not v.is_player_controlled:
			out.append(v)
	return out

func _place_vehicle_near(v: CharacterBody3D, ref_pos: Vector3) -> void:
	if not is_instance_valid(v) or _grid == null:
		return
	# Round 6: authoritative entry guard — placement clears the route
	# and teleports the vehicle to a spawn point; never on a
	# protected vehicle, regardless of which caller asks.
	if _is_protected(v):
		return
	if v.has_meta("exp_route"):
		v.remove_meta("exp_route") # P8-B2: placement resets excursion
	if v.has_method("clear_route"):
		v.clear_route()
	else:
		v.waypoints.clear()
		v.wp_index = 0
		v.current_speed = 0.0

	# P8-B2: focus in expansion territory -> place on the bridge /
	# desert route near the focus so traffic flows there too.
	if ExpansionData.in_expansion(ref_pos) and _place_on_expansion(v, ref_pos):
		return
	var candidates: Array[CityGridData.CellData] = []
	var center_cell := _grid.world_to_cell(ref_pos)
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			var c := _grid.get_cell(center_cell.x + dx, center_cell.y + dz)
			if c == null or c.road_mask == 0 or _is_special_cell(c) or _is_reserved_district(c):
				continue
			var wc := _grid.cell_to_world_center(c.gx, c.gz)
			var d := Vector2(wc.x - ref_pos.x, wc.z - ref_pos.z).length()
			if d >= SPAWN_MIN_DIST and d <= SPAWN_MAX_DIST:
				candidates.append(c)

	# Fallback wider search for coastal/edge areas (e.g. Grand Marina)
	if candidates.is_empty():
		for dx in range(-3, 4):
			for dz in range(-3, 4):
				var c := _grid.get_cell(center_cell.x + dx, center_cell.y + dz)
				if c == null or c.road_mask == 0 or _is_special_cell(c) or _is_reserved_district(c):
					continue
				var wc := _grid.cell_to_world_center(c.gx, c.gz)
				var d := Vector2(wc.x - ref_pos.x, wc.z - ref_pos.z).length()
				if d >= SAFE_PLAYER_SPAWN_RADIUS and d <= 220.0:
					candidates.append(c)

	if candidates.is_empty():
		v.position = Vector3(0.0, -60.0, 0.0)
		return

	for _attempt in range(12):
		var chosen: CityGridData.CellData = candidates[_rng.randi() % candidates.size()]
		var dirs := _mask_to_dirs(chosen.road_mask)
		if dirs.is_empty():
			continue
		var exit_dir: int = dirs[_rng.randi() % dirs.size()]
		var entry_dir := _opposite_dir(exit_dir)
		if (chosen.road_mask & entry_dir) == 0:
			entry_dir = dirs[0]
			if dirs.size() > 1 and entry_dir == exit_dir:
				entry_dir = dirs[1]

		if (chosen.road_mask & entry_dir) == 0 or not _exit_allowed(chosen, entry_dir, exit_dir):
			continue
		var wps := _build_cell_waypoints(chosen, entry_dir, exit_dir)
		if wps.is_empty():
			continue
		if _is_spawn_occupied(wps[0], v):
			continue
		if _is_heading_into_player(wps):
			continue
		if v is TrafficVehicleV4 and not v.is_player_controlled and not v.is_parked_empty:
			if v.is_motorcycle:
				_maybe_rotate_bike(v)
			else:
				_maybe_swap_car_category(v, chosen.district)
		v.assign_route(Vector2i(chosen.gx, chosen.gz), entry_dir, exit_dir, wps)
		return

	# All spawn attempts occupied; keep parked safely until next tick
	v.position = Vector3(0.0, -60.0, 0.0)

## Phase 3 WS-B: district category swap with anti-twin + unlock.
## A category already worn by 2+ other pool cars is re-rolled (no
## adjacent twins / luxury convoys); an uncached category may build
## once per UNLOCK_INTERVAL because this placement is queued
## one-per-frame and spawns 65-175 m away. Truck (258k tris, 71
## meshes) unlocks on High only; Medium keeps it cached-only.
func _residency_mb() -> float:
	return (RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) \
		+ RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED)) / 1048576.0

func _maybe_swap_car_category(v: TrafficVehicleV4, district: int) -> void:
	# Slice E: the patrol unit stays a police car on recycle, so
	# traffic always contains a stealable police car (Vice feel).
	if v.vehicle_category == "police":
		return
	var dist_cat := ""
	for attempt in 5:
		dist_cat = FleetRegistry.pick_category_for_district(district, _rng)
		if dist_cat == v.vehicle_category:
			return
		var twins := 0
		for other in _pool:
			if other != v and is_instance_valid(other) \
					and not other.is_motorcycle \
					and other.vehicle_category == dist_cat:
				twins += 1
		if twins < 2:
			break
		if attempt == 4:
			return # pool already saturated with every roll; keep current
	if FleetRegistry.category_has_cached_model(dist_cat, false):
		v.apply_fleet_category(dist_cat, _rng)
	elif _unlock_cd <= 0.0 and not (dist_cat == "truck" \
			and FleetRegistry.quality_level < 2) \
			and _residency_mb() <= 545.0: # Phase 4 budget governor: defer NEW category builds while over the 550 MB residency target; resident variety keeps driving, unlock resumes under budget
		_unlock_cd = UNLOCK_INTERVAL
		unlock_count += 1
		v.apply_fleet_category(dist_cat, _rng)

## Phase 3 WS-B: traffic bikes were frozen to sport/street/police_bike
## (the only 3 bike slots, never re-categorised), so touring/cruiser/
## dirt/scooter never appeared in traffic. Rotate on placement,
## skipping categories another bike already wears.
func _maybe_rotate_bike(v: TrafficVehicleV4) -> void:
	if _rng.randf() > 0.45:
		return
	for step in BIKE_ROTATION.size():
		_bike_rotate_idx = (_bike_rotate_idx + 1) % BIKE_ROTATION.size()
		var cat: String = BIKE_ROTATION[_bike_rotate_idx]
		if cat == v.vehicle_category:
			continue
		var worn := false
		for other in _pool:
			if other != v and is_instance_valid(other) \
					and other.is_motorcycle \
					and other.vehicle_category == cat:
				worn = true
				break
		if worn:
			continue
		if FleetRegistry.category_has_cached_model(cat, true) \
				or _unlock_cd <= 0.0:
			if not FleetRegistry.category_has_cached_model(cat, true):
				_unlock_cd = UNLOCK_INTERVAL
				unlock_count += 1
			v.apply_bike_category(cat, _rng)
		return

func _is_spawn_occupied(pos: Vector3, self_v) -> bool:
	var safe_sq := SAFE_PLAYER_SPAWN_RADIUS * SAFE_PLAYER_SPAWN_RADIUS
	if is_instance_valid(_bike) and _bike.global_position.distance_squared_to(pos) < safe_sq:
		return true
	if is_instance_valid(_hero) and _hero.global_position.distance_squared_to(pos) < safe_sq:
		return true
	for other in _pool:
		if other != self_v and is_instance_valid(other) and other.is_active:
			if other.global_position.distance_squared_to(pos) < 256.0: # 16m min car-to-car spawn spacing
				return true
	for ped in _get_active_peds():
		if is_instance_valid(ped) and ped.is_active:
			if ped.global_position.distance_squared_to(pos) < 42.25: # 6.5m clearance from pedestrians
				return true
	return false

func _is_heading_into_player(wps: Array[Vector3]) -> bool:
	if wps.size() < 2:
		return false
	var fwd := Vector3(wps[1].x - wps[0].x, 0.0, wps[1].z - wps[0].z)
	if fwd.length_squared() < 0.001:
		return false
	fwd = fwd.normalized()
	for p_node in [_bike, _hero]:
		if is_instance_valid(p_node):
			var to_p := Vector3(p_node.global_position.x - wps[0].x, 0.0, p_node.global_position.z - wps[0].z)
			var d := to_p.length()
			if d < 95.0 and d > 0.01 and fwd.dot(to_p / d) > 0.78:
				return true
	return false

func _build_cell_waypoints(cell: CityGridData.CellData, entry_dir: int, exit_dir: int) -> Array[Vector3]:
	var center := _grid.cell_to_world_center(cell.gx, cell.gz)
	var elev := _cell_base_elevation(cell)
	var in_vec := _dir_vec(_opposite_dir(entry_dir))
	var out_vec := _dir_vec(exit_dir)
	var in_right := Vector3(-in_vec.z, 0.0, in_vec.x)
	var out_right := Vector3(-out_vec.z, 0.0, out_vec.x)

	var start_y := _edge_elevation(cell, entry_dir, elev)
	var end_y := _edge_elevation(cell, exit_dir, elev)
	var mid_y := (start_y + end_y) * 0.5

	var p_start := center + _dir_vec(entry_dir) * 48.0 + in_right * LANE_OFFSET
	p_start.y = start_y
	var p_end := center + _dir_vec(exit_dir) * 48.0 + out_right * LANE_OFFSET
	p_end.y = end_y

	var wps: Array[Vector3] = [p_start]

	if cell.feature == CityGridData.RoadFeature.CROSSROAD or cell.feature == CityGridData.RoadFeature.T_JUNCTION:
		var stop_pt := TrafficLightController.get_stop_line_world(center, _opposite_dir(entry_dir), LANE_OFFSET)
		stop_pt.y = lerpf(start_y, mid_y, 0.75)
		wps.append(stop_pt)

	if cell.feature == CityGridData.RoadFeature.ROUNDABOUT:
		var enter_ang := atan2(p_start.z - center.z, p_start.x - center.x)
		var exit_ang := atan2(p_end.z - center.z, p_end.x - center.x)
		var ccw_delta := fposmod(enter_ang - exit_ang, TAU)
		if ccw_delta < 0.35:
			ccw_delta += TAU
		var steps := maxi(2, int(ceil(ccw_delta / (PI * 0.4))))
		for s in range(1, steps):
			var ang := enter_ang - ccw_delta * (float(s) / float(steps))
			var arc_pt := center + Vector3(cos(ang) * 14.5, mid_y, sin(ang) * 14.5)
			wps.append(arc_pt)
	elif entry_dir != _opposite_dir(exit_dir):
		var corner_pt := center + in_right * LANE_OFFSET + out_right * LANE_OFFSET
		corner_pt.y = mid_y
		wps.append(corner_pt)
	else:
		var mid_pt := center + in_right * LANE_OFFSET
		mid_pt.y = mid_y
		wps.append(mid_pt)

	wps.append(p_end)
	return wps

func _get_active_peds() -> Array:
	if is_instance_valid(_ped_manager) and "_pool" in _ped_manager:
		return _ped_manager._pool.get_all()
	return []

## Perf WS-B: active-only ped list, rebuilt at most once per
## physics tick (the manager's _physics_process runs before its
## vehicle children, so their emergency guards reuse this list).
## Falls back to a rebuild when called outside that rhythm
## (test harnesses stepping vehicles manually).
func _refresh_active_peds() -> Array:
	var pf := Engine.get_physics_frames()
	if pf == _active_peds_frame:
		return _active_peds_cache
	_active_peds_frame = pf
	_active_peds_cache.clear()
	for ped in _get_active_peds():
		if is_instance_valid(ped) and ped.is_active:
			_active_peds_cache.append(ped)
	return _active_peds_cache

func _cell_base_elevation(cell: CityGridData.CellData) -> float:
	# Polish2 item5: match the built geometry exactly. The bridge
	# deck top is 5.5 (was 6.0: cars floated/popped 0.5 m at every
	# bridge boundary) and the tunnel is a covered road at y=0
	# (was -4.5: traffic sank underground through both tunnels).
	if cell.feature == CityGridData.RoadFeature.BRIDGE:
		return 5.5
	return 0.0

func _edge_elevation(cell: CityGridData.CellData, dir: int, base_elev: float) -> float:
	if cell.feature != CityGridData.RoadFeature.RAMP_ENTRY:
		return base_elev
	var nb_pos := _step_cell(Vector2i(cell.gx, cell.gz), dir)
	var nb := _grid.get_cell(nb_pos.x, nb_pos.y)
	if nb:
		if nb.feature == CityGridData.RoadFeature.BRIDGE:
			return 5.5
	return 0.0

## Polish2 item5 (traffic penetrates barriers/bridges): barrier-aware
## route graph. Root causes convicted in test_polish2_item5.gd:
## - East bridge cell (17,4) has road_mask N|S|W (the gz=4 avenue
##   touches its side), so exit choice could send bridge traffic
##   west off the deck through the guardrail (20% of traversals),
##   and avenue traffic entered the bridge from the side, floating
##   at deck height through the rail (100% of eastbound avenue cars).
## - The gz=0 promenade row runs through the reserved coastal
##   district cells (4..7,0), i.e. across the marina/hotel
##   forecourt structures instead of on a road.
## Fix at the graph level: special cells (bridge/ramp/tunnel) may
## only be traversed along their axis, no exit may lead into a
## special cell from its side or into the reserved district; when
## that leaves no forward exit the car U-turns in the approach
## cell (existing dead-end behaviour) instead of penetrating.
func _is_special_cell(cell: CityGridData.CellData) -> bool:
	return cell.feature == CityGridData.RoadFeature.BRIDGE \
		or cell.feature == CityGridData.RoadFeature.RAMP_ENTRY \
		or cell.feature == CityGridData.RoadFeature.TUNNEL

func _is_reserved_district(cell: CityGridData.CellData) -> bool:
	return cell.gx >= 4 and cell.gx <= 7 and cell.gz <= 1

## The two directions along a bridge/ramp/tunnel cell's road axis.
func _special_axis(cell: CityGridData.CellData) -> Array[int]:
	for d in [CityGridData.DIR_N, CityGridData.DIR_E, CityGridData.DIR_S, CityGridData.DIR_W]:
		var npos := _step_cell(Vector2i(cell.gx, cell.gz), d)
		var nb := _grid.get_cell(npos.x, npos.y)
		if nb != null and (nb.feature == CityGridData.RoadFeature.BRIDGE or nb.feature == CityGridData.RoadFeature.RAMP_ENTRY):
			return [d, _opposite_dir(d)]
	# Tunnel (no bridge/ramp neighbour): axis is its road-mask pair.
	return _mask_to_dirs(cell.road_mask)

func _exit_allowed(cell: CityGridData.CellData, entry_dir: int, exit_dir: int) -> bool:
	if _is_special_cell(cell) and not _special_axis(cell).has(exit_dir):
		return false
	var npos := _step_cell(Vector2i(cell.gx, cell.gz), exit_dir)
	var nb := _grid.get_cell(npos.x, npos.y)
	if nb == null:
		return false
	if _is_reserved_district(nb):
		return false
	if _is_special_cell(nb) and not _special_axis(nb).has(_opposite_dir(exit_dir)):
		return false
	return true

func _choose_exit_dir(cell: CityGridData.CellData, entry_dir: int) -> int:
	var dirs := _mask_to_dirs(cell.road_mask)
	if dirs.is_empty():
		return 0
	var non_uturn: Array[int] = []
	for d in dirs:
		if d != entry_dir and _exit_allowed(cell, entry_dir, d):
			non_uturn.append(d)
	if non_uturn.is_empty():
		# Dead end, or every forward exit would penetrate a barrier /
		# bridge side / reserved district: U-turn back the way we came.
		return entry_dir if dirs.has(entry_dir) else dirs[0]
	var straight := _opposite_dir(entry_dir)
	if non_uturn.has(straight) and _rng.randf() < 0.60:
		return straight
	return non_uturn[_rng.randi() % non_uturn.size()]

func _mask_to_dirs(mask: int) -> Array[int]:
	var out: Array[int] = []
	if (mask & CityGridData.DIR_N) != 0: out.append(CityGridData.DIR_N)
	if (mask & CityGridData.DIR_E) != 0: out.append(CityGridData.DIR_E)
	if (mask & CityGridData.DIR_S) != 0: out.append(CityGridData.DIR_S)
	if (mask & CityGridData.DIR_W) != 0: out.append(CityGridData.DIR_W)
	return out

func _step_cell(c: Vector2i, dir: int) -> Vector2i:
	match dir:
		CityGridData.DIR_N: return Vector2i(c.x, c.y - 1)
		CityGridData.DIR_E: return Vector2i(c.x + 1, c.y)
		CityGridData.DIR_S: return Vector2i(c.x, c.y + 1)
		CityGridData.DIR_W: return Vector2i(c.x - 1, c.y)
	return c

func _opposite_dir(dir: int) -> int:
	match dir:
		CityGridData.DIR_N: return CityGridData.DIR_S
		CityGridData.DIR_S: return CityGridData.DIR_N
		CityGridData.DIR_E: return CityGridData.DIR_W
		CityGridData.DIR_W: return CityGridData.DIR_E
	return 0

func _dir_vec(dir: int) -> Vector3:
	match dir:
		CityGridData.DIR_N: return Vector3(0, 0, -1)
		CityGridData.DIR_S: return Vector3(0, 0, 1)
		CityGridData.DIR_E: return Vector3(1, 0, 0)
		CityGridData.DIR_W: return Vector3(-1, 0, 0)
	return Vector3.ZERO

func get_pool_size() -> int:
	return _pool.size()

func get_active_count() -> int:
	var c := 0
	for v in _pool:
		if v.is_active:
			c += 1
	return c

func get_signal_controller() -> TrafficLightControllerV4:
	return _signals


# ------------------------------------------------ P8-B2 expansion traffic
func _expansion_route(route_id: String) -> Array:
	if not _exp_route_cache.has(route_id):
		var pts: Array = ExpansionData.bridge_route() if route_id == "bridge" \
			else ExpansionData.desert_route()
		var cum: Array[float] = [0.0]
		for i in range(1, pts.size()):
			cum.append(cum[i - 1] + (pts[i] as Vector3).distance_to(pts[i - 1]))
		_exp_route_cache[route_id] = {"pts": pts, "cum": cum,
			"total": cum[cum.size() - 1]}
	return [_exp_route_cache[route_id]["pts"], _exp_route_cache[route_id]["cum"],
		_exp_route_cache[route_id]["total"]]

## Assign the excursion from waypoint index `from_idx` (0 = city end).
func _assign_expansion_route(v: CharacterBody3D, route_id: String,
		from_idx: int, spawn_pos := Vector3.INF) -> void:
	var route := _expansion_route(route_id)
	var pts: Array = route[0]
	var wps: Array[Vector3] = []
	if spawn_pos != Vector3.INF:
		wps.append(spawn_pos)
	for i in range(from_idx, pts.size()):
		if spawn_pos != Vector3.INF and (pts[i] as Vector3).distance_to(spawn_pos) < 6.0:
			continue
		wps.append(pts[i])
	if wps.size() < 2:
		return
	var end: Dictionary = ExpansionData.route_end(route_id)
	v.set_meta("exp_route", route_id)
	v.assign_route(end["report_cell"], CityGridData.DIR_S,
		CityGridData.DIR_N if route_id == "bridge" else CityGridData.DIR_S,
		wps)

## Place a recycled vehicle on the expansion route 70-185 m from the
## focus (same spawn discipline as city placement). False = fall
## through to normal city placement.
func _place_on_expansion(v: CharacterBody3D, ref_pos: Vector3) -> bool:
	var route_id := "bridge" if ref_pos.z < -680.0 else "desert"
	var route := _expansion_route(route_id)
	var pts: Array = route[0]
	var cum: Array = route[1]
	var total: float = route[2]
	for _attempt in range(16):
		# Sample by arc length, keep the spawn in the focus annulus.
		var s := _rng.randf() * total * 0.92
		var idx := 0
		while idx < cum.size() - 2 and float(cum[idx + 1]) < s:
			idx += 1
		var seg_len := maxf(float(cum[idx + 1]) - float(cum[idx]), 0.01)
		var t := clampf((s - float(cum[idx])) / seg_len, 0.0, 1.0)
		var pos: Vector3 = (pts[idx] as Vector3).lerp(pts[idx + 1], t)
		var d := Vector2(pos.x - ref_pos.x, pos.z - ref_pos.z).length()
		if d < 70.0 or d > 185.0:
			continue
		if _is_spawn_occupied(pos, v):
			continue
		var ahead: Vector3 = pts[mini(idx + 2, pts.size() - 1)]
		if _is_heading_into_player([pos, ahead]):
			continue
		_assign_expansion_route(v, route_id, idx + 1, pos)
		return v.has_meta("exp_route")
	return false
