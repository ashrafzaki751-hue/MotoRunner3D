extends Node3D

var chunk_scene = preload("res://CityChunk.tscn")

var active_chunks = []
var chunk_length: float = 1.0 
var chunks_ahead: int = 45 # تحسين الأداء للقضاء التام على التهنيج (الضباب يغطي ما بعد 45)

var current_x_offset: float = 0.0
var current_y_offset: float = 0.0
var current_slope: float = 0.0
var target_slope: float = 0.0
var current_curve: float = 0.0
var target_curve: float = 0.0

var player: Node3D
@onready var world_env = $WorldEnvironment
@onready var sun_light = $DirectionalLight3D

var is_night: bool = false
var day_cycle_speed: float = 0.005 # سرعة تعاقب الليل والنهار

var stars_multi: MultiMeshInstance3D
var moon_mesh: MeshInstance3D
var stars_mat: StandardMaterial3D

# Pattern & Difficulty Director state
var next_pattern_distance: float = 95.0
var last_pattern_id: String = ""
var last_open_lane: int = 0
var last_pattern_dist: float = 0.0
var coin_trail_remaining: int = 0
var coin_trail_lane: int = 0
var _was_speed_boost_active: bool = false

func _ready() -> void:
	player = $player
	
	# تم إيقاف تنعيم الحواف (MSAA) لأنه يسبب عنق زجاجة لكارت الشاشة (GPU Bottleneck) مع هذا العدد الهائل من المجسمات
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED
	# إيقاف الـ TAA لأنه يسبب ضبابية (Blur/Ghosting) في ألعاب الركض السريعة
	get_viewport().use_taa = false
	
	if world_env and world_env.environment:
		var env = world_env.environment
		# تباين ألوان طبيعي
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		env.tonemap_exposure = 1.0
		
		# توهج خفيف جداً وطبيعي حتى لا يعمي اللاعب
		env.glow_enabled = true
		env.glow_bloom = 0.05
		env.glow_intensity = 0.5
		env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
		
		# تفعيل الضباب الكرتوني الناعم لإخفاء نهاية الشارع وإعطاء عمق للمشهد
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_DEPTH
		env.fog_density = 0.005
		env.fog_depth_begin = 25.0
		env.fog_depth_end = 43.0
		
		# تفعيل الظلال الخفيفة المحسنة خفيفة الوزن للغاية (Optimized Mobile Shadows)
		if sun_light:
			sun_light.shadow_enabled = true
			sun_light.shadow_bias = 0.04
			sun_light.shadow_opacity = 0.4
			sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
			sun_light.directional_shadow_max_distance = 40.0
	
	_create_night_sky()
	
	# توليد الشارع المبدئي (تقليل العدد خلف اللاعب لتوفير الذاكرة)
	for i in range(-15, chunks_ahead):
		spawn_chunk(-i * chunk_length)
		
	# ضبط موقع اللاعب ليكون فوق الشارع تماماً لتفادي السقوط
	if player:
		for chunk in active_chunks:
			if abs(chunk.position.z) < 1.0:
				player.position.y = chunk.position.y + 2.0
				player.position.x = chunk.position.x
				break

