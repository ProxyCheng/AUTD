@tool
extends Resource
class_name BuildingData

@export
var type: String = ""
@export
var direction: Vector2i = Vector2i.UP
# 调度优先级(1-9,默认 5):同一数值同时驱动本建筑的顶岗优先级与其需求仓的补货优先级
# ("重要建筑既优先派人、也优先补料"),由 Building.priority 可观察属性读写(§5.4)。
@export
var priority: int = 5
# Item type to initial quantity. Stockpiles accept one type, bases accept many.
@export
var initial_items: Dictionary[String, int] = {}
# A sealed stockpile has a belt outlet instead of a worker pickup point.
@export var conveyor_only: bool = false
# Initial crew spawned by a main base.
@export_range(0, 100, 1, "or_greater") var initial_workers: int = 20
