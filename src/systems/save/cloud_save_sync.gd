class_name CloudSaveSync
extends RefCounted

## Reconciles validated local snapshots with Steam's save cache and preserves divergent progress

enum Operation {
	DOWNLOAD = 0,
	UPLOAD = 1,
	DELETE = 2,
	CONFLICT = 3,
}

const MAX_CONFLICT_CANDIDATES: int = 8
const RETIREMENT_INDEX: String = LocalSaveStore.RETIREMENT_INDEX


class Failure:
	var slot_index: int
	var operation: Operation


	func _init(index: int, failed_operation: Operation) -> void:
		slot_index = index
		operation = failed_operation


class SyncResult:
	var installed: Array[int] = []
	var retired: Array[int] = []
	var failures: Array[Failure] = []
	var retry_slot: int = -1
	var protection_released: bool = false
	var retirements_ready: bool = true


class RemoteSnapshot:
	var filename: String = ""
	var snapshot: LocalSaveStore.SlotSnapshot


var backend: CloudSaveBackend
var _store: LocalSaveStore
var _protected_slots: Dictionary[int, bool] = { }
var _protection_lock: Mutex = Mutex.new()
var _cancelled: bool = false
var _batch_retirements_reconciled: bool = false


func _init(store: LocalSaveStore, cloud_backend: CloudSaveBackend) -> void:
	_store = store
	backend = cloud_backend


#region Discovery and paths
func is_configured() -> bool:
	return backend.is_configured()


func list_files() -> PackedStringArray:
	return backend.list_save_files() if backend.is_available() else PackedStringArray()


func finish_background_io() -> void:
	backend.finish_background_io()


func cancel_background_io() -> void:
	_protection_lock.lock()
	_cancelled = true
	_protection_lock.unlock()
	backend.cancel_background_io()


func is_cancelled() -> bool:
	_protection_lock.lock()
	var cancelled: bool = _cancelled
	_protection_lock.unlock()
	return cancelled


func is_protected(slot_index: int) -> bool:
	_protection_lock.lock()
	var protected: bool = _protected_slots.has(slot_index)
	_protection_lock.unlock()
	return protected


func has_playthrough_files(playthrough_id: int) -> bool:
	if not backend.is_available():
		return false
	for offset: int in range(SaveCatalog.RECOVERY_NUMBER + 1):
		var slot_index: int = playthrough_id + offset
		if (
			backend.has_remote_save(LocalSaveStore.slot_filename(slot_index))
			or backend.has_remote_save(LocalSaveStore.legacy_slot_filename(slot_index))
		):
			return true
	return false


func discover_slots(filenames: PackedStringArray) -> Array[int]:
	var slots: Array[int] = []
	for filename: String in filenames:
		var slot_index: int = LocalSaveStore.parse_slot_id(filename)
		if (
			SaveCatalog.is_slot_id(slot_index)
			and (filename == LocalSaveStore.slot_filename(slot_index) or filename == LocalSaveStore.legacy_slot_filename(slot_index))
			and not slots.has(slot_index)
		):
			slots.append(slot_index)
	return slots


static func _remove_temp_directory(directory: DirAccess) -> void:
	if directory == null:
		return
	var root: String = directory.get_current_dir()
	for file_name: String in DirAccess.get_files_at(root):
		DirAccess.remove_absolute(root.path_join(file_name))
	DirAccess.remove_absolute(root)


func revision_path(slot_index: int) -> String:
	return _store.slot_path(slot_index).get_basename() + ".sync"

#endregion


