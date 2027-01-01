extends RefCounted
## Phase 3 (clean program) — DOWNLOADED professional police car:
## "Police Pursuit Saloon" by vinish.dev, CC BY 4.0 (see CREDITS.md),
## dressed with our strobes / POLICE markings / ground-glow pools.
## Original rich saturated livery is kept untouched (Ashraf
## 2026-12-28: no pale/desaturated colours). Procedural car kept as
## load-failure fallback.
## Program 4 / Phase C — procedural marked police units.
## Zero textures, zero real lights (glow stays OFF): livery is shared-
## material geometry (white body, black doors/hood, blue band, flat
## Label3D POLICE /  markings), the light bar is emissive segments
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
var _car_scene: PackedScene = null
var _officer_scene: PackedScene = null

const CAR_PATH := "res://Assets/Vehicles/Cars/vinish_police_pursuit.glb"
# Phase 2 WS-C: Quaternius SWAT retired from foot officers (stylized
# next to the hero). No realistic CC0 police uniform body exists
# (WS-A); officers are CHR uniform bodies + in-house cap/vest/POLICE
# on the Ara rig. Paid realistic pack = Ashraf decision.
const _Bodies := preload("res://Scripts/Animation/CharacterBodies.gd")
const _DriverBuilder := preload("res://Scripts/CityV4/TrafficDriver.gd")
var _unit_counter: int = 0 # Phase 3 WS-B: unit numbers / driver variety
var _officer_variant: int = 0

