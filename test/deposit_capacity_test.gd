extends SceneTree

# Regression test: a timed transfer must plan only the goods the destination can really take.
#
# Background: ItemTransfer used to be planned for the full requested amount. Every item departed the
# source into the escrow right away, and item_departed is what makes the frontend spawn one flying
# item per unit (its flight window is sized by transfer.amount, see entity_actor.spawn_transfer_flight).
# The destination's capacity was consulted only per item at delivery time, so a full target saw the
# whole load fly out and then snap back to the worker at settle time (the reported bug).
#
# Fix: Bag.acceptable_amount answers "how many of this type can you still take"; ItemTransfer.configure
# clamps the planned amount to it, and the deposit leaves bail out before begin_transfer when nothing
# fits, so a full target ends quietly with no animation at all.
#
#   <godot.exe> --path <project root> --headless --script res://test/deposit_capacity_test.gd
#
# Exit code = number of failures (0 = all passed).

const DELTA: float = 0.05

# Counts begin_transfer calls so the leaves' "nothing fits -> do not even start" bail is directly
# observable: a transfer clamped to zero and no call at all produce the same world state, so only a
# call counter can tell "no transfer was started" from "a transfer was started with nothing in it".
class RecordingLogistics extends Logistics:
	var begin_calls: int = 0

	func begin_transfer(in_source: Bag, in_dest: Bag, in_item_type: String, in_amount: int) -> int:
		begin_calls += 1
		return super.begin_transfer(in_source, in_dest, in_item_type, in_amount)

func _bag(in_item_type: String, in_max_count: int, in_count: int) -> Bag:
	var bag := Bag.new()
	bag.item_type = in_item_type
	bag.max_count = in_max_count
	if in_count > 0:
		bag.add_count_of(in_item_type, in_count)
	return bag

# Hook the per-transfer item_departed signal from transfer_started (the transfer object only exists
# once it starts), so the counts prove how many flights the frontend would have spawned.
func _watch(in_logistics: Logistics, in_started: Array[int], in_departed: Array[int]):
	var on_departed := func(in_index: int): in_departed.append(in_index)
	var on_started := func(in_transfer: ItemTransfer):
		in_started.append(in_transfer.amount)
		in_transfer.item_departed.connect(on_departed)
	in_logistics.transfer_started.connect(on_started)

# Tick the logistics until the transfer reaches a terminal state; the tick budget is derived from
# the transfer's own duration (itself derived from ItemTransfer.PER_ITEM_DURATION), not hardcoded.
func _run(in_logistics: Logistics, in_transfer_id: int) -> ItemTransfer:
	var transfer: ItemTransfer = in_logistics.get_transfer(in_transfer_id)
	var max_ticks: int = int(ceil(transfer.duration / DELTA)) + 10
	var ticks: int = 0
	while transfer.state == ItemTransfer.State.Running and ticks < max_ticks:
		in_logistics.tick(DELTA)
		ticks += 1
	return transfer

