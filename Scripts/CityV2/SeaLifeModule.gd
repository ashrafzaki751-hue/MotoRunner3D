extends Node3D

## Program 8 Part B3 — sea life manager.
## Owns: swimming enter/exit (water zones from SeaData, hero-only
## sea-wall exceptions so cars still cannot drive on the sea),
## stamina (no drowning), splash/drips, ladders, buoy lines + swim
## boundary, the boat route objective, Port Umbra gloom feed and
## second-city distance streaming. Created by CoastalTestRoot;
## everything heavy (buoys, second city) builds only near the sea.

const SeaDataScript := preload("res://Scripts/CityV2/SeaData.gd")
const Kit := preload("res://Scripts/CityV2/KitInstancer.gd")

var _hero: Node3D = null
var _hero_state: Node = null
var _boat: Node3D = null
var _director: Node = null
var _crime: Node = null
var _atmosphere: Node = null
var _ocean: Node = null
var _hud: Node = null
var _second_city: Node3D = null
var _umbra_state: Dictionary = {"m1_done": false, "m2_done": false}
var _buoys: Node3D = null
var _flag_buoys: Array = []
var _splash: GPUParticles3D
var _drips: GPUParticles3D
var _splash_players: Array = []
var _stamina := 100.0
var _tick := 0.0
var _toast_t := 0.0
var _swim_taught := false
var _stroke_splash_t := 0.0
var _obj_label: Label = null
var _prompt_label: Label = null
var _stamina_bar: ProgressBar = null
var _beam: Node3D = null
var _time := 0.0
var _gloom := 0.0

const LADDERS := [
	[Vector3(916, -0.4, -250), Vector3(909.5, 0.6, -250)],
	[Vector3(916, -0.4, -420), Vector3(909.5, 0.6, -420)],
	[Vector3(1441, -0.4, -254), Vector3(1452, 1.25, -254)],
	[Vector3(-350, -0.4, -1003), Vector3(-350, 0.35, -991)],
	[Vector3(-520, -0.4, -1003), Vector3(-520, 0.35, -991)],
]

func _t(en: String, ar: String) -> String:
	return Localization.t(en, ar)

func setup(hero: Node3D, hero_state: Node, boat: Node3D,
		director: Node, crime: Node, atmosphere: Node,
		ocean: Node, hud: Node) -> void:
	_hero = hero
	_hero_state = hero_state
	_boat = boat
	_director = director
	_crime = crime
	_atmosphere = atmosphere
	_ocean = ocean
	_hud = hud
	_build_fx()
	_build_hud()
	add_to_group("sea_life")

func _feedback(msg: String) -> void:
	if _director:
		_director.call("feedback", msg)

func _build_hud() -> void:
	if _hud == null:
		return
	_obj_label = Label.new()
	_obj_label.name = "SeaObjective"
	_obj_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_obj_label.offset_left = -460
	_obj_label.offset_right = 460
	_obj_label.offset_top = 152
	_obj_label.offset_bottom = 184
	_obj_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_obj_label.add_theme_font_size_override("font_size", 20)
	_obj_label.add_theme_color_override("font_color",
		Color(0.75, 0.93, 1.0))
	_obj_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_obj_label.add_theme_constant_override("outline_size", 7)
	_obj_label.visible = false
	_hud.add_child(_obj_label)
	_prompt_label = Label.new()
	_prompt_label.name = "SeaPrompt"
	_prompt_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt_label.offset_left = -320
	_prompt_label.offset_right = 320
	_prompt_label.offset_top = -238
	_prompt_label.offset_bottom = -206
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_font_size_override("font_size", 20)
	_prompt_label.add_theme_color_override("font_color",
		Color(1.0, 0.94, 0.60))
	_prompt_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_prompt_label.add_theme_constant_override("outline_size", 7)
	_prompt_label.visible = false
	_hud.add_child(_prompt_label)
	_stamina_bar = ProgressBar.new()
	_stamina_bar.name = "SwimStamina"
	_stamina_bar.min_value = 0
	_stamina_bar.max_value = 100
	_stamina_bar.value = 100
	_stamina_bar.show_percentage = false
	_stamina_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_stamina_bar.offset_left = -130
	_stamina_bar.offset_right = 130
	_stamina_bar.offset_top = -196
	_stamina_bar.offset_bottom = -182
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.03, 0.08, 0.12, 0.75)
	bg.set_corner_radius_all(7)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.25, 0.80, 0.95)
	fill.set_corner_radius_all(7)
	_stamina_bar.add_theme_stylebox_override("background", bg)
	_stamina_bar.add_theme_stylebox_override("fill", fill)
	_stamina_bar.visible = false
	_hud.add_child(_stamina_bar)

