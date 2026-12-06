extends Node3D

var road_straight = preload("res://Assets/City/road-straight.glb")
var road_barrier = preload("res://Assets/City/road-straight-barrier.glb")
var sign_prefab = preload("res://Assets/City/sign-highway-wide.glb")
var detail_awning = preload("res://Assets/City/detail-awning.glb")
var detail_parasol = preload("res://Assets/City/detail-parasol-a.glb")
var obstacle_scene = preload("res://Obstacle.tscn")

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

static var shared_shield_mesh: SphereMesh = null
static var shared_shield_mat: ShaderMaterial = null
static var shared_shield_core_mesh: SphereMesh = null
static var shared_shield_core_mat: StandardMaterial3D = null

static var shared_balloon_base_mesh: CylinderMesh = null
static var shared_balloon_base_mat: StandardMaterial3D = null
static var shared_balloon_ring_mesh: TorusMesh = null
static var shared_balloon_ring_mat: StandardMaterial3D = null
static var shared_balloon_particle_mesh: BoxMesh = null
static var shared_balloon_particle_mat: StandardMaterial3D = null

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

var chunk_lights = []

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
			
	# تجهيز المواد المشتركة (Shared Materials)ight:
	if road_straight:
		var r = road_straight.instantiate()
		r.rotation_degrees.y = 90
		r.scale.z = 5.5 #    !
		r.scale.x = 1.1
		_apply_asphalt_to_mesh(r, _get_asphalt_mat())
		add_child(r)
		
	# 2.    (Guardrails)  
	if road_barrier:
		var b = road_barrier.instantiate()
		b.rotation_degrees.y = 90
		b.scale.z = 5.5
		b.scale.x = 1.1
		add_child(b)
		
	# 3. أرضية صلبة لمنع السقوط
		var static_body = StaticBody3D.new()
		var coll_shape = CollisionShape3D.new()
		var box = BoxShape3D.new()
		
		# مطابقة طول القطعة 1.05م لمنع الفجوات
		box.size = Vector3(20.0, 10.0, 1.05)
		coll_shape.shape = box
		
		static_body.position = Vector3(0, -5.0, 0.0)
		static_body.add_child(coll_shape)
		add_child(static_body)
		
	# جدران خفية عملاقة لمنع اللاعب من السقوط خارج المدينة (حتى أثناء الطيران)
	var left_wall = StaticBody3D.new()
	var left_shape = CollisionShape3D.new()
	var wall_box = BoxShape3D.new()
	wall_box.size = Vector3(0.5, 100.0, 1.05) # ارتفاع 100 متر لمنع الخروج أثناء الطيران
	left_shape.shape = wall_box
	left_wall.position = Vector3(-3.1, 0, 0.0)
	left_wall.add_child(left_shape)
	add_child(left_wall)
	
	var right_wall = StaticBody3D.new()
	var right_shape = CollisionShape3D.new()
	right_shape.shape = wall_box
	right_wall.position = Vector3(3.1, 0, 0.0)
	right_wall.add_child(right_shape)
	add_child(right_wall)
		
	# --- Realistic Concrete Sidewalks ---
	var curb_mesh = BoxMesh.new()
	curb_mesh.size = Vector3(1.2, 0.25, 1.05) # مطابق لطول القطعة لمنع التداخل
	var curb_mat = StandardMaterial3D.new()
	curb_mat.albedo_color = Color(0.75, 0.75, 0.75) # Light grey concrete
	curb_mat.roughness = 0.95
	
	for side in [-1, 1]:
		var curb = MeshInstance3D.new()
		curb.mesh = curb_mesh
		curb.material_override = curb_mat
		curb.position = Vector3(side * 3.6, -0.05, 0) # Place at the edges of the road
		add_child(curb)
		
	# 4. بناء ناطحات السحاب على جانبي الطريق (مدينة عملاقة)
	if int(abs(position.z)) % 2 == 0:
		var building_left = _get_random_building().instantiate()
		var scale_left = randf_range(3.0, 5.5) # تكبير ناطحات السحاب لتكون عملاقة
		building_left.scale = Vector3(scale_left, scale_left, scale_left)
		building_left.position = Vector3(-13.0, -0.2, 0) # إبعادها بشكل كبير جداً (13 متراً) لكي يبدو الشارع واسعاً ومفتوحاً
		_apply_building_aesthetics(building_left)
		add_child(building_left)
		
		var building_right = _get_random_building().instantiate()
		var scale_right = randf_range(3.0, 5.5)
		building_right.scale = Vector3(scale_right, scale_right, scale_right)
		building_right.position = Vector3(13.0, -0.2, 0)
		building_right.rotation_degrees.y = 180
		_apply_building_aesthetics(building_right)
		add_child(building_right)
		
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
		
	#     
	if int(abs(position.z)) % 2 == 0:
		var tree_left = _create_procedural_tree()
		tree_left.position = Vector3(-7.2, -0.2, randf_range(-1.0, 1.0))
		add_child(tree_left)
		
		var tree_right = _create_procedural_tree()
		tree_right.position = Vector3(7.2, -0.2, randf_range(-1.0, 1.0))
		add_child(tree_right)
		
	#       
	if int(abs(position.z)) % 3 == 0 and detail_awning and detail_parasol:
		if randf() > 0.5:
			var side = 1 if randf() > 0.5 else -1
			var detail = detail_awning.instantiate() if randf() > 0.5 else detail_parasol.instantiate()
			#     
			detail.position = Vector3(side * 8.3, -0.2, randf_range(-0.5, 0.5))
			if side == 1:
				detail.rotation_degrees.y = -90 #     
			else:
				detail.rotation_degrees.y = 90
			#       
			detail.scale = Vector3(1.5, 1.5, 1.5)
			add_child(detail)
		
	# 5.    
	if abs(position.z) > 1.0 and int(abs(position.z)) % 10 == 0 and sign_prefab:
		var sign_board = sign_prefab.instantiate()
		#            
		sign_board.position = Vector3(-7.8, -0.2, 0)
		sign_board.rotation_degrees.y = 180 #  
		#      
		sign_board.scale = Vector3(3.5, 3.5, 3.5)
		add_child(sign_board)
		

	var ground = MeshInstance3D.new()
	if not shared_ground_mesh:
		shared_ground_mesh = PlaneMesh.new()
		shared_ground_mesh.size = Vector2(400.0, 1.0)
		shared_ground_mat = StandardMaterial3D.new()
		# تحويل العشب الأخضر القديم إلى رصيف خرساني داكن للمدينة
		shared_ground_mat.albedo_color = Color(0.12, 0.12, 0.15) # رمادي داكن يميل للزرقة
		shared_ground_mat.roughness = 0.95
	
	ground.mesh = shared_ground_mesh
	ground.material_override = shared_ground_mat
	ground.position = Vector3(0, -1.0, -0.5)
	add_child(ground)
	
	# 6. إضافة العناصر والعملات بشكل متزن
	_spawn_obstacles()
	if randf() > 0.7:
		_spawn_collectibles()
	if randf() > 0.8:
		_spawn_sky_coins()
		
	_spawn_pedestrians()
	_spawn_traffic()

