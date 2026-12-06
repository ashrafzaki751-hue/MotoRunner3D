class_name CityGridData
extends RefCounted

## CityGen v2: 2000x2000m (20x20 cells, 100x100m each) deterministic city grid,
## 5 distinct districts, symmetric road network, bridges, tunnels, ramps, and BFS verifier.

const GRID_SIZE: int = 20
const CELL_SIZE: float = 100.0
const WORLD_EXTENT: float = GRID_SIZE * CELL_SIZE # 2000.0m

const DIR_N: int = 1
const DIR_E: int = 2
const DIR_S: int = 4
const DIR_W: int = 8

enum District {
	DOWNTOWN,
	FINANCIAL,
	INDUSTRIAL,
	HIGHWAY,
	SUBURBS_COASTAL
}

enum RoadFeature {
	NONE,
	STRAIGHT,
	CORNER,
	T_JUNCTION,
	CROSSROAD,
	ROUNDABOUT,
	BRIDGE,
	TUNNEL,
	RAMP_ENTRY
}

class CellData:
	var gx: int
	var gz: int
	var district: int = District.SUBURBS_COASTAL
	var road_mask: int = 0
	var feature: int = RoadFeature.NONE
	var is_highway: bool = false
	var is_coastal_water: bool = false
	var elevation: float = 0.0
	var seed_val: int = 0

	func _init(p_gx: int, p_gz: int) -> void:
		gx = p_gx
		gz = p_gz
		seed_val = (p_gx * 73856093) ^ (p_gz * 19349663)

var grid: Array = []

func _init() -> void:
	_build_grid()

func _build_grid() -> void:
	grid.clear()
	for gx in range(GRID_SIZE):
		var col: Array = []
		for gz in range(GRID_SIZE):
			var c := CellData.new(gx, gz)
			c.district = _assign_district(gx, gz)
			col.append(c)
		grid.append(col)

	_carve_road_network()
	_assign_special_features()
	_classify_road_features()
	_mark_coastal_water()

func _assign_district(gx: int, gz: int) -> int:
	if gx == 2 or gx == 17 or gz == 2 or gz == 17:
		return District.HIGHWAY
	if gx >= 6 and gx <= 13 and gz >= 6 and gz <= 13:
		return District.DOWNTOWN
	if gx >= 13 and gx <= 18 and gz >= 3 and gz <= 12:
		return District.FINANCIAL
	if gx >= 1 and gx <= 6 and gz >= 11 and gz <= 18:
		return District.INDUSTRIAL
	return District.SUBURBS_COASTAL

func _carve_road_network() -> void:
	# 1. Arterial Highway Ring (gx/gz in {2, 17})
	for x in range(2, 17):
		_connect_h(x, 2, true)
		_connect_h(x, 17, true)
	for z in range(2, 17):
		_connect_v(2, z, true)
		_connect_v(17, z, true)

	# 2. Central Expressways (gx=9, gz=9)
	for x in range(2, 17):
		_connect_h(x, 9, true)
	for z in range(2, 17):
		_connect_v(9, z, true)

	# 3. Primary District Avenues (gx=6, gx=13, gz=6, gz=13)
	for x in range(2, 17):
		_connect_h(x, 6, false)
		_connect_h(x, 13, false)
	for z in range(2, 17):
		_connect_v(6, z, false)
		_connect_v(13, z, false)

	# 4. Downtown Local Grid
	for x in range(6, 13):
		_connect_h(x, 8, false)
		_connect_h(x, 11, false)
	for z in range(6, 13):
		_connect_v(8, z, false)
		_connect_v(11, z, false)

	# 5. Financial District Avenues
	for z in range(3, 12):
		_connect_v(15, z, false)
	for x in range(13, 17):
		_connect_h(x, 4, false)
		_connect_h(x, 11, false)

	# 6. Industrial & Port Freight Roads
	for z in range(11, 17):
		_connect_v(4, z, false)
	for x in range(2, 6):
		_connect_h(x, 15, false)

	# 7. Suburbs & Coastal Promenade Scenic Loop
	for x in range(2, 17):
		_connect_h(x, 0, false)
	_connect_v(2, 0, false); _connect_v(2, 1, false)
	_connect_v(9, 0, false); _connect_v(9, 1, false)
	_connect_v(17, 0, false); _connect_v(17, 1, false)

	for x in range(13, 19):
		_connect_h(x, 15, false)
	for z in range(13, 17):
		_connect_v(19, z, false)
	_connect_h(17, 13, false)
	_connect_h(18, 13, false)

