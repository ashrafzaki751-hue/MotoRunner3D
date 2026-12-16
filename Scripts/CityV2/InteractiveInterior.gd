class_name InteractiveInterior
extends Node3D

const InteriorTexGen = preload("res://Scripts/CityV2/InteriorTextureGenerator.gd")
const InteractiveDoorScript = preload("res://Scripts/CityV2/InteractiveDoor.gd")
const InteractiveCounterScript = preload("res://Scripts/CityV2/InteractiveCounter.gd")
const EnterableScript = preload("res://Scripts/CityV2/EnterableInterior.gd") # Phase 4 WS-B batch

## High-fidelity, mobile-optimized procedural interior for Task 16 Interactive Buildings & Interiors.
## Generates floor, walls, ceiling, doors, lighting, furniture, counters, and collision boundaries.

enum InteriorType {
	CAFE,
	RESTAURANT,
	GROCERY,
	BOUTIQUE
}

@export var interior_type: InteriorType = InteriorType.CAFE
@export var interior_name_ar: String = ""
@export var room_width: float = 14.8
@export var room_depth: float = 11.6
@export var room_height: float = 3.6
@export var door_width: float = 2.4
@export var door_height: float = 2.6

var _door: Node3D = null
var _counter: Node3D = null
var _lights: Array[OmniLight3D] = []
var _furniture_root: Node3D = null
var _static_colliders: Node3D = null
var _is_streamed_in: bool = true

func _ready() -> void:
	_build_room_structure()
	_build_commercial_exterior_signage()
	_build_furniture_and_props()
	_build_detail_batch() # Phase 4 WS-B
	_build_collisions()
	_setup_lighting()

## -----------------------------------------------------------------------------
## 1. ROOM STRUCTURE (Floor, Ceiling, Walls, Windows)
## -----------------------------------------------------------------------------
func _build_room_structure() -> void:
	var atlas_mat := InteriorTexGen.get_interior_atlas_material()
	var plaster_mat := InteriorTexGen.get_wall_plaster_material()
	var wood_mat := InteriorTexGen.get_interior_wood_material()
	var glass_mat := InteriorTexGen.get_door_glass_material()

	# 1. Floor
	var floor_mesh := MeshInstance3D.new()
	var floor_box := BoxMesh.new()
	floor_box.size = Vector3(room_width, 0.1, room_depth)
	floor_mesh.mesh = floor_box
	floor_mesh.material_override = atlas_mat
	floor_mesh.position = Vector3(0.0, -0.05, room_depth * 0.5)
	add_child(floor_mesh)

	# 2. Ceiling
	var ceil_mesh := MeshInstance3D.new()
	var ceil_box := BoxMesh.new()
	ceil_box.size = Vector3(room_width, 0.1, room_depth)
	ceil_mesh.mesh = ceil_box
	ceil_mesh.material_override = plaster_mat
	ceil_mesh.position = Vector3(0.0, room_height + 0.05, room_depth * 0.5)
	add_child(ceil_mesh)

	# 3. Back Wall (Z = room_depth)
	var back_wall := MeshInstance3D.new()
	var bw_box := BoxMesh.new()
	bw_box.size = Vector3(room_width, room_height, 0.15)
	back_wall.mesh = bw_box
	back_wall.material_override = plaster_mat
	back_wall.position = Vector3(0.0, room_height * 0.5, room_depth)
	add_child(back_wall)

	# Back wall decorative feature panel (Menu / Bar / Shelves / Logo)
	var feat_mesh := MeshInstance3D.new()
	var feat_box := BoxMesh.new()
	feat_box.size = Vector3(6.5, 2.4, 0.04)
	feat_mesh.mesh = feat_box
	feat_mesh.material_override = atlas_mat
	feat_mesh.position = Vector3(0.0, 2.0, room_depth - 0.08)
	add_child(feat_mesh)

	# 4. Left Wall (X = -room_width * 0.5)
	var left_wall := MeshInstance3D.new()
	var lw_box := BoxMesh.new()
	lw_box.size = Vector3(0.15, room_height, room_depth)
	left_wall.mesh = lw_box
	left_wall.material_override = plaster_mat
	left_wall.position = Vector3(-room_width * 0.5, room_height * 0.5, room_depth * 0.5)
	add_child(left_wall)

	# 5. Right Wall (X = room_width * 0.5)
	var right_wall := MeshInstance3D.new()
	var rw_box := BoxMesh.new()
	rw_box.size = Vector3(0.15, room_height, room_depth)
	right_wall.mesh = rw_box
	right_wall.material_override = plaster_mat
	right_wall.position = Vector3(room_width * 0.5, room_height * 0.5, room_depth * 0.5)
	add_child(right_wall)

	# 6. Front Wall (at Z = 0) with Doorway Opening
	var side_w := (room_width - door_width) * 0.5
	# Front Left Wall
	var fw_left := MeshInstance3D.new()
	var fwl_box := BoxMesh.new()
	fwl_box.size = Vector3(side_w, room_height, 0.15)
	fw_left.mesh = fwl_box
	fw_left.material_override = plaster_mat
	fw_left.position = Vector3(-door_width * 0.5 - side_w * 0.5, room_height * 0.5, 0.0)
	add_child(fw_left)

	# Front Left Window cutout display
	var win_l := MeshInstance3D.new()
	var wl_box := BoxMesh.new()
	wl_box.size = Vector3(side_w * 0.75, 2.2, 0.04)
	win_l.mesh = wl_box
	win_l.material_override = glass_mat
	win_l.position = Vector3(-door_width * 0.5 - side_w * 0.5, 1.45, 0.02)
	add_child(win_l)

	# Front Right Wall
	var fw_right := MeshInstance3D.new()
	var fwr_box := BoxMesh.new()
	fwr_box.size = Vector3(side_w, room_height, 0.15)
	fw_right.mesh = fwr_box
	fw_right.material_override = plaster_mat
	fw_right.position = Vector3(door_width * 0.5 + side_w * 0.5, room_height * 0.5, 0.0)
	add_child(fw_right)

	# Front Right Window cutout display
	var win_r := MeshInstance3D.new()
	var wr_box := BoxMesh.new()
	wr_box.size = Vector3(side_w * 0.75, 2.2, 0.04)
	win_r.mesh = wr_box
	win_r.material_override = glass_mat
	win_r.position = Vector3(door_width * 0.5 + side_w * 0.5, 1.45, 0.02)
	add_child(win_r)

	# Lintel above doorway (Z = 0, from door_height to room_height)
	var lintel_h := room_height - door_height
	var lintel := MeshInstance3D.new()
	var lin_box := BoxMesh.new()
	lin_box.size = Vector3(door_width, lintel_h, 0.15)
	lintel.mesh = lin_box
	lintel.material_override = plaster_mat
	lintel.position = Vector3(0.0, door_height + lintel_h * 0.5, 0.0)
	add_child(lintel)

	# 7. Entrance Interactive Door
	_door = InteractiveDoorScript.new()
	_door.name = "EntranceDoor"
	_door.position = Vector3(0.0, 0.0, 0.0)
	_door.door_width = door_width * 0.5
	_door.door_height = door_height
	_door.prompt_text_open = "Open door"
	_door.prompt_text_close = "Close door"
	add_child(_door)

