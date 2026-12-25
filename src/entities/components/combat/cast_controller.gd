class_name CastController
extends Node

## Holds accepted cast from windup to its animation cue, so interrupted cast releases nothing [br]
## Caster spawns its own effect on cast_released (projectile...)

## Emitted at cast cue, cast is past windup
signal cast_released

var _winding_up: bool = false

@onready var _animation: AnimationController = %AnimationController


func _ready() -> void:
	_animation.action_cue_reached.connect(_on_action_cue_reached)
	_animation.action_finished.connect(_on_action_finished)
	_animation.action_interrupted.connect(_on_action_interrupted)


## Refused while its animation cannot start
func try_cast() -> bool:
	if _winding_up or not _animation.request_action(AnimKeys.Action.MAGIC):
		return false
	_winding_up = true
	return true


## Stops windup or recovery
func cancel_cast() -> void:
	_animation.abort_action(AnimKeys.Action.MAGIC)


## True from accepted cast until its cue or interruption
func is_winding_up() -> bool:
	return _winding_up


func _on_action_cue_reached(action: AnimKeys.Action) -> void:
	if action != AnimKeys.Action.MAGIC or not _winding_up:
		return
	_winding_up = false
	cast_released.emit()


func _on_action_finished(action: AnimKeys.Action) -> void:
	if action == AnimKeys.Action.MAGIC and _winding_up:
		_winding_up = false
		assert(false, "Cast clip finished without cast cue in " + name)


func _on_action_interrupted(action: AnimKeys.Action) -> void:
	if action == AnimKeys.Action.MAGIC:
		_winding_up = false
