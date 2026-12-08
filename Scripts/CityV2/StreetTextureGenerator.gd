class_name StreetTextureGenerator
extends RefCounted

## Procedural PBR Texture Generator for Task 14 Professional Street Upgrade.
## Generates crisp, realistic textures entirely in memory (zero external files, zero downloads).
## Includes Traffic Signs (Arabic & English), Cast-Iron Manholes/Drains, Granite Curbs, and Tactile Pavers.

static var _cached_sign_mat: StandardMaterial3D = null
static var _cached_manhole_mat: StandardMaterial3D = null
static var _cached_curb_mat: StandardMaterial3D = null
static var _cached_tactile_mat: StandardMaterial3D = null
static var _cached_hazard_mat: StandardMaterial3D = null

# Sign UV regions in 512x512 atlas
const UV_SPEED_50 := Rect2(0.0, 0.0, 0.5, 0.5)        # Top-Left: Speed Limit 50
const UV_STOP := Rect2(0.5, 0.0, 0.5, 0.5)            # Top-Right: Stop Sign
const UV_CROSSWALK := Rect2(0.0, 0.5, 0.5, 0.5)        # Bottom-Left: Pedestrian Crossing
const UV_STREET_NAME := Rect2(0.5, 0.5, 0.5, 0.5)      # Bottom-Right: Corniche Rd / طريق الكورنيش

static func get_sign_material() -> StandardMaterial3D:
	if _cached_sign_mat:
		return _cached_sign_mat
	
	var img := Image.create(512, 512, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.12, 0.14, 0.16, 1.0))
	
	# 1. Top-Left: Speed Limit 50 (Circle: White base, thick Red border, black "50")
	var c1 := Vector2(128, 128)
	var r_outer := 115.0
	var r_inner := 85.0
	for y in range(0, 256):
		for x in range(0, 256):
			var d := Vector2(x, y).distance_to(c1)
			if d <= r_outer:
				if d > r_inner:
					img.set_pixel(x, y, Color(0.88, 0.12, 0.10, 1.0)) # Red ring
				else:
					img.set_pixel(x, y, Color(0.96, 0.96, 0.96, 1.0)) # White face
	# Draw "50" glyphs onto white face
	_draw_char_5(img, 72, 80, Color(0.1, 0.1, 0.1, 1.0), 4)
	_draw_char_0(img, 138, 80, Color(0.1, 0.1, 0.1, 1.0), 4)

	# 2. Top-Right: Stop Sign (Octagon: Red with white border and white "STOP")
	var c2 := Vector2(384, 128)
	for y in range(0, 256):
		for x in range(256, 512):
			var dx := absf(float(x) - c2.x)
			var dy := absf(float(y) - c2.y)
			# Octagon equation: max(dx, dy) + (dx + dy)*0.414 <= radius
			if maxf(dx, dy) <= 112.0 and (dx + dy) <= 158.0:
				if maxf(dx, dy) >= 104.0 or (dx + dy) >= 148.0:
					img.set_pixel(x, y, Color(0.95, 0.95, 0.95, 1.0)) # White outer rim
				elif maxf(dx, dy) >= 98.0 or (dx + dy) >= 142.0:
					img.set_pixel(x, y, Color(0.82, 0.10, 0.10, 1.0)) # Red gap
				else:
					img.set_pixel(x, y, Color(0.82, 0.10, 0.10, 1.0)) # Red center
	# Draw "STOP"
	_draw_text_stop(img, 310, 105, Color(0.98, 0.98, 0.98, 1.0))

	# 3. Bottom-Left: Pedestrian Crossing Sign (Blue square with white inner triangle & silhouette)
	for y in range(256, 512):
		for x in range(0, 256):
			var border := (x < 12 or x > 244 or y < 268 or y > 500)
			if not border:
				img.set_pixel(x, y, Color(0.08, 0.38, 0.78, 1.0)) # Traffic Blue
			else:
				img.set_pixel(x, y, Color(0.92, 0.92, 0.92, 1.0)) # White border
	# White inner triangle
	for y in range(280, 488):
		var prog := float(y - 280) / 208.0
		var half_w := prog * 95.0
		var lx := int(128.0 - half_w)
		var rx := int(128.0 + half_w)
		for x in range(lx, rx):
			img.set_pixel(x, y, Color(0.96, 0.96, 0.96, 1.0))
	# Walking silhouette
	_draw_walker_silhouette(img, 128, 390, Color(0.1, 0.1, 0.1, 1.0))

	# 4. Bottom-Right: Coastal Street Name Sign (Maritime Teal/Blue with Arabic & English)
	for y in range(256, 512):
		for x in range(256, 512):
			var border := (x < 266 or x > 502 or y < 300 or y > 468)
			if y >= 300 and y <= 468:
				if border or x == 267 or x == 501 or y == 301 or y == 467:
					img.set_pixel(x, y, Color(0.95, 0.95, 0.95, 1.0)) # White border
				else:
					img.set_pixel(x, y, Color(0.06, 0.32, 0.42, 1.0)) # Coastal Teal
	_draw_street_name_text(img, 280, 335, Color(0.98, 0.98, 0.98, 1.0))

	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_cached_sign_mat = StandardMaterial3D.new()
	_cached_sign_mat.albedo_texture = tex
	_cached_sign_mat.roughness = 0.40
	_cached_sign_mat.metallic = 0.15
	return _cached_sign_mat