## -----------------------------------------------------------------------------
## 1b. COMMERCIAL EXTERIOR SIGNAGE & ENTRANCE POLISH (Task 16.1 Phase 2 & 3)
## -----------------------------------------------------------------------------
func _build_commercial_exterior_signage() -> void:
	var type_int := int(interior_type)
	var sign_mat := InteriorTexGen.get_commercial_sign_material(type_int)
	var blade_mat := InteriorTexGen.get_blade_sign_material(type_int)
	var metal_mat := InteriorTexGen.get_interior_metal_material()

	# 1. Main Marquee Header Sign above doorway (width 3.8m, height 0.82m)
	var header_sign := MeshInstance3D.new()
	var hs_box := BoxMesh.new()
	hs_box.size = Vector3(3.8, 0.82, 0.14)
	header_sign.mesh = hs_box
	header_sign.material_override = sign_mat
	header_sign.position = Vector3(0.0, door_height + 0.52, -0.12)
	add_child(header_sign)

	# Metallic outer trim frame
	var frame := MeshInstance3D.new()
	var f_box := BoxMesh.new()
	f_box.size = Vector3(3.92, 0.94, 0.10)
	frame.mesh = f_box
	frame.material_override = metal_mat
	frame.position = Vector3(0.0, door_height + 0.52, -0.16)
	add_child(frame)

	# 2. Projecting Double-Sided 3D Blade Sign (Cantilevered over sidewalk)
	var blade_x := -door_width * 0.5 - 0.95
	var blade_bracket := MeshInstance3D.new()
	var b_box := BoxMesh.new()
	b_box.size = Vector3(0.06, 0.06, 1.25)
	blade_bracket.mesh = b_box
	blade_bracket.material_override = metal_mat
	blade_bracket.position = Vector3(blade_x, 3.1, -0.65)
	add_child(blade_bracket)

	var blade_sign := MeshInstance3D.new()
	var bs_box := BoxMesh.new()
	bs_box.size = Vector3(0.05, 0.85, 0.85)
	blade_sign.mesh = bs_box
	blade_sign.material_override = blade_mat
	blade_sign.position = Vector3(blade_x, 2.75, -0.85)
	add_child(blade_sign)

	# 3. Sidewalk Entrance Welcome Threshold / Guide Mat
	var threshold := MeshInstance3D.new()
	var th_box := BoxMesh.new()
	th_box.size = Vector3(door_width * 1.15, 0.02, 1.35)
	threshold.mesh = th_box
	threshold.material_override = metal_mat
	threshold.position = Vector3(0.0, 0.01, -0.85)
	add_child(threshold)

	# 4. Warm Entrance Marquee Downlight (Soft illumination on entrance)
	var entry_light := OmniLight3D.new()
	entry_light.name = "EntranceMarqueeLight"
	entry_light.light_color = Color(1.0, 0.88, 0.65, 1.0)
	entry_light.light_energy = 1.25
	entry_light.omni_range = 6.5
	entry_light.omni_attenuation = 1.0
	entry_light.shadow_enabled = false
	entry_light.position = Vector3(0.0, door_height + 0.20, -0.65)
	add_child(entry_light)
	_lights.append(entry_light)

