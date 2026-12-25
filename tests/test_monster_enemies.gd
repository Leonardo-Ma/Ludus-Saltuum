extends ProjectTest

## Exercises imported monster animation and combat through placeable scenes

const BUNNY: PackedScene = preload("uid://sbr5wbcqa0pd") # bunny.tscn
const CACTORO: PackedScene = preload("uid://bw40wiqr5830") # cactoro.tscn
const DINO: PackedScene = preload("uid://w8wt0va6yzhl") # dino.tscn
const FROG: PackedScene = preload("uid://zi5jvhp65sfl") # frog.tscn
const NINJA: PackedScene = preload("uid://2flyiiitgtsy") # ninja.tscn
const ORC: PackedScene = preload("uid://4av4vqdu7hp3") # orc.tscn
const SKELETON: PackedScene = preload("uid://bgorq0jq10mcm") # skeleton.tscn
const SLIME: PackedScene = preload("uid://51ce6tr85aff") # slime.tscn
const ARMABEE: PackedScene = preload("uid://wdnc5s2ydfhn") # armabee.tscn
const DRAGON: PackedScene = preload("uid://z2yj3vpts60s") # dragon.tscn
const GOLELING: PackedScene = preload("uid://d022kmomylci") # goleling.tscn
const SQUIDLE: PackedScene = preload("uid://ufikh38qgxw1") # squidle.tscn
## Covers whole retreat at injured speed
const FLEE_MAX_TICKS: int = 1800


class CombatTarget extends CharacterBody3D:
	var health: HealthComponent


func run_tests() -> void:
	var was_paused: bool = get_tree().paused
	get_tree().paused = false

	for scene: PackedScene in [FROG, ARMABEE, SKELETON, SLIME]:
		_test_instance_stats(scene)
	_test_placement_overrides(FROG)
	for scene: PackedScene in [FROG, ARMABEE]:
		await _test_navigation_speed_follows_modifiers(scene)
	_test_slime_facing()
	for scene: PackedScene in [BUNNY, CACTORO, DINO, FROG, NINJA, ORC, ARMABEE, DRAGON, GOLELING, SQUIDLE]:
		await _test_animations(scene)
	await _test_animations(SKELETON, ^"SkeletonArmature/Skeleton3D")
	await _test_animations(SLIME, ^"Armature/Skeleton3D", &"Hand.L")

	_add_arena()
	for scene: PackedScene in [FROG, ARMABEE]:
		await _test_gait_follows_body(scene)
	await _test_knockback_route_recovery()
	await _test_hover_knockback_on_slopes()
	var target: CombatTarget = _add_target()
	await _test_pursuit(FROG, target, false)
	await _test_pursuit(ARMABEE, target, true)
	await _test_pursuit(SKELETON, target, false)
	await _test_pursuit(SLIME, target, false)
	await _test_flee_at_navmesh_edge(FROG, target)
	await _test_flee_at_navmesh_edge(ARMABEE, target)
	await _test_flee_between_enemies(target)
	_test_flee_waits_for_all_threats(target)

	get_tree().paused = was_paused
	print("Monster enemy test completed")


#region Instance Stats
func _test_instance_stats(scene: PackedScene) -> void:
	var first: MonsterEnemy = scene.instantiate()
	var second: MonsterEnemy = scene.instantiate()
	add_child(first)
	add_child(second)
	var first_attack: AttackComponent = first.get_node(^"%AttackComponent")
	var second_attack: AttackComponent = second.get_node(^"%AttackComponent")

	# Resources, not cached stat values, so sharing cannot hide behind StatsComponent
	var second_movement: Movement = second.npc_movement_controller.movement
	var speed: float = second_movement.speed
	first.health.take_damage(first_attack.get_effective_attack())
	first_attack.attack.damage = 15
	first.npc_movement_controller.movement.speed = 5.0
	assert(second.health.current_health == 21 and second_attack.get_effective_attack().damage == 20, "Monster combat state was shared in " + name)
	assert(second_movement.speed == speed and first.definition.movement.speed == speed, "Monster movement settings were shared in " + name)
	assert(
		first.health.health != second.health.health and first.health.health != first.definition.health,
		"Monster health resource was shared in " + name,
	)
	first.free()
	second.free()


