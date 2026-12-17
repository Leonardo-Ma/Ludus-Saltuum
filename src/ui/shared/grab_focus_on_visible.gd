extends Node

## Grabs focus when parent becomes visible
## Attach to first focusable button in each menu
## Must be direct child of BaseButton: deliberate parent-attached component, like CollisionShape3D under its body

@onready var button: BaseButton = get_parent()


func _ready() -> void:
	button.visibility_changed.connect(_on_parent_visibility_changed)
	InputDeviceManager.device_changed.connect(_on_device_changed)

	if button.is_visible_in_tree():
		await _grab_focus_if_available()


func _on_parent_visibility_changed() -> void:
	if not button.is_visible_in_tree():
		return

	if InputDeviceManager.is_focus_navigation_active():
		await _grab_focus_if_available()


func _on_device_changed(device: InputDeviceManager.Device) -> void:
	if device == InputDeviceManager.Device.KEYBOARD_MOUSE:
		return

	if not button.is_visible_in_tree() or get_viewport().gui_get_focus_owner() != null:
		return

	await _grab_focus_if_available()


func _grab_focus_if_available() -> void:
	await get_tree().process_frame
	if button.is_visible_in_tree() and get_viewport().gui_get_focus_owner() == null:
		button.grab_focus()
		print_debug(button.name, " Has focus")
