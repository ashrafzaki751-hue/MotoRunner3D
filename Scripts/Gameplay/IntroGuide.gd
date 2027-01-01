extends Node3D
## Program 10 WS3 — opening guidance (Ashraf: "where are the weapons /
## where are the missions, I don't understand the idea of the game").
##
## One small line at a time (no screen clutter), touch-first wording:
##   1 move -> 2 reach the first mission giver -> 3 finish it, earn
##   cash -> 4 gun shop, buy a weapon (pistol already carried, WEAPON
##   button) -> 5 gang turf / police awareness. Steps advance from
##   real game state (never timers alone, except the last awareness
##   line), can be skipped with the ✕ button, and persist once done.
## Players with existing progress resume at the step they reached.
##
## Permanent findability (stays after the intro): red gun-shop beam +
## floating label + pulsing ring, and a spawn signpost pointing to the
## first job (north) and the gun shop (south — behind the spawn view).
## Gold/red ground chevron trails run spawn -> giver / spawn -> shop
## until each goal is first reached. English only. ~14 draw calls,
## all small; no textures, no downloads.

const SPAWN_POS := Vector3(561.0, 0.5, -176.0)
const GIVER_POS := Vector3(568.0, 0.0, -192.0) # Victor Hale, delivery
const SHOP_POS := Vector3(568.5, 0.0, -158.0) # GameplayDirector.SHOP_POS
const SAVE_PATH := "user://intro_guide.cfg"
const GOLD := Color(1.0, 0.80, 0.22)
const RED := Color(1.0, 0.38, 0.28)
const ARROWS := ["↑", "↗", "→", "↘", "↓", "↙", "←", "↖"]

var step: int = 0 # 0..4 active, 99 done/skipped
var _d: Node3D = null
var _missions: Node3D = null
var _touch_ui: bool = false
var _started: bool = false
var _start_pos := Vector3.ZERO
var _step_t: float = 0.0
var _tick_t: float = 0.0
var _panel: PanelContainer = null
var _lbl: Label = null
var _panel_sb: StyleBoxFlat = null
var _gold_trail: Array = [] # [{mi, mat, i}]
var _red_trail: Array = []
var _shop_ring: MeshInstance3D = null
var _shop_label: Label3D = null

func setup(director: Node3D, missions: Node3D) -> void:
	_d = director
	_missions = missions
	add_to_group("intro_guide")
	_touch_ui = DisplayServer.is_touchscreen_available() \
		or OS.has_feature("android") or OS.has_feature("ios") \
		or OS.get_environment("MOTO_FORCE_TOUCH") == "1"
	_build_world_guidance()
	_build_pill()
	step = _initial_step()
	_refresh_pill()

# ------------------------------------------------------------ state reads
func _player_pos() -> Vector3:
	return _d.call("player_pos") if _d else SPAWN_POS

func _cash() -> int:
	return int(_d.call("cash")) if _d and _d.has_method("cash") else 0

func _weapons() -> Array:
	if _d == null:
		return []
	var crime: Node = _d.get("crime")
	if crime == null:
		return []
	var w = crime.get("weapons")
	return w if w is Array else []

func _current_weapon() -> int:
	return int(_d.call("current_weapon")) if _d else 0

## A bought/found weapon beyond the starting pistol.
func _has_bought_weapon() -> bool:
	var w := _weapons()
	for wid in range(2, w.size()):
		if bool((w[wid] as Dictionary).get("unlocked", false)):
			return true
	return false

func _delivery_done() -> bool:
	if _missions == null:
		return false
	var done = _missions.get("_completed_ids")
	return done is Dictionary and done.has("delivery")

func _mission_active() -> bool:
	return _missions != null and bool(_missions.call("is_active"))

func _briefing_open() -> bool:
	return _missions != null and str(_missions.get("_briefing_id")) != ""

func _initial_step() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK and bool(cfg.get_value("intro", "done", false)):
		return 99
	var inferred := 0
	if _delivery_done() and _has_bought_weapon():
		inferred = 4
	elif _delivery_done():
		inferred = 3
	elif _mission_active():
		inferred = 2
	if cfg.load(SAVE_PATH) == OK:
		inferred = maxi(inferred, int(cfg.get_value("intro", "step", 0)))
	return clampi(inferred, 0, 4)

