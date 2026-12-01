@tool
extends EditorScript

const OUT_DIR := "res://block_assets/"

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)

	# 1. Генерируем и сохраняем куб с 6 независимыми гранями (сетка UV 3x2)
	var mesh := _create_6_sided_box_mesh(Vector3.ONE)
	ResourceSaver.save(mesh, OUT_DIR + "cube_6sided_empty.res")

	## 2. Генерируем стартовые текстуры 384x256 (каждая грань 128x128) для направленных блоков
	#_generate_block_texture("cockpit_tex.png", Color(0.22, 0.48, 0.65), Color(0.1, 0.85, 1.0), Color(0.45, 0.2, 0.2))
	#_generate_block_texture("engine_tex.png",  Color(0.32, 0.35, 0.40), Color(0.2, 0.5, 0.7),  Color(1.0, 0.42, 0.1))
	#_generate_block_texture("airlock_tex.png", Color(0.65, 0.68, 0.72), Color(0.2, 0.85, 0.4), Color(0.95, 0.75, 0.15))

	EditorInterface.get_resource_filesystem().scan()
	print("Готово! Меш и текстуры сохранены в ", OUT_DIR)

func _create_6_sided_box_mesh(size: Vector3) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var h := size * 0.5
	var w := 1.0 / 3.0
	var v_h := 0.5

	var add_face := func(v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3, n: Vector3, col: int, row: int):
		var u0 := col * w
		var u1 := (col + 1) * w
		var t0 := row * v_h
		var t1 := (row + 1) * v_h

		st.set_normal(n)
		st.set_uv(Vector2(u0, t1)); st.add_vertex(v0)
		st.set_uv(Vector2(u0, t0)); st.add_vertex(v1)
		st.set_uv(Vector2(u1, t0)); st.add_vertex(v2)

		st.set_uv(Vector2(u0, t1)); st.add_vertex(v0)
		st.set_uv(Vector2(u1, t0)); st.add_vertex(v2)
		st.set_uv(Vector2(u1, t1)); st.add_vertex(v3)

	# Верхний ряд (row = 0): [0: ПЕРЕД -Z] | [1: ЗАД +Z] | [2: ВЕРХ +Y]
	add_face.call(Vector3(h.x, -h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z), Vector3(-h.x, -h.y, -h.z), Vector3.FORWARD, 0, 0)
	add_face.call(Vector3(-h.x, -h.y, h.z), Vector3(-h.x, h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3.BACK, 1, 0)
	add_face.call(Vector3(-h.x, h.y, h.z), Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z), Vector3.UP, 2, 0)

	# Нижний ряд (row = 1): [0: ЛЕВО -X] | [1: ПРАВО +X] | [2: НИЗ -Y]
	add_face.call(Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, h.y, -h.z), Vector3(-h.x, h.y, h.z), Vector3(-h.x, -h.y, h.z), Vector3.LEFT, 0, 1)
	add_face.call(Vector3(h.x, -h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3.RIGHT, 1, 1)
	add_face.call(Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, -h.y, -h.z), Vector3.DOWN, 2, 1)

	return st.commit()

func _generate_block_texture(file_name: String, base_col: Color, front_col: Color, back_col: Color) -> void:
	var tile := 128
	var img := Image.create(tile * 3, tile * 2, false, Image.FORMAT_RGBA8)

	# Заливаем все 6 тайлов базовым цветом с тёмной рамкой (обводкой рёбер)
	for row in range(2):
		for col in range(3):
			var ox := col * tile
			var oy := row * tile
			img.fill_rect(Rect2i(ox, oy, tile, tile), base_col.darkened(0.45))
			img.fill_rect(Rect2i(ox + 4, oy + 4, tile - 8, tile - 8), base_col)

	# 1. ПЕРЕД (-Z) — тайл (0, 0): яркий визор и шеврон вверх
	img.fill_rect(Rect2i(16, 16, tile - 32, tile - 32), Color(0.06, 0.1, 0.14))
	for i in range(36):
		var y_off := 44 + int(i * 0.6)
		img.fill_rect(Rect2i(64 - i - 4, y_off, 8, 8), front_col)
		img.fill_rect(Rect2i(64 + i - 4, y_off, 8, 8), front_col)

	# 2. ЗАД (+Z) — тайл (1, 0): кольцо сопла / X-маркер
	var bx := tile
	img.fill_rect(Rect2i(bx + 20, 20, tile - 40, tile - 40), Color(0.08, 0.08, 0.1))
	img.fill_rect(Rect2i(bx + 26, 26, tile - 52, tile - 52), back_col)
	img.fill_rect(Rect2i(bx + 38, 38, tile - 76, tile - 76), Color(0.06, 0.06, 0.07))

	# 3. ВЕРХ (+Y) — тайл (2, 0): стрелка вдоль корпуса (указывает вверх/вперёд)
	var tx := tile * 2
	img.fill_rect(Rect2i(tx + 58, 28, 12, 72), base_col.lightened(0.25))
	for i in range(20):
		img.fill_rect(Rect2i(tx + 64 - i, 24 + i, i * 2, 4), base_col.lightened(0.35))

	img.save_png(OUT_DIR + file_name)
