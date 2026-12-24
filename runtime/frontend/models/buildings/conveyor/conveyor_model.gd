@tool
class_name ConveyorModel
extends Node3D

# Each path shares one mesh across the whole map. The slats scroll in
# progress space so a turn and a straight segment both take one cell tick.
const TRACK: ShaderMaterial = preload("res://runtime/frontend/models/buildings/conveyor/track.tres")
const DEFAULT_SPEED: float = 1.0 / Conveyor.CELL_TRAVEL_SECONDS
const TURN_STEPS: int = 12
const OAK: Color = Color("ab6033")
const BRASS: Color = Color("ffc04c")
const IRON: Color = Color("5c606e")
const CHARCOAL: Color = Color("393844")

static var _meshes: Dictionary[int, ArrayMesh] = {} # { path variant: shared track }
static var _travel: float = 0.0
var _variant: int = VARIANT_STRAIGHT

# one ItemStack per item slot (hold_stack_0..N in conveyor.tscn). The model poses each active
# one at its own progress; the rest are hidden. _stack_types caches what each stack currently
# shows so a type only rebuilds its props when it really changes (rebuilding every frame would
# churn the item meshes).
@onready var _stack_0: ItemStack = %hold_stack_0
@onready var _stack_1: ItemStack = %hold_stack_1
@onready var _stack_2: ItemStack = %hold_stack_2
var _stacks: Array[ItemStack] = []
var _stack_types: Array[String] = []

# the transit list currently shown (Array of { type: String, progress: float, phase: String }),
# index 0 = front. Re-posed whenever it or an action progress changes.
var _items: Array[Dictionary] = []

# -- payload geometry (model local space) --
# The scene rotates local +X toward -Z. Use exact cell edges on every path.
const BELT_INPUT_X: float = -0.975
const BELT_OUTPUT_X: float = 0.975
const CLEARANCE: float = 1.30
const BELT_TOP_Y: float = CLEARANCE + 0.105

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

# The item is drawn lying ACROSS the belt: its long axis (the prop's local +Z, the model's +Z)
# is perpendicular to travel, so two independent world extents must fit --
#   * ACROSS the belt: leave room for the side rails.
#   * ALONG the belt: the prop's other horizontal axis (its local +X, which the yaw leaves along
#     travel) must fit one slot, because up to Conveyor.CAPACITY items share the one-cell length.
# A single uniform scale is the tighter of the two, so a long thin prop (arrow) stays long across
# the belt and reads clearly, while a cube-ish one (stone) is bounded by the along-belt slot.
const ITEM_ACROSS_LENGTH: float = 0.31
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

# Called once per simulation step, including in the standalone loop scene.
# A shared material keeps neighboring tiles in phase after actor recycling.
static func advance_surface(in_delta: float):
	_travel = fposmod(_travel + in_delta * DEFAULT_SPEED, 1.0)
	TRACK.set_shader_parameter(&"travel", _travel)

func _ready():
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

func _apply_variant():
	if not _meshes.has(_variant):
		_meshes[_variant] = _make_track()
	%track.mesh = _meshes[_variant]
	_repose()

