class_name DefenseGuideTest
extends SceneTree

var _failed: int = 0

func _initialize():
	_run.call_deferred()

func _check(in_ok: bool, in_label: String):
	print(in_label, " ok=", in_ok)
	if not in_ok:
		_failed += 1

func _run():
	seed(42)
	var battle: LevelActor = load("res://runtime/frontend/scenes/battle.tscn").instantiate()
	root.add_child(battle)
	current_scene = battle
	battle.set_process(false)
	await process_frame
	await process_frame
	var guide: DefenseGuide = battle.get_node("%guide")
	var level := battle.level
	battle.speed = 2.0
	_check(guide.visible, "first level guide")
	for i: int in 600:
		level.tick(0.05)
		guide._process(0.05)
		if battle.speed == 0.0:
			break
	_check(level.gate.kills == 1 and battle.speed == 0.0, "pause after first kill")
	battle.get_node("%build_button").pressed.emit()
	battle.get_node("%card_cannon").get_node("%Panel").pressed.emit()
	var camera := battle.get_camera()
	battle.mode.on_tap(camera.unproject_position(Vector3(5, 0, 4)))
	_check(battle.speed == 0.0, "blocked placement stays paused")
	battle.mode.on_tap(camera.unproject_position(Vector3(6, 0, 3)))
	_check(level.map.get_cell(Vector2i(6, 3)).building is Cannon and battle.speed == 2.0, "restore speed on placement")
	battle.get_node("%back_button").pressed.emit()
	for i: int in 1200:
		level.tick(0.05)
		if guide.get_node("%skip").text == "Done":
			break
	_check(guide.get_node("%skip").text == "Done", "live cannon shot")
	guide.get_node("%skip").pressed.emit()
	await process_frame
	_check(not is_instance_valid(guide), "dismiss")
	for manual_pause: bool in [false, true]:
		reload_current_scene()
		await scene_changed
		battle = current_scene
		battle.set_process(false)
		battle.speed = 3.0
		guide = battle.get_node("%guide")
		# Simulate the first wave update without replaying combat.
		battle.level.gate.wave_changed.emit()
		guide._process(1.0)
		_check(battle.speed == 0.0, "pause on fresh attempt")
		if manual_pause:
			battle.get_node("%battle_hud").get_node("%pause").pressed.emit()
		guide.get_node("%skip").pressed.emit()
		_check(battle.speed == (0.0 if manual_pause else 3.0), "skip respects speed choice")
	print("RESULT failed=", _failed)
	quit(_failed)
