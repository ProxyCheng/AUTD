class_name DefenseGuide
extends Control

enum Lesson { Construction, Ammo, Speed, Defense, Crew, Tools, Belt }

const PRESSURE_POINT: float = 0.47
const MIN_GROUP: int = 3
const GOLD: Color = Color("ffd479")
const ORDER: Array[String] = ["crossbow", "cannon"]
const SITES: Array[Vector2i] = [Vector2i(4, 3), Vector2i(6, 3)]
const SUPPLY_ORDER: Array[String] = ["crossbow", "cannon", "tree_workshop", "stone_mine", "crafting_workshop"]
const QUARRY_SITES: Array[Vector2i] = [Vector2i(5, 4), Vector2i(6, 5), Vector2i(7, 8), Vector2i(7, 7), Vector2i(6, 7)]
const PASS_SITES: Array[Vector2i] = [Vector2i(6, 3), Vector2i(6, 5), Vector2i(7, 8), Vector2i(7, 7), Vector2i(8, 6)]
const INSTRUCTIONS: Dictionary[String, String] = { # Building type to placement lesson.
	"crossbow": "Place a crossbow by the bend to stop the leaders.",
	"cannon": "Place the cannon where it can hit a group.",
	"tree_workshop": "A sawmill supplies logs. Workers collect them automatically.",
	"stone_mine": "Build a mine nearby. Both ammo recipes need stone.",
	"crafting_workshop": "Build a workshop between the gatherers and towers to shorten deliveries.",
	"tool_workshop": "Build a tool shop. One log and one stone make one tool.",
}
const TITLES: Array[String] = ["1 / 2   Crossbow", "2 / 2   Cannon"]
const BRIEFINGS: Array[String] = [
	"The storm took our bridge. Hold the road for three waves until the ferry returns. Select Build.",
	"The crossbow hits one at a time. Select Build and use a cannon to blast the group."
]

@onready var _panel_home: Vector2 = %panel.position
@onready var _mask: ShaderMaterial = %spotlight.material

var _actor: LevelActor = null
var _map_actor: MapActor = null
var _lessons: Array[Lesson] = []
var _explained_ammo: bool = false
var _tutorial_tower: Building = null
var _end_target: Label = null
var _target: Control = null
var _cell: Cell = null
var _phase: float = 0.0
var _pause_delay: float = 0.0
var _resume_rate: float = 0.0
var _unlocked: int = 1
var _cannon: Cannon = null
var _best_blast: int = 0
var _reviewed: bool = false
var _fired: bool = false
var _stage: int = 0
var _topic: String = ""
var _crew_read: bool = false
var _orders_done: bool = false
var _magazine: Stockpile = null
var _feed_direction: Vector2i = Vector2i.ZERO
var _magazine_read: bool = false

func bind(in_actor: LevelActor, in_stage: int = 0):
	_actor = in_actor
	_stage = in_stage
	_map_actor = in_actor.get_node("%map")
	var level := _actor.level
	_actor.mode_changed.connect(_on_mode_changed)
	_actor.get_node("%building").blueprint_changed.connect(_refresh)
	_actor.get_node("%battle_hud").speed_requested.connect(_on_speed_requested)
	level.map.cells_changed.connect(_on_cells_changed)
	level.gate.battle_finished.connect(_on_battle_finished)
	_actor.get_node("%battle_hud").readings_changed.connect(_on_readings_changed)
	%advance.pressed.connect(_on_advance_pressed)
	%skip.pressed.connect(_dismiss)
	if _stage > 0:
		_actor.get_node("%battle_hud").briefing_closed.connect(_on_briefing_closed)
		return
	level.room.entities_changed.connect(_on_entities_changed)
	level.map.research_changed.connect(_refresh)
	_actor.get_node("%battle_hud").set_guiding(true)
	level.gate.wave_changed.connect(_on_wave_changed)
	show()
	_pause_for_building()
	_refresh()

func _notification(in_what: int):
	if in_what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready() and is_instance_valid(_actor):
		_refresh()

func _find(in_type: String) -> Cell:
	for cell: Cell in _actor.level.map.cells.values():
		if cell.building and cell.building.type == in_type:
			return cell
	return null

func _next_build() -> int:
	for i: int in _unlocked:
		if not _find(ORDER[i]):
			return i
	return -1

