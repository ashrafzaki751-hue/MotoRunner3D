extends RefCounted
## Program 4 / Phase C — procedural marked police units.
## Zero textures, zero real lights (glow stays OFF): livery is shared-
## material geometry (white body, black doors/hood, blue band, flat
## Label3D POLICE / شرطة markings), the light bar is emissive segments
## plus transparent ground-glow quads (fake light pools). One shared
## unit box / cylinder / quad mesh and one shared material set for
## every unit, so spawning a unit loads nothing and residency is flat.
## Only the flashing red/blue materials are cloned per car (4 small
## materials) so units can strobe out of phase.

var _box_mesh: BoxMesh
var _cyl_mesh: CylinderMesh
var _quad_mesh: QuadMesh
var _cone_mesh: CylinderMesh
var _mats: Dictionary = {}

func _init() -> void:
	_box_mesh = BoxMesh.new()
	_box_mesh.size = Vector3.ONE
	_cyl_mesh = CylinderMesh.new()
	_cyl_mesh.top_radius = 0.5
	_cyl_mesh.bottom_radius = 0.5
	_cyl_mesh.height = 1.0
	_cyl_mesh.radial_segments = 14
	_quad_mesh = QuadMesh.new()
	_quad_mesh.size = Vector2.ONE
	_quad_mesh.orientation = PlaneMesh.FACE_Y
	_cone_mesh = CylinderMesh.new()
	_cone_mesh.top_radius = 0.06
	_cone_mesh.bottom_radius = 0.5
	_cone_mesh.height = 1.0
	_cone_mesh.radial_segments = 12
	_mats["white"] = _mat(Color(0.94, 0.95, 0.97), 0.35)
	_mats["black"] = _mat(Color(0.05, 0.06, 0.09), 0.45)
	_mats["glass"] = _mat(Color(0.07, 0.13, 0.20), 0.15)
	_mats["blue"] = _mat(Color(0.06, 0.22, 0.72), 0.4)
	_mats["tyre"] = _mat(Color(0.04, 0.04, 0.05), 0.9)
	_mats["hub"] = _mat(Color(0.72, 0.74, 0.78), 0.35)
	_mats["chrome"] = _mat(Color(0.55, 0.58, 0.62), 0.3)
	_mats["head"] = _mat(Color(1.0, 0.96, 0.82), 0.3, 1.8)
	_mats["tail"] = _mat(Color(0.85, 0.08, 0.10), 0.3, 1.6)
	_mats["amber"] = _mat(Color(1.0, 0.62, 0.10), 0.3, 1.2)
	_mats["orange"] = _mat(Color(0.95, 0.42, 0.06), 0.7)
	_mats["cone_white"] = _mat(Color(0.95, 0.95, 0.95), 0.7, 0.35)
	_mats["heli"] = _mat(Color(0.10, 0.16, 0.34), 0.45)
	_mats["heli_white"] = _mat(Color(0.92, 0.93, 0.95), 0.4)

