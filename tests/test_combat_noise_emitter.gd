extends ProjectTest

## Verifies CombatNoiseEmitter publishes swing and hit outcome noise at its entity with matching loudness tier

const ENEMY: PackedScene = preload("uid://cq301lp0jblvc") # enemy_template.tscn
const ENEMY_DEFINITION: HumanoidEnemyDefinition = preload("uid://kve6fdd5jbes") # barbarian_definition.tres

var _positions: Array[Vector3] = []
var _loudness_values: Array[float] = []
var _instigators: Array[Node3D] = []


func run_tests() -> void:
	var enemy: HumanoidEnemy = ENEMY.instantiate()
	enemy.definition = ENEMY_DEFINITION
	add_child(enemy)
	enemy.goap_agent.set_process(false)
	enemy.perception_system.set_scanning_enabled(false)
	var emitter: CombatNoiseEmitter = enemy.get_node(^"%CombatNoiseEmitter")
	# Distinct tiers so a wrong outcome mapping cannot match by coincidence
	emitter.attack_loudness = 0.1
	emitter.hit_loudness = 0.2
	emitter.block_loudness = 0.3
	emitter.deflect_loudness = 0.4

	PerceptionEvents.noise_emitted.connect(_record_noise)
	_test_attack_noise(enemy, emitter)
	_test_hit_outcome_noise(enemy, emitter)
	PerceptionEvents.noise_emitted.disconnect(_record_noise)
	enemy.free()
	print("CombatNoiseEmitter test completed.")


func _test_attack_noise(enemy: HumanoidEnemy, emitter: CombatNoiseEmitter) -> void:
	_clear_noises()
	enemy.melee_combat_controller.attack_started.emit()
	_assert_single_noise(enemy, emitter.attack_loudness, "Attack")


func _test_hit_outcome_noise(enemy: HumanoidEnemy, emitter: CombatNoiseEmitter) -> void:
	var expected_loudness: Dictionary[HitResult.Outcome, float] = {
		HitResult.Outcome.HIT: emitter.hit_loudness,
		HitResult.Outcome.BLOCK: emitter.block_loudness,
		HitResult.Outcome.PERFECT_BLOCK: emitter.deflect_loudness,
		HitResult.Outcome.PROJECTILE_DEFLECT: emitter.deflect_loudness,
	}
	# Evading skill emits its own noise, evaded strike made no impact
	var silent_outcomes: Array[HitResult.Outcome] = [HitResult.Outcome.EVADE]
	assert(expected_loudness.size() + silent_outcomes.size() == HitResult.Outcome.size(), "Hit outcome without loudness tier in " + name)
	for outcome: HitResult.Outcome in expected_loudness:
		_clear_noises()
		enemy.hurtbox.hit_resolved.emit(HitResult.new(Attack.new(), outcome, 0))
		_assert_single_noise(enemy, expected_loudness[outcome], str(HitResult.Outcome.find_key(outcome)))
	for outcome: HitResult.Outcome in silent_outcomes:
		_clear_noises()
		enemy.hurtbox.hit_resolved.emit(HitResult.new(Attack.new(), outcome, 0))
		assert(_loudness_values.is_empty(), str(HitResult.Outcome.find_key(outcome)) + " emitted hit noise in " + name)


func _assert_single_noise(entity: Node3D, loudness: float, label: String) -> void:
	assert(_loudness_values.size() == 1, label + " noise count changed in " + name)
	assert(is_equal_approx(_loudness_values[0], loudness), label + " noise loudness tier changed in " + name)
	assert(_instigators[0] == entity, label + " noise attributed to another instigator in " + name)
	assert(_positions[0] == entity.global_position, label + " noise emitted away from entity in " + name)


func _clear_noises() -> void:
	_positions.clear()
	_loudness_values.clear()
	_instigators.clear()


func _record_noise(noise_position: Vector3, loudness: float, instigator: Node3D) -> void:
	_positions.append(noise_position)
	_loudness_values.append(loudness)
	_instigators.append(instigator)
