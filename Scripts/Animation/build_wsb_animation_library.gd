extends SceneTree
## WS-B offline retarget tool (NOT shipped gameplay code; run manually).
##
## Bakes licensed source clips onto the live Ara hero/ped rig
## (GTA_Male_Hero_V3 / CHR-M02 / CHR-C04 share bone names + track paths)
## and saves one shared AnimationLibrary:
##   res://Assets/Animations/wsb_character_animations.res
##
## Sources (see CREDITS.md "Phase 1 WS-B"):
##  - Quaternius Universal Animation Library [Standard] Godot GLB, CC0 1.0.
##    Downloaded from the Godot Asset Store; the 7 MB mannequin GLB is
##    deliberately NOT shipped in the game (export weight) — pass its
##    local path with --ual=<path>.
##  - Quaternius SWAT officer already in project
##    (Assets/Police/police_officer_swat_quaternius.glb, CC0) for the
##    strafe/backpedal/kick/wave/rifle clips UAL Standard lacks.
##
## Method: world-space (skeleton-space) retarget. For each mapped bone,
## target_global(t) = source_global(t) * C with
## C = source_global_rest^-1 * target_global_rest, converted back to a
## target-local rotation top-down. This preserves the source motion
## direction/facing on the target rig regardless of rest-pose axis
## conventions (Rigify DEF rig and Quaternius FBX rig vs Mixamo-style
## Ara rig). Hips translation is delta-from-rest, rotated into target
## skeleton space and scaled by the hips-height ratio. Other bones keep
## target rest local positions (bone lengths are the target's own).
## Unmapped target bones (eyes/jaw/finger tips/WeaponR) get a constant
## rest-rotation key so blends never leave a stale pose behind.
##
## Run:
##   Godot --headless --path . -s Scripts/Animation/build_wsb_animation_library.gd \
##       -- --ual=/path/to/AnimationLibrary_Godot_Standard.glb

const TARGET_GLB := "res://Character_Integration_Test/Models/GTA_Male_Hero_V3.glb"
const SWAT_GLB := "res://Assets/Police/police_officer_swat_quaternius.glb"
const OUT_PATH := "res://Assets/Animations/wsb_character_animations.res"
const TRACK_PREFIX := "Armature/Skeleton3D:"
const SAMPLE_FPS := 30.0

