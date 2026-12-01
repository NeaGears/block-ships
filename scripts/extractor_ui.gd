class_name ExtractorUI
extends CanvasLayer

static var instance: ExtractorUI = null
static var active_extractor: ExtractorInstance = null
static var is_open: bool = false

var panel: PanelContainer
var status_label: Label
var progress_bar: ProgressBar
var queue_label: Label
var return_btn: Button
var raw_list: VBoxContainer
var output_grid: GridContainer
var take_all_btn: Button

static func open_for(extractor: ExtractorInstance) -> void:
	if instance == null or not is_instance_valid(instance):
		instance = ExtractorUI.new()
		extractor.get_tree().root.add_child(instance)
	instance._bind_extractor(extractor)

static func close_ui() -> void:
	if instance != null and is_instance_valid(instance):
		instance._close()

func _ready() -> void:
	layer = 60
	_build_ui()

func _input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_I:
			_close()
			get_viewport().set_input_as_handled()

func _bind_extractor(extractor: ExtractorInstance) -> void:
	if active_extractor != null and is_instance_valid(active_extractor):
		if active_extractor.state_changed.is_connected(_refresh):
			active_extractor.state_changed.disconnect(_refresh)

	active_extractor = extractor
	if not active_extractor.state_changed.is_connected(_refresh):
		active_extractor.state_changed.connect(_refresh)

	is_open = true
	panel.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_refresh()

func _close() -> void:
	if active_extractor != null and is_instance_valid(active_extractor):
		if active_extractor.state_changed.is_connected(_refresh):
			active_extractor.state_changed.disconnect(_refresh)
	active_extractor = null
	is_open = false
	panel.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _build_ui() -> void:
	panel = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(680, 400)
	panel.offset_left = -340
	panel.offset_right = 340
	panel.offset_top = -200
	panel.offset_bottom = 200
	panel.visible = false
	add_child(panel)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.1, 0.13, 0.96)
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	style.border_color = Color(0.35, 0.55, 0.75)
	style.corner_radius_top_left = 8
	style.corner_radius_top_right = 8
	style.corner_radius_bottom_left = 8
	style.corner_radius_bottom_right = 8
	panel.add_theme_stylebox_override("panel", style)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(margin)

	var main_vbox := VBoxContainer.new()
	main_vbox.add_theme_constant_override("separation", 12)
	margin.add_child(main_vbox)

	# Шапка окна
	var header := HBoxContainer.new()
	main_vbox.add_child(header)

	var title := Label.new()
	title.text = "ЭКСТРАКТОР МАТЕРИИ (ESC — закрыть)"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 16)
	header.add_child(title)

	var close_btn := Button.new()
	close_btn.text = " X "
	close_btn.pressed.connect(_close)
	header.add_child(close_btn)

	# Блок прогресса переработки
	var proc_box := VBoxContainer.new()
	proc_box.add_theme_constant_override("separation", 6)
	main_vbox.add_child(proc_box)

	var status_row := HBoxContainer.new()
	proc_box.add_child(status_row)

	status_label = Label.new()
	status_label.text = "Ожидание сырья..."
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_row.add_child(status_label)

	queue_label = Label.new()
	status_row.add_child(queue_label)

	return_btn = Button.new()
	return_btn.text = "Вернуть сырьё"
	return_btn.pressed.connect(_on_return_pressed)
	status_row.add_child(return_btn)

	progress_bar = ProgressBar.new()
	progress_bar.min_value = 0.0
	progress_bar.max_value = 1.0
	progress_bar.custom_minimum_size = Vector2(0, 22)
	proc_box.add_child(progress_bar)

	# Две колонки: слева загрузка из трюма, справа выход элементов
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 16)
	main_vbox.add_child(cols)

	# Левая колонка — сырьё из трюма
	var left_vbox := VBoxContainer.new()
	left_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_vbox.add_theme_constant_override("separation", 8)
	cols.add_child(left_vbox)

	var raw_title := Label.new()
	raw_title.text = "Загрузить породу из трюма:"
	left_vbox.add_child(raw_title)

	var raw_scroll := ScrollContainer.new()
	raw_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	raw_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_vbox.add_child(raw_scroll)

	raw_list = VBoxContainer.new()
	raw_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	raw_list.add_theme_constant_override("separation", 6)
	raw_scroll.add_child(raw_list)

	cols.add_child(VSeparator.new())

	# Правая колонка — готовые элементы
	var right_vbox := VBoxContainer.new()
	right_vbox.custom_minimum_size = Vector2(280, 0)
	right_vbox.add_theme_constant_override("separation", 8)
	cols.add_child(right_vbox)

	var out_title := Label.new()
	out_title.text = "Выделенные элементы:"
	right_vbox.add_child(out_title)

	var out_scroll := ScrollContainer.new()
	out_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	out_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_vbox.add_child(out_scroll)

	output_grid = GridContainer.new()
	output_grid.columns = 3
	output_grid.add_theme_constant_override("h_separation", 8)
	output_grid.add_theme_constant_override("v_separation", 8)
	out_scroll.add_child(output_grid)

	take_all_btn = Button.new()
	take_all_btn.text = "Забрать все элементы в трюм"
	take_all_btn.custom_minimum_size = Vector2(0, 36)
	take_all_btn.pressed.connect(_on_take_all_pressed)
	right_vbox.add_child(take_all_btn)

