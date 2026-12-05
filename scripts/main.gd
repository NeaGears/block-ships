extends Node3D

# --- Ссылки на узлы ---
@onready var grid_map: GridMap = $GridMap
@onready var player: CharacterBody3D = $Player
@onready var build_ray: RayCast3D = $Player/Head/BuildRay
@onready var config_panel: Panel = $GameHUD/ConfigPanel
@onready var ghost_block: MeshInstance3D = $GhostBlock
@onready var inventory_ui = $InventoryUI
var multitool: MultitoolBehavior
var multitool_instance: ItemInstance
@onready var space_director: SpaceDirector = get_node_or_null("SpaceDirector")
var ship_assembler := ShipAssembler.new()
var is_tool_mode: bool = false
const MiningRingScript = preload("res://scripts/mining_ring.gd")
var mining_ring: Control
# --- Настройки ---
@export var ship_scene: PackedScene
var current_block_index: int = GridMap.INVALID_CELL_ITEM
var current_block_id: StringName = &""
var current_rotation: int = 0
var is_idle_mode: bool = false
# --- Режим настройки и пилотирования ---
var is_config_mode: bool = false
var has_selected_engine: bool = false
var selected_engine_pos: Vector3i = Vector3i.ZERO
var engine_groups: Dictionary = {}
var piloted_ship: RigidBody3D = null
var cockpit_look_angles: Vector2 = Vector2.ZERO
var selected_engine_grid: Node3D = null
const MOUSE_SENSITIVITY := 0.003
var status_timer: float = 0.0
var game_hud: GameHUD = null
var _ghost_overlay_mat: StandardMaterial3D
var _debug_teleport_layer: CanvasLayer
var _debug_teleport_input: LineEdit
var _last_ghost_block_id: StringName = &""



func _update_ghost_block_visual(block_id: StringName) -> void:
	if ghost_block == null or grid_map == null or grid_map.mesh_library == null:
		return

	if block_id == &"":
		ghost_block.visible = false
		ghost_block.mesh = null
		ghost_block.material_overlay = null
		_last_ghost_block_id = &""
		return

	var mesh_index := Items_db.items_registry.get_mesh_index(block_id)
	if mesh_index < 0:
		ghost_block.visible = false
		return

	if _last_ghost_block_id != block_id:
		var item_mesh := grid_map.mesh_library.get_item_mesh(mesh_index)
		if item_mesh != null:
			ghost_block.mesh = item_mesh
			ghost_block.material_override = null
			_last_ghost_block_id = block_id
		else:
			ghost_block.visible = false
			ghost_block.mesh = null
			_last_ghost_block_id = &""
			return

	_update_ghost_overlay_color(block_id)

func _update_ghost_overlay_color(block_id: StringName) -> void:
	if ghost_block == null or block_id == &"" or inventory_ui == null:
		return

	if _ghost_overlay_mat == null:
		_ghost_overlay_mat = StandardMaterial3D.new()
		_ghost_overlay_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ghost_overlay_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ghost_overlay_mat.cull_mode = BaseMaterial3D.CULL_BACK

	if inventory_ui.has_item(block_id, 1):
		_ghost_overlay_mat.albedo_color = Color(0.2, 0.85, 1.0, 0.32)
	else:
		_ghost_overlay_mat.albedo_color = Color(1.0, 0.25, 0.25, 0.42)

	ghost_block.material_overlay = _ghost_overlay_mat

const LARGE_SHIP_WARNING_BLOCK_COUNT := 1000
var _launch_warning_dialog: ConfirmationDialog
var _pending_launch_source: Node3D
var _pending_launch_cell: Vector3i
var _player_process_mode_before_launch_warning: int = Node.PROCESS_MODE_INHERIT
var _mouse_mode_before_launch_warning: int = Input.MOUSE_MODE_CAPTURED