# UAL Rigify DEF rig -> Ara rig.
const UAL_MAP := {
	"DEF-hips": "Hips", "DEF-spine.001": "Spine", "DEF-spine.002": "Spine1",
	"DEF-spine.003": "Spine2", "DEF-neck": "Neck", "DEF-head": "Head",
	"DEF-shoulder.L": "LeftShoulder", "DEF-upper_arm.L": "LeftArm",
	"DEF-forearm.L": "LeftForeArm", "DEF-hand.L": "LeftHand",
	"DEF-shoulder.R": "RightShoulder", "DEF-upper_arm.R": "RightArm",
	"DEF-forearm.R": "RightForeArm", "DEF-hand.R": "RightHand",
	"DEF-thigh.L": "LeftUpLeg", "DEF-shin.L": "LeftLeg",
	"DEF-foot.L": "LeftFoot", "DEF-toe.L": "LeftToeBase",
	"DEF-thigh.R": "RightUpLeg", "DEF-shin.R": "RightLeg",
	"DEF-foot.R": "RightFoot", "DEF-toe.R": "RightToeBase",
	"DEF-thumb.01.L": "LeftHandThumb1", "DEF-thumb.02.L": "LeftHandThumb2",
	"DEF-thumb.03.L": "LeftHandThumb3",
	"DEF-thumb.01.R": "RightHandThumb1", "DEF-thumb.02.R": "RightHandThumb2",
	"DEF-thumb.03.R": "RightHandThumb3",
	"DEF-f_index.01.L": "LeftHandIndex1", "DEF-f_index.02.L": "LeftHandIndex2",
	"DEF-f_index.03.L": "LeftHandIndex3",
	"DEF-f_index.01.R": "RightHandIndex1", "DEF-f_index.02.R": "RightHandIndex2",
	"DEF-f_index.03.R": "RightHandIndex3",
	"DEF-f_middle.01.L": "LeftHandMiddle1", "DEF-f_middle.02.L": "LeftHandMiddle2",
	"DEF-f_middle.03.L": "LeftHandMiddle3",
	"DEF-f_middle.01.R": "RightHandMiddle1", "DEF-f_middle.02.R": "RightHandMiddle2",
	"DEF-f_middle.03.R": "RightHandMiddle3",
	"DEF-f_ring.01.L": "LeftHandRing1", "DEF-f_ring.02.L": "LeftHandRing2",
	"DEF-f_ring.03.L": "LeftHandRing3",
	"DEF-f_ring.01.R": "RightHandRing1", "DEF-f_ring.02.R": "RightHandRing2",
	"DEF-f_ring.03.R": "RightHandRing3",
	"DEF-f_pinky.01.L": "LeftHandPinky1", "DEF-f_pinky.02.L": "LeftHandPinky2",
	"DEF-f_pinky.03.L": "LeftHandPinky3",
	"DEF-f_pinky.01.R": "RightHandPinky1", "DEF-f_pinky.02.R": "RightHandPinky2",
	"DEF-f_pinky.03.R": "RightHandPinky3",
}
const UAL_SKIP := ["A_TPose", "Roll_RM", "Sword_Attack_RM"]
const UAL_LOOP := ["Crouch_Fwd_Loop", "Crouch_Idle_Loop", "Dance_Loop",
	"Driving_Loop", "Idle_Loop", "Idle_Talking_Loop", "Idle_Torch_Loop",
	"Jog_Fwd_Loop", "Jump_Loop", "Pistol_Idle_Loop", "Push_Loop",
	"Sitting_Idle_Loop", "Sitting_Talking_Loop", "Spell_Simple_Idle_Loop",
	"Sprint_Loop", "Swim_Fwd_Loop", "Swim_Idle_Loop", "Sword_Idle",
	"Walk_Formal_Loop", "Walk_Loop", "Pistol_Aim_Neutral",
	"Pistol_Aim_Up", "Pistol_Aim_Down", "Punch_Enter"]

# Quaternius SWAT rig -> Ara rig (fingers intentionally rest: the SWAT
# finger chains do not correspond 1:1 and grip poses own the fingers).
const SWAT_MAP := {
	"Hips": "Hips", "Abdomen": "Spine", "Torso": "Spine1", "Chest": "Spine2",
	"Neck": "Neck", "Head": "Head",
	"Shoulder.L": "LeftShoulder", "UpperArm.L": "LeftArm",
	"LowerArm.L": "LeftForeArm", "Wrist.L": "LeftHand",
	"Shoulder.R": "RightShoulder", "UpperArm.R": "RightArm",
	"LowerArm.R": "RightForeArm", "Wrist.R": "RightHand",
	"UpperLeg.L": "LeftUpLeg", "LowerLeg.L": "LeftLeg",
	"Foot.L": "LeftFoot", "PT.L": "LeftToeBase",
	"UpperLeg.R": "RightUpLeg", "LowerLeg.R": "RightLeg",
	"Foot.R": "RightFoot", "PT.R": "RightToeBase",
}
# source clip -> [library name, loop]
const STRIDE_AMP := {
	"Walk_Loop": 1.15, "Walk_Formal_Loop": 1.12, "Jog_Fwd_Loop": 1.18,
	"Sprint_Loop": 1.32, "Strafe_Left": 1.25, "Strafe_Right": 1.25,
	"Run_Back": 1.25, "Crouch_Fwd_Loop": 1.20,
}
const SWAT_CLIPS := {
	"CharacterArmature|Run_Left": ["Strafe_Left", true],
	"CharacterArmature|Run_Right": ["Strafe_Right", true],
	"CharacterArmature|Run_Back": ["Run_Back", true],
	"CharacterArmature|Kick_Left": ["Kick_Left", false],
	"CharacterArmature|Kick_Right": ["Kick_Right", false],
	"CharacterArmature|Wave": ["Wave", true],
	"CharacterArmature|HitRecieve_2": ["Hit_React2", false],
	"CharacterArmature|Idle_Gun_Pointing": ["Rifle_Aim", true],
	"CharacterArmature|Run_Shoot": ["Rifle_Run_Shoot", true],
	"CharacterArmature|Death": ["Death_Swat", false],
	"CharacterArmature|Interact": ["Interact_Swat", false],
}

