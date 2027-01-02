class_name CarDamageKit
extends RefCounted

## Phase 3 WS-A — progressive visual car damage, in-house.
## Levels: 0 clean, 1 scuffs/dent, 2 crumpled panel + cracked glass +
## tyre puncture option, 3 heavy crumple + hood smoke (fire itself
## stays with CrashSystem's pooled fire/thresholds; this kit only
## dresses the car). Dent = darkened, rough, slightly rotated panel
## patches seated INTO the bodywork at the impact side (never floating
## boxes: patches are embedded 60% and read as deformed metal with
## torn-paint edges), plus a scuff strip. Cracked glass = transparent
## plane with a generated radial crack texture over the windshield.
## Puncture = wheel steer pivot squashed + camber tilt (visual only;
## driving pull is applied by TrafficVehicleV4 via damage_level).
## Only damaged cars pay draws (<=7), visibility_range_end 60 m.

static var _mats: Dictionary = {}
static var _crack_tex: ImageTexture = null

static func _mat(key: String) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	match key:
		"dent":
			m.albedo_color = Color(0.16, 0.16, 0.18)
			m.metallic = 0.55
			m.roughness = 0.62
		"dent_dark":
			m.albedo_color = Color(0.07, 0.07, 0.08)
			m.metallic = 0.4
			m.roughness = 0.78
		"scuff":
			m.albedo_color = Color(0.42, 0.43, 0.45)
			m.metallic = 0.85
			m.roughness = 0.45
		"crack":
			m.albedo_texture = crack_texture()
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.roughness = 0.15
			m.metallic = 0.2
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mats[key] = m
	return m

static func crack_texture() -> ImageTexture:
	if _crack_tex != null:
		return _crack_tex
	var img := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var c := Vector2(128, 118)
	# Radial cracks + concentric arcs, white alpha lines.
	for i in 14:
		var ang := TAU * float(i) / 14.0 + rng.randf_range(-0.15, 0.15)
		var len := rng.randf_range(55.0, 118.0)
		var steps := int(len / 3.0)
		for s in steps:
			var p: Vector2 = c + Vector2(cos(ang), sin(ang)) * (6.0 + s * 3.0)
			p += Vector2(rng.randf_range(-1.5, 1.5), rng.randf_range(-1.5, 1.5))
			if p.x >= 1 and p.x < 255 and p.y >= 1 and p.y < 255:
				img.set_pixel(int(p.x), int(p.y), Color(1, 1, 1, 0.85))
				img.set_pixel(int(p.x) + 1, int(p.y), Color(1, 1, 1, 0.45))
	for ring_r in [26.0, 48.0, 76.0, 104.0]:
		for a in 90:
			var ang := TAU * float(a) / 90.0
			if rng.randf() < 0.25:
				continue
			var p: Vector2 = c + Vector2(cos(ang), sin(ang)) * ring_r
			if p.x >= 1 and p.x < 255 and p.y >= 1 and p.y < 255:
				img.set_pixel(int(p.x), int(p.y), Color(1, 1, 1, 0.55))
	_crack_tex = ImageTexture.create_from_image(img)
	return _crack_tex

