class_name EnterableInterior
extends Node3D
const Localization := preload("res://Scripts/Gameplay/Localization.gd") # P8-1
const _AnimGraph := preload("res://Scripts/Animation/CharacterAnimGraph.gd")
const _Bodies := preload("res://Scripts/Animation/CharacterBodies.gd")

## Program 6 Phase 8 — enterable key buildings (gun shop, garage, police,
## hospital, house/apartment, hotel lobby; the existing cafe/restaurant/
## grocery/boutique interiors stay as they are and get NPC+secret overlays
## from InteriorManager).
##
## Why an interior "cell" below the host building: every host facade in
## the streamed city is a solid GLB/procedural shell with perimeter
## colliders and no interior void (the four legacy interiors prove it —
## they sit in the street as plain white boxes). So each key building
## gets a dressed storefront shell + swinging door ON the real facade,
## and its room is a fully enclosed cell directly below the same XZ
## (floor at door_y - 6.2, safely above CoastalTestRoot's y < -8 fall
## rescue). Entry/exit route through TeleportService (fade + streamer
## force-build + ground snap), so the streamer, minimap, traffic and
## police systems never see a discontinuity: XZ never changes.
##
## Performance contract (Android first): the whole room is baked into
## <= 7 draw calls — one unshaded vertex-colour batch (baked face
## shading + light pools, emissive screens/signs merged in with HDR
## vertex colours), one CC0 textured floor, one glass batch, one
## Low-tier-hideable dressing batch, NPC, secret, door. No shadow
## casting, one shadowless OmniLight (lights the hero/NPC; static
## geometry is pre-lit). The room builds on approach (<= 55 m), is only
## visible while the player is inside, and is freed on leave (> 85 m);
## shared floor textures/materials are refcount-cleared when the last
## room is freed, so residency returns to baseline. The exterior shell
## (~5 draw calls, visibility-ranged) is the only permanent cost.

const FLOOR_Y := -6.2 # room floor relative to door ground height
const BUILD_DIST := 55.0
const FREE_DIST := 85.0

