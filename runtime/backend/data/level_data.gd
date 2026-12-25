@tool
class_name LevelData
extends Resource

@export
var map: MapData

# Empty waves retain the open-ended sandbox. Finite maps have one gate.
@export var wave_sizes: Array[int] = []
@export var wave_intervals: Array[float] = []
@export var wave_health: Array[float] = []
# Repeating spawn order per wave. An empty row keeps the original slime wave.
@export var wave_rosters: Array[PackedStringArray] = []
@export var enemy_speed: float = 0.2
@export var opening_delay: float = 6.0
@export var wave_break: float = 10.0
@export var base_lives: int = 3
@export var cannonball_reward: int = 0
@export_range(0, 100, 1, "or_greater") var building_kit_reward: int = 0

# Empty plans keep editor and sandbox maps unrestricted.
@export var starting_tech: Array[String] = []
@export var research_options: Array[String] = []