func _connect_h(gx: int, gz: int, highway: bool) -> void:
	if gx < 0 or gx + 1 >= GRID_SIZE or gz < 0 or gz >= GRID_SIZE:
		return
	grid[gx][gz].road_mask |= DIR_E
	grid[gx + 1][gz].road_mask |= DIR_W
	if highway:
		grid[gx][gz].is_highway = true
		grid[gx + 1][gz].is_highway = true

func _connect_v(gx: int, gz: int, highway: bool) -> void:
	if gx < 0 or gx >= GRID_SIZE or gz < 0 or gz + 1 >= GRID_SIZE:
		return
	grid[gx][gz].road_mask |= DIR_S
	grid[gx][gz + 1].road_mask |= DIR_N
	if highway:
		grid[gx][gz].is_highway = true
		grid[gx][gz + 1].is_highway = true

func _assign_special_features() -> void:
	# 4 District Hub Roundabouts
	for hub in [Vector2i(6, 6), Vector2i(13, 6), Vector2i(6, 13), Vector2i(13, 13)]:
		grid[hub.x][hub.y].feature = RoadFeature.ROUNDABOUT

	# North Highway Overpass Bridge + Ramps (clear of intersections)
	grid[3][2].feature = RoadFeature.RAMP_ENTRY
	grid[4][2].feature = RoadFeature.BRIDGE
	grid[4][2].elevation = 5.5
	grid[5][2].feature = RoadFeature.RAMP_ENTRY

	# East Highway Overpass Bridge + Ramps
	grid[17][3].feature = RoadFeature.RAMP_ENTRY
	grid[17][4].feature = RoadFeature.BRIDGE
	grid[17][4].elevation = 5.5
	grid[17][5].feature = RoadFeature.RAMP_ENTRY

	# West & South Highway Tunnels
	grid[2][11].feature = RoadFeature.TUNNEL
	grid[2][12].feature = RoadFeature.TUNNEL
	grid[11][17].feature = RoadFeature.TUNNEL
	grid[12][17].feature = RoadFeature.TUNNEL

func _classify_road_features() -> void:
	for gx in range(GRID_SIZE):
		for gz in range(GRID_SIZE):
			var c: CellData = grid[gx][gz]
			if c.road_mask == 0 or c.feature != RoadFeature.NONE:
				continue
			var count := _popcount(c.road_mask)
			if count == 4:
				c.feature = RoadFeature.CROSSROAD
			elif count == 3:
				c.feature = RoadFeature.T_JUNCTION
			elif count == 2:
				if c.road_mask == (DIR_N | DIR_S) or c.road_mask == (DIR_E | DIR_W):
					c.feature = RoadFeature.STRAIGHT
				else:
					c.feature = RoadFeature.CORNER
			else:
				c.feature = RoadFeature.STRAIGHT

func _mark_coastal_water() -> void:
	for gx in range(GRID_SIZE):
		for gz in range(GRID_SIZE):
			var c: CellData = grid[gx][gz]
			if c.district == District.SUBURBS_COASTAL and c.road_mask == 0 and (gz == 0 or gx == 19):
				c.is_coastal_water = true

func _popcount(mask: int) -> int:
	var n := 0
	for bit in [DIR_N, DIR_E, DIR_S, DIR_W]:
		if (mask & bit) != 0:
			n += 1
	return n

func get_cell(gx: int, gz: int) -> CellData:
	if gx < 0 or gx >= GRID_SIZE or gz < 0 or gz >= GRID_SIZE:
		return null
	return grid[gx][gz]

func cell_to_world_center(gx: int, gz: int) -> Vector3:
	return Vector3((float(gx) - 9.5) * CELL_SIZE, 0.0, (float(gz) - 9.5) * CELL_SIZE)

