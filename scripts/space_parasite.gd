class_name SpaceParasite
extends RigidBody3D
var reattach_cooldown: float = 0.0
var recoil_timer: float = 0.0
enum State { IDLE, CHASE_PLAYER, CHASE_SHIP, ATTACHED_SHIP, RECOIL, DORMANT }

var _prev_ship_lin_vel: Vector3 = Vector3.ZERO
var _prev_ship_ang_vel: Vector3 = Vector3.ZERO
var _grip_stamina: float = 0.6


@export_group("Оптимизация и деспавн")
@export var despawn_distance: float = 155.0   # Дистанция, на которой забытый паразит исчезает
@export var spawn_credit_cost: float = 15.0   # Сколько кредитов вернуть Директору при деспавне
var _despawn_check_timer: float = 0.0
@export_group("Засада в астероидах")
@export var wake_up_radius: float = 22.0      # Радиус пробуждения при приближении игрока/корабля
@export var asteroid_dig_time: float = 0.7    # Сколько секунд паразит прогрызает 1 блок породы

var dormant_grid = null
var dormant_cell: Vector3i
var _dig_timer: float = 0.0

@export_group("Характеристики")
@export var max_hp: float = 20.0              # Было 35.0 — сжигается за ~0.8 сек
@export var move_thrust: float = 16.0         # Было 28.0 — более плавный разгон
@export var max_speed: float = 7.5            # Было 12.0 — комфортная скорость для прицеливания
@export var turn_speed: float = 5.0
@export var detect_radius: float = 140.0

@export_group("Маневрирование")
@export var strafe_force: float = 12.0        # Сила бокового уклонения при атаке
@export var strafe_frequency: float = 2.5     # Частота смены галса (зигзага)

@export_group("Атака и паразитизм")
@export var ram_damage: float = 12.0
@export var ram_bounce_impulse: float = 7.5   # Было 14.0 — теперь отлетает на ~4-5 метров, оставаясь в зоне луча
@export var ram_cooldown: float = 1.8
@export var bite_damage: float = 8.0
@export var energy_drain: float = 40.0
@export var detach_angular_speed: float = 3.5
@export var tentacle_count: int = 6

var hp: float
var state: State = State.IDLE
var target_node: Node3D = null
var attached_ship: Node3D = null
var attached_cell: Vector3i
var is_draining_power: bool = false
var tick_timer: float = 0.0

var _visual_root: Node3D
var _head_mesh: MeshInstance3D
var _mouth_core_mat: StandardMaterial3D
var _tentacle_pivots: Array[Node3D] = []
var _strafe_phase: float = 0.0
var _anim_time: float = 0.0

func _ready() -> void:
	
	_strafe_phase = randf() * TAU # Чтобы каждый паразит в стае уклонялся по своей траектории
	hp = max_hp
	freeze = false
	gravity_scale = 0.0
	linear_damp = 2.5
	angular_damp = 5.0
	contact_monitor = true
	max_contacts_reported = 4
	collision_layer = 1
	collision_mask = 1

	var col := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col == null:
		col = CollisionShape3D.new()
		add_child(col)
	if col.shape == null:
		var sphere := SphereShape3D.new()
		sphere.radius = 0.65
		col.shape = sphere

	body_entered.connect(_on_body_entered)
	add_to_group("enemies")
	add_to_group("parasites")
	
	_anim_time = randf() * TAU
	_build_octopus_visuals()

