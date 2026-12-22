extends Node3D
## Program 11 WS3 — slow-mo DIRECTOR REPLAY + photo SHARE sheet hook.
##
## Self-contained new module (spawned by ProIdeasModule.setup, the only
## spawn hook; GameFlowUI.take_photo notifies on_photo_saved()).
##
## Recording: a lightweight 20 Hz ring buffer (14 s) of hero + vehicle
## global transforms and speed. Dangerous moments become clips:
##   - hard crash  (CrashSystem.crash_detected signal)
##   - police chase (wanted level rises)
##   - stunt / high speed (airborne at speed, or 100+ km/h sustained)
## A clip keeps up to 8 s before the event and 2 s after it, then a
## touch REPLAY pill offers the replay for 15 s.
##
## Replay: the tree is PAUSED (police/fire/traffic/physics freeze, so
## nothing can bust or break the player mid-replay) and a scriptless,
## collisionless GHOST duplicate of the vehicle (or hero model) is
## driven along the recorded trail in slow motion (0.25x default,
## 0.5x / 1x selectable) under cinematic cameras (ORBIT / TRACK /
## LOW). Touch bar: play-pause, speed, camera, photo, exit. Exit
## frees the ghost, restores the hero camera, every HUD layer and the
## exact pause state from before entry — gameplay resumes untouched.
##
## Share: after any photo (normal or replay), a touch SHARE pill
## appears. On Android it fires the OS share sheet through the
## guarded Godot Android API (AndroidRuntime activity + Intent via
## JavaClassWrapper, or a Share plugin singleton when present);
## anywhere the API is absent it falls back to a toast with the
## saved path and copies the path to the clipboard. No crashes.
##
## Android-light: no textures/downloads, shared trail mesh/material,
## ghost shares the subject's meshes; English only; daytime/glow
## untouched.

signal clip_ready(kind: String, label: String)
signal replay_started(kind: String)
signal replay_finished
signal photo_shared(path: String, via: String)

const SAMPLE_DT := 0.05 # 20 Hz
const BUFFER_S := 14.0
const CLIP_PRE_S := 8.0
const CLIP_POST_S := 2.0
const PROMPT_S := 15.0
const SHARE_S := 12.0
const SPEEDS := [0.25, 0.5, 1.0]
const CAMS := ["ORBIT", "TRACK", "LOW"]
const EVENT_LABELS := {
	"crash": "HARD CRASH",
	"chase": "POLICE CHASE",
	"stunt": "STUNT",
	"speed": "HIGH SPEED",
}

var _hero: Node3D = null
var _hero_state: Node = null
var _director: Node = null
var _time := 0.0
var _sample_t := 0.0
var _wired_crash := false

# Ring buffer: each sample = [t, hero_model_xform, vehicle_xform,
# has_vehicle, speed_mps, subject_pos]
var _samples: Array = []
var _prev_wanted := 0
var _speed_sustain_t := 0.0
var _air_t := 0.0
var _event_cd := {} # kind -> time of last accepted event

# Pending clip (recording the 2 s tail after an event)
var _pending := {} # {kind,label,event_t,event_pos,subject}
var _clip := {} # {kind,label,samples,event_off,event_pos,subject,
#                  vehicle:bool,duration}
var _clip_ready_t := -99.0

# Replay state
var _replaying := false
var _play_t := 0.0
var _playing := true
var _speed_idx := 0
var _cam_idx := 0
var _ghost: Node3D = null
var _cam: Camera3D = null
var _was_paused := false
var _hidden_layers: Array = []
var _orbit_a := 0.0
var _photo_busy := false
var _last_photo_path := ""
var _share_t := 0.0
var _prompt_t := 0.0

# Trail + event marker (pooled, shared resources)
var _trail: Array = []
var _marker: Node3D = null

# UI
var _ui: CanvasLayer = null
var _prompt_btn: Button = null
var _share_btn: Button = null
var _bar: PanelContainer = null
var _title_lbl: Label = null
var _progress: ProgressBar = null
var _play_btn: Button = null
var _speed_btn: Button = null
var _cam_btn: Button = null
var _toast_lbl: Label = null
var _toast_t := 0.0
var _letter_top: ColorRect = null
var _letter_bot: ColorRect = null

func setup(hero: Node3D, hero_state: Node, director: Node,
		_hud: Node) -> void:
	_hero = hero
	_hero_state = hero_state
	_director = director
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("director_replay")
	_build_ui()
	_build_trail()
	_wire_crash()
	print("[DirectorReplay] ready (ring buffer + slow-mo replay + share)")

