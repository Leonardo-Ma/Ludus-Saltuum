extends ProjectTest

## Verifies wind, push, drag and gravity field contracts plus stopping distance through authored player and monster scenes

const PLAYER: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
const SLIME: PackedScene = preload("uid://51ce6tr85aff") # slime.tscn
const WIND: PackedScene = preload("uid://y5l0u6fifvpy") # tornado.tscn
const GRAVITY_FIELD: PackedScene = preload("uid://c7tmf6rofuw1j") # gravity_field.tscn
const START_POSITION: Vector3 = Vector3(0.0, 0.2, 0.0)
const MONSTER_POSITION: Vector3 = Vector3(40.0, 0.2, 40.0)
const GRAVITY_FIELD_POSITION: Vector3 = Vector3(-40.0, 0.2, -40.0)
const LOW_GRAVITY: float = 3.0
const HEAVY_GRAVITY: float = 25.0
const WIND_PUSH_SPEED: float = 0.8
const WIND_LIFT_ACCELERATION: float = 60.0
const WIND_SCALE: float = 6.0
const LOCK_SECONDS: float = 1.0
const SOFT_STOP_SECONDS: float = 0.5
const LAUNCH_SPEED: float = 5.0
const PUSH_SPEED: float = 2.0
const LOW_WIND_SPEED: float = 3.0

var _player: PlayerEntity
var _movement: PlayerMovementComponent


func run_tests() -> void:
	MusicController.set_direction_enabled(false)
	MusicController.stop(0.0)
	var was_paused: bool = get_tree().paused
	var floor_body: StaticBody3D = _add_floor()
	_player = PLAYER.instantiate()
	_movement = _player.get_node(^"%MovementComponent")
	_player.position = START_POSITION
	add_child(_player)
	ApplicationStateManager.request_play_from_save()
	await _movement.landed

	for run: int in 2:
		await _test_horizontal_wind()
		await _test_pushes_expire_while_locked()
		await _test_push_keeps_momentum()
		await _test_push_against_wall()
		await _test_monster_push()
		await _test_vertical_wind_builds_up()
		await _test_wind_speed_limit()
		_test_overlapping_gravity_fields()
		await _test_stop_time()

	ApplicationStateManager.request_main_menu()
	if not was_paused:
		release_main_menu_pause()
	_player.queue_free()
	floor_body.queue_free()
	MusicController.set_direction_enabled(true)
	print("External push test completed")


#region Fixture
func _add_floor() -> StaticBody3D:
	var floor_body: StaticBody3D = StaticBody3D.new()
	var collision: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = Vector3(200.0, 1.0, 200.0)
	collision.shape = shape
	collision.position.y = -0.5
	floor_body.add_child(collision)
	add_child(floor_body)
	return floor_body


## Wind blows along local +Z, both strengths are always set so wind must pick by direction
func _add_wind(direction: Vector3, up: Vector3) -> WindTube:
	var wind: WindTube = WIND.instantiate()
	wind.push_speed = WIND_PUSH_SPEED
	wind.lift_acceleration = WIND_LIFT_ACCELERATION
	wind.transform = Transform3D(Basis.looking_at(-direction, up).scaled(Vector3.ONE * WIND_SCALE), _player.global_position)
	add_child(wind)
	return wind


## Field stands away from player, so player enters and exits only through its signals
func _add_gravity_field(gravity: float) -> GravityField:
	var field: GravityField = GRAVITY_FIELD.instantiate()
	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.shape = BoxShape3D.new()
	field.add_child(collision)
	field.gravity_override = gravity
	field.position = GRAVITY_FIELD_POSITION
	add_child(field)
	return field


func _wait_steps(count: int) -> void:
	for step: int in count:
		await _player.motion_resolved


func _reset_player() -> void:
	_player.global_position = START_POSITION
	_player.velocity = Vector3.ZERO
	await _wait_steps(10)
#endregion


#region Pushes
func _test_horizontal_wind() -> void:
	await _reset_player()
	var wind: WindTube = _add_wind(Vector3.RIGHT, Vector3.UP)
	await _wait_steps(5)
	for step: int in 10:
		await _player.motion_resolved
		var speed: float = _player.get_real_velocity().x
		assert(absf(speed - WIND_PUSH_SPEED) < 0.01, "Wind pushed at %f instead of %f in %s" % [speed, WIND_PUSH_SPEED, name])
	wind.free()
	await _wait_steps(2)
	assert(is_zero_approx(_player.get_real_velocity().x), "Push outlived wind in " + name)


