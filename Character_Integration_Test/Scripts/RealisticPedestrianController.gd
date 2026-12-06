class_name RealisticPedestrianController
extends PedestrianController

## Extends original PedestrianController so AVOID_VEHICLE, WAIT_CROSSING, and step_ai
## are preserved 100% intact while replacing primitive visuals with CHR-M02 / CHR-C04 GLBs.

var _anim_player: AnimationPlayer
var _cur_anim: String = ""
var wait_crossing_events: int = 0
var _was_wait_crossing: bool = false

func setup_realistic_model(packed: PackedScene) -> void:
	if packed == null:
		return
	var inst := packed.instantiate()
	inst.scale = Vector3(0.95, 0.95, 0.95)
	inst.rotation_degrees.y = 180.0
	add_child(inst)

	_anim_player = _find_cls(inst, "AnimationPlayer")
	if _anim_player:
		for a in ["Idle", "Walk", "Run"]:
			if _anim_player.has_animation(a):
				_anim_player.get_animation(a).loop_mode = Animation.LOOP_LINEAR
	_configure_meshes(inst)

func _configure_meshes(n: Node) -> void:
	if n is MeshInstance3D:
		var mi: MeshInstance3D = n
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 90.0
	for ch in n.get_children():
		_configure_meshes(ch)

func step_ai(slice_dt: float, grid: CityGridData, rng: RandomNumberGenerator, vehicles: Array, bike_pos: Vector3) -> void:
	super.step_ai(slice_dt, grid, rng, vehicles, bike_pos)
	if state == State.WAIT_CROSSING:
		if not _was_wait_crossing:
			wait_crossing_events += 1
		_was_wait_crossing = true
	else:
		_was_wait_crossing = false

func _animate_walk(_delta: float, spd: float) -> void:
	if state == State.AVOID_VEHICLE or spd > walk_speed + 0.3:
		_play_anim("Run")
	else:
		_play_anim("Walk")

func _reset_limbs(_delta: float) -> void:
	_play_anim("Idle")

func deactivate() -> void:
	super.deactivate()
	if _anim_player and _anim_player.is_playing():
		_anim_player.pause()
	_cur_anim = ""

func _play_anim(anim_name: String) -> void:
	if _anim_player == null or _cur_anim == anim_name:
		return
	if _anim_player.has_animation(anim_name):
		_anim_player.play(anim_name, 0.16)
		_cur_anim = anim_name

func _find_cls(n: Node, cls: String):
	if n.get_class() == cls:
		return n
	for ch in n.get_children():
		var r = _find_cls(ch, cls)
		if r != null:
			return r
	return null
