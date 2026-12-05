extends ProjectTest

## Exercises save and load across gameplay and application menus in isolated profile

const PLAYER_SCENE: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
const NEW_GAME_BUTTON: GDScript = preload("uid://b8xklo3ubuprp") # new_game.gd
const COIN_SCENE: PackedScene = preload("uid://be65x13d4tlnt") # gold_coin.tscn
const HUMANOID_SCENE: PackedScene = preload("uid://cq301lp0jblvc") # enemy_template.tscn
const MAGE_DEFINITION: EnemyDefinition = preload("uid://bs2nf1swis8cm") # skeleton_mage_definition.tres
const CHECKPOINT_SCENE: PackedScene = preload("uid://bhbjsqv8pu1x8") # checkpoint_flag.tscn
const MANUAL_SLOT: int = SaveManager.MANUAL_SLOTS - 1
const AUTOSAVE_SLOT: int = SaveManager.MANUAL_SLOTS


func run_tests() -> void:
	var music_state_changed: Callable = MusicCoordinator._on_game_state_changed
	ApplicationStateManager.state_changed.disconnect(music_state_changed)
	MusicController.stop(0.0)

	var world: Node = Node.new()
	world.name = "SaveTestWorld"
	var chunk_container: LevelChunkContainer = LevelChunkContainer.new()
	chunk_container.position = Vector3(12, 4, 21)
	world.add_child(chunk_container)
	chunk_container.owner = world
	var player: PlayerEntity = PLAYER_SCENE.instantiate()
	world.add_child(player)
	player.owner = world
	get_tree().root.add_child(world)
	await get_tree().process_frame

	ChunkManager.stage_new_game_seed(4802)
	ApplicationStateManager.set_play_time(99.0)
	assert(SaveManager.initialize_new_save(MANUAL_SLOT), "New game failed in " + name)
	assert(is_zero_approx(ApplicationStateManager.get_play_time()), "New game retained play time in " + name)
	ApplicationStateManager.request_play_from_save()
	_test_play_time_round_trip()
	_test_repeated_chunk_exit(player)
	_test_invalid_loads(player)
	_test_quit_destinations(player)
	_test_legacy_manual_save(player)
	_test_previous_entity_keys_reset()
	await _test_recycled_route(player, world)
	_test_nested_placements(world)
	_test_generic_world_state(world)
	await _test_world_states(world)
	await _test_breakable_prop_states(player)

	ApplicationStateManager.main_menu_requested.connect(_on_main_menu_requested, CONNECT_ONE_SHOT)
	ApplicationStateManager.request_main_menu()
	ApplicationStateManager.request_open_menu(ApplicationStateManager.GameState.SETTINGS)
	assert(not SaveManager.save_to_quick_slot(), "Settings over main menu enabled saving in " + name)
	ApplicationStateManager.request_close_menu()
	ChunkManager.clear_level()
	world.queue_free()
	await get_tree().process_frame
	ApplicationStateManager.state_changed.connect(music_state_changed)


func _test_play_time_round_trip() -> void:
	var elapsed: float = 187.25
	ApplicationStateManager.set_play_time(elapsed)
	assert(SaveManager.save_to_quick_slot(), "Play time save failed in " + name)
	assert(SaveManager.get_slot_data(MANUAL_SLOT).play_time_seconds == elapsed, "Saved play time changed in " + name)
	ApplicationStateManager.set_play_time(0.0)
	assert(SaveManager.load_from_slot(MANUAL_SLOT), "Play time load failed in " + name)
	assert(ApplicationStateManager.get_play_time() == elapsed, "Load did not restore play time in " + name)


func _test_repeated_chunk_exit(player: PlayerEntity) -> void:
	var chunk: LevelChunk = ChunkManager.get_active_chunks()[0]
	var economy: EconomyController = player.get_node(^"%EconomyController")
	var starting_score: int = economy.score
	var status: SpeedBoostStatus = SpeedBoostStatus.new()
	player.status_manager.apply_status(status)
	chunk.exit_trigger.body_entered.emit(player)
	var completion_score: int = economy.score
	assert(
		chunk.is_scored and completion_score == starting_score + chunk.completion_score,
		"First chunk exit did not award authored score in " + name,
	)
	assert(player.status_manager.get_active_statuses().is_empty(), "First chunk exit retained temporary status in " + name)

	player.status_manager.apply_status(status)
	chunk.exit_trigger.body_entered.emit(player)
	assert(player.status_manager.get_active_statuses().is_empty(), "Repeated chunk exit retained temporary status in " + name)
	assert(economy.score == completion_score, "Repeated chunk exit awarded score again in " + name)


