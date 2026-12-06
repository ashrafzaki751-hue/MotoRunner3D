extends Node3D

var road_straight = preload("res://Assets/City/road-straight.glb")
var road_barrier = preload("res://Assets/City/road-straight-barrier.glb")
var road_crossing = preload("res://Assets/City/road-crossing.glb")
var sign_prefab = preload("res://Assets/City/sign-highway-wide.glb")
var sign_detailed = preload("res://Assets/City/sign-highway-detailed.glb")
var detail_awning = preload("res://Assets/City/detail-awning.glb")
var detail_awning_wide = preload("res://Assets/City/detail-awning-wide.glb")
var detail_parasol = preload("res://Assets/City/detail-parasol-a.glb")
var detail_parasol_b = preload("res://Assets/City/detail-parasol-b.glb")
var obstacle_scene = preload("res://Obstacle.tscn")

# خريطة الألوان المشتركة لجميع المباني
static var colormap_tex: Texture2D = null
static var colormap_mat: StandardMaterial3D = null
# ألوان المباني الكرتونية المبهجة (مثل الصورة المرجعية)
static var building_colors = [
	Color(0.95, 0.55, 0.2),   # برتقالي مشمس
	Color(0.2, 0.55, 0.9),    # أزرق سماوي
	Color(0.9, 0.85, 0.2),    # أصفر ذهبي
	Color(0.85, 0.25, 0.25),  # أحمر كرتوني
	Color(0.3, 0.75, 0.4),    # أخضر طازج
	Color(0.7, 0.35, 0.75),   # بنفسجي
	Color(0.9, 0.6, 0.2),     # بيج دافئ
	Color(0.25, 0.65, 0.75),  # تيل فيروزي
]

var pedestrian_paths = [
	"res://Assets/Heroes/Peasant Man.fbx",
	"res://Assets/Heroes/Ch06_nonPBR.fbx",
	"res://Assets/Heroes/kaya.fbx",
	"res://Assets/Heroes/Aj.fbx",
	"res://Assets/Heroes/Ch14_nonPBR.fbx"
]
static var pedestrian_scenes = []

var car_paths = [
	"res://Assets/Cars/police.glb",
	"res://Assets/Cars/taxi.glb",
	"res://Assets/Cars/suv.glb",
	"res://Assets/Cars/truck.glb",
	"res://Assets/Cars/ambulance.glb",
	"res://Assets/Cars/van.glb",
	"res://Assets/Cars/hatchback-sports.glb",
	"res://Assets/Cars/sedan.glb"
]
static var car_scenes = []

static var chunks_since_last_obstacle: int = 0
static var shared_ground_mesh: PlaneMesh = null
static var shared_ground_mat: StandardMaterial3D = null
static var shared_trunk_mesh: CylinderMesh = null
static var shared_trunk_mat: StandardMaterial3D = null
static var shared_pine_mesh: CylinderMesh = null
static var shared_round_mesh: SphereMesh = null
static var shared_heart_tex = preload("res://Assets/UI/heart.png")
static var shared_coin_tex = preload("res://Assets/UI/coin.png")
static var shared_magnet_mesh: BoxMesh = null
static var shared_magnet_mat: StandardMaterial3D = null
static var shared_magnet_tex = preload("res://Assets/UI/magnet.png")
static var magnet_tex_loaded: bool = false
static var shared_pole_mesh: CylinderMesh = null
static var shared_arm_mesh: BoxMesh = null
static var shared_metal_mat: StandardMaterial3D = null

#    (Caching)      
static var log_mat: StandardMaterial3D = null
static var moss_mat: StandardMaterial3D = null
static var mush_mat_cyan: StandardMaterial3D = null
static var mush_mat_green: StandardMaterial3D = null
static var log_mesh: CylinderMesh = null
static var branch_mesh: CylinderMesh = null
static var moss_mesh: SphereMesh = null
static var mush_mesh: SphereMesh = null

# Shared overhead barrier resources (Zero-Allocation Pooling)
static var shared_overhead_bar_mesh: BoxMesh = null
static var shared_overhead_post_mesh: BoxMesh = null
static var shared_overhead_mat: StandardMaterial3D = null
static var shared_overhead_col_shape: BoxShape3D = null
static var shared_low_col_shape: BoxShape3D = null

var chunk_lights = []
var low_obstacles: Array = []
var overhead_obstacles: Array = []
var pooled_cars: Array = []
var pooled_collectible: Node3D = null

