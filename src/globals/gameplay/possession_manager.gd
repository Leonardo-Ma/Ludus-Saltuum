# TODO Maybe change this to be a controlled to be attached to possible controlled entities?
extends Node

## Tracks body local player possesses (on foot or vehicle) for input routing and presentation [br]
## Re-emits respawn lifecycle of possessed body so presentation reacts without knowing body type

#region Player
signal player_respawning(duration: float)
signal player_respawn_arrived
signal player_finished_respawning

signal controlled_entity_changed(entity: Node3D)
#endregion

var controlled_entity: Node3D = null
var _controlled_player: PlayerEntity
var _respawn_owner: Node3D


func _ready() -> void:
	PlayerEvents.respawn_started.connect(_on_respawn_started)
	PlayerEvents.respawn_arrived.connect(_on_respawn_arrived)
	PlayerEvents.respawn_finished.connect(_on_respawn_finished)


## Hands control to a body driven by player
func set_controlled_entity(entity: Node3D, player: PlayerEntity) -> void:
	assert((entity == null) == (player == null), "Invalid control handoff in " + name)
	_disconnect_control_exit(controlled_entity)
	_disconnect_control_exit(_controlled_player)
	controlled_entity = entity
	_controlled_player = player
	if entity != null:
		entity.tree_exiting.connect(_on_controlled_entity_exiting.bind(entity), CONNECT_ONE_SHOT)
		if player != entity:
			player.tree_exiting.connect(_on_controlled_entity_exiting.bind(player), CONNECT_ONE_SHOT)
	controlled_entity_changed.emit(entity)


## Hands control back to the on-foot player or clears it
func set_controlled_player(player: PlayerEntity) -> void:
	set_controlled_entity(player, player)


## Returns player whose control persists across on-foot and vehicle handoffs
func get_controlled_player() -> PlayerEntity:
	return _controlled_player


func _disconnect_control_exit(entity: Node3D) -> void:
	if not is_instance_valid(entity):
		return
	var exiting: Callable = _on_controlled_entity_exiting.bind(entity)
	if entity.tree_exiting.is_connected(exiting):
		entity.tree_exiting.disconnect(exiting)


func _on_controlled_entity_exiting(entity: Node3D) -> void:
	if controlled_entity == entity or _controlled_player == entity:
		set_controlled_player(null)


#region Possessed body respawn
func _on_respawn_started(body: Node3D, _player: PlayerEntity, duration: float) -> void:
	if body == controlled_entity:
		_respawn_owner = body
		player_respawning.emit(duration)


func _on_respawn_arrived(body: Node3D) -> void:
	if _respawn_owner == body:
		player_respawn_arrived.emit()


func _on_respawn_finished(body: Node3D) -> void:
	if _respawn_owner == body:
		_respawn_owner = null
		player_finished_respawning.emit()
#endregion
