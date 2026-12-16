class_name KnockableProps
extends Node3D
## Phase 5 WS-B: knockable street props (cones / crates / bins).
## RigidBody3D physics with a proximity-impulse bridge: the hero and
## traffic vehicles are CharacterBody3D (they do not push rigid
## bodies in Godot), so a moving player/vehicle within reach applies
## a real impulse + torque and the rigid body tumbles, slides and
## settles under physics. Props right themselves after the player
## leaves (or on recycle distance), so the street never stays trashed.
## Shared meshes/materials: 14 props, no textures, ~28 draw calls max
## and only near spawn/intersections where they are placed.

const PROP_COUNT := 14
var _props: Array = [] # {body, home:Vector3, kind, knocked:bool, rest_t}
var _focus: Node3D = null
var _traffic: Node = null
var _prev_focus_pos := Vector3.ZERO
var _focus_vel := Vector3.ZERO
var knocked_count: int = 0
var _check_t := 0.0

static var _meshes: Dictionary = {}
static var _mats: Dictionary = {}

static func _mat(key: String, col: Color, rough: float = 0.8) -> StandardMaterial3D:
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.roughness = rough
		m.metallic_specular = 0.3
		_mats[key] = m
	return _mats[key]

static func _mesh(key: String) -> Mesh:
	if _meshes.has(key):
		return _meshes[key]
	var mesh: Mesh
	match key:
		"cone":
			var cm := CylinderMesh.new()
			cm.top_radius = 0.035; cm.bottom_radius = 0.19; cm.height = 0.62
			cm.radial_segments = 14
			mesh = cm
		"cone_band":
			var cm2 := CylinderMesh.new()
			cm2.top_radius = 0.105; cm2.bottom_radius = 0.14; cm2.height = 0.16
			cm2.radial_segments = 14
			mesh = cm2
		"cone_base":
			var bm := BoxMesh.new(); bm.size = Vector3(0.42, 0.045, 0.42); mesh = bm
		"crate":
			var bm2 := BoxMesh.new(); bm2.size = Vector3(0.58, 0.58, 0.58); mesh = bm2
		"crate_lid":
			var bm3 := BoxMesh.new(); bm3.size = Vector3(0.62, 0.07, 0.62); mesh = bm3
		"bin":
			var cm3 := CylinderMesh.new()
			cm3.top_radius = 0.30; cm3.bottom_radius = 0.25; cm3.height = 0.85
			cm3.radial_segments = 16
			mesh = cm3
		"bin_rim":
			var cm4 := CylinderMesh.new()
			cm4.top_radius = 0.33; cm4.bottom_radius = 0.33; cm4.height = 0.07
			cm4.radial_segments = 16
			mesh = cm4
		_:
			var bm4 := BoxMesh.new(); bm4.size = Vector3.ONE * 0.4; mesh = bm4
	_meshes[key] = mesh
	return mesh

func setup(focus: Node3D, traffic: Node) -> void:
	_focus = focus
	_traffic = traffic
	# Curb/sidewalk-edge placements: spawn avenue (cell 15,8 centre
	# 550,-150; east sidewalk x~561) + the two nearest cross streets.
	# Cones sit at the curb line where a careless driver clips them;
	# crates/bins on the sidewalk where the hero can shoulder them.
	var spots: Array = [
		["cone", Vector3(558.6, 0.24, -196.0)], ["cone", Vector3(558.6, 0.24, -188.0)],
		["cone", Vector3(558.6, 0.24, -180.0)], ["cone", Vector3(558.6, 0.24, -164.0)],
		["cone", Vector3(541.4, 0.24, -172.0)], ["cone", Vector3(541.4, 0.24, -156.0)],
		["crate", Vector3(562.6, 0.24, -186.0)], ["crate", Vector3(563.3, 0.24, -185.2)],
		["bin", Vector3(562.8, 0.24, -168.0)], ["bin", Vector3(537.2, 0.24, -162.0)],
		["crate", Vector3(537.4, 0.24, -188.0)], ["bin", Vector3(562.8, 0.24, -206.0)],
		["cone", Vector3(558.6, 0.24, -214.0)], ["crate", Vector3(562.6, 0.24, -146.0)],
	]
	for i in range(mini(spots.size(), PROP_COUNT)):
		_make_prop(str(spots[i][0]), spots[i][1], i)

