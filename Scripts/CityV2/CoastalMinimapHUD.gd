class_name CoastalMinimapHUD
extends Control

## Program 5 Item 5 — circular rotating minimap (Gangstar/GTA feel,
## original rendering). Reuses the same pre-baked 240x240 world map
## texture from CityGridData (zero 3D passes, zero new textures);
## the local view is drawn as horizontal strips under a rotation
## transform so the map turns with the player and clips to a circle.
## Health arc (green) + armor arc (blue) hug the bottom rim like the
## reference; markers: mission target, next mission giver, gun shop,
## garages/fuel, police units, nearby collectibles; N rides the rim.

const ExpansionData := preload("res://Scripts/CityV2/WorldExpansionData.gd")
const TEX_SIZE: int = 240
const WORLD_SIZE: float = 2000.0
const HALF_WORLD: float = 1000.0
const VIEW_RADIUS_M: float = 175.0 # metres from centre to rim

var _map_tex: ImageTexture
var _player_pos: Vector3 = Vector3.ZERO
var _player_yaw: float = 0.0
var _district_name: String = "Coastal"
var _district_ar: String = "Coastal"
var _grid_data: CityGridData
var _font: Font
var _fuel_stations: Array[Vector3] = []
var _has_mission: bool = false
var _mission_target: Vector3 = Vector3.ZERO
var _hp_frac: float = 1.0
var _armor_frac: float = 0.0
var _police_pos: Array = [] # Array[Vector3]
var _shop_pos: Vector3 = Vector3(568.5, 0.0, -158.0)
var _has_shop: bool = true
var _next_mission_pos: Vector3 = Vector3.ZERO
var _has_next_mission: bool = false
var _collectibles: Array = [] # Array[Vector4] x,z,tier,found
var _director: Node = null # P8-B1 cached for mission/gang markers
# PROFESSIONAL WS-A combat focus: the 198 px minimap + its marker
# soup (GUN label, houses, collectibles, givers, territory text)
# dominated the top-left during gunfights. In combat it eases to
# ~134 px at 60% alpha and draws only police / mission target /
# player / health arcs; full size + markers return after.
var _combat_focus: bool = false
var _combat_k: float = 0.0 # eased 0 (normal) .. 1 (combat)
var _base_side: float = 0.0 # authored side, captured once

func _ready() -> void:
	add_to_group("localization_changed") # Program 7: live EN/AR relabel
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	# WS-A safe area: the disc must never clip off-screen at
	# 1280x720 / 1560x720 or across a live resize between them.
	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area.call_deferred()

## Clamp own rect inside the viewport with a 10 px margin,
## shrinking (staying square) only if the window is too small.
func _apply_safe_area() -> void:
	var vp := get_viewport_rect().size
	if vp.x < 50.0 or vp.y < 50.0:
		return
	var side := minf(minf(size.x, size.y), minf(vp.x, vp.y) - 20.0)
	if side > 40.0 and (absf(size.x - side) > 1.0 \
			or absf(size.y - side) > 1.0) and size.x > vp.x - 20.0:
		size = Vector2(side, side)
	var r := get_global_rect()
	var dx := 0.0
	var dy := 0.0
	if r.position.x < 10.0:
		dx = 10.0 - r.position.x
	elif r.end.x > vp.x - 10.0:
		dx = vp.x - 10.0 - r.end.x
	if r.position.y < 10.0:
		dy = 10.0 - r.position.y
	elif r.end.y > vp.y - 10.0:
		dy = vp.y - 10.0 - r.end.y
	if dx != 0.0 or dy != 0.0:
		position += Vector2(dx, dy)
	queue_redraw()

## PROFESSIONAL WS-A: ProfessionalHUD combat-focus driver.
func set_combat_focus(on: bool) -> void:
	_combat_focus = on

func combat_focus() -> bool:
	return _combat_focus

func _process(delta: float) -> void:
	if _base_side <= 0.0 and size.x > 40.0:
		_base_side = size.x
	var target := 1.0 if _combat_focus else 0.0
	if absf(_combat_k - target) < 0.001:
		return
	_combat_k = move_toward(_combat_k, target, delta * 3.5)
	if _base_side > 40.0:
		var side := lerpf(_base_side, _base_side * 0.68, _combat_k)
		# Top-left anchored (CoastalTestRoot): shrink toward corner.
		offset_right = offset_left + side
		offset_bottom = offset_top + side
	modulate.a = lerpf(1.0, 0.60, _combat_k)
	queue_redraw()

