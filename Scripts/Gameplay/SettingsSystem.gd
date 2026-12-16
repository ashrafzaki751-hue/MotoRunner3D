extends Node
## Program 4 Phase G — quality settings (Low / Medium / High).
##
## Group "settings" so the pause menu (GameFlowUI, not owned here) can
## call apply_quality(level) / cycle_quality() without a hard reference:
##   get_tree().get_first_node_in_group("settings").apply_quality(0)
## Levels: 0=Low, 1=Medium (4 GB fallback), 2=High (modern-phone
## baseline). P13 (Ashraf 2026-12-14): weak Android dropped — target
## Android 10+ (API 29), 64-bit ARM, Vulkan GPU, 4 GB RAM minimum /
## 6 GB+ recommended, Android 12+ optimal. Phase 6 WS-A final tiers:
## Low keeps cheap shadows (70 m/512 atlas, single cascade) instead of
## none -- unshadowed daylight read as flat/cartoon; High gets MSAA 2x,
## Medium FXAA at 0.85 scale, Low no AA at 0.65 scale.
##
## Perf WS-A (2026-12-16, Ashraf: heavy lag on Windows HD620-class
## iGPU): first run / auto mode now classifies the actual GPU
## (adapter name/vendor/type + OS). Integrated/unknown desktop GPUs
## NEVER default to High (MSAA 2x / 2048 atlas / 190 m shadows):
## they start Medium with auto-quality ON and a dynamic-resolution
## trim already applied on weak iGPUs, and auto may not raise them
## past Medium. High is the default only on a recognised strong
## discrete/Apple-silicon GPU or a modern phone GPU (Adreno 640+,
## Mali-G76+/G710+, Xclipse, Apple A15+). A saved MANUAL choice is
## respected exactly (even High on an iGPU; a legacy save with
## auto=false could only have been written by a manual choice, so
## it is respected too). A legacy save with auto on/absent has no
## proven manual level — auto-quality itself wrote that level — so
## it is capped to the GPU class and a stale saved High can no
## longer pin an HD620 to High forever.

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
# Auto quality: FPS-driven tier switch with hysteresis. Perf WS-A:
# ON by default on every platform first run (desktop included — the
# HD620 baseline must protect itself); a manual apply_quality()
# turns it OFF (player wins) and is saved as a manual choice.
var auto_enabled: bool = false
## Dynamic-resolution trim on top of the tier scale (1.0 = tier
## scale). Auto-quality trims this FIRST (cheap, no asset/density
## change, no tree walk) and only drops a tier if FPS stays low.
var dyn_scale_factor: float = 1.0
var _manual_choice: bool = false
var _auto_cap: int = 1 # highest tier auto may select on this GPU
var _gpu_reason: String = "unclassified"
var _auto_grace_t: float = 3.5   # ignore boot/streaming hitches
var _auto_eval_t: float = 0.0
var _auto_frame_ms_ema: float = 16.7
var _auto_low_t: float = 0.0     # seconds sustained below DOWN fps
var _auto_trim_t: float = 0.0    # seconds since last dyn trim
var _auto_high_t: float = 0.0    # seconds sustained with headroom
var _auto_cooldown_down_t: float = 0.0
var _auto_cooldown_up_t: float = 0.0
var _auto_since_change_t: float = 99.0
const AUTO_DOWN_FPS := 28.0   # sustained below -> trim, then tier down
const AUTO_SEVERE_FPS := 18.0 # below -> immediate tier drop
const AUTO_CRITICAL_FPS := 12.5 # below -> drop two tiers from High
const AUTO_RESTORE_FPS := 50.0  # above -> restore dyn scale slowly
const AUTO_UP_FPS := 55.0     # sustained above -> tier up (hysteresis)
const AUTO_EVAL_S := 0.5
const AUTO_TRIM_EVERY_S := 0.75  # first dyn trim <1 s into a slump
const AUTO_TIER_DOWN_S := 2.5    # still <28 after trims -> tier down
const AUTO_RESTORE_EVERY_S := 4.0
const AUTO_TIER_UP_S := 10.0     # raising stays slow
const AUTO_COOLDOWN_DOWN_S := 5.0
const AUTO_COOLDOWN_UP_S := 20.0
const DYN_MIN := 0.70
const DYN_STEP_DOWN := 0.10
const DYN_STEP_UP := 0.07
const SCALE_FLOOR := 0.50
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
	_load_state()
	_ready_done = true
	apply_quality(current_level, false)
	print("[Settings] quality=", current_level, " (", quality_name_en(),
		") auto=", auto_enabled, " cap=", _auto_cap,
		" dyn=", snappedf(dyn_scale_factor, 0.01),
		" gpu=", RenderingServer.get_video_adapter_name(),
		" type=", RenderingServer.get_video_adapter_type(),
		" class=", _gpu_reason, " os=", OS.get_name(),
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

## Effective 3D render scale: tier scale x dynamic trim.
func effective_scale() -> float:
	return maxf(float(LEVELS[current_level]["scale"]) * dyn_scale_factor,
		SCALE_FLOOR)

func _apply_scale() -> void:
	var vp := get_viewport()
	if vp:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = effective_scale()

## Public API for pause menu / touch button / F9.
## persist=true is an explicit player choice: it wins over auto,
## resets the dynamic trim, and is saved as MANUAL so later boots
## respect it even on a weak GPU. persist=false (boot / auto) keeps
## the dyn trim and manual/auto flags the caller arranged.
func apply_quality(level: int, persist: bool = true) -> void:
	if persist:
		if auto_enabled:
			print("[Settings] auto quality OFF (manual choice)")
		auto_enabled = false
		_manual_choice = true
		dyn_scale_factor = 1.0
		_auto_low_t = 0.0
		_auto_high_t = 0.0
	current_level = clampi(level, 0, LEVELS.size() - 1)
	var q: Dictionary = LEVELS[current_level]
	var vp := get_viewport()
	if vp:
		_apply_scale()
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
	print("[Settings] applied ", quality_name_en(),
		" scale=", snappedf(effective_scale(), 0.01),
		" dyn=", snappedf(dyn_scale_factor, 0.01),
		" shadows=", q["shadows"], " shadow_dist=", q["shadow_dist"],
		" atlas=", q["shadow_atlas"], " msaa=", q.get("msaa", 0),
		" fxaa=", q.get("fxaa", false), " view=", q["view_dist"],
		" traffic<=", q["traffic"], " peds<=", q["peds"])

# --- GPU classification (pure/static so harnesses can table-test it) ---

## First integer appearing after `token` in `s`, or -1.
static func _num_after(s: String, token: String) -> int:
	var i := s.find(token)
	if i < 0:
		return -1
	i += token.length()
	# Skip short decoration between token and number, e.g.
	# "Adreno (TM) 740", "Arc(TM) A770", "GTX 1050".
	var scan_end := mini(i + 12, s.length())
	while i < scan_end and not s[i].is_valid_int():
		i += 1
	if i >= scan_end:
		return -1
	var j := i
	while j < s.length() and s[j].is_valid_int():
		j += 1
	if j == i:
		return -1
	return int(s.substr(i, j - i))

## Classify a GPU into {level, cap, dyn, reason}: the first-run /
## auto-mode default tier, the highest tier auto may raise to, and
## the starting dynamic-resolution trim. adapter_type follows
## RenderingDevice.DeviceType (0 other, 1 integrated, 2 discrete,
## 3 virtual, 4 CPU). Conservative by design: anything unrecognised
## starts Medium; only a recognised strong GPU starts High.
static func classify_gpu(os_name: String, adapter_name: String,
		vendor: String, adapter_type: int) -> Dictionary:
	var s := (vendor + " " + adapter_name).to_lower()
	var mobile := os_name == "Android" or os_name == "iOS"
	# Software / virtual rasterisers (llvmpipe test rigs, VMs).
	if adapter_type == 3 or adapter_type == 4 or s.contains("llvmpipe") \
			or s.contains("swiftshader") or s.contains("software") \
			or s.contains("microsoft basic") or s.contains("virtualbox") \
			or s.contains("vmware"):
		return {"level": 0, "cap": 1, "dyn": 0.85, "reason": "software/virtual GPU"}
	if mobile:
		var apple := _num_after(s, "apple a")
		if apple > 0: # iPhone/iPad SoC GPU
			if apple >= 15:
				return {"level": 2, "cap": 2, "dyn": 1.0, "reason": "Apple A15+"}
			if apple >= 13:
				return {"level": 1, "cap": 2, "dyn": 1.0, "reason": "Apple A13/A14"}
			return {"level": 1, "cap": 1, "dyn": 0.88, "reason": "Apple A12 or older"}
		if s.contains("xclipse") or s.contains("immortalis"):
			return {"level": 2, "cap": 2, "dyn": 1.0, "reason": "Xclipse/Immortalis"}
		var adreno := _num_after(s, "adreno")
		if adreno > 0:
			if adreno >= 640:
				return {"level": 2, "cap": 2, "dyn": 1.0, "reason": "Adreno 640+"}
			if adreno >= 619:
				return {"level": 1, "cap": 2, "dyn": 1.0, "reason": "Adreno 619-639"}
			if adreno >= 540:
				return {"level": 1, "cap": 1, "dyn": 0.88, "reason": "Adreno 540-618"}
			return {"level": 0, "cap": 1, "dyn": 0.9, "reason": "Adreno <=530"}
		var mali := _num_after(s, "mali-g")
		if mali > 0:
			if mali >= 710 or (mali >= 76 and mali < 100):
				return {"level": 2, "cap": 2, "dyn": 1.0, "reason": "Mali-G76+/G710+"}
			if mali >= 610 and mali < 700:
				return {"level": 1, "cap": 2, "dyn": 0.95, "reason": "Mali-G610/G615"}
			if mali >= 68 and mali < 100:
				return {"level": 1, "cap": 2, "dyn": 1.0, "reason": "Mali-G68/G72"}
			if mali >= 57 and mali < 100:
				return {"level": 1, "cap": 1, "dyn": 0.95, "reason": "Mali-G57"}
			return {"level": 1, "cap": 1, "dyn": 0.85, "reason": "Mali-G52 or weaker"}
		if s.contains("mali-t") or s.contains("mali-4"):
			return {"level": 0, "cap": 1, "dyn": 0.9, "reason": "Mali-T legacy"}
		if s.contains("powervr"):
			return {"level": 1, "cap": 1, "dyn": 0.88, "reason": "PowerVR unknown"}
		# Unknown phone GPU: Medium, auto may prove High.
		return {"level": 1, "cap": 2, "dyn": 0.95, "reason": "unknown mobile GPU"}
	# Desktop.
	if s.contains("apple m1") or s.contains("apple m2") \
			or s.contains("apple m3") or s.contains("apple m4"):
		return {"level": 2, "cap": 2, "dyn": 1.0, "reason": "Apple silicon"}
	if s.contains("intel"):
		if s.contains("arc") and (s.contains("a7") or s.contains("a5") \
				or s.contains("b5") or s.contains("b7")):
			return {"level": 2, "cap": 2, "dyn": 1.0, "reason": "Intel Arc A5/A7+"}
		if s.contains("arc"):
			return {"level": 1, "cap": 2, "dyn": 1.0, "reason": "Intel Arc A3"}
		if s.contains("iris"):
			return {"level": 1, "cap": 1, "dyn": 0.95, "reason": "Intel Iris Xe/Plus iGPU"}
		# HD/UHD Graphics 4xx-7xx (HD620 class): the lag report.
		return {"level": 1, "cap": 1, "dyn": 0.85, "reason": "Intel HD/UHD iGPU"}
	if s.contains("nvidia") or s.contains("geforce") or s.contains("rtx") \
			or s.contains("gtx"):
		if s.contains("rtx"):
			return {"level": 2, "cap": 2, "dyn": 1.0, "reason": "NVIDIA RTX"}
		var gtx := _num_after(s, "gtx")
		if gtx >= 1060 or (gtx >= 1650 and gtx < 2000):
			return {"level": 2, "cap": 2, "dyn": 1.0, "reason": "NVIDIA GTX 1060+"}
		if gtx > 0:
			return {"level": 1, "cap": 2, "dyn": 0.95, "reason": "NVIDIA GTX <=1050"}
		return {"level": 1, "cap": 1, "dyn": 0.9, "reason": "NVIDIA GT/MX entry"}
	if s.contains("amd") or s.contains("radeon"):
		if s.contains("780m") or s.contains("680m"):
			return {"level": 1, "cap": 2, "dyn": 1.0, "reason": "AMD 680M/780M iGPU"}
		var rx := _num_after(s, "rx")
		if rx >= 560:
			return {"level": 2, "cap": 2, "dyn": 1.0, "reason": "AMD RX 560+"}
		if rx > 0:
			return {"level": 1, "cap": 2, "dyn": 0.95, "reason": "AMD RX entry"}
		# Vega / "Radeon Graphics" APUs.
		return {"level": 1, "cap": 1, "dyn": 0.9, "reason": "AMD APU iGPU"}
	if adapter_type == 2:
		return {"level": 1, "cap": 2, "dyn": 0.95, "reason": "unknown discrete GPU"}
	if adapter_type == 1:
		return {"level": 1, "cap": 1, "dyn": 0.9, "reason": "unknown integrated GPU"}
	if adapter_name.strip_edges() == "":
		return {"level": 1, "cap": 1, "dyn": 0.9, "reason": "no adapter name"}
	return {"level": 1, "cap": 2, "dyn": 0.95, "reason": "unknown desktop GPU"}

func _classify_this_gpu() -> Dictionary:
	return classify_gpu(OS.get_name(),
		RenderingServer.get_video_adapter_name(),
		RenderingServer.get_video_adapter_vendor(),
		int(RenderingServer.get_video_adapter_type()))

## Load saved state, or detect. Sets current_level / auto_enabled /
## _manual_choice / _auto_cap / dyn_scale_factor.
func _load_state() -> void:
	var cls := _classify_this_gpu()
	_auto_cap = int(cls["cap"])
	_gpu_reason = str(cls["reason"])
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK or not cfg.has_section_key("quality", "level"):
		# First run: GPU-class default, auto ON everywhere.
		current_level = int(cls["level"])
		dyn_scale_factor = float(cls["dyn"])
		auto_enabled = true
		_manual_choice = false
		return
	var saved := clampi(int(cfg.get_value("quality", "level", 1)), 0, 2)
	var has_manual := cfg.has_section_key("quality", "manual")
	var manual := bool(cfg.get_value("quality", "manual", false))
	var has_auto := cfg.has_section_key("quality", "auto")
	var saved_auto := bool(cfg.get_value("quality", "auto", false))
	if (has_manual and manual and not saved_auto) \
			or (not has_manual and has_auto and not saved_auto):
		# Second arm: legacy save with auto OFF. In old builds only a
		# manual apply_quality() or set_auto(false) wrote auto=false,
		# so that level is a player choice too.
		# Explicit player choice: respect it exactly, even High on
		# an iGPU. Auto stays off until the player re-enables it.
		current_level = saved
		auto_enabled = false
		_manual_choice = true
		dyn_scale_factor = 1.0
		return
	# Auto mode, or a legacy save whose level may have been written
	# by auto-quality itself: cap to this GPU's class so an HD620
	# can never boot pinned at High/MSAA/2048/190 m.
	current_level = mini(saved, _auto_cap)
	auto_enabled = true # auto mode, or legacy with no auto key
	_manual_choice = manual
	dyn_scale_factor = float(cls["dyn"]) if current_level >= int(cls["level"]) else 1.0

func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("quality", "level", current_level)
	cfg.set_value("quality", "auto", auto_enabled)
	cfg.set_value("quality", "manual", _manual_choice)
	cfg.save(SAVE_PATH)

## Public API for the settings menu.
func set_auto_quality(on: bool) -> void:
	auto_enabled = on
	_auto_grace_t = 1.5
	_auto_low_t = 0.0
	_auto_trim_t = 0.0
	_auto_high_t = 0.0
	_auto_cooldown_down_t = 0.0
	_auto_cooldown_up_t = 0.0
	if not on:
		# Player accepts the current tier as their pinned choice.
		_manual_choice = true
		dyn_scale_factor = 1.0
		_apply_scale()
	_save()
	print("[Settings] auto quality ", "ON" if on else "OFF",
		" (tier ", quality_name_en(), ")")

## One auto-quality evaluation at a measured FPS over `dt` seconds.
## Split out of _process so harnesses can feed synthetic FPS
## deterministically. Returns the new level if the TIER switched,
## else -1 (dynamic-scale trims return -1; see dyn_scale_factor).
## Order of defence: dyn-resolution trim first (<1 s), tier drop at
## 2.5 s sustained <28, immediate tier drop below 18 (two tiers
## below 12.5 from High). Recovery is deliberately slow: dyn scale
## restores a step per 4 s above 50, tier raises after 10 s >55.
func auto_evaluate(fps: float, dt: float = AUTO_EVAL_S) -> int:
	if not auto_enabled:
		return -1
	dt = clampf(dt, 0.0, 2.0)
	_auto_cooldown_down_t = maxf(_auto_cooldown_down_t - dt, 0.0)
	_auto_cooldown_up_t = maxf(_auto_cooldown_up_t - dt, 0.0)
	_auto_since_change_t += dt
	if fps < AUTO_SEVERE_FPS:
		_auto_high_t = 0.0
		# Immediate drop, but not twice for the same hitch: a second
		# severe drop needs 1 s since the last change (critical FPS
		# bypasses — the game is unplayable, act now).
		if _auto_since_change_t < 1.0 and fps >= AUTO_CRITICAL_FPS:
			return -1
		_auto_low_t = 0.0
		_auto_trim_t = 0.0
		if current_level > 0:
			var steps := 2 if fps < AUTO_CRITICAL_FPS and current_level == 2 else 1
			var lvl := maxi(current_level - steps, 0)
			dyn_scale_factor = 0.80 if fps < AUTO_CRITICAL_FPS else 0.88
			_auto_cooldown_down_t = AUTO_COOLDOWN_DOWN_S
			_apply_auto(lvl, fps)
			return lvl
		if dyn_scale_factor > DYN_MIN:
			dyn_scale_factor = DYN_MIN
			_apply_scale()
			print("[Settings] AUTO dyn scale -> ",
				snappedf(effective_scale(), 0.01), " at ",
				snappedf(fps, 0.1), " fps (already Low)")
		return -1
	if fps < AUTO_DOWN_FPS:
		_auto_high_t = 0.0
		_auto_low_t += dt
		_auto_trim_t += dt
		if _auto_trim_t >= AUTO_TRIM_EVERY_S and dyn_scale_factor > DYN_MIN:
			_auto_trim_t = 0.0
			dyn_scale_factor = maxf(dyn_scale_factor - DYN_STEP_DOWN, DYN_MIN)
			_apply_scale()
			print("[Settings] AUTO dyn scale -> ",
				snappedf(effective_scale(), 0.01), " at ",
				snappedf(fps, 0.1), " fps")
		if _auto_low_t >= AUTO_TIER_DOWN_S and current_level > 0 \
				and _auto_cooldown_down_t <= 0.0:
			_auto_low_t = 0.0
			_auto_trim_t = 0.0
			var lvl := current_level - 1
			dyn_scale_factor = 0.92 # headroom on the new tier
			_auto_cooldown_down_t = AUTO_COOLDOWN_DOWN_S
			_apply_auto(lvl, fps)
			return lvl
		return -1
	# Not struggling: low-time decays (borderline 27/29 oscillation
	# still accumulates toward a drop instead of resetting).
	_auto_low_t = maxf(_auto_low_t - dt, 0.0)
	_auto_trim_t = maxf(_auto_trim_t - dt, 0.0)
	if fps >= AUTO_RESTORE_FPS:
		_auto_high_t += dt
		if dyn_scale_factor < 1.0 and _auto_high_t >= AUTO_RESTORE_EVERY_S:
			_auto_high_t = 0.0
			dyn_scale_factor = minf(dyn_scale_factor + DYN_STEP_UP, 1.0)
			_apply_scale()
			print("[Settings] AUTO dyn scale restored -> ",
				snappedf(effective_scale(), 0.01), " at ",
				snappedf(fps, 0.1), " fps")
		elif dyn_scale_factor >= 1.0 and fps >= AUTO_UP_FPS \
				and current_level < _auto_cap \
				and _auto_high_t >= AUTO_TIER_UP_S \
				and _auto_cooldown_up_t <= 0.0:
			_auto_high_t = 0.0
			var lvl2 := current_level + 1
			dyn_scale_factor = 0.88 # prove the new tier, then restore
			_auto_cooldown_up_t = AUTO_COOLDOWN_UP_S
			_apply_auto(lvl2, fps)
			return lvl2
		elif dyn_scale_factor >= 1.0 and fps < AUTO_UP_FPS:
			_auto_high_t = minf(_auto_high_t, AUTO_RESTORE_EVERY_S)
	else:
		_auto_high_t = 0.0
	return -1

func _apply_auto(level: int, fps: float) -> void:
	# Bypass the manual-choice auto-off in apply_quality.
	var was := auto_enabled
	apply_quality(level, false)
	auto_enabled = was
	_auto_since_change_t = 0.0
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
	# Real frame time (not physics delta): EMA with ~0.35 s time
	# constant so a genuine slump registers inside a second, while
	# one clamped hitch frame cannot fake a severe drop.
	var frame_ms := minf(delta * 1000.0, 80.0)
	var alpha := 1.0 - exp(-delta / 0.35)
	_auto_frame_ms_ema = lerpf(_auto_frame_ms_ema, frame_ms, alpha)
	# Hold judgement while the staged boot is still behind the
	# loading screen (startup_gate group, CoastalTestRoot).
	var gate := get_tree().get_first_node_in_group("startup_gate")
	if gate != null and gate.get("_boot_done") == false:
		_auto_low_t = 0.0
		_auto_high_t = 0.0
		return
	if _auto_grace_t > 0.0:
		_auto_grace_t -= delta
		return
	_auto_eval_t += delta
	if _auto_eval_t >= AUTO_EVAL_S:
		var dt := _auto_eval_t
		_auto_eval_t = 0.0
		auto_evaluate(1000.0 / maxf(_auto_frame_ms_ema, 0.1), dt)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_F9:
		cycle_quality()
		get_viewport().set_input_as_handled()


## Re-range live city detail batches (Batch_*/Dressing_*/Row_*) from
## their p6_vis_base meta. One walk on quality change only.
func _rerange_dressing_batches() -> void:
	if not is_inside_tree():
		return
	var stack: Array[Node] = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D and n.has_meta("p6_vis_base"):
			var mi := n as MeshInstance3D
			mi.visibility_range_end = float(mi.get_meta("p6_vis_base")) * CityCellBuilder.dressing_vis_scale(String(mi.name))
