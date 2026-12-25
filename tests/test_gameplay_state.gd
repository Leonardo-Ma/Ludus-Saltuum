extends ProjectTest

## Verifies mode requests through physics overlaps, control handoffs and application menus

const PLAYER_SCENE: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
const CAR_SCENE: PackedScene = preload("uid://c3c0sejgavc7h") # car.tscn
const CAR_EXIT_SCENE: PackedScene = preload("uid://dtuht3gos28nm") # car_exit_zone.tscn
const PORTAL_SCENE: PackedScene = preload("uid://c32lde0fr367t") # portal.tscn
const ZONE_SCENE: PackedScene = preload("uid://b73j2aliqwvvc") # change_gameplay_state_area_3d.tscn
const CHUNK_SCENE: PackedScene = preload("uid://pj23j5mj4bnh") # 04_short_grass_right.tscn
const UI_SCENE: PackedScene = preload("uid://cwgqh61gpa36j") # ui.tscn
const MOUSE_MODE_MANAGER: GDScript = preload("uid://buxc8pi1ca70v") # mouse_mode_manager.gd
const PAUSE_MANAGER: GDScript = preload("uid://ca4leb1u2kaje") # pause_manager.gd
const TEST_HEIGHT: float = 100.0

var _mode_changes: Array[GameplayStateManager.GameplayMode] = []


func run_tests() -> void:
	_test_mouse_mode_priority()
	_test_gamepad_hides_requested_cursor()
	_test_pause_manager_exit_order()
	var was_paused: bool = PauseManager.is_paused()
	var world: Node3D = Node3D.new()
	world.name = "GameplayStateTestWorld"
	var player: PlayerEntity = PLAYER_SCENE.instantiate()
	player.position = Vector3(15.0, TEST_HEIGHT, 0.0)
	world.add_child(player)
	get_tree().root.add_child(world)

	GameplayStateManager.gameplay_mode_changed.connect(_on_mode_changed)
	ApplicationStateManager.request_play_from_save()
	var maze: ChangeGameplayStateArea3D = _add_zone(world, -3.0, GameplayStateManager.GameplayMode.MAZE)
	var combat: ChangeGameplayStateArea3D = _add_zone(world, 3.0, GameplayStateManager.GameplayMode.COMBAT)
	await _test_overlap_exits(player)
	await _test_actor_scope(world, player)
	await _test_pause_and_settings(player)
	await _test_vehicle_exit(world, player)
	await _test_vehicle_portal(world, player)
	await _test_generic_vehicle_zone(world, player)
	await _test_area_priority_and_unload(world, player)

	ApplicationStateManager.request_main_menu()
	_assert_mode(GameplayStateManager.GameplayMode.NONE)
	if not was_paused:
		release_main_menu_pause()
	var stopped_time: float = ApplicationStateManager.get_play_time()
	world.queue_free()
	await get_tree().process_frame
	assert(ApplicationStateManager.get_play_time() == stopped_time, "Clock advanced at main menu in " + name)
	assert(not is_instance_valid(maze) and not is_instance_valid(combat), "Gameplay zones survived world teardown in " + name)


