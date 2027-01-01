class_name MobileTouchControls
extends Control

## Program 5 Item 5 — reference-layout touch controls (Gangstar feel):
##  On foot: translucent joystick bottom-left; big FIRE disc
##  bottom-right with RUN / JUMP / AIM around it; ENTER, INTERACT,
##  WEAPON-swap and RELOAD as smaller discs.
##  Driving: steering discs bottom-left, BRAKE / GAS pedals
##  bottom-right, EXIT disc above the pedals (reference layout).
## All buttons are translucent dark discs with white English labels
## (Arabic deleted from the game entirely, never translated);
## behaviour calls the same systems the old grid called.

var _hero: Node3D = null
var _bike: Node3D = null
var _hero_state: Node = null
var _crime_sys: Node = null
var _game_ui: Node = null

var _joy_center: Vector2 = Vector2(125.0, 560.0)
var _joy_radius: float = 68.0
var _joy_knob: Vector2 = Vector2.ZERO
var _joy_touch_idx: int = -1
var _joy_vec: Vector2 = Vector2.ZERO

var _foot_btns: Array[Button] = []
# FIX WS-B contextual combat discs (KICK/GRAB/BLOCK/DODGE): visible
# ONLY with fists/bat out AND a foe/ped within 9 m or a combo live
# (MeleeSystem.contextual_visible) -- Ashraf: screen must not be
# cluttered, so these never add permanent HUD. WS-C owns the wider
# declutter pass; visibility rule documented in wsB_report.md.
var _combat_btns: Array[Button] = []
var _combat_context: bool = false
# PROFESSIONAL WS-A combat focus (driven by ProfessionalHUD):
# while aiming / just fired / just hurt, only AIM/FIRE/WEAPON
# (+RELOAD, needed mid-fight) stay full size and readable; every
# other foot disc shrinks to 72% and fades to ~1/3, and the
# joystick fades, so 7-8 discs no longer wall off the corners
# during a gunfight (walk_shoot_fixed.mp4). Discs stay tappable.
var _combat_focus: bool = false
const _ESSENTIAL_DISCS := ["TouchAim", "TouchFire", "TouchWeapon",
	"TouchReload"]
var _director: Node = null
var _veh_btns: Array[Button] = []
var _in_vehicle: bool = false
var _veh_state: int = 0 # Slice B: driving discs only in driving states
var _fire_held: bool = false
var _fire_t: float = 0.0
# P13 WS3: explicit touch aim state. The old AIM disc synthesised a
# right-mouse-button event; combined with touch->mouse emulation the
# drag-look then rotated the camera TWICE (ScreenDrag + MouseMotion
# while RMB 'held') and overshot the target by ~70%. GameplayDirector
# reads this flag instead; no synthetic mouse buttons any more.
var touch_aim_held: bool = false
var touch_fire_held: bool = false
var _disc_touches := {} # touch index -> Button (multitouch discs)
var _active_touches := {} # PROF16 wsB touch index -> true (bridge)
var _steer_held: float = 0.0
var _gas_held: bool = false
var _brake_held: bool = false
var _drift_held: bool = false # Phase 3 WS-A handbrake/drift disc
var _i18n: Dictionary = {} # button name -> [en, ar, font_en, font_ar]
# WS2 declutter: touch discs/joystick only where touch exists (or
# MOTO_FORCE_TOUCH=1 for verification). Desktop keeps a clean screen;
# keyboard/mouse already cover every disc action.
var _touch_enabled: bool = false
# P10-WS3: gun-shop buy bar (touch buying; keyboard 6/7/8/0/9 was the
# only way before) + live WEAPON disc label.
const SHOP_POS := Vector3(568.5, 0.0, -158.0)
var _shop_panel: PanelContainer = null
var _shop_btns: Dictionary = {} # keycode -> {btn, wid, price, label}
var _shop_tick_t: float = 0.0
var _weapon_btn: Button = null
var _crouch_btn: Button = null # ANIMATION OVERHAUL crouch disc
var _crawl_btn: Button = null # CLEAN-PRO P1 crawl disc
# CLEAN-PRO P5 contextual discs: AIM/RELOAD only with a gun out,
# RIDE only near a vehicle, INTERACT only near a person/shop,
# CRAWL only while crouched/crawling, ENTER disc retired (the
# contextual InteriorInteractButton prompt is the door tap).
var _ctx := {"TouchAim": true, "TouchReload": true,
	"TouchEnter": true, "TouchInteract": true, "TouchCrawl": true}
# P10-2C adjustable touch controls (persisted): size / opacity /
# left-right swap for left-handed players. Cycled from Settings.
const TOUCH_CFG := "user://motorunner_touch.cfg"
const SIZE_STEPS := [0.8, 1.0, 1.25]
const OPACITY_STEPS := [0.55, 0.8, 1.0]
var touch_size_idx: int = 1
var touch_opacity_idx: int = 1
var touch_swapped: bool = false

func setup(p_hero: Node3D, p_bike: Node3D, p_state: Node, p_crime: Node, p_ui: Node) -> void:
	_hero = p_hero
	_bike = p_bike
	_hero_state = p_state
	_crime_sys = p_crime
	_game_ui = p_ui
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_touch_enabled = DisplayServer.is_touchscreen_available() \
		or OS.has_feature("android") or OS.has_feature("ios") \
		or OS.get_environment("MOTO_FORCE_TOUCH") == "1"
	add_to_group("localization_changed") # Program 7: live EN/AR relabel
	add_to_group("touch_controls") # P10-2C settings menu access
	_load_touch_prefs()
	_build_buttons()
	_build_shop_bar()
	refresh()
	resized.connect(_layout)
	_layout()
	_install_gui_touch_bridge()

