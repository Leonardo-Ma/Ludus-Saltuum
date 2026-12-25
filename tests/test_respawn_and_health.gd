extends ProjectTest

## Exercises health timer restarts and respawn through player and vehicle entry points

const PLAYER_SCENE: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
const CAR_SCENE: PackedScene = preload("uid://c3c0sejgavc7h") # car.tscn
const SHRINK: StatusEffect = preload("uid://b86rvjt6lasya") # shrink.tres
const UI_SCENE: PackedScene = preload("uid://cwgqh61gpa36j") # ui.tscn
const ENEMY_SCENE: PackedScene = preload("uid://cq301lp0jblvc") # enemy_template.tscn
const MONSTER_SCENE: PackedScene = preload("uid://pw00l1dbonu4") # monster_template.tscn
const BARBARIAN_DEFINITION: HumanoidEnemyDefinition = preload("uid://kve6fdd5jbes") # barbarian_definition.tres
const MAGE_DEFINITION: HumanoidEnemyDefinition = preload("uid://bs2nf1swis8cm") # skeleton_mage_definition.tres
const FALL_DAMAGE: int = 10

var _death_count: int = 0


func run_tests() -> void:
	await _test_health()
	_test_hit_recovery_wiring()
	await _test_enemy_healthbars()

	MusicController.set_direction_enabled(false)
	MusicController.stop(0.0)

	var world: Node3D = Node3D.new()
	var player: PlayerEntity = PLAYER_SCENE.instantiate()
	player.position = Vector3(8.0, 30.0, 12.0)
	world.add_child(player)
	player.owner = world
	var car: PlayerCar = CAR_SCENE.instantiate()
	car.position = Vector3(26.0, 30.0, 12.0)
	car.gravity_scale = 0.0
	world.add_child(car)
	get_tree().root.add_child(world)
	var ui: UIView = UI_SCENE.instantiate()
	add_child(ui)
	var transitions: ScreenTransitions = ui.get_node(^"%ScreenTransitions")
	var transition: ScreenTransitionView = transitions.get_node(^"%ScreenTransitionOverlay")
	await get_tree().process_frame

	CheckpointManager.reset_checkpoint()
	ApplicationStateManager.request_play_from_save()
	# Scene loading time counts toward timers started in this frame, expiring them before physics runs
	await get_tree().process_frame
	await _test_first_death(player)
	await _test_overlapping_respawns(player, transition)
	await _test_respawn_grace(player)
	await _test_shrunk_player_falls(player)
	await _test_vehicle_falls(player, car)
	ui.queue_free()
	await get_tree().process_frame

	var checkpoint_ui: UIView = UI_SCENE.instantiate()
	await _test_checkpoint_return(player, car, checkpoint_ui)
	var checkpoint_transitions: ScreenTransitions = checkpoint_ui.get_node(^"%ScreenTransitions")
	var checkpoint_transition: ScreenTransitionView = checkpoint_transitions.get_node(^"%ScreenTransitionOverlay")
	player.respawn(1.0, player.starting_transform)
	ApplicationStateManager.request_main_menu()
	assert(not player.is_respawning and not SaveManager.is_save_blocked(), "Leaving gameplay retained a respawn in " + name)
	assert(not checkpoint_transition.visible, "Leaving gameplay retained a fade in " + name)
	checkpoint_ui.queue_free()
	player.respawn(1.0, player.starting_transform)
	assert(SaveManager.is_save_blocked(), "Respawn after main menu return did not block save in " + name)
	world.queue_free()
	await get_tree().process_frame
	assert(not SaveManager.is_save_blocked(), "Body freed during respawn kept save blocked in " + name)
	MusicController.set_direction_enabled(true)


