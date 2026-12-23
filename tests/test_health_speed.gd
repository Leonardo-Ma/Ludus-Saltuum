extends ProjectTest

## Verifies health driven move speed: shipped curves, overrides, repeated changes and matching locomotion playback

const FROG: PackedScene = preload("uid://0i5jvhp65sfl") # frog.tscn
const ARMABEE: PackedScene = preload("uid://wdnc5s2ydfhn") # armabee.tscn
const CACTORO: PackedScene = preload("uid://bw40wiqr5830") # cactoro.tscn
const SKELETON: PackedScene = preload("uid://bgorq0jq10mcm") # skeleton.tscn
const SLIME: PackedScene = preload("uid://51ce6tr85aff") # slime.tscn
const HUMANOID: PackedScene = preload("uid://cq301lp0jblvc") # enemy_template.tscn
const BARBARIAN: HumanoidEnemyDefinition = preload("uid://kve6fdd5jbes") # barbarian_definition.tres
const SPEED_UP: StatusEffect = preload("uid://62y38laatth2") # speed_up.tres
const TOLERANCE: float = 0.001
const STEP: float = 0.01


func run_tests() -> void:
	_test_health_ratio()
	for scene: PackedScene in [FROG, ARMABEE]:
		_test_shipped_curve(scene)
		_test_speed_follows_health(scene)
	_test_repeated_changes()
	_test_max_health_change()
	_test_death_and_revive()
	_test_stacks_with_statuses()
	_test_override()
	_test_humanoid_unaffected()
	for scene: PackedScene in [FROG, ARMABEE, CACTORO, SKELETON, SLIME]:
		await _test_locomotion_playback(scene)
	print("Health speed test completed")


#region Fixture
func _spawn(scene: PackedScene, override: Curve = null) -> MonsterEnemy:
	var monster: MonsterEnemy = scene.instantiate()
	monster.health_speed_curve_override = override
	add_child(monster)
	_freeze(monster)
	return monster


func _freeze(npc: NPCEntity) -> void:
	npc.set_physics_process(false)
	npc.goap_agent.set_process(false)
	npc.perception_system.set_scanning_enabled(false)


func _create_flat_curve(multiplier: float) -> Curve:
	var curve: Curve = Curve.new()
	curve.max_value = maxf(1.0, multiplier)
	curve.add_point(Vector2(0.0, multiplier))
	return curve


func _assert_speed(npc: NPCEntity, multiplier: float, context: String) -> void:
	var expected: float = npc.npc_movement_controller.movement.speed * multiplier
	var speed: float = npc.npc_movement_controller.get_speed()
	assert(absf(speed - expected) <= TOLERANCE, "%s: speed %f instead of %f in %s" % [context, speed, expected, npc.name])
#endregion


#region Speed
func _test_health_ratio() -> void:
	var health: HealthComponent = HealthComponent.new()
	assert(is_zero_approx(health.get_health_ratio()), "Ratio without maximum health is not 0 in " + name)
	health.health = Health.new()
	add_child(health)
	assert(is_equal_approx(health.get_health_ratio(), 1.0), "Ratio at full health is not 1 in " + name)
	health.current_health = 25
	assert(is_equal_approx(health.get_health_ratio(), 0.25), "Ratio does not match health in " + name)

	# Signal fires before current health is clamped to lowered maximum
	var reported: Array[float] = []
	health.current_health = 100
	health.max_health_changed.connect(
		func(_new_max_health: int) -> void:
			reported.append(health.get_health_ratio()),
	)
	health.max_health = 50
	assert(reported == [1.0], "Ratio exceeded 1 while maximum health dropped in " + name)
	health.free()


## Barely noticeable from 70% to 50%, strong below 50%
func _test_shipped_curve(scene: PackedScene) -> void:
	var monster: MonsterEnemy = scene.instantiate()
	var curve: Curve = monster.definition.health_speed_curve
	var expected: Dictionary[float, float] = { 0.0: 0.4, 0.25: 0.675, 0.5: 0.95, 0.6: 0.975, 0.7: 1.0, 1.0: 1.0 }
	for ratio: float in expected:
		assert(absf(curve.sample(ratio) - expected[ratio]) <= TOLERANCE, "Curve changed at ratio %f in %s" % [ratio, monster.name])
	var previous: float = curve.sample(0.0)
	for step: int in range(1, 101):
		var multiplier: float = curve.sample(step / 100.0)
		assert(multiplier >= previous - TOLERANCE, "Losing health raised speed at %d%% in %s" % [step, monster.name])
		previous = multiplier
	monster.free()


func _test_speed_follows_health(scene: PackedScene) -> void:
	var monster: MonsterEnemy = _spawn(scene)
	var curve: Curve = monster.definition.health_speed_curve
	_assert_speed(monster, 1.0, "Full health")
	var hit: Attack = Attack.new()
	hit.damage = 11
	monster.health.take_damage(hit)
	assert(monster.health.current_health == 10, "Fixture hit did not land in " + monster.name)
	for health: int in [10, 7, 1, 12, 21]:
		monster.health.current_health = health
		_assert_speed(monster, curve.sample(health / 21.0), "Health %d" % health)
	monster.free()


