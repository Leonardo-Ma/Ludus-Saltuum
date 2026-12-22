extends ProjectTest

## Verifies strike contact data on HitResult, ImpactEffectEmitter outcome mapping and VFXManager pooling [br]
## Effects are built in code, so mechanism stays tested independently of authored effect scenes, which are only checked for pooling contract

const ENEMY: PackedScene = preload("uid://cq301lp0jblvc") # enemy_template.tscn
const BASE_DEFINITION: HumanoidEnemyDefinition = preload("uid://kve6fdd5jbes") # barbarian_definition.tres
const BASE_ENEMY_ATTACK: Attack = preload("uid://cue70vb5xfvur") # base_enemy_attack.tres
const IMPACT_FIRE: PackedScene = preload("uid://rkshjkf2lfjq") # impact_fire.tscn
const FLESH_IMPACT_PROFILE: ImpactEffectProfile = preload("uid://ehw4urrr1taf") # flesh_impact_profile.tres
const WOOD_IMPACT_PROFILE: ImpactEffectProfile = preload("uid://blm4m0252udk") # wood_impact_profile.tres
const TEST_HEIGHT: float = 60.0
const EFFECT_LENGTH: float = 0.05
const TRAVEL_DIRECTION: Vector3 = Vector3(0.0, -0.5, -1.0)

var _attacker: HumanoidEnemy
var _defender: HumanoidEnemy
var _defender_emitter: ImpactEffectEmitter
var _results: Array[HitResult]
var _played_effects: Array[OneShotVFX]
var _played_scenes: Array[PackedScene]
var _finish_count: int


func run_tests() -> void:
	var was_paused: bool = get_tree().paused
	get_tree().paused = false
	_attacker = _spawn_enemy(Vector3(0.0, TEST_HEIGHT, 1.25))
	_attacker.rotation.y = PI
	_defender = _spawn_enemy(Vector3(0.0, TEST_HEIGHT, 0.0))
	var defender_guard: EnemyGuardController = _defender.get_node(^"%GuardController")
	defender_guard.configure_odds(0.0, 0.0, 0.0)
	_defender.hurtbox.hit_resolved.connect(_record_result)
	# Defender already owns emitter on its hurtbox, second one would double every effect
	_defender_emitter = _defender.get_node(^"%ImpactEffectEmitter")
	# Contact tests would otherwise leave production effect pools in VFXManager
	_defender_emitter.profile = ImpactEffectProfile.new()
	VFXManager.effect_played.connect(_record_effect)

	_test_melee_contact()
	_test_projectile_contact()
	_test_undelivered_contact()
	_test_direct_damage_contact()
	_test_shape_surface_points()
	_test_emitter_outcomes()
	await _test_pool_reuse_and_budget()
	await _test_replay_while_playing()
	_test_authored_effects()

	VFXManager.effect_played.disconnect(_record_effect)
	_attacker.queue_free()
	_defender.queue_free()
	get_tree().paused = was_paused
	print("Impact effects test completed")


#region Contact Data
func _test_melee_contact() -> void:
	var swing_shape: CollisionShape3D = _attacker.melee_combat_controller.ground_shape
	var result: HitResult = _strike(BASE_ENEMY_ATTACK.with_delivery(HitDelivery.Approach.FROM_SOURCE, _attacker), swing_shape)
	var expected_direction: Vector3 = (_defender.global_position - _attacker.global_position).normalized()
	_assert_on_hurtbox_surface(result.impact_position, swing_shape.global_position, "Melee")
	assert(result.impact_direction.is_equal_approx(expected_direction), "Melee impact does not point away from attacker in " + name)


func _test_projectile_contact() -> void:
	var swing_shape: CollisionShape3D = _attacker.melee_combat_controller.ground_shape
	var attack: Attack = BASE_ENEMY_ATTACK.with_delivery(HitDelivery.Approach.ALONG_TRAVEL, null, TRAVEL_DIRECTION.normalized())
	var result: HitResult = _strike(attack, swing_shape)
	_assert_on_hurtbox_surface(result.impact_position, swing_shape.global_position, "Projectile")
	assert(result.impact_direction.is_equal_approx(TRAVEL_DIRECTION.normalized()), "Projectile impact ignores travel in " + name)


## Hazard-like attack without delivery still lands on surface, only direction stays unknown
func _test_undelivered_contact() -> void:
	var swing_shape: CollisionShape3D = _attacker.melee_combat_controller.ground_shape
	var result: HitResult = _strike(BASE_ENEMY_ATTACK, swing_shape)
	_assert_on_hurtbox_surface(result.impact_position, swing_shape.global_position, "Undelivered")
	assert(result.impact_direction == Vector3.ZERO, "Undelivered impact reported a direction in " + name)


