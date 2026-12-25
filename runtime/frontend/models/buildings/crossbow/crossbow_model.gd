class_name CrossbowModel
extends TurretModel

# Nock positions are in the tilting rail frame. The arrow origin is its tip.
const REST := Vector3(0, -0.12, 0.09)
const DRAW := Vector3(0, 0.255, 0.09)
const LENGTH: float = 0.695
const ARROW_BASIS := Basis(Vector3.LEFT, Vector3.BACK, Vector3.UP)
const ARROW_SCALE: float = LENGTH / 1.82
const WINDING: float = TAU * 2.0

var _bag: Bag = null
var _from: Transform3D = Transform3D.IDENTITY
var _draw: float = 0.0

func _ready():
	_pose(0.0)

func bind_bag(in_bag: Bag):
	if is_instance_valid(_bag) and _bag.count_changed.is_connected(_refresh_arrow):
		_bag.count_changed.disconnect(_refresh_arrow)
	super(in_bag)
	_bag = in_bag
	if is_instance_valid(_bag):
		_bag.count_changed.connect(_refresh_arrow)
	if _state == "loading":
		_capture_slot()
	_refresh_arrow()

func _capture_slot():
	_from = %body.global_transform.affine_inverse() * _ammo_stack.next_slot_transform()

func _on_loading():
	_capture_slot()
	_pose(0.0)

func _on_firing():
	_pose(1.0)

func _on_resting():
	_pose(1.0 if _state == "ready" else 0.0)

func _on_progress(in_progress: float):
	var amount := clampf(in_progress, 0.0, 1.0)
	if _state == "firing":
		# The limbs pass through rest once, then settle before loading.
		var t := 1.0 - amount
		amount = cos(t * TAU * 0.92) * pow(1.0 - t, 3.0)
	_pose(amount)

func set_load_progress(in_progress: float):
	super(in_progress)
	if _state == "loading":
		_refresh_arrow()

func _pose(in_draw: float):
	_draw = in_draw
	%wheel.rotation.x = maxf(_draw, 0.0) * WINDING
	%left_arm.rotation.z = -0.25 * _draw
	%right_arm.rotation.z = 0.25 * _draw
	var nock := REST.lerp(DRAW, _draw)
	_stretch(%left_string, %left_arm.transform * %left_tip.position, nock)
	_stretch(%right_string, %right_arm.transform * %right_tip.position, nock)
	_refresh_arrow()

func _stretch(in_string: Node3D, in_tip: Vector3, in_nock: Vector3):
	var span := in_nock - in_tip
	var orientation := Basis(Quaternion(Vector3.UP, span.normalized()))
	in_string.transform = Transform3D(orientation.scaled_local(Vector3(1, span.length(), 1)), (in_tip + in_nock) * 0.5)

func _refresh_arrow():
	%Arrow.visible = _state in HELD_STATES and is_instance_valid(_bag) and _bag.count > 0
	var tip := REST.lerp(DRAW, _draw) + Vector3.DOWN * LENGTH
	var pose := Transform3D(ARROW_BASIS.scaled(Vector3.ONE * ARROW_SCALE), tip)
	if _state == "loading" and is_instance_valid(_bag):
		pose = Trs.lerp(_from, pose, smoothstep(0.0, 1.0, _load_progress))
		pose.origin.z += 0.16 * sin(PI * _load_progress)
	%Arrow.transform = pose

func _aim_pitch(in_center: Vector2, in_aim: Vector2, in_target: Vector2) -> float:
	return Trajectory.aim_pitch_for(in_center, in_aim, in_target,
		Vector2(Turret.PIVOT_FORWARD, Turret.PIVOT_HEIGHT - _target_height),
		Vector2(Turret.SPAWN_FORWARD, Turret.SPAWN_HEIGHT - _target_height), Crossbow.ARROW_SPEED)
