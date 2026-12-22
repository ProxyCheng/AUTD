@tool
class_name LevelData
extends Resource

@export
var map: MapData

# Empty waves retain the open-ended sandbox. Finite maps have one gate.
@export var wave_sizes: Array[int] = []
@export var wave_intervals: Array[float] = []
@export var wave_health: Array[float] = []
@export var enemy_speed: float = 0.2
@export var opening_delay: float = 6.0
@export var wave_break: float = 10.0
@export var base_lives: int = 3
@export var cannonball_reward: int = 0
