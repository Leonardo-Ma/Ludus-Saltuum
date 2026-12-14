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


func _init(attack_definition: Attack, hit_outcome: Outcome, applied_health_loss: int) -> void:
	attack = attack_definition
	outcome = hit_outcome
	health_lost = applied_health_loss
