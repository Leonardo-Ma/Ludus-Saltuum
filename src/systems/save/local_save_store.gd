class_name LocalSaveStore
extends RefCounted

## Stages and validates snapshots before replacing primary, keep previous good save

const SAVE_DIR: String = "user://saves/"
const CORRUPT_SUFFIX: String = ".corrupt_"
const RETIREMENT_SUFFIX: String = ".retired"


class SlotSnapshot:
	var path: String
	var data: SaveData


class StagedUpload:
	var snapshot: SlotSnapshot
	var from_backup: bool = false
	var error: Error = OK


var directory: String
var _commit_lock: Mutex = Mutex.new()


func _init(save_directory: String) -> void:
	directory = save_directory


static func directory_for_account(steam_id: int) -> String:
	return SAVE_DIR.path_join("steam_%d" % steam_id) if steam_id > 0 else SAVE_DIR


#region Snapshots
func persist(slot_index: int, data: SaveData, reuse_unchanged_primary: bool = false) -> bool:
	_commit_lock.lock()
	var persisted: bool = _persist_snapshot(slot_index, data, reuse_unchanged_primary)
	_commit_lock.unlock()
	return persisted


func _persist_snapshot(slot_index: int, data: SaveData, reuse_unchanged_primary: bool) -> bool:
	if data.save_version > SaveData.CURRENT_VERSION or _is_retired(SaveCatalog.playthrough_id_for(data)) or not _recover_slot(slot_index):
		return false
	var previous: SlotSnapshot = _read_candidates(slot_index, true)
	if (
		reuse_unchanged_primary and previous != null and previous.path == slot_path(slot_index)
		and SaveSnapshotCodec.has_same_state(previous.data, data)
	):
		data.save_timestamp = previous.data.save_timestamp
		data.save_modified_at_usec = previous.data.save_modified_at_usec
		return true
	var revision: int = SaveCatalog.revision_usec(previous.data) if previous != null else 0
	data.save_modified_at_usec = maxi(maxi(revision, data.save_modified_at_usec) + 1, int(Time.get_unix_time_from_system() * 1_000_000.0))
	var tmp: String = tmp_path(slot_index)
	var err: Error = SaveSnapshotCodec.write(tmp, data)
	if err != OK:
		push_error("LocalSaveStore: failed writing tmp for slot %d (error %d)" % [slot_index, err])
		return false

	if read_snapshot(tmp, slot_index) == null:
		push_error("LocalSaveStore: tmp verification failed for slot %d, aborting commit" % slot_index)
		return false
	if _replace_primary(slot_index, tmp):
		return true
	if read_snapshot(slot_path(slot_index), slot_index) != null:
		_safe_remove(tmp)
	return false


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
func commit_download(slot_index: int, staged: SlotSnapshot, expected_hash: String) -> Error:
	_commit_lock.lock()
	var error: Error = _commit_download(slot_index, staged, expected_hash)
	_commit_lock.unlock()
	return error


func _commit_download(slot_index: int, staged: SlotSnapshot, expected_hash: String) -> Error:
	if not _recover_slot(slot_index):
		return ERR_CANT_CREATE
	var local: SlotSnapshot = _read_candidates(slot_index, false)
	var current_hash: String = FileAccess.get_sha256(local.path) if local != null else ""
	if current_hash != expected_hash or _is_retired(SaveCatalog.playthrough_id_for(staged.data)):
		return ERR_BUSY
	var pending: String = _install_path(slot_index)
	if DirAccess.copy_absolute(staged.path, pending) != OK or read_snapshot(pending, slot_index) == null:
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


static func _compare_revisions(left: SaveData, right: SaveData) -> int:
	var revision: int = signi(SaveCatalog.revision_usec(left) - SaveCatalog.revision_usec(right))
	return revision if revision != 0 else signi(left.save_timestamp - right.save_timestamp)


func read_slot(slot_index: int, include_pending: bool = true) -> SlotSnapshot:
	_commit_lock.lock()
	var snapshot: SlotSnapshot = _read_candidates(slot_index, include_pending)
	_commit_lock.unlock()
	return snapshot


func has_backup_hash(slot_index: int, expected_hash: String) -> bool:
	_commit_lock.lock()
	var found: bool = false
	for path: String in backup_paths(slot_index):
		if FileAccess.file_exists(path) and FileAccess.get_sha256(path) == expected_hash:
			found = true
			break
	_commit_lock.unlock()
	return found


