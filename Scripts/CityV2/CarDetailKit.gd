class_name CarDetailKit
extends RefCounted

## Phase 3 WS-A — in-house car detail kit (no downloaded models: the
## 2026-12-15 re-search found only single-mesh/single-material CC0 AI
## cars with merged wheels, worse than the textured multi-part fleet).
## WS-D rework (error 8, blue sedan): the kit used spec collision-box
## dimensions, so its full-width emissive TailBar, mirror housings,
## DRLs and side strips floated off / doubled the GLBs' own lamps,
## mirrors and handles. It now measures the actual body AABB, scans
## node/material names, and only adds what the model lacks: mirrors
## (with stalk), handles, inset grille/DRL, two inset tail clusters
## (never a full bar), front plate, brake discs + calipers.
## Budget discipline: shared meshes/materials, <=9 extra draws per car,
## visibility_range_end 55 m, no shadows, one shared plate texture.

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
			m.emission_energy_multiplier = 0.55
			m.roughness = 0.16
		"tailbar":
			# WS-D: deep-red daytime lens, not a glowing orange bar.
			m.albedo_color = Color(0.34, 0.03, 0.03)
			m.emission_enabled = true
			m.emission = Color(0.65, 0.03, 0.03)
			m.emission_energy_multiplier = 0.45
			m.roughness = 0.16
		"disc":
			m.albedo_color = Color(0.42, 0.44, 0.47)
			m.metallic = 0.88
			m.roughness = 0.42
		"caliper":
			m.albedo_color = Color(0.30, 0.05, 0.05)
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

