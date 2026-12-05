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
var behavior_registry := BlockBehaviorRegistry.new()
var behavior_factory := BlockBehaviorFactory.new()
var cells: Dictionary = {}          # Vector3i -> Static item ID
var engine_groups: Dictionary = {}   # Vector3i -> int
var block_orientations: Dictionary = {} # Vector3i -> Basis
var _behavior_nodes: Dictionary = {} # Vector3i -> {mesh, col}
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

const SPLIT_BFS_BUDGET := 3000

var _cells_version: int = 0
var _split_check_running: bool = false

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

func setup_from_prebuilt_chunks(
	initial_cells: Dictionary,
	prebuilt_chunks: Dictionary,
	lib: MeshLibrary,
	c_size: Vector3,
	precomputed_mass: float,
	precomputed_com: Vector3,
	priority_chunk: Vector3i
) -> void:
	cells = initial_cells
	_mesh_lib = lib
	cell_size = c_size

	_is_whole_template = false
	_chunks = prebuilt_chunks
	_dirty_chunks.clear()

	mass = precomputed_mass
	center_of_mass = precomputed_com

	# Фрагменты астероидов тоже могут содержать интерактивные блоки.
	for cell: Vector3i in cells.keys():
		sync_cell_behavior(cell)

	# Сразу строим только приоритетный чанк.
	if _chunks.has(priority_chunk):
		_rebuild_single_chunk(priority_chunk)

	# Остальные чанки отправляем в фоновую очередь.
	for c_coord: Vector3i in _chunks.keys():
		if c_coord != priority_chunk:
			_dirty_chunks.append(c_coord)

	_dirty_chunks.sort_custom(
		func(a: Vector3i, b: Vector3i) -> bool:
			return a.distance_squared_to(priority_chunk) < b.distance_squared_to(priority_chunk)
	)

	if _dirty_chunks.is_empty():
		set_process(false)
	else:
		set_process(true)

func setup(
	initial_cells: Dictionary,
	lib: MeshLibrary,
	c_size: Vector3 = Vector3.ONE,
	precomputed_mass: float = -1.0,
	precomputed_com: Vector3 = Vector3.ZERO
) -> void:
	cells = initial_cells
	_mesh_lib = lib
	cell_size = c_size

	if precomputed_mass > 0.0:
		mass = precomputed_mass
		center_of_mass = precomputed_com
	else:
		_recalculate_mass_and_com()

	for cell: Vector3i in cells.keys():
		sync_cell_behavior(cell)

	if not cells.is_empty():
		var first_cell: Vector3i = cells.keys()[0]
		var priority_chunk := _cell_to_chunk(first_cell)
		_convert_to_chunks(priority_chunk, false)

func setup_from_template(
	template_cells: Dictionary,
	template_chunks: Dictionary,
	lib: MeshLibrary,
	c_size: Vector3 = Vector3.ONE,
	precomputed_mass: float = -1.0,
	precomputed_com: Vector3 = Vector3.ZERO
) -> void:
	cells = template_cells.duplicate()
	_mesh_lib = lib
	cell_size = c_size

	_is_whole_template = false
	_chunks.clear()
	_dirty_chunks.clear()

	for c_coord: Vector3i in template_chunks.keys():
		var source_chunk: Dictionary = template_chunks[c_coord]

		# Данные клеток должны быть индивидуальными для каждого астероида.
		var chunk_cells: Dictionary = source_chunk["cells"].duplicate()

		var mesh_inst := MeshInstance3D.new()
		mesh_inst.name = "ChunkMesh_%d_%d_%d" % [
			c_coord.x, c_coord.y, c_coord.z
		]
		mesh_inst.mesh = source_chunk["mesh"]
		mesh_inst.visibility_range_end = 460.0
		mesh_inst.visibility_range_end_margin = 30.0
		mesh_inst.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED

		var chunk_min := Vector3(c_coord * CHUNK_SIZE) * cell_size - cell_size
		var chunk_size := Vector3.ONE * (float(CHUNK_SIZE) + 2.0) * cell_size
		mesh_inst.custom_aabb = AABB(chunk_min, chunk_size)

		add_child(mesh_inst)

		var col_shape := CollisionShape3D.new()
		col_shape.name = "ChunkCol_%d_%d_%d" % [
			c_coord.x, c_coord.y, c_coord.z
		]
		col_shape.shape = source_chunk["shape"]

		add_child(col_shape)

		_chunks[c_coord] = {
			"cells": chunk_cells,
			"mesh_inst": mesh_inst,
			"col_shape": col_shape
		}

	if precomputed_mass > 0.0:
		mass = precomputed_mass
		center_of_mass = precomputed_com
	else:
		_recalculate_mass_and_com()

	# Шаблонные чанки были построены без учёта интерактивных блоков.
	# Регистрируем их поведения и перестраиваем визуал/коллизии чанков.
	for cell: Vector3i in cells.keys():
		sync_cell_behavior(cell)
	for c_coord: Vector3i in _chunks.keys():
		_rebuild_single_chunk(c_coord)