#region Reconciliation
func sync_slot(slot_index: int) -> SyncResult:
	var result: SyncResult = SyncResult.new()
	if not backend.is_available() or _store.has_future_snapshot(slot_index):
		return result
	if not _store.load_retirements():
		return _retirement_read_failed(result)
	var directory: DirAccess = DirAccess.create_temp("ludus-save-upload")
	if directory == null:
		result.failures.append(Failure.new(slot_index, Operation.UPLOAD))
		return result
	var root: String = directory.get_current_dir()
	var outgoing: LocalSaveStore.StagedUpload = _store.stage_committed(slot_index, root.path_join("snapshot.sav"))
	if outgoing.error != OK:
		_remove_temp_directory(directory)
		result.failures.append(Failure.new(slot_index, Operation.UPLOAD))
		return result
	var retirements: Dictionary[int, bool] = { }
	if not _batch_retirements_reconciled and backend.has_remote_save(RETIREMENT_INDEX):
		if not _download_retirement_index(root.path_join(RETIREMENT_INDEX), retirements):
			_remove_temp_directory(directory)
			return _retirement_read_failed(result)
	var local: LocalSaveStore.SlotSnapshot = outgoing.snapshot
	if local != null and _observe_retirement(SaveCatalog.playthrough_id_for(local.data), retirements, result):
		_remove_temp_directory(directory)
		return result

	var staged: String = root.path_join("incoming.sav")
	var was_protected: bool = is_protected(slot_index)
	var remote: RemoteSnapshot = _read_remote(slot_index, staged)
	result.protection_released = was_protected and not is_protected(slot_index)
	if remote.filename.is_empty():
		if local != null:
			_write_cloud_snapshot(slot_index, local.path, result, SaveCatalog.playthrough_id_for(local.data))
	elif remote.snapshot == null:
		result.failures.append(Failure.new(slot_index, Operation.DOWNLOAD))
	elif not _observe_retirement(SaveCatalog.playthrough_id_for(remote.snapshot.data), retirements, result):
		_reconcile_cloud_copy(slot_index, outgoing, remote, retirements, result)
	_remove_temp_directory(directory)
	return result


func _read_remote(slot_index: int, staged: String) -> RemoteSnapshot:
	var remote: RemoteSnapshot = RemoteSnapshot.new()
	var filename: String = LocalSaveStore.slot_filename(slot_index)
	var legacy_filename: String = LocalSaveStore.legacy_slot_filename(slot_index)
	if backend.has_remote_save(filename):
		remote.filename = filename
	elif backend.has_remote_save(legacy_filename):
		remote.filename = legacy_filename
	if remote.filename.is_empty():
		_set_protection(slot_index, false)
	elif backend.download(remote.filename, staged):
		remote.snapshot = LocalSaveStore.read_snapshot(staged, slot_index)
		if remote.snapshot == null:
			if LocalSaveStore.has_future_version(staged):
				_set_protection(slot_index, true)
		else:
			var future: bool = remote.snapshot.data.save_version > SaveData.CURRENT_VERSION
			_set_protection(slot_index, future)
			if future:
				remote.snapshot = null
	return remote


func _set_protection(slot_index: int, protected: bool) -> void:
	_protection_lock.lock()
	if protected:
		_protected_slots[slot_index] = true
	else:
		_protected_slots.erase(slot_index)
	_protection_lock.unlock()


## Pending uploads are the local snapshots whose bytes differ from their last agreed cloud copy
func _reconcile_cloud_copy(
	slot_index: int,
	outgoing: LocalSaveStore.StagedUpload,
	remote_copy: RemoteSnapshot,
	retirements: Dictionary[int, bool],
	result: SyncResult,
) -> void:
	var local: LocalSaveStore.SlotSnapshot = outgoing.snapshot
	var remote: LocalSaveStore.SlotSnapshot = remote_copy.snapshot
	var local_hash: String = FileAccess.get_sha256(local.path) if local != null else ""
	var remote_hash: String = FileAccess.get_sha256(remote.path)
	var agreed_hash: String = _read_cloud_revision(slot_index)
	if remote_hash.is_empty() or (local != null and local_hash.is_empty()):
		result.failures.append(Failure.new(slot_index, Operation.DOWNLOAD))
	elif local_hash == remote_hash:
		if outgoing.from_backup:
			_install_download(slot_index, remote, local_hash, remote_hash, result)
		else:
			_record_revision(slot_index, remote_hash, result)
	elif local == null or outgoing.from_backup or local_hash == agreed_hash or _is_older_backup(slot_index, local, remote, local_hash):
		_install_download(slot_index, remote, local_hash, remote_hash, result)
	elif remote_hash == agreed_hash:
		_write_cloud_snapshot(slot_index, local.path, result, SaveCatalog.playthrough_id_for(local.data), remote_copy.filename)
	else:
		if _preserve_cloud_conflict(remote.data, remote_hash, retirements, result) and _record_revision(slot_index, remote_hash, result):
			_write_cloud_snapshot(slot_index, local.path, result, SaveCatalog.playthrough_id_for(local.data), remote_copy.filename)
		else:
			result.failures.append(Failure.new(slot_index, Operation.CONFLICT))


