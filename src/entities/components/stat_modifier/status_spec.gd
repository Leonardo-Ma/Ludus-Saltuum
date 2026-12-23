class_name StatusSpec
extends RefCounted

## One application request of StatusEffect, carries per-application overrides of effect defaults

var effect: StatusEffect
var duration_policy: StatusEffect.DurationPolicy
var duration: float
## Instance ID of instigator or owning action, 0 for world sources (pickups, hazards...) [br]
## Process-local, replace with network source identity when multiplayer exists
var source_id: int = 0


func _init(status_effect: StatusEffect) -> void:
	effect = status_effect
	duration_policy = status_effect.duration_policy
	duration = status_effect.default_duration


## Finite duration for this application only (pickup specific timers...)
func override_duration(seconds: float) -> void:
	duration_policy = StatusEffect.DurationPolicy.HAS_DURATION
	duration = seconds


func make_infinite() -> void:
	duration_policy = StatusEffect.DurationPolicy.INFINITE
