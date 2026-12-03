class_name GridMapBehaviorController
extends GridMap

var behavior_registry := BlockBehaviorRegistry.new()
var behavior_factory := BlockBehaviorFactory.new()
func get_behavior_at(cell: Vector3i) -> BlockBehaviorInstance:
	return behavior_registry.get_behavior(cell)
	
## Универсальный метод взаимодействия по лучу (точно как в Ship.gd)
func interact_at(world_hit_pos: Vector3, world_normal: Vector3, interactor: Node = null) -> bool:
	var inside_world := world_hit_pos - world_normal * 0.1
	var cell := local_to_map(to_local(inside_world))

	var b_inst := behavior_registry.get_behavior(cell)
	if b_inst != null:
		return b_inst.interact(interactor)

	return false
	
func _ready() -> void:
	await Items_db.wait_until_initialized()

	for cell in get_used_cells():
		sync_cell_behavior(cell)

func sync_cell_behavior(cell: Vector3i, is_destroyed: bool = false, saved_state: Dictionary = {}) -> void:
	if behavior_registry.has_behavior(cell):
		behavior_registry.remove(cell, is_destroyed)

	var mesh_index := get_cell_item(cell)
	if mesh_index == INVALID_CELL_ITEM:
		return

	var item_id := Items_db.items_registry.get_item_id_for_mesh_index(mesh_index)
	if item_id == &"":
		return

	var def := Items_db.get_def_by_id(item_id)
	if def != null and def.behavior != null:
		var local_pos := map_to_local(cell)
		var basis := get_cell_item_basis(cell)

		var b_inst := behavior_factory.create(
			def.behavior,
			self,
			self,
			cell,
			local_pos,
			basis,
			null,
			null,
			{},
			saved_state
		)

		if b_inst != null:
			behavior_registry.register(cell, b_inst)