func _physics_process(delta: float) -> void:
	
	if reattach_cooldown > 0.0:
		reattach_cooldown -= delta

	# Проверяем, не спрятался ли игрок в кокпит во время погони за ним
	if state == State.CHASE_PLAYER:
		if target_node == null or not is_instance_valid(target_node) or not target_node.visible:
			_choose_next_chase_state()
	
	# Периодически проверяем, не улетел ли игрок слишком далеко
	if state == State.DORMANT or state == State.IDLE:
		_despawn_check_timer += delta
		if _despawn_check_timer >= 2.0:
			_despawn_check_timer = 0.0
			if _check_too_far_from_player():
				return

	# В спячке анимация почти остановлена (еле заметное дыхание)
	if state == State.DORMANT:
		_animate_octopus(delta * 0.15)
		_process_dormant()
		return

	_animate_octopus(delta)

	match state:
		State.RECOIL:
			recoil_timer -= delta
			if recoil_timer <= 0.0:
				_choose_next_chase_state()
		State.IDLE, State.CHASE_PLAYER, State.CHASE_SHIP:
			_process_free_flight(delta)
			_process_asteroid_digging(delta) # Прогрызаем породу, если на пути блок астероида!
		State.ATTACHED_SHIP:
			_process_attached_ship(delta)

	if attached_ship == null or not is_instance_valid(attached_ship):
		if get_tree().current_scene != null and get_parent() != get_tree().current_scene:
			reparent(get_tree().current_scene, true)
		freeze = false
		_choose_next_chase_state()
		return

	if attached_ship is RigidBody3D:
		var rb := attached_ship as RigidBody3D
		var lin_vel: Vector3 = rb.linear_velocity
		var ang_vel: Vector3 = rb.angular_velocity
		
		var lin_accel: Vector3 = (lin_vel - _prev_ship_lin_vel) / delta
		var ang_accel: Vector3 = (ang_vel - _prev_ship_ang_vel) / delta
		_prev_ship_lin_vel = lin_vel
		_prev_ship_ang_vel = ang_vel

		var global_com: Vector3 = rb.to_global(rb.center_of_mass)
		var r: Vector3 = global_position - global_com
		var total_point_accel: Vector3 = lin_accel + ang_accel.cross(r) + ang_vel.cross(ang_vel.cross(r))
		
		# Вектор от корабля наружу (в _attach_to_ship ось -Z смотрела на блок, значит +Z смотрит наружу)
		var outward_normal: Vector3 = global_transform.basis.z.normalized()
		var peel_force_vec: Vector3 = -total_point_accel
		
		var normal_pull: float = maxf(0.0, peel_force_vec.dot(outward_normal))
		var shear_pull: float = (peel_force_vec - outward_normal * peel_force_vec.dot(outward_normal)).length()
		var effective_g: float = normal_pull + shear_pull * 0.85

		# Порог отрыва (можно привязать к твоему @export var detach_angular_speed * 8.0)
		var threshold: float = detach_angular_speed * 8.0
		if effective_g > threshold:
			_grip_stamina -= delta * (1.0 + (effective_g - threshold) / threshold)
			if _grip_stamina <= 0.0:
				_detach_and_fling(peel_force_vec.normalized(), outward_normal)
				return
		else:
			_grip_stamina = minf(0.6, _grip_stamina + delta * 0.5)

func _process_dormant() -> void:
	# 1. Пробуждение, если игрок раскопал соседний блок и ячейка паразита оголилась
	if not is_instance_valid(dormant_grid):
		_wake_up()
		return

	# Проверяем, не приблизилcя ли игрок или корабль в радиус пробуждения
	_find_priority_target()
	if target_node != null and is_instance_valid(target_node):
		var dist := global_position.distance_to(target_node.global_position)
		if dist <= wake_up_radius:
			_wake_up()

func _wake_up() -> void:
	if state != State.DORMANT:
		return
	state = State.IDLE
	freeze = false
	scale = Vector3.ONE
	dormant_grid = null
	if _mouth_core_mat != null:
		_mouth_core_mat.emission_energy_multiplier = 1.8

# Если паразит заперт внутри астероида или упёрся в породу по пути к игроку — он прогрызает её
func _process_asteroid_digging(delta: float) -> void:
	if target_node == null or not is_instance_valid(target_node):
		return

	# Бросаем короткий луч на 1.2 метра вперёд по направлению к цели
	var dir := (target_node.global_position - global_position).normalized()
	var space_state := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(global_position, global_position + dir * 1.2)
	query.exclude = [get_rid()]
	
	var hit := space_state.intersect_ray(query)
	if not hit.is_empty():
		var collider = hit["collider"]
		if collider is GridMap or collider is VoxelAsteroid:
			var grid = collider
			if not grid.is_in_group("asteroids"):
				return

			var hit_cell: Vector3i = grid.local_to_map(grid.to_local(hit["position"] - hit["normal"] * 0.1))
			var item_id: int = grid.get_cell_item(hit_cell)
			
			if item_id != GridMap.INVALID_CELL_ITEM:
				_dig_timer += delta
				_visual_root.position = Vector3(randf_range(-0.04, 0.04), randf_range(-0.04, 0.04), 0.0)
				
				if _dig_timer >= asteroid_dig_time:
					_dig_timer = 0.0
					_visual_root.position = Vector3.ZERO
					grid.set_cell_item(hit_cell, GridMap.INVALID_CELL_ITEM)
					apply_central_impulse(dir * 4.0)
			return

	_dig_timer = 0.0
	if _visual_root != null:
		_visual_root.position = Vector3.ZERO

