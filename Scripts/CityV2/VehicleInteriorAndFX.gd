class_name VehicleInteriorAndFX
extends RefCounted

## Builds realistic, non-overlapping car interior (seats, dashboard, infotainment screen,
## animated steering wheel, speedometer/RPM gauges, pedals, gear shifter, animated driver door)
## plus working interactive vehicle functions (engine, headlights/high-beam, blinkers, horn, radio).
## Phase 6 WS-B: also builds the player-car VFX rig (tyre smoke,
## exhaust vapour, wet-road spray) -- see build_vehicle_fx below.

static var _mat_leather: StandardMaterial3D = null
static var _mat_dash: StandardMaterial3D = null
static var _mat_metal: StandardMaterial3D = null
static var _mat_screen: StandardMaterial3D = null
static var _mat_gauge_face: StandardMaterial3D = null
static var _mat_needle: StandardMaterial3D = null
static var _mat_headlight_off: StandardMaterial3D = null
static var _mat_headlight_low: StandardMaterial3D = null
static var _mat_headlight_high: StandardMaterial3D = null
static var _mat_blinker_off: StandardMaterial3D = null
static var _mat_blinker_on: StandardMaterial3D = null
static var _horn_wav: AudioStreamWAV = null
static var _radio_wavs: Array[AudioStreamWAV] = []

static func _ensure_mats() -> void:
	if _mat_leather != null:
		return
	_mat_leather = StandardMaterial3D.new()
	_mat_leather.albedo_color = Color(0.26, 0.23, 0.21) # FIX WS-E readable
	_mat_leather.roughness = 0.68
	_mat_leather.metallic_specular = 0.45

	_mat_dash = StandardMaterial3D.new()
	_mat_dash.albedo_color = Color(0.24, 0.26, 0.30) # FIX WS-E readable
	_mat_dash.roughness = 0.58
	_mat_dash.metallic_specular = 0.5

	_mat_metal = StandardMaterial3D.new()
	_mat_metal.albedo_color = Color(0.58, 0.60, 0.64)
	_mat_metal.metallic = 0.75
	_mat_metal.roughness = 0.30

	_mat_screen = StandardMaterial3D.new()
	_mat_screen.albedo_color = Color(0.05, 0.12, 0.20)
	_mat_screen.emission_enabled = true
	_mat_screen.emission = Color(0.10, 0.32, 0.55)
	_mat_screen.emission_energy_multiplier = 0.85 # FIX WS-E

	_mat_gauge_face = StandardMaterial3D.new()
	_mat_gauge_face.albedo_color = Color(0.04, 0.05, 0.07)
	_mat_gauge_face.emission_enabled = true
	_mat_gauge_face.emission = Color(0.12, 0.30, 0.42)
	_mat_gauge_face.emission_energy_multiplier = 0.95 # FIX WS-E

	_mat_needle = StandardMaterial3D.new()
	_mat_needle.albedo_color = Color(0.95, 0.22, 0.14)
	_mat_needle.emission_enabled = true
	_mat_needle.emission = Color(1.0, 0.25, 0.12)
	_mat_needle.emission_energy_multiplier = 0.9

	_mat_headlight_off = StandardMaterial3D.new()
	_mat_headlight_off.albedo_color = Color(0.75, 0.78, 0.82)
	_mat_headlight_off.roughness = 0.2

	_mat_headlight_low = StandardMaterial3D.new()
	_mat_headlight_low.albedo_color = Color(1.0, 0.96, 0.84)
	_mat_headlight_low.emission_enabled = true
	_mat_headlight_low.emission = Color(1.0, 0.95, 0.80)
	_mat_headlight_low.emission_energy_multiplier = 2.5

	_mat_headlight_high = StandardMaterial3D.new()
	_mat_headlight_high.albedo_color = Color(1.0, 0.98, 0.92)
	_mat_headlight_high.emission_enabled = true
	_mat_headlight_high.emission = Color(1.0, 0.98, 0.90)
	_mat_headlight_high.emission_energy_multiplier = 5.0

	_mat_blinker_off = StandardMaterial3D.new()
	_mat_blinker_off.albedo_color = Color(0.45, 0.25, 0.04)

	_mat_blinker_on = StandardMaterial3D.new()
	_mat_blinker_on.albedo_color = Color(1.0, 0.62, 0.06)
	_mat_blinker_on.emission_enabled = true
	_mat_blinker_on.emission = Color(1.0, 0.58, 0.05)
	_mat_blinker_on.emission_energy_multiplier = 3.2

static var _mat_glass: StandardMaterial3D = null
static var _paint_cache: Dictionary = {}

