extends ProjectTest

## Verifies StatusManager stacking, scopes, cancellation, signal order and timers [br]
## Synchronous, so GameplayClock stays still and update_timers() drives time

const SPEED_UP: StatusEffect = preload("uid://62y38laatth2") # speed_up.tres
const JUMP_UP: StatusEffect = preload("uid://c83km0rbkiout") # jump_up.tres
const DURATION: float = 5.0


## Applies follow_up from on_apply and counts ticks, optionally removing itself on first tick [br]
## Applies follow_up_on_remove from on_remove, extends end_time once by extend_on_first_tick
class ScriptedStatus:
	extends StatusEffect

	var follow_up: StatusEffect
	var follow_up_on_remove: StatusEffect
	var remove_on_tick: bool = false
	var extend_on_first_tick: float = 0.0
	var hook_log: Array[String] = []
	var tick_count: int = 0


	func on_apply(active_status: ActiveStatusEffect, manager: StatusManager) -> void:
		hook_log.append("hook:" + active_status.effect.id)
		if follow_up != null:
			manager.apply_status(StatusSpec.new(follow_up))


	func on_remove(_active_status: ActiveStatusEffect, manager: StatusManager, _reason: StatusEffect.RemovalReason) -> void:
		if follow_up_on_remove != null:
			manager.apply_status(StatusSpec.new(follow_up_on_remove))


	func on_tick(active_status: ActiveStatusEffect, manager: StatusManager) -> void:
		tick_count += 1
		if tick_count == 1:
			active_status.end_time += extend_on_first_tick
		if remove_on_tick:
			manager.remove_status(active_status)


var _stats: StatsComponent
var _manager: StatusManager
var _changed_count: int = 0
var _removal_reasons: Array[StatusEffect.RemovalReason] = []
var _now: float


func run_tests() -> void:
	_test_stack_modes()
	_test_infinite_guards()
	_test_scopes()
	_test_cancellation()
	_test_signal_order()
	_test_removal()
	_test_tag_removal()
	_test_ticks()
	print("StatusManager test completed.")


#region Fixture
func _setup(permanent: Array[StatusEffect] = [], initial: Array[StatusEffect] = []) -> void:
	_stats = StatsComponent.new()
	_manager = StatusManager.new()
	_manager.stats = _stats
	_manager.permanent_statuses = permanent
	_manager.initial_statuses = initial
	add_child(_stats)
	add_child(_manager)
	_changed_count = 0
	_removal_reasons.clear()
	_manager.statuses_changed.connect(
		func() -> void:
			_changed_count += 1,
	)
	_manager.status_removed.connect(
		func(_active: ActiveStatusEffect, reason: StatusEffect.RemovalReason) -> void:
			_removal_reasons.append(reason),
	)
	_now = GameplayClock.now()


func _teardown() -> void:
	_manager.free()
	_stats.free()


func _make_effect(id: StringName, stack_mode: StatusEffect.StackMode) -> ScriptedStatus:
	var effect: ScriptedStatus = ScriptedStatus.new()
	effect.id = id
	effect.stack_mode = stack_mode
	effect.max_stacks = 2
	effect.default_duration = DURATION
	return effect


func _apply(effect: StatusEffect, source_id: int = 0) -> ActiveStatusEffect:
	var spec: StatusSpec = StatusSpec.new(effect)
	spec.source_id = source_id
	_manager.apply_status(spec)
	return _find(effect.id)


func _find(id: StringName) -> ActiveStatusEffect:
	for active: ActiveStatusEffect in _manager.get_active_statuses():
		if active.effect.id == id:
			return active
	return null


func _count(id: StringName) -> int:
	var count: int = 0
	for active: ActiveStatusEffect in _manager.get_active_statuses():
		if active.effect.id == id:
			count += 1
	return count


## Moves instance timers back, as if [param seconds] already passed
func _age(active: ActiveStatusEffect, seconds: float) -> void:
	active.start_time -= seconds
	active.end_time -= seconds
	active.last_tick_time -= seconds


func _removed_once_with(reason: StatusEffect.RemovalReason) -> bool:
	return _removal_reasons.size() == 1 and _removal_reasons[0] == reason
#endregion


