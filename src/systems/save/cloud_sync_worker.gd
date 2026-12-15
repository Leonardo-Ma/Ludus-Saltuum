class_name CloudSyncWorker
extends Node

## Batches queued slots and retirements into cloud reconciliation on worker thread, with bounded grace period on shutdown

signal result_ready(result: CloudSaveSync.SyncResult)
## Reports cloud failures independently of local save success
signal sync_failed(slot_index: int, operation: CloudSaveSync.Operation)
signal protection_released
signal writes_finished
signal _shutdown_aborted

const SHUTDOWN_TIMEOUT: float = 2.0

var _sync: CloudSaveSync
var _thread: Thread
var _pending_slots: Dictionary[int, bool] = { }
var _pending_retirements: Dictionary[int, bool] = { }


func _exit_tree() -> void:
	if _thread != null:
		_sync.cancel_background_io()
		_thread.wait_to_finish()
		_thread = null


#region Backend
## Replaces idle cloud backend and returns previous backend for restoration
func configure(store: LocalSaveStore, backend: CloudSaveBackend) -> CloudSaveBackend:
	assert(_thread == null, "Cannot replace cloud backend during background work in " + name)
	var previous: CloudSaveBackend = _sync.backend if _sync != null else null
	_sync = CloudSaveSync.new(store, backend)
	return previous


func is_configured() -> bool:
	return _sync.is_configured()


func is_protected(slot_index: int) -> bool:
	return _sync.is_protected(slot_index)


func has_playthrough_files(playthrough_id: int) -> bool:
	return _sync.has_playthrough_files(playthrough_id)


func list_files() -> PackedStringArray:
	return _sync.list_files()


func discover_slots(filenames: PackedStringArray) -> Array[int]:
	return _sync.discover_slots(filenames)

#endregion


#region Queue
## Queued work starts on next [method flush]
func queue_slot(slot_index: int) -> void:
	if is_configured() and not _sync.is_cancelled():
		_pending_slots[slot_index] = true


func queue_retirement(playthrough_id: int) -> void:
	if is_configured() and not _sync.is_cancelled():
		_pending_retirements[playthrough_id] = true


## Starts queued work unless worker is already running; running batch flushes again when done
func flush() -> void:
	if _thread != null or _sync.is_cancelled():
		return
	var slots: Array[int] = _pending_slots.keys()
	var retirements: Array[int] = _pending_retirements.keys()
	if slots.is_empty() and retirements.is_empty():
		return
	_pending_slots.clear()
	_pending_retirements.clear()
	var thread: Thread = Thread.new()
	if thread.start(_run.bind(_sync, slots, retirements, _on_work_finished)) == OK:
		_thread = thread
		return
	var failures: Array[CloudSaveSync.Failure] = []
	for slot_index: int in slots:
		failures.append(CloudSaveSync.Failure.new(slot_index, CloudSaveSync.Operation.UPLOAD))
	for playthrough_id: int in retirements:
		failures.append(CloudSaveSync.Failure.new(playthrough_id, CloudSaveSync.Operation.DELETE))
	_report_failures(failures)


## Syncs on calling thread, bypassing queue
func sync_slot_now(slot_index: int) -> void:
	_publish(_sync.sync_slot(slot_index))


static func _run(cloud: CloudSaveSync, slots: Array[int], retirements: Array[int], completed: Callable) -> Array[CloudSaveSync.SyncResult]:
	var retirement_result: CloudSaveSync.SyncResult = cloud.reconcile_retirements(not retirements.is_empty())
	var results: Array[CloudSaveSync.SyncResult] = [retirement_result]
	if retirement_result.retirements_ready:
		cloud.set_batch_retirements_reconciled(true)
		for slot_index: int in slots:
			if cloud.is_cancelled():
				break
			results.append(cloud.sync_slot(slot_index))
		cloud.set_batch_retirements_reconciled(false)
	cloud.finish_background_io()
	completed.call_deferred()
	return results


func _on_work_finished() -> void:
	# Exit already joined this batch
	if _thread == null:
		return
	var results: Array[CloudSaveSync.SyncResult] = _thread.wait_to_finish()
	var released: bool = false
	for result: CloudSaveSync.SyncResult in results:
		_publish(result)
		released = released or result.protection_released
		if result.retry_slot >= 0 and not _sync.is_cancelled():
			_pending_slots[result.retry_slot] = true
	_thread = null
	flush()
	if released:
		protection_released.emit()
	if _thread == null:
		writes_finished.emit()


func _publish(result: CloudSaveSync.SyncResult) -> void:
	result_ready.emit(result)
	_report_failures(result.failures)


func _report_failures(failures: Array[CloudSaveSync.Failure]) -> void:
	for failure: CloudSaveSync.Failure in failures:
		var operation_name: String = CloudSaveSync.Operation.keys()[failure.operation]
		print("%s: cloud %s failed for slot %d" % [name, operation_name, failure.slot_index])
		sync_failed.emit(failure.slot_index, failure.operation)

#endregion


#region Shutdown
## Waits for queued Steam cache writes
func wait_for_writes() -> void:
	if _thread != null:
		await writes_finished


## Gives cloud cache writes a short grace period before process exit. Startup retries committed saves and retirement markers
func finish_shutdown(timeout_seconds: float = SHUTDOWN_TIMEOUT) -> void:
	if _thread == null:
		return
	var deadline: SceneTreeTimer = get_tree().create_timer(timeout_seconds, true, false, true)
	deadline.timeout.connect(_stop, CONNECT_ONE_SHOT)
	await _wait_for_shutdown(deadline)
	if deadline.timeout.is_connected(_stop):
		deadline.timeout.disconnect(_stop)


func _wait_for_shutdown(deadline: SceneTreeTimer) -> void:
	var finished: Array[bool] = [false]
	var resume: Callable = func() -> void:
		if not finished[0]:
			finished[0] = true
			_shutdown_aborted.emit()
	writes_finished.connect(resume, CONNECT_ONE_SHOT)
	deadline.timeout.connect(resume, CONNECT_ONE_SHOT)
	await _shutdown_aborted
	if writes_finished.is_connected(resume):
		writes_finished.disconnect(resume)
	if deadline.timeout.is_connected(resume):
		deadline.timeout.disconnect(resume)


func _stop() -> void:
	_sync.cancel_background_io()
	_pending_slots.clear()
	_pending_retirements.clear()

#endregion
