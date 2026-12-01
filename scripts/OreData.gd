class_name OreData
extends Resource

@export var block_name: String = ""                 # Имя переменной в Items_db (например, "IRON", "COOPER", "TITANIUM")
@export_range(0.01, 1.0) var density: float = 0.15  # Базовая плотность жилы
@export var noise_frequency: float = 0.12           # Размер жил (меньше = крупнее жилы)
@export var depth_bonus_weight: float = 0.25        # Насколько чаще встречается в центре астероида

@export_group("Прогрессия по глубине космоса")
@export var min_distance: float = 0.0               # Минимальная дистанция от старта (0,0,0), ближе которой руда не спавнится
@export var optimal_distance: float = 600.0         # Дистанция, на которой шанс спавна руды достигает пика
@export var distance_density_mult: float = 2.0      # Множитель плотности при достижении optimal_distance

@export_group("Геймплей (добыча и угроза)")
@export var mining_hardness: float = 2.0            # Прочность блока для мультитула / корабельного лазера
@export var threat_noise: float = 6.0               # Сколько очков угрозы начисляется в SpaceDirector при добыче
