extends Node

# PROF12 WS-A: same script resource every spawner preloads, so its
# static _scene_cache below is the shared one (trim access only).
const _CharacterBodies := preload("res://Scripts/Animation/CharacterBodies.gd")

# 0:  (Buttons), 1:  (Swipe), 2:   (Tilt)
var control_type: int = 0
var score: int = 0 # Current run score

var total_coins: int = 0
var high_score: float = 0.0
const SAVE_FILE = "user://moto_save.dat"

#     (  )
var selected_hero_path: String = "res://Running2.fbx"

var master_run_anim: Animation = null
var master_skeleton_path: String = ""

var sfx_players: Dictionary = {}
var _last_sfx_ms: Dictionary = {}

func _ensure_audio_buses() -> void:
	for bus_def in [
		{"name": "Music", "db": -8.0},
		{"name": "SFX", "db": -4.0},
		{"name": "Ambient", "db": -10.0}
	]:
		var idx := AudioServer.get_bus_index(bus_def["name"])
		if idx == -1:
			idx = AudioServer.bus_count
			AudioServer.add_bus(idx)
			AudioServer.set_bus_name(idx, bus_def["name"])
			AudioServer.set_bus_send(idx, "Master")
		AudioServer.set_bus_volume_db(idx, bus_def["db"])

func _ready():
	# Phase 6 WS-C frame pacing (Android): cap at 60 fps with vsync so
	# 90/120 Hz panels do not burn GPU/battery rendering frames the
	# simulation (60 Hz physics) cannot use; steadier frame times and
	# less thermal throttling on modern phones. Desktop test unaffected.
	if OS.has_feature("android"):
		Engine.max_fps = 60
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
	_ensure_audio_buses()
	_request_startup_preloads()
	load_game()
	
	# Load sound effects
	var audio_files = {
		"coin": "res://Assets/Audio/coin.mp3",
		"crash": "res://Assets/Audio/crash.mp3",
		"game_over": "res://Assets/Audio/gameover.mp3",
		"magnet": "res://Assets/Audio/balloon.mp3",
		"balloon": "res://Assets/Audio/balloon.mp3",
	}
	for key in audio_files:
		var player = AudioStreamPlayer.new()
		player.stream = load(audio_files[key])
		player.bus = "SFX"
		if key == "crash":
			player.volume_db = -4.0
		elif key == "coin":
			player.volume_db = -6.0
		add_child(player)
		sfx_players[key] = player

func play_sfx(sound_name: String):
	if sfx_players.has(sound_name):
		var now := Time.get_ticks_msec()
		var prev := int(_last_sfx_ms.get(sound_name, 0))
		if now - prev < 140:
			return
		_last_sfx_ms[sound_name] = now
		sfx_players[sound_name].play()

func save_game():
	var file = FileAccess.open(SAVE_FILE, FileAccess.WRITE)
	if file:
		var data = {
			"total_coins": total_coins,
			"high_score": high_score
		}
		file.store_var(data)
		file.close()

func load_game():
	if FileAccess.file_exists(SAVE_FILE):
		var file = FileAccess.open(SAVE_FILE, FileAccess.READ)
		if file:
			var data = file.get_var()
			if typeof(data) == TYPE_DICTIONARY:
				total_coins = data.get("total_coins", 0)
				high_score = data.get("high_score", 0.0)
			file.close()


#    (Cache)        
var hero_cache: Dictionary = {}

func get_hero_scene(path: String) -> PackedScene:
	if not hero_cache.has(path):
		hero_cache[path] = load(path)
	return hero_cache[path]