func _cell_to_chunk(cell: Vector3i) -> Vector3i:
	return Vector3i(
		floori(float(cell.x) / CHUNK_SIZE),
		floori(float(cell.y) / CHUNK_SIZE),
		floori(float(cell.z) / CHUNK_SIZE)
	)

func _convert_to_chunks(priority_chunk: Vector3i, build_all_now: bool = false) -> void:
	_is_whole_template = false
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

	var immediate_chunks: Array[Vector3i] = []

	if _chunks.has(priority_chunk):
		immediate_chunks.append(priority_chunk)

	for c_coord in immediate_chunks:
		if _chunks.has(c_coord):
			_rebuild_single_chunk(c_coord)

	for c_coord: Vector3i in _chunks.keys():
		if not (c_coord in immediate_chunks):
			_dirty_chunks.append(c_coord)

	# Сначала перестраиваем ближайшие к месту добычи чанки
	_dirty_chunks.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
			return a.distance_squared_to(priority_chunk) < b.distance_squared_to(priority_chunk)
)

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

	# 1. Построение геометрических буферов

	var excluded_cells: Dictionary = {}
	for behavior in behavior_registry.get_all_behaviors():
		if _cell_to_chunk(behavior.cell) == c_coord:
			excluded_cells[behavior.cell] = true
	var raw_data := VoxelMeshBuilder.build_chunk_buffers(c_cells, cells, cell_size, excluded_cells)


	# 2. Сборка ArrayMesh
	var arr_mesh := VoxelMeshBuilder.commit_buffers_to_mesh(raw_data, _mesh_lib)


	# 3. Обновление MeshInstance3D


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



	# 4. Подготовка CollisionShape3D


	var col_shape: CollisionShape3D = chunk["col_shape"]
	if col_shape == null or not is_instance_valid(col_shape):
		col_shape = CollisionShape3D.new()
		col_shape.name = "ChunkCol_%d_%d_%d" % [c_coord.x, c_coord.y, c_coord.z]
		add_child(col_shape)
		chunk["col_shape"] = col_shape



	# 5. Создание физической формы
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

func _remove_mass_aggregate(
	removed_mass: float,
	removed_weighted_sum: Vector3
) -> void:
	var old_mass := mass
	var new_mass := old_mass - removed_mass

	if new_mass > 10.0:
		var old_weighted_sum := center_of_mass * old_mass
		center_of_mass = (old_weighted_sum - removed_weighted_sum) / new_mass

	mass = maxf(new_mass, 10.0)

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