func _process_free_flight(delta: float) -> void:
	_find_priority_target()
	if target_node == null or not is_instance_valid(target_node):
		state = State.IDLE
		return

	var to_target := target_node.global_position - global_position
	var dist := to_target.length()
	if dist < 0.001:
		return
	var dir := to_target / dist

	# Разворот ртом (-Z) на цель
	var up_ref := Vector3.UP if abs(dir.y) < 0.95 else Vector3.RIGHT
	var target_basis := Basis.looking_at(dir, up_ref)
	global_transform.basis = Basis(
		global_transform.basis.get_rotation_quaternion().slerp(target_basis.get_rotation_quaternion(), turn_speed * delta)
	)

	# Компенсация орбитального сноса (гасим лишнюю инерцию)
	var forward_speed := linear_velocity.dot(dir)
	var lateral_velocity := linear_velocity - (dir * forward_speed)
	apply_central_force(-lateral_velocity * 4.5)

	# Тяга вперёд к цели
	if forward_speed < max_speed:
		apply_central_force(dir * move_thrust)

	# МАНЕВРИРОВАНИЕ (зигзаг): активно на средней дистанции (от 4 до 35 метров),
	# а на самом финише (< 4 м) осьминог выравнивается для точного тарана
	if dist > 4.0 and dist < 35.0:
		_strafe_phase += delta * strafe_frequency
		var right_axis := global_transform.basis.x
		var up_axis := global_transform.basis.y
		
		# Движение по "восьмёрке" в плоскости прицеливания игрока
		var dodge_vec := (right_axis * sin(_strafe_phase)) + (up_axis * cos(_strafe_phase * 0.7) * 0.6)
		apply_central_force(dodge_vec * strafe_force)

	# 1. ТАРАН ИГРОКА В ОТКРЫТОМ КОСМОСЕ
	if state == State.CHASE_PLAYER and dist < 1.65:
		_ram_player(target_node)

	# 2. ПРИСАСЫВАНИЕ К КОРАБЛЮ
	elif state == State.CHASE_SHIP and reattach_cooldown <= 0.0:
		var closest_dist_sq: float = INF
		for b in target_node.block_data:
			var cell_world: Vector3 = target_node.to_global(b["pos"])
			var d_sq: float = global_position.distance_squared_to(cell_world)
			if d_sq < closest_dist_sq:
				closest_dist_sq = d_sq

		# 2.1 метра (2.1 * 2.1 = 4.41) перекрывает половину блока (0.5м) + радиус паразита + запас на угол
		if closest_dist_sq < 4.41:
			_attach_to_ship(target_node)

func _ram_player(player: Node3D) -> void:
	if player.has_method("take_damage"):
		player.take_damage(ram_damage)

	# Направление отскока: от игрока назад + небольшой случайный уход в сторону
	var bounce_dir := (global_position - player.global_position).normalized()
	if bounce_dir.length_squared() < 0.001:
		bounce_dir = global_transform.basis.z
	bounce_dir = (bounce_dir + Vector3(randf_range(-0.35, 0.35), randf_range(-0.2, 0.3), randf_range(-0.35, 0.35))).normalized()

	# Гасим скорость атаки и отбрасываем паразита назад
	linear_velocity = Vector3.ZERO
	apply_central_impulse(bounce_dir * ram_bounce_impulse)

	# Заодно слегка отталкиваем самого игрока для ощущения физического удара
	if player is CharacterBody3D:
		player.velocity += -bounce_dir * 4.0

	state = State.RECOIL
	recoil_timer = ram_cooldown