## Round-10 Fix 2: the driver door used to be a single box in the near-black
## dash material on every face, so the opened door read as a plain black
## slab. The door is now built as a small assembly (body-colour outer skin,
## dark trim inside, framed tinted window) and the paint is sampled from the
## car's own body so the door matches whatever car it belongs to.
static func _body_paint_material(car: Node3D) -> Material:
	# The fleet's GLBs name their body-paint material "Paint_*" (e.g.
	# Paint_Racing_Blue) — trust that first. A per-mesh AABB heuristic is
	# useless here: the whole body is ONE mesh whose 50 surfaces share the
	# same AABB, and an area race picks near-black trim (Arch) instead.
	# Fallback: the largest-vertex-count surface with a saturated colour
	# (paint is vivid; chrome/trim/glass are grey, black or transparent).
	var rig := car.get_node_or_null("CockpitRig")
	# Taxi/special fix: the registry stamps the actual body colour
	# (palette or livery) on the visual holder. Trust it first —
	# sampling surface albedo gave a steel-blue fallback door on
	# textured livery cars (taxi/police/bus/truck) whose paint
	# material carries no colour of its own.
	var meta_stack: Array[Node] = [car]
	while not meta_stack.is_empty():
		var mn: Node = meta_stack.pop_back()
		if mn.is_queued_for_deletion():
			continue
		if mn.has_meta("paint_color"):
			var mc: Color = mn.get_meta("paint_color")
			var mkey := mc.to_html()
			if _paint_cache.has(mkey):
				return _paint_cache[mkey]
			var mpaint := StandardMaterial3D.new()
			mpaint.albedo_color = mc
			mpaint.metallic = 0.0
			mpaint.roughness = 0.34
			mpaint.metallic_specular = 0.55
			mpaint.clearcoat_enabled = true
			mpaint.clearcoat = 1.0
			mpaint.clearcoat_roughness = 0.07
			_paint_cache[mkey] = mpaint
			return mpaint
		for c in mn.get_children():
			meta_stack.append(c)
	var named_col := Color(0, 0, 0, 0)
	var best_col := Color(0.35, 0.42, 0.55) # steel blue-grey fallback
	var best_score := 0.0
	var stack: Array[Node] = [car]
	while stack.size() > 0 and named_col.a <= 0.0:
		var n: Node = stack.pop_back()
		# Polish item 6: apply_fleet_category queue_free()s the previous
		# visual, which stays in the tree until frame end. Sampling it
		# painted the luxury sedan's door champagne-gold (the previous
		# tintable car's livery) instead of the sedan's own blue.
		if n.is_queued_for_deletion():
			continue
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh == null:
				continue
			if rig != null and rig.is_ancestor_of(mi):
				continue
			for s in range(mi.mesh.get_surface_count()):
				var m := mi.get_active_material(s)
				if not (m is StandardMaterial3D):
					continue
				var sm := m as StandardMaterial3D
				var col := sm.albedo_color
				if "paint" in sm.resource_name.to_lower():
					named_col = col if col.a >= 0.9 else Color(0, 0, 0, 0)
					if named_col.a > 0.0:
						break
				if col.a < 0.9 or sm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
					continue
				var mx := maxf(col.r, maxf(col.g, col.b))
				var mn := minf(col.r, minf(col.g, col.b))
				var sat := 0.0 if mx <= 0.001 else (mx - mn) / mx
				if sat < 0.18 or col.get_luminance() < 0.04:
					continue
				var verts := 0
				var arrays := mi.mesh.surface_get_arrays(s)
				if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
					verts = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
				var score := float(verts) * (0.25 + sat)
				if score > best_score:
					best_score = score
					best_col = col
	if named_col.a > 0.0:
		best_col = named_col
	var key := best_col.to_html()
	if _paint_cache.has(key):
		return _paint_cache[key]
	var paint := StandardMaterial3D.new()
	paint.albedo_color = best_col
	paint.metallic = 0.0
	paint.roughness = 0.34
	paint.metallic_specular = 0.55
	paint.clearcoat_enabled = true
	paint.clearcoat = 1.0
	paint.clearcoat_roughness = 0.07
	_paint_cache[key] = paint
	return paint

static func _glass_material() -> Material:
	if _mat_glass == null:
		_mat_glass = StandardMaterial3D.new()
		_mat_glass.albedo_color = Color(0.55, 0.72, 0.82, 0.45)
		_mat_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat_glass.metallic = 0.10
		_mat_glass.roughness = 0.08
	return _mat_glass