func _test_invalid_loads(player: PlayerEntity) -> void:
	var economy: EconomyController = player.get_node(^"%EconomyController")
	var snapshot: SaveData = SaveManager._build_save_data(AUTOSAVE_SLOT, true)
	var live_chunk: LevelChunk = ChunkManager.get_active_chunks()[0]
	var live_transform: Transform3D = player.global_transform
	snapshot.player.gold = 200
	snapshot.world.entity_states[&"rejected_load"] = { &"collected": true }
	snapshot.chunks.generation_version = -1
	_assert_rejected(snapshot)
	snapshot.chunks.generation_version = ChunkManager.GENERATION_VERSION

	var chunk_key: int = snapshot.chunks.active_chunk_keys[0]
	var original_uid: String = snapshot.chunks.chunk_key_to_scene_uid[chunk_key]
	snapshot.chunks.chunk_key_to_scene_uid[chunk_key] = "uid://invalid"
	_assert_rejected(snapshot)
	snapshot.chunks.chunk_key_to_scene_uid[chunk_key] = original_uid

	for active_key: int in snapshot.chunks.active_chunk_keys:
		snapshot.chunks.scored_chunk_keys[active_key] = true
	_assert_rejected(snapshot)
	snapshot.chunks.scored_chunk_keys.clear()

	snapshot.checkpoint.has_checkpoint_position = true
	snapshot.checkpoint.checkpoint_chunk_index = CheckpointSaveData.WORLD_CHECKPOINT_INDEX - 1
	_assert_rejected(snapshot)
	snapshot.checkpoint.checkpoint_chunk_index = snapshot.chunks.active_chunk_keys.size()
	_assert_rejected(snapshot)
	snapshot.checkpoint.checkpoint_chunk_index = 0
	snapshot.checkpoint.checkpoint_chunk_key = snapshot.chunks.next_chunk_key
	_assert_rejected(snapshot)
	snapshot.checkpoint.checkpoint_chunk_key = CheckpointSaveData.WORLD_CHECKPOINT_KEY
	snapshot.chunks.first_chunk_transform.basis = Basis.from_scale(Vector3.ZERO)
	_assert_rejected(snapshot)
	snapshot.chunks.first_chunk_transform.basis = Basis.IDENTITY
	snapshot.checkpoint.checkpoint_chunk_key = snapshot.chunks.next_chunk_key
	assert(ChunkManager.get_active_chunks()[0] == live_chunk, "Failed load replaced live route in " + name)
	assert(player.global_transform == live_transform and economy.gold == 0, "Failed load changed player in " + name)
	assert(WorldSaveController.get_entity_state(&"rejected_load").is_empty(), "Failed load changed world in " + name)
	assert(SaveManager.save_to_quick_slot(), "Failed load changed manual destination in " + name)
	assert(SaveManager.get_slot_data(MANUAL_SLOT).player.gold == 0, "Manual slot was not written in " + name)
	assert(SaveManager.rename_slot(MANUAL_SLOT, "霧の谷 🦊"), "Manual rename failed in " + name)
	assert(SaveManager.save_to_quick_slot(), "Renamed manual slot could not be saved in " + name)
	assert(SaveManager.get_slot_data(MANUAL_SLOT).display_name == "霧の谷 🦊", "Quick save lost the name in " + name)

	snapshot.save_timestamp += 10
	assert(ResourceSaver.save(snapshot, SaveManager._slot_path(AUTOSAVE_SLOT)) == OK, "Could not write menu fixture in " + name)
	ApplicationStateManager.request_main_menu()
	var button: UIButton = NEW_GAME_BUTTON.new()
	button._button_pressed()
	button.free()
	assert(ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.MAIN_MENU), "Failed load started gameplay in " + name)


func _assert_rejected(snapshot: SaveData) -> void:
	assert(ResourceSaver.save(snapshot, SaveManager._slot_path(AUTOSAVE_SLOT)) == OK, "Could not write invalid snapshot in " + name)
	assert(not SaveManager.load_from_slot(AUTOSAVE_SLOT), "Invalid snapshot loaded in " + name)
	assert(not SaveManager.is_save_blocked(), "Failed load left saving blocked in " + name)


