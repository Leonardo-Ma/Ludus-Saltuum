extends ProjectTest

## Verifies rotating platforms retain procedural placement while spinning

const ROTATING_CHUNK: PackedScene = preload("uid://ckoedr5ocmi8m") # 24_rotating.tscn


func run_tests() -> void:
	var was_paused: bool = get_tree().paused
	get_tree().paused = false
	var chunk: LevelChunk = ROTATING_CHUNK.instantiate()
	add_child(chunk)
	var platform: RotateObject = chunk.get_node(^"RotatingPlatform")
	var authored_transform: Transform3D = platform.transform
	var entrance_target: Transform3D = Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(200.0, 15.0, -350.0))
	ChunkManager._align_chunk_to_transform(chunk, entrance_target)
	var placed_transform: Transform3D = chunk.global_transform * authored_transform

	for _frame: int in 3:
		await get_tree().physics_frame

	var physics_state: PhysicsDirectBodyState3D = PhysicsServer3D.body_get_direct_state(platform.get_rid())
	assert(platform.global_position.is_equal_approx(placed_transform.origin), "Platform moved away from chunk placement in " + name)
	assert(physics_state.transform.origin.is_equal_approx(placed_transform.origin), "Collision moved away from chunk placement in " + name)
	assert(not platform.global_basis.is_equal_approx(placed_transform.basis), "Platform stopped rotating in " + name)
	assert(not physics_state.angular_velocity.is_zero_approx(), "Physics body lost angular velocity in " + name)

	chunk.free()
	get_tree().paused = was_paused