func _test_direct_damage_contact() -> void:
	_defender.health.reset()
	_results.clear()
	_defender.health.take_damage(BASE_ENEMY_ATTACK)
	assert(_results.size() == 1, "Direct damage result missing in " + name)
	assert(_results[0].impact_position.is_equal_approx(_get_hurtbox_center()), "Direct damage impact left hurtbox center in " + name)
	assert(_results[0].impact_direction == Vector3.ZERO, "Direct damage reported a direction in " + name)


## Delivers [param attack] through attacker hitbox with [param contact_shape] enabled, as overlap would
func _strike(attack: Attack, contact_shape: CollisionShape3D) -> HitResult:
	_defender.health.reset()
	_results.clear()
	contact_shape.disabled = false
	_attacker.hitbox.attack = attack
	_defender.hurtbox.area_entered.emit(_attacker.hitbox)
	_attacker.hitbox.attack = null
	contact_shape.disabled = true
	assert(_results.size() == 1, "Strike result missing in " + name)
	return _results[0]


func _get_hurtbox_center() -> Vector3:
	var hurtbox_shape: CollisionShape3D = _defender.hurtbox.get_node(^"CollisionShape3D")
	return hurtbox_shape.global_position


## Asserts [param point] lies on defender cylinder side facing [param contact], at contact height clamped to cylinder
func _assert_on_hurtbox_surface(point: Vector3, contact: Vector3, label: String) -> void:
	var hurtbox_shape: CollisionShape3D = _defender.hurtbox.get_node(^"CollisionShape3D")
	var cylinder: CylinderShape3D = hurtbox_shape.shape
	var to_local: Transform3D = hurtbox_shape.global_transform.affine_inverse()
	var local_point: Vector3 = to_local * point
	var local_contact: Vector3 = to_local * contact
	var point_side: Vector2 = Vector2(local_point.x, local_point.z)
	var contact_side: Vector2 = Vector2(local_contact.x, local_contact.z)
	var half_height: float = cylinder.height * 0.5
	assert(is_equal_approx(point_side.length(), cylinder.radius), label + " impact off hurtbox surface in " + name)
	assert(point_side.normalized().is_equal_approx(contact_side.normalized()), label + " impact not facing contact in " + name)
	assert(is_equal_approx(local_point.y, clampf(local_contact.y, -half_height, half_height)), label + " impact height off contact in " + name)
#endregion


