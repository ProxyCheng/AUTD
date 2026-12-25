extends SceneTree

# conveyor regression: pickup / timed transport / delivery / blocking and retry / MULTI-ITEM
# carrying (capacity, spacing, backpressure, conservation) / not draining pure-demand bags,
# plus the Bag/Building transfer capability interface that supports it.
#   <godot.exe> --path <project> --headless --script res://test/conveyor_test.gd
#
# return = number of failed checks (0 = pass).
#
# multi-item model: a belt carries up to Conveyor.CAPACITY items at once, spaced by
# Conveyor.SLOT_SPACING of its progress axis. The front item (index 0, oldest) is the only one
# that can be delivered; a new item enters only once the back item has cleared SLOT_SPACING.
# When the exit is blocked the whole queue piles up at SLOT_SPACING intervals and intake stops
# at CAPACITY (Factorio-style backpressure). _transit (per-item progress/phase) runs parallel
# to the bag (capacity/type/transfer); the two are reconciled from bag.count_changed, so item
# conservation is the central invariant these cases check.
#
# delivery action: the "delivering" phase (and its HANDOFF_SECONDS) is played when the
# downstream is a real BUILDING (stockpile, workshop, main base, ...), and for a belt-to-belt
# hand-off exactly when the two belts' transfer points do not coincide (the receiving belt's
# entrance does not face the sender): the item then hops to the receiver's centre and resumes
# travel from Conveyor.HOP_LANDING_PROGRESS. A geometrically continuous belt-to-belt hand-off
# skips the phase and commits on the arrival frame -- the belts' endpoints coincide on the
# shared cell edge, so the item stays continuous and no FRAMES_HANDOFF delay applies there.
#
# the fixture follows attack_preference_test's approach: Level is added to root => the
# building's _ready runs (bag creation); the map is flattened with MapData, then buildings
# are placed via Map.place_building. The conveyor's in-transit bag is deliberately not
# registered with Logistics, so this test does not need to wire up Logistics.

const DELTA: float = 0.05
# frames to cross one cell + 1: the pickup frame only loads the item and does not count
# toward travel. Derived from Conveyor.CELL_TRAVEL_SECONDS, so changing the belt speed in
# the backend is followed automatically and the test never drifts from the implementation.
const FRAMES_ONE_CELL: int = int(Conveyor.CELL_TRAVEL_SECONDS / DELTA) + 1
# frames needed for the delivery action + 1: the arrival frame only enters the delivery
# phase and does not count toward the action duration.
# Also derived from backend constants, so changing HANDOFF_SECONDS is followed automatically.
# ceili rather than int: 0.3 / 0.05 is 5.999999999999999 in double precision, and truncation
# would be one frame short (delivery not yet committed); frame-by-frame subtraction to 0
# actually takes 7 frames to commit, so round up then +1 to land exactly on the commit frame.
const FRAMES_HANDOFF: int = ceili(Conveyor.HANDOFF_SECONDS / DELTA) + 1
# frames needed for the pickup action + 1: the frame that starts the action only raises the
# phase, it does not count toward the action duration. Derived from the backend constant like
# the others, so changing PICK_SECONDS is followed automatically.
const FRAMES_PICK: int = ceili(Conveyor.PICK_SECONDS / DELTA) + 1
# frames an item needs to clear SLOT_SPACING of the belt (the intake gate). Generous +1 so a
# float-boundary frame never leaves the assertion one short.
const FRAMES_SLOT: int = ceili(Conveyor.SLOT_SPACING * Conveyor.CELL_TRAVEL_SECONDS / DELTA) + 1
# generous window to reach the steady state of a blocked belt (front at the exit, the rest
# queued at SLOT_SPACING, intake stopped at CAPACITY).
const FRAMES_FILL: int = FRAMES_PICK * Conveyor.CAPACITY + FRAMES_ONE_CELL + FRAMES_SLOT * Conveyor.CAPACITY + 30

var failed: int = 0
var level: Level = null

func _build_level() -> Level:
	var lvl := Level.new()
	root.add_child(lvl)
	Level.current = lvl
	var map_data := MapData.new()
	map_data.size = Vector2i(8, 8)
	map_data.cells = []
	for r in range(8):
		var row := CellRowData.new()
		row.cells = []
		for c in range(8):
			var cell := CellData.new()
			var land := LandData.new()
			land.type = "path" if c == 1 and r == 0 else "dirt"
			cell.land = land
			row.cells.append(cell)
		map_data.cells.append(row)
	lvl.map.load_data(map_data)
	return lvl

