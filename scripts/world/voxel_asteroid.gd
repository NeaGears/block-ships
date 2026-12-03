class_name VoxelAsteroid
extends StaticBody3D

const NEIGHBOR_DIRS: Array[Vector3i] = [
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
	Vector3i(0, 1, 0), Vector3i(0, -1, 0),
	Vector3i(0, 0, 1), Vector3i(0, 0, -1)
]
var _drift_velocity: Vector3 = Vector3.ZERO
var _angular_drift: Vector3 = Vector3.ZERO
const CHUNK_SIZE := 8

var cells: Dictionary = {}          # Vector3i -> Static item ID
var _mesh_lib: MeshLibrary
var cell_size: Vector3 = Vector3.ONE

# Режим целого шаблона (до первого укуса)
var _is_whole_template: bool = false
var _whole_mesh_inst: MeshInstance3D
var _whole_col_shape: CollisionShape3D

# Чанковый режим (активируется мгновенно при первом изменении блока)
var _chunks: Dictionary = {}        # chunk_coord (Vector3i) -> { "cells": Dictionary, "mesh_inst": MeshInstance3D, "col_shape": CollisionShape3D }
var _dirty_chunks: Array[Vector3i] = []

# Переменные для WaypointHUD и расчёта массы
var mass: float = 100.0
var center_of_mass: Vector3 = Vector3.ZERO

func _init() -> void:
	collision_layer = 1 | 2
	collision_mask = 1 | 2
	add_to_group("asteroids")
	set_process(false)

func _ready() -> void:
	if _dirty_chunks.is_empty():
		set_process(false)

func _process(delta: float) -> void:
	# 1. Плавный кинематографичный разлёт отрезанного осколка
	if _drift_velocity.length_squared() > 0.0001 or _angular_drift.length_squared() > 0.0001:
		global_position += _drift_velocity * delta
		rotate_object_local(Vector3.RIGHT, _angular_drift.x * delta)
		rotate_object_local(Vector3.UP, _angular_drift.y * delta)
		rotate_object_local(Vector3.FORWARD, _angular_drift.z * delta)

		# Плавное торможение в вакууме за ~6-8 секунд
		_drift_velocity = _drift_velocity.lerp(Vector3.ZERO, delta * 0.9)
		_angular_drift = _angular_drift.lerp(Vector3.ZERO, delta * 0.9)

	# 2. Достраиваем фоновые суб-чанки после первичной разбивки
	var budget := 4
	while not _dirty_chunks.is_empty() and budget > 0:
		var c_coord: Vector3i = _dirty_chunks.pop_front()
		_rebuild_single_chunk(c_coord)
		budget -= 1

	if _dirty_chunks.is_empty():
		if not _is_whole_template:
			if _whole_mesh_inst != null:
				_whole_mesh_inst.queue_free()
				_whole_mesh_inst = null
			if _whole_col_shape != null:
				_whole_col_shape.queue_free()
				_whole_col_shape = null
		

		# Выключаем _process только когда и все чанки готовы, и осколок полностью остановился
		if _drift_velocity.length_squared() <= 0.0001 and _angular_drift.length_squared() <= 0.0001:
			set_process(false)

func setup(initial_cells: Dictionary, lib: MeshLibrary, c_size: Vector3 = Vector3.ONE) -> void:
	cells = initial_cells
	_mesh_lib = lib
	cell_size = c_size
	_recalculate_mass_and_com()
	_convert_to_chunks(Vector3i.ZERO, true)

