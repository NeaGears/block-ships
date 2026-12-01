extends ColorRect

# Сюда мы перетащим луч прямо в редакторе
@export var build_ray: RayCast3D

func _process(_delta: float) -> void:
	if build_ray == null:
		return
		
	if build_ray.is_colliding():
		color = Color.GREEN
	else:
		color = Color.WHITE
