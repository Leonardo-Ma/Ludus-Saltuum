class_name SaveCatalog
extends RefCounted

## Indexes committed snapshot metadata and owns playthrough and slot identity rules

const AUTO_SLOTS: int = 5
const RECOVERY_NUMBER: int = 6
## Reserve eight IDs per playthrough: playthrough ID itself, then its autosave slots
const SLOT_STRIDE: int = 8
const FIRST_PLAYTHROUGH_ID: int = SLOT_STRIDE


class SaveEntry:
	## Data needed by save browser without loading gameplay resources
	var slot_index: int
	var playthrough_id: int
	var auto_number: int
	var timestamp: int
	var modified_at_usec: int
	var play_time_seconds: float
	var score: int
	var gold: int
	var display_name: String
	var display_name_modified_at_usec: int
	var thumbnail_webp: PackedByteArray


var _entries: Dictionary[int, SaveEntry] = { }


#region Identity
static func auto_slot_id(playthrough_id: int, number: int) -> int:
	return playthrough_id + number


static func auto_playthrough_id(slot_index: int) -> int:
	var number: int = slot_index % SLOT_STRIDE
	if slot_index < FIRST_PLAYTHROUGH_ID or number not in range(1, RECOVERY_NUMBER + 1):
		return -1
	return slot_index - number


static func is_slot_id(slot_index: int) -> bool:
	return auto_playthrough_id(slot_index) >= 0


static func is_playthrough_id(playthrough_id: int) -> bool:
	return playthrough_id >= FIRST_PLAYTHROUGH_ID and playthrough_id % SLOT_STRIDE == 0


static func has_valid_slot_identity(data: SaveData) -> bool:
	return is_playthrough_id(data.playthrough_id) and data.auto_save_number in range(1, RECOVERY_NUMBER + 1)


static func compare_snapshot_revisions(left: SaveData, right: SaveData) -> int:
	var gameplay_revision: int = signi(left.save_modified_at_usec - right.save_modified_at_usec)
	if gameplay_revision != 0:
		return gameplay_revision
	if left.save_timestamp != right.save_timestamp:
		return signi(left.save_timestamp - right.save_timestamp)
	return signi(left.display_name_modified_at_usec - right.display_name_modified_at_usec)

#endregion


#region Catalog
func index_snapshot(data: SaveData) -> void:
	var entry: SaveEntry = SaveEntry.new()
	entry.slot_index = data.get_slot_index()
	entry.playthrough_id = data.playthrough_id
	entry.auto_number = data.auto_save_number
	entry.timestamp = data.save_timestamp
	entry.modified_at_usec = data.save_modified_at_usec
	entry.play_time_seconds = data.play_time_seconds
	entry.score = data.player.score
	entry.gold = data.player.gold
	entry.display_name = data.display_name
	entry.display_name_modified_at_usec = data.display_name_modified_at_usec
	entry.thumbnail_webp = data.thumbnail_webp
	_entries[entry.slot_index] = entry


func erase_slot(slot_index: int) -> void:
	_entries.erase(slot_index)


## Drops entries outside [param slots] and returns their slots
func retain_slots(slots: Array[int]) -> Array[int]:
	var dropped: Array[int] = []
	for slot_index: int in _entries:
		if not slots.has(slot_index):
			dropped.append(slot_index)
	for slot_index: int in dropped:
		_entries.erase(slot_index)
	return dropped


func retire_playthrough(playthrough_id: int) -> void:
	var slots_to_erase: Array[int] = []
	for slot_index: int in _entries:
		if _entries[slot_index].playthrough_id == playthrough_id:
			slots_to_erase.append(slot_index)
	for slot_index: int in slots_to_erase:
		_entries.erase(slot_index)


func has_entries() -> bool:
	return not _entries.is_empty()


func get_playthrough_entries(playthrough_id: int) -> Array[SaveEntry]:
	var entries: Array[SaveEntry] = []
	for entry: SaveEntry in _entries.values():
		if entry.playthrough_id == playthrough_id:
			entries.append(entry)
	entries.sort_custom(_newest_first)
	return entries


func get_browse_entries() -> Array[SaveEntry]:
	var latest_by_playthrough: Dictionary[int, SaveEntry] = { }
	for entry: SaveEntry in _entries.values():
		var latest: SaveEntry = latest_by_playthrough.get(entry.playthrough_id)
		if latest == null or _newest_first(entry, latest):
			latest_by_playthrough[entry.playthrough_id] = entry
	var rows: Array[SaveEntry] = []
	rows.assign(latest_by_playthrough.values())
	rows.sort_custom(_newest_first)
	return rows


func get_autosaves(playthrough_id: int) -> Array[SaveEntry]:
	var history: Array[SaveEntry] = []
	for number: int in range(1, RECOVERY_NUMBER + 1):
		var entry: SaveEntry = _entries.get(auto_slot_id(playthrough_id, number))
		if entry != null:
			history.append(entry)
	history.sort_custom(_newest_first)
	return history


func get_latest_entry(playthrough_id: int = -1) -> SaveEntry:
	var latest: SaveEntry = null
	for entry: SaveEntry in _entries.values():
		if playthrough_id >= 0 and entry.playthrough_id != playthrough_id:
			continue
		if latest == null or _newest_first(entry, latest):
			latest = entry
	return latest


## Finds latest explicit rename, clears included
func get_name_entry(playthrough_id: int) -> SaveEntry:
	var latest: SaveEntry = null
	for entry: SaveEntry in _entries.values():
		if entry.playthrough_id != playthrough_id or entry.display_name_modified_at_usec == 0:
			continue
		if latest == null or entry.display_name_modified_at_usec > latest.display_name_modified_at_usec:
			latest = entry
		elif entry.display_name_modified_at_usec == latest.display_name_modified_at_usec and _newest_first(entry, latest):
			latest = entry
	return latest


## If timed slot is empty, it wins
func next_auto_number(playthrough_id: int, can_write: Callable) -> int:
	var oldest: SaveEntry = null
	for number: int in range(1, AUTO_SLOTS + 1):
		if not can_write.call(auto_slot_id(playthrough_id, number)):
			continue
		var entry: SaveEntry = _entries.get(auto_slot_id(playthrough_id, number))
		if entry == null:
			return number
		if oldest == null or _newest_first(oldest, entry):
			oldest = entry
	return oldest.auto_number if oldest != null else 0


static func _newest_first(left: SaveEntry, right: SaveEntry) -> bool:
	if left.modified_at_usec != right.modified_at_usec:
		return left.modified_at_usec > right.modified_at_usec
	if left.timestamp != right.timestamp:
		return left.timestamp > right.timestamp
	return left.slot_index > right.slot_index

#endregion