func recycle() -> void:
	# ثبات من حديد 100%: لا نهدم ولا نبني أي شيء جديد أبداً! (True Zero-Allocation Pooling)
	# نقوم فقط بتغيير أماكن (Lanes) العناصر الحالية لتبدو وكأنها جديدة تماماً
	var lanes = [-2.2, 0.0, 2.2]
	
	for child in get_children():
		if child.is_in_group("chunk_dynamic"):
			# إعطاء مسار (Lane) عشوائي جديد للعنصر لكي يبدو الطريق مختلفاً
			var new_lane = lanes[randi() % lanes.size()]
			
			if child.is_in_group("pedestrians"):
				# المشاة يظهرون على الأرصفة العشوائية
				child.position.x = 8.2 if randf() > 0.5 else -8.2
			elif child.is_in_group("cars"):
				# إعداد السيارات لتمشي في اتجاهات طبيعية كمدينة حقيقية
				child.position.z = 0.0
				
				# السيارات على اليمين (2.2) تمشي للأمام (نفس اتجاه اللاعب) والسيارات على اليسار (-2.2) تمشي للخلف (عكس اللاعب)
				if new_lane > 0.0:
					child.move_direction = -1.0
					child.rot_offset = PI
					child.speed = randf_range(5.0, 10.0) # سرعة أبطأ من اللاعب ليتجاوزها
				else:
					child.move_direction = 1.0
					child.rot_offset = 0.0
					child.speed = randf_range(10.0, 18.0) # سيارات قادمة نحوه
					
				child.position.x = new_lane
				
				# حفظ مسار السيارة لكي تلتصق بالشارع
				if "lane_offset" in child:
					child.lane_offset = new_lane
				
				# تغيير موديل السيارة عشوائياً بدون تحميل جديد
				var vis_container = child.get_node_or_null("CarVisuals")
				if vis_container and vis_container.get_child_count() > 0:
					for v in vis_container.get_children():
						v.hide()
					var active_car = vis_container.get_child(randi() % vis_container.get_child_count())
					active_car.show()
			else:
				child.position.x = new_lane
			
			# إعادة إظهار العنصر
			if child.is_in_group("smart_collectible"):
				_randomize_smart_collectible(child)
			elif child.is_in_group("cars"):
				if abs(position.z) < 100.0: # Safe zone للمقاطع المعاد تدويرها في البداية
					child.hide()
				elif randf() > 0.85: # 15% فرصة للظهور
					child.show()
				else:
					child.hide()
			elif child.is_in_group("obstacles"):
				if abs(position.z) < 100.0:
					child.hide()
				elif randf() > 0.85: # 15% فرصة لظهور العقبة عند إعادة تدوير هذا المقطع
					child.show()
				else:
					child.hide()
			else:
				child.show()
			
			# إعادة تفعيل/تعطيل التصادم بناءً على حالة الظهور (visible) حتى لا يصطدم اللاعب بأشياء مخفية!
			for node in child.get_children():
				if node is CollisionShape3D:
					node.set_deferred("disabled", not child.visible)

