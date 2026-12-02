extends CanvasLayer
signal slot_changed(active_block_id: int)
var hovered_bag_item_id: int = -1
@export var block_mesh_library: MeshLibrary
var ITEM_DEFS: Dictionary = {}
var item_icons: Dictionary = {}
var RECIPES: Array[Dictionary] = []
var items: Dictionary = {}
# --- ВНУТРЕННИЙ КЛАСС СЛОТА ДЛЯ DRAG & DROP ---
class DragSlotPanel extends PanelContainer:
	var inventory: Node
	var is_hotbar: bool = false
	var hotbar_idx: int = -1
	var item_id: int = -1

	func _get_drag_data(_at_position: Vector2) -> Variant:
		if item_id == -1:
			return null

		var def: Dictionary = inventory.ITEM_DEFS.get(item_id, {})
		var preview := PanelContainer.new()
		preview.custom_minimum_size = Vector2(58, 58)

		var st := StyleBoxFlat.new()
		st.bg_color = Color(0.12, 0.14, 0.18, 0.9)
		st.border_width_left = 2
		st.border_width_right = 2
		st.border_width_top = 2
		st.border_width_bottom = 2
		st.border_color = Color(0.95, 0.8, 0.2)
		st.corner_radius_top_left = 4
		st.corner_radius_top_right = 4
		st.corner_radius_bottom_left = 4
		st.corner_radius_bottom_right = 4
		preview.add_theme_stylebox_override("panel", st)

		var vbox := VBoxContainer.new()
		vbox.alignment = BoxContainer.ALIGNMENT_CENTER
		preview.add_child(vbox)

		var tex: Texture2D = inventory.item_icons.get(item_id, null)
		if tex != null:
			var icon_tex := TextureRect.new()
			icon_tex.custom_minimum_size = Vector2(32, 32)
			icon_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon_tex.texture = tex
			vbox.add_child(icon_tex)
		else:
			var icon := ColorRect.new()
			icon.custom_minimum_size = Vector2(24, 24)
			icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			icon.color = def.get("color", Color.WHITE)
			vbox.add_child(icon)

		var lbl := Label.new()
		lbl.text = def.get("name", "")
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 10)
		vbox.add_child(lbl)

		var holder := Control.new()
		holder.add_child(preview)
		preview.position = -preview.custom_minimum_size / 2.0
		set_drag_preview(holder)

		return {
			"item_id": item_id,
			"from_hotbar": is_hotbar,
			"from_hotbar_idx": hotbar_idx
		}

	func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
		return typeof(data) == TYPE_DICTIONARY and data.has("item_id")

	func _drop_data(_at_position: Vector2, data: Variant) -> void:
		inventory.handle_slot_drop(data, is_hotbar, hotbar_idx)


# --- ОСНОВНЫЕ ПЕРЕМЕННЫЕ ---
var hotbar_mapping: Array[int] = []

var selected_hotbar_slot: int = 0
var is_bag_open: bool = false

var hotbar_slots: Array[PanelContainer] = []
var hotbar_styles: Array[StyleBoxFlat] = []
var selected_item_label: Label
var bag_panel: PanelContainer
var bag_grid: GridContainer
var craft_list: VBoxContainer

func _ready() -> void:
	add_to_group("inventory_ui")
	layer = 50
	_build_hotbar_ui()
	_build_bag_and_craft_ui()

	await Items_db.wait_until_initialized()

	init_inventory()

