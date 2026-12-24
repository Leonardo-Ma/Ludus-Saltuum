class_name KeyBindingsPanel
extends VBoxContainer

## Populates rebinding rows and manages input capture for rebind [br]
## Shows and edits only scheme of active device, switching device cancels capture [br]
## Skill rows stay hidden until bound player unlocks a skill using them

@export var _row_scene: PackedScene

var _listening: StringName = &""
var _listening_slot: int = 0
## Held input, bound once released so menu never reacts to rest of same press or stick push
var _candidate: InputEvent = null
var _rows: Dictionary[StringName, RebindingRow] = { }
var _skills: SkillsController

@onready var _container: VBoxContainer = %RowsContainer
@onready var _scroll: FocusScrollContainer = %ScrollContainer


func _ready() -> void:
	assert(_row_scene != null, "KeyBindingsPanel: _row_scene not assigned in " + name)
	visibility_changed.connect(_on_visibility_changed)
	InputBindingManager.binding_changed.connect(_on_binding_changed)
	InputDeviceManager.device_changed.connect(_on_device_changed)
	_populate()


func _input(event: InputEvent) -> void:
	# Mouse motion still reaches InputDeviceManager, which cancels gamepad capture
	if _listening == &"" or event is InputEventMouseMotion:
		return
	get_viewport().set_input_as_handled()
	if event.is_echo():
		return

	if event.is_action_pressed(InputActions.PAUSE):
		_stop_listening()
	elif _candidate == null:
		if event.is_pressed() and _is_bindable(event):
			_candidate = event
	elif not event.is_pressed() and event.is_match(_candidate, false):
		InputBindingManager.rebind(_listening, _candidate, _listening_slot)
		_stop_listening()


func _is_bindable(event: InputEvent) -> bool:
	return InputBindingCodec.get_scheme(event) == InputDeviceManager.get_active_scheme() and not InputBindingCodec.encode(event).is_empty()


func _populate() -> void:
	for action: StringName in InputBindingManager.REBINDABLE_ACTIONS:
		var row: RebindingRow = _row_scene.instantiate()
		_container.add_child(row)
		_rows[action] = row
		row.setup(action)
		_scroll.register_item(row, row.get_focus_controls())
		row.rebind_requested.connect(_start_listening)
		row.reset_requested.connect(_on_reset_requested)
	_refresh_skill_rows()


func _on_reset_requested(action: StringName) -> void:
	InputBindingManager.reset_action(action, InputDeviceManager.get_active_scheme())


func _on_binding_changed(_action: StringName) -> void:
	_refresh_conflicts()


func _on_device_changed(_device: InputDeviceManager.Device) -> void:
	_stop_listening()
	_refresh_conflicts()


## Hidden rows are ignored, player could not see what a red input is shared with
func _refresh_conflicts() -> void:
	var visible_actions: Array[StringName] = []
	for action: StringName in _rows:
		if _rows[action].visible:
			visible_actions.append(action)

	var scheme: InputBindingCodec.Scheme = InputDeviceManager.get_active_scheme()
	for action: StringName in visible_actions:
		var events: Array[InputEvent] = InputBindingManager.get_events(action, scheme)
		for slot: int in InputBindingCodec.BINDING_SLOTS:
			var has_conflict: bool = slot < events.size() and InputBindingManager.has_conflict(action, events[slot], visible_actions)
			_rows[action].set_conflict(slot, has_conflict)


func _start_listening(action: StringName, slot: int) -> void:
	_stop_listening()
	_listening = action
	_listening_slot = slot
	_rows[action].start_listening(slot)


func _stop_listening() -> void:
	if _listening == &"":
		return
	_rows[_listening].stop_listening()
	_listening = &""
	_candidate = null
	_refresh_conflicts()


func _on_visibility_changed() -> void:
	if not is_visible_in_tree():
		_stop_listening()


#region Skill rows
## Null hides every skill row
func bind_skills(skills: SkillsController) -> void:
	if is_instance_valid(_skills):
		_skills.skill_unlocked.disconnect(_on_skill_unlocked)
		_skills.resetted_skills.disconnect(_refresh_skill_rows)
	_skills = skills
	if _skills != null:
		_skills.skill_unlocked.connect(_on_skill_unlocked)
		_skills.resetted_skills.connect(_refresh_skill_rows)
	_refresh_skill_rows()


func _on_skill_unlocked(_definition: SkillDefinition) -> void:
	_refresh_skill_rows()


func _refresh_skill_rows() -> void:
	var unlocked_actions: Array[StringName] = []
	if _skills != null:
		for skill: SkillDefinition in _skills.get_unlocked_skills():
			unlocked_actions.append(skill.input_action)
	for action: StringName in InputBindingManager.SKILL_ACTIONS:
		_rows[action].visible = unlocked_actions.has(action)
	_refresh_conflicts()
#endregion
