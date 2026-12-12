class_name InteriorManager
extends Node3D

# Polish item 1: loaded on first interior build, not preloaded — its
# parse (plus texture-generator/door/counter preloads) no longer sits
# in the main scene's load cascade. InteriorType values below are
# InteractiveInterior.InteriorType: CAFE=0 RESTAURANT=1 GROCERY=2 BOUTIQUE=3.
const _INTERIOR_SCRIPT_PATH := "res://Scripts/CityV2/InteractiveInterior.gd"
const _ENTERABLE_SCRIPT_PATH := "res://Scripts/CityV2/EnterableInterior.gd"
var _interior_script: Script = null
var _enterable_script: Script = null

## Central manager for Task 16 Interactive Buildings & Interiors, extended
## in Program 6 Phase 8 with six enterable key buildings (gun shop,
## garage, police station, hospital, house/apartment, hotel lobby) built
## by EnterableInterior, plus NPC + secret overlays on the four legacy
## interiors (cafe/restaurant/grocery/boutique). Owns: distance build/
## free streaming, door enter/exit through TeleportService, counter
## actions (buy hint / repair / fine / heal / rest), hidden secrets,
## HUD prompts (distance-capped — the old nearest-interactable selection
## had no cap, so a ferry prompt showed up inside the cafe), map markers
## and Low-tier quality scaling.

static var instance: InteriorManager = null
static var inside_id: String = "" # enterable id the hero is inside, "" = street
static var _secrets_found: Dictionary = {}
static var markers_enabled: bool = true # minimap door dots (A/B perf toggle) # id -> true (session; story worker: persist)

@export var hero_path: NodePath = NodePath("../HeroV3")

var _hero: Node3D = null
var _interiors: Array = []
# Polish item 1 (slow start): interiors are distance-built. All four sit
# 700 m+ from the Financial spawn and only become visible at 42 m
# (set_streamed_state), yet all four were built inside _ready. Each now
# builds when the hero first comes within BUILD_DIST (hundreds of metres
# before it can be seen or entered) and stays built, as before.
const _BUILD_DIST: float = 320.0
var _pending_defs: Array = []
var _build_check_timer: float = 0.0
var _registered_interactables: Dictionary = {} # Object -> {prompt, radius}
var _active_interactable: Object = null

# Phase 8 enterable buildings.
var _enterables: Array = [] # EnterableInterior nodes (shells always present)
var _return_pos := Vector3.ZERO
var _return_yaw := 0.0
var _transition_busy := false
var _quality_hooked := false
var _quality_level := 1
var _line_idx: Dictionary = {} # building id -> dialogue line cursor
var _legacy_overlays: Array = [] # {root, npc, secret, secret_id, secret_pos}
var _time := 0.0

# HUD Elements
var _prompt_btn: Button = null
var _feedback_label: Label = null
var _feedback_timer: float = 0.0

static func register_interactable(obj: Object, prompt: String, radius: float = 4.5) -> void:
	if instance:
		instance._registered_interactables[obj] = {"prompt": prompt, "radius": radius}

static func unregister_interactable(obj: Object) -> void:
	if instance:
		instance._registered_interactables.erase(obj)
		if instance._active_interactable == obj:
			instance._active_interactable = null

static func update_prompt(obj: Object, prompt: String) -> void:
	if instance and instance._registered_interactables.has(obj):
		instance._registered_interactables[obj]["prompt"] = prompt

static func show_feedback(msg: String) -> void:
	if instance:
		instance._display_feedback(msg)

static func is_inside(id: String) -> bool:
	return inside_id == id

static func secret_found(id: String) -> bool:
	return bool(_secrets_found.get(id, false))

static func secrets_found_ids() -> Array:
	var out: Array = []
	for k in _secrets_found.keys():
		out.append(k)
	out.sort()
	return out

## Phase 9: restore persisted secret state (story/save load). Hides
## already-built secret props so restored finds never reappear.
static func set_secrets_found(ids: Array) -> void:
	_secrets_found.clear()
	for id in ids:
		_secrets_found[str(id)] = true
	if instance:
		for e in instance._enterables:
			e.def["secret_found"] = secret_found(str(e.def["id"]))
			if e.built and secret_found(str(e.def["id"])) \
					and e.has_method("hide_secret"):
				e.hide_secret()
		for ov in instance._legacy_overlays:
			if secret_found(str(ov["id"])):
				(ov["secret"] as MeshInstance3D).visible = false

func _enter_tree() -> void:
	instance = self

func _exit_tree() -> void:
	if instance == self:
		instance = null
	inside_id = ""

func _ready() -> void:
	_hero = get_node_or_null(hero_path)
	_pending_defs = _interior_defs()
	_create_hud_ui()
	_spawn_enterable_shells()
	_update_pending_builds() # builds immediately if spawned next to one

## -----------------------------------------------------------------------------
## 1. LEGACY INTERIORS (cafe / restaurant / grocery / boutique)
## -----------------------------------------------------------------------------
func _interior_defs() -> Array:
	return [
		{
			"type": 0, "id": "cafe",
			"name": "مقهى الشاطئ (Coastal Cafe)",
			"pos": Vector3(-434.6, 0.22, -921.0),
			"rot_y": -90.0
		},
		{
			"type": 1, "id": "restaurant",
			"name": "مطعم المأكولات البحرية (Seafood Restaurant)",
			"pos": Vector3(-534.6, 0.22, -921.0),
			"rot_y": -90.0
		},
		{
			"type": 2, "id": "grocery",
			"name": "سوبرماركت التموينات (Fresh Market & Grocery)",
			"pos": Vector3(-165.4, 0.24, -179.0),
			"rot_y": 90.0
		},
		{
			"type": 3, "id": "boutique",
			"name": "بوتيك الأزياء العصرية (Fashion Boutique)",
			"pos": Vector3(-134.6, 0.24, -179.0),
			"rot_y": -90.0
		}
	]

