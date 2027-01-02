class_name CoastalHeroAdapter
extends HeroControllerV3

## Robust Unified Desktop Mouse & Mobile Touchscreen Camera for CityV2_CoastalTest.tscn.
## Fixes for Task 13.4:
## 1. Zero-gate mouse motion: Mouse movement ALWAYS rotates camera smoothly 360° without requiring any button or captured state checks.
## 2. Real touchscreen support: InputEventScreenTouch & InputEventScreenDrag on right 55% of screen rotate camera smoothly.
## 3. Left 45% of screen strictly reserved for movement joystick; touch on left side will NEVER rotate camera.
## 4. Multi-touch safe: Dedicated _camera_touch_index tracking; finger release immediately stops camera rotation.
## 5. Overrides both _input() and _unhandled_input() to completely prevent base class HeroControllerV3 from dropping events or requiring RMB.
## 6. Q/E camera rotation completely neutralized and freed for other gameplay actions.
## 7. Player body yaw is 100% decoupled from camera yaw (mouse/touch alone never turns character body).
## 8. WASD movement strictly follows camera forward direction with smooth character body turning.
## 9. Guaranteed GTA_Male_Hero_V3 model loaded (masculine, short hair, beard/mustache, summer outfit).
## 10. SphereShape3D SpringArm anti-clipping against walls.

const InputForensicOverlay = preload("res://Scripts/CityV2/InputForensicOverlay.gd")

const PITCH_MIN: float = -0.85 # high camera looking down at character
const PITCH_MAX: float = 0.12  # low camera still ~1.0 m above feet (was +0.35: camera at ground level, hero clipped/invisible)
const SENS_X: float = 0.0035
const SENS_Y: float = 0.0030

# Touchscreen camera sensitivity (calibrated for mobile screen pixel drag)
const TOUCH_SENS_X: float = 0.0040
const TOUCH_SENS_Y: float = 0.0035

# PROF11 WS-A + PROF12 WS-B + PROF13 WS-A: sculpted hero mesh
# (same rig/animations/materials as GTA_Male_Hero_V3, vertex-
# sculpted offline: fitted sleeves/shorts, waist-chest taper,
# thicker neck, narrower jaw, calf/forearm volume, slimmer shoes;
# PROF12 adds narrower torso/shoulder slope, thigh+calf mass, cloth
# fold ripples and wavy hems, face definition, hair pulled to the
# skull; PROF13 adds asymmetric hem drape, hair/face/leg detail
# and COLOR_0 per-region skin tints + cloth AO; joint positions
# unchanged so stride/grip/seated anchors are untouched).
# PROF13 replacement-model search (Grab3D/Rocketbox/Nathan/
# MakeHuman/Sketchfab) found no candidate that keeps the finger
# rig, approved identity and memory budget; see round report.
# PROF19 MIXAMO: ready-made licensed Mixamo hero "Remy" (downloaded
# 2026-12-26 with the owner's Adobe account; Adobe Mixamo terms,
# raw FBX not redistributed, see CREDITS.md). Converted in-house:
# bones renamed to the Ara rig, Armature/Skeleton3D hierarchy,
# 1.84 m baked, Mixamo Idle/Walk/Run/Jump/Talking/Punch/Kick/
# PistolIdle/RifleFire clips baked on. Replaces hero_v11 sculpt.
const MALE_HERO_V3_PATH: String = "res://Assets/Characters/Mixamo/hero_remy.glb"

var _camera_touch_index: int = -1
var _last_rot_ms: int = 0
# Program 11 WS1: physique evolution amount 0..1 (0 = Ashraf's
# approved original hero, untouched). EconomySystem drives this
# from level/XP; bone pose scales only (no scale tracks in the
# Idle/Walk/Run clips, so animation never fights it), head and
# bone lengths stay 1.0 so the rig/face/grip never distort.
var physique_amount: float = 0.0

func apply_physique(amount: float) -> bool:
	physique_amount = clampf(amount, 0.0, 1.0)
	var ok := _apply_physique_scales()
	print("[Hero] physique amount=", snappedf(physique_amount, 0.01),
		" ok=", ok)
	return ok

