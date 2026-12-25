@tool
class_name ItemStack
extends Node3D

# 通用"物品堆叠"表现组件:在挂载点原点上,把若干同类型小道具按
# "平放、同向、逐横排(层)摞垛"的方式整齐摆放成一垛,供业务层(建筑模型/
# 实体 actor)按库存/携带量驱动显示。
#
# 用途:料堆盘内内容物、工人头顶携带物、弩炮甲板备箭垛……三者共用同一套
# 测量→摞垛→按数量显隐逻辑。哑表现:只吃绑定的 Bag(item_type/count)与几何配置,
# 不接触 backend 玩法逻辑(BuildingActor/EntityActor 把 Bag 转发进来)。
#
# 几何约定:垛"底面(y=0)"贴合挂载点原点所在水平面,整体水平居中于原点,
# 道具本地长轴沿挂载点 +Z 同向。挂载点自身的 rotation 决定整垛朝向
# (如挂 %cog_top 下,垛随炮塔水平转向)。道具保持原始尺寸,**整垛大小由挂载节点
# Transform 的 Scale 控制**(期望长轴 = 原始长轴 × 该 scale;原始长轴见 long_axis())。
#
# 布局:道具横躺(长轴沿 +Z),按"每排并排根数 × 层数"摞满 capacity 上限,
# 同一排内道具沿挂载点 +X 并排,相邻层沿 +Y 逐层上摞,排与层留微缝防 z-fight。

# item_type → 道具模型场景路径(推导自类型键,路径约定见 AGENTS §5.2/§8)。
# 未在表中的类型视为无模型,不显示内容。
const ITEM_MODEL_SCENES: Dictionary = {
	"building_kit": "res://runtime/frontend/models/item_stack/building_kit.tscn",
	"arrow": "res://runtime/frontend/models/entities/arrow/arrow.tscn",
	"cannonball": "res://runtime/frontend/models/entities/cannonball/cannonball.tscn",
	"log": "res://runtime/frontend/models/entities/log/log.tscn",
	"stone": "res://runtime/frontend/models/entities/stone/stone.tscn",
	"axe": "res://runtime/frontend/models/entities/axe/axe.tscn",
	"pickaxe": "res://runtime/frontend/models/entities/pickaxe/pickaxe.tscn",
	"hammer": "res://runtime/frontend/models/entities/hammer/hammer.tscn",
}

# —— 几何配置(业务层按需覆盖;默认值面向"箭垛"常见形态) ——
# 编辑器里改这些值会即时重建垛(仅 @tool 下)。

enum CountMode { Raw, Fill }

# 显示数量映射:Raw=按 bag.count + count_delta;Fill=按 bag.count/bag.max_count 比例铺满几何容量。
@export var count_mode: CountMode = CountMode.Raw
# Raw 模式下的显示差异量(带符号):-1 = 少显示一个,+1 = 多显示一个。
# 业务层可在运行时改(如炮塔"已装填的一发"由武器自身表现承担,垛里就不该再算它),
# 改后立即重算显示。
@export var count_delta: int = 0:
	set(in_delta):
		if in_delta == count_delta:
			return
		count_delta = in_delta
		_apply_display_count()

# 绑定的 backend 展示仓;bind() 后本垛跟随其类型/数量变化。
var bag: Bag = null
# 绑定的类型:空 = 跟随 bag.item_type(单类型仓的常用路径);
# 非空 = 固定绑到该类型(多类型仓里挑一格展示,如工人随身仓里工具那格)。
var bind_type: String = ""

# 物品种类(可在场景里预置;空则不显示内容,待 _set_item_type)
@export var item_type: String = "":
	set(in_type):
		item_type = in_type
		if in_type != _item_type:
			_set_item_type(in_type)

# Alternate full rows with inset rows. Fill from the center to keep partial loads balanced.
@export var staggered: bool = false:
	set(in_staggered):
		staggered = in_staggered
		_rebuild()

@export_range(1, 12) var depth_rows: int = 1:
	set(in_value):
		if depth_rows == in_value:
			return
		depth_rows = maxi(1, in_value)
		_rebuild()

@export var per_row: int = 3:
	set(in_value):
		per_row = in_value
		_rebuild()
@export var layer_count: int = 3:
	set(in_value):
		layer_count = in_value
		_rebuild()
# 同一排内相邻道具横向间距系数(相对道具宽度)
@export var row_spacing: float = 1.05:
	set(in_value):
		row_spacing = in_value
		_rebuild()
