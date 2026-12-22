extends Node

## Exercises the isolated launch, authored fixtures, reset and production save flows

const EXPECTED_GOLD: int = 17
const EXPECTED_COMBAT_SECTIONS: int = 6

var _error_logger: TestRunner.ScriptErrorLogger = TestRunner.ScriptErrorLogger.new()


func _ready() -> void:
	OS.add_logger(_error_logger)
	_run.call_deferred()


func _run() -> void:
	var playground: GameplayPlayground = await _wait_for_playground()
	_check_isolation()
	var selector: PlaygroundSelector = playground.get_node(^"%Selector")
	var panel: Control = selector.get_node(^"%Panel")
	assert(panel.visible and get_tree().paused, "Startup selector did not pause the playground")
	var fixtures: Array[StringName] = [&"Everything", &"Skills", &"Traversal", &"VehiclesAndPortals", &"Progression", &"Enemies", &"ChunkSamples"]
	assert(selector.fixture_buttons.size() == fixtures.size(), "Fixture buttons and smoke coverage differ")
	for index: int in range(fixtures.size()):
		selector.present(true)
		selector.fixture_buttons[index].pressed.emit()
		playground = await _wait_for_playground()
		selector = playground.get_node(^"%Selector")
		_check_fixture(playground, fixtures[index])
		if fixtures[index] == &"Everything":
			_check_everything(playground)
			_check_selector_pause(selector)
		elif fixtures[index] == &"VehiclesAndPortals":
			await _check_vehicle_handoff(playground)
		elif fixtures[index] == &"Enemies":
			await _check_combat_sections(playground)
		elif fixtures[index] == &"ChunkSamples":
			_check_chunk_samples(playground)

	selector.present(true)
	selector.fixture_buttons[fixtures.find(&"Progression")].pressed.emit()
	playground = await _wait_for_playground()
	await _collect_progression_gold(playground)
	selector = playground.get_node(^"%Selector")
	selector.present(true)
	var reset_button: Button = selector.get_node(^"%Reset")
	reset_button.pressed.emit()
	playground = await _wait_for_playground()
	_check_fixture(playground, &"Progression")
	assert(_get_economy(playground).gold == 0 and not _get_progression_coin(playground).collected, "Reset retained gold or a consumed pickup")
	await _collect_progression_gold(playground)

	await _check_procedural_save(playground)
	await _finish_audio_playback()
	if _error_logger.has_failed():
		get_tree().quit(1)
		return
	print("Playground smoke passed")
	ApplicationStateManager.request_quit()


func _exit_tree() -> void:
	OS.remove_logger(_error_logger)


func _finish_audio_playback() -> void:
	var playbacks: Array[WeakRef] = []
	for player_type: String in ["AudioStreamPlayer", "AudioStreamPlayer3D"]:
		for player: Node in get_tree().root.find_children("*", player_type, true, false):
			if player.has_stream_playback():
				playbacks.append(weakref(player.get_stream_playback()))
				player.stop()

	# Godot releases stopped streams asynchronously after an audio mix
	for playback: WeakRef in playbacks:
		while playback.get_ref() != null:
			await get_tree().process_frame


func _wait_for_playground() -> GameplayPlayground:
	await get_tree().scene_changed
	# Scene changes finish before deferred fixture startup
	await get_tree().process_frame
	var playground: GameplayPlayground = get_tree().current_scene
	return playground


func _check_isolation() -> void:
	var root_path: String = OS.get_environment("LUDUS_TEST_DATA_DIR")
	var profile: String = ProjectSettings.get_setting("testing/playground_profile", "")
	var data_path: String = OS.get_user_data_dir()
	assert(profile.begins_with("fresh-") and data_path == root_path.path_join(profile), "Smoke profile is not fresh and isolated")
	assert(ProjectSettings.globalize_path("user://").trim_suffix("/") == data_path, "user:// resolved outside the smoke profile")
	var save_path: String = ProjectSettings.globalize_path(SaveManager.get_save_directory())
	assert(save_path.begins_with(data_path + "/"), "SaveManager initialized outside the smoke profile")
	assert(not SaveManager.has_any_save() and not Achievements.is_unlocked(AchievementDefinition.Id.FIRST_RUN), "Smoke profile has existing progress")
	assert(not SteamWorks.steam_enabled and not SaveManager.has_cloud_backend(), "Steam or Steam Cloud initialized in the playground")
	assert(Talo.settings.offline_mode and not Talo.settings.auto_connect_socket and not Talo.settings.auto_start_session, "Talo started online")
	SettingsManager.save()
	InputBindingManager.reset_all()
	assert(
		FileAccess.file_exists(SettingsManager.SETTINGS_PATH) and SettingsManager.SETTINGS_PATH.begins_with("user://"),
		"Settings or bindings did not use user://",
	)


