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
static var _cached_face_uvs: Dictionary = {} # StringName -> direction -> local-corner-key -> UV
static var _solid_cache: Dictionary = {}      # StringName -> bool
static var _source_scene_root: Node = null
static var _uv_mode_cache: Dictionary = {}
const CONTINUOUS_UV_SCALE: float = 1.0


static func _continuous_face_uv(
	pos: Vector3,
	face_dir: Vector3i
) -> Vector2:
	var uv: Vector2

	if face_dir.x != 0:
		uv = Vector2(pos.z, pos.y)
	elif face_dir.y != 0:
		uv = Vector2(pos.x, pos.z)
	else:
		uv = Vector2(pos.x, pos.y)

	return uv * CONTINUOUS_UV_SCALE

static func precache_materials(mesh_lib: MeshLibrary) -> void:
	if mesh_lib == null:
		return

	# MeshLibrary хранит Mesh, но не обязательно сохраняет surface_material_override
	# исходного MeshInstance3D. Поэтому один раз читаем эффективные материалы
	# из исходной сцены библиотеки до запуска фоновой генерации чанков.
	if _source_scene_root == null and ResourceLoader.exists(Items_db.BLOCK_LIBRARY_SCENE_PATH):
		var packed_scene: PackedScene = load(Items_db.BLOCK_LIBRARY_SCENE_PATH)
		if packed_scene != null:
			_source_scene_root = packed_scene.instantiate()

	for mesh_index in mesh_lib.get_item_list():
		var item_id := Items_db.items_registry.get_item_id_for_mesh_index(mesh_index)
		if item_id == &"":
			continue

		if not _cached_materials.has(item_id):
			var material: Material = null
			if _source_scene_root != null:
				var node_name := mesh_lib.get_item_name(mesh_index)
				var source_node := _source_scene_root.get_node_or_null(NodePath(String(node_name)))
				if source_node is MeshInstance3D and source_node.mesh != null and source_node.mesh.get_surface_count() > 0:
					material = source_node.get_active_material(0)

			if material != null:
				_cached_materials[item_id] = material
			else:
				_get_material_for_item(item_id, mesh_lib)
		_uv_mode_cache[item_id] = _get_uv_mode(item_id)
		_cache_face_uvs_for_item(item_id)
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
		var uv_mode: int = _uv_mode_cache.get(item_id, BlockDef.UVMode.PER_BLOCK)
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
			var uvs: Array

			if uv_mode == BlockDef.UVMode.CONTINUOUS:
				uvs = []
				for idx in range(4):
					var local_pos: Vector3 = v[idx]
					var world_pos: Vector3 = block_center + local_pos * cell_size
					uvs.append(_continuous_face_uv(world_pos, face["dir"]))
			else:
				uvs = _get_face_uvs(item_id, face)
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

static func _uv_corner_key(p: Vector3) -> String:
	return "%d,%d,%d" % [roundi(p.x * 10000.0), roundi(p.y * 10000.0), roundi(p.z * 10000.0)]