# 相邻两层垂直间距系数(相对道具缩放后厚度),留微缝防 z-fight
@export var layer_spacing: float = 1.2:
	set(in_value):
		layer_spacing = in_value
		_rebuild()

var _props: Array[Node3D] = []
var _content: Node3D = null
var _item_type: String = ""
# 按绑定 Bag 折算出的可见道具数(0..capacity)
var _shown_count: int = 0
# 道具原始长轴(未缩放);业务层可用 long_axis() 把期望长度换算成挂载节点 scale
var _long_axis: float = 1.0
# 编辑器"选中即预览铺满"状态与其半透材质
var _preview_full: bool = false
var _ghost_mat: StandardMaterial3D = null

func _ready():
	_content = Node3D.new()
	_content.name = "Items"
	add_child(_content)
	# 注意:导出属性 item_type 在场景实例化时(未进树)已把 _item_type 置好,
	# 这里必须直接 _rebuild 而不是 _set_item_type(会被同值 guard 挡掉)。
	_rebuild()

# 编辑器:选中本节点时预览"铺满容量"的半透内容物;取消选中即还原。
func _process(_delta: float):
	if not Engine.is_editor_hint():
		return
	_set_preview_full(_is_selected_in_editor())

func _is_selected_in_editor() -> bool:
	# EditorInterface is registered only in editor builds; referencing it by
	# name fails to compile when the exported project loads in a release template.
	var editor_interface: Object = Engine.get_singleton(&"EditorInterface")
	if editor_interface == null:
		return false
	var selection: Object = editor_interface.call(&"get_selection")
	if selection == null:
		return false
	var selected_nodes: Variant = selection.call(&"get_selected_nodes")
	if selected_nodes is not Array:
		return false
	for n: Node in selected_nodes:
		if n == self:
			return true
	return false

func _set_preview_full(in_on: bool):
	if _preview_full == in_on:
		return
	_preview_full = in_on
	_apply_visibility()
	_apply_preview_material()

# 预览时把每个道具换成半透"幽灵"材质(替换 material_override);关闭时清空还原。
func _apply_preview_material():
	for p: Node3D in _props:
		if is_instance_valid(p):
			_apply_prop_material(p, _preview_full)

func _apply_prop_material(in_node: Node, in_ghost: bool):
	for child in in_node.get_children():
		if child is MeshInstance3D:
			(child as MeshInstance3D).material_override = _preview_material() if in_ghost else null
		_apply_prop_material(child, in_ghost)

func _preview_material() -> StandardMaterial3D:
	if _ghost_mat == null:
		_ghost_mat = StandardMaterial3D.new()
		_ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ghost_mat.albedo_color = Color(0.35, 0.85, 1.0, 0.35)
		_ghost_mat.emission_enabled = true
		_ghost_mat.emission = Color(0.2, 0.6, 1.0)
		_ghost_mat.emission_energy_multiplier = 0.6
	return _ghost_mat

# 满堆可见上限
func capacity() -> int:
	if staggered and per_row > 1:
		return (per_row * layer_count - (layer_count >> 1)) * depth_rows
	return per_row * layer_count * depth_rows

# 道具原始长轴(本地、未缩放)。业务层可据此把"期望长度"换算成挂载节点的 scale:
#   scale = 期望长度 / long_axis()
func long_axis() -> float:
	return _long_axis

# { item_type: 原始本地 AABB } 按类型缓存:同一模型只量一次。槽位几何与长轴换算都从它取尺寸。
static var _box_by_type: Dictionary = {}

# 某类型道具的原始本地 AABB(未缩放)。未知类型 / 模型加载失败 / 退化网格 → 空盒。
# 与 _build_props 用的是同一把尺子(_measure_local_box),故按它算出的槽位与垛里实际摆放一致。
static func _box_of(in_item_type: String) -> AABB:
	if in_item_type.is_empty() or not ITEM_MODEL_SCENES.has(in_item_type):
		return AABB()
	if _box_by_type.has(in_item_type):
		return _box_by_type[in_item_type]
	var box := AABB()
	var prop_scene: PackedScene = load(ITEM_MODEL_SCENES[in_item_type])
	if prop_scene:
		var probe: Node3D = prop_scene.instantiate()
		box = _measure_local_box(probe)
		probe.free()
	_box_by_type.set(in_item_type, box)
	return box

# 某类型道具的原始长轴(本地、未缩放)。**按类型**而不是按本垛当前状态 —— 供业务层在物品
# 还没进垛时就知道它落地后该多大(搬运飞行要按终点尺寸收尾)。直接用本垛的 long_axis() 不行:
# 垛此刻可能是空的、甚至是另一种类型,量出来的是别人的长轴。
static func long_axis_of(in_item_type: String) -> float:
	var box: AABB = _box_of(in_item_type)
	return box.size.z if box.size.z > 0.0 else 1.0

