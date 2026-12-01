class_name PlayerCombatController
extends Node

## Routes player input and health events to combat reactions

var _player: PlayerEntity

@onready var _input: InputController = %InputController
@onready var _movement: PlayerMovementComponent = %PlayerMovementComponent
@onready var _animation: AnimationController = %AnimationController
@onready var _melee: MeleeCombatController = %MeleeCombatController
@onready var _state_controller: PlayerStateController = %PlayerStateController


func initialize() -> void:
	_player = owner
	assert(_player, "PlayerEntity owner missing for " + name)
	assert(_input and _movement, "Input or movement missing in " + name)

	# Receives from input controller, routes accepted attacks through animation controller
	_input.attack_pressed.connect(_on_attack_pressed)
	_state_controller.control_disabled.connect(_melee.interrupt_attack)

	_player.health.damaged.connect(_on_damaged_vibration)
	_player.health.died.connect(_movement.disable_movement.bind(INF))


func _on_damaged_vibration(_attack: Attack) -> void:
	# TODO Change the gamepad index to the current player gamepad?
	Input.start_joy_vibration(0, 0.5, 0.5, 0.7)


func _on_attack_pressed() -> void:
	if _player.state != PlayerEntity.PlayerState.ACTIVE or _player.is_respawning:
		return
	_animation.set_airborne(not _player.is_on_floor())
	_melee.try_attack()
