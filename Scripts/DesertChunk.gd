extends Node3D

var road_straight_asset = preload("res://Assets/City/road-straight.glb")
var road_barrier = preload("res://Assets/Desert/barrierRed.glb")
var tent_scene = preload("res://Assets/Desert/tent.glb")
var grandstand_scene = preload("res://Assets/Desert/grandStand.glb")
var tree_scene = preload("res://Assets/Desert/treeLarge.glb")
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

var ramp_spawned_lane: float = -100.0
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

# Procedural Desert Caching
static var cactus_mat: StandardMaterial3D = null
static var cactus_mesh: CapsuleMesh = null
static var rock_mat: StandardMaterial3D = null
static var rock_mesh: SphereMesh = null
static var dune_mesh: SphereMesh = null
static var dune_mat: StandardMaterial3D = null

# Obstacle Caching
static var barrel_mat: StandardMaterial3D = null
static var barrel_mesh: CylinderMesh = null
static var tumbleweed_mat: StandardMaterial3D = null
static var tumbleweed_mesh: SphereMesh = null
static var sand_mound_mesh: SphereMesh = null

var chunk_lights = []

func _ready() -> void:
	if cactus_mat == null:
		cactus_mat = StandardMaterial3D.new()
		cactus_mat.albedo_color = Color(0.2, 0.5, 0.15)
		cactus_mat.roughness = 0.95
		cactus_mat.emission_enabled = true
		cactus_mat.emission = Color(0.05, 0.1, 0.05) # إشعاع خفيف ليلاً
		
		cactus_mesh = CapsuleMesh.new()
		cactus_mesh.radius = 0.3
		cactus_mesh.height = 1.8
		
		rock_mat = StandardMaterial3D.new()
		rock_mat.albedo_color = Color(0.65, 0.55, 0.45)
		rock_mat.roughness = 1.0
		rock_mat.emission_enabled = true
		rock_mat.emission = Color(0.05, 0.05, 0.05)
		
		rock_mesh = SphereMesh.new()
		rock_mesh.radius = 1.0
		rock_mesh.height = 1.0
		rock_mesh.radial_segments = 8
		rock_mesh.rings = 6
		
		dune_mat = StandardMaterial3D.new()
		dune_mat.albedo_color = Color(0.95, 0.8, 0.5)
		dune_mat.roughness = 1.0
		
		dune_mesh = SphereMesh.new()
		dune_mesh.radius = 2.0
		dune_mesh.height = 1.0
		
	# إضافة فلتر غبار رملي جذاب في الجو (Sandstorm / Dust Particles)
	if abs(position.z) == 0.0:
		var dust = CPUParticles3D.new()
		dust.amount = 150
		dust.lifetime = 4.0
		dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		dust.emission_box_extents = Vector3(40.0, 10.0, 40.0)
		dust.direction = Vector3(-1.0, 0.0, -0.2) # رياح تهب جانبياً
		dust.spread = 15.0
		dust.initial_velocity_min = 5.0
		dust.initial_velocity_max = 12.0
		var dust_mesh = QuadMesh.new()
		dust_mesh.size = Vector2(0.3, 0.3)
		var dust_mat = StandardMaterial3D.new()
		dust_mat.albedo_color = Color(1.0, 0.85, 0.6, 0.3) # لون رملي شفاف
		dust_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dust_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		dust_mesh.material = dust_mat
		dust.mesh = dust_mesh
		dust.position = Vector3(0, 5.0, 0)
		add_child(dust)
		
		var sun = DirectionalLight3D.new()
		sun.light_color = Color(1.0, 0.75, 0.4) # شمس صحراوية دافئة
		sun.light_energy = 1.2
		sun.rotation_degrees = Vector3(-35, 120, 0)
		sun.shadow_enabled = true
		add_child(sun)

	# Load pedestrian scenes if not loaded
	if pedestrian_scenes.size() == 0:
		for path in pedestrian_paths:
			var scene = load(path)
			if scene: pedestrian_scenes.append(scene)
			
	if car_scenes.size() == 0:
		for path in car_paths:
			var scene = load(path)
			if scene: car_scenes.append(scene)
			
	# إنشاء الشارع الرملي (Sand Track) بدلاً من الأسفلت
	var sand_track = MeshInstance3D.new()
	var track_mesh = PlaneMesh.new()
	track_mesh.size = Vector2(20.0, 1.05) # مطابق لطول القطعة 1.0م مع تداخل طفيف 5سم لمنع الفواصل
	# تم إزالة subdivide_width و subdivide_depth لأن الشادر لا يستخدم تعديل الرؤوس (Vertex Displacement)
	# وهذا يوفر عشرات الآلاف من المضلعات (Polygons) التي كانت تسبب التقطيع
	sand_track.mesh = track_mesh
	sand_track.position = Vector3(0, 0, 0)
	sand_track.material_override = _get_sand_track_mat()
	add_child(sand_track)
		
	# حواجز رملية (Sand Berms) بدلاً من الحواجز الخرسانية
	for side in [-1, 1]:
		var berm = MeshInstance3D.new()
		var berm_mesh = CylinderMesh.new()
		berm_mesh.top_radius = 0.6
		berm_mesh.bottom_radius = 1.2
		berm_mesh.height = 1.05
		berm_mesh.radial_segments = 8
		berm.mesh = berm_mesh
		berm.material_override = _get_sand_track_mat() # نستخدم نفس لون الطريق لتناغم الرمال
		# وضع الحاجز على حافة الطريق الواسع
		berm.position = Vector3(side * 10.0, -0.6, 0)
		berm.rotation_degrees.x = 90 # ليكون ممتداً على طول الطريق
		# إضافة بعض العشوائية في شكل الحاجز الرملي
		berm.scale = Vector3(1.0, 1.0, randf_range(0.8, 1.2))
		add_child(berm)
		
	# Floor Collision (توسيع التصادم ليناسب الطريق العريض)
	var static_body = StaticBody3D.new()
	var coll_shape = CollisionShape3D.new()
	var box = BoxShape3D.new()
	box.size = Vector3(20.0, 10.0, 1.05)
	coll_shape.shape = box
	static_body.position = Vector3(0, -5.0, 0.0)
	static_body.add_child(coll_shape)
	add_child(static_body)
	
	# Invisible walls to prevent player from falling off
	var wall_box = BoxShape3D.new()
	wall_box.size = Vector3(0.5, 100.0, 1.05)
	
	var left_wall = StaticBody3D.new()
	var left_shape = CollisionShape3D.new()
	left_shape.shape = wall_box
	left_wall.position = Vector3(-9.5, 0, 0.0) # توسيع الجدران لتكون خارج نطاق المسارات الثلاثة
	left_wall.add_child(left_shape)
	add_child(left_wall)
	
	var right_wall = StaticBody3D.new()
	var right_shape = CollisionShape3D.new()
	right_shape.shape = wall_box
	right_wall.position = Vector3(9.5, 0, 0.0)
	right_wall.add_child(right_shape)
	add_child(right_wall)
		
	# --- Desert Scenery (Aesthetic & Procedural) ---
	# تم ربط ظهور المناظر بموقع المقطع (كل 15 متر) لتفادي إنشاء آلاف المجسمات المتداخلة في المتر الواحد!
	if int(abs(position.z)) % 15 == 0:
		for side in [-1, 1]:
			# 1. Procedural Sand Dunes (الكثبان الرملية العشوائية الناعمة)
			if randf() > 0.2:
				var dune = _create_sand_dune()
				# Move them far away so they don't cover the road!
				dune.position = Vector3(side * (20.0 + randf() * 15.0), -1.5, randf_range(-10.0, 10.0))
				add_child(dune)
				
			# 2. Scattered Rocks (صخور صحراوية متناثرة)
			if randf() > 0.5: 
				for i in range(randi() % 2 + 1): # صخرة أو صخرتين كحد أقصى
					var rock = _create_procedural_rock()
					rock.position = Vector3(side * (16.0 + randf() * 15.0), -0.5, randf_range(-10.0, 10.0))
					add_child(rock)
					
			# 3. Procedural Cacti (نبات الصبار)
			if randf() > 0.4: 
				var cactus = _create_procedural_cactus()
				cactus.position = Vector3(side * (7.0 + randf() * 15.0), -0.5, randf_range(-10.0, 10.0))
				cactus.rotation_degrees.y = randf() * 360
				add_child(cactus)
					
			# 4. Desert Trees (أشجار واحة نخيل)
			if randf() > 0.6: 
				var tr = _create_procedural_palm_tree()
				# إبعاد النخل قليلاً عن الطريق لتوسيع الرؤية
				tr.position = Vector3(side * (25.0 + randf() * 15.0), 0, randf_range(-8, 8))
				add_child(tr)
			

	var ground = MeshInstance3D.new()
	if not shared_ground_mesh:
		shared_ground_mesh = PlaneMesh.new()
		shared_ground_mesh.size = Vector2(200.0, 1.05) # يغطي عرض المشهد مع طول 1.05م يطابق القطعة دون تداخل ضخم
		shared_ground_mat = StandardMaterial3D.new()
		# رمال الصحراء الذهبية
		shared_ground_mat.albedo_color = Color(0.9, 0.75, 0.45) 
		shared_ground_mat.roughness = 1.0
	
	ground.mesh = shared_ground_mesh
	ground.material_override = shared_ground_mat
	ground.position = Vector3(0, -1.0, 0.0)
	add_child(ground)
	
	# 6. إضافة العناصر والعملات بشكل متزن
	_spawn_obstacles()
	if randf() > 0.7:
		_spawn_collectibles()
	if randf() > 0.6:
		_spawn_ground_coins()
	if randf() > 0.8:
		_spawn_sky_coins()
		
	_spawn_pedestrians()
	_spawn_traffic()