func _find_priority_target() -> void:
	for p in get_tree().get_nodes_in_group("player"):
		if is_instance_valid(p) and p.visible:
			var d := global_position.distance_to(p.global_position)
			if d < detect_radius:
				target_node = p
				state = State.CHASE_PLAYER
				return

	for ship in get_tree().get_nodes_in_group("ships"):
		if is_instance_valid(ship) and ship.get("is_piloted") == true:
			var d := global_position.distance_to(ship.global_position)
			if d < detect_radius:
				target_node = ship
				state = State.CHASE_SHIP
				return

	target_node = null

func _on_body_entered(body: Node) -> void:
	if state == State.RECOIL or state == State.ATTACHED_SHIP:
		return

	if body.is_in_group("player") and body.visible:
		_ram_player(body)
	elif body.is_in_group("ships"):
		_attach_to_ship(body)

func _attach_to_ship(ship: Node3D) -> void:
	if reattach_cooldown > 0.0 or ship == null or not is_instance_valid(ship):
		return

	# Ищем ближайший реальный блок корабля к позиции паразита (чтобы не промахнуться в пустую ячейку снизу)
	var closest_block: Dictionary = {}
	var min_dist_sq: float = INF
	for b in ship.block_data:
		var cell_world: Vector3 = ship.to_global(b["pos"])
		var d_sq: float = global_position.distance_squared_to(cell_world)
		if d_sq < min_dist_sq:
			min_dist_sq = d_sq
			closest_block = b

	if closest_block.is_empty():
		return

	attached_ship = ship
	attached_cell = closest_block["cell"]
	state = State.ATTACHED_SHIP
	tick_timer = 0.0
	_grip_stamina = 0.6

	if ship is RigidBody3D:
		var rb := ship as RigidBody3D
		_prev_ship_lin_vel = rb.linear_velocity
		_prev_ship_ang_vel = rb.angular_velocity

	# 1. Считаем локальное смещение паразита относительно центра найденного блока
	var block_local_pos: Vector3 = closest_block["pos"]
	var parasite_local_pos: Vector3 = ship.to_local(global_position)
	var delta_local: Vector3 = parasite_local_pos - block_local_pos

	# 2. Определяем, к какой из 6 граней блока (X, Y или Z) паразит ближе всего
	var face_normal_local := Vector3.ZERO
	var abs_x := absf(delta_local.x)
	var abs_y := absf(delta_local.y)
	var abs_z := absf(delta_local.z)

	if abs_x >= abs_y and abs_x >= abs_z:
		face_normal_local = Vector3(signf(delta_local.x) if abs_x > 0.001 else 1.0, 0, 0)
	elif abs_y >= abs_x and abs_y >= abs_z:
		face_normal_local = Vector3(0, signf(delta_local.y) if abs_y > 0.001 else 1.0, 0)
	else:
		face_normal_local = Vector3(0, 0, signf(delta_local.z) if abs_z > 0.001 else 1.0)

	# 3. Ставим паразита строго на поверхность грани (0.5 м до грани блока + ~0.42 м до кончиков щупалец)
	var attach_distance: float = 0.92
	var snapped_local_pos: Vector3 = block_local_pos + face_normal_local * attach_distance
	global_position = ship.to_global(snapped_local_pos)

	# 4. Разворачиваем пасть строго перпендикулярно грани внутрь блока (-face_normal)
	var world_inward: Vector3 = -(ship.global_transform.basis * face_normal_local).normalized()
	var up_ref := Vector3.UP if absf(world_inward.y) < 0.98 else Vector3.FORWARD
	global_transform.basis = Basis.looking_at(world_inward, up_ref)

	# Отключаем коллизию, чтобы физика не выталкивала его из нижней грани блока
	set_deferred("freeze", true)
	# Вместо отключения CollisionShape3D — переводим на Слой 8 (бит 128) и убираем маску столкновений
	set_deferred("collision_layer", 128)
	set_deferred("collision_mask", 0)
	call_deferred("_deferred_reparent_to_ship", ship)



