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
	# PROF2 WS-B: 0.150 -> 0.168 (0.273 -> 0.306 m long-slide) and
	# shifted outboard/forward so the slide clears head+fingers in
	# over-shoulder aim instead of reading as a small grey shape.
	# PROF7 WS-B slab fix: uniform 0.168 made a 0.306 m long x
	# 0.195 m tall x 0.054 m wide block (real service pistol
	# ~0.22 x 0.14 x 0.034) — the chunky dark slab in PROF6
	# crops. Non-uniform holder scale (length/height/width in
	# model axes): 0.273 m long-slide, 0.148 m tall, 0.036 m
	# wide. Same downloaded CC0 model, re-proportioned in-house.
	1: ["res://Assets/Weapons/pistol_quaternius.glb",
		Vector3(0.150, 0.128, 0.112), Vector3(0.010, -0.010, 0.018)],
	2: ["res://Assets/Weapons/smg_quaternius.glb", 0.18,
		Vector3(0.0, -0.075, -0.016)],
	3: ["res://Assets/Weapons/shotgun_quaternius.glb", 0.17,
		Vector3(0.0, 0.058, 0.005)], # PROF24 wsA: model 15mm fwd/6mm up, butt slab into shoulder, pose/support untouched
	# PROF2 WS-B: 0.185 -> 0.202 (0.96 -> 1.04 m) and outboard
	# +28 mm so receiver/barrel clear the head silhouette in aim;
	# carry roll/lift in _apply_model_offset shows the diagonal.
	5: ["res://Assets/Weapons/rifle_quaternius.glb", 0.202,
		Vector3(0.022, -0.064, 0.035)], # PROF24 wsA: model 10mm fwd/6mm up/6mm inboard, cheek+butt toward cheek/shoulder pocket, pose/support untouched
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
# PROF3 WS-B rifle visibility tuning (vars, not consts, so the
# verification harness can sweep poses in one boot and the chosen
# values become the defaults below). Aim: model yaw turns the
# stock outboard/right and the muzzle in toward the crosshair so
# the receiver reads diagonal beside the torso instead of hiding
# behind it; outboard shifts the whole gun right of the spine.
# Sweep result (professional3/wsB sweep_run.log + shots): eye Z
# 0.45 -> 0.22 moves both hands outboard/right (rh lat -0.01 ->
# +0.18, receiver lat 0.04 -> 0.29); model yaw +0.22 steepened
# barrel pitch to 21 deg, so aim yaw is -0.12 (levels it) with
# the outboard shift kept. Carry yaw -0.30 + outboard 0.22 puts
# the low-ready diagonal right of the torso silhouette.
var long_aim_eye_r := Vector3(0.78, -0.85, -0.20) # PROF7b: measured muzzle -47/+46 px, raise+outboard # PROF7 WS-B: arm+gun outboard together, muzzle/stock right toward crosshair/clear of torso
var long_aim_eye_f := Vector3(-0.30, 0.45, -0.15)
var long_model_aim_yaw: float = 0.0 # PROF19: hand-orient owns direction
var long_model_aim_out: float = 0.020 # PROF19 wsA: was 0.090, grip 13cm off Remy palm # PROF10 # PROF8: less out (yaw carries profile; out detached rh, rh_recv 0.187->0.249 at 0.17) # PROF7b: stock clear in burst (stock px 544->487 under recoil) # PROF7 WS-B: stock clear of torso edge in burst
var long_model_aim_roll: float = 0.04 # PROF19
var long_model_aim_lift: float = 0.020 # PROF19 wsA: was 0.090 # PROF8 # PROF7b: muzzle up toward crosshair
# PROF4 WS-B back-to-camera rifle read. The PROF3 pose still read
# wrong from behind (integration crops): support hand open above
# the handguard, barrel 25 deg off the camera axis pointing below
# the crosshair, receiver/stock behind the torso, carry a slab
# occluded across the waist. Arm eulers alone cannot fix barrel
# direction + hand placement + receiver visibility at once (sweep:
# abducting the arm outboard yaws the barrel further right), so
# the long-gun model basis is now aligned in _align_long_gun():
# aim = barrel parallel to the camera axis (screen line converges
# on the crosshair), carry = low-ready forward-down at the right
# side. Correction pivots at the grip origin; the arm pose above
# keeps it small in aim. Weights are vars for harness sweeps.
var long_align_aim_w: float = 0.90 # PROF7 WS-B: barrel closer to camera axis, muzzle converges on crosshair # <1 keeps a readable diagonal (full align foreshortens to a butt-plate slab)
# PROF8 WS-B: profile yaw/pitch offset on the aligned aim direction.
# PROF7 aim aligned the barrel to the camera axis, so from behind
# the rifle foreshortened to a vertical slab (butt->muzzle screen
# dx +32, dy -85 px; stock hidden, mag hanging). Yawing the aim
# direction off-axis turns the gun diagonal across the frame
# (stock low-right at the shoulder, muzzle up-left on the
# crosshair) so receiver/mag/stock read in profile; out/lift
# re-centre the muzzle. Sweep vars; defaults set from PROF8 sweep.
var long_aim_yaw_off: float = -0.17 # PROF10 profile # PROF8 sweep: butt->muzzle dx 27->~60 px profile, muzzle re-centred by out/lift below
var long_aim_pitch_off: float = 0.05 # PROF8: muzzle up toward crosshair (was +35 px below)
var pistol_aim_yaw_off: float = -0.36 # PROF10 p10b: muzzle on crosshair, stronger profile # PROF8 sweep p_yawM: profile dx +70 px, muzzle -8/+1 px # PROF8 WS-B: same profile idea, pistol
var long_align_carry_w: float = 0.90
var long_carry_pitch: float = 0.30 # PROF19 low-ready muzzle-down # PROF10 carry # low-ready muzzle-down (rad)
var long_carry_yaw_left: float = 0.28 # PROF19: less across-body, support reachable # PROF10: barrel forward across body, support point reachable (0.80 put it 0.63m from L shoulder vs 0.52 arm) # diagonal across the waist: stock protrudes right, muzzle left (forward carry foreshortens invisible behind the torso) # muzzle slightly across body
var long_carry_r_blend: float = 0.55 # PROF10: gun up across waist, not dangling at hip # carry arm toward aim pose
var long_carry_eye_w: float = 0.45 # PROF10 carry # PROF5: part eye offset raises arm+gun together (model offset alone detached rh 0.214 m from grip)
var long_carry_blade_w: float = 1.00 # PROF11: full protraction in carry (reach) # PROF10: support shoulder protracted in carry # support-shoulder blade/protract in carry
var long_model_carry_back: float = 0.020 # PROF19 wsA: was 0.100 # model toward camera in carry (diagonal behind waist, visible from behind)
# Carry: right-side low-ready (was diagonal across the waist,
# occluded by the torso from behind). Model offset keeps the
# receiver right of the torso silhouette; alignment (above) sets
# the barrel direction, so carry yaw/roll are now only the
# residual the alignment blends from.
var long_model_carry_yaw: float = 0.12 # PROF19
var long_model_carry_out: float = 0.020 # PROF19 wsA: was 0.100
var long_model_carry_lift: float = 0.010 # PROF19 wsA: was 0.050
var long_model_carry_roll: float = 0.10 # PROF19
var long_carry_r_off := Vector3(-0.25, 0.0, -0.35)
var long_carry_l_off := Vector3(0.35, 0.0, 0.05)
var long_carry_chest_y: float = -0.35 # twist brings both hands onto the diagonal gun (sweep e5)
var rifle_support_z: float = -0.203 # PROF25 wsA: +10mm rear comp for gun fwd 10mm, wrist world/margin kept, still on handguard # PROF23 wsA: +12mm rear part-comp for gun fwd 20mm (margin kept, hand still on handguard) # PROF22 wsA: local +10mm rear compensates gun-forward 10mm, support wrist world unchanged # PROF20 wsA: rear-third handguard (guard spans z -0.15..-0.45, mag at -0.045) -- PROF19 fire sup err 0.095, aim need 0.523 vs 0.536 arm = 13mm margin only # PROF19 Remy arm reach (after1 sup err 0.118) # PROF11: hero_v11 reach need 0.629 vs 0.520 arm at -0.400; mid-handguard # PROF10: forward of mag silhouette # PROF9 WS-B: mid-handguard/foregrip - rear guard (z-0.21) hid support hand behind mag/stock diagonal; forward hand reads against road
var rifle_support_z_carry: float = -0.140 # PROF11: rear handguard within arm reach (was -0.220, wrist 11cm short) # PROF10: two-hand carry grip # rear handguard, left of torso in the diagonal carry # carry: rear handguard; slides to foregrip on aim
# Support wrap: wrist below-left of the handguard, palm rolled
# under it, fingers curl to a point over the far (right) side so
# fingertips wrap the handguard instead of hovering open above it.
var rifle_support_wrist_off := Vector3(-0.045, -0.075, 0.040) # PROF10: palm left/under guard, visible # PROF9 WS-B: wrist below+behind guard so palm sits under it and fingers point UP around it (was -0.015/-0.055/0.015: hand flat on top/side, fingers pointing forward)
var rifle_support_roll: float = -0.60 # PROF9 WS-B: -1.40 showed flat open palm back above receiver; -0.60 palm edge-on under guard, fingers tucked up its left side, thumb low
# PROF5 WS-B: thumb laid along the near side of the handguard
# pointing forward (target = grip-local xy + dz from grip z),
# instead of the shared curl's thumb-up aim at grip+0.03 up,
# which read open/thumb-up beside the handguard in PROF4.
var rifle_thumb_target := Vector3(-0.045, -0.010, -0.100) # PROF9 WS-B: thumb along left side of guard pointing forward at guard height, never up (dz from support z)
var rifle_curl_w: float = 2.60 # PROF8 # PROF7b # PROF7 WS-B: accurate fresh-pose curl needs less over-aim
var rifle_hand_fwd_w: float = 0.35 # PROF8 # PROF7b: palm up into guard # PROF7 WS-B: hand points up into guard (palm-under), not flat along it
var rifle_wrap_target := Vector3(0.040, -0.030, 0.0) # PROF8 # PROF7b # PROF7 WS-B: curl point at guard centre-right, tips hook over
# PROF6 WS-A rifle-aim readability (vars for exact-geometry sweep;
# defaults = PROF5 hard-coded values). Blade/protraction/pole were
# literals in the pose/IK code, so the square back-on aim (hero
# blocks stock/receiver/mag/grip/support, elbows winged) could not
# be swept. long_rshoulder_x protracts the firing shoulder too
# (long guns only; pistol keeps pistol_rshoulder_x).
var long_blade_y: float = -0.50 # PROF7b # PROF7 WS-B: blade a touch more, stock/receiver clear torso in burst (PROF6 -0.35) # PROF6 WS-A: blade torso in aim; +0.14 was square back-on blocking stock/recv/mag/grip/support (dx_rsh -51..-11 -> +31..+60)
var long_blade_carry_y: float = -0.20 # PROF11: blade same side as aim so L shoulder comes forward in carry (was +0.14, shoulder back) # PROF5 carry blade, kept separate so aim blade cannot break resolved carry
var long_lshoulder_x: float = 1.18 # PROF20 wsA: more support-shoulder protraction in aim (reach margin); carry extra trimmed below so carry total is unchanged # PROF9 WS-B: reach fix like pistol (need 0.60 m vs 0.564 m arm at 0.30/z-0.21; forward guard needs protraction)
var long_rshoulder_x: float = 0.0 # firing-shoulder protraction
var long_support_pole_out: float = 0.05 # PROF7b: elbow tucked (burst lelb_dx_head -6.5) # PROF7 WS-B: support elbow tucked under gun (was 0.45: left elbow winged out in burst)
# PROF5 WS-B rifle flash: XY scale of the crossed quads (Z kept
# long so the spike still jets forward) + shorter life. Was
# uniform 0.85-1.30 x strength 1.15 on 0.52 m quads = up to
# 0.78 m white blob swallowing muzzle + enemy (PROF4 item 3).
var rifle_flash_xy: float = 0.50
var rifle_flash_dur: float = 0.045
# PROF7 WS-B burst residue: rifle recoil was travel 0.100 + rise
# 0.46 (model offset AND align) + arm kick 0.62 + full torso
# rock, stacking so sustained fire dragged the stock back
# behind the torso edge and winged the support elbow. Trimmed
# per-weapon vars (SMG/shotgun keep their values).
var rifle_recoil_travel: float = 0.035 # PROF7b: stock stays clear
var rifle_recoil_rise: float = 0.22 # PROF7b
var rifle_arm_kick: float = 0.32 # PROF7b
var rifle_torso_rock: float = 0.50 # PROF7b
# PROF7 WS-B pistol flash: same compact treatment as rifle
# (PROF5). Was uniform 0.85-1.30 on 0.52 m quads = up to
# 0.68 m vertical white/yellow blob at the crosshair (PROF6
# f58). Narrow XY, long Z spike, briefer life, dimmer light.
var pistol_flash_xy: float = 0.46
var pistol_flash_dur: float = 0.070 # PROF7b: >= one 15 fps frame (0.045 expired before render)
var _flash_dur_cur: float = 0.07
var _flash_light_e: float = 2.6
var _model_off := Transform3D.IDENTITY # last _apply_model_offset result
# PROF3 WS-A pistol aim framing (vars so the harness can sweep in
# one boot; defaults are the shipped values). Eye offsets raise /
# outboard the two-hand grip right of the head toward the
# crosshair; support wrist offset puts the left palm/fingers on
# the visible left-under side of the grip.
# PROF3 WS-A sweep result (genuine touch, HIGH): was eye
# (0.58,0,0.02) + cam 1.95/0.50 -> muzzle -42 px from crosshair,
# right hand +65 px right of head at 1.42 m (below chin, gun
# tucked behind the head silhouette in the integration clip).
# Chosen between sweep B (0.74,0,-0.20; muzzle -7 px) and G
# (0.68,0,-0.28 + cam 2.20/0.58; muzzle +20 px, hand +116 px
# right of head): hands at ~1.49 m, muzzle on the crosshair,
# support palm visible under-left of the grip.
# PROF4 WS-A back-to-camera re-sweep (integration geometry, genuine
# touch, HIGH): the PROF3 values read side-angle only — barrel dot
# to camera 0.73 / pitch +13 deg, hand lat 0.39, so from directly
# behind the gun was a detached diagonal slab with hands at the
# ear. Z inboard (-0.24 -> -0.08) + forearm X -0.05 levels the
# barrel toward the crosshair (sweep C: dot 0.90, pitch +1, lat
# 0.26, muzzle -3 px from crosshair) while keeping the grip clear
# of the torso silhouette; fully inboard (lat 0.14, dot 0.96)
# hid hands/gun behind the back. Support wrist further left/under
# so the left fingers show wrapping the grip from behind.
var pistol_aim_eye_r := Vector3(0.86, 0.08, -0.46) # PROF7b: measured muzzle -44.5/+8.9 px # PROF7 WS-B: hands+gun outboard/up together (model offset alone detached gun from palms)
var pistol_aim_eye_f := Vector3(0.08, 0.0, 0.0) # PROF5 WS-A: straighter forearm, elbows down
var pistol_support_wrist_off := Vector3(-0.035, -0.055, 0.050) # PROF10: palm up onto grip (sweep wrist lower left a gap under grip) # PROF9 WS-B: wrist behind-left-below grip bottom so palm cups grip left/rear and fingers stack across its front (was -0.028/-0.042/0.028: hands merged above grip, grip hung free)
# PROF4 WS-A: support-elbow pole outboard component (pistol only;
# long guns keep 0.45). 0.15 tucks the elbow under the gun instead
# of winging it out to the left in the back-to-camera aim read.
var pistol_support_pole_out: float = 0.05 # PROF5 WS-A: support elbow tucked under, not winged
# PROF5 WS-A integration-geometry pistol aim (vars for exact-scenario
# sweep; defaults = PROF4 behaviour until sweep chooses). Blade/
# shoulder protraction, model grip offset in aim, and camera-axis
# barrel alignment (pistol analogue of _align_long_gun) so the pose
# does not depend on the upper-body clip blading the torso.
var pistol_blade_y: float = -0.30 # PROF5 WS-A: blade direction measured in exact geometry (sweep E)
var pistol_lshoulder_x: float = 1.10 # PROF9 WS-B: reach fix - support wrist need 0.668 m vs 0.564 m arm at 0.40 (wrist 12 cm short, grip hung free); 1.10 -> need 0.542, wrist_err 0.007, muzzle centred
var pistol_rshoulder_x: float = 0.20
var pistol_grip_off := Vector3(0.015, 0.005, -0.005) # PROF19 wsA: was (0.060,0.012,-0.02), grip off palm # PROF10: re-centre muzzle at yaw -0.36 # PROF8: muzzle centred with profile yaw # PROF7b: muzzle right, palms still on slim grip # PROF7 WS-B: halved (0.065 shifted gun off both palms, hands read left of grip); eye offset moves hands+gun instead
var pistol_align_w: float = 0.80 # PROF7b # PROF7 WS-B: muzzle closer to crosshair centre
var pistol_support_roll: float = 0.40 # PROF9 WS-B: -1.75 stacked fingers inverted (index lowest); +0.40 index top/pinky base, palm cups grip
var pistol_curl_w: float = 2.30 # PROF8 # PROF7 WS-B: fresh-pose curl, less over-aim straightening fingers
# PROF6 WS-B pistol recoil/palm (vars for exact-geometry sweep).
# Recoil was triple-stacked: arm kick 0.88*rc + model rise 0.58*rc
# (applied in _apply_model_offset AND re-applied in _align_pistol)
# + travel 0.095*rc + torso rock, on top of the Pistol_Shoot clip
# twisting the spine (PROF5 fire frame: rh_lat 0.342 -> 0.022,
# muzzle -170 px, gun read as a dark slab). Trimmed so the gun
# kicks up/back keeping its diagonal profile instead of rotating
# its rear/top to camera and dragging both hands across the body.
var pistol_recoil_travel: float = 0.055
var pistol_recoil_rise: float = 0.32
var pistol_arm_kick: float = 0.40
# Support wrap targets (weapon-local): fingers curl to the far
# (right/front) side of the grip; thumb lays along the left of
# the frame pointing forward instead of the shared curl's
# thumb-up aim at grip+0.03, which read open/splayed (PROF5).
var pistol_wrap_target := Vector3(0.022, -0.018, 0.008) # PROF8 # PROF7 WS-B: curl point inside grip centre (was far-side point beyond fingertips: fingers pointed straight at it, splayed)
# PROF6 WS-B: damp the Pistol_Shoot clip's torso/shoulder twist
# in pistol aim (blend hips/spine/shoulders toward rest+blade/
# protraction before torso offsets). Spine-only lock at 0.55
# still left fire-frame rh_lat collapsed 0.379 -> 0.022 (clip
# drags both arms inboard via the shoulders); the rig owns the
# aim pose, recoil rock is added after in _apply_aim_torso_head.
var pistol_spine_lock_w: float = 0.0 # measured: raised hands, muzzle dy -28 px; fire-frame bone collapse is a pre-render metric artifact (clip pose before rig _process), rendered frames keep the pose
var pistol_thumb_target := Vector3(-0.038, -0.005, -0.075) # PROF9 WS-B: thumb forward along left frame under slide, not up
# PROF9 WS-B support wrap v2: per-finger segment targets in weapon
# local space (see _wrap_support_fingers). The old shared curl aimed
# every finger segment at ONE point, so fingers merged into a flat
# open mass pointing at the gun (PROF8 integration: rifle palm flat
# on handguard, pistol grip hanging free). Var so the harness can
# capture before (off) vs after (on) in one boot.
var support_wrap_v2: bool = true
# PROF10 WS-C support-wrap VISIBILITY at chase distance. PROF9 wrap
# was geometrically closed but unreadable from behind: pistol support
# fingertips ended on the grip front (facing away from the chase
# camera, occluded by the grip) so both hands merged into one skin
# blob; rifle support hand sat under the mid-handguard behind the
# mag/stock diagonal; the trigger hand still used the shared-point
# curl (flat merged mass on the stock side); closing carry dangled
# one-handed. Fixes, all sweep vars gated by prof10_wrap so the
# harness captures before (off) vs after (on) in one boot:
#  - support fingertips protrude past the camera-visible edge of
#    the grip/handguard with wider per-finger spacing (silhouette
#    bumps + gaps, not a merged mass);
#  - per-finger trigger-hand wrap (index on trigger, remaining
#    fingers stacked down the grip front, tips hooking the far
#    side, thumb laid along the near side);
#  - separate carry support-wrist offset (aim wrist-under-guard is
#    wrong for the diagonal low-ready carry);
#  - darker grip/handguard contrast so skin fingers read against
#    the gun (material polish, build-time).
var prof10_wrap: bool = true # PROF10 chosen (sweep p10b/r10, see wsC report)
var p10_pistol_finger_top: float = -0.040 # index row y (grip local)
var p10_pistol_finger_spread: float = 0.028 # row spacing down grip
var p10_pistol_seg1 := Vector3(-0.055, 0.0, 0.005) # (x, -, z) base
var p10_pistol_seg2 := Vector3(-0.005, 0.0, -0.050) # across grip front
var p10_pistol_seg3 := Vector3(0.075, 0.0, 0.015) # tip, right side
var p10_rifle_finger_spread: float = 0.030 # step along handguard z
var p10_rifle_seg1 := Vector3(-0.060, 0.0, 0.0) # (x, y, -) base
var p10_rifle_seg2 := Vector3(-0.020, 0.090, 0.0) # over the top
var p10_rifle_seg3 := Vector3(0.065, 0.010, 0.0) # tip, right side
var p10_pistol_hand_dir := Vector3(0.20, 0.35, -0.90)
var p10_rifle_hand_dir := Vector3(-0.15, 1.0, -0.35)
var rifle_support_wrist_off_carry := Vector3(-0.020, -0.050, 0.045) # PROF11: wrist closer to body/guard
# PROF11 WS-C: rifle support was an open palm fingers-up BESIDE the
# handguard (prof10 f110-134), closing carry one-handed dangle
# (f138-157, wrist_err 0.112, reach 0.567 vs 0.509 arm), pistol
# fingers merged. Root causes addressed here, sweep vars gated by
# prof11_wrap: (1) distal finger segments (seg3/thumb3) have no
# child bone, so the old aim loop skipped them entirely and tips
# kept clip orientation; (2) single-pass aim at 0.90-0.95 weight
# left residual splay; (3) support wrist sat too far left/below
# the guard for finger length (~6.5 cm) to cross it; (4) carry
# support point beyond arm reach. Aim arm/gun/muzzle untouched:
# support hand + fingers are visual only, carry terms lerp out
# by aim_blend, so pistol 3/3 / rifle hits geometry is preserved.
var prof11_wrap: bool = true
var p11_rifle_wrist_off := Vector3(-0.035, -0.075, 0.028)
var p11_rifle_hand_dir := Vector3(0.05, 1.0, -0.20)
var p11_rifle_roll: float = -0.35
var p11_rifle_finger_spread: float = 0.034
var p11_rifle_seg1 := Vector3(-0.055, 0.045, 0.0) # direction point: up the left side
var p11_rifle_seg2 := Vector3(0.030, 0.055, 0.0) # over the top
var p11_rifle_seg3 := Vector3(0.075, -0.040, 0.0) # down the right side
var p11_carry_lshoulder_extra: float = 0.22 # PROF20 wsA: was 0.35, carry total protraction kept ~same after long_lshoulder_x 1.05->1.18 # extra L-shoulder protraction, carry only
var p11_pistol_wrist_off := Vector3(-0.032, -0.050, 0.045)
var p11_pistol_hand_dir := Vector3(0.10, 0.05, -1.0)
var p11_pistol_finger_top: float = -0.036
var p11_pistol_finger_spread: float = 0.032
var p11_pistol_seg1 := Vector3(0.020, 0.0, -0.055) # direction point: across grip front
var p11_pistol_seg2 := Vector3(0.075, 0.0, -0.035) # to the right side
var p11_pistol_seg3 := Vector3(0.075, 0.0, 0.035) # hook back
var p11_support_curl: float = -0.9 # local flexion per segment (sweep czM14 curled around grip; -0.9 moderate)
var p11_curl_axis: int = 2 # 0=X 1=Y 2=Z local euler axis (sweep: Z is flexion)
# PROF12 WS-C: closing carry read one-handed IN MOTION (prof11
# f138-157, left hand off the rifle f140-156) although the standing
# carry closeup had both hands on. Root cause is process order, not
# the carry target: ProceduralBody's CarrySway (priority 61) adds
# stride offsets to BOTH arms (LeftArm X -stride*0.36, Z elbow-out
# +0.22; RightArm Z -0.22) AFTER this rig's support IK + grip wrap
# (priority 60), every walking frame. The gun rides the right hand,
# the left arm is offset the opposite way, so the rendered frame
# always shows the support hand displaced off the handguard; at a
# standstill the sway amplitude collapses and the hand lands back
# on the gun (why the standing closeup passed). Fix inside this
# file only: a late child node (priority 62, after CarrySway,
# before InteractionAnim 70) re-solves ONLY the support arm IK +
# support grip wrap onto the sway-moved gun, long-gun carry only
# (aim_blend < 0.9; settled aim untouched, sway is zero there).
# Right arm/gun sway and spine sway are preserved.
var prof12_repin: bool = true
var p12_carry_pole_out: float = 0.35 # support elbow stays outboard while wrist re-pins in carry (aim keeps long_support_pole_out)
# PROF12 WS-C pistol fingers merged at chase distance (prof11
# f47-74): support rows rendered only ~0.022-0.030 apart with tips
# converging at grip centre x~0. Wider row spacing, tips pushed
# past the grip's right edge, stronger pistol-only flexion so each
# finger hooks separately instead of one skin mass. Visual only:
# muzzle/right-arm aim geometry untouched.
var p12_pistol_finger_top: float = -0.030
var p12_pistol_finger_spread: float = 0.040
var p12_pistol_seg1 := Vector3(0.030, 0.0, -0.060) # across grip front
var p12_pistol_seg2 := Vector3(0.125, 0.0, -0.040) # past right edge
var p12_pistol_seg3 := Vector3(0.125, 0.0, 0.045) # hook back, protruding
var p12_pistol_curl: float = -1.35 # pistol-only support flexion
var p12_pistol_wrist_off := Vector3(-0.018, -0.048, 0.045) # wrist nearer grip so fingertips can cross its right edge (finger length ~0.065 from bases at x~-0.055 could not)
# PROF13 WS-C: (1) final stand after closing carry reverted to a
# vertical one-handed dangle at the right side (prof12 integration
# f148-157) although the same carry read two-handed in motion and
# standing wrist_err measured 0.016 in the wsC12 harness. The idle
# path differs from the moving path inside this file: bob stops,
# the right arm sits at the low carry blend (0.55) with only part
# eye offset, the support point stays at the moving-carry reach
# margin (~27 mm), and the late re-pin never re-aligned the gun
# after CarrySway rotated the gun arm. Fixes, all in this file:
# idle-weighted carry raise (right-arm blend + eye offset up as
# speed -> 0), support point/wrist pulled inboard at idle for
# reach margin, re-pin re-aligns the long gun before re-solving
# the support hand, and the re-pin moves to priority 71 (after
# InteractionAnim 70) so no later layer can pull the support
# hand off the guard in carry. (2) Pistol fingers still merged at
# chase distance: rendered tip rows converged (index/middle tip y
# -0.002/-0.008) under the -1.35/segment curl despite 0.040 row
# targets. Less curl, wider rows + stronger tip fan, tips pushed
# further past the grip edge, per-finger z stagger, wider trigger
# rows, and dark finger-groove bands on the grip (see
# _add_grip_detail) so shadow lines separate the rows. (3) Rifle
# wrap indistinct: rendered support tips ended at guard-centre
# top (x -0.008..+0.003), never crossing to the far side. Wider
# row spread along the guard, segment targets up the left side /
# over the top / down the right side, gentler rifle-only curl so
# tips hook down instead of converging on the rail, and dark
# handguard ribs between the finger rows. Visual only: muzzle /
# right-arm aim geometry and settled-aim alignment untouched.
var prof13_grip: bool = true
var p13_pistol_finger_top: float = -0.016 # PROF22 wsA: rows up 8mm # PROF19 Remy hand
var p13_pistol_finger_spread: float = 0.028 # PROF22 wsA: pinky row -0.132->-0.100, on grip above its -0.115 bottom # PROF19 Remy hand
var p13_pistol_seg1 := Vector3(0.030, 0.0, -0.062)
var p13_pistol_seg2 := Vector3(0.090, 0.0, -0.042) # PROF19 finger length
var p13_pistol_seg3 := Vector3(0.090, 0.0, 0.048) # PROF19
var p13_pistol_curl: float = -1.05 # less tip convergence than p12 -1.35
var p13_pistol_wrist_off := Vector3(-0.032, 0.004, 0.006) # PROF22 wsA: support wrist 8mm higher, palm/fingertips off grip bottom # PROF21 wsA: support wrist 24mm up/28mm fwd/8mm left vs PROF20 so palm heel covers grip left side at grip height, not under it # PROF20 wsA: wrist 6mm higher/4mm left so support palm cups the grip side, not under it (PROF19 residual) # PROF19 after1: support palm under grip
var p13_rifle_finger_spread: float = 0.034 # PROF19 Remy hand
var p13_rifle_seg1 := Vector3(-0.062, 0.030, 0.0) # up the left side
var p13_rifle_seg2 := Vector3(0.010, 0.078, 0.0) # over the top
var p13_rifle_seg3 := Vector3(0.070, -0.048, 0.0) # PROF19 # down the right side
var p13_rifle_curl: float = -0.75 # rifle-only, tips hook down the far side
var p13_idle_r_blend: float = 0.68 # right-arm carry blend at standstill (moving 0.55)
var p13_idle_eye_w: float = 0.55 # eye offset weight at standstill (moving 0.45)
var p13_idle_support_z: float = -0.110 # support point inboard at idle (moving carry -0.140)
var p13_idle_wrist_off := Vector3(-0.016, -0.042, 0.038)
# PROF14 WS-A final-stand support slide: prof13 integration
# f148-152 the left hand sat OFF the rifle during the stop
# transition and only returned f154-157, although the re-pin
# (priority 71) is the last bone writer. In that geometry the
# support target sits beyond support-arm reach, so the IK
# clamp lands the wrist short of the guard. Adaptive fix: when
# the re-pin wrist error stays large, slide the support point
# rearward along the guard (toward the receiver, still on the
# handguard) until the wrist lands on it; the slide decays
# back to zero when the error is small, and never applies in
# aim (scaled by 1 - aim_blend), so settled-aim grip, muzzle
# and hits are untouched. repin_wrist_err / repin_slide are
# exposed for harness measurement.
var prof14_slide: bool = true
var repin_wrist_err: float = 0.0
var repin_slide: float = 0.0 # metres rearward along the guard, 0..0.09
# PROF20 WS-A aim/fire support safety net: PROF19 rifle fire sup
# wrist err 0.095 (aim 0.034) -- the support target sat at the
# edge of Remy's 0.536 m arm (need 0.523 settled), so any chest
# shift in fire clamped the IK short and the hand floated off
# the guard. Geometry above (aim grip inboard/back, support
# point rear-third of the handguard, more shoulder protraction)
# restores reach margin; this adaptive slide is the guarantee:
# the process re-pin (priority 71) now also re-solves the
# SUPPORT arm in settled aim/fire (the carry re-pin used to
# return at aim_blend >= 0.9), and if the landed
# wrist is still >3 cm short it slides the support point
# rearward along the handguard (still on the guard, ahead of
# the mag) and re-solves same frame. Decays to zero when the
# error is small. Grip/IK only: barrel direction, muzzle,
# firing/damage/aim logic untouched.
var prof20_aim_slide: bool = true
var p20_aim_slide: float = 0.0 # metres rearward in aim, 0..0.06
var p20_aim_wrist_err: float = 0.0 # exposed for harness
# PROF19 WS-A (Remy grip): the euler arm poses + model offsets
# were solved on hero_v11. On the licensed Mixamo Remy (shorter
# arms 0.516 m, slimmer hand) they put the visible grip 8-14 cm
# from the palm, fingers open under it, pistol carry barrel
# pointing back-right (dot_fwd -0.55), rifle aim at waist height
# with the stock off the shoulder. Fix in this file: two-bone IK
# for the TRIGGER arm to a chest-anchored grip target plus a
# deterministic RightHand orientation so the weapon basis (barrel
# dir + sights up) is exact in every pose; the support IK and
# finger wrap then solve onto a grip that is actually in the
# palm. Model offsets above shrunk to ~2 cm for the same reason.
# Grip targets are offsets from Spine2 in model_root space
# (x right, y up, z back; barrel -Z), blended carry->aim.
var prof19_grip_ik: bool = true
var p19_pistol_carry_grip := Vector3(0.29, -0.30, -0.20)
var p19_pistol_aim_grip := Vector3(0.15, 0.07, -0.47)
var p19_long_carry_grip := Vector3(0.31, -0.24, -0.20) # after1: stock/forearm clipped torso
var p19_long_aim_grip := Vector3(0.124, 0.218, -0.310) # PROF25 wsA: whole long gun 8mm in/5mm up/10mm fwd in aim (cheek weld + buttplate fwd/inboard behind shoulder, trigger hand rides IK target so palm contact kept, barrel basis/dot untouched); support points slid rear to comp (rifle/SMG +10mm, shotgun +22mm incl +12mm reach-margin gain) # PROF23 wsA: 13mm in/8mm up/20mm fwd vs PROF22, cheek riser to cheek + butt into shoulder pocket (f135 plate behind shoulder); support points slid rear part-comp (rifle +12/SMG +10/shotgun +8mm local) so margins kept and support hand stays on forend/pump # PROF22 wsA: 25mm inboard/15mm up/10mm fwd vs PROF21 so cheek riser meets cheek and butt leaves the back; support points slid rear 10mm (local +z) to compensate (margin kept; after1 slid wrong way, margin 104->76, corrected) # PROF21 wsA: cheek/shoulder weld in aim/fire (grip +17cm up, 3.5cm fwd vs PROF20 chest height; optic to eye line, cheek riser under cheek, barrel dir/dot untouched, support need stays inside arm) # PROF20 wsA: gun 3cm inboard + 3.5cm back toward the shoulder (stock shouldered, support target inside arm reach with margin; barrel dir/dot untouched) # was (0.20,0.02,-0.27), PROF19 fire sup err 0.095
var p19_pistol_carry_pitch: float = 0.62 # barrel down-forward, low ready
var p19_pistol_carry_yaw: float = 0.10 # slight outboard cant
var p19_trigger_pole := Vector3(0.65, -0.75, 0.45) # elbow down-back-out
# PROF6 WS-B tracer life cap: no projectile visual may live
# longer than this, whatever its speed/range/state (see
# _physics_process/_process sweeps). Longest legit flight is
# rifle 96 m at 140 m/s = 0.69 s; visual-only tracers <=0.45 s.
var tracer_max_life: float = 0.80
var _muzzle_base := Vector3(0, 0, -0.2)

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

