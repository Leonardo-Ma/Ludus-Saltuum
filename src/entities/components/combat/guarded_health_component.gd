class_name GuardedHealthComponent
extends HealthComponent

## Resolves shield mitigation at the player's damage intake

@onready var _guard: GuardController = %GuardController


func _resolve_hit(attack: Attack) -> void:
	if attack.delivery and not attack.hitkill and not attack.unblockable and attack.damage > 0:
		var toward_source: Vector3 = attack.delivery.direction_toward_source(_guard.facing.global_position)
		var remaining_damage: int = _guard.resolve_hit(attack.damage, toward_source)
		if remaining_damage != GuardController.UNGUARDED:
			var outcome: HitResult.Outcome = HitResult.Outcome.PERFECT_BLOCK if remaining_damage == 0 else HitResult.Outcome.BLOCK
			_apply_damage(attack, remaining_damage, outcome)
			return
	super(attack)
