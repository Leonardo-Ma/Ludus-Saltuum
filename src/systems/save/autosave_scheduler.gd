class_name AutosaveScheduler
extends Node

## Arms timed autosaves during gameplay and recovery saves upon pause. Owner decides when armed saves can run

signal save_due

const INTERVAL: float = 300.0

var _timer: Timer
var _timed_pending: bool = false
var _recovery_pending: bool = false


func _ready() -> void:
	_timer = Timer.new()
	_timer.name = "AutoSaveTimer"
	_timer.process_mode = Node.PROCESS_MODE_PAUSABLE
	_timer.one_shot = true
	_timer.ignore_time_scale = true
	_timer.wait_time = INTERVAL
	_timer.timeout.connect(_on_timeout)
	add_child(_timer)

	ApplicationStateManager.gameplay_started.connect(_timer.start)
	ApplicationStateManager.gameplay_resumed.connect(save_due.emit)
	# Saves to dedicated recovery slot upon pause and quit
	ApplicationStateManager.gameplay_paused.connect(_on_gameplay_paused)


func is_timed_pending() -> bool:
	return _timed_pending


func is_recovery_pending() -> bool:
	return _recovery_pending


func consume_recovery() -> void:
	_recovery_pending = false


func set_timed_pending(pending: bool) -> void:
	_timed_pending = pending


func clear() -> void:
	_timed_pending = false
	_recovery_pending = false


func restart_timer() -> void:
	_timer.start()


func stop_timer() -> void:
	_timer.stop()


func _on_timeout() -> void:
	_timed_pending = true
	save_due.emit()


func _on_gameplay_paused() -> void:
	_recovery_pending = true
	save_due.emit()
