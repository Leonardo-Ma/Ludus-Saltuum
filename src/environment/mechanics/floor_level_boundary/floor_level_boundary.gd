extends Area3D

## Tracks the controlled body, damages falling players and recovers players and vehicles

const FALL_RECOVERY_DELAY: float = 2.0

# TODO Check if this is best approach
@export var attack: Attack
## Distance below the current checkpoint where fall recovery starts
@export var fall_margin: float = 30.0

## Entity to be followed for fall boundary tracking; set via controlled_entity_changed
var target: Node3D


func _ready() -> void:
	assert(attack, "Fall attack missing in " + name)
	set_physics_process(false)
	body_entered.connect(_on_body_entered)
	CheckpointManager.checkpoint_activated.connect(_on_checkpoint_changed)
	CheckpointManager.checkpoint_loaded.connect(_on_checkpoint_changed)
	CheckpointManager.checkpoint_cleared.connect(_refresh_height)
	ChunkManager.chunk_recycled.connect(_on_chunk_recycled)
	ChunkManager.level_loaded.connect(_refresh_height)
	ControlledEntityEvents.controlled_entity_changed.connect(_on_controlled_entity_changed)
	if ControlledEntityEvents.controlled_entity != null:
		_on_controlled_entity_changed(ControlledEntityEvents.controlled_entity)


func _physics_process(_delta: float) -> void:
	assert(target, "Target missing in " + name)

	global_position.x = target.global_position.x
	global_position.z = target.global_position.z
	# Small or fast bodies can pass through the overlap shape in one physics step
	if target.global_position.y <= global_position.y:
		_try_recover_target()


func _refresh_height() -> void:
	# Use the authored spawn before any checkpoints exist
	_on_checkpoint_changed(CheckpointManager.get_respawn_position())


func _on_checkpoint_changed(checkpoint_position: Vector3) -> void:
	global_position.y = checkpoint_position.y - fall_margin


func _on_chunk_recycled(_chunk: LevelChunk) -> void:
	if not CheckpointManager.has_active_checkpoint():
		_refresh_height()


func _on_controlled_entity_changed(entity: Node3D) -> void:
	target = entity
	if target != null:
		_refresh_height()
	set_physics_process(target != null)


func _on_body_entered(body: Node3D) -> void:
	_recover_body.call_deferred(body)


func _recover_body(body: Node3D) -> void:
	if body == target and is_instance_valid(body):
		_try_recover_target()
	elif body is PlayerCar:
		# TODO Verify that pushed cars can always recover before they softlock a route
		var car: PlayerCar = body
		car.recover_unattended()


func _try_recover_target() -> void:
	if not ControlledEntityEvents.can_request_recovery():
		return
	if target is PlayerEntity:
		var player: PlayerEntity = target
		player.health.take_damage(attack)
		if player.health.current_health <= 0:
			return
	ControlledEntityEvents.request_respawn(FALL_RECOVERY_DELAY, CheckpointManager.get_respawn_transform())
