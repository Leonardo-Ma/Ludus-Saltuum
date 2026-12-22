class_name Cooldown
extends Node

## Readiness gate stored as GameplayClock timestamps instead of ticking timer [br]
## Remaining time derives from clock, so late HUD bindings, save snapshots or server time read same state [br]
## Steps right after GameplayClock, so finished fires before default-priority gameplay nodes read readiness in that step

signal started(duration: float)
## First physics step at or past ready time, or reset while running
signal finished

var _duration: float = 0.0
## GameplayClock time when ready
var _ready_at: float = 0.0
## Started and finished not yet emitted
var _running: bool = false


## Default keeps engine-made instances valid (duplicate(), scene instantiation...)
func _init(node_name: StringName = &"Cooldown") -> void:
	name = node_name


func _ready() -> void:
	process_physics_priority = GameplayClock.PHYSICS_PRIORITY + 1
	set_physics_process(_running)


func _physics_process(_delta: float) -> void:
	if is_ready():
		_finish()


## Restarts with [param duration] when already running
func start(duration: float) -> void:
	assert(duration > 0.0, "Cooldown duration must be positive in " + name)
	_duration = duration
	_ready_at = GameplayClock.now() + duration
	_running = true
	set_physics_process(true)
	started.emit(duration)


## Ends running cooldown immediately
func reset() -> void:
	if not _running:
		return
	_ready_at = GameplayClock.now()
	_finish()


func is_ready() -> bool:
	return GameplayClock.now() >= _ready_at


func get_remaining() -> float:
	return maxf(_ready_at - GameplayClock.now(), 0.0)


## Length of current or last cooldown, random delay included
func get_duration() -> float:
	return _duration


func _finish() -> void:
	_running = false
	set_physics_process(false)
	finished.emit()
