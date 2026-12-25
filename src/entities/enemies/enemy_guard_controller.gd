class_name EnemyGuardController
extends Node

## Reads strikes announced to its ThreatSensor, raises guard before contact and defends contacts it covers [br]
## Defense is rolled once per strike, so pose and parry cue telegraph it. Guard raised with shield blocks every contact it covers,
## while parry or deflect needs no shield and only stops strike that rolled it [br]
## Own swing or cast is never cancelled before its contact or shot, only its recovery

## Emitted before guard pose is requested, owner stops actions holding body layers (attack recovery...)
signal guard_raising

enum Defense {
	NONE = 0,
	BLOCK = 1,
	## Perfect blocks melee swing or deflects deflectable projectile, then falls back to block if holding shield
	PARRY = 2,
}

## Shown while parry or deflect is armed
@export var guard_cue: Node3D

## Full horizontal arc supplied by enemy definition
var guard_arc_degrees: float
## Required for blocking
var has_shield: bool = false

var _block_chance: float
var _parry_chance: float
var _deflect_chance: float
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Defense per announced strike, kept until strike is spent so leaving and re-entering it never rolls again
var _rolls: Dictionary[ThreatZone, Defense] = { }
## Covered threats keeping guard raised
var _held_threats: Dictionary[ThreatZone, bool] = { }

@onready var _fighter: CharacterBody3D = owner
@onready var _animation: AnimationController = %AnimationController
@onready var _lifecycle: EntityLifecycleController = %EntityLifecycleController
@onready var _status: StatusManager = %StatusManager
@onready var _threat_sensor: ThreatSensor = %ThreatSensor
@onready var _melee: MeleeCombatController = %MeleeCombatController
@onready var _cast: CastController = %CastController


func _ready() -> void:
	assert(_fighter and guard_cue, "Enemy guard dependencies missing in " + name)
	_threat_sensor.threat_started.connect(_on_threat_started)
	_threat_sensor.threat_ended.connect(_on_threat_ended)
	_animation.action_interrupted.connect(_on_action_interrupted)
	_lifecycle.disabling.connect(_lower_guard)
	_lifecycle.reviving.connect(_lower_guard)
	set_physics_process(false)


func _exit_tree() -> void:
	_lower_guard()


## Runs only while threatened. Turning, landing, stun end or finished commitment can make unanswered threat guardable
func _physics_process(_delta: float) -> void:
	for threat: ThreatZone in _threat_sensor.get_threats():
		_react_to_threat(threat)


#region Defense Odds
func configure_odds(block_percent: float, parry_percent: float, deflect_percent: float) -> void:
	_block_chance = clampf(block_percent, 0.0, 100.0)
	_parry_chance = clampf(parry_percent, 0.0, 100.0)
	_deflect_chance = clampf(deflect_percent, 0.0, 100.0)


func set_roll_seed(value: int) -> void:
	_rng.seed = value


## Parry odds apply to melee and deflect odds to projectiles
func _roll_defense(delivery: HitDelivery) -> Defense:
	var special_chance: float
	if delivery.approach == HitDelivery.Approach.FROM_SOURCE:
		special_chance = _parry_chance
	elif delivery.can_deflect:
		special_chance = _deflect_chance

	var block_chance: float = _block_chance if has_shield else 0.0
	var defense_chance: float = minf(100.0, special_chance + block_chance)
	if defense_chance <= 0.0:
		return Defense.NONE
	var roll: float = _rng.randf_range(0.0, 100.0)
	if special_chance == 100.0 or roll < special_chance:
		return Defense.PARRY
	if defense_chance == 100.0 or roll < defense_chance:
		return Defense.BLOCK
	return Defense.NONE
#endregion


#region Guard Stance
func _on_threat_started(threat: ThreatZone) -> void:
	set_physics_process(true)
	_react_to_threat(threat)


func _on_threat_ended(threat: ThreatZone) -> void:
	set_physics_process(not _threat_sensor.get_threats().is_empty())
	if not _held_threats.erase(threat):
		return
	if _held_threats.is_empty():
		_lower_guard()
	else:
		_refresh_cue()


func _react_to_threat(threat: ThreatZone) -> void:
	if _held_threats.has(threat) or not _can_guard_against(threat):
		return
	if not _rolls.has(threat):
		_rolls[threat] = _roll_defense(threat.get_attack().delivery)
		threat.ended.connect(_forget_roll.bind(threat), CONNECT_ONE_SHOT)
	if _rolls[threat] == Defense.NONE or (_held_threats.is_empty() and not _raise_guard()):
		return
	_held_threats[threat] = true
	_refresh_cue()


func _can_guard_against(threat: ThreatZone) -> bool:
	if _rolls.get(threat, Defense.BLOCK) == Defense.NONE or _melee.is_committed() or _cast.is_winding_up():
		return false
	if not can_process() or not _lifecycle.is_alive() or not _fighter.is_on_floor() or _status.has_status_tag(StatusEffect.Tag.STUN):
		return false
	# Same coverage rule as contact, so guard only rises against strikes it can stop
	return (HitContext.new(threat.get_attack()).can_guard_from(_fighter, guard_arc_degrees) and not threat.is_obstructed(_fighter.global_position))


func _raise_guard() -> bool:
	guard_raising.emit()
	return _animation.request_action(AnimKeys.Action.GUARD)


func _forget_roll(threat: ThreatZone) -> void:
	_rolls.erase(threat)


## Clears held threats even when guard pose was not running
func _lower_guard() -> void:
	_animation.abort_action(AnimKeys.Action.GUARD)
	_release_threats()


func _on_action_interrupted(action: AnimKeys.Action) -> void:
	if action == AnimKeys.Action.GUARD:
		_release_threats()


func _release_threats() -> void:
	_held_threats.clear()
	_refresh_cue()


func _refresh_cue() -> void:
	guard_cue.visible = _held_threats.keys().any(
		func(threat: ThreatZone) -> bool:
			return _rolls[threat] == Defense.PARRY,
	)
#endregion


#region Contact Defense
## Applies raised guard outcome before health is changed
func resolve_contact(context: HitContext) -> void:
	if _held_threats.is_empty() or not _fighter.is_on_floor() or not context.can_guard_from(_fighter, guard_arc_degrees):
		return
	var delivery: HitDelivery = context.attack.delivery
	var is_melee: bool = delivery.approach == HitDelivery.Approach.FROM_SOURCE
	# Projectile touching world in same step can no longer be deflected
	if (is_melee or delivery.can_deflect) and _spend_parry(context.attack):
		context.avoid_damage(HitResult.Outcome.PERFECT_BLOCK if is_melee else HitResult.Outcome.PROJECTILE_DEFLECT)
	elif has_shield:
		context.avoid_damage(HitResult.Outcome.BLOCK)


func _spend_parry(attack: Attack) -> bool:
	for threat: ThreatZone in _held_threats:
		if _rolls[threat] == Defense.PARRY and threat.delivers(attack):
			_rolls[threat] = Defense.BLOCK
			_refresh_cue()
			return true
	return false
#endregion