func _test_quit_destinations(player: PlayerEntity) -> void:
	var economy: EconomyController = player.get_node(^"%EconomyController")
	assert(SaveManager.initialize_new_save(MANUAL_SLOT), "Could not restart gameplay in " + name)
	ApplicationStateManager.request_play_from_save()
	economy.gold = 10
	SaveManager._next_auto_slot = 0
	SaveManager._on_auto_save()
	var snapshot: SaveData = SaveManager.get_slot_data(AUTOSAVE_SLOT)
	assert(snapshot.manual_slot_index == MANUAL_SLOT and snapshot.player.gold == 10, "Autosave lost manual destination in " + name)
	snapshot.checkpoint.has_checkpoint_position = true
	snapshot.checkpoint.checkpoint_chunk_index = 0
	snapshot.checkpoint.checkpoint_local_transform.origin = Vector3(0, 5, 0)
	assert(ResourceSaver.save(snapshot, SaveManager._slot_path(AUTOSAVE_SLOT)) == OK, "Could not add checkpoint fixture in " + name)

	ApplicationStateManager.request_pause()
	ApplicationStateManager.request_open_menu(ApplicationStateManager.GameState.SAVE_MENU)
	CheckpointManager.checkpoint_loaded.connect(_on_checkpoint_loaded, CONNECT_ONE_SHOT)
	assert(SaveManager.load_from_slot(AUTOSAVE_SLOT), "Autosave could not resume in " + name)
	assert(player.global_transform.is_equal_approx(CheckpointManager.get_respawn_transform()), "Player missed restored checkpoint in " + name)
	assert(CheckpointManager.get_checkpoint_chunk_key() == snapshot.chunks.active_chunk_keys[0], "First chunk checkpoint rejected in " + name)
	ApplicationStateManager.request_play_from_save()
	ApplicationStateManager.request_pause()

	economy.gold = 20
	ApplicationStateManager.quit_requested.emit()
	assert(SaveManager.get_slot_data(MANUAL_SLOT).player.gold == 20, "Quit from Pause missed manual slot in " + name)
	ApplicationStateManager.request_open_menu(ApplicationStateManager.GameState.SETTINGS)
	economy.gold = 30
	ApplicationStateManager.quit_requested.emit()
	assert(SaveManager.get_slot_data(MANUAL_SLOT).player.gold == 30, "Quit from Settings missed manual slot in " + name)
	assert(SaveManager.get_slot_data(AUTOSAVE_SLOT).player.gold == 10, "Quit overwrote rotating autosave in " + name)

	economy.gold = 40
	SaveManager.request_save_block(&"player_respawning")
	ApplicationStateManager.quit_requested.emit()
	SaveManager.release_save_block(&"player_respawning")
	assert(SaveManager.get_slot_data(MANUAL_SLOT).player.gold == 30, "Quit saved an incomplete respawn in " + name)

	var quick_save: InputEventAction = InputEventAction.new()
	quick_save.action = &"quick_save"
	quick_save.pressed = true
	SaveManager._unhandled_input(quick_save)
	assert(SaveManager.get_slot_data(MANUAL_SLOT).player.gold == 40, "Quick save missed manual slot in " + name)

	snapshot.manual_slot_index = -1
	snapshot.checkpoint.checkpoint_chunk_index = CheckpointSaveData.WORLD_CHECKPOINT_INDEX
	var world_position: Vector3 = Vector3(18, 5, -12)
	snapshot.checkpoint.checkpoint_local_transform.origin = world_position
	var auto_path: String = SaveManager._slot_path(AUTOSAVE_SLOT)
	assert(ResourceSaver.save(snapshot, auto_path) == OK, "Could not write legacy autosave in " + name)
	assert(not FileAccess.get_file_as_string(auto_path).contains("manual_slot_index"), "Legacy fixture contains manual slot field in " + name)
	assert(SaveManager.get_slot_data(AUTOSAVE_SLOT).manual_slot_index == -1, "Missing manual slot field did not default to -1 in " + name)
	assert(SaveManager.load_from_slot(AUTOSAVE_SLOT), "Legacy autosave could not resume in " + name)
	assert(CheckpointManager.has_active_checkpoint() and player.global_position == world_position, "World checkpoint was not restored in " + name)
	assert(SaveManager.save_to_quick_slot(), "Legacy autosave did not establish a manual destination in " + name)
	assert(SaveManager.get_slot_data(SaveManager.FIRST_MANUAL_SLOT).player.gold == 10, "Legacy autosave missed first manual slot in " + name)


