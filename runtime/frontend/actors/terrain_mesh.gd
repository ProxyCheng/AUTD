class_name TerrainMesh
extends RefCounted

# Each bit is an open side, in clockwise order on the XZ plane.
const SIDES: Array[Vector2i] = [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]
const VARIANTS: int = 64
const PATH_HALF_WIDTH: float = 0.29
const WATER_HEIGHT: float = -0.48
const GRASS: Color = Color("96b962")
const SAND: Color = Color("eac17e")
const ROCK: Color = Color("958475")

# Shared by terrain actors. Keys pack the variant and the shore flag and road exits.
static var _meshes: Dictionary[int, ArrayMesh] = {}
const WIND: ShaderMaterial = preload("res://runtime/frontend/actors/island_wind.tres")
var _flex: float = 0.0
var _surface: SurfaceTool = SurfaceTool.new()
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

static func tile(in_axis: Vector2i, in_road: int, in_edges: int, in_occupied: bool) -> ArrayMesh:
	var variant := posmod(hash(in_axis), VARIANTS)
	var key := variant | (int(in_edges != 0) << 6) | ((in_road + 1) << 7)
	if in_occupied and in_road < 0:
		key |= 1 << 12
	if not _meshes.has(key):
		var builder := TerrainMesh.new()
		_meshes[key] = builder._build(variant, in_road, in_edges, in_occupied)
	return _meshes[key]

func _begin():
	_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_surface.set_material(WIND)

func _build(in_variant: int, in_road: int, in_edges: int, in_occupied: bool) -> ArrayMesh:
	_rng.seed = in_variant + 701
	_begin()
	var center := Vector3(_rng.randf_range(-0.19, 0.19), 0, _rng.randf_range(-0.19, 0.19))
	for i: int in 4:
		var n := _flat(SIDES[i])
		var t := _flat(SIDES[(i + 1) % 4])
		_tri(center, (n - t) * 0.5, (n + t) * 0.5, _shade(GRASS, 0.038))
	if in_road >= 0:
		_road(in_road)
	elif not in_occupied and (in_edges != 0 or in_variant % 5 >= 2):
		_scatter(in_edges != 0)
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
	_surface.set_uv(Vector2(_flex, 0))
	_surface.add_vertex(in_a)
	_surface.add_vertex(in_b)
	_surface.add_vertex(in_c)

func _quad(in_a: Vector3, in_b: Vector3, in_c: Vector3, in_d: Vector3, in_color: Color):
	_tri(in_a, in_b, in_c, in_color)
	_tri(in_a, in_c, in_d, in_color)

# The perimeter belongs to the sea. Its profile must survive land actor recycling.
static func coast(in_size: Vector2i, in_foam: Material) -> ArrayMesh:
	return TerrainMesh.new()._build_coast(in_size, in_foam)

