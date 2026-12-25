extends ProjectTest

## Verifies dash evasion window through authored player scene [br]
## Delivered attacks pass through, world penalties still land, window ends with dash on every termination path

const PLAYER: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
const ENEMY: PackedScene = preload("uid://cq301lp0jblvc") # enemy_template.tscn
const MONSTER: PackedScene = preload("uid://pw00l1dbonu4") # monster_template.tscn
const FLYING_MONSTER: PackedScene = preload("uid://gl5wur2v0sx") # flying_monster_template.tscn
const UI_SCENE: PackedScene = preload("uid://cwgqh61gpa36j") # ui.tscn
const DASH: SkillDefinition = preload("uid://dq338q84ai7to") # dash.tres
const DASH_EVASION: StatusEffect = preload("uid://xxjtxnm1dcr8") # dash_evasion.tres
const START_POSITION: Vector3 = Vector3(0.0, 0.2, 0.0)
const ATTACK_DAMAGE: int = 5
const KNOCKBACK_SPEED: float = 8.0
const MAX_DASH_TICKS: int = 60

var _player: PlayerEntity
var _skills: SkillsController
var _movement: PlayerMovementComponent
var _attacker: Node3D
var _results: Array[HitResult] = []
var _sources: Array[Node3D] = []


func run_tests() -> void:
	MusicController.set_direction_enabled(false)
	MusicController.stop(0.0)
	var was_paused: bool = get_tree().paused
	var floor_body: StaticBody3D = _add_floor()

	_player = PLAYER.instantiate()
	_skills = _player.get_node(^"%SkillsController")
	_skills.startup_skills = [DASH]
	_movement = _player.get_node(^"%MovementComponent")
	_player.position = START_POSITION
	add_child(_player)
	_attacker = Node3D.new()
	add_child(_attacker)
	_player.hurtbox.hit_resolved.connect(_results.append)
	_player.hurtbox.hit_received.connect(_sources.append)
	ApplicationStateManager.request_play_from_save()
	await _movement.landed

	_test_shipped_wiring()
	_test_defense_phases()
	await _test_delivered_attacks_evaded()
	await _test_projectile_overlap()
	await _test_world_penalties_land()
	await _test_window_expiry()
	await _test_completion_ends_window()
	await _test_knockback_ends_window()
	await _test_external_lock_ends_window()
	await _test_other_source_survives()
	await _test_replacement_and_reset()
	await _test_control_loss()
	await _test_menu_input_stays_out_of_gameplay()
	await _test_respawn()
	await _test_death()

	ApplicationStateManager.request_main_menu()
	if not was_paused:
		release_main_menu_pause()
	_player.queue_free()
	_attacker.queue_free()
	floor_body.queue_free()
	MusicController.set_direction_enabled(true)
	print("Dash evasion test completed")


#region Fixture
func _add_floor() -> StaticBody3D:
	var floor_body: StaticBody3D = StaticBody3D.new()
	var collision: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = Vector3(200.0, 1.0, 200.0)
	collision.shape = shape
	collision.position.y = -0.5
	floor_body.add_child(collision)
	add_child(floor_body)
	return floor_body


func _create_attack() -> Attack:
	var attack: Attack = Attack.new()
	attack.damage = ATTACK_DAMAGE
	attack.knockback_speed = KNOCKBACK_SPEED
	return attack


## Starts fresh dash at start position, clearing cooldown and knockback left by earlier cases
func _dash() -> PlayerDashSkill:
	var dash: PlayerDashSkill = _skills.get_skill(DASH)
	dash.get_cooldown().reset()
	_movement.clear_knockback()
	assert(_movement.allows_movement_input(), "Previous dash left movement locked in " + name)
	_player.global_position = START_POSITION
	_player.velocity = Vector3.ZERO
	await _send_dash_key(true)
	await _send_dash_key(false)
	assert(dash.is_dashing() and _is_evading(), "Dash did not start with evasion in " + name)
	_assert_evasion_trail(true)
	return dash


## Resolves one contact from attacker, hazards deliver their attack without HitDelivery
func _strike(attack: Attack, delivered: bool = true) -> HitResult:
	_attacker.global_position = _player.global_position + Vector3.RIGHT
	var contact: Hitbox = create_contact_probe(_attacker)
	contact.attack = attack
	if delivered:
		contact.attack = attack.with_delivery(HitDelivery.Approach.FROM_SOURCE, _attacker)
	_results.clear()
	_player.hurtbox.area_entered.emit(contact)
	contact.free()
	if _results.is_empty():
		return null
	return _results.back()


