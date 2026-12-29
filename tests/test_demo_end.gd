extends ProjectTest

## Verifies demo run ends once at score limit, keeps its final save and cannot be continued from ending screen

const PLAYER_SCENE: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
const UI_SCENE: PackedScene = preload("uid://cwgqh61gpa36j") # ui.tscn
## Limiter waits two frames before ending
const SETTLE_FRAMES: int = 4
## Shorter than in game, still long enough to outlast settling
const FADE_DURATION: float = 0.5

var _player: PlayerEntity
var _economy: EconomyController
var _limiter: DemoScoreLimiter
var _menus: MenusView
var _screen: DemoEndMenuView
var _actions: VBoxContainer
var _hud: HUDView
var _transition: DemoEndTransitionPresenter


func run_tests() -> void:
	MusicController.set_direction_enabled(false)
	MusicController.stop(0.0)
	var was_paused: bool = get_tree().paused
	var previous_saves: PackedStringArray = DirAccess.get_files_at(SaveManager.get_save_directory())
	var world: Node3D = Node3D.new()
	var container: LevelChunkContainer = LevelChunkContainer.new()
	world.add_child(container)
	container.owner = world
	_player = PLAYER_SCENE.instantiate()
	world.add_child(_player)
	_player.owner = world
	get_tree().root.add_child(world)
	var ui: UIView = UI_SCENE.instantiate()
	add_child(ui)
	_economy = _player.get_node(^"%EconomyController")
	_limiter = _player.get_node(^"%DemoScoreLimiter")
	_menus = ui.get_node(^"%Menus")
	_screen = _menus.get_node(^"%DemoEndMenu")
	_actions = _screen.get_node(^"%Actions")
	_hud = ui.get_node(^"%HUD")
	_transition = ui.get_node(^"%DemoEndTransitionPresenter")
	_transition._fade_preset = _transition._fade_preset.duplicate()
	_transition._fade_preset.duration = FADE_DURATION
	await get_tree().process_frame

	await _test_full_game_never_ends()
	_limiter._is_demo = true
	await _test_limit_survives_pause()
	await _test_screen_cannot_be_dismissed()
	await _test_finished_save_ends_again()
	await _test_leaving_cancels_transition()
	await _test_route_recycles_before_save()
	_test_running_autosave_keeps_final_score()
	await _test_death_delays_end()

	if not was_paused:
		release_main_menu_pause()
	ChunkManager.clear_level()
	ui.queue_free()
	world.queue_free()
	await get_tree().process_frame
	_remove_new_saves(previous_saves)
	MusicController.set_direction_enabled(true)


## Runs created here would otherwise join cloud sync and browse lists of later suites
func _remove_new_saves(previous_saves: PackedStringArray) -> void:
	var directory: String = SaveManager.get_save_directory()
	for filename: String in DirAccess.get_files_at(directory):
		if not previous_saves.has(filename):
			assert(DirAccess.remove_absolute(directory.path_join(filename)) == OK, "Could not remove save %s in %s" % [filename, name])
	SaveManager._drop_missing_saves()


func _test_full_game_never_ends() -> void:
	_start_run()
	_economy.add_score(DemoScoreLimiter.SCORE_LIMIT)
	await _settle()
	_assert_state(ApplicationStateManager.GameState.PLAYING, "Full game ended at demo limit")
	ApplicationStateManager.request_main_menu()


func _test_limit_survives_pause() -> void:
	_start_run()
	_economy.add_score(DemoScoreLimiter.SCORE_LIMIT - 1)
	await _settle()
	_assert_state(ApplicationStateManager.GameState.PLAYING, "Demo ended below limit")

	_economy.add_score(1)
	ApplicationStateManager.request_pause()
	await _settle()
	_assert_state(ApplicationStateManager.GameState.PAUSED, "Demo ended over pause menu")
	ApplicationStateManager.request_resume()
	await _settle()
	_assert_state(ApplicationStateManager.GameState.DEMO_END, "Pause cancelled demo ending")


