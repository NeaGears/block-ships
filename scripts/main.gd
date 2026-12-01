extends Node3D

# --- Ссылки на узлы ---
@onready var grid_map: GridMap = $GridMap
@onready var player: CharacterBody3D = $Player
@onready var build_ray: RayCast3D = $Player/Head/BuildRay
@onready var config_panel: Panel = $GameHUD/ConfigPanel
@onready var ghost_block: MeshInstance3D = $GhostBlock
@onready var inventory_ui = $InventoryUI
@onready var multitool = $Player/Head/Multitool
@onready var space_director: SpaceDirector = get_node_or_null("SpaceDirector")
var is_tool_mode: bool = false
const MiningRingScript = preload("res://scripts/mining_ring.gd")
var mining_ring: Control
# --- Настройки ---
@export var ship_scene: PackedScene
var current_block_index: int = 0
var current_rotation: int = 0
var inventory: Dictionary = {
	0: 0, # Структурный блок
	1: 0, # Двигатель
	2: 0, # Кокпит
	3: 0, # Порода астероида
	4: 0  # Железо
}
var is_idle_mode: bool = false
# --- Режим настройки и пилотирования ---
var is_config_mode: bool = false
var has_selected_engine: bool = false
var selected_engine_pos: Vector3i = Vector3i.ZERO
var engine_groups: Dictionary = {}
var piloted_ship: RigidBody3D = null
var cockpit_look_angles: Vector2 = Vector2.ZERO
var selected_engine_grid: GridMap = null
const MOUSE_SENSITIVITY := 0.003
var mode_label: Label
var status_label: Label
var status_timer: float = 0.0
var _ghost_overlay_mat: StandardMaterial3D
var _last_ghost_block_id: int = -999



func _update_ghost_block_visual(block_id: int) -> void:
	if ghost_block == null or grid_map == null or grid_map.mesh_library == null:
		return

	if block_id < 0:
		ghost_block.visible = false
		ghost_block.mesh = null
		ghost_block.material_overlay = null
		_last_ghost_block_id = -999
		return

	if _last_ghost_block_id != block_id:
		var item_mesh := grid_map.mesh_library.get_item_mesh(block_id)
		if item_mesh != null:
			ghost_block.mesh = item_mesh
			ghost_block.material_override = null
			_last_ghost_block_id = block_id
		else:
			ghost_block.visible = false
			ghost_block.mesh = null
			_last_ghost_block_id = -999
			return

	_update_ghost_overlay_color(block_id)

func _update_ghost_overlay_color(block_id: int) -> void:
	if ghost_block == null or block_id < 0 or inventory_ui == null:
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
	
func _ready() -> void:
	
	if not Items_db.initialize(grid_map.mesh_library):
		return
	add_child(LoadingScreen.new())
	add_child(HelpUI.new())
	if multitool != null:
		multitool.block_mined.connect(_on_block_mined_by_tool)
		multitool.progress_updated.connect(func(ratio: float):
			if mining_ring != null:
				mining_ring.progress = ratio
		)
		
	
	if inventory_ui != null:
		inventory_ui.slot_changed.connect(_on_hotbar_slot_changed)
	
	_setup_hud()
	_update_mode_hud()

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

func _input(event: InputEvent) -> void:
	
	if ExtractorUI.is_open:
		return
	
	if HelpUI.is_open or LoadingScreen.is_loading:
		return
	
	if inventory_ui != null and inventory_ui.get("is_bag_open") == true:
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
	
	# --- Запуск корабля (Enter) ---
	if event.is_action_pressed(InputManager.LAUNCH_SHIP):
		_launch_ship()
		
	# --- Разборка корабля (T) ---
	if event.is_action_pressed(InputManager.DISASSEMBLE_SHIP):
		_disassemble_ship()