func set_cell_item(cell: Vector3i, mesh_index: int, orientation_basis: Basis = Basis.IDENTITY) -> void:
	if mesh_index == GridMap.INVALID_CELL_ITEM:
		set_cell_item_id(cell, &"")
		return
	var item_id := Items_db.items_registry.get_item_id_for_mesh_index(mesh_index)
	if item_id == &"":
		push_warning("VoxelAsteroid: неизвестный MeshLibrary index: " + str(mesh_index))
		return
	set_cell_item_id(cell, item_id, orientation_basis)


func set_cell_item_id(cell: Vector3i, item_id: StringName, orientation_basis: Basis = Basis.IDENTITY) -> void:
	var c_coord := _cell_to_chunk(cell)

	if item_id == &"":
		if not cells.has(cell):
			return
		var old_id: StringName = cells[cell]
		engine_groups.erase(cell)
		block_orientations.erase(cell)
		behavior_registry.remove(cell, true)
		_remove_behavior_nodes(cell)

		cells.erase(cell)
		_cells_version += 1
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

		var old_id: StringName = cells.get(cell, &"")
		
		if old_id == &"":
			_cells_version += 1
		
		cells[cell] = item_id
		block_orientations[cell] = orientation_basis.orthonormalized()
		if not _chunks.has(c_coord):
			_chunks[c_coord] = {"cells": {}, "mesh_inst": null, "col_shape": null}
		_chunks[c_coord]["cells"][cell] = item_id

		if old_id != &"":
			var old_def: BlockDef = Items_db.get_def_by_id(old_id)
			_adjust_mass_incremental(cell, -(old_def.mass if old_def != null else 15.0))
		var new_def: BlockDef = Items_db.get_def_by_id(item_id)
		_adjust_mass_incremental(cell, new_def.mass if new_def != null else 15.0)
		if old_id != item_id:
			if old_id != &"":
				behavior_registry.remove(cell)
				_remove_behavior_nodes(cell)

			if item_id == &"base:engine" and not engine_groups.has(cell):
				engine_groups[cell] = 0
			elif item_id != &"base:engine":
				engine_groups.erase(cell)

			sync_cell_behavior(cell)
		_update_affected_chunks(cell, c_coord)
		elif old_id == item_id and behavior_registry.has_behavior(cell):
			behavior_registry.remove(cell, true)
			_remove_behavior_nodes(cell)
			sync_cell_behavior(cell)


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
	if cells.size() < 2:
		return

	var alive_neighbors: Array[Vector3i] = []

	for dir in NEIGHBOR_DIRS:
		var n: Vector3i = removed_cell + dir
		if cells.has(n):
			alive_neighbors.append(n)

	if alive_neighbors.size() < 2:
		return

	# Быстрая локальная проверка
	var local_start := Time.get_ticks_usec()
	var locally_connected := _are_neighbors_locally_connected(
		alive_neighbors,
		removed_cell,
		4
	)

	print("Local connectivity: %.2f ms" % (
		(Time.get_ticks_usec() - local_start) / 1000.0
	))

	if locally_connected:
		return

	# Если BFS уже работает, он сам обнаружит изменение версии
	if _split_check_running:
		return

	_split_check_running = true
	_run_split_check_async()


