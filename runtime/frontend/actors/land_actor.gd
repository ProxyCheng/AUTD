extends Node3D
class_name LandActor

const TERRAIN := preload("res://runtime/frontend/actors/terrain_mesh.gd")

var land: Land = null
var type: String = ""
var axis: Vector2i = Vector2i.ZERO

func bind(in_land: Land):
	land = in_land
	if not land:
		return
	type = land.type
	axis = land.axis
	position = Vector3(axis.x, 0, axis.y)

func refresh(in_map: Map, in_grid: bool):
	if not land:
		return
	var edges := 0
	var road := 0 if type == "path" else -1
	for i: int in TERRAIN.SIDES.size():
		var neighbor := in_map.get_cell(axis + TERRAIN.SIDES[i])
		if not neighbor:
			edges |= 1 << i
		elif road >= 0 and neighbor.land.type == "path":
			road |= 1 << i
	%displayer.mesh = TERRAIN.tile(axis, road, edges, is_instance_valid(land.cell.building))
	set_grid_visible(in_grid)

func set_grid_visible(in_visible: bool):
	%grid.visible = in_visible

func get_type_key() -> String:
	return "land_%s" % type
