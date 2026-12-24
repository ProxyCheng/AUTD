class_name LaborModel
extends Node3D

signal pose_changed()
signal foot_planted()
signal struck()

const STEP_LENGTH: float = 0.18
const CONTACT: float = 0.65
const COATS: Array[Color] = [
	Color("1f9a96"), Color("dc6041"), Color("487ece"),
	Color("92ad46"), Color("a56bc0"), Color("e49a37"),
]
const INK := Color("303246")
const BRASS := Color("ffc154")
static var _cloth: Array[StandardMaterial3D] = []
static var _heads: Dictionary[String, Mesh] = {} # Job to shared face and hat.

@onready var _body: Node3D = $labor
@onready var _left: Node3D = _body.get_node(^"arm_l")
@onready var _right: Node3D = _body.get_node(^"arm_r")
@onready var _boot_l: Node3D = _body.get_node(^"boot_l")
@onready var _boot_r: Node3D = _body.get_node(^"boot_r")
@onready var _head: MeshInstance3D = _body.get_node(^"head")
@onready var _torso: MeshInstance3D = _body.get_node(^"torso")
@onready var _grip: Marker3D = %grip
@onready var _helmet: Marker3D = %helmet
@onready var _sweat: GPUParticles3D = %sweat

var _rest: Dictionary[Node3D, Transform3D] = {} # Part to imported bind transform.
var _state: String = ""
var _phase: float = 0.0
var _rate: float = 1.0
var _loaded: bool = false
var _period: float = 0.65
var _reach: float = 1.0
var _operating: bool = false

func _ready():
	if _heads.is_empty():
		_heads[""] = _head.mesh
		for tint: Color in COATS:
			var cloth: StandardMaterial3D = _torso.get_active_material(0).duplicate()
			cloth.albedo_color = tint
			_cloth.append(cloth)
	for part: Node3D in [_left, _right, _boot_l, _boot_r, _torso, _head, _grip, _helmet]:
		_rest[part] = part.transform
	_sweat.scale = Vector3.ONE / EntityActor.MODEL_SCALE
	_sweat.position = Vector3(0, 0.78, -0.29)
	set_process(false)

func set_uniform(in_id: int):
	var cloth := _cloth[posmod(in_id - 1, _cloth.size())]
	for part: MeshInstance3D in [_torso, _left, _right]:
		part.set_surface_override_material(0, cloth)

func set_hat(in_job: String):
	var key := "crossbow" if in_job == "cannon" else in_job
	if not _heads.has(key):
		_heads[key] = _make_head(key)
	_head.mesh = _heads[key]

