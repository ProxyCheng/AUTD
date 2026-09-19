class_name Conveyor
extends Building

# Conveyor: single cell, single item in-transit buffer. Each tick takes one item from the
# "input end" (axis - direction) neighbour, carries it on the belt surface for
# CELL_TRAVEL_SECONDS seconds, then delivers it to the "output end" (axis + direction)
# neighbour; if it cannot deliver it blocks (state = "blocked") and retries every frame --
# while one item has not been sent on it never takes the next one, so the whole line is
# blocking (like a Factorio belt, it backs up when full).
#
# direction comes from BuildingData.direction (grid vector, the model front -Z faces it) =
# output direction; so input end = axis - direction, output end = axis + direction. The
# player steps it 90 degrees at placement time with rotate_building_left /
# rotate_building_right (see BuildingMode).
#
# both take and deliver go through Building's transfer capability interface (provide_to /
# accept_from), sharing the same Bag criteria as worker hauling: storage types like the
# stockpile (can store and can provide) can be taken from, workshop input bags (pure
# demanders) are never drained.
# the output end may be another conveyor -- its in-transit buffer is exposed via
# get_transfer_bags and it can accept as long as it is not full.
#
# presentation contract (section 5.4):
#   state    "idle" (empty, waiting to take) / "working" (in transit) / "blocked" (cannot deliver, stuck)
#   state    "picking" = the belt is taking an item out of the input-end neighbour (pickup
#            action). The item is already in this bag the moment the action starts (see
#            _try_extract), so this phase has no mid-action failure.
#   state    "delivering" = the item has reached the belt exit and is being "handed" to the
#            downstream (delivery action). A belt-to-belt hand-off only raises this phase when
#            the two belts' transfer points do not coincide (see _try_deliver): the item then
#            hops to the receiving belt's centre (HOP_LANDING_PROGRESS) and resumes travel from
#            there. When the points do coincide the hand-off is instant and continuous, so no
#            action is played and a full line is not stalled per item.
#   progress [0,1] travel progress, 0 = just picked up, 1 = should deliver; after arriving it
#            stays at 1 until delivered
#   pick_progress [0,1] pickup action progress, 0 = just started taking, 1 = taken and should
#            start travelling; only meaningful during "picking"
#   deliver_progress [0,1] delivery action progress, 0 = just started handing, 1 = handed and
#            should commit; only meaningful during "delivering"
#   the payload hangs on its own bag, frontend mirrors it via get_display_bag() (section 5.5)

# time (seconds) for one item to cross one cell. Reciprocal of ConveyorModel.DEFAULT_SPEED
# (one cell = 1 unit): the belt cleats move at the same speed as the item, so changing this
# means changing that constant too.
const CELL_TRAVEL_SECONDS: float = 2.0

# travel progress a belt-to-belt hop lands at: the receiving belt's centre, half a cell in.
# Backend side of the contract shared with the frontend hop landing point -- BuildingActor asks
# the receiving model for get_belt_pose(HOP_LANDING_PROGRESS, held_type), so the pose the item
# lands on is exactly where the receiver resumes travelling from. The backend cannot read the
# frontend constant (section 1), so this value is the pair of that query, the same way
# CELL_TRAVEL_SECONDS is documented as the pair of ConveyorModel.DEFAULT_SPEED.
const HOP_LANDING_PROGRESS: float = 0.5

# in-transit buffer capacity: only one item at a time.
const CAPACITY: int = 1

# emitted when the derived input side changes, i.e. a neighbour was built or removed. The
# frontend follows this to re-pick the straight / 90-degree-turn model, so it never polls.
signal input_direction_changed()

# last input side reported by input_direction_changed (change detection only, section 5.4:
# the value itself is derived, this is just the guard so the signal only fires on a change).
var _input_direction: Vector2i = Vector2i.ZERO

# delivery action duration (seconds): after the item reaches the belt exit, this is the time
# spent "handing" it to the downstream neighbour. Same order of magnitude as a worker
# dropping goods (ItemTransfer.PER_ITEM_DURATION), so "delivery" reads as an action and not
# a teleport.
const HANDOFF_SECONDS: float = 0.3

