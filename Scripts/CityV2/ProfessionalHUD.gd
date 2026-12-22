class_name ProfessionalHUD
extends Control

## Program 5 Item 5 — professional GTA/Gangstar-style HUD overlay.
## Layout (matched to Ashraf's reference screenshots, original art):
##  - circular minimap top-left (CoastalMinimapHUD, separate control)
##    with health/armor arcs + tiny district pill under it
##  - mission banner top-centre: compact panel shown ~5 s on mission/
##    objective change, then collapses to one small objective line
##    (title + distance/timer). WS2 declutter (Ashraf: screen crowded
##    with words): only minimap/health, weapon+ammo, money, wanted
##    stars and a small clock are permanent.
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
# WS2: banner full->compact timing + foreign-HUD declutter cache.
var _banner_key: String = ""
var _banner_full_t: float = 0.0
var _declutter_t: float = 0.0
var _label_sweep_t: float = 0.0
var _dc: Dictionary = {} # name -> cached foreign Control
var _tut_raw: String = ""
var _tut_show_t: float = 0.0
var _touch_ui: bool = false
var _intro_guide: Node = null # P10-WS3: banner yields to intro pill
var _prompt_search_t: float = 0.0
# WS-A HUD arbiter: one top-centre banner queue with priority
# (mission > WANTED/feedback > turf > toast > call), safe-area
# clamping and contextual bottom/left CTAs. See _arbiter_tick().
var _arbiter_t: float = 0.0
var _fb_sb: StyleBoxFlat
var _fb_wanted_sb: StyleBoxFlat
var _toast_sb: StyleBoxFlat
var _miss_t: Dictionary = {} # name -> next retry msec (arbiter)
# SHOOTFIX WS-A combat focus: while aiming / just fired / just
# hurt, the HUD keeps only health (minimap arcs), weapon+ammo,
# wanted stars + WANTED pill and the crosshair. Mission banner,
# turf pill, toasts, intro, call/event cards, GPS/JOBS/REPLAY
# chips and the news ticker all yield until ~2.5 s after the
# fight goes quiet, so nothing stacks over the centre mid-fight
# (walk_shoot.mp4 errors 1+2).
var _combat_t: float = 0.0 # linger timer, refreshed by combat
var _combat_on: bool = false
var _prev_hp_frac: float = -1.0
var _director_ref: Node = null

func _ready() -> void:
	process_priority = 60 # P10-WS3: after director (50) prompt writes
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
	_touch_ui = DisplayServer.is_touchscreen_available() \
		or OS.has_feature("android") or OS.has_feature("ios") \
		or OS.get_environment("MOTO_FORCE_TOUCH") == "1"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_font = ThemeDB.fallback_font
	_num_font = _font
	if ResourceLoader.exists("res://Assets/UI/BebasNeue-Regular.ttf"):
		var f: Font = load("res://Assets/UI/BebasNeue-Regular.ttf")
		if f:
			_num_font = f
	_banner_sb = _sb(Color(0.04, 0.06, 0.09, 0.66), 14) # WS-C slim pill
	_pill_sb = _sb(Color(0.04, 0.06, 0.09, 0.62), 999)
	_disc_sb = _sb(Color(0.10, 0.16, 0.24, 0.55), 999)
	_fb_sb = _sb(Color(0.04, 0.06, 0.09, 0.85), 999)
	_fb_wanted_sb = _sb(Color(0.28, 0.04, 0.04, 0.92), 999)
	_fb_wanted_sb.border_color = Color(1.0, 0.35, 0.30, 0.95)
	_fb_wanted_sb.set_border_width_all(2)
	_toast_sb = _sb(Color(0.04, 0.06, 0.09, 0.72), 999)
	_title_lbl = _mk_label(18, Color.WHITE)
	_desc_lbl = _mk_label(12, Color(0.88, 0.92, 0.98))
	_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc_lbl.max_lines_visible = 2
	_desc_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_clock_lbl = _mk_label(16, Color(0.92, 0.96, 1.0), true)
	_money_lbl = _mk_label(22, COL_MONEY, true)
	_weapon_name_lbl = _mk_label(13, Color(0.92, 0.96, 1.0))
	_pill_lbl = _mk_label(12, Color(0.95, 0.97, 1.0, 0.85))
	_dist_lbl = _mk_label(13, COL_ORANGE, true)
	_timer_lbl = _mk_label(15, Color(1.0, 0.45, 0.40), true)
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
	# WS2: full banner only when mission/objective text changes.
	var key := ""
	if bool(s.get("banner_show", false)):
		key = Localization.pick(s, "banner_title") + "|" \
			+ Localization.pick(s, "banner_desc")
	if key != _banner_key:
		_banner_key = key
		# WS-A: full banner is a brief glance (3.5 s), then the
		# one-line objective; it never sits big over play.
		_banner_full_t = 3.5 if key != "" else 0.0
	_layout_labels()
	queue_redraw()

func _process(delta: float) -> void:
	if _banner_full_t > 0.0:
		_banner_full_t = maxf(_banner_full_t - delta, 0.0)
		if visible:
			_layout_labels()
			queue_redraw()
	# WS2 declutter of HUD pieces owned by other systems (tutorial
	# box, Map/Radio/Taxi/Quality buttons, controls strip, prompts,
	# floating enter/pickup labels). Throttled + cached; see below.
	_declutter_t -= delta
	if _declutter_t <= 0.0:
		_declutter_t = 0.4
		_declutter_tick()
	_update_combat_focus(delta)
	# WS-A arbiter runs faster than declutter so a banner that
	# appears (WANTED, turf) is slotted within a frame or two,
	# never painted over the mission line / centre first.
	_turf_condense() # WS-C: owner rewrites turf text at 4 Hz
	_arbiter_t -= delta
	if _arbiter_t <= 0.0:
		_arbiter_t = 0.1
		_arbiter_tick()
	_label_sweep_t -= delta
	if _label_sweep_t <= 0.0:
		_label_sweep_t = 2.5
		_label3d_sweep()
	# P10-WS3: touch shop prompt wording (owner rewrites it at its
	# own cadence; the keyboard [6]-[0] list means nothing on phone).
	if _touch_ui:
		var prompt := _dc.get("director_prompt") as Label
		if prompt != null and is_instance_valid(prompt):
			if prompt.text.begins_with("Gun shop"):
				prompt.text = "GUN SHOP - tap a weapon below to buy"
			elif prompt.text == "Talk":
				prompt.text = "INTERACT - Talk"
		else:
			_prompt_search_t -= delta
			if _prompt_search_t <= 0.0:
				_prompt_search_t = 1.0
				for l in get_tree().root.find_children("*", "Label", true, false):
					var lt := (l as Label).text
					if lt.begins_with("Gun shop") or lt == "Talk":
						_dc["director_prompt"] = l
						break
	# Pulse animations only (stars flash while escaping, low-HP
	# vignette): cheap 2D redraw, no allocations.
	if visible and (bool(_s.get("escaping", false))
			or float(_s.get("hp_frac", 1.0)) < 0.30):
		queue_redraw()

