extends CanvasLayer

enum GameState { START, PLAYING, PAUSED, GAME_OVER }
var current_state = GameState.START

var score_label: Label
var distance_label: Label
var coins_label: Label
var magnet_label: Label
var shield_label: Label

var start_screen: ColorRect
var start_vp: SubViewport
var start_hero_anchor: Node3D
var start_hero_loaded_path: String = ""
var pause_screen: ColorRect
var game_over_screen: ColorRect
var store_screen: ColorRect
var final_score_label: Label
var store_character: Node3D
var store_sv: SubViewport
var store_svc: SubViewportContainer
var store_hero_anchor: Node3D
var hero_name_lbl: Label
var store_anim_player: AnimationPlayer
var card_nodes: Array = []
var card_border_panels: Array = []
var card_styles: Array = []

var menu_total_coins_lbl: Label
var store_total_coins_lbl: Label

var hero_paths = [
	"res://Running2.fbx",
	"res://Assets/Heroes/Aj.fbx",
	"res://Assets/Heroes/Ch03_nonPBR.fbx",
	"res://Assets/Heroes/Ch06_nonPBR.fbx",
	"res://Assets/Heroes/Ch09_nonPBR.fbx",
	"res://Assets/Heroes/Ch14_nonPBR.fbx",
	"res://Assets/Heroes/Ch21_nonPBR.fbx",
	"res://Assets/Heroes/Ch22_nonPBR.fbx",
	"res://Assets/Heroes/Ch39_nonPBR.fbx",
	"res://Assets/Heroes/Ch46_nonPBR.fbx",
	"res://Assets/Heroes/Demon T Wiezzorek.fbx",
	"res://Assets/Heroes/Erika Archer With Bow Arrow.fbx",
	"res://Assets/Heroes/Erika Archer.fbx",
	"res://Assets/Heroes/kaya.fbx",
	"res://Assets/Heroes/Mremireh O Desbiens.fbx",
	"res://Assets/Heroes/passive_marker_man.fbx",
	"res://Assets/Heroes/Peasant Man.fbx",
	"res://Assets/Heroes/Ty.fbx"
]
var current_hero_idx = 0

func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS # UI Always processes inputs
	get_tree().paused = true # Freeze the game initially!
	
	# إخفاء الأزرار القديمة مع تركها تعمل برمجياً إذا احتاجها اللاعب
	for child in get_children():
		if child is Button:
			child.modulate.a = 0.0

	var font = null
	if ResourceLoader.exists("res://Assets/UI/BebasNeue-Regular.ttf"):
		font = load("res://Assets/UI/BebasNeue-Regular.ttf")

	var coin_icon = preload("res://Assets/UI/coin.png")

	var font_settings = LabelSettings.new()
	if font:
		font_settings.font = font
	font_settings.font_size = 48
	font_settings.outline_size = 6
	font_settings.outline_color = Color(0,0,0,0.8)

	var top_left = VBoxContainer.new()
	top_left.name = "HUD_Left"
	top_left.position = Vector2(30, 20)
	add_child(top_left)

	score_label = Label.new()
	var score_settings = font_settings.duplicate()
	score_settings.font_color = Color(1.0, 0.65, 0.3) # Orange
	score_label.label_settings = score_settings
	score_label.text = "SCORE: 000000"
	top_left.add_child(score_label)

	distance_label = Label.new()
	var dist_settings = font_settings.duplicate()
	dist_settings.font_color = Color(0.7, 0.4, 0.85) # Purple
	dist_settings.font_size = 40
	distance_label.label_settings = dist_settings
	distance_label.text = "DISTANCE: 0.0 KM"
	top_left.add_child(distance_label)
	
	magnet_label = Label.new()
	var magnet_settings = font_settings.duplicate()
	magnet_settings.font_color = Color(0.2, 0.6, 1.0) # Light blue
	magnet_label.label_settings = magnet_settings
	magnet_label.text = ""
	top_left.add_child(magnet_label)
	
	shield_label = Label.new()
	var shield_settings = font_settings.duplicate()
	shield_settings.font_color = Color(0.9, 0.9, 1.0) # White
	shield_label.label_settings = shield_settings
	shield_label.text = ""
	top_left.add_child(shield_label)

	# 2. Top Right Container (Coins)
	var top_right = HBoxContainer.new()
	top_right.name = "HUD_Right"
	add_child(top_right)
	top_right.set_anchors_preset(Control.PRESET_TOP_RIGHT, true)
	top_right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	top_right.offset_right = -30
	top_right.offset_top = 20
	top_right.alignment = BoxContainer.ALIGNMENT_END

	coins_label = Label.new()
	var coin_settings = font_settings.duplicate()
	coin_settings.font_color = Color(1.0, 0.85, 0.3) # Gold
	coins_label.label_settings = coin_settings
	coins_label.text = "COINS: 0 "
	top_right.add_child(coins_label)
	
	if coin_icon:
		var c_rect = TextureRect.new()
		c_rect.texture = coin_icon
		c_rect.expand_mode = TextureRect.EXPAND_FIT_WIDTH
		c_rect.custom_minimum_size = Vector2(45, 45)
		c_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		top_right.add_child(c_rect)
		
	# --- زر الإيقاف المؤقت (Pause Button) ---
	var spacer = Control.new()
	spacer.custom_minimum_size = Vector2(25, 0)
	top_right.add_child(spacer)
	
	var pause_btn = Button.new()
	pause_btn.text = " || "
	
	var p_style = StyleBoxFlat.new()
	p_style.bg_color = Color(1.0, 0.45, 0.0) # لون برتقالي ناري
	p_style.corner_radius_top_left = 12
	p_style.corner_radius_top_right = 12
	p_style.corner_radius_bottom_left = 12
	p_style.corner_radius_bottom_right = 12
	p_style.border_width_bottom = 4
	p_style.border_color = Color(0.7, 0.2, 0.0)
	
	var p_hover = p_style.duplicate()
	p_hover.bg_color = Color(1.0, 0.6, 0.2)
	
	pause_btn.add_theme_stylebox_override("normal", p_style)
	pause_btn.add_theme_stylebox_override("hover", p_hover)
	pause_btn.add_theme_stylebox_override("pressed", p_hover)
	pause_btn.add_theme_font_size_override("font_size", 35)
	pause_btn.custom_minimum_size = Vector2(60, 60)
	pause_btn.focus_mode = Control.FOCUS_NONE # لمنع التركيز المزعج بالكيبورد
	
	pause_btn.pressed.connect(func():
		if current_state == GameState.PLAYING:
			current_state = GameState.PAUSED
			get_tree().paused = true
			_update_screens()
		elif current_state == GameState.PAUSED:
			current_state = GameState.PLAYING
			get_tree().paused = false
			_update_screens()
	)
	top_right.add_child(pause_btn)

	_create_screens(font_settings)
	_update_screens()

