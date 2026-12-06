extends SceneTree

## Downtown GLB Asset Conversion — Validation + Screenshot Harness
## Loads CityV2_DowntownTest.tscn (5x5 real Downtown cells), verifies that the
## procedural boxes were replaced by real Kenney GLB buildings, that the 6-way
## architectural classification is populated, that buildings sit on the ground
## (no floating), do not overlap, and do not obviously repeat, then captures
## street-level and top-down gameplay screenshots and samples FPS / memory.

const OUT_DIR := "D:/سباق دراجات/CityV2_Review/downtown_glb/"
const LOG_PATH := "D:/سباق دراجات/CityV2_Review/downtown_glb_validation.log"
const METRICS_PATH := "D:/سباق دراجات/CityV2_Review/downtown_glb_metrics.txt"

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
		else:
			_log("WARNING: Empty image for " + path)
	for i in range(6):
		await process_frame

func _init() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	_log_file = FileAccess.open(LOG_PATH, FileAccess.WRITE)
	_log("==================================================")
	_log("   DOWNTOWN GLB ASSET CONVERSION — VALIDATION       ")
	_log("==================================================")
	_log("Timestamp: " + Time.get_datetime_string_from_system())

	var packed: PackedScene = load("res://CityV2_DowntownTest.tscn")
	if not packed:
		_log("ERROR: Failed to load CityV2_DowntownTest.tscn")
		quit(1)
		return
	var scene := packed.instantiate()
	root.add_child(scene)
	for i in range(20):
		await process_frame

	# ---- Gather Downtown cell nodes ----
	var cell_nodes: Array[Node] = []
	for ch in scene.get_children():
		if ch is Node3D and ch.name.begins_with("CityV2_"):
			cell_nodes.append(ch)
	_log("Downtown cell nodes built: %d" % cell_nodes.size())

	var glb_count := 0
	var fallback_count := 0
	var collider_count := 0
	var floating := 0
	var overlaps := 0
	var category_counts := {}
	var per_cell_keys := {}   # cell_name -> Array[String]
	var adjacent_repeats := 0
	var min_base_y := 9999.0
	var max_base_y := -9999.0
	var max_footprint := 0.0

	for cell in cell_nodes:
		var cell_name: String = cell.name
		var keys: Array[String] = []
		var boxes: Array = []  # [{center: Vector3, half: float}]
		for ch in cell.get_children():
			if ch is StaticBody3D:
				collider_count += 1
			if ch is Node3D and ch.name.begins_with("LibBldg_"):
				glb_count += 1
				var key: String = String(ch.name).substr(8)
				keys.append(key)
				var cat_name := String(ch.get_meta("asset_category", "Unknown"))
				category_counts[cat_name] = int(category_counts.get(cat_name, 0)) + 1
				var base_y: float = ch.global_position.y
				min_base_y = minf(min_base_y, base_y)
				max_base_y = maxf(max_base_y, base_y)
				if base_y < 0.18 or base_y > 0.32:
					floating += 1
				# footprint from the transformed (scaled) child mesh AABBs
				var fp := 0.0
				for m in ch.get_children():
					if m is MeshInstance3D and m.mesh:
						var waabb: AABB = (m as MeshInstance3D).transform * m.mesh.get_aabb()
						fp = maxf(fp, maxf(waabb.size.x, waabb.size.z))
				max_footprint = maxf(max_footprint, fp)
				boxes.append({"center": ch.global_position, "half": fp * 0.5})
			elif ch is MeshInstance3D and ch.name == "MeshInstance3D":
				# Procedural fallback building is an unnamed MeshInstance3D child.
				fallback_count += 1
		# overlap test within the cell
		for a in range(boxes.size()):
			for b in range(a + 1, boxes.size()):
				var dx: float = absf(boxes[a]["center"].x - boxes[b]["center"].x)
				var dz: float = absf(boxes[a]["center"].z - boxes[b]["center"].z)
				var lim: float = boxes[a]["half"] + boxes[b]["half"]
				if dx < lim and dz < lim:
					overlaps += 1
		# intra-cell repeat test
		var uniq := {}
		for k in keys:
			uniq[k] = true
		if keys.size() > 0 and uniq.size() < keys.size():
			_log("WARN intra-cell repeat in %s: %s" % [cell_name, str(keys)])
		per_cell_keys[cell_name] = keys

	# adjacent-cell repeat (same quadrant index across 4-neighbourhood)
	for cell_name in per_cell_keys.keys():
		var parts: PackedStringArray = String(cell_name).split("_")
		var gx := int(parts[1]); var gz := int(parts[2])
		var here: Array = per_cell_keys[cell_name]
		for nb in [Vector2i(gx + 1, gz), Vector2i(gx, gz + 1)]:
			var nb_name := "CityV2_0_%d_%d" % [nb.x, nb.y]
			if per_cell_keys.has(nb_name):
				var there: Array = per_cell_keys[nb_name]
				var m := mini(here.size(), there.size())
				for qi in range(m):
					if here[qi] == there[qi]:
						adjacent_repeats += 1

	_log("\n--- STRUCTURAL VALIDATION ---")
	_log("GLB buildings (LibBldg_*):     %d" % glb_count)
	_log("Procedural fallback buildings: %d" % fallback_count)
	_log("Simple box colliders:          %d" % collider_count)
	_log("Floating buildings (bad base): %d" % floating)
	_log("Overlapping building pairs:    %d" % overlaps)
	_log("Adjacent same-quadrant repeats:%d" % adjacent_repeats)
	_log("Base Y range: %.3f .. %.3f (expected ~0.24)" % [min_base_y, max_base_y])
	_log("Max building footprint: %.2f m" % max_footprint)
	_log("\n--- CATEGORY SPREAD (6-way classification) ---")
	var cat_order := ["Skyscrapers", "Office Buildings", "Commercial Buildings", "Residential Buildings", "Hotels", "Industrial Buildings"]
	for cname in cat_order:
		_log("  %-22s : %d" % [cname, int(category_counts.get(cname, 0))])

	var structure_ok := glb_count > 0 and fallback_count == 0 and floating == 0 and overlaps == 0
	_log("\nSTRUCTURE_OK=%s" % str(structure_ok))

	# ---- Performance sample ----
	var cam: Camera3D = scene.get_node_or_null("Camera3D")
	_log("\n--- PERFORMANCE SAMPLE (120 frames, Downtown) ---")
	var fps_sum := 0.0; var fps_n := 0; var min_fps := 9999.0; var max_fps := 0.0
	var dc_sum := 0.0; var prim_sum := 0.0; var ram_sum := 0.0; var vram_sum := 0.0
	for i in range(120):
		await process_frame
		var fps := Engine.get_frames_per_second()
		if fps > 0.0:
			fps_sum += fps; fps_n += 1
			min_fps = minf(min_fps, fps); max_fps = maxf(max_fps, fps)
		dc_sum += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		prim_sum += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		ram_sum += float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
		vram_sum += float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / (1024.0 * 1024.0)
	var fn := float(maxi(fps_n, 1))
	var avg_fps := fps_sum / fn
	var avg_dc := dc_sum / fn
	var avg_prim := prim_sum / fn
	var avg_ram := ram_sum / fn
	var avg_vram := vram_sum / fn
	_log("Avg FPS: %.1f | Min: %.1f | Max: %.1f" % [avg_fps, min_fps, max_fps])
	_log("Avg Draw Calls: %.0f | Avg Primitives: %.0f" % [avg_dc, avg_prim])
	_log("Avg RAM: %.1f MB | Avg VRAM: %.1f MB" % [avg_ram, avg_vram])

	# ---- Screenshots ----
	if cam:
		# 1. Street-level looking up the central avenue (x=-50 expressway)
		cam.global_position = Vector3(-50.0, 2.0, -165.0)
		cam.look_at(Vector3(-50.0, 11.0, -50.0), Vector3.UP)
		await _save_screenshot(OUT_DIR + "downtown_glb_01_street.png")

		# 2. Sidewalk / facade close-up
		cam.global_position = Vector3(-92.0, 2.2, -92.0)
		cam.look_at(Vector3(-45.0, 14.0, -45.0), Vector3.UP)
		await _save_screenshot(OUT_DIR + "downtown_glb_02_sidewalk.png")

		# 3. Elevated top-down overview of the 5x5 Downtown grid
		cam.global_position = Vector3(-50.0, 235.0, -49.9)
		cam.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		await _save_screenshot(OUT_DIR + "downtown_glb_03_topview.png")

		# 4. Aerial 3/4 skyline view
		cam.global_position = Vector3(190.0, 70.0, -230.0)
		cam.look_at(Vector3(-50.0, 20.0, -50.0), Vector3.UP)
		await _save_screenshot(OUT_DIR + "downtown_glb_04_aerial.png")

	var metrics := FileAccess.open(METRICS_PATH, FileAccess.WRITE)
	if metrics:
		metrics.store_line("glb_buildings=%d" % glb_count)
		metrics.store_line("procedural_fallback=%d" % fallback_count)
		metrics.store_line("colliders=%d" % collider_count)
		metrics.store_line("floating=%d" % floating)
		metrics.store_line("overlaps=%d" % overlaps)
		metrics.store_line("adjacent_repeats=%d" % adjacent_repeats)
		metrics.store_line("structure_ok=%s" % str(structure_ok))
		for cname in cat_order:
			metrics.store_line("cat_%s=%d" % [cname, int(category_counts.get(cname, 0))])
		metrics.store_line("avg_fps=%.1f" % avg_fps)
		metrics.store_line("min_fps=%.1f" % min_fps)
		metrics.store_line("avg_draw_calls=%.0f" % avg_dc)
		metrics.store_line("avg_primitives=%.0f" % avg_prim)
		metrics.store_line("avg_ram_mb=%.1f" % avg_ram)
		metrics.store_line("avg_vram_mb=%.1f" % avg_vram)
		metrics.close()

	_log("\nDOWNTOWN GLB VALIDATION COMPLETE. structure_ok=%s" % str(structure_ok))
	quit(0 if structure_ok else 2)