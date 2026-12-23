class_name NPCAnimationBridge
extends AnimationBridge

## Speed stat sets playback rate of moving clips, body velocity blends them with idle

@onready var _movement: NPCMovementController = %NPCMovementController
@onready var _stats: StatsComponent = %StatsComponent


func _child_ready() -> void:
	_movement.movement_direction_changed.connect(_on_movement_direction_changed)
	# Modifiers registered while spawning notify after whole entity is ready
	_stats.stat_changed.connect(_on_stat_changed)


func _on_movement_direction_changed(direction: Vector2, _speed_factor: float) -> void:
	_controller.set_movement(direction)


func _on_stat_changed(stat: StatModifier.Stat) -> void:
	if stat == StatModifier.Stat.MOVE_SPEED:
		_controller.set_locomotion_speed(_movement.get_speed_scale())
