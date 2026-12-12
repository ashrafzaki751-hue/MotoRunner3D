class_name ProfessionalHUD
extends Control

## Program 5 Item 5 — professional GTA/Gangstar-style HUD overlay.
## Layout (matched to Ashraf's reference screenshots, original art):
##  - circular minimap top-left (CoastalMinimapHUD, separate control)
##    with health/armor arcs + collectibles/district pill under it
##  - mission banner top-centre: dark translucent panel, orange icon,
##    Arabic title + objective, direction arrow + distance, chevrons
##  - weapon disc top-right: ammo count, white weapon silhouette,
##    reserve; clock above, money + wanted stars below (Vice City stack)
##  - speedometer arc bottom-right while driving (fuel + vehicle bars)
##  - low-health red vignette pulse
## Zero new textures: everything is CanvasItem drawing + Labels
## (Labels guarantee Arabic shaping). Fed by CoastalTestRoot at ~10 Hz
## through set_state(); no per-frame allocations beyond redraw.

const COL_PANEL := Color(0.04, 0.06, 0.09, 0.78)
const COL_PANEL_EDGE := Color(1.0, 1.0, 1.0, 0.16)
const COL_ORANGE := Color(1.0, 0.55, 0.12)
const COL_GOLD := Color(1.0, 0.80, 0.22)
const COL_MONEY := Color(0.45, 0.95, 0.55)
const COL_CYAN := Color(0.35, 0.85, 1.0)

var _s: Dictionary = {}
var _font: Font
var _num_font: Font
var _banner_sb: StyleBoxFlat
var _pill_sb: StyleBoxFlat
var _disc_sb: StyleBoxFlat

var _title_lbl: Label
var _desc_lbl: Label
var _clock_lbl: Label
var _money_lbl: Label
var _weapon_name_lbl: Label
var _pill_lbl: Label
var _dist_lbl: Label
var _timer_lbl: Label
var _weapon_icons: Dictionary = {} # weapon_id -> Texture2D (optional art)

func _ready() -> void:
	add_to_group("localization_changed") # Program 7: live EN/AR relabel
	# Optional weapon-disc icons (weapons item art); drawn silhouette
	# stays the fallback when a file is absent.
	var icon_names := ["fist", "pistol", "smg", "shotgun", "bat", "rifle"]
	for wid in icon_names.size():
		var tex := _load_weapon_icon(
			"res://Assets/UI/Weapons/%s.png" % icon_names[wid])
		if tex:
			_weapon_icons[wid] = tex
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_font = ThemeDB.fallback_font
	_num_font = _font
	if ResourceLoader.exists("res://Assets/UI/BebasNeue-Regular.ttf"):
		var f: Font = load("res://Assets/UI/BebasNeue-Regular.ttf")
		if f:
			_num_font = f
	_banner_sb = _sb(COL_PANEL, 12)
	_pill_sb = _sb(Color(0.04, 0.06, 0.09, 0.62), 999)
	_disc_sb = _sb(Color(0.10, 0.16, 0.24, 0.55), 999)
	_title_lbl = _mk_label(21, Color.WHITE)
	_desc_lbl = _mk_label(15, Color(0.88, 0.92, 0.98))
	_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_clock_lbl = _mk_label(20, Color(0.92, 0.96, 1.0), true)
	_money_lbl = _mk_label(26, COL_MONEY, true)
	_weapon_name_lbl = _mk_label(15, Color(0.92, 0.96, 1.0))
	_pill_lbl = _mk_label(15, Color(0.95, 0.97, 1.0))
	_dist_lbl = _mk_label(15, COL_ORANGE, true)
	_timer_lbl = _mk_label(17, Color(1.0, 0.45, 0.40), true)
	resized.connect(queue_redraw)

## Load a weapon icon without error spam when the PNG exists but
## has not been imported yet (fresh checkout): imported texture if
## the .ctex is present, else decode the file directly (dev only;
## exported builds always have the import).
func _load_weapon_icon(path: String) -> Texture2D:
	if not ResourceLoader.exists(path):
		return null
	var imported := false
	var cfg := ConfigFile.new()
	if cfg.load(path + ".import") == OK:
		var dests: Array = cfg.get_value("remap", "dest_files", [])
		imported = not dests.is_empty() \
			and FileAccess.file_exists(str(dests[0]))
	if imported:
		return load(path) as Texture2D
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	if img != null:
		return ImageTexture.create_from_image(img)
	return null