func _check_fixture(playground: GameplayPlayground, fixture_name: StringName) -> void:
	var mount: Node3D = playground.get_node(^"%Fixtures")
	assert(mount.get_child_count() == 1 and mount.get_child(0).name == fixture_name, "Wrong fixture mounted: " + fixture_name)
	assert(ApplicationStateManager.is_gameplay_active() and not get_tree().paused, "Fixture did not resume gameplay")
	assert(get_tree().get_node_count_in_group(Groups.PLAYERS) == 1, "Expected one registered player")
	assert(SaveManager.is_save_blocked() and ChunkManager.get_active_chunks().is_empty(), "Fixture shares procedural save state")
	assert(not CheckpointManager.has_active_checkpoint(), "Fixture retained an active checkpoint")


func _check_everything(playground: GameplayPlayground) -> void:
	var everything: PlaygroundFixture = playground.get_node(^"Fixtures/Everything")
	var areas: Array[StringName] = [&"Skills", &"Traversal", &"VehiclesAndPortals", &"Progression", &"Humanoids", &"Monsters"]
	for area: StringName in areas:
		assert(everything.has_node(NodePath(area)), "Everything is missing area: " + area)
	assert(get_tree().get_node_count_in_group(Groups.ENEMIES) == 0, "Everything spawned enemies before any plate was pressed")


func _check_selector_pause(selector: PlaygroundSelector) -> void:
	selector.present(true)
	var focus: Control = selector.fixture_buttons[0]
	var start: InputEventJoypadButton = InputEventJoypadButton.new()
	start.button_index = JOY_BUTTON_START
	for press: int in range(2):
		start.pressed = true
		get_tree().root.push_input(start)
		start.pressed = false
		get_tree().root.push_input(start)
		assert(ApplicationStateManager.is_gameplay_active(), "Controller Start changed gameplay state on press %d" % (press + 1))
		assert(get_tree().paused and get_tree().root.gui_get_focus_owner() == focus, "Controller Start changed selector focus")
	selector.present(false)


func _check_chunk_samples(playground: GameplayPlayground) -> void:
	var fixture: PlaygroundFixture = playground.get_node(^"Fixtures/ChunkSamples")
	var skills: SkillsController = playground.get_node(^"%Player/%SkillsController")
	var chunk_count: int = 0
	for child: Node in fixture.get_children():
		if child is LevelChunk:
			chunk_count += 1
			for definition: SkillDefinition in child.required_skill:
				assert(skills.get_skill(definition) != null, "Sample skill missing for " + child.name)
	assert(chunk_count == 5, "Chunk Samples did not mount five chunks")


## Walks player onto every plate twice, checking that second press replaces a defeated enemy
func _check_combat_sections(playground: GameplayPlayground) -> void:
	var player: PlayerEntity = playground.get_node(^"%Player")
	var sections: Array[CombatSection] = []
	for node: Node in playground.get_node(^"%Fixtures").find_children("*", "Node3D", true, false):
		if node is CombatSection:
			sections.append(node)
	assert(sections.size() == EXPECTED_COMBAT_SECTIONS, "Unexpected number of combat sections")
	assert(get_tree().get_node_count_in_group(Groups.ENEMIES) == 0, "Enemies exist before any plate was pressed")

	var lethal_attack: Attack = Attack.new()
	lethal_attack.hitkill = true
	var checked_projectile_reset: bool = false
	for section: CombatSection in sections:
		await _press_plate(player, section)
		var enemies: Array[NPCEntity] = _get_enemies(section)
		assert(not enemies.is_empty(), "Plate did not start " + section.name)
		var enemy_count: int = enemies.size()
		player.global_position = player.starting_transform.origin
		# Plate rises shortly after player steps off
		await section.plate.button_toggled_off

		var defeated: NPCEntity = enemies[0]
		var shot: Projectile
		if defeated.projectile_attack_component != null:
			# Encounter may already have spent its cooldown
			defeated.projectile_attack_component.reset_cooldown()
			shot = defeated.projectile_attack_component.try_fire_direction(Vector3.UP, defeated)
			assert(shot.is_inside_tree() and shot.is_physics_processing(), "Could not launch a shot in " + section.name)
			checked_projectile_reset = true
		defeated.health.take_damage(lethal_attack)
		assert(defeated.health.current_health <= 0, "Could not defeat an enemy in " + section.name)

		await _press_plate(player, section)
		assert(not is_instance_valid(shot), "Encounter reset left a projectile active in " + section.name)
		enemies = _get_enemies(section)
		assert(not is_instance_valid(defeated) and enemies.size() == enemy_count, "Plate did not replace enemies in " + section.name)
		for enemy: NPCEntity in enemies:
			assert(enemy.health.current_health == enemy.health.max_health, "Reset kept damage in " + section.name)
	assert(checked_projectile_reset, "No encounter reset exercised a projectile")


