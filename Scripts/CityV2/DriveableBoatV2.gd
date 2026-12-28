class_name DriveableBoatV2
extends Node3D

## Driveable Marina Motorboat (phase 3 clean program).
## Hull: vinish.dev "Sport Speedboat" (CC BY 4.0, see CREDITS.md),
## LOD0 only, 43,812 rendered tris, rich orange/blue gelcoat kept
## as authored (no desaturation). Scaled to a 7.2 m speedboat.
## Wake + bow spray particles, bobbing,
## engine audio (existing recorded loop at boat pitch), analytic
## land containment for the mainland coast, Harbor Island and Port
## Umbra so the boat can free-roam the whole sea but never drive
## onto land. Route buoys / objective HUD live in SeaLifeModule.

const SeaDataScript := preload("res://Scripts/CityV2/SeaData.gd")
const HULL_PATH := "res://Assets/Vehicles/Boats/vinish_sport_speedboat.glb"
const HULL_SCALE := 0.918 # 7.843 m -> 7.20 m

@export var max_forward_speed: float = 25.0
@export var max_reverse_speed: float = 7.0
@export var accel_rate: float = 9.5
@export var brake_decel: float = 13.0
@export var turn_speed: float = 1.45

var current_speed: float = 0.0
var is_player_controlled: bool = false
var seat_anchor: Marker3D
var chase_cam: Camera3D
var _hull_pivot: Node3D
var _t: float = 0.0
var _wake: GPUParticles3D
var _spray: GPUParticles3D
var _engine: AudioStreamPlayer
var home_berth := Vector3(920.5, -0.42, -250.0)
var _boat_label: Label3D = null
var _prop_anim: AnimationPlayer = null

var touch_throttle: float = 0.0
var touch_steer: float = 0.0
var touch_brake: bool = false
var use_auto_input: bool = false
var auto_throttle: float = 0.0
var auto_steer: float = 0.0

func _ready() -> void:
	position = home_berth
	rotation.y = -PI * 0.5 # bow east, toward the Port Umbra channel
	_build_visual_hull()
	seat_anchor = Marker3D.new()
	seat_anchor.name = "BoatSeatAnchor"
	seat_anchor.position = Vector3(0.39, 1.02, 0.18) # at the model helm (wheel x=-0.42 model -> +0.39 flipped)
	_hull_pivot.add_child(seat_anchor)
	chase_cam = Camera3D.new()
	chase_cam.name = "BoatChaseCamera"
	chase_cam.far = 1600.0
	chase_cam.fov = 62.0
	chase_cam.position = Vector3(0.0, 3.6, 8.6)
	chase_cam.rotation_degrees = Vector3(-15.0, 0.0, 0.0)
	add_child(chase_cam)
	_build_wake()
	_engine = AudioStreamPlayer.new()
	_engine.name = "BoatEngine"
	if ResourceLoader.exists("res://Assets/Audio/Program3/car_engine_idle.ogg"):
		_engine.stream = load("res://Assets/Audio/Program3/car_engine_idle.ogg")
	_engine.volume_db = -60.0
	add_child(_engine)
	set_physics_process(false)

