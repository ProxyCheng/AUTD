class_name EnemySpawner
extends Building

signal countdown_changed()
signal wave_changed()
signal lives_changed(lives_left: int)
signal wave_cleared(number: int, cannonballs: int)
signal battle_finished(won: bool)

var spawn_span: float = 5.0
var spawn_timer: float = 0.0
var wave: int = 0
var lives: int = 0
var kills: int = 0
var spawned: int = 0
var remaining: int = 0
var finished: bool = false
var road: Curve2D = null
var _plan: LevelData = null
var building_kit_reward: int:
	get:
		return _plan.building_kit_reward if _plan else 0

var wave_count: int:
	get:
		return _plan.wave_sizes.size() if _plan else 0

var wave_size: int:
	get:
		return _plan.wave_sizes[wave - 1] if _plan else 0

var enemies_on_road: int:
	get:
		return spawned - (wave_size - remaining) if _plan else 0

var seconds_to_spawn: int:
	get:
		if finished or (_plan and spawned == wave_size):
			return -1
		return ceili(spawn_span - spawn_timer)

func start_waves(in_plan: LevelData):
	var count := in_plan.wave_sizes.size()
	assert(count > 0 and in_plan.wave_intervals.size() == count and in_plan.wave_health.size() == count)
	for i: int in count:
		assert(in_plan.wave_sizes[i] > 0 and in_plan.wave_intervals[i] > 0.0 and in_plan.wave_health[i] > 0.0)
	assert(in_plan.enemy_speed > 0.0 and in_plan.base_lives > 0)
	assert(in_plan.opening_delay >= 0.0 and in_plan.wave_break >= 0.0 and in_plan.cannonball_reward >= 0 and in_plan.building_kit_reward >= 0)
	road = Level.current.map.road_between(axis, MainBase.current.axis)
	_plan = in_plan
	lives = in_plan.base_lives
	_start_wave(in_plan.opening_delay)

func _start_wave(in_delay: float):
	wave += 1
	spawned = 0
	remaining = wave_size
	spawn_timer = 0.0
	spawn_span = in_delay
	wave_changed.emit()
	countdown_changed.emit()

func is_removable() -> bool:
	return not _plan

func tick(in_delta: float):
	super.tick(in_delta)
	var previous := seconds_to_spawn
	if previous < 0:
		return
	spawn_timer += in_delta
	while spawn_timer >= spawn_span:
		spawn_timer -= spawn_span
		var kind := "slime"
		if _plan and wave <= _plan.wave_rosters.size():
			var roster := _plan.wave_rosters[wave - 1]
			if not roster.is_empty():
				kind = roster[spawned % roster.size()]
		var enemy := Entity.create(kind) as Enemy
		enemy.position = Vector2(axis)
		enemy.road = road
		if _plan:
			enemy.max_health = _plan.wave_health[wave - 1] * enemy.health_factor
			enemy.health = enemy.max_health
			enemy.move_speed = _plan.enemy_speed * enemy.speed_factor
			enemy.resolved.connect(_on_resolved, CONNECT_ONE_SHOT)
			spawn_span = _plan.wave_intervals[wave - 1]
			spawned += 1
		Level.current.room.add_entity(enemy)
		enemy.tick(spawn_timer)
		if _plan and spawned == wave_size:
			break
	if seconds_to_spawn != previous:
		countdown_changed.emit()

func _on_resolved(in_defeated: bool):
	if finished:
		return
	remaining -= 1
	if in_defeated:
		kills += 1
	else:
		lives -= 1
		lives_changed.emit(lives)
	if lives == 0 or (remaining == 0 and wave == wave_count):
		finished = true
		wave_changed.emit()
		countdown_changed.emit()
		battle_finished.emit(lives > 0)
		return
	if remaining > 0:
		wave_changed.emit()
		return
	# Supply the next defense through normal hauling, never directly into a turret.
	var reward := MainBase.current.bag.add_count_of("cannonball", _plan.cannonball_reward)
	if _plan.building_kit_reward > 0:
		MainBase.current.bag.add_count_of("building_kit", _plan.building_kit_reward)
	wave_cleared.emit(wave, reward)
	_start_wave(_plan.wave_break)