func _launch_projectile() -> Projectile:
	var component: ProjectileAttackComponent = _player.get_node(^"%ProjectileAttackComponent")
	var projectile: Projectile = component.projectile_attack.projectile_scene.instantiate()
	projectile.position = _player.global_position + Vector3(0.0, 1.0, 2.0)
	add_child(projectile)
	projectile.launch(component.projectile_attack, _attacker, Vector3.FORWARD, _attacker, [])
	projectile.set_physics_process(false)
	return projectile


## Projectile must survive evaded contact with its attack still armed
func _assert_projectile_passes(context: String) -> void:
	var projectile: Projectile = _launch_projectile()
	var projectile_hitbox: Hitbox = projectile.get_node(^"%Hitbox")
	_results.clear()
	_player.hurtbox.area_entered.emit(projectile_hitbox)
	assert(
		_results.size() == 1 and _results[0].outcome == HitResult.Outcome.EVADE
		and not projectile.is_queued_for_deletion() and projectile_hitbox.attack != null,
		context + " projectile did not pass through evading player in " + name,
	)
	projectile.queue_free()


func _assert_dash_ended(dash: PlayerDashSkill, context: String) -> void:
	assert(not dash.is_dashing() and not _is_evading(), context + " left dash or its evasion active in " + name)
	_assert_evasion_trail(false)


func _assert_evasion_trail(active: bool) -> void:
	var trail: GPUParticles3D = _skills.vfx_controller._trails.get(DASH_EVASION.id)
	assert(trail and trail.visible == active and trail.emitting == active, "Evasion trail disagrees with active status in " + name)


func _is_evading() -> bool:
	return _player.status_manager.has_status_tag(StatusEffect.Tag.EVADING)


func _restore_health() -> void:
	_player.health.reset()