# ------------------------------------------------------------ layout
## WS-A safe banner zone: between the left column (minimap / Map /
## Pause / GPS / JOBS, ends x=226) and the right stack (weapon
## disc / stars, starts ~size.x-170). Every top banner lives in
## this zone at 1280x720 and 1560x720 alike, so nothing can clip
## off-screen or cover the minimap/weapon disc. Narrow windows
## fall back to a 10 px margin.
## (combat-focus helpers below sit between layout sections)
## SHOOTFIX WS-A: combat = aiming a gun, the post-shot aim hold,
## reloading, or hp just dropped; linger 2.5 s so the banner
## stack does not pop back between shots. Wanted alone is NOT
## combat (a chase still shows the objective).
func _update_combat_focus(delta: float) -> void:
	if _director_ref == null or not is_instance_valid(_director_ref):
		_director_ref = get_tree().get_first_node_in_group(
			"gameplay_director")
	var fighting := bool(_s.get("reloading", false))
	if _director_ref != null:
		if _director_ref.has_method("is_aiming_weapon") \
				and bool(_director_ref.call("is_aiming_weapon")):
			fighting = true
		elif float(_director_ref.get("_aim_hold_t")) > 0.0 \
				and int(_s.get("weapon_id", 0)) not in [0, 4]:
			fighting = true
	var hp := float(_s.get("hp_frac", 1.0))
	if _prev_hp_frac >= 0.0 and hp < _prev_hp_frac - 0.005:
		fighting = true
	_prev_hp_frac = hp
	if fighting:
		_combat_t = 2.5
	else:
		_combat_t = maxf(_combat_t - delta, 0.0)
	var on := _combat_t > 0.0
	if on != _combat_on:
		_combat_on = on
		_push_combat_focus()
		if visible:
			_layout_labels()
			queue_redraw()
			_arbiter_tick() # apply/restore suppression same frame

## PROFESSIONAL WS-A: combat focus also shrinks/fades the touch
## discs (owner: MobileTouchControls, AIM/FIRE/WEAPON stay full)
## and the minimap (owner: CoastalMinimapHUD). Pushed on change
## and re-pushed from the arbiter tick so late-created nodes and
## menu-hide/restore cycles cannot strand the wrong state.
func _push_combat_focus() -> void:
	var mm := _find_arb("Minimap")
	if mm != null and mm.has_method("set_combat_focus"):
		mm.call("set_combat_focus", _combat_on)
	for tc in get_tree().get_nodes_in_group("touch_controls"):
		if tc.has_method("set_combat_focus"):
			tc.call("set_combat_focus", _combat_on)

func _combat() -> bool:
	return _combat_on

func _zone() -> Rect2:
	var left := 232.0 if size.x >= 1050.0 else 10.0
	var right := size.x - (180.0 if size.x >= 1050.0 else 10.0)
	return Rect2(left, 0.0, maxf(right - left, 200.0), size.y)

func _zone_rect(want_w: float, y: float, h: float) -> Rect2:
	var z := _zone()
	var w := minf(want_w, z.size.x)
	return Rect2(z.position.x + (z.size.x - w) * 0.5, y, w, h)

func _banner_rect() -> Rect2:
	# WS-C: full banner 46 px for 3.5 s, then a 28 px objective
	# pill (was 540x52 / 500x30), centred in the safe zone.
	var w := 440.0 if _banner_full_t > 0.0 else 420.0
	var h := 42.0
	if _banner_full_t <= 0.0:
		h = 26.0
	elif _banner_full_t < 0.6:
		h = lerpf(26.0, 42.0, _banner_full_t / 0.6)
	return _zone_rect(w, 8.0, h)

## One mission text at a time: banner yields to the intro pill,
## to the START JOB button at the giver, and to modal mission
## cards (briefing / travel / return own the screen).
func _mission_visible() -> bool:
	return bool(_s.get("banner_show", false)) and not _intro_active() \
		and not _start_job_visible() and not _modal_open() \
		and not _combat()

func _modal_open() -> bool:
	for n in ["MissionTravelCard", "MissionReturnCard"]:
		var c := _find_cached(n) as Control
		if c != null and c.is_visible_in_tree():
			return true
	var director := get_tree().get_first_node_in_group("gameplay_director")
	if director != null:
		var missions: Node = director.get("missions")
		if missions != null and is_instance_valid(missions) \
				and str(missions.get("_briefing_id")) != "":
			return true
	# Pause / busted / main menu own the screen too.
	var flow := get_tree().get_first_node_in_group("game_flow_ui")
	if flow != null:
		if bool(flow.get("is_paused")) \
				or not bool(flow.get("game_started")):
			return true
		var over := flow.get("_game_over_menu") as Control
		if over != null and is_instance_valid(over) and over.visible:
			return true
	return false

func _weapon_centre() -> Vector2:
	return Vector2(size.x - 70.0, 100.0)

## P10-WS3: while the one-line intro guide is active it owns the
## objective line; the mission banner would only repeat it.
func _intro_active() -> bool:
	if _intro_guide == null or not is_instance_valid(_intro_guide):
		_intro_guide = get_tree().get_first_node_in_group("intro_guide")
	return _intro_guide != null and int(_intro_guide.get("step")) < 99

func _start_job_visible() -> bool:
	var b := _find_cached("MissionStartJobButton") as Button
	return b != null and b.is_visible_in_tree()