func _build_interior(d: Dictionary) -> void:
	if _interior_script == null:
		_interior_script = load(_INTERIOR_SCRIPT_PATH)
	var interior: Node3D = _interior_script.new()
	interior.name = "Interior_" + str(d["name"])
	interior.interior_type = d["type"]
	interior.interior_name_ar = d["name"]
	interior.position = d["pos"]
	interior.rotation_degrees.y = d["rot_y"]
	add_child(interior)
	_interiors.append(interior)
	_build_legacy_overlay(interior, d)

func _update_pending_builds() -> void:
	if _pending_defs.is_empty() or not is_instance_valid(_hero):
		return
	var hero_pos: Vector3 = _hero.global_position
	var still_pending: Array = []
	for d in _pending_defs:
		if hero_pos.distance_to(d["pos"]) <= _BUILD_DIST:
			_build_interior(d)
		else:
			still_pending.append(d)
	_pending_defs = still_pending

## Synchronous completion (auto-test harnesses): the old _ready world.
func build_all_now() -> void:
	for d in _pending_defs:
		_build_interior(d)
	_pending_defs.clear()
	for e in _enterables:
		e.build_room()

## Phase 8 overlay on a legacy interior: staff NPC with dialogue hook,
## one hidden secret, Arabic sign + awning on the plain front wall, and
## (cafe/restaurant) a real wood floor over the atlas-collage floor.
## ~4 draw calls, only while the legacy interior is streamed in.
func _build_legacy_overlay(interior: Node3D, d: Dictionary) -> void:
	if _enterable_script == null:
		_enterable_script = load(_ENTERABLE_SCRIPT_PATH)
	var meta := {
		"cafe": {"npc": "الباريستا يوسف", "role": "مقهى الشاطئ", "accent": Color(0.72, 0.45, 0.20),
			"shirt": Color(0.25, 0.20, 0.16), "secret": Vector3(-6.2, 0.55, 10.6), "reward": 200},
		"restaurant": {"npc": "الشيف محمود", "role": "مطعم المأكولات البحرية", "accent": Color(0.16, 0.42, 0.62),
			"shirt": Color(0.94, 0.94, 0.94), "secret": Vector3(6.2, 0.55, 10.6), "reward": 250},
		"grocery": {"npc": "الحاج علي", "role": "سوبرماركت التموينات", "accent": Color(0.20, 0.62, 0.30),
			"shirt": Color(0.30, 0.55, 0.35), "secret": Vector3(-6.0, 0.55, 1.6), "reward": 180},
		"boutique": {"npc": "مدام سحر", "role": "بوتيك الأزياء", "accent": Color(0.72, 0.30, 0.55),
			"shirt": Color(0.55, 0.25, 0.45), "secret": Vector3(6.0, 0.55, 1.6), "reward": 220},
	}
	var m: Dictionary = meta.get(str(d["id"]), meta["cafe"])
	var root := Node3D.new()
	root.name = "Phase8Overlay"
	interior.add_child(root)
	var batch = _enterable_script.Batch.new()
	batch.shade_faces = false
	# Awning + sign band on the front wall (local -Z face).
	batch.box(Vector3(0, 3.18, -0.55), Vector3(5.6, 0.72, 0.28), Color(0.16, 0.14, 0.16))
	batch.box(Vector3(0, 2.80, -0.85), Vector3(4.8, 0.13, 1.5), m["accent"])
	batch.box(Vector3(0, 2.72, -1.58), Vector3(4.6, 0.07, 0.10), Color(m["accent"]) * 1.8)
	for sx in [-2.0, 2.0]:
		batch.cyl(Vector3(sx, 0.30, -0.9), 0.34, 0.6, Color(0.40, 0.30, 0.22), 8)
		batch.cyl(Vector3(sx, 0.85, -0.9), 0.40, 0.65, Color(0.16, 0.44, 0.20), 8)
	var shell_mi: MeshInstance3D = batch.build(_enterable_script.mat_lit(), "OverlayShell")
	root.add_child(shell_mi)
	var label := Label3D.new()
	label.text = str(d["name"]).split(" (")[0]
	label.font_size = 150
	label.pixel_size = 0.0042
	label.modulate = Color(1.0, 0.97, 0.90)
	label.outline_size = 14
	label.outline_modulate = Color(0, 0, 0, 0.75)
	label.position = Vector3(0, 3.18, -0.72)
	label.rotation.y = PI
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(label)
	# Wood floor overlay for cafe/restaurant (shared CC0 texture).
	if str(d["id"]) in ["cafe", "restaurant"]:
		var floor_mi := MeshInstance3D.new()
		floor_mi.name = "WoodFloorOverlay"
		var plane := PlaneMesh.new()
		plane.size = Vector2(14.5, 11.3)
		floor_mi.mesh = plane
		var fmat := StandardMaterial3D.new()
		fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fmat.albedo_texture = _enterable_script.floor_texture("wood")
		fmat.uv1_scale = Vector3(4.5, 3.5, 1.0)
		fmat.albedo_color = Color(0.92, 0.88, 0.84)
		floor_mi.material_override = fmat
		floor_mi.position = Vector3(0, 0.03, 5.8)
		floor_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(floor_mi)
	# Staff NPC behind the counter (counter front at z=8.5, staff z=9.7).
	var npc_def := {
		"id": str(d["id"]), "kind": str(d["id"]), "accent": m["accent"],
		"npc_name": m["npc"], "npc_role": m["role"],
		"npc_colors": [m["shirt"], Color(0.22, 0.22, 0.26), Color(0.85, 0.62, 0.45),
			Color(0.12, 0.10, 0.09)],
		"lines": [],
	}
	var npc_holder: Node3D = _enterable_script.new()
	npc_holder.def = npc_def
	npc_holder._npc_local = Vector3(0.9, 0, 9.7)
	npc_holder._room = root
	npc_holder._build_npc()
	var overlay_npc: Node3D = npc_holder._npc
	npc_holder.free() # builder shell only; NPC node lives under overlay root
	# Secret package.
	var sb = _enterable_script.Batch.new()
	sb.shade_faces = false
	sb.box(Vector3.ZERO, Vector3(0.42, 0.42, 0.42), Color(0.98, 0.78, 0.22) * 1.55, 0.6)
	sb.box(Vector3(0, 0.02, 0), Vector3(0.46, 0.12, 0.46), Color(0.72, 0.30, 0.85) * 1.4, 0.6)
	var secret_mi: MeshInstance3D = sb.build(_enterable_script.mat_unshaded(), "Secret")
	secret_mi.position = m["secret"]
	secret_mi.visible = not secret_found(str(d["id"]))
	root.add_child(secret_mi)
	_legacy_overlays.append({
		"root": root, "interior": interior, "id": str(d["id"]),
		"npc": overlay_npc, "secret": secret_mi,
		"secret_local": m["secret"], "reward": int(m["reward"]),
	})

