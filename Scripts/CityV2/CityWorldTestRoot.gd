extends Node3D

## Standalone CityGen v2 full-city test & showcase scene (all 5 districts + streaming + verification).
## Supports interactive free-fly (WASD/Arrows) and automated verification via --cityv2-verify.

const CityStreamerV2Script := preload("res://Scripts/CityV2/CityStreamerV2.gd")

@onready var streamer: CityStreamerV2Script = $CityStreamerV2
@onready var cam: Camera3D = $Camera3D

var _verify_mode := false
var _frame_count := 0
var _stage := 0
var _stage_frames := 0
var _frame_times_ms: Array[float] = []
var _out_dir := ""
var _results: Dictionary = {}

# Tour stops covering all 5 districts + Highway Bridge/Ramp/Tunnel
var _tour_stops: Array = [
	{"name": "Downtown", "pos": Vector3(-46.0, 9.5, -14.0), "look": Vector3(0.0, 6.0, 20.0), "shot": "cityv2_downtown.png"},
	{"name": "Financial", "pos": Vector3(510.0, 24.0, -240.0), "look": Vector3(550.0, 28.0, -180.0), "shot": "cityv2_financial.png"},
	{"name": "Industrial", "pos": Vector3(-540.0, 14.0, 510.0), "look": Vector3(-510.0, 8.0, 560.0), "shot": "cityv2_industrial.png"},
	{"name": "HighwayBridge", "pos": Vector3(-525.0, 14.0, -730.0), "look": Vector3(-565.0, 5.0, -750.0), "shot": "cityv2_highway.png"},
	{"name": "SuburbsCoastal", "pos": Vector3(820.0, 12.0, -830.0), "look": Vector3(880.0, 4.0, -890.0), "shot": "cityv2_suburbs_coastal.png"}
]

func _ready() -> void:
	streamer.initialize()
	for arg in OS.get_cmdline_user_args():
		if arg == "--cityv2-verify":
			_verify_mode = true
		elif arg.begins_with("--out-dir="):
			_out_dir = arg.substr("--out-dir=".length())

	if _verify_mode:
		_run_static_checks()
		_move_to_stage(0)
	else:
		streamer.update_streaming(cam.global_position, 25)

func _process(delta: float) -> void:
	if _verify_mode:
		_process_verify(delta)
		return

	# Interactive free-fly camera + live streaming
	var spd := 45.0 * delta
	var fwd := -cam.global_transform.basis.z
	var right := cam.global_transform.basis.x
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		cam.position += fwd * spd
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		cam.position -= fwd * spd
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		cam.position -= right * spd
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		cam.position += right * spd
	if Input.is_key_pressed(KEY_E):
		cam.position.y += spd * 0.6
	if Input.is_key_pressed(KEY_Q):
		cam.position.y = maxf(2.0, cam.position.y - spd * 0.6)

	streamer.update_streaming(cam.global_position)

func _run_static_checks() -> void:
	var integrity := streamer.grid_data.validate_cell_integrity()
	var conn := streamer.grid_data.verify_road_connectivity()
	_results["integrity"] = integrity
	_results["connectivity"] = conn
	_results["metrics"] = []

func _move_to_stage(idx: int) -> void:
	_stage = idx
	_stage_frames = 0
	_frame_times_ms.clear()
	var stop: Dictionary = _tour_stops[idx]
	cam.global_position = stop["pos"]
	cam.look_at(stop["look"], Vector3.UP)
	# Force immediate window stream for benchmark
	streamer.update_streaming(cam.global_position, 25)

func _process_verify(delta: float) -> void:
	_stage_frames += 1
	if _stage_frames > 3:
		_frame_times_ms.append(delta * 1000.0)

	# Let 18 frames settle & measure per district
	if _stage_frames == 18:
		var stop: Dictionary = _tour_stops[_stage]
		var avg_ms := 0.0
		var max_ms := 0.0
		for ft in _frame_times_ms:
			avg_ms += ft
			if ft > max_ms:
				max_ms = ft
		if _frame_times_ms.size() > 0:
			avg_ms /= float(_frame_times_ms.size())
		var fps := Engine.get_frames_per_second()
		var vram_mb := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / (1024.0 * 1024.0)
		var ram_mb := OS.get_static_memory_usage() / (1024.0 * 1024.0)
		var draw_calls := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		var nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))

		var col_ok := _check_collisions_here(stop["name"])
		var no_dups := streamer.verify_no_duplicates()

		var rec := {
			"district": stop["name"],
			"fps": fps,
			"avg_ms": snappedf(avg_ms, 0.01),
			"max_ms": snappedf(max_ms, 0.01),
			"ram_mb": snappedf(ram_mb, 0.1),
			"vram_mb": snappedf(vram_mb, 0.1),
			"draw_calls": draw_calls,
			"nodes": nodes,
			"active_cells": streamer.active_cells.size(),
			"no_duplicates": no_dups,
			"collision_ok": col_ok
		}
		_results["metrics"].append(rec)

		if _out_dir != "":
			var img := get_viewport().get_texture().get_image()
			img.save_png(_out_dir.path_join(stop["shot"]))

		if _stage + 1 < _tour_stops.size():
			_move_to_stage(_stage + 1)
		else:
			_results["streaming_loaded"] = streamer.total_loaded_events
			_results["streaming_unloaded"] = streamer.total_unloaded_events
			_results["duplicate_blocked"] = streamer.duplicate_blocked
			print("CITYV2_VERIFY_JSON=" + JSON.stringify(_results))
			get_tree().quit(0)

func _check_collisions_here(stage_name: String) -> bool:
	var space := get_world_3d().direct_space_state
	if space == null:
		return false
	# Raycast down onto road/ground near current camera X/Z
	var origin := Vector3(cam.global_position.x, 30.0, cam.global_position.z)
	var q := PhysicsRayQueryParameters3D.create(origin, origin + Vector3(0.0, -50.0, 0.0))
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return false
	if stage_name == "HighwayBridge":
		# Also check bridge deck at gx=4, gz=2 -> world (-550, 5.5, -750)
		var bq := PhysicsRayQueryParameters3D.create(Vector3(-550.0, 15.0, -750.0), Vector3(-550.0, 0.0, -750.0))
		var bhit := space.intersect_ray(bq)
		return not bhit.is_empty() and bhit["position"].y > 4.5
	return true
