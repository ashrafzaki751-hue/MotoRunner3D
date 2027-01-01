extends Node3D

## Isolated test root for CityV2_CoastalTest.tscn (Phase A: Coastal Environment).
## Uses CoastalCellBuilder (extending CityCellBuilder) without modifying CityV2/CityV3/TrafficV4.

const CityStreamerV2Script := preload("res://Scripts/CityV2/CityStreamerV2.gd")
const CoastalCellBuilderScript := preload("res://Scripts/CityV2/CoastalCellBuilder.gd")
# Polish item 1 (slow start): CoastalDistrictModule / CoastalResortVillas
# scripts are NOT preloaded. Measured: parsing them (950-line district
# module + villas referencing it) cost ~400 ms of main-scene load, for
# modules that distance-stream in ~1 km from spawn. They load() on
# first approach in _update_coastal_streaming instead.
const AtmosphereSystemScript := preload("res://Scripts/CityV2/CityWorldAtmosphereSystem.gd")
const ServicesMissionsScript := preload("res://Scripts/CityV2/CityServicesAndMissionsManager.gd")
const LifeEnhancerScript := preload("res://Scripts/CityV2/CityLifeEnhancer.gd")
# Task17_24 rehab script likewise loads lazily (see _ensure_rehab).
const BikeControllerV2Script := preload("res://Scripts/CityV2/BikeControllerV2.gd")
const HeroControllerV3Script := preload("res://Scripts/CityV3/HeroControllerV3.gd")
const HeroStateControllerScript := preload("res://Scripts/CityV3/HeroStateController.gd")
const CrimeSystemScript := preload("res://Scripts/CityV2/CrimePoliceWeaponSystem.gd")
const MobileTouchScript := preload("res://Scripts/CityV2/MobileTouchControls.gd")
const GameFlowUIScript := preload("res://Scripts/CityV2/GameFlowUI.gd")
const ProfessionalHUDScript := preload("res://Scripts/CityV2/ProfessionalHUD.gd")
const DriveableBoatScript := preload("res://Scripts/CityV2/DriveableBoatV2.gd")
const DriveableScooterScript := preload("res://Scripts/CityV2/DriveableScooterV2.gd")

@onready var streamer: CityStreamerV2Script = $CityStreamerV2
@onready var bike: BikeControllerV2Script = $BikeV2
@onready var hero: HeroControllerV3Script = $HeroV3
@onready var hero_state: HeroStateControllerScript = $HeroStateController
@onready var sun: DirectionalLight3D = $DirectionalLight3D
@onready var hud_label: Label = $HUD/Panel/InfoLabel
@onready var minimap: Control = $HUD/Minimap
@onready var focus_anchor: Node3D = $PlayerFocusAnchor
@onready var traffic_mgr: Node = $TrafficManagerV4
@onready var ped_mgr: Node = $PedestrianManager

const NO_CAST_DECOR_NAMES := [
	"Batch_YellowLines", "Batch_WhiteLines", "Batch_StreetLampLEDs",
	"Batch_SignalGreen", "Batch_SignalRed", "Batch_Benches", "Batch_MetalFurniture",
	"Batch_Boardwalk", "Batch_Promenade", "Batch_CoastalSand", "Batch_CoastalBollards",
	"Batch_PromenadeBollards", "Batch_BeachUmbrellas",
	"Batch_StreetCurbs", "Batch_TactilePaving", "Batch_TrafficSigns", "Batch_ManholesAndDrains", "Batch_HazardCurbs",
	"Batch_Storefronts", "Batch_Awnings", "Batch_RooftopEquipment", "Batch_BalconyGlass", "Batch_WallACUnits"
]

var _styled_cells: Dictionary = {}
var _coastal_district: Node3D = null
var _resort_villas: Node3D = null
# Program 8 B2: world expansion (Harbor Bridge/Island + Desert
# Highway) lazy-loads on first approach like the coastal modules;
# nothing of it is resident at spawn. Freed again back in the city.
var _expansion: Node3D = null
# VRAM round 3 coastal streaming state (see _update_coastal_streaming).
const _DISTRICT_CENTRE := Vector2(-350.0, -885.0)
# PROF13 WS-G: preload 950 -> 820 m. A threaded preload pins the
# district's UNCOMPRESSED embedded textures (~+140 MB measured by
# wsE standing downtown, 888 m out) long before the sliced build
# converts them to S3TC. Preload now starts just outside the 800 m
# build radius, so downtown/avenue never pin coastal residency.
const _DISTRICT_PRELOAD_DIST := 700.0 # PROF22 wsC was 820: preload pins originals; start later
const _DISTRICT_LOAD_DIST := 620.0
# Polish2 item4: sliced detached build starts earlier (800 m) and is
# stepped a few ms per frame, so it is complete before the old 620 m
# build radius with no single-frame prepare() hitch. Residency peak is
# unchanged (same module, same free radius); nothing loads at spawn
# (spawn is ~1,154 m from the district centre).
const _DISTRICT_BUILD_START_DIST := 680.0 # PROF22 wsC was 800: sliced build still done before 520 visibility
const _DISTRICT_FREE_DIST := 535.0 # PROF24 wsC was 545 (PROF23; PROF22 870): invisible past 520, free sooner, 15 m hysteresis kept; .scn textures pre-baked S3TC so rebuild overlap is buffers only
const _DISTRICT_PATHS: Array[String] = [
	"res://Assets/CoastalDistrict/marina_optimized.tscn",
	"res://Assets/CoastalDistrict/road_base_optimized.scn",
	"res://Assets/CoastalDistrict/street_props_optimized.scn",
	# PROF22 wsC: building_12 + yacht REMOVED from threaded preload.
	# Their original uncompressed textures (~112 MB class for b12)
	# were pinned in the loader cache from 820 m, overlapping the
	# whole city residency (coastal peak 661.7 MB measured). They
	# now load synchronously at their build stages (680 m start,
	# still >150 m before visibility) and convert immediately.
]
const _VILLA_CENTRE := Vector2(100.0, -850.0)
# PROF13 WS-G: villa preload 800 -> 448 m, build 560 -> 442 m, free
# 760 -> 540 m. Villas are only visible within 400 m
# (CoastalResortVillasModule STREAM_DIST); the old radii pinned villa
# textures from the NE highway (658 m) and built the invisible module
# while standing in the marina district (453 m). Sliced-build budget
# ramps up inside 470 m (see _update_coastal_streaming) so the build
# still completes before the 400 m visibility radius.
const _VILLA_PRELOAD_DIST := 448.0
const _VILLA_LOAD_DIST := 430.0
const _VILLA_BUILD_START_DIST := 442.0 # sliced build, done by 400 m
const _VILLA_FREE_DIST := 425.0 # PROF24 wsC was 435 (PROF23; PROF22 540): invisible past 400, free sooner, 25 m hysteresis kept; villa .scn pre-baked S3TC
const _VILLA_PATH := "res://Assets/CoastalDistrict/villa_optimized_17_24_2.scn"
var _showcase: Node3D = null # PROF13 WS-G distance-streamed showcase
var _district_preload_requested := false
var _villa_preload_requested := false
var _district_pending: Node3D = null # detached, prepare_step in flight
var _villa_pending: Node3D = null
# Polish2 item6 boot preloads/warm state.
var _boot_preload_paths: Array[String] = []
var _boot_preloads_requested := false
var _warm_viewport: SubViewport = null
var _warm_frames_left: int = -1 # -1 not started, >0 rendering, 0 done
var _coastal_stream_timer: float = 0.0
var _atmosphere: AtmosphereSystemScript = null
var _services_missions: ServicesMissionsScript = null
var _life_enhancer: LifeEnhancerScript = null
var _task17_24_rehab: Node3D = null
var prewarm_ms: float = 0.0
# Polish item 1 (slow start): staged boot. _ready builds only the spawn
# cell synchronously; the remaining 24 cells, initial traffic builds,
# initial ped activations and audio synthesis complete over the first
# frames behind GameFlowUI's loading overlay (progress + status), then
# the main menu appears. End state is identical to the old synchronous
# cascade; finish_startup_now() reproduces it in one call for harnesses.
var _boot_done: bool = false
var _game_audio: Node = null
var _boot_t0_ms: int = 0
var _hud_veh_prompt_lbl: Label = null
var _crime_sys: CrimeSystemScript = null
var _touch_controls: MobileTouchScript = null
var _game_ui: GameFlowUIScript = null
var _boat: DriveableBoatScript = null
var _scooter: DriveableScooterScript = null
var _rmb_held: bool = false
var _last_streamer_loaded_events: int = -1
var _last_rain_state: int = -1
# Car headlight auto-sync state (mirrors the bike): which car is being
# synced, whether the player overrode it with L this night/day, the previous
# L key state (to detect a fresh press), and the last night flag (a flip
# re-arms the auto-sync).
var _car_headlight_car: Node = null
var _car_headlight_manual := false
var _car_l_pressed_prev := false
var _car_headlight_last_night := false
var _hud_prompt_timer: float = 0.0
# Program 5 Item 5: professional HUD overlay + debug toggle (F4).
var _pro_hud: ProfessionalHUDScript = null
var _gameplay: Node = null
var _debug_hud: bool = false
var photo_mode: bool = false # P6-10 trend/photo moment: [P] hides HUD
var _hud_feed_timer: float = 0.0
var _facing_yaw: float = 0.0
# Program 4 Phase A1: safe-teleport service + watchdog state.
var teleport_service: Node = null
# Program 4 Phase G systems (quality / pickups+side jobs / unified save).
var settings_system: Node = null
var pickup_system: Node = null
var save_system: Node = null
var _prev_focus_pos: Vector3 = Vector3.ZERO
var _have_prev_focus: bool = false
var _last_safe_pos: Vector3 = Vector3.ZERO
var _safe_pos_timer: float = 0.0
var _minimap_marker_timer: float = 0.0
var _bike_cam_yaw: float = 0.0
var _bike_cam_pitch: float = -0.22
const BIKE_CAM_SENS_X: float = 0.005
const BIKE_CAM_SENS_Y: float = 0.004
const BIKE_CAM_PITCH_MIN: float = -0.75
const BIKE_CAM_PITCH_MAX: float = 0.35
const BIKE_CAM_DIST: float = 3.9