## -----------------------------------------------------------------------------
## 2. PHASE 8 ENTERABLE KEY BUILDINGS
## -----------------------------------------------------------------------------
static func enterable_defs() -> Array:
	return [
		{"id": "gunshop", "kind": "gunshop", "name_en": "Gun Shop", "name_ar": "محل الأسلحة",
			"pos": Vector3(566.8, 0.24, -170.0), "rot_y": 90.0, "w": 13.0, "d": 10.0, "h": 3.6,
			"floor": "wood", "floor_tint": Color(0.95, 0.90, 0.85),
			"wall": Color(0.78, 0.72, 0.64), "accent": Color(0.72, 0.42, 0.14),
			"sign": Color(0.16, 0.14, 0.18), "shell_wall": Color(0.80, 0.74, 0.66),
			"npc_name": "أبو فادي", "npc_role": "بائع الأسلحة",
			"npc_colors": [Color(0.28, 0.30, 0.22), Color(0.20, 0.20, 0.22),
				Color(0.82, 0.58, 0.42), Color(0.10, 0.09, 0.08)],
			"counter_prompt_en": "Buy weapons & ammo [E]", "counter_prompt": "شراء أسلحة وذخيرة [E]", "secret_reward": 300,
			"lines_en": ["Abu Fadi: Welcome to the shop. Guns on the wall, ammo on the shelves.", "Abu Fadi: Press 6-9 and 0 for the rifle while standing here. Prices are up top.", "Abu Fadi: Watch out for the police outside — they do not joke around."], "lines": ["أبو فادي: أهلاً بيك في المحل. الأسلحة على الحيطة والذخيرة في الرفوف.",
				"أبو فادي: دوس 6 لـ 9 وانت واقف هنا عشان تشتري، والأسعار مكتوبة فوق.",
				"أبو فادي: خلي بالك من الشرطة برّه، دول مش بيهزروا."]},
		{"id": "garage", "kind": "garage", "name_en": "Karim's Auto Workshop", "name_ar": "ورشة كريم لتصليح السيارات",
			"pos": Vector3(-137.5, 0.24, -115.0), "rot_y": 90.0, "w": 15.0, "d": 11.0, "h": 4.2,
			"floor": "concrete", "floor_tint": Color(0.82, 0.94, 1.18),
			"wall": Color(0.72, 0.74, 0.76), "accent": Color(0.16, 0.42, 0.78),
			"sign": Color(0.10, 0.30, 0.62), "shell_wall": Color(0.76, 0.78, 0.80),
			"npc_name": "الأسطى حسن", "npc_role": "ميكانيكي الورشة",
			"npc_colors": [Color(0.16, 0.36, 0.66), Color(0.22, 0.26, 0.34),
				Color(0.80, 0.56, 0.40), Color(0.14, 0.12, 0.10)],
			"counter_prompt_en": "Repair & refuel [E]", "counter_prompt": "تصليح وتزويد بنزين [E]", "secret_reward": 250,
			"lines_en": ["Hassan: That red car has been on the lift since yesterday. Owner vanished.", "Hassan: Flat tire? I will fix you up while you wait.", "Hassan: Old tires stacked out back — nobody ever looks there."], "lines": ["الأسطى حسن: العربية الحمرا دي على الرافعة من امبارح، صاحبها اختفى.",
				"الأسطى حسن: لو عجلتك تعبانة، أنا أظبطهالك وانت واقف.",
				"الأسطى حسن: الكاوتش القديم فوق بعضه ورا، محدش بيدوّر هناك."]},
		{"id": "police", "kind": "police", "name_en": "Downtown Police Station", "name_ar": "مركز شرطة وسط المدينة",
			"pos": Vector3(-137.5, 0.24, -162.0), "rot_y": 90.0, "w": 14.0, "d": 10.0, "h": 3.6,
			"floor": "tiles", "floor_tint": Color(0.88, 0.94, 1.12),
			"wall": Color(0.80, 0.84, 0.90), "accent": Color(0.14, 0.30, 0.72),
			"sign": Color(0.08, 0.20, 0.55), "shell_wall": Color(0.78, 0.82, 0.88),
			"npc_name": "النقيب سامح", "npc_role": "ضابط الاستقبال",
			"npc_colors": [Color(0.14, 0.26, 0.58), Color(0.12, 0.18, 0.38),
				Color(0.84, 0.60, 0.44), Color(0.10, 0.09, 0.08)],
			"counter_prompt_en": "Talk to the officer [E]", "counter_prompt": "التحدث مع الضابط [E]", "secret_reward": 350,
			"lines_en": ["Capt. Sameh: Got stars on you? Pay the fine here and we are done.", "Capt. Sameh: The cells behind me are not for visiting. Stay put.", "Capt. Sameh: Reports on the board — this city never sleeps."], "lines": ["النقيب سامح: لو عليك نجوم، ادفع الغرامة هنا ونخلص.",
				"النقيب سامح: الزنازين ورايا مش للزيارة، خليك في مكانك.",
				"النقيب سامح: البلاغات على اللوحة، المدينة دي مش بتنام."]},
		{"id": "hospital", "kind": "hospital", "name_en": "Downtown Hospital", "name_ar": "مستشفى وسط المدينة",
			"pos": Vector3(-137.5, 0.24, -138.0), "rot_y": 90.0, "w": 14.0, "d": 10.0, "h": 3.6,
			"floor": "marble", "floor_tint": Color(1.02, 1.06, 1.08),
			"wall": Color(0.90, 0.94, 0.94), "accent": Color(0.16, 0.62, 0.55),
			"sign": Color(0.10, 0.55, 0.42), "shell_wall": Color(0.90, 0.92, 0.92),
			"npc_name": "الممرضة ندى", "npc_role": "استقبال المستشفى",
			"npc_colors": [Color(0.92, 0.95, 0.96), Color(0.30, 0.62, 0.68),
				Color(0.88, 0.66, 0.50), Color(0.25, 0.16, 0.12)],
			"counter_prompt_en": "Full treatment [E]", "counter_prompt": "علاج كامل [E]", "secret_reward": 250,
			"lines_en": ["Nurse Nada: Get well soon! Treatment is 50, emergencies are free.", "Nurse Nada: Beds on the left, curtains for privacy.", "Nurse Nada: Try not to come here every day, deal?"], "lines": ["الممرضة ندى: سلامتك! العلاج هنا بـ 50 بس، والطوارئ مجاناً.",
				"الممرضة ندى: السراير على الشمال، والستاير للخصوصية.",
				"الممرضة ندى: حاول ما تجيش هنا كل يوم، اتفقنا؟"]},
		{"id": "house", "kind": "house", "name_en": "Suburb Apartment", "name_ar": "شقة الضواحي",
			"pos": Vector3(578.0, 0.24, 536.2), "rot_y": 180.0, "w": 12.0, "d": 9.0, "h": 3.2,
			"floor": "wood", "floor_tint": Color(1.02, 0.96, 0.90),
			"wall": Color(0.88, 0.80, 0.70), "accent": Color(0.62, 0.34, 0.24),
			"sign": Color(0.45, 0.26, 0.18), "shell_wall": Color(0.84, 0.74, 0.62),
			"npc_name": "الحاجة أم سامي", "npc_role": "صاحبة الشقة",
			"npc_colors": [Color(0.55, 0.30, 0.42), Color(0.35, 0.25, 0.30),
				Color(0.86, 0.64, 0.48), Color(0.75, 0.73, 0.70)],
			"counter_prompt_en": "Rest & home food [E]", "counter_prompt": "راحة وأكل بيتي [E]", "secret_reward": 200,
			"lines_en": ["Um Sami: Welcome, son. Sit and rest a while.", "Um Sami: The TV is on the news all day long.", "Um Sami: Sami left something behind the TV — look if you like."], "lines": ["الحاجة أم سامي: نورتي الشقة يا ابني، اقعد ارتاح شوية.",
				"الحاجة أم سامي: التلفزيون شغال على الأخبار طول اليوم.",
				"الحاجة أم سامي: سامي ساب حاجة ورا التلفزيون، دور عليها لو عايز."]},
		{"id": "hotel", "kind": "hotel", "name_en": "Grand Corniche Hotel", "name_ar": "فندق الكورنيش الكبير",
			"pos": Vector3(-468.0, 0.05, -914.2), "rot_y": 0.0, "w": 16.0, "d": 11.0, "h": 4.4,
			"floor": "marble", "floor_tint": Color(1.10, 1.00, 0.86),
			"wall": Color(0.88, 0.82, 0.72), "accent": Color(0.72, 0.55, 0.26),
			"sign": Color(0.24, 0.18, 0.14), "shell_wall": Color(0.86, 0.80, 0.70),
			"npc_name": "الأستاذ رامي", "npc_role": "موظف الاستقبال",
			"npc_colors": [Color(0.18, 0.18, 0.24), Color(0.14, 0.14, 0.18),
				Color(0.84, 0.60, 0.44), Color(0.12, 0.10, 0.09)],
			"counter_prompt_en": "Book a room & rest [E]", "counter_prompt": "حجز غرفة وراحة [E]", "secret_reward": 400,
			"lines_en": ["Rami: Welcome to the Corniche Hotel. Rooms are 100 a night.", "Rami: Elevators at both ends, the lobby is at your service.", "Rami: A guest forgot a bag by the plant near the door..."], "lines": ["الأستاذ رامي: أهلاً بيك في فندق الكورنيش، الغرفة بـ 100 الليلة.",
				"الأستاذ رامي: الأسانسير على الطرفين، واللوبي تحت أمرك.",
				"الأستاذ رامي: ضيف نسي شنطة عند الزرع اللي جنب الباب..."]},
	]