func _mat(c: Color, rough: float, emission: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = 0.25 if rough < 0.5 else 0.0
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emission
	return m

func _glow_mat(c: Color, alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(c.r, c.g, c.b, alpha)
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.render_priority = 4
	return m

func _box(parent: Node3D, size: Vector3, pos: Vector3, mat_name: String,
		rot_y: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _box_mesh
	mi.material_override = _mats[mat_name]
	mi.scale = size
	mi.position = pos
	mi.rotation.y = rot_y
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func _cyl(parent: Node3D, radius: float, height: float, pos: Vector3,
		mat_name: String, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _cyl_mesh
	mi.material_override = _mats[mat_name]
	mi.scale = Vector3(radius * 2.0, height, radius * 2.0)
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func _label(parent: Node3D, text: String, pos: Vector3, rot_y: float,
		color: Color, pixel: float = 0.0052) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = 96
	l.pixel_size = pixel
	l.modulate = color
	l.outline_size = 10
	l.outline_modulate = Color(0, 0, 0, 0.9)
	l.position = pos
	l.rotation.y = rot_y
	l.double_sided = false
	parent.add_child(l)
	return l

## Marked pursuit car, forward = -Z. Returns node + strobe materials +
## wheel spin/steer pivots for the driving animation.
func build_car() -> Dictionary:
	var node := Node3D.new()
	node.name = "PolicePursuitCar"
	# Body: white shell, black hood + trunk band, blue side band.
	_box(node, Vector3(1.86, 0.52, 4.5), Vector3(0, 0.58, 0), "white")
	_box(node, Vector3(1.78, 0.16, 1.35), Vector3(0, 0.86, -1.55), "black") # hood
	_box(node, Vector3(1.78, 0.14, 0.95), Vector3(0, 0.86, 1.78), "black") # trunk
	_box(node, Vector3(1.90, 0.20, 4.52), Vector3(0, 0.40, 0), "blue") # band
	_box(node, Vector3(1.92, 0.26, 0.30), Vector3(0, 0.38, -2.28), "black") # bumpers
	_box(node, Vector3(1.92, 0.26, 0.30), Vector3(0, 0.38, 2.28), "black")
	_box(node, Vector3(1.10, 0.22, 0.08), Vector3(0, 0.62, -2.27), "black") # grille
	_box(node, Vector3(0.30, 0.10, 0.04), Vector3(0, 0.50, -2.44), "chrome") # plate
	_box(node, Vector3(0.30, 0.10, 0.04), Vector3(0, 0.50, 2.44), "chrome")
	# Black doors (proud panels) with POLICE lettering + badge disc.
	for sx in [-1.0, 1.0]:
		_box(node, Vector3(0.05, 0.52, 2.15), Vector3(sx * 0.94, 0.64, 0.10), "black")
		_label(node, "POLICE", Vector3(sx * 0.975, 0.66, 0.10),
			sx * PI * 0.5, Color(0.96, 0.97, 1.0))
		_cyl(node, 0.13, 0.03, Vector3(sx * 0.97, 0.64, -0.92), "amber",
			Vector3(0, 0, PI * 0.5))
		_box(node, Vector3(0.06, 0.16, 0.30), Vector3(sx * 1.00, 1.02, -0.72),
			"black") # mirror
	# Cabin: dark glass, white roof + pillars.
	_box(node, Vector3(1.66, 0.52, 2.05), Vector3(0, 1.10, 0.18), "glass")
	_box(node, Vector3(1.72, 0.09, 1.85), Vector3(0, 1.40, 0.18), "white")
	for sx in [-1.0, 1.0]:
		for pz in [-0.78, 1.14]:
			_box(node, Vector3(0.09, 0.52, 0.09), Vector3(sx * 0.82, 1.10, pz),
				"white")
	# Lights.
	for sx in [-1.0, 1.0]:
		_box(node, Vector3(0.44, 0.17, 0.07), Vector3(sx * 0.64, 0.64, -2.26),
			"head")
		_box(node, Vector3(0.46, 0.15, 0.07), Vector3(sx * 0.62, 0.66, 2.26),
			"tail")
		_box(node, Vector3(0.16, 0.10, 0.07), Vector3(sx * 0.90, 0.64, -2.26),
			"amber")
	_label(node, "شرطة", Vector3(0, 0.68, 2.30), 0.0,
		Color(0.35, 0.60, 1.0), 0.0042)
	# Light bar: black base, red/blue emissive segments, clear centre.
	_box(node, Vector3(1.45, 0.08, 0.42), Vector3(0, 1.49, 0.18), "black")
	var red_mat := _mat(Color(1.0, 0.10, 0.10), 0.25, 3.4)
	var blue_mat := _mat(Color(0.15, 0.35, 1.0), 0.25, 0.35)
	for i in range(2):
		var seg := MeshInstance3D.new()
		seg.mesh = _box_mesh
		seg.material_override = red_mat
		seg.scale = Vector3(0.26, 0.17, 0.36)
		seg.position = Vector3(-0.55 + 0.30 * float(i), 1.61, 0.18)
		seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(seg)
		var seg2 := MeshInstance3D.new()
		seg2.mesh = _box_mesh
		seg2.material_override = blue_mat
		seg2.scale = Vector3(0.26, 0.17, 0.36)
		seg2.position = Vector3(0.25 + 0.30 * float(i), 1.61, 0.18)
		seg2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(seg2)
	_box(node, Vector3(0.20, 0.17, 0.36), Vector3(0, 1.61, 0.18), "head")
	# Fake ground light pools (flash with the bar).
	var red_glow := _glow_mat(Color(1.0, 0.12, 0.12), 0.34)
	var blue_glow := _glow_mat(Color(0.18, 0.38, 1.0), 0.05)
	for spec in [[-1.35, red_glow], [1.35, blue_glow]]:
		var q := MeshInstance3D.new()
		q.mesh = _quad_mesh
		q.material_override = spec[1]
		q.scale = Vector3(3.4, 1.0, 5.6)
		q.position = Vector3(float(spec[0]), 0.06, 0)
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(q)
	# Wheels: steer pivot (front) -> spin pivot -> tyre + hubcap.
	var spins: Array = []
	var steers: Array = []
	for sx in [-1.0, 1.0]:
		for wz in [-1.48, 1.48]:
			var steer := Node3D.new()
			steer.position = Vector3(sx * 0.86, 0.35, wz)
			node.add_child(steer)
			var spin := Node3D.new()
			steer.add_child(spin)
			_cyl(spin, 0.35, 0.26, Vector3.ZERO, "tyre", Vector3(0, 0, PI * 0.5))
			_cyl(spin, 0.17, 0.28, Vector3.ZERO, "hub", Vector3(0, 0, PI * 0.5))
			spins.append(spin)
			if wz < 0.0:
				steers.append(steer)
	return {"node": node, "red": red_mat, "blue": blue_mat,
		"red_glow": red_glow, "blue_glow": blue_glow,
		"spins": spins, "steers": steers}

## Traffic cone for roadblocks.
func build_cone(parent: Node3D, pos: Vector3) -> void:
	var holder := Node3D.new()
	holder.position = pos
	parent.add_child(holder)
	_box(holder, Vector3(0.42, 0.05, 0.42), Vector3(0, 0.03, 0), "orange")
	var cone := MeshInstance3D.new()
	cone.mesh = _cone_mesh
	cone.material_override = _mats["orange"]
	cone.scale = Vector3(0.62, 0.72, 0.62)
	cone.position = Vector3(0, 0.41, 0)
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(cone)
	_cyl(holder, 0.20, 0.14, Vector3(0, 0.42, 0), "cone_white")

## Spike strip across a lane: dark mat + steel teeth. Forward = -Z,
## strip runs along local X. Returns the holder node.
func build_spike_strip(length: float) -> Node3D:
	var node := Node3D.new()
	node.name = "SpikeStrip"
	_box(node, Vector3(length, 0.05, 0.55), Vector3(0, 0.04, 0), "black")
	_box(node, Vector3(length, 0.03, 0.10), Vector3(0, 0.07, 0), "amber")
	var teeth := int(length / 0.45)
	for i in range(teeth):
		var x := -length * 0.5 + 0.25 + 0.45 * float(i)
		var tooth := MeshInstance3D.new()
		tooth.mesh = _cone_mesh
		tooth.material_override = _mats["chrome"]
		tooth.scale = Vector3(0.10, 0.20, 0.10)
		tooth.position = Vector3(x, 0.16, 0)
		tooth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(tooth)
	return node

## Police helicopter (5 stars): procedural body, spinning rotor +
## translucent disc, searchlight cone + ground pool (visual only,
## no real light). Cone/pool are positioned by PoliceSystem.
func build_helicopter() -> Dictionary:
	var node := Node3D.new()
	node.name = "PoliceHelicopter"
	_box(node, Vector3(1.9, 1.7, 4.6), Vector3(0, 0, 0), "heli")
	_box(node, Vector3(1.7, 1.1, 1.5), Vector3(0, 0.15, -2.15), "glass")
	_box(node, Vector3(1.94, 0.45, 4.62), Vector3(0, -0.55, 0), "heli_white")
	_box(node, Vector3(0.55, 0.55, 4.4), Vector3(0, 0.35, 4.2), "heli") # tail
	_box(node, Vector3(0.12, 1.15, 0.85), Vector3(0, 0.75, 6.25), "heli_white")
	_box(node, Vector3(1.7, 0.10, 0.55), Vector3(0, 0.55, 6.1), "heli_white")
	for sx in [-1.0, 1.0]:
		_label(node, "POLICE", Vector3(sx * 0.99, 0.05, 0.4),
			sx * PI * 0.5, Color(0.96, 0.97, 1.0), 0.006)
		_box(node, Vector3(0.10, 0.10, 3.6), Vector3(sx * 1.05, -1.55, -0.2),
			"black") # skids
		for sz in [-1.3, 0.9]:
			_box(node, Vector3(0.08, 0.85, 0.08), Vector3(sx * 0.95, -1.12, sz),
				"black")
	_cyl(node, 0.16, 0.55, Vector3(0, 1.05, 0), "black") # mast
	var rotor := Node3D.new()
	rotor.position = Vector3(0, 1.36, 0)
	node.add_child(rotor)
	_box(rotor, Vector3(11.5, 0.05, 0.42), Vector3.ZERO, "black")
	_box(rotor, Vector3(0.42, 0.05, 11.5), Vector3.ZERO, "black")
	var disc := MeshInstance3D.new()
	disc.mesh = _cyl_mesh
	disc.material_override = _glow_mat(Color(0.75, 0.80, 0.88), 0.16)
	disc.scale = Vector3(11.6, 0.03, 11.6)
	disc.position = Vector3(0, 1.34, 0)
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(disc)
	var tail_rotor := Node3D.new()
	tail_rotor.position = Vector3(0.14, 0.75, 6.25)
	node.add_child(tail_rotor)
	_box(tail_rotor, Vector3(0.04, 1.5, 0.16), Vector3.ZERO, "black")
	_box(tail_rotor, Vector3(0.04, 0.16, 1.5), Vector3.ZERO, "black")
	# Searchlight: cone + pool, repositioned every frame by the system.
	var cone_mat := _glow_mat(Color(1.0, 0.97, 0.82), 0.13)
	var cone := MeshInstance3D.new()
	cone.name = "SearchlightCone"
	cone.mesh = _cone_mesh # narrow top (at heli), wide base (at ground)
	cone.material_override = cone_mat
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pool := MeshInstance3D.new()
	pool.name = "SearchlightPool"
	pool.mesh = _quad_mesh
	pool.material_override = _glow_mat(Color(1.0, 0.97, 0.82), 0.30)
	pool.scale = Vector3(9.0, 1.0, 9.0)
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return {"node": node, "rotor": rotor, "tail_rotor": tail_rotor,
		"cone": cone, "pool": pool}