func _on_checkpoint_loaded(_position: Vector3) -> void:
	assert(SaveManager.is_save_blocked(), "Saving was enabled during checkpoint restore in " + name)
	assert(not SaveManager.save_to_quick_slot(true), "Forced save bypassed load block in " + name)


func _on_main_menu_requested() -> void:
	assert(not SaveManager.save_to_quick_slot(), "Saving was enabled during main menu reset in " + name)


func _test_legacy_manual_save(player: PlayerEntity) -> void:
	var economy: EconomyController = player.get_node(^"%EconomyController")
	var slot_index: int = SaveManager.FIRST_MANUAL_SLOT
	var error: Error = DirAccess.copy_absolute("res://tests/saves/slot_0.tres", SaveManager._slot_path(slot_index))
	assert(error == OK, "Could not stage version 1 save in " + name)
	assert(SaveManager.load_from_slot(slot_index), "Could not restore version 1 save in " + name)
	assert(
		ApplicationStateManager.get_play_time() == SaveManager.get_slot_data(slot_index).play_time_seconds,
		"Version 1 play time was not restored in " + name,
	)
	assert(economy.gold == 70, "Version 1 player data was not restored in " + name)
	assert(economy.score == 495, "Version 1 score was not restored in " + name)
	assert(player.global_transform.is_equal_approx(CheckpointManager.get_respawn_transform()), "Version 1 checkpoint was not restored in " + name)


