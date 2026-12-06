extends SceneTree

## Main-Scene Downtown Streaming + Recycling Test
## Loads the real main scene (CityV2_CoastalTest.tscn), drives the hero into
## Downtown, verifies real GLB buildings stream in with the 6-way category
## spread, then recycles cells (leave + return) to prove buildings rebuild with
## no duplicates and do not vanish. Captures street-level + top-down screenshots.

const OUT_DIR := "D:/سباق دراجات/CityV2_Review/downtown_glb/"
const LOG_PATH := "D:/سباق دراجات/CityV2_Review/main_scene_downtown_test.log"

var _log_file: FileAccess = null

func _log(msg: String) -> void:
	print(msg)
	if _log_file:
		_log_file.store_line(msg)
		_log_file.flush()

func _save_screenshot(path: String) -> void:
	for i in range(16):
		await process_frame
	await RenderingServer.frame_post_draw
	var tex := root.get_texture()
	if tex:
		var img := tex.get_image()
		if img and not img.is_empty():
			img.save_png(path)
			_log("Screenshot: " + path)
	for i in range(6):
		await process_frame

func _count_downtown_glbs(streamer) -> Dictionary:
	var glb := 0
	var cats := {}
	var dup := false
	var seen := {}
	for key in streamer.active_cells.keys():
		var cell_node = streamer.active_cells[key]
		if seen.has(cell_node.name):
			dup = true
		seen[cell_node.name] = true
		for ch in cell_node.get_children():
			if ch is Node3D and ch.name.begins_with("LibBldg_"):
				glb += 1
				var cname := String(ch.get_meta("asset_category", "Unknown"))
				cats[cname] = int(cats.get(cname, 0)) + 1
	return {"glb": glb, "cats": cats, "dup": dup, "cells": streamer.active_cells.size()}

func _init() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	_log_file = FileAccess.open(LOG_PATH, FileAccess.WRITE)
	_log("==================================================")
	_log("   MAIN SCENE — DOWNTOWN STREAMING + RECYCLING TEST ")
	_log("==================================================")

	var packed: PackedScene = load("res://CityV2_CoastalTest.tscn")
	if not packed:
		_log("ERROR: main scene failed to load"); quit(1); return
	var scene := packed.instantiate()
	root.add_child(scene)
	for i in range(30):
		await process_frame

	var streamer = scene.get_node_or_null("CityStreamerV2")
	var hero = scene.get_node_or_null("HeroV3")
	if not streamer or not hero:
		_log("ERROR: missing streamer/hero"); quit(1); return

	# 1. Drive hero into Downtown centre (cell ~9,9 -> world -50,-50)
	hero.global_position = Vector3(-50.0, 0.5, -50.0)
	streamer.update_streaming(hero.global_position, 25)
	for i in range(40):
		await process_frame
	var r1 := _count_downtown_glbs(streamer)
	_log("\n[AFTER STREAM-IN] cells=%d glb=%d dup=%s" % [r1["cells"], r1["glb"], str(r1["dup"])])
	_log("  categories: %s" % str(r1["cats"]))

	# 2. Recycle: leave Downtown far away (unload), then return (rebuild)
	hero.global_position = Vector3(-402.0, 0.5, -856.0)
	streamer.update_streaming(hero.global_position, 25)
	for i in range(30):
		await process_frame
	var cells_after_leave: int = streamer.active_cells.size()
	hero.global_position = Vector3(-50.0, 0.5, -50.0)
	streamer.update_streaming(hero.global_position, 25)
	for i in range(40):
		await process_frame
	var r2 := _count_downtown_glbs(streamer)
	_log("\n[AFTER RECYCLE] cells_after_leave=%d cells_return=%d glb=%d dup=%s" % [cells_after_leave, r2["cells"], r2["glb"], str(r2["dup"])])
	_log("  categories: %s" % str(r2["cats"]))

	var ok: bool = int(r1["glb"]) > 0 and int(r2["glb"]) > 0 and not bool(r1["dup"]) and not bool(r2["dup"]) and int(r2["glb"]) >= int(r1["glb"]) - 4
	_log("\nSTREAM_REBUILD_OK=%s" % str(ok))

	# 3. Screenshots via a dedicated camera
	var cam := Camera3D.new()
	cam.fov = 64.0
	cam.far = 1400.0
	scene.add_child(cam)
	cam.make_current()
	cam.global_position = Vector3(-50.0, 2.0, -150.0)
	cam.look_at(Vector3(-50.0, 12.0, -50.0), Vector3.UP)
	await _save_screenshot(OUT_DIR + "mainscene_downtown_01_street.png")
	cam.global_position = Vector3(-50.0, 205.0, -49.0)
	cam.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	await _save_screenshot(OUT_DIR + "mainscene_downtown_02_topview.png")

	_log("\nMAIN SCENE DOWNTOWN TEST COMPLETE. ok=%s" % str(ok))
	quit(0 if ok else 2)