# pickup action duration (seconds): the time spent taking an item out of the input-end
# neighbour and bringing it onto the belt surface. Same order of magnitude as a worker picking
# goods up (ItemTransfer.PER_ITEM_DURATION), so the pickup reads as an action, not a teleport.
const PICK_SECONDS: float = 0.3

# in-transit buffer. Deliberately **not registered with Logistics** -- it is only the
# conveyor's internal buffer, not a logistics supply/demand node; if registered it would be
# treated as a pickup source / deposit point and fight the conveyor's own take/deliver logic.
var bag: Bag = null

# remaining travel time (seconds); > 0 means an item is on the belt and moving.
var _travel_left: float = 0.0

# remaining delivery time (seconds); > 0 means we are in the "delivering" phase.
var _handoff_left: float = 0.0

# remaining pickup time (seconds); > 0 means we are in the "picking" phase.
var _pick_left: float = 0.0

# delivery action progress [0,1] (section 5.4 contract: the data layer only emits normalized
# values). It is this building's **second** progress -- belt travel is still expressed by
# progress, kept separate, for the same reason as Turret.load_progress (different phases of
# the same building each get their own).
var deliver_progress: float = 0.0:
	get:
		return deliver_progress
	set(in_progress):
		if is_equal_approx(in_progress, deliver_progress):
			return
		deliver_progress = in_progress
		deliver_progress_changed.emit()
signal deliver_progress_changed()

# pickup action progress [0,1] (section 5.4 contract: the data layer only emits normalized
# values). This is the building's third progress -- belt travel is progress, handing out is
# deliver_progress, taking in is this one -- for the same reason as Turret.load_progress
# (different phases of one building each get their own).
var pick_progress: float = 0.0:
	get:
		return pick_progress
	set(in_progress):
		if is_equal_approx(in_progress, pick_progress):
			return
		pick_progress = in_progress
		pick_progress_changed.emit()
signal pick_progress_changed()

func _ready():
	bag = Bag.new()
	bag.name = "Bag"
	bag.max_count = CAPACITY
	# wildcard: the conveyor does not restrict cargo type, and item_type is empty when idle --
	# without the wildcard, can_accept(any type) would be false due to the type mismatch and
	# the downstream could never accept goods (chaining would break outright).
	bag.accepts_any_type = true
	# accept only, never provide: the in-transit bag only accepts goods **pushed in** by the
	# upstream, and is never drained as a source by another conveyor. Otherwise the downstream
	# would "suck" the item away on the very frame the upstream picks it up -- the item would
	# effectively teleport, the upstream belt travel would be wasted, and the flow would be
	# wrong. This belt's own delivery goes through Bag.move_to (not can_provide), so it is
	# unaffected.
	bag.preferred_min_count = CAPACITY
	bag.preferred_max_count = CAPACITY
	# cell is injected by Map.place_building before add_child, so it is available in _ready;
	# when manually new'd in tests and not attached to a cell, fall back to the origin.
	bag.access_position = Vector2(axis) if cell else Vector2.ZERO
	add_child(bag)
	bag.owner = owner
	bag.count_changed.connect(_on_hold_changed)
	# seed the change guard so the first tick does not report a spurious connection change
	_input_direction = get_input_direction()

# the payload is given to the frontend mirror (ItemStack), see section 5.5.
func get_display_bag() -> Bag:
	return bag

# the in-transit buffer takes part in hauling: other conveyors (or the building capability
# interface) use this to push goods in -- it can accept as long as it is not full.
# note this only affects Building's capability interface, Logistics cannot see it (this bag
# is not registered).
func get_transfer_bags() -> Array[Bag]:
	var bags: Array[Bag] = [bag]
	return bags

