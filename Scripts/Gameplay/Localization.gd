class_name Localization
extends RefCounted

## Program 7 Item 2 — global language (English-primary + Arabic).
##
## Ashraf: «مش عارف ايه الكتابات العربي دي - انا عاوز اللعبه تكون
## عالميه احترافيه» — the UI ships in English like the Gangstar
## reference, with a full Arabic mode one toggle away in Settings.
##
## API for every system (safe-load friendly, no hard dependency):
##   Localization.t("Start Game", "ابدأ اللعب") -> String
##   Localization.lang            -> "en" (default) / "ar"
##   Localization.set_lang("ar")  -> persists + refreshes the UI
##   Localization.toggle()        -> flips en <-> ar
##   Localization.is_arabic()     -> bool
##   Localization.pick(dict, "banner_title")
##       -> dict["banner_title_en"] / dict["banner_title_ar"],
##          falling back to dict["banner_title"]
## UI nodes that show text join group "localization_changed" and
## implement refresh(); set_lang() call_group()s them so the whole
## interface relabels live, no restart. Persistence is its own
## ConfigFile (user://motorunner_settings.cfg, [localization]
## language) so the quality cfg and save v2 stay untouched;
## SaveSystem also mirrors the choice into the save file.
## Fresh profile (no cfg) = English.

const SAVE_PATH := "user://motorunner_settings.cfg"
const GROUP := "localization_changed"

static var lang: String = "en"
static var _loaded: bool = false

## Load the persisted choice once (lazily, on first use).
static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		var v := str(cfg.get_value("localization", "language", "en"))
		lang = "ar" if v == "ar" else "en"

## Re-read the cfg from disk (harness / external change). Missing
## cfg = fresh profile = English.
static func reload() -> void:
	_loaded = false
	lang = "en"
	ensure_loaded()

static func is_arabic() -> bool:
	ensure_loaded()
	return lang == "ar"

## The one call every UI string goes through.
static func t(en: String, ar: String) -> String:
	ensure_loaded()
	return ar if lang == "ar" else en

## Pick a bilingual value out of a state dictionary:
## "<base>_en" / "<base>_ar", else plain "<base>".
static func pick(d: Dictionary, base: String) -> String:
	ensure_loaded()
	var key := base + ("_ar" if lang == "ar" else "_en")
	if d.has(key) and str(d[key]) != "":
		return str(d[key])
	var other := base + ("_en" if lang == "ar" else "_ar")
	if d.has(base) and str(d[base]) != "":
		return str(d[base])
	return str(d.get(other, ""))

## Set + persist + live-refresh every UI node in the group.
## `tree` may be omitted: the main loop is used when available.
static func set_lang(l: String, tree: SceneTree = null) -> void:
	ensure_loaded()
	var v := "ar" if l == "ar" else "en"
	lang = v
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH) # keep any other sections other systems add
	cfg.set_value("localization", "language", v)
	cfg.save(SAVE_PATH)
	if tree == null:
		tree = Engine.get_main_loop() as SceneTree
	if tree != null:
		tree.call_group(GROUP, "refresh")
	print("[Localization] language=", v)

static func toggle(tree: SceneTree = null) -> String:
	ensure_loaded()
	set_lang("en" if lang == "ar" else "ar", tree)
	return lang

## Control.TEXT_DIRECTION_* for the active language (RTL in Arabic).
static func text_direction() -> int:
	return Control.TEXT_DIRECTION_RTL if is_arabic() \
		else Control.TEXT_DIRECTION_LTR

## Canonical weapon names by weapon id (0 fist .. 5 rifle).
static func weapon_name(wid: int) -> String:
	match wid:
		0: return t("Fists", "قبضة")
		1: return t("Pistol", "مسدس")
		2: return t("SMG", "رشاش خفيف")
		3: return t("Shotgun", "بندقية صيد")
		4: return t("Bat", "عصا")
		5: return t("Rifle", "بندقية")
		_: return t("Weapon", "سلاح")

## Canonical district names by key.
static func district_name(key: String) -> String:
	match key:
		"downtown": return t("Downtown", "وسط البلد")
		"financial": return t("Financial District", "الحي المالي")
		"industrial": return t("Industrial District", "المنطقة الصناعية")
		"highway": return t("Highway", "الطريق السريع")
		"coastal": return t("Coastal", "الساحلية")
		"corniche": return t("Corniche & Marina", "الكورنيش والمارينا")
		"suburbs": return t("Suburbs", "الضواحي")
		"sea": return t("The Sea", "البحر")
		_: return key