## Older builds could promote backup bytes while offline, leaving their source on disk
func _is_older_backup(slot_index: int, local: LocalSaveStore.SlotSnapshot, remote: LocalSaveStore.SlotSnapshot, local_hash: String) -> bool:
	return SaveCatalog.compare_snapshot_revisions(remote.data, local.data) > 0 and _store.has_backup_hash(slot_index, local_hash)


func _install_download(slot_index: int, remote: LocalSaveStore.SlotSnapshot, local_hash: String, remote_hash: String, result: SyncResult) -> void:
	match _store.commit_download(slot_index, remote, local_hash):
		OK:
			_record_revision(slot_index, remote_hash, result)
			result.installed.append(slot_index)
		ERR_BUSY:
			result.retry_slot = slot_index
		_:
			result.failures.append(Failure.new(slot_index, Operation.DOWNLOAD))


func _preserve_cloud_conflict(source: SaveData, source_hash: String, retirements: Dictionary[int, bool], result: SyncResult) -> bool:
	var fork: SaveData = source.duplicate_deep()
	fork.cloud_conflict_source = source_hash
	var source_playthrough_id: int = SaveCatalog.playthrough_id_for(source)
	var key: String = source_hash
	for _candidate: int in range(MAX_CONFLICT_CANDIDATES):
		if is_cancelled():
			return false
		var playthrough_id: int = SaveCatalog.FIRST_NEW_SLOT + key.left(12).hex_to_int() * SaveCatalog.SLOT_STRIDE
		var slot_index: int = SaveCatalog.auto_slot_id(playthrough_id, SaveCatalog.RECOVERY_NUMBER)
		if not _observe_retirement(playthrough_id, retirements, result) and not _store.has_future_snapshot(slot_index):
			var stored: Error = _store_conflict_copy(slot_index, playthrough_id, fork, source_playthrough_id, result)
			if stored != ERR_ALREADY_EXISTS:
				return stored == OK
		key = key.sha256_text()
	return false


func _store_conflict_copy(slot_index: int, playthrough_id: int, fork: SaveData, source_playthrough_id: int, result: SyncResult) -> Error:
	var local: LocalSaveStore.SlotSnapshot = _store.read_slot(slot_index, false)
	if local != null and local.data.cloud_conflict_source != fork.cloud_conflict_source:
		return ERR_ALREADY_EXISTS
	if backend.has_remote_save(LocalSaveStore.slot_filename(slot_index)):
		var directory: DirAccess = DirAccess.create_temp("ludus-save-conflict-download")
		if directory == null:
			return ERR_CANT_CREATE
		var staged: String = directory.get_current_dir().path_join("snapshot.sav")
		var restore_error: Error = _restore_cloud_conflict(
			slot_index,
			staged,
			fork.cloud_conflict_source,
			local == null,
			source_playthrough_id,
			result,
		)
		_remove_temp_directory(directory)
		return restore_error

	if local == null:
		if _store.has_playthrough_files(playthrough_id) or has_playthrough_files(playthrough_id):
			return ERR_ALREADY_EXISTS
		fork.slot_index = slot_index
		fork.playthrough_id = playthrough_id
		fork.is_auto_save = true
		fork.auto_save_number = SaveCatalog.RECOVERY_NUMBER
		if not _store.persist(slot_index, fork, false, source_playthrough_id):
			return ERR_CANT_CREATE
		result.installed.append(slot_index)
	var outgoing: DirAccess = DirAccess.create_temp("ludus-save-conflict-upload")
	if outgoing == null:
		return ERR_CANT_CREATE
	var path: String = outgoing.get_current_dir().path_join("snapshot.sav")
	var staged_upload: LocalSaveStore.StagedUpload = _store.stage_committed(slot_index, path)
	if staged_upload.error != OK or staged_upload.snapshot == null:
		_remove_temp_directory(outgoing)
		return ERR_CANT_CREATE
	var uploaded: bool = _write_cloud_snapshot(slot_index, path, result, source_playthrough_id)
	_remove_temp_directory(outgoing)
	return OK if uploaded else ERR_CANT_CONNECT


