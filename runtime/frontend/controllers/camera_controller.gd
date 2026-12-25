extends Camera3D
class_name CameraController

@export
var move_speed: float = 5

@export
var rotation_speed: float = 3.0

@export
var smooth_movement: bool = true

@export
var smooth_factor: float = 0.24

@export
var zoom_speed: float = 0.45

const MIN_HEIGHT: float = 2.1
const BASE_ASPECT: float = 16.0 / 9.0
const MIN_PITCH: float = 34.0
const MAX_PITCH: float = 78.0
const TURN_STEP: float = PI / 4.0
@export_range(0.1, 0.6, 0.01) var orbit_degrees_per_pixel: float = 0.24

# -- Touch gestures --
# A touch or mouse drag must pass this distance before it pans; otherwise
# releasing counts as a tap.
@export
var tap_max_distance: float = 16.0

# Height scales with the inverse finger-span ratio raised to this exponent,
# so pinch zoom is proportional at every viewing distance.
@export_range(0.1, 2.0, 0.01)
var pinch_zoom_gain: float = 1.0

# Twist sensitivity (screen-space angle -> camera yaw).
@export
var twist_rotate_speed: float = 1.0

# Two fingers moving together vertically tilt the view, as in map apps.
@export_range(0.02, 0.5, 0.01)
var tilt_degrees_per_pixel: float = 0.18

const TILT_START_DISTANCE: float = 18.0
const TILT_SPAN_TOLERANCE: float = 0.10
const TILT_ANGLE_TOLERANCE: float = 0.10

# One-finger pan coasts after release, then settles exponentially.
@export
var fling_friction: float = 4.0
@export
var fling_min_speed: float = 0.8
@export
var fling_max_speed: float = 24.0

var _base_fov: float = 0.0
const MOUSE_POINTER: int = -2
var _home: Transform3D = Transform3D.IDENTITY
var _map_size: Vector2i = Vector2i.ZERO
var _height: float = 0.0
var _anchor: Vector2 = Vector2.ZERO
var _velocity: Vector3 = Vector3.ZERO
var _turn_remaining: float = 0.0
var _mouse: MouseButton = MOUSE_BUTTON_NONE
var _orbiting: bool = false
var _pointers: Dictionary[int, Vector2] = {} # World pointer to viewport position.
var _pointer_start: Vector2 = Vector2.ZERO
var _pointer_dragged: bool = false
var _pinch_distance: float = 0.0
var _pinch_angle: float = 0.0
var _midpoint: Vector2 = Vector2.ZERO
var _pinch_start_span: float = 0.0
var _pinch_start_angle: float = 0.0
var _pinch_tilt_y: float = 0.0
var _tilt_enabled: bool = false
var _pan_step: Vector3 = Vector3.ZERO
var _pan_velocity: Vector3 = Vector3.ZERO
var _fling_velocity: Vector3 = Vector3.ZERO
var _last_delta: float = 1.0 / 60.0

var _visible_cells: Dictionary[Vector2i, bool] = {} # Visible map axes to true.
var _last_view: Transform3D = Transform3D.IDENTITY
var _last_projection: Projection = Projection()
var _last_size: Vector2i = Vector2i.ZERO
var _initialized: bool = false

signal viewing_axis_changed(new_axis: Dictionary[Vector2i, bool], old_axis: Dictionary[Vector2i, bool])
# 点击世界(未拖动的单指触摸 / 鼠标左键):由 LevelActor 转发给当前 Mode。
signal tapped(screen_position: Vector2)
signal drag_cursor_changed(shape: Input.CursorShape)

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

func reveal_tile(in_axis: Vector2i, in_safe_area: Rect2):
	var target := Vector3(in_axis.x, 0.0, in_axis.y)
	if not is_position_behind(target) and in_safe_area.has_point(unproject_position(target)):
		return
	var anchor := ground_point_from_screen(in_safe_area.get_center())
	if not anchor.is_finite():
		return
	_stop()
	global_position += target - anchor
	_constrain()
	_update_viewing_axis()

func _stop():
	_pointers.clear()
	_mouse = MOUSE_BUTTON_NONE
	_orbiting = false
	_velocity = Vector3.ZERO
	_turn_remaining = 0.0
	_pan_step = Vector3.ZERO
	_pan_velocity = Vector3.ZERO
	_fling_velocity = Vector3.ZERO
	drag_cursor_changed.emit(Input.CURSOR_ARROW)
	_height = global_position.y

func _notification(in_what: int):
	if in_what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready():
		_stop()

