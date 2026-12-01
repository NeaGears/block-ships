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
					temp_grid.set_cell_item(cell, Items_db.HULL)
				elif is_roof:
					if absi(x) <= 1 and absi(z) <= 1:
						temp_grid.set_cell_item(cell, Items_db.WINDOW)
					else:
						temp_grid.set_cell_item(cell, Items_db.HULL)
				elif is_front:
					if absi(x) <= 1 and y >= 1 and y <= 3:
						temp_grid.set_cell_item(cell, Items_db.WINDOW)
					else:
						temp_grid.set_cell_item(cell, Items_db.HULL)
				elif is_back:
					if x == 0 and (y == 1 or y == 2):
						temp_grid.set_cell_item(cell, Items_db.AIRLOCK)
					else:
						temp_grid.set_cell_item(cell, Items_db.HULL)
				elif is_wall_x:
					if absi(z) <= 1 and y == 2:
						temp_grid.set_cell_item(cell, Items_db.WINDOW)
					else:
						temp_grid.set_cell_item(cell, Items_db.HULL)

	# Кокпит у панорамного носа (смотрит в -Z)
	temp_grid.set_cell_item(Vector3i(0, 1, -2), Items_db.COCKPIT, 0)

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
