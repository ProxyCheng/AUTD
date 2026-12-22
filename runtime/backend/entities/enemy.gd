class_name Enemy
extends Creature

signal resolved(defeated: bool)

func die():
	if not is_alive():
		return
	super.die()
	resolved.emit(true)

func breach():
	if not is_alive():
		return
	resolved.emit(false)
	Level.current.room.remove_entity(id)

const BEHAVIOR_TREE_PATH: String = "res://runtime/backend/entities/ai/enemy_siege.tres"

# Immutable after assignment. A gate shares one curve across all of its enemies.
var road: Curve2D = null
var travelled: float = 0.0

func distance_to_goal(in_fallback: Vector2) -> float:
	if road:
		return maxf(0.0, road.get_baked_length() - travelled)
	return position.distance_to(in_fallback)

func create_tree() -> BehaviorTree:
	# Sandbox spawns without a connected road retain the direct approach.
	if not road:
		road = Curve2D.new()
		road.add_point(position)
		road.add_point(Vector2(MainBase.current.axis) if MainBase.current else Vector2.ZERO)
	return load(BEHAVIOR_TREE_PATH)
