class_name ToolWorkshopModel
extends WorkshopModel

@onready var content_stack: ItemStack = $content_stack

func _ready():
	# The workbench is rigid. Only the crank moves.
	set_process(false)

func set_state(in_state: String):
	%drive.set_state(in_state)

func bind_bag(in_bag: Bag):
	content_stack.bind(in_bag)

func bind_outputs(in_outputs: Dictionary):
	$pickaxes.bind(in_outputs.get("pickaxe"))
	$hammers.bind(in_outputs.get("hammer"))