## Drives a dressed officer's AnimationTree graph from its parent
## NPC's ground speed (the NPC system moves the parent node directly).
## Phase 2 WS-C: CHR uniform body on the shared wsb graph — locomotion
## blend by speed, pistol-aim upper layer while closing in.
class OfficerDriver:
	extends Node3D
	var graph = null
	var pistol: Node3D = null # CARFIX WS-C: visible gun, aim only
	var _last := Vector3.ZERO
	var _started := false
	var _speed := 0.0
	var _aim_w := 0.0
	var _last_hp := -1.0
	var _last_state := -1
	var _idle_t := 0.0
	var _hit_t := 0.0 # SHOOTFIX WS-C visible officer reel on hit
	## One-shot action clips (graph names): shoot/hit/death etc.
	func play_action(clip: String) -> void:
		if graph == null:
			return
		var map := {"Gun_Shoot": "wsb/Pistol_Shoot",
			"HitRecieve": "wsd/Hit_React1", "HitRecieve_2": "wsb/Hit_Head",
			"Death": "wsd/Hit_Knockback", "Wave": "wsd/Wave_Mocap",
			"Kick_Left": "wsb/Punch_Cross", "Kick_Right": "wsb/Punch_Jab",
			"Roll": "wsb/Roll"}
		graph.oneshot_full(map.get(clip, "wsb/" + clip))
	func _process(delta: float) -> void:
		if graph == null or delta <= 0.0:
			return
		var p := global_position
		if _started:
			var v := Vector2(p.x - _last.x, p.z - _last.z).length() / delta
			_speed = lerpf(_speed, v, clampf(delta * 6.0, 0.0, 1.0))
		_last = p
		_started = true
		graph.set_locomotion(Vector2(0.0, _speed))
		# CARFIX WS-C: state-aware upper body. The old driver forced
		# the pistol-aim loop at 0.85 whenever slow, in EVERY state —
		# a patrolling/searching officer stood mid-road pointing an
		# empty hand like a statue. Now: aim only in ATTACK (full
		# weight for ranged shooters, arrest-stance weight when
		# closing on foot, arms pump while sprinting in); patrol /
		# search / flee keep free arms, and a still patrol officer
		# idles with weight shifts instead of freezing.
		var npc := get_parent()
		var state := int(npc.get("ai_state")) if npc != null \
			and "ai_state" in npc else 0
		var ranged := npc != null and npc.has_meta("combat_ranged") \
			and bool(npc.get_meta("combat_ranged"))
		var aim_target := 0.0
		if state == 2: # ATTACK
			if ranged:
				aim_target = 0.85 if _speed < 3.2 else 0.40
			elif _speed < 0.25:
				aim_target = 0.35 # PHASE3 U28 roadblock: ready idle below, not a statue
			elif _speed < 3.0:
				aim_target = 0.60 # arrest stance, final metres
			else:
				aim_target = 0.12 # running in, arms pumping
		_aim_w = move_toward(_aim_w, aim_target, delta * 3.5)
		graph.set_upper_loop("wsb/Pistol_Aim_Neutral", _aim_w)
		if pistol != null and is_instance_valid(pistol):
			pistol.visible = _aim_w > 0.25
		# Still patrol/search: living idle (fold-arms / look-around
		# alternation), never a frozen pointing statue.
		if (state == 0 or state == 2) and _speed < 0.25: # PHASE3 U28 ranged officers too: idle under aim, not statue
			_idle_t += delta
			var clip := "wsd/Idle_FoldArms_Loop" \
				if int(_idle_t / 4.0) % 2 == 0 \
				else "wsd/Idle_Neutral_Loop"
			graph.set_action_loop(clip, 0.75 if state == 0 else 0.45)
		elif state != 3:
			_idle_t = 0.0
			graph.set_action_loop("", 0.0)
		# Hit / knockdown reactions (crime system cannot reach this
		# graph: factory officers have no anim_graph on the NPC).
		if npc != null and "hp" in npc:
			var hp := float(npc.get("hp"))
			if _last_hp >= 0.0 and hp < _last_hp and state != 3:
				play_action("HitRecieve")
				_hit_t = 1.0
			_last_hp = hp
		if state == 3 and _last_state != 3:
			play_action("Death")
			_hit_t = 0.0
		_last_state = state
		# SHOOTFIX WS-C: whole-body reel layered over the clip —
		# the clip alone was unreadable on a distant officer.
		# Lean back + roll + weight dip, decaying over ~0.45 s.
		if _hit_t > 0.0:
			_hit_t = maxf(0.0, _hit_t - delta * 2.2)
			var env := _hit_t * _hit_t
			rotation.x = -0.30 * env
			rotation.z = 0.18 * env
			position.y = -0.06 * env
			if _hit_t <= 0.0:
				rotation.x = 0.0
				rotation.z = 0.0
				position.y = 0.0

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
	# Program 13 WS1: glossy surfaces get automotive clearcoat +
	# stronger specular so procedural dressing matches the fleet.
	m.metallic = 0.30 if rough < 0.5 else 0.0
	m.metallic_specular = 0.65 if rough < 0.5 else 0.35
	if rough < 0.5:
		m.clearcoat_enabled = true
		m.clearcoat = 0.9
		m.clearcoat_roughness = 0.08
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
		color: Color, pixel: float = 0.0032) -> Label3D: # PHASE2 (U19) was 0.0052, lettering wider than the car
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
## Phase 3: vinish.dev "Police Pursuit Saloon" (CC BY 4.0, LOD0 only,
## 164,585 rendered tris, rich white/night-blue livery kept as
## authored — no desaturation, no recolour). Model nose is +Z
## (Wheel_FL z=+1.49, Boot z=-1.91), AABB 2.17w x 1.89h (antenna) x
## 5.05l m, ground y=0. Holder flips it to -Z and scales uniformly
## to 4.60 m long (1.98w, lightbar top ~1.46). Wheels are separate
## named nodes on their axles, re-pivoted for PoliceSystem spin/steer.
func build_car() -> Dictionary:
	if _car_scene == null and ResourceLoader.exists(CAR_PATH):
		_car_scene = load(CAR_PATH)
	if _car_scene == null:
		return _build_car_procedural()
	var node := Node3D.new()
	node.name = "PolicePursuitCar"
	var holder := Node3D.new()
	holder.name = "VinishPolicePursuit"
	holder.rotation.y = PI
	holder.scale = Vector3.ONE * 0.9116 # 5.046 m -> 4.60 m
	holder.position.z = -0.10 # centre the AABB (z -2.63..2.41) on origin
	node.add_child(holder)
	var model := _car_scene.instantiate() as Node3D
	holder.add_child(model)
	var rig := _repivot_wheels(model, holder, [
		["Wheel_FL", Vector3(0.8, 0.345, 1.49), true],
		["Wheel_FR", Vector3(-0.8, 0.345, 1.49), true],
		["Wheel_RL", Vector3(0.8, 0.345, -1.49), false],
		["Wheel_RR", Vector3(-0.8, 0.345, -1.49), false],
	])
	for mi in _all_meshes(model):
		(mi as MeshInstance3D).cast_shadow = \
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rich_gloss(model)
	# Markings over the downloaded livery (the model carries no
	# lettering). Rich saturated blue on the white doors.
	_unit_counter += 1
	for sx in [-1.0, 1.0]:
		_label(node, "POLICE", Vector3(sx * 1.005, 0.72, 0.05),
			sx * PI * 0.5, Color(0.02, 0.20, 0.95))
	_label(node, "UNIT %d" % (100 + _unit_counter), Vector3(0, 0.78, 2.32), 0.0,
		Color(0.05, 0.30, 1.0), 0.0022) # PHASE2 (U19) was 0.0042 huge/clipped
	_label(node, "POLICE", Vector3(0, 0.72, -2.32), PI,
		Color(0.02, 0.20, 0.95), 0.0022) # PHASE2 (U19)
	# PHASE3 U22: declared in-house rear dressing so the chase view
	# does not read near-black blue (downloaded livery untouched).
	var rear_panel := _box(node, Vector3(1.55, 0.34, 0.04),
		Vector3(0, 0.78, 2.30), "white")
	rear_panel.name = "RearWhitePanel"
	_box(node, Vector3(1.55, 0.09, 0.045), Vector3(0, 0.58, 2.30), "blue")
	# Visible uniformed driver at the model's own wheel (steering
	# x=+0.37 model space -> -0.34 after the flip).
	var driver := _DriverBuilder.make_instance(
		_DriverBuilder.car_driver_mesh(_unit_counter % 24), "PoliceDriver")
	driver.position = Vector3(-0.34, 0.50, 0.05)
	driver.scale = Vector3(1.0, 0.82, 1.0)
	node.add_child(driver)
	# Strobing segments seated exactly over the model's own light
	# bar (Em_Cover y 1.54..1.60, z -0.48..-0.22 model space ->
	# y ~1.43, z ~+0.22 after flip/scale/centre).
	var red_mat := _mat(Color(1.0, 0.08, 0.08), 0.25, 3.4)
	var blue_mat := _mat(Color(0.08, 0.30, 1.0), 0.25, 0.35)
	for i in range(2):
		for spec2 in [[red_mat, -0.33 + 0.21 * float(i)],
				[blue_mat, 0.12 + 0.21 * float(i)]]:
			var seg := MeshInstance3D.new()
			seg.mesh = _box_mesh
			seg.material_override = spec2[0]
			seg.scale = Vector3(0.19, 0.09, 0.24) # PHASE3 U22 slim lightbar
			seg.position = Vector3(float(spec2[1]), 1.47, 0.22)
			seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.add_child(seg)
	var red_glow := _glow_mat(Color(1.0, 0.12, 0.12), 0.34)
	var blue_glow := _glow_mat(Color(0.18, 0.38, 1.0), 0.05)
	for spec3 in [[-1.35, red_glow], [1.35, blue_glow]]:
		var q := MeshInstance3D.new()
		q.mesh = _quad_mesh
		q.material_override = spec3[1]
		q.scale = Vector3(2.6, 1.0, 4.6) # Phase 3 WS-B: subtler daytime pool
		q.position = Vector3(float(spec3[0]), 0.06, 0)
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(q)
	return {"node": node, "red": red_mat, "blue": blue_mat,
		"red_glow": red_glow, "blue_glow": blue_glow,
		"spins": rig[0], "steers": rig[1], "downloaded": true}