## Map/minimap markers for every enterable place (Phase 8 + legacy).
static func enterable_map_markers() -> Array:
	var out: Array = []
	var colors := {
		"gunshop": Color(1.0, 0.35, 0.30), "garage": Color(0.20, 0.80, 1.0),
		"police": Color(0.30, 0.55, 1.0), "hospital": Color(0.35, 0.95, 0.55),
		"house": Color(0.95, 0.65, 0.30), "hotel": Color(0.85, 0.65, 0.95),
		"cafe": Color(0.95, 0.75, 0.35), "restaurant": Color(0.40, 0.80, 0.95),
		"grocery": Color(0.45, 0.90, 0.45), "boutique": Color(0.95, 0.45, 0.75),
	}
	for d in enterable_defs():
		out.append({"id": d["id"], "pos": d["pos"], "label_en": d.get("name_en", d["name_ar"]), "label_ar": d["name_ar"],
			"color": colors.get(d["id"], Color.WHITE)})
	for d in [
		{"id": "cafe", "name_en": "Beach Café", "pos": Vector3(-434.6, 0.22, -921.0), "name_ar": "مقهى الشاطئ"},
		{"id": "restaurant", "name_en": "Seafood Restaurant", "pos": Vector3(-534.6, 0.22, -921.0), "name_ar": "مطعم المأكولات البحرية"},
		{"id": "grocery", "name_en": "Fresh Market", "pos": Vector3(-165.4, 0.24, -179.0), "name_ar": "سوبرماركت التموينات"},
		{"id": "boutique", "name_en": "Fashion Boutique", "pos": Vector3(-134.6, 0.24, -179.0), "name_ar": "بوتيك الأزياء"},
	]:
		out.append({"id": d["id"], "pos": d["pos"], "label_en": d.get("name_en", d["name_ar"]), "label_ar": d["name_ar"],
			"color": colors.get(d["id"], Color.WHITE)})
	return out

