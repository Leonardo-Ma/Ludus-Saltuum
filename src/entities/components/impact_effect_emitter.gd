class_name ImpactEffectEmitter
extends Node

## Plays one effect where resolved strikes land: attack's own impact effect on unguarded hits, else target surface response

## Surface response, empty one leaves only attack impact effects
@export var profile: ImpactEffectProfile

## Source of resolved strikes on this target
@onready var _hurtbox: Hurtbox = %Hurtbox


func _ready() -> void:
	assert(profile, "Missing impact effect profile in " + name)
	_hurtbox.hit_resolved.connect(_on_hit_resolved)


func _on_hit_resolved(result: HitResult) -> void:
	var effect: PackedScene = _get_effect(result)
	if effect:
		VFXManager.play_effect(effect, _get_effect_transform(result))


## Attack impact effect replaces surface response, so fireball shows fire on flesh and wood alike
func _get_effect(result: HitResult) -> PackedScene:
	if result.outcome == HitResult.Outcome.HIT and result.attack and result.attack.impact_effect:
		return result.attack.impact_effect
	return profile.outcome_effects.get(result.outcome)


## Faces strike travel when known, sized like target
func _get_effect_transform(result: HitResult) -> Transform3D:
	var effect_basis: Basis = Basis.IDENTITY
	var direction: Vector3 = result.impact_direction
	if not direction.is_zero_approx():
		var up: Vector3 = Vector3.FORWARD if direction.cross(Vector3.UP).is_zero_approx() else Vector3.UP
		effect_basis = Basis.looking_at(direction, up)
	# Uniform, so non-uniform or mirrored target scale cannot shear or flip effect
	var target_scale: Vector3 = _hurtbox.global_basis.get_scale().abs()
	var size: float = (target_scale.x + target_scale.y + target_scale.z) / 3.0
	return Transform3D(effect_basis.scaled(Vector3.ONE * size), result.impact_position)