func _test_mouse_mode_priority() -> void:
	var previous_mode: Input.MouseMode = Input.mouse_mode
	var manager: MOUSE_MODE_MANAGER = MOUSE_MODE_MANAGER.new()
	var modes_by_priority: Dictionary[MouseModeManager.Source, Input.MouseMode] = {
		MouseModeManager.Source.POPUP: Input.MOUSE_MODE_CONFINED_HIDDEN,
		MouseModeManager.Source.DEBUG: Input.MOUSE_MODE_CONFINED,
		MouseModeManager.Source.MENU: Input.MOUSE_MODE_HIDDEN,
		MouseModeManager.Source.GAMEPLAY: Input.MOUSE_MODE_CAPTURED,
		MouseModeManager.Source.DEVICE: Input.MOUSE_MODE_VISIBLE,
	}
	for source: MouseModeManager.Source in modes_by_priority:
		manager.request_mode(source, modes_by_priority[source], self)
	var resolved_modes: Array[Input.MouseMode] = []
	for source: MouseModeManager.Source in modes_by_priority:
		resolved_modes.append(manager._get_requested_mode())
		manager.release(source, self)

	var first_overlay: Node = Node.new()
	var second_overlay: Node = Node.new()
	manager.request_mode(MouseModeManager.Source.DEBUG, Input.MOUSE_MODE_CONFINED, first_overlay)
	manager.request_mode(MouseModeManager.Source.DEBUG, Input.MOUSE_MODE_HIDDEN, second_overlay)
	var overlapping_mode: Input.MouseMode = manager._get_requested_mode()
	manager.release(MouseModeManager.Source.DEBUG, second_overlay)
	var remaining_mode: Input.MouseMode = manager._get_requested_mode()
	manager.release(MouseModeManager.Source.DEBUG, first_overlay)
	var default_mode: Input.MouseMode = manager._get_requested_mode()
	first_overlay.free()
	second_overlay.free()

	var exiting_overlay: Node = Node.new()
	add_child(exiting_overlay)
	manager.request_mode(MouseModeManager.Source.DEBUG, Input.MOUSE_MODE_HIDDEN, exiting_overlay)
	manager.request_mode(MouseModeManager.Source.POPUP, Input.MOUSE_MODE_CONFINED, exiting_overlay)
	# Partial release must keep exit watch for requester's remaining source
	manager.release(MouseModeManager.Source.POPUP, exiting_overlay)
	var partially_released_mode: Input.MouseMode = manager._get_requested_mode()
	exiting_overlay.free()
	var exited_mode: Input.MouseMode = manager._get_requested_mode()
	manager.free()
	Input.mouse_mode = previous_mode

	assert(resolved_modes == modes_by_priority.values(), "Mouse modes resolved out of source order in " + name)
	assert(overlapping_mode == Input.MOUSE_MODE_HIDDEN, "Newest debug overlay did not win in " + name)
	assert(remaining_mode == Input.MOUSE_MODE_CONFINED, "Closing one debug overlay cleared another in " + name)
	assert(default_mode == Input.MOUSE_MODE_VISIBLE, "Releasing all requests did not restore default mouse mode in " + name)
	assert(partially_released_mode == Input.MOUSE_MODE_HIDDEN, "Partial release dropped requester's other mouse mode in " + name)
	assert(exited_mode == Input.MOUSE_MODE_VISIBLE, "Requester leaving tree kept its mouse modes in " + name)


func _test_gamepad_hides_requested_cursor() -> void:
	var previous_mode: Input.MouseMode = Input.mouse_mode
	var manager: MOUSE_MODE_MANAGER = MOUSE_MODE_MANAGER.new()
	manager.request_mode(MouseModeManager.Source.GAMEPLAY, Input.MOUSE_MODE_CAPTURED, self)
	manager.request_mode(MouseModeManager.Source.DEVICE, Input.MOUSE_MODE_HIDDEN, self)
	var gameplay_mode: Input.MouseMode = manager._get_requested_mode()
	manager.request_mode(MouseModeManager.Source.POPUP, Input.MOUSE_MODE_VISIBLE, self)
	var gamepad_popup_mode: Input.MouseMode = manager._get_requested_mode()
	manager.release(MouseModeManager.Source.DEVICE, self)
	var mouse_popup_mode: Input.MouseMode = manager._get_requested_mode()
	manager.request_mode(MouseModeManager.Source.DEVICE, Input.MOUSE_MODE_HIDDEN, self)
	var returned_popup_mode: Input.MouseMode = manager._get_requested_mode()
	manager.release(MouseModeManager.Source.POPUP, self)
	var closed_popup_mode: Input.MouseMode = manager._get_requested_mode()
	manager.release(MouseModeManager.Source.GAMEPLAY, self)
	var gamepad_only_mode: Input.MouseMode = manager._get_requested_mode()
	manager.free()
	Input.mouse_mode = previous_mode

	assert(gameplay_mode == Input.MOUSE_MODE_CAPTURED, "Gamepad released gameplay mouse capture in " + name)
	assert(gamepad_popup_mode == Input.MOUSE_MODE_HIDDEN, "Popup showed cursor while gamepad was active in " + name)
	assert(mouse_popup_mode == Input.MOUSE_MODE_VISIBLE, "Open popup kept cursor hidden after switching to mouse in " + name)
	assert(returned_popup_mode == Input.MOUSE_MODE_HIDDEN, "Open popup kept cursor after switching back to gamepad in " + name)
	assert(closed_popup_mode == Input.MOUSE_MODE_CAPTURED, "Closing popup did not restore gameplay mouse capture in " + name)
	assert(gamepad_only_mode == Input.MOUSE_MODE_HIDDEN, "Gamepad alone did not hide cursor in " + name)