func _build_visual_hull() -> void:
	_hull_pivot = Node3D.new()
	_hull_pivot.name = "HullPivot"
	add_child(_hull_pivot)
	var hull_ps: PackedScene = load(HULL_PATH)
	if hull_ps != null:
		var hull := hull_ps.instantiate() as Node3D
		hull.name = "VinishSportSpeedboat"
		hull.scale = Vector3.ONE * HULL_SCALE
		# Model bow faces +Z (Bow_Hatch z=+2.45, outboard z=-3.42);
		# Godot forward is -Z.
		hull.rotation_degrees.y = 180.0
		hull.position = Vector3(0.0, -0.35, -0.27) # draft + centre AABB
		_hull_pivot.add_child(hull)
		for n in hull.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			# Phase 3 rich gloss: glTF import drops authored clearcoat;
			# restore it on paint/gelcoat/glass, albedo untouched.
			if mi.mesh != null:
				for si in mi.mesh.get_surface_count():
					var src := mi.mesh.surface_get_material(si)
					if src is StandardMaterial3D:
						var mn := src.resource_name.to_lower()
						if "paint" in mn or "gelcoat" in mn or "glass" in mn:
							var dup := (src as StandardMaterial3D).duplicate() \
								as StandardMaterial3D
							dup.metallic = 0.0
							dup.roughness = minf(dup.roughness, 0.30)
							dup.metallic_specular = 0.65
							dup.clearcoat_enabled = true
							dup.clearcoat = 1.0
							dup.clearcoat_roughness = 0.05
							mi.set_surface_override_material(si, dup)
		# Ready-made propeller clip shipped in the GLB ("Spin").
		for n in hull.find_children("*", "AnimationPlayer", true, false):
			_prop_anim = n as AnimationPlayer
			if _prop_anim.has_animation("Spin"):
				_prop_anim.get_animation("Spin").loop_mode = \
					Animation.LOOP_LINEAR
	else:
		# Fallback procedural hull (asset missing): never a void.
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(2.6, 0.9, 6.4)
		mi.mesh = bm
		mi.position.y = 0.35
		_hull_pivot.add_child(mi)
	# Navigation lights + stern flag pole (read at distance in fog).
	var light_mat := StandardMaterial3D.new()
	light_mat.albedo_color = Color(1.0, 0.25, 0.20)
	light_mat.emission_enabled = true
	light_mat.emission = Color(1.0, 0.20, 0.15)
	light_mat.emission_energy_multiplier = 2.2
	light_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for sx in [-0.95, 0.95]:
		var lamp := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.09
		sm.height = 0.18
		sm.radial_segments = 8
		sm.rings = 4
		lamp.mesh = sm
		var m := light_mat.duplicate() as StandardMaterial3D
		if sx > 0.0:
			m.albedo_color = Color(0.25, 1.0, 0.45)
			m.emission = Color(0.20, 1.0, 0.40)
		lamp.material_override = m
		lamp.position = Vector3(sx, 1.22, -1.90)
		lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_hull_pivot.add_child(lamp)
	# Phase 3: in-house detail kit deleted — the vinish hull carries
	# its own windshield/console/seats/rails/outboard.
	var label := Label3D.new()
	label.name = "BoatLabel"
	_boat_label = label
	label.text = Localization.t("⛵ Boat — Port Umbra Ferry",
		"⛵ Boat")
	label.font_size = 64
	label.pixel_size = 0.006
	label.modulate = Color(0.75, 0.95, 1.0)
	label.outline_size = 12
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = Vector3(0, 3.1, 0)
	label.visibility_range_end = 190.0
	add_child(label)


func _build_wake() -> void:
	_wake = GPUParticles3D.new()
	_wake.name = "BoatWake"
	_wake.amount = 170
	_wake.lifetime = 1.7
	_wake.local_coords = false
	_wake.emitting = false
	_wake.position = Vector3(0, 0.12, 3.4)
	_wake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.85, 0.05, 0.5)
	pm.direction = Vector3(0, 0.25, 1)
	pm.spread = 26.0
	pm.initial_velocity_min = 1.2
	pm.initial_velocity_max = 3.2
	pm.gravity = Vector3(0, -1.6, 0)
	pm.scale_min = 0.55
	pm.scale_max = 1.05
	pm.color = Color(0.94, 0.98, 1.0, 0.72)
	_wake.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.55, 0.55)
	quad.orientation = QuadMesh.FACE_Y
	var qmat := StandardMaterial3D.new()
	qmat.albedo_color = Color(0.94, 0.98, 1.0, 0.34)
	qmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	quad.material = qmat
	_wake.draw_pass_1 = quad
	add_child(_wake)
	_spray = GPUParticles3D.new()
	_spray.name = "BowSpray"
	_spray.amount = 46
	_spray.lifetime = 0.55
	_spray.local_coords = false
	_spray.emitting = false
	_spray.position = Vector3(0, 0.30, -3.1)
	_spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var spm := ParticleProcessMaterial.new()
	spm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	spm.emission_box_extents = Vector3(1.15, 0.08, 0.35)
	spm.direction = Vector3(0, 0.85, -0.35)
	spm.spread = 42.0
	spm.initial_velocity_min = 1.6
	spm.initial_velocity_max = 3.6
	spm.gravity = Vector3(0, -7.5, 0)
	spm.scale_min = 0.16
	spm.scale_max = 0.42
	spm.color = Color(0.95, 0.98, 1.0, 0.75)
	_spray.process_material = spm
	var squad := QuadMesh.new()
	squad.size = Vector2(0.34, 0.34)
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(0.95, 0.98, 1.0, 0.70)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	squad.material = smat
	_spray.draw_pass_1 = squad
	add_child(_spray)

