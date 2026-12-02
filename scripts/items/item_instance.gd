class_name ItemInstance
extends RefCounted

var instance_id: String
var definition: ItemDef
var amount: int = 1
var state: Dictionary = {}
var behavior: ItemBehavior


func setup(
	item_def: ItemDef,
	initial_amount: int = 1,
	initial_state: Dictionary = {}
) -> void:
	definition = item_def
	amount = maxi(initial_amount, 1)
	state = initial_state.duplicate(true)

	if definition.behavior_script != null:
		behavior = definition.behavior_script.new()
		if behavior == null:
			push_error("ItemInstance: не удалось создать поведение")
			return
		if not behavior is ItemBehavior:
			push_error("ItemInstance: скрипт не наследуется от ItemBehavior: " + definition.behavior_script.resource_path)
			behavior = null
			return
		behavior.setup(self)
	else:
		push_warning("ItemInstance: у предмета не назначен behavior_script: " + String(definition.id))
			


func serialize() -> Dictionary:
	var result := {
		"instance_id": instance_id,
		"item_id": String(definition.id),
		"amount": amount,
		"state": state.duplicate(true)
	}

	if behavior != null:
		result["behavior_state"] = behavior.serialize_state()

	return result


func deserialize(data: Dictionary) -> void:
	instance_id = str(data.get("instance_id", ""))
	amount = maxi(int(data.get("amount", 1)), 1)
	state = data.get("state", {}).duplicate(true)

	if behavior != null:
		behavior.deserialize_state(data.get("behavior_state", {}))
		
func handle_input(event: InputEvent, user: Node, target: Node = null) -> bool:
	if definition == null or not definition.is_usable:
		return false

	if behavior == null:
		return false

	if not behavior.can_use(user):
		return false

	return behavior.handle_input(event, user, target)
