class_name ItemDef
extends Resource

@export var id: StringName
@export var display_name: String
@export_multiline var description: String

@export_group("Visuals")
@export var icon: Texture2D
@export var mesh: Mesh

@export_group("Inventory")
@export var max_stack: int = 999
@export var is_buildable: bool = false
@export var is_consumable: bool = false

@export_group("Behavior")
@export var behavior_script: Script
@export var mesh_generator_script: Script
@export var is_usable: bool = false
