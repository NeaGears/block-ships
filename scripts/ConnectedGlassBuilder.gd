class_name ConnectedGlassBuilder
extends RefCounted

# Описание 6 граней куба: нормаль, ось "вправо" (U), ось "вверх" (V)
const FACES: Array[Dictionary] = [
	{"n": Vector3i(0, 0, 1),  "u": Vector3i(1, 0, 0),  "v": Vector3i(0, 1, 0)},  # +Z (Front)
	{"n": Vector3i(0, 0, -1), "u": Vector3i(-1, 0, 0), "v": Vector3i(0, 1, 0)},  # -Z (Back)
	{"n": Vector3i(1, 0, 0),  "u": Vector3i(0, 0, -1), "v": Vector3i(0, 1, 0)},  # +X (Right)
	{"n": Vector3i(-1, 0, 0), "u": Vector3i(0, 0, 1),  "v": Vector3i(0, 1, 0)},  # -X (Left)
	{"n": Vector3i(0, 1, 0),  "u": Vector3i(1, 0, 0),  "v": Vector3i(0, 0, -1)}, # +Y (Top)
	{"n": Vector3i(0, -1, 0), "u": Vector3i(1, 0, 0),  "v": Vector3i(0, 0, 1)}   # -Y (Bottom)
]

static func build_glass_mesh(glass_cells: Dictionary, all_cells: Dictionary, cell_size: Vector3, glass_mat: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if glass_mat != null:
		st.set_material(glass_mat)

	var half := cell_size * 0.5
	
	var uv_bounds: Array[Dictionary] = []

	for f in FACES:
		var u: Vector3i = f["u"]
		var v: Vector3i = f["v"]

		var min_u := INF
		var max_u := -INF
		var min_v := INF
		var max_v := -INF

		for cell: Vector3i in glass_cells.keys():
			var cu := Vector3(cell).dot(Vector3(u))
			var cv := Vector3(cell).dot(Vector3(v))

			min_u = minf(min_u, cu - 0.5)
			max_u = maxf(max_u, cu + 0.5)
			min_v = minf(min_v, cv - 0.5)
			max_v = maxf(max_v, cv + 0.5)

			uv_bounds.append({
			"min": Vector2(min_u, min_v),
			"size": Vector2(max_u - min_u, max_v - min_v)
			})

	for cell: Vector3i in glass_cells.keys():
		var center := (Vector3(cell) + Vector3(0.5, 0.5, 0.5)) * cell_size

		for face_index in range(FACES.size()):
			var f: Dictionary = FACES[face_index]
			var n: Vector3i = f["n"]
			var neighbor_front: Vector3i = cell + n

			# 1. Если перед гранью стоит другое стекло или сплошной блок — внутреннюю грань не рисуем!
			if glass_cells.has(neighbor_front):
				continue
			if all_cells.has(neighbor_front):
				var ndef := Items_db.get_def_by_id(all_cells[neighbor_front])
				if ndef == null or ndef.is_solid:
					continue

			var u: Vector3i = f["u"]
			var v: Vector3i = f["v"]

			# 2. Проверяем 4 соседей в плоскости этой грани: есть ли там стекло?
			var has_left   := glass_cells.has(cell - u)
			var has_right  := glass_cells.has(cell + u)
			var has_bottom := glass_cells.has(cell - v)
			var has_top    := glass_cells.has(cell + v)

			# Кодируем в Color: 1.0 = рисовать рамку, 0.0 = слить с соседним стеклом
			var mask_col := Color(
				0.0 if has_left else 1.0,
				0.0 if has_right else 1.0,
				0.0 if has_bottom else 1.0,
				0.0 if has_top else 1.0
			)

			var fn := Vector3(n)
			var fu := Vector3(u) * half
			var fv := Vector3(v) * half
			var face_center := center + fn * half

			# 4 угла грани (по часовой стрелке для корректного cull_back)
			var p0 := face_center - fu - fv # низ-лево (UV 0, 0)
			var p1 := face_center + fu - fv # низ-право (UV 1, 0)
			var p2 := face_center + fu + fv # верх-право (UV 1, 1)
			var p3 := face_center - fu + fv # верх-лево (UV 0, 1)

			var bounds: Dictionary = uv_bounds[face_index]
			var uv_min: Vector2 = bounds["min"]
			var uv_size: Vector2 = bounds["size"]

			var cell_uv := Vector2(
				Vector3(cell).dot(Vector3(u)),
				Vector3(cell).dot(Vector3(v))
			)

			var uv0 := (cell_uv + Vector2(-0.5, -0.5) - uv_min) / uv_size
			var uv1 := (cell_uv + Vector2( 0.5, -0.5) - uv_min) / uv_size
			var uv2 := (cell_uv + Vector2( 0.5,  0.5) - uv_min) / uv_size
			var uv3 := (cell_uv + Vector2(-0.5,  0.5) - uv_min) / uv_size

			_add_quad(st, p0, p1, p2, p3, fn, mask_col, uv0, uv1, uv2, uv3)


	return st.commit()

static func _add_quad(
	st: SurfaceTool,
	p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3,
	normal: Vector3,
	col: Color,
	uv0: Vector2, uv1: Vector2,
	uv2: Vector2, uv3: Vector2
	) -> void:
	st.set_normal(normal)
	st.set_color(col)

	st.set_uv(uv0); st.add_vertex(p0)
	st.set_uv(uv1); st.add_vertex(p1)
	st.set_uv(uv2); st.add_vertex(p2)

	st.set_uv(uv0); st.add_vertex(p0)
	st.set_uv(uv2); st.add_vertex(p2)
	st.set_uv(uv3); st.add_vertex(p3)
