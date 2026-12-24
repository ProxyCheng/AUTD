extends Node
class_name Map

var data: MapData = null
var cells: Dictionary = {}

signal cells_changed(axis: Dictionary[Vector2i, bool])

signal research_changed()

const BLUEPRINTS: Dictionary[String, String] = { # Building type to required technology.
	"crossbow": "crossbow",
	"cannon": "artillery",
	"tree_workshop": "production",
	"stone_mine": "production",
	"crafting_workshop": "production",
	"tool_workshop": "tools",
	"stockpile": "storage",
	"conveyor": "transport",
}

var _known: Array[String] = []
var _options: Array[String] = []
var _points: int = 0
var research_points: int:
	get:
		return _points

func configure_research(in_plan: LevelData):
	_known.assign(in_plan.starting_tech)
	_options.assign(in_plan.research_options)
	_points = 0
	research_changed.emit()

func has_blueprint(in_type: String) -> bool:
	if _known.is_empty() and _options.is_empty():
		return true
	return _known.has(BLUEPRINTS.get(in_type, ""))

func available_projects() -> Array[String]:
	var projects: Array[String] = []
	for tech: String in _options:
		if tech == "production" and not _known.has("artillery"):
			continue
		projects.append(tech)
	return projects

@warning_ignore("unused_parameter")
func award_research(in_wave: int, in_reward: int):
	if _points < _options.size():
		_points += 1
		research_changed.emit()

func research(in_tech: String) -> bool:
	if _points <= 0 or not available_projects().has(in_tech):
		return false
	_points -= 1
	_options.erase(in_tech)
	_known.append(in_tech)
	research_changed.emit()
	return true

func load_data(in_data: MapData):
	data = in_data
	var changed_axis: Dictionary = {}
	for axis in cells.keys():
		changed_axis.set(axis, true)
	for cell in get_children():
		remove_child(cell)
		cell.queue_free()
	cells.clear()
	for i in range(data.size.x):
		for j in range(data.size.y):
			var axis: Vector2i = Vector2i(i, j)
			var cell: Cell = Cell.new()
			cell.name = "Cell_%d_%d" % [i, j]
			var cell_data: CellData = data.cells[j].cells[i]
			cell.axis = axis
			cell.land = Land.new()
			cell.land.load_data(cell_data.land, cell)
			cell.add_child(cell.land)
			cell.land.owner = cell.owner
			add_child(cell)
			cell.owner = owner
			cells.set(axis, cell)
			changed_axis.set(axis, true)
	for i in range(data.size.x):
		for j in range(data.size.y):
			var axis: Vector2i = Vector2i(i, j)
			var cell: Cell = get_cell(axis)
			var cell_data: CellData = data.cells[j].cells[i]
			if cell_data.building:
				_install_building(axis, cell_data.building, false)
	cells_changed.emit(changed_axis)

# Use the same four road exits as the terrain. Bake once per gate, never per tick.
func road_between(in_start: Vector2i, in_goal: Vector2i) -> Curve2D:
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(Vector2i.ZERO, data.size)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	grid.update()
	for cell: Cell in cells.values():
		if cell.land.type != "path" and cell.axis != in_start and cell.axis != in_goal:
			grid.set_point_solid(cell.axis)
	var route := grid.get_id_path(in_start, in_goal)
	if route.size() < 2:
		return null
	var road := Curve2D.new()
	road.bake_interval = 0.04
	road.add_point(Vector2(in_start))
	# Each turn spans a half-tile radius. Cubic handles approximate a quarter circle.
	var handle := 0.5 * (4.0 / 3.0) * tan(PI / 8.0)
	for i: int in range(1, route.size() - 1):
		var incoming := Vector2(route[i] - route[i - 1])
		var outgoing := Vector2(route[i + 1] - route[i])
		if incoming == outgoing:
			continue
		var entry := Vector2(route[i]) - incoming * 0.5
		var exit := Vector2(route[i]) + outgoing * 0.5
		if road.get_point_position(road.point_count - 1) != entry:
			road.add_point(entry)
		road.set_point_out(road.point_count - 1, incoming * handle)
		road.add_point(exit, -outgoing * handle)
	road.add_point(Vector2(in_goal))
	return road

func get_cell(in_axis: Vector2i) -> Cell:
	return cells.get(in_axis)

func tick(in_delta: float):
	for cell: Cell in cells.values():
		cell.tick(in_delta)

func can_place_building(in_axis: Vector2i, in_building_data: BuildingData) -> bool:
	if not in_building_data or not has_blueprint(in_building_data.type):
		return false
	var cell: Cell = get_cell(in_axis)
	if not cell:
		return false
	if cell.building:
		return false
	if cell.land.type == "path" and in_building_data.type != "conveyor":
		return false
	return true

func place_building(in_axis: Vector2i, in_building_data: BuildingData, in_emit_signal: bool = true) -> Building:
	if not can_place_building(in_axis, in_building_data):
		return null
	return _install_building(in_axis, in_building_data, in_emit_signal)

func start_construction(in_axis: Vector2i, in_data: BuildingData) -> Building:
	if not can_place_building(in_axis, in_data) or not ConstructionSite.COSTS.has(in_data.type):
		return null
	return _install_building(in_axis, in_data, true, true)

func _install_building(in_axis: Vector2i, in_building_data: BuildingData, in_emit_signal: bool, in_construct: bool = false) -> Building:
	var cell: Cell = get_cell(in_axis)
	cell.building = Building.create(in_building_data.type)
	cell.building.load_data(in_building_data, cell)
	if in_construct:
		cell.building.begin_construction()
	cell.add_child(cell.building)
	cell.building.owner = cell.owner
	if in_emit_signal:
		cells_changed.emit({ in_axis: true })
	return cell.building

# 删除指定格的建筑:清引用 → 广播(驱动 frontend 回收 actor)→ 销毁节点
# (建筑/子类 _exit_tree 负责注销参与逻辑的 bag、取消 worker 请求)。无建筑则空操作。
func remove_building(in_axis: Vector2i):
	var cell: Cell = get_cell(in_axis)
	if not cell or not cell.building:
		return
	var building: Building = cell.building
	cell.building = null
	if building.construction:
		building.construction.finish(true)
		if building is Turret and is_instance_valid(MainBase.current):
			var ammo: Bag = building.input_bag
			Level.current.logistics.unregister_bag(ammo.id)
			ammo.move_to(MainBase.current.bag, ammo.item_type, ammo.count)
	cells_changed.emit({ in_axis: true })
	building.queue_free()