func _test_recycled_route(player: PlayerEntity, world: Node) -> void:
	var fixture: SaveData = SaveManager._build_save_data(MANUAL_SLOT, false)
	fixture.checkpoint.has_checkpoint_position = false
	fixture.chunks.has_first_chunk_transform = false
	fixture.chunks.active_chunk_keys = [0, 1, 2]
	fixture.chunks.next_chunk_key = 3
	fixture.chunks.scored_chunk_keys = { }
	fixture.chunks.chunk_key_to_scene_uid = {
		0: "uid://pj23j5mj4bnh", # 04_short_grass_right.tscn
		1: "uid://dj2polxcruojl", # 01_grass.tscn
		2: "uid://dokj03gad5hdg", # 07_dungeon.tscn
	}
	assert(GameLoadManager.apply_save_data(fixture), "Could not stage turn in " + name)
	var first_survivor: LevelChunk = ChunkManager.get_chunk_by_key(1)
	var chunk_checkpoint: Checkpoint = first_survivor.get_node("GrassPlatform19/Checkpoint")
	var coin: Collectible = first_survivor.get_node("GrassPlatform17/GoldCoin")
	var enemy: NPCEntity = ChunkManager.get_chunk_by_key(2).get_node("Barbarian")
	var coin_id: StringName = coin.persistent_state.entity_id
	var enemy_id: StringName = enemy.persistent_state.entity_id
	var retired_planner: WeakRef = weakref(enemy.goap_agent._action_planner)
	assert(coin_id != &"" and enemy_id != &"", "Procedural entities entered with missing IDs in " + name)
	assert(
		coin_id == StringName("%d:%d:%s" % [fixture.chunks.world_seed, first_survivor.chunk_key, coin.placement_id]),
		"Chunk instances share a placement identity in " + name,
	)
	CheckpointManager.on_checkpoint_activated(chunk_checkpoint)
	ChunkManager.recycle_oldest_chunk()
	var survivor_transform: Transform3D = first_survivor.global_transform
	var next_transform: Transform3D = ChunkManager.get_chunk_by_key(2).global_transform
	var checkpoint_transform: Transform3D = CheckpointManager.get_respawn_transform()
	assert(not survivor_transform.basis.is_equal_approx(Basis.IDENTITY), "Turn fixture did not rotate surviving chunk in " + name)
	assert(CheckpointManager.get_checkpoint_chunk_key() == 1, "Recycling changed surviving checkpoint key in " + name)

	var static_checkpoint: Checkpoint = CHECKPOINT_SCENE.instantiate()
	static_checkpoint.position = Vector3(18, 5, -12)
	world.add_child(static_checkpoint)
	CheckpointManager.on_checkpoint_activated(static_checkpoint)
	enemy.health.current_health = 0
	enemy.health.died.emit()
	enemy._lifecycle._finish_death()
	await get_tree().process_frame
	assert(not is_instance_valid(enemy), "Defeated procedural enemy was not freed in " + name)
	var static_snapshot: SaveData = SaveManager._build_save_data(MANUAL_SLOT, false)
	static_snapshot.world.entity_states[coin_id] = { &"collected": true }
	assert(static_snapshot.world.entity_states[enemy_id][&"killed"], "Freed enemy lost its saved state in " + name)
	assert(GameLoadManager.apply_save_data(static_snapshot), "Static checkpoint restore failed in " + name)
	assert(player.global_position.is_equal_approx(static_checkpoint.global_position), "Static checkpoint moved with route in " + name)
	assert(ChunkManager.get_chunk_by_key(1).global_transform.is_equal_approx(survivor_transform), "Static checkpoint load moved route in " + name)

	first_survivor = ChunkManager.get_chunk_by_key(1)
	coin = first_survivor.get_node("GrassPlatform17/GoldCoin")
	enemy = ChunkManager.get_chunk_by_key(2).get_node("Barbarian")
	assert(coin.persistent_state.entity_id == coin_id and coin.collected, "Reload missed collected procedural coin in " + name)
	assert(enemy.persistent_state.entity_id == enemy_id and enemy.health.current_health == 0, "Reload missed killed procedural enemy in " + name)
	await get_tree().process_frame
	assert(retired_planner.get_ref() == null, "Reload leaked retired enemy planner in " + name)
	chunk_checkpoint = first_survivor.get_node("GrassPlatform19/Checkpoint")
	CheckpointManager.on_checkpoint_activated(chunk_checkpoint)
	chunk_checkpoint.save_checkpoint_to_disk = false
	var chunk_snapshot: SaveData = SaveManager._build_save_data(MANUAL_SLOT, false)
	assert(CheckpointManager.has_active_checkpoint(), "Runtime-only checkpoint was deactivated in " + name)
	assert(not chunk_snapshot.checkpoint.has_checkpoint_position, "Runtime-only checkpoint was serialized in " + name)
	chunk_checkpoint.save_checkpoint_to_disk = true
	chunk_snapshot = SaveManager._build_save_data(MANUAL_SLOT, false)
	assert(chunk_snapshot.checkpoint.checkpoint_chunk_key == 1, "Snapshot missed stable checkpoint key in " + name)
	assert(ResourceSaver.save(chunk_snapshot, SaveManager._slot_path(MANUAL_SLOT)) == OK, "Could not save recycled route in " + name)
	assert(SaveManager.load_from_slot(MANUAL_SLOT), "Could not reload recycled route in " + name)
	assert(ChunkManager.get_chunk_by_key(1).global_transform.is_equal_approx(survivor_transform), "Reload moved first survivor in " + name)
	assert(ChunkManager.get_chunk_by_key(2).global_transform.is_equal_approx(next_transform), "Reload moved following chunk in " + name)
	assert(player.global_transform.is_equal_approx(checkpoint_transform), "Reload moved chunk checkpoint in " + name)
	ChunkManager.recycle_oldest_chunk()
	assert(not CheckpointManager.has_active_checkpoint(), "Recycled checkpoint remained active in " + name)


func _test_nested_placements(world: Node) -> void:
	var placement_id: StringName = AuthoredEntityId.generate()
	var authored_root: Node3D = Node3D.new()
	var outer: Node3D = _add_scoped_instance(authored_root)
	var first: Collectible = _add_nested_coin(outer, placement_id)
	var second: Collectible = _add_nested_coin(outer, placement_id)
	world.add_child(authored_root)
	var first_id: StringName = first.persistent_state.entity_id
	assert(String(first_id).get_slice_count("/") == 3, "Nested authored identity missed a scope in " + name)
	assert(first_id != second.persistent_state.entity_id, "Nested authored copies share an identity in " + name)

	var snapshot: WorldSaveData = WorldSaveData.new()
	snapshot.entity_states[first_id] = { &"collected": true }
	WorldSaveController.apply_save_data(snapshot)
	assert(first.collected and not second.collected, "Nested authored copies shared saved state in " + name)
	authored_root.queue_free()
	WorldSaveController.initialize_new_save_data()

	var chunk: Node3D = Node3D.new()
	outer = _add_scoped_instance(chunk)
	first = _add_nested_coin(outer, placement_id)
	second = _add_nested_coin(outer, placement_id)
	assert(WorldInstance.assign_placement_ids(chunk, ProceduralId.instance_id(12, 0)), "Nested procedural copies failed validation in " + name)
	var first_state: PersistentState = first.get_node(^"PersistentState")
	var second_state: PersistentState = second.get_node(^"PersistentState")
	assert(first_state.entity_id != second_state.entity_id, "Nested procedural copies share an identity in " + name)
	chunk.free()


