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
##    bonuses, HUD counter «: X/50».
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
# P8-B2: expansion layout (bridge/island/desert) for truthful maps.
const ExpansionData := preload("res://Scripts/CityV2/WorldExpansionData.gd")
var _map_zoom_city := false # false = whole world, true = city close-up
const TIER_EASY := 0
const TIER_MEDIUM := 1
const TIER_HARD := 2
const TIER_REWARD := [50, 120, 300]
const TIER_NAME_AR := ["", "", ""]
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
# P10-2C GPS: tap a marker on the full map -> route line on the map
# and the minimap until arrival (12 m) or cleared. Marker hit list
# is rebuilt every map draw (positions are truthful, never stale).
var _gps_pos := Vector3.ZERO
var _gps_label := ""
var _gps_active := false
# P11-WS4 road-graph GPS: coarse A* over the real road network --
# city cells with a road_mask (centreline nodes, highway edges
# cheaper so routes prefer arterials), the ExpansionData bridge /
# island-loop / desert / turnaround polylines, Port Umbra streets
# and the marina->Umbra boat channel. ~350 nodes, recalculated when
# the player moves 40 m or strays 70 m off-route (max ~2 Hz), so
# the route bends along roads on the full map AND the minimap
# instead of the old straight dashed line.
var _gps_nodes := PackedVector2Array() # world XZ
var _gps_adj: Array = [] # per node: Array of [idx, cost]
var _gps_node_keys: Dictionary = {}
var _gps_route := PackedVector2Array() # world XZ, player..dest
var _gps_route_len := 0.0
var _gps_route_from := Vector2.INF
var _gps_recalc_t := 0.0
var _map_markers: Array = [] # {pos:Vector3, label:String, screen:Vector2}
var _map_rect := Rect2()
var _map_btns: Array[Button] = []
var _gps_clear_btn: Button = null
var _spin_t := 0.0
# P8-B1 tutorial hints sequence
var _tut_panel: PanelContainer = null
var _tut_lbl: Label = null
var _tut_step := -1 # -1 idle, 0..4 showing, 99 done
var _tut_t := 0.0
var _tut_check_t := 0.0
var _tut_steps: Array = []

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
	add_to_group("map_system") # P10-2C minimap GPS line reads gps_target()
	_d = director
	_missions = missions
	process_mode = Node.PROCESS_MODE_ALWAYS
	_grid = CityGridData.new()
	_build_gps_graph()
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
## P9-WS3 task 7: collectibles were a bare unshaded yellow box
## (Ashraf photo: unexplained floating square). Now a spinning gold
## coin with an embossed star on both faces, a ground ring under it
## and a near-only label naming the reward -- purpose is obvious at
## player distance, nothing unexplained floats.
func _coin_star_mesh() -> ArrayMesh:
	var pts: Array[Vector2] = []
	for i in range(10):
		var r := 0.27 if i % 2 == 0 else 0.115
		var a := PI * 0.5 + float(i) * TAU / 10.0
		pts.append(Vector2(cos(a) * r, sin(a) * r))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var d := 0.02
	for i in range(10):
		var a2 := pts[i]
		var b2 := pts[(i + 1) % 10]
		st.set_normal(Vector3(0, 0, 1))
		st.add_vertex(Vector3(0, 0, d)); st.add_vertex(Vector3(a2.x, a2.y, d)); st.add_vertex(Vector3(b2.x, b2.y, d))
		st.set_normal(Vector3(0, 0, -1))
		st.add_vertex(Vector3(0, 0, -d)); st.add_vertex(Vector3(b2.x, b2.y, -d)); st.add_vertex(Vector3(a2.x, a2.y, -d))
		var n := Vector3(b2.y - a2.y, a2.x - b2.x, 0).normalized()
		st.set_normal(n)
		st.add_vertex(Vector3(a2.x, a2.y, -d)); st.add_vertex(Vector3(b2.x, b2.y, -d)); st.add_vertex(Vector3(b2.x, b2.y, d))
		st.add_vertex(Vector3(a2.x, a2.y, -d)); st.add_vertex(Vector3(b2.x, b2.y, d)); st.add_vertex(Vector3(a2.x, a2.y, d))
	return st.commit()

func _build_collectibles() -> void:
	var coin_meshes: Array = []
	var coin_mats: Array = []
	var star_mats: Array = []
	var ring_mats: Array = []
	for tier in range(3):
		var cm := CylinderMesh.new()
		var cr := 0.42 if tier < 2 else 0.52
		cm.top_radius = cr
		cm.bottom_radius = cr
		cm.height = 0.10
		cm.radial_segments = 28
		coin_meshes.append(cm)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = TIER_COLOR[tier]
		mat.metallic = 0.85
		mat.roughness = 0.28
		mat.emission_enabled = true
		mat.emission = TIER_COLOR[tier]
		mat.emission_energy_multiplier = 0.35
		coin_mats.append(mat)
		var smat := StandardMaterial3D.new()
		smat.albedo_color = Color(1.0, 0.96, 0.82)
		smat.metallic = 0.6
		smat.roughness = 0.35
		smat.emission_enabled = true
		smat.emission = TIER_COLOR[tier]
		smat.emission_energy_multiplier = 0.55
		star_mats.append(smat)
		var rmat := StandardMaterial3D.new()
		rmat.albedo_color = Color(TIER_COLOR[tier].r, TIER_COLOR[tier].g,
			TIER_COLOR[tier].b, 0.85)
		rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring_mats.append(rmat)
	var star_mesh := _coin_star_mesh()
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.58
	ring_mesh.outer_radius = 0.72
	ring_mesh.rings = 28
	ring_mesh.ring_segments = 8
	var beam_mesh := CylinderMesh.new()
	beam_mesh.top_radius = 0.10
	beam_mesh.bottom_radius = 0.18
	beam_mesh.height = 7.0
	beam_mesh.radial_segments = 10
	for i in range(COLLECTIBLES.size()):
		var c: Array = COLLECTIBLES[i]
		var tier := int(c[3])
		var node := Node3D.new()
		node.name = "Collectible_%02d" % i
		node.position = Vector3(float(c[0]), float(c[1]), float(c[2]))
		add_child(node)
		var spinner := Node3D.new()
		spinner.name = "CoinSpinner"
		node.add_child(spinner)
		var coin := MeshInstance3D.new()
		coin.name = "GoldCoin"
		coin.mesh = coin_meshes[tier]
		coin.material_override = coin_mats[tier]
		coin.rotation_degrees = Vector3(90, 0, 0) # disc face to player
		coin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		coin.visibility_range_end = 130.0
		spinner.add_child(coin)
		for side in [-1.0, 1.0]:
			var star := MeshInstance3D.new()
			star.name = "CoinStar"
			star.mesh = star_mesh
			star.material_override = star_mats[tier]
			star.position.z = side * 0.055
			if tier == TIER_HARD:
				star.scale = Vector3.ONE * 1.24
			star.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			star.visibility_range_end = 130.0
			spinner.add_child(star)
		# Ground ring under the coin (easy tier: on the ground itself).
		var ring := MeshInstance3D.new()
		ring.name = "GroundRing"
		ring.mesh = ring_mesh
		ring.material_override = ring_mats[tier]
		ring.scale = Vector3(1.0, 0.18, 1.0)
		ring.position.y = -float(c[1]) + 0.16 if tier == TIER_EASY else -0.85
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.visibility_range_end = 130.0
		node.add_child(ring)
		# Near-only purpose label.
		var lbl := Label3D.new()
		lbl.name = "ObjectiveLabel"
		lbl.text = "OBJECTIVE  +%d CR" % int(TIER_REWARD[tier])
		lbl.font_size = 64
		lbl.pixel_size = 0.0075
		lbl.modulate = Color(1.0, 0.88, 0.40)
		lbl.outline_size = 12
		lbl.outline_modulate = Color(0.05, 0.04, 0.02, 0.95)
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = false
		lbl.position.y = 0.95
		lbl.visibility_range_end = 28.0
		node.add_child(lbl)
		if tier == TIER_HARD:
			var beam := MeshInstance3D.new()
			beam.name = "HardBeam"
			beam.mesh = beam_mesh
			var bmat := StandardMaterial3D.new()
			bmat.albedo_color = Color(TIER_COLOR[tier].r, TIER_COLOR[tier].g,
				TIER_COLOR[tier].b, 0.16)
			bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			beam.material_override = bmat
			beam.position.y = 3.5
			beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			beam.visibility_range_end = 220.0
			node.add_child(beam)
		node.visible = not _found.has(i)
		_nodes.append({"id": i, "tier": tier, "node": node, "mi": spinner, "snapped": false})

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
	btn.text = Localization.t("Map", "Map")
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
	_canvas.gui_input.connect(_on_map_gui_input)
	# P10-2C touch map controls (was [M]/[Z]/[Esc] keyboard only):
	# big Close / Zoom / Clear-GPS buttons, shown only while open.
	_make_map_btn(layer, "MapCloseBtn", "✕ Close", -1,
		func() -> void: close_map())
	_make_map_btn(layer, "MapZoomBtn", "City / World", -2,
		func() -> void:
			_map_zoom_city = not _map_zoom_city
			_canvas.queue_redraw())
	_gps_clear_btn = _make_map_btn(layer, "MapClearGpsBtn", "Clear GPS", -3,
		func() -> void: clear_gps())
	_build_tutorial_ui(layer)