func init_inventory() -> void:
	
	ITEM_DEFS = {
		Items_db.MULTITOOL: {"name": "Мультитул",    "color": Color(0.2, 0.9, 0.5),   "buildable": false, "is_tool": true},
		Items_db.HULL:      {"name": "Блок корпуса", "color": Color(0.55, 0.6, 0.65), "buildable": true},
		Items_db.ENGINE:    {"name": "Двигатель",    "color": Color(0.85, 0.45, 0.2), "buildable": true},
		Items_db.COCKPIT:   {"name": "Кокпит",       "color": Color(0.25, 0.65, 0.85),"buildable": true},
		Items_db.WINDOW:    {"name": "Стекло",       "color": Color(0.75, 0.92, 0.98),"buildable": true},
		Items_db.AIRLOCK:   {"name": "Шлюз",         "color": Color(1.0, 1.0, 1.0),  "buildable": true},
		Items_db.STONE:     {"name": "Порода",       "color": Color(0.38, 0.35, 0.32),"buildable": false},
		Items_db.IRON:      {"name": "Железо",       "color": Color(0.65, 0.45, 0.35),"buildable": false},
		Items_db.GOLD:      {"name": "Золото",       "color": Color(0.65, 0.45, 0.35),"buildable": false},
		Items_db.GENERATOR: {"name": "Генератор",    "color": Color(0.0, 0.604, 0.141),"buildable": true},
		Items_db.DRILL:     {"name": "Дрель",        "color": Color(0.0, 0.604, 0.141),"buildable": true},
		Items_db.BIO_GEL:   {"name": "Био-гель",     "color": Color(0.85, 0.2, 0.55), "buildable": false},
		Items_db.WIRE:      {"name": "Провод",       "color": Color(0.831, 0.302, 0.1),"buildable": true},
		Items_db.COOPER:    {"name": "Медь",         "color": Color(0.831, 0.302, 0.0),"buildable": false}
	}
	ITEM_DEFS.erase(-1)
	
	
	# 9 слотов хотбара (-1 = пустой слот)
	hotbar_mapping = [
		Items_db.MULTITOOL,
		Items_db.HULL,
		Items_db.ENGINE,
		Items_db.COCKPIT,
		Items_db.WINDOW,
		Items_db.AIRLOCK,
		Items_db.STONE,
		Items_db.IRON,
		-1
	]

	RECIPES = [
		{
			"result_id": Items_db.HULL,
			"result_amount": 2,
			"cost": {Items_db.IRON: 1}
		},
		{
			"result_id": Items_db.DRILL,
			"result_amount": 1,
			"cost": {Items_db.IRON: 1, Items_db.BIO_GEL: 1}
		},
		{
			"result_id": Items_db.HULL,
			"result_amount": 1,
			"cost": {Items_db.STONE: 3}
		},
		{
			"result_id": Items_db.WINDOW,
			"result_amount": 2,
			"cost": {Items_db.STONE: 2}
		},
		{
			"result_id": Items_db.AIRLOCK,
			"result_amount": 1,
			"cost": {Items_db.IRON: 3, Items_db.WINDOW: 1}
		},
		{
			"result_id": Items_db.ENGINE,
			"result_amount": 1,
			"cost": {Items_db.IRON: 4, Items_db.STONE: 2}
		},
		{
			"result_id": Items_db.COCKPIT,
			"result_amount": 1,
			"cost": {Items_db.IRON: 6, Items_db.WINDOW: 2}
		},
		{
			"result_id": Items_db.GENERATOR,
			"result_amount": 1,
			"cost": {Items_db.IRON: 6, Items_db.COOPER: 4}
		},
		{
			"result_id": Items_db.WIRE,
			"result_amount": 1,
			"cost": {Items_db.COOPER: 1, Items_db.HULL: 1}
		}
	]

	items.clear()

	for runtime_id in ITEM_DEFS.keys():
		var stable_id := _to_stable_item_id(runtime_id)
		if stable_id != &"":
			items[stable_id] = 999

	for runtime_id in Items_db.elements_by_runtime_id.keys():
		var stable_id := _to_stable_item_id(runtime_id)
		if stable_id != &"":
			items[stable_id] = 10

	items[Items_db.MULTITOOL_ID] = 1
	items[Items_db.BIO_GEL_ID] = 0

	await _bake_mesh_library_icons()
	refresh_ui()
	slot_changed.emit(get_active_item_id())
	add_to_group("inventory_ui")


