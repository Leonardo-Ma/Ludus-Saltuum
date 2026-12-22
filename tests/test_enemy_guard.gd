extends ProjectTest

## Exercises enemy defense on contact, feedback and reflected projectile overlaps

const ENEMY: PackedScene = preload("uid://cq301lp0jblvc") # enemy_template.tscn
const BASE_DEFINITION: HumanoidEnemyDefinition = preload("uid://kve6fdd5jbes") # barbarian_definition.tres
const FIREBALL: PackedScene = preload("uid://c4jq7s82wru52") # fire_projectile.tscn
const GUARD_SOUND: AudioStream = preload("uid://doay56c5x3rwr") # sword_clash_2.wav
const SERIALIZED_ODDS: String = "user://enemy_guard_odds.tres"
const ROLL_SEED: int = 725
const TEST_HEIGHT: float = 20.0

var _defender: HumanoidEnemy
var _shooter: HumanoidEnemy
var _guard: EnemyGuardController
var _probe: Hitbox
var _defense_results: Array[HitResult] = []


func run_tests() -> void:
	var was_paused: bool = get_tree().paused
	get_tree().paused = false
	_test_serialized_odds()
	_add_solid(Vector3(0.0, TEST_HEIGHT - 0.5, 0.0), Vector3(24.0, 1.0, 24.0))
	var defender_definition: HumanoidEnemyDefinition = _without_parry_stun(BASE_DEFINITION)
	defender_definition.guard_arc_degrees = 90.0
	_defender = _spawn_enemy(Vector3(0.0, TEST_HEIGHT + 0.2, 0.0), defender_definition)
	_shooter = _spawn_enemy(Vector3(0.0, TEST_HEIGHT + 0.2, 4.0), _without_parry_stun(BASE_DEFINITION))
	var shooter_guard: EnemyGuardController = _shooter.get_node(^"%GuardController")
	shooter_guard.configure_odds(0.0, 0.0, 0.0)
	_shooter.remove_from_group(Groups.ENEMIES)
	_shooter.add_to_group(Groups.PLAYERS)
	_shooter.rotation.y = PI
	_guard = _defender.get_node(^"%GuardController")
	_defender.hurtbox.hit_resolved.connect(_record_defense)
	_probe = Hitbox.new()
	_probe.source_override = _shooter
	var attack: Attack = Attack.new()
	attack.damage = 2
	_probe.attack = attack.with_delivery(HitDelivery.Approach.FROM_SOURCE, _shooter)
	await _wait_for_ground()

	await _test_guard_timing()
	await _test_melee_response()
	_test_rolls()
	_test_contact_resolution()
	_test_swing_contacts()
	await _test_return_to_shooter()
	await _test_reflected_wall_contact()
	await _test_reflection_after_source_exit()

	_probe.free()
	get_tree().paused = was_paused
	print("Enemy guard test completed")