func _process(_delta: float) -> void:
	if _delta > 0.03:
		var nodes := get_tree().get_node_count()
		var phys_3d := Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS)
		var draw_calls := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		var vram_mb := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / (1024.0 * 1024.0)
		print("ФРИЗ %.0f мс | Узлов: %d | Физ.тел: %d | DrawCalls: %d | VRAM: %.1f МБ" % [_delta * 1000.0, nodes, phys_3d, draw_calls, vram_mb])
	
	if piloted_ship != null or is_config_mode or is_idle_mode or is_tool_mode or (inventory_ui != null and inventory_ui.is_bag_open):
		ghost_block.visible = false
		if is_tool_mode and multitool != null and piloted_ship == null:
			multitool.process_tool(_delta, build_ray)
		return
	if status_timer > 0.0:
		status_timer -= _delta
	if status_timer <= 0.0 and status_label != null:
		status_label.text = ""
	
	if piloted_ship != null or is_config_mode:
		ghost_block.visible = false
		return
		
	build_ray.force_raycast_update()
	# Проверяем, выбран ли вообще устанавливаемый блок (get_active_block_id вернёт -1 для руды, пустого слота и т.д.)
	var active_block_id: int = inventory_ui.get_active_block_id() if inventory_ui != null else -1
	if active_block_id < 0:
		_update_ghost_block_visual(-1)
		return

	_update_ghost_block_visual(active_block_id)
	build_ray.force_raycast_update()
	
	var target_grid: GridMap = grid_map
	var grid_pos: Vector3i
	var is_hit_surface: bool = false
	var local_normal: Vector3 = Vector3.UP

	if build_ray.is_colliding() and build_ray.get_collider() is GridMap:
		target_grid = build_ray.get_collider()
		is_hit_surface = true
		var hit_pos: Vector3 = build_ray.get_collision_point()
		var hit_normal: Vector3 = build_ray.get_collision_normal()
		
		local_normal = (target_grid.global_transform.basis.inverse() * hit_normal).round()
		var hit_world: Vector3 = hit_pos - hit_normal * 0.1
		var hit_grid: Vector3i = target_grid.local_to_map(target_grid.to_local(hit_world))
		grid_pos = hit_grid + Vector3i(local_normal)
	else:
		var target_world: Vector3 = build_ray.global_position + (-build_ray.global_transform.basis.z) * abs(build_ray.target_position.z)
		grid_pos = target_grid.local_to_map(target_grid.to_local(target_world))

	var lib_item_basis := Basis.IDENTITY
	if target_grid.mesh_library != null and active_block_id >= 0:
		lib_item_basis = target_grid.mesh_library.get_item_mesh_transform(active_block_id).basis

	var cell_basis: Basis = _calc_block_local_basis(target_grid, active_block_id, is_hit_surface, local_normal)

	ghost_block.global_transform = Transform3D(
		target_grid.global_transform.basis * cell_basis * lib_item_basis,
		target_grid.to_global(target_grid.map_to_local(grid_pos))
	)

	if inventory_ui != null:
		_update_ghost_overlay_color(active_block_id)

	ghost_block.visible = true




func _remove_block() -> void:
	build_ray.force_raycast_update()
	if not build_ray.is_colliding():
		return

	var collider = build_ray.get_collider()
	if collider is GridMap:
		var target_grid: GridMap = collider
		var hit_pos = build_ray.get_collision_point()
		var hit_normal = build_ray.get_collision_normal()
		var hit_world = hit_pos - hit_normal * 0.1
		var grid_pos = target_grid.local_to_map(target_grid.to_local(hit_world))

		var item_idx = target_grid.get_cell_item(grid_pos)
		if item_idx == GridMap.INVALID_CELL_ITEM:
			return

		target_grid.set_cell_item(grid_pos, GridMap.INVALID_CELL_ITEM)
		if target_grid.has_method("sync_cell_behavior"):
			target_grid.sync_cell_behavior(grid_pos, true)

		if inventory_ui != null:
			inventory_ui.add_item(item_idx, 1)

		var groups := _get_grid_engine_groups(target_grid)
		groups.erase(grid_pos)

		if target_grid != grid_map and target_grid.get_used_cells().is_empty():
			target_grid.queue_free()



func _try_select_engine() -> void:
	build_ray.force_raycast_update()
	if build_ray.is_colliding() and build_ray.get_collider() is GridMap:
		var target_grid: GridMap = build_ray.get_collider()
		var hit_pos = build_ray.get_collision_point()
		var hit_normal = build_ray.get_collision_normal()
		var hit_world = hit_pos - hit_normal * 0.1
		var grid_pos = target_grid.local_to_map(target_grid.to_local(hit_world))
		
		if target_grid.get_cell_item(grid_pos) == Items_db.ENGINE:
			selected_engine_grid = target_grid
			selected_engine_pos = grid_pos
			has_selected_engine = true
			config_panel.visible = true
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			print("Это не двигатель.")

