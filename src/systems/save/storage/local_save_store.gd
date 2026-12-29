class_name LocalSaveStore
extends RefCounted

## Stages and validates snapshots before replacing primary, keep previous good save

const SAVE_DIR: String = "user://saves/"
## Namespace for current save format, including local and cloud retirement index
const SAVE_NAMESPACE: String = "autosave_"
const SLOT_EXTENSION: String = ".sav"
const RETIREMENT_INDEX: String = SAVE_NAMESPACE + "playthroughs.retired"
const RETIREMENT_HEADER: String = "retirements-v1"
const CORRUPT_SUFFIX: String = ".corrupt_"


class StagedUpload:
	var snapshot: SaveReadResult
	var from_backup: bool = false
	var error: Error = OK


var directory: String
var _commit_lock: Mutex = Mutex.new()
var _retired_playthroughs: Dictionary[int, bool] = { }
var _retirements_loaded: bool = false


func _init(save_directory: String) -> void:
	directory = save_directory


static func directory_for_account(steam_id: int) -> String:
	return SAVE_DIR.path_join("steam_%d" % steam_id) if steam_id > 0 else SAVE_DIR


#region Snapshots
func persist(slot_index: int, data: SaveData, reuse_unchanged_primary: bool = false, source_playthrough_id: int = -1) -> bool:
	_commit_lock.lock()
	var persisted: bool = (
		_load_retirements() and (source_playthrough_id < 0 or not _is_retired(source_playthrough_id))
		and _persist_snapshot(slot_index, data, reuse_unchanged_primary)
	)
	_commit_lock.unlock()
	return persisted


## Keeps revision of [param data], so copy of older progress does not pass as newest save
func persist_copy(slot_index: int, data: SaveData) -> bool:
	_commit_lock.lock()
	var persisted: bool = _load_retirements() and _persist_snapshot(slot_index, data, false, false)
	_commit_lock.unlock()
	return persisted


func _persist_snapshot(slot_index: int, data: SaveData, reuse_unchanged_primary: bool, update_gameplay_revision: bool = true) -> bool:
	if (
		data.get_slot_index() != slot_index or not SaveCatalog.has_valid_slot_identity(data)
		or _is_retired(data.playthrough_id) or not _recover_slot(slot_index)
	):
		return false
	var previous: SaveReadResult = _read_candidates(slot_index, true)
	if update_gameplay_revision and previous != null and previous.data.display_name_modified_at_usec > data.display_name_modified_at_usec:
		data.display_name = previous.data.display_name
		data.display_name_modified_at_usec = previous.data.display_name_modified_at_usec
	if (
		reuse_unchanged_primary and previous != null and previous.path == slot_path(slot_index)
		and SaveSnapshotCodec.has_same_state(previous.data, data)
	):
		data.save_timestamp = previous.data.save_timestamp
		data.save_modified_at_usec = previous.data.save_modified_at_usec
		data.thumbnail_webp = previous.data.thumbnail_webp
		return true
	if update_gameplay_revision:
		var revision: int = previous.data.save_modified_at_usec if previous != null else 0
		data.save_modified_at_usec = _next_revision_usec(maxi(revision, data.save_modified_at_usec))
	var tmp: String = tmp_path(slot_index)
	var err: Error = SaveSnapshotCodec.write(tmp, data)
	if err != OK:
		push_error("LocalSaveStore: failed writing tmp for slot %d (error %d)" % [slot_index, err])
		return false

	var verified: SaveReadResult = read_snapshot(tmp, slot_index)
	if verified == null:
		push_error("LocalSaveStore: tmp verification failed for slot %d, aborting commit" % [slot_index])
		return false
	if _replace_primary(slot_index, tmp):
		data.thumbnail_webp = verified.data.thumbnail_webp
		return true
	if read_snapshot(slot_path(slot_index), slot_index) != null:
		_safe_remove(tmp)
	return false