## PROF12 WS-C late support re-pin applier (see prof12_repin):
## runs at priority 62, after ProceduralBody CarrySway (61) has
## offset both arms for the stride, so the support hand is solved
## back onto the sway-moved handguard in the SAME rendered frame.
class _SupportRepin:
	extends Node
	var owner_rig: Node = null
	func _process(_delta: float) -> void:
		if owner_rig != null:
			owner_rig.call("_repin_support_carry")
	func _physics_process(_delta: float) -> void:
		if owner_rig != null:
			owner_rig.call("_late_grip_repin")

func setup(p_hero: Node3D, segment_cb: Callable = Callable()) -> void:
	add_to_group("weapon_rig") # PROF WS-B: hero camera reads aim/recoil
	_hero = p_hero
	_segment_cb = segment_cb
	process_priority = 60 # after AnimationPlayer + director overlay
	var repin := _SupportRepin.new()
	repin.name = "SupportRepin"
	repin.owner_rig = self
	repin.process_priority = 71 if prof13_grip else 62
	repin.process_physics_priority = 71 # PROF19: after anim tree physics write # PROF13: after InteractionAnim (70) too, so no later layer pulls the support hand off the guard in carry; PROF12 was 62 (after CarrySway 61)
	add_child(repin)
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
				# PROF7 WS-B: spec scale may be Vector3 (pistol
				# non-uniform slimming) or float (uniform).
				holder.scale = spec[1] if spec[1] is Vector3 \
					else Vector3.ONE * float(spec[1])
				holder.position = spec[2]
				root.add_child(holder)
				var model := scene.instantiate() as Node3D
				holder.add_child(model)
				_polish_downloaded(model, wid)
				if prof13_grip:
					_add_grip_detail(root, wid)
				return root
	var model := _build_weapon_model_procedural(wid)
	if prof13_grip:
		_add_grip_detail(model, wid)
	if wid == W_BAT:
		# P8-9: bat barrel (-Z) rotated up-back in weapon space so the
		# carry reads shoulder-ready instead of hanging by the leg with
		# the tip clipping toward the ground (Ashraf photo). Grip stays
		# at the origin/in the palm; swing overlay is arm-driven.
		model.rotation.x = 2.0
	return model