func _test_pushes_expire_while_locked() -> void:
	await _reset_player()
	_movement.disable_movement(LOCK_SECONDS)
	var push: Vector3 = Vector3.RIGHT * 2.0
	for step: int in 20:
		_movement.add_push_velocity(push)
		await _player.motion_resolved
		var speed: float = _player.get_real_velocity().x
		assert(absf(speed - push.x) < 0.01, "Push built up to %f while movement was locked in %s" % [speed, name])
	_movement.enable_movement()


func _test_push_keeps_momentum() -> void:
	await _reset_player()
	_movement.disable_movement(LOCK_SECONDS)
	_player.velocity = Vector3.LEFT * LAUNCH_SPEED
	for step: int in 10:
		_movement.add_push_velocity(Vector3.RIGHT * PUSH_SPEED)
		await _player.motion_resolved
		var speed: float = _player.get_real_velocity().x
		assert(absf(speed - PUSH_SPEED + LAUNCH_SPEED) < 0.01, "Opposing push changed launch to %f in %s" % [speed, name])

	# Launch pads write velocity between steps, while last push is already spent
	_player.velocity = Vector3.RIGHT * LAUNCH_SPEED
	await _player.motion_resolved
	assert(absf(_player.get_real_velocity().x - LAUNCH_SPEED) < 0.01, "Expired push slowed new launch in " + name)
	_movement.enable_movement()


func _test_push_against_wall() -> void:
	await _reset_player()
	var wall: StaticBody3D = StaticBody3D.new()
	var collision: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = Vector3(0.2, 6.0, 40.0)
	collision.shape = shape
	wall.add_child(collision)
	wall.position = _player.global_position + Vector3.RIGHT * 0.6
	add_child(wall)
	_movement.disable_movement(LOCK_SECONDS)
	_player.velocity = Vector3(LAUNCH_SPEED, 0.0, LAUNCH_SPEED)
	for step: int in 20:
		_movement.add_push_velocity(Vector3.RIGHT * PUSH_SPEED)
		await _player.motion_resolved
	assert(_player.is_on_wall() and is_zero_approx(_player.velocity.x), "Wall kept inward momentum in " + name)
	assert(absf(_player.velocity.z - LAUNCH_SPEED) < 0.01, "Push into wall changed speed along it in " + name)
	wall.free()
	_movement.enable_movement()


func _test_monster_push() -> void:
	var monster: NPCEntity = SLIME.instantiate()
	monster.position = MONSTER_POSITION
	add_child(monster)
	monster.set_physics_process(false)
	monster.goap_agent.set_process(false)
	monster.perception_system.set_scanning_enabled(false)
	var movement: NPCMovementController = monster.npc_movement_controller
	var delta: float = monster.get_physics_process_delta_time()
	for step: int in 5:
		await get_tree().physics_frame
		movement.add_push_velocity(Vector3.RIGHT * PUSH_SPEED)
		monster._physics_process(delta)
		var speed: float = monster.get_real_velocity().x
		assert(absf(speed - PUSH_SPEED) < 0.01, "Push moved monster at %f in %s" % [speed, name])
		assert(is_zero_approx(monster.velocity.x), "Push stayed in monster velocity in " + name)
	await get_tree().physics_frame
	monster._physics_process(delta)
	assert(absf(monster.get_real_velocity().x) < 0.01, "Push outlived its step on monster in " + name)

	# Wind stands at player, so monster enters only through this signal
	var wind: WindTube = _add_wind(Vector3.RIGHT, Vector3.UP)
	wind.set_physics_process(false)
	wind.body_entered.emit(monster)
	for step: int in 5:
		await get_tree().physics_frame
		wind._physics_process(delta)
		monster._physics_process(delta)
		var speed: float = monster.get_real_velocity().x
		assert(absf(speed - WIND_PUSH_SPEED) < 0.01, "Wind moved monster at %f in %s" % [speed, name])
	wind.free()
	monster.free()


