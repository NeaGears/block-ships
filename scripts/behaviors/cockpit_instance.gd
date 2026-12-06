class_name CockpitInstance
extends BlockBehaviorInstance

var camera_offset: Vector3 = Vector3(0.0, 1.2, 0.0)
var mouse_sensitivity: float = 0.003

var cam_pivot: Node3D
var cockpit_cam: Camera3D
var look_angles: Vector2 = Vector2.ZERO
var is_active: bool = false

func setup(_structure: Node3D, _cell: Vector3i, _pos: Vector3, _basis: Basis, _mesh: MeshInstance3D, _col: CollisionShape3D, _extra_data: Dictionary = {}) -> void:
	super.setup(_structure, _cell, _pos, _basis, _mesh, _col, _extra_data)
	
	cam_pivot = Node3D.new()
	cam_pivot.transform = Transform3D(_basis, _pos + _basis * camera_offset)
	structure.add_child(cam_pivot)
	
	cockpit_cam = Camera3D.new()
	cam_pivot.add_child(cockpit_cam)

func set_piloted(active: bool) -> void:
	is_active = active
	look_angles = Vector2.ZERO
	if cockpit_cam != null:
		cockpit_cam.rotation = Vector3.ZERO
		cockpit_cam.current = active

func _unhandled_input(event: InputEvent) -> void:
	if not is_active or cockpit_cam == null:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		look_angles.x -= event.relative.x * mouse_sensitivity
		look_angles.y = clamp(look_angles.y - event.relative.y * mouse_sensitivity, deg_to_rad(-85), deg_to_rad(85))
		cockpit_cam.rotation = Vector3(look_angles.y, look_angles.x, 0.0)

func on_removed() -> void:
	if cam_pivot != null and is_instance_valid(cam_pivot):
		cam_pivot.queue_free()
	cam_pivot = null
	cockpit_cam = null
	is_active = false


func on_destroyed() -> void:
	on_removed()
		
func interact(_interactor: Node = null) -> bool:
	if _interactor == null:
		return false

	if structure is RigidBody3D and _interactor.has_method("_enter_ship"):
		_interactor._enter_ship(structure)
		return true

	if (structure is GridMap or structure is VoxelAsteroid) and _interactor.has_method("_launch_ship_from_cockpit"):
		return _interactor._launch_ship_from_cockpit(structure, cell)

	return false
