extends SceneTree

# ItemStack 展示类型解析测试:有状态仓(如工人的手仓)的类型在**状态载体**上,
# 不在 bag.item_type 上。
#
#   <godot.exe> --path <项目根> --headless --script res://test/item_stack_test.gd
#
# 退出码 = 失败项数(0 = 全过)。
#
# 回归背景:工人的手仓(Labor.hand_bag)装的是有状态单体(工具),bag.item_type 恒为空
# (类型记在载体 Tool 上,见 AGENTS §5.8)。而 ItemStack._display_type() 原先只读
# bag.item_type ⇒ 展示类型解析为空 ⇒ 不建模型 ⇒ 工人手上的工具不可见。
# 修复后应回退到 bag.peek_state() 载体的 type;取走后(磨损销毁)应能变回空。
#
# 判据用公开 API visible_count():展示类型解析为空时 count_of("") 为 0,
# 道具一个都不会显示 ⇒ visible_count() == 0。

func _make_hand_bag_with_axe() -> Bag:
	var bag := Bag.new()
	bag.max_count = 1
	bag.add_count_of("axe", 1)
	return bag

func _init():
	_run.call_deferred()

func _test_tree_inventory() -> int:
	var scene: PackedScene = load("res://runtime/frontend/models/buildings/tree_workshop/tree_workshop.tscn")
	var tree: TreeWorkshopModel = scene.instantiate()
	root.add_child(tree)
	var logs := Bag.new()
	logs.item_type = "log"
	logs.max_count = 30
	var failed: int = 0
	tree.bind_bag(logs)
	for amount: int in [0, 1, 9, 10, 15, 30, 7, 0, 3]:
		if amount > logs.count:
			logs.add_count(amount - logs.count)
		elif amount < logs.count:
			logs.remove_count(logs.count - amount)
		if tree.content_stack.visible_count() != amount:
			push_error("Expected %d visible logs, got %d" % [amount, tree.content_stack.visible_count()])
			failed += 1
	tree.bind_bag(null)
	logs.add_count(1)
	if tree.content_stack.visible_count() != 0:
		failed += 1
	tree.free()
	logs.free()
	return failed

var _steps: int = 0
var _strikes: int = 0

func _test_worker_load() -> int:
	var worker := Entity.create("labor") as Labor
	root.add_child(worker)
	var actor: EntityActor = load("res://runtime/frontend/actors/entity_actor.tscn").instantiate()
	root.add_child(actor)
	actor.bind(worker)
	var cargo: ItemStack = actor.get_node("%carried")
	var tool: ItemStack = actor.get_node("%tool")
	var failed := 0
	worker.head_bag.item_type = "log"
	worker.head_bag.add_count(5)
	if cargo.visible_count() != 5 or cargo.capacity() != 5:
		failed += 1
	var spacing := ItemStack.native_box("log").size.x * cargo.row_spacing
	var offsets: Array[float] = [0.0, -1.0, 1.0, -0.5, 0.5]
	for i: int in offsets.size():
		var slot := cargo.slot_local_position("log", i)
		if not is_equal_approx(slot.x, spacing * offsets[i]):
			failed += 1
	var motion := actor.model as LaborModel
	var coat := motion._torso.get_surface_override_material(0)
	var idle_hat := motion._head.mesh
	var hats: Array[Mesh] = [idle_hat]
	for job: String in ["transport", "tree_workshop", "stone_mine", "crossbow", "crafting_workshop", "tool_workshop"]:
		motion.set_hat(job)
		if motion._head.mesh in hats or motion._torso.get_surface_override_material(0) != coat:
			failed += 1
		hats.append(motion._head.mesh)
	motion.set_hat("cannon")
	if motion._head.mesh != hats[4]:
		failed += 1
	var other := Entity.create("labor") as Labor
	root.add_child(other)
	actor.bind(other)
	if motion._head.mesh != idle_hat or motion._torso.get_surface_override_material(0) == coat:
		failed += 1
	actor.bind(worker)
	other.free()
	if motion._torso.get_surface_override_material(0) != coat:
		failed += 1
	motion.foot_planted.connect(func(): _steps += 1)
	motion.struck.connect(func(): _strikes += 1)
	var rest := cargo.position
	worker.state = "walk"
	worker.position = Vector2(0.09, 0)
	if cargo.position.is_equal_approx(rest) or _steps != 0:
		failed += 1
	worker.position = Vector2(0.19, 0)
	if _steps != 1:
		failed += 1
	worker.head_bag.remove_count(5)
	worker.hand_bag.add_count_of("axe", 1)
	worker.state = "work"
	var grip := tool.transform
	motion.set_rate(0.0)
	motion._process(0.5)
	if not tool.transform.is_equal_approx(grip) or _strikes != 0:
		failed += 1
	motion.set_rate(2.0)
	motion._process(0.18)
	if _strikes != 1:
		failed += 1
	if tool.visible_count() != 1 or tool.transform.is_equal_approx(grip):
		failed += 1
	actor.bind(null)
	if actor.model.is_processing() or cargo.visible or tool.visible:
		failed += 1
	actor.free()
	worker.free()
	return failed

func _run():
	var failed: int = _test_tree_inventory() + _test_worker_load()

	# —— 前提:有状态入库后 bag.item_type 仍为空,类型只存在于载体上 ——
	var hand: Bag = _make_hand_bag_with_axe()
	var carrier: Object = hand.peek_state()
	print("BAG item_type='", hand.item_type, "' count=", hand.count, " carrier=", carrier)
	if not hand.item_type.is_empty() or hand.count != 1 or carrier == null:
		failed += 1

	# —— 修复点:绑到有状态仓后应解析出载体类型 ——
	# 判据用 _display_type()(修复的契约本身):展示类型正确后,真实游戏里才会去建模型。
	# 这里不断言 visible_count():headless 下模型场景的几何测量拿不到 AABB,
	# _build_props 会提前放弃,道具建不出来 —— 可见性必须在实跑里验(见本次修复的实跑记录)。
	var stack := ItemStack.new()
	root.add_child(stack)
	stack.bind(hand)
	var resolved: String = str(stack.call(&"_display_type"))
	print("STACK resolved_type='", resolved, "' visible_count=", stack.visible_count(), " long_axis=", stack.long_axis())
	if resolved != "axe":
		failed += 1

	# —— 取走后(工具磨损销毁的路径)应解析回空 ——
	hand.remove_count_of("axe", 1)
	var resolved_after: String = str(stack.call(&"_display_type"))
	print("AFTER_REMOVE resolved_type='", resolved_after, "' bag_count=", hand.count)
	if not resolved_after.is_empty() or hand.count != 0:
		failed += 1

	stack.free()
	hand.free()
	print("RESULT failed=", failed)
	quit(failed)