func _ready() -> void:
	# Load pedestrian scenes if not loaded
	if pedestrian_scenes.size() == 0:
		for path in pedestrian_paths:
			var scene = load(path)
			if scene: pedestrian_scenes.append(scene)
			
	if car_scenes.size() == 0:
		for path in car_paths:
			var scene = load(path)
			if scene: car_scenes.append(scene)
			
	# === 1. شارع Kenney الكرتوني الجميل مع شارع مشاة ===
	if road_straight:
		var r = road_straight.instantiate()
		r.rotation_degrees.y = 90
		r.scale.z = 16.0
		r.scale.x = 1.1
		_apply_asphalt_to_mesh(r, _get_asphalt_mat())
		add_child(r)
	
	# حواجز الطريق
	if road_barrier:
		var b = road_barrier.instantiate()
		b.rotation_degrees.y = 90
		b.scale.z = 16.0
		b.scale.x = 1.1
		add_child(b)
	
	# ممر مشاة (Zebra Crossing) كل 20 قطعة - مثل الصورة!
	if int(abs(position.z)) % 20 == 0 and road_crossing:
		var cross = road_crossing.instantiate()
		cross.rotation_degrees.y = 90
		cross.scale = Vector3(1.1, 1.0, 16.0)
		cross.position = Vector3(0, 0.01, 0)
		add_child(cross)

	# === صندوق تصادم أرضية الطريق (مهم جداً لمنع اللاعب من السقوط!) ===
	var floor_body = StaticBody3D.new()
	var floor_coll = CollisionShape3D.new()
	var floor_box = BoxShape3D.new()
	floor_box.size = Vector3(22.0, 10.0, 1.05)  # عمق 10 أمتار لمنع الاختراق الفيزيائي عند الهبوط
	floor_coll.shape = floor_box
	floor_body.position = Vector3(0, -5.0, 0)
	floor_body.add_child(floor_coll)
	add_child(floor_body)

	# الجدران الخفية لحماية اللاعب
	var left_wall = StaticBody3D.new()
	var left_shape = CollisionShape3D.new()
	var wall_box = BoxShape3D.new()
	wall_box.size = Vector3(0.5, 100.0, 1.05)
	left_shape.shape = wall_box
	left_wall.position = Vector3(-8.5, 0, 0.0)
	left_wall.add_child(left_shape)
	add_child(left_wall)
	
	var right_wall = StaticBody3D.new()
	var right_shape = CollisionShape3D.new()
	right_shape.shape = wall_box
	right_wall.position = Vector3(8.5, 0, 0.0)
	right_wall.add_child(right_shape)
	add_child(right_wall)
	
	# === 2. أرصفة كرتونية ملونة مثل الصورة ===
	var sidewalk_mat = StandardMaterial3D.new()
	sidewalk_mat.albedo_color = Color(0.92, 0.88, 0.82) # لون الرصيف الكرتوني (بيج فاتح)
	sidewalk_mat.roughness = 0.9
	var sidewalk_mesh = BoxMesh.new()
	sidewalk_mesh.size = Vector3(3.5, 0.18, 1.05)
	
	var grass_mat = StandardMaterial3D.new()
	grass_mat.albedo_color = Color(0.3, 0.82, 0.25) # أخضر كرتوني مبهج
	var grass_mesh = BoxMesh.new()
	grass_mesh.size = Vector3(5.0, 0.1, 1.05)
	
	for side in [-1, 1]:
		# الرصيف
		var curb = MeshInstance3D.new()
		curb.mesh = sidewalk_mesh
		curb.material_override = sidewalk_mat
		curb.position = Vector3(side * 10.25, 0.09, 0)
		add_child(curb)
		# العشب الأخضر خلف الرصيف
		var grass = MeshInstance3D.new()
		grass.mesh = grass_mesh
		grass.material_override = grass_mat
		grass.position = Vector3(side * 13.5, 0.0, 0)
		add_child(grass)
		
	# === 3. مباني كرتونية ملونة بشكل احترافي مثل الصورة ===
	if int(abs(position.z)) % 2 == 0:
		# مباني الصف الأمامي (قريبة من الرصيف، تفاصيل متجر حية)
		var building_left = _get_random_building().instantiate()
		var scale_left = randf_range(2.5, 4.0)
		building_left.scale = Vector3(scale_left, randf_range(2.5, 5.5), scale_left)
		building_left.position = Vector3(-13.5, 0.0, 0)
		_colorize_building(building_left)
		add_child(building_left)
		
		var building_right = _get_random_building().instantiate()
		var scale_right = randf_range(2.5, 4.0)
		building_right.scale = Vector3(scale_right, randf_range(2.5, 5.5), scale_right)
		building_right.position = Vector3(13.5, 0.0, 0)
		building_right.rotation_degrees.y = 180
		_colorize_building(building_right)
		add_child(building_right)
		
		# مباني الخلفية (أعلى وأبعد لإعطاء عمق وسكاي لاين مذهل)
		var bg_left = _get_random_building().instantiate()
		var bg_scale_x = randf_range(3.0, 5.5)
		var bg_scale_y = randf_range(5.0, 9.0)
		bg_left.scale = Vector3(bg_scale_x, bg_scale_y, bg_scale_x)
		bg_left.position = Vector3(-22.0, 0.0, randf_range(-3.0, 3.0))
		_colorize_building(bg_left)
		add_child(bg_left)
		
		var bg_right = _get_random_building().instantiate()
		bg_right.scale = Vector3(bg_scale_x, bg_scale_y, bg_scale_x)
		bg_right.position = Vector3(22.0, 0.0, randf_range(-3.0, 3.0))
		bg_right.rotation_degrees.y = 180
		_colorize_building(bg_right)
		add_child(bg_right)
		
	#     (       3D)
	if int(abs(position.z)) % 8 == 0:
		var light = _create_procedural_light()
		if int(abs(position.z)) % 16 == 0:
			light.position = Vector3(-8.2, -0.2, 0) #  
			light.rotation_degrees.y = 0
		else:
			light.position = Vector3(8.2, -0.2, 0) #  
			light.rotation_degrees.y = 180
			
		var main_world = get_parent()
		# 1. كشاف موجه لأسفل (Spotlight) لإنارة الشارع بطريقة واقعية وسينمائية
		var spot = SpotLight3D.new()
		var light_colors = [Color(1.0, 0.85, 0.55), Color(0.9, 0.95, 1.0)] # لون برتقالي دافئ (صوديوم) أو أبيض بارد (LED)
		var chosen_color = light_colors[randi() % light_colors.size()]
		
		spot.light_color = chosen_color
		spot.spot_range = 25.0
		spot.spot_angle = 60.0
		spot.shadow_enabled = false
		spot.light_energy = 0.0 # سيتم رفعه في _process
		spot.position = Vector3(1.1, 3.8, 0)
		spot.rotation_degrees.x = -90 # يشير لأسفل مباشرة نحو الشارع
		light.add_child(spot)
		chunk_lights.append(spot)
		
		# 2. إضاءة خفيفة محيطة لتمثيل الوهج حول اللمبة نفسها
		var glow = OmniLight3D.new()
		glow.light_color = chosen_color
		glow.omni_range = 8.0
		glow.shadow_enabled = false
		glow.light_energy = 0.0
		glow.position = Vector3(1.1, 3.8, 0)
		light.add_child(glow)
		chunk_lights.append(glow)
		add_child(light)
		
	# === 4. أشجار كرتونية على الرصيف ===
	if int(abs(position.z)) % 2 == 0:
		var tree_left = _create_procedural_tree()
		tree_left.position = Vector3(-9.0, 0.18, randf_range(-0.5, 0.5))
		add_child(tree_left)
		
		var tree_right = _create_procedural_tree()
		tree_right.position = Vector3(9.0, 0.18, randf_range(-0.5, 0.5))
		add_child(tree_right)
		
		# شجرة ثانية أحياناً لكثافة أكبر
		if randf() > 0.5:
			var tree_left2 = _create_procedural_tree()
			tree_left2.position = Vector3(-11.5, 0.18, randf_range(-1.0, 1.0))
			add_child(tree_left2)
			var tree_right2 = _create_procedural_tree()
			tree_right2.position = Vector3(11.5, 0.18, randf_range(-1.0, 1.0))
			add_child(tree_right2)
	
	# === 5. تندات المحلات (Awnings) - مثل CAFE و SHOP في الصورة ===
	# ظهور كثيف للتندات على الأرصفة لإعطاء طابع المدينة الكرتونية
	var awning_prefabs = [detail_awning, detail_awning_wide, detail_parasol, detail_parasol_b]
	for awning_pref in awning_prefabs:
		if awning_pref and randf() > 0.45:
			var side = 1 if randf() > 0.5 else -1
			var aw = awning_pref.instantiate()
			aw.position = Vector3(side * 13.2, 0.6, randf_range(-1.5, 1.5))
			aw.rotation_degrees.y = 90 if side == 1 else -90
			aw.scale = Vector3(2.0, 2.0, 2.0)
			# تلوين التندة بلون مبهج
			_colorize_awning(aw)
			add_child(aw)
	
	# === 6. لافتات المحلات والإعلانات (Signs) - كل 5 قطع ===
	if abs(position.z) > 1.0 and int(abs(position.z)) % 5 == 0:
		# لافتة على اليسار
		if sign_prefab and randf() > 0.3:
			var sign_board = sign_prefab.instantiate()
			sign_board.position = Vector3(-13.5, 1.5, 0)
			sign_board.rotation_degrees.y = 90
			sign_board.scale = Vector3(2.5, 2.5, 2.5)
			_colorize_sign(sign_board)
			add_child(sign_board)
		# لافتة على اليمين
		if sign_detailed and randf() > 0.3:
			var sign_r = sign_detailed.instantiate()
			sign_r.position = Vector3(13.5, 1.5, 0)
			sign_r.rotation_degrees.y = -90
			sign_r.scale = Vector3(2.5, 2.5, 2.5)
			_colorize_sign(sign_r)
			add_child(sign_r)
	
	# === 7. سحب كرتونية في السماء - مثل الصورة تماماً ===
	if int(abs(position.z)) % 30 == 0:
		_spawn_cartoon_cloud(Vector3(randf_range(-30.0, 30.0), randf_range(18.0, 28.0), randf_range(-5.0, -15.0)))
		
	# === 8. أرضية خضراء خلفية على الجانبين فقط (بعيداً عن الشارع الأسفلتي لتفادي تغطيته) ===
	if not shared_ground_mesh:
		shared_ground_mesh = PlaneMesh.new()
		shared_ground_mesh.size = Vector2(200.0, 20.0)
		shared_ground_mat = StandardMaterial3D.new()
		shared_ground_mat.albedo_color = Color(0.35, 0.78, 0.28) # أخضر كرتوني دافئ
		shared_ground_mat.roughness = 0.9
	
	for side in [-1, 1]:
		var ground = MeshInstance3D.new()
		ground.mesh = shared_ground_mesh
		ground.material_override = shared_ground_mat
		ground.position = Vector3(side * 115.0, -0.15, -0.5)
		add_child(ground)
	
	# 6. Initialize Zero-Allocation Pattern Pool (low + overhead obstacles + collectible)
	_init_pattern_pool()
	if randf() > 0.8:
		_spawn_sky_coins()
		
	_spawn_pedestrians()
	_spawn_traffic()

