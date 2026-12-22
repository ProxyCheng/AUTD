class_name EnemyAttackTask
extends BTAction

# Report a breach before removing the attacker from the room.

func _enter():
	var entity := get_agent() as Enemy
	if entity and Level.current:
		entity.breach()

@warning_ignore("unused_parameter")
func _tick(in_delta: float) -> int:
	return BT.Status.SUCCESS
