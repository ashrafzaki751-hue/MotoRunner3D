extends Node
## Program 4 Phase G — quality settings (Low / Medium / High).
##
## Group "settings" so the pause menu (GameFlowUI, not owned here) can
## call apply_quality(level) / cycle_quality() without a hard reference:
##   get_tree().get_first_node_in_group("settings").apply_quality(0)
## Levels: 0=Low, 1=Medium (4 GB fallback), 2=High (modern-phone
## baseline). P13 (Ashraf 2026-12-14): weak Android dropped — target
## Android 10+ (API 29), 64-bit ARM, Vulkan GPU, 4 GB RAM minimum /
## 6 GB+ recommended, Android 12+ optimal. First run on Android/iOS
## therefore defaults to HIGH with auto-quality ON (sustained low FPS
## steps down to Medium, the 4 GB fallback). Desktop first run stays
## Medium (Ashraf's HD 620 test machine). Glow is High-tier only and
## subtle (CityWorldAtmosphereSystem owns glow/cascades/vignette);
## Medium/Low keep glow OFF. Phase 6 WS-A final tiers: Low keeps
## cheap shadows (70 m/512 atlas, single cascade) instead of none --
## unshadowed daylight read as flat/cartoon; High gets MSAA 2x,
## Medium FXAA at 0.85 scale, Low no AA at 0.65 scale.

signal quality_changed(level: int)

const LEVELS := [
	{"name": "", "name_en": "Low", "scale": 0.65, "shadows": true,
		"shadow_dist": 70.0, "shadow_atlas": 512, "view_dist": 700.0,
		"msaa": 0, "fxaa": false,
		"traffic": 6, "peds": 12, "dressing_range": 0.55, "dressing_density": 0.45,
		"living": 0},
	{"name": "", "name_en": "Medium", "scale": 0.85, "shadows": true,
		"shadow_dist": 120.0, "shadow_atlas": 1024, "view_dist": 1000.0,
		"msaa": 0, "fxaa": true,
		"traffic": 12, "peds": 30, "dressing_range": 1.0, "dressing_density": 1.0,
		"living": 1},
	{"name": "", "name_en": "High", "scale": 1.0, "shadows": true,
		"shadow_dist": 190.0, "shadow_atlas": 2048, "view_dist": 1500.0,
		"msaa": 1, "fxaa": false,
		"traffic": 14, "peds": 30, # Phase 2: pool MAX 30 (was 34, clamped)
		 "dressing_range": 1.25, "dressing_density": 1.0,
		"living": 2},
]
const SAVE_PATH := "user://motorunner_quality.cfg"

var current_level: int = 1
# P10-2C auto quality: FPS-driven tier switch with hysteresis.
# Default ON only on Android/iOS (unknown phone GPUs); desktop keeps
# the player's chosen tier so Ashraf's HD 620 baseline never shifts
# under him. Manual apply_quality() turns auto OFF (player wins).
var auto_enabled: bool = false
var _auto_grace_t: float = 6.0   # ignore boot/streaming hitches
var _auto_eval_t: float = 0.0
var _auto_frame_ms_ema: float = 16.7
var _auto_low_evals: int = 0
var _auto_high_evals: int = 0
var _auto_cooldown_t: float = 0.0
const AUTO_DOWN_FPS := 24.0  # sustained below -> step down (Phase 6: 20 left players suffering)
const AUTO_UP_FPS := 52.0    # sustained above -> step up (hysteresis gap)
const AUTO_EVAL_S := 2.0
const AUTO_DOWN_EVALS := 3   # 6 s of low FPS before dropping
const AUTO_UP_EVALS := 6     # 12 s of headroom before raising
const AUTO_COOLDOWN_S := 25.0
var _sun: DirectionalLight3D = null
var _hero: Node3D = null
var _traffic: Node = null
var _peds: Node = null
var _ready_done := false

func setup(sun: DirectionalLight3D, hero: Node3D, traffic: Node, peds: Node) -> void:
	_sun = sun
	_hero = hero
	_traffic = traffic
	_peds = peds
	add_to_group("settings")
	Localization.ensure_loaded() # Program 7: EN default / saved choice
	current_level = _load_or_detect()
	auto_enabled = _load_auto()
	_ready_done = true
	apply_quality(current_level, false)
	print("[Settings] quality=", current_level, " (", quality_name_en(),
		") auto=", auto_enabled, " os=", OS.get_name(),
		" renderer=", RenderingServer.get_current_rendering_method())