func _test_screen_cannot_be_dismissed() -> void:
	var score: Label = _screen.get_node(^"%Score/%ScoreCounter")
	assert(get_tree().paused and _hud.is_visible_in_tree(), "Last gameplay view did not stay frozen during fade in " + name)
	var camera: Camera3D = _player.get_node(^"%Camera3D")
	assert(camera.current and _player.is_visible_in_tree(), "Ending switched view before fade in " + name)
	assert(not _menus.visible, "Ending screen cut in before fade in " + name)
	assert(MusicController._coordinator._resolve_state() == MusicController.MusicState.MAIN_MENU, "Ending kept gameplay music in " + name)

	await _transition.covered
	assert(_screen.is_visible_in_tree() and not _hud.is_visible_in_tree(), "Ending screen did not replace covered gameplay in " + name)
	assert(score.text == str(DemoScoreLimiter.SCORE_LIMIT), "Ending screen missed final score in " + name)
	assert(not _actions.visible, "Ending actions were ready before fade in " + name)

	await _screen._fade.finished
	assert(_actions.is_visible_in_tree(), "Ending actions stayed hidden after fade in " + name)
	for action: StringName in [InputActions.UI_CANCEL, InputActions.PAUSE]:
		var event: InputEventAction = InputEventAction.new()
		event.action = action
		event.pressed = true
		UIManager._unhandled_input(event)
		_assert_state(ApplicationStateManager.GameState.DEMO_END, "Input dismissed ending screen")

	_leave_ending()
	var saved: SaveData = SaveManager.get_slot_data(SaveManager.get_latest_slot())
	assert(saved.auto_save_number == SaveCatalog.RECOVERY_NUMBER, "Ending did not write recovery save in " + name)
	assert(saved.player.score == DemoScoreLimiter.SCORE_LIMIT, "Ending save missed final score in " + name)


func _test_finished_save_ends_again() -> void:
	var play: UIButton = _menus.get_node(^"%MainMenu/%NewGame")
	play.pressed.emit()
	_assert_state(ApplicationStateManager.GameState.PLAYING, "Play did not load finished run")
	await _settle()
	_assert_state(ApplicationStateManager.GameState.DEMO_END, "Loaded finished run stayed playable")
	assert(not _menus.visible, "Second visit skipped fade in " + name)
	await _transition.covered
	assert(_screen.is_visible_in_tree() and not _actions.visible, "Second visit showed actions at once in " + name)
	_leave_ending()


func _test_leaving_cancels_transition() -> void:
	_start_run()
	_economy.add_score(DemoScoreLimiter.SCORE_LIMIT)
	await _settle()
	_leave_ending()
	await get_tree().create_timer(FADE_DURATION * 2.0).timeout
	var overlay: ScreenTransitionView = _transition._screen_transitions.get_node(^"%ScreenTransitionOverlay")
	assert(not _screen.is_visible_in_tree() and not overlay.visible, "Cancelled fade still covered main menu in " + name)


func _test_route_recycles_before_save() -> void:
	_start_run()
	var first_key: int = ChunkManager.get_active_chunks()[0].chunk_key
	var route: Array[LevelChunk] = ChunkManager.get_active_chunks().slice(0, ChunkManager.CHUNK_INDEX_THAT_TRIGGERS_RECYCLING + 1)
	for chunk: LevelChunk in route:
		_economy.score = DemoScoreLimiter.SCORE_LIMIT if chunk == route.back() else 0
		ChunkManager._complete_chunk(chunk, _player.global_position)
	await _settle()
	_leave_ending()
	var saved: SaveData = SaveManager.get_slot_data(SaveManager.get_latest_slot())
	assert(not saved.chunks.active_chunk_keys.has(first_key), "Ending saved route before it recycled in " + name)


func _test_running_autosave_keeps_final_score() -> void:
	_start_run()
	SaveManager._autosave._on_timeout()
	assert(SaveManager._writer.is_busy(), "Timed autosave did not start in " + name)
	_economy.score = DemoScoreLimiter.SCORE_LIMIT
	ApplicationStateManager.request_demo_end()
	_leave_ending()
	var saved: SaveData = SaveManager.get_slot_data(SaveManager.get_latest_slot())
	assert(saved.player.score == DemoScoreLimiter.SCORE_LIMIT, "Running autosave dropped final score in " + name)


func _test_death_delays_end() -> void:
	_start_run()
	_economy.add_score(DemoScoreLimiter.SCORE_LIMIT + PlayerRespawnController.DEATH_SCORE_PENALTY)
	var lethal: Attack = Attack.new()
	lethal.hitkill = true
	_player.health.take_damage(lethal)
	await _settle()
	_assert_state(ApplicationStateManager.GameState.PLAYING, "Demo ended while player was dead")
	await PlayerEvents.respawn_finished
	await _settle()
	_assert_state(ApplicationStateManager.GameState.DEMO_END, "Demo did not end after respawn")
	_leave_ending()


func _start_run() -> void:
	assert(SaveManager.start_new_playthrough(), "Could not start run in " + name)


func _leave_ending() -> void:
	_assert_state(ApplicationStateManager.GameState.DEMO_END, "Run did not reach ending screen")
	var return_button: UIButton = _screen.get_node(^"%ReturnButton")
	return_button.pressed.emit()
	_assert_state(ApplicationStateManager.GameState.MAIN_MENU, "Return button did not open main menu")


func _settle() -> void:
	for _frame: int in SETTLE_FRAMES:
		await get_tree().process_frame


func _assert_state(state: ApplicationStateManager.GameState, message: String) -> void:
	assert(ApplicationStateManager.is_in_state(state), "%s in %s" % [message, name])
