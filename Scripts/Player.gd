extends CharacterBody3D

@export var forward_speed: float = 12.5
@export var base_start_speed: float = 12.5
@export var max_speed: float = 25.0 # Proposed Expert max base speed (subject to control/jump/slide tests)
@export var speed_boost_speed: float = 30.0
@export var lane_distance: float = 6.4 # Distance between lanes (-6.4, 0.0, 6.4)
@export var lane_change_speed: float = 18.0 # Responsive frame-rate independent transition speed

var target_lane: int = 0 # -1: Left, 0: Center, 1: Right
var current_lane_offset: float = 0.0 # Current smoothed lateral offset
var current_steer: float = 0.0

# Touch Swipe System
var touch_start_pos: Vector2 = Vector2.ZERO
var is_touch_valid: bool = false
var touch_handled: bool = false
var swipe_threshold: float = 40.0 # Minimum pixels to trigger swipe

# Jump System Configuration
@export var jump_velocity: float = 13.0
@export var jump_gravity: float = 28.0

var is_jumping: bool = false
var was_on_floor: bool = true
var jump_anim_name: String = ""
var land_anim_name: String = ""

# Slide System Configuration
@export var slide_duration: float = 0.7
var is_sliding: bool = false
var slide_time_left: float = 0.0
var slide_anim_name: String = ""
var original_capsule_height: float = 1.8
var original_capsule_pos_y: float = 0.9
var slide_capsule_height: float = 0.8
var slide_capsule_pos_y: float = 0.4
var original_hero_container_pos: Vector3 = Vector3.ZERO
var is_dead: bool = false

var total_distance: float = 0.0
var score: int = 0
var coins: int = 0
var start_z: float = 0.0
var magnet_time_left: float = 0.0
var shield_time_left: float = 0.0
var double_coin_time_left: float = 0.0
var speed_boost_time_left: float = 0.0
var shield_aura: MeshInstance3D
var speed_aura: MeshInstance3D
var balloon_time_left: float = 0.0 # للطيران بالبالون
var flight_particles: CPUParticles3D # جزيئات الطيران للبالونسحرية للطيران
var coin_particles: CPUParticles3D # جزيئات جمع الذهب
var collector: Area3D = null
var shake_intensity: float = 0.0

@onready var camera = $Camera3D
var character_model: Node3D
var hero_container: Node3D
var anim_player: AnimationPlayer
var run_anim_name: String = ""

var current_road_center_x = 0.0
var current_road_slope: float = 0.0
var target_fov: float = 75.0
var current_road_yaw: float = 0.0
var current_road_center_y: float = 0.0

func change_lane(direction: int) -> bool:
	var new_lane = clamp(target_lane + direction, -1, 1)
	if new_lane != target_lane:
		target_lane = new_lane
		return true
	return false

func jump() -> bool:
	if is_sliding:
		_end_slide()
	# Enforce: single jump from ground only, prevent air/double jumping
	if (is_on_floor() or was_on_floor) and not is_jumping and balloon_time_left <= 0.0:
		is_jumping = true
		var slope_vy = 0.0
		if current_road_slope != 0.0:
			var move_dir = Vector3(0, 0, -1).rotated(Vector3.UP, current_road_yaw)
			move_dir.y = current_road_slope
			slope_vy = move_dir.normalized().y * forward_speed
		velocity.y = slope_vy + jump_velocity
		_play_jump_animation()
		
		var global = get_node_or_null("/root/Global")
		if global:
			global.play_sfx("jump")
		return true
	return false

func slide() -> bool:
	# Enforce: single slide from ground only, prevent air sliding, prevent re-triggering while sliding
	if not (is_on_floor() or was_on_floor) or is_sliding or is_jumping or balloon_time_left > 0.0:
		return false
	is_sliding = true
	slide_time_left = slide_duration
	_set_slide_collision(true)
	_play_slide_animation()
	var global = get_node_or_null("/root/Global")
	if global:
		global.play_sfx("slide")
	return true

func _end_slide() -> void:
	if not is_sliding:
		return
	is_sliding = false
	slide_time_left = 0.0
	_set_slide_collision(false)
	_restore_slide_visuals()