func _press_plate(player: PlayerEntity, section: CombatSection) -> void:
	player.global_position = section.plate.global_position
	await section.plate.button_toggled_on
	# Section spawns deferred, and replaced enemies are freed at end of frame
	await get_tree().physics_frame
	await get_tree().physics_frame


func _get_enemies(section: CombatSection) -> Array[NPCEntity]:
	var enemies: Array[NPCEntity] = []
	for node: Node in section.find_children("*", "CharacterBody3D", true, false):
		if node is NPCEntity:
			enemies.append(node)
	return enemies


func _get_economy(playground: GameplayPlayground) -> EconomyController:
	var player: PlayerEntity = playground.get_node(^"%Player")
	var economy: EconomyController = player.get_node(^"%EconomyController")
	return economy


func _get_progression_coin(playground: GameplayPlayground) -> Collectible:
	return playground.get_node(^"Fixtures/Progression/GoldCoin")


func _collect_progression_gold(playground: GameplayPlayground) -> void:
	var coin: Collectible = _get_progression_coin(playground)
	var player: PlayerEntity = playground.get_node(^"%Player")
	assert(not coin.collected and player.health.current_health == player.health.max_health, "Progression did not begin in its authored state")
	player.global_position = Vector3(coin.global_position.x, player.starting_transform.origin.y, coin.global_position.z)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert(coin.collected and _get_economy(playground).gold == 5000, "Walking into the coin did not award gold")


func _check_vehicle_handoff(playground: GameplayPlayground) -> void:
	var player: PlayerEntity = playground.get_node(^"%Player")
	var car: PlayerCar = playground.get_node(^"Fixtures/VehiclesAndPortals/Car/Vehicle")
	var exit_zone: CarExitZone = playground.get_node(^"Fixtures/VehiclesAndPortals/Car/CarExit")
	player.global_position = car.global_position
	await car.driving_started
	assert(PossessionManager.controlled_entity == car, "Vehicle proximity did not hand over control")
	await get_tree().physics_frame
	car.global_position = exit_zone.global_position
	await car.driving_stopped
	assert(PossessionManager.controlled_entity == player, "Vehicle exit zone did not restore on-foot control")


func _check_procedural_save(playground: GameplayPlayground) -> void:
	var selector: PlaygroundSelector = playground.get_node(^"%Selector")
	selector.present(true)
	var route: Button = selector.get_node(^"%Route")
	route.pressed.emit()
	playground = await _wait_for_playground()
	_press_main_menu_play(playground)
	var chunks: Array[LevelChunk] = ChunkManager.get_active_chunks()
	assert(not chunks.is_empty() and ChunkManager.get_procedural_seed() == GameplayPlayground.ROUTE_SEED, "New Game did not start the seeded route")
	var first_chunk_uid: String = ChunkManager.get_chunk_scene_uid(chunks[0].chunk_key)
	var economy: EconomyController = _get_economy(playground)
	economy.add_gold(EXPECTED_GOLD)
	_check_score_achievements(economy)

	playground.reset_scenario()
	playground = await _wait_for_playground()
	_press_main_menu_play(playground)
	economy = _get_economy(playground)
	chunks = ChunkManager.get_active_chunks()
	assert(not chunks.is_empty() and ChunkManager.get_chunk_scene_uid(chunks[0].chunk_key) == first_chunk_uid, "Load did not restore the route")
	assert(economy.gold == EXPECTED_GOLD, "Load did not restore gold")


func _check_score_achievements(economy: EconomyController) -> void:
	var milestones: Dictionary[int, AchievementDefinition.Id] = {
		1: AchievementDefinition.Id.FIRST_RUN,
		100: AchievementDefinition.Id.SCORE_100,
		500: AchievementDefinition.Id.SCORE_500,
		2000: AchievementDefinition.Id.SCORE_2000,
		10000: AchievementDefinition.Id.SCORE_10000,
	}
	for threshold: int in milestones:
		var achievement: AchievementDefinition.Id = milestones[threshold]
		assert(not Achievements.is_unlocked(achievement), "Achievement unlocked early at score %d" % threshold)
		economy.add_score(threshold - economy.score)
		assert(Achievements.is_unlocked(achievement), "Achievement did not unlock at score %d" % threshold)
	# gdlint-ignore-next-line private-access
	assert(FileAccess.file_exists(Achievements._save_path), "Achievements did not persist in the playground profile")


func _press_main_menu_play(playground: GameplayPlayground) -> void:
	var ui: UIView = playground.get_node(^"UI")
	var menus: MenusView = ui.get_node(^"%Menus")
	var main_menu: MenuScreen = menus.get_node(^"%MainMenu")
	var play: Button = main_menu.get_node(^"%NewGame")
	assert(ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.MAIN_MENU), "Playground did not enter the main menu")
	play.pressed.emit()
	assert(ApplicationStateManager.is_gameplay_active(), "Production Play action did not start gameplay")
