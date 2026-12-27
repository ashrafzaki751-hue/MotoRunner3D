class_name ArchitectureTextureGenerator
extends RefCounted

## Procedural PBR Architectural Texture Generator for Task 15 Professional Buildings & Architecture.
## Generates crisp, realistic textures entirely in memory (zero external files, zero downloads).
## Includes Storefront Atlas (Cafes, Restaurants, Supermarket, Boutiques),
## Striped Fabric Awnings, Rooftop Equipment (HVAC chillers, Helipads, Solar panels),
## Travertine Stone, Balcony Glass, and Wall AC Units.

static var _cached_storefront_mat: StandardMaterial3D = null
static var _cached_awning_mat: StandardMaterial3D = null
static var _cached_roof_equip_mat: StandardMaterial3D = null
static var _cached_travertine_mat: StandardMaterial3D = null
static var _cached_balcony_glass_mat: StandardMaterial3D = null
static var _cached_wall_ac_mat: StandardMaterial3D = null

# UV regions in 512x512 Storefront Atlas
const UV_STORE_CAFE := Rect2(0.0, 0.0, 0.5, 0.5)          # Top-Left: Coastal Cafe
const UV_STORE_SEAFOOD := Rect2(0.5, 0.0, 0.5, 0.5)      # Top-Right: Seafood Restaurant
const UV_STORE_MARKET := Rect2(0.0, 0.5, 0.5, 0.5)       # Bottom-Left: City Market & Grocery
const UV_STORE_BOUTIQUE := Rect2(0.5, 0.5, 0.5, 0.5)     # Bottom-Right: Boutique Fashion

# UV regions in 256x256 Awning Atlas
const UV_AWN_RED_WHITE := Rect2(0.0, 0.0, 0.5, 0.5)      # Top-Left: Red & White bistro stripes
const UV_AWN_BLUE_WHITE := Rect2(0.5, 0.0, 0.5, 0.5)     # Top-Right: Ocean Blue & White stripes
const UV_AWN_GREEN_CREAM := Rect2(0.0, 0.5, 0.5, 0.5)    # Bottom-Left: Forest Green & Cream stripes
const UV_AWN_NAVY_GOLD := Rect2(0.5, 0.5, 0.5, 0.5)      # Bottom-Right: Navy & Gold luxury stripes

# UV regions in 256x256 Rooftop Equipment Atlas
const UV_ROOF_CHILLER := Rect2(0.0, 0.0, 0.5, 0.5)       # Top-Left: HVAC Fan Grille
const UV_ROOF_HELIPAD := Rect2(0.5, 0.0, 0.5, 0.5)       # Top-Right: Helipad 'H' Marking
const UV_ROOF_LOUVER := Rect2(0.0, 0.5, 0.5, 0.5)        # Bottom-Left: Ventilation Louvers
const UV_ROOF_SOLAR := Rect2(0.5, 0.5, 0.5, 0.5)         # Bottom-Right: Photovoltaic Solar Panel

