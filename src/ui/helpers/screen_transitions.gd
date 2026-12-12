class_name ScreenTransitions
extends Control

## Plays one screen wipe at a time and retains its preset until reveal or cancellation

signal transition_covered
signal transition_finished

var _random: RandomNumberGenerator = RandomNumberGenerator.new()
var _active_preset: ScreenTransitionPreset
var _requester: Object
var _reverse_direction: bool = false
var _pause_mode: Tween.TweenPauseMode = Tween.TWEEN_PAUSE_PROCESS

@onready var _view: ScreenTransitionView = %ScreenTransitionOverlay


func _ready() -> void:
	_view.transition_covered.connect(transition_covered.emit)
	_view.transition_finished.connect(_on_transition_finished)


## Selects a preset from the supplied pool and starts a cover for this requester
func cover(
	presets: Array[ScreenTransitionPreset],
	duration: float = -1.0,
	requester: Object = null,
	pause_mode: Tween.TweenPauseMode = Tween.TWEEN_PAUSE_PROCESS,
) -> void:
	var available_presets: Array[ScreenTransitionPreset] = []
	for preset: ScreenTransitionPreset in presets:
		if preset != null:
			available_presets.append(preset)
	if available_presets.is_empty():
		return

	_active_preset = available_presets[_random.randi_range(0, available_presets.size() - 1)]
	_requester = requester
	_pause_mode = pause_mode
	_reverse_direction = _active_preset.randomize_sweep_direction and _random.randi_range(0, 1) == 1
	show()
	_view.cover(_active_preset, duration, _reverse_direction, _pause_mode)


## Reveals using the active cover's preset and direction
func reveal(duration: float = -1.0, requester: Object = null) -> void:
	if _owns_request(requester):
		_view.reveal(_active_preset, duration, _reverse_direction, _pause_mode)


## Changes presentation of the active wipe while keeping its playback state
func set_playback_visible(shown: bool, requester: Object = null) -> void:
	if _owns_request(requester):
		visible = shown


## Cancels the active wipe for this requester
func reset_immediate(requester: Object = null) -> void:
	if _owns_request(requester):
		_view.reset_immediate()
		_clear_request()


func _owns_request(requester: Object) -> bool:
	return _active_preset != null and _requester == requester


func _clear_request() -> void:
	_active_preset = null
	_requester = null
	show()


func _on_transition_finished() -> void:
	_clear_request()
	transition_finished.emit()