func _build_coast(in_size: Vector2i, in_foam: Material) -> ArrayMesh:
	_rng.seed = 5743
	_begin()
	var surf := SurfaceTool.new()
	surf.begin(Mesh.PRIMITIVE_TRIANGLES)
	surf.set_material(in_foam)
	var centers := PackedVector3Array()
	var normals := PackedVector3Array()
	var corner := Vector3(-0.5, 0, -0.5)
	# A fan turns the bank around each corner without cutting into an outer cell.
	for side: int in 4:
		var n := _flat(SIDES[side])
		var t := _flat(SIDES[(side + 1) % 4])
		var length := in_size.x if side % 2 == 0 else in_size.y
		for j: int in length * 3:
			centers.append(corner + t * (j / 3.0))
			normals.append(n)
		corner += t * length
		for j: int in 5:
			centers.append(corner)
			normals.append(n.rotated(Vector3.UP, -PI * j / 10.0))
	var count := centers.size()
	var profiles: Array[PackedVector3Array] = []
	for i: int in count:
		# Integer frequencies close the loop without a seam at the first corner.
		var phase := TAU * i / count
		var width := 0.86 + 0.32 * sin(phase * maxi(3, roundi(count / 18.0)) + 0.3)
		width += 0.21 * sin(phase * maxi(5, roundi(count / 11.0)) - 0.7) + _rng.randf_range(-0.08, 0.08)
		var bluff := smoothstep(-0.35, 0.55, sin(phase * maxi(3, roundi(count / 23.0)) + 2.0))
		var p := centers[i]
		var n := normals[i]
		var shelf := width * lerpf(0.32, 0.79, bluff)
		var lip := p + n * shelf + Vector3.DOWN * 0.04
		var water := p + n * width + Vector3.UP * WATER_HEIGHT
		profiles.append(PackedVector3Array([
			p, lip, lip + n * 0.045 + Vector3.DOWN * 0.095,
			p + n * lerpf(shelf, width, 0.74) + Vector3.DOWN * 0.37,
			water, water + n * 0.1 + Vector3.DOWN * 0.17
		]))
	for i: int in count:
		var next := (i + 1) % count
		var a := profiles[i]
		var b := profiles[next]
		var grass := _shade(Color("85ab52"), 0.06)
		if a[0] == b[0]:
			_tri(a[0], a[1], b[1], grass)
		else:
			_quad(a[0], a[1], b[1], b[0], grass)
		_quad(a[1], a[2], b[2], b[1], _shade(Color("668840"), 0.08))
		var beach := a[1].distance_to(a[0]) < 0.57 * (a[4] - a[0]).slide(Vector3.UP).length()
		var stone := Color("dfb980") if beach else Color("847664")
		_tri(a[2], a[3], b[3], _shade(stone, 0.12))
		_tri(a[2], b[3], b[2], _shade(stone, 0.09))
		_quad(a[3], a[4], b[4], b[3], _shade(Color("e9ca91") if beach else ROCK, 0.08))
		_quad(a[4], a[5], b[5], b[4], Color("746856"))
		_surf_strip(surf, a[4], b[4], normals[i], normals[next])
		_dress_bank(a, normals[i], beach)
	var mesh := _surface.commit()
	surf.commit(mesh)
	return mesh

func _surf_strip(in_surf: SurfaceTool, in_a: Vector3, in_b: Vector3, in_na: Vector3, in_nb: Vector3):
	for index: int in [0, 1, 2, 0, 2, 3]:
		var outer := index == 1 or index == 2
		var normal := in_na if index < 2 else in_nb
		var point := in_a if index < 2 else in_b
		in_surf.set_uv(Vector2(0, 1 if outer else 0))
		in_surf.set_normal(Vector3.UP)
		in_surf.add_vertex(point + Vector3.UP * 0.009 + normal * (0.42 if outer else 0.0))

func _dress_bank(in_profile: PackedVector3Array, in_n: Vector3, in_beach: bool):
	var shelf := in_profile[0].distance_to(in_profile[1])
	var p := in_profile[0].lerp(in_profile[1], 0.62)
	if shelf > 0.62 and _rng.randf() < 0.48:
		_pine(p, _rng.randf_range(0.72, 1.34))
	elif shelf > 0.28 and _rng.randf() < 0.34:
		_bush(p, _rng.randf_range(0.14, 0.26))
	elif _rng.randf() < 0.65:
		_tuft(p, 1.1)
	if _rng.randf() < (0.10 if in_beach else 0.36):
		var rock := in_profile[4] + in_n * _rng.randf_range(0.07, 0.35)
		rock.y -= 0.055
		var size := _rng.randf_range(0.13, 0.36)
		_mound(rock, size, size * 0.88, Color("898a81"))
		_mound(rock + in_n * size, size * 0.58, size * 0.55, Color("b6ab90"))

# Offset the top polygon to break up the silhouette of boulders and leafy clumps.
func _mound(in_p: Vector3, in_radius: float, in_height: float, in_color: Color):
	var turn := _rng.randf_range(0, TAU)
	var top := in_p + Vector3.UP * in_height + Vector3.RIGHT * in_radius * 0.14
	for i: int in 6:
		var a := Vector3.RIGHT.rotated(Vector3.UP, turn - TAU * i / 6.0) * in_radius
		var b := Vector3.RIGHT.rotated(Vector3.UP, turn - TAU * (i + 1) / 6.0) * in_radius
		var left := in_p.lerp(top, 0.62) + a * 0.79
		var right := in_p.lerp(top, 0.62) + b * 0.79
		_quad(left, in_p + a, in_p + b, right, _shade(in_color.darkened(0.09), 0.08))
		_tri(top, left, right, _shade(in_color, 0.09))