# ==============================================================================
# 1. COMMERCIAL STOREFRONT ATLAS MATERIAL (512x512)
# ==============================================================================
static func get_storefront_material() -> StandardMaterial3D:
	if _cached_storefront_mat:
		return _cached_storefront_mat

	var img := Image.create(512, 512, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.14, 0.15, 0.16, 1.0))

	# Quadrant 0: Coastal Cafe (Top-Left, 0..256 x 0..256)
	_draw_storefront_cafe(img, 0, 0)

	# Quadrant 1: Seafood Restaurant (Top-Right, 256..512 x 0..256)
	_draw_storefront_seafood(img, 256, 0)

	# Quadrant 2: City Supermarket (Bottom-Left, 0..256 x 256..512)
	_draw_storefront_market(img, 0, 256)

	# Quadrant 3: Boutique Fashion & Pharmacy (Bottom-Right, 256..512 x 256..512)
	_draw_storefront_boutique(img, 256, 256)

	# P4-A photographic finish: per-pixel grain, grime at the base and
	# a soft diagonal sheen on glass so flat vector panels read as
	# real shopfronts at street distance. Deterministic, in-house.
	for y in range(512):
		for x in range(512):
			var c := img.get_pixel(x, y)
			var n := (float((x * 73856093 ^ y * 19349663) % 23) / 23.0 - 0.5) * 0.055
			var base_grime := 1.0 - 0.16 * smoothstep(210.0, 256.0, float(y % 256))
			var sheen := 0.05 * smoothstep(0.75, 1.0, sin(float(x + y) * 0.012))
			img.set_pixel(x, y, Color(clampf((c.r + n + sheen) * base_grime, 0.0, 1.0),
				clampf((c.g + n + sheen) * base_grime, 0.0, 1.0),
				clampf((c.b + n + sheen) * base_grime, 0.0, 1.0), 1.0))
	var tex := ImageTexture.create_from_image(img)

	# Create subtle emission map for storefront interior lighting
	var em_img := Image.create(512, 512, false, Image.FORMAT_RGBA8)
	em_img.fill(Color.BLACK)
	_draw_emission_rect(em_img, Rect2i(24, 76, 136, 140), Color(0.92, 0.82, 0.55) * 0.45) # Cafe interior warm light
	_draw_emission_rect(em_img, Rect2i(280, 76, 140, 140), Color(0.95, 0.86, 0.68) * 0.45) # Seafood interior light
	_draw_emission_rect(em_img, Rect2i(24, 332, 144, 140), Color(0.95, 0.95, 0.92) * 0.55) # Supermarket bright light
	_draw_emission_rect(em_img, Rect2i(280, 332, 144, 140), Color(0.98, 0.85, 0.60) * 0.50) # Boutique spotlight
	var em_tex := ImageTexture.create_from_image(em_img)

	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 0.46 # PROF18 wsC matte atlas, no sky sheen
	mat.metallic = 0.02
	mat.metallic_specular = 0.22
	mat.emission_enabled = true
	mat.emission_texture = em_tex
	mat.emission_energy_multiplier = 0.18 # PROF20 wsC lit interiors (0.10 read dark boxes from far)

	_cached_storefront_mat = mat
	return _cached_storefront_mat

# ==============================================================================
# 2. STRIPED FABRIC AWNING MATERIAL (256x256)
# ==============================================================================
static func get_awning_material() -> StandardMaterial3D:
	if _cached_awning_mat:
		return _cached_awning_mat

	var img := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.95, 0.95, 0.95, 1.0))

	# Q0: Red & White stripes (16px wide)
	for y in range(0, 128):
		for x in range(0, 128):
			var is_color := ((x / 16) % 2 == 0)
			var c := Color(0.55, 0.16, 0.14) if is_color else Color(0.93, 0.89, 0.82) # PROF17 wsC crimson/cream
			# Fabric weave noise
			var noise := (float((x * 17 + y * 31) % 11) / 100.0) - 0.05
			img.set_pixel(x, y, Color(c.r + noise, c.g + noise, c.b + noise, 1.0))

	# Q1: Warm charcoal-brown & cream stripes (PROF16 wsC)
	for y in range(0, 128):
		for x in range(128, 256):
			var is_color := (((x - 128) / 16) % 2 == 0)
			var c := Color(0.30, 0.22, 0.16) if is_color else Color(0.93, 0.89, 0.82) # PROF17 wsC espresso/cream
			var noise := (float((x * 17 + y * 31) % 11) / 100.0) - 0.05
			img.set_pixel(x, y, Color(c.r + noise, c.g + noise, c.b + noise, 1.0))

	# Q2: Forest Green & Cream stripes
	for y in range(128, 256):
		for x in range(0, 128):
			var is_color := ((x / 16) % 2 == 0)
			var c := Color(0.32, 0.38, 0.20) if is_color else Color(0.92, 0.89, 0.80) # PROF17 wsC olive/cream
			var noise := (float((x * 17 + y * 31) % 11) / 100.0) - 0.05
			img.set_pixel(x, y, Color(c.r + noise, c.g + noise, c.b + noise, 1.0))

	# Q3: Burgundy & gold stripes (PROF16 wsC)
	for y in range(128, 256):
		for x in range(128, 256):
			var is_color := (((x - 128) / 16) % 2 == 0)
			var c := Color(0.34, 0.12, 0.16) if is_color else Color(0.74, 0.58, 0.34) # PROF17 wsC burgundy/gold
			var noise := (float((x * 17 + y * 31) % 11) / 100.0) - 0.05
			img.set_pixel(x, y, Color(c.r + noise, c.g + noise, c.b + noise, 1.0))

	var tex := ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 0.88 # Natural matte cloth
	mat.metallic = 0.02
	_cached_awning_mat = mat
	return _cached_awning_mat

