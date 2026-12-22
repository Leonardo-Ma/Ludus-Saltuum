@icon("uid://cdm1p42bwmr10") # sword.png
class_name Attack
extends Resource

# TODO Improve this document comment
## This is attached to 'Attack' resources on entities to deal damage (passing to hurtbox)

@export_category("Attack Type")
@export_flags("Physical", "Fire", "Earth", "Water", "Ice", "Lightning", "Wind", "Poison") var type: int

@export_category("Attributes")
@export_range(-99999, 99999, 1, "suffix:base dmg") var damage: int
## Initial horizontal speed applied to a surviving target on an unblocked damaging hit
@export_range(0.0, 32.0, 0.1, "or_greater", "suffix:m/s") var knockback_speed: float = 0.0
@export_range(0.1, 10, 0.1, "suffix:Seconds/attack") var rate: float = 1.5
## Extra cooldown rolled per attack in [0, value], keeps groups sharing this attack from striking in sync
@export_range(0.0, 5.0, 0.05, "or_greater", "suffix:s") var max_random_delay: float = 0.0
#@export var attack_position: Vector2
@export var hitkill: bool
## Ignores invulnerability windows (hit recovery, respawn grace...), meant for world penalties like falling
@export var pierces_invulnerability: bool = false
## Bypasses guard even with a directional delivery
@export var unblockable: bool = false
## Hits whoever casted this
@export var hits_caster: bool = false

@export_category("Parry")
## Applied to attacker when its melee swing is parried or perfect blocked, none by default
@export var parried_status: StatusEffect
## Replaces status default duration for this attack
@export var override_parried_duration: bool = false
## Ignored unless override_parried_duration
@export_range(0.01, 60.0, 0.01, "suffix:s") var parried_duration: float = 2.0
## Share of knockback_speed pushing swinger away from its defender when parry stuns it
@export_range(0.0, 2.0, 0.05, "or_greater") var parried_knockback_ratio: float = 0.5

@export_category("Presentation")
## Optional effect replacing target surface response on unguarded hits, zero damage ones included (fire burst...)
@export var impact_effect: PackedScene

## Optional runtime approach on attacks delivered by a weapon or projectile
var delivery: HitDelivery


## Attaches per-strike data without changing a shared attack resource
func with_delivery(approach: HitDelivery.Approach, source: Node3D, travel_direction: Vector3 = Vector3.ZERO) -> Attack:
	var active_attack: Attack = duplicate()
	active_attack.delivery = HitDelivery.new(get_definition(), approach, source, travel_direction)
	return active_attack


func get_definition() -> Attack:
	return delivery.definition if delivery else self


## Seconds until next attack, new random delay each call
func roll_cooldown_duration() -> float:
	return rate + randf_range(0.0, max_random_delay)
