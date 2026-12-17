class_name WorldExpansionData
extends RefCounted

## Program 8 Part B2 — shared layout data for the world expansion:
## Harbor Bridge (north, x=-50) to Harbor Island, and the Desert
## Highway (south-west, x=-750) to the desert turnaround. Geometry
## (WorldExpansionModule), traffic routes (TrafficManagerV4), the
## full map / minimap and pedestrian segments all read these same
## numbers so the world, its traffic and its maps cannot disagree.
## This script is pure data/math: no assets, safe to preload.

# ---------------------------------------------------------------- bridge
const BRIDGE_X := -50.0
const BRIDGE_RAMP_Z0 := -780.0   # deck leaves grade (north of ring road)
const BRIDGE_DECK_Z0 := -1150.0  # full height reached
const BRIDGE_DECK_Z1 := -1650.0  # descent starts
const BRIDGE_LAND_Z := -1950.0   # island landing
const BRIDGE_DECK_Y := 16.0
const ISLAND_Y := 1.6
const ISLAND_CENTRE := Vector2(-50.0, -2180.0)
const ISLAND_RADII := Vector2(300.0, 230.0)
# Island loop road centreline (rounded rect), road width 13.
const LOOP_X0 := -190.0
const LOOP_X1 := 90.0
const LOOP_Z0 := -2280.0 # north edge
const LOOP_Z1 := -2080.0 # south edge
const LOOP_R := 35.0

static func bridge_deck_y(z: float) -> float:
	if z >= BRIDGE_RAMP_Z0:
		return 0.0
	if z >= BRIDGE_DECK_Z0:
		var t := (BRIDGE_RAMP_Z0 - z) / (BRIDGE_RAMP_Z0 - BRIDGE_DECK_Z0)
		return BRIDGE_DECK_Y * t * t * (3.0 - 2.0 * t)
	if z >= BRIDGE_DECK_Z1:
		return BRIDGE_DECK_Y
	if z >= BRIDGE_LAND_Z:
		var t := (BRIDGE_DECK_Z1 - z) / (BRIDGE_DECK_Z1 - BRIDGE_LAND_Z)
		return lerpf(BRIDGE_DECK_Y, ISLAND_Y, t * t * (3.0 - 2.0 * t))
	return ISLAND_Y

# ---------------------------------------------------------------- desert
const HWY_X := -750.0
const HWY_Z0 := 720.0        # merge with ring road junction
const HWY_DIVIDED_Z1 := 1950.0
const DESERT_Z1 := 2680.0    # 2-lane desert road ends, loop begins
const TURN_CENTRE := Vector2(-750.0, 2760.0)
const TURN_R := 38.0
const GAS_CENTRE := Vector2(-880.0, 1520.0)   # west side, Exit 1
const MOTEL_CENTRE := Vector2(-625.0, 2180.0) # east side, Exit 2

## Southbound / northbound traffic lane x at a given z (slow lane).
static func desert_lane_x(z: float, southbound: bool) -> float:
	var div_x := HWY_X - 6.75 if southbound else HWY_X + 6.75
	var two_x := HWY_X - 3.25 if southbound else HWY_X + 3.25
	if z <= 1880.0:
		return div_x
	if z >= 2020.0:
		return two_x
	return lerpf(div_x, two_x, (z - 1880.0) / 140.0)

# ---------------------------------------------------------------- zones
## True when the focus is in (or heading into) expansion territory:
## used for lazy module load + traffic placement preference.
static func in_expansion(pos: Vector3) -> bool:
	if pos.z < -680.0 and pos.x > -420.0 and pos.x < 320.0:
		return true # bridge + island corridor
	if pos.z > 640.0 and pos.x < -560.0 and pos.x > -1320.0:
		return true # desert highway corridor
	if pos.z > 1000.0 and pos.z < 2200.0 and pos.x > -850.0 \
			and pos.x < 1020.0:
		return true # WS-D canyon/serpentine/bridge/forest loop
	return false

static func zone_name(pos: Vector3) -> Array:
	# [english, arabic] or [] inside the city grid.
	# P8-B3 second city + sea (SeaData owns the exact shapes).
	var umbra_dx := (pos.x - 1780.0) / 310.0
	var umbra_dz := (pos.z + 260.0) / 250.0
	if umbra_dx * umbra_dx + umbra_dz * umbra_dz < 1.56:
		return ["Port Umbra", ""]
	if pos.x > 1000.0 and pos.z > -900.0 and pos.z < 500.0:
		return ["The Sea — Port Umbra Channel", ""]
	if pos.z < -1950.0 and pos.x > -420.0 and pos.x < 320.0:
		return ["Harbor Island", ""]
	if pos.z < -760.0 and pos.x > -420.0 and pos.x < 320.0:
		return ["Harbor Bridge", ""]
	if pos.z > 1950.0 and pos.x < -520.0:
		return ["The Desert", ""]
	if pos.z > 700.0 and pos.x < -560.0:
		return ["Desert Highway", ""]
	# WS-D adventure loop zones.
	if pos.x > 540.0 and pos.z > 1040.0 and pos.z < 2120.0:
		return ["Pinewood Forest", ""]
	if pos.x > 230.0 and pos.x < 560.0 and pos.z > 1480.0 \
			and pos.z < 1640.0:
		return ["Pinewood River Bridge", ""]
	if pos.x > -300.0 and pos.x < 230.0 and pos.z > 1620.0 \
			and pos.z < 1900.0:
		return ["Serpentine Pass", ""]
	if pos.x > -760.0 and pos.x < -280.0 and pos.z > 1760.0 \
			and pos.z < 2020.0:
		return ["Canyon Road", ""]
	return []