## PROF13 WS-C: dark grip detail in weapon-local space (grip top
## at origin, barrel -Z) so finger rows read as separate fingers
## at chase distance: finger-groove bands across the pistol grip
## between the rendered support/trigger rows, and handguard ribs
## along the rifle guard between the support finger rows. The
## bands/ribs are the shadow lines skin fingers cannot make on
## their own at that distance; both are real furniture features
## (grooved grips, railed handguards), not decoration. Added to
## downloaded and procedural models alike at the same local
## coordinates the wrap targets use.
func _add_grip_detail(root: Node3D, wid: int) -> void:
	if wid == W_PISTOL:
		# PROF19: bands shrunk/inboard -- at 0.058 deep, z 0.020
		# the lowest band poked out behind/under the Remy grip
		# as a detached black stick in handclose (after5).
		for gy in [-0.028, -0.055]:
			var band := _box(root, Vector3(0.040, 0.006, 0.044),
				Vector3(0, gy, 0.012), _mat_grip, Vector3(13, 0, 0))
			band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elif wid == W_RIFLE:
		for i in range(10):
			var rib := _box(root, Vector3(0.062, 0.074, 0.008),
				Vector3(0, 0.038, -0.420 + float(i) * 0.040), _mat_grip)
			rib.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

## Downloaded gun materials are near-black linear albedos; lift them
## toward the procedural palette so the guns read in daylight, and
## keep shadows off like the procedural builds.
func _polish_downloaded(n: Node, wid: int = -1) -> void:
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
					if wid == W_PISTOL:
						# PROF7 WS-B: the uniform grey lift
						# flattened slide/frame/grip into one
						# slab tone. Restore part contrast by
						# surface (GLB order DarkWood/Metal/
						# Black/DarkMetal/Black2): steel slide,
						# dark frame, warm wood grip panels.
						match si:
							0: # DarkWood grip panels
								# PROF10: darker walnut so skin
								# support fingers read against it.
								d.albedo_color = Color(0.22, 0.12, 0.06) \
									if prof13_grip else (Color(0.30, 0.17, 0.08) \
									if prof10_wrap else Color(0.46, 0.27, 0.13)) # PROF13 darker walnut, skin rows separate
								d.roughness = 0.82; d.metallic = 0.0
							1: # Metal slide
								d.albedo_color = Color(0.56, 0.59, 0.63) # PROF7b: steel reads, not black slab
								d.roughness = 0.38; d.metallic = 0.35
							2: # Black frame
								d.albedo_color = Color(0.17, 0.18, 0.20) # PROF7b
								d.roughness = 0.55; d.metallic = 0.40
							3: # DarkMetal controls/barrel
								d.albedo_color = Color(0.23, 0.25, 0.29)
								d.roughness = 0.42; d.metallic = 0.65
							_: # Black2 grip core
								d.albedo_color = Color(0.07, 0.07, 0.08)
								d.roughness = 0.85; d.metallic = 0.05
					elif prof10_wrap and wid == W_RIFLE:
						# PROF10: part contrast (GLB order Main/
						# MainDark/MainLight) instead of the uniform
						# grey lift that merged handguard, receiver
						# and skin hand into one tone at chase
						# distance. Dark furniture, steel accents.
						match si:
							0: # Main: receiver/handguard body
								d.albedo_color = Color(0.24, 0.26, 0.30) \
									if prof13_grip else Color(0.30, 0.32, 0.36) # PROF13 darker guard, fingers read against it
								d.roughness = 0.58; d.metallic = 0.35
							1: # MainDark: grip/mag/stock
								d.albedo_color = Color(0.15, 0.15, 0.17)
								d.roughness = 0.80; d.metallic = 0.05
							_: # MainLight: barrel/rail accents
								d.albedo_color = Color(0.48, 0.51, 0.55)
								d.roughness = 0.38; d.metallic = 0.55
					elif wid == W_SHOTGUN:
						# PROF24 wsA: generic grey lift made the whole
						# shotgun (incl. buttplate) pale blue-grey in
						# handclose. Part contrast by surface (GLB order
						# Wood/Metal/DarkMetal/Black): dark walnut stock,
						# steel barrel, dark receiver.
						match si:
							0: # Wood stock/pump
								d.albedo_color = Color(0.30, 0.17, 0.08)
								d.roughness = 0.80; d.metallic = 0.0
							1: # Metal barrel
								d.albedo_color = Color(0.30, 0.32, 0.35)
								d.roughness = 0.50; d.metallic = 0.35
							2: # DarkMetal receiver/mag tube
								d.albedo_color = Color(0.16, 0.17, 0.19)
								d.roughness = 0.50; d.metallic = 0.55
							_: # Black controls/pad
								d.albedo_color = Color(0.07, 0.07, 0.08)
								d.roughness = 0.85; d.metallic = 0.05
					elif wid == W_SMG:
						# PROF24 wsA: same pale generic lift as shotgun.
						# GLB order DarkMetal/Metal/Black/Grey.
						match si:
							0: # DarkMetal receiver/stock
								d.albedo_color = Color(0.17, 0.18, 0.20)
								d.roughness = 0.55; d.metallic = 0.45
							1: # Metal barrel/accents
								d.albedo_color = Color(0.28, 0.30, 0.33)
								d.roughness = 0.52; d.metallic = 0.35
							2: # Black grip/mag
								d.albedo_color = Color(0.08, 0.08, 0.09)
								d.roughness = 0.85; d.metallic = 0.05
							_: # Grey furniture
								d.albedo_color = Color(0.19, 0.20, 0.22)
								d.roughness = 0.70; d.metallic = 0.20
					else:
						d.albedo_color = d.albedo_color.lerp(
							Color(0.66, 0.68, 0.71), 0.66) # PROF2: lift dark blob carry
						d.roughness = clampf(d.roughness, 0.35, 0.8)
						d.metallic = maxf(d.metallic, 0.35)
					mi.set_surface_override_material(si, d)
	for c in n.get_children():
		_polish_downloaded(c, wid)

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
			_box(root, Vector3(0.042, 0.062, 0.155), Vector3(0, 0.018, 0.158), _mat_polymer) # stock PROF23 wsA: trimmed 13mm fwd with shared long-gun grip move
			_box(root, Vector3(0.046, 0.082, 0.020), Vector3(0, 0.012, 0.242), _mat_grip) # butt pad PROF23 wsA: rear face z 0.265->0.252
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
			_box(root, Vector3(0.048, 0.105, 0.230), Vector3(0, -0.028, 0.250), _mat_wood, Vector3(-9, 0, 0)) # stock PROF23 wsA: shortened further 30mm, butt into shoulder
			_box(root, Vector3(0.048, 0.108, 0.024), Vector3(0, -0.052, 0.362), _mat_grip, Vector3(-9, 0, 0)) # butt pad PROF23 wsA: rear face z 0.404->0.374, slimmer plate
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
			_cyl(root, 0.019, 0.019, 0.090, Vector3(0, 0.038, 0.155), _mat_steel, Vector3(90, 0, 0)) # buffer tube PROF23 wsA: stock fully collapsed, butt 40mm fwd into shoulder pocket
			_box(root, Vector3(0.046, 0.085, 0.125), Vector3(0, 0.012, 0.262), _mat_tan, Vector3(-4, 0, 0)) # collapsible stock PROF23 wsA: collapsed further 33mm fwd
			_box(root, Vector3(0.046, 0.108, 0.026), Vector3(0, -0.008, 0.338), _mat_grip, Vector3(-4, 0, 0)) # butt pad PROF23 wsA: rear face z 0.391->0.351, slimmer plate (less slab behind shoulder)
			_box(root, Vector3(0.056, 0.026, 0.115), Vector3(-0.006, 0.076, 0.262), _mat_polymer) # cheek riser PROF23 wsA: top y 0.079->0.089, 28mm fwd, 6mm inboard pad toward cheek, wider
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
			"max_range": 60.0, "speed": 90.0, "age": 0.0})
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
	# Muzzle smoke: pale wisp that dissipates FORWARD.
	# PROF3 WS-B: PROF2 puffs still drifted above/behind the head
	# in the integration clip — slow (1.6-2.6 m/s), 0.45 s life,
	# buoyant and aimed up the pitched barrel from beside the
	# face. Now: fast forward jet (3.4-4.8 m/s), 0.30 s life,
	# slight sink instead of buoyancy, tight 7-degree cone,
	# smaller/fainter, spawned clear of the muzzle. It cannot
	# climb above the head: direction y is clamped in
	# play_muzzle_flash and gravity pulls it down.
	var smoke_pm := _fx_process(
		[[0.0, Color(0.82, 0.84, 0.88, 0.0)],
		 [0.18, Color(0.80, 0.82, 0.86, 0.16)],
		 [0.65, Color(0.76, 0.78, 0.82, 0.08)],
		 [1.0, Color(0.74, 0.76, 0.80, 0.0)]],
		[[0.0, 0.30], [0.55, 0.75], [1.0, 1.15]],
		3.4, 4.8, -0.55, 7.0, 3.2, 50.0, 0.01)
	var smoke_quad := _fx_quad(Vector2(0.10, 0.10), false, _soft_texture())
	for i in range(4):
		_smokes.append(_fx_emitter(5, 0.30, smoke_pm, smoke_quad, 0.9))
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
			W_PISTOL: _muzzle.position = Vector3(0, 0.048, -0.212) # PROF7: follows slimmed slide
			W_SMG: _muzzle.position = Vector3(0, 0.042, -0.45)
			W_SHOTGUN: _muzzle.position = Vector3(0, 0.052, -0.74)
			W_RIFLE: _muzzle.position = Vector3(0, 0.052, -0.67)
			_: _muzzle.position = Vector3(0, 0, -0.2)
		_muzzle_base = _muzzle.position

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
	# PROF3 WS-B: rifle recoil travel/rise trimmed (0.115/0.52 ->
	# 0.100/0.46) — still a readable shove + muzzle climb, less
	# sustained-burst climb feeding the accuracy regression.
	var travel: float = {W_PISTOL: pistol_recoil_travel, W_SMG: 0.075,
		W_SHOTGUN: 0.130, W_RIFLE: rifle_recoil_travel}.get(_shown_weapon, 0.04)
	var rise: float = {W_PISTOL: pistol_recoil_rise, W_SMG: 0.42,
		W_SHOTGUN: 0.62, W_RIFLE: rifle_recoil_rise}.get(_shown_weapon, 0.2)
	var rc := clampf(_recoil, -0.1, 0.6)
	# PROF2/3 WS-B carry+aim read: long guns hid behind the torso
	# (receiver/stock invisible, only barrel + stock spike). Carry
	# lifts/rolls/yaws the model outboard into a visible diagonal;
	# aim yaws the stock out to the right shoulder and shifts the
	# gun right of the spine, muzzle in toward the crosshair.
	var is_long_m := _shown_weapon in [W_SMG, W_SHOTGUN, W_RIFLE]
	var carry_k := (1.0 - _aim_blend) * _pose_weight if is_long_m else 0.0
	var aim_k := _aim_blend * _pose_weight if is_long_m else 0.0
	# PROF5 WS-A: pistol grip offset rides aim blend (support IK and
	# muzzle follow m.transform, so hands stay on the shifted gun).
	var pistol_k := _aim_blend * _pose_weight \
		if _shown_weapon == W_PISTOL else 0.0
	var off := Transform3D(
		Basis(Vector3.RIGHT, -0.85 * _trans_dip + rise * rc)
			* Basis(Vector3.UP, long_model_carry_yaw * carry_k
				+ long_model_aim_yaw * aim_k)
			* Basis(Vector3.FORWARD, long_model_carry_roll * carry_k
				+ long_model_aim_roll * aim_k),
		Vector3(long_model_carry_out * carry_k
				+ long_model_aim_out * aim_k,
			-0.20 * _trans_dip + 0.012 * rc
				+ long_model_carry_lift * carry_k
				+ long_model_aim_lift * aim_k,
			0.10 * _trans_dip + travel * rc + long_model_carry_back * carry_k)
		+ pistol_grip_off * pistol_k)
	_model_off = off
	m.transform = base * off
	# Muzzle marker rides the same offset (it is a sibling of the
	# model, not a child): flash/smoke/projectile origin and the
	# barrel direction stay on the visible gun through carry yaw,
	# aim yaw and recoil instead of lagging at the old line.
	if _muzzle:
		_muzzle.transform = Transform3D(off.basis, off * _muzzle_base)

