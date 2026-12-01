class_name ThrusterInstance
extends BlockBehaviorInstance

var thrust_force: float = 500.0
var flame_scene: PackedScene = null

var engine_dir: Vector3 = Vector3.BACK
var flame_node: Node3D = null
var groups: Array = []
var is_active: bool = false

func setup(_structure: Node3D, _cell: Vector3i, _pos: Vector3, _basis: Basis, _mesh: MeshInstance3D, _col: CollisionShape3D, _extra_data: Dictionary = {}) -> void:
	super.setup(_structure, _cell, _pos, _basis, _mesh, _col, _extra_data)
	engine_dir = _basis.z.normalized()
	
	var raw_groups = _extra_data.get("groups", [])
	if raw_groups is int:
		groups = [raw_groups]
	else:
		groups = raw_groups.duplicate()

	if flame_scene != null and mesh_node != null:
		flame_node = flame_scene.instantiate()
		flame_node.visible = false
		mesh_node.add_child(flame_node)

## Возвращает локальный вектор силы тяги (или Vector3.ZERO, если двигатель не должен работать)
func compute_thrust(pressed_groups: Array[int]) -> Vector3:
	is_active = false
	
	var matched := false
	for g in pressed_groups:
		if g in groups:
			matched = true
			break
			
	if not matched:
		_update_flame()
		return Vector3.ZERO

	var efficiency := 1.0
	var p_grid = structure.get("power_grid")
	if p_grid != null:
		efficiency = p_grid.get_engine_efficiency(cell)

	if efficiency <= 0.0:
		_update_flame()
		return Vector3.ZERO

	is_active = true
	_update_flame()
	return -engine_dir * (thrust_force * efficiency)

func _update_flame() -> void:
	if flame_node != null:
		flame_node.visible = is_active

func on_destroyed() -> void:
	if flame_node != null and is_instance_valid(flame_node):
		flame_node.queue_free()
		
func interact(_interactor: Node = null) -> bool:
	return false
