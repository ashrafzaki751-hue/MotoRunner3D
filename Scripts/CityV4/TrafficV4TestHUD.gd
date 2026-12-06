extends Node3D

## Isolated test root for CityV4_TrafficTest.tscn.
## Combines CityStreamerV2, BikeV2, PedestrianManager, and TrafficManagerV4.

const CityStreamerV2Script := preload("res://Scripts/CityV2/CityStreamerV2.gd")
const BikeControllerV2Script := preload("res://Scripts/CityV2/BikeControllerV2.gd")
const PedestrianManagerScript := preload("res://Scripts/CityV2/PedestrianManager.gd")
const TrafficManagerV4Script := preload("res://Scripts/CityV4/TrafficManagerV4.gd")

@onready var streamer: CityStreamerV2Script = $CityStreamerV2
@onready var bike: BikeControllerV2Script = $BikeV2
@onready var peds: PedestrianManagerScript = $PedestrianManager
@onready var traffic: TrafficManagerV4Script = $TrafficManagerV4
@onready var sun: DirectionalLight3D = $DirectionalLight3D
@onready var hud_label: Label = $HUD/Panel/InfoLabel

const NO_CAST_DECOR_NAMES := [
	"Batch_YellowLines", "Batch_WhiteLines", "Batch_StreetLampLEDs",
	"Batch_SignalGreen", "Batch_SignalRed", "Batch_Benches", "Batch_MetalFurniture"
]

var _styled_cells: Dictionary = {}

func _ready() -> void:
	if sun:
		sun.shadow_enabled = true
	RenderingServer.directional_shadow_atlas_set_size(1024, false)

	streamer.load_radius = 1
	streamer.unload_radius = 2
	streamer.max_builds_per_frame = 1
	streamer.initialize()
	streamer.update_streaming(bike.global_position, 9)
	_apply_shadow_filter_to_new_cells()

func _process(_delta: float) -> void:
	streamer.update_streaming(bike.global_position)
	_apply_shadow_filter_to_new_cells()

	if hud_label and traffic and peds:
		var sig := traffic.get_signal_controller()
		hud_label.text = "Speed: %d km/h | FPS: %d | Cars: %d/%d | Peds: %d/%d | NS:%s EW:%s" % [
			int(round(bike.get_speed_kmh())),
			int(Engine.get_frames_per_second()),
			traffic.get_active_count(),
			traffic.get_pool_size(),
			peds.get_active_count(),
			peds.get_pool_size(),
			_sig_name(sig.get_axis_signal(true)),
			_sig_name(sig.get_axis_signal(false))
		]

func _sig_name(s: int) -> String:
	match s:
		0: return "GRN"
		1: return "YLW"
		_: return "RED"

func _apply_shadow_filter_to_new_cells() -> void:
	for cell_node in streamer.get_children():
		var id := cell_node.get_instance_id()
		if _styled_cells.has(id):
			continue
		_styled_cells[id] = true
		for ch in cell_node.get_children():
			if ch is MeshInstance3D and NO_CAST_DECOR_NAMES.has(ch.name):
				ch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if ch is MeshInstance3D and (ch.name == "Batch_SignalGreen" or ch.name == "Batch_SignalRed"):
				ch.visible = false
