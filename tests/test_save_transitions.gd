extends ProjectTest

## Exercises save and load across gameplay and application menus in isolated profile

const PLAYER_SCENE: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
const NEW_GAME_BUTTON: GDScript = preload("uid://b8xklo3ubuprp") # new_game.gd
const UI_SCENE: PackedScene = preload("uid://cwgqh61gpa36j") # ui.tscn
const COIN_SCENE: PackedScene = preload("uid://be65x13d4tlnt") # gold_coin.tscn
const HUMANOID_SCENE: PackedScene = preload("uid://cq301lp0jblvc") # enemy_template.tscn
const MAGE_DEFINITION: HumanoidEnemyDefinition = preload("uid://bs2nf1swis8cm") # skeleton_mage_definition.tres
const CHECKPOINT_SCENE: PackedScene = preload("uid://bhbjsqv8pu1x8") # checkpoint_flag.tscn
const FIREBALL_SCENE: PackedScene = preload("uid://c4jq7s82wru52") # fire_projectile.tscn
const PLAYTHROUGH_ID: int = 200
## Hand-written snapshots use last timed autosave so rotation exercised here keeps earlier numbers
const FIXTURE_AUTO_NUMBER: int = SaveCatalog.AUTO_SLOTS


class ThumbnailCaptureProbe:
	var encode: Callable
	var requests: int = 0


	func request() -> Callable:
		requests += 1
		return encode


var _fixture_slot: int = SaveCatalog.auto_slot_id(PLAYTHROUGH_ID, FIXTURE_AUTO_NUMBER)


func run_tests() -> void:
	MusicController.set_direction_enabled(false)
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
	await _test_main_menu_play()
	await _test_frozen_v5_snapshot(player)
	_test_thumbnail_capture_registration()
	_test_thumbnail_preserves_frame()

	ChunkManager.stage_new_game_seed(4802)
	ApplicationStateManager.set_play_time(99.0)
	assert(SaveManager._reset_playthrough(PLAYTHROUGH_ID), "New game failed in " + name)
	assert(is_zero_approx(ApplicationStateManager.get_play_time()), "New game retained play time in " + name)
	ApplicationStateManager.request_play_from_save()
	_test_play_time_round_trip()
	_test_repeated_chunk_exit(player)
	_test_invalid_loads(player)
	_test_quit_destinations(player)
	await _test_recycled_route(player, world)
	_test_nested_placements(world)
	_test_generic_world_state(world)
	await _test_world_states(world)
	await _test_breakable_prop_states(player)
	await _test_autosave_history(player)

	ApplicationStateManager.main_menu_requested.connect(_on_main_menu_requested, CONNECT_ONE_SHOT)
	assert(SaveManager.delete_playthrough(SaveManager._active_playthrough), "Could not delete active playthrough in " + name)
	assert(ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.MAIN_MENU), "Active deletion did not open main menu in " + name)
	assert(SaveManager._active_playthrough == -1, "Active deletion left playthrough selected in " + name)
	ApplicationStateManager.request_open_menu(ApplicationStateManager.GameState.SETTINGS)
	assert(not SaveManager._can_save(), "Settings over main menu enabled saving in " + name)
	ApplicationStateManager.request_close_menu()
	ChunkManager.clear_level()
	world.queue_free()
	await get_tree().process_frame
	MusicController.set_direction_enabled(true)


func _test_frozen_v5_snapshot(player: PlayerEntity) -> void:
	var slot_index: int = SaveFixtures.V5_SLOT_INDEX
	var path: String = SaveManager._repository.store.slot_path(slot_index)
	assert(DirAccess.copy_absolute(SaveFixtures.V5_SNAPSHOT_PATH, path) == OK, "Could not install frozen v5 fixture in " + name)
	SaveManager._index_slot(slot_index)
	assert(SaveManager.load_playthrough(320), "Frozen v5 playthrough could not be loaded in " + name)
	var player_save: PlayerSaveController = player.get_node(^"%PlayerSaveController")
	assert(player.health.current_health == 73, "Frozen v5 health was not restored in " + name)
	assert(player_save.economy_controller.gold == 120 and player_save.economy_controller.score == 37, "Frozen v5 economy was not restored in " + name)
	var skills: Array[SkillDefinition] = player_save.skills_controller.get_unlocked_skills()
	assert(skills.size() == 1 and skills[0].id == &"dash", "Frozen v5 skills were not restored in " + name)
	assert(player_save.easter_egg_controller.found_easter_eggs.has(EasterEgg.Name.FORTY_TWO), "Frozen v5 easter egg was not restored in " + name)
	var cosmetics: CosmeticsController = player_save.cosmetics_controller
	assert(cosmetics.get_equipped_id(CosmeticAsset.Slot.CHARACTER) == &"character.mage", "Frozen v5 character was not restored in " + name)
	assert(cosmetics.get_equipped_id(CosmeticAsset.Slot.WEAPON) == &"weapon.wood_sword", "Frozen v5 weapon was not restored in " + name)
	assert(cosmetics.get_equipped_id(CosmeticAsset.Slot.OFF_HAND) == &"off_hand.wooden_shield", "Frozen v5 off hand was not restored in " + name)
	assert(ChunkManager.get_procedural_seed() == 9_223_372_036_854_775_807, "Frozen v5 seed was not restored in " + name)
	var chunks: Array[LevelChunk] = ChunkManager.get_active_chunks()
	assert(chunks.size() == 2 and chunks[0].chunk_key == 3 and chunks[1].chunk_key == 4, "Frozen v5 route was not restored in " + name)
	assert(chunks[0].is_scored and not chunks[1].is_scored, "Frozen v5 scored chunks were not restored in " + name)
	assert(chunks[0].global_position == Vector3(12, 4, 21), "Frozen v5 chunk anchor was not restored in " + name)
	var coin_state: PersistentState = WorldSaveController._registered_entities.get(SaveFixtures.V5_COLLECTED_COIN_ID)
	assert(coin_state != null, "Frozen v5 collected coin placement was lost in " + name)
	var coin: Collectible = coin_state.owner
	assert(coin.collected and not coin.visible, "Frozen v5 collected coin was restored as available in " + name)
	assert(CheckpointManager.get_checkpoint_chunk_key() == 3, "Frozen v5 checkpoint was not restored in " + name)
	assert(player.global_position.is_equal_approx(Vector3(24, 9, 148)), "Frozen v5 player did not spawn at its checkpoint in " + name)
	assert(ApplicationStateManager.get_play_time() == 187.25, "Frozen v5 play time was not restored in " + name)
	# Unknown skills are skipped
	var document: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var skill_ids: Array[StringName] = [&"dash", &"unknown_skill_test"]
	document["player"]["unlocked_skill_ids"] = JSON.from_native(skill_ids, false)
	document["player"]["obsolete_test"] = true
	document["chunks"]["selector"].erase("chunk_scene_recency")
	assert(FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(document)), "Could not edit isolated frozen v5 copy in " + name)
	SaveManager._index_slot(slot_index)
	assert(SaveManager.load_from_slot(slot_index), "Compatible fields or unknown skill blocked load in " + name)
	skills = player_save.skills_controller.get_unlocked_skills()
	assert(skills.size() == 1 and skills[0].id == &"dash", "Unknown skill affected valid skill restoration in " + name)
	assert(player.global_position.is_equal_approx(Vector3(24, 9, 148)), "Unknown skill changed checkpoint restoration in " + name)
	var captured: SaveData = SaveManager._capture_autosave(SaveCatalog.RECOVERY_NUMBER).duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
	var captured_document: Dictionary[String, Variant] = SaveSnapshotCodec.encode(captured)
	assert(captured_document["player"]["obsolete_test"] == true, "Autosave capture discarded unknown field in " + name)
	assert(SaveManager.delete_playthrough(320), "Could not retire isolated frozen v5 copy in " + name)
	await get_tree().process_frame


func _test_thumbnail_capture_registration() -> void:
	var default_capture: Callable = SaveManager._capture_thumbnail
	var provider: SaveThumbnailCapture = default_capture.get_object()
	assert(provider != null and provider.get_parent() == SaveManager, "SaveManager did not own its thumbnail provider in " + name)


