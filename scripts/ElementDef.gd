class_name ElementDef
extends Resource

@export var id: StringName = &""
@export var display_name: String = ""
@export var symbol: String = ""               # Например: "Fe", "Si", "Cu"
@export var atomic_number: int = 0            # Например: 26 для Fe (если 0 — номер не рисуется)
@export var color: Color = Color.WHITE
@export var icon: Texture2D                 # Если задана своя картинка — возьмётся она
@export var mesh: Mesh

var runtime_id: int = -1
