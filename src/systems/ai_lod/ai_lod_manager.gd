extends Node

## Significance manager rating registered AILODComponent subjects by distance to nearest controlled body in same World3D [br]
## Controlled bodies cover every player pawn, so rating runs only on multiplayer server, offline play counts as server [br]
## Other peers keep subjects at FULL [br]
## Subjects in world without controlled body keep their tier, so observer gaps (respawn, vehicle swap, loading...) neither wake nor freeze world [br]
## Per world, FULL band subjects claim FULL up to MAX_FULL_SUBJECTS, awake ones (hit, target in sight...) first, then nearest [br]
## Remaining ones run REDUCED, pinned subjects stay FULL outside budget

const EVALUATION_INTERVAL: float = 0.25
## Most reducible subjects at FULL per World3D after each pass, awake first, then nearest
const MAX_FULL_SUBJECTS: int = 32

# Ordered sets, values unused
var _subjects: Dictionary[AILODComponent, bool] = { }
var _pending_ratings: Dictionary[AILODComponent, bool] = { }
var _rating_queued: bool = false
var _evaluation_timer: Timer


func _ready() -> void:
	_evaluation_timer = Timer.new()
	_evaluation_timer.wait_time = EVALUATION_INTERVAL
	_evaluation_timer.autostart = true
	_evaluation_timer.timeout.connect(evaluate)
	add_child(_evaluation_timer)


#region Registry
func register(subject: AILODComponent) -> void:
	assert(not _subjects.has(subject), "AILODManager: subject registered twice: " + subject.name)
	_subjects[subject] = true
	_pending_ratings[subject] = true
	# Deferred so spawner placement (chunk alignment...) settles before first rating
	if not _rating_queued:
		_rating_queued = true
		_rate_pending.call_deferred()


func unregister(subject: AILODComponent) -> void:
	_subjects.erase(subject)
	_pending_ratings.erase(subject)


func is_registered(subject: AILODComponent) -> bool:
	return _subjects.has(subject)


## Rates new subjects at once instead of letting them run FULL until next pass, FULL budget applies from next pass
func _rate_pending() -> void:
	_rating_queued = false
	var pending: Dictionary[AILODComponent, bool] = _pending_ratings
	_pending_ratings = { }
	if not multiplayer.is_server():
		return
	var observers: Dictionary[World3D, Array] = _collect_observer_segments()
	# Tier handlers may free or unregister other subjects mid loop
	for key: Variant in pending:
		if not is_instance_valid(key) or not _subjects.has(key):
			continue
		var subject: AILODComponent = key
		var distance_squared: float = _get_nearest_distance_squared(subject, observers)
		if is_finite(distance_squared):
			subject.apply_tier(subject.resolve_tier(distance_squared))
#endregion


#region Rating
## Rates every subject now, also called by timer
func evaluate() -> void:
	if not multiplayer.is_server():
		_release_all()
		return

	var observers: Dictionary[World3D, Array] = _collect_observer_segments()
	var rated: Array[AILODComponent] = []
	var rated_tiers: Array[AILODComponent.Tier] = []
	var candidates_by_world: Dictionary[World3D, Array] = { }
	var budget_distances: Dictionary[AILODComponent, float] = { }
	var rated_indices: Dictionary[AILODComponent, int] = { }

	# Resolving has no side effects, tiers apply only after FULL budget
	for subject: AILODComponent in _subjects:
		var distance_squared: float = _get_nearest_distance_squared(subject, observers)
		if not is_finite(distance_squared):
			continue
		var tier: AILODComponent.Tier = subject.resolve_tier(distance_squared)
		if tier == AILODComponent.Tier.FULL and subject.can_reduce():
			var world_candidates: Array = candidates_by_world.get_or_add(subject.get_tracked_world(), [])
			world_candidates.append(subject)
			budget_distances[subject] = subject.get_budget_distance(distance_squared)
			rated_indices[subject] = rated.size()
		rated.append(subject)
		rated_tiers.append(tier)

	for world_candidates: Array in candidates_by_world.values():
		if world_candidates.size() <= MAX_FULL_SUBJECTS:
			continue
		world_candidates.sort_custom(
			func(first: AILODComponent, second: AILODComponent) -> bool:
				if first.is_awake() != second.is_awake():
					return first.is_awake()
				return budget_distances[first] < budget_distances[second],
		)
		for index: int in range(MAX_FULL_SUBJECTS, world_candidates.size()):
			var candidate: AILODComponent = world_candidates[index]
			rated_tiers[rated_indices[candidate]] = AILODComponent.Tier.REDUCED

	# Tier handlers may free or unregister other subjects mid pass
	for index: int in rated.size():
		if is_instance_valid(rated[index]) and _subjects.has(rated[index]):
			var subject: AILODComponent = rated[index]
			subject.apply_tier(rated_tiers[index])


## Non-server peers never throttle, also undoes tiers rated before role change
func _release_all() -> void:
	for key: Variant in _subjects.duplicate():
		if is_instance_valid(key) and _subjects.has(key):
			var subject: AILODComponent = key
			subject.apply_tier(AILODComponent.Tier.FULL)


## INF when no observer shares subject's world
func _get_nearest_distance_squared(subject: AILODComponent, observers: Dictionary[World3D, Array]) -> float:
	var segments: Array = observers.get(subject.get_tracked_world(), [])
	var position: Vector3 = subject.get_tracked_position()
	var nearest_squared: float = INF
	for index: int in range(0, segments.size(), 2):
		var start: Vector3 = segments[index]
		var end: Vector3 = segments[index + 1]
		var closest: Vector3 = Geometry3D.get_closest_point_to_segment(position, start, end)
		nearest_squared = minf(nearest_squared, position.distance_squared_to(closest))
	return nearest_squared
#endregion


#region Observers
## Each observer is segment from its position to where its velocity takes it by next pass [br]
## Fast observers (vehicles...) wake subjects before crossing band edges between passes
func _collect_observer_segments() -> Dictionary[World3D, Array]:
	var segments_by_world: Dictionary[World3D, Array] = { }
	for node: Node in get_tree().get_nodes_in_group(Groups.CONTROLLED):
		if not (node is Node3D) or node.is_queued_for_deletion():
			continue
		var observer: Node3D = node
		# Arrays are shared by reference, appending updates stored segments
		var segments: Array = segments_by_world.get_or_add(observer.get_world_3d(), [])
		segments.append(observer.global_position)
		segments.append(observer.global_position + _get_observer_velocity(observer) * EVALUATION_INTERVAL)
	return segments_by_world


func _get_observer_velocity(observer: Node3D) -> Vector3:
	if observer is CharacterBody3D:
		var character: CharacterBody3D = observer
		return character.velocity
	if observer is RigidBody3D:
		var rigid_body: RigidBody3D = observer
		return rigid_body.linear_velocity
	return Vector3.ZERO
#endregion