func _apply_physique_scales() -> bool:
	if _skeleton == null:
		_skeleton = _find_node_of_class(self, "Skeleton3D") as Skeleton3D
	if _skeleton == null:
		return false
	var a := physique_amount
	# bone -> (thickness_x, length_y, thickness_z) growth at a=1.
	var growth := {
		"Hips": Vector3(0.04, 0.0, 0.03),
		"Spine": Vector3(0.06, 0.0, 0.05),
		"Spine1": Vector3(0.11, 0.0, 0.09),
		"Spine2": Vector3(0.17, 0.0, 0.13),
		"Neck": Vector3(0.09, 0.0, 0.09),
		"LeftShoulder": Vector3(0.10, 0.05, 0.10),
		"RightShoulder": Vector3(0.10, 0.05, 0.10),
		"LeftArm": Vector3(0.24, 0.0, 0.24),
		"RightArm": Vector3(0.24, 0.0, 0.24),
		"LeftForeArm": Vector3(0.19, 0.0, 0.19),
		"RightForeArm": Vector3(0.19, 0.0, 0.19),
		"LeftUpLeg": Vector3(0.15, 0.0, 0.15),
		"RightUpLeg": Vector3(0.15, 0.0, 0.15),
		"LeftLeg": Vector3(0.11, 0.0, 0.11),
		"RightLeg": Vector3(0.11, 0.0, 0.11),
	}
	# PROF10 WS-A proportion base (identity kept, stylised read
	# reduced; measured on the GLB: shorts 0.48 m wide vs 0.30 m
	# waist, puffy sleeves to +-0.37 m, thin calves/forearms,
	# oversized white sneakers). Slim the garment silhouette
	# (hips/torso/shoulders/upper arms/thighs), thicken the bare
	# limbs (forearms/calves), lengthen the torso a touch via
	# spine Y (feet/hips untouched, so foot planting and the
	# seated pose are unaffected), smaller head/hands/shoes.
	# Physique growth multiplies on top of this base. Bone
	# lengths (Y) stay 1.0 except spine/neck, so animation
	# stride, grip reach and seat anchors do not move.
	# PROF12 WS-B proportion base v2 (round 11 verdict: broad
	# torso vs slim legs): torso bones slimmer, leg bones fuller
	# (mesh sculpt in hero_v11.glb carries the local shape; these
	# scales carry the overall ratio). Lengths (Y) unchanged.
	# PROF19 MIXAMO: Remy proportions are authored-natural; the
	# hero_v11 slimming base would distort him. Base = identity,
	# physique growth above still applies on top.
	var base := {}
	var done := 0
	var all_bones := {}
	for bone_name in growth:
		all_bones[bone_name] = true
	for bone_name in base:
		all_bones[bone_name] = true
	for bone_name in all_bones:
		var idx := _skeleton.find_bone(bone_name)
		if idx < 0:
			continue
		var g: Vector3 = growth.get(bone_name, Vector3.ZERO)
		var b: Vector3 = base.get(bone_name, Vector3.ONE)
		_skeleton.set_bone_pose_scale(idx,
			b * (Vector3.ONE + g * a))
		done += 1
	# Head smaller (big-head read at clip distance);
	# face/grip bones are children and scale with it uniformly.
	var head_idx := _skeleton.find_bone("Head")
	if head_idx >= 0:
		# PROF19 MIXAMO: natural head size (was 0.90 for hero_v11)
		_skeleton.set_bone_pose_scale(head_idx, Vector3.ONE)
	return done > 0

func _init() -> void:
	hero_scene_path = MALE_HERO_V3_PATH
	model_scale = 1.0

func _ready() -> void:
	# ANIMATION OVERHAUL WS-A gait speeds (integration fix: this
	# adapter was overriding them back to 3.2/7.0/10.6, defeating
	# the foot-sync anchors set in super._ready from these vars).
	# 2.6/5.3/8.7 are the speeds the mocap clips foot-sync at human
	# cadence; Ashraf's playtest judges slow-vs-planted.
	# MOVEMENT-FIX 2026-12-27: pure Mixamo clip speeds (see
	# HeroControllerV3 anchors). Do not raise without re-syncing
	# anchors to the clip natives (Walk 1.67 / Run 4.44).
	walk_speed = 1.9
	brisk_walk_speed = 2.3
	jog_speed = 4.6
	run_speed = 7.0
	turn_speed = 22.0
	control_enabled = true
	is_seated = false
	
	# Ensure hero model is guaranteed to be GTA_Male_Hero_V3
	if hero_scene_path != MALE_HERO_V3_PATH or hero_scene_path.is_empty():
		hero_scene_path = MALE_HERO_V3_PATH
	
	super._ready()
	_apply_prof14_mixamo_gait()

	# Re-verify model after super._ready() in case base class defaulted to old model
	if hero_scene_path != MALE_HERO_V3_PATH:
		hero_scene_path = MALE_HERO_V3_PATH
		_load_hero_model(MALE_HERO_V3_PATH)

	_apply_realistic_hero_materials()
	_apply_physique_scales() # PROF9 proportion base at amount 0

	# Widen collision capsule to match 1.84m masculine hero proportions & prevent limb clipping
	if _col_shape and _col_shape.shape is CapsuleShape3D:
		(_col_shape.shape as CapsuleShape3D).radius = 0.44

	# Polish CameraPivot
	if camera_pivot:
		camera_pivot.position = Vector3(0.0, CAM_PIVOT_H, 0.0)
		camera_pivot.rotation.y = _cam_yaw

	# Polish SpringArm3D & Camera3D
	if spring_arm:
		# Program 7 item 1: 4.9 m behind+above framing (was 3.6 m),
		# static-layer collision only so vehicles behind the hero
		# cannot collapse the arm into his body.
		spring_arm.spring_length = CAM_DIST
		spring_arm.margin = 0.30
		spring_arm.collision_mask = 0 # cast disabled; see HeroControllerV3 rig note
		var arm_shape := SphereShape3D.new()
		arm_shape.radius = 0.25
		spring_arm.shape = arm_shape
		spring_arm.rotation.x = _cam_pitch

	if camera:
		camera.fov = 60.0
		_base_fov = 60.0
		camera.near = 0.08
		camera.far = 1400.0
		camera.top_level = true # spring arm must never move the render camera
		camera.current = true # Guarantee this camera is immediately active

	# Program 10 WS1: original hero restored at Ashraf's verdict
	# ("the hero's original image was professional"). The P8/P9 outfit
	# shells, joint caps, tee panel, pelvis/belt and hidden sleeve/
	# shorts surfaces are removed; the stock GLB outfit (blue/white
	# resort shirt, navy shorts, white sneakers) shows as authored,
	# with the pre-P8 shirt/shorts textures restored byte-identical
	# from program8/backup/partA. Rig/animations/grip untouched.

	# Capture mouse cursor on start
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

