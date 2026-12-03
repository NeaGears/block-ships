class_name MultitoolBehavior
extends ItemBehavior

signal block_mined(target_grid: Node, cell: Vector3i, item_id: StringName)
signal progress_updated(ratio: float)

const TOOL_POSITION := Vector3(0.32, -0.28, -0.55)

var mine_range: float = 8.0
var mining_power: float = 25.0

var is_equipped: bool = false
var tool_visual: Node3D
var muzzle_point: Marker3D
var beam_mesh: MeshInstance3D

var current_target_grid: Node
var current_target_cell: Vector3i = Vector3i.ZERO
var mine_progress: float = 0.0


func equip(user: Node) -> void:
	var head := user.get_node_or_null("Head") as Node3D
	if head == null:
		push_warning("MultitoolBehavior: не найден Head игрока")
		return

	if tool_visual == null:
		_build_tool_visuals()

	if tool_visual.get_parent() != head:
		if tool_visual.get_parent() != null:
			tool_visual.get_parent().remove_child(tool_visual)
		head.add_child(tool_visual)

	tool_visual.position = TOOL_POSITION
	tool_visual.visible = true
	is_equipped = true


func unequip() -> void:
	is_equipped = false
	_stop_mining()

	if tool_visual != null:
		tool_visual.visible = false


func process_item(delta: float, user: Node, ray: RayCast3D) -> void:
	if not is_equipped or tool_visual == null:
		return

	ray.set_collision_mask_value(1, true)
	ray.set_collision_mask_value(2, true)
	ray.set_collision_mask_value(8, true)

	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_stop_mining()
		return

	ray.force_raycast_update()
	var collider := ray.get_collider()

	# 1. Живые сущности
	if collider != null and collider.has_method("take_damage"):
		EMSound.mining_ratio = 0.8
		EMSound.mining_entity = true

		var hit_pos: Vector3 = ray.get_collision_point()
		_update_beam(muzzle_point.global_position, hit_pos)

		current_target_grid = null
		mine_progress = 0.0

		collider.take_damage(mining_power * delta)

		if "hp" in collider and "max_hp" in collider and collider.max_hp > 0.0:
			progress_updated.emit(
				clampf(1.0 - collider.hp / collider.max_hp, 0.0, 1.0)
			)
		else:
			progress_updated.emit(0.0)

		_apply_tool_jitter()
		return

	# 2. GridMap и VoxelAsteroid
	var target_grid: Node = null

	if collider is GridMap or collider is VoxelAsteroid:
		target_grid = collider
	elif collider is Node and collider.is_in_group("asteroids"):
		target_grid = collider.get_node_or_null("GridMap")

	if ray.is_colliding() and target_grid != null:
		EMSound.mining_entity = false

		var hit_pos: Vector3 = ray.get_collision_point()
		var hit_normal: Vector3 = ray.get_collision_normal()
		var hit_world := hit_pos - hit_normal * 0.1
		var cell: Vector3i = target_grid.local_to_map(
			target_grid.to_local(hit_world)
		)
		var mesh_index: int = target_grid.get_cell_item(cell)
		var item_id: StringName = Items_db.items_registry.get_item_id_for_mesh_index(mesh_index)

		if item_id != &"":
			_update_beam(muzzle_point.global_position, hit_pos)

			if target_grid != current_target_grid or cell != current_target_cell:
				current_target_grid = target_grid
				current_target_cell = cell
				mine_progress = 0.0

			var hardness := get_block_hardness(item_id)
			var required_time := hardness / maxf(mining_power, 1.0)

			EMSound.mining_ratio = clampf(
				mine_progress / required_time,
				0.01,
				1.0
			)

			mine_progress += delta
			progress_updated.emit(
				clampf(mine_progress / required_time, 0.0, 1.0)
			)

			_apply_tool_jitter()

			if mine_progress >= required_time:
				mine_progress = 0.0
				progress_updated.emit(0.0)
				block_mined.emit(target_grid, cell, item_id)

			return

	# 3. Пустота
	var end_pos := ray.global_position + (-ray.global_transform.basis.z) * mine_range
	_update_beam(muzzle_point.global_position, end_pos)

	current_target_grid = null
	mine_progress = 0.0
	progress_updated.emit(0.0)


func get_block_hardness(item_id: StringName) -> float:
	match item_id:
		&"base:wire":
			return 10.0
		&"base:window":
			return 15.0
		&"base:stone":
			return 25.0
		&"base:hull":
			return 35.0
		&"base:airlock":
			return 40.0
		&"base:generator":
			return 45.0
		&"base:engine":
			return 50.0
		&"base:iron":
			return 60.0
		&"base:cooper":
			return 75.0
		&"base:cockpit":
			return 80.0
		_:
			return 25.0


func _build_tool_visuals() -> void:
	tool_visual = Node3D.new()
	tool_visual.name = "MultitoolVisual"

	var body := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.12, 0.16, 0.45)

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.22, 0.25, 0.3)
	body_mat.metallic = 0.6
	body_mat.roughness = 0.3
	box.material = body_mat

	body.mesh = box
	tool_visual.add_child(body)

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
	tool_visual.add_child(core)

	muzzle_point = Marker3D.new()
	muzzle_point.position = Vector3(0, 0.02, -0.25)
	tool_visual.add_child(muzzle_point)

	beam_mesh = MeshInstance3D.new()
	beam_mesh.name = "MiningBeam"
	beam_mesh.top_level = true
	beam_mesh.visible = false

	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.015
	cylinder.bottom_radius = 0.015
	cylinder.height = 1.0

	var beam_mat := StandardMaterial3D.new()
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mat.albedo_color = Color(0.3, 1.0, 0.6, 0.9)
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	cylinder.material = beam_mat
	beam_mesh.mesh = cylinder
	tool_visual.add_child(beam_mesh)

	tool_visual.visible = false


func _update_beam(from_pos: Vector3, to_pos: Vector3) -> void:
	beam_mesh.visible = true

	var distance := from_pos.distance_to(to_pos)
	if distance < 0.01:
		return

	beam_mesh.global_position = (from_pos + to_pos) * 0.5
	beam_mesh.look_at(to_pos, Vector3.UP)
	beam_mesh.rotate_object_local(Vector3.RIGHT, PI * 0.5)
	beam_mesh.scale = Vector3(1.0, distance, 1.0)


func _apply_tool_jitter() -> void:
	tool_visual.position.x = TOOL_POSITION.x + randf_range(-0.005, 0.005)
	tool_visual.position.y = TOOL_POSITION.y + randf_range(-0.005, 0.005)


func _stop_mining() -> void:
	EMSound.mining_ratio = 0.0

	if beam_mesh != null:
		beam_mesh.visible = false

	mine_progress = 0.0
	current_target_grid = null

	progress_updated.emit(0.0)

	if tool_visual != null:
		tool_visual.position = TOOL_POSITION