## Quality name in the active language (EN primary, Program 7).
func quality_name() -> String:
	return Localization.t(str(LEVELS[current_level]["name_en"]),
		str(LEVELS[current_level]["name"]))

## Program 7 language access for menus that hold the settings node.
func language() -> String:
	return Localization.lang

func set_language(l: String) -> void:
	Localization.set_lang(l, get_tree())

func cycle_language() -> String:
	return Localization.toggle(get_tree())

func quality_name_en() -> String:
	return str(LEVELS[current_level]["name_en"])

func cycle_quality() -> int:
	apply_quality((current_level + 1) % LEVELS.size())
	return current_level

## Public API for pause menu / touch button / F9.
func apply_quality(level: int, persist: bool = true) -> void:
	if persist and auto_enabled:
		auto_enabled = false # explicit player choice wins over auto
		print("[Settings] auto quality OFF (manual choice)")
	current_level = clampi(level, 0, LEVELS.size() - 1)
	var q: Dictionary = LEVELS[current_level]
	var vp := get_viewport()
	if vp:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = float(q["scale"])
		# Phase 6 WS-A AA per tier (Forward Mobile: MSAA 2x High,
		# FXAA Medium; Compatibility desktop ignores FXAA).
		vp.msaa_3d = int(q.get("msaa", 0)) as Viewport.MSAA
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA \
			if bool(q.get("fxaa", false)) else Viewport.SCREEN_SPACE_AA_DISABLED
	if _sun:
		_sun.shadow_enabled = bool(q["shadows"])
		if bool(q["shadows"]):
			_sun.directional_shadow_max_distance = float(q["shadow_dist"])
	RenderingServer.directional_shadow_atlas_set_size(int(q["shadow_atlas"]), false)
	if _hero and _hero.get("camera") is Camera3D:
		(_hero.get("camera") as Camera3D).far = float(q["view_dist"])
	# Density caps via the managers' existing exported targets.
	# Traffic: target_active_cars caps the FPS-adaptive promotion;
	# clamp the live target too so Low sheds cars immediately.
	if _traffic:
		_traffic.set("target_active_cars", int(q["traffic"]))
		var live = _traffic.get("_active_target")
		if live != null and int(live) > int(q["traffic"]):
			_traffic.set("_active_target", int(q["traffic"]))
	if _peds and _peds.has_method("set_active_target"):
		# Only shrink eagerly; growing is left to the manager's own
		# spawn cadence by setting the exported target (set_active_target
		# spawns synchronously, which would hitch on a quality raise).
		var cur := int(_peds.get("active_ped_target"))
		if int(q["peds"]) < cur:
			_peds.call("set_active_target", int(q["peds"]))
		else:
			_peds.set("active_ped_target", int(q["peds"]))
	# Program 6: dressing LOD/density for vegetation/building/street
	# detail. New cells build at the density; live detail batches are
	# re-ranged immediately from their stored base range.
	# Program 6 Phase 10: living-people budget (aware peds / speech
	# bubbles / phone-bag props / behavior rate) scales with tier.
	if _peds and _peds.has_method("set_living_quality"):
		_peds.call("set_living_quality", int(q.get("living", 1)))
	CityCellBuilder.set_dressing_quality(float(q["dressing_range"]), float(q["dressing_density"]))
	# P13 integration: fleet material finish follows the tier
	# (High = clearcoat/anisotropic/long ranges; Medium = fallback).
	# Newly built vehicles pick it up; material cache is keyed by tier.
	VehicleFleetRegistry.quality_level = current_level
	_rerange_dressing_batches()
	if persist:
		_save()
	quality_changed.emit(current_level)
	print("[Settings] applied ", quality_name_en(), " scale=", q["scale"],
		" shadows=", q["shadows"], " shadow_dist=", q["shadow_dist"],
		" atlas=", q["shadow_atlas"], " msaa=", q.get("msaa", 0),
		" fxaa=", q.get("fxaa", false), " view=", q["view_dist"],
		" traffic<=", q["traffic"], " peds<=", q["peds"])