# ---------------------------------------------------------------- routes
## Bridge excursion: city (9,3) northbound -> island loop -> back
## southbound to (9,3), where the normal city graph resumes.
static func bridge_route() -> Array[Vector3]:
	var pts: Array[Vector3] = []
	var z := -700.0
	while z > BRIDGE_LAND_Z:
		pts.append(Vector3(BRIDGE_X + 4.0, bridge_deck_y(z), z))
		z -= 50.0
	pts.append(Vector3(BRIDGE_X + 4.0, ISLAND_Y, BRIDGE_LAND_Z))
	pts.append(Vector3(BRIDGE_X + 4.0, ISLAND_Y, -2040.0))
	# Turn right (east) onto the loop south edge, eastbound lane.
	pts.append(Vector3(BRIDGE_X + 6.0, ISLAND_Y, -2066.0))
	pts.append(Vector3(-30.0, ISLAND_Y, LOOP_Z1 + 4.0))
	pts.append(Vector3(LOOP_X1 - LOOP_R, ISLAND_Y, LOOP_Z1 + 4.0))
	_append_arc(pts, Vector2(LOOP_X1 - LOOP_R, LOOP_Z1 - LOOP_R),
		LOOP_R + 4.0, PI * 0.5, 0.0, 5)
	pts.append(Vector3(LOOP_X1 + 4.0, ISLAND_Y, LOOP_Z0 + LOOP_R))
	_append_arc(pts, Vector2(LOOP_X1 - LOOP_R, LOOP_Z0 + LOOP_R),
		LOOP_R + 4.0, 0.0, -PI * 0.5, 5)
	pts.append(Vector3(LOOP_X0 + LOOP_R, ISLAND_Y, LOOP_Z0 - 4.0))
	_append_arc(pts, Vector2(LOOP_X0 + LOOP_R, LOOP_Z0 + LOOP_R),
		LOOP_R + 4.0, -PI * 0.5, -PI, 5)
	pts.append(Vector3(LOOP_X0 - 4.0, ISLAND_Y, LOOP_Z1 - LOOP_R))
	_append_arc(pts, Vector2(LOOP_X0 + LOOP_R, LOOP_Z1 - LOOP_R),
		LOOP_R + 4.0, PI, PI * 0.5, 5)
	pts.append(Vector3(-74.0, ISLAND_Y, LOOP_Z1 + 4.0))
	# Turn right (south) onto the bridge southbound lane.
	pts.append(Vector3(BRIDGE_X - 4.0, ISLAND_Y, -2062.0))
	pts.append(Vector3(BRIDGE_X - 4.0, ISLAND_Y, -2000.0))
	z = BRIDGE_LAND_Z
	while z < -700.0:
		pts.append(Vector3(BRIDGE_X - 4.0, bridge_deck_y(z), z))
		z += 50.0
	pts.append(Vector3(BRIDGE_X - 4.0, 0.0, -650.0))
	return pts

## Desert excursion: ring corner (2,17) southbound -> turnaround
## loop -> northbound back to (2,16), city graph resumes.
static func desert_route() -> Array[Vector3]:
	var pts: Array[Vector3] = []
	var z := 700.0
	while z < DESERT_Z1:
		pts.append(Vector3(desert_lane_x(z, true), 0.0, z))
		z += 60.0
	pts.append(Vector3(desert_lane_x(DESERT_Z1, true), 0.0, DESERT_Z1))
	# Turnaround loop: enter heading south, keep right (west side
	# southbound, south side eastbound, east side northbound).
	var lane_r := TURN_R + 3.25
	var a0 := -2.30
	var steps := 14
	for i in range(1, steps + 1):
		var a := a0 - (TAU - 1.05) * float(i) / float(steps)
		pts.append(Vector3(TURN_CENTRE.x + cos(a) * lane_r, 0.0,
			TURN_CENTRE.y + sin(a) * lane_r))
	z = DESERT_Z1
	while z > 700.0:
		pts.append(Vector3(desert_lane_x(z, false), 0.0, z))
		z -= 60.0
	pts.append(Vector3(desert_lane_x(650.0, false), 0.0, 650.0))
	return pts

