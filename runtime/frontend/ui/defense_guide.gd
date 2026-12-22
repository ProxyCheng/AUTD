class_name DefenseGuide
extends Control

const GOLD: Color = Color("ffd479")
const SITES: Array[Vector2i] = [Vector2i(6, 3), Vector2i(5, 3), Vector2i(7, 3), Vector2i(3, 3)]

@onready var _panel_home: Vector2 = %panel.position
@onready var _mask: ShaderMaterial = %spotlight.material

var _actor: LevelActor = null
var _target: Control = null
var _cell: Cell = null
var _phase: float = 0.0
var _pause_delay: float = 0.0
var _resume_rate: float = 0.0
var _reinforce: bool = false
var _saw_enemy: bool = false
var _fired: bool = false

func bind(in_actor: LevelActor):
	_actor = in_actor
	var level := _actor.level
	_actor.mode_changed.connect(_on_mode_changed)
	_actor.get_node("%building").blueprint_changed.connect(_refresh)
	_actor.get_node("%battle_hud").speed_requested.connect(_on_speed_requested)
	level.room.entities_changed.connect(_on_entities_changed)
	level.map.cells_changed.connect(_on_cells_changed)
	level.gate.wave_changed.connect(_on_wave_changed)
	level.gate.battle_finished.connect(_on_battle_finished)
	%skip.pressed.connect(_dismiss)
	show()
	_refresh()

func _cannon_cell() -> Cell:
	for cell: Cell in _actor.level.map.cells.values():
		if cell.building is Cannon:
			return cell
	return null

func _on_mode_changed():
	# Entering the tray early should give the same breathing room as the prompt.
	if _actor.mode is BuildingMode:
		if not _cannon_cell() and _actor.speed > 0.0:
			_pause_for_building()
	elif _cannon_cell() or not _reinforce:
		_resume()
	_refresh()

func _pause_for_building():
	_pause_delay = 0.0
	_resume_rate = _actor.speed
	_actor.speed = 0.0

func _on_wave_changed():
	var gate := _actor.level.gate
	if gate.finished or _reinforce or is_queued_for_deletion():
		return
	_reinforce = true
	if not _cannon_cell() and _actor.speed > 0.0:
		# Let the first impact and defeat effects play before freezing the field.
		_pause_delay = 0.8
	_refresh()

@warning_ignore("unused_parameter")
func _on_speed_requested(in_rate: float):
	# A manual speed selection supersedes the tutorial pause, even at zero.
	_pause_delay = 0.0
	_resume_rate = 0.0
	_refresh()

func _resume():
	_pause_delay = 0.0
	if _resume_rate > 0.0:
		_actor.speed = _resume_rate
		_resume_rate = 0.0

@warning_ignore("unused_parameter")
func _on_entities_changed(in_added: Array, in_removed: Array):
	for id: int in in_added:
		var entity: Entity = _actor.level.room.get_entity(id)
		if not _saw_enemy and entity is Enemy:
			_saw_enemy = true
			_refresh()
		if not _fired and entity is Cannonball:
			_fired = true
			_refresh()

@warning_ignore("unused_parameter")
func _on_cells_changed(in_cells: Dictionary):
	if _cannon_cell():
		_pause_delay = 0.0
		if _actor.mode is not BuildingMode:
			_resume()
	else:
		_fired = false
	_refresh()

@warning_ignore("unused_parameter")
func _on_battle_finished(in_won: bool):
	_dismiss()

func _dismiss():
	_resume()
	hide()
	queue_free()

func _step(in_title: String, in_body: String):
	%heading.text = in_title
	%body.text = in_body
	%status.text = "PAUSED FOR BUILDING" if _resume_rate > 0.0 else "FIELD GUIDE"
	%skip.text = "Done" if _fired else "Skip"

