extends Node3D

## Isolated test root for CityV2_PedestrianTest.tscn.
## Streams 3x3 cells around BikeV2 and updates HUD with FPS and Pedestrian pool stats.

const CityStreamerV2Script := preload("res://Scripts/CityV2/CityStreamerV2.gd")
const BikeControllerV2Script := preload("res://Scripts/CityV2/BikeControllerV2.gd")
const PedestrianManagerScript := preload("res://Scripts/CityV2/PedestrianManager.gd")

@onready var streamer: CityStreamerV2Script = $CityStreamerV2
@onready var bike: BikeControllerV2Script = $BikeV2
@onready var peds: PedestrianManagerScript = $PedestrianManager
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

	if hud_label and peds:
		var gx_gz: Vector2i = streamer.grid_data.world_to_cell(bike.global_position)
		hud_label.text = "Speed: %d km/h | FPS: %d | Cell: (%d,%d) | Peds: %d/%d (Recycled: %d)" % [
			int(round(bike.get_speed_kmh())),
			int(Engine.get_frames_per_second()),
			gx_gz.x, gx_gz.y,
			peds.get_active_count(),
			peds.get_pool_size(),
			peds.total_recycles
		]

func _apply_shadow_filter_to_new_cells() -> void:
	for cell_node in streamer.get_children():
		var id := cell_node.get_instance_id()
		if _styled_cells.has(id):
			continue
		_styled_cells[id] = true
		for ch in cell_node.get_children():
			if ch is MeshInstance3D and NO_CAST_DECOR_NAMES.has(ch.name):
				ch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
