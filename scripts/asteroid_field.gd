extends Node3D

signal pool_progress(ready_count: int, total_count: int)
signal pool_completed
var template_generator := AsteroidTemplateGenerator.new()
@export_group("Пул шаблонов (оптимизация)")
@export var template_pool_size: int = 16

@export_group("Бесконечный космос (Чанки)")
@export var sector_size: float = 500.0
@export var load_radius_sectors: int = 1
@export var unload_radius_sectors: int = 2
@export var safe_zone_radius: float = 90.0
@export var asteroids_per_sector: int = 1

@export_group("Прогрессия от центра (0, 0, 0)")
@export var max_progression_dist: float = 1200.0
@export var min_spacing_margin: float = 80.0

@export_group("Блоки (Static ID)")
@export var asteroid_item_id: StringName = &"base:stone"
@export var ores: Array[OreData] = []

@export_group("Размеры и архетипы")
@export var min_radius_blocks: int = 16
@export var max_radius_blocks: int = 64
@export var enable_slow_spin: bool = true
@export var world_seed: int = 42

var _sector_queue: Array[Vector3i] = []
var _template_pool: Array[Dictionary] = []
var _is_baking_template: bool = false
var _next_template_idx: int = 0
var _world_started: bool = false

var _loaded_sectors: Dictionary = {}
var _current_center_sector := Vector3i(999999, 999999, 999999)
var _mesh_lib: MeshLibrary
var _cell_size: Vector3 = Vector3.ONE
var _base_block_id: StringName = &""
var _valid_ores: Array[Dictionary] = []
var _shape_noise: FastNoiseLite
var _check_timer: float = 0.0
var _is_shutting_down: bool = false

func _ready() -> void:
	add_to_group("asteroid_field")
	await Items_db.wait_until_initialized()

	if _init_generator_data():
		VoxelMeshBuilder.precache_materials(_mesh_lib)
		_request_next_template()

func _exit_tree() -> void:
	_is_shutting_down = true

func _process(delta: float) -> void:
	if _mesh_lib == null:
		return

	if not _is_baking_template and _next_template_idx < template_pool_size:
		_request_next_template()

	var budget := 3
	while _world_started and not _sector_queue.is_empty() and budget > 0:
		var next_sec: Vector3i = _sector_queue.pop_front()
		if not _loaded_sectors.has(next_sec):
			_generate_sector(next_sec)
		budget -= 1

	_check_timer += delta
	if _check_timer >= 0.4:
		_check_timer = 0.0
		if _world_started:
			_update_sectors(false)

func _init_generator_data() -> bool:
	var main_grid := get_parent().get_node_or_null("GridMap") as GridMap
	if main_grid == null or main_grid.mesh_library == null:
		push_error("Не найден основной GridMap или у него не назначена MeshLibrary!")
		return false

	_mesh_lib = main_grid.mesh_library
	_cell_size = main_grid.cell_size

	_base_block_id = ItemsRegistry.normalize_id(asteroid_item_id)
	if _base_block_id == &"":
		push_error("Неверный Static ID основного блока: " + String(asteroid_item_id))
		return false

	_valid_ores.clear()
	for i in range(ores.size()):
		var ore := ores[i]
		if ore == null:
			continue
		var item_id := ItemsRegistry.normalize_id(ore.item_id)
		if item_id == &"":
			continue

		var noise := FastNoiseLite.new()
		noise.seed = world_seed + (i + 1) * 1337
		noise.frequency = ore.noise_frequency

		_valid_ores.append({
			"item_id": item_id,
			"density": ore.density,
			"depth_bonus": ore.depth_bonus_weight,
			"noise": noise,
			"cfg": ore,
			"tier": i
		})

	_valid_ores.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["cfg"].min_distance > b["cfg"].min_distance
	)

	_shape_noise = FastNoiseLite.new()
	_shape_noise.seed = world_seed
	_shape_noise.frequency = 0.25
	VoxelMeshBuilder.precache_materials(_mesh_lib)
	template_generator.setup(_base_block_id, _valid_ores, _cell_size)
	return true