func _test_thumbnail_preserves_frame() -> void:
	var image: Image = Image.create_empty(200, 100, false, Image.FORMAT_RGB8)
	image.fill(Color.GREEN)
	image.fill_rect(Rect2i(0, 0, 20, 100), Color.RED)
	image.fill_rect(Rect2i(180, 0, 20, 100), Color.BLUE)
	var preview: Image = Image.new()
	assert(preview.load_webp_from_buffer(ViewportThumbnailCapturer.encode_webp(image, Vector2i(80, 80))) == OK, "Preview did not decode in " + name)
	assert(preview.get_size() == Vector2i(80, 40), "Preview changed frame aspect ratio in " + name)
	assert(preview.get_pixel(0, 20).r > 0.8 and preview.get_pixel(79, 20).b > 0.8, "Preview cropped frame edges in " + name)


func _test_main_menu_play() -> void:
	assert(SaveManager.get_latest_slot() == -1, "Main menu fixture started with a save in " + name)
	var ui: UIView = UI_SCENE.instantiate()
	add_child(ui)
	var menus: MenusView = ui.get_node(^"%Menus")
	var main_menu: MenuScreen = menus.get_node(^"%MainMenu")
	var play: UIButton = main_menu.get_node(^"%NewGame")
	var open_save_menu: UIButton = main_menu.get_node(^"%OpenSaveMenu")
	var browser: SaveMenu = menus.get_node(^"%SaveMenu")
	assert(not open_save_menu.visible, "Save menu button was visible without saves in " + name)
	play.pressed.emit()
	var initial_slot: int = SaveManager.get_latest_slot()
	var data: SaveData = SaveManager.get_slot_data(initial_slot)
	assert(data != null and data.playthrough_id >= SaveCatalog.FIRST_PLAYTHROUGH_ID, "Main menu did not create a stable first save in " + name)
	assert(data.auto_save_number == SaveCatalog.RECOVERY_NUMBER, "Initial save was outside recovery history in " + name)
	assert(not SaveManager.has_save(data.playthrough_id), "New game created a detached save in " + name)
	ApplicationStateManager.request_main_menu()
	play.pressed.emit()
	assert(ApplicationStateManager.has_active_run(), "Main menu could not load the latest save in " + name)
	assert(SaveManager._active_playthrough == data.playthrough_id, "Main menu created a new run instead of resuming in " + name)
	ApplicationStateManager.request_main_menu()
	open_save_menu.pressed.emit()
	var row: SaveFileItem = browser._rows[data.playthrough_id]
	var popups: PopupsManager = ui.get_node(^"%Popups")
	_test_rename_from_browser(row, popups, data.playthrough_id)
	row._delete_button.grab_focus()
	row._delete_button.pressed.emit()
	var confirm: Button = popups.confirmation_popup.get_node(^"%YesButton")
	assert(confirm.is_visible_in_tree(), "Save deletion did not open confirmation in " + name)
	confirm.pressed.emit()
	assert(SaveManager.get_latest_slot() == -1 and browser._rows.is_empty(), "Last save stayed in the browser in " + name)
	await get_tree().process_frame
	assert(browser._new_playthrough.has_focus(), "New Game did not receive focus after deleting the last save in " + name)
	assert(
		browser._new_playthrough.focus_neighbor_top.is_empty() and browser._new_playthrough.focus_neighbor_bottom.is_empty(),
		"New Game retained focus links to the deleted save in " + name,
	)
	ApplicationStateManager.request_close_menu()
	assert(not open_save_menu.visible, "Deleting the last save kept the save menu button visible in " + name)
	play.pressed.emit()
	assert(ApplicationStateManager.has_active_run() and SaveManager.get_latest_slot() >= 0, "New Game could not recreate a save in " + name)
	assert(open_save_menu.visible, "Recreated save left the save menu button hidden in " + name)
	await _test_saves_deleted_outside_game(browser, popups, play, open_save_menu)
	var active_playthrough: int = SaveManager._active_playthrough
	ApplicationStateManager.request_pause()
	ApplicationStateManager.request_open_menu(ApplicationStateManager.GameState.SAVE_MENU)
	browser._rows[active_playthrough]._delete_button.pressed.emit()
	assert(confirm.is_visible_in_tree(), "Active playthrough deletion did not open confirmation in " + name)
	confirm.pressed.emit()
	assert(ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.MAIN_MENU), "Retired run remained playable in " + name)
	assert(SaveManager.get_latest_slot(active_playthrough) < 0, "Retiring active run left recovery history in " + name)
	ui.queue_free()
	await get_tree().process_frame


func _test_saves_deleted_outside_game(browser: SaveMenu, popups: PopupsManager, play: UIButton, open_save_menu: UIButton) -> void:
	var directory: String = SaveManager.get_save_directory()
	var removed_playthrough: int = SaveManager._active_playthrough
	ApplicationStateManager.request_main_menu()
	open_save_menu.pressed.emit()
	assert(browser._rows.has(removed_playthrough), "Save browser missed save before external deletion in " + name)
	browser._rows[removed_playthrough]._delete_button.grab_focus()
	browser._rows[removed_playthrough]._delete_button.pressed.emit()
	var cancel: Button = popups.confirmation_popup.get_node(^"%NoButton")
	assert(cancel.has_focus(), "Deletion confirmation did not take focus before external deletion in " + name)
	for filename: String in DirAccess.get_files_at(directory):
		assert(DirAccess.remove_absolute(directory.path_join(filename)) == OK, "Could not delete save file %s in %s" % [filename, name])
	assert(DirAccess.remove_absolute(directory) == OK, "Could not delete save directory in " + name)
	get_window().focus_entered.emit()
	assert(browser._rows.is_empty(), "Externally deleted save stayed in the browser in " + name)
	await get_tree().process_frame
	cancel.pressed.emit()
	await get_tree().process_frame
	assert(browser._new_playthrough.has_focus(), "New Game did not receive focus after external deletion in " + name)
	ApplicationStateManager.request_close_menu()
	assert(not open_save_menu.visible, "External deletion kept the save menu button visible in " + name)
	play.pressed.emit()
	assert(ApplicationStateManager.has_active_run(), "Play did not start a new game after external deletion in " + name)
	assert(SaveManager.get_slot_data(SaveManager.get_latest_slot()) != null, "New game was not saved after external deletion in " + name)
	assert(SaveManager._active_playthrough != removed_playthrough, "Play resumed externally deleted playthrough in " + name)

	ApplicationStateManager.request_main_menu()
	open_save_menu.grab_focus()
	for filename: String in DirAccess.get_files_at(directory):
		assert(DirAccess.remove_absolute(directory.path_join(filename)) == OK, "Could not delete save file %s in %s" % [filename, name])
	get_window().focus_entered.emit()
	assert(not open_save_menu.visible and play.has_focus(), "Hidden save menu button did not pass focus to Play in " + name)
	play.pressed.emit()
	assert(ApplicationStateManager.has_active_run(), "Play did not start a new game after repeated external deletion in " + name)


func _test_rename_from_browser(row: SaveFileItem, popups: PopupsManager, playthrough_id: int) -> void:
	var slot_index: int = SaveManager.get_latest_slot(playthrough_id)
	var before: SaveData = SaveManager.get_slot_data(slot_index)
	var rename_button: UIButton = row.get_node(^"%RenameButton")
	var popup: SaveNamePopup = popups.get_node(^"%SaveNamePopup")
	var name_input: LineEdit = popup.get_node(^"%NameInput")
	var confirm: Button = popup.get_node(^"%ConfirmButton")
	rename_button.pressed.emit()
	assert(popup.is_visible_in_tree() and name_input.text == before.display_name, "Save browser did not open current playthrough name in " + name)
	name_input.text = "São"
	confirm.pressed.emit()
	var renamed_save: SaveData = SaveManager.get_slot_data(slot_index)
	assert(renamed_save.display_name == "São" and row._save_name_label.text == "São", "Rename did not update snapshot and save browser in " + name)
	assert(
		renamed_save.save_timestamp == before.save_timestamp and renamed_save.save_modified_at_usec == before.save_modified_at_usec,
		"Rename changed gameplay recency in " + name,
	)
	assert(not popup.is_visible_in_tree(), "Save name popup stayed open after rename in " + name)


func _test_play_time_round_trip() -> void:
	var elapsed: float = 187.25
	ApplicationStateManager.set_play_time(elapsed)
	SaveManager.save_for_quit()
	var recovery_slot: int = SaveCatalog.auto_slot_id(PLAYTHROUGH_ID, SaveCatalog.RECOVERY_NUMBER)
	assert(SaveManager.get_slot_data(recovery_slot).play_time_seconds == elapsed, "Saved play time changed in " + name)
	ApplicationStateManager.set_play_time(0.0)
	assert(SaveManager.load_playthrough(PLAYTHROUGH_ID), "Play time load failed in " + name)
	assert(ApplicationStateManager.get_play_time() == elapsed, "Load did not restore play time in " + name)