## Placement overrides win over definition, empty overrides fall back to it
func _test_placement_overrides(scene: PackedScene) -> void:
	var defaults: MonsterEnemy = scene.instantiate()
	var overridden: MonsterEnemy = scene.instantiate()
	var ai_override: AIConfig = defaults.definition.ai_config.duplicate()
	var perception_override: PerceptionConfig = PerceptionConfig.new()
	overridden.ai_config_override = ai_override
	overridden.perception_config_override = perception_override
	add_child(defaults)
	add_child(overridden)

	assert(
		defaults.ai_config == defaults.definition.ai_config and defaults.perception_system.config == defaults.definition.perception_config,
		"Monster ignored its definition AI or perception in " + name,
	)
	assert(
		overridden.ai_config == ai_override and overridden.perception_system.config == perception_override,
		"Placement override lost to definition in " + name,
	)
	defaults.free()
	overridden.free()


## Avoidance max speed follows effective speed, statuses included
func _test_navigation_speed_follows_modifiers(scene: PackedScene) -> void:
	var monster: MonsterEnemy = scene.instantiate()
	add_child(monster)
	var stats: StatsComponent = monster.get_node(^"%StatsComponent")
	var navigation: NavigationAgent3D = monster.get_node(^"%NavigationAgent3D")
	var base_speed: float = monster.definition.movement.speed
	var haste: Array[StatModifier] = [StatModifier.create(StatModifier.Stat.MOVE_SPEED, StatModifier.Operation.MULTIPLY, 2.0)]

	var handle: int = stats.add_modifier_group(haste, 1)
	# stat_changed flushes deferred
	await get_tree().process_frame
	assert(is_equal_approx(navigation.max_speed, base_speed * 2.0), "Avoidance speed ignored speed modifier in " + monster.name)
	stats.remove_modifier_group(handle)
	await get_tree().process_frame
	assert(is_equal_approx(navigation.max_speed, base_speed), "Avoidance speed kept removed modifier in " + monster.name)
	monster.free()
#endregion


#region Animation
func _test_slime_facing() -> void:
	var slime: NPCEntity = SLIME.instantiate()
	add_child(slime)
	var visual: Node3D = slime.get_node(^"%Visual")
	var rig: Skeleton3D = visual.get_node(^"Armature/Skeleton3D")
	var head: Vector3 = rig.get_bone_global_pose(rig.find_bone(&"Head")).origin
	var left_eye: Vector3 = rig.get_bone_global_pose(rig.find_bone(&"LeftEye")).origin
	var right_eye: Vector3 = rig.get_bone_global_pose(rig.find_bone(&"RightEye")).origin
	var face_direction: Vector3 = rig.global_basis * (left_eye.lerp(right_eye, 0.5) - head)
	var strike_offset: Vector3 = slime.melee_combat_controller.ground_shape.global_position - slime.global_position
	slime.free()
	assert(face_direction.z > 0.0 and strike_offset.z > 0.0, "Slime visual and melee shape must face +Z in " + name)


