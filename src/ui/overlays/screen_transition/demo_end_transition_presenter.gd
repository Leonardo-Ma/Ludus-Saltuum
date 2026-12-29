class_name DemoEndTransitionPresenter
extends Node

## Slowly fades last gameplay view to black, then wipes ending screen in

## Gameplay view is fully hidden, ending screen can replace it unseen
signal covered

@export var _screen_transitions: ScreenTransitions
@export var _fade_preset: ScreenTransitionPreset
## Needs same color as fade, otherwise screen flashes between them
@export var _wipe_preset: ScreenTransitionPreset


func _ready() -> void:
	ApplicationStateManager.state_changed.connect(_on_state_changed)


func _on_state_changed(state: ApplicationStateManager.GameState, _previous_state: ApplicationStateManager.GameState) -> void:
	if state == ApplicationStateManager.GameState.DEMO_END:
		_screen_transitions.transition_covered.connect(_on_fade_covered, CONNECT_ONE_SHOT)
		_screen_transitions.cover([_fade_preset], -1.0, self)
		return

	if _screen_transitions.transition_covered.is_connected(_on_fade_covered):
		_screen_transitions.transition_covered.disconnect(_on_fade_covered)
	_screen_transitions.reset_immediate(self)


func _on_fade_covered() -> void:
	covered.emit()
	_screen_transitions.cover([_wipe_preset], 0.0, self)
	_screen_transitions.reveal(-1.0, self)
