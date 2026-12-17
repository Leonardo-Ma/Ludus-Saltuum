extends ProjectTest

## Verifies stat formula, clamps, stack scaling and coalesced change notification

var _stats: StatsComponent
var _changes: Array[StatModifier.Stat] = []
var _chained_modifiers: Array[StatModifier] = [StatModifier.create(StatModifier.Stat.JUMP_VELOCITY, StatModifier.Operation.ADD, 1.0)]
## Group added by _chain_jump_change() from inside stat_changed, 0 before it runs
var _chained_handle: int = 0


func run_tests() -> void:
	_stats = StatsComponent.new()
	add_child(_stats)
	_stats.stat_changed.connect(
		func(stat: StatModifier.Stat) -> void:
			_changes.append(stat),
	)

	_test_defaults_before_base()
	_test_formula_order()
	_test_clamps()
	_test_stack_scaling()
	_test_caller_array_copied()
	await _test_coalesced_notification()
	await _test_reentrant_notification()

	_stats.free()
	print("StatsComponent test completed.")


func _test_defaults_before_base() -> void:
	assert(is_equal_approx(_stats.get_value(StatModifier.Stat.BODY_SCALE), 1.0), "BODY_SCALE default is not 1 in " + name)
	assert(is_zero_approx(_stats.get_value(StatModifier.Stat.MOVE_SPEED)), "MOVE_SPEED default is not 0 in " + name)


func _test_formula_order() -> void:
	_stats.set_base_value(StatModifier.Stat.MOVE_SPEED, 10.0)
	var modifiers: Array[StatModifier] = [
		StatModifier.create(StatModifier.Stat.MOVE_SPEED, StatModifier.Operation.MULTIPLY, 2.0),
		StatModifier.create(StatModifier.Stat.MOVE_SPEED, StatModifier.Operation.ADD_PERCENT, 0.5),
		StatModifier.create(StatModifier.Stat.MOVE_SPEED, StatModifier.Operation.ADD, 2.0),
	]
	var handle: int = _stats.add_modifier_group(modifiers, 1)
	var value: float = _stats.get_value(StatModifier.Stat.MOVE_SPEED)
	assert(is_equal_approx(value, 36.0), "Expected (10 + 2) * 1.5 * 2 = 36, got %f in %s" % [value, name])
	_stats.remove_modifier_group(handle)
	assert(is_equal_approx(_stats.get_value(StatModifier.Stat.MOVE_SPEED), 10.0), "Removal did not restore base in " + name)


func _test_clamps() -> void:
	var slow: Array[StatModifier] = [StatModifier.create(StatModifier.Stat.MOVE_SPEED, StatModifier.Operation.ADD_PERCENT, -0.6)]
	var first: int = _stats.add_modifier_group(slow, 1)
	var second: int = _stats.add_modifier_group(slow, 1)
	assert(is_zero_approx(_stats.get_value(StatModifier.Stat.MOVE_SPEED)), "Stacked slows inverted speed in " + name)
	_stats.remove_modifier_group(first)
	_stats.remove_modifier_group(second)

	var collapse: Array[StatModifier] = [StatModifier.create(StatModifier.Stat.BODY_SCALE, StatModifier.Operation.MULTIPLY, 0.0)]
	var handle: int = _stats.add_modifier_group(collapse, 1)
	var minimum: float = StatsComponent.MINIMUM_VALUES[StatModifier.Stat.BODY_SCALE]
	assert(is_equal_approx(_stats.get_value(StatModifier.Stat.BODY_SCALE), minimum), "BODY_SCALE fell below minimum in " + name)
	_stats.remove_modifier_group(handle)


