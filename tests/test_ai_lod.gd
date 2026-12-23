extends ProjectTest

## Verifies AI LOD rating: band hysteresis, observer gaps and world isolation, nearest of several observers, velocity lookahead,
## per world FULL budget with rank hysteresis, awake priority and pinned subjects, dormant freeze across consecutive cycles,
## stun, death and external motion while dormant, contact catch-up of evasion expired while dormant, damage wake grace against stale ratings,
## real tick deltas, both NPC templates [br]
## Subjects live in own World3D so controlled bodies left by other suites never rate them, rating is called directly

const ENEMY: PackedScene = preload("uid://cq301lp0jblvc") # enemy_template.tscn
## Monster template has no Visual, concrete monster inherits its AI LOD wiring
const SLIME: PackedScene = preload("uid://51ce6tr85aff") # slime.tscn
const BASE_DEFINITION: HumanoidEnemyDefinition = preload("uid://kve6fdd5jbes") # barbarian_definition.tres
const DEFAULT_CONFIG: AILODConfig = preload("uid://c54ji023nyxhk") # default_ai_lod_config.tres
## Keeps sampled distances clear of band edges
const EDGE_MARGIN: float = 1.0
const CYCLES: int = 3
## Seconds allowed for replan delay and blackboard refresh after wake
const PLAN_TIMEOUT: float = 1.0
## Far enough from enemy that only budget subjects share FULL band
const BUDGET_OFFSET: Vector3 = Vector3(0.0, 0.0, 1000.0)
const BUDGET_SPACING: float = 0.1
const TICK_INTERVAL: float = 0.2
const TICK_STEP: float = 0.15
const TICK_STEPS: int = 20
const EVASION_WINDOW: float = 0.05
## Physics frames allowed for GameplayClock to pass evasion window
const EXPIRY_FRAMES: int = 30

var _viewport: SubViewport
var _observer: CharacterBody3D
var _enemy: NPCEntity
var _lod: AILODComponent
## Own copy, tests change wake duration without touching shared asset
var _config: AILODConfig
var _tier_changes: int = 0


## Records ticks instead of running GOAP, driven by direct _process calls
class TickProbe:
	extends GoapAgent

	var ticks: Array[float] = []


	func _tick(delta: float) -> void:
		ticks.append(delta)


func run_tests() -> void:
	var was_paused: bool = get_tree().paused
	get_tree().paused = false
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	add_child(_viewport)
	_enemy = _spawn(ENEMY)
	assert(_enemy.ai_lod != null, "Enemy template ai_lod export not wired in " + name)
	_lod = _enemy.ai_lod
	_config = DEFAULT_CONFIG.duplicate()
	# Wake grace only where tested, otherwise earlier hits would keep enemy out of DORMANT
	_config.wake_duration = 0.0
	_lod.config = _config
	_lod.tier_changed.connect(_count_tier_change)
	# Lets deferred registration rating run first
	await get_tree().process_frame

	_test_observer_gap_keeps_full()
	_observer = CharacterBody3D.new()
	_viewport.add_child(_observer)
	_observer.add_to_group(Groups.CONTROLLED)

	_test_full_band_hysteresis()
	_test_dormant_band_hysteresis()
	_test_gap_and_other_world_keep_dormant()
	_test_nearest_of_several_observers()
	_test_velocity_lookahead()
	_test_full_budget()
	await _test_dormant_freeze_cycles()
	_test_stun_while_dormant()
	_test_death_while_dormant()
	_test_external_motion_while_dormant()
	await _test_expired_evasion_while_dormant()
	_test_damage_wake_grace()
	_test_monster_template()
	_test_tick_deltas_stay_real()

	_observer.remove_from_group(Groups.CONTROLLED)
	_viewport.free()
	get_tree().paused = was_paused
	print("AI LOD test completed")


#region Fixture
func _spawn(scene: PackedScene) -> NPCEntity:
	var npc: NPCEntity = scene.instantiate()
	if npc is HumanoidEnemy:
		var humanoid: HumanoidEnemy = npc
		humanoid.definition = BASE_DEFINITION
	_viewport.add_child(npc)
	return npc


func _count_tier_change(_tier: AILODComponent.Tier) -> void:
	_tier_changes += 1


func _evaluate_at(distance: float) -> void:
	_observer.global_position = _lod.get_tracked_position() + Vector3.RIGHT * distance
	AILODManager.evaluate()