func _restore_cloud_conflict(
	slot_index: int,
	staged: String,
	source_hash: String,
	missing_locally: bool,
	source_playthrough_id: int,
	result: SyncResult,
) -> Error:
	var remote: LocalSaveStore.SlotSnapshot = _download_snapshot(slot_index, staged)
	if remote == null:
		return ERR_ALREADY_EXISTS if LocalSaveStore.has_future_version(staged) else ERR_CANT_OPEN
	if remote.data.cloud_conflict_source != source_hash:
		return ERR_ALREADY_EXISTS
	if not missing_locally:
		return OK
	var remote_hash: String = FileAccess.get_sha256(staged)
	if remote_hash.is_empty():
		return ERR_CANT_OPEN
	var error: Error = _store.commit_download(slot_index, remote, "", source_playthrough_id)
	if error == OK:
		_record_revision(slot_index, remote_hash, result)
		result.installed.append(slot_index)
	return error


func _download_snapshot(slot_index: int, staged: String) -> LocalSaveStore.SlotSnapshot:
	if not backend.download(LocalSaveStore.slot_filename(slot_index), staged):
		return null
	return LocalSaveStore.read_snapshot(staged, slot_index)


func _write_cloud_snapshot(slot_index: int, path: String, result: SyncResult, playthrough_id: int = -1, replaced_filename: String = "") -> bool:
	if is_cancelled() or (playthrough_id >= 0 and _store.is_retired(playthrough_id)):
		return false
	var local_hash: String = FileAccess.get_sha256(path)
	if local_hash.is_empty() or not backend.upload(LocalSaveStore.slot_filename(slot_index), path):
		result.failures.append(Failure.new(slot_index, Operation.UPLOAD))
		return false
	if not _record_revision(slot_index, local_hash, result):
		return false
	if replaced_filename == LocalSaveStore.legacy_slot_filename(slot_index) and not backend.delete(replaced_filename):
		result.failures.append(Failure.new(slot_index, Operation.DELETE))
	return true


func _read_cloud_revision(slot_index: int) -> String:
	var path: String = revision_path(slot_index)
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""


func _record_revision(slot_index: int, revision_hash: String, result: SyncResult) -> bool:
	if _read_cloud_revision(slot_index) == revision_hash or LocalSaveStore.write_metadata(revision_path(slot_index), revision_hash):
		return true
	result.failures.append(Failure.new(slot_index, Operation.UPLOAD))
	return false

#endregion