func setup_from_template(template_cells: Dictionary, shared_mesh: ArrayMesh, shared_shape: ConcavePolygonShape3D, lib: MeshLibrary, c_size: Vector3 = Vector3.ONE, precomputed_mass: float = -1.0, precomputed_com: Vector3 = Vector3.ZERO) -> void:
	cells = template_cells
	_is_whole_template = true
	_mesh_lib = lib
	cell_size = c_size

	_whole_mesh_inst = MeshInstance3D.new()
	_whole_mesh_inst.name = "WholeAsteroidMesh"
	_whole_mesh_inst.mesh = shared_mesh
	_whole_mesh_inst.custom_aabb = AABB(Vector3(-60, -60, -60), Vector3(120, 120, 120))
	_whole_mesh_inst.visibility_range_end = 460.0
	_whole_mesh_inst.visibility_range_end_margin = 30.0
	_whole_mesh_inst.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	add_child(_whole_mesh_inst)

	_whole_col_shape = CollisionShape3D.new()
	_whole_col_shape.name = "WholeAsteroidCollider"
	add_child(_whole_col_shape)
	_whole_col_shape.shape = shared_shape

	if precomputed_mass > 0.0:
		mass = precomputed_mass
		center_of_mass = precomputed_com
	else:
		_recalculate_mass_and_com()

func _cell_to_chunk(cell: Vector3i) -> Vector3i:
	return Vector3i(
		floori(float(cell.x) / CHUNK_SIZE),
		floori(float(cell.y) / CHUNK_SIZE),
		floori(float(cell.z) / CHUNK_SIZE)
	)

func _convert_to_chunks(priority_chunk: Vector3i, build_all_now: bool = false) -> void:
	_is_whole_template = false
	cells = cells.duplicate()
	_chunks.clear()
	_dirty_chunks.clear()

	for cell: Vector3i in cells.keys():
		var c_coord := _cell_to_chunk(cell)
		if not _chunks.has(c_coord):
			_chunks[c_coord] = {
				"cells": {},
				"mesh_inst": null,
				"col_shape": null
			}
		_chunks[c_coord]["cells"][cell] = cells[cell]

	if build_all_now:
		for c_coord: Vector3i in _chunks.keys():
			_rebuild_single_chunk(c_coord)
		return

	var immediate_chunks: Array[Vector3i] = [priority_chunk]
	for dir in [Vector3i.LEFT, Vector3i.RIGHT, Vector3i.UP, Vector3i.DOWN, Vector3i.FORWARD, Vector3i.BACK]:
		var n_coord: Vector3i = priority_chunk + dir
		if _chunks.has(n_coord):
			immediate_chunks.append(n_coord)

	for c_coord in immediate_chunks:
		if _chunks.has(c_coord):
			_rebuild_single_chunk(c_coord)

	for c_coord: Vector3i in _chunks.keys():
		if not (c_coord in immediate_chunks):
			_dirty_chunks.append(c_coord)

	if _dirty_chunks.is_empty():
		if _whole_mesh_inst != null:
			_whole_mesh_inst.queue_free()
			_whole_mesh_inst = null
		if _whole_col_shape != null:
			_whole_col_shape.queue_free()
			_whole_col_shape = null
	else:
		if _whole_mesh_inst != null:
			_whole_mesh_inst.visible = false
		if _whole_col_shape != null:
			_whole_col_shape.disabled = true
		set_process(true)

