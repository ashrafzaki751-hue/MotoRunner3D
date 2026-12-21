class_name WheelRig
extends RefCounted

## Program 3 / Phase A2 — natural wheel animation for every fleet model.
##
## Why this exists: the old TrafficVehicleV4._spin_wheels only matched
## the legacy Kenney node names ("wheel-front-left" ...). No model in
## the current fleet uses those names (vinish cars use Wheel_FL, the
## economy sedan uses Object_241, the cybertruck defaultMaterial, ...),
## so NO wheel in the game ever rotated, and front wheels never
## steered. Ashraf saw exactly that.
##
## Approach (visual only, zero physics contact):
## 1. Geometric detection in normalized holder space (forward = -Z,
##    ground = y 0, centred XZ — the contract of
##    VehicleFleetRegistry.build_normalized_vehicle): a wheel component
##    is a mesh whose AABB is roughly square in Y/Z, thin in X, with
##    its bottom at the ground and its centre one radius up.
##    Components sharing a centre (tyre + rim + hubcap, dual rear
##    tyres) cluster into one wheel.
## 2. Models whose wheels are merged into ONE named mesh (classic
##    sedan "wheels", Evoque "LP Tyre Rim", taxi "wheels_and_parts",
##    scooter "wheels") get that mesh split by triangle clustering
##    into per-wheel meshes; non-wheel triangles stay as a static
##    leftover mesh, so nothing visible is lost.
## 3. Each wheel gets steer pivot (yaw) -> spin pivot (roll) ->
##    components, reparented with their holder-space transform
##    preserved exactly. Spin rate = ground speed / measured radius
##    (no sliding), sign correct in reverse; front wheels yaw with
##    steering and return smoothly.
## Models with wheels fully merged into body-material meshes (BMW M4,
## street Z1000, touring F650GS, Harley cruiser) have no separable
## wheel geometry at all; attach() reports them and leaves them
## untouched rather than faking an overlay.

var wheels: Array = [] # {steer:Node3D, spin:Node3D, radius:float, front:bool, center:Vector3}
var radius_avg: float = 0.34
var wheelbase: float = 2.7
var spin_angle: float = 0.0 # accumulated roll (rad), for verification
var steer_angle: float = 0.0 # current visual steer (rad)
var model_report: String = "none"

## Split-mesh cache: the merged-wheel split is deterministic per model
## (normalized holder geometry), so build it once per session and share
## the ArrayMeshes. First sedan/taxi/scooter/Evoque build pays ~50-160 ms
## (traffic pool builds behind the loading screen); every later build of
## that model is ~0 ms and adds no VRAM.
# Phase 1 WS-A: FIFO-bounded (split meshes retain source materials/
# textures after the vehicle model is evicted). Live wheels hold
# their meshes; evicted entries re-split on next build.
const MAX_SPLIT_CACHED: int = 8
static var _split_cache: Dictionary = {}
static var _split_cache_order: Array[String] = []

const MAX_STEER_RAD := 0.56 # ~32 deg at parking speed
const STEER_RATE := 9.0 # 1/s approach to target (smooth in + return)

