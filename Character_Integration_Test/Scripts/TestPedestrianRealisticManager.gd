extends Node3D

## Isolated test pedestrian manager using realistic CHR-M02.glb & CHR-C04.glb models.
## Mirrors PedestrianManager's sidewalk navigation & TrafficV4 compatibility without modifying CityV2/V3/V4.

const SPAWN_MIN_DIST: float = 22.0
const SPAWN_MAX_DIST: float = 98.0
const RECYCLE_RADIUS: float = 108.0
const AI_SLICE_GROUPS: int = 3
## City Program 2 / Phase C: pool 22 -> 30 (+36%) for a modest density
## lift in the core districts. All 30 agents instance the same 3 shared
## models, so no new textures are loaded; the peripheral-district cap and
## the FPS-protective caps below keep their existing philosophy.
const MAX_REALISTIC_PEDS: int = 30

@export var active_ped_target: int = 30
@export var optimize_textures: bool = false
@export var enable_nathan_pedestrian: bool = true
@export var streamer_path: NodePath = NodePath("../CityStreamerV2")
@export var bike_path: NodePath = NodePath("../BikeV2")
@export var traffic_path: NodePath = NodePath("../TrafficManagerV4")

class PoolWrapper extends RefCounted:
	var items: Array = []
	func get_all() -> Array:
		return items

var _streamer = null
var _bike: Node3D = null
var _focus_anchor: Node3D = null
var _traffic = null
var _grid: CityGridData = null
var _pool: PoolWrapper = PoolWrapper.new()
var _rng := RandomNumberGenerator.new()
var _slice_index: int = 0
var _spawn_cooldown: float = 0.0
# Polish item 1: initial ped activations staged over the first frames
# behind the loading overlay (was: up to ~8 skinned model builds inside
# _ready). Same spawn logic/RNG order, one attempt per frame; the
# normal FPS-gated ramp takes over once boot completes.
var _boot_done: bool = false
var _boot_fails: int = 0
# Polish2 item4/6: prebuild pool models during loading (one per frame)
# so first-activation skinned-model builds do not land in play. Capped
# at 16: prebuilding all 30 measured +~37 MB residency (450 MB cap);
# spawns beyond 16 already ramp one per 0.08 s in _process.
const _PREBUILD_CAP: int = 16
var _prebuild_idx: int = 0
const _BOOT_TARGET: int = 8 # what the old synchronous loop reached at spawn

var total_spawns: int = 0
var total_recycles: int = 0

