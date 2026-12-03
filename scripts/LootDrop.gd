class_name LootDrop
extends Area3D

@export var item_id: StringName = Items_db.BIO_GEL_ID
@export var amount: int = 1
@export var magnet_radius: float = 4.0
@export var magnet_speed: float = 10.0
@export var lifetime: float = 120.0 # Исчезнет через 2 минуты, чтобы не засорять космос

var velocity: Vector3 = Vector3.ZERO
var _visual_mesh: MeshInstance3D
var _spin_phase: float = 0.0

func _ready() -> void:
	collision_layer = 0
	collision_mask = 1
	monitoring = true
	body_entered.connect(_on_body_entered)

	# Создаём коллизию подбора
	var col := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.6
	col.shape = sphere
	add_child(col)

	# Процедурный светящийся кристалл / капсула лута
	_visual_mesh = MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = Vector3(0.32, 0.45, 0.32)
	_visual_mesh.mesh = prism

	var mat := StandardMaterial3D.new()
	var item_color := Color(0.9, 0.25, 0.6)
	mat.albedo_color = item_color
	mat.emission_enabled = true
	mat.emission = item_color
	mat.emission_energy_multiplier = 2.0
	_visual_mesh.material_override = mat
	add_child(_visual_mesh)

	get_tree().create_timer(lifetime).timeout.connect(queue_free)

func _physics_process(delta: float) -> void:
	_spin_phase += delta * 2.5
	if _visual_mesh != null:
		_visual_mesh.rotation.y = _spin_phase
		_visual_mesh.rotation.x = sin(_spin_phase * 0.7) * 0.3

	# Плавное торможение в космосе
	velocity = velocity.lerp(Vector3.ZERO, 1.5 * delta)
	global_position += velocity * delta

	# Магнитное притяжение к ближайшему игроку в скафандре
	for p: Node3D in get_tree().get_nodes_in_group("player"):
		if is_instance_valid(p) and p.visible:
			var to_player: Vector3 = (p.global_position + Vector3(0, 0.8, 0)) - global_position
			var dist := to_player.length()
			if dist < magnet_radius and dist > 0.01:
				global_position += (to_player / dist) * magnet_speed * delta
				EMSound.notify_grav_pull() # <-- Включаем гул Солнца, пока кристалл летит в гравилуче!
			if dist < 1.1:
				_collect()
				return

func _on_body_entered(body: Node) -> void:
	if body.is_in_group("player") and body.visible:
		_collect()

func _collect() -> void:
	EMSound.play_loot_pickup()
	# Ищем узел инвентаря (CanvasLayer с методом add_item)
	var inv := get_tree().current_scene.find_child("Inventory*", true, false)
	if inv == null:
		# Запасной поиск по группе или среди всех узлов с add_item
		for node in get_tree().current_scene.get_children():
			if node.has_method("add_item"):
				inv = node
				break

	if inv != null and inv.has_method("add_item"):
		inv.add_item(item_id, amount)

	queue_free()