func _on_group_selected(group_idx: int) -> void:
	if has_selected_engine and is_instance_valid(selected_engine_grid):
		var groups := _get_grid_engine_groups(selected_engine_grid)
		groups[selected_engine_pos] = group_idx
		print("Двигатель ", selected_engine_pos, " назначен на группу ", group_idx)
		config_panel.visible = false
		has_selected_engine = false
		selected_engine_grid = null
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _launch_ship() -> void:
	build_ray.force_raycast_update()
	if not build_ray.is_colliding() or not (build_ray.get_collider() is GridMap):
		print("Наведите прицел на блок кокпита!")
		return
		
	var target_grid: GridMap = build_ray.get_collider()
	var hit_pos: Vector3 = build_ray.get_collision_point()
	var hit_normal: Vector3 = build_ray.get_collision_normal()
	var inside_block_world: Vector3 = hit_pos - hit_normal * 0.1
	var target_cell: Vector3i = target_grid.local_to_map(target_grid.to_local(inside_block_world))
	
	if target_grid.get_cell_item(target_cell) != Items_db.COCKPIT:
		print("Сборка возможна только при наведении на блок кокпита!")
		return
		
	var ship_cells: Array[Vector3i] = _collect_connected_from(target_grid, target_cell)
	if ship_cells.is_empty():
		return
		
	var ship = ship_scene.instantiate()
	get_parent().add_child(ship)
	# Корабль наследует точную позицию и наклон того астероида (или верстака), на котором построен
	ship.global_transform = target_grid.global_transform
	ship.add_to_group("ships")
	
	var grid_groups := _get_grid_engine_groups(target_grid)
	var ship_engine_data: Dictionary = {}
	for cell in ship_cells:
		if grid_groups.has(cell):
			ship_engine_data[cell] = grid_groups[cell]
		

			
	ship.engine_groups_data = ship_engine_data
	var ship_behavior_data: Dictionary = {}
	var grid_behaviors = target_grid.get("behaviors_by_cell")
	if grid_behaviors is Dictionary:
		for cell in ship_cells:
			if grid_behaviors.has(cell):
				var b_inst = grid_behaviors[cell]
				if is_instance_valid(b_inst) and b_inst.has_method("serialize_state"):
					ship_behavior_data[cell] = b_inst.serialize_state()

	ship.engine_groups_data = ship_engine_data
	ship.saved_behaviors_data = ship_behavior_data
	ship.setup(target_grid, ship_cells)
	
	# Удаляем собранные клетки из исходного GridMap
	for cell in ship_cells:
		target_grid.set_cell_item(cell, GridMap.INVALID_CELL_ITEM)
		if target_grid.has_method("sync_cell_behavior"):
			target_grid.sync_cell_behavior(cell, false)
		grid_groups.erase(cell)
		
	# Если это был астероид и мы угнали его целиком — удаляем пустой узел астероида
	if target_grid != grid_map and target_grid.get_used_cells().is_empty():
		target_grid.queue_free()
	
	
	
	print("Корабль/астероид запущен! Блоков: ", ship_cells.size())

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
	piloted_ship.set_piloted(true)
	
	player.process_mode = Node.PROCESS_MODE_DISABLED
	player.visible = false
	_update_mode_hud()
	print("Вы сели в кабину (F — выйти).")

func _exit_ship() -> void:
	EMSound.is_in_cockpit = false
	EMSound.engine_load = 0.0
	if piloted_ship == null:
		return
		
	var ship_ref: RigidBody3D = piloted_ship
	piloted_ship.set_piloted(false)
	piloted_ship = null
	
	# Ищем ближайшую свободную точку снаружи обшивки корабля
	var safe_world_pos: Vector3 = _find_safe_exit_position(ship_ref)
	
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
	get_tree().create_timer(0.3).timeout.connect(func():
		if is_instance_valid(player):
			player.collision_mask = 1
	)
	_update_mode_hud()
	print("Вы покинули кабину.")