func _make_map_btn(layer: CanvasLayer, btn_name: String, text: String,
		slot: int, cb: Callable) -> Button:
	var b := Button.new()
	b.name = btn_name
	b.text = text
	b.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	# Slots stack down the top-right corner, clear of the legend.
	b.position = Vector2(-176, 16 + (-slot - 1) * 62)
	b.custom_minimum_size = Vector2(160, 52)
	b.size = Vector2(160, 52)
	b.add_theme_font_size_override("font_size", 17)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	for state_name in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.08, 0.12, 0.20, 0.92) if state_name == "normal" \
			else Color(0.14, 0.24, 0.40, 0.96)
		sb.border_color = Color(1.0, 0.82, 0.30, 0.85)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(12)
		b.add_theme_stylebox_override(state_name, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.focus_mode = Control.FOCUS_NONE
	b.visible = false
	b.pressed.connect(cb)
	layer.add_child(b)
	_map_btns.append(b)
	return b

## P10-2C GPS public API (minimap + harness).
func gps_target() -> Dictionary:
	return {"active": _gps_active, "pos": _gps_pos, "label": _gps_label}

## P11-WS4: road-following route for the minimap / harness.
## points = world XZ polyline (route start .. destination);
## length_m = by-road distance from the last recalculation point.
func gps_route() -> Dictionary:
	return {"active": _gps_active, "pos": _gps_pos, "label": _gps_label,
		"points": _gps_route, "length_m": _gps_route_len,
		"nodes": _gps_nodes.size()}

func set_gps(pos: Vector3, label: String) -> void:
	_gps_pos = pos
	_gps_label = label
	_gps_active = true
	_recalc_gps_route()
	if _canvas:
		_canvas.queue_redraw()
	if _d:
		_d.call("feedback", "GPS: " + label)

func clear_gps() -> void:
	_gps_active = false
	_gps_label = ""
	_gps_route = PackedVector2Array()
	_gps_route_len = 0.0
	_gps_route_from = Vector2.INF
	if _canvas:
		_canvas.queue_redraw()
	_sync_map_btns()

# ------------------------------------------------------- P11-WS4 graph
func _gps_add_node(p: Vector2) -> int:
	var key := Vector2i(roundi(p.x), roundi(p.y))
	if _gps_node_keys.has(key):
		return int(_gps_node_keys[key])
	var idx := _gps_nodes.size()
	_gps_nodes.append(p)
	_gps_adj.append([])
	_gps_node_keys[key] = idx
	return idx

func _gps_add_edge(a: int, b: int, cost_mult: float = 1.0) -> void:
	if a == b or a < 0 or b < 0:
		return
	for e in _gps_adj[a]:
		if int(e[0]) == b:
			return
	var cost := _gps_nodes[a].distance_to(_gps_nodes[b]) * cost_mult
	_gps_adj[a].append([b, cost])
	_gps_adj[b].append([a, cost])

func _gps_nearest_node(p: Vector2, exclude: Dictionary = {}) -> int:
	var best := -1
	var best_d := INF
	for i in range(_gps_nodes.size()):
		if exclude.has(i):
			continue
		var d := p.distance_squared_to(_gps_nodes[i])
		if d < best_d:
			best_d = d
			best = i
	return best

## Chain a polyline into the graph; optionally stitch its two ends
## to the nearest pre-existing node (bridge foot -> city avenue,
## desert merge -> ring road, boat dock -> corniche, ...).
func _gps_add_polyline(pts: Array, cost_mult: float,
		stitch_ends: bool = true, close_loop: bool = false) -> void:
	var own: Dictionary = {}
	var idxs: Array[int] = []
	for p in pts:
		var idx := _gps_add_node(p)
		own[idx] = true
		if idxs.is_empty() or idxs[-1] != idx:
			idxs.append(idx)
	for i in range(idxs.size() - 1):
		_gps_add_edge(idxs[i], idxs[i + 1], cost_mult)
	if idxs.size() < 2:
		return
	if close_loop and _gps_nodes[idxs[0]].distance_to(
			_gps_nodes[idxs[-1]]) < 160.0:
		_gps_add_edge(idxs[0], idxs[-1], cost_mult)
	if stitch_ends:
		for end_idx in [idxs[0], idxs[-1]]:
			var near := _gps_nearest_node(_gps_nodes[end_idx], own)
			if near >= 0 and _gps_nodes[end_idx].distance_to(
					_gps_nodes[near]) < 280.0:
				_gps_add_edge(end_idx, near, 1.0)

func _build_gps_graph() -> void:
	if not _gps_nodes.is_empty():
		return
	if _grid == null:
		_grid = CityGridData.new()
	# City: one node per road cell centre, edges along road_mask.
	var cell_idx: Dictionary = {}
	for gx in range(CityGridData.GRID_SIZE):
		for gz in range(CityGridData.GRID_SIZE):
			var cell = _grid.get_cell(gx, gz)
			if cell == null or cell.road_mask == 0:
				continue
			var c: Vector3 = _grid.cell_to_world_center(gx, gz)
			cell_idx[Vector2i(gx, gz)] = _gps_add_node(Vector2(c.x, c.z))
	for gx in range(CityGridData.GRID_SIZE):
		for gz in range(CityGridData.GRID_SIZE):
			var cell = _grid.get_cell(gx, gz)
			if cell == null or cell.road_mask == 0:
				continue
			var a := int(cell_idx[Vector2i(gx, gz)])
			# East + South only: every road edge is added once.
			for dir in [[CityGridData.DIR_E, Vector2i(gx + 1, gz)],
					[CityGridData.DIR_S, Vector2i(gx, gz + 1)]]:
				if cell.road_mask & int(dir[0]) == 0:
					continue
				var nk: Vector2i = dir[1]
				if not cell_idx.has(nk):
					continue
				var ncell = _grid.get_cell(nk.x, nk.y)
				var mult := 0.80 if (cell.is_highway
					or (ncell != null and ncell.is_highway)) else 1.0
				_gps_add_edge(a, int(cell_idx[nk]), mult)
	# Expansion: bridge, island loop, desert highway, turnaround.
	for line in ExpansionData.map_lines():
		var mult := 0.80 if str(line["kind"]) != "road" else 0.92
		_gps_add_polyline(line["pts"], mult, true, true)
	# Port Umbra streets (same centrelines the map draws).
	var umbra_lines: Array = []
	var main_line: Array = []
	for x in [1490.0, 1620.0, 1780.0, 1940.0, 2075.0]:
		main_line.append(Vector2(x, -260.0))
	umbra_lines.append(main_line)
	for x in [1620.0, 1780.0, 1940.0]:
		var v: Array = []
		for z in [-475.0, -400.0, -260.0, -120.0, -45.0]:
			v.append(Vector2(x, z))
		umbra_lines.append(v)
	for z in [-400.0, -120.0]:
		var h: Array = []
		for x in [1560.0, 1620.0, 1780.0, 1940.0, 2010.0]:
			h.append(Vector2(x, z))
		umbra_lines.append(h)
	for line2 in umbra_lines:
		_gps_add_polyline(line2, 1.0, false)
	# Boat channel marina -> Umbra dock (stitches to corniche/dock).
	_gps_add_polyline([Vector2(926, -255), Vector2(1060, -257),
		Vector2(1200, -258), Vector2(1330, -259), Vector2(1452, -260)],
		1.0, true)
	if _d:
		_d.call("_log", "gps graph: %d road nodes" % _gps_nodes.size())

## A* from the road node nearest the player to the one nearest the
## destination; short straight approach legs at both ends (you may
## be standing off-road / the marker may sit off-road).
func _recalc_gps_route() -> void:
	if not _gps_active or _d == null:
		return
	_build_gps_graph()
	var pp: Vector3 = _d.call("player_pos")
	var from := Vector2(pp.x, pp.z)
	var dest := Vector2(_gps_pos.x, _gps_pos.z)
	_gps_route_from = from
	_gps_recalc_t = 0.0
	if _gps_nodes.is_empty() or from.distance_to(dest) < 25.0:
		_gps_route = PackedVector2Array([from, dest])
		_gps_route_len = from.distance_to(dest)
		return
	var start := _gps_nearest_node(from)
	var goal := _gps_nearest_node(dest)
	var path: Array[int] = []
	if start == goal:
		path = [start]
	else:
		var n := _gps_nodes.size()
		var g := PackedFloat32Array()
		g.resize(n)
		var came := PackedInt32Array()
		came.resize(n)
		var closed := PackedByteArray()
		closed.resize(n)
		for i in range(n):
			g[i] = INF
			came[i] = -1
		g[start] = 0.0
		var open: Array[int] = [start]
		var goal_pos := _gps_nodes[goal]
		while not open.is_empty():
			var bi := 0
			var bf := INF
			for oi in range(open.size()):
				var f := g[open[oi]] + _gps_nodes[open[oi]].distance_to(goal_pos)
				if f < bf:
					bf = f
					bi = oi
			var cur := open[bi]
			open.remove_at(bi)
			if cur == goal:
				break
			if closed[cur] == 1:
				continue
			closed[cur] = 1
			for e in _gps_adj[cur]:
				var nb := int(e[0])
				var ng := g[cur] + float(e[1])
				if ng < g[nb]:
					g[nb] = ng
					came[nb] = cur
					if closed[nb] == 0:
						open.append(nb)
		if came[goal] == -1 and goal != start:
			# Disconnected (should not happen): honest straight line.
			_gps_route = PackedVector2Array([from, dest])
			_gps_route_len = from.distance_to(dest)
			return
		var cur2 := goal
		while cur2 != -1:
			path.push_front(cur2)
			if cur2 == start:
				break
			cur2 = came[cur2]
	var pts := PackedVector2Array()
	pts.append(from)
	for idx in path:
		var p := _gps_nodes[idx]
		if pts[-1].distance_to(p) > 10.0:
			pts.append(p)
	if pts[-1].distance_to(dest) > 4.0:
		pts.append(dest)
	else:
		pts[-1] = dest
	# Simplify collinear runs (long avenues = one segment).
	var simple := PackedVector2Array()
	for i in range(pts.size()):
		if i == 0 or i == pts.size() - 1:
			simple.append(pts[i])
			continue
		var d1 := (pts[i] - pts[i - 1]).normalized()
		var d2 := (pts[i + 1] - pts[i]).normalized()
		if d1.dot(d2) < 0.998:
			simple.append(pts[i])
	_gps_route = simple
	_gps_route_len = 0.0
	for i in range(simple.size() - 1):
		_gps_route_len += simple[i].distance_to(simple[i + 1])

## Remaining by-road distance from a live player position.
func gps_remaining_m(from: Vector2) -> float:
	if _gps_route.size() < 2:
		return from.distance_to(Vector2(_gps_pos.x, _gps_pos.z))
	var total := from.distance_to(_gps_route[1])
	for i in range(1, _gps_route.size() - 1):
		total += _gps_route[i].distance_to(_gps_route[i + 1])
	return total

func _gps_deviation(from: Vector2) -> float:
	var best := INF
	for i in range(_gps_route.size() - 1):
		var a := _gps_route[i]
		var b := _gps_route[i + 1]
		var ab := b - a
		var t := 0.0 if ab.length_squared() < 0.01 else clampf(
			(from - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		best = minf(best, from.distance_to(a + ab * t))
	return best

func _sync_map_btns() -> void:
	for b in _map_btns:
		b.visible = _map_open
	if _gps_clear_btn:
		_gps_clear_btn.visible = _map_open and _gps_active

## Tap/click on the full map: nearest marker within a finger-sized
## radius becomes the GPS target; tapping empty ground clears it.
func _on_map_gui_input(event: InputEvent) -> void:
	if not _map_open:
		return
	var tap := Vector2.INF
	if event is InputEventScreenTouch and event.pressed:
		tap = event.position
	elif event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		tap = event.position
	if tap == Vector2.INF:
		return
	var best: Dictionary = {}
	var best_d := 46.0 # finger radius in px
	for m in _map_markers:
		var d := tap.distance_to(m["screen"])
		if d < best_d:
			best_d = d
			best = m
	if best.is_empty():
		if _gps_active:
			clear_gps()
	else:
		set_gps(best["pos"], str(best["label"]))
		_sync_map_btns()
	get_viewport().set_input_as_handled()

func _update_counter() -> void:
	if _counter_lbl:
		_counter_lbl.text = Localization.t("Objectives: %d/%d",
			": %d/%d") % [_found.size(), COLLECTIBLES.size()]

## Program 7: language toggled — relabel button/counter, redraw map.
func refresh() -> void:
	if _map_btn:
		_map_btn.text = Localization.t("Map", "Map")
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
		elif _map_open and event.keycode == KEY_Z:
			_map_zoom_city = not _map_zoom_city
			_canvas.queue_redraw()
			get_viewport().set_input_as_handled()
		elif _map_open and event.keycode in [KEY_ESCAPE, KEY_B]:
			close_map()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_H and _tut_step >= 0 and _tut_step < 90:
			_end_tutorial()

func toggle_map() -> void:
	if _map_open:
		close_map()
	else:
		open_map()

func open_map() -> void:
	_map_open = true
	_canvas.visible = true
	_sync_map_btns()
	_canvas.queue_redraw()
	get_tree().paused = true
	_d.call("audio_call", ["play_ui"], {1: ["confirm"]})

func close_map() -> void:
	_map_open = false
	_canvas.visible = false
	_sync_map_btns()
	get_tree().paused = false

# ------------------------------------------------------------------ loop
func _process(delta: float) -> void:
	_tutorial_tick(delta)
	if _gps_active and _d != null and not _map_open:
		var pp_gps: Vector3 = _d.call("player_pos")
		if Vector2(pp_gps.x - _gps_pos.x, pp_gps.z - _gps_pos.z).length() < 12.0:
			var arrived := _gps_label
			clear_gps()
			_d.call("feedback", "Arrived: " + arrived)
		else:
			# P11-WS4: route follows the player -- recalc after
			# 40 m of travel or a 70 m detour off-route, ~2 Hz max.
			_gps_recalc_t += delta
			if _gps_recalc_t >= 0.5:
				_gps_recalc_t = 0.0
				var from2 := Vector2(pp_gps.x, pp_gps.z)
				if from2.distance_to(_gps_route_from) > 40.0 \
						or _gps_deviation(from2) > 70.0:
					_recalc_gps_route()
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
		(e["mi"] as Node3D).rotate_y(delta * 1.8) # P9-WS3 coin spinner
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
		"%s! (%d/%d)") % [_tier_name(tier),
		_found.size(), COLLECTIBLES.size()])
	_d.call("add_cash", reward, Localization.t("Objective reward", "Objective reward"))
	_d.call("snd_pickup")
	if MILESTONES.has(_found.size()):
		var bonus := int(MILESTONES[_found.size()])
		if _found.size() >= COLLECTIBLES.size():
			_d.call("feedback", Localization.t(
				"You collected every objective! City legend!",
				""))
		_d.call("add_cash", bonus, Localization.t(
			"Milestone bonus: %d objectives", "%d") % _found.size())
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

# ------------------------------------------------------------------ tutorial
## P8-B1: five short hints at game start — enterable places, missions,
## map, gangs, controls. Shown once (persisted), [H] skips. This is the
## direct answer to "I don't know where anything is".
func _build_tutorial_ui(layer: CanvasLayer) -> void:
	_tut_panel = PanelContainer.new()
	_tut_panel.name = "TutorialPanel"
	_tut_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_tut_panel.position = Vector2(-360, -212)
	_tut_panel.custom_minimum_size = Vector2(720, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.07, 0.12, 0.92)
	sb.border_color = Color(1.0, 0.82, 0.25)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(16)
	_tut_panel.add_theme_stylebox_override("panel", sb)
	_tut_panel.visible = false
	_tut_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_tut_panel)
	_tut_lbl = Label.new()
	_tut_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tut_lbl.add_theme_font_size_override("font_size", 20)
	_tut_lbl.add_theme_color_override("font_color", Color(0.96, 0.97, 1.0))
	_tut_panel.add_child(_tut_lbl)

