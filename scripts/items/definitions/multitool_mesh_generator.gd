class_name MultitoolMeshGenerator
extends ItemMeshGenerator

func generate(_definition: ItemDef) -> Mesh:
	var arr_mesh := ArrayMesh.new()
	var st := SurfaceTool.new()

	var body_box := BoxMesh.new()
	body_box.size = Vector3(0.12, 0.16, 0.45)

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.22, 0.25, 0.3)
	body_mat.metallic = 0.6
	body_mat.roughness = 0.3

	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(body_mat)
	st.append_from(body_box, 0, Transform3D.IDENTITY)
	st.commit(arr_mesh)

	var core_box := BoxMesh.new()
	core_box.size = Vector3(0.08, 0.05, 0.25)

	var core_mat := StandardMaterial3D.new()
	core_mat.albedo_color = Color(0.2, 0.95, 0.55)
	core_mat.emission_enabled = true
	core_mat.emission = Color(0.2, 0.95, 0.55)
	core_mat.emission_energy_multiplier = 2.0

	st.clear()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(core_mat)
	st.append_from(
		core_box,
		0,
		Transform3D(Basis.IDENTITY, Vector3(0, 0.09, -0.02))
	)
	st.commit(arr_mesh)

	return arr_mesh
