class_name TreeWorkshopModel
extends WorkshopModel

const CHOP_INTERVAL: float = 0.6
const CHOP_DECAY: float = 11.0
const CHOP_SHAKE_HZ: float = 3.5
const CHOP_SHAKE_AMPLITUDE: float = 0.05
const CHOP_SQUASH: float = 0.1

@onready var content_stack: ItemStack = $content_stack

var _wind_phase: float = 0.0

func _ready():
	super._ready()
	# A full standard output bag holds six rows of five individual logs.
	content_stack.per_row = 5
	content_stack.layer_count = 6
	content_stack.row_spacing = 1.05
	content_stack.layer_spacing = 1.02

func _process(in_delta: float):
	super(in_delta)
	if not _mesh or not is_visible_in_tree():
		return
	_wind_phase = fmod(_wind_phase + in_delta * 2.1, TAU)
	var phase := global_position.x * 1.4 + global_position.z * 0.8 - _wind_phase
	_mesh.rotation.z = -0.028 * sin(phase)
	_mesh.rotation.x = 0.012 * sin(phase + 0.35)

func _animate_work(in_delta: float):
	var t: float = fmod(_phase, CHOP_INTERVAL)
	var decay: float = exp(-t * CHOP_DECAY)
	var sway: float = cos(t * CHOP_SHAKE_HZ * TAU) * decay
	_shift(Vector3(sway * CHOP_SHAKE_AMPLITUDE, 0.0, 0.0))
	_squash(decay, CHOP_SQUASH, CHOP_SQUASH * 0.5)

func bind_bag(in_bag: Bag):
	content_stack.bind(in_bag)
