@abstract class_name RespawnController
extends Node

## Respawn sequence of bodies that join Groups.CONTROLLED (on-foot player, driven vehicle) [br]
## Gameplay reaches it as unique [code]%RespawnController[/code] of body, every respawn is announced on PlayerEvents [br]
## Restart announces start again, single finish always follows, also when cancelled or freed [br]
## Bodies fill in hooks and leave [code]_ready()[/code] to this class

const FADE_DURATION: float = 0.5

var _respawn_tween: Tween

@onready var _body: Node3D = owner


func _ready() -> void:
	ApplicationStateManager.main_menu_requested.connect(cancel)


# Runs even when child class defines _exit_tree(), which would replace one defined here
func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE:
		cancel()


#region Body contract
## Reports whether body can start fall recovery or manual checkpoint return
@abstract func can_recover() -> bool


## Player recovering through this body, null for unattended vehicle
@abstract func get_player() -> PlayerEntity


## Where this body recovers to
@abstract func get_respawn_transform() -> Transform3D


## Takes control away, runs again when unfinished respawn restarts
@abstract func _on_started() -> void


## Moves body while screen is covered
@abstract func _on_arrived(target_transform: Transform3D) -> void


## Gives control back
@abstract func _on_finished() -> void


## Releases what [method _on_started] holds when respawn stops early (load, main menu, leaving tree...)
func _on_cancelled() -> void:
	pass


## Time between arrival and finish
func _get_hold_duration(_delay: float) -> float:
	return FADE_DURATION
#endregion


#region Respawn sequence
func is_respawning() -> bool:
	return _respawn_tween != null


## Later call replaces unfinished respawn
func respawn(delay: float, target_transform: Transform3D) -> void:
	_start_respawn(delay, target_transform)


## Recovers body to its respawn point after fall
func recover_from_fall(delay: float) -> void:
	respawn(delay, get_respawn_transform())


func cancel() -> void:
	if _respawn_tween == null:
		return
	_respawn_tween.kill()
	_respawn_tween = null
	_on_cancelled()
	PlayerEvents.respawn_finished.emit(_body)


func _start_respawn(delay: float, target_transform: Transform3D) -> void:
	assert(delay >= 0.0, "Invalid respawn delay in " + name)
	assert(get_player() != null, "Respawn without player in " + name)
	if _respawn_tween != null:
		_respawn_tween.kill()
	_respawn_tween = create_tween()
	_respawn_tween.set_pause_mode(Tween.TWEEN_PAUSE_STOP)
	# TODO Remove this magic number delay
	# Wait for the screen to fade in
	_respawn_tween.tween_interval(delay)
	_respawn_tween.tween_callback(_arrive.bind(target_transform))
	_respawn_tween.tween_interval(_get_hold_duration(delay))
	_respawn_tween.tween_callback(_finish)

	_on_started()
	PlayerEvents.respawn_started.emit(_body, get_player(), delay)


func _arrive(target_transform: Transform3D) -> void:
	_on_arrived(target_transform)
	PlayerEvents.respawn_arrived.emit(_body)


func _finish() -> void:
	_respawn_tween = null
	_on_finished()
	# Hook can start new respawn, which then announces its own finish
	if _respawn_tween == null:
		PlayerEvents.respawn_finished.emit(_body)
#endregion
