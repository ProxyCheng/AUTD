class_name ConveyorModel
extends Node3D

# conveyor presentation model (dumb presentation script, no backend logic).
#
# belt surface motion is driven by a skeletal loop animation: 12 cleats are merged into a
# single skinned mesh, one cleat per bone (see ConveyorRig / cleats in conveyor.blend), and
# the ConveyorRig|Run animation is played by the active piece's AnimationPlayer.
#
# loop mechanism: one animation cycle travels exactly "one cleat spacing", so after a full
# cycle every cleat lands exactly where the next one was; the 12 cleats are fully identical
# => their pose sets coincide => seamless loop, and the keyframe count is only 1/12 of the
# "travel a whole loop" approach. So this animation must play looping as a whole and cannot
# be played as a one-shot action.
#
# scale: the root node of conveyor.tscn scales the art uniformly to one cell of length (the
# belt surface is 1 cell long and 0.6 cell wide), so the belt surface's world linear speed must
# be multiplied by the root node scale. Here it is derived from this node's own scale, avoiding
# a disconnect from a second hardcoded scale in the scene.
#
# orientation: the root node is also rotated +90 degrees around Y, aligning the belt travel
# direction (model +X) with the model front (-Z), matching the convention of
# BuildingActor.look_at -- so data.direction is the output direction.
#
# payload: the belt carries up to Conveyor.CAPACITY items at once, spaced along the belt. The
# model owns one ItemStack per item (hold_stack_0..N, see conveyor.tscn); BuildingActor feeds
# the whole transit list through set_transit each time the backend's transit_changed fires, and
# this script poses each stack at its own progress. The item count is the backend's
# (Conveyor.CAPACITY) -- the model only iterates over the stacks it actually has.
#
# action phases: the backend Conveyor runs two item-handover actions, and both animate the item
# with position/orientation/scale transitioning together (see Trs.arc_lerp):
#   * "delivering": the FRONT item is "handed" from the belt exit to the downstream drop point
#     -- a real building, or a belt whose transfer points do not coincide with this one, in
#     which case the anchor is that belt's centre (get_belt_pose) and the item resumes
#     travelling from there;
#   * "picking": the NEWEST item is brought from the source pile onto the belt entrance.
# Every other item keeps sliding at its own progress while an action runs, so the belt never
# stalls as a whole. The drop/source pose is solved by BuildingActor and passed in via
# set_delivery_anchor / set_pick_anchor, since this model does not know the neighbouring
# building (dumb presentation, see section 5.5).
#
# node convention (see conveyor.tscn): three art pieces are instanced as children -- the
# straight belt and the two 90-degree turns -- each carrying its own AnimationPlayer with the
# ConveyorRig|Run loop. Only the active piece is visible and animated; the piece is picked
# from the backend's derived input side (see set_input_side).

const ANIM_NAME: StringName = &"ConveyorRig|Run"

# duration of one animation cycle (seconds): 24 frames @24fps on the Blender side.
const CYCLE_SECONDS: float = 1.0

# distance the belt surface travels in "model local space" in one cycle (m): the spacing
# after the 12 cleats evenly divide the loop.
const CYCLE_DISTANCE: float = 0.342124

# baseline belt surface linear speed of the animation in model local space (m/s), i.e. the
# speed when speed_scale = 1.
const ANIM_BASE_SPEED: float = CYCLE_DISTANCE / CYCLE_SECONDS

# default belt surface linear speed (m/s, world space) = 1 cell = 1 unit / backend
# Conveyor.CELL_TRAVEL_SECONDS, i.e. the reciprocal of that constant. Changing the belt
# speed in the backend means changing this too.
const DEFAULT_SPEED: float = 0.5

# the three art pieces instanced by conveyor.tscn; only the active one is visible and
# animated. Each FBX carries its own AnimationPlayer, so the active player is resolved per
# variant instead of by a unique name.
@onready var _variants: Array[Node3D] = [$straight, $turn_posz, $turn_negz]
var _players: Array[AnimationPlayer] = []
# which piece is showing. The actor drives it from the backend's derived input side.
var _variant: int = VARIANT_STRAIGHT