func _test_stack_scaling() -> void:
	var flat: StatModifier = StatModifier.create(StatModifier.Stat.MOVE_SPEED, StatModifier.Operation.ADD, 2.0)
	flat.scales_with_stacks = true
	var slow: StatModifier = StatModifier.create(StatModifier.Stat.JUMP_VELOCITY, StatModifier.Operation.MULTIPLY, 0.8)
	slow.scales_with_stacks = true
	_stats.set_base_value(StatModifier.Stat.JUMP_VELOCITY, 10.0)
	var modifiers: Array[StatModifier] = [flat, slow]
	var handle: int = _stats.add_modifier_group(modifiers, 1)
	_stats.update_modifier_group(handle, 3)
	assert(is_equal_approx(_stats.get_value(StatModifier.Stat.MOVE_SPEED), 16.0), "ADD did not scale linearly with stacks in " + name)
	_stats.update_modifier_group(handle, 2)
	var jump: float = _stats.get_value(StatModifier.Stat.JUMP_VELOCITY)
	assert(is_equal_approx(jump, 6.4), "MULTIPLY 0.8 with 2 stacks must compound to 0.64, got %f in %s" % [jump, name])
	_stats.remove_modifier_group(handle)


func _test_caller_array_copied() -> void:
	var base_speed: float = _stats.get_value(StatModifier.Stat.MOVE_SPEED)
	var modifiers: Array[StatModifier] = [StatModifier.create(StatModifier.Stat.MOVE_SPEED, StatModifier.Operation.ADD, 5.0)]
	var handle: int = _stats.add_modifier_group(modifiers, 1)
	modifiers.clear()
	assert(
		is_equal_approx(_stats.get_value(StatModifier.Stat.MOVE_SPEED), base_speed + 5.0),
		"Caller array mutation changed registered group in " + name,
	)
	_stats.remove_modifier_group(handle)
	assert(is_equal_approx(_stats.get_value(StatModifier.Stat.MOVE_SPEED), base_speed), "Removal after caller mutation left stale value in " + name)


func _test_coalesced_notification() -> void:
	# Drain changes queued by earlier synchronous tests
	await get_tree().process_frame
	_changes.clear()

	var grow: Array[StatModifier] = [StatModifier.create(StatModifier.Stat.BODY_SCALE, StatModifier.Operation.MULTIPLY, 10.0)]
	var shrink: Array[StatModifier] = [StatModifier.create(StatModifier.Stat.BODY_SCALE, StatModifier.Operation.MULTIPLY, 0.1)]
	var grow_handle: int = _stats.add_modifier_group(grow, 1)
	# Reading between mutation and flush must not swallow notification
	assert(is_equal_approx(_stats.get_value(StatModifier.Stat.BODY_SCALE), 10.0), "Lazy value stale in " + name)
	await get_tree().process_frame
	assert(_changes.size() == 1 and _changes[0] == StatModifier.Stat.BODY_SCALE, "Expected one BODY_SCALE change, got %s in %s" % [_changes, name])

	_stats.remove_modifier_group(grow_handle)
	var shrink_handle: int = _stats.add_modifier_group(shrink, 1)
	await get_tree().process_frame
	assert(_changes.size() == 2, "Swap emitted %d changes instead of one more in %s" % [_changes.size(), name])

	_stats.remove_modifier_group(shrink_handle)
	shrink_handle = _stats.add_modifier_group(shrink, 1)
	await get_tree().process_frame
	# Touch notifies even when value is back, so listeners that read mid-frame resync
	assert(_changes.size() == 3, "Touched stat with unchanged final value was not notified once in " + name)
	_stats.remove_modifier_group(shrink_handle)


func _test_reentrant_notification() -> void:
	await get_tree().process_frame
	_changes.clear()
	_stats.stat_changed.connect(_chain_jump_change)

	var grow: Array[StatModifier] = [StatModifier.create(StatModifier.Stat.BODY_SCALE, StatModifier.Operation.MULTIPLY, 2.0)]
	var grow_handle: int = _stats.add_modifier_group(grow, 1)
	# Change from listener queues its own flush, which may run in same or next frame
	await get_tree().process_frame
	await get_tree().process_frame
	_stats.stat_changed.disconnect(_chain_jump_change)
	var expected: Array[StatModifier.Stat] = [StatModifier.Stat.BODY_SCALE, StatModifier.Stat.JUMP_VELOCITY]
	assert(_changes == expected, "Change made inside stat_changed was not notified, got %s in %s" % [_changes, name])

	_stats.remove_modifier_group(grow_handle)
	_stats.remove_modifier_group(_chained_handle)


func _chain_jump_change(stat: StatModifier.Stat) -> void:
	if stat == StatModifier.Stat.BODY_SCALE:
		_chained_handle = _stats.add_modifier_group(_chained_modifiers, 1)