#region Retirement
func reconcile_retirements(cleanup: bool) -> SyncResult:
	var result: SyncResult = SyncResult.new()
	if not backend.is_available():
		return result
	if not _store.load_retirements():
		return _retirement_read_failed(result)
	var files: PackedStringArray = list_files()
	var has_remote_index: bool = files.has(RETIREMENT_INDEX)
	if not has_remote_index and not cleanup:
		return result
	var directory: DirAccess = DirAccess.create_temp("ludus-cloud-retirements")
	if directory == null:
		return _retirement_read_failed(result)
	var root: String = directory.get_current_dir()
	var index: String = root.path_join(RETIREMENT_INDEX)
	var remote: Dictionary[int, bool] = { }
	if (has_remote_index and not _download_retirement_index(index, remote)) or not _remember_remote_retirements(remote, result):
		_remove_temp_directory(directory)
		return _retirement_read_failed(result)
	var merged: Dictionary[int, bool] = remote.duplicate()
	for playthrough_id: int in _store.retired_playthrough_ids():
		merged[playthrough_id] = true
	if not merged.is_empty() and (cleanup or not result.retired.is_empty() or merged != remote):
		_cleanup_remote_snapshots(files, merged, root.path_join("snapshot.sav"), result)
	if merged != remote and not _publish_retirement_index(index, merged):
		result.failures.append(Failure.new(-1, Operation.DELETE))
	_remove_temp_directory(directory)
	return result


func _remember_remote_retirements(ids: Dictionary[int, bool], result: SyncResult) -> bool:
	var added: Array[int] = []
	for playthrough_id: int in ids:
		if not _store.is_retired(playthrough_id):
			added.append(playthrough_id)
	if not _store.remember_retirements(added):
		return false
	result.retired.append_array(added)
	return true


static func _retirement_read_failed(result: SyncResult) -> SyncResult:
	result.retirements_ready = false
	result.failures.append(Failure.new(-1, Operation.DOWNLOAD))
	return result


func _download_retirement_index(path: String, ids: Dictionary[int, bool]) -> bool:
	return backend.download(RETIREMENT_INDEX, path) and LocalSaveStore.parse_retirement_index(FileAccess.get_file_as_string(path), ids)


func _publish_retirement_index(path: String, ids: Dictionary[int, bool]) -> bool:
	# Deleting snapshots may free the cloud file quota needed to publish the marker
	return (
		not is_cancelled() and LocalSaveStore.write_metadata(path, LocalSaveStore.format_retirement_index(ids))
		and backend.upload(RETIREMENT_INDEX, path)
	)


func set_batch_retirements_reconciled(reconciled: bool) -> void:
	_batch_retirements_reconciled = reconciled


func _observe_retirement(playthrough_id: int, retirements: Dictionary[int, bool], result: SyncResult) -> bool:
	if not _store.is_retired(playthrough_id):
		if not retirements.has(playthrough_id):
			return false
		if not _store.remember_retirement(playthrough_id):
			_retirement_read_failed(result)
	if not result.retired.has(playthrough_id):
		result.retired.append(playthrough_id)
	return true


func _cleanup_remote_snapshots(files: PackedStringArray, retired: Dictionary[int, bool], staged: String, result: SyncResult) -> void:
	for slot_index: int in discover_slots(files):
		if is_cancelled():
			return
		var owner: int = SaveCatalog.auto_playthrough_id(slot_index)
		for filename: String in [LocalSaveStore.slot_filename(slot_index), LocalSaveStore.legacy_slot_filename(slot_index)]:
			if files.has(filename):
				_cleanup_remote_snapshot(slot_index, filename, owner, retired, staged, result)


func _cleanup_remote_snapshot(
	slot_index: int,
	filename: String,
	owner: int,
	retired: Dictionary[int, bool],
	staged: String,
	result: SyncResult,
) -> void:
	if is_cancelled():
		return
	if owner < 0:
		if not backend.download(filename, staged):
			result.failures.append(Failure.new(slot_index, Operation.DOWNLOAD))
			return
		var remote: LocalSaveStore.SlotSnapshot = LocalSaveStore.read_snapshot(staged, slot_index)
		if remote == null:
			if not LocalSaveStore.has_future_version(staged):
				result.failures.append(Failure.new(slot_index, Operation.DOWNLOAD))
			return
		owner = SaveCatalog.playthrough_id_for(remote.data)
	if retired.has(owner) and not is_cancelled() and not backend.delete(filename):
		result.failures.append(Failure.new(slot_index, Operation.DELETE))

# TODO Study cloud cleanup if too many files

#endregion
