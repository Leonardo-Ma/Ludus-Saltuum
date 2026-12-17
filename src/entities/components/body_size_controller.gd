class_name BodySizeController
extends Node

## Sole owner of body size changes, target is always base scale * BODY_SCALE stat [br]
## One tween, so removing or replacing a size change mid-growth still lands on correct size

# BUG Growth does not check ceiling or wall clearance, body can embed in geometry

## Animated resize only, spawn and revive snaps stay silent
signal resize_started(duration: float)

const RESIZE_DURATION: float = 1.0

@export var body: CharacterBody3D
@export var stats: StatsComponent

var _size_factor: float = 1.0
var _suspended: bool = false
var _resize_tween: Tween
var _base_scale: Vector3


func _ready() -> void:
	_base_scale = body.scale
	stats.stat_changed.connect(_on_stat_changed)
	# Siblings register startup modifiers in their own _ready, so spawn snaps once whole body is ready instead of tweening
	if body.is_node_ready():
		_snap_to_stat()
	else:
		body.ready.connect(_snap_to_stat, CONNECT_ONE_SHOT)


## Hands scale to another owner, death animation for example
func suspend() -> void:
	_suspended = true
	_kill_resize_tween()


## Takes scale back and snaps to current target
func resume() -> void:
	_suspended = false
	_kill_resize_tween()
	body.scale = _base_scale * _size_factor


func _on_stat_changed(stat: StatModifier.Stat) -> void:
	if stat == StatModifier.Stat.BODY_SCALE:
		_set_size_factor(stats.get_value(stat))


## Animates toward base scale * factor, only stored while suspended
func _set_size_factor(factor: float) -> void:
	# Current target already, after spawn snap or touch that left value unchanged
	if is_equal_approx(factor, _size_factor):
		return
	_size_factor = factor
	_kill_resize_tween()
	if _suspended:
		return
	# Body transform changes on physics step, like its collision
	_resize_tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_resize_tween.tween_property(body, ^"scale", _base_scale * _size_factor, RESIZE_DURATION)
	resize_started.emit(RESIZE_DURATION)


func _snap_to_stat() -> void:
	_size_factor = stats.get_value(StatModifier.Stat.BODY_SCALE)
	if not _suspended:
		body.scale = _base_scale * _size_factor


func _kill_resize_tween() -> void:
	if _resize_tween != null:
		_resize_tween.kill()
		_resize_tween = null