## Read and rename under same lock so a cloud download cannot change the snapshot between them
func rename_playthrough_snapshot(slot_index: int, playthrough_id: int, display_name: String, name_revision: int) -> SaveData:
	_commit_lock.lock()
	var data: SaveData = _rename_playthrough_snapshot(slot_index, playthrough_id, display_name, name_revision) if _load_retirements() else null
	_commit_lock.unlock()
	return data


func _rename_playthrough_snapshot(slot_index: int, playthrough_id: int, display_name: String, name_revision: int) -> SaveData:
	var snapshot: SaveReadResult = _read_candidates(slot_index, true)
	if snapshot == null or snapshot.data.playthrough_id != playthrough_id or _is_retired(playthrough_id):
		return null
	var data: SaveData = snapshot.data
	data.display_name = display_name
	data.display_name_modified_at_usec = _next_revision_usec(maxi(data.display_name_modified_at_usec, name_revision))
	return data if _persist_snapshot(slot_index, data, false, false) else null


static func _next_revision_usec(previous_revision: int) -> int:
	return maxi(previous_revision + 1, int(Time.get_unix_time_from_system() * 1_000_000.0))


## Copies committed bytes for cloud I/O without keeping a disk lock during transfer
func stage_committed(slot_index: int, destination: String) -> StagedUpload:
	_commit_lock.lock()
	var staged: StagedUpload = StagedUpload.new()
	staged.snapshot = _read_candidates(slot_index, false)
	if staged.snapshot != null:
		staged.from_backup = staged.snapshot.path != slot_path(slot_index)
		staged.error = DirAccess.copy_absolute(staged.snapshot.path, destination)
		staged.snapshot.path = destination
	_commit_lock.unlock()
	return staged


## Installs download only while local state still matches reconciliation input
func commit_download(slot_index: int, staged: SaveReadResult, expected_hash: String, source_playthrough_id: int = -1) -> Error:
	_commit_lock.lock()
	var error: Error = ERR_BUSY
	if not _load_retirements():
		error = ERR_FILE_CORRUPT
	elif source_playthrough_id < 0 or not _is_retired(source_playthrough_id):
		error = _commit_download(slot_index, staged, expected_hash)
	_commit_lock.unlock()
	return error


func _commit_download(slot_index: int, staged: SaveReadResult, expected_hash: String) -> Error:
	if staged == null or staged.data == null:
		return ERR_INVALID_DATA
	if _is_retired(staged.data.playthrough_id):
		return ERR_BUSY
	if not _recover_slot(slot_index):
		return ERR_CANT_CREATE
	var local: SaveReadResult = _read_candidates(slot_index, false)
	var current_hash: String = FileAccess.get_sha256(local.path) if local != null else ""
	if current_hash != expected_hash:
		return ERR_BUSY
	var pending: String = _install_path(slot_index)
	if DirAccess.copy_absolute(staged.path, pending) != OK or read_snapshot(pending, slot_index) == null:
		remove_if_present(pending)
		return ERR_CANT_CREATE
	if _replace_primary(slot_index, pending):
		return OK
	if read_snapshot(slot_path(slot_index), slot_index) != null:
		remove_if_present(pending)
	return ERR_CANT_CREATE


func _replace_primary(slot_index: int, staged: String) -> bool:
	if _has_future_snapshot(slot_index):
		return false
	var base: String = slot_path(slot_index)
	if not FileAccess.file_exists(base):
		return _safe_rename(staged, base)

	var previous: String = backup_path(slot_index)
	if read_snapshot(base, slot_index) == null:
		previous = "%s%s%d_%d" % [base, CORRUPT_SUFFIX, int(Time.get_unix_time_from_system()), Time.get_ticks_usec()]
		return _install_primary(base, previous, staged)

	var displaced: String = previous + ".old"
	if FileAccess.file_exists(previous) and not _safe_rename(previous, displaced):
		return false
	if not _install_primary(base, previous, staged):
		if not FileAccess.file_exists(previous) and FileAccess.file_exists(displaced):
			_safe_rename(displaced, previous)
		return false
	remove_if_present(displaced)
	return true


