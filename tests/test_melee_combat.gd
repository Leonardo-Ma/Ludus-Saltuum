extends ProjectTest

## Exercises attack input, animation timing and hit delivery through authored player scene

const PLAYER: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
const FAST_WEAPON: WeaponAsset = preload("uid://cr636gvdsdnu3") # stone_katana.tres
const SLOW_WEAPON: WeaponAsset = preload("uid://6m8vbwphmr1c") # stone_spiked_club.tres
const FIREBALL: SkillDefinition = preload("uid://bqq32jxlbtgpc") # fireball.tres
const HUD_SKILL_SLOT: PackedScene = preload("uid://dih45d4ygmyww") # skill.tscn
const BREAKABLE_BARREL: PackedScene = preload("uid://52vfalpro4du") # breakable_barrel.tscn

var _accepted: int = 0
var _attack_sounds: int = 0
var _hit_source: Node3D
var _attack_component: AttackComponent
var _hitbox_point_result: PhysicsIntersectPointResult3D = PhysicsIntersectPointResult3D.new()


func run_tests() -> void:
	MusicController.set_direction_enabled(false)
	MusicController.stop(0.0)
	var was_paused: bool = get_tree().paused

	var floor_body: StaticBody3D = StaticBody3D.new()
	var floor_collision: CollisionShape3D = CollisionShape3D.new()
	var floor_shape: BoxShape3D = BoxShape3D.new()
	floor_shape.size = Vector3(24.0, 1.0, 24.0)
	floor_collision.shape = floor_shape
	floor_collision.position.y = -0.5
	floor_body.add_child(floor_collision)
	add_child(floor_body)

	var player: PlayerEntity = PLAYER.instantiate()
	_attack_component = player.get_node(^"%AttackComponent")
	var input: InputController = player.get_node(^"%InputController")
	var movement: PlayerMovementComponent = player.get_node(^"%MovementComponent")
	var animation: AnimationController = player.get_node("%AnimationController")
	var melee: MeleeCombatController = player.get_node(^"%MeleeCombatController")
	# Use a deterministic combo to exercise every authored variant
	animation.profile = animation.profile.duplicate()
	var actions: Array[AnimationActionDefinition] = animation.profile.actions.duplicate()
	for index: int in actions.size():
		if actions[index].id == AnimKeys.Action.MELEE:
			actions[index] = actions[index].duplicate()
			actions[index].variant_mode = AnimationActionDefinition.VariantMode.SEQUENTIAL
	animation.profile.actions = actions
	player.position.y = 0.2
	add_child(player)
	melee.attack_started.connect(
		func() -> void:
			_accepted += 1,
	)
	var tree: AnimationTree = player.get_node("%AnimationTree")

	input.attack_pressed.emit()
	assert(_accepted == 0 and _attack_component.can_attack(), "Inactive input spent cooldown in " + name)
	ApplicationStateManager.request_play_from_save()
	await movement.landed
	assert(player.is_on_floor(), "Player did not land in " + name)
	await _test_shift_strafe(tree, movement)
	_test_threat_coverage(player, melee)
	await _test_rejection_and_interruption(player, animation)
	await _test_timing_and_damage(player, animation)
	await _test_airborne_attack(player, animation, tree)
	_test_hit_reaction(player, animation, tree)
	await _test_fireball(player, movement, animation, tree)
	await _test_breakable_barrel(player, animation)
	await _test_knockback_motion(player, movement)
	await _test_knockback_wall(player, movement)
	_test_knockback_tuning_and_combat_input(player, movement, melee)
	var projectile: Projectile = _test_projectile_source(player, animation)
	await _test_lifecycle(player, animation)

	ApplicationStateManager.request_main_menu()
	if not was_paused:
		release_main_menu_pause()
	player.queue_free()
	await get_tree().process_frame
	var projectile_hitbox: Hitbox = projectile.get_node("%Hitbox")
	assert(projectile_hitbox.get_attributed_actor() == projectile, "Projectile lost its source when caster left in " + name)
	projectile.queue_free()
	MusicController.set_direction_enabled(true)
	print("Melee combat test completed")


#region Melee attacks and reactions
func _test_rejection_and_interruption(player: PlayerEntity, animation: AnimationController) -> void:
	var input: InputController = player.get_node(^"%InputController")
	var melee: MeleeCombatController = player.get_node(^"%MeleeCombatController")
	var weapon_visual: WeaponVisual = player.get_node(^"%WeaponVisual")
	var feedback: EntityDamageFeedback = player.get_node(^"%EntityDamageFeedback")
	assert(weapon_visual.weapon_replaced.is_connected(feedback.refresh_meshes), "Weapon feedback missing in " + name)
	var trail: Trail3D = weapon_visual.swing_trail
	assert(animation.request_action(AnimKeys.Action.MAGIC), "Could not occupy full-body layer in " + name)
	input.attack_pressed.emit()
	assert(_accepted == 0 and _attack_component.can_attack(), "Busy animation spent cooldown in " + name)
	assert(not trail.emitting, "Rejected attack started swing trail in " + name)
	animation.abort_action(AnimKeys.Action.MAGIC)

	input.attack_pressed.emit()
	assert(_accepted == 1 and not _attack_component.can_attack(), "Accepted input missed cooldown in " + name)
	var cooldown_started_at: float = GameplayClock.now()
	assert(player.hitbox.attack == null, "Melee exposed damage during windup in " + name)
	var attack: Attack = _attack_component.get_effective_attack()
	var rate: float = attack.rate
	var elapsed: float = 0.0
	while melee.ground_shape.disabled and elapsed < rate:
		await get_tree().process_frame
		elapsed += get_process_delta_time()
	assert(not melee.ground_shape.disabled and player.hitbox.attack.get_definition() == attack, "Swing never opened hitbox in " + name)
	assert(trail.emitting, "Swing reached contact without trail in " + name)
	var weapons: WeaponController = player.get_node(^"%WeaponController")
	var previous_head: Vector3 = weapon_visual.socket.to_local(trail.global_position)
	weapons.equip_weapon(SLOW_WEAPON)
	assert(trail.emitting and is_zero_approx(trail.get_current_length()), "Weapon swap did not restart trail in " + name)
	assert(not weapon_visual.socket.to_local(trail.global_position).is_equal_approx(previous_head), "Weapon swap kept old trail anchor in " + name)
	animation.set_airborne(true)
	assert(not animation.is_action_running(AnimKeys.Action.MELEE) and player.hitbox.attack == null, "Interruption retained a swing in " + name)
	assert(not trail.emitting, "Interrupted swing kept emitting trail in " + name)
	await get_tree().process_frame
	elapsed += get_process_delta_time()
	assert(melee.ground_shape.disabled, "Interruption left the shape enabled in " + name)
	animation.set_airborne(false)
	input.attack_pressed.emit()
	assert(_accepted == 1, "Interruption bypassed cooldown in " + name)
	# GameplayClock advances in physics steps, so measure readiness on the same clock
	while not _attack_component.can_attack() and GameplayClock.now() < cooldown_started_at + rate:
		await get_tree().physics_frame
	assert(_attack_component.can_attack(), "Interrupted swing exceeded configured cooldown in " + name)


