extends Node3D
## Program 3 / Phase B + Program 4 / Phase A2+B: held weapons.
##
## A2 (T-pose / floating pistol fix): the old rig attached the model to
## RightHand with identity rotation — measured hand-bone axes put the
## barrel pointing BACKWARD (+Z) and down, floating at the wrist, and
## the hero's "aim" action-pose overlay used the wrong arm-swing sign.
## Now: (1) grip basis solved numerically against the real skeleton so
## in the aim pose the barrel is exactly hero-forward and the grip sits
## in the palm; (2) carry/aim arm poses solved by grid search on hand
## targets (pose_solver2, Program 4) and applied every frame AFTER the
## AnimationPlayer (process_priority 60), blended from the live clip
## pose so locomotion legs/torso keep animating; (3) recoil kick.
##
## B (weapons realism): real travelling projectiles (visible tracer
## bodies, segment-raycast each physics step so they cannot tunnel),
## muzzle flash + smoke, ejected shell casings, impact dust/sparks and
## pooled bullet-hole decals. Damage/spread/falloff live in
## GameplayDirector; segment hit resolution is a Callable back into it.
## Program 7 Item 7: pistol/SMG/shotgun/rifle are DOWNLOADED
## Quaternius Ultimate Guns models (CC0 via Poly Pizza, see
## CREDITS.md; 978-1,930 tris, zero textures). Each is re-based
## numerically into weapon local space (grip top at origin, barrel
## -Z): model muzzle is +X with the grip at the origin, so a +90
## degree Y turn plus the per-weapon scale/offset in DOWNLOADED
## below lands the grip in the palm under the existing solved
## GRIP_BASIS — carry/aim poses, recoil and icons unchanged.
## Bat stays procedural; procedural guns remain as load fallback.

const W_FIST := 0
const W_PISTOL := 1
const W_SMG := 2
const W_SHOTGUN := 3
const W_BAT := 4
const W_RIFLE := 5 # Program 7: AR-style assault rifle (reference carry)
const WEAPON_ICONS := ["fist", "pistol", "smg", "shotgun", "bat", "rifle"]

# Solved pose eulers (rest_q * Quaternion.from_euler), Program 4 solver.
const POSE_R_CARRY := [Vector3(-0.15, 0.36, 0.53), Vector3(-0.61, 0.0, 0.09)]
const POSE_R_CARRY_BAT := [Vector3(0.34, -1.36, 0.11), Vector3(-0.61, 0.0, 0.07)]
# SHOOTFIX WS-B: aim arm raised +0.30 rad X (probe-measured: barrel
# pitched 16-20 deg down, hands at waist height, support hand could
# not reach the grip/forend). Barrel now level, hands chest height.
const POSE_R_AIM_PISTOL := [Vector3(1.02, 0.74, 1.12), Vector3(-0.61, 0.0, -0.05)]
# Long-gun aim: probe grid search (arm x / forearm x) for level
# barrel with the forend inside support-arm reach.
const POSE_R_AIM_LONG := [Vector3(0.43, 0.21, 1.26), Vector3(0.40, 0.0, -0.52)]
const POSE_L_AIM_PISTOL := [Vector3(1.36, -0.18, -0.93), Vector3(-0.61, 0.0, -0.10)]
const POSE_L_AIM_LONG := [Vector3(-0.09, -0.89, -1.55), Vector3(-0.61, 0.0, -0.08)]
# Program 5 item 7: two-handed LOW-READY carry for long guns (reference:
# rifle held diagonally across the body, both hands on, muzzle down-left,
# while walking/jogging — not dangling one-handed at the side). Solved
# numerically like the poses above (probe_item7c): right hand at hip
# height, barrel dir ~(-0.51,-0.17,-0.84), chest twisted 0.2 rad toward
# the weapon so the left wrist reaches the forend (arm-length limit:
# wrist ~0.13 m from forend point, fingers wrap it — same limit the
# existing aim pose has). Pistol/bat carry unchanged.
const POSE_R_CARRY_LONG := [Vector3(-0.072, -0.516, 0.66), Vector3(0.712, 0.0, 0.0)]
const POSE_L_CARRY_LONG := [Vector3(0.352, -0.624, -1.324), Vector3(-0.80, 0.0, -0.092)]
const POSE_CHEST_CARRY_LONG := Vector3(0.06, 0.20, 0.0) # Spine1 twist
# Grip basis in RightHand space: maps weapon axes (X side, Y up,
# Z rear / barrel -Z) onto the palm. Solved so the aim pose yields
# barrel == hero -Z, sights up. Offset puts the grip in the palm,
# not at the wrist joint.
const GRIP_BASIS := Basis(
	Vector3(0.997147, -0.074137, 0.014219),
	Vector3(-0.035503, -0.294341, 0.955041),
	Vector3(-0.066618, -0.952820, -0.296134))
const GRIP_OFFSET := Vector3(0.0, 0.085, 0.015)
# wid -> [path, uniform scale, offset]. Scales from measured GLB
# lengths (pistol 1.82, SMG 4.04, shotgun 5.78, rifle 5.17 model
# units) to real lengths (0.20 / 0.73 / 0.98 / 0.96 m); offsets put
# the grip top at the origin and the barrel line on the procedural
# muzzle heights, so set_weapon muzzle points stay true.
const DOWNLOADED := {
	# CARFIX WS-C: pistol 0.11 -> 0.135 (0.20 -> 0.246 m, full-size
	# service pistol) — at 0.20 m dark-on-dark it read as empty hand.
	# SHOOTFIX WS-B error 4: still small/unreadable in walk_shoot.mp4
	# from the chase camera. 0.135 -> 0.150 (0.273 m, long-slide
	# service pistol — large but real, not cartoon) and pushed
	# 12 mm forward / 4 mm up so the slide clears the fingers and
	# the silhouette reads past the hand; muzzle marker follows.
	1: ["res://Assets/Weapons/pistol_quaternius.glb", 0.150,
		Vector3(0.0, -0.012, 0.012)],
	2: ["res://Assets/Weapons/smg_quaternius.glb", 0.18,
		Vector3(0.0, -0.075, -0.016)],
	3: ["res://Assets/Weapons/shotgun_quaternius.glb", 0.17,
		Vector3(0.0, 0.052, 0.020)],
	5: ["res://Assets/Weapons/rifle_quaternius.glb", 0.185,
		Vector3(0.0, -0.068, 0.039)],
}

var _hero: Node3D = null
var _skel: Skeleton3D = null
var _attach: BoneAttachment3D = null
var _models: Dictionary = {}
var _current: int = W_FIST
var _muzzle: Marker3D = null
var _flash: Node3D = null
var _flash_light: OmniLight3D = null
var _flash_t: float = 0.0
var _weapon_visible: bool = true

# Pose state (driven by GameplayDirector each frame).
var pose_enabled: bool = false # on foot, weapon out, not seated/jumping
var aiming: bool = false
var swing_active: bool = false # melee swing overlay owns the arms
var _pose_weight: float = 0.0
var _aim_blend: float = 0.0
var _recoil: float = 0.0
var _recoil_vel: float = 0.0 # spring recovery (kick + settle, not linear decay)
var _recoil_visual: float = 0.0 # PROF WS-B peak-hold for camera micro-kick
var _bob_t: float = 0.0 # item 7: carry bob phase while moving
# WS-C anim overhaul: draw/holster/switch transition + reload pose +
# aim torso/head. _current is the TARGET weapon (director polls it
# every frame); _shown_weapon is the model actually in the hand, so a
# switch reads holster-dip -> swap -> draw-raise instead of a pop.
var _shown_weapon: int = W_FIST
var _trans_t: float = -1.0 # <0 idle; 0..0.38 transition clock
var _trans_dip: float = 0.0 # 0 raised .. 1 fully lowered (holstered)
var _model_base: Dictionary = {}
var transitions_started: int = 0
var transitions_completed: int = 0
var reloading_anim: bool = false
var reloads_seen: int = 0 # telemetry: reload poses started
var _was_reloading: bool = false
var reload_frac: float = 0.0 # 0 mag seated .. 1 reload complete
var _reload_manual_t: float = -1.0
var _reload_manual_dur: float = 1.0
var _crime_ref: Node = null
var _crime_poll_t: float = 0.0
var aim_pitch_smooth: float = 0.0 # torso/head pitch toward crosshair
# SHOOTFIX WS-B: staggered aim stance weight + support-hand IK weight
# (both smoothed; telemetry readable by harnesses).
var stance_weight: float = 0.0
var support_ik_weight: float = 0.0

# FX / projectile pools (fixed, no per-shot allocation).
var _projectiles: Array = []
var _impacts: Array = []
var _impact_idx: int = 0
var _smokes: Array = []
var _smoke_idx: int = 0
var _casings: Array = []
var _casing_idx: int = 0
var _decals: Array = []
var _decal_idx: int = 0
# P12 WS3 blood: pooled spray bursts + ground pools + wound decals.
var _blood: Array = []
var _blood_idx: int = 0
var _blood_ground: Array = []
var _blood_ground_idx: int = 0
var _wounds: Array = []
var _wound_idx: int = 0
var blood_bursts: int = 0
var blood_decals_placed: int = 0
# Phase 6 WS-B VFX: quality-tier particle scaling. Emitters are built
# once at High counts; amount_ratio scales live particle counts per
# tier (Low/Medium/High = 0.32/0.58/1.0) with no reallocations.
var _vfx_tier: int = 2
var _vfx_ratio: float = 1.0
var _vfx_emitters: Array = []
var _vfx_hooked: bool = false
var _flash_strength: float = 1.0
var _segment_cb: Callable # director: (a, b, proj) -> bool consumed
var projectiles_fired: int = 0
var projectiles_hit: int = 0

var _mat_blued: StandardMaterial3D
var _mat_steel: StandardMaterial3D
var _mat_polymer: StandardMaterial3D
var _mat_wood: StandardMaterial3D
var _mat_wood_dark: StandardMaterial3D
var _mat_grip: StandardMaterial3D
var _mat_brass: StandardMaterial3D
var _mat_red: StandardMaterial3D
var _mat_tan: StandardMaterial3D
var _mat_lens: StandardMaterial3D
var _mat_orange: StandardMaterial3D

func setup(p_hero: Node3D, segment_cb: Callable = Callable()) -> void:
	add_to_group("weapon_rig") # PROF WS-B: hero camera reads aim/recoil
	_hero = p_hero
	_segment_cb = segment_cb
	process_priority = 60 # after AnimationPlayer + director overlay
	_mat_blued = _mat(Color(0.07, 0.08, 0.10), 0.42, 0.65)
	_mat_steel = _mat(Color(0.46, 0.49, 0.54), 0.32, 0.8)
	_mat_polymer = _mat(Color(0.13, 0.13, 0.15), 0.85, 0.05)
	_mat_wood = _mat(Color(0.52, 0.33, 0.16), 0.72, 0.0)
	_mat_wood_dark = _mat(Color(0.36, 0.21, 0.10), 0.78, 0.0)
	_mat_grip = _mat(Color(0.10, 0.09, 0.08), 0.95, 0.0)
	_mat_brass = _mat(Color(0.72, 0.52, 0.18), 0.35, 0.85)
	_mat_red = _mat(Color(0.62, 0.10, 0.10), 0.6, 0.1)
	_mat_tan = _mat(Color(0.55, 0.44, 0.30), 0.85, 0.02) # FDE furniture
	_mat_orange = _mat(Color(0.85, 0.42, 0.10), 0.7, 0.0)
	_mat_lens = _mat(Color(0.10, 0.35, 0.42), 0.15, 0.4)
	_mat_lens.emission_enabled = true
	_mat_lens.emission = Color(0.15, 0.55, 0.65)
	_mat_lens.emission_energy_multiplier = 0.8
	_skel = _find_skeleton(_hero)
	_build_attach()
	_build_fx_pools()
	_vfx_hook_tier()
	set_weapon(W_FIST)

