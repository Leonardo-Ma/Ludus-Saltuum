class_name ReachRangedAttackRangeGoal
extends GoapGoal


func is_valid(_blackboard: Dictionary) -> bool:
	return (
		_blackboard[GoapKeys.Fact.ENEMY_ALIVE] and _blackboard[GoapKeys.Fact.ENEMY_REACHABLE] and not _blackboard[GoapKeys.Fact.ENEMY_IN_RANGED_RANGE]
	)


func priority() -> int:
	return 9


func get_desired_state() -> Dictionary:
	return { GoapKeys.Fact.ENEMY_IN_RANGED_RANGE: true }