func _set_slide_collision(enable_slide: bool) -> void:
	if has_node("CollisionShape3D"):
		var col = $CollisionShape3D
		if col.shape is CapsuleShape3D:
			if enable_slide:
				col.shape.height = slide_capsule_height
				col.position.y = slide_capsule_pos_y
			else:
				col.shape.height = original_capsule_height
				col.position.y = original_capsule_pos_y

func _play_slide_animation() -> void:
	if anim_player and slide_anim_name != "" and anim_player.has_animation(slide_anim_name):
		anim_player.play(slide_anim_name)
	else:
		# Safe visual fallback without mesh distortion:
		# Pause running animation, lean character backwards slightly and lower position
		if anim_player:
			anim_player.pause()
		if character_model:
			character_model.rotation_degrees.x = -35.0
		if hero_container:
			hero_container.position.y = original_hero_container_pos.y - 0.45

func _restore_slide_visuals() -> void:
	if character_model:
		character_model.rotation_degrees.x = 0.0
	if hero_container:
		hero_container.position = original_hero_container_pos
	_resume_run_animation()

func _ready() -> void:
	collision_mask = 1
	collision_layer = 1
	position.y = 2.0
	
	if has_node("CollisionShape3D"):
		var cap = CapsuleShape3D.new()
		cap.radius = 0.4
		cap.height = original_capsule_height
		$CollisionShape3D.shape = cap
		$CollisionShape3D.position.y = original_capsule_pos_y
	_end_slide()
	# إزالة الموتوسيكل القديم
	if has_node("bike"):
		$bike.queue_free()
		
	# Setup visual shield aura
	shield_aura = MeshInstance3D.new()
	var sphere = SphereMesh.new()
	sphere.radius = 1.3 # تكبير الحجم ليكون مميزاً ويلفت الانتباه
	sphere.height = 2.6
	shield_aura.mesh = sphere
	var shader = Shader.new()
	shader.code = """
	shader_type spatial;
	render_mode blend_add, depth_draw_never, cull_disabled, unshaded;
	
	uniform vec4 shield_color : source_color = vec4(0.0, 1.0, 0.8, 1.0); // لون سيان/زمردي احترافي
	uniform float rim_power = 2.5; // توهج أوسع على الأطراف
	uniform float hex_scale = 12.0; // خلايا سداسية أكبر وأوضح
	uniform float line_thickness = 0.05; // خطوط أسمك
	
	float HexDist(vec2 p) {
		p = abs(p);
		float d = dot(p, normalize(vec2(1.0, 1.732)));
		return max(d, p.x);
	}
	
	void fragment() {
		// Scrolling UVs with energy wave effect
		vec2 uv = UV * hex_scale;
		uv.y += TIME * 2.0; // حركة أسرع قليلاً للفت الانتباه
		
		// Hex Grid Math
		vec2 r = vec2(1.0, 1.732);
		vec2 h = r * 0.5;
		vec2 a = mod(uv, r) - h;
		vec2 b = mod(uv - h, r) - h;
		vec2 gv = dot(a, a) < dot(b, b) ? a : b;
		float d = HexDist(gv);
		
		// Sharp glowing lines
		float lines = smoothstep(0.5 - line_thickness, 0.5, d);
		
		// Professional Sci-Fi Energy Waves
		float energy_wave = sin(UV.y * 10.0 - TIME * 5.0) * 0.5 + 0.5;
		
		// Sharp Fresnel Rim
		float fresnel = pow(1.0 - max(dot(normalize(VIEW), NORMAL), 0.0), rim_power);
		
		// Combine for a super professional sci-fi look
		float intensity = (fresnel * 1.2) + (lines * (1.0 + energy_wave));
		
		ALBEDO = shield_color.rgb * intensity * 2.0;
		ALPHA = clamp(intensity, 0.0, 1.0);
	}
	"""
	var mat = ShaderMaterial.new()
	mat.shader = shader
	shield_aura.material_override = mat
	shield_aura.position.y = 1.2 # ضبط المركز الجديد للدرع الأكبر حجمًا
	shield_aura.hide()
	add_child(shield_aura)
	
	speed_aura = shield_aura.duplicate()
	var speed_mat = mat.duplicate()
	speed_mat.set_shader_parameter("shield_color", Color(1.0, 0.2, 0.0, 1.0)) # لون ناري/أحمر للسرعة
	speed_aura.material_override = speed_mat
	add_child(speed_aura)
	
	start_z = position.z
	_setup_collector()
	_setup_particles()
		
	load_selected_hero()

