extends Node3D

## Streams a 2000x2000m (20x20 cells, 100x100m each) modular Open World city
## using ONLY existing project assets, shared meshes/materials, and cell pooling.

@export var focus_node_path: NodePath
@export var active_radius: int = 2  # 5x5 detailed cells (500x500m)
@export var lod_radius: int = 4     # 9x9 outer skyline ring (900x900m)
@export var max_detailed_per_frame: int = 1
@export var max_lod_per_frame: int = 2

var map_data: WorldMapData
var downtown_builder: DowntownBuilder
var active_cells: Dictionary = {}   # Vector2i -> Node3D (detailed)
var lod_cells: Dictionary = {}      # Vector2i -> Node3D (lightweight horizon)
var pending_detailed: Array[Vector2i] = []
var pending_detailed_set: Dictionary = {}
var pending_lod: Array[Vector2i] = []
var pending_lod_set: Dictionary = {}
var last_focus_cell: Vector2i = Vector2i(-999, -999)

# Shared PackedScene cache (loaded once, reused across all 400 cells)
var _scene_cache: Dictionary = {}

# Shared meshes & materials (zero per-building material duplication)
var _ground_mesh: PlaneMesh
var _district_ground_mats: Dictionary = {}
var _water_mesh: PlaneMesh
var _water_mat: StandardMaterial3D
var _tunnel_wall_mesh: BoxMesh
var _tunnel_roof_mesh: BoxMesh
var _tunnel_mat: StandardMaterial3D
var _trunk_mesh: CylinderMesh
var _trunk_mat: StandardMaterial3D
var _crown_mesh: SphereMesh
var _crown_mat: StandardMaterial3D
var _lod_box_mesh: BoxMesh
var _lod_mats: Dictionary = {}

const ROAD_WIDTH: float = 16.0
const HALF_CELL: float = 50.0 # CELL_SIZE / 2.0
const CENTER_HALF: float = 8.0 # ROAD_WIDTH / 2.0

func _ready() -> void:
	map_data = WorldMapData.new()
	downtown_builder = DowntownBuilder.new()
	downtown_builder.ensure_initialized()
	_init_shared_resources()
	_update_streaming(true)

func _process(_delta: float) -> void:
	_update_streaming(false)

func _get_focus_position() -> Vector3:
	if not focus_node_path.is_empty():
		var target := get_node_or_null(focus_node_path)
		if target and target is Node3D:
			return (target as Node3D).global_position
	var cam := get_viewport().get_camera_3d()
	if cam:
		return cam.global_position
	return Vector3.ZERO

func _update_streaming(force_immediate: bool) -> void:
	var focus_cell := map_data.world_to_cell(_get_focus_position())
	if force_immediate or focus_cell != last_focus_cell:
		last_focus_cell = focus_cell
		_refresh_streaming_targets(focus_cell)

	if force_immediate:
		while not pending_detailed.is_empty():
			_instantiate_next_detailed()
		while not pending_lod.is_empty():
			_instantiate_next_lod()
	else:
		var built_detailed := 0
		while built_detailed < max_detailed_per_frame and not pending_detailed.is_empty():
			_instantiate_next_detailed()
			built_detailed += 1

		var built_lod := 0
		while built_lod < max_lod_per_frame and not pending_lod.is_empty():
			_instantiate_next_lod()
			built_lod += 1

