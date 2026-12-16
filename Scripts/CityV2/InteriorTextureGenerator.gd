class_name InteriorTextureGenerator
extends RefCounted

## Procedural PBR Interior Texture Generator for Task 16 Interactive Buildings & Interiors.
## Generates clean, authentic textures entirely in memory (zero external files, zero downloads).
## Contains floorings, wall menus, grocery shelves, boutique displays, doors, and furniture materials.

static var _cached_atlas_mat: StandardMaterial3D = null
static var _cached_door_glass_mat: StandardMaterial3D = null
static var _cached_interior_wood_mat: StandardMaterial3D = null
static var _cached_interior_metal_mat: StandardMaterial3D = null
static var _cached_wall_plaster_mat: StandardMaterial3D = null
static var _cached_sign_mats: Dictionary = {}
static var _cached_blade_mats: Dictionary = {}

# UV regions in 512x512 Interior Atlas
# -------------------------------------------------------------
# Top-Left (0..256 x 0..256): Cafe Parquet & Menu Board
const UV_CAFE_PARQUET := Rect2(0.0, 0.0, 0.25, 0.5)      # Oak Parquet wooden planks
const UV_CAFE_MENU := Rect2(0.25, 0.0, 0.25, 0.5)         # Cafe chalkboard menu with coffee art

# Top-Right (256..512 x 0..256): Restaurant Checker & Bar
const UV_REST_CHECKER := Rect2(0.5, 0.0, 0.25, 0.5)       # Terracotta/Ivory checkerboard tiles
const UV_REST_BAR := Rect2(0.75, 0.0, 0.25, 0.5)          # Wine racks, cocktail glasses & specials board

# Bottom-Left (0..256 x 256..512): Grocery Shelves & Cooler
const UV_GROCERY_SHELVES := Rect2(0.0, 0.5, 0.25, 0.5)    # Stocked canned goods, cereals, juice cartons
const UV_GROCERY_COOLER := Rect2(0.25, 0.5, 0.25, 0.5)    # Chilled drink bottles & beverage cans

# Bottom-Right (256..512 x 256..512): Boutique Apparel & Counter
const UV_BOUTIQUE_RACKS := Rect2(0.5, 0.5, 0.25, 0.5)     # Folded polo shirts, hanging suits, dresses
const UV_BOUTIQUE_MARBLE := Rect2(0.75, 0.5, 0.25, 0.5)   # Polished Calacatta marble counter & logo

static func get_interior_atlas_material() -> StandardMaterial3D:
	if _cached_atlas_mat:
		return _cached_atlas_mat

	var img := Image.create(512, 512, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.2, 0.2, 1.0))

	# 1. Cafe Parquet (0..128, 0..256)
	_draw_cafe_parquet(img, 0, 0, 128, 256)

	# 2. Cafe Menu Board (128..256, 0..256)
	_draw_cafe_menu(img, 128, 0, 128, 256)

	# 3. Restaurant Checker Tiles (256..384, 0..256)
	_draw_restaurant_checker(img, 256, 0, 128, 256)

	# 4. Restaurant Bar & Wine Rack (384..512, 0..256)
	_draw_restaurant_bar(img, 384, 0, 128, 256)

	# 5. Grocery Shelves (0..128, 256..512)
	_draw_grocery_shelves(img, 0, 256, 128, 256)

	# 6. Grocery Refrigerated Cooler (128..256, 256..512)
	_draw_grocery_cooler(img, 128, 256, 128, 256)

	# 7. Boutique Apparel Racks (256..384, 256..512)
	_draw_boutique_racks(img, 256, 256, 128, 256)

	# 8. Boutique Marble Counter & Logo (384..512, 256..512)
	_draw_boutique_marble(img, 384, 256, 128, 256)

	var tex := ImageTexture.create_from_image(img)

	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 0.55
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_cached_atlas_mat = mat
	return _cached_atlas_mat

static func get_door_glass_material() -> StandardMaterial3D:
	if _cached_door_glass_mat:
		return _cached_door_glass_mat

	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.85, 0.92, 0.98, 0.42)
	mat.roughness = 0.08
	mat.metallic = 0.15
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_cached_door_glass_mat = mat
	return _cached_door_glass_mat

