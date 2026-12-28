extends Node3D
## Program 10 WS2 — hard-crash explosion / fire / fire-truck response
## + the anti-wedge ("unstuck") safeguard.
##
## Ashraf: hard crash into another car/motorcycle -> explosion and
## fires, police AND fire truck arrive, police chase; caught = game
## over (busted screen + restart), escape = wanted clears and the
## game continues.
##
## Ownership: created by PoliceSystem.setup() (no scene/root edit
## needed). Wanted/chase/bust/escape stay with the existing
## PoliceSystem + CrimePoliceWeaponSystem + GameFlowUI busted screen;
## this system only detects the crash, runs the fire, dispatches the
## fire truck and raises the wanted level through the director.
##
## Integration hooks for HUD/missions (documented, not wired here):
##   signal crash_detected(pos, severity, other_name)
##   signal fire_started(pos) / fire_extinguished(pos)
##   signal fire_truck_arrived(pos)
##   signal player_unstuck(pos)
##   func active_fire_pos() -> Vector3 (Vector3.INF when none)
##   func fire_intensity() -> float 0..1
##   func force_crash_at(pos, other) — harness/debug entry
##
## Android-light: one pooled fire at a time. Phase 6 WS-B: pooled
## GPUParticles soft sprites (burst 90 + sparks 60 + dust 44, flame
## 56, smoke 32, water 140 at High; amount_ratio scales per tier),
## shared procedural textures/materials, one brief omni flash, no
## textures loaded (fire truck GLB already in project, Kenney CC0).

signal crash_detected(pos: Vector3, severity: float, other_name: String)
signal fire_started(pos: Vector3)
signal fire_extinguished(pos: Vector3)
signal fire_truck_arrived(pos: Vector3)
signal player_unstuck(pos: Vector3)

const FactoryScript := preload("res://Scripts/Gameplay/PoliceUnitFactory.gd")

const HARD_CRASH_SPEED := 9.0 # m/s (~32 km/h) into another vehicle
const CRASH_COOLDOWN_S := 10.0
const FIRE_BURN_S := 26.0 # unattended burn before it dies down alone
const SPRAY_EXTINGUISH_S := 6.0 # seconds of water to put it out
const TRUCK_SPEED := 16.5
const TRUCK_STOP_DIST := 10.5

var crashes: int = 0
var fires_extinguished: int = 0
var unstuck_count: int = 0
var truck_dispatches: int = 0

var _d: Node3D = null
var _factory = null
var _rng := RandomNumberGenerator.new()
var _time := 0.0

# --- crash detection state
var _prev_veh: Node3D = null
var _prev_speed := 0.0
var _crash_cd := 0.0

# --- fire state (single pooled fire)
var _fire_root: Node3D = null
var _flame: GPUParticles3D = null
var _smoke: GPUParticles3D = null
var _burst_fire: GPUParticles3D = null
var _burst_sparks: GPUParticles3D = null
var _burst_dust: GPUParticles3D = null
var _ring: MeshInstance3D = null
var _ring_mat: StandardMaterial3D = null
var _fireball: MeshInstance3D = null
var _fireball_mat: StandardMaterial3D = null
# Phase 6 WS-B tier scaling (amount_ratio only, no reallocations).
var _vfx_tier: int = 2
var _vfx_ratio: float = 1.0
var _vfx_emitters: Array = []
var _vfx_hooked: bool = false
var _flash: OmniLight3D = null
var _scorch: MeshInstance3D = null
var _fire_pos := Vector3.INF
var _fire_intensity := 0.0
var _fire_age := 0.0
var _fireball_t := 99.0
var _wreck: Node3D = null

# --- fire truck state
var _truck: Dictionary = {}
var _truck_state := "" # "" | "respond" | "spray" | "depart"
var _truck_speed := 0.0
var _truck_target := Vector3.ZERO
var _spray: GPUParticles3D = null
var _spray_t := 0.0
var _depart_t := 0.0
var _truck_arrived_fired := false

# --- unstuck state
var _wedge_t := 0.0
var _wedge_anchor := Vector3.INF
var _unstuck_cd := 0.0

func setup(director: Node3D) -> void:
	_d = director
	_factory = FactoryScript.new()
	_rng.seed = 101010
	_build_fire_pool()
	_vfx_hook_tier()
	_d.call("_log", "crash system ready (explosion/fire/fire-truck + unstuck)")

func active_fire_pos() -> Vector3:
	return _fire_pos

func fire_intensity() -> float:
	return _fire_intensity

func truck_state() -> String:
	return _truck_state

## P10 integration public fire API (EconomySystem fire job): light a
## controlled fire through the pooled fire (no wanted, no truck --
## the caller is the firefighter). Returns false if one is burning.
func ignite_at(pos: Vector3, severity: float = 0.7) -> bool:
	if _fire_pos != Vector3.INF:
		return false
	_start_fire(pos, severity)
	return true