func _add_nested_coin(scene_root: Node3D, placement_id: StringName) -> Collectible:
	var instance_root: Node3D = _add_scoped_instance(scene_root)
	var coin: Collectible = COIN_SCENE.instantiate()
	coin.placement_id = placement_id
	instance_root.add_child(coin)
	coin.owner = instance_root
	return coin


func _add_scoped_instance(scene_root: Node3D) -> Node3D:
	var instance_root: Node3D = Node3D.new()
	scene_root.add_child(instance_root)
	instance_root.owner = scene_root
	var scope: EntityPlacementScope = EntityPlacementScope.new()
	scope.scope_id = AuthoredEntityId.generate()
	instance_root.add_child(scope)
	scope.owner = scene_root
	return instance_root


func _test_generic_world_state(world: Node) -> void:
	var template: Node3D = Node3D.new()
	var state: PersistentState = PersistentState.new()
	state.name = &"PersistentState"
	state.placement_id = AuthoredEntityId.generate()
	state.defaults = { &"opened": false, &"target": &"" }
	template.add_child(state)
	state.owner = template
	var packed: PackedScene = PackedScene.new()
	assert(packed.pack(template) == OK, "Could not pack generic world object in " + name)
	template.free()

	var instance_id: StringName = &"test_instance"
	var instance: Node = WorldInstance.instantiate(packed, instance_id)
	world.add_child(instance)
	state = instance.get_node(^"PersistentState")
	var applied: Array[Dictionary] = []
	state.bind(
		func(record: Dictionary) -> void:
			applied.append(record),
	)
	state.set_value(&"opened", true)
	var entity_id: StringName = state.entity_id
	instance.free()
	var snapshot: SaveData = SaveManager._build_save_data(MANUAL_SLOT, false)
	assert(snapshot.world.entity_states[entity_id] == { &"opened": true }, "Unloaded record lost its change or stored defaults in " + name)

	instance = WorldInstance.instantiate(packed, instance_id)
	world.add_child(instance)
	state = instance.get_node(^"PersistentState")
	state.bind(
		func(record: Dictionary) -> void:
			applied.append(record),
	)
	assert(applied.size() == 1 and applied[0][&"opened"] and applied[0][&"target"] == &"", "Generic record did not restore in " + name)
	state.set_value(&"opened", false)
	assert(WorldSaveController.get_entity_state(entity_id).is_empty(), "Default record remained in " + name)
	instance.free()


