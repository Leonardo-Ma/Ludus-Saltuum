extends ColorRect


func _ready() -> void:
	GameplayStateManager.gameplay_mode_changed.connect(_on_gameplay_mode_changed)
	visible = not GameplayStateManager.is_in_mode(GameplayStateManager.GameplayMode.RACING)


func _on_gameplay_mode_changed(new_mode: GameplayStateManager.GameplayMode, _previous_mode: GameplayStateManager.GameplayMode) -> void:
	visible = new_mode != GameplayStateManager.GameplayMode.RACING
