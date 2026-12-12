extends Node3D
## Program 4 / Phase D — professional map + collectible goals.
## Owned by MissionSystem (instantiated from its setup; no other file
## edits needed). Provides:
##  - Full-screen city map [M] / touch button: district grid drawn from
##    CityGridData (truthful layout), Arabic district names, sea/coast,
##    rotating player arrow, markers (missions locked/available/done,
##    gun shop, garages/service, police precinct, hospital, gang
##    territories, collectibles found vs remaining) + Arabic legend.
##    Game pauses while the map is open.
##  - 50 collectible goals in 3 difficulty tiers (easy street level,
##    medium low-rooftop/alley height, hard bridge decks / gang
##    territory centres / marina / far corners). Golden spinning
##    packages, tier colours, cash per tier + milestone/completion
##    bonuses, HUD counter «الأهداف: X/50».
##  - Compass strip overlay with north + objective diamond (the stock
##    minimap already has N + a pin, but CoastalTestRoot rewrites its
##    markers every 0.25 s from the old mission manager, so the GTA
##    objective indicator lives here instead of fighting it).
## Persistence is delegated to MissionSystem.save_progress() (one JSON).
##
## Marker sources: gun shop = GameplayDirector.SHOP_POS (568.5,-158);
## garages = svc.get_station_positions() (3 service stations); police
## precinct + hospital have no buildings yet — both are the de-facto
## respawn point in CrimePoliceWeaponSystem (-115,-145, Downtown
## Precinct release / Downtown Medical Center recovery), marked with a
## small offset each so both pins are readable.

const WORLD_HALF := 1000.0
const TIER_EASY := 0
const TIER_MEDIUM := 1
const TIER_HARD := 2
const TIER_REWARD := [50, 120, 300]
const TIER_NAME_AR := ["سهل", "متوسط", "صعب"]
const TIER_NAME_EN := ["Easy", "Medium", "Hard"]
const TIER_COLOR := [Color(1.0, 0.82, 0.20), Color(1.0, 0.55, 0.15), Color(0.95, 0.30, 0.75)]
const MILESTONES := {10: 250, 25: 750, 40: 1500, 50: 5000}
const PICKUP_R := 2.8
const PICKUP_DY := 2.6

# [x, y, z, tier] — y is the authored hover height; a one-time ground
# raycast (when the player first comes within 70 m and the cell is
# streamed) snaps the base to real ground within sane clamps.
const COLLECTIBLES := [
	# --- easy (20): street level, avenues / stations / landmarks
	[568, 1.3, -166, 0], [568, 1.3, -258, 0], [550, 1.3, -350, 0],
	[350, 1.3, -176, 0], [350, 1.3, 50, 0], [-50, 1.3, -176, 0],
	[-50, 1.3, 350, 0], [-350, 1.3, -50, 0], [-115, 1.3, -130, 0],
	[-415, 1.3, -815, 0], [-715, 1.3, -705, 0], [750, 1.3, -350, 0],
	[550, 1.3, 350, 0], [150, 1.3, -550, 0], [-550, 1.3, 150, 0],
	[850, 1.3, 150, 0], [-150, 1.3, 750, 0], [450, 1.3, 750, 0],
	[-750, 1.3, -350, 0], [600, 1.3, -100, 0],
	# --- medium (18): alley / low-roof height (jump from a car roof,
	#     or a running jump grazes the pickup radius)
	[578, 4.4, -220, 1], [522, 4.4, -300, 1], [378, 4.4, -120, 1],
	[322, 4.4, 120, 1], [-22, 4.4, -260, 1], [-78, 4.4, 300, 1],
	[-322, 4.4, -120, 1], [-378, 4.4, 180, 1], [178, 4.4, -480, 1],
	[122, 4.4, 80, 1], [-480, 4.4, -620, 1], [-620, 4.4, 420, 1],
	[620, 4.4, 420, 1], [780, 4.4, -120, 1], [80, 4.4, 620, 1],
	[-180, 4.4, -680, 1], [480, 4.4, -680, 1], [-680, 4.4, -180, 1],
	# --- hard (12): bridge decks (elev 5.5), gang centres, marina /
	#     corniche, tunnels, far corners
	[-550, 7.0, -750, 2], [750, 7.0, -550, 2],
	[461, 1.3, -76, 2], [369, 1.3, -32, 2], [847, 1.3, -331, 2],
	[-350, 2.2, -935, 2], [-505, 4.4, -925, 2],
	[-850, 1.3, 850, 2], [850, 1.3, 850, 2], [-920, 1.3, -820, 2],
	[-750, 4.4, 150, 2], [150, 4.4, 750, 2],
]