func _mat(c: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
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

func _cyl(parent: Node3D, r_top: float, r_bot: float, h: float, pos: Vector3, mat: Material, rot_deg := Vector3.ZERO, segs: int = 12) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

## Weapon local space: origin at grip top, barrel toward -Z, up +Y.
## Detailed procedural models: slide serrations, sights, trigger
## guard, rails, mags, wood furniture, bat tape — silhouettes read at
## third-person distance, ~25-40 shared-material primitives each.
func _build_weapon_model(wid: int) -> Node3D:
	if DOWNLOADED.has(wid):
		var spec: Array = DOWNLOADED[wid]
		if ResourceLoader.exists(str(spec[0])):
			var scene := load(str(spec[0])) as PackedScene
			if scene != null:
				var root := Node3D.new()
				root.name = "WeaponModel_%d" % wid
				var holder := Node3D.new()
				holder.name = "DownloadedGun"
				holder.rotation.y = PI * 0.5 # model +X muzzle -> -Z
				holder.scale = Vector3.ONE * float(spec[1])
				holder.position = spec[2]
				root.add_child(holder)
				var model := scene.instantiate() as Node3D
				holder.add_child(model)
				_polish_downloaded(model)
				return root
	var model := _build_weapon_model_procedural(wid)
	if wid == W_BAT:
		# P8-9: bat barrel (-Z) rotated up-back in weapon space so the
		# carry reads shoulder-ready instead of hanging by the leg with
		# the tip clipping toward the ground (Ashraf photo). Grip stays
		# at the origin/in the palm; swing overlay is arm-driven.
		model.rotation.x = 2.0
	return model

## Downloaded gun materials are near-black linear albedos; lift them
## toward the procedural palette so the guns read in daylight, and
## keep shadows off like the procedural builds.
func _polish_downloaded(n: Node) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.mesh != null:
			for si in range(mi.mesh.get_surface_count()):
				var m := mi.get_active_material(si)
				if m is StandardMaterial3D:
					var d := (m as StandardMaterial3D).duplicate() \
						as StandardMaterial3D
					# CARFIX WS-C: stronger lift (0.38 -> 0.52) so the
					# held gun separates from dark trousers/shadow.
					# SHOOTFIX WS-B error 4: lift a touch more and
					# keep some metalness so the slide catches light
					# against the hand from behind.
					d.albedo_color = d.albedo_color.lerp(
						Color(0.62, 0.64, 0.67), 0.58)
					d.roughness = clampf(d.roughness, 0.35, 0.8)
					d.metallic = maxf(d.metallic, 0.35)
					mi.set_surface_override_material(si, d)
	for c in n.get_children():
		_polish_downloaded(c)

func _build_weapon_model_procedural(wid: int) -> Node3D:
	var root := Node3D.new()
	root.name = "WeaponModel_%d" % wid
	match wid:
		W_PISTOL:
			_box(root, Vector3(0.042, 0.052, 0.205), Vector3(0, 0.048, -0.068), _mat_blued) # slide
			_box(root, Vector3(0.036, 0.030, 0.190), Vector3(0, 0.012, -0.060), _mat_steel) # frame rail
			for i in range(4): # rear slide serrations
				_box(root, Vector3(0.046, 0.040, 0.008), Vector3(0, 0.048, 0.018 - float(i) * 0.014), _mat_polymer)
			_box(root, Vector3(0.040, 0.125, 0.052), Vector3(0, -0.052, 0.018), _mat_grip, Vector3(13, 0, 0)) # grip
			_box(root, Vector3(0.046, 0.018, 0.060), Vector3(0, -0.118, 0.033), _mat_polymer, Vector3(13, 0, 0)) # mag base
			_box(root, Vector3(0.012, 0.034, 0.070), Vector3(0, -0.018, -0.058), _mat_blued) # trigger guard
			_box(root, Vector3(0.008, 0.030, 0.010), Vector3(0, -0.012, -0.038), _mat_steel, Vector3(18, 0, 0)) # trigger
			_box(root, Vector3(0.010, 0.026, 0.014), Vector3(0, 0.086, -0.158), _mat_steel) # front sight
			_box(root, Vector3(0.034, 0.020, 0.012), Vector3(0, 0.082, 0.028), _mat_blued) # rear sight
			_cyl(root, 0.013, 0.013, 0.030, Vector3(0, 0.048, -0.178), _mat_steel, Vector3(90, 0, 0)) # muzzle
			_box(root, Vector3(0.020, 0.024, 0.030), Vector3(0, 0.040, 0.045), _mat_steel) # hammer/beavertail
			_box(root, Vector3(0.030, 0.014, 0.120), Vector3(0, -0.006, -0.120), _mat_polymer) # accessory rail
			for i in range(3):
				_box(root, Vector3(0.034, 0.010, 0.010), Vector3(0, -0.012, -0.160 + float(i) * 0.040), _mat_steel)
			_box(root, Vector3(0.006, 0.085, 0.040), Vector3(0.022, -0.052, 0.018), _mat_wood_dark, Vector3(13, 0, 0)) # grip panel R
			_box(root, Vector3(0.006, 0.085, 0.040), Vector3(-0.022, -0.052, 0.018), _mat_wood_dark, Vector3(13, 0, 0)) # grip panel L
			_box(root, Vector3(0.008, 0.008, 0.008), Vector3(0, 0.092, -0.158), _mat_orange) # tritium front dot
			_cyl(root, 0.009, 0.009, 0.050, Vector3(0, 0.020, -0.010), _mat_steel, Vector3(0, 0, 90)) # takedown pin
		W_SMG:
			_box(root, Vector3(0.052, 0.082, 0.400), Vector3(0, 0.030, -0.110), _mat_blued) # receiver
			_box(root, Vector3(0.030, 0.018, 0.300), Vector3(0, 0.080, -0.110), _mat_polymer) # top rail
			for i in range(6):
				_box(root, Vector3(0.034, 0.010, 0.012), Vector3(0, 0.092, -0.235 + float(i) * 0.048), _mat_steel)
			_cyl(root, 0.021, 0.021, 0.150, Vector3(0, 0.042, -0.375), _mat_polymer, Vector3(90, 0, 0)) # suppressor
			_cyl(root, 0.014, 0.014, 0.040, Vector3(0, 0.042, -0.460), _mat_steel, Vector3(90, 0, 0))
			_box(root, Vector3(0.040, 0.190, 0.058), Vector3(0, -0.115, -0.085), _mat_polymer, Vector3(10, 0, 0)) # mag
			_box(root, Vector3(0.046, 0.020, 0.066), Vector3(0, -0.212, -0.068), _mat_blued, Vector3(10, 0, 0))
			_box(root, Vector3(0.038, 0.115, 0.048), Vector3(0, -0.052, 0.055), _mat_grip, Vector3(15, 0, 0)) # grip
			_box(root, Vector3(0.036, 0.105, 0.042), Vector3(0, -0.055, -0.235), _mat_grip, Vector3(-8, 0, 0)) # foregrip
			_box(root, Vector3(0.042, 0.062, 0.170), Vector3(0, 0.018, 0.165), _mat_polymer) # stock
			_box(root, Vector3(0.048, 0.085, 0.020), Vector3(0, 0.012, 0.255), _mat_grip) # butt pad
			_box(root, Vector3(0.012, 0.040, 0.014), Vector3(0, 0.105, -0.285), _mat_steel) # front sight post
			_cyl(root, 0.026, 0.026, 0.055, Vector3(0, 0.108, -0.020), _mat_blued, Vector3(90, 0, 0)) # red-dot body
			_box(root, Vector3(0.006, 0.006, 0.006), Vector3(0, 0.108, 0.010), _mat_red)
			_box(root, Vector3(0.010, 0.030, 0.060), Vector3(0, -0.022, 0.005), _mat_blued) # trigger guard
			_box(root, Vector3(0.008, 0.030, 0.090), Vector3(0.028, 0.045, -0.060), _mat_steel) # ejection port
			_box(root, Vector3(0.020, 0.014, 0.050), Vector3(0, 0.070, 0.105), _mat_steel) # charging handle
			_cyl(root, 0.012, 0.012, 0.060, Vector3(0, 0.010, 0.030), _mat_steel, Vector3(0, 0, 90)) # selector
			for i in range(4): # handguard vents
				_box(root, Vector3(0.056, 0.012, 0.018), Vector3(0, 0.005, -0.290 + float(i) * 0.045), _mat_grip)
			for i in range(3): # mag ribs
				_box(root, Vector3(0.044, 0.012, 0.062), Vector3(0, -0.070 - float(i) * 0.055, -0.078 + float(i) * 0.010), _mat_blued, Vector3(10, 0, 0))
		W_SHOTGUN:
			_cyl(root, 0.023, 0.023, 0.600, Vector3(0, 0.052, -0.255), _mat_blued, Vector3(90, 0, 0)) # barrel
			_cyl(root, 0.027, 0.027, 0.045, Vector3(0, 0.052, -0.545), _mat_steel, Vector3(90, 0, 0)) # choke
			_cyl(root, 0.017, 0.017, 0.460, Vector3(0, 0.008, -0.225), _mat_steel, Vector3(90, 0, 0)) # mag tube
			_cyl(root, 0.033, 0.033, 0.190, Vector3(0, 0.006, -0.330), _mat_wood, Vector3(90, 0, 0)) # pump
			for i in range(5): # pump ribs
				_cyl(root, 0.036, 0.036, 0.014, Vector3(0, 0.006, -0.400 + float(i) * 0.036), _mat_wood_dark, Vector3(90, 0, 0))
			_box(root, Vector3(0.052, 0.088, 0.200), Vector3(0, 0.022, 0.055), _mat_blued) # receiver
			_box(root, Vector3(0.048, 0.105, 0.300), Vector3(0, -0.028, 0.285), _mat_wood, Vector3(-9, 0, 0)) # stock
			_box(root, Vector3(0.052, 0.115, 0.024), Vector3(0, -0.052, 0.432), _mat_grip, Vector3(-9, 0, 0)) # butt pad
			_box(root, Vector3(0.038, 0.110, 0.048), Vector3(0, -0.058, 0.095), _mat_wood_dark, Vector3(17, 0, 0)) # grip
			_box(root, Vector3(0.010, 0.028, 0.058), Vector3(0, -0.030, 0.020), _mat_blued) # trigger guard
			_cyl(root, 0.007, 0.007, 0.020, Vector3(0, 0.085, -0.520), _mat_brass) # bead sight
			_box(root, Vector3(0.020, 0.012, 0.300), Vector3(0, 0.080, -0.300), _mat_steel) # vent rib
			for i in range(4): # side shell carrier, brass shells
				_cyl(root, 0.013, 0.013, 0.055, Vector3(0.034, 0.020, 0.005 + float(i) * 0.034), _mat_brass)
			_box(root, Vector3(0.008, 0.070, 0.150), Vector3(0.028, 0.020, 0.055), _mat_grip) # carrier plate
			_cyl(root, 0.010, 0.010, 0.058, Vector3(0, 0.045, 0.115), _mat_steel, Vector3(0, 0, 90)) # receiver pin
			_box(root, Vector3(0.030, 0.010, 0.110), Vector3(0, -0.028, -0.020), _mat_steel) # loading port
		W_BAT:
			_cyl(root, 0.043, 0.021, 0.780, Vector3(0, 0, -0.365), _mat_wood, Vector3(-90, 0, 0), 14) # barrel
			_cyl(root, 0.044, 0.044, 0.016, Vector3(0, 0, -0.752), _mat_wood_dark, Vector3(90, 0, 0), 14) # end cap
			for i in range(5): # grip tape rings
				_cyl(root, 0.0245, 0.0245, 0.026, Vector3(0, 0, -0.020 - float(i) * 0.034), _mat_grip, Vector3(90, 0, 0), 12)
			_cyl(root, 0.027, 0.027, 0.022, Vector3(0, 0, 0.038), _mat_wood_dark, Vector3(90, 0, 0), 12) # knob
			_cyl(root, 0.039, 0.036, 0.090, Vector3(0, 0, -0.560), _mat_red, Vector3(-90, 0, 0), 14) # brand band
			for i in range(4): # extra tape wraps up the handle
				_cyl(root, 0.026, 0.026, 0.020, Vector3(0, 0, -0.185 - float(i) * 0.032), _mat_red if i % 2 == 0 else _mat_grip, Vector3(90, 0, 0), 12)
			_box(root, Vector3(0.050, 0.012, 0.140), Vector3(0, 0.038, -0.620), _mat_wood_dark) # brand plate
			for i in range(4): # wood grain bands on barrel
				_cyl(root, 0.040 - float(i) * 0.004, 0.040 - float(i) * 0.004, 0.010, Vector3(0, 0, -0.430 - float(i) * 0.085), _mat_wood_dark, Vector3(90, 0, 0), 14)
		W_RIFLE:
			# AR-style assault rifle, ~0.95 m, reference silhouette:
			# flat-top receiver, railed handguard, curved mag, collapsible stock.
			_box(root, Vector3(0.052, 0.075, 0.240), Vector3(0, 0.045, -0.020), _mat_blued) # upper receiver
			_box(root, Vector3(0.048, 0.070, 0.200), Vector3(0, -0.020, 0.000), _mat_blued) # lower receiver
			_box(root, Vector3(0.034, 0.016, 0.520), Vector3(0, 0.092, -0.180), _mat_polymer) # top rail
			for i in range(9): # rail slots
				_box(root, Vector3(0.038, 0.010, 0.014), Vector3(0, 0.102, -0.400 + float(i) * 0.055), _mat_steel)
			_box(root, Vector3(0.056, 0.068, 0.300), Vector3(0, 0.038, -0.300), _mat_tan) # handguard
			for i in range(5): # handguard vents both sides
				_box(root, Vector3(0.060, 0.014, 0.024), Vector3(0, 0.020, -0.410 + float(i) * 0.055), _mat_grip)
			_cyl(root, 0.013, 0.013, 0.170, Vector3(0, 0.052, -0.530), _mat_steel, Vector3(90, 0, 0)) # barrel
			_cyl(root, 0.020, 0.020, 0.070, Vector3(0, 0.052, -0.620), _mat_blued, Vector3(90, 0, 0)) # muzzle brake
			for i in range(3): # brake slots
				_box(root, Vector3(0.044, 0.012, 0.010), Vector3(0, 0.052, -0.645 + float(i) * 0.024), _mat_grip)
			_box(root, Vector3(0.030, 0.055, 0.040), Vector3(0, 0.085, -0.460), _mat_blued) # gas block / front sight base
			_box(root, Vector3(0.008, 0.045, 0.010), Vector3(0, 0.128, -0.460), _mat_steel) # front post
			_box(root, Vector3(0.036, 0.030, 0.060), Vector3(0, 0.108, -0.060), _mat_blued) # optic mount
			_cyl(root, 0.028, 0.028, 0.085, Vector3(0, 0.140, -0.060), _mat_polymer, Vector3(90, 0, 0)) # red-dot body
			_cyl(root, 0.022, 0.022, 0.006, Vector3(0, 0.140, -0.105), _mat_lens, Vector3(90, 0, 0)) # lens
			_box(root, Vector3(0.006, 0.006, 0.006), Vector3(0, 0.140, -0.012), _mat_red) # dot
			_box(root, Vector3(0.008, 0.032, 0.100), Vector3(0.028, 0.055, -0.030), _mat_steel) # ejection port cover
			_cyl(root, 0.011, 0.011, 0.040, Vector3(0.035, 0.020, 0.055), _mat_steel, Vector3(0, 0, 90)) # forward assist
			_box(root, Vector3(0.046, 0.016, 0.040), Vector3(0, 0.068, 0.115), _mat_steel) # charging handle
			_cyl(root, 0.012, 0.012, 0.062, Vector3(0, -0.005, 0.045), _mat_steel, Vector3(0, 0, 90)) # selector
			_cyl(root, 0.010, 0.010, 0.058, Vector3(0, -0.030, -0.055), _mat_steel, Vector3(0, 0, 90)) # mag release pin
			_box(root, Vector3(0.042, 0.105, 0.062), Vector3(0, -0.095, -0.045), _mat_polymer, Vector3(8, 0, 0)) # mag upper
			_box(root, Vector3(0.042, 0.105, 0.062), Vector3(0, -0.185, -0.062), _mat_polymer, Vector3(16, 0, 0)) # mag curve
			_box(root, Vector3(0.048, 0.020, 0.070), Vector3(0, -0.240, -0.082), _mat_tan, Vector3(16, 0, 0)) # mag baseplate
			for i in range(3): # mag ribs
				_box(root, Vector3(0.046, 0.010, 0.066), Vector3(0, -0.120 - float(i) * 0.050, -0.052 - float(i) * 0.009), _mat_blued, Vector3(12, 0, 0))
			_box(root, Vector3(0.040, 0.120, 0.052), Vector3(0, -0.075, 0.070), _mat_tan, Vector3(18, 0, 0)) # pistol grip
			_box(root, Vector3(0.010, 0.032, 0.075), Vector3(0, -0.045, 0.005), _mat_blued) # trigger guard
			_box(root, Vector3(0.008, 0.034, 0.010), Vector3(0, -0.038, 0.020), _mat_steel, Vector3(16, 0, 0)) # trigger
			_cyl(root, 0.019, 0.019, 0.160, Vector3(0, 0.038, 0.190), _mat_steel, Vector3(90, 0, 0)) # buffer tube
			_box(root, Vector3(0.046, 0.085, 0.190), Vector3(0, 0.012, 0.320), _mat_tan, Vector3(-4, 0, 0)) # collapsible stock
			_box(root, Vector3(0.052, 0.120, 0.026), Vector3(0, -0.008, 0.420), _mat_grip, Vector3(-4, 0, 0)) # butt pad
			_box(root, Vector3(0.050, 0.022, 0.130), Vector3(0, 0.062, 0.315), _mat_polymer) # cheek riser
			_box(root, Vector3(0.038, 0.105, 0.046), Vector3(0, -0.055, -0.330), _mat_tan, Vector3(-8, 0, 0)) # foregrip
			_cyl(root, 0.009, 0.009, 0.030, Vector3(0.034, -0.010, -0.180), _mat_steel, Vector3(0, 0, 90)) # QD sling mount
	return root

func _find_skeleton(n: Node) -> Skeleton3D:
	if n == null:
		return null
	if n is Skeleton3D:
		return n as Skeleton3D
	for c in n.get_children():
		var r := _find_skeleton(c)
		if r != null:
			return r
	return null

func _build_attach() -> void:
	if _skel == null or _skel.find_bone("RightHand") < 0:
		var holder := Node3D.new()
		holder.name = "WeaponHolderFallback"
		holder.position = Vector3(0.32, 1.05, -0.15)
		_hero.add_child(holder)
		_fill_models(holder)
		return
	_attach = BoneAttachment3D.new()
	_attach.name = "WeaponBoneAttach"
	_attach.bone_name = "RightHand"
	_skel.add_child(_attach)
	# NOTE: BoneAttachment3D overwrites its own transform with the bone
	# pose every frame, so the grip basis must live on a child node.
	var grip := Node3D.new()
	grip.name = "GripOffset"
	grip.transform = Transform3D(GRIP_BASIS, GRIP_OFFSET)
	_attach.add_child(grip)
	_fill_models(grip)

func _fill_models(parent: Node3D) -> void:
	for wid in [W_PISTOL, W_SMG, W_SHOTGUN, W_BAT, W_RIFLE]:
		var m := _build_weapon_model(wid)
		m.visible = false
		parent.add_child(m)
		_models[wid] = m
		_model_base[wid] = m.transform
	_muzzle = Marker3D.new()
	_muzzle.name = "Muzzle"
	parent.add_child(_muzzle)
	# Phase 6 WS-B muzzle flash: procedural star-flash texture on two
	# crossed additive quads + soft core glow + light. Daytime-readable
	# (additive over bright sky/asphalt), decays over ~70 ms.
	_flash = Node3D.new()
	_flash.name = "MuzzleFlash"
	var fm := StandardMaterial3D.new()
	fm.albedo_texture = _flash_texture()
	fm.albedo_color = Color(1.0, 0.72, 0.30, 1.0)
	fm.emission_enabled = true
	fm.emission = Color(1.0, 0.58, 0.14)
	fm.emission_energy_multiplier = 6.0
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.cull_mode = BaseMaterial3D.CULL_DISABLED
	fm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	for i in range(2):
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.52, 0.52)
		mi.mesh = q
		mi.material_override = fm
		mi.rotation_degrees = Vector3(0, float(i) * 90.0, 0)
		mi.position = Vector3(0, 0, -0.16)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_flash.add_child(mi)
	var core := MeshInstance3D.new()
	var cq := QuadMesh.new()
	cq.size = Vector2(0.30, 0.30)
	core.mesh = cq
	var cm := fm.duplicate() as StandardMaterial3D
	cm.albedo_texture = _soft_texture()
	cm.albedo_color = Color(1.0, 0.85, 0.50, 0.95)
	core.material_override = cm
	core.position = Vector3(0, 0, -0.10)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash.add_child(core)
	_flash.visible = false
	parent.add_child(_flash)
	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(1.0, 0.72, 0.35)
	_flash_light.light_energy = 2.6
	_flash_light.omni_range = 7.0
	_flash_light.shadow_enabled = false
	_flash_light.visible = false
	parent.add_child(_flash_light)