## Re-pivot named wheel nodes onto steer->spin pivots under holder.
## specs: [node_name, axle_in_model_space, is_front]. The wheel node
## keeps its own rotation (right-side wheels are yawed PI in the GLB);
## only its position is made relative to the axle. Parent chain above
## the wheel (Body / model root) is identity in these GLBs, so model
## space == holder space. Returns [spins, steers].
func _repivot_wheels(model: Node3D, holder: Node3D, specs: Array) -> Array:
	var spins: Array = []
	var steers: Array = []
	for spec in specs:
		var wheel := _find_node(model, str(spec[0]))
		if wheel == null:
			continue
		var axle: Vector3 = spec[1]
		var steer := Node3D.new()
		steer.name = str(spec[0]) + "_Steer"
		steer.position = axle
		holder.add_child(steer)
		var spin := Node3D.new()
		spin.name = str(spec[0]) + "_Spin"
		steer.add_child(spin)
		wheel.get_parent().remove_child(wheel)
		wheel.position -= axle
		spin.add_child(wheel)
		spins.append(spin)
		if bool(spec[2]):
			steers.append(steer)
	return [spins, steers]

func _find_node(n: Node, exact_name: String) -> Node3D:
	if n is Node3D and n.name == exact_name:
		return n as Node3D
	for c in n.get_children():
		var r := _find_node(c, exact_name)
		if r != null:
			return r
	return null