func _is_frozen(npc: NPCEntity) -> bool:
	return npc.process_mode == Node.PROCESS_MODE_DISABLED and not npc.can_process()


func _add_subject(position: Vector3, config: AILODConfig) -> AILODComponent:
	var body: Node3D = Node3D.new()
	var subject: AILODComponent = AILODComponent.new()
	subject.config = config
	subject.tracked_body = body
	body.add_child(subject)
	body.position = position
	_viewport.add_child(body)
	subject.set_evaluated(true)
	return subject


func _count_full(subjects: Array[AILODComponent]) -> int:
	return subjects.filter(
		func(subject: AILODComponent) -> bool:
			return subject.get_tier() == AILODComponent.Tier.FULL,
	).size()
#endregion


#region Bands
func _test_observer_gap_keeps_full() -> void:
	AILODManager.evaluate()
	assert(_lod.get_tier() == AILODComponent.Tier.FULL and _tier_changes == 0, "World without observer changed AI LOD tier in " + name)


func _test_full_band_hysteresis() -> void:
	var changes_before: int = _tier_changes
	_evaluate_at(_config.full_radius - EDGE_MARGIN)
	assert(_lod.get_tier() == AILODComponent.Tier.FULL, "Near observer did not keep FULL in " + name)
	_evaluate_at(_config.full_radius + _config.hysteresis - EDGE_MARGIN)
	assert(_lod.get_tier() == AILODComponent.Tier.FULL and _tier_changes == changes_before, "FULL left inside hysteresis in " + name)

	_evaluate_at(_config.full_radius + _config.hysteresis + EDGE_MARGIN)
	assert(_lod.get_tier() == AILODComponent.Tier.REDUCED, "FULL did not reduce past hysteresis in " + name)
	assert(_enemy.goap_agent._tick_interval == _config.reduced_tick_interval, "REDUCED did not throttle GOAP in " + name)
	assert(_enemy.perception_system._scan_interval_scale == _config.reduced_scan_interval_scale, "REDUCED did not throttle perception in " + name)
	_evaluate_at(_config.full_radius + _config.hysteresis + EDGE_MARGIN)
	assert(_tier_changes == changes_before + 1, "Same tier emitted again in " + name)

	_evaluate_at(_config.full_radius + EDGE_MARGIN)
	assert(_lod.get_tier() == AILODComponent.Tier.REDUCED, "REDUCED promoted outside full radius in " + name)
	_evaluate_at(_config.full_radius - EDGE_MARGIN)
	assert(_lod.get_tier() == AILODComponent.Tier.FULL, "REDUCED did not promote inside full radius in " + name)
	assert(_enemy.goap_agent._tick_interval == 0.0 and _enemy.perception_system._scan_interval_scale == 1.0, "FULL did not restore rates in " + name)


func _test_dormant_band_hysteresis() -> void:
	_evaluate_at(_config.dormant_radius - EDGE_MARGIN)
	assert(_lod.get_tier() == AILODComponent.Tier.REDUCED and not _is_frozen(_enemy), "Froze inside dormant radius in " + name)
	_evaluate_at(_config.dormant_radius + EDGE_MARGIN)
	assert(_lod.get_tier() == AILODComponent.Tier.DORMANT and _is_frozen(_enemy), "Did not freeze past dormant radius in " + name)
	var collision_objects: Array[CollisionObject3D] = [_enemy, _enemy.hitbox, _enemy.hurtbox]
	for collision_object: CollisionObject3D in collision_objects:
		assert(collision_object.disable_mode == CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE, "Dormant enemy left physics space in " + name)
	_evaluate_at(_config.dormant_radius - _config.hysteresis + EDGE_MARGIN)
	assert(_lod.get_tier() == AILODComponent.Tier.DORMANT, "DORMANT woke inside hysteresis in " + name)
	_evaluate_at(_config.dormant_radius - _config.hysteresis - EDGE_MARGIN)
	assert(_lod.get_tier() == AILODComponent.Tier.REDUCED and not _is_frozen(_enemy), "DORMANT did not wake past hysteresis in " + name)
	assert(_enemy.process_mode == Node.PROCESS_MODE_INHERIT, "Wake did not restore process mode in " + name)