func _test_animations(scene: PackedScene, rig_path: NodePath = ^"CharacterArmature/Skeleton3D", idle_bone: StringName = &"Head") -> void:
	var monster: NPCEntity = scene.instantiate()
	var visual: Node3D = monster.get_node(^"%Visual")
	var tree: AnimationTree = monster.get_node(^"%AnimationTree")
	var animation: AnimationController = monster.get_node(^"%AnimationController")
	var melee: MeleeCombatController = monster.melee_combat_controller
	var attack_component: AttackComponent = monster.get_node(^"%AttackComponent")
	var player: AnimationPlayer = tree.get_node(tree.anim_player)
	var skeleton: Skeleton3D = visual.get_node(rig_path)
	var bone: int = skeleton.find_bone(idle_bone)
	var imported_pose: Transform3D = skeleton.get_bone_pose(bone)
	assert(monster.is_editable_instance(visual), "Imported rig is hidden in editor for " + monster.name)
	assert(player.has_animation(&"RESET"), "Missing imported rest pose in " + monster.name)
	assert(player.has_animation_library(&"melee_cues"), "Melee cue library missing from authored scene in " + monster.name)
	_test_melee_cue_paths(tree, player, melee)

	var graph: AnimationNodeBlendTree = tree.tree_root
	var body: AnimationNodeStateMachine = graph.get_node(AnimParams.BODY)
	var death: AnimationNodeAnimation = body.get_node(AnimParams.DEAD)
	assert(player.has_animation(death.animation), "Death clip missing from imported player in " + monster.name)
	var standing: AnimationNodeBlendSpace2D = body.get_node(&"standing")
	var move: AnimationNodeBlendTree = standing.get_blend_point_node(standing.find_blend_point_by_name(AnimParams.MOVE))
	var locomotion_clips: Array[AnimationNodeAnimation] = [standing.get_blend_point_node(0), move.get_node(&"clip")]
	for clip: AnimationNodeAnimation in locomotion_clips:
		assert(player.has_animation(clip.animation), "Locomotion clip missing from imported player in " + monster.name)
		assert(clip.use_custom_timeline and clip.loop_mode == Animation.LOOP_LINEAR, "Locomotion clip does not loop in " + monster.name)

	add_child(monster)
	monster.set_physics_process(false)
	monster.goap_agent.set_process(false)
	assert(melee and melee.attack_started.is_connected(monster.perception_system.report_attack), "Melee perception wiring missing in " + monster.name)
	var expected_speed: float = 4.0 if monster.motion_mode == CharacterBody3D.MOTION_MODE_FLOATING else 3.5
	var navigation: NavigationAgent3D = monster.get_node(^"%NavigationAgent3D")
	assert(monster.npc_movement_controller.get_speed() == expected_speed, "Monster default speed changed in " + monster.name)
	assert(navigation.max_speed == expected_speed, "Monster avoidance speed changed in " + monster.name)
	var attack: Attack = attack_component.get_effective_attack()
	assert(monster.health.current_health == 21 and attack.damage == 20, "Monster default combat stats changed in " + monster.name)
	assert(monster.collision_layer == 4 and monster.collision_mask == 11, "Wrong body collision filters in " + monster.name)
	assert(melee.ground_shape.disabled, "Melee shape starts active in " + monster.name)
	var healthbar: WorldHealthbar = monster.get_node(^"HealthbarBillboard")
	var healthbar_viewport: SubViewport = healthbar.healthbar.get_viewport()
	assert(healthbar.texture is ViewportTexture, "Health bar viewport texture missing in " + monster.name)
	assert(healthbar.texture.get_size() == Vector2(healthbar_viewport.size), "Health bar texture missed its viewport in " + monster.name)

	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	tree.advance(0.0)
	tree.advance(0.25)
	assert(not imported_pose.is_equal_approx(skeleton.get_bone_pose(bone)), "Idle clip did not pose imported rig in " + monster.name)

	for strike: int in 2:
		assert(melee.try_attack(), "Melee rejected in " + monster.name)
		assert(monster.hitbox.attack == null, "Melee exposed damage during windup in " + monster.name)
		tree.advance(0.02)
		var playback: AnimationNodeStateMachinePlayback = tree.get(AnimParams.action_playback(AnimationActionDefinition.Layer.FULL_BODY))
		var strikes: AnimationNodeStateMachine = graph.get_node(AnimParams.actions_name(AnimationActionDefinition.Layer.FULL_BODY))
		var composite: AnimationNodeBlendTree = strikes.get_node(playback.get_current_node())
		var motion: AnimationNodeAnimation = composite.get_node(AnimParams.CLIP)
		var cue: AnimationNodeAnimation = composite.get_node(AnimParams.CUE)
		var motion_duration: float = player.get_animation(motion.animation).length
		var contact: Animation = player.get_animation(cue.animation)
		assert(is_equal_approx(motion_duration, contact.length), "Melee cues out of sync with imported clip in " + monster.name)
		var contact_end: float = contact.track_get_key_time(0, 1)
		var midpoint: float = (contact.track_get_key_time(0, 0) + contact_end) * 0.5
		tree.advance(attack.rate * midpoint / motion_duration)
		await get_tree().process_frame
		assert(not melee.ground_shape.disabled and monster.hitbox.attack.get_definition() == attack, "Melee missed contact in " + monster.name)
		if strike == 0 and not animation.has_action(AnimKeys.Action.HIT):
			melee.interrupt_attack()
			assert(not animation.is_action_running(AnimKeys.Action.MELEE), "Interruption retained melee playback in " + monster.name)
			assert(monster.hitbox.attack == null, "Interruption retained damage in " + monster.name)
			tree.advance(0.01)
		else:
			if strike == 0:
				var hit: Attack = Attack.new()
				hit.damage = 1
				monster.health.take_damage(hit)
				tree.advance(0.01)
				assert(
					animation.is_action_running(AnimKeys.Action.HIT) and tree.get(&"parameters/reaction/active"),
					"Damage did not start hit reaction in " + monster.name,
				)
				assert(
					animation.is_action_running(AnimKeys.Action.MELEE) and monster.hitbox.attack != null,
					"Hit interrupted melee contact in " + monster.name,
				)
			var recovery: float = (contact_end + motion_duration) * 0.5
			tree.advance(attack.rate * (recovery - midpoint) / motion_duration)
			await get_tree().process_frame
			assert(melee.ground_shape.disabled and monster.hitbox.attack == null, "Closing key missed recovery in " + monster.name)
		tree.advance(attack.rate)
		await get_tree().process_frame
		assert(melee.ground_shape.disabled and monster.hitbox.attack == null, "Interrupted or completed melee left attack armed in " + monster.name)
		assert(not tree.get(&"parameters/full_body/active"), "Interrupted or completed melee clip stayed active in " + monster.name)
		attack_component.reset_cooldown()
	monster.free()