func _launch_ship() -> void:
	build_ray.force_raycast_update()
	if not build_ray.is_colliding():
		print("Наведите прицел на блок кокпита!")
		return

	var source := build_ray.get_collider() as Node3D
	if not (source is GridMap) and not (source is VoxelAsteroid):
		print("Наведите прицел на блок кокпита!")
		return

	var hit_pos: Vector3 = build_ray.get_collision_point()
	var hit_normal: Vector3 = build_ray.get_collision_normal()
	var local_pos := source.to_local(hit_pos - hit_normal * 0.1)
	var target_cell: Vector3i
	var item_id: StringName

	if source is GridMap:
		var target_grid := source as GridMap
		target_cell = target_grid.local_to_map(local_pos)
		var mesh_idx := target_grid.get_cell_item(target_cell)
		if mesh_idx == GridMap.INVALID_CELL_ITEM:
			return
		item_id = Items_db.items_registry.get_item_id_for_mesh_index(mesh_idx)
	else:
		var asteroid := source as VoxelAsteroid
		target_cell = asteroid.local_to_map(local_pos)
		item_id = asteroid.get_cell_item_id(target_cell)

	if item_id != &"base:cockpit":
		print("Сборка возможна только при наведении на блок кокпита!")
		return

	var block_count := _get_structure_block_count(source)
	if block_count >= LARGE_SHIP_WARNING_BLOCK_COUNT:
		_pending_launch_source = source
		_pending_launch_cell = target_cell
		_show_large_ship_warning(block_count)
		return

	_assemble_ship_from_source(source, target_cell)


func _get_structure_block_count(source: Node3D) -> int:
	if source is VoxelAsteroid:
		return (source as VoxelAsteroid).get_used_cells().size()
	if source is GridMap:
		return (source as GridMap).get_used_cells().size()
	return 0


func _show_large_ship_warning(block_count: int) -> void:
	if _launch_warning_dialog == null:
		_launch_warning_dialog = ConfirmationDialog.new()
		_launch_warning_dialog.title = "Большой корабль"
		_launch_warning_dialog.ok_button_text = "Запустить"
		_launch_warning_dialog.cancel_button_text = "Отмена"
		_launch_warning_dialog.confirmed.connect(_on_large_ship_launch_confirmed)
		_launch_warning_dialog.canceled.connect(_on_large_ship_launch_cancelled)
		_launch_warning_dialog.close_requested.connect(_on_large_ship_launch_cancelled)
		_launch_warning_dialog.min_size = Vector2i(560, 220)
		add_child(_launch_warning_dialog)

	_launch_warning_dialog.dialog_text = "Конструкция содержит %d блоков.\\n\\nСборка и запуск такого корабля могут вызвать сильное падение производительности, зависание игры или нестабильную работу.\\n\\nПродолжить?" % block_count

	# Пока окно открыто, игрок не двигается и не получает клавиатурный ввод.
	if player != null:
		_player_process_mode_before_launch_warning = player.process_mode
		player.process_mode = Node.PROCESS_MODE_DISABLED
	_mouse_mode_before_launch_warning = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_launch_warning_dialog.popup_centered(Vector2i(560, 220))


func _restore_input_after_launch_warning() -> void:
	if player != null and is_instance_valid(player):
		player.process_mode = _player_process_mode_before_launch_warning
	Input.mouse_mode = _mouse_mode_before_launch_warning


func _on_large_ship_launch_confirmed() -> void:
	var source := _pending_launch_source
	var cell := _pending_launch_cell
	_pending_launch_source = null
	_restore_input_after_launch_warning()
	if not is_instance_valid(source):
		return
	_assemble_ship_from_source(source, cell)


func _on_large_ship_launch_cancelled() -> void:
	_pending_launch_source = null
	_restore_input_after_launch_warning()


func _assemble_ship_from_source(source: Node3D, target_cell: Vector3i) -> void:
	if not is_instance_valid(source):
		return
	var ship := ship_assembler.assemble(
		source,
		target_cell,
		ship_scene,
		get_parent(),
		grid_map
	)
	if ship != null:
		_enter_ship(ship)

func _attach_ghost_wireframe(parent_ghost: MeshInstance3D, cell_size: Vector3) -> void:
	if parent_ghost.has_node("WireframeBox"):
		return

	var im := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.4, 0.95, 1.0, 0.9)

	var h := cell_size * 0.505
	var corners: Array[Vector3] = [
		Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z),
		Vector3(h.x, -h.y, h.z),   Vector3(-h.x, -h.y, h.z),
		Vector3(-h.x, h.y, -h.z),  Vector3(h.x, h.y, -h.z),
		Vector3(h.x, h.y, h.z),    Vector3(-h.x, h.y, h.z)
	]
	var edges: Array[int] = [
		0, 1,  1, 2,  2, 3,  3, 0,
		4, 5,  5, 6,  6, 7,  7, 4,
		0, 4,  1, 5,  2, 6,  3, 7
	]

	im.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	for i in range(0, edges.size(), 2):
		im.surface_add_vertex(corners[edges[i]])
		im.surface_add_vertex(corners[edges[i + 1]])
	im.surface_end()

	var wf := MeshInstance3D.new()
	wf.name = "WireframeBox"
	wf.mesh = im
	parent_ghost.add_child(wf)
	
