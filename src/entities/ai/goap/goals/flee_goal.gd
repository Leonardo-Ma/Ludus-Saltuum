class_name FleeGoal
extends GoapGoal


func is_valid(_blackboard: Dictionary) -> bool:
	return _blackboard[GoapKeys.Fact.NEEDS_TO_FLEE] == true


func priority() -> int:
	return 100


func get_desired_state() -> Dictionary:
	return { GoapKeys.Fact.NEEDS_TO_FLEE: false }
