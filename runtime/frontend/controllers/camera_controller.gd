extends Camera3D
class_name CameraController

@export
var move_speed: float = 5

@export
var rotation_speed: float = 2

@export
var smooth_movement: bool = true

@export
var smooth_factor: float = 0.24

@export
var zoom_speed: float = 0.45

const MIN_HEIGHT: float = 2.1
const BASE_ASPECT: float = 16.0 / 9.0

# —— 触屏手势 ——
# 单指/鼠标拖动超过该像素阈值才判为"拖动相机";否则松手算作点击(tap)。
@export
var tap_max_distance: float = 16.0

# 双指捏合缩放灵敏度(屏幕像素 → 沿视线前进的距离)。
@export
var pinch_zoom_speed: float = 0.02

# 双指旋转灵敏度(屏幕夹角弧度 → 相机偏航角弧度)。
@export
var twist_rotate_speed: float = 1.0

var _base_fov: float = 0.0
const MOUSE_POINTER: int = -2
var _home: Transform3D = Transform3D.IDENTITY
var _map_size: Vector2i = Vector2i.ZERO
var _height: float = 0.0
var _anchor: Vector2 = Vector2.ZERO
var _velocity: Vector3 = Vector3.ZERO
var _turn: float = 0.0
var _mouse: MouseButton = MOUSE_BUTTON_NONE
var _pointers: Dictionary[int, Vector2] = {} # World pointer to viewport position.
var _pointer_start: Vector2 = Vector2.ZERO
var _pointer_dragged: bool = false
var _pinch_distance: float = 0.0
var _pinch_angle: float = 0.0
var _midpoint: Vector2 = Vector2.ZERO

var _visible_cells: Dictionary = {}       # current frame's visible cells (for external queries)
var _prev_visible_cells: Dictionary = {}
var _initialized: bool = false

signal viewing_axis_changed(new_axis: Dictionary[Vector2i, bool], old_axis: Dictionary[Vector2i, bool])
# 点击世界(未拖动的单指触摸 / 鼠标左键):由 LevelActor 转发给当前 Mode。
signal tapped(screen_position: Vector2)

# Expand vertically on narrower screens without moving the camera's ground focus.
func _on_size_changed():
	var view := get_viewport().get_visible_rect().size
	if view.x <= 0.0 or view.y <= 0.0:
		return
	var factor := maxf(1.0, BASE_ASPECT / view.aspect())
	fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(_base_fov) * 0.5) * factor))

func _ready():
	_base_fov = fov
	get_viewport().size_changed.connect(_on_size_changed)
	_on_size_changed()
	_home = global_transform
	_height = global_position.y

func set_map_size(in_size: Vector2i):
	_map_size = in_size

func reset_view():
	global_transform = _home
	_stop()

func _stop():
	_pointers.clear()
	_mouse = MOUSE_BUTTON_NONE
	_velocity = Vector3.ZERO
	_turn = 0.0
	_height = global_position.y

func _notification(in_what: int):
	if in_what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready():
		_stop()

func _unhandled_input(in_event: InputEvent):
	if not is_processing() or in_event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if in_event is InputEventKey and in_event.pressed and not in_event.echo and in_event.keycode == KEY_HOME:
		reset_view()
	elif in_event is InputEventScreenTouch and in_event.pressed:
		_begin(in_event.index, in_event.position)
	elif in_event is InputEventMouseButton and in_event.pressed and _pointers.is_empty():
		match in_event.button_index:
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if get_viewport().gui_get_hovered_control():
					return
				var sign_y := -1.0 if in_event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0
				var ticks: float = in_event.factor if in_event.factor > 0.0 else 1.0
				_anchor = in_event.position
				_height = _limit(_height * exp(sign_y * ticks * zoom_speed * 0.25))
			MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE:
				_mouse = in_event.button_index
				_begin(MOUSE_POINTER, in_event.position)

