class_name Conveyor
extends Building

# Conveyor: single cell, up to CAPACITY items in transit at once. Each tick it takes an item
# from the "input end" (axis - direction) neighbour whenever the belt entrance is clear,
# carries items along the belt surface, and delivers them one by one at the "output end"
# (axis + direction); when the front item reaches the exit and cannot be handed over it blocks
# (state = "blocked") and retries every frame. With the belt full, intake stops, so the whole
# line backs up (like a Factorio belt).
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
# get_transfer_bags and it can accept while it has room and its entrance is clear.
#
# container model: `bag` stays the OWNER of the items (capacity CAPACITY, so the generic
# accept_from / provide_to / Bag.move_to transfer path and the Logistics isolation work
# exactly as for a single item). `_transit` is a parallel FIFO list, index 0 = front (oldest,
# closest to the exit), that adds the per-item progress and phase the Bag cannot express
# (a Bag merges same-type fungibles into one entry). Invariant: _transit.size() == bag.count,
# and the multiset of _transit types equals the bag's per-type counts; every intake/removal
# is reconciled in _sync_transit from bag.count_changed, so the two can never drift.
#
# presentation contract (section 5.4):
#   transit_changed  emitted whenever the set / order / phase / progress of the in-transit
#                    items changed. Progress changes continuously, so this fires on moving
#                    frames -- the frontend needs it to pose one ItemStack per item.
#   get_transit_count() / get_transit_type(i) / get_transit_progress(i) / get_transit_phase(i)
#                    per-item snapshot, index 0 = front (oldest). phase is
#                    "travel" / "picking" / "delivering".
#   state    summary for UI/SFX: "delivering" > "picking" > "blocked" > "working" > "idle"
#   progress [0,1] travel progress of the FRONT item (0 while empty; kept for the base
#            Building contract and the existing tests)
#   pick_progress [0,1] pickup action progress of the item currently being taken in
#   deliver_progress [0,1] delivery action progress of the front item being handed out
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

# how many items the belt can carry at once.
const CAPACITY: int = 3

# minimum progress gap between adjacent items (the belt is one cell long, so its [0,1]
# progress axis split into CAPACITY evenly spaced slots holds CAPACITY items without overlap).
# Also the intake gate: a new item may enter only once the current back item has cleared this
# much of the belt.
const SLOT_SPACING: float = 1.0 / float(CAPACITY)

# emitted when the derived input side changes, i.e. a neighbour was built or removed. The
# frontend follows this to re-pick the straight / 90-degree-turn model, so it never polls.
signal input_direction_changed()

# emitted whenever the in-transit items' set / order / phase / progress changed. Per-frame
# while items move (progress is continuous); the frontend re-reads get_transit_* and re-poses.
signal transit_changed()
signal item_delivered(destination: Building, item_type: String)

# one in-transit item: its type, how far it has travelled, and which action phase it is in.
#   "travel"     on the belt surface, moving towards the exit
#   "picking"    being taken in at the entrance (pick action; already in the bag)
#   "delivering" being handed out at the exit (delivery action; still in the bag)
class TransitItem:
	var type: String = ""
	var progress: float = 0.0
	var phase: String = "travel"

	func _init(in_type: String, in_progress: float = 0.0, in_phase: String = "travel"):
		type = in_type
		progress = in_progress
		phase = in_phase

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

# in-transit items, index 0 = front (oldest, closest to the exit). See the container model note
# in the file header: always the same size as bag.count.
var _transit: Array[TransitItem] = []

# the item currently being taken in (phase "picking"); at most one at a time. Kept as a
# reference so the per-tick advance does not have to search by phase.
var _picking: TransitItem = null

# remaining delivery time (seconds); > 0 means the front item is in the "delivering" phase.
var _handoff_left: float = 0.0

# remaining pickup time (seconds); > 0 means the picking item is in the "picking" phase.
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
	# upstream, and is never drained as a source by another conveyor (a pure demander).
	# Otherwise the downstream would "suck" the item away on the very frame the upstream picks
	# it up -- the item would effectively teleport, the upstream belt travel would be wasted,
	# and the flow would be wrong. This belt's own delivery goes through Bag.move_to (not
	# can_provide), so it is unaffected.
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
# interface) use this to push goods in -- it can accept as long as it has room and its
# entrance is clear.
# note this only affects Building's capability interface, Logistics cannot see it (this bag
# is not registered).
func get_transfer_bags() -> Array[Bag]:
	var bags: Array[Bag] = [bag]
	return bags

