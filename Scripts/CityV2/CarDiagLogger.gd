extends Node

## ROUND-4 SELF-REPORTING DIAGNOSTIC (temporary — not gameplay code).
## Added by ONE hook line in CoastalTestRoot._ready(). To REMOVE entirely:
## delete this file and that one hook line. Nothing else references it.
##
## Why: Ashraf's car-only stutter is invisible from the dev VM (llvmpipe,
## ~300 ms frames, no Vulkan). Local per-tick kinematics (round 4, Part A)
## are clean: the floor-ray spring output is identically zero on flat
## roads, no hit_y steps at cell seams, camera-relative motion ~nil, and
## the emulated-40fps step-alternation metric is identical for car/bike.
## The remaining unknown is HIS machine's frame pacing. This logger
## samples, separately for CAR and BIKE sessions:
##   - render frame times (avg / p95 / max)
##   - physics steps per render frame (mean / std / histogram) — the
##     frame-pacing fingerprint that uniform local emulation cannot see
##   - world step per render frame (mean / std / CV) — judder as rendered
##   - vehicle position in camera space (std / peak-to-peak)
##   - per physics tick: (car_y - floor-ray hit_y) oscillation, or bike_y
## On F8, or automatically when exiting the vehicle, it prints a compact
## summary block to the Output panel and appends it to user://car_diag.txt.

const MAX_SAMPLES := 30000
const FILE_PATH := "user://car_diag.txt"

var _root_node: Node = null
var _hero_state: Node = null
var _bike: Node = null
var _mode := "" # "", "CAR", "BIKE"
var _veh: Node3D = null
var _fray: RayCast3D = null
var _f8_prev := false

# per-render-frame samples
var _f_ms: Array = []
var _f_steps: Array = []
var _f_wstep: Array = []
var _f_incam: Array = [] # Vector3 vehicle-in-camera-space
var _f_speed: Array = []
var _last_tick_count := -1
var _last_veh_pos := Vector3.ZERO
var _have_last_pos := false
# per-physics-tick samples
var _t_err: Array = [] # car: pos_y - hit_y ; bike: pos_y (hit_y n/a)
var _t_valid := 0

func _ready() -> void:
	_root_node = get_parent()
	if _root_node != null:
		_hero_state = _root_node.get("hero_state")
		_bike = _root_node.get("bike")
	set_process(true)
	set_physics_process(true)

func _vehicle_for_state(state: int) -> Node3D:
	if _hero_state == null:
		return null
	if state == 2: # ON_CAR
		var c = _hero_state.get("active_car")
		return c if is_instance_valid(c) else null
	if state == 1: # ON_BIKE
		return _bike if is_instance_valid(_bike) else null
	return null

func _begin(mode: String, veh: Node3D) -> void:
	_mode = mode
	_veh = veh
	_fray = null
	if veh != null:
		for p in veh.get_property_list():
			if String(p["name"]) == "floor_ray":
				_fray = veh.get("floor_ray") as RayCast3D
				break
	_f_ms.clear(); _f_steps.clear(); _f_wstep.clear(); _f_incam.clear(); _f_speed.clear()
	_t_err.clear(); _t_valid = 0
	_last_tick_count = -1
	_have_last_pos = false

func _push(arr: Array, v) -> void:
	arr.append(v)
	if arr.size() > MAX_SAMPLES:
		arr.remove_at(0)

func _process(delta: float) -> void:
	var f8 := Input.is_key_pressed(KEY_F8)
	if f8 and not _f8_prev and _mode != "":
		flush("F8")
	_f8_prev = f8
	if _hero_state == null:
		return
	var state := int(_hero_state.get("state"))
	var want := ""
	if state == 2:
		want = "CAR"
	elif state == 1:
		want = "BIKE"
	if want != _mode:
		if _mode != "" and _f_ms.size() > 30:
			flush("exit-" + _mode.to_lower())
		if want != "":
			_begin(want, _vehicle_for_state(state))
		else:
			_mode = ""
			_veh = null
	if _mode == "" or _veh == null or not is_instance_valid(_veh):
		return
	_push(_f_ms, delta * 1000.0)
	var tc := Engine.get_physics_frames()
	if _last_tick_count >= 0:
		_push(_f_steps, tc - _last_tick_count)
	_last_tick_count = tc
	var pos: Vector3 = _veh.global_position
	if _have_last_pos:
		_push(_f_wstep, pos.distance_to(_last_veh_pos))
	_last_veh_pos = pos
	_have_last_pos = true
	var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	if cam != null:
		_push(_f_incam, cam.global_transform.affine_inverse() * pos)
	_push(_f_speed, absf(float(_veh.get("current_speed"))))