func _rebuild_single_chunk(c_coord: Vector3i) -> void:
	if not _chunks.has(c_coord):
		return

	var chunk: Dictionary = _chunks[c_coord]
	var c_cells: Dictionary = chunk["cells"]

	if c_cells.is_empty():
		if chunk["mesh_inst"] != null and is_instance_valid(chunk["mesh_inst"]):
			chunk["mesh_inst"].queue_free()
		if chunk["col_shape"] != null and is_instance_valid(chunk["col_shape"]):
			chunk["col_shape"].queue_free()
		_chunks.erase(c_coord)
		return

	var raw_data := VoxelMeshBuilder.build_chunk_buffers(c_cells, cells, cell_size)
	var arr_mesh := VoxelMeshBuilder.commit_buffers_to_mesh(raw_data, _mesh_lib)

	var mesh_inst: MeshInstance3D = chunk["mesh_inst"]
	if mesh_inst == null or not is_instance_valid(mesh_inst):
		mesh_inst = MeshInstance3D.new()
		mesh_inst.name = "ChunkMesh_%d_%d_%d" % [c_coord.x, c_coord.y, c_coord.z]
		mesh_inst.visibility_range_end = 460.0
		mesh_inst.visibility_range_end_margin = 30.0
		mesh_inst.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		add_child(mesh_inst)
		chunk["mesh_inst"] = mesh_inst

	mesh_inst.mesh = arr_mesh
	var chunk_min := Vector3(c_coord * CHUNK_SIZE) * cell_size - cell_size
	var chunk_size := Vector3.ONE * (float(CHUNK_SIZE) + 2.0) * cell_size
	mesh_inst.custom_aabb = AABB(chunk_min, chunk_size)

	var col_shape: CollisionShape3D = chunk["col_shape"]
	if col_shape == null or not is_instance_valid(col_shape):
		col_shape = CollisionShape3D.new()
		col_shape.name = "ChunkCol_%d_%d_%d" % [c_coord.x, c_coord.y, c_coord.z]
		add_child(col_shape)
		chunk["col_shape"] = col_shape

	var col_faces: PackedVector3Array = raw_data.get("col_faces", PackedVector3Array())
	if not col_faces.is_empty():
		var trimesh := ConcavePolygonShape3D.new()
		trimesh.backface_collision = true
		trimesh.set_faces(col_faces)
		col_shape.shape = trimesh
	else:
		col_shape.shape = null

func _recalculate_mass_and_com() -> void:
	if cells.is_empty():
		return
	var total_mass := 0.0
	var weighted_sum := Vector3.ZERO
	for cell: Vector3i in cells.keys():
		var block_def: BlockDef = Items_db.get_def_by_id(cells[cell])
		var m: float = block_def.mass if block_def != null else 15.0
		total_mass += m
		weighted_sum += map_to_local(cell) * m

	mass = maxf(total_mass, 10.0)
	center_of_mass = weighted_sum / maxf(total_mass, 1.0)

func _adjust_mass_incremental(cell: Vector3i, delta_mass: float) -> void:
	var new_mass := maxf(mass + delta_mass, 10.0)
	if new_mass > 10.0:
		center_of_mass = (center_of_mass * mass + map_to_local(cell) * delta_mass) / new_mass
	mass = new_mass

# --- СОВМЕСТИМОСТЬ С API GRIDMAP ---

func local_to_map(local_pos: Vector3) -> Vector3i:
	return Vector3i(
		roundi(local_pos.x / cell_size.x),
		roundi(local_pos.y / cell_size.y),
		roundi(local_pos.z / cell_size.z)
	)

func map_to_local(map_pos: Vector3i) -> Vector3:
	return Vector3(map_pos) * cell_size

func get_cell_item_id(cell: Vector3i) -> StringName:
	return cells.get(cell, &"")

# Совместимость с API GridMap: индекс существует только на границе.
func get_cell_item(cell: Vector3i) -> int:
	var item_id := get_cell_item_id(cell)
	if item_id == &"":
		return GridMap.INVALID_CELL_ITEM
	return Items_db.items_registry.get_mesh_index(item_id)

func get_used_cells() -> Array[Vector3i]:
	var res: Array[Vector3i] = []
	res.assign(cells.keys())
	return res

func set_cell_item(cell: Vector3i, mesh_index: int) -> void:
	if mesh_index == GridMap.INVALID_CELL_ITEM:
		set_cell_item_id(cell, &"")
		return
	var item_id := Items_db.items_registry.get_item_id_for_mesh_index(mesh_index)
	if item_id == &"":
		push_warning("VoxelAsteroid: неизвестный MeshLibrary index: " + str(mesh_index))
		return
	set_cell_item_id(cell, item_id)