static func get_interior_wood_material() -> StandardMaterial3D:
	if _cached_interior_wood_mat:
		return _cached_interior_wood_mat
	# Phase 4 WS-B: real CC0 wood (Poly Haven Wood Table Worn, 512px)
	# replacing the flat procedural sine-grain.
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load("res://Assets/Interiors/interior_wood_albedo.png")
	mat.normal_enabled = true
	mat.normal_texture = load("res://Assets/Interiors/interior_wood_normal.png")
	mat.normal_scale = 0.55
	mat.roughness = 0.52
	mat.uv1_scale = Vector3(1.6, 1.6, 1.0)
	mat.texture_repeat = 1 # TEXTURE_REPEAT_ENABLED
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_cached_interior_wood_mat = mat
	return _cached_interior_wood_mat

static func get_interior_metal_material() -> StandardMaterial3D:
	if _cached_interior_metal_mat:
		return _cached_interior_metal_mat

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.82, 0.84, 0.86, 1.0)
	mat.metallic = 0.85
	mat.roughness = 0.25
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	_cached_interior_metal_mat = mat
	return _cached_interior_metal_mat

static func get_wall_plaster_material() -> StandardMaterial3D:
	if _cached_wall_plaster_mat:
		return _cached_wall_plaster_mat
	# Phase 4 WS-B: real CC0 plaster (Poly Haven White Plaster 02,
	# 512px) replacing the flat colour wall.
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load("res://Assets/Interiors/interior_plaster_albedo.png")
	mat.albedo_color = Color(0.96, 0.93, 0.88, 1.0)
	mat.normal_enabled = true
	mat.normal_texture = load("res://Assets/Interiors/interior_plaster_normal.png")
	mat.normal_scale = 0.4
	mat.roughness = 0.88
	mat.uv1_scale = Vector3(2.2, 2.2, 1.0)
	mat.texture_repeat = 1 # TEXTURE_REPEAT_ENABLED
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_cached_wall_plaster_mat = mat
	return _cached_wall_plaster_mat

# ==============================================================================
# COMMERCIAL SIGNAGE MATERIALS (Task 16.1 Phase 2 & 3)
# ==============================================================================

static func get_commercial_sign_material(type: int) -> StandardMaterial3D:
	if _cached_sign_mats.has(type):
		return _cached_sign_mats[type]

	var w := 256
	var h := 96
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var em_img := Image.create(w, h, false, Image.FORMAT_RGBA8)

	var bg_col: Color
	var border_col: Color
	var icon_col: Color
	var text_col: Color

	match type:
		0: # Cafe
			bg_col = Color(0.18, 0.10, 0.05, 1.0)
			border_col = Color(0.96, 0.82, 0.38, 1.0)
			icon_col = Color(1.0, 0.90, 0.55, 1.0)
			text_col = Color(0.98, 0.95, 0.88, 1.0)
		1: # Restaurant
			bg_col = Color(0.06, 0.16, 0.28, 1.0)
			border_col = Color(0.35, 0.82, 0.96, 1.0)
			icon_col = Color(0.96, 0.78, 0.25, 1.0)
			text_col = Color(0.92, 0.96, 1.0, 1.0)
		2: # Grocery
			bg_col = Color(0.08, 0.26, 0.14, 1.0)
			border_col = Color(0.95, 0.98, 0.90, 1.0)
			icon_col = Color(0.88, 0.98, 0.45, 1.0)
			text_col = Color(0.98, 0.98, 0.95, 1.0)
		_: # Boutique
			bg_col = Color(0.08, 0.08, 0.09, 1.0)
			border_col = Color(0.92, 0.78, 0.42, 1.0)
			icon_col = Color(0.98, 0.88, 0.55, 1.0)
			text_col = Color(0.96, 0.94, 0.90, 1.0)

	img.fill(bg_col)
	em_img.fill(Color(0.0, 0.0, 0.0, 1.0))

	# Double decorative border
	_draw_border_rect(img, em_img, 4, 4, w - 8, h - 8, border_col, 3)
	_draw_border_rect(img, em_img, 10, 10, w - 20, h - 20, border_col * 0.75, 1)

	# Left Emblem Box
	_draw_sign_icon(img, em_img, 18, 18, 60, 60, type, icon_col)

	# Right Title Banner & Details
	for l in range(3):
		var ly := 24 + l * 18
		var lw := w - 105 - (l * 20)
		_fill_rect(img, 92, ly, lw, 8 if l == 0 else 5, text_col if l == 0 else border_col)
		_fill_rect(em_img, 92, ly, lw, 8 if l == 0 else 5, (text_col if l == 0 else border_col) * 0.7)

	var tex := ImageTexture.create_from_image(img)
	var em_tex := ImageTexture.create_from_image(em_img)

	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.emission_enabled = true
	mat.emission_texture = em_tex
	mat.emission_energy_multiplier = 1.45
	mat.roughness = 0.25
	mat.metallic = 0.20
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_cached_sign_mats[type] = mat
	return _cached_sign_mats[type]