static func _install_primary(base: String, previous: String, staged: String) -> bool:
	if not _safe_rename(base, previous):
		return false
	if not _safe_rename(staged, base):
		_safe_rename(previous, base)
		return false
	return true


func slot_path(slot_index: int) -> String:
	return directory.path_join(slot_filename(slot_index))


## Selects readable snapshot with diagnostics from rejected candidates and selected snapshot
func read_slot_report(slot_index: int, include_pending: bool = true) -> SaveReadResult:
	_commit_lock.lock()
	var result: SaveReadResult = SaveReadResult.new()
	if _load_retirements():
		result = _read_candidates_report(slot_index, include_pending)
	else:
		result.issues.append("%s - Could not load playthrough retirements" % directory)
	_commit_lock.unlock()
	return result


func read_slot(slot_index: int, include_pending: bool = true) -> SaveReadResult:
	var result: SaveReadResult = read_slot_report(slot_index, include_pending)
	return result if result.data != null else null


func _read_candidates(slot_index: int, include_pending: bool) -> SaveReadResult:
	var result: SaveReadResult = _read_candidates_report(slot_index, include_pending)
	return result if result.data != null else null


func _read_candidates_report(slot_index: int, include_pending: bool) -> SaveReadResult:
	var rejections: Array[String] = []
	var base: String = slot_path(slot_index)
	if include_pending or not FileAccess.file_exists(base):
		var download: SaveReadResult = read_snapshot_report(_install_path(slot_index), slot_index)
		if download.data != null and not _is_retired(download.data.playthrough_id):
			return download
		if download.data == null:
			rejections.append_array(download.issues)
	var best: SaveReadResult = read_snapshot_report(base, slot_index)
	if best.data == null:
		rejections.append_array(best.issues)
	var candidates: Array[String] = []
	if include_pending:
		candidates.append(tmp_path(slot_index))
	if best.data == null:
		candidates.append_array(backup_paths(slot_index))
	for path: String in candidates:
		var candidate: SaveReadResult = read_snapshot_report(path, slot_index)
		if candidate.data == null:
			rejections.append_array(candidate.issues)
		elif best.data == null or SaveCatalog.compare_snapshot_revisions(candidate.data, best.data) > 0:
			best = candidate
	if best.data != null:
		rejections.append_array(best.issues)
	best.issues = rejections
	return best


## Returns valid snapshot with decoding diagnostics, or rejection details
static func read_snapshot_report(path: String, slot_index: int) -> SaveReadResult:
	var result: SaveReadResult = SaveSnapshotCodec.read_report(path)
	var data: SaveData = result.data
	if data == null:
		return result
	if (
		data.get_slot_index() != slot_index or data.display_name_modified_at_usec < 0 or data.save_timestamp < 0 or data.save_modified_at_usec < 0
		or not is_finite(data.play_time_seconds) or data.play_time_seconds < 0.0 or not SaveCatalog.has_valid_slot_identity(data)
	):
		result.issues.append("%s - Invalid snapshot metadata or slot identity, snapshot rejected" % path)
		result.data = null
	return result


static func read_snapshot(path: String, slot_index: int) -> SaveReadResult:
	var result: SaveReadResult = read_snapshot_report(path, slot_index)
	return result if result.data != null else null


## Recover before cleaning interrupted writes; archive unreadable primaries only when replacing them
func recover(slot_index: int) -> bool:
	_commit_lock.lock()
	var recovered: bool = _load_retirements() and _recover_slot(slot_index, true)
	_commit_lock.unlock()
	return recovered


func _recover_slot(slot_index: int, report_issues: bool = false) -> bool:
	if _has_future_snapshot(slot_index):
		return false
	var best: SaveReadResult = _read_candidates_report(slot_index, true)
	if report_issues:
		for issue: String in best.issues:
			push_warning("LocalSaveStore: %s" % issue)
	var base: String = slot_path(slot_index)
	var tmp: String = tmp_path(slot_index)
	# Preserve backup provenance across offline restarts until a write or download restores primary
	if best.data != null and best.path != base and not backup_paths(slot_index).has(best.path):
		if not _replace_primary(slot_index, best.path):
			return false
	for path: String in [tmp, _install_path(slot_index)]:
		if FileAccess.file_exists(path) and not _safe_remove(path):
			return false
	return true


