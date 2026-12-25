extends UIButton

## Hidden while no save exists


func _button_ready() -> void:
	SaveManager.save_changed.connect(_on_save_changed)
	_refresh_visibility()


func _button_pressed() -> void:
	ApplicationStateManager.request_open_menu(ApplicationStateManager.GameState.SAVE_MENU)


func _on_save_changed(_slot_index: int) -> void:
	_refresh_visibility()


func _refresh_visibility() -> void:
	var has_any_save: bool = SaveManager.has_any_save()
	# Hiding focused button would leave keyboard and gamepad without selection
	if not has_any_save and has_focus():
		find_prev_valid_focus().grab_focus()
	visible = has_any_save
