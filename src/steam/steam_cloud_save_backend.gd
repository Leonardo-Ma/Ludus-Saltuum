class_name SteamCloudSaveBackend
extends CloudSaveBackend

## Steam implementation of CloudSaveBackend
## Keeps provider callbacks on main thread while save worker waits

const TRANSFER_TIMEOUT_SECONDS: float = 15.0


class Transfer:
	var filename: String
	var read_size: int
	var bytes: PackedByteArray
	var succeeded: bool = false
	var finished: Semaphore = Semaphore.new()


var _transfer_lock: Mutex = Mutex.new()
var _transfer: Transfer
var _timed_out_transfer: Transfer
var _transfers_stopped: bool = false
var _transfer_deadline: SceneTreeTimer


#region Cloud files

func is_available() -> bool:
	_transfer_lock.lock()
	var stopped: bool = _transfers_stopped
	_transfer_lock.unlock()
	return not stopped and SteamWorks.is_cloud_enabled()


func upload(cloud_filename: String, local_path: String) -> bool:
	if not is_available():
		return false
	assert(FileAccess.file_exists(local_path), "Upload source missing in SteamCloudSaveBackend: " + local_path)
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(local_path)
	if bytes.is_empty():
		return false
	if Thread.is_main_thread():
		return not _has_outstanding_transfer() and SteamWorks.cloud_file_write(cloud_filename, bytes)
	var transfer: Transfer = Transfer.new()
	transfer.filename = cloud_filename
	transfer.bytes = bytes
	return _wait_for_transfer(transfer)


func download(cloud_filename: String, local_path: String) -> bool:
	if not has_remote_save(cloud_filename):
		return false
	var size: int = SteamWorks.cloud_file_size(cloud_filename)
	if size <= 0:
		return false
	var bytes: PackedByteArray = _read_cloud_file(cloud_filename, size)
	if bytes.size() != size:
		return false
	var file: FileAccess = FileAccess.open(local_path, FileAccess.WRITE)
	if file == null or not file.store_buffer(bytes):
		return false
	file.flush()
	return file.get_error() == OK and file.get_length() == size


func delete(cloud_filename: String) -> bool:
	if not is_available() or _has_outstanding_transfer():
		return false
	if not SteamWorks.cloud_file_exists(cloud_filename):
		return true
	return SteamWorks.cloud_file_delete(cloud_filename)


func has_remote_save(cloud_filename: String) -> bool:
	return is_available() and SteamWorks.cloud_file_exists(cloud_filename)


func list_save_files() -> PackedStringArray:
	return SteamWorks.cloud_list_files()


func finish_background_io() -> void:
	SteamWorks.release_cloud_thread_memory()


func _read_cloud_file(cloud_filename: String, size: int) -> PackedByteArray:
	if Thread.is_main_thread():
		if _has_outstanding_transfer():
			return PackedByteArray()
		var result: Dictionary = SteamWorks.cloud_file_read(cloud_filename, size)
		return result.get("buf", PackedByteArray()) if result.get("ret", false) else PackedByteArray()
	var transfer: Transfer = Transfer.new()
	transfer.filename = cloud_filename
	transfer.read_size = size
	return transfer.bytes if _wait_for_transfer(transfer) else PackedByteArray()

#endregion


#region Background transfers
func _has_outstanding_transfer() -> bool:
	# Wait for completion before starting a synchronous transfer or deleting a cloud file
	_transfer_lock.lock()
	var outstanding: bool = _transfer != null or _timed_out_transfer != null
	_transfer_lock.unlock()
	return outstanding


func _wait_for_transfer(transfer: Transfer) -> bool:
	_transfer_lock.lock()
	# Do not admit async work until Steam delivers the outstanding untagged completion
	if _transfers_stopped or _transfer != null or _timed_out_transfer != null:
		_transfer_lock.unlock()
		return false
	_transfer = transfer
	_transfer_lock.unlock()
	_begin_transfer.call_deferred(transfer)
	transfer.finished.wait()
	return transfer.succeeded


func _begin_transfer(transfer: Transfer) -> void:
	_transfer_lock.lock()
	var active: bool = _transfer == transfer
	_transfer_lock.unlock()
	if not active:
		return
	_transfer_deadline = SteamWorks.get_tree().create_timer(TRANSFER_TIMEOUT_SECONDS, true, false, true)
	_transfer_deadline.timeout.connect(_on_transfer_timeout, CONNECT_ONE_SHOT)
	if transfer.read_size > 0:
		SteamWorks.cloud_file_read_completed.connect(_on_read_completed, CONNECT_ONE_SHOT)
		SteamWorks.cloud_file_read_async(transfer.filename, transfer.read_size)
	else:
		SteamWorks.cloud_file_write_completed.connect(_on_write_completed, CONNECT_ONE_SHOT)
		SteamWorks.cloud_file_write_async(transfer.filename, transfer.bytes)


func _on_read_completed(bytes: PackedByteArray) -> void:
	if not _discard_late_completion():
		_finish_transfer(not bytes.is_empty(), bytes)


func _on_write_completed(succeeded: bool) -> void:
	if not _discard_late_completion():
		_finish_transfer(succeeded, PackedByteArray())


func _on_transfer_timeout() -> void:
	# GodotSteam completion signals have no request ID. A late callback must never complete a new transfer
	_transfer_lock.lock()
	_timed_out_transfer = _transfer
	_transfer_lock.unlock()
	_finish_transfer(false, PackedByteArray())


func _discard_late_completion() -> bool:
	_transfer_lock.lock()
	var timed_out: bool = _timed_out_transfer != null
	_timed_out_transfer = null
	_transfer_lock.unlock()
	return timed_out


func cancel_background_io() -> void:
	_transfer_lock.lock()
	_transfers_stopped = true
	_timed_out_transfer = null
	_transfer_lock.unlock()
	if SteamWorks.cloud_file_read_completed.is_connected(_on_read_completed):
		SteamWorks.cloud_file_read_completed.disconnect(_on_read_completed)
	if SteamWorks.cloud_file_write_completed.is_connected(_on_write_completed):
		SteamWorks.cloud_file_write_completed.disconnect(_on_write_completed)
	_finish_transfer(false, PackedByteArray())


func _finish_transfer(succeeded: bool, bytes: PackedByteArray) -> void:
	_transfer_lock.lock()
	var transfer: Transfer = _transfer
	_transfer = null
	_transfer_lock.unlock()
	if transfer == null:
		return
	if _transfer_deadline != null and _transfer_deadline.timeout.is_connected(_on_transfer_timeout):
		_transfer_deadline.timeout.disconnect(_on_transfer_timeout)
	_transfer_deadline = null
	transfer.bytes = bytes
	transfer.succeeded = succeeded
	transfer.finished.post()

#endregion
