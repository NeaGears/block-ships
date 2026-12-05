class_name BlockBehaviorInstance
extends Node

var structure: Node3D        # Ссылка на корабль (Ship) или станцию
var cell: Vector3i           # Координата в сетке
var local_pos: Vector3       # Локальная позиция центра блока
var basis: Basis             # Ориентация блока
var mesh_node: MeshInstance3D
var col_node: CollisionShape3D

func setup(_structure: Node3D, _cell: Vector3i, _pos: Vector3, _basis: Basis, _mesh: MeshInstance3D, _col: CollisionShape3D, _extra_data: Dictionary = {}) -> void:
	structure = _structure
	cell = _cell
	local_pos = _pos
	basis = _basis
	mesh_node = _mesh
	col_node = _col

## Вызывается, когда игрок взаимодействует с этим блоком (например, нажимает E)
func interact(_interactor: Node = null) -> bool:
	return false

## Вызывается перед уничтожением блока при получении урона
func on_destroyed() -> void:
	pass
	
func on_removed() -> void:
	pass
	
func get_save_data() -> Dictionary:
	return {}


func load_save_data(_data: Dictionary) -> void:
	pass