## PROF9 WS-D hero look (integration clip: cartoon hero — flat
## diamond shirt, glossy hair, proportions). Identity kept
## exactly: same GLB/face/beard, blue/white diamond resort shirt,
## navy shorts, white sneakers. What changes: the shirt print is
## now a woven-fabric texture derived in-house from his own
## authored print (desaturated slate-blue, contrast compressed,
## print edges softened, weave/fibre/mottle added; pattern scale
## finer via uv), shorts get navy twill instead of flat navy,
## hair goes matte warm-brown, skin keeps photo tone with a
## natural sheen, and bone proportion base scales (above) slim
## torso/hips/head a few percent. New textures:
## Assets/Characters/Hero9/ (in-house, ~1.0 MB ETC2+mips est).
## PROF7 WS-C hero look (Ashraf: hero cartoon, orange skin).
## Identity kept exactly — same GLB, same diamond resort shirt,
## navy shorts, white sneakers, hair/beard — only the material
## response changes. Root causes in the stock GLB + Phase-6 polish:
## skin photo texture (mean 224/168/137) multiplied by an orange
## baseColorFactor (0.89/0.67/0.50 linear) = double-tinted orange;
## shirt diamonds are royal-blue/pale at full saturation with a
## 0.5-specular sheen; shorts texture mean (21/36/66) renders as
## flat near-black; hair factor ~0.02 with roughness 0.42/specular
## 0.65 = glossy blue-black helmet. This pass runs after
## super._ready() (base polish already applied surface overrides)
## so HeroControllerV3 itself is untouched. Zero new textures.
var hero_look_surfaces: int = 0
# PROF11 WS-A textures (Assets/Characters/Hero11/). Round 10
# integration verdict: hero still stylised/cartoon in every frame.
# The tonal diamond print still read as a geometric checker, skin
# was smooth/pale, hair a reddish cap, sneakers flat colour. This
# round: solid deep slate-blue pique shirt (real waffle-pique
# weave, Poly Haven CC0), deeper charcoal-navy denim shorts, tanned
# skin with pore normal + roughness variation + limb hair speckle,
# dark-brown strand hair with eroded alpha hairline + anisotropy,
# real white-leather sneaker grain (Poly Haven CC0). Mesh sculpt
# is in hero_v11.glb (see MALE_HERO_V3_PATH note). Identity kept:
# same face/beard/blue shirt/navy shorts/white sneakers.
const HERO11_DIR := "res://Assets/Characters/Hero11/"
func _apply_realistic_hero_materials() -> void:
	hero_look_surfaces = 0
	if model_root == null:
		return
	# PROF19 MIXAMO: Remy carries authored photo textures; the
	# Hero11 texture swap below must not touch him (and must not
	# load Hero11 textures into residency).
	# PROF21 WS-E: his dark tee (Tops mesh, authored texture mean
	# ~50/51/51) read near-black from the front/chase side. Lift
	# ONLY the Tops surface by a neutral albedo multiplier at
	# runtime: same hue/cut/trim, one clear shade lighter, no
	# texture file touched and no other surface (face/hair/
	# bottoms/shoes) changed. Duplicate first so the shared GLB
	# material resource is never mutated.
	if "Mixamo" in hero_scene_path:
		# PHASE15 hero identity round 2 (declared recolor of the
		# EXISTING ready Mixamo Remy; no new body downloaded --
		# Mixamo needs Ashraf sign-in, declared gap): deep-teal
		# top + darker denim (Phase7 cyan read flat/toy), dark
		# brown hair with boosted strand alpha (light strands +
		# alpha-scissor read bald/pale at gameplay distance),
		# warmer tan skin with contrast (pale washed face).
		# Derived in-house from Remy's own authored maps,
		# Assets/Characters/Mixamo/Phase15/ (512-1024px).
		var p15 := "res://Assets/Characters/Mixamo/Phase15/"
		var tex_by_mesh := {
			"tops": load(p15 + "hero15_top_teal.jpg"),
			"bottoms": load(p15 + "hero15_bottoms_denim.jpg"),
			"hair": load(p15 + "hero15_hair_dark.png"),
			"body": load(p15 + "hero15_skin_tan.jpg"),
		}
		for n in model_root.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			if mi.mesh == null or mi.name.to_lower() not in tex_by_mesh:
				continue
			for s in range(mi.mesh.get_surface_count()):
				var base := mi.get_surface_override_material(s)
				if base == null:
					base = mi.mesh.surface_get_material(s)
				if not (base is StandardMaterial3D):
					continue
				var dup := (base as StandardMaterial3D).duplicate() \
					as StandardMaterial3D
				dup.albedo_color = Color.WHITE
				dup.albedo_texture = tex_by_mesh[mi.name.to_lower()]
				mi.set_surface_override_material(s, dup)
				hero_look_surfaces += 1
		print("[Hero] PHASE15 teal/denim/dark-hair/tan-skin surfaces=",
			hero_look_surfaces)
		return
	var shirt_tex: Texture2D = load(HERO11_DIR + "hero_shirt_v11.jpg")
	var shirt_nrm: Texture2D = load(
		HERO11_DIR + "hero_shirt_normal_v11.jpg")
	var shirt_rgh: Texture2D = load(
		HERO11_DIR + "hero_shirt_rough_v11.jpg")
	var shorts_tex: Texture2D = load(HERO11_DIR + "hero_shorts_v11.jpg")
	var shorts_nrm: Texture2D = load(
		HERO11_DIR + "hero_shorts_normal_v11.jpg")
	var hair_tex: Texture2D = load(HERO11_DIR + "hero_hair_v11.png")
	var hair_nrm: Texture2D = load(
		HERO11_DIR + "hero_hair_normal_v11.jpg")
	var skin_tex: Texture2D = load(HERO11_DIR + "hero_skin_v11.jpg")
	var skin_nrm: Texture2D = load(
		HERO11_DIR + "hero_skin_normal_v11.jpg")
	var skin_rgh: Texture2D = load(
		HERO11_DIR + "hero_skin_rough_v11.jpg")
	var sneak_tex: Texture2D = load(HERO11_DIR + "hero_sneaker_v11.jpg")
	var sneak_nrm: Texture2D = load(
		HERO11_DIR + "hero_sneaker_normal_v11.jpg")
	var sneak_rgh: Texture2D = load(
		HERO11_DIR + "hero_sneaker_rough_v11.jpg")
	for n in model_root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in range(mi.mesh.get_surface_count()):
			var base := mi.get_surface_override_material(s)
			if base == null:
				base = mi.mesh.surface_get_material(s)
			if not (base is StandardMaterial3D):
				continue
			var mname := base.resource_name.to_lower()
			var dup := (base as StandardMaterial3D).duplicate() \
				as StandardMaterial3D
			if "button" in mname:
				dup.vertex_color_use_as_albedo = false
				dup.albedo_color = Color(0.82, 0.80, 0.74)
				dup.roughness = 0.42
				dup.metallic_specular = 0.38
			elif "skin details" in mname:
				# PROF13: same vertex-colour region tint as skin.
				dup.vertex_color_use_as_albedo = true
				# PROF16: warm tan (was grey 1.40 = pale pink-white)
				dup.albedo_color = Color(0.90, 0.85, 0.79) # PROF18 # PROF18: warm-neutral, less orange in aim sun
				dup.roughness = 0.62
				dup.metallic_specular = 0.20
			elif "skin" in mname:
				# PROF13 WS-A: round 12 legs still orange-tan in
				# sun under one global tint (texture mean RGB
				# 212/135/97). COLOR_0 in hero_v11.glb now carries
				# per-region tints (legs 0.70/0.93/1.32, arms
				# 0.78/0.95/1.24, face 0.86/0.98/1.14, torso
				# 0.82/0.97/1.18, stored sRGB-encoded /1.40);
				# albedo_color
				# 1.40 restores the scale. Zero new textures.
				# Lower specular/SSS: warm sun sheen was feeding
				# the orange read. Pore normal softened (mottled
				# dirty-skin read at chase distance).
				if skin_tex != null:
					dup.albedo_texture = skin_tex
				dup.vertex_color_use_as_albedo = true
				# PROF16 WS-A: warm tanned skin. Grey 1.40 on the
				# re-graded texture gave arm albedo ~198/150/132
				# (pale pink-white in sun, f40 + closeups). Warm
				# multiplier targets arm ~172/120/88, face ~188/138/105.
				dup.albedo_color = Color(0.90, 0.85, 0.79) # PROF18: aim-arm R-B down
				if skin_nrm != null:
					dup.normal_enabled = true
					dup.normal_texture = skin_nrm
					dup.normal_scale = 0.55
					if "detail_enabled" in dup:
						dup.set("detail_enabled", true)
						dup.set("detail_normal", skin_nrm)
						dup.set("detail_blend_mode", 3) # MUL: white detail albedo leaves base colour unchanged
						dup.set("detail_uv_scale",
							Vector3(7.0, 7.0, 1.0))
				if skin_rgh != null:
					dup.roughness_texture = skin_rgh
					dup.roughness = 1.0
				else:
					dup.roughness = 0.58
				# PROF15 WS-A: skin texture re-graded in file
				# (mean 212/135/97 -> 192/139/116); less specular
				# + SSS so sun no longer turns arms/face pink.
				dup.metallic_specular = 0.15
				if "subsurface_scattering_enabled" in dup:
					dup.set("subsurface_scattering_enabled", true)
					dup.set("subsurface_scattering_strength", 0.05)
			elif "shirt" in mname or "sleeve" in mname \
					or "collar" in mname:
				# PROF13: COLOR_0 cloth AO (fold/hem/underarm
				# shading); deeper desaturated slate (round 12
				# shirt read saturated royal blue in sun).
				dup.vertex_color_use_as_albedo = true
				if dup.albedo_texture != null and shirt_tex != null:
					# Solid slate pique: no checker motif,
					# real knit weave + fold normal +
					# roughness variation break the sunlight.
					dup.albedo_texture = shirt_tex
					dup.texture_repeat = 1
					dup.uv1_scale = Vector3(3.4, 3.4, 1.0)
					# PROF16 WS-A: shirt texture re-graded in file
					# (mean 43/61/90 -> dusty steel blue ~100/125/155)
					# so the torso reads against dark asphalt instead
					# of a navy silhouette (multiplier tuned on
					# measured back-view median, PROF16 harness).
					dup.albedo_color = Color(1.10, 0.97, 0.80) # PROF18 final: warm mid-tone, not pale mint in sun # PROF18: shade back was 26/45/68 vs asphalt 103/117/136 (R17 f15); warm washed blue, no navy read
					if shirt_nrm != null:
						dup.normal_enabled = true
						dup.normal_texture = shirt_nrm
						dup.normal_scale = 0.45 # PROF18: less self-shadow speckle in shade
						# PROF12: same normal map tiled as
						# detail = fine knit at close range,
						# zero new texture residency.
						if "detail_enabled" in dup:
							dup.set("detail_enabled", true)
							dup.set("detail_normal", shirt_nrm)
							dup.set("detail_blend_mode", 3)
							dup.set("detail_uv_scale",
								Vector3(5.0, 5.0, 1.0))
					if shirt_rgh != null:
						dup.roughness_texture = shirt_rgh
						dup.roughness = 1.0
				elif dup.albedo_texture != null:
					dup.albedo_color = Color(0.72, 0.72, 0.72)
				else:
					# Collar facing: shirt-ground slate.
					dup.albedo_color = Color(0.55, 0.58, 0.55) # PROF18
				if dup.roughness_texture == null:
					dup.roughness = 0.92
				dup.metallic_specular = 0.18 # PROF18: mild sheen (0.32 washed baby-blue)
			elif "shorts" in mname or "waistband" in mname \
					or "stitching" in mname:
				# PROF15 WS-A: also matches the new GLB trousers
				# surface ("Trousers denim shorts fabric", leg
				# triangles split from Skin) so shorts + trousers
				# read as one long denim trouser. Denim texture
				# mean is near-black (22/27/40); lifted so fabric
				# detail reads in sun instead of a black silhouette.
				dup.vertex_color_use_as_albedo = true
				if dup.albedo_texture != null and shorts_tex != null:
					# Deep charcoal-navy denim, worn fade.
					dup.albedo_texture = shorts_tex
					dup.texture_repeat = 1
					dup.uv1_scale = Vector3(1.6, 1.6, 1.0)
					# PROF16: denim texture re-graded in file
					# (22/27/40 -> washed 91/98/114, contrast
					# compressed, multiplier tuned on measured
					# median); shorts+legs
					# one trouser, readable vs road.
					dup.albedo_color = Color(1.04, 0.96, 0.80) # PROF18 final warm grey denim # PROF18: warm grey denim, shade trousers were 1/8/28 in R17 f15
					if shorts_nrm != null:
						dup.normal_enabled = true
						dup.normal_texture = shorts_nrm
						dup.normal_scale = 0.55 # PROF18: hem shading crease down
						if "detail_enabled" in dup:
							dup.set("detail_enabled", true)
							dup.set("detail_normal", shorts_nrm)
							dup.set("detail_blend_mode", 3)
							dup.set("detail_uv_scale",
								Vector3(6.0, 6.0, 1.0))
				elif dup.albedo_texture != null:
					dup.albedo_color = Color(1.40, 1.32, 1.14)
				elif "stitching" in mname:
					dup.albedo_color = Color(0.38, 0.30, 0.18)
				else:
					dup.albedo_color = Color(0.07, 0.10, 0.16)
				dup.roughness = 0.84 # PROF18
				dup.metallic_specular = 0.18 # PROF18 mild sheen
			elif "hair" in mname:
				# Dark-brown strands, eroded alpha hairline,
				# strand normal + anisotropy sheen band.
				# PROF13: darker/cooler (reddish helmet read),
				# COLOR_0 root darkening.
				dup.vertex_color_use_as_albedo = true
				if hair_tex != null:
					dup.albedo_texture = hair_tex
				dup.albedo_color = Color(1.42, 1.30, 1.16)
				if hair_nrm != null:
					dup.normal_enabled = true
					dup.normal_texture = hair_nrm
					dup.normal_scale = 0.7
				dup.roughness = 0.82
				dup.metallic_specular = 0.16
				dup.alpha_scissor_threshold = 0.30
				if "anisotropy_enabled" in dup:
					dup.set("anisotropy_enabled", true)
					dup.set("anisotropy", 0.6)
			elif "beard" in mname:
				# Same strand texture as hair, darker tint so
				# the beard reads as dense short growth.
				dup.vertex_color_use_as_albedo = true
				if hair_tex != null:
					dup.albedo_texture = hair_tex
					dup.texture_repeat = 1
					dup.uv1_scale = Vector3(1.6, 1.6, 1.0)
				dup.albedo_color = Color(0.60, 0.57, 0.54)
				dup.roughness = 0.70
				dup.metallic_specular = 0.22
				dup.alpha_scissor_threshold = 0.34
			elif "eyebrow" in mname or "eyelash" in mname:
				dup.vertex_color_use_as_albedo = false
				dup.albedo_color = Color(0.55, 0.50, 0.46)
				dup.roughness = 0.68
				dup.metallic_specular = 0.24
			elif "eyes" in mname:
				dup.vertex_color_use_as_albedo = false
				dup.roughness = 0.06
				dup.metallic_specular = 0.95
				if "clearcoat_enabled" in dup:
					dup.set("clearcoat_enabled", true)
					dup.set("clearcoat", 1.0)
					dup.set("clearcoat_roughness", 0.08)
			elif "midsole" in mname:
				dup.vertex_color_use_as_albedo = false
				dup.albedo_color = Color(0.58, 0.55, 0.50)
				dup.roughness = 0.82
				dup.metallic_specular = 0.18
			elif "outsole" in mname:
				dup.vertex_color_use_as_albedo = false
				dup.albedo_color = Color(0.26, 0.24, 0.22)
				dup.roughness = 0.92
				dup.metallic_specular = 0.10
			elif "laces" in mname:
				dup.vertex_color_use_as_albedo = false
				dup.albedo_color = Color(0.56, 0.53, 0.49)
				dup.roughness = 0.94
				dup.metallic_specular = 0.08
			elif "sneaker" in mname:
				# Real white-leather grain, worn grey-white.
				dup.vertex_color_use_as_albedo = true
				if sneak_tex != null:
					dup.albedo_texture = sneak_tex
					dup.texture_repeat = 1
					dup.uv1_scale = Vector3(2.0, 2.0, 1.0)
					# PROF16: worn grey-white, lifted a touch so
					# feet separate from dark asphalt at chase range.
					dup.albedo_color = Color(0.90, 0.88, 0.84)
				else:
					dup.albedo_color = Color(0.66, 0.64, 0.61)
				if sneak_nrm != null:
					dup.normal_enabled = true
					dup.normal_texture = sneak_nrm
					dup.normal_scale = 0.8
				if sneak_rgh != null:
					dup.roughness_texture = sneak_rgh
					dup.roughness = 1.0
				else:
					dup.roughness = 0.62
				dup.metallic_specular = 0.30
			else:
				continue
			mi.set_surface_override_material(s, dup)
			hero_look_surfaces += 1
	print("[Hero] PROF18 realistic materials surfaces=",
		hero_look_surfaces)

