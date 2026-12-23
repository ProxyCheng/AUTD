extends Node
class_name MapActor

@export var foam_material: ShaderMaterial = null

var _coast_size: Vector2i = Vector2i.ZERO
var _grid_visible: bool = false

var map: Map = null
var land_actors: Dictionary = {}
var land_actors_pool: Dictionary = {}
var building_actors: Dictionary = {}
var building_actors_pool: Dictionary = {}
var _pins: Dictionary[StringName, Building] = {} # Independent focus source to current building.

func bind(in_map: Map):
	if map and map.cells_changed.is_connected(_on_cells_changed):
		map.cells_changed.disconnect(_on_cells_changed)
	_pins.clear()
	for axis: Vector2i in building_actors.keys():
		_recycle_building_actor(axis)
	for axis: Vector2i in land_actors.keys():
		_recycle_land_actor(axis)
	%route_marks.mesh = null
	map = in_map
	if map:
		map.cells_changed.connect(_on_cells_changed)
		if map.data:
			_on_cells_changed(map.cells)

# Bake low chevrons into one mesh. The route stays aligned with the road
# through camera rotation, and towers and units can occlude the markings.
func _route_mesh(in_curve: Curve2D) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ink := StandardMaterial3D.new()
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ink.cull_mode = BaseMaterial3D.CULL_DISABLED
	ink.albedo_color = Color("a76536")
	surface.set_material(ink)
	var length := in_curve.get_baked_length()
	var count := maxi(2, roundi(length / 0.85))
	for i: int in range(1, count):
		var distance := length * i / count
		var point := in_curve.sample_baked(distance)
		var tangent := in_curve.sample_baked(distance + 0.02) - in_curve.sample_baked(distance - 0.02)
		var forward := Vector3(tangent.x, 0.0, tangent.y).normalized()
		var side := forward.cross(Vector3.UP)
		var tip := Vector3(point.x, 0.012, point.y) + forward * 0.09
		for sign_value: float in [-1.0, 1.0]:
			var wing := tip - forward * 0.12 + side * sign_value * 0.125
			var thickness := forward * 0.065
			for vertex: Vector3 in [tip, wing, tip - thickness, wing, wing - thickness, tip - thickness]:
				surface.add_vertex(vertex)
	return surface.commit()

func set_grid_visible(in_visible: bool):
	_grid_visible = in_visible
	if in_visible and not %route_marks.mesh and Level.current.gate and Level.current.gate.road:
		%route_marks.mesh = _route_mesh(Level.current.gate.road)
	%route_marks.visible = in_visible
	for actor: LandActor in land_actors.values():
		actor.set_grid_visible(in_visible)

func _on_selected_changed(in_target: Object):
	set_building_pin(&"selection", in_target as Building)

# Multiple sources can retain the same actor without sharing a release counter.
func set_building_pin(in_source: StringName, in_building: Building):
	var previous: Building = _pins.get(in_source)
	if not map:
		return
	if is_instance_valid(in_building):
		var cell := map.get_cell(in_building.axis)
		if not cell or cell.building != in_building:
			return
		if previous == in_building:
			return
		_pins[in_source] = in_building
	elif not _pins.erase(in_source):
		return
	if is_instance_valid(previous):
		_sync_building(previous.axis)
	if is_instance_valid(in_building):
		_sync_building(in_building.axis)

func pick_candidates() -> Array[Node3D]:
	var candidates: Array[Node3D] = []
	for actor: BuildingActor in building_actors.values():
		if actor.visible:
			candidates.append(actor)
	return candidates

func _ready():
	var camera := get_viewport().get_camera_3d() as CameraController
	camera.viewing_axis_changed.connect(_on_viewing_axis_changed)
	# 监听 LevelActor 的选中切换,驱动建筑 actor 高亮
	var la := get_parent() as LevelActor
	if la:
		la.selected_changed.connect(_on_selected_changed)

func _on_viewing_axis_changed(in_new_axis: Dictionary, in_old_axis: Dictionary):
	if not map:
		return
	for axis: Vector2i in in_old_axis.keys():
		_recycle_land_actor(axis)
		if building_actors.has(axis):
			_sync_building(axis)
	for axis: Vector2i in in_new_axis.keys():
		_place_land_actor(axis)
		_sync_building(axis)

