class_name ItemBehavior
extends RefCounted

var item: ItemInstance


func setup(item_instance: ItemInstance) -> void:
	item = item_instance


func can_use(_user: Node) -> bool:
	return false


func use(_user: Node, _target: Node = null) -> bool:
	return false


func serialize_state() -> Dictionary:
	return {}


func deserialize_state(_data: Dictionary) -> void:
	pass
