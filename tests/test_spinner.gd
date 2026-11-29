extends ProjectTest

## Verifies four solid arms, full rotation, and shoves off platform without damage

const PLAYER_SCENE: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
const DECK_SCENE: PackedScene = preload("uid://bbk6p2lpx40ke") # platform_6x6x1_blue.fbx
const SPINNER_SCENE: PackedScene = preload("uid://deyytrtdkgh3v") # spinner_hazard.tscn


func run_tests() -> void:
	var was_paused: bool = get_tree().paused
	get_tree().paused = false
	var deck: Node3D = DECK_SCENE.instantiate()
	deck.position.y = -1.0
	add_child(deck)
	var spinner: SpinnerHazard = SPINNER_SCENE.instantiate()
	spinner.position.x = 0.65
	add_child(spinner)
	var player: PlayerEntity = PLAYER_SCENE.instantiate()
	player.position = Vector3(-2.75, 0.04, -2.75)
	add_child(player)
	player.set_state(PlayerEntity.PlayerState.ACTIVE)

	var area: Area3D = spinner.push_area
	var animation: AnimationPlayer = spinner.get_node(^"AnimationPlayer")

	var previous_heading: Vector3 = area.global_basis.z
	var sweep_angle: float = 0.0
	for _sample: int in 8:
		await _wait_for_physics(36)
		var heading: Vector3 = area.global_basis.z
		sweep_angle += previous_heading.signed_angle_to(heading, Vector3.UP)
		previous_heading = heading
	assert(sweep_angle >= TAU, "Spinner failed to complete a full rotation in " + name)

	animation.seek(0.0, true)
	animation.pause()
	await _wait_for_physics(2)
	var initial_health: int = player.health.current_health
	var camera: CameraController = player.get_node(^"%CamRoot")
	for arm: int in 4:
		var arm_basis: Basis = Basis(Vector3.UP, arm * PI / 2.0)
		var arm_side: Vector3 = area.global_basis * arm_basis.x
		var contact_position: Vector3 = area.to_global(arm_basis * Vector3(0.94, 0.04, 1.55))
		var approach: Transform3D = Transform3D(player.global_basis, contact_position)
		assert(player.test_move(approach, -arm_side), "Spinner arm %d failed to physically block player in %s" % [arm, name])
		player.global_position = contact_position
		player.velocity = Vector3.ZERO
		_press_toward(camera, -arm_side)
		await _wait_for_physics(18)
		_release_movement()
		assert((player.global_position - area.global_position).dot(arm_side) > 0.8, "Player walked through spinner arm %d in %s" % [arm, name])

	animation.play(&"sweep")
	animation.seek(animation.current_animation_length / 8.0, true)
	player.global_position = area.to_global(Vector3(0.89, 0.04, 2.17))
	player.velocity = Vector3.ZERO
	await _wait_for_physics(42)
	assert(player.global_position.y < -0.2, "Spinner failed to shove player off small deck in " + name)
	assert(player.health.current_health == initial_health, "Spinner contact changed player health in " + name)
	assert(not spinner.is_physics_processing(), "Spinner kept processing after player cleared arm in " + name)

	player.free()
	spinner.free()
	deck.free()
	get_tree().paused = was_paused


func _wait_for_physics(frames: int) -> void:
	for _frame: int in frames:
		await get_tree().physics_frame


func _press_toward(camera: CameraController, direction: Vector3) -> void:
	var right: Vector3 = camera.global_basis.x
	var back: Vector3 = camera.global_basis.z
	var horizontal: float = direction.dot(Vector3(right.x, 0.0, right.z).normalized())
	var vertical: float = direction.dot(Vector3(back.x, 0.0, back.z).normalized())
	Input.action_press(&"move_right" if horizontal >= 0.0 else &"move_left", absf(horizontal))
	Input.action_press(&"move_backward" if vertical >= 0.0 else &"move_forward", absf(vertical))


func _release_movement() -> void:
	for action: StringName in [&"move_left", &"move_right", &"move_forward", &"move_backward"]:
		Input.action_release(action)