## PROF5 WS-A: align the pistol model basis toward the camera axis
## in aim (same construction as _align_long_gun, pistol only), so
## the slide/barrel line converges on the crosshair from behind
## instead of reading as a detached slab beside the head. Pivots at
## the grip origin; recoil rise / holster dip re-applied. Runs after
## the arm pose, before support IK, so the left hand wraps the
## aligned grip.
func _align_pistol() -> void:
	if _skel == null or not _models.has(_shown_weapon):
		return
	var m := _models[_shown_weapon] as Node3D
	var base: Transform3D = _model_base.get(_shown_weapon, Transform3D.IDENTITY)
	var dir := Vector3.FORWARD
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam != null:
		dir = -cam.global_transform.basis.z.normalized()
	elif _hero != null and is_instance_valid(_hero) \
			and "model_root" in _hero:
		var mr := _hero.get("model_root") as Node3D
		if mr != null:
			dir = -mr.global_transform.basis.z.normalized()
	# PROF8 WS-B: profile yaw offset (see long_aim_yaw_off).
	if absf(pistol_aim_yaw_off) > 0.001:
		dir = (Basis(Vector3.UP, pistol_aim_yaw_off) * dir).normalized()
	var rc := clampf(_recoil, -0.1, 0.6)
	var pitch_axis := Vector3.UP.cross(dir)
	if pitch_axis.length_squared() > 0.001:
		pitch_axis = pitch_axis.normalized()
		dir = (Basis(pitch_axis, -pistol_recoil_rise * rc + 0.85 * _trans_dip) * dir).normalized()
	var z_ax := -dir
	var x_ax := Vector3.UP.cross(z_ax)
	if x_ax.length_squared() < 0.001:
		x_ax = Vector3.RIGHT
	x_ax = x_ax.normalized()
	var y_ax := z_ax.cross(x_ax).normalized()
	var desired := Basis(x_ax, y_ax, z_ax)
	var rh_idx := _skel.find_bone("RightHand")
	if rh_idx < 0:
		return
	var parent_basis := (_skel.global_transform.basis \
		* _skel.get_bone_global_pose(rh_idx).basis \
		* GRIP_BASIS).orthonormalized()
	var target_off := (parent_basis.inverse() * desired).orthonormalized()
	var w := _pose_weight * _aim_blend * pistol_align_w \
		* (1.0 - _trans_dip)
	if w <= 0.01:
		return
	var q := _model_off.basis.get_rotation_quaternion().slerp(
		target_off.get_rotation_quaternion(), clampf(w, 0.0, 1.0))
	var off := Transform3D(Basis(q), _model_off.origin)
	_model_off = off
	m.transform = base * off
	if _muzzle:
		_muzzle.transform = Transform3D(off.basis, off * _muzzle_base)

## PROF4 WS-B: align the long-gun model basis to the direction the
## player reads from behind. Aim: barrel parallel to the camera
## axis, so the stock->muzzle screen line converges on the
## crosshair instead of pointing below/right of it (was 25 deg
## off-axis). Carry: low-ready, barrel forward-down and slightly
## across, receiver outboard of the torso instead of a slab
## occluded across the waist. Runs in _apply_pose after the arm
## pose (fresh RightHand bone) and before the support-hand IK, so
## the support hand solves onto the aligned gun. Pivots at the
## grip origin; recoil rise and transition dip are re-applied on
## the aligned basis so the kick still reads.
func _align_long_gun() -> void:
	if _skel == null or not _models.has(_shown_weapon):
		return
	var m := _models[_shown_weapon] as Node3D
	var base: Transform3D = _model_base.get(_shown_weapon, Transform3D.IDENTITY)
	# Desired barrel direction (world).
	var hero_fwd := Vector3.FORWARD
	if _hero != null and is_instance_valid(_hero) \
			and "model_root" in _hero:
		var mr := _hero.get("model_root") as Node3D
		if mr != null:
			hero_fwd = -mr.global_transform.basis.z
			hero_fwd.y = 0.0
			hero_fwd = hero_fwd.normalized()
	var carry_dir := (Basis(Vector3.UP, long_carry_yaw_left) * hero_fwd) \
		* cos(long_carry_pitch) + Vector3.DOWN * sin(long_carry_pitch)
	var aim_dir := hero_fwd
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam != null:
		aim_dir = -cam.global_transform.basis.z.normalized()
	# PROF8 WS-B: profile offset (aim only; carry slerp unchanged).
	if absf(long_aim_yaw_off) > 0.001:
		aim_dir = (Basis(Vector3.UP, long_aim_yaw_off) * aim_dir).normalized()
	if absf(long_aim_pitch_off) > 0.001:
		var pright := aim_dir.cross(Vector3.UP)
		if pright.length_squared() > 0.001:
			aim_dir = (Basis(pright.normalized(), long_aim_pitch_off) * aim_dir).normalized()
	var dir := carry_dir.slerp(aim_dir, _aim_blend).normalized()
	# Recoil muzzle rise + holster dip pitch the aligned barrel.
	var rise: float = {W_SMG: 0.42, W_SHOTGUN: 0.62,
		W_RIFLE: rifle_recoil_rise}.get(_shown_weapon, 0.2)
	var rc := clampf(_recoil, -0.1, 0.6)
	var pitch_axis := Vector3.UP.cross(dir)
	if pitch_axis.length_squared() > 0.001:
		pitch_axis = pitch_axis.normalized()
		# pitch_axis points screen-left, so +angle pitches down.
		dir = (Basis(pitch_axis, -rise * rc + 0.85 * _trans_dip) * dir).normalized()
	# Desired weapon basis: -Z along barrel, +Y up (sights up).
	var z_ax := -dir
	var x_ax := Vector3.UP.cross(z_ax)
	if x_ax.length_squared() < 0.001:
		x_ax = Vector3.RIGHT
	x_ax = x_ax.normalized()
	var y_ax := z_ax.cross(x_ax).normalized()
	var desired := Basis(x_ax, y_ax, z_ax)
	# Model offset basis that lands the weapon on `desired`:
	# world = bone * GRIP * (base * off); base is identity for guns.
	var rh_idx := _skel.find_bone("RightHand")
	if rh_idx < 0:
		return
	var parent_basis := (_skel.global_transform.basis \
		* _skel.get_bone_global_pose(rh_idx).basis \
		* GRIP_BASIS).orthonormalized()
	var target_off := (parent_basis.inverse() * desired).orthonormalized()
	var w := _pose_weight * lerpf(long_align_carry_w, long_align_aim_w,
		_aim_blend) * (1.0 - _trans_dip)
	if w <= 0.01:
		return
	var q := _model_off.basis.get_rotation_quaternion().slerp(
		target_off.get_rotation_quaternion(), clampf(w, 0.0, 1.0))
	var off := Transform3D(Basis(q), _model_off.origin)
	_model_off = off
	m.transform = base * off
	if _muzzle:
		_muzzle.transform = Transform3D(off.basis, off * _muzzle_base)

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
	if _current == W_PISTOL:
		# PROF7 WS-B: compact pistol flash (see pistol_flash_xy).
		var pfs := randf_range(0.85, 1.05) * pistol_flash_xy * strength
		_flash.scale = Vector3(pfs, pfs, randf_range(0.9, 1.2) * strength)
		_flash.position.z -= 0.04
		_flash_light.light_energy = 1.4 * strength
		_flash_light.omni_range = 4.0 * strength
		_flash_t = pistol_flash_dur
		_flash_dur_cur = pistol_flash_dur
		_flash_light_e = 1.4 * strength
	elif _current == W_RIFLE:
		# PROF5: compact flash hugging the muzzle — narrow XY
		# (no white blob over muzzle/enemy), long Z spike,
		# pushed a touch forward so the muzzle tip stays visible
		# behind it, dimmer/shorter light, briefer life.
		var fs := randf_range(0.85, 1.05) * rifle_flash_xy * strength
		_flash.scale = Vector3(fs, fs, randf_range(0.9, 1.2) * strength)
		_flash.position.z -= 0.05
		_flash_light.light_energy = 1.5 * strength
		_flash_light.omni_range = 4.5 * strength
		_flash_t = rifle_flash_dur
		_flash_dur_cur = rifle_flash_dur
		_flash_light_e = 1.5 * strength
	else:
		_flash.scale = Vector3.ONE * randf_range(0.85, 1.30) * strength
		_flash_light.light_energy = 2.6 * strength
		_flash_light.omni_range = 7.0 * strength
		_flash_t = 0.07
		_flash_dur_cur = 0.07
		_flash_light_e = 2.6 * strength
	_flash.visible = true
	_flash_light.position = _muzzle.position
	_flash_light.visible = true
	_flash_strength = strength
	var smoke := _smokes[_smoke_idx % _smokes.size()] as GPUParticles3D
	_smoke_idx += 1
	# PROF3 WS-B: smoke jets forward and dissipates — never up.
	# Barrel pitch (aim/recoil) is flattened out of the direction
	# and the spawn sits 0.12 m clear of the muzzle, so puffs
	# cannot drift above/behind the head during a burst.
	var sdir := barrel_dir_world()
	sdir.y = minf(sdir.y, 0.0)
	sdir = sdir.normalized() if sdir.length_squared() > 0.01 else Vector3.FORWARD
	smoke.global_transform = Transform3D(
		_basis_y_along(sdir),
		muzzle_world() + sdir * 0.12)
	smoke.restart()
	smoke.emitting = true

