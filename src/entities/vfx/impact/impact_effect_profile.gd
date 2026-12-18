class_name ImpactEffectProfile
extends Resource

## Surface response of struck target, one resource per surface (flesh, wood...)

## Effect per strike outcome, missing outcome shows nothing
@export var outcome_effects: Dictionary[HitResult.Outcome, PackedScene]
