extends ProjectTest

## Exercises text keyboard activation, editing, and dismissal through production controls

const UI_SCENE: PackedScene = preload("uid://cwgqh61gpa36j") # ui.tscn
const FEEDBACK_SCENE: PackedScene = preload("uid://d3q3ykn5mbcww") # feedback_form.tscn
const SAVE_ITEM_SCENE: PackedScene = preload("uid://cjtdgmmp28fgb") # save_file_item.tscn
const SAVE_NAME_SCENE: PackedScene = preload("uid://bbiehqgti6qxk") # save_name_popup.tscn

var _saved_names: Array[String] = []


class FakeSteamKeyboard extends TextKeyboard:
	var available: bool = false
	var mode_requests: Array[bool] = []
	var field_rects: Array[Rect2i] = []
	var dismissals: int = 0


	func _show_steam_keyboard(multiline: bool, field_rect: Rect2i) -> bool:
		assert(field_rect.has_area(), "Invalid keyboard field rectangle in " + name)
		mode_requests.append(multiline)
		field_rects.append(field_rect)
		return available


	func _dismiss_steam_keyboard() -> void:
		dismissals += 1


func run_tests() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var steam_provider: GDScript = load("uid://cptuee0vgr7wl") # steamworks_desktop.gd
	assert(steam_provider != null and steam_provider.can_instantiate(), "Steam keyboard provider did not compile in " + name)
	var ui: UIView = UI_SCENE.instantiate()
	var keyboard_view: Control = ui.get_node("%TextKeyboard")
	keyboard_view.set_script(FakeSteamKeyboard)
	var keyboard: FakeSteamKeyboard = ui.get_node("%TextKeyboard")
	add_child(ui)
	_test_action_icons(keyboard)

	var save_popup: SaveNamePopup = SAVE_NAME_SCENE.instantiate()
	add_child(save_popup)
	save_popup.close_requested.connect(save_popup.hide_popup)
	await _test_save_name(keyboard, save_popup)
	save_popup.queue_free()

	var feedback_form: MarginContainer = FEEDBACK_SCENE.instantiate()
	add_child(feedback_form)
	await _test_feedback(keyboard, feedback_form)
	await _test_steam_keyboard(keyboard, feedback_form)
	_test_save_row_actions()

	feedback_form.queue_free()
	ui.queue_free()
	await get_tree().process_frame
	print("Text keyboard test completed.")


func _test_action_icons(keyboard: FakeSteamKeyboard) -> void:
	for key_path: NodePath in [^"%Close", ^"%Confirm", ^"%Shift", ^"%Symbols", ^"%Space", ^"%Backspace", ^"%Newline"]:
		var key: Button = keyboard.get_node(key_path)
		assert(key.text.is_empty() and key.icon != null and key.icon.get_size() != Vector2.ZERO, "Invalid icon key in " + name)
		assert(key.get_focus_mode_with_override() == Control.FOCUS_NONE, "Keyboard button can steal the field's focus in " + name)


func _test_save_name(keyboard: FakeSteamKeyboard, popup: SaveNamePopup) -> void:
	var name_field: LineEdit = popup.get_node("%NameInput")
	var confirm: Button = popup.get_node("%ConfirmButton")
	var close_keyboard: Button = keyboard.get_node("%Close")
	var confirm_keyboard: Button = keyboard.get_node("%Confirm")
	assert(close_keyboard.theme_type_variation == &"DangerIconButton", "Keyboard close has no danger variation in " + name)
	assert(confirm_keyboard.theme_type_variation == &"PrimaryIconButton", "Keyboard confirm has no primary variation in " + name)

	_open_save_name_fixture(popup, "Existing name", true)
	await get_tree().process_frame
	assert(keyboard.visible and not keyboard.mode_requests.back(), "Save rename did not open a single-line keyboard in " + name)
	_press_joypad(JOY_BUTTON_DPAD_RIGHT)
	assert(name_field.has_focus() and name_field.caret_blink, "Keyboard navigation displaced the blinking save caret in " + name)
	_press_joypad(JOY_BUTTON_A)
	assert(name_field.text == "2" and name_field.caret_column == 1, "Controller key did not replace selected name in " + name)
	_press_key(KEY_A, "a".unicode_at(0))
	assert(name_field.text == "2a" and name_field.caret_column == 2, "Physical key did not reach save field in " + name)
	_press_key(KEY_LEFT)
	assert(name_field.caret_column == 1, "Physical arrow did not move the save caret in " + name)
	_press_key(KEY_RIGHT)

	_press_key(KEY_ENTER)
	assert(not keyboard.visible and popup.visible and name_field.has_focus(), "Done did not restore save field focus in " + name)
	assert(name_field.text == "2a" and _saved_names.is_empty(), "Done changed or saved the edited name in " + name)
	_press_key(KEY_M, "m".unicode_at(0))
	assert(name_field.text == "2am", "Physical typing did not resume after Done in " + name)
	_press_key(KEY_ENTER)
	assert(_saved_names.is_empty(), "Enter from the keyboard leaked into save confirmation in " + name)

	_press_joypad(JOY_BUTTON_A)
	await get_tree().process_frame
	assert(keyboard.visible, "Controller could not reopen the keyboard in " + name)
	confirm_keyboard.press()
	confirm.press()
	assert(_saved_names == ["2am"] and not popup.visible, "Explicit confirmation did not save the draft in " + name)
	await get_tree().process_frame

	_open_save_name_fixture(popup, "Physical entry", false)
	assert(not keyboard.visible, "Pointer-style rename opened a keyboard in " + name)
	_press_key(KEY_ENTER)
	assert(_saved_names.back() == "Physical entry" and not popup.visible, "Physical Enter lost its normal save action in " + name)
	await get_tree().process_frame

	_open_save_name_fixture(popup, "Cancel draft", true)
	await get_tree().process_frame
	_press_key(KEY_X, "x".unicode_at(0))
	assert(name_field.text == "x", "Unconfirmed edit did not appear in the save field in " + name)
	close_keyboard.press()
	assert(popup.visible and not keyboard.visible and name_field.has_focus(), "Close did not return focus in " + name)
	assert(name_field.text == "Cancel draft", "Close did not restore the original input in " + name)
	_press_joypad(JOY_BUTTON_A)
	await get_tree().process_frame
	_press_key(KEY_ESCAPE)
	assert(popup.visible and not keyboard.visible and name_field.has_focus(), "Escape closed more than the keyboard in " + name)
	_press_key(KEY_ESCAPE)
	assert(not popup.visible and _saved_names.size() == 2, "Closing the save popup submitted the draft in " + name)
	await get_tree().process_frame


