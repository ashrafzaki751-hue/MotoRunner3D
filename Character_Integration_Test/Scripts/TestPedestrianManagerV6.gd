extends Node3D

## Isolated test manager for Task06 using RealisticPedestrianController (extending PedestrianController)
## with CHR-M02.glb and CHR-C04.glb, compatible with TrafficManagerV4.

const RealisticPedScript := preload("res://Character_Integration_Test/Scripts/RealisticPedestrianController.gd")

const MAX_ACTIVE_PEDESTRIANS: int = 8
const SPAWN_MIN_DIST: float = 16.0
const SPAWN_MAX_DIST: float = 85.0
const RECYCLE_RADIUS: float = 92.0
const AI_SLICE_GROUPS: int = 2

@export var streamer_path: NodePath = NodePath("../CityStreamerV2")
@export var bike_path: NodePath = NodePath("../BikeV2")
@export var traffic_path: NodePath = NodePath("../TrafficManagerV4")

class PoolWrapper extends RefCounted:
	var items: Array = []
	func get_all() -> Array:
		return items

var _streamer = null
var _bike: Node3D = null
var _traffic = null
var _grid: CityGridData = null
var _pool: PoolWrapper = PoolWrapper.new()
var _rng := RandomNumberGenerator.new()
var _slice_index: int = 0
var _spawn_cooldown: float = 0.0

var total_spawns: int = 0
var total_recycles: int = 0

func _ready() -> void:
	_rng.seed = 202611286
	_streamer = get_node_or_null(streamer_path)
	_bike = get_node_or_null(bike_path)
	_traffic = get_node_or_null(traffic_path)
	_grid = _streamer.grid_data if (_streamer and _streamer.grid_data) else CityGridData.new()

	var m02_sc: PackedScene = load("res://Character_Integration_Test/Models/CHR-M02.glb")
	var c04_sc: PackedScene = load("res://Character_Integration_Test/Models/CHR-C04.glb")

	for i in range(MAX_ACTIVE_PEDESTRIANS):
		var ped = RealisticPedScript.new()
		ped.name = "RealisticPed_%d" % i
		ped.ped_id = i
		add_child(ped)
		ped.setup_realistic_model(m02_sc if (i % 2 == 0) else c04_sc)
		ped.deactivate()
		_pool.items.append(ped)

	var ppos := _bike.global_position if is_instance_valid(_bike) else Vector3(-350, 0, -350)
	for _i in range(MAX_ACTIVE_PEDESTRIANS):
		_try_spawn_near(ppos)

func _process(delta: float) -> void:
	if _streamer and _streamer.grid_data and _grid != _streamer.grid_data:
		_grid = _streamer.grid_data
	var ppos := _bike.global_position if is_instance_valid(_bike) else Vector3(-350, 0, -350)
	var vehicles: Array = _traffic._pool if (is_instance_valid(_traffic) and "_pool" in _traffic) else []

	for ped in _pool.items:
		if not ped.is_active:
			continue
		if ped.global_position.distance_squared_to(ppos) > RECYCLE_RADIUS * RECYCLE_RADIUS:
			ped.deactivate()
			total_recycles += 1
			continue
		ped.step_movement(delta)

	_slice_index = (_slice_index + 1) % AI_SLICE_GROUPS
	var slice_dt := delta * float(AI_SLICE_GROUPS)
	for i in range(_pool.items.size()):
		if i % AI_SLICE_GROUPS == _slice_index and _pool.items[i].is_active:
			_pool.items[i].step_ai(slice_dt, _grid, _rng, vehicles, ppos)

	_spawn_cooldown -= delta
	if _spawn_cooldown <= 0.0 and get_active_count() < MAX_ACTIVE_PEDESTRIANS:
		_try_spawn_near(ppos)
		_spawn_cooldown = 0.12

func _try_spawn_near(player_pos: Vector3) -> bool:
	var center := _grid.world_to_cell(player_pos)
	var cells: Array[CityGridData.CellData] = []
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var c := _grid.get_cell(center.x + dx, center.y + dz)
			if PedestrianNavigation.is_walkable_cell(c):
				cells.append(c)
	if cells.is_empty():
		return false
	for _a in range(12):
		var c: CityGridData.CellData = cells[_rng.randi() % cells.size()]
		var seg := PedestrianNavigation.pick_spawn_segment(c, _grid, _rng)
		if seg.is_empty():
			continue
		var sp: Vector3 = seg["spawn"]
		var d2 := sp.distance_squared_to(player_pos)
		if d2 < SPAWN_MIN_DIST * SPAWN_MIN_DIST or d2 > SPAWN_MAX_DIST * SPAWN_MAX_DIST:
			continue
		if _is_too_close_to_other(sp):
			continue
		for ped in _pool.items:
			if not ped.is_active:
				ped.activate(sp, seg["target"], _rng.randf_range(1.25, 1.65))
				total_spawns += 1
				return true
	return false

func _is_too_close_to_other(pos: Vector3) -> bool:
	for p in _pool.items:
		if p.is_active and p.global_position.distance_squared_to(pos) < 16.0:
			return true
	return false

func get_active_count() -> int:
	var c := 0
	for p in _pool.items:
		if p.is_active:
			c += 1
	return c

func get_pool_size() -> int:
	return _pool.items.size()
