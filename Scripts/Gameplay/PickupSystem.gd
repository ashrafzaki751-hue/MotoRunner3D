extends Node3D
## Program 4 Phase G — pickups + side activities (all runtime nodes,
## shared materials, no textures: census + residency untouched).
## Program 5 Item 8 — Vice-City-style weapon/armor/health pickups +
## Gangstar-style promo banners.
##
## Pickups: floating recognizable silhouettes (pistol/SMG/shotgun/bat,
## armor vest, health cross, ammo crate, cash bundle, bribe star) that
## slowly spin + bob inside a pulsing emissive ground ring with a soft
## additive glow disc — colour-coded per kind/weapon like the Vice
## City reference (green armor, pink/magenta guns, cyan shotgun,
## amber pistol, yellow ammo/bribe, pink-red health). Spawn points
## cover alleys, reachable low rooftops (jump/car-roof height), the
## marina/corniche, the three gang territories, the Downtown police
## precinct + hospital point and far districts. Respawn timers per
## item; collecting a weapon unlocks + equips it (repeat = ammo),
## health/armor/bribe keep their Phase G rules (armor absorbs 70%).
## The GameplayDirector's own six pickups are decorated at runtime
## with the same ring/glow/silhouette (defensive, no file edit there).
##
## Promo banners: queued animated top banner (slide + fade + gold
## sweep, Arabic, dark glass + gold accent like the Gangstar
## reference) for mission start/complete/fail, collectible
## milestones, weapon unlocks, stunt/taxi/cash rewards. Mission and
## collectible events are detected by polling their public state
## (MissionSystem/MapSystem files untouched); other systems can call
## show_banner() via group "promo_banners". Small pickups keep the
## existing Arabic toast; banners replace the plain toast only where
## they would duplicate (stunt, taxi fare, mission/milestone news
## still also arrives via the mission toast queue by design of
## Item 4 — the banner is the headline, the toast the detail line).
##
## Sound via the existing GameAudio API only (play_ui/play_stinger),
## reached through GameplayDirector.audio_node or the sibling node;
## GameAudio.gd is not edited. Save format unchanged (stats dict
## gains keys; old saves without them are handled with .get()).

const InteriorMgrScript := preload("res://Scripts/CityV2/InteriorManager.gd")

# kind, position (y = surface height; >0 = low rooftop), respawn s, wid
const SPAWNS := [
	# --- Phase G originals (positions unchanged)
	["armor", Vector3(572.0, 0.0, -190.0), 60.0, 0],    # near spawn, Financial
	["bribe", Vector3(545.0, 0.0, -140.0), 90.0, 0],    # Financial avenue
	["health", Vector3(-115.0, 0.0, -136.0), 60.0, 0],  # Downtown hospital point
	["armor", Vector3(-132.0, 0.0, -160.0), 60.0, 0],   # Downtown police precinct
	["bribe", Vector3(-96.0, 0.0, -124.0), 90.0, 0],    # Downtown
	["health", Vector3(-350.0, 0.0, -918.0), 60.0, 0],  # Corniche promenade
	["bribe", Vector3(-505.0, 0.0, -918.0), 90.0, 0],   # Corniche west
	["armor", Vector3(461.0, 0.0, -84.0), 60.0, 0],     # purple gang centre edge
	# --- Item 8 weapons / ammo / cash (alleys, gangs, marina, roofs)
	["weapon", Vector3(538.0, 0.0, -206.0), 120.0, 1],  # pistol, Financial back alley
	["ammo", Vector3(568.0, 0.0, -258.0), 75.0, 0],     # Financial avenue south
	["weapon", Vector3(578.0, 3.2, -220.0), 150.0, 3],  # shotgun, low rooftop (jump/car roof)
	["weapon", Vector3(461.0, 0.0, -94.0), 150.0, 2],   # SMG, purple gang territory
	["armor", Vector3(369.0, 0.0, -48.0), 90.0, 0],      # red gang territory
	["ammo", Vector3(387.0, 0.0, -32.0), 75.0, 0],      # red gang territory
	["weapon", Vector3(378.0, 3.2, -120.0), 150.0, 2],  # SMG, rooftop over red gang streets
	["armor", Vector3(831.0, 0.0, -331.0), 90.0, 0],    # harbor gang territory
	["ammo", Vector3(847.0, 0.0, -349.0), 75.0, 0],     # harbor gang territory
	["weapon", Vector3(-100.0, 0.0, -160.0), 120.0, 1], # pistol, police precinct yard
	["ammo", Vector3(-132.0, 0.0, -136.0), 75.0, 0],    # hospital/precinct block
	["armor", Vector3(-22.0, 3.2, -260.0), 120.0, 0],   # armor, Downtown low rooftop
	["weapon", Vector3(-450.0, 0.0, -918.0), 120.0, 1], # pistol, Corniche promenade
	["cash", Vector3(-350.0, 0.0, -885.0), 180.0, 0],   # cash, marina approach
	["weapon", Vector3(-415.0, 0.0, -815.0), 150.0, 3], # shotgun, marina streets
	["health", Vector3(550.0, 0.0, 350.0), 60.0, 0],    # south avenue
	["ammo", Vector3(350.0, 0.0, 50.0), 75.0, 0],       # east-central streets
	["cash", Vector3(750.0, 0.0, -350.0), 180.0, 0],    # far east
	["health", Vector3(-350.0, 0.0, -50.0), 60.0, 0],   # west-central streets
	["weapon", Vector3(-715.0, 0.0, -705.0), 150.0, 1], # pistol, far west coast road
	["weapon", Vector3(461.0, 0.0, -60.0), 180.0, 5],  # assault rifle, purple gang heart (risk/reward)
	["ammo", Vector3(566.0, 0.0, -146.0), 75.0, 0],    # rifle ammo by the gun shop
	["cash", Vector3(850.0, 0.0, 150.0), 180.0, 0],     # far east-south
	# --- P12 WS3 hearts (clear red heart, +60): spawn/hospital/gangs
	["heart", Vector3(556.0, 0.0, -168.0), 45.0, 0],    # beside spawn avenue
	["heart", Vector3(-108.0, 0.0, -128.0), 45.0, 0],   # hospital block
	["heart", Vector3(466.0, 0.0, -78.0), 60.0, 0],     # purple gang edge
	["heart", Vector3(374.0, 0.0, -54.0), 60.0, 0],     # red gang streets
	["heart", Vector3(836.0, 0.0, -326.0), 60.0, 0],    # harbor gang edge
	["heart", Vector3(-338.0, 0.0, -912.0), 60.0, 0],   # corniche promenade
	# --- FIX WS-C Vice-City lineup placements (visible, colour-coded)
	["weapon", Vector3(565.0, 0.0, -184.0), 90.0, 1],  # pistol, spawn avenue east sidewalk (in spawn view)
	["weapon", Vector3(557.0, 0.0, -198.0), 90.0, 4],  # bat, spawn avenue west sidewalk
	["weapon", Vector3(563.0, 0.0, -153.0), 120.0, 2], # SMG, gun-shop front
	["armor", Vector3(563.0, 0.0, -163.0), 90.0, 0],   # armour vest, gun-shop approach
	["weapon", Vector3(-126.0, 0.0, -150.0), 120.0, 3], # shotgun, police precinct front
	["weapon", Vector3(378.0, 0.0, -38.0), 150.0, 5],  # rifle, red gang streets
]
const LABELS := {"health": "HEART +60", "armor": "ARMOR", "bribe": "BRIBE ★",
	"ammo": "AMMO", "cash": "CASH", "heart": "HEART +60"}
const WEAPON_AR := ["Fists", "Pistol", "SMG", "Shotgun", "", ""]
const WEAPON_EN := ["Fists", "Pistol", "Compact SMG", "Shotgun", "Bat", "Bolt Rifle"]
# Vice City colour coding: ring/glow colour per kind, per weapon.
const COLORS := {
	"health": Color(1.0, 0.20, 0.28),
	"heart": Color(1.0, 0.14, 0.22),
	"armor": Color(0.35, 1.0, 0.45),
	"bribe": Color(1.0, 0.85, 0.25),
	"ammo": Color(1.0, 0.80, 0.20),
	"cash": Color(0.55, 1.0, 0.60),
	"weapon": Color(1.0, 0.40, 0.95),
}
const WEAPON_COLORS := {
	1: Color(1.0, 0.72, 0.20),  # pistol amber
	2: Color(1.0, 0.40, 0.95),  # SMG magenta
	3: Color(0.30, 0.90, 1.0),  # shotgun cyan
	4: Color(1.0, 0.55, 0.25),  # bat orange
	5: Color(0.45, 1.0, 0.55),  # assault rifle green
}
const MILESTONE_BONUS := {10: 250, 25: 750, 40: 1500, 50: 5000}
const TAXI_POINTS := [
	Vector3(548.0, 0.0, -176.0), Vector3(548.0, 0.0, -60.0),
	Vector3(-108.0, 0.0, -145.0), Vector3(-50.0, 0.0, 50.0),
	Vector3(369.0, 0.0, -18.0), Vector3(-350.0, 0.0, -885.0),
	Vector3(461.0, 0.0, -60.0), Vector3(-350.0, 0.0, -650.0),
]
const BANNER_KINDS := {
	"mission_start": {"accent": Color(0.35, 0.70, 1.0), "icon": "!"},
	"mission_complete": {"accent": Color(1.0, 0.80, 0.25), "icon": "★"},
	"mission_fail": {"accent": Color(1.0, 0.35, 0.30), "icon": "✕"},
	"milestone": {"accent": Color(0.80, 0.45, 1.0), "icon": "◆"},
	"weapon": {"accent": Color(1.0, 0.40, 0.95), "icon": "✦"},
	"reward": {"accent": Color(0.45, 1.0, 0.55), "icon": "CR"},
	"info": {"accent": Color(1.0, 0.80, 0.25), "icon": "★"},
}