func _open_save_name_fixture(popup: SaveNamePopup, current_name: String, show_keyboard: bool) -> void:
	popup.prepare(current_name, _record_save)
	popup.show()
	popup.focus_name(show_keyboard)


func _test_feedback(keyboard: FakeSteamKeyboard, form: MarginContainer) -> void:
	var feedback: TextEdit = form.get_node("%FeedbackTextInput")
	var trigger: TextKeyboardTrigger = form.get_node("TextKeyboardTrigger")
	var backspace: Button = keyboard.get_node("%Backspace")
	var newline: Button = keyboard.get_node("%Newline")
	var top_row: HBoxContainer = keyboard.get_node("%TopRow")
	var shift_key: Button = keyboard.get_node("%Shift")
	var first_key: Button = top_row.get_child(0)

	keyboard.size = Vector2(960, 540)
	form.position = Vector2(12, 100)
	var was_paused: bool = get_tree().paused
	get_tree().paused = true
	feedback.grab_focus()
	_press_key(KEY_ENTER)
	await get_tree().process_frame
	assert(keyboard.visible and keyboard.mode_requests.back() and newline.visible, "Keyboard Enter did not open multiline mode in " + name)
	assert(feedback.has_focus() and feedback.caret_blink, "Feedback caret lost focus or blink in " + name)
	_press_key(KEY_RIGHT)
	_press_key(KEY_DOWN)
	_press_key(KEY_ENTER)
	assert(feedback.text == "w" and feedback.has_focus(), "Opening arrows did not navigate the keyboard in " + name)
	backspace.press()
	_assert_keyboard_dock(keyboard, trigger.placement_anchor)
	keyboard.size = Vector2(640, 360)
	await get_tree().process_frame
	_assert_keyboard_dock(keyboard, trigger.placement_anchor)
	shift_key.press()
	first_key.press()
	newline.press()
	first_key.press()
	assert(feedback.text == "Q\nq" and feedback.get_caret_line() == 1, "Virtual keys did not edit feedback directly in " + name)
	backspace.press()
	assert(feedback.text == "Q\n" and feedback.get_caret_column() == 0, "Backspace missed the feedback caret in " + name)
	first_key.press()
	_press_joypad(JOY_BUTTON_B)
	assert(not keyboard.visible and feedback.has_focus(), "Back did not restore the feedback field in " + name)
	assert(get_tree().paused and feedback.text == "Q\nq", "Back lost feedback or resumed gameplay in " + name)
	get_tree().paused = was_paused

	_press_key(KEY_ENTER)
	assert(not keyboard.visible and feedback.text == "Q\nq\n", "Physical Enter did not resume normal multiline editing in " + name)
	var next_form_control: Control = feedback.find_next_valid_focus()
	assert(next_form_control is UIButton and form.is_ancestor_of(next_form_control), "Feedback tab has no next form button in " + name)
	_press_joypad(JOY_BUTTON_A)
	form.hide()
	await get_tree().process_frame
	assert(not keyboard.visible, "Keyboard survived its hidden field in " + name)
	form.show()


func _assert_keyboard_dock(keyboard: FakeSteamKeyboard, anchor: Control) -> void:
	var panel: PanelContainer = keyboard.get_node("%Panel")
	var bounds: Rect2 = keyboard.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, keyboard.size)
	var panel_rect: Rect2 = panel.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, panel.size)
	var anchor_rect: Rect2 = anchor.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, anchor.size)
	assert(bounds.encloses(panel_rect) and not panel_rect.intersects(anchor_rect), "Keyboard covered its form or left viewport in " + name)