func _make_prop(kind: String, home: Vector3, idx: int) -> void:
	var body := RigidBody3D.new()
	body.name = "KnockableProp_%d_%s" % [idx, kind]
	body.mass = 2.2 if kind == "cone" else (7.0 if kind == "crate" else 11.0)
	body.physics_material_override = PhysicsMaterial.new()
	body.physics_material_override.friction = 0.85
	body.physics_material_override.bounce = 0.12
	body.linear_damp = 0.35
	body.angular_damp = 0.6
	body.can_sleep = true
	body.position = home + Vector3(0, 0.45, 0)
	var shape := CollisionShape3D.new()
	match kind:
		"cone":
			var cs := CylinderShape3D.new(); cs.radius = 0.20; cs.height = 0.62
			shape.shape = cs
			_part(body, "cone", _mat("cone_orange", Color(0.92, 0.38, 0.08), 0.65), Vector3.ZERO)
			_part(body, "cone_band", _mat("cone_white", Color(0.94, 0.94, 0.92), 0.5), Vector3(0, -0.02, 0))
			_part(body, "cone_base", _mat("cone_orange", Color(0.92, 0.38, 0.08), 0.65), Vector3(0, -0.30, 0))
		"crate":
			var bs := BoxShape3D.new(); bs.size = Vector3(0.58, 0.58, 0.58)
			shape.shape = bs
			_part(body, "crate", _mat("crate_wood", Color(0.55, 0.38, 0.22), 0.9), Vector3.ZERO)
			_part(body, "crate_lid", _mat("crate_dark", Color(0.40, 0.27, 0.15), 0.9), Vector3(0, 0.31, 0))
		_:
			var cs2 := CylinderShape3D.new(); cs2.radius = 0.30; cs2.height = 0.85
			shape.shape = cs2
			_part(body, "bin", _mat("bin_green", Color(0.16, 0.34, 0.24), 0.55), Vector3.ZERO)
			_part(body, "bin_rim", _mat("bin_dark", Color(0.10, 0.20, 0.15), 0.55), Vector3(0, 0.44, 0))
	body.add_child(shape)
	add_child(body)
	_props.append({"body": body, "home": home, "kind": kind,
		"knocked": false, "rest_t": 0.0, "cd": 0.0})

func _part(body: RigidBody3D, mesh_key: String, mat: Material, pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh(mesh_key)
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 110.0
	body.add_child(mi)

func _physics_process(delta: float) -> void:
	if _focus == null or not is_instance_valid(_focus):
		return
	var fpos := _focus.global_position
	if delta > 0.0 and _prev_focus_pos != Vector3.ZERO:
		var raw := (fpos - _prev_focus_pos) / delta
		if raw.length() < 60.0:
			_focus_vel = _focus_vel.lerp(raw, clampf(8.0 * delta, 0.0, 1.0))
	_prev_focus_pos = fpos
	_check_t -= delta
	if _check_t > 0.0:
		return
	_check_t = 0.08
	# Movers: the player (foot/car/bike via focus anchor) + traffic.
	var movers: Array = [[fpos, _focus_vel]]
	if _traffic != null and is_instance_valid(_traffic) and "_pool" in _traffic:
		for v in _traffic.get("_pool"):
			if is_instance_valid(v) and v.is_active:
				var spd := absf(float(v.get("current_speed"))) if "current_speed" in v else 0.0
				if spd > 1.2:
					var fwd: Vector3 = -v.global_transform.basis.z
					fwd.y = 0.0
					movers.append([v.global_position, fwd.normalized() * spd])
	for p in _props:
		var body: RigidBody3D = p["body"]
		p["cd"] = maxf(0.0, float(p["cd"]) - 0.08)
		var home: Vector3 = p["home"]
		# Right/reset once the player is well away from a knocked prop.
		if bool(p["knocked"]) and fpos.distance_squared_to(home) > 3600.0:
			body.freeze = true
			body.global_transform = Transform3D(Basis.IDENTITY, home + Vector3(0, 0.45, 0))
			body.linear_velocity = Vector3.ZERO
			body.angular_velocity = Vector3.ZERO
			body.freeze = false
			p["knocked"] = false
			continue
		if float(p["cd"]) > 0.0:
			continue
		for m in movers:
			var mpos: Vector3 = m[0]
			var mvel: Vector3 = m[1]
			var mspd := Vector2(mvel.x, mvel.z).length()
			if mspd < 1.6:
				continue
			var to_prop := body.global_position - mpos
			to_prop.y = 0.0
			var reach := 1.55 if mspd > 5.0 else 0.95
			if to_prop.length() < reach:
				var dir := mvel
				dir.y = 0.0
				dir = dir.normalized()
				var power := clampf(mspd * 0.55, 1.6, 9.0)
				body.sleeping = false
				body.apply_central_impulse(dir * power * body.mass * 0.55
					+ Vector3.UP * power * body.mass * 0.16)
				body.apply_torque_impulse(Vector3(dir.z, 0.25, -dir.x)
					* power * body.mass * 0.22)
				if not bool(p["knocked"]):
					knocked_count += 1
				p["knocked"] = true
				p["cd"] = 1.2
				break

func knocked_now() -> int:
	var n := 0
	for p in _props:
		if bool(p["knocked"]):
			n += 1
	return n