## -----------------------------------------------------------------------------
## 2. THEMED FURNITURE & SERVICE COUNTER
## -----------------------------------------------------------------------------
func _build_furniture_and_props() -> void:
	_furniture_root = Node3D.new()
	_furniture_root.name = "Furniture"
	add_child(_furniture_root)

	var wood_mat := InteriorTexGen.get_interior_wood_material()
	var metal_mat := InteriorTexGen.get_interior_metal_material()
	var atlas_mat := InteriorTexGen.get_interior_atlas_material()

	match interior_type:
		InteriorType.CAFE:
			_build_cafe_interior(wood_mat, metal_mat, atlas_mat)
		InteriorType.RESTAURANT:
			_build_restaurant_interior(wood_mat, metal_mat, atlas_mat)
		InteriorType.GROCERY:
			_build_grocery_interior(wood_mat, metal_mat, atlas_mat)
		InteriorType.BOUTIQUE:
			_build_boutique_interior(wood_mat, metal_mat, atlas_mat)

func _build_cafe_interior(wood_mat: Material, metal_mat: Material, atlas_mat: Material) -> void:
	# 1. Cafe Service Counter
	var c_base := MeshInstance3D.new()
	var cb_box := BoxMesh.new()
	cb_box.size = Vector3(4.8, 1.1, 1.0)
	c_base.mesh = cb_box
	c_base.material_override = wood_mat
	c_base.position = Vector3(0.0, 0.55, 8.5)
	_furniture_root.add_child(c_base)

	# Espresso machine on counter
	var esp := MeshInstance3D.new()
	var esp_box := BoxMesh.new()
	esp_box.size = Vector3(1.1, 0.55, 0.6)
	esp.mesh = esp_box
	esp.material_override = metal_mat
	esp.position = Vector3(-1.2, 1.38, 8.5)
	_furniture_root.add_child(esp)

	# Pastry glass display
	var pastry := MeshInstance3D.new()
	var p_box := BoxMesh.new()
	p_box.size = Vector3(1.6, 0.45, 0.7)
	pastry.mesh = p_box
	pastry.material_override = InteriorTexGen.get_door_glass_material()
	pastry.position = Vector3(1.1, 1.33, 8.5)
	_furniture_root.add_child(pastry)

	# Interactive Counter Zone
	_counter = InteractiveCounterScript.new()
	_counter.name = "CafeCounter"
	_counter.counter_name = ""
	_counter.prompt_text = "Interact"
	_counter.feedback_message = ""
	_counter.position = Vector3(0.0, 0.0, 7.5)
	_furniture_root.add_child(_counter)

	# 2. Cafe Tables & Chairs
	var table_coords := [
		Vector3(-4.5, 0.0, 3.5),
		Vector3(-4.5, 0.0, 7.5),
		Vector3( 4.5, 0.0, 3.5),
		Vector3( 4.5, 0.0, 7.5)
	]
	for tpos in table_coords:
		_add_cafe_table(tpos, wood_mat, metal_mat)