func _place(in_axis: Vector2i, in_type: String, in_direction: Vector2i) -> Building:
	var bd := BuildingData.new()
	bd.type = in_type
	bd.direction = in_direction
	var building: Building = level.map.place_building(in_axis, bd, true)
	# when running headless --script, SceneTree's root is not ready yet (Level cannot enter
	# the tree) and _ready does not fire automatically; call it once by hand so the building
	# creates its bag through the production path (same intent as workshop_progress_test's
	# manual bag creation).
	building._ready()
	return building

func _run(in_frames: int):
	for i in in_frames:
		level.tick(DELTA)

func _check(in_label: String, in_ok: bool):
	print("CASE ", in_label, " ok=", in_ok)
	if not in_ok:
		failed += 1

func _stock(in_axis: Vector2i) -> Stockpile:
	var pile := _place(in_axis, "stockpile", Vector2i.RIGHT) as Stockpile
	pile.store(1)
	return pile

func _init():
	level = _build_level()
	var source := _place(Vector2i(6, 6), "stockpile", Vector2i.RIGHT) as Stockpile
	var buffer := _place(Vector2i(7, 6), "stockpile", Vector2i.RIGHT) as Stockpile
	_check("new storage starts empty", source.stored_count == 0 and source.set_content_type("stone"))
	source.store(12)
	_check("protect stored goods", not source.set_content_type("axe") and source.stored_count == 12)
	_check("configure buffer", buffer.set_content_type("stone") and buffer.set_policy("collect"))
	level.logistics.tick(DELTA)
	_check("reserve batch and guard switch", buffer.bag.incoming == 5 and not buffer.set_content_type("log"))
	_check("queued hauling shown", level.labor_manager.workload().waiting == 1)
	buffer.set_policy("balanced")
	_check("cancelled hauling removed", level.labor_manager.workload().waiting == 0)
	_check("release unstarted requests", buffer.bag.incoming == 0 and buffer.set_content_type("log"))
	buffer.set_content_type("stone")
	source.set_policy("collect")
	buffer.set_policy("collect")
	level.logistics.tick(DELTA)
	_check("no buffer loops", buffer.bag.incoming == 0)
	source.set_policy("distribute")
	buffer.store(9)
	level.logistics.tick(DELTA)
	_check("only top up missing units", buffer.bag.incoming == 1)
	buffer.bag.set_limit(true, false, 10)
	_check("belt respects pending delivery", not buffer.can_accept("stone"))
	buffer.bag.set_limit(false, false, 0)
	_check("cancel refill opens one belt slot", buffer.bag.incoming == 0 and buffer.can_accept("stone"))
	_check("belt capped", buffer.accept_from(source.bag, "stone", 5) == 1 and not buffer.can_accept("stone"))
	source.bag.set_limit(false, true, 10)
	source.bag.set_limit(true, true, 9)
	_check("worker reserve", source.bag.available_to_provide("stone") == 1)
	_check("belt reserve", source.provide_to(buffer.bag, "stone", 5) == 2 and not source.can_provide("stone"))
	_check("cannot set invalid reserve", not source.bag.set_limit(false, true, -1))
	buffer.set_policy("balanced")
	level.map.remove_building(source.axis)
	level.map.remove_building(buffer.axis)
	_check_dispatch()

	_run_belt_cases()

func _check_dispatch():
	var manager := level.labor_manager
	var tower := _place(Vector2i(6, 6), "crossbow", Vector2i.RIGHT) as Crossbow
	tower.input_bag.set_limit(false, false, 0)
	tower.input_bag.set_limit(true, false, 1)
	_check("tower belt only", not tower.input_bag.is_understocked() and tower.can_accept("arrow"))
	var origin := Bag.new()
	var depot := Bag.new()
	depot.transport_priority = tower.input_bag.transport_priority
	var regular := TransportTask.new(origin, depot, 1, "arrow")
	var ammo := TransportTask.new(origin, tower.input_bag, 1, "arrow")
	var earlier := LaborManager.TaskRecord.new(regular, 0)
	var later := LaborManager.TaskRecord.new(ammo, 1)
	_check("dry tower wins tie", manager._record_comes_first(later, earlier))
	tower.input_bag.add_count(1)
	_check("tower stops at belt target", not tower.can_accept("arrow"))
	_check("restocked tower respects FIFO", manager._record_comes_first(earlier, later))
	tower.priority += 1
	_check("queued delivery follows priority", manager._record_comes_first(later, earlier))
	regular.free()
	ammo.free()
	origin.free()
	depot.free()
	level.map.remove_building(tower.axis)