func _test_timing_and_damage(player: PlayerEntity, animation: AnimationController) -> void:
	var weapons: WeaponController = player.get_node(^"%WeaponController")
	var input: InputController = player.get_node(^"%InputController")
	var melee: MeleeCombatController = player.get_node(^"%MeleeCombatController")
	var weapon_visual: WeaponVisual = player.get_node(^"%WeaponVisual")
	var trail: Trail3D = weapon_visual.swing_trail
	var target: Node3D = Node3D.new()
	var health: HealthComponent = HealthComponent.new()
	health.health = Health.new()
	health.health.max_health = 100
	target.add_child(health)
	var hurtbox: Hurtbox = Hurtbox.new()
	hurtbox.health = health
	hurtbox.collision_layer = 0
	hurtbox.collision_mask = 32768
	var collision: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	collision.shape = shape
	hurtbox.add_child(collision)
	var separate_branch: Node3D = Node3D.new()
	separate_branch.add_child(hurtbox)
	target.add_child(separate_branch)
	hurtbox.owner = target
	hurtbox.hit_received.connect(
		func(source: Node3D) -> void:
			_hit_source = source,
	)
	var results: Array[HitResult] = []
	hurtbox.hit_resolved.connect(results.append)
	add_child(target)
	target.global_position = melee.ground_shape.global_position
	var away: Vector3 = target.global_position - player.global_position
	away.y = 0.0

	var variants: Array[StringName] = [&"slice_horizontal", &"stab", &"slice_diagonal"]
	var tree: AnimationTree = player.get_node("%AnimationTree")
	for index: int in variants.size():
		var weapon: WeaponAsset = SLOW_WEAPON if index == 1 else FAST_WEAPON
		weapons.equip_weapon(weapon)
		var attack: Attack = _attack_component.get_effective_attack()
		var expected_accepted: int = _accepted + 1
		var expected_health: int = health.max_health - attack.damage
		health.reset()
		_hit_source = null
		input.attack_pressed.emit()
		assert(_accepted == expected_accepted, "Next swing was not accepted in " + name)
		weapons.equip_weapon(SLOW_WEAPON if weapon == FAST_WEAPON else FAST_WEAPON)
		var elapsed: float = 0.0
		var frame: float = get_process_delta_time()
		var trail_traced: bool = false
		while animation.is_action_running(AnimKeys.Action.MELEE) and elapsed <= attack.rate + frame * 3.0:
			await get_tree().process_frame
			elapsed += get_process_delta_time()
			if trail.emitting and not trail_traced:
				RenderingServer.force_draw()
				trail_traced = trail.get_current_length() > 0.0
		assert(not animation.is_action_running(AnimKeys.Action.MELEE), "Swing exceeded attack rate in " + name)
		assert(trail_traced and not trail.emitting, "Combo swing did not trace its path in " + name)
		assert(_get_melee_state(tree) == variants[index], "Expected different swing variant in " + name)
		assert(absf(elapsed - attack.rate) <= frame * 3.0, "Swing took %f instead of %f seconds in %s" % [elapsed, attack.rate, name])
		assert(health.current_health == expected_health and _hit_source == player, "Swing lost accepted damage or source in " + name)
		assert(
			results.size() == index + 1 and results[-1].knockback_velocity.is_equal_approx(away.normalized() * 8.0),
			"Melee did not publish horizontal knockback away from player in " + name,
		)
		await get_tree().process_frame
		assert(_attack_component.can_attack() and melee.ground_shape.disabled, "Swing did not release cooldown and hitbox in " + name)
	assert(animation.request_action(AnimKeys.Action.MAGIC), "Could not request magic after melee in " + name)
	assert(tree.get(AnimParams.layer_speed(AnimationActionDefinition.Layer.FULL_BODY)) == 1.0, "Magic inherited melee speed in " + name)
	animation.abort_action(AnimKeys.Action.MAGIC)
	target.queue_free()


