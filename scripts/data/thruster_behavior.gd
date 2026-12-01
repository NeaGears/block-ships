class_name ThrusterBehavior
extends BlockBehavior

@export var thrust_force: float = 500.0
@export var power_consumption: float = 20.0
@export var flame_scene: PackedScene = null

func create_instance() -> BlockBehaviorInstance:
	var inst := ThrusterInstance.new()
	inst.thrust_force = thrust_force
	inst.flame_scene = flame_scene
	return inst
