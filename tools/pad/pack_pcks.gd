extends SceneTree
## Turns build_packs.py staging sets into .pck files with PCKPacker.
## Usage: godot --headless --script tools/pad/pack_pcks.gd -- \
##   --staging=<dir with manifest.json> --out=<dir for .pck files>
## base.pck is the base-module game pack; vehicles/people/world.pck are
## the PAD asset packs loaded by Scripts/AssetPackLoader.gd.
func _init() -> void:
	var staging := ""
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--staging="):
			staging = a.trim_prefix("--staging=")
		elif a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	var manifest: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string(staging.path_join("manifest.json")))
	DirAccess.make_dir_recursive_absolute(out)
	for pack_name in ["base", "vehicles", "people", "world"]:
		var files: Array = manifest["packs"][pack_name]["files"]
		var packer := PCKPacker.new()
		var err := packer.pck_start(out.path_join(pack_name + ".pck"))
		if err != OK:
			push_error("[PAD] pck_start %s err=%d" % [pack_name, err])
			quit(1)
			return
		for entry in files:
			err = packer.add_file("res://" + entry,
				staging.path_join(pack_name).path_join(entry))
			if err != OK:
				push_error("[PAD] add_file %s %s err=%d" % [pack_name, entry, err])
				quit(1)
				return
		err = packer.flush()
		var size := FileAccess.get_file_as_bytes(
			out.path_join(pack_name + ".pck")).size()
		print("[PAD] packed %s files=%d bytes=%d flush_err=%d" % [
			pack_name, files.size(), size, err])
	quit(0)