func _persist() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("intro", "done", step >= 99)
	cfg.set_value("intro", "step", step)
	cfg.save(SAVE_PATH)

func skip() -> void:
	if step >= 99:
		return
	step = 99
	_persist()
	_mark_tutorial_seen()
	_refresh_pill()

## The old tutorial box must never appear after the intro chain.
func _mark_tutorial_seen() -> void:
	if _missions != null:
		var map_system = _missions.get("map_system")
		if map_system != null and map_system.has_method("_end_tutorial"):
			map_system.call("_end_tutorial")

## Harness/debug: jump to a step (also re-opens a finished intro).
func force_step(n: int) -> void:
	step = clampi(n, 0, 4)
	_step_t = 0.0
	_started = true
	_start_pos = _player_pos()
	_refresh_pill()

func intro_debug() -> Dictionary:
	return {"step": step, "text": _lbl.text if _lbl else "",
		"pill_visible": _panel.visible if _panel else false,
		"first_job_reward": 450,
		"first_job_distance": _dist_m(GIVER_POS),
		"target": _target(), "cash": _cash(),
		"bought_weapon": _has_bought_weapon(),
		"delivery_done": _delivery_done()}

func _target() -> Vector3:
	match step:
		0, 1:
			return GIVER_POS
		2:
			if _mission_active():
				var t: Vector3 = _missions.call("objective_target")
				if t != Vector3.ZERO:
					return t
			return GIVER_POS
		3:
			return SHOP_POS
	return Vector3.ZERO

func _bearing_arrow(target: Vector3) -> String:
	var pp := _player_pos()
	var to := Vector2(target.x - pp.x, target.z - pp.z)
	if to.length() < 2.5:
		return "●"
	var fwd3: Vector3 = _d.call("camera_forward") if _d else Vector3(0, 0, -1)
	var fwd := Vector2(fwd3.x, fwd3.z)
	if fwd.length() < 0.05:
		fwd = Vector2(0, -1)
	fwd = fwd.normalized()
	var t := to.normalized()
	# Positive angle = target to the right of the camera.
	var ang := atan2(fwd.x * t.y - fwd.y * t.x, fwd.dot(t))
	var idx := int(round(ang / (PI / 4.0))) % 8
	if idx < 0:
		idx += 8
	return ARROWS[idx]

func _dist_m(target: Vector3) -> int:
	var pp := _player_pos()
	return int(round(Vector2(pp.x - target.x, pp.z - target.z).length()))

func _card_open() -> bool:
	# Briefing / travel / return cards own the screen (one text).
	if _briefing_open():
		return true
	return _missions != null and _missions.has_method("travel_card_open") \
		and bool(_missions.call("travel_card_open"))

func _step_text() -> String:
	var target := _target()
	var nav := ""
	if target != Vector3.ZERO:
		nav = "  %s %d m" % [_bearing_arrow(target), _dist_m(target)]
	match step:
		0:
			# Phase 7: reward + distance named from the first second.
			return "1/5  ★ FIRST JOB: Victor Hale pays 450 CR — follow the gold ★" + nav
		1:
			# P12-WS1: who Victor Hale is + touch START, always.
			if _dist_m(GIVER_POS) <= 4:
				return "2/5  ★ Victor Hale pays 450 CR — tap START JOB below"
			return "2/5  ★ YOUR FIRST JOB: Victor Hale, delivery boss · 450 CR" + nav
		2:
			if _mission_active():
				var banner: Dictionary = _missions.call("mission_banner")
				var desc := str(banner.get("desc", ""))
				if desc != "":
					return ("3/5  ★ " + desc).left(86)
				return "3/5  ★ Follow the gold marker — earn 450 CR + streak bonus"
			return "3/5  ★ Go back to Victor Hale — tap RETRY JOB" + nav
		3:
			if _current_weapon() == 0:
				return "4/5  Tap the weapon disc (top right) for your Pistol" + nav # P5
			return "4/5  GUN SHOP: Bat 100 - SMG 450 - Shotgun 600 CR" + nav # P5
		4:
			return "5/5  ⚠ Coloured zones = gang turf · crime brings police ★"
	return ""

func _advance() -> void:
	step += 1
	_step_t = 0.0
	if step > 4:
		step = 99
		if _d:
			_d.call("feedback", "★ Jobs earn cash · 🔫 Gun Shop sells weapons · ⚠ avoid gang turf")
		_mark_tutorial_seen()
	_persist()
	_refresh_pill()

