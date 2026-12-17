extends Node

## Keeps tree paused while any source holds pause request
## Request ends on [method release_pause] or when its requester leaves tree, so freed holder cannot lock pause

enum Source {
	GAMEPLAY = 0,
	POPUP = 1,
	QUIT = 2,
	DEBUG = 3,
}

## Requesters per source, requester tells apart holders sharing one source [br]
## Values are Dictionary[Node, bool], GDScript has no nested typed collections
var _pause_sources: Dictionary[Source, Dictionary] = { }


#region Pause requests
func request_pause(source: Source, requester: Node) -> void:
	var requesters: Dictionary[Node, bool] = { }
	if _pause_sources.has(source):
		requesters = _pause_sources[source]
	if requesters.has(requester):
		return
	_watch_requester(requester)
	requesters[requester] = true
	_pause_sources[source] = requesters
	_update_pause_state()


func release_pause(source: Source, requester: Node) -> void:
	if not _remove_request(source, requester):
		return
	_unwatch_if_idle(requester)
	_update_pause_state()


func is_paused() -> bool:
	return get_tree().paused


func _remove_request(source: Source, requester: Node) -> bool:
	if not _pause_sources.has(source):
		return false
	var requesters: Dictionary[Node, bool] = _pause_sources[source]
	if not requesters.erase(requester):
		return false
	if requesters.is_empty():
		_pause_sources.erase(source)
	return true


## Logs only actual tree pause flips, not requests absorbed by an already held pause
func _update_pause_state() -> void:
	var should_pause: bool = not _pause_sources.is_empty()
	if get_tree().paused == should_pause:
		return
	get_tree().paused = should_pause
	if should_pause:
		print_debug("Pausing ", Source.find_key(_pause_sources.keys().front()))
	else:
		print_debug("Unpausing")
#endregion


#region Requester lifetime
## One connection per requester: Godot matches bound callables by base method, so per-source binds would collide
func _watch_requester(requester: Node) -> void:
	var on_exit: Callable = _release_requester.bind(requester)
	if not requester.tree_exiting.is_connected(on_exit):
		requester.tree_exiting.connect(on_exit, CONNECT_ONE_SHOT)


func _unwatch_if_idle(requester: Node) -> void:
	for requesters: Dictionary in _pause_sources.values():
		if requesters.has(requester):
			return
	requester.tree_exiting.disconnect(_release_requester.bind(requester))


func _release_requester(requester: Node) -> void:
	# Tree shutdown: manager may exit before requester, get_tree() would be null
	if not is_inside_tree():
		return
	for source: Source in _pause_sources.keys():
		_remove_request(source, requester)
	_update_pause_state()
#endregion
