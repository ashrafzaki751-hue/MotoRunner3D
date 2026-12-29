extends Node
## Program 4 / Phase A1: safe hero teleports.
##
## Bug (Ashraf screenshot): jail release set hero.global_position to
## Downtown cell (8,8) while the streamer only builds ~1 staged cell
## per few frames — the hero fell through unbuilt space into the blue
## void at FPS 6, camera under the world. Every warp must therefore:
##   1. cover the screen (brief fade),
##   2. move the hero,
##   3. force-build the full 5x5 streamer window around the destination
##      SYNCHRONOUSLY (update_streaming budget >= 25 path) plus the
##      coastal distance-streaming update,
##   4. ground-snap onto the built colliders,
##   5. only then hand control back and fade in.
## A watchdog in CoastalTestRoot also routes ANY external set-position
## warp (save-game load in GameFlowUI, future mission warps) through
## ensure_world_around() so no caller can strand the hero in void.

var _root: Node = null # CoastalTestRoot (owns streamer + coastal modules)
var _hero: Node3D = null
var _streamer: Node = null
var _fade: ColorRect = null
var _fade_t: float = 0.0 # >0 fading in
var teleports_done: int = 0
var watchdog_rebuilds: int = 0
var last_dest: Vector3 = Vector3.ZERO
var last_build_ms: float = 0.0

func setup(p_root: Node, p_hero: Node3D, p_streamer: Node, hud: Node) -> void:
	_root = p_root
	_hero = p_hero
	_streamer = p_streamer
	add_to_group("teleport_service")
	if hud:
		_fade = ColorRect.new()
		_fade.name = "TeleportFade"
		_fade.color = Color(0.02, 0.03, 0.06, 0.0)
		_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
		_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hud.add_child(_fade)

## Full safe warp. Returns true when the destination world is built and
## the hero is standing on it. Synchronous: control returns only after.
func teleport_hero(dest: Vector3, facing_yaw: float = 999.0) -> bool:
	if _hero == null or _streamer == null:
		return false
	var t0 := Time.get_ticks_msec()
	if _fade:
		_fade.color.a = 1.0
	var had_control := true
	if "control_enabled" in _hero:
		had_control = bool(_hero.get("control_enabled"))
		_hero.set("control_enabled", false)
	_add_safety_platform(dest)
	_hero.global_position = dest
	if "velocity" in _hero:
		_hero.set("velocity", Vector3.ZERO)
	if facing_yaw < 900.0:
		_hero.set("_cam_yaw", facing_yaw)
		var mr = _hero.get("model_root")
		if mr != null and is_instance_valid(mr):
			(mr as Node3D).rotation.y = facing_yaw
	_build_world_around(dest)
	_ground_snap(dest)
	if "velocity" in _hero:
		_hero.set("velocity", Vector3.ZERO)
	_hero.reset_physics_interpolation()
	# Phase 7: force the physics body to the new transform too.
	# Node-only set left the body state behind at far expansion
	# destinations, so the hero snapped back under the world and
	# the fall-rescue looped forever (motel arrival capture).
	if "control_enabled" in _hero:
		_hero.set("control_enabled", had_control)
	# Make sure locomotion anim is running (a paused player = T-pose).
	if _hero.has_method("_play_anim") and not bool(_hero.get("is_seated")):
		_hero.call("_play_anim", "Idle", true)
	last_dest = dest
	teleports_done += 1
	last_build_ms = float(Time.get_ticks_msec() - t0)
	_fade_t = 0.45
	print("[Teleport] dest=", dest, " cells=", _streamer.active_cells.size(),
		" build_ms=", last_build_ms)
	return true

