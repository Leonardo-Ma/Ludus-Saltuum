extends ProjectTest

## Verifies parried swings stun their attacker through StatusManager, and stun pauses AI, guard and swings with cues [br]
## Effects are built in code to mirror stun.tres, so mechanism stays tested independently of tuned data

const ENEMY: PackedScene = preload("uid://cq301lp0jblvc") # enemy_template.tscn
const BASE_DEFINITION: HumanoidEnemyDefinition = preload("uid://kve6fdd5jbes") # barbarian_definition.tres
const STUN: StatusEffect = preload("uid://e273081e2swa") # stun.tres
const BASE_ENEMY_ATTACK: Attack = preload("uid://cue70vb5xfvur") # base_enemy_attack.tres
const TEST_HEIGHT: float = 40.0
const STUN_DURATION: float = 2.0
const FLASH_COLOR: Color = Color(1.0, 0.9, 0.2, 0.35)

var _stun: StatusEffect
var _stun_cue: StatusCue
var _attacker: HumanoidEnemy
var _defender: HumanoidEnemy
var _melee: MeleeCombatController
var _attacks: AttackComponent
var _animation: AnimationController
var _attacker_guard: EnemyGuardController
var _defender_guard: EnemyGuardController
var _overhead_anchor: Marker3D
var _defender_results: Array[HitResult] = []


func run_tests() -> void:
	var was_paused: bool = get_tree().paused
	get_tree().paused = false
	var ground: StaticBody3D = _add_solid(Vector3(0.0, TEST_HEIGHT - 0.5, 0.0), Vector3(24.0, 1.0, 24.0))
	_stun_cue = _create_overhead_cue()
	_stun = _create_stun_effect(&"test_stun", _stun_cue)

	var definition: HumanoidEnemyDefinition = BASE_DEFINITION.duplicate()
	definition.attack = BASE_DEFINITION.attack.duplicate()
	definition.attack.parried_status = _stun
	_attacker = _spawn_enemy(Vector3(0.0, TEST_HEIGHT + 0.2, 1.25), definition)
	_attacker.rotation.y = PI
	_defender = _spawn_enemy(Vector3(0.0, TEST_HEIGHT + 0.2, 0.0), BASE_DEFINITION)
	_melee = _attacker.melee_combat_controller
	_attacks = _attacker.get_node(^"%AttackComponent")
	_animation = _attacker.get_node(^"%AnimationController")
	_attacker_guard = _attacker.get_node(^"%GuardController")
	_defender_guard = _defender.get_node(^"%GuardController")
	var vfx: VFXController = _attacker.get_node(^"%VFXController")
	_overhead_anchor = vfx.overhead_anchor
	_attacker_guard.configure_odds(0.0, 0.0, 0.0)
	_defender_guard.configure_odds(0.0, 0.0, 0.0)
	_defender.hurtbox.hit_resolved.connect(_record_defender_result)
	await _wait_for_ground()

	_test_shipped_stun_wiring()
	_test_ignored_outcomes()
	_test_non_stun_parried_status()
	_test_perfect_block_stun()
	_test_duration_rules()
	_test_shared_overhead_cue()
	_test_npc_parry_and_overlap()
	_test_consecutive_cycles()
	_test_death_and_revive()

	_attacker.queue_free()
	_defender.queue_free()
	ground.queue_free()
	get_tree().paused = was_paused
	print("Parry stun test completed")


#region Fixture
func _create_overhead_cue() -> StatusCue:
	var marker: Node3D = Node3D.new()
	var scene: PackedScene = PackedScene.new()
	scene.pack(marker)
	marker.free()
	var cue: StatusCue = StatusCue.new()
	cue.overhead_scene = scene
	cue.flash_color = FLASH_COLOR
	return cue


func _create_stun_effect(id: StringName, cue: StatusCue) -> StatusEffect:
	var effect: StatusEffect = StatusEffect.new()
	var tags: Array[StatusEffect.Tag] = [StatusEffect.Tag.STUN]
	effect.id = id
	effect.type = StatusEffect.StatusType.DEBUFF
	effect.default_duration = STUN_DURATION
	effect.tags = tags
	effect.cue = cue
	return effect


func _spawn_enemy(position: Vector3, definition: HumanoidEnemyDefinition) -> HumanoidEnemy:
	var enemy: HumanoidEnemy = ENEMY.instantiate()
	enemy.definition = definition
	enemy.position = position
	add_child(enemy)
	enemy.goap_agent.set_process(false)
	enemy.perception_system.set_scanning_enabled(false)
	return enemy


func _add_solid(position: Vector3, size: Vector3) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	var collision: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	collision.shape = box
	body.add_child(collision)
	body.position = position
	add_child(body)
	return body


