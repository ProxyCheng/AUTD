class_name ToolWorkshopModel
extends WorkshopModel

@onready var content_stack: ItemStack = $content_stack

func _ready():
	super._ready()
	content_stack.per_row = 3
	content_stack.layer_count = 3
	content_stack.row_spacing = 1.05
	content_stack.layer_spacing = 1.2

func bind_bag(in_bag: Bag):
	content_stack.bind(in_bag)
