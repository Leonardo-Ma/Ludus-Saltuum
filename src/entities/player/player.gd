class_name PlayerEntity
extends AggressiveEntity

## Emitted before locomotion reads input and applies gravity
signal motion_preparing(delta: float)
## Emitted after movement and external forces update velocity, before collision resolution
signal velocity_prepared(delta: float)
## Emitted after velocity modifiers, immediately before collision resolution
signal motion_resolving(delta: float, external_velocity: Vector3)
## Emitted when this step's floor and slide collision results are available
signal motion_resolved

enum PlayerState {
	INACTIVE = 0, ## Not playing (menus)
	ACTIVE = 1,
	IN_VEHICLE = 2,
}

var state: PlayerState:
	get:
		return _player_state_controller.state

var is_respawning: bool:
	get:
		return _player_respawn_controller.is_respawning()

@onready var starting_transform: Transform3D = global_transform

@onready var _movement: PlayerMovementComponent = %PlayerMovementComponent
@onready var _player_combat_controller: PlayerCombatController = %PlayerCombatController
@onready var _player_state_controller: PlayerStateController = %PlayerStateController
@onready var _player_respawn_controller: PlayerRespawnController = %PlayerRespawnController


func _child_ready() -> void:
	add_to_group(Groups.PLAYERS)
	var player_save_controller: PlayerSaveController = %PlayerSaveController
	assert(player_save_controller, "Player save controller missing for " + name)
	var appearance: PlayerAppearance = %PlayerAppearance
	assert(appearance, "Appearance skills missing for " + name)
	var skills: SkillsController = %SkillsController
	assert(skills, "Skills missing for " + name)

	PossessionManager.player_spawning.emit(self)

	_player_combat_controller.initialize()
	_player_respawn_controller.initialize()
	hurtbox.hit_resolved.connect(_on_hit_resolved)
	_lifecycle.disabling.connect(_movement.clear_knockback)
	_lifecycle.reviving.connect(_movement.clear_knockback)
	# Death animation owns scale until revive restores it
	var size: BodySizeController = %BodySizeController
	_lifecycle.dying.connect(size.suspend)
	_lifecycle.revived.connect(size.resume)
	size.resize_started.connect(_damage_feedback.play_size_change_blink)
	appearance.initialize()
	skills.initialize()
	_player_state_controller.initialize()

	PossessionManager.player_finished_spawning.emit(self)


#region Movement
func _physics_process(delta: float) -> void:
	assert(_movement, "PlayerMovementComponent missing in " + name)

	motion_preparing.emit(delta)
	_movement.move(delta)

	var external_velocity: Vector3 = _movement.consume_external_velocity()
	velocity += external_velocity
	velocity_prepared.emit(delta)
	motion_resolving.emit(delta, external_velocity)

	_movement.apply_knockback_to_motion(external_velocity)
	_movement.slide_body()
	_movement.finish_knockback_step(delta)
	motion_resolved.emit()

	var push_force: float = _movement.get_speed() * 0.1
	for index: int in get_slide_collision_count():
		_push_rigid_body(get_slide_collision(index), push_force)
#endregion


#region State and recovery
func respawn(delay: float, target_transform: Transform3D, is_death: bool = false) -> void:
	_player_respawn_controller.respawn(delay, target_transform, is_death)


## Reports whether this body can accept fall recovery or manual checkpoint return
func can_recover() -> bool:
	return state == PlayerState.ACTIVE and health.current_health > 0


# TODO Maybe change this to a signal based to decouple?
## Re-applies when unchanged, respawn relies on it to undo disable_entity()
func set_state(new_state: PlayerState) -> void:
	_player_state_controller.set_state(new_state)


func refresh_state() -> void:
	_player_state_controller.refresh_state()


func finish_load() -> void:
	_player_respawn_controller.finish_load()


func _on_death_complete() -> void:
	_player_respawn_controller.on_death_complete()


func _on_dying() -> void:
	refresh_state()
#endregion


#region Combat
func _on_hit_resolved(result: HitResult) -> void:
	if state == PlayerState.ACTIVE and not is_respawning and _lifecycle.is_alive():
		_movement.apply_knockback(result.knockback_velocity)
#endregion