## Manager leaving tree first (quit order) must ignore later requester exits instead of reading null tree
func _test_pause_manager_exit_order() -> void:
	var was_paused: bool = get_tree().paused
	var manager: PAUSE_MANAGER = PAUSE_MANAGER.new()
	add_child(manager)
	var holder: Node = Node.new()
	add_child(holder)
	manager.request_pause(PauseManager.Source.DEBUG, holder)
	remove_child(manager)
	holder.free()
	get_tree().paused = was_paused
	manager.free()


func _test_overlap_exits(player: PlayerEntity) -> void:
	await _move_player(player, 6.0)
	_assert_mode(GameplayStateManager.GameplayMode.COMBAT)
	await _move_player(player, 0.0)
	_assert_mode(GameplayStateManager.GameplayMode.MAZE)
	await _move_player(player, 6.0)
	_assert_mode(GameplayStateManager.GameplayMode.COMBAT)
	await _move_player(player, 15.0)
	_assert_mode(GameplayStateManager.GameplayMode.NONE)

	await _move_player(player, -6.0)
	_assert_mode(GameplayStateManager.GameplayMode.MAZE)
	var count: int = _mode_changes.size()
	await _move_player(player, 0.0)
	await _move_player(player, -6.0)
	_assert_mode(GameplayStateManager.GameplayMode.MAZE)
	assert(_mode_changes.size() == count, "Losing zone emitted a mode change in " + name)


func _test_actor_scope(world: Node3D, player: PlayerEntity) -> void:
	var other_player: PlayerEntity = PLAYER_SCENE.instantiate()
	other_player.position = Vector3(6.0, TEST_HEIGHT, 0.0)
	world.add_child(other_player)
	PossessionManager.set_controlled_player(player)
	await _settle_physics()
	_assert_mode(GameplayStateManager.GameplayMode.MAZE)
	PossessionManager.set_controlled_player(other_player)
	_assert_mode(GameplayStateManager.GameplayMode.COMBAT)
	other_player.free()
	PossessionManager.set_controlled_player(player)
	_assert_mode(GameplayStateManager.GameplayMode.MAZE)


func _test_pause_and_settings(player: PlayerEntity) -> void:
	var elapsed: float = ApplicationStateManager.get_play_time()
	await get_tree().process_frame
	await get_tree().process_frame
	assert(ApplicationStateManager.get_play_time() > elapsed, "Clock did not advance during gameplay in " + name)

	PauseManager.request_pause(PauseManager.Source.POPUP, self)
	elapsed = ApplicationStateManager.get_play_time()
	await get_tree().process_frame
	await get_tree().process_frame
	assert(ApplicationStateManager.get_play_time() == elapsed, "Clock advanced during independent pause in " + name)
	PauseManager.release_pause(PauseManager.Source.POPUP, self)

	var pause_holder: Node = Node.new()
	add_child(pause_holder)
	PauseManager.request_pause(PauseManager.Source.POPUP, pause_holder)
	PauseManager.request_pause(PauseManager.Source.DEBUG, pause_holder)
	PauseManager.release_pause(PauseManager.Source.POPUP, pause_holder)
	assert(PauseManager.is_paused(), "Releasing one pause source dropped another in " + name)
	pause_holder.free()
	assert(not PauseManager.is_paused(), "Pause holder leaving tree kept tree paused in " + name)

	var count: int = _mode_changes.size()
	ApplicationStateManager.request_pause()
	ApplicationStateManager.request_open_menu(ApplicationStateManager.GameState.SETTINGS)
	await get_tree().process_frame
	_assert_mode(GameplayStateManager.GameplayMode.MAZE)
	assert(ApplicationStateManager.get_play_time() == elapsed, "Clock advanced in paused settings in " + name)
	assert(MusicController._current_state == MusicController.MusicState.MAZE, "Settings lost zone music in " + name)
	ApplicationStateManager.request_close_menu()
	ApplicationStateManager.request_resume()
	await _move_player(player, -6.0)
	assert(ApplicationStateManager.get_play_time() > elapsed, "Clock did not resume in " + name)
	assert(_mode_changes.size() == count, "Pause or settings emitted a mode change in " + name)


