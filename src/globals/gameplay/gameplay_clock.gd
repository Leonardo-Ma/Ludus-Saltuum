extends Node

## Monotonic gameplay time in seconds for timestamps (memory, cooldowns, combo windows) [br]
## Advances by scaled physics delta and stops while tree is paused, unlike Time ticks [br]
## Never rewinds on load, unlike RunClock play time, server time can replace it for multiplayer

## Runs before default-priority physics nodes, so timers reading now() never see previous step
const PHYSICS_PRIORITY: int = -1000

var _elapsed_seconds: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	process_physics_priority = PHYSICS_PRIORITY


func _physics_process(delta: float) -> void:
	_elapsed_seconds += delta


func now() -> float:
	return _elapsed_seconds
