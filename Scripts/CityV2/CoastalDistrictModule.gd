class_name CoastalDistrictModule
extends Node3D

const FleetRegistry := preload("res://Scripts/CityV2/VehicleFleetRegistry.gd")
var static_replaced_count: int = 0
var static_added_bikes_count: int = 0

## Modular Task 17.15.2 Coastal District integrated additively into CityV2_CoastalTest.tscn.
## Contains Marina + 3x Building 12 + Road.003 + Building Base + Street Props + Seamless Road Bridge.
## Shares CityV2_CoastalTest's WorldEnvironment, DirectionalLight3D, OceanHorizonV2, and Player Cameras.

const MARINA_PATH := "res://Assets/CoastalDistrict/marina_optimized.tscn"
const ROAD_PATH := "res://Assets/CoastalDistrict/road_base_optimized.scn"
const B12_PATH := "res://Assets/CoastalDistrict/building_12_optimized.scn"
const PROPS_PATH := "res://Assets/CoastalDistrict/street_props_optimized.scn"

const DISTRICT_WORLD_POS := Vector3(-350.0, 0.0, -885.0)
const STREAM_VISIBILITY_DIST := 520.0

var _prepared := false
# Polish2 item4: staged prepare state (see prepare_step).
var _stage := 0
var _road_b := AABB()
var _city_off := Vector3.ZERO
var _b12_ps: PackedScene = null
var _bldg_grp: Node3D = null
var _conv_job: Dictionary = {}
var _conv_replacements: Dictionary = {} # PROF22 wsC shared across stages (dedup kept)
var _conv_stage := -1 # PROF22 wsC stage whose conversion is in flight
# PROF14 WS-B: parked-fleet / yacht distance streaming. The marina
# fleet (12 cars + 5 bikes, ~1300 surfaces) and the two GLB yachts
# stayed resident whenever the district module was alive — including
# standing at the villas 450+ m away, where their 210/160 m
# visibility ranges already make them invisible. Their visuals now
# free beyond 340 m and rebuild inside 300 m (before the 210 m
# visibility range, so nothing visible ever pops). Holders/colliders
# stay; a car the player has taken (visual adopted out of its
# holder, or holder moved from its spot) is never freed.
var _fleet_entries: Array[Dictionary] = []
var _yacht_entries: Array[Dictionary] = []
var _fleet_stream_ms: int = 0
# PROF24 wsC: street-props subtree distance-streams like the fleet.
# Props visibility_range_end is 260 m, yet the subtree (56,752 verts,
# ~3.6 MB tex + ~1.8 MB buf measured probe24) stayed resident while
# standing at the villas ~458 m from the district centre, inside the
# district+villa buffer-overlap peak. Free beyond 340 m, rebuild
# inside 300 m (before the 260 m visibility range, nothing visible
# pops). Rebuild loads the pre-baked S3TC .scn (PROF23 bake caps =
# runtime conversion caps, so no conversion pass is needed); props
# are static/non-driveable, colliders rebuild with the subtree.
var _props_node: Node3D = null
# PROF24 wsC follow-up: building_12 small-detail batches (AC units /
# chimneys / signs, mesh AABB length < 24 m — the same predicate that
# gives them visibility_range_end 85 m at build) distance-stream like
# the props. Probe (followup/probe3b.log): 14 batches, 54,061 of
# 130,570 verts; freeing them from all 3 blocks drops tex 3.75 MB +
# buf 2.09 MB = 5.84 MB (shared meshes, counted once; no PackedScene
# ref is held after prepare, so the loader cache does not pin them).
# They are invisible beyond 85 m yet stayed resident at the villas
# (~458 m from the district centre) inside the district+villa peak
# (coordinator tour MAX 552.4 MB @villas_s0). Free beyond 340 m,
# rebuild inside 300 m — both far outside the 85 m visibility range,
# so nothing visible pops. Rebuild re-instantiates the pre-baked S3TC
# .scn and moves only the small-detail children into each block
# (identity transforms, verified probe2); colliders/occluder and the
# large skyline batches are never touched.
var _b12_blocks: Array[Node3D] = []
var _b12_detail_present := true

## Polish round 2 / item 0 (2,089 Vulkan errors on Ashraf's HD 620):
## build + texture conversion happen while this module is DETACHED
## (prepare() is called by CoastalTestRoot before add_child), so no
## instance, material uniform set or draw ever references a texture
## that is about to be replaced. _ready only falls back to prepare()
## for any direct-add path.
func prepare() -> void:
	while not prepare_step(1000000.0):
		pass

## Polish2 item4 (hitches): build+convert in stages, one per call, while
## DETACHED (item0 pattern preserved). Stages: marina / road+props /
## building_12 x3 / tower+ground / hotel+vessels+glass / texture
## conversion sliced by a millisecond budget. Returns true when done;
## only then may the caller add_child. prepare() loops it synchronously.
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
		position = DISTRICT_WORLD_POS
	# PROF22 wsC ROOT FIX (transition peaks 661.7 MB in the wsC22
	# before-tour, tex +134 over settled): conversion used to run
	# ONCE after all 7 build stages, so every asset's ORIGINAL
	# uncompressed textures (~140 MB) were resident together, pinned
	# by the threaded-preload cache, while the S3TC copies grew.
	# Now each stage converts immediately after it builds, with one
	# shared replacements dict (content dedup preserved), and the
	# stage's threaded-preload pin is drained as soon as its
	# originals are swapped out. Peak originals = largest single
	# asset still converting, never the whole district.
	if _conv_stage >= 0:
		if step_conversion_job(_conv_job, budget_ms):
			_conv_job = {}
			_drain_stage_pin(_conv_stage)
			_conv_stage = -1
			_stage += 1
			if _stage >= 7:
				_conv_replacements = {}
				_b12_ps = null
				_prepared = true
				return true
		return false
	if _stage < 7:
		_build_stage(_stage)
		_conv_job = make_conversion_job(self, _conv_replacements)
		_conv_stage = _stage
		return false
	_prepared = true
	return true

## PROF22 wsC: release the threaded-preload pin for the asset a
## finished stage just converted. The pin held the PackedScene (and
## its original textures) in the loader cache for the module's
## whole life; after conversion the materials point at S3TC copies,
## so dropping the pin lets the originals actually free. No-op when
## no threaded load was requested (direct prepare()).
func _drain_stage_pin(stage: int) -> void:
	var paths: Array = []
	match stage:
		0: paths = [MARINA_PATH]
		1: paths = [ROAD_PATH, PROPS_PATH]
		2: paths = [B12_PATH]
		6: paths = [YACHT_PATH]
	for p in paths:
		if ResourceLoader.load_threaded_get_status(p) == ResourceLoader.THREAD_LOAD_LOADED:
			ResourceLoader.load_threaded_get(p) # drop pin on purpose

func prepare_progress() -> float:
	if _prepared:
		return 1.0
	var conv := 0.0
	if not _conv_job.is_empty() and int(_conv_job.get("total", 0)) > 0:
		conv = float(int(_conv_job["idx"])) / float(int(_conv_job["total"]))
	return clampf((float(mini(_stage, 7)) + conv) / 8.0, 0.0, 1.0)

func _ready() -> void:
	if not _prepared:
		prepare()

## PROF23 wsC: the staged .scn assets (district/villa/props/road +
## Rehab atlanta/palm/gas/yacht/tesla/street_light/nathan) are now
## PRE-BAKED S3TC on disk with these same caps (albedo 640 district /
## 1024 Rehab, secondary 256/512) + FLAG_COMPRESS, so originals never
## enter RAM and transition peaks lose the conversion transient.
## ETC2 bake was tried and REVERTED: saved ETC2 ImageTextures reload
## corrupted in the Compatibility renderer (in-memory ETC2 is fine;
## CPU decompress of the encoder output is exact). S3TC matches the
## runtime conversion below, which now only handles marina/yacht
## leftovers and skips already-compressed textures.
##
## VRAM round 3: the staged coastal .scn assets embed ~200 MB of
## uncompressed RGB8/RGBA8 ImageTextures (building_12 alone 112 MB).
## Convert each unique one to S3TC (BC1/BC3/RGTC normals; BPTC encode
## was measured 264x slower — 700 ms/texture — a multi-second freeze),
## ~1/3 the device memory, sequential so the transient is one texture
## at a time. Shared by the resort villas module. NPOT / tiny /
## already-compressed textures are skipped.
##
## Polish round 2 / item 0: this used to convert IN PLACE via
## ImageTexture.set_image() after the module had entered the tree.
## set_image frees the texture's RenderingServer RID and recreates it
## (the RID value is immediately reused), and get_image() keeps
## returning the stale uncompressed image, so every later call
## re-converted and re-freed the same textures. On Vulkan
## (Forward Mobile) that produced the uniform_set_create /
## compute_list_* / texture_get_data / free-invalid-ID error flood;
## Compatibility/llvmpipe silently tolerates it. The conservative
## path: CPU-side Image.compress on a copy, a FRESH ImageTexture,
## assigned once to the material slot while the subtree is detached
## and has never been drawn. The original texture is only
## dereferenced (never mutated, never freed under a live material);
## material slot assignment is the engine's supported invalidation
## path. No RenderingDevice, no compute, no texture readback, main
## thread only.
static func compress_embedded_textures(root_node: Node) -> int:
	var job := make_conversion_job(root_node)
	while not step_conversion_job(job, 1000000.0):
		pass
	return int(job["converted"])