func _build_fx() -> void:
	_splash = GPUParticles3D.new()
	_splash.name = "SwimSplash"
	_splash.amount = 70
	_splash.lifetime = 0.75
	_splash.one_shot = true
	_splash.explosiveness = 0.92
	_splash.local_coords = false
	_splash.emitting = false
	_splash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.45
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 38.0
	pm.initial_velocity_min = 2.2
	pm.initial_velocity_max = 4.6
	pm.gravity = Vector3(0, -9.5, 0)
	pm.scale_min = 0.10
	pm.scale_max = 0.30
	pm.color = Color(0.92, 0.97, 1.0, 0.85)
	_splash.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.30, 0.30)
	var qmat := StandardMaterial3D.new()
	qmat.albedo_color = Color(0.92, 0.97, 1.0, 0.80)
	qmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	quad.material = qmat
	_splash.draw_pass_1 = quad
	add_child(_splash)
	# Wet drips for a few seconds after climbing out.
	_drips = GPUParticles3D.new()
	_drips.name = "WetDrips"
	_drips.amount = 36
	_drips.lifetime = 0.55
	_drips.local_coords = false
	_drips.emitting = false
	_drips.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var dpm := ParticleProcessMaterial.new()
	dpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	dpm.emission_box_extents = Vector3(0.30, 0.55, 0.30)
	dpm.direction = Vector3(0, -1, 0)
	dpm.spread = 12.0
	dpm.initial_velocity_min = 0.4
	dpm.initial_velocity_max = 1.1
	dpm.gravity = Vector3(0, -7.0, 0)
	dpm.scale_min = 0.05
	dpm.scale_max = 0.11
	dpm.color = Color(0.80, 0.92, 1.0, 0.75)
	_drips.process_material = dpm
	_drips.draw_pass_1 = quad
	add_child(_drips)
	# Splash sound: short filtered-noise burst, generated once.
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_8_BITS
	wav.mix_rate = 22050
	var data := PackedByteArray()
	var frames := 9900
	data.resize(frames)
	var lp := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for i in range(frames):
		var env := sin(PI * float(i) / float(frames))
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.16)
		data[i] = int(128.0 + lp * env * 105.0)
	wav.data = data
	for i in range(3):
		var player := AudioStreamPlayer.new()
		player.stream = wav
		player.volume_db = -13.0
		add_child(player)
		_splash_players.append(player)

func _play_splash(big: bool) -> void:
	if _hero:
		_splash.global_position = _hero.global_position \
			+ Vector3(0, 0.55, 0)
	_splash.amount_ratio = 1.0 if big else 0.45
	_splash.restart()
	for player in _splash_players:
		if not (player as AudioStreamPlayer).playing:
			(player as AudioStreamPlayer).pitch_scale = \
				randf_range(0.85, 1.12) if big else randf_range(1.1, 1.35)
			(player as AudioStreamPlayer).play()
			break