# --- ОБРАБОТКА DRAG & DROP ---
func handle_slot_drop(data: Dictionary, to_hotbar: bool, to_hotbar_idx: int) -> void:
	var dragged_id: int = data["item_id"]
	var from_hotbar: bool = data["from_hotbar"]
	var from_idx: int = data["from_hotbar_idx"]

	if to_hotbar:
		if from_hotbar:
			# Перетаскивание внутри хотбара -> меняем слоты местами
			if from_idx != to_hotbar_idx:
				var temp := hotbar_mapping[to_hotbar_idx]
				hotbar_mapping[to_hotbar_idx] = dragged_id
				hotbar_mapping[from_idx] = temp
		else:
			# Перетаскивание из трюма на слот хотбара
			var existing_idx := hotbar_mapping.find(dragged_id)
			if existing_idx != -1:
				hotbar_mapping[existing_idx] = hotbar_mapping[to_hotbar_idx]
			hotbar_mapping[to_hotbar_idx] = dragged_id
	else:
		# Перетащили из хотбара обратно в трюм -> освобождаем слот хотбара
		if from_hotbar and from_idx >= 0 and from_idx < hotbar_mapping.size():
			hotbar_mapping[from_idx] = -1

	refresh_ui()
	slot_changed.emit(get_active_item_id())

func get_active_item_id() -> int:
	if selected_hotbar_slot >= 0 and selected_hotbar_slot < hotbar_mapping.size():
		return hotbar_mapping[selected_hotbar_slot]
	return -1

func get_active_block_id() -> int:
	var id := get_active_item_id()
	if ITEM_DEFS.has(id) and ITEM_DEFS[id].get("buildable", false):
		return id
	return -1

func _input(event: InputEvent) -> void:
	if HelpUI.is_open or LoadingScreen.is_loading:
		return
	
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE and is_bag_open:
			toggle_bag()
			get_viewport().set_input_as_handled()
			return
			
		if event.keycode == KEY_I:
			toggle_bag()
			get_viewport().set_input_as_handled()
			return

		if (event.physical_keycode >= KEY_1 and event.physical_keycode <= KEY_9):
			var target_slot: int = event.physical_keycode - KEY_1
			if is_bag_open:
				# Если курсор наведён на карточку в трюме — назначаем её в слот 1-9
				if hovered_bag_item_id != -1:
					assign_item_to_hotbar(hovered_bag_item_id, target_slot)
					get_viewport().set_input_as_handled()
			else:
				select_slot(target_slot)
			return

	if not is_bag_open and event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			select_slot(posmod(selected_hotbar_slot + 1, 9))
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			select_slot(posmod(selected_hotbar_slot - 1, 9))
			get_viewport().set_input_as_handled()

func toggle_bag() -> void:
	is_bag_open = !is_bag_open
	bag_panel.visible = is_bag_open
	if is_bag_open:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		refresh_ui()
	else:
		hovered_bag_item_id = -1
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func select_slot(slot_idx: int) -> void:
	selected_hotbar_slot = clamp(slot_idx, 0, 8)
	refresh_ui()
	slot_changed.emit(get_active_item_id())

func add_item(item_id: Variant, amount: int = 1) -> void:
	var stable_id := _to_stable_item_id(item_id)
	if stable_id == &"" or amount <= 0:
		return

	items[stable_id] = items.get(stable_id, 0) + amount
	refresh_ui()


func has_item(item_id: Variant, amount: int = 1) -> bool:
	var stable_id := _to_stable_item_id(item_id)
	if stable_id == &"":
		return false

	return items.get(stable_id, 0) >= amount


func consume_item(item_id: Variant, amount: int = 1) -> bool:
	var stable_id := _to_stable_item_id(item_id)
	if stable_id == &"" or not has_item(stable_id, amount):
		return false

	items[stable_id] -= amount
	refresh_ui()
	return true
	
func _to_stable_item_id(item_id: Variant) -> StringName:
	if item_id is StringName:
		return item_id
	if item_id is String:
		return StringName(item_id)
	if item_id is int:
		return Items_db.get_item_id(item_id)
	return &""
	
func _get_item_count(runtime_id: int) -> int:
	var stable_id := _to_stable_item_id(runtime_id)
	if stable_id == &"":
		return 0

	return items.get(stable_id, 0)

# --- ЛОГИКА КРАФТА ---
func _can_craft(recipe: Dictionary) -> bool:
	var cost: Dictionary = recipe["cost"]
	for req_id in cost.keys():
		if not has_item(req_id, cost[req_id]):
			return false
	return true

