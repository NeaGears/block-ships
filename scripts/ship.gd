extends RigidBody3D

var drills_enabled: bool = false
var drill_inventory: Node = null
@export_group("Физика столкновений")
@export var min_impact_speed: float = 4.0       # Мягкий удар до 4 м/с — без урона
@export var ship_damage_mult: float = 5.0       # Множитель урона по блокам корабля
@export var asteroid_damage_mult: float = 8.0   # Насколько сильно удар крошит астероид
var saved_behaviors_data: Dictionary = {} # Vector3i -> Dictionary
var behavior_registry := BlockBehaviorRegistry.new()
var behavior_factory := BlockBehaviorFactory.new()



var _prev_velocity: Vector3 = Vector3.ZERO
var _impact_cooldown: float = 0.0

var power_grid: ShipPowerGrid
var parasite_drains: Dictionary = {}
var wire_meshes: Dictionary = {} # Vector3i -> MeshInstance3D
var _combined_glass_mesh: MeshInstance3D = null
var _cached_glass_mat: Material = null
var _cached_cell_size: Vector3 = Vector3.ONE

var is_piloted: bool = false

var _power_hud: PowerHUD = null

func set_drill_inventory(inventory: Node) -> void:
	drill_inventory = inventory
	
var block_data: Array = []
var block_hp: Dictionary = {} # Vector3i -> float

var engine_groups_data: Dictionary = {}
var calculated_com: Vector3 = Vector3.ZERO

@export_group("Двигатели")
@export var propulsion_reference_mass: float = 1000.0

func setup(ship_grid: GridMap, cells: Array) -> void:
	var blocks_data: Array[Dictionary] = []

	for cell: Vector3i in cells:
		var mesh_idx := ship_grid.get_cell_item(cell)

		if mesh_idx == GridMap.INVALID_CELL_ITEM:
			continue

		var item_id: StringName = Items_db.items_registry.get_item_id_for_mesh_index(mesh_idx)

		if item_id == &"":
			continue

		blocks_data.append({
			"cell": cell,
			"item_id": item_id,
			"pos": ship_grid.map_to_local(cell),
			"basis": ship_grid.get_cell_item_basis(cell),
			"groups": engine_groups_data.get(cell, []),
			"behavior_state": saved_behaviors_data.get(cell, {})
		})

	# Вызываем один раз после завершения цикла
	setup_from_data(
		blocks_data,
		ship_grid.mesh_library,
		ship_grid.cell_size
	)

func get_behavior_at(cell: Vector3i) -> BlockBehaviorInstance:
	return behavior_registry.get_behavior(cell)

var has_cockpit: bool:
	get:
		for b_inst in behavior_registry.get_all_behaviors():
			if b_inst is CockpitInstance:
				return true
		return false

var cockpit_pos: Vector3:
	get:
		for b_inst in behavior_registry.get_all_behaviors():
			if b_inst is CockpitInstance:
				return b_inst.local_pos
		return Vector3.ZERO

var cockpit_basis: Basis:
	get:
		for b_inst in behavior_registry.get_all_behaviors():
			if b_inst is CockpitInstance:
				return b_inst.basis
		return Basis.IDENTITY



func _ready() -> void:
	add_to_group("ship")
	contact_monitor = true
	max_contacts_reported = 8


