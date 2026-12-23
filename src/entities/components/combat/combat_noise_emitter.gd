class_name CombatNoiseEmitter
extends Node

## Publishes owner's combat stimuli for AI hearing, independent of audio playback
## Loudness multiplies listener hearing range, see PerceptionEvents.emit_noise

@export_category("Loudness")
## Accepted melee swing
@export_range(0.0, 1.0, 0.05, "or_greater") var attack_loudness: float = 1.0
## Unblocked hit, including direct damage
@export_range(0.0, 1.0, 0.05, "or_greater") var hit_loudness: float = 1.0
## Regular block absorbing hit
@export_range(0.0, 1.0, 0.05, "or_greater") var block_loudness: float = 0.75
## Perfect block or projectile deflect
@export_range(0.0, 1.0, 0.05, "or_greater") var deflect_loudness: float = 0.5

@onready var _entity: Node3D = owner
@onready var _hurtbox: Hurtbox = %Hurtbox
@onready var _melee_combat: MeleeCombatController = %MeleeCombatController


func _ready() -> void:
	_hurtbox.hit_resolved.connect(_on_hit_resolved)
	_melee_combat.attack_started.connect(_on_attack_started)


func _on_attack_started() -> void:
	PerceptionEvents.emit_noise(_entity.global_position, attack_loudness, _entity)


## Evaded strikes make no impact, evading skill emits its own noise
func _on_hit_resolved(result: HitResult) -> void:
	if result.outcome == HitResult.Outcome.EVADE:
		return
	PerceptionEvents.emit_noise(_entity.global_position, _get_hit_loudness(result.outcome), _entity)


func _get_hit_loudness(outcome: HitResult.Outcome) -> float:
	match outcome:
		HitResult.Outcome.BLOCK:
			return block_loudness
		HitResult.Outcome.PERFECT_BLOCK, HitResult.Outcome.PROJECTILE_DEFLECT:
			return deflect_loudness
	return hit_loudness
