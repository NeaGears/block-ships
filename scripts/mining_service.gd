class_name MiningService
extends RefCounted


static func mine_grid_cell(
	target_grid: Node,
	cell: Vector3i,
	mesh_index: int,
	inventory: Node,
	space_director: Node,
	primary_grid: GridMap,
	noise_credits: float
) -> bool:
	
	var grid := target_grid as GridMap
	if grid == null:
		return false
	
	if not is_instance_valid(target_grid):
		return false

	if target_grid.get_cell_item(cell) != mesh_index:
		return false

	target_grid.set_cell_item(cell, GridMap.INVALID_CELL_ITEM)

	if target_grid.has_method("sync_cell_behavior"):
		target_grid.sync_cell_behavior(cell, true)

	var stable_item_id := Items_db.items_registry.get_item_id_for_mesh_index(mesh_index)
	if inventory != null and inventory.has_method("add_item") and stable_item_id != &"":
		inventory.add_item(stable_item_id, 1)

	var ast_body := target_grid.get_parent() as Node3D
	if ast_body != null and ast_body.is_in_group("asteroids"):
		var col := ast_body.get_node_or_null("Col_%d_%d_%d" % [cell.x, cell.y, cell.z])
		if col != null:
			col.queue_free()
		ast_body.mass = maxf(ast_body.mass - 15.0, 10.0)

	if target_grid.has_meta("engine_groups"):
		var groups: Dictionary = target_grid.get_meta("engine_groups")
		groups.erase(cell)

	if target_grid != primary_grid and target_grid.get_used_cells().is_empty():
		if ast_body != null and ast_body.is_in_group("asteroids"):
			ast_body.queue_free()
		else:
			target_grid.queue_free()

	if space_director != null and space_director.has_method("add_threat_credits"):
		space_director.add_threat_credits(noise_credits)

	return true