var _d: Node3D = null
var _missions: Node3D = null
var _grid = null # CityGridData
var _found: Dictionary = {} # id -> true
var _nodes: Array = [] # {id, tier, node, snapped}
var _map_open := false
var _canvas: Control = null
var _compass: Control = null
var _counter_lbl: Label = null
var _map_btn: Button = null
var _redraw_t := 0.0
var _spin_t := 0.0

class MapCanvas:
	extends Control
	var sys = null
	func _draw() -> void:
		if sys != null:
			sys.call("_draw_map", self)

class CompassCanvas:
	extends Control
	var sys = null
	func _draw() -> void:
		if sys != null:
			sys.call("_draw_compass", self)

func setup(director: Node3D, missions: Node3D, found_ids: Array) -> void:
	add_to_group("localization_changed") # Program 7: live EN/AR relabel
	_d = director
	_missions = missions
	process_mode = Node.PROCESS_MODE_ALWAYS
	_grid = CityGridData.new()
	for id in found_ids:
		_found[int(id)] = true
	_build_collectibles()
	_build_ui()
	_update_counter()
	_d.call("_log", "map ready: %d collectibles (%d found), [M] map" % [
		COLLECTIBLES.size(), _found.size()])

func found_ids() -> Array:
	var out: Array = []
	for id in _found.keys():
		out.append(int(id))
	out.sort()
	return out

func found_count() -> int:
	return _found.size()

func total_count() -> int:
	return COLLECTIBLES.size()

func is_map_open() -> bool:
	return _map_open

# ------------------------------------------------------------------ build
func _build_collectibles() -> void:
	var meshes: Array = []
	var mats: Array = []
	for tier in range(3):
		var bm := BoxMesh.new()
		bm.size = Vector3(0.55, 0.55, 0.55) if tier < 2 else Vector3(0.7, 0.7, 0.7)
		meshes.append(bm)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = TIER_COLOR[tier]
		mat.emission_enabled = true
		mat.emission = TIER_COLOR[tier]
		mat.emission_energy_multiplier = 2.4
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mats.append(mat)
	var beam_mesh := CylinderMesh.new()
	beam_mesh.top_radius = 0.16
	beam_mesh.bottom_radius = 0.30
	beam_mesh.height = 9.0
	beam_mesh.radial_segments = 10
	for i in range(COLLECTIBLES.size()):
		var c: Array = COLLECTIBLES[i]
		var tier := int(c[3])
		var node := Node3D.new()
		node.name = "Collectible_%02d" % i
		node.position = Vector3(float(c[0]), float(c[1]), float(c[2]))
		add_child(node)
		var mi := MeshInstance3D.new()
		mi.mesh = meshes[tier]
		mi.material_override = mats[tier]
		mi.rotation_degrees = Vector3(45, 0, 45)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 160.0
		node.add_child(mi)
		if tier == TIER_HARD:
			var beam := MeshInstance3D.new()
			beam.mesh = beam_mesh
			var bmat := StandardMaterial3D.new()
			bmat.albedo_color = Color(TIER_COLOR[tier].r, TIER_COLOR[tier].g,
				TIER_COLOR[tier].b, 0.22)
			bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			beam.material_override = bmat
			beam.position.y = 4.5
			beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			beam.visibility_range_end = 220.0
			node.add_child(beam)
		node.visible = not _found.has(i)
		_nodes.append({"id": i, "tier": tier, "node": node, "mi": mi, "snapped": false})

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "MapLayer"
	layer.layer = 40
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	# Counter + touch button (top-left, clear of minimap top-right).
	_counter_lbl = Label.new()
	_counter_lbl.position = Vector2(16, 66)
	_counter_lbl.visible = false # Item 5: collectibles pill under minimap
	_counter_lbl.add_theme_font_size_override("font_size", 22)
	_counter_lbl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.30))
	_counter_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	_counter_lbl.add_theme_constant_override("shadow_offset_x", 2)
	_counter_lbl.add_theme_constant_override("shadow_offset_y", 2)
	_counter_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_counter_lbl)
	var btn := Button.new()
	btn.name = "TouchMapBtn"
	_map_btn = btn
	btn.text = Localization.t("Map", "الخريطة")
	btn.position = Vector2(14, 254)
	btn.custom_minimum_size = Vector2(96, 42)
	btn.add_theme_font_size_override("font_size", 16)
	btn.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	for state_name in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.08, 0.10, 0.14, 0.42 if state_name == "normal" else 0.62)
		sb.border_color = Color(1, 1, 1, 0.35)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(999)
		sb.anti_aliasing = true
		btn.add_theme_stylebox_override(state_name, sb)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(toggle_map)
	layer.add_child(btn)
	_compass = CompassCanvas.new()
	_compass.set("sys", self)
	_compass.set_anchors_preset(Control.PRESET_FULL_RECT)
	_compass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_compass.visible = false # Item 5: banner arrow + rotating minimap replace compass strip
	layer.add_child(_compass)
	_canvas = MapCanvas.new()
	_canvas.set("sys", self)
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.visible = false
	layer.add_child(_canvas)