#region Shape Surface
## Cylinder side is covered by strike contacts, its axis, caps and other shapes are checked directly
func _test_shape_surface_points() -> void:
	var cylinder: CylinderShape3D = CylinderShape3D.new()
	cylinder.radius = 0.5
	cylinder.height = 2.0
	var cylinder_node: CollisionShape3D = _add_shape(cylinder, Transform3D(Basis.IDENTITY, Vector3(30.0, TEST_HEIGHT, 0.0)))
	_assert_closest_point(cylinder_node, Vector3(30.0, TEST_HEIGHT + 0.3, 0.0), Vector3(30.0, TEST_HEIGHT + 0.3, -0.5), "Cylinder axis")
	_assert_closest_point(cylinder_node, Vector3(30.1, TEST_HEIGHT + 3.0, 0.0), Vector3(30.1, TEST_HEIGHT + 1.0, 0.0), "Cylinder cap")
	_assert_closest_point(cylinder_node, Vector3(32.0, TEST_HEIGHT + 3.0, 0.0), Vector3(30.5, TEST_HEIGHT + 1.0, 0.0), "Cylinder rim")
	_assert_closest_point(cylinder_node, Vector3(30.2, TEST_HEIGHT + 1.0, 0.0), Vector3(30.2, TEST_HEIGHT + 1.0, 0.0), "Cylinder point on cap")

	# Rotated a quarter turn around Z and doubled, so local axis lies along world X with radius 1
	var turned_basis: Basis = Basis(Vector3.BACK, PI * 0.5).scaled(Vector3.ONE * 2.0)
	var turned_node: CollisionShape3D = _add_shape(cylinder, Transform3D(turned_basis, Vector3(40.0, TEST_HEIGHT, 0.0)))
	_assert_closest_point(turned_node, Vector3(40.0, TEST_HEIGHT + 5.0, 0.0), Vector3(40.0, TEST_HEIGHT + 1.0, 0.0), "Turned cylinder side")

	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = 0.5
	capsule.height = 2.0
	var capsule_node: CollisionShape3D = _add_shape(capsule, Transform3D(Basis.IDENTITY, Vector3(10.0, TEST_HEIGHT, 0.0)))
	_assert_closest_point(capsule_node, Vector3(12.0, TEST_HEIGHT + 0.2, 0.0), Vector3(10.5, TEST_HEIGHT + 0.2, 0.0), "Capsule side")
	_assert_closest_point(capsule_node, Vector3(10.0, TEST_HEIGHT + 3.0, 0.0), Vector3(10.0, TEST_HEIGHT + 1.0, 0.0), "Capsule cap")
	_assert_closest_point(capsule_node, Vector3(10.0, TEST_HEIGHT + 0.2, 0.0), Vector3(10.0, TEST_HEIGHT + 0.2, -0.5), "Capsule axis")

	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(1.0, 2.0, 1.0)
	var box_node: CollisionShape3D = _add_shape(box, Transform3D(Basis.IDENTITY, Vector3(20.0, TEST_HEIGHT, 0.0)))
	_assert_closest_point(box_node, Vector3(22.0, TEST_HEIGHT + 5.0, 0.2), Vector3(20.5, TEST_HEIGHT + 1.0, 0.2), "Box corner edge")
	_assert_closest_point(box_node, Vector3(20.3, TEST_HEIGHT + 0.1, 0.0), Vector3(20.5, TEST_HEIGHT + 0.1, 0.0), "Box interior")

	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = 0.5
	var sphere_node: CollisionShape3D = _add_shape(sphere, Transform3D(Basis.IDENTITY, Vector3(50.0, TEST_HEIGHT, 0.0)))
	_assert_closest_point(sphere_node, Vector3(50.0, TEST_HEIGHT + 3.0, 0.0), Vector3(50.0, TEST_HEIGHT + 0.5, 0.0), "Sphere outside")
	_assert_closest_point(sphere_node, Vector3(50.1, TEST_HEIGHT, 0.0), Vector3(50.5, TEST_HEIGHT, 0.0), "Sphere interior")
	_assert_closest_point(sphere_node, Vector3(50.0, TEST_HEIGHT, 0.0), Vector3(50.0, TEST_HEIGHT, -0.5), "Sphere center")

	for shape_node: CollisionShape3D in [cylinder_node, turned_node, capsule_node, box_node, sphere_node]:
		shape_node.queue_free()


func _add_shape(shape: Shape3D, shape_transform: Transform3D) -> CollisionShape3D:
	var shape_node: CollisionShape3D = CollisionShape3D.new()
	shape_node.shape = shape
	shape_node.transform = shape_transform
	add_child(shape_node)
	return shape_node


func _assert_closest_point(shape_node: CollisionShape3D, point: Vector3, expected: Vector3, label: String) -> void:
	var closest: Vector3 = CollisionShapeSurface.get_closest_point(shape_node, point)
	assert(closest.is_equal_approx(expected), label + " closest point wrong in " + name)
#endregion


#region Emitter
func _test_emitter_outcomes() -> void:
	var hit_scene: PackedScene = _create_effect_scene()
	var block_scene: PackedScene = _create_effect_scene()
	var attack_scene: PackedScene = _create_effect_scene()
	var profile: ImpactEffectProfile = ImpactEffectProfile.new()
	profile.outcome_effects[HitResult.Outcome.HIT] = hit_scene
	profile.outcome_effects[HitResult.Outcome.BLOCK] = block_scene
	_defender_emitter.profile = profile
	var effect_attack: Attack = BASE_ENEMY_ATTACK.duplicate()
	effect_attack.impact_effect = attack_scene

	_assert_emitted(effect_attack, HitResult.Outcome.BLOCK, block_scene, "Mapped block outcome played wrong effect")
	_assert_emitted(effect_attack, HitResult.Outcome.PERFECT_BLOCK, null, "Unmapped outcome played an effect")
	_assert_emitted(BASE_ENEMY_ATTACK, HitResult.Outcome.HIT, hit_scene, "Surface hit effect missing for plain attack")
	_assert_emitted(effect_attack, HitResult.Outcome.HIT, attack_scene, "Attack effect did not replace surface hit")

	_defender_emitter.profile = ImpactEffectProfile.new()
	_assert_emitted(effect_attack, HitResult.Outcome.HIT, attack_scene, "Attack effect skipped on empty surface profile")
	VFXManager.clear()