## Player spraying the fire: reduce intensity by dt/3.5 and put it
## out at zero. Returns true once extinguished by this call.
func extinguish_by_player(dt: float) -> bool:
	if _fire_pos == Vector3.INF:
		return false
	_fire_intensity = maxf(_fire_intensity - dt / 3.5, 0.0)
	if _fire_intensity <= 0.05:
		_extinguish(false, true)
		return true
	return false

# ================================================================ pool
# ============================================================ Phase 6 WS-B VFX
## Explosion/fire upgraded from hard CPUParticles spheres to pooled
## GPUParticles soft sprites: colour ramps (white-hot core -> orange
## -> dark red -> transparent), scale curves, damping, rotation.
## Built once at High counts; tier + fire intensity only move
## amount_ratio (no per-frame/per-event buffer resizing). One fire
## at a time as before: burst + sparks + dust ring + flame + smoke
## + spray = at most 6 particle draws, plus fireball/ring/scorch.

static var _soft_tex: ImageTexture = null
static var _splat_tex: ImageTexture = null

static func _gen_texture(splat: bool) -> ImageTexture:
	var s := 96
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261217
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
			if splat:
				var edge := 0.66 + 0.18 * sin(ang * 3.0 + 0.9) \
					+ 0.12 * sin(ang * 8.0) + 0.07 * sin(ang * 15.0 + 2.0)
				a = clampf((edge - d) * 4.0, 0.0, 1.0)
				for b in blobs:
					var bv := b as Vector3
					var bd := Vector2(u + 0.5 - bv.x, v + 0.5 - bv.y).length()
					a = maxf(a, clampf(1.0 - bd / (bv.z * 0.4), 0.0, 1.0) * 0.85)
			else:
				a = clampf(1.0 - d, 0.0, 1.0)
				a = a * a * (3.0 - 2.0 * a)
				var n := 0.0
				for b in blobs:
					var bv := b as Vector3
					n = maxf(n, clampf(1.0 - Vector2(u + 0.5 - bv.x,
						v + 0.5 - bv.y).length() / bv.z, 0.0, 1.0))
				a *= 0.45 + 0.55 * n
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(a, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)

static func _soft_texture() -> ImageTexture:
	if _soft_tex == null: _soft_tex = _gen_texture(false)
	return _soft_tex

static func _splat_texture() -> ImageTexture:
	if _splat_tex == null: _splat_tex = _gen_texture(true)
	return _splat_tex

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

func _fx_process(ramp: Array, curve: Array, vel_min: float, vel_max: float,
		gravity: Vector3, spread: float, damping: float,
		spin: float = 0.0, emit_radius: float = 0.4) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = spread
	pm.initial_velocity_min = vel_min
	pm.initial_velocity_max = vel_max
	pm.gravity = gravity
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
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = emit_radius
	return pm

func _fx_quad(size: float, additive: bool) -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var qm := StandardMaterial3D.new()
	qm.albedo_texture = _soft_texture()
	qm.vertex_color_use_as_albedo = true # particle ramp colour
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	qm.cull_mode = BaseMaterial3D.CULL_DISABLED
	qm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	if additive:
		qm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	quad.material = qm
	return quad

