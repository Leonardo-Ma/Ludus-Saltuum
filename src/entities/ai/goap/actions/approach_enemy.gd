class_name ApproachEnemy
extends GoapAction


func get_custom_class_name() -> String:
	return "ApproachEnemy"


func is_valid(_blackboard: Dictionary) -> bool:
	return _blackboard[GoapKeys.Fact.ENEMY_ALIVE] == true and _blackboard[GoapKeys.Fact.ENEMY_REACHABLE] == true


func get_cost(_blackboard: Dictionary) -> int:
	var actor_pos: Vector3 = _blackboard[GoapKeys.Fact.POSITION]
	var enemy_pos: Vector3 = _blackboard[GoapKeys.Fact.ENEMY_POSITION]
	return int(actor_pos.distance_to(enemy_pos))


func get_preconditions() -> Dictionary:
	return { GoapKeys.Fact.ENEMY_IN_RANGED_RANGE: false }


func get_effects() -> Dictionary:
	return { GoapKeys.Fact.ENEMY_IN_RANGED_RANGE: true }


func perform(_actor: Node, _delta: float, _blackboard: Dictionary) -> bool:
	var entity: NPCEntity = _actor
	var controller: NPCMovementController = entity.npc_movement_controller
	var enemy_position: Vector3 = _blackboard[GoapKeys.Fact.ENEMY_POSITION]

	if _blackboard[GoapKeys.Fact.ENEMY_IN_RANGED_RANGE] == true:
		controller.stop()
		return true

	if not controller.request_target(enemy_position, true) or controller.is_navigation_finished():
		controller.stop()
		return true

	return false
