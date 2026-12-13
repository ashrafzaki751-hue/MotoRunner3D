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
## Android-light: one pooled fire at a time, CPUParticles with capped
## counts (burst 56+36, flame 34, smoke 18, water 90), shared meshes
## and materials, one brief omni flash, no textures loaded (the fire
## truck GLB is already in the project, Kenney Car Kit CC0).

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
var _flame: CPUParticles3D = null
var _smoke: CPUParticles3D = null
var _burst_fire: CPUParticles3D = null
var _burst_sparks: CPUParticles3D = null
var _fireball: MeshInstance3D = null
var _fireball_mat: StandardMaterial3D = null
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
var _spray: CPUParticles3D = null
var _spray_t := 0.0
var _depart_t := 0.0
var _truck_arrived_fired := false

# --- unstuck state
var _wedge_t := 0.0
var _wedge_anchor := Vector3.INF
var _unstuck_cd := 0.0

var _shared_sphere: SphereMesh = null
var _mats: Dictionary = {}

func setup(director: Node3D) -> void:
	_d = director
	_factory = FactoryScript.new()
	_rng.seed = 101010
	_build_fire_pool()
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
func _mat(name: String, c: Color, emission: float = 0.0,
		alpha: bool = false) -> StandardMaterial3D:
	if _mats.has(name):
		return _mats[name]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = Color(c.r, c.g, c.b)
		m.emission_energy_multiplier = emission
	if alpha:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats[name] = m
	return m