func _layout_labels() -> void:
	# FIX WS-C + WS-A: one mission text at a time (see
	# _mission_visible: intro pill / START JOB / modal cards).
	var show := _mission_visible()
	var br := _banner_rect()
	var full := _banner_full_t > 0.6
	_title_lbl.visible = show
	_desc_lbl.visible = show and full
	_dist_lbl.visible = show
	_timer_lbl.visible = show and float(_s.get("banner_timer", -1.0)) >= 0.0
	if show:
		# WS-C: drop the "Next Mission: " prefix in the slim pill
		# so the mission name itself never truncates.
		_title_lbl.text = Localization.pick(_s, "banner_title") \
			.trim_prefix("Next Mission: ")
		_title_lbl.text_direction = Localization.text_direction()
		_title_lbl.add_theme_font_size_override("font_size",
			16 if full else 15)
		_title_lbl.position = br.position + Vector2(44, 2 if full else 4)
		_title_lbl.size = Vector2(br.size.x - (130 if full else 175),
			22 if full else 20)
		_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_desc_lbl.text = Localization.pick(_s, "banner_desc")
		_desc_lbl.text_direction = Localization.text_direction()
		_desc_lbl.add_theme_font_size_override("font_size", 11)
		_desc_lbl.position = br.position + Vector2(44, 24)
		_desc_lbl.size = Vector2(br.size.x - 130, 22)
		_desc_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_dist_lbl.text = Localization.t("%d m", "%d m") % int(_s.get("banner_dist", 0))
		_dist_lbl.position = br.position + Vector2(
			br.size.x - (76 if full else 122), 32 if full else 5)
		_dist_lbl.size = Vector2(68, 18 if full else 20)
		_dist_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var t := int(maxf(float(_s.get("banner_timer", 0.0)), 0.0))
		_timer_lbl.text = "%d:%02d" % [t / 60, t % 60]
		_timer_lbl.position = br.position + Vector2(4, 30 if full else 5)
		_timer_lbl.size = Vector2(44, 20)
		_timer_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_clock_lbl.text = str(_s.get("clock", ""))
	_clock_lbl.position = Vector2(size.x - 150, 6)
	_clock_lbl.size = Vector2(132, 22)
	_clock_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_money_lbl.text = "$ " + _fmt_money(int(_s.get("cash", 0)))
	_money_lbl.position = Vector2(size.x - 220, 148)
	_money_lbl.size = Vector2(202, 28)
	_money_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_weapon_name_lbl.visible = false # FIX WS-C: name lives on WEAPON disc + in disc
	var wname := Localization.pick(_s, "weapon_name")
	if wname == "" or (not Localization.is_arabic()
			and not _s.has("weapon_name_en")):
		wname = Localization.weapon_name(int(_s.get("weapon_id", 0)))
	# P10-WS3: fists selected on touch - say where the weapon is.
	if _touch_ui and int(_s.get("weapon_id", 0)) == 0:
		wname = "Fists - tap WEAPON"
	_weapon_name_lbl.text = wname
	var wc := _weapon_centre()
	_weapon_name_lbl.position = wc + Vector2(-95, 18)
	_weapon_name_lbl.size = Vector2(190, 20)
	_weapon_name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var district := Localization.pick(_s, "district")
	if district == "" or (not Localization.is_arabic()
			and not _s.has("district_en")):
		district = _district_en_fallback(str(_s.get("district_ar", "")))
	# WS2: objectives counter removed from the permanent HUD (it lives
	# on the map/pause); only a tiny translucent district tag remains.
	_pill_lbl.visible = false # FIX WS-C: district pill removed (clutter)
	_pill_lbl.text = district
	_pill_lbl.position = Vector2(38, 216)
	_pill_lbl.size = Vector2(160, 18)
	_pill_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT

## Until the root feeds district_en, map the known Arabic district
## names so the English pill never shows Arabic.
func _district_en_fallback(ar: String) -> String:
	if Localization.is_arabic():
		return ar
	match ar:
		"Financial District": return "Financial District"
		"Downtown", "": return "Downtown"
		"Industrial District", "": return "Industrial District"
		"Highway": return "Highway"
		"Coastal": return "Coastal"
		"Corniche & Marina": return "Corniche & Marina"
		"Suburbs": return "Suburbs"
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
	_draw_low_hp() # FIX WS-C: district pill no longer drawn
	if _mission_visible():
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
	# Tiny district tag under the minimap (WS2).
	var r := Rect2(12, 214, 196, 22)
	draw_style_box(_pill_sb, r)
	var c := Vector2(26, 225)
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(0, -5), c + Vector2(4, 0), c + Vector2(0, 5),
		c + Vector2(-4, 0)]), Color(COL_CYAN.r, COL_CYAN.g, COL_CYAN.b, 0.8))

func _draw_banner() -> void:
	var br := _banner_rect()
	var full := _banner_full_t > 0.6
	# WS2: no decorative chevrons; compact panel, smaller icon/badge.
	draw_style_box(_banner_sb, br)
	var ic := br.position + Vector2(12, 10 if full else 7)
	draw_rect(Rect2(ic, Vector2(24, 18)), COL_ORANGE)
	draw_rect(Rect2(ic + Vector2(6, -5), Vector2(12, 6)), COL_ORANGE, false, 2.5)
	draw_rect(Rect2(ic + Vector2(0, 8), Vector2(24, 3)), Color(0.55, 0.28, 0.05))
	draw_circle(ic + Vector2(12, 9), 2.5, Color.WHITE)
	# Direction arrow badge right: triangle rotated by relative bearing.
	var badge := br.position + Vector2(br.size.x - 40, 26 if full else 15)
	draw_circle(badge, 15.0, Color(0.10, 0.16, 0.24, 0.85))
	draw_arc(badge, 15.0, 0, TAU, 32,
		Color(COL_ORANGE.r, COL_ORANGE.g, COL_ORANGE.b, 0.8), 2.0, true)
	var bearing := float(_s.get("banner_bearing", 0.0))
	var dir := Vector2(sin(bearing), -cos(bearing))
	var side_v := Vector2(-dir.y, dir.x)
	draw_colored_polygon(PackedVector2Array([
		badge + dir * 10.0,
		badge - dir * 7.0 + side_v * 6.0,
		badge - dir * 3.0,
		badge - dir * 7.0 - side_v * 6.0]), COL_ORANGE)

func _draw_weapon_disc() -> void:
	var c := _weapon_centre()
	var r := 54.0
	draw_circle(c, r, Color(0.04, 0.06, 0.10, 0.72))
	draw_arc(c, r, 0, TAU, 48, Color(1, 1, 1, 0.28), 2.0, true)
	var wid := int(_s.get("weapon_id", 0))
	var mag := int(_s.get("mag", 0))
	var reserve := int(_s.get("reserve", 0))
	# FIX WS-C merged readout: weapon name on top, icon centre,
	# one ammo line "12 / 48" below — readable at phone size.
	var wnames := ["FISTS", "PISTOL", "SMG", "SHOTGUN", "BAT", "RIFLE"]
	_num_text(wnames[clampi(wid, 0, 5)], c + Vector2(0, -34), 15,
		Color(1.0, 0.80, 0.22))
	if wid in [1, 2, 3, 5]:
		_num_text("%d / %d" % [mag, reserve], c + Vector2(0, 42), 22,
			Color(1.0, 0.40, 0.35) if mag == 0 else Color.WHITE)
	else:
		_num_text("∞", c + Vector2(0, 42), 20, Color(0.85, 0.90, 0.96, 0.9))
	if _weapon_icons.has(wid):
		var tex: Texture2D = _weapon_icons[wid]
		var box := Vector2(76, 42)
		var sc := minf(box.x / maxf(tex.get_width(), 1.0),
			box.y / maxf(tex.get_height(), 1.0))
		var sz := Vector2(tex.get_width(), tex.get_height()) * sc
		draw_texture_rect(tex, Rect2(c + Vector2(0, 2) - sz * 0.5, sz),
			false, Color(1, 1, 1, 0.96))
	else:
		_draw_weapon_silhouette(wid, c + Vector2(0, 2))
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
		var c := Vector2(size.x - 26.0 - i * 28.0, 192.0)
		var filled := i < wanted
		var col := Color(1, 1, 1, 0.45) if flash else COL_GOLD
		if not filled:
			col = Color(1, 1, 1, 0.20)
		draw_colored_polygon(_star_points(c, 11.0, 5.0), col)