func _tutorial_seen() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load("user://tutorial.cfg") == OK:
		return bool(cfg.get_value("tutorial", "seen", false))
	return false

func start_tutorial(force: bool = false) -> void:
	if _tut_step >= 0 and _tut_step < 90:
		return
	# P10-WS3: the IntroGuide chain owns first-run guidance now;
	# never stack the old tutorial box on top of it.
	if not force and _missions != null:
		var guide = _missions.get("intro_guide")
		if guide != null and int(guide.get("step")) < 90:
			_end_tutorial()
			return
	if not force and _tutorial_seen():
		_tut_step = 99
		return
	var pp: Vector3 = _d.call("player_pos") if _d else Vector3.ZERO
	var near: Dictionary = InteriorManager.nearest_enterable(pp)
	var near_name := Localization.pick(near, "label") if not near.is_empty() else ""
	var near_dist := int(near.get("dist", 0))
	_tut_steps = [
		Localization.t("⌂ ENTERABLE PLACES — Gold beams mark doors you can enter. Nearest: %s, %d m away (house icon on the minimap). Walk to the gold ring and tap ENTER.",
			"") % [near_name, near_dist],
		Localization.t("★ MISSIONS — The gold star on your minimap is the next mission giver, Walk to him and tap START JOB. Locked givers are grey stars.",
			""),
		Localization.t("🗺 MAP — Tap MAP for the full city map: house icons = enterable places, ★ = mission givers, coloured zones = gang turf. The legend explains every marker.",
			""),
		Localization.t("⚠ GANGS — Muted red, violet and teal zones (small flags + pavement tags in the street) are gang turf. They warn you first, then attack if you linger or walk in armed.",
			""),
		Localization.t("THE IDEA - Take jobs at the gold stars, earn cash, buy weapons at the red GUN SHOP, and own the city. Touch: left stick moves, INTERACT talks, WEAPON swaps your gun, ENTER opens doors.",
			""),
	]
	_tut_step = 0
	_tut_t = 7.5
	_show_tutorial_step()

