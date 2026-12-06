class_name WorldMapData
extends RefCounted

## Pure data model and deterministic generator for the 2000x2000m Open World (20x20 cells, 100x100m each).

const GRID_SIZE: int = 20
const CELL_SIZE: float = 100.0
const WORLD_EXTENT: float = GRID_SIZE * CELL_SIZE # 2000.0m

# Road connection bitmask (matches world axes: -Z=North, +X=East, +Z=South, -X=West)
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
	var elevation: float = 0.0
	var seed_val: int = 0

	func _init(p_gx: int, p_gz: int) -> void:
		gx = p_gx
		gz = p_gz
		seed_val = (p_gx * 73856093) ^ (p_gz * 19349663)

var grid: Array = [] # 2D [gx][gz] of CellData

func _init() -> void:
	_build_grid()

func _build_grid() -> void:
	grid.clear()
	for gx in range(GRID_SIZE):
		var col: Array = []
		for gz in range(GRID_SIZE):
			var cell := CellData.new(gx, gz)
			cell.district = _assign_district(gx, gz)
			col.append(cell)
		grid.append(col)

	_carve_road_network()
	_assign_special_features()
	_classify_road_features()

func _assign_district(gx: int, gz: int) -> int:
	# Arterial highway ring (rows/cols 2 and 17) & central expressway crossways
	if gx == 2 or gx == 17 or gz == 2 or gz == 17:
		return District.HIGHWAY
	# Downtown commercial core
	if gx >= 6 and gx <= 13 and gz >= 6 and gz <= 13:
		return District.DOWNTOWN
	# Financial District (skyscrapers in NE quadrant)
	if gx >= 13 and gx <= 18 and gz >= 3 and gz <= 12:
		return District.FINANCIAL
	# Industrial Zone (factories, warehouses, port in SW quadrant)
	if gx >= 1 and gx <= 6 and gz >= 11 and gz <= 18:
		return District.INDUSTRIAL
	# Suburbs & Coastal Park (NW, SE, and outer coastal edges)
	return District.SUBURBS_COASTAL

func _carve_road_network() -> void:
	# 1. Outer Highway Ring (2..17 in X and Z)
	for x in range(2, 18):
		_connect_horizontal(x, 2, true)
		_connect_horizontal(x, 17, true)
	for z in range(2, 18):
		_connect_vertical(2, z, true)
		_connect_vertical(17, z, true)

	# 2. Main Cross-City Expressways (gx=9, gz=9) connecting all 5 districts
	for x in range(2, 17):
		_connect_horizontal(x, 9, true)
	for z in range(2, 17):
		_connect_vertical(9, z, true)

	# 3. Primary District Avenues (gx=6, gx=13, gz=6, gz=13)
	for x in range(2, 17):
		_connect_horizontal(x, 6, false)
		_connect_horizontal(x, 13, false)
	for z in range(2, 17):
		_connect_vertical(6, z, false)
		_connect_vertical(13, z, false)

	# 4. Secondary Local Streets inside Downtown, Financial, Industrial, and Suburbs
	# Downtown inner grid
	for x in range(6, 13):
		_connect_horizontal(x, 8, false)
		_connect_horizontal(x, 11, false)
	for z in range(6, 13):
		_connect_vertical(8, z, false)
		_connect_vertical(11, z, false)

	# Financial District avenues
	for z in range(3, 12):
		_connect_vertical(15, z, false)
	for x in range(13, 17):
		_connect_horizontal(x, 4, false)
		_connect_horizontal(x, 11, false)

	# Industrial Zone freight roads
	for z in range(11, 17):
		_connect_vertical(4, z, false)
	for x in range(2, 6):
		_connect_horizontal(x, 15, false)

	# Suburbs & Coastal Park scenic loops (outer coastal road at gz=0..2 and gx=19)
	for x in range(2, 17):
		_connect_horizontal(x, 0, false)
	_connect_vertical(2, 0, false)
	_connect_vertical(2, 1, false)
	_connect_vertical(9, 0, false)
	_connect_vertical(9, 1, false)
	_connect_vertical(17, 0, false)
	_connect_vertical(17, 1, false)

	# SE Suburbs loop
	for x in range(13, 19):
		_connect_horizontal(x, 15, false)
	for z in range(13, 17):
		_connect_vertical(19, z, false)
	_connect_horizontal(17, 13, false)
	_connect_horizontal(18, 13, false)

