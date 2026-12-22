class_name FollowRoadTask
extends BTAction

func _enter():
	var enemy := get_agent() as Enemy
	if enemy:
		enemy.state = "walk"

func _tick(in_delta: float) -> int:
	var enemy := get_agent() as Enemy
	if not enemy or not enemy.road:
		return BT.Status.FAILURE
	var length := enemy.road.get_baked_length()
	enemy.travelled = minf(length, enemy.travelled + enemy.get_move_speed() * in_delta)
	var next := enemy.road.sample_baked(enemy.travelled)
	var movement := next - enemy.position
	if not movement.is_zero_approx():
		enemy.direction = movement.normalized()
		enemy.position = next
	return BT.Status.SUCCESS if enemy.travelled >= length else BT.Status.RUNNING
