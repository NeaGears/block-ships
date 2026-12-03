shader_type spatial;

uniform sampler2D stone_noise : source_color;
uniform sampler2D ore_noise : source_color;

uniform vec4 stone_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 ore_color : source_color = vec4(0.65, 0.25, 0.08, 1.0);

uniform float ore_threshold : hint_range(0.0, 1.0) = 0.55;
uniform float ore_softness : hint_range(0.001, 0.5) = 0.08;

void fragment() {
    vec3 stone = texture(stone_noise, UV).rgb;
    float ore = texture(ore_noise, UV).r;

    float mask = smoothstep(
        ore_threshold - ore_softness,
        ore_threshold + ore_softness,
        ore
    );

    vec3 color = mix(
        stone_color.rgb * stone,
        ore_color.rgb,
        mask
    );

    ALBEDO = color;
}