# ================================================================ refs
func _vehicle() -> Node3D:
	if _hero_state == null:
		return null
	var veh: Node3D = null
	match int(_hero_state.get("state")):
		1:
			veh = _hero_state.get("bike")
		2, 3, 4:
			veh = _hero_state.get("active_car")
		5:
			veh = _hero_state.get("scooter")
		6:
			veh = _hero_state.get("boat")
	return veh if veh != null and is_instance_valid(veh) else null

func _hero_model() -> Node3D:
	if _hero == null or not is_instance_valid(_hero):
		return null
	var mr = _hero.get("model_root")
	return mr if mr != null and is_instance_valid(mr) else _hero

func _subject() -> Node3D:
	var veh := _vehicle()
	return veh if veh != null else _hero_model()

func _subject_speed() -> float:
	if _director != null and _director.has_method("player_speed"):
		return float(_director.call("player_speed"))
	return 0.0

func _wire_crash() -> void:
	if _wired_crash or _director == null:
		return
	var police: Node = _director.get("police")
	var crash: Node = police.get("crash_system") if police else null
	if crash != null and crash.has_signal("crash_detected"):
		if not crash.crash_detected.is_connected(_on_crash):
			crash.crash_detected.connect(_on_crash)
		_wired_crash = true
		print("[DirectorReplay] crash signal wired")

# ================================================================ record
## PROFESSIONAL WS-A: true while a REPLAY offer would land in a
## fight/chase (see _process hold). Director is the authority.
func _prompt_busy() -> bool:
	if _director == null or not is_instance_valid(_director):
		return false
	if _director.has_method("wanted") \
			and int(_director.call("wanted")) > 0:
		return true
	if _director.has_method("is_aiming_weapon") \
			and bool(_director.call("is_aiming_weapon")):
		return true
	var shot_ms := int(_director.get("last_gunshot_msec"))
	return shot_ms > 0 and Time.get_ticks_msec() - shot_ms < 3000

func _process(delta: float) -> void:
	# Toast / prompt / share timers run even while paused (replay).
	if _toast_t > 0.0:
		_toast_t -= delta
		if _toast_t <= 0.0 and _toast_lbl:
			_toast_lbl.visible = false
	if _replaying:
		_replay_tick(delta)
		return
	if _prompt_t > 0.0 and _prompt_btn:
		# PROFESSIONAL WS-A: a chase clip finishes ~2 s after the
		# wanted rise, i.e. mid-gunfight; the pill popping over the
		# road at ~5 s (walk_shoot_fixed.mp4) read as clutter.
		# Hold the prompt (timer paused, button hidden) until the
		# fight is over: no wanted, not aiming, no shot for 3 s.
		# The offer then appears in the calm and still gets its
		# full PROMPT_S; nothing is dropped.
		if _prompt_busy():
			_prompt_btn.visible = false
		else:
			_prompt_btn.visible = true
			_prompt_t -= delta
			if _prompt_t <= 0.0:
				_prompt_btn.visible = false
	if _share_t > 0.0:
		_share_t -= delta
		if _share_t <= 0.0 and _share_btn:
			_share_btn.visible = false
## Recording runs on physics ticks so the trail is a true 20 Hz
## game-time record even when render FPS dips on a weak phone.
func _physics_process(delta: float) -> void:
	if _replaying or get_tree().paused or _hero == null \
			or not is_instance_valid(_hero):
		return
	_time += delta
	_wire_crash()
	_sample_t -= delta
	if _sample_t <= 0.0:
		_sample_t = SAMPLE_DT
		_record_sample()
	_detect_events(delta)
	if not _pending.is_empty() \
			and _time >= float(_pending["event_t"]) + CLIP_POST_S:
		_finalize_clip()

func _record_sample() -> void:
	var veh := _vehicle()
	var model := _hero_model()
	var subj := veh if veh != null else model
	if subj == null:
		return
	_samples.append([
		_time,
		model.global_transform if model else Transform3D.IDENTITY,
		veh.global_transform if veh else Transform3D.IDENTITY,
		veh != null,
		_subject_speed(),
		subj.global_position,
	])
	while _samples.size() > 2 \
			and float(_samples[0][0]) < _time - BUFFER_S:
		_samples.pop_front()

