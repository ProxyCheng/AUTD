class_name TransportLimitsComponent
extends InspectorComponent

var _bags: Array[Bag] = []
var _selected: Bag = null

func supports(in_target: Object) -> bool:
	if in_target is Stockpile:
		return not in_target.conveyor_only
	return in_target is Workshop and in_target is not ConstructionSite and not in_target.get_transfer_bags().is_empty()

func _ready():
	%cargo.item_selected.connect(_on_cargo_selected)
	%worker_fill.value_changed.connect(_on_limit_changed.bind(false, false))
	%belt_fill.value_changed.connect(_on_limit_changed.bind(true, false))
	%worker_keep.value_changed.connect(_on_limit_changed.bind(false, true))
	%belt_keep.value_changed.connect(_on_limit_changed.bind(true, true))
	if target:
		refresh()

func _connect_signals():
	var building := target as Building
	_bags.assign(building.get_transfer_bags())
	_on_cargo_selected(0)

func _disconnect_signals():
	_disconnect_bag()
	_bags.clear()

func _disconnect_bag():
	if is_instance_valid(_selected):
		_selected.count_changed.disconnect(refresh)
		_selected.incoming_changed.disconnect(refresh)
		_selected.item_type_changed.disconnect(_update_items)
		_selected.limits_changed.disconnect(refresh)
	_selected = null

func _on_cargo_selected(in_index: int):
	_disconnect_bag()
	_selected = _bags[in_index]
	_selected.count_changed.connect(refresh)
	_selected.incoming_changed.connect(refresh)
	_selected.item_type_changed.connect(_update_items)
	_selected.limits_changed.connect(refresh)
	_update_items()

func _update_items():
	if not is_node_ready():
		return
	%cargo.clear()
	for bag: Bag in _bags:
		%cargo.add_item(bag.item_type.capitalize())
	%cargo.select(_bags.find(_selected))
	%cargo.disabled = _bags.size() == 1
	%heading.visible = target is not Stockpile
	refresh()

func _on_limit_changed(in_value: float, in_belt: bool, in_reserve: bool):
	if is_instance_valid(_selected):
		_selected.set_limit(in_belt, in_reserve, roundi(in_value))

func _notification(in_what: int):
	if in_what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		refresh()

func refresh():
	if not is_node_ready() or not is_instance_valid(_selected):
		return
	if %cargo.item_count == 0:
		_update_items()
		return
	%quantity.text = "%d / %d" % [_selected.count, _selected.max_count]
	%worker_fill_row.visible = _selected.supports_refill()
	%belt_fill_row.visible = _selected.supports_refill()
	%worker_keep_row.visible = _selected.supports_reserve()
	%belt_keep_row.visible = _selected.supports_reserve()
	_sync(%worker_fill, %worker_fill_value, _selected.refill_target(false))
	_sync(%belt_fill, %belt_fill_value, _selected.refill_target(true))
	_sync(%worker_keep, %worker_keep_value, _selected.reserve(false))
	_sync(%belt_keep, %belt_keep_value, _selected.reserve(true))
	if _selected.incoming > 0:
		%hint.text = tr("Workers bringing %d. Already counted.") % _selected.incoming
	elif _selected.supports_refill():
		%hint.text = tr("Set fill to 0 to stop that supply route.")
	else:
		%hint.text = tr("Only units above the reserve can leave.")

func _sync(in_slider: HSlider, in_label: Label, in_value: int):
	in_slider.set_block_signals(true)
	in_slider.max_value = _selected.max_count
	in_slider.value = in_value
	in_slider.set_block_signals(false)
	in_label.text = str(in_value)