static func _add_box(parent: Node3D, nm: String, sz: Vector3, pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = nm
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 45.0
	parent.add_child(mi)
	return mi

static func build_car_cockpit(car: Node3D, spec: Dictionary) -> Dictionary:
	_ensure_mats()
	var old := car.get_node_or_null("CockpitRig")
	if old:
		old.queue_free()

	var rig := Node3D.new()
	rig.name = "CockpitRig"
	car.add_child(rig)

	var col_sz: Vector3 = spec.get("col", Vector3(2.0, 1.5, 4.5))
	var seat: Vector3 = spec.get("seat", Vector3(-0.34, 0.54, 0.05))
	var half_w := col_sz.x * 0.5
	var half_l := col_sz.z * 0.5

	# 1. Driver & Passenger Seats
	var seat_backs: Array[MeshInstance3D] = []
	for sx in [seat.x, -seat.x]:
		var s_grp := Node3D.new()
		s_grp.position = Vector3(sx, seat.y, seat.z)
		rig.add_child(s_grp)
		_add_box(s_grp, "SeatBase", Vector3(0.44, 0.10, 0.46), Vector3(0.0, 0.04, 0.0), _mat_leather)
		seat_backs.append(_add_box(s_grp, "SeatBack", Vector3(0.42, 0.44, 0.10), Vector3(0.0, 0.27, 0.21), _mat_leather, Vector3(-12.0, 0.0, 0.0)))
		seat_backs.append(_add_box(s_grp, "Headrest", Vector3(0.20, 0.14, 0.08), Vector3(0.0, 0.52, 0.25), _mat_leather))
		_add_box(s_grp, "SeatInsert", Vector3(0.30, 0.03, 0.34), Vector3(0.0, 0.10, 0.0), _mat_dash) # FIX WS-E two-tone

	# 2. Dashboard, Infotainment Screen & Center Console + Gear Shifter
	var dash_z := seat.z - 0.58
	var dash_y := seat.y + 0.34
	var dash_w := minf(col_sz.x * 0.72, 1.48)
	_add_box(rig, "Dashboard", Vector3(dash_w, 0.24, 0.34), Vector3(0.0, dash_y, dash_z), _mat_dash)
	_add_box(rig, "DashTrimStrip", Vector3(dash_w * 0.96, 0.035, 0.02), Vector3(0.0, dash_y - 0.02, dash_z + 0.175), _mat_metal)
	_add_box(rig, "CenterConsole", Vector3(0.26, 0.22, 0.62), Vector3(0.0, seat.y + 0.14, seat.z - 0.18), _mat_dash)
	_add_box(rig, "ConsoleTrim", Vector3(0.20, 0.03, 0.50), Vector3(0.0, seat.y + 0.26, seat.z - 0.18), _mat_leather)
	var shifter := _add_box(rig, "GearShifter", Vector3(0.04, 0.18, 0.04), Vector3(0.0, seat.y + 0.30, seat.z - 0.24), _mat_metal, Vector3(12.0, 0.0, 0.0))
	_add_box(rig, "Screen", Vector3(0.30, 0.18, 0.02), Vector3(0.0, dash_y + 0.08, dash_z + 0.175), _mat_screen, Vector3(-10.0, 0.0, 0.0)) # FIX WS-E readable nav screen

	# 3. Steering Wheel Pivot (rotates with steering!)
	var sw_pivot := Node3D.new()
	sw_pivot.name = "SteeringWheelPivot"
	sw_pivot.position = Vector3(seat.x, dash_y + 0.05, dash_z + 0.24)
	sw_pivot.rotation_degrees = Vector3(-22.0, 0.0, 0.0)
	rig.add_child(sw_pivot)
	var torus := TorusMesh.new()
	torus.inner_radius = 0.14
	torus.outer_radius = 0.17
	var sw_rim := MeshInstance3D.new()
	sw_rim.mesh = torus
	sw_rim.material_override = _mat_leather
	sw_rim.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	sw_rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sw_rim.visibility_range_end = 30.0
	sw_pivot.add_child(sw_rim)
	_add_box(sw_pivot, "SpokeH", Vector3(0.28, 0.03, 0.02), Vector3.ZERO, _mat_metal)
	_add_box(sw_pivot, "SpokeV", Vector3(0.03, 0.15, 0.02), Vector3(0.0, -0.07, 0.0), _mat_metal)

	# 4. Instrument Cluster (Speedometer & RPM Needles)
	_add_box(rig, "GaugeCluster", Vector3(0.32, 0.12, 0.03), Vector3(seat.x, dash_y + 0.10, dash_z + 0.16), _mat_gauge_face)
	var spd_needle := _add_box(rig, "SpeedNeedle", Vector3(0.008, 0.06, 0.01), Vector3(seat.x - 0.07, dash_y + 0.10, dash_z + 0.18), _mat_needle)
	var rpm_needle := _add_box(rig, "RPMNeedle", Vector3(0.008, 0.06, 0.01), Vector3(seat.x + 0.07, dash_y + 0.10, dash_z + 0.18), _mat_needle)

	# 5. Pedals in footwell (refs returned: they depress with input)
	var pedal_brake := _add_box(rig, "PedalBrake", Vector3(0.09, 0.10, 0.02), Vector3(seat.x - 0.04, seat.y - 0.18, dash_z + 0.08), _mat_metal, Vector3(-25.0, 0.0, 0.0))
	var pedal_gas := _add_box(rig, "PedalGas", Vector3(0.06, 0.13, 0.02), Vector3(seat.x + 0.10, seat.y - 0.19, dash_z + 0.08), _mat_metal, Vector3(-28.0, 0.0, 0.0))

	# 5b. Phase 3 WS-A cabin completeness (player car only, so the
	# extra ~18 draws exist once): rear bench, door cards both sides,
	# headliner + rear-view mirror + visors, carpet, seat bolsters,
	# dash vents + centre-stack buttons, steering hub, gauge rings.
	_add_box(rig, "RearBenchBase", Vector3(dash_w * 0.92, 0.12, 0.48), Vector3(0.0, seat.y + 0.02, seat.z + 0.78), _mat_leather)
	seat_backs.append(_add_box(rig, "RearBenchBack", Vector3(dash_w * 0.92, 0.52, 0.12), Vector3(0.0, seat.y + 0.30, seat.z + 1.02), _mat_leather, Vector3(-10.0, 0.0, 0.0)))
	_add_box(rig, "Carpet", Vector3(dash_w, 0.03, 1.9), Vector3(0.0, seat.y - 0.34, seat.z + 0.15), _mat_dash)
	_add_box(rig, "Headliner", Vector3(dash_w * 0.98, 0.04, 1.7), Vector3(0.0, seat.y + 0.84, seat.z + 0.30), _mat_leather) # FIX WS-E higher+lighter
	_add_box(rig, "RearViewMirror", Vector3(0.26, 0.08, 0.02), Vector3(0.0, seat.y + 0.74, dash_z + 0.30), _mat_metal)
	for vx in [seat.x, -seat.x]:
		_add_box(rig, "SunVisor", Vector3(0.34, 0.02, 0.16), Vector3(vx, seat.y + 0.82, dash_z + 0.34), _mat_leather, Vector3(18.0, 0.0, 0.0))
		_add_box(rig, "SeatBolsterL", Vector3(0.07, 0.34, 0.09), Vector3(vx - 0.20, seat.y + 0.28, seat.z + 0.20), _mat_leather, Vector3(-12.0, 0.0, 8.0))
		_add_box(rig, "SeatBolsterR", Vector3(0.07, 0.34, 0.09), Vector3(vx + 0.20, seat.y + 0.28, seat.z + 0.20), _mat_leather, Vector3(-12.0, 0.0, -8.0))
	for side in [-1.0, 1.0]:
		_add_box(rig, "DoorCard", Vector3(0.04, 0.42, 1.55), Vector3(side * (half_w - 0.10), seat.y + 0.16, seat.z + 0.28), _mat_dash)
		_add_box(rig, "DoorCardStrip", Vector3(0.02, 0.05, 1.45), Vector3(side * (half_w - 0.13), seat.y + 0.30, seat.z + 0.28), _mat_metal)
	for vent_x in [-dash_w * 0.38, -0.16, 0.16, dash_w * 0.38]:
		_add_box(rig, "DashVent", Vector3(0.09, 0.028, 0.02), Vector3(vent_x, dash_y + 0.07, dash_z + 0.175), _mat_dash)
	_add_box(rig, "CenterStack", Vector3(0.24, 0.16, 0.02), Vector3(0.0, dash_y - 0.10, dash_z + 0.175), _mat_dash)
	_add_box(sw_pivot, "SteeringHub", Vector3(0.10, 0.075, 0.045), Vector3(0.0, 0.0, 0.01), _mat_dash)
	for ring_x in [seat.x - 0.07, seat.x + 0.07]:
		var ring := MeshInstance3D.new()
		ring.name = "GaugeRing"
		var tm := TorusMesh.new()
		tm.inner_radius = 0.036
		tm.outer_radius = 0.044
		ring.mesh = tm
		ring.material_override = _mat_metal
		ring.position = Vector3(ring_x, dash_y + 0.10, dash_z + 0.182)
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.visibility_range_end = 30.0
		rig.add_child(ring)

	# 6. Animated Driver Door Pivot (hinged at front A-pillar)
	# Round-10 Fix 2: a real door assembly instead of one black box — body-
	# colour outer skin, dark trim panel inside, body-colour window frame
	# with a tinted glass pane, and the handle on the outer skin. All parts
	# stay children of the same pivot, so the swing animation is unchanged.
	var door_pivot := Node3D.new()
	door_pivot.name = "DriverDoorPivot"
	door_pivot.position = Vector3(-half_w + 0.04, seat.y + 0.18, seat.z - 0.45)
	rig.add_child(door_pivot)
	var paint := _body_paint_material(car)
	_add_box(door_pivot, "DoorOuterSkin", Vector3(0.03, 0.56, 0.92), Vector3(-0.035, 0.0, 0.46), paint)
	_add_box(door_pivot, "DoorPanel", Vector3(0.03, 0.50, 0.88), Vector3(0.03, 0.0, 0.46), _mat_dash)
	_add_box(door_pivot, "DoorWindowGlass", Vector3(0.02, 0.30, 0.80), Vector3(0.0, 0.44, 0.46), _glass_material())
	_add_box(door_pivot, "DoorWindowFrameTop", Vector3(0.045, 0.05, 0.92), Vector3(0.0, 0.615, 0.46), paint)
	_add_box(door_pivot, "DoorWindowFrameRear", Vector3(0.045, 0.34, 0.05), Vector3(0.0, 0.44, 0.895), paint)
	_add_box(door_pivot, "DoorWindowFrameFront", Vector3(0.045, 0.34, 0.05), Vector3(0.0, 0.44, 0.03), paint)
	_add_box(door_pivot, "DoorHandle", Vector3(0.04, 0.04, 0.14), Vector3(-0.065, 0.16, 0.72), _mat_metal)
	# Polish item 6: break up the flat slab — chrome character line and
	# a dark rocker strip along the lower edge, mirror at the A-pillar.
	_add_box(door_pivot, "DoorChromeLine", Vector3(0.015, 0.025, 0.88), Vector3(-0.055, -0.02, 0.46), _mat_metal)
	_add_box(door_pivot, "DoorRocker", Vector3(0.04, 0.09, 0.92), Vector3(-0.03, -0.26, 0.46), _mat_dash)
	_add_box(door_pivot, "DoorMirror", Vector3(0.05, 0.11, 0.16), Vector3(-0.10, 0.38, 0.04), paint)

	# 7. Front Headlights & Left/Right Blinker Pods
	# Program 5 item 2: pods are inset from the collider corners —
	# at the old corner positions they floated outside the tapered
	# nose/tail of most models and appeared on entry as scrap boxes
	# stuck to the car (screenshot-verified on the luxury sedan and
	# sports coupe). Inset, they read as flush lamp clusters.
	var hl_meshes: Array[MeshInstance3D] = []
	for sx in [-half_w * 0.60, half_w * 0.60]:
		hl_meshes.append(_add_box(rig, "Headlight", Vector3(0.22, 0.10, 0.05), Vector3(sx, 0.62, -half_l + 0.30), _mat_headlight_off))
	var hl_spot := SpotLight3D.new()
	hl_spot.name = "HeadlightSpot"
	hl_spot.position = Vector3(0.0, 0.70, -half_l)
	hl_spot.light_energy = 0.0
	hl_spot.spot_range = 32.0
	hl_spot.spot_angle = 42.0
	# Round 7 (P2): slight downward tilt so the beam's pool lands on the
	# asphalt ahead instead of flying level over it; gentler attenuation
	# so the pool survives to ~20 m (per-mode values are applied by
	# TrafficVehicleV4._apply_headlight_visuals).
	hl_spot.rotation_degrees.x = -3.5
	hl_spot.spot_attenuation = 0.6
	hl_spot.shadow_enabled = false
	hl_spot.visible = false
	rig.add_child(hl_spot)

	# Cabin dome light (round 7, P1): OFF by default (energy 0).
	# TrafficVehicleV4 raises it while the player drives in chase view so
	# the seated driver reads through the dark glass at night/dusk.
	var dome := OmniLight3D.new()
	dome.name = "CabinDomeLight"
	dome.position = Vector3(seat.x, seat.y + 0.72, seat.z + 0.05)
	dome.light_color = Color(1.0, 0.93, 0.80)
	dome.light_energy = 0.0
	dome.omni_range = 1.9 # FIX WS-E whole cabin
	dome.omni_attenuation = 1.2
	dome.shadow_enabled = false
	rig.add_child(dome)

	var left_blinkers: Array[MeshInstance3D] = []
	var right_blinkers: Array[MeshInstance3D] = []
	for bz in [-half_l + 0.30, half_l - 0.30]:
		left_blinkers.append(_add_box(rig, "BlinkL", Vector3(0.12, 0.08, 0.06), Vector3(-half_w * 0.68, 0.58, bz), _mat_blinker_off))
		right_blinkers.append(_add_box(rig, "BlinkR", Vector3(0.12, 0.08, 0.06), Vector3(half_w * 0.68, 0.58, bz), _mat_blinker_off))

	var fx := build_vehicle_fx(car, col_sz)
	return {
		"fx_driver": fx["fx_driver"],
		"tyre_smoke_l": fx["tyre_smoke_l"],
		"tyre_smoke_r": fx["tyre_smoke_r"],
		"exhaust": fx["exhaust"],
		"rig": rig,
		"sw_pivot": sw_pivot,
		"spd_needle": spd_needle,
		"rpm_needle": rpm_needle,
		"shifter": shifter,
		"door_pivot": door_pivot,
		"hl_meshes": hl_meshes,
		"hl_spot": hl_spot,
		"dome_light": dome,
		"left_blinkers": left_blinkers,
		"right_blinkers": right_blinkers,
		"seat_backs": seat_backs,
		"pedal_gas": pedal_gas,
		"pedal_brake": pedal_brake
	}

static func get_horn_stream() -> AudioStreamWAV:
	if _horn_wav != null:
		return _horn_wav
	var rate := 22050
	var samples := int(rate * 0.35)
	var data := PackedByteArray()
	data.resize(samples * 2)
	for i in range(samples):
		var t := float(i) / float(rate)
		var env := minf(t * 25.0, 1.0) * minf((0.35 - t) * 20.0, 1.0)
		var s := (sin(TAU * 410.0 * t) * 0.55 + sin(TAU * 515.0 * t) * 0.45) * 0.35 * env
		var v := clampi(int(s * 32767.0), -32767, 32767)
		data.encode_s16(i * 2, v)
	_horn_wav = AudioStreamWAV.new()
	_horn_wav.format = AudioStreamWAV.FORMAT_16_BITS
	_horn_wav.mix_rate = rate
	_horn_wav.data = data
	return _horn_wav

static func get_radio_stream(station_idx: int) -> AudioStreamWAV:
	if _radio_wavs.is_empty():
		var rate := 22050
		var dur := 2.0
		var samples := int(rate * dur)
		for st in range(2):
			var data := PackedByteArray()
			data.resize(samples * 2)
			var base_freqs := [220.0, 261.63, 293.66, 329.63] if st == 0 else [196.0, 246.94, 293.66, 392.0]
			for i in range(samples):
				var t := float(i) / float(rate)
				var f: float = base_freqs[int(t * 2.0) % base_freqs.size()]
				var beat := 0.5 + 0.5 * sin(TAU * 2.0 * t)
				var s := (sin(TAU * f * t) * 0.5 + sin(TAU * f * 1.5 * t) * 0.25) * 0.16 * beat
				data.encode_s16(i * 2, clampi(int(s * 32767.0), -32767, 32767))
			var wav := AudioStreamWAV.new()
			wav.format = AudioStreamWAV.FORMAT_16_BITS
			wav.mix_rate = rate
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_end = samples
			wav.data = data
			_radio_wavs.append(wav)
	return _radio_wavs[clampi(station_idx, 0, _radio_wavs.size() - 1)]

# ============================================================ Phase 6 WS-B VFX
## Tyre smoke / exhaust / wet-road spray for the player car: pooled
## GPUParticles soft sprites with colour ramps + scale curves (grow
## and fade, no hard spheres, no pop-out), tier-scaled by
## amount_ratio. A small driver node (built with the cockpit, i.e.
## the player car) reads drift/speed/throttle/rain each frame and
## drives emission; nothing allocates per frame. Also exposes
## spawn_tyre_smoke() as a drop-in soft-sprite replacement for the
## legacy CPU-sphere emitter other systems still call.

static var _fx_soft_tex: ImageTexture = null
static var _fx_tyre_pm: ParticleProcessMaterial = null
static var _fx_tyre_pm_wide: ParticleProcessMaterial = null
static var _fx_exhaust_pm: ParticleProcessMaterial = null
static var _fx_tyre_quad: QuadMesh = null
static var _fx_exhaust_quad: QuadMesh = null

static func _fx_soft_texture() -> ImageTexture:
	if _fx_soft_tex != null:
		return _fx_soft_tex
	var s := 96
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261218
	var blobs: Array = []
	for i in range(10):
		blobs.append(Vector3(rng.randf_range(0.28, 0.72),
			rng.randf_range(0.28, 0.72), rng.randf_range(0.14, 0.30)))
	for y in range(s):
		for x in range(s):
			var u := float(x) / float(s - 1) - 0.5
			var v := float(y) / float(s - 1) - 0.5
			var d := Vector2(u, v).length() * 2.0
			var a := clampf(1.0 - d, 0.0, 1.0)
			a = a * a * (3.0 - 2.0 * a)
			var n := 0.0
			for b in blobs:
				var bv := b as Vector3
				n = maxf(n, clampf(1.0 - Vector2(u + 0.5 - bv.x,
					v + 0.5 - bv.y).length() / bv.z, 0.0, 1.0))
			a *= 0.45 + 0.55 * n
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(a, 0.0, 1.0)))
	_fx_soft_tex = ImageTexture.create_from_image(img)
	return _fx_soft_tex