func _unhandled_input(in_event: InputEvent):
	if not is_processing() or in_event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if in_event is InputEventKey and in_event.pressed:
		if in_event.ctrl_pressed or in_event.meta_pressed or in_event.alt_pressed:
			return
		if in_event.keycode == KEY_HOME and not in_event.echo:
			reset_view()
		elif _pointers.is_empty():
			match in_event.keycode:
				KEY_PLUS, KEY_EQUAL, KEY_KP_ADD:
					_zoom(get_viewport().get_visible_rect().get_center(), -1.0)
				KEY_MINUS, KEY_KP_SUBTRACT:
					_zoom(get_viewport().get_visible_rect().get_center(), 1.0)
	elif in_event is InputEventScreenTouch and in_event.pressed and _mouse == MOUSE_BUTTON_NONE:
		_begin(in_event.index, in_event.position)
	elif in_event is InputEventMouseButton and in_event.pressed and _pointers.is_empty():
		match in_event.button_index:
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if get_viewport().gui_get_hovered_control():
					return
				var sign_y := -1.0 if in_event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0
				var ticks: float = in_event.factor if in_event.factor > 0.0 else 1.0
				_zoom(in_event.position, sign_y * ticks)
			MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE:
				_mouse = in_event.button_index
				_orbiting = not in_event.shift_pressed if _mouse == MOUSE_BUTTON_MIDDLE else in_event.alt_pressed
				_begin(MOUSE_POINTER, in_event.position)
				if _pointer_dragged:
					drag_cursor_changed.emit(Input.CURSOR_DRAG if _orbiting else Input.CURSOR_MOVE)
				if _mouse == MOUSE_BUTTON_MIDDLE and _orbiting and in_event.double_click:
					_orbit(_home.basis)
				if _orbiting:
					get_viewport().set_input_as_handled()

# Finish gestures captured on the map even when the cursor crosses the HUD.
func _input(in_event: InputEvent):
	if _pointers.is_empty() or in_event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if in_event is InputEventMouseMotion and _pointers.has(MOUSE_POINTER):
		_move(MOUSE_POINTER, in_event.position)
	elif in_event is InputEventMouseButton and not in_event.pressed and in_event.button_index == _mouse:
		_end(MOUSE_POINTER, in_event.position, _mouse == MOUSE_BUTTON_LEFT and not in_event.canceled)
		_mouse = MOUSE_BUTTON_NONE
		_orbiting = false
		drag_cursor_changed.emit(Input.CURSOR_ARROW)
	elif in_event is InputEventScreenDrag and _pointers.has(in_event.index):
		_move(in_event.index, in_event.position)
	elif in_event is InputEventScreenTouch and not in_event.pressed and _pointers.has(in_event.index):
		_end(in_event.index, in_event.position, not in_event.canceled)
	else:
		return
	get_viewport().set_input_as_handled()

func _process(in_delta: float):
	_last_delta = in_delta
	if _pointers.is_empty():
		var weight := 1.0 - pow(1.0 - clampf(smooth_factor, 0.01, 1.0), in_delta * 60.0) if smooth_movement else 1.0
		var input := Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_backward")
		var speed := move_speed * global_position.y / _home.origin.y
		var motion := Vector3(input.x, 0, input.y).rotated(Vector3.UP, rotation.y) * speed
		_velocity = _velocity.lerp(motion, weight)
		if _velocity.length_squared() > 0.000001:
			global_position += _velocity * in_delta
		var left := Input.is_action_just_pressed(&"rotate_left")
		var right := Input.is_action_just_pressed(&"rotate_right")
		_keyboard_turn(in_delta, Input.get_axis(&"rotate_right", &"rotate_left"), int(left) - int(right))
		if not is_equal_approx(_height, global_position.y):
			_adjust(_anchor, _anchor, lerpf(global_position.y, _height, weight), 0.0)
		if _fling_velocity.length_squared() > 0.000001:
			var attempted := global_position + _fling_velocity * in_delta
			global_position = attempted
			_constrain()
			if global_position.is_equal_approx(attempted):
				_fling_velocity *= exp(-fling_friction * in_delta)
			else:
				_fling_velocity = Vector3.ZERO
		else:
			_constrain()
	else:
		if in_delta > 0.0:
			_pan_velocity = _pan_velocity.lerp(_pan_step / in_delta, 0.5)
		_pan_step = Vector3.ZERO
	_update_viewing_axis()

# A tap commits one eighth of a turn. Holding past that angle rotates freely.
func _keyboard_turn(in_delta: float, in_direction: float, in_press: int):
	_turn_remaining += TURN_STEP * in_press
	var step := rotation_speed * in_delta
	var angle := in_direction * step
	if not is_zero_approx(_turn_remaining):
		if is_zero_approx(in_direction) or in_direction * _turn_remaining < 0.0:
			angle = clampf(_turn_remaining, -step, step)
		_turn_remaining = move_toward(_turn_remaining, 0.0, step)
	if not is_zero_approx(angle):
		var center := get_viewport().get_visible_rect().get_center()
		_adjust(center, center, global_position.y, angle)

