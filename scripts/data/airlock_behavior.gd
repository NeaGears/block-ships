class_name AirlockBehavior
extends BlockBehavior

@export var slide_distance: float = 0.85
@export var anim_duration: float = 0.25
@export var auto_close_delay: float = 3.0 # Через сколько секунд шлюз закроется сам (0 = не закрывать)

func create_instance() -> BlockBehaviorInstance:
	var inst := AirlockInstance.new()
	inst.slide_distance = slide_distance
	inst.anim_duration = anim_duration
	inst.auto_close_delay = auto_close_delay
	return inst
