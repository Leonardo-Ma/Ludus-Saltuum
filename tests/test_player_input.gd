extends ProjectTest

## Verifies that one press gives one action through authored player scene, and that press used by menus never reaches gameplay

const PLAYER: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
const UI_SCENE: PackedScene = preload("uid://cwgqh61gpa36j") # ui.tscn
const CAR: PackedScene = preload("uid://c3c0sejgavc7h") # car.tscn
const DASH: SkillDefinition = preload("uid://dq338q84ai7to") # dash.tres
const DOUBLE_JUMP: SkillDefinition = preload("uid://dw6jynnbqeedp") # double_jump.tres
const FEATHER_FALL: SkillDefinition = preload("uid://dcw2dwhnvq7ri") # feather_fall.tres
const FIREBALL: SkillDefinition = preload("uid://bqq32jxlbtgpc") # fireball.tres
const START_POSITION: Vector3 = Vector3(0.0, 0.2, 0.0)
const AIR_POSITION: Vector3 = Vector3(0.0, 20.0, 0.0)
## Far enough to keep player out of enter area
const CAR_POSITION: Vector3 = Vector3(0.0, 2.0, 50.0)
## Longer than coyote time
const FALL_TICKS: int = 6

var _player: PlayerEntity
var _skills: SkillsController
var _movement: PlayerMovementComponent
var _cast: CastController
var _air_jumps: int = 0
## Every activation since last clear
var _activated: Array[StringName] = []


func run_tests() -> void:
	MusicController.set_direction_enabled(false)
	MusicController.stop(0.0)
	var was_paused: bool = get_tree().paused
	var floor_body: StaticBody3D = _add_floor()

	_player = PLAYER.instantiate()
	_skills = _player.get_node(^"%SkillsController")
	_skills.startup_skills = [DASH, DOUBLE_JUMP, FEATHER_FALL, FIREBALL]
	_movement = _player.get_node(^"%MovementComponent")
	_cast = _player.get_node(^"%CastController")
	_player.position = START_POSITION
	add_child(_player)
	_track_activations()
	ApplicationStateManager.request_play_from_save()
	await _movement.landed

	await _test_ground_jump()
	await _test_air_jump()
	await _test_coyote_jump()
	await _test_dropped_jump()
	await _test_replaced_air_jump()
	await _test_separate_players()
	await _test_crouch()
	await _test_menu_input_stays_out_of_gameplay()
	await _test_vehicle()

	ApplicationStateManager.request_main_menu()
	if not was_paused:
		release_main_menu_pause()
	_player.queue_free()
	floor_body.queue_free()
	MusicController.set_direction_enabled(true)
	print("Player input test completed")


#region Fixture and input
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


func _track_activations() -> void:
	_movement.jumped.connect(_activated.append.bind(InputActions.JUMP))
	_movement.crouch_toggled.connect(_activated.append.bind(InputActions.CROUCH).unbind(1))
	_skills.dash_started.connect(_activated.append.bind(InputActions.DASH).unbind(2))
	_skills.get_skill(FEATHER_FALL).toggled.connect(_activated.append.bind(InputActions.FEATHER_FALL).unbind(1))
	_get_double_jump().multi_jump_executed.connect(_on_air_jump)


func _on_air_jump() -> void:
	_air_jumps += 1


func _get_double_jump() -> PlayerMultiJumpSkill:
	return _skills.get_skill(DOUBLE_JUMP)


## Stands still on floor with every skill ready and nothing recorded
func _reset_player() -> void:
	var dash: PlayerDashSkill = _skills.get_skill(DASH)
	dash.cancel()
	dash.get_cooldown().reset()
	_skills.get_skill(FEATHER_FALL).cancel()
	_cast.cancel_cast()
	_movement.reset_stance()
	_player.velocity = Vector3.ZERO
	_player.global_position = START_POSITION
	await _wait_ticks(1)
	while not _player.is_on_floor():
		await get_tree().physics_frame
	await _wait_ticks(2)
	_activated.clear()
	_air_jumps = 0


## Falls past coyote time without jumping
func _start_fall() -> void:
	await _reset_player()
	_player.global_position = AIR_POSITION
	await _wait_ticks(FALL_TICKS)
	assert(not _player.is_on_floor() and _movement.coyote_timer <= 0.0, "Player did not start falling in " + name)


func _press_key(key: Key) -> void:
	await _send_key(key, true)
	await _send_key(key, false)


func _send_key(key: Key, pressed: bool) -> void:
	await _send_input(_create_key(key, pressed))