# ==============================================================================
# 3. ROOFTOP EQUIPMENT MATERIAL (256x256)
# ==============================================================================
static func get_roof_equipment_material() -> StandardMaterial3D:
	if _cached_roof_equip_mat:
		return _cached_roof_equip_mat

	var img := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.24, 0.25, 0.26, 1.0))

	# Q0: Chiller Fan Grille (Top-Left, 0..128 x 0..128)
	var c_fan := Vector2(64, 64)
	for y in range(0, 128):
		for x in range(0, 128):
			var d := Vector2(x, y).distance_to(c_fan)
			if d <= 56.0:
				var ang := Vector2(x - 64, y - 64).angle()
				var blade := sin(ang * 6.0) > 0.0
				var ring := int(d) % 8 < 2
				if ring:
					img.set_pixel(x, y, Color(0.65, 0.67, 0.70, 1.0)) # Metal wire ring
				elif blade:
					img.set_pixel(x, y, Color(0.15, 0.16, 0.18, 1.0)) # Fan blade
				else:
					img.set_pixel(x, y, Color(0.08, 0.09, 0.10, 1.0)) # Dark cavity
			else:
				img.set_pixel(x, y, Color(0.32, 0.34, 0.36, 1.0)) # Outer casing

	# Q1: Helipad 'H' Marking (Top-Right, 128..256 x 0..128)
	var c_heli := Vector2(192, 64)
	for y in range(0, 128):
		for x in range(128, 256):
			var d := Vector2(x, y).distance_to(c_heli)
			# Outer yellow circle & white inner circle
			if d >= 50.0 and d <= 55.0:
				img.set_pixel(x, y, Color(0.92, 0.78, 0.12, 1.0)) # Yellow perimeter
			elif d >= 42.0 and d <= 46.0:
				img.set_pixel(x, y, Color(0.95, 0.95, 0.95, 1.0)) # White inner ring
			else:
				img.set_pixel(x, y, Color(0.20, 0.21, 0.22, 1.0)) # Dark non-slip deck
	# Draw bold white 'H' in helipad center
	_draw_rect(img, Rect2i(172, 38, 10, 52), Color(0.98, 0.98, 0.98, 1.0)) # Left leg
	_draw_rect(img, Rect2i(202, 38, 10, 52), Color(0.98, 0.98, 0.98, 1.0)) # Right leg
	_draw_rect(img, Rect2i(172, 59, 40, 10), Color(0.98, 0.98, 0.98, 1.0)) # Crossbar

	# Q2: Ventilation Louvers & Service Hatch (Bottom-Left, 0..128 x 128..256)
	for y in range(128, 256):
		for x in range(0, 128):
			var louver := ((y - 128) % 6) < 3
			var c := Color(0.20, 0.22, 0.24) if louver else Color(0.42, 0.44, 0.46)
			img.set_pixel(x, y, c)

	# Q3: Photovoltaic Solar Panel Grid (Bottom-Right, 128..256 x 128..256)
	for y in range(128, 256):
		for x in range(128, 256):
			var grid_x := ((x - 128) % 32) == 0
			var grid_y := ((y - 128) % 32) == 0
			var busbar := ((x - 128) % 16) == 8
			if grid_x or grid_y:
				img.set_pixel(x, y, Color(0.75, 0.76, 0.78, 1.0)) # Silver frame / grid
			elif busbar:
				img.set_pixel(x, y, Color(0.85, 0.85, 0.88, 1.0)) # Silver wire
			else:
				img.set_pixel(x, y, Color(0.10, 0.15, 0.24, 1.0)) # PROF18 wsC calmer solar cell

	var tex := ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 0.55
	mat.metallic = 0.45
	_cached_roof_equip_mat = mat
	return _cached_roof_equip_mat

# ==============================================================================
# 4. POLISHED TRAVERTINE / LIMESTONE STONE MATERIAL
# ==============================================================================
static func get_travertine_stone_material() -> StandardMaterial3D:
	if _cached_travertine_mat:
		return _cached_travertine_mat

	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	var base_col := Color(0.88, 0.85, 0.80, 1.0) # Warm coastal travertine
	for y in range(128):
		for x in range(128):
			var vein := sin(float(x) * 0.12 + float(y) * 0.08) * 0.04
			var speckle := (float((x * 19 + y * 23) % 17) / 200.0) - 0.04
			var col := Color(base_col.r + vein + speckle, base_col.g + vein + speckle, base_col.b + vein + speckle, 1.0)
			img.set_pixel(x, y, col)

	var tex := ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 0.42
	mat.metallic = 0.05
	_cached_travertine_mat = mat
	return _cached_travertine_mat