# ============================================================ buoys
func _build_buoys() -> void:
	_buoys = Node3D.new()
	_buoys.name = "SeaBuoys"
	var transforms: Array = []
	# Boat channel pairs.
	for p in SeaDataScript.route_buoys():
		transforms.append(Kit.xf(p + Vector3(0, -0.15, -17), 0, 1.8))
		transforms.append(Kit.xf(p + Vector3(0, -0.15, 17), 0, 1.8))
	# Swim-area lines: east beach + north coast.
	var z := 360.0
	while z <= 920.0:
		transforms.append(Kit.xf(Vector3(1035, -0.55, z), 0, 1.5))
		z += 80.0
	var x := -880.0
	while x <= 880.0:
		if absf(x + 50.0) > 60.0: # keep the bridge span clear
			transforms.append(Kit.xf(Vector3(x, -0.55, -1045), 0, 1.5))
		x += 110.0
	var mmi := Kit.multimesh("res://Assets/WatercraftKit/buoy.glb",
		transforms, 760.0)
	if mmi:
		_buoys.add_child(mmi)
	# Flag buoys marking the channel ends (these bob).
	for p in [Vector3(960, -0.5, -238), Vector3(960, -0.5, -272),
			Vector3(1418, -0.5, -238), Vector3(1418, -0.5, -272)]:
		var node := Kit.instance(
			"res://Assets/WatercraftKit/buoy-flag.glb", p, 0, 1.9, 760.0)
		if node:
			_buoys.add_child(node)
			_flag_buoys.append(node)
	# Marina ferry sign + recall bell post.
	var sign := Label3D.new()
	sign.text = _t("⛵ Ferry to Port Umbra — board the boat,\nfollow the buoys east",
		"⛵ عبّارة ميناء الظلال — اركب القارب واتبع العوامات شرقاً")
	sign.font_size = 64
	sign.pixel_size = 0.008
	sign.modulate = Color(0.80, 0.95, 1.0)
	sign.outline_size = 14
	sign.outline_modulate = Color(0, 0, 0, 0.9)
	sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sign.no_depth_test = true
	sign.position = Vector3(912, 4.6, -238)
	sign.visibility_range_end = 260.0
	_buoys.add_child(sign)
	var bell_label := Label3D.new()
	bell_label.text = _t("🔔 [G] Call the boat", "🔔 [G] نادِ القارب")
	bell_label.font_size = 56
	bell_label.pixel_size = 0.006
	bell_label.modulate = Color(1.0, 0.92, 0.65)
	bell_label.outline_size = 12
	bell_label.outline_modulate = Color(0, 0, 0, 0.9)
	bell_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	bell_label.position = Vector3(909.5, 3.4, -243)
	bell_label.visibility_range_end = 160.0
	_buoys.add_child(bell_label)
	add_child(_buoys)
	# Objective beam over the target dock.
	_beam = Node3D.new()
	_beam.name = "DockBeam"
	var beam_mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.8
	cyl.bottom_radius = 1.7
	cyl.height = 46.0
	cyl.radial_segments = 12
	beam_mi.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.35, 0.85, 1.0, 0.28)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mi.material_override = mat
	beam_mi.position.y = 23.0
	beam_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam_mi.visibility_range_end = 1200.0
	_beam.add_child(beam_mi)
	_beam.visible = false
	add_child(_beam)

# ============================================================ swim
func _on_foot() -> bool:
	return _hero_state != null and int(_hero_state.get("state")) == 0

func _on_boat() -> bool:
	return _hero_state != null and int(_hero_state.get("state")) == 6

func _focus_pos() -> Vector3:
	if _on_boat() and _boat:
		return _boat.global_position
	return _hero.global_position if _hero else Vector3.ZERO

func _grant_sea_wall_exceptions() -> void:
	# Hero-only: cars keep hitting the sea walls (round-10 fix).
	if _hero == null or not (_hero is PhysicsBody3D):
		return
	var hp := _hero.global_position
	for body in get_tree().get_nodes_in_group("sea_wall"):
		if body is PhysicsBody3D and is_instance_valid(body) \
				and (body as Node3D).global_position.distance_to(hp) < 220.0:
			(_hero as PhysicsBody3D).add_collision_exception_with(body)

func _floor_y_at(pos: Vector3) -> float:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(
		pos + Vector3(0, 3.0, 0), pos + Vector3(0, -4.0, 0), 1)
	if _hero is CollisionObject3D:
		q.exclude = [(_hero as CollisionObject3D).get_rid()]
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return -99.0
	return (hit["position"] as Vector3).y

func _enter_swim(fall_speed: float) -> void:
	_hero.call("set_swim_mode", true)
	_play_splash(fall_speed > 4.0)
	if not _swim_taught:
		_swim_taught = true
		_feedback(_t("🏊 Swimming! WASD swim, Shift sprint stroke, reach shore or a ladder to climb out.",
			"🏊 سباحة! تحرك بـ WASD وShift للسرعة، واصل للشاطئ أو سلم للخروج."))

func _exit_swim(place: Vector3) -> void:
	_hero.call("set_swim_mode", false)
	_hero.global_position = place
	_hero.velocity = Vector3.ZERO
	_play_splash(false)
	_drips.global_position = place + Vector3(0, 1.5, 0)
	_drips.emitting = true
	_drips.restart()
	await get_tree().create_timer(3.0).timeout
	if is_instance_valid(_drips):
		_drips.emitting = false

