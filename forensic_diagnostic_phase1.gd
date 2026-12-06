extends SceneTree

# Forensic Phase 1 & 2 Diagnostic Script for Task 13.5
# Strictly diagnostic: does not modify any game scripts or scenes.

func _init() -> void:
	print("==================================================")
	print("   TASK 13.5 FORENSIC INPUT PIPELINE DIAGNOSTIC   ")
	print("==================================================")
	
	var sc: PackedScene = load("res://CityV2_CoastalTest.tscn")
	if sc == null:
		print("FATAL: Could not load CityV2_CoastalTest.tscn")
		quit(1)
		return
		
	var scene_inst := sc.instantiate()
	root.add_child(scene_inst)
	
	# Wait 10 frames for all _ready() and initial setups
	for i in range(10):
		await process_frame

	print("\n--- PHASE 1: SCENE & CAMERA TOPOLOGY ---")
	print("Scene Root: ", scene_inst.name, " [", scene_inst.get_class(), "]")
	print("Scene Root Script: ", scene_inst.get_script().resource_path if scene_inst.get_script() else "NONE")
	
	var vp := root.get_viewport()
	var active_cam := vp.get_camera_3d()
	print("Viewport: ", vp.get_class(), " Size: ", vp.get_visible_rect().size)
	print("Active Camera3D: ", active_cam.get_path() if active_cam else "NULL")
	if active_cam:
		print("  Camera parent: ", active_cam.get_parent().get_path())
		print("  Camera current: ", active_cam.current)
		print("  Camera fov: ", active_cam.fov, " near: ", active_cam.near, " far: ", active_cam.far)
		print("  Camera global_position: ", active_cam.global_position)
		print("  Camera global_rotation: ", active_cam.global_rotation)
	
	var hero = scene_inst.get_node_or_null("HeroV3")
	print("\nHero Node: ", hero.get_path() if hero else "NULL")
	if hero:
		print("  Script: ", hero.get_script().resource_path if hero.get_script() else "NONE")
		print("  Script Class: ", hero.get_script().get_global_name() if hero.get_script() else "NONE")
		print("  control_enabled: ", hero.control_enabled)
		print("  is_seated: ", hero.is_seated)
		print("  _cam_yaw: ", hero._cam_yaw)
		print("  _cam_pitch: ", hero._cam_pitch)
		print("  camera_pivot: ", hero.camera_pivot.get_path() if hero.camera_pivot else "NULL")
		print("  spring_arm: ", hero.spring_arm.get_path() if hero.spring_arm else "NULL")
		print("  hero.camera: ", hero.camera.get_path() if hero.camera else "NULL")
		if hero.camera:
			print("  hero.camera.current: ", hero.camera.current)
			print("  is active_cam == hero.camera: ", active_cam == hero.camera)

	var bike = scene_inst.get_node_or_null("BikeV2")
	print("\nBike Node: ", bike.get_path() if bike else "NULL")
	if bike and bike.chase_cam:
		print("  bike.chase_cam: ", bike.chase_cam.get_path(), " current: ", bike.chase_cam.current)

	# Trace all nodes with _input or _unhandled_input in tree
	print("\n--- INPUT HANDLERS IN TREE ---")
	_trace_input_handlers(scene_inst)

	# Trace all Control nodes
	print("\n--- ALL CONTROL NODES & MOUSE FILTERS ---")
	_trace_controls(scene_inst)

	# -------------------------------------------------------------
	# PHASE 2 & 3: FORENSIC TRACE VIA Input.parse_input_event()
	# -------------------------------------------------------------
	print("\n--- PHASE 2 & 3: ENGINE PIPELINE TRACE VIA parse_input_event() ---")
	print("Initial Input.mouse_mode: ", Input.mouse_mode)
	
	# Test 1: Mouse Motion parsed through real engine pipeline
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(500, 300)
	motion.relative = Vector2(100.0, -30.0)
	
	var pre_parse_yaw: float = hero._cam_yaw
	var pre_parse_pitch: float = hero._cam_pitch
	
	print("Parsing InputEventMouseMotion(relative=(100, -30)) into engine via Input.parse_input_event...")
	Input.parse_input_event(motion)
	
	# Wait for frame processing
	await process_frame
	
	var post_parse_yaw: float = hero._cam_yaw
	var post_parse_pitch: float = hero._cam_pitch
	
	print("Result of Input.parse_input_event(MouseMotion):")
	print("  Yaw before: ", pre_parse_yaw, " after: ", post_parse_yaw, " Delta: ", post_parse_yaw - pre_parse_yaw)
	print("  Pitch before: ", pre_parse_pitch, " after: ", post_parse_pitch, " Delta: ", post_parse_pitch - pre_parse_pitch)
	print("  Did parse_input_event reach hero camera? ", post_parse_yaw != pre_parse_yaw)

	# Test 2: Screen Touch parsed through real engine pipeline
	var touch := InputEventScreenTouch.new()
	touch.index = 1
	touch.position = Vector2(800, 400) # Right side (camera zone)
	touch.pressed = true
	
	var drag := InputEventScreenDrag.new()
	drag.index = 1
	drag.position = Vector2(850, 380)
	drag.relative = Vector2(80.0, -40.0)
	
	var pre_touch_yaw: float = hero._cam_yaw
	print("\nParsing InputEventScreenTouch & ScreenDrag into engine via Input.parse_input_event...")
	Input.parse_input_event(touch)
	await process_frame
	Input.parse_input_event(drag)
	await process_frame
	
	var post_touch_yaw: float = hero._cam_yaw
	print("Result of Input.parse_input_event(Touch):")
	print("  Yaw before: ", pre_touch_yaw, " after: ", post_touch_yaw, " Delta: ", post_touch_yaw - pre_touch_yaw)
	print("  Did parse_input_event reach hero camera? ", post_touch_yaw != pre_touch_yaw)

	# Check Physical Touch availability on OS
	print("\n--- PHASE 4: PHYSICAL TOUCHSCREEN CHECK ---")
	print("DisplayServer has_feature(FEATURE_TOUCHSCREEN): ", DisplayServer.has_feature(DisplayServer.FEATURE_TOUCHSCREEN))
	print("OS.get_name(): ", OS.get_name())

	quit(0)

func _trace_input_handlers(node: Node) -> void:
	var script: Script = node.get_script()
	if script:
		var has_input: bool = node.has_method("_input")
		var has_unhandled: bool = node.has_method("_unhandled_input")
		var has_gui_input: bool = node.has_method("_gui_input")
		if has_input or has_unhandled or has_gui_input:
			print(" Node: ", node.get_path(), " [", node.get_class(), "]")
			print("   Script: ", script.resource_path)
			print("   _input: ", has_input, " _unhandled_input: ", has_unhandled, " _gui_input: ", has_gui_input)
			print("   process_input: ", node.is_processing_input(), " process_unhandled_input: ", node.is_processing_unhandled_input())
	for ch in node.get_children():
		_trace_input_handlers(ch)

func _trace_controls(node: Node) -> void:
	if node is Control:
		var ctrl := node as Control
		print(" Control: ", ctrl.get_path(), " visible: ", ctrl.is_visible_in_tree(), " mouse_filter: ", ctrl.mouse_filter, " rect: ", ctrl.get_global_rect())
	for ch in node.get_children():
		_trace_controls(ch)
