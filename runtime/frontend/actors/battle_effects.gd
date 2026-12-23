class_name BattleEffects
extends MultiMeshInstance3D

# All visible impacts share one mesh. A dense prefix keeps inactive slots out of the draw.
const CAPACITY: int = 384
const SPARK := Color("ffb338")
const LIGHT := Color("fff3ad")
const CLAY := Color("ecbe7e")
const SOOT := Color("605667")
const GEL := Color("ff6346")

var rate: float = 1.0
var _random: RandomNumberGenerator = RandomNumberGenerator.new()
var _origins: PackedVector3Array = PackedVector3Array()
var _velocities: PackedVector3Array = PackedVector3Array()
var _sizes: PackedVector3Array = PackedVector3Array()
var _colors: PackedColorArray = PackedColorArray()
# Each slot holds age, duration, vertical acceleration and angular speed.
var _placement: PackedByteArray = PackedByteArray()
var _motion: PackedVector4Array = PackedVector4Array()

func _ready():
	_origins.resize(CAPACITY)
	_velocities.resize(CAPACITY)
	_sizes.resize(CAPACITY)
	_colors.resize(CAPACITY)
	_placement.resize(CAPACITY)
	_motion.resize(CAPACITY)
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var chip := SphereMesh.new()
	chip.radial_segments = 4
	chip.rings = 1
	chip.material = material
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = chip
	multimesh.instance_count = CAPACITY
	multimesh.visible_instance_count = 0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_process(false)

func launch(in_shot: Ballistic):
	var height := Trajectory.launch_height_for(in_shot.flight_distance, in_shot.move_speed,
		Vector2(Turret.PIVOT_FORWARD, Turret.PIVOT_HEIGHT), Vector2(Turret.SPAWN_FORWARD, Turret.SPAWN_HEIGHT))
	var origin := Vector3(in_shot.position.x, height, in_shot.position.y)
	var forward := Vector3(in_shot.direction.x, 0, in_shot.direction.y)
	var heavy := in_shot is Cannonball
	if heavy:
		_emit(origin, forward * 3.5, Vector3(0.4, 0.96, 0.4), LIGHT, 0.09, 0.0)
	else:
		# Two pale streaks follow the bolt without the powder flash.
		var side := forward.cross(Vector3.UP)
		for sign_x: float in [-1.0, 1.0]:
			_emit(origin + side * sign_x * 0.045, forward * 3.8 + side * sign_x,
				Vector3(0.035, 0.38, 0.035), LIGHT, 0.1, 0.0)
		return
	var count := 10
	for i: int in count:
		var velocity := forward * 2.6 + _ray(i, count) * 1.2 + Vector3.UP * _random.randf_range(-0.5, 1.1)
		var size := Vector3(0.16, 0.55, 0.16)
		_emit(origin, velocity, size, LIGHT if i % 2 else SPARK, 0.13, -3.0)
		_emit(origin, velocity * 0.32 + Vector3.UP, Vector3.ONE * 0.24, SOOT, 0.34, -0.6)

func arrow_trail(in_start: Vector3, in_end: Vector3):
	var delta := in_end - in_start
	if delta.is_zero_approx():
		return
	var count := clampi(ceili(delta.length() / 0.18), 1, 12)
	var length := delta.length() / count + 0.025
	for i: int in count:
		var point := in_start.lerp(in_end, (i + 0.5) / count)
		_emit(point, delta.normalized() * 0.1, Vector3(0.042, length, 0.042), LIGHT, 0.105, 0.0)

func hit(in_position: Vector3):
	_emit(in_position, Vector3.UP, Vector3.ONE * 0.28, LIGHT, 0.11, 0.0)
	for i: int in 7:
		var ray := _ray(i, 7)
		var velocity := ray * _random.randf_range(0.9, 1.8) + Vector3.UP * _random.randf_range(0.1, 1.4)
		_emit(in_position, velocity, Vector3(0.05, 0.17, 0.05), LIGHT if i % 2 else SPARK, 0.19, -4.0)