func _init_pattern_pool() -> void:
	# Initialize shared overhead meshes/materials once
	if shared_overhead_bar_mesh == null:
		shared_overhead_bar_mesh = BoxMesh.new()
		shared_overhead_bar_mesh.size = Vector3(3.4, 1.3, 0.5)
		
		shared_overhead_post_mesh = BoxMesh.new()
		shared_overhead_post_mesh.size = Vector3(0.25, 2.4, 0.35)
		
		shared_overhead_mat = StandardMaterial3D.new()
		shared_overhead_mat.albedo_color = Color(1.0, 0.45, 0.05) # High-visibility safety orange
		shared_overhead_mat.roughness = 0.6
		
		shared_overhead_col_shape = BoxShape3D.new()
		shared_overhead_col_shape.size = Vector3(3.2, 1.3, 0.5) # Bottom at 1.10m (0.30m slide clearance above 0.80m)
		
		shared_low_col_shape = BoxShape3D.new()
		shared_low_col_shape.size = Vector3(2.8, 1.0, 0.8) # Jumpable low barrier

	# Pre-allocate 2 low obstacles per chunk (hidden & disabled by default)
	var obs_script = load("res://Scripts/Obstacle.gd")
	for i in range(2):
		var obs = obstacle_scene.instantiate() if obstacle_scene else Area3D.new()
		if obs.get_script() == null and obs_script:
			obs.set_script(obs_script)
		var col = obs.get_node_or_null("CollisionShape3D")
		if not col:
			col = CollisionShape3D.new()
			obs.add_child(col)
		col.shape = shared_low_col_shape
		col.position = Vector3(0, 0.5, 0)
		col.disabled = true
		obs.hide()
		obs.add_to_group("chunk_dynamic")
		obs.add_to_group("obstacles")
		obs.add_to_group("low_obstacles")
		add_child(obs)
		low_obstacles.append(obs)

	# Pre-allocate 2 overhead barriers per chunk (hidden & disabled by default)
	for i in range(2):
		var oh = Area3D.new()
		if obs_script:
			oh.set_script(obs_script)
		var bar = MeshInstance3D.new()
		bar.mesh = shared_overhead_bar_mesh
		bar.material_override = shared_overhead_mat
		bar.position = Vector3(0, 1.75, 0)
		oh.add_child(bar)
		
		for side in [-1.6, 1.6]:
			var post = MeshInstance3D.new()
			post.mesh = shared_overhead_post_mesh
			post.material_override = shared_overhead_mat
			post.position = Vector3(side, 1.2, 0)
			oh.add_child(post)
			
		var col = CollisionShape3D.new()
		col.shape = shared_overhead_col_shape
		col.position = Vector3(0, 1.75, 0) # Bottom = 1.75 - 0.65 = 1.10m
		col.disabled = true
		oh.add_child(col)
		
		oh.hide()
		oh.add_to_group("chunk_dynamic")
		oh.add_to_group("obstacles")
		oh.add_to_group("overhead_obstacles")
		add_child(oh)
		overhead_obstacles.append(oh)

	# Pre-allocate 1 smart_collectible per chunk
	_spawn_collectibles()

func _set_node_active_with_collision(node: Node3D, is_active: bool) -> void:
	if not is_instance_valid(node):
		return
	node.visible = is_active
	for child in node.get_children():
		if child is CollisionShape3D:
			child.set_deferred("disabled", not is_active)

func recycle() -> void:
	# Zero-Allocation Pooling: reset dynamic elements cleanly without creating/freeing nodes.
	for child in get_children():
		if child.is_in_group("chunk_dynamic"):
			if child.is_in_group("pedestrians"):
				child.position.x = 8.2 if randf() > 0.5 else -8.2
				child.show()
			elif child.is_in_group("sky_coins"):
				var is_flying = false
				var main_w = get_parent()
				if main_w and main_w.has_node("player"):
					var p = main_w.get_node("player")
					if p and "balloon_time_left" in p and p.balloon_time_left > 0.0:
						is_flying = true
				_set_node_active_with_collision(child, is_flying)
			elif child.is_in_group("cars"):
				child.position = Vector3(0.0, 0.0, 0.0)
				_set_node_active_with_collision(child, false)
			elif child.is_in_group("obstacles") or child.is_in_group("smart_collectible"):
				_set_node_active_with_collision(child, false)
			else:
				_set_node_active_with_collision(child, true)

func has_active_obstacles() -> bool:
	for obs in low_obstacles:
		if is_instance_valid(obs) and obs.visible:
			return true
	for oh in overhead_obstacles:
		if is_instance_valid(oh) and oh.visible:
			return true
	for car in pooled_cars:
		if is_instance_valid(car) and car.visible:
			return true
	return false

func apply_pattern(pattern_data: Dictionary) -> void:
	var lanes_x = [-6.4, 0.0, 6.4]
	var lanes_spec: Array = pattern_data.get("lanes", ["empty", "empty", "empty"])

	# Reset pooled obstacles & cars first
	for obs in low_obstacles:
		_set_node_active_with_collision(obs, false)
	for oh in overhead_obstacles:
		_set_node_active_with_collision(oh, false)
	for car in pooled_cars:
		if is_instance_valid(car):
			car.position = Vector3(0.0, 0.0, 0.0)
			_set_node_active_with_collision(car, false)

	var low_idx = 0
	var oh_idx = 0
	var car_idx = 0

	for i in range(min(3, lanes_spec.size())):
		var kind = lanes_spec[i]
		var lane_x = lanes_x[i]
		if kind == "low":
			if low_idx < low_obstacles.size():
				var obs = low_obstacles[low_idx]
				obs.position = Vector3(lane_x, 0.0, 0.0)
				_set_node_active_with_collision(obs, true)
				low_idx += 1
		elif kind == "high":
			if oh_idx < overhead_obstacles.size():
				var oh = overhead_obstacles[oh_idx]
				oh.position = Vector3(lane_x, 0.0, 0.0)
				_set_node_active_with_collision(oh, true)
				oh_idx += 1
		elif kind == "car":
			if car_idx < pooled_cars.size() and is_instance_valid(pooled_cars[car_idx]):
				var car = pooled_cars[car_idx]
				var vis_container = car.get_node_or_null("CarVisuals")
				if vis_container and vis_container.get_child_count() > 0:
					for v in vis_container.get_children():
						v.hide()
					vis_container.get_child(randi() % vis_container.get_child_count()).show()
				car.position = Vector3(lane_x, 0.0, 0.0)
				if lane_x > 0.0:
					car.move_direction = -1.0
					car.rot_offset = PI
					car.speed = 10.0
				else:
					car.move_direction = 1.0
					car.rot_offset = 0.0
					car.speed = 12.0
				if "lane_offset" in car:
					car.lane_offset = lane_x
				_set_node_active_with_collision(car, true)
				car_idx += 1
			elif low_idx < low_obstacles.size():
				# Fallback to low obstacle if this chunk has no pooled car
				var obs = low_obstacles[low_idx]
				obs.position = Vector3(lane_x, 0.0, 0.0)
				_set_node_active_with_collision(obs, true)
				low_idx += 1

	# Linked optional collectible placement
	if is_instance_valid(pooled_collectible):
		var c_lane: int = pattern_data.get("coin_lane", -99)
		var c_type: String = pattern_data.get("coin_type", "")
		var c_y: float = pattern_data.get("coin_y", 0.5)
		if c_lane >= -1 and c_lane <= 1 and c_type != "":
			if pooled_collectible.has_method("reset_collectible"):
				pooled_collectible.reset_collectible()
			if pooled_collectible.has_method("set_item_type"):
				pooled_collectible.set_item_type(c_type)
			pooled_collectible.position = Vector3(lanes_x[c_lane + 1], c_y, 0.0)
			_set_node_active_with_collision(pooled_collectible, true)
		else:
			_set_node_active_with_collision(pooled_collectible, false)