func _detect_events(delta: float) -> void:
	# Police chase: wanted level rises.
	if _director != null and _director.has_method("wanted"):
		var w := int(_director.call("wanted"))
		if w > _prev_wanted and w >= 1:
			_mark_event("chase", _subject_pos())
		_prev_wanted = w
	var speed := _subject_speed()
	# High speed sustained.
	if speed >= 27.8: # 100 km/h
		_speed_sustain_t += delta
		if _speed_sustain_t >= 2.5:
			_speed_sustain_t = 0.0
			_mark_event("speed", _subject_pos())
	else:
		_speed_sustain_t = 0.0
	# Stunt: airborne at speed (jump / launch).
	var airborne := false
	if _vehicle() != null:
		# Vehicle climbing fast while moving = launched.
		if _samples.size() >= 6:
			var dy: float = _subject_pos().y \
					- float((_samples[_samples.size() - 6][5] as Vector3).y)
			airborne = dy > 1.1 and speed > 8.0
	elif _hero != null and _hero.has_method("is_on_floor"):
		airborne = not bool(_hero.call("is_on_floor")) and speed > 4.0
	if airborne:
		_air_t += delta
		if _air_t >= 0.45:
			_air_t = 0.0
			_mark_event("stunt", _subject_pos())
	else:
		_air_t = 0.0

func _subject_pos() -> Vector3:
	var s := _subject()
	return s.global_position if s != null else Vector3.ZERO

func _on_crash(pos: Vector3, _severity: float, _other: String) -> void:
	_mark_event("crash", pos)

## Accept an event into a pending clip. Crash outranks everything;
## other kinds respect per-kind cooldowns and never steal a fresh
## crash clip's prompt.
func _mark_event(kind: String, pos: Vector3) -> void:
	if _replaying:
		return
	var cd := 6.0 if kind == "crash" else 25.0
	if _time - float(_event_cd.get(kind, -99.0)) < cd:
		return
	if kind != "crash":
		if not _pending.is_empty() \
				and str(_pending["kind"]) == "crash":
			return
		if not _clip.is_empty() and str(_clip["kind"]) == "crash" \
				and _time - _clip_ready_t < PROMPT_S:
			return
	_event_cd[kind] = _time
	_pending = {
		"kind": kind,
		"label": str(EVENT_LABELS.get(kind, "MOMENT")),
		"event_t": _time,
		"event_pos": pos,
		"subject": _subject(),
		"vehicle": _vehicle() != null,
	}
	print("[DirectorReplay] event ", kind, " at ", pos,
			" samples=", _samples.size())

func _finalize_clip() -> void:
	var event_t := float(_pending["event_t"])
	var clip_samples: Array = []
	for s in _samples:
		if float(s[0]) >= event_t - CLIP_PRE_S \
				and float(s[0]) <= event_t + CLIP_POST_S + 0.001:
			clip_samples.append(s)
	if clip_samples.size() < 10:
		_pending = {}
		return
	var t0 := float(clip_samples[0][0])
	# Action start: first real motion inside the last 5 s before the
	# event, so playback never opens on idle/stationary footage.
	var start_off := maxf(0.0, event_t - t0 - 4.0)
	for s in clip_samples:
		var off := float(s[0]) - t0
		if off >= event_t - t0 - 5.0 and float(s[4]) > 4.0:
			start_off = clampf(off - 0.5, 0.0, event_t - t0)
			break
	_clip = {
		"kind": _pending["kind"],
		"label": _pending["label"],
		"samples": clip_samples,
		"t0": t0,
		"event_off": event_t - t0,
		"event_pos": _pending["event_pos"],
		"subject": _pending["subject"],
		"vehicle": _pending["vehicle"],
		"duration": float(clip_samples[clip_samples.size() - 1][0]) - t0,
		"start_off": start_off,
	}
	_pending = {}
	_clip_ready_t = _time
	_prompt_t = PROMPT_S
	if _prompt_btn:
		_prompt_btn.text = "🎬 REPLAY — " + str(_clip["label"])
		# WS-A: no 1-frame pop mid-fight; _process shows it when calm.
		_prompt_btn.visible = not _prompt_busy()
	clip_ready.emit(str(_clip["kind"]), str(_clip["label"]))
	print("[DirectorReplay] clip ready kind=", _clip["kind"],
			" samples=", clip_samples.size(),
			" duration=", snappedf(float(_clip["duration"]), 0.1))