func enter_player_control() -> void:
	is_player_controlled = true
	if _boat_label:
		_boat_label.visible = false
	current_speed = 0.0
	set_physics_process(true)
	if _engine and _engine.stream and not _engine.playing:
		_engine.play()

func exit_player_control() -> void:
	is_player_controlled = false
	if _boat_label:
		_boat_label.visible = true
	current_speed = 0.0
	touch_throttle = 0.0
	touch_steer = 0.0
	touch_brake = false
	if _wake:
		_wake.emitting = false
	if _spray:
		_spray.emitting = false
	if _engine:
		_engine.stop()
	set_physics_process(false)

## Dock bell recall: the boat is never lost / soft-locked.
func recall_to(berth: Vector3, yaw: float) -> void:
	global_position = berth
	rotation = Vector3(0, yaw, 0)
	current_speed = 0.0

func get_safe_exit_pos() -> Vector3:
	var p := global_position
	# Port Umbra pier.
	if p.distance_to(SeaDataScript.UMBRA_BERTH) < 55.0:
		return SeaDataScript.UMBRA_DOCK + Vector3(0, 0.35, 0)
	# Grand Marina quay.
	if p.x < 965.0 and p.z > -760.0 and p.z < 340.0:
		return Vector3(909.5, 0.55, clampf(p.z, -650.0, 300.0))
	# Harbor Island shore: step onto the beach ring.
	var r := SeaDataScript.ellipse_r(p, SeaDataScript.HARBOR_ISLAND_CENTRE,
		SeaDataScript.HARBOR_ISLAND_RADII)
	if r < 1.45 and p.z < -1750.0:
		var dir := Vector2(p.x - SeaDataScript.HARBOR_ISLAND_CENTRE.x,
			p.z - SeaDataScript.HARBOR_ISLAND_CENTRE.y).normalized()
		return Vector3(SeaDataScript.HARBOR_ISLAND_CENTRE.x + dir.x * 272.0,
			2.1, SeaDataScript.HARBOR_ISLAND_CENTRE.y + dir.y * 208.0)
	# Open water: step off the side and swim (SeaLife catches it).
	var side := global_transform.basis.x
	return p + Vector3(side.x, 0, side.z) * 3.2 + Vector3(0, 0.4, 0)

func get_speed_kmh() -> float:
	return absf(current_speed) * 3.6

## Analytic land containment. Returns corrected position; sets
## _hit_land when a push-out happened (speed cut by caller).
var _hit_land := false
func _contain(pos: Vector3) -> Vector3:
	_hit_land = false
	# Mainland city landmass (east quay + north coast corner).
	if pos.x < 919.0 and pos.z > -1005.0 and pos.z < 1150.0 and pos.x > -1180.0:
		var pen_east := 919.0 - pos.x
		var pen_north := pos.z + 1005.0
		if pen_east < pen_north:
			pos.x = 919.0
		else:
			pos.z = -1005.0
		_hit_land = true
	# Island landmasses (ellipse push-out).
	for spec in [[SeaDataScript.HARBOR_ISLAND_CENTRE,
			SeaDataScript.HARBOR_ISLAND_RADII, 1.07],
			[SeaDataScript.UMBRA_CENTRE, SeaDataScript.UMBRA_RADII, 1.045]]:
		var centre: Vector2 = spec[0]
		var radii: Vector2 = spec[1]
		var r_min: float = spec[2]
		var dx := (pos.x - centre.x) / radii.x
		var dz := (pos.z - centre.y) / radii.y
		var r := sqrt(dx * dx + dz * dz)
		if r < r_min and r > 0.001:
			var k := r_min / r
			pos.x = centre.x + dx * k * radii.x
			pos.z = centre.y + dz * k * radii.y
			_hit_land = true
	# World edge.
	var clamped := Vector3(clampf(pos.x, -1420.0, 2400.0), pos.y,
		clampf(pos.z, -2780.0, 1450.0))
	if clamped.x != pos.x or clamped.z != pos.z:
		_hit_land = true
	return clamped