func _build_restaurant_interior(wood_mat: Material, metal_mat: Material, atlas_mat: Material) -> void:
	# 1. Restaurant Bar Counter
	var bar := MeshInstance3D.new()
	var b_box := BoxMesh.new()
	b_box.size = Vector3(5.4, 1.15, 1.1)
	bar.mesh = b_box
	bar.material_override = wood_mat
	bar.position = Vector3(0.0, 0.58, 8.5)
	_furniture_root.add_child(bar)

	# Counter beer/drink taps
	var taps := MeshInstance3D.new()
	var t_box := BoxMesh.new()
	t_box.size = Vector3(0.7, 0.45, 0.25)
	taps.mesh = t_box
	taps.material_override = metal_mat
	taps.position = Vector3(-1.0, 1.38, 8.5)
	_furniture_root.add_child(taps)

	# Interactive Counter Zone
	_counter = InteractiveCounterScript.new()
	_counter.name = "RestaurantCounter"
	_counter.counter_name = ""
	_counter.prompt_text = "Interact"
	_counter.feedback_message = ""
	_counter.position = Vector3(0.0, 0.0, 7.5)
	_furniture_root.add_child(_counter)

	# 2. Dining Tables with table cloths
	var rest_tables := [
		Vector3(-4.2, 0.0, 3.2),
		Vector3(-4.2, 0.0, 6.8),
		Vector3( 4.2, 0.0, 3.2),
		Vector3( 4.2, 0.0, 6.8)
	]
	for tpos in rest_tables:
		_add_restaurant_table(tpos, wood_mat, metal_mat)

func _build_grocery_interior(wood_mat: Material, metal_mat: Material, atlas_mat: Material) -> void:
	# 1. POS Checkout Counter with Conveyor Belt
	var pos := MeshInstance3D.new()
	var p_box := BoxMesh.new()
	p_box.size = Vector3(3.4, 1.05, 1.2)
	pos.mesh = p_box
	pos.material_override = metal_mat
	pos.position = Vector3(3.8, 0.52, 2.5)
	_furniture_root.add_child(pos)

	# Cash register
	var reg := MeshInstance3D.new()
	var r_box := BoxMesh.new()
	r_box.size = Vector3(0.5, 0.35, 0.4)
	reg.mesh = r_box
	reg.material_override = metal_mat
	reg.position = Vector3(3.8, 1.22, 2.5)
	_furniture_root.add_child(reg)

	# Interactive Checkout Zone
	_counter = InteractiveCounterScript.new()
	_counter.name = "GroceryCounter"
	_counter.counter_name = ""
	_counter.prompt_text = "Interact"
	_counter.feedback_message = ""
	_counter.position = Vector3(2.5, 0.0, 2.5)
	_furniture_root.add_child(_counter)

	# 2. Grocery Gondola Aisles (2 Center Aisles)
	var aisle1 := MeshInstance3D.new()
	var a1_box := BoxMesh.new()
	a1_box.size = Vector3(1.2, 2.1, 6.5)
	aisle1.mesh = a1_box
	aisle1.material_override = atlas_mat
	aisle1.position = Vector3(-3.2, 1.05, 6.5)
	_furniture_root.add_child(aisle1)

	var aisle2 := MeshInstance3D.new()
	var a2_box := BoxMesh.new()
	a2_box.size = Vector3(1.2, 2.1, 6.5)
	aisle2.mesh = a2_box
	aisle2.material_override = atlas_mat
	aisle2.position = Vector3( 0.4, 1.05, 6.5)
	_furniture_root.add_child(aisle2)

	# 3. Refrigerated Drink Display Cooler on Back Wall
	var cooler := MeshInstance3D.new()
	var c_box := BoxMesh.new()
	c_box.size = Vector3(4.2, 2.5, 0.9)
	cooler.mesh = c_box
	cooler.material_override = atlas_mat
	cooler.position = Vector3(-1.4, 1.25, 10.8)
	_furniture_root.add_child(cooler)

func _build_boutique_interior(wood_mat: Material, metal_mat: Material, atlas_mat: Material) -> void:
	# 1. Luxury Marble Cashier Counter
	var cash := MeshInstance3D.new()
	var c_box := BoxMesh.new()
	c_box.size = Vector3(3.2, 1.08, 1.1)
	cash.mesh = c_box
	cash.material_override = atlas_mat
	cash.position = Vector3(3.8, 0.54, 8.5)
	_furniture_root.add_child(cash)

	# Interactive Counter Zone
	_counter = InteractiveCounterScript.new()
	_counter.name = "BoutiqueCounter"
	_counter.counter_name = ""
	_counter.prompt_text = "Interact"
	_counter.feedback_message = ""
	_counter.position = Vector3(3.8, 0.0, 7.2)
	_furniture_root.add_child(_counter)

	# 2. Chrome Clothing Racks with Garments
	var rack1 := MeshInstance3D.new()
	var r1_box := BoxMesh.new()
	r1_box.size = Vector3(0.5, 1.85, 4.8)
	rack1.mesh = r1_box
	rack1.material_override = atlas_mat
	rack1.position = Vector3(-4.2, 0.92, 5.5)
	_furniture_root.add_child(rack1)

	var rack2 := MeshInstance3D.new()
	var r2_box := BoxMesh.new()
	r2_box.size = Vector3(0.5, 1.85, 4.8)
	rack2.mesh = r2_box
	rack2.material_override = atlas_mat
	rack2.position = Vector3(-1.2, 0.92, 5.5)
	_furniture_root.add_child(rack2)

	# 3. Center Folded Shirts Table
	var tbl := MeshInstance3D.new()
	var t_box := BoxMesh.new()
	t_box.size = Vector3(2.2, 0.88, 1.4)
	tbl.mesh = t_box
	tbl.material_override = wood_mat
	tbl.position = Vector3(1.8, 0.44, 4.5)
	_furniture_root.add_child(tbl)

	# 4. Mannequin Pedestal
	var man := MeshInstance3D.new()
	var m_box := BoxMesh.new()
	m_box.size = Vector3(0.7, 1.75, 0.7)
	man.mesh = m_box
	man.material_override = metal_mat
	man.position = Vector3(-4.2, 0.88, 1.8)
	_furniture_root.add_child(man)


