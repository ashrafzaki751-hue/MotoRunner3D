class_name CityServicesAndMissionsManager
extends Node3D

## Task 17.17 Interactive World Services, Beach/Marina Activities & Open-World Missions:
## - 3 Fuel Stations & Bike Repair Workshops (Coastal District, Downtown, Highway Ring)
## - Beach & Marina Activity Spots (Beach Lounge, Marina Yacht Charter)
## - 4 Playable Driving / Delivery / Exploration Missions (press M to start/cycle)

const InteriorMgrScript = preload("res://Scripts/CityV2/InteriorManager.gd")
const GAS_STATION_PATH := "res://Assets/CityV2_Rehab/Optimized/gas_station_v2_opt.scn"

var _hero: Node3D = null
var _bike: Node3D = null
var _missions: Array = []
var _active_mission_idx: int = -1
var _mission_step: int = 0
var _completed_missions: int = 0
var _beacon: MeshInstance3D = null
var _fuel_pct: float = 100.0
var _bike_hp: float = 100.0
var _player_cash: int = 250
var _station_positions: Array[Vector3] = []
# Polish item 1 (slow start): gas-station MODELS are distance-built.
# All three stations sit 670 m+ from the Financial spawn with a 360 m
# LOD, yet the model was loaded/instantiated 3x inside setup(). The
# station nodes, interactables and minimap positions exist from the
# start (missions/prompts unchanged); the model + colliders + canopy
# light build when the player first comes within _STATION_BUILD_DIST,
# with a threaded preload starting further out.
const _STATION_BUILD_DIST: float = 410.0 # Phase 4: model LOD ends 360 m; build just before visible
const _STATION_PRELOAD_DIST: float = 560.0 # Phase 4: threaded preload nearer, less loader-cache retention
var _pending_stations: Array = [] # station root nodes awaiting their model
var _station_preload_requested: bool = false
var _station_check_timer: float = 0.0

func setup(p_hero: Node3D, p_bike: Node3D) -> void:
	_hero = p_hero
	_bike = p_bike
	_build_service_stations()
	_build_beach_marina_activities()
	_init_missions()
	_create_beacon()

func _process(delta: float) -> void:
	_station_check_timer -= delta
	if _station_check_timer <= 0.0:
		_station_check_timer = 0.25
		_update_pending_stations()
	if _bike and _bike.has_method("get_speed_kmh"):
		var spd: float = _bike.get_speed_kmh()
		if spd > 2.0:
			_fuel_pct = maxf(_fuel_pct - 0.12 * delta, 5.0)
		if "fuel_speed_scale" in _bike:
			_bike.set("fuel_speed_scale", 0.55 if _fuel_pct <= 12.0 else 1.0)
		if "last_wall_impact_speed" in _bike:
			var imp: float = float(_bike.get("last_wall_impact_speed"))
			if imp > 4.0:
				_bike_hp = maxf(_bike_hp - clampf(imp * 0.45, 2.0, 14.0), 15.0)
				_bike.set("last_wall_impact_speed", 0.0)
	if _beacon and _beacon.visible:
		_beacon.rotate_y(1.8 * delta)
	_check_mission_progress()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_M:
			start_next_mission()

func start_next_mission() -> void:
	if _missions.is_empty():
		return
	_active_mission_idx = (_active_mission_idx + 1) % _missions.size()
	_mission_step = 0
	_update_beacon()
	var m: Dictionary = _missions[_active_mission_idx]
	InteriorMgrScript.show_feedback("Mission Started: %s" % m["title"])

func get_mission_hud_text() -> String:
	if _active_mission_idx < 0 or _active_mission_idx >= _missions.size():
		return "Fuel:%d%% | Mission (%d done)" % [int(_fuel_pct), _completed_missions]
	var m: Dictionary = _missions[_active_mission_idx]
	var wp: Vector3 = m["waypoints"][_mission_step]
	var ref_pos := _bike.global_position if _bike else Vector3.ZERO
	var dist := int(Vector2(ref_pos.x - wp.x, ref_pos.z - wp.z).length())
	return "Fuel:%d%% | %s (%dm)" % [int(_fuel_pct), m["title"], dist]

