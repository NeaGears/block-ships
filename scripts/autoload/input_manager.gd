extends Node

# --- КОНСТАНТЫ ДЕЙСТВИЙ (все клавиши игры в одном месте) ---
const MOVE_FORWARD := &"move_forward"
const MOVE_BACK := &"move_back"
const MOVE_LEFT := &"move_left"
const MOVE_RIGHT := &"move_right"
const MOVE_UP := &"move_up"
const MOVE_DOWN := &"move_down"
const ROLL_LEFT := &"rotate_left"
const ROLL_RIGHT := &"rotate_right"

const INTERACT := &"interact"               # F — кокпит, шлюз, извлекатель материи, верстак
const BUILD_ROTATE := &"build_rotate"       # R — поворот блока при строительстве
const BUILD_PLACE := &"build_place"         # ЛКМ — поставить блок / использовать мультитул
const CONFIG_MODE := &"config_mode"         # TAB — режим настройки двигателей
const LAUNCH_SHIP := &"launch_ship"         # ENTER — сборка/запуск корабля
const DISASSEMBLE_SHIP := &"disassemble_ship" # T — разборка корабля в сетку
const NEXT_CAMERA := &"next_camera"         # V или C — переключение камер корабля
const FLASHLIGHT := &"flashlight"           # L — фонарик скафандра
const DEBUG_SPAWN_ENEMY := &"debug_spawn_enemy" # K — тестовый спавн паразита
const TOGGLE_INVENTORY := &"toggle_inventory" # I — открыть/закрыть трюм и крафт

# Карта привязок по умолчанию: Action -> Array[Key / MouseButton]
const DEFAULT_BINDINGS: Dictionary = {
	MOVE_FORWARD: [KEY_W],
	MOVE_BACK: [KEY_S],
	MOVE_LEFT: [KEY_A],
	MOVE_RIGHT: [KEY_D],
	MOVE_UP: [KEY_SPACE],
	MOVE_DOWN: [KEY_CTRL],
	ROLL_LEFT: [KEY_Q],
	ROLL_RIGHT: [KEY_E],
	TOGGLE_INVENTORY: [KEY_I],

	INTERACT: [KEY_F],
	BUILD_ROTATE: [KEY_R],
	CONFIG_MODE: [KEY_TAB],
	LAUNCH_SHIP: [KEY_ENTER, KEY_KP_ENTER],
	DISASSEMBLE_SHIP: [KEY_T],
	NEXT_CAMERA: [KEY_V],
	FLASHLIGHT: [KEY_L],
	DEBUG_SPAWN_ENEMY: [KEY_K]
}

func _ready() -> void:
	_register_default_actions()

func _register_default_actions() -> void:
	for action_name: StringName in DEFAULT_BINDINGS.keys():
		if not InputMap.has_action(action_name):
			InputMap.add_action(action_name)

		# Если у действия ещё нет привязанных клавиш — добавляем дефолтные
		if InputMap.action_get_events(action_name).is_empty():
			for key_code in DEFAULT_BINDINGS[action_name]:
				var ev := InputEventKey.new()
				ev.keycode = key_code
				InputMap.action_add_event(action_name, ev)
