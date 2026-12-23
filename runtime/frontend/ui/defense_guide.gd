class_name DefenseGuide
extends Control

enum Lesson { Ammo, Speed, Defense, Crew, Blast, Materials, Tools }

const PRESSURE_POINT: float = 0.47
const MIN_GROUP: int = 3
const GOLD: Color = Color("ffd479")
const ORDER: Array[String] = ["crossbow", "cannon", "tree_workshop", "stone_mine", "crafting_workshop"]
const SITES: Array[Vector2i] = [Vector2i(4, 3), Vector2i(6, 3), Vector2i(3, 5), Vector2i(4, 5), Vector2i(3, 4)]
const TITLES: Array[String] = ["1 / 5   Crossbow", "2 / 5   Cannon", "3 / 5   Sawmill", "4 / 5   Stone Mine", "5 / 5   Workshop"]
const BRIEFINGS: Array[String] = [
	"The storm took our bridge. Hold the road for three waves until the ferry returns. Select Build.",
	"The crossbow hits one at a time. Select Build and use a cannon to blast the group.",
	"The ferry is still out at sea. Select Build to start making our own arrows.",
	"Select Stone Mine. Miners will supply stone for arrows and cannonballs.",
	"Select Workshop. Workers turn logs and stone into arrows here."
]

@onready var _panel_home: Vector2 = %panel.position
@onready var _mask: ShaderMaterial = %spotlight.material

var _actor: LevelActor = null
var _map_actor: MapActor = null
var _lessons: Array[Lesson] = []
var _explained_ammo: bool = false
var _ammo_tower: Building = null
var _end_target: Label = null
var _target: Control = null
var _cell: Cell = null
var _phase: float = 0.0
var _pause_delay: float = 0.0
var _resume_rate: float = 0.0
var _unlocked: int = 1
var _managed: bool = false
var _cannon: Cannon = null
var _best_blast: int = 0
var _reviewed: bool = false
var _held_without_cannon: bool = false
var _fired: bool = false

func bind(in_actor: LevelActor):
	_actor = in_actor
	_map_actor = in_actor.get_node("%map")
	var level := _actor.level
	_actor.mode_changed.connect(_on_mode_changed)
	_actor.get_node("%building").blueprint_changed.connect(_refresh)
	_actor.get_node("%battle_hud").speed_requested.connect(_on_speed_requested)
	level.room.entities_changed.connect(_on_entities_changed)
	level.map.cells_changed.connect(_on_cells_changed)
	level.map.research_changed.connect(_refresh)
	_actor.get_node("%battle_hud").set_guiding(true)
	level.gate.wave_changed.connect(_on_wave_changed)
	level.gate.battle_finished.connect(_on_battle_finished)
	_actor.get_node("%battle_hud").readings_changed.connect(_on_readings_changed)
	%advance.pressed.connect(_on_advance_pressed)
	%skip.pressed.connect(_dismiss)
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
		if i == 1 and _held_without_cannon:
			continue
		if not _find(ORDER[i]):
			return i
	return -1

func _on_mode_changed():
	_lessons.clear()
	if _actor.mode is BuildingMode:
		if _next_build() >= 0:
			_pause_for_building()
	elif _actor.mode is RoamingMode and _next_build() < 0 and (_unlocked == 1 or _managed):
		if _unlocked == 1 and not _explained_ammo and _resume_rate > 0.0:
			_explained_ammo = true
			_ammo_tower = _find("crossbow").building
			_lessons.assign([Lesson.Ammo, Lesson.Speed])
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
	if gate.wave >= 3 and _unlocked < ORDER.size():
		_held_without_cannon = not _cannon
		_managed = _managed or _held_without_cannon
		_unlocked = ORDER.size()
		if _next_build() >= 0:
			# Give the player time to see the blast and the cleared road.
			_pause_delay = 1.2
	elif gate.wave == 2 and not _reviewed:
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
	var cell := _find("cannon")
	var current: Cannon = cell.building as Cannon if cell else null
	if current != _cannon:
		if is_instance_valid(_cannon):
			_cannon.priority_changed.disconnect(_refresh)
			_cannon.target_preference_changed.disconnect(_refresh)
		_cannon = current
		if _cannon:
			_cannon.priority_changed.connect(_refresh)
			_cannon.target_preference_changed.connect(_refresh)
		else:
			_fired = false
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
	%skip.text = "Done" if _unlocked == ORDER.size() and _next_build() < 0 and _managed and _actor.mode is RoamingMode else "Skip"

