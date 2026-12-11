extends Node3D
## Program 3 / Phase B: procedural low-poly held weapons + fire FX.
## No weapon assets exist in the project (audited), so every weapon is
## built from shared-material primitives in code: zero textures, a few
## KB of buffers, nothing loaded at spawn beyond the meshes themselves.
## The rig attaches to the hero's RightHand bone via BoneAttachment3D;
## it never edits the hero controller. Tracers / impact particles /
## muzzle flash are fixed pools (no per-shot allocation).

const W_FIST := 0
const W_PISTOL := 1
const W_SMG := 2
const W_SHOTGUN := 3
const W_BAT := 4

var _hero: Node3D = null
var _attach: BoneAttachment3D = null
var _models: Dictionary = {} # weapon id -> Node3D
var _current: int = W_FIST
var _muzzle: Marker3D = null
var _flash_mesh: MeshInstance3D = null
var _flash_light: OmniLight3D = null
var _flash_t: float = 0.0
var _tracers: Array = [] # [{node, t}]
var _tracer_idx: int = 0
var _impacts: Array = [] # GPUParticles3D pool
var _impact_idx: int = 0
var _mat_dark: StandardMaterial3D
var _mat_metal: StandardMaterial3D
var _mat_wood: StandardMaterial3D
var _mat_grip: StandardMaterial3D

func setup(p_hero: Node3D) -> void:
	_hero = p_hero
	_mat_dark = _mat(Color(0.08, 0.08, 0.10), 0.55)
	_mat_metal = _mat(Color(0.42, 0.45, 0.50), 0.35)
	_mat_wood = _mat(Color(0.55, 0.36, 0.18), 0.8)
	_mat_grip = _mat(Color(0.16, 0.12, 0.09), 0.9)
	_build_attach()
	_build_fx_pools()
	set_weapon(W_FIST)

func _mat(c: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = 0.25
	return m

func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func _cyl(parent: Node3D, r: float, h: float, pos: Vector3, mat: Material, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 10
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

## Weapon local space: origin at grip, barrel toward -Z, up +Y.
func _build_weapon_model(wid: int) -> Node3D:
	var root := Node3D.new()
	root.name = "WeaponModel_%d" % wid
	match wid:
		W_PISTOL:
			_box(root, Vector3(0.045, 0.055, 0.21), Vector3(0, 0.045, -0.07), _mat_dark) # slide
			_box(root, Vector3(0.04, 0.13, 0.055), Vector3(0, -0.045, 0.015), _mat_grip, Vector3(12, 0, 0)) # grip
			_box(root, Vector3(0.02, 0.03, 0.02), Vector3(0, 0.085, -0.165), _mat_metal) # front sight
			_cyl(root, 0.016, 0.05, Vector3(0, 0.045, -0.19), _mat_metal, Vector3(90, 0, 0))
		W_SMG:
			_box(root, Vector3(0.055, 0.09, 0.42), Vector3(0, 0.03, -0.12), _mat_dark) # receiver
			_cyl(root, 0.018, 0.16, Vector3(0, 0.045, -0.40), _mat_metal, Vector3(90, 0, 0)) # barrel
			_box(root, Vector3(0.04, 0.20, 0.06), Vector3(0, -0.12, -0.10), _mat_dark, Vector3(8, 0, 0)) # mag
			_box(root, Vector3(0.04, 0.12, 0.05), Vector3(0, -0.05, 0.06), _mat_grip, Vector3(14, 0, 0))
			_box(root, Vector3(0.045, 0.07, 0.16), Vector3(0, 0.01, 0.16), _mat_dark) # stock
			_box(root, Vector3(0.02, 0.05, 0.02), Vector3(0, 0.10, -0.30), _mat_metal)
		W_SHOTGUN:
			_cyl(root, 0.026, 0.62, Vector3(0, 0.05, -0.26), _mat_metal, Vector3(90, 0, 0)) # barrel
			_cyl(root, 0.032, 0.20, Vector3(0, 0.005, -0.34), _mat_wood, Vector3(90, 0, 0)) # pump
			_box(root, Vector3(0.055, 0.09, 0.20), Vector3(0, 0.02, 0.06), _mat_dark) # receiver
			_box(root, Vector3(0.05, 0.11, 0.30), Vector3(0, -0.03, 0.28), _mat_wood, Vector3(-8, 0, 0)) # stock
			_box(root, Vector3(0.04, 0.11, 0.05), Vector3(0, -0.06, 0.10), _mat_grip, Vector3(16, 0, 0))
		W_BAT:
			# Tapered bat along -Z from the grip.
			var bat := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.042
			cm.bottom_radius = 0.020
			cm.height = 0.78
			cm.radial_segments = 10
			bat.mesh = cm
			bat.material_override = _mat_wood
			bat.position = Vector3(0, 0.0, -0.36)
			bat.rotation_degrees = Vector3(-90, 0, 0)
			bat.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(bat)
			_cyl(root, 0.024, 0.05, Vector3(0, 0, 0.045), _mat_grip, Vector3(90, 0, 0)) # knob
	return root

func _find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n as Skeleton3D
	for c in n.get_children():
		var r := _find_skeleton(c)
		if r != null:
			return r
	return null

func _build_attach() -> void:
	var skel := _find_skeleton(_hero)
	if skel == null or skel.find_bone("RightHand") < 0:
		# Fallback: hero-root offset so the game still works.
		_attach = null
		var holder := Node3D.new()
		holder.name = "WeaponHolderFallback"
		holder.position = Vector3(0.32, 1.05, -0.15)
		_hero.add_child(holder)
		_fill_models(holder)
		return
	_attach = BoneAttachment3D.new()
	_attach.name = "WeaponBoneAttach"
	_attach.bone_name = "RightHand"
	skel.add_child(_attach)
	# Orientation tuned against the real hero rig in verification shots:
	# hand bone local axes put the grip across the palm, barrel forward
	# when the aim pose raises the arm.
	_attach.rotation_degrees = Vector3(0, 0, 0)
	_fill_models(_attach)

func _fill_models(parent: Node3D) -> void:
	for wid in [W_PISTOL, W_SMG, W_SHOTGUN, W_BAT]:
		var m := _build_weapon_model(wid)
		m.visible = false
		parent.add_child(m)
		_models[wid] = m
	_muzzle = Marker3D.new()
	_muzzle.name = "Muzzle"
	parent.add_child(_muzzle)
	_flash_mesh = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.09
	sm.height = 0.18
	sm.radial_segments = 8
	sm.rings = 4
	_flash_mesh.mesh = sm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(1.0, 0.75, 0.30)
	fm.emission_enabled = true
	fm.emission = Color(1.0, 0.62, 0.18)
	fm.emission_energy_multiplier = 4.0
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_mesh.material_override = fm
	_flash_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash_mesh.visible = false
	parent.add_child(_flash_mesh)
	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(1.0, 0.72, 0.35)
	_flash_light.light_energy = 2.6
	_flash_light.omni_range = 7.0
	_flash_light.shadow_enabled = false
	_flash_light.visible = false
	parent.add_child(_flash_light)

func _build_fx_pools() -> void:
	# Tracers: thin emissive stretched boxes, pooled.
	var tmat := StandardMaterial3D.new()
	tmat.albedo_color = Color(1.0, 0.85, 0.45)
	tmat.emission_enabled = true
	tmat.emission = Color(1.0, 0.78, 0.35)
	tmat.emission_energy_multiplier = 3.0
	tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i in range(14):
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.018, 0.018, 1.0)
		mi.mesh = bm
		mi.material_override = tmat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		mi.top_level = true
		add_child(mi)
		_tracers.append({"node": mi, "t": 0.0})
	# Impact sparks/dust: small one-shot CPU-friendly GPU particles.
	for i in range(5):
		var p := GPUParticles3D.new()
		p.amount = 14
		p.lifetime = 0.45
		p.one_shot = true
		p.explosiveness = 0.92
		p.emitting = false
		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0, 1, 0)
		pm.spread = 55.0
		pm.initial_velocity_min = 1.6
		pm.initial_velocity_max = 4.2
		pm.gravity = Vector3(0, -7.5, 0)
		pm.scale_min = 0.02
		pm.scale_max = 0.05
		pm.color = Color(1.0, 0.80, 0.45)
		p.process_material = pm
		var quad := QuadMesh.new()
		quad.size = Vector2(0.07, 0.07)
		var qm := StandardMaterial3D.new()
		qm.albedo_color = Color(1.0, 0.80, 0.45)
		qm.emission_enabled = true
		qm.emission = Color(1.0, 0.70, 0.30)
		qm.emission_energy_multiplier = 2.0
		qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		quad.material = qm
		p.draw_pass_1 = quad
		p.top_level = true
		add_child(p)
		_impacts.append(p)