# Finish gestures captured on the map even when the cursor crosses the HUD.
func _input(in_event: InputEvent):
	if _pointers.is_empty() or in_event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if in_event is InputEventMouseMotion and _pointers.has(MOUSE_POINTER):
		_move(MOUSE_POINTER, in_event.position)
	elif in_event is InputEventMouseButton and not in_event.pressed and in_event.button_index == _mouse:
		_end(MOUSE_POINTER, in_event.position, _mouse == MOUSE_BUTTON_LEFT and not in_event.canceled)
		_mouse = MOUSE_BUTTON_NONE
	elif in_event is InputEventScreenDrag and _pointers.has(in_event.index):
		_move(in_event.index, in_event.position)
	elif in_event is InputEventScreenTouch and not in_event.pressed and _pointers.has(in_event.index):
		_end(in_event.index, in_event.position, not in_event.canceled)
	else:
		return
	get_viewport().set_input_as_handled()

func _process(in_delta: float):
	if _pointers.is_empty():
		var weight := 1.0 - pow(1.0 - clampf(smooth_factor, 0.01, 1.0), in_delta * 60.0) if smooth_movement else 1.0
		var input := Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_backward")
		var speed := move_speed * global_position.y / _home.origin.y
		var motion := Vector3(input.x, 0, input.y).rotated(Vector3.UP, rotation.y) * speed
		_velocity = _velocity.lerp(motion, weight)
		_turn = lerpf(_turn, Input.get_axis(&"rotate_right", &"rotate_left") * rotation_speed, weight)
		if _velocity.length_squared() > 0.000001:
			global_position += _velocity * in_delta
		if absf(_turn) > 0.0001:
			var center := get_viewport().get_visible_rect().get_center()
			_adjust(center, center, global_position.y, _turn * in_delta)
		if not is_equal_approx(_height, global_position.y):
			_adjust(_anchor, _anchor, lerpf(global_position.y, _height, weight), 0.0)
		_constrain()
	_update_viewing_axis()

func _limit(in_height: float) -> float:
	return clampf(in_height, MIN_HEIGHT, _home.origin.y * 1.55)

# Preserve the ground anchor through pan, orbit and zoom.
func _adjust(in_from: Vector2, in_to: Vector2, in_height: float, in_turn: float):
	var before := ground_point_from_screen(in_from)
	if not is_zero_approx(in_turn):
		rotation.y += in_turn
	global_position.y = in_height
	var after := ground_point_from_screen(in_to)
	if before.is_finite() and after.is_finite():
		global_position += Vector3(before.x - after.x, 0, before.z - after.z)

func _constrain():
	var axis := global_basis.z
	if _map_size == Vector2i.ZERO or axis.y <= 0.0:
		return
	var center := global_position - axis * (global_position.y / axis.y)
	var correction := Vector3(clampf(center.x, 0.0, _map_size.x - 1.0) - center.x, 0,
		clampf(center.z, 0.0, _map_size.y - 1.0) - center.z)
	if not correction.is_zero_approx():
		global_position += correction

func _begin(in_index: int, in_position: Vector2):
	if _pointers.is_empty():
		_height = global_position.y
		_turn = 0.0
		_velocity = Vector3.ZERO
		_pointer_start = in_position
		_pointer_dragged = _mouse == MOUSE_BUTTON_MIDDLE
	_pointers[in_index] = in_position
	if _pointers.size() == 2:
		_pointer_dragged = true
		_pinch_distance = 0.0
		_pinch()

func _end(in_index: int, in_position: Vector2, in_allow_tap: bool):
	_pointers.erase(in_index)
	if _pointers.is_empty():
		if in_allow_tap and not _pointer_dragged and not _past_threshold(in_index, in_position):
			tapped.emit(in_position)
	elif _pointers.size() == 2:
		_pinch_distance = 0.0
		_pinch()

func _past_threshold(in_index: int, in_position: Vector2) -> bool:
	return _pointer_start.distance_to(in_position) > (5.0 if in_index == MOUSE_POINTER else tap_max_distance)

func _move(in_index: int, in_position: Vector2):
	var previous := _pointers[in_index]
	_pointers[in_index] = in_position
	if _pointers.size() == 1:
		if not _pointer_dragged:
			if not _past_threshold(in_index, in_position):
				return
			previous = _pointer_start
			_pointer_dragged = true
		_adjust(previous, in_position, global_position.y, 0.0)
	elif _pointers.size() == 2:
		_pinch()
	_constrain()

