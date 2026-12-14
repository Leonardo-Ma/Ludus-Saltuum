class_name HitContext
extends RefCounted

## Carries eligible contact through defense without modifying attack resource

var attack: Attack
var damage: int
var outcome: HitResult.Outcome = HitResult.Outcome.HIT
var applies_damage: bool = true


func _init(delivered_attack: Attack) -> void:
	attack = delivered_attack
	damage = attack.damage


## Checks contact against a full horizontal arc centered on facing
func can_guard_from(facing: Node3D, arc_degrees: float) -> bool:
	if not attack.delivery or attack.hitkill or attack.unblockable or damage <= 0:
		return false
	var forward: Vector3 = facing.global_basis.z
	var toward_source: Vector3 = attack.delivery.direction_toward_source(facing.global_position)
	forward.y = 0.0
	toward_source.y = 0.0
	if forward.is_zero_approx() or toward_source.is_zero_approx():
		return false
	var coverage_dot: float = cos(deg_to_rad(arc_degrees * 0.5))
	var approach_dot: float = forward.normalized().dot(toward_source.normalized())
	return approach_dot >= coverage_dot or is_equal_approx(approach_dot, coverage_dot)


func avoid_damage(defense: HitResult.Outcome) -> void:
	outcome = defense
	applies_damage = false
