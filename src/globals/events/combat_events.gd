extends Node

## [param killer] is null for world sources (hazards, falls...)
@warning_ignore("unused_signal")
signal enemy_killed(entity_id: StringName, killer: Node3D, gold_reward: int)

## Level-scoped runtime objects (projectiles) should be freed with route
@warning_ignore("unused_signal")
signal projectile_cleanup_requested