func _check_mission_progress() -> void:
	if _active_mission_idx < 0 or _active_mission_idx >= _missions.size():
		return
	var m: Dictionary = _missions[_active_mission_idx]
	var wps: Array = m["waypoints"]
	var wp: Vector3 = wps[_mission_step]
	var ref_pos := _bike.global_position if (_bike != null) else (_hero.global_position if _hero != null else Vector3.ZERO)
	if Vector2(ref_pos.x - wp.x, ref_pos.z - wp.z).length() <= 16.0:
		_mission_step += 1
		if _mission_step >= wps.size():
			_completed_missions += 1
			var reward: int = int(m.get("reward", 500))
			_player_cash += reward
			InteriorMgrScript.show_feedback("Mission Complete: %s! (+%d CR)" % [m["title"], reward])
			_active_mission_idx = -1
			if _beacon:
				_beacon.visible = false
		else:
			InteriorMgrScript.show_feedback("Checkpoint %d/%d reached! Head to next target." % [_mission_step, wps.size()])
			_update_beacon()

func _update_beacon() -> void:
	if _beacon == null or _active_mission_idx < 0:
		return
	var wp: Vector3 = _missions[_active_mission_idx]["waypoints"][_mission_step]
	_beacon.global_position = wp + Vector3(0.0, 5.0, 0.0)
	_beacon.visible = true

func _create_beacon() -> void:
	_beacon = MeshInstance3D.new()
	_beacon.name = "MissionBeacon"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.85
	cyl.bottom_radius = 1.65
	cyl.height = 14.0
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.82, 0.20, 0.35)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.72, 0.12)
	mat.emission_energy_multiplier = 2.4
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cyl.material = mat
	_beacon.mesh = cyl
	_beacon.visible = false

	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 2.6
	tm.outer_radius = 3.2
	ring.mesh = tm
	ring.material_override = mat
	ring.position = Vector3(0.0, -4.6, 0.0)
	_beacon.add_child(ring)

	add_child(_beacon)

func _build_service_stations() -> void:
	var stations := [
		{"name": "Coastal Fuel & Bike Workshop", "pos": Vector3(-415.0, 0.0, -830.0), "yaw": 0.0},
		{"name": "Downtown Service Station", "pos": Vector3(-115.0, 0.0, -115.0), "yaw": 90.0},
		{"name": "Highway Pitstop & Fuel", "pos": Vector3(-715.0, 0.0, -720.0), "yaw": 0.0}
	]
	_station_positions.clear()

	for st_def in stations:
		_station_positions.append(st_def["pos"])
		var node := Node3D.new()
		node.name = st_def["name"]
		node.position = st_def["pos"]
		node.rotation_degrees.y = float(st_def["yaw"])
		add_child(node)
		_pending_stations.append(node)

		var interact := ServiceSpot.new()
		interact.spot_name = st_def["name"]
		interact.is_fuel = true
		interact.mgr = self
		node.add_child(interact)
		InteriorMgrScript.register_interactable(interact, "Refuel & Repair Bike (%s)" % st_def["name"], 16.0)
	_update_pending_stations()

func _build_station_model(node: Node3D) -> void:
	var gas_ps: PackedScene = load(GAS_STATION_PATH)
	if gas_ps != null:
		var inst := gas_ps.instantiate() as Node3D
		inst.name = "GasStationV2Model"
		_normalize_station_ground(inst, 6.2)
		node.add_child(inst)
		_apply_station_lod(inst, 360.0)
		_add_station_colliders(node, inst)
	else:
		var fallback_mat := StandardMaterial3D.new()
		fallback_mat.albedo_color = Color(0.14, 0.45, 0.78)
		var roof := MeshInstance3D.new()
		var rm := BoxMesh.new(); rm.size = Vector3(12.0, 0.6, 8.0)
		roof.mesh = rm; roof.position = Vector3(0.0, 4.2, 0.0); roof.material_override = fallback_mat
		node.add_child(roof)

	var canopy_light := OmniLight3D.new()
	canopy_light.name = "CanopyWarmLight"
	canopy_light.position = Vector3(0.0, 4.6, 0.0)
	canopy_light.light_color = Color(1.0, 0.92, 0.78)
	canopy_light.light_energy = 1.1
	canopy_light.omni_range = 16.0
	canopy_light.shadow_enabled = false
	node.add_child(canopy_light)

