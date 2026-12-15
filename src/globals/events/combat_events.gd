extends Node

@warning_ignore("unused_signal")
signal enemy_killed(entity_id: StringName)

## Level-scoped runtime objects (projectiles) should be freed with route
@warning_ignore("unused_signal")
signal projectile_cleanup_requested
