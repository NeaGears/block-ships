shader_type spatial;
render_mode cull_back;

uniform vec4 base_color : source_color = vec4(0.5, 0.5, 0.5, 1.0);
uniform vec4 line_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float line_thickness = 0.02;

varying vec3 local_pos;

void vertex() {
    local_pos = VERTEX;
}

void fragment() {
    // Берем расстояние от центра по каждой оси
    vec3 abs_pos = abs(local_pos);
    
    // Находим, на какой грани мы находимся (максимальная координата)
    float max_axis = max(abs_pos.x, max(abs_pos.y, abs_pos.z));
    
    // Если мы находимся на грани (max_axis близко к 0.5)
    // Но при этом мы близко к краю (две другие координаты близки к 0.5)
    
    bool is_edge = false;
    
    // Проверяем каждую пару координат
    // Если мы на грани X, и координата Y или Z близка к 0.5 — это край
    if (abs_pos.x > 0.5 - line_thickness) {
        if (abs_pos.y > 0.5 - line_thickness || abs_pos.z > 0.5 - line_thickness) {
            is_edge = true;
        }
    }
    // Если мы на грани Y, и координата X или Z близка к 0.5 — это край
    if (abs_pos.y > 0.5 - line_thickness) {
        if (abs_pos.x > 0.5 - line_thickness || abs_pos.z > 0.5 - line_thickness) {
            is_edge = true;
        }
    }
    // Если мы на грани Z, и координата X или Y близка к 0.5 — это край
    if (abs_pos.z > 0.5 - line_thickness) {
        if (abs_pos.x > 0.5 - line_thickness || abs_pos.y > 0.5 - line_thickness) {
            is_edge = true;
        }
    }
    
    if (is_edge) {
        ALBEDO = line_color.rgb;
    } else {
        ALBEDO = base_color.rgb;
    }
    
    ROUGHNESS = 0.8;
    METALLIC = 0.0;
}