func add_recoil(amount: float) -> void:
	# Spring impulse: fast kick, damped settle (overshoot-free).
	_recoil_vel += amount * 21.0 # PROF2: stronger kick impulse

## PROF WS-B telemetry for the hero camera micro-kick + harnesses.
## Peak-held so the camera nudge survives long frames (15 fps
## capture / low-end phones) instead of decaying inside one frame.
func recoil_value() -> float:
	# PROF3 WS-B accuracy: the hero camera adds 0.14 * this to its
	# rendered pitch, and camera_forward() is the aim ray — at
	# full value a rifle burst pitched the crosshair up to ~4.8
	# degrees (1.7 m at 20 m), walking shots over the target and
	# dropping aim assist (9 shots / 2 hits in integration).
	# Scaled to 30%: peak nudge ~1.4 degrees, still readable at
	# 15 fps, aim stays on the person. Model/arm/torso recoil
	# (the visible kick) are unchanged by this scale.
	return _recoil_visual * 0.30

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
	# PROF6 WS-B: reject degenerate spawns. A zero/non-finite dir
	# or speed gave vel ~0, travelled never reached max_range and
	# the slot stayed active+visible forever (frozen tracer bar;
	# PROF5 burst streak hung ~0.93 s disconnected in the trees).
	# There was no age/life cap anywhere in the pool to kill it.
	if dir.length_squared() < 0.0001 or not is_finite(dir.x) \
			or not is_finite(dir.y) or not is_finite(dir.z) \
			or not is_finite(speed) or speed < 1.0 \
			or not is_finite(max_range) or max_range <= 0.0:
		return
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
		slot["age"] = 0.0
		slot["max_range"] = max_range
		var mi := slot["node"] as MeshInstance3D
		mi.global_position = from_pos
		mi.look_at(from_pos + dir, Vector3.UP)
		# P13 WS3: longer tracer so the eye can follow the round
		# exactly to the crosshair point / impact.
		# PROF6 WS-B: shorter body (rifle was 0.85*1.5 = 1.28 m
		# solid bar); still readable, no longer a floating plank.
		mi.scale = Vector3(1.15, 1.15, 1.05 if wid == W_RIFLE else (0.55 if wid == W_SHOTGUN else 0.85))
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

## PROF6 WS-B: single retire path for projectile slots.
func _retire_projectile(slot: Dictionary) -> void:
	slot["active"] = false
	slot["age"] = 0.0
	(slot["node"] as MeshInstance3D).visible = false

func _physics_process(delta: float) -> void:
	for slot in _projectiles:
		if not bool(slot["active"]):
			continue
		# Age itself is advanced in _process (once, real time);
		# physics only enforces the cap before stepping a segment.
		if float(slot.get("age", 0.0)) >= tracer_max_life:
			_retire_projectile(slot)
			continue
		var a: Vector3 = slot["pos"]
		var step: Vector3 = (slot["vel"] as Vector3) * delta
		var b := a + step
		var consumed := false
		if int(slot["wid"]) >= 0 and _segment_cb.is_valid():
			consumed = bool(_segment_cb.call(a, b, slot))
		if consumed:
			_retire_projectile(slot)
			projectiles_hit += 1
			continue
		slot["pos"] = b
		slot["travelled"] = float(slot["travelled"]) + step.length()
		var mi := slot["node"] as MeshInstance3D
		mi.global_position = b
		if float(slot["travelled"]) >= float(slot["max_range"]):
			_retire_projectile(slot)

func _process(delta: float) -> void:
	# PROF6 WS-B tracer watchdog: age is also advanced here so a
	# slot dies at tracer_max_life even if physics steps stall,
	# and an inactive-but-visible node (orphan) is hidden at once.
	# A tracer can therefore never freeze on screen again.
	for slot in _projectiles:
		var pnode := slot["node"] as MeshInstance3D
		if bool(slot["active"]):
			slot["age"] = float(slot.get("age", 0.0)) + delta
			if float(slot["age"]) >= tracer_max_life:
				_retire_projectile(slot)
		elif pnode.visible:
			pnode.visible = false
	_recoil_visual = maxf(clampf(_recoil, 0.0, 0.6),
		_recoil_visual - delta * 0.9) # PROF2: peak holds across 15 fps frames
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
		var fk := clampf(_flash_t / maxf(_flash_dur_cur, 0.001), 0.0, 1.0)
		if _flash_light:
			_flash_light.light_energy = _flash_light_e * fk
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
		_recoil_vel += (-70.0 * _recoil - 9.0 * _recoil_vel) * sdt # PROF2: peak ~0.2 s, settle ~0.6 s, readable at 15 fps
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
	var kick_k: float = {W_PISTOL: pistol_arm_kick, W_SMG: 0.62, W_SHOTGUN: 0.78,
		W_RIFLE: rifle_arm_kick}.get(_current, 0.3) # PROF7: rifle kick trimmed, stock stays clear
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
	# PROF13 WS-C idle carry raise (see prof13_grip): as ground
	# speed -> 0 the long-gun carry lifts toward ready instead of
	# settling into the vertical right-side dangle of the prof12
	# final stand. Fades out with aim; moving carry unchanged.
	var idle_k := 0.0
	if prof13_grip and is_long:
		idle_k = (1.0 - smoothstep(0.35, 1.2, hero_spd)) \
			* (1.0 - _aim_blend)
	if _current == W_PISTOL:
		r_blend = maxf(_aim_blend, 0.38)
	elif is_long:
		# PROF4 WS-B low-ready carry: right arm partway to the aim
		# pose so the rifle rides forward at the right side, both
		# hands on, instead of hanging across/behind the waist.
		r_blend = maxf(_aim_blend, lerpf(long_carry_r_blend,
			p13_idle_r_blend, idle_k))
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
	# PROF4: long guns keep part of the eye offset in low-ready
	# carry (matches r_blend) so the carry arm/gun stay outboard.
	var eye_w := _aim_blend
	if is_long:
		eye_w = maxf(_aim_blend, lerpf(long_carry_eye_w,
			p13_idle_eye_w, idle_k) * (1.0 - _aim_blend)) # PROF13 idle raise
	if eye_w > 0.01 and is_gun:
		# Rifle yaw solve (probe_rifle_yaw): arm Y twist is what
		# un-yaws the barrel (dot 0.55 -> 0.95, pitch +2 deg, hand
		# 1.23 m, support reach 0.45 m); arm X pushed a touch past
		# the solved 0.45 for height. SMG/shotgun share the long
		# pose and offset (not separately solved).
		# PROF2 WS-B: RightArm -Z abducts, so lower Z moves the
		# hands outboard/right, out from behind the head and
		# toward the crosshair line (was tucked at the left
		# shoulder in the integration crops).
		var eye_off_r := pistol_aim_eye_r if _current == W_PISTOL \
			else long_aim_eye_r # PROF3: sweep-tuned, see var defaults
		var eye_off_f := pistol_aim_eye_f if _current == W_PISTOL \
			else long_aim_eye_f
		_offset_bone("RightArm", eye_off_r, _pose_weight * eye_w)
		_offset_bone("RightForeArm", eye_off_f, _pose_weight * eye_w)
	if is_long and _aim_blend < 0.99:
		# PROF3 WS-B carry diagonal: additive arm offsets (sweep-
		# tuned) bring the low-ready gun forward/outboard where
		# the chase camera sees it, instead of behind the shorts.
		_offset_bone("RightArm", long_carry_r_off,
			_pose_weight * (1.0 - _aim_blend))
	if is_long:
		# Two-handed low-ready in carry, blending to the aim grip; chest
		# twist releases as aim comes up.
		_blend_bone("LeftArm", (POSE_L_CARRY_LONG[0] as Vector3).lerp(aim_l[0], _aim_blend) + bob * 0.8, _pose_weight)
		_blend_bone("LeftForeArm", (POSE_L_CARRY_LONG[1] as Vector3).lerp(aim_l[1], _aim_blend), _pose_weight)
		if _aim_blend < 0.99:
			_offset_bone("LeftArm", long_carry_l_off,
				_pose_weight * (1.0 - _aim_blend))
		_blend_bone("Spine1", Vector3(POSE_CHEST_CARRY_LONG.x,
			long_carry_chest_y, POSE_CHEST_CARRY_LONG.z),
			_pose_weight * (1.0 - _aim_blend) * 0.85)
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
	if is_gun and (_aim_blend > 0.01 or is_long):
		# PROF4: long guns blade/protract in carry too, so the
		# support shoulder comes forward and the left hand reaches
		# the rear handguard in low-ready instead of hovering short.
		var blade_w := _aim_blend
		if is_long:
			blade_w = maxf(_aim_blend, long_carry_blade_w * (1.0 - _aim_blend))
		var aw2 := _pose_weight * blade_w
		# PROF3: long guns blade/protract more — the support hand
		# now reaches the foregrip at z=-0.34, further forward.
		# PROF6 WS-A: aim blade lerps from the PROF5 carry blade so
		# the negative aim blade (gun clear of torso) leaves the
		# resolved low-ready carry twist untouched.
		var blade_y := pistol_blade_y
		if is_long:
			blade_y = lerpf(long_blade_carry_y, long_blade_y, _aim_blend)
		_offset_bone("Spine1", Vector3(0.0, blade_y, 0.0), aw2)
		var lsh_x := long_lshoulder_x if is_long else pistol_lshoulder_x
		if prof11_wrap and is_long:
			lsh_x += p11_carry_lshoulder_extra * (1.0 - _aim_blend)
		_offset_bone("LeftShoulder", Vector3(lsh_x, 0.0, 0.0), aw2)
		if is_long:
			# PROF6 WS-A: firing-shoulder protraction (0 = PROF5).
			if absf(long_rshoulder_x) > 0.001:
				_offset_bone("RightShoulder", Vector3(long_rshoulder_x, 0.0, 0.0), aw2)
		else:
			_offset_bone("RightShoulder", Vector3(pistol_rshoulder_x, 0.0, 0.0), aw2)
	# PROF3 WS-A order fix (shared with long guns, logic only):
	# torso/head aim + recoil rock run BEFORE the support IK and
	# finger curl, so the left hand solves onto the gun's final
	# position. Previously the spine twist landed after the IK
	# and dragged the grip away from the solved support hand
	# (open fingers / detached wrap in the integration crops).
	if _current == W_PISTOL and _aim_blend > 0.01 \
			and pistol_spine_lock_w > 0.01:
		var lock_w := _pose_weight * _aim_blend * pistol_spine_lock_w
		_blend_bone("Hips", Vector3.ZERO, lock_w)
		_blend_bone("Spine", Vector3.ZERO, lock_w)
		_blend_bone("Spine1", Vector3(0.0, pistol_blade_y, 0.0), lock_w)
		_blend_bone("Spine2", Vector3.ZERO, lock_w)
		_blend_bone("RightShoulder",
			Vector3(pistol_rshoulder_x, 0.0, 0.0), lock_w)
		_blend_bone("LeftShoulder",
			Vector3(pistol_lshoulder_x, 0.0, 0.0), lock_w)
	_apply_aim_torso_head(delta)
	# PROF19 WS-A: trigger-arm IK + hand orientation on Remy
	# (see prof19_grip_ik) before alignment/support IK, so both
	# solve onto the grip's final in-palm position.
	if prof19_grip_ik and is_gun:
		_solve_trigger_hand(bob)
	# PROF4 WS-B: barrel alignment before the support IK so the
	# left hand solves onto the aligned handguard.
	if is_long:
		_align_long_gun()
	elif _current == W_PISTOL and pistol_align_w > 0.01:
		_align_pistol()
	if support_ik_weight > 0.01 and is_gun:
		_solve_support_hand(support_ik_weight)
	# PROF2 WS-B grip read: orient the support hand onto the gun
	# and curl both hands' fingers around the grip/forend (the
	# open splayed support hand in the integration crops). Runs
	# after the IK so it rides recoil; reload releases the left
	# hand via support_ik_weight.
	if is_gun and _pose_weight > 0.01:
		_apply_grip_hands()
	if reloading_anim and pose_enabled:
		_apply_reload_pose()

