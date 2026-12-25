class_name StockpileContentComponent
extends InspectorComponent

# Inventory and routing settings are owned by the selected stockpile.

var _type_label: Label = null
var _stock_bar: ProgressBar = null
var _stock_label: Label = null

func supports(in_target: Object) -> bool:
	return in_target is Stockpile

func _ready():
	for item: String in Stockpile.ITEM_TYPES:
		%goods.add_item(item.capitalize())
	for policy: String in Stockpile.POLICIES:
		%policy.add_item(policy.capitalize())
	%goods.item_selected.connect(_on_goods_selected)
	%policy.item_selected.connect(_on_policy_selected)
	_type_label = get_node_or_null("%TypeLabel") as Label
	_stock_bar = get_node_or_null("%StockBar") as ProgressBar
	_stock_label = get_node_or_null("%StockLabel") as Label
	# 库存条 = 容量占用率,与建筑头顶容量条(BuildingCapacityBar)同一语义、同一配色
	if _stock_bar:
		apply_bar_fill(_stock_bar, BuildingCapacityBar.COLOR_CAPACITY)
	# bind() 可能早于 _ready(组件节点先被面板绑定):此时补一次刷新
	if target:
		refresh()

func _connect_signals():
	var stockpile: Stockpile = target as Stockpile
	if stockpile:
		stockpile.content_type_changed.connect(refresh)
		stockpile.stored_count_changed.connect(refresh)
		stockpile.policy_changed.connect(refresh)
		stockpile.bag.incoming_changed.connect(refresh)

func _disconnect_signals():
	var stockpile: Stockpile = target as Stockpile
	if stockpile:
		stockpile.content_type_changed.disconnect(refresh)
		stockpile.stored_count_changed.disconnect(refresh)
		stockpile.policy_changed.disconnect(refresh)
		if is_instance_valid(stockpile.bag):
			stockpile.bag.incoming_changed.disconnect(refresh)

func _on_goods_selected(in_index: int):
	var pile := target as Stockpile
	if pile and not pile.set_content_type(Stockpile.ITEM_TYPES[in_index]):
		refresh()

func _on_policy_selected(in_index: int):
	var pile := target as Stockpile
	if pile and not pile.set_policy(Stockpile.POLICIES[in_index]):
		refresh()

func _notification(in_what: int):
	if in_what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready() and is_instance_valid(target):
		refresh()

func refresh():
	var stockpile: Stockpile = target as Stockpile
	if not stockpile:
		return
	if _type_label:
		_type_label.text = stockpile.content_type.capitalize() if stockpile.content_type else "Empty"
		if stockpile.conveyor_only:
			_type_label.text = tr("%s / Belt only") % tr(stockpile.content_type.capitalize())
		%item_icon.texture = icon_for(stockpile.content_type)
		%item_icon.visible = %item_icon.texture != null
	if _stock_bar:
		var cap: int = stockpile.capacity
		var stock: int = stockpile.stored_count
		_stock_bar.max_value = maxi(cap, 1)
		_stock_bar.value = clampf(float(stock) / float(maxi(cap, 1)), 0.0, 1.0) * _stock_bar.max_value
	if _stock_label:
		_stock_label.text = "%d / %d" % [stockpile.stored_count, stockpile.capacity]
	if not _type_label:
		return
	%goods.visible = not stockpile.conveyor_only
	%policy.visible = not stockpile.conveyor_only
	%detail.visible = not stockpile.conveyor_only
	if stockpile.conveyor_only:
		return
	%goods.select(Stockpile.ITEM_TYPES.find(stockpile.content_type))
	%goods.disabled = not stockpile.can_change_content()
	%policy.select(Stockpile.POLICIES.find(stockpile.policy))
	var detail := tr("Accept deliveries and supply nearby requests.")
	match stockpile.policy:
		"collect":
			detail = tr("Refill to %d when workers are free.") % Stockpile.BUFFER
		"distribute":
			detail = tr("Supply requests before the base.")
	if stockpile.bag.incoming > 0:
		detail += "\n" + tr("Incoming: %d. Wait before switching.") % stockpile.bag.incoming
	elif stockpile.stored_count > 0:
		detail += "\n" + tr("Empty storage to change items.")
	%detail.text = detail
