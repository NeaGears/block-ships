shader_type sky;

// Простой хэш для генерации звезд
float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	
	// Глубокий темно-синий / черный космос
	vec3 col = vec3(0.01, 0.015, 0.03);
	
	// Легкая полоса Млечного Пути / туманности
	float band = pow(max(0.0, 1.0 - abs(dir.y * 1.5 + dir.x * 0.5)), 4.0);
	col += vec3(0.04, 0.06, 0.12) * band;
	
	// Сетка для звезд
	vec3 grid = floor(dir * 350.0);
	float rnd = hash(grid);
	
	if (rnd > 0.996) {
		// Центр ячейки для круглой формы звезды
		vec3 cell_center = (grid + 0.5) / 350.0;
		float dist = length(dir - normalize(cell_center)) * 350.0;
		float star = smoothstep(0.4, 0.05, dist);
		
		// Разная яркость и легкий оттенок звезд
		float brightness = (rnd - 0.996) * 250.0;
		vec3 star_color = mix(vec3(0.8, 0.9, 1.0), vec3(1.0, 0.9, 0.7), fract(rnd * 100.0));
		col += star_color * star * brightness;
	}
	
	COLOR = col;
}