func _pinch():
	var points := _pointers.values()
	var span: Vector2 = points[1] - points[0]
	var midpoint: Vector2 = (points[0] + points[1]) * 0.5
	if _pinch_distance > 0.0:
		_height = _limit(global_position.y - (span.length() - _pinch_distance) * pinch_zoom_speed)
		var angle := wrapf(span.angle() - _pinch_angle, -PI, PI)
		_adjust(_midpoint, midpoint, _height, -angle * twist_rotate_speed)
	_midpoint = midpoint
	_pinch_distance = span.length()
	_pinch_angle = span.angle()

func ground_point_from_screen(in_screen_position: Vector2) -> Vector3:
	var origin: Vector3 = project_ray_origin(in_screen_position)
	var direction: Vector3 = project_ray_normal(in_screen_position)
	if is_zero_approx(direction.y):
		return Vector3.INF
	var t: float = -origin.y / direction.y
	if t < 0.0:
		return Vector3.INF
	return origin + direction * t

# -------------------------------------------------------------------------- #
# Viewing Axis — determines which grid cells (cell size=1 on y=0 plane) are
# visible from the camera, and emits changes each frame via _process().
# -------------------------------------------------------------------------- #
func _update_viewing_axis():
	var current_visible := _get_visible_cells()
	_visible_cells = current_visible

	if not _initialized:
		_prev_visible_cells = current_visible
		_initialized = true
		return

	var new_cells: Dictionary = {}
	var removed_cells: Dictionary = {}

	for cell: Vector2i in current_visible:
		if not _prev_visible_cells.has(cell):
			new_cells[cell] = true

	for cell: Vector2i in _prev_visible_cells:
		if not current_visible.has(cell):
			removed_cells[cell] = true

	if not new_cells.is_empty() or not removed_cells.is_empty():
		viewing_axis_changed.emit(new_cells, removed_cells)

	_prev_visible_cells = current_visible


# Public query — lets external code (e.g. map_actor._on_cells_changed) skip
# cells that are outside the current camera frustum.
func is_axis_visible(in_axis: Vector2i) -> bool:
	if _visible_cells.is_empty():
		_visible_cells = _get_visible_cells()
	return _visible_cells.has(in_axis)

func is_position_visible(in_position: Vector2) -> bool:
	return is_axis_visible(in_position.round())

# Project 4 screen-corner rays onto y=0, then for every cell in the AABB
# of the resulting ground quadrilateral test all 4 corners with a 2D
# convex-polygon contain-ment test.  This avoids the sign-convention
# ambiguity of get_frustum() and correctly handles edge cells.
func _get_visible_cells() -> Dictionary:
	var viewport := get_viewport()
	var screen_size := viewport.get_visible_rect().size

	# 4 screen corners in UV winding order (TL→TR→BR→BL) so the projected
	# ground quadrilateral is convex rather than a bow-tie.
	var uvs := [
		Vector2(0, 0),
		Vector2(screen_size.x, 0),
		Vector2(screen_size.x, screen_size.y),
		Vector2(0, screen_size.y),
	]

	# Ground-plane intersection points → convex polygon on (x, z)
	var ground_verts: Array[Vector2] = []
	for uv in uvs:
		var origin := project_ray_origin(uv)
		var dir := project_ray_normal(uv)
		if dir.y < -0.0001:
			var t := -origin.y / dir.y
			if t > 0.0:
				var hit := origin + t * dir
				ground_verts.append(Vector2(hit.x, hit.z))

	if ground_verts.size() < 3:
		return {}

	# AABB of ground polygon
	var min_pos := Vector2(INF, INF)
	var max_pos := Vector2(-INF, -INF)
	for v in ground_verts:
		min_pos.x = min(min_pos.x, v.x)
		min_pos.y = min(min_pos.y, v.y)
		max_pos.x = max(max_pos.x, v.x)
		max_pos.y = max(max_pos.y, v.y)

	# Include camera position projected to ground
	min_pos.x = min(min_pos.x, global_position.x)
	min_pos.y = min(min_pos.y, global_position.z)
	max_pos.x = max(max_pos.x, global_position.x)
	max_pos.y = max(max_pos.y, global_position.z)

	# Safety margin for cells that straddle the polygon boundary
	var margin := 1.0
	min_pos -= Vector2(margin, margin)
	max_pos += Vector2(margin, margin)

	# Clamp to a reasonable world range
	var max_range := 500.0
	min_pos.x = clamp(min_pos.x, -max_range, max_range)
	min_pos.y = clamp(min_pos.y, -max_range, max_range)
	max_pos.x = clamp(max_pos.x, -max_range, max_range)
	max_pos.y = clamp(max_pos.y, -max_range, max_range)

	var x_from := floori(min_pos.x)
	var x_to := ceili(max_pos.x)
	var z_from := floori(min_pos.y)
	var z_to := ceili(max_pos.y)

	# Far-plane distance check (distance along view direction)
	var cam_pos := global_position
	var cam_dir := -global_transform.basis.z
	var far_dist := far  # Camera3D's far property

	var max_cells := 20000
	var cell_count := 0
	var visible: Dictionary = {}

	for x in range(x_from, x_to + 1):
		for z in range(z_from, z_to + 1):
			if cell_count >= max_cells:
				break

			var fx := float(x)
			var fz := float(z)
			if _cell_any_corner_in_view(fx, fz, ground_verts, cam_pos, cam_dir, far_dist):
				visible[Vector2i(x, z)] = true
				cell_count += 1

		if cell_count >= max_cells:
			break

	return visible