func _process(_delta: float) -> void:
	if not player:
		return
		
	var player_z = player.position.z
	
	# Detect Speed Boost activation and safely re-evaluate ONLY far-ahead chunks (>= 40m, beyond near-play/fog)
	var boost_now = ("speed_boost_time_left" in player) and player.speed_boost_time_left > 0.0
	if boost_now and not _was_speed_boost_active:
		_reevaluate_far_chunks_for_speed_boost()
	_was_speed_boost_active = boost_now
	
	# نظام Object Pooling (إعادة تدوير الشوارع) للقضاء على التهنيج الجذري
	if active_chunks.size() > 0:
		var furthest_chunk = active_chunks.back()
		# إذا اقترب اللاعب من نهاية الشارع المبني، نسحب قطعة قديمة من خلفه ونضعها أمامه
		while is_instance_valid(furthest_chunk) and furthest_chunk.position.z > player_z - (chunks_ahead * chunk_length):
			var first_chunk = active_chunks.front()
			# التأكد أن القطعة القديمة أصبحت خلف اللاعب بمسافة آمنة قبل سحبها
			if first_chunk and is_instance_valid(first_chunk) and first_chunk.position.z > player_z + (chunk_length * 5.0):
				active_chunks.pop_front()
				recycle_chunk(first_chunk, furthest_chunk.position.z - chunk_length)
				active_chunks.push_back(first_chunk)
				furthest_chunk = first_chunk
			else:
				# إذا لم تكن القطعة القديمة جاهزة للسحب (لا نزال في البداية مثلاً)، نوقف الدورة
				break
			
	# تفعيل النهار لإبراز الألوان الكرتونية
	var cycle = 0.0
	is_night = false
	
	if world_env and sun_light:
		var sky_mat = world_env.environment.sky.sky_material
		if sky_mat is ProceduralSkyMaterial:
			# ألوان النهار (أزرق فاتح)
			var day_top = Color(0.3, 0.5, 0.8)
			var day_horizon = Color(0.6, 0.7, 0.8)
			var day_sun = Color(1.0, 0.95, 0.9)
			
			# ألوان الليل (عميقة وسينمائية)
			var night_top = Color(0.02, 0.02, 0.08) # سماء ليلية عميقة جداً
			var night_horizon = Color(0.05, 0.1, 0.2) # أفق داكن يبرز إضاءة المدينة
			var night_sun = Color(0.8, 0.9, 1.0) # ضوء قمر ناصع
			
			sky_mat.sky_top_color = day_top.lerp(night_top, cycle)
			sky_mat.sky_horizon_color = day_horizon.lerp(night_horizon, cycle)
			sky_mat.ground_bottom_color = Color(0.2, 0.25, 0.35) # تفتيح الأرضيات والظلال بقوة
			sky_mat.ground_horizon_color = sky_mat.sky_horizon_color
			
			world_env.environment.fog_light_color = sky_mat.sky_horizon_color
			
			# إجبار البيئة على إضاءة الظلال بلون طبيعي محايد وليس أزرق فاقع
			world_env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			world_env.environment.ambient_light_color = Color(0.4, 0.45, 0.5) # رمادي مزرق فاتح وطبيعي
			world_env.environment.ambient_light_energy = 1.0
			
			sun_light.light_color = day_sun.lerp(night_sun, cycle)
			# طاقة ضوء القمر قوية جداً لإنارة الشارع بالكامل
			sun_light.light_energy = lerp(1.5, 1.8, cycle)
			
			# دوران الشمس (النهار من الأعلى، الليل من الأسفل للغروب)
			sun_light.rotation_degrees.x = lerp(-60.0, -15.0, cycle)
			
	# التحكم بظهور النجوم والقمر وتتبعهم للاعب
	if stars_multi and moon_mesh:
		stars_multi.global_position = player.global_position
		# القمر دائماً في الأفق أمام اللاعب قليلاً
		moon_mesh.global_position = player.global_position + Vector3(150, 180, -450)
		
		# الشفافية: تظهر النجوم والقمر عندما يحل الظلام فقط
		var night_alpha = clamp((cycle - 0.5) * 2.5, 0.0, 1.0)
		if stars_mat:
			var c = stars_mat.albedo_color
			c.a = night_alpha
			stars_mat.albedo_color = c
		if moon_mesh.material_override:
			var c = moon_mesh.material_override.albedo_color
			c.a = night_alpha
			moon_mesh.material_override.albedo_color = c
			
	# 3. إرسال الإحداثيات للاعب للحد من خروجه عن الأسفلت وضبط زاوية الكاميرا
	if player.has_method("update_road_data"):
		var nearest = get_nearest_chunk_to(player_z)
		if nearest:
			player.update_road_data(nearest.position.x, current_slope, nearest.rotation.y, nearest.position.y)

func get_nearest_chunk_to(target_z: float) -> Node3D:
	if active_chunks.size() == 0:
		return null
		
	# معادلة رياضية O(1) لمعرفة القطعة الأقرب بدلاً من عمل لوب (Loop) على كل القطع
	# هذا يقضي تماماً على التقطيع (Stuttering) واللاج
	var first_z = active_chunks[0].position.z
	var approx_idx = int(round((first_z - target_z) / chunk_length))
	approx_idx = clamp(approx_idx, 0, active_chunks.size() - 1)
	
	var chunk = active_chunks[approx_idx]
	if is_instance_valid(chunk):
		return chunk
	return null