func has_clip() -> bool:
	return not _clip.is_empty()

func clip_info() -> Dictionary:
	if _clip.is_empty():
		return {}
	return {"kind": _clip["kind"], "label": _clip["label"],
			"samples": (_clip["samples"] as Array).size(),
			"duration": _clip["duration"],
			"event_off": _clip["event_off"]}

# ================================================================ replay
func start_replay() -> bool:
	if _replaying:
		return true
	if _clip.is_empty():
		_toast("No replay yet — crash, chase or stunt first!")
		return false
	var subject: Node3D = _clip["subject"]
	if subject == null or not is_instance_valid(subject):
		subject = _subject()
	if subject == null:
		_toast("Replay unavailable right now")
		return false
	_ghost = _make_ghost(subject)
	if _ghost == null:
		_toast("Replay unavailable right now")
		return false
	add_child(_ghost)
	_was_paused = get_tree().paused
	# Hide every other HUD layer for a clean cinematic frame.
	_hidden_layers.clear()
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		var layer := n as CanvasLayer
		if layer != _ui and layer.visible:
			layer.visible = false
			_hidden_layers.append(layer)
	get_tree().paused = true
	_cam = Camera3D.new()
	_cam.name = "DirectorReplayCam"
	_cam.fov = 55.0
	_cam.far = 1400.0
	_cam.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_cam)
	_cam.make_current()
	_replaying = true
	_playing = true
	_speed_idx = 0
	_cam_idx = 0
	# Start at the action — straight to the dangerous moment.
	_play_t = float(_clip.get("start_off", 0.0))
	_orbit_a = 0.6
	_show_trail(true)
	_show_marker(true)
	if _prompt_btn:
		_prompt_btn.visible = false
	if _share_btn:
		_share_btn.visible = false
	_bar.visible = true
	_letter_top.visible = true
	_letter_bot.visible = true
	_title_lbl.text = "🎬 DIRECTOR REPLAY — " + str(_clip["label"])
	_refresh_bar()
	_apply_playhead()
	replay_started.emit(str(_clip["kind"]))
	print("[DirectorReplay] replay started kind=", _clip["kind"],
			" play_t=", snappedf(_play_t, 0.1))
	return true

func exit_replay() -> void:
	if not _replaying:
		return
	_replaying = false
	_show_trail(false)
	_show_marker(false)
	if _ghost != null and is_instance_valid(_ghost):
		_ghost.queue_free()
	_ghost = null
	# Restore the hero camera before freeing ours.
	if _hero != null and is_instance_valid(_hero):
		var hero_cam = _hero.get("camera")
		if hero_cam != null and is_instance_valid(hero_cam):
			(hero_cam as Camera3D).make_current()
	if _cam != null and is_instance_valid(_cam):
		_cam.queue_free()
	_cam = null
	for layer in _hidden_layers:
		if is_instance_valid(layer):
			(layer as CanvasLayer).visible = true
	_hidden_layers.clear()
	get_tree().paused = _was_paused
	_bar.visible = false
	_letter_top.visible = false
	_letter_bot.visible = false
	_title_lbl.visible = false
	_progress.visible = false
	# Offer the replay again briefly; share pill survives if fresh.
	_prompt_t = 8.0
	if _prompt_btn and not _clip.is_empty():
		_prompt_btn.text = "🎬 REPLAY — " + str(_clip["label"])
		_prompt_btn.visible = not _prompt_busy() # WS-A hold, see _process
	if _share_t > 0.0 and _share_btn:
		_share_btn.visible = true
	replay_finished.emit()
	print("[DirectorReplay] replay exited paused=", get_tree().paused)

func is_replaying() -> bool:
	return _replaying

func _replay_tick(delta: float) -> void:
	if _playing:
		_play_t += delta * float(SPEEDS[_speed_idx])
		var dur := float(_clip["duration"])
		if _play_t >= dur:
			_play_t = dur
			_playing = false
			_refresh_bar()
	_apply_playhead()
	if _progress:
		_progress.value = _play_t / maxf(float(_clip["duration"]), 0.01) \
				* 100.0

