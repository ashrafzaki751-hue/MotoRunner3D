extends RefCounted
## Phase 2 WS-C shared character body library.
##
## One registry for every realistic body in the game so all spawner
## paths (street peds, interiors, gang/mission/story faction NPCs,
## police officers, living-world events, economy patient) dress from
## the same family instead of each system hard-coding a model:
##
## - CHR-M02 / CHR-C04: existing MakeHuman-derived male bodies on the
##   hero (Ara/Mixamo-name) rig, shared Phase 1 wsb clip library.
## - CHR-F01 Emma / CHR-F02 Laura: real female bodies, CC0 MakeHuman
##   (kblood CharacterCreator generated files, CC0-1.0; see CREDITS).
## - CHR-M03 Gang jacket / CHR-M04 Mission shirt: CC0 MakeHuman males.
##   The four MH bodies share one 53-joint skeleton (morphs change
##   only the mesh) and one retargeted clip library
##   (mh_character_animations.res, all 54 Phase 1 clips).
## - Nathan (incompatible 89-joint rig) is retired from every live
##   spawner; no free photorealistic rigged library exists CC0/CC-BY
##   (WS-A verdict), and no realistic CC0 police uniform body exists:
##   officers are CHR-C04/M02 uniform bodies + in-house cap/vest/
##   POLICE patches on the Ara rig (paid pack = Ashraf's decision).
##
## Material-name outfit API (all bodies): shirt*/trousers*/shoes/
## skin/hair*/eyebrow/eye* — dressers tint by these keys.

const _AnimGraph := preload("res://Scripts/Animation/CharacterAnimGraph.gd")
const _Life := preload("res://Scripts/CityV2/NpcLifeSystem.gd")

const WSB_LIB := "res://Assets/Animations/wsb_character_animations.res"
const MH_LIB := "res://Assets/Animations/mh_character_animations.res"
const MODELS := "res://Character_Integration_Test/Models/"

## kind -> {path, lib, height (rendered metres), gender, own_idle}
const BODIES := {
	"chr_m02": {"path": MODELS + "CHR-M02.glb", "lib": WSB_LIB,
		"height": 1.64, "gender": "male", "own_idle": true},
	"chr_c04": {"path": MODELS + "CHR-C04.glb", "lib": WSB_LIB,
		"height": 1.59, "gender": "male", "own_idle": true},
	"emma": {"path": MODELS + "CHR-F01_Emma.glb", "lib": MH_LIB,
		"height": 1.60, "gender": "female", "own_idle": false},
	"laura": {"path": MODELS + "CHR-F02_Laura.glb", "lib": MH_LIB,
		"height": 1.63, "gender": "female", "own_idle": false},
	"gang": {"path": MODELS + "CHR-M03_Gang.glb", "lib": MH_LIB,
		"height": 1.68, "gender": "male", "own_idle": false},
	"mission": {"path": MODELS + "CHR-M04_Mission.glb", "lib": MH_LIB,
		"height": 1.66, "gender": "male", "own_idle": false},
}

static var _scene_cache: Dictionary = {}
static var _aabb_cache: Dictionary = {}
static var _fabric_tex: ImageTexture = null

static func spec(kind: String) -> Dictionary:
	return BODIES.get(kind, BODIES["chr_m02"])

static func path_of(kind: String) -> String:
	return str(spec(kind)["path"])

static func lib_of(kind: String) -> String:
	return str(spec(kind)["lib"])

static func kind_for_path(path: String) -> String:
	for kind in BODIES:
		if str(BODIES[kind]["path"]) == path:
			return kind
	return ""

static func _scene(path: String) -> PackedScene:
	if not _scene_cache.has(path):
		_scene_cache[path] = load(path)
	return _scene_cache[path]

static func _measure_aabb(root: Node3D) -> AABB:
	var out := AABB()
	var has := false
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		var a := mi.mesh.get_aabb()
		out = a if not has else out.merge(a)
		has = true
	return out if has else AABB(Vector3(-0.3, 0, -0.3), Vector3(0.6, 1.8, 0.6))

