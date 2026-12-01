shader_type spatial;
render_mode cull_back;

// Цвет блока (настраивается в инспекторе)
uniform vec4 base_color : source_color = vec4(0.5, 0.5, 0.5, 1.0);
// Цвет обводки
uniform vec4 line_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
// Толщина обводки
uniform float line_thickness = 0.02;

varying vec3 local_pos;

void vertex() {
    local_pos = VERTEX;
}

void fragment() {
    vec3 abs_pos = abs(local_pos);
    bool is_edge = false;
    
    if (abs_pos.x > 0.5 - line_thickness) {
        if (abs_pos.y > 0.5 - line_thickness || abs_pos.z > 0.5 - line_thickness) {
            is_edge = true;
        }
    }
    if (abs_pos.y > 0.5 - line_thickness) {
        if (abs_pos.x > 0.5 - line_thickness || abs_pos.z > 0.5 - line_thickness) {
            is_edge = true;
        }
    }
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