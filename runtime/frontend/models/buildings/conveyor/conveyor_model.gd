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
# action phases: the backend Conveyor runs two item-handover actions, and both animate the
# item with position/orientation/scale transitioning together (see Trs.arc_lerp):
#   * "delivering": the item is "handed" from the belt exit to the downstream drop point --
#     a real building, or a belt whose transfer points do not coincide with this one, in which
#     case the anchor is that belt's centre (get_belt_pose) and the item resumes travelling
#     from there;
#   * "picking": the mirror action, the item is brought from the source pile onto the belt
#     entrance.
# The drop/source pose is solved by BuildingActor and passed in via set_delivery_anchor /
# set_pick_anchor, since this model does not know the neighbouring building (dumb
# presentation, see section 5.5).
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
# payload stack (already in place in conveyor.tscn): shows the in-transit item, sliding
# along the belt surface with progress.
@onready var _hold_stack: ItemStack = $hold_stack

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

# desired item length (world units). Native prop sizes vary a lot (arrow vs log), and without
# normalization the log would cover the whole belt while the arrow would be invisibly small, so
# everything is scaled uniformly to this length by type.
# The belt surface is 0.6 cell wide (the model's width was narrowed to 2/3), and the scale is
# uniform, so this is what keeps even a cube-ish prop (stone) inside the belt edges -- it is
# deliberately a little under the 0.6 cell belt width.
const ITEM_LENGTH: float = 0.55

var _bag: Bag = null

# -- delivery action (backend Conveyor's "delivering" phase) --
# the item is "handed" from the belt exit to the downstream drop point, with
# position/orientation/scale all transitioning together (see Trs.arc_lerp). The drop point's
# world pose is solved by BuildingActor and passed in via set_delivery_anchor -- this model
# does not know the downstream building, so it does not have to reach into level to find it
# (dumb presentation, see section 5.5).
var _progress: float = 0.0
var _deliver_progress: float = 0.0
var _delivery_anchor: Transform3D = Transform3D.IDENTITY
var _has_anchor: bool = false

# -- pickup action (backend Conveyor's "picking" phase) --
# the item is brought from the source pile's slot onto the belt entrance, with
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
	_apply_belt_pose()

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

# bind the backend display bag (= Conveyor.bag, the in-transit item), forwarded by
# BuildingActor (section 5.5). The actor passes null when unbinding.
func bind_bag(in_bag: Bag):
	if is_instance_valid(_bag) and _bag.item_type_changed.is_connected(_on_bound_type_changed):
		_bag.item_type_changed.disconnect(_on_bound_type_changed)
	_bag = in_bag
	_hold_stack.bind(in_bag)
	# bind before connecting: ItemStack itself also connects item_type_changed, so let it
	# rebuild the prop first and change the scale here afterwards.
	if is_instance_valid(_bag) and not _bag.item_type_changed.is_connected(_on_bound_type_changed):
		_bag.item_type_changed.connect(_on_bound_type_changed)
	_normalize_item_scale()
	# pool rebind: both actions' anchors/progress are all invalidated and the item returns to
	# the belt surface pose (prevents pool-reuse residue).
	_has_anchor = false
	_has_pick_anchor = false
	_deliver_progress = 0.0
	_pick_progress = 0.0
	_apply_belt_pose()

# transport progress [0,1]: slide the item along the belt surface from entrance to exit.
# 0 = just picked up (entrance end), 1 = arrived (exit end).
# The travel uses the belt surface's true endpoints (see the BELT_INPUT_X comment) --
# adjacent belts' endpoints coincide on the cell edge, so the item's position is continuous
# when crossing belts and does not jump.
func set_progress(in_progress: float):
	_progress = clampf(in_progress, 0.0, 1.0)
	_apply_belt_pose()

# belt surface rest pose: position and yaw both follow the path (a straight slide along +X
# between the true belt ends, or the quarter arc on a turn), so the item turns with the belt.
# Must be complete: the delivery action has written the whole pose via global_transform, so if
# only the position were written here the leftover yaw would remain on the item at the next
# pickup (item tilted).
func _apply_belt_pose():
	if not is_instance_valid(_hold_stack):
		return
	_hold_stack.position = _belt_position(_progress)
	_hold_stack.rotation = Vector3(0.0, _belt_yaw(_progress), 0.0)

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
# already gone (the stack clears itself), and when it falls back to "blocked" midway progress
# is still 1, so this is exactly the frame where "the item returns to the belt tail and stays
# blocked". The pickup's exit is "working" with progress already 0, so _apply_belt_pose lands
# the item exactly at the belt entrance -- where the pickup animation ends.
func set_state(in_state: String):
	if in_state == "delivering" or in_state == "picking":
		return
	_has_anchor = false
	_has_pick_anchor = false
	_deliver_progress = 0.0
	_pick_progress = 0.0
	_apply_belt_pose()

# delivery drop point (world pose), solved and sent by BuildingActor when entering the
# delivery phase.
func set_delivery_anchor(in_pose: Transform3D):
	_delivery_anchor = in_pose
	_has_anchor = true
	_apply_delivery(_deliver_progress)

# delivery action progress [0,1] (backend Conveyor.deliver_progress): pure sampling, no
# accumulated state, self-consistent on rebind/replay.
func set_deliver_progress(in_progress: float):
	_deliver_progress = clampf(in_progress, 0.0, 1.0)
	_apply_delivery(_deliver_progress)

func _apply_delivery(in_k: float):
	if not _has_anchor or not is_instance_valid(_hold_stack):
		return
	_hold_stack.global_transform = Trs.arc_lerp(_exit_world_pose(), _delivery_anchor, in_k)

