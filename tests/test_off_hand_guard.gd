extends ProjectTest

## Exercises off-hand purchases, persistence and guard through the authored player scene

const PLAYER: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
const WOOD: StringName = &"off_hand.wooden_shield"
const STONE: StringName = &"off_hand.stone_shield"
const WAND: StringName = &"off_hand.water_wand"
const EMPTY: StringName = &"off_hand.empty"
const HOLD_VERIFICATION_TIME: float = 1.2

var _player: PlayerEntity
var _guard: GuardController
var _animation: AnimationController
var _cosmetics: CosmeticsController
var _off_hand_visual: OffHandVisual
var _attacker: Node3D
var _incoming_hit: Hitbox
var _health_at_block: Array[int] = []
var _hit_results: Array[HitResult] = []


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

	_player = PLAYER.instantiate()
	_player.position.y = 0.2
	add_child(_player)
	_guard = _player.get_node(^"%GuardController")
	_animation = _player.get_node(^"%AnimationController")
	_cosmetics = _player.get_node(^"%CosmeticsController")
	_off_hand_visual = _player.get_node(^"%OffHandVisual")
	_player.hurtbox.hit_resolved.connect(_record_hit)
	_attacker = Node3D.new()
	add_child(_attacker)
	_incoming_hit = create_contact_probe(_attacker)
	var attack: Attack = Attack.new()
	attack.damage = 20
	_incoming_hit.attack = _melee_delivery(attack)

	_test_equipment()
	ApplicationStateManager.request_play_from_save()
	var movement: PlayerMovementComponent = _player.get_node(^"%MovementComponent")
	await movement.landed
	assert(_player.is_on_floor(), "Player did not land in " + name)
	await _test_block_timing()
	await _test_held_trigger()
	_test_guard_arc()
	await _test_block_attack()
	await _test_projectile_and_hazard()
	await _test_unblockable_attack()
	await _test_cancellation()

	_incoming_hit.free()
	ApplicationStateManager.request_main_menu()
	if not was_paused:
		release_main_menu_pause()
	MusicController.set_direction_enabled(true)
	print("Off-hand guard test completed")


#region Equipment
func _test_equipment() -> void:
	var economy: EconomyController = _player.get_node(^"%EconomyController")
	var save: PlayerSaveController = _player.get_node(^"%PlayerSaveController")
	var weapons: WeaponController = _player.get_node(^"%WeaponController")
	var off_hand_slot: CosmeticAsset.Slot = CosmeticAsset.Slot.OFF_HAND
	var default_weapon: WeaponAsset = weapons.equipped_weapon
	assert(_cosmetics.get_equipped_id(off_hand_slot) == EMPTY and not _guard.try_start(), "Empty hand enabled guard in " + name)
	assert(not _cosmetics.buy_or_equip(WOOD) and not _cosmetics.owns(WOOD), "Unaffordable shield was acquired in " + name)
	var price: int = _cosmetics.catalog.get_asset(WOOD).price
	economy.add_gold(price)
	assert(_cosmetics.buy_or_equip(WOOD) and economy.gold == 0, "Shield purchase did not spend its price in " + name)
	assert(_cosmetics.buy_or_equip(WOOD) and economy.gold == 0, "Buying an owned shield charged again in " + name)
	assert(_off_hand_visual.socket.get_child_count() == 1, "Shield was not mounted once in " + name)
	var wooden_shield: Node3D = _off_hand_visual.socket.get_child(0)
	assert(wooden_shield.position.z > 0.0, "Wooden shield was not mounted outside the hand in " + name)

	var two_handed: WeaponAsset = default_weapon.duplicate()
	two_handed.requires_both_hands = true
	weapons.equip_weapon(two_handed)
	assert(_cosmetics.get_equipped_id(off_hand_slot) == WOOD, "Two-handed equip discarded off-hand selection in " + name)
	assert(_off_hand_visual.socket.get_child_count() == 0 and not _guard.try_start(), "Two-handed equip left active shield in " + name)
	weapons.equip_weapon(default_weapon)
	assert(_off_hand_visual.socket.get_child_count() == 1, "Compatible weapon did not restore shield in " + name)

	var data: PlayerSaveData = PlayerSaveData.new()
	save.build_save_data(data)
	assert(data.acquired_cosmetic_ids.has(WOOD) and data.equipped_ids.has(WOOD), "Save omitted shield in " + name)
	_cosmetics.reset()
	save.apply_save_data(data)
	assert(_cosmetics.owns(WOOD) and _cosmetics.get_equipped_id(off_hand_slot) == WOOD, "Save did not restore shield in " + name)
	var unequipped_data: PlayerSaveData = data.duplicate()
	unequipped_data.equipped_ids = data.equipped_ids.duplicate()
	unequipped_data.equipped_ids.erase(WOOD)
	save.apply_save_data(unequipped_data)
	assert(_cosmetics.get_equipped_id(off_hand_slot) == EMPTY, "Missing slot did not resolve to empty hand in " + name)
	assert(_cosmetics.owns(WOOD) and _off_hand_visual.socket.get_child_count() == 0, "Missing slot changed ownership or kept shield mesh in " + name)

	_cosmetics.acquire(WAND)
	_cosmetics.equip(WAND)
	assert(_off_hand_visual.socket.get_child_count() == 1 and not _guard.try_start(), "Wand provided a shield ability in " + name)
	var wand: Node3D = _off_hand_visual.socket.get_child(0)
	assert(wand.transform.is_equal_approx(Transform3D.IDENTITY), "Wand moved out of its original grip in " + name)
	_cosmetics.equip(WOOD)