func setup_from_data(blocks_data: Array[Dictionary],mesh_lib: MeshLibrary,cell_size: Vector3) -> void:
	_cached_cell_size = cell_size
	var total_mass := 0.0
	var weighted_pos_sum := Vector3.ZERO

	for block in block_data:
		if block.has("mesh") and is_instance_valid(block["mesh"]):
			block["mesh"].queue_free()

		if block.has("col") and is_instance_valid(block["col"]):
			block["col"].queue_free()

	behavior_registry.clear()
	block_data.clear()
	block_hp.clear()
	wire_meshes.clear()

	if is_instance_valid(_combined_glass_mesh):
		_combined_glass_mesh.queue_free()
		_combined_glass_mesh = null

	# 1. Считаем центр масс
	for block in blocks_data:
		var item_id: StringName = block["item_id"]
		var local_pos: Vector3 = block["pos"]

		var block_def := Items_db.get_def_by_id(item_id)
		if block_def == null:
			continue

		var block_mass: float = block_def.mass
		total_mass += block_mass
		weighted_pos_sum += local_pos * block_mass

	if total_mass > 0.0:
		calculated_com = weighted_pos_sum / total_mass
	else:
		calculated_com = Vector3.ZERO

	# 2. Создаём визуал, коллизии и поведение блоков
	for block in blocks_data:
		var cell: Vector3i = block["cell"]
		var item_id: StringName = block["item_id"]
		var local_pos: Vector3 = block["pos"]
		var basis: Basis = block.get("basis", Basis.IDENTITY)

		var assigned_groups = block.get("groups", [])
		if assigned_groups is int:
			assigned_groups = [assigned_groups]

		var saved_state: Dictionary = block.get("behavior_state", {})

		if item_id == &"":
			continue

		var block_def := Items_db.get_def_by_id(item_id)
		if block_def == null:
			continue

		# Получаем индекс блока в общей MeshLibrary
		var mesh_idx: int = Items_db.items_registry.get_mesh_index(item_id)
		if mesh_idx == GridMap.INVALID_CELL_ITEM:
			push_warning("Ship: неизвестный индекс MeshLibrary для блока " + str(item_id))
			continue

		var cell_transform := Transform3D(basis, local_pos)

		var mesh_inst: MeshInstance3D = null
		mesh_inst = MeshInstance3D.new()
		mesh_inst.mesh = mesh_lib.get_item_mesh(mesh_idx)

		if mesh_inst.mesh == null:
			mesh_inst.queue_free()
			continue

		mesh_inst.transform = cell_transform
		add_child(mesh_inst)

		var col_inst: CollisionShape3D = null
		var shapes := mesh_lib.get_item_shapes(mesh_idx)

		if shapes.size() > 0:
			col_inst = CollisionShape3D.new()
			col_inst.shape = shapes.front()
			col_inst.transform = cell_transform
			add_child(col_inst)

		# Сохраняем данные блока
		block_data.append({
			"cell": cell,
			"pos": local_pos,
			"item_id": item_id,
			"basis": basis,
			"groups": assigned_groups.duplicate(),
			"mesh": mesh_inst,
			"col": col_inst
		})

		block_hp[cell] = block_def.max_hp

		if item_id == &"base:wire":
			wire_meshes[cell] = mesh_inst

		# Инициализируем поведение блока
		if block_def.behavior != null:
			var b_inst := behavior_factory.create(
				block_def.behavior,
				self,
				self,
				cell,
				local_pos,
				basis,
				mesh_inst,
				col_inst,
				{"groups": assigned_groups},
				saved_state
			)

			if b_inst != null:
				behavior_registry.register(cell, b_inst)

	# 3. Физика
	mass = max(total_mass, 1.0)
	gravity_scale = 0.0
	linear_damp = 0.5
	angular_damp = 0.5
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = calculated_com

	# 4. Энергосеть
	if power_grid == null:
		power_grid = ShipPowerGrid.new()
		power_grid.name = "PowerGrid"
		power_grid.power_state_changed.connect(_update_power_visuals)
		add_child(power_grid)

	var cells_map: Dictionary = {}
	for b in block_data:
		cells_map[b["cell"]] = b["item_id"]

	power_grid.rebuild_from_cells(cells_map)
	_update_power_visuals()

func _rebuild_combined_glass() -> void:
	if is_instance_valid(_combined_glass_mesh):
		_combined_glass_mesh.queue_free()
		_combined_glass_mesh = null

	var glass_cells: Dictionary = {}
	var all_cells: Dictionary = {}
	for b in block_data:
		var c: Vector3i = b["cell"]
		var item_id: StringName = b["item_id"]
		all_cells[c] = item_id
		if item_id == &"base:window":
			glass_cells[c] = true

	if glass_cells.is_empty():
		return

	var combined_mesh := ConnectedGlassBuilder.build_glass_mesh(glass_cells, all_cells, _cached_cell_size, _cached_glass_mat)
	_combined_glass_mesh = MeshInstance3D.new()
	_combined_glass_mesh.name = "CombinedGlass"
	_combined_glass_mesh.mesh = combined_mesh
	add_child(_combined_glass_mesh)
# Включение/выключение пилотирования и камеры корабля
func set_piloted(active: bool) -> void:
	is_piloted = active
	can_sleep = not active
	if active:
		sleeping = false

	for b_inst in behavior_registry.get_all_behaviors():
		if b_inst is CockpitInstance:
			b_inst.set_piloted(active)
			break