# -- connections (input side) ---------------------------------------------------------------
# Which side this belt takes goods from. A straight belt takes from the side opposite its
# output; a belt sitting on a corner takes from a perpendicular side instead -- the upstream
# conveyor that pushes into this cell. Derived from the neighbours on every query and never
# stored (section 5.4: a derived value is a read-only getter over the source of truth), so the
# answer follows the layout as it is built and torn down.
#
# It also decides which model the frontend draws (straight piece or 90-degree turn) and which
# way that turn faces, so the rule lives here once and the presentation layer only reads it.

# the input side a conveyor at in_axis with output in_direction would have. Static so the
# placement preview can ask about a cell that does not hold a belt yet -- the same reason
# Building.create derives its script path from the type (section 5.2: the rule lives with the
# type, not in the UI).
static func input_direction_at(in_map: Map, in_axis: Vector2i, in_direction: Vector2i) -> Vector2i:
	var straight: Vector2i = -in_direction
	if _side_feeds(in_map, in_axis, straight):
		return straight
	# corner: the upstream belt sits on one of the two perpendicular sides. Checked in a fixed
	# order so an ambiguous cell (fed from both sides) still answers deterministically.
	for side: Vector2i in [Vector2i(-in_direction.y, in_direction.x), Vector2i(in_direction.y, -in_direction.x)]:
		if _side_feeds(in_map, in_axis, side):
			return side
	return straight

# whether the neighbour at in_axis + in_side feeds this cell: a conveyor aimed at us (it
# outputs into this cell), or a building that can give goods (stockpile, workshop output...).
static func _side_feeds(in_map: Map, in_axis: Vector2i, in_side: Vector2i) -> bool:
	if not in_map:
		return false
	var cell: Cell = in_map.get_cell(in_axis + in_side)
	if not cell or not cell.building:
		return false
	var neighbour: Building = cell.building
	if neighbour is Conveyor:
		return neighbour.direction == -in_side
	return neighbour.can_provide("")

# this belt's input side (grid vector). Falls back to the straight answer when the cell/map is
# not wired up yet (manually new'd in tests).
func get_input_direction() -> Vector2i:
	if not cell or not Level.current or not Level.current.map:
		return -direction
	return input_direction_at(Level.current.map, axis, direction)

# emit only when the derived input side actually changes (a neighbour was built or removed).
# Kept in tick rather than polled by the frontend: the model shape follows this signal.
func _refresh_input_direction():
	if not cell:
		return
	var current: Vector2i = get_input_direction()
	if current == _input_direction:
		return
	_input_direction = current
	input_direction_changed.emit()

func tick(in_delta: float):
	_refresh_input_direction()
	if not bag:
		return
	if bag.count <= 0:
		_try_extract()
		return
	if state == "picking":
		_tick_pick(in_delta)
		return
	if state == "delivering":
		_tick_delivery(in_delta)
		return
	_travel_left = maxf(_travel_left - in_delta, 0.0)
	progress = clampf(1.0 - _travel_left / CELL_TRAVEL_SECONDS, 0.0, 1.0)
	if _travel_left > 0.0:
		state = "working"
		return
	_try_deliver()

# empty: take one item from the input-end neighbour (any type; the other side picks the type it
# has and can provide) and play the pickup action.
# The phase is raised BEFORE provide_to on purpose: that call fires count_changed synchronously
# (see _on_hold_changed), and at that moment this belt must already know the item is one it took
# itself -- otherwise it would be mistaken for goods pushed in by an upstream conveyor and the
# whole pickup action would be skipped.
func _try_extract():
	var source: Building = _neighbour(get_input_direction())
	if source == null or not source.can_provide(""):
		state = "idle"
		progress = 0.0
		return
	_pick_left = PICK_SECONDS
	pick_progress = 0.0
	state = "picking"
	if source.provide_to(bag, "", 1) <= 0:
		# nothing actually moved (the source was drained concurrently): drop the phase
		pick_progress = 0.0
		state = "idle"
		progress = 0.0