static func get_blade_sign_material(type: int) -> StandardMaterial3D:
	if _cached_blade_mats.has(type):
		return _cached_blade_mats[type]

	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var em_img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)

	var bg_col: Color
	var border_col: Color
	var icon_col: Color

	match type:
		0: # Cafe
			bg_col = Color(0.18, 0.10, 0.05, 1.0)
			border_col = Color(0.96, 0.82, 0.38, 1.0)
			icon_col = Color(1.0, 0.90, 0.55, 1.0)
		1: # Restaurant
			bg_col = Color(0.06, 0.16, 0.28, 1.0)
			border_col = Color(0.35, 0.82, 0.96, 1.0)
			icon_col = Color(0.96, 0.78, 0.25, 1.0)
		2: # Grocery
			bg_col = Color(0.08, 0.26, 0.14, 1.0)
			border_col = Color(0.95, 0.98, 0.90, 1.0)
			icon_col = Color(0.88, 0.98, 0.45, 1.0)
		_: # Boutique
			bg_col = Color(0.08, 0.08, 0.09, 1.0)
			border_col = Color(0.92, 0.78, 0.42, 1.0)
			icon_col = Color(0.98, 0.88, 0.55, 1.0)

	img.fill(bg_col)
	em_img.fill(Color(0.0, 0.0, 0.0, 1.0))

	# Circular / Square outer glow border
	_draw_border_rect(img, em_img, 6, 6, sz - 12, sz - 12, border_col, 4)
	_draw_sign_icon(img, em_img, 24, 24, 80, 80, type, icon_col)

	var tex := ImageTexture.create_from_image(img)
	var em_tex := ImageTexture.create_from_image(em_img)

	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.emission_enabled = true
	mat.emission_texture = em_tex
	mat.emission_energy_multiplier = 1.6
	mat.roughness = 0.20
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_cached_blade_mats[type] = mat
	return _cached_blade_mats[type]

static func _draw_border_rect(img: Image, em_img: Image, x: int, y: int, rw: int, rh: int, col: Color, thick: int) -> void:
	for t in range(thick):
		for dx in range(rw):
			_set_pixel_pair(img, em_img, x + dx, y + t, col)
			_set_pixel_pair(img, em_img, x + dx, y + rh - 1 - t, col)
		for dy in range(rh):
			_set_pixel_pair(img, em_img, x + t, y + dy, col)
			_set_pixel_pair(img, em_img, x + rw - 1 - t, y + dy, col)

static func _draw_sign_icon(img: Image, em_img: Image, x: int, y: int, iw: int, ih: int, type: int, col: Color) -> void:
	match type:
		0: # Coffee Mug
			var cx := x + iw / 2
			var cy := y + ih / 2
			_fill_rect_pair(img, em_img, cx - 18, cy - 6, 36, 26, col)
			_fill_rect_pair(img, em_img, cx + 18, cy - 2, 8, 18, col) # handle
			_fill_rect_pair(img, em_img, cx - 22, cy + 20, 44, 5, col) # saucer
			# Steam lines
			_fill_rect_pair(img, em_img, cx - 10, cy - 18, 4, 9, col * 0.8)
			_fill_rect_pair(img, em_img, cx, cy - 22, 4, 13, col * 0.8)
			_fill_rect_pair(img, em_img, cx + 10, cy - 18, 4, 9, col * 0.8)
		1: # Fish
			var cx := x + iw / 2
			var cy := y + ih / 2
			_fill_rect_pair(img, em_img, cx - 22, cy - 10, 38, 20, col)
			_fill_rect_pair(img, em_img, cx + 16, cy - 14, 12, 28, col) # tail
			_fill_rect_pair(img, em_img, cx - 14, cy - 5, 5, 5, Color(0.1, 0.1, 0.1, 1.0)) # eye
			_fill_rect_pair(img, em_img, cx - 26, cy + 14, 52, 4, col * 0.7) # wave
		2: # Shopping Cart
			var cx := x + iw / 2
			var cy := y + ih / 2
			_fill_rect_pair(img, em_img, cx - 16, cy - 12, 32, 18, col)
			_fill_rect_pair(img, em_img, cx - 22, cy - 14, 6, 26, col) # handle
			_fill_rect_pair(img, em_img, cx - 10, cy + 10, 6, 6, col) # wheel 1
			_fill_rect_pair(img, em_img, cx + 10, cy + 10, 6, 6, col) # wheel 2
		_: # Boutique Clothes Hanger / Diamond
			var cx := x + iw / 2
			var cy := y + ih / 2
			_fill_rect_pair(img, em_img, cx - 20, cy + 2, 40, 5, col) # base bar
			_fill_rect_pair(img, em_img, cx - 14, cy - 8, 28, 5, col) # slant
			_fill_rect_pair(img, em_img, cx - 3, cy - 18, 6, 10, col) # hook