static func _safe_remove(path: String) -> bool:
	var err: int = DirAccess.remove_absolute(path)
	if err != OK:
		push_error("LocalSaveStore: failed removing %s (%d)" % [path, err])
		return false
	return true


static func _safe_rename(from: String, to: String) -> bool:
	var err: int = DirAccess.rename_absolute(from, to)
	if err != OK:
		push_error("LocalSaveStore: failed renaming %s -> %s (%d)" % [from, to, err])
		return false
	return true


func has_future_snapshot(slot_index: int) -> bool:
	_commit_lock.lock()
	var future: bool = _has_future_snapshot(slot_index)
	_commit_lock.unlock()
	return future


func _has_future_snapshot(slot_index: int) -> bool:
	for path: String in snapshot_paths(slot_index):
		if has_future_version(path):
			return true
	return false


## Checks schema before decoding fields that may only exist in a newer build
static func has_future_version(path: String) -> bool:
	return SaveSnapshotCodec.has_future_version(path)


func backup_path(slot_index: int) -> String:
	return slot_path(slot_index).get_basename() + "_bak" + SLOT_EXTENSION


func tmp_path(slot_index: int) -> String:
	return slot_path(slot_index).get_basename() + "_tmp" + SLOT_EXTENSION


func _install_path(slot_index: int) -> String:
	return slot_path(slot_index).get_basename() + "_install" + SLOT_EXTENSION

#endregion


#region Paths and discovery
static func slot_filename(slot_index: int) -> String:
	return "%s%d%s" % [SAVE_NAMESPACE, slot_index, SLOT_EXTENSION]


func backup_paths(slot_index: int) -> Array[String]:
	var backup: String = backup_path(slot_index)
	return [backup, backup + ".old"]


func snapshot_paths(slot_index: int) -> Array[String]:
	var paths: Array[String] = backup_paths(slot_index)
	paths.append_array([tmp_path(slot_index), _install_path(slot_index), slot_path(slot_index)])
	return paths


## Lists files under lock so replacements in progress never look missing
func discover_slots() -> Array[int]:
	_commit_lock.lock()
	var slots: Dictionary[int, bool] = { }
	for filename: String in DirAccess.get_files_at(directory):
		var slot_index: int = parse_slot_id(filename)
		if SaveCatalog.is_slot_id(slot_index) and snapshot_paths(slot_index).has(directory.path_join(filename)):
			slots[slot_index] = true
	_commit_lock.unlock()
	return slots.keys()


static func parse_slot_id(filename: String) -> int:
	if not filename.begins_with(SAVE_NAMESPACE):
		return -1
	var number: String = filename.trim_prefix(SAVE_NAMESPACE).get_slice(".", 0).get_slice("_", 0)
	return number.to_int() if number.is_valid_int() else -1


func has_playthrough_files(playthrough_id: int) -> bool:
	for number: int in range(1, SaveCatalog.RECOVERY_NUMBER + 1):
		if snapshot_paths(SaveCatalog.auto_slot_id(playthrough_id, number)).any(FileAccess.file_exists):
			return true
	return false

#endregion


#region Retirement
## Loads committed retirement IDs and restores interrupted index replacements
func load_retirements() -> bool:
	_commit_lock.lock()
	var loaded: bool = _load_retirements()
	_commit_lock.unlock()
	return loaded


func _load_retirements() -> bool:
	if _retirements_loaded:
		return true
	var save_dir: DirAccess = DirAccess.open(directory)
	if save_dir == null or save_dir.dir_exists(RETIREMENT_INDEX):
		return false
	var path: String = directory.path_join(RETIREMENT_INDEX)
	var previous: String = path + ".bak"
	var ids: Dictionary[int, bool] = { }
	if FileAccess.file_exists(path):
		if not parse_retirement_index(FileAccess.get_file_as_string(path), ids):
			return false
	elif FileAccess.file_exists(previous):
		if not parse_retirement_index(FileAccess.get_file_as_string(previous), ids) or not _safe_rename(previous, path):
			return false
	remove_if_present(previous)
	remove_if_present(path + ".tmp")
	_retired_playthroughs = ids
	_retirements_loaded = true
	return true