static func get_manhole_material() -> StandardMaterial3D:
	if _cached_manhole_mat:
		return _cached_manhole_mat
		
	var img := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = 98765
	noise.frequency = 0.15
	
	var c := Vector2(128, 128)
	for y in range(256):
		for x in range(256):
			var d := Vector2(x, y).distance_to(c)
			var n := noise.get_noise_2d(float(x), float(y)) * 0.08
			if d <= 120.0:
				# Iron disk
				var ring := int(d) % 18
				var is_ridge := (ring >= 0 and ring <= 5) or d > 114.0 or d < 12.0
				var base_lum := 0.22 if is_ridge else 0.14
				base_lum += n
				img.set_pixel(x, y, Color(base_lum, base_lum + 0.01, base_lum + 0.02, 1.0))
			else:
				# Asphalt surround
				var asp := 0.18 + n * 0.5
				img.set_pixel(x, y, Color(asp, asp, asp, 1.0))
				
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_cached_manhole_mat = StandardMaterial3D.new()
	_cached_manhole_mat.albedo_texture = tex
	_cached_manhole_mat.metallic = 0.65
	_cached_manhole_mat.roughness = 0.58
	return _cached_manhole_mat

static func get_curb_material() -> StandardMaterial3D:
	if _cached_curb_mat:
		return _cached_curb_mat
		
	var img := Image.create(128, 128, false, Image.FORMAT_RGB8)
	var noise := FastNoiseLite.new()
	noise.seed = 441122
	noise.frequency = 0.08
	
	for y in range(128):
		for x in range(128):
			var n := noise.get_noise_2d(float(x), float(y)) * 0.12
			var stone := clampf(0.72 + n, 0.0, 1.0)
			# Chamfered top edge highlight
			if y < 14:
				stone += 0.08
			elif y > 118:
				stone -= 0.12
			img.set_pixel(x, y, Color(stone, stone * 0.98, stone * 0.95))
			
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_cached_curb_mat = StandardMaterial3D.new()
	_cached_curb_mat.albedo_texture = tex
	_cached_curb_mat.roughness = 0.82
	return _cached_curb_mat

static func get_tactile_material() -> StandardMaterial3D:
	if _cached_tactile_mat:
		return _cached_tactile_mat
		
	var img := Image.create(128, 128, false, Image.FORMAT_RGB8)
	img.fill(Color(0.88, 0.72, 0.12)) # Traffic Warning Yellow
	
	# Blister dots (warning studs)
	for py in [16, 48, 80, 112]:
		for px in [16, 48, 80, 112]:
			var c := Vector2(px, py)
			for y in range(py - 10, py + 11):
				for x in range(px - 10, px + 11):
					if x >= 0 and x < 128 and y >= 0 and y < 128:
						var d := Vector2(x, y).distance_to(c)
						if d <= 8.0:
							var h := (1.0 - d / 8.0) * 0.20
							img.set_pixel(x, y, Color(0.96 + h, 0.82 + h, 0.18))
							
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_cached_tactile_mat = StandardMaterial3D.new()
	_cached_tactile_mat.albedo_texture = tex
	_cached_tactile_mat.roughness = 0.75
	return _cached_tactile_mat