func _test_melee_cue_paths(tree: AnimationTree, player: AnimationPlayer, melee: MeleeCombatController) -> void:
	var graph: AnimationNodeBlendTree = tree.tree_root
	var animation_root: Node3D = tree.get_node(tree.root_node)
	var strikes: AnimationNodeStateMachine = graph.get_node(AnimParams.actions_name(AnimationActionDefinition.Layer.FULL_BODY))

	for state: StringName in [&"strike", &"alternate_strike"]:
		if not strikes.has_node(state):
			continue
		var composite: AnimationNodeBlendTree = strikes.get_node(state)
		var cue: AnimationNodeAnimation = composite.get_node(AnimParams.CUE)
		var blend: AnimationNodeAdd2 = composite.get_node(AnimParams.CONTACT)
		var contact: Animation = player.get_animation(cue.animation)
		var track_path: NodePath = contact.track_get_path(0)
		assert(
			blend.filter_enabled and blend.is_path_filtered(track_path),
			"%s melee filter excludes %s track %s" % [melee.owner.name, cue.animation, track_path],
		)
		assert(animation_root.get_node(track_path) == melee, "%s melee cue %s targets the wrong node" % [melee.owner.name, cue.animation])
#endregion


#region Pursuit and Damage
## Held body blends to idle while its route stays active, injured body keeps full gait at slower playback
func _test_gait_follows_body(scene: PackedScene) -> void:
	var monster: MonsterEnemy = scene.instantiate()
	monster.position = Vector3(5.0, 0.8, -4.0)
	add_child(monster)
	monster.goap_agent.set_process(false)
	monster.perception_system.set_scanning_enabled(false)
	var movement: NPCMovementController = monster.npc_movement_controller
	var tree: AnimationTree = monster.get_node(^"%AnimationTree")
	var blend_path: StringName = AnimParams.blend_position(&"standing")
	for tick: int in 15:
		await get_tree().physics_frame
		if movement.request_target(Vector3(-5.0, 0.0, -4.0), false):
			break
	await _await_physics_ticks(20)
	var gait: Vector2 = tree.get(blend_path)
	assert(gait.is_equal_approx(Vector2(0.0, 1.0)), "Free body did not play full gait in " + monster.name)

	monster.axis_lock_linear_x = true
	monster.axis_lock_linear_z = true
	await _await_physics_ticks(5)
	var held_gait: Vector2 = tree.get(blend_path)
	assert(movement.has_route() and not movement.get_desired_direction().is_zero_approx(), "Held fixture lost its route in " + monster.name)
	assert(held_gait.is_zero_approx(), "Held body kept walking in place in " + monster.name)

	monster.axis_lock_linear_x = false
	monster.axis_lock_linear_z = false
	monster.health.current_health = 7
	await _await_physics_ticks(20)
	var injured_gait: Vector2 = tree.get(blend_path)
	var playback_speed: float = tree.get(AnimParams.locomotion_speed(&"standing"))
	assert(movement.get_speed_scale() < 1.0, "Fixture injury did not slow " + monster.name)
	assert(injured_gait.is_equal_approx(Vector2(0.0, 1.0)), "Injury slowed gait twice in " + monster.name)
	assert(is_equal_approx(playback_speed, movement.get_speed_scale()), "Playback ignored injured speed in " + monster.name)
	monster.free()