func _run_split_check_async() -> void:
	while true:
		var start_version := _cells_version
		var bfs_start := Time.get_ticks_usec()

		var global_visited: Dictionary = {}
		var components: Array[Array] = []

		var restart := false
		var processed_cells := 0

		# Ищем все компоненты связности
		for start_node: Vector3i in cells.keys():
			if global_visited.has(start_node):
				continue

			var comp: Array[Vector3i] = []
			var queue: Array[Vector3i] = [start_node]

			global_visited[start_node] = true

			var queue_head := 0

			while queue_head < queue.size():
				var curr: Vector3i = queue[queue_head]
				queue_head += 1

				comp.append(curr)
				processed_cells += 1

				for dir in NEIGHBOR_DIRS:
					var nxt: Vector3i = curr + dir

					if cells.has(nxt) and not global_visited.has(nxt):
						global_visited[nxt] = true
						queue.append(nxt)

				# Ограничиваем объём работы за один кадр
				if processed_cells >= SPLIT_BFS_BUDGET:
					processed_cells = 0

					await get_tree().process_frame

					# Состав астероида изменился — начинаем заново
					if start_version != _cells_version:
						restart = true
						break

			components.append(comp)

			if restart:
				break

		if restart:
			print("BFS cancelled: cells changed, restarting")
			continue

		# Дополнительная проверка перед применением результата
		if start_version != _cells_version:
			print("BFS cancelled: version mismatch")
			continue

		print("Full BFS: %.2f ms, components: %d" % [
			(Time.get_ticks_usec() - bfs_start) / 1000.0,
			components.size()
		])

		# Астероид остался целым
		if components.size() < 2:
			break

		# Ищем самую большую компоненту
		var largest_idx := 0

		for i in range(1, components.size()):
			if components[i].size() > components[largest_idx].size():
				largest_idx = i

		# Отделяем все остальные компоненты
		for i in range(components.size()):
			if i == largest_idx:
				continue

			_detach_fragment(components[i])

		break

	_split_check_running = false