func _test_airborne_attack(player: PlayerEntity, animation: AnimationController, tree: AnimationTree) -> void:
	var movement: PlayerMovementComponent = player.get_node(^"%MovementComponent")
	var input: InputController = player.get_node(^"%InputController")
	var melee: MeleeCombatController = player.get_node(^"%MeleeCombatController")
	var jump_chop_shape: CollisionShape3D = melee.airborne_shape
	var weapon_visual: WeaponVisual = player.get_node(^"%WeaponVisual")
	var trail: Trail3D = weapon_visual.swing_trail
	AudioManager.sound_played.connect(_on_attack_sound)
	for attempt: int in 2:
		movement.jump(movement.get_jump_velocity())
		await movement.in_air
		assert(not player.is_on_floor(), "Jump left player grounded in " + name)

		var expected_accepted: int = _accepted + 1
		var expected_sounds: int = _attack_sounds + 1
		input.attack_pressed.emit()
		assert(
			_accepted == expected_accepted and player.hitbox.attack == null,
			"Airborne attack missed windup in %s on attempt %d" % [name, attempt + 1],
		)
		input.attack_pressed.emit()
		assert(_accepted == expected_accepted, "Airborne attack bypassed cooldown in " + name)

		var collision_checked: bool = false
		while animation.is_action_running(AnimKeys.Action.MELEE):
			await get_tree().process_frame
			assert(melee.ground_shape.disabled, "Airborne attack opened ground hitbox in " + name)
			if not collision_checked and not jump_chop_shape.disabled and _hitbox_contains(player.hitbox, jump_chop_shape.position):
				assert(player.hitbox.attack.get_definition() == _attack_component.get_effective_attack(), "Wrong jump chop attack in " + name)
				assert(not _hitbox_contains(player.hitbox, Vector3(0.0, 0.7, 0.8)), "Jump chop reached behind player in " + name)
				assert(trail.emitting, "Jump chop reached contact without trail in " + name)
				collision_checked = true
				if attempt == 1:
					melee.interrupt_attack()
		await get_tree().process_frame
		assert(_get_melee_state(tree) == &"jump_chop", "Airborne attack selected another clip in " + name)
		assert(collision_checked and jump_chop_shape.disabled and player.hitbox.attack == null, "Jump chop hitbox did not close in " + name)
		assert(not trail.emitting, "Jump chop kept emitting trail in " + name)
		assert(_attack_sounds == expected_sounds, "Airborne attack sound did not play once in " + name)

		while not player.is_on_floor() or not _attack_component.can_attack():
			await get_tree().process_frame
	AudioManager.sound_played.disconnect(_on_attack_sound)


func _test_hit_reaction(player: PlayerEntity, animation: AnimationController, tree: AnimationTree) -> void:
	var melee: MeleeCombatController = player.get_node(^"%MeleeCombatController")
	var weapons: WeaponController = player.get_node(^"%WeaponController")
	var previous_weapon: WeaponAsset = weapons.equipped_weapon
	weapons.equip_weapon(FAST_WEAPON)
	var process_mode_before: AnimationMixer.AnimationCallbackModeProcess = tree.callback_mode_process
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var hit: Attack = Attack.new()
	hit.damage = 1
	var direct_results: Array[HitResult] = []
	var record_direct_hit: Callable = func(result: HitResult) -> void:
		direct_results.append(result)
	player.hurtbox.hit_resolved.connect(record_direct_hit)
	player.health.reset()
	assert(melee.try_attack(), "Could not start windup before hit in " + name)
	tree.advance(0.01)
	assert(player.hitbox.attack == null, "Test swing had already reached contact in " + name)
	assert(_get_melee_state(tree) == &"slice_horizontal", "Unexpected combo step before hit in " + name)
	player.health.take_damage(hit)
	assert(
		direct_results.size() == 1 and direct_results[0].attack == hit and direct_results[0].health_lost == 1,
		"Direct damage feedback failed in " + name,
	)
	assert(
		animation.is_action_running(AnimKeys.Action.HIT) and animation.is_action_running(AnimKeys.Action.MELEE),
		"Hit interrupted windup in " + name,
	)
	assert(not _attack_component.can_attack(), "Hit cleared attack cooldown in " + name)
	while player.hitbox.attack == null and animation.is_action_running(AnimKeys.Action.MELEE):
		tree.advance(1.0 / 60.0)
	assert(player.hitbox.attack != null, "Swing missed contact during hit reaction in " + name)
	assert(tree.get(&"parameters/reaction/active"), "Reaction ended before the swing reached contact in " + name)
	player.health.clear_invulnerability()
	player.health.take_damage(hit)
	assert(animation.is_action_running(AnimKeys.Action.HIT) and player.hitbox.attack != null, "Repeated hit interrupted melee contact in " + name)
	var reaction_request: StringName = AnimParams.layer_request(AnimationActionDefinition.Layer.REACTION)
	assert(tree.get(reaction_request) == AnimationNodeOneShot.ONE_SHOT_REQUEST_NONE, "Repeated hit restarted the active reaction in " + name)
	tree.advance(0.01)
	tree.advance(2.0)
	assert(not animation.is_action_running(AnimKeys.Action.HIT), "Repeated hit left reaction locked in " + name)
	assert(not tree.get(&"parameters/full_body/active") and player.hitbox.attack == null, "Swing failed to finish during hit reaction in " + name)
	_attack_component.reset_cooldown()
	player.health.clear_invulnerability()
	player.health.take_damage(hit)
	assert(animation.is_action_running(AnimKeys.Action.HIT) and melee.try_attack(), "Hit reaction blocked the next swing in " + name)
	assert(direct_results.size() == 3, "Direct hits emitted duplicate feedback in " + name)
	player.hurtbox.hit_resolved.disconnect(record_direct_hit)
	tree.advance(0.01)
	assert(_get_melee_state(tree) == &"stab", "Hit reaction reset the melee combo in " + name)
	melee.interrupt_attack()
	animation.abort_action(AnimKeys.Action.HIT)
	_attack_component.reset_cooldown()
	weapons.equip_weapon(previous_weapon)
	player.health.reset()
	tree.callback_mode_process = process_mode_before


func _get_melee_state(tree: AnimationTree) -> StringName:
	var playback: AnimationNodeStateMachinePlayback = tree.get(AnimParams.action_playback(AnimationActionDefinition.Layer.FULL_BODY, &"combat"))
	return playback.get_current_node()
#endregion


#region Threat
## Every strike volume must stay inside announced volume, otherwise its contact lands without warning
func _test_threat_coverage(player: PlayerEntity, melee: MeleeCombatController) -> void:
	var threat_bounds: AABB = _get_local_bounds(player, melee.threat_zone.shape)
	for strike: CollisionShape3D in [melee.ground_shape, melee.airborne_shape, melee.block_attack_shape]:
		assert(threat_bounds.encloses(_get_local_bounds(player, strike)), "Threat zone does not cover %s in %s" % [strike.name, name])


