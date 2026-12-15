extends ProjectTest

## Verifies AutosaveScheduler timer setup, gameplay wiring and pending flags without driving global gameplay signals


func run_tests() -> void:
	var scheduler: AutosaveScheduler = AutosaveScheduler.new()
	add_child(scheduler)
	var due_count: Array[int] = [0]
	scheduler.save_due.connect(
		func() -> void:
			due_count[0] += 1,
	)

	_test_timer_setup(scheduler)
	_test_timed_save(scheduler, due_count)
	_test_recovery_save(scheduler, due_count)
	_test_clear(scheduler)
	_test_timer_controls(scheduler)

	remove_child(scheduler)
	scheduler.free()
	print("AutosaveScheduler test completed.")


func _test_timer_setup(scheduler: AutosaveScheduler) -> void:
	var timer: Timer = scheduler._timer
	assert(timer.one_shot and timer.ignore_time_scale, "Autosave timer repeats or follows time scale in " + name)
	assert(timer.process_mode == Node.PROCESS_MODE_PAUSABLE, "Autosave timer runs while paused in " + name)
	assert(timer.wait_time == AutosaveScheduler.INTERVAL and timer.is_stopped(), "Autosave timer started before gameplay in " + name)
	assert(timer.timeout.is_connected(scheduler._on_timeout), "Autosave timer is not wired to scheduler in " + name)
	assert(ApplicationStateManager.gameplay_started.is_connected(timer.start), "Gameplay start does not arm autosave timer in " + name)
	assert(ApplicationStateManager.gameplay_paused.is_connected(scheduler._on_gameplay_paused), "Pause does not arm recovery save in " + name)
	assert(not scheduler.is_timed_pending() and not scheduler.is_recovery_pending(), "Scheduler started with saves armed in " + name)


func _test_timed_save(scheduler: AutosaveScheduler, due_count: Array[int]) -> void:
	var before: int = due_count[0]
	scheduler._on_timeout()
	assert(scheduler.is_timed_pending() and not scheduler.is_recovery_pending(), "Timeout armed wrong save in " + name)
	assert(due_count[0] == before + 1, "Timeout did not announce save once in " + name)
	scheduler.set_timed_pending(false)
	assert(not scheduler.is_timed_pending(), "Timed save stayed armed after it was taken in " + name)


func _test_recovery_save(scheduler: AutosaveScheduler, due_count: Array[int]) -> void:
	var before: int = due_count[0]
	scheduler.set_timed_pending(true)
	scheduler._on_gameplay_paused()
	assert(scheduler.is_recovery_pending(), "Pause did not arm recovery save in " + name)
	assert(due_count[0] == before + 1, "Pause did not announce save once in " + name)
	scheduler.consume_recovery()
	assert(not scheduler.is_recovery_pending(), "Recovery save stayed armed after it was taken in " + name)
	assert(scheduler.is_timed_pending(), "Taking recovery save dropped timed save in " + name)
	scheduler.set_timed_pending(false)


func _test_clear(scheduler: AutosaveScheduler) -> void:
	scheduler.set_timed_pending(true)
	scheduler._on_gameplay_paused()
	scheduler.clear()
	assert(not scheduler.is_timed_pending() and not scheduler.is_recovery_pending(), "Clear left a save armed in " + name)


func _test_timer_controls(scheduler: AutosaveScheduler) -> void:
	var timer: Timer = scheduler._timer
	scheduler.restart_timer()
	assert(not timer.is_stopped() and is_equal_approx(timer.time_left, AutosaveScheduler.INTERVAL), "Restart did not rearm full interval in " + name)
	scheduler.stop_timer()
	assert(timer.is_stopped(), "Stop left autosave timer running in " + name)
