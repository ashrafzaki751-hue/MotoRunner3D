class_name CarDetailKit
extends RefCounted

## Phase 3 WS-A — in-house car detail kit (no downloaded models: the
## 2026-12-15 re-search found only single-mesh/single-material CC0 AI
## cars with merged wheels, worse than the textured multi-part fleet).
## Adds the detail the GLBs lack or render flat: mirrors, grille,
## DRL + tail-light bars, side trim, door handles, front plate with
## generated digits, brake discs + calipers (via WheelRig hook).
## Budget discipline: shared meshes/materials, <=9 extra draws per car,
## visibility_range_end 55 m (detail is a close-range read), no shadows,
## no new textures except one shared 128x32 plate texture.

static var _mats: Dictionary = {}
static var _plate_tex: ImageTexture = null
static var _box_cache: Dictionary = {}

static func _mat(key: String) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	match key:
		"trim_black":
			m.albedo_color = Color(0.05, 0.05, 0.06)
			m.roughness = 0.55
			m.metallic = 0.2
		"chrome":
			m.albedo_color = Color(0.72, 0.75, 0.78)
			m.metallic = 1.0
			m.roughness = 0.16
		"mirror_glass":
			m.albedo_color = Color(0.55, 0.65, 0.72)
			m.metallic = 1.0
			m.roughness = 0.05
		"grille":
			m.albedo_color = Color(0.03, 0.03, 0.04)
			m.roughness = 0.42
			m.metallic = 0.45
		"drl":
			m.albedo_color = Color(0.92, 0.95, 1.0)
			m.emission_enabled = true
			m.emission = Color(0.85, 0.92, 1.0)
			m.emission_energy_multiplier = 1.0
			m.roughness = 0.2
		"tailbar":
			m.albedo_color = Color(0.42, 0.03, 0.03)
			m.emission_enabled = true
			m.emission = Color(0.85, 0.04, 0.04)
			m.emission_energy_multiplier = 1.5
			m.roughness = 0.22
		"disc":
			m.albedo_color = Color(0.48, 0.50, 0.53)
			m.metallic = 0.92
			m.roughness = 0.34
		"caliper":
			m.albedo_color = Color(0.55, 0.06, 0.05)
			m.roughness = 0.4
			m.metallic = 0.3
	_mats[key] = m
	return m