# Test whether the axis-aligned 1×1 cell centered at (cx, cz) intersects
# the convex ground polygon at all (SAT-based).  This catches cells that
# are only visible by a sliver because a polygon edge slices through them
# without including any corner — something pure corner-sampling misses.
static func _cell_intersects_ground(in_cx: float, in_cz: float, in_verts: Array[Vector2]) -> bool:
	var n := in_verts.size()
	if n < 3:
		return false

	const EPS := 0.0001

	# ---- helper: project verts + cell onto an axis and test separation ----
	var axes: Array[Vector2] = []
	# Rectangle axes
	axes.append(Vector2(1, 0))
	axes.append(Vector2(0, 1))
	# Polygon edge normals
	for i in range(n):
		var a := in_verts[i]
		var b := in_verts[(i + 1) % n]
		var edge := b - a
		axes.append(Vector2(-edge.y, edge.x).normalized())

	for axis in axes:
		var nx := axis.x
		var ny := axis.y
		# Project cell (half-size = 0.5)
		var cell_center_p: float = in_cx * nx + in_cz * ny
		var cell_min: float = cell_center_p - 0.5 * (abs(nx) + abs(ny))
		var cell_max: float = cell_center_p + 0.5 * (abs(nx) + abs(ny))
		# Project polygon
		var poly_min :=  INF
		var poly_max := -INF
		for v in in_verts:
			var p := v.x * nx + v.y * ny
			if p < poly_min: poly_min = p
			if p > poly_max: poly_max = p
		# Gap → separating axis → no intersection
		if cell_max < poly_min - EPS or poly_max < cell_min - EPS:
			return false

	return true


# Test all 4 corners of cell [cx, cx+1] × {0} × [cz, cz+1] against the
# ground-plane polygon and far-plane.  Returns true if ANY corner passes.
static func _cell_any_corner_in_view(
	in_cx: float, in_cz: float,
	in_ground_verts: Array[Vector2],
	in_cam_pos: Vector3, in_cam_dir: Vector3, in_far_dist: float,
) -> bool:
	# First check whether the cell as a whole intersects the ground polygon
	if not _cell_intersects_ground(in_cx, in_cz, in_ground_verts):
		return false

	# Now check far-plane: at least one corner must be within far distance
	var corners := [
		Vector2(in_cx - 0.5, in_cz - 0.5),
		Vector2(in_cx + 0.5, in_cz - 0.5),
		Vector2(in_cx - 0.5, in_cz + 0.5),
		Vector2(in_cx + 0.5, in_cz + 0.5),
	]
	for p in corners:
		var to_cell := Vector3(p.x, 0.0, p.y) - in_cam_pos
		if to_cell.dot(in_cam_dir) <= in_far_dist:
			return true
	# All corners are beyond far plane → treat as invisible
	return false