func load_selected_hero():
	_end_slide()
	# تنظيف أي بطل سابق لو وجد
	if hero_container:
		hero_container.queue_free()
		hero_container = null
	elif character_model:
		character_model.queue_free()
		character_model = null
		
	# تحميل العدّاء المختار من متجر الأبطال
	var hero_path = "res://Running2.fbx"
	var global = get_node_or_null("/root/Global")
	if global and global.get("selected_hero_path") != null:
		hero_path = global.selected_hero_path
		
	var runner_scene = load(hero_path)
	if not runner_scene: # Fallback just in case
		runner_scene = load("res://Running2.fbx")
		
	if runner_scene:
		hero_container = Node3D.new()
		add_child(hero_container)
		
		character_model = runner_scene.instantiate()
		hero_container.add_child(character_model)
		
		# حساب الأبعاد رياضياً لجعل طول اللاعب 2 متر دائماً (حجم ضخم وواضح في الشارع)
		var max_y = -100.0
		var min_y = 100.0
		var meshes = character_model.find_children("*", "VisualInstance3D", true)
		for m in meshes:
			var aabb = m.get_aabb()
			if aabb.size.y > 0.01:
				var p1 = aabb.position.y
				var p2 = aabb.position.y + aabb.size.y
				if p2 > max_y: max_y = p2
				if p1 < min_y: min_y = p1
		
		if max_y > min_y and (max_y - min_y) > 0.1:
			var h = max_y - min_y
			var target_h = 1.8 # تم ضبط الحجم ليكون مثالياً ومناسباً جداً (1.8 متر)
			var s = target_h / h
			hero_container.scale = Vector3(s, s, s)
			
			# رفع اللاعب لكي تلامس أقدامه الأرض بدون أن تغوص فيها أثناء حركة الركض 
			hero_container.position = Vector3(0, -(min_y * s) + 0.15, 0)
		else:
			hero_container.scale = Vector3(1.5, 1.5, 1.5)
			hero_container.position = Vector3(0, 0, 0)
			
		original_hero_container_pos = hero_container.position
			
		character_model.rotation_degrees.y = 180
		
		var gl = get_node_or_null("/root/Global")
		if gl and gl.has_method("apply_master_run_animation"):
			gl.apply_master_run_animation(character_model)
		
		_find_animation_player(character_model)
		if anim_player:
			run_anim_name = "custom/run_loop"
			_detect_character_animations()
				
	if camera:
		target_fov = camera.fov
		
	_setup_collector()
	_setup_particles()

func _find_animation_player(node: Node):
	if node is AnimationPlayer:
		anim_player = node
		return
	for child in node.get_children():
		_find_animation_player(child)
		if anim_player:
			return

func _detect_character_animations() -> void:
	jump_anim_name = ""
	land_anim_name = ""
	slide_anim_name = ""
	if not anim_player:
		return
	var anim_list = anim_player.get_animation_list()
	for a in anim_list:
		var a_lower = a.to_lower()
		if "jump" in a_lower or "leap" in a_lower:
			jump_anim_name = a
		elif "land" in a_lower:
			land_anim_name = a
		elif "slide" in a_lower:
			slide_anim_name = a

func _play_jump_animation() -> void:
	if anim_player:
		if jump_anim_name != "" and anim_player.has_animation(jump_anim_name):
			anim_player.play(jump_anim_name)
		else:
			# Safe fallback for characters without dedicated jump animation:
			# Stop running animation while jumping
			anim_player.pause()

func _on_landed() -> void:
	if anim_player:
		if land_anim_name != "" and anim_player.has_animation(land_anim_name):
			anim_player.play(land_anim_name)
			if not anim_player.animation_finished.is_connected(_on_anim_finished_return_to_run):
				anim_player.animation_finished.connect(_on_anim_finished_return_to_run, CONNECT_ONE_SHOT)
		else:
			_resume_run_animation()

func _on_anim_finished_return_to_run(_name: String) -> void:
	_resume_run_animation()

func _resume_run_animation() -> void:
	if anim_player:
		if run_anim_name != "" and anim_player.has_animation(run_anim_name):
			if anim_player.current_animation != run_anim_name or not anim_player.is_playing():
				anim_player.play(run_anim_name)
		elif not anim_player.is_playing():
			anim_player.play()

