class_name Bag
extends Node

# 物品仓库(挂在建筑/实体下,由 Logistics 统一调度搬运)。
#
# 内容:Array[BagItem] —— 每格是"同类型的若干件":
#   * 散料(原木/石头/箭/炮弹…):只记 item_type + count,同类型**恒合并成一格**;
#   * 有状态物品(工具耐久、未来的保鲜度…):count 恒 1、state 指向该件的载体,**每件各占一格**。
#
# 单类型 vs 多类型:仓**结构上支持**装多种物品(按类型各占一格),但绝大多数仓只用一种类型
# (item_type 声明,Logistics 按它做单类型供需撮合)。多类型目前只用在**工人随身仓**上 ——
# 它不注册 Logistics,故供需撮合不受影响;此时 item_type 表示"主要类型",按类型读写走
# *_of 系列,展示侧用 ItemStack.bind(bag, type) 绑到指定类型。
#
# 三层数量语义(count 为整仓件数,各类型求和):
#   max_count            严格物理上限,count 永不超过它(add_count 按剩余空间截断);
#                        = UNLIMITED(-1) 时表示无上限(见该常量)。
#   preferred_min_count  舒适下限:count < 该值 → 本 bag 处于"缺货请求"态,希望被补货。
#   preferred_max_count  舒适上限(同时是"自留警戒线"):count > 该值 → 富余可外供;
#                        count 达到它即视为"补货完成",不再触发搬运请求。
#   [preferred_min, preferred_max] 之间为舒适区,不参与搬运。
# 四种角色由这三个数推导,不另存字段(§5.4 派生属性;判据见 is_pure_demand / surplus_of):
#   纯需求方(只进不出):preferred_min = preferred_max = max_count —— 车间输入仓/炮塔弹药仓。
#   纯供给方(只出不进):preferred_min = preferred_max = 0 —— 有货即外供,如车间产出仓。
#   仓储型(可存可取):preferred_min = 0、preferred_max = max_count —— 永不求补,且不留底,
#                      随时可被取用(料堆即此类)。
#   兜底通配仓:max_count = UNLIMITED、preferred_min = preferred_max = 0 —— 主基地。
# 注意 preferred_max_count 应 <= max_count。

static var next_id: int = 1
var id: int = 0

# 物品类型(可观察:变化时广播 item_type_changed,供 frontend ItemStack 跟随)。
# 单类型仓 = 本仓唯一类型;多类型仓 = "主要类型"(按类型读写请用 *_of 系列)。
var item_type: String = "":
	get:
		return item_type
	set(in_type):
		if in_type == item_type:
			return
		item_type = in_type
		item_type_changed.emit()

# 可选的"状态载体工厂":入库时以 item_type 调用,返回该件的状态载体(如工具实例)。
# 不设时走 default_state_factory(按类型探 backend 实体类),故任意仓都能自动保住
# 工具的按件状态(如接收工人归还工具的 Stockpile),无需逐仓配置。
var state_factory: Callable = Callable()

# 仓内各格(散料按类型各合并成一格;有状态物品每件一格)
var items: Array[BagItem] = []

# max_count 的哨兵:无上限仓(入库不按余量截断,is_full() 恒 false)。
# 用显式常量而非 0/负数裸值,是为了把"无限仓"与"容量为 0 的仓"在语义上分开。
const UNLIMITED: int = -1
var max_count: int = 10
var preferred_min_count: int = 0
var preferred_max_count: int = max_count
# 整仓件数(各格求和,只读;写入一律经 add_count/remove_count)。
var count: int:
	get:
		var total: int = 0
		for entry: BagItem in items:
			total += entry.count
		return total

# 所属建筑中心(由建筑在创建 bag 后设置,= Vector2(axis)):
# Logistics 匹配按此度量距离;搬运移动以其为直线接近目标,由 transport_haul 的
# MoveToTargetTask.arrival_center_offset 决定"停在距建筑中心固定偏移"的停靠圈。
var access_position: Vector2 = Vector2.ZERO
# —— 三条优先级轴(互不影响)——
#   transport_priority = 需求紧急度:谁先被补货(Logistics._schedule_transports 的排序键);
#   deposit_priority   = 作为"放货地点"的偏好:同层内高者优先被选为落库目标,再比距离;
#   withdraw_priority  = 作为"取货地点"的偏好:高者优先被选为取货源,同档再比距离。
# 落库先过一道"分层"(Logistics._deposit_rank):同类型仓压过通配兜底仓,deposit_priority 只在
# 同层内比较;取货只比 withdraw_priority。三轴默认全 0(见 find_nearest_bag / _find_source)。
#
# transport_priority:由创建该 bag 的建筑按需求紧急度声明。默认普通搬运 0;
# Crossbow 弹药箱这类攻击建筑设为更高(供弹优先于普通物流)。
var transport_priority: int = 0
signal limits_changed()
var _worker_target: int = -1
var _belt_target: int = -1
var _worker_reserve: int = 0
var _belt_reserve: int = 0