class RealisticPedAgent extends Node3D:
	# Phase 6 (Life): per-agent outfit tints. Clothing surfaces are matched
	# by material-name keywords from the CHR models; skin/face/hair and the
	# single-material Nathan model (no keyword match) stay untouched.
	const TOP_TINTS: Array[Color] = [
		Color(1.0, 1.0, 1.0), Color(0.72, 0.78, 0.92), Color(0.92, 0.80, 0.66),
		Color(0.66, 0.80, 0.70), Color(0.88, 0.66, 0.62), Color(0.78, 0.72, 0.88),
	]
	const BOTTOM_TINTS: Array[Color] = [
		Color(1.0, 1.0, 1.0), Color(0.80, 0.74, 0.62), Color(0.62, 0.68, 0.80),
		Color(0.72, 0.72, 0.72), Color(0.84, 0.78, 0.70), Color(0.58, 0.62, 0.58),
	]
	const TOP_KEYS: Array[String] = ["shirt", "uniform"]
	const BOTTOM_KEYS: Array[String] = ["trousers", "shorts", "loafer", "horsebit", "shoes", "boot"]

	# Round-10 Fix 4: the coastal district (reserved cells gx 4..7, gz 0..1)
	# has no grid sidewalks at all, so grid-based spawning/waypoints never
	# reach it and it stood empty (Peds:0 in the outskirts). District peds
	# walk these world-space segments on the module's own ground instead:
	# the waterfront promenade, the hotel forecourt and the south-road
	# sidewalk. Ground height there is the deck (~0.05), not SIDEWALK_Y.
	const DISTRICT_RECT := Rect2(-600.0, -1010.0, 400.0, 220.0) # world XZ
	const DISTRICT_GROUND_Y := 0.05
	const DISTRICT_SEGS: Array = [
		[Vector2(-585.0, -993.0), Vector2(-215.0, -993.0)], # promenade
		[Vector2(-575.0, -872.0), Vector2(-445.0, -872.0)], # forecourt (west)
		[Vector2(-575.0, -822.0), Vector2(-225.0, -822.0)], # south-road sidewalk
	]

	var ped_id: int = 0
	var height_scale: float = 1.0 # Phase 6: per-agent height variety (0.94–1.05)
	var is_active: bool = false
	var on_district_ground: bool = false # Round-10 Fix 4
	var state: int = 0 # 0=IDLE, 1=WALK, 2=WAIT, 3=AVOID, 4=SOCIAL, 5=RUN/CROSS, 6=PANIC_FLEE (item 7)
	var walk_speed: float = 1.45
	var target_pos: Vector3 = Vector3.ZERO
	var move_dir: Vector3 = Vector3.FORWARD
	var _state_timer: float = 0.0
	var _is_crossing: bool = false
	var anim_player: AnimationPlayer
	var skeleton: Skeleton3D
	var _current_anim: String = ""
	var distance_walked: float = 0.0
	var _fade_in_timer: float = 0.0
	# Program 5 item 7 (movement naturalness): smoothed speed (accel/
	# decel instead of instant full pace), rate-limited turning, panic
	# reaction (arms up -> sprint away, scatter), idle variety. Bone
	# signs probed on CHR-M02/C04: arm +X swings forward/up, LeftArm
	# +Z abducts up, spine +X leans forward, forearm +X flexes.
	var _cur_speed: float = 0.0
	var _panic_age: float = 99.0 # seconds since panic trigger
	var _threat_pos: Vector3 = Vector3.ZERO
	var _prev_state: int = 0
	var _phase: float = 0.0 # per-ped idle/gesture phase offset
	var _bone_cache: Dictionary = {}
	var _yaw_rate: float = 0.0

	# VRAM round 3: model build deferred until first activation. Each
	# skinned instance duplicates ~1.5-2.1 MB of geometry buffers, and
	# only ~10 of the 30 pool agents are active at spawn — building all
	# 30 at startup held ~36 MB of buffers for invisible people.
	var _pending_model_path: String = ""
	var _pending_opt_tex: bool = false
	var _pending_is_nathan: bool = false

	# Polish item 1 (slow start): per-model caches shared by all agents.
	# _measure_local_aabb iterates EVERY vertex of the skinned model and
	# _downscale_tex copies the whole image via get_image() — both were
	# repeated for every agent built from the same 3 models, at startup
	# and on every later first activation. The AABB is a property of the
	# model, and the texture downscale mutates the shared texture once;
	# caching both is result-identical.
	static var _aabb_cache: Dictionary = {} # model path -> AABB
	static var _tex_done: Dictionary = {} # "rid:max_dim" -> true
	var _model_path: String = ""

	func defer_model(path: String, opt_tex: bool, is_nathan: bool = false) -> void:
		_pending_model_path = path
		_pending_opt_tex = opt_tex
		_pending_is_nathan = is_nathan

	func has_pending_model() -> bool:
		return _pending_model_path != ""

	func build_pending_model() -> void:
		_build_pending_model()

	func _build_pending_model() -> void:
		if _pending_model_path == "":
			return
		_model_path = _pending_model_path
		var packed: PackedScene = load(_pending_model_path)
		var opt := _pending_opt_tex
		var nathan := _pending_is_nathan
		_pending_model_path = ""
		setup_model(packed, opt, nathan)

	func setup_model(packed: PackedScene, opt_tex: bool, is_nathan: bool = false) -> void:
		if packed == null:
			return
		var inst := packed.instantiate()
		if is_nathan:
			var ab := _cached_aabb(inst)
			var s := 1.80 / maxf(ab.size.y, 0.001)
			inst.scale = Vector3.ONE * s
			inst.rotation_degrees.y = 180.0
			var c := ab.get_center() * s
			inst.position = Vector3(-c.x, -ab.position.y * s, -c.z)
		else:
			var ab2 := _cached_aabb(inst)
			if ab2.size.y > 2.4 or (ab2.size.y > 0.05 and ab2.size.y < 1.2):
				var s2 := 1.80 / maxf(ab2.size.y, 0.001)
				inst.scale = Vector3.ONE * s2
			else:
				inst.scale = Vector3(0.90, 0.90, 0.90)
			inst.rotation_degrees.y = 180.0
		add_child(inst)
		skeleton = _find_cls(inst, "Skeleton3D")
		anim_player = _find_cls(inst, "AnimationPlayer")
		if anim_player:
			for a in ["Idle", "Walk", "Run", "Take 001"]:
				if anim_player.has_animation(a):
					anim_player.get_animation(a).loop_mode = Animation.LOOP_LINEAR
		_configure_meshes(inst, opt_tex)
		_apply_outfit_tint(inst)

	## Phase 6: duplicate clothing materials per agent and multiply in a
	## deterministic top/bottom tint pair, so identical models read as
	## different people. Skin, eyes, hair and accessories keep stock colours.
	func _apply_outfit_tint(root_node: Node) -> void:
		var top: Color = TOP_TINTS[ped_id % TOP_TINTS.size()]
		var bottom: Color = BOTTOM_TINTS[(ped_id / TOP_TINTS.size() + ped_id) % BOTTOM_TINTS.size()]
		if top == Color(1, 1, 1) and bottom == Color(1, 1, 1):
			return
		var stack: Array[Node] = [root_node]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n is MeshInstance3D:
				var mi := n as MeshInstance3D
				if mi.mesh != null:
					for s in range(mi.mesh.get_surface_count()):
						var mat := mi.mesh.surface_get_material(s)
						if mat is StandardMaterial3D:
							var mname := mat.resource_name.to_lower()
							var tint := Color(1, 1, 1)
							var matched := false
							for k in TOP_KEYS:
								if k in mname:
									tint = top
									matched = true
							if not matched:
								for k in BOTTOM_KEYS:
									if k in mname:
										tint = bottom
										matched = true
							if not matched or tint == Color(1, 1, 1):
								continue
							var dup := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
							dup.albedo_color = dup.albedo_color * tint
							mi.set_surface_override_material(s, dup)
			for ch in n.get_children():
				stack.append(ch)

	func _cached_aabb(inst: Node3D) -> AABB:
		if _model_path != "" and _aabb_cache.has(_model_path):
			return _aabb_cache[_model_path]
		var ab := _measure_local_aabb(inst)
		if _model_path != "":
			_aabb_cache[_model_path] = ab
		return ab

	func _measure_local_aabb(root: Node3D) -> AABB:
		var box := AABB()
		var first := true
		var stack: Array[Dictionary] = [{"node": root, "xf": Transform3D.IDENTITY}]
		while not stack.is_empty():
			var item: Dictionary = stack.pop_back()
			var n: Node = item["node"]
			var xf: Transform3D = item["xf"]
			for ch in n.get_children():
				var cxf := xf * (ch as Node3D).transform if ch is Node3D else xf
				stack.append({"node": ch, "xf": cxf})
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

	func _configure_meshes(n: Node, opt_tex: bool) -> void:
		if n is MeshInstance3D:
			var mi: MeshInstance3D = n
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if opt_tex:
				mi.visibility_range_end = 90.0
				if mi.mesh:
					for s in range(mi.mesh.get_surface_count()):
						var mat := mi.mesh.surface_get_material(s)
						if mat is StandardMaterial3D:
							var mname := mat.resource_name.to_lower()
							var is_face := ("skin" in mname or "head" in mname or "face" in mname or "eye" in mname or "mouth" in mname or "hair" in mname)
							var max_dim := 512 if is_face else 256
							_downscale_tex(mat.albedo_texture, max_dim)
							_downscale_tex(mat.normal_texture, 256)
							_downscale_tex(mat.roughness_texture, 256)
		for ch in n.get_children():
			_configure_meshes(ch, opt_tex)

	func _downscale_tex(tex: Texture2D, max_sz: int) -> void:
		if tex is ImageTexture:
			var key := "%d:%d" % [tex.get_rid().get_id(), max_sz]
			if _tex_done.has(key):
				return
			_tex_done[key] = true
			var img: Image = tex.get_image()
			if img and (img.get_width() > max_sz or img.get_height() > max_sz):
				var w := mini(img.get_width(), max_sz)
				var h := mini(img.get_height(), max_sz)
				img.resize(w, h, Image.INTERPOLATE_BILINEAR)
				tex.set_image(img)

	func activate(spawn_pos: Vector3, p_target: Vector3, p_speed: float, start_social: bool = false, social_dur: float = 0.0) -> void:
		_build_pending_model()
		is_active = true
		_cur_speed = 0.0
		_panic_age = 99.0
		_prev_state = 0
		_yaw_rate = 0.0
		_phase = float(ped_id) * 1.618
		rotation.x = 0.0
		rotation.z = 0.0
		visible = true
		global_position = spawn_pos
		target_pos = p_target
		walk_speed = p_speed
		_is_crossing = false
		_fade_in_timer = 0.40
		scale = Vector3.ONE * 0.05 * height_scale
		if start_social:
			state = 4
			_state_timer = social_dur
			var look_d := p_target - spawn_pos
			look_d.y = 0.0
			if look_d.length_squared() > 0.001:
				look_at(spawn_pos + look_d.normalized(), Vector3.UP)
			_play("Idle")
		else:
			state = 1
			_state_timer = 0.0
			_play("Walk")

	# Round-10 Fix 4 helpers (coastal district walk segments).
	func _in_district() -> bool:
		return DISTRICT_RECT.has_point(Vector2(global_position.x, global_position.z))

	func _district_next_target(rng: RandomNumberGenerator) -> Vector3:
		# Nearest segment: head to its far end. A segment the ped is not on
		# yet: head to its nearest point first.
		var best: Array = DISTRICT_SEGS[0]
		var best_d := 1.0e9
		for seg in DISTRICT_SEGS:
			var a: Vector2 = seg[0]
			var b: Vector2 = seg[1]
			var ab := b - a
			var t := clampf((Vector2(global_position.x, global_position.z) - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
			var d := (a + ab * t).distance_squared_to(Vector2(global_position.x, global_position.z))
			if d < best_d:
				best_d = d
				best = seg
		var a2: Vector2 = best[0]
		var b2: Vector2 = best[1]
		if best_d > 36.0: # not on this segment yet (>6 m away)
			var ab2 := b2 - a2
			var t2 := clampf((Vector2(global_position.x, global_position.z) - a2).dot(ab2) / ab2.length_squared(), 0.0, 1.0)
			var np := a2 + ab2 * t2
			return Vector3(np.x, DISTRICT_GROUND_Y, np.y)
		if rng.randf() < 0.25: # occasionally stroll to another segment
			var seg2: Array = DISTRICT_SEGS[rng.randi() % DISTRICT_SEGS.size()]
			var p: Vector2 = seg2[0] if rng.randf() < 0.5 else seg2[1]
			return Vector3(p.x, DISTRICT_GROUND_Y, p.y)
		var da := Vector2(global_position.x, global_position.z).distance_squared_to(a2)
		var db := Vector2(global_position.x, global_position.z).distance_squared_to(b2)
		var far: Vector2 = b2 if da >= db else a2
		return Vector3(far.x, DISTRICT_GROUND_Y, far.y)

	func deactivate() -> void:
		is_active = false
		on_district_ground = false
		visible = false
		state = 0
		position = Vector3(0.0, -50.0, 0.0)
		if anim_player and anim_player.is_playing():
			anim_player.pause()

	func step_movement(delta: float) -> void:
		if not is_active:
			return
		if _fade_in_timer > 0.0:
			_fade_in_timer = maxf(0.0, _fade_in_timer - delta)
			var sc := lerpf(1.0, 0.05, _fade_in_timer / 0.40)
			scale = Vector3.ONE * sc * height_scale
		_panic_age += delta
		# Item 7: gunfire/KO flee arrives from GameplayDirector as
		# state 5 with walk_speed 3.4 — detect the transition and play
		# the panic reaction (arms up, then sprint) even though the
		# director owns the flee target.
		var fleeing := state == 6 or (state == 5 and walk_speed >= 2.6)
		var was_fleeing := _prev_state == 6 or (_prev_state == 5 and walk_speed >= 2.6)
		if fleeing and not was_fleeing and _panic_age > 2.0:
			_panic_age = 0.0
		_prev_state = state
		if state == 0 or state == 2 or state == 4:
			_cur_speed = move_toward(_cur_speed, 0.0, 7.0 * delta)
			_play("Idle")
			return
		var spd := walk_speed * (1.75 if state == 3 else (1.45 if state == 5 else 1.0))
		if state == 6:
			spd = 3.75 # panic sprint, independent of stroll speed
		# Accel/decel smoothing: peds push off and settle instead of
		# teleporting between speeds; panic burst accelerates hardest.
		var accel := 10.0 if (state == 6 or fleeing) else (6.5 if state == 3 else 4.2)
		if spd < _cur_speed:
			accel = 7.5
		_cur_speed = move_toward(_cur_speed, spd, accel * delta)
		var to_t := target_pos - global_position
		to_t.y = 0.0
		var dist := to_t.length()
		if dist > 0.05:
			move_dir = to_t / dist
			var mv := move_dir * minf(_cur_speed * delta, dist)
			global_position += mv
			# Round-10 Fix 4: district peds stand on the module deck, not on
			# the grid sidewalk height.
			global_position.y = DISTRICT_GROUND_Y if on_district_ground else PedestrianNavigation.SIDEWALK_Y
			distance_walked += mv.length()
			# Rate-limited turning (was look_at snap): stroll turns are
			# lazy, panic turns whip around; ease-out near heading.
			var target_yaw := atan2(-move_dir.x, -move_dir.z)
			var diff := angle_difference(rotation.y, target_yaw)
			var max_rate := 6.5 if (state == 6 or fleeing) else (4.5 if state == 3 else 2.9)
			var want_rate := clampf(diff * 7.0, -max_rate, max_rate)
			_yaw_rate = move_toward(_yaw_rate, want_rate, 18.0 * delta)
			var step := clampf(_yaw_rate * delta, -absf(diff), absf(diff)) * signf(diff) if diff != 0.0 else 0.0
			rotation.y += step
			_play("Run" if (state == 3 or state == 5 or state == 6) else "Walk")
			# Cadence follows actual (smoothed) speed, not target speed.
			if anim_player and spd > 0.01:
				anim_player.speed_scale *= clampf(_cur_speed / spd, 0.35, 1.12)

	## Item 7: panic flee from a threat (fast car, gunfire via manager
	## API). Scatter: each ped breaks at its own angle, biased
	## perpendicular to a vehicle's path so crowds split both ways.
	func trigger_panic(threat: Vector3, threat_dir: Vector3 = Vector3.ZERO) -> void:
		if not is_active or state == 6:
			return
		_threat_pos = threat
		_panic_age = 0.0
		var away := global_position - threat
		away.y = 0.0
		away = away.normalized() if away.length_squared() > 0.01 else -move_dir
		var flee := away
		if threat_dir.length_squared() > 0.01:
			var td := threat_dir
			td.y = 0.0
			td = td.normalized()
			var perp := Vector3(-td.z, 0.0, td.x)
			if perp.dot(away) < 0.0:
				perp = -perp
			flee = (perp * 0.85 + away * 0.5).normalized()
		var scatter := sin(float(ped_id) * 2.399) * 0.55 # golden-angle spread
		flee = flee.rotated(Vector3.UP, scatter)
		target_pos = global_position + flee * 15.0
		target_pos.y = global_position.y
		state = 6
		_state_timer = 3.2
		_is_crossing = false

	func _bone(nm: String) -> int:
		if _bone_cache.has(nm):
			return int(_bone_cache[nm])
		var idx := -1
		if skeleton != null:
			idx = skeleton.find_bone(nm)
			if idx < 0:
				idx = skeleton.find_bone("mixamorig:" + nm)
			if idx < 0:
				for i in skeleton.get_bone_count():
					if nm in skeleton.get_bone_name(i):
						idx = i
						break
		_bone_cache[nm] = idx
		return idx

	func _offset(nm: String, e: Vector3) -> void:
		if skeleton == null:
			return
		var idx := _bone(nm)
		if idx < 0:
			return
		var q := skeleton.get_bone_pose_rotation(idx) * Quaternion.from_euler(e)
		skeleton.set_bone_pose_rotation(idx, q)

	## Procedural pose overlay, called by the manager at priority 40
	## (after AnimationPlayer, before GameplayDirector's 50 so its
	## reel/KO poses still win). Adds to the clip pose; when the clip
	## is paused (Nathan idle) resets first so offsets never accumulate.
	func apply_overlay(delta: float) -> void:
		if not is_active or skeleton == null:
			return
		if anim_player == null or not anim_player.is_playing():
			skeleton.reset_bone_poses()
		var t := float(Time.get_ticks_msec()) * 0.001 + _phase
		var fleeing := state == 6 or (state == 5 and walk_speed >= 2.6)
		# Panic arms-up weight: fast raise, hold, melt into sprint pump.
		var panic_w := 0.0
		if _panic_age < 1.6:
			panic_w = clampf(minf(_panic_age / 0.16, (1.6 - _panic_age) / 0.55), 0.0, 1.0)
		if panic_w > 0.01:
			# Reference flee: both arms thrown up/forward, palms out,
			# torso arching away, head turned toward the threat.
			_offset("LeftArm", Vector3(2.05 * panic_w, 0.0, 0.75 * panic_w))
			_offset("RightArm", Vector3(2.05 * panic_w, 0.0, -0.75 * panic_w))
			_offset("LeftForeArm", Vector3(0.55 * panic_w, 0.0, 0.0))
			_offset("RightForeArm", Vector3(0.55 * panic_w, 0.0, 0.0))
			_offset("Spine", Vector3(-0.20 * panic_w, 0.0, 0.0))
			_offset("Head", Vector3(-0.30 * panic_w, 0.45 * panic_w, 0.0))
			_offset("LeftShoulder", Vector3(0.0, 0.0, 0.30 * panic_w))
			_offset("RightShoulder", Vector3(0.0, 0.0, -0.30 * panic_w))
			return
		if state == 0 or state == 2 or state == 4:
			_apply_idle_overlay(t)
			return
		# Locomotion: forward lean by speed, shoulder counter-rotation,
		# head looks toward travel; flee adds sprint pump + deeper lean.
		var phase := 0.0
		if anim_player and anim_player.current_animation_length > 0.0:
			phase = anim_player.current_animation_position / anim_player.current_animation_length
		var stride := sin(phase * TAU + _phase * 0.0)
		var k := clampf(_cur_speed / 3.6, 0.0, 1.0)
		var lean := 0.05 + 0.16 * k + (0.10 if fleeing else 0.0)
		_offset("Spine", Vector3(lean, stride * 0.05 * k, clampf(-_yaw_rate * 0.03, -0.10, 0.10)))
		_offset("Spine1", Vector3(lean * 0.5, stride * 0.075 * k, 0.0))
		_offset("Hips", Vector3(0.0, -stride * 0.03 * k, -stride * 0.02 * k))
		_offset("LeftShoulder", Vector3(stride * (0.10 if fleeing else 0.045) * k, 0.0, 0.0))
		_offset("RightShoulder", Vector3(-stride * (0.10 if fleeing else 0.045) * k, 0.0, 0.0))
		# Head leads into turns, glances back while fleeing.
		var head_yaw := clampf(_yaw_rate * 0.14, -0.5, 0.5)
		if fleeing and _panic_age < 3.5:
			head_yaw += sin(t * 2.6) * 0.35
		_offset("Head", Vector3(-lean * 0.55, head_yaw, 0.0))

	func _apply_idle_overlay(t: float) -> void:
		# Idle variety by ped_id: look-around / phone / chat gestures /
		# weight-shift / hands-clasped. Social pairs (state 4) always
		# gesture-chat. Pose only — no prop meshes (residency budget).
		var kind := ped_id % 5
		if state == 4:
			kind = 2
		var shift := sin(t * 0.55) + sin(t * 0.21 + 1.3) * 0.5
		_offset("Hips", Vector3(0.0, shift * 0.02, shift * 0.018))
		_offset("Spine", Vector3(sin(t * 1.9) * 0.02, shift * 0.025, -shift * 0.012))
		match kind:
			0: # look around, occasional glance up the street
				var look := sin(t * 0.33) * 0.6 + sin(t * 0.83 + 2.0) * 0.3
				_offset("Head", Vector3(sin(t * 0.47) * 0.06, clampf(look, -0.7, 0.7), 0.0))
			1: # phone: head down, one hand up holding it, thumb taps
				_offset("Head", Vector3(0.42 + sin(t * 0.9) * 0.03, sin(t * 0.4) * 0.08, 0.0))
				_offset("RightArm", Vector3(0.55, 0.0, -0.18))
				_offset("RightForeArm", Vector3(1.18 + sin(t * 7.0) * 0.04, 0.0, 0.0))
				_offset("LeftArm", Vector3(0.08, 0.0, 0.10))
				_offset("Spine", Vector3(0.10, 0.0, 0.0))
			2: # chat: alternating hand gestures, nods, weight shifts
				var g := sin(t * 2.3)
				var g2 := sin(t * 1.7 + 1.9)
				_offset("RightArm", Vector3(0.35 + g * 0.22, 0.0, -0.25))
				_offset("RightForeArm", Vector3(0.85 + g2 * 0.30, 0.0, 0.0))
				_offset("LeftArm", Vector3(0.30 + g2 * 0.20, 0.0, 0.25))
				_offset("LeftForeArm", Vector3(0.80 + g * 0.28, 0.0, 0.0))
				_offset("Head", Vector3(sin(t * 2.9) * 0.07, sin(t * 0.61) * 0.16, sin(t * 1.3) * 0.04))
				_offset("Spine", Vector3(0.05, sin(t * 0.9) * 0.05, 0.0))
			3: # waiting: look both ways (crossing check), foot tap sway
				var look2 := sin(t * 0.85)
				_offset("Head", Vector3(0.02, clampf(look2, -0.85, 0.85), 0.0))
				_offset("Spine", Vector3(0.0, clampf(look2, -0.85, 0.85) * 0.22, 0.0))
			4: # hands clasped in front, calm breathing, slow scan
				_offset("LeftArm", Vector3(0.42, 0.0, -0.38))
				_offset("RightArm", Vector3(0.42, 0.0, 0.38))
				_offset("LeftForeArm", Vector3(0.95, 0.0, 0.0))
				_offset("RightForeArm", Vector3(0.95, 0.0, 0.0))
				_offset("Head", Vector3(0.10, sin(t * 0.29) * 0.38, 0.0))

	func step_ai(slice_dt: float, grid: CityGridData, rng: RandomNumberGenerator, vehicles: Array, bike_pos: Vector3) -> void:
		if not is_active:
			return
		# 1. Vehicle check. Item 7: a FAST vehicle bearing down on the
		# ped (traffic or, via manager, the player) triggers a panic
		# scatter — arms up, sprint perpendicular out of the path —
		# instead of the old polite 2.4 m sidestep at any speed.
		for v in vehicles:
			if not is_instance_valid(v):
				continue
			var vnode := v as Node3D
			var d2 := vnode.global_position.distance_squared_to(global_position)
			if d2 > 324.0:
				continue
			var v_speed := 0.0
			if "current_speed" in v:
				v_speed = absf(float(v.get("current_speed")))
			elif "velocity" in v:
				v_speed = (v.get("velocity") as Vector3).length()
			var vfwd := -vnode.global_transform.basis.z
			vfwd.y = 0.0
			var to_ped := global_position - vnode.global_position
			to_ped.y = 0.0
			var approaching := v_speed > 5.5 and to_ped.length_squared() > 0.01 \
					and vfwd.normalized().dot(to_ped.normalized()) > 0.45
			# Reaction distance scales with vehicle speed (~1.35 s of
			# travel, clamped) so fast cars trigger panic in time.
			var panic_r := clampf(v_speed * 1.35, 9.0, 18.0)
			if approaching and d2 < panic_r * panic_r:
				if state != 6:
					trigger_panic(vnode.global_position, vfwd)
				return
			if d2 < 23.04: # within 4.8 m: classic avoidance sidestep
				if state != 3 and state != 6:
					state = 3
					_state_timer = 1.1
					if v_speed > 3.0 and _panic_age > 2.0:
						_panic_age = 0.4 # startled flinch, arms half-up
					var away := global_position - vnode.global_position
					away.y = 0.0
					away = away.normalized() if away.length_squared() > 0.01 else -move_dir
					var evade_pt := global_position + away * 2.4
					evade_pt.y = PedestrianNavigation.SIDEWALK_Y
					if PedestrianNavigation.is_safe_sidewalk_point(evade_pt, grid):
						target_pos = evade_pt
				return
		if state == 0 or state == 2 or state == 3 or state == 4 or state == 6:
			_state_timer -= slice_dt
			if _state_timer <= 0.0:
				state = 5 if (_is_crossing or rng.randf() < 0.12) else 1
				var nxt := PedestrianNavigation.pick_next_waypoint(global_position, move_dir, grid, rng, vehicles, bike_pos)
				if not nxt.is_empty():
					target_pos = nxt["pos"]
					_is_crossing = nxt["is_crossing"]
				elif on_district_ground and _in_district():
					# Round-10 Fix 4: no grid waypoints exist in the coastal
					# district — keep strolling its own segments instead of
					# idling forever.
					target_pos = _district_next_target(rng)
					state = 1
			return
		var flat_d2 := Vector2(target_pos.x - global_position.x, target_pos.z - global_position.z).length_squared()
		if flat_d2 <= 0.35:
			if not _is_crossing and rng.randf() < 0.28:
				state = 4 if rng.randf() < 0.5 else 0
				_state_timer = rng.randf_range(1.5, 3.5)
				return
			var nxt := PedestrianNavigation.pick_next_waypoint(global_position, move_dir, grid, rng, vehicles, bike_pos)
			if not nxt.is_empty():
				target_pos = nxt["pos"]
				_is_crossing = nxt["is_crossing"]
				state = 5 if _is_crossing else 1
			elif on_district_ground and _in_district():
				# Round-10 Fix 4: district segment stroll (see above).
				target_pos = _district_next_target(rng)
				state = 1

	func _play(anim_name: String) -> void:
		if anim_player == null:
			return
		if anim_player.has_animation("Take 001") and not anim_player.has_animation("Walk"):
			if anim_name == "Idle":
				if anim_player.is_playing():
					anim_player.pause()
				_current_anim = "Idle"
			else:
				anim_player.speed_scale = (walk_speed / 1.45) * (1.55 if anim_name == "Run" else 1.0)
				if not anim_player.is_playing() or _current_anim != anim_name:
					anim_player.play("Take 001", 0.16)
					_current_anim = anim_name
			return
		# Phase 6: stride tempo follows the agent's own walk speed, so the
		# crowd no longer marches in lockstep (same convention the Nathan
		# "Take 001" branch above already used).
		if anim_name == "Walk":
			anim_player.speed_scale = walk_speed / 1.45
		elif anim_name == "Run":
			anim_player.speed_scale = (walk_speed / 1.45) * 1.5
		elif anim_name == "Idle":
			anim_player.speed_scale = 1.0
		if _current_anim == anim_name:
			return
		if anim_player.has_animation(anim_name):
			anim_player.play(anim_name, 0.16)
			_current_anim = anim_name

	func _find_cls(n: Node, cls: String):
		if n.get_class() == cls:
			return n
		for ch in n.get_children():
			var r = _find_cls(ch, cls)
			if r != null:
				return r
		return null

var _prev_player_pos: Vector3 = Vector3.ZERO
var _player_vel: Vector3 = Vector3.ZERO

func _ready() -> void:
	# Item 7: overlays must land after AnimationPlayer (0) and before
	# GameplayDirector (50) so director reel/KO poses still win.
	process_priority = 40
	_rng.seed = 20261128
	_streamer = get_node_or_null(streamer_path)
	_bike = get_node_or_null(bike_path)
	_focus_anchor = get_node_or_null(NodePath("../PlayerFocusAnchor"))
	_traffic = get_node_or_null(traffic_path)
	_grid = _streamer.grid_data if (_streamer and "grid_data" in _streamer and _streamer.grid_data) else CityGridData.new()

	# VRAM round 3: model paths only — each agent loads/builds on first
	# activation (see defer_model), so unspawned agents cost nothing.
	var m02_path := "res://Character_Integration_Test/Models/CHR-M02.glb"
	var c04_path := "res://Character_Integration_Test/Models/CHR-C04.glb"
	var nathan_path := "res://Assets/CityV2_Rehab/Optimized/nathan_animated_003_opt.scn" if enable_nathan_pedestrian else ""

	# Phase 6: heights come from a dedicated rng so the shared spawn
	# stream (_rng) is bit-identical to the pre-Phase-6 sequence.
	var hs_rng := RandomNumberGenerator.new()
	hs_rng.seed = 987654321
	for i in range(MAX_REALISTIC_PEDS):
		var ped := RealisticPedAgent.new()
		ped.name = "RealisticPed_%d" % i
		ped.ped_id = i
		ped.height_scale = 0.94 + 0.11 * hs_rng.randf() # 0.94–1.05
		add_child(ped)
		if nathan_path != "" and (i % 3 == 2):
			ped.defer_model(nathan_path, optimize_textures, true)
		else:
			ped.defer_model(m02_path if (i % 2 == 0) else c04_path, optimize_textures, false)
		ped.deactivate()
		_pool.items.append(ped)

	# Polish item 1: do not activate synchronously; _process_boot ramps
	# to the same initial count over the first frames.
	_boot_done = false
	_boot_fails = 0
	_prebuild_idx = 0

## Polish item 1: one initial spawn attempt per frame. Mirrors the old
## synchronous loop's stopping rule (it broke on the first failed
## attempt after reaching its count); a few consecutive failures also
## end boot so a sparse spawn area can never stall the loading screen.
func _process_boot() -> void:
	if _prebuild_idx < mini(_PREBUILD_CAP, _pool.items.size()):
		var ped = _pool.items[_prebuild_idx]
		_prebuild_idx += 1
		if ped.has_pending_model():
			ped.build_pending_model()
			ped.deactivate()
		return
	if get_active_count() >= mini(_BOOT_TARGET, active_ped_target):
		_boot_done = true
		return
	var ppos := _focus_anchor.global_position if is_instance_valid(_focus_anchor) else (_bike.global_position if is_instance_valid(_bike) else Vector3(-350, 0, -350))
	if _try_spawn_near(ppos):
		_boot_fails = 0
	else:
		_boot_fails += 1
		if _boot_fails >= 3:
			_boot_done = true

func startup_ready() -> bool:
	return _boot_done

func startup_progress() -> float:
	var pre := clampf(float(_prebuild_idx) / float(maxi(mini(_PREBUILD_CAP, _pool.items.size()), 1)), 0.0, 1.0)
	var act := clampf(float(get_active_count()) / float(maxi(mini(_BOOT_TARGET, active_ped_target), 1)), 0.0, 1.0)
	return pre * 0.7 + act * 0.3

## Synchronous completion (auto-test harnesses / Start pressed early).
func finish_startup_now() -> void:
	var guard := 0
	while not _boot_done and guard < 80:
		guard += 1
		_process_boot()
	_boot_done = true

func set_active_target(target_count: int) -> void:
	active_ped_target = clampi(target_count, 1, MAX_REALISTIC_PEDS)
	for i in range(_pool.items.size()):
		if i >= active_ped_target and _pool.items[i].is_active:
			_pool.items[i].deactivate()
	var ppos := _focus_anchor.global_position if is_instance_valid(_focus_anchor) else (_bike.global_position if is_instance_valid(_bike) else Vector3(-350, 0, -350))
	while get_active_count() < active_ped_target:
		if not _try_spawn_near(ppos):
			break

func _process(delta: float) -> void:
	if not _boot_done:
		_process_boot()
	if _streamer and "grid_data" in _streamer and _streamer.grid_data and _grid != _streamer.grid_data:
		_grid = _streamer.grid_data
	var ppos := _focus_anchor.global_position if is_instance_valid(_focus_anchor) else (_bike.global_position if is_instance_valid(_bike) else Vector3(-350, 0, -350))
	var vehicles: Array = _traffic._pool if (is_instance_valid(_traffic) and "_pool" in _traffic) else []

	# Item 7: player velocity (car/bike/on foot) for panic reactions.
	if delta > 0.0 and _prev_player_pos != Vector3.ZERO:
		var raw_vel := (ppos - _prev_player_pos) / delta
		if raw_vel.length() < 60.0: # ignore teleports/streamer jumps
			_player_vel = _player_vel.lerp(raw_vel, clampf(6.0 * delta, 0.0, 1.0))
	_prev_player_pos = ppos
	var player_spd := Vector2(_player_vel.x, _player_vel.z).length()

	for ped in _pool.items:
		if not ped.is_active:
			continue
		if ped.global_position.distance_squared_to(ppos) > RECYCLE_RADIUS * RECYCLE_RADIUS:
			ped.deactivate()
			total_recycles += 1
			continue
		# Fast player vehicle bearing down -> panic scatter.
		if player_spd > 7.0 and ped.state != 6:
			var to_ped: Vector3 = ped.global_position - ppos
			to_ped.y = 0.0
			var d: float = to_ped.length()
			if d > 0.5 and d < 10.5 and (_player_vel.normalized()).dot(to_ped / d) > 0.45:
				ped.trigger_panic(ppos, _player_vel)
		ped.step_movement(delta)
		ped.apply_overlay(delta)

	_slice_index = (_slice_index + 1) % AI_SLICE_GROUPS
	var slice_dt := delta * float(AI_SLICE_GROUPS)
	for i in range(_pool.items.size()):
		if i % AI_SLICE_GROUPS == _slice_index and _pool.items[i].is_active and is_instance_valid(_grid):
			_pool.items[i].step_ai(slice_dt, _grid, _rng, vehicles, ppos)

	_spawn_cooldown -= delta
	if not _boot_done:
		return # boot ramp owns spawning until the initial count is reached
	var fps := Engine.get_frames_per_second()
	var dist_cap := MAX_REALISTIC_PEDS
	if is_instance_valid(_grid):
		var center_cell := _grid.world_to_cell(ppos)
		var cdata := _grid.get_cell(center_cell.x, center_cell.y)
		if cdata != null:
			if cdata.district == CityGridData.District.INDUSTRIAL or cdata.district == CityGridData.District.SUBURBS_COASTAL:
				# Phase C: 14 -> 18, keeping the peripheral cap at ~60% of
				# the core target (was 14/22 = 64%, now 18/30 = 60%).
				dist_cap = 18
	var eff_target := mini(active_ped_target, dist_cap)
	if fps > 0.0 and fps < 14.0:
		eff_target = mini(eff_target, 10)
	elif fps >= 14.0 and fps < 18.0:
		eff_target = mini(eff_target, 16)
	if _spawn_cooldown <= 0.0 and get_active_count() < eff_target:
		_try_spawn_near(ppos)
		_spawn_cooldown = 0.08

## Round-10 Fix 4: spawn pedestrians inside the coastal district, whose
## reserved cells have no grid sidewalks for the normal spawner. Active
## while the player is in or near the district rectangle.
func _try_spawn_district(player_pos: Vector3) -> bool:
	if not Rect2(-640.0, -1050.0, 480.0, 300.0).has_point(Vector2(player_pos.x, player_pos.z)):
		return false
	for _a in range(10):
		var seg: Array = RealisticPedAgent.DISTRICT_SEGS[_rng.randi() % RealisticPedAgent.DISTRICT_SEGS.size()]
		var a: Vector2 = seg[0]
		var b: Vector2 = seg[1]
		var t := _rng.randf()
		var sp := Vector3(lerpf(a.x, b.x, t), RealisticPedAgent.DISTRICT_GROUND_Y, lerpf(a.y, b.y, t))
		var d2 := sp.distance_squared_to(player_pos)
		if d2 < SPAWN_MIN_DIST * SPAWN_MIN_DIST or d2 > SPAWN_MAX_DIST * SPAWN_MAX_DIST:
			continue
		for ped in _pool.items:
			if not ped.is_active:
				var far: Vector2 = b if t < 0.5 else a
				ped.on_district_ground = true
				ped.activate(sp, Vector3(far.x, RealisticPedAgent.DISTRICT_GROUND_Y, far.y), _rng.randf_range(1.25, 1.65))
				total_spawns += 1
				return true
	return false

func _try_spawn_near(player_pos: Vector3) -> bool:
	if not is_instance_valid(_grid):
		return false
	# Round-10 Fix 4: district first when the player is there — the grid
	# spawner below can never place anyone on the district's sidewalks.
	if _try_spawn_district(player_pos):
		return true
	var center := _grid.world_to_cell(player_pos)
	var cells: Array[CityGridData.CellData] = []
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			var c := _grid.get_cell(center.x + dx, center.y + dz)
			if PedestrianNavigation.is_walkable_cell(c):
				var w := 1
				if c.district == CityGridData.District.DOWNTOWN or c.district == CityGridData.District.FINANCIAL:
					w = 3
				elif c.district == CityGridData.District.SUBURBS_COASTAL:
					w = 2
				for _wi in range(w):
					cells.append(c)
	if cells.is_empty():
		return false
	for _a in range(12):
		var c: CityGridData.CellData = cells[_rng.randi() % cells.size()]
		var seg := PedestrianNavigation.pick_spawn_segment(c, _grid, _rng)
		if seg.is_empty():
			continue
		var sp: Vector3 = seg["spawn"]
		var d2 := sp.distance_squared_to(player_pos)
		if d2 < SPAWN_MIN_DIST * SPAWN_MIN_DIST or d2 > SPAWN_MAX_DIST * SPAWN_MAX_DIST:
			continue
		var p1: RealisticPedAgent = null
		var p2: RealisticPedAgent = null
		for ped in _pool.items:
			if not ped.is_active:
				if p1 == null:
					p1 = ped
				elif p2 == null:
					p2 = ped
					break
		if p1 != null:
			# 25% chance to spawn a social pair talking on the sidewalk
			if p2 != null and _rng.randf() < 0.25:
				var partner_pos := sp + Vector3(1.25, 0.0, 0.0)
				if PedestrianNavigation.is_safe_sidewalk_point(partner_pos, _grid):
					var dur := _rng.randf_range(3.0, 5.5)
					p1.activate(sp, partner_pos, _rng.randf_range(1.25, 1.55), true, dur)
					p2.activate(partner_pos, sp, _rng.randf_range(1.25, 1.55), true, dur)
					total_spawns += 2
					return true
			p1.activate(sp, seg["target"], _rng.randf_range(1.25, 1.65))
			total_spawns += 1
			return true
	return false

func get_active_count() -> int:
	var c := 0
	for p in _pool.items:
		if p.is_active:
			c += 1
	return c

func get_pool_size() -> int:
	return _pool.items.size()

## Item 7 public API: panic every ped within radius of a threat point
## (gunfire, explosion, crash). GameplayDirector's existing gunfire
## flee also triggers the same reaction via transition detection in
## step_movement; this is for direct callers that want scatter dirs.
func panic_at(centre: Vector3, radius: float) -> int:
	var n := 0
	for ped in _pool.items:
		if ped.is_active and ped.global_position.distance_to(centre) <= radius:
			ped.trigger_panic(centre)
			n += 1
	return n