func _disc_style(alpha: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.10, 0.14, alpha)
	sb.border_color = Color(1, 1, 1, 0.12) # PROF17 wsB quieter rim
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(999)
	sb.anti_aliasing = true
	return sb

func _add_disc(name: String, text_en: String, radius: float, font_sz: int,
		vehicle: bool, text_ar: String = "") -> Button:
	var b := Button.new()
	b.name = name
	b.text = text_en
	if text_ar != "":
		_i18n[name] = [text_en, text_ar, font_sz]
	b.set_meta("base_radius", radius)
	b.set_meta("base_font", font_sz)
	b.custom_minimum_size = Vector2(radius * 2.0, radius * 2.0)
	b.size = Vector2(radius * 2.0, radius * 2.0)
	b.add_theme_font_size_override("font_size", font_sz)
	# PROF17 wsB: label a touch quieter but outlined, so it stays
	# readable over bright road/sky at the lighter fill below.
	b.add_theme_color_override("font_color", Color(1, 1, 1, 0.82))
	b.add_theme_color_override("font_outline_color",
		Color(0.02, 0.03, 0.05, 0.55))
	b.add_theme_constant_override("outline_size", 4)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	# PROF16 wsB: lighter idle discs (fill 0.20 -> 0.15).
	# PROF17 wsB: fill 0.15 -> 0.09 idle (0.13 for the combat-
	# essential AIM/FIRE/WEAPON/RELOAD, set in _build_buttons)
	# so 8 discs no longer wall off the corner in idle frames;
	# pressed stays solid feedback. Every disc centre AND radius
	# is UNCHANGED; no action loses its tap.
	b.add_theme_stylebox_override("normal", _disc_style(0.09))
	b.add_theme_stylebox_override("hover", _disc_style(0.20))
	b.add_theme_stylebox_override("pressed", _disc_style(0.68))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.focus_mode = Control.FOCUS_NONE
	# Discs are activated by the direct ScreenTouch hit-test in
	# _input (true multitouch). They must NOT also receive the
	# emulated mouse event touch->mouse emulation generates for the
	# first finger, or every disc press fires twice (measured:
	# INTERACT/WEAPON/ENTER pressed_delta=2 per tap, which toggles
	# doors/mounts twice and cycles weapons two steps). Discs are
	# hidden where no touchscreen exists, so no mouse path is lost.
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(b)
	if vehicle:
		_veh_btns.append(b)
	else:
		_foot_btns.append(b)
	return b