func interact_at(world_hit_pos: Vector3, world_normal: Vector3, interactor: Node = null) -> bool:
	# Сдвигаемся на 0.1 м внутрь блока от точки попадания луча, чтобы точно попасть в нужную ячейку
	var inside_world := world_hit_pos - world_normal * 0.1
	var cell := get_cell_at_world_pos(inside_world)

	var b_inst := behavior_registry.get_behavior(cell)
	if b_inst != null:
		if b_inst.interact(interactor):
			return true

	return false
	

func _physics_process(delta: float) -> void:
	if HelpUI.is_open or LoadingScreen.is_loading:
		return

	_process_drills(delta)

	_prev_velocity = linear_velocity
	if _impact_cooldown > 0.0:
		_impact_cooldown -= delta

	_find_power_hud()
	if is_piloted and _power_hud != null and power_grid != null:
		var total_engines := 0
		for b_inst in behavior_registry.get_all_behaviors():
			if b_inst is ThrusterInstance:
				total_engines += 1
		_power_hud.update_power(
			power_grid.power_satisfaction,
			power_grid.total_production,
			power_grid.total_demand,
			power_grid.powered_engines.size(),
			total_engines
		)
		_power_hud.set_hud_visible(true)
	elif _power_hud != null:
		_power_hud.set_hud_visible(false)

	var pressed_groups: Array[int] = []
	if is_piloted:
		EMSound.is_in_cockpit = true
		EMSound.power_satisfaction = power_grid.power_satisfaction if power_grid != null else 1.0

		if Input.is_action_pressed("move_forward"): pressed_groups.append(0)
		if Input.is_action_pressed("move_back"):    pressed_groups.append(1)
		if Input.is_action_pressed("move_left"):    pressed_groups.append(2)
		if Input.is_action_pressed("move_right"):   pressed_groups.append(3)
		if Input.is_action_pressed("move_up"):      pressed_groups.append(4)
		if Input.is_action_pressed("move_down"):    pressed_groups.append(5)
		if Input.is_action_pressed("rotate_left"):  pressed_groups.append(6)
		if Input.is_action_pressed("rotate_right"): pressed_groups.append(7)

	var total_local_force := Vector3.ZERO
	var total_local_torque := Vector3.ZERO
	var total_thrusters := 0
	var active_thrusters := 0

	for b_inst in behavior_registry.get_all_behaviors():
		if b_inst is ThrusterInstance:
			total_thrusters += 1
			var force_vec: Vector3 = b_inst.compute_thrust(pressed_groups)
			if force_vec != Vector3.ZERO:
				active_thrusters += 1
				total_local_force += force_vec
				var arm: Vector3 = b_inst.local_pos - calculated_com
				var torque: Vector3 = arm.cross(force_vec)
				if torque.length() >= 0.01:
					total_local_torque += torque

	if is_piloted:
		EMSound.engine_load = float(active_thrusters) / maxf(float(total_thrusters), 1.0)

	# Большой астероид содержит на порядки больше блоков, чем обычный корабль.
	# Масштабируем доступную тягу относительно эталонной массы, иначе несколько
	# стандартных двигателей практически не способны сдвинуть такую конструкцию.
	var propulsion_scale := maxf(mass / maxf(propulsion_reference_mass, 1.0), 1.0)

	if total_local_force != Vector3.ZERO:
		# Не позволяем физическому телу уснуть в момент подачи тяги.
		sleeping = false
		apply_central_force(global_transform.basis * total_local_force * propulsion_scale)
	if total_local_torque != Vector3.ZERO:
		sleeping = false
		apply_torque(global_transform.basis * total_local_torque * propulsion_scale)

func _process_drills(delta: float) -> void:
	if HelpUI.is_open or LoadingScreen.is_loading:
		return

	var inv_ui = drill_inventory
	var bag_open: bool = (
		inv_ui != null
		and inv_ui.get("is_bag_open") == true
	)
	var wants_fire: bool = (
		is_piloted
		and not bag_open
		and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	)

	if power_grid != null:
		power_grid.set_drills_active(wants_fire)

	for b_inst in behavior_registry.get_all_behaviors():
		if b_inst is DrillInstance:
			b_inst.tick_drill(delta, wants_fire, inv_ui)