func _deferred_reparent_to_ship(ship: Node3D) -> void:
	# Проверяем, что за время до конца кадра паразит не сорвался и корабль жив
	if state == State.ATTACHED_SHIP and attached_ship == ship and is_instance_valid(ship):
		reparent(ship, true)
	

func _process_attached_ship(delta: float) -> void:
	if attached_ship == null or not is_instance_valid(attached_ship):
		if get_tree().current_scene != null and get_parent() != get_tree().current_scene:
			call_deferred("reparent", get_tree().current_scene, true)
		set_deferred("freeze", false)
		_choose_next_chase_state()
		return

	if attached_ship is RigidBody3D:
		var rb := attached_ship as RigidBody3D
		var lin_accel: Vector3 = (rb.linear_velocity - _prev_ship_lin_vel) / delta
		_prev_ship_lin_vel = rb.linear_velocity

		# Срываем паразита при высокой угловой скорости ИЛИ резком рывке/торможении (перегрузка > 25 м/с²)
		if rb.angular_velocity.length() > detach_angular_speed or lin_accel.length() > 25.0:
			var ship_pos: Vector3 = rb.global_position
			var ship_vel: Vector3 = rb.linear_velocity
			
			_detach() # здесь attached_ship становится null, поэтому используем сохранённые ship_pos и ship_vel!
			
			reattach_cooldown = 2.5
			recoil_timer = 1.2
			state = State.RECOIL
			
			var eject_dir: Vector3 = (global_position - ship_pos).normalized()
			if eject_dir.length_squared() < 0.001:
				eject_dir = global_transform.basis.z
				
			# Задаём скорость с учётом скорости корабля + импульс отброса
			linear_velocity = ship_vel + eject_dir * 12.0
			return

	var pg = attached_ship.get("power_grid")
	var cell_is_powered: bool = (pg != null and pg.powered_cells.has(attached_cell))

	if cell_is_powered:
		if not is_draining_power:
			is_draining_power = true
			pg.parasite_drain += energy_drain
			pg._recalculate_power_balance()
			attached_ship._update_power_visuals()
	else:
		_stop_draining()
		tick_timer += delta
		if tick_timer >= 1.0:
			tick_timer = 0.0
			var destroyed: bool = attached_ship.damage_cell(attached_cell, bite_damage)
			if destroyed:
				_detach()


func _stop_draining() -> void:
	if is_draining_power and is_instance_valid(attached_ship):
		var pg = attached_ship.get("power_grid")
		if pg != null:
			pg.parasite_drain = max(0.0, pg.parasite_drain - energy_drain)
			pg._recalculate_power_balance()
			attached_ship._update_power_visuals()
	is_draining_power = false

func _detach() -> void:
	_stop_draining()
	attached_ship = null
	target_node = null
	state = State.IDLE
	if get_tree().current_scene != null and get_parent() != get_tree().current_scene:
		call_deferred("reparent", get_tree().current_scene, true)
	freeze = false
	sleeping = false
	# Возвращаем стандартные слой и маску (если у тебя в инспекторе были другие биты — подставь их)
	collision_layer = 1
	collision_mask = 1

func take_damage(amount: float) -> void:
	hp -= amount
	if hp <= 0.0:
		_stop_draining()
		_spawn_loot()
		queue_free()

func _spawn_loot() -> void:
	var world_root := get_tree().current_scene
	if world_root == null:
		return

	var drop_count := randi_range(1, 2)
	for i in range(drop_count):
		var loot := LootDrop.new()
		loot.item_id = Items_db.BIO_GEL
		loot.amount = 1
		world_root.add_child(loot)
		loot.global_position = global_position + Vector3(
			randf_range(-0.3, 0.3),
			randf_range(-0.3, 0.3),
			randf_range(-0.3, 0.3)
		)
		# Небольшой импульс разлёта в космосе
		loot.velocity = Vector3(
			randf_range(-2.5, 2.5),
			randf_range(-2.5, 2.5),
			randf_range(-2.5, 2.5)
		)

