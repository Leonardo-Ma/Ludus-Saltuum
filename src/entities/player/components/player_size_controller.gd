class_name PlayerSizeController
extends Node

## Sole owner of player size changes, target is always base scale * size factor [br]
## One tween, so removing or replacing a size change mid-growth still lands on correct size

const RESIZE_DURATION: float = 1.0

var _size_factor: float = 1.0
var _suspended: bool = false
var _resize_tween: Tween

@onready var _player: PlayerEntity = owner
@onready var _base_scale: Vector3 = _player.scale


## Animates toward base scale * factor, only stored while suspended
func set_size_factor(factor: float) -> void:
	assert(is_node_ready(), "Size changed before ready in " + name)
	assert(factor > 0.0, "Invalid size factor in " + name)
	_size_factor = factor
	_kill_resize_tween()
	if _suspended:
		return
	_resize_tween = create_tween()
	_resize_tween.tween_property(_player, ^"scale", _base_scale * _size_factor, RESIZE_DURATION)


## Hands scale to another owner, death animation for example
func suspend() -> void:
	_suspended = true
	_kill_resize_tween()


## Takes scale back and snaps to current target
func resume() -> void:
	_suspended = false
	_kill_resize_tween()
	_player.scale = _base_scale * _size_factor


func _kill_resize_tween() -> void:
	if _resize_tween != null:
		_resize_tween.kill()
		_resize_tween = null
