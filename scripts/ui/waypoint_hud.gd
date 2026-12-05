class_name WaypointHUD
extends CanvasLayer

@export var max_asteroid_view_dist: float = 1200.0 # Дальность видимости маркеров астероидов
@export var max_ship_view_dist: float = 5000.0     # Свой корабль видно издалека всегда

var _markers: Dictionary = {} # Node3D -> Control
var _asteroid_numbers: Dictionary = {} # VoxelAsteroid -> int
var _next_asteroid_number: int = 1

func _ready() -> void:
	layer = 1
	await get_tree().process_frame
	var inv := get_tree().get_first_node_in_group("inventory_ui")
	if inv is CanvasLayer:
		inv.layer = 20
	#print("WaypointHUD layer: ", layer, " | Inventory layer: ", inv.layer if inv else "null")


func _process(_delta: float) -> void:
	if layer != 1:
		layer = 1
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return

	var active_targets: Array[Node3D] = []
	for node in get_tree().get_nodes_in_group("asteroids"):
		if node is Node3D and is_instance_valid(node):
			active_targets.append(node)
	for node in get_tree().get_nodes_in_group("ship"):
		if node is Node3D and is_instance_valid(node):
			active_targets.append(node)

	# Удаляем маркеры уничтоженных или выгруженных объектов
	var valid_markers: Dictionary = {}
	for target in _markers.keys():
		var marker_ui = _markers[target]
		if is_instance_valid(target) and (target in active_targets):
			valid_markers[target] = marker_ui
		else:
			if is_instance_valid(marker_ui):
				marker_ui.queue_free()
	_markers = valid_markers

	var screen_size := get_viewport().get_visible_rect().size
	var screen_center := screen_size * 0.5
	var margin := 36.0 # Отступ маркера от края экрана

	for target in active_targets:
		# Не рисуем маркер на корабль, если мы прямо сейчас сидим в его кабине
		if target.is_in_group("ship") and target.get("is_piloted") == true:
			if _markers.has(target):
				_markers[target].visible = false
			continue

		var world_com: Vector3 = target.global_position
		if target is VoxelAsteroid:
			# У VoxelAsteroid center_of_mass — пользовательское свойство
			# в локальных координатах, несмотря на наследование от StaticBody3D.
			world_com = target.to_global(target.center_of_mass)
		elif target is RigidBody3D:
			# Для динамических физических объектов используем их центр масс.
			world_com = target.to_global(target.center_of_mass)

		var dist := cam.global_position.distance_to(world_com)
		var is_ship := target.is_in_group("ship")
		var sensor_range := maxf(cam.far - 30.0, 100.0)
		var max_d := minf(max_ship_view_dist, sensor_range) if is_ship else minf(max_asteroid_view_dist, sensor_range)

		# Если объект дальше зоны рендеринга — скрываем маркер
		if dist > max_d:
			if _markers.has(target):
				_markers[target].visible = false
			continue

		var is_behind := cam.is_position_behind(world_com)
		var screen_pos := cam.unproject_position(world_com)

		# Для астероидов: показываем только когда они в кадре
		if not is_ship:
			if is_behind or screen_pos.x < 0 or screen_pos.x > screen_size.x or screen_pos.y < 0 or screen_pos.y > screen_size.y:
				if _markers.has(target):
					_markers[target].visible = false
				continue
		else:
			# Для кораблей: если ушёл за край или за спину — прижимаем маркер к краю экрана!
			if is_behind:
				# Инвертируем направление от центра экрана, т.к. за спиной unproject зеркалит координаты
				var dir_from_center := (screen_center - screen_pos).normalized()
				if dir_from_center.length_squared() < 0.001:
					dir_from_center = Vector2.DOWN
				screen_pos = _clamp_to_screen_edge(screen_center, dir_from_center, screen_size, margin)
			elif screen_pos.x < margin or screen_pos.x > screen_size.x - margin or screen_pos.y < margin or screen_pos.y > screen_size.y - margin:
				var dir_from_center := (screen_pos - screen_center).normalized()
				screen_pos = _clamp_to_screen_edge(screen_center, dir_from_center, screen_size, margin)

		var marker := _get_or_create_marker(target, is_ship)
		marker.visible = true
		marker.position = screen_pos

		var mass_kg: float = target.get("mass") if "mass" in target else 0.0
		var mass_str := "%.1f т" % (mass_kg / 1000.0) if mass_kg >= 1000.0 else "%.0f кг" % mass_kg
		var title := "КОРАБЛЬ"
		if target is VoxelAsteroid:
			title = _get_asteroid_designation(target)

		var label := marker.get_node("Label") as Label
		label.text = "%s\n%d м | %s" % [title, roundi(dist), mass_str]

		# Чтобы текст не уезжал за правую/нижнюю границу, когда маркер прижат к краю
		label.position.x = -95.0 if screen_pos.x > screen_size.x - 110.0 else 10.0
		label.position.y = -32.0 if screen_pos.y > screen_size.y - 45.0 else -14.0

func _get_or_create_marker(target: Node3D, is_ship: bool) -> Control:
	if _markers.has(target):
		
		return _markers[target]

	var root := Control.new()
	root.z_index = -10
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Маленький ромб/квадрат в точке центра масс
	var dot := ColorRect.new()
	dot.size = Vector2(8, 8)
	dot.position = Vector2(-4, -4)
	dot.color = Color(0.25, 0.9, 1.0, 0.9) if is_ship else Color(1.0, 0.75, 0.3, 0.85)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dot)

	var label := Label.new()
	label.name = "Label"
	label.position = Vector2(10, -14)
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", dot.color)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	label.add_theme_constant_override("outline_size", 3)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(label)

	_markers[target] = root
	return root

func _clamp_to_screen_edge(center: Vector2, dir: Vector2, screen_size: Vector2, margin: float) -> Vector2:
	var half_bounds := center - Vector2(margin, margin)
	var scale_x := half_bounds.x / maxf(absf(dir.x), 0.0001)
	var scale_y := half_bounds.y / maxf(absf(dir.y), 0.0001)
	var t := minf(scale_x, scale_y)
	return center + dir * t


func _get_asteroid_designation(target: VoxelAsteroid) -> String:
	# Каталожный номер выдаётся один раз на экземпляр астероида.
	# Номер не переиспользуется после уничтожения объекта.
	if not _asteroid_numbers.has(target):
		_asteroid_numbers[target] = _next_asteroid_number
		_next_asteroid_number += 1
	return "AST-%06d" % int(_asteroid_numbers[target])
