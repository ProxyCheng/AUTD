class_name ActorPick
extends RefCounted

# Godot caches the triangle mesh on each Mesh resource. Resolve the current
# transform per part at click time so animated limbs and barrels follow the art.
static func surface_distance(in_origin: Vector3, in_direction: Vector3, in_model: Node3D) -> float:
	if not is_instance_valid(in_model) or not in_model.is_visible_in_tree():
		return INF
	var nearest := INF
	var parts := in_model.find_children("*", "MeshInstance3D", true, false)
	if in_model is MeshInstance3D:
		parts.append(in_model)
	for part: MeshInstance3D in parts:
		if not part.is_visible_in_tree() or not part.mesh:
			continue
		var pose := part.global_transform
		if not Trs.is_pose_valid(pose):
			continue
		var inverse := pose.affine_inverse()
		var origin := inverse * in_origin
		var direction := (inverse.basis * in_direction).normalized()
		if part.get_aabb().intersects_ray(origin, direction) == null:
			continue
		var triangles := part.mesh.generate_triangle_mesh()
		if not triangles:
			continue
		var hit := triangles.intersect_ray(origin, direction) # Intersection fields in mesh space.
		if not hit.is_empty():
			var point: Vector3 = hit.position
			nearest = minf(nearest, in_origin.distance_to(pose * point))
	return nearest

# Keep a forgiving fallback for tiny units only after all visible surfaces miss.
const PICK_MARGIN: float = 0.12

static func near_distance(in_origin: Vector3, in_direction: Vector3, in_box: AABB, in_pose: Transform3D) -> float:
	if in_box.size == Vector3.ZERO:
		return INF
	var inverse := in_pose.affine_inverse()
	var hit: Variant = in_box.grow(PICK_MARGIN).intersects_ray(inverse * in_origin, inverse.basis * in_direction)
	if hit is Vector3:
		return in_origin.distance_to(in_pose * hit)
	return INF