func _build_buttons() -> void:
	# ---- on foot cluster (bottom-right, reference arrangement)
	var fire := _add_disc("TouchFire", "◎\nFIRE", 48, 16, false, "") # PROF16 wsB
	fire.button_down.connect(func() -> void:
		_fire_held = true
		touch_fire_held = true
		_fire_t = 0.0
		if _crime_sys: _crime_sys.try_attack())
	fire.button_up.connect(func() -> void:
		_fire_held = false
		touch_fire_held = false)
	var run := _add_disc("TouchRun", "RUN", 36, 15, false, "") # PROF16 wsB
	run.button_down.connect(func() -> void:
		if _hero: _hero.touch_sprint = true)
	run.button_up.connect(func() -> void:
		if _hero: _hero.touch_sprint = false)
	var jump := _add_disc("TouchJump", "JUMP", 36, 15, false, "") # PROF16 wsB
	jump.button_down.connect(func() -> void:
		if _hero: _hero.touch_jump = true)
	# ANIMATION OVERHAUL: CROUCH toggle disc (WS-A graph crouch state
	# had no touch path). Contextual = on-foot cluster only (hidden
	# driving, like JUMP/RUN); label flips CROUCH/STAND and the disc
	# brightens while crouched, synced from the hero each tick so a
	# sprint/jump cancel never leaves a stale state. English only.
	var crouch := _add_disc("TouchCrouch", "CROUCH", 32, 11, false, "") # PROF16 wsB
	_crouch_btn = crouch
	crouch.pressed.connect(func() -> void:
		if _hero:
			_hero.touch_crouch = not bool(_hero.get("is_crouching")))
	# CLEAN-PRO P1 WS-B: CRAWL toggle disc next to CROUCH, same
	# size/style/visibility rules (on-foot cluster only, combat
	# focus fades it like CROUCH). Hero crawl API is added in a
	# parallel workstream (touch_crawl / is_crawling /
	# set_crawl(on)), so every access is property-checked: with
	# no API present the disc is inert, never a crash.
	var crawl := _add_disc("TouchCrawl", "CRAWL", 32, 11, false, "")
	_crawl_btn = crawl
	crawl.pressed.connect(func() -> void:
		if _hero == null:
			return
		var on := bool(_hero.get("is_crawling")) \
			if "is_crawling" in _hero else false
		if _hero.has_method("set_crawl"):
			_hero.call("set_crawl", not on)
		elif "touch_crawl" in _hero:
			_hero.set("touch_crawl", not on))
	var aim := _add_disc("TouchAim", "AIM", 36, 15, false, "") # PROF16 wsB
	aim.button_down.connect(func() -> void:
		touch_aim_held = true
		_update_combat_context()) # WS-A: melee discs yield same frame
	aim.button_up.connect(func() -> void:
		touch_aim_held = false
		_update_combat_context())
	var enter := _add_disc("TouchEnter", "RIDE", 34, 14, false, "") # PROF16 wsB
	enter.pressed.connect(func() -> void:
		if _hero_state: _hero_state.try_toggle_mount())
	var interact := _add_disc("TouchInteract", "INTERACT", 32, 11, false, "") # PROF16 wsB
	interact.pressed.connect(func() -> void: _send_key(KEY_G))
	# P10-WS3: WEAPON disc big + obvious, label shows the held weapon
	# (updated in _process); pulses while fists are selected so the
	# starting pistol is findable.
	# CLEAN-PRO P5: no second WEAPON disc. This is a transparent
	# tap target exactly over the ProfessionalHUD weapon disc
	# (name+icon+ammo drawn there); tapping it swaps weapon.
	var weapon := _add_disc("TouchWeapon", "", 42, 13, false, "")
	_weapon_btn = weapon
	for st in ["normal", "hover", "focus"]:
		weapon.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	weapon.add_theme_stylebox_override("pressed", _disc_style(0.30))
	weapon.pressed.connect(func() -> void:
		if _crime_sys: _crime_sys.cycle_weapon())
	var reload_b := _add_disc("TouchReload", "RELOAD", 27, 10, false, "") # P5
	# P10-WS3: ENTER disc ([E] doors / counter talk) - touch players
	# could not enter the gun shop at all before.
	var door := _add_disc("TouchEnterDoor", "ENTER", 34, 14, false, "") # PROF16 wsB
	door.pressed.connect(func() -> void: _send_key(KEY_E))
	reload_b.pressed.connect(func() -> void:
		if _crime_sys: _crime_sys.try_reload())
	# P10-2C photo moment: clean screenshot to user://photos + toast
	# (GameFlowUI owns capture; [P] on desktop only hid the HUD).
	var photo := _add_disc("TouchPhoto", "PHOTO", 23, 8, false, "") # P5 small, no emoji
	photo.pressed.connect(func() -> void:
		var flow := get_tree().get_first_node_in_group("game_flow_ui")
		if flow and flow.has_method("take_photo"):
			flow.call("take_photo"))
	# ---- FIX WS-B contextual wrestler discs (see _combat_btns note)
	var kick := _add_disc("TouchKick", "KICK", 34, 14, false, "") # PROF16 wsB
	kick.pressed.connect(func() -> void: _melee_move("kick"))
	var grab := _add_disc("TouchGrab", "GRAB", 34, 14, false, "") # PROF16 wsB
	grab.pressed.connect(func() -> void: _melee_move("grab"))
	var block := _add_disc("TouchBlock", "BLOCK", 34, 13, false, "") # PROF16 wsB
	block.button_down.connect(func() -> void: _melee_move("block_on"))
	block.button_up.connect(func() -> void: _melee_move("block_off"))
	var dodge := _add_disc("TouchDodge", "DODGE", 34, 13, false, "") # PROF16 wsB
	dodge.pressed.connect(func() -> void: _melee_move("dodge"))
	for b in [kick, grab, block, dodge]:
		_foot_btns.erase(b)
		_combat_btns.append(b)
	# ---- driving cluster
	var steer_l := _add_disc("TouchSteerLeft", "◀", 52, 28, true)
	steer_l.button_down.connect(func() -> void: _steer_held = -1.0)
	steer_l.button_up.connect(func() -> void:
		if _steer_held < 0.0: _steer_held = 0.0)
	var steer_r := _add_disc("TouchSteerRight", "▶", 52, 28, true)
	steer_r.button_down.connect(func() -> void: _steer_held = 1.0)
	steer_r.button_up.connect(func() -> void:
		if _steer_held > 0.0: _steer_held = 0.0)
	var gas := _add_disc("TouchGas", "GAS", 46, 17, true, "")
	gas.button_down.connect(func() -> void: _gas_held = true)
	gas.button_up.connect(func() -> void: _gas_held = false)
	var brake := _add_disc("TouchBrake", "BRAKE\nREV", 44, 14, true, "") # Slice B: disc brakes, then reverses
	brake.button_down.connect(func() -> void: _brake_held = true)
	brake.button_up.connect(func() -> void: _brake_held = false)
	var drift := _add_disc("TouchDrift", "DRIFT", 40, 14, true, "")
	drift.button_down.connect(func() -> void: _drift_held = true)
	drift.button_up.connect(func() -> void: _drift_held = false)
	var exit_b := _add_disc("TouchExit", "EXIT", 40, 15, true, "")
	exit_b.pressed.connect(func() -> void:
		if _hero_state: _hero_state.try_toggle_mount())
	# PROF17 wsB: combat-essential discs keep a slightly stronger
	# idle fill (0.13 vs 0.09) so the fight controls read first.
	for essential in [fire, aim, weapon, reload_b]:
		essential.add_theme_stylebox_override("normal",
			_disc_style(0.13))

## P10-WS3: touch gun-shop buy bar. Appears on foot at the outdoor
## kiosk or inside the gun-shop interior; each button sends the same
## key the director already handles (6/7/8/0/9), so prices, cash and
## equip behaviour stay in one place. Owned weapons disable (tapping
## again would charge full price for ammo); unaffordable dim.
func _build_shop_bar() -> void:
	_shop_panel = PanelContainer.new()
	_shop_panel.name = "TouchShopBar"
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.07, 0.12, 0.92)
	sb.border_color = Color(1.0, 0.42, 0.32)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(10)
	_shop_panel.add_theme_stylebox_override("panel", sb)
	_shop_panel.visible = false
	add_child(_shop_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_shop_panel.add_child(vbox)
	var title := Label.new()
	title.text = "GUN SHOP - tap to buy"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(1.0, 0.72, 0.55))
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	vbox.add_child(row)
	# [label, price, keycode, weapon id (-1 = ammo)]
	for item in [["BAT", 100, KEY_6, 4], ["SMG", 450, KEY_7, 2],
			["SHOTGUN", 600, KEY_8, 3], ["RIFLE", 900, KEY_0, 5],
			["AMMO", 150, KEY_9, -1]]:
		var b := Button.new()
		b.name = "TouchBuy" + str(item[0])
		b.text = "%s\n%d CR" % [item[0], item[1]]
		b.custom_minimum_size = Vector2(108, 56)
		b.add_theme_font_size_override("font_size", 15)
		b.add_theme_color_override("font_color", Color.WHITE)
		b.add_theme_color_override("font_hover_color", Color.WHITE)
		b.add_theme_color_override("font_pressed_color", Color.WHITE)
		b.add_theme_color_override("font_disabled_color", Color(0.75, 0.95, 0.75))
		for state_name in ["normal", "hover", "pressed", "disabled"]:
			var bs := StyleBoxFlat.new()
			bs.bg_color = Color(0.45, 0.16, 0.12, 0.95) if state_name == "normal" \
				else Color(0.62, 0.24, 0.17, 0.98)
			if state_name == "disabled":
				bs.bg_color = Color(0.14, 0.30, 0.16, 0.95)
			bs.set_corner_radius_all(10)
			b.add_theme_stylebox_override(state_name, bs)
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		b.focus_mode = Control.FOCUS_NONE
		var keycode: int = item[2]
		b.pressed.connect(func() -> void: _send_key(keycode))
		row.add_child(b)
		_shop_btns[keycode] = {"btn": b, "wid": int(item[3]),
			"price": int(item[1]), "label": str(item[0])}