# ==============================================================================
# 5. BALCONY TINTED GLASS MATERIAL
# ==============================================================================
static func get_balcony_glass_material() -> StandardMaterial3D:
	if _cached_balcony_glass_mat:
		return _cached_balcony_glass_mat

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.32, 0.30, 0.27, 0.62) # PROF17 wsC warm smoked glass (blue-grey removed)
	mat.roughness = 0.34 # PROF18 wsC
	mat.metallic = 0.04
	mat.metallic_specular = 0.15
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_cached_balcony_glass_mat = mat
	return _cached_balcony_glass_mat

# ==============================================================================
# 6. WALL-MOUNTED AC COMPRESSOR UNIT MATERIAL (128x128)
# ==============================================================================
static func get_wall_ac_material() -> StandardMaterial3D:
	if _cached_wall_ac_mat:
		return _cached_wall_ac_mat

	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.84, 0.82, 0.78, 1.0)) # PROF18 wsC warm enamel casing, no blue-grey

	# Circular fan grille on right side
	var c_fan := Vector2(84, 64)
	for y in range(128):
		for x in range(128):
			var d := Vector2(x, y).distance_to(c_fan)
			if d <= 42.0:
				var ring := int(d) % 6 < 2
				var blade := sin(Vector2(x - 84, y - 64).angle() * 5.0) > 0.0
				if ring:
					img.set_pixel(x, y, Color(0.4, 0.42, 0.45, 1.0))
				elif blade:
					img.set_pixel(x, y, Color(0.2, 0.22, 0.24, 1.0))
				else:
					img.set_pixel(x, y, Color(0.12, 0.13, 0.14, 1.0))

	# Left side: Air intake louvers
	for y in range(24, 104):
		for x in range(14, 38):
			if y % 4 < 2:
				img.set_pixel(x, y, Color(0.35, 0.36, 0.38, 1.0))

	# Top brand logo badge
	_draw_rect(img, Rect2i(14, 12, 28, 6), Color(0.45, 0.36, 0.24, 1.0)) # PROF16 wsC bronze badge

	var tex := ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 0.58 # PROF18 wsC
	mat.metallic = 0.20
	_cached_wall_ac_mat = mat
	return _cached_wall_ac_mat

# ==============================================================================
# INTERNAL DRAWING HELPERS FOR STOREFRONTS
# ==============================================================================


# Program 7 item 5: tiny 5x7 bitmap font for English/global shop signs
# (Image has no text drawing; rows are 5-bit masks, MSB = left pixel).
const _FONT: Dictionary = {
	"A": [14, 17, 17, 31, 17, 17, 17], "B": [30, 17, 17, 30, 17, 17, 30],
	"C": [14, 17, 16, 16, 16, 17, 14], "D": [30, 17, 17, 17, 17, 17, 30],
	"E": [31, 16, 16, 30, 16, 16, 31], "F": [31, 16, 16, 30, 16, 16, 16],
	"G": [14, 17, 16, 23, 17, 17, 15], "H": [17, 17, 17, 31, 17, 17, 17],
	"I": [14, 4, 4, 4, 4, 4, 14], "J": [7, 2, 2, 2, 2, 18, 12], "K": [17, 18, 20, 24, 20, 18, 17],
	"L": [16, 16, 16, 16, 16, 16, 31], "M": [17, 27, 21, 21, 17, 17, 17],
	"N": [17, 25, 21, 19, 17, 17, 17], "O": [14, 17, 17, 17, 17, 17, 14],
	"P": [30, 17, 17, 30, 16, 16, 16], "Q": [14, 17, 17, 17, 21, 18, 13], "R": [30, 17, 17, 30, 20, 18, 17],
	"S": [15, 16, 16, 14, 1, 1, 30], "T": [31, 4, 4, 4, 4, 4, 4],
	"U": [17, 17, 17, 17, 17, 17, 14], "V": [17, 17, 17, 17, 17, 10, 4],
	"W": [17, 17, 17, 21, 21, 21, 10], "X": [17, 10, 4, 4, 4, 10, 17],
	"Y": [17, 17, 10, 4, 4, 4, 4], "Z": [31, 1, 2, 4, 8, 16, 31], " ": [0, 0, 0, 0, 0, 0, 0],
	"&": [12, 18, 20, 8, 21, 18, 13],
}