## Polish2 item4: resumable conversion. Collect every material slot
## first (cheap tree walk), then convert/assign a few textures per
## step within a millisecond budget. Same replacements, same order of
## first encounter, same detached-only rule as item0.
static func make_conversion_job(root_node: Node, shared_replacements: Dictionary = {}) -> Dictionary:
	# PROF14 WS-B: per-slot dimension caps. Albedo keeps 1024 (facade
	# detail at walk-up distance); secondary maps cap at 512 — they
	# were resident at 1024 DXT/RGTC across district+villas.
	# PROF15 WS-E: albedo 1024 -> 768, secondary 512 -> 256. The
	# district/villa facades are read at street distance (hero cam
	# ~6 m, buildings tens of metres tall); 768 albedo keeps window/
	# stone detail while cutting every embedded map to 56% and the
	# secondary maps to 25% of their wsB14 resident size.
	var slots: Array = [
		["albedo_texture", false, 640], # PROF22 wsC 768->640: settled+peak cut, facades read at street distance
		["normal_texture", true, 256],
		["roughness_texture", false, 256],
		["metallic_texture", false, 256],
		["emission_texture", false, 256],
		["ao_texture", false, 256],
	]
	var jobs: Array = []
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh != null:
				for s in range(mi.mesh.get_surface_count()):
					var mat: Material = mi.get_surface_override_material(s)
					if mat == null:
						mat = mi.mesh.surface_get_material(s)
					if mat is StandardMaterial3D:
						var sm := mat as StandardMaterial3D
						for slot in slots:
							var tex: Texture2D = sm.get(slot[0])
							if tex != null:
								jobs.append([sm, slot[0], tex, slot[1], slot[2]])
		for ch in n.get_children():
			stack.append(ch)
	return {"jobs": jobs, "idx": 0, "total": jobs.size(), "replacements": shared_replacements, "converted": 0} # PROF22 wsC

static func step_conversion_job(job: Dictionary, budget_ms: float) -> bool:
	var jobs: Array = job["jobs"]
	var replacements: Dictionary = job["replacements"]
	var t0 := Time.get_ticks_usec()
	while int(job["idx"]) < jobs.size():
		var entry: Array = jobs[int(job["idx"])]
		job["idx"] = int(job["idx"]) + 1
		var sm: StandardMaterial3D = entry[0]
		var prop: String = entry[1]
		var tex: Texture2D = entry[2]
		# PROF15 WS-E: identical embedded images (repeated window/
		# stone maps across building_12 blocks and villa copies)
		# share ONE compressed replacement, keyed by content hash
		# instead of instance id. External textures keep id keying.
		var key := "%d:%s:%d" % [tex.get_instance_id(), entry[3], entry[4]]
		if tex is ImageTexture:
			var src_img := (tex as ImageTexture).get_image()
			if src_img != null:
				key = "img:%dx%d:%d:%d:%d:%s:%d" % [src_img.get_width(),
					src_img.get_height(), src_img.get_format(),
					src_img.get_data().size(), hash(src_img.get_data()),
					entry[3], entry[4]]
		if not replacements.has(key):
			replacements[key] = _compressed_replacement(tex, entry[3], entry[4])
			if replacements[key] != null:
				job["converted"] = int(job["converted"]) + 1
		var fresh: Texture2D = replacements[key]
		if fresh != null and tex != fresh:
			sm.set(prop, fresh)
		entry[0] = null # PROF15 WS-E: release original refs as we go
		entry[2] = null
		if float(Time.get_ticks_usec() - t0) / 1000.0 >= budget_ms:
			break
	return int(job["idx"]) >= jobs.size()

## CPU-only conversion: duplicate the source image, S3TC-compress the
## copy, wrap it in a brand-new ImageTexture. Returns null when the
## texture must be kept as-is. Never touches the source texture.
static func _compressed_replacement(tex: Texture2D, is_normal: bool, max_dim: int = 1024) -> Texture2D:
	if tex == null or not (tex is ImageTexture):
		return null
	var img := (tex as ImageTexture).get_image()
	if img == null:
		return null
	# PROF14 WS-B: the old version skipped NPOT, non-RGB8/RGBA8 and
	# already-compressed textures outright, leaving ~1.8 Mpx of
	# uncompressed L8/RGB8/RGBA8 resident in the district and every
	# secondary map at full 1024. Now: compressed-and-within-cap is
	# the only skip; anything else is decompressed (never resized in
	# a compressed format — that is the resize/mipmaps ERROR class),
	# converted, capped, mipmapped and S3TC-compressed on a copy.
	if img.is_compressed() and maxi(img.get_width(), img.get_height()) <= max_dim:
		return null
	if img.get_width() < 64 or img.get_height() < 64:
		return null
	var work := img.duplicate() as Image
	if work.is_compressed() and work.decompress() != OK:
		return null
	if work.get_format() != Image.FORMAT_RGB8 and work.get_format() != Image.FORMAT_RGBA8:
		work.convert(Image.FORMAT_RGBA8)
	var scale := minf(1.0, float(max_dim) / float(maxi(work.get_width(), work.get_height())))
	var nw := maxi(16, int(float(work.get_width()) * scale) / 4 * 4)
	var nh := maxi(16, int(float(work.get_height()) * scale) / 4 * 4)
	if nw != work.get_width() or nh != work.get_height():
		work.resize(nw, nh, Image.INTERPOLATE_BILINEAR)
	if img.has_mipmaps():
		work.generate_mipmaps()
	var src := Image.COMPRESS_SOURCE_NORMAL if is_normal else Image.COMPRESS_SOURCE_GENERIC
	if work.compress(Image.COMPRESS_S3TC, src) != OK:
		return null
	return ImageTexture.create_from_image(work)

func update_distance_culling(focus_pos: Vector3) -> void:
	var dist := Vector2(focus_pos.x - DISTRICT_WORLD_POS.x, focus_pos.z - DISTRICT_WORLD_POS.z).length()
	visible = dist <= STREAM_VISIBILITY_DIST
	# PROF25 wsC: props/b12-detail checks are two distance compares;
	# run them every call (per frame) so a teleport frees ~11 MB on
	# the first frame instead of up to 250 ms later, inside the
	# villa-build overlap. Fleet loop keeps its 250 ms gate.
	_stream_props(dist)
	_stream_b12_detail(dist)
	var now := Time.get_ticks_msec()
	if now - _fleet_stream_ms >= 250:
		_fleet_stream_ms = now
		_stream_fleet(focus_pos)

func _stream_fleet(focus_pos: Vector3) -> void:
	for e in _fleet_entries:
		if bool(e.get("taken", false)):
			continue
		var holder := e["holder"] as Node3D
		if holder == null or not is_instance_valid(holder):
			continue
		var d := holder.global_position.distance_to(focus_pos)
		var vis := e.get("vis") as Node3D
		if vis != null and is_instance_valid(vis):
			if vis.get_parent() != holder or holder.global_position.distance_to(e["spot_world"]) > 3.0:
				e["taken"] = true # player took it; never free
				continue
			if d > 340.0:
				holder.remove_child(vis)
				vis.queue_free()
				e["vis"] = null
		elif d < 300.0:
			var rng := RandomNumberGenerator.new()
			rng.seed = int(e["seed"])
			var fresh := FleetRegistry.build_normalized_vehicle(
				str(e["cat"]), bool(e["is_bike"]), rng, not bool(e["is_bike"]))
			_set_visibility_range(fresh, 160.0 if bool(e["is_bike"]) else 210.0)
			holder.add_child(fresh)
			e["vis"] = fresh
	for e in _yacht_entries:
		var holder := e["holder"] as Node3D
		if holder == null or not is_instance_valid(holder):
			continue
		var d := holder.global_position.distance_to(focus_pos)
		var inst := e.get("inst") as Node3D
		if inst != null and is_instance_valid(inst):
			if d > 340.0:
				holder.remove_child(inst)
				inst.queue_free()
				e["inst"] = null
		elif d < 300.0:
			e["inst"] = _spawn_yacht(holder)

## PROF24 wsC: free/rebuild the street-props subtree by district
## distance (see _props_node note). dist is to DISTRICT_WORLD_POS.
func _stream_props(dist: float) -> void:
	if _props_node != null and is_instance_valid(_props_node):
		if dist > 300.0: # PROF25 wsC was 340 (vis 260; free sooner)
			remove_child(_props_node)
			_props_node.free() # immediate: queue_free would overlap the villa build
			_props_node = null
	elif dist < 280.0 and _prepared: # PROF25 wsC rebuild before 260 m visibility
		var props_ps: PackedScene = load(PROPS_PATH)
		if props_ps == null:
			return
		var props: Node3D = props_ps.instantiate()
		props.name = "UrbanStreetProps"
		props.position = _city_off
		_set_visibility_range(props, 260.0)
		add_child(props)
		_props_node = props

