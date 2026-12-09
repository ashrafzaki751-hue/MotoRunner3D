extends Node

## AUTOMATIC HANG DIAGNOSTIC (temporary — not gameplay code).
## Added by ONE hook line at the end of CoastalTestRoot._ready().
## To REMOVE entirely: delete this file and that one hook line
## (tagged HANG_DIAG_HOOK). Nothing else references it.
##
## Why: Ashraf's car-mode hang ("اللعبه بتهنج لما اركب عربيه") persists on
## his Vulkan / Intel HD 620 machine (~42 FPS) across seven fix rounds,
## while every local harness runs llvmpipe at 1-6 FPS in --script mode
## without parts of the full game stack — the culprit is only observable
## on HIS machine. The round-4 F8 logger never produced data because it
## needed a keypress at the right moment. This logger needs ZERO input:
##   - samples every frame: mode (ON_FOOT/ON_BIKE/ON_CAR), frame ms,
##     player position + cell, speed; at 1 Hz: Engine FPS, physics ms,
##     RenderingServer draw calls + primitives, traffic active count,
##     density scaler target + scale events, ped count, streamer cells
##   - keeps per-mode aggregates (avg / p95 / p99 / max, % of frames
##     over 33 / 50 / 100 ms, avg draw calls)
##   - event ring buffer (last 40): frames > 50 ms with a state
##     snapshot, player-car position jumps > 2 m in one physics tick,
##     player-car visibility toggles, car enter/exit with model name
##   - AUTOMATICALLY appends a compact summary block to
##     user://hang_report.txt AND prints it to the Output console:
##     on car exit ("=== HANG REPORT (car session) ===") and every
##     60 s of play ("=== HANG REPORT (periodic) ===")
## On Windows the file lands in:
##   %APPDATA%\Godot\app_userdata\MotoRunner3D (4.3)\hang_report.txt
## Sampling cost: a handful of float ops + one ring write per frame;
## strings are built only for events / worst-frame candidates / flushes.

const FILE_PATH := "user://hang_report.txt"
const RING_CAP := 16384
const EVENT_CAP := 40
const WORST_CAP := 10
const FLUSH_PERIOD := 60.0
const SLOW_FRAME_MS := 50.0
const JUMP_METERS := 2.0

const MODE_NAMES := ["ON_FOOT", "ON_BIKE", "ON_CAR", "OTHER"]
const M_FOOT := 0
const M_BIKE := 1
const M_CAR := 2
const M_OTHER := 3

var _root_node: Node = null
var _hero_state: Node = null
var _hero: Node3D = null
var _bike: Node3D = null
var _traffic_mgr: Node = null
var _ped_mgr: Node = null
var _streamer: Node = null
var _refs_ready := false

var _play_t := 0.0
var _since_flush := 0.0
var _since_1hz := 0.0
var _last_usec := -1

var _mode := M_FOOT
var _focus_pos := Vector3.ZERO
var _cell := Vector2i.ZERO
var _speed := 0.0

# 1 Hz cached values (reused by event snapshots — no extra engine calls)
var _c_fps := 0
var _c_draws := 0
var _c_prims := 0
var _c_phys_ms := 0.0
var _c_traffic := -1
var _c_scaler := -1
var _c_density_ev := -1
var _c_peds := -1
var _c_cells := -1

# per-mode aggregates, indexed by mode
var _frames: Array = [0, 0, 0, 0]
var _sum_ms: Array = [0.0, 0.0, 0.0, 0.0]
var _gt33: Array = [0, 0, 0, 0]
var _gt50: Array = [0, 0, 0, 0]
var _gt100: Array = [0, 0, 0, 0]
var _max_ms: Array = [0.0, 0.0, 0.0, 0.0]
var _rings: Array = [] # per-mode PackedFloat32Array
var _ring_pos: Array = [0, 0, 0, 0]
var _ring_n: Array = [0, 0, 0, 0]
var _dc_sum: Array = [0.0, 0.0, 0.0, 0.0]
var _dc_n: Array = [0, 0, 0, 0]
var _phys_sum: Array = [0.0, 0.0, 0.0, 0.0]
var _phys_n: Array = [0, 0, 0, 0]
var _fps_sum: Array = [0.0, 0.0, 0.0, 0.0]
var _fps_n: Array = [0, 0, 0, 0]

var _events: Array = [] # String, ring of EVENT_CAP
var _worst_car: Array = [] # [ms: float, snapshot: String], desc by ms

# player-car tracking (physics ticks)
var _tracked_car: Node3D = null
var _last_car_pos := Vector3.ZERO
var _last_car_vis := true
var _car_session_open := false

func _init() -> void:
	name = "HangDiagLogger"

