class_name DrillInstance
extends BlockBehaviorInstance

var drill_range: float = 16.0
var drill_interval: float = 0.35
var parasite_dps: float = 35.0
var beam_color: Color = Color(0.25, 1.0, 0.55, 0.9)

var beam: MeshInstance3D
var dig_timer: float = 0.0
var drill_dir: Vector3 = Vector3.FORWARD

func setup(_structure: Node3D, _cell: Vector3i, _pos: Vector3, _basis: Basis, _mesh: MeshInstance3D, _col: CollisionShape3D, _extra_data: Dictionary = {}) -> void:
	super.setup(_structure, _cell, _pos, _basis, _mesh, _col, _extra_data)
	drill_dir = -_basis.z.normalized()
	_create_beam()

func _create_beam() -> void:
	beam = MeshInstance3D.new()
	beam.top_level = true
	beam.visible = false

	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.045
	cyl.bottom_radius = 0.045
	cyl.height = 1.0

	var beam_mat := StandardMaterial3D.new()
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mat.albedo_color = beam_color
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cyl.material = beam_mat
	beam.mesh = cyl
	add_child(beam)

func tick_drill(delta: float, wants_fire: bool, inv_ui: Node) -> void:
	if beam == null:
		return

	if not wants_fire:
		beam.visible = false
		dig_timer = 0.0
		return

	var efficiency: float = 1.0
	var p_grid = structure.get("power_grid")
	if p_grid != null:
		efficiency = p_grid.get_drill_efficiency(cell)

	if efficiency <= 0.0:
		beam.visible = false
		return

	var world_dir: Vector3 = (structure.global_transform.basis * drill_dir).normalized()
	var start_pos: Vector3 = structure.to_global(local_pos) + world_dir * 0.55
	var end_pos: Vector3 = start_pos + world_dir * drill_range

	var space_state := structure.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(start_pos, end_pos)
	if structure is CollisionObject3D:
		query.exclude = [structure.get_rid()]
	query.collision_mask = 1 | 2 | 128

	var hit := space_state.intersect_ray(query)
	if not hit.is_empty():
		end_pos = hit["position"]
		var collider = hit["collider"]

		if collider is SpaceParasite and collider.has_method("take_damage"):
			collider.take_damage(parasite_dps * efficiency * delta)
		elif collider is GridMap or (collider is Node and collider.is_in_group("asteroids")):
			dig_timer += delta * efficiency
			if dig_timer >= drill_interval:
				dig_timer = 0.0
				_mine_asteroid_voxel(collider, hit["position"], hit["normal"], inv_ui)

	var dist: float = start_pos.distance_to(end_pos)
	if dist > 0.05:
		beam.visible = true
		beam.global_position = start_pos.lerp(end_pos, 0.5)
		var up_ref := Vector3.UP if absf(world_dir.y) < 0.98 else Vector3.FORWARD
		beam.global_transform.basis = Basis.looking_at(world_dir, up_ref) * Basis(Vector3.RIGHT, PI * 0.5)
		beam.scale = Vector3(1.0, dist, 1.0)
	else:
		beam.visible = false

func _mine_asteroid_voxel(target: Node, hit_pos: Vector3, hit_normal: Vector3, inv_ui: Node) -> void:
	var ast_grid = target if (target is GridMap or target is VoxelAsteroid) else target.get_node_or_null("GridMap")
	var ast_body: RigidBody3D = target as RigidBody3D if target is RigidBody3D else target.get_parent() as RigidBody3D
	if ast_grid == null:
		return

	var inside_world: Vector3 = hit_pos - hit_normal * 0.1
	var target_cell: Vector3i = ast_grid.local_to_map(ast_grid.to_local(inside_world))
	var item_id: int = ast_grid.get_cell_item(target_cell)

	if item_id == GridMap.INVALID_CELL_ITEM:
		return

	# Удаляем воксель (VoxelAsteroid сам обновит меш, коллайдеры, массу и удалится если пуст)
	ast_grid.set_cell_item(target_cell, GridMap.INVALID_CELL_ITEM)

	if ast_grid is GridMap:
		if ast_body != null:
			var col := ast_body.get_node_or_null("Col_%d_%d_%d" % [target_cell.x, target_cell.y, target_cell.z])
			if col != null:
				col.queue_free()
			ast_body.mass = maxf(ast_body.mass - 15.0, 10.0)
		if ast_grid.get_used_cells().is_empty():
			if ast_body != null and ast_body.is_in_group("asteroids"):
				ast_body.queue_free()
			else:
				ast_grid.queue_free()

	if inv_ui != null and inv_ui.has_method("add_item"):
		inv_ui.add_item(item_id, 1)

	var director = get_tree().get_first_node_in_group("space_director")
	if director == null and structure.get_parent() != null:
		director = structure.get_parent().get_node_or_null("SpaceDirector")

	if director != null and director.has_method("add_threat_credits"):
		var noise_credits: float = 10.0 if item_id in [Items_db.IRON, Items_db.COOPER] else 4.0
		director.add_threat_credits(noise_credits)

func on_destroyed() -> void:
	if beam != null and is_instance_valid(beam):
		beam.queue_free()

func interact(_interactor: Node = null) -> bool:
	return false