func _load_or_detect() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		return clampi(int(cfg.get_value("quality", "level", 1)), 0, 2)
	# P13 first run: modern phones (Android 10+/Vulkan target) start
	# High; auto-quality steps down if the GPU cannot hold it.
	# Desktop stays Medium for the HD 620-class test machine.
	if OS.has_feature("android") or OS.has_feature("ios"):
		return 2
	return 1

func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("quality", "level", current_level)
	cfg.set_value("quality", "auto", auto_enabled)
	cfg.save(SAVE_PATH)

func _load_auto() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK and cfg.has_section_key("quality", "auto"):
		return bool(cfg.get_value("quality", "auto", false))
	return OS.has_feature("android") or OS.has_feature("ios")

## Public API for the settings menu.
func set_auto_quality(on: bool) -> void:
	auto_enabled = on
	_auto_grace_t = 3.0
	_auto_low_evals = 0
	_auto_high_evals = 0
	_auto_cooldown_t = 0.0
	_save()
	print("[Settings] auto quality ", "ON" if on else "OFF",
		" (tier ", quality_name_en(), ")")

## One auto-quality evaluation at a measured FPS. Split out of
## _process so harnesses can feed synthetic FPS deterministically.
## Returns the new level if it switched, else -1.
func auto_evaluate(fps: float) -> int:
	if not auto_enabled or _auto_cooldown_t > 0.0:
		return -1
	if fps < AUTO_DOWN_FPS and current_level > 0:
		_auto_low_evals += 1
		_auto_high_evals = 0
		if _auto_low_evals >= AUTO_DOWN_EVALS:
			_auto_low_evals = 0
			_auto_cooldown_t = AUTO_COOLDOWN_S
			var lvl := current_level - 1
			_apply_auto(lvl, fps)
			return lvl
	elif fps > AUTO_UP_FPS and current_level < LEVELS.size() - 1:
		_auto_high_evals += 1
		_auto_low_evals = 0
		if _auto_high_evals >= AUTO_UP_EVALS:
			_auto_high_evals = 0
			_auto_cooldown_t = AUTO_COOLDOWN_S
			var lvl2 := current_level + 1
			_apply_auto(lvl2, fps)
			return lvl2
	else:
		_auto_low_evals = 0
		_auto_high_evals = 0
	return -1

func _apply_auto(level: int, fps: float) -> void:
	# Bypass the manual-choice auto-off in apply_quality.
	var was := auto_enabled
	apply_quality(level, false)
	auto_enabled = was
	_save()
	print("[Settings] AUTO quality -> ", quality_name_en(),
		" at ", snappedf(fps, 0.1), " fps")

func _process(delta: float) -> void:
	# Guard: if a tier ever disables shadows, it must win over any
	# atmosphere write. (Phase 6: all tiers keep shadows.)
	if _sun and not bool(LEVELS[current_level]["shadows"]) and _sun.shadow_enabled:
		_sun.shadow_enabled = false
	if not auto_enabled or delta <= 0.0:
		return
	# Real frame time (not physics delta): EMA over rendered frames.
	var frame_ms := delta * 1000.0
	_auto_frame_ms_ema = lerpf(_auto_frame_ms_ema, frame_ms, 0.05)
	if _auto_grace_t > 0.0:
		_auto_grace_t -= delta
		return
	_auto_cooldown_t = maxf(_auto_cooldown_t - delta, 0.0)
	_auto_eval_t -= delta
	if _auto_eval_t <= 0.0:
		_auto_eval_t = AUTO_EVAL_S
		auto_evaluate(1000.0 / maxf(_auto_frame_ms_ema, 0.1))

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_F9:
		cycle_quality()
		get_viewport().set_input_as_handled()


## Re-range live city detail batches (Batch_*/Dressing_*/Row_*) from
## their p6_vis_base meta. One walk on quality change only.
func _rerange_dressing_batches() -> void:
	var stack: Array[Node] = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D and n.has_meta("p6_vis_base"):
			var mi := n as MeshInstance3D
			mi.visibility_range_end = float(mi.get_meta("p6_vis_base")) * CityCellBuilder.dressing_vis_scale(String(mi.name))