func _star_points(c: Vector2, r_out: float, r_in: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 10:
		var ang := -PI * 0.5 + i * PI / 5.0
		var r := r_out if i % 2 == 0 else r_in
		pts.append(c + Vector2(cos(ang), sin(ang)) * r)
	return pts

func _draw_speedo() -> void:
	# Desktop: speedo in the corner (no pedals). Touch: left of pedals.
	var c := Vector2(size.x - (332.0 if _touch_ui else 92.0), size.y - 100.0)
	var r := 54.0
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
	_num_text(str(int(round(spd))), c + Vector2(0, 2), 36, Color.WHITE)
	_num_text("km/h", c + Vector2(0, 28), 14, Color(0.80, 0.87, 0.94))
	# Fuel + vehicle condition mini-bars under the dial.
	_mini_bar(c + Vector2(-46, 60), 92.0, float(_s.get("fuel_pct", 100.0)) / 100.0,
		Color(1.0, 0.72, 0.25), Localization.t("Fuel", "Fuel"))
	_mini_bar(c + Vector2(-46, 78), 92.0,
		float(_s.get("vehicle_hp_pct", 100.0)) / 100.0,
		Color(0.45, 0.90, 0.50), Localization.t("Body", "Body"))

func _mini_bar(pos: Vector2, w: float, frac: float, col: Color, label: String) -> void:
	draw_rect(Rect2(pos, Vector2(w, 7)), Color(0, 0, 0, 0.55))
	draw_rect(Rect2(pos, Vector2(w * clampf(frac, 0.0, 1.0), 7)), col)
	draw_string(_font, pos + Vector2(-52, 8), label,
		HORIZONTAL_ALIGNMENT_RIGHT, 46, 11, Color(0.88, 0.92, 0.97))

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

# ------------------------------------------------- WS-A HUD arbiter
## Presentation-only banner queue + safe-area + contextual CTA
## pass over HUD pieces owned by other systems (their files are
## outside this workstream's boundary; same pattern as the WS2
## declutter below). Priority, top-centre safe zone only, small
## rows, centre of the screen always clear:
##   1 mission objective line (own banner, _banner_rect)
##   2 feedback pill — WANTED always here, red, readable, never
##     behind the turf/mission banners (Ashraf error 7)
##   3 turf-attack pill, compacted (was 660x~150 over centre)
##   4 living-world toast / race labels / flow toast (transient)
##   5 incoming-call banner (interactive, compact)
## Bottom-centre is reserved for ONE call to action: START JOB,
## else the random-event card, else ABANDON. JOBS and REPLAY live
## in the left column under the GPS buttons, so they can never
## stack over START JOB or the road centre (Ashraf error 1).
## Modal mission cards suppress rows 3-5 (alpha, no visibility
## fight with their owners); WANTED (row 2) stays visible.
## Safe area: named edge controls are clamped inside the
## viewport every tick, so 1280x720 and 1560x720 (and live
## resizes between them) never clip minimap/GPS/discs (error 2).
## Cached find with negative caching: absent foreign HUD pieces
## must not trigger a full tree search 10x a second.
func _find_arb(node_name: String) -> Node:
	var n: Node = _dc.get(node_name)
	if n != null and is_instance_valid(n):
		return n
	var now := Time.get_ticks_msec()
	if now < int(_miss_t.get(node_name, 0)):
		return null
	n = get_tree().root.find_child(node_name, true, false)
	if n != null:
		_dc[node_name] = n
	else:
		_miss_t[node_name] = now + 2000
	return n

func _place(c: Control, r: Rect2) -> void:
	# Absolute placement: owners set anchors once at build and
	# never rewrite position, so zeroing anchors is stable.
	if c.anchor_left != 0.0 or c.anchor_top != 0.0 \
			or c.anchor_right != 0.0 or c.anchor_bottom != 0.0:
		c.set_anchors_preset(Control.PRESET_TOP_LEFT)
	if c.position != r.position:
		c.position = r.position
	if c.size != r.size:
		c.size = r.size

func _clamp_inside(c: Control, margin: float = 8.0) -> void:
	if c == null or not c.is_visible_in_tree() or size.x < 10.0:
		return
	var r := c.get_global_rect()
	var dx := 0.0
	var dy := 0.0
	if r.position.x < margin:
		dx = margin - r.position.x
	elif r.end.x > size.x - margin:
		dx = size.x - margin - r.end.x
	if r.position.y < margin:
		dy = margin - r.position.y
	elif r.end.y > size.y - margin:
		dy = size.y - margin - r.end.y
	if dx != 0.0 or dy != 0.0:
		c.position += Vector2(dx, dy)

func _compact_panel(c: Control, label_font: int, btn_h: float,
		btn_font: int) -> void:
	# One-time shrink of a foreign banner panel (meta-flagged):
	# smaller label, finger-sized but not giant button, tight
	# margins. Owner keeps rewriting text/visibility only.
	if c.has_meta("wsa_compact"):
		return
	c.set_meta("wsa_compact", true)
	var sb := c.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		var dup := sb.duplicate() as StyleBoxFlat
		dup.set_content_margin_all(8.0)
		dup.bg_color.a = minf(dup.bg_color.a, 0.90)
		c.add_theme_stylebox_override("panel", dup)
	for n in c.find_children("*", "Label", true, false):
		(n as Label).add_theme_font_size_override("font_size", label_font)
	for n in c.find_children("*", "Button", true, false):
		var b := n as Button
		b.custom_minimum_size.y = btn_h
		b.add_theme_font_size_override("font_size", btn_font)
	for n in c.find_children("*", "VBoxContainer", true, false):
		(n as VBoxContainer).add_theme_constant_override("separation", 4)

func _style_pill_label(l: Label, font: int) -> void:
	if l.has_meta("wsa_pill"):
		return
	l.set_meta("wsa_pill", true)
	l.add_theme_font_size_override("font_size", font)
	l.add_theme_color_override("font_color", Color.WHITE)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.z_index = 100

## WS-C GPS chip row: the three saturated 198x36 GPS bars become
## one row of small dark pills under Map/Pause (RACE / FOREST /
## BRIDGE, coloured edge keeps each destination's identity, one
## tap still sets the route). Frees ~90 px of left column.
func _gps_chip_row(combat: bool = false) -> void:
	var specs := [["WsDGpsDesertBtn", "RACE", Color(1.0, 0.55, 0.15)],
		["WsDGpsForestBtn", "FOREST", Color(0.35, 0.85, 0.45)],
		["WsDGpsBridgeBtn", "BRIDGE", Color(0.40, 0.70, 1.0)]]
	var x := 14.0
	for spec in specs:
		var b := _find_arb(spec[0]) as Button
		if b == null:
			x += 69.0
			continue
		if not b.has_meta("wsc_chip"):
			b.set_meta("wsc_chip", true)
			b.text = spec[1]
			b.add_theme_font_size_override("font_size", 12)
			b.add_theme_color_override("font_color",
				Color(1, 1, 1, 0.94))
			b.add_theme_color_override("font_hover_color", Color.WHITE)
			b.add_theme_color_override("font_pressed_color", Color.WHITE)
			var edge: Color = spec[2]
			for state_name in ["normal", "hover", "pressed", "focus"]:
				var sb := StyleBoxFlat.new()
				sb.bg_color = Color(edge.r, edge.g, edge.b, 0.85) \
					if state_name == "pressed" \
					else Color(0.04, 0.06, 0.09, 0.62)
				sb.border_color = Color(edge.r, edge.g, edge.b, 0.85)
				sb.set_border_width_all(1)
				sb.set_corner_radius_all(999)
				sb.anti_aliasing = true
				b.add_theme_stylebox_override(state_name, sb)
			b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(66, 28)
		_place(b, Rect2(x, 278, 66, 28))
		# SHOOTFIX WS-A: destination chips are not combat UI.
		b.modulate.a = 0.0 if combat else 1.0
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE if combat \
			else Control.MOUSE_FILTER_STOP
		x += 69.0

## WS-C turf one-line: restructure the owner's VBox (2-line label
## over a 56 px DEFEND bar) into one HBox row — condensed label
## left, small DEFEND chip right. Owner keeps its label/button
## refs and signal; only presentation moves. Text is condensed
## every frame in _process (owner rewrites it at 4 Hz).
func _turf_one_line(turf: Control) -> void:
	if turf.has_meta("wsc_one_line"):
		return
	var lbl: Label = null
	var btn: Button = null
	for n in turf.find_children("*", "Label", true, false):
		lbl = n as Label
	for n in turf.find_children("*", "Button", true, false):
		btn = n as Button
	if lbl == null or btn == null:
		return
	turf.set_meta("wsc_one_line", true)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.22, 0.04, 0.04, 0.84)
	sb.border_color = Color(1.0, 0.35, 0.30, 0.85)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(999)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 6.0
	sb.content_margin_top = 4.0
	sb.content_margin_bottom = 4.0
	sb.anti_aliasing = true
	turf.add_theme_stylebox_override("panel", sb)
	var old_box := lbl.get_parent()
	lbl.get_parent().remove_child(lbl)
	btn.get_parent().remove_child(btn)
	if old_box != null and old_box != turf:
		turf.remove_child(old_box)
		old_box.queue_free()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	turf.add_child(row)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	lbl.max_lines_visible = 1
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(lbl)
	btn.text = "DEFEND \u25b8"
	btn.custom_minimum_size = Vector2(104, 28)
	btn.add_theme_font_size_override("font_size", 13)
	btn.add_theme_color_override("font_color", Color.WHITE)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	for state_name in ["normal", "hover", "pressed", "focus"]:
		var bsb := StyleBoxFlat.new()
		bsb.bg_color = Color(0.72, 0.16, 0.12, 0.95) \
			if state_name != "normal" \
			else Color(0.55, 0.10, 0.09, 0.92)
		bsb.border_color = Color(1.0, 0.55, 0.48, 0.8)
		bsb.set_border_width_all(1)
		bsb.set_corner_radius_all(999)
		bsb.anti_aliasing = true
		btn.add_theme_stylebox_override(state_name, bsb)
	btn.focus_mode = Control.FOCUS_NONE
	row.add_child(btn)
	_dc["turf_lbl"] = lbl