func _spawn_enterable_shells() -> void:
	if _enterable_script == null:
		_enterable_script = load(_ENTERABLE_SCRIPT_PATH)
	for d in enterable_defs():
		var e: Node3D = _enterable_script.new()
		e.def = d
		add_child(e)
		e.setup(d)
		e.quality_level = _quality_level
		e.apply_quality(_quality_level)
		_enterables.append(e)

func get_enterable(id: String) -> Node3D:
	for e in _enterables:
		if str(e.def["id"]) == id:
			return e
	return null

## NPC anchor points + dialogue hooks for story/living-people workers.
func npc_anchors() -> Array:
	var out: Array = []
	for e in _enterables:
		out.append({
			"building_id": str(e.def["id"]), "npc_name_ar": str(e.def["npc_name"]),
			"npc_role_ar": str(e.def["npc_role"]), "world_pos": e.npc_world_pos(),
			"counter_world_pos": e.counter_world_pos(),
			"secret_world_pos": e.secret_world_pos(),
			"secret_found": secret_found(str(e.def["id"])),
			"lines": e.def.get("lines", []),
		})
	return out

func _update_enterable_streaming(hero_pos: Vector3) -> void:
	var any_built := false
	for e in _enterables:
		var dist := Vector2(hero_pos.x - e.global_position.x,
			hero_pos.z - e.global_position.z).length()
		if not e.built and dist <= _enterable_script.BUILD_DIST:
			e.def["secret_found"] = secret_found(str(e.def["id"]))
			e.build_room()
			e.set_room_visible(inside_id == str(e.def["id"]))
		elif e.built and dist > _enterable_script.FREE_DIST \
				and inside_id != str(e.def["id"]):
			e.free_room()
		if e.built:
			any_built = true
	if not any_built:
		# Last room freed: drop shared textures/materials so residency
		# returns to the pre-approach baseline (no leak over cycles).
		_enterable_script.clear_caches()

func _hook_quality() -> void:
	if _quality_hooked:
		return
	var settings := get_tree().get_first_node_in_group("settings")
	if settings == null:
		return
	_quality_hooked = true
	_quality_level = int(settings.get("current_level"))
	if settings.has_signal("quality_changed"):
		settings.quality_changed.connect(_on_quality_changed)
	for e in _enterables:
		e.apply_quality(_quality_level)

func _on_quality_changed(level: int) -> void:
	_quality_level = level
	for e in _enterables:
		e.apply_quality(level)

