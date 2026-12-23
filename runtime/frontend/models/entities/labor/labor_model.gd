class_name LaborModel
extends Node3D

signal pose_changed()
signal foot_planted()
signal struck()

const STEP_LENGTH: float = 0.18
const CONTACT: float = 0.65

@onready var _body: Node3D = $labor
@onready var _left: Node3D = _body.get_node(^"arm_l")
@onready var _right: Node3D = _body.get_node(^"arm_r")
@onready var _boot_l: Node3D = _body.get_node(^"boot_l")
@onready var _boot_r: Node3D = _body.get_node(^"boot_r")
@onready var _head: Node3D = _body.get_node(^"head")
@onready var _torso: Node3D = _body.get_node(^"torso")
@onready var _grip: Marker3D = %grip
@onready var _helmet: Marker3D = %helmet
@onready var _sweat: GPUParticles3D = %sweat

var _rest: Dictionary[Node3D, Transform3D] = {} # Part to imported bind transform.
var _state: String = ""
var _phase: float = 0.0
var _rate: float = 1.0
var _loaded: bool = false
var _period: float = 0.65
var _reach: float = 1.0
var _operating: bool = false

func _ready():
	for part: Node3D in [_left, _right, _boot_l, _boot_r, _torso, _head, _grip, _helmet]:
		_rest[part] = part.transform
	_sweat.scale = Vector3.ONE / EntityActor.MODEL_SCALE
	_sweat.position = Vector3(0, 0.78, -0.29)
	set_process(false)

func tool_mount() -> Node3D:
	return _grip

func cargo_mount() -> Node3D:
	return _helmet

func set_rate(in_rate: float):
	_rate = in_rate
	_sweat.speed_scale = in_rate

func set_carrying(in_loaded: bool):
	if _loaded == in_loaded:
		return
	_loaded = in_loaded
	_pose()

func set_state(in_state: String, in_job: String = ""):
	_state = in_state
	_phase = fmod(float(get_instance_id() % 113) / 113.0, 1.0) if _state == "idle" else 0.0
	_operating = in_job in ["crossbow", "cannon"]
	match in_job:
		"tree_workshop":
			_period = 0.72
			_reach = 1.72
		"stone_mine":
			_period = 0.84
			_reach = 1.94
		_:
			_period = 0.52
			_reach = 0.95
	_sweat.emitting = _state == "work"
	set_process(_state in ["work", "idle"])
	_pose()

# One half cycle per footfall. Distance already includes the load penalty.
func advance_step(in_distance: float):
	var next := _phase + in_distance / (2.0 * STEP_LENGTH)
	var landed := floori(next * 2.0) > floori(_phase * 2.0)
	_phase = fmod(next, 1.0)
	_pose()
	if landed:
		foot_planted.emit()

func _process(in_delta: float):
	if _rate <= 0.0 or not is_visible_in_tree():
		return
	var next := _phase + in_delta * _rate / (_period if _state == "work" else 3.2)
	var hit := _state == "work" and floori(next - CONTACT) > floori(_phase - CONTACT)
	_phase = fmod(next, 1.0)
	_pose()
	if hit:
		struck.emit()

# Rotate in parent space so the importer's axis conversion stays intact.
func _pivot(in_origin: Vector3, in_rotation: Basis) -> Transform3D:
	return Transform3D(in_rotation, in_origin - in_rotation * in_origin)

func _pose():
	var wave := sin(TAU * _phase)
	var stride := wave if _state == "walk" else 0.0
	var swing := cos(TAU * _phase) if _state == "walk" else 0.0
	var breath := wave if _state == "idle" else 0.0
	var lean := 0.1 if _loaded else 0.0
	var lift := absf(stride) * 0.042 + breath * 0.009
	var left := swing * -0.58 - 0.09
	var right := swing * 0.58 - 0.09
	var twist := stride * 0.09
	var shaft := 0.12 - swing * 0.18
	if _state == "work":
		if _operating:
			left = -1.28 + wave * 0.33
			right = -1.28 - wave * 0.33
			lean = 0.12 + wave * 0.065
		else:
			# Long wind-up, fast downstroke, then settle after contact.
			var wind := smoothstep(0.0, 0.46, _phase) - smoothstep(0.46, CONTACT, _phase)
			var hit := smoothstep(0.47, CONTACT, _phase) - smoothstep(CONTACT, 1.0, _phase)
			left = -0.86 - _reach * wind + 0.28 * hit
			right = -0.6 + 0.45 * wind - 0.48 * hit
			lean = 0.08 - 0.19 * wind + 0.32 * hit
			twist = 0.25 * (hit - wind)
			lift = 0.018 * wind - 0.04 * hit
			shaft = 0.47 + 0.94 * hit - 1.02 * wind
	elif _loaded:
		right = -2.42
		left *= 0.4
		twist *= 0.3
	var upper := _pivot(_rest[_torso].origin, Basis(Vector3.UP, twist) * Basis(Vector3.RIGHT, lean))
	upper.origin += Vector3(stride * 0.028, lift, 0)
	_torso.transform = upper * _rest[_torso]
	var neck := upper * _pivot(_rest[_head].origin, Basis(Vector3.RIGHT, -lean * 0.68 + breath * 0.035))
	_head.transform = neck * _rest[_head]
	_helmet.transform = neck * _rest[_helmet]
	var arm := upper * _pivot(_rest[_left].origin, Basis(Vector3.RIGHT, left))
	_left.transform = arm * _rest[_left]
	_right.transform = upper * _pivot(_rest[_right].origin, Basis(Vector3.RIGHT, right)) * _rest[_right]
	_grip.transform = arm * _rest[_grip]
	# The grip faces -Z, reversing local pitch relative to the arm.
	_grip.rotate_object_local(Vector3.RIGHT, left - shaft)
	_boot_l.position = _rest[_boot_l].origin + Vector3(0, maxf(stride, 0.0) * 0.094, -swing * 0.15)
	_boot_r.position = _rest[_boot_r].origin + Vector3(0, maxf(-stride, 0.0) * 0.094, swing * 0.15)
	pose_changed.emit()
