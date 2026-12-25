class_name SaveRepository
extends RefCounted

## Keeps local snapshot storage and its browser catalog in sync, and answers save queries [br]
## [param include_pending] reads interrupted writes and staged downloads; pass false while background write runs

var store: LocalSaveStore
var _catalog: SaveCatalog = SaveCatalog.new()
var _crypto: Crypto = Crypto.new()


func _init(save_directory: String) -> void:
	store = LocalSaveStore.new(save_directory)


#region Indexing
func index_slot(slot_index: int, include_pending: bool) -> void:
	var snapshot: SaveReadResult = store.read_slot(slot_index, include_pending)
	if snapshot != null:
		index_snapshot(snapshot.data)
	else:
		_catalog.erase_slot(slot_index)


func index_snapshot(data: SaveData) -> void:
	if SaveCatalog.has_valid_slot_identity(data) and not store.is_retired(data.playthrough_id):
		_catalog.index_snapshot(data)
	else:
		_catalog.erase_slot(data.get_slot_index())


## Removes retired playthroughs from catalog and disk
func retire(playthrough_ids: Array[int]) -> void:
	for playthrough_id: int in playthrough_ids:
		_catalog.retire_playthrough(playthrough_id)
	store.remove_retired_snapshots(playthrough_ids)


## Hides playthrough from browser without touching its files
func unlist_playthrough(playthrough_id: int) -> void:
	_catalog.retire_playthrough(playthrough_id)


## Drops catalog entries whose files were removed outside game and returns their slots
func drop_missing_slots() -> Array[int]:
	return _catalog.retain_slots(store.discover_slots())


## Recovers interrupted writes in local and [param extra_slots] and indexes them. Returns slots whose recovery succeeded
func recover_slots(extra_slots: Array[int], include_pending: bool) -> Array[int]:
	var slots: Array[int] = store.discover_slots()
	for slot_index: int in extra_slots:
		if not slots.has(slot_index):
			slots.append(slot_index)
	var recovered: Array[int] = []
	for slot_index: int in slots:
		if store.recover(slot_index):
			recovered.append(slot_index)
		index_slot(slot_index, include_pending)
	return recovered

#endregion


#region Queries
## Returns diagnostics from rejected candidates and selected snapshot
func get_slot_report(slot_index: int, include_pending: bool) -> SaveReadResult:
	if not SaveCatalog.is_slot_id(slot_index):
		return SaveReadResult.new()
	var result: SaveReadResult = store.read_slot_report(slot_index, include_pending)
	if result.data != null and store.is_retired(result.data.playthrough_id):
		result.data = null
	return result


func get_slot_data(slot_index: int, include_pending: bool) -> SaveData:
	return get_slot_report(slot_index, include_pending).data


func has_any_save() -> bool:
	return _catalog.has_entries()


## Lists newest snapshot metadata for each playthrough
func get_browse_entries() -> Array[SaveCatalog.SaveEntry]:
	return _catalog.get_browse_entries()


## Lists up to five timed autosaves and the dedicated pause and quit recovery point
func get_autosaves(playthrough_id: int) -> Array[SaveCatalog.SaveEntry]:
	return _catalog.get_autosaves(playthrough_id)


func get_playthrough_entries(playthrough_id: int) -> Array[SaveCatalog.SaveEntry]:
	return _catalog.get_playthrough_entries(playthrough_id)


func get_latest_entry(playthrough_id: int = -1) -> SaveCatalog.SaveEntry:
	return _catalog.get_latest_entry(playthrough_id)


## Returns newest saved snapshot ID across all runs or within given playthrough
func get_latest_slot(playthrough_id: int = -1) -> int:
	var entry: SaveCatalog.SaveEntry = _catalog.get_latest_entry(playthrough_id)
	return entry.slot_index if entry != null else -1


func get_name_entry(playthrough_id: int) -> SaveCatalog.SaveEntry:
	return _catalog.get_name_entry(playthrough_id)


## Returns name shown in save browser
func get_playthrough_display_name(playthrough_id: int) -> String:
	var entry: SaveCatalog.SaveEntry = _catalog.get_name_entry(playthrough_id)
	return entry.display_name if entry != null else ""


func next_auto_number(playthrough_id: int, can_write: Callable) -> int:
	return _catalog.next_auto_number(playthrough_id, can_write)


## Offers primary snapshot, then each backup belonging to [param playthrough_id], to [param apply] until one is applied
## Returns selected snapshot with diagnostics from every attempted rejection
func try_recovery_candidates(slot_index: int, playthrough_id: int, apply: Callable) -> SaveReadResult:
	var result: SaveReadResult = store.read_slot_report(slot_index, true)
	if _try_apply(result, playthrough_id, apply):
		return result
	for path: String in store.backup_paths(slot_index):
		if path == result.path:
			continue
		var candidate: SaveReadResult = LocalSaveStore.read_snapshot_report(path, slot_index)
		var applied: bool = _try_apply(candidate, playthrough_id, apply)
		result.issues.append_array(candidate.issues)
		if applied:
			candidate.issues = result.issues
			return candidate
	return result


func _try_apply(result: SaveReadResult, playthrough_id: int, apply: Callable) -> bool:
	if result.data == null:
		return false
	if result.data.playthrough_id != playthrough_id:
		result.data = null
		return false
	if apply.call(result.data):
		return true
	result.issues.append("%s - Gameplay validation rejected snapshot" % result.path)
	result.data = null
	return false

#endregion


#region Identity allocation
## Picks random playthrough ID unused locally and by [param is_remote_taken]
func allocate_playthrough_id(is_remote_taken: Callable) -> int:
	for _attempt: int in range(1024):
		var bytes: PackedByteArray = _crypto.generate_random_bytes(8)
		var raw: int = bytes.decode_u64(0) if bytes.size() == 8 else ResourceUID.create_id()
		var playthrough_id: int = SaveCatalog.FIRST_PLAYTHROUGH_ID + (raw & 0x0000ffffffffffff) * SaveCatalog.SLOT_STRIDE
		if (
			SaveCatalog.is_playthrough_id(playthrough_id) and _catalog.get_latest_entry(playthrough_id) == null
			and not store.is_retired(playthrough_id) and not store.has_playthrough_files(playthrough_id) and not is_remote_taken.call(playthrough_id)
		):
			return playthrough_id
	push_error("SaveRepository: could not allocate persistent save ID in " + store.directory)
	assert(false, "Could not allocate persistent save ID in SaveRepository " + store.directory)
	return -1

#endregion