func set_markers(stations: Array[Vector3], has_mission: bool, mission_target: Vector3) -> void:
	_fuel_stations = stations
	_has_mission = has_mission
	_mission_target = mission_target

## Item 5 extended state, fed by CoastalTestRoot at ~4 Hz.
func set_hud_state(hp_frac: float, armor_frac: float, police_pos: Array,
		shop_pos: Vector3, has_next: bool, next_pos: Vector3,
		collectibles: Array) -> void:
	_hp_frac = clampf(hp_frac, 0.0, 1.0)
	_armor_frac = clampf(armor_frac, 0.0, 1.0)
	_police_pos = police_pos
	_shop_pos = shop_pos
	_has_next_mission = has_next
	_next_mission_pos = next_pos
	_collectibles = collectibles

func setup(grid_data: CityGridData) -> void:
	_grid_data = grid_data
	_bake_map_texture()
	queue_redraw()

func update_player(world_pos: Vector3, facing_yaw_rad: float) -> void:
	_player_pos = world_pos
	_player_yaw = facing_yaw_rad
	# P8-B2: expansion district names outside the city grid.
	var zone := ExpansionData.zone_name(world_pos)
	if not zone.is_empty():
		_district_name = str(zone[0])
		_district_ar = str(zone[1])
	elif _grid_data:
		var c := _grid_data.world_to_cell(world_pos)
		var cell := _grid_data.get_cell(c.x, c.y)
		if cell:
			_district_name = _get_district_label(cell.district)
			_district_ar = _get_district_ar(cell.district)
	queue_redraw()

func get_district_ar() -> String:
	return _district_ar

## Program 7: district name in the active language (full English
## names: Financial District, Downtown, ...).
func get_district_name() -> String:
	return _district_ar if Localization.is_arabic() else _district_name

func get_district_en() -> String:
	return _district_name

func refresh() -> void:
	queue_redraw()

func get_player_uv() -> Vector2:
	return Vector2(
		clampf((_player_pos.x + HALF_WORLD) / WORLD_SIZE, 0.0, 1.0),
		clampf((_player_pos.z + HALF_WORLD) / WORLD_SIZE, 0.0, 1.0)
	)

func _bake_map_texture() -> void:
	if _grid_data == null:
		return
	var img := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGB8)
	var px_per_cell := TEX_SIZE / CityGridData.GRID_SIZE # 12 px per 100m cell

	for gx in range(CityGridData.GRID_SIZE):
		for gz in range(CityGridData.GRID_SIZE):
			var c := _grid_data.get_cell(gx, gz)
			var base_col := _district_color(c.district)
			if c.is_coastal_water:
				base_col = Color(0.14, 0.45, 0.68)
			var x0 := gx * px_per_cell
			var y0 := gz * px_per_cell

			for py in range(y0, y0 + px_per_cell):
				for px in range(x0, x0 + px_per_cell):
					var col := base_col
					if px == x0 or py == y0:
						col = col.darkened(0.12)
					if c.is_coastal_water and ((c.gz == 0 and py >= y0 + 5) or (c.gx == 19 and px <= x0 + 6)):
						col = Color(0.84, 0.76, 0.56)
					img.set_pixel(px, py, col)

			if c.road_mask != 0:
				var road_col := Color(0.92, 0.80, 0.45) if c.is_highway else Color(0.88, 0.89, 0.92)
				var cx := x0 + px_per_cell / 2
				var cy := y0 + px_per_cell / 2
				_fill_rect(img, cx - 2, cy - 2, 4, 4, road_col)
				if (c.road_mask & CityGridData.DIR_N) != 0:
					_fill_rect(img, cx - 2, y0, 4, px_per_cell / 2, road_col)
				if (c.road_mask & CityGridData.DIR_S) != 0:
					_fill_rect(img, cx - 2, cy, 4, px_per_cell / 2, road_col)
				if (c.road_mask & CityGridData.DIR_W) != 0:
					_fill_rect(img, x0, cy - 2, px_per_cell / 2, 4, road_col)
				if (c.road_mask & CityGridData.DIR_E) != 0:
					_fill_rect(img, cx, cy - 2, px_per_cell / 2, 4, road_col)

	_map_tex = ImageTexture.create_from_image(img)

func _fill_rect(img: Image, rx: int, ry: int, rw: int, rh: int, col: Color) -> void:
	for y in range(maxi(ry, 0), mini(ry + rh, TEX_SIZE)):
		for x in range(maxi(rx, 0), mini(rx + rw, TEX_SIZE)):
			img.set_pixel(x, y, col)

