class_name EnemyGuardController
extends Node

## Resolves one defense roll per eligible contact and shows the successful defense cue

@export var cue_timer: Timer
@export var guard_cue: Node3D

## Full horizontal arc supplied by enemy definition
var guard_arc_degrees: float

var _block_chance: float
var _parry_chance: float
var _deflect_chance: float
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

@onready var _fighter: CharacterBody3D = owner
@onready var _animation: AnimationController = %AnimationController
@onready var _lifecycle: EntityLifecycleController = %EntityLifecycleController
@onready var _hurtbox: Hurtbox = %Hurtbox
@onready var _status: StatusManager = %StatusManager


func _ready() -> void:
	assert(_fighter and cue_timer and guard_cue, "Enemy guard dependencies missing in " + name)
	cue_timer.timeout.connect(_clear_cue)
	_hurtbox.hit_resolved.connect(_on_hit_resolved)
	_lifecycle.disabling.connect(_clear_cue)
	_lifecycle.reviving.connect(_clear_cue)


func _exit_tree() -> void:
	_clear_cue()


#region Defense Odds
func configure_odds(block_percent: float, parry_percent: float, deflect_percent: float) -> void:
	_block_chance = clampf(block_percent, 0.0, 100.0)
	_parry_chance = clampf(parry_percent, 0.0, 100.0)
	_deflect_chance = clampf(deflect_percent, 0.0, 100.0)


func set_roll_seed(value: int) -> void:
	_rng.seed = value


## Applies successful guard outcomes before health is changed
func resolve_contact(context: HitContext) -> void:
	if not _can_guard() or not context.can_guard_from(_fighter, guard_arc_degrees):
		return

	var special_chance: float
	var special: HitResult.Outcome
	if context.attack.delivery.approach == HitDelivery.Approach.FROM_SOURCE:
		special_chance = _parry_chance
		special = HitResult.Outcome.PERFECT_BLOCK
	elif context.attack.delivery.can_deflect:
		special_chance = _deflect_chance
		special = HitResult.Outcome.PROJECTILE_DEFLECT

	var defense_chance: float = minf(100.0, special_chance + _block_chance)
	if defense_chance <= 0.0:
		return
	var roll: float = _rng.randf_range(0.0, 100.0)
	if special_chance == 100.0 or roll < special_chance:
		context.avoid_damage(special)
	elif defense_chance == 100.0 or roll < defense_chance:
		context.avoid_damage(HitResult.Outcome.BLOCK)


func _can_guard() -> bool:
	return (
		can_process() and _lifecycle.is_alive() and _fighter.is_on_floor()
		and _animation.can_start_exclusive_action() and not _status.has_status_tag(StatusEffect.Tag.STUN)
	)
#endregion


#region Defense Feedback
func _on_hit_resolved(result: HitResult) -> void:
	match result.outcome:
		HitResult.Outcome.BLOCK, HitResult.Outcome.PERFECT_BLOCK, HitResult.Outcome.PROJECTILE_DEFLECT:
			guard_cue.show()
			cue_timer.start()


func _clear_cue() -> void:
	cue_timer.stop()
	guard_cue.hide()
#endregion
