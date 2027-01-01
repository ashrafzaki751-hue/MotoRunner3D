class_name CityStreamerV2
extends Node3D

## Dynamic 100x100m cell streamer for CityGen v2 (20x20 = 400 cells, 2000x2000m).
## Keeps only a local window around the camera/player loaded, with hysteresis and per-frame build budgeting.
##
## Perf WS-A (2026-12-16, HD620 lag): the per-frame build budget is
## now adaptive to measured frame time. The old fixed 6 ms phase
## batch was added on top of frames that were already 30-50 ms on a
## weak iGPU, deepening every hitch. Now: long frame -> tiny or zero
## build budget for look-ahead-only cells (they have ~2 s of runway),
## a minimal one-phase budget for cells inside the true load window
## (never leave a hole under the player), at most 3 phases and never
## a second expensive phase in one frame, completed-cell integration
## (add_child) deferred to its own frame when the final phase was
## expensive, and cell unloads spread 1-4 per frame instead of a
## whole ring queue_free()ing into one idle frame. Load/unload
## radius and content are unchanged — no visual radius is given up.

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
# Perf WS-A diagnostics (read by harnesses / perf reports).
var last_build_budget_ms: float = 0.0
var last_phase_ms: float = 0.0
var frame_ms_ema: float = 16.7
var build_skips: int = 0        # frames a look-ahead build was deferred
var deferred_integrations: int = 0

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
# Perf WS-A: a finished cell waiting for its own integration frame,
# and eligible unloads waiting to be spread across frames.
var _pending_node: Node3D = null
var _pending_key := Vector2i(-1, -1)
var _unload_queue: Array[Vector2i] = []
var _last_process_frame: int = -1
var _last_frame_call_msec: int = -1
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
const OUTSIDE_GRACE_MSEC: int = 1200 # Phase 4: trailing ring releases sooner (behind player, invisible) # PROF22 wsC was 3500: ring cells release inside transition window
var _outside_since: Dictionary = {} # Vector2i -> msec first seen outside
var _prev_focus_pos: Vector3 = Vector3.ZERO
var _focus_vel: Vector3 = Vector3.ZERO
var _last_update_msec: int = -1

## Perf WS-A pure budget table (harness-testable): build ms allowed
## this frame given the measured frame time. `urgent` = the cell is
## inside the TRUE load window (a hole there is visible now);
## look-ahead-only cells get zero on long frames and catch up when
## the frame recovers — the look-ahead runway absorbs the delay.
static func adaptive_build_budget_ms(frame_ms: float, urgent: bool,
		export_cap_ms: float) -> float:
	var b: float
	if frame_ms <= 17.0:
		b = 6.0
	elif frame_ms <= 22.0:
		b = 4.5
	elif frame_ms <= 28.0:
		b = 3.0
	elif frame_ms <= 36.0:
		b = 2.0 if urgent else 1.2
	elif frame_ms <= 50.0:
		b = 1.5 if urgent else 0.0
	else:
		b = 1.2 if urgent else 0.0
	return minf(b, maxf(export_cap_ms, 0.0))

## Unloads freed per frame at a given frame time: freeing a built
## cell (meshes, colliders, physics bodies) is itself a hitch source.
static func adaptive_unload_count(frame_ms: float) -> int:
	if frame_ms <= 17.0:
		return 4
	if frame_ms <= 28.0:
		return 2
	return 1

func _note_frame_time() -> void:
	# update_streaming is called once per rendered frame in play, but
	# the boot loop pumps it several times inside one frame. Only a
	# new process frame yields a real frame duration.
	var pf := Engine.get_process_frames()
	if pf == _last_process_frame:
		return
	_last_process_frame = pf
	var now := Time.get_ticks_msec()
	if _last_frame_call_msec >= 0:
		var dt := float(now - _last_frame_call_msec)
		if dt > 0.0 and dt < 250.0:
			frame_ms_ema = lerpf(frame_ms_ema, dt, 0.35)
	_last_frame_call_msec = now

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

func _cheb(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))

