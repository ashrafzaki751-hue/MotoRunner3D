shader_type spatial;
render_mode blend_mix,depth_draw_opaque,cull_back,diffuse_burley,specular_schlick_ggx;

// تلوين ديناميكي للجدران (يتغير لكل مبنى باستخدام الأكواد)
instance uniform vec3 wall_tint = vec3(1.0, 1.0, 1.0);

uniform sampler2D texture_albedo : source_color,filter_linear_mipmap,repeat_enable,hint_default_white;
uniform vec4 albedo : source_color = vec4(1.0);
uniform float roughness : hint_range(0,1) = 0.8;
uniform float metallic = 0.0;
uniform bool use_vertex_color = true;

void fragment() {
	vec2 base_uv = UV;
	vec4 albedo_tex = texture(texture_albedo,base_uv);
	
	vec3 base_color = albedo.rgb * albedo_tex.rgb;
	if (use_vertex_color) {
		base_color *= COLOR.rgb;
	}
	
	// اكتشاف النوافذ بذكاء بناءً على لونها الأساسي (غالباً أزرق/سيان أو رمادي غامق في هذه النماذج)
	float is_window = 0.0;
	if (base_color.b > 0.4 && base_color.b > base_color.r + 0.1) {
		is_window = 1.0;
	} else if (base_color.r < 0.25 && base_color.g < 0.25 && base_color.b < 0.25) {
		is_window = 1.0;
	}
	
	// تلوين الجدران فقط وترك النوافذ بلونها الأصلي
	vec3 final_albedo = mix(base_color * wall_tint, base_color, is_window);
	ALBEDO = final_albedo;
	
	// زجاج عاكس واقعي للنوافذ
	METALLIC = mix(metallic, 0.9, is_window);
	ROUGHNESS = mix(roughness, 0.15, is_window);
	
	// إضاءة ليلية للنوافذ (Night City Glow)
	// تحديد لون الإضاءة (برتقالي دافئ أو سيان بارد) بناءً على موقع المبنى في العالم لإعطاء تنوع
	vec3 world_pos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float random_val = fract(sin(dot(floor(world_pos.xz * 0.1) ,vec2(12.9898,78.233))) * 43758.5453);
	vec3 glow_color = mix(vec3(0.0, 0.9, 1.0), vec3(1.0, 0.6, 0.0), step(0.5, random_val));
	
	// إطفاء وتشغيل النوافذ بشكل عشوائي لتبدو واقعية (نمط مربعات باستخدام الـ UV)
	float window_on = step(0.4, fract(sin(dot(floor(UV * 30.0), vec2(12.9898,78.233))) * 43758.5453));
	
	// تطبيق الإضاءة
	EMISSION = mix(vec3(0.0), glow_color * 2.5 * window_on, is_window);
}