func _create_night_sky():
	# 1. إنشاء النجوم (آلاف النجوم الدقيقة اللامعة بدلاً من المربعات الكبيرة)
	stars_multi = MultiMeshInstance3D.new()
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = 3500 # زيادة عدد النجوم لمظهر احترافي
	
	var sphere = SphereMesh.new()
	sphere.radius = 0.15 # نجوم دقيقة وصغيرة جداً
	sphere.height = 0.3
	sphere.radial_segments = 4
	sphere.rings = 4
	
	stars_mat = StandardMaterial3D.new()
	stars_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	stars_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# لون متوهج جداً بفضل الـ HDR لكي تلمع النجوم مثل اللؤلؤ
	stars_mat.albedo_color = Color(3.0, 3.5, 4.0, 0)
	sphere.material = stars_mat
	mm.mesh = sphere
	
	for i in range(3500):
		var theta = randf() * PI * 2.0
		var phi = randf() * (PI / 2.2) # في النصف العلوي للسماء
		var r = randf_range(300.0, 500.0) # مسافات متفاوتة تعطي عمقاً للسماء
		var pos = Vector3(r * sin(phi) * cos(theta), r * cos(phi), r * sin(phi) * sin(theta))
		var t = Transform3D().translated(pos)
		mm.set_instance_transform(i, t)
		
	stars_multi.multimesh = mm
	add_child(stars_multi)
	
	# 2. إنشاء القمر الكبير
	moon_mesh = MeshInstance3D.new()
	var moon_sphere = SphereMesh.new()
	moon_sphere.radius = 25.0
	moon_sphere.height = 50.0
	moon_mesh.mesh = moon_sphere
	
	var moon_mat = StandardMaterial3D.new()
	moon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	moon_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	moon_mat.albedo_color = Color(1.0, 0.95, 0.8, 0.0)
	moon_mesh.material_override = moon_mat
	
	add_child(moon_mesh)

func spawn_chunk(z_pos: float) -> void:
	if chunk_scene:
		var chunk = chunk_scene.instantiate()
		
		# ديناميكية المنحنيات (Curves)
		# نزيد التردد وقوة الانعطاف لكي تظهر المنعطفات بوضوح
		if randi() % 25 == 0:
			target_curve = randf_range(-0.4, 0.4)
		current_curve = lerp(current_curve, target_curve, 0.03)
		current_x_offset += current_curve
		
		# ديناميكية المنحدرات (Slopes)
		# تقليل قوة الانحدار لمنع الموتوسيكل من الطيران كأنه على منصة قفز عند السرعات العالية
		if randi() % 30 == 0:
			target_slope = randf_range(-0.1, 0.1)
		current_slope = lerp(current_slope, target_slope, 0.02)
		current_y_offset += current_slope
		
		chunk.position = Vector3(current_x_offset, current_y_offset, z_pos)
		add_child(chunk)
		
		# التوجيه الصحيح للقطعة لتكوين طريق سلس ومترابط 100% بدون أي فجوات
		# نحسب موقع النقطة التالية في الشارع
		var next_curve = lerp(current_curve, target_curve, 0.03)
		var next_x = current_x_offset + next_curve
		var next_slope = lerp(current_slope, target_slope, 0.02)
		var next_y = current_y_offset + next_slope
		var next_pos = Vector3(next_x, next_y, z_pos - chunk_length)
		
		# نوجه القطعة الحالية لتنظر بالضبط نحو القطعة التالية
		chunk.look_at(next_pos, Vector3.UP)
		
		# نمد القطعة في محور Z لتغطي المسافة بالكامل بدون فراغات (Stretch)
		var dist = chunk.position.distance_to(next_pos)
		chunk.scale.z = dist / chunk_length
		
		active_chunks.append(chunk)

func recycle_chunk(chunk: Node3D, z_pos: float) -> void:
	if chunk:
		# نفس منطق بناء القطعة تماماً ولكن بدون Instantiate
		if randi() % 25 == 0:
			target_curve = randf_range(-0.4, 0.4)
		current_curve = lerp(current_curve, target_curve, 0.03)
		current_x_offset += current_curve
		
		if randi() % 30 == 0:
			target_slope = randf_range(-0.1, 0.1)
		current_slope = lerp(current_slope, target_slope, 0.02)
		current_y_offset += current_slope
		
		chunk.position = Vector3(current_x_offset, current_y_offset, z_pos)
		
		var next_curve = lerp(current_curve, target_curve, 0.03)
		var next_x = current_x_offset + next_curve
		var next_slope = lerp(current_slope, target_slope, 0.02)
		var next_y = current_y_offset + next_slope
		var next_pos = Vector3(next_x, next_y, z_pos - chunk_length)
		
		chunk.look_at(next_pos, Vector3.UP)
		
		var dist = chunk.position.distance_to(next_pos)
		chunk.scale.z = dist / chunk_length
		
		# Apply coordinated difficulty pattern & coin placement (zero-allocation)
		if chunk.has_method("recycle"):
			chunk.recycle()
		if chunk.has_method("apply_pattern"):
			var route_dist = abs(z_pos)
			var eff_speed = get_effective_safety_speed()
			var pattern = generate_pattern_for_distance(route_dist, eff_speed)
			chunk.apply_pattern(pattern)

