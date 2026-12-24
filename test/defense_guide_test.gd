class_name DefenseGuideTest
extends SceneTree

var _failed: int = 0

func _initialize():
	_run.call_deferred()

func _check(in_ok: bool, in_label: String):
	print(in_label, " ok=", in_ok)
	if not in_ok:
		_failed += 1

func _tap(in_point: Vector2):
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = in_point
		event.global_position = in_point
		event.pressed = down
		root.push_input(event, true)

func _check_focus(in_guide: DefenseGuide, in_center: Vector2):
	await process_frame
	await process_frame
	var spot: ColorRect = in_guide.get_node("%spotlight")
	var material: ShaderMaterial = spot.material
	var center: Vector2 = material.get_shader_parameter(&"center")
	_check(spot.visible and center.is_equal_approx(in_center), "spotlight follows target")
	_check(not in_guide.get_node("%panel").get_global_rect().has_point(in_center), "hint clears target")
	_tap(in_center)

func _run():
	seed(42)
	var battle: LevelActor = load("res://runtime/frontend/scenes/battle.tscn").instantiate()
	root.add_child(battle)
	current_scene = battle
	battle.set_process(false)
	while not battle.level:
		await process_frame
	await process_frame
	await process_frame
	var guide: DefenseGuide = battle.get_node("%guide")
	var level := battle.level
	var hud: BattleHud = battle.get_node("%battle_hud")
	var original_locale := TranslationServer.get_locale()
	for locale: String in ["zh_CN", "en"]:
		TranslationServer.set_locale(locale)
		await process_frame
		var score := tr("Wave %d/%d     Lives %d     Kills %d") % [1, 3, 3, 0]
		_check(hud.get_node("%score").text == score and score.begins_with("Wave") == (locale == "en"), "translated HUD")
		_check((guide.tr("1 / 2   Crossbow") == "1 / 2   Crossbow") == (locale == "en"), "translated opening")
	TranslationServer.set_locale(original_locale)
	_check(guide.visible and battle.speed == 0.0, "opening pause")
	_check(hud.get_node("%building_kit").text == "5", "starting building kits shown")
	await _build(battle, guide, 0)
	await _check_status_layout(battle)
	await _exit_build(battle, guide)
	var tower := level.map.get_cell(Vector2i(4, 3)).building as Crossbow
	var notice: Control = battle.get_building_actor(tower).get_node("%notice")
	_check(tower.construction and notice.visible, "tower starts as a construction site")
	var camera := battle.get_camera()
	var map_actor := battle.get_node("%map") as MapActor
	var original := battle.get_building_actor(tower)
	camera.set_process(false)
	battle.select_target(tower)
	_look_away(camera)
	_check(not map_actor.land_actors.has(tower.axis), "tower tile outside view")
	_check(original.selected and battle.get_building_actor(tower) == original, "selection survives culling")
	battle.clear_selection()
	_check(not original.selected and battle.get_building_actor(tower) == original, "construction tutorial still holds tower")
	battle.select_target(tower)
	camera.reset_view()
	camera._update_viewing_axis()
	_check(original.selected and battle.get_building_actor(tower) == original, "return keeps same actor and ring")
	_look_away(camera)
	await _lesson(guide, "%kit_icon")
	await _lesson(guide, "%arrow_icon")
	await process_frame
	_check(original.selected and battle.get_building_actor(tower) == original, "selection survives lesson change")
	battle.clear_selection()
	_check(not battle.get_building_actor(tower) and not original.visible, "last release recycles offscreen tower")
	camera.reset_view()
	camera._update_viewing_axis()
	notice = battle.get_building_actor(tower).get_node("%notice")
	camera.set_process(true)
	await _lesson(guide, "%clock")
	_check(battle.speed == 1.0, "start after crossbow")
	battle.speed = 2.0
	var saw_firing := false
	var room_actor: RoomActor = battle.get_node("%room")
	var saw_porter := false
	var saw_gunner := false
	for i: int in 950:
		level.tick(0.05)
		if not saw_porter or not saw_gunner:
			for actor: EntityActor in room_actor.entity_actors.values():
				if actor.entity is not Labor:
					continue
				var task: LaborTask = actor.entity.current_task()
				var worker := actor.model as LaborModel
				if task is TransportTask and worker._head.mesh == LaborModel._heads.get("transport"):
					saw_porter = true
				if task is ManBuildingTask and worker._head.mesh == LaborModel._heads.get("crossbow"):
					saw_gunner = true
		if tower.state == "firing" and not saw_firing:
			saw_firing = true
			_check(not notice.visible and tower.operation_issue == Workshop.Issue.None, "staffed tower clears warning")
		guide._process(0.05)
		if battle.speed == 0.0:
			break
	_check(saw_firing, "crossbow fired before review")
	_check(saw_porter and saw_gunner, "crew hats follow dispatch")
	_check(level.gate.wave == 2 and guide._unlocked == 1 and battle.speed == 0.0, "first wave held without cannon")
	await _lesson(guide, "%defense")
	_check(not hud.get_node("%log").visible and not hud.get_node("%axe_icon").visible, "production resources hidden")
	_check(hud.get_node("%building_kit").text == "7", "wave reward replenishes building kits")
	_check(battle.speed == 2.0, "let the rush approach")
	for i: int in 1200:
		level.tick(0.05)
		if battle.speed == 0.0:
			break
		if i % 60 == 0:
			await process_frame
	print("Pressure at ", level.gate.enemies_on_road, " enemies, lives ", level.gate.lives)
	_check(guide._unlocked == 2 and level.gate.enemies_on_road >= 3 and battle.speed == 0.0, "pause for a real group")

	_check(tower.input_bag.count > 0, "pressure while crossbow still has ammo")
	await _build(battle, guide, 1)
	await _exit_build(battle, guide)
	var cannon := level.map.get_cell(Vector2i(6, 3)).building as Cannon
	_check(battle.speed == 2.0 and battle.mode is RoamingMode, "resume without inspector")
	_check(cannon.priority == 5 and cannon.target_preference == AttackBuilding.TARGET_PREF_DEFAULT, "default orders")
	await process_frame
	await process_frame
	_check(hud.get_node("%workers").text == "%d/5" % level.labor_manager.assigned_count, "assigned crew")
	for i: int in 1500:
		level.tick(0.05)
		guide._process(0.025)
		if battle.speed == 0.0 or level.gate.wave == 3:
			break
		if i % 40 == 0:
			await process_frame
	print("Best blast ", guide._best_blast, " lives ", level.gate.lives)
	_check(level.gate.wave == 3 and battle.speed == 2.0, "no production break")
	_check(guide._best_blast > 1, "cannon hit a group")
	_check(not hud.get_node("%dispatch").visible and not level.map.has_blueprint("stone_mine"), "no production prompt")
	guide.get_node("%skip").pressed.emit()
	await process_frame
	_check(not is_instance_valid(guide), "dismiss")
	for manual_pause: bool in [false, true]:
		reload_current_scene()
		await scene_changed
		battle = current_scene
		battle.set_process(false)
		while not battle.level:
			await process_frame
		guide = battle.get_node("%guide")
		if manual_pause:
			battle.get_node("%battle_hud").get_node("%pause").pressed.emit()
		battle.set_mode(&"building")
		var mode := battle.mode as BuildingMode
		mode._on_card_clicked("crossbow")
		guide.get_node("%skip").pressed.emit()
		_check(mode._allows_placement(Vector2i(3, 3)), "skip releases placement restriction")
		if manual_pause:
			camera = battle.get_camera()
			mode._update_preview(camera.unproject_position(Vector3(3, 0, 3)))
			_check(battle._cursor == Input.CURSOR_CAN_DROP, "valid placement cursor")
			mode.placement_filter = func(in_axis: Vector2i) -> bool: return in_axis == Vector2i.ZERO
			mode._update_preview(camera.unproject_position(Vector3(3, 0, 3)))
			_check(battle._cursor == Input.CURSOR_FORBIDDEN, "restricted placement cursor")
			_check_orbit(battle.get_camera())
			_check(battle._cursor == Input.CURSOR_FORBIDDEN, "release restores placement cursor")
		battle.set_mode(&"roaming")
		_check(battle._cursor == Input.CURSOR_ARROW, "normal pointer after building")
		_check(battle.speed == (0.0 if manual_pause else 1.0), "skip respects speed choice")
	_check_replacement(battle)
	battle.queue_free()
	await process_frame
	root.size = Vector2i(1152, 648)
	TranslationServer.set_locale("zh_CN")
	await _later_guide(1)
	TranslationServer.set_locale("en")
	await _later_guide(1, true)
	TranslationServer.set_locale("zh_CN")
	await _later_guide(2)
	TranslationServer.set_locale(original_locale)
	print("RESULT failed=", _failed)
	quit(_failed)

