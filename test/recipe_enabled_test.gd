extends SceneTree

# Recipe enable regression: the recipe row's check box (Workshop.set_recipe_enabled /
# RecipeData.enabled) must really change production.
#
# Three contracts:
#   1. a disabled recipe is never picked (Workshop._pick_recipe skips it), and everything
#      defaults to enabled;
#   2. disabling the recipe that is mid-production voids the latch and the accumulated work
#      together -- disabling means "this machine does not run that operation", which is
#      stronger than reordering (reordering deliberately does not interrupt the unit in
#      progress), and the leftover must never be credited to another recipe;
#   3. with every recipe disabled the machine needs no worker (_needs_worker is false) and
#      produces nothing; re-enabling resumes production.
# The GUI side pins one more contract: the box defaults to checked, unchecking really lands in
# the backend (through Workshop.set_recipe_enabled), and aligning the box to the recipe state
# must not write back to the backend.
#
#   <godot.exe> --path <project> --headless --script res://test/recipe_enabled_test.gd
#
# exit code = number of failed checks (0 = pass).
#
# Neither the workshops nor the row are ticked by the scene tree: Workshop.tick's manning
# upkeep is guarded by is_inside_tree, so no Level/map pipeline is needed (same approach as
# test/workshop_progress_test.gd). The row is only added under root so its _ready connects the
# check box; _ready runs during add_child, so no frame is awaited -- awaiting process_frame
# from SceneTree._init would never return, because the main loop has not started yet.

const ROW_SCENE_PATH: String = "res://runtime/frontend/ui/workshop_recipe_row.tscn"
const DELTA: float = 0.0333
const WORKLOAD: float = 4.0

var failed: int = 0

func _check(in_label: String, in_ok: bool):
	print("CASE ", in_label, " ok=", in_ok)
	if not in_ok:
		failed += 1

func _make_recipe(in_label: String, in_output: String) -> RecipeData:
	var recipe := RecipeData.new()
	recipe.label = in_label
	recipe.output = in_output
	recipe.workload_per_unit = WORKLOAD
	var stone := RecipeInputData.new()
	stone.item_type = "stone"
	stone.count = 1
	recipe.inputs = [stone]
	return recipe

# a workshop outside the scene tree: two recipes (both eat stone, one makes log, the other
# brick), three bags built by hand and registered -- the equivalent of what _make_bag produces.
# Both recipes share the single stone input bag.
func _make_workshop(in_stones: int) -> Workshop:
	var workshop := Workshop.new()
	workshop.recipes = [_make_recipe("A", "log"), _make_recipe("B", "brick")]
	var stone_bag := Bag.new()
	stone_bag.item_type = "stone"
	stone_bag.max_count = 9
	stone_bag.add_count(in_stones)
	workshop.add_child(stone_bag)
	workshop._bags.append(stone_bag)
	for out_type: String in ["log", "brick"]:
		var bag := Bag.new()
		bag.item_type = out_type
		bag.max_count = 30
		workshop.add_child(bag)
		workshop.output_bags[out_type] = bag
		workshop._bags.append(bag)
	return workshop

# inject in_frames frames of workload (a worker standing at the machine).
func _run(in_workshop: Workshop, in_frames: int):
	for i: int in in_frames:
		in_workshop.work(DELTA)

func _init():
	_run_all()

func _check_issues():
	var machine := _make_workshop(0)
	machine.tick(DELTA)
	_check("missing local input", machine.operation_issue == Workshop.Issue.MissingInput and machine.missing_input == "stone")
	machine._find_input_bag("stone").add_count(2)
	machine.tick(DELTA)
	_check("needs operator", machine.operation_issue == Workshop.Issue.NoOperator)
	machine.output_bags["log"].add_count(30)
	machine.tick(DELTA)
	_check("fallback recipe available", machine.operation_issue == Workshop.Issue.NoOperator)
	machine.work(DELTA)
	_check("working", machine.operation_issue == Workshop.Issue.None)
	machine.output_bags["brick"].add_count(30)
	machine.tick(DELTA)
	_check("latched output full", machine.operation_issue == Workshop.Issue.OutputFull)
	machine.set_recipe_enabled(0, false)
	machine.set_recipe_enabled(1, false)
	_check("disabled by player", machine.operation_issue == Workshop.Issue.Disabled)
	machine.free()

