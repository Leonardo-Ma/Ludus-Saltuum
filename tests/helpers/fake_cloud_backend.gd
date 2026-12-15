class_name FakeCloudBackend
extends CloudSaveBackend

## In-memory cloud backend with scriptable failures and optional download gate for worker-thread tests

var deleted: Array[String] = []
var remote_saves: Dictionary[String, PackedByteArray] = { }
var available: bool = true
var upload_succeeds: bool = true
var upload_file_limit: int = -1
var download_succeeds: bool = true
var downloaded: Array[String] = []
var download_threads: Array[int] = []
var download_started: Callable
var download_gate: Semaphore
var download_cancelled: bool = false
var delete_succeeds: bool = true
var blocked_delete_filename: String = ""


func is_available() -> bool:
	return available


func upload(cloud_filename: String, local_path: String) -> bool:
	if not upload_succeeds:
		return false
	if upload_file_limit >= 0 and not remote_saves.has(cloud_filename) and remote_saves.size() >= upload_file_limit:
		return false
	remote_saves[cloud_filename] = FileAccess.get_file_as_bytes(local_path)
	return true


func download(cloud_filename: String, local_path: String) -> bool:
	downloaded.append(cloud_filename)
	download_threads.append(OS.get_thread_caller_id())
	var gate: Semaphore = download_gate
	if gate != null:
		download_started.call_deferred()
		gate.wait()
		if download_cancelled:
			return false
	var bytes: PackedByteArray = remote_saves.get(cloud_filename, PackedByteArray())
	if bytes.is_empty():
		return false
	var file: FileAccess = FileAccess.open(local_path, FileAccess.WRITE)
	return file != null and file.store_buffer(bytes) and download_succeeds


func delete(cloud_filename: String) -> bool:
	if not delete_succeeds or cloud_filename == blocked_delete_filename:
		return false
	deleted.append(cloud_filename)
	remote_saves.erase(cloud_filename)
	return true


func has_remote_save(cloud_filename: String) -> bool:
	return remote_saves.has(cloud_filename)


func list_save_files() -> PackedStringArray:
	return PackedStringArray(remote_saves.keys())


func cancel_background_io() -> void:
	download_cancelled = true
	if download_gate != null:
		download_gate.post()