func apply_master_run_animation(target_character: Node):
	_fix_materials(target_character)
	
	# 1.      
	if not master_run_anim:
		var base_scene = load("res://Running2.fbx")
		if base_scene:
			var base_inst = base_scene.instantiate()
			var base_ap = _find_node_by_class(base_inst, "AnimationPlayer")
			if base_ap:
				var anims = base_ap.get_animation_list()
				var target_anim = ""
				for a in anims:
					var a_lower = a.to_lower()
					if a != "RESET" and "t-pose" not in a_lower:
						target_anim = a
						if "run" in a_lower or "mixamo" in a_lower:
							break
							
				if target_anim != "":
					var original = base_ap.get_animation(target_anim)
					if original:
						master_run_anim = original.duplicate()
						master_run_anim.loop_mode = Animation.LOOP_LINEAR
						if master_run_anim.length > 0.1:
							master_run_anim.length -= 0.05
				#        
				var base_skel = _find_node_by_class(base_inst, "Skeleton3D")
				if base_skel and base_ap:
					master_skeleton_path = str(base_ap.get_path_to(base_skel))
			base_inst.queue_free()

	if not master_run_anim:
		return #     
		
	# 2.   
	var target_ap = _find_node_by_class(target_character, "AnimationPlayer")
	if not target_ap:
		target_ap = AnimationPlayer.new()
		target_character.add_child(target_ap)
		target_ap.root_node = target_ap.get_path_to(target_character)
		
	var target_skel = _find_node_by_class(target_character, "Skeleton3D")
	if not target_skel:
		return #       3D!
		
	var root_node = target_ap.get_node(target_ap.root_node)
	if not root_node:
		root_node = target_character
		
	var target_skel_path = str(root_node.get_path_to(target_skel))
	
	#    (Prefix)    
	#   Mixamo        Aj_Hips  mixamorig_Hips
	var target_prefix = ""
	for b in range(target_skel.get_bone_count()):
		var b_name = target_skel.get_bone_name(b)
		if "Hips" in b_name:
			target_prefix = b_name.replace("Hips", "")
			break
			
	var source_prefix = ""
	for i in range(master_run_anim.get_track_count()):
		var path = master_run_anim.track_get_path(i)
		var bone_name = path.get_subname(0) if path.get_subname_count() > 0 else ""
		if "Hips" in bone_name:
			source_prefix = bone_name.replace("Hips", "")
			break

	var new_anim = master_run_anim.duplicate()
	for i in range(new_anim.get_track_count()):
		var old_path = new_anim.track_get_path(i)
		var subnames = ""
		for j in range(old_path.get_subname_count()):
			if j > 0: subnames += ":"
			var sn = old_path.get_subname(j)
			if source_prefix != "" and sn.begins_with(source_prefix):
				sn = sn.replace(source_prefix, target_prefix)
			subnames += sn
			
		var new_path_str = target_skel_path
		if new_path_str == "":
			new_path_str = "."
			
		if subnames != "":
			new_path_str += ":" + subnames
			
		new_anim.track_set_path(i, NodePath(new_path_str))
			
	var lib = null
	if target_ap.has_animation_library("custom"):
		lib = target_ap.get_animation_library("custom")
	else:
		lib = AnimationLibrary.new()
		target_ap.add_animation_library("custom", lib)
		
	if lib.has_animation("run_loop"):
		lib.remove_animation("run_loop")
	lib.add_animation("run_loop", new_anim)
	
	target_ap.play("custom/run_loop")

func _find_node_by_class(node: Node, target_class_name: String) -> Node:
	if node.is_class(target_class_name):
		return node
	for child in node.get_children():
		var found = _find_node_by_class(child, target_class_name)
		if found:
			return found
	return null

func _fix_materials(node: Node):
	if node is MeshInstance3D:
		var m = node.mesh
		if m:
			for i in range(m.get_surface_count()):
				var mat = m.surface_get_material(i)
				if mat == null:
					mat = node.get_surface_override_material(i)
				if mat and (mat is StandardMaterial3D or mat is ORMMaterial3D):
					if mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA:
						mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
						mat.alpha_scissor_threshold = 0.5
						mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
	for c in node.get_children():
		_fix_materials(c)

