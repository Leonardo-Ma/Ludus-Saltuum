extends Node3D

## Enables local controls for a standalone traversal playtest

@onready var _player: PlayerEntity = %Player


func _ready() -> void:
	_player.set_state(PlayerEntity.PlayerState.ACTIVE)
	MouseModeManager.request_mode(MouseModeManager.Source.GAMEPLAY, Input.MOUSE_MODE_CAPTURED)


func _exit_tree() -> void:
	MouseModeManager.release(MouseModeManager.Source.GAMEPLAY)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause"):
		get_tree().quit()