func _district_color(d: int) -> Color:
	match d:
		CityGridData.District.DOWNTOWN:
			return Color(0.42, 0.46, 0.54)
		CityGridData.District.FINANCIAL:
			return Color(0.38, 0.50, 0.62)
		CityGridData.District.INDUSTRIAL:
			return Color(0.52, 0.45, 0.36)
		CityGridData.District.HIGHWAY:
			return Color(0.40, 0.44, 0.42)
		_:
			return Color(0.36, 0.54, 0.37)

func _get_district_label(d: int) -> String:
	match d:
		CityGridData.District.DOWNTOWN: return "Downtown"
		CityGridData.District.FINANCIAL: return "Financial District"
		CityGridData.District.INDUSTRIAL: return "Industrial District"
		CityGridData.District.HIGHWAY: return "Highway"
		_: return "Coastal"

func _get_district_ar(d: int) -> String:
	match d:
		CityGridData.District.DOWNTOWN: return "Downtown"
		CityGridData.District.FINANCIAL: return "Financial District"
		CityGridData.District.INDUSTRIAL: return "Industrial District"
		CityGridData.District.HIGHWAY: return "Highway"
		_: return "Coastal"

# -------------------------------------------------------------- draw
func _centre() -> Vector2:
	return size * 0.5

func _radius() -> float:
	return minf(size.x, size.y) * 0.5 - 11.0

func _world_to_screen(pos: Vector3, clamp_rim: bool) -> Vector2:
	var off := Vector2(pos.x - _player_pos.x, pos.z - _player_pos.z)
	var s := _radius() / VIEW_RADIUS_M
	var p := off.rotated(_player_yaw) * s
	var r := _radius() - 13.0
	if clamp_rim and p.length() > r:
		p = p.normalized() * r
	return _centre() + p

func _draw() -> void:
	var c := _centre()
	var r := _radius()
	if r < 20.0:
		return
	# Sea/dark base disc + soft shadow.
	draw_circle(c + Vector2(0, 3), r + 2.0, Color(0, 0, 0, 0.35))
	draw_circle(c, r, Color(0.13, 0.36, 0.55))
	if _map_tex:
		_draw_map_strips(c, r)
	# Inner vignette ring for depth.
	draw_arc(c, r - 7.0, 0, TAU, 64, Color(0, 0, 0, 0.20), 14.0, true)
	if not _combat_focus:
		_draw_gps(c, r) # WS-A: route line yields in combat
	_draw_markers(c, r)
	# Player arrow (always pointing up: map rotates under it).
	draw_circle(c, 13.0, Color(0, 0, 0, 0.30))
	var pts := PackedVector2Array([
		c + Vector2(0, -12), c + Vector2(8, 9),
		c + Vector2(0, 4), c + Vector2(-8, 9)])
	draw_colored_polygon(pts, Color.WHITE)
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]),
		Color(0.08, 0.10, 0.14), 1.6, true)
	# Rim + north indicator riding the rim.
	draw_arc(c, r, 0, TAU, 72, Color(0.06, 0.08, 0.11, 0.85), 5.0, true)
	draw_arc(c, r, 0, TAU, 72, Color(1, 1, 1, 0.75), 2.0, true)
	var north_dir := Vector2(0, -1).rotated(_player_yaw)
	var np := c + north_dir * (r - 1.0)
	draw_circle(np, 10.0, Color(0.05, 0.07, 0.10, 0.88))
	if _font:
		draw_string(_font, np + Vector2(-4.5, 5.0), "N",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1.0, 0.85, 0.35))
	_draw_health_arcs(c, r)

func _draw_map_strips(c: Vector2, r: float) -> void:
	# Local space = metres relative to the player (x east, y south in
	# world z). Rotating the canvas by the facing yaw puts forward up.
	var s := r / VIEW_RADIUS_M
	draw_set_transform(c, _player_yaw, Vector2(s, s))
	var centre_px := get_player_uv() * float(TEX_SIZE)
	var px_per_m := float(TEX_SIZE) / WORLD_SIZE
	# Local rect that maps inside the baked world (outside = sea base).
	var world_rect := Rect2(-HALF_WORLD - _player_pos.x,
		-HALF_WORLD - _player_pos.z, WORLD_SIZE, WORLD_SIZE)
	var strip_h := 9.0
	var y := -VIEW_RADIUS_M
	while y < VIEW_RADIUS_M:
		var y_mid := y + strip_h * 0.5
		var half_w := sqrt(maxf(VIEW_RADIUS_M * VIEW_RADIUS_M - y_mid * y_mid, 0.0))
		var dest := Rect2(-half_w, y, half_w * 2.0, strip_h + 0.6)
		dest = dest.intersection(world_rect)
		if dest.size.x > 0.5 and dest.size.y > 0.5:
			var src := Rect2(centre_px + dest.position * px_per_m,
				dest.size * px_per_m)
			draw_texture_rect_region(_map_tex, dest, src)
		y += strip_h
	_draw_expansion_local()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## P8 final integration fix: expansion shapes must clip to the minimap
