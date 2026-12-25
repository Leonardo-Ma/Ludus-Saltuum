class_name SaveMenu
extends MenuScreen

## Shows latest save per playthrough and recovery history for selected playthrough
## Occupied rows load their latest snapshot

const SAVE_ROW: PackedScene = preload("uid://cjtdgmmp28fgb") # save_file_item.tscn

var _rows: Dictionary[int, SaveFileItem] = { }
var _previews: Dictionary[int, ImageTexture] = { }
var _selected_playthrough: int = -1

@onready var _slots: VBoxContainer = %SaveSlotsContainer
@onready var _new_playthrough: UIButton = %NewPlaythrough
@onready var _playthrough_scroll: FocusScrollContainer = %PlaythroughScroll
@onready var _history_pane: VBoxContainer = %HistoryPane
@onready var _history_scroll: FocusScrollContainer = %HistoryScroll
@onready var _history_items: Array[AutosaveHistoryItem] = [%Auto1, %Auto2, %Auto3, %Auto4, %Auto5, %Auto6]


func _ready() -> void:
	for item: AutosaveHistoryItem in _history_items:
		item.play_requested.connect(_on_autosave_play_requested)
		_history_scroll.register_item(item, [item.play_button])
	_new_playthrough.pressed.connect(SaveManager.start_new_playthrough)
	SaveManager.save_changed.connect(_on_save_changed)
	visibility_changed.connect(_on_visibility_changed)


#region Playthrough list and navigation
func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		_refresh_all()
		_focus_selected.call_deferred()


func _refresh_all() -> void:
	var entries: Array[SaveCatalog.SaveEntry] = SaveManager.get_browse_entries()
	var current: Dictionary[int, SaveFileItem] = { }
	for index: int in entries.size():
		var entry: SaveCatalog.SaveEntry = entries[index]
		var row: SaveFileItem = _rows.get(entry.playthrough_id)
		if row == null:
			row = SAVE_ROW.instantiate()
			_slots.add_child(row)
			_playthrough_scroll.register_item(row, row.get_focus_controls())
			row.play_requested.connect(_on_save_file_item_play_requested)
			row.delete_requested.connect(_on_save_file_item_delete_requested)
			row.rename_requested.connect(_on_save_file_item_rename_requested)
			row.inspected.connect(_select_playthrough)
		row.setup(entry, SaveManager.get_playthrough_display_name(entry.playthrough_id), _format_timestamp(entry.timestamp), _get_preview(entry))
		_slots.move_child(row, index)
		current[entry.playthrough_id] = row
	var selected_removed: bool = not current.has(_selected_playthrough)
	for playthrough_id: int in _rows:
		if not current.has(playthrough_id):
			_slots.remove_child(_rows[playthrough_id])
			_rows[playthrough_id].queue_free()
	_rows = current
	_slots.move_child(_new_playthrough, -1)
	var ordered_rows: Array[SaveFileItem] = []
	for entry: SaveCatalog.SaveEntry in entries:
		ordered_rows.append(current[entry.playthrough_id])
	for i: int in ordered_rows.size():
		var load_button: UIButton = ordered_rows[i].get_load_button()
		var above: Control = ordered_rows[i - 1].get_load_button() if i > 0 else _new_playthrough
		var below: Control = ordered_rows[i + 1].get_load_button() if i + 1 < ordered_rows.size() else _new_playthrough
		load_button.focus_neighbor_top = load_button.get_path_to(above)
		load_button.focus_neighbor_bottom = load_button.get_path_to(below)
	if not ordered_rows.is_empty():
		var first_button: UIButton = ordered_rows[0].get_load_button()
		var last_button: UIButton = ordered_rows[-1].get_load_button()
		_new_playthrough.focus_neighbor_top = _new_playthrough.get_path_to(last_button)
		_new_playthrough.focus_neighbor_bottom = _new_playthrough.get_path_to(first_button)
	else:
		_new_playthrough.focus_neighbor_top = ^""
		_new_playthrough.focus_neighbor_bottom = ^""
	if selected_removed:
		_selected_playthrough = entries[0].playthrough_id if not entries.is_empty() else -1
	_select_playthrough(_selected_playthrough)
	if selected_removed and get_viewport().gui_get_focus_owner() == null:
		_focus_selected.call_deferred()