func _spawn_obstacles():
	# Obstacle Spawning Logic
	chunks_since_last_obstacle += 1
		
	if randf() < 0.15 and obstacle_scene and chunks_since_last_obstacle > 12: # رفعنا النسبة قليلاً لتظهر لأنها الآن تعتمد على التدوير
		chunks_since_last_obstacle = 0
		var obs = obstacle_scene.instantiate()
		var lanes = [-2.2, 0.0, 2.2]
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
		obs.add_child(debug_mesh)
		
		obs.add_to_group("chunk_dynamic")
		obs.add_to_group("obstacles") # تمت الإضافة للتعرف عليها في إعادة التدوير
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
	# قاعدة معدنية
	if not shared_balloon_base_mesh:
		shared_balloon_base_mesh = CylinderMesh.new()
		shared_balloon_base_mesh.top_radius = 0.8
		shared_balloon_base_mesh.bottom_radius = 0.9
		shared_balloon_base_mesh.height = 0.2
		
		shared_balloon_base_mat = StandardMaterial3D.new()
		shared_balloon_base_mat.albedo_color = Color(0.1, 0.1, 0.15)
		
	var base_mesh_inst = MeshInstance3D.new()
	base_mesh_inst.mesh = shared_balloon_base_mesh
	base_mesh_inst.material_override = shared_balloon_base_mat
	base_mesh_inst.position = Vector3(0, -0.4, 0)
	balloon_vis.add_child(base_mesh_inst)
	
	var pad_light = OmniLight3D.new()
	pad_light.light_color = Color(0.0, 0.8, 1.0)
	pad_light.light_energy = 3.0
	pad_light.omni_range = 6.0
	pad_light.position = Vector3(0, 1.0, 0)
	balloon_vis.add_child(pad_light)
	
	# الحلقات الهولوغرامية
	if not shared_balloon_ring_mesh:
		shared_balloon_ring_mesh = TorusMesh.new()
		shared_balloon_ring_mesh.inner_radius = 0.7
		shared_balloon_ring_mesh.outer_radius = 0.8
		
		shared_balloon_ring_mat = StandardMaterial3D.new()
		shared_balloon_ring_mat.albedo_color = Color(0.0, 0.8, 1.0)
		shared_balloon_ring_mat.emission_enabled = true
		shared_balloon_ring_mat.emission = Color(0.0, 0.8, 1.0)
		shared_balloon_ring_mat.emission_energy_multiplier = 3.0

	for i in range(3):
		var ring_inst = MeshInstance3D.new()
		ring_inst.mesh = shared_balloon_ring_mesh
		ring_inst.material_override = shared_balloon_ring_mat
		ring_inst.position = Vector3(0, 0.2 + (i * 0.9), 0)
		balloon_vis.add_child(ring_inst)
		
	# جزيئات الطاقة
	if not shared_balloon_particle_mesh:
		shared_balloon_particle_mesh = BoxMesh.new()
		shared_balloon_particle_mesh.size = Vector3(0.05, 0.3, 0.05)
		
		shared_balloon_particle_mat = StandardMaterial3D.new()
		shared_balloon_particle_mat.albedo_color = Color(0.0, 0.8, 1.0)
		shared_balloon_particle_mat.emission_enabled = true
		shared_balloon_particle_mat.emission = Color(0.5, 1.0, 1.0)
		shared_balloon_particle_mat.emission_energy_multiplier = 4.0

	var beam_particles = CPUParticles3D.new()
	beam_particles.amount = 25
	beam_particles.lifetime = 1.2
	beam_particles.mesh = shared_balloon_particle_mesh
	beam_particles.material_override = shared_balloon_particle_mat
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
	if not shared_shield_mesh:
		shared_shield_mesh = SphereMesh.new()
		shared_shield_mesh.radius = 0.7 # حجم كبير ومميز
		shared_shield_mesh.height = 1.4
		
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
		shared_shield_mat = ShaderMaterial.new()
		shared_shield_mat.shader = s_shader

	var s_mesh_inst = MeshInstance3D.new()
	s_mesh_inst.mesh = shared_shield_mesh
	s_mesh_inst.material_override = shared_shield_mat
	shield_vis.add_child(s_mesh_inst)
	
	# النواة الداخلية المضيئة (Core)
	if not shared_shield_core_mesh:
		shared_shield_core_mesh = SphereMesh.new()
		shared_shield_core_mesh.radius = 0.35
		shared_shield_core_mesh.height = 0.7
		
		shared_shield_core_mat = StandardMaterial3D.new()
		shared_shield_core_mat.albedo_color = Color(1.0, 1.0, 1.0)
		shared_shield_core_mat.emission_enabled = true
		shared_shield_core_mat.emission = Color(0.2, 1.0, 0.9)
		shared_shield_core_mat.emission_energy_multiplier = 4.0

	var core_mesh_inst = MeshInstance3D.new()
	core_mesh_inst.mesh = shared_shield_core_mesh
	core_mesh_inst.material_override = shared_shield_core_mat
	shield_vis.add_child(core_mesh_inst)
	
	collectible.add_child(shield_vis)
	
	# 4. العملة (Coin)
	var coin_vis = Node3D.new()
	var sprite = Sprite3D.new()
	sprite.texture = shared_coin_tex
	sprite.pixel_size = 0.0012 # تكبير حجم العملة لتكون أوضح للرؤية
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	coin_vis.add_child(sprite)
	collectible.add_child(coin_vis)
	
	# ربط السكربت وتمرير الأشكال بأمان
	var col_script = load("res://Scripts/Collectible.gd")
	if col_script:
		collectible.set_script(col_script)
		collectible.set("visuals", {
			"balloon": balloon_vis,
			"magnet": magnet_vis,
			"shield": shield_vis,
			"coin": coin_vis
		})
		
	# إعطاء نوع عشوائي مبدئي
	_randomize_smart_collectible(collectible)
	add_child(collectible)