#region Stacking
func _test_stack_modes() -> void:
	_setup()
	var ignored: StatusEffect = _make_effect(&"ignored", StatusEffect.StackMode.NONE)
	_apply(ignored)
	_apply(ignored)
	assert(_changed_count == 1, "NONE reapplication emitted statuses_changed in " + name)

	var stacking: StatusEffect = _make_effect(&"stacking", StatusEffect.StackMode.STACK)
	var flat: StatModifier = StatModifier.create(StatModifier.Stat.MOVE_SPEED, StatModifier.Operation.ADD, 1.0)
	flat.scales_with_stacks = true
	stacking.modifiers = [flat]
	var stacked: ActiveStatusEffect = _apply(stacking)
	_age(stacked, 3.0)
	_apply(stacking)
	_apply(stacking)
	assert(stacked.stacks == 2, "STACK exceeded max_stacks in " + name)
	assert(is_equal_approx(stacked.end_time, _now + DURATION), "STACK did not refresh duration in " + name)
	assert(is_equal_approx(stacked.start_time, _now), "STACK left stale start_time for progress display in " + name)
	assert(is_equal_approx(_stats.get_value(StatModifier.Stat.MOVE_SPEED), 2.0), "Stack count did not reach stats in " + name)

	var replacing: StatusEffect = _make_effect(&"replacing", StatusEffect.StackMode.REPLACE)
	var replaced: ActiveStatusEffect = _apply(replacing)
	var changes_before_noop: int = _changed_count
	_apply(replacing)
	assert(_changed_count == changes_before_noop, "No-op REPLACE emitted statuses_changed in " + name)
	_age(replaced, 4.0)
	_apply(replacing)
	assert(is_equal_approx(replaced.remaining_time, DURATION), "REPLACE did not reset duration in " + name)

	var extending: StatusEffect = _make_effect(&"extending", StatusEffect.StackMode.ADD_DURATION)
	var extended: ActiveStatusEffect = _apply(extending)
	_age(extended, 2.0)
	_apply(extending)
	assert(is_equal_approx(extended.end_time, _now + 8.0), "ADD_DURATION did not add full duration in " + name)
	assert(is_equal_approx(extended.total_duration, 10.0), "ADD_DURATION total span wrong in " + name)

	var lasting: StatusEffect = _make_effect(&"lasting", StatusEffect.StackMode.REPLACE)
	var long_spec: StatusSpec = StatusSpec.new(lasting)
	long_spec.override_duration(DURATION * 2.0)
	_manager.apply_status(long_spec)
	_manager.apply_status(StatusSpec.new(lasting))
	assert(is_equal_approx(_find(&"lasting").end_time, _now + DURATION * 2.0), "Shorter REPLACE cut longer remaining time in " + name)

	var infinite_spec: StatusSpec = StatusSpec.new(replacing)
	infinite_spec.make_infinite()
	_manager.apply_status(infinite_spec)
	assert(replaced.is_infinite() and is_inf(replaced.remaining_time), "Incoming INFINITE did not make instance infinite in " + name)
	_teardown()


func _test_infinite_guards() -> void:
	_setup([SPEED_UP], [JUMP_UP])
	var innate: ActiveStatusEffect = _find(SPEED_UP.id)
	assert(innate.is_innate and innate.is_infinite(), "Permanent status not innate and infinite in " + name)
	_apply(SPEED_UP, 1)
	assert(innate.is_infinite(), "Temporary reapplication made innate status finite in " + name)
	assert(innate.source_id == 0 and innate.stacks == 1, "Temporary reapplication mutated innate status in " + name)

	_manager.clear_temporary_statuses()
	assert(_find(SPEED_UP.id) == innate, "Clear removed innate status in " + name)
	assert(_find(JUMP_UP.id) == null, "Initial status survived clear in " + name)
	_apply(JUMP_UP)
	_manager.clear_level_statuses()
	assert(_find(SPEED_UP.id) == innate and _find(JUMP_UP.id) == null, "Level clear kept wrong statuses in " + name)

	var endless: StatusEffect = _make_effect(&"endless", StatusEffect.StackMode.STACK)
	endless.duration_policy = StatusEffect.DurationPolicy.INFINITE
	var endless_active: ActiveStatusEffect = _apply(endless)
	_apply(endless)
	assert(endless_active.stacks == 2 and endless_active.is_infinite(), "Infinite instance did not stack in " + name)
	_teardown()