func _read_candidates(slot_index: int, include_pending: bool) -> SlotSnapshot:
	var base: String = slot_path(slot_index)
	if include_pending or not FileAccess.file_exists(base):
		var download: SlotSnapshot = _read_pending_download(slot_index)
		if download != null:
			return download
	var best: SlotSnapshot = read_snapshot(base, slot_index)
	var candidates: Array[String] = []
	if include_pending:
		candidates.append_array([tmp_path(slot_index), base + ".tmp", _recovery_path(slot_index)])
	if best == null:
		candidates.append_array(backup_paths(slot_index))
	for path: String in candidates:
		var candidate: SlotSnapshot = read_snapshot(path, slot_index)
		if candidate != null and (best == null or _compare_revisions(candidate.data, best.data) > 0):
			best = candidate
	return best


func _read_pending_download(slot_index: int) -> SlotSnapshot:
	var pending: SlotSnapshot = read_snapshot(_install_path(slot_index), slot_index)
	# Earlier builds used the same incoming path for transfer and installation
	if pending == null and not FileAccess.file_exists(slot_path(slot_index)):
		pending = read_snapshot(_legacy_incoming_path(slot_index), slot_index)
	return pending if pending != null and not _is_retired(SaveCatalog.playthrough_id_for(pending.data)) else null


static func read_snapshot(path: String, slot_index: int) -> SlotSnapshot:
	var data: SaveData = SaveSnapshotCodec.read(path)
	if data == null or data.slot_index != slot_index or data.save_version < 1:
		return null
	if (
		data.save_version <= SaveData.CURRENT_VERSION
		and (
			data.save_timestamp < 0 or data.save_modified_at_usec < 0 or not is_finite(data.play_time_seconds)
			or data.play_time_seconds < 0.0 or data.player == null or data.world == null or data.chunks == null
			or data.checkpoint == null or (slot_index >= SaveCatalog.LEGACY_TOTAL_SLOTS and not SaveCatalog.matches_slot_identity(data))
		)
	):
		return null
	var snapshot: SlotSnapshot = SlotSnapshot.new()
	snapshot.path = path
	snapshot.data = data
	return snapshot


## Recover before cleaning interrupted writes; archive unreadable primaries only when replacing them
func recover(slot_index: int) -> bool:
	_commit_lock.lock()
	var recovered: bool = _recover_slot(slot_index)
	_commit_lock.unlock()
	return recovered


func _recover_slot(slot_index: int) -> bool:
	if _has_future_snapshot(slot_index):
		return false
	var best: SlotSnapshot = _read_candidates(slot_index, true)
	var base: String = slot_path(slot_index)
	var tmp: String = tmp_path(slot_index)
	# Preserve backup provenance across offline restarts until a write or download restores primary
	if best != null and best.path != base and not backup_paths(slot_index).has(best.path):
		var staged: String = best.path
		if (
			staged != tmp and staged != _recovery_path(slot_index)
			and staged != _install_path(slot_index) and staged != _legacy_incoming_path(slot_index)
		):
			staged = _recovery_path(slot_index)
			var error: Error = DirAccess.copy_absolute(best.path, staged)
			if error != OK:
				push_error("LocalSaveStore: failed staging recovery for slot %d (%d)" % [slot_index, error])
				return false
		if not _replace_primary(slot_index, staged):
			return false
	for path: String in [tmp, base + ".tmp", _recovery_path(slot_index), _install_path(slot_index), _legacy_incoming_path(slot_index)]:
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
		var protect_unknown_header: bool = path == slot_path(slot_index) or backup_paths(slot_index).has(path)
		if SaveSnapshotCodec.has_future_version(path, protect_unknown_header):
			return true
	return false


## Checks schema before ResourceLoader resolves dependencies that may only exist in a newer build
static func has_future_version(path: String) -> bool:
	return SaveSnapshotCodec.has_future_version(path)


func tmp_path(slot_index: int) -> String:
	return slot_path(slot_index).get_basename() + "_tmp.tres"


func backup_path(slot_index: int) -> String:
	return slot_path(slot_index).get_basename() + "_bak.tres"


func _recovery_path(slot_index: int) -> String:
	return slot_path(slot_index).get_basename() + "_recover.tres"


func _install_path(slot_index: int) -> String:
	return slot_path(slot_index).get_basename() + "_install.tres"


func _legacy_incoming_path(slot_index: int) -> String:
	return slot_path(slot_index).get_basename() + "_incoming.tres"
#endregion


#region Paths and discovery
static func slot_filename(slot_index: int) -> String:
	return "slot_%d.tres" % slot_index


func backup_paths(slot_index: int) -> Array[String]:
	var base: String = slot_path(slot_index)
	var backup: String = backup_path(slot_index)
	return [backup, backup + ".old", base + ".bak", base + ".bak.old"]