## Phase 3 rich-colour gloss: Godot's glTF import drops the authored
## KHR_materials_clearcoat, leaving the saturated paint flat. Restore
## deep clearcoat gloss on paint/gelcoat/glass surfaces while keeping
## every albedo colour and texture exactly as authored (no
## desaturation, no pale multiply — Ashraf 2026-12-28).
var _rich_mat_cache: Dictionary = {}
func _rich_gloss(model: Node3D) -> void:
	for mi in _all_meshes(model):
		var mesh := (mi as MeshInstance3D).mesh
		if mesh == null:
			continue
		for si in mesh.get_surface_count():
			var src := mesh.surface_get_material(si)
			if not (src is StandardMaterial3D):
				continue
			var mn := src.resource_name.to_lower()
			var is_paint := "paint" in mn or "gelcoat" in mn \
				or "band_" in mn or "line_" in mn
			var is_glass := "glass" in mn and "red" not in mn
			var is_em := mn.begins_with("em_")
			if not (is_paint or is_glass or is_em):
				continue
			var key := str(src.get_rid().get_id())
			if not _rich_mat_cache.has(key):
				var dup := (src as StandardMaterial3D).duplicate() \
					as StandardMaterial3D
				if is_paint:
					dup.metallic = 0.0
					dup.roughness = minf(dup.roughness, 0.32)
					dup.metallic_specular = 0.65
					dup.clearcoat_enabled = true
					dup.clearcoat = 1.0
					dup.clearcoat_roughness = 0.05
				elif is_glass:
					# Slice E: officer driver readable through glass.
					dup.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					dup.albedo_color.a = minf(dup.albedo_color.a, 0.22) # PHASE3 U05/U22
					dup.metallic = 0.12
					dup.roughness = minf(dup.roughness, 0.14)
					dup.metallic_specular = 0.65
					dup.clearcoat_enabled = true
					dup.clearcoat = 0.5
					dup.clearcoat_roughness = 0.08
				elif is_em and dup.emission_enabled:
					dup.emission_energy_multiplier = maxf(
						dup.emission_energy_multiplier, 1.6)
				_rich_mat_cache[key] = dup
			(mi as MeshInstance3D).set_surface_override_material(
				si, _rich_mat_cache[key])

func _find_mesh(n: Node, name_part: String) -> MeshInstance3D:
	if n is MeshInstance3D and n.name.contains(name_part):
		return n as MeshInstance3D
	for c in n.get_children():
		var r := _find_mesh(c, name_part)
		if r != null:
			return r
	return null

