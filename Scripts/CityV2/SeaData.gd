class_name SeaData
extends RefCounted

## Program 8 Part B3 — shared sea / second-city layout data.
## Swimming (SeaLifeModule + HeroControllerV3), the rideable boat
## (DriveableBoatV2), Port Umbra geometry (SecondCityModule), the
## full map / minimap and the gloom blend all read these numbers so
## water, land, markers and maps cannot disagree. Pure data/math:
## no assets, safe to preload anywhere.

const WATER_Y := -0.42 # ocean plane height (OceanHorizonV2)

# ------------------------------------------------------------- Port Umbra
## The second, scarier city: a fog-bound abandoned island port east
## across the sea. Reachable by boat (or a long swim) only — there is
## deliberately NO car bridge to it.
const UMBRA_CENTRE := Vector2(1780.0, -260.0)
const UMBRA_RADII := Vector2(310.0, 250.0)
const UMBRA_Y := 1.4 # town plateau height
const UMBRA_DOCK := Vector3(1452.0, 0.9, -260.0) # pier deck centre
const UMBRA_BERTH := Vector3(1440.0, WATER_Y, -260.0) # boat berth
const UMBRA_WAREHOUSE := Vector3(1935.0, UMBRA_Y, -95.0)
const UMBRA_HOTEL := Vector3(1780.0, UMBRA_Y, -330.0)
const UMBRA_CHAPEL := Vector3(1780.0, UMBRA_Y, -430.0)
const UMBRA_GRAVEYARD := Vector3(1985.0, UMBRA_Y, -330.0)
const UMBRA_NOTICE := Vector3(1512.0, UMBRA_Y, -238.0) # mission board
const GHOST_SHIP := Vector3(1620.0, WATER_Y, -640.0)

# ------------------------------------------------------------- mainland
const MARINA_BERTH := Vector3(920.5, WATER_Y, -250.0)
const MARINA_QUAY := Vector3(909.5, 0.55, -250.0)
const HARBOR_ISLAND_CENTRE := Vector2(-50.0, -2180.0)
const HARBOR_ISLAND_RADII := Vector2(300.0, 230.0)

## Buoyed boat channel: Grand Marina -> Port Umbra dock.
static func route_buoys() -> Array[Vector3]:
	var pts: Array[Vector3] = []
	var x := 985.0
	while x <= 1405.0:
		pts.append(Vector3(x, WATER_Y, -255.0))
		x += 84.0
	return pts

static func ellipse_r(pos: Vector3, centre: Vector2, radii: Vector2) -> float:
	var dx := (pos.x - centre.x) / radii.x
	var dz := (pos.z - centre.y) / radii.y
	return sqrt(dx * dx + dz * dz)

## Port Umbra ground height at a position (plateau -> shore -> seabed).
static func umbra_ground_y(pos: Vector3) -> float:
	var r := ellipse_r(pos, UMBRA_CENTRE, UMBRA_RADII)
	if r <= 0.86:
		return UMBRA_Y
	if r >= 1.04:
		return -1.6
	return lerpf(UMBRA_Y, -1.6, (r - 0.86) / 0.18)

## True when the position is over open water (not land, not a deck).
## Callers also check height: standing on the bridge deck over the
## north sea is not swimming until you actually fall in.
static func is_water(pos: Vector3) -> bool:
	# Port Umbra island landmass.
	if ellipse_r(pos, UMBRA_CENTRE, UMBRA_RADII) < 1.0:
		return false
	# Harbor Island landmass.
	if ellipse_r(pos, HARBOR_ISLAND_CENTRE, HARBOR_ISLAND_RADII) < 1.0:
		return false
	# East sea + Grand Marina basin.
	if pos.x > 995.0 and pos.z > -1100.0 and pos.z < 1100.0:
		return true
	if pos.x > 914.0 and pos.z > -720.0 and pos.z < 320.0:
		return true # marina basin beside the quay/piers
	if pos.x > 948.0 and pos.z >= 320.0 and pos.z < 1000.0:
		return true # east beach waterline
	# North sea (Corniche / district waterfront / bridge crossing).
	if pos.z < -995.0 and pos.x > -1100.0 and pos.x < 1100.0:
		return true
	if pos.z < -1000.0 and pos.x >= -620.0 and pos.x <= -180.0:
		return true # coastal district promenade edge
	# Open sea around the two islands.
	if Vector2(pos.x - UMBRA_CENTRE.x, pos.z - UMBRA_CENTRE.y).length() < 760.0:
		return true
	if pos.z < -1750.0 and pos.x > -700.0 and pos.x < 600.0:
		return true # around Harbor Island / under the bridge span
	if pos.x > 995.0:
		return true # far east open sea (boat free-roam)
	return false

## Swim safety boundary: beyond this the current pushes you back.
static func swim_out_of_bounds(pos: Vector3) -> bool:
	if pos.x > 2320.0 or pos.x < -1250.0:
		return true
	if pos.z < -2720.0 or pos.z > 1250.0:
		return true
	# Too far from any shore in the east channel.
	if pos.x > 1100.0 and ellipse_r(pos, UMBRA_CENTRE, UMBRA_RADII) > 2.6 \
			and pos.z > -1100.0:
		return true
	return false

## 0 = bright MotoCity day, 1 = full Port Umbra gloom. Local blend
## only; the permanent-daytime clock is never touched.
static func gloom_factor(pos: Vector3) -> float:
	var d := Vector2(pos.x - UMBRA_CENTRE.x, pos.z - UMBRA_CENTRE.y).length()
	return 1.0 - smoothstep(430.0, 760.0, d)

static func in_umbra(pos: Vector3) -> bool:
	return ellipse_r(pos, UMBRA_CENTRE, UMBRA_RADII) < 1.25

## [english, arabic] zone name or [] for the city grid.
static func zone_name(pos: Vector3) -> Array:
	if in_umbra(pos):
		return ["Port Umbra", "ميناء الظلال"]
	if pos.x > 1000.0 and pos.z > -900.0 and pos.z < 500.0:
		return ["The Sea — Port Umbra Channel", "البحر — قناة ميناء الظلال"]
	if is_water(pos):
		return ["The Sea", "البحر"]
	return []
