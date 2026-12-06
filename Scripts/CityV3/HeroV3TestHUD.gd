extends Node3D

## Isolated test root for CityV3_HeroTest.tscn.
## Streams 3x3 CityV2 cells around the active player (HeroV3 or BikeV2) and shows HUD.

const CityStreamerV2Script := preload("res://Scripts/CityV2/CityStreamerV2.gd")
const BikeControllerV2Script := preload("res://Scripts/CityV2/BikeControllerV2.gd")
const HeroControllerV3Script := preload("res://Scripts/CityV3/HeroControllerV3.gd")
const HeroStateControllerScript := preload("res://Scripts/CityV3/HeroStateController.gd")

@onready var streamer: CityStreamerV2Script = $CityStreamerV2
@onready var bike: BikeControllerV2Script = $BikeV2
@onready var hero: HeroControllerV3Script = $HeroV3
@onready var hero_state: HeroStateControllerScript = $HeroStateController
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
	streamer.update_streaming(hero.global_position, 9)
	_apply_shadow_filter_to_new_cells()

func _process(_delta: float) -> void:
	var focus_pos := bike.global_position if (hero_state and hero_state.state == HeroStateControllerScript.HeroState.ON_BIKE) else hero.global_position
	streamer.update_streaming(focus_pos)
	_apply_shadow_filter_to_new_cells()

	if hud_label and hero and bike and hero_state:
		var prompt := ""
		if hero_state.state == HeroStateControllerScript.HeroState.ON_FOOT and hero_state.is_hero_near_bike():
			prompt = " | [F] Mount Bike"
		elif hero_state.state == HeroStateControllerScript.HeroState.ON_BIKE:
			prompt = " | [F] Dismount" if bike.get_speed_kmh() <= HeroStateControllerScript.MAX_DISMOUNT_SPEED_KMH else " | Slow down to Dismount"
		hud_label.text = "State: %s | Anim: %s | Bike: %d km/h | FPS: %d%s" % [
			hero_state.get_state_name(),
			hero.get_current_anim(),
			int(round(bike.get_speed_kmh())),
			int(Engine.get_frames_per_second()),
			prompt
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