# --- ВИЗУАЛ И АНИМАЦИЯ ---
func _build_octopus_visuals() -> void:
	_visual_root = Node3D.new()
	add_child(_visual_root)

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.22, 0.14, 0.32)
	body_mat.roughness = 0.45

	_mouth_core_mat = StandardMaterial3D.new()
	_mouth_core_mat.albedo_color = Color(0.95, 0.25, 0.45)
	_mouth_core_mat.emission_enabled = true
	_mouth_core_mat.emission = Color(0.95, 0.25, 0.45)
	_mouth_core_mat.emission_energy_multiplier = 1.8

	_head_mesh = MeshInstance3D.new()
	var head_sphere := SphereMesh.new()
	head_sphere.radius = 0.42
	head_sphere.height = 0.85
	_head_mesh.mesh = head_sphere
	_head_mesh.material_override = body_mat
	_head_mesh.rotation_degrees.x = 90.0
	_head_mesh.position = Vector3(0, 0, 0.28)
	_visual_root.add_child(_head_mesh)

	var mouth_ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.14
	torus.outer_radius = 0.28
	mouth_ring.mesh = torus
	mouth_ring.material_override = body_mat
	mouth_ring.rotation_degrees.x = 90.0
	mouth_ring.position = Vector3(0, 0, -0.18)
	_visual_root.add_child(mouth_ring)

	var throat := MeshInstance3D.new()
	var throat_sphere := SphereMesh.new()
	throat_sphere.radius = 0.16
	throat_sphere.height = 0.2
	throat.mesh = throat_sphere
	throat.material_override = _mouth_core_mat
	throat.position = Vector3(0, 0, -0.16)
	_visual_root.add_child(throat)

	for i in range(tentacle_count):
		var angle := (TAU / float(tentacle_count)) * i
		var pivot := Node3D.new()
		pivot.position = Vector3(cos(angle) * 0.26, sin(angle) * 0.26, -0.15)
		pivot.rotation.z = angle
		_visual_root.add_child(pivot)
		_tentacle_pivots.append(pivot)

		var seg1 := MeshInstance3D.new()
		var cap1 := CapsuleMesh.new()
		cap1.radius = 0.065
		cap1.height = 0.55
		seg1.mesh = cap1
		seg1.material_override = body_mat
		seg1.rotation_degrees.x = 90.0
		seg1.position = Vector3(0, 0, -0.22)
		pivot.add_child(seg1)

		var tip := MeshInstance3D.new()
		var cap2 := CapsuleMesh.new()
		cap2.radius = 0.035
		cap2.height = 0.35
		tip.mesh = cap2
		tip.material_override = _mouth_core_mat
		tip.rotation_degrees.x = 75.0
		tip.position = Vector3(0, -0.05, -0.52)
		pivot.add_child(tip)

func _animate_octopus(delta: float) -> void:
	if _visual_root == null:
		return

	var is_attached := (state == State.ATTACHED_SHIP)
	_anim_time += delta * (5.5 if is_attached else 3.0)

	var pulse := sin(_anim_time) * 0.08
	if _head_mesh != null:
		_head_mesh.scale = Vector3(1.0 + pulse, 1.0 - pulse * 0.5, 1.0 + pulse)

	for i in range(_tentacle_pivots.size()):
		var pivot := _tentacle_pivots[i]
		var wave := sin(_anim_time + i * 0.7)
		if is_attached:
			pivot.rotation.y = deg_to_rad(55.0 + wave * 8.0)
		else:
			pivot.rotation.y = deg_to_rad(18.0 + wave * 18.0)

	if _mouth_core_mat != null:
		var target_col := Color(0.15, 0.9, 1.0) if is_draining_power else Color(0.95, 0.25, 0.45)
		_mouth_core_mat.albedo_color = target_col
		_mouth_core_mat.emission = target_col
		
func setup_dormant(grid, cell: Vector3i) -> void:
	dormant_grid = grid
	dormant_cell = cell
	state = State.DORMANT
	freeze = true
	
	# Ставим паразита строго в центр вырезанной ячейки астероида и слегка уменьшаем, чтобы не торчал
	global_position = grid.to_global(grid.map_to_local(cell))
	scale = Vector3.ONE * 0.7
	
	# Тушим свечение глотки, пока он спит
	if _mouth_core_mat != null:
		_mouth_core_mat.emission_energy_multiplier = 0.1