func _refresh():
	queue_redraw()
	%spotlight.hide()
	%panel.position = _panel_home
	_target = null
	_cell = null
	var gate := _actor.level.gate
	var mode := _actor.mode
	var cannon := _cannon_cell()
	if mode is InspectMode:
		_step("Inspect your defenses", "Check supplies here. Tap empty ground to return to the battle.")
	elif cannon and mode is BuildingMode:
		_target = _actor.get_node("%back_button")
		_step("4 / 4   Cannon built", "Select Back to leave build mode and watch your crew load the cannon.")
	elif cannon and _fired:
		_step("Cannon online!", "Each shot hits a group. Select a tower to check its ammo.")
	elif cannon:
		_cell = cannon
		if _actor.speed == 0.0:
			_target = _actor.get_node("%battle_hud").get_node("%normal")
			_cell = null
			_step("4 / 4   Start the crew", "Choose normal speed to let workers deliver cannonballs.")
		else:
			_step("4 / 4   Watch the cannon", "Workers deliver cannonballs. The cannon fires when enemies come into range.")
	elif mode is BuildingMode:
		if not mode.building_data or mode.building_data.type != "cannon":
			_target = _actor.get_node("%card_cannon")
			_step("3 / 4   Choose Cannon", "Select Cannon in the build menu. Its blasts hit several enemies at once.")
			return
		for site: Vector2i in SITES:
			if _actor.level.map.can_place_building(site, mode.building_data):
				_cell = _actor.level.map.get_cell(site)
				break
		var action := "Tap the gold marker" if _cell else "Tap an open tile near the road"
		_step("3 / 4   Place the cannon", "%s. Red tiles are blocked." % action)
	elif _reinforce or not _actor.level.map.get_cell(Vector2i(4, 3)).building:
		_target = _actor.get_node("%build_button")
		_step("2 / 4   Reinforce the road", "Select Build to add a cannon beside the road.")
	elif _saw_enemy:
		_cell = _actor.level.map.get_cell(Vector2i(4, 3))
		_step("1 / 4   Watch the crossbow", "Workers bring arrows. The tower aims and fires on its own.")
	else:
		_cell = _actor.level.map.get_cell(Vector2i(8, 4))
		_step("1 / 4   Guard the castle", "Survive %d waves. Each enemy that reaches the castle costs one life." % gate.wave_count)

func _process(in_delta: float):
	if _pause_delay > 0.0:
		_pause_delay -= in_delta
		if _pause_delay <= 0.0 and _actor.speed > 0.0:
			_pause_for_building()
			_refresh()
	if visible and (_target or _cell):
		_phase += in_delta * 4.0
		_update_focus()
		queue_redraw()

func _update_focus():
	var bounds := Rect2()
	var radius := 14.0
	if _target and _target.is_visible_in_tree():
		bounds = _target.get_global_rect().grow(5.0)
	elif _cell and not _cell.building and _actor.mode is BuildingMode:
		var camera := _actor.get_camera()
		var center := Vector3(_cell.axis.x, 0.0, _cell.axis.y)
		var point := camera.unproject_position(center)
		# Enclose the projected tile at any zoom or camera yaw.
		radius = maxf(30.0, point.distance_to(camera.unproject_position(center + camera.global_basis.x * 0.75)) + 5.0)
		bounds = Rect2(point, Vector2.ZERO).grow(radius)
	var focus := _actor.speed == 0.0 and bounds.has_area() and get_rect().has_point(bounds.get_center())
	%spotlight.visible = focus
	if not focus:
		%panel.position = _panel_home
		return
	_mask.set_shader_parameter(&"canvas_size", size)
	_mask.set_shader_parameter(&"center", bounds.get_center())
	_mask.set_shader_parameter(&"half_size", bounds.size * 0.5)
	_mask.set_shader_parameter(&"radius", radius)
	_mask.set_shader_parameter(&"pulse", 0.5 + 0.5 * sin(_phase))
	var panel_size: Vector2 = %panel.size
	var x := clampf(bounds.get_center().x - panel_size.x * 0.5, 12.0, size.x - panel_size.x - 12.0)
	var y := bounds.position.y - panel_size.y - 42.0
	if y < 12.0:
		y = bounds.end.y + 42.0
	%panel.position = Vector2(x, y).round()

func _draw():
	var bounce := 3.0 * sin(_phase)
	var tip := Vector2.ZERO
	if _target:
		var bounds := _target.get_global_rect().grow(3.0)
		if not %spotlight.visible:
			draw_rect(bounds, GOLD, false, 2.0)
		tip = Vector2(bounds.get_center().x, bounds.position.y - 5.0)
		if _target is BuildingCard and not %spotlight.visible:
			tip = bounds.position + Vector2(bounds.size.x - 15.0, 27.0)
		if tip.y < 32.0:
			return
	elif _cell:
		var axis := _cell.axis
		var camera := _actor.get_camera()
		var center := Vector3(axis.x, 0.0, axis.y)
		if not _cell.building:
			var corners := PackedVector2Array()
			for offset: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				corners.append(camera.unproject_position(center + Vector3(offset.x, 0, offset.y) * 0.45))
			corners.append(corners[0])
			draw_colored_polygon(corners, Color(GOLD, 0.28))
			draw_polyline(corners, GOLD, 3.0, true)
		else:
			center.y = 1.25
		tip = camera.unproject_position(center)
	else:
		return
	tip.y += bounce - 4.0
	for i: int in 2:
		var arrow := PackedVector2Array([tip + Vector2(-9, -8), tip, tip + Vector2(9, -8)])
		draw_polyline(arrow, Color("342622"), 7.0, true)
		draw_polyline(arrow, GOLD, 4.0, true)
		tip.y -= 9.0
