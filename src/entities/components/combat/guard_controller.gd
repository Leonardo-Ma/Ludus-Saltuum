class_name GuardController
extends Node

## Owns perfect-block timing and held guard

const UNGUARDED: int = -1
const COVERAGE_DOT: float = 0.5 ## 120-degree frontal arc

enum Phase {
	IDLE = 0,
	PERFECT = 2,
	BLOCKING = 3,
}

@export var facing: Node3D
@export var perfect_window_timer: Timer

var _profile: ShieldGuardProfile
var _phase: Phase = Phase.IDLE

@onready var _animation: AnimationController = %AnimationController


func _ready() -> void:
	assert(facing and perfect_window_timer, "Guard dependencies missing in " + name)
	perfect_window_timer.timeout.connect(_on_perfect_window_timeout)
	_animation.action_interrupted.connect(_on_action_ended)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		cancel()


func equip(profile: ShieldGuardProfile) -> void:
	cancel()
	_profile = profile


func try_start() -> bool:
	if not _profile or _phase != Phase.IDLE or not can_process():
		return false
	if not _animation.request_action(AnimKeys.GUARD):
		return false
	_phase = Phase.PERFECT
	perfect_window_timer.start(_profile.perfect_window)
	return true


func cancel() -> void:
	if _phase != Phase.IDLE:
		_animation.abort_action(AnimKeys.GUARD)


## Returns remaining damage for a blocked strike, or UNGUARDED
func resolve_hit(damage: int, toward_source: Vector3) -> int:
	if _phase != Phase.PERFECT and _phase != Phase.BLOCKING:
		return UNGUARDED
	var forward: Vector3 = facing.global_basis.z
	forward.y = 0.0
	toward_source.y = 0.0
	if forward.normalized().dot(toward_source.normalized()) < COVERAGE_DOT:
		return UNGUARDED
	if _phase == Phase.PERFECT:
		_phase = Phase.BLOCKING
		perfect_window_timer.stop()
		return 0
	return damage - floori(float(damage) * _profile.damage_reduction_percent / 100.0)


func _on_perfect_window_timeout() -> void:
	_phase = Phase.BLOCKING


func _on_action_ended(action_id: StringName) -> void:
	if action_id == AnimKeys.GUARD:
		_phase = Phase.IDLE
		perfect_window_timer.stop()