## PROF24 wsC follow-up: free/rebuild building_12 small-detail
## batches by district distance (see _b12_blocks note).
func _stream_b12_detail(dist: float) -> void:
	if _b12_detail_present:
		if dist > 300.0: # PROF25 wsC was 340 (vis 85; free sooner)
			for block in _b12_blocks:
				if block == null or not is_instance_valid(block):
					continue
				for ch in block.get_children():
					if ch is MeshInstance3D and (ch as MeshInstance3D).mesh != null \
							and (ch as MeshInstance3D).mesh.get_aabb().size.length() < 24.0:
						block.remove_child(ch)
						ch.free() # immediate: queue_free would overlap the villa build
			_b12_detail_present = false
	elif dist < 280.0 and _prepared: # PROF25 wsC rebuild far outside 85 m visibility
		var b12_ps: PackedScene = load(B12_PATH)
		if b12_ps == null:
			return
		for block in _b12_blocks:
			if block == null or not is_instance_valid(block):
				continue
			var fresh: Node3D = b12_ps.instantiate()
			var move: Array[Node] = []
			for ch in fresh.get_children():
				if ch is MeshInstance3D and (ch as MeshInstance3D).mesh != null \
						and (ch as MeshInstance3D).mesh.get_aabb().size.length() < 24.0:
					move.append(ch)
			for ch in move:
				fresh.remove_child(ch)
				(ch as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				(ch as MeshInstance3D).visibility_range_end = 85.0
				block.add_child(ch)
			fresh.free()
		_b12_detail_present = true

func _build_stage(stage: int) -> void:
	if stage == 0:
		var marina_ps: PackedScene = load(MARINA_PATH)
		if marina_ps == null:
			push_error("CoastalDistrictModule: Failed to load marina asset.")
			return

		# 1. Marina placed on North Waterfront side (-Z facing OceanHorizonV2)
		var marina: Node3D = marina_ps.instantiate()
		marina.name = "MarinaDistrict"
		marina.position = Vector3(0.0, 0.0, -75.0)
		add_child(marina)
		_hide_marina_water(marina)
		_sanitize_marina_colliders(marina)
		_replace_marina_lowpoly_cars(marina)

		var marina_b := _compute_local_aabb(marina)
		var marina_occ := OccluderInstance3D.new()
		marina_occ.name = "MarinaTowerOccluder"
		var m_box := BoxOccluder3D.new()
		m_box.size = Vector3(36.0, 82.0, 36.0)
		marina_occ.occluder = m_box
		marina_occ.position = Vector3(marina_b.get_center().x, 41.0, marina_b.get_center().z + 8.0)
		marina.add_child(marina_occ)

	if stage == 1:
		# 2. Urban Road.003 + Building Base + Street Props aligned South of Marina (+Z inland)
		var road_ps: PackedScene = load(ROAD_PATH)
		var props_ps: PackedScene = load(PROPS_PATH)
		# PROF22 wsC: building_12 (largest originals) NOT loaded here;
		# it loads at stage 2 after marina/road/props originals are
		# converted+freed, so originals never overlap.
		if road_ps == null or props_ps == null:
			push_error("CoastalDistrictModule: Failed to load staged assets.")
			return
		var road_base: Node3D = road_ps.instantiate()
		road_base.name = "UrbanRoadAndBase"
		_road_b = _compute_local_aabb(road_base)
		var road_b := _road_b
		_city_off = Vector3(
			-road_b.get_center().x,
			-road_b.position.y,
			75.0
		)
		var city_off := _city_off
		road_base.position = city_off
		add_child(road_base)

		var props: Node3D = props_ps.instantiate()
		props.name = "UrbanStreetProps"
		props.position = city_off
		_set_visibility_range(props, 260.0) # PROF13 WS-G small props
		add_child(props)
		_props_node = props # PROF24 wsC distance-streamed (see _stream_props)

	if stage >= 2 and stage <= 4:
		if _b12_ps == null:
			_b12_ps = load(B12_PATH) # PROF22 wsC delayed load (see stage 1)
			if _b12_ps == null:
				push_error("CoastalDistrictModule: Failed to load building_12.")
				return
		# 3. Building 12 Corniche hotel row, one block per stage.
		var b12_placements := [
			{"pos": Vector3(-155.2, 0.0, -95.6), "rot_y": 0.0, "scale": Vector3(1.0, 1.0, 1.0)},
			{"pos": Vector3(-98.2, 0.0, -95.6), "rot_y": 0.0, "scale": Vector3(1.04, 1.10, 1.04)},
			{"pos": Vector3(147.8, 0.0, -82.85), "rot_y": 90.0, "scale": Vector3(0.96, 0.94, 0.96)}
		]
		if _bldg_grp == null:
			_bldg_grp = Node3D.new()
			_bldg_grp.name = "UrbanBuildings"
			_bldg_grp.position = _city_off
			add_child(_bldg_grp)
		var i := stage - 2
		var cfg: Dictionary = b12_placements[i]
		var b_inst: Node3D = _b12_ps.instantiate()
		b_inst.name = "Building12_Block_%02d" % i
		b_inst.position = cfg["pos"]
		b_inst.rotation_degrees.y = cfg["rot_y"]
		b_inst.scale = cfg["scale"]
		for ch in b_inst.get_children():
			if ch is MeshInstance3D and ch.mesh != null:
				var ab := (ch as MeshInstance3D).mesh.get_aabb()
				if ab.size.length() < 24.0:
					(ch as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					(ch as MeshInstance3D).visibility_range_end = 85.0
		_bldg_grp.add_child(b_inst)
		_b12_blocks.append(b_inst) # PROF24 wsC follow-up detail streaming
		return
	if stage == 5:
		# 3b. City Program 2 / Phase D — SIGNATURE TOWER: one instance of
		# the tallest tower in BuildingAssetLibrary (sky_d, ~102 m
		# normalised — taller than the marina pack's ~86 m tower), placed
		# at the hotel row's west anchor. NOT Atlanta (a Rehab-pack .scn
		# placed by CityCellBuilder) and not a Financial signature. The
		# library node already carries the Phase A night-window shader.
		var tower_data: Dictionary = BuildingAssetLibrary.build_building_node("sky_d", 460.0, 4, 0, 0, 0) # P7-5 coastal white/aqua
		if not tower_data.is_empty():
			var tower := tower_data["node"] as Node3D
			tower.name = "WaterfrontSignatureTower"
			tower.position = Vector3(-228.0, 0.0, -20.0)
			add_child(tower)

		# 4. Seamless Drivable Ground, Road Bridge & Waterfront Promenade (flush Y = 0.0)
		_build_drivable_ground_and_promenade(_road_b, _city_off)

	if stage == 6:
		# 4b. City Program 2 / Phase D — hotel-row frontage dressing
		# (terraces, entrance canopies, planters, palms, benches) and the
		# marina fleet (batched moored vessels + two GLB yachts).
		_build_hotel_row()
		_build_marina_vessels()

		# 5. Phase A: register the staged buildings' glass materials for
		# the night blend (see _register_district_glass).
		_register_district_glass()

# City Program 2 / Phase A: the staged district scenes (marina,
# building_12, road base) are merged-batch assets whose materials have
# opaque names; the marina pack's glass is "CTECLO" (transliterated
# "steklo"). Any StandardMaterial3D whose name clearly denotes glass /
# windows gets a warm night emission through CityCellBuilder's registry
# with day energy = its current effective emission (0 when emission was
# disabled), so day appearance is unchanged and the glass curtain of
# the marina tower + building_12 blocks lights up after dark. No new
# textures, no new lights.
func _register_district_glass() -> void:
	var seen := {}
	var matched: Array[String] = []
	var stack: Array[Node] = [self]
	while stack.size() > 0:
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh == null:
				continue
			for s in range(mi.mesh.get_surface_count()):
				var m := mi.mesh.surface_get_material(s) as StandardMaterial3D
				if m == null or seen.has(m):
					continue
				seen[m] = true
				var nm := m.resource_name.to_lower()
				if nm.contains("cteclo") or nm.contains("steklo") or nm.contains("glass") or nm.contains("window"):
					var day_e := 0.0
					if m.emission_enabled:
						day_e = m.emission_energy_multiplier
					else:
						m.emission_enabled = true
						m.emission = Color(1.0, 0.82, 0.55)
					CityCellBuilder.register_night_material(m, day_e, 0.9)
					matched.append(m.resource_name)
	print("CoastalDistrictModule PhaseA: registered glass materials: ", matched)

func _sanitize_marina_colliders(marina: Node3D) -> void:
	# Remove broad AABB box colliders in Marina that sit at or below street level (y <= 1.5),
	# so HeroV3 and BikeV2 drive cleanly on our flush DistrictGroundCollider without clipping.
	var sb := marina.get_node_or_null("StaticColliders")
	if sb != null:
		for c in sb.get_children():
			if c is CollisionShape3D and c.shape is BoxShape3D:
				var bs: BoxShape3D = c.shape
				if bs.size.x > 40.0 or bs.size.z > 40.0 or c.position.y < 2.0:
					c.disabled = true

func _hide_marina_water(marina: Node3D) -> void:
	for c in marina.get_children():
		if c is MeshInstance3D and c.mesh != null:
			var mi: MeshInstance3D = c
			var aabb := mi.mesh.get_aabb()
			var mat := mi.get_active_material(0)
			if mat is StandardMaterial3D:
				var sm: StandardMaterial3D = mat
				var rname := sm.resource_name.to_lower()
				if ("water" in rname or "sea" in rname or "ocean" in rname) or (aabb.size.y < 0.6 and aabb.size.x > 80.0 and sm.albedo_color.b > sm.albedo_color.r + 0.08):
					mi.visible = false

func _build_drivable_ground_and_promenade(road_b: AABB, city_off: Vector3) -> void:
	# P6-4: real CC0 asphalt/sidewalk textures (same files as the city
	# builder) instead of flat blue-grey / blown-white planes.
	var asphalt := StandardMaterial3D.new()
	asphalt.albedo_texture = load("res://Assets/City/Realistic/asphalt_albedo.png")
	asphalt.albedo_color = Color(0.94, 0.96, 0.99) # P13 asphalt_02
	asphalt.normal_enabled = true
	asphalt.normal_texture = load("res://Assets/City/Realistic/asphalt_normal.png")
	asphalt.roughness = 0.88
	asphalt.uv1_scale = Vector3(72.0, 36.0, 1.0)
	CityCellBuilder.register_wet_material(asphalt, 1.0) # P11-WS4 wet roads

	var stone := StandardMaterial3D.new()
	stone.albedo_texture = load("res://Assets/CityV2/Textures/city_sidewalk_albedo.png")
	stone.albedo_color = Color(0.92, 0.94, 0.96) # P13 pavement
	stone.normal_enabled = true
	stone.normal_texture = load("res://Assets/City/Realistic/sidewalk_normal.png")
	stone.normal_scale = 0.7
	stone.roughness = 0.82
	stone.uv1_scale = Vector3(76.0, 3.0, 1.0)

	# Continuous drivable asphalt slab spanning all reserved cells (gx=4..7, gz=0..1)
	# Round-10 Fix 1: centred at local x = -50 so the slab spans world
	# x[-600,-200] EXACTLY like the reserved cells. It previously sat 50 m
	# too far east, leaving a 50 m strip at the district's west edge where
	# cars floated on an invisible collider over the open sea plane.
	var deck := MeshInstance3D.new()
	deck.name = "DistrictAsphaltDeck"
	var d_box := BoxMesh.new()
	d_box.size = Vector3(400.0, 0.5, 200.0)
	deck.mesh = d_box
	deck.position = Vector3(-50.0, -0.24, -15.0)
	deck.material_override = asphalt
	add_child(deck)

	# Waterfront promenade along North edge connecting to Marina seawall
	var prom := MeshInstance3D.new()
	prom.name = "DistrictPromenade"
	var p_box := BoxMesh.new()
	p_box.size = Vector3(400.0, 0.6, 14.0)
	prom.mesh = p_box
	prom.position = Vector3(-50.0, -0.20, -108.0)
	prom.material_override = stone
	add_child(prom)

	# Solid drivable StaticBody3D collider flush at Y = 0.01 (layer 1 for HeroV3, BikeV2, TrafficV4)
	# Round-10 Fix 1: depth trimmed 220 -> 200 so the collider ends flush
	# with the deck/promenade north edge (world z = -1000). It previously
	# reached 10 m past the edge over open water, letting cars drive out
	# onto the sea on an invisible floor.
	var sb := StaticBody3D.new()
	sb.name = "DistrictGroundCollider"
	var col := CollisionShape3D.new()
	var cs := BoxShape3D.new()
	cs.size = Vector3(400.0, 1.0, 200.0)
	col.shape = cs
	col.position = Vector3(-50.0, -0.49, -15.0)
	sb.add_child(col)
	add_child(sb)

	# Round-10 Fix 1: sea wall along the promenade's north edge (world
	# z = -1000.6), so vehicles stop at the waterfront with a normal wall
	# response instead of driving onto the water. Collision layers offer no
	# vehicle-only split here (the hero's mask covers the vehicle mask), so
	# the wall is on layer 1 like every other DeepWaterEdge barrier in the
	# project and also stops the hero on foot at the waterline.
	var wall := StaticBody3D.new()
	wall.name = "DistrictSeaWall"
	wall.add_to_group("sea_wall") # P8-B3: hero swims past, cars stop
	var wcol := CollisionShape3D.new()
	var wcs := BoxShape3D.new()
	wcs.size = Vector3(400.0, 3.4, 2.0) # P8-B3 taller: fast cars cannot ramp/tunnel over
	wcol.shape = wcs
	wcol.position = Vector3(-50.0, 1.7, -115.6)
	wall.add_child(wcol)
	add_child(wall)
	# Visible stone curb so the stop reads as a sea wall, not a phantom wall.
	var curb := MeshInstance3D.new()
	curb.name = "DistrictSeaWallCurb"
	var c_box := BoxMesh.new()
	c_box.size = Vector3(400.0, 0.55, 0.7)
	curb.mesh = c_box
	curb.position = Vector3(-50.0, 0.28, -115.4)
	curb.material_override = stone
	add_child(curb)

	_dress_promenade_and_forecourt()

## Round-10 Fix 4: modest dressing for the coastal district's open ground,
## built ONLY from the world's existing Phase 4/5 batched-geometry patterns
## (streetlights, palms, benches, stone bands — same helper shapes and
## palette as CityCellBuilder) so the reserved-cell outskirts stop reading
## as blank planes. Everything is committed as a handful of batched meshes
## (one draw call each) to stay inside the draw-call budget.
func _dress_promenade_and_forecourt() -> void:
	var stone := StandardMaterial3D.new()
	stone.vertex_color_use_as_albedo = true # P6-4 tinted bands/grass/flowers
	stone.albedo_color = Color(0.88, 0.89, 0.90) # P13 promenade stone
	stone.albedo_texture = load("res://Assets/City/Realistic/wall_detail.png")
	stone.uv1_triplanar = true
	stone.uv1_world_triplanar = true
	stone.uv1_scale = Vector3(0.25, 0.25, 0.25)
	stone.roughness = 0.80
	var metal := StandardMaterial3D.new()
	metal.vertex_color_use_as_albedo = true
	metal.albedo_color = Color(0.16, 0.17, 0.19)
	metal.roughness = 0.55
	metal.metallic = 0.60
	var bark := StandardMaterial3D.new()
	bark.albedo_color = Color(0.32, 0.24, 0.17)
	bark.roughness = 0.90
	var frond := StandardMaterial3D.new()
	frond.albedo_texture = load("res://Assets/CityV2/Textures/city_palm_frond_albedo.png")
	frond.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	frond.alpha_scissor_threshold = 0.34
	frond.vertex_color_use_as_albedo = true # P6-2 frond tint
	frond.cull_mode = BaseMaterial3D.CULL_DISABLED
	frond.roughness = 0.85
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.50, 0.38, 0.27) # P13 weathered timber
	wood.albedo_texture = load("res://Assets/City/Realistic/wall_detail.png")
	wood.uv1_triplanar = true
	wood.uv1_world_triplanar = true
	wood.uv1_scale = Vector3(0.8, 0.8, 0.8)
	wood.roughness = 0.80

	var st_m := _dst_begin()
	st_m.set_color(Color.WHITE)
	var st_led := _dst_begin()
	# Phase A: prime the LED batch with a vertex colour (SurfaceTool
	# format lock) — lamp pools mark their vertices dark for the shared
	# LED night shader, exactly as in CityCellBuilder.
	st_led.set_color(Color.WHITE)
	var st_bark := _dst_begin()
	var st_palm := _dst_begin()
	var st_wd := _dst_begin()
	var st_band := _dst_begin()
	st_band.set_color(Color.WHITE)

	# Promenade streetlights (landward edge) + palms (seaward edge) +
	# benches facing the sea, along the full district frontage.
	var lx := -225.0
	while lx <= 125.1:
		_dst_streetlight(st_m, st_led, Vector3(lx, 0.10, -104.0), 90.0, 6.4)
		lx += 35.0
	var px := -235.0
	while px <= 135.1:
		_dst_palm(st_bark, st_palm, Vector3(px, 0.10, -110.5), 1.05)
		px += 46.0
	# Phase D: interleave a second palm rank (+23 m offset) so the
	# Corniche palm rhythm doubles (~23 m spacing) — same batches.
	var px2 := -212.0
	while px2 <= 112.1:
		_dst_palm(st_bark, st_palm, Vector3(px2, 0.10, -110.5), 0.95)
		px2 += 46.0
	for bx in [-200.0, -140.0, -80.0, 40.0, 100.0]:
		_dst_bench(st_wd, st_m, Vector3(bx, 0.10, -106.0), 90.0)
	# Forecourt palms west of the hotel row + palms along the south road.
	var fx := -230.0
	while fx <= -99.9:
		_dst_palm(st_bark, st_palm, Vector3(fx, 0.02, 6.0), 0.95)
		fx += 32.0
	var sx := -225.0
	while sx <= 125.1:
		_dst_palm(st_bark, st_palm, Vector3(sx, 0.02, 60.0), 1.0)
		sx += 50.0
	# Stone ground bands: building forecourt + south-road sidewalk edge, so
	# the big deck planes gain the same ground treatment as the core's
	# sidewalks instead of reading as one blank slab.
	_dst_box(st_band, Transform3D.IDENTITY, Vector3(-165.0, 0.03, 13.0), Vector3(140.0, 0.06, 10.0))
	_dst_box(st_band, Transform3D.IDENTITY, Vector3(-50.0, 0.03, 60.0), Vector3(380.0, 0.06, 5.0))

	# P6-4: grass strips + flower dots + parking/lane paint + puddles
	# + bins so the deck reads as a corniche, not a blank slab.
	# (st_band tinted; density-gated extras for Low tier.)
	var dens: float = CityCellBuilder.dressing_density
	for gx2 in range(-4, 5):
		var cx3 := float(gx2) * 46.0 - 50.0
		st_band.set_color(Color(0.42, 0.72, 0.36))
		_dst_box(st_band, Transform3D.IDENTITY, Vector3(cx3, 0.035, -99.0), Vector3(30.0, 0.07, 4.6))
		_dst_box(st_band, Transform3D.IDENTITY, Vector3(cx3, 0.035, 24.0), Vector3(26.0, 0.07, 4.2))
		if dens > 0.5:
			for fd in range(10):
				var fx2 := cx3 - 13.0 + float(fd) * 2.9
				var fcol: Array[Color] = [Color(1.0, 0.42, 0.62), Color(0.98, 0.30, 0.32), Color(1.02, 0.78, 0.30), Color(0.98, 0.95, 0.90)]
				st_band.set_color(fcol[fd % 4])
				_dst_box(st_band, Transform3D.IDENTITY, Vector3(fx2, 0.10, -99.0 + (1.2 if fd % 2 == 0 else -1.2)), Vector3(0.85, 0.10, 0.85))
	st_band.set_color(Color(0.94, 0.95, 0.96))
	for lx2 in range(-8, 9):
		_dst_box(st_band, Transform3D.IDENTITY, Vector3(float(lx2) * 22.0 - 50.0, 0.025, 42.0), Vector3(7.0, 0.05, 0.32))
		_dst_box(st_band, Transform3D.IDENTITY, Vector3(float(lx2) * 22.0 - 50.0, 0.025, -62.0), Vector3(7.0, 0.05, 0.32))
	for px3 in range(-6, 7):
		_dst_box(st_band, Transform3D.IDENTITY, Vector3(float(px3) * 30.0 - 50.0, 0.025, 78.0), Vector3(0.30, 0.05, 11.0))
	st_band.set_color(Color(0.55, 0.68, 0.85))
	for pud in [Vector3(-150.0, 0.03, -40.0), Vector3(-40.0, 0.03, 30.0), Vector3(70.0, 0.03, -78.0), Vector3(-210.0, 0.03, 66.0)]:
		_dst_box(st_band, Transform3D.IDENTITY, pud, Vector3(9.0, 0.05, 6.0))
	st_band.set_color(Color.WHITE)
	# Litter bins + extra sea-facing benches (activity anchors).
	for bx2 in [-180.0, -110.0, -20.0, 70.0, 120.0]:
		st_m.set_color(Color(0.30, 0.85, 0.48))
		_dst_cylinder(st_m, Vector3(bx2, 0.10, -103.2), 0.32, 0.36, 0.82, 7)
		st_m.set_color(Color.WHITE)
		_dst_bench(st_wd, st_m, Vector3(bx2 + 12.0, 0.10, -106.0), 90.0)
	_dst_commit(st_m, metal, "Dressing_LampPosts", 320.0)
	# Phase A: the promenade lamp heads use the city's shared LED night
	# shader (was a local always-on emissive at 1.2; the shader's day
	# mode is the same warm head look, and pools fade in at night).
	_dst_commit(st_led, CityCellBuilder.get_shared_led_material(), "Dressing_LampHeads", 320.0)
	_dst_commit(st_bark, bark, "Dressing_PalmBark", 300.0)
	_dst_commit(st_palm, frond, "Dressing_PalmFronds", 300.0)
	_dst_commit(st_wd, wood, "Dressing_Benches", 260.0)
	_dst_commit(st_band, stone, "Dressing_StoneBands", 380.0)

func _dst_begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st

func _dst_commit(st: SurfaceTool, mat: Material, node_name: String, vis_end: float) -> void:
	var mesh := st.commit()
	if mesh != null and mesh.get_surface_count() > 0:
		var mi := MeshInstance3D.new()
		mi.name = node_name
		mi.mesh = mesh
		mi.material_override = mat
		var eff_end := vis_end
		if node_name in ["Dressing_PalmFronds", "Dressing_PalmBark",
				"Row_PalmFronds", "Row_PalmBark"]:
			eff_end = maxf(vis_end, 520.0) # P9-WS3 task 5: no palm pop-in
			mi.visibility_range_end_margin = 60.0
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mi.set_meta("p6_vis_base", eff_end)
		mi.visibility_range_end = eff_end * CityCellBuilder.dressing_vis_scale(node_name)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)