# Program 7 localization: English-primary, Arabic toggle.
var _loc_script: GDScript = null
var _loc_checked: bool = false
func _t(en: String, ar: String) -> String:
	if not _loc_checked:
		_loc_checked = true
		if ResourceLoader.exists("res://Scripts/Gameplay/Localization.gd"):
			_loc_script = load("res://Scripts/Gameplay/Localization.gd")
	if _loc_script != null:
		return str(_loc_script.call("t", en, ar))
	return en

func weapon_name(wid: int) -> String:
	return _t(WEAPON_EN[clampi(wid, 0, 5)], WEAPON_AR[clampi(wid, 0, 5)])

var armor: float = 0.0
var stats := {"pickups": 0, "bribes": 0, "stunts": 0, "taxi_fares": 0,
	"taxi_earned": 0, "weapons": 0, "ammo": 0, "cash_pickups": 0}
## Telemetry for harnesses: last banner shown + how many.
var last_banner_title: String = ""
var banners_shown: int = 0

var _hero: Node3D = null
var _hero_state: Node = null
var _crime: Node = null
var _svc: Node = null
var _bike: Node3D = null
var _items: Array = []
var _decor: Array = [] # decorated GameplayDirector pickups {node, spinner, ring, phase}
var _decor_done: bool = false
var _mesh_cache: Dictionary = {}
var _mat_cache: Dictionary = {}
var _last_hp: float = -1.0
var _taxi_lbl: Label = null
var _time: float = 0.0
# Promo banner UI + queue
var _banner_root: Control = null
var _banner_panel: Panel = null
var _banner_accent: ColorRect = null
var _banner_icon: Label = null
var _banner_title: Label = null
var _banner_sub: Label = null
var _banner_sweep: ColorRect = null
var _banner_queue: Array = []
var _banner_state: int = 0 # 0 idle, 1 sliding in, 2 holding, 3 sliding out
var _banner_t: float = 0.0
var _banner_hold: float = 3.2
var _banner_y: float = 118.0
# Mission/collectible watcher (poll public state, files untouched)
var _watch_t: float = 0.0
var _watch_init: bool = false
var _prev_active_id: String = ""
var _prev_completed: int = 0
var _prev_failed: int = 0
var _prev_found: int = 0
var _prev_cash: int = 0
var _prev_done_ids: Dictionary = {}
# Stunt state
var _air_t: float = 0.0
var _air_peak_speed: float = 0.0
var _stunt_cd: float = 0.0
var _slowmo_t: float = 0.0
# Taxi state: 0 idle, 1 to pickup, 2 to dropoff
var _taxi_state: int = 0
var _taxi_target: Vector3 = Vector3.ZERO
var _taxi_from: Vector3 = Vector3.ZERO
var _taxi_t: float = 0.0
var _taxi_beacon: Node3D = null
# P12 WS3 emergency heart: appears near the player at low HP.
var _emergency: Dictionary = {}
var _emergency_t: float = 0.0
var _emergency_cd: float = 0.0
var _rng := RandomNumberGenerator.new()
# PROF8 WS-C: bribe relevance fade (0 hidden .. 1 shown). The star
# only matters while wanted>0 (_collect already refuses at 0), so
# it stays off the roadside during ordinary walk/switch (prof7
# f16-31, f80-89) and fades in when a chase makes it relevant.
var _bribe_k: float = 0.0

func setup(hero: Node3D, hero_state: Node, crime: Node, svc: Node, bike: Node3D, hud: Node) -> void:
	_hero = hero
	_hero_state = hero_state
	_crime = crime
	_svc = svc
	_bike = bike
	_rng.seed = 20261212
	# PROF3 WS-C: run after the hero camera rig (priority 90) so the
	# bribe near-camera yield reads THIS frame's camera position,
	# not last frame's (one frame of full-size star at the edge).
	process_priority = 95
	add_to_group("pickups")
	add_to_group("promo_banners")
	for s in SPAWNS:
		_add_item(str(s[0]), s[1], float(s[2]), int(s[3]))
	_add_item("heart", Vector3(0, -50, 0), 0.0, 0)
	_emergency = _items[_items.size() - 1]
	_emergency["emergency"] = true
	_emergency["active"] = false
	(_emergency["node"] as Node3D).visible = false
	if hud:
		_build_banner_ui(hud)
		_taxi_lbl = Label.new()
		_taxi_lbl.name = "TaxiLabel"
		_taxi_lbl.set_anchors_preset(Control.PRESET_CENTER_TOP)
		_taxi_lbl.offset_left = -320.0
		_taxi_lbl.offset_right = 320.0
		_taxi_lbl.offset_top = 46.0
		_taxi_lbl.offset_bottom = 70.0
		_taxi_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_taxi_lbl.add_theme_font_size_override("font_size", 15)
		_taxi_lbl.add_theme_color_override("font_color", Color(1.0, 0.9, 0.4))
		_taxi_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0))
		_taxi_lbl.add_theme_constant_override("outline_size", 6)
		_taxi_lbl.visible = false
		hud.add_child(_taxi_lbl)
	call_deferred("_decorate_director_pickups")
	print("[Pickups] ready items=", _items.size())

func get_armor() -> float:
	return armor

func set_armor(v: float) -> void:
	armor = clampf(v, 0.0, 100.0)

func _stat_inc(key: String, by: int = 1) -> void:
	stats[key] = int(stats.get(key, 0)) + by

# ------------------------------------------------------------ materials/meshes
## Shared unshaded emissive material per colour+alpha (residency ~0).
func _glow_mat(c: Color, alpha: float, additive: bool = false) -> StandardMaterial3D:
	var key := "%s|%.2f|%d" % [str(c), alpha, 1 if additive else 0]
	if not _mat_cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(c.r, c.g, c.b, alpha)
		m.emission_enabled = true
		m.emission = c
		# CARFIX WS-C: 1.6 blew ring colours out to white in daylight.
		m.emission_energy_multiplier = 1.35 # P5 saturated glow
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		if alpha < 0.999:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		if additive:
			m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			m.no_depth_test = false
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mat_cache[key] = m
	return _mat_cache[key]

func _solid_mat(c: Color) -> StandardMaterial3D:
	var key := "solid|" + str(c)
	if not _mat_cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.55
		m.metallic = 0.35
		_mat_cache[key] = m
	return _mat_cache[key]

func _box_mesh(size: Vector3) -> BoxMesh:
	var key := "box|" + str(size)
	if not _mesh_cache.has(key):
		var bm := BoxMesh.new()
		bm.size = size
		_mesh_cache[key] = bm
	return _mesh_cache[key]

func _cyl_mesh(r: float, h: float) -> CylinderMesh:
	var key := "cyl|%.3f|%.3f" % [r, h]
	if not _mesh_cache.has(key):
		var cm := CylinderMesh.new()
		cm.top_radius = r
		cm.bottom_radius = r
		cm.height = h
		cm.radial_segments = 14
		_mesh_cache[key] = cm
	return _mesh_cache[key]

func _sphere_mesh(r: float) -> SphereMesh:
	var key := "sph|%.3f" % r
	if not _mesh_cache.has(key):
		var sm := SphereMesh.new()
		sm.radius = r
		sm.height = r * 2.0
		sm.radial_segments = 16
		sm.rings = 8
		_mesh_cache[key] = sm
	return _mesh_cache[key]

func _cone_mesh(r: float, h: float) -> CylinderMesh:
	var key := "cone|%.3f|%.3f" % [r, h]
	if not _mesh_cache.has(key):
		var cm := CylinderMesh.new()
		cm.top_radius = r
		cm.bottom_radius = 0.03
		cm.height = h
		cm.radial_segments = 16
		_mesh_cache[key] = cm
	return _mesh_cache[key]

## P12 WS3 clear red heart: two lobes + tapered point, glossy
## emissive red, flattened front-to-back so it reads as a heart
## from any angle while spinning. Optional white cross (health).
func _build_heart(root: Node3D, with_cross: bool) -> void:
	var red := _glow_mat(Color(0.92, 0.08, 0.14), 1.0)
	var l := _part(root, _sphere_mesh(0.27), red, Vector3(-0.21, 0.20, 0))
	l.scale = Vector3(1, 1, 0.62)
	var r := _part(root, _sphere_mesh(0.27), red, Vector3(0.21, 0.20, 0))
	r.scale = Vector3(1, 1, 0.62)
	var cone := _part(root, _cone_mesh(0.40, 0.66), red, Vector3(0, -0.16, 0))
	cone.scale = Vector3(1, 1, 0.62)
	if with_cross:
		var white := _glow_mat(Color(1, 1, 1), 1.0)
		_part(root, _box_mesh(Vector3(0.34, 0.11, 0.06)), white, Vector3(0, 0.08, 0.17))
		_part(root, _box_mesh(Vector3(0.11, 0.34, 0.06)), white, Vector3(0, 0.08, 0.17))

func _ring_mesh() -> TorusMesh:
	if not _mesh_cache.has("ring"):
		var tm := TorusMesh.new()
		# P8-8: was inner 0.98/outer 1.20 (2.4 m cartoon ring).
		# PROF17 wsB: thinner tube (0.09 -> 0.07 m half-width).
		tm.inner_radius = 0.72
		tm.outer_radius = 0.86
		tm.rings = 40
		tm.ring_segments = 6
		_mesh_cache["ring"] = tm
	return _mesh_cache["ring"]

func _disc_mesh(r: float) -> CylinderMesh:
	var key := "disc|%.2f" % r
	if not _mesh_cache.has(key):
		var cm := CylinderMesh.new()
		cm.top_radius = r
		cm.bottom_radius = r
		cm.height = 0.02
		cm.radial_segments = 28
		_mesh_cache[key] = cm
	return _mesh_cache[key]

