class_name ShipAssembler
extends RefCounted


func assemble(
	source: Node3D,
	target_cell: Vector3i,
	ship_scene: PackedScene,
	ship_parent: Node,
	primary_grid: GridMap
) -> RigidBody3D:
	var cockpit_data := _get_block_data(source, target_cell)

	if cockpit_data.is_empty():
		return null

	if cockpit_data["item_id"] != &"base:cockpit":
		return null

	var ship_cells: Array[Vector3i]

	if source is VoxelAsteroid:
		# Весь астероид становится кораблём.
		ship_cells = (source as VoxelAsteroid).get_used_cells()
	else:
		ship_cells = _collect_connected_from(source, target_cell)

	if ship_cells.is_empty():
		return null

	var mesh_lib: MeshLibrary
	var cell_size: Vector3

	if source is GridMap:
		var grid := source as GridMap
		mesh_lib = grid.mesh_library
		cell_size = grid.cell_size
	elif source is VoxelAsteroid:
		var asteroid := source as VoxelAsteroid
		mesh_lib = asteroid.get_mesh_library()
		cell_size = asteroid.cell_size

	if mesh_lib == null:
		push_error("ShipAssembler: у источника отсутствует MeshLibrary")
		return null

	var blocks_data: Array[Dictionary] = []

	for cell in ship_cells:
		var data := _get_block_data(source, cell)

		if data.is_empty():
			continue

		if source.has_method("get_behavior_at"):
			var behavior = source.get_behavior_at(cell)

			if behavior != null and behavior.has_method("get_save_data"):
				data["behavior_state"] = behavior.get_save_data()

		blocks_data.append(data)

	if blocks_data.is_empty():
		return null

	var ship = ship_scene.instantiate()
	ship_parent.add_child(ship)
	ship.global_transform = source.global_transform
	ship.add_to_group("ships")

	var ship_engine_data: Dictionary = {}

	if source is GridMap:
		var grid_groups := _get_grid_engine_groups(source as GridMap)

		for cell in ship_cells:
			if grid_groups.has(cell):
				ship_engine_data[cell] = grid_groups[cell]

	ship.engine_groups_data = ship_engine_data
	ship.setup_from_data(blocks_data, mesh_lib, cell_size)

	# Удаляем исходную структуру только после создания корабля.
	if source is VoxelAsteroid:
		(source as VoxelAsteroid).extract_cells_for_ship(ship_cells)
	else:
		var target_grid := source as GridMap
		var grid_groups := _get_grid_engine_groups(target_grid)

		for cell in ship_cells:
			target_grid.set_cell_item(cell, GridMap.INVALID_CELL_ITEM)

			if target_grid.has_method("sync_cell_behavior"):
				target_grid.sync_cell_behavior(cell, false)

			grid_groups.erase(cell)

		if target_grid != primary_grid and target_grid.get_used_cells().is_empty():
			target_grid.queue_free()

	print("Корабль собран! Блоков: ", blocks_data.size())
	return ship as RigidBody3D


func _get_grid_engine_groups(target_grid: GridMap) -> Dictionary:
	if not target_grid.has_meta("engine_groups"):
		target_grid.set_meta("engine_groups", {})

	return target_grid.get_meta("engine_groups")


func _collect_connected_from(
	source: Node3D,
	start_cell: Vector3i
) -> Array[Vector3i]:
	var visited: Dictionary = {start_cell: true}
	var queue: Array[Vector3i] = [start_cell]
	var result: Array[Vector3i] = []

	var directions: Array[Vector3i] = [
		Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
		Vector3i(0, 1, 0), Vector3i(0, -1, 0),
		Vector3i(0, 0, 1), Vector3i(0, 0, -1)
	]

	var queue_head := 0

	while queue_head < queue.size():
		var curr: Vector3i = queue[queue_head]
		queue_head += 1
		result.append(curr)

		for dir in directions:
			var neighbor: Vector3i = curr + dir

			if visited.has(neighbor):
				continue

			if _has_cell(source, neighbor):
				visited[neighbor] = true
				queue.append(neighbor)

	return result