## Build a body instance + AnimationPlayer + CharacterAnimGraph.
## Returns {node, anim_player, graph, skeleton, kind} or {} on failure.
## The graph node is added under `parent_for_graph` (must outlive the
## body; usually the NPC root). Body faces +Z natively; rotated PI so
## game forward (-Z) matches, same convention as ped/faction code.
static func build(kind: String, parent_for_graph: Node,
		speed_k: float = 0.80, rotate_y_deg: float = 180.0,
		variety_seed: int = -1, style_override: String = "") -> Dictionary:
	var sp := spec(kind)
	var packed := _scene(str(sp["path"]))
	if packed == null:
		return {}
	var inst := packed.instantiate() as Node3D
	inst.name = "Body_" + kind
	if not _aabb_cache.has(kind):
		_aabb_cache[kind] = _measure_aabb(inst)
	var ab: AABB = _aabb_cache[kind]
	var s := float(sp["height"]) / maxf(ab.size.y, 0.001)
	inst.scale = Vector3.ONE * s
	inst.rotation_degrees.y = rotate_y_deg
	inst.position.y = -ab.position.y * s
	var skeleton: Skeleton3D = null
	var player: AnimationPlayer = null
	for n in inst.find_children("*", "Skeleton3D", true, false):
		skeleton = n as Skeleton3D
		break
	for n in inst.find_children("*", "AnimationPlayer", true, false):
		player = n as AnimationPlayer
		break
	if player == null:
		# MH GLBs ship no clips; graph drives the retarget library.
		player = AnimationPlayer.new()
		player.name = "AnimationPlayer"
		inst.add_child(player)
		player.root_node = player.get_path_to(inst)
	var graph = _AnimGraph.new()
	graph.name = "BodyAnimGraph"
	parent_for_graph.add_child(graph)
	var idle_clip := "Idle" if bool(sp["own_idle"]) else "wsb/Idle_Loop"
	# Integration: NPC graphs opt into WS-D turn-in-place clips, and
	# every built body gets a gait/idle variety assignment (female
	# mocap for Emma/Laura, casual/hurry/sad/... for males, SWAT gait
	# for officers via style_override) instead of one shared walk.
	graph.setup(inst, player, speed_k, idle_clip, "wsb/Walk_Loop",
		str(sp["lib"]), [], true)
	var vseed := variety_seed
	if vseed < 0:
		vseed = int(parent_for_graph.get_instance_id() % 100000) * 31 \
				+ absi(hash(kind)) % 997
	apply_variety(graph, vseed, str(sp.get("gender", "male")),
			style_override)
	for n in inst.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).cast_shadow = \
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return {"node": inst, "anim_player": player, "graph": graph,
		"skeleton": skeleton, "kind": kind}

## WS-D variety on an already-built graph (also used by ped systems
## per spawn). style_override: "swat" (officers), "limp" (injured /
## patient), "carry" (shopper with bags), "drunk" (bar patrons),
## "zombie" (Port Umbra). Empty = seeded personality variety.
static func apply_variety(graph, seed_value: int, gender: String,
		style_override: String = "") -> Dictionary:
	var v: Dictionary = _Life.walk_variety(seed_value, gender)
	match style_override:
		"swat":
			v = {"walk": "wsd/Walk_Swat_Loop", "walk_native": 1.28,
				"run": "wsd/Run_Swat_Loop", "run_native": 2.50,
				"idle": "wsd/Idle_Neutral_Loop", "speed_mul": 1.05,
				"style": "swat"}
		"limp":
			v["walk"] = "wsd/Walk_Limp_Loop"; v["walk_native"] = 1.15
			v["speed_mul"] = 0.62; v["style"] = "limp"
		"carry":
			v["walk"] = "wsd/Walk_Carry_Loop"; v["walk_native"] = 1.03
			v["speed_mul"] = 0.82; v["style"] = "carry"
		"drunk":
			v["walk"] = "wsd/Walk_Drunk_Loop"; v["walk_native"] = 1.88
			v["speed_mul"] = 0.88; v["style"] = "drunk"
		"zombie":
			v = {"walk": "wsd/Walk_Zombie_Loop", "walk_native": 1.52,
				"run": "wsd/Walk_Zombie_Loop", "run_native": 1.52,
				"idle": "wsd/Idle_Zombie_Loop", "speed_mul": 0.80,
				"style": "zombie"}
	if graph != null and graph.has_method("set_walk_variety"):
		graph.set_walk_variety(str(v["walk"]), float(v["walk_native"]),
				str(v["run"]), float(v["run_native"]), str(v["idle"]))
	return v

