class_name GuardController
extends Node

## Owns perfect-block timing and held guard

enum Phase {
	IDLE = 0,
	PERFECT = 2,
	BLOCKING = 3,
}

@export var facing: Node3D
@export var perfect_window_timer: Timer
## Full horizontal arc. Defaults to 120 degrees for shields without an override
@export_range(0.0, 360.0, 0.1, "suffix:°") var guard_arc_degrees: float = 120.0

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
	if not _animation.request_action(AnimKeys.Action.GUARD):
		return false
	_phase = Phase.PERFECT
	perfect_window_timer.start(_profile.perfect_window)
	return true


func cancel() -> void:
	if _phase != Phase.IDLE:
		_animation.abort_action(AnimKeys.Action.GUARD)


func can_shield_bash() -> bool:
	return _profile != null and _phase != Phase.IDLE


## Resolves shield mitigation at the player's damage intake
func resolve_contact(context: HitContext) -> void:
	if _phase == Phase.IDLE:
		return
	var arc_degrees: float = _profile.guard_arc_degrees if _profile.guard_arc_degrees > 0.0 else guard_arc_degrees
	if not context.can_guard_from(facing, arc_degrees):
		return
	if _phase == Phase.PERFECT:
		_phase = Phase.BLOCKING
		perfect_window_timer.stop()
		context.avoid_damage(HitResult.Outcome.PERFECT_BLOCK)
		return
	context.damage -= floori(float(context.damage) * _profile.damage_reduction_percent / 100.0)
	context.outcome = HitResult.Outcome.BLOCK


func _on_perfect_window_timeout() -> void:
	_phase = Phase.BLOCKING


func _on_action_ended(action: AnimKeys.Action) -> void:
	if action == AnimKeys.Action.GUARD:
		_phase = Phase.IDLE
		perfect_window_timer.stop()
