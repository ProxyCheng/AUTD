class_name StorageComponent
extends InspectorComponent

# Keep row widgets across stock changes. The base has no capacity limit.
var _rows: Array[Dictionary] = [] # Each row holds its container, icon, title and count.
var _bag: Bag = null

func supports(in_target: Object) -> bool:
	return in_target is MainBase

func _ready():
	if target:
		refresh()

func _connect_signals():
	_bag = (target as MainBase).get_display_bag()
	if is_instance_valid(_bag):
		_bag.count_changed.connect(refresh)

func _disconnect_signals():
	if is_instance_valid(_bag) and _bag.count_changed.is_connected(refresh):
		_bag.count_changed.disconnect(refresh)
	_bag = null

func refresh():
	if not is_node_ready():
		return
	var types: Array[String] = []
	if is_instance_valid(_bag):
		types = _bag.types()
	%summary.text = tr("In storage   %d") % (_bag.count if is_instance_valid(_bag) else 0)
	%EmptyLabel.visible = types.is_empty()
	while _rows.size() < types.size():
		_add_row()
	for i: int in _rows.size():
		var row: Dictionary = _rows[i]
		row.container.visible = i < types.size()
		if i >= types.size():
			continue
		var key := types[i]
		row.icon.texture = icon_for(key)
		row.title.text = key.capitalize()
		row.count.text = str(_bag.count_of(key))

func _add_row():
	var container := HBoxContainer.new()
	container.custom_minimum_size.y = 34
	container.add_theme_constant_override(&"separation", 9)
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	%Rows.add_child(container)
	var icon := TextureRect.new()
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.custom_minimum_size.x = 26
	container.add_child(icon)
	var title := Label.new()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	container.add_child(title)
	var count := Label.new()
	count.add_theme_color_override(&"font_color", BuildingCapacityBar.COLOR_CAPACITY)
	container.add_child(count)
	_rows.append({"container": container, "icon": icon, "title": title, "count": count})
