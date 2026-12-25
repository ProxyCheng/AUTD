class_name BattleHud
extends Control

signal stage_requested(stage: int)
signal briefing_closed(topic: String)

const ISLANDS: Array[String] = ["1  Ferry Watch", "2  Quarry Bend", "3  Switchback Pass"]
const PROJECTS: Dictionary[String, String] = { # Project id to localized action.
	"artillery": "Artillery  /  Cannon",
	"production": "Industry  /  Sawmill, Mine, Workshop",
	"storage": "Storage  /  Stockpile",
	"tools": "Toolmaking  /  Tool Shop",
	"transport": "Automation  /  Conveyor",
}
const PROJECT_ICONS: Dictionary[String, Texture2D] = { # Technology to representative blueprint.
	"artillery": preload("res://runtime/frontend/ui/icons/cannon.svg"),
	"production": preload("res://runtime/frontend/ui/icons/crafting_workshop.svg"),
	"storage": preload("res://runtime/frontend/ui/icons/stockpile.svg"),
	"tools": preload("res://runtime/frontend/ui/icons/tool_workshop.svg"),
	"transport": preload("res://runtime/frontend/ui/icons/conveyor.svg"),
}
const NOTES: Dictionary[String, String] = { # Project id to placement tip.
	"artillery": "Place the cannon where the road bends. It hits a group with each shot.",
	"production": "Build a sawmill and mine, then a workshop to turn logs and stone into ammunition.",
	"storage": "Place a stockpile near the towers. Select it and choose one item to store.",
	"tools": "Place a tool shop near the mines. Axes and picks speed up gathering.",
	"transport": "The frontline magazine has a belt outlet only. Build a cannon two tiles away and bridge the gap with a conveyor.",
}
var _stage: int = -1
var _furthest: int = 0
var _pending_stage: int = 0
var _resume_rate: float = 0.0
var _rate: float = 1.0
var _briefing: bool = false
var _guiding: bool = false
var _discovery: String = ""
var _buttons: Dictionary[String, Button] = {} # Research id to action.

const LANGUAGE_FILE: String = "user://language.cfg"
static var _language_ready: bool = false
var _reward_wave: int = 0
var _reward_amount: int = 0

static func setup_language():
	if _language_ready:
		return
	_language_ready = true
	TranslationServer.add_translation(preload("res://runtime/frontend/i18n/zh_CN.po"))
	var preferences := ConfigFile.new()
	var locale := OS.get_locale_language()
	if preferences.load(LANGUAGE_FILE) == OK:
		locale = preferences.get_value("ui", "locale", locale)
	TranslationServer.set_locale("zh_CN" if locale.begins_with("zh") else "en")

func _on_language_pressed():
	var locale := "en" if TranslationServer.get_locale().begins_with("zh") else "zh_CN"
	TranslationServer.set_locale(locale)
	var preferences := ConfigFile.new()
	preferences.set_value("ui", "locale", locale)
	if preferences.save(LANGUAGE_FILE) != OK:
		push_warning("Language selection could not be saved.")

func _notification(in_what: int):
	if in_what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready() and is_instance_valid(_level):
		_refresh_inventory()
		_queue_population()
		_refresh_dispatch()
		_refresh_islands()
		_refresh_countdown()
		if _level.gate:
			_refresh_wave()
			if _level.gate.finished:
				_refresh_result(_level.gate.lives > 0)

signal readings_changed()
signal speed_requested(rate: float)

var _level: Level = null
var _spawners: Dictionary[Vector2i, EnemySpawner] = {} # Map position to active source.
var _inventory_pending: bool = false
var _population_pending: bool = false

@onready var _rates: Array[Button] = [%pause, %normal, %fast, %faster]
@onready var _stocks: Array[Label] = [%building_kit, %log, %stone, %arrow, %cannonball, %axe, %pickaxe]