# ============================================================ Phase 6 WS-B VFX
## Professional pooled particle VFX: one shared soft-sprite texture,
## per-kind shared process materials with colour ramps (fade in/out,
## no pop), scale curves (dust/smoke billow, sparks/blood shrink),
## damping and rotation. Emitters are fixed pools built once at High
## counts; the quality tier only moves amount_ratio, and no spawn
## path allocates or resizes a particle buffer per shot.

static var _soft_tex: ImageTexture = null
static var _splat_tex: ImageTexture = null
static var _hole_tex: ImageTexture = null
static var _flash_tex: ImageTexture = null

static func _gen_texture(kind: String) -> ImageTexture:
	var s := 96
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261216
	var blobs: Array = []
	for i in range(10):
		blobs.append(Vector3(rng.randf_range(0.28, 0.72),
			rng.randf_range(0.28, 0.72), rng.randf_range(0.14, 0.30)))
	for y in range(s):
		for x in range(s):
			var u := float(x) / float(s - 1) - 0.5
			var v := float(y) / float(s - 1) - 0.5
			var d := Vector2(u, v).length() * 2.0
			var ang := atan2(v, u)
			var a := 0.0
			match kind:
				"soft":
					a = clampf(1.0 - d, 0.0, 1.0)
					a = a * a * (3.0 - 2.0 * a)
					var n := 0.0
					for b in blobs:
						var bv := b as Vector3
						n = maxf(n, clampf(1.0 - Vector2(u + 0.5 - bv.x,
							v + 0.5 - bv.y).length() / bv.z, 0.0, 1.0))
					a *= 0.45 + 0.55 * n
				"splat":
					var edge := 0.62 + 0.20 * sin(ang * 3.0 + 1.7) \
						+ 0.13 * sin(ang * 7.0 + 0.4) \
						+ 0.08 * sin(ang * 13.0)
					a = clampf((edge - d) * 4.5, 0.0, 1.0)
					for b in blobs:
						var bv := b as Vector3
						var bd := Vector2(u + 0.5 - bv.x, v + 0.5 - bv.y).length()
						a = maxf(a, clampf(1.0 - bd / (bv.z * 0.35), 0.0, 1.0) * 0.9)
					a *= 0.82 + 0.18 * sin(ang * 21.0 + d * 9.0)
				"hole":
					a = clampf((0.30 - d) * 6.0, 0.0, 1.0)
					var crack := pow(absf(cos(ang * 4.0 + 0.6)), 24.0) \
						+ 0.7 * pow(absf(cos(ang * 3.0 - 1.1)), 30.0)
					a = maxf(a, crack * clampf(1.0 - d, 0.0, 1.0) * 0.75)
					a = maxf(a, clampf((0.62 - d) * 2.2, 0.0, 1.0) * 0.35)
				"flash":
					var core := clampf(1.0 - d * 1.6, 0.0, 1.0)
					var spikes := pow(absf(cos(ang * 2.0)), 6.0) * 0.85 \
						+ pow(absf(sin(ang * 3.0 + 0.5)), 10.0) * 0.55
					a = clampf(core * core + spikes * clampf(1.0 - d, 0.0, 1.0),
						0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(a, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)

static func _soft_texture() -> ImageTexture:
	if _soft_tex == null: _soft_tex = _gen_texture("soft")
	return _soft_tex

static func _splat_texture() -> ImageTexture:
	if _splat_tex == null: _splat_tex = _gen_texture("splat")
	return _splat_tex

static func _hole_texture() -> ImageTexture:
	if _hole_tex == null: _hole_tex = _gen_texture("hole")
	return _hole_tex

static func _flash_texture() -> ImageTexture:
	if _flash_tex == null: _flash_tex = _gen_texture("flash")
	return _flash_tex

func _ramp(points: Array) -> GradientTexture1D:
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

func _scale_curve(points: Array) -> CurveTexture:
	var c := Curve.new()
	for pt in points:
		c.add_point(Vector2(float(pt[0]), float(pt[1])))
	var t := CurveTexture.new()
	t.curve = c
	t.width = 64
	return t

## One shared process material per effect kind (emitters in a pool
## share it; direction comes from each emitter node's orientation,
## local +Y = emission axis). Ramp alpha fades particles in/out.
func _fx_process(ramp: Array, curve: Array, vel_min: float, vel_max: float,
		gravity: float, spread: float, damping: float,
		spin: float = 0.0, hue: float = 0.0) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = spread
	pm.initial_velocity_min = vel_min
	pm.initial_velocity_max = vel_max
	pm.gravity = Vector3(0, gravity, 0)
	pm.damping_min = damping * 0.7
	pm.damping_max = damping * 1.3
	pm.scale_min = 0.65
	pm.scale_max = 1.35
	pm.color_ramp = _ramp(ramp)
	pm.scale_curve = _scale_curve(curve)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -spin
	pm.angular_velocity_max = spin
	pm.hue_variation_min = -hue
	pm.hue_variation_max = hue
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.03
	return pm

func _fx_quad(size: Vector2, additive: bool, tex: Texture2D,
		streak: bool = false) -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = size
	var qm := StandardMaterial3D.new()
	qm.albedo_texture = tex
	qm.albedo_color = Color(1, 1, 1, 1)
	qm.vertex_color_use_as_albedo = true # particle ramp colour
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES if streak \
		else BaseMaterial3D.BILLBOARD_ENABLED
	qm.cull_mode = BaseMaterial3D.CULL_DISABLED
	qm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	if additive:
		qm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	quad.material = qm
	return quad

func _fx_emitter(amount: int, lifetime: float, pm: ParticleProcessMaterial,
		quad: QuadMesh, explosiveness: float = 0.92) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = lifetime
	p.one_shot = true
	p.explosiveness = explosiveness
	p.emitting = false
	p.local_coords = false
	p.process_material = pm
	p.draw_pass_1 = quad
	# Generous AABB: default particle AABB frustum-culls bursts whose
	# emitter origin leaves the screen while particles are visible.
	p.visibility_aabb = AABB(Vector3(-7, -7, -7), Vector3(14, 14, 14))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.amount_ratio = _vfx_ratio
	p.top_level = true
	add_child(p)
	_vfx_emitters.append(p)
	return p

func _vfx_hook_tier() -> void:
	if not is_inside_tree():
		return
	var settings := get_tree().get_first_node_in_group("settings")
	if settings == null:
		return # settings not up yet; retried from the process loop
	_vfx_hooked = true
	if "current_level" in settings:
		_apply_vfx_tier(int(settings.get("current_level")))
	if settings.has_signal("quality_changed") \
			and not settings.quality_changed.is_connected(_apply_vfx_tier):
		settings.quality_changed.connect(_apply_vfx_tier)

func _apply_vfx_tier(level: int) -> void:
	_vfx_tier = clampi(level, 0, 2)
	_vfx_ratio = [0.32, 0.58, 1.0][_vfx_tier]
	for p in _vfx_emitters:
		# FIX WS-A guard: amount_ratio exists only on GPUParticles3D.
		if is_instance_valid(p) and p is GPUParticles3D:
			(p as GPUParticles3D).amount_ratio = _vfx_ratio

## Harness/report introspection: tier, live-count scale, pool sizes.
func vfx_debug() -> Dictionary:
	var max_particles := 0
	for p in _vfx_emitters:
		if is_instance_valid(p) and p is GPUParticles3D:
			max_particles += int(round(float((p as GPUParticles3D).amount) \
				* (p as GPUParticles3D).amount_ratio))
	return {"tier": _vfx_tier, "ratio": _vfx_ratio,
		"emitters": _vfx_emitters.size(),
		"max_live_particles": max_particles,
		"projectiles": _projectiles.size(), "decals": _decals.size()}

## Orthonormal basis whose +Y axis points along d (particle axis).
func _basis_y_along(d: Vector3) -> Basis:
	var y := d.normalized()
	if y.length_squared() < 0.01:
		y = Vector3.UP
	var ref := Vector3.RIGHT if absf(y.dot(Vector3.RIGHT)) < 0.9 \
		else Vector3.FORWARD
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)