func _wait_for_ground() -> void:
	for _frame: int in 90:
		if _attacker.is_on_floor() and _defender.is_on_floor():
			return
		await get_tree().physics_frame
	assert(_attacker.is_on_floor() and _defender.is_on_floor(), "Parry stun fixture did not land in " + name)


func _record_defender_result(result: HitResult) -> void:
	_defender_results.append(result)


func _start_swing() -> void:
	_attacks.reset_cooldown()
	assert(_melee.try_attack(), "Fixture could not start swing in " + name)
	_melee.open_attack_window()


## Reports resolved contact on open swing, as defender hurtbox would
func _resolve_swing(outcome: HitResult.Outcome, attack: Attack = null) -> void:
	var definition: Attack = attack if attack != null else _attacks.get_effective_attack()
	_attacker.hitbox.attack.delivery.contact_resolved.emit(_defender, HitResult.new(definition, outcome, 0))


func _is_stunned() -> bool:
	return _attacker.status_manager.has_status_tag(StatusEffect.Tag.STUN)


func _get_active(effect: StatusEffect) -> ActiveStatusEffect:
	for active: ActiveStatusEffect in _attacker.status_manager.get_active_statuses():
		if active.effect == effect:
			return active
	return null


func _overhead_count() -> int:
	return _overhead_anchor.get_children().filter(
		func(child: Node) -> bool:
			return not child.is_queued_for_deletion(),
	).size()


func _expire_statuses() -> void:
	_attacker.status_manager.update_timers(GameplayClock.now() + 60.0)


func _probe_attacker(probe: Hitbox) -> HitResult:
	var attack: Attack = Attack.new()
	attack.damage = 2
	probe.attack = attack.with_delivery(HitDelivery.Approach.FROM_SOURCE, _defender)
	var results: Array[HitResult] = []
	var record: Callable = func(result: HitResult) -> void:
		results.append(result)
	_attacker.health.clear_invulnerability()
	_attacker.hurtbox.hit_resolved.connect(record)
	_attacker.hurtbox.area_entered.emit(probe)
	_attacker.hurtbox.hit_resolved.disconnect(record)
	assert(results.size() == 1, "Probe did not resolve on attacker in " + name)
	return results[0]


## Announces defender strike to attacker sensor, as an overlapping ThreatZone would
func _announce_threat_to_attacker(threat: ThreatZone) -> void:
	var attack: Attack = Attack.new()
	attack.damage = 2
	threat.start(attack.with_delivery(HitDelivery.Approach.FROM_SOURCE, _defender))
	var sensor: ThreatSensor = _attacker.get_node(^"%ThreatSensor")
	sensor.area_entered.emit(threat)
#endregion


#region Shipped Data
## Guards tuned assets fixture does not load: base attack link, STUN tag and overhead cue root type
func _test_shipped_stun_wiring() -> void:
	assert(BASE_ENEMY_ATTACK.parried_status == STUN, "Base enemy attack lost stun.tres as parried status in " + name)
	assert(STUN.tags.has(StatusEffect.Tag.STUN), "stun.tres missing STUN tag in " + name)
	assert(STUN.cue != null and STUN.cue.overhead_scene != null, "stun.tres missing overhead cue scene in " + name)
	var overhead: Node = STUN.cue.overhead_scene.instantiate()
	assert(overhead is Node3D, "stun.tres overhead cue root is not Node3D in " + name)
	overhead.free()
#endregion


#region Stun Application
func _test_ignored_outcomes() -> void:
	_start_swing()
	var ignored: Array[HitResult.Outcome] = [HitResult.Outcome.HIT, HitResult.Outcome.BLOCK, HitResult.Outcome.PROJECTILE_DEFLECT]
	for outcome: HitResult.Outcome in ignored:
		_resolve_swing(outcome)
	_attacker.hitbox.attack.delivery.contact_resolved.emit(_defender, null)
	_resolve_swing(HitResult.Outcome.PERFECT_BLOCK, Attack.new())
	assert(not _is_stunned() and _overhead_count() == 0, "Non-parry outcome or attack without parried status stunned in " + name)
	assert(not _attacker.npc_movement_controller.has_knockback(), "Unstunned attacker was pushed in " + name)
	assert(_animation.is_action_running(AnimKeys.Action.MELEE), "Ignored outcome interrupted swing in " + name)
	_melee.interrupt_attack()