# Native local AABB of an item type (unscaled), public read-only query. The conveyor sizes a
# prop by fitting both its across-belt long axis and its along-belt short axis (see
# ConveyorModel._item_scale_for), so it needs the whole box, not just the long axis.
# Unknown type / failed load -> empty AABB.
static func native_box(in_item_type: String) -> AABB:
	return _box_of(in_item_type)

# 把"期望长度"换算成本垛挂点该用的 scale —— 即该类型在本垛里**落地后**的实际大小。
# 与 _build_props 的算法同一份(期望长轴 = 原始长轴 × 该 scale),故飞行收尾尺寸与垛里那支一致。
func scale_for(in_item_type: String, in_expected_length: float) -> float:
	return in_expected_length / maxf(long_axis_of(in_item_type), 0.0001)

# 第 in_index 件(0 起)在挂点本地空间的槽位坐标。几何算法唯一实现:_build_props(按实测 box)
# 与 slot_transform(按类型缓存的 box)共用它,保证"垛里摆在哪"与"业务层算出的落点"是同一处。
func slot_local_position_for(in_box: AABB, in_index: int) -> Vector3:
	var per: int = maxi(per_row, 1)
	# Fill the tray before moving up. Both the prop and the transfer use this slot.
	var depth: int = in_index % depth_rows
	var column_index: int = in_index / depth_rows
	var row: int = column_index % per
	var layer: int = column_index / per
	var row_x: float = in_box.size.x * row_spacing
	var layer_y: float = in_box.size.y * layer_spacing
	# 网格可能不沿长轴居中(arrow 本地 z 从 0 起伸),按中心平移让垛居中于原点
	var center_z: float = in_box.position.z + in_box.size.z * 0.5
	var x: float = (float(row) - float(per_row - 1) * 0.5) * row_x
	if staggered and per > 1:
		var pair := per * 2 - 1
		var slot := column_index % pair
		var inset := slot >= per
		layer = 2 * floori(float(column_index) / pair) + int(inset)
		var width := per - int(inset)
		var order := slot % per
		# Odd rows start at zero, even rows start half a slot left.
		var step := order + width % 2
		var distance := float(step >> 1) + (0.5 if width % 2 == 0 else 0.0)
		x = distance * row_x * (-1.0 if step % 2 == 0 else 1.0)
	var y: float = -in_box.position.y + float(layer) * layer_y
	var z := (depth - (depth_rows - 1) * 0.5) * in_box.size.z * row_spacing
	return Vector3(x, y, z - center_z)

# 第 in_index 件按 in_item_type 的尺寸算出的槽位坐标(挂点本地空间)。类型未知 → 零偏移。
func slot_local_position(in_item_type: String, in_index: int) -> Vector3:
	var box: AABB = _box_of(in_item_type)
	if box.size.z <= 0.0:
		return Vector3.ZERO
	return slot_local_position_for(box, in_index)

# 第 in_index 件落地后应有的世界 TRS:挂点基(含缩放/朝向)套上该槽位偏移。
# 道具自身的 rotation/scale 恒为 ZERO/ONE(见 _build_props),故只需换位置。
func slot_transform(in_item_type: String, in_index: int) -> Transform3D:
	var base: Transform3D = global_transform
	var offset: Vector3 = slot_local_position(in_item_type, in_index)
	if offset == Vector3.ZERO:
		return base
	return Transform3D(base.basis, base * offset)

# 下一件 in_item_type 的槽位世界 TRS —— 搬运的两端都用它(见 ItemFlight):
#   落货(目标仓)= Bag+1 后新出现那支所在的格;
#   取货(源仓)  = 刚消失那支所在的格。
# 索引取"垛上该类型的下一格":垛正展示这个类型时用当前显示数(它已含 count_delta 这类偏移);
# 展示的是别的类型(多类型仓换货)时,那件到货后整垛会按新类型重建,索引就是该类型现有件数。
func next_slot_transform(in_item_type: String = "") -> Transform3D:
	return slot_transform(in_item_type if not in_item_type.is_empty() else _display_type(), next_slot_index(in_item_type))

func next_slot_index(in_item_type: String = "") -> int:
	var type: String = in_item_type if not in_item_type.is_empty() else _display_type()
	var index: int = _shown_count
	if type != _display_type() and is_instance_valid(bag):
		index = bag.count_of(type)
	return index