func refill_target(in_belt: bool) -> int:
	if in_belt:
		return max_count if _belt_target < 0 else _belt_target
	if _worker_target >= 0:
		return _worker_target
	return preferred_max_count if is_pure_demand() else preferred_min_count

func reserve(in_belt: bool) -> int:
	return _belt_reserve if in_belt else _worker_reserve

func supports_refill() -> bool:
	return is_pure_demand() or get_parent() is Stockpile

func supports_reserve() -> bool:
	return not is_pure_demand()

func set_limit(in_belt: bool, in_reserve: bool, in_count: int) -> bool:
	var building := get_parent() as Building
	if not building or (building is not Workshop and building is not Stockpile) or building is ConstructionSite:
		return false
	if building is Stockpile and building.conveyor_only:
		return false
	if in_count < 0 or in_count > max_count:
		return false
	if in_reserve:
		if not supports_reserve():
			return false
		if reserve(in_belt) == in_count:
			return true
		if in_belt:
			_belt_reserve = in_count
		else:
			_worker_reserve = in_count
	else:
		if not supports_refill():
			return false
		if refill_target(in_belt) == in_count:
			return true
		if in_belt:
			_belt_target = in_count
		else:
			_worker_target = in_count
	if not in_belt and Level.current and Level.current.logistics.bags.has(id):
		Level.current.logistics.refresh_policy(self)
	limits_changed.emit()
	return true

func belt_space() -> int:
	return 2147483647 if is_unlimited() else maxi(0, refill_target(true) - count - incoming)

func belt_supply(in_type: String) -> int:
	if not can_provide(in_type):
		return 0
	return maxi(0, (count if in_type.is_empty() else count_of(in_type)) - _belt_reserve)
signal incoming_changed()
var incoming: int = 0:
	set(in_value):
		if incoming == in_value:
			return
		incoming = in_value
		incoming_changed.emit()
var deposit_priority: int = 0
var withdraw_priority: int = 0
# 偏好档位的常用极值(供建筑声明,不改匹配算法):作为落库目标排最后 / 作为取货源优先。
const DEPOSIT_LAST: int = -1
const WITHDRAW_FIRST: int = 1
# 作为落库目标优先:通配兜底仓(如 MainBaseBag)声明"同为兜底层时先落我"。
# 注意它只在落库分层(Logistics._deposit_rank)的同一层内比较,压不过同类型专仓。
const DEPOSIT_FIRST: int = 1
# 通配:true = 本仓不限类型,Logistics 撮合时跳过 item_type 比对(见 find_nearest_bag/_find_source)。
# item_type 仍是"主要类型"(展示与默认读写用);通配只看本标志,绝不用 item_type == "" 表示。
var accepts_any_type: bool = false

signal count_changed()
signal item_type_changed()

func _init():
	id = next_id
	next_id += 1

# —— 按类型的读写(多类型仓用;单类型仓等价于不带 _of 的版本)——

# 仓内全部类型(保持建格顺序)。
func types() -> Array[String]:
	var out: Array[String] = []
	for entry: BagItem in items:
		if entry.item_type not in out:
			out.append(entry.item_type)
	return out

# 某类型的件数(单类型仓即整仓 count)。
func count_of(in_item_type: String) -> int:
	var total: int = 0
	for entry: BagItem in items:
		if entry.item_type == in_item_type:
			total += entry.count
	return total

