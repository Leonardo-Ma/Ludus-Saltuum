class_name RunClock
extends Node

## Counts how long the player has spent in a run, excluding paused time

var _play_time_seconds: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	set_process(false)


func _process(delta: float) -> void:
	assert(is_processing() and not get_tree().paused, "Clock processed outside an unpaused run in " + name)
	_play_time_seconds += delta


## Starts or stops counting without resetting elapsed time
func set_run_active(active: bool) -> void:
	set_process(active)


## Returns seconds played in the current or most recent run
func get_play_time() -> float:
	return _play_time_seconds


## Restores saved play time or clears it for a new run
func set_play_time(seconds: float) -> void:
	assert(is_finite(seconds) and seconds >= 0.0, "Invalid play time in " + name)
	_play_time_seconds = seconds
