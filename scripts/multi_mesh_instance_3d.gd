extends Node3D

@export_group("Дальние звезды")
@export var stars_count: int = 1200
@export var stars_distance: float = 500.0

@export_group("Скопления газа (по умолчанию выключены)")
@export var enable_gas_clouds: bool = false:
	set(value):
		enable_gas_clouds = value
		if dust_inst != null:
			dust_inst.visible = value
@export var gas_particle_count: int = 250
@export var gas_radius: float = 40.0

var stars_node: MultiMeshInstance3D
var dust_inst: MultiMeshInstance3D
var dust_mm: MultiMesh
var dust_positions: PackedVector3Array = []

func _ready() -> void:
	_setup_stars()
	_setup_gas_clouds()

func _setup_stars() -> void:
	stars_node = MultiMeshInstance3D.new()
	stars_node.extra_cull_margin = 16384.0
	add_child(stars_node)
	
	var mesh := BoxMesh.new()
	mesh.size = Vector3(1.2, 1.2, 1.2)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mesh.material = mat
	
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = stars_count
	stars_node.multimesh = mm
	
	for i in range(stars_count):
		var dir := Vector3(randfn(0.0, 1.0), randfn(0.0, 1.0), randfn(0.0, 1.0)).normalized()
		var pos := dir * stars_distance
		var scale_val := randf_range(0.5, 1.8)
		var b := Basis.IDENTITY.scaled(Vector3.ONE * scale_val)
		mm.set_instance_transform(i, Transform3D(b, pos))
		
		var brightness := randf_range(0.4, 1.0)
		var star_col := Color(0.85, 0.92, 1.0) if randf() > 0.3 else Color(1.0, 0.9, 0.75)
		mm.set_instance_color(i, star_col * brightness)

func _setup_gas_clouds() -> void:
	dust_inst = MultiMeshInstance3D.new()
	dust_inst.extra_cull_margin = 16384.0
	dust_inst.visible = enable_gas_clouds
	add_child(dust_inst)
	
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.08, 0.08, 0.08)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.45, 0.75, 0.7, 0.6)
	mesh.material = mat
	
	dust_mm = MultiMesh.new()
	dust_mm.transform_format = MultiMesh.TRANSFORM_3D
	dust_mm.mesh = mesh
	dust_mm.instance_count = gas_particle_count
	dust_inst.multimesh = dust_mm
	
	dust_positions.resize(gas_particle_count)
	for i in range(gas_particle_count):
		dust_positions[i] = Vector3(
			randf_range(-gas_radius, gas_radius),
			randf_range(-gas_radius, gas_radius),
			randf_range(-gas_radius, gas_radius)
		)

func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
		
	var cam_pos := cam.global_position
	
	# Звезды всегда привязаны к камере — никакого мельтешения при полете
	if stars_node != null:
		stars_node.global_position = cam_pos
	
	# Обновляем газовое облако только если мы сейчас внутри него
	if enable_gas_clouds and dust_mm != null:
		var diameter := gas_radius * 2.0
		for i in range(gas_particle_count):
			var pos := dust_positions[i]
			var diff := pos - cam_pos
			
			if diff.x > gas_radius: pos.x -= diameter
			elif diff.x < -gas_radius: pos.x += diameter
			
			if diff.y > gas_radius: pos.y -= diameter
			elif diff.y < -gas_radius: pos.y += diameter
			
			if diff.z > gas_radius: pos.z -= diameter
			elif diff.z < -gas_radius: pos.z += diameter
			
			dust_positions[i] = pos
			dust_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, pos))
