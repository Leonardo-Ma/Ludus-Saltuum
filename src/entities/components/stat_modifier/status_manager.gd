@icon("uid://8oobpjog6je2") #five_pointed_star.png
class_name StatusManager
extends Node

## Owns active statuses of one entity and registers their stat modifiers [br]
## Every mutation goes through public calls here, statuses_changed fires once per outermost call [br]
## Observers are notified before effect hooks run, so nested changes from hooks keep observer order

signal statuses_changed
signal status_added(active_status: ActiveStatusEffect)
## Stacks, duration or source changed by reapplication
signal status_changed(active_status: ActiveStatusEffect)
signal status_removed(active_status: ActiveStatusEffect, reason: StatusEffect.RemovalReason)

@export var stats: StatsComponent

@export_category("Statuses")
## Statuses that are permanent/innate (like passives or racial bonuses)
@export var permanent_statuses: Array[StatusEffect] = []
## Statuses applied at startup that remain until removed or cleared with temporary statuses
@export var initial_statuses: Array[StatusEffect] = []

## Keyed by handle, insertion order is application order
var _active_statuses: Dictionary[int, ActiveStatusEffect] = { }
var _next_handle: int = 1
var _mutation_depth: int = 0
var _has_pending_change: bool = false


#region Startup
## Applied in own _ready, so stats include startup statuses once owner is ready [br]
## Siblings earlier in tree still read values without them in their own _ready
func _ready() -> void:
	_begin_mutation()
	for status: StatusEffect in permanent_statuses:
		_apply_startup_status(status, true)
	for status: StatusEffect in initial_statuses:
		_apply_startup_status(status, false)
	_end_mutation()
	_update_processing()


func _apply_startup_status(status: StatusEffect, innate: bool) -> void:
	if status == null:
		return
	assert(status.resource_path.get_extension() == "tres", "status " + name + " must be external .tres attached, not edited in editor inspector")
	var spec: StatusSpec = StatusSpec.new(status)
	spec.make_infinite()
	_apply(spec, innate)
#endregion


#region Application
## Starts status or reapplies it following stack mode of active instance, returns that instance [br]
## Returned instance may already be inactive if an observer or hook removed it
func apply_status(spec: StatusSpec) -> ActiveStatusEffect:
	_begin_mutation()
	var active: ActiveStatusEffect = _apply(spec, false)
	_end_mutation()
	return active


func _apply(spec: StatusSpec, innate: bool) -> ActiveStatusEffect:
	_assert_valid_spec(spec)
	var now: float = GameplayClock.now()
	var existing: ActiveStatusEffect = _find_stackable(spec)
	if existing == null:
		_cancel_conflicting(spec.effect)
		# on_remove hooks of cancelled statuses may have started same status meanwhile
		existing = _find_stackable(spec)
	if existing != null:
		_reapply(existing, spec, now)
		return existing

	var active: ActiveStatusEffect = ActiveStatusEffect.new(_next_handle, spec, now, innate)
	_next_handle += 1
	_active_statuses[active.handle] = active
	if not active.effect.modifiers.is_empty():
		active.modifier_handle = stats.add_modifier_group(active.effect.modifiers, active.stacks)
	_has_pending_change = true
	status_added.emit(active)
	# Observer may have removed it, on_apply after on_remove would never be undone
	if active.is_active:
		active.effect.on_apply(active, self)
	return active


func _reapply(active: ActiveStatusEffect, spec: StatusSpec, now: float) -> void:
	var previous_stacks: int = active.stacks
	if not active.reapply(spec, now):
		return
	if active.modifier_handle != 0 and active.stacks != previous_stacks:
		stats.update_modifier_group(active.modifier_handle, active.stacks)
	_has_pending_change = true
	status_changed.emit(active)


## PER_TARGET shares one instance per id, PER_SOURCE one per id and source
func _find_stackable(spec: StatusSpec) -> ActiveStatusEffect:
	for active: ActiveStatusEffect in _active_statuses.values():
		if active.effect.id != spec.effect.id:
			continue
		assert(
			active.effect == spec.effect,
			"Statuses " + active.effect.resource_path + " and " + spec.effect.resource_path + " share id " + spec.effect.id + " in " + name,
		)
		if active.effect.stacking_scope == StatusEffect.StackingScope.PER_TARGET or active.source_id == spec.source_id:
			return active
	return null


## Other sources of same status are never cancelled by its own tags
func _cancel_conflicting(effect: StatusEffect) -> void:
	if effect.cancels_tags.is_empty():
		return
	_remove_where(
		func(active: ActiveStatusEffect) -> bool:
			return active.effect.id != effect.id and _has_any_tag(active, effect.cancels_tags),
		StatusEffect.RemovalReason.CANCELLED,
	)


