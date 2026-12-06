class_name WorldBoundarySkirtV2
extends Node3D

## Lightweight outer terrain skirt for West (x < -1000) and South (z > +1000) edges.
## Eliminates empty-void drop-off impressions beyond the 2000x2000m city using only 2 draw calls.

var _terrain_mat: ShaderMaterial

func _ready() -> void:
	_init_material()
	_build_skirts()

func _init_material() -> void:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_back, specular_schlick_ggx;

uniform vec3 grass_color : source_color = vec3(0.22, 0.34, 0.19);
uniform vec3 hill_color : source_color = vec3(0.28, 0.37, 0.24);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Gentle rolling coastal hills further outside the city border
	float dist_w = max(-1020.0 - world_pos.x, 0.0);
	float dist_s = max(world_pos.z - 1020.0, 0.0);
	float d = max(dist_w, dist_s);
	float hill = sin(world_pos.x * 0.012) * cos(world_pos.z * 0.012) * min(d * 0.04, 18.0);
	VERTEX.y += max(hill, 0.0);
}

void fragment() {
	float n = sin(world_pos.x * 0.05) * cos(world_pos.z * 0.05) * 0.5 + 0.5;
	ALBEDO = mix(grass_color, hill_color, n);
	ROUGHNESS = 0.92;
}
"""
	_terrain_mat = ShaderMaterial.new()
	_terrain_mat.shader = sh

func _build_skirts() -> void:
	# West outskirts (x = -1000 to -2600, z = -980 to +2600)
	var west_mesh := PlaneMesh.new()
	west_mesh.size = Vector2(1600.0, 3580.0)
	west_mesh.subdivide_width = 16
	west_mesh.subdivide_depth = 24
	var west_mi := MeshInstance3D.new()
	west_mi.name = "WestOutskirtsHorizon"
	west_mi.mesh = west_mesh
	west_mi.material_override = _terrain_mat
	west_mi.position = Vector3(-1800.0, -0.15, 810.0)
	west_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(west_mi)

	# South outskirts (z = +1000 to +2600, x = -1000 to +980)
	var south_mesh := PlaneMesh.new()
	south_mesh.size = Vector2(1980.0, 1600.0)
	south_mesh.subdivide_width = 20
	south_mesh.subdivide_depth = 16
	var south_mi := MeshInstance3D.new()
	south_mi.name = "SouthOutskirtsHorizon"
	south_mi.mesh = south_mesh
	south_mi.material_override = _terrain_mat
	south_mi.position = Vector3(-10.0, -0.15, 1800.0)
	south_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(south_mi)