func recycle() -> void:
	# تدوير حر بنسبة 100%: لن يتم إنشاء أي كائن جديد أثناء اللعب! (True Zero-Allocation Pooling)
	# يتم نقل المقطع للخلف (Lanes) وتغيير إعداداته لتبدو كبيئة جديدة تماماً
	var lanes = [-6.4, 0.0, 6.4]
	
	var sky_coins_lane = lanes[randi() % lanes.size()]
	var sky_coins_visible = randf() > 0.3
	var ground_coins_lane = lanes[randi() % lanes.size()]
	var ground_coins_visible = randf() > 0.4
	
	for child in get_children():
		if child.is_in_group("chunk_dynamic"):
			# إعطاء مسار (Lane) عشوائي جديد للعنصر لكي يبدو الطريق مختلفاً
			var new_lane = lanes[randi() % lanes.size()]
			
			if child.is_in_group("pedestrians"):
				# المشاة يظهرون على الأرصفة العشوائية
				child.position.x = 8.2 if randf() > 0.5 else -8.2
			elif child.is_in_group("cars"):
				# تغيير موديل السيارة عشوائياً بدون تحميل جديد
				var vis_container = child.get_node_or_null("CarVisuals")
				if vis_container and vis_container.get_child_count() > 0:
					for v in vis_container.get_children():
						v.hide()
					var active_car = vis_container.get_child(randi() % vis_container.get_child_count())
					active_car.show()
			elif not child.is_in_group("sky_coins"):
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
				
				# وضع السيارة في منتصف القطعة وضبط حركتها
				child.position = Vector3(new_lane, 0.0, 0.0)
				if new_lane > 0.0:
					child.move_direction = -1.0
					child.rot_offset = PI
					child.speed = 10.0
				else:
					child.move_direction = 1.0
					child.rot_offset = 0.0
					child.speed = 12.0
				child.position.x = new_lane
				if "lane_offset" in child:
					child.lane_offset = new_lane
			elif child.is_in_group("ramps"):
				if abs(position.z) < 100.0:
					child.hide()
				elif randf() > 0.3: # 70% فرصة لظهور الكوبري في الدورة الجديدة
					child.show()
					# استعادة أماكن الذهب على الكوبري وإظهاره من جديد
					for subchild in child.get_children():
						if subchild is Area3D and subchild.is_in_group("ramp_coins"):
							subchild.show()
							if subchild.has_meta("original_x"): subchild.position.x = subchild.get_meta("original_x")
							if subchild.has_meta("original_y"): subchild.position.y = subchild.get_meta("original_y")
							if subchild.has_meta("original_z"): subchild.position.z = subchild.get_meta("original_z")
				else:
					child.hide()
			elif child.is_in_group("obstacles"):
				if abs(position.z) < 100.0:
					child.hide()
				elif randf() > 0.3: # 70% فرصة لظهور العقبة عند إعادة تدوير هذا المقطع
					child.show()
				else:
					child.hide()
			elif child.is_in_group("sky_coins"):
				child.position.x = sky_coins_lane
				if child.has_meta("original_y"):
					child.position.y = child.get_meta("original_y")
				if child.has_meta("original_z"):
					child.position.z = child.get_meta("original_z")
				
				if sky_coins_visible:
					child.show()
				else:
					child.hide()
			elif child.is_in_group("ground_coins"):
				child.position.x = ground_coins_lane
				if child.has_meta("original_y"):
					child.position.y = child.get_meta("original_y")
				if child.has_meta("original_z"):
					child.position.z = child.get_meta("original_z")
					
				if ground_coins_visible:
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
		var lanes = [-6.4, 0.0, 6.4]
		var chosen_lane = lanes[randi() % lanes.size()]
		
		# 50% chance to spawn a massive ramp bridge instead of a deadly obstacle
		if randf() < 0.5:
			var ramp = _create_procedural_ramp()
			ramp.position = Vector3(chosen_lane, 0, 0)
			ramp_spawned_lane = chosen_lane
			
			if abs(position.z) < 100.0:
				ramp.hide()
				for node in ramp.get_children():
					if node is CollisionShape3D:
						node.set_deferred("disabled", true)
			
			add_child(ramp)
			return # لا نولد عقبة مميتة في هذا المقطع
			
		var obs = obstacle_scene.instantiate()
		obs.position = Vector3(chosen_lane, 0, 0)
		
		# إخفاء العقبة وتعطيل اصطدامها إذا كانت قريبة جداً من البداية (Safe Zone)
		if abs(position.z) < 100.0:
			obs.hide()
			for node in obs.get_children():
				if node is CollisionShape3D:
					node.set_deferred("disabled", true)
		
		# Procedural Desert Obstacles (Highly Optimized with Caching)
		var debug_mesh = Node3D.new()
		
		# 0. Initialize shared resources ONLY ONCE to prevent GC stuttering
		if barrel_mat == null:
			barrel_mat = StandardMaterial3D.new()
			barrel_mat.albedo_color = Color(0.9, 0.2, 0.1) # Bright Hazard Red/Orange
			barrel_mat.metallic = 0.6
			barrel_mat.roughness = 0.4
			barrel_mat.emission_enabled = true
			barrel_mat.emission = Color(0.3, 0.05, 0.0) # Slight red glow
			
			barrel_mesh = CylinderMesh.new()
			barrel_mesh.top_radius = 0.5 # أصلحنا الحجم ليكون أوضح
			barrel_mesh.bottom_radius = 0.5
			barrel_mesh.height = 1.0
			
			tumbleweed_mat = StandardMaterial3D.new()
			tumbleweed_mat.albedo_color = Color(1.0, 0.8, 0.2) # Bright Yellow
			tumbleweed_mat.roughness = 1.0
			tumbleweed_mat.emission_enabled = true
			tumbleweed_mat.emission = Color(0.2, 0.15, 0.0) # Slight glow to stand out
			
			tumbleweed_mesh = SphereMesh.new()
			tumbleweed_mesh.radius = 0.6 # تكبير الحجم
			tumbleweed_mesh.height = 1.2
			tumbleweed_mesh.radial_segments = 8
			tumbleweed_mesh.rings = 6
			
			sand_mound_mesh = SphereMesh.new()
			sand_mound_mesh.radius = 0.8
			sand_mound_mesh.height = 0.5

		
		# Choose randomly between 3 desert obstacle types:
		var obstacle_type = randi() % 3
		
		if obstacle_type == 0:
			# 1. Rusty Barrels
			for i in range(3):
				var barrel = MeshInstance3D.new()
				barrel.mesh = barrel_mesh
				barrel.material_override = barrel_mat
				# وضع البراميل بالعرض (أفقياً)
				barrel.rotation_degrees = Vector3(90, randf_range(-5, 5), 0)
				
				# ترتيبها على شكل هرمي
				if i == 0:
					barrel.position = Vector3(-0.5, 0.5, randf_range(-0.1, 0.1))
				elif i == 1:
					barrel.position = Vector3(0.5, 0.5, randf_range(-0.1, 0.1))
				else:
					barrel.position = Vector3(0, 1.35, randf_range(-0.1, 0.1))
					
				debug_mesh.add_child(barrel)
				
		elif obstacle_type == 1:
			# 2. Tumbleweed (Rolling dry bush)
			var tumbleweed = MeshInstance3D.new()
			tumbleweed.mesh = tumbleweed_mesh
			tumbleweed.material_override = tumbleweed_mat
			tumbleweed.position.y = 0.4
			# Random spiky branches sticking out
			for i in range(5):
				var branch = MeshInstance3D.new()
				branch.mesh = barrel_mesh # reuse cylinder shape but scale it
				branch.material_override = tumbleweed_mat
				branch.scale = Vector3(0.1, 1.2, 0.1)
				branch.rotation_degrees = Vector3(randf_range(0, 360), randf_range(0, 360), randf_range(0, 360))
				tumbleweed.add_child(branch)
			debug_mesh.add_child(tumbleweed)
			
		else:
			# 3. Sand Mound with rocks
			var mound = MeshInstance3D.new()
			mound.mesh = sand_mound_mesh
			mound.material_override = shared_ground_mat
			mound.position.y = 0.1
			mound.scale = Vector3(2.0, 1.0, 1.0)
			
			# Add a few rocks on top
			for i in range(2):
				var rock = MeshInstance3D.new()
				rock.mesh = tumbleweed_mesh # reuse sphere shape
				rock.material_override = barrel_mat
				rock.scale = Vector3(0.4, 0.4, 0.4)
				rock.position = Vector3(randf_range(-0.3, 0.3), 0.2, randf_range(-0.3, 0.3))
				mound.add_child(rock)
				
			debug_mesh.add_child(mound)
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
	sprite.pixel_size = 0.003 # تكبير حجم العملة لتكون أوضح للرؤية
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	coin_vis.add_child(sprite)
	collectible.add_child(coin_vis)
	
	var speed_vis = Node3D.new()
	var speed_mesh = SphereMesh.new()
	speed_mesh.radius = 0.4
	speed_mesh.height = 0.8
	var speed_mat = StandardMaterial3D.new()
	speed_mat.albedo_color = Color(1.0, 0.3, 0.0) # برتقالي ناري
	speed_mat.emission_enabled = true
	speed_mat.emission = Color(1.0, 0.5, 0.0)
	speed_mat.emission_energy_multiplier = 3.0
	var speed_inst = MeshInstance3D.new()
	speed_inst.mesh = speed_mesh
	speed_inst.material_override = speed_mat
	speed_vis.add_child(speed_inst)
	collectible.add_child(speed_vis)
	
	# ربط السكربت وتمرير الأشكال بأمان
	var col_script = load("res://Scripts/Collectible.gd")
	if col_script:
		collectible.set_script(col_script)
		collectible.set("visuals", {
			"balloon": balloon_vis,
			"magnet": magnet_vis,
			"shield": shield_vis,
			"coin": coin_vis,
			"speed": speed_vis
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
	var lanes = [-6.4, 0.0, 6.4]
	collectible.position = Vector3(lanes[randi() % lanes.size()], 0.5, 0)
	
	var rand_val = randf()
	var new_type = "coin"
	if rand_val > 0.96: new_type = "balloon" # 4%
	elif rand_val > 0.92: new_type = "magnet" # 4%
	elif rand_val > 0.88: new_type = "shield" # 4%
	elif rand_val > 0.84: new_type = "speed" # 4%
	
	if collectible.get_script() != null:
		collectible.call("set_item_type", new_type)

func _spawn_ground_coins():
	var lanes = [-6.4, 0.0, 6.4]
	var lane_x = lanes[randi() % lanes.size()]
	# 2% فرصة فقط لوجود مغناطيس داخل الطابور الأرضي لكي يظل نادراً ومميزاً
	var spawn_ground_magnet = (randf() > 0.98)
	var magnet_index = 0 if spawn_ground_magnet else -1
	
	# توليد عملة واحدة على الأرض ضمن حدود القطعة
	for i in range(1):
		var item = Area3D.new()
		item.add_to_group("chunk_dynamic")
		item.add_to_group("ground_coins") # مجموعة خاصة لكي نحركها كخط واحد في الـ recycle
		item.visible = false
		
		var col_shape = CollisionShape3D.new()
		var box = BoxShape3D.new()
		box.size = Vector3(0.6, 0.6, 0.6)
		col_shape.shape = box
		item.add_child(col_shape)
		
		if i == magnet_index:
			item.add_to_group("magnets")
			if shared_magnet_tex:
				var sprite = Sprite3D.new()
				sprite.texture = shared_magnet_tex
				sprite.pixel_size = 0.0025
				sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				item.add_child(sprite)
			else:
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
			sprite.pixel_size = 0.003
			sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			item.add_child(sprite)
		
		# الارتفاع المناسب للعملة الأرضية هو 0.6 في منتصف القطعة
		item.position = Vector3(lane_x, 0.6, 0.0)
		item.set_meta("original_y", item.position.y)
		item.set_meta("original_z", item.position.z)
		
		var col_script = load("res://Scripts/Collectible.gd")
		if col_script:
			item.set_script(col_script)
			
		add_child(item)

func _spawn_sky_coins():
	# 70% فرصة لظهور عملات في السماء في هذا الجزء من المدينة
	if randf() > 0.3:
		var lanes = [-6.4, 0.0, 6.4]
		var lane_x = lanes[randi() % lanes.size()]
		
		# 5% فرصة لظهور مغناطيس في السماء لكي يظل ممتعاً دون أن يكون مبالغاً فيه
		var spawn_sky_magnet = (randf() > 0.95) 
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
				sprite.pixel_size = 0.003 # تكبير حجم العملة لتكون أوضح للرؤية
				sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				item.add_child(sprite)
			
			# رفع العنصر لارتفاع 15 متر في السماء في منتصف القطعة
			item.position = Vector3(lane_x, 15.0, 0.0)
			item.set_meta("original_y", item.position.y)
			item.set_meta("original_z", item.position.z)
			
			var col_script = load("res://Scripts/Collectible.gd")
			if col_script:
				item.set_script(col_script)
				
			add_child(item)


static var palm_trunk_mesh: CylinderMesh = null
static var palm_leaf_mesh: SphereMesh = null
static var palm_trunk_mat: StandardMaterial3D = null
static var palm_leaf_mat_green: StandardMaterial3D = null
static var palm_leaf_mat_yellow: StandardMaterial3D = null
static var palm_leaf_mat_dry: StandardMaterial3D = null

func _create_procedural_palm_tree() -> Node3D:
	var tree_root = Node3D.new()
	
	if not palm_trunk_mesh:
		palm_trunk_mesh = CylinderMesh.new()
		palm_trunk_mesh.top_radius = 0.6 # جذع ضخم من الأعلى (Chunky style)
		palm_trunk_mesh.bottom_radius = 1.0 # جذع ضخم جداً من الأسفل
		palm_trunk_mesh.height = 4.0
		palm_trunk_mesh.radial_segments = 6 # Low-Poly style
		
		palm_trunk_mat = StandardMaterial3D.new()
		palm_trunk_mat.albedo_color = Color(0.35, 0.25, 0.15)
		palm_trunk_mat.roughness = 1.0
		palm_trunk_mat.emission_enabled = true
		palm_trunk_mat.emission = Color(0.05, 0.03, 0.0) # إشعاع خفيف ليلاً
		
		# استخدام القبة (Sphere) بدلاً من السعف النحيف
		palm_leaf_mesh = SphereMesh.new()
		palm_leaf_mesh.radius = 2.5
		palm_leaf_mesh.height = 3.5
		palm_leaf_mesh.radial_segments = 8
		palm_leaf_mesh.rings = 6
		
		# ثلاث خامات مختلفة للقبة الخضراء
		palm_leaf_mat_green = StandardMaterial3D.new()
		palm_leaf_mat_green.albedo_color = Color(0.15, 0.45, 0.15)
		palm_leaf_mat_green.emission_enabled = true
		palm_leaf_mat_green.emission = Color(0.05, 0.1, 0.05)
		palm_leaf_mat_green.roughness = 0.8
		
		palm_leaf_mat_yellow = StandardMaterial3D.new()
		palm_leaf_mat_yellow.albedo_color = Color(0.4, 0.5, 0.1)
		palm_leaf_mat_yellow.emission_enabled = true
		palm_leaf_mat_yellow.emission = Color(0.1, 0.1, 0.02)
		palm_leaf_mat_yellow.roughness = 0.8
		
		palm_leaf_mat_dry = StandardMaterial3D.new()
		palm_leaf_mat_dry.albedo_color = Color(0.5, 0.4, 0.2)
		palm_leaf_mat_dry.emission_enabled = true
		palm_leaf_mat_dry.emission = Color(0.1, 0.05, 0.02)
		palm_leaf_mat_dry.roughness = 0.9

	# تحديد نوع النخلة عشوائياً (طويلة ونحيفة، أو قصيرة وكثيفة)
	var type_rand = randf()
	var is_short_bushy = type_rand < 0.3
	var is_tall = type_rand > 0.7
	
	# اختيار لون السعف
	var chosen_mat = palm_leaf_mat_green
	var color_rand = randf()
	if color_rand < 0.3:
		chosen_mat = palm_leaf_mat_yellow
	elif color_rand > 0.8:
		chosen_mat = palm_leaf_mat_dry

	# Trunk
	var trunk = MeshInstance3D.new()
	trunk.mesh = palm_trunk_mesh
	trunk.material_override = palm_trunk_mat
	
	var h_scale = randf_range(1.2, 2.0)
	var trunk_w_scale = randf_range(0.8, 1.4)
	var root_uniform_scale = randf_range(1.5, 2.5)
	
	tree_root.scale = Vector3(root_uniform_scale, root_uniform_scale, root_uniform_scale)
	trunk.scale = Vector3(trunk_w_scale, h_scale, trunk_w_scale)
	trunk.position.y = 2.0 * h_scale
	trunk.rotation_degrees.z = randf_range(-10.0, 10.0)
	trunk.rotation_degrees.x = randf_range(-10.0, 10.0)
	tree_root.add_child(trunk)
	
	# Canopy (القبة الخضراء الضخمة بدلاً من الأوراق الرقيقة)
	var canopy = MeshInstance3D.new()
	canopy.mesh = palm_leaf_mesh
	canopy.material_override = chosen_mat
	
	var canopy_pivot = Node3D.new()
	canopy_pivot.position = trunk.position + Vector3(0, 1.5 * h_scale, 0)
	canopy.rotation_degrees = Vector3(randf_range(0, 360), randf_range(0, 360), randf_range(0, 360))
	canopy.scale = Vector3(trunk_w_scale, trunk_w_scale, trunk_w_scale) # تصغير القبة لتناسب الجذع
	canopy_pivot.add_child(canopy)
	tree_root.add_child(canopy_pivot)
	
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

static var sand_track_mat: ShaderMaterial = null

func _get_sand_track_mat() -> ShaderMaterial:
	if sand_track_mat != null:
		return sand_track_mat
		
	var shader = Shader.new()
	shader.code = """
	shader_type spatial;
	
	uniform vec3 sand_color : source_color = vec3(0.9, 0.75, 0.45); // رمال الطريق
	uniform vec3 dark_sand : source_color = vec3(0.75, 0.6, 0.35); // رمال داكنة للتموجات
	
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
		
		// 1. تموجات الطريق الرملي (Bumpy uneven road)
		// استخدام الإحداثيات العالمية لضمان اتصال التموجات بين الـ Chunks
		// [تم التعديل]: تقليل الارتفاع من 0.25 إلى 0.03 حتى لا تغرق السيارات والأشخاص في الرمال!
		float bump = fbm(world_pos.xz * 1.5) * 0.03;
		VERTEX.y += bump;
		
		// 2. Heat Haze للأفق
		float dist = length(world_pos.xz - CAMERA_POSITION_WORLD.xz);
		if (dist > 30.0) {
			float heat_wave = sin(TIME * 5.0 + world_pos.z * 0.5) * 0.05;
			VERTEX.y += heat_wave * smoothstep(30.0, 100.0, dist);
		}
	}
	
	void fragment() {
		vec2 uv = mod(world_pos.xz, 1000.0);
		
		// خلط ألوان الرمال بناءً على الضوضاء (Smooth dunes instead of checkered pattern)
		float n = fbm(uv * 0.4); // تقليل التردد لإزالة المربعات
		vec3 final_color = mix(dark_sand, sand_color, smoothstep(0.3, 0.7, n));
		
		// إضافة آثار إطارات خفيفة (Tire tracks) في مسارات اللاعب
		float center_dist = abs(world_pos.x);
		// مساران للإطارات لكل حارة (Left, Center, Right)
		// Center lane:
		float track_c = smoothstep(0.4, 0.6, center_dist) - smoothstep(0.9, 1.1, center_dist);
		// Right/Left lanes (~ 2.2 dist):
		float dist_from_side_lane = abs(center_dist - 2.2);
		float track_s = smoothstep(0.4, 0.6, dist_from_side_lane) - smoothstep(0.9, 1.1, dist_from_side_lane);
		
		float tire_tracks = clamp(track_c + track_s, 0.0, 1.0) * 0.4 * fbm(uv * vec2(0.5, 5.0));
		
		final_color = mix(final_color, dark_sand * 0.7, tire_tracks);
		
		ALBEDO = final_color;
		ROUGHNESS = 1.0;
		METALLIC = 0.0;
	}
	"""
	sand_track_mat = ShaderMaterial.new()
	sand_track_mat.shader = shader
	return sand_track_mat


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
		var side = 3.6 if randf() > 0.5 else -3.6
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
			
		var lanes = [-6.4, 0.0, 6.4]
		var available_lanes = []
		for l in lanes:
			if abs(l - ramp_spawned_lane) > 1.0:
				available_lanes.append(l)
		
		if available_lanes.size() == 0:
			return
			
		var chosen_lane = available_lanes[randi() % available_lanes.size()]
		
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
			# تكبير حجم السيارات لتكون واضحة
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
		
		# إضافة CollisionShape3D دقيق ومناسب لحجم السيارة الحقيقي
		var collision = CollisionShape3D.new()
		var box = BoxShape3D.new()
		# ضبط التصادم مع الحجم الجديد الأكبر
		box.size = Vector3(2.5, 2.5, 5.0) 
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

func _create_procedural_cactus() -> Node3D:
	var root = Node3D.new()
	var main_body = MeshInstance3D.new()
	main_body.mesh = cactus_mesh
	main_body.material_override = cactus_mat
	main_body.position.y = 0.9
	root.add_child(main_body)
	
	if randf() > 0.3:
		var arm1 = MeshInstance3D.new()
		arm1.mesh = cactus_mesh
		arm1.material_override = cactus_mat
		arm1.scale = Vector3(0.5, 0.5, 0.5)
		arm1.position = Vector3(0.5, 1.2, 0)
		arm1.rotation_degrees = Vector3(0, 0, 45)
		root.add_child(arm1)
		
	if randf() > 0.5:
		var arm2 = MeshInstance3D.new()
		arm2.mesh = cactus_mesh
		arm2.material_override = cactus_mat
		arm2.scale = Vector3(0.4, 0.4, 0.4)
		arm2.position = Vector3(-0.4, 0.8, 0)
		arm2.rotation_degrees = Vector3(0, 0, -45)
		root.add_child(arm2)
		
	var s = randf_range(0.3, 0.7)
	root.scale = Vector3(s, s, s)
	return root

func _create_procedural_rock() -> MeshInstance3D:
	var rock = MeshInstance3D.new()
	rock.mesh = rock_mesh
	rock.material_override = rock_mat
	rock.scale = Vector3(randf_range(0.8, 2.5), randf_range(0.3, 1.2), randf_range(0.8, 2.5))
	rock.rotation_degrees.y = randf() * 360
	return rock

func _create_sand_dune() -> MeshInstance3D:
	var dune = MeshInstance3D.new()
	dune.mesh = dune_mesh
	dune.material_override = dune_mat
	dune.scale = Vector3(randf_range(2.0, 6.0), randf_range(0.5, 2.5), randf_range(2.0, 6.0))
	return dune

func _create_procedural_ramp() -> StaticBody3D:
	var ramp_body = StaticBody3D.new()
	ramp_body.add_to_group("chunk_dynamic")
	ramp_body.add_to_group("ramps") # للتعرف عليها وإعادة تدويرها
	
	# خامة خشبية واقعية للمنحدر باستخدام Shader
	var plank_shader = Shader.new()
	plank_shader.code = """
shader_type spatial;
uniform vec4 color1 : source_color = vec4(0.4, 0.25, 0.15, 1.0);
uniform vec4 color2 : source_color = vec4(0.35, 0.2, 0.1, 1.0);
uniform vec4 gap_color : source_color = vec4(0.05, 0.02, 0.01, 1.0);
uniform float planks = 30.0;
void fragment() {
	float y = fract(UV.y * planks);
	vec3 c = mix(color1.rgb, color2.rgb, step(0.5, fract(UV.y * planks * 0.5)));
	// Create gaps between planks
	if (y < 0.05 || y > 0.95 || fract(UV.x * 2.0) < 0.02 || fract(UV.x * 2.0) > 0.98) {
		c = gap_color.rgb;
	}
	ALBEDO = c;
	ROUGHNESS = 0.9;
}
"""
	var plank_mat = ShaderMaterial.new()
	plank_mat.shader = plank_shader
	
	var fence_mat = StandardMaterial3D.new()
	fence_mat.albedo_color = Color(0.25, 0.15, 0.1) # خشب داكن
	fence_mat.roughness = 0.9
	
	var pillar_mat = StandardMaterial3D.new()
	pillar_mat.albedo_color = Color(0.2, 0.1, 0.05)
	pillar_mat.roughness = 1.0
	
	# تفاصيل الجسر
	var width = 6.0 # عرض الجسر الآن يتسع للمسارات الثلاثة لكي لا يعلق اللاعب
	var length = 12.0
	var height = 3.5
	var thickness = 0.5
	
	var angle_rad = atan2(height, length)
	var ramp_length = sqrt(height*height + length*length)
	
	var mesh = BoxMesh.new()
	
	# === 1. Ramp UP ===
	var up_mesh = MeshInstance3D.new()
	up_mesh.mesh = mesh
	up_mesh.material_override = plank_mat
	up_mesh.scale = Vector3(width, thickness, ramp_length)
	var y_offset = height / 2.0 - (thickness / 2.0) * cos(angle_rad)
	up_mesh.position = Vector3(0, y_offset, -length / 2.0)
	up_mesh.rotation.x = angle_rad
	ramp_body.add_child(up_mesh)
	
	var up_col = CollisionShape3D.new()
	up_col.shape = BoxShape3D.new()
	# إطالة صندوق التصادم أسفل الأرض لمنع اصطدام اللاعب بالحافة السفلية
	up_col.shape.size = Vector3(width, thickness, ramp_length + 2.0)
	up_col.position = up_mesh.position + Vector3(0, 0, -1.0).rotated(Vector3.RIGHT, angle_rad)
	up_col.rotation = up_mesh.rotation
	ramp_body.add_child(up_col)
	
	var up_fence = _create_fence(ramp_length, fence_mat, width, thickness)
	up_fence.position = up_mesh.position
	up_fence.rotation = up_mesh.rotation
	ramp_body.add_child(up_fence)
	
	for i in range(8):
		var coin_z = -(length / 8.0) * i
		var coin_y = (height / length) * abs(coin_z) + 1.0
		var c = _create_ramp_coin()
		c.position = Vector3(0, coin_y, coin_z)
		ramp_body.add_child(c)
	
	# === 2. Bridge Flat ===
	var flat_mesh = MeshInstance3D.new()
	flat_mesh.mesh = mesh
	flat_mesh.material_override = plank_mat
	flat_mesh.scale = Vector3(width, thickness, length)
	flat_mesh.position = Vector3(0, height - (thickness / 2.0), -length - (length / 2.0))
	ramp_body.add_child(flat_mesh)
	
	var flat_col = CollisionShape3D.new()
	flat_col.shape = BoxShape3D.new()
	flat_col.shape.size = Vector3(width, thickness, length)
	flat_col.position = flat_mesh.position
	ramp_body.add_child(flat_col)
	
	var flat_fence = _create_fence(length, fence_mat, width, thickness)
	flat_fence.position = flat_mesh.position
	ramp_body.add_child(flat_fence)
	
	for i in range(10):
		var c = _create_ramp_coin()
		c.position = Vector3(0, height + 1.0, -length - (length / 10.0)*i)
		ramp_body.add_child(c)
	
	# === Pillars ===
	var pillar_mesh = CylinderMesh.new()
	pillar_mesh.top_radius = 0.4
	pillar_mesh.bottom_radius = 0.4
	pillar_mesh.height = height
	
	for side in [-1, 1]:
		var pillar = MeshInstance3D.new()
		pillar.mesh = pillar_mesh
		pillar.material_override = pillar_mat
		# Cylinder center is at height / 2
		pillar.position = Vector3(side * (width/2.0 - 0.4), height / 2.0, -length - (length / 2.0))
		ramp_body.add_child(pillar)
	
	# === 3. Ramp DOWN ===
	var down_mesh = MeshInstance3D.new()
	down_mesh.mesh = mesh
	down_mesh.material_override = plank_mat
	down_mesh.scale = Vector3(width, thickness, ramp_length)
	down_mesh.position = Vector3(0, y_offset, -length * 2.0 - (length / 2.0))
	down_mesh.rotation.x = -angle_rad
	ramp_body.add_child(down_mesh)
	
	var down_col = CollisionShape3D.new()
	down_col.shape = BoxShape3D.new()
	# إطالة صندوق التصادم أسفل الأرض في نهاية الكوبري أيضاً
	down_col.shape.size = Vector3(width, thickness, ramp_length + 2.0)
	down_col.position = down_mesh.position + Vector3(0, 0, -1.0).rotated(Vector3.RIGHT, -angle_rad)
	down_col.rotation = down_mesh.rotation
	ramp_body.add_child(down_col)
	var down_fence = _create_fence(ramp_length, fence_mat, width, thickness)
	down_fence.position = down_mesh.position
	down_fence.rotation = down_mesh.rotation
	ramp_body.add_child(down_fence)
	
	for i in range(1, 9):
		var coin_z = -length * 2.0 - (length / 8.0) * i
		var current_height = height - (height / length) * (abs(coin_z) - length * 2.0)
		var c = _create_ramp_coin()
		c.position = Vector3(0, current_height + 1.0, coin_z)
		ramp_body.add_child(c)
	
	# Save original positions for ALL ramp coins so they can be restored in recycle()
	for child in ramp_body.get_children():
		if child is Area3D and child.is_in_group("ramp_coins"):
			child.set_meta("original_x", child.position.x)
			child.set_meta("original_y", child.position.y)
			child.set_meta("original_z", child.position.z)
			
	return ramp_body

func _create_fence(f_length: float, mat: Material, w: float, t: float) -> Node3D:
	var root = Node3D.new()
	var mesh = BoxMesh.new()
	
	for side in [-1, 1]:
		var x_offset = side * (w/2.0 - 0.1)
		
		var top_rail = MeshInstance3D.new()
		top_rail.mesh = mesh
		top_rail.material_override = mat
		top_rail.scale = Vector3(0.15, 0.15, f_length)
		top_rail.position = Vector3(x_offset, 1.0 + t/2.0, 0)
		root.add_child(top_rail)
		
		var mid_rail = MeshInstance3D.new()
		mid_rail.mesh = mesh
		mid_rail.material_override = mat
		mid_rail.scale = Vector3(0.1, 0.1, f_length)
		mid_rail.position = Vector3(x_offset, 0.5 + t/2.0, 0)
		root.add_child(mid_rail)
		
		var posts = int(f_length / 2.0)
		if posts < 2: posts = 2
		for i in range(posts):
			var post = MeshInstance3D.new()
			post.mesh = mesh
			post.material_override = mat
			post.scale = Vector3(0.15, 1.0, 0.15)
			var z_pos = -f_length/2.0 + (f_length / float(posts - 1)) * i
			post.position = Vector3(x_offset, 0.5 + t/2.0, z_pos)
			root.add_child(post)
			
		var col = CollisionShape3D.new()
		col.shape = BoxShape3D.new()
		col.shape.size = Vector3(0.2, 1.2, f_length)
		col.position = Vector3(x_offset, 0.6 + t/2.0, 0)
		root.add_child(col)
		
	return root

func _create_ramp_coin() -> Area3D:
	var item = Area3D.new()
	item.add_to_group("coins")
	var col_shape = CollisionShape3D.new()
	var box = BoxShape3D.new()
	box.size = Vector3(0.6, 0.6, 0.6)
	col_shape.shape = box
	item.add_child(col_shape)
	
	var sprite = Sprite3D.new()
	sprite.texture = shared_coin_tex
	sprite.pixel_size = 0.003
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	item.add_child(sprite)
	
	# Save local position state after it's added and positioned by the parent loop
	# We can't do it here because it's positioned AFTER it's returned.
	# So we just add a flag so we know it's a ramp coin!
	item.add_to_group("ramp_coins")
	
	var col_script = load("res://Scripts/Collectible.gd")
	if col_script:
		item.set_script(col_script)
		
	return item
