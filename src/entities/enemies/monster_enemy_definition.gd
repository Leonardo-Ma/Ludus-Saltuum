@tool
class_name MonsterEnemyDefinition
extends EnemyDefinition

## Shared configuration for a monster variant, entity placements may override health speed curve

@export_category("Health Speed")
## Optional move speed multiplier (y) at health ratio (x), 1 is full speed, raise curve max value for speed-ups
@export var health_speed_curve: Curve
