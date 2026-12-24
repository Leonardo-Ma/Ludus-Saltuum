extends Node

## [param killer] is null for world sources (hazards, falls...)
@warning_ignore("unused_signal")
signal enemy_killed(entity_id: StringName, killer: Node3D, gold_reward: int)

## Gold earned outside enemy kills (breakable props...) [br]
## [param recipient] is null for world sources (hazards, falls...)
@warning_ignore("unused_signal")
signal gold_rewarded(recipient: Node3D, amount: int)

## Level-scoped runtime objects (projectiles) should be freed with route
@warning_ignore("unused_signal")
signal projectile_cleanup_requested
