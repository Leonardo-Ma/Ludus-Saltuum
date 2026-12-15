extends ProjectTest

## Verifies GameplayClock stops while tree is paused and advances by physics time otherwise

const FRAMES: int = 5


func run_tests() -> void:
	var was_paused: bool = get_tree().paused

	get_tree().paused = true
	var paused_start: float = GameplayClock.now()
	for step: int in range(FRAMES):
		await get_tree().physics_frame
	assert(GameplayClock.now() == paused_start, "GameplayClock advanced while paused in " + name)

	get_tree().paused = false
	var running_start: float = GameplayClock.now()
	for step: int in range(FRAMES):
		await get_tree().physics_frame
	var elapsed: float = GameplayClock.now() - running_start
	var max_elapsed: float = FRAMES * get_physics_process_delta_time()
	assert(elapsed > 0.0 and elapsed <= max_elapsed + 0.0001, "GameplayClock advanced %f, expected (0, %f] in %s" % [elapsed, max_elapsed, name])

	get_tree().paused = was_paused
	print("GameplayClock test completed.")