func _on_mode_changed():
	if _stage > 0:
		_refresh()
		return
	_lessons.clear()
	if _actor.mode is BuildingMode:
		if _next_build() >= 0:
			_pause_for_building()
	elif _actor.mode is RoamingMode and _next_build() < 0:
		if _unlocked == 1 and not _explained_ammo and _resume_rate > 0.0:
			_explained_ammo = true
			_tutorial_tower = _find("crossbow").building
			_lessons.assign([Lesson.Construction, Lesson.Ammo, Lesson.Speed])
		else:
			_resume()
	_refresh()

func _pause_for_building():
	_pause_delay = 0.0
	if _actor.speed > 0.0:
		_resume_rate = _actor.speed
		_actor.speed = 0.0

func _on_wave_changed():
	var gate := _actor.level.gate
	if gate.finished or is_queued_for_deletion():
		return
	if gate.wave == 2 and not _reviewed:
		_reviewed = true
		# Let the last impact play before reviewing the first wave.
		if _actor.speed > 0.0 and _actor.mode is RoamingMode:
			_pause_delay = 0.8
	_refresh()

func _on_enemy_progress(in_enemy: Enemy):
	if _unlocked != 1 or not in_enemy.is_alive() or is_queued_for_deletion():
		return
	var gate := _actor.level.gate
	if gate.wave != 2 or gate.finished or not gate.road:
		return
	var fraction := in_enemy.travelled / gate.road.get_baked_length()
	# A small surviving group gets a later warning, still before the castle.
	if fraction < PRESSURE_POINT or (gate.enemies_on_road < MIN_GROUP and fraction < 0.62):
		return
	_unlocked = 2
	_pause_for_building()
	_refresh()

func _on_blast_resolved(in_hits: int):
	if in_hits <= _best_blast:
		return
	_best_blast = in_hits
	_refresh()

func _on_speed_requested(in_rate: float):
	if _stage > 0:
		if in_rate > 0.0 and visible:
			_resume_rate = 0.0
			_finish_topic()
		return
	if in_rate > 0.0:
		_lessons.clear()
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
		if entity is Enemy and _actor.level.gate.wave == 2 and _unlocked == 1:
			entity.position_changed.connect(_on_enemy_progress.bind(entity))
		elif entity is Cannonball and _actor.level.gate.wave == 2:
			entity.blast_resolved.connect(_on_blast_resolved, CONNECT_ONE_SHOT)
			_fired = true
			_refresh()

@warning_ignore("unused_parameter")
func _on_cells_changed(in_cells: Dictionary):
	if _stage > 0:
		_refresh()
		return
	var cell := _find("cannon")
	_cannon = cell.building as Cannon if cell else null
	if not _cannon:
		_fired = false
		_best_blast = 0
	_refresh()

@warning_ignore("unused_parameter")
func _on_battle_finished(in_won: bool):
	_dismiss()

func _dismiss():
	if _actor.mode is BuildingMode:
		_actor.mode.placement_filter = Callable()
	_actor.get_node("%battle_hud").set_guiding(false)
	_lessons.clear()
	_resume()
	hide()
	queue_free()
	_release_focus()

func _exit_tree():
	_release_focus()

func _release_focus():
	if is_instance_valid(_map_actor) and _map_actor.is_inside_tree():
		_map_actor.set_building_pin(&"tutorial", null)

func _step(in_title: String, in_body: String):
	%heading.text = in_title
	%body.text = in_body
	%status.text = "PAUSED" if _actor.speed == 0.0 else "FERRY WATCH"
	%skip.text = "Done" if _unlocked == ORDER.size() and _next_build() < 0 and _best_blast > 1 and _actor.mode is RoamingMode else "Skip"

func _on_readings_changed():
	if not _lessons.is_empty():
		_show_lesson()

func _on_advance_pressed():
	if _lessons.is_empty():
		return
	_lessons.pop_front()
	if _stage > 0:
		if _topic == "transport":
			_magazine_read = true
			_refresh()
		elif _topic == "opening":
			_crew_read = true
			_refresh()
		else:
			_finish_topic()
		return
	if _lessons.is_empty() and _next_build() < 0:
		_resume()
	_refresh()