# -- per-item snapshot (public read-only queries, the frontend's transit contract) -----------
# index 0 = front (oldest, closest to the exit); index size-1 = newest (nearest the entrance).

func get_transit_count() -> int:
	return _transit.size()

func get_transit_type(in_index: int) -> String:
	if in_index < 0 or in_index >= _transit.size():
		return ""
	return (_transit[in_index] as TransitItem).type

func get_transit_progress(in_index: int) -> float:
	if in_index < 0 or in_index >= _transit.size():
		return 0.0
	return (_transit[in_index] as TransitItem).progress

func get_transit_phase(in_index: int) -> String:
	if in_index < 0 or in_index >= _transit.size():
		return ""
	return (_transit[in_index] as TransitItem).phase

# -- transfer capability interface ----------------------------------------------------------

# intake gate: room left AND (empty belt OR the newest item has cleared the entrance spacing)
# AND no pickup already running. Shared by the local pickup and by pushed-in goods.
func _can_intake() -> bool:
	if _transit.size() >= CAPACITY:
		return false
	if _transit.is_empty():
		return true
	var back: TransitItem = _transit.back()
	if back.phase == "picking":
		return false
	return back.progress >= SLOT_SPACING

# can this belt take the type right now. Overrides Building so pushed-in goods honour the
# entrance gate as well as Bag capacity/type: the upstream sees "cannot accept" and stays
# blocked until the entrance clears, instead of stacking items on top of each other.
func can_accept(in_item_type: String) -> bool:
	if not _can_intake():
		return false
	return bag.can_accept(in_item_type)

# push goods in from in_source (Building.accept_from -> Bag selection -> Bag.move_to). The
# entrance gate is applied before the generic move; the item lands at the back and starts
# travelling (see _sync_transit).
func accept_from(in_source: Bag, in_item_type: String, in_amount: int) -> int:
	if not _can_intake():
		return 0
	return super.accept_from(in_source, in_item_type, in_amount)

# this belt is push-only as a source (its bag is a pure demander, so can_provide is false), so
# the only way an item leaves is a neighbour's commit path below, which always moves _transit[0]
# (the front). A picking/delivering item is not on the belt surface yet and cannot be taken.

# whether a misaligned belt-to-belt hop can land here. The hop appears at the belt centre
# (HOP_LANDING_PROGRESS), which is only overlap-free on an empty belt; a belt that already
# carries items refuses, so the sender waits (blocked) instead of dropping an item on top of
# an existing one.
func can_receive_hop() -> bool:
	return _transit.is_empty()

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
	if neighbour.construction:
		return false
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

# -- tick -----------------------------------------------------------------------------------

func tick(in_delta: float):
	_refresh_input_direction()
	if not bag:
		return
	var before: String = _transit_signature()
	_advance_travel(in_delta)
	_tick_pick(in_delta)
	_tick_delivery(in_delta)
	_try_start_delivery()
	_try_extract()
	_refresh_state()
	if _transit_signature() != before:
		transit_changed.emit()

# advance every travelling item. Items keep their spacing from the one ahead (index i-1, which
# is closer to the exit): an item never overtakes the one in front, so a blocked exit makes the
# whole queue pile up at SLOT_SPACING intervals instead of overlapping.
func _advance_travel(in_delta: float):
	var step: float = in_delta / CELL_TRAVEL_SECONDS
	for i in range(_transit.size()):
		var item: TransitItem = _transit[i]
		if item.phase != "travel":
			continue
		var limit: float = 1.0
		if i > 0:
			var ahead: TransitItem = _transit[i - 1]
			limit = maxf(ahead.progress - SLOT_SPACING, item.progress)
		item.progress = minf(item.progress + step, minf(limit, 1.0))

# advance the pickup action. The item entered the bag the moment the action began (see
# _try_extract), so there is no mid-action failure to handle and the action always runs to
# completion. Only when it does does the item start travelling from the entrance.
func _tick_pick(in_delta: float):
	if _picking == null or _transit.find(_picking) == -1:
		_picking = null
		return
	_pick_left = maxf(_pick_left - in_delta, 0.0)
	pick_progress = 1.0 - _pick_left / PICK_SECONDS
	if _pick_left > 0.0:
		return
	pick_progress = 1.0
	_picking.phase = "travel"
	_picking.progress = 0.0
	_picking = null

