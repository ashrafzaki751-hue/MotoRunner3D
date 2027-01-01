class_name TrafficDriver
extends RefCounted

## Polish item 7 — visible NPC drivers for traffic vehicles.
##
## Why procedural instead of the ped GLBs: a skinned CHR-M02/CHR-C04
## instance duplicates 1.5-2.1 MB of surface buffers per instance
## (VRAM round 3 probe) plus ~15 surfaces of draw calls and a skeleton
## to pose seated; x8-12 traffic slots that is 12-25 MB and 120+
## draw calls for figures seen through tinted glass. This builder
## instead bakes a stylised seated person into ONE vertex-coloured
## ArrayMesh surface (no textures, ~1-2k tris, a few KB), shared from
## a small variant cache across every car: 1 draw call per driver,
## zero per-instance buffer duplication, no skinning.
##
## Variety comes from baked vertex colours (shirt / skin / pants /
## hair), head yaw, cap vs hair vs sunglasses, and node scale
## (bulk + per-category roof clearance) applied by the vehicle.
##
## Local space (car): origin = seat cushion point, facing -Z.
## Hands land on the cockpit steering-wheel rim (wheel centre
## (0, +0.40, -0.36) r=0.185, matching VehicleInteriorAndFX:
## seat.y+0.39 / seat.z-0.34). Head top = +0.88 above the cushion;
## the vehicle scales Y down for low roofs (sports coupe).
## Local space (bike): origin = seat point, facing -Z, helmeted.

const SHIRTS: Array[Color] = [
	Color(0.85, 0.86, 0.88), # white
	Color(0.42, 0.52, 0.66), # muted blue (PROF16 WS-D softened)
	Color(0.62, 0.30, 0.28), # muted red
	Color(0.26, 0.48, 0.47), # muted teal
	Color(0.74, 0.60, 0.32), # muted mustard
	Color(0.16, 0.24, 0.48), # navy
	Color(0.36, 0.52, 0.36), # muted green
	Color(0.76, 0.50, 0.30), # muted orange
	Color(0.55, 0.56, 0.60), # grey
	Color(0.43, 0.37, 0.45), # muted purple (PROF16 WS-D softened)
]
const SKINS: Array[Color] = [
	Color(0.90, 0.74, 0.62),
	Color(0.82, 0.65, 0.52),
	Color(0.68, 0.52, 0.40),
	Color(0.52, 0.39, 0.30),
	Color(0.38, 0.28, 0.21),
]
const PANTS: Array[Color] = [
	Color(0.16, 0.20, 0.34), # denim
	Color(0.12, 0.12, 0.14), # black
	Color(0.38, 0.32, 0.24), # khaki
	Color(0.30, 0.30, 0.33), # grey
	Color(0.24, 0.16, 0.12), # brown
]
const HAIRS: Array[Color] = [
	Color(0.08, 0.07, 0.07),
	Color(0.16, 0.10, 0.06),
	Color(0.32, 0.20, 0.10),
	Color(0.55, 0.55, 0.58),
	Color(0.72, 0.58, 0.32),
]
const HELMETS: Array[Color] = [
	Color(0.92, 0.92, 0.94),
	Color(0.12, 0.12, 0.14),
	Color(0.66, 0.28, 0.26),
	Color(0.24, 0.36, 0.52),
]
const SHOE := Color(0.10, 0.09, 0.09)
const SEAT_CLOTH := Color(0.30, 0.30, 0.36) # PHASE3 U05 lighter cabin behind driver
const DASH_CLOTH := Color(0.13, 0.13, 0.15)
const WHEEL_CLOTH := Color(0.08, 0.08, 0.09)

const VARIANT_COUNT := 24

static var _mat: StandardMaterial3D = null
static var _mesh_cache: Dictionary = {}

static func material() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.vertex_color_use_as_albedo = true
		# Slice E: slight lift so the driver reads through tinted
		# glass in daylight instead of a black silhouette.
		_mat.emission_enabled = true
		_mat.emission = Color(0.30, 0.30, 0.30) # PHASE3 U05 seated figure reads through tinted glass
		_mat.roughness = 0.90
		_mat.metallic_specular = 0.18
		_mat.metallic = 0.0
	return _mat

