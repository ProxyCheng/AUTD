class_name WorkshopRecipeRow
extends PanelContainer

signal move_requested(from_index: int, to_index: int)
signal drag_started(from_index: int, grab_offset_y: float)

const MUTED: Color = Color("b3c8d1")
const GOLD: Color = Color("ffd077")
const PAPER: Color = Color("fff3d7")

var recipe_index: int = -1
var _recipe: RecipeData = null
var _building: Workshop = null
var _is_active: bool = false
var _items: Array[Dictionary] = [] # Each entry holds type, meter and stock label.
var _bags: Array[Bag] = []

func setup(in_recipe: RecipeData, in_index: int, in_building: Workshop,
		in_is_active: bool = false):
	_disconnect_sources()
	_recipe = in_recipe
	recipe_index = in_index
	_building = in_building
	_is_active = in_is_active
	_build_items()
	_refresh_visual()
	if is_inside_tree():
		_connect_sources()
	else:
		_refresh_items()
		_refresh_progress()

func make_draggable():
	set_meta(&"drag_recipe_index", recipe_index)
	mouse_filter = Control.MOUSE_FILTER_PASS

func _enter_tree():
	_connect_sources()

func _exit_tree():
	_disconnect_sources()

func _connect_sources():
	if not is_instance_valid(_building):
		return
	if _is_active:
		_building.progress_changed.connect(_refresh_progress)
	for bag: Bag in _building.get_transfer_bags():
		bag.count_changed.connect(_refresh_items)
		_bags.append(bag)
	_refresh_items()
	_refresh_progress()

func _disconnect_sources():
	if is_instance_valid(_building) and _building.progress_changed.is_connected(_refresh_progress):
		_building.progress_changed.disconnect(_refresh_progress)
	for bag: Bag in _bags:
		if is_instance_valid(bag):
			bag.count_changed.disconnect(_refresh_items)
	_bags.clear()

func _ready():
	%Enabled.toggled.connect(_on_enabled_toggled)
	%Handle.draw.connect(_draw_handle)
	%Handle.resized.connect(%Handle.queue_redraw)
	%MoveUp.pressed.connect(_on_move_up_pressed)
	%MoveDown.pressed.connect(_on_move_down_pressed)

func _on_move_up_pressed():
	move_requested.emit(recipe_index, recipe_index - 1)

func _on_move_down_pressed():
	move_requested.emit(recipe_index, recipe_index + 1)

func _on_enabled_toggled(in_pressed: bool):
	if _building and recipe_index >= 0:
		_building.set_recipe_enabled(recipe_index, in_pressed)
		_refresh_visual()
		_refresh_progress()

func _draw_handle():
	var handle: Control = %Handle
	for row: int in 3:
		for col: int in 2:
			var offset := Vector2(col * 5 - 2.5, row * 5 - 5)
			handle.draw_circle(handle.size * 0.5 + offset, 1.4, MUTED)

func _refresh_visual():
	if not _recipe:
		return
	%Enabled.set_pressed_no_signal(_recipe.enabled)
	%Name.text = _recipe.label if not _recipe.label.is_empty() else _recipe.output.capitalize()
	%Name.add_theme_color_override(&"font_color", PAPER if _recipe.enabled else MUTED)
	%MoveUp.disabled = recipe_index <= 0
	%MoveDown.disabled = not _building or recipe_index >= _building.recipes.size() - 1
	var can_reorder := is_instance_valid(_building) and _building.recipes.size() > 1
	%Handle.visible = can_reorder
	%MoveUp.visible = can_reorder
	%MoveDown.visible = can_reorder
	%Items.modulate.a = 1.0 if _recipe.enabled else 0.45
	%Work.text = tr("%s work") % String.num(_recipe.workload_per_unit, 1).trim_suffix(".0")
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("20494b") if _is_active else Color("102630")
	panel.border_color = Color("56c9bb") if _is_active else Color("395463")
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(9)
	panel.set_content_margin_all(7)
	add_theme_stylebox_override(&"panel", panel)
	InspectorComponent.apply_bar_fill(%Progress, WorkProgressBar.COLOR_WORK)

func _build_items():
	for child: Node in %Items.get_children():
		%Items.remove_child(child)
		child.queue_free()
	_items.clear()
	if not _recipe:
		return
	for input: RecipeInputData in _recipe.inputs:
		if not _items.is_empty():
			%Items.add_child(_label("+", 13, MUTED))
		_add_item(input.item_type, input.count)
	if not _recipe.output.is_empty():
		if not _items.is_empty():
			%Items.add_child(_label("\u2192", 18, GOLD))
		_add_item(_recipe.output, _recipe.output_count)

func _label(in_text: String, in_size: int, in_color: Color) -> Label:
	var label := Label.new()
	label.text = in_text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override(&"font_size", in_size)
	label.add_theme_color_override(&"font_color", in_color)
	return label

func _add_item(in_type: String, in_amount: int):
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 50
	column.add_theme_constant_override(&"separation", 2)
	column.mouse_filter = Control.MOUSE_FILTER_PASS
	column.tooltip_text = tr("%s\nPer cycle above, stock / capacity below") % tr(in_type.capitalize())
	%Items.add_child(column)
	var amount := HBoxContainer.new()
	amount.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(amount)
	var texture := InspectorComponent.icon_for(in_type)
	if texture:
		var icon := TextureRect.new()
		icon.texture = texture
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.custom_minimum_size = Vector2(22, 22)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		amount.add_child(icon)
	else:
		amount.add_child(_label(in_type.capitalize(), 11, PAPER))
	amount.add_child(_label("\u00d7%d" % in_amount, 12, PAPER))
	var meter := ProgressBar.new()
	meter.custom_minimum_size.y = 5
	meter.show_percentage = false
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(meter)
	InspectorComponent.apply_bar_fill(meter, BuildingCapacityBar.COLOR_CAPACITY)
	var stock := _label("", 11, MUTED)
	column.add_child(stock)
	_items.append({"type": in_type, "meter": meter, "stock": stock})

func _refresh_items():
	if not is_instance_valid(_building):
		return
	for entry: Dictionary in _items:
		var meter: ProgressBar = entry.meter
		var stock: Label = entry.stock
		var capacity := _building.get_capacity(entry.type)
		var count := _building.get_stock(entry.type)
		meter.max_value = maxi(1, capacity)
		meter.value = count
		stock.text = "%d / %d" % [count, capacity] if capacity > 0 else "-"

func _refresh_progress():
	if not _recipe:
		return
	var active := _is_active and _recipe.enabled and is_instance_valid(_building)
	var progress := _building.progress if active else 0.0
	%Progress.value = progress * 100.0
	%ProgressLabel.text = "%d%%" % roundi(progress * 100.0) if active else ("Pending" if _recipe.enabled else "Off")
	%ProgressLabel.add_theme_color_override(&"font_color", GOLD if active else MUTED)

func _get_drag_data(in_at_position: Vector2) -> Variant:
	var index: int = get_meta(&"drag_recipe_index", -1)
	if index < 0 or not _recipe:
		return null
	drag_started.emit(index, in_at_position.y)
	# The list uses the original grab offset while moving between slots.
	return {"drag_recipe_index": index, "grab_offset_y": in_at_position.y}
