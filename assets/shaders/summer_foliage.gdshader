shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float alpha_scissor_threshold : hint_range(0.0, 1.0) = 0.42;
uniform vec4 tint_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec3 backlight_color : source_color = vec3(0.42, 0.58, 0.16);
uniform float backlight_strength : hint_range(0.0, 2.0) = 0.45;
uniform float wind_strength : hint_range(0.0, 0.5) = 0.08;
uniform float wind_speed : hint_range(0.0, 6.0) = 1.65;
uniform float roughness_val : hint_range(0.1, 1.0) = 0.62;
uniform float ao_core_strength : hint_range(0.0, 0.85) = 0.34;
uniform float uv_scale = 1.0;
uniform float uv_scale_y = 1.0;

varying float v_height_ao;
varying float v_tip_factor;
varying vec3 v_inst_color;

void vertex() {
	vec3 world_origin = MODEL_MATRIX[3].xyz;
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;

	// Bases (VERTEX.y == 0) stay firmly rooted; upper tree crowns & downward-draping vine tips sway softly
	float up_weight = clamp(max(VERTEX.y, 0.0) * 0.24, 0.0, 1.35);
	float hang_weight = clamp(max(-VERTEX.y, 0.0) * 0.48, 0.0, 1.25);
	float sway_mask = max(up_weight, hang_weight);

	float phase_a = TIME * wind_speed + world_origin.x * 0.19 + world_origin.z * 0.17 + VERTEX.x * 0.75;
	float phase_b = TIME * (wind_speed * 1.47) + world_pos.z * 0.42 - world_pos.x * 0.31;
	float gust = sin(phase_a) * 0.65 + cos(phase_b) * 0.35;
	float flutter = sin(TIME * (wind_speed * 2.3) + VERTEX.x * 2.1 + VERTEX.z * 1.9) * 0.22;

	VERTEX.x += (gust + flutter) * wind_strength * sway_mask;
	VERTEX.z += (cos(phase_a * 0.85) * 0.55 + flutter * 0.6) * wind_strength * sway_mask;
	VERTEX.y += sin(phase_b * 1.1) * wind_strength * 0.18 * sway_mask;

	// Volumetric radial/height ambient occlusion: darker lush inner core, brighter sunlit outer crown tips
	float radial = clamp(length(VERTEX.xz) * 0.24 + max(VERTEX.y, 0.0) * 0.07, 0.0, 1.0);
	v_tip_factor = radial;
	v_height_ao = mix(1.0 - ao_core_strength, 1.06, radial);
	v_inst_color = COLOR.rgb;
}

void fragment() {
	vec2 sample_uv = vec2(UV.x * uv_scale, UV.y * uv_scale_y);
	vec4 tex = texture(albedo_tex, sample_uv);
	ALPHA = tex.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor_threshold;

	vec3 base_col = tex.rgb * tint_color.rgb * v_inst_color * v_height_ao;
	// Subtle photographic summer shift: cool deep interior core -> warm sunlit outer leaf tips
	vec3 shaded_col = mix(base_col * vec3(0.86, 0.94, 1.00), base_col * vec3(1.03, 1.01, 0.92), v_tip_factor);
	ALBEDO = shaded_col;
	BACKLIGHT = shaded_col * backlight_color * backlight_strength;
	ROUGHNESS = roughness_val;
	SPECULAR = 0.16;
}