## Observer gaps (respawn, vehicle swap...) and observers in other worlds must not wake or freeze subjects
func _test_gap_and_other_world_keep_dormant() -> void:
	_evaluate_at(_config.dormant_radius + EDGE_MARGIN)
	_observer.remove_from_group(Groups.CONTROLLED)
	var other_world_observer: Node3D = Node3D.new()
	add_child(other_world_observer)
	other_world_observer.global_position = _lod.get_tracked_position()
	other_world_observer.add_to_group(Groups.CONTROLLED)
	AILODManager.evaluate()
	other_world_observer.free()
	_observer.add_to_group(Groups.CONTROLLED)
	assert(_lod.get_tier() == AILODComponent.Tier.DORMANT, "Observer gap or other world changed AI LOD tier in " + name)


func _test_nearest_of_several_observers() -> void:
	var near_observer: Node3D = Node3D.new()
	_viewport.add_child(near_observer)
	near_observer.global_position = _lod.get_tracked_position() + Vector3.LEFT * (_config.full_radius - EDGE_MARGIN)
	near_observer.add_to_group(Groups.CONTROLLED)
	_evaluate_at(_config.dormant_radius + EDGE_MARGIN)
	near_observer.free()
	assert(_lod.get_tier() == AILODComponent.Tier.FULL, "Far observer outranked nearer one in " + name)


func _test_velocity_lookahead() -> void:
	var gap: float = 10.0
	_evaluate_at(_config.full_radius + _config.hysteresis + gap)
	assert(_lod.get_tier() == AILODComponent.Tier.REDUCED, "Lookahead fixture did not start REDUCED in " + name)
	# Segment end lands inside full radius, current position stays outside
	_observer.velocity = Vector3.LEFT * (_config.hysteresis + gap + EDGE_MARGIN) / AILODManager.EVALUATION_INTERVAL
	AILODManager.evaluate()
	_observer.velocity = Vector3.ZERO
	assert(_lod.get_tier() == AILODComponent.Tier.FULL, "Approaching observer did not wake subject ahead of band edge in " + name)
#endregion


#region Budget
func _test_full_budget() -> void:
	var budget: int = AILODManager.MAX_FULL_SUBJECTS
	var pinned_config: AILODConfig = DEFAULT_CONFIG.duplicate()
	pinned_config.lowest_tier = AILODComponent.Tier.FULL
	_observer.global_position = _lod.get_tracked_position() + BUDGET_OFFSET
	var origin: Vector3 = _observer.global_position
	var subjects: Array[AILODComponent] = []
	for index: int in budget + 2:
		subjects.append(_add_subject(origin + Vector3.RIGHT * (1.0 + BUDGET_SPACING * index), DEFAULT_CONFIG))
	var pinned: AILODComponent = _add_subject(origin + Vector3.RIGHT * (DEFAULT_CONFIG.dormant_radius * 3.0), pinned_config)
	AILODManager.evaluate()

	assert(pinned.get_tier() == AILODComponent.Tier.FULL, "Pinned subject lost FULL in " + name)
	assert(_count_full(subjects) == budget, "Pinned subject consumed FULL budget in " + name)
	assert(subjects.back().get_tier() == AILODComponent.Tier.REDUCED, "Farthest subject kept FULL over budget in " + name)
	assert(subjects.front().get_tier() == AILODComponent.Tier.FULL, "Nearest subject lost FULL to budget in " + name)

	# Reduced subject moving slightly nearer than FULL ones stays out until it beats them by hysteresis
	var challenger: AILODComponent = subjects.back()
	challenger.tracked_body.global_position = origin + Vector3.RIGHT * 0.5
	AILODManager.evaluate()
	assert(
		challenger.get_tier() == AILODComponent.Tier.REDUCED and _count_full(subjects) == budget,
		"Budget cutoff swapped within hysteresis in " + name,
	)

	# Awake subjects (hit, target in sight...) claim FULL before nearer ones, wake itself never bypasses budget
	challenger.wake()
	assert(challenger.get_tier() == AILODComponent.Tier.REDUCED, "Wake bypassed FULL budget in " + name)
	AILODManager.evaluate()
	assert(
		challenger.get_tier() == AILODComponent.Tier.FULL and _count_full(subjects) == budget,
		"Awake subject lost FULL budget to nearer ones in " + name,
	)
	assert(pinned.covers_radius(INF), "Pinned subject failed engagement range check in " + name)

	for subject: AILODComponent in subjects:
		subject.tracked_body.free()
	pinned.tracked_body.free()
#endregion


