class_name VoxelMeshBuilder
extends RefCounted

const CHUNK_SIZE := 8

const FACES: Array[Dictionary] = [
	{
		"dir": Vector3i(1, 0, 0),
		"normal": Vector3.RIGHT,
		"verts": [Vector3(0.5, -0.5, 0.5), Vector3(0.5, -0.5, -0.5), Vector3(0.5, 0.5, -0.5), Vector3(0.5, 0.5, 0.5)],
		"uvs": [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	},
	{
		"dir": Vector3i(-1, 0, 0),
		"normal": Vector3.LEFT,
		"verts": [Vector3(-0.5, -0.5, -0.5), Vector3(-0.5, -0.5, 0.5), Vector3(-0.5, 0.5, 0.5), Vector3(-0.5, 0.5, -0.5)],
		"uvs": [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	},
	{
		"dir": Vector3i(0, 1, 0),
		"normal": Vector3.UP,
		"verts": [Vector3(-0.5, 0.5, 0.5), Vector3(0.5, 0.5, 0.5), Vector3(0.5, 0.5, -0.5), Vector3(-0.5, 0.5, -0.5)],
		"uvs": [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	},
	{
		"dir": Vector3i(0, -1, 0),
		"normal": Vector3.DOWN,
		"verts": [Vector3(-0.5, -0.5, -0.5), Vector3(0.5, -0.5, -0.5), Vector3(0.5, -0.5, 0.5), Vector3(-0.5, -0.5, 0.5)],
		"uvs": [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	},
	{
		"dir": Vector3i(0, 0, 1),
		"normal": Vector3.BACK,
		"verts": [Vector3(-0.5, -0.5, 0.5), Vector3(0.5, -0.5, 0.5), Vector3(0.5, 0.5, 0.5), Vector3(-0.5, 0.5, 0.5)],
		"uvs": [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	},
	{
		"dir": Vector3i(0, 0, -1),
		"normal": Vector3.FORWARD,
		"verts": [Vector3(0.5, -0.5, -0.5), Vector3(-0.5, -0.5, -0.5), Vector3(-0.5, 0.5, -0.5), Vector3(0.5, 0.5, -0.5)],
		"uvs": [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	}
]

static var _cached_materials: Dictionary = {} # StringName -> Material
static var _solid_cache: Dictionary = {}      # StringName -> bool

static func precache_materials(mesh_lib: MeshLibrary) -> void:
	if mesh_lib == null:
		return
	for mesh_index in mesh_lib.get_item_list():
		var item_id := Items_db.items_registry.get_item_id_for_mesh_index(mesh_index)
		if item_id == &"":
			continue
		_get_material_for_item(item_id, mesh_lib)
		_is_block_solid(item_id)

## Тяжёлая часть: собирает сырые массивы вершин и треугольников коллизии (выполняется в фоновом потоке!)
static func build_raw_buffers(cells: Dictionary, cell_size: Vector3 = Vector3.ONE) -> Dictionary:
	var buffers: Dictionary = {}
	var col_faces := PackedVector3Array()
	if cells.is_empty():
		return {"surfaces": buffers, "col_faces": col_faces}

	var tri_indices: Array[int] = []
	for s in "0,2,1,0,3,2".split(","):
		tri_indices.append(int(s))

	for cell: Vector3i in cells.keys():
		var item_id: StringName = cells[cell]
		var block_center := Vector3(cell) * cell_size

		for face in FACES:
			var neighbor: Vector3i = cell + face["dir"]
			if cells.has(neighbor) and _is_block_solid(cells[neighbor]):
				continue

			var buf: Dictionary
			if buffers.has(item_id):
				buf = buffers[item_id]
			else:
				buf = {
					"verts": PackedVector3Array(),
					"normals": PackedVector3Array(),
					"uvs": PackedVector2Array()
				}
				buffers[item_id] = buf

			var v: Array = face["verts"]
			var uvs: Array = face["uvs"]
			var normal: Vector3 = face["normal"]

			var verts_arr: PackedVector3Array = buf["verts"]
			var norms_arr: PackedVector3Array = buf["normals"]
			var uvs_arr: PackedVector2Array = buf["uvs"]

			for idx in tri_indices:
				var vert_pos: Vector3 = block_center + v[idx] * cell_size
				verts_arr.append(vert_pos)
				norms_arr.append(normal)
				uvs_arr.append(uvs[idx])
				col_faces.append(vert_pos)

	return {"surfaces": buffers, "col_faces": col_faces}


## Быстрая сборка ArrayMesh из готовых буферов (вызывается в главном потоке)
static func commit_buffers_to_mesh(raw_data: Dictionary, mesh_lib: MeshLibrary) -> ArrayMesh:
	var arr_mesh := ArrayMesh.new()
	var buffers: Dictionary = raw_data.get("surfaces", {})
	var surface_idx := 0

	for item_id: StringName in buffers.keys():
		var buf: Dictionary = buffers[item_id]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = buf["verts"]
		arrays[Mesh.ARRAY_NORMAL] = buf["normals"]
		arrays[Mesh.ARRAY_TEX_UV] = buf["uvs"]

		arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mat := _get_material_for_item(item_id, mesh_lib)
		if mat != null:
			arr_mesh.surface_set_material(surface_idx, mat)
		surface_idx += 1

	return arr_mesh

static func build_mesh(cells: Dictionary, mesh_lib: MeshLibrary, cell_size: Vector3 = Vector3.ONE) -> ArrayMesh:
	var raw_data := build_raw_buffers(cells, cell_size)
	return commit_buffers_to_mesh(raw_data, mesh_lib)

static func is_cell_exposed(cell: Vector3i, cells: Dictionary) -> bool:
	for face in FACES:
		var neighbor: Vector3i = cell + face["dir"]
		if not cells.has(neighbor) or not _is_block_solid(cells[neighbor]):
			return true
	return false

static func _is_block_solid(item_id: StringName) -> bool:
	if _solid_cache.has(item_id):
		return _solid_cache[item_id]
	var def : BlockDef = Items_db.get_def_by_id(item_id)
	var solid: bool = def.is_solid if def != null else true
	_solid_cache[item_id] = solid
	return solid

static func _get_material_for_item(item_id: StringName, mesh_lib: MeshLibrary) -> Material:
	if _cached_materials.has(item_id):
		return _cached_materials[item_id]
	var mat: Material = null
	var mesh: Mesh = Items_db.get_item_mesh_by_id(item_id)
	
	if mesh != null and mesh.get_surface_count() > 0:
		mat = mesh.surface_get_material(0)

	if mat == null:
		var fallback := StandardMaterial3D.new()
		fallback.albedo_color = Color(0.5, 0.5, 0.55)
		mat = fallback

	_cached_materials[item_id] = mat

	return mat

static func build_chunk_buffers(target_cells: Dictionary, all_cells: Dictionary, cell_size: Vector3 = Vector3.ONE) -> Dictionary:
	var buffers: Dictionary = {}
	var col_faces := PackedVector3Array()
	if target_cells.is_empty():
		return {"surfaces": buffers, "col_faces": col_faces}

	var tri_indices: Array[int] = []
	tri_indices.append_array([0, 2, 1, 0, 3, 2])


	for cell: Vector3i in target_cells.keys():
		var item_id: StringName = target_cells[cell]
		var block_center := Vector3(cell) * cell_size

		for face in FACES:
			var neighbor: Vector3i = cell + face["dir"]
			if all_cells.has(neighbor) and _is_block_solid(all_cells[neighbor]):
				continue

			var buf: Dictionary
			if buffers.has(item_id):
				buf = buffers[item_id]
			else:
				buf = {
					"verts": PackedVector3Array(),
					"normals": PackedVector3Array(),
					"uvs": PackedVector2Array()
				}
				buffers[item_id] = buf

			var v: Array = face["verts"]
			var uvs: Array = face["uvs"]
			var normal: Vector3 = face["normal"]

			var verts_arr: PackedVector3Array = buf["verts"]
			var norms_arr: PackedVector3Array = buf["normals"]
			var uvs_arr: PackedVector2Array = buf["uvs"]

			for idx in tri_indices:
				var vert_pos: Vector3 = block_center + v[idx] * cell_size
				verts_arr.append(vert_pos)
				norms_arr.append(normal)
				uvs_arr.append(uvs[idx])
				col_faces.append(vert_pos)

	return {"surfaces": buffers, "col_faces": col_faces}


## Распределяет клетки по чанкам и строит геометрию каждого чанка.
## Вызывается из фонового потока.
static func build_raw_chunk_buffers(
	cells: Dictionary,
	cell_size: Vector3 = Vector3.ONE
) -> Dictionary:
	var chunks: Dictionary = {}

	if cells.is_empty():
		return chunks

	# Сначала распределяем клетки по чанкам.
	for cell: Vector3i in cells.keys():
		var chunk_coord := Vector3i(
			floori(float(cell.x) / CHUNK_SIZE),
			floori(float(cell.y) / CHUNK_SIZE),
			floori(float(cell.z) / CHUNK_SIZE)
		)

		if not chunks.has(chunk_coord):
			chunks[chunk_coord] = {
				"cells": {}
			}

		chunks[chunk_coord]["cells"][cell] = cells[cell]

	# Затем строим геометрию каждого чанка.
	# Важно передавать полный словарь cells для проверки соседей
	# на границах чанков.
	for chunk_coord: Vector3i in chunks.keys():
		var chunk_cells: Dictionary = chunks[chunk_coord]["cells"]

		chunks[chunk_coord]["raw_buffers"] = build_chunk_buffers(
			chunk_cells,
			cells,
			cell_size
		)

	return chunks


## Временная совместимость со старой системой цельного меша.
## Объединяет уже построенные чанки без повторной генерации геометрии.
static func merge_chunk_buffers(chunks: Dictionary) -> Dictionary:
	var surfaces: Dictionary = {}
	var col_faces := PackedVector3Array()

	for chunk_coord: Vector3i in chunks.keys():
		var raw_data: Dictionary = chunks[chunk_coord]["raw_buffers"]

		var chunk_surfaces: Dictionary = raw_data.get("surfaces", {})

		for item_id: StringName in chunk_surfaces.keys():
			var chunk_buf: Dictionary = chunk_surfaces[item_id]

			if not surfaces.has(item_id):
				surfaces[item_id] = {
					"verts": PackedVector3Array(),
					"normals": PackedVector3Array(),
					"uvs": PackedVector2Array()
				}

			var target_buf: Dictionary = surfaces[item_id]
			target_buf["verts"].append_array(chunk_buf["verts"])
			target_buf["normals"].append_array(chunk_buf["normals"])
			target_buf["uvs"].append_array(chunk_buf["uvs"])

		col_faces.append_array(
			raw_data.get("col_faces", PackedVector3Array())
		)

	return {
		"surfaces": surfaces,
		"col_faces": col_faces
	}
