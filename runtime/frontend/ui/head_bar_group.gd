class_name HeadBarGroup
extends VBoxContainer

@export var notice: Control = null

var host: Node3D = null
var model_height: float = 0.0
var _bars: Array[HeadBar] = []

func setup(in_host: Node3D, in_model: Node3D):
	host = in_host
	model_height = HeadBar.measure_box(in_model, host).end.y if in_model and host else 0.0

func _ready():
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child: Node in get_children():
		if child is HeadBar:
			child.allow_auto_position = false
			child.set_process(false)
			_bars.append(child)

func bind_source(in_data: Object):
	for bar: HeadBar in _bars:
		bar.call(&"configure", in_data)
	if not in_data:
		hide()

@warning_ignore("unused_parameter")
func _process(in_delta: float):
	var camera := get_viewport().get_camera_3d()
	if not host or model_height <= 0.0 or not camera or not host.is_visible_in_tree():
		hide()
		return
	var screen := HeadBar.project_screen(host, model_height, camera)
	if screen.x < 0.0:
		hide()
		return
	# Read each source once. Shrink the box again when a second row goes away.
	var rows := 0
	for bar: HeadBar in _bars:
		if bar.refresh_reading():
			rows += 1
	var notice_height := 0.0
	if notice and notice.visible:
		notice_height = notice.get_combined_minimum_size().y
	visible = rows > 0 or notice_height > 0.0
	if visible:
		var gaps := rows if notice_height > 0.0 else rows - 1
		size.y = notice_height + rows * HeadBar.HEIGHT + gaps * get_theme_constant(&"separation")
		position = (screen - Vector2(size.x * 0.5, size.y + HeadBar.BAR_GAP_PX)).round()