func _part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3,
		rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 150.0
	parent.add_child(mi)
	return mi

func _item_color(kind: String, wid: int) -> Color:
	if kind == "weapon" and WEAPON_COLORS.has(wid):
		return WEAPON_COLORS[wid]
	return COLORS.get(kind, Color.WHITE)

## P8-4/8: subtle professional presentation — one small ground ring
## (1.34 m) + two faint ground discs. The old build added two
## translucent glow SPHERES (r 1.05 + 0.62) around the item, which
## read as a giant bubble hiding a tiny box (Ashraf photo); removed.
func _add_ring_glow(parent: Node3D, color: Color) -> MeshInstance3D:
	# y offsets clear sidewalk slabs (~0.15) so glow is never buried.
	# PROF3 WS-C: discs are children OF the ring (relative y), so the
	# per-kind ring scale and the bribe near-camera shrink/fade reach
	# them too. As siblings they stayed r=1.05/0.74 m at full size and
	# the bribe's 2.1 m yellow ellipse clipped the frame edge on every
	# close pass (integration item 7) no matter how small the ring got.
	# PROF17 wsB: ring alpha 0.92 -> 0.55, ground discs fainter;
	# the spinning silhouette + label keep weapons findable.
	# PROF19 wsB (ring only): desaturate 38% toward its own
	# luminance + alpha 0.55 -> 0.38, discs fainter still. The
	# yellow bribe/ammo ring read cartoon-neon in daylight;
	# silhouette, label, spin and colour family unchanged.
	# PROF21 wsB: one calmer step (R20 scan: yellow ring still
	# prominent) — desaturate 52%, alpha 0.38 -> 0.30, discs
	# fainter; silhouette/label/spin/colour family unchanged so
	# pickups stay findable, ring just stops shouting.
	# PROF22 wsB: pale-yellow ring still read in R21 scan - one
	# more step: desaturate 64%, alpha 0.30 -> 0.24, discs
	# 0.018/0.035 -> 0.012/0.024. Spinner+label+colour family
	# still carry findability.
	# PROF23 wsB: pale-yellow ring still read in R22 scan - one
	# more measured step: desaturate 72%, alpha 0.24 -> 0.20,
	# discs 0.012/0.024 -> 0.010/0.019. Silhouette/label/spin/
	# colour family unchanged; ring stays findable, stops glowing.
	# CLEAN-PRO P5 (Ashraf: distinct glowing rings, saturated
	# colours): full saturated weapon colour, near-solid ring,
	# visible glow discs. Reverses the PROF17-24 desaturation.
	var ring := _part(parent, _ring_mesh(), _glow_mat(color, 0.95), Vector3(0, 0.22, 0))
	_part(ring, _disc_mesh(1.05), _glow_mat(color, 0.10, true), Vector3(0, -0.05, 0))
	_part(ring, _disc_mesh(0.74), _glow_mat(color, 0.17, true), Vector3(0, -0.03, 0))
	return ring

## PROF3 WS-C: bribe near-camera yield curve by CAMERA distance.
## Returns Vector3(spinner_k, ring_k, label_k): full size from 5 m,
## strongly shrunk/faded inside 5 m (at the natural pass's ~3.5 m:
## star 0.34x, ring+discs 0.45x, label hidden), label only fades in
## past 4 m. Collect radius/gameplay untouched.
func _bribe_near(cam_dist: float) -> Vector3:
	var near := smoothstep(2.0, 5.0, cam_dist)
	return Vector3(0.05 + 0.95 * pow(near, 1.7),
			0.15 + 0.85 * pow(near, 1.5),
			smoothstep(4.0, 5.2, cam_dist))

# PROF4 WS-C: Bribe yield in AIM / close / edge camera. Camera
# distance alone was not enough (professional3 integration item 4):
# in aim the camera is closer + FOV tighter, and once the hero passes
# the bribe it sits at/behind the camera plane at the right edge, so
# ring/star/label filled the bottom-right corner over FIRE even
# though cam_d read ~4-5 m. Yield now combines: (1) distance curve
# on an aim-discounted distance, (2) screen-space edge margin vs the
# ring's projected radius (shrinks before it can clip any edge),
# (3) FIRE-disc zone intersection, (4) behind-camera close pass.
# Returns Vector4(spinner_k, ring_k, label_k, fade_k).
var _fire_btn: Button = null
func _aiming_now() -> bool:
	var director := get_tree().get_first_node_in_group(
		"gameplay_director") if is_inside_tree() else null
	if director == null:
		return false
	if director.has_method("is_aiming_weapon") \
			and bool(director.call("is_aiming_weapon")):
		return true
	return float(director.get("_aim_hold_t")) > 0.0

func _bribe_yield(pos: Vector3, cam: Camera3D, aiming: bool) -> Vector4:
	var center := pos + Vector3(0, 0.95, 0)
	if cam == null:
		var bk0 := _bribe_near(99.0)
		return Vector4(bk0.x, bk0.y, bk0.z, 1.0)
	var cam_d := cam.global_position.distance_to(center)
	# Aim: closer camera + 50 deg FOV magnifies ~1.8x vs chase.
	var eff_d := cam_d * (0.55 if aiming else 1.0)
	var bk := _bribe_near(eff_d)
	var spin_k := bk.x
	var ring_k := bk.y
	var label_k := bk.z
	var fade_k := 0.10 + 0.90 * pow(smoothstep(2.0, 5.0, eff_d), 1.3)
	if aiming:
		# Label never rides the aim frame at readable range.
		label_k *= smoothstep(7.0, 10.5, cam_d)
	# Screen-space edge yield.
	var vp := get_viewport().get_visible_rect().size
	if cam.is_position_behind(center):
		if cam_d < 7.0:
			# At/behind the camera plane the ground ring still
			# sweeps into the bottom corner (integration aim
			# frame): collapse to a faint marker.
			var bk_b := smoothstep(3.0, 7.0, cam_d)
			spin_k = minf(spin_k, 0.05 + 0.5 * bk_b)
			ring_k = minf(ring_k, 0.08 + 0.5 * bk_b)
			label_k = 0.0
			fade_k = minf(fade_k, 0.10 + 0.45 * bk_b)
	else:
		var scr := cam.unproject_position(center)
		# Projected ring radius (ring+discs ~0.60 m world radius).
		var scr_r := cam.unproject_position(center
				+ cam.global_transform.basis.x * 0.60)
		var r_px := maxf(scr.distance_to(scr_r), 1.0)
		var margin := minf(minf(scr.x, vp.x - scr.x),
				minf(scr.y, vp.y - scr.y))
		# Full size while the whole ring fits with 24 px to spare;
		# shrinks/fades as it approaches any edge so it can never
		# clip. Label yields earlier (it is wider than the ring).
		var edge_k := clampf((margin - 24.0) / r_px, 0.0, 1.0)
		edge_k = edge_k * edge_k * (3.0 - 2.0 * edge_k)
		var edge_label_k := clampf((margin - 70.0) / (r_px * 1.6),
				0.0, 1.0)
		spin_k *= 0.06 + 0.94 * edge_k
		ring_k *= 0.08 + 0.92 * edge_k
		label_k *= edge_label_k
		fade_k *= 0.08 + 0.92 * edge_k
		# FIRE zone: ring/star/label must never sit on the disc.
		if _fire_btn == null or not is_instance_valid(_fire_btn):
			_fire_btn = get_tree().root.find_child(
					"TouchFire", true, false) as Button
		var fire_rect := Rect2(vp.x - 210.0, vp.y - 210.0, 210.0, 210.0)
		if _fire_btn != null and _fire_btn.is_visible_in_tree():
			fire_rect = _fire_btn.get_global_rect().grow(46.0)
		if fire_rect.has_point(scr) \
				or fire_rect.grow(r_px * 0.55).has_point(scr):
			spin_k = minf(spin_k, 0.10)
			ring_k = minf(ring_k, 0.12)
			label_k = 0.0
			fade_k = minf(fade_k, 0.14)
	return Vector4(spin_k, ring_k, label_k, fade_k)

## Duplicate a bribe's shared materials so it can fade per-instance
## without fading every yellow pickup. Returns [[mat, base_alpha]].
func _collect_fade_mats(root: Node) -> Array:
	var out: Array = []
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.material_override is StandardMaterial3D:
				var m := (mi.material_override as StandardMaterial3D).duplicate() as StandardMaterial3D
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mi.material_override = m
				out.append([m, m.albedo_color.a])
	return out

## P8-8: real 5-point star (extruded polygon) for the bribe pickup,
## replacing two crossed prisms that read as a yellow slab.
func _star_mesh() -> ArrayMesh:
	if _mesh_cache.has("star"):
		return _mesh_cache["star"]
	var pts: Array[Vector2] = []
	for i in range(10):
		var r := 0.34 if i % 2 == 0 else 0.145
		var a := PI * 0.5 + float(i) * TAU / 10.0
		pts.append(Vector2(cos(a) * r, sin(a) * r))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var d := 0.045
	for i in range(10):
		var a2 := pts[i]
		var b2 := pts[(i + 1) % 10]
		# front fan (centre vertex) + back fan + side quad
		st.set_normal(Vector3(0, 0, 1))
		st.add_vertex(Vector3(0, 0, d)); st.add_vertex(Vector3(a2.x, a2.y, d)); st.add_vertex(Vector3(b2.x, b2.y, d))
		st.set_normal(Vector3(0, 0, -1))
		st.add_vertex(Vector3(0, 0, -d)); st.add_vertex(Vector3(b2.x, b2.y, -d)); st.add_vertex(Vector3(a2.x, a2.y, -d))
		var n := Vector3(b2.y - a2.y, a2.x - b2.x, 0).normalized()
		st.set_normal(n)
		st.add_vertex(Vector3(a2.x, a2.y, -d)); st.add_vertex(Vector3(b2.x, b2.y, -d)); st.add_vertex(Vector3(b2.x, b2.y, d))
		st.add_vertex(Vector3(a2.x, a2.y, -d)); st.add_vertex(Vector3(b2.x, b2.y, d)); st.add_vertex(Vector3(a2.x, a2.y, d))
	var m := st.commit()
	_mesh_cache["star"] = m
	return m

