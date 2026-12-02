class_name ItemsRegistry
extends RefCounted

var definitions: Dictionary = {}
var generated_meshes: Dictionary = {}


func register(definition: Resource) -> bool:
	if definition == null:
		push_warning("ItemsRegistry: попытка зарегистрировать null definition")
		return false

	var item_id: StringName = definition.get("id")
	if item_id == &"":
		push_warning("ItemsRegistry: у предмета отсутствует ID")
		return false

	if definitions.has(item_id):
		push_warning("ItemsRegistry: повторная регистрация предмета: " + String(item_id))
		return false

	definitions[item_id] = definition
	generated_meshes.erase(item_id)
	return true


func unregister(item_id: StringName) -> void:
	definitions.erase(item_id)
	generated_meshes.erase(item_id)


func get_definition(item_id: StringName) -> Resource:
	return definitions.get(item_id, null)


func has_item(item_id: StringName) -> bool:
	return definitions.has(item_id)


func get_all_ids() -> Array[StringName]:
	var result: Array[StringName] = []

	for item_id in definitions:
		result.append(item_id)

	return result


func generate_mesh(item_id: StringName) -> Mesh:
	if generated_meshes.has(item_id):
		return generated_meshes[item_id]

	var definition := get_definition(item_id)
	if definition == null:
		return null

	var mesh: Mesh = definition.get("mesh")

	if definition is ItemDef and definition.mesh_generator_script != null:
		var generator = definition.mesh_generator_script.new()

		if generator is ItemMeshGenerator:
			mesh = generator.generate(definition)

	elif definition is ElementDef and mesh == null:
		mesh = _create_element_mesh(definition.color)

	if mesh != null:
		generated_meshes[item_id] = mesh

	return mesh


func get_icon(item_id: StringName) -> Texture2D:
	var definition := get_definition(item_id)
	if definition == null:
		return null

	return definition.get("icon")


func _create_element_mesh(color: Color) -> ArrayMesh:
	var arr_mesh := ArrayMesh.new()
	var st := SurfaceTool.new()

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

	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(material)
	st.append_from(capsule, 0, Transform3D.IDENTITY)
	st.commit(arr_mesh)

	return arr_mesh
