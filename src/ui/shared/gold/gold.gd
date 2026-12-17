class_name GoldView
extends CounterView

## Handles player gold and applies a visual animation

var _economy: EconomyController


func bind_economy(economy: EconomyController) -> void:
	if is_instance_valid(_economy):
		_economy.gold_changed.disconnect(change_count)
	_economy = economy
	if _economy != null:
		_economy.gold_changed.connect(change_count)
	display_count(_economy.gold if _economy != null else 0)
