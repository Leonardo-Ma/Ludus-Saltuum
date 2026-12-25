extends ProjectTest

## Verifies rising lava waits for departure, catches up to target depth, never sinks on later areas and resets once its activators respawn

const RISING_LAVA: PackedScene = preload("uid://bod2g08kkmb2t") # rising_lava.tscn
const CLEAR_POSITION: Vector3 = Vector3(0.0, 500.0, 0.0)
const AUTHORED_POSITION: Vector3 = Vector3(0.0, -10.0, 0.0)
const HIGH_AREA_HEIGHT: float = 20.0
const LOW_AREA_HEIGHT: float = 0.0
const START_DEPTH: float = 6.0
const MAX_RISE: float = 32.0
const RISE_SPEED: float = 5.0


func run_tests() -> void:
	var was_paused: bool = get_tree().paused
	get_tree().paused = false

	var holder: Node3D = Node3D.new()
	holder.position = CLEAR_POSITION
	add_child(holder)
	var high_area: Area3D = _add_area(holder, HIGH_AREA_HEIGHT)
	var low_area: Area3D = _add_area(holder, LOW_AREA_HEIGHT)

	var lava: RisingLava = RISING_LAVA.instantiate()
	lava.position = AUTHORED_POSITION
	lava.rise_speed = RISE_SPEED
	lava.start_depth = START_DEPTH
	lava.max_rise = MAX_RISE
	lava.activation_areas.assign([high_area, low_area])
	holder.add_child(lava)

	# Bodies stay outside tree so only emitted signals reach lava
	var controlled: CharacterBody3D = CharacterBody3D.new()
	controlled.add_to_group(Groups.CONTROLLED)
	var controlled_player: PlayerEntity = PlayerEntity.new()
	var respawn_controller: FakeRespawnController = FakeRespawnController.attach_to(controlled, controlled_player)
	var other: CharacterBody3D = CharacterBody3D.new()
	other.add_to_group(Groups.CONTROLLED)
	var other_player: PlayerEntity = PlayerEntity.new()
	FakeRespawnController.attach_to(other, other_player)
	var bystander: CharacterBody3D = CharacterBody3D.new()

	await _test_idle_until_departure(lava, high_area, controlled, bystander)
	await _test_catch_up_and_rise(lava, high_area, low_area, controlled)
	await _test_reset_on_respawn(lava, high_area, controlled, respawn_controller)
	await _test_rise_limit(lava, high_area, controlled)
	await _test_reset_on_respawn(lava, high_area, controlled, respawn_controller)
	await _test_activator_scope(lava, high_area, controlled, other)
	await _test_activator_leaves_tree(lava, high_area, controlled, other)

	holder.free()
	controlled.free()
	controlled_player.free()
	other.free()
	other_player.free()
	bystander.free()
	get_tree().paused = was_paused
	print("Rising lava test completed.")


func _add_area(holder: Node3D, height: float) -> Area3D:
	var area: Area3D = Area3D.new()
	area.position = Vector3(0.0, height, 0.0)
	holder.add_child(area)
	return area


func _test_idle_until_departure(lava: RisingLava, area: Area3D, controlled: CharacterBody3D, bystander: CharacterBody3D) -> void:
	await _wait_physics_frames(3)
	assert(lava.position.is_equal_approx(AUTHORED_POSITION), "Lava rose before activation in " + name)
	assert(not lava.is_physics_processing(), "Lava processed before activation in " + name)

	area.body_entered.emit(bystander)
	area.body_exited.emit(bystander)
	await _wait_physics_frames(3)
	assert(lava.position.is_equal_approx(AUTHORED_POSITION), "Uncontrolled body activated lava in " + name)

	area.body_entered.emit(controlled)
	await _wait_physics_frames(3)
	assert(lava.position.is_equal_approx(AUTHORED_POSITION), "Lava rose while controlled body occupied activation area in " + name)
	assert(not lava.is_physics_processing(), "Lava processed before departure in " + name)


func _test_catch_up_and_rise(lava: RisingLava, high_area: Area3D, low_area: Area3D, controlled: CharacterBody3D) -> void:
	high_area.body_exited.emit(controlled)
	var catch_up_height: float = HIGH_AREA_HEIGHT - START_DEPTH
	assert(lava.position.is_equal_approx(AUTHORED_POSITION), "Lava snapped on departure in " + name)
	assert(lava.is_physics_processing(), "Lava did not start rising after departure in " + name)

	await _wait_physics_frames(3)
	var risen_height: float = lava.position.y
	var normal_step: float = RISE_SPEED * lava.get_physics_process_delta_time()
	assert(risen_height > AUTHORED_POSITION.y + normal_step * 3.0, "Lava did not speed up to catch up in " + name)
	assert(risen_height < catch_up_height, "Lava caught up in one jump in " + name)

	# Lower area only matters when lava lags behind it
	low_area.body_entered.emit(controlled)
	await _wait_physics_frames(3)
	assert(is_equal_approx(lava.position.y, risen_height), "Lower activation area did not pause rising lava in " + name)
	low_area.body_exited.emit(controlled)
	assert(is_equal_approx(lava.position.y, risen_height), "Lower activation area moved lava on departure in " + name)

	await _wait_physics_frames(25)
	var caught_up_height: float = lava.position.y
	assert(caught_up_height >= catch_up_height, "Lava did not reach its catch-up height in " + name)
	await _wait_physics_frames(1)
	assert(is_equal_approx(lava.position.y, caught_up_height + normal_step), "Lava did not return to normal speed in " + name)


