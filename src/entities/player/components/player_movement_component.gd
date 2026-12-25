@icon("uid://d4g1stey2kdtm") # character_move.png
class_name PlayerMovementComponent
extends MovementComponent

## Player movement controller

signal jumped # emitted only in first ground jump
## Emitted when jump is pressed too late for ground jump
signal air_jump_requested
signal in_air
signal landed
signal crouch_toggled(active: bool)
## Emitted when external movement lock takes over
signal movement_locked
## Emitted when an action acquires exclusive traversal movement
signal traversal_started(source: Node)

const COYOTE_TIME: float = 0.05
const DEADZONE: float = 0.3 # gamepad joystick deadzone to prevent drift
const CROUCH_SPEED_MULTIPLIER: float = 0.5

@export var camera: CameraController
## Time to stop from full speed without input. Below one physics step stops at once
@export_range(0.001, 1.0, 0.001, "or_greater", "suffix:s") var stop_time: float = 0.016

var coyote_timer: float = 0.0

var is_crouching: bool = false
var traversal_active: bool:
	get:
		return is_instance_valid(_traversal_owner)

var _traversal_owner: Node
var _was_on_floor: bool = false
var _crouch_modifiers: Array[StatModifier] = [
	StatModifier.create(StatModifier.Stat.MOVE_SPEED, StatModifier.Operation.MULTIPLY, CROUCH_SPEED_MULTIPLIER),
]
## StatsComponent group while crouching, 0 when standing
var _crouch_modifier_handle: int = 0

@onready var _player: PlayerEntity = owner
@onready var _input: InputController = %InputController


func _child_ready() -> void:
	assert(_player != null, "PlayerEntity owner missing for " + name)
	assert(camera != null, "Camera missing for " + owner.name)
	knockback_started.connect(
		func() -> void:
			movement_direction_changed.emit(Vector2.ZERO, 0.0),
	)
	_input.crouch_pressed.connect(_on_crouch_pressed)


func _move(delta: float) -> void:
	var can_move: bool = _can_move()
	if can_move:
		movement_logic(delta)
	jump_air_logic(delta, can_move)


func _can_move() -> bool:
	return allows_movement_input() and not _player.is_respawning


#region Traversal and movement locks
## Reports an explicit movement lock or traversal that also gates combat actions
func is_movement_locked() -> bool:
	return not movement_enabled or traversal_active


## Reports when locomotion and movement skills can supply velocity
func allows_movement_input() -> bool:
	return not is_movement_locked() and not has_knockback()


## Grants exclusive traversal velocity to source while movement is available
func try_begin_traversal(source: Node) -> bool:
	assert(source != null, "Traversal owner missing in " + name)
	if not allows_movement_input():
		return false
	_traversal_owner = source
	movement_direction_changed.emit(Vector2.ZERO, 0.0)
	if _traversal_owner == source:
		traversal_started.emit(source)
	return _traversal_owner == source


## Releases exclusive traversal velocity if source still owns it
func release_traversal(source: Node) -> bool:
	if _traversal_owner != source:
		return false
	_traversal_owner = null
	return true


func disable_movement(duration: float) -> void:
	_traversal_owner = null
	super(duration)
	movement_locked.emit()
#endregion


#region Horizontal locomotion
func movement_logic(delta: float) -> void:
	# Get raw input vector (works for keyboard and gamepad left stick)
	var input_direction: Vector2 = _input.get_move_vector()
	var input_length: float = input_direction.length()

	# Apply deadzone to ignore tiny stick movements (keyboard always gives 1.0)
	if input_length < DEADZONE:
		input_length = 0.0
		input_direction = Vector2.ZERO

	if input_length > 0.0:
		# Use camera's global basis for movement direction (relative to camera view)
		var camera_basis: Basis = camera.global_transform.basis
		var cam_right: Vector3 = Vector3(camera_basis.x.x, 0.0, camera_basis.x.z).normalized()
		var cam_forward: Vector3 = Vector3(camera_basis.z.x, 0.0, camera_basis.z.z).normalized()
		var direction: Vector3 = (cam_right * input_direction.x + cam_forward * input_direction.y).normalized()

		# Speed scales with stick deflection (0..1); keyboard always produces 1.0
		var current_speed: float = input_length * get_speed()

		# Clamp to allowed maximum
		current_speed = clamp(current_speed, 0.0, get_speed())

		# Calculate blend direction in owner's local space (mesh is child of owner with 0 rotation)
		var local_direction: Vector3 = owner.global_transform.basis.orthonormalized().inverse() * direction
		var speed_factor: float = current_speed / get_speed()
		var blend_direction: Vector2 = Vector2(local_direction.x, local_direction.z) * speed_factor

		movement_direction_changed.emit(blend_direction, speed_factor)

		# Make armature relative to camera instead of locking upfront
		#if direction.length() > 0.01:
		#armature.look_at(armature.global_transform.origin + direction, Vector3.UP)
		owner.velocity.x = direction.x * current_speed
		owner.velocity.z = direction.z * current_speed
	else:
		movement_direction_changed.emit(Vector2.ZERO, 0.0)
		# Higher of both speeds, so speed changes never lengthen stop
		var speed_loss: float = maxf(get_speed(), movement.speed) / stop_time * delta
		var horizontal_velocity: Vector2 = Vector2(_player.velocity.x, _player.velocity.z).move_toward(Vector2.ZERO, speed_loss)
		_player.velocity.x = horizontal_velocity.x
		_player.velocity.z = horizontal_velocity.y
#endregion


#region Jumping and gravity
func jump_air_logic(delta: float, can_move: bool) -> void:
	var is_on_floor_now: bool = owner.is_on_floor()

	if not is_on_floor_now:
		coyote_timer -= delta
		if _was_on_floor:
			in_air.emit()
		if not traversal_active:
			var gravity_scale: float = gravity_multiplier

			if owner.velocity.y < 0.0:
				gravity_scale *= fall_gravity_multiplier

			owner.velocity += owner.get_gravity() * gravity_scale * delta

		# Jump cutting: if jump button is released while moving upwards, cut velocity
		#if Input.is_action_just_released("jump") and owner.velocity.y > 0.0:
		#owner.velocity.y *= 0.5
	else:
		coyote_timer = COYOTE_TIME
		if not _was_on_floor:
			landed.emit()

	_was_on_floor = is_on_floor_now

	# Consumed also while movement is locked, so press never waits for unlock
	var is_jump_pressed: bool = _input.consume_jump_press()
	if not can_move or not is_jump_pressed:
		return

	# Ground jump, only when coyote time is still valid
	if coyote_timer > 0.0:
		jump(get_jump_velocity())
		jumped.emit()
	else:
		air_jump_requested.emit()


# TODO Might be best to emit signal here?
## Doesn't emit signal so caller decide what to announce
func jump(velocity_y: float) -> void:
	owner.velocity.y = velocity_y
	coyote_timer = 0.0
#endregion


#region Crouching
## Stands up, so crouch and its speed multiplier do not survive respawn, load or new game
func reset_stance() -> void:
	_set_crouching(false)


func _on_crouch_pressed() -> void:
	if _can_move() and owner.is_on_floor():
		_set_crouching(not is_crouching)


func _set_crouching(active: bool) -> void:
	if is_crouching == active:
		return
	is_crouching = active
	if active:
		_crouch_modifier_handle = stats.add_modifier_group(_crouch_modifiers, 1)
	else:
		stats.remove_modifier_group(_crouch_modifier_handle)
		_crouch_modifier_handle = 0
	crouch_toggled.emit(active)
#endregion
