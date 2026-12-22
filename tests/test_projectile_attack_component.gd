extends ProjectTest

## Verifies projectile firing consumes cooldown once per accepted shot, including requests reentering during tree entry and launch

const ENEMY: PackedScene = preload("uid://cq301lp0jblvc") # enemy_template.tscn
const BASE_DEFINITION: HumanoidEnemyDefinition = preload("uid://kve6fdd5jbes") # barbarian_definition.tres
const FIREBALL: PackedScene = preload("uid://c4jq7s82wru52") # fire_projectile.tscn
const TEST_HEIGHT: float = 20.0
const COOLDOWN_SECONDS: float = 0.2
## Signal arguments dropped before reentrant fire
const CHILD_ENTERED_ARGUMENTS: int = 1
const NOISE_EMITTED_ARGUMENTS: int = 3

var _shooter: HumanoidEnemy
var _component: ProjectileAttackComponent
var _projectile_parent: Node3D
## Acceptance of each reentrant request, at most one per shot so regression cannot recurse
var _reentrant_accepted: Array[bool] = []


func run_tests() -> void:
	var was_paused: bool = get_tree().paused
	get_tree().paused = false
	_projectile_parent = Node3D.new()
	add_child(_projectile_parent)

	_shooter = ENEMY.instantiate()
	_shooter.definition = BASE_DEFINITION
	_shooter.position = Vector3(0.0, TEST_HEIGHT, 0.0)
	add_child(_shooter)
	_shooter.goap_agent.set_process(false)
	_shooter.perception_system.set_scanning_enabled(false)

	_component = ProjectileAttackComponent.new()
	_component.projectile_attack = _create_projectile_attack()
	_component.projectile_parent = _projectile_parent
	add_child(_component)

	await _test_consecutive_requests()
	_test_reentrant_request(_projectile_parent.child_entered_tree, CHILD_ENTERED_ARGUMENTS)
	_test_reentrant_request(PerceptionEvents.noise_emitted, NOISE_EMITTED_ARGUMENTS)

	_component.free()
	_shooter.free()
	_projectile_parent.free()
	get_tree().paused = was_paused
	print("Projectile attack component test completed.")


func _create_projectile_attack() -> ProjectileAttack:
	var attack: ProjectileAttack = ProjectileAttack.new()
	attack.damage = 1
	attack.rate = COOLDOWN_SECONDS
	attack.projectile_scene = FIREBALL
	attack.projectile_lifetime = COOLDOWN_SECONDS
	return attack


func _test_consecutive_requests() -> void:
	assert(_component.try_fire_direction(Vector3.FORWARD, _shooter) != null, "Ready component refused shot in " + name)
	assert(not _component.can_fire(), "Accepted shot did not start cooldown in " + name)
	assert(_component.try_fire_direction(Vector3.FORWARD, _shooter) == null, "Directional shot during cooldown accepted in " + name)
	assert(not _component.try_fire(_shooter.global_position + Vector3.FORWARD, _shooter), "Targeted shot during cooldown accepted in " + name)
	assert(_projectile_parent.get_child_count() == 1, "Refused shots spawned projectiles in " + name)

	while not _component.can_fire():
		await get_tree().physics_frame
	assert(_component.try_fire(_shooter.global_position + Vector3.FORWARD, _shooter), "Finished cooldown refused shot in " + name)
	_reset()


## Fires again from inside [param trigger], emitted synchronously while first shot enters tree or launches
func _test_reentrant_request(trigger: Signal, argument_count: int) -> void:
	var reenter: Callable = _try_reentrant_fire.unbind(argument_count)
	trigger.connect(reenter)
	var shot: Projectile = _component.try_fire_direction(Vector3.FORWARD, _shooter)
	trigger.disconnect(reenter)

	assert(shot != null and _reentrant_accepted.size() == 1, "Reentrant request was not exercised for " + trigger.get_name() + " in " + name)
	assert(not _reentrant_accepted[0], "Reentrant request bypassed cooldown through " + trigger.get_name() + " in " + name)
	assert(_projectile_parent.get_child_count() == 1, "Reentrant request spawned projectile through " + trigger.get_name() + " in " + name)
	_reset()


## Reserves entry before firing, nested emissions from a regressed shot then see it and stop
func _try_reentrant_fire() -> void:
	if not _reentrant_accepted.is_empty():
		return
	_reentrant_accepted.append(false)
	_reentrant_accepted[0] = _component.try_fire_direction(Vector3.FORWARD, _shooter) != null


func _reset() -> void:
	_component.reset_cooldown()
	_reentrant_accepted.clear()
	for projectile: Node in _projectile_parent.get_children():
		projectile.free()
