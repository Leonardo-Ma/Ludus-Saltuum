class_name ActiveStatusEffect
extends RefCounted

## Owns runtime state for one active status effect instance [br]
## Times are GameplayClock seconds, infinite instances end at INF

var handle: int
var effect: StatusEffect
var stacks: int = 1
var start_time: float
var end_time: float
## Last scheduled tick, advanced by tick_interval instead of now so frame timing never drifts schedule
var last_tick_time: float
var source_id: int
## Innate statuses (passives) are always infinite and survive clears
var is_innate: bool
## False once removed, so late callbacks in same frame are ignored
var is_active: bool = true
## StatsComponent group, 0 when effect has no modifiers
var modifier_handle: int = 0

var remaining_time: float:
	get:
		if is_infinite():
			return INF
		return maxf(end_time - GameplayClock.now(), 0.0)

## Full timer span, including extensions, for progress display
var total_duration: float:
	get:
		if is_infinite():
			return INF
		return end_time - start_time


func _init(instance_handle: int, spec: StatusSpec, now: float, innate: bool) -> void:
	handle = instance_handle
	effect = spec.effect
	source_id = spec.source_id
	is_innate = innate
	start_time = now
	end_time = INF if innate or spec.duration_policy == StatusEffect.DurationPolicy.INFINITE else now + spec.duration
	last_tick_time = now


func is_infinite() -> bool:
	return is_inf(end_time)


## First tick happens one interval after application
func is_tick_due(limit: float) -> bool:
	if effect.tick_interval <= 0.0:
		return false
	var elapsed: float = limit - last_tick_time
	return elapsed > effect.tick_interval or is_equal_approx(elapsed, effect.tick_interval)


## Follows stacking rules of existing effect, returns whether anything changed [br]
## Tick schedule is never reset, so repeated applications cannot starve ticks [br]
## Innate instances ignore reapplication, so temporary stacks or sources never survive clears
func reapply(spec: StatusSpec, now: float) -> bool:
	if is_innate or effect.stack_mode == StatusEffect.StackMode.NONE:
		return false

	var previous_stacks: int = stacks
	var previous_start_time: float = start_time
	var previous_end_time: float = end_time
	var previous_source_id: int = source_id
	match effect.stack_mode:
		StatusEffect.StackMode.STACK:
			stacks = mini(stacks + 1, effect.max_stacks)
			_refresh_duration(spec, now)
		StatusEffect.StackMode.REPLACE:
			_refresh_duration(spec, now)
		StatusEffect.StackMode.ADD_DURATION:
			_extend_duration(spec)
	source_id = spec.source_id
	return (stacks != previous_stacks or start_time != previous_start_time or end_time != previous_end_time or source_id != previous_source_id)


## Infinite instances (innate included) never become finite [br]
## Applications ending no later than current end change nothing, so progress display never resets for same end time
func _refresh_duration(spec: StatusSpec, now: float) -> void:
	if is_infinite():
		return
	if spec.duration_policy == StatusEffect.DurationPolicy.INFINITE:
		end_time = INF
		return
	if now + spec.duration <= end_time:
		return
	start_time = now
	end_time = now + spec.duration


func _extend_duration(spec: StatusSpec) -> void:
	if is_infinite():
		return
	if spec.duration_policy == StatusEffect.DurationPolicy.INFINITE:
		end_time = INF
		return
	end_time += spec.duration