# Поиск свободной клетки снаружи корпуса корабля от кокпита
# Поиск ближайшей пустой клетки прямо рядом с кокпитом (внутри отсека или сразу за ним)
func _find_safe_exit_position(ship: RigidBody3D) -> Vector3:
	var occupied_cells: Dictionary = {}
	var cockpit_cell := Vector3i.ZERO
	
	for data in ship.block_data:
		var c: Vector3i = data["cell"]
		occupied_cells[c] = true
		if data["index"] == 2:
			cockpit_cell = c

	# Приоритет точек прямо вокруг кокпита на том же уровне (мостик/отсек):
	# сначала позади кокпита, затем слева, справа, по диагоналям сзади, спереди и сверху
	var local_candidates: Array[Vector3i] = [
		Vector3i(0, 0, 1),   # Сзади от кокпита
		Vector3i(-1, 0, 0),  # Слева
		Vector3i(1, 0, 0),   # Справа
		Vector3i(-1, 0, 1),  # Сзади-слева
		Vector3i(1, 0, 1),   # Сзади-справа
		Vector3i(0, 0, -1),  # Спереди
		Vector3i(-1, 0, -1), # Спереди-слева
		Vector3i(1, 0, -1),  # Спереди-справа
		Vector3i(0, 1, 0),   # Прямо над кокпитом (если крыши нет)
		Vector3i(0, 1, 1),   # Над кокпитом сзади
		Vector3i(0, -1, 0)   # Под кокпитом
	]

	var cell_size: Vector3 = grid_map.cell_size

	# 1. Проверяем ближайшие клетки в радиусе 1 блока от кокпита
	for offset in local_candidates:
		var test_cell: Vector3i = cockpit_cell + offset
		if not occupied_cells.has(test_cell):
			# Проверяем, хватает ли высоты (если коллайдер игрока выше 1 блока, проверяем клетку над головой)
			var head_cell: Vector3i = test_cell + Vector3i(0, 1, 0)
			if not occupied_cells.has(head_cell):
				# Центрируем игрока ровно в пустой ячейке
				var local_pos: Vector3 = (Vector3(test_cell) + Vector3(0.5, 0.5, 0.5)) * cell_size
				return ship.to_global(local_pos)

	# 2. Если вокруг кокпита в радиусе 1 блока всё заставлено вплотную — ищем ближайшую пустую клетку шире (BFS)
	var queue: Array[Vector3i] = [cockpit_cell]
	var visited: Dictionary = {cockpit_cell: true}
	var dirs: Array[Vector3i] = [
		Vector3i(0, 0, 1), Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
		Vector3i(0, 0, -1), Vector3i(0, 1, 0), Vector3i(0, -1, 0)
	]

	while not queue.is_empty():
		var curr: Vector3i = queue.pop_front()
		if not occupied_cells.has(curr) and not occupied_cells.has(curr + Vector3i(0, 1, 0)):
			var local_pos: Vector3 = (Vector3(curr) + Vector3(0.5, 0.5, 0.5)) * cell_size
			return ship.to_global(local_pos)

		for d in dirs:
			var nxt: Vector3i = curr + d
			if not visited.has(nxt):
				visited[nxt] = true
				queue.append(nxt)

	return ship.to_global(ship.cockpit_pos) + (ship.global_transform.basis.y * 3.0)