func _await_physics_ticks(ticks: int) -> void:
	for _tick: int in ticks:
		await get_tree().physics_frame


func _test_knockback_route_recovery() -> void:
	var monster: NPCEntity = ARMABEE.instantiate()
	monster.position = Vector3(0.0, 0.8, -4.0)
	add_child(monster)
	monster.goap_agent.set_process(false)
	monster.perception_system.set_scanning_enabled(false)
	var movement: HoverMovementController = monster.npc_movement_controller
	var agent: NavigationAgent3D = monster.get_node(^"%NavigationAgent3D")
	var destination: Vector3 = Vector3(-5.0, 0.0, -4.0)
	for tick: int in 15:
		await get_tree().physics_frame
		if movement.request_target(destination, false):
			break
	await get_tree().physics_frame
	assert(movement.has_route() and movement.get_desired_direction().x < 0.0, "NPC fixture did not start a route in " + name)

	var start: Vector3 = monster.global_position
	var attacker: Node3D = Node3D.new()
	add_child(attacker)
	attacker.global_position = start + Vector3.BACK + Vector3.UP
	var attack: Attack = Attack.new()
	attack.damage = 1
	attack.knockback_speed = 8.0
	var contact: Hitbox = create_contact_probe(attacker)
	contact.attack = attack.with_delivery(HitDelivery.Approach.FROM_SOURCE, attacker)
	monster.hurtbox.area_entered.emit(contact)
	await get_tree().physics_frame
	assert(movement.has_knockback() and movement.get_desired_direction() == Vector3.ZERO, "NPC kept steering during knockback in " + name)
	assert(movement.has_route() and not movement.is_navigation_finished(), "Knockback finished the NPC route in " + name)
	assert(monster.global_position.z < start.z and is_equal_approx(monster.global_position.x, start.x), "NPC did not move along knockback in " + name)

	for tick: int in 18:
		if not movement.has_knockback():
			break
		await get_tree().physics_frame
	assert(not movement.has_knockback() and movement.get_desired_direction() == Vector3.ZERO, "NPC resumed steering before push ended in " + name)
	var displaced: Vector3 = monster.global_position
	assert(is_equal_approx(displaced.y, movement.hover_height), "Knockback changed hover height in " + name)
	await get_tree().physics_frame
	var path: PackedVector3Array = agent.get_current_navigation_path()
	assert(not path.is_empty() and is_equal_approx(path[0].z, displaced.z), "NPC did not replan from displaced position in " + name)
	assert(
		movement.get_desired_direction().x < 0.0 and movement.get_desired_direction().z > 0.0,
		"NPC did not resume toward its retained destination in " + name,
	)
	contact.free()
	attacker.free()
	monster.free()


func _test_hover_knockback_on_slopes() -> void:
	var slope: StaticBody3D = StaticBody3D.new()
	slope.position = Vector3.UP * 30.0
	slope.rotation.z = PI / 9.0
	var surface: CollisionShape3D = _add_box(slope, Vector3(8.0, 0.2, 8.0))
	add_child(slope)

	var monster: NPCEntity = ARMABEE.instantiate()
	monster.position = slope.position + Vector3.UP
	add_child(monster)
	monster.set_physics_process(false)
	monster.goap_agent.set_process(false)
	monster.perception_system.set_scanning_enabled(false)
	var movement: HoverMovementController = monster.npc_movement_controller
	for side: float in [1.0, -1.0]:
		var normal: Vector3 = surface.global_basis.y * side
		monster.global_position = slope.global_position + normal * 0.6 - monster.collision_shape.position
		await get_tree().physics_frame
		var delta: float = monster.get_physics_process_delta_time()
		monster.velocity = Vector3.DOWN * side * 30.0
		movement.apply_knockback(Vector3.RIGHT * side * 8.0)
		movement.apply_knockback_to_motion(Vector3.ZERO)
		movement.slide_body()
		assert(monster.is_on_wall() and monster.get_wall_normal().dot(normal) > 0.99, "Hover did not contact the sloped surface in " + name)
		movement.finish_knockback_step(delta)
		movement.apply_knockback_to_motion(Vector3.ZERO)
		var expected_speed: float = 8.0 - movement.movement.knockback_deceleration * delta
		assert(is_equal_approx(monster.velocity.x * side, expected_speed), "Sloped floor or ceiling removed hover knockback in " + name)
		movement.clear_knockback()

	monster.free()
	slope.free()


