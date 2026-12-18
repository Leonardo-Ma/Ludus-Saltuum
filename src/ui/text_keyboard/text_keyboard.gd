class_name TextKeyboard
extends Control

## Edits the active field through Steam or an in-game keyboard beside its form

const LETTER_ROWS: Array[String] = ["1234567890", "qwertyuiop", "asdfghjkl'", "zxcvbnm,.-"]
const SYMBOL_ROWS: Array[String] = ["!@#$%^&*()", "[]{}<>/\\|~", "`_+=:;\"?€£", "áéíóúñçüàê"]
const DIRECTIONS: Dictionary[StringName, Vector2i] = {
	InputActions.UI_LEFT: Vector2i.LEFT,
	InputActions.UI_RIGHT: Vector2i.RIGHT,
	InputActions.UI_UP: Vector2i.UP,
	InputActions.UI_DOWN: Vector2i.DOWN,
}
const DOCK_MARGIN: float = 12.0

var _target: Control
var _placement_anchor: Control
var _opening_text: String
var _opening_caret: Vector2i
var _steam_keyboard_open: bool = false
var _keyboard_navigating: bool = false
var _navigation_rows: Array[Array] = []
var _selection: Vector2i

@onready var _panel: PanelContainer = %Panel
@onready var _key_rows: Array[HBoxContainer] = [%NumberRow, %TopRow, %MiddleRow, %BottomRow]
@onready var _shift: Button = %Shift
@onready var _symbols: Button = %Symbols
@onready var _space: Button = %Space
@onready var _backspace: Button = %Backspace
@onready var _newline: Button = %Newline
@onready var _close: Button = %Close
@onready var _confirm: Button = %Confirm


func _ready() -> void:
	SteamWorks.text_keyboard_dismissed.connect(_on_steam_keyboard_dismissed)
	resized.connect(_position_keyboard, CONNECT_DEFERRED)
	_panel.minimum_size_changed.connect(_position_keyboard, CONNECT_DEFERRED)
	_shift.toggled.connect(_on_layout_toggled)
	_symbols.toggled.connect(_on_layout_toggled)
	_space.pressed.connect(_insert_text.bind(" "))
	_backspace.pressed.connect(_erase_previous_character)
	_newline.pressed.connect(_insert_text.bind("\n"))
	_close.pressed.connect(_cancel_edits)
	_confirm.pressed.connect(_confirm_edits)
	var controls: Array[Button] = [_close, _shift, _symbols, _space, _backspace, _newline, _confirm]
	for key: Button in controls:
		key.draw.connect(_draw_key_focus.bind(key))
	for row: HBoxContainer in _key_rows:
		for key: Button in row.get_children():
			key.pressed.connect(_on_character_pressed.bind(key))
			key.draw.connect(_draw_key_focus.bind(key))


func _exit_tree() -> void:
	if _target != null:
		_finish()


## Opens an editing session for one visible, editable text field
func open_for(field: Control, placement_anchor: Control) -> bool:
	if _target != null or not is_instance_valid(field) or not field.is_visible_in_tree():
		return false
	if field is LineEdit and field.editable:
		_opening_text = field.text
		_opening_caret = Vector2i(field.caret_column, 0)
	elif field is TextEdit and field.editable:
		_opening_text = field.text
		_opening_caret = Vector2i(field.get_caret_column(), field.get_caret_line())
	else:
		return false

	_target = field
	_placement_anchor = placement_anchor if is_instance_valid(placement_anchor) else field
	_target.visibility_changed.connect(_on_target_visibility_changed)
	_target.tree_exiting.connect(_on_target_exiting)
	_target.focus_exited.connect(_finish)
	_placement_anchor.item_rect_changed.connect(_position_keyboard, CONNECT_DEFERRED)
	_target.grab_focus()
	if field is LineEdit:
		field.edit()
	get_tree().process_frame.connect(_open_keyboard, CONNECT_ONE_SHOT)
	return true


func is_open() -> bool:
	return _target != null


func _open_keyboard() -> void:
	if not _target.has_focus():
		_finish()
		return
	var field_transform: Transform2D = get_viewport().get_final_transform() * _target.get_global_transform_with_canvas()
	var field_rect: Rect2 = field_transform * Rect2(Vector2.ZERO, _target.size)
	var multiline: bool = _target is TextEdit
	_steam_keyboard_open = _show_steam_keyboard(multiline, Rect2i(field_rect))
	if _steam_keyboard_open:
		return

	_shift.set_pressed_no_signal(false)
	_symbols.set_pressed_no_signal(false)
	_newline.visible = multiline
	_on_layout_toggled(false)

	_navigation_rows = [[_close]]
	for row: HBoxContainer in _key_rows:
		_navigation_rows.append(row.get_children())
	var action_keys: Array[Button] = [_shift, _symbols, _space, _backspace]
	if multiline:
		action_keys.append(_newline)
	action_keys.append(_confirm)
	_navigation_rows.append(action_keys)
	_selection = Vector2i(0, 1)
	_keyboard_navigating = true
	show()
	_position_keyboard()


