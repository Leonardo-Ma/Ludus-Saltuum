extends ProjectTest

## Verifies player size always lands on base scale * active factor, even when changed mid-growth

const PLAYER_SCENE: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
const GIGANTIFY: ChangeSizeStatus = preload("uid://bfr78paglfbvw") # gigantify.tres
const SHRINK: ChangeSizeStatus = preload("uid://b86rvjt6lasya") # shrink.tres
const MID_GROWTH: float = 0.3
const SPAWN_POSITION: Vector3 = Vector3(0.0, 400.0, 0.0)

var _player: PlayerEntity
var _movement: PlayerMovementComponent


func run_tests() -> void:
	var was_paused: bool = get_tree().paused
	get_tree().paused = false
	_player = PLAYER_SCENE.instantiate()
	_player.position = SPAWN_POSITION
	add_child(_player)
	_movement = _player.get_node(^"%PlayerMovementComponent")
	var base_scale: Vector3 = _player.scale
	var base_speed: float = _movement.speed_multiplier

	await _test_removal_mid_growth(base_scale, base_speed)
	await _test_shrink_replaces_gigantify(base_scale, base_speed)

	_player.free()
	get_tree().paused = was_paused
	print("Player size test completed.")


func _test_removal_mid_growth(base_scale: Vector3, base_speed: float) -> void:
	_player.status_manager.apply_status(GIGANTIFY)
	await _wait(MID_GROWTH)
	assert(_player.scale.x > base_scale.x, "Gigantify did not start growing in " + name)

	_player.status_manager.remove_status(GIGANTIFY.get_id())
	await _wait(PlayerSizeController.RESIZE_DURATION + 0.1)
	assert(_player.scale.is_equal_approx(base_scale), "Removal mid-growth left scale %s in %s" % [_player.scale, name])
	assert(is_equal_approx(_movement.speed_multiplier, base_speed), "Removal did not restore speed in " + name)


func _test_shrink_replaces_gigantify(base_scale: Vector3, base_speed: float) -> void:
	_player.status_manager.apply_status(GIGANTIFY)
	await _wait(MID_GROWTH)
	_player.status_manager.apply_status(SHRINK)
	await _wait(PlayerSizeController.RESIZE_DURATION + 0.1)

	var active: Array[ActiveStatusEffect] = _player.status_manager.get_active_statuses()
	var shrink_active: bool = active.any(
		func(effect: ActiveStatusEffect) -> bool:
			return effect.status == SHRINK,
	)
	var gigantify_active: bool = active.any(
		func(effect: ActiveStatusEffect) -> bool:
			return effect.status == GIGANTIFY,
	)
	assert(shrink_active and not gigantify_active, "Shrink only refreshed gigantify in " + name)
	assert(_player.scale.is_equal_approx(base_scale * SHRINK.scale_factor), "Shrink over gigantify left scale %s in %s" % [_player.scale, name])
	assert(is_equal_approx(_movement.speed_multiplier, base_speed * SHRINK.speed_multiplier), "Replacement mixed speed multipliers in " + name)

	_player.status_manager.remove_status(SHRINK.get_id())
	await _wait(PlayerSizeController.RESIZE_DURATION + 0.1)
	assert(_player.scale.is_equal_approx(base_scale), "Removing shrink left scale %s in %s" % [_player.scale, name])
	assert(is_equal_approx(_movement.speed_multiplier, base_speed), "Removing shrink did not restore speed in " + name)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, false).timeout