## PROF13 WS-C: hero ground speed + idle-carry factor (1 at a
## standstill in carry, 0 moving or aiming), shared by the idle
## support-point/wrist terms below. _apply_pose computes its own
## copy for the arm raise from the same formula.
func _idle_carry_k() -> float:
	if not prof13_grip or _hero == null \
			or not is_instance_valid(_hero) \
			or not ("velocity" in _hero):
		return 0.0
	var hv: Vector3 = _hero.get("velocity")
	var spd := Vector2(hv.x, hv.z).length()
	return (1.0 - smoothstep(0.35, 1.2, spd)) * (1.0 - _aim_blend)

## Support-hand grip point in weapon-model local space (origin at
## grip top, barrel -Z): pistol = left palm wrapping the grip under
## the right hand; long guns = forend/pump/foregrip underside.
func _support_grip_local() -> Vector3:
	# PROF WS-B: grip points pulled rearward to where a support hand
	# actually holds at eye-level aim (rear handguard / magwell edge,
	# pump rear) — the old forend point sat beyond support-arm reach
	# (wrist 0.33 m short, FAIL). Still on the handguard, not the mag.
	# PROF14: adaptive rearward slide (see prof14_slide); carry
	# only, zero in settled aim.
	var slide := (repin_slide * (1.0 - _aim_blend) if prof14_slide else 0.0) \
		+ (p20_aim_slide * _aim_blend if prof20_aim_slide else 0.0) # PROF20: aim slide
	match _current:
		W_PISTOL: return Vector3(-0.018, -0.028, 0.028) # PROF7: grip centre-left
		W_SMG: return Vector3(0.0, -0.045, -0.140 + slide) # PROF25 wsA: +10mm rear comp for gun fwd 10mm. # PROF23 wsA: +10mm rear part-comp for gun fwd 20mm. # PROF22 wsA: local +10mm rear comp.
		W_SHOTGUN: return Vector3(0.0, -0.020, -0.200 + slide) # PROF25 wsA: +22mm rear (10 comp for gun fwd + 12 extra) to lift aim reach margin off the 78mm floor, palm at pump rear/receiver junction, fingers still on pump. # PROF23 wsA: +8mm rear part-comp, still at pump rear edge (pump spans -0.235..-0.425). # PROF22 wsA: local +10mm rear comp., pump rear edge
		# PROF3 WS-B: was z=-0.185 (rear handguard/magwell edge) —
		# the support hand sat beside the face/chest, not on the
		# foregrip. Now mid-handguard/foregrip (procedural model
		# foregrip at z=-0.33), visibly forward along the barrel.
		W_RIFLE: return Vector3(0.0, -0.020, lerpf(
			lerpf(rifle_support_z_carry, p13_idle_support_z,
				_idle_carry_k()), # PROF13: inboard at idle, reach margin
			rifle_support_z, _aim_blend) + slide)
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
		return g + (p13_pistol_wrist_off if prof13_grip else (p12_pistol_wrist_off if prof12_repin else (p11_pistol_wrist_off if prof11_wrap else pistol_support_wrist_off)))
	if _current == W_RIFLE:
		# PROF4: wrist well below-left of the handguard so the
		# palm cups under it (was -0.010/-0.035: hand sat on top
		# of the handguard, open, in the integration crops).
		# PROF10: carry gets its own wrist offset, lerped to the
		# aim offset as the gun comes up (diagonal low-ready puts
		# the support point across the waist, not under a level
		# handguard).
		if prof11_wrap:
			return g + rifle_support_wrist_off_carry.lerp(
				p13_idle_wrist_off, _idle_carry_k()).lerp(
				p11_rifle_wrist_off, _aim_blend) # PROF13 idle wrist inboard
		if prof10_wrap:
			return g + rifle_support_wrist_off_carry.lerp(
				rifle_support_wrist_off, _aim_blend)
		return g + rifle_support_wrist_off
	# PROF3: wrist below + slightly behind + a touch left of the
	# forend so the palm cups under the handguard and fingers
	# wrap up its left side (visible from behind-right camera).
	return g + Vector3(-0.010, -0.035, 0.025)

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

## Weapon-local point in world space (fresh RightHand pose, same
## chain as support_grip_world).
func weapon_local_world(local: Vector3) -> Vector3:
	if _attach == null or not _models.has(_shown_weapon):
		return muzzle_world()
	var rh_idx := _skel.find_bone("RightHand")
	var m := _models[_shown_weapon] as Node3D
	var xf := _skel.global_transform \
		* _skel.get_bone_global_pose(rh_idx) \
		* Transform3D(GRIP_BASIS, GRIP_OFFSET) * m.transform
	return xf * local

## PROF7 WS-B ROOT CAUSE (support palm open/splayed, rifle thumb
## up every burst frame): _aim_bone_world/_roll_bone_world read
## get_bone_global_pose(), which does NOT reflect pose rotations
## set earlier in the same _process until the skeleton updates.
## Hand aim + roll were therefore invisible to the finger/thumb
## solves: their local rotations were computed against the
## pre-roll parent, then the rolled parent was applied on top at
## render — fingers pointed open left of the grip and the thumb
## override landed rolled up beside the handguard. Force a bone
## transform update between stages so every solve reads the pose
## it actually renders in.
func _force_bones() -> void:
	if _skel != null:
		_skel.force_update_all_bone_transforms()

## Wrap the fingers around a grip point by aiming each finger
## segment at it in world space, proximal -> distal with fresh
## bone transforms between stages. Distal segments aim back
## toward the palm (when given) so fingertips hook around the
## far side of the grip/handguard instead of pointing straight
## through it. Thumb aims across the top at half weight (the
## rifle/pistol overrides in _apply_grip_hands re-lay it).
func _curl_fingers(side: String, grip: Vector3, weight: float,
		palm: Vector3 = Vector3.INF, over: Vector3 = Vector3.ZERO) -> void:
	if weight <= 0.01:
		return
	# PROF8 WS-B root cause (flat open palm every round): every
	# segment aimed AT the wrap point, so proximal+middle reached
	# it straight and only the distal joint hooked — fingers
	# pointed open at the guard/grip. Now proximal aims OVER the
	# guard/grip (over = weapon up for rifle, barrel dir for
	# pistol), middle aims just past it, distal hooks back to
	# the palm: a closed wrap over the top, not a point at it.
	for seg in [1, 2, 3]:
		var target := grip
		if seg == 1:
			target = grip + over * 0.055
		elif seg == 2:
			target = grip + over * 0.018
		elif seg == 3 and palm != Vector3.INF:
			target = grip.lerp(palm, 0.45)
		for finger in ["Index", "Middle", "Ring", "Pinky"]:
			var bone := "%sHand%s%d" % [side, finger, seg]
			var idx := _skel.find_bone(bone)
			if idx < 0:
				continue
			var pos := _bone_world_pos(bone)
			var child := _skel.get_bone_children(idx)
			var dir_cur := Vector3.ZERO
			if not child.is_empty():
				dir_cur = _bone_world_pos(
					_skel.get_bone_name(child[0])) - pos
			if dir_cur.length_squared() < 0.000001:
				continue
			_aim_bone_world(bone, dir_cur, target - pos,
				weight * (0.90 if seg == 1 else 0.80))
		_force_bones()
	var thumb := side + "HandThumb1"
	if _skel.find_bone(thumb) >= 0:
		var tpos := _bone_world_pos(thumb)
		var tchild := _skel.get_bone_children(_skel.find_bone(thumb))
		if not tchild.is_empty():
			var tdir := _bone_world_pos(
				_skel.get_bone_name(tchild[0])) - tpos
			_aim_bone_world(thumb, tdir,
				grip + Vector3(0.0, 0.03, 0.0) - tpos, weight * 0.5)
		_force_bones()

## PROF7 WS-B: lay all three left-thumb segments along a target
## pressed to the gun (handguard near side / pistol frame),
## fresh transforms between segments, instead of the shared
## curl's thumb-up aim. Replaces the PROF5/6 two-segment
## override that rendered thumb-up (stale-parent root cause
## above) and never touched Thumb3.
func _lay_left_thumb(target: Vector3, weight: float) -> void:
	for tseg in [1, 2, 3]:
		_aim_finger("LeftHandThumb%d" % tseg, target,
			weight * (0.98 if tseg == 1 else 0.92))


## Weapon-local direction in world space (axes of weapon_local_world).
func _weapon_dir_world(local_dir: Vector3) -> Vector3:
	return (weapon_local_world(local_dir)
		- weapon_local_world(Vector3.ZERO)).normalized()

## PROF9 WS-B: closed support wrap with DISTINCT fingers. Each
## finger gets its own segment targets in weapon-local space,
## spread along the grip/handguard axis, so the wrap reads as
## separate fingers closing around the gun instead of one merged
## mass pointing at a shared curl point.
## Rifle: palm under handguard, fingers up the left side, over the
## top, tips hooking down the right side; index forwardmost
## (thumb side), pinky rearward. Thumb lays forward along the
## left side at guard height (never up).
## Pistol: palm cups left/rear of grip, fingers stacked vertically
## across the grip front (index top under trigger guard, pinky at
## the base), tips hooking to the right side; thumb forward along
## the left frame under the slide.
## PROF11 WS-C: aim one finger segment at a world target, twice
## (second pass on fresh transforms converges the residual the
## 0.90-weight single pass left as splay). Distal segments have
## no child bone: their current direction is taken from the
## parent segment (parent joint -> this joint), so seg3/thumb3
## actually curl instead of keeping clip orientation — the old
## loops skipped them (`child.is_empty(): continue`), which is
## why fingertips stayed open beside the handguard/grip.
func _aim_finger(bone: String, target: Vector3, weight: float) -> void:
	var idx := _skel.find_bone(bone)
	if idx < 0:
		return
	for pass_i in 2:
		var pos := _bone_world_pos(bone)
		var child := _skel.get_bone_children(idx)
		var dir_cur := Vector3.ZERO
		if not child.is_empty():
			dir_cur = _bone_world_pos(_skel.get_bone_name(child[0])) - pos
		else:
			var parent := _skel.get_bone_parent(idx)
			if parent >= 0:
				dir_cur = pos - _bone_world_pos(_skel.get_bone_name(parent))
		if dir_cur.length_squared() < 0.000001:
			return
		_aim_bone_world(bone, dir_cur, target - pos,
			clampf(weight, 0.0, 1.0) if pass_i == 0 else 1.0)
		_force_bones()

func _wrap_support_fingers(weight: float) -> void:
	var fingers := ["Index", "Middle", "Ring", "Pinky"]
	for seg in [1, 2, 3]:
		for fi in fingers.size():
			var bone := "LeftHand%s%d" % [fingers[fi], seg]
			var idx := _skel.find_bone(bone)
			if idx < 0:
				continue
			var local := Vector3.ZERO
			if _current == W_RIFLE:
				if prof13_grip:
					# PROF13: wider rows, tips down the far side
					var zf13: float = _support_grip_local().z \
						+ (float(fi) - 1.5) * p13_rifle_finger_spread
					var s13: Vector3 = [p13_rifle_seg1, p13_rifle_seg2,
						p13_rifle_seg3][seg - 1]
					local = Vector3(s13.x, s13.y, zf13)
				elif prof11_wrap:
					var zf11: float = _support_grip_local().z \
						+ (float(fi) - 1.5) * p11_rifle_finger_spread
					var s11: Vector3 = [p11_rifle_seg1, p11_rifle_seg2,
						p11_rifle_seg3][seg - 1]
					local = Vector3(s11.x, s11.y, zf11)
				elif prof10_wrap:
					var zf10: float = _support_grip_local().z \
						+ (float(fi) - 1.5) * p10_rifle_finger_spread
					var s10: Vector3 = [p10_rifle_seg1, p10_rifle_seg2,
						p10_rifle_seg3][seg - 1]
					local = Vector3(s10.x, s10.y, zf10)
				else:
					var zf: float = _support_grip_local().z \
						+ [-0.036, -0.012, 0.012, 0.036][fi]
					local = ([Vector3(-0.052, 0.015, zf),
						Vector3(-0.015, 0.100, zf),
						Vector3(0.050, 0.020, zf)][seg - 1] as Vector3)
			elif _current == W_PISTOL:
				if prof13_grip:
					# PROF13: wider rows, stronger tip fan, tips
					# further past the grip edge, z stagger so
					# rows separate in silhouette from behind
					var yf13: float = p13_pistol_finger_top \
						- float(fi) * p13_pistol_finger_spread \
						- float(fi) * 0.003 * float(seg - 1) # PROF22 wsA: distal fan down so pinky tip target -0.106 not -0.192 (under grip)
					var sp13: Vector3 = [p13_pistol_seg1,
						p13_pistol_seg2, p13_pistol_seg3][seg - 1]
					local = Vector3(sp13.x, yf13,
						sp13.z + float(fi) * 0.006 * float(seg - 1))
				elif prof12_repin:
					# PROF12: wider rows + protruding tips (see vars)
					# tip fan: distal rows spread further apart
					var yf12: float = p12_pistol_finger_top \
						- float(fi) * p12_pistol_finger_spread \
						- float(fi) * 0.007 * float(seg - 1)
					var sp12: Vector3 = [p12_pistol_seg1, p12_pistol_seg2,
						p12_pistol_seg3][seg - 1]
					local = Vector3(sp12.x, yf12, sp12.z)
				elif prof11_wrap:
					var yf11: float = p11_pistol_finger_top \
						- float(fi) * p11_pistol_finger_spread
					var sp11: Vector3 = [p11_pistol_seg1, p11_pistol_seg2,
						p11_pistol_seg3][seg - 1]
					local = Vector3(sp11.x, yf11, sp11.z)
				elif prof10_wrap:
					var yf10: float = p10_pistol_finger_top \
						- float(fi) * p10_pistol_finger_spread
					var sp10: Vector3 = [p10_pistol_seg1, p10_pistol_seg2,
						p10_pistol_seg3][seg - 1]
					local = Vector3(sp10.x, yf10, sp10.z)
				else:
					var yf: float = -0.045 - float(fi) * 0.022
					local = ([Vector3(-0.045, yf, 0.000),
						Vector3(0.000, yf, -0.045),
						Vector3(0.055, yf, -0.005)][seg - 1] as Vector3)
			else:
				return
			_aim_finger(bone, weapon_local_world(local),
				weight * (0.98 if seg == 1 else 0.95))
			if prof11_wrap and absf(p11_support_curl) > 0.001:
				var e := Vector3.ZERO
				# PROF12: stronger pistol-only flexion, separate hooks
				# PROF13: gentler per-weapon curl (p12 -1.35 made
				# pistol tip rows converge; rifle tips hook down
				# the far side instead of merging on the rail)
				e[p11_curl_axis] = p13_pistol_curl \
					if (prof13_grip and _current == W_PISTOL) \
					else (p13_rifle_curl \
					if (prof13_grip and _current == W_RIFLE) \
					else (p12_pistol_curl \
					if (prof12_repin and _current == W_PISTOL) \
					else p11_support_curl))
				_offset_bone(bone, e, weight)
		_force_bones()