## circle like the baked-map strips do; unclipped, the desert rect and
## the Port Umbra ellipse spill across the whole screen (visible in the
## B2/B3 pin screenshots). Strips/lines below are clipped to
## VIEW_RADIUS_M in local (metres-relative-to-player) space.
func _draw_clipped_rect(rect: Rect2, color: Color) -> void:
	var strip_h := 9.0
	var y := -VIEW_RADIUS_M
	while y < VIEW_RADIUS_M:
		var y_mid := y + strip_h * 0.5
		if y_mid >= rect.position.y \
				and y_mid <= rect.position.y + rect.size.y:
			var half_w := sqrt(maxf(VIEW_RADIUS_M * VIEW_RADIUS_M
				- y_mid * y_mid, 0.0))
			var x0 := maxf(rect.position.x, -half_w)
			var x1 := minf(rect.position.x + rect.size.x, half_w)
			if x1 > x0:
				draw_rect(Rect2(x0, y, x1 - x0, strip_h + 0.6), color)
		y += strip_h

func _draw_clipped_ellipse(centre: Vector2, radii: Vector2,
		color: Color) -> void:
	var strip_h := 9.0
	var y := -VIEW_RADIUS_M
	while y < VIEW_RADIUS_M:
		var y_mid := y + strip_h * 0.5
		var t := (y_mid - centre.y) / radii.y
		if absf(t) < 1.0:
			var dx := radii.x * sqrt(1.0 - t * t)
			var half_w := sqrt(maxf(VIEW_RADIUS_M * VIEW_RADIUS_M
				- y_mid * y_mid, 0.0))
			var x0 := maxf(centre.x - dx, -half_w)
			var x1 := minf(centre.x + dx, half_w)
			if x1 > x0:
				draw_rect(Rect2(x0, y, x1 - x0, strip_h + 0.6), color)
		y += strip_h

func _draw_clipped_line(a: Vector2, b: Vector2, color: Color,
		width: float) -> void:
	# Segment-circle clip against the minimap rim.
	var d := b - a
	var qa := d.dot(d)
	if qa < 0.001:
		return
	var qb := 2.0 * a.dot(d)
	var qc := a.dot(a) - VIEW_RADIUS_M * VIEW_RADIUS_M
	var disc := qb * qb - 4.0 * qa * qc
	if disc < 0.0:
		return
	var sq := sqrt(disc)
	var t0 := maxf((-qb - sq) / (2.0 * qa), 0.0)
	var t1 := minf((-qb + sq) / (2.0 * qa), 1.0)
	if t1 <= t0:
		return
	draw_line(a + d * t0, a + d * t1, color, width)

func _draw_clipped_dot(p: Vector2, radius: float, color: Color) -> void:
	# Rim-clamp like the other markers so dots never leave the circle.
	var max_r := VIEW_RADIUS_M - 14.0
	if p.length() > max_r:
		p = p.normalized() * max_r
	draw_circle(p, radius, color)

