extends SceneTree

# Touch camera gestures: twist follows the fingers, pinch is proportional,
# a two-finger vertical drag tilts, pan has no slop jump and coasts on release.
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
	_check_twist(camera, center)
	camera.reset_view()
	_check_pinch(camera, center)
	camera.reset_view()
	_check_tilt(camera, center)
	camera.reset_view()
	_check_slop(camera, center)
	camera.reset_view()
	_check_fling(camera, center)
	print("RESULT failed=", _failed)
	quit(_failed)

func _check_twist(in_camera: CameraController, in_center: Vector2):
	var radius := 120.0
	var probe_screen := in_center + Vector2(120.0, 0.0)
	var probe_ground := in_camera.ground_point_from_screen(probe_screen)
	var anchor_before := in_camera.ground_point_from_screen(in_center)
	var angle_before := (probe_screen - in_center).angle()
	var yaw_before := in_camera.rotation.y
	_touch(0, in_center - Vector2(radius, 0.0), true)
	_touch(1, in_center + Vector2(radius, 0.0), true)
	var steps := 20
	var turn_total := deg_to_rad(20.0)
	for i: int in range(1, steps + 1):
		var turn := turn_total * float(i) / float(steps)
		var offset := Vector2(radius * cos(turn), radius * sin(turn))
		_drag(0, in_center - offset)
		_drag(1, in_center + offset)
	var angle_after := (in_camera.unproject_position(probe_ground) - in_center).angle()
	var anchor_after := in_camera.ground_point_from_screen(in_center)
	_touch(0, in_center - radius * Vector2.RIGHT, false)
	_touch(1, in_center + radius * Vector2.RIGHT, false)
	_check(is_equal_approx(rad_to_deg(in_camera.rotation.y - yaw_before), 20.0), "twist adds its screen angle to yaw")
	_check(wrapf(angle_after - angle_before, -PI, PI) > deg_to_rad(5.0), "clockwise twist turns the ground clockwise")
	_check(anchor_before.distance_to(anchor_after) < 0.01, "twist keeps the ground anchor under the midpoint")

func _check_pinch(in_camera: CameraController, in_center: Vector2):
	var height_before := in_camera.global_position.y
	var pitch_before := in_camera.rotation.x
	var anchor_before := in_camera.ground_point_from_screen(in_center)
	var radius := 120.0
	_touch(0, in_center - Vector2(radius, 0.0), true)
	_touch(1, in_center + Vector2(radius, 0.0), true)
	var steps := 20
	for i: int in range(1, steps + 1):
		var widened := radius * (1.0 + float(i) / float(steps))
		_drag(0, in_center - Vector2(widened, 0.0))
		_drag(1, in_center + Vector2(widened, 0.0))
	var final_radius := radius * 2.0
	_touch(0, in_center - Vector2(final_radius, 0.0), false)
	_touch(1, in_center + Vector2(final_radius, 0.0), false)
	_check(absf(in_camera.global_position.y - height_before * 0.5) < 0.01, "pinch scales height with the span ratio")
	_check(in_camera.ground_point_from_screen(in_center).distance_to(anchor_before) < 0.02, "pinch keeps the ground anchor under the midpoint")
	_check(is_equal_approx(in_camera.rotation.x, pitch_before), "pinch leaves pitch unchanged")

func _check_tilt(in_camera: CameraController, in_center: Vector2):
	var pitch_before := in_camera.rotation.x
	var yaw_before := in_camera.rotation.y
	var height_before := in_camera.global_position.y
	var anchor_before := in_camera.ground_point_from_screen(in_center)
	var radius := 120.0
	var total := 70.0
	_touch(0, in_center - Vector2(radius, 0.0), true)
	_touch(1, in_center + Vector2(radius, 0.0), true)
	var steps := 20
	for i: int in range(1, steps + 1):
		var drop := total * float(i) / float(steps)
		_drag(0, in_center - Vector2(radius, 0.0) + Vector2(0.0, drop))
		_drag(1, in_center + Vector2(radius, 0.0) + Vector2(0.0, drop))
	var final_midpoint := in_center + Vector2(0.0, total)
	_touch(0, in_center - Vector2(radius, 0.0) + Vector2(0.0, total), false)
	_touch(1, in_center + Vector2(radius, 0.0) + Vector2(0.0, total), false)
	_check(in_camera.rotation.x > pitch_before + deg_to_rad(3.0), "two-finger drag down tilts the view")
	_check(in_camera.rotation.x < pitch_before + deg_to_rad(20.0), "tilt follows the drag distance")
	_check(is_equal_approx(in_camera.rotation.y, yaw_before), "tilt leaves yaw unchanged")
	_check(absf(in_camera.global_position.y - height_before) < 0.001, "tilt leaves zoom unchanged")
	_check(in_camera.ground_point_from_screen(final_midpoint).distance_to(anchor_before) < 0.02, "tilt keeps the anchor under the fingers")

func _check_slop(in_camera: CameraController, in_center: Vector2):
	var anchor := in_camera.ground_point_from_screen(in_center)
	_touch(0, in_center, true)
	for dx: float in [4.0, 10.0, 11.0]:
		_drag(0, in_center + Vector2(dx, 0.0))
	_check(in_camera.unproject_position(anchor).distance_to(in_center) < 0.01, "sub-threshold drag does not move the camera")
	_drag(0, in_center + Vector2(18.0, 0.0))
	var moved_to := in_camera.unproject_position(anchor)
	_check(moved_to.x - in_center.x > 5.0 and moved_to.x - in_center.x < 10.0, "pan starts without replaying the touch slop")
	_touch(0, in_center + Vector2(18.0, 0.0), false)

func _check_fling(in_camera: CameraController, in_center: Vector2):
	in_camera.set_map_size(Vector2i(64, 64))
	in_camera._process(1.0 / 60.0)
	var start_position := in_camera.global_position
	var pointer := in_center
	_touch(0, pointer, true)
	var steps := 12
	for i: int in range(1, steps + 1):
		pointer += Vector2(-18.0, 0.0)
		_drag(0, pointer)
		in_camera._process(1.0 / 60.0)
	var pan_direction := in_camera.global_position - start_position
	_check(pan_direction.length() > 0.1, "one-finger drag pans the camera")
	var position_at_release := in_camera.global_position
	_touch(0, pointer, false)
	_check(in_camera._fling_velocity.length() > 0.0, "a released drag keeps its velocity")
	in_camera._process(1.0 / 60.0)
	var coasted := in_camera.global_position - position_at_release
	_check(coasted.dot(pan_direction) > 0.0 and coasted.length() > 0.001, "the pan coasts in the drag direction after release")
	for i: int in range(180):
		in_camera._process(1.0 / 60.0)
	_check(in_camera._fling_velocity.length() < 0.05, "the fling settles")
	var rest := in_camera.global_position
	in_camera._process(1.0 / 60.0)
	_check(in_camera.global_position.distance_to(rest) < 0.001, "the camera stays still after settling")
	in_camera.set_map_size(Vector2i.ZERO)