func _physics_process(delta: float) -> void:
	_t += delta
	if not is_player_controlled:
		return
	var throttle := 0.0
	var steer := 0.0
	var braking := false
	if use_auto_input:
		throttle = auto_throttle
		steer = auto_steer
	else:
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): throttle += 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): throttle -= 1.0
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): steer += 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): steer -= 1.0
		braking = Input.is_key_pressed(KEY_SPACE) or touch_brake
		if absf(touch_throttle) > 0.01: throttle = clampf(throttle + touch_throttle, -1.0, 1.0)
		if absf(touch_steer) > 0.01: steer = clampf(steer + touch_steer, -1.0, 1.0)
	if braking:
		current_speed = move_toward(current_speed, 0.0, brake_decel * delta)
	elif throttle > 0.0:
		current_speed = move_toward(current_speed, max_forward_speed, accel_rate * delta)
	elif throttle < 0.0:
		current_speed = move_toward(current_speed, -max_reverse_speed, accel_rate * 0.7 * delta)
	else:
		current_speed = move_toward(current_speed, 0.0, 3.2 * delta)
	var spd_abs := absf(current_speed)
	if spd_abs > 0.25:
		var dir_sign := 1.0 if current_speed >= 0.0 else -1.0
		rotation.y += steer * dir_sign * turn_speed \
			* clampf(spd_abs / 5.0, 0.22, 1.0) * delta
	var fwd := -global_transform.basis.z
	var next_pos := global_position \
		+ Vector3(fwd.x, 0.0, fwd.z) * current_speed * delta
	next_pos = _contain(next_pos)
	if _hit_land:
		current_speed *= 0.30
	next_pos.y = SeaDataScript.WATER_Y + sin(_t * 2.0) * 0.055 \
		+ clampf(spd_abs / max_forward_speed, 0.0, 1.0) * 0.10
	global_position = next_pos
	if _hull_pivot:
		_hull_pivot.rotation_degrees.z = lerpf(_hull_pivot.rotation_degrees.z,
			steer * 7.0 * clampf(spd_abs / 13.0, 0.0, 1.0)
			+ sin(_t * 1.6) * 1.1, 5.0 * delta)
		_hull_pivot.rotation_degrees.x = lerpf(_hull_pivot.rotation_degrees.x,
			clampf(current_speed * 0.14, -2.0, 4.2) + cos(_t * 1.3) * 0.7,
			4.5 * delta)
	if _prop_anim and _prop_anim.has_animation("Spin"):
		if spd_abs > 0.5:
			if not _prop_anim.is_playing():
				_prop_anim.play("Spin")
			_prop_anim.speed_scale = clampf(spd_abs / 6.0, 0.4, 3.5)
		elif _prop_anim.is_playing():
			_prop_anim.stop()
	if _wake:
		_wake.emitting = spd_abs > 2.6
		_wake.amount_ratio = clampf(spd_abs / 16.0, 0.15, 1.0)
	if _spray:
		_spray.emitting = spd_abs > 9.0
		_spray.amount_ratio = clampf((spd_abs - 9.0) / 14.0, 0.1, 1.0)
	if chase_cam:
		chase_cam.fov = lerpf(chase_cam.fov,
			62.0 + clampf(spd_abs / max_forward_speed, 0.0, 1.0) * 7.0,
			clampf(4.0 * delta, 0.0, 1.0))
	if _engine and _engine.playing:
		var frac := clampf(spd_abs / max_forward_speed, 0.0, 1.0)
		_engine.pitch_scale = 0.52 + frac * 0.62 + absf(throttle) * 0.08
		_engine.volume_db = lerpf(_engine.volume_db, -17.0 + frac * 8.0,
			clampf(5.0 * delta, 0.0, 1.0))