func _ready() -> void:
	for i in range(4):
		var r := PackedFloat32Array()
		r.resize(RING_CAP)
		_rings.append(r)
	# Truncate the report at session start, leave a session header.
	var f := FileAccess.open(FILE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_line("##### HANG DIAG SESSION %s #####" % Time.get_datetime_string_from_system())
		f.close()
	set_process(true)
	set_physics_process(true)

func _resolve_refs() -> void:
	_root_node = get_parent()
	if _root_node == null:
		return
	_hero_state = _root_node.get("hero_state")
	_hero = _root_node.get("hero")
	_bike = _root_node.get("bike")
	_traffic_mgr = _root_node.get("traffic_mgr")
	_ped_mgr = _root_node.get("ped_mgr")
	_streamer = _root_node.get("streamer")
	_refs_ready = _hero_state != null

func _mode_for_state(state: int) -> int:
	match state:
		0:
			return M_FOOT
		1:
			return M_BIKE
		2:
			return M_CAR
		_:
			return M_OTHER

func _cell_of(pos: Vector3) -> Vector2i:
	return Vector2i(
		clampi(int(floor(pos.x / 100.0 + 10.0)), 0, 19),
		clampi(int(floor(pos.z / 100.0 + 10.0)), 0, 19))

func _active_car() -> Node3D:
	if _hero_state == null:
		return null
	var c = _hero_state.get("active_car")
	return c if is_instance_valid(c) else null

func _event(text: String) -> void:
	_events.append("[t=%6.1fs] %s" % [_play_t, text])
	if _events.size() > EVENT_CAP:
		_events.remove_at(0)

func _snapshot() -> String:
	return "mode=%s cell=(%d,%d) speed=%.1f traffic=%d scaler=%d density_ev=%d cells=%d draws=%d prims=%d fps=%d" % [
		MODE_NAMES[_mode], _cell.x, _cell.y, _speed,
		_c_traffic, _c_scaler, _c_density_ev, _c_cells,
		_c_draws, _c_prims, _c_fps]

func _sample_1hz() -> void:
	_c_fps = Engine.get_frames_per_second()
	_c_draws = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	_c_prims = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	_c_phys_ms = Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	if _traffic_mgr != null and is_instance_valid(_traffic_mgr):
		if _traffic_mgr.has_method("get_active_count"):
			_c_traffic = int(_traffic_mgr.call("get_active_count"))
		_c_scaler = int(_traffic_mgr.get("_active_target"))
		_c_density_ev = int(_traffic_mgr.get("density_scale_events"))
	if _ped_mgr != null and is_instance_valid(_ped_mgr) and _ped_mgr.has_method("get_active_count"):
		_c_peds = int(_ped_mgr.call("get_active_count"))
	if _streamer != null and is_instance_valid(_streamer):
		var ac = _streamer.get("active_cells")
		if ac is Dictionary:
			_c_cells = int(ac.size())
	_dc_sum[_mode] += float(_c_draws)
	_dc_n[_mode] += 1
	_phys_sum[_mode] += _c_phys_ms
	_phys_n[_mode] += 1
	_fps_sum[_mode] += float(_c_fps)
	_fps_n[_mode] += 1

func _process(delta: float) -> void:
	if not _refs_ready:
		_resolve_refs()
		if not _refs_ready:
			return
	_play_t += delta
	_since_flush += delta
	_since_1hz += delta

	var now := Time.get_ticks_usec()
	var frame_ms := 0.0
	if _last_usec >= 0:
		frame_ms = float(now - _last_usec) / 1000.0
	_last_usec = now

	var state := int(_hero_state.get("state"))
	var new_mode := _mode_for_state(state)
	if new_mode != _mode:
		if _mode == M_CAR:
			_event("CAR EXIT -> %s" % MODE_NAMES[new_mode])
			_car_session_open = false
			flush("car session")
		_mode = new_mode
		if _mode == M_CAR:
			var car := _active_car()
			var desc := "?"
			if car != null:
				desc = "%s/%s" % [String(car.get("vehicle_display_name")), String(car.get("vehicle_category"))]
			_event("CAR ENTER %s" % desc)
			_car_session_open = true

	# focus position + speed for this frame
	var car_now := _active_car() if _mode == M_CAR else null
	if _mode == M_CAR and car_now != null:
		_focus_pos = car_now.global_position
		_speed = absf(float(car_now.get("current_speed")))
	elif _mode == M_BIKE and _bike != null and is_instance_valid(_bike):
		_focus_pos = _bike.global_position
		_speed = absf(float(_bike.get("current_speed")))
	elif _hero != null and is_instance_valid(_hero):
		_focus_pos = _hero.global_position
		var hv = _hero.get("velocity")
		_speed = (hv as Vector3).length() if hv is Vector3 else 0.0
	_cell = _cell_of(_focus_pos)

	if frame_ms > 0.0:
		_frames[_mode] += 1
		_sum_ms[_mode] += frame_ms
		if frame_ms > _max_ms[_mode]:
			_max_ms[_mode] = frame_ms
		if frame_ms > 33.0:
			_gt33[_mode] += 1
			if frame_ms > 50.0:
				_gt50[_mode] += 1
				if frame_ms > 100.0:
					_gt100[_mode] += 1
		var ring: PackedFloat32Array = _rings[_mode]
		ring[_ring_pos[_mode]] = frame_ms
		_ring_pos[_mode] = (_ring_pos[_mode] + 1) % RING_CAP
		if _ring_n[_mode] < RING_CAP:
			_ring_n[_mode] += 1
		if frame_ms > SLOW_FRAME_MS:
			_event("SLOW FRAME %.1f ms | %s" % [frame_ms, _snapshot()])
		if _mode == M_CAR:
			_consider_worst(frame_ms)

	if _since_1hz >= 1.0:
		_since_1hz = 0.0
		_sample_1hz()

	if _since_flush >= FLUSH_PERIOD:
		_since_flush = 0.0
		flush("periodic")

func _consider_worst(frame_ms: float) -> void:
	if _worst_car.size() >= WORST_CAP and frame_ms <= float(_worst_car[WORST_CAP - 1][0]):
		return
	_worst_car.append([frame_ms, _snapshot()])
	_worst_car.sort_custom(func(a, b): return float(a[0]) > float(b[0]))
	if _worst_car.size() > WORST_CAP:
		_worst_car.resize(WORST_CAP)

func _physics_process(_delta: float) -> void:
	if not _refs_ready or _hero_state == null:
		return
	var car := _active_car()
	if car == null:
		if _tracked_car != null and not is_instance_valid(_tracked_car):
			_event("PLAYER CAR FREED while tracked")
		_tracked_car = null
		return
	if not bool(car.get("is_player_controlled")):
		_tracked_car = null
		return
	if car != _tracked_car:
		_tracked_car = car
		_last_car_pos = car.global_position
		_last_car_vis = car.visible
		return
	var pos := car.global_position
	var d := pos.distance_to(_last_car_pos)
	if d > JUMP_METERS:
		_event("CAR JUMP %.2f m in one tick | %s" % [d, _snapshot()])
	_last_car_pos = pos
	if car.visible != _last_car_vis:
		_event("CAR VISIBILITY -> %s | %s" % [str(car.visible), _snapshot()])
		_last_car_vis = car.visible

func _percentile(mode: int, q: float) -> float:
	var n := int(_ring_n[mode])
	if n == 0:
		return 0.0
	var ring: PackedFloat32Array = _rings[mode]
	var arr := Array()
	arr.resize(n)
	for i in range(n):
		arr[i] = ring[i]
	arr.sort()
	return float(arr[mini(n - 1, int(float(n) * q))])

func _pct(part: int, whole: int) -> float:
	return 100.0 * float(part) / float(maxi(whole, 1))

func flush(kind: String) -> void:
	var lines: Array = []
	lines.append("=== HANG REPORT (%s) === %s | playtime %.1fs" % [kind, Time.get_datetime_string_from_system(), _play_t])
	lines.append("mode     frames   avg_ms  p95_ms  p99_ms   max_ms   >33ms%  >50ms%  >100ms%  avg_draws  avg_phys_ms  avg_fps")
	for m in range(4):
		if int(_frames[m]) == 0:
			continue
		var avg := float(_sum_ms[m]) / float(_frames[m])
		var avg_dc := float(_dc_sum[m]) / float(maxi(int(_dc_n[m]), 1)) if int(_dc_n[m]) > 0 else 0.0
		var avg_ph := float(_phys_sum[m]) / float(maxi(int(_phys_n[m]), 1)) if int(_phys_n[m]) > 0 else 0.0
		var avg_fps := float(_fps_sum[m]) / float(maxi(int(_fps_n[m]), 1)) if int(_fps_n[m]) > 0 else 0.0
		lines.append("%-8s %6d  %7.2f  %6.2f  %6.2f  %7.2f  %6.1f  %6.1f  %7.1f  %9.0f  %11.2f  %7.1f" % [
			MODE_NAMES[m], int(_frames[m]), avg,
			_percentile(m, 0.95), _percentile(m, 0.99), float(_max_ms[m]),
			_pct(int(_gt33[m]), int(_frames[m])), _pct(int(_gt50[m]), int(_frames[m])),
			_pct(int(_gt100[m]), int(_frames[m])), avg_dc, avg_ph, avg_fps])
	lines.append("(percentiles over the last <=%d frames per mode; counts and %% are cumulative since session start; peds_now=%d)" % [RING_CAP, _c_peds])
	lines.append("TOP-%d WORST CAR FRAMES:" % WORST_CAP)
	if _worst_car.is_empty():
		lines.append("  (none recorded)")
	else:
		for i in range(_worst_car.size()):
			lines.append("  %2d. %8.1f ms | %s" % [i + 1, float(_worst_car[i][0]), String(_worst_car[i][1])])
	lines.append("RECENT EVENTS (last %d of %d kept):" % [mini(15, _events.size()), _events.size()])
	var start := maxi(0, _events.size() - 15)
	for i in range(start, _events.size()):
		lines.append("  " + String(_events[i]))
	lines.append("=== END HANG REPORT (%s) ===" % kind)
	var block := "\n".join(lines)
	print(block)
	var f: FileAccess = null
	if FileAccess.file_exists(FILE_PATH):
		f = FileAccess.open(FILE_PATH, FileAccess.READ_WRITE)
		if f != null:
			f.seek_end()
	if f == null:
		f = FileAccess.open(FILE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_line(block)
		f.close()
