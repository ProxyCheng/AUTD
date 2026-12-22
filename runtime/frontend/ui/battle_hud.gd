class_name BattleHud
extends Control

signal speed_requested(rate: float)

var _level: Level = null
var _spawners: Dictionary[Vector2i, EnemySpawner] = {} # Map position to active source.
var _inventory_pending: bool = false
var _population_pending: bool = false

@onready var _rates: Array[Button] = [%pause, %normal, %fast, %faster]
@onready var _stocks: Array[Label] = [%log, %stone, %arrow, %cannonball, %axe, %pickaxe]

func _ready():
	%retry.pressed.connect(_on_retry_pressed)
	for i: int in _rates.size():
		_rates[i].pressed.connect(_on_rate_pressed.bind(float(i)))

func _on_rate_pressed(in_rate: float):
	set_speed(in_rate)
	speed_requested.emit(in_rate)
	AudioManager.sfx(&"ui_click")

func set_speed(in_rate: float):
	for i: int in _rates.size():
		_rates[i].set_pressed_no_signal(is_equal_approx(float(i), in_rate))

func bind(in_level: Level):
	if is_instance_valid(_level):
		if _level.gate:
			_level.gate.wave_changed.disconnect(_refresh_wave)
			_level.gate.lives_changed.disconnect(_on_lives_changed)
			_level.gate.wave_cleared.disconnect(_on_wave_cleared)
			_level.gate.battle_finished.disconnect(_on_battle_finished)
		_level.logistics.inventory_changed.disconnect(_on_inventory_changed)
		_level.room.entities_changed.disconnect(_on_entities_changed)
		_level.map.cells_changed.disconnect(_on_cells_changed)
	for source: EnemySpawner in _spawners.values():
		if is_instance_valid(source):
			source.countdown_changed.disconnect(_refresh_countdown)
	_spawners.clear()
	_level = in_level
	%outcome.hide()
	%defense.hide()
	if not _level:
		hide()
		return
	show()
	if _level.gate:
		%defense.show()
		_level.gate.wave_changed.connect(_refresh_wave)
		_level.gate.lives_changed.connect(_on_lives_changed)
		_level.gate.wave_cleared.connect(_on_wave_cleared)
		_level.gate.battle_finished.connect(_on_battle_finished)
		%tip.text = "Hold the road. Your crew supplies the tower."
		_refresh_wave()
	_level.logistics.inventory_changed.connect(_on_inventory_changed)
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
		for item: BagItem in bag.items:
			totals[item.item_type] = totals.get(item.item_type, 0) + item.count
	for label: Label in _stocks:
		var count: int = totals.get(String(label.name), 0)
		label.text = str(count) if count < 1000 else "%.1fk" % (count / 1000.0)
		label.tooltip_text = "%s in storage: %d" % [String(label.name).capitalize(), count]
		label.mouse_filter = Control.MOUSE_FILTER_STOP

func _on_entities_changed(in_added: Array, in_removed: Array):
	if _population_pending or (in_added.is_empty() and in_removed.is_empty()):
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
	%workers.text = str(workers)
	%enemies.text = str(enemies)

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
	_refresh_countdown()

func _refresh_countdown():
	var remaining := -1
	for source: EnemySpawner in _spawners.values():
		if source.seconds_to_spawn < 0:
			continue
		if remaining < 0 or source.seconds_to_spawn < remaining:
			remaining = source.seconds_to_spawn
	%next_spawn.text = "Next  %ds" % remaining if remaining >= 0 else "Clear lane"

func _refresh_wave():
	var gate := _level.gate
	%score.text = "Wave %d/%d     Lives %d     Kills %d" % [gate.wave, gate.wave_count, gate.lives, gate.kills]
	%wave_progress.max_value = gate.wave_size
	%wave_progress.value = gate.wave_size - gate.remaining
	if gate.finished:
		%tip.text = "Defense complete" if gate.lives > 0 else "Base overrun"
	elif gate.remaining < gate.wave_size:
		var hint := "Add a cannon beside the road" if gate.wave == 1 else "Keep your towers supplied"
		%tip.text = "%d left   /   %s" % [gate.remaining, hint]
	_refresh_population.call_deferred()

func _on_lives_changed(in_lives_left: int):
	if in_lives_left > 0:
		AudioManager.sfx(&"ui_error")
	%score.modulate = Color("ff6150")
	create_tween().tween_property(%score, "modulate", Color.WHITE, 0.85)

func _on_wave_cleared(in_number: int, in_cannonballs: int):
	%tip.text = "Wave %d cleared!   +%d cannonballs at base" % [in_number, in_cannonballs]
	AudioManager.sfx(&"ui_select")

func _on_battle_finished(in_won: bool):
	var gate := _level.gate
	%result.text = "Island defended!" if in_won else "Base overrun"
	%stats.text = "Wave %d/%d    |    %d kills    |    %d lives left" % [gate.wave, gate.wave_count, gate.kills, gate.lives]
	%outcome.show()
	%retry.grab_focus()
	AudioManager.sfx(&"ui_select" if in_won else &"ui_error")

func _on_retry_pressed():
	get_tree().reload_current_scene()