# Same box/cylinder/quad appends CityCellBuilder uses for its Phase 4/5
# batches (kept local so the module stays self-contained).
func _dst_box(st: SurfaceTool, xf: Transform3D, local_center: Vector3, size: Vector3) -> void:
	var hx := size.x * 0.5; var hy := size.y * 0.5; var hz := size.z * 0.5
	var faces := [
		[Vector3(0,0,1),  Vector3(-hx,-hy, hz), Vector3( hx,-hy, hz), Vector3( hx, hy, hz), Vector3(-hx, hy, hz)],
		[Vector3(0,0,-1), Vector3( hx,-hy,-hz), Vector3(-hx,-hy,-hz), Vector3(-hx, hy,-hz), Vector3( hx, hy,-hz)],
		[Vector3(1,0,0),  Vector3( hx,-hy, hz), Vector3( hx,-hy,-hz), Vector3( hx, hy,-hz), Vector3( hx, hy, hz)],
		[Vector3(-1,0,0), Vector3(-hx,-hy,-hz), Vector3(-hx,-hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, hy,-hz)],
		[Vector3(0,1,0),  Vector3(-hx, hy, hz), Vector3( hx, hy, hz), Vector3( hx, hy,-hz), Vector3(-hx, hy,-hz)],
		[Vector3(0,-1,0), Vector3(-hx,-hy,-hz), Vector3( hx,-hy,-hz), Vector3( hx,-hy, hz), Vector3(-hx,-hy, hz)],
	]
	for f in faces:
		st.set_normal((xf.basis * f[0]).normalized())
		var p0: Vector3 = xf * (local_center + f[1])
		var p1: Vector3 = xf * (local_center + f[2])
		var p2: Vector3 = xf * (local_center + f[3])
		var p3: Vector3 = xf * (local_center + f[4])
		st.set_uv(Vector2.ZERO); st.add_vertex(p0)
		st.set_uv(Vector2.ZERO); st.add_vertex(p2)
		st.set_uv(Vector2.ZERO); st.add_vertex(p1)
		st.set_uv(Vector2.ZERO); st.add_vertex(p0)
		st.set_uv(Vector2.ZERO); st.add_vertex(p3)
		st.set_uv(Vector2.ZERO); st.add_vertex(p2)

