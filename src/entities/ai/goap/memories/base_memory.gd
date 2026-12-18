# TODO Consider transforming into a resource
# TODO This is quite outdated and long gone, need rename and double check. This is the template?
class_name BaseMemory
extends GoapMemory

## Tracks combat, investigation and retreat state for GOAP

const HEALTH_LOW_THRESHOLD: float = 0.3
const NEARBY_RANGE: float = 15.0
const FLEE_SAFE_DISTANCE: float = 30.0

var _search_target: KnownEntityData
var _search_position: Vector3
var _flee_threats: Dictionary[int, Vector3]


func init(actor: Node) -> void:
	_actor = actor
	var entity: NPCEntity = _actor
	assert(entity != null, "BaseMemory: actor must be NPCEntity in " + name)
	entity.health.damaged.connect(
		func(_attack: Attack) -> void:
			force_refresh_blackboard(),
	)
	entity.health.revived.connect(_clear_flee_state)

	_blackboard = {
		GoapKeys.Fact.POSITION: _actor.position,
		GoapKeys.Fact.ENEMY_ALIVE: false,
		GoapKeys.Fact.ENEMY_NEARBY: false,
		GoapKeys.Fact.ENEMY_IN_MELEE_RANGE: false,
		GoapKeys.Fact.ENEMY_IN_RANGED_RANGE: false,
		GoapKeys.Fact.ENEMY_POSITION: Vector3(),
		GoapKeys.Fact.IN_COMBAT: false,
		GoapKeys.Fact.LOW_HEALTH: false,
		GoapKeys.Fact.NEEDS_TO_FLEE: false,
		GoapKeys.Fact.FLEE_THREAT_POSITIONS: PackedVector3Array(),
		GoapKeys.Fact.IS_WANDERING: false,
		GoapKeys.Fact.ENEMY_REACHABLE: true,
		GoapKeys.Fact.HAS_INVESTIGATION_POINT: false,
		GoapKeys.Fact.INVESTIGATION_POSITION: Vector3(),
		GoapKeys.Fact.IS_INVESTIGATING: false,
	}


func _get_health_percentage() -> float:
	var health: HealthComponent = (_actor as NPCEntity).health
	if health == null or health.max_health <= 0:
		return 1.0

	return float(health.current_health) / health.max_health


func _is_low_health() -> bool:
	return _get_health_percentage() <= HEALTH_LOW_THRESHOLD


