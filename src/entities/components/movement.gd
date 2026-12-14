@icon("uid://bn57rt7oachxy") # entity_move.png
class_name Movement
extends Resource

## Data resource for movement configuration

@export_range(1.0, 100.0, 0.1, "suffix:meters/second?") var speed: float = 5.5
@export_range(6.5, 150.0, 0.1, "suffix:meters/second?") var jump_velocity: float = 7.5

@export_group("Knockback")
@export_range(0.1, 100.0, 0.1, "or_greater", "suffix:m/s²") var knockback_deceleration: float = 32.0
## Scales incoming horizontal push. Zero grants knockback immunity
@export_range(0.0, 1.0, 0.01, "or_greater") var knockback_multiplier: float = 1.0