func _test_repeated_changes() -> void:
	var monster: MonsterEnemy = _spawn(FROG)
	var stats: StatsComponent = monster.get_node(^"%StatsComponent")
	for _cycle: int in 5:
		monster.health.current_health = 3
		monster.health.current_health = 2
		assert(stats._groups.size() == 1, "Damage left extra speed modifiers in " + name)
		monster.health.current_health = monster.health.max_health
		assert(stats._groups.is_empty(), "Healing kept speed modifier in " + name)
		_assert_speed(monster, 1.0, "Healed")
	monster.free()


func _test_max_health_change() -> void:
	var monster: MonsterEnemy = _spawn(FROG)
	var curve: Curve = monster.definition.health_speed_curve
	monster.health.max_health = 84
	_assert_speed(monster, curve.sample(0.25), "Raised maximum")
	monster.health.max_health = 21
	_assert_speed(monster, 1.0, "Lowered maximum")
	monster.free()


func _test_death_and_revive() -> void:
	var monster: MonsterEnemy = _spawn(FROG)
	var lethal: Attack = Attack.new()
	lethal.hitkill = true
	for _cycle: int in 2:
		monster.health.take_damage(lethal)
		monster.revive()
		_assert_speed(monster, 1.0, "Revived")
	monster.free()


func _test_stacks_with_statuses() -> void:
	var monster: MonsterEnemy = _spawn(FROG)
	var status: StatusManager = monster.get_node(^"%StatusManager")
	var slowed: float = monster.definition.health_speed_curve.sample(7.0 / 21.0)
	status.apply_status(StatusSpec.new(SPEED_UP))
	var boosted: float = monster.npc_movement_controller.get_speed_scale()
	assert(boosted > 1.0, "Fixture status did not raise speed in " + name)
	monster.health.current_health = 7
	_assert_speed(monster, boosted * slowed, "Boosted and injured")
	status.clear_temporary_statuses()
	_assert_speed(monster, slowed, "Injured after status clear")
	monster.free()


func _test_override() -> void:
	var immune: MonsterEnemy = _spawn(FROG, _create_flat_curve(1.0))
	var frenzied: MonsterEnemy = _spawn(FROG, _create_flat_curve(1.5))
	var regular: MonsterEnemy = _spawn(FROG)
	for monster: MonsterEnemy in [immune, frenzied, regular]:
		monster.health.current_health = 1
	_assert_speed(immune, 1.0, "Flat override")
	_assert_speed(frenzied, 1.5, "Raised override")
	_assert_speed(regular, regular.definition.health_speed_curve.sample(1.0 / 21.0), "Definition beside overrides")
	immune.free()
	frenzied.free()
	regular.free()


func _test_humanoid_unaffected() -> void:
	var humanoid: HumanoidEnemy = HUMANOID.instantiate()
	humanoid.definition = BARBARIAN
	add_child(humanoid)
	_freeze(humanoid)
	humanoid.health.current_health = 1
	_assert_speed(humanoid, 1.0, "Humanoid without curve")
	humanoid.free()
#endregion


#region Animation
## Only moving clip slows down, also when injury starts while direction stays same
func _test_locomotion_playback(scene: PackedScene) -> void:
	var monster: MonsterEnemy = _spawn(scene)
	var tree: AnimationTree = monster.get_node(^"%AnimationTree")
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var movement: NPCMovementController = monster.npc_movement_controller
	var standing: String = "parameters/body/standing/"

	movement.movement_direction_changed.emit(Vector2(0.0, 1.0), 1.0)
	tree.advance(0.0)
	assert(absf(_measure_rate(tree, standing + "move/clip") - 1.0) <= TOLERANCE, "Healthy gait is not full speed in " + monster.name)

	monster.health.current_health = 7
	# stat_changed flushes deferred
	await get_tree().process_frame
	var slowed: float = movement.get_speed_scale()
	assert(slowed < 1.0, "Fixture injury did not slow " + monster.name)
	assert(absf(_measure_rate(tree, standing + "move/clip") - slowed) <= TOLERANCE, "Gait does not match injured speed in " + monster.name)

	movement.movement_direction_changed.emit(Vector2.ZERO, 0.0)
	tree.advance(0.0)
	assert(absf(_measure_rate(tree, standing + "0") - 1.0) <= TOLERANCE, "Injury slowed idle in " + monster.name)

	movement.movement_direction_changed.emit(Vector2(0.0, 1.0), 1.0)
	var lethal: Attack = Attack.new()
	lethal.hitkill = true
	monster.health.take_damage(lethal)
	tree.advance(0.0)
	assert(absf(_measure_rate(tree, "parameters/body/dead") - 1.0) <= TOLERANCE, "Injury slowed death in " + monster.name)
	monster.free()


## Clip seconds played per real second
func _measure_rate(tree: AnimationTree, node_path: String) -> float:
	var position_path: StringName = StringName(node_path + "/current_position")
	tree.advance(STEP)
	var before: float = tree.get(position_path)
	tree.advance(STEP)
	var after: float = tree.get(position_path)
	return (after - before) / STEP
#endregion
