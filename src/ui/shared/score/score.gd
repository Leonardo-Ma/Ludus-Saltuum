class_name ScoreView
extends CounterView

## Handles player score and applies a visual animation

var _economy: EconomyController


func bind_economy(economy: EconomyController) -> void:
	if is_instance_valid(_economy):
		_economy.score_changed.disconnect(change_count)
	_economy = economy
	if _economy != null:
		_economy.score_changed.connect(change_count)
	display_count(_economy.score if _economy != null else 0)