#region Dormancy
func _test_dormant_freeze_cycles() -> void:
	for cycle: int in CYCLES:
		_evaluate_at(_config.full_radius - EDGE_MARGIN)
		var timeout: SceneTreeTimer = get_tree().create_timer(PLAN_TIMEOUT)
		while _enemy.goap_agent.get_current_action() == null and timeout.time_left > 0.0:
			await get_tree().process_frame
		assert(_enemy.goap_agent.get_current_action() != null, "Cycle %d did not start an action in %s" % [cycle, name])

		_evaluate_at(_config.dormant_radius + EDGE_MARGIN)
		assert(_is_frozen(_enemy), "Cycle %d did not freeze in %s" % [cycle, name])
		assert(
			_enemy.goap_agent.get_current_goal() == null and _enemy.npc_movement_controller.get_facing_direction().is_zero_approx(),
			"Cycle %d froze with plan, route or facing in %s" % [cycle, name],
		)

	_evaluate_at(_config.full_radius - EDGE_MARGIN)
	assert(not _is_frozen(_enemy) and _enemy.goap_agent.is_processing(), "Final wake left enemy idle in " + name)


func _test_stun_while_dormant() -> void:
	var stun: StatusEffect = StatusEffect.new()
	var tags: Array[StatusEffect.Tag] = [StatusEffect.Tag.STUN]
	stun.id = &"test_lod_stun"
	stun.type = StatusEffect.StatusType.DEBUFF
	stun.default_duration = 2.0
	stun.tags = tags

	_evaluate_at(_config.dormant_radius + EDGE_MARGIN)
	_enemy.status_manager.apply_status(StatusSpec.new(stun))
	assert(_is_frozen(_enemy) and not _enemy.goap_agent.is_processing(), "Stun while dormant left brain active in " + name)
	_evaluate_at(_config.full_radius - EDGE_MARGIN)
	assert(not _is_frozen(_enemy) and not _enemy.goap_agent.is_processing(), "Wake resumed stunned brain in " + name)
	_enemy.status_manager.update_timers(GameplayClock.now() + 60.0)
	assert(_enemy.goap_agent.is_processing(), "Stun expiry after wake left brain idle in " + name)


## Dying stops rating so death sequence completes, revive rates again
func _test_death_while_dormant() -> void:
	var lethal: Attack = Attack.new()
	lethal.hitkill = true
	_evaluate_at(_config.dormant_radius + EDGE_MARGIN)
	_enemy.health.take_damage(lethal)
	assert(not AILODManager.is_registered(_lod), "Dying enemy stayed rated in " + name)
	_evaluate_at(_config.dormant_radius + EDGE_MARGIN)
	assert(_lod.get_tier() == AILODComponent.Tier.FULL and not _is_frozen(_enemy), "Dying enemy froze mid death in " + name)

	_enemy.revive()
	_evaluate_at(_config.dormant_radius + EDGE_MARGIN)
	assert(_is_frozen(_enemy) and _enemy.is_physics_processing(), "Revive skipped rating or lost physics flag in " + name)
	_evaluate_at(_config.full_radius - EDGE_MARGIN)
	assert(_enemy.can_process() and _enemy.goap_agent.is_processing(), "Revived enemy stayed idle after wake in " + name)


## Wind keeps blowing on frozen body, its motion must not pile up and launch enemy on wake
func _test_external_motion_while_dormant() -> void:
	var movement: NPCMovementController = _enemy.npc_movement_controller
	for cycle: int in CYCLES:
		_evaluate_at(_config.dormant_radius + EDGE_MARGIN)
		for step: int in TICK_STEPS:
			movement.add_push_velocity(Vector3.RIGHT)
			movement.add_acceleration(Vector3.UP, TICK_STEP)
			movement.add_drag(1.0, 1.0)
		_evaluate_at(_config.full_radius - EDGE_MARGIN)
		assert(movement._drag_damping == 0.0 and movement._drag_speed_limit == INF, "Wake %d kept drag from dormancy in %s" % [cycle, name])
		assert(movement.consume_external_velocity().is_zero_approx(), "Wake %d launched enemy with wind from dormancy in %s" % [cycle, name])