func _test_repeated_chunk_exit(player: PlayerEntity) -> void:
	var chunk: LevelChunk = ChunkManager.get_active_chunks()[0]
	var economy: EconomyController = player.get_node(^"%EconomyController")
	var starting_score: int = economy.score
	var status: StatusEffect = StatusEffect.new()
	status.id = &"test_temporary"
	player.status_manager.apply_status(StatusSpec.new(status))
	chunk.exit_trigger.body_entered.emit(player)
	var completion_score: int = economy.score
	assert(
		chunk.is_scored and completion_score == starting_score + chunk.completion_score,
		"First chunk exit did not award authored score in " + name,
	)
	assert(player.status_manager.get_active_statuses().is_empty(), "First chunk exit retained temporary status in " + name)

	player.status_manager.apply_status(StatusSpec.new(status))
	chunk.exit_trigger.body_entered.emit(player)
	assert(player.status_manager.get_active_statuses().is_empty(), "Repeated chunk exit retained temporary status in " + name)
	assert(economy.score == completion_score, "Repeated chunk exit awarded score again in " + name)
	_test_combat_windows_survive_chunk_exit(player, chunk, status)


## Power-ups end with their level, protection already running must not
func _test_combat_windows_survive_chunk_exit(player: PlayerEntity, chunk: LevelChunk, power_up: StatusEffect) -> void:
	var respawn_controller: PlayerRespawnController = player.get_node(^"%RespawnController")
	var windows: Array[StatusEffect] = [player.health.hit_recovery_status, respawn_controller.respawn_grace_status, PlayerDashSkill.EVASION_STATUS]
	for window: StatusEffect in windows:
		player.status_manager.apply_status(StatusSpec.new(window))
		player.status_manager.apply_status(StatusSpec.new(power_up))
		chunk.exit_trigger.body_entered.emit(player)
		assert(player.status_manager.has_active_effect(window.id), "Chunk exit ended " + window.id + " in " + name)
		assert(not player.status_manager.has_active_effect(power_up.id), "Power-up survived chunk exit beside " + window.id + " in " + name)
		player.status_manager.clear_temporary_statuses()
		assert(player.status_manager.get_active_statuses().is_empty(), "Full clear retained " + window.id + " in " + name)


func _test_invalid_loads(player: PlayerEntity) -> void:
	var economy: EconomyController = player.get_node(^"%EconomyController")
	var snapshot: SaveData = SaveManager._build_save_data(FIXTURE_AUTO_NUMBER)
	var live_chunk: LevelChunk = ChunkManager.get_active_chunks()[0]
	var live_transform: Transform3D = player.global_transform
	snapshot.player.gold = 200
	snapshot.world.entity_states[&"rejected_load"] = { &"collected": true }
	var original_turn_counter: int = snapshot.chunks.selector.chunks_since_turn
	snapshot.chunks.selector.chunks_since_turn = -1
	_assert_rejected(snapshot)
	snapshot.chunks.selector.chunks_since_turn = original_turn_counter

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
	snapshot.checkpoint.checkpoint_chunk_key = CheckpointSaveData.WORLD_CHECKPOINT_KEY - 1
	_assert_rejected(snapshot)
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
	economy.gold = 42
	SaveManager.save_for_quit()
	var recovery_slot: int = SaveCatalog.auto_slot_id(PLAYTHROUGH_ID, SaveCatalog.RECOVERY_NUMBER)
	assert(SaveManager.get_slot_data(recovery_slot).player.gold == 42, "Failed load changed the recovery destination in " + name)

	var backup: SaveData = SaveManager.get_slot_data(recovery_slot)
	snapshot.save_timestamp += 10
	snapshot.save_modified_at_usec = backup.save_modified_at_usec + 1
	assert(SaveSnapshotCodec.write(SaveManager._repository.store.slot_path(_fixture_slot), snapshot) == OK, "Could not write menu fixture in " + name)
	backup.auto_save_number = FIXTURE_AUTO_NUMBER
	backup.player.gold = 41
	var backup_path: String = SaveManager._repository.store.backup_path(_fixture_slot)
	assert(SaveSnapshotCodec.write(backup_path, backup) == OK, "Could not write backup fixture in " + name)
	SaveManager._index_slot(_fixture_slot)
	ApplicationStateManager.request_main_menu()
	var button: UIButton = NEW_GAME_BUTTON.new()
	button._button_pressed()
	assert(ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PLAYING), "Continue rejected a valid backup in " + name)
	assert(economy.gold == 41, "Continue skipped the same-slot backup in " + name)

	assert(SaveSnapshotCodec.write(backup_path, snapshot) == OK, "Could not invalidate backup fixture in " + name)
	ApplicationStateManager.request_main_menu()
	button._button_pressed()
	button.free()
	assert(ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PLAYING), "Continue rejected playthrough history in " + name)
	assert(economy.gold == 42, "Continue missed a recovery point from the same playthrough in " + name)
	ApplicationStateManager.request_main_menu()
	SaveManager._repository._catalog.erase_slot(_fixture_slot)


func _assert_rejected(snapshot: SaveData) -> void:
	assert(
		SaveSnapshotCodec.write(SaveManager._repository.store.slot_path(_fixture_slot), snapshot) == OK,
		"Could not write invalid snapshot in " + name,
	)
	assert(not SaveManager.load_from_slot(_fixture_slot), "Invalid snapshot loaded in " + name)
	assert(not SaveManager.is_save_blocked(), "Failed load left saving blocked in " + name)


