extends Node

## Application state machine; Coordinates UI, pause, menus, and quit
## Handles high-level application states, not gameplay-specific modes
## Root states (MAIN_MENU, PLAYING, PAUSED, DEMO_END) via request_*, overlay menus stack on top via request_open_menu, pop via request_close_menu
## Emits signals for state transitions

signal state_changed(new_state: GameState, previous_state: GameState)
signal main_menu_requested
signal gameplay_started
signal gameplay_paused
signal gameplay_resumed
signal menu_opened(menu: GameState)
signal menu_closed(menu: GameState)
signal main_menu_opened
## Runs synchronous quit preparation before the final snapshot is captured
signal quit_requested

enum GameState {
	MAIN_MENU = 0,
	PLAYING = 1,
	PAUSED = 2,
	SETTINGS = 3,
	SAVE_MENU = 4,
	ACHIEVEMENTS_MENU = 5,
	COSMETICS_MENU = 6,
	CREDITS_MENU = 7,
	DEMO_END = 8,
}

## Overlay menu to states it can be opened from
## New menu = new enum value + new entry
const _MENU_ORIGINS: Dictionary[GameState, Array] = {
	GameState.SETTINGS: [GameState.MAIN_MENU, GameState.PAUSED],
	GameState.SAVE_MENU: [GameState.MAIN_MENU, GameState.PAUSED],
	GameState.ACHIEVEMENTS_MENU: [GameState.MAIN_MENU, GameState.PAUSED],
	GameState.COSMETICS_MENU: [GameState.PAUSED],
	GameState.CREDITS_MENU: [GameState.MAIN_MENU],
}

var _current_state: GameState = GameState.MAIN_MENU
var _previous_state: GameState = GameState.MAIN_MENU
var _root_state: GameState = GameState.MAIN_MENU
## States below current overlay menu, last = return target
var _menu_stack: Array[GameState] = []

var _run_clock: RunClock
var _is_initialized: bool = false
var _quit_in_progress: bool = false