static func attach(holder: Node3D, is_bike: bool) -> RefCounted:
	# load() instead of the class_name: a brand-new script is not in
	# the global class cache until the editor rescans (Ashraf's first
	# open would register it, but headless runs must not depend on it).
	var rig: RefCounted = load("res://Scripts/CityV2/WheelRig.gd").new()
	if holder == null:
		return rig
	var comps := _collect(holder, is_bike)
	var groups := _cluster(comps)
	var want := 2 if is_bike else 4
	if groups.size() < want:
		groups = _split_merged(holder, is_bike, groups)
	if groups.is_empty():
		rig.model_report = "no-separable-wheels"
		return rig
	# Front = most-negative Z axle (forward is -Z). Truck/bus rear
	# axles stay unsteered; only the front axle yaws.
	var front_z := INF
	for g in groups:
		front_z = minf(front_z, (g["center"] as Vector3).z)
	var rear_z := -INF
	for g in groups:
		rear_z = maxf(rear_z, (g["center"] as Vector3).z)
	rig.wheelbase = maxf(rear_z - front_z, 0.8)
	var r_sum := 0.0
	for g in groups:
		var center: Vector3 = g["center"]
		var radius: float = g["radius"]
		# WS-D arch fit: sedan/economy wheels measured r=0.293-0.295
		# (Ø0.59 m) under arches cut for ~Ø0.64 m — the small-wheel /
		# big-gap cartoon read. Scale car wheels in the sedan band up
		# to r=0.32 about their centre and raise the pivot so the
		# contact patch stays on y=0. Larger vehicles (r>0.34) and
		# bikes are untouched; spin rate uses the new radius.
		var wscale := 1.0
		if not is_bike and radius > 0.24 and radius < 0.34:
			wscale = clampf(0.32 / radius, 1.0, 1.12)
		if wscale > 1.001:
			radius *= wscale
			center.y = radius
		var steer := Node3D.new()
		steer.name = "WheelSteer"
		steer.position = center
		holder.add_child(steer)
		var spin := Node3D.new()
		spin.name = "WheelSpin"
		steer.add_child(spin)
		for item in g["items"]:
			var mi: MeshInstance3D = item["mi"]
			var xf: Transform3D = item["xf"]
			if mi.get_parent():
				mi.get_parent().remove_child(mi)
			mi.owner = null
			spin.add_child(mi)
			mi.transform = Transform3D(Basis.from_scale(Vector3.ONE * wscale), Vector3.ZERO) \
				* Transform3D(Basis.IDENTITY, -(g["center"] as Vector3)) * xf
		rig.wheels.append({
			"steer": steer, "spin": spin, "radius": radius,
			"front": center.z <= front_z + 0.35, "center": center})
		# Phase 3 WS-A: brake disc (spins) + caliper (steers) per car
		# wheel; 45 m range, shared meshes. Bikes untouched (WS-B).
		if not is_bike:
			load("res://Scripts/CityV2/CarDetailKit.gd").add_brake_disc(spin, steer, center, radius)
			_add_arch_backing(steer, center, radius)
		r_sum += radius
	rig.radius_avg = r_sum / float(groups.size())
	# Bike fork (vinish sport/police): steers with the front wheel but
	# must not spin. Name-based, only when it sits at the front axle.
	if is_bike:
		_attach_fork(holder, rig, front_z)
	rig.model_report = "%d wheels r=%.3f wb=%.2f" % [groups.size(), rig.radius_avg, rig.wheelbase]
	return rig

# WS-D natural2: dark arch backing disc just inboard of each car
# wheel. Without it the arch gap showed sky/road through the spokes
# and around the tyre — a strong cartoon tell, worst from the chase
# camera. Matte near-black, shared mesh/material, 60 m range, rides
# the steer pivot (does not spin). Radius 0.97R so it never pokes
# past the tyre silhouette.
static var _arch_mesh_cache: Dictionary = {}
static var _arch_mat: StandardMaterial3D = null

static func _add_arch_backing(steer: Node3D, center: Vector3, radius: float) -> void:
	if _arch_mat == null:
		_arch_mat = StandardMaterial3D.new()
		_arch_mat.albedo_color = Color(0.008, 0.008, 0.009)
		_arch_mat.roughness = 0.95
		_arch_mat.metallic = 0.0
		_arch_mat.metallic_specular = 0.15
	var r := radius * 0.97
	var key := "%.2f" % r
	var mesh: CylinderMesh = _arch_mesh_cache.get(key, null)
	if mesh == null:
		mesh = CylinderMesh.new()
		mesh.top_radius = r
		mesh.bottom_radius = r
		mesh.height = 0.02
		mesh.radial_segments = 24
		_arch_mesh_cache[key] = mesh
	var mi := MeshInstance3D.new()
	mi.name = "ArchBacking"
	mi.mesh = mesh
	mi.material_override = _arch_mat
	mi.position = Vector3(-signf(center.x) * 0.075, 0, 0)
	mi.rotation_degrees = Vector3(0, 0, 90)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 60.0
	steer.add_child(mi)

## Advance one physics tick. speed = signed ground speed (m/s,
## forward positive). steer_target = desired front-wheel yaw (rad,
## positive = turning left, matching rotation.y growth on 'A').
func update(delta: float, speed: float, steer_target: float) -> void:
	if wheels.is_empty() or delta <= 0.0:
		return
	steer_angle = lerpf(steer_angle, clampf(steer_target, -MAX_STEER_RAD, MAX_STEER_RAD),
		clampf(STEER_RATE * delta, 0.0, 1.0))
	# Roll: forward (-Z) travel means the top of the tyre moves -Z,
	# i.e. angular velocity about -X. rotation.x -= v/r * dt.
	# Reverse (speed < 0) flips it automatically.
	var dtheta := -(speed / maxf(radius_avg, 0.05)) * delta
	spin_angle += dtheta
	for w in wheels:
		var spin: Node3D = w["spin"]
		if is_instance_valid(spin):
			# Per-wheel radius: front/rear sizes differ on some models.
			spin.rotation.x = fmod(spin.rotation.x - (speed / maxf(float(w["radius"]), 0.05)) * delta, TAU)
		if bool(w["front"]):
			var steer: Node3D = w["steer"]
			if is_instance_valid(steer):
				steer.rotation.y = steer_angle

