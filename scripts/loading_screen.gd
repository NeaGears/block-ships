class_name LoadingScreen
extends CanvasLayer

static var is_loading: bool = false
static var _instance: LoadingScreen = null

var _bg: ColorRect
var _progress_bar: ProgressBar
var _status_label: Label
var _min_display_time: float = 0.8
var _elapsed: float = 0.0
var _asteroid_gen: Node = null

func _init() -> void:
	if _instance != null and is_instance_valid(_instance):
		queue_free()
		return
	_instance = self

func _ready() -> void:
	if _instance != self:
		queue_free()
		return

	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	is_loading = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_ui()

	await get_tree().process_frame
	if get_parent() != null:
		for child in get_parent().get_children():
			if "_template_pool" in child:
				_asteroid_gen = child
				break

func _process(delta: float) -> void:
	if not is_loading:
		return

	var safe_delta: float = minf(delta, 0.05)
	_elapsed += safe_delta

	var pool_progress: float = 0.0
	var ready_cnt: int = 0
	var total_cnt: int = 16
	var sectors_done: bool = false

	if _asteroid_gen != null and is_instance_valid(_asteroid_gen):
		var pool = _asteroid_gen.get("_template_pool")
		var target_size = _asteroid_gen.get("template_pool_size")
		var sq = _asteroid_gen.get("_sector_queue")

		if pool != null and target_size != null:
			ready_cnt = pool.size()
			total_cnt = maxi(int(target_size), 1)
			pool_progress = clampf(float(ready_cnt) / float(total_cnt), 0.0, 1.0)
			sectors_done = (ready_cnt >= total_cnt) and (sq == null or sq.is_empty())
	else:
		pool_progress = 1.0
		sectors_done = true

	var time_progress: float = clampf(_elapsed / _min_display_time, 0.0, 1.0)
	var target_percent: float = minf(pool_progress, time_progress) * 100.0

	_progress_bar.value = move_toward(_progress_bar.value, target_percent, safe_delta * 140.0)

	if pool_progress < 1.0:
		_status_label.text = "Формирование астероидов: %d / %d..." % [ready_cnt, total_cnt]
	else:
		_status_label.text = "Калибровка систем капсулы..."

	if sectors_done and time_progress >= 1.0 and _progress_bar.value >= 99.0:
		_finish_loading()

func _finish_loading() -> void:
	_progress_bar.value = 100.0
	is_loading = false
	if _instance == self:
		_instance = null
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	visible = false
	queue_free()

func _build_ui() -> void:
	_bg = ColorRect.new()
	_bg.color = Color(0.04, 0.06, 0.09, 1.0)
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.add_child(center)

	var vbox := VBoxContainer.new()
	vbox.custom_minimum_size = Vector2(440, 0)
	vbox.add_theme_constant_override("separation", 14)
	center.add_child(vbox)

	var title := Label.new()
	title.text = "ЗАГРУЗКА СЕКТОРА"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.3, 0.9, 1.0))
	vbox.add_child(title)

	_progress_bar = ProgressBar.new()
	_progress_bar.custom_minimum_size = Vector2(440, 24)
	_progress_bar.min_value = 0.0
	_progress_bar.max_value = 100.0
	_progress_bar.value = 0.0
	_progress_bar.show_percentage = true

	var bg_style := StyleBoxFlat.new()
	bg_style.bg_color = Color(0.1, 0.14, 0.2)
	bg_style.set_corner_radius_all(6)
	_progress_bar.add_theme_stylebox_override("background", bg_style)

	var fill_style := StyleBoxFlat.new()
	fill_style.bg_color = Color(0.2, 0.85, 0.65)
	fill_style.set_corner_radius_all(6)
	_progress_bar.add_theme_stylebox_override("fill", fill_style)
	vbox.add_child(_progress_bar)

	_status_label = Label.new()
	_status_label.text = "Инициализация..."
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 13)
	_status_label.add_theme_color_override("font_color", Color(0.65, 0.75, 0.85))
	vbox.add_child(_status_label)
