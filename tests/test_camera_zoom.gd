extends ProjectTest

## Verifies zoom input edits camera distance setting, and spring arm, slider and reset follow it

const PLAYER_SCENE: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
const SETTINGS_MENU_SCENE: PackedScene = preload("uid://cwtagwmeoqbd5") # settings_menu.tscn

var _player: PlayerEntity
var _camera: CameraController
var _spring_arm: SpringArm3D
var _interact_count: int = 0


func run_tests() -> void:
	var was_paused: bool = get_tree().paused
	var original_camera: CameraSettings = SettingsManager.settings.camera
	get_tree().paused = false
	get_viewport().gui_release_focus()
	SettingsManager.settings.camera = CameraSettings.new()
	SettingsManager.apply_camera()

	_player = PLAYER_SCENE.instantiate()
	add_child(_player)
	_camera = _player.get_node(^"%CamRoot")
	_spring_arm = _player.get_node(^"CamRoot/SpringArm3D")
	_player.set_state(PlayerEntity.PlayerState.ACTIVE)
	await get_tree().process_frame

	_test_each_notch_counts()
	await _test_limits()
	await _test_held_trigger_zooms_once()
	_test_ignored_without_control()
	_test_slider_and_reset_follow()
	_test_interact_on_mouse_button()

	_player.free()
	SettingsManager.settings.camera = original_camera
	SettingsManager.apply_camera()
	SettingsManager.save()
	get_tree().paused = was_paused
	print("Camera zoom test completed.")


func _test_each_notch_counts() -> void:
	_set_distance(3.0)
	_scroll(MOUSE_BUTTON_WHEEL_UP)
	assert(is_equal_approx(_get_distance(), 3.0 - CameraController.ZOOM_STEP), "Wheel up did not zoom in one step in " + name)
	_scroll(MOUSE_BUTTON_WHEEL_DOWN)
	assert(is_equal_approx(_get_distance(), 3.0), "Wheel down did not zoom out one step in " + name)
	_scroll(MOUSE_BUTTON_WHEEL_DOWN, 3)
	assert(is_equal_approx(_get_distance(), 3.0 + 3.0 * CameraController.ZOOM_STEP), "Notches within one frame were lost in " + name)


func _test_limits() -> void:
	for button: MouseButton in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var limit: float = CameraSettings.MIN_CAMERA_DISTANCE if button == MOUSE_BUTTON_WHEEL_UP else CameraSettings.MAX_CAMERA_DISTANCE
		_scroll(button, 20)
		assert(is_equal_approx(_get_distance(), limit), "Zoom did not stop at limit %s in %s" % [limit, name])
		assert(not is_equal_approx(_spring_arm.spring_length, limit), "Spring arm jumped instead of easing in " + name)
		await _camera._zoom_tween.finished
		assert(is_equal_approx(_spring_arm.spring_length, limit), "Spring arm did not reach limit %s in %s" % [limit, name])


## Analog input sends pressed event on every change while held
func _test_held_trigger_zooms_once() -> void:
	var binding: InputEventJoypadMotion = _create_trigger(1.0)
	binding.device = -1
	InputMap.action_add_event(InputActions.ZOOM_IN, binding)
	_set_distance(3.0)
	await get_tree().process_frame
	for strength: float in [0.5, 0.8]:
		_send(_create_trigger(strength))
	await get_tree().process_frame
	_send(_create_trigger(1.0))
	assert(is_equal_approx(_get_distance(), 3.0 - CameraController.ZOOM_STEP), "Held trigger did not zoom exactly once in " + name)
	_send(_create_trigger(0.0))

	var focused: Control = Control.new()
	focused.focus_mode = Control.FOCUS_ALL
	add_child(focused)
	focused.grab_focus()
	await get_tree().process_frame
	_send(_create_trigger(1.0))
	assert(is_equal_approx(_get_distance(), 3.0 - CameraController.ZOOM_STEP), "Trigger zoomed while UI had focus in " + name)
	_send(_create_trigger(0.0))
	focused.free()
	InputMap.action_erase_event(InputActions.ZOOM_IN, binding)


func _test_ignored_without_control() -> void:
	_set_distance(3.0)
	_player.set_state(PlayerEntity.PlayerState.INACTIVE)
	_scroll(MOUSE_BUTTON_WHEEL_UP)
	assert(is_equal_approx(_get_distance(), 3.0), "Inactive player zoomed in " + name)
	_player.set_state(PlayerEntity.PlayerState.ACTIVE)


func _test_slider_and_reset_follow() -> void:
	_set_distance(3.0)
	var menu: SettingsMenuView = SETTINGS_MENU_SCENE.instantiate()
	menu.hide()
	add_child(menu)
	var slider: SettingSlider = menu.find_child("CamDistanceSlider")
	assert(is_equal_approx(slider.min_value, CameraSettings.MIN_CAMERA_DISTANCE), "Slider minimum differs from setting in " + name)
	assert(is_equal_approx(slider.max_value, CameraSettings.MAX_CAMERA_DISTANCE), "Slider maximum differs from setting in " + name)

	_scroll(MOUSE_BUTTON_WHEEL_DOWN)
	assert(is_equal_approx(slider.value, _get_distance()) and not is_equal_approx(slider.value, 3.0), "Slider missed zoom in " + name)
	slider.value = 4.2
	assert(is_equal_approx(_get_distance(), 4.2), "Slider did not store distance in " + name)

	SettingsManager.reset_to_default(SettingsManager.SettingsSection.CAMERA)
	var default_distance: float = CameraSettings.new().camera_distance
	assert(is_equal_approx(_get_distance(), default_distance), "Reset kept zoom in " + name)
	assert(is_equal_approx(slider.value, default_distance), "Slider missed reset in " + name)
	menu.free()


func _test_interact_on_mouse_button() -> void:
	var input: InputController = _player.get_node(^"%InputController")
	input.interact_pressed.connect(_on_interact_pressed)
	var binding: InputEventMouseButton = InputEventMouseButton.new()
	binding.button_index = MOUSE_BUTTON_MIDDLE
	binding.device = -1
	InputMap.action_add_event(InputActions.INTERACT, binding)
	_scroll(MOUSE_BUTTON_MIDDLE)
	assert(_interact_count == 1, "Interact bound to mouse button fired %d times in %s" % [_interact_count, name])
	InputMap.action_erase_event(InputActions.INTERACT, binding)


func _on_interact_pressed() -> void:
	_interact_count += 1


func _get_distance() -> float:
	return SettingsManager.settings.camera.camera_distance


func _set_distance(distance: float) -> void:
	SettingsManager.set_camera_distance(distance)


## Sends press and release per notch within current frame, as real wheel does
func _scroll(button: MouseButton, notches: int = 1) -> void:
	for _notch: int in notches:
		for pressed: bool in [true, false]:
			var event: InputEventMouseButton = InputEventMouseButton.new()
			event.button_index = button
			event.pressed = pressed
			_send(event)


## Left trigger guards by default and would consume press
func _create_trigger(strength: float) -> InputEventJoypadMotion:
	var event: InputEventJoypadMotion = InputEventJoypadMotion.new()
	event.axis = JOY_AXIS_TRIGGER_RIGHT
	event.axis_value = strength
	return event


func _send(event: InputEvent) -> void:
	Input.parse_input_event(event)
	Input.flush_buffered_events()
