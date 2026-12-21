class_name SlimeModel
extends Node3D

var state: StringName = &"idle"
var _elapsed: float = 0.0

func set_state(in_state: StringName):
	state = in_state
	_elapsed = 0.0
	set_process(true)
	_update_pose()

func _process(in_delta: float):
	if not is_visible_in_tree():
		return
	_elapsed += in_delta
	_update_pose()

func _update_pose():
	var stretch := 1.0
	var lift := 0.0
	var tilt := 0.0
	match state:
		&"walk":
			var phase := fmod(_elapsed, 0.48) / 0.48
			var arc := maxf(0.0, sin(PI * (phase - 0.12) / 0.76))
			lift = arc * 0.14
			stretch = 0.82 + 0.26 * arc
		&"hit":
			if _elapsed >= 0.2:
				set_state(&"dizzy")
				return
			stretch = 1.0 - 0.36 * sin(PI * _elapsed / 0.2)
		&"dizzy":
			tilt = 0.12 * sin(_elapsed * 17.0)
			stretch = 0.89
		&"die":
			var fall := smoothstep(0.0, 0.36, _elapsed)
			stretch = 1.0 - 0.94 * fall
			lift = -0.05 * fall
			if fall >= 1.0:
				set_process(false)
		_:
			stretch += 0.035 * sin(_elapsed * 4.5)
	# Keep the base planted and preserve volume except during collapse.
	var width := minf(1.19, 1.0 / sqrt(stretch))
	%model.scale = Vector3(width, stretch, width)
	%model.position.y = lift
	%model.rotation.z = tilt