func _test_vehicle_exit(world: Node3D, player: PlayerEntity) -> void:
	await _move_player(player, 15.0)
	var car: PlayerCar = _enter_car(world, player)
	_assert_mode(GameplayStateManager.GameplayMode.RACING)

	car.global_position = Vector3(0.0, TEST_HEIGHT, 0.0)
	await _settle_physics()
	_assert_mode(GameplayStateManager.GameplayMode.RACING)
	var ui: UIView = UI_SCENE.instantiate()
	world.add_child(ui)
	var hud: HUDView = ui.get_node(^"%HUD")
	assert(not hud.player_healthbar.visible and ui._player == player, "Late HUD missed driving state in " + name)
	await get_tree().process_frame
	assert(MusicController._current_state == MusicController.MusicState.RACING, "Music missed driving state in " + name)

	var exit_zone: CarExitZone = CAR_EXIT_SCENE.instantiate()
	exit_zone.transform = Transform3D(Basis.IDENTITY, Vector3(-5.0, TEST_HEIGHT, 0.0))
	var bounds: CollisionShape3D = CollisionShape3D.new()
	bounds.shape = BoxShape3D.new()
	exit_zone.add_child(bounds)
	world.add_child(exit_zone)
	await _settle_physics()
	assert(car.is_driven, "Car exited before entering exit zone in " + name)

	car.global_position = exit_zone.global_position
	await _settle_physics()
	assert(not car.is_driven and PossessionManager.controlled_entity == player, "Exit zone did not return control to player in " + name)
	assert(car.transform.is_equal_approx(car.initial_local_transform), "Exit zone did not reset car in " + name)
	_assert_mode(GameplayStateManager.GameplayMode.MAZE)
	assert(hud.player_healthbar.visible, "HUD missed the return to on-foot mode in " + name)
	exit_zone.free()
	ui.free()
	car.free()

	var unloading_car: PlayerCar = _enter_car(world, player, GameplayStateManager.GameplayMode.OUTER_SPACE)
	ApplicationStateManager.request_pause()
	ApplicationStateManager.request_open_menu(ApplicationStateManager.GameState.SETTINGS)
	_assert_mode(GameplayStateManager.GameplayMode.OUTER_SPACE)
	world.remove_child(unloading_car)
	assert(PossessionManager.controlled_entity == player, "Vehicle unload did not return control in " + name)
	unloading_car.free()
	ApplicationStateManager.request_close_menu()
	ApplicationStateManager.request_resume()
	await _settle_physics()
	_assert_mode(GameplayStateManager.GameplayMode.MAZE)


func _test_vehicle_portal(world: Node3D, player: PlayerEntity) -> void:
	await _move_player(player, 15.0)
	var car: PlayerCar = _enter_car(world, player)
	var entrance: Portal = PORTAL_SCENE.instantiate()
	var destination: Portal = PORTAL_SCENE.instantiate()
	entrance.position = Vector3(30.0, TEST_HEIGHT, 0.0)
	destination.position = Vector3(45.0, TEST_HEIGHT, 0.0)
	entrance.linked_portal = destination
	destination.linked_portal = entrance
	world.add_child(entrance)
	world.add_child(destination)

	car.global_position = entrance.global_position + Vector3(0.0, 0.5, 0.5)
	await _settle_physics()
	# Entering from front only arms portal, crossing to back side teleports
	car.global_position = entrance.global_position + Vector3(0.0, 0.5, -0.5)
	await _settle_physics()
	var car_arrived: bool = car.global_position.is_equal_approx(destination.global_position)
	var rider_followed: bool = player.global_position.is_equal_approx(car.global_position)
	var retained_control: bool = PossessionManager.controlled_entity == car
	var retained_racing_mode: bool = GameplayStateManager.is_in_mode(GameplayStateManager.GameplayMode.RACING)

	car.exit(Vector3(15.0, TEST_HEIGHT, 0.0))
	car.free()
	entrance.free()
	destination.free()

	assert(car_arrived, "Car did not reach linked portal in " + name)
	assert(rider_followed, "Rider did not follow car through portal in " + name)
	assert(retained_control, "Portal changed the controlled body in " + name)
	assert(retained_racing_mode, "Portal changed racing mode in " + name)