func _get_local_bounds(player: PlayerEntity, collision: CollisionShape3D) -> AABB:
	var to_player: Transform3D = player.global_transform.affine_inverse() * collision.global_transform
	return to_player * collision.shape.get_debug_mesh().get_aabb()
#endregion


#region Fireball
func _test_fireball(player: PlayerEntity, movement: PlayerMovementComponent, animation: AnimationController, tree: AnimationTree) -> void:
	var skills: SkillsController = player.get_node(^"%SkillsController")
	skills.unlock(FIREBALL)
	var fireball: BaseSkill = skills.get_skill(FIREBALL)
	var projectiles: Array[Projectile] = []
	var cooldowns: Array[float] = []
	var on_projectile_spawned: Callable = func(child: Node) -> void:
		if child is Projectile:
			projectiles.append(child)
	get_tree().current_scene.child_entered_tree.connect(on_projectile_spawned)
	fireball.get_cooldown().started.connect(
		func(duration: float) -> void:
			cooldowns.append(duration),
	)
	var slot: HUDSkillSlot = HUD_SKILL_SLOT.instantiate()
	add_child(slot)
	slot.setup(fireball)
	assert(slot.skill_icon.self_modulate == Color.WHITE, "Ready fireball started dimmed in " + name)

	movement.jump(movement.get_jump_velocity())
	await movement.in_air
	while player.velocity.y >= 0.0:
		await get_tree().physics_frame
	await _press_fireball()
	assert(not animation.is_action_running(AnimKeys.Action.MAGIC), "Fireball accepted falling input in " + name)
	assert(slot.skill_icon.self_modulate == HUDSkillSlot.UNAVAILABLE_TINT, "Falling left fireball bright in " + name)
	slot.setup(fireball)
	assert(slot.skill_icon.self_modulate == HUDSkillSlot.UNAVAILABLE_TINT, "HUD bind missed unavailable fireball in " + name)
	await movement.landed
	await get_tree().physics_frame
	assert(slot.skill_icon.self_modulate == Color.WHITE, "Landing left fireball dimmed in " + name)

	assert(animation.request_action(AnimKeys.Action.MELEE), "Could not start melee for fireball check in " + name)
	await _press_fireball()
	assert(not animation.is_action_running(AnimKeys.Action.MAGIC), "Fireball accepted input during melee in " + name)
	animation.abort_action(AnimKeys.Action.MELEE)
	assert(animation.request_action(AnimKeys.Action.DODGE, 0.0, &"dodge_forward"), "Could not start dodge for fireball check in " + name)
	await _press_fireball()
	assert(not animation.is_action_running(AnimKeys.Action.MAGIC), "Fireball accepted input during dodge in " + name)
	animation.abort_action(AnimKeys.Action.DODGE)
	assert(projectiles.is_empty() and cooldowns.is_empty(), "Rejected fireball spawned a projectile or spent cooldown in " + name)

	var process_mode_before: AnimationMixer.AnimationCallbackModeProcess = tree.callback_mode_process
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	tree.advance(0.01)
	await _press_fireball()
	assert(animation.is_action_running(AnimKeys.Action.MAGIC), "Grounded fireball did not start casting in " + name)
	assert(slot.skill_icon.self_modulate == HUDSkillSlot.UNAVAILABLE_TINT, "Fireball windup left its icon bright in " + name)
	tree.advance(0.01)
	tree.advance(0.2)
	assert(projectiles.is_empty() and cooldowns.is_empty(), "Fireball released before its animation cue in " + name)
	movement.jump(movement.get_jump_velocity())
	await movement.in_air
	assert(not animation.is_action_running(AnimKeys.Action.MAGIC), "Jumping left fireball cast active in " + name)
	tree.advance(0.2)
	await movement.landed
	assert(projectiles.is_empty() and cooldowns.is_empty(), "Interrupted fireball spawned a projectile or spent cooldown in " + name)

	var hit: Attack = Attack.new()
	hit.damage = 1
	player.health.take_damage(hit)
	assert(animation.is_action_running(AnimKeys.Action.HIT), "Damage did not start hit reaction in " + name)
	await _press_fireball()
	assert(animation.is_action_running(AnimKeys.Action.MAGIC), "Hit reaction blocked the fireball cast in " + name)
	tree.advance(0.01)
	player.health.clear_invulnerability()
	player.health.take_damage(hit)
	assert(animation.is_action_running(AnimKeys.Action.MAGIC), "Damage interrupted fireball windup in " + name)
	tree.advance(0.2)
	await get_tree().process_frame
	assert(projectiles.is_empty() and cooldowns.is_empty(), "Fireball released during windup in " + name)
	var cast_position: Vector3 = player.global_position
	movement.apply_knockback(Vector3.RIGHT * 8.0)
	tree.advance(0.15)
	await get_tree().process_frame
	assert(
		projectiles.size() == 1 and cooldowns == [skills.projectile_attack.projectile_attack.rate],
		"Fireball missed its release cue during knockback in " + name,
	)
	movement.clear_knockback()
	player.global_position = cast_position
	player.velocity = Vector3.ZERO
	tree.advance(0.6)
	await _press_fireball()
	assert(not animation.is_action_running(AnimKeys.Action.MAGIC), "Fireball cast again during cooldown in " + name)
	assert(projectiles.size() == 1 and cooldowns.size() == 1, "Fireball released more than once in " + name)
	assert(slot.skill_icon.self_modulate == HUDSkillSlot.UNAVAILABLE_TINT, "Fireball cooldown left its icon bright in " + name)
	slot.setup(fireball)
	assert(slot.cooldown_progress.value > 0.0 and slot.modulate == HUDSkillSlot.COOLDOWN_TINT, "HUD bind missed running fireball cooldown in " + name)
	await fireball.get_cooldown().finished
	assert(slot.skill_icon.self_modulate == Color.WHITE, "Finished cooldown left fireball dimmed in " + name)

	player.health.reset()
	tree.callback_mode_process = process_mode_before
	get_tree().current_scene.child_entered_tree.disconnect(on_projectile_spawned)
	slot.queue_free()
	for projectile: Projectile in projectiles:
		if is_instance_valid(projectile):
			projectile.queue_free()