static func _append_arc(pts: Array[Vector3], centre: Vector2, r: float,
		a0: float, a1: float, steps: int) -> void:
	for i in range(1, steps + 1):
		var a := lerpf(a0, a1, float(i) / float(steps))
		pts.append(Vector3(centre.x + cos(a) * r, ISLAND_Y,
			centre.y + sin(a) * r))

## Route metadata for TrafficManagerV4: where the excursion hands
## back to the city graph, and which cell to report while outside
## (a straight highway cell, so AI speed/signal logic stays sane).
static func route_end(route_id: String) -> Dictionary:
	if route_id == "bridge":
		return {"cell": Vector2i(9, 3), "dir": CityGridData.DIR_S,
			"report_cell": Vector2i(9, 5)}
	return {"cell": Vector2i(2, 16), "dir": CityGridData.DIR_N,
		"report_cell": Vector2i(2, 10)}

# ---------------------------------------------------------------- map
## Centreline polylines (XZ) drawn on the full map + minimap.
static func map_lines() -> Array:
	var bridge: Array[Vector2] = []
	var z := -700.0
	while z >= -2040.0:
		bridge.append(Vector2(BRIDGE_X, z))
		z -= 80.0
	var loop: Array[Vector2] = []
	var corners := [Vector2(LOOP_X1 - LOOP_R, LOOP_Z1 - LOOP_R),
		Vector2(LOOP_X1 - LOOP_R, LOOP_Z0 + LOOP_R),
		Vector2(LOOP_X0 + LOOP_R, LOOP_Z0 + LOOP_R),
		Vector2(LOOP_X0 + LOOP_R, LOOP_Z1 - LOOP_R)]
	var angs := [[PI * 0.5, 0.0], [0.0, -PI * 0.5],
		[-PI * 0.5, -PI], [PI, PI * 0.5]]
	loop.append(Vector2(LOOP_X0 + LOOP_R, LOOP_Z1))
	loop.append(Vector2(LOOP_X1 - LOOP_R, LOOP_Z1))
	for ci in range(4):
		for i in range(1, 6):
			var a := lerpf(angs[ci][0], angs[ci][1], float(i) / 5.0)
			loop.append(corners[ci] + Vector2(cos(a), sin(a)) * LOOP_R)
		if ci == 0:
			loop.append(Vector2(LOOP_X1, LOOP_Z0 + LOOP_R))
		elif ci == 1:
			loop.append(Vector2(LOOP_X0 + LOOP_R, LOOP_Z0))
		elif ci == 2:
			loop.append(Vector2(LOOP_X0, LOOP_Z1 - LOOP_R))
	var desert: Array[Vector2] = []
	z = 700.0
	while z <= DESERT_Z1:
		desert.append(Vector2(HWY_X, z))
		z += 90.0
	var turn: Array[Vector2] = []
	for i in range(17):
		var a := TAU * float(i) / 16.0
		turn.append(TURN_CENTRE + Vector2(cos(a), sin(a)) * TURN_R)
	# WS-D: canyon curves + serpentine + river bridge + forest loop.
	# Points match DesertForestBridgeModule.LOOP_CTRL so the map,
	# the GPS graph and the built road cannot disagree.
	var canyon: Array[Vector2] = [
		Vector2(-750, 1900), Vector2(-680, 1902), Vector2(-590, 1922),
		Vector2(-500, 1938), Vector2(-415, 1912), Vector2(-345, 1855),
		Vector2(-290, 1785), Vector2(-250, 1715), Vector2(-165, 1785),
		Vector2(-95, 1710), Vector2(-20, 1780), Vector2(55, 1715),
		Vector2(120, 1770), Vector2(170, 1685), Vector2(205, 1605),
		Vector2(240, 1560)]
	var river_bridge: Array[Vector2] = [
		Vector2(240, 1560), Vector2(350, 1560), Vector2(460, 1560),
		Vector2(540, 1560), Vector2(600, 1560), Vector2(650, 1560)]
	var forest_ns: Array[Vector2] = [
		Vector2(650, 1195), Vector2(650, 1400), Vector2(650, 1560),
		Vector2(650, 1750), Vector2(650, 1980)]
	var forest_loop: Array[Vector2] = [
		Vector2(650, 1560), Vector2(780, 1560), Vector2(900, 1560),
		Vector2(900, 1780), Vector2(900, 1980), Vector2(780, 1980),
		Vector2(650, 1980)]
	return [
		{"pts": bridge, "kind": "bridge"},
		{"pts": loop, "kind": "road"},
		{"pts": desert, "kind": "highway"},
		{"pts": turn, "kind": "road"},
		{"pts": canyon, "kind": "highway"},
		{"pts": river_bridge, "kind": "bridge"},
		{"pts": forest_ns, "kind": "road"},
		{"pts": forest_loop, "kind": "road"},
	]

## World bounds for the full map (city + expansion + Port Umbra).
const MAP_MIN := Vector2(-1300.0, -2500.0)
const MAP_MAX := Vector2(2180.0, 2950.0)