func _ready() -> void:
	_boot_t0_ms = Time.get_ticks_msec()
	add_to_group("startup_gate")
	if sun:
		sun.shadow_enabled = true
		sun.directional_shadow_max_distance = 110.0
	RenderingServer.directional_shadow_atlas_set_size(1024, false)
	get_viewport().scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	get_viewport().scaling_3d_scale = 0.85

	streamer.load_radius = 2
	streamer.unload_radius = 3
	streamer.max_builds_per_frame = 1
	streamer.max_build_ms_per_frame = 10.0
	streamer.initialize(null, CoastalCellBuilderScript.new())
	# Polish item 1: only the spawn cell synchronously; the other 24
	# stream in during the staged boot behind the loading overlay.
	streamer.update_streaming(hero.global_position, 1)
	_apply_shadow_filter_to_new_cells()

	# VRAM round 3: the coastal district + resort villas are distance-
	# streamed, NOT built at startup. Together they were ~325 MB of
	# texture+buffer residency (building_12 alone ~147 MB) loaded while
	# the player spawns ~1.2 km away in Financial and cannot see them;
	# that resident weight is what exhausted the iGPU's Vulkan allocator
	# at the villa load. They now preload (threaded) on approach, build
	# well before the player can reach their colliders/sea wall, and are
	# freed again after leaving. See _update_coastal_streaming().
	_update_coastal_streaming(hero.global_position)

	# Task 17.17: Living World Systems (Day/Night, Weather, Audio, Services, Missions, Vessels)
	_atmosphere = AtmosphereSystemScript.new()
	_atmosphere.name = "CityWorldAtmosphere"
	add_child(_atmosphere)
	_atmosphere.setup(sun, $WorldEnvironment)

	_services_missions = ServicesMissionsScript.new()
	_services_missions.name = "CityServicesAndMissions"
	add_child(_services_missions)
	_services_missions.setup(hero, bike)

	_life_enhancer = LifeEnhancerScript.new()
	_life_enhancer.name = "CityLifeEnhancer"
	add_child(_life_enhancer)
	_life_enhancer.setup(traffic_mgr, ped_mgr)

	# Task 17.24 Experimental Integration: node created lazily in
	# _ensure_rehab() once boot completes (its pieces are distance-
	# gated inside the module; the player cannot move before then).

	# VRAM round 3: startup prewarm REMOVED. Measured: after the spawn
	# neighbourhood build the caches are already warm, so prewarm_all_cells
	# retained only ~0.6 MB — but it churned 400 detached cell builds
	# (thousands of transient buffer/texture allocations fragmenting the
	# Vulkan allocator) and cost seconds of startup. First builds while
	# driving are covered by the streamer's velocity look-ahead plus its
	# per-frame build budget (1 cell / 10 ms). The builder functions stay
	# available if a future spawn point needs them.
	prewarm_ms = 0.0
	if hero and hero.camera:
		hero.camera.far = 1400.0
	if minimap and minimap.has_method("setup"):
		minimap.setup(streamer.grid_data)
	_build_modern_hud()
	_build_ws3_signposting() # P9-WS3 task 10 world signposting

	_crime_sys = CrimeSystemScript.new()
	_crime_sys.name = "CrimePoliceWeaponSystem"
	add_child(_crime_sys)
	_crime_sys.setup(hero, hero_state, traffic_mgr, _services_missions)

	_boat = DriveableBoatScript.new()
	_boat.name = "MarinaDriveableBoat"
	add_child(_boat)

	_scooter = DriveableScooterScript.new()
	_scooter.name = "CoastalDriveableScooter"
	_scooter.position = Vector3(560.5, 0.25, -166.0)
	add_child(_scooter)

	if hero_state:
		hero_state.boat = _boat
		hero_state.scooter = _scooter
		hero_state._apply_state(HeroStateControllerScript.HeroState.ON_FOOT)

	# ITEM 5 (polish): synthesized game audio — footsteps / street
	# ambience / traffic + player engine (Scripts/CityV2/GameAudio.gd).
	_game_audio = preload("res://Scripts/CityV2/GameAudio.gd").new()
	_game_audio.name = "GameAudio"
	add_child(_game_audio)
	_game_audio.setup(hero, hero_state, bike, traffic_mgr)

	var hud := get_node_or_null("HUD")
	if hud:
		_touch_controls = MobileTouchScript.new()
		_touch_controls.name = "MobileTouchControls"
		hud.add_child(_touch_controls)

		_game_ui = GameFlowUIScript.new()
		_game_ui.name = "GameFlowUI"
		hud.add_child(_game_ui)
		_touch_controls.setup(hero, bike, hero_state, _crime_sys, _game_ui)
		# Phase G touch audit: MobileTouchControls' own rect stayed
		# 0x0 under the CanvasLayer, so its bottom-right button grid
		# anchored off-screen at negative coordinates (JUMP/ATTACK/
		# PAUSE invisible on phone). Force full-rect anchors+offsets.
		_touch_controls.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var is_auto_test := get_parent() != get_tree().root
		_game_ui.setup(hero, bike, hero_state, _services_missions, _crime_sys, _atmosphere, _touch_controls, is_auto_test)

	# Program 3 Phase B: GTA-style gameplay layer (interaction/melee,
	# weapons, missions, police pursuit, gangs). Builds on the crime /
	# services / ped systems above; see Scripts/Gameplay/GameplayDirector.gd.
	var gameplay = preload("res://Scripts/Gameplay/GameplayDirector.gd").new()
	gameplay.name = "GameplayDirector"
	_gameplay = gameplay
	add_child(gameplay)
	gameplay.setup(hero, hero_state, _crime_sys, _services_missions, ped_mgr, traffic_mgr, _game_audio, hud)

	# Program 4 Phase A1: every hero warp (jail release, wasted
	# respawn, save load, mission warps) force-builds the streamer
	# window around the destination before control returns.
	teleport_service = preload("res://Scripts/Gameplay/TeleportService.gd").new()
	teleport_service.name = "TeleportService"
	add_child(teleport_service)
	teleport_service.setup(self, hero, streamer, hud)
	_last_safe_pos = hero.global_position

	# Program 4 Phase G: Android readiness + professional ideas.
	# Settings first (applies persisted/auto quality over GameFlowUI's
	# render-scale-only setting), then pickups, then unified save.
	settings_system = preload("res://Scripts/Gameplay/SettingsSystem.gd").new()
	settings_system.name = "SettingsSystem"
	add_child(settings_system)
	settings_system.setup(sun, hero, traffic_mgr, ped_mgr)

	pickup_system = preload("res://Scripts/Gameplay/PickupSystem.gd").new()
	pickup_system.name = "PickupSystem"
	add_child(pickup_system)
	pickup_system.setup(hero, hero_state, _crime_sys, _services_missions, bike, hud)

	save_system = preload("res://Scripts/Gameplay/SaveSystem.gd").new()
	save_system.name = "SaveSystem"
	add_child(save_system)
	save_system.setup(hero, bike, _crime_sys, _services_missions, _game_ui)

	# Program 8 Part B3: sea + second city + professional ideas.
	# Both managers are light at spawn (markers/HUD only); buoys,
	# Port Umbra, the race gate/rival all distance-stream in.
	var sea_life = load("res://Scripts/CityV2/SeaLifeModule.gd").new()
	sea_life.name = "SeaLife"
	add_child(sea_life)
	sea_life.setup(hero, hero_state, _boat, _gameplay, _crime_sys,
		_atmosphere, get_node_or_null("OceanHorizonV2"), hud)
	var pro_ideas = load("res://Scripts/Gameplay/ProIdeasModule.gd").new()
	pro_ideas.name = "ProIdeas"
	add_child(pro_ideas)
	pro_ideas.setup(hero, hero_state, _gameplay, hud)
	# FIX WS-D: desert canyon / serpentine / bridge / forest loop.
	var wsd = load("res://Scripts/CityV2/DesertForestBridgeModule.gd").new()
	wsd.name = "DesertForestBridge"
	add_child(wsd)
	wsd.setup(hero, hero_state, _gameplay, hud)
	# FIX WS-F: AAA visual prototype showcase (spawn avenue/hero/sedan).
	# PROF13 WS-G: distance-streamed like the coastal modules. The
	# showcase (avenue street/towers/parked fleet/sedan, ~25 Mpx of
	# textures) used to stay resident citywide; it now frees beyond
	# 560 m from the avenue centre and rebuilds inside 470 m. A taken
	# Prof9 car is safe: TrafficManager adopts its visual out of the
	# showcase before freeing the static body. Spawn is ~40 m from the
	# centre, so boot behaviour is unchanged.
	_update_showcase_streaming(hero.global_position)

	_build_phase_g_touch_buttons(hud)