## Returns a snapshot of committed IDs for cleanup and synchronization
func retired_playthrough_ids() -> Array[int]:
	_commit_lock.lock()
	var ids: Array[int] = _retired_playthroughs.keys() if _load_retirements() else []
	_commit_lock.unlock()
	return ids


func is_retired(playthrough_id: int) -> bool:
	_commit_lock.lock()
	var retired: bool = _load_retirements() and _is_retired(playthrough_id)
	_commit_lock.unlock()
	return retired


func _is_retired(playthrough_id: int) -> bool:
	return _retired_playthroughs.has(playthrough_id)


func remember_retirement(playthrough_id: int) -> bool:
	return remember_retirements([playthrough_id])


## Commits a batch before exposing any new IDs to save workers
func remember_retirements(playthrough_ids: Array[int]) -> bool:
	_commit_lock.lock()
	var remembered: bool = _load_retirements() and _remember_retirements(playthrough_ids)
	_commit_lock.unlock()
	return remembered


func _remember_retirements(playthrough_ids: Array[int]) -> bool:
	if playthrough_ids.is_empty():
		return true
	var ids: Dictionary[int, bool] = _retired_playthroughs.duplicate()
	for playthrough_id: int in playthrough_ids:
		if not SaveCatalog.is_playthrough_id(playthrough_id):
			return false
		ids[playthrough_id] = true
	if ids.size() == _retired_playthroughs.size():
		return true
	var path: String = directory.path_join(RETIREMENT_INDEX)
	if not write_metadata(path, format_retirement_index(ids), path + ".bak"):
		return false
	_retired_playthroughs = ids
	return true


static func parse_retirement_index(source: String, ids: Dictionary[int, bool]) -> bool:
	var lines: PackedStringArray = source.trim_suffix("\n").split("\n")
	if lines[0] != RETIREMENT_HEADER or not source.ends_with("\n"):
		return false
	var parsed: Dictionary[int, bool] = { }
	for line: String in lines.slice(1):
		var playthrough_id: int = line.to_int()
		if not SaveCatalog.is_playthrough_id(playthrough_id) or line != str(playthrough_id):
			return false
		parsed[playthrough_id] = true
	ids.merge(parsed)
	return true


static func format_retirement_index(ids: Dictionary[int, bool]) -> String:
	var sorted_ids: Array[int] = ids.keys()
	sorted_ids.sort()
	var lines: PackedStringArray = PackedStringArray([RETIREMENT_HEADER])
	for playthrough_id: int in sorted_ids:
		lines.append(str(playthrough_id))
	return "\n".join(lines) + "\n"


## Each slot belongs to one playthrough, so its owner is known without reading snapshots
func remove_retired_snapshots(playthrough_ids: Array[int]) -> void:
	_commit_lock.lock()
	for slot_index: int in discover_slots():
		if playthrough_ids.has(SaveCatalog.auto_playthrough_id(slot_index)):
			for path: String in snapshot_paths(slot_index):
				remove_if_present(path)
	_commit_lock.unlock()

#endregion


#region File operations
static func remove_if_present(path: String) -> bool:
	return not FileAccess.file_exists(path) or _safe_remove(path)


static func write_metadata(path: String, value: String, previous: String = "") -> bool:
	var staged: String = path + ".tmp"
	var file: FileAccess = FileAccess.open(staged, FileAccess.WRITE)
	if file == null or not file.store_string(value):
		return false
	file.flush()
	var wrote: bool = file.get_error() == OK
	file.close()
	if not wrote:
		return false
	if previous.is_empty() or not FileAccess.file_exists(path):
		return _safe_rename(staged, path)
	if not _install_primary(path, previous, staged):
		return false
	remove_if_present(previous)
	return true

#endregion