func _fx_emitter(amount: int, lifetime: float, pm: ParticleProcessMaterial,
		quad: QuadMesh, one_shot: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = lifetime
	p.one_shot = one_shot
	p.explosiveness = 0.92 if one_shot else 0.0
	p.emitting = false
	p.local_coords = false
	p.process_material = pm
	p.draw_pass_1 = quad
	p.visibility_aabb = AABB(Vector3(-16, -8, -16), Vector3(32, 24, 32))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.amount_ratio = _vfx_ratio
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

func vfx_debug() -> Dictionary:
	var max_particles := 0
	for p in _vfx_emitters:
		if is_instance_valid(p) and p is GPUParticles3D:
			max_particles += int(round(float((p as GPUParticles3D).amount) \
				* (p as GPUParticles3D).amount_ratio))
	return {"tier": _vfx_tier, "ratio": _vfx_ratio,
		"emitters": _vfx_emitters.size(),
		"max_live_particles": max_particles,
		"fire_intensity": _fire_intensity}

func _build_fire_pool() -> void:
	_fire_root = Node3D.new()
	_fire_root.name = "CrashFirePool"
	_fire_root.visible = false
	add_child(_fire_root)

	# Explosion burst: white-hot core cooling through orange to smoke.
	_burst_fire = _fx_emitter(90, 0.90, _fx_process(
		[[0.0, Color(1.0, 0.92, 0.70, 1.0)],
		 [0.25, Color(1.0, 0.62, 0.16, 0.98)],
		 [0.6, Color(0.92, 0.34, 0.06, 0.80)],
		 [1.0, Color(0.35, 0.12, 0.05, 0.0)]],
		[[0.0, 0.55], [0.45, 1.35], [1.0, 1.9]],
		4.0, 10.5, Vector3(0, 2.6, 0), 62.0, 2.8, 90.0, 0.55),
		_fx_quad(1.15, true), true)
	_fire_root.add_child(_burst_fire)

	# Sparks / embers: small, fast, gravity-pulled, additive.
	var spark_pm := _fx_process(
		[[0.0, Color(1.0, 0.95, 0.78, 1.0)],
		 [0.4, Color(1.0, 0.72, 0.26, 1.0)],
		 [1.0, Color(0.85, 0.30, 0.05, 0.0)]],
		[[0.0, 1.0], [1.0, 0.3]],
		6.0, 14.0, Vector3(0, -12.0, 0), 78.0, 0.4, 0.0, 0.35)
	spark_pm.particle_flag_align_y = true
	var spark_quad := _fx_quad(0.16, true)
	spark_quad.size = Vector2(0.035, 0.20)
	(spark_quad.material as StandardMaterial3D).billboard_mode = \
		BaseMaterial3D.BILLBOARD_PARTICLES
	_burst_sparks = _fx_emitter(60, 1.15, spark_pm, spark_quad, true)
	_fire_root.add_child(_burst_sparks)

	# Ground dust ring kicked out by the blast (daytime-readable).
	_burst_dust = _fx_emitter(44, 1.5, _fx_process(
		[[0.0, Color(0.72, 0.65, 0.54, 0.0)],
		 [0.2, Color(0.70, 0.63, 0.52, 0.55)],
		 [1.0, Color(0.64, 0.58, 0.49, 0.0)]],
		[[0.0, 0.5], [0.6, 1.6], [1.0, 2.4]],
		3.2, 7.5, Vector3(0, -0.6, 0), 84.0, 3.2, 60.0, 0.9),
		_fx_quad(1.0, false), true)
	_burst_dust.position = Vector3(0, -0.35, 0)
	_fire_root.add_child(_burst_dust)

	# Sustained flame: layered ramp, billows up, shrinks as it cools.
	_flame = _fx_emitter(56, 0.80, _fx_process(
		[[0.0, Color(1.0, 0.88, 0.55, 0.98)],
		 [0.3, Color(1.0, 0.58, 0.14, 0.95)],
		 [0.65, Color(0.94, 0.32, 0.05, 0.75)],
		 [1.0, Color(0.45, 0.14, 0.04, 0.0)]],
		[[0.0, 0.6], [0.4, 1.25], [1.0, 0.55]],
		1.7, 3.6, Vector3(0, 3.4, 0), 17.0, 0.8, 120.0, 0.85),
		_fx_quad(0.95, true), false)
	_fire_root.add_child(_flame)

	# Smoke column: dark, slow, grows and thins (reads against sky).
	_smoke = _fx_emitter(32, 3.0, _fx_process(
		[[0.0, Color(0.14, 0.14, 0.16, 0.0)],
		 [0.18, Color(0.15, 0.15, 0.17, 0.42)],
		 [0.7, Color(0.20, 0.20, 0.22, 0.26)],
		 [1.0, Color(0.26, 0.26, 0.28, 0.0)]],
		[[0.0, 0.5], [0.6, 1.5], [1.0, 2.3]],
		1.3, 2.6, Vector3(0.35, 1.6, 0), 13.0, 0.5, 45.0, 0.7),
		_fx_quad(1.25, false), false)
	_smoke.position = Vector3(0, 1.1, 0)
	_fire_root.add_child(_smoke)

	# Fireball core: soft additive billboard (was a hard sphere).
	_fireball_mat = StandardMaterial3D.new()
	_fireball_mat.albedo_texture = _soft_texture()
	_fireball_mat.albedo_color = Color(1.0, 0.52, 0.12, 0.78)
	_fireball_mat.emission_enabled = true
	_fireball_mat.emission = Color(1.0, 0.50, 0.10)
	_fireball_mat.emission_energy_multiplier = 2.2
	_fireball_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fireball_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fireball_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_fireball_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_fireball_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_fireball = MeshInstance3D.new()
	var fb_quad := QuadMesh.new()
	fb_quad.size = Vector2(2.4, 2.4)
	_fireball.mesh = fb_quad
	_fireball.material_override = _fireball_mat
	_fireball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fireball.visible = false
	_fire_root.add_child(_fireball)

	# Shockwave dust ring: flat expanding splat ring on the ground.
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.albedo_texture = _splat_texture()
	_ring_mat.albedo_color = Color(0.78, 0.70, 0.57, 0.5)
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ring_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_ring_mat.render_priority = 1
	_ring = MeshInstance3D.new()
	var ring_quad := QuadMesh.new()
	ring_quad.size = Vector2(3.0, 3.0)
	ring_quad.orientation = PlaneMesh.FACE_Y
	_ring.mesh = ring_quad
	_ring.material_override = _ring_mat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	_ring.position = Vector3(0, -0.42, 0)
	_fire_root.add_child(_ring)

	_flash = OmniLight3D.new()
	_flash.light_color = Color(1.0, 0.55, 0.18)
	_flash.light_energy = 0.0
	_flash.omni_range = 26.0
	_flash.shadow_enabled = false
	_flash.position = Vector3(0, 1.6, 0)
	_fire_root.add_child(_flash)

	_scorch = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(6.0, 6.0)
	quad.orientation = PlaneMesh.FACE_Y
	_scorch.mesh = quad
	var scorch_mat := StandardMaterial3D.new()
	scorch_mat.albedo_texture = _splat_texture()
	scorch_mat.albedo_color = Color(0.06, 0.05, 0.045, 0.78)
	scorch_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	scorch_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	scorch_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	scorch_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	scorch_mat.render_priority = 1
	_scorch.material_override = scorch_mat
	_scorch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_scorch.visible = false
	add_child(_scorch)

# ================================================================ player refs
func _player_vehicle() -> Node3D:
	var hs: Node = _d.get("hero_state")
	if hs == null:
		return null
	match int(hs.get("state")):
		1:
			return hs.get("bike")
		2:
			var car = hs.get("active_car")
			return car if is_instance_valid(car) else null
		5:
			var sc = hs.get("scooter")
			return sc if is_instance_valid(sc) else null
	return null

func _veh_speed(veh: Node3D) -> float:
	if veh != null and "current_speed" in veh:
		return absf(float(veh.get("current_speed")))
	return 0.0

func _is_vehicle_collider(col: Object) -> bool:
	if col == null:
		return false
	if col is CharacterBody3D and "vehicle_category" in col:
		return true # traffic / police-pool vehicle
	if col is StaticBody3D and (col as Node).is_in_group("enterable_static_cars"):
		return true # parked car
	if col is Node and str((col as Node).name).begins_with("StaticCurbBike"):
		return true
	if col is Node and str((col as Node).name).begins_with("StaticCoastalBike"):
		return true
	return false

# ================================================================ main loop
func _physics_process(delta: float) -> void:
	if not _vfx_hooked:
		_vfx_hook_tier()
	if _d == null:
		return
	_time += delta
	_crash_cd = maxf(0.0, _crash_cd - delta)
	_unstuck_cd = maxf(0.0, _unstuck_cd - delta)
	_detect_crash(delta)
	_update_fire(delta)
	_update_truck(delta)
	_update_unstuck(delta)

func _detect_crash(_delta: float) -> void:
	var veh := _player_vehicle()
	if veh == null or not is_instance_valid(veh):
		_prev_veh = null
		_prev_speed = 0.0
		return
	var speed := _veh_speed(veh)
	if veh == _prev_veh and _crash_cd <= 0.0 \
			and _prev_speed >= HARD_CRASH_SPEED:
		# What did we hit this tick? A vehicle collider on the slide,
		# or a sudden speed collapse with a vehicle right in front.
		var other: Node3D = null
		var hit_pos := veh.global_position
		if veh is CharacterBody3D:
			var body := veh as CharacterBody3D
			for i in body.get_slide_collision_count():
				var sc := body.get_slide_collision(i)
				if _is_vehicle_collider(sc.get_collider()) \
						and sc.get_collider() != veh:
					other = sc.get_collider() as Node3D
					hit_pos = sc.get_position()
					break
		if other == null and speed < _prev_speed * 0.55:
			other = _nearest_vehicle(veh.global_position, 5.0, veh)
			if other != null:
				hit_pos = (veh.global_position + other.global_position) * 0.5
		if other != null:
			_on_hard_crash(hit_pos, other, _prev_speed)
	_prev_veh = veh
	_prev_speed = speed

func _nearest_vehicle(pos: Vector3, radius: float, exclude: Node3D) -> Node3D:
	var best: Node3D = null
	var best_d := radius
	var traffic: Node = _d.get("traffic")
	if traffic != null and "_pool" in traffic:
		for v in traffic.get("_pool"):
			if v == exclude or not is_instance_valid(v):
				continue
			if "is_active" in v and not bool(v.get("is_active")):
				continue
			var d: float = (v as Node3D).global_position.distance_to(pos)
			if d < best_d:
				best_d = d
				best = v
	for n in get_tree().get_nodes_in_group("enterable_static_cars"):
		if n == exclude or not is_instance_valid(n):
			continue
		var d2: float = (n as Node3D).global_position.distance_to(pos)
		if d2 < best_d:
			best_d = d2
			best = n
	return best

## Harness/debug: run the full crash sequence at a position.
func force_crash_at(pos: Vector3, other: Node3D = null) -> void:
	_on_hard_crash(pos, other, 14.0)

func _on_hard_crash(pos: Vector3, other: Node3D, impact_speed: float) -> void:
	_crash_cd = CRASH_COOLDOWN_S
	crashes += 1
	var severity := clampf(impact_speed / 22.0, 0.4, 1.6)
	# Wreck the other vehicle: it stops and stays (pool-protected).
	_wreck = other
	if other != null and is_instance_valid(other):
		if "current_speed" in other:
			other.set("current_speed", 0.0)
		if "velocity" in other:
			other.set("velocity", Vector3.ZERO)
		if "is_parked_empty" in other:
			other.set("is_parked_empty", true)
		if "has_npc_driver" in other:
			other.set("has_npc_driver", false)
		other.set_meta("crashed_wreck", true)
	_start_fire(pos, severity)
	_dispatch_truck(pos)
	# Police response: wanted + chase (existing PoliceSystem). Two
	# stars for the explosion crash; repeat crashes escalate via the
	# director's per-key cooldown expiring.
	_d.call("report_crime", 2, "Hard crash - explosion!", "crash_explosion", 18.0)
	_d.call("feedback", "Explosion! Police and fire truck are coming!")
	_d.call("audio_call", ["play_crash"], {2: [pos, 1.0], 1: [pos], 0: []})
	crash_detected.emit(pos, severity,
		str(other.name) if other != null else "")
	_d.call("_log", "hard crash at %s impact=%.1f m/s other=%s" % [
		str(pos), impact_speed, str(other.name) if other != null else "-"])

# ================================================================ fire
func _start_fire(pos: Vector3, severity: float) -> void:
	_fire_pos = Vector3(pos.x, maxf(pos.y, 0.15), pos.z)
	_fire_intensity = clampf(0.75 + severity * 0.35, 0.8, 1.25)
	_fire_age = 0.0
	_fireball_t = 0.0
	_fire_root.global_position = _fire_pos + Vector3(0, 0.55, 0)
	_fire_root.visible = true
	_burst_fire.restart()
	_burst_sparks.restart()
	_burst_dust.restart()
	_flame.emitting = true
	_smoke.emitting = true
	_fireball.visible = true
	_fireball.scale = Vector3.ONE * 1.2
	_ring.visible = true
	_ring.scale = Vector3.ONE * 0.6
	_ring_mat.albedo_color.a = 0.5
	_flash.light_energy = 5.5
	_scorch.global_position = Vector3(pos.x, _fire_pos.y + 0.04, pos.z)
	_scorch.visible = true
	fire_started.emit(_fire_pos)

func _update_fire(delta: float) -> void:
	if _fireball_t < 1.2:
		_fireball_t += delta
		var k := clampf(_fireball_t / 0.85, 0.0, 1.0)
		var s := lerpf(1.2, 3.4, sqrt(k))
		_fireball.scale = Vector3(s, s * 0.92, s)
		_fireball.position.y = k * 1.7
		_fireball_mat.albedo_color.a = 0.78 * (1.0 - k)
		_flash.light_energy = 5.5 * (1.0 - k) + _fire_intensity * 1.1
		var rk := clampf(_fireball_t / 0.65, 0.0, 1.0)
		var rs := lerpf(0.6, 3.6, sqrt(rk))
		_ring.scale = Vector3(rs, 1.0, rs)
		_ring_mat.albedo_color.a = 0.5 * (1.0 - rk)
		if k >= 1.0:
			_fireball.visible = false
			_ring.visible = false
	if _fire_intensity <= 0.0:
		return
	_fire_age += delta
	# Flickering fire light (single omni, no shadow).
	_flash.light_energy = _fire_intensity * (1.15
		+ 0.35 * sin(_time * 23.0) * sin(_time * 7.3))
	# Phase 6: flame/smoke density follows intensity via amount_ratio
	# (tier-scaled), and the whole fire shrinks as it dies down.
	var fs := clampf(_fire_intensity, 0.12, 1.0)
	_flame.amount_ratio = _vfx_ratio * fs
	_smoke.amount_ratio = _vfx_ratio * clampf(_fire_intensity, 0.25, 1.0)
	var shrink := lerpf(0.55, 1.0, fs)
	_flame.scale = Vector3.ONE * shrink
	_smoke.scale = Vector3.ONE * lerpf(0.7, 1.0, fs)
	if _truck_state == "spray":
		_fire_intensity -= delta / SPRAY_EXTINGUISH_S
		if _fire_intensity <= 0.0:
			_extinguish()
	elif _fire_age > FIRE_BURN_S:
		_fire_intensity -= delta / 5.0 # burns itself out eventually
		if _fire_intensity <= 0.0:
			_extinguish(true)

func _extinguish(burned_out: bool = false, by_player: bool = false) -> void:
	_fire_intensity = 0.0
	_flame.emitting = false
	_smoke.emitting = false
	_flash.light_energy = 0.0
	_fire_root.visible = false
	fires_extinguished += 1
	_d.call("feedback", "The fire burned out" if burned_out
		else ("You put out the fire!" if by_player
			else "Fire extinguished by the fire truck!"))
	_d.call("_log", "fire extinguished burned_out=%s" % str(burned_out))
	fire_extinguished.emit(_fire_pos)
	_fire_pos = Vector3.INF
	if _truck_state == "spray":
		_truck_state = "depart"
		_depart_t = 3.5
		if _spray:
			_spray.emitting = false

# ================================================================ fire truck
func _snap_road(pos: Vector3) -> Vector3:
	var snap_x := roundf((pos.x - 50.0) / 100.0) * 100.0 + 50.0
	var snap_z := roundf((pos.z - 50.0) / 100.0) * 100.0 + 50.0
	if absf(pos.x - snap_x) < absf(pos.z - snap_z):
		pos.x = snap_x
	else:
		pos.z = snap_z
	return pos

func _dispatch_truck(fire_pos: Vector3) -> void:
	if _truck_state == "respond" or _truck_state == "spray":
		_truck_target = fire_pos # retarget to the newest fire
		return
	if _truck.is_empty() or not is_instance_valid(_truck.get("node")):
		_truck = _factory.build_fire_truck()
		add_child(_truck["node"])
		_build_spray()
	var node := _truck["node"] as Node3D
	# Arrive from a road ~60 m away, on the opposite side of the
	# player's heading so it does not spawn in his face.
	var back: Vector3 = -(_d.call("hero_forward") as Vector3)
	back = back.rotated(Vector3.UP, _rng.randf_range(-0.7, 0.7))
	var spawn := _snap_road(fire_pos + back * 62.0)
	spawn.y = fire_pos.y
	node.global_position = spawn
	node.look_at(Vector3(fire_pos.x, spawn.y, fire_pos.z), Vector3.UP)
	node.visible = true
	_truck_target = fire_pos
	_truck_state = "respond"
	_truck_speed = 0.0
	_spray_t = 0.0
	_truck_arrived_fired = false
	truck_dispatches += 1
	_d.call("_log", "fire truck dispatched from %s to %s" % [
		str(spawn), str(fire_pos)])

func _build_spray() -> void:
	# Phase 6: soft-sprite water jet + mist tail (one emitter; ramp
	# fades droplets, scale curve grows them into mist as they fall).
	# Emitter +Y is the jet axis; _update_truck aims it with look_at
	# (-Z toward the fire), so rotate the emitter to map +Y onto -Z.
	_spray = _fx_emitter(140, 0.95, _fx_process(
		[[0.0, Color(0.78, 0.90, 1.0, 0.75)],
		 [0.55, Color(0.62, 0.80, 1.0, 0.55)],
		 [1.0, Color(0.85, 0.92, 1.0, 0.0)]],
		[[0.0, 0.55], [0.6, 1.1], [1.0, 1.9]],
		13.0, 16.0, Vector3(0, -10.5, 0), 5.5, 0.25, 0.0, 0.12),
		_fx_quad(0.30, false), false)
	_spray.rotation_degrees.x = -90.0
	add_child(_spray)

func _update_truck(delta: float) -> void:
	if _truck_state == "" or _truck.is_empty():
		return
	var node := _truck["node"] as Node3D
	if not is_instance_valid(node):
		_truck_state = ""
		return
	# Strobes (red/amber double-flash).
	var t := fposmod(_time * 1.9, 1.0)
	var red_on := t < 0.16 or (t > 0.26 and t < 0.42)
	var amb_on := t > 0.52 and t < 0.86
	(_truck["red"] as StandardMaterial3D).emission_energy_multiplier = \
		3.8 if red_on else 0.3
	(_truck["amber"] as StandardMaterial3D).emission_energy_multiplier = \
		3.2 if amb_on else 0.3
	(_truck["red_glow"] as StandardMaterial3D).albedo_color.a = \
		0.26 if red_on else 0.03
	(_truck["amber_glow"] as StandardMaterial3D).albedo_color.a = \
		0.22 if amb_on else 0.03

	match _truck_state:
		"respond":
			var to_t := _truck_target - node.global_position
			to_t.y = 0.0
			var dist := to_t.length()
			if dist <= TRUCK_STOP_DIST:
				_truck_speed = move_toward(_truck_speed, 0.0, 18.0 * delta)
				if _truck_speed < 0.4:
					_truck_state = "spray"
					_spray_t = 0.0
					if not _truck_arrived_fired:
						_truck_arrived_fired = true
						fire_truck_arrived.emit(node.global_position)
						_d.call("feedback", "Fire truck arrived - spraying the fire!")
						_d.call("_log", "fire truck arrived, spraying")
			else:
				var desired := TRUCK_SPEED
				if dist < 26.0:
					desired = clampf((dist - TRUCK_STOP_DIST) * 0.9, 3.5, TRUCK_SPEED)
				_truck_speed = move_toward(_truck_speed, desired, 9.0 * delta)
			_drive_truck(delta, _truck_target)
			if _fire_intensity <= 0.0 and _fire_pos == Vector3.INF:
				_truck_state = "depart"
				_depart_t = 1.0
		"spray":
			_truck_speed = 0.0
			_spray_t += delta
			# Face the fire, cannon up, water arc onto the flames.
			var aim := _fire_pos if _fire_pos != Vector3.INF else _truck_target
			var to_f := aim - node.global_position
			to_f.y = 0.0
			if to_f.length() > 0.5:
				var target_yaw := atan2(-to_f.x, -to_f.z)
				node.rotation.y = lerp_angle(node.rotation.y, target_yaw,
					clampf(delta * 2.2, 0.0, 1.0))
			if _spray:
				var cannon: Vector3 = node.global_transform * Vector3(-0.59, 2.85, -3.42) # phase3 basket monitor
				_spray.global_position = cannon
				var land := aim + Vector3(0, 0.7, 0)
				var dir := (land - cannon)
				dir.y += dir.length() * 0.16 # arc compensation
				_spray.look_at(cannon + dir.normalized(), Vector3.UP)
				# Jet axis is emitter +Y: fold it onto the aim -Z.
				_spray.rotate_object_local(Vector3.RIGHT, -PI * 0.5)
				_spray.emitting = _fire_intensity > 0.0
			if _fire_intensity <= 0.0:
				_truck_state = "depart"
				_depart_t = 3.5
				if _spray:
					_spray.emitting = false
		"depart":
			_depart_t -= delta
			if _depart_t <= 0.0:
				_truck_speed = move_toward(_truck_speed, 13.0, 7.0 * delta)
				var dir := node.global_position - _truck_target
				dir.y = 0.0
				if dir.length() < 0.5:
					dir = -node.global_transform.basis.z
				_drive_truck(delta, node.global_position + dir.normalized() * 60.0)
				if node.global_position.distance_to(_d.call("player_pos")) > 110.0 \
						or _depart_t < -14.0:
					node.visible = false
					_truck_state = ""
					_truck_speed = 0.0
					_d.call("_log", "fire truck departed")

func _drive_truck(delta: float, target: Vector3) -> void:
	var node := _truck["node"] as Node3D
	var to_t := target - node.global_position
	to_t.y = 0.0
	if to_t.length() > 0.6:
		var target_yaw := atan2(-to_t.x, -to_t.z)
		var turn_rate := clampf(1.9 - _truck_speed * 0.05, 0.8, 1.9)
		node.rotation.y += clampf(
			angle_difference(node.rotation.y, target_yaw),
			-turn_rate * delta, turn_rate * delta)
	var fwd := -node.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() > 0.001:
		node.global_position += fwd.normalized() * _truck_speed * delta
	# Keep the truck on the ground plane of the fire (city streets).
	node.global_position.y = lerpf(node.global_position.y,
		_truck_target.y, clampf(delta * 2.0, 0.0, 1.0))
	for spin in _truck["spins"]:
		(spin as Node3D).rotation.x += _truck_speed / 0.322 * delta # phase3 wheel radius 0.52*0.62

# ================================================================ unstuck
## Wedged = player is asking to move (touch GAS / joystick / keys /
## auto input) but the body has not displaced for 1.6 s. Free him to
## the nearest clear ground within ~3.2 m (small lift + nudge, never
## a cross-map teleport), keeping his heading.
func _update_unstuck(delta: float) -> void:
	var hs: Node = _d.get("hero_state")
	var hero: Node3D = _d.get("hero")
	if hs == null or hero == null or not is_instance_valid(hero):
		return
	var state := int(hs.get("state"))
	if state in [3, 4, 6, 7]: # entering/exiting/boat/mounting
		_wedge_t = 0.0
		return
	var crime: Node = _d.get("crime")
	if crime != null and bool(crime.get("is_jailed")):
		_wedge_t = 0.0
		return
	var body: Node3D = hero
	var intent := false
	var veh := _player_vehicle()
	if veh != null and is_instance_valid(veh):
		body = veh
		var throttle := 0.0
		if "touch_throttle" in veh:
			throttle += absf(float(veh.get("touch_throttle")))
		if "use_auto_input" in veh and bool(veh.get("use_auto_input")):
			throttle += absf(float(veh.get("auto_throttle")))
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_S) \
				or Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_DOWN):
			throttle += 1.0
		var braking := ("touch_brake" in veh and bool(veh.get("touch_brake"))) \
			or Input.is_key_pressed(KEY_SPACE)
		intent = throttle > 0.25 and not braking \
			and _veh_speed(veh) < 0.45
	else:
		if "control_enabled" in hero and not bool(hero.get("control_enabled")):
			_wedge_t = 0.0
			return
		var mv := Vector2.ZERO
		if "touch_move_input" in hero:
			mv += hero.get("touch_move_input")
		if "use_auto_input" in hero and bool(hero.get("use_auto_input")):
			mv += hero.get("auto_move_input")
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_A) \
				or Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_D):
			mv += Vector2(0, -1)
		var hv := Vector2.ZERO
		if "velocity" in hero:
			var v: Vector3 = hero.get("velocity")
			hv = Vector2(v.x, v.z)
		intent = mv.length() > 0.35 and hv.length() < 0.45
	if not intent or _unstuck_cd > 0.0:
		_wedge_t = 0.0
		_wedge_anchor = Vector3.INF
		return
	if _wedge_anchor == Vector3.INF:
		_wedge_anchor = body.global_position
		_wedge_t = 0.0
		return
	if body.global_position.distance_to(_wedge_anchor) > 0.35:
		_wedge_anchor = body.global_position
		_wedge_t = 0.0
		return
	_wedge_t += delta
	if _wedge_t >= 1.6:
		_wedge_t = 0.0
		_wedge_anchor = Vector3.INF
		_free_player(body, veh != null)