func _sb(col: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.border_color = COL_PANEL_EDGE
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	return sb

func _mk_label(sz: int, col: Color, numeric: bool = false) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	if numeric and _num_font:
		l.add_theme_font_override("font", _num_font)
	add_child(l)
	return l

## Program 7: language toggled — relabel from the last state.
func refresh() -> void:
	if not _s.is_empty() and visible:
		_layout_labels()
	queue_redraw()

func set_state(s: Dictionary) -> void:
	_s = s
	visible = bool(s.get("show_hud", true))
	if not visible:
		return
	_layout_labels()
	queue_redraw()

func _process(_delta: float) -> void:
	# Pulse animations only (stars flash while escaping, low-HP
	# vignette, mission arrow ring): cheap 2D redraw, no allocations.
	if visible and (bool(_s.get("escaping", false))
			or float(_s.get("hp_frac", 1.0)) < 0.30
			or bool(_s.get("banner_show", false))):
		queue_redraw()

# ------------------------------------------------------------ layout
func _banner_rect() -> Rect2:
	var w := minf(600.0, size.x - 560.0)
	w = maxf(w, 380.0)
	return Rect2((size.x - w) * 0.5, 14.0, w, 84.0)

func _weapon_centre() -> Vector2:
	return Vector2(size.x - 82.0, 112.0)

func _layout_labels() -> void:
	var show := bool(_s.get("banner_show", false))
	var br := _banner_rect()
	_title_lbl.visible = show
	_desc_lbl.visible = show
	_dist_lbl.visible = show
	_timer_lbl.visible = show and float(_s.get("banner_timer", -1.0)) >= 0.0
	if show:
		_title_lbl.text = Localization.pick(_s, "banner_title")
		_title_lbl.text_direction = Localization.text_direction()
		_title_lbl.position = br.position + Vector2(58, 6)
		_title_lbl.size = Vector2(br.size.x - 150, 28)
		_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_desc_lbl.text = Localization.pick(_s, "banner_desc")
		_desc_lbl.text_direction = Localization.text_direction()
		_desc_lbl.position = br.position + Vector2(58, 34)
		_desc_lbl.size = Vector2(br.size.x - 150, 46)
		_desc_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_dist_lbl.text = Localization.t("%d m", "%d م") % int(_s.get("banner_dist", 0))
		_dist_lbl.position = br.position + Vector2(br.size.x - 86, 54)
		_dist_lbl.size = Vector2(76, 22)
		_dist_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var t := int(maxf(float(_s.get("banner_timer", 0.0)), 0.0))
		_timer_lbl.text = "%d:%02d" % [t / 60, t % 60]
		_timer_lbl.position = br.position + Vector2(6, 54)
		_timer_lbl.size = Vector2(48, 22)
		_timer_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_clock_lbl.text = str(_s.get("clock", ""))
	_clock_lbl.position = Vector2(size.x - 150, 8)
	_clock_lbl.size = Vector2(132, 26)
	_clock_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_money_lbl.text = "$ " + _fmt_money(int(_s.get("cash", 0)))
	_money_lbl.position = Vector2(size.x - 220, 178)
	_money_lbl.size = Vector2(202, 32)
	_money_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var wname := Localization.pick(_s, "weapon_name")
	if wname == "" or (not Localization.is_arabic()
			and not _s.has("weapon_name_en")):
		wname = Localization.weapon_name(int(_s.get("weapon_id", 0)))
	_weapon_name_lbl.text = wname
	var wc := _weapon_centre()
	_weapon_name_lbl.position = wc + Vector2(-70, 24)
	_weapon_name_lbl.size = Vector2(140, 22)
	_weapon_name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var district := Localization.pick(_s, "district")
	if district == "" or (not Localization.is_arabic()
			and not _s.has("district_en")):
		district = _district_en_fallback(str(_s.get("district_ar", "")))
	_pill_lbl.text = Localization.t("Objectives %d/%d  •  %s",
			"الأهداف %d/%d  •  %s") % [
		int(_s.get("collect_found", 0)), int(_s.get("collect_total", 50)),
		district]
	_pill_lbl.position = Vector2(44, 220)
	_pill_lbl.size = Vector2(260, 24)
	_pill_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

## Until the root feeds district_en, map the known Arabic district
## names so the English pill never shows Arabic.
func _district_en_fallback(ar: String) -> String:
	if Localization.is_arabic():
		return ar
	match ar:
		"الحي المالي": return "Financial District"
		"وسط البلد", "وسط المدينة": return "Downtown"
		"المنطقة الصناعية", "الصناعية والميناء": return "Industrial District"
		"الطريق السريع": return "Highway"
		"الساحلية": return "Coastal"
		"الكورنيش والمارينا": return "Corniche & Marina"
		"الضواحي": return "Suburbs"
		_: return ar

func _fmt_money(v: int) -> String:
	var neg := v < 0
	var digits := str(absi(v))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.right(3) + out
		digits = digits.left(digits.length() - 3)
	return ("-" if neg else "") + digits + out

# -------------------------------------------------------------- draw
func _draw() -> void:
	if _s.is_empty() or size.x < 10.0:
		return
	_draw_low_hp()
	_draw_pill()
	if bool(_s.get("banner_show", false)):
		_draw_banner()
	_draw_weapon_disc()
	_draw_stars()
	if bool(_s.get("in_vehicle", false)):
		_draw_speedo()

func _draw_low_hp() -> void:
	var hp := float(_s.get("hp_frac", 1.0))
	if hp >= 0.30:
		return
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.006)
	var a := (0.30 - hp) / 0.30 * (0.16 + 0.14 * pulse)
	var col := Color(0.85, 0.08, 0.06, a)
	var d := 90.0
	draw_rect(Rect2(0, 0, size.x, d), col)
	draw_rect(Rect2(0, size.y - d, size.x, d), col)
	draw_rect(Rect2(0, 0, d, size.y), col)
	draw_rect(Rect2(size.x - d, 0, d, size.y), col)