func _later_guide(in_stage: int, in_storage_first: bool = false):
	var battle: LevelActor = load("res://runtime/frontend/scenes/battle.tscn").instantiate()
	battle.level_data = LevelActor.CAMPAIGN[in_stage]
	root.add_child(battle)
	current_scene = battle
	battle.set_process(false)
	while not battle.level:
		await process_frame
	await process_frame
	await process_frame
	var guide: DefenseGuide = battle.get_node("%guide")
	var hud: BattleHud = battle.get_node("%battle_hud")
	_check(not guide.visible and hud.get_node("%log").visible, "briefing before lessons")
	hud.get_node("%sail").pressed.emit()
	_check(guide.visible and battle.speed == 0.0, "paused island lesson")
	await _guided_sites(guide, 5)
	if in_stage == 1:
		_check(guide._target == hud.get_node("%watch"), "crew count before assignment")
		var crew_text: String = guide.get_node("%body").text
		_check(crew_text.contains("/12") and crew_text.begins_with("Helmets") == in_storage_first, "localized crew count")
		guide.get_node("%advance").pressed.emit()
	if not guide._cell or not guide._cell.building:
		_check(false, "missing cannon")
		battle.queue_free()
		await process_frame
		return
	var cannon := guide._cell.building as Cannon
	await _check_focus(guide, battle.get_camera().unproject_position(Vector3(6, 0.5, 5)))
	var panel: Control = battle.get_node("%InspectorPanel")
	if in_stage == 1:
		var priority: OptionButton = panel.get_node("%Priority").get_node("%PriorityOption")
		_check(guide._target == priority, "priority lesson")
		priority.item_selected.emit(2)
		_check(guide._target == priority, "lower priority does not advance")
		priority.item_selected.emit(8)
		_check(cannon.priority == 9, "assign first")
	else:
		var preference: OptionButton = panel.get_node("%AttackPreference").get_node("%PreferenceOption")
		_check(guide._target == preference, "targeting lesson")
		preference.item_selected.emit(3)
		_check(cannon.target_preference == AttackBuilding.TARGET_PREF_STRONGEST, "highest health")
	await _check_focus(guide, panel.get_node("%CloseButton").get_global_rect().get_center())
	_check(not guide.visible and battle.speed == 1.0, "resume after orders")
	var tech := "tools" if in_stage == 1 else "transport"
	if in_stage == 2:
		for i: int in 1200:
			battle.level.tick(0.05)
			if battle.level.gate.wave > 1:
				break
			if i % 60 == 0:
				await process_frame
		_check(battle.level.gate.wave == 2 and battle.speed == 0.0, "first wave unlocks belt research")
	else:
		battle.level.gate.wave_cleared.emit(1, 3)
	if in_storage_first:
		hud._buttons["storage"].pressed.emit()
		hud.get_node("%sail").pressed.emit()
		_check(not guide.visible and battle.speed == 1.0, "storage leaves tool lesson pending")
		battle.level.gate.wave_cleared.emit(2, 3)
	hud._buttons[tech].pressed.emit()
	hud.get_node("%sail").pressed.emit()
	_check(guide.visible and battle.speed == 0.0, "discovery starts practice")
	if in_stage == 1:
		await _guided_sites(guide, 1)
		_check(guide._target == hud.get_node("%axe_icon"), "tool efficiency after shop")
		guide.get_node("%advance").pressed.emit()
	else:
		_check(guide._cell and guide._cell.building is Stockpile, "show magazine before connecting")
		guide.get_node("%advance").pressed.emit()
		await _check_focus(guide, battle.get_node("%build_button").get_global_rect().get_center())
		await process_frame
		await process_frame
		await _check_focus(guide, battle.get_node("%card_cannon").get_global_rect().get_center())
		await _check_focus(guide, battle.get_camera().unproject_position(Vector3(3, 0, 3)))
		_check(guide._target == battle.get_node("%card_conveyor"), "select belt")
		await _check_focus(guide, guide._target.get_global_rect().get_center())
		var mode := battle.mode as BuildingMode
		var gap := Vector2i(3, 4)
		mode._rotate_placement(false)
		_check(not mode._allows_placement(gap) and guide._target == battle.get_node("%rotate_right"), "reject reversed belt")
		await _check_focus(guide, guide._target.get_global_rect().get_center())
		_check(mode._allows_placement(gap) and not mode._allows_placement(Vector2i(4, 4)), "only connected belt")
		await _check_focus(guide, battle.get_camera().unproject_position(Vector3(3, 0, 4)))
		_check(battle.level.map.get_cell(gap).building is Conveyor, "belt installed")
		await _exit_build(battle, guide)
	_check(not guide.visible and battle.speed == 1.0, "resume after discovery")
	if in_stage == 2:
		for i: int in 450:
			battle.level.tick(0.1)
			if guide.visible:
				break
		_check(guide.visible and guide.get_node("%heading").text == "First shell delivered!", "feedback on actual delivery")
		for i: int in 2400:
			battle.level.tick(0.1)
			if battle.level.gate.finished:
				break
			if i % 40 == 0:
				await process_frame
		_check(battle.level.gate.finished and battle.level.gate.lives > 0, "guided supply line wins")
	battle.queue_free()
	await process_frame