func _all_meshes(n: Node) -> Array:
	var out: Array = []
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		out.append_array(_all_meshes(c))
	return out

## Uniformed officer on a realistic CHR body (alternating CHR-C04 /
## CHR-M02 for skin/build variety, navy uniform tint variants, cap +
## vest + POLICE patches in-house). Self-animated via OfficerDriver
## graph; dress_officer swaps it over the faction NPC visual.
func build_officer() -> Dictionary:
	var node := Node3D.new()
	node.name = "PoliceOfficer"
	_officer_variant += 1
	var variant := _officer_variant
	var kind := "chr_c04" if variant % 2 == 0 else "chr_m02"
	# WS-D officers walk/run with the SWAT gait clips.
	var built: Dictionary = _Bodies.build(kind, node, 0.80, 180.0,
			variant * 17 + 3, "swat")
	if built.is_empty():
		return {"node": node, "anim": null, "graph": null,
			"downloaded": false}
	node.add_child(built["node"])
	_Bodies.dress_officer(built, variant)
	# CARFIX WS-C: a real pistol in the right hand (the aim pose
	# pointed empty fingers). Same solved grip basis as WeaponRig
	# (shared Ara rig); OfficerDriver shows it only while aiming,
	# holstered-invisible on patrol.
	var pistol := _build_officer_pistol(built["skeleton"])
	return {"node": node, "anim": built["anim_player"],
		"graph": built["graph"], "skeleton": built["skeleton"],
		"pistol": pistol, "downloaded": true}

## Small procedural service pistol on the RightHand bone, weapon
## space = grip top at origin, barrel -Z (WeaponRig convention).
func _build_officer_pistol(skeleton: Skeleton3D) -> Node3D:
	if skeleton == null or skeleton.find_bone("RightHand") < 0:
		return null
	var attach := BoneAttachment3D.new()
	attach.name = "OfficerPistolAttach"
	attach.bone_name = "RightHand"
	skeleton.add_child(attach)
	var grip := Node3D.new()
	grip.name = "OfficerPistol"
	grip.transform = Transform3D(Basis(
		Vector3(0.997147, -0.074137, 0.014219),
		Vector3(-0.035503, -0.294341, 0.955041),
		Vector3(-0.066618, -0.952820, -0.296134)),
		Vector3(0.0, 0.085, 0.015))
	grip.visible = false
	attach.add_child(grip)
	var dark := _mat(Color(0.16, 0.17, 0.20), 0.45)
	var steel := _mat(Color(0.42, 0.45, 0.50), 0.35)
	_box(grip, Vector3(0.042, 0.052, 0.215), Vector3(0, 0.048, -0.070), "black")
	_box(grip, Vector3(0.036, 0.030, 0.195), Vector3(0, 0.012, -0.062), "black")
	_box(grip, Vector3(0.040, 0.125, 0.052), Vector3(0, -0.052, 0.018), "black")
	_box(grip, Vector3(0.012, 0.034, 0.070), Vector3(0, -0.018, -0.058), "black")
	var sight := _box(grip, Vector3(0.010, 0.026, 0.014),
		Vector3(0, 0.086, -0.165), "black")
	for mi in _all_meshes(grip):
		(mi as MeshInstance3D).material_override = dark
		(mi as MeshInstance3D).visibility_range_end = 60.0
	sight.material_override = steel
	return grip

## Swap an existing foot-officer NPC's visual for the uniform body.
## Keeps the NPC node/AI/hitbox; hides capsule/head; marks the NPC
## body_kind="officer" so crime skeletal LOD never double-builds.
func dress_officer(officer: Node3D) -> bool:
	var built := build_officer()
	if not bool(built.get("downloaded", false)):
		return false
	for mi in _all_meshes(officer):
		(mi as MeshInstance3D).visible = false
	officer.set("body_kind", "officer")
	var driver: Node3D = OfficerDriver.new()
	driver.name = "OfficerAnimDriver"
	driver.set("graph", built["graph"])
	driver.set("pistol", built.get("pistol"))
	driver.add_child(built["node"])
	officer.add_child(driver)
	return true