func _physics_process(_delta: float) -> void:
	if _mode == "" or _veh == null or not is_instance_valid(_veh):
		return
	if _mode == "CAR":
		if _fray != null and is_instance_valid(_fray) and _fray.is_colliding():
			_push(_t_err, _veh.global_position.y - _fray.get_collision_point().y)
			_t_valid += 1
	else:
		_push(_t_err, _veh.global_position.y)
		_t_valid += 1

func _stat(arr: Array) -> Dictionary:
	if arr.is_empty():
		return {"n": 0, "mean": 0.0, "std": 0.0, "p95": 0.0, "max": 0.0, "p2p": 0.0}
	var s := arr.duplicate()
	s.sort()
	var sum := 0.0
	for v in s:
		sum += float(v)
	var mean := sum / s.size()
	var var_sum := 0.0
	for v in s:
		var_sum += (float(v) - mean) * (float(v) - mean)
	return {"n": s.size(), "mean": mean, "std": sqrt(var_sum / s.size()),
		"p95": float(s[mini(s.size() - 1, int(s.size() * 0.95))]),
		"max": float(s[s.size() - 1]), "p2p": float(s[s.size() - 1]) - float(s[0])}

func flush(reason: String) -> void:
	if _mode == "" or _f_ms.is_empty():
		return
	var fm := _stat(_f_ms)
	var st := _stat(_f_steps)
	var ws := _stat(_f_wstep)
	var te := _stat(_t_err)
	var icx: Array = []
	var icy: Array = []
	var icz: Array = []
	for v in _f_incam:
		icx.append(v.x); icy.append(v.y); icz.append(v.z)
	var sx := _stat(icx)
	var sy := _stat(icy)
	var sz := _stat(icz)
	var spd := _stat(_f_speed)
	var hist := {0: 0, 1: 0, 2: 0, 3: 0, 4: 0}
	for v in _f_steps:
		hist[mini(int(v), 4)] += 1
	var veh_desc := _mode
	if _mode == "CAR" and _veh != null:
		veh_desc = "CAR cat=%s name=%s" % [String(_veh.get("vehicle_category")), String(_veh.get("vehicle_display_name"))]
	var lines: Array = []
	lines.append("==== CAR_DIAG %s (%s) %s ====" % [_mode, reason, Time.get_datetime_string_from_system()])
	lines.append("vehicle: %s | frames=%d ticks_sampled=%d speed mean=%.1f m/s" % [veh_desc, fm["n"], te["n"], spd["mean"]])
	lines.append("frame_ms: avg=%.2f p95=%.2f max=%.2f" % [fm["mean"], fm["p95"], fm["max"]])
	lines.append("phys_steps/frame: mean=%.2f std=%.2f hist[0,1,2,3,4+]=[%d,%d,%d,%d,%d]" % [st["mean"], st["std"], hist[0], hist[1], hist[2], hist[3], hist[4]])
	lines.append("world_step/frame m: mean=%.4f std=%.4f CV=%.3f" % [ws["mean"], ws["std"], ws["std"] / maxf(ws["mean"], 0.0001)])
	lines.append("veh_in_cam std m: x=%.4f y=%.4f z=%.4f | z p2p=%.4f" % [sx["std"], sy["std"], sz["std"], sz["p2p"]])
	if _mode == "CAR":
		lines.append("car_y-hit_y m: mean-err std=%.4f p2p=%.4f (spring oscillation; ~0 = inert)" % [te["std"], te["p2p"]])
	else:
		lines.append("bike_y m: std=%.4f p2p=%.4f" % [te["std"], te["p2p"]])
	lines.append("==== END CAR_DIAG %s ====" % _mode)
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