func _ready():
	%language.text = "EN / \u4e2d"
	%language.pressed.connect(_on_language_pressed)
	%retry.pressed.connect(_on_retry_pressed)
	%next_island.pressed.connect(_on_next_pressed)
	%islands.get_popup().id_pressed.connect(_on_island_selected)
	%confirm_stage.confirmed.connect(_on_change_confirmed)
	%sail.pressed.connect(_on_sail_pressed)
	for tech: String in PROJECTS:
		var button := Button.new()
		button.custom_minimum_size.y = 40
		button.icon = PROJECT_ICONS[tech]
		button.add_theme_constant_override(&"icon_max_width", 25)
		button.tooltip_text = NOTES[tech]
		button.add_theme_font_size_override(&"font_size", 14)
		button.pressed.connect(_on_research_pressed.bind(tech))
		%projects.add_child(button)
		_buttons[tech] = button
	for i: int in _rates.size():
		_rates[i].pressed.connect(_on_rate_pressed.bind(float(i)))

func _on_rate_pressed(in_rate: float):
	_resume_rate = 0.0
	var starting := in_rate > 0.0 and _briefing
	if starting:
		_briefing = false
		_refresh_dispatch()
	set_speed(in_rate)
	speed_requested.emit(in_rate)
	if starting:
		briefing_closed.emit("opening")
	AudioManager.sfx(&"ui_click", 0.82 + in_rate * 0.14, -2.0)

func set_speed(in_rate: float):
	_rate = in_rate
	for i: int in _rates.size():
		_rates[i].set_pressed_no_signal(is_equal_approx(float(i), in_rate))

func bind(in_level: Level):
	if is_instance_valid(_level):
		if _level.gate:
			_level.gate.wave_changed.disconnect(_refresh_wave)
			_level.gate.lives_changed.disconnect(_on_lives_changed)
			_level.gate.wave_cleared.disconnect(_on_wave_cleared)
			_level.gate.battle_finished.disconnect(_on_battle_finished)
		_level.map.research_changed.disconnect(_refresh_dispatch)
		_level.logistics.inventory_changed.disconnect(_on_inventory_changed)
		_level.labor_manager.assigned_count_changed.disconnect(_queue_population)
		_level.labor_manager.queue_changed.disconnect(_queue_population)
		_level.room.entities_changed.disconnect(_on_entities_changed)
		_level.map.cells_changed.disconnect(_on_cells_changed)
	for source: EnemySpawner in _spawners.values():
		if is_instance_valid(source):
			source.countdown_changed.disconnect(_refresh_countdown)
	_spawners.clear()
	_reward_wave = 0
	_reward_amount = 0
	_level = in_level
	%outcome.hide()
	%dispatch.hide()
	%islands.hide()
	%defense.hide()
	if not _level:
		hide()
		return
	show()
	_level.map.research_changed.connect(_refresh_dispatch)
	_refresh_dispatch()
	if _level.gate:
		%defense.show()
		_level.gate.wave_changed.connect(_refresh_wave)
		_level.gate.lives_changed.connect(_on_lives_changed)
		_level.gate.wave_cleared.connect(_on_wave_cleared)
		_level.gate.battle_finished.connect(_on_battle_finished)
		%tip.text = "Build a crossbow beside the road."
		_refresh_wave()
	_level.logistics.inventory_changed.connect(_on_inventory_changed)
	_level.labor_manager.assigned_count_changed.connect(_queue_population)
	_level.labor_manager.queue_changed.connect(_queue_population)
	_level.room.entities_changed.connect(_on_entities_changed)
	_level.map.cells_changed.connect(_on_cells_changed)
	_on_cells_changed(_level.map.cells)
	_refresh_inventory()
	_refresh_population()

# Collapse withdrawals and deposits in one tick into a single read of settled stock.
func _on_inventory_changed():
	if not _inventory_pending:
		_inventory_pending = true
		_refresh_inventory.call_deferred()

func _refresh_inventory():
	_inventory_pending = false
	if not is_instance_valid(_level):
		return
	var totals: Dictionary[String, int] = {} # Item type to stored units, excluding cargo.
	for bag: Bag in _level.logistics.bags.values():
		if bag.get_parent() is ConstructionSite:
			continue
		for item: BagItem in bag.items:
			totals[item.item_type] = totals.get(item.item_type, 0) + item.count
	for label: Label in _stocks:
		var count: int = totals.get(String(label.name), 0)
		label.text = str(count) if count < 1000 else "%.1fk" % (count / 1000.0)
		label.tooltip_text = tr("%s in storage: %d") % [tr(String(label.name).capitalize()), count]
		label.mouse_filter = Control.MOUSE_FILTER_STOP
	readings_changed.emit()