## Procedural fallback (pre-Item-7 car), forward = -Z.
func _build_car_procedural() -> Dictionary:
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
	_label(node, "POLICE", Vector3(0, 0.68, 2.30), 0.0,
		Color(0.35, 0.60, 1.0), 0.0022) # PHASE2 (U19)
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
		q.scale = Vector3(2.6, 1.0, 4.6) # Phase 3 WS-B: subtler daytime pool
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
	_box(holder, Vector3(0.54, 0.05, 0.54), Vector3(0, 0.03, 0), "orange") # PHASE3 U27
	var cone := MeshInstance3D.new()
	cone.mesh = _cone_mesh
	cone.material_override = _mats["orange"]
	cone.scale = Vector3(0.78, 0.92, 0.78) # PHASE3 U27 readable cones
	cone.position = Vector3(0, 0.50, 0)
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(cone)
	_cyl(holder, 0.25, 0.18, Vector3(0, 0.52, 0), "cone_white")

## Spike strip across a lane: dark mat + steel teeth. Forward = -Z,
## strip runs along local X. Returns the holder node.
func build_spike_strip(length: float) -> Node3D:
	var node := Node3D.new()
	node.name = "SpikeStrip"
	_box(node, Vector3(length, 0.06, 0.72), Vector3(0, 0.04, 0), "black") # PHASE3 U27 wider mat
	_box(node, Vector3(length, 0.03, 0.10), Vector3(0, 0.07, 0.30), "amber")
	_box(node, Vector3(length, 0.03, 0.10), Vector3(0, 0.07, -0.30), "amber")
	var teeth := int(length / 0.45)
	for i in range(teeth):
		var x := -length * 0.5 + 0.25 + 0.45 * float(i)
		var tooth := MeshInstance3D.new()
		tooth.mesh = _cone_mesh
		tooth.material_override = _mats["chrome"]
		tooth.scale = Vector3(0.16, 0.30, 0.16) # PHASE3 U27 steel teeth read at chase distance
		tooth.position = Vector3(x, 0.21, 0)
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

## Phase 3 (clean program) — fire truck. Model: vinish.dev
## "Fire Engine" (CC BY 4.0, see CREDITS.md), LOD0 only, 185,981
## rendered tris, rich fire-red livery kept as authored (no
## desaturation/recolour). Model nose is +Z (cab/Door_L z=+4.8,
## rear wheels z=-3.7), AABB 3.12w (mirrors) x 4.73h (basket
## monitor) x 12.07l m — a full aerial-ladder appliance. Holder
## flips it to game forward -Z and scales to ~7.5 m long; width is
## stretched on X only (0.78 vs 0.62) so the body reads 2.0 m wide
## while wheels stay round in the YZ plane. Six named wheels
## (Wheel_1/2/3_Left/Right) are re-pivoted onto their axles for
## spin. Dressed with red/amber strobes over the model's own cab
## light bar, ground-glow pools and FIRE labels; the water cannon
## is the model's own basket monitor (CrashSystem sprays from it).
const FIRE_TRUCK_PATH := "res://Assets/Vehicles/Cars/vinish_fire_engine.glb"
var _fire_truck_scene: PackedScene = null