## P8-4: real Quaternius weapon GLB (same models/specs WeaponRig
## uses in hand), scaled to a readable pickup length. Returns null
## if the GLB is missing so the procedural silhouette is the fallback.
const _PICKUP_GUNS := {
	# CLEAN-PRO P5: detailed Poly Haven CC0 pistol/bolt rifle
	# (real scale, centred); SMG/shotgun Quaternius CC0 retained
	# (no detailed CC0 SMG/shotgun in the named sources), bigger.
	1: ["res://Assets/Weapons/pistol_polyhaven.glb", 1.42, Vector3(0.0, -0.019, 0.063), 1.0],
	2: ["res://Assets/Weapons/smg_quaternius.glb", 0.18, Vector3(0.0, -0.075, -0.016), 1.55],
	3: ["res://Assets/Weapons/shotgun_quaternius.glb", 0.17, Vector3(0.0, 0.052, 0.020), 1.35],
	5: ["res://Assets/Weapons/rifle_polyhaven.glb", 0.63, Vector3(0.0, -0.006, -0.013), 1.0],
}
var _gun_scenes: Dictionary = {}
func _build_gun_glb(wid: int) -> Node3D:
	if not _PICKUP_GUNS.has(wid):
		return null
	var spec: Array = _PICKUP_GUNS[wid]
	if not _gun_scenes.has(wid):
		_gun_scenes[wid] = load(str(spec[0])) if ResourceLoader.exists(str(spec[0])) else null
	var scene: PackedScene = _gun_scenes[wid]
	if scene == null:
		return null
	var root := Node3D.new()
	root.name = "Spinner"
	var holder := Node3D.new()
	holder.rotation.y = PI * 0.5 # model +X muzzle -> -Z (as WeaponRig)
	var k := float(spec[1]) * float(spec[3])
	holder.scale = Vector3.ONE * k
	holder.position = (spec[2] as Vector3) * float(spec[3])
	root.add_child(holder)
	var model := scene.instantiate() as Node3D
	holder.add_child(model)
	_polish_gun(model, wid in [1, 5])
	return root

func _polish_gun(n: Node, keep_pbr: bool = false) -> void:
	# CLEAN-PRO P5: Poly Haven PBR untouched; Quaternius colours
	# kept saturated (grey lerp 0.38 -> 0.12).
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 150.0
		if mi.mesh != null and not keep_pbr:
			for si in range(mi.mesh.get_surface_count()):
				var m := mi.get_active_material(si)
				if m is StandardMaterial3D:
					var dup := (m as StandardMaterial3D).duplicate() as StandardMaterial3D
					dup.albedo_color = dup.albedo_color.lerp(Color(0.55, 0.57, 0.60), 0.12)
					dup.roughness = clampf(dup.roughness, 0.35, 0.8)
					dup.metallic = maxf(dup.metallic, 0.35)
					mi.set_surface_override_material(si, dup)
	for c in n.get_children():
		_polish_gun(c, keep_pbr)

## Recognizable floating silhouette per kind/weapon, oversized like
## the reference so it reads at third-person distance. All parts use
## cached shared meshes/materials.
func _build_silhouette(kind: String, wid: int, color: Color) -> Node3D:
	if kind == "weapon":
		var gun := _build_gun_glb(wid)
		if gun != null:
			return gun
	var root := Node3D.new()
	root.name = "Spinner"
	var dark := _solid_mat(Color(0.18, 0.18, 0.22))
	var steel := _solid_mat(Color(0.45, 0.48, 0.52))
	var wood := _solid_mat(Color(0.42, 0.27, 0.14))
	var accent := _glow_mat(color, 1.0)
	match kind:
		"weapon":
			match wid:
				1: # pistol
					_part(root, _box_mesh(Vector3(0.11, 0.14, 0.52)), dark, Vector3(0, 0.10, -0.08))
					_part(root, _box_mesh(Vector3(0.10, 0.30, 0.15)), dark, Vector3(0, -0.10, 0.12), Vector3(14, 0, 0))
					_part(root, _box_mesh(Vector3(0.12, 0.05, 0.20)), accent, Vector3(0, 0.19, -0.20))
				2: # SMG
					_part(root, _box_mesh(Vector3(0.13, 0.20, 0.85)), dark, Vector3(0, 0.08, -0.05))
					_part(root, _cyl_mesh(0.055, 0.34), steel, Vector3(0, 0.10, -0.62), Vector3(90, 0, 0))
					_part(root, _box_mesh(Vector3(0.10, 0.42, 0.15)), dark, Vector3(0, -0.18, -0.18), Vector3(10, 0, 0))
					_part(root, _box_mesh(Vector3(0.11, 0.16, 0.34)), dark, Vector3(0, 0.02, 0.52))
					_part(root, _box_mesh(Vector3(0.14, 0.06, 0.30)), accent, Vector3(0, 0.21, -0.10))
				3: # shotgun
					_part(root, _cyl_mesh(0.05, 1.05), steel, Vector3(0, 0.12, -0.30), Vector3(90, 0, 0))
					_part(root, _cyl_mesh(0.075, 0.42), wood, Vector3(0, 0.02, -0.38), Vector3(90, 0, 0))
					_part(root, _box_mesh(Vector3(0.12, 0.18, 0.42)), dark, Vector3(0, 0.04, 0.28))
					_part(root, _box_mesh(Vector3(0.11, 0.22, 0.48)), wood, Vector3(0, -0.04, 0.68), Vector3(-10, 0, 0))
					_part(root, _box_mesh(Vector3(0.13, 0.05, 0.16)), accent, Vector3(0, 0.20, 0.20))
				5: # assault rifle (long, curved mag, optic, stock)
					_part(root, _box_mesh(Vector3(0.13, 0.20, 0.70)), dark, Vector3(0, 0.10, -0.05))
					_part(root, _box_mesh(Vector3(0.11, 0.16, 0.55)), dark, Vector3(0, 0.10, -0.62))
					_part(root, _cyl_mesh(0.035, 0.30), steel, Vector3(0, 0.12, -1.02), Vector3(90, 0, 0))
					_part(root, _box_mesh(Vector3(0.10, 0.44, 0.16)), dark, Vector3(0, -0.20, -0.12), Vector3(14, 0, 0))
					_part(root, _box_mesh(Vector3(0.11, 0.18, 0.42)), dark, Vector3(0, 0.04, 0.52), Vector3(-6, 0, 0))
					_part(root, _cyl_mesh(0.07, 0.16), steel, Vector3(0, 0.30, -0.05), Vector3(90, 0, 0))
					_part(root, _box_mesh(Vector3(0.14, 0.06, 0.34)), accent, Vector3(0, 0.23, -0.35))
				_: # bat
					_part(root, _cyl_mesh(0.085, 1.05), wood, Vector3(0, 0, 0), Vector3(0, 0, 38))
					_part(root, _cyl_mesh(0.095, 0.16), accent, Vector3(-0.20, 0.26, 0), Vector3(0, 0, 38))
		"armor": # vest
			var vest := _solid_mat(Color(0.16, 0.30, 0.20))
			_part(root, _box_mesh(Vector3(0.62, 0.78, 0.30)), vest, Vector3(0, -0.02, 0))
			_part(root, _box_mesh(Vector3(0.78, 0.22, 0.32)), vest, Vector3(0, 0.42, 0))
			_part(root, _box_mesh(Vector3(0.50, 0.16, 0.34)), accent, Vector3(0, 0.12, 0))
			_part(root, _box_mesh(Vector3(0.50, 0.12, 0.34)), dark, Vector3(0, -0.28, 0))
		"health": # P12 WS3 heart + white cross (was a plain case)
			_build_heart(root, true)
		"heart": # P12 WS3 clear red heart
			_build_heart(root, false)
		"ammo": # olive crate + brass tips
			var olive := _solid_mat(Color(0.30, 0.34, 0.18))
			var brass := _solid_mat(Color(0.85, 0.62, 0.25))
			_part(root, _box_mesh(Vector3(0.66, 0.38, 0.44)), olive, Vector3(0, -0.08, 0))
			_part(root, _box_mesh(Vector3(0.70, 0.10, 0.48)), dark, Vector3(0, 0.16, 0))
			for i in range(3):
				_part(root, _cyl_mesh(0.045, 0.30), brass,
					Vector3(-0.18 + float(i) * 0.18, 0.34, 0))
		"cash": # money bundle
			var green := _solid_mat(Color(0.35, 0.65, 0.38))
			_part(root, _box_mesh(Vector3(0.72, 0.30, 0.42)), green, Vector3.ZERO, Vector3(0, 18, 0))
			_part(root, _box_mesh(Vector3(0.20, 0.34, 0.46)), accent, Vector3.ZERO, Vector3(0, 18, 0))
		"bribe": # SHOOTFIX WS-A: tasteful gold star, ~0.5 m final
			# (see _spin_scale; was 1.19 m at eye height).
			_part(root, _star_mesh(), _solid_mat(Color(0.72, 0.56, 0.26)), Vector3.ZERO) # PROF9 WS-C muted gold
		_:
			_part(root, _box_mesh(Vector3(0.5, 0.5, 0.5)), accent, Vector3.ZERO)
	# P8-8: procedural kinds were oversized/cartoonish; 0.8x reads
	# professional next to the smaller ring. Bat keeps full length.
	if kind != "weapon":
		root.scale = Vector3.ONE * 0.8
	return root

