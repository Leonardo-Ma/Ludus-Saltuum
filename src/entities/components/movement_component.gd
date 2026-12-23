@abstract class_name MovementComponent
extends Node3D

## Abstract base component handling entity movement and physics collisions through its owner

# These signals go to animation controller, debug...
signal movement_direction_changed(direction: Vector2, speed_factor: float)
signal knockback_started
## Emitted after active knockback expires or is cleared
signal knockback_finished

@export var movement: Movement
## Final speed and jump values, base values come from movement
@export var stats: StatsComponent

var movement_enabled: bool = true

## Runtime bonuses and multipliers
var gravity_multiplier: float = 1.0
## Applied to gravity only while falling
var fall_gravity_multiplier: float = 1.0

var _disable_timer: float = 0.0
var _external_force: Vector3 = Vector3.ZERO
var _knockback_velocity: Vector3 = Vector3.ZERO

@onready var _body: CharacterBody3D = owner


## Children must override this instead of _ready()
@abstract func _child_ready() -> void


## Children must override [br]
## Core movement logic for movement controllers executed each physics frame by owner
@abstract func _move(delta: float) -> void


func _ready() -> void:
	assert(movement != null, "Movement missing for " + owner.name)
	stats.set_base_value(StatModifier.Stat.MOVE_SPEED, movement.speed)
	stats.set_base_value(StatModifier.Stat.JUMP_VELOCITY, movement.jump_velocity)
	_child_ready()


func get_speed() -> float:
	return stats.get_value(StatModifier.Stat.MOVE_SPEED)


## Current speed relative to unmodified one, playback rate keeping moving clips in step with ground
func get_speed_scale() -> float:
	return get_speed() / movement.speed


func get_jump_velocity() -> float:
	return stats.get_value(StatModifier.Stat.JUMP_VELOCITY)


## Executed by entity's _physics_process
func move(delta: float) -> void:
	_update_disable_timer(delta)
	_move(delta)


func disable_movement(duration: float) -> void:
	movement_enabled = false
	_disable_timer = maxf(_disable_timer, duration)
	movement_direction_changed.emit(Vector2.ZERO, 0.0)


func enable_movement() -> void:
	movement_enabled = true
	_disable_timer = 0.0


## Called by external systems (wind, hazards...) to add continuous push force this frame
func add_external_force(force: Vector3) -> void:
	_external_force += force


func _update_disable_timer(delta: float) -> void:
	if _disable_timer <= 0.0:
		return

	_disable_timer -= delta

	if _disable_timer <= 0.0:
		movement_enabled = true


## Returns and clears accumulated external force for this physics step
func consume_external_force() -> Vector3:
	var force: Vector3 = _external_force
	_external_force = Vector3.ZERO
	return force


#region Knockback
## Replaces remaining push with a new world-space horizontal velocity
func apply_knockback(push_velocity: Vector3) -> void:
	push_velocity.y = 0.0
	push_velocity *= movement.knockback_multiplier
	if push_velocity.is_zero_approx():
		return
	var was_active: bool = has_knockback()
	_knockback_velocity = push_velocity
	if not was_active:
		knockback_started.emit()


func has_knockback() -> bool:
	return not _knockback_velocity.is_zero_approx()


## Cancels active knockback
func clear_knockback() -> void:
	if not has_knockback():
		return
	_knockback_velocity = Vector3.ZERO
	knockback_finished.emit()


## Replaces horizontal steering immediately before collision movement
func apply_knockback_to_motion(external_force: Vector3) -> void:
	if has_knockback():
		_body.velocity.x = _knockback_velocity.x + external_force.x
		_body.velocity.z = _knockback_velocity.z + external_force.z


## Uses this step's contacts to discard inward push before decaying remaining velocity
func finish_knockback_step(delta: float) -> void:
	if not has_knockback():
		return

	var remaining_velocity: Vector3 = _knockback_velocity
	if _body.is_on_wall():
		var floor_alignment: float = cos(_body.floor_max_angle)
		for slide_index: int in _body.get_slide_collision_count():
			var collision: KinematicCollision3D = _body.get_slide_collision(slide_index)
			for contact_index: int in collision.get_collision_count():
				var normal: Vector3 = collision.get_normal(contact_index)
				if absf(normal.dot(_body.up_direction)) >= floor_alignment:
					continue
				normal.y = 0.0
				normal = normal.normalized()
				if remaining_velocity.dot(normal) < 0.0:
					remaining_velocity = remaining_velocity.slide(normal)

	remaining_velocity = remaining_velocity.move_toward(Vector3.ZERO, movement.knockback_deceleration * delta)
	if remaining_velocity.is_zero_approx():
		clear_knockback()
	else:
		_knockback_velocity = remaining_velocity
#endregion