func _test_pursuit(scene: PackedScene, target: CombatTarget, flying: bool) -> void:
	target.health.reset()
	var monster: NPCEntity = scene.instantiate()
	monster.position = Vector3(0, 0.65, -4)
	add_child(monster)
	var melee: MeleeCombatController = monster.melee_combat_controller
	var attack_component: AttackComponent = monster.get_node(^"%AttackComponent")

	var initial_health: int = target.health.current_health
	for frame: int in 360:
		await get_tree().physics_frame
		if target.health.current_health < initial_health:
			break

	assert(monster.perception_system.known_entities.has(target), "Pursuit did not detect its target in " + monster.name)
	assert(
		target.health.current_health == initial_health - attack_component.get_effective_attack().damage,
		"Pursuit did not land a melee hit in " + monster.name,
	)
	assert(monster.position.z > -2.0, "Monster did not navigate to target in " + monster.name)
	if flying:
		var movement: HoverMovementController = monster.npc_movement_controller
		assert(is_equal_approx(monster.position.y, movement.hover_height), "Flying monster did not hold altitude in " + monster.name)
	else:
		assert(monster.is_on_floor(), "Ground monster did not land in " + monster.name)

	var lethal: Attack = Attack.new()
	lethal.hitkill = true
	monster.health.take_damage(lethal)
	assert(not melee.try_attack() and not monster.hitbox.attack, "Death left melee active in " + monster.name)
	monster.revive()
	assert(monster.health.current_health == monster.health.max_health, "Revival did not restore health in " + monster.name)
	assert(melee.try_attack(), "Revival left melee blocked in " + monster.name)
	monster.free()


func _test_flee_at_navmesh_edge(scene: PackedScene, target: CombatTarget) -> void:
	target.position = Vector3(4.0, 0.0, 0.0)
	target.health.reset()
	var monster: NPCEntity = scene.instantiate()
	monster.position = Vector3(10.5, 0.65, 0.0)
	add_child(monster)
	monster.health.current_health = 1
	monster.perception_system.report_hit(target)

	var skirted_edge: bool = false
	var escaped: bool = false
	for _frame: int in FLEE_MAX_TICKS:
		await get_tree().physics_frame
		if not skirted_edge and absf(monster.position.z) > 3.0:
			skirted_edge = true
			monster.health.reset()
		if monster.position.distance_to(target.position) >= BaseMemory.FLEE_SAFE_DISTANCE:
			escaped = true
			break

	var monster_name: StringName = monster.name
	monster.free()
	assert(skirted_edge and escaped, "Flee did not route around the navmesh edge and out of threat range in " + monster_name)


func _test_flee_between_enemies(target: CombatTarget) -> void:
	target.position = Vector3.RIGHT * 6.0
	var second_target: CombatTarget = _add_target()
	second_target.position = Vector3.LEFT * 9.0
	var monster: NPCEntity = FROG.instantiate()
	add_child(monster)
	monster.health.current_health = 1
	monster.perception_system.report_hit(target)
	monster.perception_system.report_hit(second_target)

	var escaped: bool = false
	for _frame: int in FLEE_MAX_TICKS:
		await get_tree().physics_frame
		var nearest_enemy: float = minf(monster.position.distance_to(target.position), monster.position.distance_to(second_target.position))
		if nearest_enemy >= BaseMemory.FLEE_SAFE_DISTANCE:
			escaped = true
			break

	monster.free()
	second_target.free()
	assert(escaped, "Flee did not find a route clear of both enemies in " + name)


