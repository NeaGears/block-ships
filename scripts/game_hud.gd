class_name GameHUD
extends CanvasLayer

var mode_label: Label
var toast_label: Label
var toast_timer: float = 0.0

func _ready() -> void:
	layer = 5 # Ниже инвентаря (10) и меню двигателей (20), но поверх 3D-мира
	_build_crosshair()
	_build_mode_indicator()
	_build_toast_notification()

func _process(delta: float) -> void:
	if toast_timer > 0.0:
		toast_timer -= delta
		if toast_timer <= 0.0:
			toast_label.visible = false
		elif toast_timer < 0.5:
			# Плавное затухание в последние полсекунды
			toast_label.modulate.a = toast_timer / 0.5

# --- ПУБЛИЧНЫЕ МЕТОДЫ ДЛЯ MAIN.GD ---

func set_mode(text: String, color: Color = Color.WHITE) -> void:
	if mode_label != null:
		mode_label.text = text
		mode_label.modulate = color

func show_message(text: String, color: Color = Color(0.95, 0.95, 0.95), duration: float = 3.0) -> void:
	if toast_label == null:
		return
	toast_label.text = text
	toast_label.modulate = color
	toast_label.modulate.a = 1.0
	toast_label.visible = true
	toast_timer = duration

# --- ГЕНЕРАЦИЯ ЭЛЕМЕНТОВ ---

func _build_crosshair() -> void:
	var dot := ColorRect.new()
	dot.custom_minimum_size = Vector2(4, 4)
	dot.size = Vector2(4, 4)
	dot.color = Color(1.0, 1.0, 1.0, 0.75)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	# Центрируем точку на экране
	dot.set_anchors_preset(Control.PRESET_CENTER)
	dot.offset_left = -2
	dot.offset_right = 2
	dot.offset_top = -2
	dot.offset_bottom = 2
	add_child(dot)

func _build_mode_indicator() -> void:
	var panel := PanelContainer.new()
	panel.position = Vector2(16, 16)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.1, 0.14, 0.7)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	style.corner_radius_top_left = 4
	style.corner_radius_top_right = 4
	style.corner_radius_bottom_left = 4
	style.corner_radius_bottom_right = 4
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)
	
	mode_label = Label.new()
	mode_label.text = "РЕЖИМ: СТРОИТЕЛЬСТВО [TAB — настройка]"
	mode_label.add_theme_font_size_override("font_size", 13)
	panel.add_child(mode_label)

func _build_toast_notification() -> void:
	toast_label = Label.new()
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.add_theme_font_size_override("font_size", 15)
	# Тень под текстом, чтобы читалось на фоне ярких звёзд или блоков
	toast_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	toast_label.add_theme_constant_override("shadow_offset_x", 1)
	toast_label.add_theme_constant_override("shadow_offset_y", 1)
	toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	toast_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	toast_label.offset_left = -350
	toast_label.offset_right = 350
	toast_label.offset_top = -150
	toast_label.offset_bottom = -120
	toast_label.visible = false
	add_child(toast_label)