func _request_next_template() -> void:
	if _is_shutting_down or _is_baking_template or _next_template_idx >= template_pool_size:
		return

	_is_baking_template = true
	var idx := _next_template_idx
	_next_template_idx += 1

	var tier := idx % 3
	var is_hive := (idx > 0 and idx % 5 == 4)
	var virtual_dist := 100.0 if tier == 0 else (550.0 if tier == 1 else 1200.0)
	var min_r := maxi(1, min_radius_blocks)
	var max_r := maxi(min_r, max_radius_blocks)

	var progress := float(idx) / maxi(1, template_pool_size - 1)
	var radius := roundi(lerpf(float(min_r), float(max_r), progress))

	print("Генерация шаблона: радиус ", radius)
	if is_hive:
		radius = maxi(radius, 9)

	var seed_val := (world_seed + idx * 313) % 10000

	WorkerThreadPool.add_task(func() -> void:
		if _is_shutting_down:
			return
		var data: Dictionary = template_generator.generate_raw_asteroid_data(radius, virtual_dist, is_hive, seed_val)
		if not _is_shutting_down:
			call_deferred("_on_template_baked", data)
	)

func _on_template_baked(data: Dictionary) -> void:
	_is_baking_template = false
	if _is_shutting_down:
		return

	var cells: Dictionary = data["cells"]
	if not cells.is_empty():
		# Старые общие ресурсы — временно оставляем для совместимости.
		var mesh := VoxelMeshBuilder.commit_buffers_to_mesh(
			data["raw_buffers"],
			_mesh_lib
		)

		var col_faces: PackedVector3Array = data["raw_buffers"].get(
			"col_faces",
			PackedVector3Array()
		)

		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true

		if not col_faces.is_empty():
			shape.set_faces(col_faces)

		# Новые готовые ресурсы каждого чанка.
		var chunk_resources: Dictionary = {}
		var chunk_data: Dictionary = data["chunk_data"]

		for chunk_coord: Vector3i in chunk_data.keys():
			var chunk: Dictionary = chunk_data[chunk_coord]
			var raw_data: Dictionary = chunk["raw_buffers"]

			var chunk_mesh := VoxelMeshBuilder.commit_buffers_to_mesh(
				raw_data,
				_mesh_lib
			)

			var chunk_col_faces: PackedVector3Array = raw_data.get(
				"col_faces",
				PackedVector3Array()
			)

			var chunk_shape := ConcavePolygonShape3D.new()
			chunk_shape.backface_collision = true

			if not chunk_col_faces.is_empty():
				chunk_shape.set_faces(chunk_col_faces)

			chunk_resources[chunk_coord] = {
				"cells": chunk["cells"],
				"mesh": chunk_mesh,
				"shape": chunk_shape
			}

		# Расчёт массы и центра масс.
		var total_mass := 0.0
		var weighted_sum := Vector3.ZERO

		for cell: Vector3i in cells.keys():
			var block_def: BlockDef = Items_db.get_def_by_id(cells[cell])
			var m: float = block_def.mass if block_def != null else 15.0

			total_mass += m
			weighted_sum += (Vector3(cell) * _cell_size) * m

		_template_pool.append({
			"cells": cells,
			"cavity": data["cavity"],

			# Старые ресурсы.
			"mesh": mesh,
			"shape": shape,

			# Новые чанковые ресурсы.
			"chunks": chunk_resources,

			"shape_type": data["shape_type"],
			"mass": maxf(total_mass, 10.0),
			"com": weighted_sum / maxf(total_mass, 1.0),
			"radius": data["radius"],
			"is_hive": data["is_hive"],
			"tier": data["tier"]
		})

	pool_progress.emit(_template_pool.size(), template_pool_size)

	if not _world_started and _next_template_idx >= template_pool_size:
		_world_started = true
		_spawn_starter_asteroid()
		_update_sectors(true)
		pool_completed.emit()

func _get_observer_pos() -> Vector3:
	for ship in get_tree().get_nodes_in_group("ships"):
		if is_instance_valid(ship) and ship.get("is_piloted") == true:
			return ship.global_position

	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player != null and is_instance_valid(player):
		return player.global_position

	return Vector3.ZERO

func refresh_sectors() -> void:
	if not _world_started:
		return
	_sector_queue.clear()
	_current_center_sector = Vector3i(999999, 999999, 999999)
	_update_sectors(true)