# --- ВИЗУАЛИЗАЦИЯ ЭНЕРГОСЕТИ ---
func _update_power_visuals() -> void:
	if power_grid == null:
		return

	var active_color := Color(0.15, 0.95, 0.55)

	var powered_mat := StandardMaterial3D.new()
	powered_mat.albedo_color = active_color
	powered_mat.emission_enabled = true
	powered_mat.emission = active_color
	powered_mat.emission_energy_multiplier = 1.6

	var unpowered_mat := StandardMaterial3D.new()
	unpowered_mat.albedo_color = Color(0.25, 0.25, 0.28)

	for cell: Vector3i in wire_meshes.keys():
		var mesh_inst: MeshInstance3D = wire_meshes[cell]
		if is_instance_valid(mesh_inst):
			if power_grid.powered_cells.has(cell) and power_grid.power_satisfaction > 0.0:
				mesh_inst.material_override = powered_mat
			else:
				mesh_inst.material_override = unpowered_mat


func _find_power_hud() -> void:
	if _power_hud == null:
		_power_hud = get_tree().get_first_node_in_group("power_hud")

func get_cell_at_world_pos(world_pos: Vector3) -> Vector3i:
	var local_pos := to_local(world_pos)
	var best_cell := Vector3i(99999, 99999, 99999)
	var best_dist := 999999.0
	for b in block_data:
		var d: float = local_pos.distance_squared_to(b["pos"])
		if d < best_dist:
			best_dist = d
			best_cell = b["cell"]
	return best_cell

func has_cell(cell: Vector3i) -> bool:
	return block_hp.has(cell)
	
func get_save_data() -> Dictionary:
	var saved_blocks: Array[Dictionary] = []

	for block in block_data:
		var cell: Vector3i = block["cell"]
		var item_id: StringName = block["item_id"]
		var block_def := Items_db.get_def_by_id(item_id)
		if block_def == null:
			continue

		var basis: Basis = block["basis"]
		var behavior_data: Dictionary = {}
		var behavior := behavior_registry.get_behavior(cell)

		if behavior != null and behavior.has_method("serialize_state"):
			behavior_data = behavior.serialize_state()

		saved_blocks.append({
			"id": String(item_id),
			"cell": [cell.x, cell.y, cell.z],
			"basis": [
				basis.x.x, basis.x.y, basis.x.z,
				basis.y.x, basis.y.y, basis.y.z,
				basis.z.x, basis.z.y, basis.z.z
			],
			"hp": block_hp.get(cell, block_def.max_hp),
			"groups": block.get("groups", []).duplicate(),
			"behavior": behavior_data
		})

	return {
		"transform": {
			"position": [global_position.x, global_position.y, global_position.z],
			"rotation": [global_rotation.x, global_rotation.y, global_rotation.z]
		},
		"linear_velocity": [linear_velocity.x, linear_velocity.y, linear_velocity.z],
		"angular_velocity": [angular_velocity.x, angular_velocity.y, angular_velocity.z],
		"blocks": saved_blocks
	}

# Нанесение урона конкретному блоку корабля. Возвращает true, если блок уничтожен
func damage_cell(cell: Vector3i, amount: float) -> bool:
	if not block_hp.has(cell):
		return true

	block_hp[cell] -= amount
	if block_hp[cell] <= 0.0:
		_destroy_cell(cell)
		return true
	return false

func _destroy_cell(cell: Vector3i) -> void:
	block_hp.erase(cell)
	wire_meshes.erase(cell)

	behavior_registry.remove(cell, true)
	# Удаляем меш, коллизию и запись из block_data
	for i in range(block_data.size() - 1, -1, -1):
		var b: Dictionary = block_data[i]
		if b["cell"] == cell:
			if b.has("mesh") and is_instance_valid(b["mesh"]):
				b["mesh"].queue_free()
			if b.has("col") and is_instance_valid(b["col"]):
				b["col"].queue_free()
			block_data.remove_at(i)
			break

	# Пересчитываем энергосеть (на случай если прогрызли провод или генератор)
	if power_grid != null:
		var cells_map: Dictionary = {}
		for b in block_data:
			cells_map[b["cell"]] = b["item_id"]
		power_grid.rebuild_from_cells(cells_map)
		_update_power_visuals()
	