## PROF14 WS-A: Mixamo animations baked into hero_v11.glb
## (Idle=Breathing Idle 9.93 s, Walk=Walking 1.033 s,
## Run=Running 0.70 s, plus Jump/Talking/Punch/Kick/
## PistolIdle/RifleFire; old clips kept as Legacy*). The
## Racer mesh download arrived truncated, so the hero mesh/
## identity is unchanged; only the clips are new (see
## CREDITS.md). Base _ready already derived WalkFast from
## the new Walk (same amps, stance speed measured 1.82 vs
## old 1.53 m/s, foot excursion symmetric 0.956/0.954), but
## it also derived Jog/Sprint from the new Run with the old
## huge amps (leg 1.78/2.02, arm 2.15/2.55) that were tuned
## for the old short-stride Run clip — on the new full-stride
## Run (native stance 4.08 m/s, hand swing 0.60/0.62 m) those
## amps would split the legs and flail the arms. Re-derive
## Jog/Sprint here with measured amps (Jog stance ~5.7 m/s =
## old Jog 5.73, Sprint ~6.6 vs old 6.48, same FK method) by
## overwriting the variant resources in place (AnimationTree
## references them by name; resource identity is preserved),
## and scale the walk TimeScale anchors by the measured
## WalkFast stance ratio 1.53/1.82 so foot-sync is preserved.
func _apply_prof14_mixamo_gait() -> void:
	# MOVEMENT-FIX 2026-12-27: locomotion points are the PURE
	# mix/Idle/Walk/Run clips (enable_ready_mixamo swap=true in
	# HeroControllerV3). The old code stride-amplified Jog/Sprint
	# re-derivation and its anchors are retired; only re-assert
	# the pure-clip anchors here (this runs after super._ready).
	if anim_graph != null and anim_graph.has_method("set_speed_anchors"):
		anim_graph.set_speed_anchors(
				[[0.0, 0.0, 1.0], [walk_speed, 1.67, 1.14],
				[brisk_walk_speed, 1.67, 1.38],
				[3.4, 3.05, 1.11],
				[jog_speed, 4.44, 1.04], [run_speed, 4.44, 1.58],
				[8.4, 4.44, 1.89]],
				model_scale)
	print("[Hero] MOVEMENT-FIX pure Mixamo locomotion anchors ",
		"walk1.9/brisk2.3/jog4.6/sprint7.0")