## ------------------------------------------------------------ enter / exit
func _teleport(dest: Vector3, facing_yaw: float) -> void:
	var svc := get_tree().get_first_node_in_group("teleport_service")
	if svc and svc.has_method("teleport_hero"):
		svc.call("teleport_hero", dest, facing_yaw)
	else:
		_hero.global_position = dest
		if "velocity" in _hero:
			_hero.velocity = Vector3.ZERO

func enter_building(e: Node3D) -> void:
	if _transition_busy or inside_id != "" or not is_instance_valid(_hero):
		return
	_transition_busy = true
	_return_pos = _hero.global_position
	var mr = _hero.get("model_root")
	_return_yaw = (mr as Node3D).rotation.y if mr != null else 0.0
	if not e.built:
		e.def["secret_found"] = secret_found(str(e.def["id"]))
		e.build_room()
	e.play_door_swing()
	inside_id = str(e.def["id"])
	e.set_room_visible(true)
	_teleport(e.entry_spawn_world(), e.entry_facing_yaw())
	_display_feedback(Localization.t("Entered: " + str(e.def.get("name_en", e.def["name_ar"])), "دخلت: " + str(e.def["name_ar"])))
	_transition_busy = false

func exit_building() -> void:
	if _transition_busy or inside_id == "" or not is_instance_valid(_hero):
		return
	_transition_busy = true
	var e := get_enterable(inside_id)
	inside_id = ""
	if e:
		e.set_room_visible(false)
		e.play_door_swing()
	_teleport(_return_pos + Vector3(0, 0.15, 0), _return_yaw)
	_transition_busy = false

## ------------------------------------------------------------- counter use
func _director() -> Node:
	return get_tree().get_first_node_in_group("gameplay_director")

func _next_line(e: Node3D) -> String:
	var lines: Array = e.def.get("lines_en", []) if not Localization.is_arabic() else e.def.get("lines", [])
	if lines.is_empty():
		lines = e.def.get("lines", [])
	if lines.is_empty():
		return ""
	var id := str(e.def["id"])
	var idx := int(_line_idx.get(id, 0)) % lines.size()
	_line_idx[id] = idx + 1
	return str(lines[idx])

func use_counter(e: Node3D) -> void:
	var id := str(e.def["id"])
	var director := _director()
	# Phase 9 story hooks: free counter during story beats/unlocks.
	var story := get_tree().get_first_node_in_group("story_system")
	var story_free := story != null and story.has_method("counter_service_free") \
		and bool(story.call("counter_service_free", id))
	match id:
		"gunshop":
			_display_feedback(Localization.t("Gun Shop: [6] Bat • [7] Pistol • [8] SMG • [9] Shotgun • [0] Rifle — or talk to Abu Fadi [E]", "محل الأسلحة: دوس 6 مضرب • 7 مسدس • 8 رشاش • 9 شوتجن • 0 بندقية — أو اسمع كلام أبو فادي [E]"))
			_line_idx[id] = int(_line_idx.get(id, 0)) # keep cursor; line on next press cycle
			if int(_line_idx.get(id + "_hint", 0)) > 0:
				_display_feedback(_next_line(e))
			_line_idx[id + "_hint"] = 1
		"garage":
			var svc := get_node_or_null("../CityServicesAndMissions")
			if svc and svc.has_method("perform_service"):
				svc.call("perform_service", true, "ورشة كريم")
			else:
				_display_feedback(_next_line(e))
		"police":
			var crime := get_node_or_null("../CrimePoliceWeaponSystem")
			var wanted := int(crime.get("wanted_level")) if crime else 0
			if wanted > 0 and director and not story_free:
				var fine := wanted * 100
				if story != null and story.has_method("has_unlock") \
						and bool(story.call("has_unlock", "fine_half")):
					fine = fine / 2 # Phase 9 unlock: مفتاح المدينة
				if int(director.call("cash")) >= fine:
					director.call("add_cash", -fine, "غرامة شرطة")
					crime.set("wanted_level", 0)
					crime.set("wanted_cooldown", 0.0)
					if crime.has_signal("wanted_changed"):
						crime.wanted_changed.emit(0, "Paid fine at precinct")
					_display_feedback(Localization.t("Fine paid %d CR — stars cleared. Stay clean!" % fine, "دفعت الغرامة %d CR — النجوم اتشالت. امشِ عدل!" % fine))
				else:
					_display_feedback(Localization.t("Fine is %d CR and you are short. Come back when you have it." % fine, "الغرامة %d CR وانت مش معاك كفاية. ارجع لما تجمعها." % fine))
			else:
				_display_feedback(_next_line(e))
		"hospital":
			if director:
				var cost := 50 if int(director.call("cash")) >= 50 else 0
				if cost > 0:
					director.call("add_cash", -cost, "علاج مستشفى")
				director.call("heal_player", 100.0)
				_display_feedback(Localization.t("Fully healed (-%d CR). Take care!" % cost, "تم العلاج بالكامل (-%d CR). سلامتك!" % cost) if cost > 0 else Localization.t("Free emergency treatment. Take care!", "علاج طوارئ مجاني. سلامتك!"))
			else:
				_display_feedback(_next_line(e))
		"house":
			if director:
				director.call("heal_player", 60.0)
			_display_feedback(Localization.t("Ate and rested at Um Sami's (+60 health)", "أكلت ونمت شوية عند الحاجة أم سامي (+60 صحة)"))
		"hotel":
			if story_free and director:
				director.call("heal_player", 100.0)
				_display_feedback(Localization.t("Stay on the city — full health!", "إقامة على حساب المدينة — صحة كاملة!"))
			elif director and int(director.call("cash")) >= 100:
				director.call("add_cash", -100, "غرفة فندق")
				director.call("heal_player", 100.0)
				_display_feedback(Localization.t("Slept at the Corniche (-100 CR) — full health!", "نمت في غرفة على الكورنيش (-100 CR) — صحة كاملة!"))
			elif director:
				_display_feedback(Localization.t("A room is 100 CR — you are short right now.", "الغرفة بـ 100 CR، وانت مش معاك كفاية دلوقتي."))
			else:
				_display_feedback(_next_line(e))
		_:
			_display_feedback(_next_line(e))
	# Phase 9: story objectives advance on counter conversations.
	if story != null and story.has_method("on_counter_used"):
		story.call("on_counter_used", id)