## Один раз извлекает UV исходного меша MeshLibrary и раскладывает их по шести направлениям.
## Это выполняется при precache_materials() в главном потоке, до фоновой генерации чанков.
static func _cache_face_uvs_for_item(item_id: StringName) -> void:
	if _cached_face_uvs.has(item_id):
		return

	var result: Dictionary = {}
	var mesh: Mesh = Items_db.get_item_mesh_by_id(item_id)
	if mesh == null:
		_cached_face_uvs[item_id] = result
		return

	var aabb := mesh.get_aabb()
	var size := aabb.size
	if is_zero_approx(size.x) or is_zero_approx(size.y) or is_zero_approx(size.z):
		_cached_face_uvs[item_id] = result
		return

	for surface_idx in range(mesh.get_surface_count()):
		var arrays: Array = mesh.surface_get_arrays(surface_idx)
		if arrays.size() <= Mesh.ARRAY_TEX_UV:
			continue

		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		if vertices.is_empty() or uvs.size() != vertices.size():
			continue

		# Prefer the mesh's authored normals. Triangle winding is not guaranteed
		# to match the face orientation used by the voxel builder.
		var normals := PackedVector3Array()
		var normal_data: Variant = arrays[Mesh.ARRAY_NORMAL]
		if normal_data is PackedVector3Array:
			normals = normal_data

		var triangle_indices := PackedInt32Array()
		var index_data: Variant = arrays[Mesh.ARRAY_INDEX]
		if index_data is PackedInt32Array:
			triangle_indices = index_data

		if triangle_indices.is_empty():
			for vertex_index in range(vertices.size()):
				triangle_indices.append(vertex_index)

		for tri_start in range(0, triangle_indices.size() - 2, 3):
			var i0: int = triangle_indices[tri_start]
			var i1: int = triangle_indices[tri_start + 1]
			var i2: int = triangle_indices[tri_start + 2]
			if i0 >= vertices.size() or i1 >= vertices.size() or i2 >= vertices.size():
				continue

			var p0: Vector3 = vertices[i0]
			var p1: Vector3 = vertices[i1]
			var p2: Vector3 = vertices[i2]

			var n := Vector3.ZERO
			if normals.size() == vertices.size():
				n = (normals[i0] + normals[i1] + normals[i2]).normalized()
			if n.length_squared() < 0.5:
				n = (p1 - p0).cross(p2 - p0).normalized()
			if n.length_squared() < 0.5:
				continue

			var axis := Vector3i.ZERO
			if absf(n.x) >= absf(n.y) and absf(n.x) >= absf(n.z):
				axis.x = 1 if n.x >= 0.0 else -1
			elif absf(n.y) >= absf(n.z):
				axis.y = 1 if n.y >= 0.0 else -1
			else:
				axis.z = 1 if n.z >= 0.0 else -1

			if not result.has(axis):
				result[axis] = {}

			for source_index in [i0, i1, i2]:
				var source_pos: Vector3 = vertices[source_index]
				var local_pos := Vector3(
					(source_pos.x - aabb.position.x) / size.x - 0.5,
					(source_pos.y - aabb.position.y) / size.y - 0.5,
					(source_pos.z - aabb.position.z) / size.z - 0.5
				)
				result[axis][_uv_corner_key(local_pos)] = uvs[source_index]

	_cached_face_uvs[item_id] = result


static func _get_face_uvs(item_id: StringName, face: Dictionary) -> Array:
	var fallback: Array = face["uvs"]
	if not _cached_face_uvs.has(item_id):
		return fallback
	var by_direction: Dictionary = _cached_face_uvs[item_id]
	var direction: Vector3i = face["dir"]
	if not by_direction.has(direction):
		return fallback
	var corner_uvs: Dictionary = by_direction[direction]
	var result: Array = []
	for vertex: Vector3 in face["verts"]:
		var key := _uv_corner_key(vertex)
		if not corner_uvs.has(key):
			return fallback
		result.append(corner_uvs[key])
	return result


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

static func build_chunk_buffers(target_cells: Dictionary, all_cells: Dictionary, cell_size: Vector3 = Vector3.ONE, excluded_cells: Dictionary = {}, orientations: Dictionary = {}) -> Dictionary:
	var buffers: Dictionary = {}
	var col_faces := PackedVector3Array()
	if target_cells.is_empty():
		return {"surfaces": buffers, "col_faces": col_faces}

	var tri_indices: Array[int] = []
	tri_indices.append_array([0, 2, 1, 0, 3, 2])


	for cell: Vector3i in target_cells.keys():
		if excluded_cells.has(cell):
			continue
		var item_id: StringName = target_cells[cell]
		var block_center := Vector3(cell) * cell_size
		var uv_mode: int = _uv_mode_cache.get(item_id, BlockDef.UVMode.PER_BLOCK)
		var orientation: Basis = orientations.get(cell, Basis.IDENTITY)
		var inverse_orientation := orientation.inverse()
		for world_face in FACES:
			var neighbor: Vector3i = cell + world_face["dir"]
			if all_cells.has(neighbor) and _is_block_solid(all_cells[neighbor]):
				continue

			# Подбираем локальную грань блока, которая после поворота смотрит
			# в направление текущей мировой грани. Так поворачиваются и UV.
			var local_face: Dictionary = world_face
			var local_normal: Vector3 = (inverse_orientation * world_face["normal"]).round()
			for candidate in FACES:
				if candidate["normal"].dot(local_normal) > 0.99:
					local_face = candidate
					break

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

			var local_verts: Array = local_face["verts"]
			var uvs: Array = _get_face_uvs(item_id, local_face)
			var normal: Vector3 = world_face["normal"]

			var verts_arr: PackedVector3Array = buf["verts"]
			var norms_arr: PackedVector3Array = buf["normals"]
			var uvs_arr: PackedVector2Array = buf["uvs"]

			for idx in tri_indices:
				var vert_pos: Vector3 = block_center + (orientation * local_verts[idx]) * cell_size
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

static func _get_uv_mode(item_id: StringName) -> int:
	var def: BlockDef = Items_db.get_def_by_id(item_id)
	if def == null:
		return BlockDef.UVMode.PER_BLOCK
	return def.uv_mode