func _draw_pill() -> void:
	# Collectibles + district pill under the minimap (Gangstar-style
	# consumable pills), cyan diamond = collectible.
	var r := Rect2(14, 218, 296, 28)
	draw_style_box(_pill_sb, r)
	var c := Vector2(32, 232)
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(0, -8), c + Vector2(6, 0), c + Vector2(0, 8),
		c + Vector2(-6, 0)]), COL_CYAN)

func _draw_banner() -> void:
	var br := _banner_rect()
	# Side chevrons (Gangstar mission switcher look, decorative).
	for side in [-1.0, 1.0]:
		var cr := Rect2(br.position.x + (br.size.x + 8.0 if side > 0.0 else -52.0),
			br.position.y + 8.0, 44, 60)
		draw_style_box(_banner_sb, cr)
		var cc := cr.get_center()
		var pts := PackedVector2Array([
			cc + Vector2(-7.0 * side, -13), cc + Vector2(9.0 * side, 0),
			cc + Vector2(-7.0 * side, 13), cc + Vector2(-2.0 * side, 0)])
		draw_colored_polygon(pts, Color(1, 1, 1, 0.9))
	draw_style_box(_banner_sb, br)
	# Orange mission icon (briefcase) top-left inside the panel.
	var ic := br.position + Vector2(14, 12)
	draw_rect(Rect2(ic, Vector2(32, 26)), COL_ORANGE)
	draw_rect(Rect2(ic + Vector2(9, -6), Vector2(14, 7)), COL_ORANGE, false, 3.0)
	draw_rect(Rect2(ic + Vector2(0, 11), Vector2(32, 4)), Color(0.55, 0.28, 0.05))
	draw_circle(ic + Vector2(16, 13), 3.5, Color.WHITE)
	# Direction arrow badge right: triangle rotated by relative bearing.
	var badge := br.position + Vector2(br.size.x - 48, 30)
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.005)
	draw_circle(badge, 21.0, Color(0.10, 0.16, 0.24, 0.85))
	draw_arc(badge, 21.0, 0, TAU, 32,
		Color(COL_ORANGE.r, COL_ORANGE.g, COL_ORANGE.b, 0.55 + 0.45 * pulse), 2.5, true)
	var bearing := float(_s.get("banner_bearing", 0.0))
	var dir := Vector2(sin(bearing), -cos(bearing))
	var side_v := Vector2(-dir.y, dir.x)
	draw_colored_polygon(PackedVector2Array([
		badge + dir * 14.0,
		badge - dir * 9.0 + side_v * 8.0,
		badge - dir * 4.0,
		badge - dir * 9.0 - side_v * 8.0]), COL_ORANGE)

