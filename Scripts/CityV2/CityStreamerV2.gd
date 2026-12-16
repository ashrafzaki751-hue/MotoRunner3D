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

# Stutter fix: velocity-aware look-ahead. The load window is centred up to
# LOOKAHEAD_MAX_M ahead of the focus in its direction of travel, so frontier
# cells in the travel direction start building ~2 s earlier. Unload decisions
# keep using the TRUE focus position (hysteresis unchanged), and the load
# radius itself is unchanged — no view distance or content is reduced.
const LOOKAHEAD_SECONDS: float = 3.5 # polish2 item4: staged builds need more runway
const LOOKAHEAD_MAX_M: float = 130.0
const LOOKAHEAD_MIN_SPEED: float = 3.0
# Polish2 item4: one staged cell-build job at a time (detached until
# complete), advanced ONE phase per update_streaming call during play.
var _build_job: Dictionary = {}
var _build_key := Vector2i(-1, -1)
# Phase 4 WS-C: time hysteresis. The spatial unload ring (radius 3 vs
# load 2) retained up to 24 extra cells (49 vs 25) indefinitely after a
# drive — parked cars/buildings in that ring were the largest single
# route-retention block. Cells outside BOTH the true load window and
# the look-ahead load window are now freed after a grace period, so
# brief boundary crossings still do not thrash, but a driven-through
# district releases within seconds instead of staying resident.
# Phase 6 WS-C: 8000 -> 3500. At 8 s a driven-through district's ring
# cells were still resident when the corniche peak was measured
# seconds after arrival; 3.5 s still absorbs boundary crossings and
# U-turns (spatial hysteresis ring unchanged) while releasing the
# previous district inside the arrival window. No load radius or
# view distance change, so nothing visible pops earlier.
const OUTSIDE_GRACE_MSEC: int = 3500
var _outside_since: Dictionary = {} # Vector2i -> msec first seen outside
var _prev_focus_pos: Vector3 = Vector3.ZERO
var _focus_vel: Vector3 = Vector3.ZERO
var _last_update_msec: int = -1

func _track_focus_velocity(world_pos: Vector3) -> void:
	var now := Time.get_ticks_msec()
	if _last_update_msec >= 0:
		var dt := float(now - _last_update_msec) / 1000.0
		if dt > 0.001 and dt < 1.0:
			var inst := (world_pos - _prev_focus_pos) / dt
			inst.y = 0.0
			if inst.length() > 120.0:
				_focus_vel = Vector3.ZERO # teleport / discontinuity: no look-ahead
			else:
				_focus_vel = _focus_vel.lerp(inst, 0.3)
		elif dt >= 1.0:
			_focus_vel = Vector3.ZERO
	_prev_focus_pos = world_pos
	_last_update_msec = now

func _lookahead_center(world_pos: Vector3) -> Vector2i:
	if _focus_vel.length() >= LOOKAHEAD_MIN_SPEED:
		var shift := _focus_vel * LOOKAHEAD_SECONDS
		if shift.length() > LOOKAHEAD_MAX_M:
			shift = shift.normalized() * LOOKAHEAD_MAX_M
		return grid_data.world_to_cell(world_pos + shift)
	return grid_data.world_to_cell(world_pos)

func initialize(p_grid: CityGridData = null, p_builder: CityCellBuilder = null) -> void:
	grid_data = p_grid if p_grid != null else CityGridData.new()
	cell_builder = p_builder if p_builder != null else CityCellBuilder.new()
	cell_builder.ensure_initialized()