static func _set_pixel_pair(img: Image, em_img: Image, px: int, py: int, col: Color) -> void:
	if px >= 0 and px < img.get_width() and py >= 0 and py < img.get_height():
		img.set_pixel(px, py, col)
		em_img.set_pixel(px, py, col)

static func _fill_rect_pair(img: Image, em_img: Image, rx: int, ry: int, rw: int, rh: int, col: Color) -> void:
	for dy in range(rh):
		var py := ry + dy
		if py < 0 or py >= img.get_height():
			continue
		for dx in range(rw):
			var px := rx + dx
			if px < 0 or px >= img.get_width():
				continue
			img.set_pixel(px, py, col)
			em_img.set_pixel(px, py, col)

# ==============================================================================
# ATLAS DRAWING HELPERS
# ==============================================================================

# 1. Cafe Parquet: Interlocking warm wood planks with beveled seams
static func _draw_cafe_parquet(img: Image, ox: int, oy: int, w: int, h: int) -> void:
	var plank_h := 32
	var plank_w := 64
	var c_light := Color(0.56, 0.38, 0.23, 1.0)
	var c_dark := Color(0.42, 0.27, 0.16, 1.0)
	var c_seam := Color(0.18, 0.11, 0.06, 1.0)

	for y in range(h):
		var row := y / plank_h
		var row_y := y % plank_h
		for x in range(w):
			var offset_x := (x + (row * (plank_w / 2))) % plank_w
			if row_y == 0 or row_y == plank_h - 1 or offset_x == 0 or offset_x == plank_w - 1:
				img.set_pixel(ox + x, oy + y, c_seam)
			else:
				var grain := sin(float(x) * 0.4 + float(y) * 0.1) * 0.08
				var plank_seed := float((row * 7 + (x / plank_w) * 13) % 5) / 5.0
				var base_col := c_light.lerp(c_dark, plank_seed)
				img.set_pixel(ox + x, oy + y, base_col + Color(grain, grain, grain, 0.0))

# 2. Cafe Menu: Dark chalkboard with white/gold coffee typography & coffee mug icon
static func _draw_cafe_menu(img: Image, ox: int, oy: int, w: int, h: int) -> void:
	var bg := Color(0.12, 0.14, 0.13, 1.0)
	var gold := Color(0.92, 0.78, 0.42, 1.0)
	var chalk := Color(0.88, 0.88, 0.85, 1.0)
	var frame := Color(0.35, 0.22, 0.12, 1.0)

	for y in range(h):
		for x in range(w):
			if x < 4 or x >= w - 4 or y < 4 or y >= h - 4:
				img.set_pixel(ox + x, oy + y, frame)
			else:
				img.set_pixel(ox + x, oy + y, bg)

	# Menu header lines
	_fill_rect(img, ox + 18, oy + 24, w - 36, 12, gold)
	# Coffee Cup Icon
	_fill_rect(img, ox + w / 2 - 12, oy + 46, 24, 20, chalk)
	_fill_rect(img, ox + w / 2 - 8, oy + 49, 16, 14, bg)
	# Menu lines
	for l in range(6):
		var ly := oy + 85 + l * 24
		_fill_rect(img, ox + 14, ly, w - 48, 4, chalk)
		_fill_rect(img, ox + w - 28, ly, 14, 4, gold)

