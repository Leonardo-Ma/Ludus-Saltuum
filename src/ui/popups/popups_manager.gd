class_name PopupsManager
extends Control

## Coordinates popup exclusivity and cancel input
## Confirmation children register by their [member ConfirmationPopup.kind], callers await choice from request_* methods

var _active_popup: PopupTemplate = null
var _was_visible_before_popup: bool = false
var _confirmations: Dictionary[ConfirmationPopup.Kind, ConfirmationPopup] = { }

var _previous_focus_owner: Control

@onready var confirmation_popup: IconConfirmationPopup = %ConfirmationPopup
@onready var _save_name_popup: SaveNamePopup = %SaveNamePopup


func _ready() -> void:
	for child: Node in get_children():
		assert(child is PopupTemplate, "Invalid popup child in " + name + ": " + child.name)
		if child is ConfirmationPopup:
			_register_confirmation(child)

	assert(confirmation_popup.get_parent() == self, "ConfirmationPopup must be a direct child of " + name)

	_save_name_popup.close_requested.connect(close_open_popup)
	ApplicationStateManager.state_changed.connect(_on_application_state_changed)


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _active_popup == null:
		return

	if event.is_action_pressed(InputActions.UI_CANCEL) and not event.is_echo():
		get_viewport().set_input_as_handled()
		close_open_popup()


func has_open_popup() -> bool:
	return _active_popup != null


## Returns choice, false when another popup is already open
func request_confirmation(kind: ConfirmationPopup.Kind) -> bool:
	return await _run_confirmation(_confirmations[kind])


## Returns choice, false when another popup is already open
func request_icon_confirmation(icons: Array[CompressedTexture2D]) -> bool:
	if has_open_popup():
		return false

	confirmation_popup.set_icons(icons)
	return await _run_confirmation(confirmation_popup)


func open_save_name_editor(current_name: String, submit: Callable, show_keyboard: bool = false) -> void:
	if has_open_popup():
		return

	_save_name_popup.prepare(current_name, submit)
	if _open_popup(_save_name_popup):
		_save_name_popup.focus_name(show_keyboard)


func _register_confirmation(popup: ConfirmationPopup) -> void:
	assert(not _confirmations.has(popup.kind), "Duplicate confirmation kind in " + name + ": " + popup.name)
	_confirmations[popup.kind] = popup
	popup.choice_made.connect(_on_confirmation_choice_made.bind(popup))


func _run_confirmation(popup: ConfirmationPopup) -> bool:
	if not _open_popup(popup):
		return false

	popup.begin_confirmation()
	popup.focus_cancel()
	return await popup.choice_made


func _open_popup(popup: PopupTemplate) -> bool:
	if has_open_popup():
		return false

	_was_visible_before_popup = visible
	visible = true
	_active_popup = popup
	if ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PLAYING):
		PauseManager.request_pause(PauseManager.Source.POPUP, self)
	MouseModeManager.request_mode(MouseModeManager.Source.POPUP, Input.MOUSE_MODE_VISIBLE, self)
	_previous_focus_owner = get_viewport().gui_get_focus_owner()

	popup.show()
	return true


func close_open_popup() -> void:
	if _active_popup == null:
		return

	var popup: PopupTemplate = _active_popup
	_active_popup = null
	PauseManager.release_pause(PauseManager.Source.POPUP, self)
	MouseModeManager.release(MouseModeManager.Source.POPUP, self)
	popup.hide_popup()
	_restore_previous_focus.call_deferred()
	visible = _was_visible_before_popup


func close_all_popups() -> void:
	close_open_popup()


func _on_confirmation_choice_made(_confirmed: bool, popup: ConfirmationPopup) -> void:
	if _active_popup == popup:
		close_open_popup()


func _on_application_state_changed(_new_state: ApplicationStateManager.GameState, _previous_state: ApplicationStateManager.GameState) -> void:
	close_all_popups()


func _restore_previous_focus() -> void:
	var target: Control = _previous_focus_owner
	_previous_focus_owner = null

	await get_tree().process_frame

	if has_open_popup() or not is_instance_valid(target) or not target.is_visible_in_tree():
		return

	if not _can_take_focus(target):
		target = target.find_next_valid_focus()

	if target != null and _can_take_focus(target):
		target.grab_focus()


func _can_take_focus(control: Control) -> bool:
	if control.focus_mode == Control.FOCUS_NONE:
		return false

	var button: BaseButton = control as BaseButton
	return button == null or not button.disabled