## Condense the owner's two-line turf text to one line, keeping
## what / where / time left / distance. Cheap: no-op once done.
func _turf_condense() -> void:
	var lbl := _dc.get("turf_lbl") as Label
	if lbl == null or not is_instance_valid(lbl):
		return
	var raw := lbl.text
	if not ("\n" in raw):
		return
	var lines := raw.split("\n")
	var head := lines[0]
	var tail := lines[1] if lines.size() > 1 else ""
	var where := head.get_slice("\u2014", 1).strip_edges() \
		if "\u2014" in head else ""
	where = where.trim_suffix(" Turf").strip_edges()
	var time_left := ""
	var dist := ""
	var attackers := ""
	for part in tail.split("\u00b7"):
		var p := part.strip_edges()
		if p.ends_with("left") and ":" in p:
			time_left = p.trim_suffix("left").strip_edges() \
				.get_slice(" ", p.trim_suffix("left").strip_edges().count(" "))
		elif p.ends_with(" m"):
			dist = p.replace(" ", "")
		elif "Attackers left:" in p:
			attackers = p.get_slice(":", 1).strip_edges() + " left"
	var fighting := head.begins_with("\u2694")
	var out := ("\u2694 DEFEND TURF" if fighting \
		else "\u26a0 TURF ATTACK")
	if where != "":
		out += " \u00b7 " + where
	if attackers != "":
		out += " \u00b7 " + attackers
	if time_left != "":
		out += " \u00b7 " + time_left
	if dist != "":
		out += " \u00b7 " + dist
	lbl.text = out

