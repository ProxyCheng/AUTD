class_name ToolDurabilityBar
extends HeadBar

const COLOR_TOOL: Color = Color("cda1ff")

var labor: Labor = null

func _ready():
	super._ready()
	set_fill_color(COLOR_TOOL)

func configure(in_entity: Entity):
	labor = in_entity as Labor
	if labor == null:
		hide()

func _value() -> float:
	var tool := _held_tool()
	if tool == null:
		return -1.0
	if tool.durability <= 0.0 or tool.durability >= tool.max_durability:
		return -1.0
	return tool.durability_ratio()

func _held_tool() -> Tool:
	if labor == null or not is_instance_valid(labor.hand_bag):
		return null
	var carrier: Object = labor.hand_bag.peek_state()
	if not is_instance_valid(carrier) or not (carrier is Tool):
		return null
	var tool: Tool = carrier
	return tool

func _draw_mark(in_color: Color):
	draw_rect(Rect2(3, 2, 5, 3), in_color)
	draw_rect(Rect2(2, 3, 1, 2), in_color)
	draw_rect(Rect2(5, 5, 2, 3), in_color)