var _tgt_skel: Skeleton3D

func _initialize() -> void:
	_run()

func _find_skel(n: Node) -> Skeleton3D:
	var r := n.find_children("*", "Skeleton3D", true, false)
	return r[0] if not r.is_empty() else null

func _find_ap(n: Node) -> AnimationPlayer:
	var r := n.find_children("*", "AnimationPlayer", true, false)
	return r[0] if not r.is_empty() else null

func _run() -> void:
	var ual_path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ual="):
			ual_path = a.trim_prefix("--ual=")
	if ual_path == "":
		printerr("WSB-BUILD missing --ual=<AnimationLibrary_Godot_Standard.glb>")
		quit(2)
		return
	var tgt_inst: Node = load(TARGET_GLB).instantiate()
	root.add_child(tgt_inst)
	_tgt_skel = _find_skel(tgt_inst)

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(ual_path, state)
	if err != OK:
		printerr("WSB-BUILD UAL append failed err=", err)
		quit(2)
		return
	var ual_inst: Node = doc.generate_scene(state)
	root.add_child(ual_inst)

	var swat_inst: Node = load(SWAT_GLB).instantiate()
	root.add_child(swat_inst)
	await process_frame
	await process_frame

	var lib := AnimationLibrary.new()
	var ual_ap := _find_ap(ual_inst)
	var ual_skel := _find_skel(ual_inst)
	for clip_name in ual_ap.get_animation_list():
		if clip_name in UAL_SKIP:
			continue
		var anim := _retarget(ual_skel, ual_ap.get_animation(clip_name),
				UAL_MAP, clip_name in UAL_LOOP,
				float(STRIDE_AMP.get(clip_name, 1.0)),
				ual_ap.get_animation("Idle_Loop"))
		lib.add_animation(clip_name, anim)
		print("CLIP ", clip_name, " len=", snappedf(anim.length, 0.001),
				" loop=", anim.loop_mode != Animation.LOOP_NONE)
	var swat_ap := _find_ap(swat_inst)
	var swat_skel := _find_skel(swat_inst)
	for src_name in SWAT_CLIPS:
		var spec: Array = SWAT_CLIPS[src_name]
		var anim := _retarget(swat_skel, swat_ap.get_animation(src_name),
				SWAT_MAP, bool(spec[1]),
				float(STRIDE_AMP.get(spec[0], 1.0)),
				swat_ap.get_animation("CharacterArmature|Idle_Neutral"))
		lib.add_animation(spec[0], anim)
		print("CLIP ", spec[0], " (swat ", src_name, ") len=",
				snappedf(anim.length, 0.001), " loop=", bool(spec[1]))
	DirAccess.make_dir_recursive_absolute(
			ProjectSettings.globalize_path("res://Assets/Animations"))
	var serr := ResourceSaver.save(lib, OUT_PATH)
	print("WSB-BUILD saved ", OUT_PATH, " err=", serr,
			" clips=", lib.get_animation_list().size())
	quit(0 if serr == OK else 3)

## FK global transforms of a skeleton posed by one animation at time t
## (rest pose for bones the clip does not track).
func _fk_globals(skel: Skeleton3D, anim: Animation, t: float) -> Array:
	var tracks := {}
	for ti in anim.get_track_count():
		var path := anim.track_get_path(ti)
		if path.get_subname_count() == 0:
			continue
		var bone := String(path.get_subname(0))
		if not tracks.has(bone):
			tracks[bone] = [-1, -1]
		if anim.track_get_type(ti) == Animation.TYPE_POSITION_3D:
			tracks[bone][0] = ti
		elif anim.track_get_type(ti) == Animation.TYPE_ROTATION_3D:
			tracks[bone][1] = ti
	var globals: Array = []
	globals.resize(skel.get_bone_count())
	for bi in skel.get_bone_count():
		var bname := skel.get_bone_name(bi)
		var rest := skel.get_bone_rest(bi)
		var pos := rest.origin
		var rot := rest.basis.orthonormalized().get_rotation_quaternion()
		if tracks.has(bname):
			var tr: Array = tracks[bname]
			if int(tr[0]) >= 0:
				pos = anim.position_track_interpolate(int(tr[0]), t)
			if int(tr[1]) >= 0:
				rot = anim.rotation_track_interpolate(int(tr[1]), t)
		var local := Transform3D(Basis(rot), pos)
		var parent := skel.get_bone_parent(bi)
		globals[bi] = local if parent < 0 else globals[parent] * local
	return globals