func _update_counter() -> void:
	if _counter_lbl:
		_counter_lbl.text = Localization.t("Objectives: %d/%d",
			"الأهداف: %d/%d") % [_found.size(), COLLECTIBLES.size()]

## Program 7: language toggled — relabel button/counter, redraw map.
func refresh() -> void:
	if _map_btn:
		_map_btn.text = Localization.t("Map", "الخريطة")
	_update_counter()
	if _canvas:
		_canvas.queue_redraw()
	if _compass:
		_compass.queue_redraw()

func _tier_name(tier: int) -> String:
	return Localization.t(TIER_NAME_EN[tier], TIER_NAME_AR[tier])

# ------------------------------------------------------------------ input
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_M:
			# M was the old English waypoint-mission cycler; the map is
			# its professional replacement (consumed before _unhandled).
			toggle_map()
			get_viewport().set_input_as_handled()
		elif _map_open and event.keycode in [KEY_ESCAPE, KEY_B]:
			close_map()
			get_viewport().set_input_as_handled()

func toggle_map() -> void:
	if _map_open:
		close_map()
	else:
		open_map()

func open_map() -> void:
	_map_open = true
	_canvas.visible = true
	_canvas.queue_redraw()
	get_tree().paused = true
	_d.call("audio_call", ["play_ui"], {1: ["confirm"]})

func close_map() -> void:
	_map_open = false
	_canvas.visible = false
	get_tree().paused = false

# ------------------------------------------------------------------ loop
func _process(delta: float) -> void:
	if _map_open:
		_redraw_t -= delta
		if _redraw_t <= 0.0:
			_redraw_t = 0.15
			_canvas.queue_redraw()
		return
	_spin_t += delta
	if _compass:
		_compass.queue_redraw()
	if _d == null:
		return
	var pp: Vector3 = _d.call("player_pos")
	for e in _nodes:
		if _found.has(int(e["id"])):
			continue
		var node: Node3D = e["node"]
		var dist2 := Vector2(node.global_position.x - pp.x,
			node.global_position.z - pp.z).length()
		if dist2 > 90.0:
			continue
		(e["mi"] as MeshInstance3D).rotate_y(delta * 2.6)
		node.position.y += sin(_spin_t * 2.2 + float(e["id"])) * delta * 0.18
		if not bool(e["snapped"]) and dist2 < 70.0:
			e["snapped"] = true
			_ground_snap(e)
		if dist2 < PICKUP_R and absf(node.global_position.y - (pp.y + 1.0)) < PICKUP_DY:
			_collect(e)