func _test_health() -> void:
	var status_manager: StatusManager = StatusManager.new()
	add_child(status_manager)
	var component: HealthComponent = HealthComponent.new()
	component.health = Health.new()
	component.health.max_health = 20
	component.health.regen_delay = 0.2
	component.health.regen_tick_rate = 0.15
	component.health.health_regen = 20.0
	component.status_manager = status_manager
	component.hit_recovery_status = _create_invulnerability(&"test_hit_recovery", 0.15)
	add_child(component)
	component.died.connect(_on_died)
	var grace: StatusEffect = _create_invulnerability(&"test_grace", 1.0)

	status_manager.apply_status(StatusSpec.new(grace))
	var piercing: Attack = Attack.new()
	piercing.damage = 1
	piercing.pierces_invulnerability = true
	component.take_damage(piercing)
	await _wait(0.18)
	assert(component.is_invulnerable(), "Shorter hit recovery ended longer invulnerability in " + name)
	var short_grace: StatusSpec = StatusSpec.new(grace)
	short_grace.override_duration(0.1)
	status_manager.apply_status(short_grace)
	component.reset()
	assert(not component.is_invulnerable(), "Reset kept previous life invulnerability in " + name)
	status_manager.apply_status(StatusSpec.new(grace))
	await _wait(0.18)
	assert(component.is_invulnerable(), "Previous life ended new invulnerability in " + name)

	var lethal: Attack = Attack.new()
	lethal.hitkill = true
	component.take_damage(lethal)
	component.take_damage(lethal)
	assert(_death_count == 1, "Repeated lethal hits emitted death more than once in " + name)
	component.reset()
	var hit: Attack = Attack.new()
	hit.damage = 5
	component.take_damage(hit)
	assert(component.current_health == 15, "Revived health ignored immediate damage in " + name)
	await _wait(0.26)
	component.reset()
	component.take_damage(hit)
	await _wait(0.18)
	assert(component.current_health == 15, "Old regeneration tick healed a new life in " + name)

	status_manager.apply_status(short_grace)
	PauseManager.request_pause(PauseManager.Source.DEBUG, self)
	await _wait(0.4)
	assert(component.current_health == 15 and component.is_invulnerable(), "Health timers advanced while paused in " + name)
	PauseManager.release_pause(PauseManager.Source.DEBUG, self)
	await _wait(0.3)
	assert(component.current_health > 15 and not component.is_invulnerable(), "Health timers did not resume in " + name)
	component.take_damage(lethal)
	assert(_death_count == 2, "New life did not emit its own death in " + name)
	component.queue_free()
	status_manager.queue_free()


## Missing hit recovery status silently removes i-frames, HealthComponent only asserts StatusManager when one is set
func _test_hit_recovery_wiring() -> void:
	for scene: PackedScene in [PLAYER_SCENE, ENEMY_SCENE, MONSTER_SCENE]:
		var entity: AggressiveEntity = scene.instantiate()
		var health: HealthComponent = entity.get_node(^"%HealthComponent")
		assert(
			health.status_manager == entity.get_node(^"%StatusManager") and health.hit_recovery_status != null,
			"Hit recovery wiring missing in " + scene.resource_path + " for " + name,
		)
		assert(
			health.hit_recovery_status.tags.has(StatusEffect.Tag.INVULNERABLE),
			"Hit recovery not INVULNERABLE in " + scene.resource_path + " for " + name,
		)
		entity.free()


func _create_invulnerability(id: StringName, duration: float) -> StatusEffect:
	var effect: StatusEffect = StatusEffect.new()
	var tags: Array[StatusEffect.Tag] = [StatusEffect.Tag.INVULNERABLE]
	effect.id = id
	effect.type = StatusEffect.StatusType.BUFF
	effect.default_duration = duration
	effect.tags = tags
	return effect


