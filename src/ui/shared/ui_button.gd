class_name UIButton
extends Button

## Base texture button for animation, sfx and more
## Attach directly when owner handles pressed, extend only for reusable button behavior

const POP_SOUNDS: Array[AudioStream] = [
	preload("uid://bmmjv51rywjed"), # pop_1.wav
	preload("uid://bs5ws2by636gj"), # pop_2.wav
	preload("uid://51tu1dqta8wv"), # pop_3.wav
	preload("uid://dyr0xhho2e7pv"), # pop_4.wav
]

const HOVER_SOUND: AudioStream = preload("uid://cxb6ockccyuf0") # switch1.wav

var _hover_tween: Tween


func _ready() -> void:
	mouse_entered.connect(_on_focused)
	focus_entered.connect(_on_focused)

	mouse_exited.connect(_on_exited)
	focus_exited.connect(_on_exited)

	pressed.connect(_on_pressed)

	_button_ready()


func _on_pressed() -> void:
	AudioManager.play_ui_sound(POP_SOUNDS.pick_random())

	_button_pressed()


## Function to override instead of _ready
func _button_ready() -> void:
	pass


## Function to override instead of _on_pressed
func _button_pressed() -> void:
	pass


func _on_focused() -> void:
	if disabled:
		return
	if not InputDeviceManager.is_gamepad_active() and not has_focus():
		grab_focus()
	AudioManager.play_ui_sound(HOVER_SOUND)

	pivot_offset = size / 2.0

	if _hover_tween:
		_hover_tween.kill()

	_hover_tween = create_tween()
	_hover_tween.tween_property(self, "scale", Vector2(1.05, 1.05), 0.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _on_exited() -> void:
	if disabled:
		return
	if _hover_tween:
		_hover_tween.kill()

	_hover_tween = create_tween()
	_hover_tween.tween_property(self, "scale", Vector2.ONE, 0.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