func _update_pending_stations() -> void:
	# Phase 1 WS-A: retrieve-and-drop the finished threaded preload
	# so the loader cache does not pin it for the whole session.
	if _station_preload_requested and ResourceLoader.load_threaded_get_status(GAS_STATION_PATH) == ResourceLoader.THREAD_LOAD_LOADED:
		ResourceLoader.load_threaded_get(GAS_STATION_PATH)
	if _pending_stations.is_empty():
		return
	var ref_pos := _hero.global_position if is_instance_valid(_hero) else (_bike.global_position if is_instance_valid(_bike) else Vector3.ZERO)
	var still_pending: Array = []
	for node in _pending_stations:
		var d := Vector2(node.global_position.x - ref_pos.x, node.global_position.z - ref_pos.z).length()
		if d <= _STATION_PRELOAD_DIST and not _station_preload_requested:
			_station_preload_requested = true
			ResourceLoader.load_threaded_request(GAS_STATION_PATH)
		if d <= _STATION_BUILD_DIST:
			_build_station_model(node)
		else:
			still_pending.append(node)
	_pending_stations = still_pending

## Synchronous completion (auto-test harnesses): the old setup() world.
func build_all_stations_now() -> void:
	for node in _pending_stations:
		_build_station_model(node)
	_pending_stations.clear()

func _normalize_station_ground(inst: Node3D, target_h: float) -> void:
	var ab := _calc_local_aabb(inst)
	if ab.size.y > 0.001:
		inst.scale = Vector3.ONE * (target_h / ab.size.y)
	ab = _calc_local_aabb(inst)
	var c := ab.get_center()
	inst.position = Vector3(-c.x, -ab.position.y, -c.z)

func _apply_station_lod(n: Node, max_dist: float) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		mi.visibility_range_end = max_dist
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for ch in n.get_children():
		_apply_station_lod(ch, max_dist)

func _add_station_colliders(station_root: Node3D, model_inst: Node3D) -> void:
	var ab := _calc_local_aabb(model_inst)
	if ab.size.x < 1.0 or ab.size.z < 1.0:
		return
	var sb := StaticBody3D.new()
	sb.name = "GasStationStoreCollider"
	sb.collision_layer = 1
	sb.collision_mask = 0
	var store_col := CollisionShape3D.new()
	var cs := BoxShape3D.new()
	cs.size = Vector3(ab.size.x * 0.42, 3.6, ab.size.z * 0.36)
	store_col.shape = cs
	store_col.position = Vector3(-ab.size.x * 0.24, 1.8, -ab.size.z * 0.22)
	sb.add_child(store_col)
	station_root.add_child(sb)

func _calc_local_aabb(root: Node3D) -> AABB:
	var box := AABB()
	var first := true
	var stack: Array[Dictionary] = [{"node": root, "xf": root.transform}]
	while not stack.is_empty():
		var item: Dictionary = stack.pop_back()
		var n: Node = item["node"]
		var xf: Transform3D = item["xf"]
		for c in n.get_children():
			var cxf := xf * (c as Node3D).transform if c is Node3D else xf
			stack.append({"node": c, "xf": cxf})
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mi := n as MeshInstance3D
			for s in range(mi.mesh.get_surface_count()):
				var arr := mi.mesh.surface_get_arrays(s)
				var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				for v in verts:
					var wv := xf * v
					if first:
						box = AABB(wv, Vector3.ZERO); first = false
					else:
						box = box.expand(wv)
	return box