func _connect_horizontal(gx: int, gz: int, highway: bool) -> void:
	if gx < 0 or gx + 1 >= GRID_SIZE or gz < 0 or gz >= GRID_SIZE:
		return
	var a: CellData = grid[gx][gz]
	var b: CellData = grid[gx + 1][gz]
	a.road_mask |= DIR_E
	b.road_mask |= DIR_W
	if highway:
		a.is_highway = true
		b.is_highway = true

func _connect_vertical(gx: int, gz: int, highway: bool) -> void:
	if gx < 0 or gx >= GRID_SIZE or gz < 0 or gz + 1 >= GRID_SIZE:
		return
	var a: CellData = grid[gx][gz]
	var b: CellData = grid[gx][gz + 1]
	a.road_mask |= DIR_S
	b.road_mask |= DIR_N
	if highway:
		a.is_highway = true
		b.is_highway = true

func _assign_special_features() -> void:
	# Roundabouts at key district hubs
	for hub in [Vector2i(6, 6), Vector2i(13, 6), Vector2i(6, 13), Vector2i(13, 13)]:
		var c: CellData = grid[hub.x][hub.y]
		c.feature = RoadFeature.ROUNDABOUT

	# Elevated Highway Bridges + Ramps on North & East Highway segments (clear of intersections)
	grid[3][2].feature = RoadFeature.RAMP_ENTRY
	grid[4][2].feature = RoadFeature.BRIDGE
	grid[4][2].elevation = 5.0
	grid[5][2].feature = RoadFeature.RAMP_ENTRY

	grid[17][3].feature = RoadFeature.RAMP_ENTRY
	grid[17][4].feature = RoadFeature.BRIDGE
	grid[17][4].elevation = 5.0
	grid[17][5].feature = RoadFeature.RAMP_ENTRY

	# Highway Tunnels on West & South Highway segments
	for gz in [11, 12]:
		grid[2][gz].feature = RoadFeature.TUNNEL
	for gx in [11, 12]:
		grid[gx][17].feature = RoadFeature.TUNNEL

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

## Verifies that all road cells form a single connected component via BFS.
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

func get_summary_counts() -> Dictionary:
	var districts := {
		"Downtown": 0,
		"Financial": 0,
		"Industrial": 0,
		"Highway": 0,
		"Suburbs_Coastal": 0
	}
	var features := {
		"RoadCells": 0,
		"Crossroads": 0,
		"TJunctions": 0,
		"Curves": 0,
		"Roundabouts": 0,
		"Bridges": 0,
		"Tunnels": 0,
		"Ramps": 0
	}
	for gx in range(GRID_SIZE):
		for gz in range(GRID_SIZE):
			var c: CellData = grid[gx][gz]
			match c.district:
				District.DOWNTOWN: districts["Downtown"] += 1
				District.FINANCIAL: districts["Financial"] += 1
				District.INDUSTRIAL: districts["Industrial"] += 1
				District.HIGHWAY: districts["Highway"] += 1
				District.SUBURBS_COASTAL: districts["Suburbs_Coastal"] += 1
			if c.road_mask != 0:
				features["RoadCells"] += 1
			match c.feature:
				RoadFeature.CROSSROAD: features["Crossroads"] += 1
				RoadFeature.T_JUNCTION: features["TJunctions"] += 1
				RoadFeature.CORNER: features["Curves"] += 1
				RoadFeature.ROUNDABOUT: features["Roundabouts"] += 1
				RoadFeature.BRIDGE: features["Bridges"] += 1
				RoadFeature.TUNNEL: features["Tunnels"] += 1
				RoadFeature.RAMP_ENTRY: features["Ramps"] += 1
	return {"districts": districts, "features": features}
