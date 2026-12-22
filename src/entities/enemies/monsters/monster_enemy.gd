class_name MonsterEnemy
extends NPCEntity

## Enemy with stats from EnemyDefinition, visuals and animation profile authored per scene

## Assign before adding a newly spawned monster to tree
@export var definition: EnemyDefinition:
	set(value):
		_assert_definition_assignable()
		definition = value


func _get_definition() -> EnemyDefinition:
	return definition