static func _fx_ramp(points: Array) -> GradientTexture1D:
	var g := Gradient.new()
	var offs := PackedFloat32Array()
	var cols := PackedColorArray()
	for pt in points:
		offs.append(float(pt[0])); cols.append(pt[1] as Color)
	g.offsets = offs
	g.colors = cols
	var t := GradientTexture1D.new()
	t.gradient = g
	t.width = 64
	return t

static func _fx_curve(points: Array) -> CurveTexture:
	var c := Curve.new()
	for pt in points:
		c.add_point(Vector2(float(pt[0]), float(pt[1])))
	var t := CurveTexture.new()
	t.curve = c
	t.width = 64
	return t

static func _fx_ensure() -> void:
	if _fx_tyre_pm != null:
		return
	# Tyre smoke: pale grey, billows up/back, thins out. Wet spray
	# reuses it with a whiter pm.color multiplier from the driver.
	_fx_tyre_pm = ParticleProcessMaterial.new()
	_fx_tyre_pm.direction = Vector3(0, 1, 0)
	_fx_tyre_pm.spread = 30.0
	_fx_tyre_pm.initial_velocity_min = 0.9
	_fx_tyre_pm.initial_velocity_max = 2.2
	_fx_tyre_pm.gravity = Vector3(0, 0.55, 0)
	_fx_tyre_pm.damping_min = 1.2
	_fx_tyre_pm.damping_max = 2.2
	_fx_tyre_pm.scale_min = 0.65
	_fx_tyre_pm.scale_max = 1.4
	_fx_tyre_pm.color_ramp = _fx_ramp(
		[[0.0, Color(0.86, 0.87, 0.89, 0.0)],
		 [0.16, Color(0.84, 0.85, 0.88, 0.62)],
		 [0.65, Color(0.80, 0.81, 0.84, 0.30)],
		 [1.0, Color(0.78, 0.79, 0.82, 0.0)]])
	_fx_tyre_pm.scale_curve = _fx_curve(
		[[0.0, 0.45], [0.55, 1.5], [1.0, 2.5]])
	_fx_tyre_pm.angle_min = -180.0
	_fx_tyre_pm.angle_max = 180.0
	_fx_tyre_pm.angular_velocity_min = -70.0
	_fx_tyre_pm.angular_velocity_max = 70.0
	_fx_tyre_pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_fx_tyre_pm.emission_box_extents = Vector3(0.16, 0.10, 0.22)
	# Exhaust vapour: faint, fast-fading, slight blue-grey.
	_fx_exhaust_pm = ParticleProcessMaterial.new()
	_fx_exhaust_pm.direction = Vector3(0, 1, 0)
	_fx_exhaust_pm.spread = 13.0
	_fx_exhaust_pm.initial_velocity_min = 1.6
	_fx_exhaust_pm.initial_velocity_max = 3.0
	_fx_exhaust_pm.gravity = Vector3(0, 0.75, 0)
	_fx_exhaust_pm.damping_min = 1.6
	_fx_exhaust_pm.damping_max = 2.6
	_fx_exhaust_pm.scale_min = 0.6
	_fx_exhaust_pm.scale_max = 1.3
	_fx_exhaust_pm.color_ramp = _fx_ramp(
		[[0.0, Color(0.78, 0.82, 0.88, 0.0)],
		 [0.2, Color(0.76, 0.80, 0.86, 0.30)],
		 [1.0, Color(0.80, 0.83, 0.88, 0.0)]])
	_fx_exhaust_pm.scale_curve = _fx_curve(
		[[0.0, 0.4], [0.6, 1.4], [1.0, 2.2]])
	_fx_exhaust_pm.angle_min = -180.0
	_fx_exhaust_pm.angle_max = 180.0
	_fx_exhaust_pm.angular_velocity_min = -50.0
	_fx_exhaust_pm.angular_velocity_max = 50.0
	_fx_exhaust_pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	_fx_exhaust_pm.emission_sphere_radius = 0.035
	var tyre_mat := StandardMaterial3D.new()
	tyre_mat.albedo_texture = _fx_soft_texture()
	tyre_mat.vertex_color_use_as_albedo = true # particle ramp colour
	tyre_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tyre_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tyre_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	tyre_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	tyre_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_fx_tyre_quad = QuadMesh.new()
	_fx_tyre_quad.size = Vector2(0.72, 0.72)
	_fx_tyre_quad.material = tyre_mat
	_fx_exhaust_quad = QuadMesh.new()
	_fx_exhaust_quad.size = Vector2(0.20, 0.20)
	_fx_exhaust_quad.material = tyre_mat