## PROF10 WS-C: per-finger trigger-hand wrap. The shared-point curl
## merged the right fingers into the flat hand visible on the stock
## side in PROF9 (integration item 2). Index rides the trigger
## (forward, high), middle/ring/pinky stack down the grip front
## following its rake, tips hook to the far (left) side so they
## protrude past the grip edge from behind; thumb lays along the
## left side pointing forward, never up. Weapon-local targets;
## long guns share the rifle grip geometry (grip top at origin).
func _wrap_trigger_fingers(weight: float) -> void:
	var fingers := ["Index", "Middle", "Ring", "Pinky"]
	# [seg][finger] weapon-local targets.
	var rows: Array
	if _current == W_PISTOL:
		# PROF12: middle/ring/pinky rows widened (0.032 -> 0.038) and
		# tips pushed further past the grip's left edge so the stack
		# reads as separate fingers from chase distance, not a mass.
		# PROF13: rows widened again (0.038 -> 0.042) and tips
		# pushed to x -0.082, matching the support-hand separation
		# so right and left stacks read as two distinct hands.
		if prof13_grip:
			rows = [
				[Vector3(0.038, -0.010, -0.010), Vector3(0.042, -0.046, 0.018),
					Vector3(0.042, -0.082, 0.028), Vector3(0.040, -0.104, 0.038)],
				[Vector3(0.012, -0.016, -0.050), Vector3(0.008, -0.049, -0.032),
					Vector3(0.008, -0.085, -0.022), Vector3(0.012, -0.106, -0.006)],
				[Vector3(-0.012, -0.018, -0.055), Vector3(-0.058, -0.052, -0.014),
					Vector3(-0.060, -0.088, -0.004), Vector3(-0.042, -0.108, 0.010)]]
		else:
			rows = [
				[Vector3(0.038, -0.010, -0.010), Vector3(0.042, -0.048, 0.018),
					Vector3(0.042, -0.086, 0.028), Vector3(0.040, -0.124, 0.038)],
				[Vector3(0.012, -0.016, -0.050), Vector3(0.008, -0.051, -0.032),
					Vector3(0.008, -0.089, -0.022), Vector3(0.010, -0.127, -0.010)],
				[Vector3(-0.012, -0.018, -0.055), Vector3(-0.070, -0.054, -0.014),
					Vector3(-0.072, -0.092, -0.004), Vector3(-0.068, -0.130, 0.008)]]
	else:
		rows = [
			[Vector3(0.040, -0.026, 0.022), Vector3(0.044, -0.058, 0.040),
				Vector3(0.044, -0.090, 0.055), Vector3(0.042, -0.108, 0.070)],
			[Vector3(0.014, -0.032, -0.022), Vector3(0.010, -0.062, 0.000),
				Vector3(0.010, -0.094, 0.014), Vector3(0.012, -0.110, 0.030)],
			[Vector3(-0.014, -0.036, -0.026), Vector3(-0.055, -0.066, 0.018),
				Vector3(-0.057, -0.098, 0.032), Vector3(-0.040, -0.112, 0.048)]]
	for seg in [1, 2, 3]:
		for fi in fingers.size():
			var bone := "RightHand%s%d" % [fingers[fi], seg]
			var idx := _skel.find_bone(bone)
			if idx < 0:
				continue
			_aim_finger(bone,
				weapon_local_world(rows[seg - 1][fi]),
				weight * (0.98 if seg == 1 else 0.95))
		_force_bones()
	# Thumb along the left side of the grip/frame, pointing forward.
	var thumb_local := Vector3(-0.040, -0.018, -0.045) \
		if _current == W_PISTOL else Vector3(-0.042, -0.010, -0.010)
	for tseg in [1, 2, 3]:
		_aim_finger("RightHandThumb%d" % tseg,
			weapon_local_world(thumb_local),
			weight * (0.98 if tseg == 1 else 0.92))

## PROF11 WS-C: orient the support hand deterministically in
## weapon space: finger direction (wrist -> middle knuckle) plus
## knuckle-row axis (index -> pinky). The old aim+fixed-roll left
## the row diagonal (pistol knuckles ran up-left of the grip,
## rifle knuckles ran across +X instead of along the barrel), so
## fingers aimed at wrap targets from the wrong side and read
## open beside the gun. Two passes on fresh transforms.
func _orient_support_hand(row_local: Vector3, finger_local: Vector3,
		weight: float) -> void:
	var finger_dir := _weapon_dir_world(finger_local)
	var row_desired := _weapon_dir_world(row_local)
	for pass_i in 2:
		var hand := _bone_world_pos("LeftHand")
		var dir_cur := _bone_world_pos("LeftHandMiddle1") - hand
		if dir_cur.length_squared() < 0.000001:
			return
		_aim_bone_world("LeftHand", dir_cur, finger_dir,
			clampf(weight, 0.0, 1.0))
		_force_bones()
		var row_cur := _bone_world_pos("LeftHandPinky1") \
			- _bone_world_pos("LeftHandIndex1")
		var rc := row_cur - finger_dir * row_cur.dot(finger_dir)
		var rd := row_desired - finger_dir * row_desired.dot(finger_dir)
		if rc.length_squared() < 0.000001 or rd.length_squared() < 0.000001:
			return
		var ang := rc.normalized().signed_angle_to(rd.normalized(), finger_dir)
		_roll_bone_world("LeftHand", finger_dir, ang * clampf(weight, 0.0, 1.0))
		_force_bones()

func _apply_grip_hands() -> void:
	# Right hand always wraps its grip while a gun is held.
	var r_grip := weapon_local_world(Vector3(0.0, -0.055, 0.035))
	_force_bones() # PROF7: curl reads the rendered hand pose
	if prof10_wrap and _current in [W_PISTOL, W_SMG, W_SHOTGUN, W_RIFLE]:
		_wrap_trigger_fingers(_pose_weight)
	else:
		_curl_fingers("Right", r_grip, _pose_weight * 1.15,
			_bone_world_pos("RightHand"))
	# Left hand: turn the palm/fingers onto the support grip
	# (hand direction = wrist -> middle-finger base), then curl.
	if support_ik_weight > 0.01:
		var grip := support_grip_world()
		var hand := _bone_world_pos("LeftHand")
		if _skel.find_bone("LeftHandMiddle1") >= 0:
			var dir_cur := _bone_world_pos("LeftHandMiddle1") - hand
			var hand_dir := grip - hand
			if support_wrap_v2 and _current == W_RIFLE:
				# PROF9: fingers point UP around the guard from
				# the palm-under wrist, not forward along it
				# (the flat open pointing palm in PROF8).
				hand_dir = _weapon_dir_world(p11_rifle_hand_dir \
					if prof11_wrap else (p10_rifle_hand_dir \
					if prof10_wrap else Vector3(-0.15, 1.0, -0.35)))
			elif support_wrap_v2 and _current == W_PISTOL:
				# PROF9: finger bases up-forward onto the grip
				# left side from the behind-below wrist.
				hand_dir = _weapon_dir_world(p11_pistol_hand_dir \
					if prof11_wrap else (p10_pistol_hand_dir \
					if prof10_wrap else Vector3(0.20, 0.35, -0.90)))
			elif _current == W_RIFLE and rifle_hand_fwd_w > 0.01:
				hand_dir = hand_dir.normalized().lerp(
					barrel_dir_world(), rifle_hand_fwd_w)
			_aim_bone_world("LeftHand", dir_cur, hand_dir,
				0.90 * support_ik_weight)
			_force_bones() # PROF7: roll/curl solve on fresh pose
			hand = _bone_world_pos("LeftHand")
		if _current == W_RIFLE:
			# PROF4 wrap: roll the palm under the handguard, then
			# curl fingers to a point over its far (right) side so
			# fingertips wrap the top edge visible from behind,
			# instead of splaying open above the handguard.
			if prof11_wrap:
				_orient_support_hand(Vector3(0, 0, -1),
					p11_rifle_hand_dir, support_ik_weight) # row flipped: palm faces guard, flexion curls over top
			else:
				_roll_bone_world("LeftHand", grip - hand,
					rifle_support_roll * support_ik_weight)
				_force_bones()
			var gl := _support_grip_local()
			var wrap := weapon_local_world(Vector3(
				rifle_wrap_target.x, rifle_wrap_target.y,
				gl.z + rifle_wrap_target.z))
			var over_r := (weapon_local_world(Vector3(0.0, 1.0, gl.z))
				- weapon_local_world(Vector3(0.0, 0.0, gl.z))).normalized()
			if support_wrap_v2:
				_wrap_support_fingers(support_ik_weight)
			else:
				_curl_fingers("Left", wrap,
					support_ik_weight * rifle_curl_w,
					_bone_world_pos("LeftHand"), over_r)
			# PROF7: thumb pressed along the handguard near
			# side (all segments, fresh transforms).
			var thumb_tgt := weapon_local_world(Vector3(
				rifle_thumb_target.x, rifle_thumb_target.y,
				gl.z + rifle_thumb_target.z))
			_lay_left_thumb(thumb_tgt, support_ik_weight)
		elif _current == W_PISTOL:
			# PROF5 WS-A: roll support palm onto the grip and curl
			# fingers to a point on its far side (two-hand wrap read
			# from behind, not an open palm facing the camera).
			if prof11_wrap:
				_orient_support_hand(Vector3(0, -1, 0),
					p11_pistol_hand_dir, support_ik_weight)
			else:
				_roll_bone_world("LeftHand", grip - hand,
					pistol_support_roll * support_ik_weight)
				_force_bones()
			var pwrap := weapon_local_world(pistol_wrap_target)
			if support_wrap_v2:
				_wrap_support_fingers(support_ik_weight)
			else:
				_curl_fingers("Left", pwrap,
					support_ik_weight * pistol_curl_w,
					_bone_world_pos("LeftHand"), barrel_dir_world())
			# PROF7: thumb pressed along the frame's left side.
			var pthumb := weapon_local_world(pistol_thumb_target)
			_lay_left_thumb(pthumb, support_ik_weight)
		else:
			_curl_fingers("Left", grip, support_ik_weight * 1.15,
				_bone_world_pos("LeftHand"))