func _update_shop_bar() -> void:
	if _shop_panel == null:
		return
	var show: bool = false
	if _touch_enabled and not _in_vehicle and _hero != null:
		show = _hero.global_position.distance_to(SHOP_POS) < 5.5 \
			or InteriorManager.is_inside("gunshop")
	_shop_panel.visible = show
	if not show or _crime_sys == null:
		return
	var weapons = _crime_sys.get("weapons")
	var cash := -1
	var svc = _crime_sys.get("_svc_mgr")
	if svc != null:
		cash = int(svc.get("_player_cash"))
	for keycode in _shop_btns:
		var e: Dictionary = _shop_btns[keycode]
		var b := e["btn"] as Button
		var wid := int(e["wid"])
		var owned: bool = wid >= 0 and weapons is Array and wid < weapons.size() \
			and bool((weapons[wid] as Dictionary).get("unlocked", false))
		b.disabled = owned
		b.text = ("%s OK\nOWNED" % e["label"]) if owned \
			else "%s\n%d CR" % [e["label"], e["price"]]
		b.modulate = Color(1, 1, 1, 0.55) \
			if not owned and cash >= 0 and cash < int(e["price"]) \
			else Color.WHITE

## P10-WS3: WEAPON disc shows the held weapon; pulses on fists.
func _update_weapon_disc() -> void:
	if _weapon_btn == null or _crime_sys == null:
		return
	var wid := int(_crime_sys.get("current_weapon"))
	var weapons = _crime_sys.get("weapons")
	var wname := "Fists"
	if weapons is Array and wid >= 0 and wid < weapons.size():
		wname = str((weapons[wid] as Dictionary).get("name", wname))
	_weapon_btn.text = "" # P5 name/ammo live on the HUD disc
	var fire_b := get_node_or_null("TouchFire") as Button
	if fire_b:
		fire_b.text = "◎\nPUNCH" if wid == 0 else ("◎\nSWING" if wid == 4 else "◎\nFIRE")
	var oa2: float = OPACITY_STEPS[touch_opacity_idx]
	# WS-A: WEAPON is combat-essential, never faded by combat focus.
	_weapon_btn.modulate = Color(1, 1, 1, oa2 *
		(0.72 + 0.28 * sin(Time.get_ticks_msec() * 0.006))) if wid == 0 \
		and not _combat_focus else Color(1, 1, 1, oa2)

## Program 7: language toggled — relabel every disc.
func refresh() -> void:
	for btn_name in _i18n:
		var b := get_node_or_null(btn_name) as Button
		if b == null:
			continue
		var e: Array = _i18n[btn_name]
		b.text = Localization.t(str(e[0]), str(e[1]))
		# Arabic labels read larger at the same size; EN discs were
		# sized for the longer English word at build time.
		var sz := int(e[2]) + (2 if Localization.is_arabic() else 0)
		b.add_theme_font_size_override("font_size", sz)

func _place(b: Button, centre: Vector2) -> void:
	b.position = centre - b.size * 0.5