func _test_enemy_healthbars() -> void:
	var barbarian: HumanoidEnemy = ENEMY_SCENE.instantiate()
	barbarian.definition = BARBARIAN_DEFINITION
	var mage: HumanoidEnemy = ENEMY_SCENE.instantiate()
	mage.definition = MAGE_DEFINITION
	mage.position = Vector3.RIGHT * 3.0
	add_child(barbarian)
	add_child(mage)
	barbarian.set_physics_process(false)
	mage.set_physics_process(false)

	var barbarian_billboard: Sprite3D = barbarian.get_node(^"HealthbarBillboard")
	var mage_billboard: Sprite3D = mage.get_node(^"HealthbarBillboard")
	var barbarian_bar: HealthbarView = barbarian_billboard.get_node(^"HealthbarViewport/EnemyHealthbar")
	var mage_bar: HealthbarView = mage_billboard.get_node(^"HealthbarViewport/EnemyHealthbar")
	assert(barbarian_bar.value == barbarian.health.max_health, "Barbarian bar missed initial health in " + name)
	assert(mage_bar.value == mage.health.max_health, "Mage bar missed initial health in " + name)
	var mage_viewport: SubViewport = mage_bar.get_viewport()
	var barbarian_viewport: SubViewport = barbarian_bar.get_viewport()
	mage_viewport.size.x += 1
	assert(mage_billboard.texture.get_size() == Vector2(mage_viewport.size), "Mage billboard missed its viewport in " + name)
	assert(barbarian_billboard.texture.get_size() == Vector2(barbarian_viewport.size), "Barbarian billboard missed its viewport in " + name)
	assert(barbarian_bar.shatter_overlay.material != mage_bar.shatter_overlay.material, "Enemies shared a shatter material in " + name)
	assert(not barbarian_billboard.visible and not mage_billboard.visible, "Full-health enemy exposed its bar in " + name)
	assert(barbarian_viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "Hidden enemy bar was rendering in " + name)

	var hit: Attack = Attack.new()
	hit.damage = 5
	barbarian.health.take_damage(hit)
	assert(barbarian_bar.value == barbarian.health.current_health, "Barbarian bar missed damage in " + name)
	assert(barbarian_bar.damagebar.value == barbarian.health.max_health, "Damage trail dropped immediately in " + name)
	assert(mage_bar.value == mage.health.max_health, "Barbarian damage affected mage bar in " + name)
	assert(barbarian_billboard.visible and not mage_billboard.visible, "Damage did not reveal only the affected enemy bar in " + name)
	assert(barbarian_viewport.render_target_update_mode == SubViewport.UPDATE_WHEN_VISIBLE, "Visible enemy bar was not rendering in " + name)
	await _wait(1.3)
	assert(barbarian_bar.damagebar.value == barbarian.health.current_health, "Damage trail did not catch up in " + name)
	barbarian.health.current_health += hit.damage
	assert(not barbarian_billboard.visible, "Fully healed enemy retained its bar in " + name)
	assert(barbarian_viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "Fully healed enemy bar was rendering in " + name)

	barbarian.health.max_health += 5
	assert(barbarian_bar.max_value == barbarian.health.max_health, "Barbarian bar missed max health change in " + name)
	assert(barbarian_billboard.visible, "Missing health from a higher maximum did not reveal enemy bar in " + name)
	var lethal: Attack = Attack.new()
	lethal.hitkill = true
	barbarian.health.take_damage(lethal)
	assert(barbarian_bar.value == 0.0 and barbarian_bar.shatter_overlay.visible, "Barbarian bar missed death in " + name)
	assert(barbarian_billboard.visible, "Barbarian bar hid its death effect in " + name)
	assert(not mage_bar.shatter_overlay.visible, "Barbarian death affected mage bar in " + name)
	await _wait(2.1)
	assert(not barbarian_billboard.visible, "Dead enemy retained its bar after shattering in " + name)
	barbarian.revive()
	assert(barbarian_bar.value == barbarian.health.max_health, "Revived enemy bar missed restored health in " + name)
	assert(not barbarian_bar.shatter_overlay.visible, "Revived enemy retained shatter effect in " + name)
	assert(not barbarian_billboard.visible, "Full-health revived enemy exposed its bar in " + name)
	barbarian.health.take_damage(lethal)
	assert(barbarian_billboard.visible, "Lethal damage at full health missed its death effect in " + name)
	barbarian.revive()
	assert(not barbarian_billboard.visible, "Reviving during shatter left the enemy bar visible in " + name)
	_test_mage_hit_reaction(mage, hit)
	barbarian.queue_free()
	mage.queue_free()


