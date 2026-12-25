extends Node

## Per-player lifecycle for every player on this peer, possessed or not

@warning_ignore("unused_signal")
signal player_spawning(player: PlayerEntity)
@warning_ignore("unused_signal")
signal player_finished_spawning(player: PlayerEntity)
