extends UIButton


func _button_ready() -> void:
	pass


func _button_pressed() -> void:
	if not SaveManager.has_any_save():
		SaveManager.start_new_playthrough()
	elif SaveManager.continue_latest_playthrough():
		ApplicationStateManager.request_play_from_save()
