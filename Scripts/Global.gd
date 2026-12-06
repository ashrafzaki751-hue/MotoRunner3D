extends Node

# 0: أزرار (Buttons), 1: سحب (Swipe), 2: إمالة الهاتف (Tilt)
var control_type: int = 0
var score: int = 0 # Current run score

var total_coins: int = 0
var high_score: float = 0.0
const SAVE_FILE = "user://moto_save.dat"

# مسار الشخصية المختارة حالياً (البطل الأساسي كافتراضي)
var selected_hero_path: String = "res://Running2.fbx"

var master_run_anim: Animation = null
var master_skeleton_path: String = ""

var sfx_players: Dictionary = {}
var _last_sfx_ms: Dictionary = {}

func _ensure_audio_buses() -> void:
	for bus_def in [
		{"name": "Music", "db": -8.0},
		{"name": "SFX", "db": -4.0},
		{"name": "Ambient", "db": -10.0}
	]:
		var idx := AudioServer.get_bus_index(bus_def["name"])
		if idx == -1:
			idx = AudioServer.bus_count
			AudioServer.add_bus(idx)
			AudioServer.set_bus_name(idx, bus_def["name"])
			AudioServer.set_bus_send(idx, "Master")
		AudioServer.set_bus_volume_db(idx, bus_def["db"])

func _ready():
	_ensure_audio_buses()
	load_game()
	
	# Load sound effects
	var audio_files = {
		"coin": "res://Assets/Audio/coin.mp3",
		"crash": "res://Assets/Audio/crash.mp3",
		"game_over": "res://Assets/Audio/gameover.mp3",
		"magnet": "res://Assets/Audio/balloon.mp3",
		"balloon": "res://Assets/Audio/balloon.mp3",
	}
	for key in audio_files:
		var player = AudioStreamPlayer.new()
		player.stream = load(audio_files[key])
		player.bus = "SFX"
		if key == "crash":
			player.volume_db = -4.0
		elif key == "coin":
			player.volume_db = -6.0
		add_child(player)
		sfx_players[key] = player

func play_sfx(sound_name: String):
	if sfx_players.has(sound_name):
		var now := Time.get_ticks_msec()
		var prev := int(_last_sfx_ms.get(sound_name, 0))
		if now - prev < 140:
			return
		_last_sfx_ms[sound_name] = now
		sfx_players[sound_name].play()

func save_game():
	var file = FileAccess.open(SAVE_FILE, FileAccess.WRITE)
	if file:
		var data = {
			"total_coins": total_coins,
			"high_score": high_score
		}
		file.store_var(data)
		file.close()

func load_game():
	if FileAccess.file_exists(SAVE_FILE):
		var file = FileAccess.open(SAVE_FILE, FileAccess.READ)
		if file:
			var data = file.get_var()
			if typeof(data) == TYPE_DICTIONARY:
				total_coins = data.get("total_coins", 0)
				high_score = data.get("high_score", 0.0)
			file.close()


# ذاكرة تخزين مؤقتة (Cache) لملفات الشخصيات لمنع التهنيج عند إعادة تشغيل اللعبة
var hero_cache: Dictionary = {}

func get_hero_scene(path: String) -> PackedScene:
	if not hero_cache.has(path):
		hero_cache[path] = load(path)
	return hero_cache[path]