func _process(delta: float) -> void:
	_pulse_trails()
	if _shop_label:
		# P5: distance label only while far; near the shop the
		# shop itself + buy bar say it (no floating duplicate).
		var sd := _dist_m(SHOP_POS)
		_shop_label.visible = sd > 28
		_shop_label.text = "GUN SHOP  %d m" % sd
	if _shop_ring:
		var p := 1.0 + sin(Time.get_ticks_msec() * 0.004) * 0.12
		_shop_ring.scale = Vector3(p, 1.0, p)
	if step >= 99 or _d == null:
		return
	if not _started:
		var flow := get_tree().root.find_child("GameFlowUI", true, false)
		if flow != null and not bool(flow.get("game_started")):
			if _panel:
				_panel.visible = false
			return
		_started = true
		_start_pos = _player_pos()
		_refresh_pill()
	_step_t += delta
	_tick_t -= delta
	if _tick_t > 0.0:
		return
	_tick_t = 0.15
	# Fast-forward through anything already achieved, in order.
	var guard := 0
	while step < 99 and guard < 6:
		guard += 1
		var done := false
		match step:
			0:
				done = _player_pos().distance_to(_start_pos) >= 6.0 \
					or _mission_active() or _delivery_done()
			1:
				done = _mission_active() or _delivery_done()
			2:
				done = _delivery_done()
			3:
				done = _has_bought_weapon()
			4:
				done = _step_t >= 9.0
		if not done:
			break
		_advance()
	if step < 99:
		_refresh_pill()

# ------------------------------------------------------------------- pill
func _build_pill() -> void:
	var layer := CanvasLayer.new()
	layer.name = "IntroGuideLayer"
	layer.layer = 35
	add_child(layer)
	_panel = PanelContainer.new()
	_panel.name = "IntroPill"
	_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_panel_sb = StyleBoxFlat.new()
	_panel_sb.bg_color = Color(0.04, 0.07, 0.12, 0.88)
	_panel_sb.border_color = GOLD
	_panel_sb.set_border_width_all(2)
	_panel_sb.set_corner_radius_all(999)
	_panel_sb.content_margin_left = 18
	_panel_sb.content_margin_right = 8
	_panel_sb.content_margin_top = 5
	_panel_sb.content_margin_bottom = 5
	_panel.add_theme_stylebox_override("panel", _panel_sb)
	layer.add_child(_panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_panel.add_child(row)
	_lbl = Label.new()
	_lbl.name = "IntroLabel"
	_lbl.add_theme_font_size_override("font_size", 17)
	_lbl.add_theme_color_override("font_color", Color(0.97, 0.98, 1.0))
	_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_lbl)
	var skip_btn := Button.new()
	skip_btn.name = "IntroSkip"
	skip_btn.text = "✕"
	skip_btn.custom_minimum_size = Vector2(36, 30)
	skip_btn.add_theme_font_size_override("font_size", 15)
	skip_btn.add_theme_color_override("font_color", Color(1, 1, 1, 0.85))
	skip_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	skip_btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.10)
	sb.set_corner_radius_all(999)
	skip_btn.add_theme_stylebox_override("normal", sb)
	var sb2 := sb.duplicate() as StyleBoxFlat
	sb2.bg_color = Color(1, 1, 1, 0.28)
	skip_btn.add_theme_stylebox_override("hover", sb2)
	skip_btn.add_theme_stylebox_override("pressed", sb2)
	skip_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	skip_btn.focus_mode = Control.FOCUS_NONE
	skip_btn.pressed.connect(skip)
	row.add_child(skip_btn)
	_layout_pill()
	get_viewport().size_changed.connect(_layout_pill)

func _layout_pill() -> void:
	if _panel == null:
		return
	var vp := get_viewport().get_visible_rect().size
	var w := minf(760.0, vp.x - 80.0)
	_panel.position = Vector2((vp.x - w) * 0.5, 84.0)
	_panel.size = Vector2(w, 40.0)
	if _lbl:
		_lbl.custom_minimum_size = Vector2(w - 84.0, 30.0)