func _press_gamepad(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var event: InputEventJoypadButton = InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = pressed
		await _send_input(event)


## Dodge button also cancels menus, which needs UI most cases run without
func _send_dash_key(pressed: bool) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = KEY_CTRL
	event.pressed = pressed
	await _send_input(event)


## Sent on process frame, just pressed checks fail for events flushed inside physics tick
func _send_input(event: InputEvent) -> void:
	await get_tree().process_frame
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await get_tree().physics_frame


func _wait_ticks(count: int) -> void:
	for tick: int in range(count):
		await get_tree().physics_frame
#endregion


#region Cases
func _test_shipped_wiring() -> void:
	# Local read, preloaded constant properties fold into always-true asserts
	var evasion: StatusEffect = DASH_EVASION
	assert(evasion.tags.has(StatusEffect.Tag.EVADING), "dash_evasion.tres missing EVADING tag in " + name)
	assert(evasion.default_duration > 0.0, "dash_evasion.tres has no window in " + name)
	assert(evasion.stacking_scope == StatusEffect.StackingScope.PER_SOURCE, "dash_evasion.tres shares instances across sources in " + name)
	assert(evasion.cue and evasion.cue.trail_color.a > 0.0, "dash_evasion.tres has no visible window cue in " + name)
	assert(evasion.cue.trail_hide_on_end, "dash_evasion.tres trail remains visible after evasion ends in " + name)
	assert(_player.get_node(^"%EvasionController") is EvasionController, "Player missing EvasionController in " + name)
	for scene: PackedScene in [ENEMY, MONSTER, FLYING_MONSTER]:
		var entity: AggressiveEntity = scene.instantiate()
		assert(entity.get_node(^"%EvasionController") is EvasionController, "Missing EvasionController in " + scene.resource_path + " for " + name)
		entity.free()


func _test_defense_phases() -> void:
	var calls: Array[Hurtbox.DefensePhase] = []
	var mitigation: Callable = func(_context: HitContext) -> void:
		calls.append(Hurtbox.DefensePhase.MITIGATION)
	var avoidance: Callable = func(context: HitContext) -> void:
		calls.append(Hurtbox.DefensePhase.AVOIDANCE)
		context.avoid_damage(HitResult.Outcome.EVADE)
	_player.hurtbox.add_defense_resolver(mitigation)
	_player.hurtbox.add_defense_resolver(avoidance, Hurtbox.DefensePhase.AVOIDANCE)
	CombatFixtures.grant_invulnerability(_player.health)
	var result: HitResult = _strike(_create_attack())
	assert(result and result.outcome == HitResult.Outcome.EVADE, "Health eligibility prevented contact avoidance in " + name)
	assert(calls == [Hurtbox.DefensePhase.AVOIDANCE], "Mitigation ran after avoidance in " + name)
	_player.hurtbox.remove_defense_resolver(avoidance)
	assert(_strike(_create_attack()) == null and calls.size() == 1, "Mitigation ran during invulnerability in " + name)
	_player.health.clear_invulnerability()
	var attack: Attack = _create_attack()
	attack.knockback_speed = 0.0
	result = _strike(attack)
	assert(
		result and result.outcome == HitResult.Outcome.HIT and calls.back() == Hurtbox.DefensePhase.MITIGATION,
		"Mitigation skipped eligible hit in " + name,
	)
	_player.hurtbox.remove_defense_resolver(mitigation)
	_restore_health()


func _test_delivered_attacks_evaded() -> void:
	var dash: PlayerDashSkill = await _dash()
	var health_before: int = _player.health.current_health
	_sources.clear()
	var result: HitResult = _strike(_create_attack())
	assert(
		result != null and result.outcome == HitResult.Outcome.EVADE and result.health_lost == 0,
		"Dash did not evade delivered melee attack in " + name,
	)
	assert(_player.health.current_health == health_before and not _player.health.is_invulnerable(), "Evaded attack touched health in " + name)
	assert(not _movement.has_knockback() and dash.is_dashing(), "Evaded attack pushed player or ended dash in " + name)
	assert(_sources == [_attacker], "Evaded attack hid its attacker in " + name)
	_assert_projectile_passes("Dashing")
	dash.cancel()


func _test_projectile_overlap() -> void:
	var dash: PlayerDashSkill = await _dash()
	var projectile: Projectile = _launch_projectile()
	projectile.global_position = _player.global_position + Vector3.UP * 0.55
	projectile.set_physics_process(true)
	_results.clear()
	while _results.is_empty() and _is_evading():
		await get_tree().physics_frame
	assert(_results.size() == 1 and _results[0].outcome == HitResult.Outcome.EVADE, "Physics overlap did not report evasion in " + name)
	assert(
		is_instance_valid(projectile) and not projectile.is_queued_for_deletion() and projectile.is_physics_processing(),
		"Evaded projectile stopped flying in " + name,
	)
	projectile.queue_free()
	dash.cancel()


func _test_world_penalties_land() -> void:
	var dash: PlayerDashSkill = await _dash()
	var result: HitResult = _strike(_create_attack(), false)
	assert(
		result != null and result.outcome == HitResult.Outcome.HIT and result.health_lost == ATTACK_DAMAGE,
		"Dash evaded delivery-less hazard in " + name,
	)
	_restore_health()

	var piercing: Attack = _create_attack()
	piercing.knockback_speed = 0.0
	piercing.pierces_invulnerability = true
	result = _strike(piercing)
	assert(
		result != null and result.outcome == HitResult.Outcome.HIT and result.health_lost == ATTACK_DAMAGE,
		"Dash evaded invulnerability-piercing attack in " + name,
	)
	_restore_health()
	dash.cancel()


func _test_window_expiry() -> void:
	var dash: PlayerDashSkill = await _dash()
	_player.status_manager.update_timers(GameplayClock.now() + DASH_EVASION.default_duration)
	assert(not _is_evading() and dash.is_dashing(), "Evasion outlived its window in " + name)
	_assert_evasion_trail(false)
	var attack: Attack = _create_attack()
	attack.knockback_speed = 0.0
	var result: HitResult = _strike(attack)
	assert(result != null and result.outcome == HitResult.Outcome.HIT, "Expired evasion still avoided attack in " + name)
	_restore_health()
	dash.cancel()


func _test_completion_ends_window() -> void:
	var dash: PlayerDashSkill = _skills.get_skill(DASH)
	var full_duration: float = dash.dash_duration
	dash.dash_duration = DASH_EVASION.default_duration * 0.4
	await _dash()
	var started_at: float = GameplayClock.now()
	var ticks: int = 0
	while dash.is_dashing() and ticks < MAX_DASH_TICKS:
		await get_tree().physics_frame
		ticks += 1
	assert(not dash.is_dashing(), "Short dash never finished in " + name)
	assert(GameplayClock.now() - started_at < DASH_EVASION.default_duration and not _is_evading(), "Evasion outlived finished dash in " + name)
	_assert_evasion_trail(false)
	dash.dash_duration = full_duration


func _test_knockback_ends_window() -> void:
	var dash: PlayerDashSkill = await _dash()
	_movement.apply_knockback(Vector3.LEFT * KNOCKBACK_SPEED)
	_assert_dash_ended(dash, "Knockback")
	assert(not _movement.is_movement_locked(), "Knockback kept dash movement lock in " + name)
	_movement.clear_knockback()
	dash = await _dash()
	dash.cancel()


func _test_external_lock_ends_window() -> void:
	var dash: PlayerDashSkill = await _dash()
	_movement.disable_movement(INF)
	_assert_dash_ended(dash, "External movement lock")
	assert(_movement.is_movement_locked(), "Dash cancellation released external movement lock in " + name)
	_movement.enable_movement()


func _test_other_source_survives() -> void:
	var dash: PlayerDashSkill = await _dash()
	var spec: StatusSpec = StatusSpec.new(DASH_EVASION)
	spec.source_id = _attacker.get_instance_id()
	var other: ActiveStatusEffect = _player.status_manager.apply_status(spec)
	dash.cancel()
	assert(other.is_active and _is_evading(), "Dash ended evasion owned by another source in " + name)
	_assert_evasion_trail(true)
	_player.status_manager.remove_status(other)
	assert(not _is_evading(), "Removing other source left evasion in " + name)
	_assert_evasion_trail(false)


func _test_replacement_and_reset() -> void:
	var old_dash: PlayerDashSkill = await _dash()
	_skills.unlock(DASH)
	assert(old_dash.is_queued_for_deletion(), "Replaced dash was not freed in " + name)
	_assert_dash_ended(old_dash, "Replacement")
	var new_dash: PlayerDashSkill = _skills.get_skill(DASH)
	assert(_movement.allows_movement_input(), "Replaced dash retained movement lock in " + name)
	# Starts before old instance is freed at frame end, its late _exit_tree must not end this dash
	new_dash._start_dash()
	await _wait_ticks(2)
	assert(not is_instance_valid(old_dash), "Replaced dash outlived its frame in " + name)
	assert(new_dash.is_dashing() and _is_evading(), "Freed dash ended its replacement in " + name)

	_skills.reset()
	_assert_dash_ended(new_dash, "Skill reset")
	assert(_movement.allows_movement_input(), "Skill reset retained movement lock in " + name)
	await get_tree().process_frame


func _test_control_loss() -> void:
	var dash: PlayerDashSkill = await _dash()
	_player.set_state(PlayerEntity.PlayerState.IN_VEHICLE)
	_assert_dash_ended(dash, "Vehicle")
	_player.set_state(PlayerEntity.PlayerState.ACTIVE)

	dash = await _dash()
	_player.set_state(PlayerEntity.PlayerState.INACTIVE)
	_assert_dash_ended(dash, "Menu")
	_player.set_state(PlayerEntity.PlayerState.ACTIVE)


## Default dodge button also cancels menus and D-pad navigates them, neither press may reach gameplay
func _test_menu_input_stays_out_of_gameplay() -> void:
	var ui: UIView = UI_SCENE.instantiate()
	add_child(ui)
	var dash: PlayerDashSkill = _skills.get_skill(DASH)
	dash.cancel()
	dash.get_cooldown().reset()

	ApplicationStateManager.request_pause()
	await _press_gamepad(JOY_BUTTON_B)
	assert(ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PLAYING), "Cancel did not close pause menu in " + name)
	assert(not dash.is_dashing() and dash.get_cooldown().is_ready(), "Closing pause menu started dash in " + name)

	var focused: Button = Button.new()
	add_child(focused)
	focused.grab_focus()
	await _press_gamepad(JOY_BUTTON_DPAD_RIGHT)
	assert(not ui.has_open_popup(), "D-pad navigation opened skip level popup in " + name)
	focused.free()

	await _press_gamepad(JOY_BUTTON_DPAD_RIGHT)
	assert(ui.has_open_popup(), "Skip level popup did not open in " + name)
	await _press_gamepad(JOY_BUTTON_B)
	assert(not ui.has_open_popup(), "Cancel did not close popup in " + name)
	assert(not dash.is_dashing() and dash.get_cooldown().is_ready(), "Closing popup started dash in " + name)

	get_viewport().gui_release_focus()
	await _press_gamepad(JOY_BUTTON_B)
	assert(dash.is_dashing(), "Dodge button ignored in gameplay in " + name)
	dash.cancel()
	ui.queue_free()
	await get_tree().process_frame


func _test_respawn() -> void:
	var dash: PlayerDashSkill = await _dash()
	_player.respawn(CheckpointManager.CHECKPOINT_RESPAWN_DELAY, _player.global_transform)
	_assert_dash_ended(dash, "Respawn")
	await PossessionManager.player_finished_respawning
	assert(_player.health.is_invulnerable(), "Respawn grace missing in " + name)
	dash = await _dash()
	_assert_projectile_passes("Respawn grace")
	dash.cancel()
	_player.health.clear_invulnerability()


func _test_death() -> void:
	var dash: PlayerDashSkill = await _dash()
	var lethal: Attack = _create_attack()
	lethal.hitkill = true
	var result: HitResult = _strike(lethal)
	assert(result != null and result.outcome == HitResult.Outcome.HIT and _player.health.current_health == 0, "Dash evaded hitkill attack in " + name)
	_assert_dash_ended(dash, "Death")
	assert(not _movement.allows_movement_input(), "Ending dash restored movement to dead player in " + name)
#endregion
