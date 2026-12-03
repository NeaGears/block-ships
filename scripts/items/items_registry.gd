class_name ItemsRegistry
extends RefCounted

## Единственный каталог определений предметов.
## Все предметы адресуются только постоянным StringName ID.
## Числовые индексы существуют здесь исключительно как адаптер MeshLibrary.

const DEFAULT_NAMESPACE: StringName = &"base"

var definitions: Dictionary = {} # StringName -> Resource
var mesh_indices_by_id: Dictionary = {} # StringName -> int (только MeshLibrary)
var item_ids_by_mesh_index: Dictionary = {} # int -> StringName (только MeshLibrary)
var generated_meshes: Dictionary = {} # StringName -> Mesh


static func normalize_id(item_id: StringName) -> StringName:
	if item_id == &"":
		return &""
	var value := String(item_id).strip_edges()
	if value.is_empty():
		return &""
	if not value.contains(":"):
		value = "base:" + value
	return StringName(value)


func register(definition: Resource, item_id: StringName = &"") -> bool:
	if definition == null:
		push_warning("ItemsRegistry: попытка зарегистрировать null definition")
		return false

	var stable_id := normalize_id(item_id)
	if stable_id == &"":
		var raw_id = definition.get("id")
		if raw_id == null:
			push_warning("ItemsRegistry: у ресурса отсутствует ID")
			return false
		stable_id = normalize_id(StringName(raw_id))

	if stable_id == &"":
		push_warning("ItemsRegistry: некорректный Static ID")
		return false

	if definitions.has(stable_id):
		push_warning("ItemsRegistry: повторная регистрация: " + String(stable_id))
		return false

	# ID внутри самого определения и ключ каталога всегда совпадают.
	if definition.get("id") != null:
		definition.set("id", stable_id)

	definitions[stable_id] = definition
	generated_meshes.erase(stable_id)
	return true


func register_block(definition: BlockDef, mesh_index: int) -> bool:
	if definition == null or mesh_index < 0:
		push_warning("ItemsRegistry: некорректная регистрация блока")
		return false

	var stable_id := normalize_id(definition.id)
	if stable_id == &"":
		push_warning("ItemsRegistry: у блока отсутствует Static ID")
		return false

	if item_ids_by_mesh_index.has(mesh_index):
		push_warning("ItemsRegistry: MeshLibrary index уже занят: %d" % mesh_index)
		return false

	if not register(definition, stable_id):
		return false

	mesh_indices_by_id[stable_id] = mesh_index
	item_ids_by_mesh_index[mesh_index] = stable_id
	definition.mesh_lib_index = mesh_index
	return true


func clear_block_mappings() -> void:
	for item_id in mesh_indices_by_id.keys():
		definitions.erase(item_id)
		generated_meshes.erase(item_id)
	mesh_indices_by_id.clear()
	item_ids_by_mesh_index.clear()


func unregister(item_id: StringName) -> void:
	var stable_id := normalize_id(item_id)
	if mesh_indices_by_id.has(stable_id):
		var mesh_index: int = mesh_indices_by_id[stable_id]
		item_ids_by_mesh_index.erase(mesh_index)
		mesh_indices_by_id.erase(stable_id)
	definitions.erase(stable_id)
	generated_meshes.erase(stable_id)


func get_definition(item_id: StringName) -> Resource:
	return definitions.get(normalize_id(item_id), null)


func get_block_definition(item_id: StringName) -> BlockDef:
	return get_definition(item_id) as BlockDef


func get_block_definition_by_mesh_index(mesh_index: int) -> BlockDef:
	var item_id: StringName = item_ids_by_mesh_index.get(mesh_index, &"")
	if item_id == &"":
		return null
	return get_block_definition(item_id)


func get_mesh_index(item_id: StringName) -> int:
	return int(mesh_indices_by_id.get(normalize_id(item_id), -1))


func get_item_id_for_mesh_index(mesh_index: int) -> StringName:
	return item_ids_by_mesh_index.get(mesh_index, &"")


func get_icon(item_id: StringName) -> Texture2D:
	var definition := get_definition(item_id)
	if definition == null:
		return null
	return definition.get("icon") as Texture2D


func has_item(item_id: StringName) -> bool:
	return definitions.has(normalize_id(item_id))


func get_all_ids() -> Array[StringName]:
	var result: Array[StringName] = []
	for item_id in definitions:
		result.append(item_id)
	result.sort()
	return result


func generate_mesh(item_id: StringName) -> Mesh:
	var stable_id := normalize_id(item_id)
	if generated_meshes.has(stable_id):
		return generated_meshes[stable_id]

	var definition := get_definition(stable_id)
	if definition == null:
		return null

	var mesh := definition.get("mesh") as Mesh

	if definition is ItemDef and definition.mesh_generator_script != null:
		var generator = definition.mesh_generator_script.new()
		if generator is ItemMeshGenerator:
			mesh = generator.generate(definition)
	elif definition is ElementDef and mesh == null:
		mesh = _create_element_mesh(definition.color)

	if mesh != null:
		generated_meshes[stable_id] = mesh
	return mesh


func _create_element_mesh(color: Color) -> ArrayMesh:
	var result := ArrayMesh.new()
	var surface := SurfaceTool.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.22
	capsule.height = 0.65

	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = 0.3
	material.roughness = 0.2
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 0.4

	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(material)
	surface.append_from(capsule, 0, Transform3D.IDENTITY)
	surface.commit(result)
	return result
