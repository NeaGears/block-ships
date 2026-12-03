class_name StarterCapsuleBuilder
extends RefCounted

static func spawn_capsule(parent_node: Node3D, ship_scene: PackedScene, mesh_lib: MeshLibrary, spawn_pos: Vector3 = Vector3.ZERO) -> RigidBody3D:
	var temp_grid := GridMap.new()
	temp_grid.mesh_library = mesh_lib
	temp_grid.cell_size = Vector3.ONE

	# Внешние габариты 7x5x7 (внутреннее помещение 5x3x5):
	for x in range(-3, 4):
		for y in range(0, 5):
			for z in range(-3, 4):
				var cell := Vector3i(x, y, z)
				var is_floor := (y == 0)
				var is_roof := (y == 4)
				var is_wall_x := (x == -3 or x == 3)
				var is_front := (z == -3)
				var is_back := (z == 3)

				if is_floor:
					temp_grid.set_cell_item(cell, Items_db.items_registry.get_mesh_index(&"base:hull"))
				elif is_roof:
					if absi(x) <= 1 and absi(z) <= 1:
						temp_grid.set_cell_item(cell, Items_db.items_registry.get_mesh_index(&"base:window"))
					else:
						temp_grid.set_cell_item(cell, Items_db.items_registry.get_mesh_index(&"base:hull"))
				elif is_front:
					if absi(x) <= 1 and y >= 1 and y <= 3:
						temp_grid.set_cell_item(cell, Items_db.items_registry.get_mesh_index(&"base:window"))
					else:
						temp_grid.set_cell_item(cell, Items_db.items_registry.get_mesh_index(&"base:hull"))
				elif is_back:
					if x == 0 and (y == 1 or y == 2):
						temp_grid.set_cell_item(cell, Items_db.items_registry.get_mesh_index(&"base:airlock"))
					else:
						temp_grid.set_cell_item(cell, Items_db.items_registry.get_mesh_index(&"base:hull"))
				elif is_wall_x:
					if absi(z) <= 1 and y == 2:
						temp_grid.set_cell_item(cell, Items_db.items_registry.get_mesh_index(&"base:window"))
					else:
						temp_grid.set_cell_item(cell, Items_db.items_registry.get_mesh_index(&"base:hull"))

	# Кокпит у панорамного носа (смотрит в -Z)
	temp_grid.set_cell_item(Vector3i(0, 1, -2), Items_db.items_registry.get_mesh_index(&"base:cockpit"), 0)

	# Инстансим именно ship_scene — со всеми правильными слоями коллизий!
	var capsule := ship_scene.instantiate() as RigidBody3D
	capsule.name = "EscapeCapsule"
	capsule.position = spawn_pos
	parent_node.add_child(capsule)
	capsule.add_to_group("ships")

	var used_cells := temp_grid.get_used_cells()
	capsule.setup(temp_grid, used_cells)

	temp_grid.queue_free()
	return capsule

static func spawn_saved_ship(
	parent_node: Node3D,
	ship_scene: PackedScene,
	mesh_lib: MeshLibrary,
	save_data: Dictionary
) -> RigidBody3D:
	var temp_grid := GridMap.new()
	temp_grid.mesh_library = mesh_lib
	temp_grid.cell_size = Vector3.ONE

	var saved_blocks: Array = save_data.get("blocks", [])
	var saved_hp: Dictionary = {}
	var restored_cells: Array[Vector3i] = []

	for block in saved_blocks:
		var item_id := StringName(block.get("id", ""))
		var mesh_index := Items_db.items_registry.get_mesh_index(item_id)
		var block_def := Items_db.get_def_by_id(item_id)

		if mesh_index < 0 or block_def == null:
			continue

		var cell_data: Array = block.get("cell", [])
		if cell_data.size() != 3:
			continue

		var cell := Vector3i(
			int(cell_data[0]),
			int(cell_data[1]),
			int(cell_data[2])
		)

		var b: Array = block.get("basis", [])
		if b.size() != 9:
			continue

		var basis := Basis(
			Vector3(b[0], b[1], b[2]),
			Vector3(b[3], b[4], b[5]),
			Vector3(b[6], b[7], b[8])
		)

		var orientation := temp_grid.get_orthogonal_index_from_basis(basis)
		temp_grid.set_cell_item(cell, mesh_index, orientation)

		restored_cells.append(cell)
		saved_hp[cell] = float(block.get("hp", block_def.max_hp))

	var ship := ship_scene.instantiate() as RigidBody3D
	if ship == null:
		temp_grid.free()
		return null

	var transform_data: Dictionary = save_data.get("transform", {})
	var pos: Array = transform_data.get("position", [0.0, 0.0, 0.0])
	var rot: Array = transform_data.get("rotation", [0.0, 0.0, 0.0])

	ship.position = Vector3(pos[0], pos[1], pos[2])
	ship.rotation = Vector3(rot[0], rot[1], rot[2])

	parent_node.add_child(ship)
	ship.add_to_group("ships")

	ship.engine_groups_data.clear()
	ship.saved_behaviors_data.clear()

	for block in saved_blocks:
		var cell_data: Array = block.get("cell", [])
		if cell_data.size() != 3:
			continue

		var cell := Vector3i(cell_data[0], cell_data[1], cell_data[2])

		if not restored_cells.has(cell):
			continue

		ship.engine_groups_data[cell] = block.get("groups", []).duplicate()
		ship.saved_behaviors_data[cell] = block.get("behavior", {}).duplicate()

	ship.setup(temp_grid, restored_cells)

	for cell in saved_hp:
		ship.block_hp[cell] = saved_hp[cell]

	var linear: Array = save_data.get("linear_velocity", [0.0, 0.0, 0.0])
	var angular: Array = save_data.get("angular_velocity", [0.0, 0.0, 0.0])

	ship.linear_velocity = Vector3(linear[0], linear[1], linear[2])
	ship.angular_velocity = Vector3(angular[0], angular[1], angular[2])

	temp_grid.free()
	return ship
