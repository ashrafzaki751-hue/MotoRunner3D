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
			m.albedo_color = Color(0.018, 0.018, 0.020)
			m.roughness = 0.46
			m.metallic = 0.1
			m.metallic_specular = 0.55
		"chrome":
			m.albedo_color = Color(0.62, 0.65, 0.69)
			m.metallic = 1.0
			m.roughness = 0.12
			m.metallic_specular = 1.0
		"mirror_glass":
			m.albedo_color = Color(0.62, 0.64, 0.66) # PROF19 wsC neutral chrome, was blue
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
			m.emission_energy_multiplier = 1.35 # PHASE11 headlights readable daytime
			m.roughness = 0.16
		"tailbar":
			# WS-D natural2: lit red lens, readable on Low (no glow
			# there) without becoming an orange plank on High.
			m.albedo_color = Color(0.40, 0.025, 0.025)
			m.emission_enabled = true
			m.emission = Color(0.85, 0.04, 0.04)
			m.emission_energy_multiplier = 1.45 # PHASE11 tail lights readable from chase cam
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
	m.roughness = 0.32
	m.clearcoat_enabled = true
	m.clearcoat = 0.5
	m.clearcoat_roughness = 0.12
	_mats["plate"] = m
	return m

## WS-D: measure the real body (long meshes only, so wheels/mirrors
## do not inflate it) and scan what detail the GLB already carries.
static func _scan_holder(holder: Node3D) -> Dictionary:
	var body := AABB()
	var have_body := false
	var glass := AABB()
	var have_glass := false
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
			# WS-D natural2: cabin glass extent for roof placement.
			# Reject whole-body meshes (luxury: one Body mesh, 59
			# materials incl. Glass) — their AABB is the whole car.
			if ("glass" in names or "window" in names or "windshield" in names) \
					and "red" not in names and b.size.y > 0.18 \
					and b.size.z < 3.4 and b.size.x < 2.1:
				glass = b if not have_glass else glass.merge(b)
				have_glass = true
		for ch in n.get_children():
			stack.append([ch, xf])
	return {"body": body, "have_body": have_body, "flags": flags,
		"glass": glass, "have_glass": have_glass}

static var _roof_paint_mats: Dictionary = {}

static func _roof_paint_mat(col: Color) -> StandardMaterial3D:
	var key := col.to_html(false)
	if _roof_paint_mats.has(key):
		return _roof_paint_mats[key]
	var m := StandardMaterial3D.new()
	# Slight lift: the textured body product lands a touch darker
	# than the raw palette colour; match it, keep clearcoat gloss
	# so the chase camera sees a sky reflection sweep, not a slab.
	var rc20 := col # PROF20 wsC: blue-dominant roof colour -> warm slate like body
	if col.b > col.r * 1.15:
		var g20 := (col.r + col.g + col.b) / 3.0
		rc20 = Color(lerpf(col.r, g20, 0.80) * 1.15, lerpf(col.g, g20, 0.80) * 1.08, lerpf(col.b, g20, 0.80) * 0.95)
	m.albedo_color = Color(minf(rc20.r * 1.02, 1.0), minf(rc20.g * 1.02, 1.0), # PROF21 wsC roof matches lifted body
		minf(rc20.b * 0.9, 1.0))
	# Match the registry body-paint finish (metallic 0, roughness
	# 0.34, specular 0.55): the glossier roof reflected the sky as a
	# pale grey slab even when its colour was right.
	m.metallic = 0.0
	m.roughness = 0.48 # PROF20 wsC match body
	m.metallic_specular = 0.28 # PROF20 wsC
	m.clearcoat_enabled = true
	m.clearcoat = 0.30 # PROF21 wsC
	m.clearcoat_roughness = 0.28 # PROF20 wsC
	if _roof_paint_mats.size() >= 12:
		_roof_paint_mats.clear()
	_roof_paint_mats[key] = m
	return m