func _on_save_changed(slot_index: int) -> void:
	_previews.erase(slot_index)
	if is_visible_in_tree():
		_refresh_all()


func _focus_selected() -> void:
	if not is_visible_in_tree() or get_viewport().gui_get_focus_owner() != null:
		return
	var row: SaveFileItem = _rows.get(_selected_playthrough)
	if row != null:
		row.focus_load()
	else:
		_new_playthrough.grab_focus()

#endregion


#region Snapshot previews
func _get_preview(entry: SaveCatalog.SaveEntry) -> ImageTexture:
	if entry == null:
		return null
	if not _previews.has(entry.slot_index):
		var texture: ImageTexture
		if not entry.thumbnail_webp.is_empty():
			var image: Image = Image.new()
			if image.load_webp_from_buffer(entry.thumbnail_webp) == OK:
				texture = ImageTexture.create_from_image(image)
		_previews[entry.slot_index] = texture
	return _previews[entry.slot_index]

#endregion


#region Save actions
func _on_save_file_item_play_requested(playthrough_id: int) -> void:
	_request_play(SaveManager.load_playthrough(playthrough_id))


func _on_autosave_play_requested(slot_index: int) -> void:
	_request_play(SaveManager.load_from_slot(slot_index))


func _request_play(loaded: bool) -> void:
	if not loaded:
		# TODO Open a version error popup, make backup and possibly delete save
		return

	ApplicationStateManager.request_play_from_save()


func _on_save_file_item_delete_requested(playthrough_id: int) -> void:
	if SaveManager.get_latest_slot(playthrough_id) < 0:
		return

	var confirmed: bool = await UIManager.request_icon_confirmation([Icons.TRASH])

	if confirmed:
		SaveManager.delete_playthrough(playthrough_id)
	# Popup cannot return focus to row removed while it was open
	if not _rows.has(playthrough_id):
		_focus_selected.call_deferred()


func _on_save_file_item_rename_requested(playthrough_id: int, show_keyboard: bool) -> void:
	UIManager.open_save_name_editor(
		SaveManager.get_playthrough_display_name(playthrough_id),
		func(display_name: String) -> bool:
			return SaveManager.rename_playthrough(playthrough_id, display_name),
		show_keyboard,
	)

#endregion


#region Autosave history
func _select_playthrough(playthrough_id: int) -> void:
	var previous: SaveFileItem = _rows.get(_selected_playthrough)
	if previous != null and _selected_playthrough != playthrough_id:
		previous.set_selected(false)
		previous.link_history(null)
	_selected_playthrough = playthrough_id
	var row: SaveFileItem = _rows.get(playthrough_id)
	var history: Array[SaveCatalog.SaveEntry] = []
	if row != null:
		row.set_selected(true)
		history = SaveManager.get_autosaves(playthrough_id)
	var focused_slot: int = -1
	for item: AutosaveHistoryItem in _history_items:
		if item.play_button.has_focus():
			focused_slot = item.slot_index
			break
	_history_pane.visible = not history.is_empty()
	var focused_item: AutosaveHistoryItem
	for index: int in _history_items.size():
		var item: AutosaveHistoryItem = _history_items[index]
		var entry: SaveCatalog.SaveEntry = history[index] if index < history.size() else null
		item.setup(entry, _format_timestamp(entry.timestamp).replace(" ", "\n") if entry != null else "", _get_preview(entry))
		if entry == null:
			continue
		item.play_button.focus_neighbor_left = item.play_button.get_path_to(row.get_load_button())
		if item.slot_index == focused_slot:
			focused_item = item
	var first_item: AutosaveHistoryItem = _history_items[0] if not history.is_empty() else null
	if row != null:
		row.link_history(first_item.play_button if first_item != null else null)
	if focused_slot >= 0:
		var next_focus: AutosaveHistoryItem = focused_item if focused_item != null else first_item
		if next_focus != null:
			next_focus.play_button.grab_focus()
		else:
			_focus_selected.call_deferred()

#endregion


#region Save timestamps
func _format_timestamp(unix_time: int) -> String:
	var timezone: Dictionary = Time.get_time_zone_from_system()
	return Time.get_datetime_string_from_unix_time(unix_time + int(timezone.bias) * 60, true)

#endregion