## Pose the ghost + camera for the current playhead.
func _apply_playhead() -> void:
	if _ghost == null or _clip.is_empty():
		return
	var samples: Array = _clip["samples"]
	var t0 := float(_clip["t0"])
	var target_t := t0 + _play_t
	var idx := 0
	for i in range(samples.size()):
		if float(samples[i][0]) <= target_t:
			idx = i
		else:
			break
	var a: Array = samples[idx]
	var b: Array = samples[mini(idx + 1, samples.size() - 1)]
	var span := maxf(float(b[0]) - float(a[0]), 0.001)
	var f := clampf((target_t - float(a[0])) / span, 0.0, 1.0)
	var use_vehicle := bool(_clip["vehicle"])
	var xa: Transform3D = a[2] if use_vehicle else a[1]
	var xb: Transform3D = b[2] if use_vehicle else b[1]
	# If the subject changed mid-clip (entered a car), on-foot
	# samples have no vehicle pose — clamp to the first recorded
	# vehicle pose instead of sliding the ghost from the hero.
	if use_vehicle and not bool(a[3]):
		xa = _first_vehicle_xform(samples)
	if use_vehicle and not bool(b[3]):
		xb = _first_vehicle_xform(samples)
	var xform := xa.interpolate_with(xb, f)
	_ghost.global_transform = xform
	var pos := xform.origin
	var fwd := -xform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.001:
		fwd = Vector3(0, 0, -1)
	fwd = fwd.normalized()
	var side := Vector3(-fwd.z, 0, fwd.x)
	var cam_pos := pos + Vector3(0, 3.0, 0)
	match CAMS[_cam_idx]:
		"ORBIT":
			_orbit_a += 0.0035 # slow cinematic drift
			cam_pos = pos + Vector3(sin(_orbit_a) * 10.5, 3.4,
					cos(_orbit_a) * 10.5)
		"TRACK":
			cam_pos = pos + side * 11.0 + Vector3(0, 2.2, 0) - fwd * 2.0
		"LOW":
			cam_pos = pos + fwd * 7.5 + side * 3.2 + Vector3(0, 0.75, 0)
	if _cam != null and is_instance_valid(_cam):
		_cam.global_position = cam_pos
		_cam.look_at(pos + Vector3(0, 1.0, 0), Vector3.UP)

func _first_vehicle_xform(samples: Array) -> Transform3D:
	for s in samples:
		if bool(s[3]):
			return s[2]
	return Transform3D.IDENTITY

## Scriptless, collisionless, slightly translucent duplicate of the
## subject. Shares meshes/textures (residency-safe); freed on exit.
func _make_ghost(subject: Node3D) -> Node3D:
	var ghost := subject.duplicate() as Node3D
	if ghost == null:
		return null
	ghost.name = "ReplayGhost"
	ghost.process_mode = Node.PROCESS_MODE_DISABLED
	var stack: Array = [ghost]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		for g in n.get_groups():
			n.remove_from_group(g)
		n.set_script(null)
		if n is Camera3D or n is Light3D or n is AudioStreamPlayer3D \
				or n is GPUParticles3D or n is CPUParticles3D \
				or n is Label3D or n is AnimationPlayer \
				or n is CollisionShape3D:
			if n != ghost:
				n.queue_free()
			continue
		if n is CollisionObject3D:
			(n as CollisionObject3D).collision_layer = 0
			(n as CollisionObject3D).collision_mask = 0
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			# Ghost tint: translucent copy of each surface material.
			if mi.mesh != null:
				for s in range(mi.mesh.get_surface_count()):
					var m := mi.get_active_material(s)
					if m is StandardMaterial3D:
						var gm := (m as StandardMaterial3D).duplicate() \
								as StandardMaterial3D
						gm.transparency = \
								BaseMaterial3D.TRANSPARENCY_ALPHA
						gm.albedo_color.a = 0.86
						mi.set_surface_override_material(s, gm)
	return ghost

# ================================================================ trail
func _build_trail() -> void:
	var mesh := SphereMesh.new()
	mesh.radius = 0.11
	mesh.height = 0.22
	mesh.radial_segments = 10
	mesh.rings = 6
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.25, 0.85, 1.0, 0.55)
	mat.emission_enabled = true
	mat.emission = Color(0.25, 0.85, 1.0)
	mat.emission_energy_multiplier = 1.6
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i in range(48):
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.process_mode = Node.PROCESS_MODE_ALWAYS
		mi.visible = false
		add_child(mi)
		_trail.append(mi)
	# Event marker: ring + label at the dangerous moment.
	_marker = Node3D.new()
	_marker.name = "ReplayEventMarker"
	_marker.process_mode = Node.PROCESS_MODE_ALWAYS
	_marker.visible = false
	add_child(_marker)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 2.3
	tm.outer_radius = 2.55
	tm.rings = 40
	tm.ring_segments = 8
	ring.mesh = tm
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(1.0, 0.35, 0.25, 0.9)
	rm.emission_enabled = true
	rm.emission = Color(1.0, 0.35, 0.25)
	rm.emission_energy_multiplier = 1.8
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = rm
	ring.rotation_degrees.x = 90.0
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.add_child(ring)
	var lbl := Label3D.new()
	lbl.text = "💥"
	lbl.font_size = 128
	lbl.pixel_size = 0.01
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.position.y = 2.6
	_marker.add_child(lbl)

