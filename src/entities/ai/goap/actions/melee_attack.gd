class_name MeleeAttack
extends GoapAction

## Turns the NPC toward its target and requests a swing through its melee controller

var _melee: MeleeCombatController


## Binds actor's controller before GOAP starts
func setup(melee: MeleeCombatController) -> void:
	_melee = melee


func get_custom_class_name() -> String:
	return "MeleeAttack"


func is_valid(_blackboard: Dictionary) -> bool:
	return _blackboard[GoapKeys.IN_COMBAT] == true


func get_cost(_blackboard: Dictionary) -> int:
	return 1


func get_preconditions() -> Dictionary:
	return { GoapKeys.ENEMY_IN_MELEE_RANGE: true, GoapKeys.ENEMY_ALIVE: true }


func get_effects() -> Dictionary:
	return { GoapKeys.ENEMY_ALIVE: false }


func perform(_actor: Node, _delta: float, _blackboard: Dictionary) -> bool:
	var entity: NPCEntity = _actor
	assert(entity, "MeleeAttack: actor is not NPCEntity: " + str(_actor))
	entity.npc_movement_controller.stop()

	var enemy_pos: Vector3 = _blackboard[GoapKeys.ENEMY_POSITION]
	entity.npc_movement_controller.face_toward(enemy_pos)

	return _melee.try_attack()


## Clears facing target so idle body stops turning toward old enemy position
func exit(_actor: Node) -> void:
	var entity: NPCEntity = _actor
	entity.npc_movement_controller.clear_facing()
