extends Node

## Resolves gameplay-specific modes like racing, maze, combat for controlled body
## Keeps gameplay mode throughout an active run, including application overlays
## Emits signals for resolved gameplay mode transitions

signal gameplay_mode_changed(new_mode: GameplayMode, previous_mode: GameplayMode)

enum GameplayMode {
	NONE = 0,
	RACING = 1,
	MAZE = 2,
	COMBAT = 3,
	OUTER_SPACE = 4,
}


class AreaRequest:
	var mode: GameplayMode
	var priority: int
	var occupants: Dictionary[Node3D, bool] = { }


	func _init(requested_mode: GameplayMode, area_priority: int) -> void:
		mode = requested_mode
		priority = area_priority


var _area_requests: Dictionary[Area3D, AreaRequest] = { }
var _vehicle_requests: Dictionary[Node3D, GameplayMode] = { }
var _current_mode: GameplayMode = GameplayMode.NONE


func _ready() -> void:
	ApplicationStateManager.state_changed.connect(_refresh_mode.unbind(2))
	ControlledEntityEvents.controlled_entity_changed.connect(_refresh_mode.unbind(1))
	_refresh_mode()


#region Queries
## Returns gameplay mode resolved for current run
func get_current_mode() -> GameplayMode:
	return _current_mode


func is_in_mode(mode: GameplayMode) -> bool:
	return _current_mode == mode


func is_in_gameplay_mode() -> bool:
	return _current_mode != GameplayMode.NONE
#endregion


#region Source requests
## Records observed occupancy, including while application menus cover gameplay
func request_area_mode(source: Area3D, body: Node3D, mode: GameplayMode, priority: int) -> void:
	assert(GameplayMode.values().has(mode), "Invalid area gameplay mode in " + name)
	var request: AreaRequest = _area_requests.get(source)
	if request == null:
		request = AreaRequest.new(mode, priority)
		_area_requests[source] = request
	request.occupants[body] = true
	_refresh_mode()


func release_area_mode(source: Area3D, body: Node3D) -> void:
	var request: AreaRequest = _area_requests.get(source)
	if request == null or not request.occupants.erase(body):
		return
	if request.occupants.is_empty():
		_area_requests.erase(source)
	_refresh_mode()


## Releases all occupancy when an area leaves the tree
func release_area(source: Area3D) -> void:
	if _area_requests.erase(source):
		_refresh_mode()


## Overrides zone modes while source body is controlled
func request_vehicle_mode(source: Node3D, mode: GameplayMode) -> void:
	assert(GameplayMode.values().has(mode), "Invalid vehicle gameplay mode in " + name)
	_vehicle_requests[source] = mode
	_refresh_mode()


func release_vehicle_mode(source: Node3D) -> void:
	if _vehicle_requests.erase(source):
		_refresh_mode()
#endregion


#region Select gameplay mode
## Clears resolved gameplay mode at main menu and preserves it through pause and settings
func _resolve_mode() -> GameplayMode:
	if not ApplicationStateManager.has_active_run():
		return GameplayMode.NONE
	var actor: Node3D = ControlledEntityEvents.controlled_entity
	if actor == null:
		return GameplayMode.NONE
	if _vehicle_requests.has(actor):
		return _vehicle_requests[actor]

	var best: AreaRequest = null
	for request: AreaRequest in _area_requests.values():
		if not request.occupants.has(actor):
			continue
		if best == null or request.priority > best.priority or (request.priority == best.priority and request.mode < best.mode):
			best = request
	return best.mode if best != null else GameplayMode.NONE


func _refresh_mode() -> void:
	var new_mode: GameplayMode = _resolve_mode()
	if _current_mode == new_mode:
		return

	var previous_mode: GameplayMode = _current_mode
	_current_mode = new_mode

	gameplay_mode_changed.emit(_current_mode, previous_mode)

	print_debug("Gameplay state changed to ", new_mode)
#endregion
