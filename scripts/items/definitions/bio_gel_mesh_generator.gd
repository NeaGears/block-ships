class_name BioGelMeshGenerator
extends ItemMeshGenerator

func generate(_definition: ItemDef) -> Mesh:
	var arr_mesh := ArrayMesh.new()
	var st := SurfaceTool.new()

	var sphere := SphereMesh.new()
	sphere.radius = 0.32
	sphere.height = 0.55

	var gel_mat := StandardMaterial3D.new()
	gel_mat.albedo_color = Color(0.85, 0.2, 0.55)
	gel_mat.emission_enabled = true
	gel_mat.emission = Color(0.85, 0.2, 0.55)
	gel_mat.emission_energy_multiplier = 0.8
	gel_mat.roughness = 0.15

	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(gel_mat)
	st.append_from(sphere, 0, Transform3D.IDENTITY)
	st.commit(arr_mesh)

	return arr_mesh
