extends Node

## Per-player lifecycle for every player on this peer, possessed or not [br]
## Respawn [param body] is on-foot player or vehicle it drives, [param player] is who recovers through it

@warning_ignore("unused_signal")
signal player_spawning(player: PlayerEntity)
@warning_ignore("unused_signal")
signal player_finished_spawning(player: PlayerEntity)

@warning_ignore("unused_signal")
signal respawn_started(body: Node3D, player: PlayerEntity, duration: float)
@warning_ignore("unused_signal")
signal respawn_arrived(body: Node3D)
@warning_ignore("unused_signal")
signal respawn_finished(body: Node3D)
