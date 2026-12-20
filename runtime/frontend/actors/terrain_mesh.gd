class_name TerrainMesh
extends RefCounted

# Each bit is an open side, in clockwise order on the XZ plane.
const SIDES: Array[Vector2i] = [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]
const VARIANTS: int = 16
const PATH_HALF_WIDTH: float = 0.29
const WATER_HEIGHT: float = -0.48
const GRASS: Color = Color("96b962")
const SAND: Color = Color("eac17e")
const ROCK: Color = Color("958475")

# Shared by terrain actors. Keys pack the variant and the four-bit road and cliff masks.
static var _meshes: Dictionary[int, ArrayMesh] = {}
static var _mat: StandardMaterial3D = null
var _surface: SurfaceTool = SurfaceTool.new()
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

static func tile(in_axis: Vector2i, in_road: int, in_edges: int, in_occupied: bool) -> ArrayMesh:
	var variant := posmod(hash(in_axis), VARIANTS)
	var key := variant | (in_edges << 4) | ((in_road + 1) << 8)
	if in_occupied and in_road < 0:
		key |= 1 << 13
	if not _meshes.has(key):
		var builder := TerrainMesh.new()
		_meshes[key] = builder._build(variant, in_road, in_edges, in_occupied)
	return _meshes[key]

func _build(in_variant: int, in_road: int, in_edges: int, in_occupied: bool) -> ArrayMesh:
	if not _mat:
		_mat = StandardMaterial3D.new()
		_mat.vertex_color_use_as_albedo = true
		_mat.metallic_specular = 0.12
		_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_rng.seed = in_variant + 701
	_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_surface.set_material(_mat)
	var center := Vector3(_rng.randf_range(-0.19, 0.19), 0, _rng.randf_range(-0.19, 0.19))
	for i: int in 4:
		var n := _flat(SIDES[i])
		var t := _flat(SIDES[(i + 1) % 4])
		_tri(center, (n - t) * 0.5, (n + t) * 0.5, _shade(GRASS, 0.038))
		if in_edges & (1 << i):
			_cliff(n, t)
	if in_road >= 0:
		_road(in_road)
	elif not in_occupied and in_variant % 3 != 0:
		_scatter()
	return _surface.commit()

func _flat(in_v: Vector2) -> Vector3:
	return Vector3(in_v.x, 0, in_v.y)

func _shade(in_color: Color, in_amount: float) -> Color:
	var scale := _rng.randf_range(1.0 - in_amount, 1.0 + in_amount)
	return Color(in_color.r * scale, in_color.g * scale, in_color.b * scale)

# Godot fronts are clockwise.
func _tri(in_a: Vector3, in_b: Vector3, in_c: Vector3, in_color: Color):
	var normal := (in_c - in_a).cross(in_b - in_a).normalized()
	_surface.set_color(in_color.srgb_to_linear())
	_surface.set_normal(normal)
	_surface.add_vertex(in_a)
	_surface.add_vertex(in_b)
	_surface.add_vertex(in_c)

func _quad(in_a: Vector3, in_b: Vector3, in_c: Vector3, in_d: Vector3, in_color: Color):
	_tri(in_a, in_b, in_c, in_color)
	_tri(in_a, in_c, in_d, in_color)

func _cliff(in_n: Vector3, in_t: Vector3):
	# Fixed end vertices seal neighboring segments, including at island corners.
	var top := (in_n - in_t) * 0.5
	var lip := top + Vector3.DOWN * 0.085
	var foot := top + Vector3.DOWN * 0.6
	for i: int in range(1, 5):
		var next := in_n * 0.5 + in_t * (i * 0.25 - 0.5)
		var bulge := _rng.randf_range(0.01, 0.075) if i < 4 else 0.0
		var next_lip := next + in_n * bulge + Vector3.DOWN * (0.085 + bulge * 0.6)
		var next_foot := next + in_n * bulge * 1.7 + Vector3.DOWN * 0.6
		_quad(top, lip, next_lip, next, _shade(Color("759645"), 0.07))
		_tri(lip, foot, next_foot, _shade(ROCK, 0.15))
		_tri(lip, next_foot, next_lip, _shade(ROCK, 0.1))
		top = next
		lip = next_lip
		foot = next_foot
	if _rng.randf() < 0.52:
		var base := in_n * 0.74 + in_t * _rng.randf_range(-0.23, 0.23)
		base.y = WATER_HEIGHT - 0.04
		_stone(base, _rng.randf_range(0.14, 0.25))
		_stone(base + in_t * 0.24 + in_n * 0.1, 0.11)

