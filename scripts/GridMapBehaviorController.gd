class_name GridMapBehaviorController
extends GridMap

var behaviors_by_cell: Dictionary = {} # Vector3i -> BlockBehaviorInstance


## Универсальный метод взаимодействия по лучу (точно как в Ship.gd)
func interact_at(world_hit_pos: Vector3, world_normal: Vector3, interactor: Node = null) -> bool:
	var inside_world := world_hit_pos - world_normal * 0.1
	var cell := local_to_map(to_local(inside_world))

	if behaviors_by_cell.has(cell):
		var b_inst: BlockBehaviorInstance = behaviors_by_cell[cell]
		return b_inst.interact(interactor)

	return false
	
func _ready() -> void:
	# Ждём кадр, чтобы Items_db успел проинициализировать библиотеку блоков в главной сцене
	await get_tree().process_frame
	for cell in get_used_cells():
		sync_cell_behavior(cell)

func sync_cell_behavior(cell: Vector3i, is_destroyed: bool = false, saved_state: Dictionary = {}) -> void:
	if behaviors_by_cell.has(cell):
		var old_inst: BlockBehaviorInstance = behaviors_by_cell[cell]
		if is_instance_valid(old_inst):
			if is_destroyed:
				old_inst.on_destroyed()
			old_inst.queue_free()
		behaviors_by_cell.erase(cell)

	var mesh_idx := get_cell_item(cell)
	if mesh_idx == INVALID_CELL_ITEM:
		return

	var def := Items_db.get_def_by_index(mesh_idx)
	if def != null and def.behavior != null:
		var b_inst := def.behavior.create_instance()
		if b_inst != null:
			add_child(b_inst)
			var local_pos := map_to_local(cell)
			var basis := get_cell_item_basis(cell)
			b_inst.setup(self, cell, local_pos, basis, null, null, {})
			if not saved_state.is_empty() and b_inst.has_method("deserialize_state"):
				b_inst.deserialize_state(saved_state)
			behaviors_by_cell[cell] = b_inst
