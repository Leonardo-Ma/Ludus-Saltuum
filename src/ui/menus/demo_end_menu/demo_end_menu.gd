class_name DemoEndMenuView
extends MenuScreen

## Closes demo run with final score, store page and way back to main menu
## Actions appear after fade, so jump pressed at finish line cannot skip screen

const FADE_DURATION: float = 1.0

var _fade: Tween

@onready var _content: VBoxContainer = %Content
@onready var _actions: VBoxContainer = %Actions
@onready var _score: ScoreView = %Score


func _ready() -> void:
	visibility_changed.connect(_restart_fade)


## Assigns source of final score
func bind_economy(economy: EconomyController) -> void:
	_score.bind_economy(economy)


func _restart_fade() -> void:
	if _fade != null:
		_fade.kill()
	_actions.hide()
	if not is_visible_in_tree():
		return

	_content.modulate.a = 0.0
	_fade = create_tween()
	_fade.tween_property(_content, "modulate:a", 1.0, FADE_DURATION)
	_fade.tween_callback(_actions.show)