func _draw_weapon_disc() -> void:
	var c := _weapon_centre()
	var r := 62.0
	draw_circle(c, r, Color(0.10, 0.16, 0.24, 0.55))
	draw_arc(c, r, 0, TAU, 48, Color(1, 1, 1, 0.28), 2.0, true)
	var wid := int(_s.get("weapon_id", 0))
	var mag := int(_s.get("mag", 0))
	var reserve := int(_s.get("reserve", 0))
	# Ammo count on top inside the disc (Gangstar "32"), reserve below.
	if wid in [1, 2, 3]:
		_num_text(str(mag), c + Vector2(0, -26), 34,
			Color(1.0, 0.40, 0.35) if mag == 0 else Color.WHITE)
		_num_text("/ " + str(reserve), c + Vector2(0, 60), 19,
			Color(0.85, 0.90, 0.96, 0.9))
	else:
		_num_text("∞", c + Vector2(0, 58), 22, Color(0.85, 0.90, 0.96, 0.9))
	if _weapon_icons.has(wid):
		var tex: Texture2D = _weapon_icons[wid]
		var box := Vector2(88, 50)
		var sc := minf(box.x / maxf(tex.get_width(), 1.0),
			box.y / maxf(tex.get_height(), 1.0))
		var sz := Vector2(tex.get_width(), tex.get_height()) * sc
		draw_texture_rect(tex, Rect2(c + Vector2(0, 4) - sz * 0.5, sz),
			false, Color(1, 1, 1, 0.96))
	else:
		_draw_weapon_silhouette(wid, c + Vector2(0, 4))
	if bool(_s.get("reloading", false)):
		var sweep := fmod(Time.get_ticks_msec() * 0.004, TAU)
		draw_arc(c, r - 5.0, sweep, sweep + 1.9, 24, COL_ORANGE, 4.0, true)

func _num_text(txt: String, centre: Vector2, sz: int, col: Color) -> void:
	var w := _num_font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	draw_string(_num_font, centre + Vector2(-w * 0.5, sz * 0.36), txt,
		HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)

func _draw_weapon_silhouette(wid: int, c: Vector2) -> void:
	var col := Color(1, 1, 1, 0.94)
	match wid:
		0: # fist: knuckle row + curled fingers + wrist
			for i in 4:
				draw_circle(c + Vector2(-21 + i * 11, -12), 7.5, col)
			draw_rect(Rect2(c + Vector2(-26, -12), Vector2(44, 24)), col)
			draw_circle(c + Vector2(20, 2), 9.0, col)
			draw_rect(Rect2(c + Vector2(-16, 10), Vector2(26, 14)), col)
		1: # pistol
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(-26, -12), c + Vector2(30, -12),
				c + Vector2(30, -2), c + Vector2(-2, -2),
				c + Vector2(-6, 20), c + Vector2(-20, 20),
				c + Vector2(-16, -2), c + Vector2(-26, -2)]), col)
		2: # SMG
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(-38, -10), c + Vector2(18, -10),
				c + Vector2(18, -16), c + Vector2(26, -16),
				c + Vector2(26, -4), c + Vector2(40, -4),
				c + Vector2(40, 2), c + Vector2(8, 2),
				c + Vector2(4, 22), c + Vector2(-8, 22),
				c + Vector2(-10, 2), c + Vector2(-24, 2),
				c + Vector2(-28, 16), c + Vector2(-38, 16)]), col)
		3: # shotgun
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(-42, 4), c + Vector2(-30, -8),
				c + Vector2(42, -8), c + Vector2(42, 0),
				c + Vector2(6, 0), c + Vector2(2, 12),
				c + Vector2(-10, 12), c + Vector2(-12, 2),
				c + Vector2(-34, 14)]), col)
			draw_rect(Rect2(c + Vector2(14, 2), Vector2(20, 6)),
				Color(0.10, 0.16, 0.24, 0.55))
		4: # bat
			var dir := Vector2(0.72, -0.69)
			var side_v := Vector2(-dir.y, dir.x)
			draw_colored_polygon(PackedVector2Array([
				c - dir * 34.0 + side_v * 4.0, c + dir * 30.0 + side_v * 10.0,
				c + dir * 38.0, c + dir * 30.0 - side_v * 10.0,
				c - dir * 34.0 - side_v * 4.0]), col)