## P8-B2: desert land, island and expansion roads in minimap local
## space (metres relative to the player, already transformed).
func _draw_expansion_local() -> void:
	var px := _player_pos.x
	var pz := _player_pos.z
	# Desert ground (south-west) + island landmass.
	_draw_clipped_rect(Rect2(-1300.0 - px, 1000.0 - pz, 1100.0, 1900.0),
		Color(0.66, 0.54, 0.33))
	var ic := Vector2(ExpansionData.ISLAND_CENTRE.x - px,
		ExpansionData.ISLAND_CENTRE.y - pz)
	_draw_clipped_ellipse(ic, ExpansionData.ISLAND_RADII,
		Color(0.48, 0.56, 0.32))
	for line in ExpansionData.map_lines():
		var prev := Vector2.ZERO
		var first := true
		for p in line["pts"]:
			var pt := Vector2(p.x - px, p.y - pz)
			if not first:
				_draw_clipped_line(prev, pt, Color(0.92, 0.80, 0.45), 13.0)
			prev = pt
			first = false
	# Gas station + motel dots.
	_draw_clipped_dot(Vector2(ExpansionData.GAS_CENTRE.x - px,
		ExpansionData.GAS_CENTRE.y - pz), 11.0, Color(0.95, 0.55, 0.15))
	_draw_clipped_dot(Vector2(ExpansionData.MOTEL_CENTRE.x - px,
		ExpansionData.MOTEL_CENTRE.y - pz), 11.0, Color(0.85, 0.45, 0.85))
	# P8-B3 Port Umbra island (dark) + boat channel + dock dot.
	var uc := Vector2(1780.0 - px, -260.0 - pz)
	_draw_clipped_ellipse(uc, Vector2(310.0, 250.0),
		Color(0.20, 0.24, 0.22))
	var prev_u := Vector2.ZERO
	for i in range(25):
		var a2 := TAU * float(i) / 24.0
		var pt_u := uc + Vector2(cos(a2) * 310.0, sin(a2) * 250.0)
		if i > 0:
			_draw_clipped_line(prev_u, pt_u, Color(0.55, 0.62, 0.58), 5.0)
		prev_u = pt_u
	_draw_clipped_line(Vector2(926.0 - px, -255.0 - pz),
		Vector2(1452.0 - px, -260.0 - pz), Color(0.45, 0.85, 1.0, 0.85), 7.0)
	_draw_clipped_dot(Vector2(1452.0 - px, -260.0 - pz), 12.0,
		Color(0.45, 0.90, 0.85))
	_draw_clipped_dot(Vector2(926.0 - px, -250.0 - pz), 10.0,
		Color(0.45, 0.85, 1.0))