## Phase 4 WS-B: one batched vertex-colour detail mesh (1 draw call):
## skirting/wainscot, pendant lights, plants, and per-type props —
## cafe chairs + cups + menu stand, restaurant chairs/plates/glasses,
## grocery goods rows + hanging aisle signs, boutique garments/mirror.
func _build_detail_batch() -> void:
	var b = EnterableScript.Batch.new()
	var hw := room_width * 0.5
	var accent: Color = [Color(0.72, 0.45, 0.20), Color(0.16, 0.42, 0.62),
		Color(0.20, 0.62, 0.30), Color(0.72, 0.30, 0.55)][int(interior_type)]
	for sx in [-1.0, 1.0]:
		b.box(Vector3(sx * (hw - 0.05), 0.10, room_depth * 0.5),
			Vector3(0.08, 0.20, room_depth), accent.darkened(0.4))
		b.box(Vector3(sx * (hw - 0.05), 1.08, room_depth * 0.5),
			Vector3(0.07, 0.09, room_depth), accent)
		b.box(Vector3(sx * (hw - 0.04), 0.55, room_depth * 0.5),
			Vector3(0.05, 1.0, room_depth), accent.darkened(0.55).lerp(Color(0.9, 0.88, 0.84), 0.45))
	b.box(Vector3(0, 0.10, room_depth - 0.10), Vector3(room_width, 0.20, 0.08),
		accent.darkened(0.4))
	# Pendant lights (emissive shades merged in).
	for pz in [3.2, 6.2, 9.2]:
		for px in [-3.4, 3.4]:
			b.box(Vector3(px, room_height - 0.35, pz), Vector3(0.045, 0.7, 0.045),
				Color(0.16, 0.15, 0.16))
			b.cyl(Vector3(px, room_height - 0.78, pz), 0.30, 0.20, accent.darkened(0.12), 12)
			b.cyl(Vector3(px, room_height - 0.90, pz), 0.17, 0.09,
				Color(1.0, 0.92, 0.72) * 1.9, 10)
	# Corner plants with layered foliage.
	for pp in [Vector3(-hw + 0.85, 0, 1.1), Vector3(hw - 0.85, 0, room_depth - 1.0)]:
		b.cyl(pp + Vector3(0, 0.28, 0), 0.34, 0.56, Color(0.55, 0.34, 0.22), 10)
		b.cyl(pp + Vector3(0, 1.0, 0), 0.48, 0.85, Color(0.16, 0.42, 0.20), 9)
		b.cyl(pp + Vector3(0.14, 1.45, 0.10), 0.33, 0.62, Color(0.22, 0.54, 0.25), 9)
		b.cyl(pp + Vector3(-0.16, 1.30, -0.08), 0.28, 0.55, Color(0.19, 0.48, 0.22), 9)
	match interior_type:
		InteriorType.CAFE:
			for tpos in [Vector3(-4.5, 0, 3.5), Vector3(-4.5, 0, 7.5),
					Vector3(4.5, 0, 3.5), Vector3(4.5, 0, 7.5)]:
				for a in [0.4, 2.5, 4.4]:
					_chair(b, tpos + Vector3(sin(a) * 1.05, 0, cos(a) * 1.05),
						Color(0.42, 0.30, 0.20), a + PI)
				b.cyl(tpos + Vector3(0.22, 0.83, 0.12), 0.055, 0.09,
					Color(0.96, 0.95, 0.93), 9)
				b.cyl(tpos + Vector3(-0.25, 0.83, -0.15), 0.055, 0.09,
					Color(0.72, 0.30, 0.24), 9)
				b.cyl(tpos + Vector3(0, 0.79, 0), 0.16, 0.03,
					Color(0.94, 0.92, 0.88), 12)
			# Menu stand + cake dome contents + counter cups row.
			b.box(Vector3(2.1, 0.75, 1.6), Vector3(0.75, 1.5, 0.07),
				Color(0.18, 0.16, 0.15), -0.3)
			b.box(Vector3(2.1, 0.82, 1.55), Vector3(0.62, 1.28, 0.03),
				Color(0.94, 0.90, 0.80), -0.3)
			for i in range(4):
				b.cyl(Vector3(0.65 + float(i) * 0.32, 1.22, 8.5), 0.11, 0.16,
					[Color(0.85, 0.55, 0.35), Color(0.95, 0.85, 0.60),
					Color(0.62, 0.36, 0.22), Color(0.90, 0.62, 0.55)][i], 10)
			for i in range(5):
				b.cyl(Vector3(-2.0 + float(i) * 0.24, 1.16, 8.15), 0.045, 0.08,
					Color(0.96, 0.95, 0.93), 8)
		InteriorType.RESTAURANT:
			for tpos in [Vector3(-4.2, 0, 3.2), Vector3(-4.2, 0, 6.8),
					Vector3(4.2, 0, 3.2), Vector3(4.2, 0, 6.8)]:
				# Tablecloth top + chairs + place settings.
				b.box(tpos + Vector3(0, 0.78, 0), Vector3(1.42, 0.06, 1.22),
					Color(0.95, 0.94, 0.92))
				for a in [0.0, PI * 0.5, PI, PI * 1.5]:
					_chair(b, tpos + Vector3(sin(a) * 1.1, 0, cos(a) * 0.95),
						Color(0.30, 0.22, 0.18), a + PI)
				for sx in [-0.34, 0.34]:
					b.cyl(tpos + Vector3(sx, 0.83, 0), 0.15, 0.025,
						Color(0.97, 0.97, 0.96), 12)
					b.cyl(tpos + Vector3(sx + 0.20, 0.90, 0.18), 0.04, 0.13,
						Color(0.75, 0.88, 0.95), 8)
				b.cyl(tpos + Vector3(0, 0.92, 0), 0.05, 0.20,
					Color(0.72, 0.20, 0.24) * 1.25, 8)
			# Bottle shelf behind bar.
			for i in range(9):
				b.cyl(Vector3(-2.2 + float(i) * 0.55, 2.05, room_depth - 0.42),
					0.09, 0.52, [Color(0.22, 0.42, 0.26), Color(0.55, 0.30, 0.16),
					Color(0.30, 0.38, 0.55)][i % 3], 9)
			b.box(Vector3(0, 1.76, room_depth - 0.42), Vector3(5.2, 0.07, 0.34),
				Color(0.36, 0.26, 0.18))
		InteriorType.GROCERY:
			# Goods rows on both gondolas + hanging aisle signs + crates.
			var goods := [Color(0.80, 0.42, 0.24), Color(0.36, 0.58, 0.34),
				Color(0.85, 0.70, 0.30), Color(0.40, 0.55, 0.78),
				Color(0.78, 0.36, 0.42), Color(0.92, 0.88, 0.80)]
			for ax in [-3.2, 0.4]:
				for side in [-1.0, 1.0]:
					for r in range(3):
						for i in range(9):
							b.box(Vector3(ax + side * 0.66, 0.55 + float(r) * 0.62,
								3.9 + float(i) * 0.66), Vector3(0.10, 0.42, 0.48),
								goods[(i + r * 2 + (1 if side > 0.0 else 0)) % 6])
				b.box(Vector3(ax, 2.62, 6.5), Vector3(0.08, 0.55, 2.6),
					Color(0.16, 0.48, 0.26) * 1.2)
				b.box(Vector3(ax, 3.05, 6.5), Vector3(0.04, 0.32, 0.04),
					Color(0.30, 0.30, 0.32))
			for i in range(3):
				b.box(Vector3(5.6, 0.30 + float(i) * 0.55, 5.6 - float(i) * 0.1),
					Vector3(1.05, 0.52, 0.85),
					[Color(0.72, 0.52, 0.30), Color(0.55, 0.62, 0.38),
					Color(0.78, 0.44, 0.28)][i], float(i) * 0.14)
				for k in range(4):
					b.cyl(Vector3(5.35 + float(k % 2) * 0.45, 0.62 + float(i) * 0.55,
						5.42 + float(k / 2) * 0.36 - float(i) * 0.1), 0.13, 0.16,
						[Color(0.85, 0.42, 0.20), Color(0.92, 0.68, 0.24),
						Color(0.55, 0.72, 0.30)][i], 9)
		InteriorType.BOUTIQUE:
			# Garments on both racks, mirror, folded stacks, spot plinth.
			var cloth := [Color(0.72, 0.30, 0.36), Color(0.28, 0.42, 0.66),
				Color(0.92, 0.88, 0.82), Color(0.34, 0.58, 0.44),
				Color(0.85, 0.64, 0.30), Color(0.52, 0.36, 0.62)]
			for ax in [-4.2, -1.2]:
				for i in range(8):
					b.box(Vector3(ax + 0.30, 1.18, 3.45 + float(i) * 0.58),
						Vector3(0.09, 1.15, 0.44), cloth[(i + (2 if ax > -2.0 else 0)) % 6])
					b.box(Vector3(ax - 0.30, 1.18, 3.45 + float(i) * 0.58),
						Vector3(0.09, 1.15, 0.44), cloth[(i + 3) % 6])
			b.box(Vector3(hw - 0.10, 1.45, 5.5), Vector3(0.08, 2.3, 1.25),
				Color(0.82, 0.68, 0.38))
			b.box(Vector3(hw - 0.16, 1.45, 5.5), Vector3(0.04, 2.12, 1.08),
				Color(0.72, 0.84, 0.92) * 1.35)
			for i in range(4):
				b.box(Vector3(1.35 + float(i % 2) * 0.85, 0.98 + float(i / 2) * 0.20, 4.5),
					Vector3(0.68, 0.17, 0.85), cloth[i])
			b.cyl(Vector3(4.6, 0.30, 3.2), 0.55, 0.60, Color(0.90, 0.88, 0.86), 14)
			b.box(Vector3(4.6, 1.25, 3.2), Vector3(0.52, 1.30, 0.34),
				Color(0.66, 0.24, 0.34))
			b.cyl(Vector3(4.6, 2.02, 3.2), 0.16, 0.26, Color(0.88, 0.68, 0.54), 10)
	var mi: MeshInstance3D = b.build(EnterableScript.mat_lit(), "DetailBatch")
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