func _test_quit_destinations(player: PlayerEntity) -> void:
	var economy: EconomyController = player.get_node(^"%EconomyController")
	assert(SaveManager._reset_playthrough(PLAYTHROUGH_ID), "Could not restart gameplay in " + name)
	ApplicationStateManager.request_play_from_save()
	economy.gold = 10
	var timed_slot: int = SaveCatalog.auto_slot_id(PLAYTHROUGH_ID, SaveManager._get_next_auto_number())
	var recovery_slot: int = SaveCatalog.auto_slot_id(PLAYTHROUGH_ID, SaveCatalog.RECOVERY_NUMBER)
	SaveManager._autosave._on_timeout()
	var write: Thread = SaveManager._writer._thread
	SaveManager.get_slot_data(timed_slot)
	assert(write != null and SaveManager._writer._thread == write, "Slot inspection drained pending autosave in " + name)
	SaveManager._finish_pending_write()
	var snapshot: SaveData = SaveManager.get_slot_data(timed_slot)
	assert(snapshot.playthrough_id == PLAYTHROUGH_ID and snapshot.player.gold == 10, "Autosave lost playthrough in " + name)
	snapshot.checkpoint.has_checkpoint_position = true
	snapshot.checkpoint.checkpoint_chunk_key = snapshot.chunks.active_chunk_keys[0]
	snapshot.checkpoint.checkpoint_local_transform.origin = Vector3(0, 5, 0)
	assert(
		SaveSnapshotCodec.write(SaveManager._repository.store.slot_path(timed_slot), snapshot) == OK,
		"Could not add checkpoint fixture in " + name,
	)

	PauseManager.request_pause(PauseManager.Source.QUIT, self)
	assert(not SaveManager._writer.is_busy() and not SaveManager._autosave._recovery_pending, "Pausing tree for quit started recovery in " + name)
	PauseManager.release_pause(PauseManager.Source.QUIT, self)
	var capture: ThumbnailCaptureProbe = ThumbnailCaptureProbe.new()
	var image: Image = _make_preview_image(Color.CORNFLOWER_BLUE)
	var preview: PackedByteArray = ViewportThumbnailCapturer.encode_webp(image, image.get_size())
	var previous_capture: Callable = SaveManager._capture_thumbnail
	capture.encode = _encode_preview_on_worker.bind(image)
	SaveManager.configure_thumbnail_capture(capture.request)
	ApplicationStateManager.state_changed.connect(
		func(state: ApplicationStateManager.GameState, _previous: ApplicationStateManager.GameState) -> void:
			assert(state == ApplicationStateManager.GameState.PAUSED and capture.requests == 1, "Pause menu was notified before capture in " + name),
		CONNECT_ONE_SHOT,
	)
	ApplicationStateManager.request_pause()
	SaveManager._finish_pending_write()
	assert(SaveManager.get_slot_data(recovery_slot).player.gold == 10, "Pause missed recovery slot in " + name)
	assert(SaveManager.get_slot_data(recovery_slot).thumbnail_webp == preview, "Pause missed completed thumbnail in " + name)
	var backup_path: String = SaveManager._repository.store.backup_path(recovery_slot)
	var backup_hash: String = FileAccess.get_sha256(backup_path)
	var primary_hash: String = FileAccess.get_sha256(SaveManager._repository.store.slot_path(recovery_slot))
	SaveManager.save_for_quit()
	SaveManager.configure_thumbnail_capture(previous_capture)
	assert(FileAccess.get_sha256(backup_path) == backup_hash, "Unchanged quit rotated recovery backup in " + name)
	assert(
		FileAccess.get_sha256(SaveManager._repository.store.slot_path(recovery_slot)) == primary_hash,
		"Unchanged quit rewrote recovery in " + name,
	)
	assert(SaveManager.get_slot_data(recovery_slot).thumbnail_webp == preview, "Unchanged quit lost committed preview in " + name)
	assert(capture.requests == 1, "Quit requested a new screenshot in " + name)
	ApplicationStateManager.request_open_menu(ApplicationStateManager.GameState.SAVE_MENU)
	CheckpointManager.checkpoint_loaded.connect(_on_checkpoint_loaded, CONNECT_ONE_SHOT)
	assert(SaveManager.load_from_slot(timed_slot), "Autosave could not resume in " + name)
	assert(SaveManager.get_latest_slot() == recovery_slot, "Loading an older snapshot changed latest save in " + name)
	assert(player.global_transform.is_equal_approx(CheckpointManager.get_respawn_transform()), "Player missed restored checkpoint in " + name)
	assert(CheckpointManager.get_checkpoint_chunk_key() == snapshot.chunks.active_chunk_keys[0], "First chunk checkpoint rejected in " + name)
	ApplicationStateManager.request_play_from_save()
	ApplicationStateManager.request_pause()

	economy.gold = 20
	SaveManager._autosave._timed_pending = true
	SaveManager._autosave._recovery_pending = true
	SaveManager.save_for_quit()
	assert(SaveManager.get_slot_data(recovery_slot).player.gold == 20, "Quit from Pause missed recovery slot in " + name)
	assert(not SaveManager._autosave._timed_pending and not SaveManager._autosave._recovery_pending, "Quit left deferred saves armed in " + name)
	ApplicationStateManager.request_open_menu(ApplicationStateManager.GameState.SETTINGS)
	economy.gold = 30
	SaveManager.save_for_quit()
	assert(SaveManager.get_slot_data(recovery_slot).player.gold == 30, "Quit from Settings missed recovery slot in " + name)
	assert(SaveManager.get_slot_data(timed_slot).player.gold == 10, "Quit overwrote rotating autosave in " + name)
	assert(not SaveManager.has_save(PLAYTHROUGH_ID), "Quit created a detached save in " + name)

	economy.gold = 40
	SaveManager.request_save_block(SaveManager.BlockSource.RESPAWNING)
	SaveManager.save_for_quit()
	SaveManager.release_save_block(SaveManager.BlockSource.RESPAWNING)
	assert(SaveManager.get_slot_data(recovery_slot).player.gold == 30, "Quit saved an incomplete respawn in " + name)

	snapshot.auto_save_number = FIXTURE_AUTO_NUMBER
	snapshot.checkpoint.checkpoint_chunk_key = CheckpointSaveData.WORLD_CHECKPOINT_KEY
	var world_position: Vector3 = Vector3(18, 5, -12)
	snapshot.checkpoint.checkpoint_local_transform.origin = world_position
	var world_checkpoint_path: String = SaveManager._repository.store.slot_path(_fixture_slot)
	assert(SaveSnapshotCodec.write(world_checkpoint_path, snapshot) == OK, "Could not write world checkpoint fixture in " + name)
	assert(SaveManager.load_from_slot(_fixture_slot), "World checkpoint snapshot could not resume in " + name)
	assert(CheckpointManager.has_active_checkpoint() and player.global_position == world_position, "World checkpoint was not restored in " + name)


func _on_checkpoint_loaded(_position: Vector3) -> void:
	assert(SaveManager.is_save_blocked(), "Saving was enabled during checkpoint restore in " + name)
	assert(not SaveManager._can_save(), "Saving was enabled during load in " + name)


func _test_autosave_history(player: PlayerEntity) -> void:
	ApplicationStateManager.request_main_menu()
	assert(SaveManager.start_new_playthrough(), "Could not create a separate playthrough in " + name)
	var playthrough_id: int = SaveManager.get_slot_data(SaveManager.get_latest_slot()).playthrough_id
	var recovery_slot: int = SaveCatalog.auto_slot_id(playthrough_id, SaveCatalog.RECOVERY_NUMBER)
	var economy: EconomyController = player.get_node(^"%EconomyController")
	var initial_history: Array[SaveCatalog.SaveEntry] = SaveManager.get_autosaves(playthrough_id)
	assert(initial_history.size() == 1 and initial_history[0].slot_index == recovery_slot, "New playthrough inherited history in " + name)
	assert(SaveManager._autosave._timer.wait_time == 300.0, "Timed autosave interval is not five minutes in " + name)
	assert(SaveManager.rename_playthrough(playthrough_id, "History"), "Could not name the autosave fixture in " + name)

	for number: int in range(1, SaveCatalog.AUTO_SLOTS + 1):
		economy.gold = number
		SaveManager._autosave._on_timeout()
		economy.gold = 100
		SaveManager._finish_pending_write()
		var autosave: SaveData = SaveManager.get_slot_data(SaveCatalog.auto_slot_id(playthrough_id, number))
		assert(autosave.player.gold == number, "Background autosave read live state in " + name)

	SaveManager._autosave._timer.start(180.0)
	ApplicationStateManager.request_pause()
	SaveManager._finish_pending_write()
	await get_tree().process_frame
	assert(is_equal_approx(SaveManager._autosave._timer.time_left, 180.0), "Pausing reset or ran the autosave timer in " + name)
	SaveManager._autosave._timer.wait_time = AutosaveScheduler.INTERVAL
	assert(SaveManager.get_slot_data(recovery_slot).player.gold == 100, "Pause did not write recovery in " + name)
	assert(SaveManager.get_autosaves(playthrough_id).size() == 6, "Recovery displaced a timed autosave in " + name)
	assert(not SaveManager.delete_playthrough(recovery_slot), "Recovery could be deleted by snapshot ID in " + name)
	ApplicationStateManager.request_resume()
	assert(SaveManager._autosave._timer.time_left <= 180.0, "Resume restarted the autosave timer in " + name)

	economy.gold = 200
	SaveManager._autosave._on_timeout()
	SaveManager._finish_pending_write()
	var first_timed_slot: int = SaveCatalog.auto_slot_id(playthrough_id, 1)
	assert(SaveManager.get_slot_data(first_timed_slot).player.gold == 200, "Rotation missed oldest timed save in " + name)
	assert(SaveManager.get_slot_data(recovery_slot).player.gold == 100, "Timed rotation overwrote recovery in " + name)
	var capture: ThumbnailCaptureProbe = ThumbnailCaptureProbe.new()
	var previous_capture: Callable = SaveManager._capture_thumbnail
	var image: Image = _make_preview_image(Color.CORNFLOWER_BLUE)
	capture.encode = _encode_preview_on_worker.bind(image)
	SaveManager.configure_thumbnail_capture(capture.request)
	economy.gold = 300
	SaveManager._autosave._on_timeout()
	assert(capture.requests == 1 and SaveManager._writer.is_busy(), "Autosave did not start writing after capture in " + name)
	economy.gold = 400
	SaveManager.save_for_quit()
	var second_timed_slot: int = SaveCatalog.auto_slot_id(playthrough_id, 2)
	assert(SaveManager.get_slot_data(second_timed_slot).display_name == "History", "Timed autosave lost playthrough name in " + name)
	assert(SaveManager.get_slot_data(second_timed_slot).player.gold == 300, "Quit dropped pending timed autosave in " + name)
	assert(not SaveManager.get_slot_data(second_timed_slot).thumbnail_webp.is_empty(), "Quit dropped pending autosave preview in " + name)
	assert(SaveManager.get_slot_data(recovery_slot).player.gold == 400, "Quit did not refresh recovery in " + name)
	assert(capture.requests == 1, "Shutdown requested another screenshot in " + name)
	assert(SaveManager.get_autosaves(playthrough_id).size() == 6, "Repeated saves exceeded history capacity in " + name)
	assert(SaveManager.get_latest_slot(playthrough_id) == recovery_slot, "Playthrough missed the latest recovery in " + name)
	ApplicationStateManager.set_play_time(3723.25)
	economy.score = 9876
	ApplicationStateManager.request_pause()
	assert(capture.requests == 2, "Quit preparation suppressed later thumbnail capture in " + name)
	SaveManager.configure_thumbnail_capture(previous_capture)
	ApplicationStateManager.request_open_menu(ApplicationStateManager.GameState.SAVE_MENU)
	await _test_save_browser(playthrough_id, recovery_slot, player)
	assert(not SaveManager.has_save(playthrough_id), "Saving created a detached snapshot in " + name)
	assert(SaveManager.delete_playthrough(playthrough_id), "Could not delete recovery-only playthrough in " + name)
	assert(SaveManager.get_latest_slot(playthrough_id) == -1, "Deleting playthrough left linked autosaves in " + name)
	assert(SaveManager.get_latest_slot(SaveManager._active_playthrough) >= 0, "Deletion removed another playthrough in " + name)