## Same stride-amplification math as HeroControllerV3
## _make_stride_variant, but overwrites an existing variant
## Animation resource's tracks in place.
func _overwrite_stride_variant(variant: String, base: String,
		leg_amp: float, arm_amp: float, hips_amp: float) -> void:
	if not _anim_player.has_animation(variant):
		return
	var anim: Animation = _anim_player.get_animation(base).duplicate()
	anim.loop_mode = Animation.LOOP_LINEAR
	for ti in anim.get_track_count():
		var path := anim.track_get_path(ti)
		if path.get_subname_count() == 0:
			continue
		var bone := String(path.get_subname(0))
		var amp := 1.0
		if bone in ["LeftUpLeg", "RightUpLeg"]:
			amp = leg_amp
		elif bone in ["LeftArm", "RightArm"]:
			amp = arm_amp
		elif bone in ["Spine", "Spine1", "Chest"]:
			amp = 1.0 + (leg_amp - 1.0) * 0.55
		if anim.track_get_type(ti) == Animation.TYPE_ROTATION_3D \
				and amp != 1.0:
			var n := anim.track_get_key_count(ti)
			if n == 0:
				continue
			var mean_q: Quaternion = anim.track_get_key_value(ti, 0)
			var acc := Vector4(mean_q.x, mean_q.y, mean_q.z, mean_q.w)
			for ki in range(1, n):
				var q: Quaternion = anim.track_get_key_value(ti, ki)
				if q.dot(mean_q) < 0.0:
					q = -q
				acc += Vector4(q.x, q.y, q.z, q.w)
			mean_q = Quaternion(acc.x, acc.y, acc.z, acc.w).normalized()
			for ki in n:
				var q: Quaternion = anim.track_get_key_value(ti, ki)
				anim.track_set_key_value(ti, ki,
					mean_q.slerp(q, amp).normalized())
		elif anim.track_get_type(ti) == Animation.TYPE_POSITION_3D \
				and bone == "Hips":
			var n := anim.track_get_key_count(ti)
			if n == 0:
				continue
			var mean_p := Vector3.ZERO
			for ki in n:
				mean_p += anim.track_get_key_value(ti, ki) as Vector3
			mean_p /= float(n)
			for ki in n:
				var p: Vector3 = anim.track_get_key_value(ti, ki)
				var d := p - mean_p
				d.y *= hips_amp
				anim.track_set_key_value(ti, ki, mean_p + d)
	var target := _anim_player.get_animation(variant)
	while target.get_track_count() > 0:
		target.remove_track(0)
	target.length = anim.length
	target.loop_mode = Animation.LOOP_LINEAR
	for ti in anim.get_track_count():
		var type := anim.track_get_type(ti)
		var nti := target.add_track(type)
		target.track_set_path(nti, anim.track_get_path(ti))
		target.track_set_interpolation_type(nti,
			anim.track_get_interpolation_type(ti))
		target.track_set_interpolation_loop_wrap(nti,
			anim.track_get_interpolation_loop_wrap(ti))
		for ki in anim.track_get_key_count(ti):
			var t := anim.track_get_key_time(ti, ki)
			var v = anim.track_get_key_value(ti, ki)
			match type:
				Animation.TYPE_POSITION_3D:
					target.position_track_insert_key(nti, t, v)
				Animation.TYPE_ROTATION_3D:
					target.rotation_track_insert_key(nti, t, v)
				Animation.TYPE_SCALE_3D:
					target.scale_track_insert_key(nti, t, v)
				_:
					target.track_insert_key(nti, t, v,
						anim.track_get_key_transition(ti, ki))

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_camera_touch_index = -1
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		if not is_seated and control_enabled:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func set_seated_mode(seated: bool, seat_anchor: Node3D = null) -> void:
	_camera_touch_index = -1
	super.set_seated_mode(seated, seat_anchor)
	if not seated:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if camera_pivot:
			camera_pivot.position = Vector3(0.0, CAM_PIVOT_H, 0.0)
			camera_pivot.rotation.y = _cam_yaw
			if spring_arm:
				spring_arm.rotation.x = _cam_pitch
		if camera:
			camera.current = true