## Polish item 1 (slow start): threaded-preload the exact asset set the
## spawn neighbourhood needs, from the autoload — i.e. BEFORE the main
## scene's script-parse cascade runs on the main thread. The GLB/texture
## decoding then overlaps that parse on the loader threads instead of
## serialising inside Traffic/Pedestrian/Cell _ready. This is the same
## set that becomes resident at spawn today (hero, initial traffic
## fleet, ped models, cell-builder textures, Financial Atlanta), so
## spawn residency is
## unchanged; far content (coastal district, villas, rehab, gas
## stations) is deliberately NOT here — it distance-streams later.
## ORDER MATTERS: a main-thread load() of a queued threaded resource
## waits for its turn in the loader queue, so the list is ordered by
## first use (bike, hero, builder textures, then staged-boot fleet).
const _STARTUP_PRELOADS: Array[String] = [
	"res://Assets/Vehicles/Bikes/vinish_sport_bike.glb",
	# PROF12 WS-A: was GTA_Male_Hero_V3.glb — since PROF11 the adapter
	# loads hero_v11.glb, so preloading the old hero kept TWO full hero
	# texture/mesh sets resident (the round-11 tex regression, +78 MB
	# in the integration scenario). Preload the hero actually used.
	"res://Assets/Characters/Mixamo/hero_remy.glb", # PROF19 Mixamo hero
	"res://Assets/City/Realistic/asphalt_albedo.png",
	"res://Assets/City/Realistic/asphalt_normal.png",
	"res://Assets/City/Realistic/asphalt_roughness.png",
	"res://Assets/City/Realistic/facade_atlas_albedo.png",
	"res://Assets/City/Realistic/facade_atlas_emission.png",
	"res://Assets/City/Realistic/facade_atlas_normal.png",
	"res://Assets/City/Realistic/facade_atlas_roughness.png",
	"res://Assets/City/Realistic/sidewalk_normal.png",
	"res://Assets/CityV2/Textures/city_bark_albedo.png",
	"res://Assets/CityV2/Textures/city_bark_normal.png",
	"res://Assets/CityV2/Textures/city_grass_albedo.png",
	"res://Assets/CityV2/Textures/city_grass_normal.png",
	"res://Assets/CityV2/Textures/city_leaf_cutout_albedo.png",
	"res://Assets/CityV2/Textures/city_palm_frond_albedo.png",
	"res://Assets/CityV2/Textures/city_sidewalk_albedo.png",
	"res://Assets/CityV2/Textures/city_signage_albedo.png",
	"res://Assets/CityV2/Textures/city_signage_emission.png",
	"res://Assets/CityV2_Rehab/Optimized/atlanta_office_building_opt.scn",
	"res://Assets/Vehicles/Cars/classic_sedan.glb",
	"res://Assets/Vehicles/Cars/vinish_suv_rugged.glb",
	"res://Assets/Vehicles/Cars/taxi_crown_vic.glb",
	"res://Assets/Vehicles/Cars/delivery_van.glb",
	"res://Assets/Vehicles/Cars/economy_sedan.glb",
	"res://Assets/Vehicles/Cars/vinish_luxury_sedan.glb",
	"res://Assets/Vehicles/Bikes/street_z1000.glb",
	"res://Character_Integration_Test/Models/CHR-M02.glb",
	"res://Character_Integration_Test/Models/CHR-C04.glb",
	# Phase 2 WS-C bodies (Nathan preload retired): female + gang +
	# mission bodies are resident via the ped prebuild at spawn.
	"res://Character_Integration_Test/Models/CHR-F01_Emma.glb",
	"res://Character_Integration_Test/Models/CHR-F02_Laura.glb",
	"res://Character_Integration_Test/Models/CHR-M03_Gang.glb",
	"res://Character_Integration_Test/Models/CHR-M04_Mission.glb",
	"res://Assets/Animations/mh_character_animations.res",
]

var _preloads_pending: Array[String] = []

func _request_startup_preloads() -> void:
	for path in _STARTUP_PRELOADS:
		if ResourceLoader.exists(path):
			ResourceLoader.load_threaded_request(path)
			_preloads_pending.append(path)
	set_process(true) # Phase 4 WS-C: also drives periodic cache trim

## Phase 1 WS-A: retrieve-and-drop finished threaded preloads; an
## unretrieved threaded load stays pinned in the loader cache for
## the whole session even after every live reference is freed.
var _trim_accum: float = 0.0
var _preload_poll_accum: float = 0.0

func _process(delta: float) -> void:
	_trim_accum += delta
	# Phase 6 WS-C: 10 s -> 4 s. The corniche in-route peak (Phase 5:
	# 776-828 MB) is measured seconds after arriving in a heavy
	# district; a 10 s cadence left the previous district's caches
	# resident through that whole window. The check itself is two
	# RenderingServer counters, so 4 s costs nothing measurable.
	# PROF12 WS-A: 4 s -> 2 s; scenario residency regressed to
	# 710-718 MB in round 11 and caches refill between 4 s passes.
	if _trim_accum >= 2.0:
		_trim_accum = 0.0
		_trim_streaming_caches()
	# Perf WS-B: this autoload _process ran forever, allocating a
	# fresh Array every frame even with nothing pending (the whole
	# session after startup). Poll at 5 Hz while loads are in
	# flight; retrieve-and-drop timing is not frame-critical.
	if _preloads_pending.is_empty():
		return
	_preload_poll_accum += delta
	if _preload_poll_accum < 0.2:
		return
	_preload_poll_accum = 0.0
	var still: Array[String] = []
	for path in _preloads_pending:
		if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			still.append(path)
		else:
			ResourceLoader.load_threaded_get(path)
	_preloads_pending = still

