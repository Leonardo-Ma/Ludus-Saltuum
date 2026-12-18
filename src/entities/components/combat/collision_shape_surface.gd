@abstract
class_name CollisionShapeSurface
extends RefCounted

## Closest surface points on collision shapes, since area overlap signals carry no contact point [br]
## Dispatches on shape type because built-in Shape3D classes cannot be given their own method

## Local side for points on round shape axis or center, where radial direction is undefined
const AXIS_FALLBACK_DIRECTION: Vector3 = Vector3.FORWARD


## World-space point on [param shape_node] surface nearest outside [param world_point] [br]
## Inside points move onto surface too: round shapes radially from their axis or center (cylinder ignoring nearer caps), boxes to nearest face
static func get_closest_point(shape_node: CollisionShape3D, world_point: Vector3) -> Vector3:
	var local_point: Vector3 = shape_node.global_transform.affine_inverse() * world_point
	var shape: Shape3D = shape_node.shape
	var surface_point: Vector3 = Vector3.ZERO
	if shape is SphereShape3D:
		surface_point = _get_sphere_point(local_point, shape)
	elif shape is CylinderShape3D:
		surface_point = _get_cylinder_point(local_point, shape)
	elif shape is CapsuleShape3D:
		surface_point = _get_capsule_point(local_point, shape)
	elif shape is BoxShape3D:
		surface_point = _get_box_point(local_point, shape)
	else:
		assert(false, "Unsupported shape for closest point in " + shape_node.name)
	return shape_node.global_transform * surface_point


static func _get_sphere_point(local_point: Vector3, sphere: SphereShape3D) -> Vector3:
	return _get_side_direction(local_point) * sphere.radius


static func _get_cylinder_point(local_point: Vector3, cylinder: CylinderShape3D) -> Vector3:
	var half_height: float = cylinder.height * 0.5
	var radial: Vector3 = Vector3(local_point.x, 0.0, local_point.z)
	# Strict, so points already on surface stay put
	if radial.length() < cylinder.radius and absf(local_point.y) < half_height:
		radial = _get_side_direction(radial) * cylinder.radius
	else:
		# Clamping outside points into solid cylinder lands them on its surface, caps included
		radial = radial.limit_length(cylinder.radius)
	return Vector3(radial.x, clampf(local_point.y, -half_height, half_height), radial.z)


static func _get_capsule_point(local_point: Vector3, capsule: CapsuleShape3D) -> Vector3:
	# Capsule height includes both hemispheres
	var half_segment: float = maxf(capsule.height * 0.5 - capsule.radius, 0.0)
	var axis_point: Vector3 = Vector3(0.0, clampf(local_point.y, -half_segment, half_segment), 0.0)
	return axis_point + _get_side_direction(local_point - axis_point) * capsule.radius


static func _get_box_point(local_point: Vector3, box: BoxShape3D) -> Vector3:
	var half_size: Vector3 = box.size * 0.5
	var surface_point: Vector3 = local_point.clamp(-half_size, half_size)
	if surface_point != local_point:
		return surface_point
	var face_axis: int = (half_size - local_point.abs()).min_axis_index()
	surface_point[face_axis] = half_size[face_axis] if local_point[face_axis] >= 0.0 else -half_size[face_axis]
	return surface_point


static func _get_side_direction(axis_offset: Vector3) -> Vector3:
	return AXIS_FALLBACK_DIRECTION if axis_offset.is_zero_approx() else axis_offset.normalized()
