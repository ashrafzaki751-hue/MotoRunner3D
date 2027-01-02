extends Node
## Play Asset Delivery pack loader (Phase 5, remaining-errors program).
## First autoload: mounts split .pck asset packs BEFORE the main scene
## (and before Global/LivingWorld) so every res:// path resolves exactly
## as in the full build. Packs ship inside the install-time PAD pack at
## res://packs/*.pck (merged split-APK assets, present at first launch,
## no Play Core API needed). Desktop split-layout test: MOTO_PACK_DIR.
## Full/editor build: no packs found -> no-op, game unchanged.
const PACK_NAMES: Array[String] = ["vehicles", "people", "world"]
var loaded_packs: Array[String] = []

func _init() -> void:
	var dirs: Array[String] = []
	var env_dir := OS.get_environment("MOTO_PACK_DIR")
	if env_dir != "":
		dirs.append(env_dir)
	dirs.append("res://packs")
	dirs.append(OS.get_executable_path().get_base_dir().path_join("packs"))
	dirs.append("user://packs")
	for pack_name in PACK_NAMES:
		for dir in dirs:
			var path := dir.path_join(pack_name + ".pck")
			if FileAccess.file_exists(path):
				var ok := ProjectSettings.load_resource_pack(path)
				print("[PAD] pack %s path=%s loaded=%s" % [pack_name, path, str(ok)])
				if ok:
					loaded_packs.append(pack_name)
				break
	print("[PAD] packs loaded: %s" % str(loaded_packs))