static func _box(parent: Node3D, nm: String, sz: Vector3, pos: Vector3,
		mat_key: String, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var key := "%s|%s" % [sz, mat_key]
	var mesh: BoxMesh = _box_cache.get(key, null)
	if mesh == null:
		mesh = BoxMesh.new()
		mesh.size = sz
		_box_cache[key] = mesh
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = mesh
	mi.material_override = _mat(mat_key)
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 55.0
	parent.add_child(mi)
	return mi

## Generated licence-plate texture: white plate, blue band, dark digit
## blocks (fictional, no real registration). One shared texture.
static func plate_texture() -> ImageTexture:
	if _plate_tex != null:
		return _plate_tex
	var img := Image.create(128, 32, false, Image.FORMAT_RGB8)
	img.fill(Color(0.93, 0.92, 0.88))
	img.fill_rect(Rect2i(0, 0, 14, 32), Color(0.10, 0.22, 0.55))
	img.fill_rect(Rect2i(0, 0, 128, 2), Color(0.15, 0.15, 0.16))
	img.fill_rect(Rect2i(0, 30, 128, 2), Color(0.15, 0.15, 0.16))
	# Seven-segment-ish digit blocks: "MR3 2026" as block glyphs.
	var glyphs := [0b1110111, 0b1011111, 0b1111001, 0, 0b1101101, 0b1111110, 0b1101101, 0b1111111]
	var x := 20
	for g in glyphs:
		if g != 0:
			# segments: a b c d e f g mapped to rects
			var segs := [Rect2i(x + 1, 5, 7, 2), Rect2i(x + 8, 7, 2, 8),
				Rect2i(x + 8, 17, 2, 8), Rect2i(x + 1, 25, 7, 2),
				Rect2i(x, 17, 2, 8), Rect2i(x, 7, 2, 8), Rect2i(x + 1, 15, 7, 2)]
			for s in 7:
				if g & (1 << (6 - s)):
					img.fill_rect(segs[s], Color(0.08, 0.08, 0.10))
		x += 13
	_plate_tex = ImageTexture.create_from_image(img)
	return _plate_tex

static func _plate_mat() -> StandardMaterial3D:
	if _mats.has("plate"):
		return _mats["plate"]
	var m := StandardMaterial3D.new()
	m.albedo_texture = plate_texture()
	m.roughness = 0.5
	_mats["plate"] = m
	return m

## Attach detail to a normalized fleet holder (forward -Z, ground y=0).
## spec = VehicleFleetRegistry car spec. Skips categories whose shape
## makes bolt-on trim wrong (bus/truck/ambulance keep their liveries).
static func attach_detail(holder: Node3D, cat: String, spec: Dictionary) -> void:
	if holder.get_node_or_null("CarDetailKit") != null:
		return
	var col: Vector3 = spec.get("col", Vector3(2.0, 1.5, 4.5))
	var seat: Vector3 = spec.get("seat", Vector3(-0.34, 0.54, 0.05))
	var half_w := col.x * 0.5
	var half_l := col.z * 0.5
	var root := Node3D.new()
	root.name = "CarDetailKit"
	holder.add_child(root)
	var tall := cat in ["suv", "pickup", "offroad", "delivery", "ambulance", "bus", "truck"]
	var belt_y := seat.y + (0.52 if tall else 0.42)
	# Mirrors at the A-pillars: housing + glass face (2 draws/side).
	for side in [-1.0, 1.0]:
		var mx: float = side * (half_w - 0.01)
		_box(root, "MirrorHousing", Vector3(0.07, 0.11, 0.17),
			Vector3(mx, belt_y + 0.10, seat.z - 0.52), "trim_black")
		_box(root, "MirrorGlass", Vector3(0.02, 0.09, 0.14),
			Vector3(mx + side * 0.035, belt_y + 0.10, seat.z - 0.52), "mirror_glass")
		# Chrome side trim along the doors + door handles (embedded
		# 2 cm into the flank so it never floats on tapered bodies).
		_box(root, "SideStrip", Vector3(0.03, 0.03, col.z * 0.44),
			Vector3(side * (half_w - 0.075), belt_y - 0.34, seat.z + 0.05), "trim_black")
		_box(root, "DoorHandleF", Vector3(0.03, 0.03, 0.15),
			Vector3(side * (half_w - 0.065), belt_y - 0.10, seat.z + 0.28), "trim_black")
		_box(root, "DoorHandleR", Vector3(0.03, 0.03, 0.15),
			Vector3(side * (half_w - 0.065), belt_y - 0.10, seat.z + 1.05), "trim_black")
	if cat in ["bus", "truck", "ambulance"]:
		return # mirrors/handles only; liveries carry the rest
	# Grille: dark slatted panel inset into the nose centre + chrome bar.
	var nose_y := col.y * (0.42 if tall else 0.40)
	_box(root, "Grille", Vector3(col.x * 0.34, 0.13, 0.07),
		Vector3(0, nose_y, -half_l + 0.14), "grille")
	_box(root, "GrilleBar", Vector3(col.x * 0.34, 0.022, 0.02),
		Vector3(0, nose_y + 0.02, -half_l + 0.10), "chrome")
	# DRL strips flanking the grille, tail-light bar across the rear.
	for side in [-1.0, 1.0]:
		_box(root, "DRL", Vector3(col.x * 0.15, 0.04, 0.04),
			Vector3(side * col.x * 0.24, nose_y + 0.12, -half_l + 0.32), "drl")
	_box(root, "TailBar", Vector3(col.x * 0.72, 0.07, 0.04),
		Vector3(0, col.y * 0.52, half_l - 0.055), "tailbar")
	# Front plate with generated digits (rear plate upgraded in registry).
	var fp := MeshInstance3D.new()
	fp.name = "PlateFront"
	var pm := BoxMesh.new()
	pm.size = Vector3(0.44, 0.115, 0.02)
	fp.mesh = pm
	fp.material_override = _plate_mat()
	fp.position = Vector3(0, nose_y - 0.17, -half_l + 0.13)
	fp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fp.visibility_range_end = 55.0
	root.add_child(fp)

## Brake disc + caliper for one wheel (called by WheelRig for cars).
## Disc spins with the wheel; caliper rides the steer pivot.
static var _disc_cache: Dictionary = {}

static func add_brake_disc(spin: Node3D, steer: Node3D, center: Vector3, radius: float) -> void:
	var r := radius * 0.52
	var key := "%.2f" % r
	var mesh: CylinderMesh = _disc_cache.get(key, null)
	if mesh == null:
		mesh = CylinderMesh.new()
		mesh.top_radius = r
		mesh.bottom_radius = r
		mesh.height = 0.035
		mesh.radial_segments = 20
		_disc_cache[key] = mesh
	var disc := MeshInstance3D.new()
	disc.name = "BrakeDisc"
	disc.mesh = mesh
	disc.material_override = _mat("disc")
	# Inboard of the rim face, axis along X.
	var inboard: float = -signf(center.x) * 0.055
	disc.position = Vector3(inboard, 0, 0)
	disc.rotation_degrees = Vector3(0, 0, 90)
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	disc.visibility_range_end = 45.0
	spin.add_child(disc)
	var cal := MeshInstance3D.new()
	cal.name = "BrakeCaliper"
	var cm := BoxMesh.new()
	cm.size = Vector3(0.07, r * 0.85, r * 0.55)
	cal.mesh = cm
	cal.material_override = _mat("caliper")
	cal.position = Vector3(inboard, r * 0.45, r * 0.72)
	cal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cal.visibility_range_end = 45.0
	steer.add_child(cal)