func _guided_sites(in_guide: DefenseGuide, in_count: int):
	var battle := in_guide._actor
	await _check_focus(in_guide, battle.get_node("%build_button").get_global_rect().get_center())
	for i: int in in_count:
		await process_frame
		await process_frame
		if in_guide._target is not BuildingCard:
			_check(false, "expected building card %d" % i)
			return
		await _check_focus(in_guide, in_guide._target.get_global_rect().get_center())
		if not in_guide._cell:
			_check(false, "expected site %d" % i)
			return
		var cell := in_guide._cell
		var point := battle.get_camera().unproject_position(Vector3(cell.axis.x, 0, cell.axis.y))
		_check(not battle.get_node("%tray").get_global_rect().has_point(point), "build tray clears site")
		await _check_focus(in_guide, point)
		_check(is_instance_valid(cell.building), "built at %s on screen %s" % [cell.axis, point])
	await _exit_build(battle, in_guide)

func _camera_drag(in_from: Vector2, in_to: Vector2, in_shift: bool = false, in_double: bool = false, in_alt: bool = false):
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT if in_alt else MOUSE_BUTTON_MIDDLE
	button.shift_pressed = in_shift
	button.alt_pressed = in_alt
	button.double_click = in_double
	button.pressed = true
	button.position = in_from
	root.push_input(button, true)
	_check(current_scene._cursor == (Input.CURSOR_MOVE if in_shift else Input.CURSOR_DRAG), "camera gesture cursor")
	var motion := InputEventMouseMotion.new()
	motion.position = in_to
	motion.relative = in_to - in_from
	root.push_input(motion, true)
	button.pressed = false
	button.position = in_to
	root.push_input(button, true)

