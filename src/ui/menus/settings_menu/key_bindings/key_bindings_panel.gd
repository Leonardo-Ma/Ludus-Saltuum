class_name KeyBindingsPanel
extends VBoxContainer

## Populates rebinding rows and manages keyboard capture for rebind

@export var _row_scene: PackedScene

var _listening: StringName = &""
var _rows: Dictionary[StringName, RebindingRow] = { }

@onready var _container: VBoxContainer = %RowsContainer
@onready var _scroll: FocusScrollContainer = %ScrollContainer


func _ready() -> void:
	assert(_row_scene != null, "KeyBindingsPanel: _row_scene not assigned in " + name)
	visibility_changed.connect(_on_visibility_changed)
	InputBindingManager.binding_changed.connect(_on_binding_changed)
	_populate()


func _input(event: InputEvent) -> void:
	if _listening == &"" or not event.is_pressed() or event.is_echo():
		return
	if not event is InputEventKey:
		return
	var key_event: InputEventKey = event
	if key_event.physical_keycode == KEY_ESCAPE:
		_stop_listening()
	else:
		InputBindingManager.rebind(_listening, event)
		_stop_listening()
	get_viewport().set_input_as_handled()


func _populate() -> void:
	for action: StringName in InputBindingManager.REBINDABLE_ACTIONS:
		var row: RebindingRow = _row_scene.instantiate()
		_container.add_child(row)
		_rows[action] = row
		row.setup(action)
		_scroll.register_item(row, row.get_focus_controls())
		row.rebind_requested.connect(_start_listening)
		row.reset_requested.connect(InputBindingManager.reset_action)
	_refresh_conflicts()


func _on_binding_changed(_action: StringName) -> void:
	_refresh_conflicts()


func _refresh_conflicts() -> void:
	for action: StringName in _rows:
		_rows[action].set_conflict(InputBindingManager.has_conflict(action))


func _start_listening(action: StringName) -> void:
	if _listening != &"":
		_rows[_listening].set_listening(false)
	_listening = action
	_rows[action].set_listening(true)


func _stop_listening() -> void:
	if _listening == &"":
		return
	_rows[_listening].set_listening(false)
	_listening = &""


func _on_visibility_changed() -> void:
	if not is_visible_in_tree():
		_stop_listening()
