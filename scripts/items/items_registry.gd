class_name ItemsRegistry
extends RefCounted

var definitions: Dictionary = {}


func register(definition: ItemDef) -> bool:
	if definition == null:
		push_warning("ItemsRegistry: попытка зарегистрировать null definition")
		return false

	if definition.id == &"":
		push_warning("ItemsRegistry: у предмета отсутствует ID")
		return false

	if definitions.has(definition.id):
		push_warning("ItemsRegistry: повторная регистрация предмета: " + String(definition.id))
		return false

	definitions[definition.id] = definition
	return true


func unregister(item_id: StringName) -> void:
	definitions.erase(item_id)


func get_definition(item_id: StringName) -> ItemDef:
	return definitions.get(item_id, null)


func has_item(item_id: StringName) -> bool:
	return definitions.has(item_id)


func get_all_ids() -> Array[StringName]:
	var result: Array[StringName] = []

	for item_id in definitions:
		result.append(item_id)

	return result
	
func generate_mesh(item_id: StringName) -> Mesh:
	var definition := get_definition(item_id)
	if definition == null:
		return null

	if definition.mesh_generator_script != null:
		var generator = definition.mesh_generator_script.new()
		if generator is ItemMeshGenerator:
			return generator.generate(definition)

	return definition.mesh