func _arbiter_tick() -> void:
	if not visible or size.x < 10.0:
		return
	# Modal opened/closed between state feeds: sync own banner
	# labels immediately (no stale mission line over Busted).
	if _title_lbl != null and _title_lbl.visible != _mission_visible():
		_layout_labels()
		queue_redraw()
	var modal := _modal_open()
	var combat := _combat() # SHOOTFIX WS-A
	_push_combat_focus() # PROFESSIONAL WS-A discs + minimap
	_gps_chip_row(combat) # WS-C
	var y := 8.0
	if _mission_visible():
		y += _banner_rect().size.y + 4.0
	# Row 2: feedback / WANTED pill. Reserved priority slot
	# directly under the mission line; dark/red pill backing so
	# the text reads over any building, clear of every banner.
	var fb := _find_arb("InteriorFeedbackBanner") as Label
	if fb != null:
		_style_pill_label(fb, 16)
		var wanted := fb.text.begins_with("WANTED")
		fb.add_theme_stylebox_override("normal",
			_fb_wanted_sb if wanted else _fb_sb)
		fb.add_theme_font_size_override("font_size", 15 if wanted else 14)
		# WS-C: a turf/defend feedback line duplicates the turf
		# pill below it (same warning twice = the stacked look in
		# Ashraf's video). WANTED always shows; the duplicate
		# yields (alpha only, owner keeps visibility).
		var turf_peek := _find_arb("TurfAttackPill") as Control
		var fb_dup := (combat and not wanted) or (not wanted \
			and turf_peek != null \
			and turf_peek.is_visible_in_tree() \
			and ("turf" in fb.text.to_lower()
				or "defend" in fb.text.to_lower()))
		fb.modulate.a = 0.0 if fb_dup else 1.0
		if fb.visible and not fb_dup:
			_place(fb, _zone_rect(420.0, y, 26.0))
			y += 30.0
	# Rows 3-5 yield to modal mission cards (alpha only: owners
	# rewrite visible every frame, never modulate/mouse_filter).
	var suppress := 0.0 if (modal or combat) else 1.0
	# Row 3: turf-attack pill (WS-C one-line strip: condensed
	# label + DEFEND chip side by side, 452x36; was a 540-wide
	# three-line card). See _turf_one_line().
	var turf := _find_arb("TurfAttackPill") as Control
	if turf != null:
		_turf_one_line(turf)
		turf.modulate.a = suppress
		turf.mouse_filter = Control.MOUSE_FILTER_IGNORE \
			if (modal or combat) \
			else Control.MOUSE_FILTER_STOP
		if turf.is_visible_in_tree():
			var w := minf(420.0, _zone().size.x)
			turf.custom_minimum_size = Vector2(w, 32.0)
			_place(turf, _zone_rect(w, y, 32.0))
			if not combat:
				y += 36.0
	# Row 3b: intro guidance pill (was a 760 px bar at y=84,
	# painted behind the turf pill). Compact, in the queue.
	# WS-A finish: guidance yields entirely while an urgent row
	# is up (WANTED feedback / turf attack / incoming call) so
	# the stack is mission + WANTED + turf, never 4-5 deep
	# (Ashraf error 1). Alpha only; owner keeps visibility.
	var urgent := combat or (fb != null and fb.visible
			and fb.text.begins_with("WANTED")) \
		or (turf != null and turf.is_visible_in_tree())
	var call_peek := _find_arb("LivingCallBanner") as Control
	if call_peek != null and call_peek.is_visible_in_tree():
		urgent = true
	var intro_pill := _find_arb("IntroPill") as Control
	if intro_pill != null:
		intro_pill.modulate.a = 0.0 if urgent else suppress
		if intro_pill.is_visible_in_tree() and not urgent:
			var iw := minf(460.0, _zone().size.x)
			var ilbl := _find_arb("IntroLabel") as Label
			if ilbl != null:
				ilbl.custom_minimum_size = Vector2(iw - 84.0, 26.0)
				ilbl.add_theme_font_size_override("font_size", 13)
				ilbl.text_overrun_behavior = \
					TextServer.OVERRUN_TRIM_ELLIPSIS
			_place(intro_pill, _zone_rect(iw, y, 32.0))
			y += 36.0
	# Row 4: transient toasts/labels. SHOOTFIX WS-A finish: ONE
	# toast line at a time, and none while a promo banner is up —
	# held news releasing after a fight must not dump a 4-deep
	# stack (mission + turf + 2 toasts + banner) over the road.
	# Suppressed toasts keep their owner timers and expire quietly.
	var promo := _find_arb("BannerPanel") as Control
	var toast_shown := promo != null and promo.is_visible_in_tree()
	for spec in [["FlowToast", 14], ["LivingToast", 14],
			["WsDRaceLabel", 14], ["WsDFlashLabel", 13],
			["ProIdeasLabel", 13]]:
		var l := _find_arb(spec[0]) as Label
		if l == null:
			continue
		_style_pill_label(l, int(spec[1]))
		if not l.has_theme_stylebox_override("normal"):
			l.add_theme_stylebox_override("normal", _toast_sb)
		var show_toast := suppress > 0.0 and not toast_shown \
			and l.is_visible_in_tree()
		l.modulate.a = 1.0 if show_toast else 0.0
		if show_toast:
			toast_shown = true
			_place(l, _zone_rect(420.0, y, 24.0))
			y += 28.0
	# Row 5: incoming-call banner (ANSWER/DECLINE stay tappable).
	var call := _find_arb("LivingCallBanner") as Control
	if call != null:
		_compact_panel(call, 13, 34.0, 13)
		call.modulate.a = suppress
		call.mouse_filter = Control.MOUSE_FILTER_IGNORE \
			if (modal or combat) \
			else Control.MOUSE_FILTER_STOP
		if call.is_visible_in_tree():
			var w2 := minf(340.0, _zone().size.x)
			call.custom_minimum_size.x = w2
			_place(call, _zone_rect(w2, y,
				call.get_combined_minimum_size().y))
	# Bottom-centre single CTA: event card only when START JOB
	# is not up (its owner already yields to START JOB/briefing;
	# here it also yields the JOBS/REPLAY spots below).
	var event := _find_arb("LivingEventCard") as Control
	var event_on := event != null and event.is_visible_in_tree() \
		and not modal and not combat
	if event != null:
		_compact_panel(event, 14, 40.0, 14)
		event.modulate.a = suppress
		event.mouse_filter = Control.MOUSE_FILTER_IGNORE if combat \
			else Control.MOUSE_FILTER_STOP
		if event.is_visible_in_tree() and not combat:
			var ew := minf(440.0, maxf(size.x - 560.0, 320.0))
			event.custom_minimum_size.x = ew
			var eh := event.get_combined_minimum_size().y
			_place(event, Rect2((size.x - ew) * 0.5,
				size.y - 46.0 - eh, ew, eh))
	# Left column: JOBS under the GPS chip row (y 316), REPLAY
	# under JOBS. Contextual: JOBS yields to intro/START JOB/
	# modal/event; REPLAY yields to driving, wanted, START JOB,
	# modal and event (it was stacked over the road in the video).
	var jobs := _dc.get("jobs_btn") as Button
	if (jobs == null or not is_instance_valid(jobs)) \
			and Time.get_ticks_msec() >= int(_miss_t.get("jobs_btn", 0)):
		# Same search as declutter, so the arbiter does not wait
		# for the slower tick to place/hide JOBS.
		_miss_t["jobs_btn"] = Time.get_ticks_msec() + 2000
		for b in get_tree().root.find_children("*", "Button", true, false):
			var bt := (b as Button).text
			if bt.begins_with("💼 JOBS") or bt.begins_with("🔫 WEAPON ROOM") \
					or bt.begins_with("🚗") or bt.begins_with("🏠") \
					or bt.begins_with("👕") or bt.begins_with("🚑") \
					or bt.begins_with("🚒"):
				jobs = b as Button
				_dc["jobs_btn"] = jobs
				break
	var start_on := _start_job_visible()
	if jobs != null and is_instance_valid(jobs):
		jobs.visible = not _intro_active() and not start_on \
			and not modal and not event_on and not combat
		if jobs.visible:
			jobs.custom_minimum_size = Vector2(178, 34)
			_place(jobs, Rect2(14, 314, 178, 34))
			jobs.add_theme_font_size_override("font_size", 12)
			jobs.text_overrun_behavior = \
				TextServer.OVERRUN_TRIM_ELLIPSIS
	var replay := _find_arb("ReplayPrompt") as Button
	if replay != null:
		# PROFESSIONAL WS-A: preset alpha/mouse even while hidden,
		# so the owner showing it mid-fight cannot pop it for the
		# frames before the next arbiter tick (the ~5 s REPLAY pop
		# in walk_shoot_fixed.mp4). DirectorReplay also holds its
		# prompt timer until calm; this is the belt to its braces.
		var busy := bool(_s.get("in_vehicle", false)) \
			or int(_s.get("wanted", 0)) > 0 or start_on or modal \
			or event_on or combat
		replay.modulate.a = 0.0 if busy else 1.0
		replay.mouse_filter = Control.MOUSE_FILTER_IGNORE if busy \
			else Control.MOUSE_FILTER_STOP
		if not busy and replay.is_visible_in_tree():
			replay.custom_minimum_size = Vector2(178, 32)
			_place(replay, Rect2(14, 354, 178, 32))
			replay.add_theme_font_size_override("font_size", 13)
			replay.text_overrun_behavior = \
				TextServer.OVERRUN_TRIM_ELLIPSIS
	# SHOOTFIX WS-A: remaining non-essential pieces yield in
	# combat too — news ticker (LivingWorld also holds its
	# queue), tutorial hint, taxi line, bottom CTAs. Alpha +
	# mouse only; owners keep visibility/state.
	for n in ["NewsTicker", "TutorialPanel", "TaxiLabel",
			"MissionStartJobButton", "MissionAbandonButton",
			"WsDRaceStartBtn", "LivingPhoneBtn", "LivingActionBtn"]:
		var c := _find_arb(n) as Control
		if c != null:
			c.modulate.a = 0.0 if combat else 1.0
			if c is Button:
				c.mouse_filter = Control.MOUSE_FILTER_IGNORE \
					if combat else Control.MOUSE_FILTER_STOP
	# PROFESSIONAL WS-A: Map/Pause pills fade with the minimap in
	# combat (still tappable; 0.60 is their idle alpha, restored
	# after). Clock/cash/weapon/wanted stay readable by design.
	for n in ["TouchMapBtn", "TouchPauseBtn"]:
		var pill := _find_arb(n) as Control
		if pill != null:
			pill.modulate.a = 0.30 if combat else 0.60
	# Safe area: edge controls never clip at either aspect.
	for n in ["Minimap", "WsDGpsDesertBtn", "WsDGpsForestBtn",
			"WsDGpsBridgeBtn", "TouchMapBtn", "TouchPauseBtn",
			"LivingPhoneBtn", "LivingActionBtn", "PhotoShare",
			"MissionStartJobButton", "MissionAbandonButton",
			"WsDRaceStartBtn"]:
		_clamp_inside(_find_arb(n) as Control)

