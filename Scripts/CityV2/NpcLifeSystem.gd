class_name NpcLifeSystem
extends RefCounted

## ANIMATION OVERHAUL WS-B: shared NPC-life logic for both pedestrian
## systems (RealisticPedAgent in TestPedestrianRealisticManager and
## PedestrianController). Pure/static helpers only — no nodes, no
## allocations beyond small dictionaries — so both managers can use
## identical gait variety, separation steering and danger reactions
## without duplicating the maths (duplicated dressing/steering paths
## are how remnants survived previous sweeps).
##
## Everything here is deterministic from a seed: the same pool slot
## recycled with a new spawn serial is a visibly different walker
## (stride, arm swing, posture, phase), and a crowd spawned in one
## frame never marches in lockstep.

## Per-ped gait/personality profile from a seed (ped_id + spawn serial).
## tempo: cadence multiplier. stride_k: multiplies graph speed_k, so
## long-stride peds take fewer, longer steps at the same ground speed
## and short-stride peds patter — foot-sync is preserved because the
## BlendSpace TimeScale compensates (see CharacterAnimGraph).
## arm_amp: arm-swing amplitude multiplier. posture_lean: constant
## forward stoop (rad, negative = upright/arch). sway: lateral hip
## sway multiplier. phase: walk-cycle phase offset 0..1 (advance the
## AnimationTree by phase * clip_len on spawn). turn_k: yaw-rate
## multiplier (brisk vs lazy turners). space: personal-space radius.
static func gait_profile(seed_value: int) -> Dictionary:
	var h := func(salt: int) -> float:
		var x := (seed_value * 374761393 + salt * 668265263) & 0x7fffffff
		x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff
		x = x ^ (x >> 16)
		return float(x % 100003) / 100003.0
	return {
		"tempo": 0.86 + h.call(41) * 0.30,        # 0.86..1.16 cadence
		"stride_k": 0.82 + h.call(42) * 0.40,     # 0.82..1.22 stride
		"arm_amp": 0.45 + h.call(43) * 1.15,      # 0.45..1.60 swing
		"posture_lean": -0.03 + h.call(44) * 0.13, # upright..stooped
		"sway": 0.5 + h.call(45) * 1.1,           # hip sway
		"phase": h.call(46),                      # cycle offset 0..1
		"turn_k": 0.75 + h.call(47) * 0.6,        # lazy..brisk turns
		"space": 0.72 + h.call(48) * 0.5,         # personal space m
		"idle_kind": int(h.call(49) * 6.0) % 6,   # idle repertoire slot
	}

## Separation steering: predictive repulsion from neighbours.
## neighbours: Array of [pos: Vector3, vel: Vector3, radius: float].
## Returns a desired-velocity offset (m/s) to add to the ped's
## locomotion velocity: gentle early veer when paths will cross,
## firm push when already inside personal space. Right-hand bias
## (keep-right rule) breaks head-on symmetry so two peds meeting on
## a sidewalk pass each other instead of mirroring forever.
static func separation(pos: Vector3, vel: Vector3,
		neighbours: Array, space: float) -> Vector3:
	var out := Vector3.ZERO
	for n in neighbours:
		var npos: Vector3 = n[0]
		var nvel: Vector3 = n[1]
		var nradius: float = n[2]
		var rel := pos - npos
		rel.y = 0.0
		var dist := rel.length()
		var want := space + nradius
		if dist > want + 1.6 or dist < 0.001:
			continue
		# Closest approach over the next 0.9 s (predictive veer).
		var rel_vel := vel - nvel
		rel_vel.y = 0.0
		var vv := rel_vel.length_squared()
		var t_ca := 0.0
		if vv > 0.01:
			t_ca = clampf(-rel.dot(rel_vel) / vv, 0.0, 0.9)
		var closest := rel + rel_vel * t_ca
		var cdist := closest.length()
		if cdist > want and dist > want:
			continue
		var dir := rel / dist
		# Keep-right: veer to own right when meeting head-on.
		var fwd := vel
		fwd.y = 0.0
		if fwd.length_squared() > 0.04:
			fwd = fwd.normalized()
			var right := Vector3(-fwd.z, 0.0, fwd.x)
			if right.dot(dir) >= -0.2:
				dir = (dir + right * 0.55).normalized()
		var urgency := clampf(1.0 - minf(cdist, dist) / want, 0.0, 1.0)
		out += dir * (0.22 + urgency * urgency * 1.35)
	if out.length() > 1.8:
		out = out.normalized() * 1.8
	return out

## Danger reaction choice by distance + personality. Returns one of
## "duck" (drop/crouch where they stand — point-blank gunfire),
## "cover" (sprint away then crouch at the end), "flee" (plain
## scatter), "film" (brave, far enough), "watch" (freeze and stare).
static func danger_reaction(dist: float, bravery: float,
		roll: float) -> String:
	if dist < 7.0:
		return "duck" if roll < 0.55 else "cover"
	if dist < 14.0:
		if bravery > 0.72 and roll < 0.5:
			return "film"
		return "cover" if roll < 0.6 else "flee"
	if bravery > 0.65:
		return "film" if roll < 0.6 else "watch"
	if bravery < 0.35:
		return "flee"
	return "watch" if roll < 0.55 else "flee"

## Chat turn-taking: in a pair, one talks (big gestures) while the
## other listens (small nods); roles swap every ~2.8 s, offset per
## ped so the two partners are never both gesturing at once.
static func chat_talker(time_sec: float, ped_id: int) -> bool:
	return int(floor(time_sec / 2.8) + ped_id) % 2 == 0

