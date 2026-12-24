@tool
class_name DriveStationModel
extends Node3D

# Cache the fixed woodwork separately from the rotating shaft.
const TIMBER := Color("a65a31")
const PLANK := Color("e1994a")
const BRASS := Color("ffbf4c")
const STEEL := Color("344553")
const RIM := Color("566b77")
const ENAMEL := Color("198e90")
const PERIOD: float = 0.78
static var phase: float = 0.0
static var _frames: Dictionary[int, ArrayMesh] = {} # Rack layout to shared geometry.
static var _shaft: ArrayMesh = null

@export_enum("Magazine", "Munitions", "Tools") var layout: int = 0
var _surface: SurfaceTool = null

static func advance(in_delta: float):
	phase = fposmod(phase + in_delta / PERIOD, 1.0)

func _ready():
	if not _frames.has(layout):
		_begin()
		_frame()
		_frames[layout] = _surface.commit()
	if not _shaft:
		_begin()
		_crank()
		_shaft = _surface.commit()
	_surface = null
	%frame.mesh = _frames[layout]
	%shaft.mesh = _shaft
	set_process(false)

func set_state(in_state: String):
	var running := in_state in ["working", "charging", "loading", "ready", "firing"]
	set_process(running)
	%shaft.rotation.x = TAU * phase - PI * 0.5 if running else 0.0

func _process(in_delta: float):
	if in_delta > 0.0 and is_visible_in_tree():
		%shaft.rotation.x = TAU * phase - PI * 0.5

func _begin():
	_surface = SurfaceTool.new()
	_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.86
	_surface.set_material(material)

func _box(in_color: Color, in_position: Vector3, in_size: Vector3):
	var box := BoxMesh.new()
	box.size = in_size
	_append(box, in_color, Transform3D(Basis.IDENTITY, in_position))

func _wheel(in_color: Color, in_x: float, in_radius: float, in_width: float):
	var drum := CylinderMesh.new()
	drum.top_radius = in_radius
	drum.bottom_radius = in_radius
	drum.height = in_width
	drum.radial_segments = 12
	drum.rings = 0
	_append(drum, in_color, Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(in_x, 0, 0)))

func _append(in_mesh: PrimitiveMesh, in_color: Color, in_transform: Transform3D):
	var arrays := in_mesh.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var linear := in_color.srgb_to_linear()
	for index: int in arrays[Mesh.ARRAY_INDEX]:
		_surface.set_color(linear)
		_surface.set_normal(in_transform.basis * normals[index])
		_surface.add_vertex(in_transform * vertices[index])

func _crank():
	_wheel(STEEL, 0, 0.019, 0.38)
	_wheel(BRASS, -0.184, 0.119, 0.043)
	_wheel(STEEL, -0.21, 0.088, 0.015)
	_wheel(ENAMEL, -0.223, 0.046, 0.025)
	_wheel(BRASS, -0.24, 0.019, 0.012)
	for side: float in [-1.0, 1.0]:
		_box(PLANK, Vector3(-0.221, side * 0.067, 0), Vector3(0.012, 0.04, 0.024))
		_box(BRASS, Vector3(side * 0.038, side * 0.017, 0), Vector3(0.022, 0.057, 0.024))
		_box(TIMBER, Vector3(side * 0.08, side * 0.034, 0), Vector3(0.074, 0.024, 0.026))
		_box(BRASS, Vector3(side * 0.119, side * 0.034, 0), Vector3(0.014, 0.032, 0.032))

func _frame():
	_box(STEEL, Vector3(0, 0.025, 0.27), Vector3(0.34, 0.05, 0.22))
	_box(ENAMEL, Vector3(0, 0.10, 0.24), Vector3(0.265, 0.10, 0.116))
	for side: float in [-1.0, 1.0]:
		_box(TIMBER, Vector3(side * 0.145, 0.09, 0.30), Vector3(0.043, 0.18, 0.135))
		_box(BRASS, Vector3(side * 0.145, 0.186, 0.30), Vector3(0.05, 0.023, 0.145))
	if layout == 0:
		_box(STEEL, Vector3(0.361, 0.015, 0.244), Vector3(0.231, 0.03, 0.40))
		_bin(Vector3(0.361, 0.078, 0.244), 0.249, 0.416)
		_box(STEEL, Vector3(0.24, 0.04, 0.196), Vector3(0.26, 0.07, 0.14))
	else:
		_box(STEEL, Vector3(0.335, 0.048, 0), Vector3(0.25, 0.092, 0.78))
		_box(TIMBER, Vector3(0, 0.062, 0.14), Vector3(0.51, 0.12, 0.17))
		_box(PLANK, Vector3(0, 0.145, 0.14), Vector3(0.54, 0.05, 0.186))
		for i: int in layout + 1:
			var length := 0.87 / (layout + 1)
			_bin(Vector3(0.333, 0.113, (layout * 0.5 - i) * length), 0.309, length - 0.012)

func _bin(in_center: Vector3, in_width: float, in_depth: float):
	_box(TIMBER, in_center + Vector3.DOWN * 0.027, Vector3(in_width, 0.054, in_depth))
	_box(STEEL, in_center, Vector3(in_width - 0.012, 0.01, in_depth - 0.012))
	for side: float in [-1.0, 1.0]:
		var edge := (in_width - 0.02) * side * 0.5
		_box(PLANK, in_center + Vector3(edge, 0.019, 0), Vector3(0.02, 0.063, in_depth))
		var end := (in_depth - 0.024) * side * 0.5
		_box(RIM, in_center + Vector3(0, 0.012, end), Vector3(in_width, 0.042, 0.024))
		for x: float in [-1.0, 1.0]:
			_box(BRASS, in_center + Vector3(edge * x, 0, end), Vector3(0.032, 0.114, 0.035))
