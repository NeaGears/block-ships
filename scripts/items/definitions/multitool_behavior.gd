class_name MultitoolBehavior
extends ItemBehavior

func can_use(_user: Node) -> bool:
	return true

func use(_user: Node, _target: Node = null) -> bool:
	# Здесь позже подключим действия мультитула.
	return true
