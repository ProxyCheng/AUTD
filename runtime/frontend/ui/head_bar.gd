class_name HeadBar
extends ProgressBar

# A negative reading hides the bar. Keep the true ratio in Range and
# reserve a visible pixel for tiny positive quantities only when drawing.
const HEIGHT: float = 10.0
const BAR_GAP_PX: float = 5.0
const TOP_GAP_WORLD: float = 0.1
const TRACK_ORIGIN: Vector2 = Vector2(11, 3)
const FRAME: Color = Color("162d39")
const WELL: Color = Color("415465")

var host: Node3D = null
var model: Node3D = null
var model_height: float = 0.0
var allow_auto_position: bool = true
var _ink: Color = Color.WHITE

func setup(in_host: Node3D, in_model: Node3D):
	host = in_host
	model = in_model
	_refresh_model_height()

func _value() -> float:
	return -1.0

@warning_ignore("unused_parameter")
func _update_visual(in_value: float):
	pass

func _ready():
	show_percentage = false
	step = 0.0
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size.y = HEIGHT
	var blank := StyleBoxEmpty.new()
	add_theme_stylebox_override(&"background", blank)
	add_theme_stylebox_override(&"fill", blank)

@warning_ignore("unused_parameter")
func _process(in_delta: float):
	if not refresh_reading() or not allow_auto_position:
		return
	var camera := get_viewport().get_camera_3d()
	if not host or model_height <= 0.0 or not camera:
		hide()
		return
	var screen := project_screen(host, model_height, camera)
	visible = screen.x >= 0.0
	position = (screen - Vector2(size.x * 0.5, size.y + BAR_GAP_PX)).round()

func refresh_reading() -> bool:
	var reading := _value()
	visible = reading >= 0.0
	if visible:
		ratio = clampf(reading, 0.0, 1.0)
		_update_visual(ratio)
	return visible

func set_fill_color(in_color: Color):
	if _ink == in_color:
		return
	_ink = in_color
	queue_redraw()

func _track_width() -> float:
	return maxf(size.x - TRACK_ORIGIN.x - 3.0, 1.0)

func _fill_size(in_ratio: float) -> Vector2:
	var width := _track_width()
	var pixels := roundf(width * in_ratio)
	if in_ratio > 0.0 and in_ratio < 1.0:
		pixels = clampf(pixels, 1.0, maxf(1.0, width - 1.0))
	return Vector2(pixels, 4.0)

func _draw():
	var width := _track_width()
	draw_rect(Rect2(1, 2, size.x - 2, HEIGHT - 1), Color("14212c55"))
	draw_rect(Rect2(0, 2, size.x, HEIGHT - 4), FRAME)
	draw_rect(Rect2(1, 1, size.x - 2, HEIGHT - 2), FRAME)
	draw_rect(Rect2(2, 0, size.x - 4, HEIGHT), FRAME)
	draw_rect(Rect2(TRACK_ORIGIN, Vector2(width, 4)), WELL)
	var fill := _fill_size(ratio)
	if fill.x > 0.0:
		draw_rect(Rect2(TRACK_ORIGIN, fill), _ink)
		draw_rect(Rect2(TRACK_ORIGIN, Vector2(fill.x, 1)), Color(1, 1, 1, 0.32))
	_draw_mark(_ink)

@warning_ignore("unused_parameter")
func _draw_mark(in_color: Color):
	pass

static func project_screen(in_host: Node3D, in_model_height: float,
		in_camera: Camera3D) -> Vector2:
	var anchor := in_host.global_position + Vector3.UP * (in_model_height + TOP_GAP_WORLD)
	if in_camera.is_position_behind(anchor):
		return Vector2(-1.0, 0.0)
	return in_camera.unproject_position(anchor)

func _refresh_model_height():
	model_height = 0.0
	if not model:
		return
	var box := measure_box(model, self_host())
	if box.size == Vector3.ZERO:
		return
	model_height = box.end.y

func self_host() -> Node3D:
	return host if host else model

static func measure_box(in_node: Node3D, in_probe: Node3D) -> AABB:
	var min_p := Vector3.INF
	var max_p := -Vector3.INF
	for visual: VisualInstance3D in collect_visual_instances(in_node):
		var to_probe := chain_to(visual, in_probe)
		var aabb: AABB = visual.get_aabb()
		var corners := [
			aabb.position,
			aabb.position + Vector3(aabb.size.x, 0, 0),
			aabb.position + Vector3(0, aabb.size.y, 0),
			aabb.position + Vector3(0, 0, aabb.size.z),
			aabb.position + Vector3(aabb.size.x, aabb.size.y, 0),
			aabb.position + Vector3(aabb.size.x, 0, aabb.size.z),
			aabb.position + Vector3(0, aabb.size.y, aabb.size.z),
			aabb.end,
		]
		for corner: Vector3 in corners:
			var p: Vector3 = to_probe * corner
			min_p = min_p.min(p)
			max_p = max_p.max(p)
	if min_p == Vector3.INF:
		return AABB()
	return AABB(min_p, max_p - min_p)

static func chain_to(in_node: Node3D, in_probe: Node3D) -> Transform3D:
	var acc := Transform3D.IDENTITY
	var current: Node3D = in_node
	while current != in_probe:
		acc = current.transform * acc
		current = current.get_parent() as Node3D
		if not current:
			break
	return acc

static func collect_visual_instances(in_node: Node) -> Array[VisualInstance3D]:
	var visuals: Array[VisualInstance3D] = []
	for child: Node in in_node.get_children():
		if child is VisualInstance3D:
			visuals.append(child as VisualInstance3D)
		visuals.append_array(collect_visual_instances(child))
	return visuals