func build_fire_truck() -> Dictionary:
	var node := Node3D.new()
	node.name = "FireTruck"
	var spins: Array = []
	if _fire_truck_scene == null and ResourceLoader.exists(FIRE_TRUCK_PATH):
		_fire_truck_scene = load(FIRE_TRUCK_PATH)
	if _fire_truck_scene != null:
		var holder := Node3D.new()
		holder.name = "VinishFireEngine"
		holder.rotation.y = PI
		holder.scale = Vector3(0.78, 0.62, 0.62) # 12.07 m -> 7.48 m
		holder.position.z = 0.42 # centre AABB (z -5.36..6.71) on origin
		node.add_child(holder)
		var model := _fire_truck_scene.instantiate() as Node3D
		holder.add_child(model)
		var rig := _repivot_wheels(model, holder, [
			["Wheel_1_Left", Vector3(1.095, 0.52, 3.7), true],
			["Wheel_1_Right", Vector3(-1.095, 0.52, 3.7), true],
			["Wheel_2_Left", Vector3(1.095, 0.52, -2.35), false],
			["Wheel_2_Right", Vector3(-1.095, 0.52, -2.35), false],
			["Wheel_3_Left", Vector3(1.095, 0.52, -3.7), false],
			["Wheel_3_Right", Vector3(-1.095, 0.52, -3.7), false],
		])
		spins = rig[0]
		for mi in _all_meshes(model):
			(mi as MeshInstance3D).cast_shadow = \
				GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_rich_gloss(model)
	else:
		# Procedural fallback: red box truck with ladder + cannon.
		if not _mats.has("fire_red"):
			_mats["fire_red"] = _mat(Color(0.78, 0.10, 0.08), 0.4)
		_box(node, Vector3(2.3, 1.5, 6.3), Vector3(0, 1.25, 0), "fire_red")
		_box(node, Vector3(2.1, 1.0, 1.5), Vector3(0, 2.35, -2.1), "glass")
		_box(node, Vector3(0.7, 0.22, 4.6), Vector3(0, 2.85, 0.5), "chrome")
		for sx in [-1.0, 1.0]:
			for wz in [-2.0, 1.7]:
				var spin := Node3D.new()
				spin.position = Vector3(sx * 1.05, 0.52, wz)
				node.add_child(spin)
				_cyl(spin, 0.52, 0.34, Vector3.ZERO, "tyre",
					Vector3(0, 0, PI * 0.5))
				spins.append(spin)
	# Livery + strobes over either body. Rich saturated colours.
	for sx in [-1.0, 1.0]:
		_label(node, "FIRE", Vector3(sx * 1.03, 1.38, 0.30),
			sx * PI * 0.5, Color(1.0, 0.85, 0.10), 0.0075)
	_label(node, "FIRE", Vector3(0, 1.25, 3.36), 0.0,
		Color(1.0, 0.85, 0.10), 0.006)
	# Strobes over the model's own cab light bar (Em_Cover
	# y 2.84..2.91, z 4.34..4.66 model space -> y ~1.80, z ~-2.37
	# after flip/scale/centre; fallback truck keeps them on its cab).
	var bar_y := 1.86 if _fire_truck_scene != null else 3.12
	var bar_z := -2.37 if _fire_truck_scene != null else -1.85
	var red_mat := _mat(Color(1.0, 0.08, 0.08), 0.25, 3.6)
	var amber_mat := _mat(Color(1.0, 0.55, 0.05), 0.25, 3.2)
	for i in range(2):
		for spec2 in [[red_mat, -0.52 + 0.30 * float(i)],
				[amber_mat, 0.22 + 0.30 * float(i)]]:
			var seg := MeshInstance3D.new()
			seg.mesh = _box_mesh
			seg.material_override = spec2[0]
			seg.scale = Vector3(0.27, 0.16, 0.30)
			seg.position = Vector3(float(spec2[1]), bar_y, bar_z)
			seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.add_child(seg)
	var red_glow := _glow_mat(Color(1.0, 0.12, 0.12), 0.30)
	var amber_glow := _glow_mat(Color(1.0, 0.62, 0.10), 0.22)
	for spec3 in [[-1.7, red_glow], [1.7, amber_glow]]:
		var q := MeshInstance3D.new()
		q.mesh = _quad_mesh
		q.material_override = spec3[1]
		q.scale = Vector3(3.6, 1.0, 7.6)
		q.position = Vector3(float(spec3[0]), 0.06, 0)
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(q)
	return {"node": node, "red": red_mat, "amber": amber_mat,
		"red_glow": red_glow, "amber_glow": amber_glow,
		"spins": spins, "downloaded": _fire_truck_scene != null}