func _ground_snap(e: Dictionary) -> void:
	# One-time: align authored hover height to streamed ground. Only
	# accepts plausible ground so a rooftop/wall hit never relocates a
	# street goal out of reach.
	var node: Node3D = e["node"]
	var tier := int(e["tier"])
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var from := Vector3(node.global_position.x, node.global_position.y + 25.0,
		node.global_position.z)
	var to := Vector3(node.global_position.x, -5.0, node.global_position.z)
	var q := PhysicsRayQueryParameters3D.create(from, to)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return
	var gy := float((hit["position"] as Vector3).y)
	var hover: float = [1.3, 4.4, 1.3][tier]
	if tier == TIER_HARD and node.global_position.y > 5.0:
		hover = 1.5 # bridge deck goals sit above the deck surface
		if gy > 3.0 and gy < 8.0:
			node.position.y = gy + hover
		return
	if gy > -1.5 and gy < 2.5:
		node.position.y = gy + hover

func _collect(e: Dictionary) -> void:
	var id := int(e["id"])
	var tier := int(e["tier"])
	_found[id] = true
	(e["node"] as Node3D).visible = false
	var reward := int(TIER_REWARD[tier])
	_d.call("feedback", Localization.t("%s objective! (%d/%d)",
		"هدف %s! (%d/%d)") % [_tier_name(tier),
		_found.size(), COLLECTIBLES.size()])
	_d.call("add_cash", reward, Localization.t("Objective reward", "مكافأة هدف"))
	_d.call("snd_pickup")
	if MILESTONES.has(_found.size()):
		var bonus := int(MILESTONES[_found.size()])
		if _found.size() >= COLLECTIBLES.size():
			_d.call("feedback", Localization.t(
				"You collected every objective! City legend!",
				"جمعت كل الأهداف! أنت أسطورة المدينة"))
		_d.call("add_cash", bonus, Localization.t(
			"Milestone bonus: %d objectives", "مكافأة إنجاز %d هدف") % _found.size())
		_d.call("snd_stinger", "mission_complete")
	_update_counter()
	if _missions and _missions.has_method("save_progress"):
		_missions.call("save_progress")
	_d.call("_log", "collectible %d tier %d found %d/%d" % [
		id, tier, _found.size(), COLLECTIBLES.size()])

func nearest_remaining() -> Vector3:
	var pp: Vector3 = _d.call("player_pos")
	var best := Vector3.ZERO
	var best_d := 1e9
	for e in _nodes:
		if _found.has(int(e["id"])):
			continue
		var p: Vector3 = (e["node"] as Node3D).global_position
		var d := pp.distance_squared_to(p)
		if d < best_d:
			best_d = d
			best = p
	return best

# ------------------------------------------------------------------ draw
func _w2m(p: Vector3, rect: Rect2) -> Vector2:
	return rect.position + Vector2(
		(p.x + WORLD_HALF) / (WORLD_HALF * 2.0) * rect.size.x,
		(p.z + WORLD_HALF) / (WORLD_HALF * 2.0) * rect.size.y)

func _district_color(d: int) -> Color:
	match d:
		CityGridData.District.DOWNTOWN: return Color(0.23, 0.27, 0.36)
		CityGridData.District.FINANCIAL: return Color(0.16, 0.30, 0.42)
		CityGridData.District.INDUSTRIAL: return Color(0.34, 0.28, 0.20)
		CityGridData.District.HIGHWAY: return Color(0.25, 0.27, 0.25)
		_: return Color(0.18, 0.32, 0.22)