func _are_neighbors_locally_connected(neighbors: Array[Vector3i], origin: Vector3i, max_radius: int) -> bool:
	var start: Vector3i = neighbors.front()
	var visited: Dictionary = {start: true}
	var queue: Array[Vector3i] = [start]
	var found_count := 1

	var queue_head := 0

	while queue_head < queue.size():
		var curr: Vector3i = queue[queue_head]
		queue_head += 1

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
	var detach_start := Time.get_ticks_usec()

	if fragment_cells_list.is_empty():
		return

	var frag_dict: Dictionary = {}
	var frag_engine_groups: Dictionary = {}
	var frag_block_orientations: Dictionary = {}
	var frag_chunks: Dictionary = {}
	var affected_chunks: Dictionary = {}
	# Кэшируем вложенные словари ячеек: не ищем их через два уровня Dictionary
	# на каждой итерации переноса.
	var frag_chunk_cells_cache: Dictionary = {}
	var source_chunk_cells_cache: Dictionary = {}
	var source_chunk_found_cache: Dictionary = {}

	var frag_mass := 0.0
	var frag_weighted_sum := Vector3.ZERO
	# Масса зависит только от типа блока, поэтому запрашиваем её из Items_db
	# не для каждой клетки, а один раз для каждого item_id в этом фрагменте.
	var mass_cache: Dictionary = {}

	# Этап 1: перенос клеток, распределение по чанкам и расчёт массы.
	# Замеряем каждую 256-ю клетку и масштабируем результат для оценки всего цикла.
	const PROFILE_SAMPLE_STRIDE := 256
	var profile_samples := 0
	var profile_has_us := 0
	var profile_read_us := 0
	var profile_def_us := 0
	var profile_mass_pos_us := 0
	var profile_chunk_coord_us := 0
	var profile_frag_chunk_us := 0
	var profile_frag_insert_us := 0
	var profile_source_erase_us := 0
	var profile_source_chunk_us := 0
	var transfer_start := Time.get_ticks_usec()

	for i in range(fragment_cells_list.size()):
		var cell: Vector3i = fragment_cells_list[i]
		var sampled := (i % PROFILE_SAMPLE_STRIDE) == 0
		var t := 0
		if sampled:
			profile_samples += 1
			t = Time.get_ticks_usec()
		var exists := cells.has(cell)
		if sampled:
			profile_has_us += Time.get_ticks_usec() - t
		if not exists:
			continue

		if sampled:
			t = Time.get_ticks_usec()
		var item_id: StringName = cells[cell]
		if sampled:
			profile_read_us += Time.get_ticks_usec() - t

		if sampled:
			t = Time.get_ticks_usec()
		var m: float
		if mass_cache.has(item_id):
			m = mass_cache[item_id]
		else:
			var block_def: BlockDef = Items_db.get_def_by_id(item_id)
			m = block_def.mass if block_def != null else 15.0
			mass_cache[item_id] = m
		if sampled:
			profile_def_us += Time.get_ticks_usec() - t

		if sampled:
			t = Time.get_ticks_usec()
		frag_mass += m
		frag_weighted_sum += map_to_local(cell) * m
		if sampled:
			profile_mass_pos_us += Time.get_ticks_usec() - t

		if sampled:
			t = Time.get_ticks_usec()
		var c_coord := _cell_to_chunk(cell)
		if sampled:
			profile_chunk_coord_us += Time.get_ticks_usec() - t

		if sampled:
			t = Time.get_ticks_usec()
		var frag_chunk_cells: Dictionary
		if frag_chunk_cells_cache.has(c_coord):
			frag_chunk_cells = frag_chunk_cells_cache[c_coord]
		else:
			var frag_chunk: Dictionary = {
				"cells": {},
				"mesh_inst": null,
				"col_shape": null
			}
			frag_chunks[c_coord] = frag_chunk
			frag_chunk_cells = frag_chunk["cells"]
			frag_chunk_cells_cache[c_coord] = frag_chunk_cells
		if sampled:
			profile_frag_chunk_us += Time.get_ticks_usec() - t

		if sampled:
			t = Time.get_ticks_usec()
		frag_dict[cell] = item_id
		frag_chunk_cells[cell] = item_id
		if block_orientations.has(cell):
			frag_block_orientations[cell] = block_orientations[cell]
			block_orientations.erase(cell)
		if engine_groups.has(cell):
			frag_engine_groups[cell] = engine_groups[cell]
			engine_groups.erase(cell)
		if behavior_registry.has_behavior(cell):
			behavior_registry.remove(cell, true)
		_remove_behavior_nodes(cell)
		if sampled:
			profile_frag_insert_us += Time.get_ticks_usec() - t

		if sampled:
			t = Time.get_ticks_usec()
		cells.erase(cell)
		if sampled:
			profile_source_erase_us += Time.get_ticks_usec() - t

		if sampled:
			t = Time.get_ticks_usec()
		var source_chunk_cells: Dictionary
		if not source_chunk_found_cache.has(c_coord):
			var source_chunk_exists := _chunks.has(c_coord)
			source_chunk_found_cache[c_coord] = source_chunk_exists
			if source_chunk_exists:
				source_chunk_cells_cache[c_coord] = _chunks[c_coord]["cells"]
		if source_chunk_found_cache[c_coord]:
			source_chunk_cells = source_chunk_cells_cache[c_coord]
			source_chunk_cells.erase(cell)
			affected_chunks[c_coord] = true
		if sampled:
			profile_source_chunk_us += Time.get_ticks_usec() - t

	var transfer_ms := (Time.get_ticks_usec() - transfer_start) / 1000.0
	var scale := (float(fragment_cells_list.size()) / maxf(float(profile_samples), 1.0)) / 1000.0
	print(
		"Transfer profile estimated ms | samples: %d | has: %.2f | read: %.2f | material_cached: %.2f | mass+pos: %.2f | chunk_coord: %.2f | frag_chunk: %.2f | frag_insert: %.2f | source_erase: %.2f | source_chunk: %.2f" % [
			profile_samples,
			profile_has_us * scale,
			profile_read_us * scale,
			profile_def_us * scale,
			profile_mass_pos_us * scale,
			profile_chunk_coord_us * scale,
			profile_frag_chunk_us * scale,
			profile_frag_insert_us * scale,
			profile_source_erase_us * scale,
			profile_source_chunk_us * scale
		]
	)

	# Этап 2: обновление агрегированной массы исходного астероида.
	var mass_start := Time.get_ticks_usec()

	var frag_com := Vector3.ZERO
	if frag_mass > 0.0:
		frag_com = frag_weighted_sum / frag_mass

	_remove_mass_aggregate(frag_mass, frag_weighted_sum)

	var mass_ms := (Time.get_ticks_usec() - mass_start) / 1000.0

	# Этап 3: перестройка затронутых чанков исходного астероида.
	var rebuild_start := Time.get_ticks_usec()

	for c_coord: Vector3i in affected_chunks.keys():
		_rebuild_single_chunk(c_coord)

	var rebuild_ms := (Time.get_ticks_usec() - rebuild_start) / 1000.0

	if frag_dict.is_empty():
		print("Fragment detach | transfer: %.2f ms | mass: %.2f ms | rebuild: %.2f ms | empty fragment" % [
			transfer_ms, mass_ms, rebuild_ms
		])
		return

	var parent_node := get_parent()
	if parent_node == null:
		return

	var priority_cell: Vector3i = fragment_cells_list[0]
	var priority_chunk := _cell_to_chunk(priority_cell)

	# Этап 4: создание узла фрагмента и добавление в сцену.
	var node_start := Time.get_ticks_usec()

	var fragment := VoxelAsteroid.new()
	fragment.name = name + "_Frag"
	fragment.global_transform = global_transform
	fragment.engine_groups = frag_engine_groups
	fragment.block_orientations = frag_block_orientations
	parent_node.add_child(fragment)

	var node_ms := (Time.get_ticks_usec() - node_start) / 1000.0

	# Этап 5: передача данных и немедленная сборка приоритетного чанка.
	var setup_start := Time.get_ticks_usec()

	fragment.setup_from_prebuilt_chunks(
		frag_dict,
		frag_chunks,
		_mesh_lib,
		cell_size,
		frag_mass,
		frag_com,
		priority_chunk
	)

	var setup_ms := (Time.get_ticks_usec() - setup_start) / 1000.0

	# Этап 6: придание движения и перенос паразитов.
	var post_start := Time.get_ticks_usec()

	var push_dir := (fragment.center_of_mass - center_of_mass).normalized()
	if push_dir.length_squared() < 0.01:
		push_dir = Vector3.UP

	var world_push_dir := (global_transform.basis * push_dir).normalized()
	var speed := clampf(80.0 / maxf(fragment.mass, 50.0), 0.25, 0.85)

	fragment._drift_velocity = world_push_dir * speed
	fragment._angular_drift = Vector3(
		randf_range(-0.06, 0.06),
		randf_range(-0.06, 0.06),
		randf_range(-0.06, 0.06)
	)
	fragment.set_process(true)

	for child in get_children():
		if child is SpaceParasite and is_instance_valid(child):
			var p_cell := local_to_map(child.position)
			if frag_dict.has(p_cell) or child.get("dormant_cell") in frag_dict:
				reparent_parasite(child, fragment)

	var post_ms := (Time.get_ticks_usec() - post_start) / 1000.0
	var total_ms := (Time.get_ticks_usec() - detach_start) / 1000.0

	print(
		"Fragment detach | cells: %d | chunks: %d | affected: %d | transfer: %.2f ms | mass: %.2f ms | rebuild: %.2f ms | node: %.2f ms | setup: %.2f ms | post: %.2f ms | TOTAL: %.2f ms" % [
			frag_dict.size(),
			frag_chunks.size(),
			affected_chunks.size(),
			transfer_ms,
			mass_ms,
			rebuild_ms,
			node_ms,
			setup_ms,
			post_ms,
			total_ms
		]
	)