func _check_orbit(in_camera: CameraController):
	var center := root.get_visible_rect().get_center()
	var focus := in_camera.ground_point_from_screen(center)
	var home := in_camera.global_transform
	for fps: int in [30, 60, 120]:
		for i: int in fps:
			in_camera._keyboard_turn(1.0 / fps, 1.0 if i < 2 else 0.0, 1 if i == 0 else 0)
		_check(absf(in_camera.rotation.y - home.basis.get_euler().y - PI / 4.0) < 0.001, "tap turns 45 degrees at %d fps" % fps)
		in_camera._keyboard_turn(0.5, 0.0, -1)
		_check(in_camera.ground_point_from_screen(center).distance_to(focus) < 0.001 and absf(in_camera.rotation.y - home.basis.get_euler().y) < 0.001, "reverse tap returns to focus")
	in_camera._keyboard_turn(0.5, -1.0, -1)
	var held := in_camera.rotation.y
	in_camera._keyboard_turn(0.1, 0.0, 0)
	_check(held < home.basis.get_euler().y - PI / 4.0 and is_equal_approx(in_camera.rotation.y, held), "hold turns freely without drift")
	in_camera.reset_view()
	var taps: Array[Vector2] = []
	var record := func(in_point: Vector2): taps.append(in_point)
	in_camera.tapped.connect(record)
	var start := center + Vector2(40, 20)
	_camera_drag(start, start + Vector2(160, 65))
	_check(in_camera.rotation.y < home.basis.get_euler().y and in_camera.rotation.x < home.basis.get_euler().x, "middle drag turns and tilts while building")
	_check(in_camera.ground_point_from_screen(center).distance_to(focus) < 0.001, "orbit keeps center tile")
	_check(absf(in_camera.global_position.distance_to(focus) - home.origin.distance_to(focus)) < 0.001, "orbit preserves zoom")
	_camera_drag(center, center + Vector2(0, 600))
	_check(is_equal_approx(rad_to_deg(in_camera.rotation.x), -CameraController.MAX_PITCH), "downward tilt stops before vertical")
	_camera_drag(center, center - Vector2(0, 600))
	_check(is_equal_approx(rad_to_deg(in_camera.rotation.x), -CameraController.MIN_PITCH), "upward tilt stops above horizon")
	_camera_drag(center, center + Vector2(50, 0), true)
	var moved := in_camera.ground_point_from_screen(center)
	_check(moved.distance_to(focus) > 0.01, "shift middle pans")
	_camera_drag(center, center, false, true)
	_check(in_camera.global_basis.is_equal_approx(home.basis) and in_camera.ground_point_from_screen(center).distance_to(moved) < 0.001, "double middle restores orientation in place")
	_camera_drag(center, start, false, false, true)
	_check(not in_camera.global_basis.is_equal_approx(home.basis), "alt left orbits")
	_camera_drag(center, center, false, false, true)
	_check(taps.is_empty(), "orbit never places a building")
	in_camera.tapped.disconnect(record)
	in_camera.reset_view()
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_EQUAL
	root.push_input(key, true)
	in_camera._process(0.2)
	_check(in_camera.global_position.y < home.origin.y and in_camera.ground_point_from_screen(center).distance_to(focus) < 0.001, "keyboard zoom anchors center")
	key.keycode = KEY_KP_SUBTRACT
	root.push_input(key, true)
	in_camera._process(0.6)
	_check(absf(in_camera.global_position.y - home.origin.y) < 0.001, "keypad zoom out")
	in_camera.reset_view()

