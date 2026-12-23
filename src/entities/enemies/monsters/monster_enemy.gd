class_name MonsterEnemy
extends NPCEntity

## Enemy with stats from MonsterEnemyDefinition, visuals and animation profile authored per scene

## Assign before adding a newly spawned monster to tree
@export var definition: MonsterEnemyDefinition:
	set(value):
		_assert_definition_assignable()
		definition = value

@export_category("Health Speed")
## Optional placement override of MonsterEnemyDefinition health speed curve, flat curve at 1 disables slowdown
@export var health_speed_curve_override: Curve


func _get_definition() -> EnemyDefinition:
	return definition


func _child_apply_definition() -> void:
	var health_speed: HealthSpeedController = %HealthSpeedController
	# Inspector value on this export would be silently replaced below
	assert(health_speed.curve == null, "Health speed curve must come from MonsterEnemyDefinition or override, clear it in " + name)
	health_speed.curve = health_speed_curve_override if health_speed_curve_override else definition.health_speed_curve
