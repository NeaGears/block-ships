extends Node

const SAVE_PATH := "user://savegame.json"
const SAVE_VERSION := 1


func save_game(player: Node3D, inventory: Node) -> Error:
	var data := {
		"version": SAVE_VERSION,
		"player": {
			"position": _vector3_to_array(player.global_position),
			"rotation": _vector3_to_array(player.global_rotation)
		},
		"inventory": inventory.get_save_data()
	}

	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_error("SaveManager: не удалось открыть файл сохранения")
		return FileAccess.get_open_error()

	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	return OK


func load_game(player: Node3D, inventory: Node) -> Error:
	if not FileAccess.file_exists(SAVE_PATH):
		return ERR_FILE_NOT_FOUND

	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		return FileAccess.get_open_error()

	var json := JSON.new()
	var parse_error := json.parse(file.get_as_text())
	file.close()

	if parse_error != OK:
		push_error("SaveManager: ошибка разбора сохранения")
		return parse_error

	var data: Dictionary = json.data
	if int(data.get("version", -1)) != SAVE_VERSION:
		push_error("SaveManager: неподдерживаемая версия сохранения")
		return ERR_INVALID_DATA

	var player_data: Dictionary = data.get("player", {})
	if player_data.has("position"):
		player.global_position = _array_to_vector3(player_data["position"])
	if player_data.has("rotation"):
		player.global_rotation = _array_to_vector3(player_data["rotation"])

	inventory.load_save_data(data.get("inventory", {}))
	return OK


func _vector3_to_array(value: Vector3) -> Array:
	return [value.x, value.y, value.z]


func _array_to_vector3(value: Array) -> Vector3:
	if value.size() != 3:
		return Vector3.ZERO
	return Vector3(float(value[0]), float(value[1]), float(value[2]))