func world_to_cell(pos: Vector3) -> Vector2i:
	var gx := clampi(int(floor((pos.x / CELL_SIZE) + 10.0)), 0, GRID_SIZE - 1)
	var gz := clampi(int(floor((pos.z / CELL_SIZE) + 10.0)), 0, GRID_SIZE - 1)
	return Vector2i(gx, gz)

func verify_road_connectivity() -> Dictionary:
	var road_cells: Array[Vector2i] = []
	for gx in range(GRID_SIZE):
		for gz in range(GRID_SIZE):
			if grid[gx][gz].road_mask != 0:
				road_cells.append(Vector2i(gx, gz))
	if road_cells.is_empty():
		return {"total_road_cells": 0, "reachable": 0, "connected": false}

	var visited := {}
	var queue: Array[Vector2i] = [road_cells[0]]
	visited[road_cells[0]] = true

	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		var c: CellData = grid[cur.x][cur.y]
		var neighbors := [
			[DIR_N, Vector2i(cur.x, cur.y - 1)],
			[DIR_E, Vector2i(cur.x + 1, cur.y)],
			[DIR_S, Vector2i(cur.x, cur.y + 1)],
			[DIR_W, Vector2i(cur.x - 1, cur.y)]
		]
		for item in neighbors:
			var bit: int = item[0]
			var nxt: Vector2i = item[1]
			if (c.road_mask & bit) != 0 and not visited.has(nxt):
				if nxt.x >= 0 and nxt.x < GRID_SIZE and nxt.y >= 0 and nxt.y < GRID_SIZE:
					visited[nxt] = true
					queue.append(nxt)

	return {
		"total_road_cells": road_cells.size(),
		"reachable": visited.size(),
		"connected": visited.size() == road_cells.size()
	}

func validate_cell_integrity() -> Dictionary:
	var asymmetric_edges := 0
	var empty_districts := 0
	var district_counts := {
		"Downtown": 0, "Financial": 0, "Industrial": 0, "Highway": 0, "Suburbs_Coastal": 0
	}
	var feature_counts := {
		"RoadCells": 0, "Straights": 0, "Curves": 0, "TJunctions": 0,
		"Crossroads": 0, "Roundabouts": 0, "Bridges": 0, "Tunnels": 0, "Ramps": 0, "CoastalWater": 0
	}

	for gx in range(GRID_SIZE):
		for gz in range(GRID_SIZE):
			var c: CellData = grid[gx][gz]
			if (c.road_mask & DIR_E) != 0 and (gx + 1 >= GRID_SIZE or (grid[gx + 1][gz].road_mask & DIR_W) == 0):
				asymmetric_edges += 1
			if (c.road_mask & DIR_S) != 0 and (gz + 1 >= GRID_SIZE or (grid[gx][gz + 1].road_mask & DIR_N) == 0):
				asymmetric_edges += 1

			match c.district:
				District.DOWNTOWN: district_counts["Downtown"] += 1
				District.FINANCIAL: district_counts["Financial"] += 1
				District.INDUSTRIAL: district_counts["Industrial"] += 1
				District.HIGHWAY: district_counts["Highway"] += 1
				District.SUBURBS_COASTAL: district_counts["Suburbs_Coastal"] += 1

			if c.road_mask != 0: feature_counts["RoadCells"] += 1
			if c.is_coastal_water: feature_counts["CoastalWater"] += 1
			match c.feature:
				RoadFeature.STRAIGHT: feature_counts["Straights"] += 1
				RoadFeature.CORNER: feature_counts["Curves"] += 1
				RoadFeature.T_JUNCTION: feature_counts["TJunctions"] += 1
				RoadFeature.CROSSROAD: feature_counts["Crossroads"] += 1
				RoadFeature.ROUNDABOUT: feature_counts["Roundabouts"] += 1
				RoadFeature.BRIDGE: feature_counts["Bridges"] += 1
				RoadFeature.TUNNEL: feature_counts["Tunnels"] += 1
				RoadFeature.RAMP_ENTRY: feature_counts["Ramps"] += 1

	for k in district_counts.keys():
		if district_counts[k] == 0:
			empty_districts += 1

	return {
		"valid": asymmetric_edges == 0 and empty_districts == 0,
		"asymmetric_edges": asymmetric_edges,
		"empty_districts": empty_districts,
		"districts": district_counts,
		"features": feature_counts
	}