func _dst_cylinder(st: SurfaceTool, base_pos: Vector3, r_bot: float, r_top: float, height: float, sides: int) -> void:
	for i in range(sides):
		var a0 := float(i) * TAU / float(sides)
		var a1 := float(i + 1) * TAU / float(sides)
		var b0 := base_pos + Vector3(cos(a0) * r_bot, 0.0, sin(a0) * r_bot)
		var b1 := base_pos + Vector3(cos(a1) * r_bot, 0.0, sin(a1) * r_bot)
		var t0 := base_pos + Vector3(cos(a0) * r_top, height, sin(a0) * r_top)
		var t1 := base_pos + Vector3(cos(a1) * r_top, height, sin(a1) * r_top)
		var nrm := Vector3(cos((a0 + a1) * 0.5), 0.1, sin((a0 + a1) * 0.5)).normalized()
		st.set_normal(nrm)
		st.set_uv(Vector2.ZERO); st.add_vertex(b0)
		st.set_uv(Vector2.ZERO); st.add_vertex(t1)
		st.set_uv(Vector2.ZERO); st.add_vertex(b1)
		st.set_uv(Vector2.ZERO); st.add_vertex(b0)
		st.set_uv(Vector2.ZERO); st.add_vertex(t0)
		st.set_uv(Vector2.ZERO); st.add_vertex(t1)

func _dst_quad(st: SurfaceTool, xf: Transform3D, w: float, h: float) -> void:
	var hw := w * 0.5; var hh := h * 0.5
	var p0: Vector3 = xf * Vector3(-hw, -hh, 0.0)
	var p1: Vector3 = xf * Vector3(hw, -hh, 0.0)
	var p2: Vector3 = xf * Vector3(hw, hh, 0.0)
	var p3: Vector3 = xf * Vector3(-hw, hh, 0.0)
	st.set_normal((xf.basis * Vector3(0, 0, 1)).normalized())
	st.set_uv(Vector2(0, 1)); st.add_vertex(p0)
	st.set_uv(Vector2(1, 0)); st.add_vertex(p2)
	st.set_uv(Vector2(1, 1)); st.add_vertex(p1)
	st.set_uv(Vector2(0, 1)); st.add_vertex(p0)
	st.set_uv(Vector2(0, 0)); st.add_vertex(p3)
	st.set_uv(Vector2(1, 0)); st.add_vertex(p2)

func _dst_palm(st_bark: SurfaceTool, st_palm: SurfaceTool, pos: Vector3, sc: float) -> void:
	# P6-2 mirror of CityCellBuilder palm: two-tier crown, coconuts, rings.
	var seed_hash := fmod(absf(pos.x * 0.37 + pos.z * 0.53), 1.0)
	var varied_sc := sc * (0.85 + seed_hash * 0.35)
	var lean_ang := seed_hash * TAU
	var lean_dir := Vector3(cos(lean_ang), 0.0, sin(lean_ang))
	var seg_h := 2.4 * varied_sc
	var p0 := pos
	var p1 := pos + Vector3(0.0, seg_h, 0.0) + lean_dir * (0.28 * varied_sc)
	var p2 := pos + Vector3(0.0, seg_h * 2.0, 0.0) + lean_dir * (0.72 * varied_sc)
	_dst_cylinder(st_bark, p0, 0.27 * varied_sc, 0.21 * varied_sc, seg_h, 7)
	_dst_cylinder(st_bark, p1, 0.21 * varied_sc, 0.17 * varied_sc, seg_h, 7)
	_dst_cylinder(st_bark, p2, 0.17 * varied_sc, 0.13 * varied_sc, seg_h * 0.8, 7)
	for ri in range(4):
		var rp := pos + lean_dir * (0.14 * float(ri) * varied_sc) + Vector3(0.0, (0.9 + float(ri) * 1.45) * varied_sc, 0.0)
		_dst_cylinder(st_bark, rp, (0.29 - float(ri) * 0.03) * varied_sc, (0.29 - float(ri) * 0.03) * varied_sc, 0.10 * varied_sc, 7)
	var crown := p2 + Vector3(0.0, seg_h * 0.8, 0.0)
	for ci in range(3):
		var ca := seed_hash * TAU + float(ci) * 2.1
		_dst_box(st_bark, Transform3D.IDENTITY, crown + Vector3(cos(ca) * 0.30 * sc, -0.28 * sc, sin(ca) * 0.30 * sc), Vector3(0.34, 0.38, 0.34) * sc)
	for tier in range(2):
		var count := 6 if tier == 0 else 5
		var pitch := 64.0 if tier == 0 else 38.0
		var flen := 3.7 if tier == 0 else 3.3
		for k in range(count):
			var yaw := float(k) * (360.0 / float(count)) + float(tier) * 33.0 + seed_hash * 40.0
			var bright := 0.84 + fmod(absf(pos.x * 2.3 + float(k * 3 + tier) * 13.7), 1.0) * 0.32
			st_palm.set_color(Color(0.94 * bright, 1.04 * bright, 0.88 * bright))
			var b := Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(pitch))
			var frond_xf := Transform3D(b, crown + b * Vector3(0.0, flen * 0.42 * sc, 0.0))
			_dst_quad(st_palm, frond_xf, 2.6 * sc, flen * sc)
	st_palm.set_color(Color.WHITE)