static func fabric() -> ImageTexture:
	if _fabric_tex == null:
		var img := Image.create(128, 128, false, Image.FORMAT_RGB8)
		for y in 128:
			for x in 128:
				var v := 0.94 + 0.06 * float((x + y) % 2)
				img.set_pixel(x, y, Color(v, v, v))
		_fabric_tex = ImageTexture.create_from_image(img)
	return _fabric_tex

## Outfit/skin/hair tint by material-name keys (shared dresser core).
## top/bottom replace cloth albedo with procedural fabric so the
## colour reads true; skin/hair multiply the photo/grey detail maps.
static func dress(root_node: Node, top: Color, bottom: Color,
		skin: Color, hair: Color, shoe := Color(0.16, 0.15, 0.16)) -> void:
	for n in root_node.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		for surf in range(mi.mesh.get_surface_count()):
			var base := mi.get_surface_override_material(surf)
			if base == null:
				base = mi.mesh.surface_get_material(surf)
			if not (base is StandardMaterial3D):
				continue
			var mname := base.resource_name.to_lower()
			var dup := (base as StandardMaterial3D).duplicate() \
				as StandardMaterial3D
			if _is_top(mname):
				dup.albedo_texture = fabric()
				dup.albedo_color = top
				dup.roughness = 0.88
				if dup.normal_texture != null:
					dup.normal_scale = 0.55
			elif _is_bottom(mname):
				dup.albedo_texture = fabric()
				dup.albedo_color = bottom
				dup.roughness = 0.90
				if dup.normal_texture != null:
					dup.normal_scale = 0.55
			elif _is_shoe(mname):
				dup.albedo_texture = fabric()
				dup.albedo_color = shoe
				dup.roughness = 0.55
			elif "skin" in mname:
				dup.albedo_color = dup.albedo_color * skin
				dup.roughness = 0.58
				dup.metallic_specular = 0.38
			elif "hair" in mname:
				dup.albedo_color = hair
				dup.roughness = 0.48
			elif "eyebrow" in mname or "beard" in mname:
				dup.albedo_color = Color(minf(hair.r, 1.0),
					minf(hair.g, 1.0), minf(hair.b, 1.0))
			else:
				continue
			dup.emission_enabled = false
			mi.set_surface_override_material(surf, dup)

static func _is_top(mname: String) -> bool:
	for k in ["shirt", "uniform", "resort", "fitted", "sleeve",
			"collar", "pocket"]:
		if k in mname:
			return true
	return false

static func _is_bottom(mname: String) -> bool:
	for k in ["trousers", "shorts", "waistband", "stitching", "creases"]:
		if k in mname:
			return true
	return false

static func _is_shoe(mname: String) -> bool:
	for k in ["loafer", "shoes", "boot", "sneaker", "horsebit"]:
		if k in mname:
			return true
	return false

static func find_skeleton(root_node: Node) -> Skeleton3D:
	for n in root_node.find_children("*", "Skeleton3D", true, false):
		return n as Skeleton3D
	return null

static func head_bone(skeleton: Skeleton3D) -> String:
	if skeleton == null:
		return ""
	if skeleton.find_bone("Head") >= 0:
		return "Head"
	for i in range(skeleton.get_bone_count()):
		var bn := skeleton.get_bone_name(i)
		var low := bn.to_lower()
		if "head" in low and "top" not in low and "end" not in low:
			return bn
	return ""

## Bone-attached cap (Ara/MH bone space: +Y up, +Z front — same
## placement as pedestrian/interior caps, screenshot-verified).
static func add_cap(skeleton: Skeleton3D, col: Color,
		node_name := "BodyCap") -> void:
	var hb := head_bone(skeleton)
	if hb == "":
		return
	var attach := BoneAttachment3D.new()
	attach.name = node_name
	attach.bone_name = hb
	skeleton.add_child(attach)
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = col
	cloth.roughness = 0.9
	cloth.metallic_specular = 0.2
	var dome := SphereMesh.new()
	dome.radius = 0.118
	dome.height = 0.236
	dome.radial_segments = 16
	dome.rings = 8
	dome.is_hemisphere = true
	var cap := MeshInstance3D.new()
	cap.name = "CapDome"
	cap.mesh = dome
	cap.material_override = cloth
	cap.position = Vector3(0, 0.112, -0.008)
	cap.scale = Vector3(0.94, 0.78, 1.0)
	cap.rotation.x = -0.10
	cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cap.visibility_range_end = 70.0
	attach.add_child(cap)
	var brim_m := CylinderMesh.new()
	brim_m.top_radius = 0.095
	brim_m.bottom_radius = 0.095
	brim_m.height = 0.012
	brim_m.radial_segments = 16
	var brim := MeshInstance3D.new()
	brim.name = "CapBrim"
	brim.mesh = brim_m
	brim.material_override = cloth
	brim.position = Vector3(0, 0.100, 0.128)
	brim.scale = Vector3(1.0, 1.0, 1.45)
	brim.rotation.x = 0.16
	brim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	brim.visibility_range_end = 70.0
	attach.add_child(brim)