func collect_secret(id: String, reward: int, holder: Node3D) -> void:
	if secret_found(id):
		return
	_secrets_found[id] = true
	if holder and holder.has_method("hide_secret"):
		holder.hide_secret()
	var director := _director()
	if director:
		director.call("add_cash", reward, "سر مخفي")
	_display_feedback("لقيت سر مخفي! +%d CR (%d/%d أسرار)" % [reward,
		_secrets_found.size(), enterable_map_markers().size()])
	# Phase 9: lore line + milestone bonuses + persistence via story.
	var story := get_tree().get_first_node_in_group("story_system")
	if story != null and story.has_method("on_secret_collected"):
		story.call("on_secret_collected", id)

## -----------------------------------------------------------------------------
## 3. HUD PROMPTS & TOUCH INTERACTION UI
## -----------------------------------------------------------------------------
func _create_hud_ui() -> void:
	var hud := get_node_or_null("../HUD")
	if not hud:
		return

	# 1. Sleek rounded Interaction Button / Pill (Center-Bottom)
	_prompt_btn = Button.new()
	_prompt_btn.name = "InteriorInteractButton"
	_prompt_btn.text = "تفاعل [E]"
	_prompt_btn.custom_minimum_size = Vector2(240, 56)
	_prompt_btn.anchor_left = 0.5
	_prompt_btn.anchor_right = 0.5
	_prompt_btn.anchor_top = 0.82
	_prompt_btn.anchor_bottom = 0.82
	_prompt_btn.offset_left = -120
	_prompt_btn.offset_right = 120
	_prompt_btn.offset_top = -28
	_prompt_btn.offset_bottom = 28
	_prompt_btn.visible = false
	_prompt_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	_prompt_btn.pressed.connect(_on_prompt_pressed)
	hud.add_child(_prompt_btn)

	# 2. Feedback Notification Toast Banner (Top-Center)
	_feedback_label = Label.new()
	_feedback_label.name = "InteriorFeedbackBanner"
	_feedback_label.text = ""
	_feedback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_feedback_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_feedback_label.anchor_left = 0.5
	_feedback_label.anchor_right = 0.5
	_feedback_label.anchor_top = 0.12
	_feedback_label.anchor_bottom = 0.12
	_feedback_label.offset_left = -340
	_feedback_label.offset_right = 340
	_feedback_label.offset_top = -22
	_feedback_label.offset_bottom = 22
	_feedback_label.visible = false
	_feedback_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(_feedback_label)

func _display_feedback(msg: String) -> void:
	if _feedback_label:
		_feedback_label.text = msg
		_feedback_label.visible = true
		_feedback_timer = 3.5

## -----------------------------------------------------------------------------
## 4. INPUT HANDLING (E Key & Touch Button)
## -----------------------------------------------------------------------------
func _has_vehicle_interact_priority() -> bool:
	var hsc := get_node_or_null(NodePath("../HeroStateController"))
	if hsc == null:
		return false
	if "state" in hsc and int(hsc.state) != 0:
		return true
	if hsc.has_method("get_nearest_interact_prompt") and str(hsc.get_nearest_interact_prompt()) != "":
		return true
	return false

# Current Phase 8 prompt: {kind: door/exit/counter/secret/legacy_secret,
# building: EnterableInterior or overlay dict, text: String}
var _phase8_prompt: Dictionary = {}

func _activate_prompt() -> void:
	if not _phase8_prompt.is_empty():
		match str(_phase8_prompt["kind"]):
			"door":
				enter_building(_phase8_prompt["building"])
			"exit":
				exit_building()
			"counter":
				use_counter(_phase8_prompt["building"])
			"secret":
				var e: Node3D = _phase8_prompt["building"]
				collect_secret(str(e.def["id"]), int(e.def["secret_reward"]), e)
			"legacy_secret":
				var ov: Dictionary = _phase8_prompt["overlay"]
				(ov["secret"] as MeshInstance3D).visible = false
				collect_secret(str(ov["id"]), int(ov["reward"]), null)
		return
	if _active_interactable and _active_interactable.has_method("interact"):
		_active_interactable.interact()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_E:
			if _has_vehicle_interact_priority():
				return
			_activate_prompt()
			get_viewport().set_input_as_handled()

func _on_prompt_pressed() -> void:
	_activate_prompt()