# one ItemStack per item slot (hold_stack_0..N in conveyor.tscn). The model poses each active
# one at its own progress; the rest are hidden. _stack_types caches what each stack currently
# shows so a type only rebuilds its props when it really changes (rebuilding every frame would
# churn the item meshes).
@onready var _stack_0: ItemStack = $hold_stack_0
@onready var _stack_1: ItemStack = $hold_stack_1
@onready var _stack_2: ItemStack = $hold_stack_2
var _stacks: Array[ItemStack] = []
var _stack_types: Array[String] = []

# the transit list currently shown (Array of { type: String, progress: float, phase: String }),
# index 0 = front. Re-posed whenever it or an action progress changes.
var _items: Array[Dictionary] = []

# -- payload geometry (model local space) --
# the belt surface travels along +X in model local space (see the root node scale/rotation
# in conveyor.tscn), so the entrance is on the -X side and the exit on the +X side. The
# values come from the **true ends** of the measured belt surface AABB and must not be inset
# by hand: the ends of two adjacent belts land on the same cell edge in world space, so "A's
# end" and "B's start" only coincide when each uses its own true endpoint -- inset by half an
# item length and the item jumps forward by a whole item length when crossing belts.
const BELT_INPUT_X: float = -0.963258
const BELT_OUTPUT_X: float = 0.986742
const BELT_TOP_Y: float = 0.1877

# -- model variants --
# the belt is drawn by one of three pieces: the straight belt, or a 90-degree turn whose input
# side is the model's +Z or -Z. Which one is active is decided by the backend's derived input
# side (Conveyor.get_input_direction); the actor forwards that side as a world direction
# through set_input_side and the model resolves it against its own frame. Only the active piece
# is visible and animated.
enum { VARIANT_STRAIGHT, VARIANT_TURN_POS_Z, VARIANT_TURN_NEG_Z }

# -- turn geometry (model local space) --
# the turn bends the belt 90 degrees inside the cell around a cell corner: the arc centre sits
# at (TURN_CENTRE_X, +/-TURN_RADIUS) and the centreline runs from the edge midpoint on one side
# to the edge midpoint on the next, so the radius is half a cell.
const TURN_CENTRE_X: float = 0.975
const TURN_RADIUS: float = 0.975
const TURN_ARC: float = PI * 0.5
# arc length one animation cycle covers on a turn (= one cleat spacing along the arc). The bend
# maps x to arc length, so it is the straight spacing times radians-per-unit times radius.
const TURN_CYCLE_DISTANCE: float = CYCLE_DISTANCE * (TURN_ARC / (BELT_OUTPUT_X - BELT_INPUT_X)) * TURN_RADIUS
# the turn path is shorter than a cell (a quarter of a circle of radius half a cell), so its
# belt surface must run slower than a straight belt for the same backend CELL_TRAVEL_SECONDS.
# Speed is scaled by the path length in cells, which keeps the cleats and the carried item in
# step on both pieces.
const TURN_PATH_CELLS: float = TURN_RADIUS * TURN_ARC / (BELT_OUTPUT_X - BELT_INPUT_X)

# The item is drawn lying ACROSS the belt: its long axis (the prop's local +Z, the model's +Z)
# is perpendicular to travel, so two independent world extents must fit --
#   * ACROSS the belt: the prop's long axis must stay inside the 0.6-cell belt width;
#   * ALONG the belt: the prop's other horizontal axis (its local +X, which the yaw leaves along
#     travel) must fit one slot, because up to Conveyor.CAPACITY items share the one-cell length.
# A single uniform scale is the tighter of the two, so a long thin prop (arrow) stays long across
# the belt and reads clearly, while a cube-ish one (stone) is bounded by the along-belt slot.
const ITEM_ACROSS_LENGTH: float = 0.55
# one along-belt slot with a small margin so neighbours never touch. Mirrors the backend
# Conveyor.SLOT_SPACING (= 1 / Conveyor.CAPACITY), the same way DEFAULT_SPEED mirrors
# Conveyor.CELL_TRAVEL_SECONDS.
const ITEM_ALONG_LENGTH: float = (1.0 / 3.0) * 0.85

# -- delivery action (backend Conveyor's "delivering" phase) --
# the front item is "handed" from the belt exit to the downstream drop point, with
# position/orientation/scale all transitioning together (see Trs.arc_lerp). The drop point's
# world pose is solved by BuildingActor and passed in via set_delivery_anchor -- this model
# does not know the downstream building, so it does not have to reach into level to find it
# (dumb presentation, see section 5.5).
var _deliver_progress: float = 0.0
var _delivery_anchor: Transform3D = Transform3D.IDENTITY
var _has_anchor: bool = false

