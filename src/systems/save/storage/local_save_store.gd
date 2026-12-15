class_name LocalSaveStore
extends RefCounted

## Stages and validates snapshots before replacing primary, keep previous good save

const SAVE_DIR: String = "user://saves/"
const SLOT_EXTENSION: String = ".sav"
const RETIREMENT_INDEX: String = "playthroughs.retired"
const RETIREMENT_HEADER: String = "retirements-v1"
const CORRUPT_SUFFIX: String = ".corrupt_"

const LEGACY_SLOT_EXTENSION: String = ".tres"


class SlotSnapshot:
	var path: String
	var data: SaveData


class StagedUpload:
	var snapshot: SlotSnapshot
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


func _persist_snapshot(slot_index: int, data: SaveData, reuse_unchanged_primary: bool, update_gameplay_revision: bool = true) -> bool:
	if data.save_version > SaveData.CURRENT_VERSION or _is_retired(SaveCatalog.playthrough_id_for(data)) or not _recover_slot(slot_index):
		return false
	var previous: SlotSnapshot = _read_candidates(slot_index, true)
	if update_gameplay_revision and previous != null:
		if (
			SaveCatalog.playthrough_id_for(previous.data) == SaveCatalog.playthrough_id_for(data)
			and previous.data.display_name_modified_at_usec > data.display_name_modified_at_usec
		):
			data.display_name = previous.data.display_name
			data.display_name_modified_at_usec = previous.data.display_name_modified_at_usec
	if (
		reuse_unchanged_primary and previous != null and previous.path == slot_path(slot_index)
		and SaveSnapshotCodec.has_same_state(previous.data, data)
	):
		data.save_timestamp = previous.data.save_timestamp
		data.save_modified_at_usec = previous.data.save_modified_at_usec
		data.thumbnail_webp = previous.data.thumbnail_webp
		_remove_legacy_snapshots(slot_index)
		return true
	if update_gameplay_revision:
		var revision: int = SaveCatalog.revision_usec(previous.data) if previous != null else 0
		data.save_modified_at_usec = _next_revision_usec(maxi(revision, data.save_modified_at_usec))
	var tmp: String = tmp_path(slot_index)
	var err: Error = SaveSnapshotCodec.write(tmp, data)
	if err != OK:
		push_error("LocalSaveStore: failed writing tmp for slot %d (error %d)" % [slot_index, err])
		return false

	var verified: SlotSnapshot = read_snapshot(tmp, slot_index)
	if verified == null:
		push_error("LocalSaveStore: tmp verification failed for slot %d, aborting commit" % [slot_index])
		return false
	if _replace_primary(slot_index, tmp):
		data.thumbnail_webp = verified.data.thumbnail_webp
		_remove_legacy_snapshots(slot_index)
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
	var snapshot: SlotSnapshot = _read_candidates(slot_index, true)
	if snapshot == null or SaveCatalog.playthrough_id_for(snapshot.data) != playthrough_id or _is_retired(playthrough_id):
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
func commit_download(slot_index: int, staged: SlotSnapshot, expected_hash: String, source_playthrough_id: int = -1) -> Error:
	_commit_lock.lock()
	var error: Error = ERR_BUSY
	if not _load_retirements():
		error = ERR_FILE_CORRUPT
	elif source_playthrough_id < 0 or not _is_retired(source_playthrough_id):
		error = _commit_download(slot_index, staged, expected_hash)
	_commit_lock.unlock()
	return error


func _commit_download(slot_index: int, staged: SlotSnapshot, expected_hash: String) -> Error:
	if staged == null or staged.data == null or staged.data.save_version > SaveData.CURRENT_VERSION:
		return ERR_INVALID_DATA
	if _is_retired(SaveCatalog.playthrough_id_for(staged.data)):
		return ERR_BUSY
	if not _recover_slot(slot_index):
		return ERR_CANT_CREATE
	var local: SlotSnapshot = _read_candidates(slot_index, false)
	var current_hash: String = FileAccess.get_sha256(local.path) if local != null else ""
	if current_hash != expected_hash:
		return ERR_BUSY
	var pending: String = _install_path(slot_index)
	if DirAccess.copy_absolute(staged.path, pending) != OK or read_snapshot(pending, slot_index) == null:
		remove_if_present(pending)
		return ERR_CANT_CREATE
	if _replace_primary(slot_index, pending):
		_remove_legacy_snapshots(slot_index)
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