func _setup_collector():
	if collector != null and is_instance_valid(collector):
		return
	collector = Area3D.new()
	collector.name = "Collector"
	var col_shape = CollisionShape3D.new()
	var box = BoxShape3D.new()
	box.size = Vector3(1.5, 2.0, 1.5)
	col_shape.shape = box
	collector.add_child(col_shape)
	add_child(collector)
	collector.area_entered.connect(_on_collector_area_entered)

func _setup_particles():
	if flight_particles == null or not is_instance_valid(flight_particles):
		flight_particles = CPUParticles3D.new()
		flight_particles.name = "FlightParticles"
		flight_particles.emitting = false
		flight_particles.amount = 40
		flight_particles.lifetime = 0.8
		var p_mat = StandardMaterial3D.new()
		p_mat.albedo_color = Color(1.0, 0.4, 0.0) # نار برتقالية
		p_mat.emission_enabled = true
		p_mat.emission = Color(1.0, 0.2, 0.0)
		p_mat.emission_energy_multiplier = 4.0
		var p_mesh = BoxMesh.new()
		p_mesh.size = Vector3(0.3, 0.3, 0.3)
		flight_particles.mesh = p_mesh
		flight_particles.material_override = p_mat
		flight_particles.direction = Vector3(0, -1, 0)
		flight_particles.spread = 15.0
		flight_particles.initial_velocity_min = 3.0
		flight_particles.initial_velocity_max = 6.0
		flight_particles.position = Vector3(0, -1.0, 0) # أسفل الشخصية
		add_child(flight_particles)

	if coin_particles == null or not is_instance_valid(coin_particles):
		coin_particles = CPUParticles3D.new()
		coin_particles.name = "CoinParticles"
		coin_particles.emitting = false
		coin_particles.one_shot = true
		coin_particles.explosiveness = 0.8
		coin_particles.amount = 15
		coin_particles.lifetime = 0.5
		var cp_mat = StandardMaterial3D.new()
		cp_mat.albedo_color = Color(1.0, 0.8, 0.0) # ذهبي
		cp_mat.emission_enabled = true
		cp_mat.emission = Color(1.0, 0.7, 0.0)
		cp_mat.emission_energy_multiplier = 2.0
		var cp_mesh = BoxMesh.new()
		cp_mesh.size = Vector3(0.15, 0.15, 0.15)
		coin_particles.mesh = cp_mesh
		coin_particles.material_override = cp_mat
		coin_particles.direction = Vector3(0, 1, 0)
		coin_particles.spread = 180.0
		coin_particles.initial_velocity_min = 2.0
		coin_particles.initial_velocity_max = 5.0
		coin_particles.position = Vector3(0, 1.0, 0) # منتصف الشخصية
		add_child(coin_particles)

func _on_collector_area_entered(area: Area3D):
	if not is_instance_valid(area):
		return

	# Atomic collection guard: if already collected, ignore duplicate trigger
	if area.has_method("collect"):
		if not area.collect():
			return
	elif area.get("is_collected") == true:
		return

	var global = get_node_or_null("/root/Global")
	if area.is_in_group("coins"):
		var coin_value = 2 if double_coin_time_left > 0.0 else 1
		coins += coin_value
		if global:
			global.total_coins += coin_value
			global.play_sfx("coin")
		if coin_particles:
			coin_particles.restart() # Trigger burst
	elif area.is_in_group("shields"):
		shield_time_left = 6.0
		if global: global.play_sfx("magnet")
	elif area.is_in_group("magnets"):
		magnet_time_left = 10.0
		if global: global.play_sfx("magnet")
	elif area.is_in_group("balloons"):
		balloon_time_left = 10.0
		shield_time_left = max(shield_time_left, 10.5) # حماية أثناء الصعود والهبوط
		if global: global.play_sfx("balloon")
		
		# الرفع في الهواء وإعطاء سرعة للأعلى لكي يحلق فوق المدينة أو الصحراء
		global_position.y += 1.0
		velocity.y = 25.0
	elif area.is_in_group("double_coins"):
		double_coin_time_left = 15.0
		if global: global.play_sfx("magnet") # reusing magnet sound for now
	elif area.is_in_group("speed"):
		speed_boost_time_left = 8.0
		if global: global.play_sfx("magnet")

