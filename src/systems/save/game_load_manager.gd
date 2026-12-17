# TODO To confirm, as this works as integration, may not make sense to decouple from the systems it uses
class_name GameLoadManager
extends Node

## Integrates save system with world: capture eligibility, respawn save block, snapshot apply order [br]
## Preflights snapshots and applies sections in dependency order

const _RESPAWNING_SAVE_BLOCK: StringName = &"player_respawning"


func _ready() -> void:
	PossessionManager.player_respawning.connect(_on_player_respawning)
	PossessionManager.player_finished_respawning.connect(_on_player_finished_respawning)


## Reports whether world can receive snapshot data
func is_world_ready() -> bool:
	return _get_ready_player() != null


## Reports whether world state is safe to capture into snapshot
func can_capture() -> bool:
	# TODO Instead of blocking save, if player saved with health = 0 it should simulate a respawn and graciously respawn upon load
	var player: PlayerEntity = _get_ready_player()
	return player != null and player.health != null and player.health.current_health > 0


func apply_save_data(data: SaveData) -> bool:
	var player: PlayerEntity = _get_ready_player()
	if player == null:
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


func _get_ready_player() -> PlayerEntity:
	var player: PlayerEntity = get_tree().get_first_node_in_group(Groups.PLAYERS)
	return player if player != null and player.is_node_ready() else null


#region Respawn save block
func _on_player_respawning(_duration: float) -> void:
	SaveManager.request_save_block(_RESPAWNING_SAVE_BLOCK)


func _on_player_finished_respawning() -> void:
	SaveManager.release_save_block(_RESPAWNING_SAVE_BLOCK)
#endregion
