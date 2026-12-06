extends Area3D

var rotation_speed = 2.0
var type = "coin" # "coin", "magnet", "shield", "balloon", "speed"
var is_collected: bool = false

var visuals = {}

func _process(delta):
	rotation_degrees.y += rotation_speed * delta * 60.0

func collect() -> bool:
	if is_collected:
		return false
	is_collected = true
	hide()
	var col = get_node_or_null("CollisionShape3D")
	if col:
		col.set_deferred("disabled", true)
	return true

func reset_collectible():
	is_collected = false
	show()
	var col = get_node_or_null("CollisionShape3D")
	if col:
		col.set_deferred("disabled", false)

func set_item_type(new_type: String):
	is_collected = false
	var col = get_node_or_null("CollisionShape3D")
	if col:
		col.set_deferred("disabled", false)
	type = new_type
	
	for k in visuals.keys():
		if is_instance_valid(visuals[k]):
			visuals[k].hide()
			
	if visuals.has(type) and is_instance_valid(visuals[type]):
		visuals[type].show()
		
	remove_from_group("coins")
	remove_from_group("magnets")
	remove_from_group("shields")
	remove_from_group("balloons")
	remove_from_group("speed")
	
	if type == "coin": add_to_group("coins")
	elif type == "magnet": add_to_group("magnets")
	elif type == "shield": add_to_group("shields")
	elif type == "balloon": add_to_group("balloons")
	elif type == "speed": add_to_group("speed")
