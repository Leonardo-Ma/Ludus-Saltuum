class_name HitDelivery
extends RefCounted

## Pairs shared attack definition with world-space approach for guard checks, knockback and impact direction
## Melee uses attacker position at impact, while projectiles use current travel direction
## An absent melee source yields no direction

## Reports an accepted contact with a null result when health rejects damage
@warning_ignore("unused_signal")
signal contact_resolved(defender: Node3D, result: HitResult)

enum Approach {
	FROM_SOURCE = 0,
	ALONG_TRAVEL = 1,
}

var definition: Attack

var approach: Approach
## Optional predicate supplied by attack delivery owner
var target_filter: Callable
var can_deflect: bool
var _source: Node3D
var _travel_direction: Vector3


func _init(attack_definition: Attack, delivery_approach: Approach, source: Node3D, travel_direction: Vector3) -> void:
	definition = attack_definition
	approach = delivery_approach
	_source = source
	_travel_direction = travel_direction


func accepts_target(defender: Node3D) -> bool:
	return target_filter.is_null() or (target_filter.is_valid() and target_filter.call(defender))


func direction_toward_source(target_position: Vector3) -> Vector3:
	if approach == Approach.ALONG_TRAVEL:
		return -_travel_direction
	if is_instance_valid(_source) and _source.is_inside_tree():
		return _source.global_position - target_position
	return Vector3.ZERO


## Returns world-space horizontal velocity away from source or along projectile travel
func get_knockback_velocity(target_position: Vector3) -> Vector3:
	var direction: Vector3 = get_impact_direction(target_position)
	direction.y = 0.0
	return direction.normalized() * definition.knockback_speed


## Returns world-space unit direction strike travels, zero without source
func get_impact_direction(target_position: Vector3) -> Vector3:
	return -direction_toward_source(target_position).normalized()
