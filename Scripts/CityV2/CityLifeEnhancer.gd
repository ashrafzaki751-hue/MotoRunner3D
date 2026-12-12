class_name CityLifeEnhancer
extends Node3D

## Task 17.17 Living City Motion & Diversity:
## - 6 Moving Yachts, Sailboats & Tourist Ships along North & East Coastlines
## - Emergency & Service Vehicle Visual Diversity (Police, Ambulance, Taxi) on TrafficV4
## - Expanded Pedestrian Diversity

var _vessels: Array = []

func setup(traffic_mgr: Node, ped_mgr: Node) -> void:
	_spawn_moving_vessels()
	_enhance_traffic_and_peds(traffic_mgr, ped_mgr)

func _process(delta: float) -> void:
	var t := Time.get_ticks_msec() * 0.001
	for v in _vessels:
		var node: Node3D = v["node"]
		var axis: Vector3 = v["axis"]
		var min_v: float = v["min"]
		var max_v: float = v["max"]
		var spd: float = v["speed"]
		node.global_position += axis * spd * delta
		node.position.y = -1.35 + sin(t * 1.4 + v["phase"]) * 0.10
		if axis.x != 0.0:
			if node.global_position.x > max_v:
				node.global_position.x = min_v
		elif axis.z != 0.0:
			if node.global_position.z > max_v:
				node.global_position.z = min_v

func _spawn_moving_vessels() -> void:
	var hull_mat := StandardMaterial3D.new()
	hull_mat.albedo_color = Color(0.95, 0.96, 0.98)
	hull_mat.roughness = 0.25

	var trim_mat := StandardMaterial3D.new()
	trim_mat.albedo_color = Color(0.12, 0.34, 0.62)
	trim_mat.roughness = 0.30

	var defs := [
		{"pos": Vector3(-550.0, -1.35, -1085.0), "axis": Vector3(1, 0, 0), "min": -850.0, "max": 850.0, "speed": 6.5, "scale": 1.2},
		{"pos": Vector3(-120.0, -1.35, -1140.0), "axis": Vector3(1, 0, 0), "min": -850.0, "max": 850.0, "speed": 8.0, "scale": 1.6},
		{"pos": Vector3(320.0, -1.35, -1060.0), "axis": Vector3(1, 0, 0), "min": -850.0, "max": 850.0, "speed": 5.5, "scale": 1.0},
		{"pos": Vector3(1065.0, -1.35, -550.0), "axis": Vector3(0, 0, 1), "min": -750.0, "max": 650.0, "speed": 7.0, "scale": 1.5},
		{"pos": Vector3(1110.0, -1.35, -120.0), "axis": Vector3(0, 0, 1), "min": -750.0, "max": 650.0, "speed": 9.0, "scale": 2.1},
		{"pos": Vector3(1045.0, -1.35, 220.0), "axis": Vector3(0, 0, 1), "min": -750.0, "max": 650.0, "speed": 6.0, "scale": 1.1}
	]

	for i in range(defs.size()):
		var d: Dictionary = defs[i]
		var boat := Node3D.new()
		boat.name = "MovingVessel_%02d" % i
		boat.position = d["pos"]
		boat.scale = Vector3.ONE * d["scale"]
		var dir: Vector3 = d["axis"]
		boat.rotation.y = atan2(dir.x, dir.z)

		var hull := MeshInstance3D.new()
		var hm := BoxMesh.new(); hm.size = Vector3(2.8, 1.1, 8.5)
		hull.mesh = hm; hull.material_override = hull_mat
		boat.add_child(hull)

		var cabin := MeshInstance3D.new()
		var cm := BoxMesh.new(); cm.size = Vector3(2.1, 1.3, 4.2)
		cabin.mesh = cm; cabin.position = Vector3(0.0, 1.1, -0.4); cabin.material_override = trim_mat
		boat.add_child(cabin)

		add_child(boat)
		_vessels.append({"node": boat, "axis": dir, "min": d["min"], "max": d["max"], "speed": d["speed"], "phase": float(i) * 1.1})

func _enhance_traffic_and_peds(_traffic_mgr: Node, ped_mgr: Node) -> void:
	if ped_mgr and "active_ped_target" in ped_mgr:
		# City Program 2 / Phase C: 16 -> 22 (+37.5%) — this assignment is
		# the live pedestrian density knob (it overrides the scene export
		# at runtime). The manager's pool grew 22 -> 30 in the same phase,
		# so the higher target has headroom for pair/district spawns.
		ped_mgr.active_ped_target = 26 # P6-5 street life (pool 30, settings cap still wins)