func _position_keyboard() -> void:
	if not visible or not is_instance_valid(_placement_anchor):
		return
	var viewport_bounds: Rect2 = Rect2(Vector2.ZERO, size).grow(-DOCK_MARGIN)
	var panel_size: Vector2 = _panel.get_combined_minimum_size()
	if not viewport_bounds.has_area() or panel_size.x <= 0.0 or panel_size.y <= 0.0:
		return
	var viewport_to_dock: Transform2D = get_global_transform_with_canvas().affine_inverse()
	var anchor_transform: Transform2D = viewport_to_dock * _placement_anchor.get_global_transform_with_canvas()
	var anchor: Rect2 = (anchor_transform * Rect2(Vector2.ZERO, _placement_anchor.size)).grow(DOCK_MARGIN)
	anchor = anchor.intersection(viewport_bounds)
	if anchor.encloses(viewport_bounds):
		var field_transform: Transform2D = viewport_to_dock * _target.get_global_transform_with_canvas()
		anchor = (field_transform * Rect2(Vector2.ZERO, _target.size)).grow(DOCK_MARGIN).intersection(viewport_bounds)
	var areas: Array[Rect2] = [
		Rect2(viewport_bounds.position.x, anchor.end.y, viewport_bounds.size.x, viewport_bounds.end.y - anchor.end.y),
		Rect2(anchor.end.x, viewport_bounds.position.y, viewport_bounds.end.x - anchor.end.x, viewport_bounds.size.y),
		Rect2(viewport_bounds.position.x, viewport_bounds.position.y, viewport_bounds.size.x, anchor.position.y - viewport_bounds.position.y),
		Rect2(viewport_bounds.position.x, viewport_bounds.position.y, anchor.position.x - viewport_bounds.position.x, viewport_bounds.size.y),
	]
	var best_area: Rect2 = viewport_bounds
	var best_scale: float = 0.0
	for area: Rect2 in areas:
		var fit: float = minf(1.0, minf(area.size.x / panel_size.x, area.size.y / panel_size.y))
		if fit > best_scale:
			best_area = area
			best_scale = fit
	if best_scale <= 0.0:
		return
	_panel.size = panel_size
	_panel.scale = Vector2.ONE * best_scale
	var dock_size: Vector2 = panel_size * best_scale
	_panel.position = (anchor.get_center() - dock_size * 0.5).clamp(best_area.position, best_area.end - dock_size)


func _show_steam_keyboard(multiline: bool, field_rect: Rect2i) -> bool:
	return SteamWorks.show_text_keyboard(multiline, field_rect)


func _dismiss_steam_keyboard() -> void:
	SteamWorks.dismiss_text_keyboard()


func _input(event: InputEvent) -> void:
	if _target == null:
		return

	if event.is_action_pressed(InputActions.UI_CANCEL, false, true):
		get_viewport().set_input_as_handled()
		if _target is LineEdit and _target.has_ime_text():
			_target.cancel_ime()
		elif _target is TextEdit and _target.has_ime_text():
			_target.cancel_ime()
		else:
			_finish()
	elif visible and _handle_key_navigation(event):
		get_viewport().set_input_as_handled()
	elif _target is LineEdit and event is InputEventKey and event.is_action_pressed(InputActions.UI_TEXT_SUBMIT, false, true):
		get_viewport().set_input_as_handled()
		if _target.has_ime_text():
			_target.apply_ime()
		else:
			_finish()


func _handle_key_navigation(event: InputEvent) -> bool:
	if event is InputEventMouseButton and event.is_pressed():
		_keyboard_navigating = false
	if event.is_action_pressed(InputActions.UI_FOCUS_NEXT, false, true) or event.is_action_pressed(InputActions.UI_FOCUS_PREV, false, true):
		_keyboard_navigating = event is InputEventKey
		_step_key_selection(-1 if event.is_action_pressed(InputActions.UI_FOCUS_PREV, false, true) else 1)
		return true

	if event is InputEventKey:
		if not _keyboard_navigating:
			return false
		if event.is_action_pressed(InputActions.UI_TEXT_SUBMIT, false, true):
			_selected_key().press()
			return true
	elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if event.is_action_pressed(InputActions.UI_ACCEPT, false, true):
			_selected_key().press()
			return true
	else:
		return false

	for action: StringName in DIRECTIONS:
		if event.is_action_pressed(action, true, true):
			_move_key_selection(DIRECTIONS[action])
			return true

	if event is InputEventKey and event.is_pressed():
		_keyboard_navigating = false
	return false


