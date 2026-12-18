class_name HitResult
extends RefCounted

## Outcome and health lost after applying a strike

enum Outcome {
	HIT = 0,
	BLOCK = 1,
	PERFECT_BLOCK = 2,
	PARRY = 3,
	PROJECTILE_DEFLECT = 4,
}

var attack: Attack
var outcome: Outcome
var health_lost: int
## World-space horizontal velocity for a surviving target
var knockback_velocity: Vector3
## World-space point where strike landed
var impact_position: Vector3
## World-space unit direction strike traveled, zero when its source is unknown
var impact_direction: Vector3


func _init(
	attack_definition: Attack,
	hit_outcome: Outcome,
	applied_health_loss: int,
	push_velocity: Vector3 = Vector3.ZERO,
	contact_point: Vector3 = Vector3.ZERO,
	contact_heading: Vector3 = Vector3.ZERO,
) -> void:
	attack = attack_definition
	outcome = hit_outcome
	health_lost = applied_health_loss
	knockback_velocity = push_velocity
	impact_position = contact_point
	impact_direction = contact_heading


## Parry or perfect block, deflected projectiles excluded
func is_parry() -> bool:
	return outcome == Outcome.PERFECT_BLOCK or outcome == Outcome.PARRY