func set_cell_item_id(cell: Vector3i, item_id: StringName) -> void:
	var c_coord := _cell_to_chunk(cell)

	if item_id == &"":
		if not cells.has(cell):
			return
		var old_id: StringName = cells[cell]

		if _is_whole_template:
			_convert_to_chunks(c_coord, false)

		cells.erase(cell)
		if _chunks.has(c_coord):
			_chunks[c_coord]["cells"].erase(cell)

		if cells.is_empty():
			queue_free()
			return

		var old_def: BlockDef = Items_db.get_def_by_id(old_id)
		var m: float = old_def.mass if old_def != null else 15.0
		_adjust_mass_incremental(cell, -m)

		_update_affected_chunks(cell, c_coord)
		_check_split_after_removal(cell)
	else:
		if _is_whole_template:
			_convert_to_chunks(c_coord, false)

		var old_id: StringName = cells.get(cell, &"")
		cells[cell] = item_id
		if not _chunks.has(c_coord):
			_chunks[c_coord] = {"cells": {}, "mesh_inst": null, "col_shape": null}
		_chunks[c_coord]["cells"][cell] = item_id

		if old_id != &"":
			var old_def: BlockDef = Items_db.get_def_by_id(old_id)
			_adjust_mass_incremental(cell, -(old_def.mass if old_def != null else 15.0))
		var new_def: BlockDef = Items_db.get_def_by_id(item_id)
		_adjust_mass_incremental(cell, new_def.mass if new_def != null else 15.0)

		_update_affected_chunks(cell, c_coord)


func _update_affected_chunks(cell: Vector3i, c_coord: Vector3i) -> void:
	_rebuild_single_chunk(c_coord)

	var local_in_chunk := Vector3i(
		posmod(cell.x, CHUNK_SIZE),
		posmod(cell.y, CHUNK_SIZE),
		posmod(cell.z, CHUNK_SIZE)
	)
	if local_in_chunk.x == 0:
		_rebuild_single_chunk(c_coord + Vector3i.LEFT)
	elif local_in_chunk.x == CHUNK_SIZE - 1:
		_rebuild_single_chunk(c_coord + Vector3i.RIGHT)

	if local_in_chunk.y == 0:
		_rebuild_single_chunk(c_coord + Vector3i.DOWN)
	elif local_in_chunk.y == CHUNK_SIZE - 1:
		_rebuild_single_chunk(c_coord + Vector3i.UP)

	if local_in_chunk.z == 0:
		_rebuild_single_chunk(c_coord + Vector3i.FORWARD)
	elif local_in_chunk.z == CHUNK_SIZE - 1:
		_rebuild_single_chunk(c_coord + Vector3i.BACK)

func _check_split_after_removal(removed_cell: Vector3i) -> void:
	#print("[SPLIT DEBUG] Удалён блок: ", removed_cell, " | Всего клеток: ", cells.size())
	if cells.size() < 2:
		return

	# Собираем живых соседей вокруг только что удалённого блока
	var alive_neighbors: Array[Vector3i] = []
	for dir in NEIGHBOR_DIRS:
		var n: Vector3i = removed_cell + dir
		if cells.has(n):
			alive_neighbors.append(n)

	# Если сосед 0 или 1 — разрез физически невозможен
	if alive_neighbors.size() < 2:
		return

	# Быстрый локальный тест (радиус 4 блока): в 95% случаев соседи связаны прямо рядом с точкой копания
	if _are_neighbors_locally_connected(alive_neighbors, removed_cell, 4):
		return

	# Полный поиск связных компонент (BFS) от каждого соседа
	var global_visited: Dictionary = {}
	var components: Array[Array] = []

	for start_node in alive_neighbors:
		if global_visited.has(start_node):
			continue

		var comp: Array[Vector3i] = []
		var queue: Array[Vector3i] = [start_node]
		global_visited[start_node] = true

		while not queue.is_empty():
			var curr: Vector3i = queue.pop_front()
			comp.append(curr)

			for dir in NEIGHBOR_DIRS:
				var nxt: Vector3i = curr + dir
				if cells.has(nxt) and not global_visited.has(nxt):
					global_visited[nxt] = true
					queue.append(nxt)

		components.append(comp)

	# Если все соседи всё же соединились в обход через тело астероида — выходим
	if components.size() < 2:
		return

	# Находим самую большую часть — она останется в текущем VoxelAsteroid
	var largest_idx := 0
	for i in range(1, components.size()):
		if components[i].size() > components[largest_idx].size():
			largest_idx = i

	# Все остальные отрезанные куски превращаем в самостоятельные астероиды!
	for i in range(components.size()):
		if i == largest_idx:
			continue
		_detach_fragment(components[i])

