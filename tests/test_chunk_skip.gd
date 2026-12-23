extends ProjectTest

## Verifies skipping advances route once and without score, on foot and while driving

const PLAYER: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
const CAR: PackedScene = preload("uid://c3c0sejgavc7h") # car.tscn
const ROUTE_SEED: int = 4802


func run_tests() -> void:
	MusicController.set_direction_enabled(false)
	MusicController.stop(0.0)
	var was_paused: bool = get_tree().paused
	var world: Node3D = Node3D.new()
	var container: LevelChunkContainer = LevelChunkContainer.new()
	world.add_child(container)
	container.owner = world
	var player: PlayerEntity = PLAYER.instantiate()
	world.add_child(player)
	player.owner = world
	var car: PlayerCar = CAR.instantiate()
	car.gravity_scale = 0.0
	car.position = Vector3(0.0, 60.0, 0.0)
	world.add_child(car)
	get_tree().root.add_child(world)
	await get_tree().process_frame

	ChunkManager.stage_new_game_seed(ROUTE_SEED)
	ChunkManager.reset_level_state()
	ChunkManager.initialize_level()
	ApplicationStateManager.request_play_from_save()
	var economy: EconomyController = player.get_node(^"%EconomyController")
	var score: int = economy.score

	await _skip(player, 1)
	car.enter_area.body_entered.emit(player)
	assert(car.is_driven and not player.is_in_group(Groups.CONTROLLED), "Vehicle entry failed in " + name)
	await _skip(player, 2)
	assert(not car.is_driven, "Skip kept player in vehicle in " + name)
	await _skip(player, 3)
	assert(economy.score == score, "Skipping granted score in " + name)

	ApplicationStateManager.request_main_menu()
	if not was_paused:
		release_main_menu_pause()
	ChunkManager.clear_level()
	world.queue_free()
	await get_tree().process_frame
	MusicController.set_direction_enabled(true)
	print("Chunk skip test completed")


func _skip(player: PlayerEntity, expected_index: int) -> void:
	var skipped: LevelChunk = ChunkManager.get_active_chunks()[expected_index - 1]
	ChunkManager.skip_current_chunk()
	assert(
		ChunkManager._current_chunk_index == expected_index and skipped.is_scored,
		"Skip did not advance route to %d in %s" % [expected_index, name],
	)
	assert(player.is_respawning, "Skip did not start respawn in " + name)
	await PossessionManager.player_finished_respawning
	assert(ChunkManager._current_chunk_index == expected_index, "Arrival changed route index after skip in " + name)