func _craft_recipe(recipe_idx: int) -> void:
	var recipe: Dictionary = RECIPES[recipe_idx]
	if not _can_craft(recipe):
		return

	var cost: Dictionary = recipe["cost"]
	for req_id in cost.keys():
		if not consume_item(req_id, cost[req_id]):
			return

	add_item(recipe["result_id"], recipe["result_amount"])
	refresh_ui()

# --- ГЕНЕРАЦИЯ ИНТЕРФЕЙСА ---
func _build_hotbar_ui() -> void:
	var root_vbox := VBoxContainer.new()
	root_vbox.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	root_vbox.offset_top = -110
	root_vbox.offset_bottom = -15
	root_vbox.offset_left = -300
	root_vbox.offset_right = 300
	root_vbox.alignment = BoxContainer.ALIGNMENT_END
	root_vbox.z_index = 100
	add_child(root_vbox)

	selected_item_label = Label.new()
	selected_item_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	selected_item_label.add_theme_font_size_override("font_size", 14)
	root_vbox.add_child(selected_item_label)

	var hbox := HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 6)
	root_vbox.add_child(hbox)

	for i in range(9):
		var slot_data := _create_slot_panel(Vector2(58, 58), true, i)
		var slot: PanelContainer = slot_data["panel"]
		var style: StyleBoxFlat = slot_data["style"]
		hbox.add_child(slot)
		hotbar_slots.append(slot)
		hotbar_styles.append(style)

func _build_bag_and_craft_ui() -> void:
	bag_panel = PanelContainer.new()
	bag_panel.set_anchors_preset(Control.PRESET_CENTER)
	bag_panel.custom_minimum_size = Vector2(780, 420)
	bag_panel.offset_left = -390
	bag_panel.offset_right = 390
	bag_panel.offset_top = -210
	bag_panel.offset_bottom = 210
	bag_panel.z_index = 100
	bag_panel.visible = false
	add_child(bag_panel)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.1, 0.13, 0.95)
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	
	style.border_color = Color(0.35, 0.45, 0.55)
	style.corner_radius_top_left = 8
	style.corner_radius_top_right = 8
	style.corner_radius_bottom_left = 8
	style.corner_radius_bottom_right = 8
	bag_panel.add_theme_stylebox_override("panel", style)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	bag_panel.add_child(margin)

	var main_vbox := VBoxContainer.new()
	main_vbox.add_theme_constant_override("separation", 12)
	margin.add_child(main_vbox)

	var title := Label.new()
	title.text = "ТРЮМ И СБОРКА ДЕТАЛЕЙ (I — закрыть)"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 16)
	main_vbox.add_child(title)

	var columns_hbox := HBoxContainer.new()
	columns_hbox.add_theme_constant_override("separation", 16)
	columns_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_vbox.add_child(columns_hbox)

	# Левая колонка: фиксированная ширина под 3 карточки по 95px + скролл
	var left_vbox := VBoxContainer.new()
	left_vbox.custom_minimum_size = Vector2(315, 0)
	left_vbox.add_theme_constant_override("separation", 8)
	columns_hbox.add_child(left_vbox)

	var bag_lbl := Label.new()
	bag_lbl.text = "Ресурсы и блоки (перетащи на хотбар):"
	left_vbox.add_child(bag_lbl)

	var bag_scroll := ScrollContainer.new()
	bag_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bag_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_vbox.add_child(bag_scroll)

	bag_grid = GridContainer.new()
	bag_grid.columns = 3
	bag_grid.add_theme_constant_override("h_separation", 8)
	bag_grid.add_theme_constant_override("v_separation", 8)
	bag_scroll.add_child(bag_grid)
	

	var sep := VSeparator.new()
	columns_hbox.add_child(sep)

	# Правая колонка: занимает всё оставшееся место (около 400px)
	var right_vbox := VBoxContainer.new()
	right_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_vbox.add_theme_constant_override("separation", 8)
	columns_hbox.add_child(right_vbox)

	var craft_lbl := Label.new()
	craft_lbl.text = "Крафт модулей:"
	right_vbox.add_child(craft_lbl)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_vbox.add_child(scroll)

	craft_list = VBoxContainer.new()
	craft_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	craft_list.add_theme_constant_override("separation", 8)
	scroll.add_child(craft_list)