#endregion


#region Guard and combat contact
func _test_block_timing() -> void:
	var definition: Attack = _incoming_hit.attack.get_definition()
	definition.knockback_speed = 8.0
	_send_guard(true)
	_send_guard(false)
	assert(_guard.perfect_window_timer.is_stopped(), "Released guard left its perfect window open in " + name)
	_send_guard(true)
	assert(_animation.is_action_running(AnimKeys.Action.GUARD), "Guard did not restart on a same-frame press in " + name)
	assert(not _animation.request_action(AnimKeys.Action.MELEE), "Melee interrupted held guard in " + name)

	var full_health: int = _player.health.current_health
	_contact(Vector3.BACK)
	assert(_player.health.current_health == full_health, "Guard was not effective on press in " + name)
	assert(_hit_results.size() == 1 and _hit_results[0].outcome == HitResult.Outcome.PERFECT_BLOCK, "Perfect block has wrong outcome in " + name)
	assert(_hit_results[0].health_lost == 0, "Perfect block reported health loss in " + name)
	assert(_hit_results[0].knockback_velocity == Vector3.ZERO, "Perfect block published knockback in " + name)
	assert(not _animation.is_action_running(AnimKeys.Action.BLOCK_HIT), "Perfect block played the damage reaction in " + name)
	_send_guard(false)
	_send_guard(true)
	_contact(Vector3.BACK)
	assert(_hit_results.size() == 2 and _hit_results[1].outcome == HitResult.Outcome.PERFECT_BLOCK, "Repeat guard failed in " + name)

	_contact(Vector3.BACK)
	assert(_player.health.current_health == full_health - 11, "Held shield did not take chip damage in " + name)
	assert(_animation.is_action_running(AnimKeys.Action.BLOCK_HIT), "Chip damage did not play the block reaction in " + name)
	assert(_health_at_block == [full_health, full_health, full_health - 11], "Block feedback preceded health resolution in " + name)
	assert(_hit_results.size() == 3 and _hit_results[2].outcome == HitResult.Outcome.BLOCK, "Chip damage has wrong outcome in " + name)
	assert(_hit_results[2].health_lost == 11 and _hit_results[2].attack == definition, "Chip damage has wrong result in " + name)
	assert(_hit_results[2].knockback_velocity == Vector3.ZERO, "Chip damage published knockback in " + name)
	definition.knockback_speed = 0.0
	assert(definition.damage == 20 and definition.delivery == null, "Guard modified the shared attack in " + name)
	await get_tree().create_timer(HOLD_VERIFICATION_TIME, false, true).timeout
	assert(_animation.is_action_running(AnimKeys.Action.GUARD), "Held guard ended after its pose blend in " + name)
	_send_guard(false)
	assert(not _animation.is_action_running(AnimKeys.Action.GUARD), "Release kept guard animation active in " + name)

	_cosmetics.acquire(STONE)
	_cosmetics.equip(STONE)
	var stone_shield: Node3D = _off_hand_visual.socket.get_child(0)
	assert(stone_shield.position.z > 0.0, "Stone shield was not mounted outside the hand in " + name)
	_player.health.reset()
	_send_guard(true)
	assert(_animation.is_action_running(AnimKeys.Action.GUARD), "Stone shield did not start guarding in " + name)
	assert(is_equal_approx(_guard.perfect_window_timer.wait_time, 0.1), "Stone shield perfect window used wrong duration in " + name)
	await _guard.perfect_window_timer.timeout
	_contact(Vector3.BACK)
	assert(_hit_results[-1].outcome == HitResult.Outcome.BLOCK, "Stone shield did not block in " + name)
	assert(_player.health.current_health == full_health - 5, "Stone shield did not mitigate more damage in " + name)
	_player.health.clear_invulnerability()
	_contact(Vector3.FORWARD)
	assert(_hit_results[-1].outcome == HitResult.Outcome.HIT, "Guard stopped a rear hit in " + name)
	assert(_player.health.current_health == full_health - 25, "Rear hit lost damage in " + name)
	assert(_animation.is_action_running(AnimKeys.Action.GUARD), "Rear hit interrupted held guard in " + name)
	_send_guard(false)
	while _animation.is_action_running(AnimKeys.Action.HIT):
		await get_tree().physics_frame