func _refresh() -> void:
	if not is_open or active_extractor == null or not is_instance_valid(active_extractor):
		return

	var inv := get_tree().get_first_node_in_group("inventory_ui")
	if inv == null:
		return

	progress_bar.value = active_extractor.progress

	if active_extractor.input_block_id != -1 and active_extractor.input_count > 0:
		var def_dict: Dictionary = inv.ITEM_DEFS.get(active_extractor.input_block_id, {})
		status_label.text = "Переработка: " + def_dict.get("name", "Порода")
		queue_label.text = "В очереди: " + str(active_extractor.input_count) + " шт.  "
		return_btn.disabled = false
	else:
		status_label.text = "Ожидание сырья..."
		queue_label.text = ""
		return_btn.disabled = true

	# Обновляем список доступного сырья из трюма
	for c in raw_list.get_children():
		raw_list.remove_child(c)
		c.queue_free()

	for block_idx: int in Items_db.defs_by_index.keys():
		var bdef: BlockDef = Items_db.defs_by_index[block_idx]
		if bdef.decomposition.is_empty():
			continue

		var in_bag: int = inv.items.get(block_idx, 0)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		raw_list.add_child(row)

		var tex: Texture2D = inv.item_icons.get(block_idx, null)
		if tex != null:
			var icon := TextureRect.new()
			icon.texture = tex
			icon.custom_minimum_size = Vector2(28, 28)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			row.add_child(icon)

		var name_lbl := Label.new()
		var item_name: String = inv.ITEM_DEFS.get(block_idx, {}).get("name", str(bdef.id))
		name_lbl.text = "%s (%d)" % [item_name, in_bag]
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_lbl)

		var can_load := active_extractor.can_accept_block(block_idx)

		var btn1 := Button.new()
		btn1.text = "+1"
		btn1.disabled = not (can_load and in_bag >= 1)
		btn1.pressed.connect(_on_load_raw.bind(block_idx, 1))
		row.add_child(btn1)

		var btn10 := Button.new()
		btn10.text = "+10"
		btn10.disabled = not (can_load and in_bag >= 1)
		btn10.pressed.connect(_on_load_raw.bind(block_idx, mini(10, in_bag)))
		row.add_child(btn10)

	# Обновляем буфер выходных элементов
	for c in output_grid.get_children():
		output_grid.remove_child(c)
		c.queue_free()

	var has_output := false
	for el_id: int in active_extractor.output_buffer.keys():
		var amt: int = active_extractor.output_buffer[el_id]
		if amt <= 0:
			continue
		has_output = true

		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(82, 76)
		output_grid.add_child(card)

		var vbox := VBoxContainer.new()
		vbox.alignment = BoxContainer.ALIGNMENT_CENTER
		card.add_child(vbox)

		var el_tex: Texture2D = inv.item_icons.get(el_id, null)
		if el_tex != null:
			var el_icon := TextureRect.new()
			el_icon.texture = el_tex
			el_icon.custom_minimum_size = Vector2(36, 36)
			el_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			el_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			el_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			vbox.add_child(el_icon)

		var lbl := Label.new()
		lbl.text = "x" + str(amt)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 12)
		vbox.add_child(lbl)

	take_all_btn.disabled = not has_output

func _on_load_raw(block_idx: int, amount: int) -> void:
	var inv := get_tree().get_first_node_in_group("inventory_ui")
	if inv == null or active_extractor == null:
		return
	if inv.consume_item(block_idx, amount):
		if not active_extractor.insert_blocks(block_idx, amount):
			inv.add_item(block_idx, amount)
		_refresh()

func _on_return_pressed() -> void:
	var inv := get_tree().get_first_node_in_group("inventory_ui")
	if inv != null and active_extractor != null:
		active_extractor.return_input_to_inventory(inv)
		_refresh()

func _on_take_all_pressed() -> void:
	var inv := get_tree().get_first_node_in_group("inventory_ui")
	if inv != null and active_extractor != null:
		active_extractor.take_all_output(inv)
		_refresh()