## Sent on process frame, just pressed checks fail for events flushed inside physics tick
func _press_fireball() -> void:
	await get_tree().process_frame
	_send_fireball_action(true)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_send_fireball_action(false)


func _send_fireball_action(pressed: bool) -> void:
	var event: InputEventAction = InputEventAction.new()
	event.action = FIREBALL.input_action
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()
#endregion


#region Breakable objects and projectile fixtures
func _test_breakable_barrel(player: PlayerEntity, animation: AnimationController) -> void:
	var input: InputController = player.get_node(^"%InputController")
	var melee: MeleeCombatController = player.get_node(^"%MeleeCombatController")
	var weapons: WeaponController = player.get_node(^"%WeaponController")
	var economy: EconomyController = player.get_node(^"%EconomyController")
	var gold_before: int = economy.gold
	var barrel: BreakableProp = BREAKABLE_BARREL.instantiate()
	barrel.position = Vector3(8.0, 30.0, 0.0)
	barrel.gravity_scale = 0.0
	add_child(barrel)
	assert(barrel.health.max_health == 1, "Barrel did not start at one health in " + name)
	var start_position: Vector3 = barrel.global_position
	barrel.apply_central_impulse(Vector3.RIGHT)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert(barrel.global_position.x > start_position.x and not barrel.is_broken(), "Push did not move intact barrel in " + name)
	barrel.linear_velocity = Vector3.ZERO
	barrel.global_position = melee.ground_shape.global_position
	weapons.equip_weapon(FAST_WEAPON)
	input.attack_pressed.emit()
	while animation.is_action_running(AnimKeys.Action.MELEE):
		await get_tree().physics_frame
	assert(barrel.is_broken(), "Melee did not break solid barrel in one hit in " + name)
	assert(economy.gold == gold_before + 5, "Melee did not grant five gold in " + name)
	var grounded_fragments: FractureScatter3D = barrel.get_node(^"Fragments")
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert(is_zero_approx(grounded_fragments._floor_y), "Fragments missed the world floor in " + name)
	var grounded_piece: MeshInstance3D = grounded_fragments.get_node(^"Fragment1")
	grounded_fragments._move_fragments(0.9)
	var resting_pose: Transform3D = grounded_piece.global_transform
	var lowest_point: float = INF
	for vertex: Vector3 in grounded_piece.mesh.get_faces():
		lowest_point = minf(lowest_point, (resting_pose * vertex).y)
	assert(is_zero_approx(lowest_point), "Fragment mesh floated above the floor in " + name)
	grounded_fragments._move_fragments(1.2)
	assert(grounded_piece.global_transform.is_equal_approx(resting_pose), "Fragment kept moving after landing in " + name)

	barrel.persistent_state.restore_state({ })
	barrel.global_position = Vector3(8.0, 30.0, 0.0)
	barrel.global_rotation = Vector3(0.0, 0.0, PI / 4.0)
	var damage_events: Array[Attack] = []
	barrel.health.damaged.connect(
		func(attack: Attack) -> void:
			damage_events.append(attack),
	)
	await _fireball_at_barrel(player, barrel.global_position + Vector3(0, 0, 3))
	assert(damage_events.size() == 1 and barrel.is_broken(), "Direct Fireball did not break barrel with one hit in " + name)
	assert(economy.gold == gold_before + 10, "Fireball did not credit shooter with five gold in " + name)
	var fragments: FractureScatter3D = barrel.get_node(^"Fragments")
	assert(fragments.visible and fragments.get_child_count() == 16, "Barrel did not scatter sixteen fragments in " + name)
	var first_fragment: MeshInstance3D = fragments.get_node(^"Fragment1")
	fragments._move_fragments(0.0)
	var starting_height: float = first_fragment.global_position.y
	fragments._move_fragments(0.2)
	assert(
		is_equal_approx(starting_height - first_fragment.global_position.y, 0.196),
		"Debris from tilted barrel did not fall in world space in " + name,
	)
	var first_scatter_pose: Transform3D = first_fragment.transform
	var minimum_lifetime: SceneTreeTimer = get_tree().create_timer(FractureScatter3D.DURATION - FractureScatter3D.SHRINK_DURATION)
	await fragments.tree_exited
	assert(minimum_lifetime.time_left <= 0.0, "Barrel fragments disappeared before shrink in " + name)
	await get_tree().process_frame
	assert(not is_instance_valid(fragments), "Barrel fragments survived the effect in " + name)
	barrel.persistent_state.restore_state({ })
	await _fireball_at_barrel(player, barrel.global_position + Vector3(0.65, 0, 3))
	assert(damage_events.size() == 2 and barrel.is_broken(), "Glancing Fireball did not break barrel with one hit in " + name)
	fragments = barrel.get_node(^"Fragments")
	first_fragment = fragments.get_node(^"Fragment1")
	fragments._move_fragments(0.2)
	assert(not first_fragment.transform.is_equal_approx(first_scatter_pose), "Barrel repeated the same scatter in " + name)

	barrel.persistent_state.restore_state({ })
	barrel.global_rotation = Vector3.ZERO
	var wall: StaticBody3D = StaticBody3D.new()
	var wall_collision: CollisionShape3D = CollisionShape3D.new()
	var wall_shape: BoxShape3D = BoxShape3D.new()
	wall_shape.size = Vector3(2.5, 2.5, 0.5)
	wall_collision.shape = wall_shape
	wall.add_child(wall_collision)
	add_child(wall)
	wall.global_position = barrel.global_position + Vector3(0, 0, 1.8)
	await _fireball_at_barrel(player, barrel.global_position + Vector3(0, 0, 3))
	assert(damage_events.size() == 2 and not barrel.is_broken(), "Fireball damaged barrel through a wall in " + name)
	wall.queue_free()

	var hit_results: Array[HitResult] = []
	var hurtbox: Hurtbox = barrel.get_node(^"Hurtbox")
	hurtbox.hit_resolved.connect(
		func(result: HitResult) -> void:
			hit_results.append(result),
	)
	var attack_component: ProjectileAttackComponent = player.get_node(^"%ProjectileAttackComponent")
	var projectile: Projectile = _launch_test_projectile(player, attack_component.projectile_attack, barrel.global_position + Vector3.BACK)
	var hitbox: Hitbox = projectile.get_node(^"%Hitbox")
	projectile.body_entered.emit(barrel)
	hurtbox.area_entered.emit(hitbox)
	hurtbox.area_entered.emit(hitbox)
	assert(damage_events.size() == 3 and barrel.is_broken() and hitbox.attack == null, "Body-first fireball failed in " + name)
	assert(hit_results.size() == 1 and hit_results[0].health_lost == 1, "Fireball overkill exceeded barrel health in " + name)

	var gold_after_break: int = economy.gold
	barrel.persistent_state.restore_state({ })
	var environmental_damage: Attack = Attack.new()
	environmental_damage.hitkill = true
	barrel.health.take_damage(environmental_damage)
	assert(barrel.is_broken() and economy.gold == gold_after_break, "Direct damage awarded player gold in " + name)
	barrel.persistent_state.restore_state({ })
	var harmless_attack: ProjectileAttack = attack_component.projectile_attack.duplicate()
	harmless_attack.damage = 0
	var harmless_projectile: Projectile = _launch_test_projectile(player, harmless_attack, barrel.global_position + Vector3.BACK)
	var harmless_hitbox: Hitbox = harmless_projectile.get_node(^"%Hitbox")
	hurtbox.area_entered.emit(harmless_hitbox)
	assert(not barrel.is_broken() and economy.gold == gold_after_break, "Restored barrel awarded gold for its previous death in " + name)
	barrel.queue_free()