const FLOOR_TEX_PATHS := {
	"wood": "res://Assets/Interiors/interior_wood_floor.png",
	"tiles": "res://Assets/Interiors/interior_floor_tiles.png",
	"marble": "res://Assets/Interiors/interior_marble_floor.png",
	"concrete": "res://Assets/Interiors/interior_concrete_floor.png",
}
const FLOOR_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
void fragment() {
	ALBEDO = texture(albedo_tex, UV).rgb * COLOR.rgb * tint.rgb;
}
"""

static var _tex_cache: Dictionary = {}
static var _mat_unshaded: StandardMaterial3D = null
static var _mat_lit: StandardMaterial3D = null
static var _mat_glass: StandardMaterial3D = null
static var _floor_shader: Shader = null

static func floor_texture(kind: String) -> Texture2D:
	if not _tex_cache.has(kind):
		_tex_cache[kind] = load(FLOOR_TEX_PATHS.get(kind, FLOOR_TEX_PATHS["wood"]))
	return _tex_cache[kind]

## Called by InteriorManager when the last built room is freed.
static func clear_caches() -> void:
	_tex_cache.clear()
	_mat_unshaded = null
	_mat_lit = null
	_mat_glass = null
	_floor_shader = null

static func mat_unshaded() -> StandardMaterial3D:
	if _mat_unshaded == null:
		_mat_unshaded = StandardMaterial3D.new()
		_mat_unshaded.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat_unshaded.vertex_color_use_as_albedo = true
		_mat_unshaded.roughness = 1.0
	return _mat_unshaded

static func mat_lit() -> StandardMaterial3D:
	if _mat_lit == null:
		_mat_lit = StandardMaterial3D.new()
		_mat_lit.vertex_color_use_as_albedo = true
		_mat_lit.roughness = 0.82
	return _mat_lit

static func mat_glass() -> StandardMaterial3D:
	if _mat_glass == null:
		_mat_glass = StandardMaterial3D.new()
		_mat_glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat_glass.vertex_color_use_as_albedo = true
		_mat_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat_glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _mat_glass

## ------------------------------------------------------------------ batch
class Batch:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var shade_faces := true

	func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, n: Vector3) -> void:
		var base := verts.size()
		for p in [a, b, c, d]:
			verts.append(p)
			normals.append(n)
			colors.append(col)
			uvs.append(Vector2.ZERO)
		indices.append_array([base, base + 1, base + 2, base, base + 2, base + 3])

	## Axis-aligned (optional yaw) box with baked per-face shading.
	func box(centre: Vector3, size: Vector3, col: Color, yaw: float = 0.0) -> void:
		var hx := size.x * 0.5
		var hy := size.y * 0.5
		var hz := size.z * 0.5
		var basis := Basis(Vector3.UP, yaw)
		var f := func(local: Vector3) -> Vector3:
			return centre + basis * local
		var top := col if not shade_faces else col * 1.0
		var front := col if not shade_faces else col * 0.92
		var back := col if not shade_faces else col * 0.82
		var left := col if not shade_faces else col * 0.86
		var right := col if not shade_faces else col * 0.96
		var bottom := col if not shade_faces else col * 0.55
		# top (+Y), bottom (-Y)
		_quad(f.call(Vector3(-hx, hy, hz)), f.call(Vector3(hx, hy, hz)),
			f.call(Vector3(hx, hy, -hz)), f.call(Vector3(-hx, hy, -hz)), top, basis * Vector3.UP)
		_quad(f.call(Vector3(-hx, -hy, -hz)), f.call(Vector3(hx, -hy, -hz)),
			f.call(Vector3(hx, -hy, hz)), f.call(Vector3(-hx, -hy, hz)), bottom, basis * Vector3.DOWN)
		# front (-Z), back (+Z)
		_quad(f.call(Vector3(-hx, -hy, -hz)), f.call(Vector3(hx, -hy, -hz)),
			f.call(Vector3(hx, hy, -hz)), f.call(Vector3(-hx, hy, -hz)), front, basis * Vector3(0, 0, -1))
		_quad(f.call(Vector3(hx, -hy, hz)), f.call(Vector3(-hx, -hy, hz)),
			f.call(Vector3(-hx, hy, hz)), f.call(Vector3(hx, hy, hz)), back, basis * Vector3(0, 0, 1))
		# left (-X), right (+X)
		_quad(f.call(Vector3(-hx, -hy, hz)), f.call(Vector3(-hx, -hy, -hz)),
			f.call(Vector3(-hx, hy, -hz)), f.call(Vector3(-hx, hy, hz)), left, basis * Vector3(-1, 0, 0))
		_quad(f.call(Vector3(hx, -hy, -hz)), f.call(Vector3(hx, -hy, hz)),
			f.call(Vector3(hx, hy, hz)), f.call(Vector3(hx, hy, -hz)), right, basis * Vector3(1, 0, 0))

	## Flat quad (floor pools, rugs, posters) with explicit corners.
	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
		var n := (b - a).cross(d - a).normalized()
		_quad(a, b, c, d, col, n)

	## Vertical cylinder (plants pots, barrels, tires, columns).
	func cyl(centre: Vector3, radius: float, height: float, col: Color, seg: int = 10) -> void:
		var hy := height * 0.5
		for i in seg:
			var a0 := TAU * float(i) / float(seg)
			var a1 := TAU * float(i + 1) / float(seg)
			var p0 := Vector3(cos(a0) * radius, 0, sin(a0) * radius)
			var p1 := Vector3(cos(a1) * radius, 0, sin(a1) * radius)
			var shade := 0.82 + 0.18 * absf(sin(a0 + 0.6)) if shade_faces else 1.0
			_quad(centre + p0 + Vector3(0, -hy, 0), centre + p1 + Vector3(0, -hy, 0),
				centre + p1 + Vector3(0, hy, 0), centre + p0 + Vector3(0, hy, 0),
				col * shade, (p0 + p1).normalized())
			_quad(centre + Vector3(0, hy, 0), centre + p1 + Vector3(0, hy, 0),
				centre + p0 + Vector3(0, hy, 0), centre + Vector3(0, hy, 0),
				col, Vector3.UP)

	func build(mat: Material, mesh_name: String) -> MeshInstance3D:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mi := MeshInstance3D.new()
		mi.name = mesh_name
		mi.mesh = mesh
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return mi

	func tri_count() -> int:
		return indices.size() / 3

## ------------------------------------------------------------------ state
var def: Dictionary = {}
var room_w := 13.0
var room_d := 10.0
var room_h := 3.6
var built := false
var quality_level := 1

var _shell: Node3D = null
var _room: Node3D = null
var _dressing: MeshInstance3D = null
var _omni: OmniLight3D = null
var _npc: Node3D = null
var _secret: MeshInstance3D = null
var _door_l: Node3D = null
var _door_r: Node3D = null
var _colliders: Array = [] # [centre Vector3, size Vector3] room-local
var _counter_local := Vector3.ZERO
var _npc_local := Vector3.ZERO
var _secret_local := Vector3.ZERO
var _stats := {"draw_calls": 0, "tris": 0, "nodes": 0}
var _time := 0.0
var _sign_label: Label3D = null # P8-B1
var _float_label: Label3D = null # P8-B1 door name + [E] ENTER
var _beacon: MeshInstance3D = null # P8-B1 glowing door beam
var _door_ring: MeshInstance3D = null # P8-B1 pulsing door ring

func setup(p_def: Dictionary) -> void:
	add_to_group("localization_changed") # P8-B1 live EN/AR sign relabel
	def = p_def
	name = "Enterable_" + str(def["id"])
	room_w = float(def.get("w", 13.0))
	room_d = float(def.get("d", 10.0))
	room_h = float(def.get("h", 3.6))
	position = def["pos"]
	rotation_degrees.y = float(def.get("rot_y", 0.0))
	_build_shell()

func door_world_pos() -> Vector3:
	return global_position

func entry_spawn_world() -> Vector3:
	return to_global(Vector3(0.0, FLOOR_Y + 0.15, 1.8))

func entry_facing_yaw() -> float:
	var dir := (global_transform.basis * Vector3(0, 0, 1)).normalized()
	return atan2(-dir.x, -dir.z)

func counter_world_pos() -> Vector3:
	return to_global(_counter_local + Vector3(0, FLOOR_Y, 0))

func npc_world_pos() -> Vector3:
	return to_global(_npc_local + Vector3(0, FLOOR_Y, 0))

func secret_world_pos() -> Vector3:
	return to_global(_secret_local + Vector3(0, FLOOR_Y, 0))

func stats() -> Dictionary:
	return _stats

func apply_quality(level: int) -> void:
	quality_level = level
	var shell_range := 130.0 if level == 0 else 210.0
	if _shell:
		for n in _shell.get_children():
			if n is GeometryInstance3D:
				(n as GeometryInstance3D).visibility_range_end = shell_range
	if _dressing:
		_dressing.visible = level > 0
	if _omni:
		_omni.light_energy = 0.85 if level == 0 else 1.15
		_omni.omni_range = maxf(room_w, room_d) * (0.75 if level == 0 else 0.95)

func set_room_visible(v: bool) -> void:
	if _room:
		_room.visible = v

func play_door_swing() -> void:
	if _door_l == null:
		return
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_door_l, "rotation:y", -1.85, 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(_door_r, "rotation:y", 1.85, 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.chain().tween_interval(0.55)
	tw.set_parallel(true)
	tw.tween_property(_door_l, "rotation:y", 0.0, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(_door_r, "rotation:y", 0.0, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)

func _process(delta: float) -> void:
	_time += delta
	# P8-B1 door marker pulse (cheap; visibility ranges cull far doors).
	if _door_ring:
		var pulse := 1.0 + sin(_time * 3.4) * 0.13
		_door_ring.scale = Vector3(pulse, 1.0, pulse)
	if _float_label:
		_float_label.position.y = 5.6 + sin(_time * 1.8) * 0.16
	if not built or _room == null or not _room.visible:
		return
	if _npc:
		# P6-10 shopkeeper routine: breathing/weight shift, a slow work
		# cycle (step along the counter, lean in as if wiping/sorting/
		# typing, straighten), and turning to face the hero when he is
		# inside — staff notice you. Single batched mesh, zero extra DC.
		# READY-ANIM: staff play their Rocketbox idle/talk clip
		# pure; no code slide/bob/lean (feet sliding on an idle
		# clip read as disabled movement). Only facing turns.
		_npc.position.y = 0.0
		_npc.position.x = _npc_local.x
		_npc.rotation.x = 0.0
		var want_yaw := PI
		var director := get_tree().get_first_node_in_group("gameplay_director")
		if director != null and director.has_method("player_pos"):
			var hp: Vector3 = director.call("player_pos")
			if hp.y < -2.5: # hero inside an interior cell
				var local_hp := to_local(hp)
				var d := Vector2(local_hp.x - _npc.position.x, local_hp.z - _npc_local.z)
				if d.length() > 0.4:
					want_yaw = atan2(-d.x, -d.y) + PI
		_npc.rotation.y = lerp_angle(_npc.rotation.y, want_yaw, clampf(3.0 * delta, 0.0, 1.0))
	if _secret and _secret.visible:
		_secret.rotation.y += delta * 1.6
		_secret.position.y = _secret_local.y + sin(_time * 2.2) * 0.07

## ------------------------------------------------------------------ shell
func _build_shell() -> void:
	_shell = Node3D.new()
	_shell.name = "Shell"
	add_child(_shell)
	var accent: Color = def["accent"]
	var sign_col: Color = def["sign"]
	var wall_col: Color = def.get("shell_wall", Color(0.82, 0.78, 0.72))
	var b := Batch.new()
	b.shade_faces = false
	var sw := minf(room_w, 11.0)
	# Facade panel + side returns (proud of the host building face).
	b.box(Vector3(-sw * 0.25 - 1.1, 1.9, 0.10), Vector3(sw * 0.5 - 2.2 + 0.0, 3.8, 0.35), wall_col)
	b.box(Vector3(sw * 0.25 + 1.1, 1.9, 0.10), Vector3(sw * 0.5 - 2.2, 3.8, 0.35), wall_col)
	b.box(Vector3(0, 3.35, 0.10), Vector3(2.4, 0.9, 0.35), wall_col) # lintel
	b.box(Vector3(-sw * 0.5, 1.9, 0.55), Vector3(0.35, 3.8, 1.25), wall_col.darkened(0.08))
	b.box(Vector3(sw * 0.5, 1.9, 0.55), Vector3(0.35, 3.8, 1.25), wall_col.darkened(0.08))
	# Plinth + cornice + pilasters.
	b.box(Vector3(0, 0.18, -0.02), Vector3(sw + 0.5, 0.36, 0.5), accent.darkened(0.25))
	b.box(Vector3(0, 3.95, -0.05), Vector3(sw + 0.7, 0.28, 0.65), accent.darkened(0.15))
	for px in [-sw * 0.5 + 0.3, -1.45, 1.45, sw * 0.5 - 0.3]:
		b.box(Vector3(px, 1.95, -0.12), Vector3(0.42, 3.9, 0.22), accent)
	# Storefront windows (dark glass with mullions) flanking the door.
	for sx in [-1.0, 1.0]:
		var cx: float = sx * (sw * 0.25 + 1.1)
		var ww := sw * 0.5 - 2.6
		b.box(Vector3(cx, 1.75, -0.10), Vector3(ww, 2.5, 0.10), Color(0.10, 0.20, 0.30))
		b.box(Vector3(cx, 1.75, -0.16), Vector3(ww * 0.92, 2.3, 0.04), Color(0.22, 0.42, 0.58))
		for i in range(1, 4):
			b.box(Vector3(cx - ww * 0.5 + ww * float(i) / 4.0, 1.75, -0.19),
				Vector3(0.07, 2.3, 0.05), accent.darkened(0.3))
		b.box(Vector3(cx, 2.92, -0.19), Vector3(ww, 0.09, 0.05), accent.darkened(0.3))
		b.box(Vector3(cx, 0.58, -0.19), Vector3(ww, 0.09, 0.05), accent.darkened(0.3))
	# Sign band + canopy + threshold + planters.
	b.box(Vector3(0, 3.42, -0.28), Vector3(sw * 0.86, 0.78, 0.30), sign_col)
	b.box(Vector3(0, 2.86, -0.85), Vector3(4.6, 0.14, 1.5), accent.darkened(0.2))
	b.box(Vector3(0, 0.04, -0.75), Vector3(3.4, 0.08, 1.5), Color(0.45, 0.46, 0.48))
	for sx in [-1.0, 1.0]:
		b.box(Vector3(sx * 2.15, 0.30, -0.85), Vector3(0.85, 0.6, 0.85), accent.darkened(0.35))
		b.cyl(Vector3(sx * 2.15, 0.95, -0.85), 0.42, 0.75, Color(0.16, 0.42, 0.20), 8)
	# Bright trim strips merged into the lit batch (no extra draw call;
	# permanent daytime means emissive glow is not needed outside).
	b.box(Vector3(0, 2.78, -1.52), Vector3(4.4, 0.07, 0.10), sign_col.lightened(0.45))
	b.box(Vector3(0, 3.86, -0.46), Vector3(sw * 0.86, 0.08, 0.06), sign_col.lightened(0.35))
	b.box(Vector3(0, 0.10, -1.52), Vector3(3.2, 0.05, 0.14), sign_col.lightened(0.30))
	var shell_mi := b.build(mat_lit(), "ShellBatch")
	shell_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_shell.add_child(shell_mi)
	# P8-B1: sign text in the active language (was Arabic-only).
	var label := Label3D.new()
	label.name = "SignLabel"
	_sign_label = label
	label.text = Localization.t(str(def.get("name_en", def["name_ar"])), str(def["name_ar"]))
	label.font_size = 160
	label.pixel_size = 0.0042 * minf(1.0, 20.0 / maxf(float(label.text.length()), 1.0))
	label.modulate = Color(1.0, 0.97, 0.90)
	label.outline_size = 14
	label.outline_modulate = Color(0, 0, 0, 0.75)
	label.position = Vector3(0, 3.42, -0.46)
	label.rotation.y = PI
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shell.add_child(label)
	# Swinging double door (opaque tinted glass + frame, 1 mesh per wing).
	_door_l = _make_door_wing(-1.0)
	_door_r = _make_door_wing(1.0)
	_shell.add_child(_door_l)
	_shell.add_child(_door_r)
	_build_door_marker(accent)
	# Shell colliders: facade segments + closed-door blocker, so the
	# player/car cannot walk through the storefront; entry is the [E]
	# prompt (TeleportService), exactly like GTA interior doors.
	var body := StaticBody3D.new()
	body.name = "ShellColliders"
	body.collision_layer = 1
	body.collision_mask = 0
	var seg_w2 := sw * 0.5 - 1.1
	for entry in [
		[Vector3(-(1.1 + seg_w2 * 0.5), 1.9, 0.10), Vector3(seg_w2, 3.8, 0.45)],
		[Vector3(1.1 + seg_w2 * 0.5, 1.9, 0.10), Vector3(seg_w2, 3.8, 0.45)],
		[Vector3(0, 1.35, 0.0), Vector3(2.2, 2.7, 0.30)],
		[Vector3(-sw * 0.5, 1.9, 0.55), Vector3(0.4, 3.8, 1.3)],
		[Vector3(sw * 0.5, 1.9, 0.55), Vector3(0.4, 3.8, 1.3)],
	]:
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = entry[1]
		col.shape = shape
		col.position = entry[0]
		body.add_child(col)
	_shell.add_child(body)
	apply_quality(quality_level)

## P8-B1: OBVIOUS door marker — tall glowing beam + pulsing ground ring
## + floating name label, readable from down the street. Visibility
## ranged (beam/label 220 m, ring 90 m) so distant doors cost nothing.
func _build_door_marker(accent: Color) -> void:
	var col := Color(1.0, 0.78, 0.25) # GTA-gold door marker, all enterables
	_beacon = MeshInstance3D.new()
	_beacon.name = "DoorBeacon"
	var bm := CylinderMesh.new()
	bm.top_radius = 0.48
	bm.bottom_radius = 0.88
	bm.height = 15.0
	bm.radial_segments = 12
	_beacon.mesh = bm
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(col.r, col.g, col.b, 0.30)
	bmat.emission_enabled = true
	bmat.emission = col
	bmat.emission_energy_multiplier = 1.6
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_beacon.material_override = bmat
	_beacon.position = Vector3(0, 7.5, -1.15)
	_beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon.visibility_range_end = 220.0
	_shell.add_child(_beacon)
	_door_ring = MeshInstance3D.new()
	_door_ring.name = "DoorRing"
	var tm := TorusMesh.new()
	tm.inner_radius = 1.25
	tm.outer_radius = 1.55
	tm.rings = 28
	tm.ring_segments = 6
	_door_ring.mesh = tm
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(col.r, col.g, col.b, 0.92)
	rmat.emission_enabled = true
	rmat.emission = col
	rmat.emission_energy_multiplier = 1.8
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_door_ring.material_override = rmat
	_door_ring.position = Vector3(0, 0.14, -1.15)
	_door_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_door_ring.visibility_range_end = 110.0
	_shell.add_child(_door_ring)
	_float_label = Label3D.new()
	_float_label.name = "DoorFloatLabel"
	_float_label.font_size = 72
	_float_label.pixel_size = 0.0085
	_float_label.modulate = Color(1.0, 0.88, 0.42)
	_float_label.outline_size = 16
	_float_label.outline_modulate = Color(0, 0, 0, 0.9)
	_float_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_float_label.no_depth_test = true
	_float_label.position = Vector3(0, 5.6, -1.15)
	_float_label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_float_label.visibility_range_end = 220.0
	_shell.add_child(_float_label)
	refresh()

## P8-B1: language toggled — relabel sign + floating door label.
func refresh() -> void:
	if def.is_empty():
		return
	var nm := Localization.t(str(def.get("name_en", def.get("name_ar", ""))),
		str(def.get("name_ar", "")))
	if _sign_label:
		_sign_label.text = nm
		_sign_label.pixel_size = 0.0042 * minf(1.0, 20.0 / maxf(float(nm.length()), 1.0))
	if _float_label:
		_float_label.text = "⌂ %s\n%s" % [nm,
			Localization.t("ENTER", "ENTER")]

func _make_door_wing(side: float) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = "DoorWingL" if side < 0.0 else "DoorWingR"
	pivot.position = Vector3(side * 1.1, 0.0, -0.05)
	var b := Batch.new()
	b.shade_faces = false
	var accent: Color = def["accent"]
	var cx := -side * 0.55
	b.box(Vector3(cx, 1.35, 0), Vector3(1.06, 2.7, 0.09), accent.darkened(0.35))
	b.box(Vector3(cx, 1.62, -0.055), Vector3(0.86, 1.85, 0.04), Color(0.30, 0.52, 0.68))
	b.box(Vector3(cx, 0.42, -0.055), Vector3(0.86, 0.62, 0.04), accent.darkened(0.15))
	b.box(Vector3(-side * 0.14, 1.15, -0.11), Vector3(0.07, 0.55, 0.07), Color(0.85, 0.72, 0.35))
	var mi := b.build(mat_lit(), "Wing")
	pivot.add_child(mi)
	return pivot

## ------------------------------------------------------------------- room
func build_room() -> void:
	if built:
		return
	built = true
	_room = Node3D.new()
	_room.name = "Room"
	_room.position = Vector3(0, FLOOR_Y, 0)
	_room.visible = false
	add_child(_room)
	_colliders.clear()
	var main := Batch.new()
	var dress := Batch.new()
	var glass := Batch.new()
	glass.shade_faces = false
	_build_room_shell(main, glass)
	match str(def["kind"]):
		"gunshop": _layout_gunshop(main, dress, glass)
		"garage": _layout_garage(main, dress, glass)
		"police": _layout_police(main, dress, glass)
		"hospital": _layout_hospital(main, dress, glass)
		"house": _layout_house(main, dress, glass)
		"hotel": _layout_hotel(main, dress, glass)
	if bool(def.get("stairs", false)):
		_build_stairs_mezzanine(main, dress)
	_detail_pass(main, dress, glass) # Phase 4 WS-B
	# Floor (CC0 texture, baked light-pool vertex tint).
	_room.add_child(_build_floor())
	var main_mi := main.build(mat_unshaded(), "RoomBatch")
	_room.add_child(main_mi)
	_dressing = dress.build(mat_unshaded(), "DressingBatch")
	_room.add_child(_dressing)
	var glass_mi := glass.build(mat_glass(), "GlassBatch")
	_room.add_child(glass_mi)
	if str(def["kind"]) == "hotel":
		_build_ready_hotel_props() # PHASE3 U06 ready CC0 furniture
	_build_npc()
	_build_secret()
	_build_colliders()
	_omni = OmniLight3D.new()
	_omni.name = "RoomLight"
	_omni.position = Vector3(0, room_h - 0.45, room_d * 0.5)
	_omni.light_color = Color(1.0, 0.93, 0.82)
	_omni.light_energy = 1.6 # PHASE8 lobby furniture reads, not silhouettes
	_omni.omni_range = 14.0
	_omni.shadow_enabled = false
	_room.add_child(_omni)
	if bool(def.get("stairs", false)):
		# SLICE D: warm light over the staircase/mezzanine so the
		# climb reads clearly (Slice A dark-interior error).
		var omni2 := OmniLight3D.new()
		omni2.name = "StairsLight"
		omni2.position = Vector3(3.4, room_h - 0.6, room_d * 0.72)
		omni2.light_color = Color(1.0, 0.90, 0.74)
		omni2.light_energy = 1.5 # PHASE8
		omni2.omni_range = 11.0
		omni2.shadow_enabled = false
		_room.add_child(omni2)
	apply_quality(quality_level)
	# Stats: draw calls = mesh instances in room, tris from batches.
	var tris := main.tri_count() + dress.tri_count() + glass.tri_count()
	var dc := 3
	var nodes := 0
	var stack: Array = [_room]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		nodes += 1
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D and (n as MeshInstance3D).mesh:
			var mi := n as MeshInstance3D
			if mi.name not in ["RoomBatch", "DressingBatch", "GlassBatch"]:
				dc += 1
				for s in mi.mesh.get_surface_count():
					var arr := mi.mesh.surface_get_arrays(s)
					if arr[Mesh.ARRAY_INDEX] is PackedInt32Array:
						tris += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
					elif arr[Mesh.ARRAY_VERTEX] is PackedVector3Array:
						tris += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	_stats = {"draw_calls": dc, "tris": tris, "nodes": nodes}

func free_room() -> void:
	if not built:
		return
	built = false
	if _room:
		_room.queue_free()
		_room = null
	_dressing = null
	_omni = null
	_npc = null
	_secret = null
	_stats = {"draw_calls": 0, "tris": 0, "nodes": 0}

func _build_floor() -> MeshInstance3D:
	var seg_x := 10
	var seg_z := 8
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var tile := 3.2 # metres per texture repeat
	for iz in seg_z + 1:
		for ix in seg_x + 1:
			var x := -room_w * 0.5 + room_w * float(ix) / float(seg_x)
			var z := room_d * float(iz) / float(seg_z)
			verts.append(Vector3(x, 0.0, z))
			normals.append(Vector3.UP)
			uvs.append(Vector2((x + room_w * 0.5) / tile, z / tile))
			# Baked pools under the two ceiling light rows + edge AO.
			var pool := 0.72
			for lz in [room_d * 0.28, room_d * 0.72]:
				var d2: float = (x * x) * 0.35 + (z - lz) * (z - lz)
				pool += 0.38 * exp(-d2 / 14.0)
			var edge := clampf(minf(room_w * 0.5 - absf(x), minf(z, room_d - z)) / 1.6, 0.0, 1.0)
			var v := pool * (0.78 + 0.22 * edge)
			colors.append(Color(v, v, v))
	for iz in seg_z:
		for ix in seg_x:
			var a := iz * (seg_x + 1) + ix
			var b2 := a + 1
			var c := a + seg_x + 1
			var d2 := c + 1
			indices.append_array([a, c, b2, b2, c, d2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = floor_texture(str(def.get("floor", "wood")))
	mat.albedo_color = def.get("floor_tint", Color.WHITE)
	mat.vertex_color_use_as_albedo = true
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mat.texture_repeat = 1 # TEXTURE_REPEAT_ENABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.name = "Floor"
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

func _build_room_shell(main: Batch, glass: Batch) -> void:
	var wall: Color = def["wall"]
	var accent: Color = def["accent"]
	var wains := wall.lerp(accent, 0.42).darkened(0.12)
	var hw := room_w * 0.5
	# Walls: upper plaster + wainscot band + accent stripe + skirting.
	# Back wall (z = room_d), side walls, front wall with door opening.
	main.box(Vector3(0, room_h * 0.5, room_d + 0.09), Vector3(room_w + 0.4, room_h, 0.18), wall)
	main.box(Vector3(0, 0.55, room_d - 0.02), Vector3(room_w, 1.1, 0.06), wains)
	main.box(Vector3(0, 1.16, room_d - 0.02), Vector3(room_w, 0.10, 0.07), accent)
	for sx in [-1.0, 1.0]:
		main.box(Vector3(sx * (hw + 0.09), room_h * 0.5, room_d * 0.5),
			Vector3(0.18, room_h, room_d + 0.4), wall.darkened(0.05))
		main.box(Vector3(sx * (hw - 0.02), 0.55, room_d * 0.5), Vector3(0.06, 1.1, room_d), wains)
		main.box(Vector3(sx * (hw - 0.02), 1.16, room_d * 0.5), Vector3(0.07, 0.10, room_d), accent)
	# Front wall segments + lintel (door opening 2.2 wide, 2.7 high).
	var seg_w := hw - 1.1
	for sx in [-1.0, 1.0]:
		main.box(Vector3(sx * (1.1 + seg_w * 0.5), room_h * 0.5, -0.09),
			Vector3(seg_w, room_h, 0.18), wall)
		main.box(Vector3(sx * (1.1 + seg_w * 0.5), 0.55, 0.02), Vector3(seg_w, 1.1, 0.06), wains)
		# Fake-lit window panels (daylight glow, no see-through needed).
		var wx: float = sx * (hw * 0.55)
		main.box(Vector3(wx, 2.05, 0.03), Vector3(2.6, 1.7, 0.05), Color(0.55, 0.75, 0.92) * 1.25)
		main.box(Vector3(wx, 2.05, 0.07), Vector3(2.7, 0.09, 0.05), accent.darkened(0.3))
		main.box(Vector3(wx, 2.05, 0.07), Vector3(0.09, 1.8, 0.05), accent.darkened(0.3))
		main.box(Vector3(wx, 2.93, 0.07), Vector3(2.7, 0.09, 0.05), accent.darkened(0.3))
		main.box(Vector3(wx, 1.17, 0.07), Vector3(2.7, 0.09, 0.05), accent.darkened(0.3))
	main.box(Vector3(0, 2.7 + (room_h - 2.7) * 0.5, -0.09), Vector3(2.2, room_h - 2.7, 0.18), wall)
	# Interior side of the door (closed wings + frame + exit sign).
	main.box(Vector3(-0.56, 1.35, 0.02), Vector3(1.08, 2.7, 0.08), accent.darkened(0.35))
	main.box(Vector3(0.56, 1.35, 0.02), Vector3(1.08, 2.7, 0.08), accent.darkened(0.35))
	glass.box(Vector3(-0.56, 1.70, 0.07), Vector3(0.82, 1.6, 0.03), Color(0.65, 0.82, 0.95, 0.45))
	glass.box(Vector3(0.56, 1.70, 0.07), Vector3(0.82, 1.6, 0.03), Color(0.65, 0.82, 0.95, 0.45))
	main.box(Vector3(0, 2.92, 0.06), Vector3(1.5, 0.34, 0.06), Color(0.15, 0.75, 0.35) * 1.5)
	# Ceiling + beams + emissive light panels.
	main.box(Vector3(0, room_h + 0.09, room_d * 0.5), Vector3(room_w + 0.4, 0.18, room_d + 0.4),
		wall.lightened(0.18))
	for i in range(1, 4):
		main.box(Vector3(0, room_h - 0.09, room_d * float(i) / 4.0),
			Vector3(room_w, 0.18, 0.28), accent.darkened(0.45))
	for lz in [room_d * 0.28, room_d * 0.72]:
		for lx in [-room_w * 0.26, room_w * 0.26]:
			main.box(Vector3(lx, room_h - 0.04, lz), Vector3(2.2, 0.07, 0.9),
				Color(1.0, 0.95, 0.85) * 1.9)
	# Wall colliders.
	_colliders.append([Vector3(0, -0.1, room_d * 0.5), Vector3(room_w + 1.0, 0.2, room_d + 1.0)])
	_colliders.append([Vector3(0, room_h + 0.1, room_d * 0.5), Vector3(room_w + 1.0, 0.2, room_d + 1.0)])
	_colliders.append([Vector3(0, room_h * 0.5, room_d + 0.15), Vector3(room_w + 0.6, room_h, 0.3)])
	_colliders.append([Vector3(-hw - 0.15, room_h * 0.5, room_d * 0.5), Vector3(0.3, room_h, room_d + 0.6)])
	_colliders.append([Vector3(hw + 0.15, room_h * 0.5, room_d * 0.5), Vector3(0.3, room_h, room_d + 0.6)])
	_colliders.append([Vector3(-(1.1 + seg_w * 0.5), room_h * 0.5, -0.15), Vector3(seg_w, room_h, 0.3)])
	_colliders.append([Vector3(1.1 + seg_w * 0.5, room_h * 0.5, -0.15), Vector3(seg_w, room_h, 0.3)])
	_colliders.append([Vector3(0, 1.35, -0.15), Vector3(2.2, 2.7, 0.3)])

func _build_colliders() -> void:
	var body := StaticBody3D.new()
	body.name = "RoomColliders"
	body.collision_layer = 1
	body.collision_mask = 0
	for entry in _colliders:
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = entry[1]
		col.shape = shape
		col.position = entry[0]
		body.add_child(col)
	_room.add_child(body)

func _col(centre: Vector3, size: Vector3) -> void:
	_colliders.append([centre, size])

## ------------------------------------------------------- furniture helpers
func _counter(main: Batch, centre: Vector3, width: float, body_col: Color, top_col: Color) -> void:
	main.box(centre + Vector3(0, 0.52, 0), Vector3(width, 1.04, 0.95), body_col)
	main.box(centre + Vector3(0, 1.08, 0), Vector3(width + 0.18, 0.09, 1.12), top_col)
	main.box(centre + Vector3(0, 0.72, -0.50), Vector3(width * 0.92, 0.10, 0.04),
		Color(def["accent"]) * 1.35)
	_col(centre + Vector3(0, 0.55, 0), Vector3(width, 1.1, 1.05))
	_counter_local = centre + Vector3(0, 0, -1.15)

func _shelf(main: Batch, dress: Batch, centre: Vector3, width: float, height: float,
		yaw: float, goods: Array) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var at := func(local: Vector3) -> Vector3: return centre + basis * local
	main.box(at.call(Vector3(0, height * 0.5, 0.22)), Vector3(width, height, 0.08),
		Color(0.32, 0.26, 0.20), yaw)
	for sx in [-1.0, 1.0]:
		main.box(at.call(Vector3(sx * (width * 0.5 - 0.05), height * 0.5, 0)),
			Vector3(0.10, height, 0.52), Color(0.40, 0.32, 0.24), yaw)
	var rows := 4
	for r in rows:
		var y := 0.25 + (height - 0.45) * float(r) / float(rows - 1)
		main.box(at.call(Vector3(0, y, 0)), Vector3(width, 0.06, 0.52),
			Color(0.48, 0.38, 0.28), yaw)
		var n := int(width / 0.34)
		for i in n:
			var gx := -width * 0.5 + 0.22 + float(i) * 0.34
			var col: Color = goods[(i + r * 3) % goods.size()]
			var gh := 0.30 + 0.10 * float((i * 7 + r * 3) % 3) / 2.0
			dress.box(at.call(Vector3(gx, y + 0.03 + gh * 0.5, -0.05)),
				Vector3(0.24, gh, 0.30), col, yaw)
	_col(centre + Vector3(0, height * 0.5, 0), Vector3(width, height, 0.7))

func _table(main: Batch, centre: Vector3, top: Color, yaw: float = 0.0) -> void:
	main.box(centre + Vector3(0, 0.74, 0), Vector3(1.25, 0.07, 0.85), top, yaw)
	for sx in [-0.52, 0.52]:
		for sz in [-0.32, 0.32]:
			var off := Basis(Vector3.UP, yaw) * Vector3(sx, 0, sz)
			main.box(centre + off + Vector3(0, 0.36, 0), Vector3(0.07, 0.72, 0.07),
				Color(0.25, 0.22, 0.20), yaw)

func _chair(main: Batch, centre: Vector3, col: Color, yaw: float) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var at := func(local: Vector3) -> Vector3: return centre + basis * local
	main.box(at.call(Vector3(0, 0.46, 0)), Vector3(0.46, 0.07, 0.44), col, yaw)
	main.box(at.call(Vector3(0, 0.78, 0.22)), Vector3(0.46, 0.62, 0.07), col.darkened(0.12), yaw)
	for sx in [-0.18, 0.18]:
		for sz in [-0.17, 0.17]:
			main.box(at.call(Vector3(sx, 0.22, sz)), Vector3(0.06, 0.44, 0.06),
				Color(0.22, 0.20, 0.19), yaw)

func _sofa(main: Batch, centre: Vector3, col: Color, yaw: float) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var at := func(local: Vector3) -> Vector3: return centre + basis * local
	main.box(at.call(Vector3(0, 0.42, 0)), Vector3(2.1, 0.55, 0.92), col, yaw)
	main.box(at.call(Vector3(0, 0.82, 0.38)), Vector3(2.1, 0.75, 0.24), col.darkened(0.10), yaw)
	for sx in [-0.95, 0.95]:
		main.box(at.call(Vector3(sx, 0.62, 0)), Vector3(0.26, 0.62, 0.92), col.darkened(0.16), yaw)
	for sx in [-0.48, 0.48]:
		main.box(at.call(Vector3(sx, 0.72, -0.05)), Vector3(0.86, 0.16, 0.72), col.lightened(0.10), yaw)
	_col(centre + Vector3(0, 0.5, 0), Vector3(2.1, 1.0, 0.95))

func _plant(main: Batch, dress: Batch, centre: Vector3, scale_f: float = 1.0) -> void:
	main.cyl(centre + Vector3(0, 0.26 * scale_f, 0), 0.30 * scale_f, 0.52 * scale_f,
		Color(0.55, 0.32, 0.20), 9)
	dress.cyl(centre + Vector3(0, 0.95 * scale_f, 0), 0.44 * scale_f, 0.85 * scale_f,
		Color(0.15, 0.44, 0.20), 8)
	dress.cyl(centre + Vector3(0.12, 1.35 * scale_f, 0.08), 0.30 * scale_f, 0.6 * scale_f,
		Color(0.20, 0.55, 0.24), 8)

func _poster(main: Batch, centre: Vector3, size: Vector2, col: Color, yaw: float) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var at := func(local: Vector3) -> Vector3: return centre + basis * local
	main.box(at.call(Vector3.ZERO), Vector3(size.x, size.y, 0.04), Color(0.16, 0.15, 0.16), yaw)
	main.box(at.call(Vector3(0, 0, -0.035)), Vector3(size.x * 0.88, size.y * 0.86, 0.02), col, yaw)
	main.box(at.call(Vector3(0, size.y * 0.28, -0.05)), Vector3(size.x * 0.7, size.y * 0.16, 0.02),
		Color(0.96, 0.94, 0.88), yaw)

func _monitor(dress: Batch, centre: Vector3, yaw: float) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var at := func(local: Vector3) -> Vector3: return centre + basis * local
	dress.box(at.call(Vector3(0, 0.28, 0)), Vector3(0.62, 0.40, 0.05), Color(0.08, 0.09, 0.11), yaw)
	dress.box(at.call(Vector3(0, 0.28, -0.035)), Vector3(0.55, 0.33, 0.02),
		Color(0.35, 0.75, 0.95) * 1.5, yaw)
	dress.box(at.call(Vector3(0, 0.03, 0.05)), Vector3(0.30, 0.05, 0.22), Color(0.12, 0.12, 0.14), yaw)

## ---------------------------------------------------------------- layouts
func _layout_gunshop(main: Batch, dress: Batch, glass: Batch) -> void:
	var hw := room_w * 0.5
	_counter(main, Vector3(0, 0, room_d - 2.3), 5.6, Color(0.20, 0.22, 0.26), Color(0.45, 0.34, 0.22))
	_npc_local = Vector3(0.8, 0, room_d - 1.35)
	# Wall racks with rifle silhouettes (back + both sides).
	for rx in [-3.6, 3.6]:
		main.box(Vector3(rx, 1.85, room_d - 0.16), Vector3(3.4, 1.9, 0.10), Color(0.30, 0.24, 0.18))
		for i in 5:
			var gx: float = rx - 1.3 + float(i) * 0.65
			dress.box(Vector3(gx, 1.85, room_d - 0.30), Vector3(0.09, 1.25, 0.09), Color(0.10, 0.10, 0.12))
			dress.box(Vector3(gx, 1.45, room_d - 0.32), Vector3(0.11, 0.42, 0.13), Color(0.42, 0.28, 0.16))
			dress.box(Vector3(gx, 2.28, room_d - 0.30), Vector3(0.05, 0.30, 0.05), Color(0.16, 0.16, 0.18))
	for sx in [-1.0, 1.0]:
		_shelf(main, dress, Vector3(sx * (hw - 0.45), 0, 4.6), 5.2, 2.3, sx * PI * 0.5,
			[Color(0.45, 0.38, 0.22), Color(0.30, 0.36, 0.24), Color(0.55, 0.30, 0.18), Color(0.25, 0.28, 0.34)])
	# Glass display cases with pistols.
	for cx in [-2.6, 2.6]:
		main.box(Vector3(cx, 0.48, 4.4), Vector3(2.0, 0.96, 0.85), Color(0.24, 0.26, 0.30))
		glass.box(Vector3(cx, 1.12, 4.4), Vector3(1.9, 0.34, 0.75), Color(0.70, 0.85, 0.95, 0.35))
		for i in 3:
			dress.box(Vector3(cx - 0.55 + float(i) * 0.55, 1.02, 4.4),
				Vector3(0.30, 0.08, 0.12), Color(0.12, 0.12, 0.14), 0.4)
		_col(Vector3(cx, 0.6, 4.4), Vector3(2.0, 1.2, 0.9))
	# Crates + barrels + safe (secret behind crates, back-left corner).
	for i in 3:
		main.box(Vector3(-hw + 0.75, 0.38 + float(i) * 0.72, room_d - 0.85),
			Vector3(1.05, 0.70, 1.05), Color(0.48, 0.38, 0.24), float(i) * 0.16)
	main.box(Vector3(hw - 0.8, 0.62, room_d - 0.8), Vector3(1.1, 1.24, 1.1), Color(0.22, 0.30, 0.26))
	main.cyl(Vector3(hw - 0.65, 0.48, 1.6), 0.34, 0.96, Color(0.35, 0.42, 0.30), 10)
	main.cyl(Vector3(-hw + 0.65, 0.48, 1.6), 0.34, 0.96, Color(0.50, 0.36, 0.20), 10)
	_poster(main, Vector3(-3.4, 2.1, 0.10), Vector2(1.5, 1.9), Color(0.72, 0.30, 0.16), PI)
	_poster(main, Vector3(3.4, 2.1, 0.10), Vector2(1.5, 1.9), Color(0.20, 0.34, 0.52), PI)
	_secret_local = Vector3(-hw + 1.9, 0.55, room_d - 0.75)

func _layout_garage(main: Batch, dress: Batch, glass: Batch) -> void:
	var hw := room_w * 0.5
	_counter(main, Vector3(-hw + 2.6, 0, room_d - 1.6), 3.6, Color(0.24, 0.30, 0.38), Color(0.55, 0.56, 0.58))
	_npc_local = Vector3(-hw + 2.6, 0, room_d - 0.75)
	# Car on a two-post lift (batched silhouette, centre of the bay).
	var car := Vector3(1.6, 0, 5.4)
	for px in [-1.9, 1.9]:
		main.box(car + Vector3(px, 1.5, 0), Vector3(0.34, 3.0, 0.5), Color(0.78, 0.55, 0.14))
		main.box(car + Vector3(px, 0.55, 0), Vector3(0.5, 0.18, 2.2), Color(0.30, 0.30, 0.32))
	main.box(car + Vector3(0, 1.02, 0), Vector3(4.3, 0.62, 1.82), Color(0.72, 0.16, 0.14))
	main.box(car + Vector3(-0.25, 1.52, 0), Vector3(2.2, 0.55, 1.66), Color(0.16, 0.24, 0.34))
	main.box(car + Vector3(0, 0.68, 0), Vector3(4.0, 0.16, 1.7), Color(0.14, 0.14, 0.16))
	for wx in [-1.45, 1.45]:
		for wz in [-0.85, 0.85]:
			main.cyl(car + Vector3(wx, 0.62, wz), 0.34, 0.24, Color(0.08, 0.08, 0.09), 12)
	_col(car + Vector3(0, 1.0, 0), Vector3(4.4, 2.0, 2.0))
	# Roller shutter on the right wall, tool cabinets, tire stacks.
	main.box(Vector3(hw - 0.06, 1.7, 5.2), Vector3(0.10, 3.4, 4.6), Color(0.52, 0.55, 0.58))
	for i in 7:
		main.box(Vector3(hw - 0.13, 0.35 + float(i) * 0.45, 5.2), Vector3(0.05, 0.07, 4.6),
			Color(0.36, 0.38, 0.41))
	for i in 3:
		main.box(Vector3(-hw + 0.55, 0.75, 2.2 + float(i) * 1.35), Vector3(0.85, 1.5, 1.15),
			Color(0.68, 0.18, 0.16))
		for dr in 4:
			dress.box(Vector3(-hw + 1.0, 0.35 + float(dr) * 0.34, 2.2 + float(i) * 1.35),
				Vector3(0.05, 0.05, 0.85), Color(0.85, 0.85, 0.87))
	for tx in [hw - 0.8, hw - 1.9]:
		for i in 3:
			main.cyl(Vector3(tx, 0.20 + float(i) * 0.38, room_d - 0.8), 0.42, 0.34,
				Color(0.10, 0.10, 0.11), 12)
	_shelf(main, dress, Vector3(2.8, 0, room_d - 0.45), 5.4, 2.3, 0.0,
		[Color(0.75, 0.55, 0.15), Color(0.25, 0.45, 0.65), Color(0.65, 0.25, 0.20), Color(0.35, 0.55, 0.35)])
	# Workbench + oil stains + hanging lamp cones.
	_table(main, Vector3(-2.8, 0, room_d - 1.5), Color(0.42, 0.34, 0.26))
	dress.box(Vector3(-2.8, 0.92, room_d - 1.5), Vector3(0.9, 0.22, 0.5), Color(0.30, 0.32, 0.36))
	for stain in [Vector3(0.4, 0.012, 3.2), Vector3(3.4, 0.012, 7.4), Vector3(-3.6, 0.012, 5.6)]:
		main.cyl(stain, 0.85, 0.02, Color(0.10, 0.10, 0.12), 12)
	_poster(main, Vector3(-4.2, 2.2, 0.10), Vector2(1.7, 1.3), Color(0.85, 0.60, 0.16), PI)
	_secret_local = Vector3(hw - 1.35, 1.55, room_d - 0.8)

func _layout_police(main: Batch, dress: Batch, glass: Batch) -> void:
	var hw := room_w * 0.5
	_counter(main, Vector3(-1.6, 0, room_d - 2.4), 5.2, Color(0.16, 0.26, 0.48), Color(0.62, 0.64, 0.68))
	_npc_local = Vector3(-1.6, 0, room_d - 1.5)
	# Holding cells with bars (right side).
	for cell_i in 2:
		var cz := 2.6 + float(cell_i) * 3.1
		main.box(Vector3(hw - 0.15, 1.5, cz), Vector3(0.12, 3.0, 2.9), Color(0.62, 0.66, 0.70))
		main.box(Vector3(hw - 1.5, 0.30, cz), Vector3(2.4, 0.18, 0.95), Color(0.45, 0.48, 0.52))
		main.box(Vector3(hw - 2.3, 0.52, cz), Vector3(0.7, 0.16, 0.85), Color(0.80, 0.82, 0.85))
		for bar in 9:
			main.box(Vector3(hw - 2.75, 1.45, cz - 1.35 + float(bar) * 0.34),
				Vector3(0.06, 2.9, 0.06), Color(0.30, 0.33, 0.38))
		main.box(Vector3(hw - 2.75, 2.92, cz), Vector3(0.09, 0.12, 2.9), Color(0.22, 0.26, 0.34))
		_col(Vector3(hw - 2.75, 1.45, cz), Vector3(0.25, 2.9, 2.95))
	# Desks with monitors + chairs (left).
	for dz in [3.0, 5.6]:
		_table(main, Vector3(-hw + 1.9, 0, dz), Color(0.52, 0.44, 0.34))
		_monitor(dress, Vector3(-hw + 1.9, 0.78, dz), -PI * 0.5)
		_chair(main, Vector3(-hw + 2.9, 0, dz), Color(0.18, 0.22, 0.34), -PI * 0.5)
		_col(Vector3(-hw + 1.9, 0.5, dz), Vector3(1.3, 1.0, 0.95))
	# Notice board, flag panel, lockers, waiting bench.
	main.box(Vector3(-4.4, 2.0, room_d - 0.10), Vector3(2.6, 1.5, 0.07), Color(0.72, 0.60, 0.42))
	for i in 8:
		dress.box(Vector3(-5.35 + float(i % 4) * 0.62, 1.68 + float(i / 4) * 0.62, room_d - 0.16),
			Vector3(0.44, 0.52, 0.03), Color(0.94, 0.93, 0.88))
	main.box(Vector3(2.2, 2.35, room_d - 0.08), Vector3(2.2, 0.42, 0.05), Color(0.78, 0.16, 0.18))
	main.box(Vector3(2.2, 1.93, room_d - 0.08), Vector3(2.2, 0.42, 0.05), Color(0.95, 0.95, 0.95))
	main.box(Vector3(2.2, 1.51, room_d - 0.08), Vector3(2.2, 0.42, 0.05), Color(0.10, 0.10, 0.12))
	for i in 4:
		main.box(Vector3(-hw + 0.45, 1.0, room_d - 0.7 - float(i) * 0.0), Vector3(0.7, 2.0, 0.55),
			Color(0.30, 0.38, 0.50))
		break
	_sofa(main, Vector3(-3.4, 0, 1.5), Color(0.20, 0.30, 0.52), PI)
	_plant(main, dress, Vector3(3.2, 0, 1.3))
	_secret_local = Vector3(-hw + 0.95, 1.35, room_d - 0.7)

func _layout_hospital(main: Batch, dress: Batch, glass: Batch) -> void:
	var hw := room_w * 0.5
	_counter(main, Vector3(2.2, 0, room_d - 2.2), 4.6, Color(0.88, 0.90, 0.92), Color(0.30, 0.62, 0.68))
	_npc_local = Vector3(2.2, 0, room_d - 1.3)
	# Emissive cross over reception.
	main.box(Vector3(2.2, 2.75, room_d - 0.12), Vector3(0.34, 1.05, 0.08), Color(0.15, 0.80, 0.45) * 1.7)
	main.box(Vector3(2.2, 2.75, room_d - 0.12), Vector3(1.05, 0.34, 0.08), Color(0.15, 0.80, 0.45) * 1.7)
	# Beds with curtains + IV stands (left wall).
	for i in 3:
		var bz := 2.4 + float(i) * 2.9
		main.box(Vector3(-hw + 1.35, 0.48, bz), Vector3(2.3, 0.28, 1.15), Color(0.92, 0.94, 0.96))
		main.box(Vector3(-hw + 1.55, 0.66, bz), Vector3(1.75, 0.14, 1.05), Color(0.45, 0.75, 0.82))
		main.box(Vector3(-hw + 0.55, 0.70, bz), Vector3(0.55, 0.18, 0.85), Color(0.97, 0.97, 0.98))
		main.box(Vector3(-hw + 0.32, 0.75, bz), Vector3(0.10, 1.1, 1.2), Color(0.62, 0.66, 0.70))
		for lx in [-0.95, 0.95]:
			for lz in [-0.45, 0.45]:
				main.box(Vector3(-hw + 1.35 + lx, 0.17, bz + lz), Vector3(0.08, 0.34, 0.08),
					Color(0.40, 0.44, 0.48))
		_col(Vector3(-hw + 1.35, 0.5, bz), Vector3(2.35, 1.0, 1.2))
		dress.box(Vector3(-hw + 2.75, 1.05, bz), Vector3(0.06, 2.1, 0.06), Color(0.70, 0.73, 0.76))
		dress.box(Vector3(-hw + 2.75, 1.85, bz), Vector3(0.22, 0.42, 0.10),
			Color(0.75, 0.90, 0.98) * 1.2)
		if i < 2:
			glass.box(Vector3(-hw + 1.5, 1.45, bz + 1.45), Vector3(2.6, 2.2, 0.05),
				Color(0.55, 0.85, 0.88, 0.40))
	# Waiting chairs + cabinets + plant.
	for i in 4:
		_chair(main, Vector3(hw - 0.75, 0, 2.0 + float(i) * 1.05), Color(0.30, 0.62, 0.68), PI * 0.5)
	_shelf(main, dress, Vector3(-2.6, 0, room_d - 0.45), 3.6, 2.2, 0.0,
		[Color(0.94, 0.95, 0.96), Color(0.55, 0.80, 0.85), Color(0.85, 0.55, 0.50), Color(0.60, 0.85, 0.65)])
	_plant(main, dress, Vector3(hw - 0.8, 0, room_d - 0.8))
	_poster(main, Vector3(4.6, 2.1, 0.10), Vector2(1.4, 1.8), Color(0.35, 0.75, 0.80), PI)
	_secret_local = Vector3(-hw + 0.75, 0.95, room_d - 0.75)

func _layout_house(main: Batch, dress: Batch, glass: Batch) -> void:
	var hw := room_w * 0.5
	# Living room: sofa, rug, TV, coffee table, bookshelf, plant.
	_sofa(main, Vector3(-2.4, 0, 3.4), Color(0.62, 0.34, 0.28), 0.0)
	main.quad(Vector3(-4.3, 0.015, 4.3), Vector3(-0.5, 0.015, 4.3),
		Vector3(-0.5, 0.015, 6.1), Vector3(-4.3, 0.015, 6.1), Color(0.55, 0.22, 0.24))
	main.quad(Vector3(-4.0, 0.02, 4.55), Vector3(-0.8, 0.02, 4.55),
		Vector3(-0.8, 0.02, 5.85), Vector3(-4.0, 0.02, 5.85), Color(0.78, 0.55, 0.32))
	_table(main, Vector3(-2.4, 0, 5.2), Color(0.40, 0.28, 0.18))
	main.box(Vector3(-2.4, 0.55, 6.9), Vector3(2.6, 0.62, 0.5), Color(0.34, 0.24, 0.16))
	main.box(Vector3(-2.4, 1.55, 7.05), Vector3(2.3, 1.3, 0.09), Color(0.07, 0.08, 0.10))
	main.box(Vector3(-2.4, 1.55, 6.99), Vector3(2.12, 1.14, 0.03), Color(0.30, 0.65, 0.90) * 1.45)
	_col(Vector3(-2.4, 0.6, 6.9), Vector3(2.6, 1.2, 0.6))
	_shelf(main, dress, Vector3(-hw + 0.45, 0, 6.6), 3.4, 2.2, -PI * 0.5,
		[Color(0.72, 0.30, 0.26), Color(0.26, 0.44, 0.68), Color(0.85, 0.65, 0.28), Color(0.35, 0.60, 0.38)])
	_plant(main, dress, Vector3(-hw + 0.8, 0, 1.2), 1.15)
	# Kitchen counter (right) + dining set.
	_counter(main, Vector3(hw - 1.7, 0, room_d - 1.5), 3.2, Color(0.88, 0.84, 0.78), Color(0.36, 0.30, 0.26))
	_npc_local = Vector3(hw - 1.7, 0, room_d - 0.65)
	main.box(Vector3(hw - 0.35, 1.05, room_d - 3.4), Vector3(0.75, 2.1, 0.85), Color(0.82, 0.84, 0.86))
	_table(main, Vector3(3.1, 0, 3.6), Color(0.55, 0.40, 0.26))
	for a in [0.0, PI * 0.5, PI, PI * 1.5]:
		_chair(main, Vector3(3.1 + sin(a) * 1.05, 0, 3.6 + cos(a) * 0.85),
			Color(0.48, 0.34, 0.22), a + PI)
	# Bed + wardrobe (back-left).
	main.box(Vector3(-hw + 1.6, 0.42, room_d - 1.15), Vector3(2.9, 0.5, 1.9), Color(0.50, 0.36, 0.24))
	main.box(Vector3(-hw + 1.75, 0.72, room_d - 1.15), Vector3(2.55, 0.22, 1.7), Color(0.88, 0.90, 0.94))
	main.box(Vector3(-hw + 1.95, 0.82, room_d - 1.15), Vector3(1.9, 0.16, 1.65), Color(0.35, 0.55, 0.78))
	main.box(Vector3(-hw + 0.65, 0.85, room_d - 1.15), Vector3(0.6, 0.2, 1.1), Color(0.97, 0.96, 0.94))
	_col(Vector3(-hw + 1.6, 0.5, room_d - 1.15), Vector3(2.9, 1.0, 1.9))
	main.box(Vector3(0.6, 1.15, room_d - 0.4), Vector3(2.2, 2.3, 0.7), Color(0.44, 0.32, 0.22))
	_poster(main, Vector3(2.8, 2.0, 0.10), Vector2(1.6, 1.2), Color(0.90, 0.62, 0.30), PI)
	_secret_local = Vector3(-hw + 3.35, 0.45, room_d - 1.15)

## PHASE3 U06: ready licensed hotel furniture. Sofa 02 by Kirill
## Sannikov, Poly Haven CC0 (CREDITS.md), 1K glTF textures capped
## 512^2; fern/potted plant are the already-credited Phase4 CC0
## models. Code only places them; no in-house sofa/plant blocks.
func _ready_prop(path: String, node_name: String, pos: Vector3,
		yaw: float, scl: float) -> void:
	var ps = load(path)
	if ps == null:
		print("[P3] MISSING ready prop ", path)
		return
	var inst: Node3D = ps.instantiate()
	inst.name = node_name
	inst.position = pos
	inst.rotation.y = yaw
	inst.scale = Vector3.ONE * scl
	_room.add_child(inst)
	for n in inst.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).cast_shadow = \
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _build_ready_hotel_props() -> void:
	var B := "res://Assets/City/Phase4/"
	var hw := room_w * 0.5
	_ready_prop(B + "sofa_02/sofa_02_1k.gltf", "ReadySofaLobby",
		Vector3(-4.4, 0.0, 4.6), PI * 0.5, 1.15)
	_col(Vector3(-4.4, 0.45, 4.6), Vector3(0.95, 0.9, 2.1))
	if not bool(def.get("stairs", false)):
		_ready_prop(B + "sofa_02/sofa_02_1k.gltf", "ReadySofaLobby2",
			Vector3(4.4, 0.0, 4.6), -PI * 0.5, 1.15)
		_col(Vector3(4.4, 0.45, 4.6), Vector3(0.95, 0.9, 2.1))
	_ready_prop(B + "fern_02/fern_02_1k.gltf", "ReadyPlantLobby",
		Vector3(-hw + 0.9, 0.0, room_d - 1.0), 0.4, 2.0)
	_ready_prop(B + "potted_plant_04/potted_plant_04_1k.gltf",
		"ReadyPlantDesk", Vector3(hw - 0.9, 0.0, 1.4), 0.0, 2.6)
	if bool(def.get("stairs", false)):
		_ready_prop(B + "sofa_02/sofa_02_1k.gltf", "ReadySofaMezz1",
			Vector3(-3.6, 2.59, room_d - 0.55), PI, 1.05)
		_ready_prop(B + "sofa_02/sofa_02_1k.gltf", "ReadySofaMezz2",
			Vector3(0.6, 2.59, room_d - 0.55), PI, 1.05)
		_col(Vector3(-3.6, 3.05, room_d - 0.55), Vector3(2.0, 0.9, 0.9))
		_col(Vector3(0.6, 3.05, room_d - 0.55), Vector3(2.0, 0.9, 0.9))
		_ready_prop(B + "fern_02/fern_02_1k.gltf", "ReadyPlantMezz1",
			Vector3(-hw + 0.8, 2.59, room_d - 0.7), 1.1, 1.7)
		_ready_prop(B + "potted_plant_04/potted_plant_04_1k.gltf",
			"ReadyPlantMezz2", Vector3(3.6, 2.59, room_d - 0.7), 0.0, 2.2)
	# PHASE8 ready CC0 lobby/mezzanine furniture (Poly Haven, CREDITS):
	# coffee tables, armchairs, side tables replace block tables.
	var P8 := "res://Assets/City/Phase8/"
	_ready_prop(P8 + "modern_coffee_table_01/modern_coffee_table_01_1k.gltf",
		"ReadyTableLobby", Vector3(-4.4, 0.0, 6.6), 0.0, 1.0)
	_ready_prop(P8 + "modern_arm_chair_01/modern_arm_chair_01_1k.gltf",
		"ReadyChairLobby", Vector3(4.2, 0.0, 3.2), -2.2, 1.0)
	_ready_prop(P8 + "side_table_01/side_table_01_1k.gltf",
		"ReadyTableSide", Vector3(-5.6, 0.0, 3.4), 0.0, 1.2)
	if bool(def.get("stairs", false)):
		_ready_prop(P8 + "modern_coffee_table_01/modern_coffee_table_01_1k.gltf",
			"ReadyTableMezz", Vector3(-1.5, 2.59, room_d - 0.85), 0.0, 0.9)
		_ready_prop(P8 + "modern_arm_chair_01/modern_arm_chair_01_1k.gltf",
			"ReadyChairMezz", Vector3(2.4, 2.59, room_d - 0.8), PI, 0.95)

func _layout_hotel(main: Batch, dress: Batch, glass: Batch) -> void:
	var hw := room_w * 0.5
	_counter(main, Vector3(0, 0, room_d - 2.6), 6.4, Color(0.30, 0.22, 0.16), Color(0.88, 0.80, 0.66))
	_npc_local = Vector3(0, 0, room_d - 1.7)
	# Gold trim + key board + clock behind desk.
	main.box(Vector3(0, 2.55, room_d - 0.12), Vector3(5.6, 1.15, 0.08), Color(0.24, 0.18, 0.14))
	for i in 12:
		dress.box(Vector3(-2.45 + float(i) * 0.45, 2.55, room_d - 0.20),
			Vector3(0.26, 0.7, 0.04), Color(0.85, 0.68, 0.30) * 1.25)
	main.cyl(Vector3(4.6, 2.7, room_d - 0.15), 0.42, 0.08, Color(0.95, 0.94, 0.90), 16)
	# Columns + chandelier. SLICE D: east columns/sofa yield to the
	# staircase run when this room has stairs (Hotel Azure).
	var col_xs := [-4.6] if bool(def.get("stairs", false)) else [-4.6, 4.6]
	for cx in col_xs:
		for cz in [3.2, 6.8]:
			main.cyl(Vector3(cx, room_h * 0.5, cz), 0.34, room_h, Color(0.86, 0.80, 0.70), 12)
			main.cyl(Vector3(cx, 0.18, cz), 0.46, 0.36, Color(0.72, 0.58, 0.34), 12)
			_col(Vector3(cx, room_h * 0.5, cz), Vector3(0.75, room_h, 0.75))
	main.cyl(Vector3(0, room_h - 0.55, 5.0), 0.85, 0.16, Color(0.90, 0.74, 0.38) * 1.6, 14)
	main.cyl(Vector3(0, room_h - 0.85, 5.0), 0.55, 0.14, Color(1.0, 0.88, 0.60) * 1.9, 12)
	main.box(Vector3(0, room_h - 0.25, 5.0), Vector3(0.07, 0.5, 0.07), Color(0.55, 0.45, 0.28))
	# Lounge sofas + rug + luggage cart + elevator doors.
	# PHASE3 U06: lobby sofas are ready CC0 models (_build_ready_hotel_props),
	# not coloured blocks.
	main.quad(Vector3(-2.6, 0.015, 2.2), Vector3(2.6, 0.015, 2.2),
		Vector3(2.6, 0.015, 7.6), Vector3(-2.6, 0.015, 7.6), Color(0.42, 0.20, 0.22)) # PHASE8 muted burgundy
	main.quad(Vector3(-2.25, 0.02, 2.55), Vector3(2.25, 0.02, 2.55),
		Vector3(2.25, 0.02, 7.25), Vector3(-2.25, 0.02, 7.25), Color(0.66, 0.54, 0.38)) # PHASE8 muted gold
	for sx in [-1.0, 1.0]:
		var ex: float = sx * (hw - 1.5)
		main.box(Vector3(ex, 1.35, room_d - 0.10), Vector3(1.7, 2.7, 0.12), Color(0.62, 0.64, 0.68))
		main.box(Vector3(ex, 1.35, room_d - 0.18), Vector3(0.06, 2.7, 0.05), Color(0.30, 0.31, 0.34))
		main.box(Vector3(ex, 2.95, room_d - 0.16), Vector3(0.5, 0.18, 0.05),
			Color(0.95, 0.75, 0.30) * 1.6)
	# Luggage cart + suitcases + plants.
	main.box(Vector3(-hw + 1.2, 0.55, 1.8), Vector3(1.1, 0.12, 0.7), Color(0.72, 0.58, 0.34))
	for px in [-0.5, 0.5]:
		main.box(Vector3(-hw + 1.2 + px, 1.05, 1.8), Vector3(0.07, 1.15, 0.07), Color(0.80, 0.66, 0.38))
	dress.box(Vector3(-hw + 1.2, 0.95, 1.8), Vector3(0.85, 0.62, 0.45), Color(0.55, 0.25, 0.22), 0.15)
	dress.box(Vector3(-hw + 1.25, 1.45, 1.8), Vector3(0.7, 0.4, 0.4), Color(0.25, 0.40, 0.60), -0.1)
	# PHASE3 U06: ready fern/plant models replace block plants here.
	# SLICE D: secret on the mezzanine lounge, not blocking stairs.
	_secret_local = Vector3(-hw + 0.95, 3.15, room_d - 0.7) \
		if bool(def.get("stairs", false)) else Vector3(hw - 1.15, 0.6, 1.4)


## SLICE D complete district: solid staircase + mezzanine lounge
## (Hotel Azure). Seven 0.37 m risers the step assist can climb
## (Slice A hotel-stairs lesson), matching colliders, railing,
## lounge furniture + AZURE LOUNGE sign on the mezzanine. All
## merged into the existing batches: no extra draw calls.
func _build_stairs_mezzanine(main: Batch, dress: Batch) -> void:
	var hw := room_w * 0.5
	var accent: Color = def["accent"]
	var marble := Color(0.92, 0.88, 0.80)
	var tread := Color(0.55, 0.16, 0.20)
	# Stair run along the east wall: x 4.6..6.4, z 2.3 -> 8.6.
	for i in range(7):
		var top_y := float(i + 1) * 0.37
		var cz := 2.75 + float(i) * 0.90
		main.box(Vector3(5.5, top_y * 0.5, cz), Vector3(1.8, top_y, 0.95), marble)
		main.box(Vector3(5.5, top_y + 0.015, cz), Vector3(1.7, 0.03, 0.88), tread)
		main.box(Vector3(5.5, top_y - 0.06, cz - 0.44), Vector3(1.7, 0.05, 0.05),
			Color(0.95, 0.78, 0.35) * 1.35) # lit nosing strip
		_col(Vector3(5.5, top_y * 0.5, cz), Vector3(1.8, top_y, 0.95))
	# Stringer + handrail posts/rail on the open side.
	for i in range(5):
		var pz := 2.6 + float(i) * 1.45
		var py := 0.37 + float(i) * 0.60
		main.box(Vector3(4.62, py + 0.45, pz), Vector3(0.07, 0.95, 0.07),
			Color(0.72, 0.58, 0.34))
	main.box(Vector3(4.62, 2.05, 5.5), Vector3(0.09, 0.09, 6.6),
		Color(0.42, 0.28, 0.16), 0.0)
	# Mezzanine slab across the back (over the desk), y top = 2.59.
	main.box(Vector3(0, 2.44, room_d - 1.0), Vector3(room_w, 0.30, 2.0), marble)
	main.box(Vector3(0, 2.28, room_d - 2.02), Vector3(room_w, 0.34, 0.08), accent)
	_col(Vector3(0, 2.44, room_d - 1.0), Vector3(room_w, 0.30, 2.0))
	# Landing strip joining stair top to the mezzanine.
	main.box(Vector3(5.5, 2.44, 8.55), Vector3(1.8, 0.30, 1.1), marble)
	_col(Vector3(5.5, 2.44, 8.55), Vector3(1.8, 0.30, 1.1))
	# Balustrade along the mezzanine edge (gap at the stair landing).
	for bx in range(-6, 5):
		main.box(Vector3(float(bx) + 0.5, 3.05, room_d - 2.05),
			Vector3(0.06, 0.92, 0.06), Color(0.72, 0.58, 0.34))
	main.box(Vector3(-1.0, 3.52, room_d - 2.05), Vector3(11.0, 0.09, 0.09),
		Color(0.42, 0.28, 0.16))
	_col(Vector3(-1.0, 3.05, room_d - 2.05), Vector3(11.0, 1.0, 0.12))
	# Lounge on the mezzanine: sofas, tables, plants, rug runner.
	main.quad(Vector3(-5.4, 2.605, room_d - 1.80), Vector3(4.2, 2.605, room_d - 1.80),
		Vector3(4.2, 2.605, room_d - 0.15), Vector3(-5.4, 2.605, room_d - 0.15),
		Color(0.42, 0.20, 0.22)) # PHASE8 muted burgundy
	# PHASE3 U06: mezzanine sofas are ready CC0 models (below).
	# PHASE8: block table deleted; ready coffee table at same spot (_build_ready_hotel_props)
	# PHASE3 U06: ready plants on the mezzanine (below).
	# AZURE LOUNGE sign over the mezzanine back wall.
	main.box(Vector3(-1.0, 4.35, room_d - 0.10), Vector3(5.4, 0.72, 0.10), accent) # PHASE2 (U17)
	var lounge_lbl := Label3D.new()
	lounge_lbl.name = "LoungeSign"
	lounge_lbl.text = "AZURE LOUNGE"
	lounge_lbl.font_size = 128
	lounge_lbl.pixel_size = 0.0034 # PHASE2 (U17) fits mezzanine frame
	lounge_lbl.modulate = Color(1.0, 0.94, 0.78)
	lounge_lbl.outline_size = 10
	lounge_lbl.outline_modulate = Color(0, 0, 0, 0.7)
	lounge_lbl.position = Vector3(-1.0, 4.35, room_d - 0.22) # PHASE2 (U17)
	lounge_lbl.rotation.y = PI
	lounge_lbl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# _room exists by the time build_room calls us.
	_room.add_child(lounge_lbl)

## Phase 4 WS-B detail pass: everything merges into the existing
## main/dress/glass batches, so the room draw-call count is unchanged.
## Common: skirting shadow line, wall panel mouldings, ceiling
## coffers + pendant lights, rug, clock, framed prints, counter
## panelling. Per kind: the small props that sell the place.
func _detail_pass(main: Batch, dress: Batch, glass: Batch) -> void:
	var hw := room_w * 0.5
	var accent: Color = def["accent"]
	var kind := str(def["kind"])
	var seed_i := int(abs(hash(str(def.get("id", kind))))) % 997
	# Skirting + picture rail + panel mouldings on back/side walls.
	for sx in [-1.0, 1.0]:
		main.box(Vector3(sx * (hw - 0.03), 0.09, room_d * 0.5),
			Vector3(0.06, 0.18, room_d), accent.darkened(0.45))
		main.box(Vector3(sx * (hw - 0.03), room_h - 0.32, room_d * 0.5),
			Vector3(0.06, 0.09, room_d), accent.darkened(0.25))
		for i in range(3):
			var pz := room_d * (0.22 + 0.28 * float(i))
			main.box(Vector3(sx * (hw - 0.025), 1.95, pz),
				Vector3(0.05, 1.25, 1.7), Color(def["wall"]).darkened(0.07))
			main.box(Vector3(sx * (hw - 0.045), 1.95, pz),
				Vector3(0.03, 1.08, 1.52), Color(def["wall"]).lightened(0.05))
	main.box(Vector3(0, 0.09, room_d - 0.03), Vector3(room_w, 0.18, 0.06),
		accent.darkened(0.45))
	main.box(Vector3(0, room_h - 0.32, room_d - 0.03),
		Vector3(room_w, 0.09, 0.06), accent.darkened(0.25))
	# Ceiling coffers + pendant lights over the room centre line.
	for i in range(3):
		var cz := room_d * (0.25 + 0.25 * float(i))
		main.box(Vector3(0, room_h - 0.03, cz), Vector3(room_w * 0.72, 0.06, 0.14),
			accent.darkened(0.35))
		dress.box(Vector3(0, room_h - 0.42, cz), Vector3(0.05, 0.72, 0.05),
			Color(0.16, 0.15, 0.16))
		dress.cyl(Vector3(0, room_h - 0.82, cz), 0.30, 0.20, Color(0.24, 0.20, 0.18), 12)
		dress.cyl(Vector3(0, room_h - 0.95, cz), 0.20, 0.10,
			Color(1.0, 0.92, 0.72) * 1.9, 10)
	# Rug with border + inner pattern stripes (kind-tinted).
	var rug := accent.darkened(0.42)
	main.quad(Vector3(-2.5, 0.012, 2.0), Vector3(2.5, 0.012, 2.0),
		Vector3(2.5, 0.012, 6.4), Vector3(-2.5, 0.012, 6.4), rug)
	main.quad(Vector3(-2.25, 0.018, 2.25), Vector3(2.25, 0.018, 2.25),
		Vector3(2.25, 0.018, 6.15), Vector3(-2.25, 0.018, 6.15), rug.lightened(0.16))
	for i in range(4):
		var rz := 2.7 + float(i) * 0.95
		main.quad(Vector3(-2.25, 0.022, rz), Vector3(2.25, 0.022, rz),
			Vector3(2.25, 0.022, rz + 0.16), Vector3(-2.25, 0.022, rz + 0.16),
			accent.lightened(0.28))
	# Wall clock + two framed prints (positions vary by place id).
	main.box(Vector3(-hw + 0.06, 2.62, room_d * 0.5), Vector3(0.07, 0.68, 0.68),
		Color(0.94, 0.93, 0.90))
	dress.box(Vector3(-hw + 0.15, 2.62, room_d * 0.5), Vector3(0.03, 0.26, 0.035),
		Color(0.12, 0.12, 0.14))
	dress.box(Vector3(-hw + 0.15, 2.56, room_d * 0.5 + 0.10),
		Vector3(0.03, 0.035, 0.20), Color(0.12, 0.12, 0.14))
	var print_cols := [Color(0.30, 0.52, 0.66), Color(0.78, 0.52, 0.26),
		Color(0.42, 0.60, 0.38), Color(0.66, 0.34, 0.40)]
	for i in range(2):
		_poster(main, Vector3(hw - 0.06, 2.05, room_d * (0.30 + 0.38 * float(i))),
			Vector2(1.05, 1.35), print_cols[(seed_i + i) % 4], -PI * 0.5)
	match kind:
		"gunshop":
			# Ammo crates with stencilled bands, range target, price board.
			for i in range(3):
				var cx := -4.6 + float(i) * 0.95
				main.box(Vector3(cx, 0.26, 2.1), Vector3(0.85, 0.52, 0.62),
					Color(0.36, 0.40, 0.28), float(i) * 0.12)
				dress.box(Vector3(cx, 0.38, 1.78), Vector3(0.6, 0.14, 0.03),
					Color(0.85, 0.80, 0.62))
			main.box(Vector3(hw - 0.06, 2.1, 7.6), Vector3(0.06, 1.04, 1.04), Color(0.94, 0.92, 0.88))
			main.box(Vector3(hw - 0.10, 2.1, 7.6), Vector3(0.05, 0.68, 0.68), Color(0.72, 0.20, 0.16))
			main.box(Vector3(hw - 0.14, 2.1, 7.6), Vector3(0.05, 0.32, 0.32), Color(0.94, 0.92, 0.88))
			main.box(Vector3(0, 2.72, room_d - 0.10), Vector3(3.2, 0.62, 0.07),
				Color(0.14, 0.15, 0.18))
			for i in range(5):
				dress.box(Vector3(-1.25 + float(i) * 0.62, 2.72, room_d - 0.15),
					Vector3(0.42, 0.34, 0.03), Color(0.96, 0.90, 0.70) * 1.25)
			# Rifle detail: scopes + magazines on the back racks.
			for rx in [-3.6, 3.6]:
				for i in range(5):
					var gx: float = rx - 1.3 + float(i) * 0.65
					dress.box(Vector3(gx, 2.02, room_d - 0.36), Vector3(0.07, 0.16, 0.07),
						Color(0.08, 0.08, 0.10))
					dress.box(Vector3(gx, 1.62, room_d - 0.38), Vector3(0.06, 0.30, 0.10),
						Color(0.20, 0.20, 0.24))
		"garage":
			# Pegboard tool wall, engine block, creeper, rim stack.
			main.box(Vector3(-hw + 0.08, 1.95, 7.6), Vector3(0.08, 1.5, 3.4),
				Color(0.55, 0.44, 0.30))
			for r in range(3):
				for i in range(6):
					dress.box(Vector3(-hw + 0.16, 1.45 + float(r) * 0.48,
						6.25 + float(i) * 0.52), Vector3(0.05, 0.34, 0.09),
						[Color(0.75, 0.76, 0.78), Color(0.72, 0.20, 0.16),
						Color(0.20, 0.36, 0.62)][(i + r) % 3])
			main.box(Vector3(-3.4, 0.42, 4.2), Vector3(0.95, 0.62, 0.75),
				Color(0.30, 0.32, 0.36))
			for i in range(4):
				dress.cyl(Vector3(-3.68 + float(i) * 0.19, 0.82, 4.2), 0.055, 0.22,
					Color(0.62, 0.64, 0.68), 8)
			main.box(Vector3(3.6, 0.09, 3.4), Vector3(0.55, 0.10, 1.5),
				Color(0.66, 0.22, 0.18), 0.4)
			for i in range(3):
				main.cyl(Vector3(hw - 0.75, 0.22 + float(i) * 0.30, 2.0), 0.34, 0.24,
					Color(0.72, 0.74, 0.78), 14)
		"police":
			# Evidence board with photos + string, water cooler, flag stand.
			main.box(Vector3(-hw + 0.07, 2.05, 7.8), Vector3(0.07, 1.6, 2.6),
				Color(0.30, 0.26, 0.22))
			for r in range(2):
				for i in range(4):
					dress.box(Vector3(-hw + 0.13, 1.68 + float(r) * 0.72,
						6.85 + float(i) * 0.62), Vector3(0.03, 0.52, 0.44),
						[Color(0.92, 0.90, 0.84), Color(0.62, 0.70, 0.80),
						Color(0.80, 0.66, 0.55)][(i + r * 2) % 3])
			main.cyl(Vector3(3.9, 0.55, 1.5), 0.30, 1.1, Color(0.88, 0.90, 0.92), 12)
			glass.cyl(Vector3(3.9, 1.32, 1.5), 0.24, 0.5, Color(0.55, 0.78, 0.95, 0.55), 12)
			dress.box(Vector3(-5.6, 1.5, room_d - 0.55), Vector3(0.07, 3.0, 0.07),
				Color(0.55, 0.44, 0.28))
			dress.box(Vector3(-5.15, 2.62, room_d - 0.55), Vector3(0.85, 0.62, 0.04),
				Color(0.16, 0.30, 0.66))
		"hospital":
			# Monitor cart with ECG trace, privacy rails, wall cross sign.
			main.box(Vector3(-2.2, 0.55, 6.4), Vector3(0.7, 0.9, 0.55),
				Color(0.86, 0.88, 0.90))
			dress.box(Vector3(-2.2, 1.42, 6.4), Vector3(0.78, 0.55, 0.07),
				Color(0.08, 0.10, 0.12))
			dress.box(Vector3(-2.2, 1.42, 6.35), Vector3(0.68, 0.45, 0.03),
				Color(0.10, 0.35, 0.28) * 1.5)
			for i in range(5):
				dress.box(Vector3(-2.44 + float(i) * 0.12, 1.42 + (0.10 if i % 2 else -0.06),
					6.33), Vector3(0.09, 0.035, 0.02), Color(0.35, 1.0, 0.55) * 1.8)
			for i in range(3):
				var bz := 2.4 + float(i) * 2.9
				main.box(Vector3(-hw + 1.5, 2.62, bz), Vector3(2.7, 0.06, 0.06),
					Color(0.70, 0.73, 0.76))
			_plant(main, dress, Vector3(4.9, 0, 1.4), 1.1)
		"house":
			# Floor lamp, books on coffee table, kitchen jars, cushions.
			dress.box(Vector3(-4.35, 0.85, 2.5), Vector3(0.06, 1.7, 0.06),
				Color(0.30, 0.26, 0.22))
			dress.cyl(Vector3(-4.35, 1.82, 2.5), 0.30, 0.36,
				Color(1.0, 0.90, 0.70) * 1.45, 12)
			for i in range(3):
				dress.box(Vector3(-2.75 + float(i) * 0.30, 0.84, 5.2),
					Vector3(0.24, 0.07, 0.34),
					[Color(0.66, 0.30, 0.26), Color(0.28, 0.44, 0.64),
					Color(0.82, 0.64, 0.30)][i], float(i) * 0.22)
			for i in range(4):
				dress.cyl(Vector3(hw - 2.55 + float(i) * 0.42, 1.30, room_d - 1.5),
					0.11, 0.30, [Color(0.85, 0.70, 0.45), Color(0.62, 0.74, 0.55),
					Color(0.78, 0.52, 0.40), Color(0.90, 0.88, 0.82)][i], 9)
			for sx in [-1.0, 1.0]:
				dress.box(Vector3(-2.4 + sx * 0.52, 0.86, 3.62), Vector3(0.42, 0.42, 0.14),
					accent.lightened(0.22), sx * 0.18)
		"hotel":
			# Rope barrier, desk bell + register, sconces, suitcase stack.
			for px in [-2.6, 0.0, 2.6]:
				main.cyl(Vector3(px, 0.48, 6.6), 0.055, 0.96, Color(0.82, 0.68, 0.34), 10)
				main.cyl(Vector3(px, 0.99, 6.6), 0.10, 0.09, Color(0.90, 0.76, 0.40), 10)
			for px in [-1.3, 1.3]:
				dress.box(Vector3(px, 0.86, 6.6), Vector3(2.55, 0.07, 0.07),
					Color(0.55, 0.14, 0.20))
			dress.cyl(Vector3(1.5, 1.20, room_d - 2.6), 0.11, 0.09,
				Color(0.92, 0.80, 0.42) * 1.3, 12)
			dress.box(Vector3(-1.4, 1.16, room_d - 2.55), Vector3(0.85, 0.07, 0.55),
				Color(0.42, 0.16, 0.18), 0.15)
			for sx in [-1.0, 1.0]:
				for cz in [3.2, 6.8]:
					dress.box(Vector3(sx * (hw - 0.14), 2.45, cz),
						Vector3(0.10, 0.34, 0.20), Color(1.0, 0.88, 0.60) * 1.7)
			dress.box(Vector3(5.6, 0.34, 2.0), Vector3(0.85, 0.66, 0.42),
				Color(0.30, 0.42, 0.58), 0.2)
			dress.box(Vector3(5.65, 0.92, 2.0), Vector3(0.70, 0.48, 0.38),
				Color(0.62, 0.34, 0.24), -0.12)

## ---------------------------------------------------------------- NPC/secret
## Interior staff use the same realistic CHR pedestrian models as the
## street crowd (CHR-M02 / CHR-C04, already resident via the ped pool,
## so no new textures): outfit colours from npc_colors on the model's
## own clothes, skin/hair tints, Idle clip, and a small bone-attached
## cap for uniformed kinds. No procedural box-man, no apron panel.
## This one builder serves both paths: EnterableInterior rooms and
## InteriorManager's legacy cafe/restaurant/grocery/boutique overlays.
const _NPC_MODEL_PATHS := [
	"res://Character_Integration_Test/Models/CHR-M02.glb",
	"res://Character_Integration_Test/Models/CHR-C04.glb",
]
static var _npc_scene_cache: Dictionary = {}
static var _npc_fabric_tex: ImageTexture = null

static func _npc_scene(path: String) -> PackedScene:
	if not _npc_scene_cache.has(path):
		_npc_scene_cache[path] = load(path)
	return _npc_scene_cache[path]

## Near-white weave so the outfit colour reads true (stock clothing
## textures muddy tints — same approach as the pedestrian manager).
static func _npc_fabric() -> ImageTexture:
	if _npc_fabric_tex == null:
		var img := Image.create(128, 128, false, Image.FORMAT_RGB8)
		for y in 128:
			for x in 128:
				var v := 0.94 + 0.06 * float((x + y) % 2)
				img.set_pixel(x, y, Color(v, v, v))
		_npc_fabric_tex = ImageTexture.create_from_image(img)
	return _npc_fabric_tex

func _build_npc() -> void:
	var cols: Array = def.get("npc_colors", [Color(0.3, 0.4, 0.6), Color(0.2, 0.2, 0.25),
		Color(0.85, 0.62, 0.45), Color(0.12, 0.10, 0.09)])
	var shirt: Color = cols[0]
	var pants: Color = cols[1]
	var skin: Color = cols[2]
	var hair: Color = cols[3]
	_npc = Node3D.new()
	_npc.name = "NPC_" + str(def["id"])
	_npc.position = Vector3(_npc_local.x, 0.0, _npc_local.z)
	_npc.rotation.y = PI
	var h := absi(hash(str(def["id"])))
	# Phase 2 WS-C: real female bodies for female staff (Emma/Laura/
	# Mrs. Russo/Madame Claire via def npc_body+gender); male staff
	# keep CHR variety. Body native front +Z, NPC root yaw PI faces
	# door/hero, so no extra model rotation here.
	var body_kind := str(def.get("npc_body", ""))
	# PROF9 WS-D: interior staff are seen closest, so all are
	# Rocketbox MIT realistic people (own idle/talk/phone clips);
	# the police station gets the authored Rocketbox officer /
	# SWAT bodies. The remaining chr_m02 / Emma / Laura staff
	# slots joined the crowd swap (Adult_03/04 cast).
	if str(def["kind"]) == "police":
		body_kind = "rb_police" if h % 2 == 0 else "rb_swat"
	elif body_kind == "":
		# Phase 2: Joe (suit shopkeeper) / Pete / James staff
		# interleaved with the Rocketbox cast, no twin shops.
		body_kind = ["rb_male", "mix_joe", "rb_male3",
			"mix_pete", "rb_male2", "mix_james",
			"rb_male4"][h % 7]
	elif body_kind in ["emma", "laura"]:
		body_kind = ["rb_female", "mix_sophie", "rb_female3",
			"mix_louise", "rb_female2", "rb_female4"][h % 6]
	var built: Dictionary = _Bodies.build(body_kind, _npc, 0.80, 0.0)
	if not built.is_empty():
		var inst: Node3D = built["node"]
		inst.name = "NPCModel"
		inst.scale *= 0.97 + 0.02 * float(h % 4) # height variety
		_npc.add_child(inst)
		_dress_npc_model(inst, shirt, pants, skin, hair)
		var graph = built["graph"]
		graph.set_locomotion(Vector2.ZERO)
		var kind := str(def["kind"])
		if kind in ["police", "garage"]:
			graph.set_action_loop("wsb/Pistol_Idle_Loop", 0.85)
		elif h % 3 == 0:
			# WS-D staff idle variety (fold-arms/phone/rail/lady...).
			graph.set_action_loop(["wsd/Idle_FoldArms_Loop",
					"wsd/Idle_TalkingPhone_Loop", "wsd/Idle_Rail_Loop",
					"wsd/Idle_Lady_Loop", "wsd/Idle_Neutral_Loop"][h % 5], 0.9)
		else:
			graph.set_action_loop(["wsb/Idle_Talking_Loop",
					"wsd/Gesture_Yes"][h % 2], 0.92)
		if kind in ["police", "garage"] \
				and not body_kind.begins_with("rb_") \
				and not body_kind.begins_with("mix_"):
			# Rocketbox officer/SWAT already wear authored
			# cap/helmet; never stack the in-house cap on them.
			_Bodies.add_cap(built["skeleton"],
				Color(def["accent"]).darkened(0.25), "NPCHeadwear")
	var label := Label3D.new()
	label.name = "NPCLabel"
	# PHASE2 (U18): one line, smaller — two lines at 2.22 put the
	# name behind the mezzanine slab edge from the entry camera.
	label.text = Localization.t(str(def.get("npc_name_en", def.get("npc_name", ""))), str(def.get("npc_name", ""))) + " · " + Localization.t(str(def.get("npc_role_en", def.get("npc_role", ""))), str(def.get("npc_role", "")))
	label.font_size = 56
	label.pixel_size = 0.0030
	label.modulate = Color(1.0, 0.96, 0.85)
	label.outline_size = 10
	label.outline_modulate = Color(0, 0, 0, 0.8)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = Vector3(0, 2.02, 0) # PHASE2 (U18): was 2.22, top line clipped by mezzanine slab
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_npc.add_child(label)
	_room.add_child(_npc)
	# NPC anchor metadata for story/living-people workers.
	_npc.set_meta("npc_id", str(def["id"]))
	_npc.set_meta("npc_name_ar", str(def.get("npc_name", "")))
	_npc.set_meta("npc_role_ar", str(def.get("npc_role", "")))
	_npc.set_meta("dialogue_lines", def.get("lines", []))

## Outfit/skin/hair on the model's own materials (material-name keys
## as in the pedestrian manager). Muted slightly so staff read as
## cloth, never candy. No attached panels of any kind.
func _dress_npc_model(inst: Node3D, shirt: Color, pants: Color,
		skin: Color, hair: Color) -> void:
	# PROF7 WS-C: one dresser for every actor. This interior copy
	# had drifted (own fabric, skin multiplier up to 1.15, glossy
	# hair) and kept producing saturated/orange staff while street
	# actors were fixed centrally in CharacterBodies.dress.
	for n in inst.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 60.0
	_Bodies.dress(inst, shirt, pants, skin, hair)

## Small baseball cap on the head bone (CHR bone-space +Y up/+Z front,
## same placement as pedestrian caps) for uniformed staff.
func _add_npc_cap(inst: Node3D, col: Color) -> void:
	var skeleton: Skeleton3D = null
	for n in inst.find_children("*", "Skeleton3D", true, false):
		skeleton = n as Skeleton3D
		break
	if skeleton == null:
		return
	var head_bone := ""
	for i in range(skeleton.get_bone_count()):
		var bn := skeleton.get_bone_name(i)
		var low := bn.to_lower()
		if "head" in low and "top" not in low and "end" not in low:
			head_bone = bn
			break
	if head_bone == "":
		return
	var attach := BoneAttachment3D.new()
	attach.name = "NPCHeadwear"
	attach.bone_name = head_bone
	skeleton.add_child(attach)
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = col.darkened(0.45)
	cloth.roughness = 0.9
	var dome := SphereMesh.new()
	dome.radius = 0.118
	dome.height = 0.236
	dome.radial_segments = 16
	dome.rings = 8
	dome.is_hemisphere = true
	var cap := MeshInstance3D.new()
	cap.name = "NPCCap"
	cap.mesh = dome
	cap.material_override = cloth
	cap.position = Vector3(0, 0.090, -0.008)
	cap.scale = Vector3(0.98, 0.68, 1.04)
	cap.rotation.x = -0.10
	cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	attach.add_child(cap)
	var brim_m := CylinderMesh.new()
	brim_m.top_radius = 0.095
	brim_m.bottom_radius = 0.095
	brim_m.height = 0.012
	brim_m.radial_segments = 16
	var brim := MeshInstance3D.new()
	brim.name = "NPCCapBrim"
	brim.mesh = brim_m
	brim.material_override = cloth
	brim.position = Vector3(0, 0.084, 0.128)
	brim.scale = Vector3(1.0, 1.0, 1.45)
	brim.rotation.x = 0.16
	brim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	attach.add_child(brim)

func _build_secret() -> void:
	var b := Batch.new()
	b.shade_faces = false
	b.box(Vector3.ZERO, Vector3(0.42, 0.42, 0.42), Color(0.98, 0.78, 0.22) * 1.55, 0.6)
	b.box(Vector3(0, 0.02, 0), Vector3(0.46, 0.12, 0.46), Color(0.72, 0.30, 0.85) * 1.4, 0.6)
	_secret = b.build(mat_unshaded(), "Secret")
	_secret.position = _secret_local
	_secret.visible = not bool(def.get("secret_found", false))
	_room.add_child(_secret)

func hide_secret() -> void:
	if _secret:
		_secret.visible = false
