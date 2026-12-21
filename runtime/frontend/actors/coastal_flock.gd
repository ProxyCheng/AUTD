class_name CoastalFlock
extends Node3D

# A short passage followed by open sky. Wings share a mesh and rotate at the shoulder.
const PERIOD: float = 42.0
const FLIGHT: float = 9.0
const OFFSETS: Array[Vector3] = [Vector3.ZERO, Vector3(-0.73, 0.12, 0.54), Vector3(-1.08, -0.14, -0.63)]

var _time: float = PERIOD - 7.0
var _extent: Vector2 = Vector2.ZERO
var _birds: Array[Node3D] = []
var _wings: Array[Node3D] = []
var _pass: int = 0

func _ready():
	var wing := SurfaceTool.new()
	wing.begin(Mesh.PRIMITIVE_TRIANGLES)
	var feathers := StandardMaterial3D.new()
	feathers.cull_mode = BaseMaterial3D.CULL_DISABLED
	feathers.vertex_color_use_as_albedo = true
	feathers.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wing.set_material(feathers)
	wing.set_color(Color("fff4d6").srgb_to_linear())
	wing.add_vertex(Vector3(-0.064, 0, 0))
	wing.add_vertex(Vector3(0.052, 0, 0))
	wing.add_vertex(Vector3(0.028, 0.034, 0.15))
	wing.add_vertex(Vector3(-0.064, 0, 0))
	wing.add_vertex(Vector3(0.028, 0.034, 0.15))
	wing.add_vertex(Vector3(-0.056, 0.026, 0.135))
	wing.set_color(Color("435267").srgb_to_linear())
	wing.add_vertex(Vector3(-0.056, 0.026, 0.135))
	wing.add_vertex(Vector3(0.028, 0.034, 0.15))
	wing.add_vertex(Vector3(-0.102, 0.006, 0.28))
	wing.generate_normals()
	var mesh := wing.commit()
	var body := SphereMesh.new()
	body.radial_segments = 6
	body.rings = 3
	body.radius = 0.034
	body.height = 0.2
	for offset: Vector3 in OFFSETS:
		var bird := Node3D.new()
		bird.scale = Vector3.ONE * 0.74
		add_child(bird)
		_birds.append(bird)
		bird.position = offset
		var torso := MeshInstance3D.new()
		torso.mesh = body
		torso.rotation.z = PI * 0.5
		bird.add_child(torso)
		for side: int in [-1, 1]:
			var shoulder := Node3D.new()
			bird.add_child(shoulder)
			var feather := MeshInstance3D.new()
			feather.mesh = mesh
			feather.scale.z = side
			shoulder.add_child(feather)
			_wings.append(shoulder)
	hide()

func set_extent(in_half: Vector2):
	_extent = in_half

func _process(in_delta: float):
	_time += in_delta
	if _time >= PERIOD:
		_time = fmod(_time, PERIOD)
		_pass += 1
	if _time > FLIGHT or _extent.x <= 0.0:
		hide()
		return
	show()
	var t := _time / FLIGHT
	var heading := 1.0 if _pass % 2 == 1 else -1.0
	var span := _extent.x + 7.0
	var drift := sin(t * PI)
	position = Vector3(_extent.x - 0.5 + heading * span * (2.0 * t - 1.0),
		1.55 + 0.34 * drift, _extent.y - 0.5 - heading * _extent.y * 0.64 + drift * 0.75)
	rotation.y = atan2(-0.75 * PI * cos(PI * t), heading * span * 2.0)
	for i: int in _birds.size():
		var phase := _time * 9.0 + i * 1.8
		var flap := sin(phase) * smoothstep(-0.5, 0.6, sin(phase * 0.23)) * 0.57
		_birds[i].position.y = OFFSETS[i].y + cos(phase) * 0.017
		_wings[i * 2].rotation.x = flap
		_wings[i * 2 + 1].rotation.x = -flap
