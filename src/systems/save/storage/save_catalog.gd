class_name SaveCatalog
extends RefCounted

## Indexes committed snapshot metadata and owns playthrough and slot identity rules

const LEGACY_MANUAL_SLOTS: int = 2
const LEGACY_TOTAL_SLOTS: int = 4
const AUTO_SLOTS: int = 5
const RECOVERY_NUMBER: int = 6
## Reserve eight IDs per playthrough. Legacy playthroughs use the first four reserved ranges
const SLOT_STRIDE: int = 8
const FIRST_NEW_SLOT: int = 40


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
	var first_slot: int = (playthrough_id + 1) * SLOT_STRIDE if playthrough_id < LEGACY_TOTAL_SLOTS else playthrough_id
	return first_slot + number


static func auto_playthrough_id(slot_index: int) -> int:
	var number: int = slot_index % SLOT_STRIDE
	if slot_index <= SLOT_STRIDE or number not in range(1, RECOVERY_NUMBER + 1):
		return -1
	var first_slot: int = slot_index - number
	@warning_ignore("integer_division")
	return (first_slot - SLOT_STRIDE) / SLOT_STRIDE if first_slot < FIRST_NEW_SLOT else first_slot


static func is_slot_id(slot_index: int) -> bool:
	return is_playthrough_id(slot_index) or auto_playthrough_id(slot_index) >= 0


static func is_playthrough_id(playthrough_id: int) -> bool:
	return playthrough_id in range(LEGACY_TOTAL_SLOTS) or is_manual_slot(playthrough_id)


static func is_manual_slot(slot_index: int) -> bool:
	return slot_index in range(LEGACY_MANUAL_SLOTS) or (slot_index >= FIRST_NEW_SLOT and slot_index % SLOT_STRIDE == 0)


static func matches_slot_identity(data: SaveData) -> bool:
	if not is_playthrough_id(data.playthrough_id):
		return false
	if is_manual_slot(data.slot_index):
		return not data.is_auto_save and data.auto_save_number == 0
	return (
		data.is_auto_save and data.auto_save_number in range(1, RECOVERY_NUMBER + 1)
		and data.slot_index == auto_slot_id(data.playthrough_id, data.auto_save_number)
	)


static func playthrough_id_for(data: SaveData) -> int:
	if data.playthrough_id >= 0:
		return data.playthrough_id
	if is_manual_slot(data.slot_index):
		return data.slot_index
	if data.manual_slot_index in range(LEGACY_MANUAL_SLOTS):
		return data.manual_slot_index
	# Keep ownerless legacy autosaves independently recoverable
	return data.slot_index


static func revision_usec(data: SaveData) -> int:
	return maxi(data.save_modified_at_usec, data.save_timestamp * 1_000_000)


static func compare_snapshot_revisions(left: SaveData, right: SaveData) -> int:
	var gameplay_revision: int = signi(revision_usec(left) - revision_usec(right))
	if gameplay_revision != 0:
		return gameplay_revision
	if left.save_timestamp != right.save_timestamp:
		return signi(left.save_timestamp - right.save_timestamp)
	return signi(left.display_name_modified_at_usec - right.display_name_modified_at_usec)

#endregion


#region Catalog
func index_snapshot(data: SaveData) -> void:
	var entry: SaveEntry = SaveEntry.new()
	entry.slot_index = data.slot_index
	entry.playthrough_id = playthrough_id_for(data)
	entry.auto_number = data.auto_save_number
	if data.slot_index in range(LEGACY_MANUAL_SLOTS, LEGACY_TOTAL_SLOTS):
		entry.auto_number = data.slot_index - LEGACY_MANUAL_SLOTS + 1
	entry.timestamp = data.save_timestamp
	entry.modified_at_usec = revision_usec(data)
	entry.play_time_seconds = data.play_time_seconds
	entry.score = data.player.score
	entry.gold = data.player.gold
	entry.display_name = data.display_name
	entry.display_name_modified_at_usec = data.display_name_modified_at_usec
	entry.thumbnail_webp = data.thumbnail_webp
	_entries[entry.slot_index] = entry


func erase_slot(slot_index: int) -> void:
	_entries.erase(slot_index)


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
		var entry: SaveEntry = _get_auto_entry(playthrough_id, number)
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


## Finds latest explicit rename or an earlier name retained on a legacy snapshot
func get_name_entry(playthrough_id: int) -> SaveEntry:
	var latest: SaveEntry = null
	for entry: SaveEntry in _entries.values():
		if entry.playthrough_id != playthrough_id or (entry.display_name_modified_at_usec == 0 and entry.display_name.is_empty()):
			continue
		if latest == null or entry.display_name_modified_at_usec > latest.display_name_modified_at_usec:
			latest = entry
		elif entry.display_name_modified_at_usec == latest.display_name_modified_at_usec and _newest_first(entry, latest):
			latest = entry
	return latest


func _get_auto_entry(playthrough_id: int, number: int) -> SaveEntry:
	var entry: SaveEntry = _entries.get(auto_slot_id(playthrough_id, number))
	if entry == null and playthrough_id < LEGACY_TOTAL_SLOTS and number <= LEGACY_TOTAL_SLOTS - LEGACY_MANUAL_SLOTS:
		var legacy: SaveEntry = _entries.get(LEGACY_MANUAL_SLOTS + number - 1)
		if legacy != null and legacy.playthrough_id == playthrough_id:
			return legacy
	return entry


## If timed slot is empty, it wins
func next_auto_number(playthrough_id: int, can_write: Callable) -> int:
	var oldest: SaveEntry = null
	for number: int in range(1, AUTO_SLOTS + 1):
		if not can_write.call(auto_slot_id(playthrough_id, number)):
			continue
		var entry: SaveEntry = _get_auto_entry(playthrough_id, number)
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