func _disassemble_ship() -> void:
	# 1. Определяем, какой корабль разбирать (тот, в котором сидим, или тот, на который смотрим)
	var target_ship: RigidBody3D = piloted_ship
	if target_ship == null:
		build_ray.force_raycast_update()
		if build_ray.is_colliding():
			var col = build_ray.get_collider()
			if col is RigidBody3D and col.is_in_group("ships"):
				target_ship = col
	

	
	if target_ship == null:
		print("Наведите прицел на корабль (или сядьте в него), чтобы разобрать!")
		return
		
	if piloted_ship == target_ship:
		_exit_ship()

	# 2. Выравниваем текущий поворот корабля до ближайшего поворота сетки (шаг 90°)
	var snapped_ship_basis: Basis = _snap_basis_to_grid(target_ship.global_transform.basis)
	
	# 3. Переводим локальные координаты всех блоков в целевые ячейки GridMap рядом с текущей позицией корабля
	var planned_blocks: Array[Dictionary] = []
	for data in target_ship.block_data:
		
		
		
		var local_pos: Vector3 = data["pos"]
		var block_basis: Basis = data["basis"]
		
		# Мировая позиция блока с учётом выровненного поворота корабля
		var rotated_world_pos: Vector3 = target_ship.global_position + (snapped_ship_basis * local_pos)
		var target_cell: Vector3i = grid_map.local_to_map(grid_map.to_local(rotated_world_pos))
		
		# Новый поворот самого блока в сетке
		var new_block_basis: Basis = (snapped_ship_basis * block_basis).orthonormalized()
		var orientation_idx: int = grid_map.get_orthogonal_index_from_basis(new_block_basis)
		
		var b_state: Dictionary = {}
		if target_ship.behaviors_by_cell.has(data["cell"]):
			var b_inst = target_ship.behaviors_by_cell[data["cell"]]
			if is_instance_valid(b_inst) and b_inst.has_method("serialize_state"):
				b_state = b_inst.serialize_state()

		planned_blocks.append({
			"cell": target_cell,
			"index": data["index"],
			"orientation": orientation_idx,
			"groups": data.get("groups", 0),
			"behavior_state": b_state
		})

	# 4. Ищем ближайшее свободное пространство в сетке (если на целевых клетках уже есть другие блоки)
	var safe_offset: Vector3i = _find_nearest_free_offset(planned_blocks)

	# 5. Ставим все блоки на найденное свободное место и удаляем физический корабль
	
	
	
	for item in planned_blocks:
		var final_cell: Vector3i = item["cell"] + safe_offset
		grid_map.set_cell_item(final_cell, item["index"], item["orientation"])
		if grid_map.has_method("sync_cell_behavior"):
			grid_map.sync_cell_behavior(final_cell, false, item.get("behavior_state", {}))
		
		if item["index"] == 1:
			var saved = item["groups"]
			engine_groups[final_cell] = saved.duplicate() if saved is Array else saved

	target_ship.queue_free()
	print("Корабль разобран в ближайшее свободное пространство (смещение: ", safe_offset, ").")

# Поиск ближайшего свободного смещения в 3D-сетке, чтобы блоки корабля не перекрыли существующие постройки
func _find_nearest_free_offset(planned_blocks: Array[Dictionary]) -> Vector3i:
	var queue: Array[Vector3i] = [Vector3i.ZERO]
	var visited: Dictionary = {Vector3i.ZERO: true}
	var dirs: Array[Vector3i] = [
		Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
		Vector3i(0, 1, 0), Vector3i(0, -1, 0),
		Vector3i(0, 0, 1), Vector3i(0, 0, -1)
	]
	
	var max_checks := 2000 # Ограничение радиуса поиска на случай переполнения
	var checks := 0
	
	while not queue.is_empty() and checks < max_checks:
		var offset: Vector3i = queue.pop_front()
		checks += 1
		
		# Проверяем, свободны ли все клетки под корпус корабля при данном смещении
		var all_free := true
		for item in planned_blocks:
			var check_cell: Vector3i = item["cell"] + offset
			if grid_map.get_cell_item(check_cell) != GridMap.INVALID_CELL_ITEM:
				all_free = false
				break
				
		if all_free:
			return offset
			
		for d in dirs:
			var next_offset: Vector3i = offset + d
			if not visited.has(next_offset):
				visited[next_offset] = true
				queue.append(next_offset)
				
	return Vector3i.ZERO

# Округление произвольного 3D-поворота корабля до ближайшей ортогональной ориентации сетки (90°)
func _snap_basis_to_grid(b: Basis) -> Basis:
	var axes: Array[Vector3] = [
		Vector3.RIGHT, Vector3.LEFT,
		Vector3.UP, Vector3.DOWN,
		Vector3.FORWARD, Vector3.BACK
	]
	
	# Находим ближайшую ось для направления "Вправо" (X)
	var best_x := Vector3.RIGHT
	var max_dot_x := -2.0
	for a in axes:
		var d := b.x.normalized().dot(a)
		if d > max_dot_x:
			max_dot_x = d
			best_x = a
			
	# Находим ближайшую перпендикулярную ось для "Вверх" (Y)
	var best_y := Vector3.UP
	var max_dot_y := -2.0
	for a in axes:
		if abs(a.dot(best_x)) > 0.1:
			continue
		var d := b.y.normalized().dot(a)
		if d > max_dot_y:
			max_dot_y = d
			best_y = a
			
	# Ось Z вычисляем через векторное произведение для гарантированной ортогональности
	var best_z := best_x.cross(best_y).normalized()
	return Basis(best_x, best_y, best_z).orthonormalized()

func align_to_normal(hit_normal: Vector3) -> Basis:
	var n := hit_normal.round()
	var thrust_dir := -n
	if abs(n.y) > 0.9:
		return Basis.looking_at(thrust_dir, Vector3.FORWARD)
	else:
		return Basis.looking_at(thrust_dir, Vector3.UP)