func _create_key(key: Key, pressed: bool) -> InputEventKey:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = key
	event.pressed = pressed
	return event


func _press_gamepad(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var event: InputEventJoypadButton = _create_button(button)
		event.pressed = pressed
		await _send_input(event)


func _create_button(button: JoyButton) -> InputEventJoypadButton:
	var event: InputEventJoypadButton = InputEventJoypadButton.new()
	event.button_index = button
	return event


## Sent on process frame, just pressed checks fail for events flushed inside physics tick
func _send_input(event: InputEvent) -> void:
	await get_tree().process_frame
	_flush_input(event)
	await _wait_ticks(2)


func _flush_input(event: InputEvent) -> void:
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _wait_ticks(count: int) -> void:
	for tick: int in range(count):
		await get_tree().physics_frame
#endregion


#region Jump and crouch
func _test_ground_jump() -> void:
	await _reset_player()
	await _send_key(KEY_SPACE, true)
	assert(_activated == [InputActions.JUMP] and _player.velocity.y > 0.0, "Ground jump ignored press in " + name)
	assert(_air_jumps == 0, "Ground jump press also started air jump in " + name)
	await _movement.landed
	await _wait_ticks(FALL_TICKS)
	assert(_activated == [InputActions.JUMP] and _air_jumps == 0, "Held jump repeated in " + name)
	await _send_key(KEY_SPACE, false)


func _test_air_jump() -> void:
	await _reset_player()
	await _press_key(KEY_SPACE)
	await _wait_ticks(FALL_TICKS)
	await _press_key(KEY_SPACE)
	assert(_activated == [InputActions.JUMP] and _air_jumps == 1 and _player.velocity.y > 0.0, "Second press did not start one air jump in " + name)
	await _press_key(KEY_SPACE)
	assert(_air_jumps == DOUBLE_JUMP.max_charges, "Air jump ignored its charges in " + name)

	await _start_fall()
	await _press_key(KEY_SPACE)
	assert(_activated.is_empty() and _air_jumps == 1, "Falling player could not air jump in " + name)


func _test_coyote_jump() -> void:
	await _reset_player()
	await get_tree().process_frame
	_player.global_position = AIR_POSITION
	await _press_key(KEY_SPACE)
	assert(_activated == [InputActions.JUMP] and _air_jumps == 0, "Jump right after leaving floor was not ground jump in " + name)


## Press that could not be used at once never waits for later tick
func _test_dropped_jump() -> void:
	await _reset_player()
	_movement.disable_movement(INF)
	await _press_key(KEY_SPACE)
	_movement.enable_movement()
	await _wait_ticks(2)
	assert(_activated.is_empty() and _air_jumps == 0, "Jump pressed during movement lock started after it in " + name)

	await get_tree().process_frame
	_flush_input(_create_key(KEY_SPACE, true))
	PauseManager.request_pause(PauseManager.Source.POPUP, self)
	await _send_key(KEY_SPACE, false)
	PauseManager.release_pause(PauseManager.Source.POPUP, self)
	await _wait_ticks(2)
	assert(_activated.is_empty() and _air_jumps == 0, "Jump pressed right before pause started after it in " + name)

	await get_tree().process_frame
	_flush_input(_create_key(KEY_SPACE, true))
	_player.set_state(PlayerEntity.PlayerState.INACTIVE)
	_player.set_state(PlayerEntity.PlayerState.ACTIVE)
	await _wait_ticks(2)
	await _send_key(KEY_SPACE, false)
	assert(_activated.is_empty() and _air_jumps == 0, "Jump pressed right before control loss started after it in " + name)


func _test_replaced_air_jump() -> void:
	await _start_fall()
	var old_skill: PlayerMultiJumpSkill = _get_double_jump()
	_skills.unlock(DOUBLE_JUMP)
	_get_double_jump().multi_jump_executed.connect(_on_air_jump)
	assert(old_skill.is_queued_for_deletion(), "Replaced double jump was not freed in " + name)
	# Old skill is still connected in this frame, leaving floor gives charges to both
	_movement.in_air.emit()
	_movement.air_jump_requested.emit()
	assert(_air_jumps == 1, "Replaced double jump also jumped in " + name)

	await _start_fall()
	await _press_key(KEY_SPACE)
	assert(_air_jumps == 1, "New double jump ignored press in " + name)


## Each player owns its stored press, one using it leaves other untouched
func _test_separate_players() -> void:
	var first: InputController = InputController.new()
	var second: InputController = InputController.new()
	add_child(first)
	add_child(second)
	await get_tree().process_frame
	_flush_input(_create_key(KEY_SPACE, true))
	assert(first.consume_jump_press() and not first.consume_jump_press(), "Jump press was not used exactly once in " + name)
	assert(second.consume_jump_press(), "One player used jump press of other in " + name)
	await _send_key(KEY_SPACE, false)
	first.queue_free()
	second.queue_free()


func _test_crouch() -> void:
	await _reset_player()
	await _press_gamepad(JOY_BUTTON_LEFT_STICK)
	assert(_movement.is_crouching, "Crouch ignored press in " + name)
	await _press_gamepad(JOY_BUTTON_LEFT_STICK)
	assert(not _movement.is_crouching, "Second press did not stand up in " + name)

	await _start_fall()
	await _press_gamepad(JOY_BUTTON_LEFT_STICK)
	assert(not _movement.is_crouching, "Player crouched in air in " + name)
#endregion


#region Menus
## Every press action is rebound to button that also cancels menus, closing press may not reach gameplay
func _test_menu_input_stays_out_of_gameplay() -> void:
	var ui: UIView = UI_SCENE.instantiate()
	add_child(ui)
	var dodge_binding: InputEvent = null
	for event: InputEvent in InputMap.action_get_events(InputActions.DASH):
		if event is InputEventJoypadButton:
			dodge_binding = event
	assert(dodge_binding != null, "Default dodge button missing in " + name)
	InputMap.action_erase_event(InputActions.DASH, dodge_binding)

	var leaks: Array[String] = []
	for action: StringName in [InputActions.JUMP, InputActions.CROUCH, InputActions.DASH, InputActions.FEATHER_FALL, InputActions.FIREBALL]:
		var binding: InputEventJoypadButton = _create_button(JOY_BUTTON_B)
		binding.device = -1
		InputMap.action_add_event(action, binding)

		await _reset_player()
		ApplicationStateManager.request_pause()
		await _press_gamepad(JOY_BUTTON_B)
		assert(ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PLAYING), "Cancel did not close pause menu in " + name)
		if _has_activated():
			leaks.append("%s after pause menu" % action)

		await _reset_player()
		await _press_gamepad(JOY_BUTTON_DPAD_RIGHT)
		assert(ui.has_open_popup(), "Skip level popup did not open in " + name)
		await _press_gamepad(JOY_BUTTON_B)
		assert(not ui.has_open_popup(), "Cancel did not close popup in " + name)
		if _has_activated():
			leaks.append("%s after popup" % action)

		await _reset_player()
		await _press_gamepad(JOY_BUTTON_B)
		assert(_has_activated(), "Rebound %s ignored in gameplay in %s" % [action, name])
		InputMap.action_erase_event(action, binding)

	InputMap.action_add_event(InputActions.DASH, dodge_binding)
	assert(leaks.is_empty(), "Press that closed menu reached gameplay in %s: %s" % [name, ", ".join(leaks)])
	ui.queue_free()
	await get_tree().process_frame


