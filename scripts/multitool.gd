extends Node3D

@export var mine_range: float = 8.0
@export var mine_time_stone: float = 0.45 # Время бурения камня и своих блоков (сек)
@export var mine_time_iron: float = 0.9   # Железо бурится чуть дольше

var is_equipped: bool = false:
	set(val):
		is_equipped = val
		visible = val
		if not val:
			_stop_mining()

var is_mining: bool = false
var current_target_grid = null # Убрали : GridMap
var current_target_cell: Vector3i = Vector3i.ZERO
var mine_progress: float = 0.0
var muzzle_point: Marker3D
var beam_mesh: MeshInstance3D
var beam_mat: StandardMaterial3D
@export var mining_power: float = 25.0 # Базовая мощность (ед. урона/прочности в секунду)

# Текущий прогресс добычи (накопленный урон по текущему блоку)
var current_damage: float = 0.0
var last_target_key: String = "" # Уникальный ключ цели (сетка + координаты или ID врага)

# Базовая прочность блоков (сколько "хитов" нужно снять мультитулом)
func get_block_hardness(item_id: int) -> float:
	match item_id:
		Items_db.WIRE:      return 10.0  # 0.4 сек при power = 25
		Items_db.WINDOW:    return 15.0  # 0.6 сек
		Items_db.STONE:     return 25.0  # 1.0 сек
		Items_db.HULL:      return 35.0  # 1.4 сек
		Items_db.AIRLOCK:   return 40.0  # 1.6 сек
		Items_db.GENERATOR: return 45.0  # 1.8 сек
		Items_db.ENGINE:    return 50.0  # 2.0 сек
		Items_db.IRON:      return 60.0  # 2.4 сек (руда копается дольше камня)
		Items_db.COOPER:    return 75.0  # 3.0 сек (редкая руда ещё прочнее)
		Items_db.COCKPIT:   return 80.0  # 3.2 сек
		_:                  return 25.0

signal block_mined(target_grid, cell: Vector3i, item_id: int) # Убрали : GridMap

signal progress_updated(ratio: float)

func _ready() -> void:
	# Позиционируем инструмент в правом нижнем углу экрана (вид от 1-го лица)
	position = Vector3(0.32, -0.28, -0.55)
	_build_tool_visuals()
	visible = false

func _build_tool_visuals() -> void:
	# 1. Корпус резака
	var body := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.12, 0.16, 0.45)
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.22, 0.25, 0.3)
	body_mat.metallic = 0.6
	body_mat.roughness = 0.3
	box.material = body_mat
	body.mesh = box
	add_child(body)

	# 2. Светящийся энергетический блок сверху
	var core := MeshInstance3D.new()
	var core_box := BoxMesh.new()
	core_box.size = Vector3(0.08, 0.05, 0.25)
	var core_mat := StandardMaterial3D.new()
	core_mat.albedo_color = Color(0.2, 0.95, 0.55)
	core_mat.emission_enabled = true
	core_mat.emission = Color(0.2, 0.95, 0.55)
	core_mat.emission_energy_multiplier = 2.0
	core_box.material = core_mat
	core.mesh = core_box
	core.position = Vector3(0, 0.09, -0.02)
	add_child(core)

	# 3. Точка вылета луча на конце ствола
	muzzle_point = Marker3D.new()
	muzzle_point.position = Vector3(0, 0.02, -0.25)
	add_child(muzzle_point)

	# 4. Сам лазерный луч (в мировых координатах через top_level)
	beam_mesh = MeshInstance3D.new()
	beam_mesh.top_level = true
	beam_mesh.visible = false
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.015
	cyl.bottom_radius = 0.015
	cyl.height = 1.0
	beam_mat = StandardMaterial3D.new()
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mat.albedo_color = Color(0.3, 1.0, 0.6, 0.9)
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cyl.material = beam_mat
	beam_mesh.mesh = cyl
	add_child(beam_mesh)