func _ensure_rehab() -> void:
	if _task17_24_rehab == null:
		_task17_24_rehab = load("res://Scripts/CityV2/Task17_24_ExperimentalRehab.gd").new()
		_task17_24_rehab.name = "Task17_24_ExperimentalRehab"
		add_child(_task17_24_rehab)

func _boot_preload_progress() -> float:
	if _boot_preload_paths.is_empty():
		return 1.0
	var done := 0
	for path in _boot_preload_paths:
		if ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			done += 1
	return float(done) / float(_boot_preload_paths.size())

func _request_boot_preloads() -> void:
	if _boot_preloads_requested:
		return
	_boot_preloads_requested = true
	# Polish2 item6 preload inventory (behind the loading screen, within
	# the residency budget): every BuildingAssetLibrary GLB (downtown /
	# financial first-touch), so cell builds on the first drive hit the
	# resource cache instead of parsing a GLB mid-frame. Traffic initial
	# slots and all ped models prebuild in their managers;
	# audio synth runs on its worker thread. Coastal district/villas are
	# deliberately NOT preloaded here (VRAM saga) — they threaded-preload
	# on approach and sliced-build from 800/560 m.
	# NOTE: building GLBs are NOT retained-preloaded: measured +~50 MB
	# residency for the 19-model set, over the 450 MB cap. They are
	# small Kenney GLBs already cached by the spawn neighbourhood for
	# Financial; Downtown first-touch is spread by staged cell phases.
	# Parse the lazy scripts now (behind loading) instead of on approach:
	# coastal modules, interiors. Script parse only — no assets built.
	load("res://Scripts/CityV2/CoastalDistrictModule.gd")
	load("res://Scripts/CityV2/CoastalResortVillasModule.gd")
	load("res://Scripts/CityV2/InteractiveInterior.gd")

func _boot_progress() -> float:
	var cells := clampf((float(streamer.active_cells.size()) + streamer.build_job_progress()) / 25.0, 0.0, 1.0)
	var traffic := float(traffic_mgr.startup_progress()) if traffic_mgr.has_method("startup_progress") else 1.0
	var peds := float(ped_mgr.startup_progress()) if ped_mgr.has_method("startup_progress") else 1.0
	var audio := 1.0 if (_game_audio == null or _game_audio.startup_ready()) else 0.0
	var preloads := _boot_preload_progress()
	var warm := 1.0 if _warm_frames_left == 0 else 0.0
	return cells * 0.38 + traffic * 0.20 + peds * 0.18 + audio * 0.06 + preloads * 0.10 + warm * 0.08

func _boot_ready() -> bool:
	return streamer.active_cells.size() >= 25 \
		and (not traffic_mgr.has_method("startup_ready") or traffic_mgr.startup_ready()) \
		and (not ped_mgr.has_method("startup_ready") or ped_mgr.startup_ready()) \
		and (_game_audio == null or _game_audio.startup_ready()) \
		and _boot_preload_progress() >= 1.0 \
		and _warm_frames_left == 0

## Polish2 item6: shader/material warm-up. Render one quad per unique
## material already resident (spawn cells, traffic, peds, hero, bike)
## in a tiny offscreen viewport for a few frames behind the loading
## screen, so first-use shader compilation does not hitch gameplay.
func _start_shader_warm() -> void:
	if _warm_frames_left >= 0:
		return
	_warm_frames_left = 3
	var mats: Dictionary = {}
	var stack: Array[Node] = [streamer, traffic_mgr, ped_mgr, hero, bike]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh != null:
				for si in range(mi.mesh.get_surface_count()):
					var m: Material = mi.get_surface_override_material(si)
					if m == null:
						m = mi.mesh.surface_get_material(si)
					if m != null:
						mats[m.get_instance_id()] = m
		for ch in n.get_children():
			stack.append(ch)
	_warm_viewport = SubViewport.new()
	_warm_viewport.size = Vector2i(128, 128)
	_warm_viewport.own_world_3d = true
	_warm_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_warm_viewport)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 0, 6)
	_warm_viewport.add_child(cam)
	var sun_w := DirectionalLight3D.new()
	sun_w.rotation_degrees = Vector3(-50, -30, 0)
	_warm_viewport.add_child(sun_w)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.4, 0.4)
	var idx := 0
	for id in mats.keys():
		if idx >= 256:
			break
		var mi2 := MeshInstance3D.new()
		mi2.mesh = quad
		mi2.material_override = mats[id]
		mi2.position = Vector3(-3.0 + float(idx % 16) * 0.4, -3.0 + float(idx / 16) * 0.4, 0)
		_warm_viewport.add_child(mi2)
		idx += 1
	print("[Startup] shader warm materials=", idx)

## Staged boot behind the loading screen: spawn cells (staged phases
## within a per-frame budget), traffic/ped prebuilds (their managers),
## audio (worker thread), threaded preloads, shader warm. Progress is
## the real completion fraction of those stages.
## P10 integration: a manager whose script failed to parse (or that
## lacks the boot API) must read as "ready", never spam errors every
## frame from _process_boot (phase-3 flag: unguarded ped_mgr call).
func _mgr_ready(mgr: Node) -> bool:
	return mgr == null or not is_instance_valid(mgr) \
		or not mgr.has_method("startup_ready") or mgr.startup_ready()

func _process_boot() -> void:
	if _boot_done:
		return
	_request_boot_preloads()
	var t0 := Time.get_ticks_usec()
	while streamer.active_cells.size() < 25:
		streamer.update_streaming(hero.global_position, 1)
		if float(Time.get_ticks_usec() - t0) / 1000.0 >= 10.0:
			break
	if streamer.active_cells.size() >= 25 and _mgr_ready(traffic_mgr) and _mgr_ready(ped_mgr):
		_start_shader_warm()
	if _warm_frames_left > 0:
		_warm_frames_left -= 1
		if _warm_frames_left == 0 and _warm_viewport != null:
			_warm_viewport.queue_free()
			_warm_viewport = null
	if _game_ui:
		var status := "Loading city..."
		if streamer.active_cells.size() < 25:
			status = "Building city (%d/25)..." % streamer.active_cells.size()
		elif not _mgr_ready(traffic_mgr):
			status = "Preparing traffic..."
		elif not _mgr_ready(ped_mgr):
			status = "Waking pedestrians..."
		elif _boot_preload_progress() < 1.0:
			status = "Loading buildings..."
		elif _warm_frames_left != 0:
			status = "Warming shaders..."
		_game_ui.set_loading_progress(_boot_progress(), status)
	if _boot_ready():
		_boot_done = true
		_ensure_rehab()
		print("[Startup] playable_ms=", Time.get_ticks_msec(), " boot_ms=", Time.get_ticks_msec() - _boot_t0_ms)
		if _game_ui:
			_game_ui.finish_loading()

## Synchronous completion (auto-test harnesses / Start pressed during
## loading): the exact pre-item-1 synchronous world, in one call.
func finish_startup_now() -> void:
	if _boot_done:
		return
	_warm_frames_left = 0
	_boot_preload_paths.clear()
	streamer.update_streaming(hero.global_position, 25)
	_apply_shadow_filter_to_new_cells()
	if traffic_mgr.has_method("finish_startup_now"):
		traffic_mgr.finish_startup_now()
	if ped_mgr.has_method("finish_startup_now"):
		ped_mgr.finish_startup_now()
	if _game_audio and _game_audio.has_method("finish_startup_now"):
		_game_audio.finish_startup_now()
	# Phase 4 (remaining-errors): do NOT build_all far content here.
	# Interiors, gas stations and the rehab pieces (downtown Atlanta,
	# coastal palms/lights, cybertruck, yacht) are all distance-gated
	# and build on approach, before they can be seen; forcing every
	# one resident at spawn (the old synchronous world) was pure
	# texture/buffer retention plus a boot hitch when START is tapped
	# early. Nothing visible changes: each gate builds inside its
	# visibility range exactly as in staged boot.
	_ensure_rehab()
	_boot_done = true
	print("[Startup] playable_ms=", Time.get_ticks_msec(), " boot_ms=", Time.get_ticks_msec() - _boot_t0_ms, " (forced)")
	if _game_ui:
		_game_ui.finish_loading()