## P10-WS3: short magenta beam over weapon pickups so a gun on the
## ground reads as a gun from down the street (label alone was 25 m).
func _add_weapon_beam(parent: Node3D, color: Color) -> void:
	var beam := MeshInstance3D.new()
	beam.name = "WeaponBeam"
	var cyl := CylinderMesh.new()
	# CLEAN-PRO P5: was a 7 m magenta column hiding the gun and
	# the street behind it; now a short thin light shaft and the
	# saturated ground ring does the findability work.
	cyl.top_radius = 0.14
	cyl.bottom_radius = 0.26
	cyl.height = 2.6
	cyl.radial_segments = 10
	beam.mesh = cyl
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, 0.13)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 1.2
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	beam.material_override = m
	beam.position.y = 1.3
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.visibility_range_end = 130.0
	parent.add_child(beam)

## SHOOTFIX WS-A: final spinner scale per kind. _process used to
## force 1.75 for everything, silently overriding the 0.8 built
## into _build_silhouette — the bribe star (r=0.34) rendered
## 1.19 m wide at 0.95 m height and dominated the frame when
## walked past (walk_shoot.mp4 error 2). Bribe: 0.75 -> 0.51 m.
func _spin_scale(kind: String) -> float:
	if kind == "bribe":
		return 0.52 # PROF9 WS-C ~0.35 m star (was 0.51)
	if kind == "weapon":
		return 1.10 # SLICE D bat 1.05 m x 1.75 read as a giant club
	return 1.75

func _add_item(kind: String, pos: Vector3, respawn_s: float, wid: int) -> void:
	var color := _item_color(kind, wid)
	var node := Node3D.new()
	node.name = "Pickup_" + kind + "_" + str(wid)
	node.position = pos
	node.visible = false
	add_child(node)
	var ring := _add_ring_glow(node, color)
	if kind == "bribe":
		ring.scale = Vector3(0.44, 1.0, 0.44) # PROF9 WS-C ~0.76 m ring (was 1.07)
	if kind in ["weapon", "heart", "armor", "ammo", "health"]:
		_add_weapon_beam(node, color)
	var spinner := _build_silhouette(kind, wid, color)
	spinner.position.y = 0.95
	spinner.rotation.x = -0.10
	node.add_child(spinner)
	# P5 label: weapon name only, no WEAPON: prefix
	var label_text: String = weapon_name(wid) if kind == "weapon" else _t({"health": "HEART +60", "heart": "HEART +60", "armor": "Armor", "bribe": "Bribe ★", "ammo": "Ammo", "cash": "Cash"}.get(kind, kind), str(LABELS.get(kind, kind)))
	var lbl := Label3D.new()
	lbl.text = label_text
	lbl.position = Vector3(0, 1.18 if kind == "bribe" else 1.52, 0) # P5 lower
	lbl.font_size = 52 if kind in ["weapon", "heart", "health", "armor"] else (44 if kind == "bribe" else 52)
	lbl.pixel_size = 0.0021 if kind == "bribe" else \
		(0.0034 if kind in ["weapon", "heart", "health", "armor"] else 0.0034)
	lbl.modulate = color
	lbl.outline_size = 12
	lbl.outline_modulate = Color(0, 0, 0, 0.85)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	# SHOOTFIX WS-A: bribe label only within 12 m.
	lbl.visibility_range_end = 12.0 if kind == "bribe" else \
		(38.0 if kind in ["weapon", "heart", "health", "armor"] else 40.0) # P5
	node.add_child(lbl)
	var fade_mats: Array = []
	if kind == "bribe":
		fade_mats = _collect_fade_mats(spinner) + _collect_fade_mats(ring)
	_items.append({"kind": kind, "wid": wid, "pos": pos, "node": node,
		"spinner": spinner, "ring": ring, "label": lbl, "active": true,
		"fade_mats": fade_mats,
		"respawn": 0.0, "respawn_s": respawn_s,
		"phase": float(_items.size()) * 0.7, "pop": 1.0})

## Give GameplayDirector's six plain pickups the same Vice-City ring,
## glow and silhouette at runtime (its file is another worker's
## territory; this only adds children to its pickup nodes and hides
## its plain core box). Fully defensive: any shape change there just
## skips decoration.
func _decorate_director_pickups() -> void:
	if _decor_done or not is_inside_tree():
		return
	var director := get_tree().get_first_node_in_group("gameplay_director")
	if director == null:
		return
	var theirs = director.get("_pickups")
	if not (theirs is Array) or (theirs as Array).is_empty():
		return
	_decor_done = true
	for pk in theirs:
		if not (pk is Dictionary):
			continue
		var node = pk.get("node")
		if not (node is Node3D) or not is_instance_valid(node):
			continue
		if (node as Node3D).has_node("Item8Ring"):
			continue
		var kind := str(pk.get("kind", ""))
		var wid := int(pk.get("wid", 0))
		if kind == "armor_cash":
			kind = "cash"
		var color := _item_color(kind, wid)
		var holder := Node3D.new()
		holder.name = "Item8Ring"
		(node as Node3D).add_child(holder)
		var ring := _add_ring_glow(holder, color)
		if kind in ["weapon", "armor", "ammo", "health", "heart"]:
			_add_weapon_beam(holder, color)
		var spinner := _build_silhouette(kind, wid, color)
		spinner.position.y = 0.95
		spinner.rotation.x = -0.10
		holder.add_child(spinner)
		var core = pk.get("core")
		if core is MeshInstance3D and is_instance_valid(core):
			(core as MeshInstance3D).visible = false
		_decor.append({"node": node, "spinner": spinner, "ring": ring,
			"kind": kind,
			"phase": float(_decor.size()) * 1.1})
	print("[Pickups] decorated director pickups=", _decor.size())

## Map-marker feed for a future MapSystem hook (its current API has
## no add-marker call, so markers are exposed, not drawn into it).
func map_markers() -> Array:
	var out: Array = []
	for it in _items:
		out.append({"kind": it["kind"], "wid": it["wid"], "pos": it["pos"],
			"active": bool(it["active"])})
	return out

func _focus_pos() -> Vector3:
	if _hero_state and int(_hero_state.get("state")) == 2 \
			and is_instance_valid(_hero_state.get("active_car")):
		return (_hero_state.get("active_car") as Node3D).global_position
	if _hero_state and int(_hero_state.get("state")) == 1 and _bike:
		return _bike.global_position
	return _hero.global_position if _hero else Vector3.ZERO

func _feedback(msg: String) -> void:
	InteriorMgrScript.show_feedback(msg)

func _add_cash(amount: int) -> void:
	if _svc:
		_svc.set("_player_cash", int(_svc.get("_player_cash")) + amount)

## Existing GameAudio API only; node reached via the director's
## audio_node or as a sibling. Silent if absent (harnesses).
func _audio() -> Node:
	var director := get_tree().get_first_node_in_group("gameplay_director") \
		if is_inside_tree() else null
	if director != null:
		var a = director.get("audio_node")
		if a is Node and is_instance_valid(a):
			return a
	if get_parent() != null:
		return get_parent().get_node_or_null("GameAudio")
	return null

func _snd_ui(kind: String = "confirm") -> void:
	var a := _audio()
	if a != null and a.has_method("play_ui"):
		a.call("play_ui", kind)

func _snd_stinger(success: bool) -> void:
	var a := _audio()
	if a != null and a.has_method("play_stinger"):
		a.call("play_stinger", success)

# ------------------------------------------------------------ promo banners
## Public API (group "promo_banners"): queue an animated Arabic
## banner. kind: mission_start/mission_complete/mission_fail/
## milestone/weapon/reward/info.
## P12 integration: one text at a time. While a mission briefing /
## travel / return card owns the screen, mission banners are dropped
## (the card already says it) and any other banner waits its turn.
func _mission_card_open() -> bool:
	var director := get_tree().get_first_node_in_group("gameplay_director") \
		if is_inside_tree() else null
	if director == null:
		return false
	var missions = director.get("missions")
	if missions == null or not is_instance_valid(missions):
		return false
	if missions.has_method("travel_card_open") \
			and bool(missions.call("travel_card_open")):
		return true
	return str(missions.get("_briefing_id")) != ""

func show_banner(title: String, sub: String = "", kind: String = "info",
		hold_s: float = 3.2) -> void:
	if kind in ["mission_start", "mission_complete", "mission_fail"] \
			and _mission_card_open():
		return # the card is the one text on screen
	if _banner_root == null:
		_feedback(title) # headless/no-HUD fallback keeps the news
		return
	if _banner_queue.size() >= 4:
		_banner_queue.pop_front()
	_banner_queue.append({"title": title, "sub": sub, "kind": kind,
		"hold": hold_s})

