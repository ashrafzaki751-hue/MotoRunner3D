class_name CoastalMinimapHUD
extends Control

## Lightweight North-up 2D minimap rendered from CityGridData (zero 3D render passes).
## Pre-bakes a 240x240 world map texture once and draws a local 700m x 700m view + player arrow.

const TEX_SIZE: int = 240
const WORLD_SIZE: float = 2000.0
const HALF_WORLD: float = 1000.0
const VIEW_METERS: float = 700.0

var _map_tex: ImageTexture
var _player_pos: Vector3 = Vector3.ZERO
var _player_yaw: float = 0.0
var _district_name: String = "Coastal"
var _grid_data: CityGridData
var _font: Font
var _fuel_stations: Array[Vector3] = []
var _has_mission: bool = false
var _mission_target: Vector3 = Vector3.ZERO

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font

func set_markers(stations: Array[Vector3], has_mission: bool, mission_target: Vector3) -> void:
	_fuel_stations = stations
	_has_mission = has_mission
	_mission_target = mission_target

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
					# Subtle district grid outline
					if px == x0 or py == y0:
						col = col.darkened(0.12)
					# Coastline sand highlight on North/East beach cells
					if c.is_coastal_water and ((c.gz == 0 and py >= y0 + 5) or (c.gx == 19 and px <= x0 + 6)):
						col = Color(0.84, 0.76, 0.56)
					img.set_pixel(px, py, col)

			# Draw connected roads inside cell
			if c.road_mask != 0:
				var road_col := Color(0.76, 0.66, 0.36) if c.is_highway else Color(0.24, 0.25, 0.28)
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
			return Color(0.36, 0.40, 0.48)
		CityGridData.District.FINANCIAL:
			return Color(0.32, 0.44, 0.56)
		CityGridData.District.INDUSTRIAL:
			return Color(0.46, 0.39, 0.30)
		CityGridData.District.HIGHWAY:
			return Color(0.35, 0.38, 0.36)
		_:
			return Color(0.30, 0.48, 0.31)

func _get_district_label(d: int) -> String:
	match d:
		CityGridData.District.DOWNTOWN: return "Downtown"
		CityGridData.District.FINANCIAL: return "Financial"
		CityGridData.District.INDUSTRIAL: return "Industrial"
		CityGridData.District.HIGHWAY: return "Highway"
		_: return "Coastal"

func _draw() -> void:
	var w := size.x
	var h := size.y
	# Background frame
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.06, 0.09, 0.14, 0.85), true)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.75, 0.85, 0.95, 0.85), false, 2.0)

	if _map_tex:
		var inner := Rect2(4.0, 4.0, w - 8.0, h - 8.0)
		var uv := get_player_uv()
		var half_span_px := (VIEW_METERS * 0.5 / WORLD_SIZE) * float(TEX_SIZE)
		var center_px := uv * float(TEX_SIZE)
		var src_x := clampf(center_px.x - half_span_px, 0.0, float(TEX_SIZE) - half_span_px * 2.0)
		var src_y := clampf(center_px.y - half_span_px, 0.0, float(TEX_SIZE) - half_span_px * 2.0)
		var src_rect := Rect2(src_x, src_y, half_span_px * 2.0, half_span_px * 2.0)
		draw_texture_rect_region(_map_tex, inner, src_rect)

		# Fuel station pins
		for st_pos in _fuel_stations:
			var suv := Vector2((st_pos.x + HALF_WORLD) / WORLD_SIZE, (st_pos.z + HALF_WORLD) / WORLD_SIZE) * float(TEX_SIZE)
			var snx := (suv.x - src_x) / src_rect.size.x
			var sny := (suv.y - src_y) / src_rect.size.y
			if snx >= 0.0 and snx <= 1.0 and sny >= 0.0 and sny <= 1.0:
				var sp := Vector2(inner.position.x + snx * inner.size.x, inner.position.y + sny * inner.size.y)
				draw_circle(sp, 4.5, Color(0.15, 0.78, 1.0, 0.95))
				draw_circle(sp, 2.0, Color.WHITE)

		# Active mission waypoint pin (clamped to minimap border when far)
		if _has_mission:
			var muv := Vector2((_mission_target.x + HALF_WORLD) / WORLD_SIZE, (_mission_target.z + HALF_WORLD) / WORLD_SIZE) * float(TEX_SIZE)
			var mnx := clampf((muv.x - src_x) / src_rect.size.x, 0.03, 0.97)
			var mny := clampf((muv.y - src_y) / src_rect.size.y, 0.03, 0.97)
			var mp := Vector2(inner.position.x + mnx * inner.size.x, inner.position.y + mny * inner.size.y)
			draw_circle(mp, 5.5, Color(1.0, 0.78, 0.12, 0.95))
			draw_arc(mp, 7.5, 0.0, TAU, 16, Color(1.0, 0.95, 0.6, 0.9), 1.5)

		# Player marker position inside inner rect
		var norm_x := clampf((center_px.x - src_x) / src_rect.size.x, 0.0, 1.0)
		var norm_y := clampf((center_px.y - src_y) / src_rect.size.y, 0.0, 1.0)
		var marker := Vector2(inner.position.x + norm_x * inner.size.x, inner.position.y + norm_y * inner.size.y)

		# Facing vector in 2D map space (Godot forward = -Z -> map -Y; yaw rotates around +Y CCW)
		var fwd_2d := Vector2(-sin(_player_yaw), -cos(_player_yaw)).normalized()
		var right_2d := Vector2(-fwd_2d.y, fwd_2d.x)
		var pts := PackedVector2Array([
			marker + fwd_2d * 9.0,
			marker - fwd_2d * 5.0 + right_2d * 5.5,
			marker - fwd_2d * 5.0 - right_2d * 5.5
		])
		draw_colored_polygon(pts, Color(1.0, 0.25, 0.20, 1.0))
		draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[0]]), Color.WHITE, 1.2)

	if _font:
		draw_string(_font, Vector2(w * 0.5 - 5.0, 16.0), "N", HORIZONTAL_ALIGNMENT_CENTER, -1, 13, Color(1.0, 0.92, 0.45))
		draw_string(_font, Vector2(8.0, h - 7.0), _district_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.92, 0.96, 1.0))