func _show_tutorial_step() -> void:
	if _tut_panel == null or _tut_step < 0 or _tut_step >= _tut_steps.size():
		return
	_tut_panel.visible = true
	var dots := ""
	for i in range(_tut_steps.size()):
		dots += "●" if i == _tut_step else "○"
	_tut_lbl.text = "%s  %d/%d   %s\n%s\n%s" % [
		Localization.t("HOW TO PLAY", "HOW TO PLAY"), _tut_step + 1,
		_tut_steps.size(), dots, _tut_steps[_tut_step],
		Localization.t("", "")]

func _end_tutorial() -> void:
	_tut_step = 99
	if _tut_panel:
		_tut_panel.visible = false
	var cfg := ConfigFile.new()
	cfg.set_value("tutorial", "seen", true)
	cfg.save("user://tutorial.cfg")

func _tutorial_tick(delta: float) -> void:
	if _tut_step == -1:
		# Wait until the player actually starts (menu dismissed).
		_tut_check_t -= delta
		if _tut_check_t > 0.0:
			return
		_tut_check_t = 0.5
		var flow := get_tree().root.find_child("GameFlowUI", true, false)
		if flow != null and bool(flow.get("game_started")):
			start_tutorial()
		return
	if _tut_step >= 90 or _map_open:
		return
	_tut_t -= delta
	if _tut_t <= 0.0:
		_tut_step += 1
		if _tut_step >= _tut_steps.size():
			_end_tutorial()
		else:
			_tut_t = 7.5
			_show_tutorial_step()

# ------------------------------------------------------------------ draw
var _map_min := Vector2(-WORLD_HALF, -WORLD_HALF)
var _map_max := Vector2(WORLD_HALF, WORLD_HALF)