func _build_banner_ui(hud: Node) -> void:
	_banner_root = Control.new()
	_banner_root.name = "PromoBanner"
	_banner_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_banner_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(_banner_root)

	_banner_panel = Panel.new()
	_banner_panel.name = "BannerPanel"
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_panel.clip_contents = true
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.05, 0.09, 0.88)
	style.border_color = Color(1.0, 0.80, 0.25, 0.95)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.content_margin_left = 18.0
	style.content_margin_right = 18.0
	style.content_margin_top = 10.0
	style.content_margin_bottom = 12.0
	style.shadow_color = Color(0, 0, 0, 0.55)
	style.shadow_size = 8
	_banner_panel.add_theme_stylebox_override("panel", style)
	_banner_panel.visible = false
	_banner_root.add_child(_banner_panel)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 14)
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 18.0
	row.offset_right = -18.0
	row.offset_top = 8.0
	row.offset_bottom = -8.0
	_banner_panel.add_child(row)

	_banner_accent = ColorRect.new()
	_banner_accent.custom_minimum_size = Vector2(5, 40)
	_banner_accent.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_banner_accent.color = Color(1.0, 0.80, 0.25)
	_banner_accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_banner_accent)

	_banner_icon = Label.new()
	_banner_icon.text = "★"
	_banner_icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_icon.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_icon.custom_minimum_size = Vector2(40, 0)
	_banner_icon.add_theme_font_size_override("font_size", 26)
	_banner_icon.add_theme_color_override("font_color", Color(1.0, 0.85, 0.30))
	_banner_icon.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_banner_icon.add_theme_constant_override("outline_size", 6)
	_banner_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_banner_icon)

	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 2)
	row.add_child(col)

	_banner_title = Label.new()
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_title.add_theme_font_size_override("font_size", 19)
	_banner_title.add_theme_color_override("font_color", Color(1.0, 0.90, 0.45))
	_banner_title.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_banner_title.add_theme_constant_override("outline_size", 6)
	_banner_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_banner_title)

	_banner_sub = Label.new()
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_banner_sub.max_lines_visible = 2
	_banner_sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_banner_title.max_lines_visible = 1
	_banner_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_banner_sub.add_theme_font_size_override("font_size", 13)
	_banner_sub.add_theme_color_override("font_color", Color(0.92, 0.95, 1.0))
	_banner_sub.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_banner_sub.add_theme_constant_override("outline_size", 4)
	_banner_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_banner_sub)

	# Gold sweep line along the panel's bottom edge.
	_banner_sweep = ColorRect.new()
	_banner_sweep.color = Color(1.0, 0.80, 0.25)
	_banner_sweep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_sweep.visible = false
	_banner_root.add_child(_banner_sweep)

func _banner_layout() -> void:
	var vp := get_viewport().get_visible_rect().size
	var w := minf(440.0, vp.x * 0.94)
	# SLICE A: content is title 30 + sub 20 + separation + row
	# insets = ~68 px; at h=58 the sub line clipped (Phase-7
	# MISSION PASSED banner). Taller panel, higher slot (the
	# arbiter now yields every other top row to this banner).
	var h := 78.0 if _banner_sub.text != "" else 54.0
	h = minf(h, maxf(vp.y * 0.20, 54.0))
	_banner_y = 84.0
	# Pin minimum sizes first: an autowrap label measured at zero
	# width otherwise inflates the panel to full-screen height.
	_banner_sub.custom_minimum_size = Vector2(maxf(w - 140.0, 120.0), 20.0)
	_banner_title.custom_minimum_size = Vector2(maxf(w - 140.0, 120.0), 30.0)
	_banner_panel.position = Vector2((vp.x - w) * 0.5, _banner_y)
	_banner_panel.size = Vector2(w, h)
	_banner_panel.pivot_offset = Vector2(w, h) * 0.5

func _banner_next() -> void:
	var b: Dictionary = _banner_queue.pop_front()
	var meta: Dictionary = BANNER_KINDS.get(str(b["kind"]), BANNER_KINDS["info"])
	_banner_title.text = str(b["title"])
	_banner_sub.text = str(b["sub"])
	_banner_sub.visible = str(b["sub"]) != ""
	_banner_icon.text = str(meta["icon"])
	_banner_icon.add_theme_color_override("font_color", meta["accent"])
	_banner_accent.color = meta["accent"]
	_banner_sweep.color = meta["accent"]
	_banner_hold = float(b["hold"])
	last_banner_title = str(b["title"])
	banners_shown += 1
	_banner_layout()
	_banner_panel.visible = true
	_banner_sweep.visible = true
	_banner_state = 1
	_banner_t = 0.0
	print("[Banner] ", b["kind"], " «", b["title"], "» ", b["sub"])

var _banner_combat_t: float = 0.0
## SHOOTFIX WS-A: promo banners wait out a fight instead of
## stacking over the crosshair; queue/timers pause, news kept.
func _banner_combat(delta: float) -> bool:
	var fighting := false
	var director := get_tree().get_first_node_in_group(
		"gameplay_director") if is_inside_tree() else null
	if director != null:
		if director.has_method("is_aiming_weapon") \
				and bool(director.call("is_aiming_weapon")):
			fighting = true
		elif float(director.get("_aim_hold_t")) > 0.0:
			fighting = true
	if fighting:
		_banner_combat_t = 2.5
	else:
		_banner_combat_t = maxf(_banner_combat_t - delta, 0.0)
	return _banner_combat_t > 0.0

func _update_banner(delta: float) -> void:
	if _banner_root == null:
		return
	if _banner_combat(delta):
		_banner_panel.visible = false
		_banner_sweep.visible = false
		return # held, not dropped: resumes after the fight
	if _mission_card_open():
		_banner_panel.visible = false # wait until the card closes
		_banner_sweep.visible = false
		return
	if _banner_state == 0:
		if not _banner_queue.is_empty():
			_banner_next()
		return
	_banner_panel.visible = true # resume after combat/modal hold
	_banner_sweep.visible = true
	_banner_t += delta
	var vp := get_viewport().get_visible_rect().size
	var w := _banner_panel.size.x
	var x := (vp.x - w) * 0.5
	match _banner_state:
		1: # slide down + fade in + slight pop
			var f := clampf(_banner_t / 0.38, 0.0, 1.0)
			var e := 1.0 - pow(1.0 - f, 3.0)
			_banner_panel.position = Vector2(x, lerpf(_banner_y - 150.0, _banner_y, e))
			_banner_panel.modulate.a = e
			var s := lerpf(0.94, 1.0, e)
			_banner_panel.scale = Vector2(s, s)
			if f >= 1.0:
				_banner_state = 2
				_banner_t = 0.0
		2: # hold; gold sweep runs left->right under the panel.
			# A queued banner preempts after a short minimum hold so
			# back-to-back news (start -> complete -> reward) stays fresh.
			var eff_hold := _banner_hold
			if not _banner_queue.is_empty():
				eff_hold = minf(eff_hold, 1.4)
			if _banner_t >= eff_hold:
				_banner_state = 3
				_banner_t = 0.0
		3: # slide up + fade out
			var f := clampf(_banner_t / 0.32, 0.0, 1.0)
			var e := f * f
			_banner_panel.position = Vector2(x, lerpf(_banner_y, _banner_y - 150.0, e))
			_banner_panel.modulate.a = 1.0 - e
			if f >= 1.0:
				_banner_state = 0
				_banner_panel.visible = false
				_banner_sweep.visible = false
				return
	# Sweep line follows the panel, width = hold progress.
	var prog := 1.0
	if _banner_state == 2:
		prog = clampf(_banner_t / maxf(_banner_hold, 0.01), 0.0, 1.0)
	elif _banner_state == 1:
		prog = 0.0
	_banner_sweep.position = Vector2(_banner_panel.position.x + 10.0,
		_banner_panel.position.y + _banner_panel.size.y - 5.0)
	_banner_sweep.size = Vector2(maxf(w - 20.0, 0.0) * prog, 3.0)
	_banner_sweep.modulate.a = _banner_panel.modulate.a

## Poll MissionSystem/MapSystem public state for banner events.
## Their files belong to other workers; nothing here edits them.
func _watch_events(delta: float) -> void:
	_watch_t -= delta
	if _watch_t > 0.0:
		return
	_watch_t = 0.25
	if not _decor_done:
		_decorate_director_pickups()
	var director := get_tree().get_first_node_in_group("gameplay_director") \
		if is_inside_tree() else null
	if director == null:
		return
	var missions = director.get("missions")
	if missions == null or not is_instance_valid(missions):
		return
	var active_id := str(missions.call("active_id")) \
		if missions.has_method("active_id") else ""
	var completed := int(missions.get("completed"))
	var failed := int(missions.get("failed"))
	var cash_now := int(_svc.get("_player_cash")) if _svc else 0
	var found := _prev_found
	var map_system = missions.get("map_system")
	if map_system != null and is_instance_valid(map_system) \
			and map_system.has_method("found_count"):
		found = int(map_system.call("found_count"))
	if not _watch_init:
		_watch_init = true
		_prev_active_id = active_id
		_prev_completed = completed
		_prev_failed = failed
		_prev_found = found
		_prev_cash = cash_now
		_prev_done_ids = _done_ids(missions)
		return
	if active_id != "" and active_id != _prev_active_id:
		var m := _mission_def(missions, active_id)
		show_banner(_t("New Mission: %s", ": %s") % _mfield(missions, m, "name"),
			_mfield(missions, m, "objective"), "mission_start", 3.6)
	if completed > _prev_completed:
		var done := _done_ids(missions)
		var done_name := ""
		for id in done.keys():
			if not _prev_done_ids.has(id):
				done_name = _mfield(missions, _mission_def(missions, str(id)), "name")
		var gained := cash_now - _prev_cash
		var sub := _t("Pay +%d CR", "+%d CR") % gained if gained > 0 else _t("Well done!", "")
		show_banner(_t("Mission Complete%s", "%s") % (": " + done_name if done_name != "" else ""),
			sub, "mission_complete", 3.8)
		_prev_done_ids = done
	if failed > _prev_failed:
		show_banner(_t("Mission Failed", ""), _t("Don't give up — try again at the job giver", ""),
			"mission_fail", 3.2)
	if found > _prev_found:
		for threshold in MILESTONE_BONUS.keys():
			if _prev_found < int(threshold) and found >= int(threshold):
				show_banner(_t("Objectives Milestone: %d!", ": %d !") % int(threshold),
					_t("Milestone bonus +%d CR — keep collecting the gold objectives", "+%d CR") \
						% int(MILESTONE_BONUS[threshold]),
					"milestone", 3.8)
				_snd_stinger(true)
	_prev_active_id = active_id
	_prev_completed = completed
	_prev_failed = failed
	_prev_found = found
	_prev_cash = cash_now