static func _draw_sign_text(img: Image, cx: int, cy: int, text: String, col: Color, px: int = 3) -> void:
	# FIX WS-C: auto-fit — "SEAFOOD & GRILL" overflowed its quadrant
	# and Q was missing from the font ("BOUTI UE").
	while px > 1 and text.length() * 6 * px - px > 216:
		px -= 1
	var w := text.length() * 6 * px - px
	var x0 := cx - w / 2
	var y0 := cy - 7 * px / 2
	for ci in range(text.length()):
		var glyph: Array = _FONT.get(text[ci], _FONT[" "])
		for row in range(7):
			var bits: int = glyph[row]
			for col_i in range(5):
				if bits & (16 >> col_i):
					_draw_rect(img, Rect2i(x0 + ci * 6 * px + col_i * px, y0 + row * px, px, px), col)

static func _draw_storefront_cafe(img: Image, ox: int, oy: int) -> void:
	# Rich dark espresso wood facade
	_draw_rect(img, Rect2i(ox, oy, 256, 256), Color(0.22, 0.14, 0.08, 1.0))
	# Base kickplate stone
	_draw_rect(img, Rect2i(ox, oy + 236, 256, 20), Color(0.16, 0.17, 0.18, 1.0))
	# Top signage fascia board: "COASTAL CAFE |  "
	_draw_rect(img, Rect2i(ox + 12, oy + 12, 232, 42), Color(0.12, 0.08, 0.04, 1.0))
	_draw_rect(img, Rect2i(ox + 16, oy + 16, 224, 34), Color(0.72, 0.52, 0.24, 1.0)) # Warm gold sign border
	_draw_rect(img, Rect2i(ox + 18, oy + 18, 220, 30), Color(0.18, 0.10, 0.05, 1.0)) # Sign background
	# Coffee cup icon on sign
	_draw_sign_text(img, ox + 128, oy + 33, "COASTAL CAFE", Color(0.95, 0.85, 0.58, 1.0), 3) # P7-5
	# Main panoramic storefront window (left side, 136 wide)
	_draw_rect(img, Rect2i(ox + 18, oy + 68, 140, 156), Color(0.10, 0.08, 0.06, 1.0)) # Frame
	_draw_rect(img, Rect2i(ox + 22, oy + 72, 132, 148), Color(0.46, 0.37, 0.26, 1.0)) # PROF20 wsC warm lit interior
	for sl20 in [oy + 104, oy + 140, oy + 176]: # PROF20 wsC lit shelf strips + goods silhouettes
		_draw_rect(img, Rect2i(ox + 26, sl20, 124, 5), Color(0.95, 0.84, 0.58, 1.0))
		for bx20 in range(ox + 30, ox + 140, 18): # PROF21 wsC varied products + labels
			var gc21: Color = [Color(0.62, 0.30, 0.20), Color(0.78, 0.58, 0.28), Color(0.38, 0.52, 0.34), Color(0.85, 0.76, 0.58), Color(0.50, 0.36, 0.44)][(bx20 / 18 + sl20 / 36) % 5]
			_draw_rect(img, Rect2i(bx20, sl20 - 18, 13, 18), gc21)
			_draw_rect(img, Rect2i(bx20 + 10, sl20 - 18, 3, 18), gc21.darkened(0.35)) # PROF22 wsC side shade = volume
			_draw_rect(img, Rect2i(bx20 + 1, sl20 - 18, 2, 18), gc21.lightened(0.30)) # PROF22 wsC edge highlight
			_draw_rect(img, Rect2i(bx20 + 2, sl20 - 13, 9, 6), Color(0.94, 0.90, 0.80, 1.0))
			_draw_rect(img, Rect2i(bx20 + 4, sl20 - 21, 5, 3), Color(0.85, 0.80, 0.68, 1.0))
	# Window wooden muntin divider bars
	_draw_rect(img, Rect2i(ox + 86, oy + 72, 4, 148), Color(0.22, 0.14, 0.08, 1.0))
	_draw_rect(img, Rect2i(ox + 22, oy + 130, 132, 4), Color(0.22, 0.14, 0.08, 1.0))
	# Menu chalkboard beside window
	_draw_rect(img, Rect2i(ox + 164, oy + 76, 22, 46), Color(0.15, 0.16, 0.15, 1.0))
	# Entrance door on right (ox + 192, oy + 68, width 48, height 160)
	_draw_rect(img, Rect2i(ox + 190, oy + 68, 52, 164), Color(0.18, 0.10, 0.05, 1.0)) # Frame
	_draw_rect(img, Rect2i(ox + 194, oy + 72, 44, 156), Color(0.30, 0.26, 0.22, 1.0)) # Door glass
	_draw_rect(img, Rect2i(ox + 230, oy + 135, 4, 28), Color(0.85, 0.75, 0.35, 1.0)) # Brass handle
	# PROF17 wsC cafe interior: counter, tables, pendant lamps
	_draw_rect(img, Rect2i(ox + 26, oy + 168, 124, 14), Color(0.16, 0.10, 0.06, 1.0))
	for tx17 in [ox + 40, ox + 84, ox + 124]:
		_draw_rect(img, Rect2i(tx17, oy + 196, 26, 5), Color(0.72, 0.66, 0.56, 1.0))
		_draw_rect(img, Rect2i(tx17 + 11, oy + 201, 4, 18), Color(0.14, 0.12, 0.10, 1.0))
		_draw_rect(img, Rect2i(tx17 + 8, oy + 92, 10, 8), Color(0.95, 0.82, 0.52, 1.0))