func _randomize_smart_collectible(collectible: Node3D):
	# 30% فرصة لعدم وجود شيء في الشارع
	if randf() > 0.7:
		collectible.hide()
		return
		
	collectible.show()
	var lanes = [-2.2, 0.0, 2.2]
	collectible.position = Vector3(lanes[randi() % lanes.size()], 0.5, 0)
	
	var rand_val = randf()
	var new_type = "coin"
	if rand_val > 0.97: new_type = "balloon" # 3% نسبة ظهور المنطاد ليظهر بشكل أكثر وضوحاً
	elif rand_val > 0.94: new_type = "magnet" # 3% للمغناطيس
	elif rand_val > 0.91: new_type = "shield" # 3% للدرع (تم تقليلها لتكون نادرة ومميزة)
	
	if collectible.get_script() != null:
		collectible.call("set_item_type", new_type)

func _spawn_sky_coins():
	# 70% فرصة لظهور عملات في السماء في هذا الجزء من المدينة
	if randf() > 0.3:
		var lanes = [-2.2, 0.0, 2.2]
		var lane_x = lanes[randi() % lanes.size()]
		
		# 3% فرصة لظهور مغناطيس في السماء بدلاً من إحدى العملات لكي يكون نادراً كما طلبت
		var spawn_sky_magnet = (randf() > 0.97) 
		var magnet_index = randi() % 5 if spawn_sky_magnet else -1
		
		# توليد صف من 5 عناصر خلف بعضها في الجو
		for i in range(5):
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
				
				# استخدام صورة المغناطيس المحملة مسبقاً عبر preload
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
				var sprite = Sprite3D.new()
				sprite.texture = shared_coin_tex
				sprite.pixel_size = 0.0012 # تكبير حجم العملة لتكون أوضح للرؤية
				sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				item.add_child(sprite)
			
			# رفع العناصر لارتفاع 15 متر في السماء وتوزيعها على محور Z
			item.position = Vector3(lane_x, 15.0, -i * 2.0)
			
			var col_script = load("res://Scripts/Collectible.gd")
			if col_script:
				item.set_script(col_script)
				
			add_child(item)