func _done_ids(missions: Node) -> Dictionary:
	var ids = missions.get("_completed_ids")
	return (ids as Dictionary).duplicate() if ids is Dictionary else {}

## P8-1: localized mission field via MissionSystem._mfield (EN table
## + Arabic originals); falls back to the *_ar value if unavailable.
func _mfield(missions: Node, m: Dictionary, key: String) -> String:
	if missions != null and missions.has_method("_mfield") and not m.is_empty():
		return str(missions.call("_mfield", m, key))
	return str(m.get(key + "_ar", ""))

func _mission_def(missions: Node, id: String) -> Dictionary:
	var defs = missions.get("MISSIONS")
	if defs is Array:
		for m in defs:
			if m is Dictionary and str(m.get("id", "")) == id:
				return m
	return {}

# ------------------------------------------------------------ collecting
func _collect(it: Dictionary) -> bool:
	var kind := str(it["kind"])
	var wid := int(it.get("wid", 0))
	match kind:
		"health", "heart":
			var hp := float(_crime.get("player_hp"))
			var mx := float(_crime.get("player_max_hp"))
			if hp >= mx - 0.5:
				return false
			_crime.set("player_hp", minf(hp + 60.0, mx))
			_last_hp = float(_crime.get("player_hp"))
			_feedback(_t("Heart +60 health (%d)", "") % int(_last_hp))
			_snd_stinger(true)
			if bool(it.get("emergency", false)):
				_emergency_cd = 45.0
				_emergency_t = 0.0
		"armor":
			if armor >= 99.5:
				return false
			armor = 100.0
			_feedback(_t("Full armor!", ""))
			_snd_ui()
		"bribe":
			var w := int(_crime.get("wanted_level"))
			if w <= 0:
				return false
			_crime.set("wanted_level", w - 1)
			if _crime.has_signal("wanted_changed"):
				_crime.emit_signal("wanted_changed", w - 1, "Bribe")
			_stat_inc("bribes")
			_feedback(_t("Bribe! Wanted level down (%d)", "! (%d)") % (w - 1))
			_snd_ui()
		"weapon":
			var weapons: Array = _crime.get("weapons")
			if wid < 0 or wid >= weapons.size():
				return false
			var wp: Dictionary = weapons[wid]
			var was_locked := not bool(wp.get("unlocked", false))
			if not was_locked and int(wp.get("mag_size", 0)) <= 0:
				return false # bat already owned: leave it for later
			wp["unlocked"] = true
			var gained := 0
			if int(wp.get("mag_size", 0)) > 0:
				gained = int(wp["mag_size"]) * 2
				wp["reserve"] = int(wp.get("reserve", 0)) + gained
				if int(wp.get("mag", 0)) <= 0:
					wp["mag"] = int(wp["mag_size"])
			# Equip directly (director syncs the rig next frame);
			# select_weapon() would add a duplicate plain toast.
			_crime.set("current_weapon", wid)
			_crime.set("_reloading", false)
			_stat_inc("weapons")
			if was_locked:
				show_banner(_t("NEW WEAPON: %s!", ": %s!") % weapon_name(wid),
					(_t("Equipped — ammo +%d", "+%d") % gained) if gained > 0 \
							else _t("Equipped in your hands", ""), "weapon", 3.4)
				_snd_stinger(true)
			else:
				_feedback(_t("%s +%d ammo", "%s +%d") % [weapon_name(wid), gained])
				_snd_ui()
		"ammo":
			var weapons2: Array = _crime.get("weapons")
			var any := false
			for wp2 in weapons2:
				if bool(wp2.get("unlocked", false)) \
						and int(wp2.get("mag_size", 0)) > 0 \
						and int(wp2.get("reserve", 0)) < 400:
					wp2["reserve"] = int(wp2.get("reserve", 0)) \
						+ int(wp2["mag_size"])
					any = true
			if not any:
				return false
			_stat_inc("ammo")
			_feedback(_t("Ammo for all weapons +", ""))
			_snd_ui()
		"cash":
			var amount := 80 + int(absf((it["pos"] as Vector3).x
				+ (it["pos"] as Vector3).z)) % 71
			_add_cash(amount)
			_stat_inc("cash_pickups")
			show_banner(_t("Cash bag +%d CR", "+%d CR") % amount, "", "reward", 2.6)
			_snd_ui()
		_:
			return false
	_stat_inc("pickups")
	it["active"] = false
	it["respawn"] = float(it["respawn_s"])
	(it["node"] as Node3D).visible = false
	print("[Pickups] collected ", kind, " wid=", wid, " armor=", armor,
		" wanted=", _crime.get("wanted_level"))
	return true

## Test/harness + future UI hook: force-collect nearest active item.
func collect_nearest(kind: String = "") -> bool:
	var fp := _focus_pos()
	var best: Dictionary = {}
	var best_d := 1e9
	for it in _items:
		if not bool(it["active"]):
			continue
		if kind != "" and str(it["kind"]) != kind:
			continue
		var d := fp.distance_to(it["pos"])
		if d < best_d:
			best_d = d
			best = it
	return _collect(best) if not best.is_empty() else false

func _process(delta: float) -> void:
	if _crime == null:
		return
	_time += delta
	_update_banner(delta)
	_watch_events(delta)
	# Armor absorption (see header).
	var hp := float(_crime.get("player_hp"))
	if _last_hp >= 0.0 and hp < _last_hp - 0.01 and armor > 0.0 \
			and not bool(_crime.get("is_jailed")):
		var drop := _last_hp - hp
		var absorbed := minf(armor, drop * 0.7)
		armor -= absorbed
		hp += absorbed
		_crime.set("player_hp", hp)
	_last_hp = hp

	var fp := _focus_pos()
	# PROFESSIONAL2 WS-A: bribe star/label near-camera yield. The
	# avenue bribe sits ~3 m off the hero's line, so the trailing
	# camera passes within ~1 m of it and the 0.51 m star + label
	# filled/clipped the right frame edge (integration f_2.0/f_6.5).
	# Scale/fade by CAMERA distance: full size from 5 m, shrinking
	# to a small marker by 1.6 m — readable at range, never loud
	# up close, collect radius unchanged.
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	# PROF3 WS-C: curve strengthened (see _bribe_near) + real material
	# fade + label hidden inside 4 m. PROF4 WS-C: _bribe_yield adds
	# aim-discounted distance + screen-edge/FIRE/behind-camera yield
	# (distance alone still clipped in aim/close camera).
	var aiming_now := _aiming_now()
	var bribe_target := 1.0 if int(_crime.get("wanted_level")) > 0 else 0.0
	_bribe_k = move_toward(_bribe_k, bribe_target, delta * 2.5)
	for it in _items:
		var node := it["node"] as Node3D
		if not bool(it["active"]):
			if bool(it.get("emergency", false)):
				continue # emergency heart only via _update_emergency_heart
			it["respawn"] = float(it["respawn"]) - delta
			if float(it["respawn"]) <= 0.0:
				it["active"] = true
				it["pop"] = 0.0
			continue
		var pos: Vector3 = it["pos"]
		var d := Vector2(fp.x - pos.x, fp.z - pos.z).length()
		node.visible = d < 160.0 and (str(it["kind"]) != "bribe" \
			or _bribe_k > 0.02) # PROF8 WS-C wanted gate
		if d < 160.0:
			var spinner := it["spinner"] as Node3D
			spinner.rotate_y(delta * 1.7)
			spinner.position.y = (0.72 if str(it["kind"]) == "bribe" else 0.95) \
				+ sin(_time * 2.2 + float(it["phase"])) * (0.05 if str(it["kind"]) == "bribe" else 0.12) # PROF9 WS-C lower, calmer bob
			var pulse := 1.0 + sin(_time * 3.4 + float(it["phase"])) * 0.07
			it["pop"] = minf(float(it["pop"]) + delta * 2.6, 1.0)
			var pop_e := 1.0 - pow(1.0 - float(it["pop"]), 3.0)
			var ring_k := 0.44 if str(it["kind"]) == "bribe" else 1.0 # PROF9 WS-C
			var spin_k := 1.0
			var ring_near_k := 1.0
			if str(it["kind"]) == "bribe":
				var bk := _bribe_yield(pos, cam, aiming_now)
				spin_k = bk.x * _bribe_k # PROF8 WS-C relevance fade
				ring_near_k = bk.y * _bribe_k
				var lbl := it.get("label") as Label3D
				if lbl != null:
					lbl.visible = bk.z * _bribe_k > 0.02 # hidden close/aim/edge/irrelevant
					var mc := lbl.modulate
					mc.a = bk.z * _bribe_k
					lbl.modulate = mc
					lbl.pixel_size = 0.0021 * (0.6 + 0.4 * bk.z) # PROF9 WS-C
				var fade_a := bk.w * _bribe_k # PROF8 WS-C
				for fm in it.get("fade_mats", []):
					var m := fm[0] as StandardMaterial3D
					var ac := m.albedo_color
					ac.a = float(fm[1]) * fade_a
					m.albedo_color = ac
			(it["ring"] as MeshInstance3D).scale = \
				Vector3(pulse, 1.0, pulse) * ring_k \
				* ring_near_k * maxf(pop_e, 0.01)
			spinner.scale = Vector3.ONE * _spin_scale(str(it["kind"])) \
				* spin_k * maxf(pop_e, 0.01)
		if d < 2.4 and absf(fp.y - pos.y) < 2.6:
			_collect(it)
	# Decorated director pickups: spin/bob/pulse in sync.
	for dc in _decor:
		var dnode := dc["node"] as Node3D
		if not is_instance_valid(dnode):
			continue
		if str(dc.get("kind", "")) == "bribe" and _bribe_k <= 0.02:
			# PROF8 WS-C: decorated bribe follows the same
			# wanted gate (hide only; owner re-shows by range).
			dnode.visible = false
			continue
		if not dnode.visible:
			continue
		if fp.distance_to(dnode.global_position) > 160.0:
			continue
		var dsp := dc["spinner"] as Node3D
		dsp.rotate_y(delta * 1.7)
		dsp.position.y = 0.95 + sin(_time * 2.2 + float(dc["phase"])) * 0.12
		var dpulse := 1.0 + sin(_time * 3.4 + float(dc["phase"])) * 0.07
		var dring_k := 0.44 if str(dc.get("kind", "")) == "bribe" else 1.0 # PROF9 WS-C
		var dspin_k := 1.0
		var dring_near_k := 1.0
		if str(dc.get("kind", "")) == "bribe":
			var dbk := _bribe_yield(dnode.global_position, cam, aiming_now)
			dspin_k = dbk.x * _bribe_k
			dring_near_k = dbk.y * _bribe_k
		(dc["ring"] as MeshInstance3D).scale = \
			Vector3(dpulse, 1.0, dpulse) * dring_k * dring_near_k
		if str(dc.get("kind", "")) == "bribe":
			dsp.scale = Vector3.ONE * _spin_scale("bribe") * dspin_k

	if _slowmo_t > 0.0:
		_slowmo_t -= delta / maxf(Engine.time_scale, 0.01)
		if _slowmo_t <= 0.0:
			Engine.time_scale = 1.0
	_stunt_cd = maxf(_stunt_cd - delta, 0.0)
	_update_emergency_heart(delta, hp)
	_update_stunt(delta, fp)
	_update_taxi(delta, fp)