func _test_mage_hit_reaction(mage: HumanoidEnemy, hit: Attack) -> void:
	mage.goap_agent.set_process(false)
	var magic: MagicAttack
	for action: GoapAction in mage.goap_agent._action_planner._actions:
		if action is MagicAttack:
			magic = action
			break
	assert(magic, "Mage GOAP did not configure a cast in " + name)
	var animation: AnimationController = mage.get_node(^"%AnimationController")
	var tree: AnimationTree = mage.get_node(^"%AnimationTree")
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var blackboard: Dictionary = { GoapKeys.Fact.ENEMY_POSITION: mage.global_position + Vector3.FORWARD * 5.0 }
	var projectiles: Array[Projectile] = []
	var on_projectile_spawned: Callable = func(child: Node) -> void:
		if child is Projectile:
			projectiles.append(child)
	var world: Node = get_tree().current_scene
	world.child_entered_tree.connect(on_projectile_spawned)
	mage.health.take_damage(hit)
	tree.advance(0.01)
	assert(animation.is_action_running(AnimKeys.Action.HIT), "Damage did not start the mage hit reaction in " + name)
	assert(not magic.perform(mage, 0.01, blackboard) and projectiles.is_empty(), "Mage fired before its cast cue in " + name)
	assert(animation.is_action_running(AnimKeys.Action.MAGIC), "Hit reaction blocked the mage cast in " + name)
	mage.health.clear_invulnerability()
	mage.health.take_damage(hit)
	tree.advance(0.01)
	assert(animation.is_action_running(AnimKeys.Action.MAGIC), "Repeated hit interrupted the mage cast in " + name)
	# Tree callbacks run immediately, so cast cue fires inside advance
	for _step: int in 100:
		if not projectiles.is_empty():
			break
		tree.advance(0.05)
	assert(projectiles.size() == 1, "Mage cast cue did not fire its projectile in " + name)
	assert(magic.perform(mage, 0.01, blackboard), "Fired cast did not complete its action in " + name)
	world.child_entered_tree.disconnect(on_projectile_spawned)
	projectiles[0].queue_free()


func _test_first_death(player: PlayerEntity) -> void:
	var input: InputController = player.get_node(^"%InputController")
	var movement: PlayerMovementComponent = player.get_node(^"%MovementComponent")
	assert(not CheckpointManager.has_active_checkpoint(), "Expected an unset checkpoint in " + name)
	assert(CheckpointManager.get_respawn_transform().is_equal_approx(player.starting_transform), "Missing authored fall fallback in " + name)
	assert(
		is_equal_approx(_get_fall_height(player), player.starting_transform.origin.y - 30.0),
		"Fall height did not follow authored spawn in " + name,
	)
	player.health.current_health = FALL_DAMAGE
	player.global_position = Vector3(player.global_position.x + 5.0, _get_fall_height(player) - 1.0, player.global_position.z)
	movement.apply_knockback(Vector3.RIGHT * 8.0)
	await _wait(0.1)
	assert(player.health.current_health == 0 and not player.is_respawning, "Lethal fall bypassed the death sequence in " + name)
	assert(not movement.has_knockback(), "Death retained knockback in " + name)
	assert(not input.is_processing_input(), "Dead player retained input in " + name)
	await _wait(6.8)
	assert(player.health.current_health == player.health.max_health, "First death did not revive player in " + name)
	assert(is_equal_approx(player.global_position.x, player.starting_transform.origin.x), "First death missed authored spawn in " + name)
	assert(input.is_processing_input(), "Player input did not return after respawn in " + name)


