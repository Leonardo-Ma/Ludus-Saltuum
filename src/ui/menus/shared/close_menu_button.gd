extends UIButton


func _button_pressed() -> void:
	ApplicationStateManager.request_close_menu()