func process_tool(delta: float, build_ray: RayCast3D) -> void:
	build_ray.set_collision_mask_value(1, true)
	build_ray.set_collision_mask_value(2, true)
	if not is_equipped:
		return
		
	# Бурение работает при зажатой левой кнопке мыши (когда курсор захвачен)
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		# Перед force_raycast_update() или в _ready() мультитула:
		build_ray.set_collision_mask_value(8, true)
		build_ray.force_raycast_update()
		var collider := build_ray.get_collider()

		# 1. Если луч попал в живого противника / паразита (у которого есть take_damage)
		if collider != null and collider.has_method("take_damage"):
			EMSound.mining_ratio = 0.8
			EMSound.mining_entity = true
			var hit_pos: Vector3 = build_ray.get_collision_point()
			_update_beam(muzzle_point.global_position, hit_pos)

			# Сбрасываем копание блока, если переключились на врага
			current_target_grid = null
			mine_progress = 0.0

			collider.take_damage(mining_power * delta)

			# Показываем на кольце прицела прогресс уничтожения паразита
			if "hp" in collider and "max_hp" in collider and collider.max_hp > 0.0:
				progress_updated.emit(clampf(1.0 - (collider.hp / collider.max_hp), 0.0, 1.0))
			else:
				progress_updated.emit(0.0)

			# Лёгкая вибрация инструмента при резке
			position.x = 0.32 + randf_range(-0.005, 0.005)
			position.y = -0.28 + randf_range(-0.005, 0.005)
			return

		# 2. Если луч попал в блок GridMap или VoxelAsteroid
		var target_grid = null
		if collider is GridMap or collider is VoxelAsteroid:
			target_grid = collider
		elif collider is Node and collider.is_in_group("asteroids"):
			target_grid = collider.get_node_or_null("GridMap")

		if build_ray.is_colliding() and target_grid != null:
			EMSound.mining_entity = false
			
			var hit_pos: Vector3 = build_ray.get_collision_point()
			var hit_normal: Vector3 = build_ray.get_collision_normal()
			var hit_world: Vector3 = hit_pos - hit_normal * 0.1
			var cell: Vector3i = target_grid.local_to_map(target_grid.to_local(hit_world))
			var item_id: int = target_grid.get_cell_item(cell)

			if item_id != GridMap.INVALID_CELL_ITEM:
				_update_beam(muzzle_point.global_position, hit_pos)

				if target_grid != current_target_grid or cell != current_target_cell:
					current_target_grid = target_grid
					current_target_cell = cell
					mine_progress = 0.0

				var hardness := get_block_hardness(item_id)
				var req_time := hardness / maxf(mining_power, 1.0)
				EMSound.mining_ratio = clampf(mine_progress / req_time, 0.01, 1.0)

				mine_progress += delta
				progress_updated.emit(clampf(mine_progress / req_time, 0.0, 1.0))

				position.x = 0.32 + randf_range(-0.005, 0.005)
				position.y = -0.28 + randf_range(-0.005, 0.005)

				if mine_progress >= req_time:
					mine_progress = 0.0
					progress_updated.emit(0.0)
					block_mined.emit(target_grid, cell, item_id)
				return

		# 3. Если луч сорвался в пустоту:
		var end_pos := build_ray.global_position + (-build_ray.global_transform.basis.z) * mine_range
		_update_beam(muzzle_point.global_position, end_pos)
		current_target_grid = null
		mine_progress = 0.0
		progress_updated.emit(0.0)
	else:
		_stop_mining()

func _reset_mining() -> void:
	if current_damage > 0.0 or last_target_key != "":
		current_damage = 0.0
		last_target_key = ""
		progress_updated.emit(0.0)

func _update_beam(from_pos: Vector3, to_pos: Vector3) -> void:
	beam_mesh.visible = true
	var dist := from_pos.distance_to(to_pos)
	if dist < 0.01:
		return
	beam_mesh.global_position = (from_pos + to_pos) * 0.5
	beam_mesh.look_at(to_pos, Vector3.UP)
	beam_mesh.rotate_object_local(Vector3.RIGHT, PI * 0.5)
	beam_mesh.scale = Vector3(1.0, dist, 1.0)

func _stop_mining() -> void:
	EMSound.mining_ratio = 0.0
	if beam_mesh != null:
		beam_mesh.visible = false
	mine_progress = 0.0
	progress_updated.emit(0.0)
	current_target_grid = null
	position = Vector3(0.32, -0.28, -0.55)
