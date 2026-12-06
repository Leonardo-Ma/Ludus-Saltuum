class_name MeleeCombatController
extends Node

## Holds the accepted melee attack and exposes its damage during authored contact windows

## Emitted after a swing is accepted and consumes its cooldown
signal attack_started

## Ground collision shape selected by attack clips
@export var ground_shape: CollisionShape3D
## Optional collision shape for airborne melee
@export var airborne_shape: CollisionShape3D

var _active_attack: Attack
var _contact_shape: CollisionShape3D

@onready var _animation: AnimationController = %AnimationController
@onready var _attack_component: AttackComponent = %AttackComponent
@onready var _hitbox: Hitbox = %Hitbox
@onready var _lifecycle: EntityLifecycleController = %EntityLifecycleController


func _ready() -> void:
	assert(ground_shape and ground_shape.shape and ground_shape.disabled, "Invalid ground melee shape in " + name)
	assert(not airborne_shape or (airborne_shape.shape and airborne_shape.disabled), "Invalid airborne melee shape in " + name)
	_animation.action_finished.connect(_on_action_ended)
	_animation.action_interrupted.connect(_on_action_ended)
	_lifecycle.disabling.connect(interrupt_attack)
	_lifecycle.reviving.connect(_on_reviving)


## Captures the effective attack when its animation accepts a swing
func try_attack() -> bool:
	if not can_process() or not _lifecycle.is_alive() or not _attack_component.can_attack():
		return false
	var attack: Attack = _attack_component.get_effective_attack()
	if not _animation.request_action(AnimKeys.MELEE, attack.rate):
		return false

	_active_attack = attack
	_attack_component.start_cooldown(attack.rate)
	attack_started.emit()
	return true


## Cancels windup, contact, or recovery while preserving attack cooldown
func interrupt_attack() -> void:
	_animation.abort_action(AnimKeys.MELEE)


## Called by animation keys when an accepted attack reaches contact
## Jump chop keys select their airborne collision shape
func open_attack_window(airborne: bool = false) -> void:
	if not _active_attack or _contact_shape:
		return
	var attacker: AggressiveEntity = owner
	var delivered_attack: Attack = _active_attack.with_delivery(HitDelivery.Approach.FROM_SOURCE, attacker)
	_contact_shape = airborne_shape if airborne else ground_shape
	_hitbox.attack = delivered_attack
	_contact_shape.set_deferred(&"disabled", false)


## Closes contact at its animation key or when a blend or interruption skips that key
func close_attack_window() -> void:
	if not _contact_shape:
		return
	_hitbox.attack = null
	_contact_shape.set_deferred(&"disabled", true)
	_contact_shape = null


func _on_action_ended(action_id: StringName) -> void:
	if action_id == AnimKeys.MELEE:
		_active_attack = null
		close_attack_window()


func _on_reviving() -> void:
	interrupt_attack()
	_attack_component.reset_cooldown()