func _refresh_streaming_targets(focus_cell: Vector2i) -> void:
	var wanted_detailed := {}
	var wanted_lod := {}

	for dx in range(-lod_radius, lod_radius + 1):
		for dz in range(-lod_radius, lod_radius + 1):
			var gx := focus_cell.x + dx
			var gz := focus_cell.y + dz
			if gx < 0 or gx >= WorldMapData.GRID_SIZE or gz < 0 or gz >= WorldMapData.GRID_SIZE:
				continue
			var coord := Vector2i(gx, gz)
			if absi(dx) <= active_radius and absi(dz) <= active_radius:
				wanted_detailed[coord] = true
			else:
				wanted_lod[coord] = true

	# Unload only cells that left their respective rings (keep cells still in range intact)
	for coord in active_cells.keys():
		if not wanted_detailed.has(coord):
			var node: Node3D = active_cells[coord]
			active_cells.erase(coord)
			_unload_cell_node(node)

	for coord in lod_cells.keys():
		if not wanted_lod.has(coord):
			var node: Node3D = lod_cells[coord]
			lod_cells.erase(coord)
			_unload_cell_node(node)

	# Prune stale pending requests that are no longer wanted
	_prune_pending(pending_detailed, pending_detailed_set, wanted_detailed)
	_prune_pending(pending_lod, pending_lod_set, wanted_lod)

	# Queue newly entered detailed cells without duplicates
	var added_detailed := false
	for coord in wanted_detailed.keys():
		if not active_cells.has(coord) and not pending_detailed_set.has(coord):
			pending_detailed.append(coord)
			pending_detailed_set[coord] = true
			added_detailed = true
	if added_detailed and pending_detailed.size() > 1:
		pending_detailed.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			return a.distance_squared_to(focus_cell) < b.distance_squared_to(focus_cell)
		)

	# Queue newly entered LOD horizon cells without duplicates
	var added_lod := false
	for coord in wanted_lod.keys():
		if not lod_cells.has(coord) and not pending_lod_set.has(coord):
			pending_lod.append(coord)
			pending_lod_set[coord] = true
			added_lod = true
	if added_lod and pending_lod.size() > 1:
		pending_lod.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			return a.distance_squared_to(focus_cell) < b.distance_squared_to(focus_cell)
		)

func _prune_pending(queue: Array[Vector2i], qset: Dictionary, wanted: Dictionary) -> void:
	for i in range(queue.size() - 1, -1, -1):
		var c: Vector2i = queue[i]
		if not wanted.has(c):
			queue.remove_at(i)
			qset.erase(c)

func _instantiate_next_detailed() -> void:
	var coord: Vector2i = pending_detailed.pop_front()
	pending_detailed_set.erase(coord)
	if active_cells.has(coord):
		return
	var cell := map_data.get_cell(coord.x, coord.y)
	if not cell:
		return
	var cell_node := _build_detailed_cell(cell)
	add_child(cell_node)
	active_cells[coord] = cell_node

func _instantiate_next_lod() -> void:
	var coord: Vector2i = pending_lod.pop_front()
	pending_lod_set.erase(coord)
	if lod_cells.has(coord):
		return
	var cell := map_data.get_cell(coord.x, coord.y)
	if not cell:
		return
	var lod_node := _build_lod_cell(cell)
	add_child(lod_node)
	lod_cells[coord] = lod_node

func _unload_cell_node(node: Node3D) -> void:
	if node and is_instance_valid(node):
		if node.get_parent() == self:
			remove_child(node)
		node.queue_free()

func _init_shared_resources() -> void:
	_ground_mesh = PlaneMesh.new()
	_ground_mesh.size = Vector2(WorldMapData.CELL_SIZE, WorldMapData.CELL_SIZE)

	_district_ground_mats[WorldMapData.District.DOWNTOWN] = _make_mat(Color(0.76, 0.72, 0.66), 0.92)
	_district_ground_mats[WorldMapData.District.FINANCIAL] = _make_mat(Color(0.32, 0.35, 0.40), 0.85)
	_district_ground_mats[WorldMapData.District.INDUSTRIAL] = _make_mat(Color(0.45, 0.43, 0.40), 0.95)
	_district_ground_mats[WorldMapData.District.HIGHWAY] = _make_mat(Color(0.42, 0.46, 0.38), 0.92)
	_district_ground_mats[WorldMapData.District.SUBURBS_COASTAL] = _make_mat(Color(0.30, 0.66, 0.28), 0.95)

	_water_mesh = PlaneMesh.new()
	_water_mesh.size = Vector2(WorldMapData.CELL_SIZE, WorldMapData.CELL_SIZE)
	_water_mat = StandardMaterial3D.new()
	_water_mat.albedo_color = Color(0.10, 0.48, 0.78)
	_water_mat.roughness = 0.2
	_water_mat.metallic = 0.15

	_tunnel_wall_mesh = BoxMesh.new()
	_tunnel_wall_mesh.size = Vector3(2.0, 9.0, WorldMapData.CELL_SIZE)
	_tunnel_roof_mesh = BoxMesh.new()
	_tunnel_roof_mesh.size = Vector3(ROAD_WIDTH + 4.0, 2.0, WorldMapData.CELL_SIZE)
	_tunnel_mat = _make_mat(Color(0.28, 0.30, 0.33), 0.9)

	_trunk_mesh = CylinderMesh.new()
	_trunk_mesh.top_radius = 0.35
	_trunk_mesh.bottom_radius = 0.5
	_trunk_mesh.height = 3.0
	_trunk_mat = _make_mat(Color(0.42, 0.26, 0.14), 0.95)

	_crown_mesh = SphereMesh.new()
	_crown_mesh.radius = 2.2
	_crown_mesh.height = 4.0
	_crown_mesh.radial_segments = 8
	_crown_mesh.rings = 6
	_crown_mat = _make_mat(Color(0.18, 0.62, 0.22), 0.9)

	_lod_box_mesh = BoxMesh.new()
	_lod_box_mesh.size = Vector3(24.0, 1.0, 24.0)
	_lod_mats[WorldMapData.District.DOWNTOWN] = _make_mat(Color(0.72, 0.62, 0.55), 0.9)
	_lod_mats[WorldMapData.District.FINANCIAL] = _make_mat(Color(0.38, 0.48, 0.62), 0.75)
	_lod_mats[WorldMapData.District.INDUSTRIAL] = _make_mat(Color(0.55, 0.45, 0.38), 0.95)
	_lod_mats[WorldMapData.District.HIGHWAY] = _make_mat(Color(0.50, 0.52, 0.54), 0.9)
	_lod_mats[WorldMapData.District.SUBURBS_COASTAL] = _make_mat(Color(0.45, 0.68, 0.42), 0.9)