func _swim_tick(delta: float) -> void:
	if _hero == null:
		return
	var swimming := bool(_hero.get("swim_mode"))
	var hp := _hero.global_position
	if swimming:
		var sprinting := (Input.is_key_pressed(KEY_SHIFT) or bool(_hero.get("auto_sprint"))) \
			and Vector2(_hero.velocity.x, _hero.velocity.z).length() > 3.6
		if sprinting:
			_stamina = maxf(_stamina - 11.0 * delta, 0.0)
		else:
			_stamina = minf(_stamina + 13.0 * delta, 100.0)
		_hero.set("swim_exhausted",
			_stamina <= 0.5 or (bool(_hero.get("swim_exhausted"))
			and _stamina < 25.0))
		_stroke_splash_t -= delta
		if _stroke_splash_t <= 0.0 \
				and Vector2(_hero.velocity.x, _hero.velocity.z).length() > 2.4:
			_stroke_splash_t = 0.85
			_play_splash(false)
		# Boundary current.
		if SeaDataScript.swim_out_of_bounds(hp):
			var target := SeaDataScript.MARINA_QUAY \
				if hp.distance_to(SeaDataScript.MARINA_QUAY) \
				< hp.distance_to(SeaDataScript.UMBRA_DOCK) \
				else SeaDataScript.UMBRA_DOCK
			var push := (target - hp)
			push.y = 0
			_hero.velocity += push.normalized() * 14.0 * delta
			if _toast_t <= 0.0:
				_toast_t = 6.0
				_feedback(_t("🌊 The current pushes you back — stay inside the buoys.",
					"🌊 التيار يدفعك للخلف — ابقَ داخل العوامات."))
		# Shore exits.
		var r_umbra := SeaDataScript.ellipse_r(hp,
			SeaDataScript.UMBRA_CENTRE, SeaDataScript.UMBRA_RADII)
		if r_umbra < 0.985:
			var gy := SeaDataScript.umbra_ground_y(hp)
			if gy > -0.55:
				var inward := (Vector3(SeaDataScript.UMBRA_CENTRE.x, 0,
					SeaDataScript.UMBRA_CENTRE.y) - hp)
				inward.y = 0
				_exit_swim(hp + inward.normalized() * 2.5
					+ Vector3(0, gy - hp.y + 0.15, 0))
				return
		var r_harbor := SeaDataScript.ellipse_r(hp,
			SeaDataScript.HARBOR_ISLAND_CENTRE,
			SeaDataScript.HARBOR_ISLAND_RADII)
		if r_harbor < 0.985 and hp.z < -1750.0:
			var dir := Vector2(hp.x - SeaDataScript.HARBOR_ISLAND_CENTRE.x,
				hp.z - SeaDataScript.HARBOR_ISLAND_CENTRE.y).normalized()
			_exit_swim(Vector3(
				SeaDataScript.HARBOR_ISLAND_CENTRE.x + dir.x * 268.0, 2.05,
				SeaDataScript.HARBOR_ISLAND_CENTRE.y + dir.y * 205.0))
			return
		# Beach / slope exit: floor rises to wading depth ahead.
		var fwd := Vector3.ZERO
		if _hero.get("model_root"):
			var yaw: float = (_hero.get("model_root") as Node3D).rotation.y
			fwd = Vector3(-sin(yaw), 0, -cos(yaw))
		var fy := _floor_y_at(hp + fwd * 1.6)
		if fy > -0.74 and fy < 1.2:
			_exit_swim(Vector3(hp.x + fwd.x * 1.2, fy + 0.12,
				hp.z + fwd.z * 1.2))
			return
		# Ladder prompt.
		var prompt := ""
		for ladder in LADDERS:
			if hp.distance_to(ladder[0]) < 4.2:
				prompt = _t("[E] Climb out", "[E] اصعد للخارج")
				break
		if _prompt_label:
			_prompt_label.text = prompt
			_prompt_label.visible = prompt != ""
	else:
		_stamina = minf(_stamina + 24.0 * delta, 100.0)
		if _prompt_label:
			_prompt_label.visible = false
		if _on_foot() and bool(_hero.get("control_enabled")) \
				and SeaDataScript.is_water(hp) and hp.y < -0.18:
			# Deep enough / falling in: swim. Standing on a pier or
			# wading the shallows (y above -0.18) stays on foot.
			if hp.y < -0.55 or _hero.velocity.y < -1.2 \
					or _floor_y_at(hp) < -1.05:
				_enter_swim(absf(_hero.velocity.y))
	if _stamina_bar:
		_stamina_bar.visible = swimming
		_stamina_bar.value = _stamina