# -- pickup action (backend Conveyor's "picking" phase) --
# the newest item is brought from the source pile's slot onto the belt entrance, with
# position/orientation/scale all transitioning together (see Trs.arc_lerp). The start pose is
# solved by BuildingActor and passed in via set_pick_anchor -- same reason as the delivery
# anchor: this model does not know the upstream building (dumb presentation, section 5.5).
var _pick_progress: float = 0.0
var _pick_anchor: Transform3D = Transform3D.IDENTITY
var _has_pick_anchor: bool = false

func _ready():
	# every piece loops as a whole (the end and start pose sets join, see "loop mechanism" in
	# the file header), so LOOP_LINEAR on each.
	for i in _variants.size():
		var player: AnimationPlayer = _variants[i].get_node_or_null("AnimationPlayer")
		_players.append(player)
		if player == null:
			continue
		var animation: Animation = player.get_animation(ANIM_NAME)
		if animation:
			animation.loop_mode = Animation.LOOP_LINEAR
	_stacks = [_stack_0, _stack_1, _stack_2]
	_stack_types.resize(_stacks.size())
	_stack_types.fill("")
	for stack: ItemStack in _stacks:
		stack.visible = false
	_apply_variant()

# show the piece for the side the upstream feeds from. in_world_side is that side as a world
# direction (the actor reads it from the backend, see Conveyor.get_input_direction); the model
# converts it into its own frame, so the caller needs no knowledge of the art's conventions.
# Optional presentation interface, probed by BuildingActor exactly like set_state: the model
# does not know the map (dumb presentation, section 5.5), the rule lives in the backend.
func set_input_side(in_world_side: Vector3):
	var local: Vector3 = (global_transform.basis.inverse() * in_world_side).normalized()
	var wanted: int = VARIANT_STRAIGHT
	if local.z > 0.5:
		wanted = VARIANT_TURN_POS_Z
	elif local.z < -0.5:
		wanted = VARIANT_TURN_NEG_Z
	if wanted == _variant:
		return
	_variant = wanted
	_apply_variant()

# switch the visible piece, stop the idle ones and re-seat the payload on the new path.
func _apply_variant():
	for i in _variants.size():
		_variants[i].visible = i == _variant
	for i in _players.size():
		if _players[i] != null and i != _variant:
			_players[i].stop()
	set_speed(_belt_speed())
	_repose()

# the belt surface speed the backend implies: one cell of travel per Conveyor.CELL_TRAVEL_SECONDS
# (that is DEFAULT_SPEED), scaled by this piece's path length in cells -- a turn is shorter
# than a cell, so its surface runs slower and stays in step with the item.
func _belt_speed() -> float:
	return DEFAULT_SPEED * (1.0 if _variant == VARIANT_STRAIGHT else TURN_PATH_CELLS)

# set the belt surface linear speed (m/s, world space): converted to playback rate using the
# world-space baseline speed; passing 0 pauses it (cleats stop in place).
# Called by the building Actor after a has_method probe (optional presentation interface,
# same as the state contract of section 5.4).
func set_speed(in_speed: float):
	var player: AnimationPlayer = _active_player()
	if player == null:
		return
	player.speed_scale = in_speed / _world_base_speed()
	if is_zero_approx(in_speed):
		player.pause()
	elif not player.is_playing():
		player.play(ANIM_NAME)

func _active_player() -> AnimationPlayer:
	if _variant < 0 or _variant >= _players.size():
		return null
	return _players[_variant]

# world-space baseline belt surface speed: the animation's own-space speed x root node scale
# (this scene scales the art to 1 cell). A turn's cycle covers less arc than a straight belt's
# cycle covers length, so the baseline follows the active piece.
func _world_base_speed() -> float:
	if _variant == VARIANT_STRAIGHT:
		return ANIM_BASE_SPEED * absf(scale.x)
	return (TURN_CYCLE_DISTANCE / CYCLE_SECONDS) * absf(scale.x)