func _test_world_states(world: Node) -> void:
	var coin: Collectible = COIN_SCENE.instantiate()
	coin.placement_id = AuthoredEntityId.generate()
	world.add_child(coin, true)
	var second_coin: Collectible = COIN_SCENE.instantiate()
	second_coin.placement_id = AuthoredEntityId.generate()
	world.add_child(second_coin, true)
	var mage: HumanoidEnemy = HUMANOID_SCENE.instantiate()
	mage.definition = MAGE_DEFINITION
	mage.placement_id = AuthoredEntityId.generate()
	world.add_child(mage, true)
	var projectile: ProjectileAttackComponent = mage.projectile_attack_component
	assert(projectile and projectile.projectile_attack, "Projectile configuration missing in " + name)
	assert(projectile.projectile_attack != MAGE_DEFINITION.projectile_attack, "Projectile stats shared with definition in " + name)
	var coin_id: StringName = coin.persistent_state.entity_id
	var enemy_id: StringName = mage.persistent_state.entity_id
	assert(coin_id != second_coin.persistent_state.entity_id, "Two placements of one collectible shared an ID in " + name)

	var alive: SaveData = SaveManager._build_save_data(MANUAL_SLOT, false)
	var consumed: SaveData = SaveManager._build_save_data(MANUAL_SLOT, false)
	consumed.world.entity_states[coin_id] = { &"collected": true }
	consumed.world.entity_states[enemy_id] = { &"killed": true }
	var edited_parent: Node3D = Node3D.new()
	world.add_child(edited_parent)
	edited_parent.owner = world
	coin.reparent(edited_parent)
	coin.name = &"RenamedPickup"
	coin.owner = world
	var packed: PackedScene = PackedScene.new()
	assert(packed.pack(world) == OK, "Could not pack renamed placement in " + name)
	var reopened: Node = packed.instantiate()
	var renamed_coin: Collectible = reopened.get_node(world.get_path_to(coin))
	assert(renamed_coin.placement_id == coin_id, "Scene edit changed persistent placement ID in " + name)
	assert(coin.persistent_state.entity_id == coin_id, "Reparenting changed live placement ID in " + name)
	reopened.free()
	mage.health.current_health = 0
	mage.health.died.emit()
	assert(WorldSaveController.get_entity_state(enemy_id).get(&"killed", false), "Death was missing during its animation in " + name)
	assert(GameLoadManager.apply_save_data(alive), "Alive snapshot failed during death animation in " + name)
	assert(mage.visible and mage.health.current_health == mage.health.max_health, "Interrupted death did not revive enemy in " + name)
	assert(GameLoadManager.apply_save_data(consumed), "Consumed snapshot failed in " + name)
	await get_tree().process_frame
	assert(coin.collected and not coin.visible, "Collected coin was visible in " + name)
	assert(not second_coin.collected, "Loading collected state affected another placement in " + name)
	assert(not coin.monitoring and mage.collision_shape.disabled and not mage.hurtbox.monitoring, "Consumed entities could still collide in " + name)
	assert(not mage.visible and mage.health.current_health == 0 and not mage.is_physics_processing(), "Killed enemy remained active in " + name)
	assert(GameLoadManager.apply_save_data(alive), "Alive snapshot failed in " + name)
	await get_tree().process_frame
	assert(not coin.collected and coin.visible, "Loading missed uncollected coin in " + name)
	assert(
		mage.visible and mage.health.current_health == mage.health.max_health and mage.is_physics_processing(),
		"Loading missed alive enemy in " + name,
	)
	assert(coin.monitoring and not mage.collision_shape.disabled and mage.hurtbox.monitoring, "Restored entities cannot interact in " + name)
	assert(GameLoadManager.apply_save_data(consumed), "Second consumed snapshot failed in " + name)
	WorldSaveController.initialize_new_save_data()
	assert(not coin.collected and coin.visible and mage.visible, "Reset missed consumed entities in " + name)
	edited_parent.queue_free()
	second_coin.queue_free()
	mage.queue_free()
	await get_tree().process_frame


func _test_previous_entity_keys_reset() -> void:
	var legacy: SaveData = SaveData.new()
	legacy.world.collected_collectible_ids[&"tutorial_gold_0"] = true
	legacy.world.killed_enemy_ids[&"tutorial_enemy_0"] = true
	assert(SaveManager._migrate(legacy), "Legacy entity keys prevented save migration in " + name)
	assert(legacy.world.entity_states.is_empty(), "Previous entity keys survived upgrade in " + name)