func _fireball_at_barrel(player: PlayerEntity, origin: Vector3) -> void:
	var projectile_attack: ProjectileAttackComponent = player.get_node(^"%ProjectileAttackComponent")
	var projectile: Projectile = _launch_test_projectile(player, projectile_attack.projectile_attack, origin)
	await projectile.tree_exited
	await get_tree().process_frame


func _launch_test_projectile(player: PlayerEntity, attack: ProjectileAttack, origin: Vector3) -> Projectile:
	var projectile: Projectile = attack.projectile_scene.instantiate()
	projectile.position = origin
	add_child(projectile)
	projectile.launch(attack, player, Vector3.FORWARD, player.collision_shape, [Groups.PLAYERS])
	return projectile


func _hitbox_contains(hitbox: Hitbox, local_point: Vector3) -> bool:
	var query: PhysicsPointQueryParameters3D = PhysicsPointQueryParameters3D.new()
	query.position = hitbox.to_global(local_point)
	query.collision_mask = hitbox.collision_layer
	query.collide_with_bodies = false
	query.collide_with_areas = true
	if not hitbox.get_world_3d().direct_space_state.intersect_point_into(query, _hitbox_point_result):
		return false
	for index: int in _hitbox_point_result.get_intersection_count():
		if _hitbox_point_result.get_collider(index) == hitbox:
			return true
	return false


func _on_attack_sound(_sound: AudioStream, _bus: AudioManager.SoundBus, _position: Vector3) -> void:
	_attack_sounds += 1
#endregion


#region Knockback motion
func _test_knockback_motion(player: PlayerEntity, movement: PlayerMovementComponent) -> void:
	var start: Vector3 = player.global_position
	var attacker: Node3D = Node3D.new()
	add_child(attacker)
	attacker.global_position = start + Vector3.UP
	var attack: Attack = Attack.new()
	attack.damage = 1
	attack.knockback_speed = 8.0
	var contact: Hitbox = create_contact_probe(attacker)
	contact.attack = attack.with_delivery(HitDelivery.Approach.FROM_SOURCE, attacker)
	var results: Array[HitResult] = []
	var record_hit: Callable = results.append
	player.hurtbox.hit_resolved.connect(record_hit)
	player.health.reset()
	player.hurtbox.area_entered.emit(contact)
	assert(results[-1].health_lost == 1 and not movement.has_knockback(), "Vertical hit produced horizontal knockback in " + name)
	attacker.global_position = start + Vector3.LEFT + Vector3.UP
	player.health.reset()
	player.health.take_damage(attack)
	assert(results[-1].health_lost == 1 and results[-1].knockback_velocity == Vector3.ZERO, "Directionless damage published knockback in " + name)
	var harmless: Attack = attack.duplicate()
	harmless.damage = 0
	contact.attack = harmless.with_delivery(HitDelivery.Approach.FROM_SOURCE, attacker)
	player.health.reset()
	player.hurtbox.area_entered.emit(contact)
	assert(results[-1].health_lost == 0 and not movement.has_knockback(), "Harmless hit started knockback in " + name)
	contact.attack = attack.with_delivery(HitDelivery.Approach.FROM_SOURCE, attacker)
	results.clear()
	player.health.reset()
	player.hurtbox.area_entered.emit(contact)
	assert(movement.has_knockback(), "Player did not accept resolved knockback in " + name)
	await player.motion_resolved
	assert(player.global_position.x > start.x, "First hit did not move player right in " + name)

	var second_start: Vector3 = player.global_position
	attacker.global_position = second_start + Vector3.RIGHT
	CombatFixtures.grant_invulnerability(player.health)
	player.hurtbox.area_entered.emit(contact)
	assert(results.size() == 1, "Invulnerable contact published a hit in " + name)
	await player.motion_resolved
	assert(player.global_position.x > second_start.x, "Invulnerable contact changed active knockback in " + name)

	second_start = player.global_position
	player.health.clear_invulnerability()
	player.hurtbox.area_entered.emit(contact)
	assert(results.size() == 2 and results[-1].knockback_velocity == Vector3.LEFT * 8.0, "Second hit did not resolve independently in " + name)
	movement.add_push_velocity(Vector3.FORWARD * 2.0)
	await player.motion_resolved
	assert(
		absf(player.get_real_velocity().x + 8.0) < 0.01 and absf(player.get_real_velocity().z + 2.0) < 0.01,
		"Latest hit or environmental force was lost in " + name,
	)
	for tick: int in 18:
		await player.motion_resolved
	assert(not movement.has_knockback() and movement.allows_movement_input(), "Expired knockback retained movement control in " + name)
	assert(absf(second_start.x - player.global_position.x - 1.0) < 0.12, "Unobstructed knockback missed its travel target in " + name)
	player.hurtbox.hit_resolved.disconnect(record_hit)
	player.global_position = start
	player.velocity = Vector3.ZERO
	player.health.reset()
	contact.free()
	attacker.free()