const _SHOWCASE_CENTRE := Vector2(550.0, -110.0)
const _SHOWCASE_BUILD_DIST := 470.0
const _SHOWCASE_FREE_DIST := 525.0 # Phase 4: props fade by 260 m from centre; free sooner, build 470 kept

func _update_showcase_streaming(focus_pos: Vector3) -> void:
	if OS.get_cmdline_user_args().has("--wsf-off"):
		return
	var d := Vector2(focus_pos.x, focus_pos.z).distance_to(_SHOWCASE_CENTRE)
	if _showcase == null and d <= _SHOWCASE_BUILD_DIST:
		_showcase = load("res://Scripts/CityV2/ShowcaseAvenue.gd").new()
		_showcase.name = "ShowcaseAvenue"
		add_child(_showcase)
		_showcase.setup(hero, hero_state, _gameplay, get_node_or_null("HUD"))
	elif _showcase != null and d > _SHOWCASE_FREE_DIST:
		remove_child(_showcase)
		_showcase.free() # PROF22 wsC immediate: queue_free overlapped rebuilds (return peak)
		_showcase = null

## PROF13 WS-G: a threaded preload that was requested but never built
## (player approached, then left) stayed pinned in the loader cache
## for the whole session — the retention wsE measured after downtown.
## Once the player is beyond the free radius with no module/pending
## build, retrieve-and-drop finished loads and re-arm the request.
## In-progress loads are left for the next 0.25 s tick (never block).
func _release_abandoned_preload(paths: Array) -> bool:
	for p in paths:
		if ResourceLoader.load_threaded_get_status(p) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return false
	_drain_threaded(paths)
	return true

## VRAM round 3: distance-stream the two heavy coastal modules.
## Preload (threaded) starts far out so the synchronous build inside each
## module's _ready hits the resource cache; the build radius is still
## hundreds of metres before any collider/sea-wall the player can touch.
## Freeing returns their textures/buffers to the allocator (verified:
## counters return to pre-load values), so the startup peak and the
## coastal-arrival peak both stay far below the old always-resident peak.
func _update_coastal_streaming(focus_pos: Vector3) -> void:
	var fp := Vector2(focus_pos.x, focus_pos.z)
	var d_district := fp.distance_to(_DISTRICT_CENTRE)
	if _coastal_district == null:
		if _district_pending == null and _district_preload_requested \
				and d_district > _DISTRICT_FREE_DIST \
				and _release_abandoned_preload(_DISTRICT_PATHS):
			_district_preload_requested = false
		if d_district <= _DISTRICT_PRELOAD_DIST and not _district_preload_requested:
			_district_preload_requested = true
			for p in _DISTRICT_PATHS:
				ResourceLoader.load_threaded_request(p)
		if _district_pending == null and d_district <= _DISTRICT_BUILD_START_DIST and _threaded_ready(_DISTRICT_PATHS, d_district, 500.0):
			_district_pending = load("res://Scripts/CityV2/CoastalDistrictModule.gd").new()
			_district_pending.name = "NewCoastalDistrict"
		if _district_pending != null:
			if d_district > _DISTRICT_FREE_DIST:
				_district_pending.free()
				_district_pending = null
				_district_preload_requested = false
				_drain_threaded(_DISTRICT_PATHS)
			else:
				# Detached sliced build+convert (item0 pattern); force-
				# complete only if the player is already very close.
				var budget := 4.0
				if d_district <= 600.0:
					budget = 12.0 # PROF13 WS-G: finish before 520 m visibility
				if d_district <= 420.0:
					budget = 1000000.0
				if _district_pending.call("prepare_step", budget):
					_coastal_district = _district_pending
					_district_pending = null
					add_child(_coastal_district)
	elif d_district > _DISTRICT_FREE_DIST:
		remove_child(_coastal_district)
		_coastal_district.free() # PROF22 wsC immediate release (return peak 594.4)
		_coastal_district = null
		_district_preload_requested = false
		_drain_threaded(_DISTRICT_PATHS)

	var d_villa := fp.distance_to(_VILLA_CENTRE)
	if _resort_villas == null:
		if _villa_pending == null and _villa_preload_requested \
				and d_villa > _VILLA_FREE_DIST \
				and _release_abandoned_preload([_VILLA_PATH]):
			_villa_preload_requested = false
		if d_villa <= _VILLA_PRELOAD_DIST and not _villa_preload_requested:
			_villa_preload_requested = true
			ResourceLoader.load_threaded_request(_VILLA_PATH)
		# PROF13 WS-G: force-start build at 435 m, before 400 m visibility.
		if _villa_pending == null and d_villa <= _VILLA_BUILD_START_DIST and _threaded_ready([_VILLA_PATH], d_villa, 435.0):
			_villa_pending = load("res://Scripts/CityV2/CoastalResortVillasModule.gd").new()
			_villa_pending.name = "CoastalResortVillas"
		if _villa_pending != null:
			if d_villa > _VILLA_FREE_DIST:
				_villa_pending.free()
				_villa_pending = null
				_villa_preload_requested = false
				_drain_threaded([_VILLA_PATH])
			else:
				var budget := 4.0
				if d_villa <= 470.0:
					budget = 12.0 # PROF13 WS-G: finish before 400 m visibility
				if d_villa <= 385.0:
					budget = 1000000.0
				if _villa_pending.call("prepare_step", budget):
					_resort_villas = _villa_pending
					_villa_pending = null
					add_child(_resort_villas)
	elif d_villa > _VILLA_FREE_DIST:
		remove_child(_resort_villas)
		_resort_villas.free() # PROF22 wsC immediate release
		_resort_villas = null
		_villa_preload_requested = false
		_drain_threaded([_VILLA_PATH])

## True when every threaded load finished, or when the player is so close
## that waiting is worse than a synchronous finish (teleport/fast approach).
## Phase 1 WS-A: a threaded load that is never retrieved with
## load_threaded_get() stays pinned in the ResourceLoader cache
## forever -- the coastal district / villa scenes (and their
## textures) survived module free and were the largest single
## long-session accumulation source. Retrieve-and-drop once loaded:
## the built module holds its own references while alive, and after
## free the resources can actually release.
func _drain_threaded(paths: Array) -> void:
	for p in paths:
		if ResourceLoader.load_threaded_get_status(p) == ResourceLoader.THREAD_LOAD_LOADED:
			ResourceLoader.load_threaded_get(p) # drop ref on purpose

func _threaded_ready(paths: Array, dist: float, force_dist: float) -> bool:
	if dist <= force_dist:
		_drain_threaded(paths)
		return true
	for p in paths:
		var st := ResourceLoader.load_threaded_get_status(p)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return false
	_drain_threaded(paths)
	return true

## P8-B2: expansion module lifecycle. Load when the focus nears
## either corridor (bridge approach / desert highway junction),
## stream its chunks by distance, free it entirely once the player
## is back inside the city so residency returns to the city level.
func _update_expansion_streaming(focus_pos: Vector3) -> void:
	var near_bridge := focus_pos.z < -480.0 and absf(focus_pos.x + 50.0) < 560.0
	var near_desert := focus_pos.z > 430.0 and focus_pos.x < -420.0
	if _expansion == null:
		if near_bridge or near_desert:
			_expansion = load("res://Scripts/CityV2/WorldExpansionModule.gd").new()
			_expansion.name = "WorldExpansion"
			add_child(_expansion)
			_expansion.update_streaming(focus_pos)
		return
	var deep_city := focus_pos.z > -380.0 and focus_pos.z < 380.0
	if deep_city and not near_bridge and not near_desert:
		remove_child(_expansion)
		_expansion.queue_free()
		_expansion = null
		return
	_expansion.update_streaming(focus_pos)

