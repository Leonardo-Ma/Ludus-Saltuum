class_name MeleeCombatController
extends Node

## Holds the accepted melee attack and exposes its damage during authored contact windows

## Emitted after a swing is accepted and consumes its cooldown
signal attack_started
## Emitted when defender perfect blocks current swing, parrying it, after attack parried status reached swinger
signal swing_parried(defender: Node3D, attack: Attack)

const BLOCK_ATTACK_DAMAGE_MULTIPLIER: float = 0.5

## Ground collision shape selected by attack clips
@export var ground_shape: CollisionShape3D
## Optional collision shape for airborne melee
@export var airborne_shape: CollisionShape3D
## Optional shield attack shape
@export var block_attack_shape: CollisionShape3D
## Optional, announces accepted swings until their contact closes so defenders react before it
@export var threat_zone: ThreatZone

var _active_attack: Attack
var _active_action: AnimKeys.Action = AnimKeys.Action.UNDEFINED
var _committed: bool = false
var _contact_shape: CollisionShape3D
var _swing_contacts: Dictionary[int, bool] = { }

@onready var _animation: AnimationController = %AnimationController
@onready var _attack_component: AttackComponent = %AttackComponent
@onready var _hitbox: Hitbox = %Hitbox
@onready var _lifecycle: EntityLifecycleController = %EntityLifecycleController
@onready var _status: StatusManager = %StatusManager


func _ready() -> void:
	assert(ground_shape and ground_shape.shape and ground_shape.disabled, "Invalid ground melee shape in " + name)
	assert(not airborne_shape or (airborne_shape.shape and airborne_shape.disabled), "Invalid airborne melee shape in " + name)
	assert(not block_attack_shape or (block_attack_shape.shape and block_attack_shape.disabled), "Invalid block attack shape in " + name)
	_animation.action_finished.connect(_on_action_ended)
	_animation.action_interrupted.connect(_on_action_ended)
	_lifecycle.disabling.connect(interrupt_attack)
	_lifecycle.reviving.connect(_on_reviving)


#region Attack Lifecycle
## Captures the effective attack when its animation accepts a swing, refused while any STUN-tagged status is active
func try_attack(shield_bash: bool = false) -> bool:
	if not can_process() or not _lifecycle.is_alive() or not _attack_component.can_attack():
		return false
	if _status.has_status_tag(StatusEffect.Tag.STUN):
		return false
	var action: AnimKeys.Action = AnimKeys.Action.BLOCK_ATTACK if shield_bash else AnimKeys.Action.MELEE
	assert(action != AnimKeys.Action.BLOCK_ATTACK or block_attack_shape, "Block attack shape missing in " + name)
	var attack: Attack = _attack_component.get_effective_attack()
	if not _animation.request_action(action, attack.rate):
		return false

	_active_attack = attack
	_active_action = action
	_committed = true
	_attack_component.start_cooldown()
	if threat_zone:
		var attacker: AggressiveEntity = owner
		threat_zone.start(attack.with_delivery(HitDelivery.Approach.FROM_SOURCE, attacker))
	attack_started.emit()
	return true


## True from accepted swing until its contact closes, recovery after that is no commitment
func is_committed() -> bool:
	return _committed


## Cancels windup, contact, or recovery while preserving attack cooldown
func interrupt_attack() -> void:
	_finish_attack()
	_animation.abort_action(AnimKeys.Action.MELEE)
	_animation.abort_action(AnimKeys.Action.BLOCK_ATTACK)


func _on_reviving() -> void:
	interrupt_attack()
	_attack_component.reset_cooldown()
#endregion


#region Attack Contact
## Called by animation keys when an accepted attack reaches contact
## Jump chop keys select their airborne collision shape
func open_attack_window(airborne: bool = false) -> void:
	if not _active_attack or _contact_shape:
		return
	var attacker: AggressiveEntity = owner
	var delivered_attack: Attack = _active_attack.with_delivery(HitDelivery.Approach.FROM_SOURCE, attacker)
	delivered_attack.delivery.target_filter = _register_swing_contact
	delivered_attack.delivery.contact_resolved.connect(_on_swing_contact_resolved)
	_contact_shape = airborne_shape if airborne else ground_shape
	if _active_action == AnimKeys.Action.BLOCK_ATTACK:
		_contact_shape = block_attack_shape
		delivered_attack.damage = roundi(delivered_attack.damage * BLOCK_ATTACK_DAMAGE_MULTIPLIER)
	_hitbox.attack = delivered_attack
	_contact_shape.set_deferred(&"disabled", false)


## Closes contact at its animation key or when a blend or interruption skips that key
func close_attack_window() -> void:
	_committed = false
	if threat_zone:
		threat_zone.end()
	if not _contact_shape:
		return
	_hitbox.attack = null
	_contact_shape.set_deferred(&"disabled", true)
	_contact_shape = null


func _register_swing_contact(defender: Node3D) -> bool:
	var defender_id: int = defender.get_instance_id()
	if _swing_contacts.has(defender_id):
		return false
	_swing_contacts[defender_id] = true
	return true


## Health may reject accepted contact, which reports null result
func _on_swing_contact_resolved(defender: Node3D, result: HitResult) -> void:
	if result == null or result.outcome != HitResult.Outcome.PERFECT_BLOCK:
		return
	_apply_parried_status(defender, result.attack)
	swing_parried.emit(defender, result.attack)


func _apply_parried_status(defender: Node3D, attack: Attack) -> void:
	if attack.parried_status == null or not _lifecycle.is_alive():
		return
	var spec: StatusSpec = StatusSpec.new(attack.parried_status)
	if attack.override_parried_duration:
		spec.override_duration(attack.parried_duration)
	spec.source_id = defender.get_instance_id()
	_status.apply_status(spec)


func _on_action_ended(action: AnimKeys.Action) -> void:
	if action == _active_action:
		_finish_attack()


func _finish_attack() -> void:
	_active_attack = null
	_active_action = AnimKeys.Action.UNDEFINED
	close_attack_window()
	_swing_contacts.clear()


func _exit_tree() -> void:
	_finish_attack()
#endregion
