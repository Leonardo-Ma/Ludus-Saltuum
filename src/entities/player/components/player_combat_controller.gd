class_name PlayerCombatController
extends Node

## Routes player input and health events to combat reactions

var _player: PlayerEntity

@onready var _input: InputController = %InputController
@onready var _movement: PlayerMovementComponent = %PlayerMovementComponent
@onready var _animation: AnimationController = %AnimationController
@onready var _melee: MeleeCombatController = %MeleeCombatController
@onready var _state_controller: PlayerStateController = %PlayerStateController
@onready var _guard: GuardController = %GuardController
@onready var _lifecycle: EntityLifecycleController = %EntityLifecycleController


func initialize() -> void:
	_player = owner
	assert(_player, "PlayerEntity owner missing for " + name)
	assert(_input and _movement, "Input or movement missing in " + name)

	# Receives from input controller, routes accepted attacks through animation controller
	_input.attack_pressed.connect(_on_attack_pressed)
	_input.guard_pressed.connect(_on_guard_pressed)
	_input.guard_released.connect(_guard.cancel)
	_state_controller.control_disabled.connect(_melee.interrupt_attack)
	_state_controller.control_disabled.connect(_guard.cancel)
	_state_controller.local_control_changed.connect(_on_local_control_changed)
	_movement.jumped.connect(_guard.cancel)
	_movement.in_air.connect(_guard.cancel)
	_movement.movement_locked.connect(_guard.cancel)
	_movement.traversal_started.connect(_guard.cancel.unbind(1))
	_lifecycle.disabling.connect(_guard.cancel)
	_lifecycle.reviving.connect(_guard.cancel)

	_player.hurtbox.add_defense_resolver(_guard.resolve_contact)
	_player.health.damaged.connect(_on_damaged_vibration)
	_player.health.died.connect(_movement.disable_movement.bind(INF))


func _on_damaged_vibration(_attack: Attack) -> void:
	if InputDeviceManager.is_gamepad_active():
		Input.start_joy_vibration(InputDeviceManager.get_active_gamepad_id(), 0.5, 0.5, 0.7)


func _on_attack_pressed() -> void:
	if _player.state != PlayerEntity.PlayerState.ACTIVE or _player.is_respawning or _movement.is_movement_locked():
		return
	_animation.set_airborne(not _player.is_on_floor())
	_melee.try_attack(_guard.can_shield_bash())


func _on_guard_pressed() -> void:
	if _state_controller.has_local_control() and _lifecycle.is_alive() and _player.is_on_floor() and not _movement.is_movement_locked():
		_animation.set_airborne(false)
		_guard.try_start()


func _on_local_control_changed(enabled: bool) -> void:
	if not enabled:
		_guard.cancel()