func _vehicle() -> Node3D:
	if _hero_state == null:
		return null
	var st := int(_hero_state.get("state"))
	if st == 2 and is_instance_valid(_hero_state.get("active_car")):
		return _hero_state.get("active_car")
	if st == 1:
		return _bike
	if st == 5 and is_instance_valid(_hero_state.get("scooter")):
		return _hero_state.get("scooter")
	return null

func _update_stunt(delta: float, fp: Vector3) -> void:
	var veh := _vehicle()
	if veh == null:
		_air_t = 0.0
		return
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(
		veh.global_position + Vector3(0, 0.5, 0),
		veh.global_position + Vector3(0, -30.0, 0), 1)
	if veh is CollisionObject3D:
		q.exclude = [(veh as CollisionObject3D).get_rid()]
	var hit := space.intersect_ray(q)
	var clearance := 99.0
	if not hit.is_empty():
		clearance = veh.global_position.y - float((hit["position"] as Vector3).y)
	var speed := 0.0
	if veh.has_method("get_speed_kmh"):
		speed = float(veh.call("get_speed_kmh"))
	if clearance > 1.6 and speed > 25.0:
		_air_t += delta
		_air_peak_speed = maxf(_air_peak_speed, speed)
	elif clearance <= 1.6:
		if _air_t >= 0.9 and _stunt_cd <= 0.0:
			var reward := 50 + int(_air_t * 60.0)
			_add_cash(reward)
			stats["stunts"] = int(stats["stunts"]) + 1
			_stunt_cd = 5.0
			Engine.time_scale = 0.35
			_slowmo_t = 0.7
			show_banner(_t("Stunt Jump! +%d CR", "! +%d CR") % reward,
				_t("Air time %.1f seconds", "%.1f") % _air_t, "reward", 3.0)
			_snd_stinger(true)
			print("[Pickups] stunt air=", snappedf(_air_t, 0.01),
				" peak_kmh=", int(_air_peak_speed), " reward=", reward)
		_air_t = 0.0
		_air_peak_speed = 0.0

# ------------------------------------------------- P12 WS3 emergency heart
## When the player is near death a heart appears a few metres away
## (red beam + label), so recovery is always findable. Walk over it.
func _update_emergency_heart(delta: float, hp: float) -> void:
	if _emergency.is_empty() or _crime == null:
		return
	_emergency_cd = maxf(0.0, _emergency_cd - delta)
	var mx := maxf(float(_crime.get("player_max_hp")), 1.0)
	if bool(_emergency["active"]):
		_emergency_t -= delta
		if _emergency_t <= 0.0 or hp > mx * 0.62:
			_emergency["active"] = false
			(_emergency["node"] as Node3D).visible = false
			_emergency_cd = maxf(_emergency_cd, 20.0)
		return
	if hp <= 0.0 or hp > mx * 0.35 or _emergency_cd > 0.0:
		return
	if bool(_crime.get("is_jailed")):
		return
	var fp := _focus_pos()
	var fwd := Vector3.FORWARD
	var mr = _hero.get("model_root") if _hero else null
	if mr != null and is_instance_valid(mr):
		fwd = -(mr as Node3D).global_transform.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized() if fwd.length_squared() > 0.01 else Vector3.FORWARD
	var side := Vector3(-fwd.z, 0, fwd.x)
	var pos := fp + fwd * 7.0 + side * 2.0
	pos.y = fp.y
	_emergency["pos"] = pos
	(_emergency["node"] as Node3D).position = pos
	_emergency["active"] = true
	_emergency["pop"] = 0.0
	_emergency_t = 30.0
	_feedback(_t("LOW HEALTH! A heart appeared nearby - grab it!", ""))
	show_banner(_t("HEART NEARBY", ""),
		_t("Follow the red ring to restore your health", ""), "info", 3.0)
	print("[Pickups] emergency heart at ", pos, " hp=", hp)

func emergency_heart_state() -> Dictionary:
	if _emergency.is_empty():
		return {"active": false}
	return {"active": bool(_emergency["active"]), "pos": _emergency["pos"]}

func heart_positions() -> Array:
	var out: Array = []
	for it in _items:
		if str(it["kind"]) == "heart" and not bool(it.get("emergency", false)):
			out.append(it["pos"])
	return out

# ---------------------------------------------------------------- taxi
func toggle_taxi() -> void:
	if _taxi_state != 0:
		_taxi_state = 0
		_clear_beacon()
		if _taxi_lbl:
			_taxi_lbl.visible = false
		_feedback(_t("Taxi shift ended", ""))
		return
	_taxi_state = 1
	_taxi_target = _pick_taxi_point(_focus_pos())
	_taxi_t = 0.0
	_place_beacon(_taxi_target, Color(1.0, 0.85, 0.2))
	_feedback(_t("Taxi: pick up the passenger", ""))
	print("[Pickups] taxi pickup at ", _taxi_target)

func _pick_taxi_point(from: Vector3) -> Vector3:
	var best := TAXI_POINTS[0]
	var best_score := -1.0
	for p in TAXI_POINTS:
		var d := from.distance_to(p)
		if d < 60.0:
			continue
		var score := _rng.randf() * 400.0 - absf(d - 320.0)
		if score > best_score:
			best_score = score
			best = p
	return best

func _place_beacon(pos: Vector3, color: Color) -> void:
	_clear_beacon()
	_taxi_beacon = Node3D.new()
	_taxi_beacon.position = pos
	add_child(_taxi_beacon)
	var cyl := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.6
	cm.bottom_radius = 1.6
	cm.height = 14.0
	cyl.mesh = cm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, 0.35)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.no_depth_test = true
	cyl.material_override = m
	cyl.position.y = 7.0
	cyl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_taxi_beacon.add_child(cyl)
	var lbl := Label3D.new()
	lbl.text = _t("TAXI", "Taxi")
	lbl.position.y = 4.2
	lbl.font_size = 56
	lbl.pixel_size = 0.0045
	lbl.modulate = color
	lbl.outline_size = 10
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.visibility_range_end = 40.0
	_taxi_beacon.add_child(lbl)

func _clear_beacon() -> void:
	if _taxi_beacon:
		_taxi_beacon.queue_free()
		_taxi_beacon = null

func _update_taxi(delta: float, fp: Vector3) -> void:
	if _taxi_state == 0:
		return
	_taxi_t += delta
	var d := fp.distance_to(_taxi_target)
	if _taxi_lbl:
		_taxi_lbl.visible = true
		_taxi_lbl.text = (_t("Pick up the passenger — %d m", "%d") if _taxi_state == 1 else _t("Drop off the passenger — %d m", "%d")) % int(d)
	if d > 4.0:
		return
	if _taxi_state == 1:
		_taxi_from = _taxi_target
		_taxi_target = _pick_taxi_point(_taxi_from)
		_taxi_state = 2
		_taxi_t = 0.0
		_place_beacon(_taxi_target, Color(0.4, 1.0, 0.5))
		_feedback(_t("Passenger aboard! Drive fast", ""))
		print("[Pickups] taxi dropoff at ", _taxi_target)
	else:
		var dist := _taxi_from.distance_to(_taxi_target)
		var fare := 40 + int(dist * 0.35)
		var tip := 30 if _taxi_t < dist / 14.0 else 0
		_add_cash(fare + tip)
		stats["taxi_fares"] = int(stats["taxi_fares"]) + 1
		stats["taxi_earned"] = int(stats["taxi_earned"]) + fare + tip
		show_banner(_t("Taxi Fare +%d CR", "+%d CR") % (fare + tip),
			_t("Speed tip! Next passenger is waiting", "") if tip > 0 else _t("Next passenger is waiting", ""),
			"reward", 3.0)
		_snd_ui()
		print("[Pickups] taxi fare=", fare, " tip=", tip, " dist=", int(dist))
		# Next fare immediately (shift continues until toggled off).
		_taxi_state = 1
		_taxi_target = _pick_taxi_point(fp)
		_taxi_t = 0.0
		_place_beacon(_taxi_target, Color(1.0, 0.85, 0.2))

func taxi_state() -> int:
	return _taxi_state

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_X:
		toggle_taxi()
		get_viewport().set_input_as_handled()