func _build_fx_pools() -> void:
	# Travelling projectiles: bright additive tracer body, pooled.
	var tmat := StandardMaterial3D.new()
	tmat.albedo_color = Color(1.0, 0.84, 0.42)
	tmat.emission_enabled = true
	tmat.emission = Color(1.0, 0.72, 0.26)
	tmat.emission_energy_multiplier = 7.0
	tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	tmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	var tracer_mesh := BoxMesh.new()
	tracer_mesh.size = Vector3(0.012, 0.012, 0.85)
	for i in range(28):
		var mi := MeshInstance3D.new()
		mi.mesh = tracer_mesh
		mi.material_override = tmat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		mi.top_level = true
		add_child(mi)
		_projectiles.append({"node": mi, "active": false, "vel": Vector3.ZERO,
			"pos": Vector3.ZERO, "dmg": 0.0, "wid": 0, "travelled": 0.0,
			"max_range": 60.0, "speed": 90.0})
	# Impacts: dust (world), sparks (metal/vehicle), puff (flesh).
	# Shared process material + quad per kind across the whole pool.
	var dust_pm := _fx_process(
		[[0.0, Color(0.78, 0.70, 0.57, 0.0)],
		 [0.18, Color(0.76, 0.68, 0.55, 0.80)],
		 [0.65, Color(0.70, 0.63, 0.52, 0.45)],
		 [1.0, Color(0.66, 0.60, 0.50, 0.0)]],
		[[0.0, 0.45], [0.5, 1.25], [1.0, 2.0]],
		1.3, 3.6, -2.4, 62.0, 2.6, 55.0, 0.02)
	var spark_pm := _fx_process(
		[[0.0, Color(1.0, 0.96, 0.82, 1.0)],
		 [0.35, Color(1.0, 0.76, 0.32, 1.0)],
		 [0.75, Color(0.95, 0.42, 0.10, 0.85)],
		 [1.0, Color(0.60, 0.16, 0.04, 0.0)]],
		[[0.0, 1.0], [1.0, 0.25]],
		2.6, 6.8, -11.0, 58.0, 0.5, 0.0, 0.015)
	spark_pm.particle_flag_align_y = true
	var flesh_pm := _fx_process(
		[[0.0, Color(0.62, 0.08, 0.07, 0.95)],
		 [0.6, Color(0.50, 0.05, 0.05, 0.80)],
		 [1.0, Color(0.38, 0.03, 0.03, 0.0)]],
		[[0.0, 0.9], [1.0, 0.4]],
		1.3, 3.6, -7.5, 55.0, 0.6, 40.0, 0.01)
	var dust_quad := _fx_quad(Vector2(0.20, 0.20), false, _soft_texture())
	var spark_quad := _fx_quad(Vector2(0.022, 0.17), true, _soft_texture(), true)
	var flesh_quad := _fx_quad(Vector2(0.14, 0.14), false, _soft_texture())
	for i in range(8):
		_impacts.append({
			"dust": _fx_emitter(26, 0.70, dust_pm, dust_quad),
			"spark": _fx_emitter(30, 0.42, spark_pm, spark_quad),
			"flesh": _fx_emitter(24, 0.52, flesh_pm, flesh_quad)})
	# Muzzle smoke: pale, billows and drifts up, fades out.
	var smoke_pm := _fx_process(
		[[0.0, Color(0.82, 0.84, 0.88, 0.0)],
		 [0.22, Color(0.80, 0.82, 0.86, 0.36)],
		 [0.7, Color(0.76, 0.78, 0.82, 0.20)],
		 [1.0, Color(0.74, 0.76, 0.80, 0.0)]],
		[[0.0, 0.4], [0.55, 1.5], [1.0, 2.6]],
		0.7, 1.7, 0.9, 34.0, 1.9, 70.0, 0.01)
	var smoke_quad := _fx_quad(Vector2(0.20, 0.20), false, _soft_texture())
	for i in range(4):
		_smokes.append(_fx_emitter(11, 1.15, smoke_pm, smoke_quad, 0.85))
	# Shell casings (shared mesh).
	var casing_mesh := CylinderMesh.new()
	casing_mesh.top_radius = 0.008
	casing_mesh.bottom_radius = 0.009
	casing_mesh.height = 0.032
	casing_mesh.radial_segments = 6
	for i in range(16):
		var mi2 := MeshInstance3D.new()
		mi2.mesh = casing_mesh
		mi2.material_override = _mat_brass
		mi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi2.visible = false
		mi2.top_level = true
		add_child(mi2)
		_casings.append({"node": mi2, "active": false, "vel": Vector3.ZERO,
			"spin": Vector3.ZERO, "t": 0.0, "floor_y": 0.0})
	# Bullet-hole decals: cracked-hole texture hugging the surface.
	var dmat := StandardMaterial3D.new()
	dmat.albedo_texture = _hole_texture()
	dmat.albedo_color = Color(0.10, 0.09, 0.09, 0.95)
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	dmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	dmat.render_priority = 2
	var decal_quad := QuadMesh.new()
	decal_quad.size = Vector2(0.13, 0.13)
	for i in range(40):
		var mi3 := MeshInstance3D.new()
		mi3.mesh = decal_quad
		mi3.material_override = dmat
		mi3.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi3.visible = false
		mi3.top_level = true
		add_child(mi3)
		_decals.append({"node": mi3, "t": 0.0})
	_build_blood_pools()