func _test_knockback_wall(player: PlayerEntity, movement: PlayerMovementComponent) -> void:
	var start: Vector3 = player.global_position
	var wall: StaticBody3D = StaticBody3D.new()
	var collision: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(0.2, 3.0, 5.0)
	collision.shape = box
	wall.add_child(collision)
	wall.position = start + Vector3.RIGHT * 0.55
	add_child(wall)
	await get_tree().physics_frame

	movement.apply_knockback(Vector3(1.0, 0.0, 1.0).normalized() * 8.0)
	for tick: int in 8:
		await player.motion_resolved
		if player.is_on_wall():
			break
	assert(player.is_on_wall() and movement.has_knockback(), "Diagonal push did not meet wall with speed remaining in " + name)
	var wall_contact: Vector3 = player.global_position
	wall.queue_free()
	await wall.tree_exited
	for tick: int in 12:
		await player.motion_resolved
	assert(is_equal_approx(player.global_position.x, wall_contact.x), "Stored knockback still pushed into removed wall in " + name)
	assert(player.global_position.z > wall_contact.z and not movement.has_knockback(), "Wall did not preserve and decay tangent motion in " + name)
	player.global_position = start
	player.velocity = Vector3.ZERO


func _test_knockback_tuning_and_combat_input(player: PlayerEntity, movement: PlayerMovementComponent, melee: MeleeCombatController) -> void:
	var input: InputController = player.get_node(^"%InputController")
	var original_movement: Movement = movement.movement
	movement.movement = original_movement.duplicate()
	movement.movement.knockback_deceleration = 16.0
	movement.movement.knockback_multiplier = 0.0
	var events: Array[StringName] = []
	var record_start: Callable = func() -> void:
		events.append(&"started")
	var record_finish: Callable = func() -> void:
		assert(not movement.has_knockback(), "Knockback finished before clearing state in " + name)
		events.append(&"finished")
	movement.knockback_started.connect(record_start)
	movement.knockback_finished.connect(record_finish)

	movement.apply_knockback(Vector3.RIGHT * 8.0)
	assert(events.is_empty() and not movement.has_knockback(), "Immune movement accepted knockback in " + name)
	movement.movement.knockback_multiplier = 0.5
	movement.apply_knockback(Vector3.LEFT * 8.0)
	movement.apply_knockback(Vector3.RIGHT * 8.0)
	assert(events == [&"started"], "Replacing knockback restarted its lifecycle in " + name)

	_attack_component.reset_cooldown()
	var accepted_before: int = _accepted
	movement.disable_movement(INF)
	input.attack_pressed.emit()
	assert(_accepted == accepted_before and _attack_component.can_attack(), "Movement lock accepted melee input in " + name)
	movement.enable_movement()
	input.attack_pressed.emit()
	assert(_accepted == accepted_before + 1, "Knockback blocked melee input in " + name)
	melee.interrupt_attack()
	_attack_component.reset_cooldown()

	movement.apply_knockback_to_motion(Vector3.ZERO)
	assert(is_equal_approx(player.velocity.x, 4.0), "Knockback multiplier missed incoming push in " + name)
	movement.finish_knockback_step(0.125)
	movement.apply_knockback_to_motion(Vector3.ZERO)
	assert(is_equal_approx(player.velocity.x, 2.0) and events == [&"started"], "Custom knockback deceleration was ignored in " + name)
	movement.finish_knockback_step(0.125)
	assert(events == [&"started", &"finished"], "Expired knockback did not finish once in " + name)
	movement.apply_knockback(Vector3.LEFT * 8.0)
	movement.clear_knockback()
	movement.clear_knockback()
	assert(events == [&"started", &"finished", &"started", &"finished"], "Cancelled knockback did not finish once in " + name)

	movement.knockback_started.disconnect(record_start)
	movement.knockback_finished.disconnect(record_finish)
	movement.movement = original_movement
	player.velocity = Vector3.ZERO
#endregion