# advance the pickup action. The item entered this bag the moment the action began, so there is
# no mid-action failure to handle and the action always runs to completion. Only when it does
# does the belt travel start -- which is why the belt visibly pauses while the item is brought
# on. progress is pinned to 1 first so the presentation layer's animation lands exactly on its
# endpoint before the state changes (same convention as Turret.load_progress).
func _tick_pick(in_delta: float):
	_pick_left = maxf(_pick_left - in_delta, 0.0)
	pick_progress = 1.0 - _pick_left / PICK_SECONDS
	if _pick_left > 0.0:
		return
	pick_progress = 1.0
	_travel_left = CELL_TRAVEL_SECONDS
	progress = 0.0
	state = "working"

# in-transit buffer count changed: whether the item was taken by this belt itself
# (_try_extract) or pushed in by an upstream conveyor, it is all settled here -- both start
# the timer and fix the display type.
#   * start the timer: without it, the pushed-in item would be delivered directly on the same
#     frame because _travel_left is still 0, skipping the whole transport.
#   * display type: the frontend ItemStack uses bag.item_type to decide what to draw. If it
#     were only written on the pickup path, a belt that got its item "pushed in" would always
#     have an empty item_type and could not draw the item (observed: in a full loop only the
#     belt fed by the stockpile could show an item).
func _on_hold_changed():
	if bag.count <= 0:
		return
	if bag.item_type.is_empty():
		var types: Array[String] = bag.types()
		if not types.is_empty():
			bag.item_type = types[0]
	# an item this belt took itself already has its pickup action running (see _try_extract);
	# only goods pushed in by an upstream conveyor start travelling straight away.
	if state == "picking":
		return
	if _travel_left <= 0.0:
		_travel_left = CELL_TRAVEL_SECONDS
		progress = 0.0
		state = "working"

# receive an item from an upstream belt that hands it over with a hop (its transfer points do
# not coincide, so the sender played the delivery action). accept_from is the single
# implementation of the bag-selection rule, so it is called rather than reimplemented. The
# travel override must come AFTER it: accept_from fires count_changed synchronously, and
# _on_hold_changed would otherwise restart a full-cell travel from the entrance. in_start_progress
# is where the hop lands on this belt (HOP_LANDING_PROGRESS when the sender uses the shared
# constant); 0 keeps the normal "enters at the entrance" behaviour. Returns the moved amount.
func receive_from_belt(in_source: Bag, in_type: String, in_amount: int, in_start_progress: float) -> int:
	var moved: int = accept_from(in_source, in_type, in_amount)
	if moved <= 0:
		return 0
	var start: float = clampf(in_start_progress, 0.0, 1.0)
	if start > 0.0:
		_travel_left = CELL_TRAVEL_SECONDS * (1.0 - start)
		progress = start
		state = "working"
	return moved

# arrived: hand the item over. A belt-to-belt hand-off commits immediately and skips the
# delivery action ONLY when it is geometrically continuous, i.e. the receiving belt's entrance
# faces this one (target.get_input_direction() == -direction): then the two belts' transfer
# points coincide on the shared cell edge, the item appears exactly where it left this belt,
# and playing the action would stall the line for HANDOFF_SECONDS for no visual gain. When the
# points do not coincide the item must not teleport to the receiver's entrance, so the delivery
# action is raised and the item hops to the receiver's centre (see _commit_delivery). The
# action also covers handing goods to a real building.
func _try_deliver():
	var held_type: String = _held_type()
	var target: Building = _neighbour(direction)
	if held_type.is_empty() or target == null or not target.can_accept(held_type):
		state = "blocked"
		return
	var receiver: Conveyor = target as Conveyor
	if receiver:
		if receiver.get_input_direction() == -direction:
			# a failed commit here (can_accept said yes but the move did not happen) must read as
			# blocked, exactly like the building path, so a backed-up line still shows as backed up.
			if not _commit_to(target, held_type):
				state = "blocked"
			return
	_begin_delivery()

# begin delivery: the item **is still in its own bag** (not deducted first) -- this bag is
# the custodian for the whole process. Precisely because of that, the downstream does not yet
# have this item, so the flying item drawn by the presentation layer and the item in the
# downstream stack can never exist at the same time.
func _begin_delivery():
	_handoff_left = HANDOFF_SECONDS
	deliver_progress = 0.0
	state = "delivering"