func set_weapon(wid: int) -> void:
	_current = wid
	for k in _models.keys():
		(_models[k] as Node3D).visible = (int(k) == wid)
	if _muzzle:
		match wid:
			W_PISTOL: _muzzle.position = Vector3(0, 0.045, -0.22)
			W_SMG: _muzzle.position = Vector3(0, 0.045, -0.50)
			W_SHOTGUN: _muzzle.position = Vector3(0, 0.05, -0.60)
			_: _muzzle.position = Vector3(0, 0, -0.2)

func current_weapon() -> int:
	return _current

func muzzle_world() -> Vector3:
	if _muzzle and is_instance_valid(_muzzle):
		return _muzzle.global_position
	return _hero.global_position + Vector3(0, 1.35, 0)

func play_muzzle_flash() -> void:
	if _flash_mesh == null:
		return
	_flash_mesh.position = _muzzle.position
	_flash_mesh.scale = Vector3.ONE * randf_range(0.8, 1.35)
	_flash_mesh.visible = true
	_flash_light.position = _muzzle.position
	_flash_light.visible = true
	_flash_t = 0.055

func spawn_tracer(from_pos: Vector3, to_pos: Vector3) -> void:
	var slot: Dictionary = _tracers[_tracer_idx % _tracers.size()]
	_tracer_idx += 1
	var mi := slot["node"] as MeshInstance3D
	var d := to_pos - from_pos
	var len := d.length()
	if len < 0.3:
		return
	mi.global_position = from_pos + d * 0.5
	mi.scale = Vector3(1, 1, len)
	mi.look_at(to_pos, Vector3.UP)
	mi.visible = true
	slot["t"] = 0.07

func spawn_impact(pos: Vector3, normal: Vector3) -> void:
	var p := _impacts[_impact_idx % _impacts.size()] as GPUParticles3D
	_impact_idx += 1
	p.global_position = pos + normal * 0.05
	p.restart()
	p.emitting = true

func _process(delta: float) -> void:
	if _flash_t > 0.0:
		_flash_t -= delta
		if _flash_t <= 0.0:
			if _flash_mesh: _flash_mesh.visible = false
			if _flash_light: _flash_light.visible = false
	for slot in _tracers:
		if float(slot["t"]) > 0.0:
			slot["t"] = float(slot["t"]) - delta
			if float(slot["t"]) <= 0.0:
				(slot["node"] as MeshInstance3D).visible = false
