extends ProjectTest

## Verifies respawns route per body: any respawn blocks saving, only possessed body reaches presentation


func run_tests() -> void:
	var previous_entity: Node3D = PossessionManager.controlled_entity
	var previous_player: PlayerEntity = PossessionManager.get_controlled_player()
	PossessionManager.set_controlled_player(null)
	assert(not SaveManager.is_save_blocked(), "Save already blocked before respawn events in " + name)

	# Bodies stay outside tree so only emitted signals reach listeners
	var first: CharacterBody3D = CharacterBody3D.new()
	var second: CharacterBody3D = CharacterBody3D.new()
	var presented: Array[float] = []
	var on_respawning: Callable = func(duration: float) -> void:
		presented.append(duration)
	PossessionManager.player_respawning.connect(on_respawning)

	PlayerEvents.respawn_started.emit(first, null, 1.0)
	assert(SaveManager.is_save_blocked(), "Non-possessed respawn did not block save in " + name)
	assert(presented.is_empty(), "Non-possessed respawn reached presentation in " + name)

	PlayerEvents.respawn_started.emit(second, null, 1.0)
	PlayerEvents.respawn_finished.emit(first)
	assert(SaveManager.is_save_blocked(), "Save block released while another body respawned in " + name)
	PlayerEvents.respawn_finished.emit(second)
	assert(not SaveManager.is_save_blocked(), "Save block outlived last respawn in " + name)

	PlayerEvents.respawn_finished.emit(first)
	assert(not SaveManager.is_save_blocked(), "Repeated finish changed save block in " + name)

	var driver: PlayerEntity = PlayerEntity.new()
	PossessionManager.set_controlled_entity(first, driver)
	PlayerEvents.respawn_started.emit(first, driver, 1.0)
	assert(presented.size() == 1 and is_equal_approx(presented[0], 1.0), "Possessed respawn did not reach presentation in " + name)
	PlayerEvents.respawn_finished.emit(first)
	assert(not SaveManager.is_save_blocked(), "Possessed respawn kept save blocked in " + name)
	PossessionManager.set_controlled_player(null)

	PossessionManager.player_respawning.disconnect(on_respawning)
	first.free()
	second.free()
	driver.free()
	if is_instance_valid(previous_entity) and is_instance_valid(previous_player):
		PossessionManager.set_controlled_entity(previous_entity, previous_player)
	print("Respawn events test completed.")