func _show_lesson():
	var hud: BattleHud = _actor.get_node("%battle_hud")
	if _stage == 0:
		hud.set_guiding(true)
	var gate := _actor.level.gate
	%advance.show()
	match _lessons.front():
		Lesson.Crew:
			_target = hud.get_node("%watch")
			_step("Assign the crew", tr("Helmets: %s assigned / total. Workers deliver supplies and operate buildings. A yellow ! means a building needs a worker.") % hud.get_node("%workers").text)
		Lesson.Tools:
			_target = hud.get_node("%axe_icon")
			_end_target = hud.get_node("%pickaxe")
			_step("Tools in storage", "Workers fetch tools automatically. Axes double chopping speed and picks double mining speed. Watch for a sparkling progress bar. Worn tools need replacing.")
		Lesson.Belt:
			_cell = _actor.level.map.get_cell(_magazine.axis)
			_step("Frontline magazine", tr("%d shells are sealed inside. Workers cannot take them. Connect a belt to feed a second cannon before the next wave.") % _magazine.stored_count)
		Lesson.Construction:
			_target = hud.get_node("%kit_icon")
			_end_target = hud.get_node("%building_kit")
			_step("Building the crossbow", tr("The crossbow costs %d kits. Workers haul them, then 1 to %d workers build it. They return to other jobs when done. More kits arrive between waves.") % [ConstructionSite.COSTS["crossbow"].x, ConstructionSite.POSTS.size()])
		Lesson.Ammo:
			_target = hud.get_node("%arrow_icon")
			_end_target = hud.get_node("%cannonball")
			_step("Ammo in storage", tr("Stock: %s arrows, %s shells. Workers can deliver ammo early. The tower needs an operator after construction to load and fire.") % [hud.get_node("%arrow").text, _end_target.text])
		Lesson.Speed:
			_target = hud.get_node("%clock")
			_step("Control time", "Pause to build or inspect. 1x runs at normal speed. 2x and 3x speed up workers and enemies alike.")
		Lesson.Defense:
			_target = hud.get_node("%defense")
			_step("Read the battle", tr("Wave %d of %d. Lives: %d. Kills: %d. The bar counts enemies defeated or past your towers this wave. Each breach costs one life.") % [gate.wave, gate.wave_count, gate.lives, gate.kills])
	%status.text = "HUD GUIDE"
	%skip.text = "Skip guide"

func _target_bounds() -> Rect2:
	var bounds := _target.get_global_rect()
	if _end_target:
		bounds = bounds.merge(_end_target.get_global_rect())
	return bounds

func _refresh():
	if is_queued_for_deletion() or (_stage > 0 and _topic.is_empty()):
		return
	var previous := _cell
	_refresh_step()
	if _cell and previous != _cell and _actor.speed == 0.0:
		var bottom := size.y
		if _actor.mode is BuildingMode:
			bottom = _actor.get_node("%tray").get_global_rect().position.y
		var safe := Rect2(0, 80, size.x, bottom - 80).grow(-54.0)
		if safe.has_area():
			_actor.get_camera().reveal_tile(_cell.axis, safe)
	var focus: Building = _cell.building if _cell else null
	if not _lessons.is_empty() and _lessons.front() in [Lesson.Construction, Lesson.Ammo] and is_instance_valid(_tutorial_tower):
		focus = _tutorial_tower
	_map_actor.set_building_pin(&"tutorial", focus)

func _refresh_step():
	queue_redraw()
	%spotlight.hide()
	%panel.position = _panel_home
	_target = null
	_end_target = null
	_cell = null
	%advance.hide()
	if _stage > 0:
		_refresh_island()
		return
	if not _lessons.is_empty():
		_show_lesson()
		return
	var mode := _actor.mode
	var next := _next_build()
	var inspector: Control = _actor.get_node("%InspectorPanel")
	if mode is InspectMode:
		_target = inspector.get_node("%CloseButton")
		_step("Return to the road", "Close the panel to continue.")
	elif next >= 0:
		_guide_build(next)
	elif mode is BuildingMode:
		_target = _actor.get_node("%back_button")
		_step("Ready for duty", "Select Back to leave build mode.")
	elif _actor.speed == 0.0:
		_target = _actor.get_node("%battle_hud").get_node("%normal")
		_step("Start the crew", "Choose normal speed to let workers deliver supplies.")
	elif _actor.level.gate.wave == 3:
		_step("A sail on the horizon", "The ferry is in sight! Hold the road through the last wave.")
	elif _unlocked == 1 and _actor.level.gate.wave == 2:
		_step("Watch the bend", "The slimes are closing ranks. Watch how many pass the bend while the crossbow reloads.")
	elif _unlocked == 2 and _best_blast > 1:
		_step("The line held!", tr("One cannonball hit %d enemies! Your crew will reload it automatically.") % _best_blast)
	elif _unlocked == 2:
		_cell = _find("cannon")
		_step("Cannon online!" if _fired else "Watch the cannon", "The crew reloads between blasts. Each shot can hit several enemies.")
	else:
		_cell = _find("crossbow")
		_step("Guard the castle", "Workers deliver arrows. Each enemy that slips through costs one life.")

