class_name BreakablePropReward
extends Node

## Awards gold to player that broke this prop

@export var hurtbox: Hurtbox
@export_range(1, 100, 1, "or_greater") var gold_reward: int = 5


func _ready() -> void:
	hurtbox.health.died.connect(_on_died)


func _on_died() -> void:
	var killer: Node3D = hurtbox.health.get_killer()
	if killer is PlayerEntity:
		var economy: EconomyController = killer.get_node(^"%EconomyController")
		economy.add_gold(gold_reward)