func _spawn_obstacles():
	# Obstacle Spawning Logic
	chunks_since_last_obstacle += 1
		
	if randf() < 0.15 and obstacle_scene and chunks_since_last_obstacle > 12: # رفعنا النسبة قليلاً لتظهر لأنها الآن تعتمد على التدوير
		chunks_since_last_obstacle = 0
		var obs = obstacle_scene.instantiate()
		var lanes = [-6.4, 0.0, 6.4]
		obs.position = Vector3(lanes[randi() % lanes.size()], 0, 0)
		
		# إخفاء العقبة وتعطيل اصطدامها إذا كانت قريبة جداً من البداية (Safe Zone)
		if abs(position.z) < 100.0:
			obs.hide()
			for node in obs.get_children():
				if node is CollisionShape3D:
					node.set_deferred("disabled", true)
		
		# Procedural Magical Mossy Log (Highly Optimized with Caching)
		var debug_mesh = Node3D.new()
		
		# 0. Initialize shared resources ONLY ONCE to prevent GC stuttering
		if log_mat == null:
			log_mat = StandardMaterial3D.new()
			log_mat.albedo_color = Color(0.25, 0.15, 0.1)
			log_mat.roughness = 1.0
			
			log_mesh = CylinderMesh.new()
			log_mesh.top_radius = 0.35
			log_mesh.bottom_radius = 0.4
			log_mesh.height = 2.4
			
			branch_mesh = CylinderMesh.new()
			branch_mesh.top_radius = 0.02
			branch_mesh.bottom_radius = 0.1
			branch_mesh.height = 0.8
			
			moss_mat = StandardMaterial3D.new()
			moss_mat.albedo_color = Color(0.1, 0.8, 0.2)
			moss_mat.emission_enabled = true
			moss_mat.emission = Color(0.1, 0.8, 0.2)
			moss_mat.emission_energy_multiplier = 1.5
			
			moss_mesh = SphereMesh.new()
			moss_mesh.radius = 0.2
			moss_mesh.height = 0.25
			
			mush_mat_cyan = StandardMaterial3D.new()
			mush_mat_cyan.albedo_color = Color(0.0, 1.0, 0.8)
			mush_mat_cyan.emission_enabled = true
			mush_mat_cyan.emission = Color(0.0, 1.0, 0.8)
			mush_mat_cyan.emission_energy_multiplier = 3.0
			
			mush_mat_green = StandardMaterial3D.new()
			mush_mat_green.albedo_color = Color(0.3, 1.0, 0.1)
			mush_mat_green.emission_enabled = true
			mush_mat_green.emission = Color(0.3, 1.0, 0.1)
			mush_mat_green.emission_energy_multiplier = 3.0
			
			mush_mesh = SphereMesh.new()
			mush_mesh.radius = 0.06
			mush_mesh.height = 0.09
		
		# 1. Main wooden log
		var main_log = MeshInstance3D.new()
		main_log.mesh = log_mesh
		main_log.material_override = log_mat
		main_log.rotation_degrees.z = 90
		main_log.position.y = 0.35
		debug_mesh.add_child(main_log)
		
		# 2. Broken branches
		for i in range(4):
			var branch = MeshInstance3D.new()
			branch.mesh = branch_mesh
			branch.material_override = log_mat
			branch.rotation_degrees = Vector3(randf_range(-60, 60), randf_range(0, 360), randf_range(30, 150))
			branch.position = Vector3(randf_range(-1.0, 1.0), 0.4, randf_range(-0.3, 0.3))
			debug_mesh.add_child(branch)
			
		# 3. Magical glowing moss
		for i in range(6):
			var moss = MeshInstance3D.new()
			moss.mesh = moss_mesh
			moss.material_override = moss_mat
			var s = randf_range(0.7, 1.5)
			moss.scale = Vector3(s, s, s)
			moss.position = Vector3(randf_range(-1.0, 1.0), randf_range(0.5, 0.7), randf_range(-0.3, 0.3))
			debug_mesh.add_child(moss)
			
		# 4. Tiny glowing mushrooms
		for i in range(25):
			var mush_cap = MeshInstance3D.new()
			mush_cap.mesh = mush_mesh
			mush_cap.material_override = mush_mat_cyan if randf() > 0.5 else mush_mat_green
			var s = randf_range(0.6, 1.3)
			mush_cap.scale = Vector3(s, s, s)
			mush_cap.position = Vector3(randf_range(-1.1, 1.1), randf_range(0.6, 0.85), randf_range(-0.35, 0.35))
			debug_mesh.add_child(mush_cap)
			
		# 5. Real magic light
		var magic_light = OmniLight3D.new()
		magic_light.light_color = Color(0.2, 1.0, 0.5)
		magic_light.light_energy = 1.5
		magic_light.omni_range = 6.0
		magic_light.shadow_enabled = false
		magic_light.position = Vector3(0, 1.5, 0)
		
		debug_mesh.add_child(magic_light)
		
		var collision = CollisionShape3D.new()
		var box = BoxShape3D.new()
		box.size = Vector3(3.0, 1.2, 1.0)
		collision.shape = box
		collision.position = Vector3(0, 0.6, 0)
		collision.disabled = not obs.visible # تعطيل التصادم إذا كان مخفياً (في المنطقة الآمنة)
		obs.add_child(collision)
		
		# تحديث التصادم الأصلي الموجود في الـ Prefab إذا لزم الأمر
		for node in obs.get_children():
			if node is CollisionShape3D:
				node.disabled = not obs.visible
		
		obs.add_child(debug_mesh)
		
		obs.add_to_group("chunk_dynamic")
		obs.add_to_group("obstacles") # لكي يستهدفها المغناطيس أو الدرع مستقبلاً
		add_child(obs)

