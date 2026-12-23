class_name FirstLevelTest
extends SceneTree

# Exercise the actual production, hauling, staffing and combat loop.
const PLAN: LevelData = preload("res://runtime/configs/level0.tres")
const CANNON_CELL: Vector2i = Vector2i(6, 3)
var _failed: int = 0
var _rewards: int = 0

func _initialize():
	_run.call_deferred()

func _run():
	await _follow_road()
	await _simulate(false, 1.0 / 60.0)
	await _simulate(true, 1.0 / 60.0)
	await _simulate(true, 2.0 / 60.0)
	await _simulate(true, 3.0 / 60.0)
	print("RESULT failed=", _failed)
	quit(_failed)

func _check(in_ok: bool, in_label: String):
	print(in_label, " ok=", in_ok)
	if not in_ok:
		_failed += 1

func _on_wave_cleared(in_wave: int, in_amount: int):
	_rewards += in_amount
	_check(in_amount == PLAN.cannonball_reward, "wave %d supply" % in_wave)

func _follow_road():
	var level := Level.new()
	Level.current = level
	root.add_child(level)
	level.load_data(PLAN)
	var gate := level.gate
	var road := gate.road
	_check(road and road.get_baked_length() > 11.0, "winding route")
	var stayed_on_road := true
	var visited: Dictionary[Vector2i, bool] = {} # Tiles crossed before the first breach.
	for i: int in 1000:
		level.tick(0.05)
		for entity: Entity in level.room.entities.values():
			if entity is Enemy:
				var cell := level.map.get_cell(Vector2i(entity.position.round()))
				if not cell or cell.land.type != "path" or entity.road != road:
					stayed_on_road = false
				else:
					visited[cell.axis] = true
		if gate.lives < PLAN.base_lives:
			break
		if i % 60 == 0:
			await process_frame
	_check(stayed_on_road and visited.size() == 14, "follow all road tiles without cutting corners")
	_check(gate.lives == PLAN.base_lives - 1, "breach at road end")
	level.queue_free()
	await process_frame
	Level.current = null

func _simulate(in_reinforce: bool, in_step: float):
	seed(42)
	_rewards = 0
	var level := Level.new()
	Level.current = level
	root.add_child(level)
	level.load_data(PLAN)
	var gate := level.gate
	gate.wave_cleared.connect(_on_wave_cleared)
	var first_kill := -1.0
	_check(not level.map.get_cell(Vector2i(4, 3)).building, "empty approach")
	_build(level, "crossbow", Vector2i(4, 3))
	var built := false
	var pressure := false
	var peak := 0.0
	var supplied := false
	for i: int in ceili(200.0 / in_step):
		level.tick(in_step)
		if first_kill < 0.0 and gate.kills > 0:
			first_kill = (i + 1) * in_step
		if gate.wave == 2 and gate.enemies_on_road >= 3:
			for enemy: Entity in level.room.entities.values():
				if enemy is Enemy and enemy.is_alive():
					peak = maxf(peak, enemy.travelled / gate.road.get_baked_length())
			pressure = peak >= DefenseGuide.PRESSURE_POINT
		if in_reinforce and pressure and not built:
			var data := BuildingData.new()
			data.type = "cannon"
			_check(level.map.can_place_building(CANNON_CELL, data), "cannon site")
			var cannon := level.map.place_building(CANNON_CELL, data) as Cannon
			cannon.priority = 9
			cannon.set_target_preference(AttackBuilding.TARGET_PREF_STRONGEST)
			built = true
		if gate.wave == 3 and not supplied:
			_build(level, "tree_workshop", Vector2i(3, 5))
			_build(level, "stone_mine", Vector2i(4, 5))
			_build(level, "crafting_workshop", Vector2i(3, 4))
			supplied = true
		if gate.finished:
			break
		if i % 60 == 0:
			await process_frame
	_check(first_kill > 15.0 and first_kill < 25.0, "opening kill")
	print("Reinforced ", built, " wave ", gate.wave, " peak ", peak, " lives ", gate.lives, " kills ", gate.kills)
	_check(pressure and gate.finished, "wave two puts defense under pressure")
	_check(gate.wave == (3 if in_reinforce else 2), "cannon decides the rush")
	_check(_rewards == (6 if in_reinforce else 3), "supply per clear")
	_check((gate.lives > 0) == in_reinforce, "reinforcements decide outcome")
	var kills := gate.kills
	level.tick(5.0)
	_check(gate.kills == kills and gate.finished, "terminal state")
	level.queue_free()
	await process_frame
	Level.current = null

func _build(in_level: Level, in_type: String, in_axis: Vector2i):
	var data := BuildingData.new()
	data.type = in_type
	_check(in_level.map.can_place_building(in_axis, data), in_type)
	in_level.map.place_building(in_axis, data)