func _particles(amount: int, lifetime: float, mat: Material,
		scale_min: float, scale_max: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = lifetime
	p.local_coords = false
	p.emitting = false
	p.mesh = _shared_sphere # CPUParticles3D draw mesh
	p.material_override = mat
	p.scale_amount_min = scale_min
	p.scale_amount_max = scale_max
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.55
	return p

func _build_fire_pool() -> void:
	_shared_sphere = SphereMesh.new()
	_shared_sphere.radius = 0.5
	_shared_sphere.height = 1.0
	_shared_sphere.radial_segments = 8
	_shared_sphere.rings = 5
	_fire_root = Node3D.new()
	_fire_root.name = "CrashFirePool"
	_fire_root.visible = false
	add_child(_fire_root)

	_burst_fire = _particles(56, 0.85,
		_mat("burst", Color(1.0, 0.45, 0.08), 2.6), 0.45, 1.15)
	_burst_fire.one_shot = true
	_burst_fire.explosiveness = 0.92
	_burst_fire.direction = Vector3(0, 1, 0)
	_burst_fire.spread = 62.0
	_burst_fire.gravity = Vector3(0, 2.5, 0)
	_burst_fire.initial_velocity_min = 4.0
	_burst_fire.initial_velocity_max = 10.5
	_burst_fire.damping_min = 2.0
	_burst_fire.damping_max = 3.5
	_fire_root.add_child(_burst_fire)

	_burst_sparks = _particles(36, 1.1,
		_mat("spark", Color(1.0, 0.80, 0.25), 3.2), 0.08, 0.20)
	_burst_sparks.one_shot = true
	_burst_sparks.explosiveness = 0.95
	_burst_sparks.direction = Vector3(0, 1, 0)
	_burst_sparks.spread = 78.0
	_burst_sparks.gravity = Vector3(0, -12.0, 0)
	_burst_sparks.initial_velocity_min = 6.0
	_burst_sparks.initial_velocity_max = 14.0
	_fire_root.add_child(_burst_sparks)

	_flame = _particles(34, 0.75,
		_mat("flame", Color(1.0, 0.38, 0.05), 2.4), 0.34, 0.78)
	_flame.direction = Vector3(0, 1, 0)
	_flame.spread = 17.0
	_flame.gravity = Vector3(0, 3.2, 0)
	_flame.initial_velocity_min = 1.6
	_flame.initial_velocity_max = 3.4
	_flame.emission_sphere_radius = 0.85
	_fire_root.add_child(_flame)

	_smoke = _particles(18, 2.6,
		_mat("smoke", Color(0.16, 0.16, 0.18, 0.30), 0.0, true), 0.55, 1.25)
	_smoke.direction = Vector3(0, 1, 0)
	_smoke.spread = 13.0
	_smoke.gravity = Vector3(0.35, 1.5, 0)
	_smoke.initial_velocity_min = 1.2
	_smoke.initial_velocity_max = 2.4
	_smoke.emission_sphere_radius = 0.7
	_smoke.position = Vector3(0, 1.1, 0)
	_fire_root.add_child(_smoke)

	_fireball_mat = _mat("fireball", Color(1.0, 0.52, 0.10, 0.85), 3.0, true)
	_fireball = MeshInstance3D.new()
	_fireball.mesh = _shared_sphere
	_fireball.material_override = _fireball_mat
	_fireball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fireball.visible = false
	_fire_root.add_child(_fireball)

	_flash = OmniLight3D.new()
	_flash.light_color = Color(1.0, 0.55, 0.18)
	_flash.light_energy = 0.0
	_flash.omni_range = 26.0
	_flash.shadow_enabled = false
	_flash.position = Vector3(0, 1.6, 0)
	_fire_root.add_child(_flash)

	_scorch = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(5.2, 5.2)
	quad.orientation = PlaneMesh.FACE_Y
	_scorch.mesh = quad
	_scorch.material_override = _mat("scorch",
		Color(0.05, 0.045, 0.04, 0.62), 0.0, true)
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
	_flame.emitting = true
	_smoke.emitting = true
	_fireball.visible = true
	_fireball.scale = Vector3.ONE * 1.2
	_flash.light_energy = 5.5
	_scorch.global_position = Vector3(pos.x, _fire_pos.y + 0.04, pos.z)
	_scorch.visible = true
	fire_started.emit(_fire_pos)

func _update_fire(delta: float) -> void:
	if _fireball_t < 1.2:
		_fireball_t += delta
		var k := clampf(_fireball_t / 0.85, 0.0, 1.0)
		var s := lerpf(1.2, 6.4, sqrt(k))
		_fireball.scale = Vector3(s, s * 0.82, s)
		_fireball.position.y = k * 1.7
		_fireball_mat.albedo_color.a = 0.85 * (1.0 - k)
		_flash.light_energy = 5.5 * (1.0 - k) + _fire_intensity * 1.1
		if k >= 1.0:
			_fireball.visible = false
	if _fire_intensity <= 0.0:
		return
	_fire_age += delta
	# Flickering fire light (single omni, no shadow).
	_flash.light_energy = _fire_intensity * (1.15
		+ 0.35 * sin(_time * 23.0) * sin(_time * 7.3))
	# CPUParticles3D has no amount_ratio (GPU-only): shrink the
	# flame/smoke emitters as intensity falls instead.
	var fs := clampf(_fire_intensity, 0.15, 1.0)
	_flame.scale = Vector3.ONE * fs
	_smoke.scale = Vector3.ONE * clampf(_fire_intensity * 0.9, 0.15, 1.0)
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
	_spray = _particles(90, 0.95,
		_mat("water", Color(0.55, 0.78, 1.0, 0.55), 0.0, true), 0.14, 0.34)
	_spray.direction = Vector3(0, 0, -1)
	_spray.spread = 5.5
	_spray.gravity = Vector3(0, -10.5, 0)
	_spray.initial_velocity_min = 13.0
	_spray.initial_velocity_max = 16.0
	_spray.emission_sphere_radius = 0.12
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
				var cannon: Vector3 = node.global_transform * Vector3(0, 2.85, -1.4)
				_spray.global_position = cannon
				var land := aim + Vector3(0, 0.7, 0)
				var dir := (land - cannon)
				dir.y += dir.length() * 0.16 # arc compensation
				_spray.look_at(cannon + dir.normalized(), Vector3.UP)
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
		(spin as Node3D).rotation.x += _truck_speed / 0.52 * delta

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
