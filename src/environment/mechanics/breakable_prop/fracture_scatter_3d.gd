class_name FractureScatter3D
extends Node3D

## Animates baked fragments using a short burst around their combined center of mass


class Fragment:
	var visual: MeshInstance3D
	var origin: Vector3
	var bounds: AABB
	var points: PackedVector3Array
	var velocity: Vector3
	var angular_velocity: Vector3
	var landed: bool = false
	var landing_pose: Transform3D


const DURATION: float = 1.8
const SHRINK_DURATION: float = 0.16
const GRAVITY: float = 9.8
const WORLD_MASK: int = 1

@export var center_of_mass: Vector3

var _fragments: Array[Fragment] = []
var _local_up: Vector3
var _floor_y: float = -INF


func _ready() -> void:
	var burst_transform: Transform3D = global_transform
	top_level = true
	global_transform = burst_transform
	var inverse_basis: Basis = burst_transform.basis.inverse()
	_local_up = inverse_basis * Vector3.UP
	var random: RandomNumberGenerator = RandomNumberGenerator.new()
	for child: Node in get_children():
		var visual: MeshInstance3D = child
		var fragment: Fragment = Fragment.new()
		fragment.visual = visual
		fragment.origin = visual.position
		fragment.bounds = visual.get_aabb()
		var offset: Vector3 = burst_transform.basis * (visual.position - center_of_mass)
		var jitter: Vector3 = Vector3(random.randf_range(-0.45, 0.45), 0.0, random.randf_range(-0.45, 0.45))
		var direction: Vector3 = (offset.slide(Vector3.UP).normalized() + jitter).normalized()
		fragment.velocity = inverse_basis * (direction * random.randf_range(0.55, 1.35))
		fragment.angular_velocity = Vector3(random.randf_range(-4.0, 4.0), random.randf_range(-3.0, 3.0), random.randf_range(-4.0, 4.0))
		_fragments.append(fragment)


func _physics_process(_delta: float) -> void:
	set_physics_process(false)
	var source_position: Vector3 = to_global(center_of_mass)
	var fall_distance: float = 0.5 * GRAVITY * DURATION * DURATION
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		source_position,
		source_position + Vector3.DOWN * fall_distance,
		WORLD_MASK,
	)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty():
		var floor_position: Vector3 = hit[&"position"]
		_floor_y = floor_position.y

	var scatter: Tween = create_tween()
	scatter.tween_method(_move_fragments, 0.0, DURATION, DURATION)
	scatter.finished.connect(queue_free)


func _move_fragments(time: float) -> void:
	var scale_factor: float = clampf((DURATION - time) / SHRINK_DURATION, 0.0, 1.0)
	for fragment: Fragment in _fragments:
		var pose: Transform3D = _get_fragment_pose(fragment, time)
		if fragment.landed:
			var height_above_floor: float = to_global(pose.origin).y - _floor_y
			pose.origin -= _local_up * height_above_floor * (1.0 - scale_factor)
		pose.basis = pose.basis.scaled(Vector3.ONE * scale_factor)
		fragment.visual.transform = pose


func _get_fragment_pose(fragment: Fragment, time: float) -> Transform3D:
	if fragment.landed:
		return fragment.landing_pose
	var orientation: Basis = Basis.from_euler(fragment.angular_velocity * time)
	var position_at_time: Vector3 = fragment.origin + fragment.velocity * time - _local_up * (0.5 * GRAVITY * time * time)
	var pose: Transform3D = Transform3D(orientation, position_at_time)
	var world_pose: Transform3D = global_transform * pose
	var world_bounds: AABB = world_pose * fragment.bounds
	if world_bounds.position.y <= _floor_y:
		var bottom_y: float = _get_mesh_bottom_y(fragment, world_pose)
		if bottom_y <= _floor_y:
			pose.origin += _local_up * (_floor_y - bottom_y)
			fragment.landed = true
			fragment.landing_pose = pose
	return pose


func _get_mesh_bottom_y(fragment: Fragment, world_pose: Transform3D) -> float:
	if fragment.points.is_empty():
		fragment.points = fragment.visual.mesh.get_faces()
	var up_in_fragment: Vector3 = world_pose.basis.transposed() * Vector3.UP
	var lowest_point: float = INF
	for point: Vector3 in fragment.points:
		lowest_point = minf(lowest_point, point.dot(up_in_fragment))
	return world_pose.origin.y + lowest_point