func _create_slot_panel(min_size: Vector2, is_hotbar: bool = false, hotbar_idx: int = -1) -> Dictionary:
	var panel := DragSlotPanel.new()
	panel.inventory = self
	panel.is_hotbar = is_hotbar
	panel.hotbar_idx = hotbar_idx
	panel.custom_minimum_size = min_size
	panel.mouse_filter = Control.MOUSE_FILTER_STOP

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.14, 0.18, 0.9)
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	style.border_color = Color(0.3, 0.35, 0.4)
	style.corner_radius_top_left = 4
	style.corner_radius_top_right = 4
	style.corner_radius_bottom_left = 4
	style.corner_radius_bottom_right = 4
	panel.add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(vbox)

	var icon := ColorRect.new()
	icon.name = "Icon"
	icon.custom_minimum_size = Vector2(24, 24)
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(icon)

	var icon_tex := TextureRect.new()
	icon_tex.name = "IconTex"
	icon_tex.custom_minimum_size = Vector2(32, 32)
	icon_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_tex.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_tex.visible = false
	vbox.add_child(icon_tex)

	var lbl := Label.new()
	lbl.name = "Count"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(lbl)

	return {"panel": panel, "style": style}


func refresh_ui() -> void:
	if hotbar_slots.is_empty() or ITEM_DEFS.is_empty():
		return

	if selected_item_label != null:
		var active_id := get_active_item_id()
		if active_id != -1 and ITEM_DEFS.has(active_id):
			selected_item_label.text = ITEM_DEFS[active_id]["name"]
		else:
			selected_item_label.text = "Пусто"

	# 1. ОБНОВЛЕНИЕ ХОТБАРА
	for i in range(9):
		var slot := hotbar_slots[i] as DragSlotPanel
		var style := hotbar_styles[i]
		style.border_color = Color(0.95, 0.8, 0.2) if i == selected_hotbar_slot else Color(0.3, 0.35, 0.4)

		var icon: ColorRect = slot.find_child("Icon", true, false)
		var icon_tex: TextureRect = slot.find_child("IconTex", true, false)
		var lbl: Label = slot.find_child("Count", true, false)

		var item_id: int = hotbar_mapping[i] if i < hotbar_mapping.size() else -1
		slot.item_id = item_id

		if item_id != -1 and ITEM_DEFS.has(item_id):
			if item_icons.has(item_id) and item_icons[item_id] != null:
				icon_tex.texture = item_icons[item_id]
				icon_tex.visible = true
				icon.visible = false
			else:
				icon_tex.visible = false
				icon.visible = true
				icon.color = ITEM_DEFS[item_id]["color"]

			var cnt: int = _get_item_count(item_id)
			lbl.text = str(i + 1) + ": " + str(cnt)
		else:
			icon_tex.visible = false
			icon.visible = false
			lbl.text = str(i + 1)

	# 2. ОБНОВЛЕНИЕ СЕТКИ ТРЮМА (ИНВЕНТАРЯ)
	if bag_grid != null:
		for c in bag_grid.get_children():
			bag_grid.remove_child(c)
			c.queue_free()

		hovered_bag_item_id = -1
		for item_id in ITEM_DEFS.keys():
			if item_id == -1:
				continue

			var cnt: int = _get_item_count(item_id)
			var card_data := _create_slot_panel(Vector2(95, 86), false, -1)
			var card := card_data["panel"] as DragSlotPanel
			var card_style: StyleBoxFlat = card_data["style"]
			card.item_id = item_id

			card.mouse_entered.connect(func():
				hovered_bag_item_id = item_id
				card_style.border_color = Color(0.4, 0.85, 1.0)
			)
			card.mouse_exited.connect(func():
				if hovered_bag_item_id == item_id:
					hovered_bag_item_id = -1
				card_style.border_color = Color(0.3, 0.35, 0.4)
			)

			var icon: ColorRect = card.find_child("Icon", true, false)
			var icon_tex: TextureRect = card.find_child("IconTex", true, false)
			if item_icons.has(item_id) and item_icons[item_id] != null:
				icon_tex.texture = item_icons[item_id]
				icon_tex.custom_minimum_size = Vector2(32, 32)
				icon_tex.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
				icon_tex.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				icon_tex.visible = true
				icon.visible = false
			else:
				icon_tex.visible = false
				icon.visible = true
				icon.color = ITEM_DEFS[item_id]["color"]

			var lbl: Label = card.find_child("Count", true, false)
			lbl.text = ITEM_DEFS[item_id]["name"] + "\n" + str(cnt)

			bag_grid.add_child(card)

	# 3. ОБНОВЛЕНИЕ СПИСКА КРАФТОВ
	if craft_list != null:
		for c in craft_list.get_children():
			craft_list.remove_child(c)
			c.queue_free()

		for idx in range(RECIPES.size()):
			var recipe: Dictionary = RECIPES[idx]
			var res_id: int = recipe["result_id"]
			var res_amt: int = recipe["result_amount"]
			var cost: Dictionary = recipe["cost"]

			if res_id == -1 or not ITEM_DEFS.has(res_id):
				continue

			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			craft_list.add_child(row)

			# Иконка результата крафта (3D-модель или цвет)
			if item_icons.has(res_id) and item_icons[res_id] != null:
				var res_tex := TextureRect.new()
				res_tex.custom_minimum_size = Vector2(32, 32)
				res_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				res_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				res_tex.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				res_tex.texture = item_icons[res_id]
				row.add_child(res_tex)
			else:
				var res_col := ColorRect.new()
				res_col.custom_minimum_size = Vector2(24, 24)
				res_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				res_col.color = ITEM_DEFS[res_id]["color"]
				row.add_child(res_col)

			var cost_parts: Array[String] = []
			for req_id in cost.keys():
				var req_def: Dictionary = ITEM_DEFS.get(req_id, {})
				var req_name: String = req_def.get("name", "???")
				cost_parts.append(req_name + " x" + str(cost[req_id]))

			var info_lbl := Label.new()
			info_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			info_lbl.add_theme_font_size_override("font_size", 12)
			info_lbl.text = ITEM_DEFS[res_id]["name"] + " (+" + str(res_amt) + ")\nЦена: " + ", ".join(cost_parts)
			row.add_child(info_lbl)

			var btn := Button.new()
			btn.text = "Создать"
			btn.custom_minimum_size = Vector2(85, 36)
			btn.disabled = not _can_craft(recipe)
			btn.pressed.connect(_craft_recipe.bind(idx))
			row.add_child(btn)