func _test_save_browser(playthrough_id: int, recovery_slot: int, player: PlayerEntity) -> void:
	var economy: EconomyController = player.get_node(^"%EconomyController")
	SaveManager._finish_pending_write()
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(960, 540)
	viewport.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child(viewport)
	var ui: UIView = UI_SCENE.instantiate()
	viewport.add_child(ui)
	var browser: SaveMenu = ui._menus.get_node(^"%SaveMenu")
	browser._select_playthrough(-1)
	await get_tree().process_frame
	var pane: VBoxContainer = browser.get_node(^"%HistoryPane")
	assert(not pane.is_visible_in_tree(), "Empty history pane stayed visible in " + name)
	var row: SaveFileItem = browser._rows[playthrough_id]
	var scroll: ScrollContainer = browser.get_node(^"%PlaythroughScroll")
	var empty_layout: Rect2 = scroll.get_global_rect()
	assert(absf(empty_layout.get_center().x - viewport.size.x / 2.0) <= 0.5, "Playthroughs were off center in " + name)
	row.focus_load()
	browser._select_playthrough(-1)
	await get_tree().process_frame
	var hover: InputEventMouseMotion = InputEventMouseMotion.new()
	hover.position = row.get_global_rect().position + Vector2(row.size.x / 2.0, 24.0)
	viewport.push_input(hover, true)
	await get_tree().process_frame
	assert(browser._selected_playthrough == playthrough_id, "Hover did not pick playthrough history in " + name)
	assert(pane.is_visible_in_tree(), "Populated history pane was hidden in " + name)
	assert(scroll.get_global_rect().is_equal_approx(empty_layout), "Showing history moved the playthrough list in " + name)
	assert(is_equal_approx(pane.get_global_rect().end.x, viewport.size.x - 15.0), "Autosave pane was away from the right edge in " + name)
	var selection_outline: Panel = row.get_node(^"%SelectionOutline")
	assert(selection_outline.is_visible_in_tree(), "Selected playthrough had no outline in " + name)
	var history_item: AutosaveHistoryItem = browser._history_items[0]
	var timestamp: Label = history_item.get_node(^"%Timestamp")
	var card: StyleBoxFlat = history_item.get_theme_stylebox(&"panel")
	assert(card.border_width_left > 0 and timestamp.get_theme_font_size(&"font_size") == 11, "Autosave card styling was incorrect in " + name)
	var timezone: Dictionary = Time.get_time_zone_from_system()
	var recovery: SaveData = SaveManager.get_slot_data(recovery_slot)
	var local_timestamp: int = recovery.save_timestamp + int(timezone.bias) * 60
	var expected_timestamp: String = Time.get_datetime_string_from_unix_time(local_timestamp, true).replace(" ", "\n")
	assert(history_item.slot_index == recovery_slot and timestamp.text == expected_timestamp, "Recovery did not display full timestamp in " + name)
	assert(history_item.play_button.position.x > timestamp.position.x, "Recovery play button was not beside the details in " + name)
	history_item.play_button.grab_focus()
	assert(selection_outline.is_visible_in_tree(), "Moving to history hid the source save outline in " + name)
	assert(browser._new_playthrough.is_visible_in_tree(), "New Game was hidden during a run in " + name)
	assert(not browser._new_playthrough.disabled, "New Game was disabled during a run in " + name)
	assert(row._score_label.text == "9876", "Playthrough row did not show latest score in " + name)
	assert(row._gold_label.text == "400", "Playthrough row did not show latest gold in " + name)
	assert(row._play_time_label.text == "001:02:03", "Playthrough row did not show latest play time in " + name)
	assert(
		row._save_date_label.text == expected_timestamp.replace("\n", " "),
		"Playthrough and recovery timestamps used different formats in " + name,
	)
	await _test_save_browser_focus_navigation(viewport, browser, row)
	await _test_save_browser_stick(viewport, browser, ui)
	_test_hidden_preview_refresh(browser, row, recovery_slot)

	economy.gold = 450
	SaveManager._autosave._on_gameplay_paused()
	row.get_load_button().pressed.emit()
	assert(economy.gold == 450, "Playthrough row missed pending recovery in " + name)
	assert(browser._rows[playthrough_id] == row and row._gold_label.text == "450", "Recovery replaced or left stale playthrough row in " + name)
	ApplicationStateManager.request_pause()
	ApplicationStateManager.request_open_menu(ApplicationStateManager.GameState.SAVE_MENU)
	SaveManager._finish_pending_write()
	var older_item: AutosaveHistoryItem = browser._history_items[1]
	var older_snapshot: SaveData = SaveManager.get_slot_data(older_item.slot_index)
	older_item.play_button.pressed.emit()
	assert(economy.gold == older_snapshot.player.gold and economy.gold != 450, "History row missed its specific snapshot in " + name)

	_test_older_load_keeps_newest_progress(playthrough_id, economy)
	_test_new_game_from_pause(browser, economy, player.health)
	viewport.queue_free()


func _test_older_load_keeps_newest_progress(playthrough_id: int, economy: EconomyController) -> void:
	const NEWEST_GOLD: int = 455
	economy.gold = NEWEST_GOLD
	ApplicationStateManager.request_pause()
	ApplicationStateManager.request_main_menu()
	var history: Array[SaveCatalog.SaveEntry] = SaveManager.get_autosaves(playthrough_id)
	var recovery: SaveCatalog.SaveEntry = history[0]
	var oldest: SaveCatalog.SaveEntry = history[-1]
	assert(recovery.gold == NEWEST_GOLD and oldest.gold != NEWEST_GOLD, "Newest progress was not in recovery slot in " + name)

	for _attempt: int in 2:
		assert(SaveManager.load_from_slot(oldest.slot_index), "Oldest autosave could not resume in " + name)
		assert(SaveManager.get_slot_data(oldest.slot_index).player.gold == oldest.gold, "Newest progress replaced loaded autosave in " + name)
		assert(_count_autosaves_with_gold(playthrough_id, NEWEST_GOLD) == 2, "Newest progress was not kept once in history in " + name)
		assert(SaveManager.get_latest_slot(playthrough_id) == recovery.slot_index, "Kept progress passed as newer save in " + name)

	ApplicationStateManager.request_play_from_save()
	ApplicationStateManager.request_pause()
	SaveManager._finish_pending_write()
	assert(SaveManager.get_slot_data(recovery.slot_index).player.gold == oldest.gold, "Pause after older load missed recovery slot in " + name)
	assert(_count_autosaves_with_gold(playthrough_id, NEWEST_GOLD) == 1, "Pause after older load deleted newest progress in " + name)
	ApplicationStateManager.request_resume()


func _count_autosaves_with_gold(playthrough_id: int, gold: int) -> int:
	var count: int = 0
	for entry: SaveCatalog.SaveEntry in SaveManager.get_autosaves(playthrough_id):
		if SaveManager.get_slot_data(entry.slot_index).player.gold == gold:
			count += 1
	return count


