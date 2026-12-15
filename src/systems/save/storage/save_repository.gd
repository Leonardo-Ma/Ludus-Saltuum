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
	var snapshot: LocalSaveStore.SlotSnapshot = store.read_slot(slot_index, include_pending)
	if snapshot != null:
		index_snapshot(snapshot.data)
	else:
		_catalog.erase_slot(slot_index)


func index_snapshot(data: SaveData) -> void:
	if data.save_version <= SaveData.CURRENT_VERSION and not store.is_retired(SaveCatalog.playthrough_id_for(data)):
		_catalog.index_snapshot(data)
	else:
		_catalog.erase_slot(data.slot_index)


## Removes retired playthroughs from catalog and disk, then reindexes slots they shared
func retire(playthrough_ids: Array[int], include_pending: bool) -> void:
	for playthrough_id: int in playthrough_ids:
		_catalog.retire_playthrough(playthrough_id)
	for slot_index: int in store.remove_retired_snapshots(playthrough_ids):
		index_slot(slot_index, include_pending)


## Hides playthrough from browser without touching its files
func unlist_playthrough(playthrough_id: int) -> void:
	_catalog.retire_playthrough(playthrough_id)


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
func get_slot_data(slot_index: int, include_pending: bool) -> SaveData:
	if not SaveCatalog.is_slot_id(slot_index):
		return null
	var snapshot: LocalSaveStore.SlotSnapshot = store.read_slot(slot_index, include_pending)
	return snapshot.data if snapshot != null and not store.is_retired(SaveCatalog.playthrough_id_for(snapshot.data)) else null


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


## Returns name shown in save browser, including legacy names
func get_playthrough_display_name(playthrough_id: int) -> String:
	var entry: SaveCatalog.SaveEntry = _catalog.get_name_entry(playthrough_id)
	return entry.display_name if entry != null else ""


func next_auto_number(playthrough_id: int, can_write: Callable) -> int:
	return _catalog.next_auto_number(playthrough_id, can_write)


## Offers primary snapshot, then each backup belonging to [param playthrough_id], to [param apply] until one is applied
func try_recovery_candidates(slot_index: int, playthrough_id: int, apply: Callable) -> bool:
	var primary: LocalSaveStore.SlotSnapshot = store.read_slot(slot_index)
	if primary != null and SaveCatalog.playthrough_id_for(primary.data) == playthrough_id and apply.call(primary.data):
		return true
	for path: String in store.backup_paths(slot_index):
		if primary != null and path == primary.path:
			continue
		var snapshot: LocalSaveStore.SlotSnapshot = LocalSaveStore.read_snapshot(path, slot_index)
		if snapshot != null and SaveCatalog.playthrough_id_for(snapshot.data) == playthrough_id and apply.call(snapshot.data):
			return true
	return false

#endregion


#region Identity allocation
## Picks random playthrough ID unused locally and by [param is_remote_taken]
func allocate_playthrough_id(is_remote_taken: Callable) -> int:
	for _attempt: int in range(1024):
		var bytes: PackedByteArray = _crypto.generate_random_bytes(8)
		var raw: int = bytes.decode_u64(0) if bytes.size() == 8 else ResourceUID.create_id()
		var playthrough_id: int = SaveCatalog.FIRST_NEW_SLOT + (raw & 0x0000ffffffffffff) * SaveCatalog.SLOT_STRIDE
		if (
			SaveCatalog.is_playthrough_id(playthrough_id) and _catalog.get_latest_entry(playthrough_id) == null
			and not store.is_retired(playthrough_id) and not store.has_playthrough_files(playthrough_id) and not is_remote_taken.call(playthrough_id)
		):
			return playthrough_id
	push_error("SaveRepository: could not allocate persistent save ID in " + store.directory)
	assert(false, "Could not allocate persistent save ID in SaveRepository " + store.directory)
	return -1

#endregion