func update_streaming(world_pos: Vector3, build_budget: int = -1) -> void:
	if grid_data == null or cell_builder == null:
		initialize()

	_track_focus_velocity(world_pos)
	var center := grid_data.world_to_cell(world_pos)
	var load_center := _lookahead_center(world_pos)
	var budget := max_builds_per_frame if build_budget < 0 else build_budget

	# 1. Unload cells outside unload_radius (TRUE centre), plus
	# Phase 4 WS-C grace expiry for ring cells outside both load
	# windows (true + look-ahead) for OUTSIDE_GRACE_MSEC.
	var to_unload: Array[Vector2i] = []
	var now_ms := Time.get_ticks_msec()
	for key in active_cells.keys():
		var k: Vector2i = key
		var dist := maxi(absi(k.x - center.x), absi(k.y - center.y))
		if dist > unload_radius:
			to_unload.append(k)
			_outside_since.erase(k)
			continue
		var dist_la := maxi(absi(k.x - load_center.x), absi(k.y - load_center.y))
		if dist > load_radius and dist_la > load_radius:
			if not _outside_since.has(k):
				_outside_since[k] = now_ms
			elif now_ms - int(_outside_since[k]) >= OUTSIDE_GRACE_MSEC:
				to_unload.append(k)
				_outside_since.erase(k)
		else:
			_outside_since.erase(k)

	for k in to_unload:
		var node: Node3D = active_cells[k]
		active_cells.erase(k)
		if is_instance_valid(node):
			node.queue_free()
		total_unloaded_events += 1

	# 2. Gather missing cells inside load_radius around the LOOK-AHEAD centre,
	# sorted closest-first
	var missing: Array = []
	for dx in range(-load_radius, load_radius + 1):
		for dz in range(-load_radius, load_radius + 1):
			var gx := load_center.x + dx
			var gz := load_center.y + dz
			if gx < 0 or gx >= CityGridData.GRID_SIZE or gz < 0 or gz >= CityGridData.GRID_SIZE:
				continue
			var key := Vector2i(gx, gz)
			if active_cells.has(key):
				continue
			missing.append({"key": key, "dist_sq": dx * dx + dz * dz})

	missing.sort_custom(func(a, b): return a["dist_sq"] < b["dist_sq"])

	# Polish2 item4: staged builds. Forced budget (>=25, harnesses /
	# finish_startup_now) completes everything synchronously as before.
	# Otherwise advance the current job by ONE phase per call, so a heavy
	# cell (Atlanta/downtown first-touch) spreads over ~6 frames instead
	# of one 100-300 ms hitch. The cell enters the tree only when done.
	if build_budget >= 25:
		_discard_job()
		for item in missing:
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
		return
	if missing.is_empty():
		_discard_job()
		return
	var want: Vector2i = missing[0]["key"]
	if _build_job.is_empty() or _build_key != want:
		# Keep an in-progress job only if its cell is still wanted;
		# otherwise drop it (player turned away) and start the nearest.
		var still_wanted := false
		for item in missing:
			if item["key"] == _build_key:
				still_wanted = true
				break
		if _build_job.is_empty() or not still_wanted:
			_discard_job()
			var c0 := grid_data.get_cell(want.x, want.y)
			if c0 == null:
				return
			_build_job = cell_builder.begin_cell_build(c0, grid_data.cell_to_world_center(want.x, want.y), grid_data)
			_build_key = want
	# Step phases within a small per-frame budget (cheap phases batch,
	# one expensive phase still bounds the frame).
	var _t0 := Time.get_ticks_usec()
	var _done := false
	while not _done:
		_done = cell_builder.step_cell_build(_build_job)
		if float(Time.get_ticks_usec() - _t0) / 1000.0 >= 6.0:
			break
	if _done:
		var node: Node3D = _build_job["root"]
		if node != null and not active_cells.has(_build_key):
			add_child(node)
			active_cells[_build_key] = node
			total_loaded_events += 1
		elif node != null:
			node.free()
		_build_job = {}
		_build_key = Vector2i(-1, -1)

func _discard_job() -> void:
	if not _build_job.is_empty():
		var node: Node3D = _build_job.get("root", null)
		if node != null and is_instance_valid(node) and not node.is_inside_tree():
			node.free()
	_build_job = {}
	_build_key = Vector2i(-1, -1)

## 0..1 progress of the in-flight staged cell (boot progress bar).
func build_job_progress() -> float:
	if _build_job.is_empty():
		return 1.0
	return clampf(float(int(_build_job.get("phase", 0))) / 6.0, 0.0, 1.0)

func clear_all_cells() -> void:
	_discard_job()
	for key in active_cells.keys():
		var node: Node3D = active_cells[key]
		if is_instance_valid(node):
			node.queue_free()
	active_cells.clear()
	_outside_since.clear()

func verify_no_duplicates() -> bool:
	var seen := {}
	for child in get_children():
		if seen.has(child.name):
			return false
		seen[child.name] = true
	return seen.size() == active_cells.size()