func _create_procedural_tree() -> Node3D:
	var tree_root = Node3D.new()
	
	# 	# 
	var trunk = MeshInstance3D.new()
	if not shared_trunk_mesh:
		shared_trunk_mesh = CylinderMesh.new()
		shared_trunk_mesh.top_radius = 0.05
		shared_trunk_mesh.bottom_radius = 0.08
		shared_trunk_mesh.height = 0.5
		shared_trunk_mat = StandardMaterial3D.new()
		shared_trunk_mat.albedo_color = Color(0.4, 0.25, 0.1)
	
	trunk.mesh = shared_trunk_mesh
	trunk.material_override = shared_trunk_mat
	trunk.position = Vector3(0, 0.25, 0)
	tree_root.add_child(trunk)
	
	var is_pine = randf() > 0.5
	var leaves = MeshInstance3D.new()
	var leaves_mat = StandardMaterial3D.new()
	
	if is_pine:
		if not shared_pine_mesh:
			shared_pine_mesh = CylinderMesh.new()
			shared_pine_mesh.top_radius = 0.0
			shared_pine_mesh.bottom_radius = 0.4
			shared_pine_mesh.height = 1.0
			shared_pine_mesh.radial_segments = 6
		leaves.mesh = shared_pine_mesh
		leaves_mat.albedo_color = Color(0.15, 0.45, 0.15) if randf() > 0.5 else Color(0.1, 0.35, 0.1)
		leaves.position = Vector3(0, 0.8, 0)
	else:
		if not shared_round_mesh:
			shared_round_mesh = SphereMesh.new()
			shared_round_mesh.radius = 0.35
			shared_round_mesh.height = 0.7
			shared_round_mesh.radial_segments = 6
			shared_round_mesh.rings = 4
		var colors = [Color(0.8, 0.7, 0.1), Color(0.8, 0.5, 0.1), Color(0.3, 0.6, 0.2)]
		leaves_mat.albedo_color = colors[randi() % colors.size()]
		leaves.mesh = shared_round_mesh
		leaves.position = Vector3(0, 0.7, 0)
		
	leaves.material_override = leaves_mat
	tree_root.add_child(leaves)
	
	#       (       )
	var s = randf_range(1.5, 2.5)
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
	# استخدام نظام (Cache) لتخزين المباني في الذاكرة لتجنب قراءتها من القرص الصلب في كل مرة وإيقاف التهنيج
	var path = ""
	# 70% فرصة لظهور ناطحات سحاب شاهقة، و 30% مباني عادية متنوعة
	if randf() < 0.7:
		var sky_letters = ["a", "b", "c", "d", "e"]
		var random_sky = sky_letters[randi() % sky_letters.size()]
		path = "res://Assets/City/building-skyscraper-" + random_sky + ".glb"
	else:
		var building_letters = ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m", "n"]
		var random_letter = building_letters[randi() % building_letters.size()]
		path = "res://Assets/City/building-" + random_letter + ".glb"
		
	if not building_cache.has(path):
		building_cache[path] = load(path)
	return building_cache[path]

