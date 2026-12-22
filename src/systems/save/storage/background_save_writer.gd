class_name BackgroundSaveWriter
extends RefCounted

## Persists one detached snapshot on worker thread, encoding its thumbnail there too. Web builds write synchronously [br]
## [code]completed(data: SaveData, persisted: bool)[/code] runs once on main thread, after busy state clears

var _thread: Thread
var _pending: SaveData
var _completed: Callable


func is_busy() -> bool:
	return _pending != null


func start(store: LocalSaveStore, data: SaveData, encode: Callable, completed: Callable) -> void:
	assert(not is_busy(), "BackgroundSaveWriter started while previous write is pending")
	_pending = data
	_completed = completed
	if not OS.has_feature("web"):
		var thread: Thread = Thread.new()
		if thread.start(_run.bind(store, data, encode, _on_thread_finished)) == OK:
			_thread = thread
			return
	_complete(_run(store, data, encode, Callable()))


## Joins pending write and runs its completion
func wait() -> void:
	if _thread == null:
		return
	var persisted: bool = _thread.wait_to_finish()
	_thread = null
	_complete(persisted)


## Joins pending write without completion, for process exit
func shutdown() -> void:
	if _thread == null:
		return
	_thread.wait_to_finish()
	_thread = null
	_pending = null
	_completed = Callable()


static func _run(store: LocalSaveStore, data: SaveData, encode: Callable, finished: Callable) -> bool:
	if encode.is_valid():
		data.thumbnail_webp = encode.call()
	var persisted: bool = store.persist(data.get_slot_index(), data)
	if finished.is_valid():
		finished.call_deferred(data)
	return persisted


func _on_thread_finished(data: SaveData) -> void:
	if _pending == data:
		wait()


func _complete(persisted: bool) -> void:
	var data: SaveData = _pending
	var completed: Callable = _completed
	_pending = null
	_completed = Callable()
	completed.call(data, persisted)
