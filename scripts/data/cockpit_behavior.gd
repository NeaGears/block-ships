class_name CockpitBehavior
extends BlockBehavior

@export var camera_offset: Vector3 = Vector3(0.0, 1.2, 0.0)
@export var mouse_sensitivity: float = 0.003

func create_instance() -> BlockBehaviorInstance:
	var inst := CockpitInstance.new()
	inst.camera_offset = camera_offset
	inst.mouse_sensitivity = mouse_sensitivity
	return inst