## Phase 4 WS-C: bounded-cache pressure trim. Long cross-city drives
## left texture+buffer residency at ~685-715 MB (target <=550): the
## building-model LRU (cap 26, spawn needs 19), fleet packed GLBs
## (cap 8) + upgraded mats, and interior NPC scenes each retained
## visited-district content indefinitely. Every 10 s, if residency is
## above the pressure line, evict oldest cache entries down to the
## working-set floor. Live instances hold their own refs, so nothing
## on screen changes; a revisited model simply re-loads. Below the
## line this is a no-op, so normal play/variety is untouched.
const _TRIM_PRESSURE_MB: float = 470.0  # PROF12 WS-A: 505 -> 470 (round-11 scenario 710-718 vs 550 target; trim must engage before caches stack, not after)
func _trim_streaming_caches() -> void:
	var tex := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0
	var buf := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED) / 1048576.0
	if tex + buf <= _TRIM_PRESSURE_MB:
		return
	# Phase 6 WS-C corniche-peak floors (was 14/4/32/2): under real
	# pressure the cache is pure retention — live cells/vehicles/rooms
	# hold their own refs, so a lower floor changes nothing on screen;
	# a revisited model simply re-loads through the staged streamer.
	# PROF11 WS-D: floors tightened (building 8->4, upgraded mats
	# 16->8) and the generated-paint texture caches added below:
	# neutral/desat copies are up to 1024px RGBA8+mips (~5.6 MB
	# each, caps 6+8) and were retained outside this trim while
	# avenue residency sat at 632-641 MB vs the 550 MB target.
	# Live vehicles/rooms hold their own refs; every cache here
	# recreates on demand, so nothing on screen changes.
	# Building models: floor 2 under pressure (PROF12 WS-A: was 4).
	while BuildingAssetLibrary._cache_order.size() > 1: # Phase 4 floor 2->1
		BuildingAssetLibrary._cache.erase(BuildingAssetLibrary._cache_order.pop_front())
	# Fleet packed GLBs: floor 2 (live pool vehicles hold their own).
	while VehicleFleetRegistry._cache_order.size() > 1: # Phase 4 floor 2->1
		VehicleFleetRegistry._packed_cache.erase(VehicleFleetRegistry._cache_order.pop_front())
	# Fleet upgraded mats: floor 16 under pressure (each retained mat
	# pins its source GLB textures, defeating the fleet LRU above).
	while VehicleFleetRegistry._upgraded_mat_order.size() > 2: # Phase 4 floor 4->2
		VehicleFleetRegistry._upgraded_mat_cache.erase(VehicleFleetRegistry._upgraded_mat_order.pop_front())
	# Paint mats are recreated on demand; drop the whole bounded cache.
	VehicleFleetRegistry._paint_mat_cache.clear()
	# PROF11 WS-D: generated neutral/desat paint textures + plate/
	# lightbar mats (recreated on demand; live vehicles hold refs).
	VehicleFleetRegistry._neutral_paint_cache.clear()
	VehicleFleetRegistry._neutral_paint_order.clear()
	VehicleFleetRegistry._desat_paint_cache.clear()
	VehicleFleetRegistry._desat_paint_order.clear()
	VehicleFleetRegistry._plate_mats_cache.clear()
	VehicleFleetRegistry._lightbar_mats_cache.clear()
	VehicleInteriorAndFX._paint_cache.clear()
	# Shared primitive meshes (buffer retention only).
	WheelRig._arch_mesh_cache.clear()
	CarDetailKit._box_cache.clear()
	CarDetailKit._disc_cache.clear()
	# Hero variant scenes retained by the UI picker cache.
	hero_cache.clear()
	# Wheel split meshes: floor 2 (live wheels hold their own).
	while WheelRig._split_cache_order.size() > 1: # Phase 4 floor 2->1
		WheelRig._split_cache.erase(WheelRig._split_cache_order.pop_front())
	# Interior NPC scenes + shared interior textures/materials: drop
	# under pressure (live rooms hold their own refs via their meshes).
	EnterableInterior._npc_scene_cache.clear()
	EnterableInterior.clear_caches()
	# PROF12 WS-A: ped/gang/police body scenes were retained forever
	# (unbounded _scene_cache, one GLB texture+mesh set per kind ever
	# spawned) and outside this trim. Live bodies hold their own
	# refs; a respawned kind simply re-loads. Same for the traffic
	# shared-primitive mesh cache (buffer retention).
	_CharacterBodies._scene_cache.clear()
	TrafficDriver._mesh_cache.clear()
	# Phase 4: per-body animation libraries are retention too; live
	# graphs hold their own refs, a respawned kind rebuilds its lib.
	CharacterAnimGraph._lib_cache.clear()
	print("[Global] cache trim at %.0f MB residency" % (tex + buf))