## Visual steer target from a driver input (-1..1, + = left) with
## speed taper: full lock parking, ~40% at highway speed.
static func steer_from_input(steer_input: float, speed_abs: float, is_bike: bool) -> float:
	var taper := 1.0 - 0.60 * smoothstep(4.0, 26.0, speed_abs)
	if is_bike:
		taper = 1.0 - 0.72 * smoothstep(3.0, 22.0, speed_abs)
	return clampf(steer_input, -1.0, 1.0) * MAX_STEER_RAD * taper

## Visual steer target for AI traffic from yaw rate (Ackermann):
## delta = atan(wheelbase * yaw_rate / speed).
func steer_from_yaw_rate(yaw_rate: float, speed: float) -> float:
	if absf(speed) < 0.6:
		return 0.0
	return clampf(atan(wheelbase * yaw_rate / speed), -MAX_STEER_RAD, MAX_STEER_RAD)

# ------------------------------------------------------------------
static func _holder_xf(holder: Node3D, node: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var chain: Array = []
	var n := node
	while n != null and n != holder:
		chain.append(n)
		n = n.get_parent()
	chain.reverse()
	for c in chain:
		if c is Node3D:
			xf = xf * (c as Node3D).transform
	return xf

static func _collect(holder: Node3D, is_bike: bool) -> Array:
	var out: Array = []
	var stack: Array = [holder]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for ch in n.get_children():
			stack.append(ch)
		if n == holder or not (n is MeshInstance3D):
			continue
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		var lname := mi.name.to_lower()
		if "steering" in lname or "spare" in lname or "fender" in lname:
			continue
		var xf := _holder_xf(holder, mi)
		var b: AABB = xf * mi.mesh.get_aabb()
		var d := b.size.y
		if d < 0.30 or d > 1.20:
			continue
		if b.size.z < d * 0.78 or b.size.z > d * 1.30:
			continue # not round in Y/Z
		if b.size.x > d * 0.88:
			continue # not thin in X (bodywork, merged axles)
		if b.position.y > 0.16 or b.position.y < -0.22:
			continue # bottom must sit at the ground
		var c := b.get_center()
		if absf(c.y - d * 0.5) > 0.16:
			continue # centre must be one radius up
		if is_bike:
			if absf(c.x) > 0.30:
				continue
		else:
			if absf(c.x) < 0.34:
				continue # car wheels live at the corners, not centre
		out.append({"mi": mi, "xf": xf, "center": c, "radius": d * 0.5})
	return out

static func _cluster(comps: Array) -> Array:
	var groups: Array = []
	for comp in comps:
		var c: Vector3 = comp["center"]
		var found: Dictionary = {}
		for g in groups:
			var gc: Vector3 = g["center"]
			if absf(gc.z - c.z) < 0.38 and absf(gc.y - c.y) < 0.30 and absf(gc.x - c.x) < 0.42:
				found = g
				break
		if found.is_empty():
			found = {"center": c, "radius": float(comp["radius"]), "items": []}
			groups.append(found)
		found["items"].append(comp)
		# Group centre/radius from the largest component (the tyre).
		if float(comp["radius"]) >= float(found["radius"]):
			found["radius"] = float(comp["radius"])
			found["center"] = c
	return groups

static func _attach_fork(holder: Node3D, rig: RefCounted, front_z: float) -> void:
	var stack: Array = [holder]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for ch in n.get_children():
			stack.append(ch)
		if n is MeshInstance3D and "fork" in n.name.to_lower():
			var mi := n as MeshInstance3D
			if mi.mesh == null:
				continue
			var xf := _holder_xf(holder, mi)
			var c := (xf * mi.mesh.get_aabb()).get_center()
			if absf(c.z - front_z) > 0.65:
				continue
			for w in rig.wheels:
				if bool(w["front"]):
					var steer: Node3D = w["steer"]
					if mi.get_parent():
						mi.get_parent().remove_child(mi)
					mi.owner = null
					steer.add_child(mi)
					mi.transform = Transform3D(Basis.IDENTITY, -(w["center"] as Vector3)) * xf
					return

# ------------------------------------------------------------------
## Split a merged named wheel mesh into per-wheel meshes.
static func _split_merged(holder: Node3D, is_bike: bool, existing: Array) -> Array:
	var stack: Array = [holder]
	var target: MeshInstance3D = null
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for ch in n.get_children():
			stack.append(ch)
		if n is MeshInstance3D:
			var lname := n.name.to_lower()
			if holder.get_node_or_null("CarDetailKit") != null and holder.get_node("CarDetailKit").is_ancestor_of(n):
				continue
			if ("wheel" in lname or "tyre" in lname or "tire" in lname or "rim" in lname) \
					and not ("steering" in lname or "fender" in lname or "spare" in lname):
				target = n as MeshInstance3D
				break
	if target == null or target.mesh == null:
		return existing
	var cache_key := target.name + "|" + str(target.mesh.get_surface_count()) + "|" + str(is_bike)
	if _split_cache.has(cache_key):
		var cached: Dictionary = _split_cache[cache_key]
		var cgroups: Array = []
		if cached.has("leftover_mesh"):
			var clmi := MeshInstance3D.new()
			clmi.name = target.name + "_static"
			clmi.mesh = cached["leftover_mesh"]
			clmi.visibility_range_end = target.visibility_range_end
			clmi.cast_shadow = target.cast_shadow
			holder.add_child(clmi)
		for k in range((cached["centers"] as Array).size()):
			var cmi := MeshInstance3D.new()
			cmi.name = "WheelSplit_%d" % k
			cmi.mesh = (cached["meshes"] as Array)[k]
			cmi.visibility_range_end = target.visibility_range_end
			cmi.cast_shadow = target.cast_shadow
			holder.add_child(cmi)
			cgroups.append({"center": (cached["centers"] as Array)[k],
				"radius": (cached["radii"] as Array)[k],
				"items": [{"mi": cmi, "xf": Transform3D.IDENTITY}]})
		if target.get_parent():
			target.get_parent().remove_child(target)
		target.queue_free()
		return cgroups
	var xf := _holder_xf(holder, target)
	# Gather holder-space triangles per surface.
	var surfaces: Array = [] # {mat, tris: [[v0,v1,v2,n0..], ...]} flat arrays
	var all_verts: Array[Vector3] = []
	for s in range(target.mesh.get_surface_count()):
		var arr := target.mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR] if arr[Mesh.ARRAY_COLOR] != null else PackedColorArray()
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var order: Array[int] = []
		if idx.size() > 0:
			for i in idx:
				order.append(i)
		else:
			for i in range(verts.size()):
				order.append(i)
		var hv: Array[Vector3] = []
		hv.resize(verts.size())
		var nbasis := xf.basis.orthonormalized()
		for i in range(verts.size()):
			hv[i] = xf * verts[i]
			all_verts.append(hv[i])
		surfaces.append({"mat": target.get_active_material(s), "order": order,
			"verts": hv, "normals": normals, "uvs": uvs, "cols": cols, "nbasis": nbasis})
	# Estimate wheel centres from low, outboard vertices.
	var seeds: Array[Vector3] = []
	if is_bike:
		seeds = [Vector3(0, 0.25, -0.65), Vector3(0, 0.25, 0.65)]
	else:
		seeds = [Vector3(-0.8, 0.35, -1.45), Vector3(0.8, 0.35, -1.45),
			Vector3(-0.8, 0.35, 1.45), Vector3(0.8, 0.35, 1.45)]
	var centers: Array[Vector3] = seeds.duplicate()
	for _iter in range(6):
		var sums: Array[Vector3] = []
		var counts: Array[int] = []
		var maxy: Array[float] = []
		for k in range(centers.size()):
			sums.append(Vector3.ZERO); counts.append(0); maxy.append(0.0)
		var stride := 1 if all_verts.size() < 6000 else 4
		var vi := 0
		while vi < all_verts.size():
			var v := all_verts[vi]
			vi += stride
			if v.y > 0.95:
				continue
			if not is_bike and absf(v.x) < 0.42:
				continue
			var best := -1
			var best_d := INF
			for k in range(centers.size()):
				var d := Vector2(v.x - centers[k].x, v.z - centers[k].z).length_squared()
				if d < best_d:
					best_d = d; best = k
			if best >= 0 and best_d < 1.2:
				sums[best] += v; counts[best] += 1
				maxy[best] = maxf(maxy[best], v.y)
		for k in range(centers.size()):
			if counts[k] > 20:
				var mean := sums[k] / float(counts[k])
				var r := clampf(maxy[k] * 0.5, 0.16, 0.60)
				centers[k] = Vector3(mean.x, r, mean.z)
	# Validate: every centre must have real geometry near the ground.
	var radii: Array[float] = []
	for k in range(centers.size()):
		radii.append(centers[k].y)
	# Bucket triangles: nearest centre if inside its disc, else leftover.
	var buckets: Array = [] # per centre: Array of surface dicts
	for k in range(centers.size()):
		buckets.append([])
	var leftover: Array = []
	for surf in surfaces:
		var per: Array = []
		for k in range(centers.size() + 1):
			per.append({"mat": surf["mat"], "verts": [], "normals": [],
				"uvs": [], "cols": []})
		var order: Array = surf["order"]
		var hv: Array = surf["verts"]
		var normals: PackedVector3Array = surf["normals"]
		var uvs: PackedVector2Array = surf["uvs"]
		var cols: PackedColorArray = surf["cols"]
		var nbasis: Basis = surf["nbasis"]
		var t := 0
		while t + 2 < order.size():
			var i0: int = order[t]; var i1: int = order[t + 1]; var i2: int = order[t + 2]
			var cen: Vector3 = (hv[i0] + hv[i1] + hv[i2]) / 3.0
			var bucket := centers.size() # leftover
			var best_d := INF
			for k in range(centers.size()):
				var c := centers[k]
				var r := radii[k]
				if absf(cen.x - c.x) > 0.34:
					continue
				var dy := cen.y - c.y
				var dz := cen.z - c.z
				var dd := dy * dy + dz * dz
				if dd < (r * 1.10) * (r * 1.10) and dd < best_d:
					best_d = dd; bucket = k
			var dst: Dictionary = per[bucket]
			for ii in [i0, i1, i2]:
				(dst["verts"] as Array).append(hv[ii])
				if normals.size() == hv.size():
					(dst["normals"] as Array).append((nbasis * normals[ii]).normalized())
				if uvs.size() == hv.size():
					(dst["uvs"] as Array).append(uvs[ii])
				if cols.size() == hv.size():
					(dst["cols"] as Array).append(cols[ii])
			t += 3
		for k in range(centers.size()):
			if (per[k]["verts"] as Array).size() > 0:
				(buckets[k] as Array).append(per[k])
		if (per[centers.size()]["verts"] as Array).size() > 0:
			leftover.append(per[centers.size()])
	# Every wheel bucket must be substantial, else bail untouched.
	for k in range(centers.size()):
		var nv := 0
		for surf in buckets[k]:
			nv += (surf["verts"] as Array).size()
		if nv < 60:
			return existing
	# Commit: leftover stays static under holder; wheels become groups.
	var cache_entry := {"centers": centers.duplicate(), "radii": radii.duplicate(), "meshes": []}
	if not leftover.is_empty():
		var lmi := MeshInstance3D.new()
		lmi.name = target.name + "_static"
		lmi.mesh = _build_mesh(leftover)
		cache_entry["leftover_mesh"] = lmi.mesh
		lmi.visibility_range_end = target.visibility_range_end
		lmi.cast_shadow = target.cast_shadow
		holder.add_child(lmi)
	var groups: Array = []
	for k in range(centers.size()):
		var mi := MeshInstance3D.new()
		mi.name = "WheelSplit_%d" % k
		mi.mesh = _build_mesh(buckets[k])
		(cache_entry["meshes"] as Array).append(mi.mesh)
		mi.visibility_range_end = target.visibility_range_end
		mi.cast_shadow = target.cast_shadow
		holder.add_child(mi)
		groups.append({"center": centers[k], "radius": radii[k],
			"items": [{"mi": mi, "xf": Transform3D.IDENTITY}]})
	while _split_cache_order.size() >= MAX_SPLIT_CACHED:
		_split_cache.erase(_split_cache_order.pop_front())
	_split_cache[cache_key] = cache_entry
	_split_cache_order.append(cache_key)
	if target.get_parent():
		target.get_parent().remove_child(target)
	target.queue_free()
	return groups

static func _build_mesh(surfs: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for surf in surfs:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(surf["verts"])
		if (surf["normals"] as Array).size() > 0:
			arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(surf["normals"])
		if (surf["uvs"] as Array).size() > 0:
			arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array(surf["uvs"])
		if (surf["cols"] as Array).size() > 0:
			arrays[Mesh.ARRAY_COLOR] = PackedColorArray(surf["cols"])
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if surf["mat"] != null:
			mesh.surface_set_material(mesh.get_surface_count() - 1, surf["mat"])
	return mesh