## Analog input sends pressed event on every change while held, and released event on every change below deadzone
func _test_held_trigger() -> void:
	var input: InputController = _player.get_node(^"%InputController")
	var presses: Array[bool] = []
	var record_press: Callable = func() -> void:
		presses.append(true)
	input.guard_pressed.connect(record_press)
	get_viewport().gui_release_focus()

	await _send_guard_trigger(0.3)
	assert(_animation.is_action_running(AnimKeys.Action.GUARD), "Light trigger pull did not start guard in " + name)
	await _send_guard_trigger(0.8)
	assert(presses.size() == 1, "Held trigger pressed guard %d times in %s" % [presses.size(), name])
	_guard.cancel()
	await _send_guard_trigger(1.0)
	assert(not _animation.is_action_running(AnimKeys.Action.GUARD), "Held trigger restarted cancelled guard in " + name)
	await _send_guard_trigger(0.0)

	await _send_guard_trigger(1.0)
	assert(_animation.is_action_running(AnimKeys.Action.GUARD), "Second trigger pull did not start guard in " + name)
	await _send_guard_trigger(0.0)
	assert(not _animation.is_action_running(AnimKeys.Action.GUARD), "Released trigger kept guard in " + name)

	_send_guard(true)
	await _send_guard_trigger(0.1)
	assert(_animation.is_action_running(AnimKeys.Action.GUARD), "Resting trigger dropped guard held by mouse in " + name)
	_send_guard(false)
	assert(not _animation.is_action_running(AnimKeys.Action.GUARD), "Mouse release kept guard after trigger noise in " + name)
	await _send_guard_trigger(0.0)
	input.guard_pressed.disconnect(record_press)


func _test_guard_arc() -> void:
	var shield: OffHandCosmetic = _cosmetics.catalog.get_asset(STONE)
	var original_profile: ShieldGuardProfile = shield.equipment.guard
	var profile: ShieldGuardProfile = original_profile.duplicate()
	_attacker.global_position = _guard.facing.global_position + _guard.facing.global_basis.x
	_guard.equip(profile)
	assert(_guard.try_start(), "Guard did not start with the default arc in " + name)
	var outside_arc: HitContext = HitContext.new(_incoming_hit.attack)
	_guard.resolve_contact(outside_arc)
	assert(outside_arc.outcome == HitResult.Outcome.HIT, "Default guard arc covered a side hit in " + name)
	profile.guard_arc_degrees = 180.0
	_guard.equip(profile)
	assert(_guard.try_start(), "Guard did not start with the shield arc in " + name)
	var at_arc_edge: HitContext = HitContext.new(_incoming_hit.attack)
	_guard.resolve_contact(at_arc_edge)
	assert(at_arc_edge.outcome == HitResult.Outcome.PERFECT_BLOCK, "Wide shield did not cover the edge of its arc in " + name)
	_guard.equip(original_profile)


