class_name CityStreamerV2
extends Node3D

## Dynamic 100x100m cell streamer for CityGen v2 (20x20 = 400 cells, 2000x2000m).
## Keeps only a local window around the camera/player loaded, with hysteresis and per-frame build budgeting.

@export var load_radius: int = 2        # 5x5 = 25 cells (500x500m)
@export var unload_radius: int = 3      # Hysteresis ring to prevent boundary thrashing
@export var max_builds_per_frame: int = 1
@export var max_build_ms_per_frame: float = 10.0

var grid_data: CityGridData
var cell_builder: CityCellBuilder
var active_cells: Dictionary = {} # Vector2i -> Node3D
var total_loaded_events: int = 0
var total_unloaded_events: int = 0
var duplicate_blocked: int = 0

func initialize(p_grid: CityGridData = null, p_builder: CityCellBuilder = null) -> void:
	grid_data = p_grid if p_grid != null else CityGridData.new()
	cell_builder = p_builder if p_builder != null else CityCellBuilder.new()
	cell_builder.ensure_initialized()

func update_streaming(world_pos: Vector3, build_budget: int = -1) -> void:
	if grid_data == null or cell_builder == null:
		initialize()

	var center := grid_data.world_to_cell(world_pos)
	var budget := max_builds_per_frame if build_budget < 0 else build_budget

	# 1. Unload cells outside unload_radius
	var to_unload: Array[Vector2i] = []
	for key in active_cells.keys():
		var k: Vector2i = key
		var dist := maxi(absi(k.x - center.x), absi(k.y - center.y))
		if dist > unload_radius:
			to_unload.append(k)

	for k in to_unload:
		var node: Node3D = active_cells[k]
		active_cells.erase(k)
		if is_instance_valid(node):
			node.queue_free()
		total_unloaded_events += 1

	# 2. Gather missing cells inside load_radius, sorted closest-first
	var missing: Array = []
	for dx in range(-load_radius, load_radius + 1):
		for dz in range(-load_radius, load_radius + 1):
			var gx := center.x + dx
			var gz := center.y + dz
			if gx < 0 or gx >= CityGridData.GRID_SIZE or gz < 0 or gz >= CityGridData.GRID_SIZE:
				continue
			var key := Vector2i(gx, gz)
			if active_cells.has(key):
				continue
			missing.append({"key": key, "dist_sq": dx * dx + dz * dz})

	missing.sort_custom(func(a, b): return a["dist_sq"] < b["dist_sq"])

	var built := 0
	var t0 := Time.get_ticks_usec()
	for item in missing:
		if built >= budget:
			break
		if build_budget < 0 and built > 0 and ((Time.get_ticks_usec() - t0) / 1000.0) >= max_build_ms_per_frame:
			break
		var k: Vector2i = item["key"]
		if active_cells.has(k):
			duplicate_blocked += 1
			continue
		var c := grid_data.get_cell(k.x, k.y)
		if c == null:
			continue
		var node := cell_builder.build_cell(c, grid_data.cell_to_world_center(k.x, k.y), grid_data)
		add_child(node)
		active_cells[k] = node
		total_loaded_events += 1
		built += 1

func clear_all_cells() -> void:
	for key in active_cells.keys():
		var node: Node3D = active_cells[key]
		if is_instance_valid(node):
			node.queue_free()
	active_cells.clear()

func verify_no_duplicates() -> bool:
	var seen := {}
	for child in get_children():
		if seen.has(child.name):
			return false
		seen[child.name] = true
	return seen.size() == active_cells.size()