# Sweep rectangular sections over the same position and yaw as the cargo.
# The local frame is (progress, height above ground, lateral offset).
func _make_track() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(TRACK)
	surface.set_smooth_group(-1)
	_strip(surface, CHARCOAL, 0.0, 1.0, -0.35, 0.35, CLEARANCE, BELT_TOP_Y, true)
	for side: float in [-1.0, 1.0]:
		var rail := side * 0.384
		_strip(surface, OAK, 0.0, 1.0, rail - 0.046, rail + 0.046, CLEARANCE, BELT_TOP_Y + 0.03)
		_strip(surface, BRASS, 0.0, 1.0, rail - 0.038, rail + 0.038, BELT_TOP_Y + 0.03, BELT_TOP_Y + 0.044)
		for p: float in [0.10, 0.90]:
			_strip(surface, IRON, p - 0.032, p + 0.032, rail - 0.06, rail + 0.06, CLEARANCE, BELT_TOP_Y + 0.06)
		_strip(surface, IRON, 0.04, 0.96, rail - 0.044, rail + 0.044, 1.21, CLEARANCE)
	# Use the same corner posts on straight and curved pieces. Curving the posts
	# with the inside rail would collapse two of them into the bend's pivot.
	var input_z := 0.77 if _variant == VARIANT_TURN_POS_Z else -0.77
	for x: float in [-0.80, 0.80]:
		for z: float in [-0.77, 0.77]:
			if _variant != VARIANT_STRAIGHT and x < 0.0 and z != input_z:
				continue
			_beam(surface, CHARCOAL, x, z, 0.19, 0.19, 0.0, 0.16)
			_beam(surface, OAK, x, z, 0.103, 0.103, 0.15, 1.22)
			_beam(surface, BRASS, x, z, 0.134, 0.134, 0.16, 0.22)
			_beam(surface, Color("268b89"), x, z, 0.144, 0.144, 1.04, 1.22)
			_beam(surface, BRASS, x, z, 0.144, 0.144, CLEARANCE, CLEARANCE + 0.04)
		if x > 0.0 or _variant == VARIANT_STRAIGHT:
			_beam(surface, IRON, x, 0, 0.144, 1.69, 1.21, CLEARANCE)
	if _variant != VARIANT_STRAIGHT:
		_beam(surface, IRON, 0, input_z, 1.744, 0.144, 1.21, CLEARANCE)
	surface.generate_normals()
	surface.index()
	return surface.commit()

func _beam(in_surface: SurfaceTool, in_color: Color, in_x: float, in_z: float, in_width: float, in_depth: float, in_bottom: float, in_top: float):
	var box := AABB(Vector3(in_x - in_width * 0.5, in_bottom, in_z - in_depth * 0.5), Vector3(in_width, in_top - in_bottom, in_depth))
	in_surface.set_color(in_color.srgb_to_linear())
	for face: Vector4i in [Vector4i(0, 1, 3, 2), Vector4i(4, 6, 7, 5), Vector4i(0, 4, 5, 1),
			Vector4i(2, 3, 7, 6), Vector4i(0, 2, 6, 4), Vector4i(1, 5, 7, 3)]:
		_quad(in_surface, box.get_endpoint(face.w), box.get_endpoint(face.z), box.get_endpoint(face.y), box.get_endpoint(face.x))

func _strip(in_surface: SurfaceTool, in_color: Color, in_start: float, in_end: float,
		in_left: float, in_right: float, in_bottom: float, in_top: float, in_deck: bool = false):
	var steps := 1 if _variant == VARIANT_STRAIGHT else ceili((in_end - in_start) * TURN_STEPS)
	var previous := PackedVector3Array()
	var last := in_start
	in_surface.set_color(in_color.srgb_to_linear())
	for i: int in range(steps + 1):
		var p := lerpf(in_start, in_end, float(i) / steps)
		var origin := _belt_position(p) - Vector3.UP * BELT_TOP_Y
		var lateral := Vector3.BACK.rotated(Vector3.UP, _belt_yaw(p))
		var a := origin + lateral * in_left
		var b := origin + lateral * in_right
		var corners := PackedVector3Array([
			a + Vector3.UP * in_top, b + Vector3.UP * in_top,
			b + Vector3.UP * in_bottom, a + Vector3.UP * in_bottom])
		if i == 0:
			_quad(in_surface, corners[0], corners[1], corners[2], corners[3])
		else:
			for j: int in 4:
				var k := (j + 1) % 4
				_quad(in_surface, previous[j], corners[j], corners[k], previous[k],
					last, p, in_deck and j == 0)
		previous = corners
		last = p
	_quad(in_surface, previous[3], previous[2], previous[1], previous[0])

func _quad(in_surface: SurfaceTool, in_a: Vector3, in_b: Vector3, in_c: Vector3,
		in_d: Vector3, in_start: float = 0.0, in_end: float = 0.0, in_deck: bool = false):
	var vertices := [in_a, in_b, in_c, in_d]
	for i: int in [0, 1, 2, 0, 2, 3]:
		var u := in_end if i == 1 or i == 2 else in_start
		var v := 0.0 if i < 2 else 1.0
		in_surface.set_uv(Vector2(u, v if in_deck else -1.0))
		in_surface.add_vertex(vertices[i])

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
