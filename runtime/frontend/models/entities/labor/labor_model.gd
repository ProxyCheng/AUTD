class_name LaborModel
extends Node3D

signal pose_changed()

const WORK_LEAN: float = 0.05
const WORK_LIFT: float = 0.02
const WORK_RATE: float = TAU * 2.2
const TOOL_SWING: float = 0.76
const STEP_LENGTH: float = 0.18
const STEP_ROLL: float = 0.055
const STEP_LIFT: float = 0.026

@onready var _body: Node3D = $labor
@onready var _grip: Marker3D = %grip
@onready var _helmet: Marker3D = %helmet
@onready var _sweat: GPUParticles3D = %sweat
var _body_rest: Transform3D = Transform3D.IDENTITY
var _grip_rest: Basis = Basis.IDENTITY
var _phase: float = 0.0

func _ready():
	_body_rest = _body.transform
	_grip_rest = _grip.basis
	_sweat.scale = Vector3.ONE / EntityActor.MODEL_SCALE
	_sweat.position = Vector3(0, 0.78, -0.29)
	set_process(false)

func tool_mount() -> Node3D:
	return _grip

func cargo_mount() -> Node3D:
	return _helmet

# Travel drives the stride so a loaded worker slows down without a second speed model.
func advance_step(in_distance: float):
	_phase = fmod(_phase + PI * in_distance / STEP_LENGTH, TAU)
	var sway := sin(_phase)
	_body.basis = _body_rest.basis.rotated(Vector3.BACK, sway * STEP_ROLL)
	_body.position = _body_rest.origin + Vector3.UP * absf(sway) * STEP_LIFT
	pose_changed.emit()

func _process(in_delta: float):
	_phase = fmod(_phase + in_delta * WORK_RATE, TAU)
	var stroke := sin(_phase)
	_body.basis = _body_rest.basis.rotated(Vector3.RIGHT, -stroke * WORK_LEAN)
	_body.position = _body_rest.origin + Vector3.UP * maxf(-stroke, 0.0) * WORK_LIFT
	_grip.basis = _grip_rest * Basis(Vector3.RIGHT, -TOOL_SWING * (stroke + 0.5))
	pose_changed.emit()

func set_state(in_state: String):
	_phase = 0.0
	_body.transform = _body_rest
	_grip.basis = _grip_rest
	_sweat.emitting = in_state == "work"
	set_process(in_state == "work")
	pose_changed.emit()
