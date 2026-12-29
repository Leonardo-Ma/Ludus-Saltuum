class_name DemoScoreLimiter
extends Node

## Ends demo run once score limit is reached, idle in full game

const SCORE_LIMIT: int = 1000

var _is_demo: bool = OS.has_feature("demo")

@onready var _economy: EconomyController = %EconomyController


func _ready() -> void:
	_economy.score_changed.connect(_try_end.unbind(1))
	# Covers loaded finished run and pause that interrupted ending
	ApplicationStateManager.state_changed.connect(_try_end.unbind(2))
	PlayerEvents.respawn_finished.connect(_try_end.unbind(1))


func _try_end() -> void:
	if not _is_limit_reached():
		return
	var tree: SceneTree = get_tree()
	# Route recycles after score signal, saving before that would load route that never recycles again
	await tree.process_frame
	# One drawn gameplay frame gives save its thumbnail
	await tree.process_frame
	if _is_limit_reached() and _is_safe_to_end():
		ApplicationStateManager.request_demo_end()


func _is_limit_reached() -> bool:
	return (
		_is_demo and is_inside_tree() and _economy.score >= SCORE_LIMIT
		and ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PLAYING)
	)


## Dead or respawning body blocks saving, ending then would lose final progress
func _is_safe_to_end() -> bool:
	var body: Node3D = PossessionManager.controlled_entity
	if body == null:
		return false
	var respawn_controller: RespawnController = body.get_node(^"%RespawnController")
	return respawn_controller.can_recover()