static func _panel_box(parent: Node3D, nm: String, sz: Vector3,
		pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = nm
	var mesh := BoxMesh.new()
	mesh.size = sz
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 80.0
	parent.add_child(mi)
	return mi

## WS-D natural2 roof treatment — the chase camera lives above the
## roof, and it read as a flat grey slab (pale baked roof area, no
## panel structure, no gloss break). Sedans get a crowned 3-strip
## clearcoat roof skin in body colour with panel seams, chrome drip
## rails and a shark-fin antenna; SUV/offroad/pickup get roof rails
## + crossbars. Placed from the measured glass/body AABBs, flush
## (<=1.2 cm proud), ~10 shared-material draws, 80 m range.
static func _add_roof_detail(root: Node3D, cat: String, spec: Dictionary,
		scan: Dictionary, half_w: float, body_h: float) -> void:
	# Phase 3: the vinish pursuit saloon carries its own light bar +
	# shark fin and its body AABB top is the antenna (1.72 m), so a
	# roof skin would float above the bar and hide the rich livery.
	if str(spec.get("model_path", "")).ends_with("vinish_police_pursuit.glb"):
		return
	# Taxi/special fix: every car category gets a roof treatment.
	# Delivery/ambulance/bus/truck previously got none (ambulance
	# kit was literally empty), so their roofs stayed flat baked
	# slabs while sedans got the panelled skin.
	var panel_cats := ["economy", "sedan", "luxury", "sports", "supercar", "taxi", "police",
		"delivery", "ambulance", "bus", "truck"]
	var rail_cats := ["suv", "offroad", "pickup"]
	var tall_cats := ["delivery", "ambulance", "bus", "truck"]
	if cat not in panel_cats and cat not in rail_cats:
		return
	var body: AABB = scan["body"]
	var glass: AABB = scan["glass"]
	var seat: Vector3 = spec.get("seat", Vector3(-0.34, 0.54, 0.05))
	var roof_y := (body.position.y + body.size.y) if scan["have_body"] else body_h
	var gw := half_w * 1.30
	var gl := 1.9
	var gz := seat.z + 0.15
	if scan["have_glass"] and glass.size.x > 0.6 and glass.size.x < half_w * 1.85:
		gw = glass.size.x
		gl = glass.size.z
		gz = glass.position.z + glass.size.z * 0.5
		roof_y = maxf(roof_y, glass.position.y + glass.size.y)
	var paint: Color = spec.get("paint_color", Color(0.025, 0.027, 0.032))
	var pmat := _roof_paint_mat(paint)
	# Narrower than the glass AABB: cabins taper toward the roof, so
	# the old 0.78/1.38 clamp overhung the pillars as a slab wider
	# than the cabin (integration video, front drive view).
	var pw := clampf(gw * 0.72, 0.78, half_w * 1.24)
	var pl := clampf(gl * 0.42, 0.70, 1.35)
	var cz := gz + gl * 0.10
	if cat in tall_cats and scan["have_body"]:
		# Van/box roofs: panel follows the measured body, not the
		# windshield glass. Truck panel sits over the cab only —
		# its cargo box is white and keeps its own desaturated top.
		pw = clampf(body.size.x * 0.70, 0.90, half_w * 1.55)
		if cat == "truck":
			# Measured cab roof slopes 1.72->2.13 (deflector), so a
			# flat skin there floats as a wing. The cargo-box top
			# is flat and measured: panel it in its own light
			# steel colour; the cab keeps its blue clearcoat roof.
			pl = clampf(body.size.z * 0.55, 1.20, 4.60)
			cz = body.position.z + body.size.z * 0.58
			pmat = _roof_paint_mat(Color(0.52, 0.60, 0.68))
		else:
			pl = clampf(body.size.z * 0.55, 1.20, 4.60)
			cz = body.position.z + body.size.z * 0.52
	if cat in rail_cats:
		for side in [-1.0, 1.0]:
			_panel_box(root, "RoofRail", Vector3(0.045, 0.032, pl * 1.25),
				Vector3(side * pw * 0.40, roof_y + 0.055, cz), _mat("trim_black"))
			for fz in [-0.52, 0.52]:
				_panel_box(root, "RoofRailFoot", Vector3(0.05, 0.05, 0.09),
					Vector3(side * pw * 0.40, roof_y + 0.022, cz + fz * pl), _mat("trim_black"))
		for fz in [-0.34, 0.34]:
			_panel_box(root, "RoofCrossbar", Vector3(pw * 0.84, 0.024, 0.055),
				Vector3(0, roof_y + 0.045, cz + fz * pl), _mat("chrome"))
	else:
		# Crowned skin: flat centre strip + angled shoulder strips.
		var cw := pw * 0.54
		var sw := pw * 0.25
		_panel_box(root, "RoofPanel", Vector3(cw, 0.018, pl),
			Vector3(0, roof_y + 0.004, cz), pmat)
		for side in [-1.0, 1.0]:
			var ang := 18.0
			var sx: float = side * (cw * 0.5 + sw * 0.5 * cos(deg_to_rad(ang)))
			var sy: float = roof_y + 0.004 - sw * 0.5 * sin(deg_to_rad(ang))
			_panel_box(root, "RoofShoulder", Vector3(sw, 0.016, pl * 0.99),
				Vector3(sx, sy, cz), pmat, Vector3(0, 0, -side * ang))
			# Panel seam along the crown break + chrome drip rail.
			_panel_box(root, "RoofSeam", Vector3(0.012, 0.007, pl * 0.97),
				Vector3(side * cw * 0.5, roof_y + 0.015, cz), _mat("trim_black"))
			_panel_box(root, "DripRail", Vector3(0.018, 0.014, pl * 0.98),
				Vector3(side * (pw * 0.5 + 0.008), roof_y - 0.052, cz), _mat("chrome"))
		for fz in [-0.5, 0.5]:
			_panel_box(root, "RoofSeamEnd", Vector3(cw * 0.98, 0.007, 0.012),
				Vector3(0, roof_y + 0.015, cz + fz * pl), _mat("trim_black"))
	if cat in tall_cats:
		return # no shark fin on a van/bus/truck roof
	# Shark-fin antenna at the rear of the roof, body colour.
	var fin := MeshInstance3D.new()
	fin.name = "SharkFin"
	var prism := PrismMesh.new()
	prism.size = Vector3(0.030, 0.070, 0.19)
	prism.left_to_right = 0.5
	fin.mesh = prism
	fin.material_override = pmat
	fin.position = Vector3(0, roof_y + 0.030, cz + pl * 0.34)
	fin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fin.visibility_range_end = 80.0
	root.add_child(fin)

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
	# Taxi/special fix: trim/roof/tail decisions follow the worn
	# model's owner category (registry stamps it in spec), not the
	# pool category — a sedan wearing an SUV body gets rails, a
	# classic body gets its lit tail clusters under any category.
	var eff_cat: String = str(spec.get("model_owner", cat))
	var tall := eff_cat in ["suv", "pickup", "offroad", "delivery", "ambulance", "bus", "truck"]
	var belt_y := seat.y + (0.52 if tall else 0.42)
	var bolt_on_trim := eff_cat in ["bus", "truck", "ambulance", "delivery"]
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
	_add_roof_detail(root, eff_cat, spec, scan, half_w, body_h)
	if eff_cat in ["bus", "truck", "ambulance"]:
		return # mirrors/handles only; liveries carry the rest
	var nose_y := body_h * (0.42 if tall else 0.40)
	# Taxi/police atlases bake grille + lamps; the kit's bolt-on
	# grille/DRL/tail clusters doubled them as protruding bars
	# (their material names carry no lamp/grille keywords, so the
	# flags scan misses the baked detail).
	var atlas_detail := eff_cat in ["taxi", "police"]
	if not atlas_detail and not flags["grille"] and not flags["headlamp"]:
		_box(root, "Grille", Vector3(half_w * 0.72, 0.12, 0.06),
			Vector3(0, nose_y, -half_l + 0.10), "grille")
		_box(root, "GrilleBar", Vector3(half_w * 0.72, 0.02, 0.02),
			Vector3(0, nose_y + 0.02, -half_l + 0.075), "chrome")
	if not atlas_detail and not flags["headlamp"]:
		for side in [-1.0, 1.0]:
			_box(root, "DRL", Vector3(half_w * 0.34, 0.035, 0.035),
				Vector3(side * half_w * 0.58, nose_y + 0.11, -half_l + 0.16), "drl")
	if eff_cat == "sedan":
		# Classic sedan's own tail lenses stay dark/pale in daylight
		# (shared lamp atlas); inset lit clusters over the lamp band.
		for side in [-1.0, 1.0]:
			_box(root, "TailClusterLit", Vector3(half_w * 0.44, 0.072, 0.030),
				Vector3(side * half_w * 0.63, body_h * 0.455, half_l - 0.028), "tailbar")
	if not atlas_detail and not flags["taillamp"]:
		# Two inset corner clusters — never the old full-width bar.
		for side in [-1.0, 1.0]:
			_box(root, "TailCluster", Vector3(half_w * 0.52, 0.09, 0.035),
				Vector3(side * half_w * 0.60, body_h * 0.52, half_l - 0.045), "tailbar")
	# Front plate flush with the measured nose, slight bumper tilt;
	# skipped when the model carries its own plate (WS-D doubling).
	if flags["plate"]:
		return
	var ff := MeshInstance3D.new()
	ff.name = "PlateFrameFront"
	var ffm := QuadMesh.new()
	ffm.size = Vector2(0.475, 0.145)
	ff.mesh = ffm
	ff.material_override = _mat("trim_black")
	ff.position = Vector3(0, nose_y - 0.19, -half_l + 0.005)
	ff.rotation_degrees = Vector3(-7, 180, 0)
	ff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ff.visibility_range_end = 55.0
	root.add_child(ff)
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