# 3. Restaurant Checker: Terracotta Red & Cream Marble checker tiles
static func _draw_restaurant_checker(img: Image, ox: int, oy: int, w: int, h: int) -> void:
	var tile_sz := 32
	var c_terra := Color(0.58, 0.26, 0.18, 1.0)
	var c_cream := Color(0.90, 0.87, 0.80, 1.0)
	var c_grout := Color(0.35, 0.32, 0.28, 1.0)

	for y in range(h):
		var ty := y / tile_sz
		var gy := y % tile_sz
		for x in range(w):
			var tx := x / tile_sz
			var gx := x % tile_sz
			if gx == 0 or gy == 0:
				img.set_pixel(ox + x, oy + y, c_grout)
			else:
				var is_cream := ((tx + ty) % 2) == 0
				var col := c_cream if is_cream else c_terra
				var noise := sin(float(x) * 0.2 + float(y) * 0.3) * 0.04
				img.set_pixel(ox + x, oy + y, col + Color(noise, noise, noise, 0.0))

# 4. Restaurant Bar & Wine: Wine bottles in diamond grid & chalkboard specials
static func _draw_restaurant_bar(img: Image, ox: int, oy: int, w: int, h: int) -> void:
	var wood_dark := Color(0.24, 0.14, 0.08, 1.0)
	var bottle_green := Color(0.12, 0.36, 0.20, 1.0)
	var bottle_amber := Color(0.62, 0.38, 0.12, 1.0)
	var label := Color(0.92, 0.88, 0.80, 1.0)

	for y in range(h):
		for x in range(w):
			img.set_pixel(ox + x, oy + y, wood_dark)

	# Shelves with wine bottles
	for row in range(4):
		var ry := oy + 20 + row * 58
		_fill_rect(img, ox + 6, ry + 42, w - 12, 6, Color(0.15, 0.08, 0.04, 1.0))
		for b in range(5):
			var bx := ox + 14 + b * 22
			var bcol := bottle_green if (b % 2 == 0) else bottle_amber
			_fill_rect(img, bx + 3, ry + 12, 8, 30, bcol)
			_fill_rect(img, bx + 5, ry + 2, 4, 10, bcol)
			_fill_rect(img, bx + 4, ry + 22, 6, 12, label)

# 5. Grocery Shelves: Aisles of cereal boxes, cans, cartons
static func _draw_grocery_shelves(img: Image, ox: int, oy: int, w: int, h: int) -> void:
	var shelf_grey := Color(0.68, 0.70, 0.72, 1.0)
	var c_red := Color(0.82, 0.18, 0.15, 1.0)
	var c_blue := Color(0.15, 0.42, 0.85, 1.0)
	var c_yellow := Color(0.92, 0.76, 0.12, 1.0)
	var c_green := Color(0.22, 0.65, 0.28, 1.0)

	_fill_rect(img, ox, oy, w, h, Color(0.85, 0.87, 0.88, 1.0))
	var colors: Array[Color] = [c_red, c_blue, c_yellow, c_green]

	for tier in range(4):
		var ty := oy + 12 + tier * 60
		_fill_rect(img, ox + 4, ty + 46, w - 8, 6, shelf_grey)
		# Goods on tier
		for i in range(7):
			var gx := ox + 8 + i * 16
			var gcol: Color = colors[(i + tier) % 4]
			if tier % 2 == 0:
				# Cereal boxes
				_fill_rect(img, gx + 1, ty + 10, 13, 36, gcol)
				_fill_rect(img, gx + 3, ty + 16, 9, 12, Color(0.95, 0.95, 0.95, 1.0))
			else:
				# Cans / Bottles
				_fill_rect(img, gx + 2, ty + 18, 11, 28, gcol)
				_fill_rect(img, gx + 4, ty + 24, 7, 10, Color(0.92, 0.90, 0.85, 1.0))

