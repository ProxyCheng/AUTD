class_name RaiderModel
extends Node3D

var _rate: float = 1.0
var _state: String = "idle"
var _phase: float = 0.0
var _elapsed: float = 0.0

func set_rate(in_rate: float):
	_rate = in_rate

func on_rebind():
	_phase = 0.0
	_elapsed = 0.0
	_state = "idle"
	show()
	_pose()

func set_state(in_state: String):
	_state = in_state
	_elapsed = 0.0
	set_process(true)
	_pose()

func _process(in_delta: float):
	if not is_visible_in_tree() or _rate <= 0.0:
		return
	var delta := in_delta * _rate
	_elapsed += delta
	_phase = fposmod(_phase + delta * _frequency(), TAU)
	_pose()
	if _state == "die" and _elapsed >= 0.36:
		hide()
		set_process(false)

func _frequency() -> float:
	return 10.0

func _pose():
	var fall := smoothstep(0.0, 0.36, _elapsed) if _state == "die" else 0.0
	var recoil := 1.0 - smoothstep(0.0, 0.23, _elapsed) if _state == "dizzy" else 0.0
	%body.scale = Vector3.ONE * (1.0 - 0.99 * fall)
	%body.rotation.x = -0.28 * recoil - fall
	var stride := sin(_phase) if _state == "walk" else 0.0
	%body.position.y = absf(stride) * 0.055
	_animate(stride)

func _animate(in_stride: float):
	%left.position.z = in_stride * 0.125
	%right.position.z = -in_stride * 0.125
	%body.rotation.z = in_stride * 0.07