## WS-D: measure the real body (long meshes only, so wheels/mirrors
## do not inflate it) and scan what detail the GLB already carries.
static func _scan_holder(holder: Node3D) -> Dictionary:
	var body := AABB()
	var have_body := false
	var flags := {"mirror": false, "handle": false, "headlamp": false,
		"taillamp": false, "grille": false, "plate": false}
	var stack: Array = [[holder, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var item = stack.pop_back()
		var n: Node = item[0]
		var xf: Transform3D = item[1]
		if n is Node3D and n != holder:
			xf = xf * (n as Node3D).transform
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mi := n as MeshInstance3D
			var b: AABB = xf * mi.mesh.get_aabb()
			if b.size.z > 0.9 and b.size.y > 0.28 and b.size.x > 0.5:
				body = b if not have_body else body.merge(b)
				have_body = true
			var names := mi.name.to_lower()
			for si in range(mi.mesh.get_surface_count()):
				var mat := mi.get_active_material(si)
				if mat != null:
					names += " " + mat.resource_name.to_lower()
			if "mirror" in names: flags["mirror"] = true
			if "handle" in names: flags["handle"] = true
			if "headlight" in names or "headlamp" in names \
					or "projector" in names or "lens" in names \
					or "lights" in names or "lamp" in names:
				flags["headlamp"] = true
			if "taillight" in names or "brakelight" in names \
					or "lens_red" in names or "led_red" in names \
					or "glass_-_red" in names or "lights" in names \
					or "lamp_red" in names:
				flags["taillamp"] = true
			if "grille" in names or "grill" in names:
				flags["grille"] = true
			if "plate" in names or "license" in names:
				flags["plate"] = true
		for ch in n.get_children():
			stack.append([ch, xf])
	return {"body": body, "have_body": have_body, "flags": flags}

## Attach detail to a normalized fleet holder (forward -Z, ground y=0).
## spec = VehicleFleetRegistry car spec. WS-D: only what the model
## lacks, placed on the measured body surface, embedded so nothing
## floats; the model's own lamps/mirrors/handles are left to the
## registry material upgrade.
static func attach_detail(holder: Node3D, cat: String, spec: Dictionary) -> void:
	if holder.get_node_or_null("CarDetailKit") != null:
		return
	var col: Vector3 = spec.get("col", Vector3(2.0, 1.5, 4.5))
	var seat: Vector3 = spec.get("seat", Vector3(-0.34, 0.54, 0.05))
	var scan := _scan_holder(holder)
	var body: AABB = scan["body"]
	var flags: Dictionary = scan["flags"]
	# Fall back to the spec box only if no body mesh was measurable.
	var half_w := (body.size.x * 0.5) if scan["have_body"] else col.x * 0.5
	var half_l := (body.size.z * 0.5) if scan["have_body"] else col.z * 0.5
	var body_h := body.size.y if scan["have_body"] else col.y
	var root := Node3D.new()
	root.name = "CarDetailKit"
	holder.add_child(root)
	var tall := cat in ["suv", "pickup", "offroad", "delivery", "ambulance", "bus", "truck"]
	var belt_y := seat.y + (0.52 if tall else 0.42)
	var bolt_on_trim := cat in ["bus", "truck", "ambulance", "delivery"]
	for side in [-1.0, 1.0]:
		if bolt_on_trim and not flags["mirror"]:
			# Stalk from the flank + housing + rear-facing glass.
			_box(root, "MirrorStalk", Vector3(0.10, 0.035, 0.05),
				Vector3(side * (half_w - 0.01), belt_y + 0.06, seat.z - 0.55), "trim_black")
			_box(root, "MirrorHousing", Vector3(0.06, 0.11, 0.18),
				Vector3(side * (half_w + 0.055), belt_y + 0.10, seat.z - 0.55), "trim_black")
			_box(root, "MirrorGlass", Vector3(0.05, 0.09, 0.015),
				Vector3(side * (half_w + 0.055), belt_y + 0.10, seat.z - 0.455), "mirror_glass")
		if bolt_on_trim and not flags["handle"]:
			# Embedded 1.5 cm into the flank: reads as a handle,
			# never a floating bar. No side strip (WS-D: it floated
			# as a ruled line; the GLBs carry their own character line).
			_box(root, "DoorHandleF", Vector3(0.035, 0.028, 0.15),
				Vector3(side * (half_w - 0.012), belt_y - 0.10, seat.z + 0.28), "trim_black")
			_box(root, "DoorHandleR", Vector3(0.035, 0.028, 0.15),
				Vector3(side * (half_w - 0.012), belt_y - 0.10, seat.z + 1.05), "trim_black")
	if cat in ["bus", "truck", "ambulance"]:
		return # mirrors/handles only; liveries carry the rest
	var nose_y := body_h * (0.42 if tall else 0.40)
	if not flags["grille"] and not flags["headlamp"]:
		_box(root, "Grille", Vector3(half_w * 0.72, 0.12, 0.06),
			Vector3(0, nose_y, -half_l + 0.10), "grille")
		_box(root, "GrilleBar", Vector3(half_w * 0.72, 0.02, 0.02),
			Vector3(0, nose_y + 0.02, -half_l + 0.075), "chrome")
	if not flags["headlamp"]:
		for side in [-1.0, 1.0]:
			_box(root, "DRL", Vector3(half_w * 0.34, 0.035, 0.035),
				Vector3(side * half_w * 0.58, nose_y + 0.11, -half_l + 0.16), "drl")
	if not flags["taillamp"]:
		# Two inset corner clusters — never the old full-width bar.
		for side in [-1.0, 1.0]:
			_box(root, "TailCluster", Vector3(half_w * 0.52, 0.09, 0.035),
				Vector3(side * half_w * 0.60, body_h * 0.52, half_l - 0.045), "tailbar")
	# Front plate flush with the measured nose, slight bumper tilt;
	# skipped when the model carries its own plate (WS-D doubling).
	if flags["plate"]:
		return
	var fp := MeshInstance3D.new()
	fp.name = "PlateFront"
	var pm := QuadMesh.new()
	pm.size = Vector2(0.44, 0.115)
	fp.mesh = pm
	fp.material_override = _plate_mat()
	fp.position = Vector3(0, nose_y - 0.19, -half_l + 0.002)
	fp.rotation_degrees = Vector3(-7, 180, 0)
	fp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fp.visibility_range_end = 55.0
	root.add_child(fp)

## Brake disc + caliper for one wheel (called by WheelRig for cars).
## Disc spins with the wheel; caliper rides the steer pivot.
static var _disc_cache: Dictionary = {}

static func add_brake_disc(spin: Node3D, steer: Node3D, center: Vector3, radius: float) -> void:
	var r := radius * 0.58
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
	# WS-D: just inboard of the rim face (was buried 5.5 cm deep,
	# invisible through the spokes), axis along X.
	var inboard: float = signf(center.x) * 0.015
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