func _test_overlapping_respawns(player: PlayerEntity, transition: ScreenTransitionView) -> void:
	var input: InputController = player.get_node(^"%InputController")
	var movement: PlayerMovementComponent = player.get_node(^"%MovementComponent")
	var transition_material: ShaderMaterial = transition.material
	var first: Transform3D = player.starting_transform.translated(Vector3(5.0, 0.0, 0.0))
	var latest: Transform3D = player.starting_transform.translated(Vector3(11.0, 0.0, 0.0))
	var landing_floor: StaticBody3D = _add_landing_floor(latest.origin)

	movement.apply_knockback(Vector3.RIGHT * 8.0)
	player.respawn(0.1, first)
	assert(not movement.has_knockback(), "Respawn startup retained knockback in " + name)
	player.respawn(0.4, latest)
	await _wait(0.2)
	assert(player.is_respawning and player.global_position.x != first.origin.x, "Superseded respawn reached its destination in " + name)
	var cover_factor: float = transition_material.get_shader_parameter(&"factor")
	ApplicationStateManager.request_pause()
	await _wait(0.6)
	assert(player.is_respawning and player.global_position.x != latest.origin.x, "Respawn advanced while paused in " + name)
	assert(
		cover_factor > 0.0 and cover_factor < 1.0 and is_equal_approx(transition_material.get_shader_parameter(&"factor"), cover_factor),
		"Fade advanced while paused in " + name,
	)
	assert(not input.is_processing_input() and SaveManager.is_save_blocked(), "Pause unlocked an unfinished respawn in " + name)
	ApplicationStateManager.request_resume()
	await PossessionManager.player_respawn_arrived
	assert(player.global_position.is_equal_approx(latest.origin), "Latest respawn missed its destination in " + name)
	Input.action_press(InputActions.MOVE_RIGHT)
	await _wait(0.4)
	Input.action_release(InputActions.MOVE_RIGHT)
	assert(player.is_respawning and not input.is_processing_input(), "Input returned during fade-out in " + name)
	assert(is_equal_approx(player.global_position.x, latest.origin.x), "Movement input affected player during fade-out in " + name)
	assert(player.global_position.y < latest.origin.y and player.is_on_floor(), "Player did not fall and land during fade-out in " + name)
	# Body event, possession re-emits before GameLoadManager releases save block
	await PlayerEvents.respawn_finished
	assert(not player.is_respawning and input.is_processing_input(), "Latest respawn left controls locked in " + name)
	assert(not SaveManager.is_save_blocked(), "Completed respawn kept saving blocked in " + name)
	movement.apply_knockback(Vector3.RIGHT * 8.0)
	player.finish_load()
	assert(not movement.has_knockback(), "Load retained knockback in " + name)
	landing_floor.queue_free()


func _test_respawn_grace(player: PlayerEntity) -> void:
	var hit: Attack = Attack.new()
	hit.damage = 1
	var fall: Attack = Attack.new()
	fall.damage = 1
	fall.pierces_invulnerability = true
	var spawn: Transform3D = player.global_transform
	# Falling below fall height would apply fall damage and recovery respawn, both renewing invulnerability
	var landing_floor: StaticBody3D = _add_landing_floor(spawn.origin)
	var respawn_controller: PlayerRespawnController = player.get_node(^"%RespawnController")
	var grace_duration: float = respawn_controller.respawn_grace_status.default_duration
	var hit_recovery_duration: float = player.health.hit_recovery_status.default_duration
	assert(
		respawn_controller.respawn_grace_status.tags.has(StatusEffect.Tag.INVULNERABLE)
		and player.health.hit_recovery_status.tags.has(StatusEffect.Tag.INVULNERABLE),
		"Authored invulnerability statuses missing INVULNERABLE tag in " + name,
	)
	assert(hit_recovery_duration < grace_duration, "Hit recovery no longer shorter than grace, overlap check is moot in " + name)

	player.respawn(0.0, spawn)
	await PossessionManager.player_finished_respawning
	assert(player.health.is_invulnerable(), "Respawn finished without grace in " + name)
	var health_before: int = player.health.current_health
	player.health.take_damage(hit)
	assert(player.health.current_health == health_before, "Grace let a regular hit through in " + name)
	await _wait(grace_duration + 0.1)
	assert(not player.health.is_invulnerable(), "Grace outlasted its duration in " + name)

	player.respawn(0.0, spawn)
	await PossessionManager.player_finished_respawning
	health_before = player.health.current_health
	player.health.take_damage(fall)
	assert(player.health.current_health == health_before - fall.damage, "Grace blocked piercing fall damage in " + name)
	await _wait(hit_recovery_duration + 0.1)
	assert(player.health.is_invulnerable(), "Shorter hit recovery ended respawn grace in " + name)

	player.respawn(0.0, spawn)
	await PossessionManager.player_finished_respawning
	player.finish_load()
	assert(not player.health.is_invulnerable(), "Load carried over respawn grace in " + name)
	landing_floor.queue_free()