func _spawn_collectibles():
	var collectible = Area3D.new()
	collectible.add_to_group("chunk_dynamic")
	collectible.add_to_group("smart_collectible") # للتعرف عليه في recycle
	
	var col_shape = CollisionShape3D.new()
	var box = BoxShape3D.new()
	box.size = Vector3(0.6, 0.6, 0.6)
	col_shape.shape = box
	collectible.add_child(col_shape)
	
	# === بناء جميع الأشكال ووضعها داخل الحاوية ===
	
	# 1. المنطاد (Balloon)
	var balloon_vis = Node3D.new()
	var base_mesh_inst = MeshInstance3D.new()
	var base_cylinder = CylinderMesh.new()
	base_cylinder.radial_segments = 8
	base_cylinder.top_radius = 0.8
	base_cylinder.bottom_radius = 0.9
	base_cylinder.height = 0.2
	base_mesh_inst.mesh = base_cylinder
	var base_mat = StandardMaterial3D.new()
	base_mat.albedo_color = Color(0.1, 0.1, 0.15)
	base_mesh_inst.material_override = base_mat
	base_mesh_inst.position = Vector3(0, -0.4, 0)
	balloon_vis.add_child(base_mesh_inst)
	var pad_light = OmniLight3D.new()
	pad_light.light_color = Color(0.0, 0.8, 1.0)
	pad_light.light_energy = 3.0
	pad_light.omni_range = 6.0
	pad_light.position = Vector3(0, 1.0, 0)
	balloon_vis.add_child(pad_light)
	
	# الحلقات الهولوغرامية
	var pad_mat = StandardMaterial3D.new()
	pad_mat.albedo_color = Color(0.0, 0.8, 1.0)
	pad_mat.emission_enabled = true
	pad_mat.emission = Color(0.0, 0.8, 1.0)
	pad_mat.emission_energy_multiplier = 3.0
	for i in range(3):
		var ring_inst = MeshInstance3D.new()
		var torus = TorusMesh.new()
		torus.inner_radius = 0.7
		torus.outer_radius = 0.8
		ring_inst.mesh = torus
		ring_inst.material_override = pad_mat
		ring_inst.position = Vector3(0, 0.2 + (i * 0.9), 0)
		balloon_vis.add_child(ring_inst)
		
	# جزيئات الطاقة
	var beam_particles = CPUParticles3D.new()
	beam_particles.amount = 25
	beam_particles.lifetime = 1.2
	var b_mat = StandardMaterial3D.new()
	b_mat.albedo_color = Color(0.0, 0.8, 1.0)
	b_mat.emission_enabled = true
	b_mat.emission = Color(0.5, 1.0, 1.0)
	b_mat.emission_energy_multiplier = 4.0
	var b_mesh = BoxMesh.new()
	b_mesh.size = Vector3(0.05, 0.3, 0.05)
	beam_particles.mesh = b_mesh
	beam_particles.material_override = b_mat
	beam_particles.direction = Vector3(0, 1, 0)
	beam_particles.spread = 10.0
	beam_particles.initial_velocity_min = 3.0
	beam_particles.initial_velocity_max = 5.0
	beam_particles.position = Vector3(0, -0.2, 0)
	balloon_vis.add_child(beam_particles)
	
	collectible.add_child(balloon_vis)
	
	# 2. المغناطيس (Magnet)
	var magnet_vis = Node3D.new()
	if shared_magnet_tex:
		var sprite = Sprite3D.new()
		sprite.texture = shared_magnet_tex
		sprite.pixel_size = 0.0025 # تكبير حجم المغناطيس 3 أضعاف ليكون واضحاً جداً
		sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		magnet_vis.add_child(sprite)
	else:
		var m_mesh_inst = MeshInstance3D.new()
		if not shared_magnet_mesh:
			shared_magnet_mesh = BoxMesh.new()
			shared_magnet_mesh.size = Vector3(0.5, 0.5, 0.5)
			shared_magnet_mat = StandardMaterial3D.new()
			shared_magnet_mat.albedo_color = Color(0.1, 0.5, 1.0)
			shared_magnet_mat.emission_enabled = true
			shared_magnet_mat.emission = Color(0.1, 0.5, 1.0)
			shared_magnet_mat.emission_energy_multiplier = 2.0
		m_mesh_inst.mesh = shared_magnet_mesh
		m_mesh_inst.material_override = shared_magnet_mat
		m_mesh_inst.rotation_degrees = Vector3(45, 45, 45)
		magnet_vis.add_child(m_mesh_inst)
		
	collectible.add_child(magnet_vis)
	
	# 3. الدرع (Shield Collectible)
	var shield_vis = Node3D.new()
	
	# الهالة الخارجية للدرع (Aura)
	var s_mesh_inst = MeshInstance3D.new()
	var sphere = SphereMesh.new()
	sphere.radius = 0.7 # حجم كبير ومميز
	sphere.height = 1.4
	s_mesh_inst.mesh = sphere
	
	var s_shader = Shader.new()
	s_shader.code = """
	shader_type spatial;
	render_mode blend_add, depth_draw_never, cull_disabled, unshaded;
	
	uniform vec4 shield_color : source_color = vec4(0.0, 1.0, 0.8, 1.0); // لون سيان/زمردي يتناسق مع درع اللاعب
	uniform float rim_power = 2.0;
	
	void fragment() {
		float fresnel = pow(1.0 - max(dot(normalize(VIEW), NORMAL), 0.0), rim_power);
		float pulse = sin(TIME * 5.0) * 0.5 + 0.5; // نبض سريع لجذب الانتباه
		float intensity = fresnel * (1.0 + pulse * 1.5);
		ALBEDO = shield_color.rgb * intensity * 2.5;
		ALPHA = clamp(intensity, 0.0, 1.0);
	}
	"""
	var s_mat = ShaderMaterial.new()
	s_mat.shader = s_shader
	s_mesh_inst.material_override = s_mat
	shield_vis.add_child(s_mesh_inst)
	
	# النواة الداخلية المضيئة (Core)
	var core_mesh_inst = MeshInstance3D.new()
	var core_sphere = SphereMesh.new()
	core_sphere.radius = 0.35
	core_sphere.height = 0.7
	core_mesh_inst.mesh = core_sphere
	var core_mat = StandardMaterial3D.new()
	core_mat.albedo_color = Color(1.0, 1.0, 1.0)
	core_mat.emission_enabled = true
	core_mat.emission = Color(0.2, 1.0, 0.9)
	core_mat.emission_energy_multiplier = 4.0
	core_mesh_inst.material_override = core_mat
	shield_vis.add_child(core_mesh_inst)
	
	collectible.add_child(shield_vis)
	
	# 4. العملة (Coin)
	var coin_vis = Node3D.new()
	var sprite = Sprite3D.new()
	sprite.texture = shared_coin_tex
	sprite.pixel_size = 0.0035 # تكبير حجم العملة جداً لتكون ظاهرة بوضوح تام
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	coin_vis.add_child(sprite)
	collectible.add_child(coin_vis)
	
	# 5. دفعة السرعة (Speed Boost)
	var speed_vis = shield_vis.duplicate()
	var new_s_mat = speed_vis.get_child(0).material_override.duplicate()
	new_s_mat.set_shader_parameter("shield_color", Color(1.0, 0.2, 0.0, 1.0)) # أحمر ناري للسرعة
	speed_vis.get_child(0).material_override = new_s_mat
	
	var new_core_mat = speed_vis.get_child(1).material_override.duplicate()
	new_core_mat.emission = Color(1.0, 0.3, 0.0)
	speed_vis.get_child(1).material_override = new_core_mat
	speed_vis.hide()
	collectible.add_child(speed_vis)
	
	# ربط السكربت وتمرير الأشكال بأمان
	var col_script = load("res://Scripts/Collectible.gd")
	if col_script:
		collectible.set_script(col_script)
		collectible.set("visuals", {
			"balloon": balloon_vis,
			"magnet": magnet_vis,
			"shield": shield_vis,
			"speed": speed_vis,
			"coin": coin_vis
		})
		
	# Keep pooled collectible hidden until placed by pattern or safe trail
	collectible.hide()
	var col = collectible.get_node_or_null("CollisionShape3D")
	if col:
		col.disabled = true
	pooled_collectible = collectible
	add_child(collectible)

