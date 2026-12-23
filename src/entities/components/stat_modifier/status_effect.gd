@icon("uid://b2ggug31fd52y") # star.png
class_name StatusEffect
extends Resource

## Status definition shared by every entity it is applied to, never mutated at runtime [br]
## Plain stat changes need only modifiers, subclasses override hooks for custom gameplay (damage over time...)

enum StackMode {
	NONE = 0, ## Cannot stack, application is ignored if present
	STACK = 1, ## Adds a new stack (up to max_stacks), refreshes duration
	REPLACE = 2, ## Refreshes duration to maximum
	ADD_DURATION = 3, ## Extends existing time
}

enum StatusType {
	BUFF = 0,
	DEBUFF = 1,
	NEUTRAL = 2,
}

enum DurationPolicy {
	HAS_DURATION = 0,
	INFINITE = 1,
}

## Which applications share one active instance
enum StackingScope {
	PER_TARGET = 0, ## One instance per target, latest source owns it
	PER_SOURCE = 1, ## One instance per source (two mages each keep own burn...)
}

enum RemovalReason {
	EXPIRED = 0,
	REMOVED = 1, ## Explicit removal by gameplay code
	CANCELLED = 2, ## Removed by cancels_tags of newly applied status
	CLEARED = 3, ## Temporary statuses cleared (respawn / load / chunk exit...)
}

## Groups statuses for cancellation and queries, stored as int in resources, never renumber
enum Tag {
	SIZE = 0, ## Changes body size (gigantify and shrink...)
	STUN = 1, ## Entity cannot attack or defend or move by itself
	EVADING = 2, ## Delivered attacks pass through without contact effects (dash i-frames...)
	INVULNERABLE = 3, ## Health rejects damage except hitkill and piercing attacks (hit recovery and respawn grace...)
}

## Smallest non-zero tick interval, prevents tick floods per physics step
const MIN_TICK_INTERVAL: float = 0.05

## Persistent identity, never rename or reuse
@export var id: StringName
@export var type: StatusType = StatusType.NEUTRAL

@export_category("Duration")
@export var duration_policy: DurationPolicy = DurationPolicy.HAS_DURATION
## Used unless application overrides it, ignored when INFINITE
@export_range(0.01, 3600.0, 0.01, "suffix:s") var default_duration: float = 10.0
## Kept when player exits level, for combat windows instead of level-scoped power-ups (hit recovery, respawn grace, dash i-frames...)
@export var survives_level_exit: bool = false

@export_category("Stacking")
@export var stack_mode: StackMode = StackMode.REPLACE
@export_range(1, 99) var max_stacks: int = 1
@export var stacking_scope: StackingScope = StackingScope.PER_TARGET
## Seconds between on_tick calls, 0 disables ticking
@export_range(0.0, 60.0, 0.05, "suffix:s") var tick_interval: float = 0.0

@export_category("Effects")
@export var modifiers: Array[StatModifier] = []
## Optional tags
@export var tags: Array[Tag] = []
## Active statuses with any of these tags are cancelled when this status starts (gigantify and shrink...)
@export var cancels_tags: Array[Tag] = []

@export_category("Presentation")
## Optional icon for active status displays
@export var hud_icon: Texture2D
## Optional visuals while active
@export var cue: StatusCue


#region Optional functions to be overridden
# Hooks run after observers were notified, nested applications or removals from hooks are allowed

## Applies only once (a temporary buff or debuff) [br]
## Startup statuses run it during StatusManager _ready, siblings later in tree are not ready yet
func on_apply(_active_status: ActiveStatusEffect, _manager: StatusManager) -> void:
	pass


## When status runs out or is removed
func on_remove(_active_status: ActiveStatusEffect, _manager: StatusManager, _reason: RemovalReason) -> void:
	pass


## Applies each interval on loop (damage over time (dot), heal over time(hot))
func on_tick(_active_status: ActiveStatusEffect, _manager: StatusManager) -> void:
	pass

# TODO Dynamic status application, when a certain actions happens, used in conditional status (thorns, life steal) [br]
# Needs event dispatch from HealthComponent signals through StatusManager

#endregion