func get_effective_safety_speed() -> float:
	if player and player.has_method("get_effective_safety_speed"):
		return player.get_effective_safety_speed()
	return 12.5

func get_difficulty_tier_for_distance(dist: float) -> String:
	if player and player.has_method("get_difficulty_tier"):
		return player.get_difficulty_tier(dist)
	if dist < 250.0:
		return "Beginner"
	elif dist < 700.0:
		return "Easy"
	elif dist < 1500.0:
		return "Medium"
	elif dist < 2800.0:
		return "Hard"
	return "Expert"

func get_difficulty_factor_for_distance(dist: float) -> float:
	if player and player.has_method("get_difficulty_factor"):
		return player.get_difficulty_factor(dist)
	return clampf(dist / 4500.0, 0.0, 1.0)

func compute_min_safe_gap(effective_speed: float, difficulty_factor: float) -> float:
	# Minimum reaction + maneuver window scales from 1.65s (Beginner) down to 1.02s (Expert).
	# Because effective_speed includes Speed Boost (30 m/s), the gap automatically expands
	# during boost activation, active boost, and deceleration back to normal speed.
	var min_reaction_time = lerpf(1.65, 1.02, clampf(difficulty_factor, 0.0, 1.0))
	return max(18.0, effective_speed * min_reaction_time)

static func is_pattern_survivable(lanes_spec: Array, prev_open_lane: int = 0, gap_meters: float = 25.0, effective_speed: float = 12.5) -> bool:
	if lanes_spec.size() != 3:
		return false
	var car_count = 0
	var time_available = gap_meters / max(effective_speed, 1.0)
	var found_reachable_path = false

	for i in range(3):
		var item = lanes_spec[i]
		if item == "car":
			car_count += 1
			continue
		elif item != "empty" and item != "low" and item != "high":
			return false

		var lane_idx = i - 1
		var lane_delta = abs(lane_idx - prev_open_lane)
		# Physical lateral settle times measured from global_position.x via move_and_slide():
		# 0 lanes = 0.0s, 1 lane (6.4m) ~= 0.49s, 2 lanes (12.8m) ~= 0.97s
		var lateral_time = 0.0
		if lane_delta == 1:
			lateral_time = 0.49
		elif lane_delta >= 2:
			lateral_time = 0.97

		# Action duration: empty = 0.0s, low = 0.93s jump, high = 0.70s slide
		var action_time = 0.0
		if item == "low":
			action_time = 0.93
		elif item == "high":
			action_time = 0.70

		# Reaction buffer (0.25s) + lateral movement must fit inside time_available,
		# and any jump/slide action must also finish within time_available.
		var required_steer_time = lateral_time + 0.25
		if required_steer_time <= time_available and action_time <= time_available:
			found_reachable_path = true

	# Never block all 3 lanes with cars or un-traversable obstacles
	if car_count >= 3:
		return false
	return found_reachable_path