# feed the whole in-transit list, index 0 = front (oldest). Each entry is
# { type: String, progress: float, phase: String } (BuildingActor builds it from the backend's
# get_transit_* queries). Stacks beyond the list are hidden, so the pool never shows residue.
func set_transit(in_items: Array[Dictionary]):
	_items = in_items
	_repose()

# hide every payload stack and drop the action anchors; used when the actor is unbound (the
# building was removed or the actor returned to the pool) so no item is left floating.
func clear_transit():
	_items = []
	_stack_types.fill("")
	for stack: ItemStack in _stacks:
		stack.visible = false
	_has_anchor = false
	_has_pick_anchor = false
	_deliver_progress = 0.0
	_pick_progress = 0.0

# pose every stack from the current transit list + action progress. Shared by set_transit and
# the progress setters so the whole belt is always drawn from one consistent snapshot.
func _repose():
	if _stacks.is_empty():
		return
	for i in _stacks.size():
		var stack: ItemStack = _stacks[i]
		if i >= _items.size():
			stack.visible = false
			continue
		var item: Dictionary = _items[i]
		var type: String = str(item.get("type", ""))
		var progress: float = float(item.get("progress", 0.0))
		var phase: String = str(item.get("phase", "travel"))
		if type.is_empty() or not ItemStack.ITEM_MODEL_SCENES.has(type):
			stack.visible = false
			continue
		if _stack_types[i] != type:
			_stack_types[i] = type
			stack.show_single(type)
			var s: float = _item_scale_for(type)
			stack.scale = Vector3(s, s, s) if s > 0.0 else Vector3.ONE
		stack.visible = true
		if phase == "picking" and _has_pick_anchor:
			stack.global_transform = Trs.arc_lerp(_pick_anchor, _entry_world_pose(type), _pick_progress)
		elif phase == "delivering" and _has_anchor:
			stack.global_transform = Trs.arc_lerp(_exit_world_pose(type), _delivery_anchor, _deliver_progress)
		else:
			# re-normalize the scale here too: an aborted pickup/delivery leaves the stack at an
			# interpolated scale (the action wrote global_transform), and the rest pose must not
			# inherit it.
			var rest_scale: float = _item_scale_for(type)
			if rest_scale > 0.0:
				stack.scale = Vector3(rest_scale, rest_scale, rest_scale)
			stack.position = _belt_position(progress)
			stack.rotation = Vector3(0.0, _belt_yaw(progress), 0.0)

# where the item sits on the belt surface at transport progress in_progress (model local
# space). Straight: slides along +X between the true belt ends (see BELT_INPUT_X). Turn: rides
# the arc from the edge midpoint on the input side to the edge midpoint on the exit side.
func _belt_position(in_progress: float) -> Vector3:
	if _variant == VARIANT_STRAIGHT:
		return Vector3(lerpf(BELT_INPUT_X, BELT_OUTPUT_X, in_progress), BELT_TOP_Y, 0.0)
	var phi: float = _turn_phi(in_progress)
	var centre_z: float = TURN_RADIUS if _variant == VARIANT_TURN_POS_Z else -TURN_RADIUS
	return Vector3(TURN_CENTRE_X + TURN_RADIUS * cos(phi), BELT_TOP_Y, centre_z - TURN_RADIUS * sin(phi))

# yaw of the item on the belt: 0 on a straight belt (the item lies across the belt, i.e. along
# the model's +Z), and the belt's own heading on a turn, so it stays across the belt the whole
# way round and lands back on 0 at the exit -- continuous with the next straight belt.
func _belt_yaw(in_progress: float) -> float:
	if _variant == VARIANT_STRAIGHT:
		return 0.0
	var phi: float = _turn_phi(in_progress)
	return (phi - PI * 0.5) if _variant == VARIANT_TURN_POS_Z else (phi + PI * 0.5)

# angle around the turn's arc centre: a turn enters on one cell edge and leaves on the next,
# sweeping a quarter circle (see the turn geometry constants).
func _turn_phi(in_progress: float) -> float:
	return PI - in_progress * TURN_ARC if _variant == VARIANT_TURN_POS_Z else PI + in_progress * TURN_ARC

