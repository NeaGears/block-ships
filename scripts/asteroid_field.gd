extends Node3D

signal pool_progress(ready_count: int, total_count: int)
signal pool_completed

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

@export_group("Блоки (имена переменных из ItemsDB)")
@export var asteroid_item_name: String = "STONE"
@export var ores: Array[OreData] = []

@export_group("Размеры и архетипы")
@export var min_radius_blocks: int = 8
@export var max_radius_blocks: int = 14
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
var _base_block_idx: int = -1
var _valid_ores: Array[Dictionary] = []
var _shape_noise: FastNoiseLite
var _check_timer: float = 0.0
var _is_shutting_down: bool = false

func _ready() -> void:
	await get_tree().process_frame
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

	if Items_db.STONE == -1:
		Items_db.init_from_mesh_library(_mesh_lib)

	_base_block_idx = _get_db_index(asteroid_item_name)
	if _base_block_idx < 0:
		push_error("Неверный основной блок в ItemsDB: " + asteroid_item_name)
		return false

	_valid_ores.clear()
	for i in range(ores.size()):
		var ore := ores[i]
		if ore == null:
			continue
		var idx := _get_db_index(ore.block_name)
		if idx < 0:
			continue

		var noise := FastNoiseLite.new()
		noise.seed = world_seed + (i + 1) * 1337
		noise.frequency = ore.noise_frequency

		_valid_ores.append({
			"index": idx,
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
	var min_r := clampi(min_radius_blocks, 5, 10)
	var max_r := clampi(max_radius_blocks, min_r + 2, 14)
	var radius := 8 if idx == 0 else clampi(min_r + (idx * (max_r - min_r)) / maxi(1, template_pool_size - 1), min_r, max_r)
	if is_hive:
		radius = maxi(radius, 9)

	var seed_val := (world_seed + idx * 313) % 10000

	WorkerThreadPool.add_task(func() -> void:
		if _is_shutting_down:
			return
		var data := _generate_raw_asteroid_data(radius, virtual_dist, is_hive, seed_val)
		if not _is_shutting_down:
			call_deferred("_on_template_baked", data)
	)

func _on_template_baked(data: Dictionary) -> void:
	_is_baking_template = false
	if _is_shutting_down:
		return

	var cells: Dictionary = data["cells"]
	if not cells.is_empty():
		var mesh := VoxelMeshBuilder.commit_buffers_to_mesh(data["raw_buffers"], _mesh_lib)
		var col_faces: PackedVector3Array = data["raw_buffers"].get("col_faces", PackedVector3Array())
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		if not col_faces.is_empty():
			shape.set_faces(col_faces)

		var total_mass := 0.0
		var weighted_sum := Vector3.ZERO
		for cell: Vector3i in cells.keys():
			var raw_m = Items_db.get_block_mass(cells[cell])
			var m: float = float(raw_m) if raw_m != null else 15.0
			total_mass += m
			weighted_sum += (Vector3(cell) * _cell_size) * m

		_template_pool.append({
			"cells": cells,
			"cavity": data["cavity"],
			"mesh": mesh,
			"shape": shape,
			"mass": maxf(total_mass, 10.0),
			"com": weighted_sum / maxf(total_mass, 1.0),
			"radius": data["radius"],
			"is_hive": data["is_hive"],
			"tier": data["tier"]
		})

	pool_progress.emit(_template_pool.size(), template_pool_size)
	print("[DEBUG] Baked: ", _template_pool.size(), "/", template_pool_size, " | _next_idx=", _next_template_idx, " | started=", _world_started)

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

	var ast := _spawn_from_pool(starter_sec, starter_pos, 0, false, 0.1, rng)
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
		candidates = _template_pool

	var chosen: Dictionary = candidates[rng.randi_range(0, candidates.size() - 1)]

	var ast_body := VoxelAsteroid.new()
	ast_body.name = "Ast_%s_%d_%d" % ["Hive" if chosen["is_hive"] else "Rock", int(pos.x), int(pos.z)]
	ast_body.position = pos
	ast_body.rotation = Vector3(rng.randf_range(0, TAU), rng.randf_range(0, TAU), rng.randf_range(0, TAU))
	add_child(ast_body)

	ast_body.setup_from_template(chosen["cells"], chosen["mesh"], chosen["shape"], _mesh_lib, _cell_size, chosen["mass"], chosen["com"])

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

func _get_db_index(var_name: String) -> int:
	var val = Items_db.get(var_name.strip_edges().to_upper())
	if typeof(val) == TYPE_INT:
		return val
	return -1

func _generate_raw_asteroid_data(radius: int, virtual_dist: float, is_hive: bool, seed_val: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val

	var lobe_count := rng.randi_range(2, 3)
	var lobes: Array[Dictionary] = []
	var max_extent := float(radius)

	for l in range(lobe_count):
		var l_radius := float(radius) * (1.0 if l == 0 else rng.randf_range(0.65, 0.9))
		var l_offset := Vector3.ZERO if l == 0 else Vector3(
			rng.randf_range(-0.42, 0.42),
			rng.randf_range(-0.42, 0.42),
			rng.randf_range(-0.42, 0.42)
		) * float(radius)
		var l_stretch := Vector3(rng.randf_range(0.8, 1.35), rng.randf_range(0.8, 1.35), rng.randf_range(0.8, 1.35))
		lobes.append({"offset": l_offset, "radius": l_radius, "stretch": l_stretch})
		max_extent = maxf(max_extent, l_offset.length() + l_radius * 1.35)

	var craters: Array[Dictionary] = []
	var crater_count := rng.randi_range(1, 3) if radius >= 8 else 1
	for c in range(crater_count):
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		craters.append({
			"center": dir * float(radius) * rng.randf_range(0.95, 1.15),
			"radius": float(radius) * rng.randf_range(0.24, 0.38)
		})

	var macro_noise := FastNoiseLite.new()
	macro_noise.seed = seed_val
	macro_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	macro_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	macro_noise.fractal_octaves = 2
	macro_noise.frequency = 0.045

	var shape_noise := FastNoiseLite.new()
	shape_noise.seed = seed_val + 99
	shape_noise.frequency = 0.25

	var cells: Dictionary = {}
	var cavity: Array[Vector3i] = []
	var scan_r := ceili(max_extent * 1.15) + 1
	var noise_shift := float(seed_val % 10000)

	for x in range(-scan_r, scan_r + 1):
		if _is_shutting_down:
			break
		for y in range(-scan_r, scan_r + 1):
			for z in range(-scan_r, scan_r + 1):
				var p := Vector3(x, y, z)
				var min_norm_dist := 999.0
				for lobe in lobes:
					var rel: Vector3 = p - lobe["offset"]
					var st: Vector3 = lobe["stretch"]
					var scaled := Vector3(rel.x / st.x, rel.y / st.y, rel.z / st.z)
					var nd: float = scaled.length() / float(lobe["radius"])
					if nd < min_norm_dist:
						min_norm_dist = nd

				var smooth_hills := macro_noise.get_noise_3d(x, y, z) * 0.22
				var fine_detail := shape_noise.get_noise_3d(x, y, z) * 0.06
				var surface_val := min_norm_dist + smooth_hills + fine_detail

				if surface_val <= 1.0:
					var in_crater := false
					for cr in craters:
						if p.distance_to(cr["center"]) < cr["radius"]:
							in_crater = true
							break
					if in_crater:
						continue

					if is_hive and surface_val < 0.42:
						cavity.append(Vector3i(x, y, z))
						continue

					var block_to_place := _base_block_idx
					for ore_entry in _valid_ores:
						var ore: OreData = ore_entry["cfg"]
						if virtual_dist < ore.min_distance:
							continue
						var ore_val: float = ore_entry["noise"].get_noise_3d(float(x) + noise_shift, float(y), float(z))
						var depth_bonus: float = (1.0 - clampf(surface_val, 0.0, 1.0)) * ore.depth_bonus_weight * 0.35
						var span := maxf(ore.optimal_distance - ore.min_distance, 1.0)
						var progress := clampf((virtual_dist - ore.min_distance) / span, 0.0, 1.0)
						var current_mult := lerpf(1.0, ore.distance_density_mult, progress)
						var ore_chance := clampf(ore.density * current_mult, 0.02, 0.22)
						if ore_val + depth_bonus > (0.70 - ore_chance):
							block_to_place = ore_entry["index"]
							break

					cells[Vector3i(x, y, z)] = block_to_place

	var raw_buffers := VoxelMeshBuilder.build_raw_buffers(cells, _cell_size)
	var tier := 0 if virtual_dist < 300.0 else (1 if virtual_dist < 900.0 else 2)
	return {"cells": cells, "cavity": cavity, "raw_buffers": raw_buffers, "radius": radius, "is_hive": is_hive, "tier": tier}