## -----------------------------------------------------------------------------
## 5. PROCESS: STREAMING LOD & NEAREST INTERACTABLE SELECTION
## -----------------------------------------------------------------------------
func _xz_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _process(delta: float) -> void:
	if not is_instance_valid(_hero):
		_hero = get_node_or_null(hero_path)
		return
	_time += delta
	_hook_quality()
	var hero_pos: Vector3 = _hero.global_position

	_build_check_timer -= delta
	if _build_check_timer <= 0.0:
		_build_check_timer = 0.25
		_update_pending_builds()
		_update_enterable_streaming(hero_pos)

	# Safety: hero warped out by another system (jail/hospital respawn).
	if inside_id != "" and hero_pos.y > -2.5:
		var e := get_enterable(inside_id)
		if e:
			e.set_room_visible(false)
		inside_id = ""

	# 1. Legacy interior streaming (35m activate / 45m deactivate)
	for interior: Node3D in _interiors:
		var dist: float = interior.global_position.distance_to(hero_pos)
		if interior.has_method("set_streamed_state"):
			interior.set_streamed_state(dist <= 42.0)

	# Legacy overlay NPC idle + secret spin.
	for ov in _legacy_overlays:
		var npc: Node3D = ov["npc"]
		if npc and npc.is_visible_in_tree():
			# P6-10 legacy staff routine: work sway + face the hero when close.
			var ph := float(hash(ov["id"]) % 10)
			npc.position.y = sin(_time * 1.7 + ph) * 0.012
			npc.rotation.x = maxf(sin(_time * 0.6 + ph), 0.0) * 0.09
			var want_yaw := PI + sin(_time * 0.45 + ph) * 0.10
			if npc.global_position.distance_squared_to(hero_pos) < 144.0:
				var d := hero_pos - npc.global_position
				d.y = 0.0
				if d.length() > 0.4:
					want_yaw = atan2(-d.x, -d.z) + PI
			npc.rotation.y = lerp_angle(npc.rotation.y, want_yaw, clampf(3.0 * delta, 0.0, 1.0))
		var secret: MeshInstance3D = ov["secret"]
		if secret and secret.visible and secret.is_visible_in_tree():
			secret.rotation.y += delta * 1.6

	# 2. Phase 8 prompt selection (door / exit / counter / secret).
	_phase8_prompt = {}
	if inside_id != "":
		var e := get_enterable(inside_id)
		if e and e.built:
			if not secret_found(inside_id) \
					and hero_pos.distance_to(e.secret_world_pos()) <= 2.3:
				_phase8_prompt = {"kind": "secret", "building": e,
					"text": "التقاط السر المخفي [E]"}
			elif _xz_dist(hero_pos, e.counter_world_pos()) <= 2.7:
				_phase8_prompt = {"kind": "counter", "building": e,
					"text": Localization.t(str(e.def.get("counter_prompt_en", e.def["counter_prompt"])), str(e.def["counter_prompt"]))}
			elif _xz_dist(hero_pos, e.entry_spawn_world()) <= 2.9:
				_phase8_prompt = {"kind": "exit", "building": e,
					"text": "خروج إلى الشارع [E]"}
	else:
		# Legacy secrets (walk-in interiors).
		for ov in _legacy_overlays:
			if secret_found(str(ov["id"])):
				continue
			var interior: Node3D = ov["interior"]
			if not interior.visible:
				continue
			var spos: Vector3 = interior.to_global(ov["secret_local"])
			if hero_pos.distance_to(spos) <= 2.3:
				_phase8_prompt = {"kind": "legacy_secret", "overlay": ov,
					"text": "التقاط السر المخفي [E]"}
				break
		if _phase8_prompt.is_empty():
			var best: Node3D = null
			var best_d := 3.6
			for e in _enterables:
				var d := _xz_dist(hero_pos, e.door_world_pos())
				if d < best_d and absf(hero_pos.y - e.door_world_pos().y) < 2.5:
					best_d = d
					best = e
			if best:
				_phase8_prompt = {"kind": "door", "building": best,
					"text": Localization.t("Enter: " + str(best.def.get("name_en", best.def["name_ar"])) + " [E]", "دخول: " + str(best.def["name_ar"]) + " [E]")}

	# 3. Registered interactables, distance-capped (Phase 8 fix: the old
	# selection had no cap, so distant service spots owned the prompt).
	var nearest_obj: Object = null
	var nearest_dist := 9999.0
	for obj in _registered_interactables.keys():
		if not is_instance_valid(obj):
			continue
		var n := obj as Node3D
		if n:
			var d := n.global_position.distance_to(hero_pos)
			var radius := float(_registered_interactables[obj].get("radius", 4.5))
			if d <= radius and d < nearest_dist:
				nearest_dist = d
				nearest_obj = obj
	_active_interactable = nearest_obj

	if _prompt_btn:
		if _has_vehicle_interact_priority():
			_prompt_btn.visible = false
		elif not _phase8_prompt.is_empty():
			_prompt_btn.text = str(_phase8_prompt["text"])
			_prompt_btn.visible = true
		elif _active_interactable and _registered_interactables.has(_active_interactable):
			_prompt_btn.text = str(_registered_interactables[_active_interactable]["prompt"])
			_prompt_btn.visible = true
		else:
			_prompt_btn.visible = false

	# 4. Update Feedback Toast Timer
	if _feedback_timer > 0.0:
		_feedback_timer -= delta
		if _feedback_timer <= 0.0 and _feedback_label:
			_feedback_label.visible = false
