extends Node

## View mediator; Shows/hides UI based on ApplicationStateManager signals
## Registers UIView and forwards ApplicationStateManager signals to it
## https://refactoring.guru/design-patterns/mediator

signal hud_visibility_changed(visible: bool)

var hud_visible: bool = true

var _ui: UIView
var _was_mouse_captured: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_was_mouse_captured = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED

	# Only need _process on Web to detect browser-forced mouse release (ESC)
	set_process(OS.has_feature("web"))


func _process(_delta: float) -> void:
	_handle_web_input()


func _handle_web_input() -> void:
	var is_captured: bool = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED

	# Detect when browser releases mouse via ESC without Godot receiving the input event
	if ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PLAYING):
		if _was_mouse_captured and not is_captured:
			ApplicationStateManager.request_pause()

	_was_mouse_captured = is_captured


func _input(event: InputEvent) -> void:
	if not OS.has_feature("web") or not ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PLAYING):
		return

	if event is InputEventMouseButton:
		MouseModeManager.request_mode(MouseModeManager.Source.GAMEPLAY, Input.MOUSE_MODE_CAPTURED)


func register_ui(ui: UIView) -> void:
	assert(_ui == null, "UIManager: UIView already registered")
	_ui = ui
	hud_visible = SettingsManager.settings.hud.hud_visible

	ApplicationStateManager.state_changed.connect(_on_game_state_changed)
	ui.tree_exiting.connect(_unregister_ui, CONNECT_ONE_SHOT)


func _unregister_ui() -> void:
	ApplicationStateManager.state_changed.disconnect(_on_game_state_changed)
	_ui = null


func request_confirmation(icons: Array[CompressedTexture2D]) -> bool:
	return await _ui.request_confirmation(icons)


func open_save_name_editor(slot_index: int, current_name: String, submit: Callable, show_keyboard: bool = false) -> void:
	_ui.open_save_name_editor(slot_index, current_name, submit, show_keyboard)


## Opens a text keyboard for an editable LineEdit or TextEdit
func open_text_keyboard(field: Control, placement_anchor: Control) -> bool:
	return is_instance_valid(_ui) and _ui.open_text_keyboard(field, placement_anchor)


func is_text_keyboard_open() -> bool:
	return is_instance_valid(_ui) and _ui.is_text_keyboard_open()


func _unhandled_input(event: InputEvent) -> void:
	var current_state: ApplicationStateManager.GameState = ApplicationStateManager.get_current_state()
	if current_state == ApplicationStateManager.GameState.MAIN_MENU:
		return

	if event.is_action_pressed("toggle_hud"):
		set_hud_visible(not hud_visible)
		_ui.get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed("ui_cancel"):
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

	if event.is_action_pressed("pause"):
		match current_state:
			ApplicationStateManager.GameState.PLAYING:
				ApplicationStateManager.request_pause()
			ApplicationStateManager.GameState.PAUSED:
				ApplicationStateManager.request_resume()
			_:
				return

		_ui.get_viewport().set_input_as_handled()
		return


func set_hud_visible(visible: bool) -> void:
	hud_visible = visible
	SettingsManager.settings.hud.hud_visible = visible
	SettingsManager.save()
	hud_visibility_changed.emit(visible)
	_ui.set_hud_visible(visible)


func _on_game_state_changed(new_state: ApplicationStateManager.GameState, _previous_state: ApplicationStateManager.GameState) -> void:
	_ui.present(new_state)

	if new_state == ApplicationStateManager.GameState.PLAYING:
		_release_ui_focus()
		MouseModeManager.release(MouseModeManager.Source.MENU)
		MouseModeManager.request_mode(MouseModeManager.Source.GAMEPLAY, Input.MOUSE_MODE_CAPTURED)
	else:
		MouseModeManager.release(MouseModeManager.Source.GAMEPLAY)
		MouseModeManager.release(MouseModeManager.Source.MENU)


## NOTE Web only
func _release_ui_focus() -> void:
	# Clear focus to ensure mouse capture works correctly on next click
	var viewport: Viewport = _ui.get_viewport()
	var focus_owner: Control = viewport.gui_get_focus_owner()
	if focus_owner:
		focus_owner.release_focus()
