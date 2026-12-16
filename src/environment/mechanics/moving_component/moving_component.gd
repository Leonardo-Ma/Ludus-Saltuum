class_name MovingComponent
extends Node3D

## Drives movement from physics ticks, using path offsets from object's initial position

@export_category("References")
@export var moving_object: Node3D
@export var path: Path3D
## Optional Area3D that gates non-looping movement to bodies in Groups.CONTROLLED
## With no detector, non-looping movement starts immediately and stops at path end
@export var surface_detection: Area3D

@export_category("Movement")
@export_range(0.01, 20.0, 0.01, "or_greater")
var movement_speed: float = 2.0

## Continuously follows path regardless of surface occupancy
@export var loop: bool = false

## Reverses at endpoints when looping. Disable to wrap from end to start
@export var ping_pong: bool = true

## Returns to start after last detected rider leaves
@export var return_when_unoccupied: bool = true:
	set(value):
		return_when_unoccupied = value

		if not value:
			_returning_to_start = false

			if is_instance_valid(_return_delay):
				_return_delay.stop()

## Time after last rider leaves before return begins. Zero starts return immediately
@export_range(0.0, 60.0, 0.1, "or_greater") var return_delay: float = 6.0

@export_category("Orientation")
## Aligns to path tangent during movement. Disable to keep authored orientation
@export var rotate_at_destination: bool = true
@export var face_backward_when_returning: bool = true

## Uses +Z as model forward when enabled, or -Z when disabled
@export var use_model_front: bool = true

@export_range(0.1, 10.0, 0.1, "or_greater") var rotation_speed: float = 3.0

var _riders: Array[Node3D] = []
var _returning_to_start: bool = false
var _loop_direction: float = 1.0
var _current_progress: float = 0.0
var _start_position: Vector3
var _path_start_transform: Transform3D
var _initialized: bool = false

@onready var _return_delay: Timer = %ReturnDelay


func _ready() -> void:
	assert(moving_object != null, "MovingObject missing in " + name)
	assert(path != null, "Path3D missing in " + name)
	assert(path.curve != null, "Path3D curve missing in " + name)
	assert(path.curve.get_baked_length() > 0.0, "Path3D curve has zero length in " + name)

	# Physics ticks drive this body directly, including any child detection areas
	if moving_object is AnimatableBody3D:
		moving_object.sync_to_physics = false

	_current_progress = 0.0

	_return_delay.one_shot = true
	if surface_detection:
		surface_detection.body_entered.connect(_on_body_entered)
		surface_detection.body_exited.connect(_on_body_exited)
	_return_delay.timeout.connect(_on_return_delay_timeout)


func _physics_process(delta: float) -> void:
	if not _initialized:
		initialize_start_transforms()

	if loop:
		_return_delay.stop()
		_returning_to_start = false
		_move_back_and_forth(delta)
		return

	var requires_rider: bool = is_instance_valid(surface_detection)
	if requires_rider:
		_prune_invalid_riders()

	if not requires_rider or not _riders.is_empty():
		_returning_to_start = false
		_return_delay.stop()
		_move_toward_destination(delta)
	elif _returning_to_start and return_when_unoccupied:
		_move_toward_start(delta)


## Captures initial global transform of moving object and path
func initialize_start_transforms() -> void:
	_start_position = moving_object.global_position
	_path_start_transform = path.global_transform
	_initialized = true


#region Rider detection and return delay
func _on_body_entered(body: Node3D) -> void:
	if not body.is_in_group(Groups.CONTROLLED):
		return

	if body not in _riders:
		_riders.append(body)

	_returning_to_start = false
	_return_delay.stop()


## Filtered on enter only, body may leave Groups.CONTROLLED while on platform (entering vehicle)
func _on_body_exited(body: Node3D) -> void:
	if body not in _riders:
		return

	_riders.erase(body)

	if _riders.is_empty():
		_start_return_delay()


func _start_return_delay() -> void:
	_returning_to_start = false

	if loop or not return_when_unoccupied or _current_progress <= 0.0:
		return

	if return_delay <= 0.0:
		_returning_to_start = true
		return

	_return_delay.wait_time = return_delay
	_return_delay.start()