# 设置物品种类:重建对应道具池(未进树则等 _ready 后由 build 入口确保)。
func _set_item_type(in_type: String):
	if in_type == _item_type:
		return
	_item_type = in_type
	_rebuild()

# 依据当前 _item_type 重建道具池(清空→按类型重建)。未进树时跳过。
func _rebuild():
	if not is_inside_tree():
		return
	_clear_props()
	if ITEM_MODEL_SCENES.has(_item_type):
		_build_props(ITEM_MODEL_SCENES[_item_type])
	_apply_preview_material()

# 当前可见的道具(供业务层取"垛顶那支"等);不含内部容器/Gizmo。
func _visible_props() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for p: Node3D in _props:
		if is_instance_valid(p) and p.visible:
			out.append(p)
	return out

# 当前可见道具数(供业务层取末位索引:visible_count() - 1)。
func visible_count() -> int:
	var n: int = 0
	for p: Node3D in _props:
		if is_instance_valid(p) and p.visible:
			n += 1
	return n

# 取第 in_index 个可见道具的世界空间 TRS(position/rotation/scale 全量),
# 供业务层做"从垛里这支 → 目标姿态"的整段插值动画。顺序 = 摞垛顺序(0 起,末位为最上层那支)。
# 越界 / 未建 / 不可见 → 返回 null(表示垛里没有这一支)。
# 约定:一律返回世界空间;调用方如需其它空间,自行用目标节点 global 的逆变换换算。
func get_prop_transform(in_index: int) -> Variant:
	if in_index < 0:
		return null
	var vis := _visible_props()
	if in_index >= vis.size():
		return null
	return vis[in_index].global_transform

# 绑定 backend Bag:断开旧仓 → 连接新仓的 count/item_type 信号 → 全量刷新一次。
# in_item_type 非空时固定展示该类型(多类型仓里挑一格);留空则跟随 bag.item_type。
# 传 null 解除绑定(只清空可见数量,保留场景预设 item_type 供编辑器预览)。
func bind(in_bag: Bag, in_item_type: String = ""):
	_unbind()
	bag = in_bag
	bind_type = in_item_type
	if not is_instance_valid(bag):
		bag = null
		_apply_display_count()
		return
	if not bag.count_changed.is_connected(_on_bag_count_changed):
		bag.count_changed.connect(_on_bag_count_changed)
	if bag.has_signal(&"item_type_changed") and not bag.item_type_changed.is_connected(_on_bag_item_type_changed):
		bag.item_type_changed.connect(_on_bag_item_type_changed)
	_refresh()

# Show exactly one item of in_item_type without binding a Bag. The conveyor model uses this to
# place one prop per in-transit item (a belt carries several items at once, each its own
# stack), so the bag-following count logic is bypassed; an empty type clears the stack.
func show_single(in_item_type: String):
	_set_item_type(in_item_type)
	_shown_count = 1 if not in_item_type.is_empty() else 0
	_apply_visibility()

func _unbind():
	if is_instance_valid(bag):
		if bag.count_changed.is_connected(_on_bag_count_changed):
			bag.count_changed.disconnect(_on_bag_count_changed)
		if bag.has_signal(&"item_type_changed") and bag.item_type_changed.is_connected(_on_bag_item_type_changed):
			bag.item_type_changed.disconnect(_on_bag_item_type_changed)
	bag = null

func _refresh():
	_set_item_type(_display_type())
	_apply_display_count()

# 件数变化是有状态仓里"工具到达 / 被换走"的**唯一**信号 —— 其类型记在载体上,不发 item_type_changed,
# 所以这里必须整刷重解析展示类型,只刷数量会漏掉换件。_set_item_type 有同值 guard,类型没变时不会重建。
func _on_bag_count_changed():
	_refresh()

# 展示类型变化:整刷 —— 不能只换类型。可见件数是"按展示类型取数"(见 _display_count),
# 类型换了可数的对象就换了,只 _set_item_type 会留着上一类型算出的 _shown_count,
# 于是新类型的道具建出来了却按旧数目显隐(实测:件数先到、类型后到 ⇒ 永远显示 0 件)。
func _on_bag_item_type_changed():
	_refresh()