func _layout() -> void:
	var w := size.x
	var h := size.y
	if w < 10.0:
		var vp := get_viewport_rect().size
		w = vp.x
		h = vp.y
	_apply_touch_scale()
	# Foot: fire big bottom-right, run left of it, jump above fire,
	# aim above run, enter/interact further left, weapon+reload discs
	# tucked under the weapon disc top-right. P10-2C: every centre is
	# mirrored when the player swapped sides (left-handed layout);
	# the joystick mirrors with it (see _joy_home).
	var foot := {
		"TouchFire": Vector2(w - 96, h - 104),
		"TouchRun": Vector2(w - 216, h - 84),
		"TouchJump": Vector2(w - 88, h - 232),
		"TouchAim": Vector2(w - 208, h - 196),
		"TouchEnter": Vector2(w - 324, h - 88),
		"TouchCrouch": Vector2(w - 448, h - 88),
		"TouchCrawl": Vector2(w - 572, h - 88),
		"TouchInteract": Vector2(w - 320, h - 196),
		"TouchWeapon": Vector2(w - 54, 82), # P5 over HUD disc
		"TouchReload": Vector2(w - 162, 82), # PHASE2 (U10): was w-132, RELOAD text ran under weapon disc
		"TouchPhoto": Vector2(w - 132, 140), # P5
		"TouchEnterDoor": Vector2(w - 452, h - 196),
		"TouchKick": Vector2(w - 320, h - 308),
		"TouchGrab": Vector2(w - 452, h - 308),
		"TouchBlock": Vector2(w - 208, h - 308),
		"TouchDodge": Vector2(w - 88, h - 344),
	}
	for btn_name in foot:
		var b := get_node_or_null(btn_name) as Button
		if b:
			_place(b, _mirror(foot[btn_name], w))
	if _shop_panel:
		# P10-2C portrait: buy bar fits the screen width, buttons share it.
		var pw := minf(592.0, w * 0.96)
		_shop_panel.position = Vector2((w - pw) * 0.5, h - 168.0)
		_shop_panel.size = Vector2(pw, 104.0)
		var bw := (pw - 52.0) / 5.0
		for keycode in _shop_btns:
			(_shop_btns[keycode]["btn"] as Button).custom_minimum_size = \
				Vector2(bw, 56)
	# Driving: steering bottom-left, pedals bottom-right, exit above
	# (mirrored as a set when swapped, so pedals follow the thumb).
	var veh := {
		"TouchSteerLeft": Vector2(96, h - 104),
		"TouchSteerRight": Vector2(240, h - 104),
		"TouchGas": Vector2(w - 84, h - 118),
		"TouchBrake": Vector2(w - 196, h - 96),
		"TouchDrift": Vector2(w - 214, h - 240),
		"TouchExit": Vector2(w - 92, h - 272),
	}
	var gas := get_node("TouchGas") as Button
	gas.size = Vector2(92, 168) * SIZE_STEPS[touch_size_idx]
	var brake := get_node("TouchBrake") as Button
	brake.size = Vector2(88, 124) * SIZE_STEPS[touch_size_idx]
	for btn_name in veh:
		var b2 := get_node_or_null(btn_name) as Button
		if b2:
			_place(b2, _mirror(veh[btn_name], w))
	_apply_visibility()
	queue_redraw()

func _mirror(centre: Vector2, w: float) -> Vector2:
	return Vector2(w - centre.x, centre.y) if touch_swapped else centre

func _joy_home() -> Vector2:
	var vp := get_viewport_rect().size
	var x := vp.x - 118.0 if touch_swapped else 118.0
	return Vector2(x, vp.y - 118.0)

## P10-2C: apply size + opacity prefs to every disc (shop bar keeps
## full opacity: it is a purchase decision, must stay readable).
func _apply_touch_scale() -> void:
	var k: float = SIZE_STEPS[touch_size_idx]
	var alpha: float = OPACITY_STEPS[touch_opacity_idx]
	for b in _foot_btns + _veh_btns + _combat_btns:
		# WS-A combat focus: non-essential foot discs shrink+fade.
		var dim := _combat_focus and not _in_vehicle \
			and b in _foot_btns + _combat_btns \
			and not (b.name in _ESSENTIAL_DISCS)
		if b.name in ["TouchGas", "TouchBrake"]:
			pass # pedal rects sized in _layout
		elif b.has_meta("base_radius"):
			var r := float(b.get_meta("base_radius")) * k \
				* (0.72 if dim else 1.0)
			b.custom_minimum_size = Vector2(r * 2.0, r * 2.0)
			b.size = Vector2(r * 2.0, r * 2.0)
		if b.has_meta("base_font"):
			b.add_theme_font_size_override("font_size",
				int(round(float(b.get_meta("base_font")) * k
					* (0.85 if dim else 1.0))))
		# WEAPON disc pulses via modulate in _update_weapon_disc.
		if b != _weapon_btn:
			var extra := 0.45 if b.name == "TouchPhoto" else 1.0 # P5
			b.modulate = Color(1, 1, 1, alpha * extra * (0.34 if dim else 1.0))
	_joy_radius = 68.0 * k

func _load_touch_prefs() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(TOUCH_CFG) == OK:
		touch_size_idx = clampi(int(cfg.get_value("touch", "size", 1)), 0, 2)
		touch_opacity_idx = clampi(int(cfg.get_value("touch", "opacity", 1)), 0, 2)
		touch_swapped = bool(cfg.get_value("touch", "swapped", false))

func _save_touch_prefs() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("touch", "size", touch_size_idx)
	cfg.set_value("touch", "opacity", touch_opacity_idx)
	cfg.set_value("touch", "swapped", touch_swapped)
	cfg.save(TOUCH_CFG)

## Settings-menu API (labels returned for the button text).
func cycle_touch_size() -> String:
	touch_size_idx = (touch_size_idx + 1) % SIZE_STEPS.size()
	_save_touch_prefs()
	_layout()
	return touch_size_label()

func cycle_touch_opacity() -> String:
	touch_opacity_idx = (touch_opacity_idx + 1) % OPACITY_STEPS.size()
	_save_touch_prefs()
	_layout()
	return touch_opacity_label()

func toggle_touch_swap() -> String:
	touch_swapped = not touch_swapped
	_save_touch_prefs()
	_reset_joy()
	_layout()
	return touch_swap_label()

func touch_size_label() -> String:
	return ["Small", "Normal", "Large"][touch_size_idx]

func touch_opacity_label() -> String:
	return ["Faint", "Normal", "Solid"][touch_opacity_idx]

func touch_swap_label() -> String:
	return "Swapped (left hand)" if touch_swapped else "Normal"

func _apply_visibility() -> void:
	for b in _foot_btns:
		# P5 contextual: ENTER disc retired; ctx discs by context.
		b.visible = _touch_enabled and not _in_vehicle \
			and b.name != "TouchEnterDoor" \
			and bool(_ctx.get(b.name, true))
	for b in _veh_btns:
		# Slice B: no GAS/BRAKE/EXIT discs during the enter/exit
		# clips -- they appeared before the hero was even seated.
		b.visible = _touch_enabled and _veh_state in [1, 2, 5, 6]
	for b in _combat_btns:
		b.visible = _touch_enabled and not _in_vehicle and _combat_context