func _test_hidden_preview_refresh(browser: SaveMenu, row: SaveFileItem, slot_index: int) -> void:
	var original: Texture2D = row._preview.texture
	assert(
		original is ImageTexture and browser._history_items[0]._preview.texture == original,
		"History and playthrough did not share cached preview in " + name,
	)
	browser.hide()
	var replacement: SaveData = SaveManager.get_slot_data(slot_index)
	replacement.thumbnail_webp = _make_preview_image(Color.ORANGE_RED).save_webp_to_buffer()
	assert(SaveManager._repository.store.persist(slot_index, replacement), "Could not replace thumbnail fixture in " + name)
	SaveManager._index_slot(slot_index)
	SaveManager.save_changed.emit(slot_index)
	assert(not browser._previews.has(slot_index), "Hidden browser kept stale thumbnail cache entry in " + name)
	browser.show()
	assert(
		row._preview.texture is ImageTexture and row._preview.texture != original,
		"Reopened browser did not decode replacement preview in " + name,
	)
	assert(
		row._preview.texture.get_image().get_pixel(0, 0).is_equal_approx(Color.ORANGE_RED),
		"Reopened browser displayed different preview in " + name,
	)


func _make_preview_image(color: Color) -> Image:
	var image: Image = Image.create_empty(8, 8, false, Image.FORMAT_RGB8)
	image.fill(color)
	return image


static func _encode_preview_on_worker(image: Image) -> PackedByteArray:
	assert(OS.has_feature("web") or not Thread.is_main_thread(), "Thumbnail encoder ran on main thread in test_save_transitions")
	return ViewportThumbnailCapturer.encode_webp(image, image.get_size())


func _test_save_browser_focus_navigation(viewport: SubViewport, browser: SaveMenu, history_source: SaveFileItem) -> void:
	viewport.size = Vector2i(960, 250)
	var entries: Array[SaveCatalog.SaveEntry] = SaveManager.get_browse_entries()
	assert(entries.size() >= 2, "Expected multiple playthroughs for focus navigation in " + name)
	var first: SaveFileItem = browser._rows[entries[0].playthrough_id]
	var second: SaveFileItem = browser._rows[entries[1].playthrough_id]
	var playthrough_scroll: FocusScrollContainer = browser._playthrough_scroll
	var history_scroll: FocusScrollContainer = browser._history_scroll
	await get_tree().process_frame
	first.focus_load()
	await get_tree().process_frame
	assert(second.get_global_rect().end.y > playthrough_scroll.get_global_rect().end.y, "Playthrough list did not overflow below in " + name)
	await _navigate_and_assert_revealed(viewport, KEY_DOWN, playthrough_scroll, second, second.get_load_button())
	assert(first.get_global_rect().position.y < playthrough_scroll.get_global_rect().position.y, "Playthrough list did not overflow above in " + name)
	await _navigate_and_assert_revealed(viewport, KEY_UP, playthrough_scroll, second, second._rename_button)
	await _navigate_and_assert_revealed(viewport, KEY_LEFT, playthrough_scroll, second, second.get_load_button())
	await _navigate_and_assert_revealed(viewport, KEY_UP, playthrough_scroll, second, second._rename_button)
	await _navigate_and_assert_revealed(viewport, KEY_UP, playthrough_scroll, first, first.get_load_button())
	await _navigate_and_assert_revealed(viewport, KEY_UP, playthrough_scroll, first, first._rename_button)
	await _navigate_and_assert_revealed(viewport, KEY_DOWN, playthrough_scroll, first, first.get_load_button())

	history_source.focus_load()
	await get_tree().process_frame
	await _navigate_and_assert_revealed(viewport, KEY_RIGHT, playthrough_scroll, history_source, history_source._delete_button)
	var items: Array[AutosaveHistoryItem] = browser._history_items
	await _navigate_and_assert_revealed(viewport, KEY_RIGHT, history_scroll, items[0], items[0].play_button)
	assert(items[-1].get_global_rect().end.y > history_scroll.get_global_rect().end.y, "History list did not overflow below in " + name)
	for index: int in range(1, items.size()):
		await _navigate_and_assert_revealed(viewport, KEY_DOWN, history_scroll, items[index], items[index].play_button)
	assert(items[0].get_global_rect().position.y < history_scroll.get_global_rect().position.y, "History list did not overflow above in " + name)
	for index: int in range(items.size() - 2, -1, -1):
		await _navigate_and_assert_revealed(viewport, KEY_UP, history_scroll, items[index], items[index].play_button)
	await _navigate_and_assert_revealed(viewport, KEY_LEFT, playthrough_scroll, history_source, history_source._delete_button)
	await _navigate_and_assert_revealed(viewport, KEY_LEFT, playthrough_scroll, history_source, history_source.get_load_button())


func _navigate_and_assert_revealed(viewport: SubViewport, key: Key, scroll: ScrollContainer, item: Control, button: Button) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = key
	event.pressed = true
	viewport.push_input(event, true)
	event = event.duplicate()
	event.pressed = false
	viewport.push_input(event, true)
	await get_tree().process_frame
	assert(viewport.gui_get_focus_owner() == button, "%s did not focus %s in %s" % [OS.get_keycode_string(key), button.name, name])
	var visible_rect: Rect2 = scroll.get_global_rect()
	var scrollbar: VScrollBar = scroll.get_v_scroll_bar()
	if scrollbar.visible:
		visible_rect.size.x -= scrollbar.size.x
	assert(visible_rect.encloses(item.get_global_rect()), "%s left %s partly hidden in %s" % [OS.get_keycode_string(key), item.name, name])


func _test_save_browser_stick(viewport: SubViewport, browser: SaveMenu, ui: UIView) -> void:
	var list_bar: VScrollBar = browser._playthrough_scroll.get_v_scroll_bar()
	var history_bar: VScrollBar = browser._history_scroll.get_v_scroll_bar()
	var first: AutosaveHistoryItem = browser._history_items[0]
	first.play_button.grab_focus()
	await get_tree().process_frame
	list_bar.value = 0.0
	history_bar.value = 0.0

	assert(get_tree().paused, "Save Browser scroll fixture was not paused in " + name)
	_set_right_stick_y(0.1)
	await get_tree().process_frame
	await get_tree().process_frame
	assert(is_zero_approx(history_bar.value), "Stick drift scrolled Autosave History in " + name)

	var sample_delta: float = 1.0 / 60.0
	_set_right_stick_y(0.6)
	ui._process(sample_delta)
	var half_strength_distance: float = history_bar.value
	history_bar.value = 0.0
	_set_right_stick_y(1.0)
	ui._process(sample_delta)
	_set_right_stick_y(0.0)
	assert(
		half_strength_distance > 0.0 and is_equal_approx(half_strength_distance * 4.0, history_bar.value),
		"Stick response was not quadratic in " + name,
	)
	history_bar.value = 0.0

	_set_right_stick_y(0.35)
	await get_tree().process_frame
	await get_tree().process_frame
	_set_right_stick_y(0.0)
	assert(history_bar.value > 0.0 and is_zero_approx(list_bar.value), "Gentle stick tilt did not scroll only Autosave History in " + name)
	assert(first.play_button.has_focus(), "Right stick moved focus in " + name)

	var wheel: InputEventMouseButton = InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = browser._history_scroll.get_global_rect().get_center()
	var stick_position: float = history_bar.value
	viewport.push_input(wheel, true)
	assert(history_bar.value < stick_position, "Mouse wheel did not take over from the stick in " + name)

	var dpad: InputEventJoypadButton = InputEventJoypadButton.new()
	dpad.button_index = JOY_BUTTON_DPAD_DOWN
	dpad.pressed = true
	viewport.push_input(dpad, true)
	dpad = dpad.duplicate()
	dpad.pressed = false
	viewport.push_input(dpad, true)
	await get_tree().process_frame
	assert(browser._history_items[1].play_button.has_focus(), "D-pad did not take over from the stick in " + name)
	var revealed: float = history_bar.value
	_set_right_stick_y(0.35)
	await get_tree().process_frame
	await get_tree().process_frame
	_set_right_stick_y(0.0)
	assert(history_bar.value > revealed, "Stick did not continue from the D-pad scroll position in " + name)

	viewport.gui_get_focus_owner().release_focus()
	var history_position: float = history_bar.value
	_set_right_stick_y(0.35)
	await get_tree().process_frame
	await get_tree().process_frame
	_set_right_stick_y(0.0)
	assert(
		list_bar.value > 0.0 and is_equal_approx(history_bar.value, history_position),
		"Unfocused scrolling did not default to Playthroughs in " + name,
	)

	browser._new_playthrough.grab_focus()
	await get_tree().process_frame
	list_bar.value = (list_bar.max_value - list_bar.page) / 2.0
	var list_position: float = list_bar.value
	_set_right_stick_y(-0.35)
	await get_tree().process_frame
	await get_tree().process_frame
	_set_right_stick_y(0.0)
	assert(
		list_bar.value < list_position and is_equal_approx(history_bar.value, history_position),
		"Upward tilt missed focused Playthroughs in " + name,
	)
	await _test_save_browser_scroll_modals(browser, ui)