func _build_modern_hud() -> void:
	# Program 5 Item 5: professional HUD replaces the old bottom-right
	# debug card. Circular minimap top-left, mission banner top-centre,
	# weapon disc + money/stars top-right, speedo while driving.
	# The scene Panel/InfoLabel status line is debug-only now (F4).
	var hud := get_node_or_null("HUD")
	if hud == null:
		return
	var dbg_panel := hud.get_node_or_null("Panel")
	if dbg_panel:
		dbg_panel.visible = false
		# Debug line sits below the minimap/pills when toggled on (F4).
		dbg_panel.offset_left = 14.0
		dbg_panel.offset_top = 306.0
		dbg_panel.offset_right = 774.0
		dbg_panel.offset_bottom = 346.0
	if minimap:
		minimap.set_anchors_preset(Control.PRESET_TOP_LEFT)
		minimap.offset_left = 14.0
		minimap.offset_top = 12.0
		minimap.offset_right = 212.0
		minimap.offset_bottom = 210.0
	_pro_hud = ProfessionalHUDScript.new()
	_pro_hud.name = "ProfessionalHUD"
	hud.add_child(_pro_hud)
	_pro_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Vehicle interact prompt: dark pill, bottom-centre above touch row.
	_hud_veh_prompt_lbl = Label.new()
	_hud_veh_prompt_lbl.name = "VehicleInteractPrompt"
	_hud_veh_prompt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud_veh_prompt_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hud_veh_prompt_lbl.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_hud_veh_prompt_lbl.offset_left = 340.0
	_hud_veh_prompt_lbl.offset_right = -340.0
	_hud_veh_prompt_lbl.offset_top = -196.0
	_hud_veh_prompt_lbl.offset_bottom = -156.0
	_hud_veh_prompt_lbl.add_theme_font_size_override("font_size", 19)
	_hud_veh_prompt_lbl.add_theme_color_override("font_color", Color(1.0, 0.94, 0.60))
	var pill := StyleBoxFlat.new()
	pill.bg_color = Color(0.04, 0.06, 0.09, 0.78)
	pill.border_color = Color(1.0, 0.80, 0.30, 0.55)
	pill.set_border_width_all(1)
	pill.set_corner_radius_all(999)
	pill.anti_aliasing = true
	_hud_veh_prompt_lbl.add_theme_stylebox_override("normal", pill)
	_hud_veh_prompt_lbl.visible = false
	hud.add_child(_hud_veh_prompt_lbl)

## Item 5: gather one HUD state snapshot for ProfessionalHUD.
## Called at ~10 Hz from _process; reads only public state of the
## crime / mission / police / map / services systems.
func _feed_professional_hud(spd_now: int, focus_pos: Vector3, facing_yaw: float) -> void:
	if _pro_hud == null:
		return
	var director: Node = _gameplay
	var missions: Node = director.get("missions") if director else null
	var police: Node = director.get("police") if director else null
	var map_system: Node = missions.get("map_system") if missions else null
	var hp_frac := 1.0
	var wid := 0
	var mag := 0
	var reserve := 0
	var weapon_ar := "Fists"
	var reloading := false
	if _crime_sys:
		hp_frac = clampf(_crime_sys.player_hp / maxf(_crime_sys.player_max_hp, 1.0), 0.0, 1.0)
		wid = _crime_sys.current_weapon
		if wid >= 0 and wid < _crime_sys.weapons.size():
			var w: Dictionary = _crime_sys.weapons[wid]
			mag = int(w.get("mag", 0))
			reserve = int(w.get("reserve", 0))
			weapon_ar = str(w.get("name_ar", weapon_ar))
		reloading = bool(_crime_sys.get("_reloading"))
	var armor_v := int(pickup_system.call("get_armor")) if pickup_system else 0
	# Banner: active chain mission > active services mission > next giver.
	var banner_show := false
	var banner_title := ""
	var banner_desc := ""
	var banner_target := Vector3.ZERO
	var banner_timer := -1.0
	var next_pos := Vector3.ZERO
	var has_next := false
	if missions:
		var states: Array = missions.call("mission_states")
		for st in states:
			if str(st.get("state", "")) == "available" and not has_next:
				has_next = true
				next_pos = st.get("pos", Vector3.ZERO)
		if bool(missions.call("is_active")):
			var dbg: Dictionary = missions.call("mission_debug")
			banner_show = true
			banner_desc = str(dbg.get("objective", ""))
			banner_timer = float(dbg.get("timer", -1.0))
			banner_target = missions.call("objective_target")
			for st in states:
				if str(st.get("id", "")) == str(dbg.get("id", "")):
					banner_title = str(st.get("name", st.get("name_ar", "")))
		elif missions.has_method("story_banner") \
				and bool(missions.call("story_banner").get("show", false)):
			# Phase 9: story objective owns the banner between jobs.
			var sb: Dictionary = missions.call("story_banner")
			banner_show = true
			banner_title = str(sb.get("title", ""))
			banner_desc = str(sb.get("desc", ""))
			banner_target = sb.get("target", Vector3.ZERO)
			banner_timer = float(sb.get("timer", -1.0))
			has_next = true
			next_pos = banner_target
		elif has_next:
			for st in states:
				if str(st.get("state", "")) == "available":
					banner_show = true
					# P8-1: was hardcoded Arabic (name_ar/giver_ar) even in
					# English mode; mission_states() already localizes
					# name/giver/difficulty, so use those + t() chrome.
					banner_title = Localization.t("Next Mission: ", "Next Mission: ") + str(st.get("name", ""))
					banner_desc = Localization.t("Meet %s (%s) at the gold marker — Reward %d CR", "Meet %s (%s) at the gold marker — Reward %d CR") % [
						str(st.get("giver", "")), str(st.get("difficulty", "")),
						int(st.get("reward", 0))]
					banner_target = next_pos
					break
	if not banner_show and _services_missions:
		var mi: Dictionary = _services_missions.get_active_mission_info()
		if bool(mi.get("active", false)):
			banner_show = true
			banner_title = str(mi.get("title", ""))
			banner_desc = Localization.t("Head to the orange marker on the map", "Head to the orange marker on the map")
			banner_target = mi.get("target", Vector3.ZERO)
	var banner_dist := 0
	var banner_bearing := 0.0
	if banner_show:
		var to_t := Vector2(banner_target.x - focus_pos.x, banner_target.z - focus_pos.z)
		banner_dist = int(round(to_t.length()))
		if to_t.length() > 0.5:
			var fwd := Vector2(-sin(facing_yaw), -cos(facing_yaw))
			var t := to_t.normalized()
			banner_bearing = atan2(fwd.x * t.y - fwd.y * t.x, fwd.dot(t))
	# Slice B: speedo/radio only while actually driving, not
	# during the enter/exit clips.
	var in_vehicle := hero_state != null and hero_state.state in [
		HeroStateControllerScript.HeroState.ON_BIKE,
		HeroStateControllerScript.HeroState.ON_CAR,
		HeroStateControllerScript.HeroState.ON_SCOOTER,
		HeroStateControllerScript.HeroState.ON_BOAT]
	_pro_hud.set_state({
		"show_hud": _game_ui != null and _game_ui.game_started,
		"hp_frac": hp_frac,
		"cash": _services_missions.get_cash() if _services_missions else 0,
		"clock": _atmosphere.get_time_string() if _atmosphere else "",
		"wanted": _crime_sys.wanted_level if _crime_sys else 0,
		"escaping": police != null and bool(police.get("escaping")),
		"weapon_id": wid, "weapon_name_ar": weapon_ar,
		"mag": mag, "reserve": reserve, "reloading": reloading,
		"in_vehicle": in_vehicle, "speed_kmh": spd_now,
		"fuel_pct": _services_missions.get_fuel_pct() if _services_missions else 100.0,
		"vehicle_hp_pct": _services_missions.get_bike_hp() if _services_missions else 100.0,
		"banner_show": banner_show, "banner_title": banner_title,
		"banner_desc": banner_desc, "banner_dist": banner_dist,
		"banner_bearing": banner_bearing, "banner_timer": banner_timer,
		"collect_found": int(map_system.call("found_count")) if map_system else 0,
		"collect_total": int(map_system.call("total_count")) if map_system else 50,
		"district_ar": minimap.call("get_district_ar") if minimap and minimap.has_method("get_district_ar") else "",
		"district_en": minimap.call("get_district_en") if minimap and minimap.has_method("get_district_en") else "",
	})
	# Minimap extended markers at the same cadence.
	if minimap and minimap.has_method("set_hud_state"):
		var police_pos: Array = []
		if police and police.has_method("active_cars"):
			for car_node in police.call("active_cars"):
				if is_instance_valid(car_node):
					police_pos.append((car_node as Node3D).global_position)
		var collectibles: Array = []
		if map_system:
			var found: Array = map_system.call("found_ids")
			var cols: Array = map_system.get("COLLECTIBLES")
			for i in cols.size():
				var c: Array = cols[i]
				collectibles.append(Vector4(float(c[0]), float(c[2]),
					float(c[3]), 1.0 if found.has(i) else 0.0))
		minimap.set_hud_state(hp_frac, clampf(armor_v / 100.0, 0.0, 1.0),
			police_pos, Vector3(568.5, 0.0, -158.0),
			has_next, next_pos, collectibles)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_rmb_held = false
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