func _free_player(body: Node3D, in_vehicle: bool) -> void:
	var space := body.get_world_3d().direct_space_state
	var origin := body.global_position
	var radius := 1.05 if in_vehicle else 0.42
	var shape := SphereShape3D.new()
	shape.radius = radius
	var exclude: Array[RID] = []
	if body is CollisionObject3D:
		exclude.append((body as CollisionObject3D).get_rid())
	var hero: Node3D = _d.get("hero")
	if hero is CollisionObject3D:
		exclude.append((hero as CollisionObject3D).get_rid())
	# Candidates: lift in place first, then rings around the body,
	# biased away from the wall he is pushing against (slide normal).
	var away := Vector3.ZERO
	if body is CharacterBody3D:
		var cb := body as CharacterBody3D
		for i in cb.get_slide_collision_count():
			var n := cb.get_slide_collision(i).get_normal()
			n.y = 0.0
			if n.length() > 0.1:
				away += n.normalized()
	if away.length() < 0.1:
		away = body.global_transform.basis.z
		away.y = 0.0
	away = away.normalized() if away.length() > 0.1 else Vector3.BACK
	var candidates: Array[Vector3] = [origin + Vector3(0, 0.55, 0)]
	for dist in [1.3, 2.2, 3.2]:
		for k in range(8):
			var dir := away.rotated(Vector3.UP, float(k) * PI * 0.25)
			candidates.append(origin + dir * dist + Vector3(0, 0.55, 0))
	for cand in candidates:
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = shape
		q.transform = Transform3D(Basis.IDENTITY,
			cand + Vector3(0, radius * 0.8, 0))
		q.collision_mask = 1
		q.exclude = exclude
		if not space.intersect_shape(q, 4).is_empty():
			continue
		# Must have ground close below (no freeing into the sea/void).
		var ray := PhysicsRayQueryParameters3D.create(
			cand + Vector3(0, 1.2, 0), cand + Vector3(0, -2.2, 0), 1)
		ray.exclude = exclude
		var hit := space.intersect_ray(ray)
		if hit.is_empty():
			continue
		var ground_y := float((hit["position"] as Vector3).y)
		if ground_y < origin.y - 1.6:
			continue
		body.global_position = Vector3(cand.x, ground_y + 0.06, cand.z)
		if "velocity" in body:
			body.set("velocity", Vector3.ZERO)
		if "current_speed" in body:
			body.set("current_speed", 0.0)
		body.reset_physics_interpolation()
		_unstuck_cd = 4.0
		unstuck_count += 1
		_d.call("feedback", "You were stuck - freed!")
		_d.call("_log", "unstuck freed %s -> %s" % [str(origin), str(body.global_position)])
		player_unstuck.emit(body.global_position)
		return
	# Nowhere clear nearby: at least lift him out of the geometry.
	body.global_position = origin + Vector3(0, 0.8, 0) + away * 0.8
	if "velocity" in body:
		body.set("velocity", Vector3.ZERO)
	body.reset_physics_interpolation()
	_unstuck_cd = 4.0
	unstuck_count += 1
	player_unstuck.emit(body.global_position)