func _check_replacement(in_battle: LevelActor):
	var data := BuildingData.new()
	data.type = "crossbow"
	var site := Vector2i(4, 3)
	var map := in_battle.level.map
	var tower := map.place_building(site, data)
	var camera := in_battle.get_camera()
	camera._update_viewing_axis()
	_look_away(camera)
	_check(not in_battle.get_building_actor(tower), "ordinary tower recycled")
	in_battle.select_target(tower)
	var actor := in_battle.get_building_actor(tower)
	_check(actor and actor.selected, "selection restores an offscreen tower")
	map.remove_building(site)
	var replacement := map.place_building(site, data)
	_check(not in_battle.get_building_actor(replacement), "replacement does not inherit pin")
	camera.reset_view()
	camera._update_viewing_axis()
	_check(not in_battle.get_building_actor(tower), "stale lookup cannot return replacement")
	_check(not in_battle.get_building_actor(replacement).selected, "replacement starts unselected")
	in_battle.clear_selection()
	_check_adjacent_picks(in_battle, data)

func _check_adjacent_picks(in_battle: LevelActor, in_data: BuildingData):
	var tower := in_battle.level.map.place_building(Vector2i(3, 3), in_data)
	var camera := in_battle.get_camera()
	# These pixels see the back tower through empty space in the front tower's bounds.
	var samples: Array[Vector3] = [Vector3(3.32, 0.4, 3), Vector3(3, 0.12, 3)]
	for i: int in samples.size():
		camera.rotation.y = PI * (3 + i) / 10.0
		camera.global_position = Vector3(3.5, 0, 3) + camera.global_basis.z * (4.0 / camera.global_basis.z.y)
		camera._update_viewing_axis()
		var point := camera.unproject_position(samples[i])
		_check(in_battle.pick_target(point) == tower, "visible tower wins over empty bounds")
	camera.reset_view()
	camera._update_viewing_axis()

func _look_away(in_camera: CameraController):
	var axis := in_camera.global_basis.z
	in_camera.global_position = Vector3(9, 0, 9) + axis * (CameraController.MIN_HEIGHT / axis.y)
	in_camera._update_viewing_axis()