# pickup start point (world pose), solved and sent by BuildingActor when entering the pickup phase.
func set_pick_anchor(in_pose: Transform3D):
	_pick_anchor = in_pose
	_has_pick_anchor = true
	_apply_pick(_pick_progress)

# pickup action progress [0,1] (backend Conveyor.pick_progress): pure sampling, no accumulated
# state, self-consistent on rebind/replay.
func set_pick_progress(in_progress: float):
	_pick_progress = clampf(in_progress, 0.0, 1.0)
	_apply_pick(_pick_progress)

func _apply_pick(in_k: float):
	if not _has_pick_anchor or not is_instance_valid(_hold_stack):
		return
	_hold_stack.global_transform = Trs.arc_lerp(_pick_anchor, _entry_world_pose(), in_k)

# the world pose the item should have at a rest point on the belt (in_progress 0 = entrance,
# 1 = exit). Recomputed every time, never cached -- still valid on pool rebind or on rebinding
# midway through an action. Deliberately does not read _hold_stack.scale: the actions write
# global_transform, so at that moment it may already be scaled (a drop point of "shrink to
# nothing" shrinks it), and using it as a start point would leave the item at the wrong size
# after an abort.
func _rest_world_pose(in_progress: float) -> Transform3D:
	return _rest_pose_for(in_progress, _bound_type())

# the world pose this belt would put an item of in_type at, at transport progress in_progress
# (0 = entrance, 1 = exit). Same derivation as _rest_world_pose, but the rest scale comes from
# in_type instead of the bound bag: a caller-supplied type is measured by the same yardstick
# (_item_scale_for), so both paths agree.
func _rest_pose_for(in_progress: float, in_type: String) -> Transform3D:
	var s: float = _item_scale_for(in_type)
	var item_scale: float = s if s > 0.0 else _hold_stack.scale.x
	var basis: Basis = Basis(Vector3.UP, _belt_yaw(in_progress)).scaled(Vector3.ONE * item_scale)
	var local := Transform3D(basis, _belt_position(in_progress))
	return global_transform * local

func _exit_world_pose() -> Transform3D:
	return _rest_world_pose(1.0)

func _entry_world_pose() -> Transform3D:
	return _rest_world_pose(0.0)

# rest pose (world TRS) this belt would put an item of in_item_type at, at transport progress
# in_progress (0 = entrance, 1 = exit). Public read-only query: BuildingActor resolves the
# landing point of a belt-to-belt hop with it -- the receiving belt's bag is still EMPTY while
# the item hops (it is only committed at the end), so a query that took the scale from the
# bound bag would come back with zero size. The scale is derived from in_item_type through the
# same yardstick as the bound-bag path (see _item_scale_for).
func get_belt_pose(in_progress: float, in_item_type: String) -> Transform3D:
	return _rest_pose_for(in_progress, in_item_type)

# world pose of the item at the belt entrance (progress 0) and exit (progress 1). Public
# read-only queries: the conveyor loop scene uses them to prove that adjacent belts' endpoints
# coincide on the shared cell edge -- for a straight piece and for a turn alike.
func get_entry_pose() -> Transform3D:
	return _entry_world_pose()

func get_exit_pose() -> Transform3D:
	return _exit_world_pose()

# item type changed (new item picked up / cleared after delivering) -> re-normalize the size
# by the new type.
func _on_bound_type_changed():
	_normalize_item_scale()

# scale the stack to a uniform world length by the current item type (see ITEM_LENGTH).
# The stack is in the root node's local space and the root node is a uniform scale (see
# conveyor.tscn: the art is 1.95 long, so 1/1.95 compresses it in one step to a one-cell
# piece). World length = prop native long axis x stack scale x root scale, so divide out the
# root scale first to derive the local scale the stack should use.
# invariant: the root node must stay a uniform scale, otherwise items would be stretched
# sideways.
func _normalize_item_scale():
	if not is_instance_valid(_hold_stack):
		return
	var s: float = _normalized_item_scale()
	if s <= 0.0:
		return
	_hold_stack.scale = Vector3(s, s, s)

# the **rest** local scale the current item should have on the belt surface; unknown type /
# missing model / degenerate root scale -> 0 (meaning "cannot compute").
# The same yardstick as _normalize_item_scale, split out so _exit_world_pose can take the
# rest size -- during the delivery animation _hold_stack.scale has been overwritten and can
# no longer be used as the "rest size".
func _normalized_item_scale() -> float:
	return _item_scale_for(_bound_type())

# the **rest** local scale an item of in_type should have on the belt surface. The single
# implementation of the size yardstick: the bound-bag path (_normalized_item_scale) and the
# caller-supplied-type query (get_belt_pose) both go through it, so an item is measured the
# same way no matter who asks. Unknown type / missing model / degenerate root scale -> 0.
func _item_scale_for(in_type: String) -> float:
	if in_type.is_empty() or not ItemStack.ITEM_MODEL_SCENES.has(in_type):
		return 0.0
	var root_scale: float = absf(scale.x)
	if root_scale <= 0.0:
		return 0.0
	return (ITEM_LENGTH / root_scale) / maxf(ItemStack.long_axis_of(in_type), 0.0001)

# the type that should currently be shown: prefer the bag's declared item_type (the conveyor
# writes it when it picks up goods), otherwise fall back to the per-item state carrier's type
# -- a stateful item's type is recorded on the carrier and bag.item_type is always empty for
# it (section 5.8).
func _bound_type() -> String:
	if not is_instance_valid(_bag):
		return ""
	if not _bag.item_type.is_empty():
		return _bag.item_type
	var carrier: Object = _bag.peek_state()
	if is_instance_valid(carrier):
		var carrier_type: Variant = carrier.get(&"type")
		if carrier_type is String:
			return str(carrier_type)
	return ""