func _chair(b, centre: Vector3, col: Color, yaw: float) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var at := func(local: Vector3) -> Vector3: return centre + basis * local
	b.box(at.call(Vector3(0, 0.46, 0)), Vector3(0.46, 0.07, 0.44), col, yaw)
	b.box(at.call(Vector3(0, 0.80, 0.22)), Vector3(0.46, 0.64, 0.07),
		col.darkened(0.12), yaw)
	for sx in [-0.18, 0.18]:
		for sz in [-0.17, 0.17]:
			b.box(at.call(Vector3(sx, 0.22, sz)), Vector3(0.06, 0.44, 0.06),
				Color(0.24, 0.21, 0.19), yaw)

## -----------------------------------------------------------------------------
## 3. COLLISION BOUNDARIES (Prevents player and bike clipping)
## -----------------------------------------------------------------------------
func _build_collisions() -> void:
	_static_colliders = Node3D.new()
	_static_colliders.name = "InteriorColliders"
	add_child(_static_colliders)

	var body := StaticBody3D.new()
	body.name = "RoomWallsBody"
	_static_colliders.add_child(body)

	# Floor collider
	_add_box_col(body, Vector3(0.0, -0.05, room_depth * 0.5), Vector3(room_width, 0.1, room_depth))
	# Ceiling collider
	_add_box_col(body, Vector3(0.0, room_height + 0.05, room_depth * 0.5), Vector3(room_width, 0.1, room_depth))
	# Back wall collider
	_add_box_col(body, Vector3(0.0, room_height * 0.5, room_depth + 0.07), Vector3(room_width, room_height, 0.15))
	# Left wall collider
	_add_box_col(body, Vector3(-room_width * 0.5 - 0.07, room_height * 0.5, room_depth * 0.5), Vector3(0.15, room_height, room_depth))
	# Right wall collider
	_add_box_col(body, Vector3(room_width * 0.5 + 0.07, room_height * 0.5, room_depth * 0.5), Vector3(0.15, room_height, room_depth))

	# Front Left Wall (Z = 0)
	var side_w := (room_width - door_width) * 0.5
	_add_box_col(body, Vector3(-door_width * 0.5 - side_w * 0.5, room_height * 0.5, -0.07), Vector3(side_w, room_height, 0.15))
	# Front Right Wall (Z = 0)
	_add_box_col(body, Vector3(door_width * 0.5 + side_w * 0.5, room_height * 0.5, -0.07), Vector3(side_w, room_height, 0.15))
	# Lintel above door (from Y=door_height to Y=room_height)
	var lin_h := room_height - door_height
	_add_box_col(body, Vector3(0.0, door_height + lin_h * 0.5, -0.07), Vector3(door_width, lin_h, 0.15))

	# Furniture solid colliders
	match interior_type:
		InteriorType.CAFE:
			_add_box_col(body, Vector3(0.0, 0.55, 8.5), Vector3(4.8, 1.1, 1.0)) # Service counter
		InteriorType.RESTAURANT:
			_add_box_col(body, Vector3(0.0, 0.58, 8.5), Vector3(5.4, 1.15, 1.1)) # Bar
		InteriorType.GROCERY:
			_add_box_col(body, Vector3(3.8, 0.52, 2.5), Vector3(3.4, 1.05, 1.2)) # Checkout
			_add_box_col(body, Vector3(-3.2, 1.05, 6.5), Vector3(1.2, 2.1, 6.5)) # Aisle 1
			_add_box_col(body, Vector3( 0.4, 1.05, 6.5), Vector3(1.2, 2.1, 6.5)) # Aisle 2
		InteriorType.BOUTIQUE:
			_add_box_col(body, Vector3(3.8, 0.54, 8.5), Vector3(3.2, 1.08, 1.1)) # Cashier
			_add_box_col(body, Vector3(1.8, 0.44, 4.5), Vector3(2.2, 0.88, 1.4)) # Table