func _show_trail(on: bool) -> void:
	if on and not _clip.is_empty():
		var samples: Array = _clip["samples"]
		var step := maxi(1, samples.size() / _trail.size())
		var k := 0
		for i in range(0, samples.size(), step):
			if k >= _trail.size():
				break
			var mi := _trail[k] as MeshInstance3D
			mi.global_position = (samples[i][5] as Vector3) \
					+ Vector3(0, 0.55, 0)
			mi.visible = true
			k += 1
		for j in range(k, _trail.size()):
			(_trail[j] as MeshInstance3D).visible = false
	else:
		for mi in _trail:
			(mi as MeshInstance3D).visible = false

func _show_marker(on: bool) -> void:
	if _marker == null:
		return
	_marker.visible = on
	if on and not _clip.is_empty():
		_marker.global_position = (_clip["event_pos"] as Vector3) \
				+ Vector3(0, 0.35, 0)

# ================================================================ photo/share
## Called by GameFlowUI.take_photo() after a successful save, and by
## the replay photo button. Shows the touch SHARE pill.
func on_photo_saved(path: String) -> void:
	_last_photo_path = path
	_share_t = SHARE_S
	if _share_btn and not _replaying:
		_share_btn.visible = true
	print("[DirectorReplay] photo ready to share: ", path)

func take_replay_photo() -> void:
	if _photo_busy or not _replaying:
		return
	_photo_busy = true
	var was_playing := _playing
	_playing = false
	_ui.visible = false
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	_ui.visible = true
	_playing = was_playing
	_refresh_bar()
	var ok := false
	var path := ""
	if img != null:
		DirAccess.make_dir_recursive_absolute(
				ProjectSettings.globalize_path("user://photos"))
		path = "user://photos/replay_%d.png" \
				% int(Time.get_unix_time_from_system())
		ok = img.save_png(path) == OK
	print("[DirectorReplay] replay photo saved=", ok, " path=", path)
	if ok:
		_last_photo_path = path
		_share_t = SHARE_S
		_toast("📷 Replay photo saved — SHARE after exit")
	else:
		_toast("Photo failed")
	_photo_busy = false

## Touch SHARE: Android OS share sheet when the API is present,
## graceful desktop fallback otherwise. Never crashes.
func share_last_photo() -> String:
	var path := _last_photo_path
	if path == "":
		_toast("Take a photo first!")
		return "none"
	var abs_path := ProjectSettings.globalize_path(path)
	if OS.has_feature("android"):
		if _share_android(abs_path):
			_toast("Opening share…")
			photo_shared.emit(path, "android")
			return "android"
	# Desktop / API-absent fallback: toast + clipboard.
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set(abs_path)
	_toast("📷 Photo saved: " + path + " (path copied)")
	photo_shared.emit(path, "fallback")
	print("[DirectorReplay] share fallback path=", abs_path)
	return "fallback"

