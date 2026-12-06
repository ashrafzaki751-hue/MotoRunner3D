class_name TrafficSignalVisualSyncV4
extends Node3D

## Lightweight MultiMesh-based 3D traffic light lamp synchronizer for CityV4.
## Uses only 3 draw calls total (Red, Yellow, Green MultiMeshInstance3D) and updates
## only when TrafficLightControllerV4 changes phase or active cells change.

const MAX_LAMPS_PER_COLOR: int = 64

var _mm_red: MultiMeshInstance3D
var _mm_yellow: MultiMeshInstance3D
var _mm_green: MultiMeshInstance3D
var _last_phase: int = -1
var _last_cell_count: int = -1
var _lamp_mesh: BoxMesh

var active_red_lamps: int = 0
var active_yellow_lamps: int = 0
var active_green_lamps: int = 0
var visual_sync_updates: int = 0

func _ready() -> void:
	_lamp_mesh = BoxMesh.new()
	_lamp_mesh.size = Vector3(0.24, 0.24, 0.14)

	_mm_red = _create_mm("SignalLamps_Red", Color(1.0, 0.12, 0.08))
	_mm_yellow = _create_mm("SignalLamps_Yellow", Color(1.0, 0.78, 0.08))
	_mm_green = _create_mm("SignalLamps_Green", Color(0.10, 0.96, 0.34))

func _create_mm(p_name: String, col: Color) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	mmi.name = p_name
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _lamp_mesh
	mm.instance_count = MAX_LAMPS_PER_COLOR
	mm.visible_instance_count = 0
	mmi.multimesh = mm

	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 2.4
	mat.roughness = 0.25
	mmi.material_override = mat
	add_child(mmi)
	return mmi

func sync_signals(sig: TrafficLightControllerV4, streamer) -> void:
	if sig == null or streamer == null or not ("active_cells" in streamer):
		return
	var cell_count: int = streamer.active_cells.size()
	if sig.current_phase == _last_phase and cell_count == _last_cell_count:
		return

	_last_phase = sig.current_phase
	_last_cell_count = cell_count
	visual_sync_updates += 1

	var ns_state := sig.get_axis_signal(true)
	var ew_state := sig.get_axis_signal(false)

	var red_xfs: Array[Transform3D] = []
	var ylw_xfs: Array[Transform3D] = []
	var grn_xfs: Array[Transform3D] = []

	for key in streamer.active_cells.keys():
		var k: Vector2i = key
		var cell: CityGridData.CellData = streamer.grid_data.get_cell(k.x, k.y)
		if cell == null:
			continue
		if cell.feature != CityGridData.RoadFeature.CROSSROAD and cell.feature != CityGridData.RoadFeature.T_JUNCTION:
			continue
		var c: Vector3 = streamer.grid_data.cell_to_world_center(k.x, k.y)

		# NS gantries (matches CityCellBuilder gantry positions at (-5, y, -9) and (+5, y, +9))
		_append_lamp(ns_state, c + Vector3(-5.0, 0.0, -9.0), 0.0, red_xfs, ylw_xfs, grn_xfs)
		_append_lamp(ns_state, c + Vector3(5.0, 0.0, 9.0), PI, red_xfs, ylw_xfs, grn_xfs)

		# EW side lamps (perpendicular axis on opposite corners)
		_append_lamp(ew_state, c + Vector3(-9.0, 0.0, 5.0), PI * 0.5, red_xfs, ylw_xfs, grn_xfs)
		_append_lamp(ew_state, c + Vector3(9.0, 0.0, -5.0), -PI * 0.5, red_xfs, ylw_xfs, grn_xfs)

	_apply_mm(_mm_red, red_xfs)
	_apply_mm(_mm_yellow, ylw_xfs)
	_apply_mm(_mm_green, grn_xfs)
	active_red_lamps = red_xfs.size()
	active_yellow_lamps = ylw_xfs.size()
	active_green_lamps = grn_xfs.size()

func _append_lamp(state: int, base_xz: Vector3, yaw: float, reds: Array[Transform3D], ylws: Array[Transform3D], grns: Array[Transform3D]) -> void:
	var y := 5.62
	if state == TrafficLightController.SignalState.YELLOW:
		y = 5.32
	elif state == TrafficLightController.SignalState.GREEN:
		y = 5.02
	var xf := Transform3D(Basis(Vector3.UP, yaw), Vector3(base_xz.x, y, base_xz.z))
	if state == TrafficLightController.SignalState.RED:
		reds.append(xf)
	elif state == TrafficLightController.SignalState.YELLOW:
		ylws.append(xf)
	else:
		grns.append(xf)

func _apply_mm(mmi: MultiMeshInstance3D, xfs: Array[Transform3D]) -> void:
	var mm := mmi.multimesh
	var cnt := mini(xfs.size(), MAX_LAMPS_PER_COLOR)
	mm.visible_instance_count = cnt
	for i in range(cnt):
		mm.set_instance_transform(i, xfs[i])