func _test_scopes() -> void:
	_setup()
	var per_source: StatusEffect = _make_effect(&"per_source", StatusEffect.StackMode.REPLACE)
	per_source.stacking_scope = StatusEffect.StackingScope.PER_SOURCE
	_apply(per_source, 1)
	_apply(per_source, 2)
	assert(_manager.get_active_statuses().size() == 2, "PER_SOURCE merged sources in " + name)

	var per_target: StatusEffect = _make_effect(&"per_target", StatusEffect.StackMode.REPLACE)
	_apply(per_target, 1)
	var shared: ActiveStatusEffect = _apply(per_target, 2)
	assert(_manager.get_active_statuses().size() == 3, "PER_TARGET split sources in " + name)
	assert(shared.source_id == 2, "PER_TARGET did not keep latest source in " + name)
	_teardown()
#endregion


#region Cancellation and signals
func _test_cancellation() -> void:
	_setup()
	var grow: StatusEffect = _make_effect(&"grow", StatusEffect.StackMode.REPLACE)
	var shrink: StatusEffect = _make_effect(&"shrink", StatusEffect.StackMode.REPLACE)
	for effect: StatusEffect in [grow, shrink]:
		effect.tags = [StatusEffect.Tag.SIZE]
		effect.cancels_tags = [StatusEffect.Tag.SIZE]
	grow.modifiers = [StatModifier.create(StatModifier.Stat.BODY_SCALE, StatModifier.Operation.MULTIPLY, 10.0)]
	shrink.modifiers = [StatModifier.create(StatModifier.Stat.BODY_SCALE, StatModifier.Operation.MULTIPLY, 0.1)]
	_apply(grow)
	_apply(shrink)
	assert(_find(&"grow") == null and _find(&"shrink") != null, "Shrink did not cancel grow in " + name)
	assert(_removed_once_with(StatusEffect.RemovalReason.CANCELLED), "Cancel reason missing in " + name)
	assert(is_equal_approx(_stats.get_value(StatModifier.Stat.BODY_SCALE), 0.1), "Cancelled modifiers remained in " + name)
	_teardown()

	# Each scenario gets own fixture, so shared tag never cancels statuses of another scenario
	_setup()
	var marked: StatusEffect = _make_effect(&"marked", StatusEffect.StackMode.REPLACE)
	marked.tags = [StatusEffect.Tag.SIZE]
	var canceller: StatusEffect = _make_effect(&"canceller", StatusEffect.StackMode.NONE)
	canceller.cancels_tags = [StatusEffect.Tag.SIZE]
	_apply(canceller)
	_apply(marked)
	_apply(canceller)
	assert(_find(&"marked") != null, "Ignored NONE reapplication cancelled statuses in " + name)
	_teardown()

	_setup()
	var self_tagged: StatusEffect = _make_effect(&"self_tagged", StatusEffect.StackMode.REPLACE)
	self_tagged.stacking_scope = StatusEffect.StackingScope.PER_SOURCE
	self_tagged.tags = [StatusEffect.Tag.SIZE]
	self_tagged.cancels_tags = [StatusEffect.Tag.SIZE]
	_apply(self_tagged, 1)
	_apply(self_tagged, 2)
	assert(_count(&"self_tagged") == 2, "Status cancelled its own other source in " + name)
	_teardown()

	_setup()
	var restarting: ScriptedStatus = _make_effect(&"restarting", StatusEffect.StackMode.REPLACE)
	var incoming: ScriptedStatus = _make_effect(&"incoming", StatusEffect.StackMode.REPLACE)
	restarting.tags = [StatusEffect.Tag.SIZE]
	incoming.cancels_tags = [StatusEffect.Tag.SIZE]
	restarting.follow_up_on_remove = incoming
	_apply(restarting)
	_apply(incoming)
	assert(_count(&"incoming") == 1, "Reapplication from cancelled on_remove duplicated PER_TARGET status in " + name)
	_teardown()


func _test_signal_order() -> void:
	_setup()
	var first: ScriptedStatus = _make_effect(&"first", StatusEffect.StackMode.REPLACE)
	var second: ScriptedStatus = _make_effect(&"second", StatusEffect.StackMode.REPLACE)
	first.follow_up = second
	second.hook_log = first.hook_log
	_manager.status_added.connect(
		func(active: ActiveStatusEffect) -> void:
			first.hook_log.append("added:" + active.effect.id),
	)
	_apply(first)
	var expected: Array[String] = ["added:first", "hook:first", "added:second", "hook:second"]
	assert(first.hook_log == expected, "Observer order broken by nested hook: %s in %s" % [first.hook_log, name])
	assert(_changed_count == 1, "Nested application emitted statuses_changed %d times in %s" % [_changed_count, name])
	_teardown()