func _add_box_col(parent_body: StaticBody3D, pos: Vector3, size: Vector3) -> void:
	var c := CollisionShape3D.new()
	var shp := BoxShape3D.new()
	shp.size = size
	c.shape = shp
	c.position = pos
	parent_body.add_child(c)

## -----------------------------------------------------------------------------
## 4. LIGHTING (Mobile-Optimized OmniLights)
## -----------------------------------------------------------------------------
func _setup_lighting() -> void:
	var l_col := Color(1.0, 0.94, 0.84, 1.0)
	var l_energy := 1.1
	if interior_type == InteriorType.GROCERY:
		l_col = Color(0.92, 0.96, 1.0, 1.0) # Bright commercial daylight
		l_energy = 1.3

	# Light 1: Front entrance area
	var light1 := OmniLight3D.new()
	light1.name = "InteriorLight_Front"
	light1.light_color = l_col
	light1.light_energy = l_energy
	light1.omni_range = 9.5
	light1.omni_attenuation = 1.0
	light1.shadow_enabled = false # Disabled for Mobile Renderer FPS
	light1.position = Vector3(0.0, room_height - 0.35, 3.8)
	add_child(light1)
	_lights.append(light1)

	# Light 2: Rear service counter area
	var light2 := OmniLight3D.new()
	light2.name = "InteriorLight_Rear"
	light2.light_color = l_col
	light2.light_energy = l_energy
	light2.omni_range = 9.5
	light2.omni_attenuation = 1.0
	light2.shadow_enabled = false
	light2.position = Vector3(0.0, room_height - 0.35, 8.5)
	add_child(light2)
	_lights.append(light2)