func _init():
	var failed: int = 0

	# --- 1. Full destination: the transfer must not start and not a single item may depart. ---
	var full_started: Array[int] = []
	var full_departed: Array[int] = []
	var full_logi := Logistics.new()
	_watch(full_logi, full_started, full_departed)
	var full_src: Bag = _bag("log", 50, 5)
	var full_dst: Bag = _bag("log", 5, 5)
	var full_id: int = full_logi.begin_transfer(full_src, full_dst, "log", 5)
	var full_ok: bool = full_id == -1 and full_started.is_empty() and full_departed.is_empty() \
			and full_src.count == 5 and full_dst.count == 5
	print("CASE full_destination transfer_id=", full_id, " started=", full_started.size(),
			" departed=", full_departed.size(), " src=", full_src.count, " dst=", full_dst.count,
			" ok=", full_ok, " expect=-1/0/0/5/5")
	if not full_ok:
		failed += 1
	full_src.free()
	full_dst.free()
	full_logi.free()

	# --- 2. Partially full destination: exactly the fitting number departs, the rest stays. ---
	var part_started: Array[int] = []
	var part_departed: Array[int] = []
	var part_logi := Logistics.new()
	_watch(part_logi, part_started, part_departed)
	var part_src: Bag = _bag("log", 50, 5)
	var part_dst: Bag = _bag("log", 5, 3)      # room for 2 more
	var part_id: int = part_logi.begin_transfer(part_src, part_dst, "log", 5)
	var part_transfer: ItemTransfer = _run(part_logi, part_id) if part_id >= 0 else null
	var part_planned: int = part_transfer.amount if part_transfer else -1
	var part_duration: float = part_transfer.duration if part_transfer else -1.0
	var part_ok: bool = part_transfer != null \
			and part_transfer.amount == 2 \
			and is_equal_approx(part_transfer.duration, 2.0 * ItemTransfer.PER_ITEM_DURATION) \
			and part_started.size() == 1 and part_departed.size() == 2 \
			and part_src.count == 3 and part_dst.count == 5 \
			and part_transfer.state == ItemTransfer.State.Done \
			and part_transfer.moved == 2 and part_transfer.delivered == 2
	print("CASE partial_destination planned=", part_planned, " duration=", part_duration,
			" started=", part_started.size(), " departed=", part_departed.size(),
			" src=", part_src.count, " dst=", part_dst.count, " ok=", part_ok,
			" expect=2/", 2.0 * ItemTransfer.PER_ITEM_DURATION, "/1/2/3/5")
	if not part_ok:
		failed += 1
	part_src.free()
	part_dst.free()
	part_logi.free()

	# --- 3. Normal destination: everything fits, everything departs and lands. ---
	var norm_started: Array[int] = []
	var norm_departed: Array[int] = []
	var norm_logi := Logistics.new()
	_watch(norm_logi, norm_started, norm_departed)
	var norm_src: Bag = _bag("log", 50, 5)
	var norm_dst: Bag = _bag("log", 5, 0)
	var norm_id: int = norm_logi.begin_transfer(norm_src, norm_dst, "log", 5)
	var norm_transfer: ItemTransfer = _run(norm_logi, norm_id) if norm_id >= 0 else null
	var norm_planned: int = norm_transfer.amount if norm_transfer else -1
	var norm_ok: bool = norm_transfer != null \
			and norm_transfer.amount == 5 \
			and norm_started.size() == 1 and norm_departed.size() == 5 \
			and norm_src.count == 0 and norm_dst.count == 5 \
			and norm_transfer.state == ItemTransfer.State.Done \
			and norm_transfer.delivered == 5
	print("CASE normal_destination planned=", norm_planned, " started=", norm_started.size(),
			" departed=", norm_departed.size(), " src=", norm_src.count, " dst=", norm_dst.count,
			" ok=", norm_ok, " expect=5/1/5/0/5")
	if not norm_ok:
		failed += 1
	norm_src.free()
	norm_dst.free()
	norm_logi.free()

	# --- 4. Deposit leaves: a full target must not even call begin_transfer. ---
	# A recording Logistics replaces the Level's own so "no call" is observable; the leaves resolve
	# it through Level.current (BagTransferTask.begin_transfer).
	var lvl := Level.new()
	var rec := RecordingLogistics.new()
	lvl.logistics = rec
	Level.current = lvl
	var leaf_dst: Bag = _bag("log", 5, 5)      # full
	var labor := Labor.new()
	labor.head_bag = Bag.new()
	labor.head_bag.max_count = Logistics.CARRY_CAPACITY
	labor.head_bag.add_count_of("log", 3)
	labor.hand_bag = Bag.new()
	labor.hand_bag.max_count = 1
	labor.blackboard.set_var(TransportTask.BB_DEST_BAG, leaf_dst)
	labor.blackboard.set_var(TransportTask.BB_ITEM_TYPE, "log")
	var put := PutToBagTask.new()
	put.initialize(labor, labor.blackboard, labor)
	var put_status: int = put.execute(0.0)
	labor.blackboard.set_var(FindDepositBagTask.BB_DEPOSIT_TYPE, "log")
	labor.blackboard.set_var(FindDepositBagTask.BB_DEPOSIT_BAG, leaf_dst)
	var deposit := DepositLoadTask.new()
	deposit.initialize(labor, labor.blackboard, labor)
	var deposit_status: int = deposit.execute(0.0)
	var leaf_ok: bool = put_status == BT.Status.SUCCESS and deposit_status == BT.Status.SUCCESS \
			and rec.begin_calls == 0 and labor.head_bag.count == 3
	print("CASE leaves_skip_when_full put=", put_status, " deposit=", deposit_status,
			" begin_calls=", rec.begin_calls, " head=", labor.head_bag.count, " ok=", leaf_ok,
			" expect=", BT.Status.SUCCESS, "/", BT.Status.SUCCESS, "/0/3")
	if not leaf_ok:
		failed += 1

	# --- 5. Stateful (tool) return: a full bag short-circuits before any transfer. ---
	var tool_dst: Bag = _bag("axe", 1, 1)      # full (one tool already stored)
	labor.hand_bag.add_count_of("axe", 1)      # the worker holds one tool
	labor.blackboard.set_var(ReturnToolTask.BB_RETURN_BAG, tool_dst)
	var calls_before: int = rec.begin_calls
	var ret := ReturnToolTask.new()
	ret.initialize(labor, labor.blackboard, labor)
	var ret_status: int = ret.execute(0.0)
	var tool_ok: bool = ret_status == BT.Status.SUCCESS and rec.begin_calls == calls_before \
			and labor.hand_bag.count == 1
	print("CASE tool_return_skips_when_full status=", ret_status, " begin_calls=",
			rec.begin_calls - calls_before, " hand=", labor.hand_bag.count, " ok=", tool_ok,
			" expect=", BT.Status.SUCCESS, "/0/1")
	if not tool_ok:
		failed += 1

	# --- 6. Tool pickup (stateful, into the worker's hand bag): the worker's bags are multi-type,
	# so the capacity query must accept any type - otherwise the clamp would refuse every tool
	# transfer (this guards the Labor._ready wildcard flags). ---
	var picker := Labor.new()
	# Call _ready directly: the tree's root is not readied yet during SceneTree._init, so add_child
	# would defer it. This still exercises the real Labor bag construction (the point of the case).
	picker._ready()
	var axe_src: Bag = _bag("axe", 10, 1)
	picker.blackboard.set_var(TransportTask.BB_SOURCE_BAG, axe_src)
	picker.blackboard.set_var(TransportTask.BB_ITEM_TYPE, "axe")
	picker.blackboard.set_var(TransportTask.BB_CARRY_AMOUNT, 1)
	var take := TakeFromBagTask.new()
	take.initialize(picker, picker.blackboard, picker)
	var take_status: int = take.execute(0.0)
	var take_ticks: int = 0
	var max_take_ticks: int = int(ceil(ItemTransfer.PER_ITEM_DURATION / DELTA)) + 10
	while take_status == BT.Status.RUNNING and take_ticks < max_take_ticks:
		rec.tick(DELTA)                        # advances the in-flight transfer
		take_status = take.execute(DELTA)
		take_ticks += 1
	var held: Object = picker.hand_bag.peek_state()
	var held_ok: bool = is_instance_valid(held) and held is Tool
	var pickup_ok: bool = take_status == BT.Status.SUCCESS \
			and picker.hand_bag.count_of("axe") == 1 and held_ok and axe_src.count_of("axe") == 0
	print("CASE tool_pickup status=", take_status, " hand=", picker.hand_bag.count_of("axe"),
			" src=", axe_src.count_of("axe"), " held_tool=", held_ok, " ok=", pickup_ok,
			" expect=", BT.Status.SUCCESS, "/1/0/true")
	if not pickup_ok:
		failed += 1
	lvl.labor_manager.unregister_labor(picker)
	picker.head_bag.free()
	picker.hand_bag.free()
	picker.free()
	axe_src.free()

	labor.head_bag.free()
	labor.hand_bag.free()
	labor.free()
	leaf_dst.free()
	tool_dst.free()
	Level.current = null
	lvl.free()
	rec.free()

	print("RESULT failed=", failed)
	quit(failed)
