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

uniform vec3 grass_color : source_color = vec3(0.20, 0.38, 0.17); // PHASE9
uniform vec3 hill_color : source_color = vec3(0.30, 0.42, 0.24);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Gentle rolling coastal hills further outside the city border.
	// P8-B2: flatten the desert-highway corridor + desert ground so
	// hills never poke through the expansion roads (x~-750, z>900).
	float dist_w = max(-1020.0 - world_pos.x, 0.0);
	float dist_s = max(world_pos.z - 1020.0, 0.0);
	float d = max(dist_w, dist_s);
	float hill = (sin(world_pos.x * 0.012) * cos(world_pos.z * 0.012) + 0.6 * sin(world_pos.x * 0.004 + world_pos.z * 0.006)) * min(d * 0.055, 34.0); // PHASE9 horizon depth
	float corridor = smoothstep(560.0, 260.0, abs(world_pos.x + 750.0))
		* smoothstep(760.0, 1080.0, world_pos.z);
	hill *= 1.0 - corridor;
	// WS-D: flatten under canyon/serpentine/bridge/forest loop.
	float adventure = smoothstep(980.0, 1120.0, world_pos.z)
		* smoothstep(2320.0, 2180.0, world_pos.z)
		* smoothstep(-920.0, -800.0, world_pos.x);
	hill *= 1.0 - adventure;
	VERTEX.y += max(hill, 0.0);
}

void fragment() {
	float n = sin(world_pos.x * 0.05) * cos(world_pos.z * 0.05) * 0.5 + 0.5;
	float patch = sin(world_pos.x * 0.008 + 1.7) * sin(world_pos.z * 0.011) * 0.5 + 0.5;
	vec3 col = mix(grass_color, hill_color, n) * (0.86 + 0.28 * patch); // PHASE9 tonal patches, no flat plane
	// P8-B2: desert sand south-west of the city (matches the
	// expansion ground so the horizon reads as one desert).
	float desert = smoothstep(1080.0, 1500.0, world_pos.z)
		* smoothstep(-120.0, -420.0, world_pos.x);
	// WS-D: green forest floor south-east, scrub in the canyon.
	float forest = smoothstep(1040.0, 1200.0, world_pos.z)
		* smoothstep(420.0, 580.0, world_pos.x)
		* smoothstep(2240.0, 2080.0, world_pos.z);
	col = mix(col, vec3(0.20, 0.38, 0.17), forest);
	vec3 sand = mix(vec3(0.60, 0.47, 0.29), vec3(0.72, 0.57, 0.36), n) * (0.88 + 0.24 * patch);
	ALBEDO = mix(col, sand, desert);
	ROUGHNESS = 0.92;
}
"""
	_terrain_mat = ShaderMaterial.new()
	_terrain_mat.shader = sh

func _build_skirts() -> void:
	# West outskirts (x = -1000 to -2600, z = -980 to +2600)
	var west_mesh := PlaneMesh.new()
	west_mesh.size = Vector2(1600.0, 4180.0)
	west_mesh.subdivide_width = 16
	west_mesh.subdivide_depth = 24
	var west_mi := MeshInstance3D.new()
	west_mi.name = "WestOutskirtsHorizon"
	west_mi.mesh = west_mesh
	west_mi.material_override = _terrain_mat
	west_mi.position = Vector3(-1800.0, -0.15, 1110.0)
	west_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(west_mi)

	# South outskirts (z = +1000 to +2600, x = -1000 to +980)
	var south_mesh := PlaneMesh.new()
	south_mesh.size = Vector2(1980.0, 2300.0)
	south_mesh.subdivide_width = 20
	south_mesh.subdivide_depth = 16
	var south_mi := MeshInstance3D.new()
	south_mi.name = "SouthOutskirtsHorizon"
	south_mi.mesh = south_mesh
	south_mi.material_override = _terrain_mat
	south_mi.position = Vector3(-10.0, -0.15, 2150.0)
	south_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(south_mi)
