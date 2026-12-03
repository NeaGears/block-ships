extends Node
signal initialization_completed

var is_initialized: bool = false
var item_factory := ItemFactory.new()
# Укажи здесь путь к твоей сцене, из которой ты экспортируешь MeshLibrary!
const BLOCK_LIBRARY_SCENE_PATH := "res://resources/scenes/block_library.tscn"
const ELEMENT_LIBRARY_PATH := "res://resources/element_library.tres"
const ITEM_DEFINITIONS_PATH := "res://scripts/items/definitions/"
var items_registry := ItemsRegistry.new()
# --- НОВАЯ БАЗА ДАННЫХ ---
const MULTITOOL_ID: StringName = &"base:multitool"
const BIO_GEL_ID: StringName = &"base:bio_gel"
var defs_by_index: Dictionary:
	get:
		return _get_block_definitions_by_mesh_index()

func _get_block_definitions_by_mesh_index() -> Dictionary:
	var result: Dictionary = {}
	for mesh_index in items_registry.item_ids_by_mesh_index:
		var item_id: StringName = items_registry.get_item_id_for_mesh_index(mesh_index)
		result[mesh_index] = items_registry.get_block_definition(item_id)
	return result
var custom_meshes: Dictionary = {}   # item_id -> Mesh
var custom_icons: Dictionary = {}   # item_id -> Texture2D
var elements_by_id: Dictionary = {}          # StringName -> ElementDef

func initialize(mesh_library: MeshLibrary) -> bool:
	if is_initialized:
		return true

	if mesh_library == null:
		push_error("Items_db: MeshLibrary is null!")
		return false

	init_from_mesh_library(mesh_library)
	init_elements()
	print("start init_custom_items")
	init_custom_items()
	print("finish init_custom_items")
	init_item_definitions()

	is_initialized = true
	initialization_completed.emit()

	print("Items_db: initialization completed")

	return true


func wait_until_initialized() -> void:
	if is_initialized:
		return

	await initialization_completed

func init_elements() -> void:
	elements_by_id.clear()

	if not ResourceLoader.exists(ELEMENT_LIBRARY_PATH):
		push_warning("Items_db: не найдена библиотека элементов: " + ELEMENT_LIBRARY_PATH)
		return

	var lib: ElementLibrary = load(ELEMENT_LIBRARY_PATH)

	for element in lib.elements:
		if element == null or element.id == &"":
			continue

		var stable_id := ItemsRegistry.normalize_id(element.id)
		if items_registry.register(element, stable_id):
			elements_by_id[stable_id] = element

func get_element_by_id(id: StringName) -> ElementDef:
	return items_registry.get_definition(id) as ElementDef

func get_element_runtime_id(id: StringName) -> int:
	var el := get_element_by_id(id)
	return el.runtime_id if el != null else -1

func _create_element_capsule_mesh(col: Color) -> ArrayMesh:
	var arr_mesh := ArrayMesh.new()
	var st := SurfaceTool.new()

	var capsule := CapsuleMesh.new()
	capsule.radius = 0.22
	capsule.height = 0.65

	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.metallic = 0.3
	mat.roughness = 0.2
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 0.4

	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	st.append_from(capsule, 0, Transform3D.IDENTITY)
	st.commit(arr_mesh)
	return arr_mesh
	

func init_from_mesh_library(lib: MeshLibrary) -> void:
	if lib == null:
		return

	items_registry.clear_block_mappings()

	# 1. Загружаем сцену-источник и считываем BlockDef с каждого узла
	if ResourceLoader.exists(BLOCK_LIBRARY_SCENE_PATH):
		var packed_lib: PackedScene = load(BLOCK_LIBRARY_SCENE_PATH)
		var root := packed_lib.instantiate()
		
		for child in root.get_children():
			var def_prop = child.get("def")
			if def_prop is BlockDef:
				var def: BlockDef = def_prop
				
				var idx := lib.find_item_by_name(child.name)
				if idx != -1:
					def.mesh_lib_index = idx
					def.mesh = lib.get_item_mesh(idx)
					items_registry.register_block(def, idx)
					
				else:
					push_warning("Items_db: узел '%s' есть в сцене, но не найден в MeshLibrary!" % child.name)
		
		root.queue_free()
	else:
		push_error("Items_db: не найдена сцена библиотеки по пути: " + BLOCK_LIBRARY_SCENE_PATH)
	


# --- УДОБНЫЕ МЕТОДЫ ДОСТУПА К ДАННЫМ БЛОКОВ ---

func get_def_by_index(mesh_idx: int) -> BlockDef:
	return items_registry.get_block_definition_by_mesh_index(mesh_idx)

func get_def_by_id(id: StringName) -> BlockDef:
	return items_registry.get_block_definition(id)

func get_block_mass(mesh_idx: int) -> float:
	var def := get_def_by_index(mesh_idx)
	return def.mass if def != null else 10.0

func get_block_max_hp(mesh_idx: int) -> float:
	var def := get_def_by_index(mesh_idx)
	return def.max_hp if def != null else 50.0


# --- КАСТОМНЫЕ ПРЕДМЕТЫ (оставляем без изменений) ---