# ---------------------------------------------------- WS2 declutter
## Presentation-only pass over HUD pieces owned by other systems
## (their files are outside this workstream's boundary): tutorial
## box (MapSystem), Map/Radio/Taxi/Quality buttons (MapSystem /
## RadioSystem / CoastalTestRoot), controls strip + prompts
## (GameplayDirector / CoastalTestRoot), floating enter/pickup
## labels (InteriorManager / GameplayDirector / GangSystem).
## Everything here is idempotent (absolute caps / meta flags), so
## when an owner fixes its own piece this pass becomes a no-op.
## Recommend the parent fold these into the owning files and then
## delete this section.
func _find_cached(node_name: String) -> Node:
	var n: Node = _dc.get(node_name)
	if n != null and is_instance_valid(n):
		return n
	n = get_tree().root.find_child(node_name, true, false)
	if n != null:
		_dc[node_name] = n
	return n

func _idle_fade(b: Button, alpha: float) -> void:
	if b.has_meta("ws2_idle"):
		return
	b.set_meta("ws2_idle", true)
	b.modulate.a = alpha
	b.mouse_entered.connect(func() -> void: b.modulate.a = 1.0)
	b.mouse_exited.connect(func() -> void: b.modulate.a = alpha)

func _declutter_tick() -> void:
	if not visible:
		return
	# Map: tiny translucent pill under the minimap (Pause is styled
	# in GameFlowUI itself; only its idle fade is set here).
	var map_btn := _find_cached("TouchMapBtn") as Button
	if map_btn and not map_btn.has_meta("ws2_small"):
		map_btn.set_meta("ws2_small", true)
		map_btn.position = Vector2(14, 242)
		map_btn.custom_minimum_size = Vector2(64, 30)
		map_btn.size = Vector2(64, 30)
		map_btn.add_theme_font_size_override("font_size", 13)
		_idle_fade(map_btn, 0.60)
	var pause_btn := _find_cached("TouchPauseBtn") as Button
	if pause_btn:
		_idle_fade(pause_btn, 0.60)
	# Radio: small, idle-faded, above the joystick corner.
	var radio := _find_cached("RadioButton") as Button
	if radio and not radio.has_meta("ws2_small"):
		radio.set_meta("ws2_small", true)
		radio.offset_left = 14.0
		radio.offset_right = 106.0
		radio.offset_top = -232.0
		radio.offset_bottom = -198.0
		radio.add_theme_font_size_override("font_size", 14)
		_idle_fade(radio, 0.55)
	# Taxi/Quality row: smaller, idle-faded, clear of the prompt line.
	var row := _find_cached("PhaseGTouchButtons") as Control
	if row and not row.has_meta("ws2_small"):
		row.set_meta("ws2_small", true)
		row.offset_left = 470.0
		row.offset_right = -470.0
		row.offset_top = -42.0
		row.offset_bottom = -12.0
		for ch in row.get_children():
			if ch is Button:
				(ch as Button).custom_minimum_size = Vector2(72, 28)
				(ch as Button).add_theme_font_size_override("font_size", 13)
				_idle_fade(ch as Button, 0.55)
	# Vehicle prompt: one small line, above tutorial/buttons.
	var prompt := _find_cached("VehicleInteractPrompt") as Label
	if prompt and not prompt.has_meta("ws2_small"):
		prompt.set_meta("ws2_small", true)
		prompt.anchor_left = 0.5
		prompt.anchor_right = 0.5
		prompt.offset_left = -170.0
		prompt.offset_right = 170.0
		prompt.offset_top = -148.0
		prompt.offset_bottom = -120.0
		prompt.add_theme_font_size_override("font_size", 15)
	# Persistent controls strip: the menu + tutorial already teach
	# these; GTA-style HUD carries no permanent key list.
	var hint := _dc.get("hint_strip") as Label
	if hint != null and is_instance_valid(hint):
		# Owner re-shows it per-frame while its timer runs; expire
		# the timer through the owner's own mechanism, once.
		if not hint.has_meta("ws2_expired"):
			hint.set_meta("ws2_expired", true)
			var director := get_tree().get_first_node_in_group(
				"gameplay_director")
			if director and "_controls_hint_t" in director:
				director.set("_controls_hint_t", 0.0)
		hint.visible = false
	else:
		for l in get_tree().root.find_children("*", "Label", true, false):
			var t := (l as Label).text
			if "FIRE Attack" in t and "INTERACT Talk" in t:
				_dc["hint_strip"] = l
				(l as Label).visible = false
				break
	if _touch_ui:
		var shop_panel := _dc.get("shop_panel") as Control
		if shop_panel != null and is_instance_valid(shop_panel):
			shop_panel.modulate.a = 0.0
		else:
			for l in get_tree().root.find_children("*", "Label", true, false):
				if "Bat — 100 CR" in (l as Label).text:
					_dc["shop_panel"] = (l as Label).get_parent()
					((l as Label).get_parent() as Control).modulate.a = 0.0
					break
	# ---- FIX WS-C clean HUD (Ashraf: screen not cluttered) ----
	# Taxi/Quality row gone: taxi lives in the JOBS panel, quality
	# in Pause > Settings. Sounds only in a vehicle (Vice City).
	var phase_g := _find_cached("PhaseGTouchButtons") as Control
	if phase_g:
		phase_g.visible = false
	if radio:
		radio.visible = bool(_s.get("in_vehicle", false))
	# JOBS context button yields to intro pill / START JOB.
	var jobs := _dc.get("jobs_btn") as Button
	if jobs == null or not is_instance_valid(jobs):
		for b in get_tree().root.find_children("*", "Button", true, false):
			var bt := (b as Button).text
			if bt.begins_with("💼 JOBS") or bt.begins_with("🔫 WEAPON ROOM") \
					or bt.begins_with("🚗") or bt.begins_with("🏠") \
					or bt.begins_with("👕") or bt.begins_with("🚑") \
					or bt.begins_with("🚒"):
				jobs = b as Button
				_dc["jobs_btn"] = jobs
				break
	# WS-A: JOBS visibility/placement is owned by _arbiter_tick
	# (left column, yields to START JOB / intro / modal / event).
	# Contextual touch discs: PHOTO lives in Pause; RELOAD only
	# with a gun out and a part-used mag; ENTER only near the
	# gun shop / inside an interior.
	var photo := _find_cached("TouchPhoto") as Button
	if photo:
		photo.visible = false
	var wid2 := int(_s.get("weapon_id", 0))
	var reload_b := _find_cached("TouchReload") as Button
	if reload_b:
		var mag_sizes := [0, 12, 30, 6, 0, 30]
		reload_b.visible = wid2 in [1, 2, 3, 5] \
			and int(_s.get("mag", 0)) < mag_sizes[clampi(wid2, 0, 5)]
	var door := _find_cached("TouchEnterDoor") as Button
	if door:
		var near_shop := false
		var director := get_tree().get_first_node_in_group("gameplay_director")
		if director and director.has_method("player_pos"):
			var pp: Vector3 = director.call("player_pos")
			near_shop = pp.distance_to(Vector3(568.5, 0, -158.0)) < 14.0
		door.visible = near_shop or str(InteriorManager.inside_id) != ""
	_declutter_tutorial()