func _build_beach_marina_activities() -> void:
	var activities := [
		{"name": "North Beach Lounge", "pos": Vector3(50.0, 0.2, -965.0), "prompt": "Relax at Beach Lounge"},
		{"name": "Coastal Marina Pier", "pos": Vector3(-350.0, 0.2, -975.0), "prompt": "Charter Marina Yacht"},
		{"name": "Grand Marina Ferry Dock", "pos": Vector3(920.0, 0.3, -150.0), "prompt": "Board Harbor Ferry Tour"}
	]
	var marker_mat := StandardMaterial3D.new()
	marker_mat.albedo_color = Color(0.15, 0.85, 0.65)
	marker_mat.emission_enabled = true
	marker_mat.emission = Color(0.10, 0.75, 0.55)
	marker_mat.emission_energy_multiplier = 1.6

	for act in activities:
		var node := Node3D.new()
		node.name = act["name"]
		node.position = act["pos"]
		add_child(node)

		var kiosk := MeshInstance3D.new()
		var km := CylinderMesh.new(); km.top_radius = 0.6; km.bottom_radius = 0.6; km.height = 1.4
		kiosk.mesh = km; kiosk.position = Vector3(0.0, 0.7, 0.0); kiosk.material_override = marker_mat
		node.add_child(kiosk)

		var interact := ServiceSpot.new()
		interact.spot_name = act["name"]
		interact.is_fuel = false
		interact.mgr = self
		node.add_child(interact)
		InteriorMgrScript.register_interactable(interact, act["prompt"], 16.0)

func _init_missions() -> void:
	_missions = [
		{"title": "Coastal Cafe Delivery", "reward": 500, "waypoints": [Vector3(-434.6, 0.5, -921.0), Vector3(100.0, 0.5, -860.0)]},
		{"title": "Grand Marina Express", "reward": 850, "waypoints": [Vector3(-350.0, 0.5, -860.0), Vector3(880.0, 0.5, -250.0)]},
		{"title": "Downtown Rush", "reward": 700, "waypoints": [Vector3(-50.0, 0.5, -50.0), Vector3(-165.4, 0.5, -179.0)]},
		{"title": "Beach & Highway Tour", "reward": 1200, "waypoints": [Vector3(50.0, 0.5, -965.0), Vector3(-750.0, 0.5, -750.0), Vector3(-350.0, 0.5, -860.0)]}
	]

func get_fuel_pct() -> float:
	return _fuel_pct

func get_bike_hp() -> float:
	return _bike_hp

func get_cash() -> int:
	return _player_cash

func get_completed_missions() -> int:
	return _completed_missions

func get_station_positions() -> Array[Vector3]:
	return _station_positions

func get_active_mission_info() -> Dictionary:
	if _active_mission_idx < 0 or _active_mission_idx >= _missions.size():
		return {"active": false, "title": "Free Ride", "dist": 0, "step": 0, "total": 0, "target": Vector3.ZERO}
	var m: Dictionary = _missions[_active_mission_idx]
	var wps: Array = m["waypoints"]
	var wp: Vector3 = wps[_mission_step]
	var ref_pos := _bike.global_position if _bike else Vector3.ZERO
	var dist := int(Vector2(ref_pos.x - wp.x, ref_pos.z - wp.z).length())
	return {"active": true, "title": m["title"], "dist": dist, "step": _mission_step + 1, "total": wps.size(), "target": wp}

func perform_service(is_fuel: bool, spot_name: String) -> void:
	if is_fuel:
		_fuel_pct = 100.0
		_bike_hp = 100.0
		InteriorMgrScript.show_feedback("%s: Bike Refueled (100%%) & Repaired!" % spot_name)
	else:
		_player_cash += 100
		InteriorMgrScript.show_feedback("Enjoying %s! (+100 CR Coastal Bonus)" % spot_name)

class ServiceSpot extends Node3D:
	var spot_name: String = ""
	var is_fuel: bool = false
	var mgr: CityServicesAndMissionsManager = null
	func interact(_hero: Node3D = null) -> void:
		if mgr:
			mgr.perform_service(is_fuel, spot_name)