func _draw_stars() -> void:
	var wanted := int(_s.get("wanted", 0))
	if wanted <= 0:
		return
	var escaping := bool(_s.get("escaping", false))
	var flash := escaping and (Time.get_ticks_msec() / 350) % 2 == 0
	for i in 5:
		var c := Vector2(size.x - 30.0 - i * 34.0, 232.0)
		var filled := i < wanted
		var col := Color(1, 1, 1, 0.45) if flash else COL_GOLD
		if not filled:
			col = Color(1, 1, 1, 0.20)
		draw_colored_polygon(_star_points(c, 14.0, 6.0), col)

func _star_points(c: Vector2, r_out: float, r_in: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 10:
		var ang := -PI * 0.5 + i * PI / 5.0
		var r := r_out if i % 2 == 0 else r_in
		pts.append(c + Vector2(cos(ang), sin(ang)) * r)
	return pts

func _draw_speedo() -> void:
	var c := Vector2(size.x - 332.0, size.y - 108.0)
	var r := 60.0
	draw_circle(c, r, Color(0.05, 0.07, 0.10, 0.62))
	draw_arc(c, r, 0, TAU, 48, Color(1, 1, 1, 0.22), 2.0, true)
	var spd := float(_s.get("speed_kmh", 0.0))
	var frac := clampf(spd / 200.0, 0.0, 1.0)
	var a0 := PI * 0.75
	var a1 := PI * 2.25
	# Track + value arc (segmented polyline for round joints).
	_arc_line(c, r - 10.0, a0, a1, 1.0, Color(1, 1, 1, 0.18), 7.0)
	_arc_line(c, r - 10.0, a0, a1, frac,
		Color(1.0, 0.35, 0.30) if frac > 0.75 else COL_CYAN, 7.0)
	for i in 9:
		var ang := lerpf(a0, a1, i / 8.0)
		var d := Vector2(cos(ang), sin(ang))
		draw_line(c + d * (r - 20.0), c + d * (r - 15.0),
			Color(1, 1, 1, 0.55), 2.0, true)
	_num_text(str(int(round(spd))), c + Vector2(0, 2), 40, Color.WHITE)
	_num_text("km/h", c + Vector2(0, 30), 16, Color(0.80, 0.87, 0.94))
	# Fuel + vehicle condition mini-bars under the dial.
	_mini_bar(c + Vector2(-46, 66), 92.0, float(_s.get("fuel_pct", 100.0)) / 100.0,
		Color(1.0, 0.72, 0.25), Localization.t("Fuel", "وقود"))
	_mini_bar(c + Vector2(-46, 86), 92.0,
		float(_s.get("vehicle_hp_pct", 100.0)) / 100.0,
		Color(0.45, 0.90, 0.50), Localization.t("Body", "حالة"))

func _mini_bar(pos: Vector2, w: float, frac: float, col: Color, label: String) -> void:
	draw_rect(Rect2(pos, Vector2(w, 7)), Color(0, 0, 0, 0.55))
	draw_rect(Rect2(pos, Vector2(w * clampf(frac, 0.0, 1.0), 7)), col)
	draw_string(_font, pos + Vector2(-52, 8), label,
		HORIZONTAL_ALIGNMENT_RIGHT, 46, 13, Color(0.88, 0.92, 0.97))

func _arc_line(c: Vector2, r: float, a0: float, a1: float, frac: float,
		col: Color, width: float) -> void:
	if frac <= 0.001:
		return
	var steps := maxi(2, int(48.0 * frac))
	var prev := c + Vector2(cos(a0), sin(a0)) * r
	draw_circle(prev, width * 0.5, col)
	for i in range(1, steps + 1):
		var ang := lerpf(a0, a1, frac * float(i) / float(steps))
		var p := c + Vector2(cos(ang), sin(ang)) * r
		draw_line(prev, p, col, width, true)
		prev = p
	draw_circle(prev, width * 0.5, col)
