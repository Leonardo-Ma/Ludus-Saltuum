class_name NPCMovementController
extends MovementComponent

## NOTE GOAP starts movement by requesting a route and cancels it with stop()
## Routes are checked against world collision before moving, blocked routes get a detour waypoint

const DETOUR_DIRECTIONS: int = 8
## Move direction dot wall normal at or below this counts as head-on
const HEAD_ON_DOT: float = -0.5
const MAX_SKIPPED_CHARACTERS: int = 4

const REACH_HORIZONTAL_TOLERANCE: float = 1.5
const REACH_VERTICAL_TOLERANCE: float = 4.0

@export_category("Pathfinding")
## Layers treated as route obstacles (World, World Object)
@export_flags_3d_physics var obstacle_mask: int = 9
## Height above route where obstacle rays are cast
@export_range(0.1, 2.0, 0.05, "suffix:m") var path_check_height: float = 0.5
## Distance from entity to detour candidates
@export_range(1.0, 20.0, 0.5, "suffix:m") var detour_distance: float = 4.0

var _final_target: Vector3 = Vector3.ZERO
var _desired_direction: Vector3 = Vector3.ZERO
var _facing_target: Vector3 = Vector3.INF
var _safe_horizontal_velocity: Vector3 = Vector3.ZERO
var _has_route: bool = false
var _allow_detour: bool = false
var _route_needs_refresh: bool = false
var _detour_active: bool = false
var _blocked: bool = false
var _requires_body_clearance: bool = false
var _obstacle_ray_result: PhysicsIntersectRayResult3D = PhysicsIntersectRayResult3D.new()
var _body_overlap_result: PhysicsIntersectShapeResult3D = PhysicsIntersectShapeResult3D.new()
var _body_motion_result: PhysicsCastMotionResult3D = PhysicsCastMotionResult3D.new()

@onready var _navigation_agent: NavigationAgent3D = %NavigationAgent3D
@onready var _character_owner: NPCEntity = owner


func _child_ready() -> void:
	assert(_navigation_agent, "NavigationAgent3D is missing in " + owner.name)
	assert(_character_owner, "NPCMovementController owner must be an NPCEntity in " + owner.name)

	_body_overlap_result.max_intersections = 1
	_navigation_agent.velocity_computed.connect(_on_navigation_agent_3d_velocity_computed)
	_navigation_agent.target_reached.connect(_on_navigation_agent_3d_target_reached)
	_navigation_agent.navigation_finished.connect(_on_navigation_agent_3d_navigation_finished)
	# Avoidance clamps to max_speed, so it follows effective speed including statuses
	_navigation_agent.max_speed = get_speed()
	stats.stat_changed.connect(_on_stat_changed)


#region Locomotion
func _move(_delta: float) -> void:
	if has_knockback():
		_route_needs_refresh = _has_route
	if not _can_follow_route():
		_stop_velocity()
		return

	if not _is_on_navigation_mesh():
		_stop_velocity()
		return

	if _route_needs_refresh:
		_route_needs_refresh = false
		if not _plan_route(_final_target, _allow_detour, false):
			return

	if _detour_active and _navigation_agent.is_navigation_finished() and not _plan_route(_final_target, true, false):
		return

	var next_location: Vector3 = _navigation_agent.get_next_path_position()
	if _navigation_agent.is_navigation_finished():
		return

	var direction: Vector3 = next_location - _character_owner.global_position
	direction.y = 0.0
	_desired_direction = direction.normalized()

	if _navigation_agent.avoidance_enabled:
		_navigation_agent.set_velocity(_desired_direction * get_speed())
	var speed_factor: float = _get_speed_factor()
	movement_direction_changed.emit(Vector2(0, 1) * speed_factor, speed_factor)


## Share of get_speed() body really moved at in last step, lowered by avoidance and collisions, external push excluded
func _get_speed_factor() -> float:
	var speed: float = get_speed()
	if is_zero_approx(speed):
		return 0.0
	return minf(Vector2(_character_owner.velocity.x, _character_owner.velocity.z).length() / speed, 1.0)