func _test_block_attack() -> void:
	var input: InputController = _player.get_node(^"%InputController")
	var melee: MeleeCombatController = _player.get_node(^"%MeleeCombatController")
	var attacks: AttackComponent = _player.get_node(^"%AttackComponent")
	var normal_damage: int = attacks.get_effective_attack().damage
	var target: Node3D = _spawn_block_target(melee.block_attack_shape.global_position)
	var health: HealthComponent = target.get_node(^"Health")
	var hurtbox: Hurtbox = target.get_node(^"Hurtbox")
	var hit_results: Array[HitResult] = []
	hurtbox.hit_resolved.connect(
		func(result: HitResult) -> void:
			hit_results.append(result),
	)
	_player.health.reset()
	_send_guard(true)
	assert(not melee.try_attack() and attacks.can_attack(), "Ordinary melee implicitly requested a shield bash in " + name)
	input.attack_pressed.emit()
	assert(_animation.is_action_running(AnimKeys.Action.BLOCK_ATTACK), "Attack input missed the block attack in " + name)
	assert(not attacks.can_attack() and _player.hitbox.attack == null, "Block attack skipped cooldown or windup in " + name)
	var contact_opened: bool = false
	while _animation.is_action_running(AnimKeys.Action.BLOCK_ATTACK):
		await get_tree().physics_frame
		if not melee.block_attack_shape.disabled:
			contact_opened = true
	assert(contact_opened, "Block attack clip never opened its contact window in " + name)
	var expected_damage: int = roundi(float(normal_damage) / 2.0)
	assert(health.current_health == health.max_health - expected_damage, "Shield attack did not deal half melee damage in " + name)
	assert(hit_results.size() == 1 and hit_results[0].health_lost == expected_damage, "Shield attack reported wrong health loss in " + name)
	assert(hit_results[0].attack == attacks.get_effective_attack(), "Shield attack reported wrong attack definition in " + name)
	assert(hit_results[0].outcome == HitResult.Outcome.HIT, "Shield attack did not report a hit in " + name)
	assert(attacks.get_effective_attack().damage == normal_damage, "Shield attack modified normal damage in " + name)
	assert(_animation.is_action_running(AnimKeys.Action.GUARD), "Block attack dropped held guard in " + name)
	assert(melee.block_attack_shape.disabled and _player.hitbox.attack == null, "Block attack left contact active in " + name)
	target.queue_free()

	attacks.reset_cooldown()
	input.attack_pressed.emit()
	assert(_animation.is_action_running(AnimKeys.Action.BLOCK_ATTACK), "Repeated block attack was rejected in " + name)
	while melee.block_attack_shape.disabled and _animation.is_action_running(AnimKeys.Action.BLOCK_ATTACK):
		await get_tree().physics_frame
	assert(_player.hitbox.attack != null, "Repeated block attack never reached contact in " + name)
	_contact(Vector3.BACK)
	assert(_animation.is_action_running(AnimKeys.Action.BLOCK_HIT), "Chip damage during block attack missed reaction in " + name)
	assert(_animation.is_action_running(AnimKeys.Action.BLOCK_ATTACK), "Block reaction interrupted the shield attack in " + name)
	assert(_player.hitbox.attack != null, "Block reaction closed the shield contact early in " + name)
	while _animation.is_action_running(AnimKeys.Action.BLOCK_ATTACK):
		await get_tree().physics_frame
	assert(melee.block_attack_shape.disabled and _player.hitbox.attack == null, "Shield contact stayed open after recovery in " + name)
	assert(_animation.is_action_running(AnimKeys.Action.GUARD), "Block reaction dropped held guard in " + name)
	_send_guard(false)
	while _animation.is_action_running(AnimKeys.Action.BLOCK_HIT):
		await get_tree().physics_frame


func _spawn_block_target(position: Vector3) -> Node3D:
	var target: Node3D = Node3D.new()
	var health: HealthComponent = HealthComponent.new()
	health.name = &"Health"
	health.health = Health.new()
	target.add_child(health)
	var hurtbox: Hurtbox = Hurtbox.new()
	hurtbox.name = &"Hurtbox"
	hurtbox.health = health
	hurtbox.collision_layer = 0
	hurtbox.collision_mask = 32768
	target.add_child(hurtbox)
	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.shape = BoxShape3D.new()
	hurtbox.add_child(collision)
	hurtbox.owner = target
	target.position = position
	add_child(target)
	return target


func _test_projectile_and_hazard() -> void:
	_player.health.reset()
	_send_guard(true)
	assert(_animation.is_action_running(AnimKeys.Action.GUARD), "Guard did not start for projectile test in " + name)
	var result_count: int = _hit_results.size()
	CombatFixtures.grant_invulnerability(_player.health)
	_contact(Vector3.BACK)
	assert(_hit_results.size() == result_count, "An invulnerable contact reported a resolved hit in " + name)
	_player.health.clear_invulnerability()
	var attack_component: ProjectileAttackComponent = _player.get_node(^"%ProjectileAttackComponent")
	var attack: ProjectileAttack = attack_component.projectile_attack
	var projectile: Projectile = attack.projectile_scene.instantiate()
	projectile.position = _player.global_position + Vector3(0.0, 0.55, 1.0)
	add_child(projectile)
	projectile.launch(attack, _player, Vector3.FORWARD, _player.collision_shape, [Groups.PLAYERS])
	await projectile.tree_exited
	assert(_hit_results.size() == result_count + 1, "Projectile did not report exactly one result in " + name)
	assert(_hit_results[-1].outcome == HitResult.Outcome.PERFECT_BLOCK, "Projectile despawned without a perfect block in " + name)
	assert(_player.health.current_health == _player.health.max_health, "Perfect projectile block dealt damage in " + name)

	_incoming_hit.attack = _incoming_hit.attack.get_definition()
	_contact(Vector3.BACK)
	assert(_hit_results.size() == result_count + 2 and _hit_results[-1].outcome == HitResult.Outcome.HIT, "Guard intercepted a hazard in " + name)
	assert(_player.health.current_health == _player.health.max_health - 20, "Guard mitigated a hazard in " + name)
	_send_guard(false)
	while _animation.is_action_running(AnimKeys.Action.HIT):
		await get_tree().physics_frame