func apply_master_run_animation(target_character: Node):
	_fix_materials(target_character)
	
	# 1. استخراج الأنيميشن الأساسي مرة واحدة فقط
	if not master_run_anim:
		var base_scene = load("res://Running2.fbx")
		if base_scene:
			var base_inst = base_scene.instantiate()
			var base_ap = _find_node_by_class(base_inst, "AnimationPlayer")
			if base_ap:
				var anims = base_ap.get_animation_list()
				var target_anim = ""
				for a in anims:
					var a_lower = a.to_lower()
					if a != "RESET" and "t-pose" not in a_lower:
						target_anim = a
						if "run" in a_lower or "mixamo" in a_lower:
							break
							
				if target_anim != "":
					var original = base_ap.get_animation(target_anim)
					if original:
						master_run_anim = original.duplicate()
						master_run_anim.loop_mode = Animation.LOOP_LINEAR
						if master_run_anim.length > 0.1:
							master_run_anim.length -= 0.05
				# العثور على مسار الهيكل العظمي في الشخصية الأصلية
				var base_skel = _find_node_by_class(base_inst, "Skeleton3D")
				if base_skel and base_ap:
					master_skeleton_path = str(base_ap.get_path_to(base_skel))
			base_inst.queue_free()

	if not master_run_anim:
		return # فشل العثور على أنيميشن أساسي
		
	# 2. تجهيز البطل الجديد
	var target_ap = _find_node_by_class(target_character, "AnimationPlayer")
	if not target_ap:
		target_ap = AnimationPlayer.new()
		target_character.add_child(target_ap)
		target_ap.root_node = target_ap.get_path_to(target_character)
		
	var target_skel = _find_node_by_class(target_character, "Skeleton3D")
	if not target_skel:
		return # هذا البطل لا يمتلك هيكل عظمي 3D!
		
	var root_node = target_ap.get_node(target_ap.root_node)
	if not root_node:
		root_node = target_character
		
	var target_skel_path = str(root_node.get_path_to(target_skel))
	
	# اكتشاف بادئة العظام (Prefix) للشخصية الأصلية والشخصية الجديدة
	# لأن موقع Mixamo أحياناً يضع اسم الشخصية كبادئة للعظام مثل Aj_Hips أو mixamorig_Hips
	var target_prefix = ""
	for b in range(target_skel.get_bone_count()):
		var b_name = target_skel.get_bone_name(b)
		if "Hips" in b_name:
			target_prefix = b_name.replace("Hips", "")
			break
			
	var source_prefix = ""
	for i in range(master_run_anim.get_track_count()):
		var path = master_run_anim.track_get_path(i)
		var bone_name = path.get_subname(0) if path.get_subname_count() > 0 else ""
		if "Hips" in bone_name:
			source_prefix = bone_name.replace("Hips", "")
			break

	var new_anim = master_run_anim.duplicate()
	for i in range(new_anim.get_track_count()):
		var old_path = new_anim.track_get_path(i)
		var subnames = ""
		for j in range(old_path.get_subname_count()):
			if j > 0: subnames += ":"
			var sn = old_path.get_subname(j)
			if source_prefix != "" and sn.begins_with(source_prefix):
				sn = sn.replace(source_prefix, target_prefix)
			subnames += sn
			
		var new_path_str = target_skel_path
		if new_path_str == "":
			new_path_str = "."
			
		if subnames != "":
			new_path_str += ":" + subnames
			
		new_anim.track_set_path(i, NodePath(new_path_str))
			
	var lib = null
	if target_ap.has_animation_library("custom"):
		lib = target_ap.get_animation_library("custom")
	else:
		lib = AnimationLibrary.new()
		target_ap.add_animation_library("custom", lib)
		
	if lib.has_animation("run_loop"):
		lib.remove_animation("run_loop")
	lib.add_animation("run_loop", new_anim)
	
	target_ap.play("custom/run_loop")

func _find_node_by_class(node: Node, target_class_name: String) -> Node:
	if node.is_class(target_class_name):
		return node
	for child in node.get_children():
		var found = _find_node_by_class(child, target_class_name)
		if found:
			return found
	return null

func _fix_materials(node: Node):
	if node is MeshInstance3D:
		var m = node.mesh
		if m:
			for i in range(m.get_surface_count()):
				var mat = m.surface_get_material(i)
				if mat == null:
					mat = node.get_surface_override_material(i)
				if mat and (mat is StandardMaterial3D or mat is ORMMaterial3D):
					if mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA:
						mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
						mat.alpha_scissor_threshold = 0.5
						mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
	for c in node.get_children():
		_fix_materials(c)