# 本垛展示的类型:显式 bind_type 优先,否则跟随仓的 item_type;单类型声明为空时
# 退回按件状态载体的类型 —— 有状态单体(如手仓那件工具)的类型存在载体上,
# bag.item_type 对它恒为空,不这样兜底则整垛无模型可建(§5.8)。
func _display_type() -> String:
	if not bind_type.is_empty():
		return bind_type
	if is_instance_valid(bag):
		if not bag.item_type.is_empty():
			return bag.item_type
		# get() 鸭子访问:载体类型(工具即 Tool.type)是 backend 的注册表主键(§5.2)
		var carrier: Object = bag.peek_state()
		if is_instance_valid(carrier):
			var carrier_type: Variant = carrier.get(&"type")
			if carrier_type is String:
				return str(carrier_type)
	return ""

# 按 count_mode/count_delta 把 bag.count 折算为可见道具数并应用显隐。
func _apply_display_count():
	_shown_count = _display_count()
	if _props.is_empty():
		return
	_apply_visibility()

func _display_count() -> int:
	if not is_instance_valid(bag):
		return 0
	# 按"展示类型"取数:多类型仓(工人随身仓)只算该类型那几格,不把手上工具算进来
	var n: int = bag.count_of(_display_type())
	if count_mode == CountMode.Fill:
		if n <= 0 or bag.max_count <= 0:
			return 0
		return clampi(maxi(1, roundi(float(n) / float(bag.max_count) * float(capacity()))), 0, capacity())
	return clampi(n + count_delta, 0, capacity())

# 可见道具数 = 业务层要求(_shown_count);编辑器选中预览时强制铺满。
func _apply_visibility():
	var visible_count: int = capacity() if _preview_full else _shown_count
	for i in range(_props.size()):
		var prop: Node3D = _props[i]
		prop.visible = i < visible_count

# 废弃/离树时清理,复用池不残留
func _clear_props():
	for prop in _props:
		if is_instance_valid(prop):
			prop.queue_free()
	_props.clear()

# 在挂载点原点把道具按"每排并排、逐层上摞"排成整齐垛,全部同一朝向。
# 假定道具场景长轴沿本地 +Z;测量得本地 AABB 后统一缩放至 TARGET_LENGTH,
# 再按宽度排横向间距、按厚度定层高,整垛底边贴合木点 y=0。
func _build_props(in_scene_path: String):
	var prop_scene: PackedScene = load(in_scene_path)
	if not prop_scene:
		return
	# 尺寸走按类型缓存(与 slot_transform 同一份),保证"摆在哪"与"算出的落点"永远一致。
	var box: AABB = _box_of(_item_type)
	if box.size.z <= 0.0:
		return
	_long_axis = box.size.z
	# 道具保持原生尺寸;整垛大小交给挂载节点 Transform 的 Scale 控制。
	for i in range(capacity()):
		var prop: Node3D = prop_scene.instantiate()
		# 先置隐藏:首次 _apply_visibility 才按数量显示,避免"可见→隐藏"被误记为一次取出。
		prop.visible = false
		prop.rotation = Vector3.ZERO
		prop.scale = Vector3.ONE
		prop.position = slot_local_position_for(box, i)
		_content.add_child(prop)
		_props.append(prop)
	# build 完成后应用可见性(count 可能先于 build 设置,已记在 _shown_count)
	_apply_visibility()

# 离树探针:返回道具本地空间合并 AABB(position=min, size)。用节点链式变换
# 求本地 AABB,不依赖 global_transform,规避实例化当帧传播未生效的时序问题。
# static:供 long_axis_of 在"本垛还没有这个类型"时也能量出它的长轴。
static func _measure_local_box(in_probe: Node3D) -> AABB:
	var min_p := Vector3.INF
	var max_p := -Vector3.INF
	for visual: VisualInstance3D in _collect_visuals(in_probe):
		var local_to_probe := _chain_to(visual, in_probe)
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
		for corner in corners:
			var p: Vector3 = local_to_probe * corner
			min_p = min_p.min(p)
			max_p = max_p.max(p)
	return AABB(min_p, max_p - min_p)

# 逐级父链变换:返回把 in_node 本地坐标变换到 in_probe 本地坐标的 Transform3D
static func _chain_to(in_node: Node3D, in_probe: Node3D) -> Transform3D:
	var acc := Transform3D.IDENTITY
	var current: Node3D = in_node
	while current != in_probe:
		acc = current.transform * acc
		current = current.get_parent() as Node3D
		if not current:
			break
	return acc

static func _collect_visuals(in_node: Node) -> Array[VisualInstance3D]:
	var visuals: Array[VisualInstance3D] = []
	for child in in_node.get_children():
		if child is VisualInstance3D:
			visuals.append(child as VisualInstance3D)
		visuals.append_array(_collect_visuals(child))
	return visuals