func _declutter_tutorial() -> void:
	var panel := _find_cached("TutorialPanel") as PanelContainer
	if panel == null:
		return
	var lbl: Label = null
	for ch in panel.get_children():
		if ch is Label:
			lbl = ch as Label
	if lbl == null:
		return
	if not panel.has_meta("ws2_small"):
		panel.set_meta("ws2_small", true)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.04, 0.07, 0.12, 0.62)
		sb.border_color = Color(1.0, 0.82, 0.25, 0.45)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(10)
		sb.content_margin_left = 14.0
		sb.content_margin_right = 14.0
		sb.content_margin_top = 7.0
		sb.content_margin_bottom = 7.0
		panel.add_theme_stylebox_override("panel", sb)
		panel.custom_minimum_size = Vector2(920, 0)
		# Anchored panel: set offsets directly (position setter
		# double-counts the centre anchor and lands off-screen).
		panel.anchor_left = 0.5
		panel.anchor_right = 0.5
		panel.anchor_top = 1.0
		panel.anchor_bottom = 1.0
		panel.offset_left = -460.0
		panel.offset_right = 460.0
		panel.offset_top = -108.0
		panel.offset_bottom = -62.0
		lbl.add_theme_font_size_override("font_size", 14)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# New step text from MapSystem: strip the HOW TO PLAY header and
	# the skip line, keep the one hint line, show ~4.5 s, auto-hide.
	if lbl.text != _tut_raw and lbl.text != "":
		var lines := lbl.text.split("\n")
		if lines.size() >= 3:
			_tut_raw = lbl.text
			lbl.text = lines[1].strip_edges()
			_tut_show_t = 6.0
			panel.visible = true
	if _tut_show_t > 0.0:
		_tut_show_t -= 0.4
		if _tut_show_t <= 0.0:
			panel.visible = false

## Floating world text: enter/mission/pickup labels only within
## 25 m and small; building signage capped at 90 m; gang turf at
## 45 m. Absolute caps + meta flag = idempotent, no compounding.
func _label3d_sweep() -> void:
	if not visible:
		return
	for n in get_tree().root.find_children("*", "Label3D", true, false):
		var l := n as Label3D
		if l.has_meta("ws2_capped"):
			continue
		l.set_meta("ws2_capped", true)
		var t := l.text
		if t.length() <= 4 and t != "" and (t[0].is_valid_int() or t[0] == "-"):
			continue # damage numbers / counters: leave alone
		var range_cap := 40.0
		var pixel_cap := 0.005
		if "GUN SHOP" in t or "FIRST JOB" in t:
			# P10-WS3 guidance signage: readable from spawn.
			range_cap = 90.0
			pixel_cap = 0.006
		elif "WEAPON:" in t:
			range_cap = 45.0
			pixel_cap = 0.004
		if t == "Bribe ★":
			# SHOOTFIX WS-A: label only when close (was 25 m).
			range_cap = 12.0
			pixel_cap = 0.0028
		elif "Walk in" in t or "ENTER" in t or t.begins_with("★") \
				or "Call the boat" in t \
				or "Photo Spot" in t or "Courier" in t or "Secret" in t \
				or "Harbor Sprint" in t or t == "TAXI" or "Boat" in t \
				or t in ["Health", "Ammo", "Bat", "Bribe ★", "Armor", "Cash",
					"Pistol", "Compact SMG", "Shotgun", "Assault Rifle",
					"GUN SHOP"]:
			range_cap = 25.0
			pixel_cap = 0.0038
		elif "Gang Turf" in t or t in ["V", "R", "T"]:
			range_cap = 45.0
			pixel_cap = 0.006
		elif l.font_size >= 140:
			range_cap = 90.0 # building signage
			pixel_cap = 0.0045
		if l.visibility_range_end <= 0.0 or l.visibility_range_end > range_cap:
			l.visibility_range_end = range_cap
		l.pixel_size = minf(l.pixel_size, pixel_cap)
		l.no_depth_test = false