func assign_item_to_hotbar(item_id: int, target_slot: int) -> void:
	if target_slot < 0 or target_slot >= hotbar_mapping.size():
		return
	# Если этот предмет уже есть в другом слоте хотбара — меняем их местами
	var existing_idx := hotbar_mapping.find(item_id)
	if existing_idx != -1 and existing_idx != target_slot:
		hotbar_mapping[existing_idx] = hotbar_mapping[target_slot]
	hotbar_mapping[target_slot] = item_id
	refresh_ui()
	slot_changed.emit(get_active_item_id())
	
func _bake_mesh_library_icons() -> void:
	item_icons.clear()

	var vp := SubViewport.new()
	vp.size = Vector2i(128, 128)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 1.75
	cam.position = Vector3(1.5, 1.5, 1.5)
	vp.add_child(cam)
	cam.look_at(Vector3.ZERO, Vector3.UP)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45, 35, 0)
	vp.add_child(light)

	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.5, 0.5, 0.5)
	vp.add_child(env)

	var mesh_inst := MeshInstance3D.new()
	vp.add_child(mesh_inst)

	for item_id in ITEM_DEFS.keys():
		if item_id == -1:
			continue

		# 1. Проверяем, является ли предмет элементом из ElementLibrary
		var el: ElementDef = Items_db.elements_by_runtime_id.get(item_id, null)
		if el != null:
			if el.icon != null:
				item_icons[item_id] = el.icon
				continue
			elif el.mesh == null:
				# Если не заданы ни своя картинка, ни 3D-меш — генерируем плитку Менделеева
				item_icons[item_id] = await _bake_periodic_tile(el)
				continue

		# 2. Иначе рендерим 3D-модель (для блоков, мультитула, био-геля)
		var mesh: Mesh = Items_db.get_item_mesh(item_id, block_mesh_library)
		if mesh == null:
			continue

		mesh_inst.mesh = mesh
		var aabb := mesh.get_aabb()
		mesh_inst.position = -aabb.get_center()
		
		# Автомасштабирование, если сгенерированный предмет больше/меньше стандартного блока 1x1x1
		var max_dim := maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
		if max_dim > 0.001:
			var s := 1.0 / max_dim
			mesh_inst.scale = Vector3(s, s, s)
			mesh_inst.position = -aabb.get_center() * s
		else:
			mesh_inst.scale = Vector3.ONE

		await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		item_icons[item_id] = ImageTexture.create_from_image(img)

	vp.queue_free()