func _selected_key() -> Button:
	return _navigation_rows[_selection.y][_selection.x]


func _select_key(selection: Vector2i) -> void:
	_selected_key().queue_redraw()
	_selection = selection
	_selected_key().queue_redraw()


func _move_key_selection(direction: Vector2i) -> void:
	var columns: int = _navigation_rows[_selection.y].size()
	var row: int = posmod(_selection.y + direction.y, _navigation_rows.size())
	var column: int = posmod(_selection.x + direction.x, columns)
	if direction.y != 0:
		column = int((column + 0.5) / columns * _navigation_rows[row].size())
	_select_key(Vector2i(column, row))


func _step_key_selection(step: int) -> void:
	var row: int = _selection.y
	var column: int = _selection.x + step
	if column < 0 or column >= _navigation_rows[row].size():
		row = posmod(row + step, _navigation_rows.size())
		column = 0 if step > 0 else _navigation_rows[row].size() - 1
	_select_key(Vector2i(column, row))


func _draw_key_focus(key: Button) -> void:
	if not _navigation_rows.is_empty() and key == _selected_key():
		key.draw_style_box(key.get_theme_stylebox(&"focus"), Rect2(Vector2.ZERO, key.size))


func _on_layout_toggled(_pressed: bool) -> void:
	var layout: Array[String] = SYMBOL_ROWS if _symbols.button_pressed else LETTER_ROWS
	for row_index: int in range(_key_rows.size()):
		var letters: String = layout[row_index]
		if _shift.button_pressed:
			letters = letters.to_upper()
		for key: Button in _key_rows[row_index].get_children():
			key.text = letters[key.get_index()]


func _on_character_pressed(key: Button) -> void:
	_insert_text(key.text)
	if _shift.button_pressed:
		_shift.button_pressed = false


func _insert_text(value: String) -> void:
	if _target is TextEdit and _target.editable:
		_target.insert_text_at_caret(value)
	elif _target is LineEdit and _target.editable:
		var previous_text: String = _target.text
		var had_selection: bool = _target.has_selection()
		if had_selection:
			_erase_previous_character()
		_target.insert_text_at_caret(value)
		if not had_selection and _target.text != previous_text:
			_target.text_changed.emit(_target.text)


func _erase_previous_character() -> void:
	if _target is TextEdit and _target.editable:
		_target.backspace()
	elif _target is LineEdit and _target.editable:
		if _target.has_selection():
			_target.delete_text(_target.get_selection_from_column(), _target.get_selection_to_column())
			_target.deselect()
		elif _target.caret_column > 0:
			var previous_column: int = 0
			for column: int in TextServerManager.get_primary_interface().string_get_character_breaks(_target.text):
				if column >= _target.caret_column:
					break
				previous_column = column
			_target.delete_text(previous_column, _target.caret_column)


func _on_steam_keyboard_dismissed() -> void:
	if _steam_keyboard_open:
		_steam_keyboard_open = false
		_confirm_edits()


func _on_target_visibility_changed() -> void:
	if not _target.is_visible_in_tree():
		_finish()


func _on_target_exiting() -> void:
	_finish()


func _confirm_edits() -> void:
	if _target is LineEdit and _target.has_ime_text():
		_target.apply_ime()
	elif _target is TextEdit and _target.has_ime_text():
		_target.apply_ime()
	_finish()


func _cancel_edits() -> void:
	if _target is LineEdit and _target.editable:
		_target.cancel_ime()
		if _target.text != _opening_text:
			_target.text = _opening_text
			_target.caret_column = _opening_caret.x
			_target.text_changed.emit(_opening_text)
	elif _target is TextEdit and _target.editable:
		_target.cancel_ime()
		if _target.text != _opening_text:
			_target.select_all()
			_target.insert_text_at_caret(_opening_text)
			_target.set_caret_line(_opening_caret.y)
			_target.set_caret_column(_opening_caret.x)
	_finish()


func _finish() -> void:
	if _target == null:
		return

	_target.visibility_changed.disconnect(_on_target_visibility_changed)
	_target.tree_exiting.disconnect(_on_target_exiting)
	_target.focus_exited.disconnect(_finish)
	if is_instance_valid(_placement_anchor):
		_placement_anchor.item_rect_changed.disconnect(_position_keyboard)
	_target = null
	_placement_anchor = null
	_navigation_rows.clear()
	_keyboard_navigating = false
	if get_tree().process_frame.is_connected(_open_keyboard):
		get_tree().process_frame.disconnect(_open_keyboard)
	if _steam_keyboard_open:
		_steam_keyboard_open = false
		_dismiss_steam_keyboard()

	hide()