# A direct turret feed must not queue incompatible workshop outputs ahead of ammo.
# Use the ammo type even when the magazine is full so the belt can buffer refills.
func _try_extract():
	if _picking != null or not _can_intake():
		return
	var source: Building = _neighbour(get_input_direction())
	if not source:
		return
	var turret := _neighbour(direction) as Turret
	var requested := turret.ammo_type() if turret else ""
	if not source.can_provide(requested):
		return
	# the item is deducted on this frame; _sync_transit appends it at the back. Mark that fresh
	# item as the picking one and start its action.
	if source.provide_to(bag, requested, 1) <= 0:
		return
	var item: TransitItem = _transit.back()
	item.phase = "picking"
	item.progress = 0.0
	_picking = item
	_pick_left = PICK_SECONDS
	pick_progress = 0.0

# front item reached the exit: try to hand it over. A belt-to-belt hand-off commits immediately
# and skips the delivery action ONLY when it is geometrically continuous (the receiving belt's
# entrance faces this one): then the two belts' transfer points coincide on the shared cell
# edge, the item appears exactly where it left this belt, and playing the action would stall
# the line for HANDOFF_SECONDS for no visual gain. A misaligned receiver must be empty (see
# can_receive_hop), so it hops to its centre (HOP_LANDING_PROGRESS) without overlapping.
# Everything else raises the delivery action.
func _try_start_delivery():
	if _transit.is_empty():
		return
	var front: TransitItem = _transit[0]
	if front.phase != "travel" or front.progress < 1.0:
		return
	var target: Building = _neighbour(direction)
	if target == null or not target.can_accept(front.type):
		return
	var receiver: Conveyor = target as Conveyor
	if receiver:
		if receiver.get_input_direction() == -direction:
			# a failed commit here (can_accept said yes but the move did not happen) must read as
			# blocked, exactly like the building path, so a backed-up line still shows as backed up.
			_commit_to(target, front.type)
			return
		if not receiver.can_receive_hop():
			return
	front.phase = "delivering"
	_handoff_left = HANDOFF_SECONDS
	deliver_progress = 0.0

# begin delivery: the item **is still in its own bag** (not deducted first) -- this bag is
# the custodian for the whole process. Precisely because of that, the downstream does not yet
# have this item, so the flying item drawn by the presentation layer and the item in the
# downstream stack can never exist at the same time.
func _tick_delivery(in_delta: float):
	if _transit.is_empty():
		return
	var front: TransitItem = _transit[0]
	if front.phase != "delivering":
		return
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
	item_delivered.emit(in_target, in_held_type)
	return true

func _commit_delivery():
	var front: TransitItem = _transit[0]
	var target: Building = _neighbour(direction)
	var receiver: Conveyor = target as Conveyor
	if receiver:
		# belt-to-belt hop: the receiver's entrance does not face this belt (that is why the
		# delivery action was raised), so hand over at the shared landing progress and let
		# receive_from_belt resume its travel from there. A failed move must read as blocked,
		# exactly like the building path.
		if receiver.receive_from_belt(bag, front.type, 1, HOP_LANDING_PROGRESS) > 0:
			_finish_delivery()
			return
		_abort_delivery()
		return
	if _commit_to(target, front.type):
		_finish_delivery()
		return
	_abort_delivery()

# post-commit bookkeeping: the item left the bag (so _sync_transit already popped the front),
# only the action progress has to be cleared for the next item.
func _finish_delivery():
	deliver_progress = 0.0
	_handoff_left = 0.0

# abort midway / commit failed: the item goes back to travelling at the exit (progress stays
# 1), so the retry continues next frame and the belt reads as blocked.
func _abort_delivery():
	deliver_progress = 0.0
	_handoff_left = 0.0
	if not _transit.is_empty():
		_transit[0].phase = "travel"

# whether the downstream can still accept the front item right now. Must be a non-destructive
# predicate -- accept_from actually moves goods, so during delivery we can only ask, not call
# it, otherwise the goods would already have moved before the delivery action finished
# playing.
func _can_deliver() -> bool:
	if _transit.is_empty():
		return false
	var target: Building = _neighbour(direction)
	return target != null and target.can_accept(_transit[0].type)