# 本仓该类型的"可外供量"(= 愿意给出的最大件数,也是"能否被提取"的量):
#   纯需求方 = 0(只进不出,不许被抽走);无限仓 = 全部存量(永远供得起);
#   不留底(preferred_max_count >= max_count,如料堆)= 全部存量(随时可取);
#   其余 = 超出"自留警戒线" preferred_max_count 的部分。
# 供 Logistics 挑供给方(见 _find_source / _schedule_transports)与 Building 的能力接口共用,
# 只读、不改账。
# 注意:旧名 surplus_of 只表达"超出舒适上限"一义,对仓储型(preferred_max == max_count)
# 会恒为 0;改名是为了让这次语义变化显式可见,不让旧调用方默默换了含义。
func available_to_provide(in_item_type: String) -> int:
	if is_pure_demand():
		return 0
	if is_unlimited() or preferred_max_count >= max_count:
		return maxi(0, count_of(in_item_type) - _worker_reserve)
	return maxi(0, count_of(in_item_type) - maxi(preferred_max_count, _worker_reserve))

# 纯需求方:只进不出。判据 = 舒适区被钉死在容量上(preferred_min 已顶到 max_count;
# 由不变式 preferred_min <= preferred_max <= max_count 知 preferred_max 也顶满,仍显式写出)。
# 这类仓(车间输入仓/炮塔弹药仓)的存在意义就是被填满,任何"提取"都会饿死它。
func is_pure_demand() -> bool:
	return not is_unlimited() and preferred_min_count >= max_count and preferred_max_count >= max_count

# 能否从本仓取出该类型 —— 能力接口的"可提取"判据。有货且本仓不是纯需求方。
# in_item_type 为空 = 本仓任意"有货且可给"的类型。
func can_provide(in_item_type: String) -> bool:
	if is_pure_demand():
		return false
	if in_item_type.is_empty():
		for entry_type: String in types():
			if count_of(entry_type) > 0:
				return true
		return false
	return count_of(in_item_type) > 0

# 能否把该类型收进本仓 —— 能力接口的"可接收"判据。物理上未满,且类型匹配(或本仓通配)。
# 舒适上限 preferred_max_count 只影响落库优先级(见 deposit_rank),不作硬性拒收线:
# 若拿它当拒收线,preferred_max_count = 0 的料堆/主基地就会拒收一切。
# in_item_type 为空 = 任意类型。
func can_accept(in_item_type: String) -> bool:
	if is_full():
		return false
	if in_item_type.is_empty():
		return true
	return accepts_any_type or item_type == in_item_type

# How many of in_amount of this type this bag can still take right now (0 = none: the bag is full,
# or the type does not match). The type/full gate is can_accept; the arithmetic is _accept_amount
# (the single capacity implementation shared with add_count_of / move_to). This method is only
# their public query entry point - timed transfers use it to clamp the planned amount to what can
# really land before anything departs (see ItemTransfer.configure).
func acceptable_amount(in_item_type: String, in_amount: int) -> int:
	if in_amount <= 0 or not can_accept(in_item_type):
		return 0
	return _accept_amount(in_amount)

# 落库分层:越"专"的仓越优先(0 = 通配兜底仓,如 MainBaseBag,排最后)。
#   2 = 同类型仓,且 count_of 未到 preferred_max_count(该仓自己声明"我还想装到这么多");
#   1 = 同类型仓,且未满(物理上收得下)。
# 唯一实现放在这里:Logistics 选落库点与 Building 的能力接口都走它,不再各写一份。
func deposit_rank(in_item_type: String) -> int:
	if accepts_any_type:
		return 0
	if count_of(in_item_type) < preferred_max_count:
		return 2
	return 1

# 入库:按可接受量接受 in_amount 件,返回实际入库数(有限仓超出 max_count 的部分丢弃)。
# 该类型若有状态载体则逐件造载体、每件各占一格,否则合并进同类型的散料格。
func add_count_of(in_item_type: String, in_amount: int) -> int:
	if in_item_type.is_empty() or in_amount <= 0:
		return 0
	var accepted: int = _accept_amount(in_amount)
	if accepted <= 0:
		return 0
	var stored: int = _store(in_item_type, accepted)
	if stored <= 0:
		return 0
	count_changed.emit()
	return stored

# 出库:吐出 in_amount 件,返回实际出库数(不足部分少给)。
# 有状态格:整格取出并释放其载体(丢弃语义;要保留实例请用 peek_state 后自行接管)。
# in_item_type 为空 = 不限类型(整仓任意格,供兜底清仓用)。
func remove_count_of(in_item_type: String, in_amount: int) -> int:
	if in_amount <= 0:
		return 0
	var any_type: bool = in_item_type.is_empty()
	var removed: int = 0
	var want: int = in_amount
	for i in range(items.size() - 1, -1, -1):
		if want <= 0:
			break
		var entry: BagItem = items[i]
		if not any_type and entry.item_type != in_item_type:
			continue
		var take: int = mini(entry.count, want)
		if take <= 0:
			continue
		entry.count -= take
		removed += take
		want -= take
		if entry.count <= 0:
			_drop_entry(i)
	if removed > 0:
		count_changed.emit()
	return removed