static func _patch(parent: Node3D, nm: String, sz: Vector3, pos: Vector3,
		mat_key: String, rot_deg: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = nm
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = _mat(mat_key)
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 60.0
	parent.add_child(mi)
	return mi

## Dress `car` (TrafficVehicleV4 or a normalized holder) at damage
## `level` 1..3. impact_dir = local direction the hit came FROM
## (forward -Z). spec = fleet spec for dimensions. Idempotent per
## level: re-applying rebuilds the damage root.
static func apply_damage_visual(car: Node3D, level: int, impact_dir: Vector3, spec: Dictionary) -> void:
	var old := car.get_node_or_null("CarDamage")
	if old:
		old.queue_free()
	if level <= 0:
		return
	var col: Vector3 = spec.get("col", Vector3(2.0, 1.5, 4.5))
	var seat: Vector3 = spec.get("seat", Vector3(-0.34, 0.54, 0.05))
	var half_w := col.x * 0.5
	var half_l := col.z * 0.5
	var root := Node3D.new()
	root.name = "CarDamage"
	car.add_child(root)
	var side: float = signf(impact_dir.x) if absf(impact_dir.x) > 0.25 else 1.0
	var front_hit := impact_dir.z < 0.1
	# Main crumple at the impact corner, embedded into the body.
	var cz := (-half_l + 0.35) if front_hit else (half_l - 0.35)
	var big := 0.42 + 0.13 * float(level)
	_patch(root, "CrumpleMain", Vector3(0.06, big * 0.45, big),
		Vector3(side * half_w * 0.87, col.y * 0.42, cz), "dent",
		Vector3(2.0 * level, side * 4.0, side * -3.0 * level))
	_patch(root, "CrumpleCore", Vector3(0.05, big * 0.34, big * 0.58),
		Vector3(side * half_w * 0.90, col.y * 0.40, cz + (0.14 if front_hit else -0.14)),
		"dent_dark", Vector3(-4.0, side * -10.0, side * 6.0))
	# Torn-paint scuff streak along the flank.
	_patch(root, "ScuffStreak", Vector3(0.025, 0.06, col.z * (0.26 + 0.08 * level)),
		Vector3(side * half_w * 0.90, col.y * 0.46, cz + (0.9 if front_hit else -0.9)),
		"scuff", Vector3(0, 0, side * 2.0))
	if level >= 2:
		# Bent hood/trunk lip + second dent on the opposite panel edge.
		# Cracked windshield overlay, raked like the glass.
		var crack := MeshInstance3D.new()
		crack.name = "CrackedGlass"
		var qm := QuadMesh.new()
		qm.size = Vector2(col.x * 0.62, col.y * 0.34)
		crack.mesh = qm
		crack.material_override = _mat("crack")
		crack.position = Vector3(0, seat.y + 0.52, seat.z - 0.72)
		crack.rotation_degrees = Vector3(-32.0, 0, 0)
		crack.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		crack.visibility_range_end = 60.0
		root.add_child(crack)
	if level >= 2:
		# Hood smoke (CrashSystem owns actual fire). Slice B: light
		# smoke already at level 2, heavy at 3 -- one solid crash
		# must show smoke, not only three cumulative wrecks.
		var smoke := CPUParticles3D.new()
		smoke.name = "DamageSmoke"
		smoke.amount = 34 if level >= 3 else 26 # PHASE11 crash smoke rear-readable # PHASE3 U26 reads from rear chase
		smoke.lifetime = 2.2
		smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		smoke.emission_sphere_radius = 0.28
		smoke.direction = Vector3(0, 1, 0)
		smoke.spread = 18.0
		smoke.initial_velocity_min = 0.7
		smoke.initial_velocity_max = 1.3
		smoke.gravity = Vector3(0, 0.55, 0)
		smoke.scale_amount_min = 0.14
		smoke.scale_amount_max = 1.20 # PHASE11 # PHASE3 U26
		smoke.color = Color(0.16, 0.16, 0.17, 0.35)
		var sm := SphereMesh.new()
		sm.radius = 0.30
		sm.height = 0.60
		sm.radial_segments = 8
		sm.rings = 4
		var smat := StandardMaterial3D.new()
		smat.albedo_color = Color(0.15, 0.15, 0.16, 0.38) # PHASE3 U26
		smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.material = smat
		smoke.mesh = sm
		smoke.position = Vector3(side * 0.25, col.y * 0.72, -half_l + 0.75)
		smoke.visibility_range_end = 80.0
		root.add_child(smoke)

## Visual puncture: squash + camber one wheel steer pivot.
static func apply_puncture(wheel_steer: Node3D) -> void:
	if wheel_steer == null or not is_instance_valid(wheel_steer):
		return
	wheel_steer.scale = Vector3(1.0, 0.80, 1.0)
	wheel_steer.rotation_degrees.z = 4.0

## Short tyre-smoke puff at the rear wheels for drift evidence/FX.
static func spawn_tyre_smoke(car: Node3D, strength: float) -> void:
	var old := car.get_node_or_null("TyreSmoke")
	if old:
		old.queue_free()
	var p := CPUParticles3D.new()
	p.name = "TyreSmoke"
	p.amount = 26
	p.lifetime = 1.4
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(0.85, 0.12, 0.25)
	p.direction = Vector3(0, 0.35, 1)
	p.spread = 26.0
	p.initial_velocity_min = 0.8
	p.initial_velocity_max = 1.8 * strength
	p.gravity = Vector3(0, 0.35, 0)
	p.scale_amount_min = 0.20
	p.scale_amount_max = 0.55
	var sm := SphereMesh.new()
	sm.radius = 0.26
	sm.height = 0.52
	sm.radial_segments = 8
	sm.rings = 4
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(0.82, 0.82, 0.84, 0.42)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.material = smat
	p.mesh = sm
	# Rear axle approx for a normalized holder / vehicle root.
	p.position = Vector3(0, 0.22, 1.45)
	p.visibility_range_end = 70.0
	car.add_child(p)

## Slice B: one-shot impact sparks + smoke puff at the contact
## point (car-local). In-house particles, same family as the tyre
## smoke / damage smoke above; frees itself after the burst.
static func spawn_impact_fx(car: Node3D, local_pos: Vector3, strength: float) -> void:
	var old := car.get_node_or_null("ImpactFX")
	if old:
		old.free() # immediate: queue_free left name taken, new root became ImpactFX2
	var root := Node3D.new()
	root.name = "ImpactFX"
	root.position = Vector3(local_pos.x, clampf(local_pos.y, 0.25, 1.1), local_pos.z)
	car.add_child(root)
	# Sparks: bright orange points thrown out and down.
	var sparks := CPUParticles3D.new()
	sparks.name = "ImpactSparks"
	sparks.amount = int(58.0 * strength) + 26 # PHASE11 impact FX # PHASE3 U26
	sparks.lifetime = 0.85 # PHASE3 U26
	sparks.one_shot = true
	sparks.explosiveness = 0.92
	sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	sparks.emission_sphere_radius = 0.16
	sparks.direction = Vector3(0, 0.75, 0.45) # bounce back/up, visible from chase cam
	sparks.spread = 62.0
	sparks.initial_velocity_min = 2.2 * strength
	sparks.initial_velocity_max = 6.4 * strength
	sparks.gravity = Vector3(0, -7.5, 0)
	sparks.scale_amount_min = 0.035
	sparks.scale_amount_max = 0.17 # PHASE3 U26
	sparks.color = Color(1.0, 0.62, 0.16, 1.0)
	var sm := SphereMesh.new()
	sm.radius = 0.05
	sm.height = 0.10
	sm.radial_segments = 6
	sm.rings = 3
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(1.0, 0.66, 0.18)
	smat.emission_enabled = true
	smat.emission = Color(1.0, 0.55, 0.10)
	smat.emission_energy_multiplier = 2.4
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.material = smat
	sparks.mesh = sm
	root.add_child(sparks)
	sparks.emitting = true
	# Smoke puff: grey, rises and expands, ~1.6 s.
	var puff := CPUParticles3D.new()
	puff.name = "ImpactSmoke"
	puff.amount = int(22.0 * strength) + 12 # PHASE3 U26
	puff.lifetime = 1.6
	puff.one_shot = true
	puff.explosiveness = 0.85
	puff.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	puff.emission_sphere_radius = 0.30
	puff.direction = Vector3(0, 1, 0)
	puff.spread = 30.0
	puff.initial_velocity_min = 0.7
	puff.initial_velocity_max = 1.6 * strength
	puff.gravity = Vector3(0, 0.7, 0)
	puff.scale_amount_min = 0.22
	puff.scale_amount_max = 1.05 # PHASE3 U26
	puff.color = Color(0.20, 0.20, 0.22, 0.55)
	var pm := SphereMesh.new()
	pm.radius = 0.34
	pm.height = 0.68
	pm.radial_segments = 8
	pm.rings = 4
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.18, 0.18, 0.20, 0.30)
	pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.material = pmat
	puff.mesh = pm
	root.add_child(puff)
	puff.emitting = true
	var tw := car.create_tween()
	tw.tween_interval(2.2)
	tw.tween_callback(root.queue_free)