func _chip_gridmap_asteroid(target: Node, hit_world_pos: Vector3, damage: float) -> void:
	var ast_grid = null
	var ast_body: RigidBody3D = null

	if target is GridMap or target is VoxelAsteroid:
		ast_grid = target
		ast_body = target as RigidBody3D if target is RigidBody3D else target.get_parent() as RigidBody3D
	elif target is RigidBody3D:
		ast_body = target as RigidBody3D
		ast_grid = target.get_node_or_null("GridMap")

	if ast_grid == null:
		return



func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if _impact_cooldown > 0.0:
		return

	for i in range(state.get_contact_count()):
		var collider := state.get_contact_collider_object(i)
		if collider == null or collider == self:
			continue
		if collider is SpaceParasite or (collider is Node and collider.is_in_group("player")):
			continue

		# Относительная скорость в точке контакта ДО отскока
		var local_contact := state.get_contact_local_position(i)
		var world_contact := to_global(local_contact)
		var contact_normal := state.get_contact_local_normal(i)
		
		var rel_vel := state.get_velocity_at_local_position(local_contact) - state.get_contact_collider_velocity_at_position(i)
		# Берём именно скорость вхождения в препятствие (проекцию на нормаль)
		var impact_speed := absf(rel_vel.dot(contact_normal))

		if impact_speed < min_impact_speed:
			continue

		_impact_cooldown = 0.15

		var excess_speed := impact_speed - min_impact_speed
		var ship_dmg := excess_speed * ship_damage_mult
		var asteroid_dmg := excess_speed * asteroid_damage_mult * clampf(mass / 50.0, 0.5, 4.0)

		# Находим ближайший к точке удара блок корабля (чуть сдвигаемся внутрь корпуса по нормали)
		var hit_cell := get_cell_at_world_pos(world_contact - contact_normal * 0.2)
		if has_cell(hit_cell):
			#print("УДАР ПО КОРАБЛЮ! Скорость: %.1f | Урон: %.1f | Блок: %s" % [impact_speed, ship_dmg, hit_cell])
			damage_cell(hit_cell, ship_dmg)

		# Ответный урон астероиду
		if collider.has_method("take_impact_damage"):
			collider.take_impact_damage(world_contact, asteroid_dmg, -contact_normal)
		elif collider is GridMap or (collider is Node and collider.is_in_group("asteroids")):
			_chip_gridmap_asteroid(collider, world_contact, asteroid_dmg)
		break
		
# Поиск свободной клетки снаружи корпуса корабля от кокпита
# Поиск ближайшей пустой клетки прямо рядом с кокпитом (внутри отсека или сразу за ним)
func find_safe_exit_position(cell_size: Vector3) -> Vector3:
	var occupied_cells: Dictionary = {}
	var cockpit_cell := Vector3i.ZERO
	
	for data in self.block_data:
		var c: Vector3i = data["cell"]
		occupied_cells[c] = true
		if data["item_id"] == &"base:cockpit":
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

	# 1. Проверяем ближайшие клетки в радиусе 1 блока от кокпита
	for offset in local_candidates:
		var test_cell: Vector3i = cockpit_cell + offset
		if not occupied_cells.has(test_cell):
			# Проверяем, хватает ли высоты (если коллайдер игрока выше 1 блока, проверяем клетку над головой)
			var head_cell: Vector3i = test_cell + Vector3i(0, 1, 0)
			if not occupied_cells.has(head_cell):
				# Центрируем игрока ровно в пустой ячейке
				var local_pos: Vector3 = (Vector3(test_cell) + Vector3(0.5, 0.5, 0.5)) * cell_size
				return self.to_global(local_pos)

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
			return self.to_global(local_pos)

		for d in dirs:
			var nxt: Vector3i = curr + d
			if not visited.has(nxt):
				visited[nxt] = true
				queue.append(nxt)

	return self.to_global(self.cockpit_pos) + (self.global_transform.basis.y * 3.0)

func set_parasite_drain(source_id: int, amount: float) -> void:
	if amount > 0.0:
		parasite_drains[source_id] = amount
	else:
		parasite_drains.erase(source_id)

	if power_grid == null:
		return

	var total_drain: float = 0.0
	for drain in parasite_drains.values():
		total_drain += drain

	power_grid.parasite_drain = total_drain
	power_grid._recalculate_power_balance()
	_update_power_visuals()

func is_cell_powered(cell: Vector3i) -> bool:
	return power_grid != null and power_grid.powered_cells.has(cell)