func _test_breakable_prop_states(player: PlayerEntity) -> void:
	if ApplicationStateManager.is_in_overlay_menu():
		ApplicationStateManager.request_close_menu()
	if ApplicationStateManager.is_paused():
		ApplicationStateManager.request_resume()
	var intact: SaveData = SaveManager._build_save_data(MANUAL_SLOT, false)
	intact.checkpoint.has_checkpoint_position = false
	intact.chunks.has_first_chunk_transform = false
	intact.chunks.active_chunk_keys = [0, 1]
	intact.chunks.next_chunk_key = 2
	intact.chunks.scored_chunk_keys = { }
	intact.chunks.chunk_key_to_scene_uid = {
		0: "uid://dokj03gad5hdg", # 07_dungeon.tscn
		1: "uid://dokj03gad5hdg", # 07_dungeon.tscn
	}
	assert(GameLoadManager.apply_save_data(intact), "Could not restore two dungeons in " + name)
	var first_dungeon: LevelChunk = ChunkManager.get_chunk_by_key(0)
	var barrels: Node3D = first_dungeon.get_node(^"Props/Barrels")
	assert(barrels.get_child_count() == 5, "Dungeon barrel placements changed in " + name)
	for child: Node in barrels.get_children():
		assert(child is BreakableProp, "Dungeon barrel is not breakable in " + name)
		var barrel: BreakableProp = child
		assert(barrel.health.max_health == 1 and not barrel.freeze, "Dungeon barrel is not a one-hit rigid body in " + name)
		assert(barrel.break_effect != null, "Dungeon barrel is missing its break effect in " + name)
	var first: BreakableProp = first_dungeon.get_node(^"Props/Barrels/Barrel_02")
	var second: BreakableProp = ChunkManager.get_chunk_by_key(1).get_node(^"Props/Barrels/Barrel_02")
	var prop_id: StringName = first.persistent_state.entity_id
	assert(prop_id != &"" and prop_id != second.persistent_state.entity_id, "Repeated dungeons shared barrel identity in " + name)
	var malformed: SaveData = SaveManager._build_save_data(MANUAL_SLOT, false)
	malformed.world.entity_states[prop_id] = { &"broken": 1 }
	assert(not GameLoadManager.apply_save_data(malformed), "Invalid barrel state loaded in " + name)
	assert(ChunkManager.get_chunk_by_key(0) == first_dungeon and not first.is_broken(), "Rejected load changed live barrel in " + name)
	await get_tree().process_frame
	var economy: EconomyController = player.get_node(^"%EconomyController")
	var gold_before: int = economy.gold

	var lethal: Attack = Attack.new()
	lethal.damage = first.health.max_health
	var breaks: Array[bool] = []
	first.broken.connect(
		func() -> void:
			breaks.append(true),
	)
	var noises: Array[Vector3] = []
	var record_noise: Callable = func(position: Vector3) -> void:
		noises.append(position)
	AudioManager.sound_played.connect(record_noise)
	var hurtbox: Hurtbox = first.get_node(^"Hurtbox")
	var hitbox: Hitbox = player.hitbox
	var previous_attack: Attack = hitbox.attack
	hitbox.attack = lethal
	hurtbox.area_entered.emit(hitbox)
	hurtbox.area_entered.emit(hitbox)
	hitbox.attack = previous_attack
	AudioManager.sound_played.disconnect(record_noise)
	assert(breaks.size() == 1 and economy.gold == gold_before + 5, "Lethal hits did not grant five gold exactly once in " + name)
	assert(noises.size() == 1 and noises[0] == first.global_position, "Barrel did not emit one hearing stimulus in " + name)
	assert(first.has_node(^"Fragments"), "Live break did not scatter fragments in " + name)
	assert(not second.is_broken(), "Breaking one barrel affected another dungeon in " + name)
	var broken: SaveData = SaveManager._build_save_data(MANUAL_SLOT, false)
	assert(broken.world.entity_states[prop_id][&"broken"] and broken.player.gold == gold_before + 5, "Snapshot lost broken barrel or gold in " + name)
	assert(ResourceSaver.save(broken, SaveManager._slot_path(MANUAL_SLOT)) == OK, "Could not save barrel and gold in " + name)
	assert(SaveManager.load_from_slot(MANUAL_SLOT), "Broken barrel snapshot did not load in " + name)
	assert(economy.gold == broken.player.gold, "Load granted barrel gold again in " + name)
	first = ChunkManager.get_chunk_by_key(0).get_node(^"Props/Barrels/Barrel_02")
	second = ChunkManager.get_chunk_by_key(1).get_node(^"Props/Barrels/Barrel_02")
	await get_tree().process_frame
	var solid: CollisionShape3D = first.get_node(^"%SolidShape")
	var hurtbox_shape: CollisionShape3D = first.get_node(^"%HurtboxShape")
	assert(first.is_broken() and first.freeze and solid.disabled and hurtbox_shape.disabled, "Restored barrel can still move or collide in " + name)
	assert(not first.has_node(^"Fragments"), "Load replayed break debris in " + name)
	assert(second.health.current_health == 1 and not second.is_broken(), "Reload changed barrel in another dungeon in " + name)

	assert(GameLoadManager.apply_save_data(intact), "Intact snapshot did not load in " + name)
	first = ChunkManager.get_chunk_by_key(0).get_node(^"Props/Barrels/Barrel_02")
	await get_tree().process_frame
	solid = first.get_node(^"%SolidShape")
	assert(not first.is_broken() and not first.freeze and not solid.disabled, "Intact snapshot left barrel broken in " + name)
