class_name HitDelivery
extends RefCounted

## Pairs shared attack definition with world-space approach for guard checks
## Melee uses attacker position at impact, while projectiles use reverse launch direction
## A freed melee source yields no direction

enum Approach {
	FROM_SOURCE = 0,
	ALONG_TRAVEL = 1,
}

var definition: Attack

var _approach: Approach
var _source: Node3D
var _travel_direction: Vector3


func _init(attack_definition: Attack, approach: Approach, source: Node3D, travel_direction: Vector3) -> void:
	definition = attack_definition
	_approach = approach
	_source = source
	_travel_direction = travel_direction


func direction_toward_source(target_position: Vector3) -> Vector3:
	if _approach == Approach.ALONG_TRAVEL:
		return -_travel_direction
	if is_instance_valid(_source):
		return _source.global_position - target_position
	return Vector3.ZERO