## Bandana variant for gang members (forehead band, gang colour).
static func add_bandana(skeleton: Skeleton3D, col: Color) -> void:
	var hb := head_bone(skeleton)
	if hb == "":
		return
	var attach := BoneAttachment3D.new()
	attach.name = "BodyBandana"
	attach.bone_name = hb
	skeleton.add_child(attach)
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = col
	cloth.roughness = 0.92
	cloth.metallic_specular = 0.2
	var band_m := CylinderMesh.new()
	band_m.top_radius = 0.112
	band_m.bottom_radius = 0.115
	band_m.height = 0.045
	band_m.radial_segments = 16
	var band := MeshInstance3D.new()
	band.name = "Bandana"
	band.mesh = band_m
	band.material_override = cloth
	band.position = Vector3(0, 0.105, -0.004)
	band.scale = Vector3(1.0, 1.0, 1.08)
	band.rotation.x = -0.06
	band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	band.visibility_range_end = 70.0
	attach.add_child(band)

## Police uniform dressing on a CHR body: navy uniform shirt/trousers,
## skin/hair variety, cap + fitted vest + POLICE chest/back patches.
## Vest is a flattened, torso-hugging shell on Spine2 (not a root
## box): follows the animation, reads as body armour at play distance.
static func dress_officer(built: Dictionary, variant: int) -> void:
	var node: Node3D = built["node"]
	var skins := [Color(1.0, 1.0, 1.0), Color(0.92, 0.80, 0.68),
		Color(0.78, 0.60, 0.46), Color(1.12, 1.04, 0.96)]
	var hairs := [Color(0.16, 0.12, 0.10), Color(0.38, 0.24, 0.14),
		Color(0.62, 0.62, 0.64), Color(0.10, 0.09, 0.09)]
	var navy := Color(0.10, 0.16, 0.34) if variant % 2 == 0 \
		else Color(0.13, 0.20, 0.40)
	dress(node, navy, Color(0.09, 0.12, 0.24),
		skins[variant % skins.size()], hairs[variant % hairs.size()],
		Color(0.08, 0.08, 0.09))
	var skeleton: Skeleton3D = built["skeleton"]
	add_cap(skeleton, Color(0.08, 0.12, 0.28), "OfficerCap")
	if skeleton == null or skeleton.find_bone("Spine2") < 0:
		return
	var attach := BoneAttachment3D.new()
	attach.name = "OfficerVest"
	attach.bone_name = "Spine2"
	skeleton.add_child(attach)
	var vest_mat := StandardMaterial3D.new()
	vest_mat.albedo_color = Color(0.07, 0.08, 0.11)
	vest_mat.roughness = 0.72
	vest_mat.metallic_specular = 0.3
	var vest_m := BoxMesh.new()
	vest_m.size = Vector3(0.40, 0.46, 0.27)
	var vest := MeshInstance3D.new()
	vest.name = "Vest"
	vest.mesh = vest_m
	vest.material_override = vest_mat
	vest.position = Vector3(0, -0.06, 0.01)
	vest.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	vest.visibility_range_end = 70.0
	attach.add_child(vest)
	for spec2 in [[0.145, 0.0], [-0.145, PI]]:
		var lbl := Label3D.new()
		lbl.text = "POLICE"
		lbl.font_size = 64
		lbl.pixel_size = 0.0016
		lbl.modulate = Color(0.95, 0.96, 1.0)
		lbl.outline_size = 6
		lbl.outline_modulate = Color(0, 0, 0, 0.7)
		lbl.position = Vector3(0, 0.02, spec2[0])
		lbl.rotation.y = spec2[1]
		lbl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lbl.visibility_range_end = 45.0
		attach.add_child(lbl)
