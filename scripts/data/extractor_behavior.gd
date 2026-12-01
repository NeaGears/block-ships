class_name ExtractorBehavior
extends BlockBehavior

@export var speed_multiplier: float = 1.0 # Множитель скорости переработки (1.0 = базовая)

func create_instance() -> BlockBehaviorInstance:
	var inst := ExtractorInstance.new()
	inst.speed_multiplier = speed_multiplier
	return inst
