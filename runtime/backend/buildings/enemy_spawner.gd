extends Building
class_name EnemySpawner

var spawn_span: float = 5
var spawn_timer: float = 0

signal countdown_changed()

var seconds_to_spawn: int:
	get:
		return ceili(spawn_span - spawn_timer)

func tick(in_delta: float):
	super.tick(in_delta)
	var previous := seconds_to_spawn
	spawn_timer += in_delta
	while spawn_timer >= spawn_span:
		spawn_timer -= spawn_span
		var enemy: Entity = Entity.create("slime")
		enemy.position = Vector2(axis.x, axis.y)
		Level.current.room.add_entity(enemy)
		enemy.tick(spawn_timer)
	if seconds_to_spawn != previous:
		countdown_changed.emit()