func _randomize_smart_collectible(collectible: Node3D):
	# 30% فرصة لعدم وجود شيء في الشارع
	if randf() > 0.7:
		collectible.hide()
		var col = collectible.get_node_or_null("CollisionShape3D")
		if col: col.set_deferred("disabled", true)
		return
		
	if collectible.has_method("reset_collectible"):
		collectible.reset_collectible()
	else:
		collectible.show()
		var col = collectible.get_node_or_null("CollisionShape3D")
		if col: col.set_deferred("disabled", false)
		
	var lanes = [-6.4, 0.0, 6.4]
	collectible.position = Vector3(lanes[randi() % lanes.size()], 0.5, 0)
	
	var rand_val = randf()
	var new_type = "coin"
	if rand_val > 0.97: new_type = "balloon" # 3% نسبة ظهور المنطاد ليظهر بشكل أكثر وضوحاً
	elif rand_val > 0.94: new_type = "magnet" # 3% للمغناطيس
	elif rand_val > 0.91: new_type = "shield" # 3% للدرع (تم تقليلها لتكون نادرة ومميزة)
	elif rand_val > 0.88: new_type = "speed" # 3% للسرعة
	
	if collectible.get_script() != null:
		collectible.call("set_item_type", new_type)

func _spawn_sky_coins():
	# 70% فرصة لظهور عملات في السماء في هذا الجزء من المدينة
	if randf() > 0.3:
		var lanes = [-6.4, 0.0, 6.4]
		var lane_x = lanes[randi() % lanes.size()]
		
		# 3% فرصة لظهور مغناطيس في السماء بدلاً من إحدى العملات لكي يكون نادراً كما طلبت
		var spawn_sky_magnet = (randf() > 0.97) 
		var magnet_index = 0 if spawn_sky_magnet else -1
		
		# توليد عنصر واحد في الجو ضمن حدود القطعة
		for i in range(1):
			var item = Area3D.new()
			item.add_to_group("chunk_dynamic")
			item.add_to_group("sky_coins") # مجموعة خاصة للعملات والمغناطيس في السماء (تكون مخفية)
			item.visible = false # مخفية بشكل افتراضي
			
			var col_shape = CollisionShape3D.new()
			var box = BoxShape3D.new()
			box.size = Vector3(0.6, 0.6, 0.6)
			col_shape.shape = box
			item.add_child(col_shape)
			
			if i == magnet_index:
				# مغناطيس في السماء (مطابق للشكل الموجود على الأرض)
				item.add_to_group("magnets")
				
				# Use preloaded Texture2D (shared_magnet_tex) compatible with Android export
				if shared_magnet_tex:
					var sprite = Sprite3D.new()
					sprite.texture = shared_magnet_tex
					sprite.pixel_size = 0.0025 # تكبير حجم المغناطيس السماوي أيضاً
					sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
					item.add_child(sprite)
				else:
					# في حال عدم وجود الصورة، نضع المربع الأزرق كبديل مؤقت
					var mesh_inst = MeshInstance3D.new()
					if not shared_magnet_mesh:
						shared_magnet_mesh = BoxMesh.new()
						shared_magnet_mesh.size = Vector3(0.5, 0.5, 0.5)
						shared_magnet_mat = StandardMaterial3D.new()
						shared_magnet_mat.albedo_color = Color(0.1, 0.5, 1.0)
						shared_magnet_mat.emission_enabled = true
						shared_magnet_mat.emission = Color(0.1, 0.5, 1.0)
						shared_magnet_mat.emission_energy_multiplier = 2.0
					mesh_inst.mesh = shared_magnet_mesh
					mesh_inst.material_override = shared_magnet_mat
					mesh_inst.rotation_degrees = Vector3(45, 45, 45)
					item.add_child(mesh_inst)
			else:
				# عملة ذهبية عادية
				item.add_to_group("coins")
				if shared_coin_tex:
					var sprite = Sprite3D.new()
					sprite.texture = shared_coin_tex
					sprite.pixel_size = 0.0035 # تكبير حجم العملة جداً لتكون ظاهرة بوضوح تام
					sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
					item.add_child(sprite)
			
			# رفع العنصر لارتفاع 15 متر في السماء في منتصف القطعة
			item.position = Vector3(lane_x, 15.0, 0.0)
			
			var col_script = load("res://Scripts/Collectible.gd")
			if col_script:
				item.set_script(col_script)
				
			add_child(item)


func _create_procedural_tree() -> Node3D:
	var tree_root = Node3D.new()
	
	# 1. جذع الشجرة المتين
	var trunk = MeshInstance3D.new()
	if not shared_trunk_mesh:
		shared_trunk_mesh = CylinderMesh.new()
		shared_trunk_mesh.top_radius = 0.08
		shared_trunk_mesh.bottom_radius = 0.12
		shared_trunk_mesh.height = 0.8
		shared_trunk_mesh.radial_segments = 8
		shared_trunk_mat = StandardMaterial3D.new()
		shared_trunk_mat.albedo_color = Color(0.35, 0.22, 0.1)
		shared_trunk_mat.roughness = 0.9
	
	trunk.mesh = shared_trunk_mesh
	trunk.material_override = shared_trunk_mat
	trunk.position = Vector3(0, 0.4, 0)
	tree_root.add_child(trunk)
	
	# 2. أوراق الشجرة الكرتونية المنتفخة المبهجة (Multi-Sphere Fluffy Cartoon Tree)
	var tree_type = randi() % 3
	var leaves_mat = StandardMaterial3D.new()
	leaves_mat.roughness = 0.85
	
	if tree_type == 0:
		# شجرة صنوبر مخروطية متعددة الطبقات
		var pine_colors = [Color(0.2, 0.65, 0.3), Color(0.15, 0.55, 0.25), Color(0.25, 0.7, 0.35)]
		leaves_mat.albedo_color = pine_colors[randi() % pine_colors.size()]
		
		for i in range(2):
			var c = MeshInstance3D.new()
			var cone = CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = 0.6 - (i * 0.15)
			cone.height = 0.9
			cone.radial_segments = 8
			c.mesh = cone
			c.material_override = leaves_mat
			c.position = Vector3(0, 0.9 + (i * 0.5), 0)
			tree_root.add_child(c)
	elif tree_type == 1:
		# شجرة دائرية منتفخة (3 كرات متداخلة لإعطاء حجم كرتوني رائع)
		var autumn_colors = [
			Color(0.95, 0.65, 0.15), # أصفر برتقالي دافئ
			Color(0.3, 0.78, 0.3),   # أخضر ساطع
			Color(0.9, 0.45, 0.2),   # خريفي دافئ
		]
		leaves_mat.albedo_color = autumn_colors[randi() % autumn_colors.size()]
		
		var sphere_offsets = [Vector3(0, 1.1, 0), Vector3(-0.15, 1.25, 0.1), Vector3(0.15, 1.2, -0.1)]
		for pos in sphere_offsets:
			var sphere_inst = MeshInstance3D.new()
			if not shared_round_mesh:
				shared_round_mesh = SphereMesh.new()
				shared_round_mesh.radius = 0.42
				shared_round_mesh.height = 0.84
				shared_round_mesh.radial_segments = 8
				shared_round_mesh.rings = 6
			sphere_inst.mesh = shared_round_mesh
			sphere_inst.material_override = leaves_mat
			sphere_inst.position = pos
			tree_root.add_child(sphere_inst)
	else:
		# شجرة بيضاوية ساطعة (Single Large Capsule/Sphere)
		leaves_mat.albedo_color = Color(0.25, 0.75, 0.4)
		var sphere_inst = MeshInstance3D.new()
		var sphere = SphereMesh.new()
		sphere.radius = 0.5
		sphere.height = 1.1
		sphere.radial_segments = 8
		sphere.rings = 6
		sphere_inst.mesh = sphere
		sphere_inst.material_override = leaves_mat
		sphere_inst.position = Vector3(0, 1.1, 0)
		tree_root.add_child(sphere_inst)
	
	var s = randf_range(1.4, 2.2)
	tree_root.scale = Vector3(s, s, s)
	return tree_root

