@tool
class_name EnemyDefinition
extends Resource

## Shared stats for any enemy variant, entity placements may override AI and perception

@export var ai_config: AIConfig
@export var perception_config: PerceptionConfig

@export_category("Stats")
@export var health: Health
@export var movement: Movement
@export var attack: Attack

@export_category("Reward")
## Gold paid to killer
@export_range(0, 1000, 1, "or_greater") var gold_reward: int = 5
