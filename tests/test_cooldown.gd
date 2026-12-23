extends ProjectTest

## Verifies Cooldown readiness follows GameplayClock, freezes while paused and emits finished once per run
## Also verifies owners freed outside tree (catalog metadata reads...) leave no orphan cooldown

const DURATION: float = 0.1
const PAUSED_FRAMES: int = 5

var _started_durations: Array[float] = []
var _finished_count: int = 0


func run_tests() -> void:
	var cooldown: Cooldown = Cooldown.new()
	add_child(cooldown)
	cooldown.started.connect(_started_durations.append)
	cooldown.finished.connect(_on_finished)

	assert(cooldown.is_ready() and cooldown.get_remaining() == 0.0, "New cooldown was not ready in " + name)
	await _test_run_and_pause(cooldown)
	_test_reset(cooldown)
	_test_owners_free_outside_tree()

	cooldown.free()
	print("Cooldown test completed.")


func _test_run_and_pause(cooldown: Cooldown) -> void:
	var start_time: float = GameplayClock.now()
	cooldown.start(DURATION)
	assert(_started_durations == [DURATION] and cooldown.get_duration() == DURATION, "Start missed its duration in " + name)
	assert(not cooldown.is_ready() and is_equal_approx(cooldown.get_remaining(), DURATION), "Start left cooldown ready in " + name)

	var was_paused: bool = get_tree().paused
	get_tree().paused = true
	var paused_remaining: float = cooldown.get_remaining()
	for step: int in range(PAUSED_FRAMES):
		await get_tree().physics_frame
	assert(cooldown.get_remaining() == paused_remaining and _finished_count == 0, "Cooldown advanced while paused in " + name)
	get_tree().paused = was_paused

	# Awaiting finished directly would resume suite inside Cooldown's emit, locking it against free()
	while _finished_count == 0:
		await get_tree().physics_frame
	var elapsed: float = GameplayClock.now() - start_time
	var max_elapsed: float = DURATION + get_physics_process_delta_time() * 2.0
	assert(cooldown.is_ready() and _finished_count == 1, "Finish did not leave cooldown ready once in " + name)
	assert(
		(elapsed > DURATION or is_equal_approx(elapsed, DURATION)) and elapsed <= max_elapsed,
		"Cooldown took %f, expected [%f, %f] in %s" % [elapsed, DURATION, max_elapsed, name],
	)


func _test_reset(cooldown: Cooldown) -> void:
	cooldown.start(DURATION)
	cooldown.reset()
	assert(cooldown.is_ready() and _finished_count == 2, "Reset did not finish running cooldown in " + name)
	cooldown.reset()
	assert(_finished_count == 2, "Reset of ready cooldown emitted finished again in " + name)


func _test_owners_free_outside_tree() -> void:
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	AttackComponent.new().free()
	ProjectileAttackComponent.new().free()
	PlayerDashSkill.new().free()
	var orphans_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	assert(orphans_after == orphans_before, "Cooldown owner freed outside tree leaked %d nodes in %s" % [orphans_after - orphans_before, name])


func _on_finished() -> void:
	_finished_count += 1