## Blood splatter pools (fixed, shared materials/textures): directional
## spray bursts, flat ground splats that linger, wound splats that
## follow the victim's body. Phase 6: irregular splat texture instead
## of solid squares; spray count scales via amount_ratio only.
func _build_blood_pools() -> void:
	var blood_pm := _fx_process(
		[[0.0, Color(0.66, 0.07, 0.06, 0.97)],
		 [0.55, Color(0.54, 0.05, 0.05, 0.88)],
		 [1.0, Color(0.40, 0.03, 0.03, 0.0)]],
		[[0.0, 0.95], [1.0, 0.38]],
		1.8, 4.9, -8.5, 36.0, 0.45, 30.0, 0.012)
	var blood_quad := _fx_quad(Vector2(0.105, 0.105), false, _soft_texture())
	for i in range(8):
		_blood.append(_fx_emitter(46, 0.60, blood_pm, blood_quad))
	var gmat := StandardMaterial3D.new()
	gmat.albedo_texture = _splat_texture()
	gmat.albedo_color = Color(0.36, 0.02, 0.02, 0.72)
	gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	gmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	gmat.render_priority = 1
	var ground_quad := QuadMesh.new()
	ground_quad.size = Vector2(0.85, 0.85)
	for i in range(28):
		var mi := MeshInstance3D.new()
		mi.mesh = ground_quad
		mi.material_override = gmat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		mi.top_level = true
		add_child(mi)
		_blood_ground.append({"node": mi, "t": 0.0, "s": 1.0})
	var wmat := StandardMaterial3D.new()
	wmat.albedo_texture = _splat_texture()
	wmat.albedo_color = Color(0.48, 0.03, 0.03, 0.88)
	wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	wmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	wmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	wmat.render_priority = 2
	var wound_quad := QuadMesh.new()
	wound_quad.size = Vector2(0.26, 0.30)
	for i in range(20):
		var mi2 := MeshInstance3D.new()
		mi2.mesh = wound_quad
		mi2.material_override = wmat
		mi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi2.visible = false
		mi2.top_level = true
		add_child(mi2)
		_wounds.append({"node": mi2, "t": 0.0, "target": null,
			"local": Vector3.ZERO})

## Blood splatter at a flesh hit: spray along the bullet's travel
## direction, a wound decal riding the victim, and a pool on the
## ground under/behind them. ground_y = victim's feet height.
func spawn_blood(pos: Vector3, dir: Vector3, target: Node3D = null,
		ground_y: float = -999.0, heavy: bool = false) -> void:
	var d := dir.normalized() if dir.length_squared() > 0.01 else Vector3.FORWARD
	var p := _blood[_blood_idx % _blood.size()] as GPUParticles3D
	_blood_idx += 1
	# Phase 6: shared process material; spray axis = emitter +Y along
	# the bullet's travel. Heavy hits use the full tier count, normal
	# hits 62% -- amount_ratio only, never a buffer-resizing amount=.
	p.global_transform = Transform3D(
		_basis_y_along(d + Vector3(0, 0.28, 0)), pos)
	p.amount_ratio = _vfx_ratio * (1.0 if heavy else 0.62)
	p.restart()
	p.emitting = true
	blood_bursts += 1
	if target != null and is_instance_valid(target):
		var slot: Dictionary = _wounds[_wound_idx % _wounds.size()]
		_wound_idx += 1
		slot["target"] = target
		slot["local"] = target.global_transform.affine_inverse() * pos
		slot["t"] = 8.0
		var wmi := slot["node"] as MeshInstance3D
		wmi.global_position = pos
		wmi.scale = Vector3.ONE * (1.25 if heavy else 1.0)
		wmi.visible = true
		blood_decals_placed += 1
	var gy := ground_y if ground_y > -900.0 else pos.y - 1.1
	var gslot: Dictionary = _blood_ground[_blood_ground_idx % _blood_ground.size()]
	_blood_ground_idx += 1
	var gmi := gslot["node"] as MeshInstance3D
	var flat := Vector3(d.x, 0, d.z)
	flat = flat.normalized() if flat.length_squared() > 0.01 else Vector3.FORWARD
	var gs := randf_range(0.7, 1.1) * (1.3 if heavy else 1.0)
	gslot["s"] = gs
	gslot["t"] = 22.0
	var gbasis := (Basis(Vector3.UP, atan2(flat.x, flat.z))
		* Basis(Vector3.RIGHT, -PI * 0.5)).scaled(Vector3(gs, gs * 1.5, 1.0))
	gmi.global_transform = Transform3D(gbasis,
		Vector3(pos.x + flat.x * 0.30, gy + 0.035, pos.z + flat.z * 0.30))
	gmi.visible = true
	blood_decals_placed += 1

func set_weapon(wid: int) -> void:
	if wid == _current and _trans_t < 0.0:
		_shown_weapon = wid
		_apply_weapon_visibility()
		_set_muzzle(wid)
		return
	_current = wid
	_set_muzzle(wid)
	if _models.is_empty():
		_shown_weapon = wid
		return
	# WS-C: animated switch. Holster the shown weapon (dip toward the
	# hip, muzzle down), swap models at the bottom, draw the new one
	# up with a small overshoot settle. Fists count too: gun -> fist
	# holsters, fist -> gun draws from the hip.
	_trans_t = 0.0
	transitions_started += 1

func _set_muzzle(wid: int) -> void:
	if _muzzle:
		match wid:
			W_PISTOL: _muzzle.position = Vector3(0, 0.060, -0.235)
			W_SMG: _muzzle.position = Vector3(0, 0.042, -0.45)
			W_SHOTGUN: _muzzle.position = Vector3(0, 0.052, -0.74)
			W_RIFLE: _muzzle.position = Vector3(0, 0.052, -0.67)
			_: _muzzle.position = Vector3(0, 0, -0.2)

func _apply_weapon_visibility() -> void:
	for k in _models.keys():
		(_models[k] as Node3D).visible = (int(k) == _shown_weapon) and _weapon_visible

## WS-C transition clock, driven from _process. Returns via _trans_dip.
func _update_weapon_transition(delta: float) -> void:
	if _trans_t < 0.0:
		_trans_dip = move_toward(_trans_dip, 0.0, delta * 8.0)
		# SHOOTFIX WS-B error 6: recoil travel used to live only in
		# the transition branch below, so in normal aim the model
		# never moved at all. Apply dip+recoil model offset every
		# frame: gun drives back along the barrel and the muzzle
		# rises, then the spring settles it.
		_apply_model_offset()
		return
	_trans_t += delta
	const HOLSTER := 0.14
	const DRAW := 0.24
	if _trans_t < HOLSTER:
		var k := _trans_t / HOLSTER
		_trans_dip = k * k * (3.0 - 2.0 * k)
	elif _trans_t < HOLSTER + DRAW:
		if _shown_weapon != _current:
			_shown_weapon = _current
			_apply_weapon_visibility()
		var k := (_trans_t - HOLSTER) / DRAW
		# Fast raise, slight overshoot past ready, settle.
		_trans_dip = clampf(1.0 - (1.0 - pow(1.0 - k, 3.0)) \
			- sin(k * PI) * 0.08, 0.0, 1.0)
	else:
		_trans_t = -1.0
		_trans_dip = 0.0
		_shown_weapon = _current
		_apply_weapon_visibility()
		transitions_completed += 1
	_apply_model_offset()

## Pose the shown model: lowered toward the hip + muzzle down while
## holstered; recoil drives it back along the barrel (+Z local) with
## muzzle rise (+X local rotation lifts the -Z barrel), scaled by
## weapon so a rifle shoves harder than a pistol. The spring in
## _process is the recovery.
func _apply_model_offset() -> void:
	if not _models.has(_shown_weapon):
		return
	var m := _models[_shown_weapon] as Node3D
	var base: Transform3D = _model_base.get(_shown_weapon, Transform3D.IDENTITY)
	var travel: float = {W_PISTOL: 0.070, W_SMG: 0.055, W_SHOTGUN: 0.100,
		W_RIFLE: 0.085}.get(_shown_weapon, 0.04)
	var rise: float = {W_PISTOL: 0.42, W_SMG: 0.30, W_SHOTGUN: 0.46,
		W_RIFLE: 0.36}.get(_shown_weapon, 0.2)
	var rc := clampf(_recoil, -0.1, 0.6)
	var off := Transform3D(
		Basis(Vector3.RIGHT, -0.85 * _trans_dip + rise * rc),
		Vector3(0.0, -0.20 * _trans_dip + 0.012 * rc,
			0.10 * _trans_dip + travel * rc))
	m.transform = base * off

## WS-C public reload trigger (director/crime also auto-detected).
func play_reload(dur: float) -> void:
	_reload_manual_dur = maxf(dur, 0.2)
	_reload_manual_t = 0.0
	# Register immediately: one huge low-fps delta must not eat the
	# whole pose before it is ever seen (measured in verification).
	reloading_anim = true
	reload_frac = 0.0
	reloads_seen += 1
	_was_reloading = true

func _note_reloading() -> void:
	if reloading_anim and not _was_reloading:
		reloads_seen += 1
	_was_reloading = reloading_anim