func _test_flee_waits_for_all_threats(target: CombatTarget) -> void:
	target.position = Vector3.RIGHT * 5.0
	var second_target: CombatTarget = _add_target()
	second_target.position = Vector3.LEFT * 12.0
	var monster: NPCEntity = FROG.instantiate()
	add_child(monster)
	var ally: NPCEntity = FROG.instantiate()
	ally.position = Vector3.LEFT * 19.0
	add_child(ally)

	var memory: GoapMemory = monster.goap_controller
	var perception: PerceptionSystem = monster.perception_system
	var blackboard: Dictionary = memory.get_blackboard()
	monster.health.current_health = 1
	perception.report_stimulus(monster.position)
	memory._refresh_blackboard()
	assert(not blackboard[GoapKeys.Fact.NEEDS_TO_FLEE], "Generic noise triggered fleeing in " + name)

	perception.report_hit(target)
	perception.report_hit(second_target)
	ally.perception_system.report_attack()
	memory._refresh_blackboard()
	assert(blackboard[GoapKeys.Fact.NEEDS_TO_FLEE], "Nearby threat did not start fleeing in " + name)

	monster.health.reset()
	var sighting: KnownEntityData = perception.known_entities[second_target]
	sighting.last_detection_time -= perception.config.memory_duration + 1.0
	monster.position = Vector3.LEFT * 26.0
	memory._refresh_blackboard()
	assert(blackboard[GoapKeys.Fact.NEEDS_TO_FLEE], "Clearing first enemy ended retreat near second enemy in " + name)
	var threats: PackedVector3Array = blackboard[GoapKeys.Fact.FLEE_THREAT_POSITIONS]
	assert(threats.has(second_target.position), "Flee forgot an enemy's last known position in " + name)

	monster.position = Vector3.LEFT * 43.0
	memory._refresh_blackboard()
	assert(blackboard[GoapKeys.Fact.NEEDS_TO_FLEE], "Clearing enemies ended retreat near reported combat in " + name)
	monster.position = Vector3.LEFT * 49.0
	memory._refresh_blackboard()
	assert(not blackboard[GoapKeys.Fact.NEEDS_TO_FLEE], "Retreat continued after clearing every threat by 30 m in " + name)

	ally.position = monster.position
	ally.perception_system.report_attack()
	monster.health.current_health = 1
	memory._refresh_blackboard()
	assert(blackboard[GoapKeys.Fact.NEEDS_TO_FLEE], "Nearby combat did not restart retreat in " + name)
	ally.free()
	memory._refresh_blackboard()
	assert(not blackboard[GoapKeys.Fact.NEEDS_TO_FLEE], "Freed combat source kept retreat active in " + name)

	monster.free()
	second_target.free()


func _add_arena() -> void:
	var floor_body: StaticBody3D = StaticBody3D.new()
	var floor_collider: CollisionShape3D = _add_box(floor_body, Vector3(24, 1, 86))
	floor_collider.position.y = -0.5
	add_child(floor_body)

	var nav_mesh: NavigationMesh = NavigationMesh.new()
	nav_mesh.vertices = PackedVector3Array([Vector3(-11, 0, -42), Vector3(11, 0, -42), Vector3(11, 0, 42), Vector3(-11, 0, 42)])
	nav_mesh.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	var navigation: NavigationRegion3D = NavigationRegion3D.new()
	navigation.navigation_mesh = nav_mesh
	add_child(navigation)


func _add_target() -> CombatTarget:
	var target: CombatTarget = CombatTarget.new()
	target.collision_layer = 2
	target.collision_mask = 0
	target.health = HealthComponent.new()
	target.health.health = Health.new()
	target.health.health.max_health = 100
	target.health.health.health_regen = 0.0
	target.add_child(target.health)
	var target_collider: CollisionShape3D = _add_box(target, Vector3(0.55, 1.1, 0.55))
	target_collider.position.y = 0.55

	var hurtbox: Hurtbox = Hurtbox.new()
	hurtbox.health = target.health
	hurtbox.collision_layer = 0
	hurtbox.collision_mask = 32768
	hurtbox.position.y = target_collider.position.y
	var _hurt_shape: CollisionShape3D = _add_box(hurtbox, Vector3(0.55, 1.1, 0.55))
	target.add_child(hurtbox)
	hurtbox.owner = target
	target.add_to_group(Groups.PLAYERS)
	add_child(target)
	return target


func _add_box(body: CollisionObject3D, size: Vector3) -> CollisionShape3D:
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	return collision
#endregion