func _zoom(in_anchor: Vector2, in_ticks: float):
	_anchor = in_anchor
	_height = _limit(_height * exp(in_ticks * zoom_speed * 0.25))

func _limit(in_height: float) -> float:
	return clampf(in_height, MIN_HEIGHT, _home.origin.y * 1.55)

# Keep the center tile and viewing distance fixed unless a height limit intervenes.
func _orbit(in_basis: Basis):
	var focus := ground_point_from_screen(get_viewport().get_visible_rect().get_center())
	if not focus.is_finite():
		return
	var distance := global_position.distance_to(focus)
	_height = _limit(distance * in_basis.z.y)
	global_transform = Transform3D(in_basis, focus + in_basis.z * (_height / in_basis.z.y))
	_constrain()

func _drag_orbit(in_motion: Vector2):
	var angle := in_motion * deg_to_rad(orbit_degrees_per_pixel)
	var pitch := clampf(rotation.x - angle.y, -deg_to_rad(MAX_PITCH), -deg_to_rad(MIN_PITCH))
	_orbit(Basis.from_euler(Vector3(pitch, rotation.y - angle.x, 0.0)))

# Preserve the ground anchor through pan, orbit, zoom and tilt.
func _adjust(in_from: Vector2, in_to: Vector2, in_height: float, in_turn: float, in_pitch: float = 0.0) -> Vector3:
	var before := ground_point_from_screen(in_from)
	if not is_zero_approx(in_turn):
		rotation.y += in_turn
	if not is_zero_approx(in_pitch):
		rotation.x = clampf(rotation.x + in_pitch, -deg_to_rad(MAX_PITCH), -deg_to_rad(MIN_PITCH))
	global_position.y = in_height
	var after := ground_point_from_screen(in_to)
	var translation := Vector3.ZERO
	if before.is_finite() and after.is_finite():
		translation = Vector3(before.x - after.x, 0, before.z - after.z)
		global_position += translation
	return translation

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
		_turn_remaining = 0.0
		_velocity = Vector3.ZERO
		_pan_step = Vector3.ZERO
		_pan_velocity = Vector3.ZERO
		_fling_velocity = Vector3.ZERO
		_pointer_start = in_position
		_pointer_dragged = _mouse == MOUSE_BUTTON_MIDDLE or _orbiting
	_pointers[in_index] = in_position
	if _pointers.size() == 2:
		_pointer_dragged = true
		_pinch_distance = 0.0
		_pan_step = Vector3.ZERO
		_pan_velocity = Vector3.ZERO
		_fling_velocity = Vector3.ZERO
		_pinch()

func _end(in_index: int, in_position: Vector2, in_allow_tap: bool):
	_pointers.erase(in_index)
	if _pointers.is_empty():
		if in_allow_tap and not _pointer_dragged and not _past_threshold(in_index, in_position):
			tapped.emit(in_position)
		elif in_allow_tap and _pointer_dragged and in_index != MOUSE_POINTER:
			_start_fling()
		_pan_step = Vector3.ZERO
		_pan_velocity = Vector3.ZERO
	elif _pointers.size() == 2:
		_pinch_distance = 0.0
		_pinch()

func _start_fling():
	if _pan_step.length_squared() > 0.0:
		_pan_velocity = _pan_velocity.lerp(_pan_step / maxf(_last_delta, 0.001), 0.5)
		_pan_step = Vector3.ZERO
	if _pan_velocity.length() < fling_min_speed:
		_pan_velocity = Vector3.ZERO
		return
	_fling_velocity = _pan_velocity.limit_length(fling_max_speed)
	_pan_velocity = Vector3.ZERO

func _past_threshold(in_index: int, in_position: Vector2) -> bool:
	return _pointer_start.distance_to(in_position) > (5.0 if in_index == MOUSE_POINTER else tap_max_distance)

func _move(in_index: int, in_position: Vector2):
	var previous := _pointers[in_index]
	_pointers[in_index] = in_position
	if _pointers.size() == 1:
		if _orbiting:
			_drag_orbit(in_position - previous)
			return
		if not _pointer_dragged:
			if not _past_threshold(in_index, in_position):
				return
			_pointer_dragged = true
			if in_index == MOUSE_POINTER:
				drag_cursor_changed.emit(Input.CURSOR_MOVE)
		var moved := _adjust(previous, in_position, global_position.y, 0.0)
		if in_index != MOUSE_POINTER:
			_pan_step += moved
	elif _pointers.size() == 2:
		_pinch()
	_constrain()