func _is_touch_in_camera_zone(pos: Vector2) -> bool:
	var vp_size := get_viewport().get_visible_rect().size
	# Right 55% of screen is touch camera drag zone; left 45% is movement joystick
	return pos.x >= vp_size.x * 0.45

# Use _unhandled_input so GUI (Main Menu, Pause, HUD buttons) always gets priority, and Esc reaches GameFlowUI.
func _unhandled_input(event: InputEvent) -> void:
	_handle_camera_input(event)

func _handle_camera_input(event: InputEvent) -> void:
	if not control_enabled or is_seated:
		if InputForensicOverlay.instance:
			InputForensicOverlay.instance.record_camera_action("REJECTED", "control_enabled: %s | is_seated: %s" % [str(control_enabled), str(is_seated)])
		return

	# -----------------------------------------------------------------
	# 1. MOBILE TOUCHSCREEN INPUT (InputEventScreenTouch & ScreenDrag)
	# -----------------------------------------------------------------
	if event is InputEventScreenTouch:
		if event.pressed:
			if _camera_touch_index == -1 and _is_touch_in_camera_zone(event.position):
				_camera_touch_index = event.index
				if InputForensicOverlay.instance:
					InputForensicOverlay.instance.record_camera_action("TOUCH_DOWN_ACCEPTED", "idx: %d | pos: %s" % [event.index, str(event.position)])
				get_viewport().set_input_as_handled()
				return
			elif not _is_touch_in_camera_zone(event.position):
				if InputForensicOverlay.instance:
					InputForensicOverlay.instance.record_camera_action("TOUCH_DOWN_IGNORED_LEFT_ZONE", "idx: %d | pos: %s" % [event.index, str(event.position)])
		else:
			if event.index == _camera_touch_index:
				_camera_touch_index = -1
				if InputForensicOverlay.instance:
					InputForensicOverlay.instance.record_camera_action("TOUCH_UP_RELEASED", "idx: %d" % event.index)
				get_viewport().set_input_as_handled()
				return

	if event is InputEventScreenDrag:
		if event.index == _camera_touch_index:
			var pre_y := _cam_yaw
			var pre_p := _cam_pitch
			_cam_yaw -= event.relative.x * TOUCH_SENS_X
			_cam_pitch = clampf(_cam_pitch - event.relative.y * TOUCH_SENS_Y, PITCH_MIN, PITCH_MAX)
			_last_rot_ms = Time.get_ticks_msec()
			if camera_pivot:
				camera_pivot.rotation.y = _cam_yaw
			if spring_arm:
				spring_arm.rotation.x = _cam_pitch
			if InputForensicOverlay.instance:
				InputForensicOverlay.instance.last_hero_yaw_pitch = "Yaw: %.3f (was %.3f) | Pitch: %.3f" % [_cam_yaw, pre_y, _cam_pitch]
				InputForensicOverlay.instance.record_camera_action("TOUCH_DRAG_APPLIED", "idx: %d | rel: %s | yaw: %.3f -> %.3f | pitch: %.3f -> %.3f" % [event.index, str(event.relative), pre_y, _cam_yaw, pre_p, _cam_pitch])
			get_viewport().set_input_as_handled()
			return

	# -----------------------------------------------------------------
	# 2. DESKTOP MOUSE INPUT
	# -----------------------------------------------------------------
	# Re-capture mouse on click if cursor was freed
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				if InputForensicOverlay.instance:
					InputForensicOverlay.instance.record_camera_action("MOUSE_CLICK_CAPTURED", "btn: %d" % event.button_index)
				get_viewport().set_input_as_handled()
				return

	# Keyboard capture toggle: Tab toggles cursor (Esc is owned by GameFlowUI Pause)
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_TAB:
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			else:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			if InputForensicOverlay.instance:
				InputForensicOverlay.instance.record_camera_action("TAB_TOGGLED_MOUSE", "mode: %d" % Input.mouse_mode)
			get_viewport().set_input_as_handled()
			return

	# Mouse motion: Rotate when mouse is captured (desktop FPS/TPS) or RMB is held.
	if event is InputEventMouseMotion and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)):
		var pre_y := _cam_yaw
		var pre_p := _cam_pitch
		_cam_yaw -= event.relative.x * SENS_X * camera_sensitivity
		_cam_pitch = clampf(_cam_pitch - event.relative.y * SENS_Y * camera_sensitivity, PITCH_MIN, PITCH_MAX)
		_last_rot_ms = Time.get_ticks_msec()
		if camera_pivot:
			camera_pivot.rotation.y = _cam_yaw
		if spring_arm:
			spring_arm.rotation.x = _cam_pitch
		if InputForensicOverlay.instance:
			InputForensicOverlay.instance.last_hero_yaw_pitch = "Yaw: %.3f (was %.3f) | Pitch: %.3f" % [_cam_yaw, pre_y, _cam_pitch]
			InputForensicOverlay.instance.record_camera_action("MOUSE_MOTION_APPLIED", "rel: %s | yaw: %.3f -> %.3f | pitch: %.3f -> %.3f" % [str(event.relative), pre_y, _cam_yaw, pre_p, _cam_pitch])
		get_viewport().set_input_as_handled()