## Parried status without STUN tag still reaches swinger, yet neither stuns, pushes nor interrupts it
func _test_non_stun_parried_status() -> void:
	var slow: StatusEffect = StatusEffect.new()
	slow.id = &"test_parried_slow"
	slow.type = StatusEffect.StatusType.DEBUFF
	slow.default_duration = STUN_DURATION
	var slow_attack: Attack = Attack.new()
	slow_attack.knockback_speed = 8.0
	slow_attack.parried_status = slow
	_start_swing()
	_resolve_swing(HitResult.Outcome.PERFECT_BLOCK, slow_attack)
	assert(_get_active(slow) != null, "Non-stun parried status missed swinger in " + name)
	assert(not _is_stunned() and not _attacker.npc_movement_controller.has_knockback(), "Non-stun parried status stunned or pushed in " + name)
	assert(_animation.is_action_running(AnimKeys.Action.MELEE), "Non-stun parried status interrupted swing in " + name)
	_melee.interrupt_attack()
	_expire_statuses()
	assert(_get_active(slow) == null, "Non-stun parried status outlived expiry in " + name)


func _test_perfect_block_stun() -> void:
	_attacker.goap_agent.set_process(true)
	_start_swing()
	_resolve_swing(HitResult.Outcome.PERFECT_BLOCK)
	assert(_is_stunned(), "Perfect block did not stun attacker in " + name)
	assert(not _attacker.goap_agent.is_processing(), "Stunned attacker kept planning in " + name)
	assert(not _animation.is_action_running(AnimKeys.Action.MELEE) and _attacker.hitbox.attack == null, "Stun left swing active in " + name)
	assert(_overhead_count() == 1, "Stun did not show one overhead cue in " + name)
	_attacks.reset_cooldown()
	assert(not _melee.try_attack(), "Stunned attacker started swing in " + name)
	var movement: NPCMovementController = _attacker.npc_movement_controller
	var parried_attack: Attack = _attacks.get_effective_attack()
	var parry_push: float = parried_attack.knockback_speed * parried_attack.parried_knockback_ratio
	var expected_push: float = parry_push * movement.movement.knockback_multiplier
	assert(expected_push > 0.0, "Fixture attack has no parry knockback in " + name)
	assert(
		movement._knockback_velocity.is_equal_approx(Vector3.BACK * expected_push),
		"Stun push missed parry knockback away from defender in " + name,
	)
	movement.clear_knockback()
	var feedback: EntityDamageFeedback = _attacker.get_node(^"%EntityDamageFeedback")
	assert(feedback._material.albedo_color.is_equal_approx(FLASH_COLOR), "Stun did not flash cue color in " + name)

	_attacker_guard.configure_odds(100.0, 100.0, 0.0)
	var probe: Hitbox = create_contact_probe(_defender)
	var threat: ThreatZone = create_threat_probe(probe)
	_announce_threat_to_attacker(threat)
	var health_before: int = _attacker.health.current_health
	var result: HitResult = _probe_attacker(probe)
	assert(result.outcome == HitResult.Outcome.HIT and _attacker.health.current_health < health_before, "Stunned attacker defended in " + name)
	assert(_is_stunned(), "Hit during stun ended it in " + name)
	threat.end()

	_expire_statuses()
	assert(not _is_stunned() and _overhead_count() == 0, "Expired stun kept state or cue in " + name)
	assert(_attacker.goap_agent.is_processing(), "Expired stun did not resume planning in " + name)
	_attacker.goap_agent.set_process(false)
	_announce_threat_to_attacker(threat)
	assert(_probe_attacker(probe).outcome == HitResult.Outcome.PERFECT_BLOCK, "Guard stayed disabled after stun in " + name)
	threat.free()
	probe.free()
	assert(not _animation.is_action_running(AnimKeys.Action.GUARD), "Freed threat left attacker guarding in " + name)
	_attacker_guard.configure_odds(0.0, 0.0, 0.0)
	_attacker.health.reset()


func _test_duration_rules() -> void:
	var added: Array[ActiveStatusEffect] = []
	var record_added: Callable = func(added_status: ActiveStatusEffect) -> void:
		added.append(added_status)
	_attacker.status_manager.status_added.connect(record_added)

	var override_attack: Attack = Attack.new()
	override_attack.parried_status = _stun
	override_attack.override_parried_duration = true
	override_attack.parried_duration = 0.5
	_start_swing()
	_resolve_swing(HitResult.Outcome.PERFECT_BLOCK, override_attack)
	var active: ActiveStatusEffect = _get_active(_stun)
	assert(active != null and is_equal_approx(active.total_duration, 0.5), "Attack duration override ignored in " + name)

	var longer: StatusSpec = StatusSpec.new(_stun)
	longer.override_duration(5.0)
	_attacker.status_manager.apply_status(longer)
	var longer_end: float = active.end_time
	var shorter: StatusSpec = StatusSpec.new(_stun)
	shorter.override_duration(1.0)
	_attacker.status_manager.apply_status(shorter)
	assert(is_equal_approx(active.end_time, longer_end), "Shorter stun truncated longer stun in " + name)
	assert(added.size() == 1 and _overhead_count() == 1, "Reapplied stun restarted cues in " + name)

	_attacker.status_manager.status_added.disconnect(record_added)
	_expire_statuses()
	_attacker.goap_agent.set_process(false)