## Guarded Android share intent. Tries, in order: a Share plugin
## singleton, then the Godot 4 AndroidRuntime activity + Intent via
## JavaClassWrapper. Every step is feature/method-checked; any gap
## returns false so the caller falls back gracefully.
func _share_android(abs_path: String) -> bool:
	# 1) Share plugin singleton (common Godot Android plugins).
	for singleton_name in ["Share", "GodotShare", "AndroidShare"]:
		if Engine.has_singleton(singleton_name):
			var plugin = Engine.get_singleton(singleton_name)
			if plugin != null:
				for method in ["share_image", "share_file", "share"]:
					if plugin.has_method(method):
						plugin.call(method, abs_path,
								"Moto Runner 3D", "My Moto City moment!")
						print("[DirectorReplay] shared via plugin ",
								singleton_name, ".", method)
						return true
	# 2) AndroidRuntime + ACTION_SEND intent with a FileProvider URI.
	if not Engine.has_singleton("AndroidRuntime"):
		return false
	var runtime = Engine.get_singleton("AndroidRuntime")
	if runtime == null or not runtime.has_method("getActivity"):
		return false
	var activity = runtime.call("getActivity")
	if activity == null:
		return false
	var intent_cls = JavaClassWrapper.wrap("android.content.Intent")
	var file_cls = JavaClassWrapper.wrap("java.io.File")
	var provider_cls = JavaClassWrapper.wrap(
			"androidx.core.content.FileProvider")
	if intent_cls == null or file_cls == null or provider_cls == null:
		return false
	var pkg := str(activity.call("getPackageName"))
	var file = file_cls.call("new", abs_path)
	var uri = provider_cls.call("getUriForFile", activity,
			pkg + ".fileprovider", file)
	if uri == null:
		return false
	var intent = intent_cls.call("new", "android.intent.action.SEND")
	intent.call("setType", "image/png")
	intent.call("putExtra", "android.intent.extra.STREAM", uri)
	intent.call("addFlags", 1) # FLAG_GRANT_READ_URI_PERMISSION
	var chooser = intent_cls.call("createChooser", intent,
			"Share photo")
	activity.call("startActivity", chooser)
	print("[DirectorReplay] shared via AndroidRuntime intent")
	return true