#region Projectile sources
func _test_projectile_source(player: PlayerEntity, animation: AnimationController) -> Projectile:
	var projectile_attack: ProjectileAttackComponent = player.get_node(^"%ProjectileAttackComponent")
	var attack: ProjectileAttack = projectile_attack.projectile_attack
	var attack_ignoring_source: ProjectileAttack = ProjectileAttack.new()
	attack_ignoring_source.projectile_scene = attack.projectile_scene
	attack_ignoring_source.damage = attack.damage
	var origin: Vector3 = Vector3.UP * 30.0
	var projectile: Projectile = _launch_test_projectile(player, attack_ignoring_source, origin)
	projectile.set_physics_process(false)
	var hitbox: Hitbox = projectile.get_node("%Hitbox")
	assert(hitbox.get_attributed_actor() == player, "Projectile lost caster attribution in " + name)
	var health_before: int = player.health.current_health
	player.hurtbox.area_entered.emit(hitbox)
	assert(player.health.current_health == health_before and not projectile.is_queued_for_deletion(), "Default projectile hit its caster in " + name)

	CombatFixtures.grant_invulnerability(player.health)
	var fireball_during_invulnerability: Projectile = _launch_test_projectile(player, attack, origin)
	var invulnerable_hitbox: Hitbox = fireball_during_invulnerability.get_node(^"%Hitbox")
	player.hurtbox.area_entered.emit(invulnerable_hitbox)
	assert(
		player.health.current_health == health_before and fireball_during_invulnerability.is_queued_for_deletion(),
		"Invulnerable target did not consume the projectile without taking damage in " + name,
	)
	player.health.clear_invulnerability()

	var fireball: Projectile = _launch_test_projectile(player, attack, origin)
	var fireball_hitbox: Hitbox = fireball.get_node("%Hitbox")
	player.hurtbox.area_entered.emit(fireball_hitbox)
	assert(
		player.health.current_health == health_before - attack.damage and fireball.is_queued_for_deletion(),
		"Fireball missed its caster in " + name,
	)
	player.health.reset()
	animation.abort_action(AnimKeys.Action.HIT)
	return projectile
#endregion


#region Lifecycle
func _test_lifecycle(player: PlayerEntity, animation: AnimationController) -> void:
	var input: InputController = player.get_node(^"%InputController")
	input.attack_pressed.emit()
	assert(animation.is_action_running(AnimKeys.Action.MELEE), "Could not start swing before disable in " + name)
	player.disable_entity()
	assert(
		not animation.is_action_running(AnimKeys.Action.MELEE) and not _attack_component.can_attack(),
		"Disable did not interrupt melee while preserving cooldown in " + name,
	)
	player.revive()
	assert(_attack_component.can_attack(), "Revive did not reset melee cooldown in " + name)

	player.disable_entity()
	input.attack_pressed.emit()
	assert(_attack_component.can_attack() and not animation.is_action_running(AnimKeys.Action.MELEE), "Disabled entity could attack in " + name)
	player.revive()
	player.respawn(CheckpointManager.CHECKPOINT_RESPAWN_DELAY, player.global_transform)
	input.attack_pressed.emit()
	assert(_attack_component.can_attack() and not animation.is_action_running(AnimKeys.Action.MELEE), "Respawn startup spent cooldown in " + name)
	await PossessionManager.player_respawn_arrived
	input.attack_pressed.emit()
	assert(_attack_component.can_attack() and not animation.is_action_running(AnimKeys.Action.MELEE), "Respawn fade spent cooldown in " + name)
	await PossessionManager.player_finished_respawning

	input.attack_pressed.emit()
	assert(animation.is_action_running(AnimKeys.Action.MELEE), "Respawn blocked next valid swing in " + name)
	var lethal: Attack = Attack.new()
	lethal.hitkill = true
	lethal.knockback_speed = 8.0
	var attacker: Node3D = Node3D.new()
	add_child(attacker)
	attacker.global_position = player.global_position + Vector3.RIGHT
	var contact: Hitbox = create_contact_probe(attacker)
	contact.attack = lethal.with_delivery(HitDelivery.Approach.FROM_SOURCE, attacker)
	var lethal_hits: Array[HitResult] = []
	player.hurtbox.hit_resolved.connect(lethal_hits.append, CONNECT_ONE_SHOT)
	player.hurtbox.area_entered.emit(contact)
	assert(lethal_hits.size() == 1 and lethal_hits[0].knockback_velocity == Vector3.ZERO, "Lethal hit published knockback in " + name)
	contact.free()
	attacker.free()
	assert(player.hitbox.attack == null and not animation.is_action_running(AnimKeys.Action.MELEE), "Death retained an active swing in " + name)
	assert(not input.is_processing_input(), "Death left input enabled in " + name)
	_attack_component.reset_cooldown()
	input.attack_pressed.emit()
	assert(_attack_component.can_attack() and not animation.is_action_running(AnimKeys.Action.MELEE), "Dead input spent cooldown in " + name)

	var weapon_visual: WeaponVisual = player.get_node(^"%WeaponVisual")
	var trail: Trail3D = weapon_visual.swing_trail
	assert(trail.process_mode == Node.PROCESS_MODE_INHERIT, "Swings before death never enabled trail in " + name)
	player.revive()
	assert(trail.process_mode == Node.PROCESS_MODE_DISABLED, "Trail kept processing during zero scale respawn pose in " + name)
#endregion


#region Strafe input
func _test_shift_strafe(tree: AnimationTree, movement: PlayerMovementComponent) -> void:
	var blend_path: StringName = AnimParams.blend_position(&"standing")
	for key: Key in [KEY_A, KEY_D]:
		_send_key(KEY_SHIFT, true, true)
		_send_key(key, true, true)
		_send_key(KEY_W, true, true)
		await movement.movement_direction_changed
		var diagonal: Vector2 = tree.get(blend_path)
		_send_key(KEY_W, false, true)
		await movement.movement_direction_changed
		var lateral: Vector2 = tree.get(blend_path)
		_send_key(key, false, true)
		_send_key(KEY_SHIFT, false, false)
		await movement.movement_direction_changed
		var idle: Vector2 = tree.get(blend_path)
		assert(
			diagonal.length() > 0.9 and lateral.length() > 0.9 and not diagonal.is_equal_approx(lateral),
			"Shift sequence did not update movement blend in " + name,
		)
		assert(idle.is_zero_approx(), "Shift sequence retained movement blend after release in " + name)
	print("Shift strafe regression test completed")


func _send_key(key: Key, pressed: bool, shift: bool) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = key
	event.pressed = pressed
	event.shift_pressed = shift
	Input.parse_input_event(event)
	Input.flush_buffered_events()
#endregion
