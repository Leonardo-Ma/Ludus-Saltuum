class_name PlayerRespawnController
extends RespawnController

## Player respawn sequence and death follow-up

const DEATH_RESPAWN_DELAY: float = 2.0
const DEATH_SCORE_PENALTY: int = 10

## Spawn protection once control returns, avoids instant re-hits at checkpoint
@export var respawn_grace_status: StatusEffect

var _player: PlayerEntity
## Only death respawn revives, player dying during another respawn still plays death sequence
var _revives_on_arrival: bool = false

@onready var _movement: PlayerMovementComponent = %MovementComponent
@onready var _economy: EconomyController = %EconomyController


func initialize() -> void:
	_player = owner
	assert(_player, "PlayerEntity owner missing for " + name)
	assert(_movement and _economy, "Respawn dependencies missing in " + name)
	assert(respawn_grace_status, "Respawn grace status missing in " + name)
	assert(respawn_grace_status.tags.has(StatusEffect.Tag.INVULNERABLE), "Respawn grace status missing INVULNERABLE tag in " + name)


func can_recover() -> bool:
	return _player.state == PlayerEntity.PlayerState.ACTIVE and _player.health.current_health > 0 and not is_respawning()


func get_player() -> PlayerEntity:
	return _player


func get_respawn_transform() -> Transform3D:
	return CheckpointManager.get_respawn_transform()


# Guard against bypassing health, dead player respawns only through on_death_complete()
func respawn(delay: float, target_transform: Transform3D) -> void:
	if _player.health.current_health > 0:
		super(delay, target_transform)


func _get_hold_duration(delay: float) -> float:
	return maxf(delay / 2.0, FADE_DURATION)


func _on_started() -> void:
	_revives_on_arrival = _player.health.current_health <= 0
	_player.velocity = Vector3.ZERO
	_movement.clear_knockback()
	_player.refresh_state()


func _on_arrived(target_transform: Transform3D) -> void:
	_player.velocity = Vector3.ZERO
	_movement.discard_external_motion()
	_player.global_position = target_transform.origin
	_player.global_rotation.y = atan2(target_transform.basis.z.x, target_transform.basis.z.z)
	_player.status_manager.clear_temporary_statuses()
	_movement.reset_stance()

	if _revives_on_arrival and _player.health.current_health <= 0:
		_player.revive()
	# TODO This is needed because parent class unifies disable entity upon death for players and NPCs
	_player.refresh_state()


func _on_finished() -> void:
	_movement.discard_external_motion()
	_movement.enable_movement()
	# Before refresh_state re-enables hurtbox, so overlapping hitboxes meet grace
	_player.status_manager.apply_status(StatusSpec.new(respawn_grace_status))
	_player.refresh_state()


func on_death_complete() -> void:
	if ApplicationStateManager.has_active_run():
		_economy.remove_score(DEATH_SCORE_PENALTY)
		_start_respawn(DEATH_RESPAWN_DELAY, get_respawn_transform())


func finish_load() -> void:
	cancel()
	# Loaded health is set directly, grace from previous session must not carry over
	_player.health.clear_invulnerability()
	_player.velocity = Vector3.ZERO
	_movement.clear_knockback()
	_movement.discard_external_motion()
	_movement.reset_stance()
	_movement.enable_movement()
	_player.refresh_state()
