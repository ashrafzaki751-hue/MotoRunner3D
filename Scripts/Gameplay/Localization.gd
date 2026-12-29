class_name Localization
extends RefCounted

## Program 9 — English only. Ashraf ordered Arabic sentences
## deleted from the game entirely (not translated) and the
## language toggle removed. This class keeps its old API so
## callers compile unchanged, but always returns English.

const SAVE_PATH := "user://motorunner_settings.cfg"
const GROUP := "localization_changed"

static var lang: String = "en"
static var _loaded: bool = true

static func ensure_loaded() -> void:
	lang = "en"
	_loaded = true

static func reload() -> void:
	ensure_loaded()

static func is_arabic() -> bool:
	return false

## The one call every UI string goes through. English only;
## the second argument is legacy and ignored.
static func t(en: String, _ar: String = "") -> String:
	return en

## Pick the English value out of a state dictionary.
static func pick(d: Dictionary, base: String) -> String:
	if d.has(base + "_en") and str(d[base + "_en"]) != "":
		return str(d[base + "_en"])
	return str(d.get(base, ""))

static func set_lang(_l: String, _tree: SceneTree = null) -> void:
	lang = "en"

static func toggle(_tree: SceneTree = null) -> String:
	lang = "en"
	return lang

static func text_direction() -> int:
	return Control.TEXT_DIRECTION_LTR

## Canonical weapon names by weapon id (0 fist .. 5 rifle).
static func weapon_name(wid: int) -> String:
	match wid:
		0: return "Fists"
		1: return "Pistol"
		2: return "SMG"
		3: return "Shotgun"
		4: return "Bat"
		5: return "Bolt Rifle"
		_: return "Weapon"

## Canonical district names by key.
static func district_name(key: String) -> String:
	match key:
		"downtown": return "Downtown"
		"financial": return "Financial District"
		"industrial": return "Industrial District"
		"highway": return "Highway"
		"coastal": return "Coastal"
		"corniche": return "Corniche & Marina"
		"suburbs": return "Suburbs"
		"sea": return "The Sea"
		_: return key
