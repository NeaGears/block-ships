class_name BlockBehaviorRegistry
extends RefCounted

var behaviors_by_cell: Dictionary = {}


func register(cell: Vector3i, instance: BlockBehaviorInstance) -> void:
	if instance == null:
		return

	if behaviors_by_cell.has(cell):
		remove(cell)

	behaviors_by_cell[cell] = instance


func has_behavior(cell: Vector3i) -> bool:
	return behaviors_by_cell.has(cell)


func get_behavior(cell: Vector3i) -> BlockBehaviorInstance:
	var instance := behaviors_by_cell.get(cell) as BlockBehaviorInstance
	if not is_instance_valid(instance):
		return null
	return instance


func get_all_behaviors() -> Array[BlockBehaviorInstance]:
	var result: Array[BlockBehaviorInstance] = []

	for instance in behaviors_by_cell.values():
		if is_instance_valid(instance):
			result.append(instance)

	return result



func remove(cell: Vector3i, destroyed: bool = false) -> void:
	if not behaviors_by_cell.has(cell):
		return

	var instance: BlockBehaviorInstance = behaviors_by_cell[cell]
	behaviors_by_cell.erase(cell)

	if not is_instance_valid(instance):
		return

	if destroyed:
		instance.on_destroyed()
	else:
		instance.on_removed()

	instance.queue_free()


func clear() -> void:
	for cell in behaviors_by_cell.keys():
		remove(cell)
