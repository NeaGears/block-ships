class_name BlockDef
extends Resource

@export var id: StringName = &""             # Уникальный строковый ID: &"hull", &"engine", &"airlock"
@export var display_name: String = ""        # Имя для UI / подсказок
@export var mass: float = 10.0               # Масса блока
@export var max_hp: float = 100.0            # Прочность блока
@export var is_solid: bool = true            # Скрывает ли соседние грани (false для Window/Wire)
@export var behavior: BlockBehavior = null   # Модуль поведения (если блок интерактивный)
@export var is_buildable: bool = true            # Признак можно ли поставить
# Заполняются автоматически при загрузке игры из MeshLibrary и сцены:
var mesh_lib_index: int = -1
var mesh: Mesh = null

# Добавить в BlockDef.gd:
@export var decomposition: Dictionary = {}   # Например: { &"fe": 4, &"soil": 1 }
@export var decompose_time: float = 2.0      # Сколько секунд экстрактор разбирает 1 такой блок