# 把 in_amount 件 in_item_type 从本仓搬到 in_dest,返回实际搬走的件数(按目标余量/本仓存量截断)。
# 搬运单位是"物品"而不是"件数":有状态物品(工具等)走 take_state/add_state,搬的是实例本身,
# 耐久等按件状态跟着一起走、不重置;散料走计数搬运。目标拒收则原样放回本仓,绝不丢件。
# 等价于 Minecraft 的 extractItem/insertItem —— 搬运动作的唯一实现。
func move_to(in_dest: Bag, in_item_type: String, in_amount: int) -> int:
	if not is_instance_valid(in_dest) or in_dest == self or in_item_type.is_empty() or in_amount <= 0:
		return 0
	var moved: int = 0
	if is_stateful(in_item_type):
		while moved < in_amount:
			if in_dest.is_full():
				break
			var carrier: Object = take_state(in_item_type)
			if carrier == null:
				break
			if not in_dest.add_state(in_item_type, carrier):
				# 目标拒收(取出后恰被占满):原样放回本仓,绝不丢件
				add_state(in_item_type, carrier)
				break
			moved += 1
	else:
		# 散料:先按"目标可接受量 ∩ 本仓存量 ∩ 请求量"算可搬数,再计数搬运。
		# 绝不超量取出 —— remove_count_of 对有状态格是丢弃语义,多取会毁件。
		# 取 min 三者等价于原来的 mini(mini(room, 存量), 请求量):有限仓 _accept_amount = mini(请求量, room);
		# 无限仓 room 无意义,直接以请求量为上限。
		var amount: int = mini(in_dest._accept_amount(in_amount), count_of(in_item_type))
		if amount > 0:
			remove_count_of(in_item_type, amount)
			in_dest.add_count_of(in_item_type, amount)
			moved = amount
	return moved

# 入库/出库的简写:按本仓 item_type 操作(单类型仓的常用路径)。
func add_count(in_amount: int) -> int:
	return add_count_of(item_type, in_amount)

func remove_count(in_amount: int) -> int:
	return remove_count_of(item_type, in_amount)

# 只清"散料格"(可堆叠的搬运物),保留有状态单体(工具等),返回清掉的件数。
# 供任务结束兜底清仓:不这么分就会把工人手上的工具一起销毁。
func clear_fungible() -> int:
	var removed: int = 0
	for i in range(items.size() - 1, -1, -1):
		var entry: BagItem = items[i]
		if entry.has_state():
			continue
		removed += entry.count
		_drop_entry(i)
	if removed > 0:
		count_changed.emit()
	return removed

# 只读:第一件带状态物品的载体(如工人随身仓里那把工具);in_item_type 非空时只认该类型。
# 不取出、不改动仓,调用方只读其状态(如工具耐久)。
func peek_state(in_item_type: String = "") -> Object:
	for entry: BagItem in items:
		if not entry.has_state():
			continue
		if not in_item_type.is_empty() and entry.item_type != in_item_type:
			continue
		return entry.state
	return null

# 默认"状态载体工厂":按类型名探 backend 实体类(§5.2 的注册表约定),是工具则实例化一件。
# 未登记实体类的类型(原木/石头等散料)返回 null → 按散料入格。
# 静态:故任意仓都能自动保住工具的按件状态,不必逐仓配 state_factory。
static func default_state_factory(in_item_type: String) -> Object:
	var path: String = "res://runtime/backend/entities/%s.gd" % in_item_type
	if not ResourceLoader.exists(path):
		return null
	var carrier: Object = load(path).new()
	if carrier is Tool:
		# type 是工具的注册表主键(§5.2):Entity.create 会写,这里直接 new 也得补上,
		# 否则展示侧绑到空类型、配方的 tool_bonuses 匹配也会失败。
		var tool: Tool = carrier
		tool.type = in_item_type
		return tool
	var node := carrier as Node
	if node:
		node.free()
	return null

