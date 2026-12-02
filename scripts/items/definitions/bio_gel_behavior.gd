class_name BioGelBehavior
extends ItemBehavior

func can_use(_user: Node) -> bool:
	return item != null and item.amount > 0

func use(_user: Node, _target: Node = null) -> bool:
	if not can_use(_user):
		return false

	item.amount -= 1
	return true
