extends Node

## View mediator; Shows/hides UI based on ApplicationStateManager signals
## Registers UIView and forwards ApplicationStateManager signals to it
## https://refactoring.guru/design-patterns/mediator

var _ui: UIView


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func register_ui(ui: UIView) -> void:
	assert(_ui == null, "UIManager: UIView already registered")
	_ui = ui

	ApplicationStateManager.state_changed.connect(_on_game_state_changed)
	ui.tree_exiting.connect(_unregister_ui, CONNECT_ONE_SHOT)


func _unregister_ui() -> void:
	ApplicationStateManager.state_changed.disconnect(_on_game_state_changed)
	_ui = null


## Returns choice, false when another popup is already open
func request_confirmation(kind: ConfirmationPopup.Kind) -> bool:
	return await _ui.request_confirmation(kind)


## Returns choice, false when another popup is already open
func request_icon_confirmation(icons: Array[CompressedTexture2D]) -> bool:
	return await _ui.request_icon_confirmation(icons)


func open_save_name_editor(current_name: String, submit: Callable, show_keyboard: bool = false) -> void:
	_ui.open_save_name_editor(current_name, submit, show_keyboard)


## Opens a text keyboard for an editable LineEdit or TextEdit
func open_text_keyboard(field: Control, placement_anchor: Control) -> bool:
	return is_instance_valid(_ui) and _ui.open_text_keyboard(field, placement_anchor)


func is_text_keyboard_open() -> bool:
	return is_instance_valid(_ui) and _ui.is_text_keyboard_open()


func _unhandled_input(event: InputEvent) -> void:
	var current_state: ApplicationStateManager.GameState = ApplicationStateManager.get_current_state()
	if current_state == ApplicationStateManager.GameState.MAIN_MENU:
		return

	if event.is_action_pressed(InputActions.TOGGLE_HUD):
		SettingsManager.set_hud_visible(not SettingsManager.settings.hud.hud_visible)
		_ui.get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(InputActions.SKIP_LEVEL) and current_state == ApplicationStateManager.GameState.PLAYING:
		# Input bound to skip may also navigate focused UI, D-pad does by default
		if _ui.get_viewport().gui_get_focus_owner() != null:
			return
		_ui.get_viewport().set_input_as_handled()
		# Input callback does not wait for popup choice
		@warning_ignore("missing_await")
		_confirm_skip_level()
		return

	if event.is_action_pressed(InputActions.UI_CANCEL):
		if _ui.has_open_popup():
			_ui.close_open_popup()
			_ui.get_viewport().set_input_as_handled()
			return

		if ApplicationStateManager.is_in_overlay_menu():
			ApplicationStateManager.request_close_menu()
			_ui.get_viewport().set_input_as_handled()
			return

		if current_state == ApplicationStateManager.GameState.PAUSED:
			ApplicationStateManager.request_resume()
			_ui.get_viewport().set_input_as_handled()
			return

	if event.is_action_pressed(InputActions.PAUSE):
		match current_state:
			ApplicationStateManager.GameState.PLAYING:
				ApplicationStateManager.request_pause()
			ApplicationStateManager.GameState.PAUSED:
				ApplicationStateManager.request_resume()
			_:
				return

		_ui.get_viewport().set_input_as_handled()
		return


func _on_game_state_changed(new_state: ApplicationStateManager.GameState, _previous_state: ApplicationStateManager.GameState) -> void:
	_ui.present(new_state)

	if new_state == ApplicationStateManager.GameState.PLAYING:
		# Return keyboard and gamepad input to gameplay
		_ui.get_viewport().gui_release_focus()


func _confirm_skip_level() -> void:
	if await request_confirmation(ConfirmationPopup.Kind.SKIP_LEVEL):
		ChunkManager.skip_current_chunk()
