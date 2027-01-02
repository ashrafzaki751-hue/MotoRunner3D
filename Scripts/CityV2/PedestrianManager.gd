class_name PedestrianManager
extends Node3D

## Manages pooled pedestrians around the player (max 8 active, ~90m radius, time-sliced AI).
## Uses CityStreamerV2's CityGridData and reads TrafficManagerV2 vehicles for avoidance.

const PedestrianPoolScript := preload("res://Scripts/CityV2/PedestrianPool.gd")
const _Life := preload("res://Scripts/CityV2/NpcLifeSystem.gd")

const MAX_ACTIVE_PEDESTRIANS: int = 24
const SPAWN_MIN_DIST: float = 9.0 # PHASE15 nearer readable crowd
const SPAWN_MAX_DIST: float = 58.0 # PHASE15: crowd where camera reads it (was 72; census counted 40m/23px people as readable, frame read empty)
const RECYCLE_RADIUS: float = 105.0
const AI_SLICE_GROUPS: int = 3

@export var streamer_path: NodePath = NodePath("../CityStreamerV2")
@export var bike_path: NodePath = NodePath("../BikeV2")
@export var traffic_path: NodePath = NodePath("../TrafficManagerV4")
var active_ped_target: int = 24

var _streamer = null
var _bike: Node3D = null
var _traffic = null
var _grid: CityGridData = null
var _pool: PedestrianPool = PedestrianPoolScript.new()
var _rng := RandomNumberGenerator.new()
var _slice_index: int = 0
var _spawn_cooldown: float = 0.0

# Telemetry counters
var total_spawns: int = 0
var total_recycles: int = 0
var total_bumps: int = 0
var _prev_player_pos: Vector3 = Vector3.ZERO
var _player_vel: Vector3 = Vector3.ZERO

var _focus_anchor: Node3D = null

func _ready() -> void:
	_rng.seed = 20261127
	_streamer = get_node_or_null(streamer_path)
	_bike = get_node_or_null(bike_path)
	_focus_anchor = get_node_or_null(NodePath("../PlayerFocusAnchor"))
	_traffic = get_node_or_null(traffic_path)

	if _streamer and _streamer.grid_data:
		_grid = _streamer.grid_data
	else:
		_grid = CityGridData.new()

	_pool.initialize(self, MAX_ACTIVE_PEDESTRIANS)
	_fill_initial_pedestrians()

func _process(delta: float) -> void:
	if _streamer and _streamer.grid_data and _grid != _streamer.grid_data:
		_grid = _streamer.grid_data

	var player_pos := _focus_anchor.global_position if is_instance_valid(_focus_anchor) else (_bike.global_position if is_instance_valid(_bike) else Vector3.ZERO)
	var vehicles := _get_active_vehicles()

	# 1. Smooth per-frame movement + distant recycling.
	# FIX WS-A anim LOD: real skeletal bodies cost more than boxes,
	# so graphs beyond 38 m advance time-sliced (1/3 of far peds
	# per frame, delta x3) instead of every physics tick; near
	# peds (the ones Ashraf judges) always animate full-rate.
	# WS-B separation + player personal space / bump (near peds).
	if delta > 0.0 and _prev_player_pos != Vector3.ZERO:
		var raw := (player_pos - _prev_player_pos) / delta
		if raw.length() < 40.0:
			_player_vel = _player_vel.lerp(raw, clampf(6.0 * delta, 0.0, 1.0))
	_prev_player_pos = player_pos
	var all_peds := _pool.get_all()
	for ped in all_peds:
		ped.avoid_vec = Vector3.ZERO
		if not ped.is_active or ped.global_position.distance_squared_to(player_pos) > 2025.0:
			continue
		var neighbours: Array = [[player_pos, _player_vel, 0.55]]
		for other in all_peds:
			if other != ped and other.is_active:
				neighbours.append([other.global_position, other._vel, 0.42])
		ped.avoid_vec = _Life.separation(ped.global_position, ped._vel, neighbours, ped.personal_space)
		var pd: float = ped.global_position.distance_to(player_pos)
		var pspd := Vector2(_player_vel.x, _player_vel.z).length()
		if pd < 0.68 and pspd > 1.1:
			if ped.react_bump(player_pos, _player_vel.length()):
				total_bumps += 1
		elif pd < 2.4 and pspd > 3.5:
			ped.react_step_back(player_pos) # PHASE15 people flinch/step aside as hero runs past (was unwired)
	for i in range(all_peds.size()):
		var ped = all_peds[i]
		if not ped.is_active:
			continue
		var d_sq: float = ped.global_position.distance_squared_to(player_pos)
		if d_sq > RECYCLE_RADIUS * RECYCLE_RADIUS:
			_pool.release(ped)
			total_recycles += 1
			continue
		ped.step_movement(delta)
		var far := d_sq > 38.0 * 38.0
		ped.set_anim_lod(far)
		if far and i % AI_SLICE_GROUPS == _slice_index:
			ped.advance_anim(delta * float(AI_SLICE_GROUPS))

	# 2. Time-sliced AI decisions (half the pool per frame)
	_slice_index = (_slice_index + 1) % AI_SLICE_GROUPS
	var slice_dt := delta * float(AI_SLICE_GROUPS)
	for i in range(all_peds.size()):
		if i % AI_SLICE_GROUPS != _slice_index:
			continue
		var ped = all_peds[i]
		if ped.is_active:
			ped.step_ai(slice_dt, _grid, _rng, vehicles, player_pos)

	# 3. Refill up to FPS/district-adaptive target with small stagger
	_spawn_cooldown -= delta
	var fps := Engine.get_frames_per_second()
	var eff_target := mini(active_ped_target, MAX_ACTIVE_PEDESTRIANS)
	if fps > 0.0 and fps < 15.0:
		eff_target = mini(eff_target, 19) # PHASE15: denser in-frame crowd (was 16; far anim LOD already time-sliced)
	if _spawn_cooldown <= 0.0 and _pool.get_active_count() < eff_target:
		_try_spawn_near(player_pos)
		_spawn_cooldown = 0.08