func _test_removal() -> void:
	_setup()
	var removable: ActiveStatusEffect = _apply(_make_effect(&"removable", StatusEffect.StackMode.REPLACE))
	_manager.remove_status(removable)
	_manager.remove_status(removable)
	assert(_removed_once_with(StatusEffect.RemovalReason.REMOVED), "Double removal emitted twice in " + name)
	assert(not _manager.is_physics_processing(), "Empty manager kept physics processing in " + name)

	var rejected: ScriptedStatus = _make_effect(&"rejected", StatusEffect.StackMode.REPLACE)
	_manager.status_added.connect(
		func(active: ActiveStatusEffect) -> void:
			if active.effect == rejected:
				_manager.remove_status(active),
	)
	_apply(rejected)
	assert(_find(&"rejected") == null, "Observer removal inside status_added left status active in " + name)
	assert(rejected.hook_log.is_empty(), "on_apply ran after observer removed status in " + name)
	_teardown()


func _test_tag_removal() -> void:
	_setup()
	var tagged: StatusEffect = _make_effect(&"tagged", StatusEffect.StackMode.REPLACE)
	tagged.tags = [StatusEffect.Tag.SIZE]
	_apply(tagged)
	_apply(_make_effect(&"untagged", StatusEffect.StackMode.REPLACE))
	assert(_manager.has_status_tag(StatusEffect.Tag.SIZE), "Tag query missed active status in " + name)
	var size_tags: Array[StatusEffect.Tag] = [StatusEffect.Tag.SIZE]
	_manager.remove_statuses_with_tags(size_tags)
	assert(not _manager.has_status_tag(StatusEffect.Tag.SIZE) and _find(&"untagged") != null, "Tag removal hit wrong statuses in " + name)
	assert(_removed_once_with(StatusEffect.RemovalReason.CANCELLED), "Tag removal used wrong default reason in " + name)
	_teardown()
#endregion


#region Timers
func _test_ticks() -> void:
	_setup()
	var ticking: ScriptedStatus = _make_effect(&"ticking", StatusEffect.StackMode.REPLACE)
	ticking.tick_interval = 0.1
	var spec: StatusSpec = StatusSpec.new(ticking)
	spec.override_duration(0.3)
	_manager.apply_status(spec)
	assert(_manager.is_physics_processing(), "Timed status did not enable physics processing in " + name)
	_manager.update_timers(_now + 0.3)
	assert(ticking.tick_count == 3, "Expected 3 ticks incl. expiry-aligned one, got %d in %s" % [ticking.tick_count, name])
	assert(_removed_once_with(StatusEffect.RemovalReason.EXPIRED), "Status did not expire after final tick in " + name)

	var self_removing: ScriptedStatus = _make_effect(&"self_removing", StatusEffect.StackMode.REPLACE)
	self_removing.tick_interval = 0.1
	self_removing.remove_on_tick = true
	_apply(self_removing)
	_manager.update_timers(_now + 1.0)
	assert(self_removing.tick_count == 1, "Ticks continued after hook removed status in " + name)

	var spammed: ScriptedStatus = _make_effect(&"spammed", StatusEffect.StackMode.REPLACE)
	spammed.tick_interval = 0.1
	var spammed_active: ActiveStatusEffect = _apply(spammed)
	_age(spammed_active, 0.05)
	_apply(spammed)
	# Reset schedule would need full interval from now, kept schedule is due 0.05 s earlier
	_manager.update_timers(_now + 0.06)
	assert(spammed.tick_count == 1, "REPLACE spam reset tick schedule in " + name)

	var extending: ScriptedStatus = _make_effect(&"tick_extending", StatusEffect.StackMode.REPLACE)
	extending.tick_interval = 0.1
	extending.extend_on_first_tick = 0.2
	var extending_spec: StatusSpec = StatusSpec.new(extending)
	extending_spec.override_duration(0.3)
	_manager.apply_status(extending_spec)
	_removal_reasons.clear()
	# Margin past extended end, so float sum of end_time never lands just after now
	_manager.update_timers(_now + 0.6)
	assert(extending.tick_count == 5, "Tick limit ignored end_time extended by on_tick, got %d in %s" % [extending.tick_count, name])
	assert(_removed_once_with(StatusEffect.RemovalReason.EXPIRED), "Extended status did not expire in " + name)
	_teardown()
#endregion