# 取出一件有状态单体(**不释放载体**,交给调用方接管):摘格并返回载体;无则 null。
# 与 remove_count_of 的区别:后者是"丢弃语义"(摘格并释放载体),本方法保留实例,
# 供"把工具从随身仓挪到 Stockpile"这类搬运 —— 载体带着耐久一起走,不重置。
func take_state(in_item_type: String = "") -> Object:
	for i in range(items.size()):
		var entry: BagItem = items[i]
		if not entry.has_state():
			continue
		if not in_item_type.is_empty() and entry.item_type != in_item_type:
			continue
		items.remove_at(i)
		count_changed.emit()
		return entry.state
	return null

# 放入一件"已有载体"的有状态单体(不造新的,直接接管该实例):满仓则拒绝。
func add_state(in_item_type: String, in_carrier: Object) -> bool:
	if in_carrier == null or in_item_type.is_empty() or is_full():
		return false
	_append_stateful(in_item_type, in_carrier)
	count_changed.emit()
	return true

# 该类型是否"按件保存状态"(有状态载体工厂能造出载体,如工具)。
# 结果缓存,避免每次探测都实例化一个载体。
static var _stateful_cache: Dictionary = {}  # { item_type: bool }

static func is_stateful(in_item_type: String) -> bool:
	if _stateful_cache.has(in_item_type):
		return _stateful_cache[in_item_type]
	var carrier: Object = default_state_factory(in_item_type)
	var result: bool = carrier != null
	var node := carrier as Node
	if node:
		node.free()
	_stateful_cache.set(in_item_type, result)
	return result

# 无限仓(见 UNLIMITED):不参与"缺货/满仓"判定 —— 它不会求补(preferred_* 对它无意义),
# 也永远收得下。必须显式短路,否则 max_count == -1 会让 is_full() 恒真(倒过来变成永久"满")。
func is_unlimited() -> bool:
	return max_count == UNLIMITED

func is_understocked() -> bool:
	return not is_unlimited() and count < refill_target(false)

func is_overstocked() -> bool:
	return count > preferred_max_count

func is_full() -> bool:
	return not is_unlimited() and count >= max_count

# —— 内部 ——

# 本仓此刻还能再收下多少件(容量规则唯一实现):无限仓来多少收多少,有限仓按剩余空间截断。
# add_count_of 与 move_to 的散料路径共用它,保证"能收多少"只有一处定义。
func _accept_amount(in_amount: int) -> int:
	if is_unlimited():
		return in_amount
	return mini(in_amount, max_count - count)

# 存入 in_amount 件 in_item_type:有状态类型逐件造载体,散料合并进同类型的那一格。
func _store(in_item_type: String, in_amount: int) -> int:
	var carrier: Object = _make_carrier(in_item_type)
	if carrier != null:
		_append_stateful(in_item_type, carrier)
		var stored: int = 1
		while stored < in_amount:
			var next_carrier: Object = _make_carrier(in_item_type)
			if next_carrier == null:
				break
			_append_stateful(in_item_type, next_carrier)
			stored += 1
		return stored
	for entry: BagItem in items:
		if entry.item_type == in_item_type and not entry.has_state():
			entry.count += in_amount
			return in_amount
	items.append(BagItem.make_fungible(in_item_type, in_amount))
	return in_amount

# 造一件状态载体:本仓的 state_factory 优先,否则退回按类型探实体类的默认工厂。
func _make_carrier(in_item_type: String) -> Object:
	if state_factory.is_valid():
		return state_factory.call(in_item_type)
	return default_state_factory(in_item_type)

func _append_stateful(in_item_type: String, in_carrier: Object):
	if in_carrier is Node:
		var node: Node = in_carrier
		# 载体可能还挂在来源仓下(见 take_state/add_state 的搬运路径),先摘再挂
		if node.get_parent():
			node.get_parent().remove_child(node)
		add_child(node)
	items.append(BagItem.make_stateful(in_item_type, in_carrier))

# 摘掉第 in_index 格;该格带状态载体(是节点)时一并释放 —— 出库即丢弃该件。
func _drop_entry(in_index: int):
	var entry: BagItem = items[in_index]
	items.remove_at(in_index)
	var carrier: Object = entry.state
	# 顺序:is_instance_valid(对 freed 安全)→ 才 `is`;freed 上做 `is` 会崩。
	if not is_instance_valid(carrier) or not (carrier is Node):
		return
	var node: Node = carrier
	if node.get_parent() == self:
		remove_child(node)
	node.queue_free()