## PROF12 WS-C: re-pin the support hand onto the long gun after
## CarrySway (61) displaced both arms for the stride. Carry only:
## settled aim (aim_blend >= 0.9) is never touched here, and sway
## is zero in aim anyway. Reload/swing/pose gates mirror
## _apply_pose so the hand still releases exactly when it did.
func _repin_support_carry() -> void:
	if not prof12_repin or _skel == null:
		return
	if not pose_enabled or swing_active or reloading_anim:
		return
	if _current not in [W_SMG, W_SHOTGUN, W_RIFLE]:
		return
	if support_ik_weight <= 0.01 or _pose_weight <= 0.01:
		return
	if _aim_blend >= 0.9:
		# PROF20 WS-A settled aim/fire support re-pin + slide
		# (see prof20_aim_slide). Measured here in _process
		# priority 71 where bone poses are fresh -- the same
		# measurement in the physics callback read stale poses
		# and maxed the slide spuriously (wsA20 after1).
		if prof20_aim_slide and support_ik_weight > 0.95 \
				and not reloading_anim:
			_solve_support_hand(support_ik_weight)
			_force_bones()
			p20_aim_wrist_err = _bone_world_pos("LeftHand") \
				.distance_to(support_wrist_world())
			if p20_aim_wrist_err > 0.030 and p20_aim_slide < 0.06:
				p20_aim_slide = minf(0.06,
					p20_aim_slide + p20_aim_wrist_err - 0.015)
				_solve_support_hand(support_ik_weight)
				_force_bones()
				p20_aim_wrist_err = _bone_world_pos("LeftHand") \
					.distance_to(support_wrist_world())
			elif p20_aim_wrist_err < 0.020 and p20_aim_slide > 0.0:
				p20_aim_slide = maxf(0.0, p20_aim_slide
					- 0.20 * get_process_delta_time())
			_apply_grip_hands()
		return
	if p20_aim_slide > 0.0:
		p20_aim_slide = maxf(0.0, p20_aim_slide
			- 0.20 * get_process_delta_time())
	if prof13_grip:
		# PROF13: CarrySway rotated the gun arm after _apply_pose
		# aligned the model, so the barrel itself drifted off the
		# carry direction (worst at the idle settle, where the
		# sway floor keeps a static offset). Re-align the long
		# gun on the fresh RightHand pose, then pin the support
		# hand onto the re-aligned guard, same rendered frame.
		_force_bones()
		_align_long_gun()
	_solve_support_hand(support_ik_weight)
	if prof14_slide:
		# PROF14: measure the landed wrist error; if the target
		# was beyond reach (wrist clamped short of the guard),
		# slide the support point rearward and re-solve in the
		# same frame so the hand ends ON the guard. Decay the
		# slide when the error is small so normal carry/aim
		# geometry returns to the tuned points.
		_force_bones()
		repin_wrist_err = _bone_world_pos("LeftHand") \
			.distance_to(support_wrist_world())
		if repin_wrist_err > 0.030 and repin_slide < 0.09:
			repin_slide = minf(0.09,
				repin_slide + repin_wrist_err - 0.015)
			_solve_support_hand(support_ik_weight)
			_force_bones()
			repin_wrist_err = _bone_world_pos("LeftHand") \
				.distance_to(support_wrist_world())
		elif repin_wrist_err < 0.015 and repin_slide > 0.0:
			repin_slide = maxf(0.0,
				repin_slide - 0.05 * get_process_delta_time())
	_apply_grip_hands()

## PROF19 WS-A: the right pinky (only) is rewritten by the
## animation tree after this rig's _process wrap -- measured
## after1-after3: pinky tip local y +0.018 (clip pose, dangling
## under the grip) while index/middle/ring wrapped, and a direct
## set_bone_pose_rotation on RightHandPinky1 reverted to the
## exact clip quaternion within 0.3 s. Re-wrap the trigger
## fingers in a late physics callback so the rendered frame
## keeps the wrap. Trigger hand only; support/arm solves and
## muzzle geometry untouched.
func _late_grip_repin() -> void:
	if _skel == null or not pose_enabled or swing_active:
		return
	if _current not in [W_PISTOL, W_SMG, W_SHOTGUN, W_RIFLE]:
		return
	if _pose_weight <= 0.01:
		return
	_force_bones()
	_wrap_trigger_fingers(_pose_weight)

## PROF19 WS-A: place the trigger hand on a chest-anchored grip
## target (two-bone IK, elbow down-back-out) and orient the
## RightHand bone so the weapon basis is exact: barrel along the
## desired carry/aim direction, sights up, grip top in the palm.
## Runs after the euler arm blend (which remains the fallback
## when prof19_grip_ik is off) and before alignment/support IK.
func _solve_trigger_hand(bob: Vector3) -> void:
	if _hero == null or not is_instance_valid(_hero) \
			or not ("model_root" in _hero):
		return
	var mr := _hero.get("model_root") as Node3D
	if mr == null:
		return
	var fwd := -mr.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.001:
		return
	fwd = fwd.normalized()
	var mb := Basis.looking_at(fwd, Vector3.UP)
	var chest_bone := "Spine2" if _skel.find_bone("Spine2") >= 0 \
		else "Spine1"
	_force_bones()
	var chest := _bone_world_pos(chest_bone)
	var is_long := _current in [W_SMG, W_SHOTGUN, W_RIFLE]
	var grip_off: Vector3 = (p19_long_carry_grip.lerp(
		p19_long_aim_grip, _aim_blend) if is_long else
		p19_pistol_carry_grip.lerp(p19_pistol_aim_grip, _aim_blend))
	var rc := clampf(_recoil, -0.1, 0.6)
	grip_off += Vector3(0.0, -0.18 * _trans_dip + 0.02 * rc,
		0.08 * _trans_dip + 0.04 * rc) + bob * 0.5
	var grip_pos := chest + mb * grip_off
	# Desired barrel direction, same construction as the align
	# functions so alignment afterwards is a no-op correction.
	var carry_dir: Vector3
	if is_long:
		carry_dir = (Basis(Vector3.UP, long_carry_yaw_left) * fwd) \
			* cos(long_carry_pitch) \
			+ Vector3.DOWN * sin(long_carry_pitch)
	else:
		carry_dir = (Basis(Vector3.UP, p19_pistol_carry_yaw) * fwd) \
			* cos(p19_pistol_carry_pitch) \
			+ Vector3.DOWN * sin(p19_pistol_carry_pitch)
	var aim_dir := fwd
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam != null:
		aim_dir = -cam.global_transform.basis.z.normalized()
	var yaw_off := long_aim_yaw_off if is_long else pistol_aim_yaw_off
	if absf(yaw_off) > 0.001:
		aim_dir = (Basis(Vector3.UP, yaw_off) * aim_dir).normalized()
	if is_long and absf(long_aim_pitch_off) > 0.001:
		var pright := aim_dir.cross(Vector3.UP)
		if pright.length_squared() > 0.001:
			aim_dir = (Basis(pright.normalized(),
				long_aim_pitch_off) * aim_dir).normalized()
	var dir := carry_dir.slerp(aim_dir, _aim_blend).normalized()
	var rise: float = {W_PISTOL: pistol_recoil_rise, W_SMG: 0.42,
		W_SHOTGUN: 0.62, W_RIFLE: rifle_recoil_rise}.get(_current, 0.2)
	var pitch_axis := Vector3.UP.cross(dir)
	if pitch_axis.length_squared() > 0.001:
		dir = (Basis(pitch_axis.normalized(),
			-rise * rc + 0.85 * _trans_dip) * dir).normalized()
	var z_ax := -dir
	var x_ax := Vector3.UP.cross(z_ax)
	if x_ax.length_squared() < 0.001:
		x_ax = Vector3.RIGHT
	x_ax = x_ax.normalized()
	var desired := Basis(x_ax, z_ax.cross(x_ax).normalized(), z_ax)
	var hand_basis := (desired * (GRIP_BASIS
		* _model_off.basis).inverse()).orthonormalized()
	var wrist_target := grip_pos - hand_basis * (GRIP_OFFSET
		+ GRIP_BASIS * _model_off.origin)
	# Two-bone IK: RightArm -> RightForeArm -> RightHand wrist.
	var shoulder := _bone_world_pos("RightArm")
	var elbow := _bone_world_pos("RightForeArm")
	var hand := _bone_world_pos("RightHand")
	var len1 := shoulder.distance_to(elbow)
	var len2 := elbow.distance_to(hand)
	var to_target := wrist_target - shoulder
	if to_target.length_squared() < 0.001 or len1 < 0.01 or len2 < 0.01:
		return
	var dist := clampf(to_target.length(), 0.05, len1 + len2 - 0.012)
	var tdir := to_target.normalized()
	var clamped := shoulder + tdir * dist
	var pole := mb * p19_trigger_pole
	var perp := pole - tdir * pole.dot(tdir)
	if perp.length_squared() < 0.001:
		perp = Vector3.DOWN - tdir * tdir.y
	perp = perp.normalized()
	var cos_a := clampf((len1 * len1 + dist * dist - len2 * len2)
		/ (2.0 * len1 * dist), -1.0, 1.0)
	var upper_dir := tdir * cos(acos(cos_a)) + perp * sin(acos(cos_a))
	_aim_bone_world("RightArm", elbow - shoulder, upper_dir,
		_pose_weight)
	_force_bones()
	var elbow_new := _bone_world_pos("RightForeArm")
	var hand_new := _bone_world_pos("RightHand")
	_aim_bone_world("RightForeArm", hand_new - elbow_new,
		(clamped - elbow_new).normalized(), _pose_weight)
	_force_bones()
	# Orient the hand bone: world basis -> skeleton -> local.
	var rh_idx := _skel.find_bone("RightHand")
	if rh_idx < 0:
		return
	var skel_basis := _skel.global_transform.basis.orthonormalized()
	var new_global := (skel_basis.inverse()
		* hand_basis).orthonormalized()
	var parent := _skel.get_bone_parent(rh_idx)
	var parent_basis := _skel.get_bone_global_pose(parent).basis \
		.orthonormalized() if parent >= 0 else Basis.IDENTITY
	var local_q := (parent_basis.inverse() * new_global) \
		.orthonormalized().get_rotation_quaternion()
	var cur_q := _skel.get_bone_pose_rotation(rh_idx)
	_skel.set_bone_pose_rotation(rh_idx,
		cur_q.slerp(local_q, clampf(_pose_weight, 0.0, 1.0)))
	_force_bones()

func _solve_support_hand(weight: float) -> void:
	# PROF9 WS-B root cause (wrist landing 12-21 cm from its target,
	# PROF8 lh_grip rifle 0.123 / pistol 0.208): the solve read
	# shoulder/elbow/hand global poses set earlier this same
	# _process (arm blend, blade, align) before the skeleton
	# updated, so the upper-arm aim was computed from the stale
	# clip pose. Force fresh transforms first, like the finger
	# solves already do between stages.
	_force_bones()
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
			var pole_out := pistol_support_pole_out \
				if _current == W_PISTOL else lerpf(
					p12_carry_pole_out, long_support_pole_out,
					_aim_blend) # PROF12: elbow outboard in carry, tucked in aim
			pole = b.z * 0.55 - b.x * pole_out + Vector3.DOWN * 0.55
	var perp := pole - dir * pole.dot(dir)
	if perp.length_squared() < 0.001:
		perp = Vector3.DOWN - dir * dir.y
	perp = perp.normalized()
	var cos_a := clampf((len1 * len1 + dist * dist - len2 * len2)
		/ (2.0 * len1 * dist), -1.0, 1.0)
	var a1 := acos(cos_a)
	var upper_dir := dir * cos(a1) + perp * sin(a1)
	_aim_bone_world("LeftArm", elbow - shoulder, upper_dir, weight)
	# PROF7 WS-B: solve the forearm from the FRESH elbow/hand
	# positions. The old chain rotated stale vectors by rw but
	# _aim_bone_world still read the stale parent basis, so the
	# forearm landed rw-rotated off target (wrist short of the
	# grip, palm open beside it).
	_force_bones()
	var elbow_new := _bone_world_pos("LeftForeArm")
	var hand_new := _bone_world_pos("LeftHand")
	var fore_dir := (clamped - elbow_new).normalized()
	_aim_bone_world("LeftForeArm", hand_new - elbow_new, fore_dir, weight)
	_force_bones()

## Rotate a bone so its limb points along desired_dir (world),
## blended by weight from the current pose. Returns the applied
## world-space rotation (for chaining the forearm solve).
func _aim_bone_world(bone_name: String, current_dir: Vector3,
		desired_dir: Vector3, weight: float) -> Quaternion:
	var idx := _skel.find_bone(bone_name)
	# PROF19: was 0.001 -- a 3 cm pinky segment squares to
	# 0.0009, so every right-pinky aim silently early-returned
	# and the pinky stayed in clip pose dangling under the grip
	# (measured after1-after4; direct _aim_finger call left the
	# pose quaternion bit-identical). 1 mm floor instead.
	if idx < 0 or current_dir.length_squared() < 0.000001 \
			or desired_dir.length_squared() < 0.000001:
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

## Roll a bone about a world axis (support palm under the handguard).
func _roll_bone_world(bone_name: String, axis_world: Vector3,
		angle: float) -> void:
	var idx := _skel.find_bone(bone_name)
	if idx < 0 or axis_world.length_squared() < 0.001 \
			or absf(angle) < 0.001:
		return
	var rw := Quaternion(axis_world.normalized(), angle)
	var skel_basis := _skel.global_transform.basis.orthonormalized()
	var global_basis := _skel.get_bone_global_pose(idx).basis.orthonormalized()
	var new_global := (skel_basis.inverse() * Basis(rw) \
		* skel_basis * global_basis).orthonormalized()
	var parent := _skel.get_bone_parent(idx)
	var parent_basis := _skel.get_bone_global_pose(parent).basis \
		.orthonormalized() if parent >= 0 else Basis.IDENTITY
	var local_basis := (parent_basis.inverse() * new_global).orthonormalized()
	_skel.set_bone_pose_rotation(idx, local_basis.get_rotation_quaternion())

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
		# PROF5 WS-A ROOT CAUSE (pistol hands-at-ear in integration,
		# fine in isolated pass): facing lives on model_root, not the
		# hero node (director face_direction rotates model_root only;
		# hero node yaw stays ~0). Using the hero basis made yaw_resid
		# clamp to +/-0.7 with the sign flipping across yaw=PI, so
		# the torso/head twisted opposite ways depending on which
		# side of PI the aim yaw sat — integration (3.11) folded both
		# hands across the face (rh_lat -0.17), isolated (3.26)
		# bladed them outboard (rh_lat +0.27). Use model_root.
		var hf := -_hero.global_transform.basis.z
		if "model_root" in _hero:
			var mr2 := _hero.get("model_root") as Node3D
			if mr2 != null:
				hf = -mr2.global_transform.basis.z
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
		var rw := _pose_weight * (rifle_torso_rock \
			if _current == W_RIFLE else 1.0) # PROF7: less rock dragging stock behind torso
		var rc := clampf(_recoil, 0.0, 0.6)
		_offset_bone("Spine", Vector3(-0.14 * rc, 0.0, 0.04 * rc), rw)
		_offset_bone("Spine1", Vector3(-0.24 * rc, 0.0, 0.07 * rc), rw)
		_offset_bone("Head", Vector3(-0.18 * rc, 0.0, 0.0), rw)
		_offset_bone("RightShoulder", Vector3(-0.28 * rc, 0.0, -0.08 * rc), rw)
		_offset_bone("LeftShoulder", Vector3(-0.18 * rc, 0.0, 0.05 * rc), rw)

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