func _run_all():
	_check_issues()
	# ===== 1. all enabled by default: the first recipe is picked =====
	var ws: Workshop = _make_workshop(3)
	_check("default_all_enabled", ws.recipes[0].enabled and ws.recipes[1].enabled)
	_check("pick_first_when_all_enabled", ws._pick_recipe() == ws.recipes[0])

	# ===== 2. disable the first => it is skipped, the second is picked =====
	ws.set_recipe_enabled(0, false)
	_check("disable_first_skips_it", ws._pick_recipe() == ws.recipes[1])
	_check("still_needs_worker_while_second_enabled", ws._needs_worker())

	# ===== 3. both disabled => no worker needed, nothing produced =====
	ws.set_recipe_enabled(1, false)
	_check("all_disabled_needs_no_worker", not ws._needs_worker())
	_run(ws, 200)
	_check("all_disabled_produces_nothing",
			ws.output_bags["log"].count == 0 and ws.output_bags["brick"].count == 0)
	_check("all_disabled_active_recipe_null", ws.active_recipe == null)

	# ===== 4. re-enable the second => production resumes =====
	ws.set_recipe_enabled(1, true)
	_run(ws, 200)
	_check("re_enabled_produces", ws.output_bags["brick"].count == 1)
	_check("re_enabled_needs_worker", ws._needs_worker())
	ws.free()

	# ===== 5. disabling the unit in progress: latch and accumulated work both go =====
	var mid: Workshop = _make_workshop(3)
	mid.work(WORKLOAD * 0.5)
	_check("mid_progress_half", is_equal_approx(mid.progress, 0.5))
	_check("mid_locked_recipe_is_first", mid._unit_recipe == mid.recipes[0])
	mid.set_recipe_enabled(0, false)
	_check("disable_inflight_clears_lock", mid._unit_recipe == null)
	_check("disable_inflight_clears_accum", is_zero_approx(mid.work_accum))
	_check("disable_inflight_zeroes_progress", is_zero_approx(mid.progress))
	# keep injecting: the disabled log recipe never produces, and the workload goes to the
	# still-enabled brick recipe, accumulating from scratch
	_run(mid, 200)
	_check("disabled_recipe_never_produces", mid.output_bags["log"].count == 0)
	_check("other_recipe_takes_over", mid.output_bags["brick"].count == 1)
	mid.free()

	# ===== 6. an out-of-range index is a safe no-op =====
	var bounds: Workshop = _make_workshop(1)
	bounds.set_recipe_enabled(-1, false)
	bounds.set_recipe_enabled(99, false)
	_check("out_of_range_is_noop", bounds.recipes[0].enabled and bounds.recipes[1].enabled)
	bounds.free()

	# ===== 7. bags are assembled regardless of enabled (re-enabling must find its bag) =====
	var bags: Workshop = _make_workshop(1)
	bags.set_recipe_enabled(0, false)
	bags.set_recipe_enabled(1, false)
	_check("output_types_collected_regardless_of_enabled", bags._collect_output_types().size() == 2)
	bags.free()

	# ===== 8. GUI: the box defaults to checked, unchecking lands in the backend, and
	#          aligning it programmatically does not write back =====
	var row: WorkshopRecipeRow = (load(ROW_SCENE_PATH) as PackedScene).instantiate()
	root.add_child(row)
	# when running headless --script, SceneTree's root is not ready yet and _ready does not fire
	# automatically (the main loop has not started), so the row would never connect its check
	# box; call it once by hand, the same intent as conveyor_test.gd calling building._ready().
	# The row guards the connection with is_connected, so this stays idempotent.
	row._ready()
	var box: CheckBox = row.get_node_or_null("Layout/Header/Enabled") as CheckBox
	if box == null:
		_check("gui_box_present", false)
	else:
		_check("gui_box_present", true)
		var gui_ws: Workshop = _make_workshop(1)
		row.setup(gui_ws.recipes[0], 0, gui_ws, false)
		_check("gui_box_matches_recipe", box.button_pressed)
		box.button_pressed = false          # simulate the user unchecking it
		_check("gui_uncheck_writes_backend", not gui_ws.recipes[0].enabled)
		# a disabled row dims its content section, keeping the box and the name readable
		var items: CanvasItem = row.get_node_or_null("Layout/Items") as CanvasItem
		_check("gui_disabled_dims_content", items != null and items.modulate.a < 1.0)
		row.setup(gui_ws.recipes[1], 1, gui_ws, false)   # rebind to the still-enabled one
		_check("gui_resync_checked", box.button_pressed)
		_check("gui_resync_does_not_write", gui_ws.recipes[1].enabled)
		gui_ws.free()
	row.free()

	print("RESULT failed=", failed)
	quit(failed)
