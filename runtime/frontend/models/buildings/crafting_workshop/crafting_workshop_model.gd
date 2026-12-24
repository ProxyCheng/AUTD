class_name CraftingWorkshopModel
extends WorkshopModel

# 车间表现脚本(哑脚本,不接触 backend 逻辑):由 BuildingActor 转发
# state 与展示仓(bag)。产出物(箭)经 ItemStack 子节点在建筑侧方显示一小垛,
# 跟随绑定 Bag 的数量变化增减。

@onready var content_stack: ItemStack = $content_stack

func _ready():
	# The workbench is rigid. Only the crank moves.
	set_process(false)

func set_state(in_state: String):
	%drive.set_state(in_state)

func bind_bag(in_bag: Bag):
	content_stack.bind(in_bag)

func bind_outputs(in_outputs: Dictionary):
	$shells.bind(in_outputs.get("cannonball"))