func _on_cells_changed(in_axis: Dictionary):
	if map.data.size != _coast_size:
		_coast_size = map.data.size
		var half_extent := Vector2(_coast_size) * 0.5
		%gulls.set_extent(half_extent)
		%sea.position = Vector3(half_extent.x - 0.5, LandActor.TERRAIN.WATER_HEIGHT, half_extent.y - 0.5)
		%sea.set_instance_shader_parameter(&"half_extent", half_extent)
		%coast.mesh = LandActor.TERRAIN.coast(_coast_size, foam_material)
	var camera := get_viewport().get_camera_3d() as CameraController
	var neighbors: Dictionary[Vector2i, bool] = {} # Adjacent visible tiles needing a new edge mask.
	for axis: Vector2i in in_axis.keys():
		# A replacement at the same coordinates must not inherit the old pins.
		var cell := map.get_cell(axis)
		for source: StringName in _pins.keys():
			var pinned := _pins[source]
			if not is_instance_valid(pinned) or (pinned.axis == axis and (not cell or cell.building != pinned)):
				_pins.erase(source)
		_recycle_land_actor(axis)
		for side: Vector2i in LandActor.TERRAIN.SIDES:
			var adjacent: Vector2i = axis + side
			if not in_axis.has(adjacent) and land_actors.has(adjacent):
				neighbors[adjacent] = true
		if camera and camera.is_axis_visible(axis):
			_place_land_actor(axis)
		_sync_building(axis)
	for axis: Vector2i in neighbors:
		land_actors[axis].refresh(map, _grid_visible)

func _recycle_actor(in_axis: Vector2i, in_actors: Dictionary, in_actors_pool: Dictionary):
	var actor: Node3D = in_actors.get(in_axis)
	if not actor:
		return
	var type_key: String = actor.get_type_key()
	actor.hide()
	# Detach before a removed building is freed or a tile is reused.
	actor.bind(null)
	in_actors.erase(in_axis)
	in_actors_pool.get_or_add(type_key, []).append(actor)

func _place_actor(in_axis: Vector2i, in_entity: Node, in_actor_scene: PackedScene, in_actors: Dictionary, in_actors_pool: Dictionary):
	if not in_entity:
		return
	var type_key: String = in_entity.get_type_key()
	var actors_of_type_key: Array = in_actors_pool.get(type_key, [])
	var actor: Node3D = null
	if actors_of_type_key:
		actor = actors_of_type_key.pop_back()
	else:
		actor = in_actor_scene.instantiate()
		add_child(actor)
		actor.owner = owner
	actor.bind(in_entity)
	actor.show()
	in_actors.set(in_axis, actor)

func _recycle_land_actor(in_axis: Vector2i):
	_recycle_actor(in_axis, land_actors, land_actors_pool)

func _place_land_actor(in_axis: Vector2i):
	var cell := map.get_cell(in_axis)
	if not cell:
		return
	var land: Land = cell.get_land()
	var land_actor_scene: PackedScene = preload("res://runtime/frontend/actors/land_actor.tscn")
	_place_actor(in_axis, land, land_actor_scene, land_actors, land_actors_pool)
	var actor: LandActor = land_actors[in_axis]
	actor.refresh(map, _grid_visible)

func _recycle_building_actor(in_axis: Vector2i):
	_recycle_actor(in_axis, building_actors, building_actors_pool)

# Land follows the camera only. A retained building can outlive its land actor.
func _sync_building(in_axis: Vector2i):
	var cell := map.get_cell(in_axis)
	var building: Building = cell.building if cell else null
	var actor: BuildingActor = building_actors.get(in_axis)
	var needed := is_instance_valid(building) and (land_actors.has(in_axis) or _pins.values().has(building))
	if actor and (not needed or actor.building != building):
		_recycle_building_actor(in_axis)
		actor = null
	if not needed:
		return
	if not actor:
		var scene: PackedScene = preload("res://runtime/frontend/actors/building_actor.tscn")
		_place_actor(in_axis, building, scene, building_actors, building_actors_pool)
		actor = building_actors[in_axis]
	actor.set_selected(_pins.get(&"selection") == building)

func get_building_actor(in_building: Building) -> BuildingActor:
	if not is_instance_valid(in_building):
		return null
	var actor: BuildingActor = building_actors.get(in_building.axis)
	return actor if actor and actor.building == in_building else null
	