func _test_vertical_wind_builds_up() -> void:
	await _reset_player()
	var wind: WindTube = _add_wind(Vector3.UP, Vector3.RIGHT)
	await _wait_steps(5)
	var early_speed: float = _player.velocity.y
	await _wait_steps(5)
	assert(early_speed > 0.0 and _player.velocity.y > early_speed * 1.5, "Vertical wind did not build up in " + name)
	wind.free()
	_player.global_position = START_POSITION
	_player.velocity = Vector3.ZERO
	await _wait_steps(2)


## Limit must hold whether wind steps before or after player
func _test_wind_speed_limit() -> void:
	for wind_first: bool in [true, false]:
		await _reset_player()
		var wind: WindTube = _add_wind(Vector3.UP, Vector3.RIGHT)
		wind.max_wind_speed = LOW_WIND_SPEED
		if wind_first:
			move_child(wind, 0)
		await _wait_steps(20)
		var limit: float = LOW_WIND_SPEED + WIND_LIFT_ACCELERATION * _player.get_physics_process_delta_time()
		assert(
			_player.velocity.y > LOW_WIND_SPEED * 0.5 and _player.velocity.y <= limit,
			"Wind lifted at %f past limit %f in %s" % [_player.velocity.y, limit, name],
		)
		wind.free()
#endregion


#region Gravity fields
func _test_overlapping_gravity_fields() -> void:
	var default_gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
	var low: GravityField = _add_gravity_field(LOW_GRAVITY)
	var heavy: GravityField = _add_gravity_field(HEAVY_GRAVITY)

	low.body_entered.emit(_player)
	assert(is_equal_approx(_movement.gravity_multiplier, LOW_GRAVITY / default_gravity), "Field did not override gravity in " + name)
	heavy.body_entered.emit(_player)
	assert(is_equal_approx(_movement.gravity_multiplier, HEAVY_GRAVITY / default_gravity), "Latest field did not win in " + name)
	low.body_exited.emit(_player)
	assert(is_equal_approx(_movement.gravity_multiplier, HEAVY_GRAVITY / default_gravity), "Leaving first field reset second one in " + name)
	heavy.body_exited.emit(_player)
	assert(is_equal_approx(_movement.gravity_multiplier, 1.0), "Gravity stayed overridden outside fields in " + name)

	low.body_entered.emit(_player)
	heavy.body_entered.emit(_player)
	heavy.body_exited.emit(_player)
	assert(is_equal_approx(_movement.gravity_multiplier, LOW_GRAVITY / default_gravity), "Leaving second field dropped first one in " + name)
	low.body_exited.emit(_player)
	assert(is_equal_approx(_movement.gravity_multiplier, 1.0), "Nested fields left gravity overridden in " + name)

	low.free()
	heavy.free()
#endregion


#region Locomotion stopping
func _test_stop_time() -> void:
	var default_stop_time: float = _movement.stop_time
	await _reset_player()
	_player.velocity.x = _movement.get_speed()
	await _wait_steps(1)
	assert(is_zero_approx(_player.velocity.x), "Default stop time no longer stops at once in " + name)

	_movement.stop_time = SOFT_STOP_SECONDS
	var steps: int = roundi(SOFT_STOP_SECONDS * Engine.physics_ticks_per_second)
	_player.velocity.x = _movement.get_speed()
	await _wait_steps(steps / 2)
	assert(absf(_player.velocity.x - _movement.get_speed() * 0.5) < 0.2, "Soft stop lost pace at half time in " + name)
	await _wait_steps(steps / 2 + 2)
	assert(is_zero_approx(_player.velocity.x), "Soft stop outlasted its duration in " + name)

	_player.velocity = Vector3(3.0, 0.0, 4.0).normalized() * _movement.get_speed()
	await _wait_steps(steps / 2)
	var diagonal: Vector2 = Vector2(_player.velocity.x, _player.velocity.z)
	assert(absf(diagonal.length() - _movement.get_speed() * 0.5) < 0.2, "Diagonal stop used another pace in " + name)
	assert(absf(diagonal.angle_to(Vector2(3.0, 4.0))) < 0.01, "Diagonal stop curved in " + name)
	_movement.stop_time = default_stop_time
#endregion