## Frozen StatusManager misses expiry, contact must wake and catch up before evasion is read
func _test_expired_evasion_while_dormant() -> void:
	var evasion_effect: StatusEffect = StatusEffect.new()
	var tags: Array[StatusEffect.Tag] = [StatusEffect.Tag.EVADING]
	evasion_effect.id = &"test_lod_evasion"
	evasion_effect.default_duration = EVASION_WINDOW
	evasion_effect.tags = tags

	_evaluate_at(_config.full_radius - EDGE_MARGIN)
	var evasion: ActiveStatusEffect = _enemy.status_manager.apply_status(StatusSpec.new(evasion_effect))
	_evaluate_at(_config.dormant_radius + EDGE_MARGIN)
	assert(_is_frozen(_enemy), "Enemy did not freeze before evasion expiry in " + name)
	for frame: int in range(EXPIRY_FRAMES):
		if GameplayClock.now() >= evasion.end_time:
			break
		await get_tree().physics_frame
	assert(GameplayClock.now() >= evasion.end_time and evasion.is_active, "Precondition: frozen enemy expired evasion by itself in " + name)

	var attacker: Node3D = Node3D.new()
	_viewport.add_child(attacker)
	attacker.global_position = _lod.get_tracked_position() + Vector3.RIGHT
	var contact: Hitbox = create_contact_probe(attacker)
	var attack: Attack = Attack.new()
	attack.damage = 1
	contact.attack = attack.with_delivery(HitDelivery.Approach.FROM_SOURCE, attacker)
	var results: Array[HitResult] = []
	_enemy.hurtbox.hit_resolved.connect(results.append, CONNECT_ONE_SHOT)
	_enemy.hurtbox.area_entered.emit(contact)
	contact.owner.free()
	attacker.free()

	assert(not evasion.is_active and not _is_frozen(_enemy), "Contact did not wake and expire evasion first in " + name)
	assert(results.size() == 1 and results[0].outcome != HitResult.Outcome.EVADE, "Expired evasion avoided contact on dormant enemy in " + name)
	_enemy.health.reset()


## Repeated hits from beyond dormant radius must not refreeze enemy every pass
func _test_damage_wake_grace() -> void:
	_evaluate_at(_config.dormant_radius + EDGE_MARGIN)
	_config.wake_duration = DEFAULT_CONFIG.wake_duration
	var scratch: Attack = Attack.new()
	scratch.damage = 1
	_enemy.health.take_damage(scratch)
	assert(_lod.get_tier() == AILODComponent.Tier.FULL and not _is_frozen(_enemy), "Damage did not wake dormant enemy in " + name)
	_evaluate_at(_config.dormant_radius + EDGE_MARGIN)
	assert(_lod.get_tier() == AILODComponent.Tier.REDUCED and not _is_frozen(_enemy), "Pass after damage refroze enemy in " + name)
	# Rating resolved before latest wake (tier handler hitting another subject mid pass...)
	_lod.apply_tier(AILODComponent.Tier.DORMANT)
	assert(_lod.get_tier() == AILODComponent.Tier.REDUCED and not _is_frozen(_enemy), "Stale DORMANT refroze awake enemy in " + name)


func _test_monster_template() -> void:
	var monster: NPCEntity = _spawn(SLIME)
	assert(monster.ai_lod != null, "Monster template ai_lod export not wired in " + name)
	_observer.global_position = monster.ai_lod.get_tracked_position() + Vector3.RIGHT * (monster.ai_lod.config.dormant_radius + EDGE_MARGIN)
	AILODManager.evaluate()
	assert(_is_frozen(monster), "Monster template did not freeze when far in " + name)
	monster.free()
#endregion


#region Tick Rate
## Ticks pass only real elapsed time, keep period under coarse frames and lose nothing on rate change
func _test_tick_deltas_stay_real() -> void:
	var probe: TickProbe = TickProbe.new()
	probe.set_tick_interval(TICK_INTERVAL)
	for _step: int in TICK_STEPS:
		probe._process(TICK_STEP)
	var expected_ticks: int = roundi(TICK_STEP * TICK_STEPS / TICK_INTERVAL)
	assert(absi(probe.ticks.size() - expected_ticks) <= 1, "Tick period stretched with frame time in " + name)
	for tick_delta: float in probe.ticks:
		assert(tick_delta <= TICK_INTERVAL + TICK_STEP, "Tick received fabricated delta in " + name)

	# Full rate flushes time gathered at reduced rate on next frame
	probe.set_tick_interval(0.0)
	probe._process(0.0)
	var total: float = 0.0
	for tick_delta: float in probe.ticks:
		total += tick_delta
	assert(is_equal_approx(total, TICK_STEP * TICK_STEPS), "Rate change lost or invented elapsed time in " + name)
	probe.free()
#endregion