func read_slot(slot_index: int, include_pending: bool = true) -> SlotSnapshot:
	_commit_lock.lock()
	var snapshot: SlotSnapshot = _read_candidates(slot_index, include_pending) if _load_retirements() else null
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
		var legacy_base: String = legacy_slot_path(slot_index)
		candidates.append_array(
			[
				tmp_path(slot_index),
				base + ".tmp",
				legacy_base.get_basename() + "_tmp" + LEGACY_SLOT_EXTENSION,
				legacy_base + ".tmp",
				_recovery_path(slot_index),
			]
		)
	if best == null:
		candidates.append_array(backup_paths(slot_index))
	for path: String in candidates:
		var candidate: SlotSnapshot = read_snapshot(path, slot_index)
		if candidate != null and (best == null or SaveCatalog.compare_snapshot_revisions(candidate.data, best.data) > 0):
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
	if data == null or data.slot_index != slot_index or data.save_version < 1 or data.display_name_modified_at_usec < 0:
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
	var recovered: bool = _load_retirements() and _recover_slot(slot_index)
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
	var legacy_base: String = legacy_slot_path(slot_index)
	var temp_paths: Array[String] = [
		tmp,
		base + ".tmp",
		legacy_base.get_basename() + "_tmp" + LEGACY_SLOT_EXTENSION,
		legacy_base + ".tmp",
		_recovery_path(slot_index),
		_install_path(slot_index),
		_legacy_incoming_path(slot_index),
	]
	for path: String in temp_paths:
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


## Checks schema before ResourceLoader resolves dependencies that may only exist in a newer build
static func has_future_version(path: String) -> bool:
	return SaveSnapshotCodec.has_future_version(path)


func backup_path(slot_index: int) -> String:
	return slot_path(slot_index).get_basename() + "_bak" + SLOT_EXTENSION


func tmp_path(slot_index: int) -> String:
	return slot_path(slot_index).get_basename() + "_tmp" + SLOT_EXTENSION


func _install_path(slot_index: int) -> String:
	return slot_path(slot_index).get_basename() + "_install" + SLOT_EXTENSION


func _recovery_path(slot_index: int) -> String:
	return slot_path(slot_index).get_basename() + "_recover.tres"


func _legacy_incoming_path(slot_index: int) -> String:
	return slot_path(slot_index).get_basename() + "_incoming.tres"
#endregion


#region Paths and discovery
static func slot_filename(slot_index: int) -> String:
	return "slot_%d%s" % [slot_index, SLOT_EXTENSION]


static func legacy_slot_filename(slot_index: int) -> String:
	return "slot_%d%s" % [slot_index, LEGACY_SLOT_EXTENSION]


func legacy_slot_path(slot_index: int) -> String:
	return directory.path_join(legacy_slot_filename(slot_index))


func backup_paths(slot_index: int) -> Array[String]:
	var base: String = slot_path(slot_index)
	var backup: String = backup_path(slot_index)
	var legacy_base: String = legacy_slot_path(slot_index)
	var legacy_backup: String = legacy_base.get_basename() + "_bak" + LEGACY_SLOT_EXTENSION
	return [
		backup,
		backup + ".old",
		base + ".bak",
		base + ".bak.old",
		legacy_base,
		legacy_backup,
		legacy_backup + ".old",
		legacy_base + ".bak",
		legacy_base + ".bak.old",
	]


func snapshot_paths(slot_index: int) -> Array[String]:
	var base: String = slot_path(slot_index)
	var paths: Array[String] = backup_paths(slot_index)
	paths.append_array([tmp_path(slot_index), base + ".tmp", _install_path(slot_index), base])
	for path: String in _legacy_snapshot_paths(slot_index):
		if not paths.has(path):
			paths.append(path)
	return paths


func _legacy_snapshot_paths(slot_index: int) -> Array[String]:
	var legacy_base: String = legacy_slot_path(slot_index)
	var legacy_backup: String = legacy_base.get_basename() + "_bak" + LEGACY_SLOT_EXTENSION
	return [
		legacy_base,
		legacy_backup,
		legacy_backup + ".old",
		legacy_base + ".bak",
		legacy_base + ".bak.old",
		legacy_base.get_basename() + "_tmp" + LEGACY_SLOT_EXTENSION,
		legacy_base + ".tmp",
		_recovery_path(slot_index),
		_legacy_incoming_path(slot_index),
	]


func _remove_legacy_snapshots(slot_index: int) -> void:
	for path: String in _legacy_snapshot_paths(slot_index):
		remove_if_present(path)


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