## Emits [param outcome] result and asserts it played only [param expected] effect, none when null
func _assert_emitted(attack: Attack, outcome: HitResult.Outcome, expected: PackedScene, message: String) -> void:
	_played_scenes.clear()
	_defender.hurtbox.hit_resolved.emit(HitResult.new(attack, outcome, 0, Vector3.ZERO, _defender.global_position, Vector3.BACK))
	var expected_scenes: Array[PackedScene]
	if expected:
		expected_scenes.append(expected)
	assert(_played_scenes == expected_scenes, message + " in " + name)
#endregion


#region Pool
func _test_pool_reuse_and_budget() -> void:
	var scene: PackedScene = _create_effect_scene()
	var budget: int = VFXManager.MAX_ACTIVE_PER_EFFECT
	_played_effects.clear()
	for _request: int in budget + 2:
		VFXManager.play_effect(scene, Transform3D.IDENTITY)
	assert(_played_effects.size() == budget, "Effect budget exceeded in " + name)

	# Last started effect is last to return idle, so pool hands it out first
	var last_effect: OneShotVFX = _played_effects[budget - 1]
	await last_effect.finished
	var target: Transform3D = Transform3D(Basis.IDENTITY, Vector3(1.0, 2.0, 3.0))
	_played_effects.clear()
	VFXManager.play_effect(scene, target)
	assert(_played_effects.size() == 1 and _played_effects[0] == last_effect, "Finished effect not reused in " + name)
	assert(last_effect.visible, "Reused effect stayed hidden in " + name)
	assert(last_effect.global_position.is_equal_approx(target.origin), "Reused effect kept old transform in " + name)

	# Second finish proves restarted emitters report again
	await last_effect.finished
	_played_effects.clear()
	VFXManager.play_effect(scene, target)
	assert(_played_effects.size() == 1 and _played_effects[0] == last_effect, "Consecutive reuse took another instance in " + name)
	VFXManager.clear()
	assert(not is_instance_valid(last_effect) or last_effect.is_queued_for_deletion(), "Cleared pool kept instances in " + name)


## Replaying mid-cycle restarts it, so only one finished follows
func _test_replay_while_playing() -> void:
	var effect: OneShotVFX = _create_effect_scene().instantiate()
	add_child(effect)
	_finish_count = 0
	effect.finished.connect(_count_finish)
	effect.play()
	await get_tree().process_frame
	effect.play()
	await effect.finished
	await get_tree().create_timer(EFFECT_LENGTH * 2.0).timeout
	assert(_finish_count == 1, "Replay mid-cycle reported finished more than once in " + name)
	effect.queue_free()


func _count_finish() -> void:
	_finish_count += 1
#endregion


#region Authored Effects
## Every effect reachable from shipped profiles and attacks pools as OneShotVFX, its emitter checks run on entering tree
func _test_authored_effects() -> void:
	var scenes: Array[PackedScene] = [IMPACT_FIRE]
	for profile: ImpactEffectProfile in [FLESH_IMPACT_PROFILE, WOOD_IMPACT_PROFILE]:
		scenes.append_array(profile.outcome_effects.values())
	for scene: PackedScene in scenes:
		var instance: Node = scene.instantiate()
		assert(instance is OneShotVFX, scene.resource_path + " root is not OneShotVFX in " + name)
		add_child(instance)
		instance.queue_free()
#endregion


#region Fixture
func _spawn_enemy(position: Vector3) -> HumanoidEnemy:
	var enemy: HumanoidEnemy = ENEMY.instantiate()
	enemy.definition = BASE_DEFINITION
	enemy.position = position
	add_child(enemy)
	enemy.goap_agent.set_process(false)
	enemy.perception_system.set_scanning_enabled(false)
	return enemy


func _create_effect_scene() -> PackedScene:
	var root: OneShotVFX = OneShotVFX.new()
	var emitter: GPUParticles3D = GPUParticles3D.new()
	emitter.emitting = false
	emitter.amount = 1
	emitter.lifetime = EFFECT_LENGTH
	emitter.one_shot = true
	emitter.explosiveness = 1.0
	root.add_child(emitter)
	emitter.owner = root
	root.emitters = [emitter]
	var scene: PackedScene = PackedScene.new()
	scene.pack(root)
	root.free()
	return scene


func _record_result(result: HitResult) -> void:
	_results.append(result)


func _record_effect(effect: OneShotVFX, scene: PackedScene) -> void:
	_played_effects.append(effect)
	_played_scenes.append(scene)
#endregion