static func _draw_storefront_seafood(img: Image, ox: int, oy: int) -> void:
	# Deep slate-teal & brass facade (PROF15 wsC: was marine navy blue)
	_draw_rect(img, Rect2i(ox, oy, 256, 256), Color(0.20, 0.17, 0.14, 1.0)) # PROF16 wsC warm charcoal (slate-teal removed)
	_draw_rect(img, Rect2i(ox, oy + 236, 256, 20), Color(0.22, 0.20, 0.18, 1.0))
	# Top fascia sign: "SEAFOOD & GRILL |  "
	_draw_rect(img, Rect2i(ox + 12, oy + 12, 232, 44), Color(0.10, 0.09, 0.08, 1.0))
	_draw_rect(img, Rect2i(ox + 16, oy + 16, 224, 36), Color(0.82, 0.68, 0.26, 1.0)) # Brass border
	_draw_rect(img, Rect2i(ox + 18, oy + 18, 220, 32), Color(0.16, 0.13, 0.10, 1.0)) # PROF16 wsC
	# Fish emblem in sign center
	_draw_sign_text(img, ox + 128, oy + 34, "SEAFOOD & GRILL", Color(0.95, 0.82, 0.40, 1.0), 3) # P7-5
	# Dual display windows
	_draw_rect(img, Rect2i(ox + 18, oy + 70, 96, 154), Color(0.10, 0.09, 0.08, 1.0))
	_draw_rect(img, Rect2i(ox + 22, oy + 74, 88, 146), Color(0.50, 0.42, 0.32, 1.0)) # PROF20 wsC lit interior
	_draw_rect(img, Rect2i(ox + 18, oy + 132, 96, 4), Color(0.82, 0.68, 0.26, 1.0)) # Brass horizontal mullion
	# Center double entrance doors
	_draw_rect(img, Rect2i(ox + 126, oy + 70, 112, 162), Color(0.10, 0.09, 0.08, 1.0))
	_draw_rect(img, Rect2i(ox + 130, oy + 74, 50, 154), Color(0.36, 0.32, 0.26, 1.0)) # PROF16 wsC
	_draw_rect(img, Rect2i(ox + 184, oy + 74, 50, 154), Color(0.36, 0.32, 0.26, 1.0)) # PROF16 wsC
	# PROF17 wsC seafood interior: display counter + shelf rows
	_draw_rect(img, Rect2i(ox + 26, oy + 176, 80, 30), Color(0.20, 0.16, 0.12, 1.0))
	_draw_rect(img, Rect2i(ox + 26, oy + 168, 80, 8), Color(0.78, 0.72, 0.62, 1.0))
	for sy17 in [oy + 104, oy + 128, oy + 152]:
		_draw_rect(img, Rect2i(ox + 134, sy17, 96, 5), Color(0.18, 0.14, 0.10, 1.0))
		for bx17 in range(ox + 138, ox + 224, 14): # PROF21 wsC varied jars + labels
			var gc21b: Color = [Color(0.80, 0.62, 0.38), Color(0.55, 0.68, 0.60), Color(0.85, 0.76, 0.58), Color(0.68, 0.42, 0.30)][(bx17 / 14 + sy17 / 24) % 4]
			_draw_rect(img, Rect2i(bx17, sy17 - 16, 10, 16), gc21b)
			_draw_rect(img, Rect2i(bx17 + 1, sy17 - 11, 8, 5), Color(0.94, 0.90, 0.80, 1.0))
			_draw_rect(img, Rect2i(bx17, sy17 - 18, 10, 2), Color(0.72, 0.66, 0.54, 1.0))
	# Vertical brass handles
	_draw_rect(img, Rect2i(ox + 176, oy + 132, 3, 30), Color(0.85, 0.75, 0.30, 1.0))
	_draw_rect(img, Rect2i(ox + 186, oy + 132, 3, 30), Color(0.85, 0.75, 0.30, 1.0))