func _stone(in_base: Vector3, in_size: float):
	var peak := in_base + Vector3.UP * in_size + Vector3.RIGHT * in_size * 0.17
	for side: int in 4:
		var a := _flat(SIDES[side]) * in_size
		var b := _flat(SIDES[(side + 1) % 4]) * in_size
		_tri(peak, in_base + a, in_base + b, _shade(Color("b3aa96"), 0.14))

func _road(in_mask: int):
	var exits: Array[int] = []
	for i: int in 4:
		if in_mask & (1 << i):
			exits.append(i)
	var rim: Array[Vector2] = []
	if exits.is_empty():
		for i: int in 12:
			rim.append(Vector2.UP.rotated(TAU * i / 12.0) * PATH_HALF_WIDTH)
	for index: int in exits.size():
		var side := exits[index]
		var n := Vector2(SIDES[side])
		var t := Vector2(SIDES[(side + 1) % 4])
		var turn := posmod(exits[(index + 1) % exits.size()] - side, 4)
		rim.append(n * 0.5 - t * PATH_HALF_WIDTH)
		rim.append(n * 0.5 + t * PATH_HALF_WIDTH)
		# A bend uses concentric quarter circles. A single exit ends in a round cap.
		match turn:
			0:
				for j: int in 7:
					rim.append(t.rotated(PI * j / 6.0) * PATH_HALF_WIDTH)
			1, 3:
				var sign_turn := 1.0 if turn == 1 else -1.0
				var pivot := (n + t * sign_turn) * 0.5
				var radius := rim[-1] - pivot
				for j: int in range(1, 6):
					rim.append(pivot + radius.rotated(-sign_turn * PI * j / 12.0))
			2:
				for j: int in range(-1, 2):
					rim.append(n * (-j * 0.25) + t * (PATH_HALF_WIDTH + _rng.randf_range(-0.035, 0.035)))
	var height := Vector3.UP * 0.003
	for i: int in rim.size():
		var a := rim[i]
		var b := rim[(i + 1) % rim.size()]
		var inner_a := height + _flat(_shoulder(a))
		var inner_b := height + _flat(_shoulder(b))
		_tri(height, inner_a, inner_b, _shade(SAND, 0.028))
		if not is_equal_approx(a.distance_to(b), PATH_HALF_WIDTH * 2.0):
			_quad(inner_a, height + _flat(a), height + _flat(b), inner_b, _shade(Color("ca975e"), 0.05))
	for i: int in 3:
		var p := Vector3(_rng.randf_range(-0.15, 0.15), 0.005, _rng.randf_range(-0.14, 0.14))
		_tri(p, p + Vector3.RIGHT * 0.048, p + Vector3.BACK * 0.024, Color("d4a667"))

# Keep the two vertices of every exit on the shared boundary.
func _shoulder(in_point: Vector2) -> Vector2:
	if is_equal_approx(absf(in_point.x), 0.5):
		return Vector2(in_point.x, in_point.y * 0.9)
	if is_equal_approx(absf(in_point.y), 0.5):
		return Vector2(in_point.x * 0.9, in_point.y)
	return in_point * 0.9

func _scatter():
	var p := Vector3(_rng.randf_range(-0.34, 0.34), 0.0, _rng.randf_range(-0.34, 0.34))
	if _rng.randf() < 0.3:
		for i: int in 2:
			var r := 0.065 if i == 0 else 0.034
			_stone(p, r)
			p += Vector3(0.08, 0, 0.07)
		return
	for i: int in 4:
		var blade := Vector3.RIGHT.rotated(Vector3.UP, 1.7 * i)
		var across := blade.cross(Vector3.UP) * 0.023
		var base := p + blade * 0.027
		var tip := base + blade * 0.045 + Vector3.UP * _rng.randf_range(0.07, 0.16)
		_tri(base - across, tip, base + across, _shade(Color("b4ce56"), 0.14))