## ANIMATION OVERHAUL integration: WS-D variety assignment per spawn.
## Deterministic from seed+gender so a crowd mixes gaits instead of
## one shared Walk_Loop: females mostly Walk_Female/Run_Female mocap,
## males casual/hurry/happy/sad/slow/limp/formal, everyone an idle
## variant (fold-arms / phone / rail / neutral / lady). Native speeds
## are WS-D's measured foot-excursion values (clip_manifest.json);
## speed_mul scales the ped's ground speed to match the gait's mood
## (hurry faster, limp/slow slower) so clip and travel agree.
## Returns {walk, walk_native, run, run_native, idle, speed_mul,
## style} with full "wsd/..." or "wsb/..." clip paths; callers pass
## them to CharacterAnimGraph.set_walk_variety (missing-clip fallback
## lives in the graph).
static func walk_variety(seed_value: int, gender: String) -> Dictionary:
	var h := func(salt: int) -> float:
		var x := (seed_value * 374761393 + salt * 668265263) & 0x7fffffff
		x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff
		x = x ^ (x >> 16)
		return float(x % 100003) / 100003.0
	var roll: float = h.call(61)
	var walk := "wsb/Walk_Loop"
	var native := 1.75
	var mul := 1.0
	var style := "standard"
	if gender == "female":
		if roll < 0.52:
			walk = "wsd/Walk_Female_Loop"; native = 1.67; mul = 0.96; style = "female"
		elif roll < 0.66:
			walk = "wsd/Walk_Casual_Loop"; native = 1.83; style = "casual"
		elif roll < 0.76:
			walk = "wsd/Walk_Happy_Loop"; native = 2.11; mul = 1.10; style = "happy"
		elif roll < 0.85:
			walk = "wsd/Walk_Hurry_Loop"; native = 2.35; mul = 1.24; style = "hurry"
		elif roll < 0.92:
			walk = "wsd/Walk_Casual_Loop"; native = 1.83; style = "casual"
		else:
			walk = "wsb/Walk_Formal_Loop"; native = 1.75; mul = 1.02; style = "formal"
	else:
		if roll < 0.24:
			walk = "wsd/Walk_Casual_Loop"; native = 1.83; style = "casual"
		elif roll < 0.38:
			walk = "wsd/Walk_Hurry_Loop"; native = 2.35; mul = 1.24; style = "hurry"
		elif roll < 0.48:
			walk = "wsd/Walk_Happy_Loop"; native = 2.11; mul = 1.10; style = "happy"
		elif roll < 0.58:
			walk = "wsd/Walk_Casual_Loop"; native = 1.83; style = "casual"
		elif roll < 0.68:
			walk = "wsb/Walk_Formal_Loop"; native = 1.75; mul = 1.02; style = "formal"
		elif roll < 0.73:
			# READY-ANIM: limp/sad/slow removed from ordinary crowd
			# (Ashraf: people move like disabled people); limp
			# remains only as explicit injured-patient override.
			walk = "wsd/Walk_Casual_Loop"; native = 1.83; style = "casual"
		elif roll < 0.84:
			walk = "wsb/Walk_Formal_Loop"; native = 1.75; mul = 1.02; style = "formal"
		else:
			style = "standard"
	var run := "wsb/Jog_Fwd_Loop"
	var run_native := 3.44
	if gender == "female":
		run = "wsd/Run_Female_Loop"; run_native = 2.64
	var idle_roll: float = h.call(62)
	var idle := "wsd/Idle_Neutral_Loop"
	if gender == "female":
		if idle_roll < 0.30:
			idle = "wsd/Idle_Lady_Loop"
		elif idle_roll < 0.52:
			idle = "wsd/Idle_FoldArms_Loop"
		elif idle_roll < 0.70:
			idle = "wsd/Idle_TalkingPhone_Loop"
		elif idle_roll < 0.85:
			idle = "wsd/Idle_Rail_Loop"
	else:
		if idle_roll < 0.30:
			idle = "wsd/Idle_FoldArms_Loop"
		elif idle_roll < 0.52:
			idle = "wsd/Idle_TalkingPhone_Loop"
		elif idle_roll < 0.68:
			idle = "wsd/Idle_Rail_Loop"
		elif idle_roll < 0.80:
			idle = "wsd/Idle_Rail_Call"
	return {"walk": walk, "walk_native": native, "run": run,
		"run_native": run_native, "idle": idle, "speed_mul": mul,
		"style": style}

## Idle-variant clip for a standing behavior slot (window-shop, wait,
## watch): same pool as walk_variety idles, by idle_kind 0..5.
static func idle_variant(idle_kind: int, gender: String) -> String:
	if gender == "female":
		return ["wsd/Idle_Lady_Loop", "wsd/Idle_FoldArms_Loop",
			"wsd/Idle_TalkingPhone_Loop", "wsd/Idle_Rail_Loop",
			"wsd/Idle_Neutral_Loop", "wsb/Idle_Talking_Loop"][idle_kind % 6]
	return ["wsd/Idle_FoldArms_Loop", "wsd/Idle_TalkingPhone_Loop",
		"wsd/Idle_Rail_Loop", "wsd/Idle_Rail_Call",
		"wsd/Idle_Neutral_Loop", "wsb/Idle_Talking_Loop"][idle_kind % 6]