func _refresh_blackboard() -> void:
	if not is_instance_valid(_actor):
		return

	var entity: NPCEntity = _actor
	var perception: PerceptionSystem = entity.perception_system
	if not perception:
		push_warning("Perception missing for " + _actor.name)
		return

	var current_time: float = GameplayClock.now()
	var actor_pos: Vector3 = _actor.global_position
	var low_health: bool = _is_low_health()
	var proj_component: ProjectileAttackComponent = entity.projectile_attack_component
	var projectile_attack: ProjectileAttack = proj_component.projectile_attack if proj_component != null else null

	var nearby_range: float = maxf(NEARBY_RANGE, projectile_attack.max_range) if projectile_attack else NEARBY_RANGE
	_write_flee_state(perception, actor_pos, nearby_range, low_health)
	var best_target_data: KnownEntityData = perception.get_best_target_data()
	var remembered_threat_nearby: bool = false

	# If active line of sight (seen in the last 0.5 seconds), track exactly
	# Prevents tracking stutter caused by the perception update interval rate
	# Otherwise target is lost and its last known position becomes the place to search
	if best_target_data and current_time - best_target_data.last_detection_time >= PerceptionSystem.VISUAL_TRACK_DURATION:
		_report_search_target(perception, best_target_data)
		if low_health:
			_blackboard[GoapKeys.Fact.ENEMY_POSITION] = best_target_data.last_known_position
			remembered_threat_nearby = actor_pos.distance_squared_to(best_target_data.last_known_position) < nearby_range * nearby_range
		best_target_data = null

	if not best_target_data:
		_blackboard[GoapKeys.Fact.POSITION] = actor_pos
		_blackboard[GoapKeys.Fact.ENEMY_IN_MELEE_RANGE] = false
		_blackboard[GoapKeys.Fact.ENEMY_IN_RANGED_RANGE] = false
		_blackboard[GoapKeys.Fact.ENEMY_NEARBY] = remembered_threat_nearby
		_blackboard[GoapKeys.Fact.ENEMY_ALIVE] = false
		_blackboard[GoapKeys.Fact.ENEMY_REACHABLE] = true
		_blackboard[GoapKeys.Fact.IN_COMBAT] = false
		_blackboard[GoapKeys.Fact.LOW_HEALTH] = low_health
		_blackboard[GoapKeys.Fact.IS_WANDERING] = false
		_write_investigation(perception)
		return

	var current_target: Node3D = best_target_data.entity
	assert(current_target != null, "Target entity is missing from target data")
	assert("health" in current_target and current_target.health != null, "Target must have a valid Health resource.")

	var enemy_pos: Vector3 = current_target.global_position
	var distance_squared: float = actor_pos.distance_squared_to(enemy_pos)

	# BUG In order for this to work it has to be same
	# target desired distance of NavigationAgent3D
	var in_melee_range: bool = distance_squared <= NPCEntity.MELEE_RANGE_SQUARED
	var enemy_nearby: bool = distance_squared < nearby_range * nearby_range
	var enemy_alive: bool = current_target.health.current_health > 0.0
	var enemy_reachable: bool = entity.npc_movement_controller.can_reach(enemy_pos)

	var in_ranged_range: bool = projectile_attack != null and distance_squared <= projectile_attack.max_range * projectile_attack.max_range
	var in_combat: bool = (in_melee_range or in_ranged_range) and enemy_alive

	# Seen but far or unreachable, search toward it instead of idling
	if enemy_nearby and enemy_reachable:
		_search_target = null
		perception.clear_investigation_point()
	else:
		_report_search_target(perception, best_target_data)

	_blackboard[GoapKeys.Fact.ENEMY_POSITION] = enemy_pos
	_blackboard[GoapKeys.Fact.POSITION] = actor_pos
	_blackboard[GoapKeys.Fact.ENEMY_IN_MELEE_RANGE] = in_melee_range
	_blackboard[GoapKeys.Fact.ENEMY_NEARBY] = enemy_nearby
	_blackboard[GoapKeys.Fact.ENEMY_ALIVE] = enemy_alive
	_blackboard[GoapKeys.Fact.ENEMY_REACHABLE] = enemy_reachable
	_blackboard[GoapKeys.Fact.ENEMY_IN_RANGED_RANGE] = in_ranged_range
	_blackboard[GoapKeys.Fact.IN_COMBAT] = in_combat
	_blackboard[GoapKeys.Fact.LOW_HEALTH] = low_health
	_blackboard[GoapKeys.Fact.IS_WANDERING] = false
	_write_investigation(perception)


#region Retreat
func _write_flee_state(perception: PerceptionSystem, actor_position: Vector3, nearby_range: float, low_health: bool) -> void:
	var was_fleeing: bool = _blackboard[GoapKeys.Fact.NEEDS_TO_FLEE]
	if not was_fleeing and not low_health:
		return

	perception.refresh_threat_positions(_flee_threats)
	# Ranged NPCs flee until beyond their own max range as well
	var flee_range: float = maxf(FLEE_SAFE_DISTANCE, nearby_range) if was_fleeing else nearby_range
	var positions: PackedVector3Array = PackedVector3Array(_flee_threats.values())
	for position: Vector3 in positions:
		if actor_position.distance_squared_to(position) < flee_range * flee_range:
			_blackboard[GoapKeys.Fact.NEEDS_TO_FLEE] = true
			_blackboard[GoapKeys.Fact.FLEE_THREAT_POSITIONS] = positions
			return
	_clear_flee_state()


func _clear_flee_state() -> void:
	_flee_threats.clear()
	_blackboard[GoapKeys.Fact.NEEDS_TO_FLEE] = false
	_blackboard[GoapKeys.Fact.FLEE_THREAT_POSITIONS] = PackedVector3Array()
#endregion


#region Investigation
## Refreshing memory must not restart a completed search at same location
func _report_search_target(perception: PerceptionSystem, target: KnownEntityData) -> void:
	if target == _search_target and target.last_known_position.is_equal_approx(_search_position):
		return
	_search_target = target
	_search_position = target.last_known_position
	perception.report_last_sighting(target)


func _write_investigation(perception: PerceptionSystem) -> void:
	_blackboard[GoapKeys.Fact.HAS_INVESTIGATION_POINT] = perception.has_investigation_point()
	_blackboard[GoapKeys.Fact.INVESTIGATION_POSITION] = perception.investigation_position
	_blackboard[GoapKeys.Fact.IS_INVESTIGATING] = false
#endregion