# building state: only used to finish/abort an action phase -- leaving either "delivering" or
# "picking" puts the item back on the belt surface. When it commits to "idle" the item is
# already gone, and when it falls back to "blocked" the rest of the belt keeps its own poses.
# The pickup's exit is "working" with progress already 0, so _repose lands the item exactly at
# the belt entrance -- where the pickup animation ends.
func set_state(in_state: String):
	if in_state == "delivering" or in_state == "picking":
		return
	_has_anchor = false
	_has_pick_anchor = false
	_deliver_progress = 0.0
	_pick_progress = 0.0
	_repose()

# delivery drop point (world pose), solved and sent by BuildingActor when the delivery phase
# starts. The front item is the one being handed out (index 0).
func set_delivery_anchor(in_pose: Transform3D):
	_delivery_anchor = in_pose
	_has_anchor = true
	_repose()

# delivery action progress [0,1] (backend Conveyor.deliver_progress): pure sampling, no
# accumulated state, self-consistent on rebind/replay.
func set_deliver_progress(in_progress: float):
	_deliver_progress = clampf(in_progress, 0.0, 1.0)
	_repose()

# pickup start point (world pose), solved and sent by BuildingActor when the pickup phase
# starts. The newest item is the one being picked up (last in the transit list).
func set_pick_anchor(in_pose: Transform3D):
	_pick_anchor = in_pose
	_has_pick_anchor = true
	_repose()

# pickup action progress [0,1] (backend Conveyor.pick_progress): pure sampling, no accumulated
# state, self-consistent on rebind/replay.
func set_pick_progress(in_progress: float):
	_pick_progress = clampf(in_progress, 0.0, 1.0)
	_repose()

# the world pose an item of in_type should have at a rest point on the belt (in_progress 0 =
# entrance, 1 = exit). Recomputed every time, never cached -- still valid on pool rebind or on
# rebinding midway through an action. The scale comes from the type through the same yardstick
# as the stack sizes (_item_scale_for), so the action endpoints match the rest pose.
func _rest_pose_for(in_progress: float, in_type: String) -> Transform3D:
	var s: float = _item_scale_for(in_type)
	if s <= 0.0:
		s = 1.0
	var basis: Basis = Basis(Vector3.UP, _belt_yaw(in_progress)).scaled(Vector3.ONE * s)
	var local := Transform3D(basis, _belt_position(in_progress))
	return global_transform * local

func _exit_world_pose(in_type: String) -> Transform3D:
	return _rest_pose_for(1.0, in_type)

func _entry_world_pose(in_type: String) -> Transform3D:
	return _rest_pose_for(0.0, in_type)

# rest pose (world TRS) this belt would put an item of in_item_type at, at transport progress
# in_progress (0 = entrance, 1 = exit). Public read-only query: BuildingActor resolves the
# landing point of a belt-to-belt hop with it -- the receiving belt's list may still be EMPTY
# while the item hops (it is only committed at the end), so the scale is derived from
# in_item_type, not from any currently held item.
func get_belt_pose(in_progress: float, in_item_type: String) -> Transform3D:
	return _rest_pose_for(in_progress, in_item_type)

# world pose of the item at the belt entrance (progress 0) and exit (progress 1). Public
# read-only queries: the conveyor loop scene uses them to prove that adjacent belts' endpoints
# coincide on the shared cell edge -- for a straight piece and for a turn alike. Scale does not
# matter for that check, so no type is needed.
func get_entry_pose() -> Transform3D:
	return _rest_pose_for(0.0, "")

func get_exit_pose() -> Transform3D:
	return _rest_pose_for(1.0, "")

# the **rest** local scale an item of in_type should have on the belt surface. The single
# implementation of the size yardstick, shared by the stack sizing (_repose) and the action
# endpoints (_rest_pose_for). Unknown type / missing model / degenerate root scale -> 0.
func _item_scale_for(in_type: String) -> float:
	if in_type.is_empty() or not ItemStack.ITEM_MODEL_SCENES.has(in_type):
		return 0.0
	var root_scale: float = absf(scale.x)
	if root_scale <= 0.0:
		return 0.0
	var box: AABB = ItemStack.native_box(in_type)
	if box.size.x <= 0.0 or box.size.z <= 0.0:
		return 0.0
	# world extent = native extent x stack scale x root scale, so the stack scale is the tighter
	# of (target / native) per axis, divided out by the root scale.
	var across: float = ITEM_ACROSS_LENGTH / box.size.z
	var along: float = ITEM_ALONG_LENGTH / box.size.x
	return minf(across, along) / root_scale