static var shader_mats = {}

func _get_custom_shader_mat(orig_mat: StandardMaterial3D) -> ShaderMaterial:
	if shader_mats.has(orig_mat):
		return shader_mats[orig_mat]
		
	var mat = ShaderMaterial.new()
	mat.shader = load("res://Assets/City/building_shader.gdshader")
	if orig_mat.albedo_texture:
		mat.set_shader_parameter("texture_albedo", orig_mat.albedo_texture)
	mat.set_shader_parameter("albedo", orig_mat.albedo_color)
	mat.set_shader_parameter("use_vertex_color", orig_mat.vertex_color_use_as_albedo)
	
	shader_mats[orig_mat] = mat
	return mat

func _apply_building_aesthetics(building: Node3D) -> void:
	# توليد لون عشوائي متناسق لجدران المبنى
	var tint_colors = [
		Color(1.0, 1.0, 1.0), # أصلي
		Color(0.85, 0.85, 0.9), # رمادي مزرق
		Color(0.9, 0.85, 0.8), # بيج
		Color(0.7, 0.75, 0.8), # أزرق داكن باهت
		Color(0.95, 0.9, 0.95) # وردي باهت جداً (Synthwave)
	]
	var random_tint = tint_colors[randi() % tint_colors.size()]
	_apply_material_recursive(building, random_tint)

func _apply_material_recursive(node: Node, tint: Color) -> void:
	if node is MeshInstance3D:
		var m = node.mesh
		if m:
			for i in range(m.get_surface_count()):
				var orig_mat = m.surface_get_material(i)
				if orig_mat == null:
					orig_mat = node.get_surface_override_material(i)
				if orig_mat and orig_mat is StandardMaterial3D:
					var new_mat = _get_custom_shader_mat(orig_mat)
					node.set_surface_override_material(i, new_mat)
					node.set_instance_shader_parameter("wall_tint", tint)
		
	for child in node.get_children():
		_apply_material_recursive(child, tint)

static var asphalt_mat: ShaderMaterial = null