## Direction of current route segment, before avoidance
func get_desired_direction() -> Vector3:
	return _desired_direction


func get_horizontal_velocity() -> Vector3:
	if _navigation_agent.avoidance_enabled:
		return _safe_horizontal_velocity
	return _desired_direction * get_speed()


## Vertical speed to apply before the body slides
func get_vertical_velocity(delta: float) -> float:
	var vertical_velocity: float = _character_owner.velocity.y
	if not _character_owner.is_on_floor():
		vertical_velocity += _character_owner.get_gravity().y * gravity_multiplier * delta
	return vertical_velocity
#endregion


#region Route requests and status
## Replans around an obstacle reported by the body after sliding
func handle_route_obstruction() -> void:
	if _has_route:
		_plan_route(_final_target, true, true)


## Starts movement along a validated route to [param target], false if no route exists [br]
## With [param allow_detour] a blocked route is replaced by a waypoint route around the obstacle
func request_target(target: Vector3, allow_detour: bool) -> bool:
	if _requires_body_clearance:
		stop()
	if _detour_active:
		_final_target = target
		return true
	if _has_route and target.is_equal_approx(_final_target):
		return true
	return _plan_route(target, allow_detour, false)


## Request route with clearance for NPC body, including other characters
func request_clear_target(target: Vector3) -> bool:
	_requires_body_clearance = true
	return _plan_route(target, true, false)


## Request a reachable waypoint within radius of center
func request_nearby_target(center: Vector3, radius: float) -> bool:
	var map: RID = _navigation_agent.get_navigation_map()
	if radius <= 0.0 or not map.is_valid() or NavigationServer3D.map_get_iteration_id(map) == 0:
		return false
	var start_angle: float = randf() * TAU
	for step: int in DETOUR_DIRECTIONS:
		var angle: float = start_angle + TAU * step / DETOUR_DIRECTIONS
		var offset: Vector3 = Vector3(cos(angle), 0.0, sin(angle)) * randf_range(radius * 0.5, radius)
		var point: Vector3 = NavigationServer3D.map_get_closest_point(map, center + offset)
		if center.distance_to(point) > radius + _character_owner.safe_margin:
			continue
		if _character_owner.global_position.distance_to(point) <= _navigation_agent.target_desired_distance:
			continue
		_requires_body_clearance = true
		if _plan_route(point, false, false):
			return true
	return false


## True when last route request or movement found no way through
func is_blocked() -> bool:
	return _blocked


func has_route() -> bool:
	return _has_route


func is_navigation_finished() -> bool:
	return _has_route and not _detour_active and not _route_needs_refresh and not has_knockback() and _navigation_agent.is_navigation_finished()


func is_target_reached() -> bool:
	return not _route_needs_refresh and not has_knockback() and _navigation_agent.is_target_reached()


func is_target_reachable() -> bool:
	return _navigation_agent.is_target_reachable()


## False when target has no navmesh route or detour from current position, true while navmesh is not ready
func can_reach(target: Vector3) -> bool:
	var map: RID = _navigation_agent.get_navigation_map()
	if not map.is_valid() or NavigationServer3D.map_get_iteration_id(map) == 0:
		return true

	var origin: Vector3 = _character_owner.global_position
	var path: PackedVector3Array = NavigationServer3D.map_get_path(map, origin, target, true, _navigation_agent.navigation_layers)
	if path.is_empty():
		return false

	var path_end: Vector3 = path[path.size() - 1]
	var horizontal_gap: float = Vector2(path_end.x, path_end.z).distance_to(Vector2(target.x, target.z))
	if horizontal_gap > REACH_HORIZONTAL_TOLERANCE or absf(path_end.y - target.y) > REACH_VERTICAL_TOLERANCE:
		return false

	return _has_clear_segments(_character_owner.get_world_3d().direct_space_state, path) or _find_detour(target).is_finite()
