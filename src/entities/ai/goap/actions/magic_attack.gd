class_name MagicAttack
extends GoapAction

## Casts NPC projectiles, shot leaves at cast cue so interrupted casts fire nothing

const AIM_HEIGHT: float = 1.0

var _cast: CastController
var _caster: NPCEntity
## Latest target point, tracked while cast winds up
var _aim_position: Vector3
var _shot_fired: bool = false


## Binds actor and its cast controller before GOAP starts
func setup(cast: CastController, caster: NPCEntity) -> void:
	_cast = cast
	_caster = caster
	_cast.cast_released.connect(_on_cast_released)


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


## Completes on tick after cast cue fired its shot
func perform(_actor: Node, _delta: float, _blackboard: Dictionary) -> bool:
	var entity: NPCEntity = _actor

	assert(entity and entity.projectile_attack_component, "projectile_attack_component missing in " + _actor.name)
	entity.npc_movement_controller.stop()
	entity.goap_controller.force_refresh_blackboard()

	var enemy_position: Vector3 = _blackboard[GoapKeys.Fact.ENEMY_POSITION]
	entity.npc_movement_controller.face_toward(enemy_position)
	_aim_position = enemy_position + Vector3.UP * AIM_HEIGHT

	if _shot_fired:
		_shot_fired = false
		return true
	if entity.projectile_attack_component.can_fire():
		_cast.try_cast()
	return false


## Clears facing target so idle body stops turning toward old enemy position
## Cancels a cast still winding up, its shot belongs to this action
func exit(_actor: Node) -> void:
	var entity: NPCEntity = _actor
	entity.npc_movement_controller.clear_facing()
	_shot_fired = false
	if _cast.is_winding_up():
		_cast.cancel_cast()


func _on_cast_released() -> void:
	if not _caster.projectile_attack_component.try_fire(_aim_position, _caster):
		return
	_shot_fired = true
	_caster.magic_casted.emit()
