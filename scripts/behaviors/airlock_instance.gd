class_name AirlockInstance
extends BlockBehaviorInstance

var slide_distance: float = 0.85
var anim_duration: float = 0.25
var auto_close_delay: float = 3.0
var is_open: bool = false

var _close_timer: Timer

func _ready() -> void:
	add_to_group("airlock_instances")
	_close_timer = Timer.new()
	_close_timer.one_shot = true
	_close_timer.timeout.connect(_on_auto_close_timeout)
	add_child(_close_timer)

func interact(_interactor: Node = null) -> bool:
	if is_open:
		return false

	var linked := _get_linked_airlocks()
	for door in linked:
		door.set_door_state(true)
	return true

func set_door_state(open: bool) -> void:
	is_open = open
	if col_node != null:
		col_node.disabled = open

	if open and auto_close_delay > 0.0:
		_close_timer.start(auto_close_delay)
	elif not open:
		_close_timer.stop()

	if mesh_node != null:
		var target_pos: Vector3 = local_pos + (basis.x * slide_distance) if open else local_pos
		var target_scale: Vector3 = Vector3(0.15, 0.95, 0.95) if open else Vector3.ONE

		var tween := create_tween().set_parallel(true)
		tween.tween_property(mesh_node, "position", target_pos, anim_duration).set_trans(Tween.TRANS_SINE)
		tween.tween_property(mesh_node, "scale", target_scale, anim_duration).set_trans(Tween.TRANS_SINE)

func _on_auto_close_timeout() -> void:
	if not is_open:
		return

	# Проверяем, не стоит ли игрок прямо в проёме двери
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player != null and player.visible and structure != null:
		var door_world := structure.to_global(local_pos)
		if player.global_position.distance_to(door_world) < 1.1:
			_close_timer.start(0.5) # Ждём, пока игрок отойдёт из проёма
			return

	set_door_state(false)


func _get_linked_airlocks() -> Array[AirlockInstance]:
	var by_cell: Dictionary = {}

	if not is_instance_valid(structure):
		return []

	if not "behavior_registry" in structure:
		return []

	var registry: BlockBehaviorRegistry = structure.behavior_registry

	for behavior in registry.get_all_behaviors():
		if behavior is AirlockInstance:
			by_cell[behavior.cell] = behavior

	var result: Array[AirlockInstance] = []
	var visited: Dictionary = {cell: true}
	var queue: Array[AirlockInstance] = [self]
	var head := 0

	while head < queue.size():
		var curr := queue[head]
		head += 1
		result.append(curr)

		var slide_axis := Vector3i(curr.basis.x.round())
		var up_axis := Vector3i(curr.basis.y.round())

		for v_dir in [up_axis, -up_axis]:
			var neighbor_cell: Vector3i = curr.cell + v_dir

			if by_cell.has(neighbor_cell) and not visited.has(neighbor_cell):
				var other: AirlockInstance = by_cell[neighbor_cell]

				if curr.basis.is_equal_approx(other.basis):
					visited[neighbor_cell] = true
					queue.append(other)

		for h_dir in [slide_axis, -slide_axis]:
			var neighbor_cell: Vector3i = curr.cell + h_dir

			if by_cell.has(neighbor_cell) and not visited.has(neighbor_cell):
				var other: AirlockInstance = by_cell[neighbor_cell]

				var same_up := curr.basis.y.dot(other.basis.y) > 0.9
				var opposite_x := curr.basis.x.dot(other.basis.x) < -0.9

				if same_up and opposite_x:
					visited[neighbor_cell] = true
					queue.append(other)

	return result


func get_save_data() -> Dictionary:
	return {"is_open": is_open}


func load_save_data(data: Dictionary) -> void:
	is_open = bool(data.get("is_open", false))
	if is_node_ready():
		set_door_state(is_open)
	elif is_open:
		if col_node != null:
			col_node.disabled = true
		if mesh_node != null:
			mesh_node.position = local_pos + basis.x * slide_distance
			mesh_node.scale = Vector3(0.15, 0.95, 0.95)