func _on_readings_changed():
	if not _lessons.is_empty():
		_show_lesson()

func _on_advance_pressed():
	if _lessons.is_empty():
		return
	_lessons.pop_front()
	if _lessons.is_empty() and _next_build() < 0 and (_unlocked == 1 or _managed):
		_resume()
	_refresh()

func _show_lesson():
	var hud: BattleHud = _actor.get_node("%battle_hud")
	hud.set_guiding(true)
	var gate := _actor.level.gate
	%advance.show()
	match _lessons.front():
		Lesson.Ammo:
			_target = hud.get_node("%arrow_icon")
			_end_target = hud.get_node("%cannonball")
			_step("Ammo in storage", tr("Arrows: %s. Cannonballs: %s. Workers carry ammo to each tower and operate it. A red ! shows what is missing there.") % [hud.get_node("%arrow").text, _end_target.text])
		Lesson.Speed:
			_target = hud.get_node("%clock")
			_step("Control time", "Pause to build or inspect. 1x runs at normal speed. 2x and 3x speed up workers and enemies alike.")
		Lesson.Defense:
			_target = hud.get_node("%defense")
			_step("Read the battle", tr("Wave %d of %d. Lives: %d. Kills: %d. The bar counts enemies defeated or past your towers this wave. Each breach costs one life.") % [gate.wave, gate.wave_count, gate.lives, gate.kills])
		Lesson.Crew:
			_target = hud.get_node("%watch")
			var countdown := tr("Next enemy in %d s.") % gate.seconds_to_spawn if gate.seconds_to_spawn >= 0 else tr("No more spawns this wave.")
			_step("Crew and enemies", tr("Helmet: %s assigned / total. A yellow ! means no operator yet. Red mask: %s enemies on the road. %s") % [hud.get_node("%workers").text, hud.get_node("%enemies").text, countdown])
		Lesson.Blast:
			_target = hud.get_node("%defense")
			_step("The line held!", tr("One cannonball hit %d enemies. The next wave is tougher. Keep both towers supplied.") % _best_blast)
		Lesson.Materials:
			_target = hud.get_node("%log_icon")
			_end_target = hud.get_node("%stone")
			_step("Raw materials", tr("Logs: %s. Stone: %s. The workshop needs a worker, one log and one stone per arrow. Goods being carried are not counted.") % [hud.get_node("%log").text, _end_target.text])
		Lesson.Tools:
			_target = hud.get_node("%axe_icon")
			_end_target = hud.get_node("%pickaxe")
			_step("Tools in storage", tr("Axes: %s for logging. Picks: %s for mining. Workers can work without tools, but more slowly. A blue ! means output storage is full.") % [hud.get_node("%axe").text, _end_target.text])
	%status.text = "HUD GUIDE"
	%skip.text = "Skip guide"

func _target_bounds() -> Rect2:
	var bounds := _target.get_global_rect()
	if _end_target:
		bounds = bounds.merge(_end_target.get_global_rect())
	return bounds

func _refresh():
	if is_queued_for_deletion():
		return
	_refresh_step()
	var focus: Building = _cell.building if _cell else null
	if not _lessons.is_empty() and _lessons.front() == Lesson.Ammo and is_instance_valid(_ammo_tower):
		focus = _ammo_tower
	_map_actor.set_building_pin(&"tutorial", focus)