func _w2m(p: Vector3, rect: Rect2) -> Vector2:
	return rect.position + Vector2(
		(p.x - _map_min.x) / (_map_max.x - _map_min.x) * rect.size.x,
		(p.z - _map_min.y) / (_map_max.y - _map_min.y) * rect.size.y)

func _w2m2(p: Vector2, rect: Rect2) -> Vector2:
	return rect.position + Vector2(
		(p.x - _map_min.x) / (_map_max.x - _map_min.x) * rect.size.x,
		(p.y - _map_min.y) / (_map_max.y - _map_min.y) * rect.size.y)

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
	c.draw_rect(Rect2(Vector2.ZERO, vp), Color(0.03, 0.05, 0.09, 1.0))
	# P8-B2: whole-world view (city + bridge/island + desert) by
	# default; [Z] toggles the old city close-up. Aspect preserved.
	if _map_zoom_city:
		_map_min = Vector2(-WORLD_HALF, -WORLD_HALF)
		_map_max = Vector2(WORLD_HALF, WORLD_HALF)
	else:
		_map_min = ExpansionData.MAP_MIN
		_map_max = ExpansionData.MAP_MAX
	var world_w := _map_max.x - _map_min.x
	var world_h := _map_max.y - _map_min.y
	# P10-2C portrait: map on top (62% height), legend below it;
	# landscape keeps map left + legend right.
	var portrait := vp.y > vp.x
	var scale := minf(vp.x * 0.94 / world_w, vp.y * 0.60 / world_h) \
		if portrait else minf(vp.x * 0.60 / world_w, vp.y * 0.94 / world_h)
	var rect := Rect2(Vector2((vp.x - world_w * scale) * 0.5, vp.y * 0.02),
		Vector2(world_w * scale, world_h * scale)) if portrait else \
		Rect2(Vector2(vp.x * 0.03, (vp.y - world_h * scale) * 0.5),
		Vector2(world_w * scale, world_h * scale))
	_map_rect = rect
	_map_markers.clear()
	var map_size := rect.size.y
	# Sea base, then land: desert south-west, island, district cells.
	c.draw_rect(rect, Color(0.08, 0.32, 0.55))
	if not _map_zoom_city:
		var d0 := _w2m2(Vector2(-1300, 1000), rect)
		var d1 := _w2m2(Vector2(-200, 2900), rect)
		c.draw_rect(Rect2(d0, d1 - d0), Color(0.62, 0.50, 0.30))
		var ic := _w2m2(ExpansionData.ISLAND_CENTRE, rect)
		var ir := Vector2(ExpansionData.ISLAND_RADII.x * scale,
			ExpansionData.ISLAND_RADII.y * scale)
		var island_pts := PackedVector2Array()
		for i in range(33):
			var a := TAU * float(i) / 32.0
			island_pts.append(ic + Vector2(cos(a) * ir.x, sin(a) * ir.y))
		c.draw_colored_polygon(island_pts, Color(0.55, 0.58, 0.34))
		c.draw_polyline(island_pts, Color(0.85, 0.76, 0.52), 2.0)
		# P8-B3 Port Umbra: dark fog island east + boat channel.
		var uc := _w2m2(Vector2(1780, -260), rect)
		var ur := Vector2(310.0 * scale, 250.0 * scale)
		var umbra_pts := PackedVector2Array()
		for i in range(33):
			var a2 := TAU * float(i) / 32.0
			umbra_pts.append(uc + Vector2(cos(a2) * ur.x, sin(a2) * ur.y))
		c.draw_colored_polygon(umbra_pts, Color(0.16, 0.20, 0.19))
		c.draw_polyline(umbra_pts, Color(0.55, 0.65, 0.60), 2.0)
		# Town streets (truthful centrelines).
		for line2 in [[Vector2(1490, -260), Vector2(2075, -260)],
				[Vector2(1620, -475), Vector2(1620, -45)],
				[Vector2(1780, -475), Vector2(1780, -45)],
				[Vector2(1940, -475), Vector2(1940, -45)],
				[Vector2(1560, -400), Vector2(2010, -400)],
				[Vector2(1560, -120), Vector2(2010, -120)]]:
			c.draw_line(_w2m2(line2[0], rect), _w2m2(line2[1], rect),
				Color(0.62, 0.66, 0.62, 0.9), 2.2)
		# Buoyed boat route marina -> Port Umbra dock (dashed).
		var route_a := _w2m2(Vector2(926, -255), rect)
		var route_b := _w2m2(Vector2(1452, -260), rect)
		for i in range(14):
			var t0 := float(i) / 14.0
			var t1 := t0 + 0.035
			c.draw_line(route_a.lerp(route_b, t0),
				route_a.lerp(route_b, t1), Color(0.45, 0.85, 1.0), 2.6)
	var cell_px := 100.0 * scale
	for gx in range(20):
		for gz in range(20):
			var cell = _grid.get_cell(gx, gz)
			var r := Rect2(_w2m2(Vector2(-1000.0 + gx * 100.0,
				-1000.0 + gz * 100.0), rect), Vector2(cell_px, cell_px))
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
	# WS-D: Pinewood Forest land + river gorge under the loop roads.
	if not _map_zoom_city:
		var f0 := _w2m2(Vector2(240, 1060), rect)
		var f1 := _w2m2(Vector2(965, 2090), rect)
		c.draw_rect(Rect2(f0, f1 - f0), Color(0.16, 0.38, 0.20))
		var c0 := _w2m2(Vector2(-780, 1590), rect)
		var c1 := _w2m2(Vector2(240, 2070), rect)
		c.draw_rect(Rect2(c0, c1 - c0), Color(0.58, 0.47, 0.30))
		c.draw_line(_w2m2(Vector2(350, 1090), rect),
			_w2m2(Vector2(350, 2060), rect),
			Color(0.25, 0.55, 0.85), 4.0)
	# P8-B2: expansion roads (bridge, island loop, desert highway).
	for line in ExpansionData.map_lines():
		var pts := PackedVector2Array()
		for p in line["pts"]:
			pts.append(_w2m2(p, rect))
		var col := Color(0.92, 0.80, 0.45, 0.95)
		var wdt := 3.4 if line["kind"] != "road" else 2.4
		c.draw_polyline(pts, Color(0.10, 0.12, 0.16, 0.9), wdt + 2.2)
		c.draw_polyline(pts, col, wdt)
	# Service pins in the expansion: gas station + motel.
	_pin(c, rect, Vector3(ExpansionData.GAS_CENTRE.x, 0,
		ExpansionData.GAS_CENTRE.y), Color(0.95, 0.55, 0.15),
		Localization.t("Sahara Fuel (Gas)", "Sahara Fuel (Gas)"), font,
		Vector2(10, 5))
	_pin(c, rect, Vector3(ExpansionData.MOTEL_CENTRE.x, 0,
		ExpansionData.MOTEL_CENTRE.y), Color(0.85, 0.45, 0.85),
		Localization.t("Desert Rose Motel", "Desert Rose Motel"), font,
		Vector2(10, 5))
	# P8-B3 pins: ferry boat, Port Umbra places, race, photo, courier.
	_pin(c, rect, Vector3(926, 0, -250), Color(0.45, 0.85, 1.0),
		Localization.t("⛵ Boat to Port Umbra", "⛵ Boat to Port Umbra"),
		font, Vector2(10, -14))
	_pin(c, rect, Vector3(1452, 0, -260), Color(0.45, 0.90, 0.85),
		Localization.t("Umbra Dock", "Umbra Dock"), font, Vector2(-86, -14))
	_pin(c, rect, Vector3(1935, 0, -95), Color(0.95, 0.55, 0.30),
		Localization.t("Warehouse 13", "Warehouse 13"), font, Vector2(10, 5))
	_pin(c, rect, Vector3(1780, 0, -330), Color(0.80, 0.60, 0.95),
		Localization.t("Hotel Nocturne", "Hotel Nocturne"), font, Vector2(10, 5))
	_pin(c, rect, Vector3(-750, 0, 790), Color(0.30, 0.75, 1.0),
		Localization.t("🏁 Harbor Sprint Race", "🏁 Harbor Sprint Race"),
		font, Vector2(10, 5))
	# WS-D pins: race / serpentine / bridge / forest (tap = GPS).
	_pin(c, rect, Vector3(-760, 0, 860), Color(0.95, 0.55, 0.15),
		Localization.t("🏁 Desert Canyon Race", "🏁 Desert Canyon Race"),
		font, Vector2(10, -14))
	_pin(c, rect, Vector3(20, 24, 1780), Color(0.95, 0.75, 0.25),
		Localization.t("Serpentine Pass", "Serpentine Pass"),
		font, Vector2(-118, 16))
	_pin(c, rect, Vector3(350, 18, 1560), Color(0.30, 0.75, 1.0),
		Localization.t("Pinewood River Bridge", "Pinewood River Bridge"),
		font, Vector2(-70, -14))
	_pin(c, rect, Vector3(650, 0, 1560), Color(0.30, 0.90, 0.40),
		Localization.t("🌲 Pinewood Forest", "🌲 Pinewood Forest"),
		font, Vector2(10, 5))
	_pin(c, rect, Vector3(760, 0, 1750), Color(0.45, 0.95, 0.55),
		Localization.t("Forest Clearing + Pond", "Forest Clearing + Pond"),
		font, Vector2(10, 14))
	_pin(c, rect, Vector3(909, 0, -322), Color(1.0, 0.62, 0.20),
		Localization.t("📦 Courier Jobs", "📦 Courier Jobs"), font,
		Vector2(10, 14))
	c.draw_rect(rect, Color(0.85, 0.90, 1.0, 0.9), false, 2.5)
	# District + sea labels (Arabic).
	var labels := [
		["Financial District", "Financial District", Vector3(700, 0, -480)],
		["Downtown", "", Vector3(-50, 0, 0)],
		["Industrial & Port", "", Vector3(-580, 0, 520)],
		["Corniche & Marina", "Corniche & Marina", Vector3(-350, 0, -855)],
		["Suburbs", "Suburbs", Vector3(620, 0, 620)],
		["Highway", "Highway", Vector3(0, 0, -750)],
		["The Sea", "The Sea", Vector3(-100, 0, -950)],
		["The Sea", "The Sea", Vector3(950, 0, 300)],
		["Harbor Island", "", Vector3(-50, 0, -2180)],
		["Harbor Bridge", "", Vector3(150, 0, -1400)],
		["Desert Highway", "", Vector3(-560, 0, 1450)],
		["The Desert", "", Vector3(-1050, 0, 2400)],
		["🌫 Port Umbra", "", Vector3(1780, 0, -585)],
		["Pinewood Forest", "", Vector3(775, 0, 1380)],
		["Canyon Road", "", Vector3(-470, 0, 2010)],
	]
	for item in labels:
		var p := _w2m(item[2], rect)
		var txt := Localization.t(str(item[0]), str(item[1]))
		var lsize := 19 if _map_zoom_city else 15
		c.draw_string(font, p + Vector2(-109, 1), txt,
			HORIZONTAL_ALIGNMENT_CENTER, 220, lsize, Color(0, 0, 0, 0.75))
		c.draw_string(font, p + Vector2(-110, 0), txt, HORIZONTAL_ALIGNMENT_CENTER, 220, lsize,
			Color(0.94, 0.97, 1.0, 0.95))
	# Gang territories. P10 integration: live territory_states() so
	# captured turf draws green and reads YOUR TURF (fallback: static).
	var turf_rows: Array = [[Localization.t("⚠ Violet Gang Turf", "⚠ Violet Gang Turf"), Vector3(461, 0, -76), Color(0.72, 0.38, 1.0)],
			[Localization.t("⚠ Red Gang Turf", "⚠ Red Gang Turf"), Vector3(369, 0, -32), Color(0.90, 0.22, 0.22)],
			[Localization.t("⚠ Harbor Gang Turf", "⚠ Harbor Gang Turf"), Vector3(847, 0, -331), Color(0.20, 0.85, 0.78)]]
	var gangs_node: Node = _d.get("gangs") if _d != null else null
	if gangs_node != null and gangs_node.has_method("territory_states"):
		var states: Array = gangs_node.call("territory_states")
		if not states.is_empty():
			turf_rows.clear()
			for st in states:
				var owned := str(st.get("owner", "gang")) == "player"
				turf_rows.append([
					"★ YOUR TURF — " + str(st.get("name", "Turf")) if owned
						else "⚠ " + str(st.get("name", "Gang Turf")),
					st["centre"], st["color"],
					float(st.get("radius", 30.0))])
	for t in turf_rows:
		_register_marker(rect, t[1], str(t[0]))
		var p := _w2m(t[1], rect)
		var gr := (float(t[3]) if t.size() > 3 else 30.0) * scale
		c.draw_circle(p, gr, Color(t[2].r, t[2].g, t[2].b, 0.38))
		c.draw_arc(p, gr, 0, TAU, 40, t[2], 2.6)
		c.draw_arc(p, gr * 0.72, 0, TAU, 32, Color(t[2].r, t[2].g, t[2].b, 0.55), 1.4)
		c.draw_string(font, p + Vector2(-99, gr + 17), t[0],
			HORIZONTAL_ALIGNMENT_CENTER, 200, 15, Color(0, 0, 0, 0.8))
		c.draw_string(font, p + Vector2(-100, gr + 16), t[0],
			HORIZONTAL_ALIGNMENT_CENTER, 200, 15, t[2].lightened(0.35))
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
		Localization.t("GUN SHOP - buy weapons", "GUN SHOP - buy weapons"), font, Vector2(-86, -12))
	var svc = _d.get("svc")
	if svc != null and svc.has_method("get_station_positions"):
		for pos in svc.call("get_station_positions"):
			_pin(c, rect, pos, Color(0.20, 0.80, 1.0),
				Localization.t("Garage & Service", "Garage & Service"), font)
	# Phase 8 enterable buildings (gun shop/garage/police/hospital pins
	# above stay as the service markers; these are the actual doors).
	for m in InteriorManager.enterable_map_markers():
		_house_pin(c, rect, m["pos"], m["color"],
			Localization.pick(m, "label"), font)
	# Mission starts (state from MissionSystem).
	if _missions and _missions.has_method("mission_states"):
		var pp0: Vector3 = _d.call("player_pos")
		for m in _missions.call("mission_states"):
			_register_marker(rect, m["pos"], "Mission: " +
				Localization.pick(m, "giver"))
			var p := _w2m(m["pos"], rect)
			var col: Color = Color(1.0, 0.80, 0.22)
			if m["state"] == "locked":
				col = Color(0.45, 0.45, 0.48)
			elif m["state"] == "done":
				col = Color(0.35, 0.95, 0.45)
			c.draw_circle(p, 11.0, Color(0.05, 0.07, 0.11, 0.85))
			c.draw_arc(p, 11.0, 0, TAU, 24, Color.WHITE, 1.8)
			var star := PackedVector2Array()
			for si in 10:
				var ang := -PI * 0.5 + si * PI / 5.0
				var rr := 8.5 if si % 2 == 0 else 3.6
				star.append(p + Vector2(cos(ang), sin(ang)) * rr)
			c.draw_colored_polygon(star, col)
			var mpos: Vector3 = m["pos"]
			var mdist := int(Vector2(pp0.x - mpos.x, pp0.z - mpos.z).length())
			var mlabel := ""
			if m["state"] == "available":
				mlabel = Localization.t("★ MISSION: %s (%s) — %d m",
					"★ : %s (%s) — %d") % [Localization.pick(m, "name"),
					Localization.pick(m, "giver"), mdist]
			elif m["state"] == "locked":
				mlabel = Localization.t("🔒 %s — %d m", "🔒 %s — %d m") % [
					Localization.pick(m, "giver"), mdist]
			else:
				mlabel = Localization.t("✓ %s", "✓ %s") % Localization.pick(m, "name")
			c.draw_string(font, p + Vector2(14, 6), mlabel,
				HORIZONTAL_ALIGNMENT_LEFT, 320, 15,
				Color(1.0, 0.92, 0.55) if m["state"] == "available"
				else Color(0.85, 0.88, 0.92))
	# Phase 9 story objective pin (gold diamond + label).
	if _missions and _missions.has_method("story_map_markers"):
		for m in _missions.call("story_map_markers"):
			_register_marker(rect, m["pos"], Localization.pick(m, "label"))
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
	# P11-WS4 GPS route: A* polyline along real roads (dark casing +
	# cyan core + direction chevrons), pulsing target ring, by-road
	# distance pill. The minimap carries the same route while driving.
	var pp: Vector3 = _d.call("player_pos")
	if _gps_active:
		if _gps_route.size() < 2:
			_recalc_gps_route()
		var gb := _w2m(_gps_pos, rect)
		var route_px := PackedVector2Array()
		route_px.append(_w2m(pp, rect))
		for i in range(1, _gps_route.size()):
			route_px.append(_w2m2(_gps_route[i], rect))
		if route_px.size() >= 2:
			c.draw_polyline(route_px, Color(0.02, 0.10, 0.18, 0.92), 8.0, true)
			c.draw_polyline(route_px, Color(0.25, 0.85, 1.0), 4.2, true)
			# Chevrons every ~52 px pointing along the route.
			var carry := 26.0
			for i in range(route_px.size() - 1):
				var a := route_px[i]
				var b := route_px[i + 1]
				var seg := a.distance_to(b)
				if seg < 1.0:
					continue
				var dir := (b - a) / seg
				var side := Vector2(-dir.y, dir.x)
				var at := carry
				while at < seg:
					var p := a + dir * at
					c.draw_polyline(PackedVector2Array([
						p - dir * 6.0 + side * 5.0, p + dir * 4.0,
						p - dir * 6.0 - side * 5.0]),
						Color.WHITE, 2.4, true)
					at += 52.0
				carry = at - seg
		var pulse_g := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.008)
		c.draw_arc(gb, 16.0 + pulse_g * 6.0, 0, TAU, 32,
			Color(0.25, 0.85, 1.0, 0.95 - pulse_g * 0.4), 3.0)
		c.draw_circle(gb, 5.0, Color(0.25, 0.85, 1.0))
		var gdist := gps_remaining_m(Vector2(pp.x, pp.z))
		var gdist_txt := "%.2f km by road" % (gdist / 1000.0) \
			if gdist >= 1000.0 else "%d m by road" % int(gdist)
		var glabel := "GPS: %s — %s" % [_gps_label, gdist_txt]
		var pill_w := minf(460.0, vp.x - 16.0)
		var pill := Rect2(Vector2(clampf(rect.get_center().x - pill_w * 0.5,
			8.0, vp.x - pill_w - 8.0), 10), Vector2(pill_w, 34))
		c.draw_rect(pill, Color(0.03, 0.10, 0.18, 0.92))
		c.draw_rect(pill, Color(0.25, 0.85, 1.0, 0.9), false, 2.0)
		c.draw_string(font, pill.position + Vector2(0, 24), glabel,
			HORIZONTAL_ALIGNMENT_CENTER, int(pill_w), 18,
			Color(0.55, 0.92, 1.0))
	# Player arrow (rotates with heading).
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
		Localization.t("N", "N"), HORIZONTAL_ALIGNMENT_CENTER,
		60, 13, Color(1.0, 0.92, 0.55))
	# Title + legend panel (right in landscape, below in portrait).
	var lx := 24.0 if portrait else rect.position.x + rect.size.x + 28.0
	var ly0 := rect.position.y + rect.size.y + 34.0 if portrait \
		else rect.position.y + 30.0
	c.draw_string(font, Vector2(lx, ly0),
		Localization.t("City Map", "City Map"),
		HORIZONTAL_ALIGNMENT_LEFT, 340, 34, Color(1.0, 0.88, 0.40))
	c.draw_string(font, Vector2(lx, ly0 + 32),
		Localization.t("Objectives: %d/%d   •   Missions done: %d",
			": %d/%d • : %d") % [_found.size(),
		COLLECTIBLES.size(), int(_missions.get("completed")) if _missions else 0],
		HORIZONTAL_ALIGNMENT_LEFT, 340, 18, Color(0.90, 0.94, 1.0))
	var legend := [
		[Color(1.0, 0.25, 0.20), Localization.t("You & your heading", "You & your heading")],
		[Color(1.0, 0.80, 0.22), Localization.t("★ Mission giver — go here to start", "★ Mission giver — go here to start")],
		[Color(0.45, 0.45, 0.48), Localization.t("🔒 Mission locked (finish earlier jobs)", "🔒 Mission locked (finish earlier jobs)")],
		[Color(0.35, 0.95, 0.45), Localization.t("✓ Mission complete", "✓ Mission complete")],
		[Color(1.0, 0.78, 0.25), Localization.t("⌂ Enterable place — tap ENTER at the door", "⌂ Enterable place — tap ENTER at the door")],
		[Color(1.0, 0.35, 0.30), Localization.t("GUN SHOP - buy weapons here", "GUN SHOP - buy weapons here")],
		[Color(0.20, 0.80, 1.0), Localization.t("Garage & Service", "Garage & Service")],
		[Color(0.30, 0.55, 1.0), Localization.t("Police Station", "Police Station")],
		[Color(0.35, 0.95, 0.55), Localization.t("Hospital", "Hospital")],
		[Color(0.62, 0.22, 0.20), Localization.t("⚠ Red Gang Turf — small red flags, danger", "⚠ Red Gang Turf — danger")],
		[Color(0.47, 0.33, 0.63), Localization.t("⚠ Violet Gang Turf — small violet flags, danger", "⚠ Violet Gang Turf — danger")],
		[Color(0.18, 0.50, 0.47), Localization.t("⚠ Harbor Gang Turf — small teal flags, danger", "⚠ Harbor Gang Turf — danger")],
		[Color(0.34, 0.60, 0.38), Localization.t("★ YOUR TURF — captured, pays income", "★ YOUR TURF — captured, pays income")],
		[Color(1.0, 0.82, 0.25), Localization.t("Story objective ★", "Story objective ★")],
		[TIER_COLOR[0], Localization.t("Easy objective: 50 CR", "Easy objective: 50 CR")],
		[TIER_COLOR[1], Localization.t("Medium objective: 120 CR", "Medium objective: 120 CR")],
		[TIER_COLOR[2], Localization.t("Hard objective: 300 CR", "Hard objective: 300 CR")],
		[Color(0.5, 0.9, 0.5), Localization.t("Objective collected ✓", "Objective collected ✓")],
		[Color(0.92, 0.80, 0.45), Localization.t("Harbor Bridge → Island (north)", "Harbor Bridge → Island (north)")],
		[Color(0.95, 0.55, 0.15), Localization.t("Desert Highway → Gas • Motel (south-west)", "Desert Highway → Gas • Motel (south-west)")],
		[Color(0.45, 0.85, 1.0), Localization.t("⛵ Boat route → Port Umbra (east, swim too!)", "⛵ Boat route → Port Umbra (east, swim too!)")],
		[Color(0.30, 0.75, 1.0), Localization.t("🏁 Harbor Sprint race start", "🏁 Harbor Sprint race start")],
		[Color(0.95, 0.55, 0.15), Localization.t("🏁 Desert Canyon Race → Forest", "🏁 Desert Canyon Race → Forest")],
		[Color(0.95, 0.45, 0.90), Localization.t("📸 Photo spots + ✨ hidden secrets", "📸 Photo spots + ✨ hidden secrets")],
		[Color(0.25, 0.85, 1.0), Localization.t("GPS route — follows the roads", "GPS route — follows the roads")],
	]
	# Legend in columns sized to the space actually available, so
	# nothing runs off a phone screen (22 rows overflowed 720p).
	var legend_top := ly0 + 70.0
	var avail_h := vp.y - legend_top - 64.0
	var row_h := 21.0
	var rows_per_col := maxi(int(avail_h / row_h), 4)
	var col_w := 372.0 if not portrait else \
		((vp.x - 48.0) if rows_per_col >= legend.size() else (vp.x - 48.0) * 0.5)
	var ly := legend_top
	for idx in range(legend.size()):
		var item: Array = legend[idx]
		var col_i := idx / rows_per_col
		var row_i := idx % rows_per_col
		var ex := lx + col_i * col_w
		var ey := legend_top + row_i * row_h
		c.draw_circle(Vector2(ex + 9, ey - 6), 7.0, item[0])
		c.draw_arc(Vector2(ex + 9, ey - 6), 7.0, 0, TAU, 16, Color.WHITE, 1.2)
		c.draw_string(font, Vector2(ex + 26, ey), item[1],
			HORIZONTAL_ALIGNMENT_LEFT, int(col_w - 30.0), 15,
			Color(0.92, 0.95, 1.0))
		ly = maxf(ly, ey)
	c.draw_string(font, Vector2(lx, ly + 16),
		Localization.t("Milestone bonuses:", "Milestone bonuses:"),
		HORIZONTAL_ALIGNMENT_LEFT, 320, 16, Color(1.0, 0.85, 0.45))
	c.draw_string(font, Vector2(lx, ly + 40),
		Localization.t("10 objectives: 250 • 25: 750", "10 objectives: 250 • 25: 750"),
		HORIZONTAL_ALIGNMENT_LEFT, 320, 16, Color(1.0, 0.85, 0.45))
	c.draw_string(font, Vector2(lx, ly + 64),
		Localization.t("40: 1500 • All: 5000 CR", "40: 1500 • All: 5000 CR"),
		HORIZONTAL_ALIGNMENT_LEFT, 320, 16, Color(1.0, 0.85, 0.45))
	c.draw_string(font, Vector2(24, vp.y - 16),
		Localization.t("Tap a marker = GPS road route  •  tap empty ground = clear",
			"Tap a marker = GPS road route  •  tap empty ground = clear"),
		HORIZONTAL_ALIGNMENT_LEFT, 560, 16,
		Color(0.65, 0.88, 1.0))

