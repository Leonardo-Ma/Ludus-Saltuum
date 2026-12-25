@abstract class_name BaseSkill
extends Node

## Template for all skills

signal availability_changed(available: bool)
@warning_ignore("unused_signal")
signal cooldown_soft_started(duration: float)
@warning_ignore("unused_signal")
signal charges_updated(charges: int)
@warning_ignore("unused_signal")
signal toggled(active: bool)
@warning_ignore("unused_signal")
signal charge_rate_changed(rate: float)

enum HUDMode {
	COOLDOWN = 0, ## Progress bar drains over a duration; blocks input while active
	COOLDOWN_SOFT = 1, ## Progress bar drains but does NOT grey out the slot
	CHARGES = 2, ## Numeric charge counter; slot dims at zero
	TOGGLE = 3, ## Slot shows an outline while active
	NONE = 4, ## Icon only; no state display
	TOGGLE_METER = 5, ## Active outline and remaining charge fill
}

## Injected by SkillsController immediately after add_child()
var definition: SkillDefinition
var skills_controller: SkillsController

## Latest activation availability for HUD bindings
var is_available: bool = true:
	set(value):
		if is_available != value:
			is_available = value
			availability_changed.emit(value)


func get_hud_mode() -> HUDMode:
	return HUDMode.NONE


## Activation gate for HUDMode.COOLDOWN, null for skills without one
func get_cooldown() -> Cooldown:
	return null


## Current state for HUD bindings that attach after activation
func is_toggled_on() -> bool:
	return false


## Remaining charge as a fraction for HUD bindings that attach during use or recharge
func get_charge_ratio() -> float:
	return 0.0


## Signed change in charge fraction per second
func get_charge_rate() -> float:
	return 0.0


## Called once per press of [member SkillDefinition.input_action], optional override [br]
## Jump press reaches skills through PlayerMovementComponent.air_jump_requested instead
func on_input_pressed() -> void:
	pass


## Called every physics frame by SkillsController
## To override
func refresh_availability() -> void:
	pass


## When the player lands, optional override
func on_landed() -> void:
	pass


## Ends active effects at once, called before skill is replaced or reset [br]
## Freed skills keep running until end of frame, so cleanup cannot wait for _exit_tree
func cancel() -> void:
	pass
