extends Node
class_name Level

var map: Map
var room: Room
var labor_manager: LaborManager
var logistics: Logistics
var gate: EnemySpawner = null
const WAVE_STEP: float = 1.0 / 60.0
var _pending: float = 0.0

static var current: Level = null

func _init():
	map = Map.new()
	map.name = "Map"
	add_child(map)
	room = Room.new()
	room.name = "Room"
	add_child(room)
	logistics = Logistics.new()
	logistics.name = "Logistics"
	add_child(logistics)
	labor_manager = LaborManager.new()
	labor_manager.name = "LaborManager"
	add_child(labor_manager)

func _ready():
	map.owner = owner
	room.owner = owner
	logistics.owner = owner
	labor_manager.owner = owner

func load_data(in_data: LevelData):
	map.configure_research(in_data)
	map.load_data(in_data.map)
	if in_data.wave_sizes.is_empty():
		return
	for cell: Cell in map.cells.values():
		if cell.building is EnemySpawner:
			assert(not gate, "Finite levels need one gate")
			gate = cell.building
	assert(gate and MainBase.current, "Wave defense requires a gate and a base")
	gate.wave_cleared.connect(map.award_research)
	gate.start_waves(in_data)

func tick(in_delta: float):
	if not gate:
		_advance(in_delta)
		return
	# Keep worker handoffs and turret cycles independent of rendering and fast-forward.
	if gate.finished:
		return
	_pending += in_delta
	while _pending >= WAVE_STEP and not gate.finished:
		_pending -= WAVE_STEP
		_advance(WAVE_STEP)

func _advance(in_delta: float):
	map.tick(in_delta)
	room.tick(in_delta)
	logistics.tick(in_delta)