func update_road_data(c_x: float, c_slope: float = 0.0, c_yaw: float = 0.0, c_y: float = 0.0) -> void:
	current_road_center_x = c_x
	current_road_slope = c_slope
	current_road_yaw = c_yaw
	current_road_center_y = c_y

func die(obstacle: Node = null):
	if is_dead:
		return
	if shield_time_left > 0.0:
		# Shield protects the player! Hide the obstacle instead of destroying it
		if obstacle:
			obstacle.hide()
			# تعطيل التصادم حتى لا يصطدم به مرة أخرى في نفس اللحظة
			for child in obstacle.get_children():
				if child is CollisionShape3D:
					child.set_deferred("disabled", true)
		shield_time_left = 1.0 # brief invincibility after breaking an obstacle
		shake_intensity = 0.6 # أضف اهتزاز قوي للكاميرا عند الاصطدام
		return
	
	is_dead = true
	forward_speed = 0.0
	velocity = Vector3.ZERO
	_end_slide()
	
	var global = get_node_or_null("/root/Global")
	if global:
		global.play_sfx("crash")
		global.play_sfx("game_over")
		if score > global.high_score:
			global.high_score = score
		global.save_game() # Save game on death!

	# No shield -> Game Over
	var ui = get_node_or_null("../UI")
	if ui and ui.has_method("trigger_game_over"):
		ui.trigger_game_over(score)

func revive():
	is_dead = false
	_end_slide()
	shield_time_left = 3.0 # إعطاء درع حماية مؤقت لمدة 3 ثواني
	
	# استعادة وضعية اللاعب وتصحيح الدوران إذا كان مقلوباً
	if character_model:
		character_model.rotation.x = 0
		character_model.rotation.z = 0
		
	# إعادة السرعة إلى الوضع الطبيعي إذا كانت قد توقفت أو تباطأت
	if forward_speed < 10.0:
		forward_speed = 12.5
		
	# إيقاف أي مؤثرات للموت إن وجدت مستقبلاً

func reset_for_new_game(spawn_pos: Vector3 = Vector3.ZERO) -> void:
	is_dead = false
	forward_speed = 12.5
	target_lane = 0
	current_lane_offset = 0.0
	current_steer = 0.0
	is_jumping = false
	was_on_floor = true
	_end_slide()
	
	total_distance = 0.0
	score = 0
	coins = 0 # Reset session coins only! Global.total_coins is preserved
	
	magnet_time_left = 0.0
	shield_time_left = 0.0
	double_coin_time_left = 0.0
	speed_boost_time_left = 0.0
	balloon_time_left = 0.0
	shake_intensity = 0.0
	
	if shield_aura:
		shield_aura.hide()
	if speed_aura:
		speed_aura.hide()
	if flight_particles:
		flight_particles.emitting = false
		
	if spawn_pos != Vector3.ZERO:
		position = spawn_pos
		start_z = spawn_pos.z
	else:
		position = Vector3(0.0, 2.0, start_z)
		
	velocity = Vector3.ZERO
	
	if character_model:
		character_model.rotation = Vector3(0, deg_to_rad(180), 0)
	if hero_container:
		hero_container.position = original_hero_container_pos
		
	_resume_run_animation()


func get_difficulty_tier(dist: float = -1.0) -> String:
	var d = total_distance if dist < 0.0 else dist
	if d < 250.0:
		return "Beginner"
	elif d < 700.0:
		return "Easy"
	elif d < 1500.0:
		return "Medium"
	elif d < 2800.0:
		return "Hard"
	return "Expert"

func get_difficulty_factor(dist: float = -1.0) -> float:
	var d = max(0.0, total_distance if dist < 0.0 else dist)
	if d < 250.0:
		return lerpf(0.0, 0.20, d / 250.0)
	elif d < 700.0:
		return lerpf(0.20, 0.45, (d - 250.0) / 450.0)
	elif d < 1500.0:
		return lerpf(0.45, 0.70, (d - 700.0) / 800.0)
	elif d < 2800.0:
		return lerpf(0.70, 0.90, (d - 1500.0) / 1300.0)
	elif d < 4500.0:
		return lerpf(0.90, 1.00, (d - 2800.0) / 1700.0)
	return 1.0