#region Fixture
func _test_serialized_odds() -> void:
	var definition: HumanoidEnemyDefinition = HumanoidEnemyDefinition.new()
	assert(definition.guard_arc_degrees == 120.0, "Default guard arc changed in " + name)
	assert(definition.block_chance_percent == 0.0, "Enemy block requires opt-in in " + name)
	assert(definition.parry_chance_percent == 0.0 and definition.projectile_deflect_chance_percent == 0.0, "Default special odds changed in " + name)
	definition.guard_arc_degrees = 180.0
	definition.block_chance_percent = 44.5
	definition.parry_chance_percent = 80.25
	definition.projectile_deflect_chance_percent = 72.75
	assert(ResourceSaver.save(definition, SERIALIZED_ODDS) == OK, "Could not save test odds in " + name)
	var loaded: HumanoidEnemyDefinition = ResourceLoader.load(SERIALIZED_ODDS, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert(loaded and loaded.block_chance_percent == 44.5, "Saved block chance changed in " + name)
	assert(loaded.parry_chance_percent == 80.25 and loaded.projectile_deflect_chance_percent == 72.75, "Saved special odds changed in " + name)
	assert(loaded.guard_arc_degrees == 180.0, "Saved guard arc changed in " + name)
	var preview: HumanoidEnemy = ENEMY.instantiate()
	preview.definition = loaded
	assert(preview._get_configuration_warnings().size() == 2, "Missing over-budget guard warnings in " + name)
	preview.free()


## Guard checks expect parried attackers to keep swinging, parry stun is covered by test_parry_stun
func _without_parry_stun(definition: HumanoidEnemyDefinition) -> HumanoidEnemyDefinition:
	var isolated: HumanoidEnemyDefinition = definition.duplicate()
	isolated.attack = definition.attack.duplicate()
	isolated.attack.parried_status = null
	return isolated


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
	for frame: int in 90:
		if _defender.is_on_floor() and _shooter.is_on_floor():
			return
		await get_tree().physics_frame
	assert(_defender.is_on_floor() and _shooter.is_on_floor(), "Enemy guard fixture did not land in " + name)


func _record_defense(result: HitResult) -> void:
	_defense_results.append(result)


func _contact_probe() -> HitResult:
	_defender.health.disable_invulnerability()
	_defender.hurtbox.area_entered.emit(_probe)
	return _defense_results[-1]
#endregion


#region Guard Timing
func _test_guard_timing() -> void:
	_guard.configure_odds(100.0, 0.0, 0.0)
	var perception: PerceptionSystem = _defender.perception_system
	var animation: AnimationController = _defender.get_node(^"%AnimationController")
	_shooter.position.z = 1.0
	perception.report_hit(_shooter)
	_shooter.position.z = 4.0
	assert(not _guard.guard_cue.visible and animation.can_start_exclusive_action(), "Nearby threat started guard in " + name)

	_shooter.position.z = -4.0
	assert(_contact_probe().outcome == HitResult.Outcome.HIT, "Guard stopped a rear hit in " + name)
	_shooter.position = _defender.position + Vector3(4.0, 0.0, 3.0)
	assert(_contact_probe().outcome == HitResult.Outcome.HIT, "Narrow variant guard stopped a hit outside its arc in " + name)
	_shooter.position.x = 0.0
	_shooter.position.z = 0.0
	assert(_contact_probe().outcome == HitResult.Outcome.HIT, "Guard stopped a hit with no horizontal direction in " + name)
	_shooter.position.z = 4.0
	_probe.attack.unblockable = true
	assert(_contact_probe().outcome == HitResult.Outcome.HIT, "Guard stopped an unblockable hit in " + name)
	_probe.attack.unblockable = false
	_defender.position.y = TEST_HEIGHT + 1.0
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert(not _defender.is_on_floor(), "Airborne fixture did not leave ground in " + name)
	assert(_contact_probe().outcome == HitResult.Outcome.HIT, "Airborne enemy defended in " + name)

	await _wait_for_ground()
	var melee: MeleeCombatController = _defender.melee_combat_controller
	assert(melee.try_attack(), "Fixture could not commit enemy melee in " + name)
	assert(_contact_probe().outcome == HitResult.Outcome.HIT, "Enemy defended during committed melee in " + name)
	while animation.is_action_running(AnimKeys.MELEE):
		await get_tree().physics_frame
	assert(not _guard.guard_cue.visible, "Enemy attack recovery started guard in " + name)
	_defender.health.reset()


func _test_melee_response() -> void:
	var melee: MeleeCombatController = _shooter.melee_combat_controller
	var attacks: AttackComponent = _shooter.get_node(^"%AttackComponent")
	var animation: AnimationController = _shooter.get_node(^"%AnimationController")
	_shooter.position.z = 1.25
	assert(melee.try_attack(), "Could not commit interrupted fixture swing in " + name)
	assert(not _guard.guard_cue.visible, "Swing windup raised guard in " + name)
	melee.interrupt_attack()
	assert(not _guard.guard_cue.visible and _guard.cue_timer.is_stopped(), "Interrupted swing triggered guard feedback in " + name)

	var sounds: Array[AudioStream] = []
	var record_sound: Callable = func(sound: AudioStream, bus: AudioManager.SoundBus, position: Vector3) -> void:
		if position.is_equal_approx(_defender.global_position):
			assert(bus == AudioManager.SoundBus.SFX, "Defense audio skipped SFX bus in " + name)
			sounds.append(sound)
	AudioManager.sound_played.connect(record_sound)
	var expected_outcomes: Array[HitResult.Outcome] = [HitResult.Outcome.BLOCK, HitResult.Outcome.PERFECT_BLOCK, HitResult.Outcome.HIT]
	for expected: HitResult.Outcome in expected_outcomes:
		_defender.health.reset()
		attacks.reset_cooldown()
		sounds.clear()
		var defended: bool = expected != HitResult.Outcome.HIT
		_guard.configure_odds(100.0 if defended else 0.0, 100.0 if expected == HitResult.Outcome.PERFECT_BLOCK else 0.0, 0.0)
		var result_count: int = _defense_results.size()
		assert(melee.try_attack(), "Could not commit close fixture swing in " + name)
		assert(not _guard.guard_cue.visible and sounds.is_empty(), "Guard feedback fired before contact in " + name)
		while _defense_results.size() == result_count and animation.is_action_running(AnimKeys.MELEE):
			await get_tree().physics_frame
		assert(_defense_results.size() == result_count + 1, "Authored swing missed the guard fixture in " + name)
		var result: HitResult = _defense_results[-1]
		assert(result.outcome == expected, "Authored swing resolved to the wrong outcome in " + name)
		assert(_guard.guard_cue.visible == defended, "Cue did not match the contact outcome in " + name)
		assert(sounds.size() == 1 and (sounds[0] == GUARD_SOUND) == defended, "Wrong sound at contact in " + name)
		if defended:
			assert(result.health_lost == 0 and not _defender.health.invulnerable, "Defense let damage through in " + name)
			assert(animation.is_action_running(AnimKeys.MELEE), "Defense interrupted the attacker in " + name)
			await _guard.cue_timer.timeout
			assert(not _guard.guard_cue.visible, "Guard cue stayed visible in " + name)
		else:
			assert(result.health_lost > 0, "Failed defense prevented damage in " + name)
		while animation.is_action_running(AnimKeys.MELEE):
			await get_tree().physics_frame
	AudioManager.sound_played.disconnect(record_sound)
	_shooter.position.z = 4.0
	_defender.health.reset()

	_guard.configure_odds(100.0, 0.0, 0.0)
	assert(_contact_probe().outcome == HitResult.Outcome.BLOCK, "Re-entry fixture missed its defensive contact in " + name)
	remove_child(_defender)
	add_child(_defender)
	assert(not _guard.guard_cue.visible and _guard.cue_timer.is_stopped(), "Re-entered defender kept stale feedback in " + name)
	await _wait_for_ground()
#endregion


#region Guard Odds
func _test_rolls() -> void:
	_guard.set_roll_seed(ROLL_SEED)
	_guard.configure_odds(0.0, 0.0, 100.0)
	assert(_contact_probe().outcome == HitResult.Outcome.HIT, "Zero melee odds defended a hit in " + name)

	_guard.configure_odds(50.0, 0.0, 0.0)
	var first: Array[HitResult.Outcome] = _sample_block_rolls()
	var second: Array[HitResult.Outcome] = _sample_block_rolls()
	assert(
		first == second and first.has(HitResult.Outcome.HIT) and first.has(HitResult.Outcome.BLOCK),
		"Seeded melee odds did not reproduce in " + name,
	)


func _sample_block_rolls() -> Array[HitResult.Outcome]:
	_guard.set_roll_seed(ROLL_SEED)
	_defender.health.reset()
	var outcomes: Array[HitResult.Outcome] = []
	for contact: int in 12:
		outcomes.append(_contact_probe().outcome)
	return outcomes
#endregion


#region Hit Resolution
func _test_contact_resolution() -> void:
	_guard.configure_odds(0.0, 0.0, 0.0)
	var hurtbox: Hurtbox = _defender.hurtbox
	var sources: Array[Node3D] = []
	var contacts: Array[HitResult] = []
	var record_source: Callable = func(source: Node3D) -> void:
		sources.append(source)
	var delivery: HitDelivery = _probe.attack.delivery
	var record_contact: Callable = func(_target: Node3D, contact_result: HitResult) -> void:
		contacts.append(contact_result)
	hurtbox.hit_received.connect(record_source)
	delivery.contact_resolved.connect(record_contact)
	_defender.health.enable_invulnerability()
	hurtbox.area_entered.emit(_probe)
	_defender.health.current_health = 0
	hurtbox.area_entered.emit(_probe)
	assert(sources.is_empty() and contacts == [null, null], "Rejected contact reported hit or skipped delivery notification in " + name)
	_defender.health.reset()

	var add_damage: Callable = func(context: HitContext) -> void:
		context.damage += 3
	var scale_inputs: Array[int] = []
	var scale_damage: Callable = func(context: HitContext) -> void:
		scale_inputs.append(context.damage)
		context.damage *= 2
	var avoid_damage: Callable = func(context: HitContext) -> void:
		context.avoid_damage(HitResult.Outcome.PERFECT_BLOCK)
	hurtbox.add_defense_resolver(add_damage)
	hurtbox.add_defense_resolver(add_damage)
	hurtbox.add_defense_resolver(scale_damage)
	assert(_contact_probe().health_lost == 10, "Defense pipeline lost registration order or duplicated a resolver in " + name)
	hurtbox.remove_defense_resolver(add_damage)
	assert(_contact_probe().health_lost == 4, "Removed resolver still modified damage in " + name)
	hurtbox.remove_defense_resolver(scale_damage)
	hurtbox.add_defense_resolver(avoid_damage)
	hurtbox.add_defense_resolver(scale_damage)
	var result: HitResult = _contact_probe()
	assert(result.outcome == HitResult.Outcome.PERFECT_BLOCK and result.health_lost == 0, "Terminal defense applied damage in " + name)
	assert(scale_inputs == [5, 2], "Resolver ran after a terminal defense in " + name)
	assert(sources == [_shooter, _shooter, _shooter], "Eligible hits lost attribution in " + name)
	hurtbox.remove_defense_resolver(avoid_damage)
	hurtbox.remove_defense_resolver(scale_damage)
	hurtbox.hit_received.disconnect(record_source)
	delivery.contact_resolved.disconnect(record_contact)
#endregion


#region Swing Deduplication and Parry
func _test_swing_contacts() -> void:
	var melee: MeleeCombatController = _shooter.melee_combat_controller
	var attacks: AttackComponent = _shooter.get_node(^"%AttackComponent")
	var animation: AnimationController = _shooter.get_node(^"%AnimationController")
	_guard.configure_odds(100.0, 0.0, 0.0)
	_defender.health.reset()
	attacks.reset_cooldown()
	assert(melee.try_attack(), "Fixture could not start melee in " + name)
	melee.open_attack_window()
	var result_count: int = _defense_results.size()
	_defender.hurtbox.area_entered.emit(_shooter.hitbox)
	_defender.health.disable_invulnerability()
	melee.close_attack_window()
	melee.open_attack_window()
	_defender.hurtbox.area_entered.emit(_shooter.hitbox)
	assert(_defense_results.size() == result_count + 1, "One swing hit a hurtbox more than once in " + name)
	assert(_defense_results[-1].outcome == HitResult.Outcome.BLOCK, "First swing was not blocked in " + name)
	animation.action_interrupted.disconnect(melee._on_action_ended)
	melee.interrupt_attack()
	animation.action_interrupted.connect(melee._on_action_ended)
	assert(not _shooter.hitbox.attack, "Interrupt without animation notification left contact active in " + name)

	_guard.configure_odds(100.0, 100.0, 0.0)
	attacks.reset_cooldown()
	assert(melee.try_attack(), "Fixture could not start parryable melee in " + name)
	melee.open_attack_window()
	_defender.hurtbox.area_entered.emit(_shooter.hitbox)
	assert(
		_defense_results[-1].outcome == HitResult.Outcome.PERFECT_BLOCK and _defender.health.current_health == _defender.health.max_health,
		"Parry lost block priority in " + name,
	)
	assert(_shooter.hitbox.attack and animation.is_action_running(AnimKeys.MELEE), "Parry closed the attack window in " + name)
	assert(not attacks.can_attack() and not animation.is_action_running(AnimKeys.HIT), "Parry altered attacker state in " + name)

	var secondary: HumanoidEnemy = _spawn_enemy(Vector3(6.0, TEST_HEIGHT + 0.2, 0.0), BASE_DEFINITION)
	secondary.hurtbox.area_entered.emit(_shooter.hitbox)
	assert(secondary.health.current_health < secondary.health.max_health, "One target's parry stopped damage to another in " + name)
	secondary.queue_free()
	melee.interrupt_attack()
	assert(_contact_probe().outcome == HitResult.Outcome.PERFECT_BLOCK, "Cue timer prevented a second defense in " + name)
	var defender_melee: MeleeCombatController = _defender.melee_combat_controller
	assert(defender_melee.try_attack(), "Defense feedback prevented the defender from attacking in " + name)
	defender_melee.interrupt_attack()
#endregion


#region Projectile Reflection
func _launch_fireball(knockback_speed: float = 0.0) -> Projectile:
	var attack: ProjectileAttack = ProjectileAttack.new()
	attack.damage = 5
	attack.knockback_speed = knockback_speed
	attack.hits_caster = true
	attack.projectile_speed = 15.0
	attack.projectile_lifetime = 0.18
	var projectile: Projectile = FIREBALL.instantiate()
	projectile.position = Vector3(0.0, TEST_HEIGHT + 0.55, 1.6)
	add_child(projectile)
	projectile.launch(attack, _shooter, Vector3.FORWARD, _shooter.collision_shape, [Groups.PLAYERS])
	return projectile


func _test_return_to_shooter() -> void:
	_defender.health.reset()
	_shooter.health.reset()
	_guard.configure_odds(100.0, 0.0, 100.0)
	var shooter_guard: EnemyGuardController = _shooter.get_node(^"%GuardController")
	shooter_guard.configure_odds(0.0, 0.0, 100.0)

	# Shared faction forces explicit deflector exclusion even when hits_caster is enabled
	_defender.add_to_group(Groups.PLAYERS)
	var sources: Array[Node3D] = []
	var record_source: Callable = func(source: Node3D) -> void:
		sources.append(source)
	_shooter.hurtbox.hit_received.connect(record_source)
	var shooter_x: float = _shooter.position.x
	_shooter.position.x += 0.4
	var knockback_speed: float = 8.0
	var projectile: Projectile = _launch_fireball(knockback_speed)
	var return_results: Array[HitResult] = []
	var flight_directions: Array[Vector3] = []
	var record_return: Callable = func(hit: HitResult) -> void:
		return_results.append(hit)
		flight_directions.append(-projectile.global_basis.z)
	_shooter.hurtbox.hit_resolved.connect(record_return)
	var return_overlaps: Array[int] = []
	var record_overlap: Callable = func(area: Area3D) -> void:
		return_overlaps.append(area.get_instance_id())
	_defender.hurtbox.area_entered.connect(record_overlap)
	var projectile_hitbox: Hitbox = projectile.get_node(^"%Hitbox")
	var projectile_hitbox_id: int = projectile_hitbox.get_instance_id()
	var result: HitResult = await _await_deflection(projectile)
	assert(result.outcome == HitResult.Outcome.PROJECTILE_DEFLECT and result.health_lost == 0, "Deflect lost block priority in " + name)
	assert(result.knockback_velocity == Vector3.ZERO, "Deflection applied knockback to guard in " + name)
	var defender_animation: AnimationController = _defender.get_node(^"%AnimationController")
	assert(defender_animation.can_start_exclusive_action(), "Successful deflect kept defender unable to act in " + name)
	await get_tree().physics_frame
	_defender.position.z = 2.25
	await projectile.tree_exited
	assert(return_overlaps.count(projectile_hitbox_id) >= 2, "Returned projectile missed the deflector overlap fixture in " + name)
	assert(_defender.health.current_health == _defender.health.max_health, "Reflected projectile hit its deflector in " + name)
	assert(
		_shooter.health.current_health == _shooter.health.max_health - 5 and sources == [_defender],
		"Returned projectile lost damage or credit in " + name,
	)
	assert(return_results.size() == 1, "Reflected fireball did not publish one hit in " + name)
	var return_direction: Vector3 = flight_directions[0]
	return_direction.y = 0.0
	assert(
		return_direction.x > 0.05 and return_direction.z > 0.0
		and return_results[0].knockback_velocity.is_equal_approx(return_direction.normalized() * knockback_speed),
		"Returned fireball did not push along reflected flight in " + name,
	)
	_shooter.npc_movement_controller.clear_knockback()
	_shooter.hurtbox.hit_resolved.disconnect(record_return)
	_shooter.hurtbox.hit_received.disconnect(record_source)
	_shooter.position.x = shooter_x
	_defender.hurtbox.area_entered.disconnect(record_overlap)
	_defender.position.z = 0.0
	_defender.remove_from_group(Groups.PLAYERS)


func _test_reflected_wall_contact() -> void:
	_shooter.health.reset()
	var wall: StaticBody3D = _add_solid(Vector3(0.0, TEST_HEIGHT + 0.6, 2.55), Vector3(2.0, 1.4, 0.25))
	var projectile: Projectile = _launch_fireball()
	var world_contacts: Array[Node3D] = []
	projectile.body_entered.connect(
		func(body: Node3D) -> void:
			world_contacts.append(body),
	)
	var result: HitResult = await _await_deflection(projectile)
	assert(result.outcome == HitResult.Outcome.PROJECTILE_DEFLECT, "Shot did not reach guard before return wall in " + name)
	await projectile.tree_exited
	assert(
		world_contacts.has(wall) and _shooter.health.current_health == _shooter.health.max_health,
		"Reflected projectile crossed a wall in " + name,
	)
	wall.queue_free()


func _test_reflection_after_source_exit() -> void:
	var ally: HumanoidEnemy = _spawn_enemy(Vector3(0.0, TEST_HEIGHT + 0.2, 4.0), BASE_DEFINITION)
	ally.remove_from_group(Groups.ENEMIES)
	ally.add_to_group(Groups.PLAYERS)
	var enemy_bystander: HumanoidEnemy = _spawn_enemy(Vector3(0.0, TEST_HEIGHT + 0.2, 2.9), BASE_DEFINITION)
	_shooter.position.x = 6.0
	var projectile: Projectile = _launch_fireball()
	var hitbox: Hitbox = projectile.get_node(^"%Hitbox")
	remove_child(_shooter)
	assert(hitbox.get_attributed_actor() == projectile, "Detached shooter kept projectile credit in " + name)
	_shooter.free()
	var result: HitResult = await _await_deflection(projectile)
	assert(result.outcome == HitResult.Outcome.PROJECTILE_DEFLECT, "Projectile lost deflection after source exit in " + name)
	await projectile.tree_exited
	assert(enemy_bystander.health.current_health == enemy_bystander.health.max_health, "Reflection hit the wrong faction in " + name)
	assert(ally.health.current_health == ally.health.max_health - 5, "Source exit did not reverse flight toward the source faction in " + name)


func _await_deflection(projectile: Projectile) -> HitResult:
	var result_count: int = _defense_results.size()
	while is_instance_valid(projectile) and _defense_results.size() == result_count:
		await get_tree().physics_frame
	assert(_defense_results.size() > result_count, "Projectile expired before reaching the defender in " + name)
	return _defense_results[-1]
#endregion