func _test_reset_on_respawn(lava: RisingLava, area: Area3D, controlled: CharacterBody3D, respawn_controller: FakeRespawnController) -> void:
	area.body_entered.emit(controlled)
	respawn_controller.respawning = true
	PlayerEvents.respawn_started.emit(controlled, respawn_controller.player, 0.0)
	assert(lava.position.is_equal_approx(AUTHORED_POSITION), "Respawn did not return lava to authored height in " + name)
	assert(not lava.is_physics_processing(), "Lava kept rising after respawn in " + name)
	area.body_exited.emit(controlled)
	await _wait_physics_frames(3)
	assert(lava.position.is_equal_approx(AUTHORED_POSITION), "Leaving activation area during respawn started lava in " + name)
	respawn_controller.respawning = false
	PlayerEvents.respawn_finished.emit(controlled)

	await _wait_physics_frames(3)
	assert(lava.position.is_equal_approx(AUTHORED_POSITION), "Lava rose again before reactivation in " + name)


func _test_activator_scope(lava: RisingLava, area: Area3D, controlled: CharacterBody3D, other: CharacterBody3D) -> void:
	var controlled_player: PlayerEntity = _get_player(controlled)
	var other_player: PlayerEntity = _get_player(other)
	area.body_entered.emit(controlled)
	area.body_exited.emit(controlled)
	await _wait_physics_frames(3)
	PlayerEvents.respawn_started.emit(other, other_player, 0.0)
	assert(lava.position.y > AUTHORED_POSITION.y and lava.is_physics_processing(), "Non-activator respawn reset lava in " + name)

	area.body_entered.emit(other)
	area.body_exited.emit(other)
	PlayerEvents.respawn_started.emit(controlled, controlled_player, 0.0)
	assert(lava.position.y > AUTHORED_POSITION.y, "Lava reset while another activator remained in " + name)
	PlayerEvents.respawn_started.emit(other, other_player, 0.0)
	assert(lava.position.is_equal_approx(AUTHORED_POSITION), "Last activator respawn did not reset lava in " + name)
	assert(not lava.is_physics_processing(), "Lava kept rising after last activator respawned in " + name)
	# Unfinished respawns would keep GameLoadManager save block for later suites
	PlayerEvents.respawn_finished.emit(controlled)
	PlayerEvents.respawn_finished.emit(other)


## Disconnected or freed player never respawns, so leaving tree must release lava
func _test_activator_leaves_tree(lava: RisingLava, area: Area3D, controlled: CharacterBody3D, other: CharacterBody3D) -> void:
	var controlled_player: PlayerEntity = _get_player(controlled)
	var other_player: PlayerEntity = _get_player(other)
	for attempt: int in 2:
		for body: CharacterBody3D in [controlled, other]:
			area.body_entered.emit(body)
			area.body_exited.emit(body)
		await _wait_physics_frames(3)
		controlled_player.tree_exited.emit()
		assert(lava.position.y > AUTHORED_POSITION.y and lava.is_physics_processing(), "Lava reset while another activator stayed in tree in " + name)
		other_player.tree_exited.emit()
		assert(
			lava.position.is_equal_approx(AUTHORED_POSITION),
			"Last activator leaving tree did not reset lava on attempt %d in %s" % [attempt, name],
		)
		assert(not lava.is_physics_processing(), "Lava kept rising after last activator left tree in " + name)


func _get_player(body: CharacterBody3D) -> PlayerEntity:
	var respawn_controller: FakeRespawnController = body.get_node(^"%RespawnController")
	return respawn_controller.player


func _test_rise_limit(lava: RisingLava, area: Area3D, controlled: CharacterBody3D) -> void:
	lava.max_rise = 2.0
	area.body_entered.emit(controlled)
	area.body_exited.emit(controlled)
	assert(lava.position.is_equal_approx(AUTHORED_POSITION), "Activation snapped lava to rise limit in " + name)
	await _wait_physics_frames(3)
	var limit: float = AUTHORED_POSITION.y + lava.max_rise
	assert(is_equal_approx(lava.position.y, limit), "Lava did not stop at rise limit in " + name)
	assert(not lava.is_physics_processing(), "Lava kept processing at rise limit in " + name)
	lava.max_rise = MAX_RISE


func _wait_physics_frames(count: int) -> void:
	for _frame: int in count:
		await get_tree().physics_frame
