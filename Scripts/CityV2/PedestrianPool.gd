class_name PedestrianPool
extends RefCounted

## Pre-allocated object pool for PedestrianController instances.
## Shares meshes and materials across all pedestrians to keep RAM & Draw Calls minimal on Intel HD 620.

const PedestrianControllerScript := preload("res://Scripts/CityV2/PedestrianController.gd")

var _pool: Array = []
var _torso_mesh: BoxMesh
var _head_mesh: SphereMesh
var _leg_mesh: BoxMesh
var _arm_mesh: BoxMesh
var _hair_mesh: BoxMesh
var _skin_mats: Array[StandardMaterial3D] = []
var _pants_mats: Array[StandardMaterial3D] = []
var _hair_mats: Array[StandardMaterial3D] = []
var _district_shirts: Dictionary = {}
var _last_style_hash: int = -1

func initialize(parent: Node3D, max_count: int) -> void:
	_init_shared_resources()
	for i in range(max_count):
		var ped: PedestrianController = PedestrianControllerScript.new()
		ped.name = "Pedestrian_%d" % i
		ped.ped_id = i
		ped.setup_visuals(_torso_mesh, _head_mesh, _leg_mesh, _arm_mesh, _hair_mesh, _skin_mats[0], _pants_mats[0], _hair_mats[0])
		parent.add_child(ped)
		ped.deactivate()
		_pool.append(ped)

func _init_shared_resources() -> void:
	_torso_mesh = BoxMesh.new()
	_torso_mesh.size = Vector3(0.44, 0.62, 0.24)

	_head_mesh = SphereMesh.new()
	_head_mesh.radius = 0.14
	_head_mesh.height = 0.28
	_head_mesh.radial_segments = 10
	_head_mesh.rings = 6

	_leg_mesh = BoxMesh.new()
	_leg_mesh.size = Vector3(0.16, 0.82, 0.18)

	_arm_mesh = BoxMesh.new()
	_arm_mesh.size = Vector3(0.12, 0.56, 0.14)

	_hair_mesh = BoxMesh.new()
	_hair_mesh.size = Vector3(0.27, 0.12, 0.27)

	for sc in [Color(0.86, 0.70, 0.58), Color(0.74, 0.54, 0.40), Color(0.92, 0.78, 0.68), Color(0.52, 0.36, 0.26)]:
		var sm := StandardMaterial3D.new()
		sm.albedo_color = sc; sm.roughness = 0.78
		_skin_mats.append(sm)

	for pc in [Color(0.16, 0.20, 0.26), Color(0.24, 0.22, 0.19), Color(0.12, 0.14, 0.18)]:
		var pm := StandardMaterial3D.new()
		pm.albedo_color = pc; pm.roughness = 0.85
		_pants_mats.append(pm)

	for hc in [Color(0.10, 0.08, 0.07), Color(0.32, 0.22, 0.14), Color(0.48, 0.44, 0.40)]:
		var hm := StandardMaterial3D.new()
		hm.albedo_color = hc; hm.roughness = 0.88
		_hair_mats.append(hm)

	# District-themed shirt materials (reused without per-instance allocation)
	_district_shirts[CityGridData.District.DOWNTOWN] = [
		_make_mat(Color(0.20, 0.45, 0.78)),
		_make_mat(Color(0.82, 0.36, 0.24)),
		_make_mat(Color(0.22, 0.60, 0.44)),
		_make_mat(Color(0.68, 0.28, 0.52))
	]
	_district_shirts[CityGridData.District.FINANCIAL] = [
		_make_mat(Color(0.24, 0.26, 0.30)),
		_make_mat(Color(0.88, 0.88, 0.90)),
		_make_mat(Color(0.16, 0.24, 0.38)),
		_make_mat(Color(0.36, 0.22, 0.24))
	]
	_district_shirts[CityGridData.District.INDUSTRIAL] = [
		_make_mat(Color(0.88, 0.46, 0.12)),
		_make_mat(Color(0.32, 0.38, 0.44)),
		_make_mat(Color(0.84, 0.76, 0.16)),
		_make_mat(Color(0.26, 0.44, 0.32))
	]
	_district_shirts[CityGridData.District.SUBURBS_COASTAL] = [
		_make_mat(Color(0.86, 0.80, 0.64)),
		_make_mat(Color(0.30, 0.62, 0.78)),
		_make_mat(Color(0.85, 0.85, 0.85)),
		_make_mat(Color(0.92, 0.52, 0.36))
	]

func _make_mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.82
	return m

func acquire(district: int, rng: RandomNumberGenerator):
	for ped in _pool:
		if not ped.is_active:
			var shirts: Array = _district_shirts.get(district, _district_shirts[CityGridData.District.DOWNTOWN])
			var si := rng.randi() % shirts.size()
			var ski := rng.randi() % _skin_mats.size()
			var pi := rng.randi() % _pants_mats.size()
			var hi := rng.randi() % _hair_mats.size()
			var shash := si * 1000 + ski * 100 + pi * 10 + hi
			if shash == _last_style_hash:
				si = (si + 1) % shirts.size()
				shash = si * 1000 + ski * 100 + pi * 10 + hi
			_last_style_hash = shash
			ped.apply_appearance(shirts[si], _skin_mats[ski], _pants_mats[pi], _hair_mats[hi], shash)
			return ped
	return null

func release(ped) -> void:
	if ped != null and is_instance_valid(ped):
		ped.deactivate()

func get_all() -> Array:
	return _pool

func get_active_count() -> int:
	var c := 0
	for ped in _pool:
		if ped.is_active:
			c += 1
	return c