func _create_screens(font_settings: LabelSettings):
	var big_font = font_settings.duplicate()
	big_font.font_size = 90
	big_font.font_color = Color(1.0, 0.85, 0.1) # Bright Yellow
	big_font.outline_color = Color(0.2, 0.1, 0.0, 1.0) # Dark brown outline
	big_font.outline_size = 15
	
	var sub_font = font_settings.duplicate()
	sub_font.font_size = 45
	sub_font.font_color = Color(1.0, 1.0, 1.0)
	sub_font.outline_color = Color(0.2, 0.1, 0.0, 1.0)
	sub_font.outline_size = 10
	
	var ui_img = load("res://Assets/UI/cartoon_ui.jpg")
	if not ui_img:
		print("Failed to load cartoon UI image (jpg)!")
	
	start_screen = ColorRect.new()
	start_screen.color = Color(0, 0, 0, 1.0)
	start_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(start_screen)
	
	var start_bg = TextureRect.new()
	start_bg.texture = ui_img
	start_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	start_bg.stretch_mode = TextureRect.STRETCH_SCALE
	start_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	start_screen.add_child(start_bg)
	
	# --- GAME TITLE (Professional Neon Style) ---
	var title_lbl = Label.new()
	title_lbl.text = "MOTOR RUNNER 3D"
	title_lbl.label_settings = big_font.duplicate()
	title_lbl.label_settings.font_size = 95
	title_lbl.label_settings.font_color = Color(1.0, 0.95, 0.4) # Bright neon yellow
	title_lbl.label_settings.outline_size = 25
	title_lbl.label_settings.outline_color = Color(0.9, 0.4, 0.0) # Deep neon orange
	title_lbl.label_settings.shadow_size = 30
	title_lbl.label_settings.shadow_color = Color(0, 0, 0, 0.8)
	title_lbl.label_settings.shadow_offset = Vector2(0, 15)
	title_lbl.anchor_left = 0.0
	title_lbl.anchor_right = 1.0
	title_lbl.anchor_top = 0.02
	title_lbl.anchor_bottom = 0.22
	title_lbl.offset_left = 0
	title_lbl.offset_right = 0
	title_lbl.offset_top = 0
	title_lbl.offset_bottom = 0
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	start_bg.add_child(title_lbl)
	
	# Floating animation for the title!
	var tween = create_tween().set_loops()
	tween.tween_property(title_lbl, "position:y", 15.0, 2.0).as_relative().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(title_lbl, "position:y", -15.0, 2.0).as_relative().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	# Helper function to create centered text buttons over the glowing pills
	var create_menu_btn = func(text, y_anchor_start, y_anchor_end, callback):
		var lbl = Label.new()
		lbl.text = text
		lbl.label_settings = big_font.duplicate()
		lbl.label_settings.font_size = 60 # Slightly smaller to breathe inside the pill
		lbl.label_settings.font_color = Color(1, 1, 1)
		lbl.label_settings.outline_size = 18
		lbl.label_settings.outline_color = Color(0.0, 0.6, 0.9, 0.8) # Neon Cyan outline
		lbl.label_settings.shadow_size = 15
		lbl.label_settings.shadow_color = Color(0, 0, 0, 0.6)
		lbl.label_settings.shadow_offset = Vector2(0, 8)
		lbl.anchor_left = 0.25
		lbl.anchor_right = 0.75
		lbl.anchor_top = y_anchor_start
		lbl.anchor_bottom = y_anchor_end
		lbl.offset_left = 0
		lbl.offset_right = 0
		lbl.offset_top = 0
		lbl.offset_bottom = 0
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		start_bg.add_child(lbl)
		
		var btn = Button.new()
		btn.flat = true
		btn.anchor_left = 0.25
		btn.anchor_right = 0.75
		btn.anchor_top = y_anchor_start
		btn.anchor_bottom = y_anchor_end
		btn.offset_left = 0
		btn.offset_right = 0
		btn.offset_top = 0
		btn.offset_bottom = 0
		btn.pressed.connect(callback)
		
		# Pro hover effect: Scale up and make the neon outline glow brighter!
		btn.mouse_entered.connect(func(): 
			lbl.scale = Vector2(1.15, 1.15)
			lbl.pivot_offset = lbl.size / 2
			lbl.label_settings.outline_color = Color(0.0, 0.9, 1.0, 1.0)
		)
		btn.mouse_exited.connect(func(): 
			lbl.scale = Vector2(1.0, 1.0)
			lbl.label_settings.outline_color = Color(0.0, 0.6, 0.9, 0.8)
		)
		start_bg.add_child(btn)
	
	# The 3 glowing pills are NOT evenly spaced in the image! 
	# Formatting each button INDIVIDUALLY based on precise visual centers:
	# PLAY center is 0.35
	create_menu_btn.call("PLAY", 0.30, 0.40, _on_play_pressed)
	
	# HEROES center is 0.48 (To balance the visual weight of the shadow)
	create_menu_btn.call("HEROES", 0.43, 0.53, _on_heroes_pressed)
	
	# SHOP center is ~0.64 (gap is larger here, this one was perfect)
	create_menu_btn.call("SHOP", 0.59, 0.69, func(): print("Shop clicked!"))
	
	# Small EXIT button in the bottom right corner
	var exit_lbl = Label.new()
	exit_lbl.text = "EXIT"
	exit_lbl.label_settings = big_font.duplicate()
	exit_lbl.label_settings.font_size = 45
	exit_lbl.label_settings.font_color = Color(1, 0.3, 0.3)
	exit_lbl.label_settings.outline_size = 15
	exit_lbl.label_settings.outline_color = Color(0.2, 0.0, 0.0)
	exit_lbl.label_settings.shadow_size = 10
	exit_lbl.label_settings.shadow_color = Color(0, 0, 0, 0.8)
	exit_lbl.anchor_left = 0.85
	exit_lbl.anchor_right = 0.98
	exit_lbl.anchor_top = 0.85
	exit_lbl.anchor_bottom = 0.96
	exit_lbl.offset_left = 0
	exit_lbl.offset_right = 0
	exit_lbl.offset_top = 0
	exit_lbl.offset_bottom = 0
	exit_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	exit_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	start_bg.add_child(exit_lbl)
	
	var exit_btn = Button.new()
	exit_btn.flat = true
	exit_btn.anchor_left = 0.85
	exit_btn.anchor_right = 0.98
	exit_btn.anchor_top = 0.85
	exit_btn.anchor_bottom = 0.96
	exit_btn.offset_left = 0
	exit_btn.offset_right = 0
	exit_btn.offset_top = 0
	exit_btn.offset_bottom = 0
	exit_btn.pressed.connect(_on_exit_pressed)
	exit_btn.mouse_entered.connect(func(): exit_lbl.scale = Vector2(1.1, 1.1); exit_lbl.pivot_offset = exit_lbl.size / 2)
	exit_btn.mouse_exited.connect(func(): exit_lbl.scale = Vector2(1.0, 1.0))
	start_bg.add_child(exit_btn)
	
	# Total Coins in Start Menu
	menu_total_coins_lbl = Label.new()
	menu_total_coins_lbl.label_settings = big_font.duplicate()
	menu_total_coins_lbl.label_settings.font_size = 50
	menu_total_coins_lbl.label_settings.font_color = Color(1.0, 0.85, 0.2) # Gold
	menu_total_coins_lbl.label_settings.outline_color = Color(0.3, 0.1, 0.0, 1.0)
	menu_total_coins_lbl.label_settings.outline_size = 12
	menu_total_coins_lbl.anchor_left = 0.05
	menu_total_coins_lbl.anchor_right = 0.4
	menu_total_coins_lbl.anchor_top = 0.85
	menu_total_coins_lbl.anchor_bottom = 0.95
	menu_total_coins_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	start_bg.add_child(menu_total_coins_lbl)
	
	# --- Add 3D Player to Start Screen ---
	var start_vp_container = SubViewportContainer.new()
	start_vp_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	start_vp_container.stretch = true
	start_vp_container.mouse_filter = Control.MOUSE_FILTER_IGNORE # FIX: Let clicks pass through to buttons!
	start_screen.add_child(start_vp_container)
	start_screen.move_child(start_vp_container, 1) # index 0 is start_bg, index 1 is vp_container, then labels
	
	start_vp = SubViewport.new()
	start_vp.transparent_bg = true
	start_vp.own_world_3d = true # FIX: Isolate the 3D world so it doesn't render the main game level!
	start_vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	start_vp_container.add_child(start_vp)
	
	var start_cam = Camera3D.new()
	
	# Guarantee visibility with bright ambient light
	var env = Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1, 1, 1)
	start_cam.environment = env
	
	start_vp.add_child(start_cam)
	
	# Add some lighting
	var start_light = DirectionalLight3D.new()
	start_light.rotation_degrees = Vector3(-30, 45, 0)
	start_vp.add_child(start_light)
	
	# Add a spotlight/omnilight to make the player pop out
	var spot_light = OmniLight3D.new()
	spot_light.position = Vector3(0, 1.0, -1.5)
	spot_light.light_energy = 2.0
	spot_light.light_color = Color(1.0, 0.9, 0.8)
	start_vp.add_child(spot_light)
	
	# Anchor for currently selected hero model in main menu
	start_hero_anchor = Node3D.new()
	start_hero_anchor.name = "StartHeroAnchor"
	start_hero_anchor.position = Vector3(0, -0.6, -2.5)
	var rot_script = GDScript.new()
	rot_script.source_code = "extends Node3D\nfunc _process(delta):\n\trotation_degrees.y += 35.0 * delta\n"
	rot_script.reload()
	start_hero_anchor.set_script(rot_script)
	start_hero_anchor.set_process(true)
	start_vp.add_child(start_hero_anchor)
	_refresh_start_hero_preview()

	var pause_panel_style = StyleBoxFlat.new()
	pause_panel_style.bg_color = Color(0, 0, 0, 0.5)
	pause_panel_style.corner_radius_top_left = 30
	pause_panel_style.corner_radius_top_right = 30
	pause_panel_style.corner_radius_bottom_left = 30
	pause_panel_style.corner_radius_bottom_right = 30
	pause_panel_style.content_margin_left = 60
	pause_panel_style.content_margin_right = 60
	pause_panel_style.content_margin_top = 40
	pause_panel_style.content_margin_bottom = 50
	
	var create_popup = func(parent_screen):
		var center = CenterContainer.new()
		center.set_anchors_preset(Control.PRESET_FULL_RECT)
		
		var panel = PanelContainer.new()
		panel.add_theme_stylebox_override("panel", pause_panel_style)
		center.add_child(panel)
		
		var vbox = VBoxContainer.new()
		vbox.alignment = BoxContainer.ALIGNMENT_CENTER
		vbox.add_theme_constant_override("separation", 20)
		panel.add_child(vbox)
		
		parent_screen.add_child(center)
		return vbox
	
	# 2. Pause Screen
	pause_screen = ColorRect.new()
	pause_screen.color = Color(0, 0, 0, 0.6)
	pause_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_screen.hide()
	add_child(pause_screen)
	
	var pause_vbox = create_popup.call(pause_screen)
	
	var p_title = Label.new()
	p_title.text = "PAUSED"
	p_title.label_settings = big_font
	p_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pause_vbox.add_child(p_title)
	
	var p_resume = Label.new()
	p_resume.text = "- Press ESC to Resume -"
	p_resume.label_settings = sub_font
	p_resume.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pause_vbox.add_child(p_resume)
	
	# أزرار قائمة التوقف المؤقت
	var p_btn_style = StyleBoxFlat.new()
	p_btn_style.bg_color = Color(1.0, 0.45, 0.0)
	p_btn_style.corner_radius_top_left = 15
	p_btn_style.corner_radius_top_right = 15
	p_btn_style.corner_radius_bottom_left = 15
	p_btn_style.corner_radius_bottom_right = 15
	p_btn_style.border_width_bottom = 6
	p_btn_style.border_color = Color(0.7, 0.2, 0.0)
	
	var p_btn_hover = p_btn_style.duplicate()
	p_btn_hover.bg_color = Color(1.0, 0.6, 0.2)
	
	var resume_btn = Button.new()
	resume_btn.text = "RESUME"
	resume_btn.custom_minimum_size = Vector2(350, 75)
	resume_btn.add_theme_font_size_override("font_size", 38)
	resume_btn.add_theme_stylebox_override("normal", p_btn_style)
	resume_btn.add_theme_stylebox_override("hover", p_btn_hover)
	resume_btn.add_theme_stylebox_override("pressed", p_btn_hover)
	resume_btn.pressed.connect(func():
		current_state = GameState.PLAYING
		get_tree().paused = false
		_update_screens()
	)
	pause_vbox.add_child(resume_btn)
	
	var store_btn = Button.new()
	store_btn.text = "HERO STORE"
	store_btn.custom_minimum_size = Vector2(350, 75)
	store_btn.add_theme_font_size_override("font_size", 38)
	store_btn.add_theme_stylebox_override("normal", p_btn_style)
	store_btn.add_theme_stylebox_override("hover", p_btn_hover)
	store_btn.add_theme_stylebox_override("pressed", p_btn_hover)
	store_btn.pressed.connect(func():
		pause_screen.hide()
		_open_store()
	)
	pause_vbox.add_child(store_btn)
	
	var main_menu_btn = Button.new()
	main_menu_btn.text = "MAIN MENU"
	main_menu_btn.custom_minimum_size = Vector2(350, 75)
	main_menu_btn.add_theme_font_size_override("font_size", 38)
	
	var mm_style = p_btn_style.duplicate()
	mm_style.bg_color = Color(0.8, 0.1, 0.1)
	mm_style.border_color = Color(0.5, 0.0, 0.0)
	var mm_hover = mm_style.duplicate()
	mm_hover.bg_color = Color(1.0, 0.2, 0.2)
	
	main_menu_btn.add_theme_stylebox_override("normal", mm_style)
	main_menu_btn.add_theme_stylebox_override("hover", mm_hover)
	main_menu_btn.add_theme_stylebox_override("pressed", mm_hover)
	main_menu_btn.pressed.connect(func():
		return_to_main_menu()
	)
	pause_vbox.add_child(main_menu_btn)
	
	# 3. Game Over Screen (Professional Transparent Overlay)
	game_over_screen = ColorRect.new()
	game_over_screen.color = Color(0, 0, 0, 0.7) # خلفية نصف شفافة لترى اللاعب وهو يسقط
	game_over_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	game_over_screen.hide()
	add_child(game_over_screen)
	
	# أداة التوسيط المثالية (CenterContainer) لتوسيط المربع في كل الشاشات
	var go_center = CenterContainer.new()
	go_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	game_over_screen.add_child(go_center)
	
	# خلفية زجاجية أنيقة للقائمة (Glass Panel)
	var go_panel = PanelContainer.new()
	var go_panel_style = StyleBoxFlat.new()
	go_panel_style.bg_color = Color(0, 0, 0, 0.5)
	go_panel_style.corner_radius_top_left = 30
	go_panel_style.corner_radius_top_right = 30
	go_panel_style.corner_radius_bottom_left = 30
	go_panel_style.corner_radius_bottom_right = 30
	go_panel_style.content_margin_left = 50
	go_panel_style.content_margin_right = 50
	go_panel_style.content_margin_top = 40
	go_panel_style.content_margin_bottom = 40
	go_panel.add_theme_stylebox_override("panel", go_panel_style)
	go_center.add_child(go_panel)
	
	var go_vbox = VBoxContainer.new()
	go_vbox.add_theme_constant_override("separation", 25)
	go_panel.add_child(go_vbox)
	
	var go_title = Label.new()
	go_title.text = "GAME OVER"
	go_title.label_settings = big_font.duplicate()
	go_title.label_settings.font_size = 85
	go_title.label_settings.font_color = Color(1.0, 0.2, 0.2)
	go_title.label_settings.outline_color = Color(0, 0, 0)
	go_title.label_settings.outline_size = 20
	go_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	go_vbox.add_child(go_title)
	
	final_score_label = Label.new()
	final_score_label.text = "SCORE: 0"
	final_score_label.label_settings = sub_font.duplicate()
	final_score_label.label_settings.font_size = 46
	final_score_label.label_settings.font_color = Color(1.0, 0.9, 0.3)
	final_score_label.label_settings.outline_size = 12
	final_score_label.label_settings.outline_color = Color(0, 0, 0)
	final_score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	go_vbox.add_child(final_score_label)
	
	# تصميم احترافي للأزرار
	var btn_style = StyleBoxFlat.new()
	btn_style.bg_color = Color(1.0, 0.45, 0.0) # برتقالي ناري
	btn_style.corner_radius_top_left = 15
	btn_style.corner_radius_top_right = 15
	btn_style.corner_radius_bottom_left = 15
	btn_style.corner_radius_bottom_right = 15
	btn_style.border_width_bottom = 6
	btn_style.border_color = Color(0.7, 0.2, 0.0)
	
	var btn_hover = btn_style.duplicate()
	btn_hover.bg_color = Color(1.0, 0.6, 0.2)
	
	var retry_btn = Button.new()
	retry_btn.text = "PLAY AGAIN"
	retry_btn.custom_minimum_size = Vector2(350, 75)
	retry_btn.add_theme_font_size_override("font_size", 38)
	retry_btn.add_theme_stylebox_override("normal", btn_style)
	retry_btn.add_theme_stylebox_override("hover", btn_hover)
	retry_btn.add_theme_stylebox_override("pressed", btn_hover)
	retry_btn.pressed.connect(func(): 
		restart_game()
	)
	go_vbox.add_child(retry_btn)
	
	var go_store_btn = Button.new()
	go_store_btn.text = "HERO STORE"
	go_store_btn.custom_minimum_size = Vector2(350, 75)
	go_store_btn.add_theme_font_size_override("font_size", 38)
	go_store_btn.add_theme_stylebox_override("normal", btn_style)
	go_store_btn.add_theme_stylebox_override("hover", btn_hover)
	go_store_btn.add_theme_stylebox_override("pressed", btn_hover)
	go_store_btn.pressed.connect(func():
		game_over_screen.hide()
		_open_store()
	)
	go_vbox.add_child(go_store_btn)
	
	var quit_btn = Button.new()
	quit_btn.text = "QUIT"
	quit_btn.custom_minimum_size = Vector2(350, 75)
	quit_btn.add_theme_font_size_override("font_size", 38)
	
	# زر الخروج بلون أحمر
	var quit_style = btn_style.duplicate()
	quit_style.bg_color = Color(0.8, 0.1, 0.1)
	quit_style.border_color = Color(0.5, 0.0, 0.0)
	var quit_hover = quit_style.duplicate()
	quit_hover.bg_color = Color(1.0, 0.2, 0.2)
	
	quit_btn.add_theme_stylebox_override("normal", quit_style)
	quit_btn.add_theme_stylebox_override("hover", quit_hover)
	quit_btn.add_theme_stylebox_override("pressed", quit_hover)
	quit_btn.pressed.connect(func(): get_tree().quit())
	go_vbox.add_child(quit_btn)

	# 4. Store Screen (3D Heroes)
	store_screen = ColorRect.new()
	store_screen.color = Color(0.05, 0.05, 0.1, 1.0) # Solid nice dark blue background for the store
	store_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	store_screen.hide()
	add_child(store_screen)
	
	var store_title = Label.new()
	store_title.text = "HEROES"
	store_title.label_settings = big_font
	store_title.anchor_left = 0.0
	store_title.anchor_right = 1.0
	store_title.anchor_top = 0.02
	store_title.anchor_bottom = 0.12
	store_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	store_screen.add_child(store_title)
	
	var store_back_btn = Button.new()
	store_back_btn.text = "BACK"
	store_back_btn.add_theme_font_size_override("font_size", 40)
	store_back_btn.anchor_left = 0.05
	store_back_btn.anchor_top = 0.02
	store_back_btn.anchor_right = 0.2
	store_back_btn.anchor_bottom = 0.12
	store_back_btn.pressed.connect(func(): 
		store_screen.hide()
		_refresh_start_hero_preview()
		start_screen.show()
	)
	store_screen.add_child(store_back_btn)
	
	store_total_coins_lbl = Label.new()
	store_total_coins_lbl.label_settings = big_font.duplicate()
	store_total_coins_lbl.label_settings.font_size = 50
	store_total_coins_lbl.label_settings.font_color = Color(1.0, 0.85, 0.2)
	store_total_coins_lbl.label_settings.outline_size = 12
	store_total_coins_lbl.anchor_left = 0.7
	store_total_coins_lbl.anchor_right = 0.95
	store_total_coins_lbl.anchor_top = 0.02
	store_total_coins_lbl.anchor_bottom = 0.12
	store_total_coins_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	store_total_coins_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	store_screen.add_child(store_total_coins_lbl)
	
	# Create ScrollContainer
	var scroll = ScrollContainer.new()
	scroll.anchor_left = 0.05
	scroll.anchor_right = 0.95
	scroll.anchor_top = 0.15
	scroll.anchor_bottom = 0.95
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	store_screen.add_child(scroll)
	
	# Create GridContainer
	var grid = GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 20)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	
	# Create SINGLE reusable SubViewportContainer & SubViewport
	store_svc = SubViewportContainer.new()
	store_svc.stretch = true
	store_svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	store_sv = SubViewport.new()
	store_sv.transparent_bg = true
	store_sv.own_world_3d = true
	store_sv.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	
	var store_env = Environment.new()
	store_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	store_env.ambient_light_color = Color(0.2, 0.2, 0.3)
	store_env.glow_enabled = true
	store_env.glow_intensity = 1.5
	store_env.glow_bloom = 0.2
	store_env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	
	var world = World3D.new()
	world.environment = store_env
	store_sv.world_3d = world
	store_svc.add_child(store_sv)
	
	var cam = Camera3D.new()
	cam.fov = 45.0 
	cam.position = Vector3(0, 1.1, 1.8) 
	cam.current = true
	store_sv.add_child(cam)
	
	var particles = GPUParticles3D.new()
	var p_mat = StandardMaterial3D.new()
	p_mat.emission_enabled = true
	p_mat.emission = Color(1.0, 0.7, 0.2)
	p_mat.emission_energy_multiplier = 4.0
	p_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	p_mat.albedo_color = Color(1, 1, 1, 0.8)
	p_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	p_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	
	var p_mesh = QuadMesh.new()
	p_mesh.size = Vector2(0.04, 0.04)
	p_mesh.material = p_mat
	particles.draw_pass_1 = p_mesh
	particles.amount = 30
	particles.lifetime = 3.0
	
	var pm = ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(1.0, 1.0, 0.5)
	pm.gravity = Vector3(0, 0.5, 0)
	pm.initial_velocity_min = 0.1
	pm.initial_velocity_max = 0.3
	pm.scale_min = 0.5
	pm.scale_max = 1.5
	particles.process_material = pm
	particles.position = Vector3(0, 1.0, -0.5) 
	store_sv.add_child(particles)
	
	var light = DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-15, 30, 0)
	light.light_color = Color(1.0, 0.8, 0.6)
	light.light_energy = 1.5
	store_sv.add_child(light)
	
	var rim = DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-30, -150, 0)
	rim.light_color = Color(0.3, 0.6, 1.0)
	rim.light_energy = 2.0
	store_sv.add_child(rim)
	
	store_hero_anchor = Node3D.new()
	store_sv.add_child(store_hero_anchor)
	
	card_nodes.clear()
	card_border_panels.clear()
	card_styles.clear()
	
	var global = get_node_or_null("/root/Global")
	var initial_idx = 0
	if global and global.get("selected_hero_path") != null:
		var found_idx = hero_paths.find(global.selected_hero_path)
		if found_idx != -1:
			initial_idx = found_idx
			
	# Populate Grid with lightweight UI cards
	for i in range(hero_paths.size()):
		var path = hero_paths[i]
		var name_part = path.get_file().get_basename().to_upper()
		if name_part == "RUNNING2":
			name_part = "DEFAULT"
			
		var card = PanelContainer.new()
		card.custom_minimum_size = Vector2(280, 400)
		
		var style = StyleBoxFlat.new()
		style.bg_color = Color(0.05, 0.05, 0.1, 1.0)
		style.corner_radius_top_left = 15
		style.corner_radius_top_right = 15
		style.corner_radius_bottom_left = 15
		style.corner_radius_bottom_right = 15
		style.shadow_color = Color(1.0, 0.4, 0.0, 0.4)
		style.shadow_size = 15
		
		card.add_theme_stylebox_override("panel", style)
		grid.add_child(card)
		
		# Name Tag at bottom
		var lbl_container = PanelContainer.new()
		var lbl_style = StyleBoxFlat.new()
		lbl_style.bg_color = Color(0, 0, 0, 0.8)
		lbl_style.corner_radius_bottom_left = 12
		lbl_style.corner_radius_bottom_right = 12
		lbl_style.content_margin_top = 10
		lbl_style.content_margin_bottom = 10
		lbl_container.add_theme_stylebox_override("panel", lbl_style)
		lbl_container.size_flags_vertical = Control.SIZE_SHRINK_END
		
		var lbl = Label.new()
		lbl.text = name_part
		lbl.label_settings = big_font.duplicate()
		lbl.label_settings.font_size = 28
		lbl.label_settings.font_color = Color(1.0, 0.8, 0.2)
		lbl.label_settings.outline_color = Color(0.4, 0.1, 0.0, 1)
		lbl.label_settings.outline_size = 4
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl_container.add_child(lbl)
		card.add_child(lbl_container)
		
		# Border Panel
		var border_panel = Panel.new()
		border_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var border_style = StyleBoxFlat.new()
		border_style.bg_color = Color(0, 0, 0, 0)
		border_style.border_width_bottom = 6
		border_style.border_width_top = 6
		border_style.border_width_left = 6
		border_style.border_width_right = 6
		border_style.border_color = Color(1.0, 0.5, 0.0, 1.0)
		border_style.corner_radius_top_left = 15
		border_style.corner_radius_top_right = 15
		border_style.corner_radius_bottom_left = 15
		border_style.corner_radius_bottom_right = 15
		border_panel.add_theme_stylebox_override("panel", border_style)
		card.add_child(border_panel)
		
		var btn = Button.new()
		btn.flat = true
		var card_idx = i
		btn.pressed.connect(func():
			_on_hero_card_clicked(card_idx)
		)
		
		card.pivot_offset = card.custom_minimum_size / 2.0
		
		btn.mouse_entered.connect(func():
			style.bg_color = Color(0.15, 0.1, 0.2)
			var tw = card.create_tween()
			tw.tween_property(card, "scale", Vector2(1.05, 1.05), 0.2).set_trans(Tween.TRANS_SINE)
		)
		btn.mouse_exited.connect(func():
			style.bg_color = Color(0.05, 0.05, 0.1)
			var tw = card.create_tween()
			tw.tween_property(card, "scale", Vector2(1.0, 1.0), 0.2).set_trans(Tween.TRANS_SINE)
		)
		card.add_child(btn)
		
		card_nodes.append(card)
		card_border_panels.append(border_panel)
		card_styles.append(style)
		
	# Select initial character preview
	_select_hero_card(initial_idx)