## Sample one source clip and bake it onto the target rig.
## Reference-pose alignment: the Ara rig's REST pose is a bent-arm
## stance while UAL rest is a T-pose, so delta-from-rest retargeting
## would bake the hero's elbow bend into every clip. Instead both
## rigs are aligned in a standing-idle reference pose (source idle
## clip vs the hero's own Idle clip) and C is derived from those.
func _retarget(src_skel: Skeleton3D, src_anim: Animation,
		bone_map: Dictionary, loop: bool, stride_amp: float = 1.0,
		src_ref_anim: Animation = null) -> Animation:
	var length := src_anim.length
	# Track lookup: bone name -> [pos_track, rot_track]
	var tracks := {}
	for ti in src_anim.get_track_count():
		var path := src_anim.track_get_path(ti)
		if path.get_subname_count() == 0:
			continue
		var bone := String(path.get_subname(0))
		if not tracks.has(bone):
			tracks[bone] = [-1, -1]
		if src_anim.track_get_type(ti) == Animation.TYPE_POSITION_3D:
			tracks[bone][0] = ti
		elif src_anim.track_get_type(ti) == Animation.TYPE_ROTATION_3D:
			tracks[bone][1] = ti
	# Correction quaternions + hips mapping per mapped bone.
	# Frame alignment: source skeleton space may be Z-up / scaled
	# (SWAT FBX rig) while the target is Y-up metres. F maps source
	# skeleton-space directions into target skeleton space via the
	# two Skeleton3D node world bases (scale removed).
	var frame := _tgt_skel.global_transform.basis.orthonormalized().inverse() \
			* src_skel.global_transform.basis.orthonormalized()
	var corr := {} # target bone -> Quaternion C
	var src_of := {} # target bone -> source bone
	var tgt_ap := _find_ap(_tgt_skel.get_parent().get_parent()) \
			if _tgt_skel.get_parent() != null else null
	var src_ref := _fk_globals(src_skel, src_ref_anim, 0.0) \
			if src_ref_anim != null else []
	var tgt_ref: Array = []
	if tgt_ap != null and tgt_ap.has_animation("Idle"):
		tgt_ref = _fk_globals(_tgt_skel, tgt_ap.get_animation("Idle"), 0.0)
	for src_bone in bone_map:
		var tgt_bone: String = bone_map[src_bone]
		var si := src_skel.find_bone(src_bone)
		var ti2 := _tgt_skel.find_bone(tgt_bone)
		if si < 0 or ti2 < 0:
			printerr("WSB-BUILD bone missing ", src_bone, " -> ", tgt_bone)
			continue
		var src_gr: Basis = (src_ref[si] as Transform3D).basis.orthonormalized() \
				if not src_ref.is_empty() \
				else src_skel.get_bone_global_rest(si).basis.orthonormalized()
		var tgt_gr: Basis = (tgt_ref[ti2] as Transform3D).basis.orthonormalized() \
				if not tgt_ref.is_empty() \
				else _tgt_skel.get_bone_global_rest(ti2).basis.orthonormalized()
		corr[tgt_bone] = ((frame * src_gr).inverse() * tgt_gr).get_rotation_quaternion()
		src_of[tgt_bone] = src_bone
	var hips_src: String = src_of["Hips"]
	var hips_si := src_skel.find_bone(hips_src)
	var hips_ti := _tgt_skel.find_bone("Hips")
	var src_hips_rest_pos: Vector3 = (src_ref[hips_si] as Transform3D).origin \
			if not src_ref.is_empty() \
			else src_skel.get_bone_global_rest(hips_si).origin
	var tgt_hips_rest_pos: Vector3 = (tgt_ref[hips_ti] as Transform3D).origin \
			if not tgt_ref.is_empty() \
			else _tgt_skel.get_bone_global_rest(hips_ti).origin
	var vec_map := frame
	var aligned_hips := frame * src_hips_rest_pos
	var pos_scale := 1.0
	if absf(aligned_hips.y) > 0.0001:
		pos_scale = tgt_hips_rest_pos.y / aligned_hips.y

	var steps := maxi(1, int(round(length * SAMPLE_FPS)))
	var times: Array[float] = []
	for s in steps + 1:
		times.append(minf(float(s) / SAMPLE_FPS, length))
	# Per target bone sampled local rotations; hips positions.
	var rot_keys := {} # bone -> Array[Quaternion]
	var hips_pos: Array[Vector3] = []
	for t in times:
		# Source FK in skeleton space.
		var src_global: Array[Transform3D] = []
		src_global.resize(src_skel.get_bone_count())
		for bi in src_skel.get_bone_count():
			var bname := src_skel.get_bone_name(bi)
			var rest := src_skel.get_bone_rest(bi)
			var pos := rest.origin
			var rot := rest.basis.orthonormalized().get_rotation_quaternion()
			if tracks.has(bname):
				var tr: Array = tracks[bname]
				if int(tr[0]) >= 0:
					pos = src_anim.position_track_interpolate(int(tr[0]), t)
				if int(tr[1]) >= 0:
					rot = src_anim.rotation_track_interpolate(int(tr[1]), t)
			var local := Transform3D(Basis(rot), pos)
			var parent := src_skel.get_bone_parent(bi)
			src_global[bi] = local if parent < 0 else src_global[parent] * local
		# Target globals for mapped bones, then locals top-down.
		var tgt_global := {}
		for tgt_bone in src_of:
			var si := src_skel.find_bone(src_of[tgt_bone])
			var q := (frame * src_global[si].basis.orthonormalized()) \
					.get_rotation_quaternion() * (corr[tgt_bone] as Quaternion)
			tgt_global[tgt_bone] = q
		for bi in _tgt_skel.get_bone_count():
			var bname := _tgt_skel.get_bone_name(bi)
			if not tgt_global.has(bname):
				continue
			var parent := _tgt_skel.get_bone_parent(bi)
			var parent_q := Quaternion.IDENTITY
			if parent >= 0:
				var pname := _tgt_skel.get_bone_name(parent)
				if tgt_global.has(pname):
					parent_q = tgt_global[pname]
				else:
					parent_q = _tgt_skel.get_bone_global_rest(parent) \
							.basis.orthonormalized().get_rotation_quaternion()
			var local_q := (parent_q.inverse() * (tgt_global[bname] as Quaternion)).normalized()
			if not rot_keys.has(bname):
				rot_keys[bname] = []
			(rot_keys[bname] as Array).append(local_q)
		var delta := src_global[hips_si].origin - src_hips_rest_pos
		hips_pos.append(tgt_hips_rest_pos + (vec_map * delta) * pos_scale)

	var anim := Animation.new()
	anim.length = length
	anim.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	# Hips position track (key-reduced).
	var pt := anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(pt, NodePath(TRACK_PREFIX + "Hips"))
	var last_p := Vector3.INF
	var last_pt := -1.0
	for i in times.size():
		var keep := i == 0 or i == times.size() - 1 \
				or hips_pos[i].distance_to(last_p) > 0.0025 \
				or times[i] - last_pt > 0.12
		if keep:
			anim.track_insert_key(pt, times[i], hips_pos[i])
			last_p = hips_pos[i]
			last_pt = times[i]
	# Rotation tracks for every target bone (mapped sampled, rest else).
	for bi in _tgt_skel.get_bone_count():
		var bname := _tgt_skel.get_bone_name(bi)
		var rt := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(rt, NodePath(TRACK_PREFIX + bname))
		if rot_keys.has(bname):
			var keys: Array = rot_keys[bname]
			var last_q: Quaternion = keys[0]
			var last_t := -1.0
			for i in times.size():
				var q: Quaternion = keys[i]
				if q.dot(last_q) < 0.0:
					q = -q
					keys[i] = q
				var keep := i == 0 or i == times.size() - 1 \
						or q.angle_to(last_q) > 0.0035 \
						or times[i] - last_t > 0.12
				if keep:
					anim.track_insert_key(rt, times[i], q)
					last_q = q
					last_t = times[i]
		else:
			var rest_q := _tgt_skel.get_bone_rest(bi).basis \
					.orthonormalized().get_rotation_quaternion()
			anim.track_insert_key(rt, 0.0, rest_q)
	if stride_amp != 1.0:
		_amplify_stride(anim, stride_amp)
		# Re-measure from the amplified tracks.
		var rk2 := {}
		for bname in rot_keys:
			var arr: Array = []
			var ti3 := -1
			for k in anim.get_track_count():
				if anim.track_get_type(k) == Animation.TYPE_ROTATION_3D \
						and String(anim.track_get_path(k).get_subname(0)) == bname:
					ti3 = k
					break
			for t in times:
				arr.append(anim.rotation_track_interpolate(ti3, t))
			rk2[bname] = arr
		_measure_native(anim, rk2, hips_pos, times)
	else:
		_measure_native(anim, rot_keys, hips_pos, times)
	return anim