## Deterministic person for a pool slot: same slot = same driver
## across category swaps and recycles.
static func variant_for_slot(slot_id: int) -> int:
	return absi(slot_id * 7 + 3) % VARIANT_COUNT

static func car_driver_mesh(variant: int, police: bool = false) -> ArrayMesh:
	var key := "car_%d_%s" % [variant, "p" if police else "c"]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var m := _build_car_driver(variant, police)
	_mesh_cache[key] = m
	return m

## FIX WS-E: driver identity shared by the far procedural figure, the
## near real body (TrafficVehicleV4 LOD) and the ejected actor, so the
## person pulled out is the person who was driving. Half the variants
## are female (long hair, narrower shoulders, dress/top colours).
static func is_female_variant(variant: int) -> bool:
	return variant % 2 == 1

static func body_kind_for_variant(variant: int, police: bool = false) -> String:
	if police:
		# PROF8 WS-E: authored Ara CC0 police body (hero rig, so
		# the Driving_Loop seat pose applies unchanged).
		return "police_usa"
	# Phase 2 people drive too (same body ejected as driven);
	# police drivers keep police_usa above.
	if is_female_variant(variant):
		return ["mix_sophie", "emma", "laura",
			"mix_louise"][(variant / 2) % 4]
	return ["mix_joe", "mission", "mix_james", "chr_m02",
		"mix_pete"][(variant / 2) % 5]

static func outfit_for_variant(variant: int, police: bool = false) -> Dictionary:
	var p := _palette(variant)
	if police:
		return {"top": Color(0.10, 0.16, 0.34), "bottom": Color(0.09, 0.12, 0.24),
			"skin": Color(1, 1, 1), "hair": p["hair"]}
	return {"top": p["shirt"], "bottom": p["pants"],
		"skin": Color(1, 1, 1), "hair": p["hair"]}

static func bike_rider_mesh(variant: int, police: bool) -> ArrayMesh:
	var key := "bike_%d_%s" % [variant, "p" if police else "c"]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var m := _build_bike_rider(variant, police)
	_mesh_cache[key] = m
	return m

## Minimal cabin kit (front seats + dash + steering wheel) so the
## driver is not floating in an empty shell: traffic cars only get
## the full cockpit when hijacked. Width bucketed by collider width.
static func cabin_mesh(width: float) -> ArrayMesh:
	var bucket := snappedf(width, 0.25)
	var key := "cabin_%.2f" % bucket
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var m := _build_cabin(bucket)
	_mesh_cache[key] = m
	return m