func _enter_car(world: Node3D, player: PlayerEntity, mode: GameplayStateManager.GameplayMode = GameplayStateManager.GameplayMode.RACING) -> PlayerCar:
	var car: PlayerCar = CAR_SCENE.instantiate()
	car.position = player.position
	car.freeze = true
	car.driving_gameplay_mode = mode
	var enter_area: Area3D = car.get_node(^"%EnterArea")
	enter_area.monitoring = false
	world.add_child(car)
	enter_area.body_entered.emit(player)
	return car


func _test_generic_vehicle_zone(world: Node3D, player: PlayerEntity) -> void:
	var vehicle: CharacterBody3D = CharacterBody3D.new()
	vehicle.collision_layer = 2
	vehicle.position = Vector3(6.0, TEST_HEIGHT, 0.0)
	var bounds: CollisionShape3D = CollisionShape3D.new()
	bounds.shape = SphereShape3D.new()
	vehicle.add_child(bounds)
	world.add_child(vehicle)
	await _settle_physics()

	var previous_track: MusicTrack = MusicController.get_current_track()
	PossessionManager.set_controlled_entity(vehicle, player)
	await _settle_physics()
	_assert_mode(GameplayStateManager.GameplayMode.COMBAT)
	assert(previous_track != null and MusicController.get_current_track() == previous_track, "Combat changed music without a playlist in " + name)

	GameplayStateManager.request_vehicle_mode(vehicle, GameplayStateManager.GameplayMode.OUTER_SPACE)
	vehicle.global_position.x = -6.0
	await _settle_physics()
	_assert_mode(GameplayStateManager.GameplayMode.OUTER_SPACE)
	GameplayStateManager.release_vehicle_mode(vehicle)
	_assert_mode(GameplayStateManager.GameplayMode.MAZE)

	vehicle.free()
	assert(PossessionManager.get_controlled_player() == null, "Vehicle exit retained control in " + name)
	PossessionManager.set_controlled_player(player)


func _test_area_priority_and_unload(world: Node3D, player: PlayerEntity) -> void:
	var chunk: LevelChunk = CHUNK_SCENE.instantiate()
	world.add_child(chunk)
	_add_zone(chunk, 0.0, GameplayStateManager.GameplayMode.OUTER_SPACE, 5)
	await _move_player(player, 0.0)
	_assert_mode(GameplayStateManager.GameplayMode.OUTER_SPACE)
	var count: int = _mode_changes.size()
	world.remove_child(chunk)
	_assert_mode(GameplayStateManager.GameplayMode.MAZE)
	assert(_mode_changes.size() == count + 1, "Chunk unload emitted redundant mode changes in " + name)
	chunk.free()


func _add_zone(parent: Node3D, x: float, mode: GameplayStateManager.GameplayMode, priority: int = 0) -> ChangeGameplayStateArea3D:
	var instance: Node3D = Node3D.new()
	var area: ChangeGameplayStateArea3D = ZONE_SCENE.instantiate()
	var bounds: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(12.0, 20.0, 8.0)
	bounds.shape = box
	instance.add_child(area)
	area.add_child(bounds)
	bounds.owner = instance
	area.collision_shape_3d = bounds
	area.target_gameplay_mode = mode
	area.mode_priority = priority
	parent.add_child(instance)
	instance.global_position = Vector3(x, TEST_HEIGHT, 0.0)
	return area


func _move_player(player: PlayerEntity, x: float) -> void:
	player.global_position = Vector3(x, TEST_HEIGHT, 0.0)
	player.velocity = Vector3.ZERO
	await _settle_physics()


func _settle_physics() -> void:
	for step: int in range(4):
		await get_tree().physics_frame


func _assert_mode(mode: GameplayStateManager.GameplayMode) -> void:
	var actual: GameplayStateManager.GameplayMode = GameplayStateManager.get_current_mode()
	assert(actual == mode, "Expected gameplay mode %s, got %s in %s" % [mode, actual, name])


func _on_mode_changed(new_mode: GameplayStateManager.GameplayMode, previous_mode: GameplayStateManager.GameplayMode) -> void:
	assert(new_mode != previous_mode, "Duplicate gameplay mode change in " + name)
	_mode_changes.append(new_mode)
