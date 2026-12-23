extends Node

## Identifies player and sends feedback through Talo, submission survives closing its form [br]
## Player picks either Steam account shown in form or anonymous identity created per session

enum Reaction {
	NONE = 0,
	LIKE = 1,
	DISLIKE = 2,
}

const INTERNAL_FEEDBACK_CATEGORY: String = "feedback_form"
const ANONYMOUS_SERVICE: String = "anonymous"
const ACCOUNT_SERVICE: String = "username"

var _is_submitting: bool = false


func _ready() -> void:
	# Failure is shown and player retries, replay by Talo would deliver same feedback twice
	Talo.settings.continuity_enabled = false


func is_submitting() -> bool:
	return _is_submitting


## Returns whether Talo accepted feedback
func submit(feedback_text: String, reaction: Reaction, anonymous: bool) -> bool:
	assert(not _is_submitting, "Feedback submission already running in " + name)
	_is_submitting = true
	var feedback_props: Dictionary[String, String] = _gather_analytics(reaction)
	# Sending after failed identification would credit feedback to previous identity
	var sent: bool = await _identify_player(anonymous) and await _send(feedback_text, feedback_props)
	_is_submitting = false
	return sent


## Returns whether Talo accepted identity
func _identify_player(anonymous: bool) -> bool:
	var current_alias: TaloPlayerAlias = Talo.current_alias

	if anonymous or not SteamWorks.steam_enabled:
		if current_alias != null and current_alias.service == ANONYMOUS_SERVICE:
			return true

		return await _switch_identity(ANONYMOUS_SERVICE, Talo.players.generate_identifier())

	# Unlike persona name, account ID is unique and never changes
	var steam_id: String = str(SteamWorks.get_user_id())

	if current_alias != null and current_alias.matches_identify_request(ACCOUNT_SERVICE, steam_id):
		return true

	return await _switch_identity(ACCOUNT_SERVICE, steam_id)


## Talo attaches current identity to every request, clearing it first keeps anonymous feedback unlinked from account
func _switch_identity(service: String, identifier: String) -> bool:
	if Talo.has_identity():
		Talo.players.clear_identity()
	return await Talo.players.identify(service, identifier) != null


func _send(feedback_text: String, feedback_props: Dictionary[String, String]) -> bool:
	var result: FeedbackAPI.FeedbackSendResult = await Talo.feedback.send(INTERNAL_FEEDBACK_CATEGORY, feedback_text, feedback_props)
	for prop: TaloRejectedProp in result.rejected_props:
		push_warning("Rejected prop '%s': %s (%s)" % [prop.key, prop.message, prop.code])
	return result.success


func _gather_analytics(reaction: Reaction) -> Dictionary[String, String]:
	var feedback_props: Dictionary[String, String]

	var game_version: String = str(ProjectSettings.get_setting("application/config/version"))
	feedback_props["game_version"] = game_version

	if reaction == Reaction.LIKE:
		feedback_props["like_dislike"] = "like"
	elif reaction == Reaction.DISLIKE:
		feedback_props["like_dislike"] = "dislike"

	var game_type: String = "full_game"
	if OS.has_feature("demo"):
		game_type = "demo"
	feedback_props["game_type"] = game_type

	var playtime_minutes: float = ApplicationStateManager.get_play_time() / 60
	if playtime_minutes > 0.0:
		feedback_props["playtime_minutes"] = str(playtime_minutes)

	var input_device: String = str(InputDeviceManager.active_device)
	feedback_props["input_device"] = input_device

	var platform: String = OS.get_name().to_lower()
	feedback_props["platform"] = platform

	return feedback_props