func _draw_map(c: Control) -> void:
	var vp := c.size
	var font := ThemeDB.fallback_font
	c.draw_rect(Rect2(Vector2.ZERO, vp), Color(0.03, 0.05, 0.09, 0.94))
	var map_size := minf(vp.y * 0.90, vp.x * 0.66)
	var rect := Rect2(Vector2(vp.x * 0.04, (vp.y - map_size) * 0.5),
		Vector2(map_size, map_size))
	# Sea base, then district cells + roads.
	c.draw_rect(rect, Color(0.08, 0.32, 0.55))
	var cell_px := map_size / 20.0
	for gx in range(20):
		for gz in range(20):
			var cell = _grid.get_cell(gx, gz)
			var r := Rect2(rect.position + Vector2(gx * cell_px, gz * cell_px),
				Vector2(cell_px, cell_px))
			if cell.is_coastal_water:
				continue
			c.draw_rect(r, _district_color(cell.district))
			c.draw_rect(r, Color(0, 0, 0, 0.18), false, 1.0)
			if cell.road_mask != 0:
				var ctr := r.get_center()
				var rc := Color(0.85, 0.72, 0.35, 0.9) if cell.is_highway \
					else Color(0.62, 0.66, 0.72, 0.75)
				var wdt := 3.2 if cell.is_highway else 2.0
				if cell.road_mask & CityGridData.DIR_N:
					c.draw_line(ctr, ctr + Vector2(0, -cell_px * 0.5), rc, wdt)
				if cell.road_mask & CityGridData.DIR_S:
					c.draw_line(ctr, ctr + Vector2(0, cell_px * 0.5), rc, wdt)
				if cell.road_mask & CityGridData.DIR_W:
					c.draw_line(ctr, ctr + Vector2(-cell_px * 0.5, 0), rc, wdt)
				if cell.road_mask & CityGridData.DIR_E:
					c.draw_line(ctr, ctr + Vector2(cell_px * 0.5, 0), rc, wdt)
	c.draw_rect(rect, Color(0.85, 0.90, 1.0, 0.9), false, 2.5)
	# District + sea labels (Arabic).
	var labels := [
		["Financial District", "الحي المالي", Vector3(700, 0, -480)],
		["Downtown", "وسط المدينة", Vector3(-50, 0, 0)],
		["Industrial & Port", "الصناعية والميناء", Vector3(-580, 0, 520)],
		["Corniche & Marina", "الكورنيش والمارينا", Vector3(-350, 0, -855)],
		["Suburbs", "الضواحي", Vector3(620, 0, 620)],
		["Highway", "الطريق السريع", Vector3(0, 0, -750)],
		["The Sea", "البحر", Vector3(-100, 0, -950)],
		["The Sea", "البحر", Vector3(950, 0, 300)],
	]
	for item in labels:
		var p := _w2m(item[2], rect)
		var txt := Localization.t(str(item[0]), str(item[1]))
		c.draw_string(font, p + Vector2(-109, 1), txt,
			HORIZONTAL_ALIGNMENT_CENTER, 220, 19, Color(0, 0, 0, 0.75))
		c.draw_string(font, p + Vector2(-110, 0), txt, HORIZONTAL_ALIGNMENT_CENTER, 220, 19,
			Color(0.94, 0.97, 1.0, 0.95))
	# Gang territories.
	for t in [[Localization.t("Violet Gang Turf", "حي العصابة البنفسجية"), Vector3(461, 0, -76), Color(0.72, 0.38, 1.0)],
			[Localization.t("Red Gang Turf", "حي العصابة الحمراء"), Vector3(369, 0, -32), Color(0.90, 0.22, 0.22)],
			[Localization.t("Harbor Gang Turf", "حي عصابة الميناء"), Vector3(847, 0, -331), Color(0.20, 0.85, 0.78)]]:
		var p := _w2m(t[1], rect)
		c.draw_circle(p, 30.0 / 2000.0 * map_size, Color(t[2].r, t[2].g, t[2].b, 0.20))
		c.draw_arc(p, 30.0 / 2000.0 * map_size, 0, TAU, 32, t[2], 1.6)
	# Collectibles: remaining = tier dot, found = dim tick.
	for e in _nodes:
		var p := _w2m((e["node"] as Node3D).global_position, rect)
		if _found.has(int(e["id"])):
			c.draw_line(p + Vector2(-3, 0), p + Vector2(-1, 3), Color(0.5, 0.9, 0.5, 0.8), 1.6)
			c.draw_line(p + Vector2(-1, 3), p + Vector2(4, -3), Color(0.5, 0.9, 0.5, 0.8), 1.6)
		else:
			c.draw_circle(p, 4.4, TIER_COLOR[int(e["tier"])])
			c.draw_arc(p, 4.4, 0, TAU, 12, Color(0, 0, 0, 0.6), 1.0)
	# Services.
	_pin(c, rect, Vector3(568.5, 0, -158), Color(1.0, 0.35, 0.30),
		Localization.t("Gun Shop", "محل الأسلحة"), font, Vector2(-86, -12))
	var svc = _d.get("svc")
	if svc != null and svc.has_method("get_station_positions"):
		for pos in svc.call("get_station_positions"):
			_pin(c, rect, pos, Color(0.20, 0.80, 1.0),
				Localization.t("Garage & Service", "ورشة وخدمة"), font)
	# Phase 8 enterable buildings (gun shop/garage/police/hospital pins
	# above stay as the service markers; these are the actual doors).
	for m in InteriorManager.enterable_map_markers():
		_pin(c, rect, m["pos"], m["color"],
			Localization.pick(m, "label"), font)
	# Mission starts (state from MissionSystem).
	if _missions and _missions.has_method("mission_states"):
		var labelled := false
		for m in _missions.call("mission_states"):
			var p := _w2m(m["pos"], rect)
			var col: Color = m["color"]
			if m["state"] == "locked":
				col = Color(0.45, 0.45, 0.48)
			elif m["state"] == "done":
				col = Color(0.35, 0.95, 0.45)
			c.draw_rect(Rect2(p - Vector2(6, 6), Vector2(12, 12)), col)
			c.draw_rect(Rect2(p - Vector2(6, 6), Vector2(12, 12)), Color.WHITE, false, 1.6)
			if m["state"] == "available" and not labelled:
				labelled = true
				c.draw_string(font, p + Vector2(12, 5),
					Localization.t("Next Mission: ", "المهمة التالية: ")
						+ Localization.pick(m, "name"),
					HORIZONTAL_ALIGNMENT_LEFT, 240, 16, Color(1.0, 0.92, 0.55))
	# Phase 9 story objective pin (gold diamond + label).
	if _missions and _missions.has_method("story_map_markers"):
		for m in _missions.call("story_map_markers"):
			var p := _w2m(m["pos"], rect)
			var col: Color = m["color"]
			c.draw_colored_polygon(PackedVector2Array([
				p + Vector2(0, -11), p + Vector2(9, 0),
				p + Vector2(0, 11), p + Vector2(-9, 0)]), col)
			c.draw_polyline(PackedVector2Array([
				p + Vector2(0, -11), p + Vector2(9, 0), p + Vector2(0, 11),
				p + Vector2(-9, 0), p + Vector2(0, -11)]), Color.WHITE, 1.8)
			c.draw_string(font, p + Vector2(14, 5), Localization.pick(m, "label"),
				HORIZONTAL_ALIGNMENT_LEFT, 300, 16, Color(1.0, 0.92, 0.55))
	# Player arrow (rotates with heading).
	var pp: Vector3 = _d.call("player_pos")
	var fwd: Vector3 = _d.call("hero_forward")
	var mp := _w2m(pp, rect)
	var f2 := Vector2(fwd.x, fwd.z).normalized()
	if f2.length() < 0.1:
		f2 = Vector2(0, -1)
	var r2 := Vector2(-f2.y, f2.x)
	var pts := PackedVector2Array([mp + f2 * 13.0, mp - f2 * 8.0 + r2 * 7.0,
		mp - f2 * 8.0 - r2 * 7.0])
	c.draw_circle(mp, 15.0, Color(1, 1, 1, 0.18))
	c.draw_colored_polygon(pts, Color(1.0, 0.25, 0.20))
	c.draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[0]]), Color.WHITE, 1.8)
	# North indicator.
	var np := rect.position + Vector2(rect.size.x - 26, 34)
	c.draw_circle(np, 17.0, Color(0.05, 0.08, 0.13, 0.85))
	c.draw_colored_polygon(PackedVector2Array([np + Vector2(0, -12),
		np + Vector2(5, 4), np + Vector2(-5, 4)]), Color(1.0, 0.85, 0.30))
	c.draw_string(font, np + Vector2(-30, 15),
		Localization.t("N", "شمال"), HORIZONTAL_ALIGNMENT_CENTER,
		60, 13, Color(1.0, 0.92, 0.55))
	# Title + legend panel (right).
	var lx := rect.position.x + rect.size.x + 28.0
	c.draw_string(font, Vector2(lx, rect.position.y + 30),
		Localization.t("City Map", "خريطة المدينة"),
		HORIZONTAL_ALIGNMENT_LEFT, 340, 34, Color(1.0, 0.88, 0.40))
	c.draw_string(font, Vector2(lx, rect.position.y + 62),
		Localization.t("Objectives: %d/%d   •   Missions done: %d",
			"الأهداف: %d/%d   •   مهام مكتملة: %d") % [_found.size(),
		COLLECTIBLES.size(), int(_missions.get("completed")) if _missions else 0],
		HORIZONTAL_ALIGNMENT_LEFT, 340, 18, Color(0.90, 0.94, 1.0))
	var legend := [
		[Color(1.0, 0.25, 0.20), Localization.t("You & your heading", "موقعك واتجاهك")],
		[Color(1.0, 0.85, 0.25), Localization.t("Mission available", "مهمة متاحة")],
		[Color(0.45, 0.45, 0.48), Localization.t("Mission locked", "مهمة مقفلة")],
		[Color(0.35, 0.95, 0.45), Localization.t("Mission complete", "مهمة مكتملة")],
		[Color(1.0, 0.35, 0.30), Localization.t("Gun Shop", "محل الأسلحة")],
		[Color(0.20, 0.80, 1.0), Localization.t("Garage & Service", "ورشة وخدمة")],
		[Color(0.30, 0.55, 1.0), Localization.t("Police Station", "مركز الشرطة")],
		[Color(0.35, 0.95, 0.55), Localization.t("Hospital", "المستشفى")],
		[Color(0.95, 0.75, 0.35), Localization.t("Enterable building [E]", "مبنى قابل للدخول [E]")],
		[Color(1.0, 0.82, 0.25), Localization.t("Story objective ★", "هدف القصة ★")],
		[TIER_COLOR[0], Localization.t("Easy objective: 50 CR", "هدف سهل: 50 CR")],
		[TIER_COLOR[1], Localization.t("Medium objective: 120 CR", "هدف متوسط: 120 CR")],
		[TIER_COLOR[2], Localization.t("Hard objective: 300 CR", "هدف صعب: 300 CR")],
		[Color(0.5, 0.9, 0.5), Localization.t("Objective collected ✓", "هدف تم جمعه ✓")],
	]
	var ly := rect.position.y + 104.0
	for item in legend:
		c.draw_circle(Vector2(lx + 9, ly - 6), 7.0, item[0])
		c.draw_string(font, Vector2(lx + 26, ly), item[1],
			HORIZONTAL_ALIGNMENT_LEFT, 300, 17, Color(0.92, 0.95, 1.0))
		ly += 30.0
	c.draw_string(font, Vector2(lx, ly + 16),
		Localization.t("Milestone bonuses:", "مكافآت الإنجاز:"),
		HORIZONTAL_ALIGNMENT_LEFT, 320, 16, Color(1.0, 0.85, 0.45))
	c.draw_string(font, Vector2(lx, ly + 40),
		Localization.t("10 objectives: 250 • 25: 750", "10 أهداف: 250 • 25: 750"),
		HORIZONTAL_ALIGNMENT_LEFT, 320, 16, Color(1.0, 0.85, 0.45))
	c.draw_string(font, Vector2(lx, ly + 64),
		Localization.t("40: 1500 • All: 5000 CR", "40: 1500 • الكل: 5000 CR"),
		HORIZONTAL_ALIGNMENT_LEFT, 320, 16, Color(1.0, 0.85, 0.45))
	c.draw_string(font, Vector2(rect.position.x, vp.y - 18),
		Localization.t("[M] or [Esc] close map", "[M] أو [Esc] إغلاق الخريطة"),
		HORIZONTAL_ALIGNMENT_LEFT, 400, 16,
		Color(0.75, 0.82, 0.92))

