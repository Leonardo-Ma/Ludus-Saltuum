extends UIButton


func _button_pressed() -> void:
	ApplicationStateManager.request_open_menu(ApplicationStateManager.GameState.CREDITS_MENU)
