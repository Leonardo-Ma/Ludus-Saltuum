class_name PlayerFeatherFallSkill
extends BaseSkill

## Toggleable slow-fall

@export_category("Feather Fall")
@export_range(0.1, 50.0, 0.1, "suffix:m/s") var max_fall_speed: float = 5.0
@export_range(0.1, 30.0, 0.1, "suffix:s") var max_duration: float = 6.0
@export_range(0.1, 5.0, 0.1, "suffix:s") var ground_recharge_duration: float = 0.4

var _is_toggled: bool = false
var _remaining_duration: float
var _charge_rate: float = 0.0
var _particles_active: bool = false


#region Setup and HUD
func _ready() -> void:
	_remaining_duration = max_duration
	skills_controller.entity.velocity_prepared.connect(_on_velocity_prepared)
	skills_controller.input_enabled_changed.connect(_on_input_enabled_changed)


func _exit_tree() -> void:
	_set_toggled(false)
	_set_charge_rate(0.0)


func get_hud_mode() -> HUDMode:
	return HUDMode.TOGGLE_METER


func is_toggled_on() -> bool:
	return _is_toggled


func get_charge_ratio() -> float:
	return _remaining_duration / max_duration


func get_charge_rate() -> float:
	return _charge_rate
#endregion


#region Activation and recharge
func process_input() -> void:
	if not Input.is_action_just_pressed(definition.input_action):
		return
	if _is_toggled:
		_set_toggled(false)
		return
	if not is_available or skills_controller.is_sliding or not skills_controller.movement_controller.allows_movement_input():
		return
	_set_toggled(true)


func _on_velocity_prepared(delta: float) -> void:
	if is_queued_for_deletion():
		_set_toggled(false)
		_set_charge_rate(0.0)
		return
	var player: PlayerEntity = skills_controller.entity
	if player.is_respawning:
		_set_charge_rate(0.0)
		return
	if player.is_on_floor():
		_update_feather_particles(false)
		_advance_charge(delta, 1.0 / ground_recharge_duration)
		return

	var is_using: bool = (
		_is_toggled and player.velocity.y < 0.0 and not skills_controller.is_sliding and skills_controller.movement_controller.allows_movement_input()
	)
	if is_using:
		player.velocity.y = maxf(player.velocity.y, -max_fall_speed)
		_advance_charge(delta, -1.0 / max_duration)
	else:
		_set_charge_rate(0.0)
	_update_feather_particles(is_using and _is_toggled)


func _advance_charge(delta: float, rate: float) -> void:
	var target_duration: float = max_duration if rate > 0.0 else 0.0
	if _remaining_duration == target_duration:
		_set_charge_rate(0.0)
		return

	_set_charge_rate(rate)
	_remaining_duration = move_toward(_remaining_duration, target_duration, absf(rate) * max_duration * delta)
	if is_equal_approx(_remaining_duration, target_duration):
		_remaining_duration = target_duration
		_set_charge_rate(0.0)

	is_available = _remaining_duration > 0.0
	if not is_available:
		_set_toggled(false)


func _set_charge_rate(rate: float) -> void:
	if _charge_rate != rate:
		_charge_rate = rate
		charge_rate_changed.emit(rate)


func _set_toggled(active: bool) -> void:
	if _is_toggled == active:
		return

	_is_toggled = active
	if not active:
		_update_feather_particles(false)
		if _charge_rate < 0.0:
			_set_charge_rate(0.0)
	toggled.emit(active)
#endregion


#region Visual effects
func _on_input_enabled_changed(enabled: bool) -> void:
	if not enabled:
		_set_charge_rate(0.0)
		_update_feather_particles(false)


func _update_feather_particles(active: bool) -> void:
	if _particles_active == active:
		return
	_particles_active = active
	skills_controller.vfx_controller.toggle_feather_fall(active, skills_controller.entity)
#endregion