func _pinch():
	var points := _pointers.values()
	var span: Vector2 = points[1] - points[0]
	var midpoint: Vector2 = (points[0] + points[1]) * 0.5
	var span_length: float = maxf(span.length(), 0.001)
	if _pinch_distance > 0.0:
		_height = _limit(global_position.y * pow(_pinch_distance / span_length, pinch_zoom_gain))
		var angle := wrapf(span.angle() - _pinch_angle, -PI, PI)
		var pitch := 0.0
		var angle_from_start := wrapf(span.angle() - _pinch_start_angle, -PI, PI)
		var span_changed := absf(span_length - _pinch_start_span) > _pinch_start_span * TILT_SPAN_TOLERANCE
		var twisted := absf(angle_from_start) > TILT_ANGLE_TOLERANCE
		var zoom_or_twist := span_changed or twisted
		if _tilt_enabled:
			# Fingers moving down tilt the view toward the horizon; up levels it.
			pitch = deg_to_rad(tilt_degrees_per_pixel) * (midpoint.y - _pinch_tilt_y)
			_pinch_tilt_y = midpoint.y
		elif zoom_or_twist:
			_pinch_tilt_y = midpoint.y
		elif absf(midpoint.y - _pinch_tilt_y) >= TILT_START_DISTANCE:
			_tilt_enabled = true
			_pinch_tilt_y = midpoint.y
		# Screen Y points down, so angle() grows clockwise. Yaw must follow it
		# for the ground to turn the same way as the fingers.
		_adjust(_midpoint, midpoint, _height, angle * twist_rotate_speed, pitch)
	else:
		_pinch_start_span = span_length
		_pinch_start_angle = span.angle()
		_pinch_tilt_y = midpoint.y
		_tilt_enabled = false
	_midpoint = midpoint
	_pinch_distance = span_length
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

# The camera can stay still while the simulation keeps moving.
func _update_viewing_axis():
	var view := get_camera_transform()
	var lens := get_camera_projection()
	if _initialized and view == _last_view and lens == _last_projection and _map_size == _last_size:
		return
	_last_view = view
	_last_projection = lens
	_last_size = _map_size
	var previous := _visible_cells
	_visible_cells = _get_visible_cells()
	if not _initialized:
		_initialized = true
		return
	var added: Dictionary[Vector2i, bool] = {} # Entering map axes.
	var removed: Dictionary[Vector2i, bool] = {} # Leaving map axes.
	for cell: Vector2i in _visible_cells:
		if not previous.has(cell):
			added[cell] = true
	for cell: Vector2i in previous:
		if not _visible_cells.has(cell):
			removed[cell] = true
	if not added.is_empty() or not removed.is_empty():
		viewing_axis_changed.emit(added, removed)

func is_axis_visible(in_axis: Vector2i) -> bool:
	if not _initialized:
		_update_viewing_axis()
	return _visible_cells.has(in_axis)

func is_position_visible(in_position: Vector2) -> bool:
	return is_axis_visible(in_position.round())

func _get_visible_cells() -> Dictionary[Vector2i, bool]:
	var visible: Dictionary[Vector2i, bool] = {} # Ground cells intersecting the view.
	var low := Vector2i.ZERO if _map_size != Vector2i.ZERO else Vector2i(-500, -500)
	var high := _map_size - Vector2i.ONE if _map_size != Vector2i.ZERO else Vector2i(500, 500)
	var screen := get_viewport().get_visible_rect().size
	var projected := Rect2()
	var bounded := true
	for corner: Vector2 in [Vector2.ZERO, Vector2(screen.x, 0), screen, Vector2(0, screen.y)]:
		var point := ground_point_from_screen(corner)
		if not point.is_finite():
			bounded = false
			break
		var ground := Vector2(point.x, point.z)
		projected = Rect2(ground, Vector2.ZERO) if corner == Vector2.ZERO else projected.expand(ground)
	if bounded:
		low = low.max(Vector2i((projected.position - Vector2.ONE * 0.5).ceil()))
		high = high.min(Vector2i((projected.end + Vector2.ONE * 0.5).floor()))

	# Each outward frustum plane limits the cell center to nx*x + nz*z <= d
	# plus the half-width of a unit square projected onto that normal.
	# Intersect these intervals once per row, including near and far clipping.
	var planes := get_frustum()
	for z: int in range(low.y, high.y + 1):
		var first := low.x
		var last := high.x
		for plane: Plane in planes:
			var nx := plane.normal.x
			var nz := plane.normal.z
			var limit := plane.d + 0.5 * (absf(nx) + absf(nz)) - nz * z
			if nx > 0.0:
				last = mini(last, floori(limit / nx))
			elif nx < 0.0:
				first = maxi(first, ceili(limit / nx))
			elif limit < 0.0:
				first = last + 1
			if first > last:
				break
		for x: int in range(first, last + 1):
			visible[Vector2i(x, z)] = true
	return visible
