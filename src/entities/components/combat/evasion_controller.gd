class_name EvasionController
extends Node

## Resolves contact avoidance from active evasion statuses [br]
## Optional, entities without it ignore evasion statuses

@onready var _hurtbox: Hurtbox = %Hurtbox
@onready var _status: StatusManager = %StatusManager
@onready var _lifecycle: EntityLifecycleController = %EntityLifecycleController


func _ready() -> void:
	_hurtbox.add_defense_resolver(resolve_contact, Hurtbox.DefensePhase.AVOIDANCE)
	_lifecycle.disabling.connect(_clear_evasion)
	_lifecycle.reviving.connect(_clear_evasion)


## Hazards carry no delivery, hitkill and piercing attacks ignore evasion like other invulnerability
func resolve_contact(context: HitContext) -> void:
	var attack: Attack = context.attack
	if attack.delivery and not attack.hitkill and not attack.pierces_invulnerability and _status.has_status_tag(StatusEffect.Tag.EVADING):
		context.avoid_damage(HitResult.Outcome.EVADE)


func _clear_evasion() -> void:
	_status.remove_statuses_with_tags([StatusEffect.Tag.EVADING], StatusEffect.RemovalReason.CLEARED)
