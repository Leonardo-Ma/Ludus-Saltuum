class_name BreakablePropReward
extends Node

## Rewards gold to entity that broke this prop

@export var hurtbox: Hurtbox
@export_range(1, 100, 1, "or_greater") var gold_reward: int = 5


func _ready() -> void:
	hurtbox.health.died.connect(_on_died)


func _on_died() -> void:
	CombatEvents.gold_rewarded.emit(hurtbox.health.get_killer(), gold_reward)