func _test_shrunk_player_falls(player: PlayerEntity) -> void:
	var base_scale: Vector3 = player.scale
	var recovery_delays: Array[float] = []
	var recovery_destinations: Array[Vector3] = []
	var on_respawning: Callable = func(delay: float) -> void:
		recovery_delays.append(delay)
	var on_arrival: Callable = func() -> void:
		recovery_destinations.append(player.global_position)
	PossessionManager.player_respawning.connect(on_respawning)
	PossessionManager.player_respawn_arrived.connect(on_arrival)
	for attempt: int in 2:
		if attempt == 1:
			var checkpoint: Transform3D = player.starting_transform.translated(Vector3(4.0, 5.0, 0.0))
			CheckpointManager.restore_checkpoint(CheckpointSaveData.WORLD_CHECKPOINT_KEY, checkpoint)
		var destination: Vector3 = CheckpointManager.get_respawn_position()
		player.global_position = destination
		player.velocity = Vector3.ZERO
		player.set_physics_process(false)
		player.status_manager.apply_status(StatusSpec.new(SHRINK))
		var stats: StatsComponent = player.get_node(^"%StatsComponent")
		var shrunk_scale: Vector3 = base_scale * stats.get_value(StatModifier.Stat.BODY_SCALE)
		await _wait(BodySizeController.RESIZE_DURATION + 0.1)
		assert(player.scale.is_equal_approx(shrunk_scale), "Player did not finish shrinking in " + name)
		assert(recovery_delays.size() == attempt, "Shrink above fall height started recovery in " + name)
		var health_before_fall: int = player.health.current_health

		# Move one meter on the first physics step so the reduced collider skips past fall height in one step
		var fall_height: float = _get_fall_height(player)
		player.global_position.y = fall_height + 0.5
		player.velocity = Vector3.DOWN * Engine.physics_ticks_per_second
		player.set_physics_process(true)
		await _wait(0.2)
		assert(player.global_position.y < fall_height, "Shrunk player did not cross fall height in " + name)
		assert(player.is_respawning, "Shrunk player skipped fall recovery in " + name)
		assert(player.health.current_health == health_before_fall - FALL_DAMAGE, "Shrunk fall did not apply fall damage in " + name)
		assert(recovery_delays.size() == attempt + 1, "Fall started more than one recovery in " + name)
		var recovery_delay: float = recovery_delays[attempt]
		await _wait(recovery_delay + maxf(recovery_delay / 2.0, RespawnController.FADE_DURATION))
		assert(recovery_destinations.size() == attempt + 1, "Shrunk fall recovery did not arrive once in " + name)
		assert(recovery_destinations[attempt].is_equal_approx(destination), "Shrunk player missed fall recovery destination in " + name)
		assert(not player.status_manager.has_active_effect(SHRINK.id), "Fall recovery retained shrink in " + name)
		assert(player.health.current_health == health_before_fall - FALL_DAMAGE, "Fall recovery changed health again in " + name)
		assert(not player.is_respawning and recovery_delays.size() == attempt + 1, "Shrunk fall recovery did not finish once in " + name)
	CheckpointManager.reset_checkpoint()
	PossessionManager.player_respawning.disconnect(on_respawning)
	PossessionManager.player_respawn_arrived.disconnect(on_arrival)


func _test_vehicle_falls(player: PlayerEntity, car: PlayerCar) -> void:
	var input: InputController = player.get_node(^"%InputController")
	var movement: PlayerMovementComponent = player.get_node(^"%MovementComponent")
	_drop_car(car)
	await _wait(0.8)
	assert(car.transform.is_equal_approx(car.initial_local_transform), "Unattended car missed its authored spawn in " + name)
	assert(not SaveManager.is_save_blocked(), "Unattended car started a player transition in " + name)

	movement.apply_knockback(Vector3.RIGHT * 8.0)
	car.enter_area.body_entered.emit(player)
	assert(car.is_driven and PossessionManager.controlled_entity == car, "Vehicle entry failed in " + name)
	assert(not movement.has_knockback(), "Vehicle entry retained knockback in " + name)
	_drop_car(car)
	await _wait(0.8)
	assert(car.freeze and SaveManager.is_save_blocked(), "Driven fall failed to start recovery in " + name)
	await _wait(2.4)
	assert(car.global_position.is_equal_approx(CheckpointManager.get_respawn_position()), "Driven car missed respawn destination in " + name)
	assert(car.is_driven and not car.freeze and car.is_physics_processing(), "Car did not resume driving in " + name)
	assert(
		player.state == PlayerEntity.PlayerState.IN_VEHICLE and not input.is_processing_input(),
		"Vehicle fall restored on-foot controls in " + name,
	)
	await _test_restarted_vehicle_recovery(car)