func _discard_pending() -> void:
	if _pending_node != null and is_instance_valid(_pending_node) \
			and not _pending_node.is_inside_tree():
		_pending_node.free()
	_pending_node = null
	_pending_key = Vector2i(-1, -1)

## Integrate the deferred finished cell if it is still wanted.
## Returns true when integration consumed this call's heavy slot.
func _integrate_pending(center: Vector2i, load_center: Vector2i) -> bool:
	if _pending_node == null:
		return false
	if active_cells.has(_pending_key) \
			or (_cheb(_pending_key, center) > unload_radius \
				and _cheb(_pending_key, load_center) > load_radius):
		_discard_pending() # player left; do not resurrect it
		return false
	add_child(_pending_node)
	active_cells[_pending_key] = _pending_node
	total_loaded_events += 1
	_pending_node = null
	_pending_key = Vector2i(-1, -1)
	return true

func update_streaming(world_pos: Vector3, build_budget: int = -1) -> void:
	if grid_data == null or cell_builder == null:
		initialize()

	_note_frame_time()
	_track_focus_velocity(world_pos)
	var center := grid_data.world_to_cell(world_pos)
	var load_center := _lookahead_center(world_pos)
	var budget := max_builds_per_frame if build_budget < 0 else build_budget
	var forced := build_budget >= 25

	# 1. Unload cells outside unload_radius (TRUE centre), plus
	# Phase 4 WS-C grace expiry for ring cells outside both load
	# windows (true + look-ahead) for OUTSIDE_GRACE_MSEC.
	# Perf WS-A: eligible cells join a queue freed a few per frame
	# (farthest first); a queued cell that becomes wanted again is
	# reprieved. Forced/teleport calls still free everything now.
	var now_ms := Time.get_ticks_msec()
	for key in active_cells.keys():
		var k: Vector2i = key
		var dist := _cheb(k, center)
		if dist > unload_radius:
			if not _unload_queue.has(k):
				_unload_queue.append(k)
			_outside_since.erase(k)
			continue
		var dist_la := _cheb(k, load_center)
		if dist > load_radius and dist_la > load_radius:
			if not _outside_since.has(k):
				_outside_since[k] = now_ms
			elif now_ms - int(_outside_since[k]) >= OUTSIDE_GRACE_MSEC:
				if not _unload_queue.has(k):
					_unload_queue.append(k)
				_outside_since.erase(k)
		else:
			_outside_since.erase(k)
			_unload_queue.erase(k) # wanted again: reprieve
	_unload_queue.sort_custom(func(a, b):
		return _cheb(a, center) > _cheb(b, center))
	var unload_n := _unload_queue.size() if forced \
		else mini(adaptive_unload_count(frame_ms_ema), _unload_queue.size())
	for i in unload_n:
		var k: Vector2i = _unload_queue.pop_front()
		if not active_cells.has(k):
			continue
		var node: Node3D = active_cells[k]
		active_cells.erase(k)
		if is_instance_valid(node):
			node.queue_free()
		total_unloaded_events += 1

	# 2. Gather missing cells inside load_radius around the LOOK-AHEAD
	# centre. Perf WS-A priority: nearest to the TRUE player first
	# (a hole beside the player beats a frontier cell), look-ahead
	# distance breaks ties toward the direction of travel.
	var missing: Array = []
	for dx in range(-load_radius, load_radius + 1):
		for dz in range(-load_radius, load_radius + 1):
			var gx := load_center.x + dx
			var gz := load_center.y + dz
			if gx < 0 or gx >= CityGridData.GRID_SIZE or gz < 0 or gz >= CityGridData.GRID_SIZE:
				continue
			var key := Vector2i(gx, gz)
			if active_cells.has(key) or key == _pending_key:
				continue
			var tx := gx - center.x
			var tz := gz - center.y
			var true_sq := tx * tx + tz * tz
			var la_sq := dx * dx + dz * dz
			missing.append({"key": key, "dist_sq": la_sq,
				"true_sq": true_sq, "score": true_sq * 2 + la_sq,
				"urgent": _cheb(key, center) <= load_radius})

	missing.sort_custom(func(a, b):
		if a["score"] != b["score"]:
			return a["score"] < b["score"]
		return a["dist_sq"] < b["dist_sq"])

	# Polish2 item4: staged builds. Forced budget (>=25, harnesses /
	# finish_startup_now / teleport) completes everything
	# synchronously as before.
	if forced:
		_discard_job()
		_integrate_pending(center, load_center)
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
	# Perf WS-A: a deferred integration is this frame's heavy op.
	# (The boot loop pumps update_streaming repeatedly per frame, so
	# boot progress is unaffected; in play it costs one frame.)
	if _integrate_pending(center, load_center):
		return
	if missing.is_empty():
		_discard_job()
		return
	var want: Vector2i = missing[0]["key"]
	var urgent := bool(missing[0]["urgent"])
	# Adaptive budget: on an already-long frame, look-ahead-only
	# builds wait; urgent cells keep a minimal one-phase allowance.
	last_build_budget_ms = adaptive_build_budget_ms(frame_ms_ema,
		urgent, max_build_ms_per_frame)
	if last_build_budget_ms <= 0.0:
		build_skips += 1
		return
	if _build_job.is_empty() or _build_key != want:
		# Keep an in-progress job only if its cell is still wanted;
		# otherwise drop it (player turned away) and start the nearest.
		# Perf WS-A: also preempt a barely-started far job when a
		# cell beside the player is missing.
		var still_wanted := false
		for item in missing:
			if item["key"] == _build_key:
				still_wanted = true
				break
		var preempt := still_wanted and _cheb(want, center) <= 1 \
			and _cheb(_build_key, center) > load_radius \
			and int(_build_job.get("phase", 0)) <= 2
		if _build_job.is_empty() or not still_wanted or preempt:
			_discard_job()
			var c0 := grid_data.get_cell(want.x, want.y)
			if c0 == null:
				return
			_build_job = cell_builder.begin_cell_build(c0, grid_data.cell_to_world_center(want.x, want.y), grid_data)
			_build_key = want
		else:
			urgent = _cheb(_build_key, center) <= load_radius
			last_build_budget_ms = adaptive_build_budget_ms(
				frame_ms_ema, urgent, max_build_ms_per_frame)
			if last_build_budget_ms <= 0.0:
				build_skips += 1
				return
	# Step phases within the adaptive budget: cheap phases batch
	# (max 3), one expensive phase ends the frame, and no new phase
	# starts once over half the budget is spent.
	var _t0 := Time.get_ticks_usec()
	var _done := false
	var phases := 0
	while not _done and phases < 3:
		var _p0 := Time.get_ticks_usec()
		_done = cell_builder.step_cell_build(_build_job)
		phases += 1
		last_phase_ms = float(Time.get_ticks_usec() - _p0) / 1000.0
		var elapsed := float(Time.get_ticks_usec() - _t0) / 1000.0
		if last_phase_ms >= 3.5 or elapsed >= last_build_budget_ms:
			break
		if phases >= 1 and elapsed >= last_build_budget_ms * 0.55:
			break
	if _done:
		var node: Node3D = _build_job["root"]
		var elapsed_ms := float(Time.get_ticks_usec() - _t0) / 1000.0
		_build_job = {}
		var done_key := _build_key
		_build_key = Vector2i(-1, -1)
		if node == null:
			return
		if active_cells.has(done_key):
			node.free()
			return
		# Integrate now only when this frame stayed cheap; otherwise
		# add_child (tree entry, physics registration) gets its own
		# frame instead of stacking on the final build phase.
		if last_phase_ms > 3.0 or elapsed_ms > last_build_budget_ms \
				or frame_ms_ema > 28.0:
			_pending_node = node
			_pending_key = done_key
			deferred_integrations += 1
		else:
			add_child(node)
			active_cells[done_key] = node
			total_loaded_events += 1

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
	_discard_pending()
	_unload_queue.clear()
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
