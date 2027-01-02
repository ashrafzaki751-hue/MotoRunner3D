class_name PedestrianPool
extends RefCounted

## Pre-allocated pool of street pedestrians.
## FIX WS-A: slots are real rigged bodies (CharacterBodies via
## PedestrianController.setup_body), not shared box meshes. Kind
## rotation guarantees female street pedestrians (Emma/Laura,
## 3 of every 8 slots) alongside male bodies; outfit palettes and
## height vary per slot, district shirt colours re-tint on acquire.
## Meshes/textures are shared resources across slots (same GLB),
## so residency grows by the 5 body kinds' textures once, not per
## ped; inactive slots hide + deactivate their animation graph.

const PedestrianControllerScript := preload("res://Scripts/CityV2/PedestrianController.gd")

const KINDS := ["chr_m02", "emma", "chr_c04", "laura",
		"mission", "emma", "chr_m02", "laura"]
# [top, bottom, skin_mul, hair] per slot rotation.
# PROF15 WS-D: palettes were saturated primaries (bright blue
# 0.20/0.45/0.78, pink, orange, sky) — the "blue/stiff NPC"
# read. Natural muted clothes now: denim, rust, olive,
# burgundy, off-white, slate, mustard, terracotta.
const PALETTES := [
	[Color(0.34, 0.42, 0.55), Color(0.20, 0.22, 0.26), Color.WHITE, Color(0.10, 0.08, 0.07)],
	[Color(0.62, 0.34, 0.26), Color(0.26, 0.24, 0.21), Color(0.92, 0.80, 0.68), Color(0.32, 0.22, 0.14)],
	[Color(0.38, 0.48, 0.34), Color(0.18, 0.19, 0.20), Color(0.78, 0.60, 0.46), Color(0.10, 0.09, 0.09)],
	[Color(0.48, 0.26, 0.30), Color(0.24, 0.26, 0.32), Color(1.05, 0.98, 0.90), Color(0.48, 0.36, 0.20)],
	[Color(0.82, 0.80, 0.76), Color(0.28, 0.30, 0.34), Color(0.85, 0.70, 0.58), Color(0.16, 0.12, 0.10)],
	[Color(0.40, 0.50, 0.52), Color(0.72, 0.66, 0.54), Color.WHITE, Color(0.22, 0.15, 0.10)],
	[Color(0.68, 0.48, 0.24), Color(0.30, 0.34, 0.38), Color(0.70, 0.54, 0.42), Color(0.10, 0.08, 0.07)],
	[Color(0.70, 0.44, 0.34), Color(0.22, 0.26, 0.34), Color(0.95, 0.82, 0.70), Color(0.62, 0.50, 0.38)],
]
const DISTRICT_TOPS := {
	# PHASE15 people variety round 2: 8 tops per district (was 4,
	# neighbours repeated the same shirt colour in frame).
	0: [Color(0.34, 0.42, 0.55), Color(0.62, 0.34, 0.26),
		Color(0.38, 0.48, 0.34), Color(0.48, 0.26, 0.30),
		Color(0.72, 0.62, 0.42), Color(0.30, 0.48, 0.50),
		Color(0.80, 0.78, 0.74), Color(0.36, 0.36, 0.42)],
	1: [Color(0.28, 0.30, 0.34), Color(0.82, 0.80, 0.76),
		Color(0.30, 0.36, 0.48), Color(0.42, 0.30, 0.28),
		Color(0.34, 0.46, 0.40), Color(0.66, 0.50, 0.30),
		Color(0.52, 0.34, 0.42), Color(0.40, 0.52, 0.58)],
	2: [Color(0.68, 0.48, 0.24), Color(0.36, 0.42, 0.48),
		Color(0.66, 0.58, 0.34), Color(0.34, 0.46, 0.36),
		Color(0.74, 0.44, 0.34), Color(0.44, 0.56, 0.62),
		Color(0.84, 0.80, 0.72), Color(0.48, 0.30, 0.36)],
	3: [Color(0.36, 0.42, 0.48), Color(0.68, 0.48, 0.24),
		Color(0.34, 0.46, 0.36), Color(0.66, 0.58, 0.34),
		Color(0.58, 0.32, 0.28), Color(0.38, 0.54, 0.54),
		Color(0.78, 0.74, 0.68), Color(0.42, 0.38, 0.52)],
	4: [Color(0.74, 0.68, 0.56), Color(0.40, 0.50, 0.52),
		Color(0.78, 0.78, 0.76), Color(0.70, 0.44, 0.34),
		Color(0.46, 0.58, 0.42), Color(0.62, 0.36, 0.40),
		Color(0.34, 0.44, 0.60), Color(0.70, 0.58, 0.36)],
}

var _pool: Array = []
var _last_style_hash: int = -1

func initialize(parent: Node3D, max_count: int) -> void:
	for i in range(max_count):
		var ped: PedestrianController = PedestrianControllerScript.new()
		ped.name = "Pedestrian_%d" % i
		ped.ped_id = i
		parent.add_child(ped)
		var kind: String = KINDS[i % KINDS.size()]
		var palette: Array = PALETTES[i % PALETTES.size()]
		# Height variety 0.95-1.04, deterministic per slot.
		var hs := 0.95 + float((i * 29) % 10) * 0.01
		ped.setup_body(kind, palette, hs)
		ped.deactivate()
		_pool.append(ped)

func acquire(district: int, rng: RandomNumberGenerator):
	for ped in _pool:
		if not ped.is_active:
			var tops: Array = DISTRICT_TOPS.get(district, DISTRICT_TOPS[0])
			var si := rng.randi() % tops.size()
			var palette: Array = PALETTES[ped.ped_id % PALETTES.size()]
			var shash: int = si * 1000 + ped.ped_id
			if shash == _last_style_hash:
				si = (si + 1) % tops.size()
				shash = si * 1000 + ped.ped_id
			_last_style_hash = shash
			ped.apply_appearance(tops[si], palette[1], palette[2],
					palette[3], shash)
			return ped
	return null

func release(ped) -> void:
	if ped != null and is_instance_valid(ped):
		ped.deactivate()

func get_all() -> Array:
	return _pool

func get_active_count() -> int:
	var c := 0
	for ped in _pool:
		if ped.is_active:
			c += 1
	return c

## WS-B census: female/male split of pool slots + active peds.
func gender_census() -> Dictionary:
	var female_pool := 0
	var female_active := 0
	var active := 0
	for ped in _pool:
		var is_f: bool = ped.body_kind in ["emma", "laura"]
		if is_f:
			female_pool += 1
		if ped.is_active:
			active += 1
			if is_f:
				female_active += 1
	return {"pool": _pool.size(), "female_pool": female_pool,
		"male_pool": _pool.size() - female_pool, "active": active,
		"female_active": female_active, "male_active": active - female_active}
