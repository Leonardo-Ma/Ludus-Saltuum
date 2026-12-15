class_name JumpBoostStatus
extends StatusEffect

const TRAIL_COLOR: Color = Color(0.6, 0.35, 0.95, 0.8)
@export var bonus_speed: float = 5.0


func get_id() -> StringName:
	return &"jump_boost"


func get_status_name() -> String:
	return "Jump Boost"


func on_apply(active_status: ActiveStatusEffect) -> void:
	_apply_boost(active_status, bonus_speed, true)


func on_remove(active_status: ActiveStatusEffect) -> void:
	_apply_boost(active_status, -bonus_speed, false)


func _apply_boost(active_status: ActiveStatusEffect, jump_delta: float, trail_enabled: bool) -> void:
	var movement: PlayerMovementComponent = active_status.target.get_node(^"%PlayerMovementComponent")
	var vfx: VFXController = active_status.target.get_node(^"%VFXController")
	movement.jump_bonus += jump_delta
	vfx.set_trail(get_id(), trail_enabled, TRAIL_COLOR)