## -----------------------------------------------------------------------------
## 5. STREAMING / LOD CONTROL
## -----------------------------------------------------------------------------
func set_streamed_state(active: bool) -> void:
	if _is_streamed_in == active:
		return
	_is_streamed_in = active
	visible = active
	for lt in _lights:
		lt.visible = active
	if _furniture_root:
		_furniture_root.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED

## -----------------------------------------------------------------------------
## HELPERS: Tables & Chairs
## -----------------------------------------------------------------------------
func _add_cafe_table(pos: Vector3, wood: Material, metal: Material) -> void:
	var t := MeshInstance3D.new()
	var t_cyl := CylinderMesh.new()
	t_cyl.top_radius = 0.65
	t_cyl.bottom_radius = 0.65
	t_cyl.height = 0.05
	t.mesh = t_cyl
	t.material_override = wood
	t.position = pos + Vector3(0.0, 0.75, 0.0)
	_furniture_root.add_child(t)

	var leg := MeshInstance3D.new()
	var leg_cyl := CylinderMesh.new()
	leg_cyl.top_radius = 0.05
	leg_cyl.bottom_radius = 0.05
	leg_cyl.height = 0.72
	leg.mesh = leg_cyl
	leg.material_override = metal
	leg.position = pos + Vector3(0.0, 0.36, 0.0)
	_furniture_root.add_child(leg)

func _add_restaurant_table(pos: Vector3, wood: Material, metal: Material) -> void:
	var t := MeshInstance3D.new()
	var t_box := BoxMesh.new()
	t_box.size = Vector3(1.3, 0.75, 1.1)
	t.mesh = t_box
	t.material_override = wood
	t.position = pos + Vector3(0.0, 0.38, 0.0)
	_furniture_root.add_child(t)
