extends Node

## Centralized mouse mode arbitration via per-requester, priority-ordered requests

## Highest priority first; first source with an active request wins [br]
## Exception: DEVICE replaces winning MOUSE_MODE_VISIBLE, so cursor stays hidden while gamepad is active [br]
## NOTE Use explicit names instead of values to allow reordering
enum Source {
	POPUP = 0, ## Example: Popup is highest priority here
	DEBUG = 4,
	MENU = 1,
	GAMEPLAY = 2,
	DEVICE = 3,
}

## Values are Dictionary[Node, Input.MouseMode], GDScript has no nested typed collections
var _requests: Dictionary[Source, Dictionary] = { }
var _is_web: bool = OS.has_feature("web")
var _was_mouse_captured: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	ApplicationStateManager.state_changed.connect(_on_game_state_changed)


#region Mode arbitration

## Most recent request wins among requesters sharing a source [br]
## Request ends on [method release] or when its requester leaves tree
func request_mode(source: Source, mode: Input.MouseMode, requester: Node) -> void:
	_watch_requester(requester)
	var source_requests: Dictionary[Node, Input.MouseMode] = { }
	if _requests.has(source):
		source_requests = _requests[source]
		source_requests.erase(requester)
	source_requests[requester] = mode
	_requests[source] = source_requests
	_apply()


func release(source: Source, requester: Node) -> void:
	if _remove_request(source, requester):
		_unwatch_if_idle(requester)
	_apply()


func _release_source(source: Source) -> void:
	if not _requests.has(source):
		return
	var source_requests: Dictionary[Node, Input.MouseMode] = _requests[source]
	for requester: Node in source_requests.keys():
		_remove_request(source, requester)
		_unwatch_if_idle(requester)


func _remove_request(source: Source, requester: Node) -> bool:
	if not _requests.has(source):
		return false
	var source_requests: Dictionary[Node, Input.MouseMode] = _requests[source]
	if not source_requests.erase(requester):
		return false
	if source_requests.is_empty():
		_requests.erase(source)
	return true


func _get_requested_mode() -> Input.MouseMode:
	for source: Source in Source.values():
		if _requests.has(source):
			var mode: Input.MouseMode = _get_newest_mode(source)
			if mode == Input.MOUSE_MODE_VISIBLE and _requests.has(Source.DEVICE):
				return _get_newest_mode(Source.DEVICE)
			return mode
	return Input.MOUSE_MODE_VISIBLE


func _get_newest_mode(source: Source) -> Input.MouseMode:
	var source_requests: Dictionary[Node, Input.MouseMode] = _requests[source]
	return source_requests.values().back()


func _apply() -> void:
	var requested_mode: Input.MouseMode = _get_requested_mode()
	if _is_web:
		# Only need _process on Web to detect browser-forced mouse release (ESC)
		var wants_capture: bool = requested_mode == Input.MOUSE_MODE_CAPTURED
		set_process(wants_capture)
		if wants_capture:
			# Browser capture must run synchronously within a gameplay click
			if Input.mouse_mode == Input.MOUSE_MODE_HIDDEN and not _requests.has(Source.DEVICE):
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			return
		_was_mouse_captured = false
	Input.mouse_mode = requested_mode

#endregion


#region Requester lifetime

## One connection per requester: Godot matches bound callables by base method, so per-source binds would collide
func _watch_requester(requester: Node) -> void:
	var on_exit: Callable = _release_requester.bind(requester)
	if not requester.tree_exiting.is_connected(on_exit):
		requester.tree_exiting.connect(on_exit, CONNECT_ONE_SHOT)


func _unwatch_if_idle(requester: Node) -> void:
	for source_requests: Dictionary in _requests.values():
		if source_requests.has(requester):
			return
	requester.tree_exiting.disconnect(_release_requester.bind(requester))


## Freed holder would otherwise keep its mode winning indefinitely
func _release_requester(requester: Node) -> void:
	for source: Source in _requests.keys():
		_remove_request(source, requester)
	_apply()

#endregion


#region Gameplay capture

func _on_game_state_changed(new_state: ApplicationStateManager.GameState, _previous_state: ApplicationStateManager.GameState) -> void:
	_release_source(Source.MENU)
	if new_state == ApplicationStateManager.GameState.PLAYING:
		request_mode(Source.GAMEPLAY, Input.MOUSE_MODE_CAPTURED, self)
	else:
		release(Source.GAMEPLAY, self)


func _unhandled_input(event: InputEvent) -> void:
	capture_from_click(event)


## Call after GUI dispatch, while the original click is active
func capture_from_click(event: InputEvent) -> void:
	var button: InputEventMouseButton = event as InputEventMouseButton
	if button == null or not button.pressed or button.canceled or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		return
	if not ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PLAYING) or PauseManager.is_paused():
		return
	if _get_requested_mode() != Input.MOUSE_MODE_CAPTURED:
		return

	match button.button_index:
		MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_XBUTTON1, MOUSE_BUTTON_XBUTTON2:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(_delta: float) -> void:
	var is_captured: bool = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	var lost_capture: bool = _was_mouse_captured and not is_captured
	_was_mouse_captured = is_captured
	# Detect when browser releases mouse via ESC without Godot receiving the input event
	if lost_capture and not PauseManager.is_paused():
		ApplicationStateManager.request_pause_if_playing()

#endregion