func _test_restarted_vehicle_recovery(car: PlayerCar) -> void:
	var respawn_controller: RespawnController = car.get_node(^"%RespawnController")
	var destination: Transform3D = CheckpointManager.get_respawn_transform()
	var finished_bodies: Array[Node3D] = []
	var on_finished: Callable = func(body: Node3D) -> void:
		finished_bodies.append(body)
	PlayerEvents.respawn_finished.connect(on_finished)
	respawn_controller.respawn(0.3, destination.translated(Vector3.RIGHT * 5.0))
	await _wait(0.1)
	respawn_controller.respawn(0.3, destination)
	assert(car.freeze and finished_bodies.is_empty(), "Restarted vehicle recovery released car in " + name)
	await PlayerEvents.respawn_finished
	assert(car.global_position.is_equal_approx(destination.origin), "Restarted vehicle recovery missed latest destination in " + name)
	assert(not car.freeze and car.is_physics_processing(), "Restarted vehicle recovery left car held in " + name)
	await _wait(0.4)
	assert(finished_bodies.size() == 1, "Restarted vehicle recovery finished more than once in " + name)
	PlayerEvents.respawn_finished.disconnect(on_finished)


func _test_checkpoint_return(player: PlayerEntity, car: PlayerCar, ui: UIView) -> void:
	var car_input: CheckpointReturnInput = car.get_node(^"%CheckpointReturnInput")
	var player_input: CheckpointReturnInput = player.get_node(^"%CheckpointReturnInput")
	assert(
		car_input.is_processing_unhandled_input() and not player_input.is_processing_unhandled_input(),
		"Checkpoint input did not follow vehicle entry in " + name,
	)
	var checkpoint: Transform3D = Transform3D(Basis(Vector3.UP, PI / 2.0), car.global_position + Vector3.RIGHT * 5.0)
	CheckpointManager.restore_checkpoint(CheckpointSaveData.WORLD_CHECKPOINT_KEY, checkpoint)
	var hold_check_delay: float = CheckpointReturnInput.HOLD_DURATION + 0.1
	var hud: HUDView = ui.get_node(^"%HUD")
	var transitions: ScreenTransitions = ui.get_node(^"%ScreenTransitions")
	var transition: ScreenTransitionView = transitions.get_node(^"%ScreenTransitionOverlay")
	var transition_material: ShaderMaterial = transition.material
	var indicator: ReturnCheckpointIndicator = hud.get_node(^"%ReturnCheckpointProgress")

	_send_checkpoint_key(true)
	await _wait(0.1)
	add_child(ui)
	assert(indicator.visible and indicator.value > 0.0, "Late HUD missed vehicle checkpoint hold in " + name)
	_send_checkpoint_key(false)
	assert(not indicator.visible, "Checkpoint progress remained visible after release in " + name)
	await _wait(hold_check_delay)
	assert(not car.freeze and not SaveManager.is_save_blocked(), "Released checkpoint hold started recovery in " + name)

	_send_checkpoint_key(true)
	await _wait(0.1)
	ApplicationStateManager.request_pause()
	_send_checkpoint_key(false)
	ApplicationStateManager.request_resume()
	await _wait(hold_check_delay)
	assert(not car.freeze and not SaveManager.is_save_blocked(), "Checkpoint hold carried through pause in " + name)

	for attempt: int in range(2):
		car.global_position = checkpoint.origin + Vector3.RIGHT * (attempt + 1)
		car.global_rotation = Vector3.ZERO
		_send_checkpoint_key(true)
		assert(indicator.visible, "HUD missed vehicle checkpoint hold in " + name)
		await _wait(hold_check_delay)
		assert(car.freeze and SaveManager.is_save_blocked(), "Holding R did not start vehicle recovery in " + name)
		assert(not indicator.visible, "Checkpoint progress remained visible during vehicle recovery in " + name)
		_send_checkpoint_key(false)
		await PossessionManager.player_respawn_arrived
		assert(car.global_position.is_equal_approx(checkpoint.origin), "Holding R did not return car to checkpoint in " + name)
		assert(
			transition.is_visible_in_tree() and is_equal_approx(transition_material.get_shader_parameter(&"factor"), 1.0),
			"Recovery revealed scene before car arrived in " + name,
		)
		assert(
			car.camera_pivot.global_transform.is_equal_approx(car.camera_anchor.global_transform),
			"Camera stayed behind when car returned in " + name,
		)
		var look_direction: Vector3 = car.camera.global_position.direction_to(checkpoint.origin + checkpoint.basis.z * 10.0)
		assert((-car.camera.global_basis.z).is_equal_approx(look_direction), "Camera faced away from recovered car in " + name)
		await _wait(RespawnController.FADE_DURATION / 2.0)
		var reveal_factor: float = transition_material.get_shader_parameter(&"factor")
		assert(car.freeze and reveal_factor > 0.0 and reveal_factor < 1.0, "Car did not stay frozen during reveal in " + name)
		assert(
			car.camera_pivot.global_transform.is_equal_approx(car.camera_anchor.global_transform),
			"Camera drifted during recovery reveal in " + name,
		)
		await PlayerEvents.respawn_finished
		assert(
			car.is_driven and car.is_physics_processing() and not SaveManager.is_save_blocked(),
			"Checkpoint return did not restore driving in " + name,
		)

	_send_checkpoint_key(true)
	assert(indicator.visible, "HUD missed checkpoint hold before control handoff in " + name)
	car.exit(checkpoint.origin + Vector3.RIGHT * 10.0)
	player.set_physics_process(false)
	assert(
		player_input.is_processing_unhandled_input() and not car_input.is_processing_unhandled_input(),
		"Checkpoint input did not follow vehicle exit in " + name,
	)
	assert(is_zero_approx(car_input.get_hold_time_left()), "Vehicle retained pending hold after control handoff in " + name)
	assert(not indicator.visible, "Vehicle hold remained visible after control handoff in " + name)
	await _wait(hold_check_delay)
	assert(not player.is_respawning, "Vehicle hold carried over to player in " + name)
	_send_checkpoint_key(false)

	_send_checkpoint_key(true)
	assert(indicator.visible, "HUD missed player checkpoint hold after handoff in " + name)
	await _wait(hold_check_delay)
	assert(player.is_respawning, "Holding R on foot did not start player recovery in " + name)
	_send_checkpoint_key(false)
	await PossessionManager.player_respawn_arrived
	assert(player.global_position.is_equal_approx(checkpoint.origin), "Holding R on foot missed checkpoint in " + name)
	await PossessionManager.player_finished_respawning
	CheckpointManager.reset_checkpoint()


