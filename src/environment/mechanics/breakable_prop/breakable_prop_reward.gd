class_name BreakablePropReward
extends Node

## Awards gold to player that broke this prop

@export var hurtbox: Hurtbox
@export_range(1, 100, 1, "or_greater") var gold_reward: int = 5


func _ready() -> void:
	hurtbox.health.died.connect(_on_died)
	hurtbox.health.revived.connect(_on_revived)


func _on_died() -> void:
	hurtbox.hit_received.connect(_on_hit_received, CONNECT_ONE_SHOT)


func _on_revived() -> void:
	if hurtbox.hit_received.is_connected(_on_hit_received):
		hurtbox.hit_received.disconnect(_on_hit_received)


func _on_hit_received(hit_source: Node3D) -> void:
	if hit_source is PlayerEntity:
		var economy: EconomyController = hit_source.get_node(^"%EconomyController")
		economy.add_gold(gold_reward)