func init_custom_items() -> void:
	
	var dir := DirAccess.open("res://scripts/items/definitions/")
	print(dir)
	if dir == null:
		push_warning("Items_db: не удалось открыть resources/items/")
		return

	dir.list_dir_begin()
	var file_name := dir.get_next()
	print("file_name ", file_name)
	while file_name != "":
		print("file_name ", file_name)
		if not dir.current_is_dir() and file_name.ends_with(".tres"):
			var path := "res://scripts/items/definitions/" + file_name
			var definition := ResourceLoader.load(path) as ItemDef
			print("defination ", definition)
			if definition != null:
				_register_custom_item(definition)
		else:
			print("dir.current_is_dir() = %s file_name.ends_with(.tres) = %s ", not dir.current_is_dir(), file_name.ends_with(".tres"))

		file_name = dir.get_next()

	dir.list_dir_end()


func create_multitool_mesh() -> ArrayMesh:
	var arr_mesh := ArrayMesh.new()
	var st := SurfaceTool.new()

	var body_box := BoxMesh.new()
	body_box.size = Vector3(0.12, 0.16, 0.45)
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.22, 0.25, 0.3)
	body_mat.metallic = 0.6
	body_mat.roughness = 0.3

	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(body_mat)
	st.append_from(body_box, 0, Transform3D.IDENTITY)
	st.commit(arr_mesh)

	var core_box := BoxMesh.new()
	core_box.size = Vector3(0.08, 0.05, 0.25)
	var core_mat := StandardMaterial3D.new()
	core_mat.albedo_color = Color(0.2, 0.95, 0.55)
	core_mat.emission_enabled = true
	core_mat.emission = Color(0.2, 0.95, 0.55)
	core_mat.emission_energy_multiplier = 2.0

	st.clear()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(core_mat)
	st.append_from(core_box, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.09, -0.02)))
	st.commit(arr_mesh)

	return arr_mesh

func create_biogel_mesh() -> ArrayMesh:
	var arr_mesh := ArrayMesh.new()
	var st := SurfaceTool.new()

	var sphere := SphereMesh.new()
	sphere.radius = 0.32
	sphere.height = 0.55
	var gel_mat := StandardMaterial3D.new()
	gel_mat.albedo_color = Color(0.85, 0.2, 0.55)
	gel_mat.emission_enabled = true
	gel_mat.emission = Color(0.85, 0.2, 0.55)
	gel_mat.emission_energy_multiplier = 0.8
	gel_mat.roughness = 0.15

	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(gel_mat)
	st.append_from(sphere, 0, Transform3D.IDENTITY)
	st.commit(arr_mesh)

	return arr_mesh

func get_item_mesh(mesh_index: int, lib: MeshLibrary) -> Mesh:
	if lib != null and mesh_index >= 0 and mesh_index in lib.get_item_list():
		return lib.get_item_mesh(mesh_index)
	return null

func get_item_definition(item_id: StringName) -> ItemDef:
	return items_registry.get_definition(item_id) as ItemDef

func create_item_instance(
	item_id: StringName,
	amount: int = 1,
	saved_data: Dictionary = {}
) -> ItemInstance:
	var definition := items_registry.get_definition(item_id) as ItemDef
	if definition == null:
		push_warning("Items_db: неизвестный предмет: " + String(item_id))
		return null

	return item_factory.create(definition, amount, saved_data)

func init_item_definitions() -> void:

	var directory := DirAccess.open(ITEM_DEFINITIONS_PATH)
	if directory == null:
		push_warning("Items_db: не найдена папка предметов: " + ITEM_DEFINITIONS_PATH)
		return

	directory.list_dir_begin()
	var file_name := directory.get_next()

	while file_name != "":
		if not directory.current_is_dir() and file_name.ends_with(".tres"):
			var resource_path := ITEM_DEFINITIONS_PATH.path_join(file_name)
			var definition := load(resource_path) as ItemDef

			if definition != null:
				items_registry.register(definition)
			else:
				push_warning("Items_db: ресурс не является ItemDef: " + resource_path)

		file_name = directory.get_next()

	directory.list_dir_end()
	
func use_item(
	item_id: StringName,
	amount: int,
	user: Node,
	target: Node = null
) -> Dictionary:
	var definition := items_registry.get_definition(item_id) as ItemDef
	if definition == null:
		return {"success": false, "amount": amount}

	if definition.behavior_script == null:
		return {"success": false, "amount": amount}

	var instance := item_factory.create(definition, amount)
	if instance == null or instance.behavior == null:
		return {"success": false, "amount": amount}

	if not instance.behavior.can_use(user):
		return {"success": false, "amount": amount}

	var success := instance.behavior.use(user, target)

	return {
		"success": success,
		"amount": instance.amount,
		"state": instance.state.duplicate(true)
	}

func get_item_mesh_by_id(item_id: StringName) -> Mesh:
	if item_id == &"":
		return null

	var block_def := get_def_by_id(item_id)
	if block_def != null:
		return block_def.mesh
	return items_registry.generate_mesh(item_id)
	
func get_item_icon_by_id(item_id: StringName) -> Texture2D:
	return items_registry.get_icon(item_id)
	
func get_item_resource_by_id(item_id: StringName) -> Resource:
	return items_registry.get_definition(item_id)
