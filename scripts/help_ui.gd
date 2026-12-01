class_name HelpUI
extends CanvasLayer

static var is_open: bool = false

var _backdrop: ColorRect
var _panel: PanelContainer
var _prev_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_CAPTURED

func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_set_open(false)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F1:
			_set_open(not is_open)
			get_viewport().set_input_as_handled()
			return
		elif is_open and event.keycode == KEY_ESCAPE:
			_set_open(false)
			get_viewport().set_input_as_handled()
			return

	# Глушим только клавиатуру, а мышь пропускаем в GUI (клики мимо окна остановит _backdrop)
	if is_open and event is InputEventKey:
		get_viewport().set_input_as_handled()

func _set_open(open: bool) -> void:
	is_open = open
	_backdrop.visible = open
	_panel.visible = open

	if open:
		_prev_mouse_mode = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = _prev_mouse_mode

func _build_ui() -> void:
	# Полноэкранное лёгкое затемнение, которое перехватывает все клики мыши (MOUSE_FILTER_STOP)
	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.0, 0.0, 0.0, 0.45)
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop.add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(540, 440)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.1, 0.14, 0.95)
	style.border_color = Color(0.25, 0.8, 0.95, 0.85)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(20)
	_panel.add_theme_stylebox_override("panel", style)
	center.add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	_panel.add_child(vbox)

	var title := Label.new()
	title.text = "СПРАВКА ПО УПРАВЛЕНИЮ И МЕХАНИКАМ (F1)"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.3, 0.9, 1.0))
	vbox.add_child(title)

	vbox.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var rtl := RichTextLabel.new()
	rtl.bbcode_enabled = true
	rtl.fit_content = true
	rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rtl.add_theme_font_size_override("normal_font_size", 14)
	rtl.text = _get_help_text()
	#rtl.mouse_filter = Control.MOUSE_FILTER_PASS
	scroll.add_child(rtl)

	var close_btn := Button.new()
	close_btn.text = "Закрыть [F1 / Esc]"
	close_btn.custom_minimum_size = Vector2(180, 36)
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close_btn.pressed.connect(func(): _set_open(false))
	vbox.add_child(close_btn)


func _get_help_text() -> String:
	return """[color=#66e0ff][b]1. В ОТКРЫТОМ КОСМОСЕ (СКАФАНДР)[/b][/color]
• [b]W A S D / Space / Ctrl[/b] — полёт и маневрирование
• [b]Q / E[/b] — крен (вращение вокруг оси взгляда)
• [b]ЛКМ[/b] — поставить выбранный блок / добыча или атака мультитулом
• [b]R[/b] — повернуть блок перед установкой (полезно для шлюзов)
• [b]F[/b] — сесть в кокпит / открыть или закрыть шлюз
• [b]Tab / I[/b] — открыть инвентарь и меню крафта (1–9 — быстрые слоты)

[color=#66e0ff][b]2. УПРАВЛЕНИЕ КОРАБЛЁМ (В КОКПИТЕ)[/b][/color]
• [b]W A S D / Space / Ctrl[/b] — тяга двигателей по направлениям
• [b]Q / E[/b] — вращение корабля (резкий вираж срывает паразитов!)
• [b]ЛКМ (зажать)[/b] — включить корабельные буровые лазеры
• [b]F[/b] — выйти из кокпита в открытый космос

[color=#66e0ff][b]3. СБОРКА, ЭНЕРГИЯ И ВЫЖИВАНИЕ[/b][/color]
• [b]Энергосеть:[/b] двигатели и буры работают только при подключении проводами к [b]Генератору[/b].
• [b]Астероиды:[/b] чем дальше от старта, тем богаче жилы руды (медь, редкие минералы) и тем чаще встречаются крупные ульи с паразитами внутри.
• [b]Паразиты:[/b] присасываются к обшивке и выкачивают энергию. Сжечь можно ручным или корабельным лазером, либо стряхнуть резким разгоном / раскруткой корабля.
• [b]Столкновения:[/b] таран астероидов на высокой скорости ломает блоки обшивки и крошит породу."""