func _on_return_delay_timeout() -> void:
	if (not loop and return_when_unoccupied and _riders.is_empty()):
		_returning_to_start = true


## Removes destroyed rider references before deciding whether to return
func _prune_invalid_riders() -> void:
	for index: int in range(_riders.size() - 1, -1, -1):
		if not is_instance_valid(_riders[index]):
			_riders.remove_at(index)

	if (_riders.is_empty() and _current_progress > 0.0 and _return_delay.is_stopped() and not _returning_to_start):
		_start_return_delay()
#endregion


#region Path movement
func _move_toward_destination(delta: float) -> void:
	var path_length: float = path.curve.get_baked_length()
	if _current_progress >= path_length:
		return

	_current_progress = minf(_current_progress + movement_speed * delta, path_length)
	_apply_path_position()

	if _current_progress < path_length:
		_update_orientation(delta, 1.0)


func _move_toward_start(delta: float) -> void:
	_current_progress = maxf(_current_progress - movement_speed * delta, 0.0)
	_apply_path_position()

	var direction_sign: float = -1.0 if face_backward_when_returning else 1.0
	if _current_progress > 0.0:
		_update_orientation(delta, direction_sign)

	if _current_progress <= 0.0:
		_returning_to_start = false


func _move_back_and_forth(delta: float) -> void:
	var path_length: float = path.curve.get_baked_length()

	if not ping_pong:
		_current_progress = fmod(_current_progress + movement_speed * delta, path_length)
		_apply_path_position()
		_update_orientation(delta, 1.0)
		return

	var next_progress: float = (_current_progress + movement_speed * delta * _loop_direction)

	while next_progress < 0.0 or next_progress > path_length:
		if next_progress > path_length:
			next_progress = path_length - (next_progress - path_length)
			_loop_direction = -1.0
		elif next_progress < 0.0:
			next_progress = -next_progress
			_loop_direction = 1.0

	_current_progress = next_progress
	_apply_path_position()

	var direction_sign: float = -1.0 if (face_backward_when_returning and _loop_direction < 0.0) else 1.0
	_update_orientation(delta, direction_sign)


## Updates global position of moving object relative to path curve offset
func _apply_path_position() -> void:
	var local_offset: Vector3 = path.curve.sample_baked(_current_progress) - path.curve.sample_baked(0.0)
	moving_object.global_position = _start_position + (_path_start_transform.basis * local_offset)


## Smoothly rotates moving object toward path tangent vector
func _update_orientation(delta: float, direction_sign: float) -> void:
	if not rotate_at_destination:
		return

	var path_length: float = path.curve.get_baked_length()
	var sample_distance: float = minf(0.05, path_length)

	var before_progress: float = maxf(_current_progress - sample_distance, 0.0)
	var after_progress: float = minf(_current_progress + sample_distance, path_length)

	var local_tangent: Vector3 = (path.curve.sample_baked(after_progress) - path.curve.sample_baked(before_progress))

	if local_tangent.is_zero_approx():
		return

	var world_forward: Vector3 = (_path_start_transform.basis * local_tangent).normalized() * direction_sign

	if world_forward.is_zero_approx():
		return

	var up_direction: Vector3 = Vector3.UP
	if absf(world_forward.dot(up_direction)) > 0.98:
		up_direction = Vector3.RIGHT

	var target_basis: Basis = Basis.looking_at(world_forward, up_direction, use_model_front)

	var current_scale: Vector3 = moving_object.global_transform.basis.get_scale()
	var current_rotation: Quaternion = moving_object.global_basis.get_rotation_quaternion()
	var target_rotation: Quaternion = target_basis.get_rotation_quaternion()
	var weight: float = 1.0 - exp(-rotation_speed * delta)
	var slerped_rotation: Quaternion = current_rotation.slerp(target_rotation, weight)

	moving_object.global_basis = Basis(slerped_rotation).scaled(current_scale)
#endregion