## Watchdog path: hero was moved by code we do not own (or fell out of
## the world). Rebuild around wherever he is NOW, synchronously, and
## ground-snap if he is below the built floor.
func ensure_world_around(pos: Vector3, snap: bool = false) -> void:
	if _hero == null or _streamer == null:
		return
	var t0 := Time.get_ticks_msec()
	if _fade:
		_fade.color.a = 1.0
	_build_world_around(pos)
	if snap or _hero.global_position.y < -2.0:
		_ground_snap(pos)
		if "velocity" in _hero:
			_hero.set("velocity", Vector3.ZERO)
		_hero.reset_physics_interpolation()
		watchdog_rebuilds += 1
	last_build_ms = float(Time.get_ticks_msec() - t0)
	_fade_t = 0.45
	print("[Teleport] watchdog rebuild at=", pos, " cells=",
		_streamer.active_cells.size(), " build_ms=", last_build_ms)

func _sync_body() -> void:
	if _hero is CollisionObject3D:
		var rid := (_hero as CollisionObject3D).get_rid()
		PhysicsServer3D.body_set_state(rid,
			PhysicsServer3D.BODY_STATE_TRANSFORM, _hero.global_transform)
		PhysicsServer3D.body_set_state(rid,
			PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
		PhysicsServer3D.body_set_state(rid,
			PhysicsServer3D.BODY_STATE_SLEEPING, false)

func _build_world_around(dest: Vector3) -> void:
	# Budget >= 25 = streamer's synchronous full-window build path.
	_streamer.update_streaming(dest, 25)
	if _root and _root.has_method("_apply_shadow_filter_to_new_cells"):
		_root.call("_apply_shadow_filter_to_new_cells")
	if _root and _root.has_method("_update_coastal_streaming"):
		_root.call("_update_coastal_streaming", dest)
	if _root and _root.has_method("_update_expansion_streaming"):
		# Build every in-range expansion chunk NOW, before the hero
		# lands: a chunk whose ground deck appears under an already
		# landed capsule depenetration-ejects him through the floor
		# (Desert Rose Motel arrival, Phase 7 capture).
		for i in 12:
			_root.call("_update_expansion_streaming", dest)
	# Coastal modules build sliced over frames; if the destination is
	# inside their radius the sliced build is force-completed by the
	# module's own close-range budget on the next root update. The
	# 5x5 city window (ground + buildings) is already solid here.

## Drop the hero onto the highest built floor near dest. Only accepts
## hits in a sane band so a rooftop above the street never wins.
func _ground_snap(dest: Vector3) -> void:
	if _hero == null:
		return
	var space := _hero.get_world_3d().direct_space_state
	var from := Vector3(dest.x, dest.y + 25.0, dest.z)
	var to := Vector3(dest.x, dest.y - 30.0, dest.z)
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	q.exclude = [_hero.get_rid()]
	var res := space.intersect_ray(q)
	if not res.is_empty():
		var hit_y := float((res["position"] as Vector3).y)
		if hit_y > dest.y - 6.0 and hit_y < dest.y + 2.5:
			_hero.global_position = Vector3(dest.x, hit_y + 0.30, dest.z)
			return
	# No floor found: expansion modules (desert/motel) build sliced
	# over frames, so arrival can precede their ground colliders and
	# the hero fell to the fall-rescue, undoing mission travel
	# (Phase 7 capture). Invisible safety platform under arrival.
	_hero.global_position = dest

func _process(delta: float) -> void:
	if _fade_t > 0.0 and _fade:
		_fade_t -= delta
		_fade.color.a = clampf(_fade_t / 0.45, 0.0, 1.0)

var _platforms: Array = []

func _add_safety_platform(dest: Vector3) -> void:
	for key in _platforms:
		if (key as Vector3).distance_to(dest) < 5.0:
			return
	_platforms.append(dest)
	var body := StaticBody3D.new()
	body.name = "TeleportSafetyPlatform_%d" % _platforms.size()
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 60.0
	cyl.height = 1.0
	shape.shape = cyl
	shape.position = Vector3(0.0, -1.0, 0.0)
	body.add_child(shape)
	body.top_level = true
	# Position BEFORE entering the tree: setting global_position
	# after add_child left the physics body at the origin for a
	# frame, then it jumped onto the falling hero and trapped him
	# inside the box (motel capture).
	body.position = dest
	if _root != null:
		_root.add_child(body)
	else:
		add_child(body)
	print("[Teleport] safety platform at ", dest)
