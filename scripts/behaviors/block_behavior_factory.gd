class_name BlockBehaviorFactory
extends RefCounted


func create(
	behavior: BlockBehavior,
	parent: Node,
	structure: Node3D,
	cell: Vector3i,
	local_pos: Vector3,
	basis: Basis,
	mesh_node: MeshInstance3D,
	col_node: CollisionShape3D,
	extra_data: Dictionary = {},
	saved_state: Dictionary = {}
) -> BlockBehaviorInstance:
	if behavior == null or parent == null:
		return null

	var instance := behavior.create_instance()
	if instance == null:
		return null

	parent.add_child(instance)

	instance.setup(
		structure,
		cell,
		local_pos,
		basis,
		mesh_node,
		col_node,
		extra_data
	)

	if not saved_state.is_empty() and instance.has_method("deserialize_state"):
		instance.deserialize_state(saved_state)

	return instance