static func _draw_storefront_market(img: Image, ox: int, oy: int) -> void:
	# Clean emerald green & modern white facade
	_draw_rect(img, Rect2i(ox, oy, 256, 256), Color(0.13, 0.30, 0.20, 1.0)) # P4-A muted market green
	_draw_rect(img, Rect2i(ox, oy + 236, 256, 20), Color(0.24, 0.25, 0.26, 1.0))
	# Top fascia sign: "CITY SUPERMARKET |  "
	_draw_rect(img, Rect2i(ox + 10, oy + 12, 236, 44), Color(0.92, 0.94, 0.92, 1.0))
	_draw_rect(img, Rect2i(ox + 14, oy + 16, 228, 36), Color(0.16, 0.42, 0.26, 1.0)) # P4-A
	# White typography bar in center
	_draw_sign_text(img, ox + 128, oy + 34, "FRESH MARKET", Color(0.98, 0.98, 0.98, 1.0), 3) # P7-5
	# Wide panoramic display window with produce silhouettes
	_draw_rect(img, Rect2i(ox + 18, oy + 68, 130, 156), Color(0.12, 0.14, 0.15, 1.0))
	_draw_rect(img, Rect2i(ox + 22, oy + 72, 122, 148), Color(0.58, 0.52, 0.42, 1.0)) # PROF20 wsC bright market interior
	# Produce display baskets on shelf
	_draw_rect(img, Rect2i(ox + 28, oy + 170, 110, 36), Color(0.55, 0.35, 0.18, 1.0))
	# Sliding glass automatic doors
	_draw_rect(img, Rect2i(ox + 158, oy + 68, 86, 164), Color(0.12, 0.14, 0.15, 1.0))
	_draw_rect(img, Rect2i(ox + 162, oy + 72, 36, 156), Color(0.38, 0.36, 0.32, 1.0)) # PROF16 wsC
	_draw_rect(img, Rect2i(ox + 204, oy + 72, 36, 156), Color(0.38, 0.36, 0.32, 1.0)) # PROF16 wsC
	# Overhead motion sensor box
	_draw_rect(img, Rect2i(ox + 188, oy + 64, 26, 6), Color(0.1, 0.1, 0.1, 1.0))
	# PROF17 wsC market interior: shelf rows with produce blocks
	for sy17 in [oy + 108, oy + 134, oy + 160]:
		_draw_rect(img, Rect2i(ox + 26, sy17, 114, 5), Color(0.16, 0.18, 0.14, 1.0))
		for bx17 in range(ox + 30, ox + 132, 16): # PROF21 wsC produce colours + labels
			var gc21c: Color = [Color(0.72, 0.30, 0.20), Color(0.85, 0.62, 0.24), Color(0.40, 0.62, 0.32), Color(0.88, 0.80, 0.62), Color(0.60, 0.44, 0.28)][(bx17 / 16 + sy17 / 26) % 5]
			_draw_rect(img, Rect2i(bx17, sy17 - 18, 14, 18), gc21c)
			_draw_rect(img, Rect2i(bx17 + 11, sy17 - 18, 3, 18), gc21c.darkened(0.35)) # PROF22 wsC side shade
			_draw_rect(img, Rect2i(bx17 + 1, sy17 - 18, 2, 18), gc21c.lightened(0.30)) # PROF22 wsC highlight
			_draw_rect(img, Rect2i(bx17 + 2, sy17 - 12, 10, 5), Color(0.94, 0.90, 0.80, 1.0))

