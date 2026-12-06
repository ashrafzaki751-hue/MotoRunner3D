class_name TrafficLightController
extends RefCounted

## Non-conflicting traffic signal controller for CityGen v2 intersections (CROSSROAD & T_JUNCTION).
## Cycles NS -> ALL_RED -> EW -> ALL_RED with configurable timings and exact stop-line coordinates.

enum SignalState {
	GREEN,
	YELLOW,
	RED
}

enum Phase {
	NS_GREEN,
	NS_YELLOW,
	ALL_RED_TO_EW,
	EW_GREEN,
	EW_YELLOW,
	ALL_RED_TO_NS
}

const STOP_LINE_OFFSET: float = 11.5 # Aligns with sidewalk/crosswalk outer edge
const INTERSECTION_HALF: float = 9.5  # Inside this radius, vehicles clear rather than stopping

var green_duration: float = 8.0
var yellow_duration: float = 2.0
var all_red_duration: float = 1.0

var current_phase: int = Phase.NS_GREEN
var _timer: float = 8.0
var transition_count: int = 0
var conflict_violations: int = 0

func _init(p_green: float = 8.0, p_yellow: float = 2.0, p_all_red: float = 1.0) -> void:
	green_duration = p_green
	yellow_duration = p_yellow
	all_red_duration = p_all_red
	current_phase = Phase.NS_GREEN
	_timer = green_duration

func update(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return

	transition_count += 1
	match current_phase:
		Phase.NS_GREEN:
			current_phase = Phase.NS_YELLOW
			_timer = yellow_duration
		Phase.NS_YELLOW:
			current_phase = Phase.ALL_RED_TO_EW
			_timer = all_red_duration
		Phase.ALL_RED_TO_EW:
			current_phase = Phase.EW_GREEN
			_timer = green_duration
		Phase.EW_GREEN:
			current_phase = Phase.EW_YELLOW
			_timer = yellow_duration
		Phase.EW_YELLOW:
			current_phase = Phase.ALL_RED_TO_NS
			_timer = all_red_duration
		Phase.ALL_RED_TO_NS:
			current_phase = Phase.NS_GREEN
			_timer = green_duration

	# Safety invariant: NS and EW can never be GREEN/YELLOW at the same time
	if get_axis_signal(true) != SignalState.RED and get_axis_signal(false) != SignalState.RED:
		conflict_violations += 1

## Returns SignalState for NS axis (is_ns=true) or EW axis (is_ns=false).
func get_axis_signal(is_ns: bool) -> int:
	if is_ns:
		match current_phase:
			Phase.NS_GREEN:
				return SignalState.GREEN
			Phase.NS_YELLOW:
				return SignalState.YELLOW
			_:
				return SignalState.RED
	else:
		match current_phase:
			Phase.EW_GREEN:
				return SignalState.GREEN
			Phase.EW_YELLOW:
				return SignalState.YELLOW
			_:
				return SignalState.RED

## Returns SignalState for a given travel_dir (DIR_N, DIR_S, DIR_E, DIR_W) at a signalized intersection.
func get_signal_for_cell(cell: CityGridData.CellData, travel_dir: int) -> int:
	if cell == null:
		return SignalState.GREEN
	if cell.feature != CityGridData.RoadFeature.CROSSROAD and cell.feature != CityGridData.RoadFeature.T_JUNCTION:
		return SignalState.GREEN
	var is_ns := (travel_dir == CityGridData.DIR_N or travel_dir == CityGridData.DIR_S)
	return get_axis_signal(is_ns)

## Returns the world-space stop line position for a vehicle entering `cell` moving in `travel_dir`.
static func get_stop_line_world(cell_center: Vector3, travel_dir: int, lane_offset: float = 4.0) -> Vector3:
	match travel_dir:
		CityGridData.DIR_N: # Moving -Z, enters from South (+Z), right lane is +X
			return cell_center + Vector3(lane_offset, 0.0, STOP_LINE_OFFSET)
		CityGridData.DIR_S: # Moving +Z, enters from North (-Z), right lane is -X
			return cell_center + Vector3(-lane_offset, 0.0, -STOP_LINE_OFFSET)
		CityGridData.DIR_E: # Moving +X, enters from West (-X), right lane is +Z
			return cell_center + Vector3(-STOP_LINE_OFFSET, 0.0, lane_offset)
		CityGridData.DIR_W: # Moving -X, enters from East (+X), right lane is -Z
			return cell_center + Vector3(STOP_LINE_OFFSET, 0.0, -lane_offset)
	return cell_center