func _create_procedural_light() -> Node3D:
	var base = Node3D.new()
	if not shared_pole_mesh:
		shared_metal_mat = StandardMaterial3D.new()
		shared_metal_mat.albedo_color = Color(0.2, 0.2, 0.2)
		shared_metal_mat.metallic = 0.8
		shared_metal_mat.roughness = 0.4
		
		shared_pole_mesh = CylinderMesh.new()
		shared_pole_mesh.top_radius = 0.05
		shared_pole_mesh.bottom_radius = 0.08
		shared_pole_mesh.height = 4.0
		
		shared_arm_mesh = BoxMesh.new()
		shared_arm_mesh.size = Vector3(1.2, 0.08, 0.08)

	var pole = MeshInstance3D.new()
	pole.mesh = shared_pole_mesh
	pole.material_override = shared_metal_mat
	pole.position.y = 2.0
	base.add_child(pole)
	
	var arm = MeshInstance3D.new()
	arm.mesh = shared_arm_mesh
	arm.material_override = shared_metal_mat
	arm.position = Vector3(0.6, 3.9, 0)
	base.add_child(arm)
	
	return base

func _process(delta: float) -> void:
	var mw = get_parent()
	if mw and "is_night" in mw:
		# قوة إضاءة واقعية وجذابة للكشافات (3.5)
		var target_energy = 3.5 if mw.is_night else 0.0
		for l in chunk_lights:
			if l and is_instance_valid(l):
				# إذا كان الوهج الصغير (OmniLight) نقلل طاقته قليلاً
				var final_target = target_energy
				if l is OmniLight3D:
					final_target = target_energy * 0.4
				l.light_energy = lerpf(l.light_energy, final_target, 5.0 * delta)



static var building_cache: Dictionary = {}

func _get_random_building() -> PackedScene:
	# استخدام نظام (Cache) لتخزين المباني في الذاكرة لتجنب قراءتها من القرص الصلب
	var path = ""
	
	# اختيار مباني كرتونية مبهجة (Low detail Kenney buildings)
	var building_letters = ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m", "n"]
	var random_letter = building_letters[randi() % building_letters.size()]
	path = "res://Assets/City/building-" + random_letter + ".glb"
		
	if not building_cache.has(path):
		building_cache[path] = load(path)
	return building_cache[path]

# ألوان تظليل زاهية وكرتونية للمباني تحافظ على كل تفاصيل النوافذ والأبواب والمتاجر
static var building_tints = [
	Color(1.0, 1.0, 1.0),      # ألوان Kenney الكرتونية الأصلية
	Color(1.25, 0.75, 0.65),   # أحمر/برتقالي كرتوني دافئ
	Color(0.7, 0.9, 1.25),     # أزرق سماوي حيوي
	Color(1.2, 1.15, 0.6),     # أصفر ذهبي مبهج
	Color(0.75, 1.15, 0.8),    # أخضر طازج
	Color(1.15, 0.8, 1.15),    # بنفسجي زاهي
	Color(1.15, 0.95, 0.75),   # بيج دافئ للمحلات
]

# === دالة تلوين المباني بألوان كرتونية مبهجة مع الحفاظ على كل التكستشرز والتفاصيل ===
func _colorize_building(node: Node3D) -> void:
	var chosen_tint = building_tints[randi() % building_tints.size()]
	_apply_tint_recursive(node, chosen_tint)

func _apply_tint_recursive(node: Node, tint: Color) -> void:
	if node is MeshInstance3D:
		var mi = node as MeshInstance3D
		if mi.mesh:
			for i in range(mi.mesh.get_surface_count()):
				var orig_mat = mi.get_surface_override_material(i)
				if orig_mat == null:
					orig_mat = mi.mesh.surface_get_material(i)
				if orig_mat and orig_mat is StandardMaterial3D:
					var new_mat = orig_mat.duplicate() as StandardMaterial3D
					new_mat.albedo_color = orig_mat.albedo_color * tint
					new_mat.roughness = 0.85
					mi.set_surface_override_material(i, new_mat)
	for child in node.get_children():
		_apply_tint_recursive(child, tint)

# === دالة تلوين التندات (أغطية المحلات المخططة) ===
func _colorize_awning(node: Node3D) -> void:
	var awning_tints = [
		Color(1.3, 0.6, 0.6), Color(1.3, 0.9, 0.4),
		Color(0.5, 0.9, 1.3), Color(0.6, 1.2, 0.6), Color(1.2, 1.2, 0.5),
	]
	_apply_tint_recursive(node, awning_tints[randi() % awning_tints.size()])

# === دالة تلوين اللافتات ===
func _colorize_sign(node: Node3D) -> void:
	var sign_tints = [
		Color(1.2, 0.6, 0.6), Color(0.6, 0.8, 1.3),
		Color(0.5, 1.2, 0.7), Color(1.2, 1.0, 0.5),
	]
	_apply_tint_recursive(node, sign_tints[randi() % sign_tints.size()])

# === توليد سحابة كرتونية بيضاء ثلاثية الأبعاد مثل الصورة ===
func _spawn_cartoon_cloud(pos: Vector3) -> void:
	var cloud = Node3D.new()
	cloud.position = pos
	var cloud_mat = StandardMaterial3D.new()
	cloud_mat.albedo_color = Color(1.0, 1.0, 1.0)
	cloud_mat.roughness = 1.0
	var sphere_data = [
		[Vector3(0, 0, 0), 1.8], [Vector3(2.0, 0, 0), 1.3],
		[Vector3(-2.0, 0, 0), 1.3], [Vector3(1.0, 0.8, 0), 1.1],
		[Vector3(-1.0, 0.8, 0), 1.1], [Vector3(0, 0.9, 0), 0.9],
	]
	for d in sphere_data:
		var ball = MeshInstance3D.new()
		var sphere = SphereMesh.new()
		sphere.radius = d[1]
		sphere.height = d[1] * 2.0
		ball.mesh = sphere
		ball.material_override = cloud_mat
		ball.position = d[0]
		cloud.add_child(ball)
	add_child(cloud)

static var asphalt_mat: ShaderMaterial = null

func _get_asphalt_mat() -> ShaderMaterial:
	if asphalt_mat != null:
		return asphalt_mat
		
	var shader = Shader.new()
	shader.code = """
	shader_type spatial;
	
	uniform vec3 asphalt_color : source_color = vec3(0.24, 0.26, 0.30); // Charcoal cartoon grey-blue
	uniform vec3 line_yellow : source_color = vec3(0.98, 0.78, 0.08); // Vibrant cartoon yellow
	uniform vec3 line_white : source_color = vec3(0.92, 0.94, 0.96); // Clean white
	
	varying vec3 world_pos;
	void vertex() {
		world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	}
	
	void fragment() {
		vec2 uv = world_pos.xz;
		
		// Fine smooth asphalt texture (no ugly cracks)
		float grain = fract(sin(dot(uv, vec2(12.9898, 78.233))) * 43758.5453) * 0.03;
		vec3 base = asphalt_color + vec3(grain - 0.015);
		
		float abs_x = abs(world_pos.x);
		
		// 1. Double yellow dashed center line (around X = 0)
		float is_yellow_band = (step(0.06, abs_x) - step(0.22, abs_x));
		float yellow_dash = step(0.35, fract(world_pos.z * 0.25));
		float center_yellow = is_yellow_band * yellow_dash;
		
		// 2. White dashed lane separators (at X = 3.2 and 6.4)
		float dist_lane1 = abs(abs_x - 3.2);
		float is_white_lane = (1.0 - step(0.10, dist_lane1));
		float white_dash = step(0.4, fract(world_pos.z * 0.2));
		float lane_white_lines = is_white_lane * white_dash;
		
		// 3. Solid white edge lines (at X = 8.2)
		float dist_edge = abs(abs_x - 8.2);
		float edge_white_lines = (1.0 - step(0.14, dist_edge));
		
		vec3 final_color = mix(base, line_yellow, center_yellow);
		final_color = mix(final_color, line_white, max(lane_white_lines, edge_white_lines));
		
		ALBEDO = final_color;
		ROUGHNESS = 0.85;
		METALLIC = 0.0;
	}
	"""
	asphalt_mat = ShaderMaterial.new()
	asphalt_mat.shader = shader
	return asphalt_mat

