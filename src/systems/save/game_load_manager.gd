# TODO To confirm, as this works as integration, may not make sense to decouple from the systems it uses
extends Node

## Preflights snapshots and applies sections in dependency order


func apply_save_data(data: SaveData) -> bool:
	var player: PlayerEntity = get_tree().get_first_node_in_group(Groups.PLAYERS)
	if player == null or not player.is_node_ready():
		return false
	var player_save: PlayerSaveController = player.get_node(^"%PlayerSaveController")
	assert(player_save, "PlayerSaveController missing in " + name)
	if data.player.health <= 0 or data.player.score < 0 or data.player.gold < 0:
		return false
	if not CheckpointSaveController.can_apply_save_data(data.checkpoint, data.chunks.active_chunk_keys):
		return false

	var chunks: Array[LevelChunk] = ChunkManager.prepare_saved_chunks(data.chunks)
	if chunks.is_empty():
		return false
	var staged: Array[Node] = []
	staged.assign(chunks)
	var outgoing: Array[Node] = []
	outgoing.assign(ChunkManager.get_active_chunks())
	if not WorldSaveController.can_apply_save_data(data.world, staged, outgoing):
		for chunk: LevelChunk in chunks:
			chunk.free()
		return false

	CheckpointManager.reset_checkpoint()
	ChunkManager.clear_level()
	WorldSaveController.apply_save_data(data.world)
	ChunkManager.restore_level(data.chunks, chunks, player)
	CheckpointSaveController.apply_save_data(data.checkpoint, data.chunks.active_chunk_keys)

	player_save.exit_vehicle_for_load()
	player.revive()
	player_save.apply_save_data(data.player)
	player.global_transform = CheckpointManager.get_respawn_transform()
	player.finish_load()

	ApplicationStateManager.set_play_time(data.play_time_seconds)
	return true