func _test_save_browser_scroll_modals(browser: SaveMenu, ui: UIView) -> void:
	var list_bar: VScrollBar = browser._playthrough_scroll.get_v_scroll_bar()
	var history_bar: VScrollBar = browser._history_scroll.get_v_scroll_bar()
	@warning_ignore("missing_await")
	ui._popups.request_icon_confirmation([])
	assert(ui.has_open_popup(), "Could not open scroll test popup in " + name)
	list_bar.value = 0.0
	history_bar.value = 0.0
	_set_right_stick_y(1.0)
	await get_tree().process_frame
	await get_tree().process_frame
	_set_right_stick_y(0.0)
	assert(is_zero_approx(list_bar.value) and is_zero_approx(history_bar.value), "Stick scrolled behind confirmation in " + name)
	ui.close_open_popup()
	await get_tree().process_frame
	await get_tree().process_frame

	var field: LineEdit = LineEdit.new()
	browser.add_child(field)
	assert(ui.open_text_keyboard(field, field), "Could not open scroll test text keyboard in " + name)
	list_bar.value = 0.0
	_set_right_stick_y(1.0)
	await get_tree().process_frame
	await get_tree().process_frame
	_set_right_stick_y(0.0)
	assert(ui.is_text_keyboard_open(), "Text keyboard closed during stick input in " + name)
	assert(is_zero_approx(list_bar.value) and is_zero_approx(history_bar.value), "Stick scrolled behind text keyboard in " + name)
	field.queue_free()
	await get_tree().process_frame


func _set_right_stick_y(value: float) -> void:
	var motion: InputEventJoypadMotion = InputEventJoypadMotion.new()
	motion.axis = JOY_AXIS_RIGHT_Y
	motion.axis_value = value
	Input.parse_input_event(motion)
	Input.flush_buffered_events()


func _test_new_game_from_pause(browser: SaveMenu, economy: EconomyController, health: HealthComponent) -> void:
	var paused_playthrough: int = SaveManager._active_playthrough
	var recovery_slot: int = SaveCatalog.auto_slot_id(paused_playthrough, SaveCatalog.RECOVERY_NUMBER)
	ApplicationStateManager.request_pause()
	SaveManager._finish_pending_write()
	ApplicationStateManager.request_open_menu(ApplicationStateManager.GameState.SAVE_MENU)
	economy.gold = 460

	var protected_slots: Dictionary[int, bool] = SaveManager._cloud_worker._sync._protected_slots.duplicate()
	for number: int in range(1, SaveCatalog.RECOVERY_NUMBER + 1):
		SaveManager._cloud_worker._sync._protected_slots[SaveCatalog.auto_slot_id(paused_playthrough, number)] = true
	browser._new_playthrough.pressed.emit()
	SaveManager._cloud_worker._sync._protected_slots = protected_slots
	assert(ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.SAVE_MENU), "Failed recovery closed save menu in " + name)
	assert(SaveManager._active_playthrough == paused_playthrough and economy.gold == 460, "Failed recovery reset paused run in " + name)

	SaveManager.reset_finished.connect(
		func() -> void:
			health.current_health = 0,
		CONNECT_ONE_SHOT,
	)
	browser._new_playthrough.pressed.emit()
	assert(ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.SAVE_MENU), "Failed New Game closed save menu in " + name)
	assert(SaveManager._active_playthrough == paused_playthrough and economy.gold == 460, "Failed New Game lost paused progress in " + name)

	economy.gold = 470
	browser._new_playthrough.pressed.emit()
	assert(ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PLAYING), "New Game did not leave pause in " + name)
	assert(SaveManager._active_playthrough != paused_playthrough and economy.gold == 0, "New Game did not reset paused run in " + name)
	assert(SaveManager.get_slot_data(recovery_slot).player.gold == 470, "New Game missed latest paused progress in " + name)
	var new_slot: int = SaveManager.get_latest_slot(SaveManager._active_playthrough)
	assert(new_slot >= 0 and SaveManager.get_slot_data(new_slot).player.gold == 0, "New Game missed its initial save in " + name)


func _on_main_menu_requested() -> void:
	assert(not SaveManager._can_save(), "Saving was enabled during main menu reset in " + name)