func _make_mat(col: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	return m

func _get_scene(path: String) -> PackedScene:
	if not _scene_cache.has(path):
		_scene_cache[path] = load(path)
	return _scene_cache[path]

func _build_detailed_cell(cell: WorldMapData.CellData) -> Node3D:
	if cell.district == WorldMapData.District.DOWNTOWN and downtown_builder:
		return downtown_builder.build_cell(cell, map_data.cell_to_world_center(cell.gx, cell.gz))
	var root := Node3D.new()
	root.name = "Cell_%d_%d" % [cell.gx, cell.gz]
	root.position = map_data.cell_to_world_center(cell.gx, cell.gz)

	# 1. Ground plane (or Coastal Water at outer North/East shoreline)
	var ground := MeshInstance3D.new()
	var is_coastal_water := (cell.district == WorldMapData.District.SUBURBS_COASTAL and (cell.gz == 0 or cell.gx == 19) and cell.road_mask == 0)
	if is_coastal_water:
		ground.mesh = _water_mesh
		ground.material_override = _water_mat
		ground.position.y = -0.35
	else:
		ground.mesh = _ground_mesh
		ground.material_override = _district_ground_mats[cell.district]
	root.add_child(ground)

	# 2. Roads, intersections, roundabouts, bridges, tunnels, ramps
	if cell.road_mask != 0:
		_populate_road_cell(root, cell)

	# 3. District-specific buildings & props in clear quadrants
	if not is_coastal_water:
		_populate_district_props(root, cell)

	return root

func _build_lod_cell(cell: WorldMapData.CellData) -> Node3D:
	var root := Node3D.new()
	root.name = "LOD_%d_%d" % [cell.gx, cell.gz]
	root.position = map_data.cell_to_world_center(cell.gx, cell.gz)

	var ground := MeshInstance3D.new()
	ground.mesh = _ground_mesh
	ground.material_override = _district_ground_mats[cell.district]
	root.add_child(ground)

	if cell.road_mask == 0 and cell.district != WorldMapData.District.SUBURBS_COASTAL:
		var rng := RandomNumberGenerator.new()
		rng.seed = cell.seed_val
		var b := MeshInstance3D.new()
		b.mesh = _lod_box_mesh
		b.material_override = _lod_mats[cell.district]
		var h := rng.randf_range(16.0, 32.0)
		if cell.district == WorldMapData.District.FINANCIAL:
			h = rng.randf_range(38.0, 75.0)
		elif cell.district == WorldMapData.District.INDUSTRIAL:
			h = rng.randf_range(10.0, 18.0)
		b.scale = Vector3(1.4, h, 1.4)
		b.position = Vector3(0.0, h * 0.5, 0.0)
		root.add_child(b)
	return root

func _populate_road_cell(root: Node3D, cell: WorldMapData.CellData) -> void:
	var y_off := cell.elevation

	# Center hub piece (16x16m footprint)
	match cell.feature:
		WorldMapData.RoadFeature.ROUNDABOUT:
			var rb := _spawn_glb("res://Assets/City/road-roundabout.glb", Vector3(0.0, y_off, 0.0), 0.0, Vector3(ROAD_WIDTH / 3.0, 1.0, ROAD_WIDTH / 3.0))
			if rb: root.add_child(rb)
		WorldMapData.RoadFeature.CROSSROAD:
			var cr := _spawn_glb("res://Assets/City/road-crossroad.glb", Vector3(0.0, y_off, 0.0), 0.0, Vector3(ROAD_WIDTH, 1.0, ROAD_WIDTH))
			if cr: root.add_child(cr)
		WorldMapData.RoadFeature.T_JUNCTION:
			var yaw := _get_t_junction_yaw(cell.road_mask)
			var tj := _spawn_glb("res://Assets/City/road-intersection.glb", Vector3(0.0, y_off, 0.0), yaw, Vector3(ROAD_WIDTH, 1.0, ROAD_WIDTH))
			if tj: root.add_child(tj)
		WorldMapData.RoadFeature.CORNER:
			var yaw := _get_corner_yaw(cell.road_mask)
			var cv := _spawn_glb("res://Assets/City/road-curve.glb", Vector3(0.0, y_off, 0.0), yaw, Vector3(ROAD_WIDTH / 2.0, 1.0, ROAD_WIDTH / 2.0))
			if cv: root.add_child(cv)
		_:
			var rot_y := 90.0 if (cell.road_mask & (WorldMapData.DIR_E | WorldMapData.DIR_W)) != 0 and (cell.road_mask & (WorldMapData.DIR_N | WorldMapData.DIR_S)) == 0 else 0.0
			var st := _spawn_glb("res://Assets/City/road-straight.glb", Vector3(0.0, y_off, 0.0), rot_y, Vector3(ROAD_WIDTH, 1.0, ROAD_WIDTH))
			if st: root.add_child(st)

	# Road arms from center hub (+-8m) to cell boundary (+-50m) => 42m arm length
	var arm_len := HALF_CELL - CENTER_HALF # 42.0m
	var arm_mid := CENTER_HALF + arm_len * 0.5 # 29.0m

	if (cell.road_mask & WorldMapData.DIR_N) != 0:
		_add_road_arm(root, cell, Vector3(0.0, y_off, -arm_mid), 0.0, arm_len)
	if (cell.road_mask & WorldMapData.DIR_S) != 0:
		_add_road_arm(root, cell, Vector3(0.0, y_off, arm_mid), 0.0, arm_len)
	if (cell.road_mask & WorldMapData.DIR_E) != 0:
		_add_road_arm(root, cell, Vector3(arm_mid, y_off, 0.0), 90.0, arm_len)
	if (cell.road_mask & WorldMapData.DIR_W) != 0:
		_add_road_arm(root, cell, Vector3(-arm_mid, y_off, 0.0), 90.0, arm_len)

	# Special highway structures: Bridges, Ramps, Tunnels
	if cell.feature == WorldMapData.RoadFeature.BRIDGE:
		var br_yaw := 90.0 if (cell.road_mask & (WorldMapData.DIR_E | WorldMapData.DIR_W)) != 0 else 0.0
		var br := _spawn_glb("res://Assets/City/road-bridge.glb", Vector3(0.0, y_off - 0.5, 0.0), br_yaw, Vector3(ROAD_WIDTH, 1.0, WorldMapData.CELL_SIZE))
		if br: root.add_child(br)
		for offset in [-30.0, 0.0, 30.0]:
			var p_pos := Vector3(offset, 0.0, 0.0) if br_yaw == 90.0 else Vector3(0.0, 0.0, offset)
			var pillar := _spawn_glb("res://Assets/City/bridge-pillar-wide.glb", p_pos, br_yaw, Vector3(10.0, 5.0, 6.0))
			if pillar: root.add_child(pillar)

	elif cell.feature == WorldMapData.RoadFeature.RAMP_ENTRY:
		var r_yaw := 90.0 if (cell.road_mask & (WorldMapData.DIR_E | WorldMapData.DIR_W)) != 0 else 0.0
		var ramp := _spawn_glb("res://Assets/City/road-slant.glb", Vector3(0.0, 0.0, 0.0), r_yaw, Vector3(ROAD_WIDTH, 18.5, WorldMapData.CELL_SIZE))
		if ramp: root.add_child(ramp)

	elif cell.feature == WorldMapData.RoadFeature.TUNNEL:
		var t_yaw := 90.0 if (cell.road_mask & (WorldMapData.DIR_E | WorldMapData.DIR_W)) != 0 else 0.0
		var tunnel_grp := Node3D.new()
		tunnel_grp.rotation_degrees.y = t_yaw
		for side in [-1.0, 1.0]:
			var wall := MeshInstance3D.new()
			wall.mesh = _tunnel_wall_mesh
			wall.material_override = _tunnel_mat
			wall.position = Vector3(side * (CENTER_HALF + 1.0), 4.5, 0.0)
			tunnel_grp.add_child(wall)
		var roof := MeshInstance3D.new()
		roof.mesh = _tunnel_roof_mesh
		roof.material_override = _tunnel_mat
		roof.position = Vector3(0.0, 10.0, 0.0)
		tunnel_grp.add_child(roof)
		for z_l in [-30.0, 0.0, 30.0]:
			var cl := _spawn_glb("res://Assets/City/construction-light.glb", Vector3(0.0, 8.2, z_l), 0.0, Vector3(3.0, 3.0, 3.0))
			if cl: tunnel_grp.add_child(cl)
		root.add_child(tunnel_grp)

func _add_road_arm(root: Node3D, cell: WorldMapData.CellData, pos: Vector3, rot_y: float, length: float) -> void:
	var arm := _spawn_glb("res://Assets/City/road-straight.glb", pos, rot_y, Vector3(ROAD_WIDTH, 1.0, length))
	if arm:
		root.add_child(arm)
	if cell.is_highway and cell.feature != WorldMapData.RoadFeature.TUNNEL:
		var hw_sign := _spawn_glb("res://Assets/City/sign-highway-wide.glb", pos + Vector3(0.0, 0.0, 0.0), rot_y, Vector3(3.0, 3.0, 3.0))
		if hw_sign:
			hw_sign.position += (Vector3(9.5, 0.0, 0.0) if rot_y == 0.0 else Vector3(0.0, 0.0, 9.5))
			root.add_child(hw_sign)

func _get_t_junction_yaw(mask: int) -> float:
	if (mask & WorldMapData.DIR_N) == 0: return 0.0
	if (mask & WorldMapData.DIR_E) == 0: return 90.0
	if (mask & WorldMapData.DIR_S) == 0: return 180.0
	return -90.0

func _get_corner_yaw(mask: int) -> float:
	if mask == (WorldMapData.DIR_N | WorldMapData.DIR_E): return 0.0
	if mask == (WorldMapData.DIR_E | WorldMapData.DIR_S): return -90.0
	if mask == (WorldMapData.DIR_S | WorldMapData.DIR_W): return 180.0
	return 90.0

func _populate_district_props(root: Node3D, cell: WorldMapData.CellData) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = cell.seed_val

	# 4 corner quadrants inside each 100x100m cell (clear of the 16m central road corridors)
	var quad_offsets := [
		Vector3(-29.0, 0.0, -29.0),
		Vector3(29.0, 0.0, -29.0),
		Vector3(-29.0, 0.0, 29.0),
		Vector3(29.0, 0.0, 29.0)
	]

	for i in range(quad_offsets.size()):
		var qpos: Vector3 = quad_offsets[i]
		var rot_y := float((i + cell.gx + cell.gz) % 4) * 90.0

		match cell.district:
			WorldMapData.District.DOWNTOWN:
				var dt_models := ["building-a", "building-b", "building-c", "building-d", "building-e", "building-f", "building-g", "building-h", "building-i", "building-j"]
				var m_name: String = dt_models[rng.randi() % dt_models.size()]
				var sc := rng.randf_range(12.0, 16.0)
				var b := _spawn_glb("res://Assets/City/%s.glb" % m_name, qpos, rot_y, Vector3(sc, sc * rng.randf_range(1.0, 1.5), sc))
				if b: root.add_child(b)
				if i % 2 == 0:
					var aw := _spawn_glb("res://Assets/City/detail-awning-wide.glb", qpos + Vector3(0.0, 3.0, 7.0), 0.0, Vector3(4.0, 4.0, 4.0))
					if aw: root.add_child(aw)
					var lamp := _spawn_glb("res://Assets/City/light-square.glb", qpos + Vector3(12.0, 0.0, 12.0), 0.0, Vector3(2.8, 2.8, 2.8))
					if lamp: root.add_child(lamp)

			WorldMapData.District.FINANCIAL:
				var sky_models := ["building-skyscraper-a", "building-skyscraper-b", "building-skyscraper-c", "building-skyscraper-d", "building-skyscraper-e"]
				var s_name: String = sky_models[rng.randi() % sky_models.size()]
				var sc := rng.randf_range(11.0, 14.0)
				var h_sc := sc * rng.randf_range(1.4, 2.1)
				var sky := _spawn_glb("res://Assets/City/%s.glb" % s_name, qpos, rot_y, Vector3(sc, h_sc, sc))
				if sky: root.add_child(sky)
				if i == 0:
					var lamp := _spawn_glb("res://Assets/City/light-curved-double.glb", qpos + Vector3(13.0, 0.0, 13.0), 45.0, Vector3(2.8, 2.8, 2.8))
					if lamp: root.add_child(lamp)

			WorldMapData.District.INDUSTRIAL:
				var ind_models := ["low-detail-building-wide-a", "low-detail-building-wide-b", "low-detail-building-a", "low-detail-building-k", "low-detail-building-n"]
				var i_name: String = ind_models[rng.randi() % ind_models.size()]
				var sc := rng.randf_range(12.0, 16.0)
				var wh := _spawn_glb("res://Assets/City/%s.glb" % i_name, qpos, rot_y, Vector3(sc, rng.randf_range(7.0, 11.0), sc))
				if wh: root.add_child(wh)
				if i % 2 == 1:
					var crate := _spawn_glb("res://Assets/Cars/box.glb", qpos + Vector3(9.0, 1.5, 9.0), 0.0, Vector3(3.0, 3.0, 3.0))
					if crate: root.add_child(crate)
					var cone := _spawn_glb("res://Assets/City/construction-cone.glb", qpos + Vector3(-10.0, 0.0, 10.0), 0.0, Vector3(2.5, 2.5, 2.5))
					if cone: root.add_child(cone)

			WorldMapData.District.HIGHWAY:
				if rng.randf() > 0.45:
					var low_models := ["low-detail-building-b", "low-detail-building-c", "low-detail-building-g", "low-detail-building-j"]
					var l_name: String = low_models[rng.randi() % low_models.size()]
					var sc := rng.randf_range(11.0, 14.0)
					var lb := _spawn_glb("res://Assets/City/%s.glb" % l_name, qpos, rot_y, Vector3(sc, rng.randf_range(8.0, 13.0), sc))
					if lb: root.add_child(lb)
				else:
					_add_tree(root, qpos)

			WorldMapData.District.SUBURBS_COASTAL:
				if i % 2 == 0 and rng.randf() > 0.35:
					var sub_models := ["building-a", "building-c", "building-e", "building-k", "building-m"]
					var sub_name: String = sub_models[rng.randi() % sub_models.size()]
					var sc := rng.randf_range(9.0, 11.5)
					var house := _spawn_glb("res://Assets/City/%s.glb" % sub_name, qpos, rot_y, Vector3(sc, sc * 0.85, sc))
					if house: root.add_child(house)
				else:
					_add_tree(root, qpos + Vector3(rng.randf_range(-4.0, 4.0), 0.0, rng.randf_range(-4.0, 4.0)))
					if i == 1:
						var parasol := _spawn_glb("res://Assets/City/detail-parasol-a.glb", qpos + Vector3(5.0, 0.0, 5.0), 0.0, Vector3(3.0, 3.0, 3.0))
						if parasol: root.add_child(parasol)

func _add_tree(root: Node3D, pos: Vector3) -> void:
	var tree := Node3D.new()
	tree.position = pos
	var trunk := MeshInstance3D.new()
	trunk.mesh = _trunk_mesh
	trunk.material_override = _trunk_mat
	trunk.position.y = 1.5
	tree.add_child(trunk)
	var crown := MeshInstance3D.new()
	crown.mesh = _crown_mesh
	crown.material_override = _crown_mat
	crown.position.y = 4.2
	tree.add_child(crown)
	root.add_child(tree)

func _spawn_glb(path: String, pos: Vector3, rot_y_deg: float, sc: Vector3) -> Node3D:
	var scene := _get_scene(path)
	if not scene:
		return null
	var inst := scene.instantiate() as Node3D
	if not inst:
		return null
	inst.position = pos
	inst.rotation_degrees.y = rot_y_deg
	inst.scale = sc
	return inst