func _draw_markers(c: Vector2, r: float) -> void:
	# P8-B1 gang territory tint (under everything else).
	if _director == null or not is_instance_valid(_director):
		_director = get_tree().get_first_node_in_group("gameplay_director")
	var territories: Array = [
		[Vector3(461, 0, -76), Color(0.72, 0.38, 1.0)],
		[Vector3(369, 0, -32), Color(0.90, 0.22, 0.22)],
		[Vector3(847, 0, -331), Color(0.20, 0.85, 0.78)],
	]
	if _director != null:
		var gangs: Node = _director.get("gangs")
		# P10 integration: territory_states() so captured turf draws
		# green (YOUR TURF) instead of the gang colour forever.
		if gangs != null and gangs.has_method("territory_states"):
			var states: Array = gangs.call("territory_states")
			if not states.is_empty():
				territories.clear()
				for t in states:
					territories.append([t["centre"], t["color"],
						float(t.get("radius", 30.0)),
						str(t.get("owner", "gang")) == "player"])
	var scale_m := r / VIEW_RADIUS_M
	for t in territories:
		var tp := _world_to_screen(t[0], false)
		var tr := (float(t[2]) if t.size() > 2 else 30.0) * scale_m
		if tp.distance_to(c) > r + tr:
			continue
		var col: Color = t[1]
		draw_circle(tp, tr, Color(col.r, col.g, col.b, 0.30))
		draw_arc(tp, tr, 0, TAU, 40, Color(col.r, col.g, col.b, 0.9), 2.2, true)
		if not _combat_focus and t.size() > 3 and bool(t[3]) and tp.distance_to(c) < r - 36.0: # captured: label it yours (inside rim)
			var fnt := ThemeDB.fallback_font
			draw_string(fnt, tp + Vector2(-34, 4), "★ YOUR TURF",
				HORIZONTAL_ALIGNMENT_CENTER, 68, 11,
				Color(0.55, 1.0, 0.62, 0.95))
	if not _combat_focus: # WS-A: marker soup yields in combat (police/mission below stay)
		# Nearby collectibles (not rim-clamped; only inside the view).
		var tier_cols := [Color(1.0, 0.82, 0.20), Color(1.0, 0.55, 0.15),
			Color(0.95, 0.30, 0.75)]
		for e in _collectibles:
			var v: Vector4 = e
			if v.w > 0.5:
				continue
			var p := _world_to_screen(Vector3(v.x, 0, v.y), false)
			if p.distance_to(c) > r - 10.0:
				continue
			var col: Color = tier_cols[clampi(int(v.z), 0, 2)]
			draw_colored_polygon(PackedVector2Array([
				p + Vector2(0, -6), p + Vector2(4.5, 0),
				p + Vector2(0, 6), p + Vector2(-4.5, 0)]), col)
		# Garages / fuel stations.
		for st_pos in _fuel_stations:
			var p := _world_to_screen(st_pos, true)
			draw_circle(p, 7.0, Color(0.10, 0.55, 0.85, 0.95))
			draw_arc(p, 7.0, 0, TAU, 20, Color.WHITE, 1.6, true)
			draw_circle(p, 2.6, Color.WHITE)
		# P8-B1 enterable buildings: house icons (roof + body), nearest one
		# rim-clamped with a pulse so there is always a door to head for.
		if InteriorManager.markers_enabled:
			var nearest: Dictionary = InteriorManager.nearest_enterable(_player_pos)
			for m in InteriorManager.enterable_map_markers():
				var dist_m := Vector2(m["pos"].x - _player_pos.x,
					m["pos"].z - _player_pos.z).length()
				var is_nearest: bool = not nearest.is_empty() \
					and str(nearest.get("id", "")) == str(m["id"])
				if dist_m > VIEW_RADIUS_M and not is_nearest:
					continue
				var mp := _world_to_screen(m["pos"], is_nearest)
				var col: Color = m["color"]
				if is_nearest and dist_m > VIEW_RADIUS_M:
					var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.006)
					draw_arc(mp, 11.0 + pulse * 3.0, 0, TAU, 24,
						Color(1.0, 0.82, 0.30, 0.9 - pulse * 0.4), 2.2, true)
				# House glyph: roof triangle + body + door notch.
				draw_colored_polygon(PackedVector2Array([
					mp + Vector2(-7, -1), mp + Vector2(0, -8), mp + Vector2(7, -1)]),
					Color(1.0, 0.82, 0.30))
				draw_rect(Rect2(mp + Vector2(-5.5, -1), Vector2(11, 8)), col)
				draw_rect(Rect2(mp + Vector2(-5.5, -1), Vector2(11, 8)),
					Color.WHITE, false, 1.4)
				draw_rect(Rect2(mp + Vector2(-1.6, 2.5), Vector2(3.2, 4.5)),
					Color(0.08, 0.10, 0.14))
		# Gun shop. P10-WS3: red disc + white pistol glyph + pulse ring
		# (was a green "$", which read as money, not weapons).
		if _has_shop:
			var p := _world_to_screen(_shop_pos, true)
			var pulse3 := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.006)
			draw_arc(p, 12.0 + pulse3 * 4.0, 0, TAU, 28,
				Color(1.0, 0.42, 0.32, 0.9 - pulse3 * 0.45), 2.4, true)
			draw_circle(p, 10.5, Color(0.72, 0.16, 0.12, 0.97))
			draw_arc(p, 10.5, 0, TAU, 24, Color.WHITE, 1.8, true)
			draw_colored_polygon(PackedVector2Array([
				p + Vector2(-7, -3.5), p + Vector2(7, -3.5),
				p + Vector2(7, -0.5), p + Vector2(1.5, -0.5),
				p + Vector2(3, 6), p + Vector2(-1, 6),
				p + Vector2(-2.5, -0.5), p + Vector2(-7, -0.5)]), Color.WHITE)
			# FIX WS-C: name + distance under the gun-shop disc so the
			# red icon reads as WEAPONS, not a mystery blip.
			if _font:
				var shop_d := int(round(Vector2(_shop_pos.x - _player_pos.x,
					_shop_pos.z - _player_pos.z).length()))
				var shop_txt := "GUN %dm" % shop_d
				var shop_w := _font.get_string_size(shop_txt,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
				draw_rect(Rect2(p + Vector2(-shop_w * 0.5 - 3, 11),
					Vector2(shop_w + 6, 15)), Color(0.35, 0.06, 0.05, 0.88))
				draw_string(_font, p + Vector2(-shop_w * 0.5, 23), shop_txt,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 0.85, 0.75))
		# P8-B1 ALL mission givers: gold star = available (pulsing, rim
		# clamped), grey = locked, green = done. No mission is hidden.
		var drew_givers := false
		if _director != null:
			var missions: Node = _director.get("missions")
			if missions != null and missions.has_method("mission_states"):
				drew_givers = true
				for st in missions.call("mission_states"):
					var p := _world_to_screen(st["pos"], true)
					var state := str(st["state"])
					var col := Color(1.0, 0.80, 0.22)
					if state == "locked":
						col = Color(0.55, 0.55, 0.58)
					elif state == "done":
						col = Color(0.35, 0.95, 0.45)
					var disc_r := 10.5 if state == "available" else 7.0
					draw_circle(p, disc_r, Color(0.08, 0.10, 0.14, 0.78))
					if state == "available" and not _has_mission:
						var pulse2 := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.006)
						draw_arc(p, 12.0 + pulse2 * 4.0, 0, TAU, 28,
							Color(1.0, 0.82, 0.25, 0.9 - pulse2 * 0.45), 2.4, true)
					draw_colored_polygon(_star(p, 8.5 if state == "available" else 5.5,
						3.6 if state == "available" else 2.4), col)
		if not drew_givers and _has_next_mission and not _has_mission:
			var p2 := _world_to_screen(_next_mission_pos, true)
			draw_circle(p2, 10.0, Color(0.08, 0.10, 0.14, 0.75))
			draw_colored_polygon(_star(p2, 8.5, 3.6), Color(1.0, 0.80, 0.22))
	# Police units: red/blue strobe blips.
	var strobe := (Time.get_ticks_msec() / 280) % 2 == 0
	for pos in _police_pos:
		var p := _world_to_screen(pos, true)
		draw_circle(p, 7.5, Color(0.90, 0.15, 0.15) if strobe
			else Color(0.15, 0.35, 0.95))
		draw_arc(p, 7.5, 0, TAU, 20, Color.WHITE, 1.8, true)
	# Active mission target: orange disc + "!" + pulse ring.
	if _has_mission:
		var p := _world_to_screen(_mission_target, true)
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.006)
		draw_arc(p, 12.0 + pulse * 4.0, 0, TAU, 28,
			Color(1.0, 0.62, 0.15, 0.85 - pulse * 0.4), 2.5, true)
		draw_circle(p, 10.0, Color(1.0, 0.55, 0.12))
		draw_arc(p, 10.0, 0, TAU, 24, Color.WHITE, 2.0, true)
		if _font:
			draw_string(_font, p + Vector2(-2.2, 6.0), "!",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color.WHITE)