# advance delivery. Every tick re-checks whether the downstream can still accept: during
# those 0.3 seconds it may have been filled by another conveyor/worker, in which case it
# falls back to blocked (the item is always on this belt, falling back costs nothing, and an
# item is never lost).
func _tick_delivery(in_delta: float):
	if not _can_deliver():
		_abort_delivery()
		return
	_handoff_left = maxf(_handoff_left - in_delta, 0.0)
	deliver_progress = 1.0 - _handoff_left / HANDOFF_SECONDS
	if _handoff_left <= 0.0:
		_commit_delivery()

# commit the carried item to the downstream. accept_from is the single implementation of the
# bag-selection rule; this class does not reimplement bag selection. Returns false when the
# downstream cannot take it (caller decides what that means).
func _commit_to(in_target: Building, in_held_type: String) -> bool:
	if in_target == null or in_held_type.is_empty() or in_target.accept_from(bag, in_held_type, 1) <= 0:
		return false
	_finish_delivery()
	return true

func _commit_delivery():
	var target: Building = _neighbour(direction)
	var held_type: String = _held_type()
	var receiver: Conveyor = target as Conveyor
	if receiver:
		# belt-to-belt hop: the receiver's entrance does not face this belt (that is why the
		# delivery action was raised), so hand over at the shared landing progress and let
		# receive_from_belt resume its travel from there. A failed move must read as blocked,
		# exactly like the building path.
		if receiver.receive_from_belt(bag, held_type, 1, HOP_LANDING_PROGRESS) > 0:
			_finish_delivery()
			return
		_abort_delivery()
		return
	if _commit_to(target, held_type):
		return
	_abort_delivery()

# post-commit bookkeeping shared by the direct (_commit_to) and the belt-hop (_commit_delivery)
# handover paths: the item left this belt, so clear the display type and return to idle, ready
# to take the next one.
func _finish_delivery():
	bag.item_type = ""
	_travel_left = 0.0
	progress = 0.0
	deliver_progress = 0.0
	state = "idle"

# abort midway / commit failed: return to the blocked state. The item is always on this belt,
# so it is enough to zero the delivery progress and hand the state back to blocked; progress
# stays at 1 (the item is at the exit) and the retry continues next frame.
func _abort_delivery():
	deliver_progress = 0.0
	state = "blocked"

# whether the downstream can still accept this item right now. Must be a non-destructive
# predicate -- accept_from actually moves goods, so during delivery we can only ask, not call
# it, otherwise the goods would already have moved before the delivery action finished
# playing.
func _can_deliver() -> bool:
	var target: Building = _neighbour(direction)
	return target != null and target.can_accept(_held_type())

# downstream neighbour (re-resolved every frame, no cached reference -- see _neighbour).
# The presentation layer needs it to solve the delivery drop point, so it is exposed as a
# public read-only query.
func get_delivery_target() -> Building:
	return _neighbour(direction)

# input-end neighbour (re-resolved every call, no cached reference -- see _neighbour). The
# presentation layer needs it to solve the pickup start point, so it is exposed as a public
# read-only query.
func get_pick_source() -> Building:
	return _neighbour(get_input_direction())

# type of the item currently in transit (public read-only query: the presentation layer
# solves the downstream drop point and its size by type).
func get_held_type() -> String:
	return _held_type()

# type of the item on the belt: the display bag.item_type is already fixed by _try_extract;
# here we fall back to looking it up from the contents.
func _held_type() -> String:
	if not bag.item_type.is_empty():
		return bag.item_type
	var types: Array[String] = bag.types()
	return types[0] if not types.is_empty() else ""

# get neighbour: re-query every tick, no cached reference -- Map.remove_building clears
# cell.building before queue_free, so a cached reference would dangle.
func _neighbour(in_offset: Vector2i) -> Building:
	if not Level.current or not Level.current.map:
		return null
	var neighbour_cell: Cell = Level.current.map.get_cell(axis + in_offset)
	if not neighbour_cell:
		return null
	return neighbour_cell.building