func _collect_connected_from(target_grid: GridMap, start_cell: Vector3i) -> Array[Vector3i]:
	var visited: Dictionary = {start_cell: true}
	var queue: Array[Vector3i] = [start_cell]
	var result: Array[Vector3i] = []

	var directions: Array[Vector3i] = [
		Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
		Vector3i(0, 1, 0), Vector3i(0, -1, 0),
		Vector3i(0, 0, 1), Vector3i(0, 0, -1)
	]

	while not queue.is_empty():
		var curr: Vector3i = queue.pop_front()
		result.append(curr)

		for dir in directions:
			var neighbor: Vector3i = curr + dir
			if not visited.has(neighbor) and target_grid.get_cell_item(neighbor) != GridMap.INVALID_CELL_ITEM:
				visited[neighbor] = true
				queue.append(neighbor)

	return result
	
func _get_grid_engine_groups(grid) -> Dictionary:
	if not (grid is GridMap):
		return {}
	
	if not grid.has_meta("engine_groups"):
		grid.set_meta("engine_groups", {})
	return grid.get_meta("engine_groups")

func _setup_hud() -> void:
	var canvas := get_node_or_null("CanvasLayer")
	if canvas == null:
		canvas = CanvasLayer.new()
		canvas.name = "CanvasLayer"
		add_child(canvas)
	canvas.layer = 20

	# 1. Прицел (белая точка 4x4 по центру экрана)
	var crosshair := ColorRect.new()
	mining_ring = MiningRingScript.new()
	mining_ring.custom_minimum_size = Vector2(48, 48)
	mining_ring.set_anchors_preset(Control.PRESET_CENTER)
	mining_ring.offset_left = -24
	mining_ring.offset_top = -24
	mining_ring.offset_right = 24
	mining_ring.offset_bottom = 24
	canvas.add_child(mining_ring)
	
	crosshair.size = Vector2(4, 4)
	crosshair.color = Color(1, 1, 1, 0.9)
	crosshair.set_anchors_preset(Control.PRESET_CENTER)
	crosshair.offset_left = -2
	crosshair.offset_top = -2
	crosshair.offset_right = 2
	crosshair.offset_bottom = 2
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(crosshair)

	# 2. Индикатор режима в левом верхнем углу
	mode_label = Label.new()
	mode_label.position = Vector2(20, 20)
	mode_label.add_theme_font_size_override("font_size", 16)
	canvas.add_child(mode_label)

	# 3. Всплывающие уведомления по центру сверху
	status_label = Label.new()
	status_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	status_label.offset_left = -350
	status_label.offset_right = 350
	status_label.offset_top = 60
	status_label.offset_bottom = 100
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.add_theme_font_size_override("font_size", 18)
	status_label.add_theme_color_override("font_color", Color(0.95, 0.85, 0.3))
	canvas.add_child(status_label)

func show_message(text: String, duration: float = 3.0) -> void:
	print(text)
	if status_label != null:
		status_label.text = text
		status_timer = duration

func _update_mode_hud() -> void:
	if mode_label == null:
		return
	if piloted_ship != null:
		mode_label.text = "РЕЖИМ: ПИЛОТИРОВАНИЕ (F — выйти, T — разобрать)"
		mode_label.add_theme_color_override("font_color", Color(0.4, 0.9, 1.0))
	elif is_config_mode:
		mode_label.text = "РЕЖИМ: НАСТРОЙКА ДВИГАТЕЛЕЙ (ЛКМ по двигателю, TAB — выход)"
		mode_label.add_theme_color_override("font_color", Color(1.0, 0.7, 0.2))
	elif is_tool_mode:
		mode_label.text = "РЕЖИМ: МУЛЬТИТУЛ (Зажмите ЛКМ — добыча / демонтаж)"
		mode_label.add_theme_color_override("font_color", Color(0.2, 0.95, 0.55))
	elif is_idle_mode:
		mode_label.text = "РЕЖИМ: IDLE (F — кокпит/шлюз, 1 — мультитул, 2–6 — стройка)"
		mode_label.add_theme_color_override("font_color", Color(0.8, 0.85, 0.9))
	else:
		mode_label.text = "РЕЖИМ: СТРОИТЕЛЬСТВО (ЛКМ — поставить, R — поворот, ENTER — запуск)"
		mode_label.add_theme_color_override("font_color", Color(0.7, 1.0, 0.7))

		
