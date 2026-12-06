extends Area3D

func _ready():
    body_entered.connect(_on_body_entered)

func _on_body_entered(body):
    if body.name == "player" or body is CharacterBody3D:
        if body.has_method("die"):
            body.die(self)
        else:
            get_tree().call_deferred("reload_current_scene")
