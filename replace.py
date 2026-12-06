import sys

def process_city(file_path):
    with open(file_path, "r", encoding="utf-8") as f:
        content = f.read()
    
    replacements = {
        "r.scale.x = 1.1": "r.scale.x = 2.2",
        "b.scale.x = 1.1": "b.scale.x = 2.2",
        "left_wall.position = Vector3(-4.5, 0, -0.55)": "left_wall.position = Vector3(-8.5, 0, -0.55)",
        "right_wall.position = Vector3(4.5, 0, -0.55)": "right_wall.position = Vector3(8.5, 0, -0.55)",
        "curb.position = Vector3(side * 4.6, -0.05, 0)": "curb.position = Vector3(side * 8.6, -0.05, 0)",
        "building_left.position = Vector3(-14.5, -0.2, 0)": "building_left.position = Vector3(-18.5, -0.2, 0)",
        "building_right.position = Vector3(14.5, -0.2, 0)": "building_right.position = Vector3(18.5, -0.2, 0)",
        "Vector3(-25.0, -2.0": "Vector3(-29.0, -2.0",
        "Vector3(25.0, -2.0": "Vector3(29.0, -2.0",
        "Vector3(-4.2, -0.2, 0)": "Vector3(-8.2, -0.2, 0)",
        "Vector3(4.2, -0.2, 0)": "Vector3(8.2, -0.2, 0)",
        "Vector3(-3.6, -0.2": "Vector3(-7.2, -0.2",
        "Vector3(3.6, -0.2": "Vector3(7.2, -0.2",
        "Vector3(side * 4.3": "Vector3(side * 8.3",
        "Vector3(-3.8, -0.2": "Vector3(-7.8, -0.2",
        "[-3.2, 0.0, 3.2]": "[-6.4, 0.0, 6.4]",
        "4.2 if randf() > 0.5 else -4.2": "8.2 if randf() > 0.5 else -8.2",
        "3.6 if randf() > 0.5 else -3.6": "7.2 if randf() > 0.5 else -7.2"
    }
    for old, new in replacements.items():
        content = content.replace(old, new)
    
    with open(file_path, "w", encoding="utf-8") as f:
        f.write(content)

def process_desert(file_path):
    with open(file_path, "r", encoding="utf-8") as f:
        content = f.read()
    
    replacements = {
        "track_mesh.size = Vector2(10.0, 5.5)": "track_mesh.size = Vector2(20.0, 5.5)",
        "Vector3(side * 5.0, ": "Vector3(side * 10.0, ",
        "Vector3(side * 8.0, ": "Vector3(side * 16.0, ",
        "side * (8.0 + randf() * 15.0)": "side * (16.0 + randf() * 15.0)",
        "Vector3(-3.6, -0.2": "Vector3(-7.2, -0.2",
        "Vector3(3.6, -0.2": "Vector3(7.2, -0.2",
        "[-3.2, 0.0, 3.2]": "[-6.4, 0.0, 6.4]",
        "4.2 if randf() > 0.5 else -4.2": "8.2 if randf() > 0.5 else -8.2",
        "Vector3(side * (5.5 +": "Vector3(side * (10.5 +",
        "Vector3(side * 5.0": "Vector3(side * 10.0"
    }
    for old, new in replacements.items():
        content = content.replace(old, new)
    
    with open(file_path, "w", encoding="utf-8") as f:
        f.write(content)

def process_player(file_path):
    with open(file_path, "r", encoding="utf-8") as f:
        content = f.read()
    
    replacements = {
        "lane_speed: float = 10.0": "lane_speed: float = 20.0",
        "Vector3(0, -5.0, -0.55)": "Vector3(0, -5.0, -0.55)"
    }
    for old, new in replacements.items():
        content = content.replace(old, new)
    
    with open(file_path, "w", encoding="utf-8") as f:
        f.write(content)

process_city("Scripts/CityChunk.gd")
process_city("Scripts/CityChunk_Cyberpunk.gd")
process_desert("Scripts/DesertChunk.gd")
process_player("Scripts/Player.gd")
print("Done.")