static func _fx_tier_ratio(car: Node) -> float:
	if car != null and car.is_inside_tree():
		var settings := car.get_tree().get_first_node_in_group("settings")
		if settings != null and "current_level" in settings:
			return [0.32, 0.58, 1.0][clampi(
				int(settings.get("current_level")), 0, 2)]
	return 1.0

static func _fx_emitter(nm: String, amount: int, lifetime: float,
		pm: ParticleProcessMaterial, quad: QuadMesh,
		pos: Vector3, tilt_deg: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = nm
	p.amount = amount
	p.lifetime = lifetime
	p.emitting = false
	p.local_coords = false
	p.process_material = pm
	p.draw_pass_1 = quad
	p.visibility_aabb = AABB(Vector3(-9, -4, -9), Vector3(18, 12, 18))
	p.visibility_range_end = 80.0
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.position = pos
	p.rotation_degrees.x = tilt_deg # +Y axis tilts toward car rear (+Z)
	return p

## Drop-in replacement for the legacy CPU tyre-smoke emitter: one
## soft-sprite emitter across both rear wheels, named "TyreSmoke"
## so existing callers find/control it exactly as before.
static func spawn_tyre_smoke(car: Node3D, strength: float) -> GPUParticles3D:
	_fx_ensure()
	var old := car.get_node_or_null("TyreSmoke")
	if old:
		old.queue_free()
	if _fx_tyre_pm_wide == null:
		_fx_tyre_pm_wide = _fx_tyre_pm.duplicate() as ParticleProcessMaterial
		_fx_tyre_pm_wide.emission_box_extents = Vector3(0.85, 0.10, 0.25)
	var p := _fx_emitter("TyreSmoke", 52, 1.5, _fx_tyre_pm_wide, _fx_tyre_quad,
		Vector3(0, 0.22, 1.55), 38.0)
	p.amount_ratio = _fx_tier_ratio(car) * clampf(strength, 0.2, 1.0)
	car.add_child(p)
	p.emitting = true
	return p

## Per-frame driver for the player car's tyre smoke, exhaust and
## wet-road spray. Built with the cockpit; reads only public car
## state (drift_amount/current_speed/engine_on/throttle) and the
## atmosphere rain blend. Hides the legacy CPU "TyreSmoke" emitter
## if another system spawns it, so smoke never doubles.
class VehicleFXDriver:
	extends Node3D
	var car: Node3D = null
	var tyre_l: GPUParticles3D = null
	var tyre_r: GPUParticles3D = null
	var exhaust: GPUParticles3D = null
	var _tier_ratio: float = 1.0
	var _atm: Node = null
	var _tick: int = 0

	var _hooked: bool = false

	func _ready() -> void:
		_try_hook()

	func _try_hook() -> void:
		_tier_ratio = VehicleInteriorAndFX._fx_tier_ratio(self)
		var settings := get_tree().get_first_node_in_group("settings")
		if settings != null:
			_hooked = true
			if settings.has_signal("quality_changed") \
					and not settings.quality_changed.is_connected(_on_tier):
				settings.quality_changed.connect(_on_tier)

	func _on_tier(level: int) -> void:
		_tier_ratio = [0.32, 0.58, 1.0][clampi(level, 0, 2)]

	func vfx_debug() -> Dictionary:
		return {"tier_ratio": _tier_ratio,
			"tyre_emitting": tyre_l.emitting if tyre_l else false,
			"exhaust_emitting": exhaust.emitting if exhaust else false}

	func _process(_delta: float) -> void:
		if car == null or not is_instance_valid(car):
			return
		_tick += 1
		# Legacy CPU emitter suppression (checked ~4x/s, not per frame).
		if _tick % 15 == 0:
			if not _hooked:
				_try_hook()
			var legacy := car.get_node_or_null("TyreSmoke")
			if legacy != null and legacy is CPUParticles3D:
				(legacy as CPUParticles3D).emitting = false
				(legacy as Node3D).visible = false
			if _atm == null or not is_instance_valid(_atm):
				_atm = get_tree().get_first_node_in_group("atmosphere")
		var speed := 0.0
		if "current_speed" in car:
			speed = absf(float(car.get("current_speed")))
		var drift := 0.0
		if "drift_amount" in car:
			drift = float(car.get("drift_amount"))
		var player := "is_player_controlled" in car \
			and bool(car.get("is_player_controlled"))
		var rain := 0.0
		if _atm != null and "rain_blend" in _atm:
			rain = float(_atm.get("rain_blend"))
		# Tyre smoke: drift slide, or wet-road spray at speed in rain.
		var smoke_k := 0.0
		if player and drift > 0.30 and speed > 6.0:
			smoke_k = clampf(drift, 0.0, 1.0)
		elif player and rain > 0.35 and speed > 9.0:
			smoke_k = clampf(rain * speed / 26.0, 0.0, 0.8)
		var want_smoke := smoke_k > 0.03
		for p in [tyre_l, tyre_r]:
			if p == null:
				continue
			if p.emitting != want_smoke:
				p.emitting = want_smoke
			if want_smoke:
				p.amount_ratio = _tier_ratio * smoke_k
		# Exhaust: engine on + throttle/speed; faint at idle.
		var throttle := 0.0
		if "touch_throttle" in car:
			throttle = absf(float(car.get("touch_throttle")))
		var engine := not ("engine_on" in car) or bool(car.get("engine_on"))
		var want_ex := player and engine
		if exhaust != null:
			if exhaust.emitting != want_ex:
				exhaust.emitting = want_ex
			if want_ex:
				exhaust.amount_ratio = _tier_ratio * clampf(
					0.22 + throttle * 0.65 + speed / 60.0, 0.0, 1.0)

## Build the player-car FX rig (called from build_car_cockpit).
static func build_vehicle_fx(car: Node3D, col_sz: Vector3) -> Dictionary:
	_fx_ensure()
	var old := car.get_node_or_null("VehicleFX")
	if old:
		old.queue_free()
	var driver := VehicleFXDriver.new()
	driver.name = "VehicleFX"
	driver.car = car
	car.add_child(driver)
	var half_w := col_sz.x * 0.5
	var half_l := col_sz.z * 0.5
	var tyre_l := _fx_emitter("TyreSmokeL", 36, 1.5, _fx_tyre_pm,
		_fx_tyre_quad, Vector3(-half_w * 0.82, 0.20, half_l - 0.55), 38.0)
	var tyre_r := _fx_emitter("TyreSmokeR", 36, 1.5, _fx_tyre_pm,
		_fx_tyre_quad, Vector3(half_w * 0.82, 0.20, half_l - 0.55), 38.0)
	var exhaust := _fx_emitter("ExhaustFX", 24, 0.85, _fx_exhaust_pm,
		_fx_exhaust_quad, Vector3(half_w * 0.55, 0.30, half_l - 0.02), 72.0)
	driver.add_child(tyre_l)
	driver.add_child(tyre_r)
	driver.add_child(exhaust)
	driver.tyre_l = tyre_l
	driver.tyre_r = tyre_r
	driver.exhaust = exhaust
	return {"fx_driver": driver, "tyre_smoke_l": tyre_l,
		"tyre_smoke_r": tyre_r, "exhaust": exhaust}
