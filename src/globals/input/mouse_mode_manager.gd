extends Node

## Centralized mouse mode arbitration via named, priority-ordered requests

## Highest priority first; first source with an active request wins [br]
## NOTE Use explicit names instead of values to allow reordering
enum Source {
	POPUP = 0, ## Example: Popup is highest priority here
	DEBUG = 4,
	MENU = 1,
	GAMEPLAY = 2,
	DEVICE = 3,
}

var _requests: Dictionary[Source, Dictionary] = { }
var _is_web: bool = OS.has_feature("web")
var _was_mouse_captured: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	ApplicationStateManager.state_changed.connect(_on_game_state_changed)


#region Mode arbitration

## Most recent request wins among requesters sharing a source
func request_mode(source: Source, mode: Input.MouseMode, requester: String = "") -> void:
	var source_requests: Dictionary[String, Input.MouseMode] = { }
	if _requests.has(source):
		source_requests = _requests[source]
		source_requests.erase(requester)
	source_requests[requester] = mode
	_requests[source] = source_requests
	_apply()


func release(source: Source, requester: String = "") -> void:
	if _requests.has(source):
		var source_requests: Dictionary[String, Input.MouseMode] = _requests[source]
		source_requests.erase(requester)
		if source_requests.is_empty():
			_requests.erase(source)
	_apply()


func _get_requested_mode() -> Input.MouseMode:
	for source: Source in Source.values():
		if _requests.has(source):
			var source_requests: Dictionary[String, Input.MouseMode] = _requests[source]
			return source_requests.values().back()
	return Input.MOUSE_MODE_VISIBLE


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


#region Gameplay capture

func _on_game_state_changed(new_state: ApplicationStateManager.GameState, _previous_state: ApplicationStateManager.GameState) -> void:
	_requests.erase(Source.MENU)
	if new_state == ApplicationStateManager.GameState.PLAYING:
		request_mode(Source.GAMEPLAY, Input.MOUSE_MODE_CAPTURED)
	else:
		release(Source.GAMEPLAY)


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