func get_target_base_speed(dist: float = -1.0) -> float:
	var d = max(0.0, total_distance if dist < 0.0 else dist)
	if d < 250.0:
		return lerpf(base_start_speed, 14.5, d / 250.0)
	elif d < 700.0:
		return lerpf(14.5, 17.5, (d - 250.0) / 450.0)
	elif d < 1500.0:
		return lerpf(17.5, 20.5, (d - 700.0) / 800.0)
	elif d < 2800.0:
		return lerpf(20.5, 23.0, (d - 1500.0) / 1300.0)
	elif d < 4500.0:
		return lerpf(23.0, max_speed, (d - 2800.0) / 1700.0)
	return max_speed

func get_effective_safety_speed() -> float:
	var target_spd = get_target_base_speed(total_distance)
	if speed_boost_time_left > 0.0:
		target_spd = max(target_spd, speed_boost_speed)
	return max(forward_speed, target_spd)

func _physics_process(delta: float) -> void:
	if is_dead:
		velocity = Vector3.ZERO
		return

	# Handle sliding duration timer
	if is_sliding:
		slide_time_left -= delta
		if slide_time_left <= 0.0:
			_end_slide()

	# Progressive speed scaling based on distance, capped at max_speed (unless Speed Boost is active)
	var target_speed = get_target_base_speed(total_distance)
	
	if speed_boost_time_left > 0.0:
		target_speed = max(target_speed, speed_boost_speed)
	
	forward_speed = lerpf(forward_speed, target_speed, delta * 3.0)
	
	# Smooth frame-rate independent transition to target lane offset
	var target_offset = float(target_lane) * lane_distance
	var diff_offset = target_offset - current_lane_offset
	if abs(diff_offset) < 0.01:
		current_lane_offset = target_offset
	else:
		current_lane_offset = lerpf(current_lane_offset, target_offset, 1.0 - exp(-lane_change_speed * delta))
	
	# Visual lean/tilt amount based on movement toward target lane
	current_steer = clampf((target_offset - current_lane_offset) / (lane_distance * 0.5), -1.0, 1.0)
	
	var actual_driving_yaw = current_road_yaw
	
	var move_dir = Vector3(0, 0, -1).rotated(Vector3.UP, actual_driving_yaw)
	move_dir.y = current_road_slope 
	var forward_velocity = move_dir.normalized() * forward_speed
	
	# Lateral side direction perpendicular to road tangent
	var side_dir = Vector3(1, 0, 0).rotated(Vector3.UP, actual_driving_yaw)
	
	# Calculate target world position on road for current lane offset
	var target_world_x = current_road_center_x + (side_dir.x * current_lane_offset)
	var lateral_diff_x = target_world_x - global_position.x
	
	# Lateral velocity required to reach lane offset smoothly without oscillation
	var lateral_vel_x = lateral_diff_x / delta
	var max_lateral_vel = lane_distance * 5.0
	lateral_vel_x = clampf(lateral_vel_x, -max_lateral_vel, max_lateral_vel)
	
	var is_flying = balloon_time_left > 0.0
	# إظهار أو إخفاء مسار العملات السماوي
	get_tree().call_group("sky_coins", "set_visible", is_flying)
	
	var currently_on_floor = is_on_floor()
	
	var is_falling = velocity.y <= (forward_velocity.y + 0.5)
	var touched_road = currently_on_floor or (global_position.y <= current_road_center_y + 0.3 and is_falling)
	
	if is_flying:
		is_jumping = false
		balloon_time_left -= delta
		# سحب اللاعب برفق للأعلى حتى يصل لارتفاع 15 متر فوق مستوى الشارع الحالي!
		var target_y = current_road_center_y + 15.0
		velocity.y = (target_y - global_position.y) * 5.0
		
		# اللمسة الجمالية: نيران الصاروخ ووضعية طيران ممتعة
		flight_particles.emitting = true
		if character_model:
			# ميلان خفيف للأمام (بدل الميلان المخيف السابق)
			character_model.rotation.x = lerp_angle(character_model.rotation.x, deg_to_rad(-25.0), 5.0 * delta)
			
		# نترك أنيميشن الركض يعمل لتبدو وكأنها ركضة سحرية في الهواء!
		if anim_player and not anim_player.is_playing():
			anim_player.play()
			
	elif is_jumping and not is_falling:
		# صعود القفزة للأعلى
		flight_particles.emitting = false
		velocity.y -= jump_gravity * delta
		if character_model:
			character_model.rotation.x = lerp_angle(character_model.rotation.x, deg_to_rad(-10.0), 10.0 * delta)
	elif not touched_road:
		if is_sliding:
			_end_slide()
		# السقوط والهبوط في الهواء
		flight_particles.emitting = false
		velocity.y -= jump_gravity * delta
		if character_model:
			character_model.rotation.x = lerp_angle(character_model.rotation.x, deg_to_rad(-10.0), 10.0 * delta)
	else:
		flight_particles.emitting = false
		
		# اكتشاف لحظة الهبوط بعد انتهاء القفزة
		if is_jumping or not was_on_floor:
			is_jumping = false
			_on_landed()
			
		if global_position.y < current_road_center_y:
			global_position.y = current_road_center_y
			
		if not is_sliding:
			if character_model:
				# تعديل زاوية الدوران بسلاسة لتستقيم عند الهبوط
				character_model.rotation.x = lerp_angle(character_model.rotation.x, 0.0, 15.0 * delta)
				
			# استئناف الركض بمجرد ملامسة الأرض وإذا كان يتحرك
			if anim_player:
				if abs(forward_speed) > 1.0:
					if not anim_player.is_playing() and (land_anim_name == "" or anim_player.current_animation != land_anim_name):
						_resume_run_animation()
					anim_player.speed_scale = max(0.5, abs(forward_speed) / 20.0) # سرعة الركض تناسب سرعة الحركة
				else:
					anim_player.pause() # التوقف عن الركض في المكان
			
		# تثبيت اللاعب على الأرض طالما أنه لا يقفز مع متابعة ميلان الطريق
		velocity.y = forward_velocity.y - 2.0
		
	was_on_floor = touched_road
		
		
	velocity.x = lateral_vel_x
	velocity.z = forward_velocity.z
	move_and_slide()
	
	# تأثير المغناطيس
	if magnet_time_left > 0.0:
		magnet_time_left -= delta
		var all_coins = get_tree().get_nodes_in_group("coins")
		for coin in all_coins:
			if is_instance_valid(coin) and coin.is_visible_in_tree() and coin.global_position.distance_to(global_position) < 15.0:
				# سحب العملة الظاهرة فقط نحو اللاعب بسلاسة
				coin.global_position = coin.global_position.lerp(global_position + Vector3(0, 1, 0), 15.0 * delta)
				
	if shield_time_left > 0.0:
		shield_time_left -= delta
		if shield_aura:
			shield_aura.show()
	else:
		if shield_aura:
			shield_aura.hide()
			
	if speed_boost_time_left > 0.0:
		speed_boost_time_left -= delta
		if speed_aura:
			speed_aura.show()
	else:
		if speed_aura:
			speed_aura.hide()
			
	if double_coin_time_left > 0.0:
		double_coin_time_left -= delta
				
	total_distance = abs(position.z - start_z)
	score = int(total_distance * 10)
	var ui = get_node_or_null("../UI")
	if ui and ui.has_method("update_hud"):
		ui.update_hud(score, total_distance, coins, magnet_time_left, shield_time_left)
		
	# توجيه الشخصية لتنظر دائماً للأمام مع ميلان خفيف جداً عند الانعطاف
	# (نضيف PI لأن شخصيات Mixamo غالباً تنظر في الاتجاه المعاكس +Z)
	if character_model:
		var target_yaw = actual_driving_yaw + PI + (current_steer * 0.1)
		character_model.rotation.y = lerp(character_model.rotation.y, target_yaw, 10.0 * delta)
		
	# نظام الكاميرا الأصلي المستقر (تم إرجاعه وإصلاح مشكلته)
	if camera:
		var backward_dir = Vector3(sin(current_road_yaw), 0, cos(current_road_yaw)).normalized()
		
		# الكاميرا بزاوية سينمائية استعراضية تبرز اللاعب والشارع والمباني بشكل رائع
		var target_cam_pos = global_position + (backward_dir * 4.8) + Vector3(0, 3.2, 0)
		
		# تثبيت حركة الكاميرا: الكاميرا تتبع اللاعب فوراً في اليمين واليسار (X, Z) 
		# لكنها تصعد وتنزل ببطء شديد (Y) حتى لا تقفز المدينة مع اللاعب!
		camera.global_position.x = target_cam_pos.x
		camera.global_position.z = target_cam_pos.z
		camera.global_position.y = lerp(camera.global_position.y, target_cam_pos.y, 4.0 * delta)
		
		# جعل الكاميرا تنظر للأمام وللأسفل قليلاً لكي يكون التركيز على الطريق والعقبات
		var forward_dir = -backward_dir
		var look_target = Vector3(global_position.x, camera.global_position.y - 1.2, global_position.z) + (forward_dir * 10.0)
		camera.look_at(look_target, Vector3.UP)
		
		# زاوية رؤية معتدلة تجمع بين وضوح العقبات ورؤية المباني
		camera.fov = lerpf(camera.fov, 72.0, 2.0 * delta)
		
		# اهتزاز الكاميرا
		if shake_intensity > 0.0:
			var shake_offset = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * shake_intensity
			camera.global_position += shake_offset
			shake_intensity = move_toward(shake_intensity, 0.0, delta * 2.0)