# receive an item from an upstream belt that hands it over with a hop (its transfer points do
# not coincide, so the sender played the delivery action). Only an empty belt accepts (the
# landing point is the belt centre), so the item never lands on top of an existing one.
# in_start_progress is where the hop lands on this belt (HOP_LANDING_PROGRESS when the sender
# uses the shared constant). Returns the moved amount.
func receive_from_belt(in_source: Bag, in_type: String, in_amount: int, in_start_progress: float) -> int:
	if not _transit.is_empty():
		return 0
	var moved: int = accept_from(in_source, in_type, in_amount)
	if moved <= 0:
		return 0
	# _sync_transit appended the item synchronously; land it at the shared progress and refresh
	# the summary so the receiver reports the hop immediately (the sender may tick after this
	# belt within the same frame, so its own next tick cannot be relied on to do it).
	var item: TransitItem = _transit.back()
	item.progress = clampf(in_start_progress, 0.0, 1.0)
	item.phase = "travel"
	_refresh_state()
	transit_changed.emit()
	return moved

# -- bag <-> transit reconciliation ---------------------------------------------------------

# bag count changed: whether the item was taken by this belt itself (_try_extract), pushed in
# by an upstream conveyor, or handed out, it is all settled here -- the transit list is
# resized to match the bag, which is the single place the two are kept in sync.
func _on_hold_changed():
	_sync_transit()

func _sync_transit():
	if not bag:
		return
	var target: int = bag.count
	var changed: bool = false
	while _transit.size() < target:
		_transit.append(TransitItem.new(_next_missing_type()))
		changed = true
	while _transit.size() > target:
		_transit.pop_front()
		changed = true
	if changed:
		# the change may have come from another belt's push during ITS tick, so refresh the
		# summary state now rather than leaving the receiver reporting the pre-push state until
		# its own next tick.
		_refresh_state()
		transit_changed.emit()

# the type of an item that is in the bag but not yet accounted for in _transit. New items are
# always appended at the back (newest); fungibles are interchangeable so only the per-type
# count matters, and a stateful type still resolves correctly because each carrier is its own
# Bag entry.
func _next_missing_type() -> String:
	var accounted: Dictionary = {}  # { item_type: count in transit }
	for item: TransitItem in _transit:
		accounted[item.type] = int(accounted.get(item.type, 0)) + 1
	for entry_type: String in bag.types():
		if bag.count_of(entry_type) > int(accounted.get(entry_type, 0)):
			return entry_type
	return ""

# cheap signature of the transit state, compared before/after a tick so transit_changed only
# fires when something really changed (progress is continuous, so this is how the frontend
# gets a per-frame update while items move).
func _transit_signature() -> String:
	var s: String = ""
	for item: TransitItem in _transit:
		s += "%s|%s|%.6f;" % [item.type, item.phase, item.progress]
	return s

# -- summary state / queries ----------------------------------------------------------------

# roll the per-item phases up into the single state string the UI/SFX use. Priority:
# delivering > picking > blocked > working > idle. `progress` mirrors the front item.
func _refresh_state():
	if _transit.is_empty():
		progress = 0.0
		state = "idle"
		return
	var front: TransitItem = _transit[0]
	progress = front.progress
	if front.phase == "delivering":
		state = "delivering"
	elif _picking != null:
		state = "picking"
	elif front.phase == "travel" and front.progress >= 1.0:
		state = "blocked"
	else:
		state = "working"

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

# type of the front item (the one at the exit). Public read-only query: the presentation layer
# solves the downstream drop point and its size by type.
func get_held_type() -> String:
	if _transit.is_empty():
		return ""
	return (_transit[0] as TransitItem).type

# type of the item currently being picked up, or "" when no pickup action runs. The pickup
# anchor is solved by type, and the picking item is the newest one (not necessarily the front),
# so it cannot be read from get_held_type.
func get_picking_type() -> String:
	if _picking == null:
		return ""
	return _picking.type

# get neighbour: re-query every tick, no cached reference -- Map.remove_building clears
# cell.building before queue_free, so a cached reference would dangle.
func _neighbour(in_offset: Vector2i) -> Building:
	if not Level.current or not Level.current.map:
		return null
	var neighbour_cell: Cell = Level.current.map.get_cell(axis + in_offset)
	if not neighbour_cell:
		return null
	var adjacent := neighbour_cell.building
	return null if adjacent and adjacent.construction else adjacent