var _bike_touch_index: int = -1
const BIKE_TOUCH_SENS_X: float = 0.0050
const BIKE_TOUCH_SENS_Y: float = 0.0040

func _unhandled_input(event: InputEvent) -> void:
	# P6-10 photo mode: [P] hides the whole HUD for clean screenshots
	# of the living city; press again to restore. Zero cost when off.
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_P:
		photo_mode = not photo_mode
		var hud_layer := get_node_or_null("HUD")
		if hud_layer:
			hud_layer.visible = not photo_mode
		return
	# Item 5: debug HUD (status line) hidden in normal play, F4 toggles.
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_F4:
		_debug_hud = not _debug_hud
		var dbg_panel := get_node_or_null("HUD/Panel")
		if dbg_panel:
			dbg_panel.visible = _debug_hud
		return
	# Global Mouse Capture on click during active gameplay (Esc is owned by GameFlowUI Pause)
	if _game_ui and _game_ui.game_started and not _game_ui.is_paused:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	var on_bike := hero_state != null and hero_state.state == HeroStateControllerScript.HeroState.ON_BIKE
	if not on_bike:
		_bike_touch_index = -1
		return

	# Touch orbit camera on bike (right 55% of screen)
	if event is InputEventScreenTouch:
		if event.pressed:
			var vp_size := get_viewport().get_visible_rect().size
			if _bike_touch_index == -1 and event.position.x >= vp_size.x * 0.45:
				_bike_touch_index = event.index
				get_viewport().set_input_as_handled()
				return
		else:
			if event.index == _bike_touch_index:
				_bike_touch_index = -1
				get_viewport().set_input_as_handled()
				return

	if event is InputEventScreenDrag and event.index == _bike_touch_index:
		_bike_cam_yaw -= event.relative.x * BIKE_TOUCH_SENS_X
		_bike_cam_pitch = clampf(_bike_cam_pitch - event.relative.y * BIKE_TOUCH_SENS_Y, BIKE_CAM_PITCH_MIN, BIKE_CAM_PITCH_MAX)
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_rmb_held = event.pressed
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if event.pressed else Input.MOUSE_MODE_VISIBLE
			return
		elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_rmb_held = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	if event is InputEventMouseMotion:
		_bike_cam_yaw -= event.relative.x * BIKE_CAM_SENS_X
		_bike_cam_pitch = clampf(_bike_cam_pitch - event.relative.y * BIKE_CAM_SENS_Y, BIKE_CAM_PITCH_MIN, BIKE_CAM_PITCH_MAX)

func _process(_delta: float) -> void:
	_process_boot()
	var on_bike := hero_state != null and hero_state.state == HeroStateControllerScript.HeroState.ON_BIKE
	if on_bike and bike and bike.chase_cam:
		var pivot_local := Vector3(0.0, 1.25, 0.0)
		var cam_rot := Basis(Vector3.UP, _bike_cam_yaw) * Basis(Vector3.RIGHT, _bike_cam_pitch)
		var cam_offset := cam_rot * Vector3(0.0, 0.0, BIKE_CAM_DIST)
		var pivot_world := bike.to_global(pivot_local)
		var desired_world := bike.to_global(pivot_local + cam_offset)
		var space := get_world_3d().direct_space_state
		var q := PhysicsRayQueryParameters3D.create(pivot_world, desired_world, 1)
		q.exclude = [bike.get_rid()]
		if hero:
			q.exclude.append(hero.get_rid())
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var hit_pos: Vector3 = hit["position"]
			var safe_dir := (hit_pos - pivot_world)
			var dist := maxf(safe_dir.length() - 0.30, 0.9)
			desired_world = pivot_world + safe_dir.normalized() * dist
		bike.chase_cam.global_position = bike.chase_cam.global_position.lerp(desired_world, clampf(14.0 * _delta, 0.0, 1.0))
		bike.chase_cam.look_at(pivot_world, Vector3.UP)

	var focus_pos := hero.global_position
	if on_bike and bike:
		focus_pos = bike.global_position
	elif hero_state and hero_state.state == HeroStateControllerScript.HeroState.ON_CAR and is_instance_valid(hero_state.active_car):
		focus_pos = hero_state.active_car.global_position
	elif hero_state and hero_state.state == HeroStateControllerScript.HeroState.ON_SCOOTER and is_instance_valid(_scooter):
		focus_pos = _scooter.global_position
	elif hero_state and hero_state.state == HeroStateControllerScript.HeroState.ON_BOAT and is_instance_valid(_boat):
		focus_pos = _boat.global_position
	if focus_anchor:
		focus_anchor.global_position = focus_pos
	# Program 4 Phase A1 watchdog: any set-position warp by code that
	# does not route through TeleportService (GameFlowUI save load,
	# future mission warps) is caught here the same frame — focus
	# jumped implausibly far, or the focus cell is not built — and the
	# world is force-built around the destination before the hero can
	# fall through it. Legit driving moves < 3 m/frame even at top
	# speed, so an 80 m jump is unambiguously a teleport.
	if _boot_done and teleport_service:
		var jumped := _have_prev_focus and focus_pos.distance_to(_prev_focus_pos) > 80.0
		var cell_missing := not streamer.active_cells.has(streamer.grid_data.world_to_cell(focus_pos))
		if jumped or cell_missing:
			teleport_service.ensure_world_around(focus_pos, jumped)
		# Fall rescue: never leave the hero under the world.
		_safe_pos_timer -= _delta
		if hero and hero.is_on_floor() and _safe_pos_timer <= 0.0:
			_safe_pos_timer = 1.0
			_last_safe_pos = hero.global_position
		if hero and hero.global_position.y < -8.0 and not hero.is_seated:
			teleport_service.teleport_hero(_last_safe_pos + Vector3(0, 0.5, 0))
	_prev_focus_pos = focus_pos
	_have_prev_focus = true
	streamer.update_streaming(focus_pos)
	_coastal_stream_timer -= _delta
	if _coastal_stream_timer <= 0.0 or _district_pending != null or _villa_pending != null:
		_coastal_stream_timer = 0.25
		_update_coastal_streaming(focus_pos)
		_update_showcase_streaming(focus_pos)
	if streamer.total_loaded_events != _last_streamer_loaded_events:
		_last_streamer_loaded_events = streamer.total_loaded_events
		_apply_shadow_filter_to_new_cells()
	_update_expansion_streaming(focus_pos)
	if _coastal_district != null:
		_coastal_district.update_distance_culling(focus_pos)
	if _resort_villas != null:
		_resort_villas.update_distance_culling(focus_pos)
	if _task17_24_rehab != null:
		_task17_24_rehab.update_distance_culling(focus_pos)
	if _atmosphere != null:
		_atmosphere.update_listener_position(focus_pos)
		var night_now: bool = _atmosphere.is_night() if _atmosphere.has_method("is_night") else false
		var rain_now: bool = (_atmosphere.weather == 2)
		if bike and bike.has_method("set_headlight_enabled"):
			if bike.headlight_on != night_now and not Input.is_key_pressed(KEY_L):
				bike.set_headlight_enabled(night_now)
		# Car headlight auto-sync (mirrors the bike): the player's active car
		# gets LOW beam at night and OFF at dawn. A fresh L press latches a
		# manual override for this night/day; the latch clears when the
		# active car changes or night/day flips, so the auto-sync re-arms.
		var _active_car: Node = null
		if hero_state and hero_state.state == HeroStateControllerScript.HeroState.ON_CAR and is_instance_valid(hero_state.active_car):
			_active_car = hero_state.active_car
		if _active_car != _car_headlight_car:
			_car_headlight_car = _active_car
			_car_headlight_manual = false
		if _active_car != null and _active_car.has_method("set_headlight_mode"):
			var _l_now := Input.is_key_pressed(KEY_L)
			if _l_now and not _car_l_pressed_prev:
				_car_headlight_manual = true
			_car_l_pressed_prev = _l_now
			if not _car_headlight_manual:
				var _want := 1 if night_now else 0
				if int(_active_car.get("headlight_mode")) != _want:
					_active_car.call("set_headlight_mode", _want)
		if night_now != _car_headlight_last_night:
			_car_headlight_last_night = night_now
			_car_headlight_manual = false
		var rain_int: int = 1 if rain_now else 0
		if rain_int != _last_rain_state:
			_last_rain_state = rain_int
			if streamer and streamer.cell_builder and streamer.cell_builder.has_method("set_rain_wetness"):
				streamer.cell_builder.set_rain_wetness(rain_now)
			var ocean := get_node_or_null("OceanHorizonV2")
			if ocean and ocean.has_method("set_atmosphere_state"):
				ocean.set_atmosphere_state(night_now, rain_now)

	if minimap and minimap.has_method("update_player"):
		# Item 5: minimap rotates with the driven vehicle / hero facing.
		var facing_yaw: float = hero.model_root.rotation.y if hero and hero.model_root else 0.0
		if on_bike and bike:
			facing_yaw = bike.rotation.y
		elif hero_state and hero_state.state == HeroStateControllerScript.HeroState.ON_CAR \
				and is_instance_valid(hero_state.active_car):
			facing_yaw = hero_state.active_car.rotation.y
		elif hero_state and hero_state.state == HeroStateControllerScript.HeroState.ON_SCOOTER \
				and is_instance_valid(_scooter):
			facing_yaw = _scooter.rotation.y
		elif hero_state and hero_state.state == HeroStateControllerScript.HeroState.ON_BOAT \
				and is_instance_valid(_boat):
			facing_yaw = _boat.rotation.y
		_facing_yaw = facing_yaw
		_minimap_marker_timer -= _delta
		if _minimap_marker_timer <= 0.0:
			_minimap_marker_timer = 0.25
			if _services_missions and minimap.has_method("set_markers"):
				var has_target := false
				var target := Vector3.ZERO
				var missions_node: Node = _gameplay.get("missions") if _gameplay else null
				if missions_node and bool(missions_node.call("is_active")):
					has_target = true
					target = missions_node.call("objective_target")
				else:
					var minfo: Dictionary = _services_missions.get_active_mission_info()
					has_target = bool(minfo.get("active", false))
					target = minfo.get("target", Vector3.ZERO)
				minimap.set_markers(_services_missions.get_station_positions(),
					has_target, target)
		minimap.update_player(focus_pos, facing_yaw)

	_hud_prompt_timer -= _delta
	if _hud_prompt_timer <= 0.0:
		_hud_prompt_timer = 0.08
		if _hud_veh_prompt_lbl and hero_state:
			var vp_txt: String = hero_state.get_nearest_interact_prompt()
			_hud_veh_prompt_lbl.text = vp_txt
			_hud_veh_prompt_lbl.visible = (vp_txt != "")

	# Round-10 Fix 3: ONE speed value for both HUD readouts. The card and
	# the top-left status line used to compute the speed in two separate
	# blocks; they now share this single computation, so the two can never
	# disagree. In ON_CAR the value comes from the driven car (the seated
	# hero's own velocity is ~0), with a defensive fallback to the car
	# body's physics velocity if the car's speed bookkeeping reads 0
	# while the body is actually moving.
	var spd_now: int = 0
	if hero_state and hero_state.state == HeroStateControllerScript.HeroState.ON_BOAT and is_instance_valid(_boat):
		spd_now = int(round(_boat.get_speed_kmh()))
	elif on_bike and bike:
		spd_now = int(round(bike.get_speed_kmh()))
	elif hero_state and hero_state.state == HeroStateControllerScript.HeroState.ON_CAR and is_instance_valid(hero_state.active_car):
		spd_now = int(round(hero_state.active_car.get_speed_kmh()))
		if spd_now == 0:
			var cv := Vector2(hero_state.active_car.velocity.x, hero_state.active_car.velocity.z).length() * 3.6
			spd_now = int(round(cv))
	elif hero:
		spd_now = int(round(Vector2(hero.velocity.x, hero.velocity.z).length() * 3.6))

	# Item 5: professional HUD feed at ~10 Hz (banner/weapon/stars/
	# money/speedo/minimap markers). The old card readouts are gone;
	# the text status line below is debug-only (F4).
	_hud_feed_timer -= _delta
	if _hud_feed_timer <= 0.0:
		_hud_feed_timer = 0.10
		_feed_professional_hud(spd_now, focus_pos, _facing_yaw)

	if _debug_hud and hud_label and hero and bike and hero_state:
		var gx_gz: Vector2i = streamer.grid_data.world_to_cell(focus_pos)
		var sprint_tag: String = " [SPRINT]" if (not on_bike and Input.is_key_pressed(KEY_SHIFT) and spd_now > 13) else ""
		var car_cnt: int = traffic_mgr._pool.size() if (traffic_mgr and "_pool" in traffic_mgr) else 0
		var ped_cnt: int = ped_mgr.get_active_count() if (ped_mgr and ped_mgr.has_method("get_active_count")) else 0
		var atm_tag := "%s %s" % [_atmosphere.get_time_string(), _atmosphere.get_weather_name()] if _atmosphere else ""
		var msn_tag := _services_missions.get_mission_hud_text() if _services_missions else ""
		hud_label.text = "%s | (%d,%d) | %d km/h%s | Cars:%d Peds:%d | %s | FPS:%d\n%s" % [
			hero_state.get_state_name(),
			gx_gz.x, gx_gz.y,
			spd_now, sprint_tag, car_cnt, ped_cnt, atm_tag,
			int(Engine.get_frames_per_second()),
			msn_tag
		]