#endregion


#region Facing
## Yaw target applied every physics frame while no route moves body, cleared by stop(), clear_facing() and new routes [br]
## Keeps turning smooth when GOAP ticks at reduced rate
func face_toward(target: Vector3) -> void:
	assert(target.is_finite(), "NPCMovementController: non-finite facing target in " + owner.name)
	_facing_target = target


## Drops facing target, route and velocity stay untouched
func clear_facing() -> void:
	_facing_target = Vector3.INF


## Route direction while moving, otherwise direction to facing target, zero when neither exists
func get_facing_direction() -> Vector3:
	if not _desired_direction.is_zero_approx() or not _facing_target.is_finite():
		return _desired_direction
	return _facing_target - _character_owner.global_position
#endregion


#region Route planning and clearance
func stop() -> void:
	_facing_target = Vector3.INF
	_requires_body_clearance = false
	_has_route = false
	_route_needs_refresh = false
	_detour_active = false
	_stop_velocity()


func _plan_route(target: Vector3, allow_detour: bool, force_detour: bool) -> bool:
	var origin: Vector3 = _character_owner.global_position
	var waypoint: Vector3 = target
	_facing_target = Vector3.INF
	_final_target = target
	_allow_detour = allow_detour
	_detour_active = false

	if force_detour or not _is_path_clear(origin, target, _requires_body_clearance):
		waypoint = _find_detour(target, _requires_body_clearance) if allow_detour else Vector3.INF
		_detour_active = waypoint.is_finite()

	_has_route = waypoint.is_finite()
	_blocked = not _has_route
	if _has_route:
		_navigation_agent.target_position = waypoint
	else:
		_stop_velocity()
	return _has_route


func _find_detour(target: Vector3, check_body_clearance: bool = false) -> Vector3:
	var map: RID = _navigation_agent.get_navigation_map()
	if not map.is_valid() or NavigationServer3D.map_get_iteration_id(map) == 0:
		return Vector3.INF
	var origin: Vector3 = _character_owner.global_position
	var best: Vector3 = Vector3.INF
	var best_length: float = INF

	for step: int in DETOUR_DIRECTIONS:
		var angle: float = TAU * step / DETOUR_DIRECTIONS
		var candidate: Vector3 = NavigationServer3D.map_get_closest_point(map, origin + Vector3(cos(angle), 0.0, sin(angle)) * detour_distance)
		var length: float = origin.distance_to(candidate) + candidate.distance_to(target)
		if (
			length < best_length and _is_path_clear(origin, candidate, check_body_clearance)
			and _is_path_clear(candidate, target, check_body_clearance)
		):
			best = candidate
			best_length = length

	return best


## Check navmesh route against world obstacles with optional body clearance
func _is_path_clear(from: Vector3, to: Vector3, check_body_clearance: bool = false) -> bool:
	var map: RID = _navigation_agent.get_navigation_map()
	if not map.is_valid() or NavigationServer3D.map_get_iteration_id(map) == 0:
		return false

	var path: PackedVector3Array = NavigationServer3D.map_get_path(map, from, to, true, _navigation_agent.navigation_layers)
	if path.is_empty():
		return false

	var space: PhysicsDirectSpaceState3D = _character_owner.get_world_3d().direct_space_state
	if check_body_clearance:
		if path[-1].distance_to(to) > _navigation_agent.target_desired_distance:
			return false
		return _has_body_clearance(space, path)
	return _has_clear_segments(space, path)


func _has_clear_segments(space: PhysicsDirectSpaceState3D, path: PackedVector3Array) -> bool:
	var lift: Vector3 = Vector3.UP * path_check_height
	for index: int in range(1, path.size()):
		if not _is_segment_clear(space, path[index - 1] + lift, path[index] + lift):
			return false

	return true


