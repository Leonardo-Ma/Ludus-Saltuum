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
	return _blackboard[GoapKeys.IN_COMBAT] == true


func get_cost(_blackboard: Dictionary) -> int:
	return 1


func get_preconditions() -> Dictionary:
	return { GoapKeys.ENEMY_IN_RANGED_RANGE: true, GoapKeys.ENEMY_ALIVE: true }


func get_effects() -> Dictionary:
	return { GoapKeys.ENEMY_ALIVE: false }


func perform(_actor: Node, _delta: float, _blackboard: Dictionary) -> bool:
	var entity: NPCEntity = _actor

	assert(entity and entity.projectile_attack_component, "projectile_attack_component missing in " + _actor.name)
	entity.npc_movement_controller.stop()
	entity.goap_controller.force_refresh_blackboard()

	var enemy_position: Vector3 = _blackboard[GoapKeys.ENEMY_POSITION]
	var direction: Vector3 = entity.global_position.direction_to(enemy_position)
	direction.y = 0.0
	if direction.length_squared() > 0.001:
		var target_rotation_y: float = atan2(direction.x, direction.z)
		entity.global_rotation.y = lerp_angle(entity.global_rotation.y, target_rotation_y, 10.0 * _delta)

	if _cooldown_timer != null and _cooldown_timer.time_left > 0.0:
		return false
	if not _animation.request_action(AnimKeys.MAGIC):
		return false

	entity.magic_casted.emit()
	entity.projectile_attack_component.fire(enemy_position + Vector3.UP * AIM_HEIGHT, entity)
	_cooldown_timer = entity.get_tree().create_timer(entity.projectile_attack_component.projectile_attack.rate, false)
	return true