func _register_marker(rect: Rect2, pos: Vector3, label: String) -> void:
	_map_markers.append({"pos": pos, "label": label,
		"screen": _w2m(pos, rect)})

func _pin(c: Control, rect: Rect2, pos: Vector3, col: Color, label: String, font: Font, label_off: Vector2 = Vector2(10, 5)) -> void:
	_register_marker(rect, pos, label)
	var p := _w2m(pos, rect)
	c.draw_circle(p, 7.0, col)
	c.draw_arc(p, 7.0, 0, TAU, 16, Color.WHITE, 1.8)
	c.draw_circle(p, 2.4, Color.WHITE)
	c.draw_string(font, p + label_off, label,
		HORIZONTAL_ALIGNMENT_LEFT, 200, 15, Color.WHITE)

## P8-B1 enterable-place map icon: house glyph + name.
func _house_pin(c: Control, rect: Rect2, pos: Vector3, col: Color, label: String, font: Font) -> void:
	_register_marker(rect, pos, label)
	var p := _w2m(pos, rect)
	c.draw_circle(p, 11.0, Color(0.05, 0.07, 0.11, 0.85))
	c.draw_arc(p, 11.0, 0, TAU, 24, Color(1.0, 0.82, 0.30), 1.8)
	c.draw_colored_polygon(PackedVector2Array([
		p + Vector2(-7, -1), p + Vector2(0, -8), p + Vector2(7, -1)]),
		Color(1.0, 0.82, 0.30))
	c.draw_rect(Rect2(p + Vector2(-5.5, -1), Vector2(11, 8)), col)
	c.draw_rect(Rect2(p + Vector2(-5.5, -1), Vector2(11, 8)), Color.WHITE, false, 1.2)
	c.draw_rect(Rect2(p + Vector2(-1.6, 2.5), Vector2(3.2, 4.5)), Color(0.08, 0.10, 0.14))
	c.draw_string(font, p + Vector2(14, 6), label,
		HORIZONTAL_ALIGNMENT_LEFT, 240, 15, Color.WHITE)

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
	for item in [[0.0, Localization.t("N", "N"), Color(1.0, 0.85, 0.30)],
			[PI * 0.5, Localization.t("E", "E"), Color.WHITE],
			[PI, Localization.t("S", "S"), Color.WHITE],
			[-PI * 0.5, Localization.t("W", "W"), Color.WHITE]]:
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
			label = Localization.t("Mission", "Mission")
	if target == Vector3.ZERO and _found.size() < COLLECTIBLES.size():
		target = nearest_remaining()
		label = Localization.t("Nearest objective", "Nearest objective")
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
			Localization.t("%s: %d m", "%s: %d m") % [label, dist],
			HORIZONTAL_ALIGNMENT_CENTER, 200, 15,
			Color(1.0, 0.88, 0.45))
	# Centre tick.
	c.draw_line(Vector2(x0 + w * 0.5, y + 2), Vector2(x0 + w * 0.5, y + 10),
		Color(1.0, 0.4, 0.35), 2.0)
