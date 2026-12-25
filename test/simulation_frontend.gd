class_name SimulationFrontend
extends SceneTree

# One process owns one Level. All commands go through the same simulation as the game.
var _level: Level = null
var _stage: int = 1
var _seconds: int = 180
var _seed: int = 42
var _expected: String = ""
var _tick: int = 0
var _commands: Array[PackedStringArray] = []
var _observed: Array[Vector2i] = []

func _initialize():
	_run.call_deferred()

func _parse(in_arg: String) -> bool:
	var pair := in_arg.split("=", true, 1)
	if pair.size() != 2:
		return false
	var value := pair[1]
	match pair[0]:
		"--stage":
			_stage = value.to_int()
			return value.is_valid_int() and _stage >= 1 and _stage <= 3
		"--seconds":
			_seconds = value.to_int()
			return value.is_valid_int() and _seconds > 0 and _seconds <= 3600
		"--seed":
			_seed = value.to_int()
			return value.is_valid_int()
		"--expect":
			_expected = value
			return value in ["win", "loss", "running"]
		"--at", "--wave":
			var fields := value.split(",")
			if fields.size() < 2 or not fields[0].is_valid_int() or fields[0].to_int() < 0:
				return false
			if pair[0] == "--wave" and fields[0].to_int() == 0:
				return false
			fields.insert(0, pair[0])
			_commands.append(fields)
			return true
	return false

func _execute(in_fields: PackedStringArray) -> bool:
	var map := _level.map
	var action := in_fields[2]
	if action == "snapshot":
		return in_fields.size() == 3
	if action == "research":
		return in_fields.size() == 4 and map.research(in_fields[3])
	if in_fields.size() < 5 or not in_fields[3].is_valid_int() or not in_fields[4].is_valid_int():
		return false
	var axis := Vector2i(in_fields[3].to_int(), in_fields[4].to_int())
	var cell := map.get_cell(axis)
	if not cell:
		return false
	match action:
		"limit":
			if not cell.building or in_fields.size() != 9 or not in_fields[8].is_valid_int():
				return false
			if in_fields[6] not in ["belt", "worker"] or in_fields[7] not in ["fill", "keep"]:
				return false
			for bag: Bag in cell.building.get_transfer_bags():
				if bag.item_type == in_fields[5]:
					return bag.set_limit(in_fields[6] == "belt", in_fields[7] == "keep", in_fields[8].to_int())
			return false
		"goods", "policy":
			var pile := cell.building as Stockpile
			if not pile or in_fields.size() != 6:
				return false
			return pile.set_policy(in_fields[5]) if action == "policy" else pile.set_content_type(in_fields[5])
		"build":
			if in_fields.size() != 6:
				return false
			var data := BuildingData.new()
			data.type = in_fields[5]
			if not map.start_construction(axis, data):
				return false
			if not _observed.has(axis):
				_observed.append(axis)
			cell.building.construction_finished.connect(_report.bind("completed", in_fields), CONNECT_ONE_SHOT)
			return true
		"cancel":
			if in_fields.size() != 5 or not cell.building or not cell.building.construction:
				return false
			map.remove_building(axis)
			return true
		"priority":
			if in_fields.size() != 6 or not cell.building or not in_fields[5].is_valid_int():
				return false
			var value := in_fields[5].to_int()
			if value < Building.MIN_PRIORITY or value > Building.MAX_PRIORITY:
				return false
			cell.building.priority = value
			return true
	return false

func _report(in_event: String, in_command: PackedStringArray = PackedStringArray()):
	var gate := _level.gate
	var sites: Array[Dictionary] = []
	for axis: Vector2i in _observed:
		var building := _level.map.get_cell(axis).building
		if not building:
			continue
		var site := building.construction
		sites.append({
			"x": axis.x, "z": axis.y, "type": building.type, "priority": building.priority,
			"progress": site.progress if site else 1.0, "builders": site.assigned_count() if site else 0,
			"ammo": building.input_bag.count if building is Turret else null,
			"goods": building.content_type if building is Stockpile else null,
			"policy": building.policy if building is Stockpile else null,
			"stock": building.stored_count if building is Stockpile else null,
		})
	var inventory: Dictionary[String, int] = {} # Item type to units at the base, excluding cargo.
	for item: BagItem in MainBase.current.bag.items:
		inventory[item.item_type] = MainBase.current.bag.count_of(item.item_type)
	print("AUTD ", JSON.stringify({
		"event": in_event, "command": in_command, "stage": _stage, "seed": _seed,
		"time": _tick * Level.WAVE_STEP, "wave": gate.wave, "lives": gate.lives,
		"kills": gate.kills, "assigned": _level.labor_manager.assigned_count,
		"crew": _level.labor_manager.workload(),
		"research": _level.map.research_points, "base": inventory, "buildings": sites,
	}))

func _run():
	for arg: String in OS.get_cmdline_user_args():
		if not _parse(arg):
			print("AUTD ", JSON.stringify({"event": "invalid_argument", "argument": arg}))
			quit(2)
			return
	seed(_seed)
	_level = Level.new()
	Level.current = _level
	root.add_child(_level)
	_level.load_data(load("res://runtime/configs/level%d.tres" % (_stage - 1)))
	var gate := _level.gate
	var wave := 0
	var end_tick := roundi(_seconds / Level.WAVE_STEP)
	var code := 0
	while not gate.finished:
		if wave != gate.wave:
			wave = gate.wave
			_report("wave")
		var index := 0
		while index < _commands.size():
			var fields := _commands[index]
			var when := fields[1].to_int()
			var due := wave >= when if fields[0] == "--wave" else _tick >= roundi(when / Level.WAVE_STEP)
			if not due:
				index += 1
				continue
			_commands.remove_at(index)
			if not _execute(fields):
				_report("rejected", fields)
				code = 2
				break
			_report("applied", fields)
		if code or _tick >= end_tick:
			break
		_tick += 1
		_level.tick(Level.WAVE_STEP)
		if _tick % 120 == 0:
			await process_frame
	if code == 0:
		var outcome := "running"
		if gate.finished:
			outcome = "win" if gate.lives > 0 else "loss"
		_report(outcome)
		if not _expected.is_empty() and outcome != _expected:
			code = 1
		if not _commands.is_empty():
			_report("unreached", _commands[0])
			code = 2
	_level.queue_free()
	await process_frame
	Level.current = null
	MainBase.current = null
	quit(code)
