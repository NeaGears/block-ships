class_name ExtractorInstance
extends BlockBehaviorInstance

signal state_changed

var speed_multiplier: float = 1.0

var input_item_id: StringName = &""
var input_count: int = 0
var output_buffer: Dictionary = {} # StringName Static ID -> amount

var progress: float = 0.0
var is_working: bool = false
var _elapsed: float = 0.0

func _ready() -> void:
	add_to_group("extractor_instances")

func interact(_interactor: Node = null) -> bool:
	ExtractorUI.open_for(self)
	return true

func _process(delta: float) -> void:
	if input_item_id == &"" or input_count <= 0:
		if is_working or progress != 0.0:
			is_working = false
			progress = 0.0
			_elapsed = 0.0
			state_changed.emit()
		return

	var def: BlockDef = Items_db.get_def_by_id(input_item_id)
	if def == null or def.decomposition.is_empty():
		is_working = false
		return

	is_working = true
	var duration := maxf(def.decompose_time / maxf(speed_multiplier, 0.1), 0.1)
	_elapsed += delta
	progress = clampf(_elapsed / duration, 0.0, 1.0)
	state_changed.emit()

	if _elapsed >= duration:
		_elapsed -= duration
		_finish_one_block(def)

func can_accept_block(item_id: StringName) -> bool:
	var def: BlockDef = Items_db.get_def_by_id(item_id)
	if def == null or def.decomposition.is_empty():
		return false
	if input_item_id != &"" and input_item_id != item_id and input_count > 0:
		return false
	return true

func insert_blocks(item_id: StringName, amount: int) -> bool:
	if not can_accept_block(item_id) or amount <= 0:
		return false
	input_item_id = item_id
	input_count += amount
	state_changed.emit()
	return true

func _finish_one_block(def: BlockDef) -> void:
	for el_id_raw in def.decomposition.keys():
		var element_id := ItemsRegistry.normalize_id(StringName(el_id_raw))
		if Items_db.get_element_by_id(element_id) != null:
			var out_amt: int = int(def.decomposition[el_id_raw])
			output_buffer[element_id] = output_buffer.get(element_id, 0) + out_amt

	input_count -= 1
	if input_count <= 0:
		input_count = 0
		input_item_id = &""
		progress = 0.0
		is_working = false

	state_changed.emit()

func take_all_output(inv: Node) -> void:
	if inv == null:
		return
	for el_id in output_buffer.keys():
		var amt: int = output_buffer[el_id]
		if amt > 0:
			inv.add_item(el_id, amt)
	output_buffer.clear()
	state_changed.emit()

func return_input_to_inventory(inv: Node) -> void:
	if inv == null:
		return
	if input_item_id != &"" and input_count > 0:
		inv.add_item(input_item_id, input_count)
	input_item_id = &""
	input_count = 0
	_elapsed = 0.0
	progress = 0.0
	is_working = false
	state_changed.emit()

		
func serialize_state() -> Dictionary:
	var saved_output: Dictionary = {}
	for item_id in output_buffer:
		if item_id != &"":
			saved_output[String(item_id)] = output_buffer[item_id]

	var saved_input_item_id := String(input_item_id)

	return {
		"input_item_id": saved_input_item_id,
		"input_count": input_count,
		"output_buffer": saved_output,
		"progress": progress,
		"_elapsed": _elapsed
	}


func deserialize_state(data: Dictionary) -> void:
	if data.is_empty():
		return

	input_item_id = ItemsRegistry.normalize_id(StringName(data.get("input_item_id", "")))
	if not Items_db.items_registry.has_item(input_item_id):
		input_item_id = &""

	input_count = int(data.get("input_count", 0))
	output_buffer.clear()

	var saved_output: Dictionary = data.get("output_buffer", {})
	for item_id in saved_output:
		var stable_id := ItemsRegistry.normalize_id(StringName(item_id))
		if Items_db.items_registry.has_item(stable_id):
			output_buffer[stable_id] = int(saved_output[item_id])

	progress = float(data.get("progress", 0.0))
	_elapsed = float(data.get("_elapsed", 0.0))
	is_working = input_item_id != &"" and input_count > 0
	state_changed.emit()

func on_destroyed() -> void:
	if ExtractorUI.active_extractor == self:
		ExtractorUI.close_ui()
	var inv := get_tree().get_first_node_in_group("inventory_ui")
	if inv != null:
		return_input_to_inventory(inv)
		take_all_output(inv)

func _exit_tree() -> void:
	# При переносе между сеткой и кораблём просто закрываем окно, не выбрасывая ресурсы!
	if ExtractorUI.active_extractor == self:
		ExtractorUI.close_ui()
