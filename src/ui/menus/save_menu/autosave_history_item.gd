class_name AutosaveHistoryItem
extends PanelContainer

## Shows recovery metadata beside its load action

signal play_requested(slot_index: int)

var slot_index: int = -1

@onready var play_button: UIButton = %Play
@onready var _timestamp: Label = %Timestamp


func _ready() -> void:
	play_button.pressed.connect(_on_play_pressed)


## Updates slot details or hides empty row
func setup(entry: SaveCatalog.SaveEntry, timestamp: String) -> void:
	if entry == null:
		slot_index = -1
		hide()
		return
	slot_index = entry.slot_index
	_timestamp.text = timestamp
	show()


func _on_play_pressed() -> void:
	play_requested.emit(slot_index)