## Lengthen stride/arm swing by amplifying limb deviation from each
## track's mean pose (knee/foot untouched: hyperextension risk).
func _amplify_stride(anim: Animation, amp: float) -> void:
	for ti in anim.get_track_count():
		if anim.track_get_type(ti) != Animation.TYPE_ROTATION_3D:
			continue
		var bone := String(anim.track_get_path(ti).get_subname(0))
		var a := 1.0
		if bone in ["LeftUpLeg", "RightUpLeg"]:
			a = amp
		elif bone in ["LeftArm", "RightArm"]:
			a = 1.0 + (amp - 1.0) * 0.8
		elif bone in ["Spine", "Spine1", "Spine2"]:
			a = 1.0 + (amp - 1.0) * 0.4
		if a == 1.0:
			continue
		var n := anim.track_get_key_count(ti)
		if n < 2:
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
			var q2: Quaternion = anim.track_get_key_value(ti, ki)
			anim.track_set_key_value(ti, ki,
					mean_q.slerp(q2, a).normalized())

## Foot-excursion native ground speed (same method as the existing
## stride-variant tuning: native = 2 * excursion / clip length).
## Target model faces +Z in skeleton space.
func _measure_native(anim: Animation, rot_keys: Dictionary,
		hips_pos: Array[Vector3], times: Array[float]) -> void:
	if anim.length <= 0.05 or rot_keys.is_empty():
		return
	var foot_min := Vector3.INF
	var foot_max := -Vector3.INF
	for i in times.size():
		var globals: Array[Transform3D] = []
		globals.resize(_tgt_skel.get_bone_count())
		for bi in _tgt_skel.get_bone_count():
			var bname := _tgt_skel.get_bone_name(bi)
			var rest := _tgt_skel.get_bone_rest(bi)
			var pos := hips_pos[i] if bname == "Hips" else rest.origin
			var rot := rest.basis.orthonormalized().get_rotation_quaternion()
			if rot_keys.has(bname):
				rot = (rot_keys[bname] as Array)[i]
			var local := Transform3D(Basis(rot), pos)
			var parent := _tgt_skel.get_bone_parent(bi)
			globals[bi] = local if parent < 0 else globals[parent] * local
		for fname in ["LeftFoot", "RightFoot"]:
			var fi := _tgt_skel.find_bone(fname)
			var rel := globals[fi].origin - hips_pos[i]
			foot_min = foot_min.min(rel)
			foot_max = foot_max.max(rel)
	var exc_fwd := foot_max.z - foot_min.z
	var exc_lat := foot_max.x - foot_min.x
	print("  NATIVE fwd=", snappedf(2.0 * exc_fwd / anim.length, 0.01),
			" lat=", snappedf(2.0 * exc_lat / anim.length, 0.01),
			" foot_y_range=", snappedf(foot_max.y - foot_min.y, 0.01))