func _on_briefing_closed(in_topic: String):
	if is_queued_for_deletion() or in_topic not in ["opening", "tools", "transport"]:
		return
	_topic = in_topic
	_pause_for_building()
	show()
	_refresh()

func _finish_topic():
	_topic = ""
	_lessons.clear()
	_target = null
	_cell = null
	if _actor.mode is BuildingMode:
		_actor.mode.placement_filter = Callable()
	_release_focus()
	hide()
	_resume()

func _refresh_island():
	var mode := _actor.mode as BuildingMode
	var inspector: Control = _actor.get_node("%InspectorPanel")
	_lessons.clear()
	if _actor.mode is InspectMode:
		if _topic == "opening" and is_instance_valid(_cannon) and _actor.selected_target == _cannon and not _orders_done:
			if _stage == 1 and _cannon.priority < 9:
				_target = inspector.get_node("%Priority").get_node("%PriorityOption")
				_step("Assign the crew", "Set building priority to 9. When jobs compete, free workers take higher priorities first.")
				return
			if _stage == 2 and _cannon.target_preference != AttackBuilding.TARGET_PREF_STRONGEST:
				_target = inspector.get_node("%AttackPreference").get_node("%PreferenceOption")
				_step("Split the targets", "Choose Strongest to hit the enemy with the most health. The crossbow can finish the leaders.")
				return
			_orders_done = true
		_target = inspector.get_node("%CloseButton")
		_step("Orders issued" if _orders_done else "Return to the road", "Close the panel to continue.")
		return
	if _topic == "transport":
		_guide_feed(mode)
		return
	if _topic == "tools":
		if not _find("tool_workshop"):
			_guide_site("tool_workshop", Vector2i(8, 6))
			return
	else:
		var plan := SUPPLY_ORDER
		var sites := QUARRY_SITES if _stage == 1 else PASS_SITES
		for i: int in plan.size():
			if not _find(plan[i]):
				_guide_site(plan[i], sites[i])
				return
	if mode:
		_target = _actor.get_node("%back_button")
		_step("Ready for duty", "Select Back to leave build mode.")
		return
	if _topic == "tools":
		_lessons.assign([Lesson.Tools])
		_show_lesson()
		return
	if _stage == 1 and not _crew_read:
		_lessons.assign([Lesson.Crew])
		_show_lesson()
		return
	_cell = _find("cannon")
	_cannon = _cell.building
	var changed := _cannon.priority_changed if _stage == 1 else _cannon.target_preference_changed
	var configured := _cannon.priority == 9 if _stage == 1 else _cannon.target_preference == AttackBuilding.TARGET_PREF_STRONGEST
	if _orders_done or configured:
		_finish_topic()
		return
	if not changed.is_connected(_refresh):
		changed.connect(_refresh)
	if _stage == 1:
		_step("Assign the crew", "Select the cannon to give it first call on workers and deliveries.")
	else:
		_step("Split the targets", "Select the cannon to change which enemy it attacks first.")