func _has_cell(source: Node3D, cell: Vector3i) -> bool:
	if source is GridMap:
		return (source as GridMap).get_cell_item(cell) != GridMap.INVALID_CELL_ITEM

	if source is VoxelAsteroid:
		return (source as VoxelAsteroid).get_cell_item_id(cell) != &""

	return false
	
func disassemble(
	target_ship: RigidBody3D,
	grid_map: GridMap,
	engine_groups: Dictionary
) -> void:
	var snapped_ship_basis: Basis = _snap_basis_to_grid(
		target_ship.global_transform.basis
	)

	var planned_blocks: Array[Dictionary] = []

	for data in target_ship.block_data:
		var local_pos: Vector3 = data["pos"]
		var block_basis: Basis = data["basis"]

		var rotated_world_pos: Vector3 = target_ship.global_position + (snapped_ship_basis * local_pos)
		var target_cell: Vector3i = grid_map.local_to_map(grid_map.to_local(rotated_world_pos))

		var new_block_basis: Basis = (snapped_ship_basis * block_basis).orthonormalized()
		var orientation_idx: int = grid_map.get_orthogonal_index_from_basis(new_block_basis)

		var behavior_state: Dictionary = {}
		var behavior = target_ship.get_behavior_at(data["cell"])

		if behavior != null and behavior.has_method("get_save_data"):
			behavior_state = behavior.get_save_data()

		planned_blocks.append({
			"cell": target_cell,
			"item_id": data["item_id"],
			"orientation": orientation_idx,
			"groups": data.get("groups", 0),
			"behavior_state": behavior_state
		})

	for item in planned_blocks:
		if Items_db.items_registry.get_mesh_index(item["item_id"]) < 0:
			push_warning("ShipAssembler: неизвестный Static ID блока: " + String(item["item_id"]))
			return

	var safe_offset := _find_nearest_free_offset(planned_blocks, grid_map)

	for item in planned_blocks:
		var final_cell: Vector3i = item["cell"] + safe_offset
		var mesh_index := Items_db.items_registry.get_mesh_index(item["item_id"])
		grid_map.set_cell_item(final_cell, mesh_index, item["orientation"])

		if grid_map.has_method("sync_cell_behavior"):
			grid_map.sync_cell_behavior(final_cell, false, item.get("behavior_state", {}))

		if item["item_id"] == &"base:engine":
			var saved = item["groups"]
			engine_groups[final_cell] = saved.duplicate() if saved is Array else saved

	target_ship.queue_free()
	print("Корабль разобран в ближайшее свободное пространство (смещение: ", safe_offset, ").")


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
	
# Поиск ближайшего свободного смещения в 3D-сетке, чтобы блоки корабля не перекрыли существующие постройки
func _find_nearest_free_offset(
	planned_blocks: Array[Dictionary],
	grid_map: GridMap
) -> Vector3i:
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
	
func _get_block_data(source: Node3D, cell: Vector3i) -> Dictionary:
	var item_id: StringName
	var basis := Basis.IDENTITY

	if source is GridMap:
		var grid := source as GridMap
		var mesh_idx := grid.get_cell_item(cell)

		if mesh_idx == GridMap.INVALID_CELL_ITEM:
			return {}

		item_id = Items_db.items_registry.get_item_id_for_mesh_index(mesh_idx)
		basis = grid.get_cell_item_basis(cell)

	elif source is VoxelAsteroid:
		var asteroid := source as VoxelAsteroid
		item_id = asteroid.get_cell_item_id(cell)
		basis = asteroid.block_orientations.get(cell, Basis.IDENTITY)

		if item_id == &"":
			return {}
	else:
		return {}

	var assigned_groups: Variant = []
	if item_id == &"base:engine":
		var groups: Dictionary = {}
		if source is VoxelAsteroid:
			groups = (source as VoxelAsteroid).engine_groups
		elif source is GridMap:
			groups = _get_grid_engine_groups(source as GridMap)
		assigned_groups = groups.get(cell, 0)

	return {
		"cell": cell,
		"item_id": item_id,
		"pos": source.map_to_local(cell),
		"basis": basis,
		"groups": assigned_groups,
		"behavior_state": {}
	}