func _is_pos_over_interactive_ui(pos: Vector2) -> bool:
	var vp = get_viewport()
	if vp:
		var hovered = vp.gui_get_hovered_control()
		if hovered and hovered.is_visible_in_tree():
			if hovered is BaseButton or hovered.mouse_filter == Control.MOUSE_FILTER_STOP:
				return true
				
	# Direct hierarchical check for UI elements and buttons
	var root = get_tree().root
	if root:
		return _check_control_at_pos(root, pos)
	return false

func _check_control_at_pos(node: Node, pos: Vector2) -> bool:
	if node is Control:
		if not node.is_visible_in_tree():
			return false
		if (node is BaseButton or node.mouse_filter == Control.MOUSE_FILTER_STOP) and node.get_global_rect().has_point(pos):
			return true
	for child in node.get_children():
		if _check_control_at_pos(child, pos):
			return true
	return false

func _evaluate_swipe(end_pos: Vector2) -> bool:
	var delta_pos = end_pos - touch_start_pos
	var abs_x = abs(delta_pos.x)
	var abs_y = abs(delta_pos.y)
	
	# Horizontal swipe dominance
	if abs_x >= swipe_threshold and abs_x > abs_y:
		if delta_pos.x < 0.0:
			change_lane(-1)
		else:
			change_lane(1)
		touch_handled = true
		return true
	# Vertical swipe dominance
	elif abs_y >= swipe_threshold and abs_y > abs_x:
		# Swipe Up (negative Y in screen coords) -> Jump!
		if delta_pos.y < 0.0:
			jump()
			touch_handled = true
			return true
		# Swipe Down (positive Y in screen coords) -> Slide!
		elif delta_pos.y > 0.0:
			slide()
			touch_handled = true
			return true
		
	return false