func _on_entities_changed(in_added: Array, in_removed: Array):
	if not in_added.is_empty() or not in_removed.is_empty():
		_queue_population()

func _queue_population():
	if _population_pending:
		return
	_population_pending = true
	_refresh_population.call_deferred()

func _refresh_population():
	_population_pending = false
	if not is_instance_valid(_level):
		return
	var workers := 0
	var enemies := 0
	for entity: Entity in _level.room.entities.values():
		if entity is Labor:
			workers += 1
		elif entity is Enemy and entity.is_alive():
			enemies += 1
	%workers.text = "%d/%d" % [_level.labor_manager.assigned_count, workers]
	var crew := _level.labor_manager.workload()
	var detail := tr("Operating %d   Building %d   Hauling %d") % [crew.operating, crew.building, crew.hauling]
	var queue := tr("Idle %d   Waiting jobs %d") % [crew.idle, crew.waiting]
	%workers.tooltip_text = "%s\n%s\n%s" % [tr("Assigned workers / total crew"), detail, queue]
	%workers_icon.tooltip_text = %workers.tooltip_text
	%enemies.text = str(enemies)
	readings_changed.emit()

func _on_cells_changed(in_cells: Dictionary):
	for axis: Vector2i in in_cells:
		var previous: EnemySpawner = _spawners.get(axis)
		if is_instance_valid(previous):
			previous.countdown_changed.disconnect(_refresh_countdown)
		_spawners.erase(axis)
		var cell := _level.map.get_cell(axis)
		if cell and cell.building is EnemySpawner:
			var source := cell.building as EnemySpawner
			_spawners[axis] = source
			source.countdown_changed.connect(_refresh_countdown)
	if _level.gate and _level.gate.wave == 1 and _level.gate.remaining == _level.gate.wave_size:
		%tip.text = "Build a crossbow beside the road."
		for tile: Cell in _level.map.cells.values():
			if tile.building is Crossbow:
				%tip.text = "Guard the castle"
				break
	_refresh_countdown()

func _refresh_countdown():
	var remaining := -1
	for source: EnemySpawner in _spawners.values():
		if source.seconds_to_spawn < 0:
			continue
		if remaining < 0 or source.seconds_to_spawn < remaining:
			remaining = source.seconds_to_spawn
	%next_spawn.text = tr("Next  %ds") % remaining if remaining >= 0 else "No more spawns"

func _refresh_wave():
	var gate := _level.gate
	%score.text = tr("Wave %d/%d     Lives %d     Kills %d") % [gate.wave, gate.wave_count, gate.lives, gate.kills]
	%wave_progress.max_value = gate.wave_size
	%wave_progress.value = gate.wave_size - gate.remaining
	if gate.finished:
		%tip.text = "Defense complete" if gate.lives > 0 else "Base overrun"
	elif gate.remaining < gate.wave_size:
		var hint := "%d left   /   Keep your towers supplied"
		if _stage == 0:
			hint = "%d left   /   The ferry is in sight!" if gate.wave == gate.wave_count else "%d left   /   Hold the bend"
		%tip.text = tr(hint) % gate.remaining
	elif _reward_wave > 0 and gate.building_kit_reward > 0:
		%tip.text = tr("Wave %d   +%d shells   +%d kits") % [_reward_wave, _reward_amount, gate.building_kit_reward]
	elif _reward_wave > 0:
		%tip.text = tr("Wave %d cleared!   +%d cannonballs at base") % [_reward_wave, _reward_amount]
	_queue_population()

func _on_lives_changed(in_lives_left: int):
	if in_lives_left > 0:
		AudioManager.sfx(&"ui_error")
	%score.modulate = Color("ff6150")
	create_tween().tween_property(%score, "modulate", Color.WHITE, 0.85)

func _on_wave_cleared(in_number: int, in_cannonballs: int):
	_reward_wave = in_number
	_reward_amount = in_cannonballs
	if _stage > 0 and _level.map.research_points > 0 and _rate > 0.0:
		_resume_rate = _rate
		speed_requested.emit(0.0)
	AudioManager.sfx(&"ui_select", 1.18)