## PROFESSIONAL WS-A: ProfessionalHUD combat-focus driver.
## Idempotent; relayout keeps every disc centre, only the
## non-essential discs change size/alpha (see _apply_touch_scale).
func set_combat_focus(on: bool) -> void:
	if on == _combat_focus:
		return
	_combat_focus = on
	_layout()
	_update_weapon_disc()
	_update_crouch_disc()
	_update_crawl_disc()
	queue_redraw()

func combat_focus() -> bool:
	return _combat_focus

## Crouch disc state sync: label + brightness follow the hero's real
## crouch state (sprint/jump/seated cancel it in HeroControllerV3).
func _update_crouch_disc() -> void:
	if _crouch_btn == null or _hero == null:
		return
	var on := bool(_hero.get("is_crouching"))
	_crouch_btn.text = "STAND" if on else "CROUCH"
	var oa: float = OPACITY_STEPS[touch_opacity_idx]
	# WS-A: combat focus fades CROUCH like the other non-essentials
	# (this 0.25 s sync must not undo the fade).
	if _combat_focus:
		_crouch_btn.modulate = Color(1.25, 1.15, 0.75, 0.45) if on \
			else Color(1, 1, 1, oa * 0.34)
	else:
		_crouch_btn.modulate = Color(1.25, 1.15, 0.75, 1.0) if on \
			else Color(1, 1, 1, oa)

## Crawl disc state sync: label + brightness follow the hero's
## real crawl state, same pattern as the crouch disc. Defensive:
## is_crawling may not exist yet (parallel workstream).
func _update_crawl_disc() -> void:
	if _crawl_btn == null or _hero == null:
		return
	var on := bool(_hero.get("is_crawling")) \
		if "is_crawling" in _hero else false
	_crawl_btn.text = "STAND" if on else "CRAWL"
	var oa: float = OPACITY_STEPS[touch_opacity_idx]
	if _combat_focus:
		_crawl_btn.modulate = Color(1.25, 1.15, 0.75, 0.45) if on \
			else Color(1, 1, 1, oa * 0.34)
	else:
		_crawl_btn.modulate = Color(1.25, 1.15, 0.75, 1.0) if on \
			else Color(1, 1, 1, oa)

## FIX WS-B: route a combat disc to the director's melee delegate.
func _melee_move(move: String) -> void:
	if _director == null or not is_instance_valid(_director):
		_director = get_tree().get_first_node_in_group("gameplay_director")
	if _director and _director.has_method("try_melee_move"):
		_director.call("try_melee_move", move)

## FIX WS-B: poll the contextual rule on the existing 0.25 s tick.
func _update_combat_context() -> void:
	if _director == null or not is_instance_valid(_director):
		_director = get_tree().get_first_node_in_group("gameplay_director")
	var ctx := false
	if _director:
		var melee = _director.get("melee")
		if melee and melee.has_method("contextual_visible"):
			ctx = bool(melee.call("contextual_visible"))
	# PROFESSIONAL WS-A: KICK/GRAB/BLOCK/DODGE never pop in while
	# aiming a gun (GRAB appeared mid-rifle-aim when a foe rushed
	# into melee range). Melee discs return when aim is released;
	# with fists/bat out there is no gun-aim, so they stay.
	if ctx and (touch_aim_held or (_director != null
			and _director.has_method("is_aiming_weapon")
			and bool(_director.call("is_aiming_weapon")))):
		ctx = false
	if ctx != _combat_context:
		_combat_context = ctx
		_apply_visibility()

## CLEAN-PRO P5 contextual disc visibility (0.25 s tick).
func _update_context() -> void:
	var wid := int(_crime_sys.get("current_weapon")) if _crime_sys else 0
	var gun := wid in [1, 2, 3, 5]
	var ride := false
	var ride_prompt := ""
	if _hero_state and _hero_state.has_method("get_nearest_interact_prompt"):
		ride_prompt = str(_hero_state.call("get_nearest_interact_prompt"))
		ride = ride_prompt != ""
	# Slice B: the disc says what will happen -- STEAL for an
	# occupied car (prompt said CARJACK, disc said RIDE), ENTER
	# for an empty car, RIDE for bike/boat.
	var enter_btn := get_node_or_null("TouchEnter") as Button
	if enter_btn:
		if ride_prompt.begins_with("CARJACK") or ride_prompt.begins_with("STEAL") \
				or ride_prompt.begins_with("Block"):
			enter_btn.text = "STEAL"
		elif ride_prompt.begins_with("Enter"):
			enter_btn.text = "ENTER"
		else:
			enter_btn.text = "RIDE"
	var talk := false
	# PHASE2 (U14): INTERACT disc hides during melee (was up over
	# fist fights, inviting Talk mid-combo).
	var melee_live := false
	if _director == null or not is_instance_valid(_director):
		_director = get_tree().get_first_node_in_group("gameplay_director")
	if _director != null:
		var melee_ref = _director.get("melee")
		if melee_ref != null and is_instance_valid(melee_ref) \
				and melee_ref.has_method("is_active") \
				and bool(melee_ref.call("is_active")):
			melee_live = true
	if _hero != null and _hero.global_position.distance_to(SHOP_POS) < 6.0:
		talk = true
	if melee_live:
		talk = false
	if not talk:
		if _director == null or not is_instance_valid(_director):
			_director = get_tree().get_first_node_in_group("gameplay_director")
		if not melee_live and _director and _director.has_method("nearest_ped"):
			talk = _director.call("nearest_ped", 4.2) != null
	var crawl := false
	if _hero != null:
		crawl = bool(_hero.get("is_crouching")) \
			or ("is_crawling" in _hero and bool(_hero.get("is_crawling")))
	var next := {"TouchAim": gun, "TouchReload": gun,
		"TouchEnter": ride, "TouchInteract": talk, "TouchCrawl": crawl}
	if next != _ctx:
		_ctx = next
		_apply_visibility()