func _open_store():
	var global = get_node_or_null("/root/Global")
	if global:
		if global.get("selected_hero_path") != null:
			var idx = hero_paths.find(global.selected_hero_path)
			if idx != -1:
				_select_hero_card(idx)
		if store_total_coins_lbl:
			store_total_coins_lbl.text = "TOTAL COINS: " + str(global.total_coins)
	store_screen.show()

func _close_store():
	store_screen.hide()

func _on_hero_card_clicked(idx: int):
	if current_hero_idx == idx:
		# Double-tap / re-tap selected card confirms and launches gameplay immediately
		store_screen.hide()
		_on_play_pressed()
	else:
		_select_hero_card(idx)

func _select_hero_card(idx: int):
	if idx < 0 or idx >= hero_paths.size():
		return
	current_hero_idx = idx
	var path = hero_paths[idx]
	var global = get_node_or_null("/root/Global")
	if global:
		global.selected_hero_path = path
		
	# Update visual highlights on all cards
	for i in range(card_nodes.size()):
		var border = card_border_panels[i].get_theme_stylebox("panel") as StyleBoxFlat
		var style = card_styles[i]
		if i == idx:
			if border:
				border.border_color = Color(1.0, 0.9, 0.2, 1.0)
			if style:
				style.shadow_color = Color(1.0, 0.9, 0.2, 0.6)
				style.shadow_size = 25
		else:
			if border:
				border.border_color = Color(1.0, 0.5, 0.0, 1.0)
			if style:
				style.shadow_color = Color(1.0, 0.4, 0.0, 0.4)
				style.shadow_size = 15
				
	# Move single SubViewportContainer to selected card behind text and border
	var target_card = card_nodes[idx]
	if store_svc.get_parent() != target_card:
		if store_svc.get_parent() != null:
			store_svc.get_parent().remove_child(store_svc)
		target_card.add_child(store_svc)
		target_card.move_child(store_svc, 0)
		
	# Clean up previous character preview model before loading another
	store_character = null
	for child in store_hero_anchor.get_children():
		store_hero_anchor.remove_child(child)
		child.queue_free()
		
	# Load selected character model on demand
	var scene = load(path)
	if not scene:
		return
		
	var hero = scene.instantiate()
	store_hero_anchor.add_child(hero)
	
	# Mathematical Bounds Normalization (Height 1.6m, centered at camera height 1.1)
	var max_y = -100.0
	var min_y = 100.0
	var meshes = hero.find_children("*", "VisualInstance3D", true)
	for m in meshes:
		var aabb = m.get_aabb()
		if aabb.size.y > 0.01:
			var p1 = aabb.position.y
			var p2 = aabb.position.y + aabb.size.y
			if p2 > max_y: max_y = p2
			if p1 < min_y: min_y = p1
			
	if max_y > min_y and (max_y - min_y) > 0.1:
		var h = max_y - min_y
		var s = 1.6 / h
		var center_y = (max_y + min_y) / 2.0
		var y_offset = 1.1 - (center_y * s)
		store_hero_anchor.scale = Vector3(s, s, s)
		store_hero_anchor.position = Vector3(0, y_offset, 0)
	else:
		store_hero_anchor.scale = Vector3(1.0, 1.0, 1.0)
		store_hero_anchor.position = Vector3(0, 0.3, 0)
		
	store_hero_anchor.rotation_degrees = Vector3(0, 15, 0)
	store_character = store_hero_anchor
	
	if global and global.has_method("apply_master_run_animation"):
		global.apply_master_run_animation(hero)
		var ap = _find_anim_player_in_node(hero)
		if ap:
			ap.advance(0.3)
			ap.pause()