func _dst_streetlight(st_m: SurfaceTool, st_led: SurfaceTool, pos: Vector3, rot_y: float, height: float) -> void:
	var lxf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), pos)
	_dst_box(st_m, lxf, Vector3(0.0, 0.25, 0.0), Vector3(0.42, 0.50, 0.42))
	_dst_cylinder(st_m, pos + Vector3(0.0, 0.50, 0.0), 0.16, 0.10, height - 0.50, 6)
	_dst_box(st_m, lxf, Vector3(1.15, height - 0.12, 0.0), Vector3(2.3, 0.12, 0.12))
	_dst_box(st_m, lxf, Vector3(0.70, height - 0.35, 0.0), Vector3(1.1, 0.08, 0.08))
	_dst_box(st_m, lxf, Vector3(2.15, height - 0.10, 0.0), Vector3(0.95, 0.12, 0.38))
	_dst_box(st_led, lxf, Vector3(2.15, height - 0.17, 0.0), Vector3(0.85, 0.04, 0.30))
	_dst_box(st_m, lxf, Vector3(-0.55, height * 0.52, 0.0), Vector3(0.95, 0.08, 0.08))
	_dst_box(st_led, lxf, Vector3(-0.95, height * 0.52 - 0.06, 0.0), Vector3(0.35, 0.04, 0.22))
	# Phase A: warm pools under both heads (same LED batch, no extra
	# draw call) — mirrors CityCellBuilder._append_streetlight.
	var pool_scale := clampf(height / 8.0, 0.7, 1.4)
	_dst_light_pool(st_led, lxf * Vector3(2.15, 0.035, 0.0), rot_y, Vector2(3.4, 4.6) * pool_scale)
	_dst_light_pool(st_led, lxf * Vector3(-0.95, 0.035, 0.0), rot_y, Vector2(1.9, 2.4) * pool_scale)

# Phase A: local copy of CityCellBuilder._append_light_pool (the module
# keeps its append helpers local by design).
func _dst_light_pool(st_led: SurfaceTool, centre: Vector3, rot_y: float, extents: Vector2) -> void:
	var b := Basis(Vector3.UP, deg_to_rad(rot_y))
	var hx := extents.x
	var hz := extents.y
	var p0 := centre + b * Vector3(-hx, 0.0, -hz)
	var p1 := centre + b * Vector3(hx, 0.0, -hz)
	var p2 := centre + b * Vector3(hx, 0.0, hz)
	var p3 := centre + b * Vector3(-hx, 0.0, hz)
	st_led.set_color(CityCellBuilder.POOL_MARKER_COLOR)
	st_led.set_normal(Vector3.UP)
	# Winding (p0,p1,p2)/(p0,p2,p3): faces +Y (see CityCellBuilder note).
	st_led.set_uv(Vector2(0.0, 1.0))
	st_led.add_vertex(p0)
	st_led.set_uv(Vector2(1.0, 1.0))
	st_led.add_vertex(p1)
	st_led.set_uv(Vector2(1.0, 0.0))
	st_led.add_vertex(p2)
	st_led.set_uv(Vector2(0.0, 1.0))
	st_led.add_vertex(p0)
	st_led.set_uv(Vector2(1.0, 0.0))
	st_led.add_vertex(p2)
	st_led.set_uv(Vector2(0.0, 0.0))
	st_led.add_vertex(p3)
	st_led.set_color(Color.WHITE)

func _dst_bench(st_wd: SurfaceTool, st_m: SurfaceTool, pos: Vector3, rot_y: float) -> void:
	var b_xf := Transform3D(Basis(Vector3.UP, deg_to_rad(rot_y)), pos)
	for s in range(4):
		_dst_box(st_wd, b_xf, Vector3(-0.24 + float(s) * 0.16, 0.46, 0.0), Vector3(0.12, 0.04, 2.3))
	for b in range(3):
		_dst_box(st_wd, b_xf, Vector3(-0.36, 0.62 + float(b) * 0.15, 0.0), Vector3(0.04, 0.11, 2.3))
	for end_z in [-0.95, 0.95]:
		_dst_box(st_m, b_xf, Vector3(0.0, 0.23, end_z), Vector3(0.65, 0.46, 0.08))
		_dst_box(st_m, b_xf, Vector3(-0.36, 0.55, end_z), Vector3(0.08, 0.55, 0.08))
		_dst_box(st_m, b_xf, Vector3(-0.05, 0.62, end_z), Vector3(0.55, 0.06, 0.08))

## City Program 2 / Phase D — hotel-row frontage dressing: stone
## terrace bands along the row's shared front line (z = -36..-27,
## skipping the marina frontage, which keeps its own plaza), entrance
## canopies with LED strips + Phase A light pools, stone planters,
## a palm rank and sea-facing benches. Same batched-helper language
## as the round-10 promenade dressing; all geometry rides six batch
## meshes south of the promenade.
func _build_hotel_row() -> void:
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.88, 0.89, 0.90) # P13 promenade stone
	stone.albedo_texture = load("res://Assets/City/Realistic/wall_detail.png")
	stone.uv1_triplanar = true
	stone.uv1_world_triplanar = true
	stone.uv1_scale = Vector3(0.25, 0.25, 0.25)
	stone.roughness = 0.80
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.16, 0.17, 0.19)
	metal.roughness = 0.55
	metal.metallic = 0.60
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.50, 0.38, 0.27) # P13 weathered timber
	wood.albedo_texture = load("res://Assets/City/Realistic/wall_detail.png")
	wood.uv1_triplanar = true
	wood.uv1_world_triplanar = true
	wood.uv1_scale = Vector3(0.8, 0.8, 0.8)
	wood.roughness = 0.80
	var bark := StandardMaterial3D.new()
	bark.albedo_color = Color(0.32, 0.24, 0.17)
	bark.roughness = 0.90
	var frond := StandardMaterial3D.new()
	frond.albedo_texture = load("res://Assets/CityV2/Textures/city_palm_frond_albedo.png")
	frond.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	frond.alpha_scissor_threshold = 0.34
	frond.vertex_color_use_as_albedo = true # P6-2 frond tint
	frond.cull_mode = BaseMaterial3D.CULL_DISABLED
	frond.roughness = 0.85

	var st_stone := _dst_begin()
	var st_metal := _dst_begin()
	var st_wood := _dst_begin()
	var st_led := _dst_begin()
	st_led.set_color(Color.WHITE)
	var st_bark := _dst_begin()
	var st_frond := _dst_begin()

	# Terrace bands (west + east segments; marina frontage untouched).
	_dst_box(st_stone, Transform3D.IDENTITY, Vector3(-168.5, 0.03, -31.5), Vector3(153.0, 0.06, 9.0))
	_dst_box(st_stone, Transform3D.IDENTITY, Vector3(126.0, 0.03, -31.5), Vector3(38.0, 0.06, 9.0))

	# Entrance canopies on the shared front line (z = -30): signature
	# tower (wider slab), the two west hotels, the east end-cap hotel.
	_hotel_canopy(st_stone, st_metal, st_led, -228.0, 11.0)
	_hotel_canopy(st_stone, st_metal, st_led, -175.0, 10.0)
	_hotel_canopy(st_stone, st_metal, st_led, -118.0, 10.0)
	_hotel_canopy(st_stone, st_metal, st_led, 128.0, 10.0)

	# Palm rank seaward of the terrace + sea-facing terrace benches.
	for pxr in [-205.0, -148.0, -62.0, -8.0, 46.0, 100.0]:
		_dst_palm(st_bark, st_frond, Vector3(pxr, 0.02, -38.5), 1.0)
	for bxr in [-160.0, -95.0, 115.0]:
		_dst_bench(st_wood, st_metal, Vector3(bxr, 0.06, -33.3), 90.0)

	_dst_commit(st_stone, stone, "Row_Terrace", 380.0)
	_dst_commit(st_metal, metal, "Row_CanopyMetal", 320.0)
	_dst_commit(st_wood, wood, "Row_Benches", 260.0)
	_dst_commit(st_led, CityCellBuilder.get_shared_led_material(), "Row_CanopyLED", 320.0)
	_dst_commit(st_bark, bark, "Row_PalmBark", 300.0)
	_dst_commit(st_frond, frond, "Row_PalmFronds", 300.0)

func _hotel_canopy(st_stone: SurfaceTool, st_metal: SurfaceTool, st_led: SurfaceTool, cx: float, w: float) -> void:
	# Stone slab over the entrance (front line z = -30), four posts,
	# an LED strip under the seaward edge with its Phase A pool, and
	# stone planters flanking the door.
	_dst_box(st_stone, Transform3D.IDENTITY, Vector3(cx, 3.60, -32.2), Vector3(w, 0.25, 4.6))
	for ox in [-w * 0.5 + 0.5, w * 0.5 - 0.5]:
		for oz in [-34.0, -30.4]:
			_dst_box(st_metal, Transform3D.IDENTITY, Vector3(cx + ox, 1.80, oz), Vector3(0.18, 3.60, 0.18))
	_dst_box(st_led, Transform3D.IDENTITY, Vector3(cx, 3.44, -33.6), Vector3(w - 1.0, 0.05, 0.40))
	_dst_light_pool(st_led, Vector3(cx, 0.045, -32.2), 0.0, Vector2(w * 0.55, 3.2))
	for ox in [-w * 0.5 - 1.6, w * 0.5 + 1.6]:
		_dst_box(st_stone, Transform3D.IDENTITY, Vector3(cx + ox, 0.28, -31.5), Vector3(1.8, 0.55, 0.9))