## Distinct cues share only their scene, so dedup must key on scene rather than cue
func _test_shared_overhead_cue() -> void:
	var daze_cue: StatusCue = StatusCue.new()
	daze_cue.overhead_scene = _stun_cue.overhead_scene
	var daze: StatusEffect = _create_stun_effect(&"test_daze", daze_cue)
	_attacker.status_manager.apply_status(StatusSpec.new(_stun))
	_attacker.status_manager.apply_status(StatusSpec.new(daze))
	assert(_overhead_count() == 1, "Statuses sharing a cue scene stacked overhead instances in " + name)
	_attacker.status_manager.remove_status(_get_active(_stun))
	assert(_is_stunned() and _overhead_count() == 1, "Remaining stun lost state or cue in " + name)
	assert(not _attacker.goap_agent.is_processing(), "Remaining stun resumed planning in " + name)
	_attacker.status_manager.remove_status(_get_active(daze))
	assert(not _is_stunned() and _overhead_count() == 0, "Last stun removal kept state or cue in " + name)
	_attacker.goap_agent.set_process(false)
#endregion


#region Contact Pipeline
func _test_npc_parry_and_overlap() -> void:
	var secondary: HumanoidEnemy = _spawn_enemy(Vector3(4.0, TEST_HEIGHT + 0.2, 1.25), BASE_DEFINITION)
	var secondary_guard: EnemyGuardController = secondary.get_node(^"%GuardController")
	secondary_guard.configure_odds(0.0, 0.0, 0.0)
	_defender_guard.configure_odds(0.0, 100.0, 0.0)
	_defender.health.reset()

	_start_swing()
	var defender_sensor: ThreatSensor = _defender.get_node(^"%ThreatSensor")
	var defender_animation: AnimationController = _defender.get_node(^"%AnimationController")
	defender_sensor.area_entered.emit(_attacker.get_node(^"%ThreatZone"))
	assert(defender_animation.is_action_running(AnimKeys.Action.GUARD), "Swing threat did not raise defender guard in " + name)
	var result_count: int = _defender_results.size()
	_defender.hurtbox.area_entered.emit(_attacker.hitbox)
	assert(_defender_results.size() == result_count + 1, "Swing missed defender in " + name)
	assert(_defender_results[-1].outcome == HitResult.Outcome.PERFECT_BLOCK and _is_stunned(), "NPC parry did not stun attacker in " + name)
	assert(not defender_animation.is_action_running(AnimKeys.Action.GUARD), "Stun-interrupted swing left defender guarding in " + name)
	secondary.hurtbox.area_entered.emit(_attacker.hitbox)
	assert(secondary.health.current_health == secondary.health.max_health, "Parried swing hit second target in " + name)

	secondary.queue_free()
	_defender_guard.configure_odds(0.0, 0.0, 0.0)
	_expire_statuses()
	_attacker.goap_agent.set_process(false)


func _test_consecutive_cycles() -> void:
	for cycle: int in 2:
		_start_swing()
		_resolve_swing(HitResult.Outcome.PERFECT_BLOCK)
		assert(_is_stunned() and _overhead_count() == 1, "Stun cycle %d did not apply in %s" % [cycle, name])
		_expire_statuses()
		assert(not _is_stunned() and _overhead_count() == 0, "Stun cycle %d did not clear in %s" % [cycle, name])
		_attacker.goap_agent.set_process(false)
#endregion


#region Lifecycle
func _test_death_and_revive() -> void:
	_start_swing()
	_resolve_swing(HitResult.Outcome.PERFECT_BLOCK)
	assert(_is_stunned(), "Death fixture was not stunned in " + name)
	var lethal: Attack = Attack.new()
	lethal.hitkill = true
	_attacker.health.take_damage(lethal)
	assert(not _is_stunned() and _overhead_count() == 0, "Dying attacker kept stun or cue in " + name)
	assert(not _attacker.goap_agent.is_processing(), "Stun removal resumed dying attacker in " + name)
	_attacker.revive()
	assert(not _is_stunned() and _attacker.goap_agent.is_processing(), "Revived attacker kept stun or stayed idle in " + name)
	_attacker.goap_agent.set_process(false)
#endregion
