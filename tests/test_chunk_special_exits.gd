extends ProjectTest

## Plays every ChunkSeam special exit with real player onto hardest and nearest landing allowed for next chunk

const PLAYER: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
## Raises tick rate and time scale together, so each physics step stays same length
const SPEED_UP: int = 4
const MAX_TICKS: int = 900
## Landing center ahead of seam, reachable on both landings
const TARGET_Z: float = 1.0

var _player: PlayerEntity


func run_tests() -> void:
	MusicController.set_direction_enabled(false)
	MusicController.stop(0.0)
	var was_paused: bool = get_tree().paused
	Engine.physics_ticks_per_second *= SPEED_UP
	Engine.time_scale = SPEED_UP
	ApplicationStateManager.request_play_from_save()

	for exit: ChunkSeam.SpecialExit in ChunkSeam.create_special_exits():
		await _test_exit(exit, ChunkSeam.create_far_landing())
		await _test_exit(exit, ChunkSeam.create_near_landing())

	ApplicationStateManager.request_main_menu()
	if not was_paused:
		release_main_menu_pause()
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second /= SPEED_UP
	CheckpointManager.reset_checkpoint()
	MusicController.set_direction_enabled(true)
	print("Chunk special exits test completed")


func _test_exit(exit: ChunkSeam.SpecialExit, landing: StaticBody3D) -> void:
	var instance_id: StringName = AuthoredEntityId.generate()
	var chunk: LevelChunk = WorldInstance.instantiate(exit.scene, instance_id)
	add_child(chunk)
	var seam: Transform3D = chunk.exit_trigger.global_transform.orthonormalized()
	landing.transform = seam * landing.transform
	add_child(landing)

	_player = PLAYER.instantiate()
	var skills: SkillsController = _player.get_node(^"%SkillsController")
	skills.startup_skills = chunk.required_skill
	# Input is camera relative and camera follows player, which faces seam direction without rotation
	_player.transform = seam.translated_local(exit.start)
	add_child(_player)
	for skill: SkillDefinition in chunk.required_skill:
		await _press(skill.input_action)

	var landed: bool = await _fly(seam, exit)
	var end: Vector3 = seam.affine_inverse() * _player.global_position
	var failure: String = "%s exit cannot reach platform %s, player ended at %.2v from trigger in %s" % [
		exit.scene.resource_path.get_file(),
		seam.affine_inverse() * landing.position,
		end,
		name,
	]
	_release_movement()
	remove_child(chunk)
	chunk.queue_free()
	_player.queue_free()
	landing.queue_free()
	WorldSaveController.discard_instance_states(instance_id)
	await get_tree().physics_frame
	assert(landed, failure)


## Steers to landing and jumps from any ground before it, returns whether player stands past seam
func _fly(seam: Transform3D, exit: ChunkSeam.SpecialExit) -> bool:
	var fail_height: float = minf(exit.start.y, ChunkSeam.ENTRANCE_LOWEST) - ChunkSeam.PLATFORM_THICKNESS
	for tick: int in MAX_TICKS:
		var position: Vector3 = seam.affine_inverse() * _player.global_position
		if _player.is_on_floor():
			if position.z > ChunkSeam.ENTRANCE_START:
				return true
			await _press(InputActions.JUMP)
		elif position.y < fail_height:
			return false
		_steer(Vector2(-position.x, TARGET_Z - position.z) if position.y >= exit.steer_height else Vector2.ZERO)
		await get_tree().physics_frame
	return false


#region Input
## Holds move actions toward seam space offset, X to left of player and Y ahead
func _steer(offset: Vector2) -> void:
	var direction: Vector2 = offset.limit_length()
	Input.action_press(InputActions.MOVE_LEFT, maxf(direction.x, 0.0))
	Input.action_press(InputActions.MOVE_RIGHT, maxf(-direction.x, 0.0))
	Input.action_press(InputActions.MOVE_FORWARD, maxf(direction.y, 0.0))
	Input.action_press(InputActions.MOVE_BACKWARD, maxf(-direction.y, 0.0))


## Action pressed with zero strength still counts as held
func _release_movement() -> void:
	for action: StringName in [InputActions.MOVE_LEFT, InputActions.MOVE_RIGHT, InputActions.MOVE_FORWARD, InputActions.MOVE_BACKWARD]:
		Input.action_release(action)


## Sent on process frame, just pressed checks fail for events flushed inside physics tick
func _press(action: StringName) -> void:
	await get_tree().process_frame
	_send_action(action, true)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_send_action(action, false)


func _send_action(action: StringName, pressed: bool) -> void:
	var event: InputEventAction = InputEventAction.new()
	event.action = action
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()
#endregion
