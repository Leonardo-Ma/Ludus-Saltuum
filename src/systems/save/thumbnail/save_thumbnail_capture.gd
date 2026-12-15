class_name SaveThumbnailCapture
extends ViewportThumbnailCapturer

## Limits save previews to rendered gameplay frames

const SAVE_PREVIEW_SIZE: Vector2i = Vector2i(224, 136) # Twice the save row's 112 × 68 preview slot

var _gameplay_frame_ready: bool = false


func _init() -> void:
	super(SAVE_PREVIEW_SIZE)


func _enter_tree() -> void:
	ApplicationStateManager.state_changed.connect(_on_state_changed)
	_on_state_changed(ApplicationStateManager.get_current_state(), ApplicationStateManager.get_previous_state())


func _exit_tree() -> void:
	ApplicationStateManager.state_changed.disconnect(_on_state_changed)
	_stop_waiting_for_frame()


## Reads gameplay before the pause menu is drawn or after gameplay has rendered
func capture_encoder() -> Callable:
	if not _gameplay_frame_ready:
		return Callable()
	return super.capture_encoder()


func _on_state_changed(state: ApplicationStateManager.GameState, _previous: ApplicationStateManager.GameState) -> void:
	_stop_waiting_for_frame()
	if state == ApplicationStateManager.GameState.PLAYING:
		RenderingServer.frame_post_draw.connect(_on_gameplay_frame_drawn, CONNECT_ONE_SHOT)


func _stop_waiting_for_frame() -> void:
	_gameplay_frame_ready = false
	if RenderingServer.frame_post_draw.is_connected(_on_gameplay_frame_drawn):
		RenderingServer.frame_post_draw.disconnect(_on_gameplay_frame_drawn)


func _on_gameplay_frame_drawn() -> void:
	_gameplay_frame_ready = true
