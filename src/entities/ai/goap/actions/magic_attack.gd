class_name MagicAttack
extends GoapAction

## Fires NPC projectiles when their cast animation is accepted

const AIM_HEIGHT: float = 1.0

var _animation: AnimationController
var _cooldown_timer: SceneTreeTimer = null


## Binds actor's animation controller before GOAP starts
func setup(animation: AnimationController) -> void:
	_animation = animation


func get_custom_class_name() -> String:
	return "MagicAttack"


func is_valid(_blackboard: Dictionary) -> bool:
	return _blackboard[GoapKeys.Fact.IN_COMBAT] == true


func get_cost(_blackboard: Dictionary) -> int:
	return 1


func get_preconditions() -> Dictionary:
	return { GoapKeys.Fact.ENEMY_IN_RANGED_RANGE: true, GoapKeys.Fact.ENEMY_ALIVE: true }


func get_effects() -> Dictionary:
	return { GoapKeys.Fact.ENEMY_ALIVE: false }


func perform(_actor: Node, _delta: float, _blackboard: Dictionary) -> bool:
	var entity: NPCEntity = _actor

	assert(entity and entity.projectile_attack_component, "projectile_attack_component missing in " + _actor.name)
	entity.npc_movement_controller.stop()
	entity.goap_controller.force_refresh_blackboard()

	var enemy_position: Vector3 = _blackboard[GoapKeys.Fact.ENEMY_POSITION]
	entity.npc_movement_controller.face_toward(enemy_position)

	if _cooldown_timer != null and _cooldown_timer.time_left > 0.0:
		return false
	if not _animation.request_action(AnimKeys.MAGIC):
		return false

	entity.magic_casted.emit()
	entity.projectile_attack_component.fire(enemy_position + Vector3.UP * AIM_HEIGHT, entity)
	_cooldown_timer = entity.get_tree().create_timer(entity.projectile_attack_component.projectile_attack.rate, false)
	return true


## Clears facing target so idle body stops turning toward old enemy position
func exit(_actor: Node) -> void:
	var entity: NPCEntity = _actor
	entity.npc_movement_controller.clear_facing()