func _pine(in_p: Vector3, in_height: float):
	_mound(in_p + Vector3.DOWN * 0.04, 0.085, in_height * 0.55, Color("925334"))
	_flex = 0.035
	for tier: int in 3:
		var center := in_p + Vector3.UP * in_height * (0.23 + tier * 0.21)
		var tip := center + Vector3.UP * in_height * (0.45 - tier * 0.035)
		var radius := in_height * (0.31 - tier * 0.055)
		var color := Color("286a54").lerp(Color("6da749"), tier * 0.5)
		for i: int in 7:
			var a := Vector3.RIGHT.rotated(Vector3.UP, tier - TAU * i / 7.0) * radius
			var b := Vector3.RIGHT.rotated(Vector3.UP, tier - TAU * (i + 1) / 7.0) * radius
			_tri(tip, center + a, center + b, _shade(color, 0.1))
			_tri(center, center + b, center + a, color.darkened(0.3))
	_flex = 0.0

func _bush(in_p: Vector3, in_radius: float):
	var p := in_p - Vector3.UP * 0.018
	_mound(p, in_radius, in_radius * 1.18, Color("579944"))
	_mound(p + Vector3.RIGHT * in_radius * 0.85, in_radius * 0.65, in_radius * 0.75, Color("92bf40"))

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

func _scatter(in_border: bool):
	var p := Vector3(_rng.randf_range(-0.28, 0.22), 0.0, _rng.randf_range(-0.28, 0.28))
	var kind := _rng.randf()
	if kind < (0.36 if in_border else 0.10):
		_bush(p, _rng.randf_range(0.095, 0.155))
	elif kind < 0.37:
		_flowers(p)
	elif kind < 0.53:
		_mound(p, 0.086, 0.074, Color("b3aa96"))
		_mound(p + Vector3(0.085, 0, 0.06), 0.048, 0.04, Color("c3b9a2"))
	else:
		_tuft(p, 1.15)
	_tuft(p + Vector3(0.15, 0, -0.08), 0.72)
	if kind < 0.37 and p.length() > 0.14:
		_flowers(-p * 0.56)
	if in_border or kind < 0.3:
		_tuft(p + Vector3(-0.13, 0, 0.11), 0.84)

func _flowers(in_p: Vector3):
	_flex = 0.19
	var petal := Color("fff4cc") if _rng.randf() < 0.58 else Color("ffbe36")
	for i: int in _rng.randi_range(2, 4):
		var foot := in_p + Vector3.RIGHT.rotated(Vector3.UP, i * 2.4) * _rng.randf_range(0.058, 0.11)
		var bud := foot + Vector3.UP * _rng.randf_range(0.065, 0.145)
		_tri(foot - Vector3.RIGHT * 0.014, bud, foot + Vector3.RIGHT * 0.014, Color("548a33"))
		for j: int in 5:
			var a := Vector3.RIGHT.rotated(Vector3.UP, -TAU * j / 5.0)
			var b := Vector3.RIGHT.rotated(Vector3.UP, -TAU * (j + 1) / 5.0)
			_tri(bud, bud + a * 0.035, bud + (a + b) * 0.026 + Vector3.UP * 0.016, petal)
			_tri(bud, bud + (a + b) * 0.026 + Vector3.UP * 0.016, bud + b * 0.035, petal)
		_tri(bud + Vector3(-0.016, 0.009, -0.01), bud + Vector3(0.016, 0.009, -0.01),
			bud + Vector3(0, 0.009, 0.018), Color("f18829"))
	_flex = 0.0

func _tuft(in_p: Vector3, in_scale: float):
	_flex = 0.27
	for i: int in 5:
		var blade := Vector3.RIGHT.rotated(Vector3.UP, 1.7 * i)
		var across := blade.cross(Vector3.UP) * 0.03 * in_scale
		var base := in_p + blade * 0.023 * in_scale
		var tip := base + (blade * 0.061 + Vector3.UP * _rng.randf_range(0.07, 0.17)) * in_scale
		_tri(base - across, tip, base + across, _shade(Color("699931") if i % 2 else Color("bbd551"), 0.1))
	_flex = 0.0
