class_name InputForensicOverlay
extends Control

## Forensic Diagnostic Overlay for Task 13.5
## Observes input events without consuming or modifying them.
## Displays live on-screen telemetry and logs forensic stream to file.

static var instance: InputForensicOverlay = null

var log_file_path: String = "D:/سباق دراجات/CityV2_Review/forensic_input_stream.log"
var log_file: FileAccess = null

var mouse_motion_count: int = 0
var mouse_button_count: int = 0
var screen_touch_count: int = 0
var screen_drag_count: int = 0
var key_count: int = 0

var last_mouse_event_info: String = "None"
var last_touch_event_info: String = "None"
var last_hero_yaw_pitch: String = "Yaw: 0.0 | Pitch: -0.22"

var label: Label = null

func _ready() -> void:
	instance = self
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false # Hidden by default for clean gameplay (Task 16.1 Phase 6). Toggle with F3 or ~
	
	# Open log file
	log_file = FileAccess.open(log_file_path, FileAccess.WRITE)
	if log_file:
		log_file.store_line("=== TASK 13.5 FORENSIC INPUT STREAM LOG ===")
		log_file.store_line("Timestamp: " + Time.get_datetime_string_from_system())
		log_file.flush()

	# Create on-screen diagnostic label
	label = Label.new()
	label.name = "DiagnosticLabel"
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.offset_left = 16.0
	label.offset_top = 70.0
	label.offset_right = 760.0
	label.offset_bottom = 300.0
	
	# Background style for readability
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.08, 0.82)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(8)
	label.add_theme_stylebox_override("normal", style)
	label.add_theme_font_size_override("font_size", 13)
	add_child(label)
	
	_update_display()

func _exit_tree() -> void:
	if log_file:
		log_file.close()
		log_file = null
	if instance == self:
		instance = null

func _input(event: InputEvent) -> void:
	# Manual diagnostic toggle for Task 16.1 Phase 6
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F3 or event.keycode == KEY_QUOTELEFT:
			visible = not visible

	# Passive observation only — DO NOT consume event!
	if event is InputEventMouseMotion:
		mouse_motion_count += 1
		last_mouse_event_info = "rel: %s | pos: %s | mode: %d" % [str(event.relative), str(event.position), Input.mouse_mode]
		_log_entry("OBSERVED_MOUSE_MOTION", last_mouse_event_info)
	elif event is InputEventMouseButton:
		mouse_button_count += 1
		_log_entry("OBSERVED_MOUSE_BUTTON", "btn: %d | pressed: %s | pos: %s" % [event.button_index, str(event.pressed), str(event.position)])
	elif event is InputEventScreenTouch:
		screen_touch_count += 1
		var region := "RIGHT_CAMERA" if event.position.x >= get_viewport().get_visible_rect().size.x * 0.45 else "LEFT_JOYSTICK"
		last_touch_event_info = "idx: %d | pressed: %s | pos: %s | region: %s" % [event.index, str(event.pressed), str(event.position), region]
		_log_entry("OBSERVED_SCREEN_TOUCH", last_touch_event_info)
	elif event is InputEventScreenDrag:
		screen_drag_count += 1
		var region := "RIGHT_CAMERA" if event.position.x >= get_viewport().get_visible_rect().size.x * 0.45 else "LEFT_JOYSTICK"
		last_touch_event_info = "idx: %d | rel: %s | pos: %s | region: %s" % [event.index, str(event.relative), str(event.position), region]
		_log_entry("OBSERVED_SCREEN_DRAG", last_touch_event_info)
	elif event is InputEventKey:
		key_count += 1

func record_camera_action(source: String, detail: String) -> void:
	_log_entry("CAMERA_ACTION_" + source, detail)
	_update_display()

func _log_entry(category: String, msg: String) -> void:
	var line := "[%d ms] [%s] %s" % [Time.get_ticks_msec(), category, msg]
	if log_file:
		log_file.store_line(line)
		log_file.flush()

func _process(_delta: float) -> void:
	_update_display()

func _update_display() -> void:
	if label == null:
		return
	var vp := get_viewport()
	var cam: Camera3D = vp.get_camera_3d() if vp else null
	var cam_path: String = str(cam.get_path()) if cam != null else "NULL"
	var cam_rot: String = str(cam.global_rotation) if cam != null else "NULL"
	
	var mode_name := "UNKNOWN"
	match Input.mouse_mode:
		Input.MOUSE_MODE_VISIBLE: mode_name = "VISIBLE (0)"
		Input.MOUSE_MODE_HIDDEN: mode_name = "HIDDEN (1)"
		Input.MOUSE_MODE_CAPTURED: mode_name = "CAPTURED (2)"
		Input.MOUSE_MODE_CONFINED: mode_name = "CONFINED (3)"
		Input.MOUSE_MODE_CONFINED_HIDDEN: mode_name = "CONFINED_HIDDEN (4)"

	label.text = (
		"=== TASK 13.5 FORENSIC INPUT OVERLAY ===\n" +
		"Active Camera: %s (current: %s)\n" % [cam_path, str(cam.current) if cam else "false"] +
		"Camera Rot: %s | Input.mouse_mode: %s\n" % [cam_rot, mode_name] +
		"Events Seen: MouseMotion: %d | MouseButton: %d | ScreenTouch: %d | ScreenDrag: %d | Keys: %d\n" % [
			mouse_motion_count, mouse_button_count, screen_touch_count, screen_drag_count, key_count
		] +
		"Last Mouse: %s\n" % [last_mouse_event_info] +
		"Last Touch: %s\n" % [last_touch_event_info] +
		"Hero Cam Values: %s\n" % [last_hero_yaw_pitch]
	)
