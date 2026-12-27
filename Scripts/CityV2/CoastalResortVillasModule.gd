class_name CoastalResortVillasModule
extends Node3D

## Task 17.16 Coastal Resort & Luxury Villas Zone (gx in 10..11, gz == 1)
## Positioned right behind the North Sandy Beach & Boardwalk (gz == 0) with distance streaming.

const VILLA_PATH := "res://Assets/CoastalDistrict/villa_optimized_17_24_2.scn"
const ZONE_WORLD_POS := Vector3(100.0, 0.0, -850.0)
const STREAM_DIST := 400.0

var _prepared := false
var _stage := 0
var _villa_ps: PackedScene = null
var _conv_job: Dictionary = {}
var _conv_replacements: Dictionary = {} # PROF22 wsC shared across stages
var _conv_stage := -1 # PROF22 wsC

## Polish round 2 / item 0: build + S3TC conversion while DETACHED
## (CoastalTestRoot calls prepare() before add_child) so no live
## material/instance ever references a texture being replaced.
## See CoastalDistrictModule.compress_embedded_textures.
func prepare() -> void:
	while not prepare_step(1000000.0):
		pass

## Polish2 item4: staged detached build (deck / villa x2 / sliced
## texture conversion), one stage per call. See CoastalDistrictModule.
func prepare_step(budget_ms: float) -> bool:
	if _prepared:
		return true
	# PROF22 wsC: force-complete budget (player already close /
	# teleport) loops stages in one call, as the old single
	# conversion did; sliced budgets keep one stage per call.
	if budget_ms > 1000.0:
		while not _prepare_step_sliced(budget_ms):
			pass
		return true
	return _prepare_step_sliced(budget_ms)

func _prepare_step_sliced(budget_ms: float) -> bool:
	if _prepared:
		return true
	if _stage == 0 and _conv_stage < 0:
		position = ZONE_WORLD_POS
	# PROF22 wsC: convert right after the FIRST villa instance
	# (stage 1) instead of after both, and drain the threaded
	# preload pin then; the second instance shares the converted
	# materials. See CoastalDistrictModule.prepare_step.
	if _conv_stage >= 0:
		if CoastalDistrictModule.step_conversion_job(_conv_job, budget_ms):
			_conv_job = {}
			if _conv_stage == 1 and ResourceLoader.load_threaded_get_status(VILLA_PATH) == ResourceLoader.THREAD_LOAD_LOADED:
				ResourceLoader.load_threaded_get(VILLA_PATH) # PROF22 wsC drop pin
			_conv_stage = -1
			_stage += 1
			if _stage >= 3:
				_conv_replacements = {}
				_villa_ps = null
				_prepared = true
				return true
		return false
	if _stage < 3:
		_build_stage(_stage)
		_conv_job = CoastalDistrictModule.make_conversion_job(self, _conv_replacements)
		_conv_stage = _stage
		return false
	_prepared = true
	return true

func prepare_progress() -> float:
	if _prepared:
		return 1.0
	var conv := 0.0
	if not _conv_job.is_empty() and int(_conv_job.get("total", 0)) > 0:
		conv = float(int(_conv_job["idx"])) / float(int(_conv_job["total"]))
	return clampf((float(mini(_stage, 3)) + conv) / 4.0, 0.0, 1.0)

func _ready() -> void:
	if get_viewport():
		get_viewport().use_occlusion_culling = true
	if not _prepared:
		prepare()

func update_distance_culling(focus_pos: Vector3) -> void:
	var dist := Vector2(focus_pos.x - ZONE_WORLD_POS.x, focus_pos.z - ZONE_WORLD_POS.z).length()
	visible = dist <= STREAM_DIST

func _build_stage(stage: int) -> void:
	if stage == 0:
		_villa_ps = load(VILLA_PATH)
		if _villa_ps == null:
			push_error("CoastalResortVillasModule: Failed to load villa_clean.scn")
			return

	if stage == 0:
		# Resort stone terrace deck flush with Y = 0.01
		var stone := StandardMaterial3D.new()
		stone.albedo_color = Color(0.84, 0.80, 0.72)
		stone.roughness = 0.82

		var deck := MeshInstance3D.new()
		deck.name = "ResortTerraceDeck"
		var d_box := BoxMesh.new()
		d_box.size = Vector3(196.0, 0.5, 96.0)
		deck.mesh = d_box
		deck.position = Vector3(0.0, -0.24, 0.0)
		deck.material_override = stone
		add_child(deck)

		var sb := StaticBody3D.new()
		sb.name = "ResortGroundCollider"
		var col := CollisionShape3D.new()
		var cs := BoxShape3D.new()
		cs.size = Vector3(200.0, 1.0, 100.0)
		col.shape = cs
		col.position = Vector3(0.0, -0.49, 0.0)
		sb.add_child(col)
		add_child(sb)

	if stage >= 1:
		var placements := [
			{"pos": Vector3(-48.0, 0.0, 0.0), "rot_y": 180.0, "scale": Vector3(0.32, 0.32, 0.32)},
			{"pos": Vector3(48.0, 0.0, 0.0), "rot_y": 180.0, "scale": Vector3(0.32, 0.32, 0.32)}
		]
		var i := stage - 1
		var cfg: Dictionary = placements[i]
		var v: Node3D = _villa_ps.instantiate()
		v.name = "CoastalResortVilla_%02d" % i
		v.position = cfg["pos"]
		v.rotation_degrees.y = cfg["rot_y"]
		v.scale = cfg["scale"]
		var v_sb := v.get_node_or_null("StaticColliders")
		if v_sb != null:
			for c in v_sb.get_children():
				if c is CollisionShape3D and c.position.y < 1.5:
					c.disabled = true
		for ch in v.get_children():
			if ch is MeshInstance3D and ch.mesh != null:
				var ab := (ch as MeshInstance3D).mesh.get_aabb()
				if ab.size.length() < 12.0:
					(ch as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				if ab.size.length() < 18.0:
					(ch as MeshInstance3D).visibility_range_end = 110.0
		add_child(v)
