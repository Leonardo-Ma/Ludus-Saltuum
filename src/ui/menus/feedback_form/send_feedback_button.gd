extends UIButton

## Sends form contents through FeedbackService and shows result

@onready var feedback_text_input: TextEdit = %FeedbackTextInput
@onready var anonymous_feedback_toggle: CheckButton = %AnonymousFeedbackToggle

@onready var like_button: Button = %LikeButton
@onready var dislike_button: Button = %DislikeButton

@onready var success_overlay: PanelContainer = %SuccessOverlay
@onready var success_overlay_timer: Timer = %SuccessOverlayTimer

@onready var failure_overlay: PanelContainer = %FailureOverlay
@onready var failure_overlay_timer: Timer = %FailureOverlayTimer


func _button_ready() -> void:
	success_overlay_timer.timeout.connect(_on_success_overlay_timer_timeout)
	failure_overlay_timer.timeout.connect(_on_failure_overlay_timer_timeout)


func _button_pressed() -> void:
	if FeedbackService.is_submitting():
		return

	var sent: bool = await FeedbackService.submit(feedback_text_input.text, _get_reaction(), anonymous_feedback_toggle.button_pressed)
	_show_submission_result(sent)


func _get_reaction() -> FeedbackService.Reaction:
	if like_button.button_pressed:
		return FeedbackService.Reaction.LIKE
	if dislike_button.button_pressed:
		return FeedbackService.Reaction.DISLIKE
	return FeedbackService.Reaction.NONE


func _show_submission_result(sent: bool) -> void:
	if sent:
		_show_success_overlay()
	else:
		_show_failure_overlay()


## Keeps written feedback, so player can retry
func _show_failure_overlay() -> void:
	failure_overlay.show()
	failure_overlay_timer.start()


func _on_failure_overlay_timer_timeout() -> void:
	failure_overlay.hide()


func _show_success_overlay() -> void:
	success_overlay.show()
	success_overlay_timer.start()


func _on_success_overlay_timer_timeout() -> void:
	success_overlay.hide()
	_clear_fields()


func _clear_fields() -> void:
	feedback_text_input.text = ""
	like_button.button_pressed = false
	dislike_button.button_pressed = false