# Keep the imported eyes and skin. Replace only the gold helmet surface,
# batching all colored trim into one surface under the cargo mount.
static func _make_head(in_job: String) -> Mesh:
	var base := _heads[""]
	var hat := SurfaceTool.new()
	hat.begin(Mesh.PRIMITIVE_TRIANGLES)
	hat.set_smooth_group(-1)
	match in_job:
		"transport":
			_band(hat, 0.275, 0.317, 0.35, 0.35, INK)
			_band(hat, 0.282, 0.317, 0.3, 0.3, INK, 0.205, 10, 0.71)
			_band(hat, 0.317, 0.46, 0.345, 0.31, Color("2f91bb"))
			_band(hat, 0.46, 0.49, 0.31, 0.23, Color("65c7db"))
		"tree_workshop":
			_band(hat, 0.275, 0.325, 0.425, 0.375, Color("41683b"))
			_band(hat, 0.325, 0.38, 0.34, 0.325, Color("91502d"))
			_band(hat, 0.38, 0.53, 0.325, 0.10, Color("91be4b"))
		"stone_mine":
			_band(hat, 0.275, 0.32, 0.38, 0.38, Color("e76b23"))
			_band(hat, 0.32, 0.39, 0.35, 0.35, INK)
			_band(hat, 0.39, 0.525, 0.35, 0.22, Color("ff9128"))
			_band(hat, 0.322, 0.486, 0.13, 0.13, INK, 0.301, 4)
			_band(hat, 0.348, 0.46, 0.09, 0.09, Color("fff495"), 0.349, 4)
		"crossbow":
			_band(hat, 0.275, 0.32, 0.355, 0.355, BRASS)
			_band(hat, 0.32, 0.445, 0.355, 0.31, Color("385171"))
			_band(hat, 0.445, 0.48, 0.31, 0.215, INK)
			_band(hat, 0.433, 0.532, 0.16, 0.135, Color("ed4938"), 0.0, 4, 2.45)
		"crafting_workshop":
			_band(hat, 0.275, 0.35, 0.34, 0.34, Color("984438"))
			_band(hat, 0.35, 0.45, 0.34, 0.39, Color("ffeabe"))
			_band(hat, 0.45, 0.51, 0.39, 0.29, Color("fff1d3"))
		"tool_workshop":
			_band(hat, 0.275, 0.365, 0.34, 0.34, INK)
			_band(hat, 0.365, 0.5, 0.34, 0.245, Color("b2482c"))
			for side: float in [-1.0, 1.0]:
				_band(hat, 0.32, 0.45, 0.086, 0.086, BRASS, 0.286, 8, 0.8, side * 0.107)
				_band(hat, 0.34, 0.43, 0.061, 0.061, Color("23445d"), 0.318, 8, 0.8, side * 0.107)
		_:
			return base
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	hat.set_material(material)
	hat.generate_normals()
	var result := ArrayMesh.new()
	for i: int in base.get_surface_count():
		if base.surface_get_material(i).resource_name == "Gold":
			continue
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, base.surface_get_arrays(i))
		result.surface_set_material(result.get_surface_count() - 1, base.surface_get_material(i))
	return hat.commit(result)

# Heights are relative to the neck. The imported face points along +Z.
static func _band(in_hat: SurfaceTool, in_low: float, in_high: float, in_base: float, in_top: float, in_color: Color, in_z: float = 0.0, in_sides: int = 10, in_depth: float = 0.89, in_x: float = 0.0):
	var bottom := Vector3(in_x, in_low, in_z)
	var top := Vector3(in_x, in_high, in_z)
	in_hat.set_color(in_color.srgb_to_linear())
	for i: int in in_sides:
		var angle := TAU * (i - 0.5) / in_sides
		var next := angle + TAU / in_sides
		var a := Vector3(sin(angle), 0, cos(angle) * in_depth)
		var b := Vector3(sin(next), 0, cos(next) * in_depth)
		var lo := bottom + a * in_base
		var end := bottom + b * in_base
		var hi := top + a * in_top
		var tip := top + b * in_top
		for vertex: Vector3 in [lo, hi, tip, lo, tip, end, top, tip, hi, bottom, lo, end]:
			in_hat.add_vertex(vertex)

func tool_mount() -> Node3D:
	return _grip

func cargo_mount() -> Node3D:
	return _helmet

func set_rate(in_rate: float):
	_rate = in_rate
	_sweat.speed_scale = in_rate

func set_carrying(in_loaded: bool):
	if _loaded == in_loaded:
		return
	_loaded = in_loaded
	_pose()

func set_state(in_state: String, in_job: String = ""):
	_state = in_state
	_phase = fmod(float(get_instance_id() % 113) / 113.0, 1.0) if _state == "idle" else 0.0
	_operating = in_job in ["crossbow", "cannon", "crafting_workshop", "tool_workshop"]
	if _operating:
		_phase = DriveStationModel.phase
	match in_job:
		"tree_workshop":
			_period = 0.72
			_reach = 1.72
		"stone_mine":
			_period = 0.84
			_reach = 1.94
		_:
			_period = 0.52
			_reach = 0.95
	_sweat.emitting = _state == "work"
	set_process(_state in ["work", "idle"])
	_pose()