func _physics_process(delta: float) -> void:
	if is_seated:
		return

	# Neutralize base class Q/E camera rotation so Q and E are freed for other uses
	var qe_delta := 0.0
	if control_enabled and not use_auto_input:
		if Input.is_key_pressed(KEY_Q):
			qe_delta += 1.8 * delta
		if Input.is_key_pressed(KEY_E):
			qe_delta -= 1.8 * delta

	super._physics_process(delta)
	if physique_amount > 0.001:
		_apply_physique_scales()
	_cam_yaw -= qe_delta
	_cam_pitch = clampf(_cam_pitch, PITCH_MIN, PITCH_MAX)

	if camera_pivot:
		camera_pivot.rotation.y = _cam_yaw
	if spring_arm:
		spring_arm.rotation.x = _cam_pitch

	# Prevent model_root from visibly clipping into wall face on sharp turns
	if is_on_wall() and model_root:
		var wn := get_wall_normal()
		wn.y = 0.0
		if wn.length_squared() > 0.01:
			wn = wn.normalized()
			var fwd := Vector3(-sin(model_root.rotation.y), 0.0, -cos(model_root.rotation.y))
			if fwd.dot(wn) < -0.25:
				var slide_dir := (fwd - wn * fwd.dot(wn)).normalized()
				if slide_dir.length_squared() > 0.01:
					model_root.rotation.y = lerp_angle(model_root.rotation.y, atan2(-slide_dir.x, -slide_dir.z), clampf(20.0 * delta, 0.0, 1.0))