static func make_instance(mesh: ArrayMesh, node_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	# Through-glass detail is unreadable past this; also keeps the
	# spawn-pin draw-call delta near zero (traffic spawns 65-175 m).
	mi.visibility_range_end = 110.0 # Phase 3 WS-B: drivers visible before pop-in range
	mi.visibility_range_end_margin = 6.0
	return mi

# ------------------------------------------------------------------
# Geometry accumulation (flat-shaded, vertex colours, indexed)
# ------------------------------------------------------------------

class Geo:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	func tri(a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
		var n := (b - a).cross(c - a)
		if n.length_squared() < 1e-10:
			return
		n = n.normalized()
		var base := verts.size()
		verts.append(a); verts.append(b); verts.append(c)
		normals.append(n); normals.append(n); normals.append(n)
		colors.append(col); colors.append(col); colors.append(col)
		indices.append(base); indices.append(base + 1); indices.append(base + 2)

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
		# a-b-c-d around the face
		tri(a, b, c, col)
		tri(a, c, d, col)

	func box(center: Vector3, size: Vector3, col: Color, rot: Basis = Basis.IDENTITY) -> void:
		var h := size * 0.5
		var c: Array[Vector3] = []
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					c.append(center + rot * Vector3(sx * h.x, sy * h.y, sz * h.z))
		# index bits: x*4 + y*2 + z (each 0/1 in loop order above is
		# sx outer, so rebuild explicitly instead)
		c.clear()
		var pts := {}
		for ix in [0, 1]:
			for iy in [0, 1]:
				for iz in [0, 1]:
					var p := Vector3(lerpf(-h.x, h.x, ix), lerpf(-h.y, h.y, iy), lerpf(-h.z, h.z, iz))
					pts[Vector3i(ix, iy, iz)] = center + rot * p
		quad(pts[Vector3i(0,0,0)], pts[Vector3i(0,1,0)], pts[Vector3i(1,1,0)], pts[Vector3i(1,0,0)], col) # front -z
		quad(pts[Vector3i(1,0,1)], pts[Vector3i(1,1,1)], pts[Vector3i(0,1,1)], pts[Vector3i(0,0,1)], col) # back +z
		quad(pts[Vector3i(0,0,1)], pts[Vector3i(0,1,1)], pts[Vector3i(0,1,0)], pts[Vector3i(0,0,0)], col) # left -x
		quad(pts[Vector3i(1,0,0)], pts[Vector3i(1,1,0)], pts[Vector3i(1,1,1)], pts[Vector3i(1,0,1)], col) # right +x
		quad(pts[Vector3i(0,1,0)], pts[Vector3i(0,1,1)], pts[Vector3i(1,1,1)], pts[Vector3i(1,1,0)], col) # top
		quad(pts[Vector3i(0,0,1)], pts[Vector3i(0,0,0)], pts[Vector3i(1,0,0)], pts[Vector3i(1,0,1)], col) # bottom

	## Tapered prism: bottom rect -> top rect (torso, seat back).
	func tapered(bot_center: Vector3, bot_size: Vector2, top_center: Vector3, top_size: Vector2, col: Color) -> void:
		var b: Array[Vector3] = []
		var t: Array[Vector3] = []
		for s in [Vector2(-1,-1), Vector2(1,-1), Vector2(1,1), Vector2(-1,1)]:
			b.append(bot_center + Vector3(s.x * bot_size.x * 0.5, 0.0, s.y * bot_size.y * 0.5))
			t.append(top_center + Vector3(s.x * top_size.x * 0.5, 0.0, s.y * top_size.y * 0.5))
		for i in range(4):
			var j := (i + 1) % 4
			quad(b[i], t[i], t[j], b[j], col)
		quad(t[0], t[3], t[2], t[1], col) # top cap
		quad(b[0], b[1], b[2], b[3], col) # bottom cap

	## Tapered cylinder between two points (limbs, neck, column).
	func limb(a: Vector3, b: Vector3, r1: float, r2: float, col: Color, sides: int = 7) -> void:
		var axis := b - a
		if axis.length_squared() < 1e-8:
			return
		axis = axis.normalized()
		var ref := Vector3.UP if absf(axis.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
		var u := axis.cross(ref).normalized()
		var v := axis.cross(u).normalized()
		var pa: Array[Vector3] = []
		var pb: Array[Vector3] = []
		for i in range(sides):
			var ang := TAU * float(i) / float(sides)
			var dir := u * cos(ang) + v * sin(ang)
			pa.append(a + dir * r1)
			pb.append(b + dir * r2)
		for i in range(sides):
			var j := (i + 1) % sides
			quad(pa[i], pb[i], pb[j], pa[j], col)
		for i in range(1, sides - 1):
			tri(a, pa[i + 1], pa[i], col)
			tri(b, pb[i], pb[i + 1], col)

	## Ellipsoid; phi measured from +Y pole. phi_end < PI gives a cap
	## (hair / helmet dome). Optional basis rotates the whole shape.
	func sphere(center: Vector3, radii: Vector3, col: Color, lon: int = 10, lat: int = 7,
			phi_end: float = PI, rot: Basis = Basis.IDENTITY) -> void:
		var rings: Array = []
		for li in range(lat + 1):
			var phi := phi_end * float(li) / float(lat)
			var ring: Array[Vector3] = []
			for lo in range(lon):
				var th := TAU * float(lo) / float(lon)
				var p := Vector3(sin(phi) * cos(th), cos(phi), sin(phi) * sin(th))
				ring.append(center + rot * (p * radii))
			rings.append(ring)
		for li in range(lat):
			for lo in range(lon):
				var lo2 := (lo + 1) % lon
				quad(rings[li][lo], rings[li + 1][lo], rings[li + 1][lo2], rings[li][lo2], col)

	## Torus in the XY plane (steering wheel), tilted by rot.
	func torus(center: Vector3, radius: float, tube: float, col: Color, rot: Basis = Basis.IDENTITY,
			segs: int = 14, tube_segs: int = 6) -> void:
		var rings: Array = []
		for i in range(segs):
			var a := TAU * float(i) / float(segs)
			var ring_center := Vector3(cos(a) * radius, sin(a) * radius, 0.0)
			var ring: Array[Vector3] = []
			for j in range(tube_segs):
				var b := TAU * float(j) / float(tube_segs)
				var p := ring_center + Vector3(cos(a) * cos(b), sin(a) * cos(b), sin(b)) * tube
				ring.append(center + rot * p)
			rings.append(ring)
		for i in range(segs):
			var i2 := (i + 1) % segs
			for j in range(tube_segs):
				var j2 := (j + 1) % tube_segs
				quad(rings[i][j], rings[i2][j], rings[i2][j2], rings[i][j2], col)

	func build() -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh

# ------------------------------------------------------------------
# Figures
# ------------------------------------------------------------------

static func _palette(variant: int) -> Dictionary:
	return {
		"shirt": SHIRTS[variant % SHIRTS.size()],
		"skin": SKINS[(variant / 3) % SKINS.size()],
		"pants": PANTS[(variant / 5 + 1) % PANTS.size()],
		"hair": HAIRS[(variant / 2) % HAIRS.size()],
		"head_yaw": [0.0, -0.28, 0.22, -0.12, 0.34, 0.0][variant % 6],
		"hat": variant % 4, # 0 hair, 1 hair+glasses, 2 cap, 3 hair
		"long_sleeve": variant % 3 == 0,
		"female": is_female_variant(variant),
	}

static func _head(g: Geo, center: Vector3, yaw: float, skin: Color, hair: Color, hat: int, cap_col: Color, long_hair: bool = false) -> void:
	# Head parts built facing -Z, yawed about the neck pivot.
	var pivot := center + Vector3(0.0, -0.10, 0.0)
	var rot := Basis(Vector3.UP, yaw)
	var xf := func(p: Vector3) -> Vector3: return pivot + rot * (p - pivot)
	g.sphere(xf.call(center), Vector3(0.105, 0.13, 0.115), skin, 10, 7, PI, rot)
	# nose + ears
	g.box(xf.call(center + Vector3(0.0, -0.025, -0.115)), Vector3(0.034, 0.05, 0.04), skin.darkened(0.08), rot)
	for sx in [-1.0, 1.0]:
		g.box(xf.call(center + Vector3(sx * 0.105, -0.01, 0.0)), Vector3(0.028, 0.052, 0.04), skin, rot)
	if hat == 2:
		# cap: dome + brim, hair band below at the back
		g.sphere(xf.call(center + Vector3(0.0, 0.028, 0.012)), Vector3(0.115, 0.115, 0.125), cap_col, 10, 5, PI * 0.52, rot * Basis(Vector3.RIGHT, 0.10))
		g.box(xf.call(center + Vector3(0.0, 0.055, -0.165)), Vector3(0.17, 0.018, 0.13), cap_col.darkened(0.12),
			rot * Basis(Vector3.RIGHT, -0.10))
		g.sphere(xf.call(center + Vector3(0.0, 0.01, 0.03)), Vector3(0.11, 0.12, 0.12), hair, 10, 5, PI * 0.62,
			rot * Basis(Vector3.RIGHT, 0.42))
	else:
		# hair cap: tilted so the front hairline sits high, back low
		g.sphere(xf.call(center + Vector3(0.0, 0.022, 0.018)), Vector3(0.113, 0.128, 0.123), hair, 10, 6, PI * 0.60,
			rot * Basis(Vector3.RIGHT, 0.34))
	if long_hair and hat != 2:
		# FIX WS-E female driver: hair falls past the shoulders at the
		# back/sides — reads instantly through glass and from behind.
		g.box(xf.call(center + Vector3(0.0, -0.16, 0.085)), Vector3(0.20, 0.34, 0.07), hair, rot)
		for sx2 in [-1.0, 1.0]:
			g.box(xf.call(center + Vector3(sx2 * 0.105, -0.13, 0.01)), Vector3(0.045, 0.28, 0.13), hair, rot)
	if hat == 1:
		# sunglasses: dark band + temples
		var dark := Color(0.05, 0.05, 0.07)
		g.box(xf.call(center + Vector3(0.0, 0.025, -0.108)), Vector3(0.19, 0.045, 0.03), dark, rot)
		for sx in [-1.0, 1.0]:
			g.box(xf.call(center + Vector3(sx * 0.10, 0.03, -0.04)), Vector3(0.016, 0.016, 0.13), dark, rot)

static func _build_car_driver(variant: int, police: bool = false) -> ArrayMesh:
	var p := _palette(variant)
	var shirt: Color = Color(0.10, 0.16, 0.34) if police else p["shirt"]
	var skin: Color = p["skin"]
	var pants: Color = Color(0.09, 0.12, 0.24) if police else p["pants"]
	var g := Geo.new()
	var female: bool = bool(p["female"]) and not police
	# pelvis + torso (slight forward lean baked in; female = narrower)
	g.box(Vector3(0.0, 0.10, 0.03), Vector3(0.34, 0.20, 0.27), pants)
	g.tapered(Vector3(0.0, 0.15, 0.04), Vector2(0.35, 0.25),
		Vector3(0.0, 0.56, -0.03), Vector2(0.39 if female else 0.45, 0.27), shirt)
	# neck + head (top = +0.88)
	g.limb(Vector3(0.0, 0.54, -0.03), Vector3(0.0, 0.68, -0.04), 0.058, 0.052, skin, 7)
	_head(g, Vector3(0.0, 0.75, -0.04), p["head_yaw"], skin, p["hair"],
		2 if police else p["hat"], Color(0.08, 0.12, 0.28) if police else shirt.darkened(0.25), female)
	if police:
		# FIX WS-E: officer vest + chest patch block (uniform read).
		g.box(Vector3(0.0, 0.40, -0.045), Vector3(0.40, 0.34, 0.30), Color(0.07, 0.08, 0.11))
		g.box(Vector3(0.0, 0.46, -0.20), Vector3(0.20, 0.055, 0.02), Color(0.90, 0.92, 0.96))
	# arms to the wheel rim at 9 & 3 o'clock
	var forearm_col: Color = shirt if p["long_sleeve"] else skin
	for sx in [-1.0, 1.0]:
		var shoulder := Vector3(sx * (0.205 if female else 0.235), 0.52, -0.03)
		var elbow := Vector3(sx * 0.275, 0.27, -0.15)
		var hand := Vector3(sx * 0.185, 0.40, -0.355)
		g.sphere(shoulder, Vector3(0.075, 0.075, 0.075), shirt, 7, 5)
		g.limb(shoulder, elbow, 0.066, 0.054, shirt)
		g.limb(elbow, hand, 0.047, 0.040, forearm_col)
		g.sphere(hand, Vector3(0.046, 0.050, 0.046), skin, 7, 5)
	# legs: thigh forward, shin down to the pedals
	for sx in [-1.0, 1.0]:
		var hip := Vector3(sx * 0.11, 0.09, -0.05)
		var knee := Vector3(sx * 0.135, 0.03, -0.42)
		var ankle := Vector3(sx * 0.135, -0.33, -0.47)
		g.limb(hip, knee, 0.088, 0.070, pants, 8)
		g.limb(knee, ankle, 0.060, 0.045, pants, 7)
		g.box(Vector3(sx * 0.135, -0.365, -0.53), Vector3(0.09, 0.06, 0.24), SHOE,
			Basis(Vector3.RIGHT, 0.18))
	return g.build()

# P10 WS2 rider kit (Ashraf photo image-c41ccda1: salmon-pink torso
# + candy-blue helmet read as a flat mannequin). Natural, desaturated
# real-rider clothing: two-tone jackets (darker sleeves/shoulder
# panels, collar, cuffs, muted reflective band), matte helmets with
# rim band + stripe, denim/khaki pants, varied skin tones. Palette
# strides are chosen so adjacent variants differ in jacket, helmet,
# pants AND skin (no two neighbouring riders dressed alike).
const RIDER_JACKETS: Array[Color] = [
	Color(0.13, 0.13, 0.15), # black leather
	Color(0.16, 0.22, 0.38), # navy textile
	Color(0.32, 0.34, 0.22), # olive
	Color(0.38, 0.16, 0.18), # burgundy
	Color(0.30, 0.20, 0.14), # brown leather
	Color(0.34, 0.36, 0.40), # slate grey
	Color(0.48, 0.20, 0.16), # muted brick red
	Color(0.22, 0.32, 0.44), # denim blue
	Color(0.52, 0.46, 0.34), # sand / khaki
	Color(0.18, 0.30, 0.24), # forest green
	Color(0.24, 0.24, 0.28), # charcoal
	Color(0.44, 0.30, 0.20), # tan
]
const RIDER_PANTS: Array[Color] = [
	Color(0.18, 0.24, 0.40), # denim
	Color(0.13, 0.13, 0.15), # black jeans
	Color(0.40, 0.35, 0.26), # khaki
	Color(0.32, 0.33, 0.36), # grey
	Color(0.26, 0.19, 0.14), # brown
]
const RIDER_HELMETS: Array[Color] = [
	Color(0.14, 0.14, 0.16), # matte black
	Color(0.88, 0.88, 0.90), # white
	Color(0.55, 0.57, 0.60), # silver grey
	Color(0.16, 0.24, 0.42), # navy
	Color(0.42, 0.18, 0.20), # burgundy
	Color(0.34, 0.38, 0.26), # olive
	Color(0.55, 0.22, 0.18), # muted red
	Color(0.30, 0.32, 0.36), # charcoal
]
static func _build_bike_rider(variant: int, police: bool) -> ArrayMesh:
	var jacket: Color = Color(0.14, 0.26, 0.48) if police \
		else RIDER_JACKETS[variant % RIDER_JACKETS.size()]
	# Deterministic per-rider tint jitter: same jacket colour never
	# reads as the same uniform twice.
	if not police:
		var jitter := 0.92 + float((variant * 37) % 5) * 0.035
		jacket = Color(minf(jacket.r * jitter, 1.0),
			minf(jacket.g * jitter, 1.0), minf(jacket.b * jitter, 1.0))
	var sleeve: Color = jacket.darkened(0.38)
	var pants: Color = Color(0.13, 0.16, 0.26) if police \
		else RIDER_PANTS[(variant * 3 + 1) % RIDER_PANTS.size()]
	var helmet: Color = Color(0.90, 0.90, 0.92) if police \
		else RIDER_HELMETS[(variant * 5 + 2) % RIDER_HELMETS.size()]
	var skin: Color = SKINS[(variant * 2 + 1) % SKINS.size()]
	var glove: Color = Color(0.16, 0.12, 0.09) if variant % 2 == 0 \
		else Color(0.10, 0.10, 0.11)
	var g := Geo.new()
	# pelvis + torso leaning to the bars
	g.box(Vector3(0.0, 0.07, 0.03), Vector3(0.33, 0.19, 0.26), pants)
	g.tapered(Vector3(0.0, 0.12, 0.03), Vector2(0.34, 0.24),
		Vector3(0.0, 0.50, -0.15), Vector2(0.44, 0.26), jacket)
	# darker back panel + shoulder yoke (seen from behind in traffic)
	g.box(Vector3(0.0, 0.36, 0.055), Vector3(0.36, 0.30, 0.025),
		jacket.darkened(0.22), Basis(Vector3.RIGHT, -0.42))
	g.box(Vector3(0.0, 0.50, -0.115), Vector3(0.45, 0.07, 0.20),
		sleeve, Basis(Vector3.RIGHT, -0.42))
	# collar + muted reflective band + zipper line
	g.limb(Vector3(0.0, 0.47, -0.14), Vector3(0.0, 0.56, -0.175),
		0.085, 0.075, sleeve, 8)
	g.box(Vector3(0.0, 0.30, 0.075), Vector3(0.38, 0.045, 0.028),
		Color(0.62, 0.65, 0.68), Basis(Vector3.RIGHT, -0.42))
	g.box(Vector3(0.0, 0.32, 0.082), Vector3(0.030, 0.32, 0.022),
		Color(0.08, 0.08, 0.09), Basis(Vector3.RIGHT, -0.42))
	# helmeted head
	g.limb(Vector3(0.0, 0.52, -0.17), Vector3(0.0, 0.61, -0.20),
		0.052, 0.048, skin, 7)
	var head_c := Vector3(0.0, 0.68, -0.21)
	g.sphere(head_c, Vector3(0.102, 0.122, 0.110), skin, 10, 7)
	g.sphere(head_c + Vector3(0.0, 0.022, 0.016),
		Vector3(0.132, 0.140, 0.140), helmet, 12, 7, PI * 0.74,
		Basis(Vector3.RIGHT, 0.22))
	# helmet lower rim band + centre stripe in a muted contrast tone
	g.sphere(head_c + Vector3(0.0, 0.010, 0.016),
		Vector3(0.134, 0.138, 0.142), helmet.darkened(0.35), 12, 3,
		PI * 0.80, Basis(Vector3.RIGHT, 0.22))
	var stripe_col := Color(0.78, 0.79, 0.82) \
		if helmet.get_luminance() < 0.45 else Color(0.30, 0.16, 0.16)
	g.box(head_c + Vector3(0.0, 0.145, 0.01), Vector3(0.052, 0.032, 0.24),
		stripe_col, Basis(Vector3.RIGHT, 0.22))
	# smoked visor band
	g.box(head_c + Vector3(0.0, 0.03, -0.108), Vector3(0.20, 0.058, 0.045),
		Color(0.07, 0.09, 0.12), Basis(Vector3.RIGHT, 0.15))
	# arms to the grips: two-tone sleeves, dark cuffs, gloves
	for sx in [-1.0, 1.0]:
		var shoulder := Vector3(sx * 0.23, 0.48, -0.14)
		var elbow := Vector3(sx * 0.31, 0.27, -0.28)
		var hand := Vector3(sx * 0.275, 0.20, -0.50)
		g.sphere(shoulder, Vector3(0.078, 0.078, 0.078), sleeve, 8, 6)
		g.limb(shoulder, elbow, 0.066, 0.054, sleeve, 8)
		g.limb(elbow, hand, 0.050, 0.042, jacket, 8)
		g.sphere(hand, Vector3(0.047, 0.049, 0.047), glove, 8, 6)
	# legs: knee out/down, boot back on the peg
	for sx in [-1.0, 1.0]:
		var hip := Vector3(sx * 0.11, 0.05, -0.02)
		var knee := Vector3(sx * 0.21, -0.26, -0.24)
		var ankle := Vector3(sx * 0.20, -0.50, -0.03)
		g.limb(hip, knee, 0.086, 0.068, pants, 8)
		g.limb(knee, ankle, 0.058, 0.044, pants.darkened(0.12), 8)
		g.box(Vector3(sx * 0.20, -0.53, -0.09), Vector3(0.09, 0.07, 0.25),
			Color(0.12, 0.10, 0.09))
	return g.build()

static func _build_cabin(width: float) -> ArrayMesh:
	# Origin at the driver seat cushion, same frame as the driver.
	var g := Geo.new()
	var half := width * 0.5
	# driver + passenger seats (passenger offset mirrors seat.x=-0.34)
	for sx in [0.0, 0.68]:
		g.box(Vector3(sx, -0.05, 0.04), Vector3(0.50, 0.11, 0.48), SEAT_CLOTH)
		g.tapered(Vector3(sx, 0.0, 0.27), Vector2(0.50, 0.12),
			Vector3(sx, 0.56, 0.36), Vector2(0.46, 0.11), SEAT_CLOTH)
		g.box(Vector3(sx, 0.68, 0.39), Vector3(0.25, 0.16, 0.10), SEAT_CLOTH,
			Basis(Vector3.RIGHT, -0.16))
	# dashboard + centre console (dash front at seat.z-0.58 like cockpit)
	g.box(Vector3(0.34, 0.34, -0.60), Vector3(width - 0.24, 0.30, 0.32), DASH_CLOTH)
	g.box(Vector3(0.34, 0.52, -0.62), Vector3(width - 0.30, 0.07, 0.36), DASH_CLOTH.lightened(0.06))
	g.box(Vector3(0.34, 0.10, -0.22), Vector3(0.27, 0.24, 0.55), DASH_CLOTH)
	# steering wheel: rim + spokes + column, tilted like the cockpit's
	var wheel_c := Vector3(0.0, 0.40, -0.36)
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(-22.0))
	g.torus(wheel_c, 0.185, 0.021, WHEEL_CLOTH, tilt)
	g.box(wheel_c, Vector3(0.34, 0.035, 0.025), WHEEL_CLOTH, tilt)
	g.box(wheel_c + tilt * Vector3(0.0, -0.085, 0.0), Vector3(0.04, 0.16, 0.025), WHEEL_CLOTH, tilt)
	g.box(wheel_c, Vector3(0.11, 0.11, 0.06), WHEEL_CLOTH, tilt)
	g.limb(wheel_c + Vector3(0.0, -0.02, 0.03), Vector3(0.0, 0.30, -0.55), 0.032, 0.038, WHEEL_CLOTH, 6)
	return g.build()

# ------------------------------------------------------------------
# WS-C driver life pose helpers. The far driver is one baked mesh (no
# skeleton -- see header for the VRAM reason), so life comes from
# whole-figure lean/bob driven by the car's actual motion, computed
# here so InteractionAnim and any future caller share one tuning.
# Hands stay baked on the wheel rim; the near real body uses the
# Driving_Loop clip. Stated plainly: no per-hand IK on the far mesh.
# ------------------------------------------------------------------

## Lean (roll, rad) + pitch + bob (m) for a driver figure.
## yaw_rate rad/s (turn), accel m/s^2 (launch/brake), speed m/s,
## phase = per-driver idle sway phase, t = seconds.
static func driver_life_pose(yaw_rate: float, accel: float,
		speed: float, phase: float, t: float) -> Vector3:
	var lean := clampf(-yaw_rate * clampf(speed, 0.0, 14.0) * 0.006, -0.09, 0.09)
	var pitch := clampf(accel * 0.012, -0.07, 0.07)
	var bob := sin(t * 2.1 + phase) * 0.006 \
		+ sin(t * 9.0 + phase * 2.0) * 0.0025 * clampf(speed / 10.0, 0.0, 1.0)
	return Vector3(pitch, bob, lean)

## Head glance yaw (rad) a driver makes before/during a turn, and the
## shoulder follow-through. Near body: applied to Head/Spine1 bones;
## far mesh: folded into figure yaw by the vehicle already.
static func driver_glance(yaw_rate: float, blocked: bool) -> Vector2:
	if blocked:
		return Vector2(0.42, 0.16) # look at whoever blocks the car
	var head := clampf(yaw_rate * 1.4, -0.55, 0.55)
	return Vector2(head, head * 0.35)