func _refresh_pill() -> void:
	if _panel == null:
		return
	_panel.visible = step < 99 and _started and not _card_open() \
		and not _mission_active()
	if step < 99:
		_lbl.text = _step_text()
		_panel_sb.border_color = RED if step == 3 else GOLD
	_update_trail_visibility()

# ------------------------------------------------------- world guidance
func _mat(col: Color, alpha: float, emission: float = 1.6) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col.r, col.g, col.b, alpha)
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = emission
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

func _label3d(parent: Node3D, text: String, pos: Vector3, col: Color,
		font_px: int, pixel: float, range_m: float) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.position = pos
	l.font_size = font_px
	l.pixel_size = pixel
	l.modulate = col
	l.outline_size = 12
	l.outline_modulate = Color(0, 0, 0, 0.9)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.visibility_range_end = range_m
	parent.add_child(l)
	return l

func _box(parent: Node3D, size: Vector3, pos: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.7
	mi.material_override = m
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func _build_world_guidance() -> void:
	var root := Node3D.new()
	root.name = "IntroGuidance"
	add_child(root)
	# --- Gun shop: red beam (visible across the district, like the
	# mission beam), floating label, pulsing ground ring. Permanent.
	var beam := MeshInstance3D.new()
	beam.name = "GunShopBeam"
	var cyl := CylinderMesh.new()
	# CLEAN-PRO P5: was a 44 m red column over the avenue.
	cyl.top_radius = 0.16
	cyl.bottom_radius = 0.32
	cyl.height = 9.0
	cyl.radial_segments = 12
	beam.mesh = cyl
	beam.material_override = _mat(RED, 0.10, 1.1) # P5
	beam.position = Vector3(SHOP_POS.x - 0.8, 4.5, SHOP_POS.z) # P5
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.visibility_range_end = 600.0
	root.add_child(beam)
	_shop_label = _label3d(root, "GUN SHOP", Vector3(SHOP_POS.x - 0.8, 4.8, SHOP_POS.z),
		Color(1.0, 0.45, 0.25), 64, 0.0050, 160.0) # P5 smaller, no emoji
	_shop_ring = MeshInstance3D.new()
	_shop_ring.name = "GunShopRing"
	var tor := TorusMesh.new()
	tor.inner_radius = 1.55
	tor.outer_radius = 1.78
	tor.rings = 32
	tor.ring_segments = 6
	_shop_ring.mesh = tor
	_shop_ring.material_override = _mat(RED, 0.9)
	_shop_ring.position = Vector3(SHOP_POS.x - 0.8, 0.12, SHOP_POS.z)
	_shop_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shop_ring.visibility_range_end = 160.0
	root.add_child(_shop_ring)
	# --- Spawn signpost (east sidewalk, in the spawn view): first job
	# ahead/north, gun shop behind/south. Permanent.
	var sign := Node3D.new()
	sign.name = "SpawnSignpost"
	# SLICE D: road-edge spot in the open spawn view; on the east
	# sidewalk (563.2,-182.5) the tree trunk/foliage still occluded
	# FIRST JOB from spawn despite no-depth-test labels.
	sign.position = Vector3(554.5, 0.0, -186.0) # PHASE2 (U09): east enough that FIRST JOB clears Map/Pause column at spawn
	root.add_child(sign)
	# PHASE2 (U09): pole stops below the lower label — it used to
	# run through both lines of text.
	_box(sign, Vector3(0.14, 3.3, 0.14), Vector3(0, 1.65, 0), Color(0.25, 0.27, 0.30))
	# No backing boards: billboard labels intersected them and the
	# text hid behind the board. Outlined floating labels on a post
	# read cleanly from spawn (same language as mission markers).
	# SLICE A: marker-style depth test off — cafe sign, tree and
	# shop awning occluded the text from spawn at every post spot.
	# PHASE2 (U09): bigger, above the pole, named so the HUD label
	# sweep leaves size + no-depth-test alone (it capped them to
	# 0.0038 and re-enabled depth test — pole/tree hid the text).
	var job_lbl := _label3d(sign, "★ FIRST JOB · 450 CR", Vector3(0, 4.55, 0),
		Color(1.0, 0.78, 0.10), 64, 0.0058, 90.0)
	job_lbl.name = "SignpostFirstJob"
	job_lbl.no_depth_test = true
	job_lbl.render_priority = 20
	var shop_lbl := _label3d(sign, "GUN SHOP", Vector3(0, 3.85, 0),
		Color(1.0, 0.45, 0.25), 56, 0.0050, 90.0)
	shop_lbl.name = "SignpostGunShop"
	shop_lbl.no_depth_test = true
	shop_lbl.render_priority = 20
	# --- Chevron trails (intro only): gold to the giver, red to shop.
	_gold_trail = _build_trail(root, Vector3(562.5, 0, -179.0),
		Vector3(566.8, 0, -189.5), GOLD, "GoldTrail")
	# Red trail detours WEST around the gun-shop enterable shell
	# (566.8,-170, footprint z -176.5..-163.5) which blocks the east
	# sidewalk between spawn and the kiosk - a straight trail would
	# lead the player into its wall.
	_red_trail = _build_trail_polyline(root,
		[Vector3(560.5, 0, -174.0), Vector3(559.3, 0, -167.0),
			Vector3(560.5, 0, -160.0), Vector3(565.0, 0, -158.5)],
		RED, "RedTrail")

func _build_trail(parent: Node3D, from: Vector3, to: Vector3,
		col: Color, trail_name: String) -> Array:
	var out: Array = []
	var dir := (to - from)
	dir.y = 0.0
	var yaw := atan2(dir.x, dir.z)
	for i in range(5):
		var mi := MeshInstance3D.new()
		mi.name = trail_name + str(i)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_normal(Vector3.UP)
		# Flat chevron pointing +Z locally, rotated to travel direction.
		var pts := [Vector3(-0.62, 0, -0.45), Vector3(0, 0, 0.62),
			Vector3(0.62, 0, -0.45), Vector3(0, 0, -0.02)]
		for idx in [0, 1, 3, 3, 1, 2]:
			st.add_vertex(pts[idx])
		mi.mesh = st.commit()
		var mat := _mat(col, 0.85, 1.4)
		mi.material_override = mat
		mi.position = from.lerp(to, float(i) / 4.0) + Vector3(0, 0.30, 0)
		mi.rotation.y = yaw
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 120.0
		parent.add_child(mi)
		out.append({"mi": mi, "mat": mat, "i": i})
	return out

func _build_trail_polyline(parent: Node3D, points: Array,
		col: Color, trail_name: String) -> Array:
	var out: Array = []
	var idx := 0
	for seg in range(points.size() - 1):
		var a: Vector3 = points[seg]
		var b: Vector3 = points[seg + 1]
		var dir := b - a
		dir.y = 0.0
		var yaw := atan2(dir.x, dir.z)
		var n := maxi(1, int(dir.length() / 3.2))
		for i in range(n):
			var mi := MeshInstance3D.new()
			mi.name = trail_name + str(idx)
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			st.set_normal(Vector3.UP)
			var pts := [Vector3(-0.62, 0, -0.45), Vector3(0, 0, 0.62),
				Vector3(0.62, 0, -0.45), Vector3(0, 0, -0.02)]
			for vi in [0, 1, 3, 3, 1, 2]:
				st.add_vertex(pts[vi])
			mi.mesh = st.commit()
			var mat := _mat(col, 0.85, 1.4)
			mi.material_override = mat
			mi.position = a.lerp(b, float(i) / float(n)) + Vector3(0, 0.30, 0)
			mi.rotation.y = yaw
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = 120.0
			parent.add_child(mi)
			out.append({"mi": mi, "mat": mat, "i": idx})
			idx += 1
	return out

func _update_trail_visibility() -> void:
	# FIX WS-C: trails stay until each goal is first reached, even
	# if the pill was skipped — findability must not expire.
	var gold_on := not _mission_active() and not _delivery_done()
	var red_on := not _has_bought_weapon()
	for e in _gold_trail:
		(e["mi"] as MeshInstance3D).visible = gold_on
	for e in _red_trail:
		(e["mi"] as MeshInstance3D).visible = red_on

func _pulse_trails() -> void:
	var t := Time.get_ticks_msec() * 0.004
	for trail in [_gold_trail, _red_trail]:
		for e in trail:
			var mi := e["mi"] as MeshInstance3D
			if not mi.visible:
				continue
			var mat := e["mat"] as StandardMaterial3D
			var a := 0.55 + 0.35 * sin(t - float(e["i"]) * 0.9)
			mat.albedo_color.a = a