func _send_checkpoint_key(pressed: bool) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = KEY_R
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _drop_car(car: PlayerCar) -> void:
	car.global_position.y = _get_fall_height(car) + 2.0
	car.linear_velocity = Vector3.DOWN * 6.0


## Height where body's FallRecoveryController starts recovery
func _get_fall_height(body: Node3D) -> float:
	var respawn_controller: RespawnController = body.get_node(^"%RespawnController")
	var fall_recovery: FallRecoveryController = body.get_node(^"%FallRecoveryController")
	return respawn_controller.get_respawn_transform().origin.y - fall_recovery.fall_margin


func _on_died() -> void:
	_death_count += 1


## Floor just below [param destination], keeps player grounded through timed checks
func _add_landing_floor(destination: Vector3) -> StaticBody3D:
	var landing_floor: StaticBody3D = StaticBody3D.new()
	landing_floor.position = destination - Vector3.UP * 0.75
	var floor_collision: CollisionShape3D = CollisionShape3D.new()
	var floor_shape: BoxShape3D = BoxShape3D.new()
	floor_shape.size = Vector3(4.0, 0.5, 4.0)
	floor_collision.shape = floor_shape
	landing_floor.add_child(floor_collision)
	add_child(landing_floor)
	return landing_floor


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true).timeout