func _update_sectors(force: bool) -> void:
	var obs_pos := _get_observer_pos()
	var center_sec := Vector3i(
		floori(obs_pos.x / sector_size),
		floori(obs_pos.y / sector_size),
		floori(obs_pos.z / sector_size)
	)

	if not force and center_sec == _current_center_sector:
		return
	_current_center_sector = center_sec

	for x in range(center_sec.x - load_radius_sectors, center_sec.x + load_radius_sectors + 1):
		for y in range(center_sec.y - load_radius_sectors, center_sec.y + load_radius_sectors + 1):
			for z in range(center_sec.z - load_radius_sectors, center_sec.z + load_radius_sectors + 1):
				var sec := Vector3i(x, y, z)
				if not _loaded_sectors.has(sec) and not _sector_queue.has(sec):
					_sector_queue.append(sec)

	var to_unload: Array[Vector3i] = []
	for sec: Vector3i in _loaded_sectors.keys():
		var dx := absi(sec.x - center_sec.x)
		var dy := absi(sec.y - center_sec.y)
		var dz := absi(sec.z - center_sec.z)
		if dx > unload_radius_sectors or dy > unload_radius_sectors or dz > unload_radius_sectors:
			to_unload.append(sec)

	for sec in to_unload:
		var nodes: Array = _loaded_sectors[sec]
		for ast in nodes:
			if is_instance_valid(ast):
				ast.queue_free()
		_loaded_sectors.erase(sec)

func _generate_sector(sec: Vector3i) -> void:
	var sector_nodes: Array[Node3D] = []
	_loaded_sectors[sec] = sector_nodes

	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector4i(sec.x, sec.y, sec.z, world_seed))

	var sec_origin := Vector3(sec.x, sec.y, sec.z) * sector_size
	var sec_center := sec_origin + Vector3.ONE * (sector_size * 0.5)

	var dist_from_origin := sec_center.length()
	var depth_factor := clampf(dist_from_origin / max_progression_dist, 0.0, 1.0)
	var desired_tier := 0 if depth_factor < 0.3 else (1 if depth_factor < 0.7 else 2)

	var count := asteroids_per_sector + roundi(depth_factor * 1.5)
	var placed_in_sector: Array[Dictionary] = []

	for i in range(count):
		var pos := sec_origin + Vector3(
			rng.randf_range(0.0, sector_size),
			rng.randf_range(0.0, sector_size),
			rng.randf_range(0.0, sector_size)
		)

		if pos.length() < safe_zone_radius:
			continue

		var allow_hive := depth_factor > 0.15 and rng.randf() < lerpf(0.05, 0.25, depth_factor)
		var est_radius := float(max_radius_blocks) * _cell_size.x

		var overlaps := false
		for existing in placed_in_sector:
			var margin: float = float(min_spacing_margin) if min_spacing_margin != null else 80.0
			var min_d: float = float(existing["radius"]) + est_radius + margin
			if pos.distance_squared_to(existing["pos"]) < min_d * min_d:
				overlaps = true
				break
		if overlaps:
			continue

		var ast := _spawn_from_pool(sec, pos, desired_tier, allow_hive, depth_factor, rng)
		if ast != null:
			placed_in_sector.append({"pos": pos, "radius": est_radius})

func _spawn_starter_asteroid() -> void:
	var starter_sec := Vector3i.ZERO
	if not _loaded_sectors.has(starter_sec):
		_loaded_sectors[starter_sec] = []

	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed + 777
	var starter_pos := Vector3(0.0, 2.0, -32.0)
	var ast := _spawn_test_chain(starter_pos)
	#var ast := _spawn_from_pool(starter_sec, starter_pos, 0, false, 0.1, rng)
	if ast != null:
		ast.name = "StarterAsteroid"


