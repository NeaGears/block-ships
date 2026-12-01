class_name DrillBehavior
extends BlockBehavior

@export var drill_range: float = 16.0
@export var drill_interval: float = 0.35
@export var parasite_dps: float = 35.0
@export var power_consumption: float = 40.0
@export var beam_color: Color = Color(0.25, 1.0, 0.55, 0.9)

func create_instance() -> BlockBehaviorInstance:
	var inst := DrillInstance.new()
	inst.drill_range = drill_range
	inst.drill_interval = drill_interval
	inst.parasite_dps = parasite_dps
	inst.beam_color = beam_color
	return inst