func _pin(c: Control, rect: Rect2, pos: Vector3, col: Color, label: String, font: Font, label_off: Vector2 = Vector2(10, 5)) -> void:
	var p := _w2m(pos, rect)
	c.draw_circle(p, 7.0, col)
	c.draw_arc(p, 7.0, 0, TAU, 16, Color.WHITE, 1.8)
	c.draw_circle(p, 2.4, Color.WHITE)
	c.draw_string(font, p + label_off, label,
		HORIZONTAL_ALIGNMENT_LEFT, 200, 15, Color.WHITE)

func _draw_compass(c: Control) -> void:
	if _map_open or _d == null:
		return
	var vp := c.size
	var font := ThemeDB.fallback_font
	var w := minf(520.0, vp.x * 0.55)
	var x0 := (vp.x - w) * 0.5
	var y := 14.0
	c.draw_rect(Rect2(x0, y, w, 30), Color(0.04, 0.06, 0.10, 0.55))
	c.draw_rect(Rect2(x0, y, w, 30), Color(1, 1, 1, 0.25), false, 1.0)
	var cam_fwd: Vector3 = _d.call("camera_forward")
	var heading := atan2(cam_fwd.x, -cam_fwd.z) # 0 = north (-Z)
	var pp: Vector3 = _d.call("player_pos")
	# Cardinals: bearing 0 N, PI/2 E, PI S, -PI/2 W.
	for item in [[0.0, Localization.t("N", "شمال"), Color(1.0, 0.85, 0.30)],
			[PI * 0.5, Localization.t("E", "شرق"), Color.WHITE],
			[PI, Localization.t("S", "جنوب"), Color.WHITE],
			[-PI * 0.5, Localization.t("W", "غرب"), Color.WHITE]]:
		var rel := wrapf(float(item[0]) - heading, -PI, PI)
		if absf(rel) > 1.25:
			continue
		var x := x0 + w * 0.5 + rel / 1.25 * w * 0.5
		c.draw_string(font, Vector2(x - 40, y + 21), item[1],
			HORIZONTAL_ALIGNMENT_CENTER, 80, 16, item[2])
	# Objective diamond: active mission target, else nearest collectible.
	var target := Vector3.ZERO
	var label := ""
	if _missions and _missions.has_method("objective_target"):
		target = _missions.call("objective_target")
		if target != Vector3.ZERO:
			label = Localization.t("Mission", "المهمة")
	if target == Vector3.ZERO and _found.size() < COLLECTIBLES.size():
		target = nearest_remaining()
		label = Localization.t("Nearest objective", "أقرب هدف")
	if target != Vector3.ZERO:
		var d := target - pp
		var dist := int(Vector2(d.x, d.z).length())
		var bearing := atan2(d.x, -d.z)
		var rel2 := clampf(wrapf(bearing - heading, -PI, PI), -1.25, 1.25)
		var x2 := x0 + w * 0.5 + rel2 / 1.25 * w * 0.5
		var ctr := Vector2(x2, y + 15)
		c.draw_colored_polygon(PackedVector2Array([ctr + Vector2(0, -8),
			ctr + Vector2(6, 0), ctr + Vector2(0, 8), ctr + Vector2(-6, 0)]),
			Color(1.0, 0.82, 0.20))
		c.draw_string(font, Vector2(x0 + w * 0.5 - 100, y + 48),
			Localization.t("%s: %d m", "%s: %dم") % [label, dist],
			HORIZONTAL_ALIGNMENT_CENTER, 200, 15,
			Color(1.0, 0.88, 0.45))
	# Centre tick.
	c.draw_line(Vector2(x0 + w * 0.5, y + 2), Vector2(x0 + w * 0.5, y + 10),
		Color(1.0, 0.4, 0.35), 2.0)