func _guide_feed(in_mode: BuildingMode):
	var map := _actor.level.map
	if not is_instance_valid(_magazine):
		for cell: Cell in map.cells.values():
			if cell.building is Stockpile and cell.building.conveyor_only:
				_magazine = cell.building
				break
	if not is_instance_valid(_magazine) or _magazine.stored_count == 0:
		_finish_topic()
		return
	if not _magazine_read:
		_lessons.assign([Lesson.Belt])
		_show_lesson()
		return
	# Prefer an existing line, then a cannon with an empty gap, then a new pair.
	var best := 0
	for facing: Vector2i in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
		var gap := map.get_cell(_magazine.axis + facing)
		var end := map.get_cell(_magazine.axis + facing * 2)
		if not gap or not end or gap.land.type == "path" or end.land.type == "path":
			continue
		if gap.building and (gap.building is not Conveyor or gap.building.direction != facing):
			continue
		if end.building and end.building is not Cannon:
			continue
		var score := 1 + int(end.building is Cannon) * 2 + int(gap.building is Conveyor)
		if score > best:
			best = score
			_feed_direction = facing
	if best == 0:
		_step("Frontline magazine", "Clear two tiles in a straight line from the magazine or skip the guide.")
		return
	var outlet := _magazine.axis + _feed_direction
	var gun := outlet + _feed_direction
	if not map.get_cell(gun).building:
		_guide_site("cannon", gun)
		%body.text = "Build a second cannon on the gold tile. Leave the gap for a belt."
		return
	var belt := map.get_cell(outlet).building as Conveyor
	if belt:
		if not belt.item_delivered.is_connected(_on_shell_delivered):
			belt.item_delivered.connect(_on_shell_delivered, CONNECT_ONE_SHOT)
		if in_mode:
			in_mode.placement_filter = _allows_placement
			_target = _actor.get_node("%back_button")
			_step("Conveyor", "Select Back. Once both sites are built, shells will travel to the cannon.")
		else:
			_finish_topic()
		return
	if not in_mode:
		_target = _actor.get_node("%build_button")
		_step("Conveyor", "Open Build to connect the magazine to the cannon.")
		return
	in_mode.placement_filter = _allows_placement
	if not in_mode.building_data or in_mode.building_data.type != "conveyor":
		_target = _actor.get_node("%card_conveyor")
		_step("Conveyor", "Select the highlighted building.")
	elif in_mode.building_data.direction != _feed_direction:
		_target = _actor.get_node("%rotate_right")
		_step("Conveyor", "Rotate until the belt points from the magazine to the cannon.")
	else:
		_cell = map.get_cell(outlet)
		_step("Conveyor", "Place the belt in the gap. Each shell will go straight into the cannon.")

func _on_shell_delivered(in_destination: Building, in_type: String):
	if in_destination is not Cannon or in_type != "cannonball" or visible or is_queued_for_deletion():
		return
	_step("First shell delivered!", "The magazine is feeding the cannon automatically. Workers can focus on the other towers.")
	%status.text = "Frontline magazine"
	%skip.text = "Done"
	%advance.hide()
	%spotlight.hide()
	show()
	_place_hint(Vector2(_panel_home.x, size.y - %panel.size.y - 24.0), Rect2())
	get_tree().create_timer(4.0).timeout.connect(_finish_topic, CONNECT_ONE_SHOT)

func _guide_site(in_kind: String, in_site: Vector2i):
	var mode := _actor.mode as BuildingMode
	var title := tr(in_kind.capitalize())
	if in_kind == "tree_workshop":
		title = tr("Sawmill")
	elif in_kind == "crafting_workshop":
		title = tr("Workshop")
	elif in_kind == "tool_workshop":
		title = tr("Tool Shop")
	if not mode:
		_target = _actor.get_node("%build_button")
		_step(title, tr("Select Build. %s") % tr(INSTRUCTIONS[in_kind]))
		return
	mode.placement_filter = _allows_placement
	if not mode.building_data or mode.building_data.type != in_kind:
		_target = _actor.get_node("%%card_%s" % in_kind)
	else:
		_cell = _open_site(in_site, mode.building_data)
		if not _cell:
			_step(title, "No open tile. Free a tile or skip the guide.")
			return
	_step(title, INSTRUCTIONS[in_kind])

func _allows_placement(in_axis: Vector2i) -> bool:
	# Card selection and the Back prompt have no placement target.
	return _cell and _cell.axis == in_axis

