class_name ConfirmationPopup
extends PopupTemplate

## Icon-based yes/no popup, emits selected result. Layout lives in each scene (icons, image, video...)
## New confirmation = scene with %YesButton and %NoButton using this script or subclass, new [enum Kind] value, child of PopupsManager

signal choice_made(confirmed: bool)

enum Kind {
	## Content chosen by caller at runtime, see [IconConfirmationPopup]
	CUSTOM = 0,
	SKIP_LEVEL = 1,
}

@export var kind: Kind

var _is_active: bool = false

@onready var _yes_button: Button = %YesButton
@onready var _no_button: Button = %NoButton


func _ready() -> void:
	_yes_button.pressed.connect(_on_yes_pressed)
	_no_button.pressed.connect(_on_no_pressed)


## Arms popup so next choice or close emits [signal choice_made]
func begin_confirmation() -> void:
	assert(not _is_active, "Confirmation already active in " + name)
	_is_active = true


func focus_cancel() -> void:
	_no_button.grab_focus()


func hide_popup() -> void:
	_finish_confirmation(false)


func _finish_confirmation(confirmed: bool) -> void:
	if not _is_active:
		hide()
		return

	_is_active = false
	hide()
	choice_made.emit(confirmed)


func _on_yes_pressed() -> void:
	_finish_confirmation(true)


func _on_no_pressed() -> void:
	_finish_confirmation(false)
