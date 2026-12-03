class_name SpaceDirector
extends Node

signal wave_triggered(enemy_name: String, count: int)

@export_group("Экономика Режиссёра")
@export var passive_credits_per_sec: float = 0.8
@export var difficulty_growth_per_min: float = 0.20 # +20% к доходу кредитов каждую минуту
@export var max_active_enemies: int = 8
@export var safe_zone_radius: float = 160.0        # Стартовая капсула и ближний сектор полностью безопасны

@export_group("Геометрия засад на астероидах")
@export var min_spawn_dist: float = 28.0
@export var max_spawn_dist: float = 135.0
@export var avoid_player_fov: bool = true          # Не спавнить прямо перед носом камеры

@export_group("Карточки противников")
@export var spawn_cards: Array[EnemySpawnCard] = []

var passive_credits: float = 0.0
var combat_credits: float = 0.0
var elapsed_time: float = 0.0

var _passive_timer: float = 0.0
var _next_passive_delay: float = 8.0
var _combat_timer: float = 0.0

func _process(delta: float) -> void:
	elapsed_time += delta

	var focus_pos := _get_player_focus_position()
	# В безопасной стартовой зоне Режиссёр полностью спит
	if focus_pos.length() < safe_zone_radius:
		return

	# Если в радиусе досягаемости нет ни одного астероида — в открытом космосе никого не спавним
	if not _has_asteroid_near(focus_pos):
		return

	var difficulty_mult := 1.0 + (elapsed_time / 60.0) * difficulty_growth_per_min
	passive_credits += passive_credits_per_sec * difficulty_mult * delta

	# 1. Медленный фоновый режиссёр (заселяет ближайшие астероиды засадами)
	_passive_timer += delta
	if _passive_timer >= _next_passive_delay:
		_passive_timer = 0.0
		_next_passive_delay = randf_range(6.0, 11.0)
		passive_credits = _spend_pool(passive_credits, focus_pos)

	# 2. Быстрый боевой режиссёр (реагирует на шум бурения на астероидах)
	if combat_credits > 0.0:
		_combat_timer += delta
		if _combat_timer >= 2.0:
			_combat_timer = 0.0
			combat_credits = _spend_pool(combat_credits, focus_pos)
			combat_credits = maxf(0.0, combat_credits - 3.0)

func add_threat_credits(amount: float) -> void:
	var focus_pos := _get_player_focus_position()
	if focus_pos.length() < safe_zone_radius:
		return
	combat_credits += amount

func _has_asteroid_near(center: Vector3) -> bool:
	for ast in get_tree().get_nodes_in_group("asteroids"):
		if is_instance_valid(ast) and ast is Node3D:
			if center.distance_to(ast.global_position) <= max_spawn_dist:
				return true
	return false

func _spend_pool(pool: float, focus_pos: Vector3) -> float:
	if spawn_cards.is_empty():
		return pool

	var current_enemies := get_tree().get_nodes_in_group("enemies").size()
	if current_enemies >= max_active_enemies:
		return pool

	var card := _pick_affordable_card(pool)
	if card == null or card.scene == null:
		return pool

	var spawned_count := 0
	var group_limit := randi_range(1, maxi(1, card.max_group_size))

	while pool >= card.cost and spawned_count < group_limit and current_enemies < max_active_enemies:
		var enemy := card.scene.instantiate() as Node3D
		var world_root := get_parent() if get_parent() != null else get_tree().current_scene
		var placed := false

		# Спавним СТРОГО в засаде внутри астероида (никогда в пустом космосе)
		if enemy.has_method("setup_dormant"):
			var ambush_spot := _find_asteroid_hiding_spot(focus_pos)
			if not ambush_spot.is_empty():
				var grid = ambush_spot["grid"]
				var cell: Vector3i = ambush_spot["cell"]

				# Вырезаем внутренний блок породы и сажаем туда спящего паразита
				grid.set_cell_item(cell, GridMap.INVALID_CELL_ITEM)
				world_root.add_child(enemy)
				enemy.setup_dormant(grid, cell)
				placed = true

		if placed:
			pool -= card.cost
			spawned_count += 1
			current_enemies += 1
		else:
			enemy.queue_free()
			break

	if spawned_count > 0:
		wave_triggered.emit(card.enemy_name if "enemy_name" in card else "Parasite", spawned_count)

	return pool

