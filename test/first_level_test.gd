class_name FirstLevelTest
extends SceneTree

# Exercise the actual production, hauling, staffing and combat loop.
const PLAN: LevelData = preload("res://runtime/configs/level0.tres")
const CANNON_CELL: Vector2i = Vector2i(6, 3)
var _failed: int = 0
var _rewards: int = 0
var _delivered: int = 0

func _initialize():
	_run.call_deferred()

func _run():
	await _stage_arrows()
	await _construction(1)
	await _construction(5)
	await _follow_road()
	await _simulate(false, 1.0 / 60.0)
	await _simulate(true, 1.0 / 60.0)
	await _simulate(true, 2.0 / 60.0)
	await _simulate(true, 3.0 / 60.0)
	await _later_island(1)
	await _later_island(2)
	await _later_island(2, false)
	print("RESULT failed=", _failed)
	quit(_failed)

func _stage_arrows():
	seed(42)
	var level := Level.new()
	Level.current = level
	root.add_child(level)
	level.map.load_data(PLAN.map)
	var base := MainBase.current.bag
	base.remove_count_of("building_kit", base.count_of("building_kit"))
	var arrows := base.count_of("arrow")
	var data := BuildingData.new()
	data.type = "crossbow"
	var tower := level.map.start_construction(Vector2i(4, 3), data) as Crossbow
	for i: int in 400:
		level.tick(0.05)
	_check(tower.construction and tower.input_bag.count > 0, "arrows arrive before kits")
	_check(tower.progress == 0.0 and tower.state == "idle" and tower.input_bag.count + base.count_of("arrow") == arrows, "unfinished tower stores arrows without loading")
	level.map.remove_building(tower.axis)
	await process_frame
	_check(base.count_of("arrow") == arrows, "cancel returns staged arrows")
	level.free()
	Level.current = null
	await process_frame

func _construction(in_workers: int):
	seed(42)
	var level := Level.new()
	Level.current = level
	root.add_child(level)
	level.map.load_data(PLAN.map)
	while level.room.entities.size() > in_workers:
		level.room.remove_entity(level.room.entities.keys().back())
	var base := MainBase.current.bag
	var data := BuildingData.new()
	data.type = "stockpile"
	var tile := Vector2i(4, 3)
	base.remove_count_of("building_kit", base.count_of("building_kit"))
	base.add_count_of("log", 10)
	base.add_count_of("stone", 10)
	var store := level.map.start_construction(tile, data) as Stockpile
	for i: int in 100:
		level.tick(0.05)
	_check(store.construction and store.construction.progress == 0.0 and not level.logistics.bags.has(store.bag.id), "no materials, no work or storage")
	base.add_count_of("building_kit", 1)
	var peak := 0
	for i: int in 800:
		level.tick(0.05)
		if not store.construction:
			break
		peak = maxi(peak, store.construction.assigned_count())
	_check(peak == mini(3, in_workers), "builder limit with %d available" % in_workers)
	_check(not store.construction and level.logistics.bags.has(store.bag.id) and base.count_of("building_kit") == 0, "paid once and opened")
	base.add_count_of("building_kit", 1)
	var second := level.map.start_construction(Vector2i(3, 3), data)
	for i: int in 600:
		level.tick(0.05)
		if second.construction.progress > 0.0:
			break
	_check(second.construction.progress > 0.0, "partially built")
	level.map.remove_building(second.axis)
	await process_frame
	for i: int in 12:
		level.tick(0.05)
	_check(base.count_of("building_kit") == 1 and level.labor_manager.assigned_count == 0, "cancel returns materials and releases builders")
	var queued := 0
	for axis: Vector2i in level.map.cells:
		if level.map.start_construction(axis, data):
			queued += 1
		if queued == 5:
			break
	_check(queued == 5, "five sites accepted despite limited kits")
	for i: int in 320:
		level.tick(0.05)
	_check(base.count_of("log") == 10 and base.count_of("stone") == 10, "queued sites leave production materials untouched")
	level.free()
	Level.current = null
	await process_frame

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
	var plan := PLAN.duplicate() as LevelData
	plan.starting_tech = ["crossbow", "transport"]
	level.load_data(plan)
	var gate := level.gate
	var road := gate.road
	var crossing := Vector2i(road.sample_baked(road.get_baked_length() * 0.5).round())
	var belt := BuildingData.new()
	belt.type = "conveyor"
	var bridge := level.map.start_construction(crossing, belt)
	_check(bridge is Conveyor, "road accepts elevated construction")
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
	_check(bridge and not bridge.construction and visited.has(crossing), "crew built crossing and enemies passed under it")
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
	var locked := BuildingData.new()
	locked.type = "cannon"
	_check(not level.map.has_blueprint("cannon") and not level.map.research("artillery"), "no early research")
	_check(not level.map.place_building(CANNON_CELL, locked), "cannot build locked cannon")
	_check(level.room.entities.size() == 5, "small starting crew")
	var first_kill := -1.0
	_check(not level.map.get_cell(Vector2i(4, 3)).building, "empty approach")
	_build(level, "crossbow", Vector2i(4, 3))
	var built := false
	var pressure := false
	var peak := 0.0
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
			_check(not level.map.research("production"), "artillery prerequisite")
			_check(level.map.research("artillery"), "research artillery")
			_check(not level.map.research("artillery") and level.map.research_points == 0, "no double spend")
			var data := BuildingData.new()
			data.type = "cannon"
			_check(level.map.can_place_building(CANNON_CELL, data), "cannon site")
			level.map.start_construction(CANNON_CELL, data)
			_check(level.map.available_projects().is_empty(), "production starts on island two")
			built = true
		if gate.finished:
			break
		if i % 60 == 0:
			await process_frame
	_check(first_kill > 15.0 and first_kill < 25.0, "opening kill")
	print("First kill ", first_kill, " Reinforced ", built, " wave ", gate.wave, " peak ", peak, " lives ", gate.lives, " kills ", gate.kills)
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
	in_level.map.start_construction(in_axis, data)