func _spawn_from_pool(sec: Vector3i, pos: Vector3, desired_tier: int, allow_hive: bool, depth_factor: float, rng: RandomNumberGenerator) -> VoxelAsteroid:
	if _template_pool.is_empty():
		return null

	var candidates: Array[Dictionary] = []
	for tpl in _template_pool:
		if not allow_hive and tpl["is_hive"]:
			continue
		if tpl["tier"] <= desired_tier:
			candidates.append(tpl)

	if candidates.is_empty():
		for tpl in _template_pool:
			if allow_hive or not tpl["is_hive"]:
				candidates.append(tpl)

	# Не даём классическим астероидам вытеснять остальные формы
	var shape_candidates: Array[Dictionary] = []
	for tpl in candidates:
		if tpl["shape_type"] != AsteroidTemplateGenerator.AsteroidShape.CLASSIC:
			shape_candidates.append(tpl)

	if not shape_candidates.is_empty():
		candidates = shape_candidates

	var chosen: Dictionary = candidates[rng.randi_range(0, candidates.size() - 1)]
	var shape_counts := [0, 0, 0, 0]
	for tpl in candidates:
		var shape_type: int = tpl["shape_type"]
		shape_counts[shape_type] += 1

	var ast_body := VoxelAsteroid.new()
	ast_body.name = "Ast_%s_%d_%d" % ["Hive" if chosen["is_hive"] else "Rock", int(pos.x), int(pos.z)]
	ast_body.position = pos
	ast_body.rotation = Vector3(rng.randf_range(0, TAU), rng.randf_range(0, TAU), rng.randf_range(0, TAU))
	add_child(ast_body)
	ast_body.set_meta("asteroid_shape", chosen["shape_type"])
	ast_body.setup_from_template(chosen["cells"], chosen["chunks"], _mesh_lib, _cell_size, chosen["mass"], chosen["com"])
		
	if _loaded_sectors.has(sec):
		_loaded_sectors[sec].append(ast_body)

	if chosen["is_hive"] and not chosen["cavity"].is_empty():
		var cavity_copy: Array[Vector3i] = chosen["cavity"].duplicate()
		_spawn_dormant_ambush(ast_body, cavity_copy, rng, depth_factor)
	
	
	return ast_body

func _spawn_dormant_ambush(ast_body: VoxelAsteroid, cavity_cells: Array[Vector3i], rng: RandomNumberGenerator, depth_factor: float) -> void:
	var max_parasites := 1 + roundi(depth_factor * 2.5)
	var ambush_count := rng.randi_range(1, max_parasites)
	for i in range(ambush_count):
		if cavity_cells.is_empty():
			break
		var idx := rng.randi_range(0, cavity_cells.size() - 1)
		var cell: Vector3i = cavity_cells[idx]
		cavity_cells.remove_at(idx)

		var parasite := SpaceParasite.new()
		ast_body.add_child(parasite)
		parasite.position = ast_body.map_to_local(cell)
		parasite.dormant_grid = ast_body
		parasite.dormant_cell = cell
		parasite.state = SpaceParasite.State.DORMANT
		parasite.freeze = true

func print_loaded_asteroid_coordinates() -> void:
	print("========== LOADED ASTEROIDS ==========")
	var total := 0

	for sector_key in _loaded_sectors.keys():
		var nodes: Array = _loaded_sectors[sector_key]
		for asteroid in nodes:
			if not is_instance_valid(asteroid) or not asteroid is Node3D:
				continue

			var asteroid_node := asteroid as Node3D
			var shape_name := "Неизвестная форма"
			match asteroid_node.get_meta("asteroid_shape", -1):
				0:
					shape_name = "Классический"
				1:
					shape_name = "Тор"
				2:
					shape_name = "Тоннельный"
				3:
					shape_name = "Вытянутый"

			print(
				"%s | Тип: %s | X: %.1f Y: %.1f Z: %.1f | sector: %s"
				% [
					asteroid_node.name,
					shape_name,
					asteroid_node.global_position.x,
					asteroid_node.global_position.y,
					asteroid_node.global_position.z,
					sector_key
				]
			)
			total += 1

	print("Всего загружено астероидов: ", total)
	print("======================================")
	

func _spawn_test_chain(pos: Vector3) -> VoxelAsteroid:
	var sizes: Array[int] = [1, 2, 4, 8, 16, 32, 64]

	var test_cells: Dictionary = {}
	var current_x := 0

	for size: int in sizes:
		var y_start := -floori(float(size) / 2.0)
		var z_start := -floori(float(size) / 2.0)

		# Заполняем куб размером size x size x size
		for x in range(current_x, current_x + size):
			for y in range(y_start, y_start + size):
				for z in range(z_start, z_start + size):
					test_cells[Vector3i(x, y, z)] = _base_block_id

		current_x += size

		# Соединительный блок между кубами
		if size != sizes.back():
			var connector_y := y_start + floori(float(size) / 2.0)
			var connector_z := z_start + floori(float(size) / 2.0)

			test_cells[Vector3i(
				current_x,
				connector_y,
				connector_z
			)] = _base_block_id

			current_x += 1

	var ast := VoxelAsteroid.new()
	ast.name = "TestChainAsteroid"
	ast.position = pos

	add_child(ast)
	ast.setup(test_cells, _mesh_lib, _cell_size)

	print("TEST CHAIN: cells = ", test_cells.size())

	return ast