## P11-WS4 GPS route on the minimap: the MapSystem A* road polyline
## (bends at real junctions), clipped to the rim, with direction
## chevrons, rim-clamped pin and remaining by-road distance.
func _draw_gps(c: Vector2, r: float) -> void:
	var map_sys := get_tree().get_first_node_in_group("map_system")
	if map_sys == null or not map_sys.has_method("gps_target"):
		return
	var gps: Dictionary = map_sys.call("gps_target")
	if not bool(gps.get("active", false)):
		return
	var target: Vector3 = gps["pos"]
	var tp := _world_to_screen(target, true)
	# Screen-space route: player centre, then each road waypoint
	# (unclamped -- segments are circle-clipped below).
	var pts: Array[Vector2] = [c]
	var remaining := 0.0
	if map_sys.has_method("gps_route"):
		var route: Dictionary = map_sys.call("gps_route")
		var wpts: PackedVector2Array = route.get("points",
			PackedVector2Array())
		var prev_w := Vector2(_player_pos.x, _player_pos.z)
		for i in range(1, wpts.size()):
			pts.append(_world_to_screen(
				Vector3(wpts[i].x, 0, wpts[i].y), false))
			remaining += prev_w.distance_to(wpts[i])
			prev_w = wpts[i]
	if pts.size() < 2:
		pts.append(_world_to_screen(target, false))
		remaining = Vector2(target.x - _player_pos.x,
			target.z - _player_pos.z).length()
	var clip_r := r - 7.0
	for pass_i in range(2):
		var col := Color(0.02, 0.10, 0.18, 0.92) if pass_i == 0 \
			else Color(0.25, 0.85, 1.0, 0.97)
		var wid := 6.4 if pass_i == 0 else 3.6
		for i in range(pts.size() - 1):
			var seg := _clip_segment_circle(pts[i] - c, pts[i + 1] - c,
				clip_r)
			if seg.size() == 2:
				draw_line(c + seg[0], c + seg[1], col, wid, true)
	# Chevrons along the visible route, pointing to the destination.
	var carry := 20.0
	for i in range(pts.size() - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var seg_len := a.distance_to(b)
		if seg_len < 1.0:
			continue
		var dir := (b - a) / seg_len
		var side := Vector2(-dir.y, dir.x)
		var at := carry
		while at < seg_len:
			var p := a + dir * at
			if p.distance_to(c) < clip_r - 4.0:
				draw_polyline(PackedVector2Array([
					p - dir * 5.0 + side * 4.0, p + dir * 3.5,
					p - dir * 5.0 - side * 4.0]), Color.WHITE, 2.0, true)
			at += 34.0
		carry = at - seg_len
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.008)
	draw_arc(tp, 11.0 + pulse * 4.0, 0, TAU, 28,
		Color(0.25, 0.85, 1.0, 0.95 - pulse * 0.4), 2.6, true)
	draw_circle(tp, 6.5, Color(0.10, 0.55, 0.85, 0.97))
	draw_arc(tp, 6.5, 0, TAU, 20, Color.WHITE, 1.6, true)
	if _font:
		var txt := "%.1f km" % (remaining / 1000.0) \
			if remaining >= 1000.0 else "%d m" % int(remaining)
		# Keep the distance readable when the pin rides the rim.
		var lp := Vector2(clampf(tp.x, c.x - r + 34.0, c.x + r - 34.0),
			clampf(tp.y + 24.0, c.y - r + 16.0, c.y + r - 4.0))
		draw_string(_font, lp + Vector2(-29, 0), txt,
			HORIZONTAL_ALIGNMENT_CENTER, 60, 14, Color(0, 0, 0, 0.85))
		draw_string(_font, lp + Vector2(-30, -1), txt,
			HORIZONTAL_ALIGNMENT_CENTER, 60, 14, Color(0.55, 0.92, 1.0))