func _test_recycled_route(player: PlayerEntity, world: Node) -> void:
	var fixture: SaveData = SaveManager._build_save_data(FIXTURE_AUTO_NUMBER)
	fixture.checkpoint.has_checkpoint_position = false
	fixture.chunks.active_chunk_keys = [0, 1, 2]
	fixture.chunks.next_chunk_key = 3
	fixture.chunks.scored_chunk_keys = { }
	fixture.chunks.chunk_key_to_scene_uid = {
		0: "uid://pj23j5mj4bnh", # 04_short_grass_right.tscn
		1: "uid://dj2polxcruojl", # 01_grass.tscn
		2: "uid://dokj03gad5hdg", # 07_dungeon.tscn
	}
	assert(SaveManager._game_loader.apply_save_data(fixture), "Could not stage turn in " + name)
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
	var static_snapshot: SaveData = SaveManager._build_save_data(FIXTURE_AUTO_NUMBER)
	static_snapshot.world.entity_states[coin_id] = { &"collected": true }
	assert(static_snapshot.world.entity_states[enemy_id][&"killed"], "Freed enemy lost its saved state in " + name)
	var world_projectile: Projectile = FIREBALL_SCENE.instantiate()
	var chunk_projectile: Projectile = FIREBALL_SCENE.instantiate()
	world.add_child(world_projectile)
	first_survivor.add_child(chunk_projectile)
	assert(SaveManager._game_loader.apply_save_data(static_snapshot), "Static checkpoint restore failed in " + name)
	assert(world_projectile.is_queued_for_deletion(), "Reload kept a world projectile in " + name)
	assert(chunk_projectile.is_queued_for_deletion(), "Reload kept a projectile from the outgoing chunk in " + name)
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
	var chunk_snapshot: SaveData = SaveManager._build_save_data(FIXTURE_AUTO_NUMBER)
	assert(CheckpointManager.has_active_checkpoint(), "Runtime-only checkpoint was deactivated in " + name)
	assert(not chunk_snapshot.checkpoint.has_checkpoint_position, "Runtime-only checkpoint was serialized in " + name)
	chunk_checkpoint.save_checkpoint_to_disk = true
	chunk_snapshot = SaveManager._build_save_data(FIXTURE_AUTO_NUMBER)
	assert(chunk_snapshot.checkpoint.checkpoint_chunk_key == 1, "Snapshot missed stable checkpoint key in " + name)
	assert(
		SaveSnapshotCodec.write(SaveManager._repository.store.slot_path(_fixture_slot), chunk_snapshot) == OK,
		"Could not save recycled route in " + name,
	)
	assert(SaveManager.load_from_slot(_fixture_slot), "Could not reload recycled route in " + name)
	assert(ChunkManager.get_chunk_by_key(1).global_transform.is_equal_approx(survivor_transform), "Reload moved first survivor in " + name)
	assert(ChunkManager.get_chunk_by_key(2).global_transform.is_equal_approx(next_transform), "Reload moved following chunk in " + name)
	assert(player.global_transform.is_equal_approx(checkpoint_transform), "Reload moved chunk checkpoint in " + name)
	assert(not WorldSaveController.get_entity_state(coin_id).is_empty(), "Reload lost collected coin state before recycling in " + name)
	ChunkManager.recycle_oldest_chunk()
	assert(not CheckpointManager.has_active_checkpoint(), "Recycled checkpoint remained active in " + name)
	assert(WorldSaveController.get_entity_state(coin_id).is_empty(), "Recycled chunk kept its saved entity state in " + name)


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
	var snapshot: SaveData = SaveManager._build_save_data(FIXTURE_AUTO_NUMBER)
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
	var compatible: WorldSaveData = SaveManager._build_save_data(FIXTURE_AUTO_NUMBER).world
	compatible.entity_states[entity_id] = { &"opened": true, &"obsolete": 42 }
	var unloaded_id: StringName = &"unloaded_compatible_test"
	compatible.entity_states[unloaded_id] = { &"obsolete": 12 }
	assert(WorldSaveController.can_apply_save_data(compatible, [], []), "Obsolete field blocked world restore in " + name)
	WorldSaveController.apply_save_data(compatible)
	assert(applied.back() == { &"opened": true, &"target": &"" }, "World restore lost known or default fields in " + name)
	assert(WorldSaveController.get_entity_state(entity_id) == { &"opened": true, &"obsolete": 42 }, "Unknown field was lost in " + name)
	assert(WorldSaveController.get_entity_state(unloaded_id) == { &"obsolete": 12 }, "Unloaded entity state was pruned in " + name)
	state.set_value(&"opened", false)
	assert(WorldSaveController.get_entity_state(entity_id) == { &"obsolete": 42 }, "Default update lost unknown state in " + name)
	compatible.entity_states[entity_id][&"opened"] = 1
	assert(not WorldSaveController.can_apply_save_data(compatible, [], []), "Mistyped known field passed world validation in " + name)
	instance.free()
	compatible.entity_states[entity_id] = { &"obsolete": 42 }
	WorldSaveController.apply_save_data(compatible)
	assert(WorldSaveController.get_entity_state(entity_id) == { &"obsolete": 42 }, "Unloaded placement was pruned before binding in " + name)
	instance = WorldInstance.instantiate(packed, instance_id)
	world.add_child(instance)
	state = instance.get_node(^"PersistentState")
	state.bind(
		func(record: Dictionary) -> void:
			applied.append(record),
	)
	assert(applied.back() == state.defaults, "Obsolete-only record did not restore defaults in " + name)
	assert(WorldSaveController.get_entity_state(entity_id) == { &"obsolete": 42 }, "Unknown-only record was lost after binding in " + name)
	assert(
		SaveManager._build_save_data(FIXTURE_AUTO_NUMBER).world.entity_states[entity_id] == { &"obsolete": 42 },
		"Unknown-only record was lost during capture in " + name,
	)
	instance.free()
	compatible.entity_states[entity_id] = { }
	WorldSaveController.apply_save_data(compatible)
	instance = WorldInstance.instantiate(packed, instance_id)
	world.add_child(instance)
	state = instance.get_node(^"PersistentState")
	state.bind(
		func(record: Dictionary) -> void:
			applied.append(record),
	)
	assert(not SaveManager._build_save_data(FIXTURE_AUTO_NUMBER).world.entity_states.has(entity_id), "Empty record survived binding in " + name)
	compatible.entity_states.erase(entity_id)
	compatible.entity_states.erase(unloaded_id)
	WorldSaveController.apply_save_data(compatible)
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

	var alive: SaveData = SaveManager._build_save_data(FIXTURE_AUTO_NUMBER)
	var consumed: SaveData = SaveManager._build_save_data(FIXTURE_AUTO_NUMBER)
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
	assert(SaveManager._game_loader.apply_save_data(alive), "Alive snapshot failed during death animation in " + name)
	assert(mage.visible and mage.health.current_health == mage.health.max_health, "Interrupted death did not revive enemy in " + name)
	assert(SaveManager._game_loader.apply_save_data(consumed), "Consumed snapshot failed in " + name)
	await get_tree().process_frame
	assert(coin.collected and not coin.visible, "Collected coin was visible in " + name)
	assert(not second_coin.collected, "Loading collected state affected another placement in " + name)
	assert(not coin.monitoring and mage.collision_shape.disabled and not mage.hurtbox.monitoring, "Consumed entities could still collide in " + name)
	assert(not mage.visible and mage.health.current_health == 0 and not mage.is_physics_processing(), "Killed enemy remained active in " + name)
	assert(SaveManager._game_loader.apply_save_data(alive), "Alive snapshot failed in " + name)
	await get_tree().process_frame
	assert(not coin.collected and coin.visible, "Loading missed uncollected coin in " + name)
	assert(
		mage.visible and mage.health.current_health == mage.health.max_health and mage.is_physics_processing(),
		"Loading missed alive enemy in " + name,
	)
	assert(coin.monitoring and not mage.collision_shape.disabled and mage.hurtbox.monitoring, "Restored entities cannot interact in " + name)
	assert(SaveManager._game_loader.apply_save_data(consumed), "Second consumed snapshot failed in " + name)
	WorldSaveController.initialize_new_save_data()
	assert(not coin.collected and coin.visible and mage.visible, "Reset missed consumed entities in " + name)
	edited_parent.queue_free()
	second_coin.queue_free()
	mage.queue_free()
	await get_tree().process_frame


func _test_breakable_prop_states(player: PlayerEntity) -> void:
	if ApplicationStateManager.is_in_overlay_menu():
		ApplicationStateManager.request_close_menu()
	if ApplicationStateManager.is_paused():
		ApplicationStateManager.request_resume()
	var intact: SaveData = SaveManager._build_save_data(FIXTURE_AUTO_NUMBER)
	intact.checkpoint.has_checkpoint_position = false
	intact.chunks.active_chunk_keys = [0, 1]
	intact.chunks.next_chunk_key = 2
	intact.chunks.scored_chunk_keys = { }
	intact.chunks.chunk_key_to_scene_uid = {
		0: "uid://dokj03gad5hdg", # 07_dungeon.tscn
		1: "uid://dokj03gad5hdg", # 07_dungeon.tscn
	}
	assert(SaveManager._game_loader.apply_save_data(intact), "Could not restore two dungeons in " + name)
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
	var malformed: SaveData = SaveManager._build_save_data(FIXTURE_AUTO_NUMBER)
	malformed.world.entity_states[prop_id] = { &"broken": 1 }
	assert(not SaveManager._game_loader.apply_save_data(malformed), "Invalid barrel state loaded in " + name)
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
	var record_noise: Callable = func(position: Vector3, _loudness: float, _instigator: Node3D) -> void:
		noises.append(position)
	PerceptionEvents.noise_emitted.connect(record_noise)
	var hurtbox: Hurtbox = first.get_node(^"Hurtbox")
	var hitbox: Hitbox = player.hitbox
	var previous_attack: Attack = hitbox.attack
	hitbox.attack = lethal
	hurtbox.area_entered.emit(hitbox)
	hurtbox.area_entered.emit(hitbox)
	hitbox.attack = previous_attack
	PerceptionEvents.noise_emitted.disconnect(record_noise)
	assert(breaks.size() == 1 and economy.gold == gold_before + 5, "Lethal hits did not grant five gold exactly once in " + name)
	assert(noises.size() == 1 and noises[0] == first.global_position, "Barrel did not emit one hearing stimulus in " + name)
	assert(first.has_node(^"Fragments"), "Live break did not scatter fragments in " + name)
	assert(not second.is_broken(), "Breaking one barrel affected another dungeon in " + name)
	var broken: SaveData = SaveManager._build_save_data(FIXTURE_AUTO_NUMBER)
	assert(broken.world.entity_states[prop_id][&"broken"] and broken.player.gold == gold_before + 5, "Snapshot lost broken barrel or gold in " + name)
	assert(SaveSnapshotCodec.write(SaveManager._repository.store.slot_path(_fixture_slot), broken) == OK, "Could not save barrel and gold in " + name)
	assert(SaveManager.load_from_slot(_fixture_slot), "Broken barrel snapshot did not load in " + name)
	assert(economy.gold == broken.player.gold, "Load granted barrel gold again in " + name)
	first = ChunkManager.get_chunk_by_key(0).get_node(^"Props/Barrels/Barrel_02")
	second = ChunkManager.get_chunk_by_key(1).get_node(^"Props/Barrels/Barrel_02")
	await get_tree().process_frame
	var solid: CollisionShape3D = first.get_node(^"%SolidShape")
	var hurtbox_shape: CollisionShape3D = first.get_node(^"%HurtboxShape")
	assert(first.is_broken() and first.freeze and solid.disabled and hurtbox_shape.disabled, "Restored barrel can still move or collide in " + name)
	assert(not first.has_node(^"Fragments"), "Load replayed break debris in " + name)
	assert(second.health.current_health == 1 and not second.is_broken(), "Reload changed barrel in another dungeon in " + name)

	assert(SaveManager._game_loader.apply_save_data(intact), "Intact snapshot did not load in " + name)
	first = ChunkManager.get_chunk_by_key(0).get_node(^"Props/Barrels/Barrel_02")
	await get_tree().process_frame
	solid = first.get_node(^"%SolidShape")
	assert(not first.is_broken() and not first.freeze and not solid.disabled, "Intact snapshot left barrel broken in " + name)