func reparent_parasite(parasite: Node3D, new_ast: VoxelAsteroid) -> void:
	var old_local_pos := parasite.position
	remove_child(parasite)
	new_ast.add_child(parasite)
	parasite.position = old_local_pos
	if "dormant_grid" in parasite:
		parasite.set("dormant_grid", new_ast)

func get_mesh_library() -> MeshLibrary:
	return _mesh_lib
	
func extract_cells_for_ship(ship_cells: Array[Vector3i]) -> void:
	for cell in ship_cells:
		cells.erase(cell)

	_cells_version += 1

	# После успешной сборки старый астероид больше не нужен.
	queue_free()
	
func get_behavior_at(cell: Vector3i) -> BlockBehaviorInstance:
	return behavior_registry.get_behavior(cell)


func set_engine_group(cell: Vector3i, group_idx: int) -> void:
	if get_cell_item_id(cell) != &"base:engine":
		return

	engine_groups[cell] = group_idx
	var behavior := behavior_registry.get_behavior(cell)
	if behavior is ThrusterInstance:
		(behavior as ThrusterInstance).groups = [group_idx]


func sync_cell_behavior(cell: Vector3i, saved_state: Dictionary = {}) -> void:
	var item_id := get_cell_item_id(cell)
	var block_def: BlockDef = Items_db.get_def_by_id(item_id)

	if block_def == null or block_def.behavior == null:
		behavior_registry.remove(cell)
		_remove_behavior_nodes(cell)
		return

	# Не создаём повторно уже существующее поведение.
	if behavior_registry.has_behavior(cell):
		return

	var mesh_node: MeshInstance3D = null
	var col_node: CollisionShape3D = null
	var mesh_index := Items_db.items_registry.get_mesh_index(item_id)
	if _mesh_lib != null and mesh_index >= 0:
		var block_mesh := _mesh_lib.get_item_mesh(mesh_index)
		if block_mesh != null:
			mesh_node = MeshInstance3D.new()
			mesh_node.name = "InteractiveBlock_%d_%d_%d" % [cell.x, cell.y, cell.z]
			mesh_node.mesh = block_mesh
			var item_transform := _mesh_lib.get_item_mesh_transform(mesh_index)
			var cell_basis: Basis = block_orientations.get(cell, Basis.IDENTITY)
			mesh_node.transform = Transform3D(
				cell_basis * item_transform.basis,
				map_to_local(cell) + cell_basis * item_transform.origin
			)
			add_child(mesh_node)

		var shapes := _mesh_lib.get_item_shapes(mesh_index)
		if not shapes.is_empty():
			col_node = CollisionShape3D.new()
			col_node.name = "InteractiveBlockCol_%d_%d_%d" % [cell.x, cell.y, cell.z]
			col_node.shape = shapes.front()
			col_node.transform = mesh_node.transform if mesh_node != null else Transform3D(Basis.IDENTITY, map_to_local(cell))
			add_child(col_node)

	_behavior_nodes[cell] = {"mesh": mesh_node, "col": col_node}

	var instance := behavior_factory.create(
		block_def.behavior,
		self,
		self,
		cell,
		map_to_local(cell) + block_orientations.get(cell, Basis.IDENTITY) * _mesh_lib.get_item_mesh_transform(mesh_index).origin,
		block_orientations.get(cell, Basis.IDENTITY) * _mesh_lib.get_item_mesh_transform(mesh_index).basis,
		mesh_node,
		col_node,
		{"groups": engine_groups.get(cell, 0)},
		saved_state
	)

	if instance != null:
		behavior_registry.register(cell, instance)
	else:
		_remove_behavior_nodes(cell)


func _remove_behavior_nodes(cell: Vector3i) -> void:
	if not _behavior_nodes.has(cell):
		return
	var nodes: Dictionary = _behavior_nodes[cell]
	for key in ["mesh", "col"]:
		var node: Node = nodes.get(key)
		if node != null and is_instance_valid(node):
			node.queue_free()
	_behavior_nodes.erase(cell)


func interact_at(
	world_hit_pos: Vector3,
	world_normal: Vector3,
	interactor: Node = null
) -> bool:
	var inside_world := world_hit_pos - world_normal * 0.1
	var local_pos := to_local(inside_world)
	var cell := local_to_map(local_pos)

	var instance := behavior_registry.get_behavior(cell)
	if instance != null:
		return instance.interact(interactor)

	return false
