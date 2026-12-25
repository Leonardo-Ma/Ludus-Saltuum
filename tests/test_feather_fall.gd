extends ProjectTest

## Exercises descent speed, airborne reserves, and grounded recharge through player physics

const PLAYER_SCENE: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
const FEATHER_FALL: SkillDefinition = preload("uid://dcw2dwhnvq7ri") # feather_fall.tres
const SKILL_SLOT_SCENE: PackedScene = preload("uid://dih45d4ygmyww") # skill.tscn


func run_tests() -> void:
	_add_floor()
	var player: PlayerEntity = PLAYER_SCENE.instantiate()
	var skills: SkillsController = player.get_node(^"%SkillsController")
	skills.startup_skills = [FEATHER_FALL]
	player.position.y = 60.0
	add_child(player)
	# Long descent from spawn height would otherwise start fall recovery before landing
	var fall_recovery: FallRecoveryController = player.get_node(^"%FallRecoveryController")
	fall_recovery.set_physics_process(false)
	player.set_state(PlayerEntity.PlayerState.ACTIVE)
	var skill: PlayerFeatherFallSkill = skills.get_skill(FEATHER_FALL)

	player.velocity.y = 10.0
	await _press_skill()
	assert(skill.is_toggled_on() and player.velocity.y > 0.0, "Feather Fall interrupted ascent in " + name)
	assert(is_equal_approx(skill.get_charge_ratio(), 1.0), "Ascent depleted Feather Fall in " + name)

	player.velocity.y = -1.0
	var expected_speed: float = player.velocity.y + player.get_gravity().y * player.get_physics_process_delta_time()
	await get_tree().physics_frame
	assert(is_equal_approx(player.velocity.y, expected_speed), "Feather Fall changed acceleration below its speed cap in " + name)

	player.velocity.y = -skill.max_fall_speed - 10.0
	await get_tree().physics_frame
	assert(is_equal_approx(player.velocity.y, -skill.max_fall_speed), "Feather Fall failed to cap an ongoing descent in " + name)
	assert(skill.get_charge_ratio() < 1.0, "Descent did not deplete Feather Fall in " + name)

	var slot: HUDSkillSlot = SKILL_SLOT_SCENE.instantiate()
	add_child(slot)
	slot.setup(skill)
	var outline: Panel = slot.get_node(^"%ActiveOutline")
	var meter: ProgressBar = slot.get_node(^"%ChargeMeter")
	assert(
		meter.visible and not meter.show_percentage and not slot.charge_label.visible,
		"Feather Fall HUD did not show a text-free meter in " + name,
	)
	assert(meter.fill_mode == ProgressBar.FILL_BOTTOM_TO_TOP, "Feather Fall meter filled in the wrong direction in " + name)
	assert(is_equal_approx(meter.value, skill.get_charge_ratio()), "Late HUD missed remaining charge in " + name)
	assert(outline.visible, "Late HUD missed active Feather Fall in " + name)
	var initial_fill: float = meter.value
	await get_tree().physics_frame
	var card: Panel = slot.get_node(^"MarginContainer/Panel")
	assert(
		meter.get_global_rect() == card.get_global_rect() and meter.size.y > slot.skill_icon.size.y,
		"Feather Fall meter did not cover the card in " + name,
	)
	assert(meter.value > 0.0 and meter.value < initial_fill, "Feather Fall meter did not animate depletion in " + name)

	await _press_skill()
	var charge_after_toggle: float = skill.get_charge_ratio()
	await get_tree().physics_frame
	assert(not outline.visible and player.velocity.y < -skill.max_fall_speed, "Toggled-off Feather Fall still capped descent in " + name)
	assert(is_equal_approx(skill.get_charge_ratio(), charge_after_toggle), "Airborne Feather Fall reserve changed while off in " + name)
	assert(is_equal_approx(meter.value, charge_after_toggle), "Feather Fall meter kept animating while off in " + name)

	await _press_skill()
	assert(skill.is_toggled_on(), "Feather Fall failed to resume descent in " + name)
	await skill.toggled
	assert(not player.is_on_floor() and not skill.is_available and not skill.is_toggled_on(), "Feather Fall did not exhaust in the air in " + name)
	assert(is_zero_approx(meter.value) and not outline.visible, "HUD missed exhausted Feather Fall in " + name)
	await _press_skill()
	assert(not skill.is_toggled_on(), "Exhausted Feather Fall accepted input in " + name)

	player.position.y = 1.0
	player.velocity.y = -8.0
	await skills.movement_controller.landed
	await get_tree().physics_frame
	assert(meter.value > 0.0 and meter.value < 1.0, "Feather Fall meter did not animate upward upon landing in " + name)
	await skill.charge_rate_changed
	assert(skill.is_available and is_equal_approx(skill.get_charge_ratio(), 1.0), "Feather Fall failed to recharge on ground in " + name)
	assert(is_equal_approx(meter.value, 1.0) and not outline.visible, "HUD missed Feather Fall recharge in " + name)
	await _press_skill()
	assert(skill.is_toggled_on() and is_equal_approx(skill.get_charge_ratio(), 1.0), "Feather Fall failed to reactivate on ground in " + name)

	var toggles: Array[bool] = []
	skill.toggled.connect(toggles.append)
	skills.unlock(FEATHER_FALL)
	assert(
		skill.is_queued_for_deletion() and not skill.is_toggled_on() and toggles == [false],
		"Replaced Feather Fall stayed active until freed in " + name,
	)
	var replacement: PlayerFeatherFallSkill = skills.get_skill(FEATHER_FALL)
	assert(replacement != skill and not replacement.is_toggled_on(), "Feather Fall replacement inherited toggle in " + name)

	slot.queue_free()
	player.queue_free()


func _add_floor() -> void:
	var floor_body: StaticBody3D = StaticBody3D.new()
	var collision: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = Vector3(10.0, 1.0, 10.0)
	collision.shape = shape
	floor_body.position.y = -0.5
	floor_body.add_child(collision)
	add_child(floor_body)


## Sent on process frame, just pressed checks fail for events flushed inside physics tick
func _press_skill() -> void:
	await get_tree().process_frame
	_send_skill_action(true)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_send_skill_action(false)


func _send_skill_action(pressed: bool) -> void:
	var event: InputEventAction = InputEventAction.new()
	event.action = FEATHER_FALL.input_action
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()