func _test_steam_keyboard(keyboard: FakeSteamKeyboard, form: MarginContainer) -> void:
	var feedback: TextEdit = form.get_node("%FeedbackTextInput")
	keyboard.available = true
	feedback.grab_focus()
	feedback.set_caret_line(2)
	_press_joypad(JOY_BUTTON_A)
	await get_tree().process_frame
	assert(keyboard.is_open() and not keyboard.visible and keyboard.mode_requests.back(), "Steam and fallback both opened in " + name)
	var field_transform: Transform2D = get_viewport().get_final_transform() * feedback.get_global_transform_with_canvas()
	assert(
		keyboard.field_rects.back() == Rect2i(field_transform * Rect2(Vector2.ZERO, feedback.size)),
		"Steam did not receive the actual field in " + name,
	)
	_press_key(KEY_B, "b".unicode_at(0))
	assert(feedback.text == "Q\nq\nb", "Steam input did not reach the original field in " + name)
	SteamWorks.text_keyboard_dismissed.emit()
	assert(not keyboard.is_open() and feedback.text == "Q\nq\nb" and feedback.has_focus(), "Steam dismissal lost text or focus in " + name)

	_press_joypad(JOY_BUTTON_A)
	await get_tree().process_frame
	_press_key(KEY_ESCAPE)
	assert(not keyboard.is_open() and keyboard.dismissals == 1, "Escape did not dismiss Steam exactly once in " + name)


func _test_save_row_actions() -> void:
	var slot: SaveFileItem = SAVE_ITEM_SCENE.instantiate()
	add_child(slot)
	var entry: SaveCatalog.SaveEntry = SaveCatalog.SaveEntry.new()
	entry.playthrough_id = SaveCatalog.FIRST_PLAYTHROUGH_ID
	entry.slot_index = SaveCatalog.auto_slot_id(entry.playthrough_id, SaveCatalog.RECOVERY_NUMBER)
	slot.setup(entry, "", "")
	var loaded: Array[int] = []
	slot.play_requested.connect(loaded.append)
	slot.focus_load()
	_press_key(KEY_ENTER)
	_press_joypad(JOY_BUTTON_A)
	slot.get_load_button().press()
	assert(loaded == [entry.playthrough_id, entry.playthrough_id, entry.playthrough_id], "Save row missed its playthrough in " + name)
	var rename_button: UIButton = slot.get_node(^"%RenameButton")
	var name_label: Label = slot.get_node(^"%SaveNameValueLabel")
	var delete_button: UIButton = slot.get_node("%DeleteButton")
	assert(
		rename_button.get_parent() == name_label.get_parent() and rename_button.get_index() + 1 == name_label.get_index(),
		"Rename button was displaced from the save name in " + name,
	)
	var keyboard_requests: Array[bool] = []
	slot.rename_requested.connect(
		func(playthrough_id: int, show_keyboard: bool) -> void:
			assert(playthrough_id == entry.playthrough_id, "Rename targeted another playthrough in " + name)
			keyboard_requests.append(show_keyboard),
	)
	rename_button.grab_focus()
	_press_key(KEY_ENTER)
	_press_joypad(JOY_BUTTON_A)
	rename_button.press()
	assert(keyboard_requests == [true, true, false], "Rename did not preserve its activation source in " + name)
	slot.focus_load()
	_press_joypad(JOY_BUTTON_DPAD_RIGHT)
	assert(delete_button.has_focus(), "Right did not focus delete in " + name)
	_press_joypad(JOY_BUTTON_DPAD_LEFT)
	assert(slot.get_load_button().has_focus(), "Left did not focus play in " + name)
	_press_joypad(JOY_BUTTON_DPAD_UP)
	assert(rename_button.has_focus(), "Up from play did not focus rename in " + name)
	_press_joypad(JOY_BUTTON_DPAD_RIGHT)
	assert(delete_button.has_focus(), "Right from rename did not focus delete in " + name)
	_press_joypad(JOY_BUTTON_DPAD_UP)
	assert(rename_button.has_focus(), "Up from delete did not focus rename in " + name)
	_press_joypad(JOY_BUTTON_DPAD_DOWN)
	assert(slot.get_load_button().has_focus(), "Down from rename did not focus play in " + name)
	slot.get_load_button().release_focus()
	# Connected gamepad would make hover leave focus alone
	InputDeviceManager._set_active_device(InputDeviceManager._KEYBOARD_MOUSE_ID)
	rename_button.mouse_entered.emit()
	assert(rename_button.has_focus(), "Hover did not focus rename in " + name)
	slot.queue_free()


func _record_save(value: String) -> bool:
	_saved_names.append(value)
	return true


func _press_key(key: Key, unicode: int = 0) -> void:
	for pressed: bool in [true, false]:
		var event: InputEventKey = InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.unicode = unicode
		event.pressed = pressed
		get_viewport().push_input(event, true)


func _press_joypad(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var event: InputEventJoypadButton = InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = pressed
		get_viewport().push_input(event, true)