## Segment vs circle (centred on origin) clip for the GPS polyline.
func _clip_segment_circle(a: Vector2, b: Vector2, radius: float) -> Array:
	var d := b - a
	var qa := d.dot(d)
	if qa < 0.001:
		return []
	var qb := 2.0 * a.dot(d)
	var qc := a.dot(a) - radius * radius
	var disc := qb * qb - 4.0 * qa * qc
	if disc < 0.0:
		return []
	var sq := sqrt(disc)
	var t0 := maxf((-qb - sq) / (2.0 * qa), 0.0)
	var t1 := minf((-qb + sq) / (2.0 * qa), 1.0)
	if t1 <= t0:
		return []
	return [a + d * t0, a + d * t1]

func _star(centre: Vector2, r_out: float, r_in: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 10:
		var ang := -PI * 0.5 + i * PI / 5.0
		var rr := r_out if i % 2 == 0 else r_in
		pts.append(centre + Vector2(cos(ang), sin(ang)) * rr)
	return pts

func _draw_health_arcs(c: Vector2, r: float) -> void:
	# Gangstar-style arc under the minimap: sweeps the bottom rim
	# from lower-left (153°) through bottom (90°) to lower-right (27°).
	var a0 := deg_to_rad(153.0)
	var a1 := deg_to_rad(27.0)
	_arc_line(c, r + 7.0, a0, a1, 1.0, Color(0, 0, 0, 0.55), 8.0)
	var hp_col := Color(0.25, 0.92, 0.38)
	if _hp_frac < 0.30:
		hp_col = Color(0.95, 0.28, 0.22)
	elif _hp_frac < 0.55:
		hp_col = Color(1.0, 0.72, 0.22)
	_arc_line(c, r + 7.0, a0, a1, _hp_frac, hp_col, 7.0)
	# Heart at the arc start.
	var hp_pos := c + Vector2(cos(a0), sin(a0)) * (r + 7.0)
	draw_circle(hp_pos, 9.0, Color(0.05, 0.07, 0.10, 0.85))
	draw_colored_polygon(PackedVector2Array([
		hp_pos + Vector2(0, 5), hp_pos + Vector2(-6, -1),
		hp_pos + Vector2(-3.5, -5), hp_pos + Vector2(0, -2),
		hp_pos + Vector2(3.5, -5), hp_pos + Vector2(6, -1)]),
		Color(1.0, 0.45, 0.50))
	if _armor_frac > 0.01:
		_arc_line(c, r - 6.0, a0, a1, 1.0, Color(0, 0, 0, 0.35), 5.0)
		_arc_line(c, r - 6.0, a0, a1, _armor_frac,
			Color(0.35, 0.70, 1.0), 4.5)

func _arc_line(c: Vector2, r: float, a0: float, a1: float, frac: float,
		col: Color, width: float) -> void:
	if frac <= 0.001:
		return
	var steps := maxi(2, int(40.0 * frac))
	var prev := c + Vector2(cos(a0), sin(a0)) * r
	draw_circle(prev, width * 0.5, col)
	for i in range(1, steps + 1):
		var ang := lerpf(a0, a1, frac * float(i) / float(steps))
		var p := c + Vector2(cos(ang), sin(ang)) * r
		draw_line(prev, p, col, width, true)
		prev = p
	draw_circle(prev, width * 0.5, col)
