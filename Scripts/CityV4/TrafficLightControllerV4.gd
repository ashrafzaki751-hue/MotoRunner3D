class_name TrafficLightControllerV4
extends TrafficLightController

## Extends TrafficLightController (V3) with safe Yellow-light stopping-distance decision logic.

var yellow_stop_count: int = 0
var yellow_clear_count: int = 0

func _init(p_green: float = 7.5, p_yellow: float = 2.5, p_all_red: float = 1.0) -> void:
	super._init(p_green, p_yellow, p_all_red)

## Decides whether a vehicle approaching `stop_line_dist` at `speed` should stop on YELLOW
## or safely clear the intersection.
func should_stop_on_yellow(speed: float, brake_rate: float, dist_to_stop_line: float) -> bool:
	var safe_brake := maxf(brake_rate, 1.0)
	var stop_dist := (speed * speed) / (2.0 * safe_brake) + 1.8
	if dist_to_stop_line >= stop_dist * 0.72:
		yellow_stop_count += 1
		return true
	yellow_clear_count += 1
	return false