func _has_activated() -> bool:
	return not _activated.is_empty() or _air_jumps > 0 or _cast.is_winding_up()
#endregion


#region Vehicle
func _test_vehicle() -> void:
	await _reset_player()
	var car: PlayerCar = CAR.instantiate()
	car.position = CAR_POSITION
	add_child(car)
	car.is_driven = true

	_drive(car, [])
	assert(car.engine_force == 0.0 and car.brake > 0.0 and car.steering == 0.0, "Car moved without input in " + name)
	for action: StringName in [InputActions.MOVE_FORWARD, InputActions.VEHICLE_ACCELERATE]:
		_drive(car, [action])
		assert(car.engine_force > 0.0, "%s did not accelerate car in %s" % [action, name])
	for action: StringName in [InputActions.MOVE_BACKWARD, InputActions.VEHICLE_BRAKE]:
		_drive(car, [action])
		assert(car.engine_force < 0.0, "%s did not reverse car in %s" % [action, name])
	_drive(car, [InputActions.MOVE_LEFT])
	assert(car.steering > 0.0, "Car did not steer left in " + name)
	car.steering = 0.0
	_drive(car, [InputActions.MOVE_RIGHT])
	assert(car.steering < 0.0, "Car did not steer right in " + name)

	car.is_driven = false
	car.queue_free()


## Runs one driving step with [param held_actions]
func _drive(car: PlayerCar, held_actions: Array[StringName]) -> void:
	for action: StringName in held_actions:
		Input.action_press(action)
	car._physics_process(get_physics_process_delta_time())
	for action: StringName in held_actions:
		Input.action_release(action)
#endregion