func snapshot_paths(slot_index: int) -> Array[String]:
	var base: String = slot_path(slot_index)
	var paths: Array[String] = backup_paths(slot_index)
	paths.append_array(
		[tmp_path(slot_index), base + ".tmp", _recovery_path(slot_index), _install_path(slot_index), _legacy_incoming_path(slot_index), base]
	)
	return paths


func discover_slots() -> Array[int]:
	var slots: Dictionary[int, bool] = { }
	for slot_index: int in range(SaveCatalog.LEGACY_TOTAL_SLOTS):
		slots[slot_index] = true
	for filename: String in DirAccess.get_files_at(directory):
		var slot_index: int = parse_slot_id(filename)
		if SaveCatalog.is_slot_id(slot_index):
			slots[slot_index] = true
	return slots.keys()


static func parse_slot_id(filename: String) -> int:
	if not filename.begins_with("slot_"):
		return -1
	var number: String = filename.trim_prefix("slot_").get_slice(".", 0).get_slice("_", 0)
	return number.to_int() if number.is_valid_int() else -1


func has_playthrough_files(playthrough_id: int) -> bool:
	for offset: int in range(SaveCatalog.RECOVERY_NUMBER + 1):
		if snapshot_paths(playthrough_id + offset).any(FileAccess.file_exists):
			return true
	return false

#endregion


#region Retirement
func is_retired(playthrough_id: int) -> bool:
	_commit_lock.lock()
	var retired: bool = _is_retired(playthrough_id)
	_commit_lock.unlock()
	return retired


func _is_retired(playthrough_id: int) -> bool:
	return FileAccess.file_exists(retirement_path(playthrough_id))


func remember_retirement(playthrough_id: int) -> bool:
	var marker: String = retirement_filename(playthrough_id)
	var path: String = retirement_path(playthrough_id)
	_commit_lock.lock()
	var remembered: bool = FileAccess.file_exists(path) or write_metadata(path, marker)
	_commit_lock.unlock()
	return remembered


func retirement_path(playthrough_id: int) -> String:
	return directory.path_join(retirement_filename(playthrough_id))


static func retirement_filename(playthrough_id: int) -> String:
	return "playthrough_%d%s" % [playthrough_id, RETIREMENT_SUFFIX]


static func retirement_ids(filenames: PackedStringArray) -> Array[int]:
	var ids: Array[int] = []
	for filename: String in filenames:
		if not filename.begins_with("playthrough_") or not filename.ends_with(RETIREMENT_SUFFIX):
			continue
		var number: String = filename.trim_prefix("playthrough_").trim_suffix(RETIREMENT_SUFFIX)
		var playthrough_id: int = number.to_int()
		if SaveCatalog.is_playthrough_id(playthrough_id) and filename == retirement_filename(playthrough_id):
			ids.append(playthrough_id)
	return ids


func remove_retired_snapshots(playthrough_ids: Array[int]) -> Array[int]:
	var retired: Dictionary[int, bool] = { }
	for playthrough_id: int in playthrough_ids:
		retired[playthrough_id] = true
	_commit_lock.lock()
	var changed: Array[int] = []
	for slot_index: int in discover_slots():
		if _remove_owned_snapshot_paths(slot_index, retired):
			changed.append(slot_index)
	_commit_lock.unlock()
	return changed


## Legacy autosave filenames can hold snapshots from different playthroughs
func _remove_owned_snapshot_paths(slot_index: int, retired: Dictionary[int, bool]) -> bool:
	var dedicated: bool = retired.has(SaveCatalog.auto_playthrough_id(slot_index))
	var changed: bool = false
	for path: String in snapshot_paths(slot_index):
		if not FileAccess.file_exists(path):
			continue
		if dedicated:
			changed = remove_if_present(path) or changed
			continue
		if not SaveCatalog.is_playthrough_id(slot_index):
			continue
		var snapshot: SlotSnapshot = read_snapshot(path, slot_index)
		if snapshot != null and retired.has(SaveCatalog.playthrough_id_for(snapshot.data)):
			if remove_if_present(path):
				changed = true
	return changed

#endregion


#region File operations
static func remove_if_present(path: String) -> bool:
	return not FileAccess.file_exists(path) or _safe_remove(path)


static func write_metadata(path: String, value: String) -> bool:
	var staged: String = path + ".tmp"
	var file: FileAccess = FileAccess.open(staged, FileAccess.WRITE)
	if file == null or not file.store_string(value):
		return false
	file.flush()
	var wrote: bool = file.get_error() == OK
	file.close()
	return wrote and _safe_rename(staged, path)

#endregion