func _get_asphalt_mat() -> ShaderMaterial:
	if asphalt_mat != null:
		return asphalt_mat
		
	var shader = Shader.new()
	shader.code = """
	shader_type spatial;
	
	uniform vec3 asphalt_color : source_color = vec3(0.4, 0.42, 0.45); // Cooler grey to counteract warm light
	uniform vec3 crack_color : source_color = vec3(0.05, 0.05, 0.05); // Very dark cracks
	uniform vec3 line_color : source_color = vec3(0.9, 0.7, 0.05); // Bright yellow
	uniform vec3 edge_line_color : source_color = vec3(0.85, 0.85, 0.85); // White edge lines
	
	// Stable Hash function
	float hash(vec2 p) {
		vec3 p3  = fract(vec3(p.xyx) * .1031);
		p3 += dot(p3, p3.yzx + 33.33);
		return fract((p3.x + p3.y) * p3.z);
	}
	
	float noise(vec2 p) {
		vec2 i = floor(p);
		vec2 f = fract(p);
		f = f * f * (3.0 - 2.0 * f);
		return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
				   mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
	}
	
	float fbm(vec2 p) {
		float value = 0.0;
		float amplitude = 0.5;
		for(int i = 0; i < 4; i++) {
			value += noise(p) * amplitude;
			p *= 2.0;
			amplitude *= 0.5;
		}
		return value;
	}
	
	varying vec3 world_pos;
	void vertex() {
		world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	}
	
	void fragment() {
		vec2 uv = mod(world_pos.xz, 1000.0);
		
		// 1. Asphalt base texture
		float rough = fbm(uv * 12.0);
		vec3 base = mix(asphalt_color * 0.8, asphalt_color * 1.2, rough);
		
		// 2. Realistic Cracks (Thicker and darker)
		float n = fbm(uv * 1.5); 
		float ridge = abs(n - 0.5) * 2.0; 
		float cracks = smoothstep(0.12, 0.0, ridge); // Thicker cracks
		
		float crack_mask = fbm(uv * 1.0 + vec2(42.0));
		cracks *= smoothstep(0.3, 0.6, crack_mask); // Show cracks in patches
		
		vec3 final_color = mix(base, crack_color, cracks);
		
		// 3. Lines
		float center_dist = abs(world_pos.x);
		
		// Thin double yellow lines in center
		float yellow_line = step(0.04, center_dist) - step(0.12, center_dist);
		final_color = mix(final_color, line_color, yellow_line);
		
		// Solid white lines at the edges of the road
		float edge_line = step(2.6, center_dist) - step(2.7, center_dist);
		final_color = mix(final_color, edge_line_color, edge_line);
		
		ALBEDO = final_color;
		ROUGHNESS = 0.95;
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
		
		var car_script = load("res://Scripts/Car.gd")
		if car_script:
			car_area.set_script(car_script)
			
		var lanes = [-2.2, 0.0, 2.2]
		var chosen_lane = lanes[randi() % lanes.size()]
		
		if chosen_lane > 0.0:
			car_area.move_direction = -1.0
			car_area.rot_offset = PI
			car_area.speed = randf_range(5.0, 10.0)
		else:
			car_area.move_direction = 1.0
			car_area.rot_offset = 0.0
			car_area.speed = randf_range(10.0, 18.0)
			
		car_area.position = Vector3(chosen_lane, 0.0, 0.0)
		if "lane_offset" in car_area:
			car_area.lane_offset = chosen_lane
		
		# حاوية لجميع أشكال السيارات المتوفرة (Multi-State Car Pool)
		var vis_container = Node3D.new()
		vis_container.name = "CarVisuals"
		
		# تحميل جميع أشكال السيارات بداخلها وإخفائها
		for scene in car_scenes:
			var car_mesh = scene.instantiate()
			# حجم السيارات كان كبيراً بـ 1.2 وصغيراً بـ 0.35، لذا 0.75 سيكون ممتازاً
			car_mesh.scale = Vector3(0.75, 0.75, 0.75) 
			# توجيه السيارة للأمام تماماً لكي لا تمشي بالخلف
			car_mesh.rotation_degrees.y = 0 
			car_mesh.hide()
			vis_container.add_child(car_mesh)
			
		# اختيار سيارة عشوائية لإظهارها
		if vis_container.get_child_count() > 0:
			var random_car = vis_container.get_child(randi() % vis_container.get_child_count())
			random_car.show()
			
		car_area.add_child(vis_container)
		
		# إضافة CollisionShape3D دقيق ومناسب لحجم السيارة الحقيقي
		var collision = CollisionShape3D.new()
		var box = BoxShape3D.new()
		# تصغير عرض التصادم من 2.0 إلى 1.0 ليتيح للاعب المرور بجانبها بأمان
		box.size = Vector3(1.0, 1.5, 3.5) 
		collision.shape = box
		collision.position = Vector3(0, 0.75, 0)
		car_area.add_child(collision)
		
		# إضافة صوت محرك السيارة 3D
		var car_audio = AudioStreamPlayer3D.new()
		var stream_audio = load("res://Assets/Audio/car.mp3")
		if stream_audio and "loop" in stream_audio:
			stream_audio.loop = true # جعل الصوت يتكرر باستمرار (Loop)
		car_audio.stream = stream_audio
		car_audio.autoplay = true
		car_audio.max_distance = 60.0 # سماع السيارة من مسافة بعيدة نسبياً
		car_audio.unit_size = 5.0 # قوة الصوت
		car_area.add_child(car_audio)
		
		# إخفاء السيارة وتعطيل اصطدامها إذا كانت قريبة جداً من البداية (Safe Zone)
		if abs(position.z) < 100.0:
			car_area.hide()
			collision.set_deferred("disabled", true)
			
		add_child(car_area)

func _find_anim_player_in_node(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for child in node.get_children():
		var found = _find_anim_player_in_node(child)
		if found:
			return found
	return null