func _get_patterns_for_tier(tier: String) -> Array:
	var beginner = [
		{"id": "B1", "lanes": ["low", "empty", "empty"]},
		{"id": "B2", "lanes": ["empty", "low", "empty"]},
		{"id": "B3", "lanes": ["empty", "empty", "low"]},
		{"id": "B4", "lanes": ["car", "empty", "empty"]},
		{"id": "B5", "lanes": ["empty", "empty", "car"]}
	]
	if tier == "Beginner":
		return beginner

	var easy = beginner + [
		{"id": "E1", "lanes": ["high", "empty", "empty"]},
		{"id": "E2", "lanes": ["empty", "high", "empty"]},
		{"id": "E3", "lanes": ["empty", "empty", "high"]},
		{"id": "E4", "lanes": ["low", "empty", "low"]},
		{"id": "E5", "lanes": ["car", "empty", "low"]},
		{"id": "E6", "lanes": ["low", "empty", "car"]}
	]
	if tier == "Easy":
		return easy

	var medium = [
		{"id": "M1", "lanes": ["car", "high", "empty"]},
		{"id": "M2", "lanes": ["empty", "high", "car"]},
		{"id": "M3", "lanes": ["high", "low", "empty"]},
		{"id": "M4", "lanes": ["empty", "low", "high"]},
		{"id": "M5", "lanes": ["low", "car", "empty"]},
		{"id": "M6", "lanes": ["empty", "car", "low"]},
		{"id": "M7", "lanes": ["high", "empty", "high"]},
		{"id": "M8", "lanes": ["car", "empty", "car"]}
	]
	if tier == "Medium":
		return medium + easy.slice(5)

	var hard = [
		{"id": "H1", "lanes": ["car", "low", "high"]},
		{"id": "H2", "lanes": ["high", "car", "low"]},
		{"id": "H3", "lanes": ["low", "high", "car"]},
		{"id": "H4", "lanes": ["car", "high", "low"]},
		{"id": "H5", "lanes": ["car", "car", "empty"]},
		{"id": "H6", "lanes": ["empty", "car", "car"]},
		{"id": "H7", "lanes": ["car", "empty", "car"]},
		{"id": "H8", "lanes": ["high", "car", "empty"]},
		{"id": "H9", "lanes": ["empty", "car", "high"]}
	]
	if tier == "Hard":
		return hard + medium.slice(0, 4)

	# Expert: full rich mix of Hard + Medium coordinated 3-lane combinations
	return hard + medium

func generate_pattern_for_distance(dist: float, effective_speed: float) -> Dictionary:
	# Safe zone or inter-pattern gap: no obstacles, optional coin trail
	if dist < next_pattern_distance:
		var coin_lane = -99
		var coin_type = ""
		if dist > 20.0:
			if coin_trail_remaining > 0:
				if int(dist) % 2 == 0:
					coin_lane = coin_trail_lane
					coin_type = "coin"
				coin_trail_remaining -= 1
			elif randf() < 0.08:
				coin_trail_remaining = randi_range(4, 7)
				coin_trail_lane = randi_range(-1, 1)
				coin_lane = coin_trail_lane
				var r = randf()
				if r > 0.94: coin_type = "balloon"
				elif r > 0.88: coin_type = "magnet"
				elif r > 0.82: coin_type = "shield"
				elif r > 0.76: coin_type = "speed"
				else: coin_type = "coin"
		return {
			"id": "SAFE",
			"lanes": ["empty", "empty", "empty"],
			"coin_lane": coin_lane,
			"coin_y": 0.5,
			"coin_type": coin_type
		}

	var tier = get_difficulty_tier_for_distance(dist)
	var factor = get_difficulty_factor_for_distance(dist)
	var candidates = _get_patterns_for_tier(tier)

	# Filter out last_pattern_id to reduce repetition
	var filtered: Array = []
	for p in candidates:
		if p["id"] != last_pattern_id:
			filtered.append(p)
	if filtered.is_empty():
		filtered = candidates

	var chosen = filtered[randi() % filtered.size()]
	var lanes_spec: Array = chosen["lanes"].duplicate()
	var gap_from_prev = dist - last_pattern_dist if last_pattern_dist > 0.0 else 30.0

	# Hard survivability validation safeguard (including transition from last_open_lane & speed)
	if not is_pattern_survivable(lanes_spec, last_open_lane, gap_from_prev, effective_speed):
		# Try finding another candidate from this tier that is survivable from last_open_lane
		var found_alt = false
		for alt in filtered:
			if is_pattern_survivable(alt["lanes"], last_open_lane, gap_from_prev, effective_speed):
				chosen = alt
				lanes_spec = alt["lanes"].duplicate()
				found_alt = true
				break
		if not found_alt:
			lanes_spec = ["empty", "empty", "empty"]
			lanes_spec[clamp(last_open_lane + 1, 0, 2)] = "empty"
			# Keep one adjacent low obstacle if safe, guaranteeing 0-lane-delta open path
			var obs_idx = 0 if last_open_lane != -1 else 1
			lanes_spec[obs_idx] = "low"

	last_pattern_id = chosen["id"]
	last_pattern_dist = dist

	# Determine survivable lanes for optional coin placement and next-pattern continuity
	var empty_lanes: Array = []
	var action_lanes: Array = []
	for i in range(3):
		var lane_idx = i - 1
		if lanes_spec[i] == "empty":
			empty_lanes.append(lane_idx)
		elif lanes_spec[i] == "low" or lanes_spec[i] == "high":
			action_lanes.append(lane_idx)

	if not empty_lanes.is_empty():
		last_open_lane = empty_lanes[randi() % empty_lanes.size()]
	elif not action_lanes.is_empty():
		last_open_lane = action_lanes[randi() % action_lanes.size()]

	# Link optional coin placement to the pattern (safe lane, or slide/jump reward)
	var c_lane = -99
	var c_y = 0.5
	var c_type = ""
	if randf() < 0.75:
		if not action_lanes.is_empty() and (empty_lanes.is_empty() or randf() < 0.45):
			c_lane = action_lanes[randi() % action_lanes.size()]
			var kind = lanes_spec[c_lane + 1]
			c_y = 0.4 if kind == "high" else 2.0
			c_type = "coin"
		elif not empty_lanes.is_empty():
			c_lane = empty_lanes[randi() % empty_lanes.size()]
			c_y = 0.5
			c_type = "coin"

	var min_gap = compute_min_safe_gap(effective_speed, factor)
	var extra_gap = randf_range(0.0, 5.0) * (1.0 - 0.5 * factor)
	next_pattern_distance = dist + min_gap + extra_gap

	return {
		"id": chosen["id"],
		"lanes": lanes_spec,
		"coin_lane": c_lane,
		"coin_y": c_y,
		"coin_type": c_type
	}

