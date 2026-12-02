class_name ItemFactory
extends RefCounted

func create(
	definition: ItemDef,
	amount: int = 1,
	saved_data: Dictionary = {}
) -> ItemInstance:
	if definition == null:
		return null

	var instance := ItemInstance.new()
	instance.setup(definition, amount)

	if not saved_data.is_empty():
		instance.deserialize(saved_data)

	return instance