# ================================================================ UI
func _btn(text: String, min_w: float) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 64)
	b.add_theme_font_size_override("font_size", 20)
	b.focus_mode = Control.FOCUS_NONE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.07, 0.13, 0.88)
	sb.border_color = Color(0.30, 0.80, 1.0, 0.95)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(16)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	b.add_theme_stylebox_override("normal", sb)
	var sb2 := sb.duplicate() as StyleBoxFlat
	sb2.bg_color = Color(0.10, 0.30, 0.48, 0.95)
	b.add_theme_stylebox_override("pressed", sb2)
	b.add_theme_stylebox_override("hover", sb2)
	b.add_theme_color_override("font_color", Color.WHITE)
	return b

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.name = "DirectorReplayUI"
	_ui.layer = 80
	_ui.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_ui)
	# Cinematic letterbox (replay only).
	_letter_top = ColorRect.new()
	_letter_top.color = Color(0, 0, 0, 0.92)
	_letter_top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_letter_top.offset_bottom = 44
	_letter_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_letter_top.visible = false
	_ui.add_child(_letter_top)
	_letter_bot = ColorRect.new()
	_letter_bot.color = Color(0, 0, 0, 0.92)
	_letter_bot.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_letter_bot.offset_top = -44
	_letter_bot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_letter_bot.visible = false
	_ui.add_child(_letter_bot)
	# Replay title + progress (top centre, inside letterbox edge).
	_title_lbl = Label.new()
	_title_lbl.name = "ReplayTitle"
	_title_lbl.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_title_lbl.position = Vector2(-320, 52)
	_title_lbl.size = Vector2(640, 34)
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_lbl.add_theme_font_size_override("font_size", 24)
	_title_lbl.add_theme_color_override("font_color",
			Color(0.65, 0.90, 1.0))
	_title_lbl.add_theme_color_override("font_shadow_color",
			Color(0, 0, 0, 0.9))
	_title_lbl.add_theme_constant_override("shadow_offset_x", 2)
	_title_lbl.add_theme_constant_override("shadow_offset_y", 2)
	_title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_title_lbl)
	_progress = ProgressBar.new()
	_progress.name = "ReplayProgress"
	_progress.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_progress.position = Vector2(-320, 88)
	_progress.size = Vector2(640, 6)
	var pbg := StyleBoxFlat.new()
	pbg.bg_color = Color(1, 1, 1, 0.18)
	pbg.set_corner_radius_all(3)
	_progress.add_theme_stylebox_override("background", pbg)
	var pfill := StyleBoxFlat.new()
	pfill.bg_color = Color(0.30, 0.80, 1.0, 0.95)
	pfill.set_corner_radius_all(3)
	_progress.add_theme_stylebox_override("fill", pfill)
	_progress.min_value = 0
	_progress.max_value = 100
	_progress.show_percentage = false
	_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_progress)
	# Touch control bar (bottom centre).
	_bar = PanelContainer.new()
	_bar.name = "ReplayBar"
	_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_bar.position = Vector2(-430, -128)
	_bar.size = Vector2(860, 84)
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.02, 0.04, 0.08, 0.72)
	psb.set_corner_radius_all(20)
	psb.content_margin_left = 10
	psb.content_margin_right = 10
	psb.content_margin_top = 10
	psb.content_margin_bottom = 10
	_bar.add_theme_stylebox_override("panel", psb)
	_bar.visible = false
	_ui.add_child(_bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	_bar.add_child(row)
	_play_btn = _btn("⏸ PAUSE", 150)
	_play_btn.name = "ReplayPlayPause"
	_play_btn.pressed.connect(_on_play_pause)
	row.add_child(_play_btn)
	_speed_btn = _btn("SPEED 0.25x", 170)
	_speed_btn.name = "ReplaySpeed"
	_speed_btn.pressed.connect(func() -> void:
		_speed_idx = (_speed_idx + 1) % SPEEDS.size()
		_refresh_bar())
	row.add_child(_speed_btn)
	_cam_btn = _btn("CAM ORBIT", 160)
	_cam_btn.name = "ReplayCam"
	_cam_btn.pressed.connect(func() -> void:
		_cam_idx = (_cam_idx + 1) % CAMS.size()
		_refresh_bar()
		_apply_playhead())
	row.add_child(_cam_btn)
	var photo_btn := _btn("📷 PHOTO", 150)
	photo_btn.name = "ReplayPhoto"
	photo_btn.pressed.connect(take_replay_photo)
	row.add_child(photo_btn)
	var exit_btn := _btn("✕ EXIT", 130)
	exit_btn.name = "ReplayExit"
	exit_btn.pressed.connect(exit_replay)
	row.add_child(exit_btn)
	_title_lbl.visible = false
	_progress.visible = false
	# REPLAY prompt pill (bottom centre, above touch pedals).
	_prompt_btn = _btn("🎬 REPLAY", 300)
	_prompt_btn.name = "ReplayPrompt"
	_prompt_btn.custom_minimum_size = Vector2(300, 56)
	_prompt_btn.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt_btn.position = Vector2(-150, -188)
	_prompt_btn.size = Vector2(300, 56)
	_prompt_btn.visible = false
	_prompt_btn.pressed.connect(func() -> void: start_replay())
	_ui.add_child(_prompt_btn)
	# SHARE pill (right edge, clear of pedals and minimap).
	_share_btn = _btn("📤 SHARE PHOTO", 230)
	_share_btn.name = "PhotoShare"
	_share_btn.custom_minimum_size = Vector2(230, 68)
	_share_btn.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_share_btn.position = Vector2(-246, -120)
	_share_btn.size = Vector2(230, 68)
	_share_btn.visible = false
	_share_btn.pressed.connect(func() -> void: share_last_photo())
	_ui.add_child(_share_btn)
	# Toast.
	_toast_lbl = Label.new()
	_toast_lbl.name = "ReplayToast"
	_toast_lbl.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_toast_lbl.position = Vector2(-420, -268)
	_toast_lbl.size = Vector2(840, 40)
	_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_lbl.add_theme_font_size_override("font_size", 21)
	_toast_lbl.add_theme_color_override("font_color", Color.WHITE)
	_toast_lbl.add_theme_color_override("font_shadow_color",
			Color(0, 0, 0, 0.9))
	_toast_lbl.add_theme_constant_override("shadow_offset_x", 2)
	_toast_lbl.add_theme_constant_override("shadow_offset_y", 2)
	_toast_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_lbl.visible = false
	_ui.add_child(_toast_lbl)

func _refresh_bar() -> void:
	if _play_btn:
		_play_btn.text = "⏸ PAUSE" if _playing else "▶ PLAY"
	if _speed_btn:
		_speed_btn.text = "SPEED %.2fx" % float(SPEEDS[_speed_idx])
	if _cam_btn:
		_cam_btn.text = "CAM " + str(CAMS[_cam_idx])
	if _title_lbl:
		_title_lbl.visible = _replaying
	if _progress:
		_progress.visible = _replaying

func _on_play_pause() -> void:
	if not _playing and _play_t >= float(_clip["duration"]) - 0.01:
		_play_t = float(_clip.get("start_off", 0.0)) # watch again
	_playing = not _playing
	_refresh_bar()

func _toast(msg: String) -> void:
	if _toast_lbl == null:
		return
	_toast_lbl.text = msg
	_toast_lbl.visible = true
	_toast_t = 3.2