func _find_anim_player_in_node(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for child in node.get_children():
		var found = _find_anim_player_in_node(child)
		if found:
			return found
	return null

func _on_heroes_pressed():
	start_screen.hide()
	_open_store()

func _get_main_world() -> Node:
	if get_parent() and get_parent().has_method("reset_world"):
		return get_parent()
	return get_node_or_null("/root/MainWorld")

func _get_player() -> Node:
	var mw = _get_main_world()
	if mw:
		var p = mw.get_node_or_null("player")
		if p: return p
	var p2 = get_node_or_null("../player")
	if p2:
		return p2
	return get_node_or_null("/root/MainWorld/player")

func _on_play_pressed():
	current_state = GameState.PLAYING
	get_tree().paused = false
	_update_screens()
	
	var main_world = _get_main_world()
	if main_world and main_world.has_method("reset_world"):
		main_world.reset_world()
		
	# Load the selected hero dynamically!
	var player = _get_player()
	if player and player.has_method("load_selected_hero"):
		player.load_selected_hero()

func _on_exit_pressed():
	get_tree().quit()

func trigger_game_over(final_score: int):
	if current_state == GameState.GAME_OVER:
		return
	current_state = GameState.GAME_OVER
	if final_score_label:
		final_score_label.text = "SCORE: %d" % final_score
	_update_screens()
	get_tree().paused = true

func restart_game() -> void:
	game_over_screen.hide()
	pause_screen.hide()
	current_state = GameState.PLAYING
	get_tree().paused = false
	_update_screens()
	
	var main_world = _get_main_world()
	if main_world and main_world.has_method("reset_world"):
		main_world.reset_world()
	else:
		var player = _get_player()
		if player and player.has_method("reset_for_new_game"):
			player.reset_for_new_game()
			
	reset_hud()

func return_to_main_menu() -> void:
	pause_screen.hide()
	game_over_screen.hide()
	store_screen.hide()
	current_state = GameState.START
	get_tree().paused = true
	_update_screens()
	
	var main_world = _get_main_world()
	if main_world and main_world.has_method("reset_world"):
		main_world.reset_world()
	else:
		var player = _get_player()
		if player and player.has_method("reset_for_new_game"):
			player.reset_for_new_game()
			
	reset_hud()

func reset_hud() -> void:
	if score_label:
		score_label.text = "SCORE: 000000"
	if distance_label:
		distance_label.text = "DISTANCE: 0.0 KM"
	if coins_label:
		coins_label.text = "0"
	if magnet_label:
		magnet_label.text = ""
	if shield_label:
		shield_label.text = ""
	if menu_total_coins_lbl:
		var gl = get_node_or_null("/root/Global")
		if gl:
			menu_total_coins_lbl.text = str(gl.total_coins)

func _input(event):
	if current_state == GameState.START:
		if event.is_action_pressed("ui_accept"): # Spacebar
			_on_play_pressed()
			
	elif current_state == GameState.PLAYING:
		if event.is_action_pressed("ui_cancel"): # Esc
			current_state = GameState.PAUSED
			get_tree().paused = true
			_update_screens()
			
	elif current_state == GameState.PAUSED:
		if event.is_action_pressed("ui_cancel"): # Esc
			current_state = GameState.PLAYING
			get_tree().paused = false
			_update_screens()
			
	elif current_state == GameState.GAME_OVER:
		if event is InputEventKey and event.keycode == KEY_R and event.pressed:
			restart_game()

func _refresh_start_hero_preview() -> void:
	if not start_hero_anchor or not is_instance_valid(start_hero_anchor):
		return
	var global = get_node_or_null("/root/Global")
	var hero_path := "res://Running2.fbx"
	if global and global.get("selected_hero_path") is String and not global.selected_hero_path.is_empty():
		hero_path = global.selected_hero_path
	if hero_path == start_hero_loaded_path and start_hero_anchor.get_child_count() > 0:
		return

	for child in start_hero_anchor.get_children():
		start_hero_anchor.remove_child(child)
		child.queue_free()
	start_hero_loaded_path = ""

	var hero_scene: PackedScene = null
	if global and global.has_method("get_hero_scene"):
		hero_scene = global.get_hero_scene(hero_path)
	else:
		hero_scene = load(hero_path) as PackedScene
	if not hero_scene and hero_path != "res://Running2.fbx":
		hero_path = "res://Running2.fbx"
		if global and global.has_method("get_hero_scene"):
			hero_scene = global.get_hero_scene(hero_path)
		else:
			hero_scene = load(hero_path) as PackedScene
	if not hero_scene:
		return

	var start_player = hero_scene.instantiate()
	start_hero_anchor.add_child(start_player)

	# Normalize hero height to ~1.6m centered vertically in start_vp
	var max_y := -100.0
	var min_y := 100.0
	for m in start_player.find_children("*", "VisualInstance3D", true):
		var aabb = m.get_aabb()
		if aabb.size.y > 0.01:
			max_y = max(max_y, aabb.position.y + aabb.size.y)
			min_y = min(min_y, aabb.position.y)
	if max_y > min_y and (max_y - min_y) > 0.1:
		var s := 1.6 / (max_y - min_y)
		var center_y := (max_y + min_y) / 2.0
		start_player.scale = Vector3(s, s, s)
		start_player.position = Vector3(0.0, 0.6 - (center_y * s), 0.0)
	else:
		start_player.scale = Vector3.ONE
		start_player.position = Vector3.ZERO

	if global and global.has_method("apply_master_run_animation"):
		global.apply_master_run_animation(start_player)
	start_hero_loaded_path = hero_path

func _update_screens():
	if current_state == GameState.START:
		_refresh_start_hero_preview()
	start_screen.visible = (current_state == GameState.START)
	pause_screen.visible = (current_state == GameState.PAUSED)
	game_over_screen.visible = (current_state == GameState.GAME_OVER)
	
	var hud_left = get_node_or_null("HUD_Left")
	var hud_right = get_node_or_null("HUD_Right")
	if hud_left and hud_right:
		if current_state == GameState.START:
			hud_left.hide()
			hud_right.hide()
		else:
			hud_left.show()
			hud_right.show()
			
	var global = get_node_or_null("/root/Global")
	var tc = global.total_coins if global else 0
	if menu_total_coins_lbl:
		menu_total_coins_lbl.text = "TOTAL COINS: " + str(tc)
	if store_total_coins_lbl:
		store_total_coins_lbl.text = "TOTAL COINS: " + str(tc)

func update_hud(score: int, distance: float, coins: int, magnet_time: float = 0.0, shield_time: float = 0.0):
	if score_label:
		score_label.text = "SCORE: %06d" % score
	if distance_label:
		distance_label.text = "DISTANCE: %.1f KM" % (distance / 1000.0)
	if coins_label:
		coins_label.text = "COINS: %d" % coins
		
	if magnet_label:
		if magnet_time > 0:
			magnet_label.text = "MAGNET: %.1fs" % magnet_time
		else:
			magnet_label.text = ""
			
	if shield_label:
		if shield_time > 0:
			shield_label.text = "SHIELD: %.1fs" % shield_time
		else:
			shield_label.text = ""

func _process(delta: float) -> void:
	if store_character != null and store_screen != null and store_screen.visible:
		store_character.rotation_degrees.y += 45.0 * delta