func _update_reload_state(delta: float) -> void:
	if _reload_manual_t >= 0.0:
		_reload_manual_t += delta
		reload_frac = clampf(_reload_manual_t / _reload_manual_dur, 0.0, 1.0)
		reloading_anim = reload_frac < 1.0
		if not reloading_anim:
			_reload_manual_t = -1.0
		return
	# Auto-detect: crime system owns _reloading/_reload_timer (director
	# arms it, crime completes it). Poll the sibling, throttled.
	_crime_poll_t -= delta
	if _crime_ref == null or not is_instance_valid(_crime_ref):
		if _crime_poll_t > 0.0:
			reloading_anim = false
			return
		_crime_poll_t = 0.5
		# Crime system is the hero's sibling under the scene root
		# (current_scene is null under test harnesses; sibling lookup
		# is also cheaper than a recursive tree search).
		if _hero != null and _hero.get_parent() != null:
			_crime_ref = _hero.get_parent().get_node_or_null("CrimePoliceWeaponSystem")
		if _crime_ref == null and is_inside_tree() and get_tree().current_scene != null:
			_crime_ref = get_tree().current_scene.find_child(
				"CrimePoliceWeaponSystem", true, false)
		if _crime_ref == null:
			reloading_anim = false
			return
	if "_reloading" in _crime_ref and bool(_crime_ref.get("_reloading")):
		var timer := float(_crime_ref.get("_reload_timer"))
		var dur := 1.05
		var ws: Array = _crime_ref.get("weapons")
		if _current >= 0 and _current < ws.size():
			dur = maxf(float((ws[_current] as Dictionary).get("reload_s", 1.05)), 0.2)
		reload_frac = clampf(1.0 - timer / dur, 0.0, 1.0)
		reloading_anim = true
	else:
		reloading_anim = false
		reload_frac = 0.0

func set_weapon_visible(v: bool) -> void:
	_weapon_visible = v
	_apply_weapon_visibility()

func current_weapon() -> int:
	return _current

func muzzle_world() -> Vector3:
	if _muzzle and is_instance_valid(_muzzle):
		return _muzzle.global_position
	return _hero.global_position + Vector3(0, 1.35, 0)

func barrel_dir_world() -> Vector3:
	if _muzzle and is_instance_valid(_muzzle):
		return -_muzzle.global_transform.basis.z.normalized()
	return Vector3.FORWARD

func play_muzzle_flash(strength: float = 1.0) -> void:
	if _flash == null:
		return
	_flash.position = _muzzle.position
	_flash.rotation_degrees.z = randf_range(0.0, 360.0)
	_flash.scale = Vector3.ONE * randf_range(0.85, 1.30) * strength
	_flash_light.light_energy = 2.6 * strength
	_flash_light.omni_range = 7.0 * strength
	_flash.visible = true
	_flash_light.position = _muzzle.position
	_flash_light.visible = true
	_flash_t = 0.07
	_flash_strength = strength
	var smoke := _smokes[_smoke_idx % _smokes.size()] as GPUParticles3D
	_smoke_idx += 1
	smoke.global_transform = Transform3D(
		_basis_y_along(barrel_dir_world() * 0.85 + Vector3.UP * 0.45),
		muzzle_world() + barrel_dir_world() * 0.18)
	smoke.restart()
	smoke.emitting = true

func add_recoil(amount: float) -> void:
	# Spring impulse: fast kick, damped settle (overshoot-free).
	_recoil_vel += amount * 16.0

## PROF WS-B telemetry for the hero camera micro-kick + harnesses.
## Peak-held so the camera nudge survives long frames (15 fps
## capture / low-end phones) instead of decaying inside one frame.
func recoil_value() -> float:
	return _recoil_visual

func aim_blend_value() -> float:
	return _aim_blend

func weapon_part_count(wid: int) -> int:
	var m: Node = _models.get(wid)
	if m == null:
		return 0
	var n := 0
	var stack: Array = [m]
	while not stack.is_empty():
		var c: Node = stack.pop_back()
		for k in c.get_children():
			stack.append(k)
		if c is MeshInstance3D:
			n += 1
	return n

func weapon_icon_path(wid: int) -> String:
	return "res://Assets/UI/Weapons/%s.png" % WEAPON_ICONS[clampi(wid, 0, 5)]

## Spawn a real travelling projectile. Hit resolution is delegated:
## _segment_cb(a, b, proj_dict) -> true when the segment hit something
## (director applies damage/falloff/headshot + impact FX there).
func spawn_projectile(from_pos: Vector3, dir: Vector3, speed: float,
		dmg: float, wid: int, max_range: float) -> void:
	for slot in _projectiles:
		if bool(slot["active"]):
			continue
		slot["active"] = true
		slot["pos"] = from_pos
		slot["vel"] = dir.normalized() * speed
		slot["speed"] = speed
		slot["dmg"] = dmg
		slot["wid"] = wid
		slot["travelled"] = 0.0
		slot["max_range"] = max_range
		var mi := slot["node"] as MeshInstance3D
		mi.global_position = from_pos
		mi.look_at(from_pos + dir, Vector3.UP)
		# P13 WS3: longer tracer so the eye can follow the round
		# exactly to the crosshair point / impact.
		mi.scale = Vector3(1.3, 1.3, 1.5 if wid == W_RIFLE else (0.65 if wid == W_SHOTGUN else 1.15))
		mi.visible = true
		projectiles_fired += 1
		return

## Compatibility for Gang/Police systems (unowned callers): their shots
## resolve damage themselves; this spawns the same travelling tracer
## body visual-only, stopping at the authored end point.
func spawn_tracer(from_pos: Vector3, to_pos: Vector3) -> void:
	var d := to_pos - from_pos
	if d.length() < 0.3:
		return
	spawn_projectile(from_pos, d.normalized(), 95.0, 0.0, -1, d.length())

func eject_casing(from_pos: Vector3, right_dir: Vector3, up_dir: Vector3, shell: bool = false) -> void:
	var slot: Dictionary = _casings[_casing_idx % _casings.size()]
	_casing_idx += 1
	slot["active"] = true
	slot["t"] = 0.0
	slot["floor_y"] = from_pos.y - 1.42
	slot["vel"] = right_dir * randf_range(1.1, 1.7) + up_dir * randf_range(1.6, 2.3) \
		+ Vector3(randf_range(-0.2, 0.2), 0, randf_range(-0.2, 0.2))
	slot["spin"] = Vector3(randf_range(-14, 14), randf_range(-14, 14), randf_range(-14, 14))
	var mi := slot["node"] as MeshInstance3D
	mi.global_position = from_pos
	mi.scale = Vector3(1.7, 2.1, 1.7) if shell else Vector3.ONE
	mi.visible = true

## kind: "dust" | "spark" | "flesh"
func spawn_impact(pos: Vector3, normal: Vector3, kind: String = "dust") -> void:
	var set_: Dictionary = _impacts[_impact_idx % _impacts.size()]
	_impact_idx += 1
	var p := set_.get(kind, set_["dust"]) as GPUParticles3D
	# Phase 6: emitter +Y IS the cone axis, so wall impacts spray out
	# of the wall (the old looking_at basis kept the cone near world
	# up regardless of the surface normal).
	var n := normal.normalized()
	if n.length_squared() < 0.01:
		n = Vector3.UP
	p.global_transform = Transform3D(_basis_y_along(n), pos + n * 0.04)
	p.restart()
	p.emitting = true
	if kind != "flesh":
		_spawn_decal(pos, normal)

