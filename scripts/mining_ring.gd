extends Control

var progress: float = 0.0:
	set(value):
		var clamped := clampf(value, 0.0, 1.0)
		if not is_equal_approx(progress, clamped):
			progress = clamped
			queue_redraw()

@export var radius: float = 18.0
@export var thickness: float = 3.0
@export var ring_color: Color = Color(0.25, 0.95, 0.55, 0.7)
@export var bg_color: Color = Color(1.0, 1.0, 1.0, 0.15)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_CENTER)

func _draw() -> void:
	if progress <= 0.001:
		return
		
	var center := size * 0.5
	# Фоновое полупрозрачное кольцо
	draw_arc(center, radius, 0.0, TAU, 32, bg_color, thickness, true)
	# Заполняющаяся дуга прогресса (начинается сверху, от -PI/2)
	var end_angle := -PI * 0.5 + (TAU * progress)
	draw_arc(center, radius, -PI * 0.5, end_angle, 32, ring_color, thickness, true)