func defeat(in_position: Vector3, in_slime: bool):
	for i: int in 16:
		var ray := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 16.0)
		_emit(in_position, ray * 1.6, Vector3(0.06, 0.14, 0.06), SPARK, 0.26, 0.0)
	for i: int in 12:
		var velocity := _ray(i, 12) * _random.randf_range(0.45, 1.45)
		velocity.y = _random.randf_range(1.3, 2.6)
		var color := GEL if in_slime else CLAY
		_emit(in_position, velocity, Vector3.ONE * _random.randf_range(0.07, 0.15),
			LIGHT if i % 4 == 0 else color, 0.5, -12.0)

func blast(in_position: Vector3):
	# Throw hot fragments over the expanding ring before the smoke clears.
	for i: int in 12:
		var ray := _ray(i, 12)
		var velocity := ray * _random.randf_range(2.4, 4.1) + Vector3.UP * _random.randf_range(1.4, 3.1)
		_emit(in_position + Vector3.UP * 0.1, velocity, Vector3(0.06, 0.24, 0.06),
			SPARK if i % 3 else LIGHT, 0.38, -14.0)
	for i: int in 9:
		var ray := _ray(i, 9)
		var origin := in_position + Vector3.UP * 0.15
		_emit(origin, ray * 2.2 + Vector3.UP, Vector3.ONE * 0.56,
			LIGHT if i % 3 == 0 else SPARK, 0.18, 0.0)
		_emit(origin + ray * 0.18, ray * 0.65 + Vector3.UP * _random.randf_range(0.6, 1.4),
			Vector3.ONE * 0.33, SOOT if i % 2 else CLAY, 0.52, -0.6)

func placement(in_position: Vector3):
	for i: int in 16:
		var ray := _ray(i, 16)
		# Follow the square foundation instead of a circular damage radius.
		var rim := ray * (0.43 / maxf(absf(ray.x), absf(ray.z)))
		var velocity := ray * 0.65 + Vector3.UP * _random.randf_range(0.5, 1.1)
		_emit(in_position + rim + Vector3.UP * 0.04, velocity, Vector3(0.15, 0.10, 0.15),
			CLAY if i % 3 else LIGHT, 0.34, -5.0, true)

func _ray(in_index: int, in_total: int) -> Vector3:
	var angle := TAU * (in_index + _random.randf_range(-0.3, 0.3)) / in_total
	return Vector3(cos(angle), 0.0, sin(angle))

func _emit(in_position: Vector3, in_velocity: Vector3, in_size: Vector3, in_color: Color,
		in_duration: float, in_gravity: float, in_ui: bool = false):
	var index := multimesh.visible_instance_count
	if index >= CAPACITY:
		return
	_origins[index] = to_local(in_position)
	_velocities[index] = in_velocity
	_sizes[index] = in_size
	_colors[index] = in_color.srgb_to_linear()
	# Placement feedback follows input even when simulation time is stopped.
	_placement[index] = int(in_ui)
	_motion[index] = Vector4(0.0, in_duration, in_gravity, _random.randf_range(-7.0, 7.0))
	multimesh.visible_instance_count = index + 1
	_draw_chip(index)
	set_process(true)

func _process(in_delta: float):
	var index := 0
	while index < multimesh.visible_instance_count:
		var motion := _motion[index]
		motion.x += in_delta * (1.0 if _placement[index] else rate)
		if motion.x >= motion.y:
			var last := multimesh.visible_instance_count - 1
			multimesh.visible_instance_count = last
			_origins[index] = _origins[last]
			_velocities[index] = _velocities[last]
			_sizes[index] = _sizes[last]
			_colors[index] = _colors[last]
			_motion[index] = _motion[last]
			_placement[index] = _placement[last]
			continue
		_motion[index] = motion
		_draw_chip(index)
		index += 1
	if index == 0:
		set_process(false)

func _chip_transform(in_index: int) -> Transform3D:
	var motion := _motion[in_index]
	var t := motion.x
	var velocity := _velocities[in_index]
	var point := _origins[in_index] + velocity * t
	point.y = maxf(0.035, point.y + 0.5 * motion.z * t * t)
	var size := _sizes[in_index] * maxf(0.001, 1.0 - smoothstep(0.22, 1.0, t / motion.y))
	var orientation := Basis(Quaternion(Vector3.UP, velocity.normalized())) * Basis(Vector3.UP, motion.w * t)
	return Transform3D(orientation.scaled_local(size), point)

func _draw_chip(in_index: int):
	multimesh.set_instance_transform(in_index, _chip_transform(in_index))
	multimesh.set_instance_color(in_index, _colors[in_index])
