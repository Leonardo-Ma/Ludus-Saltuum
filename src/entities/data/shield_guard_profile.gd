@tool
class_name ShieldGuardProfile
extends Resource

## Timing and damage mitigation for one shield

@export_range(0.05, 1.0, 0.01, "suffix:s") var perfect_window: float = 0.18
@export_range(1, 99, 1, "suffix:%") var damage_reduction_percent: int = 45
## Full horizontal arc. Zero uses default from GuardController
@export_range(0.0, 360.0, 0.1, "suffix:°") var guard_arc_degrees: float = 0.0


func validate(item_name: String) -> void:
	assert(perfect_window > 0.0, "Invalid shield perfect-block window in " + item_name)
	assert(damage_reduction_percent > 0 and damage_reduction_percent < 100, "Invalid shield damage reduction in " + item_name)
