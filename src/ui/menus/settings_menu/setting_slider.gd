@abstract class_name SettingSlider
extends HSlider

## Slider bound to one persisted setting, mirrors its value in optional numeric readout
## Re-reads its setting on reset without writing it back, reset already applies and saves

@export var _readout: Label


func _ready() -> void:
	_slider_ready()
	_sync()
	value_changed.connect(_on_value_changed)
	SettingsManager.settings_reset.connect(_sync)


## Function to override instead of _ready
func _slider_ready() -> void:
	pass


## Returns persisted value shown by this slider
@abstract func _read_setting() -> float


## Stores and applies new slider value, persists it through [method SettingsManager.mark_changed]
@abstract func _write_setting(new_value: float) -> void


func _on_value_changed(new_value: float) -> void:
	_write_setting(new_value)
	_update_readout()


func _sync() -> void:
	set_value_no_signal(_read_setting())
	_update_readout()


func _update_readout() -> void:
	if _readout != null:
		_readout.text = _format_readout(value)


## Override for units other than raw value (percent...) [br]
## Keeps step's decimal count so readout width stays stable while dragging
func _format_readout(slider_value: float) -> String:
	return "%.*f" % [step_decimals(step), slider_value]
