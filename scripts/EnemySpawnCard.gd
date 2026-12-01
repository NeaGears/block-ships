class_name EnemySpawnCard
extends Resource

@export var enemy_name: String = "Космический паразит"
@export var scene: PackedScene
@export var cost: float = 15.0              # Стоимость в кредитах Режиссёра
@export var weight: float = 1.0             # Вес (шанс выбора среди доступных карточек)
@export var min_elapsed_time: float = 0.0   # С какой секунды игры начинает спавниться
@export var max_group_size: int = 3         # Макс. штук за один спавн (стая)
