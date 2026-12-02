class_name FleeFromEnemy
extends GoapAction

## Maintains retreat until clear of known threats

const SEARCH_RADIUS: float = 15.0
const GRID_STEPS_PER_SIDE: int = 2

var _routed_threat_positions: PackedVector3Array


func get_custom_class_name() -> String:
	return "FleeFromEnemy"


func is_valid(_blackboard: Dictionary) -> bool:
	return _blackboard[GoapKeys.NEEDS_TO_FLEE] == true


func get_cost(_blackboard: Dictionary) -> int:
	return 1


func get_preconditions() -> Dictionary:
	return { GoapKeys.NEEDS_TO_FLEE: true }


func get_effects() -> Dictionary:
	return { GoapKeys.NEEDS_TO_FLEE: false }


# TODO Define actor to use run speed
# This needs to be changed with navigation agent 3d: _on_navigation_agent_3d_velocity_computed
func perform(_actor: Node, _delta: float, _blackboard: Dictionary) -> bool:
	var entity: NPCEntity = _actor
	assert(entity, "FleeFromEnemy: actor is not NPCEntity: " + str(_actor))
	var controller: NPCMovementController = entity.npc_movement_controller
	var threat_positions: PackedVector3Array = _blackboard[GoapKeys.FLEE_THREAT_POSITIONS]
	assert(not threat_positions.is_empty(), "FleeFromEnemy: missing threat positions in " + name)

	# Recalculate flee direction when threats move or current route ends
	if controller.has_route():
		if _routed_threat_positions.is_empty() or controller.is_navigation_finished():
			controller.stop()
		elif threat_positions == _routed_threat_positions:
			return false
	if not _request_escape_route(entity, controller, threat_positions):
		return true

	_routed_threat_positions = threat_positions
	return false


func exit(_actor: Node) -> void:
	var entity: NPCEntity = _actor
	entity.npc_movement_controller.stop()
	_routed_threat_positions = PackedVector3Array()


#region Destination Selection
func _request_escape_route(entity: NPCEntity, controller: NPCMovementController, threat_positions: PackedVector3Array) -> bool:
	var navigation: NavigationAgent3D = entity.get_node(^"%NavigationAgent3D")
	var map: RID = navigation.get_navigation_map()
	if not map.is_valid() or NavigationServer3D.map_get_iteration_id(map) == 0:
		return false

	var origin: Vector3 = entity.global_position
	var start: Vector2 = Vector2(origin.x, origin.z)
	var threats: PackedVector2Array
	var away: Vector2
	var start_separation: float = INF
	for position: Vector3 in threat_positions:
		var threat: Vector2 = Vector2(position.x, position.z)
		threats.append(threat)
		var separation: float = start.distance_squared_to(threat)
		if separation < start_separation:
			start_separation = separation
			away = start - threat

	var direct_target: Vector3 = origin + Vector3(away.x, 0.0, away.y).normalized() * SEARCH_RADIUS
	var direct_endpoint: Vector3 = _get_escape_endpoint(navigation, origin, direct_target, threats, start_separation)
	if direct_endpoint.is_finite() and controller.request_target(direct_endpoint, false):
		return true

	var candidates: Dictionary[Vector3, float]
	var spacing: float = SEARCH_RADIUS / GRID_STEPS_PER_SIDE
	for x: int in range(-GRID_STEPS_PER_SIDE, GRID_STEPS_PER_SIDE + 1):
		for z: int in range(-GRID_STEPS_PER_SIDE, GRID_STEPS_PER_SIDE + 1):
			var offset: Vector3 = Vector3(x, 0.0, z) * spacing
			if offset == Vector3.ZERO or offset.length_squared() > SEARCH_RADIUS * SEARCH_RADIUS:
				continue
			var endpoint: Vector3 = _get_escape_endpoint(navigation, origin, origin + offset, threats, start_separation)
			if endpoint.is_finite() and endpoint != direct_endpoint:
				candidates[endpoint] = _nearest_threat_distance_squared(Vector2(endpoint.x, endpoint.z), threats)

	var ranked_endpoints: Array[Vector3] = candidates.keys()
	ranked_endpoints.sort_custom(
		func(a: Vector3, b: Vector3) -> bool:
			return candidates[a] > candidates[b],
	)
	for endpoint: Vector3 in ranked_endpoints:
		if controller.request_target(endpoint, false):
			return true
	return false


func _get_escape_endpoint(
	navigation: NavigationAgent3D,
	origin: Vector3,
	target: Vector3,
	threats: PackedVector2Array,
	start_separation: float,
) -> Vector3:
	var path: PackedVector3Array = NavigationServer3D.map_get_path(
		navigation.get_navigation_map(),
		origin,
		target,
		true,
		navigation.navigation_layers,
	)
	if path.is_empty():
		return Vector3.INF

	var start: Vector2 = Vector2(origin.x, origin.z)
	var endpoint: Vector3 = path[-1]
	var end: Vector2 = Vector2(endpoint.x, endpoint.z)
	if start.distance_to(end) <= navigation.target_desired_distance or _nearest_threat_distance_squared(end, threats) <= start_separation:
		return Vector3.INF

	for index: int in range(1, path.size()):
		var segment_start: Vector2 = Vector2(path[index - 1].x, path[index - 1].z)
		var segment_end: Vector2 = Vector2(path[index].x, path[index].z)
		for threat: Vector2 in threats:
			var clearance: float = minf(navigation.radius, start.distance_to(threat))
			var closest: Vector2 = Geometry2D.get_closest_point_to_segment(threat, segment_start, segment_end)
			if closest.distance_to(threat) < clearance:
				return Vector3.INF
	return endpoint


func _nearest_threat_distance_squared(point: Vector2, threats: PackedVector2Array) -> float:
	var separation: float = INF
	for threat: Vector2 in threats:
		separation = minf(separation, point.distance_squared_to(threat))
	return separation
#endregion
