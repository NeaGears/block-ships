class_name PowerHUD
extends CanvasLayer

var power_label: Label

func _ready() -> void:
	layer = 5
	_build_ui()
	visible = false

func _build_ui() -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	panel.offset_left = -260
	panel.offset_right = -16
	panel.offset_top = 16
	panel.offset_bottom = 110

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.1, 0.13, 0.85)
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	style.border_color = Color(0.3, 0.65, 0.85)
	style.corner_radius_top_left = 6
	style.corner_radius_top_right = 6
	style.corner_radius_bottom_left = 6
	style.corner_radius_bottom_right = 6
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	panel.add_child(margin)

	power_label = Label.new()
	power_label.add_theme_font_size_override("font_size", 13)
	margin.add_child(power_label)

func update_power(power_satisfaction: float, total_production: float, total_demand: float, powered_engines_count: int, total_engines_count: int) -> void:
	if power_label == null:
		return

	var eff_pct := int(round(power_satisfaction * 100.0))
	var status_text := "НОРМА" if eff_pct >= 100 else "ПЕРЕГРУЗКА (ОБЕСТОЧЕНО)!"

	power_label.text = (
		"ЭНЕРГОСЕТЬ: %s (%d%%)\n" % [status_text, eff_pct] +
		"Выработка: %.0f / Потреб.: %.0f\n" % [total_production, total_demand] +
		"Двигателей запитано: %d / %d" % [powered_engines_count, total_engines_count]
	)

func set_hud_visible(visible: bool) -> void:
	self.visible = visible