# City Program 2 / Phase D — the district marina fleet. The moored
# vessels reuse the Grand Marina's vessel geometry (CoastalCellBuilder
# ._append_moored_vessel: motor yacht / sailboat / tourist cruiser)
# and its GPU wave-bobbing boat shader, merged into ONE vertex-colour
# batch moored along the sea wall, north of the promenade and clear
# of the wall (wall face at local z = -116.2; nearest hull edge is
# ~9 m further north). Two instances of the project's GLB yacht
# (Frickie's, the same asset Task17_24 moors at the Grand Marina)
# anchor off the west end of the frontage.
const VESSEL_SHADER_CODE := """
shader_type spatial;
render_mode cull_back, specular_schlick_ggx;
uniform float metallic_val = 0.20;
uniform float rough_val = 0.22;
void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float heave = sin(wp.x * 0.085 + wp.z * 0.042 + TIME * 0.95) * 0.040
				+ cos(wp.z * 0.095 - wp.x * 0.035 + TIME * 0.80) * 0.035;
	VERTEX.y += heave;
}
void fragment() {
	ALBEDO = COLOR.rgb;
	METALLIC = metallic_val;
	ROUGHNESS = rough_val;
}
"""
const YACHT_PATH := "res://Assets/CityV2_Rehab/Experimental/frickies_yacht_opt.scn"
const VSL_HULL := Color(0.95, 0.96, 0.98)
const VSL_TRIM := Color(0.10, 0.22, 0.36)
const VSL_ACCENT := Color(0.85, 0.62, 0.22)
const VSL_SAIL := Color(0.98, 0.95, 0.88)

func _build_marina_vessels() -> void:
	var st := _dst_begin()
	st.set_color(Color.WHITE)
	_dst_vessel(st, Vector3(-95.0, -0.35, -128.0), 90.0, 0)
	_dst_vessel(st, Vector3(-45.0, -0.35, -131.0), -90.0, 1)
	_dst_vessel(st, Vector3(5.0, -0.35, -127.0), 90.0, 0)
	_dst_vessel(st, Vector3(55.0, -0.35, -132.0), -90.0, 1)
	_dst_vessel(st, Vector3(108.0, -0.35, -130.0), 90.0, 2)
	var vmat := ShaderMaterial.new()
	var vsh := Shader.new()
	vsh.code = VESSEL_SHADER_CODE
	vmat.shader = vsh
	_dst_commit(st, vmat, "WaterfrontVessels", 420.0)

	var cfgs := [
		{"pos": Vector3(-195.0, 0.0, -160.0), "yaw": 18.0},
		{"pos": Vector3(-230.0, 0.0, -190.0), "yaw": -12.0},
	]
	for i in range(cfgs.size()):
		var cfg: Dictionary = cfgs[i]
		var holder := Node3D.new()
		holder.name = "WaterfrontYacht_%02d" % (i + 1)
		holder.position = cfg["pos"]
		holder.rotation_degrees.y = cfg["yaw"]
		add_child(holder)
		var inst := _spawn_yacht(holder)
		_yacht_entries.append({"holder": holder, "inst": inst})

## PROF14 WS-B: yacht instance spawn, shared by first build and the
## distance-streaming rebuild in _stream_fleet.
func _spawn_yacht(holder: Node3D) -> Node3D:
	var yacht_ps: PackedScene = load(YACHT_PATH)
	if yacht_ps == null:
		push_error("CoastalDistrictModule: Frickie yacht failed to load.")
		return null
	var inst := yacht_ps.instantiate() as Node3D
	holder.add_child(inst)
	# Same normalisation as Task17_24's Grand Marina yacht:
	# uniform scale to 11.5 m overall height, centred on the
	# mooring point, then sunk 1.35 m so the hull sits in the
	# water (water plane at y = -0.42).
	var ab := _yacht_true_aabb(inst)
	if ab.size.y > 0.001:
		inst.scale = Vector3.ONE * (11.5 / ab.size.y)
		ab = _yacht_true_aabb(inst)
		inst.position = Vector3(-ab.get_center().x, -ab.position.y - 1.35, -ab.get_center().z)
	var stack: Array[Node] = [inst]
	while stack.size() > 0:
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D:
			(n as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			(n as MeshInstance3D).visibility_range_end = 210.0
	return inst

func _vsl_box(st: SurfaceTool, col: Color, xf: Transform3D, center: Vector3, size: Vector3) -> void:
	st.set_color(col)
	_dst_box(st, xf, center, size)

## Module-local copy of CoastalCellBuilder._append_moored_vessel
## (0 = Luxury Motor Yacht, 1 = Sailing Yacht, 2 = Tourist Cruiser),
## with the hull/trim/accent batches folded into one vertex-colour
## batch (colours match the Grand Marina's hull/trim shader values).
func _dst_vessel(st: SurfaceTool, pos: Vector3, yaw_deg: float, v_type: int) -> void:
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), pos)
	match v_type:
		0: # Sculpted Luxury Motor Yacht (~15m)
			_vsl_box(st, VSL_HULL, xf, Vector3(0.0, 0.55, 0.4), Vector3(3.8, 1.1, 10.2))
			_vsl_box(st, VSL_HULL, xf, Vector3(0.0, 0.25, 5.9), Vector3(3.4, 0.4, 1.4))
			_vsl_box(st, VSL_HULL, xf, Vector3(0.0, 0.65, -5.8), Vector3(2.8, 1.1, 2.6))
			_vsl_box(st, VSL_HULL, xf, Vector3(0.0, 0.74, -7.8), Vector3(1.5, 1.0, 1.8))
			_vsl_box(st, VSL_TRIM, xf, Vector3(0.0, 1.38, 0.5), Vector3(3.0, 0.72, 6.2))
			_vsl_box(st, VSL_TRIM, xf, Vector3(0.0, 1.32, -3.1), Vector3(2.2, 0.62, 1.5))
			_vsl_box(st, VSL_HULL, xf, Vector3(0.0, 1.92, 1.0), Vector3(2.6, 0.36, 4.6))
			_vsl_box(st, VSL_HULL, xf, Vector3(0.0, 2.55, 2.8), Vector3(2.4, 0.90, 0.35))
			_vsl_box(st, VSL_ACCENT, xf, Vector3(0.0, 1.35, 5.5), Vector3(2.4, 0.20, 0.16))
		1: # Sculpted Sailing Yacht (~13m) with mast, boom & triangular sails
			_vsl_box(st, VSL_HULL, xf, Vector3(0.0, 0.48, 0.2), Vector3(3.2, 0.96, 8.8))
			_vsl_box(st, VSL_HULL, xf, Vector3(0.0, 0.56, -4.9), Vector3(2.2, 0.92, 2.2))
			_vsl_box(st, VSL_HULL, xf, Vector3(0.0, 0.64, -6.5), Vector3(1.1, 0.85, 1.4))
			_vsl_box(st, VSL_TRIM, xf, Vector3(0.0, 1.15, 0.4), Vector3(2.2, 0.48, 3.8))
			_vsl_box(st, VSL_TRIM, xf, Vector3(0.0, 5.9, -0.4), Vector3(0.16, 10.0, 0.16))
			_vsl_box(st, VSL_TRIM, xf, Vector3(0.0, 2.1, 1.6), Vector3(0.12, 0.12, 4.0))
			var m0 := xf * Vector3(0.0, 2.2, -0.3)
			var m1 := xf * Vector3(0.0, 10.6, -0.3)
			var m2 := xf * Vector3(0.0, 2.2, 3.4)
			st.set_color(VSL_SAIL)
			st.set_normal((xf.basis * Vector3(1, 0, 0)).normalized())
			st.add_vertex(m0); st.add_vertex(m1); st.add_vertex(m2)
			st.set_normal((xf.basis * Vector3(-1, 0, 0)).normalized())
			st.add_vertex(m0); st.add_vertex(m2); st.add_vertex(m1)
		2: # Multi-Deck Tourist Passenger Cruiser (~25m)
			_vsl_box(st, VSL_HULL, xf, Vector3(0.0, 0.9, 0.0), Vector3(6.4, 1.8, 18.0))
			_vsl_box(st, VSL_HULL, xf, Vector3(0.0, 1.0, -10.4), Vector3(4.2, 1.7, 3.8))
			_vsl_box(st, VSL_HULL, xf, Vector3(0.0, 1.08, -12.8), Vector3(2.0, 1.5, 2.0))
			_vsl_box(st, VSL_TRIM, xf, Vector3(0.0, 2.35, 0.5), Vector3(5.4, 1.25, 13.0))
			_vsl_box(st, VSL_HULL, xf, Vector3(0.0, 3.15, 0.5), Vector3(5.8, 0.35, 13.8))
			_vsl_box(st, VSL_TRIM, xf, Vector3(0.0, 3.85, -2.5), Vector3(4.2, 1.1, 4.8))
			_vsl_box(st, VSL_ACCENT, xf, Vector3(0.0, 3.38, 4.5), Vector3(4.8, 0.18, 6.2))

## Vertex-exact AABB of a staged scene in its parent's space (same
## method as Task17_24_ExperimentalRehab._true_world_aabb).
func _yacht_true_aabb(root_node: Node3D) -> AABB:
	var box := AABB()
	var first := true
	var stack: Array[Dictionary] = [{"node": root_node, "xf": root_node.transform}]
	while not stack.is_empty():
		var item: Dictionary = stack.pop_back()
		var n: Node = item["node"]
		var xf: Transform3D = item["xf"]
		for c in n.get_children():
			var cxf := xf * (c as Node3D).transform if c is Node3D else xf
			stack.append({"node": c, "xf": cxf})
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mi := n as MeshInstance3D
			for s in range(mi.mesh.get_surface_count()):
				var arr := mi.mesh.surface_get_arrays(s)
				var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				for v in verts:
					var wv := xf * v
					if first:
						box = AABB(wv, Vector3.ZERO); first = false
					else:
						box = box.expand(wv)
	return box