func _unhandled_input(event: InputEvent) -> void:
	if _hero == null or not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	var hp := _hero.global_position
	if key.keycode == KEY_G and hp.distance_to(
			Vector3(909.5, 0.6, -243)) < 8.0:
		if _boat and _boat.has_method("recall_to"):
			_boat.call("recall_to", SeaDataScript.MARINA_BERTH, -PI * 0.5)
			_feedback(_t("🔔 The boat drifts back to the marina berth.",
				"🔔 القارب يعود إلى مرسى المارينا."))
		return
	if key.keycode == KEY_E and bool(_hero.get("swim_mode")):
		# Boarding the boat from the water takes priority nearby.
		if _boat and hp.distance_to(_boat.global_position) <= 6.5:
			return
		for ladder in LADDERS:
			if hp.distance_to(ladder[0]) < 4.2:
				_exit_swim(ladder[1])
				return

# ============================================================ process
func _process(delta: float) -> void:
	_time += delta
	_toast_t = maxf(_toast_t - delta, 0.0)
	if _hero == null:
		return
	var focus := _focus_pos()
	# Gloom blend (local to Port Umbra; restores on return).
	var gloom: float = SeaDataScript.gloom_factor(focus)
	_gloom = gloom
	if _atmosphere and _atmosphere.has_method("set_gloom_factor"):
		_atmosphere.call("set_gloom_factor", gloom)
	if _ocean and _ocean.has_method("set_gloom"):
		_ocean.call("set_gloom", gloom)
	# Second-city streaming.
	var d_umbra := Vector2(focus.x - SeaDataScript.UMBRA_CENTRE.x,
		focus.z - SeaDataScript.UMBRA_CENTRE.y).length()
	if _second_city == null and d_umbra < 870.0:
		_second_city = load(
			"res://Scripts/CityV2/SecondCityModule.gd").new()
		_second_city.name = "PortUmbra"
		add_child(_second_city)
		_second_city.call("setup", _director, _crime, _hero,
			_hero_state, _boat, _umbra_state, _hud)
	elif _second_city != null and d_umbra > 1090.0:
		remove_child(_second_city)
		_second_city.queue_free()
		_second_city = null
	# Buoys near the sea only.
	var near_sea := focus.x > 620.0 or focus.z < -680.0 or d_umbra < 950.0
	if near_sea and _buoys == null:
		_build_buoys()
	elif not near_sea and _buoys != null:
		remove_child(_buoys)
		_buoys.queue_free()
		_buoys = null
		_flag_buoys.clear()
		_beam = null
	for i in range(_flag_buoys.size()):
		var node := _flag_buoys[i] as Node3D
		if is_instance_valid(node):
			node.position.y = -0.5 + sin(_time * 1.9 + float(i) * 1.7) * 0.14
			node.rotation_degrees.z = sin(_time * 1.4 + float(i)) * 5.0
	# Boat route objective.
	if _on_boat() and _boat:
		var to_umbra := _boat.global_position.x < 1250.0
		var target := SeaDataScript.UMBRA_DOCK if to_umbra \
			else SeaDataScript.MARINA_QUAY
		var dist := int(_boat.global_position.distance_to(target))
		if _obj_label:
			_obj_label.text = (_t("⛵ Sail east to Port Umbra — %d m  (follow the buoys)",
				"⛵ أبحر شرقاً إلى ميناء الظلال — %d م") % dist) if to_umbra \
				else (_t("⛵ Sail west to the Grand Marina — %d m",
				"⛵ أبحر غرباً إلى المارينا — %d م") % dist)
			_obj_label.visible = true
		if _beam:
			_beam.visible = true
			_beam.global_position = target
	else:
		if _obj_label:
			_obj_label.visible = false
		if _beam:
			_beam.visible = false
	# Swim checks at ~12 Hz + sea-wall exceptions near the coast.
	_tick -= delta
	if _tick <= 0.0:
		_tick = 0.08
		if focus.x > 760.0 or focus.z < -820.0 or d_umbra < 700.0:
			_grant_sea_wall_exceptions()
		_swim_tick(0.08)

## Harness / census surface.
func second_city_built() -> bool:
	return _second_city != null

func umbra_state() -> Dictionary:
	var out := _umbra_state.duplicate()
	out["built"] = _second_city != null
	out["gloom"] = snappedf(_gloom, 0.01)
	out["mission"] = str(_second_city.get("_mission")) \
		if _second_city != null else "-"
	return out