func _create_debug_teleport_ui() -> void:
	if _debug_teleport_layer != null:
		return

	_debug_teleport_layer = CanvasLayer.new()
	_debug_teleport_layer.layer = 100
	add_child(_debug_teleport_layer)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-220.0, -65.0)
	panel.size = Vector2(440.0, 130.0)
	_debug_teleport_layer.add_child(panel)

	var layout := VBoxContainer.new()
	panel.add_child(layout)

	var title := Label.new()
	title.text = "DEBUG TELEPORT — мировые координаты"
	layout.add_child(title)

	_debug_teleport_input = LineEdit.new()
	_debug_teleport_input.placeholder_text = "Например: 1200, 0, -850"
	_debug_teleport_input.text_submitted.connect(_on_debug_teleport_submitted)
	layout.add_child(_debug_teleport_input)

	var hint := Label.new()
	hint.text = "Введи X, Y, Z через запятую или пробел. Enter — перейти, Esc — закрыть."
	layout.add_child(hint)

	_debug_teleport_layer.visible = false


func _toggle_debug_teleport() -> void:
	if _debug_teleport_layer == null:
		_create_debug_teleport_ui()

	_debug_teleport_layer.visible = not _debug_teleport_layer.visible
	var asteroid_field := get_tree().get_first_node_in_group("asteroid_field")
	if asteroid_field != null and asteroid_field.has_method("print_loaded_asteroid_coordinates"):
		asteroid_field.print_loaded_asteroid_coordinates()
	if _debug_teleport_layer.visible:
		_debug_teleport_input.clear()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_debug_teleport_input.grab_focus()
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_debug_teleport_submitted(value: String) -> void:
	var parts := value.replace(",", " ").split(" ", false)
	if parts.size() != 3:
		push_warning("Для телепорта введи ровно три координаты: X, Y, Z.")
		return

	for part in parts:
		if not part.is_valid_float():
			push_warning("Некорректная координата: " + part)
			return

	var destination := Vector3(
		parts[0].to_float(),
		parts[1].to_float(),
		parts[2].to_float()
	)

	var target: Node3D
	if is_instance_valid(piloted_ship):
		target = piloted_ship as Node3D
	else:
		target = player

	if target == null or not is_instance_valid(target):
		push_warning("Не найден объект для телепортации.")
		return

	if target is CharacterBody3D:
		(target as CharacterBody3D).velocity = Vector3.ZERO
	elif target is RigidBody3D:
		var body := target as RigidBody3D
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		body.sleeping = false

	target.global_position = destination

	var asteroid_field := get_tree().get_first_node_in_group("asteroid_field")
	if asteroid_field != null and asteroid_field.has_method("refresh_sectors"):
		asteroid_field.refresh_sectors()

	print("[DEBUG TELEPORT] Перемещение в координаты: ", destination)

	_debug_teleport_layer.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _ready() -> void:
	
	if not Items_db.initialize(grid_map.mesh_library):
		return
			
	add_child(LoadingScreen.new())
	add_child(HelpUI.new())
		
	
	if inventory_ui != null:
		inventory_ui.slot_changed.connect(_on_hotbar_slot_changed)
	
	_on_hotbar_slot_changed(inventory_ui.get_active_item_id())
	
	# Инициализируем вынесенные UI-классы
	game_hud = GameHUD.new()
	add_child(game_hud)
	game_hud.set_mode("РЕЖИМ: СТРОИТЕЛЬСТВО [TAB — настройка]", Color(0.7, 1.0, 0.7))

	# Кольцо_progress при добыче (перенесено из удалённого _setup_hud)
	mining_ring = MiningRingScript.new()
	mining_ring.custom_minimum_size = Vector2(48, 48)
	mining_ring.set_anchors_preset(Control.PRESET_CENTER)
	mining_ring.offset_left = -24
	mining_ring.offset_top = -24
	mining_ring.offset_right = 24
	mining_ring.offset_bottom = 24
	game_hud.add_child(mining_ring)

	var power_hud_node = PowerHUD.new()
	add_child(power_hud_node)
	power_hud_node.add_to_group("power_hud")

	var capsule := StarterCapsuleBuilder.spawn_capsule(self, ship_scene, grid_map.mesh_library, Vector3.ZERO)
	if player != null:
		player.global_position = Vector3(0.0, 1.5, 0.5)
	# Сбрасываем старый материал-заглушку на ghost_block и вешаем каркасную рамку
	if ghost_block != null:
		ghost_block.material_override = null
		_attach_ghost_wireframe(ghost_block, grid_map.cell_size)
		if inventory_ui != null:
			_update_ghost_block_visual(inventory_ui.get_active_block_id())

	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	
	config_panel.size = Vector2(250, 300)
	config_panel.position = Vector2(50, 50)
	
	var vbox = VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	config_panel.add_child(vbox)
	
	var button_texts = [
		"Вперед (W)", 
		"Назад (S)", 
		"Влево (A)", 
		"Вправо (D)", 
		"Вверх (Space)", 
		"Вниз (Ctrl)", 
		"Крен влево (Q)", 
		"Крен вправо (E)"
	]
	for i in range(8):
		var btn = Button.new()
		btn.text = button_texts[i]
		btn.pressed.connect(_on_group_selected.bind(i))
		vbox.add_child(btn)
		
	config_panel.visible = false