func _bake_periodic_tile(el: ElementDef) -> Texture2D:
	var vp := SubViewport.new()
	vp.size = Vector2i(128, 128)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)

	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var st := StyleBoxFlat.new()
	st.bg_color = Color(el.color.r * 0.22, el.color.g * 0.22, el.color.b * 0.22, 0.95)
	st.border_width_left = 6
	st.border_width_right = 6
	st.border_width_top = 6
	st.border_width_bottom = 6
	st.border_color = el.color
	st.corner_radius_top_left = 14
	st.corner_radius_top_right = 14
	st.corner_radius_bottom_left = 14
	st.corner_radius_bottom_right = 14
	panel.add_theme_stylebox_override("panel", st)
	vp.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 4)
	margin.add_theme_constant_override("margin_bottom", 8)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 0)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	margin.add_child(vbox)

	var num_lbl := Label.new()
	num_lbl.text = str(el.atomic_number) if el.atomic_number > 0 else " "
	num_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	num_lbl.add_theme_font_size_override("font_size", 22)
	num_lbl.add_theme_color_override("font_color", el.color.lightened(0.35))
	vbox.add_child(num_lbl)

	var sym_lbl := Label.new()
	sym_lbl.text = el.symbol if el.symbol != "" else el.display_name.left(2)
	sym_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sym_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sym_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sym_lbl.add_theme_font_size_override("font_size", 46)
	sym_lbl.add_theme_color_override("font_color", Color.WHITE)
	vbox.add_child(sym_lbl)

	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	var tex := ImageTexture.create_from_image(img)
	vp.queue_free()
	return tex

func get_save_data() -> Dictionary:
	var saved_items: Dictionary = {}
	for item_id in items.keys():
		saved_items[String(item_id)] = items[item_id]

	var saved_hotbar: Array[String] = []
	for runtime_id in hotbar_mapping:
		if runtime_id == -1:
			saved_hotbar.append("")
		else:
			saved_hotbar.append(String(_to_stable_item_id(runtime_id)))

	return {
		"items": saved_items,
		"hotbar": saved_hotbar,
		"selected_hotbar_slot": selected_hotbar_slot
	}


func load_save_data(data: Dictionary) -> void:
	items.clear()

	var saved_items: Dictionary = data.get("items", {})
	for item_id in saved_items:
		var stable_id := StringName(item_id)
		var amount: int = int(saved_items[item_id])
		if amount > 0:
			items[stable_id] = amount

	hotbar_mapping.clear()
	var saved_hotbar: Array = data.get("hotbar", [])

	for stable_id in saved_hotbar:
		if stable_id == "":
			hotbar_mapping.append(-1)
		else:
			hotbar_mapping.append(Items_db.get_runtime_id(StringName(stable_id)))

	while hotbar_mapping.size() < 9:
		hotbar_mapping.append(-1)

	if hotbar_mapping.size() > 9:
		hotbar_mapping.resize(9)

	selected_hotbar_slot = clampi(
		int(data.get("selected_hotbar_slot", 0)),
		0,
		8
	)

	refresh_ui()
	slot_changed.emit(get_active_item_id())