# Phase G perf: small street decor is sub-pixel beyond ~260 m; culling
# those whole-cell batches by visibility range cuts draw calls at the
# far corners of the 5x5 streamer window with no visible pop at
# gameplay distances. Larger no-cast decor gets 340 m.
const SMALL_DECOR_NAMES := [
	"Batch_YellowLines", "Batch_WhiteLines", "Batch_SignalGreen",
	"Batch_SignalRed", "Batch_Benches", "Batch_MetalFurniture",
	"Batch_CoastalBollards", "Batch_PromenadeBollards",
	"Batch_BeachUmbrellas", "Batch_StreetCurbs", "Batch_TactilePaving",
	"Batch_TrafficSigns", "Batch_ManholesAndDrains", "Batch_HazardCurbs",
	"Batch_WallACUnits", "Batch_BalconyGlass"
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
				ch.visibility_range_end = 260.0 if SMALL_DECOR_NAMES.has(ch.name) else 340.0
				ch.visibility_range_end_margin = 20.0

## Phase G touch audit: joystick + JUMP/BRK + MOUNT/CAR + ATTACK +
## WEAPON + RELOAD + PAUSE already exist (MobileTouchControls), radio
## (Phase E) and map (Phase D) buttons exist. Missing was AIM (the
## director aims on held RMB) — added here with TAXI + quality cycle,
## in a row above the existing right-side button grid.
func _build_phase_g_touch_buttons(hud: Node) -> void:
	if hud == null:
		return
	var row := HBoxContainer.new()
	row.name = "PhaseGTouchButtons"
	row.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.offset_left = 380.0
	row.offset_right = -380.0
	row.offset_top = -62.0
	row.offset_bottom = -16.0
	row.add_theme_constant_override("separation", 10)
	hud.add_child(row)
	var taxi := _hud_pill_button("TouchTaxi", Localization.t("Taxi", "Taxi"))
	taxi.pressed.connect(func() -> void:
		if pickup_system:
			pickup_system.call("toggle_taxi"))
	row.add_child(taxi)
	var qual := _hud_pill_button("TouchQuality", Localization.t("Quality", "Quality"))
	qual.pressed.connect(func() -> void:
		if settings_system:
			settings_system.call("cycle_quality")
			qual.text = Localization.t("Quality: ", "Quality: ") + str(settings_system.call("quality_name")))
	row.add_child(qual)

func _hud_pill_button(btn_name: String, text: String) -> Button:
	var b := Button.new()
	b.name = btn_name
	b.text = text
	b.custom_minimum_size = Vector2(96, 42)
	b.add_theme_font_size_override("font_size", 16)
	b.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	for state_name in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.08, 0.10, 0.14, 0.42 if state_name == "normal" else 0.62)
		sb.border_color = Color(1, 1, 1, 0.35)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(999)
		sb.anti_aliasing = true
		b.add_theme_stylebox_override(state_name, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.focus_mode = Control.FOCUS_NONE
	return b

func _send_rmb(pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_RIGHT
	ev.pressed = pressed
	Input.parse_input_event(ev)

func _exit_tree() -> void:
	TrafficVehicleV4._shared_brake_mat = null
	ArchitectureTextureGenerator._cached_storefront_mat = null
	ArchitectureTextureGenerator._cached_awning_mat = null
	ArchitectureTextureGenerator._cached_roof_equip_mat = null
	ArchitectureTextureGenerator._cached_travertine_mat = null
	ArchitectureTextureGenerator._cached_balcony_glass_mat = null
	ArchitectureTextureGenerator._cached_wall_ac_mat = null
	InteriorTextureGenerator._cached_atlas_mat = null
	InteriorTextureGenerator._cached_door_glass_mat = null
	InteriorTextureGenerator._cached_interior_wood_mat = null
	InteriorTextureGenerator._cached_interior_metal_mat = null
	InteriorTextureGenerator._cached_wall_plaster_mat = null
	InteriorTextureGenerator._cached_sign_mats.clear()
	InteriorTextureGenerator._cached_blade_mats.clear()
	StreetTextureGenerator._cached_sign_mat = null
	StreetTextureGenerator._cached_manhole_mat = null
	StreetTextureGenerator._cached_curb_mat = null
	StreetTextureGenerator._cached_tactile_mat = null
	StreetTextureGenerator._cached_hazard_mat = null

# ============================================================
# P9-WS3 task 10 -- world signposting + guided opening route.
# Ashraf still could not see/find the diverse endless city: from
# spawn there was no cue that Harbor Bridge (north-west), the
# Desert Highway (south-west) or the Marina boat to Port Umbra
# (east) exist. One guide gantry over the spawn avenue, direction
# signs at the first junctions and along each route, and coloured
# ground chevrons for the first stretch (blue = north to bridge /
# marina junction, orange = south to desert). Two batched draw
# calls total (atlas faces + vertex-colour boards/posts/chevrons),
# no colliders (posts stand on sidewalk edges), English only.
# Atlas: Assets/CityV2/Textures/ws3_direction_signs.png (in-house).
# ============================================================
const _WS3_SIGN_CELLS := {
	"guide": Rect2(0.0, 0.0, 0.5, 0.5),
	"bridge_up": Rect2(0.5, 0.0, 0.5, 0.25),
	"bridge_left": Rect2(0.5, 0.25, 0.5, 0.25),
	"marina_right": Rect2(0.5, 0.5, 0.5, 0.25),
	"desert_down": Rect2(0.5, 0.75, 0.5, 0.25),
	"desert_left": Rect2(0.0, 0.5, 0.5, 0.25),
	"corniche_left": Rect2(0.0, 0.75, 0.5, 0.25),
}

func _build_ws3_signposting() -> void:
	var root := Node3D.new()
	root.name = "WS3Signposting"
	add_child(root)
	var st_face := SurfaceTool.new()
	st_face.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_board := SurfaceTool.new()
	st_board.begin(Mesh.PRIMITIVE_TRIANGLES)
	st_board.set_color(Color.WHITE)
	# [cell, centre, yaw_deg (face normal), width, height, post_ground_y]
	var signs := [
		# Guide gantry over the spawn avenue, facing the spawn point.
		["guide", Vector3(550, 6.6, -208), 0.0, 11.0, 5.5],
		# First junction north of spawn: bridge straight, marina right.
		["bridge_up", Vector3(541, 3.6, -238), 0.0, 7.0, 1.75],
		["marina_right", Vector3(559, 3.6, -238), 0.0, 7.0, 1.75],
		# Southbound from spawn toward the desert route.
		["desert_down", Vector3(559, 3.6, -112), 180.0, 7.0, 1.75],
		# North ring road, westbound: bridge + corniche turns.
		["bridge_left", Vector3(170, 3.6, -741), 90.0, 7.0, 1.75],
		["corniche_left", Vector3(-170, 3.6, -741), 90.0, 7.0, 1.75],
		# East street to the marina / Port Umbra boat.
		["marina_right", Vector3(750, 3.6, -259), -90.0, 7.0, 1.75],
		["marina_right", Vector3(895, 3.6, -259), -90.0, 7.0, 1.75],
		# South ring road westbound + desert highway entry.
		["desert_left", Vector3(-350, 3.6, 741), 90.0, 7.0, 1.75],
		["desert_left", Vector3(-650, 3.6, 741), 90.0, 7.0, 1.75],
		["desert_down", Vector3(-741, 3.6, 640), 180.0, 7.0, 1.75],
	]
	for s in signs:
		var centre: Vector3 = s[1]
		var yaw := deg_to_rad(float(s[2]))
		var w := float(s[3])
		var h := float(s[4])
		var basis := Basis(Vector3.UP, yaw)
		# Backing board + posts (vertex-colour batch).
		_ws3_box(st_board, Transform3D(basis, centre),
			Vector3(0, 0, -0.09), Vector3(w + 0.24, h + 0.24, 0.16),
			Color(0.16, 0.20, 0.24))
		var post_top := centre.y - h * 0.5
		for px in [-w * 0.36, w * 0.36]:
			var post_c := centre + basis * Vector3(px, 0, -0.09)
			_ws3_box(st_board, Transform3D(basis,
				Vector3(post_c.x, post_top * 0.5, post_c.z)),
				Vector3.ZERO, Vector3(0.22, post_top, 0.22),
				Color(0.42, 0.46, 0.50))
		# Atlas face.
		var r: Rect2 = _WS3_SIGN_CELLS[s[0]]
		var hw := w * 0.5
		var hh := h * 0.5
		var corners := [Vector3(-hw, -hh, 0), Vector3(hw, -hh, 0),
			Vector3(hw, hh, 0), Vector3(-hw, hh, 0)]
		var uvs := [Vector2(r.position.x, r.position.y + r.size.y),
			Vector2(r.position.x + r.size.x, r.position.y + r.size.y),
			Vector2(r.position.x + r.size.x, r.position.y),
			Vector2(r.position.x, r.position.y)]
		var nrm := basis * Vector3(0, 0, 1)
		for idx in [0, 1, 2, 0, 2, 3]:
			st_face.set_normal(nrm)
			st_face.set_uv(uvs[idx])
			st_face.add_vertex(centre + basis * corners[idx])
	# Guided opening route chevrons on the spawn sidewalk: blue north
	# (bridge / marina junction), orange south (desert route).
	for i in range(5):
		_ws3_chevron(st_board, Vector3(559.8, 0.27, -192.0 - i * 12.0),
			-1.0, Color(0.20, 0.55, 1.0))
	for i in range(3):
		_ws3_chevron(st_board, Vector3(559.8, 0.27, -160.0 + i * 12.0),
			1.0, Color(1.0, 0.55, 0.15))
	var face_mat := StandardMaterial3D.new()
	face_mat.albedo_texture = load(
		"res://Assets/CityV2/Textures/ws3_direction_signs.png")
	face_mat.roughness = 0.55
	face_mat.emission_enabled = true
	face_mat.emission_texture = face_mat.albedo_texture
	# PROF21 wsG: 0.30 -> 0.15, signs stay readable landmarks without
	# the orange desert face glowing salmon under sun+ambient.
	face_mat.emission_energy_multiplier = 0.15
	face_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var face_mi := MeshInstance3D.new()
	face_mi.name = "DirectionSignFaces"
	face_mi.mesh = st_face.commit()
	face_mi.material_override = face_mat
	face_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	face_mi.custom_aabb = AABB(Vector3(-900, 0, -900), Vector3(1900, 30, 1900))
	root.add_child(face_mi)
	var board_mat := StandardMaterial3D.new()
	board_mat.vertex_color_use_as_albedo = true
	board_mat.roughness = 0.7
	var board_mi := MeshInstance3D.new()
	board_mi.name = "DirectionSignBoards"
	board_mi.mesh = st_board.commit()
	board_mi.material_override = board_mat
	board_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	board_mi.custom_aabb = AABB(Vector3(-900, 0, -900), Vector3(1900, 30, 1900))
	root.add_child(board_mi)

func _ws3_box(st: SurfaceTool, xf: Transform3D, local_c: Vector3,
		size: Vector3, tint: Color) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var faces := [
		[Vector3(0, 0, 1), Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz), Vector3(hx, hy, hz), Vector3(-hx, hy, hz)],
		[Vector3(0, 0, -1), Vector3(hx, -hy, -hz), Vector3(-hx, -hy, -hz), Vector3(-hx, hy, -hz), Vector3(hx, hy, -hz)],
		[Vector3(1, 0, 0), Vector3(hx, -hy, hz), Vector3(hx, -hy, -hz), Vector3(hx, hy, -hz), Vector3(hx, hy, hz)],
		[Vector3(-1, 0, 0), Vector3(-hx, -hy, -hz), Vector3(-hx, -hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, hy, -hz)],
		[Vector3(0, 1, 0), Vector3(-hx, hy, hz), Vector3(hx, hy, hz), Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz)],
		[Vector3(0, -1, 0), Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz), Vector3(hx, -hy, hz), Vector3(-hx, -hy, hz)],
	]
	st.set_color(tint)
	for f in faces:
		var n: Vector3 = xf.basis * f[0]
		for idx in [1, 2, 3, 1, 3, 4]:
			st.set_normal(n)
			st.add_vertex(xf * (local_c + f[idx]))
	st.set_color(Color.WHITE)

func _ws3_chevron(st: SurfaceTool, centre: Vector3, dir_z: float,
		tint: Color) -> void:
	# Flat ground arrowhead pointing along dir_z (-1 north, +1 south).
	var tip := centre + Vector3(0, 0, dir_z * 1.15)
	var left := centre + Vector3(-0.85, 0, -dir_z * 0.75)
	var right := centre + Vector3(0.85, 0, -dir_z * 0.75)
	var notch := centre + Vector3(0, 0, -dir_z * 0.25)
	st.set_color(tint)
	st.set_normal(Vector3.UP)
	for v in [tip, left, notch, tip, notch, right]:
		st.add_vertex(v)
	st.set_color(Color.WHITE)