func _ready() -> void:
	assert(not _is_initialized, "Already initialized in " + name)
	_is_initialized = true
	_run_clock = RunClock.new()
	_run_clock.name = &"RunClock"
	add_child(_run_clock)
	SaveManager.reset_requested.connect(set_play_time.bind(0.0))
	SaveManager.active_playthrough_retired.connect(_on_active_playthrough_retired)
	get_tree().set_auto_accept_quit(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		request_quit()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT and not OS.is_debug_build():
		request_pause_if_playing()


func _apply_state(new_state: GameState) -> void:
	_previous_state = _current_state
	_current_state = new_state


func _change_root_state(new_state: GameState) -> void:
	_menu_stack.clear()
	_root_state = new_state
	_apply_state(new_state)
	_run_clock.set_run_active(has_active_run())
	_on_root_state_entered(new_state, _previous_state)
	state_changed.emit(new_state, _previous_state)


func _on_root_state_entered(new_state: GameState, previous_state: GameState) -> void:
	match new_state:
		GameState.MAIN_MENU:
			main_menu_requested.emit()
			PauseManager.request_pause(PauseManager.Source.GAMEPLAY, self)
			main_menu_opened.emit()

		GameState.PLAYING:
			PauseManager.release_pause(PauseManager.Source.GAMEPLAY, self)
			if previous_state == GameState.PAUSED:
				gameplay_resumed.emit()
			else:
				gameplay_started.emit()

		GameState.PAUSED, GameState.DEMO_END:
			PauseManager.request_pause(PauseManager.Source.GAMEPLAY, self)
			gameplay_paused.emit()

		_:
			assert(false, "Not a root state: " + GameState.find_key(new_state))


func get_current_state() -> GameState:
	return _current_state


func get_previous_state() -> GameState:
	return _previous_state


func is_in_state(state: GameState) -> bool:
	return _current_state == state


func is_gameplay_active() -> bool:
	return _current_state in [GameState.PLAYING, GameState.PAUSED]


## Reports whether gameplay exists underneath any overlay
func has_active_run() -> bool:
	return _root_state in [GameState.PLAYING, GameState.PAUSED, GameState.DEMO_END]


func is_in_overlay_menu() -> bool:
	return _MENU_ORIGINS.has(_current_state)


func is_in_menu() -> bool:
	return _current_state in [GameState.MAIN_MENU, GameState.DEMO_END] or is_in_overlay_menu()


func is_in_settings() -> bool:
	return _current_state == GameState.SETTINGS


func is_paused() -> bool:
	return _current_state == GameState.PAUSED


func request_play_from_save() -> void:
	assert(
		_current_state in [GameState.SAVE_MENU, GameState.MAIN_MENU],
		"Can only start gameplay from SAVE_MENU or MAIN_MENU, current: " + GameState.find_key(_current_state),
	)
	_change_root_state(GameState.PLAYING)


func request_pause() -> void:
	if _quit_in_progress:
		return
	assert(_current_state == GameState.PLAYING, "Can only pause from PLAYING, current: " + GameState.find_key(_current_state))
	_change_root_state(GameState.PAUSED)


func request_resume() -> void:
	assert(_current_state == GameState.PAUSED, "Can only resume from PAUSED, current: " + GameState.find_key(_current_state))
	_change_root_state(GameState.PLAYING)


## Ends run for good, only main menu follows
func request_demo_end() -> void:
	if _quit_in_progress:
		return
	assert(_current_state == GameState.PLAYING, "Can only end demo from PLAYING, current: " + GameState.find_key(_current_state))
	_change_root_state(GameState.DEMO_END)


func request_main_menu() -> void:
	assert(_current_state != GameState.MAIN_MENU, "Already in MAIN_MENU")
	_change_root_state(GameState.MAIN_MENU)


func request_open_menu(menu: GameState) -> void:
	assert(_MENU_ORIGINS.has(menu), "Not an overlay menu: " + GameState.find_key(menu))
	assert(_current_state in _MENU_ORIGINS[menu], "Cannot open " + GameState.find_key(menu) + " from " + GameState.find_key(_current_state))
	_menu_stack.push_back(_current_state)
	_apply_state(menu)
	state_changed.emit(menu, _previous_state)
	menu_opened.emit(menu)


func request_close_menu() -> void:
	assert(is_in_overlay_menu(), "Not in an overlay menu, current: " + GameState.find_key(_current_state))
	var closed_menu: GameState = _current_state
	_apply_state(_menu_stack.pop_back())
	state_changed.emit(_current_state, _previous_state)
	menu_closed.emit(closed_menu)


func request_quit() -> void:
	if _quit_in_progress:
		return
	_quit_in_progress = true
	_finish_quit.call_deferred()


func is_quitting() -> bool:
	return _quit_in_progress


func _finish_quit() -> void:
	PauseManager.request_pause(PauseManager.Source.QUIT, self)
	quit_requested.emit()
	SaveManager.save_for_quit()
	SaveManager.request_save_block(SaveManager.BlockSource.QUIT)
	await SaveManager.finish_cloud_shutdown()
	get_tree().quit()


func _on_active_playthrough_retired() -> void:
	if has_active_run() and not _quit_in_progress:
		request_main_menu()


## Pauses only from PLAYING, safe for external triggers (focus loss, Steam overlay, gamepad disconnect)
func request_pause_if_playing() -> void:
	if not _quit_in_progress and _current_state == GameState.PLAYING:
		request_pause()


#region Run clock
## Returns elapsed gameplay time for the current or most recent run
func get_play_time() -> float:
	return _run_clock.get_play_time()


## Sets elapsed gameplay time when starting or restoring a run
func set_play_time(seconds: float) -> void:
	_run_clock.set_play_time(seconds)
#endregion