func _send_rmb(pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_RIGHT
	ev.pressed = pressed
	Input.parse_input_event(ev)

func _send_key(keycode: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.pressed = true
	Input.parse_input_event(ev)
	var ev2 := InputEventKey.new()
	ev2.keycode = keycode
	ev2.pressed = false
	Input.parse_input_event(ev2)

func _process(delta: float) -> void:
	var in_veh := _hero_state != null \
		and int(_hero_state.get("state")) != 0 # HeroState.ON_FOOT
	var veh_st := int(_hero_state.get("state")) if _hero_state != null else 0
	if veh_st != _veh_state:
		_veh_state = veh_st
		_apply_visibility()
	if in_veh != _in_vehicle:
		_in_vehicle = in_veh
		_fire_held = false
		touch_fire_held = false
		touch_aim_held = false
		_steer_held = 0.0
		_gas_held = false
		_brake_held = false
		_drift_held = false
		if _in_vehicle:
			_reset_joy()
		_apply_visibility()
		queue_redraw()
	_shop_tick_t -= delta
	if _shop_tick_t <= 0.0:
		_shop_tick_t = 0.25
		_update_shop_bar()
		_update_weapon_disc()
		_update_context()
		_update_combat_context()
		_update_crouch_disc()
		_update_crawl_disc()
	if _fire_held and _crime_sys:
		_fire_t -= delta
		if _fire_t <= 0.0:
			_fire_t = 0.13
			_crime_sys.try_attack()
	if _in_vehicle:
		_push_vehicle_input()

func _active_vehicle() -> Node:
	if _hero_state == null:
		return null
	var st := int(_hero_state.get("state"))
	# HeroState: ON_FOOT 0, ON_BIKE 1, ON_CAR 2, ... scooter/boat later.
	if st == 1:
		return _bike
	if st == 2 and is_instance_valid(_hero_state.get("active_car")):
		return _hero_state.get("active_car")
	if st == 5 and is_instance_valid(_hero_state.get("scooter")):
		return _hero_state.get("scooter")
	if st == 6 and is_instance_valid(_hero_state.get("boat")):
		return _hero_state.get("boat")
	return null

func _push_vehicle_input() -> void:
	var v := _active_vehicle()
	if v == null:
		return
	if "touch_steer" in v:
		v.set("touch_steer", -_steer_held)
	if "touch_throttle" in v:
		v.set("touch_throttle",
			1.0 if _gas_held else (-1.0 if _brake_held else 0.0))
	if "touch_brake" in v:
		v.set("touch_brake", _brake_held)
	if "touch_handbrake" in v:
		v.set("touch_handbrake", _drift_held)

## P13 WS3: true when a screen position is on a touch disc. The
## hero's drag-look must not claim button touches as camera touches
## (holding AIM/FIRE froze drag-aim: measured yaw change 0.0).
func is_touch_button_at(pos: Vector2) -> bool:
	if not _touch_enabled:
		return false
	for b in _foot_btns + _veh_btns + _combat_btns:
		if b.is_visible_in_tree() and b.get_global_rect().has_point(pos):
			return true
	return false

## GUI touch bridge (START JOB check, 2026-12-15): regular GUI
## Buttons only respond to touch through touch->mouse emulation,
## and Godot emulation is a SINGLE stream — only the first finger
## down generates a mouse event. So any GUI tap made while another
## finger is held (joystick walking, AIM/FIRE held, GAS held) was
## dead: START JOB, Map, Pause, briefing and every sibling button
## ignored the second finger (measured in harness). Fix: listen to
## each Button's gui_input (the viewport still delivers the raw
## ScreenTouch there, respecting layers/covering panels) and, on
## release, emit pressed ourselves ONLY when no emulated-mouse
## press cycle handled this tap — single-finger taps keep the
## native path exactly once, second-finger taps now work too.
## Discs are excluded (direct hit-test above); shop-bar buttons
## are included (they are plain GUI buttons).
const _DISC_NAMES := ["TouchFire", "TouchRun", "TouchJump", "TouchAim",
	"TouchEnter", "TouchInteract", "TouchWeapon", "TouchReload",
	"TouchPhoto", "TouchEnterDoor", "TouchSteerLeft", "TouchSteerRight",
	"TouchGas", "TouchBrake", "TouchDrift", "TouchExit",
	"TouchKick", "TouchGrab", "TouchBlock", "TouchDodge", "TouchCrouch",
	"TouchCrawl"]

func _install_gui_touch_bridge() -> void:
	if not _touch_enabled:
		return
	get_tree().node_added.connect(_on_bridge_node_added)
	for b in get_tree().root.find_children("*", "BaseButton", true, false):
		_bridge_button(b as BaseButton)

func _on_bridge_node_added(node: Node) -> void:
	if node is BaseButton:
		_bridge_button(node as BaseButton)

func _bridge_button(b: BaseButton) -> void:
	if b == null or b.has_meta("touch_bridge") or b.name in _DISC_NAMES:
		return
	b.set_meta("touch_bridge", true)
	b.gui_input.connect(_on_bridged_gui_input.bind(b))

func _on_bridged_gui_input(event: InputEvent, b: BaseButton) -> void:
	if b.disabled:
		return
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		# Native emulation is handling this tap; remember when, so
		# the matching ScreenTouch release does not fire it again.
		b.set_meta("touch_bridge_mouse_ms", Time.get_ticks_msec())
	elif event is InputEventScreenTouch:
		if event.pressed:
			b.set_meta("touch_bridge_touch_idx", event.index)
			# PROF16 wsB: touch->mouse emulation only ever fires
			# for the FIRST finger down. A lone-finger tap is
			# therefore always handled natively and the bridge
			# must not fire at all (measured double-fire: GPS
			# expanded then instantly folded). Only a tap made
			# while another finger is held needs the bridge.
			b.set_meta("touch_bridge_peak",
				maxi(_active_touches.size(), 1))
		else:
			var idx := int(b.get_meta("touch_bridge_touch_idx", -999))
			b.set_meta("touch_bridge_touch_idx", -999)
			if idx != event.index:
				return
			# gui_input event positions are LOCAL to the control.
			if not Rect2(Vector2.ZERO, b.size).has_point(event.position):
				return
			# PROF16 wsB: the emulated-mouse press can arrive AFTER
			# this ScreenTouch release (measured: GPS toggle fired
			# twice per tap, expanding then instantly folding; Map/
			# Pause would open+close). Defer the bridge fire 180 ms
			# and skip it if a native mouse press landed meanwhile;
			# genuine second-finger taps still fire, 180 ms later.
			if int(b.get_meta("touch_bridge_peak", 1)) < 2:
				return # lone finger: native emulation owns this tap
			var mouse_ms0 := int(b.get_meta(
				"touch_bridge_mouse_ms", -100000))
			if Time.get_ticks_msec() - mouse_ms0 < 2000:
				return # emulated mouse already pressed this button
			get_tree().create_timer(0.18).timeout.connect(
				_bridge_deferred_fire.bind(b, mouse_ms0))

## PROF16 wsB: see _on_bridged_gui_input deferral note.
func _bridge_deferred_fire(b: BaseButton, mouse_ms0: int) -> void:
	if not is_instance_valid(b) or b.disabled \
			or not b.is_visible_in_tree():
		return
	var mouse_ms := int(b.get_meta("touch_bridge_mouse_ms", -100000))
	if mouse_ms != mouse_ms0 \
			and Time.get_ticks_msec() - mouse_ms < 2000:
		return # native emulated-mouse path handled this tap
	b.button_down.emit()
	b.pressed.emit()
	b.button_up.emit()

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_active_touches[event.index] = true
		else:
			_active_touches.erase(event.index)
	if not _touch_enabled:
		return
	# INTEGRATION FIX: discs hit-test in _input, so a hidden touch
	# layer (menu / cinematic intro) must not claim taps meant for
	# overlay buttons (SKIP over FIRE fired the pistol at spawn).
	if not is_visible_in_tree():
		return
	# P13 WS3 multitouch discs (see header note in apply script):
	# direct ScreenTouch hit-test so FIRE works while AIM is held.
	if event is InputEventScreenTouch:
		if event.pressed:
			for b in _foot_btns + _veh_btns + _combat_btns:
				if b.is_visible_in_tree() and b.get_global_rect().has_point(event.position):
					_disc_touches[event.index] = b
					b.button_down.emit()
					b.pressed.emit()
					get_viewport().set_input_as_handled()
					return
		elif _disc_touches.has(event.index):
			var b2: Button = _disc_touches[event.index]
			_disc_touches.erase(event.index)
			if is_instance_valid(b2):
				b2.button_up.emit()
			get_viewport().set_input_as_handled()
			return
	if not visible or _in_vehicle:
		return
	_joy_center = _joy_home()
	if event is InputEventScreenTouch:
		if event.pressed:
			if _joy_touch_idx == -1 and event.position.distance_to(_joy_center) <= _joy_radius * 1.8:
				_joy_touch_idx = event.index
				_update_joy(event.position)
				get_viewport().set_input_as_handled()
		elif event.index == _joy_touch_idx:
			_reset_joy()
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and event.index == _joy_touch_idx:
		_update_joy(event.position)
		get_viewport().set_input_as_handled()

func _update_joy(pos: Vector2) -> void:
	var diff := pos - _joy_center
	if diff.length() > _joy_radius:
		diff = diff.normalized() * _joy_radius
	_joy_knob = diff
	_joy_vec = diff / _joy_radius
	_push_joy()
	queue_redraw()

func _reset_joy() -> void:
	_joy_touch_idx = -1
	_joy_knob = Vector2.ZERO
	_joy_vec = Vector2.ZERO
	_push_joy()
	queue_redraw()

func _push_joy() -> void:
	if _hero:
		_hero.touch_move_input = _joy_vec

func _draw() -> void:
	if _in_vehicle or not _touch_enabled:
		return
	_joy_center = _joy_home()
	var oa: float = OPACITY_STEPS[touch_opacity_idx]
	if _combat_focus:
		oa *= 0.45 # WS-A: joystick yields while aiming/firing
	# PROF16 wsB: lighter joystick furniture, same centre/radius.
	# PROF17 wsB: joystick furniture one step quieter again,
	# same centre/radius/knob travel.
	draw_circle(_joy_center, _joy_radius, Color(0.08, 0.10, 0.14, 0.08 * oa))
	draw_arc(_joy_center, _joy_radius, 0.0, TAU, 40,
		Color(1, 1, 1, 0.15 * oa), 2.0, true)
	draw_arc(_joy_center, _joy_radius * 0.62, 0.0, TAU, 32,
		Color(1, 1, 1, 0.07), 1.5, true)
	draw_circle(_joy_center + _joy_knob, 27.0 * SIZE_STEPS[touch_size_idx],
		Color(1, 1, 1, 0.17 * oa))
	draw_arc(_joy_center + _joy_knob, 27.0, 0.0, TAU, 32,
		Color(1, 1, 1, 0.36), 2.0, true)