func _pick_affordable_card(pool: float) -> EnemySpawnCard:
	var valid_cards: Array[EnemySpawnCard] = []
	var total_weight := 0.0

	for card in spawn_cards:
		if card == null or card.scene == null:
			continue
		if elapsed_time < card.min_elapsed_time:
			continue
		if pool >= card.cost:
			valid_cards.append(card)
			total_weight += card.weight

	if valid_cards.is_empty():
		return null

	var roll := randf() * total_weight
	var acc := 0.0
	for card in valid_cards:
		acc += card.weight
		if roll <= acc:
			return card

	return valid_cards.back()

func _get_player_focus_position() -> Vector3:
	for ship in get_tree().get_nodes_in_group("ships"):
		if is_instance_valid(ship) and ship.get("is_piloted") == true:
			return ship.global_position

	for p in get_tree().get_nodes_in_group("player"):
		if is_instance_valid(p):
			return p.global_position

	return Vector3.ZERO

func _find_asteroid_hiding_spot(center: Vector3) -> Dictionary:
	var asteroids := get_tree().get_nodes_in_group("asteroids")
	if asteroids.is_empty():
		return {}

	var cam := get_viewport().get_camera_3d()
	var cam_pos := cam.global_position if cam != null else center
	var cam_forward := -cam.global_transform.basis.z if cam != null else Vector3.ZERO

	asteroids.shuffle()

	for ast in asteroids:
		if not is_instance_valid(ast) or not (ast is GridMap or ast is VoxelAsteroid):
			continue

		# Не закладываем засады в астероиды внутри стартовой безопасной зоны
		if ast.global_position.length() < safe_zone_radius:
			continue

		var dist := center.distance_to(ast.global_position)
		if dist < min_spawn_dist or dist > max_spawn_dist:
			continue

		var used_cells: Array[Vector3i] = ast.get_used_cells()
		used_cells.shuffle()

		# Ограничиваем перебор 120 случайными ячейками, чтобы не нагружать CPU на гигантских астероидах
		var checks := mini(used_cells.size(), 120)
		for i in range(checks):
			var cell: Vector3i = used_cells[i]

			var cell_item_id: StringName = &""
			if ast is VoxelAsteroid:
				cell_item_id = ast.get_cell_item_id(cell)
			elif ast is GridMap:
				var mesh_index: int = ast.get_cell_item(cell)
				cell_item_id = Items_db.items_registry.get_item_id_for_mesh_index(mesh_index)

			if cell_item_id != &"base:stone":
				continue

			# Проверяем, что точка внутри камня не находится прямо перед взглядом игрока вблизи
			if avoid_player_fov and cam != null:
				var world_cell: Vector3 = ast.to_global(ast.map_to_local(cell))
				var to_cell := (world_cell - cam_pos).normalized()
				if to_cell.dot(cam_forward) > 0.5 and cam_pos.distance_to(world_cell) < 45.0:
					continue

			# Ячейка должна быть полностью закрыта породой со всех 6 сторон — игрок не увидит спавн!
			var covered_sides := 0
			for dir in [Vector3i.LEFT, Vector3i.RIGHT, Vector3i.UP, Vector3i.DOWN, Vector3i.FORWARD, Vector3i.BACK]:
				if ast.get_cell_item(cell + dir) != GridMap.INVALID_CELL_ITEM:
					covered_sides += 1

			if covered_sides >= 6:
				return {"grid": ast, "cell": cell}

	return {}

func refund_credits(amount: float) -> void:
	passive_credits += amount