func _apply_asphalt_to_mesh(node: Node, mat: Material):
	if node is MeshInstance3D:
		for i in range(node.mesh.get_surface_count()):
			node.set_surface_override_material(i, mat)
	for child in node.get_children():
		_apply_asphalt_to_mesh(child, mat)


func _spawn_pedestrians():
	# 40% فرصة لظهور شخص على الرصيف يمشي بشكل طبيعي
	if randf() > 0.6 and pedestrian_scenes.size() > 0:
		var ped_scene = pedestrian_scenes[randi() % pedestrian_scenes.size()]
		var ped = ped_scene.instantiate()
		
		var ped_container = Node3D.new()
		ped_container.add_child(ped)
		ped_container.add_to_group("chunk_dynamic")
		ped_container.add_to_group("pedestrians")
		
		# إضافة سكربت المشي وتفعيله
		var ped_script = load("res://Scripts/Pedestrian.gd")
		if ped_script:
			ped_container.set_script(ped_script)
			ped_container.set_process(true)
		
		# الأرصفة تقع عند X = -3.6 و X = 3.6 (تم تعديلها لتفادي الاصطدام بالأشجار التي تقع عند 4.2)
		var side = 7.2 if randf() > 0.5 else -7.2
		ped_container.position = Vector3(side, 0.0, randf_range(0.0, 8.0))
		if "sidewalk_offset" in ped_container:
			ped_container.sidewalk_offset = side
		
		# حساب الحجم المناسب فقط للتحجيم بدون التلاعب بمحور Y
		var max_y = -100.0
		var min_y = 100.0
		var meshes = ped.find_children("*", "VisualInstance3D", true)
		for m in meshes:
			var aabb = m.get_aabb()
			if aabb.size.y > 0.01:
				var p1 = aabb.position.y
				var p2 = aabb.position.y + aabb.size.y
				if p2 > max_y: max_y = p2
				if p1 < min_y: min_y = p1
		
		if max_y > min_y and (max_y - min_y) > 0.1:
			var h = max_y - min_y
			var s = 1.6 / h # نجعل طول المشاة حوالي 1.6 متر ليكونوا متناسقين
			ped.scale = Vector3(s, s, s)
			ped.position.y = 0.0 # تثبيت القدمين على الأرض مباشرة
		else:
			ped.scale = Vector3(0.01, 0.01, 0.01) # fallback
			
		# تشغيل أنيميشن المشي الخاص بالشخصية إن وجد ليكون طبيعياً
		var ap = _find_anim_player_in_node(ped)
		var played_own_walk = false
		if ap:
			var anims = ap.get_animation_list()
			var target_anim = ""
			for a in anims:
				var a_lower = a.to_lower()
				# نتأكد أن الأنيميشن هو بالفعل أنيميشن مشي وليس وضعية T-Pose افتراضية
				if "walk" in a_lower:
					target_anim = a
					break
			
			if target_anim != "":
				var anim = ap.get_animation(target_anim)
				if anim:
					anim.loop_mode = Animation.LOOP_LINEAR
				ap.play(target_anim)
				ap.speed_scale = randf_range(0.9, 1.2) # سرعة طبيعية للمشي
				played_own_walk = true
				
		if not played_own_walk:
			# البديل: تشغيل أنيميشن الجري كبديل بطيء
			var global = get_node_or_null("/root/Global")
			if global and global.has_method("apply_master_run_animation"):
				global.apply_master_run_animation(ped)
				# بعد تطبيق الأنيميشن الأساسي، نبحث عن AnimationPlayer مرة أخرى لتعديل سرعته
				var new_ap = _find_anim_player_in_node(ped)
				if new_ap:
					new_ap.speed_scale = randf_range(0.2, 0.35) # إبطاء الأنيميشن ليبدو كمشي طبيعي
				
		add_child(ped_container)

func _spawn_traffic():
	# 15% فرصة لتوليد سيارة في هذا الشارع عند البناء الأولي
	if randf() > 0.85 and car_scenes.size() > 0:
		var car_area = Area3D.new()
		car_area.add_to_group("chunk_dynamic")
		car_area.add_to_group("cars")
		
		# إخفاء السيارة وتعطيل تصادمها إذا كانت في المنطقة الآمنة (Safe Zone)
		if abs(position.z) < 100.0:
			car_area.hide()
			for node in car_area.get_children():
				if node is CollisionShape3D:
					node.set_deferred("disabled", true)
		
		var car_script = load("res://Scripts/Car.gd")
		if car_script:
			car_area.set_script(car_script)
			
		var lanes = [-6.4, 0.0, 6.4]
		var chosen_lane = lanes[randi() % lanes.size()]
		
		if chosen_lane > 0.0:
			car_area.move_direction = -1.0
			car_area.rot_offset = PI
			car_area.speed = 10.0
		else:
			car_area.move_direction = 1.0
			car_area.rot_offset = 0.0
			car_area.speed = 12.0
			
		car_area.position = Vector3(chosen_lane, 0.0, 0.0)
		if "lane_offset" in car_area:
			car_area.lane_offset = chosen_lane
		
		# حاوية لجميع أشكال السيارات المتوفرة (Multi-State Car Pool)
		var vis_container = Node3D.new()
		vis_container.name = "CarVisuals"
		
		# تحميل جميع أشكال السيارات بداخلها وإخفائها
		for scene in car_scenes:
			var car_mesh = scene.instantiate()
			# تكبير حجم السيارات لتكون واضحة وضخمة بالنسبة للشارع والذهب
			car_mesh.scale = Vector3(1.4, 1.4, 1.4) 
			# توجيه السيارة للأمام تماماً لكي لا تمشي بالخلف
			car_mesh.rotation_degrees.y = 0 
			car_mesh.hide()
			vis_container.add_child(car_mesh)
			
		# اختيار سيارة عشوائية لإظهارها
		if vis_container.get_child_count() > 0:
			var random_car = vis_container.get_child(randi() % vis_container.get_child_count())
			random_car.show()
			
		car_area.add_child(vis_container)
		
		# إضافة CollisionShape3D ضخم ومميت للسيارة
		var collision = CollisionShape3D.new()
		var box = BoxShape3D.new()
		# ضبط صندوق التصادم ليتناسب مع الحجم الجديد الأكبر للسيارات
		box.size = Vector3(2.5, 2.5, 5.0) 
		collision.shape = box
		collision.position = Vector3(0, 1.0, 0)
		collision.disabled = not car_area.visible # تعطيل التصادم إذا كانت السيارة في المنطقة الآمنة ومخفية
		car_area.add_child(collision)
		
		add_child(car_area)
		pooled_cars.append(car_area)

func _find_anim_player_in_node(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for child in node.get_children():
		var found = _find_anim_player_in_node(child)
		if found:
			return found
	return null
