class_name Stockpile
extends Building

const CAPACITY: int = 50
const DEFAULT_ITEM_TYPE: String = "arrow"
const ITEM_TYPES: Array[String] = ["arrow", "cannonball", "log", "stone", "axe", "pickaxe", "hammer"]
const POLICIES: Array[String] = ["balanced", "collect", "distribute"]
const BUFFER: int = 10
signal policy_changed()
var policy: String:
	get:
		return _policy
var _policy: String = "balanced"

var bag: Bag = null
var conveyor_only: bool:
	get:
		return data and data.conveyor_only

func is_removable() -> bool:
	return not conveyor_only

# 当前存放的物品类型(派生自 bag.item_type;空仓时可更换)。
var content_type: String:
	get:
		return bag.item_type if bag else DEFAULT_ITEM_TYPE
signal content_type_changed()

# 料堆容量(只读,供 frontend 归一化显示)
var capacity: int = CAPACITY:
	get:
		return capacity

# 存量镜像(bag.count 的对外可观察副本)。setter 只由内部 _sync_stored_count 驱动。
var stored_count: int = 0:
	get:
		return stored_count
	set(in_count):
		if in_count == stored_count:
			return
		stored_count = in_count
		stored_count_changed.emit()
signal stored_count_changed()

func _ready():
	bag = Bag.new()
	bag.name = "Bag"
	bag.item_type = DEFAULT_ITEM_TYPE
	bag.max_count = CAPACITY
	bag.preferred_min_count = 0
	bag.preferred_max_count = CAPACITY
	bag.access_position = Vector2(axis)
	add_child(bag)
	bag.owner = owner
	bag.count_changed.connect(_sync_stored_count)
	bag.item_type_changed.connect(_on_bag_item_type_changed)
	if construction:
		construction_finished.connect(_register_bag, CONNECT_ONE_SHOT)
	elif not conveyor_only:
		_register_bag()
	if data and not data.initial_items.is_empty():
		assert(data.initial_items.size() == 1, "A stockpile stores one item type")
		bag.item_type = data.initial_items.keys()[0]
		bag.add_count(data.initial_items[bag.item_type])
	_sync_stored_count()

func _exit_tree():
	if not conveyor_only:
		_unregister_bag()

# 更换存储物品:仅空仓时允许(换品需先清空)。失败返回 false。
func set_content_type(in_type: String) -> bool:
	if in_type == content_type:
		return true
	if not ITEM_TYPES.has(in_type) or not can_change_content():
		return false
	var logistics := _get_logistics()
	if logistics:
		logistics.cancel_transfers_for(bag)
		if not can_change_content():
			return false
	bag.item_type = in_type
	_request_update()
	return true

func can_change_content() -> bool:
	return bag and not conveyor_only and stored_count == 0 and bag.incoming == 0

func set_policy(in_policy: String) -> bool:
	if conveyor_only or not bag or not POLICIES.has(in_policy):
		return false
	if _policy == in_policy:
		return true
	_policy = in_policy
	bag.preferred_min_count = BUFFER if _policy == "collect" else 0
	bag.set_limit(false, false, bag.preferred_min_count)
	bag.preferred_max_count = 0 if _policy == "distribute" else CAPACITY
	bag.deposit_priority = Bag.DEPOSIT_FIRST if _policy == "collect" else 0
	bag.withdraw_priority = Bag.WITHDRAW_FIRST + 1 if _policy == "distribute" else 0
	bag.transport_priority = -1
	_request_update()
	policy_changed.emit()
	return true

func _request_update():
	var logistics := _get_logistics()
	if logistics and logistics.bags.has(bag.id):
		logistics.refresh_policy(bag)

# 入库/出库入口,返回实际生效数量。
# 注意语义:这是"凭空造件/凭空销毁"的原语(入库造新件、出库丢弃),**不是搬运** ——
# 仓间搬物品必须走 Bag.move_to(搬实例本身,有状态物品的耐久等按件状态才不会被重置)。
func store(in_count: int) -> int:
	if not bag:
		return 0
	return bag.add_count(in_count)

func take(in_count: int) -> int:
	if not bag:
		return 0
	return bag.remove_count(in_count)

func is_full() -> bool:
	return stored_count >= CAPACITY

# bag.count 变化 → 同步镜像属性,经 setter 触发 stored_count_changed
func _sync_stored_count():
	stored_count = bag.count if bag else 0

func get_display_bag() -> Bag:
	return bag

# 单仓建筑:名下唯一的仓就是可搬运的那只。
func get_transfer_bags() -> Array[Bag]:
	var bags: Array[Bag] = [bag]
	return bags

# bag.item_type 变化 → 转发为 content_type_changed(供 UI/表现)。
func _on_bag_item_type_changed():
	content_type_changed.emit()

func _register_bag():
	var logistics: Logistics = _get_logistics()
	if logistics:
		logistics.register_bag(bag)

func _unregister_bag():
	var logistics: Logistics = _get_logistics()
	if logistics:
		logistics.unregister_bag(bag.id)

func _get_logistics() -> Logistics:
	if not Level.current:
		return null
	return Level.current.logistics
