class_name ConveyorContentComponent
extends InspectorComponent

# Conveyor content component: serves Conveyor -- shows what the belt is doing right now
# (state line) and what it is carrying (content line). A conveyor is a plain Building, so
# no other component matches it; without this one the panel stays hidden and a mis-placed
# belt can never be selected / deleted.
# Only read-only backend observable state is read (section 5.4): refresh() re-reads the
# state and the display bag every time, caching nothing. "blocked" is called out in a
# warning colour -- from above a blocked belt looks exactly like a busy one, so this is
# the one thing the player cannot see from above.

# state -> short human label; unknown states fall back to capitalize().
const STATE_LABELS: Dictionary = {
	"idle": "Idle",
	"working": "Moving",
	"picking": "Picking up",
	"delivering": "Delivering",
	"blocked": "Blocked",
}

# warning colour for "blocked"; neutral for every other state.
const COLOR_BLOCKED: Color = Color(0.95, 0.35, 0.3, 1.0)
const COLOR_NEUTRAL: Color = Color(0.93, 0.95, 0.98, 1.0)

var _state_label: Label = null
var _content_label: Label = null
# currently bound display bag: disconnect it by this reference, not by re-querying
# get_display_bag(), so a rebind never misses the old connection (section 5.5).
var _bag: Bag = null

func supports(in_target: Object) -> bool:
	return in_target is Conveyor

func _ready():
	_state_label = get_node_or_null("%StateLabel") as Label
	_content_label = get_node_or_null("%ContentLabel") as Label
	# bind() may run before _ready (the panel binds component nodes first): refresh once here.
	if target:
		refresh()

func _connect_signals():
	var conveyor: Conveyor = target as Conveyor
	if not is_instance_valid(conveyor):
		return
	if not conveyor.state_changed.is_connected(refresh):
		conveyor.state_changed.connect(refresh)
	# disconnect the previously bound bag first so a rebind never stacks callbacks (section 5.5)
	_disconnect_bag_signals()
	var bag: Bag = conveyor.get_display_bag()
	if not is_instance_valid(bag):
		return
	_bag = bag
	# count_changed / item_type_changed are the only content-change notifications. Do NOT
	# listen to progress_changed / deliver_progress_changed / pick_progress_changed: those
	# fire every frame and nothing displayed depends on them.
	if _bag.has_signal(&"count_changed"):
		_bag.count_changed.connect(refresh)
	if _bag.has_signal(&"item_type_changed"):
		_bag.item_type_changed.connect(refresh)

func _disconnect_signals():
	var conveyor: Conveyor = target as Conveyor
	if is_instance_valid(conveyor) and conveyor.state_changed.is_connected(refresh):
		conveyor.state_changed.disconnect(refresh)
	_disconnect_bag_signals()

# disconnect the bound display bag's signals (if any) and forget it.
func _disconnect_bag_signals():
	if not is_instance_valid(_bag):
		_bag = null
		return
	if _bag.has_signal(&"count_changed") and _bag.count_changed.is_connected(refresh):
		_bag.count_changed.disconnect(refresh)
	if _bag.has_signal(&"item_type_changed") and _bag.item_type_changed.is_connected(refresh):
		_bag.item_type_changed.disconnect(refresh)
	_bag = null

func refresh():
	var conveyor: Conveyor = target as Conveyor
	if not is_instance_valid(conveyor):
		return
	if _state_label:
		var state: String = conveyor.state
		_state_label.text = STATE_LABELS.get(state, state.capitalize())
		_state_label.add_theme_color_override(
			"font_color", COLOR_BLOCKED if state == "blocked" else COLOR_NEUTRAL
		)
	if _content_label:
		_content_label.text = _content_text(conveyor.get_display_bag())

# content text: one "<type>  <count>" line per type in the display bag, or "empty" when
# nothing is on the belt. Re-read every refresh, never cache the type or count.
func _content_text(in_bag: Bag) -> String:
	if not is_instance_valid(in_bag):
		return "empty"
	var lines: Array[String] = []
	for item_type: String in in_bag.types():
		lines.append("%s  %d" % [tr(item_type.capitalize()), in_bag.count_of(item_type)])
	if lines.is_empty():
		return "empty"
	return "\n".join(lines)