func _check_too_far_from_player() -> bool:
	var min_dist := 999999.0

	for p in get_tree().get_nodes_in_group("player"):
		if is_instance_valid(p):
			min_dist = minf(min_dist, global_position.distance_to(p.global_position))

	for ship in get_tree().get_nodes_in_group("ships"):
		if is_instance_valid(ship) and ship.get("is_piloted") == true:
			min_dist = minf(min_dist, global_position.distance_to(ship.global_position))

	if min_dist > despawn_distance:
		# Если паразит всё ещё спал внутри астероида — запечатываем полость обратно камнем
		if state == State.DORMANT and is_instance_valid(dormant_grid):
			if dormant_grid.get_cell_item(dormant_cell) == GridMap.INVALID_CELL_ITEM:
				dormant_grid.set_cell_item(dormant_cell, Items_db.STONE)

		# Возвращаем кредиты Директору, чтобы он заспавнил угрозу в новом секторе
		var director := get_tree().current_scene.get_node_or_null("SpaceDirector")
		if director != null and director.has_method("refund_credits"):
			director.refund_credits(spawn_credit_cost)

		queue_free()
		return true

	return false
	
# Настройки отрыва паразита
@export var detach_g_threshold: float = 28.0   # Порог перегрузки (м/с²), при котором хватка ослабевает
@export var grip_stamina_max: float = 0.6      # Сколько секунд паразит может держаться на пределе
@export var fling_impulse: float = 6.0         # Импульс отброса в сторону при срыве

var attach_local_pos: Vector3 = Vector3.ZERO # Позиция в локальных координатах корабля
var attach_normal_local: Vector3 = Vector3.UP  # Нормаль грани блока (куда смотрит спина осьминога)



func _detach_and_fling(fling_dir: Vector3, outward_normal: Vector3) -> void:
	var ship_ref: Node3D = attached_ship
	var ship_vel: Vector3 = Vector3.ZERO
	
	if ship_ref is RigidBody3D:
		ship_vel = (ship_ref as RigidBody3D).linear_velocity

	attached_ship = null
	is_draining_power = false
	reattach_cooldown = 2.5
	recoil_timer = 1.2
	state = State.RECOIL

	# ОБЯЗАТЕЛЬНО отцепляем паразита от иерархии корабля обратно в сцену космоса!
	if ship_ref != null and is_instance_valid(ship_ref) and ship_ref.get_parent() != null:
		call_deferred("reparent", ship_ref.get_parent(), true)
	elif get_tree().current_scene != null:
		call_deferred("reparent", get_tree().current_scene, true)

	freeze = false
	sleeping = false

	var eject_dir: Vector3 = (fling_dir + outward_normal * 0.6).normalized()
	linear_velocity = ship_vel + eject_dir * ram_bounce_impulse
	angular_velocity = Vector3(randf_range(-4.0, 4.0), randf_range(-4.0, 4.0), randf_range(-4.0, 4.0))


func _choose_next_chase_state() -> void:
	var player_node: Node3D = get_tree().get_first_node_in_group("player") as Node3D
	var ship_node: Node3D = get_tree().get_first_node_in_group("ship") as Node3D
	
	var is_piloting: bool = false
	if player_node != null:
		if "is_piloting" in player_node:
			is_piloting = bool(player_node.get("is_piloting"))
		elif not player_node.visible:
			is_piloting = true

	# Если игрок вышел из кокпита в открытый космос — атакуем игрока
	if player_node != null and is_instance_valid(player_node) and not is_piloting:
		target_node = player_node
		state = State.CHASE_PLAYER
	# Иначе преследуем корабль
	elif ship_node != null and is_instance_valid(ship_node):
		target_node = ship_node
		state = State.CHASE_SHIP
	else:
		target_node = null
		state = State.IDLE
		
	freeze = false
	sleeping = false
	for child in get_children():
		if child is CollisionShape3D:
			child.set_deferred("disabled", false)
	if get_tree().current_scene != null and get_parent() != get_tree().current_scene:
		call_deferred("reparent", get_tree().current_scene, true)
