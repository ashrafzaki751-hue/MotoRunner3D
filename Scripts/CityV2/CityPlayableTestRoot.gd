extends Node3D

## Playable Downtown test root for CityV2_PlayableTest.tscn.
## Applies the winning temporary shadow setup (1024px atlas + no-cast small decorative props),
## streams 3x3 cells around the bike, and displays a minimal Speed + FPS HUD.

const CityStreamerV2Script := preload("res://Scripts/CityV2/CityStreamerV2.gd")
const BikeControllerV2Script := preload("res://Scripts/CityV2/BikeControllerV2.gd")

@onready var streamer: CityStreamerV2Script = $CityStreamerV2
@onready var bike: BikeControllerV2Script = $BikeV2
@onready var sun: DirectionalLight3D = $DirectionalLight3D
@onready var hud_label: Label = $HUD/Panel/InfoLabel

const NO_CAST_DECOR_NAMES := [
	"Batch_YellowLines", "Batch_WhiteLines", "Batch_StreetLampLEDs",
	"Batch_SignalGreen", "Batch_SignalRed", "Batch_Benches", "Batch_MetalFurniture"
]

var _styled_cells: Dictionary = {}

func _ready() -> void:
	# Winning temporary shadow setup inside this test scene only
	if sun:
		sun.shadow_enabled = true
	RenderingServer.directional_shadow_atlas_set_size(1024, false)

	streamer.load_radius = 1 # 3x3 = 9 active cells
	streamer.unload_radius = 2 # Hysteresis ring
	streamer.max_builds_per_frame = 1
	streamer.initialize()

	# Initial 3x3 load around bike spawn (-150, 0.5, -150)
	streamer.update_streaming(bike.global_position, 9)
	_apply_shadow_filter_to_new_cells()

func _process(_delta: float) -> void:
	streamer.update_streaming(bike.global_position)
	_apply_shadow_filter_to_new_cells()

	if hud_label:
		var gx_gz: Vector2i = streamer.grid_data.world_to_cell(bike.global_position)
		hud_label.text = "Speed: %d km/h | FPS: %d | Cell: (%d,%d) | Active: %d" % [
			int(round(bike.get_speed_kmh())),
			int(Engine.get_frames_per_second()),
			gx_gz.x, gx_gz.y,
			streamer.active_cells.size()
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