func _refresh_step():
	queue_redraw()
	%spotlight.hide()
	%panel.position = _panel_home
	_target = null
	_end_target = null
	_cell = null
	%advance.hide()
	if not _lessons.is_empty():
		_show_lesson()
		return
	var mode := _actor.mode
	var next := _next_build()
	var inspector: Control = _actor.get_node("%InspectorPanel")
	if mode is InspectMode:
		if _unlocked > 1 and _cannon and _actor.selected_target == _cannon and not _managed:
			if _cannon.priority != 9:
				_target = inspector.get_node("%Priority").get_node("%PriorityOption")
				_step("Assign the crew", "Set building priority to 9. When jobs compete, free workers take higher priorities first.")
				return
			if _cannon.target_preference != AttackBuilding.TARGET_PREF_STRONGEST:
				_target = inspector.get_node("%AttackPreference").get_node("%PreferenceOption")
				_step("Split the targets", "Choose Strongest to hit the enemy with the most health. The crossbow can finish the leaders.")
				return
			_managed = true
		_target = inspector.get_node("%CloseButton")
		if _managed and _actor.selected_target == _cannon:
			_step("Orders issued", "Close the panel. The helmet above shows assigned workers out of your total crew.")
		else:
			_step("Return to the road", "Close the panel to continue.")
	elif next >= 0:
		_guide_build(next)
	elif mode is BuildingMode:
		_target = _actor.get_node("%back_button")
		_step("Ready for duty", "Select Back to leave build mode.")
	elif _unlocked > 1 and not _managed and _cannon:
		_cell = _find("cannon")
		_step("Crew orders", "Select the cannon on the island to assign workers and choose targets.")
	elif _actor.speed == 0.0:
		_target = _actor.get_node("%battle_hud").get_node("%normal")
		_step("Start the crew", "Choose normal speed to let workers deliver supplies.")
	elif _actor.level.gate.wave == 3:
		_step("A sail on the horizon", "The ferry is in sight! Hold the road through the last wave.")
	elif _unlocked == ORDER.size():
		_step("Supply line restored", "Select the workshop to reorder recipes. Move cannonballs first if the cannon runs low.")
	elif _unlocked == 1 and _actor.level.gate.wave == 2:
		_step("Watch the bend", "The slimes are closing ranks. Watch how many pass the bend while the crossbow reloads.")
	elif _unlocked == 2 and _best_blast > 1:
		_step("The line held!", tr("One cannonball hit %d enemies. The next wave is tougher. Keep both towers supplied.") % _best_blast)
	elif _unlocked == 2:
		_cell = _find("cannon")
		_step("Cannon online!" if _fired else "Watch the cannon", "The crew reloads between blasts. Each shot can hit several enemies.")
	else:
		_cell = _find("crossbow")
		_step("Guard the castle", "Workers deliver arrows. Each enemy that slips through costs one life.")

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
			if not _actor.level.map.has_blueprint("cannon"):
				_step("Research artillery", "The pack is breaking through! Spend your first research point on the cannon.")
			else:
				_step("Research industry", "Each wave earns a research point. Unlock the sawmill, mine and workshop together.")
			return
	hud.set_guiding(true)
	if not mode:
		_target = _actor.get_node("%build_button")
		if in_index == 1 and _actor.level.gate.wave == 2:
			title = tr("Under pressure!  %d left") % _actor.level.gate.enemies_on_road
		_step(title, BRIEFINGS[in_index] if in_index < 3 else "Select Build to finish the supply line.")
	elif not mode.building_data or mode.building_data.type != kind:
		_target = _actor.get_node("%%card_%s" % kind)
		_step(title, BRIEFINGS[in_index] if in_index > 2 else "Select the highlighted building.")
	else:
		var site := SITES[in_index]
		for offset: int in [0, 1, -1, 2, -2, 3, -3]:
			var axis := site + Vector2i(offset, 0)
			if _actor.level.map.can_place_building(axis, mode.building_data):
				_cell = _actor.level.map.get_cell(axis)
				break
		if not _cell:
			# Keep a single highlighted destination even if the entire row is full.
			for candidate: Cell in _actor.level.map.cells.values():
				if _cell and candidate.axis.distance_squared_to(site) >= _cell.axis.distance_squared_to(site):
					continue
				if _actor.level.map.can_place_building(candidate.axis, mode.building_data):
					_cell = candidate
		if not _cell:
			_step(title, "No open tile. Free a tile or skip the guide.")
		elif in_index == 0:
			_step(title, "Follow the brown arrows. Place the crossbow on the gold tile inside the bend to cover both sides.")
		elif in_index == 1:
			_step(title, "Place the cannon on the gold tile. Both towers can fire down the middle stretch.")
		else:
			_step(title, "Place the building on the gold tile.")

func _process(in_delta: float):
	if _pause_delay > 0.0:
		_pause_delay -= in_delta
		if _pause_delay <= 0.0 and _actor.speed > 0.0:
			_pause_for_building()
			if _actor.mode is RoamingMode:
				if _actor.level.gate.wave == 2:
					_lessons.assign([Lesson.Defense, Lesson.Crew])
				else:
					_lessons.assign([Lesson.Materials, Lesson.Tools])
					if _best_blast > 1:
						_lessons.push_front(Lesson.Blast)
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
	# Pair the island-wide count with the actual tower's empty ammo badge.
	var notice_radius := 0.0
	if not _lessons.is_empty() and _lessons.front() == Lesson.Ammo and is_instance_valid(_ammo_tower):
		var actor := _actor.get_building_actor(_ammo_tower)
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