func _test_unblockable_attack() -> void:
	_player.health.reset()
	_send_guard(true)
	assert(_animation.is_action_running(AnimKeys.Action.GUARD), "Guard did not start for unblockable test in " + name)
	var attack: Attack = Attack.new()
	attack.damage = 20
	attack.unblockable = true
	_incoming_hit.attack = _melee_delivery(attack)
	var result_count: int = _hit_results.size()
	_contact(Vector3.BACK)
	assert(_hit_results.size() == result_count + 1 and _hit_results[-1].outcome == HitResult.Outcome.HIT, "Unblockable hit entered guard in " + name)
	assert(_player.health.current_health == _player.health.max_health - 20, "Unblockable hit lost damage in " + name)
	_send_guard(false)
	while _animation.is_action_running(AnimKeys.Action.HIT):
		await get_tree().physics_frame


func _test_cancellation() -> void:
	_send_guard(true)
	PauseManager.request_pause(PauseManager.Source.DEBUG, self)
	assert(not _animation.is_action_running(AnimKeys.Action.GUARD), "Pause left guard active in " + name)
	_send_guard(false)
	PauseManager.release_pause(PauseManager.Source.DEBUG, self)

	_send_guard(true)
	assert(_animation.is_action_running(AnimKeys.Action.GUARD), "Guard did not restart after pause in " + name)
	_cosmetics.equip(EMPTY)
	assert(not _animation.is_action_running(AnimKeys.Action.GUARD), "Unequipping shield left guard active in " + name)
	_send_guard(false)

	_cosmetics.equip(WOOD)
	_send_guard(true)
	_player.respawn(0.0, _player.global_transform)
	assert(not _animation.is_action_running(AnimKeys.Action.GUARD), "Respawn left guard active in " + name)
	_send_guard(false)
	await PossessionManager.player_finished_respawning
	assert(not _animation.is_action_running(AnimKeys.Action.GUARD), "Respawn restarted guard without a press in " + name)

	_send_guard(true)
	assert(_animation.is_action_running(AnimKeys.Action.GUARD), "Guard did not restart after respawn in " + name)
	var lethal: Attack = Attack.new()
	lethal.hitkill = true
	_incoming_hit.attack = _melee_delivery(lethal)
	_contact(Vector3.BACK)
	assert(
		_player.health.current_health == 0 and not _animation.is_action_running(AnimKeys.Action.GUARD),
		"Guard intercepted a lethal hazard in " + name,
	)
	assert(not _animation.is_action_running(AnimKeys.Action.HIT), "Lethal hit started a hit reaction in " + name)
	var feedback: EntityDamageFeedback = _player.get_node(^"%EntityDamageFeedback")
	assert(feedback._material.albedo_color == EntityDamageFeedback.DAMAGE_FLASH_COLOR, "Lethal hit lost its flash in " + name)
	assert(feedback._tween == null or not feedback._tween.is_valid(), "Lethal hit started a flash tween after death in " + name)
	_send_guard(false)


func _record_hit(result: HitResult) -> void:
	_hit_results.append(result)
	if result.outcome != HitResult.Outcome.HIT:
		_health_at_block.append(_player.health.current_health)


func _melee_delivery(attack: Attack) -> Attack:
	return attack.with_delivery(HitDelivery.Approach.FROM_SOURCE, _attacker)


func _contact(offset: Vector3) -> void:
	_attacker.global_position = _player.global_position + offset
	_player.hurtbox.area_entered.emit(_incoming_hit)


func _send_guard(pressed: bool) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


## Sent on process frame, just pressed checks fail for events flushed inside physics tick
func _send_guard_trigger(strength: float) -> void:
	await get_tree().process_frame
	var event: InputEventJoypadMotion = InputEventJoypadMotion.new()
	event.axis = JOY_AXIS_TRIGGER_LEFT
	event.axis_value = strength
	Input.parse_input_event(event)
	Input.flush_buffered_events()
#endregion
