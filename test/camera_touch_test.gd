extends SceneTree

# Two-finger twist must turn the ground the same way the fingers rotate.
var _failed: int = 0

func _initialize():
	_run.call_deferred()

func _check(in_ok: bool, in_label: String):
	print(in_label, " ok=", in_ok)
	if not in_ok:
		_failed += 1

func _touch(in_index: int, in_position: Vector2, in_pressed: bool):
	var event := InputEventScreenTouch.new()
	event.index = in_index
	event.position = in_position
	event.pressed = in_pressed
	root.push_input(event, true)

func _drag(in_index: int, in_position: Vector2):
	var event := InputEventScreenDrag.new()
	event.index = in_index
	event.position = in_position
	root.push_input(event, true)

func _run():
	root.size = Vector2i(1152, 648)
	await process_frame
	var camera := CameraController.new()
	camera.position = Vector3(3.62, 6.48, 9.43)
	camera.rotation_degrees = Vector3(-49.0, -14.0, 0.0)
	camera.fov = 47.0
	root.add_child(camera)
	camera.current = true
	await process_frame
	await process_frame
	var center: Vector2 = root.get_visible_rect().get_center()
	var radius := 120.0
	var probe_screen := center + Vector2(120.0, 0.0)
	var probe_ground := camera.ground_point_from_screen(probe_screen)
	var anchor_before := camera.ground_point_from_screen(center)
	var angle_before := (probe_screen - center).angle()
	var yaw_before := camera.rotation.y
	_touch(0, center - Vector2(radius, 0.0), true)
	_touch(1, center + Vector2(radius, 0.0), true)
	var steps := 20
	var turn_total := deg_to_rad(20.0)
	for i: int in range(1, steps + 1):
		var turn := turn_total * float(i) / float(steps)
		var offset := Vector2(radius * cos(turn), radius * sin(turn))
		_drag(0, center - offset)
		_drag(1, center + offset)
	var angle_after := (camera.unproject_position(probe_ground) - center).angle()
	var anchor_after := camera.ground_point_from_screen(center)
	_touch(0, center - radius * Vector2.RIGHT, false)
	_touch(1, center + radius * Vector2.RIGHT, false)
	_check(is_equal_approx(rad_to_deg(camera.rotation.y - yaw_before), 20.0), "twist adds its screen angle to yaw")
	_check(wrapf(angle_after - angle_before, -PI, PI) > deg_to_rad(5.0), "clockwise twist turns the ground clockwise")
	_check(anchor_before.distance_to(anchor_after) < 0.01, "twist keeps the ground anchor under the midpoint")
	print("RESULT failed=", _failed)
	quit(_failed)