static func _draw_storefront_boutique(img: Image, ox: int, oy: int) -> void:
	# Luxury black marble & champagne gold trim
	_draw_rect(img, Rect2i(ox, oy, 256, 256), Color(0.12, 0.12, 0.14, 1.0))
	_draw_rect(img, Rect2i(ox, oy + 236, 256, 20), Color(0.08, 0.08, 0.09, 1.0))
	# Top sign: "BOUTIQUE FASHION & PHARMACY |  "
	_draw_rect(img, Rect2i(ox + 12, oy + 12, 232, 44), Color(0.06, 0.06, 0.08, 1.0))
	_draw_rect(img, Rect2i(ox + 16, oy + 16, 224, 36), Color(0.85, 0.72, 0.42, 1.0)) # Gold trim
	_draw_rect(img, Rect2i(ox + 18, oy + 18, 220, 32), Color(0.10, 0.10, 0.12, 1.0))
	# Green cross logo for pharmacy + fashion emblem
	_draw_rect(img, Rect2i(ox + 40, oy + 28, 16, 12), Color(0.18, 0.75, 0.35, 1.0))
	_draw_rect(img, Rect2i(ox + 42, oy + 26, 12, 16), Color(0.18, 0.75, 0.35, 1.0))
	_draw_sign_text(img, ox + 140, oy + 34, "BOUTIQUE", Color(0.92, 0.82, 0.55, 1.0), 3) # P7-5
	# Floor-to-ceiling glass display window with mannequin spotlight
	_draw_rect(img, Rect2i(ox + 18, oy + 68, 140, 158), Color(0.08, 0.08, 0.10, 1.0))
	_draw_rect(img, Rect2i(ox + 22, oy + 72, 132, 150), Color(0.44, 0.36, 0.29, 1.0)) # PROF20 wsC lit display
	for sl20 in [oy + 100, oy + 150]: # PROF20 wsC spotlight strips
		_draw_rect(img, Rect2i(ox + 26, sl20, 124, 5), Color(0.95, 0.86, 0.62, 1.0))
	# Mannequin silhouette
	_draw_rect(img, Rect2i(ox + 76, oy + 108, 24, 52), Color(0.08, 0.08, 0.08, 1.0))
	# Glass entrance door with gold frame
	_draw_rect(img, Rect2i(ox + 172, oy + 68, 70, 164), Color(0.85, 0.72, 0.42, 1.0)) # Gold door frame
	_draw_rect(img, Rect2i(ox + 176, oy + 72, 62, 156), Color(0.26, 0.24, 0.28, 1.0))
	_draw_rect(img, Rect2i(ox + 182, oy + 130, 4, 32), Color(0.92, 0.82, 0.48, 1.0)) # Gold handle
	# PROF17 wsC boutique interior: second mannequin + garment rail
	_draw_rect(img, Rect2i(ox + 118, oy + 116, 20, 46), Color(0.42, 0.20, 0.22, 1.0))
	_draw_rect(img, Rect2i(ox + 30, oy + 98, 40, 4), Color(0.70, 0.62, 0.48, 1.0))
	for gx17 in range(ox + 32, ox + 66, 9): # PROF21 wsC varied garments
		var gc21d: Color = [Color(0.55, 0.28, 0.30), Color(0.78, 0.68, 0.52), Color(0.36, 0.44, 0.40), Color(0.85, 0.80, 0.70)][(gx17 / 9) % 4]
		_draw_rect(img, Rect2i(gx17, oy + 102, 7, 44), gc21d)
		_draw_rect(img, Rect2i(gx17 + 2, oy + 98, 3, 4), Color(0.72, 0.66, 0.54, 1.0))

static func _draw_rect(img: Image, rect: Rect2i, col: Color) -> void:
	var x0 := clampi(rect.position.x, 0, img.get_width() - 1)
	var y0 := clampi(rect.position.y, 0, img.get_height() - 1)
	var x1 := clampi(rect.position.x + rect.size.x, 0, img.get_width())
	var y1 := clampi(rect.position.y + rect.size.y, 0, img.get_height())
	for y in range(y0, y1):
		for x in range(x0, x1):
			img.set_pixel(x, y, col)

static func _draw_emission_rect(img: Image, rect: Rect2i, col: Color) -> void:
	_draw_rect(img, rect, col)
