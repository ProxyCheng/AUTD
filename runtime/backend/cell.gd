extends Node
class_name Cell

var axis: Vector2i
var land: Land = null
var building: Building = null

func get_land() -> Land:
	return land

func get_building() -> Building:
	return building

func tick(in_delta: float):
	if building and building.construction:
		building.advance_construction(in_delta)
	elif building:
		building.tick(in_delta)