func _fill_initial_pedestrians() -> void:
	var player_pos := _focus_anchor.global_position if is_instance_valid(_focus_anchor) else (_bike.global_position if is_instance_valid(_bike) else Vector3.ZERO)
	for _i in range(mini(active_ped_target, MAX_ACTIVE_PEDESTRIANS)):
		_try_spawn_near(player_pos)

func _try_spawn_near(player_pos: Vector3) -> bool:
	var center := _grid.world_to_cell(player_pos)
	var candidate_cells: Array[CityGridData.CellData] = []
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			var c := _grid.get_cell(center.x + dx, center.y + dz)
			if PedestrianNavigation.is_walkable_cell(c):
				var weight := 1
				if c.district == CityGridData.District.DOWNTOWN or c.district == CityGridData.District.FINANCIAL:
					weight = 3
				elif c.district == CityGridData.District.SUBURBS_COASTAL:
					weight = 2
				for _w in range(weight):
					candidate_cells.append(c)

	if candidate_cells.is_empty():
		return false

	for attempt in range(12):
		var cell: CityGridData.CellData = candidate_cells[_rng.randi() % candidate_cells.size()]
		var seg := PedestrianNavigation.pick_spawn_segment(cell, _grid, _rng)
		if seg.is_empty():
			continue
		var spawn_pos: Vector3 = seg["spawn"]
		var d_sq := spawn_pos.distance_squared_to(player_pos)
		if d_sq < SPAWN_MIN_DIST * SPAWN_MIN_DIST or d_sq > SPAWN_MAX_DIST * SPAWN_MAX_DIST:
			continue
		# PHASE15 density-in-frame: prefer 9-26 m spawns (person
		# >=55 px tall in frame) over 40 m+ specks; late attempts
		# accept far so districts still fill.
		if d_sq > 26.0 * 26.0 and attempt < 10 and _rng.randf() < 0.85: # PHASE15 9-26m in-frame band
			continue
		if _is_too_close_to_other_ped(spawn_pos):
			continue

		var ped = _pool.acquire(cell.district, _rng)
		if ped == null:
			return false
		# Varied natural pace (stroll to brisk), foot-synced by
		# the graph at whatever speed is rolled.
		var spd := _rng.randf_range(1.05, 1.78)
		ped.activate(spawn_pos, seg["target"], spd)
		total_spawns += 1
		return true
	return false

func _is_too_close_to_other_ped(pos: Vector3) -> bool:
	for ped in _pool.get_all():
		if ped.is_active and ped.global_position.distance_squared_to(pos) < 9.0: # PHASE7 3m min spacing (was 4m)
			return true
	return false

func _get_active_vehicles() -> Array:
	if not is_instance_valid(_traffic):
		return []
	if "_pool" in _traffic:
		return _traffic._pool
	return []

func get_active_count() -> int:
	return _pool.get_active_count()

func get_pool_size() -> int:
	return _pool.get_all().size()