func _refresh_result(in_won: bool):
	var gate := _level.gate
	%next_island.visible = in_won and _stage >= 0 and _stage + 1 < ISLANDS.size()
	%result.text = "The ferry made it!" if in_won else "Base overrun"
	if in_won and _stage > 0:
		%result.text = "Quarry secured!" if _stage == 1 else "All islands defended!"
	%stats.text = tr("Wave %d/%d    |    %d kills    |    %d lives left") % [gate.wave, gate.wave_count, gate.kills, gate.lives]

func _on_battle_finished(in_won: bool):
	_refresh_result(in_won)
	%outcome.show()
	%dispatch.hide()
	if %next_island.visible:
		%next_island.grab_focus()
	else:
		%retry.grab_focus()
	AudioManager.sfx(&"ui_select" if in_won else &"ui_error", 1.3 if in_won else 0.74)

func _on_retry_pressed():
	get_tree().reload_current_scene()

func setup_campaign(in_stage: int, in_furthest: int):
	_stage = in_stage
	for item: Control in [%log_icon, %log, %stone_icon, %stone, %axe_icon, %axe, %pickaxe_icon, %pickaxe]:
		item.visible = _stage != 0
	%stock.size.x = %defense.size.x if _stage == 0 else 510.0
	_furthest = in_furthest
	_briefing = _stage > 0
	_refresh_islands()
	_refresh_dispatch()

func _refresh_islands():
	if _stage < 0:
		return
	%islands.visible = _furthest > 0 or _stage > 0
	%islands.text = tr(ISLANDS[_stage])
	var popup: PopupMenu = %islands.get_popup()
	popup.clear()
	for i: int in ISLANDS.size():
		popup.add_item(tr(ISLANDS[i]), i)
		popup.set_item_disabled(i, i > _furthest or i == _stage)

func _on_island_selected(in_stage: int):
	_pending_stage = in_stage
	%confirm_stage.popup_centered()

func _on_change_confirmed():
	stage_requested.emit(_pending_stage)

func _on_next_pressed():
	stage_requested.emit(_stage + 1)

func _on_sail_pressed():
	if _briefing:
		_on_rate_pressed(1.0)
	else:
		var topic := _discovery
		_discovery = ""
		_refresh_dispatch()
		if _resume_rate > 0.0:
			_on_rate_pressed(_resume_rate)
		briefing_closed.emit(topic)

func set_guiding(in_guiding: bool):
	if _guiding == in_guiding:
		return
	_guiding = in_guiding
	_refresh_dispatch()

func research_button() -> Button:
	var options := _level.map.available_projects()
	return _buttons[options[0]] if not options.is_empty() else null

func _on_research_pressed(in_tech: String):
	if _level.map.research(in_tech):
		_discovery = "" if _guiding else in_tech
		AudioManager.sfx(&"ui_select")
		_refresh_dispatch()

func _refresh_dispatch():
	if not is_instance_valid(_level) or (_level.gate and _level.gate.finished):
		return
	var points := _level.map.research_points
	var options := _level.map.available_projects()
	var offer := points > 0 and not options.is_empty() and not _guiding
	%dispatch.visible = _briefing or offer or (not _guiding and not _discovery.is_empty())
	%projects.visible = offer
	%sail.visible = not offer
	for tech: String in _buttons:
		_buttons[tech].visible = offer and options.has(tech)
		_buttons[tech].text = tr(PROJECTS[tech])
	if _briefing:
		%dispatch_title.text = tr(ISLANDS[_stage])
		%dispatch_text.text = "Guard the bend with both towers. Build a sawmill and a mine. A workshop turns logs and stone into ammo. Raise a tower's priority if it needs workers first." if _stage == 1 else "The base has just six shells. Keep making ammo. After wave one, research conveyors to tap the sealed magazine near the first bend."
		%sail.text = "Prepare defenses"
	elif offer:
		%dispatch_title.text = tr("Research   /   %d points") % points
		%dispatch_text.text = "Choose storage for shorter deliveries or tools for faster gathering. Earn another point next wave." if options.size() > 1 else NOTES[options[0]]
	elif not _discovery.is_empty():
		%dispatch_title.text = tr(PROJECTS[_discovery])
		%dispatch_text.text = tr(NOTES[_discovery])
		%sail.text = "Got it"
	%dispatch.reset_size()
	if _stage == 1:
		%dispatch.position.y = 314.0