# 6. Grocery Refrigerated Cooler: Glowing blue interior with soda cans & milk jugs
static func _draw_grocery_cooler(img: Image, ox: int, oy: int, w: int, h: int) -> void:
	var frame_metal := Color(0.35, 0.38, 0.42, 1.0)
	var glow_blue := Color(0.65, 0.82, 0.96, 1.0)
	var can_red := Color(0.86, 0.15, 0.15, 1.0)
	var can_blue := Color(0.12, 0.38, 0.82, 1.0)
	var can_green := Color(0.18, 0.68, 0.25, 1.0)

	for y in range(h):
		for x in range(w):
			if x < 6 or x >= w - 6 or y < 6 or y >= h - 6:
				img.set_pixel(ox + x, oy + y, frame_metal)
			else:
				img.set_pixel(ox + x, oy + y, glow_blue)

	# Wire shelves inside cooler
	for s in range(3):
		var sy := oy + 40 + s * 70
		_fill_rect(img, ox + 8, sy + 38, w - 16, 3, Color(0.4, 0.45, 0.5, 1.0))
		for c in range(6):
			var cx := ox + 14 + c * 18
			var can_c: Color = [can_red, can_blue, can_green][(c + s) % 3]
			_fill_rect(img, cx + 2, sy + 12, 12, 26, can_c)
			_fill_rect(img, cx + 4, sy + 18, 8, 8, Color(0.95, 0.95, 0.95, 1.0))

# 7. Boutique Apparel Racks: Hanging shirts, dresses, suits & display shelves
static func _draw_boutique_racks(img: Image, ox: int, oy: int, w: int, h: int) -> void:
	var bg_luxe := Color(0.95, 0.94, 0.92, 1.0)
	var chrome := Color(0.82, 0.84, 0.86, 1.0)
	var fabric_navy := Color(0.14, 0.20, 0.34, 1.0)
	var fabric_burgundy := Color(0.48, 0.12, 0.18, 1.0)
	var fabric_cream := Color(0.88, 0.84, 0.78, 1.0)
	var fabric_black := Color(0.15, 0.15, 0.16, 1.0)

	_fill_rect(img, ox, oy, w, h, bg_luxe)
	var fcols: Array[Color] = [fabric_navy, fabric_burgundy, fabric_cream, fabric_black]

	# Two clothing racks
	for rack in range(2):
		var ry := oy + 20 + rack * 115
		_fill_rect(img, ox + 8, ry + 10, w - 16, 4, chrome)
		_fill_rect(img, ox + 10, ry + 14, 4, 85, chrome)
		_fill_rect(img, ox + w - 14, ry + 14, 4, 85, chrome)
		# Hanging garments
		for g in range(6):
			var gx := ox + 18 + g * 16
			var gcol: Color = fcols[(g + rack) % 4]
			# Hanger hook
			_fill_rect(img, gx + 4, ry + 14, 4, 6, chrome)
			# Shirt/Suit silhouette
			_fill_rect(img, gx + 1, ry + 20, 11, 48, gcol)
			_fill_rect(img, gx + 4, ry + 22, 5, 8, Color(0.95, 0.95, 0.95, 1.0))

# 8. Boutique Marble Counter & Logo
static func _draw_boutique_marble(img: Image, ox: int, oy: int, w: int, h: int) -> void:
	var base_marble := Color(0.93, 0.93, 0.94, 1.0)
	var vein := Color(0.72, 0.73, 0.75, 1.0)
	var gold_logo := Color(0.86, 0.72, 0.35, 1.0)

	for y in range(h):
		for x in range(w):
			var v := sin(float(x) * 0.08 + float(y) * 0.12 + sin(float(x + y) * 0.04) * 3.0)
			var col := base_marble.lerp(vein, clampf(absf(v) * 0.5, 0.0, 1.0))
			img.set_pixel(ox + x, oy + y, col)

	# High-fashion brand logo box in center
	_fill_rect(img, ox + w / 2 - 42, oy + h / 2 - 24, 84, 48, Color(0.12, 0.12, 0.14, 1.0))
	_fill_rect(img, ox + w / 2 - 38, oy + h / 2 - 20, 76, 40, Color(0.94, 0.94, 0.94, 1.0))
	_fill_rect(img, ox + w / 2 - 28, oy + h / 2 - 6, 56, 12, gold_logo)

static func _fill_rect(img: Image, x: int, y: int, rw: int, rh: int, col: Color) -> void:
	for dy in range(rh):
		var py := y + dy
		if py < 0 or py >= img.get_height():
			continue
		for dx in range(rw):
			var px := x + dx
			if px < 0 or px >= img.get_width():
				continue
			img.set_pixel(px, py, col)
