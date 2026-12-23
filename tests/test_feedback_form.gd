extends ProjectTest

## Verifies feedback submission results and anonymous toggle in authored form without contacting Talo

const FEEDBACK_FORM: PackedScene = preload("uid://d3q3ykn5mbcww") # feedback_form.tscn
const FEEDBACK_TEXT: String = "Written feedback"
const STEAM_ID: int = 42

var _form: MarginContainer
var _button: UIButton
var _text_input: TextEdit
var _success: PanelContainer
var _failure: PanelContainer


class SteamStub:
	extends Node

	func get_user_id() -> int:
		return STEAM_ID


func run_tests() -> void:
	_form = FEEDBACK_FORM.instantiate()
	add_child(_form)
	_button = _form.get_node(^"PanelContainer/VBoxContainer/SendFeedbackButton")
	_text_input = _form.get_node(^"%FeedbackTextInput")
	_success = _form.get_node(^"%SuccessOverlay")
	_failure = _form.get_node(^"%FailureOverlay")

	_test_reaction()
	await _test_failed_submission()
	await _test_failed_send_is_not_queued()
	await _test_anonymous_toggle()
	_test_sent_submission()
	_form.free()
	print("Feedback form test completed")


func _test_reaction() -> void:
	var like: Button = _form.get_node(^"%LikeButton")
	var dislike: Button = _form.get_node(^"%DislikeButton")
	assert(_button._get_reaction() == FeedbackService.Reaction.NONE, "Untouched form reported reaction in " + name)
	like.button_pressed = true
	assert(FeedbackService._gather_analytics(_button._get_reaction())["like_dislike"] == "like", "Like was not reported in " + name)
	dislike.button_pressed = true
	assert(FeedbackService._gather_analytics(_button._get_reaction())["like_dislike"] == "dislike", "Dislike was not reported in " + name)


## Offline test profile rejects identification, so nothing is sent
func _test_failed_submission() -> void:
	var failure_timer: Timer = _form.get_node(^"%FailureOverlayTimer")
	_text_input.text = FEEDBACK_TEXT
	var press: Callable = _button._button_pressed
	for attempt: int in 2:
		await press.call()
		assert(not FeedbackService.is_submitting(), "Failed feedback kept submission running in " + name)
		assert(_failure.visible and not _success.visible and not failure_timer.is_stopped(), "Failed feedback showed no failure in " + name)
		failure_timer.timeout.emit()
		assert(not _failure.visible and _text_input.text == FEEDBACK_TEXT, "Failed feedback blocked retry in " + name)


## Player retries failed feedback, Talo replaying it as well would deliver it twice
func _test_failed_send_is_not_queued() -> void:
	var was_enabled: bool = Talo.settings.continuity_enabled
	Talo.settings.continuity_enabled = true
	FeedbackService._ready()
	Talo.current_alias = _create_alias(true)
	for attempt: int in 2:
		var sent: bool = await FeedbackService.submit(FEEDBACK_TEXT, FeedbackService.Reaction.NONE, true)
		assert(not sent and Talo.continuity_manager._requests.is_empty(), "Failed feedback stayed queued in Talo in " + name)
	Talo.current_alias = null
	Talo.settings.continuity_enabled = was_enabled


## Talo attaches current identity to every request, so it must be gone before other one is requested
func _test_anonymous_toggle() -> void:
	var toggle: CheckButton = _form.get_node(^"%AnonymousFeedbackToggle")
	var press: Callable = _button._button_pressed
	var steam: SteamStub = SteamStub.new()
	SteamWorks._provider = steam
	SteamWorks.steam_enabled = true
	var linked_requests: Array[bool] = []
	var record_request: Callable = func() -> void:
		linked_requests.append(Talo.has_identity())
	Talo.players.identification_started.connect(record_request)

	for anonymous: bool in [true, false, true]:
		var other: TaloPlayerAlias = _create_alias(not anonymous)
		Talo.current_alias = other
		toggle.button_pressed = anonymous
		await press.call()
		assert(Talo.current_alias != other, "Toggle at %s kept other identity in %s" % [anonymous, name])
		assert(linked_requests == [false], "Toggle at %s linked both identities in %s" % [anonymous, name])
		linked_requests.clear()

		Talo.current_alias = _create_alias(anonymous)
		var identified: bool = await FeedbackService._identify_player(anonymous)
		assert(identified and linked_requests.is_empty(), "Toggle at %s did not keep its identity in %s" % [anonymous, name])

	Talo.players.identification_started.disconnect(record_request)
	Talo.current_alias = null
	toggle.button_pressed = false
	SteamWorks.steam_enabled = false
	SteamWorks._provider = null
	steam.free()
	_failure.hide()


func _create_alias(anonymous: bool) -> TaloPlayerAlias:
	return TaloPlayerAlias.new(
		{
			"id": 1,
			"service": FeedbackService.ANONYMOUS_SERVICE if anonymous else FeedbackService.ACCOUNT_SERVICE,
			"identifier": "test" if anonymous else str(STEAM_ID),
			"displayName": "",
			"player": { "id": "test", "props": [], "groups": [] },
			"lastSeenAt": "",
			"createdAt": "",
			"updatedAt": "",
		},
	)


func _test_sent_submission() -> void:
	var success_timer: Timer = _form.get_node(^"%SuccessOverlayTimer")
	_button._show_submission_result(true)
	assert(_success.visible and not _failure.visible, "Sent feedback showed failure in " + name)
	success_timer.timeout.emit()
	assert(not _success.visible and _text_input.text.is_empty(), "Sent feedback stayed in form in " + name)