func _on_multitool_progress_updated(ratio: float) -> void:
	if mining_ring != null:
		mining_ring.progress = ratio

func _input(event: InputEvent) -> void:
	# Во время предупреждения пропускаем только мышь, чтобы кнопки окна
	# оставались доступными, а клавиатура не управляла ни игроком, ни диалогом.
	if _launch_warning_dialog != null and _launch_warning_dialog.visible:
		if not (event is InputEventMouse):
			get_viewport().set_input_as_handled()
		return

	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F5:
			var err: Error = SaveManager.save_game(player, inventory_ui)
			if err == OK:
				print("Игра сохранена")
			else:
				push_error("Ошибка сохранения: " + error_string(err))
			get_viewport().set_input_as_handled()
			return

		if event.keycode == KEY_F9:
			var err: Error = SaveManager.load_game(player, inventory_ui)
			if err == OK:
				print("Игра загружена")
			else:
				print("Не удалось загрузить игру: " + error_string(err))
			get_viewport().set_input_as_handled()
			return
	
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F6:
		_toggle_debug_teleport()
		get_viewport().set_input_as_handled()
		return

	if _debug_teleport_layer != null and _debug_teleport_layer.visible:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			_debug_teleport_layer.visible = false
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_viewport().set_input_as_handled()
		return
	
	if ExtractorUI.is_open:
		return
	
	if HelpUI.is_open or LoadingScreen.is_loading:
		return
	
	if inventory_ui != null and inventory_ui.get("is_bag_open") == true:
		return
		
	if not is_config_mode and not is_tool_mode and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		build_ray.force_raycast_update()

		var target: Node = null
		if build_ray.is_colliding():
			target = build_ray.get_collider() as Node

		if inventory_ui.handle_active_item_input(event, player, target):
			get_viewport().set_input_as_handled()
			return
	
	# --- Вход / выход из управления кораблем и взаимодействие с блоками (F) ---
	if event.is_action_pressed(InputManager.INTERACT):
		_interact_with_target()
		return

	if piloted_ship != null:
		if event.is_action_pressed(InputManager.DISASSEMBLE_SHIP):
			_disassemble_ship()
		elif event.is_action_pressed(InputManager.NEXT_CAMERA) and piloted_ship.has_method("cycle_camera"):
			piloted_ship.cycle_camera()
		elif event.is_action_pressed(InputManager.DEBUG_SPAWN_ENEMY) and is_instance_valid(piloted_ship):
			var p := SpaceParasite.new()
			add_child(p)
			p.global_position = piloted_ship.global_position + piloted_ship.global_transform.basis.x * 3.0
		return

	# --- Переключение режима настройки (Tab) ---
	if event.is_action_pressed(InputManager.CONFIG_MODE):
		is_config_mode = !is_config_mode
		if not is_config_mode:
			_update_mode_hud()
			config_panel.visible = false
			has_selected_engine = false
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return

	# --- Поворот блока (R) ---
	if event.is_action_pressed(InputManager.BUILD_ROTATE):
		current_rotation = (current_rotation + 1) % 4
		ghost_block.rotation_degrees.y = current_rotation * 90.0
	
	# --- Режим настройки: выбор двигателя ---
	if is_config_mode:
		_update_mode_hud()
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_try_select_engine()
		return
			
	# --- Курсор (Esc) ---
	if event.is_action_pressed(&"ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	# --- Постановка блока (ЛКМ) ---
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			if not is_tool_mode and not is_idle_mode:
				_place_block()
		elif not config_panel.visible:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	
	# --- Разборка корабля (T) ---
	if event.is_action_pressed(InputManager.DISASSEMBLE_SHIP):
		_disassemble_ship()



func _process(_delta: float) -> void:
	if piloted_ship != null or is_config_mode or is_idle_mode or is_tool_mode or (inventory_ui != null and inventory_ui.is_bag_open):
		ghost_block.visible = false
		if is_tool_mode and multitool != null and piloted_ship == null:
			multitool.process_item(_delta, player, build_ray)
		return
	if status_timer > 0.0:
		status_timer -= _delta

	var active_block_id: StringName = inventory_ui.get_active_block_id() if inventory_ui != null else &""
	if active_block_id == &"":
		_update_ghost_block_visual(&"")
		return

	_update_ghost_block_visual(active_block_id)
	build_ray.force_raycast_update()

	var placement := _get_build_placement()
	var target: Node3D = placement["target"]
	var grid_pos: Vector3i = placement["cell"]
	var is_hit_surface: bool = placement["hit"]
	var local_normal: Vector3 = placement["normal"]

	var lib_item_basis := Basis.IDENTITY
	var mesh_index := Items_db.items_registry.get_mesh_index(active_block_id)
	if target is GridMap and target.mesh_library != null and mesh_index >= 0:
		lib_item_basis = target.mesh_library.get_item_mesh_transform(mesh_index).basis
	elif grid_map.mesh_library != null and mesh_index >= 0:
		lib_item_basis = grid_map.mesh_library.get_item_mesh_transform(mesh_index).basis

	var cell_basis: Basis = _calc_block_local_basis(target, active_block_id, is_hit_surface, local_normal)
	ghost_block.global_transform = Transform3D(
		target.global_transform.basis * cell_basis * lib_item_basis,
		target.to_global(target.map_to_local(grid_pos))
	)

	if inventory_ui != null:
		_update_ghost_overlay_color(active_block_id)
	ghost_block.visible = true


func _get_build_placement() -> Dictionary:
	# Поддерживаем обычные GridMap и воксельные астероиды.
	var target: Node3D = grid_map
	var hit := false
	var local_normal := Vector3.UP
	var cell: Vector3i

	var collider: Object = build_ray.get_collider() if build_ray.is_colliding() else null
	if collider is GridMap or collider is VoxelAsteroid:
		target = collider as Node3D
		hit = true
		var hit_pos: Vector3 = build_ray.get_collision_point()
		var hit_normal: Vector3 = build_ray.get_collision_normal()
		local_normal = (target.global_transform.basis.inverse() * hit_normal).normalized()
		local_normal = _snap_to_nearest_axis(local_normal)
		var inside_surface := hit_pos - hit_normal * 0.05
		var occupied_cell: Vector3i = target.local_to_map(target.to_local(inside_surface))
		cell = occupied_cell + Vector3i(local_normal)
	else:
		var target_world: Vector3 = build_ray.global_position + (-build_ray.global_transform.basis.z) * abs(build_ray.target_position.z)
		cell = target.local_to_map(target.to_local(target_world))

	return {
		"target": target,
		"cell": cell,
		"hit": hit,
		"normal": local_normal
	}

func _try_select_engine() -> void:
	build_ray.force_raycast_update()
	if not build_ray.is_colliding():
		return

	var target := build_ray.get_collider() as Node3D
	if not (target is GridMap) and not (target is VoxelAsteroid):
		return

	var hit_pos: Vector3 = build_ray.get_collision_point()
	var hit_normal: Vector3 = build_ray.get_collision_normal()
	var hit_world := hit_pos - hit_normal * 0.1
	var local_hit := target.to_local(hit_world)
	var grid_pos: Vector3i
	if target is GridMap:
		grid_pos = (target as GridMap).local_to_map(local_hit)
	else:
		grid_pos = (target as VoxelAsteroid).local_to_map(local_hit)

	var item_id: StringName = &""
	if target is GridMap:
		var mesh_idx := (target as GridMap).get_cell_item(grid_pos)
		if mesh_idx != GridMap.INVALID_CELL_ITEM:
			item_id = Items_db.items_registry.get_item_id_for_mesh_index(mesh_idx)
	else:
		item_id = (target as VoxelAsteroid).get_cell_item_id(grid_pos)

	if item_id == &"base:engine":
		selected_engine_grid = target
		selected_engine_pos = grid_pos
		has_selected_engine = true
		config_panel.visible = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _on_group_selected(group_idx: int) -> void:
	if has_selected_engine and is_instance_valid(selected_engine_grid):
		if selected_engine_grid is VoxelAsteroid:
			(selected_engine_grid as VoxelAsteroid).set_engine_group(selected_engine_pos, group_idx)
		else:
			var groups := _get_grid_engine_groups(selected_engine_grid)
			groups[selected_engine_pos] = group_idx

		config_panel.visible = false
		has_selected_engine = false
		selected_engine_grid = null
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED



func _interact_with_target() -> void:
	if piloted_ship != null:
		_exit_ship()
		return

	build_ray.force_raycast_update()
	if not build_ray.is_colliding():
		return

	var collider := build_ray.get_collider()
	if collider != null and collider.has_method("interact_at"):
		var hit_point: Vector3 = build_ray.get_collision_point()
		var hit_normal: Vector3 = build_ray.get_collision_normal()
		if not collider.interact_at(hit_point, hit_normal, self):
			show_message("Наведите прицел на интерактивный блок (кокпит, шлюз, экстрактор)", 2.0)
			

func _enter_ship(ship: RigidBody3D) -> void:
	piloted_ship = ship
	piloted_ship.sleeping = false
	piloted_ship.set_drill_inventory(inventory_ui)
	piloted_ship.set_piloted(true)

	player.process_mode = Node.PROCESS_MODE_DISABLED
	player.visible = false
	_update_mode_hud()
	print("Вы сели в кабину (F — выйти).")

func _restore_player_collision_mask() -> void:
	await get_tree().create_timer(0.3).timeout
	if is_instance_valid(player):
		player.collision_mask = 1

func _exit_ship() -> void:
	EMSound.is_in_cockpit = false
	EMSound.engine_load = 0.0
	if piloted_ship == null:
		return
		
	var ship_ref: RigidBody3D = piloted_ship
	piloted_ship.set_piloted(false)
	piloted_ship = null
	
	# Ищем ближайшую свободную точку снаружи обшивки корабля
	var safe_world_pos: Vector3 = ship_ref.find_safe_exit_position(grid_map.cell_size)
	
	player.process_mode = Node.PROCESS_MODE_INHERIT
	player.set_physics_process(true)
	player.set_process_unhandled_input(true)
	
	player.global_position = safe_world_pos
	player.global_transform.basis = ship_ref.global_transform.basis.orthonormalized()
	player.velocity = ship_ref.linear_velocity
	player.visible = true
	
	if player.head != null:
		player.head.current = true
		
	# Кратковременная защита от столкновения на случай касания обшивки
	player.collision_mask = 0
	_restore_player_collision_mask()
	_update_mode_hud()
	print("Вы покинули кабину.")

func _update_ship_drills() -> void:
	if not is_instance_valid(piloted_ship):
		return

	piloted_ship.drills_enabled = (
		not HelpUI.is_open
		and not LoadingScreen.is_loading
		and not inventory_ui.is_bag_open
		and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	)
	piloted_ship.drill_inventory = inventory_ui

func _disassemble_ship() -> void:
	var target_ship: RigidBody3D = piloted_ship

	if target_ship == null:
		build_ray.force_raycast_update()

		if build_ray.is_colliding():
			var collider = build_ray.get_collider()

			if collider is RigidBody3D and collider.is_in_group("ships"):
				target_ship = collider

	if target_ship == null:
		print("Наведите прицел на корабль (или сядьте в него), чтобы разобрать!")
		return

	if piloted_ship == target_ship:
		_exit_ship()

	ship_assembler.disassemble(target_ship, grid_map, engine_groups)



func align_to_normal(hit_normal: Vector3) -> Basis:
	var n := hit_normal.round()
	var thrust_dir := -n
	if abs(n.y) > 0.9:
		return Basis.looking_at(thrust_dir, Vector3.FORWARD)
	else:
		return Basis.looking_at(thrust_dir, Vector3.UP)


	
func _get_grid_engine_groups(grid) -> Dictionary:
	if grid is VoxelAsteroid:
		return (grid as VoxelAsteroid).engine_groups

	if not (grid is GridMap):
		return {}

	if not grid.has_meta("engine_groups"):
		grid.set_meta("engine_groups", {})
	return grid.get_meta("engine_groups")


func show_message(text: String, duration: float = 3.0) -> void:
	print(text)
	if game_hud != null:
		game_hud.show_message(text, Color(0.95, 0.95, 0.95), duration)
	status_timer = duration

func _update_mode_hud() -> void:
	if game_hud == null:
		return
	if piloted_ship != null:
		game_hud.set_mode("РЕЖИМ: ПИЛОТИРОВАНИЕ (F — выйти, T — разобрать)", Color(0.4, 0.9, 1.0))
	elif is_config_mode:
		game_hud.set_mode("РЕЖИМ: НАСТРОЙКА ДВИГАТЕЛЕЙ (ЛКМ по двигателю, TAB — выход)", Color(1.0, 0.7, 0.2))
	elif is_tool_mode:
		game_hud.set_mode("РЕЖИМ: МУЛЬТИТУЛ (Зажмите ЛКМ — добыча / демонтаж)", Color(0.2, 0.95, 0.55))
	elif is_idle_mode:
		game_hud.set_mode("РЕЖИМ: IDLE (F — кокпит/шлюз, 1 — мультитул, 2–6 — стройка)", Color(0.8, 0.85, 0.9))
	else:
		game_hud.set_mode("РЕЖИМ: СТРОИТЕЛЬСТВО (ЛКМ — поставить, R — поворот, F — интеракция)", Color(0.7, 1.0, 0.7))
		
func _on_hotbar_slot_changed(active_id: StringName) -> void:
	is_tool_mode = (active_id == Items_db.MULTITOOL_ID)
	is_idle_mode = (active_id == &"")

	if is_tool_mode:
		multitool_instance = inventory_ui.get_item_instance_by_id(active_id)

		if multitool_instance != null:
			multitool = multitool_instance.behavior as MultitoolBehavior

		if multitool != null:
			if not multitool.block_mined.is_connected(_on_block_mined_by_tool):
				multitool.block_mined.connect(_on_block_mined_by_tool)

			if not multitool.progress_updated.is_connected(_on_multitool_progress_updated):
				multitool.progress_updated.connect(_on_multitool_progress_updated)
		
			multitool.equip(player)
		print("MULTITOOL INSTANCE: ", multitool_instance)
		print("MULTITOOL BEHAVIOR: ", multitool_instance.behavior if multitool_instance != null else null)
	else:
		if multitool != null:
			multitool.unequip()

	if not is_tool_mode and not is_idle_mode:
		current_block_id = active_id
		current_block_index = Items_db.items_registry.get_mesh_index(active_id)

	if inventory_ui != null:
		_update_ghost_block_visual(inventory_ui.get_active_block_id())

	_update_mode_hud()
	
	
func _on_block_mined_by_tool(target_grid: Node, cell: Vector3i, item_id: StringName) -> void:
	if item_id == &"":
		return

	var noise_credits := 6.0 if item_id in [&"base:iron", &"base:cooper"] else 2.0
	var mined := false

	if target_grid is GridMap:
		# MeshLibrary index нужен только на границе GridMap API.
		var mesh_index := Items_db.items_registry.get_mesh_index(item_id)
		if mesh_index == GridMap.INVALID_CELL_ITEM:
			return

		mined = MiningService.mine_grid_cell(
			target_grid,
			cell,
			mesh_index,
			inventory_ui,
			space_director,
			grid_map,
			noise_credits
		)

	elif target_grid is VoxelAsteroid:
		mined = _mine_voxel_asteroid(target_grid, cell, item_id, noise_credits)

	if mined:
		EMSound.play_block_place()


func _mine_voxel_asteroid(
	target: VoxelAsteroid,
	cell: Vector3i,
	item_id: StringName,
	noise_credits: float
) -> bool:
	if not is_instance_valid(target):
		return false

	if item_id == &"" or target.get_cell_item_id(cell) != item_id:
		return false

	target.set_cell_item_id(cell, &"")

	if inventory_ui != null:
		inventory_ui.add_item(item_id, 1)

	if space_director != null and space_director.has_method("add_threat_credits"):
		space_director.add_threat_credits(noise_credits)

	return true


		
func _get_player_facing_basis(target_grid: Node3D) -> Basis:
	var grid_inv: Basis = target_grid.global_transform.basis.inverse()

	# 1. Находим ближайшую из 6 осей сетки для взгляда игрока (-Z)
	var cam_forward_local: Vector3 = (grid_inv * -build_ray.global_transform.basis.z).normalized()
	var snap_forward: Vector3 = _snap_to_nearest_axis(cam_forward_local)

	# 2. Находим ближайшую ось сетки для «верха» игрока (+Y), чтобы пол блока совпадал с твоим полом
	var cam_up_local: Vector3 = (grid_inv * build_ray.global_transform.basis.y).normalized()
	var ortho_up: Vector3 = cam_up_local - snap_forward * cam_up_local.dot(snap_forward)
	var snap_up: Vector3
	if ortho_up.length_squared() > 0.001:
		snap_up = _snap_to_nearest_axis(ortho_up.normalized())
	else:
		snap_up = Vector3.UP if absf(snap_forward.y) < 0.9 else Vector3.FORWARD

	# 3. Базовый поворот по 3D-положению игрока + твои 90° шаги на клавишу R
	var auto_basis := Basis.looking_at(snap_forward, snap_up).orthonormalized()
	var manual_yaw := Basis(Vector3.UP, deg_to_rad(current_rotation * 90.0))
	return (auto_basis * manual_yaw).orthonormalized()

func _snap_to_nearest_axis(v: Vector3) -> Vector3:
	var ax := absf(v.x)
	var ay := absf(v.y)
	var az := absf(v.z)
	if ax >= ay and ax >= az:
		return Vector3(signf(v.x), 0.0, 0.0)
	elif ay >= ax and ay >= az:
		return Vector3(0.0, signf(v.y), 0.0)
	else:
		return Vector3(0.0, 0.0, signf(v.z))


func _calc_block_local_basis(target_grid: Node3D, block_id: StringName, is_hit_surface: bool, local_normal: Vector3) -> Basis:
	if block_id == &"base:engine" and is_hit_surface:
		return align_to_normal(local_normal).orthonormalized()
	return _get_player_facing_basis(target_grid)
	
	
	
func _place_block() -> void:
	if is_idle_mode or inventory_ui == null:
		return

	var active_id: StringName = inventory_ui.get_active_block_id()
	if active_id == &"" or not inventory_ui.has_item(active_id, 1):
		return

	var mesh_index := Items_db.items_registry.get_mesh_index(active_id)
	if mesh_index < 0:
		return
	current_block_id = active_id
	current_block_index = mesh_index

	build_ray.force_raycast_update()
	var placement := _get_build_placement()
	var target: Node3D = placement["target"]
	var new_grid_pos: Vector3i = placement["cell"]
	var is_hit_surface: bool = placement["hit"]
	var local_normal: Vector3 = placement["normal"]

	# Не разрешаем затереть существующую клетку.
	if target is VoxelAsteroid:
		if target.get_cell_item_id(new_grid_pos) != &"":
			return
	elif target is GridMap:
		if target.get_cell_item(new_grid_pos) != GridMap.INVALID_CELL_ITEM:
			return

	var cell_basis: Basis = _calc_block_local_basis(target, current_block_id, is_hit_surface, local_normal)

	if target is GridMap:
		var orientation_idx: int = target.get_orthogonal_index_from_basis(cell_basis)
		target.set_cell_item(new_grid_pos, current_block_index, orientation_idx)
	else:
		# Астероид хранит ориентацию клетки отдельно от геометрии чанка.
		(target as VoxelAsteroid).set_cell_item(new_grid_pos, current_block_index, cell_basis)

	# Назначаем двигателю группу по умолчанию до создания его поведения.
	# Для астероида это также гарантирует, что ThrusterInstance сразу получит группу.
	if current_block_id == &"base:engine":
		var groups := _get_grid_engine_groups(target)
		groups[new_grid_pos] = 0

	if target.has_method("sync_cell_behavior"):
		target.sync_cell_behavior(new_grid_pos)

	inventory_ui.consume_item(current_block_id, 1)