func _assert_valid_spec(spec: StatusSpec) -> void:
	assert(spec.effect != null, "Status spec without effect in " + name)
	var effect: StatusEffect = spec.effect
	assert(not effect.id.is_empty(), "Status " + effect.resource_path + " missing id in " + name)
	assert(
		spec.duration_policy == StatusEffect.DurationPolicy.INFINITE or spec.duration > 0.0,
		"Status " + effect.id + " applied with non-positive duration in " + name,
	)
	assert(effect.max_stacks >= 1, "Status " + effect.id + " max_stacks below 1 in " + name)
	assert(
		is_zero_approx(effect.tick_interval) or effect.tick_interval >= StatusEffect.MIN_TICK_INTERVAL,
		"Status " + effect.id + " tick_interval below minimum in " + name,
	)
#endregion


#region Removal
## Ignores instances already removed earlier in same frame (hooks, expiry...)
func remove_status(active: ActiveStatusEffect, reason: StatusEffect.RemovalReason = StatusEffect.RemovalReason.REMOVED) -> void:
	if not active.is_active:
		return
	assert(_active_statuses.get(active.handle) == active, "Status " + active.effect.id + " belongs to another manager than " + name)
	_begin_mutation()
	active.is_active = false
	_active_statuses.erase(active.handle)
	if active.modifier_handle != 0:
		stats.remove_modifier_group(active.modifier_handle)
		active.modifier_handle = 0
	_has_pending_change = true
	status_removed.emit(active, reason)
	active.effect.on_remove(active, self, reason)
	_end_mutation()


## Innate statuses are never removed by tag
func remove_statuses_with_tags(tags: Array[StatusEffect.Tag], reason: StatusEffect.RemovalReason = StatusEffect.RemovalReason.CANCELLED) -> void:
	_remove_where(
		func(active: ActiveStatusEffect) -> bool:
			return _has_any_tag(active, tags),
		reason,
	)


## Keeps innate statuses, initial statuses stay cleared
func clear_temporary_statuses() -> void:
	_remove_where(
		func(_active: ActiveStatusEffect) -> bool:
			return true,
		StatusEffect.RemovalReason.CLEARED,
	)


## Ends level-scoped statuses, keeps innate ones and those with survives_level_exit
func clear_level_statuses() -> void:
	_remove_where(
		func(active: ActiveStatusEffect) -> bool:
			return not active.effect.survives_level_exit,
		StatusEffect.RemovalReason.CLEARED,
	)


## [param predicate] never sees innate statuses
func _remove_where(predicate: Callable, reason: StatusEffect.RemovalReason) -> void:
	_begin_mutation()
	for active: ActiveStatusEffect in _active_statuses.values():
		if active.is_active and not active.is_innate and predicate.call(active):
			remove_status(active, reason)
	_end_mutation()


func _has_any_tag(active: ActiveStatusEffect, tags: Array[StatusEffect.Tag]) -> bool:
	for tag: StatusEffect.Tag in tags:
		if active.effect.tags.has(tag):
			return true
	return false
#endregion


#region Timing
## Disabled ancestor (AI LOD dormancy, inactive chunk...) stops physics step, catching up at once
## keeps readers resuming in same frame (contact resolution...) from seeing statuses expired meanwhile
func _notification(what: int) -> void:
	if what == NOTIFICATION_ENABLED:
		update_timers(GameplayClock.now())


func _physics_process(_delta: float) -> void:
	update_timers(GameplayClock.now())


## Runs due ticks, then expiries, up to [param now] [br]
## Driven by physics step, public for deterministic stepping (tests, future server tick...)
func update_timers(now: float) -> void:
	_begin_mutation()
	for active: ActiveStatusEffect in _active_statuses.values():
		_update_instance_timers(active, now)
		# Hook removed this manager from tree, remaining work belongs to new owner state
		if not is_inside_tree():
			break
	_end_mutation()


## Ticks due at expiry run before removal, limit follows end_time changed by hooks
func _update_instance_timers(active: ActiveStatusEffect, now: float) -> void:
	while active.is_active and active.is_tick_due(minf(now, active.end_time)):
		active.last_tick_time += active.effect.tick_interval
		active.effect.on_tick(active, self)
		if not is_inside_tree():
			return
	if active.is_active and now >= active.end_time:
		remove_status(active, StatusEffect.RemovalReason.EXPIRED)


## Physics step only runs while some status can tick or expire
func _update_processing() -> void:
	var needs_timers: bool = _active_statuses.values().any(
		func(active: ActiveStatusEffect) -> bool:
			return not active.is_infinite() or active.effect.tick_interval > 0.0,
	)
	set_physics_process(needs_timers)
#endregion


#region Change notification
func _begin_mutation() -> void:
	_mutation_depth += 1


func _end_mutation() -> void:
	_mutation_depth -= 1
	if _mutation_depth > 0 or not _has_pending_change:
		return
	_has_pending_change = false
	_update_processing()
	statuses_changed.emit()
#endregion


#region Queries
## Current effects in application order for status displays and other consumers
func get_active_statuses() -> Array[ActiveStatusEffect]:
	return _active_statuses.values()


func has_active_effect(id: StringName) -> bool:
	return _active_statuses.values().any(
		func(active: ActiveStatusEffect) -> bool:
			return active.effect.id == id,
	)


func has_status_tag(tag: StatusEffect.Tag) -> bool:
	return _active_statuses.values().any(
		func(active: ActiveStatusEffect) -> bool:
			return active.effect.tags.has(tag),
	)
#endregion
