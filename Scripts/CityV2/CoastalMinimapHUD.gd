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

const TEX_SIZE: int = 240
const WORLD_SIZE: float = 2000.0
const HALF_WORLD: float = 1000.0
const VIEW_RADIUS_M: float = 175.0 # metres from centre to rim

var _map_tex: ImageTexture
var _player_pos: Vector3 = Vector3.ZERO
var _player_yaw: float = 0.0
var _district_name: String = "Coastal"
var _district_ar: String = "الساحلية"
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

func _ready() -> void:
	add_to_group("localization_changed") # Program 7: live EN/AR relabel
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font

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
	if _grid_data:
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
		CityGridData.District.DOWNTOWN: return "وسط البلد"
		CityGridData.District.FINANCIAL: return "الحي المالي"
		CityGridData.District.INDUSTRIAL: return "المنطقة الصناعية"
		CityGridData.District.HIGHWAY: return "الطريق السريع"
		_: return "الساحلية"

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
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_markers(c: Vector2, r: float) -> void:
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
	# Phase 8 enterable buildings: small coloured door dots.
	if InteriorManager.markers_enabled:
		for m in InteriorManager.enterable_map_markers():
			if Vector2(m["pos"].x - _player_pos.x, m["pos"].z - _player_pos.z).length() > VIEW_RADIUS_M:
				continue
			var mp := _world_to_screen(m["pos"], false)
			# One canvas draw per marker: an antialiased arc measured
			# ~5 draw calls per marker at the downtown pin (phase 8 A/B).
			draw_circle(mp, 6.0, m["color"])
	# Gun shop.
	if _has_shop:
		var p := _world_to_screen(_shop_pos, true)
		draw_circle(p, 8.5, Color(0.16, 0.62, 0.30, 0.95))
		draw_arc(p, 8.5, 0, TAU, 20, Color.WHITE, 1.6, true)
		if _font:
			draw_string(_font, p + Vector2(-4.0, 5.0), "$",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)
	# Next mission giver (gold star) when no mission is active.
	if _has_next_mission and not _has_mission:
		var p := _world_to_screen(_next_mission_pos, true)
		draw_circle(p, 10.0, Color(0.08, 0.10, 0.14, 0.75))
		draw_colored_polygon(_star(p, 8.5, 3.6), Color(1.0, 0.80, 0.22))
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
