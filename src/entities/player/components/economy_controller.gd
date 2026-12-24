@icon("uid://d18fwefho3cib") # usd.png
class_name EconomyController
extends Node

## Score and gold

signal score_changed(new_score: int)
signal gold_changed(new_gold: int)

var score: int = 0
var gold: int = 0


func _ready() -> void:
	CombatEvents.enemy_killed.connect(_on_enemy_killed)
	CombatEvents.gold_rewarded.connect(_on_gold_rewarded)


func add_score(points: int) -> void:
	assert(points >= 1, "Tried to add less than 1")
	score += points
	score_changed.emit(score)


func remove_score(points: int) -> void:
	assert(points > 0, "Tried to remove less than or 0")
	score = maxi(0, score - points)
	score_changed.emit(score)


func add_gold(amount: int) -> void:
	assert(amount >= 1, "Tried to add less than 1")
	gold += amount
	gold_changed.emit(gold)


## Returns false if insufficient gold
func remove_gold(amount: int) -> bool:
	if amount == 0:
		print_debug("Player got something for free")
	assert(amount >= 0, "Tried to remove less than 0")

	if gold < amount:
		return false
	gold -= amount
	gold_changed.emit(gold)
	return true


func _on_enemy_killed(_entity_id: StringName, killer: Node3D, gold_reward: int) -> void:
	_claim_reward(killer, gold_reward)


func _on_gold_rewarded(recipient: Node3D, amount: int) -> void:
	_claim_reward(recipient, amount)


## Ignores rewards credited to other entities
func _claim_reward(recipient: Node3D, amount: int) -> void:
	if recipient == owner and amount > 0:
		add_gold(amount)
