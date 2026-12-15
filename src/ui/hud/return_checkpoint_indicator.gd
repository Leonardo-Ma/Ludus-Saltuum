class_name ReturnCheckpointIndicator
extends TextureProgressBar

## Circular clock progress bar while holding return to checkpoint

var _tween: Tween
var _input: CheckpointReturnInput


## Binds to checkpoint hold state from controlled body
func bind_input(input: CheckpointReturnInput) -> void:
	if is_instance_valid(_input):
		_input.hold_started.disconnect(_on_hold_started)
		_input.hold_ended.disconnect(_on_hold_ended)
	_input = input
	if _input == null:
		_on_hold_ended()
		return
	_input.hold_started.connect(_on_hold_started)
	_input.hold_ended.connect(_on_hold_ended)
	_on_hold_started()


func _on_hold_started() -> void:
	var remaining: float = _input.get_hold_time_left()
	if remaining <= 0.0:
		_on_hold_ended()
		return
	if _tween:
		_tween.kill()
	value = max_value * (1.0 - remaining / CheckpointReturnInput.HOLD_DURATION)
	show()
	_tween = create_tween()
	_tween.tween_property(self, "value", max_value, remaining).set_trans(Tween.TRANS_LINEAR)


func _on_hold_ended() -> void:
	if _tween:
		_tween.kill()
		_tween = null
	hide()