func _on_delivery(in_target: Building, in_type: String):
	if in_target is Cannon and in_type == "cannonball":
		_delivered += 1

func _later_island(in_stage: int, in_feed: bool = true):
	seed(42)
	_delivered = 0
	var level := Level.new()
	root.add_child(level)
	Level.current = level
	level.load_data(LevelActor.CAMPAIGN[in_stage])
	var gate := level.gate
	var quarry := in_stage == 1
	_check(level.room.entities.size() == (12 if quarry else 20), "island crew")
	_check(gate.road and gate.road.get_baked_length() > 12.0, "connected road")
	_check(not level.map.has_blueprint("conveyor"), "transport starts locked")
	_check(level.map.has_blueprint("tool_workshop") != quarry, "prior research carried forward")
	_build(level, "crossbow", Vector2i(5, 4) if quarry else Vector2i(6, 3))
	_build(level, "cannon", Vector2i(6, 5))
	var cannon := level.map.get_cell(Vector2i(6, 5)).building as Cannon
	if quarry:
		cannon.priority = 9
	else:
		cannon.set_target_preference(AttackBuilding.TARGET_PREF_STRONGEST)
	_build(level, "stone_mine", Vector2i(7, 7))
	_build(level, "tree_workshop", Vector2i(7, 8))
	_build(level, "crafting_workshop", Vector2i(6, 7) if quarry else Vector2i(8, 6))
	var sawmill := level.map.get_cell(Vector2i(7, 8)).building as Workshop
	var mine := level.map.get_cell(Vector2i(7, 7)).building as Workshop
	var shop: Workshop = null
	var crafted := false
	var boosted := false
	var wave := 1
	for i: int in 3000:
		level.tick(0.1)
		if shop and not crafted:
			for bag: Bag in shop.output_bags.values():
				if bag.count > 0:
					crafted = true
		if crafted and (sawmill.work_efficiency > 1.0 or mine.work_efficiency > 1.0):
			boosted = true
		if wave != gate.wave:
			wave = gate.wave
			if wave == 2:
				_check(level.map.research_points == 1, "one research point")
				if quarry:
					_check(level.map.available_projects().size() == 2, "choose logistics or tools")
					_check(level.map.research("tools") and not level.map.research("storage"), "one project per point")
					_build(level, "tool_workshop", Vector2i(8, 6))
					shop = level.map.get_cell(Vector2i(8, 6)).building
				else:
					_check(level.map.research("transport"), "research transport")
					var depot := level.map.get_cell(Vector2i(3, 5)).building as Stockpile
					_check(depot.stored_count == 20 and not level.logistics.bags.has(depot.bag.id), "sealed shells await belt")
					_build(level, "cannon", Vector2i(3, 3))
					if in_feed:
						_build(level, "conveyor", Vector2i(3, 4))
						var belt := level.map.get_cell(Vector2i(3, 4)).building as Conveyor
						belt.item_delivered.connect(_on_delivery)
			if wave == 3 and quarry:
				_check(level.map.research("storage"), "second project")
				_build(level, "stockpile", Vector2i(8, 5))
		if gate.finished:
			break
		if i % 50 == 0:
			await process_frame
	print("Island ", in_stage + 1, " lives ", gate.lives, " kills ", gate.kills)
	if quarry:
		_check(crafted and boosted, "tool production and boosted gathering")
	else:
		print("Shells delivered by belt ", _delivered)
		var store := level.map.get_cell(Vector2i(3, 5)).building as Stockpile
		_check(_delivered >= 10 if in_feed else store.stored_count == 20, "forward magazine supply")
	_check(gate.finished and (gate.lives > 0) == in_feed and level.map.available_projects().is_empty(), "island outcome")
	level.queue_free()
	await process_frame
	Level.current = null