func _has_body_clearance(space: PhysicsDirectSpaceState3D, path: PackedVector3Array) -> bool:
	var collider: CollisionShape3D = _character_owner.collision_shape
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = collider.shape
	query.collision_mask = _character_owner.collision_mask | obstacle_mask
	query.exclude = [_character_owner.get_rid()]
	var offset: Vector3 = collider.global_position - _character_owner.global_position + Vector3.UP * (
		_character_owner.safe_margin + _get_route_height_offset()
	)
	for index: int in path.size():
		query.transform = Transform3D(collider.global_basis, path[index] + offset)
		query.motion = Vector3.ZERO
		if space.intersect_shape_into(query, _body_overlap_result):
			return false
		if index + 1 < path.size():
			query.motion = path[index + 1] - path[index]
			if space.cast_motion_into(query, _body_motion_result):
				return false
	return true


func _get_route_height_offset() -> float:
	return 0.0


## Ray re-cast past character bodies, so a wall behind a character still blocks
func _is_segment_clear(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> bool:
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, to, obstacle_mask)
	var excluded: Array[RID] = [_character_owner.get_rid()]

	for _attempt: int in MAX_SKIPPED_CHARACTERS + 1:
		query.exclude = excluded
		if not space.intersect_ray_into(query, _obstacle_ray_result):
			return true
		# TODO Double check this cast
		var character: CharacterBody3D = _obstacle_ray_result.collider as CharacterBody3D
		if character == null:
			return false
		excluded.append(character.get_rid())

	return false


## Routes requiring body clearance may detour around blocking characters after local avoidance
func is_route_obstructed_by(normal: Vector3, character: bool = false) -> bool:
	if character and not _requires_body_clearance:
		return false
	var wall_normal: Vector3 = Vector3(normal.x, 0.0, normal.z)
	return not wall_normal.is_zero_approx() and _desired_direction.dot(wall_normal.normalized()) <= HEAD_ON_DOT
#endregion


#region Navigation updates
func _stop_velocity() -> void:
	var had_movement: bool = not _desired_direction.is_zero_approx() or not _safe_horizontal_velocity.is_zero_approx()
	_desired_direction = Vector3.ZERO
	_safe_horizontal_velocity = Vector3.ZERO
	if had_movement:
		if _navigation_agent.avoidance_enabled:
			_navigation_agent.set_velocity(Vector3.ZERO)
		movement_direction_changed.emit(Vector2.ZERO, 0.0)


func _can_follow_route() -> bool:
	return _has_route and movement_enabled and _disable_timer <= 0.0 and not has_knockback()


# TODO Change speed to use a variable that is defined by goap action instead (both referencing movement resource instead)
func _on_navigation_agent_3d_velocity_computed(safe_velocity: Vector3) -> void:
	if not _can_follow_route() or _desired_direction.is_zero_approx():
		return

	_safe_horizontal_velocity = Vector3(safe_velocity.x, 0.0, safe_velocity.z)


func _on_navigation_agent_3d_target_reached() -> void:
	_stop_velocity()


func _on_navigation_agent_3d_navigation_finished() -> void:
	_stop_velocity()


func _on_stat_changed(stat: StatModifier.Stat) -> void:
	if stat == StatModifier.Stat.MOVE_SPEED:
		_navigation_agent.max_speed = get_speed()


func _is_on_navigation_mesh() -> bool:
	var map: RID = _navigation_agent.get_navigation_map()

	if not map.is_valid() or NavigationServer3D.map_get_iteration_id(map) == 0:
		return false

	var closest_point: Vector3 = NavigationServer3D.map_get_closest_point(map, _character_owner.global_position)
	var horizontal_distance: float = Vector2(_character_owner.global_position.x, _character_owner.global_position.z).distance_to(
		Vector2(closest_point.x, closest_point.z)
	)
	var vertical_distance: float = absf(_character_owner.global_position.y - closest_point.y)

	return horizontal_distance < 10.0 and vertical_distance < 10.0
#endregion