func _compute_local_aabb(root: Node3D) -> AABB:
	var box := AABB()
	var first := true
	var stack: Array[Node] = [root]
	while stack.size() > 0:
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D and n.mesh != null:
			var mi: MeshInstance3D = n
			var ab := mi.transform * mi.mesh.get_aabb()
			if first:
				box = ab; first = false
			else:
				box = box.merge(ab)
	return box

func _replace_marina_lowpoly_cars(marina: Node3D) -> void:
	var batch: MeshInstance3D = marina.get_node_or_null("MergedBatch_08")
	if batch == null or batch.mesh == null or batch.mesh.get_surface_count() == 0:
		return

	var arr: Array = batch.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idxs: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr.size() > Mesh.ARRAY_INDEX and arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if verts.is_empty():
		return
	var tri_count: int = int(idxs.size() / 3) if not idxs.is_empty() else int(verts.size() / 3)

	var vmap: Dictionary = {}
	var parent := PackedInt32Array()
	parent.resize(verts.size())
	for i in range(verts.size()):
		var v := verts[i]
		var key := "%d_%d_%d" % [int(round(v.x * 20.0)), int(round(v.y * 20.0)), int(round(v.z * 20.0))]
		if vmap.has(key):
			parent[i] = vmap[key]
		else:
			vmap[key] = i
			parent[i] = i

	for t in range(tri_count):
		var i0 := idxs[t * 3] if not idxs.is_empty() else t * 3
		var i1 := idxs[t * 3 + 1] if not idxs.is_empty() else t * 3 + 1
		var i2 := idxs[t * 3 + 2] if not idxs.is_empty() else t * 3 + 2
		_uf_union(parent, i0, i1)
		_uf_union(parent, i0, i2)

	var boxes: Dictionary = {}
	for t in range(tri_count):
		var i0 := idxs[t * 3] if not idxs.is_empty() else t * 3
		var i1 := idxs[t * 3 + 1] if not idxs.is_empty() else t * 3 + 1
		var i2 := idxs[t * 3 + 2] if not idxs.is_empty() else t * 3 + 2
		var r := _uf_find(parent, i0)
		if not boxes.has(r):
			boxes[r] = AABB(verts[i0], Vector3.ZERO)
		var ab: AABB = boxes[r]
		boxes[r] = ab.expand(verts[i0]).expand(verts[i1]).expand(verts[i2])

	var car_roots: Dictionary = {}
	var spots: Array[Dictionary] = []
	for r in boxes.keys():
		var ab: AABB = boxes[r]
		var sz := ab.size
		var max_h := maxf(sz.x, sz.z)
		var min_h := minf(sz.x, sz.z)
		if max_h >= 2.8 and max_h <= 7.2 and min_h >= 1.2 and min_h <= 4.3 and sz.y >= 0.9 and sz.y <= 3.0:
			car_roots[r] = true
			var c := ab.get_center()
			var yaw := 90.0 if sz.x > sz.z else 0.0
			spots.append({"pos": Vector3(c.x, 0.0, c.z), "yaw": yaw})

	if car_roots.is_empty():
		return

	# Also remove detached wheel/mirror/plate islands belonging to those cars
	for r in boxes.keys():
		if car_roots.has(r):
			continue
		var ab: AABB = boxes[r]
		var c := ab.get_center()
		for sp in spots:
			var p: Vector3 = sp["pos"]
			if Vector2(c.x - p.x, c.z - p.z).length() <= 3.5:
				car_roots[r] = true
				break

	# Rebuild MergedBatch_08 without the 12 low-poly car islands (keeps curbs & planters intact)
	var old_mat: Material = batch.get_active_material(0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr.size() > Mesh.ARRAY_NORMAL and arr[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr.size() > Mesh.ARRAY_TEX_UV and arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	for t in range(tri_count):
		var i0 := idxs[t * 3] if not idxs.is_empty() else t * 3
		if car_roots.has(_uf_find(parent, i0)):
			continue
		for k in range(3):
			var vi := idxs[t * 3 + k] if not idxs.is_empty() else t * 3 + k
			if vi < normals.size(): st.set_normal(normals[vi])
			if vi < uvs.size(): st.set_uv(uvs[vi])
			st.add_vertex(verts[vi])
	var new_mesh := st.commit()
	if new_mesh.get_surface_count() > 0:
		if old_mat:
			new_mesh.surface_set_material(0, old_mat)
		batch.mesh = new_mesh
	else:
		batch.mesh = null
		batch.visible = false

	# Spawn realistic Coastal/Marina static decorative vehicles at those exact parking spots
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261203
	var coastal_pool := ["luxury", "sports", "supercar", "suv", "sedan", "economy", "taxi", "pickup", "delivery", "suv", "luxury", "sports"]
	var parked_root := Node3D.new()
	parked_root.name = "CoastalParkedFleet"
	marina.add_child(parked_root)

	for idx in range(spots.size()):
		var sp := spots[idx]
		var cat: String = coastal_pool[idx % coastal_pool.size()]
		var car_rng := RandomNumberGenerator.new()
		car_rng.seed = 20261203 + idx * 7919
		var vis := FleetRegistry.build_normalized_vehicle(cat, false, car_rng, true)
		var holder := StaticBody3D.new()
		holder.name = "StaticCoastalCar_%02d_%s" % [idx, cat]
		holder.position = sp["pos"]
		holder.rotation_degrees.y = sp["yaw"]
		holder.add_to_group("enterable_static_cars")
		holder.set_meta("car_cat", cat)
		holder.set_meta("car_name", str(FleetRegistry.get_car_spec(cat)["name"]))
		var col := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = FleetRegistry.get_car_spec(cat)["col"]
		col.shape = bs
		col.position = Vector3(0.0, bs.size.y * 0.5, 0.0)
		holder.add_child(col)
		holder.add_child(vis)
		# PROF13 WS-G: CoastalParkedFleet is 1654 of MarinaDistrict's
		# 1680 surfaces and had no visibility range at all — every
		# parked car drew from anywhere in the district (coastal draw
		# 3763, citywide worst). 210 m matches the yachts' range; a
		# parked car is sub-readable beyond it at gameplay distances.
		_set_visibility_range(vis, 210.0)
		parked_root.add_child(holder)
		_fleet_entries.append({"holder": holder, "vis": vis, "cat": cat,
			"is_bike": false, "seed": 20261203 + idx * 7919, "taken": false,
			"spot_world": DISTRICT_WORLD_POS + Vector3(0.0, 0.0, -75.0) + Vector3(sp["pos"].x, 0.0, sp["pos"].z)})
		static_replaced_count += 1

	# Add 5 realistic static parked motorcycles along Marina plaza edge (clear of sidewalks & lanes)
	var bike_spots := [
		{"cat": "sport", "pos": Vector3(-36.2, 0.0, 42.6), "yaw": 0.0},
		{"cat": "street", "pos": Vector3(-25.2, 0.0, 42.6), "yaw": 0.0},
		{"cat": "cruiser", "pos": Vector3(-23.5, 0.0, 42.6), "yaw": 0.0},
		{"cat": "scooter", "pos": Vector3(-42.5, 0.0, 108.0), "yaw": 90.0},
		{"cat": "police_bike", "pos": Vector3(-62.5, 0.0, 56.8), "yaw": 0.0}
	]
	for b_idx in range(bike_spots.size()):
		var bsp: Dictionary = bike_spots[b_idx]
		var bike_rng := RandomNumberGenerator.new()
		bike_rng.seed = 20261311 + b_idx * 104729
		var bvis := FleetRegistry.build_normalized_vehicle(str(bsp["cat"]), true, bike_rng, false)
		var bholder := StaticBody3D.new()
		bholder.name = "StaticCoastalBike_%02d_%s" % [b_idx, bsp["cat"]]
		bholder.position = bsp["pos"]
		bholder.rotation_degrees.y = float(bsp["yaw"])
		var bcol := CollisionShape3D.new()
		var bbs := BoxShape3D.new()
		bbs.size = Vector3(0.85, 1.15, 2.2)
		bcol.shape = bbs
		bcol.position = Vector3(0.0, 0.58, 0.0)
		bholder.add_child(bcol)
		bholder.add_child(bvis)
		_set_visibility_range(bvis, 160.0) # PROF13 WS-G, see cars above
		parked_root.add_child(bholder)
		_fleet_entries.append({"holder": bholder, "vis": bvis, "cat": str(bsp["cat"]),
			"is_bike": true, "seed": 20261311 + b_idx * 104729, "taken": false,
			"spot_world": DISTRICT_WORLD_POS + Vector3(0.0, 0.0, -75.0) + Vector3(bsp["pos"].x, 0.0, bsp["pos"].z)})
		static_added_bikes_count += 1

## PROF13 WS-G: visibility_range_end on every mesh under a holder.
func _set_visibility_range(holder: Node3D, range_end: float) -> void:
	var stack: Array[Node] = [holder]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for ch in n.get_children():
			stack.append(ch)
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.visibility_range_end <= 0.0 or mi.visibility_range_end > range_end:
				mi.visibility_range_end = range_end
				mi.visibility_range_end_margin = 25.0

func _uf_find(p: PackedInt32Array, x: int) -> int:
	while p[x] != x:
		p[x] = p[p[x]]
		x = p[x]
	return x

func _uf_union(p: PackedInt32Array, a: int, b: int) -> void:
	var ra := _uf_find(p, a)
	var rb := _uf_find(p, b)
	if ra != rb:
		p[rb] = ra