# One half cycle per footfall. Distance already includes the load penalty.
func advance_step(in_distance: float):
	var next := _phase + in_distance / (2.0 * STEP_LENGTH)
	var landed := floori(next * 2.0) > floori(_phase * 2.0)
	_phase = fmod(next, 1.0)
	_pose()
	if landed:
		foot_planted.emit()

func _process(in_delta: float):
	if _rate <= 0.0 or not is_visible_in_tree():
		return
	var next := _phase + in_delta * _rate / (_period if _state == "work" else 3.2)
	if _operating:
		next = DriveStationModel.phase
		if next < _phase:
			next += 1.0
	var hit := _state == "work" and floori(next - CONTACT) > floori(_phase - CONTACT)
	_phase = fmod(next, 1.0)
	_pose()
	if hit:
		struck.emit()

# Rotate in parent space so the importer's axis conversion stays intact.
func _pivot(in_origin: Vector3, in_rotation: Basis) -> Transform3D:
	return Transform3D(in_rotation, in_origin - in_rotation * in_origin)

func _pose():
	var wave := sin(TAU * _phase)
	var stride := wave if _state == "walk" else 0.0
	var swing := cos(TAU * _phase) if _state == "walk" else 0.0
	var breath := wave if _state == "idle" else 0.0
	var lean := 0.1 if _loaded else 0.0
	var lift := absf(stride) * 0.042 + breath * 0.009
	var left := swing * -0.58 - 0.09
	var right := swing * 0.58 - 0.09
	var twist := stride * 0.09
	var shaft := 0.12 - swing * 0.18
	if _state == "work":
		if _operating:
			left = -1.28 - wave * 0.36
			right = -1.28 + wave * 0.36
			lean = 0.12 + wave * 0.065
		else:
			# Long wind-up, fast downstroke, then settle after contact.
			var wind := smoothstep(0.0, 0.46, _phase) - smoothstep(0.46, CONTACT, _phase)
			var hit := smoothstep(0.47, CONTACT, _phase) - smoothstep(CONTACT, 1.0, _phase)
			left = -0.86 - _reach * wind + 0.28 * hit
			right = -0.6 + 0.45 * wind - 0.48 * hit
			lean = 0.08 - 0.19 * wind + 0.32 * hit
			twist = 0.25 * (hit - wind)
			lift = 0.018 * wind - 0.04 * hit
			shaft = 0.47 + 0.94 * hit - 1.02 * wind
	elif _loaded:
		right = -2.42
		left *= 0.4
		twist *= 0.3
	var upper := _pivot(_rest[_torso].origin, Basis(Vector3.UP, twist) * Basis(Vector3.RIGHT, lean))
	upper.origin += Vector3(stride * 0.028, lift, 0)
	_torso.transform = upper * _rest[_torso]
	var neck := upper * _pivot(_rest[_head].origin, Basis(Vector3.RIGHT, -lean * 0.68 + breath * 0.035))
	_head.transform = neck * _rest[_head]
	_helmet.transform = neck * _rest[_helmet]
	var arm := upper * _pivot(_rest[_left].origin, Basis(Vector3.RIGHT, left))
	_left.transform = arm * _rest[_left]
	_right.transform = upper * _pivot(_rest[_right].origin, Basis(Vector3.RIGHT, right)) * _rest[_right]
	_grip.transform = arm * _rest[_grip]
	if _operating:
		var reach := 0.028 * cos(TAU * _phase)
		_left.position.z += reach
		_grip.position.z += reach
		_right.position.z -= reach
	# The grip faces -Z, reversing local pitch relative to the arm.
	_grip.rotate_object_local(Vector3.RIGHT, left - shaft)
	_boot_l.position = _rest[_boot_l].origin + Vector3(0, maxf(stride, 0.0) * 0.094, -swing * 0.15)
	_boot_r.position = _rest[_boot_r].origin + Vector3(0, maxf(-stride, 0.0) * 0.094, swing * 0.15)
	pose_changed.emit()
