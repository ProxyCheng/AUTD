class_name SlimeModel
extends Node3D

signal landed()

const HOP_DISTANCE: float = 0.22
const HIT_DURATION: float = 0.26
const BURST_DURATION: float = 0.32

var state: StringName = &"idle"
var _rate: float = 1.0
var _phase: float = 0.0
var _elapsed: float = 0.0
var _hit_age: float = HIT_DURATION
var _takeoff_height: float = 0.0

func set_rate(in_rate: float):
	_rate = in_rate

func on_rebind():
	_phase = 0.0
	_hit_age = HIT_DURATION
	_takeoff_height = 0.0
	%model.position = Vector3.ZERO
	set_process(false)

func set_state(in_state: StringName):
	_takeoff_height = %model.position.y
	state = in_state
	_elapsed = 0.0
	%model.visible = true
	if state == &"dizzy":
		_phase = 0.0
	if state == &"die":
		_hit_age = HIT_DURATION
	set_process(state != &"walk" or _hit_age < HIT_DURATION)
	_update_pose()

func hide_remains():
	%model.hide()
	set_process(false)

# Damage can recur while the creature is already stunned.
func recoil():
	_hit_age = 0.0
	_takeoff_height = %model.position.y
	set_process(true)

func advance_step(in_distance: float):
	var next := _phase + in_distance / HOP_DISTANCE
	_phase = fmod(next, 1.0)
	_update_pose()
	if next >= 1.0:
		landed.emit()

func _process(in_delta: float):
	if _rate <= 0.0 or not is_visible_in_tree():
		return
	_elapsed += in_delta * _rate
	_hit_age = minf(HIT_DURATION, _hit_age + in_delta * _rate)
	_update_pose()
	if state == &"walk" and _hit_age >= HIT_DURATION:
		set_process(false)

func _update_pose():
	var stretch := 1.0
	var lift := 0.0
	var tilt := 0.0
	var width := 1.0
	match state:
		&"walk":
			# Contact, wind-up, ballistic flight and a soft landing.
			var flight := maxf(0.0, (_phase - 0.23) / 0.77)
			lift = 1.36 * flight * (1.0 - flight)
			stretch = 0.75 + 0.44 * smoothstep(0.1, 0.32, _phase)
			stretch -= 0.23 * smoothstep(0.32, 0.68, _phase)
			stretch -= 0.21 * smoothstep(0.87, 1.0, _phase)
		&"dizzy":
			tilt = 0.12 * sin(_elapsed * 17.0)
			stretch = 0.92
			lift = _takeoff_height * (1.0 - smoothstep(0.0, 0.13, _hit_age))
		&"die":
			var t := _elapsed / BURST_DURATION
			if t >= 1.0:
				hide_remains()
				return
			var squash := smoothstep(0.0, 0.42, t)
			var vanish := smoothstep(0.42, 1.0, t)
			lift = _takeoff_height * (1.0 - squash)
			stretch = 1.0 - 0.78 * squash - 0.21 * vanish
			width = 1.0 + 0.46 * squash - 1.45 * vanish
		_:
			stretch += 0.04 * sin(_elapsed * 4.5)
	if _hit_age < HIT_DURATION:
		var hit := _hit_age / HIT_DURATION
		stretch -= 0.58 * sin(TAU * hit) * (1.0 - hit)
		tilt += 0.26 * sin(TAU * hit) * (1.0 - hit)
	if state != &"die":
		width = minf(1.34, 1.0 / sqrt(stretch))
	%model.scale = Vector3(width, stretch, width)
	%model.position.y = lift
	%model.rotation.z = tilt
