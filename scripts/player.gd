extends CharacterBody3D

@export var speed := 7.0
@export var boost_multiplier := 2.0 # Множитель скорости при форсаже
@export var mouse_sensitivity := 0.0025
@export var roll_speed := 2.2 # Скорость вращения крена на Q и E
@export var damping := 4.0    # Плавное торможение (инерционные гасители скафандра)

@onready var head: Camera3D = $Head

# --- В НАЧАЛО СКРИПТА ИГРОКА ---
@export var max_hp: float = 100.0
var hp: float = 100.0
var _hp_bar: ProgressBar
var _hp_label: Label

# --- ВЫЗВАТЬ В _ready() ИГРОКА ---
func _setup_player_hp_hud() -> void:
	hp = max_hp
	var hud := CanvasLayer.new()
	hud.layer = 5
	add_child(hud)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	panel.offset_left = -120
	panel.offset_right = 120
	panel.offset_top = 16
	panel.offset_bottom = 64
	hud.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	margin.add_child(vbox)

	_hp_label = Label.new()
	_hp_label.text = "СКАФАНДР: 100 / 100"
	_hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hp_label.add_theme_font_size_override("font_size", 12)
	vbox.add_child(_hp_label)

	_hp_bar = ProgressBar.new()
	_hp_bar.max_value = max_hp
	_hp_bar.value = hp
	_hp_bar.show_percentage = false
	_hp_bar.custom_minimum_size = Vector2(220, 14)
	vbox.add_child(_hp_bar)

# --- МЕТОД ПОЛУЧЕНИЯ УРОНА (вызывается осьминогом) ---
func take_damage(amount: float) -> void:
	EMSound.play_damage_hit()
	hp = clampf(hp - amount, 0.0, max_hp)
	if _hp_bar != null:
		_hp_bar.value = hp
	if _hp_label != null:
		_hp_label.text = "СКАФАНДР: %d / %d" % [int(ceil(hp)), int(max_hp)]
	
	if hp <= 0.0:
		
		_on_player_died()

func _on_player_died() -> void:
	# Возвращаем игрока на стартовую базу (0, 2, 0) и восстанавливаем HP
	global_position = Vector3(0, 3, 0)
	velocity = Vector3.ZERO
	hp = max_hp
	take_damage(0.0) # Обновляем HUD


func _ready() -> void:
	add_to_group("player")
	_setup_player_hp_hud()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	# Сбрасываем наклон камеры, теперь в 3D вращается само тело игрока
	if head != null:
		head.rotation = Vector3.ZERO

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		# Поворот влево/вправо вокруг локальной оси "Вверх" игрока
		rotate_object_local(Vector3.UP, -event.relative.x * mouse_sensitivity)
		# Наклон вверх/вниз вокруг локальной оси "Вправо" игрока (полные 360 градусов)
		rotate_object_local(Vector3.RIGHT, -event.relative.y * mouse_sensitivity)
		# Очищаем накопленные погрешности float, чтобы матрица не искажалась
		transform.basis = transform.basis.orthonormalized()

func _physics_process(delta: float) -> void:

	
	# 1. Крен (вращение вокруг оси взгляда) на клавиши Q и E
	var roll_input := 0.0
	if Input.is_action_pressed("rotate_right"):  # Q
		roll_input += 1.0
	if Input.is_action_pressed("rotate_left"): # E
		roll_input -= 1.0
		
	if roll_input != 0.0:
		rotate_object_local(Vector3.FORWARD, roll_input * roll_speed * delta)
		transform.basis = transform.basis.orthonormalized()

	# 2. Ввод движения (W/S, A/D, Space/Ctrl)
	var input_vec := Vector3.ZERO
	input_vec.x = Input.get_axis("move_left", "move_right")
	input_vec.z = Input.get_axis("move_forward", "move_back")
	input_vec.y = Input.get_axis("move_down", "move_up")

	if input_vec.length() > 1.0:
		input_vec = input_vec.normalized()

	# 3. Форсаж игрока на Shift
	var movement_speed := speed
	if Input.is_action_pressed("boost"):
		movement_speed *= boost_multiplier

	# Переводим локальный ввод в направление взгляда в 3D-пространстве
	var target_velocity: Vector3 = (transform.basis * input_vec) * movement_speed
	
	# Плавный разгон и торможение в невесомости
	velocity = velocity.lerp(target_velocity, damping * delta)
	move_and_slide()