func _spawn_decal(pos: Vector3, normal: Vector3) -> void:
	var slot: Dictionary = _decals[_decal_idx % _decals.size()]
	_decal_idx += 1
	var mi := slot["node"] as MeshInstance3D
	var n := normal.normalized()
	if n.length_squared() < 0.01:
		n = Vector3.UP
	mi.global_position = pos + n * 0.015
	mi.look_at(pos + n * 2.0, Vector3.UP if absf(n.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT)
	mi.rotate_object_local(Vector3.FORWARD, randf_range(0.0, TAU))
	mi.visible = true
	slot["t"] = 25.0

func _physics_process(delta: float) -> void:
	for slot in _projectiles:
		if not bool(slot["active"]):
			continue
		var a: Vector3 = slot["pos"]
		var step: Vector3 = (slot["vel"] as Vector3) * delta
		var b := a + step
		var consumed := false
		if int(slot["wid"]) >= 0 and _segment_cb.is_valid():
			consumed = bool(_segment_cb.call(a, b, slot))
		if consumed:
			slot["active"] = false
			(slot["node"] as MeshInstance3D).visible = false
			projectiles_hit += 1
			continue
		slot["pos"] = b
		slot["travelled"] = float(slot["travelled"]) + step.length()
		var mi := slot["node"] as MeshInstance3D
		mi.global_position = b
		if float(slot["travelled"]) >= float(slot["max_range"]):
			slot["active"] = false
			mi.visible = false

func _process(delta: float) -> void:
	_recoil_visual = maxf(clampf(_recoil, 0.0, 0.6),
		_recoil_visual - delta * 1.4)
	# CARFIX WS-C visibility self-heal: the model in the hand must
	# always match the selected weapon once no switch transition is
	# running (a stuck/half transition read as "label says Pistol,
	# no gun in hand").
	if _trans_t < 0.0 and _shown_weapon != _current:
		_shown_weapon = _current
		_apply_weapon_visibility()
	_update_weapon_transition(delta)
	_update_reload_state(delta)
	_note_reloading()
	if not _vfx_hooked:
		_vfx_hook_tier()
	if _flash_t > 0.0:
		_flash_t -= delta
		# Decay instead of a hard cut: light and star shrink together.
		var fk := clampf(_flash_t / 0.07, 0.0, 1.0)
		if _flash_light:
			_flash_light.light_energy = 2.6 * _flash_strength * fk
		if _flash_t <= 0.0:
			if _flash: _flash.visible = false
			if _flash_light: _flash_light.visible = false
	# Casings.
	for slot in _casings:
		if not bool(slot["active"]):
			continue
		slot["t"] = float(slot["t"]) + delta
		var mi := slot["node"] as MeshInstance3D
		var vel: Vector3 = slot["vel"]
		vel.y -= 9.8 * delta
		var p := mi.global_position + vel * delta
		if p.y < float(slot["floor_y"]):
			p.y = float(slot["floor_y"])
			vel.y = absf(vel.y) * 0.35
			vel.x *= 0.6
			vel.z *= 0.6
			slot["spin"] = (slot["spin"] as Vector3) * 0.4
		slot["vel"] = vel
		mi.global_position = p
		var sp: Vector3 = slot["spin"]
		mi.rotate_x(sp.x * delta)
		mi.rotate_y(sp.y * delta)
		mi.rotate_z(sp.z * delta)
		if float(slot["t"]) > 1.6:
			slot["active"] = false
			mi.visible = false
	# Decals fade by shrinking at end of life.
	for slot in _decals:
		if float(slot["t"]) > 0.0:
			slot["t"] = float(slot["t"]) - delta
			if float(slot["t"]) <= 0.0:
				(slot["node"] as MeshInstance3D).visible = false
	# P12 WS3 blood decal lifetimes (ground pools linger, then shrink).
	for slot in _blood_ground:
		if float(slot["t"]) > 0.0:
			slot["t"] = float(slot["t"]) - delta
			var gmi := slot["node"] as MeshInstance3D
			if float(slot["t"]) <= 0.0:
				gmi.visible = false
			elif float(slot["t"]) < 2.0:
				var k := clampf(float(slot["t"]) / 2.0, 0.01, 1.0)
				gmi.scale = Vector3(k, k, k)
	for slot in _wounds:
		if float(slot["t"]) > 0.0:
			slot["t"] = float(slot["t"]) - delta
			var wmi := slot["node"] as MeshInstance3D
			var tgt = slot["target"]
			if float(slot["t"]) <= 0.0 or tgt == null \
					or not is_instance_valid(tgt):
				wmi.visible = false
				slot["t"] = 0.0
			else:
				wmi.global_position = (tgt as Node3D).global_transform \
					* (slot["local"] as Vector3)
	_apply_pose(delta)
	# Damped recoil spring, integrated AFTER the pose (PROF WS-B):
	# the pose renders the recoil state at frame start, so a shot's
	# kick is never integrated away before it is drawn — at 15 fps
	# (and on low-end phones) muzzle rise/shoulder kick hold across
	# 2-3 frames instead of vanishing inside one long frame.
	# Stiffness 110 / damping 12.5: peaks ~0.15 s, settles ~0.45 s.
	# Substepped: explicit Euler at low frame rates blew the spring
	# to its clamp; stable at any frame rate now.
	var steps := clampi(int(ceil(delta / (1.0 / 120.0))), 1, 40)
	var sdt := delta / float(steps)
	for i in steps:
		_recoil_vel += (-110.0 * _recoil - 12.5 * _recoil_vel) * sdt
		_recoil = clampf(_recoil + _recoil_vel * sdt, -0.25, 1.6)

## Carry/aim arm poses blended from the live clip pose. Runs at
## process_priority 60, after AnimationPlayer (0) and the director's
## swing overlay (50), so it adds to locomotion instead of fighting it.
func _apply_pose(delta: float) -> void:
	if _skel == null:
		return
	var want_weight := 1.0 if (pose_enabled and _current != W_FIST and not swing_active) else 0.0
	_pose_weight = move_toward(_pose_weight, want_weight, delta * 6.0)
	_aim_blend = move_toward(_aim_blend, 1.0 if aiming else 0.0, delta * 7.0)
	var is_long := _current in [W_SMG, W_SHOTGUN, W_RIFLE]
	var is_gun := _current in [W_PISTOL, W_SMG, W_SHOTGUN, W_RIFLE]
	var hero_spd := 0.0
	if _hero != null and is_instance_valid(_hero) and "velocity" in _hero:
		var hv0: Vector3 = _hero.get("velocity")
		hero_spd = Vector2(hv0.x, hv0.z).length()
	# SHOOTFIX WS-B error 3: athletic staggered stance while aiming
	# near-stationary (aim-strafe keeps locomotion legs). Fades with
	# ground speed; ProceduralBody releases foot plant-locks to match.
	var want_stance := 0.0
	if is_gun and pose_enabled and not reloading_anim:
		want_stance = _aim_blend * _pose_weight \
			* (1.0 - smoothstep(0.55, 1.7, hero_spd))
	stance_weight = move_toward(stance_weight, want_stance, delta * 5.0)
	if _hero != null and is_instance_valid(_hero) \
			and "procedural_body" in _hero:
		var pb = _hero.get("procedural_body")
		if pb != null and pb.has_method("set_aim_stance"):
			pb.call("set_aim_stance", stance_weight)
	# SHOOTFIX WS-B errors 4/6: support-hand IK weight. Pistol: left
	# hand joins the grip only on aim. Long guns: left hand stays on
	# the forend in low-ready carry and aim. Reload owns the hand.
	var want_ik := 0.0
	if is_gun and pose_enabled and not reloading_anim and not swing_active:
		want_ik = _pose_weight * (_aim_blend if _current == W_PISTOL else 1.0)
	support_ik_weight = move_toward(support_ik_weight, want_ik, delta * 6.0)
	if _pose_weight <= 0.001:
		return
	var carry: Array = POSE_R_CARRY_BAT if _current == W_BAT else (POSE_R_CARRY_LONG if is_long else POSE_R_CARRY)
	var aim_r: Array = POSE_R_AIM_LONG if is_long else POSE_R_AIM_PISTOL
	var aim_l: Array = POSE_L_AIM_LONG if is_long else POSE_L_AIM_PISTOL
	# SHOOTFIX WS-B error 6: recoil kick was _recoil * 0.10 rad —
	# with the director's impulse the spring peaks near 0.3, so the
	# arm moved ~1.7 degrees: invisible. Per-weapon arm kick now
	# peaks ~7-10 degrees of muzzle rise with elbow absorption,
	# capped so sustained rifle fire climbs and settles instead of
	# pointing at the sky.
	# PROF WS-B: kick up ~30% (with the slower spring the arm rise
	# peaks ~10-12 deg and holds across 15 fps frames).
	var kick_k: float = {W_PISTOL: 0.68, W_SMG: 0.46, W_SHOTGUN: 0.60,
		W_RIFLE: 0.52}.get(_current, 0.3)
	var kick := clampf(_recoil, -0.1, 0.6) * kick_k
	# Item 7: weapon bob tied to ground speed while carrying (not aiming):
	# the gun rides the stride instead of gliding rigidly.
	var bob := Vector3.ZERO
	if _hero != null and is_instance_valid(_hero) and _aim_blend < 0.5:
		var spd := hero_spd
		if spd > 0.4:
			_bob_t += delta * (3.0 + spd * 1.35)
			var bk := clampf(spd / 7.0, 0.0, 1.0) * (1.0 - _aim_blend * 2.0)
			bob = Vector3(sin(_bob_t) * 0.045, 0.0, cos(_bob_t) * 0.030) * bk
	var dip_arm := Vector3(-0.55 * _trans_dip, 0.0, 0.18 * _trans_dip)
	# CARFIX WS-C low-ready pistol carry: the old carry hung the
	# pistol behind the thigh where the chase camera cannot see it
	# (WEAPON label said Pistol, hand read empty). Blend the right
	# arm 38% toward the solved aim pose while walking so the gun
	# rides forward of the leg, muzzle forward-down; the left hand
	# still joins only on a real aim.
	var r_blend := _aim_blend
	if _current == W_PISTOL:
		r_blend = maxf(_aim_blend, 0.38)
	_blend_bone("RightArm", (carry[0] as Vector3).lerp(aim_r[0], r_blend) + Vector3(-kick, 0, kick * 0.4) + bob + dip_arm, _pose_weight)
	_blend_bone("RightForeArm", (carry[1] as Vector3).lerp(aim_r[1], r_blend) + Vector3(kick * 0.6, 0, 0), _pose_weight)
	# PROF WS-B eye-level aim (probe_full5 grid solve in the full
	# scene, genuine touch AIM): the solved euler poses sat at chest
	# height (pistol hand 1.06 m vs head 1.59 m, barrel -17 deg and
	# yawed 25 deg off forward; rifle hand 1.02 m, barrel yawed
	# ~49 deg). These additive offsets raise the hands to
	# chin/shoulder height with the barrel level and forward:
	# pistol hand 1.33 m, barrel pitch +2 deg, dot 0.97, support
	# reach 0.49 m inside the 0.58 m arm. Scaled by aim blend only,
	# so carry poses are unchanged.
	if _aim_blend > 0.01 and is_gun:
		# Rifle yaw solve (probe_rifle_yaw): arm Y twist is what
		# un-yaws the barrel (dot 0.55 -> 0.95, pitch +2 deg, hand
		# 1.23 m, support reach 0.45 m); arm X pushed a touch past
		# the solved 0.45 for height. SMG/shotgun share the long
		# pose and offset (not separately solved).
		var eye_off_r := Vector3(0.58, 0.0, 0.23) if _current == W_PISTOL \
			else Vector3(0.70, -0.75, 0.45)
		var eye_off_f := Vector3(0.04, 0.0, 0.0) if _current == W_PISTOL \
			else Vector3(-0.30, 0.45, -0.15)
		_offset_bone("RightArm", eye_off_r, _pose_weight * _aim_blend)
		_offset_bone("RightForeArm", eye_off_f, _pose_weight * _aim_blend)
	if is_long:
		# Two-handed low-ready in carry, blending to the aim grip; chest
		# twist releases as aim comes up.
		_blend_bone("LeftArm", (POSE_L_CARRY_LONG[0] as Vector3).lerp(aim_l[0], _aim_blend) + bob * 0.8, _pose_weight)
		_blend_bone("LeftForeArm", (POSE_L_CARRY_LONG[1] as Vector3).lerp(aim_l[1], _aim_blend), _pose_weight)
		_blend_bone("Spine1", POSE_CHEST_CARRY_LONG, _pose_weight * (1.0 - _aim_blend) * 0.85)
	elif _aim_blend > 0.01:
		# Pistol: left hand joins only when aiming; in carry it swings.
		_blend_bone("LeftArm", aim_l[0], _pose_weight * _aim_blend)
		_blend_bone("LeftForeArm", aim_l[1], _pose_weight * _aim_blend)
	# SHOOTFIX WS-B error 3: staggered athletic stance over the clip
	# (left foot forward, right foot back heel-raised, both knees
	# bent, pelvis dropped, hips bladed, spine counter-twist + lean
	# into the gun). Signs measured on this rig: +X thigh/arm
	# forward, knee fold -X, spine +X lean, foot +X dorsiflex.
	if stance_weight > 0.01:
		var sw := stance_weight
		_offset_bone("Hips", Vector3(0.10, -0.16, 0.02), sw)
		_offset_bone("LeftUpLeg", Vector3(0.50, 0.0, 0.09), sw)
		_offset_bone("LeftLeg", Vector3(-0.62, 0.0, 0.0), sw)
		_offset_bone("LeftFoot", Vector3(0.12, 0.0, 0.0), sw)
		_offset_bone("RightUpLeg", Vector3(-0.48, 0.0, -0.11), sw)
		_offset_bone("RightLeg", Vector3(-0.16, 0.0, 0.0), sw)
		_offset_bone("RightFoot", Vector3(-0.52, 0.0, 0.0), sw)
		_offset_bone("Spine", Vector3(0.07, 0.09, 0.0), sw)
		_offset_bone("Spine1", Vector3(0.06, 0.07, 0.0), sw)
		var hips_idx := _skel.find_bone("Hips")
		if hips_idx >= 0:
			var scale_y := _skel.global_transform.basis.get_scale().y
			var pos := _skel.get_bone_pose_position(hips_idx)
			pos.y -= 0.055 * sw / maxf(scale_y, 0.01)
			_skel.set_bone_pose_position(hips_idx, pos)
	# SHOOTFIX WS-B errors 4/6: support hand pinned to the weapon by
	# analytic two-bone IK (same solver family as ProceduralBody's
	# hand hook, solved here same-frame after the arm pose so the
	# hand rides recoil instead of lagging a frame behind it). The
	# solved euler poses above remain the base the IK corrects from.
	# PROF WS-B reach: blade the chest and protract the support
	# shoulder in aim so the left hand can actually wrap the
	# forend/grip (shoulder comes ~8-10 cm forward) instead of the
	# IK clamping short. Applied before the IK solve.
	if _aim_blend > 0.01 and is_gun:
		var aw2 := _pose_weight * _aim_blend
		_offset_bone("Spine1", Vector3(0.0, 0.10, 0.0), aw2)
		_offset_bone("LeftShoulder", Vector3(0.22, 0.0, 0.0), aw2)
	if support_ik_weight > 0.01 and is_gun:
		_solve_support_hand(support_ik_weight)
	_apply_aim_torso_head(delta)
	if reloading_anim and pose_enabled:
		_apply_reload_pose()

## Support-hand grip point in weapon-model local space (origin at
## grip top, barrel -Z): pistol = left palm wrapping the grip under
## the right hand; long guns = forend/pump/foregrip underside.
func _support_grip_local() -> Vector3:
	# PROF WS-B: grip points pulled rearward to where a support hand
	# actually holds at eye-level aim (rear handguard / magwell edge,
	# pump rear) — the old forend point sat beyond support-arm reach
	# (wrist 0.33 m short, FAIL). Still on the handguard, not the mag.
	match _current:
		W_PISTOL: return Vector3(-0.025, -0.020, 0.030)
		W_SMG: return Vector3(0.0, -0.045, -0.170)
		W_SHOTGUN: return Vector3(0.0, -0.020, -0.240)
		W_RIFLE: return Vector3(0.0, -0.035, -0.185)
	return Vector3.ZERO

## PROF WS-B: where the left WRIST belongs so the palm/fingers wrap
## the grip point. The old IK pinned the wrist joint itself onto the
## forend — anatomically wrong (hand extends ~9 cm past the wrist)
## and unreachable, so the solver clamped short and the hand floated
## off the gun. Wrist now sits below/behind (long guns) or
## left/below/behind (pistol two-hand wrap) the grip point.
func _support_wrist_local() -> Vector3:
	var g := _support_grip_local()
	if _current == W_PISTOL:
		return g + Vector3(-0.050, -0.050, 0.050)
	return g + Vector3(0.0, -0.075, 0.050)

func _bone_world_pos(bone_name: String) -> Vector3:
	var idx := _skel.find_bone(bone_name)
	return _skel.global_transform \
		* _skel.get_bone_global_pose(idx).origin

## Grip point in world space, computed from the fresh RightHand bone
## pose (the BoneAttachment node transform lags a frame behind pose
## changes, which would make the support hand swim during recoil).
func support_grip_world() -> Vector3:
	var local := _support_grip_local()
	if _attach == null or not _models.has(_shown_weapon):
		return _muzzle.global_position if _muzzle else Vector3.ZERO
	var rh_idx := _skel.find_bone("RightHand")
	var m := _models[_shown_weapon] as Node3D
	var xf := _skel.global_transform \
		* _skel.get_bone_global_pose(rh_idx) \
		* Transform3D(GRIP_BASIS, GRIP_OFFSET) * m.transform
	return xf * local

## Wrist target in world space (see _support_wrist_local).
func support_wrist_world() -> Vector3:
	var local := _support_wrist_local()
	if _attach == null or not _models.has(_shown_weapon):
		return support_grip_world()
	var rh_idx := _skel.find_bone("RightHand")
	var m := _models[_shown_weapon] as Node3D
	var xf := _skel.global_transform \
		* _skel.get_bone_global_pose(rh_idx) \
		* Transform3D(GRIP_BASIS, GRIP_OFFSET) * m.transform
	return xf * local

func _solve_support_hand(weight: float) -> void:
	var target := support_wrist_world()
	var shoulder := _bone_world_pos("LeftArm")
	var elbow := _bone_world_pos("LeftForeArm")
	var hand := _bone_world_pos("LeftHand")
	var len1 := shoulder.distance_to(elbow)
	var len2 := elbow.distance_to(hand)
	var to_target := target - shoulder
	if to_target.length_squared() < 0.001 or len1 < 0.01 or len2 < 0.01:
		return
	var dist := clampf(to_target.length(), 0.05, len1 + len2 - 0.012)
	var dir := to_target.normalized()
	var clamped := shoulder + dir * dist
	# Elbow pole: down + out to the left + back (support elbow tucked
	# under the gun, never winged up or locked straight).
	var pole := Vector3(0.0, -0.55, 0.55)
	if _hero != null and is_instance_valid(_hero) \
			and "model_root" in _hero:
		var mr: Node3D = _hero.get("model_root") as Node3D
		if mr != null:
			var b: Basis = mr.global_transform.basis
			pole = b.z * 0.55 - b.x * 0.45 + Vector3.DOWN * 0.55
	var perp := pole - dir * pole.dot(dir)
	if perp.length_squared() < 0.001:
		perp = Vector3.DOWN - dir * dir.y
	perp = perp.normalized()
	var cos_a := clampf((len1 * len1 + dist * dist - len2 * len2)
		/ (2.0 * len1 * dist), -1.0, 1.0)
	var a1 := acos(cos_a)
	var upper_dir := dir * cos(a1) + perp * sin(a1)
	var rw := _aim_bone_world("LeftArm", elbow - shoulder, upper_dir, weight)
	var elbow_new := shoulder + (rw * (elbow - shoulder))
	var fore_dir := (clamped - elbow_new).normalized()
	_aim_bone_world("LeftForeArm", rw * (hand - elbow), fore_dir, weight)

## Rotate a bone so its limb points along desired_dir (world),
## blended by weight from the current pose. Returns the applied
## world-space rotation (for chaining the forearm solve).
func _aim_bone_world(bone_name: String, current_dir: Vector3,
		desired_dir: Vector3, weight: float) -> Quaternion:
	var idx := _skel.find_bone(bone_name)
	if idx < 0 or current_dir.length_squared() < 0.001 \
			or desired_dir.length_squared() < 0.001:
		return Quaternion.IDENTITY
	var rw := Quaternion(current_dir.normalized(), desired_dir.normalized())
	var rw_blend := Quaternion.IDENTITY.slerp(rw, clampf(weight, 0.0, 1.0))
	var skel_basis := _skel.global_transform.basis.orthonormalized()
	var global_basis := _skel.get_bone_global_pose(idx).basis.orthonormalized()
	var new_global := (skel_basis.inverse() * Basis(rw_blend) \
		* skel_basis * global_basis).orthonormalized()
	var parent := _skel.get_bone_parent(idx)
	var parent_basis := _skel.get_bone_global_pose(parent).basis \
		.orthonormalized() if parent >= 0 else Basis.IDENTITY
	var local_basis := (parent_basis.inverse() * new_global).orthonormalized()
	_skel.set_bone_pose_rotation(idx, local_basis.get_rotation_quaternion())
	return rw_blend

func _blend_bone(bone_name: String, euler: Vector3, weight: float) -> void:
	var idx := _skel.find_bone(bone_name)
	if idx < 0:
		return
	var rest_q := _skel.get_bone_rest(idx).basis.get_rotation_quaternion()
	var target_q := rest_q * Quaternion.from_euler(euler)
	var clip_q := _skel.get_bone_pose_rotation(idx)
	_skel.set_bone_pose_rotation(idx, clip_q.slerp(target_q, clampf(weight, 0.0, 1.0)))

## Additive bone offset over the live clip pose (locomotion keeps
## animating underneath), unlike _blend_bone which targets rest.
func _offset_bone(bone_name: String, euler: Vector3, weight: float) -> void:
	if _skel == null or weight <= 0.001:
		return
	var idx := _skel.find_bone(bone_name)
	if idx < 0:
		return
	_skel.set_bone_pose_rotation(idx,
		_skel.get_bone_pose_rotation(idx) * Quaternion.from_euler(euler * weight))

## WS-C: torso twists/pitches toward the crosshair and the head looks
## where the gun points (was: arms only, head stayed level while the
## camera pitched). Recoil also travels through spine/head, then the
## spring settles it. Residual yaw covers the frames while the hero
## is still turning onto the aim direction.
func _apply_aim_torso_head(delta: float) -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var pitch := 0.0
	var yaw_resid := 0.0
	if cam != null and _hero != null and is_instance_valid(_hero):
		var fwd := -cam.global_transform.basis.z
		pitch = asin(clampf(fwd.y, -1.0, 1.0))
		var hf := -_hero.global_transform.basis.z
		hf.y = 0.0
		var cf := Vector3(fwd.x, 0.0, fwd.z)
		if hf.length_squared() > 0.01 and cf.length_squared() > 0.01:
			yaw_resid = clampf(hf.normalized().signed_angle_to(
				cf.normalized(), Vector3.UP), -0.7, 0.7)
	aim_pitch_smooth = lerpf(aim_pitch_smooth, pitch, clampf(10.0 * delta, 0.0, 1.0))
	var w := _pose_weight * _aim_blend
	if w > 0.01:
		# Spine +X leans forward/down; aiming up leans back.
		_offset_bone("Spine", Vector3(-aim_pitch_smooth * 0.38, yaw_resid * 0.35, 0.0), w)
		_offset_bone("Spine1", Vector3(-aim_pitch_smooth * 0.30, yaw_resid * 0.30, 0.0), w)
		_offset_bone("Neck", Vector3(-aim_pitch_smooth * 0.22, yaw_resid * 0.35, 0.0), w)
		_offset_bone("Head", Vector3(-aim_pitch_smooth * 0.30, yaw_resid * 0.45, 0.0), w)
	if _recoil > 0.01:
		# SHOOTFIX WS-B error 6: was quadratic (recoil^2 via rw), so
		# the torso barely moved. Linear now: shoulders/head rock
		# back with the shot and the spring brings them forward.
		# PROF WS-B: shoulder kick must read from behind at 15 fps —
		# spine/shoulder rock roughly doubled, slight roll into the
		# gun side so the shoulder line visibly jumps.
		var rw := _pose_weight
		var rc := clampf(_recoil, 0.0, 0.6)
		_offset_bone("Spine", Vector3(-0.10 * rc, 0.0, 0.03 * rc), rw)
		_offset_bone("Spine1", Vector3(-0.17 * rc, 0.0, 0.05 * rc), rw)
		_offset_bone("Head", Vector3(-0.13 * rc, 0.0, 0.0), rw)
		_offset_bone("RightShoulder", Vector3(-0.20 * rc, 0.0, -0.06 * rc), rw)
		_offset_bone("LeftShoulder", Vector3(-0.13 * rc, 0.0, 0.04 * rc), rw)

## WS-C reload upper-body layer over carry/aim: support hand pulls the
## mag down to the belt, fresh mag up and in, gun cants, head glances
## down at the mag well, then everything settles back to ready. The
## Pistol_Reload clip (director) supplies the base; this guarantees
## the read for long guns too and phases with the real reload timer.
func _apply_reload_pose() -> void:
	var f := reload_frac
	var env := sin(PI * clampf(f, 0.0, 1.0))
	var pull := _bump(f, 0.08, 0.42)   # mag out + down to belt
	var insert := _bump(f, 0.48, 0.84) # fresh mag up + seat it
	var w := _pose_weight
	_offset_bone("LeftArm", Vector3(-1.05 * pull + 0.30 * insert, 0.0, 0.50 * pull - 0.10 * insert), w)
	_offset_bone("LeftForeArm", Vector3(-0.85 * pull + 0.55 * insert, 0.0, 0.0), w)
	_offset_bone("RightArm", Vector3(-0.18 * env, 0.0, -0.22 * env), w) # cant the gun in
	_offset_bone("RightForeArm", Vector3(0.30 * env, 0.0, 0.0), w)
	_offset_bone("Spine1", Vector3(0.16 * env, 0.20 * env, 0.0), w)
	_offset_bone("Head", Vector3(0.42 * env, -0.18 * env, 0.0), w) # eyes on the mag well

func _bump(f: float, a: float, b: float) -> float:
	if f <= a or f >= b:
		return 0.0
	return sin(PI * (f - a) / (b - a))