func _unhandled_input(event: InputEvent) -> void:
	if is_dead:
		return

	# 1. Keyboard Controls (PC / Desktop testing)
	if event.is_action_pressed("ui_left") or (event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_A or event.keycode == KEY_LEFT)):
		change_lane(-1)
		return
	elif event.is_action_pressed("ui_right") or (event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_D or event.keycode == KEY_RIGHT)):
		change_lane(1)
		return
	elif event.is_action_pressed("ui_accept") or (event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_SPACE or event.keycode == KEY_UP or event.keycode == KEY_W)):
		jump()
		return
	elif event.is_action_pressed("ui_down") or (event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_S or event.keycode == KEY_DOWN)):
		slide()
		return

	# 2. Touch Swipe Controls (Mobile)
	if event is InputEventScreenTouch:
		if event.pressed:
			if _is_pos_over_interactive_ui(event.position):
				is_touch_valid = false
				return
			touch_start_pos = event.position
			is_touch_valid = true
			touch_handled = false
		else:
			if is_touch_valid and not touch_handled:
				_evaluate_swipe(event.position)
			is_touch_valid = false
			touch_handled = false
	elif event is InputEventScreenDrag:
		if is_touch_valid and not touch_handled:
			_evaluate_swipe(event.position)

	# 3. Mouse Drag Fallback (PC Editor without touch emulation)
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				if _is_pos_over_interactive_ui(event.position):
					is_touch_valid = false
					return
				touch_start_pos = event.position
				is_touch_valid = true
				touch_handled = false
			else:
				if is_touch_valid and not touch_handled:
					_evaluate_swipe(event.position)
				is_touch_valid = false
				touch_handled = false
	elif event is InputEventMouseMotion:
		if is_touch_valid and not touch_handled and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			_evaluate_swipe(event.position)