func _guide_build(in_index: int):
	var mode := _actor.mode as BuildingMode
	if mode:
		mode.placement_filter = _allows_placement
	var title := TITLES[in_index]
	var kind := ORDER[in_index]
	var hud := _actor.get_node("%battle_hud") as BattleHud
	if not _actor.level.map.has_blueprint(kind):
		hud.set_guiding(false)
		_target = hud.research_button()
		if _target:
			_step("Research artillery", "The pack is breaking through! Spend your first research point on the cannon.")
			return
	hud.set_guiding(true)
	if not mode:
		_target = _actor.get_node("%build_button")
		if in_index == 1 and _actor.level.gate.wave == 2:
			title = tr("Under pressure!  %d left") % _actor.level.gate.enemies_on_road
		_step(title, BRIEFINGS[in_index])
	elif not mode.building_data or mode.building_data.type != kind:
		_target = _actor.get_node("%%card_%s" % kind)
		_step(title, "Select the highlighted building.")
	else:
		_cell = _open_site(SITES[in_index], mode.building_data)
		if not _cell:
			_step(title, "No open tile. Free a tile or skip the guide.")
		elif in_index == 0:
			_step(title, "Follow the brown arrows. Place the crossbow on the gold tile inside the bend to cover both sides.")
		else:
			_step(title, "Place the cannon on the gold tile. Both towers can fire down the middle stretch.")

func _open_site(in_site: Vector2i, in_data: BuildingData) -> Cell:
	var map := _actor.level.map
	if map.can_place_building(in_site, in_data):
		return map.get_cell(in_site)
	var nearest: Cell = null
	for candidate: Cell in map.cells.values():
		if nearest and candidate.axis.distance_squared_to(in_site) >= nearest.axis.distance_squared_to(in_site):
			continue
		if map.can_place_building(candidate.axis, in_data):
			nearest = candidate
	return nearest

func _process(in_delta: float):
	if _pause_delay > 0.0:
		_pause_delay -= in_delta
		if _pause_delay <= 0.0 and _actor.speed > 0.0:
			_pause_for_building()
			if _actor.mode is RoamingMode:
				_lessons.assign([Lesson.Defense])
			_refresh()
	if visible and (_target or _cell):
		_phase += in_delta * 4.0
		_update_focus()
		queue_redraw()

func _research_target() -> bool:
	var hud := _actor.get_node("%battle_hud") as BattleHud
	return _target and hud.get_node("%dispatch").is_ancestor_of(_target)

func _update_focus():
	var bounds := Rect2()
	var radius := 14.0
	if _target and _target.is_visible_in_tree():
		bounds = _target_bounds().grow(5.0)
	elif _cell:
		var camera := _actor.get_camera()
		var center := Vector3(_cell.axis.x, 0.0, _cell.axis.y)
		if _cell.building:
			center.y = 0.5
		var point := camera.unproject_position(center)
		# Enclose the projected tile at any zoom or camera yaw.
		radius = maxf(30.0, point.distance_to(camera.unproject_position(center + camera.global_basis.x * 0.75)) + 5.0)
		bounds = Rect2(point, Vector2.ZERO).grow(radius)
	var focus := _actor.speed == 0.0 and bounds.has_area() and get_rect().has_point(bounds.get_center())
	%spotlight.visible = focus
	if not focus:
		var home := Vector2(_panel_home.x, size.y - %panel.size.y - 24.0) if _actor.mode is RoamingMode else _panel_home
		_place_hint(home, Rect2())
		return
	# Keep the site badge visible alongside the relevant inventory.
	var notice_radius := 0.0
	if not _lessons.is_empty() and _lessons.front() in [Lesson.Construction, Lesson.Ammo] and is_instance_valid(_tutorial_tower):
		var actor := _actor.get_building_actor(_tutorial_tower)
		if actor:
			var notice: Control = actor.get_node("%notice")
			if notice.is_visible_in_tree():
				_mask.set_shader_parameter(&"notice_center", notice.get_global_rect().get_center())
				notice_radius = notice.size.length() * 0.5 + 4.0
	if _unlocked == 2 and not _cannon and _actor.mode is RoamingMode:
		var camera := _actor.get_camera()
		var cluster := Rect2()
		for enemy: Entity in _actor.level.room.entities.values():
			if enemy is Enemy and enemy.is_alive():
				var point := camera.unproject_position(Vector3(enemy.position.x, 0.2, enemy.position.y))
				cluster = cluster.merge(Rect2(point, Vector2.ONE)) if cluster.has_area() else Rect2(point, Vector2.ONE)
		if cluster.has_area():
			notice_radius = cluster.size.length() * 0.5 + 24.0
			_mask.set_shader_parameter(&"notice_center", cluster.get_center())
	_mask.set_shader_parameter(&"notice_radius", notice_radius)
	_mask.set_shader_parameter(&"canvas_size", size)
	_mask.set_shader_parameter(&"center", bounds.get_center())
	_mask.set_shader_parameter(&"half_size", bounds.size * 0.5)
	_mask.set_shader_parameter(&"radius", radius)
	_mask.set_shader_parameter(&"pulse", 0.5 + 0.5 * sin(_phase))
	var panel_size: Vector2 = %panel.size
	var x := clampf(bounds.get_center().x - panel_size.x * 0.5, 12.0, size.x - panel_size.x - 12.0)
	var y := bounds.position.y - panel_size.y - 42.0
	if _research_target():
		var card: Rect2 = _actor.get_node("%battle_hud").get_node("%dispatch").get_global_rect()
		x = card.position.x
		y = card.end.y + 36.0
	elif _actor.mode is InspectMode:
		var inspector: Control = _actor.get_node("%InspectorPanel")
		x = maxf(12.0, inspector.get_global_rect().position.x - panel_size.x - 24.0)
		y = maxf(82.0, bounds.get_center().y - panel_size.y * 0.5)
	elif y < 12.0 or not _lessons.is_empty():
		y = bounds.end.y + 42.0
	_place_hint(Vector2(x, y), bounds)

