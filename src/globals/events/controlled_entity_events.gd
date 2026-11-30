# TODO Maybe change this to be a controlled to be attached to possible controlled entities?
extends Node

#region Player
@warning_ignore("unused_signal")
signal player_spawning(player: Node3D)
@warning_ignore("unused_signal")
signal player_finished_spawning(player: Node3D)

signal player_respawning(duration: float)
signal player_respawn_arrived
signal player_finished_respawning

signal controlled_entity_changed(entity: Node3D)
#endregion

var controlled_entity: Node3D = null
var _controlled_player: PlayerEntity
var _respawn: Callable
var _can_return_to_checkpoint: Callable
var _respawn_owner: Node3D

const RESPAWN_FADE_DURATION: float = 0.5


func _ready() -> void:
	player_respawning.connect(_on_player_respawning)
	player_finished_respawning.connect(SaveManager.release_save_block.bind(&"player_respawning"))


## Hands control to a body with its respawn handler and optional manual return condition
func set_controlled_entity(entity: Node3D, player: PlayerEntity, respawn: Callable, can_return_to_checkpoint: Callable = Callable()) -> void:
	assert((entity == null and player == null) or (entity != null and player != null and respawn.is_valid()), "Invalid control handoff in " + name)
	_disconnect_control_exit(controlled_entity)
	_disconnect_control_exit(_controlled_player)
	controlled_entity = entity
	_controlled_player = player
	_respawn = respawn
	_can_return_to_checkpoint = can_return_to_checkpoint
	if entity != null:
		entity.tree_exiting.connect(_on_controlled_entity_exiting.bind(entity), CONNECT_ONE_SHOT)
		if player != entity:
			player.tree_exiting.connect(_on_controlled_entity_exiting.bind(player), CONNECT_ONE_SHOT)
	controlled_entity_changed.emit(entity)


## Hands control back to the on-foot player or clears it
func set_controlled_player(player: PlayerEntity) -> void:
	if player == null:
		set_controlled_entity(null, null, Callable())
	else:
		set_controlled_entity(player, player, player.respawn, player.can_return_to_checkpoint)


## Returns player whose control persists across on-foot and vehicle handoffs
func get_controlled_player() -> PlayerEntity:
	return _controlled_player


## Reports whether controlled body can start a manual checkpoint return
func can_request_checkpoint_return() -> bool:
	return (
		controlled_entity != null and _respawn_owner != controlled_entity
		and (_can_return_to_checkpoint.is_null() or _can_return_to_checkpoint.call())
	)


func _disconnect_control_exit(entity: Node3D) -> void:
	if not is_instance_valid(entity):
		return
	var exiting: Callable = _on_controlled_entity_exiting.bind(entity)
	if entity.tree_exiting.is_connected(exiting):
		entity.tree_exiting.disconnect(exiting)


func _on_controlled_entity_exiting(entity: Node3D) -> void:
	if controlled_entity == entity or _controlled_player == entity:
		set_controlled_player(null)


# Guard against bypassing health by passing is_death for a living player
## Request respawn for currently controlled entity
## Entity implements its own respawn sequence
func request_respawn(delay: float, target_transform: Transform3D, is_death: bool = false) -> void:
	assert(_respawn.is_valid(), "Controlled entity respawn handler missing in " + name)
	_respawn.call(delay, target_transform, is_death)


func begin_respawn(entity: Node3D, duration: float) -> void:
	if entity == controlled_entity:
		_respawn_owner = entity
		player_respawning.emit(duration)


func arrive_at_respawn(entity: Node3D) -> void:
	if _respawn_owner == entity:
		player_respawn_arrived.emit()


func finish_respawn(entity: Node3D) -> void:
	if _respawn_owner == entity:
		_respawn_owner = null
		player_finished_respawning.emit()


func _on_player_respawning(_duration: float) -> void:
	SaveManager.request_save_block(&"player_respawning")
