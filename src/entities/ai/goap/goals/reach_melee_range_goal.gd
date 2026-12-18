class_name ReachMeleeRangeGoal
extends GoapGoal


func is_valid(_blackboard: Dictionary) -> bool:
	return (
		_blackboard[GoapKeys.Fact.ENEMY_NEARBY] == true and _blackboard[GoapKeys.Fact.ENEMY_IN_MELEE_RANGE] == false
		and _blackboard[GoapKeys.Fact.ENEMY_REACHABLE] == true
	)


func priority() -> int:
	return 9


func get_desired_state() -> Dictionary:
	return { GoapKeys.Fact.ENEMY_IN_MELEE_RANGE: true }