func _reevaluate_far_chunks_for_speed_boost() -> void:
	if not player:
		return
	var player_z = player.position.z
	var boost_speed = 30.0
	var factor = get_difficulty_factor_for_distance(abs(player_z))
	var boost_gap = compute_min_safe_gap(boost_speed, factor)
	var prev_obs_z = player_z

	# First find the furthest obstacle chunk within near-play (< 40m) to know the last fixed obstacle
	for chunk in active_chunks:
		if is_instance_valid(chunk):
			var ahead = player_z - chunk.position.z
			if ahead >= 0.0 and ahead < 40.0:
				if chunk.has_method("has_active_obstacles") and chunk.has_active_obstacles():
					prev_obs_z = chunk.position.z

	# Only re-evaluate far-ahead chunks (>= 40m, beyond near-play & near fog end 43m)
	for chunk in active_chunks:
		if is_instance_valid(chunk):
			var ahead = player_z - chunk.position.z
			if ahead >= 40.0 and chunk.has_method("has_active_obstacles") and chunk.has_active_obstacles():
				var gap = prev_obs_z - chunk.position.z
				if gap < boost_gap:
					if chunk.has_method("apply_pattern"):
						chunk.apply_pattern({"id": "SAFE", "lanes": ["empty", "empty", "empty"], "coin_lane": -99, "coin_y": 0.5, "coin_type": ""})
				else:
					prev_obs_z = chunk.position.z

	var far_dist = abs(player_z) + 40.0
	if next_pattern_distance < far_dist + boost_gap:
		next_pattern_distance = max(next_pattern_distance, abs(prev_obs_z) + boost_gap)

func reset_world() -> void:
	current_x_offset = 0.0
	current_y_offset = 0.0
	current_slope = 0.0
	target_slope = 0.0
	current_curve = 0.0
	target_curve = 0.0
	next_pattern_distance = 95.0
	last_pattern_id = ""
	last_open_lane = 0
	last_pattern_dist = 0.0
	coin_trail_remaining = 0
	coin_trail_lane = 0
	_was_speed_boost_active = false
	
	# Reposition and recycle all existing chunks sequentially without creating new nodes
	var start_idx = -15
	for i in range(active_chunks.size()):
		var chunk = active_chunks[i]
		if is_instance_valid(chunk):
			var idx = start_idx + i
			var z_pos = -idx * chunk_length
			chunk.position = Vector3(0.0, 0.0, z_pos)
			chunk.rotation = Vector3.ZERO
			chunk.scale = Vector3(1.0, 1.0, 1.0)
			if chunk.has_method("recycle"):
				chunk.recycle()
			if chunk.has_method("apply_pattern"):
				chunk.apply_pattern({"id": "SAFE", "lanes": ["empty", "empty", "empty"], "coin_lane": -99, "coin_y": 0.5, "coin_type": ""})
				
	# Reset player atop the initial track
	if not player:
		player = get_node_or_null("player")
	if player and player.has_method("reset_for_new_game"):
		var spawn_y = 2.0
		var spawn_x = 0.0
		for chunk in active_chunks:
			if is_instance_valid(chunk) and abs(chunk.position.z) < 1.0:
				spawn_y = chunk.position.y + 2.0
				spawn_x = chunk.position.x
				break
		player.reset_for_new_game(Vector3(spawn_x, spawn_y, 0.0))
		player.start_z = 0.0
