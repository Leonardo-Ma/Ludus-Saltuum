class_name RespawnTransitionPresenter
extends Node

## Presents respawn lifecycle events through the shared screen transition control

@export var _screen_transitions: ScreenTransitions
@export var _presets: Array[ScreenTransitionPreset] = []


func _ready() -> void:
	ControlledEntityEvents.player_respawning.connect(_on_player_respawning)
	ControlledEntityEvents.player_respawn_arrived.connect(_on_player_respawn_arrived)
	ControlledEntityEvents.player_finished_respawning.connect(_on_player_finished_respawning)
	ApplicationStateManager.state_changed.connect(_on_state_changed)


## Fade in and out effect, to solid color then back
func _on_player_respawning(duration: float) -> void:
	var fade_duration: float = minf(duration, ControlledEntityEvents.RESPAWN_FADE_DURATION)
	_screen_transitions.cover(_presets, fade_duration, self, Tween.TWEEN_PAUSE_STOP)
	_screen_transitions.set_playback_visible(ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PLAYING), self)


func _on_player_respawn_arrived() -> void:
	_screen_transitions.reveal(ControlledEntityEvents.RESPAWN_FADE_DURATION, self)


func _on_player_finished_respawning() -> void:
	_screen_transitions.reset_immediate(self)


func _on_state_changed(state: ApplicationStateManager.GameState, _previous_state: ApplicationStateManager.GameState) -> void:
	_screen_transitions.set_playback_visible(state == ApplicationStateManager.GameState.PLAYING, self)