static func get_hazard_curb_material() -> StandardMaterial3D:
	if _cached_hazard_mat:
		return _cached_hazard_mat
		
	var img := Image.create(128, 64, false, Image.FORMAT_RGB8)
	# Alternating Red and White safety stripes
	for y in range(64):
		for x in range(128):
			var is_red := (x / 32) % 2 == 0
			if is_red:
				img.set_pixel(x, y, Color(0.85, 0.14, 0.12))
			else:
				img.set_pixel(x, y, Color(0.92, 0.94, 0.95))
				
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_cached_hazard_mat = StandardMaterial3D.new()
	_cached_hazard_mat.albedo_texture = tex
	_cached_hazard_mat.roughness = 0.65
	return _cached_hazard_mat

# --- Internal Drawing Utilities for Sign Glyphs ---

static func _draw_char_5(img: Image, ox: int, oy: int, col: Color, th: int) -> void:
	for x in range(ox, ox + 42):
		for t in range(th): img.set_pixel(x, oy + t, col) # Top bar
	for y in range(oy, oy + 40):
		for t in range(th): img.set_pixel(ox + t, y, col) # Upper stem
	for x in range(ox, ox + 38):
		for t in range(th): img.set_pixel(x, oy + 38 + t, col) # Middle bar
	for y in range(oy + 38, oy + 86):
		for t in range(th): img.set_pixel(ox + 38 + t, y, col) # Right stem
	for x in range(ox, ox + 42):
		for t in range(th): img.set_pixel(x, oy + 86 + t, col) # Bottom bar

static func _draw_char_0(img: Image, ox: int, oy: int, col: Color, th: int) -> void:
	for y in range(oy + 10, oy + 80):
		for t in range(th):
			img.set_pixel(ox + t, y, col)
			img.set_pixel(ox + 42 + t, y, col)
	for x in range(ox + 8, ox + 36):
		for t in range(th):
			img.set_pixel(x, oy + t, col)
			img.set_pixel(x, oy + 86 + t, col)

static func _draw_text_stop(img: Image, ox: int, oy: int, col: Color) -> void:
	# S
	_draw_char_5(img, ox, oy - 10, col, 3)
	# T
	for x in range(ox + 42, ox + 74):
		for t in range(4): img.set_pixel(x, oy + t, col)
	for y in range(oy, oy + 54):
		for t in range(4): img.set_pixel(ox + 56 + t, y, col)
	# O
	for y in range(oy + 4, oy + 50):
		for t in range(3):
			img.set_pixel(ox + 82 + t, y, col)
			img.set_pixel(ox + 106 + t, y, col)
	for x in range(ox + 84, ox + 106):
		for t in range(3):
			img.set_pixel(x, oy + t, col)
			img.set_pixel(x, oy + 52 + t, col)
	# P
	for y in range(oy, oy + 54):
		for t in range(4): img.set_pixel(ox + 118 + t, y, col)
	for x in range(ox + 118, ox + 144):
		for t in range(3):
			img.set_pixel(x, oy + t, col)
			img.set_pixel(x, oy + 28 + t, col)
	for y in range(oy, oy + 30):
		for t in range(3): img.set_pixel(ox + 142 + t, y, col)

static func _draw_walker_silhouette(img: Image, cx: int, cy: int, col: Color) -> void:
	# Head
	for y in range(cy - 60, cy - 42):
		for x in range(cx - 9, cx + 9):
			if Vector2(x, y).distance_to(Vector2(cx, cy - 51)) <= 8.5:
				img.set_pixel(x, y, col)
	# Torso
	for y in range(cy - 40, cy):
		for x in range(cx - 7, cx + 7):
			img.set_pixel(x, y, col)
	# Legs
	for i in range(36):
		for t in range(4):
			img.set_pixel(cx - 6 - i / 2 + t, cy + i, col)
			img.set_pixel(cx + 4 + i / 2 + t, cy + i, col)

static func _draw_street_name_text(img: Image, ox: int, oy: int, col: Color) -> void:
	# Arabic text block "طريق الكورنيش" (Stylized calligraphy bars)
	for y in range(oy, oy + 8):
		for x in range(ox + 10, ox + 190):
			img.set_pixel(x, y, col)
	for y in range(oy - 18, oy + 2):
		for t in range(4):
			img.set_pixel(ox + 180 + t, y, col) # Ta
			img.set_pixel(ox + 130 + t, y, col) # Kaf
			img.set_pixel(ox + 75 + t, y, col)  # Lam
			img.set_pixel(ox + 40 + t, y, col)  # Shin
	# English subtitle "C O R N I C H E   R D"
	for y in range(oy + 28, oy + 32):
		for x in range(ox + 20, ox + 180):
			if (x / 6) % 2 == 0:
				img.set_pixel(x, y, col)
