class_name StatsComponent
extends Node

## Owns entity stats as base values plus modifier groups [br]
## Values recompute lazily on read, stat_changed fires once per frame for each touched stat [br]
## Fires even when final value returned to previous one, listeners compare with own state, so values read mid-frame never desync [br]
## Modifier sources (statuses, stance...) keep returned handle to update or remove their group

signal stat_changed(stat: StatModifier.Stat)

## Used until owner component registers its base value
const DEFAULT_BASE_VALUES: Dictionary[StatModifier.Stat, float] = {
	StatModifier.Stat.MOVE_SPEED: 0.0,
	StatModifier.Stat.JUMP_VELOCITY: 0.0,
	StatModifier.Stat.BODY_SCALE: 1.0,
}
## Lowest final values, so stacked slows never invert movement and size never collapses
const MINIMUM_VALUES: Dictionary[StatModifier.Stat, float] = {
	StatModifier.Stat.MOVE_SPEED: 0.0,
	StatModifier.Stat.JUMP_VELOCITY: 0.0,
	StatModifier.Stat.BODY_SCALE: 0.01,
}


class ModifierGroup:
	var modifiers: Array[StatModifier] = []
	var stacks: int = 1


var _base_values: Dictionary[StatModifier.Stat, float] = { }
var _groups: Dictionary[int, ModifierGroup] = { }
## Handle 0 means no group
var _next_handle: int = 1
## Missing entry means stat must be recomputed
var _cached_values: Dictionary[StatModifier.Stat, float] = { }
## Stats touched since last flush
var _changed_stats: Dictionary[StatModifier.Stat, bool] = { }
var _flush_queued: bool = false


#region Base values
func set_base_value(stat: StatModifier.Stat, value: float) -> void:
	_base_values[stat] = value
	_invalidate(stat)
#endregion


#region Modifier groups
## Returns handle for later updates and removal
func add_modifier_group(modifiers: Array[StatModifier], stacks: int) -> int:
	for modifier: StatModifier in modifiers:
		assert(modifier != null, "Null stat modifier in " + name)
		assert(
			modifier.operation != StatModifier.Operation.MULTIPLY or modifier.value >= 0.0,
			"Negative MULTIPLY modifier " + modifier.resource_path + " in " + name,
		)
	assert(stacks >= 1, "Modifier group with %d stacks in %s" % [stacks, name])
	var group: ModifierGroup = ModifierGroup.new()
	# Own copy, so later caller mutation never skips invalidating its stats
	group.modifiers = modifiers.duplicate()
	group.stacks = stacks
	var handle: int = _next_handle
	_next_handle += 1
	_groups[handle] = group
	_invalidate_group(group)
	return handle


func update_modifier_group(handle: int, stacks: int) -> void:
	assert(_groups.has(handle), "Unknown modifier group %d in %s" % [handle, name])
	assert(stacks >= 1, "Modifier group with %d stacks in %s" % [stacks, name])
	var group: ModifierGroup = _groups[handle]
	if group.stacks == stacks:
		return
	group.stacks = stacks
	_invalidate_group(group)


func remove_modifier_group(handle: int) -> void:
	assert(_groups.has(handle), "Unknown modifier group %d in %s" % [handle, name])
	var group: ModifierGroup = _groups[handle]
	_groups.erase(handle)
	_invalidate_group(group)


func _invalidate_group(group: ModifierGroup) -> void:
	for modifier: StatModifier in group.modifiers:
		_invalidate(modifier.stat)
#endregion


#region Evaluation
func get_value(stat: StatModifier.Stat) -> float:
	if not _cached_values.has(stat):
		_cached_values[stat] = _compute_value(stat)
	return _cached_values[stat]


func _compute_value(stat: StatModifier.Stat) -> float:
	var flat: float = DEFAULT_BASE_VALUES[stat]
	if _base_values.has(stat):
		flat = _base_values[stat]
	var percent: float = 0.0
	var multiplier: float = 1.0
	for group: ModifierGroup in _groups.values():
		for modifier: StatModifier in group.modifiers:
			if modifier.stat != stat:
				continue
			var stacked_value: float = modifier.get_stacked_value(group.stacks)
			match modifier.operation:
				StatModifier.Operation.ADD:
					flat += stacked_value
				StatModifier.Operation.ADD_PERCENT:
					percent += stacked_value
				StatModifier.Operation.MULTIPLY:
					multiplier *= stacked_value
	return maxf(flat * maxf(0.0, 1.0 + percent) * multiplier, MINIMUM_VALUES[stat])
#endregion


#region Notification
func _invalidate(stat: StatModifier.Stat) -> void:
	_cached_values.erase(stat)
	_changed_stats[stat] = true
	if not _flush_queued:
		_flush_queued = true
		_flush_signals.call_deferred()


## Listeners may change stats again, those changes queue their own flush
func _flush_signals() -> void:
	_flush_queued = false
	var changed_stats: Dictionary[StatModifier.Stat, bool] = _changed_stats
	_changed_stats = { }
	for stat: StatModifier.Stat in changed_stats:
		stat_changed.emit(stat)
#endregion
