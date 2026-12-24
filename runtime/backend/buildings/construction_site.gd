class_name ConstructionSite
extends Workshop

# A temporary workshop attached to the planned building, never a map tile.
# Blueprint -> logs, stone, worker-seconds.
const COSTS: Dictionary[String, Vector3i] = {
	"crossbow": Vector3i(2, 0, 6),
	"cannon": Vector3i(1, 2, 6),
	"tree_workshop": Vector3i(0, 1, 4),
	"stone_mine": Vector3i(1, 0, 4),
	"crafting_workshop": Vector3i(2, 1, 6),
	"tool_workshop": Vector3i(2, 1, 6),
	"stockpile": Vector3i(1, 0, 3),
	"conveyor": Vector3i(0, 1, 3),
}
const POSTS: Array[Vector2] = [Vector2(0.4, 0.4), Vector2(-0.4, 0.4), Vector2(0.4, -0.4)]
var _jobs: Array[ManBuildingTask] = []
var _assigned: int = 0
signal staffing_changed()

func assigned_count() -> int:
	return _assigned

func _on_assigned_count_changed():
	var count := 0
	var manager := _get_manager()
	for job: ManBuildingTask in _jobs:
		if is_instance_valid(job) and manager.has_assigned_workers(job):
			count += 1
	if _assigned == count:
		return
	_assigned = count
	staffing_changed.emit()

func _ready():
	var cost := COSTS[type]
	var recipe := RecipeData.new()
	recipe.workload_per_unit = cost.z
	recipe.output = ""
	for kind: String in ["log", "stone"]:
		var amount := cost.x if kind == "log" else cost.y
		if amount > 0:
			var input := RecipeInputData.new()
			input.item_type = kind
			input.count = amount
			recipe.inputs.append(input)
	recipes = [recipe]
	_jobs.resize(POSTS.size())
	super._ready()
	_get_manager().assigned_count_changed.connect(_on_assigned_count_changed)

func _exit_tree():
	var manager := _get_manager()
	if is_instance_valid(manager) and manager.assigned_count_changed.is_connected(_on_assigned_count_changed):
		manager.assigned_count_changed.disconnect(_on_assigned_count_changed)
	super._exit_tree()

func _setup_bags():
	for input: RecipeInputData in recipes[0].inputs:
		_make_bag("Site_%s" % input.item_type, input.item_type, input.count, true, manning_priority())

func manning_priority() -> int:
	# One-time deliveries precede an equal-priority factory's recurring refills.
	return priority + 1

func _maintain_manning():
	var manager := _get_manager()
	if not manager or progress >= 1.0 or not _selected_recipe():
		return
	# Separate orders let a lone worker start before help is available.
	for i: int in _jobs.size():
		var job := _jobs[i]
		if is_instance_valid(job) and not job.is_queued_for_deletion():
			if job.priority != priority and not manager.has_assigned_workers(job):
				manager.cancel_task(job)
			else:
				continue
		_jobs[i] = ManBuildingTask.new(self, Vector2(axis) + POSTS[i], 1, priority)
		manager.register_task(_jobs[i])

func _cancel_worker_request():
	var manager := _get_manager()
	if is_instance_valid(manager):
		for job: ManBuildingTask in _jobs:
			if is_instance_valid(job) and not job.is_queued_for_deletion():
				manager.cancel_task(job)
	_jobs.clear()

func _apply_workload(in_workload: float):
	if is_work_done():
		return
	work_accum += in_workload
	progress = minf(1.0, work_accum / recipes[0].workload_per_unit)

func is_work_done() -> bool:
	return is_equal_approx(progress, 1.0)

func finish(in_cancelled: bool = false):
	# Stop transport requests before emptying the exact-size input bags.
	_cancel_worker_request()
	for bag: Bag in _bags:
		_get_logistics().unregister_bag(bag.id)
	if in_cancelled:
		for bag: Bag in _bags:
			if bag.count > 0 and is_instance_valid(MainBase.current):
				bag.move_to(MainBase.current.bag, bag.item_type, bag.count)
	else:
		var paid := _consume_inputs_for(recipes[0])
		assert(paid, "Construction must retain its materials until completion")
	_bags.clear()