# A button can be smaller than its host panel. Reserve the whole HUD card,
# including translated text, when picking a place for the tutorial.
func _place_hint(in_preferred: Vector2, in_focus: Rect2):
	var hud := _actor.get_node("%battle_hud") as BattleHud
	var occupied: Array[Rect2] = [in_focus.grow(10.0)]
	if _actor.mode is BuildingMode:
		occupied.append(_actor.get_node("%tray").get_global_rect().grow(8.0))
	for card: Node in hud.get_children():
		if card is Control and card.is_visible_in_tree():
			occupied.append(card.get_global_rect().grow(9.0))
	var extent: Vector2 = %panel.size
	var low := Vector2(12.0, hud.size.y + 10.0)
	var high := (size - extent - Vector2(12, 16)).max(low)
	var left := Vector2(_panel_home.x, high.y)
	var choices: Array[Vector2] = [in_preferred, left, Vector2(high.x, high.y), Vector2(size.x * 0.5 - extent.x * 0.5, low.y)]
	# Stay in the same column below any second row of HUD controls.
	if not _lessons.is_empty():
		var nearby := Rect2(in_preferred, extent)
		for obstacle: Rect2 in occupied:
			if nearby.intersects(obstacle):
				nearby.position.y = ceilf(obstacle.end.y) + 4.0
		choices.insert(1, nearby.position)
	var best := in_preferred.clamp(low, high)
	var least := INF
	for candidate: Vector2 in choices:
		var box := Rect2(candidate.clamp(low, high).round(), extent)
		var overlap := 0.0
		for obstacle: Rect2 in occupied:
			overlap += box.intersection(obstacle).get_area()
		if overlap < least:
			best = box.position
			least = overlap
		if is_zero_approx(least):
			break
	%panel.position = best

func _draw():
	var bounce := 3.0 * sin(_phase)
	var tip := Vector2.ZERO
	if _target:
		var bounds := _target_bounds().grow(3.0)
		if not %spotlight.visible:
			draw_rect(bounds, GOLD, false, 2.0)
		tip = Vector2(bounds.get_center().x, bounds.position.y - 5.0)
		if _target is BuildingCard and not %spotlight.visible:
			tip = bounds.position + Vector2(bounds.size.x - 15.0, 27.0)
		if not _lessons.is_empty() or _research_target():
			tip.y = bounds.end.y + 7.0 + bounce
			for i: int in 2:
				var pointer := PackedVector2Array([tip + Vector2(-9, 8), tip, tip + Vector2(9, 8)])
				draw_polyline(pointer, Color("342622"), 7.0, true)
				draw_polyline(pointer, GOLD, 4.0, true)
				tip.y += 9.0
			return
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
		if _cell.building:
			var actor := _actor.get_building_actor(_cell.building)
			if actor:
				var notice: Control = actor.get_node("%notice")
				if notice.is_visible_in_tree():
					tip.y = minf(tip.y, notice.get_global_rect().position.y - 4.0)
	else:
		return
	tip.y += bounce - 4.0
	for i: int in 2:
		var arrow := PackedVector2Array([tip + Vector2(-9, -8), tip, tip + Vector2(9, -8)])
		draw_polyline(arrow, Color("342622"), 7.0, true)
		draw_polyline(arrow, GOLD, 4.0, true)
		tip.y -= 9.0
