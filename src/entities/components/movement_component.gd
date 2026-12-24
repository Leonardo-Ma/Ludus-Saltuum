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

## Multiplier by source, in order they were added
var _gravity_overrides: Dictionary[Node, float] = { }
var _disable_timer: float = 0.0
var _push_velocity: Vector3 = Vector3.ZERO
## Push already inside body velocity for current step
var _step_push_velocity: Vector3 = Vector3.ZERO
var _accelerated_velocity: Vector3 = Vector3.ZERO
var _drag_damping: float = 0.0
var _drag_speed_limit: float = INF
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


#region Movement stats
func get_speed() -> float:
	return stats.get_value(StatModifier.Stat.MOVE_SPEED)


## Current speed relative to unmodified one, playback rate keeping moving clips in step with ground
func get_speed_scale() -> float:
	return get_speed() / movement.speed


func get_jump_velocity() -> float:
	return stats.get_value(StatModifier.Stat.JUMP_VELOCITY)
#endregion


## Executed by entity's _physics_process
func move(delta: float) -> void:
	_update_disable_timer(delta)
	_apply_drag(delta)
	_move(delta)


#region Movement locks
func disable_movement(duration: float) -> void:
	movement_enabled = false
	_disable_timer = maxf(_disable_timer, duration)
	movement_direction_changed.emit(Vector2.ZERO, 0.0)


func enable_movement() -> void:
	movement_enabled = true
	_disable_timer = 0.0


func _update_disable_timer(delta: float) -> void:
	if _disable_timer <= 0.0:
		return

	_disable_timer -= delta

	if _disable_timer <= 0.0:
		movement_enabled = true
#endregion


#region Gravity overrides
## Latest added source wins until removed, so overlapping sources can leave in any order
func add_gravity_override(source: Node, multiplier: float) -> void:
	_gravity_overrides[source] = multiplier
	gravity_multiplier = multiplier


func remove_gravity_override(source: Node) -> void:
	_gravity_overrides.erase(source)
	if _gravity_overrides.is_empty():
		gravity_multiplier = 1.0
	else:
		gravity_multiplier = _gravity_overrides.values().back()
#endregion


#region External motion
## Called by external systems (wind, hazards...) every physics step to push body sideways [br]
## Moves body at given horizontal speed on top of steering for one step and never builds up
func add_push_velocity(push_velocity: Vector3) -> void:
	push_velocity.y = 0.0
	_push_velocity += push_velocity


## Called by external systems (wind, hazards...) every physics step to accelerate body [br]
## Builds up over time on vertical axis, steering replaces horizontal velocity
func add_acceleration(acceleration: Vector3, delta: float) -> void:
	_accelerated_velocity += acceleration * delta


## Called by external systems (wind, water...) every physics step to slow body [br]
## [param damping] is exponential decay rate per second, overlapping sources add it and share lowest speed limit
func add_drag(damping: float, speed_limit: float) -> void:
	_drag_damping += damping
	_drag_speed_limit = minf(_drag_speed_limit, speed_limit)


func _apply_drag(delta: float) -> void:
	_body.velocity = (_body.velocity * exp(-_drag_damping * delta)).limit_length(_drag_speed_limit)
	_drag_damping = 0.0
	_drag_speed_limit = INF


## Returns and clears velocity added by external systems for this physics step
func consume_external_velocity() -> Vector3:
	var external_velocity: Vector3 = _push_velocity + _accelerated_velocity
	_step_push_velocity = _push_velocity
	_push_velocity = Vector3.ZERO
	_accelerated_velocity = Vector3.ZERO
	return external_velocity


## Drops motion queued by external systems while body did not simulate (dormancy, respawn...)
func discard_external_motion() -> void:
	_push_velocity = Vector3.ZERO
	_accelerated_velocity = Vector3.ZERO
	_drag_damping = 0.0
	_drag_speed_limit = INF
#endregion


#region Collision movement
## Moves body with this step's push, then leaves only its own velocity [br]
## Own velocity meets contacts by itself, so push neither builds up nor takes momentum away
func slide_body() -> void:
	var own_velocity: Vector3 = _body.velocity - _step_push_velocity
	_body.move_and_slide()
	if _step_push_velocity.is_zero_approx():
		return
	own_velocity = _slide_along_walls(own_velocity)
	_body.velocity.x = own_velocity.x
	_body.velocity.z = own_velocity.z


## Removes horizontal velocity heading into walls touched in this step
func _slide_along_walls(horizontal_velocity: Vector3) -> Vector3:
	if not _body.is_on_wall():
		return horizontal_velocity

	var floor_alignment: float = cos(_body.floor_max_angle)
	for slide_index: int in _body.get_slide_collision_count():
		var collision: KinematicCollision3D = _body.get_slide_collision(slide_index)
		for contact_index: int in collision.get_collision_count():
			var normal: Vector3 = collision.get_normal(contact_index)
			if absf(normal.dot(_body.up_direction)) >= floor_alignment:
				continue
			normal.y = 0.0
			normal = normal.normalized()
			if horizontal_velocity.dot(normal) < 0.0:
				horizontal_velocity = horizontal_velocity.slide(normal)
	return horizontal_velocity
#endregion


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
func apply_knockback_to_motion(external_velocity: Vector3) -> void:
	if has_knockback():
		_body.velocity.x = _knockback_velocity.x + external_velocity.x
		_body.velocity.z = _knockback_velocity.z + external_velocity.z


## Uses this step's contacts to discard inward push before decaying remaining velocity
func finish_knockback_step(delta: float) -> void:
	if not has_knockback():
		return

	var remaining_velocity: Vector3 = _slide_along_walls(_knockback_velocity)
	remaining_velocity = remaining_velocity.move_toward(Vector3.ZERO, movement.knockback_deceleration * delta)
	if remaining_velocity.is_zero_approx():
		clear_knockback()
	else:
		_knockback_velocity = remaining_velocity
#endregion
