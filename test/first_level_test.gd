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
	await _simulate(false, 1.0 / 60.0)
	await _simulate(true, 0.05)
	print("RESULT failed=", _failed)
	quit(_failed)

func _check(in_ok: bool, in_label: String):
	print(in_label, " ok=", in_ok)
	if not in_ok:
		_failed += 1

func _on_wave_cleared(in_wave: int, in_amount: int):
	_rewards += in_amount
	_check(in_amount == PLAN.cannonball_reward, "wave %d supply" % in_wave)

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
	var built := false
	for i: int in ceili(200.0 / in_step):
		level.tick(in_step)
		if first_kill < 0.0 and gate.kills > 0:
			first_kill = (i + 1) * in_step
		if in_reinforce and gate.wave == 2 and not built:
			var data := BuildingData.new()
			data.type = "cannon"
			_check(level.map.can_place_building(CANNON_CELL, data), "cannon site")
			level.map.place_building(CANNON_CELL, data)
			built = true
		if gate.finished:
			break
		if i % 120 == 0:
			await process_frame
	_check(first_kill > 0.0 and first_kill < 25.0, "opening kill")
	_check(gate.finished and gate.wave == 3, "decided on final wave")
	_check(_rewards == 6, "two supply drops")
	_check((gate.lives > 0) == in_reinforce, "reinforcements decide outcome")
	var kills := gate.kills
	level.tick(5.0)
	_check(gate.kills == kills and gate.finished, "terminal state")
	level.queue_free()
	await process_frame
	Level.current = null