func _are_neighbors_locally_connected(neighbors: Array[Vector3i], origin: Vector3i, max_radius: int) -> bool:
	var start: Vector3i = neighbors.front()
	var visited: Dictionary = {start: true}
	var queue: Array[Vector3i] = [start]
	var found_count := 1

	while not queue.is_empty():
		var curr: Vector3i = queue.pop_front()
		for dir in NEIGHBOR_DIRS:
			var nxt: Vector3i = curr + dir
			if visited.has(nxt) or not cells.has(nxt):
				continue
			if absi(nxt.x - origin.x) > max_radius or absi(nxt.y - origin.y) > max_radius or absi(nxt.z - origin.z) > max_radius:
				continue

			visited[nxt] = true
			queue.append(nxt)
			if nxt in neighbors:
				found_count += 1
				if found_count == neighbors.size():
					return true

	return false

func _detach_fragment(fragment_cells_list: Array) -> void:
	if fragment_cells_list.is_empty():
		return

	var frag_dict: Dictionary = {}
	var affected_chunks: Dictionary = {}

	# Вырезаем клетки осколка из текущего астероида
	for cell: Vector3i in fragment_cells_list:
		if cells.has(cell):
			frag_dict[cell] = cells[cell]
			cells.erase(cell)
			var c_coord := _cell_to_chunk(cell)
			if _chunks.has(c_coord):
				_chunks[c_coord]["cells"].erase(cell)
				affected_chunks[c_coord] = true

	# Перестраиваем затронутые суб-чанки и массу основного астероида
	for c_coord: Vector3i in affected_chunks.keys():
		_rebuild_single_chunk(c_coord)
	_recalculate_mass_and_com()

	# Создаём новый самостоятельный VoxelAsteroid для отрезанной половины
	var parent_node := get_parent()
	if parent_node == null:
		return

	var fragment := VoxelAsteroid.new()
	fragment.name = name + "_Frag"
	fragment.global_transform = global_transform
	# Слегка отодвигаем центр отрезанного куска от линии разреза, чтобы половинки визуально разошлись
	parent_node.add_child(fragment)
	fragment.setup(frag_dict, _mesh_lib, cell_size)

	var push_dir := (fragment.center_of_mass - center_of_mass).normalized()
	if push_dir.length_squared() < 0.01:
		push_dir = Vector3.UP

	var world_push_dir := (global_transform.basis * push_dir).normalized()
	# Скорость разлёта зависит от массы: мелкий осколок отлетает быстрее (~1.6 м/с), крупный — медленнее (~0.7 м/с)
	var speed := clampf(80.0 / maxf(fragment.mass, 50.0), 0.25, 0.85)
	fragment._drift_velocity = world_push_dir * speed
	fragment._angular_drift = Vector3(
		randf_range(-0.06, 0.06),
		randf_range(-0.06, 0.06),
		randf_range(-0.06, 0.06)
	)
	fragment.set_process(true)

	# Переносим спящих паразитов (если они были внутри отрезанной части) на новый осколок
	for child in get_children():
		if child is SpaceParasite and is_instance_valid(child):
			var p_cell := local_to_map(child.position)
			if frag_dict.has(p_cell) or child.get("dormant_cell") in frag_dict:
				reparent_parasite(child, fragment)

func reparent_parasite(parasite: Node3D, new_ast: VoxelAsteroid) -> void:
	var old_local_pos := parasite.position
	remove_child(parasite)
	new_ast.add_child(parasite)
	parasite.position = old_local_pos
	if "dormant_grid" in parasite:
		parasite.set("dormant_grid", new_ast)
