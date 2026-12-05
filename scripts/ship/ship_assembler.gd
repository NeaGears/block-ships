class_name ShipAssembler
extends RefCounted


func assemble(
	target_grid: GridMap,
	target_cell: Vector3i,
	ship_scene: PackedScene,
	ship_parent: Node,
	primary_grid: GridMap
) -> void:
	var cockpit_mesh_index := Items_db.items_registry.get_mesh_index(&"base:cockpit")
	if cockpit_mesh_index < 0 or target_grid.get_cell_item(target_cell) != cockpit_mesh_index:
		return

	var ship_cells := _collect_connected_from(target_grid, target_cell)
	if ship_cells.is_empty():
		return

	var ship = ship_scene.instantiate()
	ship_parent.add_child(ship)
	ship.global_transform = target_grid.global_transform
	ship.add_to_group("ships")

	var grid_groups := _get_grid_engine_groups(target_grid)
	var ship_engine_data: Dictionary = {}

	for cell in ship_cells:
		if grid_groups.has(cell):
			ship_engine_data[cell] = grid_groups[cell]

	var ship_behavior_data: Dictionary = {}

	if target_grid.has_method("get_behavior_at"):
		for cell in ship_cells:
			var b_inst = target_grid.get_behavior_at(cell)
			if b_inst != null and b_inst.has_method("serialize_state"):
				ship_behavior_data[cell] = b_inst.serialize_state()

	ship.engine_groups_data = ship_engine_data
	ship.saved_behaviors_data = ship_behavior_data
	ship.setup(target_grid, ship_cells)

	for cell in ship_cells:
		target_grid.set_cell_item(cell, GridMap.INVALID_CELL_ITEM)

		if target_grid.has_method("sync_cell_behavior"):
			target_grid.sync_cell_behavior(cell, false)

		grid_groups.erase(cell)

	if target_grid != primary_grid and target_grid.get_used_cells().is_empty():
		target_grid.queue_free()

	print("Корабль/астероид запущен! Блоков: ", ship_cells.size())


func _get_grid_engine_groups(target_grid: GridMap) -> Dictionary:
	if not target_grid.has_meta("engine_groups"):
		target_grid.set_meta("engine_groups", {})

	return target_grid.get_meta("engine_groups")


func _collect_connected_from(
	target_grid: GridMap,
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

	while not queue.is_empty():
		var curr: Vector3i = queue.pop_front()
		result.append(curr)

		for dir in directions:
			var neighbor: Vector3i = curr + dir

			if not visited.has(neighbor) and target_grid.get_cell_item(neighbor) != GridMap.INVALID_CELL_ITEM:
				visited[neighbor] = true
				queue.append(neighbor)

	return result
	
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

		if behavior != null and behavior.has_method("serialize_state"):
			behavior_state = behavior.serialize_state()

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

		if item_id == &"":
			return {}
	else:
		return {}

	var cell_size: Vector3
	if source is GridMap:
		cell_size = (source as GridMap).cell_size
	else:
		cell_size = (source as VoxelAsteroid).cell_size

	return {
	"cell": cell,
	"item_id": item_id,
	"pos": source.map_to_local(cell),
	"basis": basis,
	"groups": [],
	"behavior_state": {}
	}