func _build(in_battle: LevelActor, in_guide: DefenseGuide, in_index: int):
	if in_index == 1:
		await process_frame
		await process_frame
		var research: Button = in_battle.get_node("%battle_hud").research_button()
		_check(research and research.is_visible_in_tree(), "research offered")
		var hud := in_battle.get_node("%battle_hud") as BattleHud
		var hint: Rect2 = in_guide.get_node("%panel").get_global_rect()
		var gap: float = hint.position.y - hud.get_node("%dispatch").get_global_rect().end.y
		_check(hud.get_node("%dispatch_text").is_visible_in_tree() and gap >= 0.0 and gap < 60.0, "hint below research description")
		for key: String in ["%defense", "%dispatch"]:
			_check(not hint.intersects(hud.get_node(key).get_global_rect()), "hint clears %s" % key)
		await _check_focus(in_guide, research.get_global_rect().get_center())
		_check(in_battle.level.map.has_blueprint(DefenseGuide.ORDER[in_index]), "blueprint unlocked")
	if in_battle.mode is RoamingMode:
		await _check_focus(in_guide, in_battle.get_node("%build_button").get_global_rect().get_center())
	await process_frame
	await process_frame
	var kind := DefenseGuide.ORDER[in_index]
	var card: Control = in_battle.get_node("%%card_%s" % kind)
	await _check_focus(in_guide, card.get_global_rect().get_center())
	var axis := DefenseGuide.SITES[in_index]
	var mode := in_battle.mode as BuildingMode
	var other := Vector2i(3, 3)
	var point := in_battle.get_camera().unproject_position(Vector3(other.x, 0, other.y))
	_check(in_battle.level.map.can_place_building(other, mode.building_data), "alternate tile normally open")
	mode._update_preview(point)
	_check(not mode._can_place and not mode._preview_holder.visible, "no preview outside guide tile")
	mode.on_tap(point)
	_check(not in_battle.level.map.get_cell(other).building, "reject tap outside guide tile")
	await _check_focus(in_guide, in_battle.get_camera().unproject_position(Vector3(axis.x, 0, axis.y)))
	var building := in_battle.level.map.get_cell(axis).building
	_check(building and building.type == kind and in_battle.speed == 0.0, kind)
	_check(not mode._allows_placement(other), "no extra placement before next guide action")

func _check_status_layout(in_battle: LevelActor):
	var status: Label = in_battle.get_node("%placement_status")
	var tray: Control = in_battle.get_node("%tray")
	var rotate: Control = in_battle.get_node("%rotate_left")
	var original_locale := TranslationServer.get_locale()
	var original_text := status.text
	for locale: String in ["zh_CN", "en"]:
		TranslationServer.set_locale(locale)
		status.text = ""
		await process_frame
		await process_frame
		var baseline := [tray.get_global_rect(), status.get_global_rect(), rotate.get_global_rect()]
		for message: String in ["Ready", "Blocked", "Occupied", ""]:
			status.text = message
			await process_frame
			await process_frame
			_check(baseline == [tray.get_global_rect(), status.get_global_rect(), rotate.get_global_rect()], "stable build tray %s %s" % [locale, message])
	TranslationServer.set_locale(original_locale)
	status.text = original_text
	# Let translated buttons finish layout before sampling the Back target.
	await process_frame
	await process_frame

func _exit_build(in_battle: LevelActor, in_guide: DefenseGuide):
	await _check_focus(in_guide, in_battle.get_node("%back_button").get_global_rect().get_center())

func _lesson(in_guide: DefenseGuide, in_key: String):
	await process_frame
	await process_frame
	var button: Button = in_guide.get_node("%advance")
	_check(button.is_visible_in_tree() and in_guide._target == current_scene.get_node("%battle_hud").get_node(in_key), in_key)
	_check(current_scene.speed == 0.0 and in_guide.get_node("%spotlight").visible, "reading pause")

	var hint: Rect2 = in_guide.get_node("%panel").get_global_rect()
	var defense: Rect2 = current_scene.get_node("%battle_hud").get_node("%defense").get_global_rect()
	_check(not hint.intersects(defense), "lesson clears wave panel")
	_check(hint.position.y - in_guide._target_bounds().end.y < 110.0, "lesson stays near reading")
	_tap(button.get_global_rect().get_center())