func _run_belt_cases():

	# ===== 1. single-item source: pick -> cross one cell (2.0s) -> delivery action -> commit =====
	# The fixture holds exactly one item, so capacity never kicks in and
	# this case pins the exact action timeline that existed before multi-item.
	var src := _stock(Vector2i(0, 0))
	var tower := BuildingData.new()
	tower.type = "crossbow"
	_check("road remains closed to towers", not level.map.can_place_building(Vector2i(1, 0), tower))
	var belt := _place(Vector2i(1, 0), "conveyor", Vector2i.RIGHT) as Conveyor
	_check("belt crosses road without replacing terrain", belt and belt.cell.land.type == "path")
	var dst := _stock(Vector2i(2, 0))
	var src_before: int = src.bag.count
	var dst_before: int = dst.bag.count

	_run(1)
	_check("1a empty belt takes one and starts the pickup phase (src -1 / on belt 1 / state=picking / pick_progress=0)",
			belt.bag.count == 1 and src.bag.count == src_before - 1 and belt.state == "picking"
			and is_zero_approx(belt.pick_progress))
	_check("1b progress=0 during the pickup (travel has not started)", is_zero_approx(belt.progress))

	_run(FRAMES_PICK)
	_check("1b2 pickup completes and only then does travel start (state=working / pick_progress=1 / progress=0)",
			belt.state == "working" and is_equal_approx(belt.pick_progress, 1.0)
			and is_zero_approx(belt.progress))

	_run(FRAMES_ONE_CELL - 1)
	_check("1c reaching the exit enters the delivery phase (item still on belt / downstream not increased / progress=1 / deliver_progress=0)",
			belt.state == "delivering" and belt.bag.count == 1 and dst.bag.count == dst_before
			and is_equal_approx(belt.progress, 1.0) and is_zero_approx(belt.deliver_progress))

	_run(FRAMES_HANDOFF)
	_check("1d only on delivery completion does it commit (target +1 / belt empty / state=idle)",
			dst.bag.count == dst_before + 1 and belt.bag.count == 0 and belt.state == "idle")

	# ===== 2. multi-item: a blocked belt fills to CAPACITY, spaced, then stops taking =====
	var src2 := _stock(Vector2i(0, 1))
	src2.store(20)
	var belt2 := _place(Vector2i(1, 1), "conveyor", Vector2i.RIGHT) as Conveyor
	var src2_before: int = src2.bag.count

	_run(FRAMES_FILL)
	_check("2a no output => belt fills to CAPACITY and reports blocked at the exit",
			belt2.bag.count == Conveyor.CAPACITY and belt2.state == "blocked"
			and is_equal_approx(belt2.progress, 1.0))
	_check("2b intake really stopped (source drained by exactly CAPACITY, no item created/lost)",
			src2.bag.count == src2_before - Conveyor.CAPACITY
			and src2.bag.count + belt2.bag.count == src2_before)
	_check("2c the queue is spaced at SLOT_SPACING (front..back), not stacked on one point",
			belt2.get_transit_count() == Conveyor.CAPACITY
			and absf(belt2.get_transit_progress(0) - belt2.get_transit_progress(1) - Conveyor.SLOT_SPACING) < 0.001
			and absf(belt2.get_transit_progress(1) - belt2.get_transit_progress(2) - Conveyor.SLOT_SPACING) < 0.001)
	_check("2d the per-item snapshot reports the source type for every item",
			belt2.get_transit_type(0) == "arrow" and belt2.get_transit_type(2) == "arrow"
			and belt2.get_transit_phase(0) == "travel")

	# ===== 3. supplying the output end resumes delivery, one front item at a time =====
	var dst3 := _stock(Vector2i(2, 1))
	var dst3_before: int = dst3.bag.count
	var total3_before: int = src2.bag.count + belt2.bag.count + dst3.bag.count
	_run(1)
	_check("3a after the output end is supplied the front item first enters the delivery phase",
			belt2.state == "delivering" and dst3.bag.count == dst3_before
			and is_zero_approx(belt2.deliver_progress))
	_run(FRAMES_HANDOFF)
	_check("3b only on delivery completion does the front commit (target +1), conservation holds",
			dst3.bag.count == dst3_before + 1
			and src2.bag.count + belt2.bag.count + dst3.bag.count == total3_before)
	_check("3c the belt is not stuck: it keeps a full queue (refilled) and is no longer blocked",
			belt2.bag.count >= Conveyor.CAPACITY - 1 and belt2.state != "blocked")

	# ===== 4. target full => belt caps at CAPACITY, no item lost =====
	var src4 := _stock(Vector2i(0, 2))
	src4.store(20)
	var belt4 := _place(Vector2i(1, 2), "conveyor", Vector2i.RIGHT) as Conveyor
	var dst4 := _stock(Vector2i(2, 2))
	dst4.store(Stockpile.CAPACITY)
	var total4_before: int = src4.bag.count + dst4.bag.count
	_check("4a target is full", dst4.is_full())
	var dst4_before: int = dst4.bag.count
	_run(FRAMES_FILL)
	_check("4b target full => belt caps at CAPACITY, blocked, target unchanged, no item lost",
			belt4.bag.count == Conveyor.CAPACITY and belt4.state == "blocked"
			and dst4.bag.count == dst4_before
			and src4.bag.count + belt4.bag.count + dst4.bag.count == total4_before)

	# ===== 5. Bag transfer capability predicates (the criteria conveyor take/deliver relies on) =====
	var storage := Bag.new()
	storage.item_type = "arrow"
	storage.max_count = 30
	storage.preferred_min_count = 0
	storage.preferred_max_count = 30
	storage.add_count_of("arrow", 5)
	_check("5a storage type: can provide, available=all stock, highest deposit rank (2)",
			storage.can_provide("arrow") and storage.available_to_provide("arrow") == 5 and storage.deposit_rank("arrow") == 2)
	_check("5b storage type: can accept", storage.can_accept("arrow"))

	var demand := Bag.new()
	demand.item_type = "log"
	demand.max_count = 30
	demand.preferred_min_count = 30
	demand.preferred_max_count = 30
	demand.add_count_of("log", 5)
	_check("5c pure demander: cannot provide (never drained)",
			not demand.can_provide("log") and demand.available_to_provide("log") == 0)
	_check("5d pure demander: can accept, highest deposit rank (2)", demand.can_accept("log") and demand.deposit_rank("log") == 2)

	var supply := Bag.new()
	supply.item_type = "arrow"
	supply.max_count = 30
	supply.preferred_min_count = 0
	supply.preferred_max_count = 0
	supply.add_count_of("arrow", 5)
	_check("5e pure supplier: can provide all, next-highest deposit rank (1)",
			supply.can_provide("arrow") and supply.available_to_provide("arrow") == 5 and supply.deposit_rank("arrow") == 1)

	# ===== 6. Building facade: a belt accepts only when its entrance is clear, never provides =====
	var lone := _place(Vector2i(1, 3), "conveyor", Vector2i.RIGHT) as Conveyor
	var storage_building := _stock(Vector2i(3, 3))
	_check("6a stockpile as a building: can provide and can accept",
			storage_building.can_provide("arrow") and storage_building.can_accept("arrow"))
	_check("6b an empty belt exposes one transfer bag and can accept (must accept even when empty, otherwise chaining breaks)",
			lone.get_transfer_bags().size() == 1 and lone.can_accept("arrow"))
	_check("6c a belt is push-only as a source: it can never provide (no neighbour can suck goods off it)",
			not lone.can_provide("arrow"))

	var src6 := _stock(Vector2i(0, 3))
	_run(1)
	_check("6d while taking in, the entrance is not clear => the belt refuses pushed-in goods",
			lone.bag.count == 1 and lone.state == "picking" and not lone.can_accept("arrow"))
	_run(FRAMES_PICK + FRAMES_SLOT)
	_check("6e once the back item has cleared SLOT_SPACING the belt accepts again (chaining resumes)",
			lone.get_transit_progress(lone.get_transit_count() - 1) >= Conveyor.SLOT_SPACING
			and lone.can_accept("arrow"))

	# ===== 7. aligned belt-to-belt hand-off: instant, no delivery phase =====
	# both belts point the same way, so the receiver's entrance faces the sender and the two
	# transfer points coincide on the shared cell edge; the sender must never show "delivering".
	var src7 := _stock(Vector2i(0, 4))
	src7.store(3)
	var belt7a := _place(Vector2i(1, 4), "conveyor", Vector2i.RIGHT) as Conveyor
	var belt7b := _place(Vector2i(2, 4), "conveyor", Vector2i.RIGHT) as Conveyor
	_check("7a the aligned pair is geometrically continuous (receiver's input faces the sender)",
			belt7b.get_input_direction() == -belt7a.direction)

	var saw_delivering_7: bool = false
	var handed_over_7: bool = false
	for i in FRAMES_PICK + FRAMES_ONE_CELL + 20:
		_run(1)
		if belt7a.state == "delivering":
			saw_delivering_7 = true
		if belt7b.bag.count >= 1:
			handed_over_7 = true
			break
	_check("7b aligned hand-off plays no delivery phase (sender never enters delivering; committed on the arrival frame)",
			handed_over_7 and not saw_delivering_7)
	_check("7c the receiver really started travelling (its item is not delivered in the same frame)",
			belt7b.bag.count >= 1 and belt7b.get_transit_progress(0) < 1.0)

	# ===== 8. misaligned belt-to-belt hand-off: hop through the delivery phase =====
	# the receiver's own direction is DOWN, but its preferred input side is fed by a third belt
	# (T) from the west, so its entrance faces T and NOT the sender S. The two transfer points
	# do not coincide: the sender plays the delivery action and the item hops to the receiver's
	# CENTRE, where travel resumes. The receiver must be empty to accept (a hop lands at the
	# centre, so it would overlap an item already there).
	var belt8t := _place(Vector2i(1, 7), "conveyor", Vector2i.RIGHT) as Conveyor
	var belt8r := _place(Vector2i(2, 7), "conveyor", Vector2i.DOWN) as Conveyor
	var belt8s := _place(Vector2i(3, 7), "conveyor", Vector2i.LEFT) as Conveyor
	var src8 := _stock(Vector2i(4, 7))
	_check("8a the pair is misaligned (receiver's input does not face the sender; it faces the third belt)",
			belt8r.get_input_direction() != -belt8s.direction
			and belt8r.get_input_direction() == Vector2i.LEFT
			and belt8s.get_delivery_target() == belt8r)

	_run(1 + FRAMES_PICK)
	_run(FRAMES_ONE_CELL - 1)
	_check("8b arriving at a misaligned receiver raises the delivery phase on the sender (delivering / item still on S / receiver empty)",
			belt8s.state == "delivering" and belt8s.bag.count == 1 and belt8r.bag.count == 0)

	_run(FRAMES_HANDOFF)
	_check("8c the hop commits at the receiver's centre (receiver has the item / progress=HOP_LANDING_PROGRESS / working / sender idle)",
			belt8r.bag.count == 1 and is_equal_approx(belt8r.progress, Conveyor.HOP_LANDING_PROGRESS)
			and belt8r.state == "working" and belt8s.bag.count == 0 and belt8s.state == "idle")

	_run(2)
	_check("8d the receiver keeps travelling from the centre towards its exit (progress > landing / working / item still on it)",
			belt8r.progress > Conveyor.HOP_LANDING_PROGRESS and belt8r.state == "working"
			and belt8r.bag.count == 1)

	# ===== 9. multi-item conservation across a running chain =====
	# a source, two aligned belts and a sink; over many frames the total item count must never
	# change (no duplication on hand-off, no loss on blocking/abort).
	var src9 := _stock(Vector2i(0, 5))
	src9.store(8)
	var belt9a := _place(Vector2i(1, 5), "conveyor", Vector2i.RIGHT) as Conveyor
	var belt9b := _place(Vector2i(2, 5), "conveyor", Vector2i.RIGHT) as Conveyor
	var dst9 := _stock(Vector2i(3, 5))
	var total9: int = src9.bag.count + dst9.bag.count
	_run(FRAMES_FILL * 2)
	var live_total: int = src9.bag.count + belt9a.bag.count + belt9b.bag.count + dst9.bag.count
	_check("9a whole-chain conservation over a long run (no item created or lost)",
			live_total == total9)
	_check("9b goods really flowed to the sink (the chain is not dead-locked)",
			dst9.bag.count > 0)

	var workshop := _place(Vector2i(5, 0), "crafting_workshop", Vector2i.RIGHT) as Workshop
	var feed := _place(Vector2i(6, 0), "conveyor", Vector2i.RIGHT) as Conveyor
	var cannon := _place(Vector2i(7, 0), "cannon", Vector2i.RIGHT) as Cannon
	var arrows: Bag = workshop.output_bags["arrow"]
	var shells: Bag = workshop.output_bags["cannonball"]
	arrows.add_count(1)
	feed.tick(DELTA)
	_check("10a wait for shells without pulling arrows", arrows.count == 1 and feed.bag.count == 0)
	shells.add_count(1)
	for i: int in FRAMES_FILL:
		feed.tick(DELTA)
	_check("10b deliver matching ammo only", arrows.count == 1 and cannon.input_bag.count == 1 and feed.bag.count == 0)

	storage.free()
	demand.free()
	supply.free()
	Level.current = null
	print("RESULT failed=", failed)
	quit(failed)