func _on_hotbar_slot_changed(active_id: int) -> void:
	is_tool_mode = (active_id == Items_db.MULTITOOL)
	is_idle_mode = (active_id == -1)
	
	if multitool != null:
		multitool.is_equipped = is_tool_mode
		
	if not is_tool_mode and not is_idle_mode:
		current_block_index = active_id
	
	if inventory_ui != null:
		_update_ghost_block_visual(inventory_ui.get_active_block_id())
	_update_mode_hud()
	
func _on_block_mined_by_tool(target_grid, cell: Vector3i, item_idx: int) -> void:
	target_grid.set_cell_item(cell, GridMap.INVALID_CELL_ITEM)
	if target_grid.has_method("sync_cell_behavior"):
		target_grid.sync_cell_behavior(cell, true)
	EMSound.play_block_place()
	if inventory_ui != null:
		inventory_ui.add_item(item_idx, 1)

	var ast_body := target_grid.get_parent() as Node3D
	if ast_body != null and ast_body.is_in_group("asteroids"):
		var col := ast_body.get_node_or_null("Col_%d_%d_%d" % [cell.x, cell.y, cell.z])
		if col != null:
			col.queue_free()
		ast_body.mass = maxf(ast_body.mass - 15.0, 10.0)

	var groups := _get_grid_engine_groups(target_grid)
	groups.erase(cell)

	if target_grid != grid_map and target_grid.get_used_cells().is_empty():
		if ast_body != null and ast_body.is_in_group("asteroids"):
			ast_body.queue_free()
		else:
			target_grid.queue_free()
	
	if space_director != null:
		var noise_credits := 6.0 if item_idx in [Items_db.IRON, Items_db.COOPER] else 2.0
		space_director.add_threat_credits(noise_credits)


		
func _get_player_facing_basis(target_grid: GridMap) -> Basis:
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


func _calc_block_local_basis(target_grid: GridMap, block_id: int, is_hit_surface: bool, local_normal: Vector3) -> Basis:
	if block_id == Items_db.ENGINE and is_hit_surface:
		return align_to_normal(local_normal).orthonormalized()
	return _get_player_facing_basis(target_grid)
	
func _place_block() -> void:
	if is_idle_mode:
		return
	if inventory_ui != null:
		var active_id: int = inventory_ui.get_active_block_id()
		if active_id == -1:
			print("Этот ресурс нельзя поставить как блок!")
			return
		if not inventory_ui.has_item(active_id, 1):
			print("Недостаточно блоков в инвентаре!")
			return
		current_block_index = active_id

	build_ray.force_raycast_update()
	
	var target_grid: GridMap = grid_map
	var new_grid_pos: Vector3i
	var is_hit_surface: bool = false
	var local_normal: Vector3 = Vector3.UP

	if build_ray.is_colliding() and build_ray.get_collider() is GridMap:
		target_grid = build_ray.get_collider()
		is_hit_surface = true
		var hit_pos: Vector3 = build_ray.get_collision_point()
		var hit_normal: Vector3 = build_ray.get_collision_normal()
		
		local_normal = (target_grid.global_transform.basis.inverse() * hit_normal).round()
		var hit_world: Vector3 = hit_pos - hit_normal * 0.1
		var hit_grid: Vector3i = target_grid.local_to_map(target_grid.to_local(hit_world))
		new_grid_pos = hit_grid + Vector3i(local_normal)
	else:
		var target_world: Vector3 = build_ray.global_position + (-build_ray.global_transform.basis.z) * abs(build_ray.target_position.z)
		new_grid_pos = target_grid.local_to_map(target_grid.to_local(target_world))

	var cell_basis: Basis = _calc_block_local_basis(target_grid, current_block_index, is_hit_surface, local_normal)
	var orientation_idx: int = target_grid.get_orthogonal_index_from_basis(cell_basis)
	
	target_grid.set_cell_item(new_grid_pos, current_block_index, orientation_idx)
	if target_grid.has_method("sync_cell_behavior"):
		target_grid.sync_cell_behavior(new_grid_pos)
	
	if current_block_index == Items_db.ENGINE:
		var groups := _get_grid_engine_groups(target_grid)
		groups[new_grid_pos] = 0
		
	if inventory_ui != null:
		inventory_ui.consume_item(current_block_index, 1)
