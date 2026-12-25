class_name SaveFileItem
extends AspectRatioContainer

## Displays latest save metadata for one playthrough and publishes its actions to save browser

signal play_requested(playthrough_id: int)
signal delete_requested(playthrough_id: int)
signal rename_requested(playthrough_id: int, show_keyboard: bool)
signal inspected(playthrough_id: int)

var _playthrough_id: int = -1
var _rename_with_keyboard: bool = false

@onready var _save_name_label: Label = %SaveNameValueLabel

@onready var _score_label: Label = %ScoreLabel
@onready var _gold_label: Label = %GoldLabel

@onready var _play_time_label: Label = %PlayTimeValueLabel
@onready var _save_date_label: Label = %SaveDateValueLabel

@onready var _play_button: UIButton = %PlayButton
@onready var _delete_button: UIButton = %DeleteButton
@onready var _rename_button: UIButton = %RenameButton
@onready var _selection_outline: Panel = %SelectionOutline
@onready var _preview: TextureRect = %Preview
@onready var _fallback_preview: Texture2D = _preview.texture


func _ready() -> void:
	_play_button.pressed.connect(_on_play_pressed)
	_delete_button.pressed.connect(_on_delete_pressed)
	_rename_button.gui_input.connect(_on_rename_gui_input)
	_rename_button.pressed.connect(_on_rename_pressed)
	_play_button.focus_entered.connect(_on_inspected)
	_delete_button.focus_entered.connect(_on_inspected)
	_rename_button.focus_entered.connect(_on_inspected)
	_play_button.mouse_entered.connect(_on_inspected)
	_delete_button.mouse_entered.connect(_on_inspected)
	_rename_button.mouse_entered.connect(_on_inspected)
	mouse_entered.connect(_on_inspected)


#region Save details
## Updates numeric metadata displayed for this entry and its playthrough name
func setup(entry: SaveCatalog.SaveEntry, display_name: String, timestamp: String, preview: Texture2D = null) -> void:
	_playthrough_id = entry.playthrough_id
	_preview.texture = preview if preview != null else _fallback_preview
	_save_name_label.text = display_name
	_rename_button.show()
	_score_label.text = str(entry.score)
	_gold_label.text = str(entry.gold)
	_save_date_label.text = timestamp
	_play_time_label.text = _format_play_time(entry.play_time_seconds)


func _format_play_time(seconds: float) -> String:
	var total_seconds: int = int(seconds)
	@warning_ignore("integer_division")
	var hours: int = total_seconds / 3600
	@warning_ignore("integer_division")
	var minutes: int = (total_seconds % 3600) / 60
	var secs: int = total_seconds % 60
	return "%03d:%02d:%02d" % [hours, minutes, secs]

#endregion


#region Selection and navigation
## Marks this row as source of visible autosave history
func set_selected(selected: bool) -> void:
	_selection_outline.visible = selected


func focus_load() -> void:
	_play_button.grab_focus()


func get_load_button() -> UIButton:
	return _play_button


## Exposes actions that reveal this row when focused
func get_focus_controls() -> Array[Control]:
	return [_play_button, _rename_button, _delete_button]


## Links row edges to neighboring rows, Rename is topmost action and Play is lowest
func link_rows(above: UIButton, below: UIButton) -> void:
	_rename_button.focus_neighbor_top = _rename_button.get_path_to(above)
	_play_button.focus_neighbor_bottom = _play_button.get_path_to(below)


func link_history(button: UIButton) -> void:
	_delete_button.focus_neighbor_right = _delete_button.get_path_to(button) if button != null else ^""
	if button != null:
		button.focus_neighbor_left = button.get_path_to(_delete_button)


func _on_inspected() -> void:
	inspected.emit(_playthrough_id)

#endregion


#region Save actions
## Goes to save menu parent
func _on_play_pressed() -> void:
	play_requested.emit(_playthrough_id)


## Goes to save menu parent
func _on_delete_pressed() -> void:
	delete_requested.emit(_playthrough_id)


func _on_rename_gui_input(event: InputEvent) -> void:
	if event.is_action(InputActions.UI_ACCEPT, true) or event is InputEventMouseButton or event is InputEventScreenTouch:
		_rename_with_keyboard = event is InputEventKey or event is InputEventJoypadButton


func _on_rename_pressed() -> void:
	var show_keyboard: bool = _rename_with_keyboard
	_rename_with_keyboard = false
	rename_requested.emit(_playthrough_id, show_keyboard)

#endregion
