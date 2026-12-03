class_name ShipPowerGrid
extends Node

signal power_state_changed

var parasite_drain: float = 0.0

@export var fallback_generator_output: float = 100.0
@export var fallback_drill_consumption: float = 40.0
@export var fallback_engine_consumption: float = 20.0

var drills_active: bool = false

var powered_cells: Dictionary = {}       # Vector3i -> true (физически подключены к сети)
var active_generators: Array[Vector3i] = []
var powered_engines: Array[Vector3i] = []
var powered_drills: Array[Vector3i] = []

var _generator_outputs: Dictionary = {}  # Vector3i -> float
var _engine_demands: Dictionary = {}     # Vector3i -> float
var _drill_demands: Dictionary = {}      # Vector3i -> float

var total_production: float = 0.0
var total_demand: float = 0.0
var power_satisfaction: float = 1.0

const NEIGHBORS: Array[Vector3i] = [
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
	Vector3i(0, 1, 0), Vector3i(0, -1, 0),
	Vector3i(0, 0, 1), Vector3i(0, 0, -1)
]

# Принимает словарь всех блоков корабля: { Vector3i: item_id }
func rebuild_from_cells(cells_map: Dictionary) -> void:
	powered_cells.clear()
	active_generators.clear()
	powered_engines.clear()
	powered_drills.clear()
	_generator_outputs.clear()
	_engine_demands.clear()
	_drill_demands.clear()

	var queue: Array[Vector3i] = []
	var visited: Dictionary = {}

	# 1. Ищем все генераторы (через PowerBehavior или по старому индексу)
	for cell: Vector3i in cells_map.keys():
		var item_id: StringName = cells_map[cell]
		var prod := _get_block_production(item_id)
		if prod > 0.0:
			active_generators.append(cell)
			_generator_outputs[cell] = prod
			visited[cell] = true
			powered_cells[cell] = true
			queue.append(cell)

	# 2. Пускаем энергию по проводам и проводящим генераторам (BFS)
	while not queue.is_empty():
		var current: Vector3i = queue.pop_front()

		for dir in NEIGHBORS:
			var next_cell := current + dir
			if visited.has(next_cell) or not cells_map.has(next_cell):
				continue

			visited[next_cell] = true
			var item_id: StringName = cells_map[next_cell]
			var def := Items_db.get_def_by_id(item_id)

			# Провод (или любой блок с PowerBehavior.is_conductor) передаёт энергию дальше
			if item_id == &"base:wire" or (def != null and def.behavior is PowerBehavior and def.behavior.is_conductor):
				powered_cells[next_cell] = true
				queue.append(next_cell)
			# Двигатель принимает энергию, но дальше не проводит
			elif item_id == &"base:engine" or (def != null and def.behavior is ThrusterBehavior):
				powered_cells[next_cell] = true
				powered_engines.append(next_cell)
				_engine_demands[next_cell] = _get_engine_consumption(def)
			# Бур принимает энергию, но дальше не проводит
			elif item_id == &"base:drill" or (def != null and def.behavior is DrillBehavior):
				powered_cells[next_cell] = true
				powered_drills.append(next_cell)
				_drill_demands[next_cell] = _get_drill_consumption(def)

	_recalculate_power_balance()


func _get_block_production(item_id: StringName) -> float:
	var def := Items_db.get_def_by_id(item_id)
	if def != null and def.behavior is PowerBehavior:
		return def.behavior.production
	if item_id == &"base:generator":
		return fallback_generator_output
	return 0.0


func _get_engine_consumption(def: BlockDef) -> float:
	if def != null and def.behavior is ThrusterBehavior:
		return def.behavior.power_consumption
	return fallback_engine_consumption


func _get_drill_consumption(def: BlockDef) -> float:
	if def != null and def.behavior is DrillBehavior:
		return def.behavior.power_consumption
	return fallback_drill_consumption


func _recalculate_power_balance() -> void:
	var prev_sat := power_satisfaction

	total_production = 0.0
	for prod: float in _generator_outputs.values():
		total_production += prod

	var engines_drain := 0.0
	for drain: float in _engine_demands.values():
		engines_drain += drain

	var drills_drain := 0.0
	if drills_active:
		for drain: float in _drill_demands.values():
			drills_drain += drain

	total_demand = engines_drain + drills_drain + parasite_drain

	# МЕХАНИКА CORNEROIDS: «Всё или ничего»
	# Если выработка меньше потребления (или генераторов нет) — полная просадка сети (0.0)
	if total_demand <= 0.0:
		power_satisfaction = 1.0 if total_production > 0.0 else 0.0
	elif total_production < total_demand:
		power_satisfaction = 0.0
	else:
		power_satisfaction = 1.0

	if not is_equal_approx(prev_sat, power_satisfaction):
		power_state_changed.emit()


func set_drills_active(active: bool) -> void:
	if drills_active != active:
		drills_active = active
		_recalculate_power_balance()


func get_drill_efficiency(drill_cell: Vector3i) -> float:
	if not powered_cells.has(drill_cell):
		return 0.0
	return power_satisfaction


func get_engine_efficiency(engine_cell: Vector3i) -> float:
	if not powered_cells.has(engine_cell):
		return 0.0
	return power_satisfaction
